#if canImport(CoreGraphics)
    import CoreGraphics
#endif
import SheetMusicCore

/// Policy for honoring authored `<LayoutBreak>` markup at display time.
///
/// MuseScore stores explicit line / page breaks on each measure; this
/// enum lets callers selectively ignore them when wrapping a score
/// authored for a different page size or aggregating into a
/// continuous-flow reader. The score model is unchanged — only how
/// the layout / pagination / overlay code consumes the flags.
///
/// | policy                | line→system | page→system | page→page-close |
/// | `.honor`              | yes         | yes         | yes             |
/// | `.ignoreSystemBreaks` | no          | yes         | yes             |
/// | `.ignoreAll`          | no          | no          | no              |
public enum LayoutBreakPolicy: Sendable, Equatable {
    /// Default — `<LayoutBreak>line` and `<LayoutBreak>page` both
    /// force a new system; `<LayoutBreak>page` additionally closes
    /// the current page. Equivalent to behavior prior to this option.
    case honor

    /// Ignore `<LayoutBreak>line`. `<LayoutBreak>page` still forces
    /// both a system break and a page close (a page break implies a
    /// system break in MuseScore's model — see
    /// `engraving/rendering/score/systemlayout.cpp:262`).
    case ignoreSystemBreaks

    /// Ignore both `<LayoutBreak>line` and `<LayoutBreak>page`. The
    /// engine wraps purely on available width; the paginator only
    /// closes pages on vertical overflow.
    case ignoreAll
}

/// Visibility for `<LayoutBreak>` indicator badges drawn over the
/// on-screen score. Independent from `LayoutBreakPolicy` — this enum
/// only hides badges that would otherwise be drawn; layout behavior
/// is unchanged.
public enum BreakIndicatorVisibility: Sendable, Equatable {
    /// Show both line- and page-break badges.
    case all
    /// Hide line-break badges; still show page-break badges.
    case pageOnly
    /// Hide all break indicator badges.
    case none
}

/// Policy for collapsing runs of consecutive rest measures into a
/// single multi-measure-rest bar (the H-bar + count notation).
/// Affects layout only — `Score` and MIDI are untouched.
public enum MultiMeasureRestPolicy: Sendable, Equatable {
    /// Default — every rest measure renders individually.
    case disabled

    /// Collapse runs of `>= minimumMeasures` consecutive rest
    /// measures into one H-bar. Typical value is 2. Values < 2 are
    /// clamped to 2 by the planner.
    case collapse(minimumMeasures: Int)
}

/// How often a measure-number label is engraved above the staff.
///
/// MuseScore splits this across three style values —
/// `Sid::measureNumberSystem` (label every system head),
/// `Sid::measureNumberInterval` (label every N-th measure) and
/// `Sid::showMeasureNumberOne`. This enum folds the first two into one
/// choice because they are mutually exclusive in the UI, and drops the
/// third: measure 1 always starts a system, so it is covered by the
/// system-head rule either way.
///
/// Irregular measures (an anacrusis) never carry a label under any
/// policy — `Score.displayedMeasureNumber(at:)` returns `nil` for them.
public enum MeasureNumberPolicy: Sendable, Equatable {
    /// Default — one label above the first measure of every system,
    /// which is the convention for printed parts and what this engine
    /// did before the policy existed.
    case systemStart

    /// A label above every measure whose displayed number is a multiple
    /// of `every`, **in addition to** every system head. Keeping the
    /// system heads means turning the interval up never takes away a
    /// label the reader could already see. Values < 1 are treated as 1.
    ///
    /// `.interval(every: 1)` labels every measure; use `.everyMeasure`.
    case interval(every: Int)

    /// A label above every measure.
    public static let everyMeasure = MeasureNumberPolicy.interval(every: 1)

    /// Whether the measure at `displayedNumber` carries a label.
    ///
    /// `isSystemStart` wins under every policy, so the caller does not
    /// have to special-case the head of a system.
    public func drawsLabel(displayedNumber: Int, isSystemStart: Bool) -> Bool {
        if isSystemStart { return true }
        switch self {
        case .systemStart:
            return false
        case let .interval(every):
            return displayedNumber.isMultiple(of: max(1, every))
        }
    }
}

/// Tunable knobs for `ScoreView`. v1 intentionally keeps this small —
/// layout is driven by the view's available width and these values.
public struct ScoreViewOptions: Sendable, Equatable {
    /// Height of one five-line staff in points. Defaults to 28 pt
    /// (roughly rastral 3).
    public var staffSize: CGFloat
    /// Vertical gap between systems (lines of music) in points.
    public var systemGap: CGFloat
    /// When true, measures wrap to the view's available width.
    /// When false, the layout emits a single long system and the caller is
    /// expected to wrap the `ScoreView` in a `ScrollView(.horizontal)`.
    public var wrapToViewWidth: Bool
    /// When true, the layout reserves space for `Score.titleFrame`
    /// (a `<VBox>` in MuseScore) above the first system and the
    /// renderer paints title / subtitle / composer text inside it.
    /// Off by default for the horizontal scroll layout, where a
    /// page-style title block doesn't fit the editing flow.
    public var includeTitleFrame: Bool
    /// How to consume authored `<LayoutBreak>` markup. Default
    /// `.honor` reproduces behavior from before this option existed.
    public var breakPolicy: LayoutBreakPolicy
    /// Which `<LayoutBreak>` indicator badges to draw over each
    /// system as authoring hints. Default `.all` matches behavior
    /// from before this option existed. Has no effect on PDF
    /// export — `PDFExporter` always passes `.none`.
    public var breakIndicatorVisibility: BreakIndicatorVisibility
    /// Visual scale factor applied to grace-note glyphs (notehead +
    /// stem + flag) relative to a main chord. MuseScore's
    /// `Sid::graceNoteMag` default is 0.7; we use 0.6 to stay
    /// closer to the historical "Petrucci" look used in Bravura.
    public var graceNoteMag: CGFloat
    /// Visual scale factor for small / cue noteheads (`<small>1`
    /// on a Chord or Note). MuseScore's `Sid::smallNoteMag` default
    /// is 0.7 (70% of normal notehead size).
    public var smallNoteMag: CGFloat
    /// Multi-measure rest collapse policy. Default `.disabled` matches
    /// pre-existing behavior — every rest measure renders individually.
    public var multiMeasureRest: MultiMeasureRestPolicy
    /// MuseScore "Show Invisible". When true, elements with
    /// `visible == false` are still laid out and tagged invisible so
    /// renderers gray them (`#808080` on white = 50% opacity). When
    /// false (print behavior, the default), invisible elements are
    /// dropped entirely.
    ///
    /// **Coverage** — element families and how this toggle applies:
    ///
    /// - **Fully honored (visible+invisible routing, slot preserved):**
    ///   `Tempo`, `StaffText`, `Swing`, `Harmony`, `Clef`,
    ///   `KeySignature`, `TimeSignature`, `BarLine`, `Dynamic`,
    ///   `Fermata`, `Lyric` (per-verse), `RehearsalMark`,
    ///   `Chord.visible` (chord-level, routes whole chord including
    ///   stem/flag/beam), per-`Note` visibility within a visible chord
    ///   (per-notehead gray/skip — accompanying ledger lines follow
    ///   the notehead; stem/beam unaffected, matches MuseScore),
    ///   `Chord.stemVisible` (MSCX `<Stem><visible>`; stem + flag glyph
    ///   suppressed when false; beam suppression via `<Beam><visible>`
    ///   is separate future work), `Arpeggio`.
    /// - **Partial — spanners:**
    ///   `Spanner.visible == false` round-trips, and layout drops
    ///   hidden spanners. The invisible-container routing (so toggle-on
    ///   grays them) is not yet wired. Tracked as follow-up.
    /// - **Out of scope:**
    ///   MusicXML's `print-object="no"` is not yet ingested into
    ///   `ElementProperties.visible`. MIDI is unaffected by visibility
    ///   regardless of the toggle — `Note.play` governs playback.
    ///
    /// Default: `false` (print behavior).
    public var showsInvisibleElements: Bool
    /// How often a measure-number label is engraved. Default
    /// `.systemStart` matches behavior from before this option existed.
    public var measureNumbers: MeasureNumberPolicy
    /// Whether sung text is engraved at all.
    ///
    /// This is a HOST DISPLAY CHOICE, not MuseScore's per-element
    /// `visible` flag: when false the whole lyric row is removed —
    /// syllables, the hyphens between them and the melisma rules that
    /// follow them — and nothing is routed to the invisible container
    /// either, so `showsInvisibleElements` cannot bring it back. The
    /// resulting document is genuinely SHORTER, which is what a caller
    /// reserving space for a fixed-height notation strip depends on.
    ///
    /// Default: `true` (behavior from before this option existed).
    public var lyricsVisible: Bool
    /// Multiplier on every lyric size the engine computes, a host display choice like `lyricsVisible`.
    ///
    /// A value that is not finite or not positive reads as `1`. Default: `1` (behavior from before this option
    /// existed).
    public var lyricsScale: CGFloat
    /// Pins the width the vertical (wrapping) layout wraps to,
    /// instead of following the view's container.
    ///
    /// When non-nil and `wrapToViewWidth` is true, systems wrap to
    /// this width regardless of how wide the view actually is; the
    /// rendered view is then wider or narrower than its container
    /// and the host is expected to zoom / scroll it. This is what
    /// keeps a page-shaped engraving stable while a window is
    /// resized — MuseScore's continuous-vertical mode does the same
    /// thing, fixing the width to the page width and letting zoom
    /// absorb the difference (`pagelayout.cpp:392`).
    ///
    /// Ignored when `wrapToViewWidth` is false (horizontal mode
    /// derives its width from the music, not from a container).
    ///
    /// `PagedScoreView` always wraps — a page is wrapped by definition
    /// — regardless of `wrapToViewWidth`, so it honors this width
    /// unconditionally. A width wider than the page view is clipped;
    /// that view has no horizontal scroll.
    ///
    /// Default: `nil` (follow the container, the behavior from
    /// before this option existed).
    public var fixedLayoutWidth: CGFloat?
    /// Host-overridable engraving distances. `.standard` preserves the
    /// layout engine's historical spacing and document margins.
    public var spacing: EngravingSpacing
    /// Whether a system leaves out the staves the score asks to hide while they are empty — MuseScore's "Hide empty
    /// staves" (`ScoreStyle.hideEmptyStaves`, `Part.hideWhenEmpty`, `Staff.hideWhenEmpty`;
    /// `SystemLayout::hideEmptyStaves`, `rendering/score/systemlayout.cpp:671-742`). Which measures form a system is
    /// decided before, so turning it off only puts the staves back. A system that hides a staff has no row for it:
    /// `LayoutSystem.flatIndex(for:)` returns nil there.
    ///
    /// Default: `true`, as MuseScore draws the score. A score that sets none of the keys hides nothing either way.
    public var hidesEmptyStaves = true
    /// Where a host's editing caret is, when it should never be on a staff the page leaves out: the system holding
    /// `measureIndex` that would hide `staff` (`hidesEmptyStaves`) draws every staff instead. Every other system hides
    /// as before. Only that one system's staves change, so it is no part of the layout cache's keys — each system's
    /// own decision is — and a caret moving through the score lays out again only the systems it opens or closes.
    ///
    /// Default: `nil`.
    public var revealedStaff: RevealedStaff?

    /// A staff in one measure (`ScoreViewOptions.revealedStaff`).
    public struct RevealedStaff: Sendable, Equatable {
        public var staff: StaffAddress
        public var measureIndex: Int

        public init(staff: StaffAddress, measureIndex: Int) {
            self.staff = staff
            self.measureIndex = measureIndex
        }
    }

    /// `lyricsScale` as the engine reads it: anything not finite and positive reads as `1`.
    var layoutLyricsScale: CGFloat {
        lyricsScale.isFinite && lyricsScale > 0 ? lyricsScale : 1
    }

    /// These options as the layout cache compares them: without `revealedStaff`, whose effect each system's own
    /// shown-staves decision already carries.
    var cacheKey: ScoreViewOptions {
        var key = self
        key.revealedStaff = nil
        return key
    }

    public init(
        staffSize: CGFloat = 28,
        systemGap: CGFloat = 40,
        wrapToViewWidth: Bool = true,
        includeTitleFrame: Bool = true,
        breakPolicy: LayoutBreakPolicy = .honor,
        breakIndicatorVisibility: BreakIndicatorVisibility = .all,
        graceNoteMag: CGFloat = 0.6,
        smallNoteMag: CGFloat = 0.7,
        multiMeasureRest: MultiMeasureRestPolicy = .disabled,
        showsInvisibleElements: Bool = false,
        measureNumbers: MeasureNumberPolicy = .systemStart,
        lyricsVisible: Bool = true,
        lyricsScale: CGFloat = 1,
        fixedLayoutWidth: CGFloat? = nil,
        spacing: EngravingSpacing = .standard,
    ) {
        self.staffSize = staffSize
        self.systemGap = systemGap
        self.wrapToViewWidth = wrapToViewWidth
        self.includeTitleFrame = includeTitleFrame
        self.breakPolicy = breakPolicy
        self.breakIndicatorVisibility = breakIndicatorVisibility
        self.graceNoteMag = graceNoteMag
        self.smallNoteMag = smallNoteMag
        self.multiMeasureRest = multiMeasureRest
        self.showsInvisibleElements = showsInvisibleElements
        self.measureNumbers = measureNumbers
        self.lyricsVisible = lyricsVisible
        self.lyricsScale = lyricsScale
        self.fixedLayoutWidth = fixedLayoutWidth
        self.spacing = spacing
    }
}
