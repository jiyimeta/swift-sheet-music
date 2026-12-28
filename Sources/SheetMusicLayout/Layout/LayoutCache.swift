#if canImport(CoreGraphics)
    import CoreGraphics
#endif
import SheetMusicCore

/// Per-measure cache for incremental layout. Threaded through
/// `LayoutEngine.layout(score:options:availableWidth:cache:)` so a
/// subsequent call can skip per-measure work for measures whose
/// inputs haven't changed since the prior call.
///
/// ## Lifecycle
///
/// The cache is reused across layout calls — pass the same instance
/// each time. Each call REBUILDS the cache in place: entries from
/// the prior call are copied forward only when the corresponding
/// measure's inputs still match. Stale entries are dropped.
///
/// ## Thread safety
///
/// `LayoutEngine.layout` is synchronous and assumed to run on a
/// single thread per call. The cache must not be shared across
/// concurrent layout calls.
public final class LayoutCache: @unchecked Sendable {
    public init() {}

    /// Per-measure cache entries. The key is `measureIdx`.
    var entries: [Int: Entry] = [:]

    /// The natural-width walk's own per-measure entries
    /// (`LayoutEngine.naturalContentWidth(score:options:cache:)`), keyed like
    /// `entries`; their `placements` are always empty. A separate table
    /// because that walk reads the score as given while the layout reads it
    /// with redundant accidentals suppressed: a measure carrying one has a
    /// different `measures` key in each, and a shared slot would have the two
    /// passes evict each other's entry on every call. Each pass still serves
    /// itself from the other's table when the inputs match — which, for a
    /// measure the suppression leaves alone, they do.
    var naturalWidthEntries: [Int: Entry] = [:]

    /// Per-system cache entries. The key is the system's starting
    /// `measureIdx`. A hit lets `packSystems` skip the entire
    /// `buildSystem` call for that system (and with it the
    /// per-system Y align, skyline, translate, eventColumns work).
    var systemEntries: [Int: SystemEntry] = [:]

    /// Hit/miss counters, useful for tests to assert that the cache
    /// is actually taking effect. Counts one event per per-measure
    /// width lookup and per per-(measure, staff) placement lookup.
    /// Reset to zero at the start of every `LayoutEngine.layout(...)`
    /// call.
    var widthHits = 0
    var widthMisses = 0
    var placementHits = 0
    var placementMisses = 0
    var systemHits = 0
    var systemMisses = 0
    var tickAggregateHits = 0

    /// One measure's cached inputs and outputs. The width portion is
    /// consumed by `packSystems`; the per-staff `placements`
    /// portion by `buildSystem`.
    struct Entry {
        // --- Inputs that determine `crossStaffMinimumMeasureWidth`
        // AND `aggregatedTickWeights` ---
        let measures: [Measure?] // one per staff (nil if absent)
        let sp: CGFloat
        let division: Int
        /// The host's engraving spacing at the time this entry was built.
        /// Both `minWidth` and `tickAggregate` use `minNoteDistance` and
        /// `spacePerQuarter`, so changing spacing must invalidate the entry;
        /// otherwise a hit silently serves widths computed for old options.
        let spacing: EngravingSpacing
        /// The size grace notes are drawn at. A chord's leading graces are part of its column's left ink, so both
        /// `minWidth` and `tickAggregate` move with it.
        let graceNoteMag: CGFloat
        /// The host's lyric size multiplier. Lyric widths feed `minWidth` and `tickAggregate`, so a change has to
        /// invalidate the entry.
        let lyricsScale: CGFloat
        /// The score's chord-symbol case style. The case a root or bass is drawn in changes the width of every
        /// chord symbol in the measure, so both `minWidth` and `tickAggregate` move with it.
        let chordSymbolCase: ChordSymbolCaseStyle
        /// The effective duration `measureDuration(context
        /// .measureDurations, at: measureIdx)` resolved to for this
        /// measure at the time this entry was built. NOT derivable
        /// from `measures` alone: it is the PREVAILING time signature
        /// carried forward across a staff's entire measure list up to
        /// this index (see `Score+EffectiveMeasureDurations.swift`),
        /// so it can change when an EARLIER measure's `<TimeSignature>`
        /// is edited even though `measures[measureIdx]` itself is
        /// unchanged. Both `minWidth` and `tickAggregate` are derived
        /// from it (`NoteDuration.resolved(in:)` resolves any
        /// `.measure`-duration chord/rest against it, which changes
        /// tick-column x-positions), so it must be part of the
        /// cache-hit predicate — omitting it would silently serve a
        /// stale aggregate for an unrelated, unedited measure whose
        /// prevailing duration just changed underneath it.
        let measureDuration: Fraction
        /// The clefs the NEXT measure opens with, which this one draws
        /// before its barline (`LayoutEngine.followingClefs`, without the
        /// multi-measure-rest plan), and whether this measure's own opening
        /// clefs are drawn at the end of the one before
        /// (`LayoutEngine.leadingClefDrawnBefore`, likewise). Neither is in
        /// `measures`: one lives in the next measure, the other turns on the
        /// previous measure's section break. Both change `minWidth` and
        /// `tickAggregate`.
        let followingClefs: [LayoutEngine.FollowingClef?]
        let leadingClefDrawnBefore: Bool

        /// --- Output of crossStaffMinimumMeasureWidth ---
        ///
        /// The measure's NATURAL width, before any multi-measure-rest
        /// collapse override. `packSystems` applies that override to what it
        /// returns, never to what it stores here: the plan is not part of
        /// this entry's predicate, so a stored override would be re-read as
        /// the baseline on the next hit and the natural width would be lost
        /// the first time the measure was collapsed.
        let minWidth: CGFloat

        /// --- Output of aggregatedTickWeights, shared between the
        /// width pass (`packSystems`) and the placement pass
        /// (`buildSystem`). Key: `measures`, `sp`, `division`, `spacing`,
        /// and `measureDuration` (see those fields' docs for why both are
        /// required).
        let tickAggregate: LayoutEngine.TickAggregate

        /// --- Per-staff placement results ---
        var placements: [Int: StaffPlacement]

        /// Whether this entry was built from exactly `inputs`, so that its `minWidth` and `tickAggregate` still hold.
        func matches(_ inputs: LayoutEngine.WidthInputs) -> Bool {
            sp == inputs.sp
                && division == inputs.division && spacing == inputs.spacing
                && graceNoteMag == inputs.graceNoteMag
                && lyricsScale == inputs.lyricsScale
                && chordSymbolCase == inputs.chordSymbolCase
                && measures == inputs.measures
                && measureDuration == inputs.measureDuration
                && followingClefs == inputs.followingClefs
                && leadingClefDrawnBefore == inputs.leadingClefDrawnBefore
        }

        /// This entry with no placements, for a table that keeps widths only (`naturalWidthEntries`).
        var widthOnly: Entry {
            var entry = self
            entry.placements = [:]
            return entry
        }
    }

    struct StaffPlacement {
        let inputs: PlacementInputs
        let elements: [LayoutElement]
        /// Hidden annotations laid out under `showsInvisibleElements`
        /// (routed away from `elements`). Cached so a placement hit
        /// restores them too. `inputs.showsInvisibleElements` is part
        /// of the cache-hit predicate, so toggling visibility forces a
        /// miss and a fresh route.
        let invisibleElements: [LayoutElement]
        /// Index of the generated trailing barline in `elements`, or
        /// `nil` when the source measure contained an explicit barline.
        let synthesizedEndBarLineIndex: Int?
        let newClef: NotatedClef
        let newKey: Int
        /// `MeasurePlacement.relocations` / `.invisibleRelocations` / `.crossStaffBeams`, restored on a hit.
        var relocations: [Int: Int] = [:]
        var invisibleRelocations: [Int: Int] = [:]
        var crossStaffBeams: [CrossStaffBeam] = []
    }

    /// One system's cached inputs and outputs. The cached `system`
    /// is normalized to `origin.y == 0`; callers shift it to the
    /// current packing Y when they consume the entry.
    struct SystemEntry {
        let inputs: SystemInputs
        let system: LayoutSystem
        let activeClefsOut: [NotatedClef]
        let activeKeysOut: [Int]
    }

    /// All inputs to `buildSystem` for one system. Equality is the
    /// cache-hit predicate.
    ///
    /// `systemOriginY` is intentionally NOT included — the cached
    /// system is stored at `origin.y == 0` and shifted on retrieval.
    /// Two layout calls that wrap the same way but at different Y
    /// (e.g. when a title frame appears or a prior system's height
    /// changed) hit the cache for downstream systems.
    struct SystemInputs: Equatable {
        let measureStart: Int
        let measureCount: Int
        let widths: [CGFloat]
        let isFirstSystem: Bool
        let activeClefsIn: [NotatedClef]
        let activeKeysIn: [Int]
        let sp: CGFloat
        let availableWidth: CGFloat
        let division: Int
        /// Per-staff measures for the range. `[staffIdx][localIdx]`,
        /// where `localIdx = absolute measureIdx - measureStart`.
        let measuresPerStaff: [[Measure?]]
        /// The system lane sliced to this range: one `SystemMeasure` per
        /// measure, `[localIdx]` with the same `localIdx = absolute
        /// measureIdx - measureStart` indexing as `measuresPerStaff`.
        /// `buildSystem` reads it to route tempo / rehearsal-mark /
        /// system-text elements onto their staff.
        ///
        /// `measuresPerStaff` cannot stand in for this: system-level
        /// elements do not live on any staff's `Measure`, so writing a
        /// rehearsal mark, a tempo or a piece of system text changes
        /// NOTHING in any staff's measures — every other field here stays
        /// bit-identical. Without it a system-lane-only edit serves a
        /// stale cached system and the mark never reaches the page.
        let systemMeasuresForRange: [SystemMeasure]
        /// Sliced to this range: `[staffIdx][localMeasureIdx]`.
        let melismaContinuationsForRange: [[[MelismaContinuation]]]
        /// Drum maps per staff. Static for the score; included so a
        /// part-instrument change invalidates affected systems.
        let drumLineMaps: [[Int: Int]?]
        /// The kits' custom-head glyphs per staff, for the same reason.
        let drumNoteheads: [[Int: DrumsetNoteheads]]
        /// Key declaration eligibility must invalidate a system even when its geometry is unchanged.
        /// The instrument's drum-set eligibility is already captured by `drumLineMaps`.
        let percussionGroups: [Bool]
        /// The part label this system actually draws, per part —
        /// the long name (with its `trackName` fallback) on the first
        /// system, the abbreviation on every other. Resolved rather
        /// than both forms, so renaming only the abbreviation leaves
        /// the first system's cache entry alone, and vice versa.
        ///
        /// Nothing else here can see a rename: the names live on the
        /// part's instrument, not in any measure, so every other field
        /// stays bit-identical — the same hole `systemMeasuresForRange`
        /// documents for the system lane. Without it a renamed part
        /// keeps its old label on screen until something unrelated
        /// happens to evict the system.
        ///
        /// The width matters as much as the text: `labelWidth` measures
        /// these same strings to reserve the system's opening indent,
        /// so a longer name must re-wrap the system, not just re-letter
        /// it.
        let partLabels: [String]
        let totalMeasures: Int
        let options: ScoreViewOptions
        /// Every spanner anchor overlapping this range, since
        /// `buildSystem` lays the line spanners out itself.
        ///
        /// `measuresPerStaff` cannot stand in for this: a spanner that
        /// STARTS in an earlier system and continues into this one is
        /// drawn here but is not in any of this range's measures.
        /// Without it, editing a long hairpin would leave every
        /// downstream system serving stale cached geometry.
        let overlappingSpannerAnchors: [LayoutEngine.SpannerAnchor]
        /// Read by `synthesizeLineSpanners` for the ottava label.
        let ottavaNumbersOnly: Bool
        /// Read by `placeMeasureElements` and `aggregatedTickWeights` for the case a chord symbol draws in.
        let chordSymbolCase: ChordSymbolCaseStyle
        /// The end-of-system courtesy signature this system announces —
        /// derived from the measure that OPENS the NEXT system, which no
        /// other field here can see. Without it a key change edited into
        /// the following measure would leave this system serving a
        /// cached trailing edge that never announces it.
        let trailingCourtesy: LayoutEngine.TrailingCourtesy?
        /// The clefs the measure after this range opens with, which its last
        /// measure draws before the barline (`LayoutEngine.followingClefs`) —
        /// the same blind spot `trailingCourtesy` covers for signatures.
        let followingClefs: [LayoutEngine.FollowingClef?]
        /// The aggregates `buildSystem` places measures by in place of their own, where the next measure on the line
        /// moves their floors (`LayoutEngine.lyricJoinedAggregates`).
        var lineAggregates: [LayoutEngine.TickAggregate?] = []
        /// Per staff, the chord in the bar BEFORE this range that a breath at the head of its first bar names
        /// (`LayoutEngine.barHeadBreathOwners`) — the same blind spot `followingClefs` covers at the other end.
        /// The bars after the first find theirs in `measuresPerStaff`. Empty entries for bars that open with no breath.
        var barHeadBreathOwners: [[Int?]] = []
        /// Which staves the system draws (`LayoutEngine.systemShownStaves`), empty when it draws all. It depends on
        /// more than this range's measures — the score's style, every part's and staff's hide settings, slurs and
        /// hidden spanners reaching in from outside — so the decision itself is the key rather than its inputs.
        var shownStaves: [Bool] = []
        /// Each staff's type group and `isVisibleInScore`, in `Score.allStaves` order: whether a sibling's chord may be
        /// drawn on it (`Part.effectiveStaffMove`) turns on both, and neither is in the measures.
        var staffMoveTargets: [StaffMoveTarget] = []
    }

    /// What decides whether a staff takes a sibling's moved chord.
    struct StaffMoveTarget: Equatable {
        let group: String
        let isVisibleInScore: Bool

        init(staff: Staff) {
            group = staff.group
            isVisibleInScore = staff.isVisibleInScore
        }
    }

    /// All inputs to `placeMeasureElements` for one (measure, staff).
    /// Equality is the cache-hit predicate — when the current call's
    /// inputs match the snapshot, the prior call's outputs can be
    /// reused.
    struct PlacementInputs: Equatable {
        let measure: Measure
        /// Matches SetKeySignature's pitched-staff rule, independently of percussion glyph geometry.
        let isPitchedStaff: Bool
        let width: CGFloat
        let metricsSp: CGFloat
        let activeClef: NotatedClef
        let activeKey: Int
        /// This staff's drawn line count. Placement reads it through
        /// `StaffLineGeometry` for the barline span, so a score edit
        /// that retypes a staff (5-line → 1-line percussion) has to
        /// invalidate the cached placements even though `measure` and
        /// every other input is unchanged.
        let lineCount: Int
        /// The clef a system head synthesizes when the bar declares none, or `nil` mid-system. The identity that
        /// glyph carries is not part of the key: a restatement names the bar it is drawn at the head of, and an
        /// entry is already keyed by that bar and staff.
        let initialClefRawType: String?
        let initialKeyForSynth: Int?
        let headerSchedule: LayoutEngine.HeaderSchedule
        let tickColumns: [Int: CGFloat]
        let division: Int
        let drumLineMap: [Int: Int]?
        /// The kit's custom-head glyphs, which live on the part's instrument like the lines: an edit to them changes
        /// nothing in `measure`.
        let drumNoteheads: [Int: DrumsetNoteheads]
        let isLastMeasure: Bool
        /// Whether the canonical staff's measure carries `endRepeatCount`.
        /// Read from a staff this snapshot's `measure` may not be — a
        /// lower staff's placement changes when the FIRST staff's flag
        /// does — so it has to be part of the cache-hit predicate in its
        /// own right. (The matching `startRepeat` flag reaches the
        /// predicate through `headerSchedule.startRepeatX`.)
        let endsRepeat: Bool
        let isFirstSystem: Bool
        let incomingMelismas: [MelismaContinuation]
        let graceNoteMag: CGFloat
        /// Whether a visible below-staff spanner (hairpin/pedal) covers
        /// this measure for this staff. Affects lyric Y placement.
        /// System-level elements (tempo / rehearsal / system or staff
        /// text / swing) routed to this staff for this measure. The
        /// caller pre-filters `Score.systemMeasures` by staff address;
        /// changes here invalidate the placement cache so reflows
        /// pick up edited or relocated system markings.
        let systemElements: [PositionedSystemElement]
        /// Each score-wide mark's anchor (`LayoutEngine.scoreWideLaneAnchors`), read from every staff rather than this
        /// snapshot's `measure`, so an edit elsewhere that moves the beat's first onset has to invalidate the placement
        /// in its own right.
        var scoreWideLaneAnchors: [Int: VoiceElementID] = [:]
        /// Whether hidden annotations are laid out into the invisible
        /// container. Part of the cache-hit predicate so flipping the
        /// `showsInvisibleElements` toggle invalidates stale placements.
        let showsInvisibleElements: Bool
        /// Whether sung text is engraved at all. Part of the cache-hit
        /// predicate for the same reason `showsInvisibleElements` is:
        /// flipping the host's lyrics toggle changes which elements this
        /// measure emits, and a cached placement would keep serving the
        /// old row.
        let lyricsVisible: Bool
        /// The host's lyric size multiplier (`StaffMetrics.lyricsScale`): it sizes every lyric this measure emits, so
        /// a cached placement would keep serving the old size.
        let lyricsScale: CGFloat
        /// Prevailing time-signature duration for this measure, derived
        /// from the full staff measure list via
        /// `[Measure].effectiveMeasureDurations()`. Used to resolve any
        /// `.measure` rest duration via `NoteDuration.resolved(in:)`.
        let measureDuration: Fraction
        var textPlacementStyle = TextPlacementStyles()
        /// The case a chord symbol's root and bass draw in, which changes the string placement measures.
        var chordSymbolCase = ChordSymbolCaseStyle.museScoreDefaults
        var maxAboveLyricVerse = 0
        /// Whether the measure draws the clef it opens with in its own
        /// header — `false` mid-system, where the measure before draws it —
        /// and the clef the next measure opens with, which this one draws
        /// before its barline (`LayoutEngine+BarlineClef`). Neither is in
        /// `measure`.
        var drawsLeadingClef = true
        var followingClef: LayoutEngine.FollowingClef?
        /// The part's staff count: a fingering's default side depends on whether this staff is a multi-staff part's
        /// last, which removing a staff above it changes without touching `measure`.
        var staffCountInPart = 1
        /// The chord in the bar before that a breath at this bar's head names (`LayoutEngine.barHeadBreathOwners`),
        /// which lives in the bar before rather than in `measure`. Empty for a bar that opens with no breath.
        var barHeadBreathOwners: [Int?] = []
        /// The chords of this bar drawn on a sibling staff, with that staff's clef at each (`LayoutEngine.movedChords`)
        /// — the clef is the sibling's, so a clef change on the other staff moves these notes without touching
        /// `measure`. Empty for a bar where nothing moves.
        var movedChords: [VoiceSlot: MovedChordPlacement] = [:]
    }
}
