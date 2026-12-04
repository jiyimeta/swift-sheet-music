import SheetMusicFoundation

/// A single staff inside a `Part`. Unifies what was previously split
/// across `StaffDeclaration` (rendering hints, defaultClef) and
/// `StaffContent` (measures). Lives nested under its owning `Part`,
/// so order in `Part.staves` defines display order and identity.
///
/// C++: combines `mu::engraving::Staff` and the per-staff measure
/// chain that hangs off `Score`. The mscx file format keeps these
/// physically separated (`<Part><Staff id="N">` declares; top-level
/// `<Staff id="N">` carries measures). They are paired by id in the
/// decoder; the model collapses the split.
public struct Staff: Sendable, Equatable {
    /// MuseScore `<StaffType><name>` (e.g. "stdNormal").
    public var staffType: String
    /// MuseScore `<StaffType group="…">` (e.g. "pitched", "percussion").
    public var group: String
    /// MuseScore `<StaffType><lines>` — how many staff lines are drawn.
    /// 5 for a standard staff, 1 / 3 for percussion, 6 for TAB.
    /// Valid range 1...16; the MSCX decoder clamps and warns.
    ///
    /// Note this does NOT move noteheads: MuseScore's
    /// `Note::updateRelLine` ignores `StaffType::lines()`, so a note's
    /// position stays anchored to the top line regardless. Only the
    /// staff's drawn height and its ledger-line bounds depend on it.
    public var lineCount: Int
    /// MuseScore `<defaultClef>` (e.g. "G", "F", "PERC"). Layout
    /// engines synthesize the opening clef from this when the first
    /// content measure lacks an explicit `<Clef>`.
    public var defaultClefType: String?
    /// MuseScore `<bracket>` children of `<Staff>`, in document order.
    /// Each item anchors one bracket / brace whose span extends
    /// downward from this staff. Empty by default; callers that need
    /// auto-derivation from instrument family must populate this list
    /// themselves before handing the `Score` to the layout engine.
    public var brackets: [BracketItem]
    /// MuseScore `<Part><Staff><isStaffVisible>` — false when the file hides this one staff of its part in the score:
    /// the eye beside a staff in MuseScore 4's Instruments panel, as on a piano with only the right hand shown. The
    /// per-staff sibling of `Part.isVisibleInScore`, and like it a statement about the file, not an instruction to the
    /// layout: the engine draws every staff it is given, and a host that honors the flag drops the staff itself (see
    /// `Score.authoredHiddenStaffAddresses`). The staff still plays.
    public var isVisibleInScore: Bool
    /// MuseScore `<Part><Staff><hideWhenEmpty>` — whether this staff is hidden from a system in which it is empty,
    /// whatever its part and the score's style say: `on` hides it, `off` always shows it, `auto` (the default) leaves
    /// it to `Part.hideWhenEmpty` and `ScoreStyle.hideEmptyStaves` (`computeHideMode`,
    /// `rendering/score/systemlayout.cpp:545-600`). C++: `Staff::hideWhenEmpty()` (`dom/staff.h:299`).
    public var hideWhenEmpty: AutoOnOff = .auto
    /// MuseScore `<Part><Staff><showIfSystemEmpty>` — when hiding would leave a system with no staff at all, this
    /// staff comes back (`SystemLayout::hideEmptyStaves`, `rendering/score/systemlayout.cpp:722-741`); without any such
    /// staff the system keeps its first one. C++: `Staff::showIfEntireSystemEmpty()`.
    public var showIfSystemEmpty = false
    /// The concert key (sharps positive, `KeySignature.concertKey`'s scale) in force before the staff's first
    /// key-signature element: what `Score.activeKey(staff:measureIndex:)`, the layout's key carry and MIDI's key
    /// timeline start from.
    ///
    /// Display state, set only by the display transforms (`Score.writtenPitchView()`, `Score.transposed(bySemitones:)`)
    /// on the staves they shift, so it is 0 on every stored score. It exists because a C-major staff often has no key
    /// element at all — MuseScore saves none for a key of 0, and the MSCX encoder mirrors it — and a view that moves
    /// such a staff into D major has no element to rewrite: without it the notes are spelled in D while the page draws
    /// and reports C. Like `defaultClefType` it stands in for a declaration the first bar lacks; unlike it, no encoder,
    /// decoder, wire projection or fingerprint reads or writes it.
    ///
    /// Read-only outside this module, and not an initializer parameter: set on a stored score it would move
    /// `activeKey` and every edit planned against it, then be dropped on save.
    public internal(set) var openingKey = 0
    /// The staff's bars. Any change to them drops the remembered measure durations
    /// (`Staff+MeasureDurationCache.swift`).
    ///
    /// A `_modify` over `storedMeasures` rather than a `didSet`, so that `measures[i].… = x` stays in place. A
    /// `didSet` — even an empty one — made every such write from another module (folino, or any target of this package
    /// but Core) copy the whole array first: 1.2 µs a write at 200 bars and 15 µs at 2000, against about 25 ns
    /// whatever the size with `_modify` (measured 2026-11-19, `swiftc -O`, the write and the type in two modules).
    public var measures: [Measure] {
        @inlinable get { storedMeasures }
        set {
            storedMeasures = newValue
            timingCache = StaffTimingCache()
        }
        _modify {
            defer { timingCache = StaffTimingCache() }
            yield &storedMeasures
        }
    }

    /// Storage of `measures`. Written only through `measures`, whose setter and `_modify` drop `timingCache`; a direct
    /// write here would leave the remembered durations stale.
    @usableFromInline var storedMeasures: [Measure]

    /// The effective measure durations of `measures`, built on first use (`measureDurations`). Not part of the value:
    /// its `==` is always true.
    var timingCache = StaffTimingCache()
    /// Source markup inside this staff declaration's `<StaffType>`
    /// that the model does not represent.
    public var staffTypePreservedMarkup: [PreservedXML] = []
    /// Source markup under the staff declaration that the model does
    /// not represent, kept so that read → write does not delete it.
    public var preservedMarkup: [PreservedXML] = []

    public init(
        staffType: String = "stdNormal",
        group: String = "pitched",
        lineCount: Int = 5,
        defaultClefType: String? = nil,
        brackets: [BracketItem] = [],
        isVisibleInScore: Bool = true,
        measures: [Measure] = [],
        staffTypePreservedMarkup: [PreservedXML] = [],
        preservedMarkup: [PreservedXML] = [],
    ) {
        self.staffType = staffType
        self.group = group
        self.lineCount = lineCount
        self.defaultClefType = defaultClefType
        self.brackets = brackets
        self.isVisibleInScore = isVisibleInScore
        storedMeasures = measures
        self.staffTypePreservedMarkup = staffTypePreservedMarkup
        self.preservedMarkup = preservedMarkup
    }
}
