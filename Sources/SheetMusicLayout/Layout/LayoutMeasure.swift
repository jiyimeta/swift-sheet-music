#if canImport(CoreGraphics)
    import CoreGraphics
#endif
import SheetMusicCore

public struct LayoutMeasure: Sendable, Equatable {
    /// 0-based score-wide measure index. Identifies which measure of
    /// `score.allStaves[*].staff.measures` this layout entry corresponds to,
    /// independent of the system that wrapping placed it in.
    public let measureIndex: Int
    /// Measure-local origin within its `LayoutSystem`.
    public let origin: CGPoint
    /// Width of the measure (including barline space).
    public let width: CGFloat
    /// Per-staff elements (aggregated). Origins inside `elements` are
    /// relative to the measure origin.
    public let elements: [LayoutElement]
    /// Top-left markers (segno, coda, fine, toCoda).
    public let markers: [LayoutElement]
    /// Bottom-right jumps (D.C., D.S.).
    public let jumps: [LayoutElement]
    /// `<LayoutBreak>line` on the source `Measure`. Render-time
    /// indicators (UI) consult this; layout has already applied
    /// the break by ending the system at this measure.
    public let lineBreak: Bool
    /// `<LayoutBreak>page` on the source `Measure`. The exporter's
    /// pagination uses this to force a page boundary; UI indicator
    /// overlay also consults it.
    public let pageBreak: Bool
    /// Cross-staff aggregated tick → measure-local X map produced by
    /// `LayoutEngine.tickColumns` during placement. Spanner anchoring
    /// consults this to position partial-measure spanners (an 8va
    /// covering only the last chord, a slur starting mid-measure, …)
    /// at the actual chord X rather than the measure's left edge.
    /// Empty for measures with no timed content.
    public let tickColumns: [Int: CGFloat]
    /// When non-nil, this layout measure renders as a multi-measure-rest
    /// H-bar covering `multiMeasureRest!` source measures. The
    /// `elements` array carries the H-bar `LayoutElement` plus the
    /// trailing barline; no chord/rest elements are emitted. Nil for
    /// every normal measure.
    public let multiMeasureRest: Int?
    /// Whether a full-measure rest (`NoteDuration.measure`) in this bar draws as the breve rest: MuseScore draws it so
    /// once the bar holds two whole notes or more (`Rest::isBreveRest`, `Rest::getSymbol`), and as the whole rest
    /// below that. The element keeps `.measure` — the cursor and the range box read it as the bar-filling rest — so
    /// a renderer asks this instead. `LayoutEngine.measureRestBase(in:)` is the rule.
    public let measureRestsAreBreves: Bool
    /// Elements whose source is hidden (`visible == false`) but emitted
    /// anyway because `showsInvisibleElements` is on. Renderers draw these
    /// at 50 % opacity (MuseScore `#808080` on white). Empty in print
    /// layout. Origins follow the same convention as `elements`.
    public let invisibleElements: [LayoutElement]
    /// Per-staff, per-tick minimum (highest) Y of chord noteheads in this measure, across that staff's voices. Y
    /// values are system-level (Y-down): smaller = higher on screen. Populated by `buildSystem` from each staff's
    /// placed chord elements so vibrato autoplace can push the spanner above its own staff's high notes. A staff with
    /// no timed chords here has no entry; empty for multi-measure-rest measures.
    ///
    /// Keyed by staff because the one reader must see only its own staff: a map aggregated across every staff lifted
    /// a vibrato on a lower staff above the system's top staff whenever that staff held the higher note.
    public let chordNorthByStaff: [StaffAddress: [Int: CGFloat]]
    /// Horizontal ink extent of every dynamic placed in this measure,
    /// tagged with the staff it belongs to and the tick it is anchored
    /// at. Populated by `buildSystem` while the per-staff element
    /// buffers are still separate — that is the only point where both
    /// facts are known, since `elements` aggregates every staff and a
    /// `LayoutElement` carries no tick.
    ///
    /// Consumed by `LayoutEngine.attachSpanners` to reserve room
    /// between a hairpin and the dynamic at its own start / end tick
    /// (MuseScore `TLayout::manageHairpinSnapping`). Empty when the
    /// measure has no dynamics.
    public let dynamicExtents: [DynamicExtent]
    /// The rests the first voice of a measure-repeat group's bar holds under the group's sign, on every staff of the
    /// system — never drawn (MuseScore's `skipMeasureRepeatRests`), so nothing in `elements` names them. A click in a
    /// group bar the sign does not stand in selects one as a range of one (the bar's only slot), and the range box
    /// reads this to draw it across the bar, as it draws a measure rest. Empty outside a group.
    public let measureRepeatRests: [RestID]

    /// One dynamic's horizontal ink span, in measure-local X.
    public struct DynamicExtent: Sendable, Equatable {
        /// The staff's index in `Score.allStaves` — score-wide, the index a spanner anchor names its staff by. It is
        /// an index into `LayoutSystem.staffOrigins` only while the system draws every staff; one that hides staves
        /// as empty has fewer rows (`LayoutSystem.flatIndex(for:)`).
        public let staffIndex: Int
        /// Tick within the measure the dynamic is anchored at.
        public let tick: Int
        public let minX: CGFloat
        public let maxX: CGFloat

        public init(
            staffIndex: Int, tick: Int, minX: CGFloat, maxX: CGFloat,
        ) {
            self.staffIndex = staffIndex
            self.tick = tick
            self.minX = minX
            self.maxX = maxX
        }
    }

    public init(
        measureIndex: Int,
        origin: CGPoint,
        width: CGFloat,
        elements: [LayoutElement],
        markers: [LayoutElement] = [],
        jumps: [LayoutElement] = [],
        lineBreak: Bool = false,
        pageBreak: Bool = false,
        tickColumns: [Int: CGFloat] = [:],
        multiMeasureRest: Int? = nil,
        invisibleElements: [LayoutElement] = [],
        chordNorthByStaff: [StaffAddress: [Int: CGFloat]] = [:],
        dynamicExtents: [DynamicExtent] = [],
        measureRestsAreBreves: Bool = false,
        measureRepeatRests: [RestID] = [],
    ) {
        self.measureRestsAreBreves = measureRestsAreBreves
        self.measureRepeatRests = measureRepeatRests
        self.measureIndex = measureIndex
        self.origin = origin
        self.width = width
        self.elements = elements
        self.markers = markers
        self.jumps = jumps
        self.lineBreak = lineBreak
        self.pageBreak = pageBreak
        self.tickColumns = tickColumns
        self.multiMeasureRest = multiMeasureRest
        self.invisibleElements = invisibleElements
        self.chordNorthByStaff = chordNorthByStaff
        self.dynamicExtents = dynamicExtents
    }

    /// Everything this measure DRAWS, visible ink first: `elements`, then `invisibleElements`.
    ///
    /// What the hit test walks, and what a "where is this drawn" lookup scans. A hidden element is still ON THE
    /// PAGE whenever the host engraves with `ScoreViewOptions.showsInvisibleElements` on — greyed, but there to
    /// be read — and something a reader can see has to be something a reader can click. Hiding a lyric or a
    /// staff text otherwise made it unselectable, leaving undo as the only way back (user report, 2026-09-18).
    ///
    /// **Nothing new becomes clickable in print-like rendering.** `invisibleElements` is filled only when that
    /// option is on: with it off, placement drops a hidden element instead of parking it. So this IS `elements`
    /// there, sharing its storage rather than copying it.
    ///
    /// **Visible ink first is the priority rule.** Every rung takes its first match in this order, so a visible
    /// element still wins a point an invisible one also claims.
    ///
    /// `markers` and `jumps` stay out. They are separate containers with their own place in the
    /// engraved-element rung's order (`ScoreHitTester.hitElement`), and folding them in here would move that
    /// order. Internal for the same reason: a renderer must keep the two apart to grey one of them, so the
    /// merged list answers a question only selection asks.
    var drawnElements: [LayoutElement] {
        invisibleElements.isEmpty ? elements : elements + invisibleElements
    }

    /// Whether `other` would draw identically to this measure's per-measure
    /// `CALayer` container content once translated to its own `origin.x`.
    ///
    /// Compares everything `SheetMusicUI`'s CALayer renderer reads to build
    /// a measure's visible content, except the horizontal origin: a
    /// measure that only slid sideways (because an earlier measure changed
    /// width) can have its layer container repositioned instead of
    /// rebuilt. `origin.y` IS compared — it participates in the
    /// per-element Y flip.
    ///
    /// Scoped to the CALayer path on purpose. `ScoreCanvas`, the SwiftUI
    /// `Canvas` renderer, redraws whole systems from scratch on every body
    /// evaluation and never consults this predicate; the sole caller is
    /// `MeasureLayerDiffPlanner.plan`.
    ///
    /// Also note what this predicate does NOT cover: hidden elements are
    /// drawn into a shared, system-level layer at absolute system X, so
    /// `invisibleElements` being equal here is not sufficient for a
    /// measure that moved. `MeasureLayerDiffPlanner.systemFrameIsUnchanged`
    /// carries that extra `origin.x` requirement.
    ///
    /// Deliberately excludes fields that either aren't renderer content or
    /// are already folded into the fields above by the time a renderer
    /// sees the measure:
    /// - `lineBreak` / `pageBreak` drive `BreakIndicatorOverlay`, a
    ///   separate SwiftUI overlay recomputed from the `LayoutSystem` on
    ///   every body evaluation — it never reads the layer tree this
    ///   predicate gates.
    /// - `tickColumns`, `chordNorthByStaff`, and `dynamicExtents` are
    ///   consumed only by `SheetMusicLayout`'s own spanner-anchoring and
    ///   autoplace passes, upstream of this measure; any effect they have
    ///   on what gets drawn is already baked into `elements` by this point.
    ///
    /// Cost is O(1) when the two values share array storage (the common
    /// case when the layout cache carried a measure forward) and O(content)
    /// otherwise. Correct either way.
    public func hasSameRenderContent(as other: LayoutMeasure) -> Bool {
        // Defensive, not load-bearing: the only caller
        // (`MeasureLayerDiffPlanner.plan`) looks `other` up BY
        // `measureIndex`, so this conjunct is always true there. It is
        // kept because the method is public API — a caller that pairs
        // measures some other way (by position in `LayoutSystem.measures`,
        // say) must not be told two different measures render alike. One
        // `Int` comparison is a negligible price for that.
        measureIndex == other.measureIndex
            && origin.y == other.origin.y
            && width == other.width
            && multiMeasureRest == other.multiMeasureRest
            && elements == other.elements
            && markers == other.markers
            && jumps == other.jumps
            && invisibleElements == other.invisibleElements
    }
}
