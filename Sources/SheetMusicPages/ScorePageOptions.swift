import SheetMusicBridgeCore
import SheetMusicCore
import SheetMusicLayout

/// How `ScorePages.compute` lays a score out and pages it: the display options a portable host passes, typed.
///
/// One property per field of the options the Android bridge carries (the web bridge carries a subset of them), with
/// the same meaning and the same defaults, so a Windows host lays a score out exactly as they do. Where those options
/// say "no opinion" (the engine's own default, or one derived from another option) the property is optional, and `nil`
/// is that: set it only to override.
public struct ScorePageOptions: Sendable, Equatable {
    /// The page model.
    public enum Mode: Sendable, Hashable, CaseIterable {
        /// One continuous page wrapped to the page width, the title block included, as tall as the music.
        case vertical
        /// One single-system page at the score's natural width, no title block.
        case horizontal
        /// Wrapped like `.vertical`, then split into pages of the page height.
        case page
    }

    /// Engraving distances, in staff spaces except `systemStretch` (a unitless ratio) — `EngravingSpacing`'s fields,
    /// each optional: `nil` keeps the engine's own value (`EngravingSpacing.standard`). The margins are
    /// `EngravingMargins`' four.
    public struct Spacing: Sendable, Equatable {
        public var minNoteDistance: Double?
        public var spacePerQuarter: Double?
        public var systemStretch: Double?
        public var marginTop: Double?
        public var marginLeading: Double?
        public var marginBottom: Double?
        public var marginTrailing: Double?
        public var firstSystemIndent: Double?
        public var continuationSystemIndent: Double?
        public var minStaffGap: Double?
        public var systemVerticalPadding: Double?

        public init(
            minNoteDistance: Double? = nil,
            spacePerQuarter: Double? = nil,
            systemStretch: Double? = nil,
            marginTop: Double? = nil,
            marginLeading: Double? = nil,
            marginBottom: Double? = nil,
            marginTrailing: Double? = nil,
            firstSystemIndent: Double? = nil,
            continuationSystemIndent: Double? = nil,
            minStaffGap: Double? = nil,
            systemVerticalPadding: Double? = nil,
        ) {
            self.minNoteDistance = minNoteDistance
            self.spacePerQuarter = spacePerQuarter
            self.systemStretch = systemStretch
            self.marginTop = marginTop
            self.marginLeading = marginLeading
            self.marginBottom = marginBottom
            self.marginTrailing = marginTrailing
            self.firstSystemIndent = firstSystemIndent
            self.continuationSystemIndent = continuationSystemIndent
            self.minStaffGap = minStaffGap
            self.systemVerticalPadding = systemVerticalPadding
        }
    }

    public var mode: Mode
    /// Height of one five-line staff, in points.
    public var staffSize: Double
    /// Whether runs of rest measures collapse into one multi-measure rest (of at least `multiMeasureRestMinimum`).
    public var collapsesMultiMeasureRests: Bool
    /// MuseScore's "Show Invisible": invisible elements are laid out and drawn gray rather than dropped.
    public var showsInvisibleElements: Bool
    /// Whether what `showsInvisibleElements` laid out is drawn. `false` keeps those elements' room and draws nothing
    /// in it, as Apple prints a score its reader shows with invisible elements; `true` (the default) draws them gray.
    /// No effect without `showsInvisibleElements`. Not part of the options the Android bridge carries.
    public var drawsInvisibleElements: Bool
    /// Staves left out of the layout, addressed in the score passed to `compute`.
    public var hiddenStaves: Set<StaffAddress>
    /// Opening-clef overrides, as `Score.applying(clefOverrides:)` takes them: the raw clef type by staff, addressed
    /// in the score passed to `compute` (the overrides are applied before `hiddenStaves` are dropped).
    public var clefOverrides: [StaffAddress: String]
    /// Whole-score notation transposition in semitones, clamped to −12…+12. The notation only: transposed playback is
    /// the playback engine's `setTranspose(semitones:)`.
    public var transposeSemitones: Int
    /// Whether sung text is engraved at all. Hiding it removes the whole row (hyphens and melisma lines included) and
    /// makes the layout shorter; `showsInvisibleElements` does not bring it back.
    public var showsLyrics: Bool
    /// Multiplier on every lyric size (`ScoreViewOptions.lyricsScale`); `1` is the engine's own size. The wire carries
    /// it only when it differs from `1`.
    public var lyricsScale: Double
    /// How authored `<LayoutBreak>` markup is consumed; `nil` is the engine's default (`.honor`).
    public var breakPolicy: LayoutBreakPolicy?
    /// The fewest consecutive rest measures that collapse, when `collapsesMultiMeasureRests` is on; below 2 reads as 2.
    public var multiMeasureRestMinimum: Int
    /// How often a measure number is engraved; a system head always carries one.
    public var measureNumbers: MeasureNumberPolicy
    /// Vertical gap between systems, in points; `nil` (or a value ≤ 0) derives it from the staff: `staffSize × 1.25`.
    public var systemGapPoints: Double?
    /// Whether the title block is laid out; `nil` decides from the mode (off in `.horizontal`, on otherwise).
    public var includesTitleFrame: Bool?
    /// Which break-indicator badges the layout asks for. No effect on the pages yet: the badges are an overlay the
    /// Apple renderer draws over the score, not part of the draw program.
    public var breakIndicatorVisibility: BreakIndicatorVisibility
    /// Scale of grace-note glyphs; `nil` (or a value ≤ 0) keeps the engine's default.
    public var graceNoteMag: Double?
    /// Scale of small and cue noteheads; `nil` (or a value ≤ 0) keeps the engine's default.
    public var smallNoteMag: Double?
    public var spacing: Spacing
    /// The paper margins of a `.page`-mode page; every other mode ignores them. `.zero`, the default, is the
    /// edge-to-edge page the Android reader draws. Not part of the options the Android bridge carries: `ScorePages`
    /// hands them to the layout beside those.
    public var pageMarginsMM: PageMarginsMM
    /// Where the host's editing caret is (`ScoreViewOptions.revealedStaff`): the system holding the measure that would
    /// hide the staff ("hide empty staves") draws every staff instead. `nil`, the default, reveals nothing. Addressed
    /// in the score the layout draws — `ScorePages.filteredScore`'s addresses, after `hiddenStaves`.
    public var revealedStaff: ScoreViewOptions.RevealedStaff?

    public init(
        mode: Mode = .vertical,
        staffSize: Double = 28,
        collapsesMultiMeasureRests: Bool = false,
        showsInvisibleElements: Bool = false,
        drawsInvisibleElements: Bool = true,
        hiddenStaves: Set<StaffAddress> = [],
        clefOverrides: [StaffAddress: String] = [:],
        transposeSemitones: Int = 0,
        showsLyrics: Bool = true,
        lyricsScale: Double = 1,
        breakPolicy: LayoutBreakPolicy? = nil,
        multiMeasureRestMinimum: Int = 2,
        measureNumbers: MeasureNumberPolicy = .systemStart,
        systemGapPoints: Double? = nil,
        includesTitleFrame: Bool? = nil,
        breakIndicatorVisibility: BreakIndicatorVisibility = .none,
        graceNoteMag: Double? = nil,
        smallNoteMag: Double? = nil,
        spacing: Spacing = Spacing(),
        pageMarginsMM: PageMarginsMM = .zero,
        revealedStaff: ScoreViewOptions.RevealedStaff? = nil,
    ) {
        self.mode = mode
        self.staffSize = staffSize
        self.collapsesMultiMeasureRests = collapsesMultiMeasureRests
        self.showsInvisibleElements = showsInvisibleElements
        self.drawsInvisibleElements = drawsInvisibleElements
        self.hiddenStaves = hiddenStaves
        self.clefOverrides = clefOverrides
        self.transposeSemitones = transposeSemitones
        self.showsLyrics = showsLyrics
        self.lyricsScale = lyricsScale
        self.breakPolicy = breakPolicy
        self.multiMeasureRestMinimum = multiMeasureRestMinimum
        self.measureNumbers = measureNumbers
        self.systemGapPoints = systemGapPoints
        self.includesTitleFrame = includesTitleFrame
        self.breakIndicatorVisibility = breakIndicatorVisibility
        self.graceNoteMag = graceNoteMag
        self.smallNoteMag = smallNoteMag
        self.spacing = spacing
        self.pageMarginsMM = pageMarginsMM
        self.revealedStaff = revealedStaff
    }

    /// Vertical mode at a 28 pt staff with every other option at its default: what the portable bridges lay out with
    /// when a host passes no options.
    public static var `default`: ScorePageOptions {
        ScorePageOptions()
    }
}

/// Paper margins around a `.page`-mode page, in millimetres, for `ScorePageOptions.pageMarginsMM`.
///
/// With margins a page is a sheet of paper, as the Apple page deck draws it: the score is engraved into the page width
/// less `leading` and `trailing`, cut into pages by the page height less `top` and `bottom`, and drawn `leading` right
/// of and `top` below each page's top-left corner. When the music comes out wider than that printable width (a measure
/// wider than the line) every page widens to the widest system plus both side margins, so nothing is drawn off the
/// paper; `ScorePages.pageSizeMM(_:)` reports the widened size. The height never changes. `.zero` is the edge-to-edge
/// page: the full page width, the music from the top-left corner, and never widened.
public struct PageMarginsMM: Sendable, Equatable {
    public var top: Double
    public var leading: Double
    public var bottom: Double
    public var trailing: Double

    public init(top: Double, leading: Double, bottom: Double, trailing: Double) {
        self.top = top
        self.leading = leading
        self.bottom = bottom
        self.trailing = trailing
    }

    /// No margins: the edge-to-edge page.
    public static let zero = PageMarginsMM(top: 0, leading: 0, bottom: 0, trailing: 0)

    /// `margin` on every side. Apple's page deck uses half an inch, `uniform(12.7)`, on A4 (210 x 297).
    public static func uniform(_ margin: Double) -> PageMarginsMM {
        PageMarginsMM(top: margin, leading: margin, bottom: margin, trailing: margin)
    }
}

extension PageMarginsMM {
    /// These margins as the layout bridge takes them.
    var bridge: LayoutBridge.PageMargins {
        LayoutBridge.PageMargins(top: top, leading: leading, bottom: bottom, trailing: trailing)
    }
}

// MARK: - The wire

extension ScorePageOptions {
    /// These options as the bridge reads them. Staves and clef overrides go in address order, so equal options give
    /// equal wires.
    package func wire() -> LayoutOptionsWire {
        let hidden: [HiddenStaffWire] = hiddenStaves.sorted().map { address in
            HiddenStaffWire(
                partIndex: Int32(clamping: address.partIndex),
                staffIndexInPart: Int32(clamping: address.staffIndexInPart),
            )
        }
        let clefs: [ClefOverrideWire] = clefOverrides.sorted { $0.key < $1.key }.map { address, rawType in
            ClefOverrideWire(
                partIndex: Int32(clamping: address.partIndex),
                staffIndexInPart: Int32(clamping: address.staffIndexInPart),
                rawType: rawType,
            )
        }
        return LayoutOptionsWire(
            layoutMode: mode.wire.rawValue,
            staffSize: staffSize,
            collapseMultiMeasureRests: collapsesMultiMeasureRests ? 1 : 0,
            showsInvisibleElements: showsInvisibleElements ? 1 : 0,
            hiddenStaves: hidden,
            clefOverrides: clefs,
            transposeSemitones: Int32(clamping: transposeSemitones),
            showsLyrics: showsLyrics ? 1 : 0,
            breakPolicyRaw: breakPolicy.map(Self.breakPolicyRaw) ?? 0,
            multiMeasureRestMinimum: Int32(clamping: multiMeasureRestMinimum),
            measureNumberInterval: Self.measureNumberInterval(measureNumbers),
            systemGapPoints: systemGapPoints ?? 0,
            includeTitleFrameRaw: includesTitleFrame.map { $0 ? UInt8(1) : 0 } ?? 2,
            breakIndicatorVisibilityRaw: Self.breakIndicatorVisibilityRaw(breakIndicatorVisibility),
            graceNoteMag: graceNoteMag ?? 0,
            smallNoteMag: smallNoteMag ?? 0,
            spacing: spacing.wire(),
            revealedStaff: revealedStaff.map { revealed in
                RevealedStaffWire(
                    partIndex: Int32(clamping: revealed.staff.partIndex),
                    staffIndexInPart: Int32(clamping: revealed.staff.staffIndexInPart),
                    measureIndex: Int32(clamping: revealed.measureIndex),
                )
            },
            lyricsScale: lyricsScale == 1 ? nil : lyricsScale,
        )
    }

    /// `LayoutOptionsWire.breakPolicy` read backwards; `0`, "no opinion", is `nil`.
    private static func breakPolicyRaw(_ policy: LayoutBreakPolicy) -> UInt8 {
        switch policy {
        case .honor: 1
        case .ignoreSystemBreaks: 2
        case .ignoreAll: 3
        }
    }

    /// `LayoutOptionsWire.measureNumberPolicy` read backwards. An interval below 1 is 1, as the policy reads it.
    private static func measureNumberInterval(_ policy: MeasureNumberPolicy) -> Int32 {
        switch policy {
        case .systemStart: 0
        case let .interval(every): Int32(clamping: max(1, every))
        }
    }

    /// `LayoutOptionsWire.breakIndicatorVisibility` read backwards.
    private static func breakIndicatorVisibilityRaw(_ visibility: BreakIndicatorVisibility) -> UInt8 {
        switch visibility {
        case .none: 0
        case .pageOnly: 1
        case .all: 2
        }
    }
}

extension ScorePageOptions.Mode {
    var wire: LayoutOptionsWire.Mode {
        switch self {
        case .vertical: .vertical
        case .horizontal: .horizontal
        case .page: .page
        }
    }
}

extension ScorePageOptions.Spacing {
    /// `nil` when no field is set: the wire's own "engine defaults", which an all-`nil` struct means as well.
    func wire() -> EngravingSpacingWire? {
        guard self != Self() else { return nil }
        return EngravingSpacingWire(
            minNoteDistance: minNoteDistance,
            spacePerQuarter: spacePerQuarter,
            systemStretch: systemStretch,
            marginTop: marginTop,
            marginLeading: marginLeading,
            marginBottom: marginBottom,
            marginTrailing: marginTrailing,
            firstSystemIndent: firstSystemIndent,
            continuationSystemIndent: continuationSystemIndent,
            minStaffGap: minStaffGap,
            systemVerticalPadding: systemVerticalPadding,
        )
    }
}
