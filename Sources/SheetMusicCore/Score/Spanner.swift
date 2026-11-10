import SheetMusicFoundation

/// Generic spanner anchored at one tick and ending at a future tick (next measures away).
/// Subtypes mscx encodes here: Volta, Slur, HairPin, Pedal, etc.
/// For midi rendering we need at least Volta to drive repeat-list expansion.
/// C++: `mu::engraving::Spanner`.
public struct Spanner: Sendable, Equatable {
    public enum Kind: String, Sendable {
        case volta = "Volta"
        case slur = "Slur"
        case hairpin = "HairPin"
        case pedal = "Pedal"
        case ottava = "Ottava"
        case textLine = "TextLine"
        case glissando = "Glissando"
        case vibrato = "Vibrato"
        case trill = "Trill"
        case palmMute = "PalmMute"
        case letRing = "LetRing"
        case gradualTempoChange = "GradualTempoChange"
        /// The four guitar lines MuseScore writes as `<Spanner type="HarmonicMark|Rasgueado|PickScrape|WhammyBar">`;
        /// `chordTextLine` says which.
        case chordTextLine
        case other
    }

    public typealias Placement = SheetMusicCore.Placement

    public var kind: Kind
    public var rawType: String // original "type" attribute
    public var nextMeasuresOffset: Int // distance to the spanner end in measures
    /// MuseScore `<next><location><fractions>N/D</fractions></location></next>`
    /// inside a `<Spanner>`. Optional because most cross-measure
    /// spanners only emit `<measures>` (whole-measure offsets); the
    /// non-nil case is spanners that end mid-measure.
    public var nextFractionsOffset: Fraction?
    /// MuseScore `<next><location><grace>N</grace>` of a chord-anchored slur: the end is not the chord at the
    /// offsets above but the grace chord at index `N` of that chord's grace run. `nil` = the chord itself.
    ///
    /// `N` is MuseScore's `Chord::graceIndex()` — the grace's position in the run as the file lists it before the
    /// chord (`rw/read460/measureread.cpp`), which `Chord.grace(atMuseScoreGraceIndex:)` maps back to a slot:
    /// `graceNotesBefore` left to right, then `graceNotesAfter` right to left. `Location::toAbsolute` never offsets
    /// it, so it names the end grace outright rather than relative to anything.
    public var nextGraceIndex: Int?
    public var voltaEndings: [Int] // for Volta: the take-numbers (1, 2, …)
    /// Smallest volta ending number, or 0 when `voltaEndings` is
    /// empty. Mirrors `Volta::firstEnding` — the 0 case signals
    /// "no endings recorded" to jump processing
    /// (repeatlist.cpp:813-819).
    public var firstEnding: Int {
        voltaEndings.min() ?? 0
    }

    /// Largest volta ending number, or 0 when `voltaEndings` is
    /// empty. Mirrors `Volta::lastEnding` (repeatlist.cpp:821-828).
    public var lastEnding: Int {
        voltaEndings.max() ?? 0
    }

    /// Base element properties shared with every engravable element.
    /// Carries `<visible>`, `<color>`, `<offset>`, and `<placement>`; see
    /// `ElementProperties`.
    public var elementProperties: ElementProperties
    /// MuseScore `<visible>0</visible>` flag. When false the spanner
    /// is hidden — layout omits it entirely (no glyphs, no reserved
    /// space). Playback / MIDI continue to honor the spanner. Sugar over
    /// `elementProperties.visible`. Means visibility only: whether this
    /// is the begin or the end side of a pair is `isEndMarker`.
    public var visible: Bool {
        get { elementProperties.visible }
        set { elementProperties.visible = newValue }
    }

    /// True for the end side of a voice-level pair: the payload-less `<Spanner type="X"><prev>…</prev></Spanner>`
    /// MuseScore writes at the end tick (`ConnectorInfoWriter::write`, `connectorinfowriter.cpp:52-75`). It carries no
    /// glyph, plays nothing and re-encodes as a bare `<prev/>`. A begin side keeps its payload and `<next>` whether or
    /// not it is `visible`.
    ///
    /// Compatibility: not part of any wire format or `Codable` conformance. `Spanner.init` derives it from `visible`
    /// when the argument is absent (`visible: false` was how an end marker used to be spelled), and the MSCX decoder
    /// sets it from whether the wrapper has a payload child. The fingerprint hashes it only for a hidden begin side,
    /// so existing fingerprints do not move.
    public var isEndMarker: Bool

    /// MuseScore `<beginText>` — the label a line spanner prints at
    /// its left end. A `TextLineBase` property, so it can appear on
    /// any line-shaped spanner (`TextLine`, `PalmMute`, `LetRing`, …),
    /// and MuseScore only writes it when it differs from the style
    /// default. `nil` = "use whatever this spanner kind defaults to".
    /// C++: `mu::engraving::TextLineBase::beginText`.
    ///
    /// The value is MuseScore xml text (`<sym>keyboardPedalPed</sym>`, `<b>rit.</b>`): MuseScore escapes it on write,
    /// so it round-trips as characters. `RichText(xmlText:)` reads its formatting; a label drawn as plain text draws
    /// that `plainText`, never the tags.
    public var beginText: String?
    /// MuseScore `<continueText>` — the label a line spanner repeats at the start of each later system, a
    /// `TextLineBase` property like `beginText` and stored the same way (MuseScore xml text). `nil` = the style
    /// default.
    public var continueText: String?
    /// MuseScore `<endText>` — the label at the line's right end. Same storage as `beginText`.
    public var endText: String?
    /// MuseScore `<placement>` sugar over `elementProperties.placement`.
    /// See the shared field for absent-tag and styled-side semantics.
    public var placement: Placement? {
        get { elementProperties.placement }
        set { elementProperties.placement = newValue }
    }

    public var hairpin: HairpinPayload?
    /// MuseScore `<Ottava><subtype>8va</subtype></Ottava>` payload.
    /// Meaningful only when `kind == .ottava`. Drives MIDI pitch
    /// transposition during playback.
    public var ottava: OttavaPayload?
    /// MuseScore `<Vibrato><subtype>…</subtype></Vibrato>` payload.
    /// Meaningful only when `kind == .vibrato`. Controls which SMuFL
    /// wiggle glyph is repeated along the line during rendering.
    public var vibrato: VibratoPayload?
    /// MuseScore `<Trill><subtype>…</subtype></Trill>` payload.
    /// Meaningful only when `kind == .trill`. Selects the SMuFL glyph
    /// pair repeated along the line during rendering.
    public var trill: TrillPayload?
    /// MuseScore `<GradualTempoChange>` payload. Meaningful only when `kind == .gradualTempoChange`.
    public var gradualTempoChange: GradualTempoChangePayload?
    /// Source XML children this model does not represent.
    public var preservedMarkup: [PreservedXML] = []
    /// The line variants a begin side's payload child carries (hooks, line visibility, line type, dash, width, hook
    /// heights, `<play>`), for the text-line kinds. `nil` means every property is at the kind's default — the decoder
    /// stores a payload that sets none of them as `nil`, so a spanner made in code and the same spanner read back from
    /// its save are equal. Whether a spanner is a begin or an end side is `isEndMarker`, not this.
    public var lineProperties: LineProperties?
    /// Which guitar line this is; set with `kind == .chordTextLine` (`rawType` still holds the tag).
    public var chordTextLine: ChordTextLine?
    /// The begin-side payload's children nothing models, written back after the modeled ones.
    public var payloadMarkup: [PreservedXML] = []

    public init(
        kind: Kind,
        rawType: String,
        nextMeasuresOffset: Int = 0,
        nextFractionsOffset: Fraction? = nil,
        voltaEndings: [Int] = [],
        visible: Bool = true,
        beginText: String? = nil,
        placement: Placement? = nil,
        hairpin: HairpinPayload? = nil,
        ottava: OttavaPayload? = nil,
        vibrato: VibratoPayload? = nil,
        trill: TrillPayload? = nil,
        gradualTempoChange: GradualTempoChangePayload? = nil,
        continueText: String? = nil,
        endText: String? = nil,
        preservedMarkup: [PreservedXML] = [],
        isEndMarker: Bool? = nil,
        lineProperties: LineProperties? = nil,
        chordTextLine: ChordTextLine? = nil,
        payloadMarkup: [PreservedXML] = [],
        nextGraceIndex: Int? = nil,
    ) {
        self.isEndMarker = isEndMarker ?? !visible
        self.nextGraceIndex = nextGraceIndex
        self.kind = kind
        self.rawType = rawType
        self.nextMeasuresOffset = nextMeasuresOffset
        self.nextFractionsOffset = nextFractionsOffset
        self.voltaEndings = voltaEndings
        elementProperties = ElementProperties(
            visible: visible, placement: placement,
        )
        self.beginText = beginText
        self.hairpin = hairpin
        self.ottava = ottava
        self.vibrato = vibrato
        self.trill = trill
        self.gradualTempoChange = gradualTempoChange
        self.continueText = continueText
        self.endText = endText
        self.preservedMarkup = preservedMarkup
        self.lineProperties = lineProperties
        self.chordTextLine = chordTextLine
        self.payloadMarkup = payloadMarkup
    }

    /// MuseScore `<Trill>` payload.
    /// C++: `mu::engraving::Trill`.
    public struct TrillPayload: Sendable, Equatable {
        public var type: TrillType

        public init(type: TrillType) {
            self.type = type
        }
    }

    /// MuseScore `<HairPin>` payload needed for MIDI playback.
    /// Meaningful only when `kind == .hairpin`. Nil for other kinds.
    /// C++: `mu::engraving::Hairpin`.
    public struct HairpinPayload: Sendable, Equatable {
        /// C++: `mu::engraving::HairpinType` (`hairpin.h:32`). The two
        /// `*Line` members print MuseScore's "cresc." / "dim." text
        /// with a dashed continuation line instead of a wedge, but
        /// they drive playback exactly like the wedge forms.
        public enum Subtype: Int, Sendable {
            case crescendo = 0
            case decrescendo = 1
            case crescLine = 2
            case dimLine = 3

            /// C++: `Hairpin::isCrescendo` (`hairpin.h:141-144`).
            /// Playback and wedge direction must both branch on this,
            /// never on `== .crescendo`.
            public var isCrescendo: Bool {
                self == .crescendo || self == .crescLine
            }

            /// C++: `Hairpin::isLineType` (`hairpin.h:156-159`).
            /// True for the two text-line forms.
            public var isLineType: Bool {
                self == .crescLine || self == .dimLine
            }
        }

        /// Linear / ease curve. v1 implements `.normal` (linear) only;
        /// other cases fall through to linear in `HairpinRamps.interpolate`.
        public enum VeloChangeMethod: String, Sendable {
            case normal
            case easeIn = "ease-in"
            case easeOut = "ease-out"
            case easeInOut = "ease-in-out"
            case exponential
        }

        public var subtype: Subtype
        /// `<veloChange>` value (1..127). Kept and saved; playback does not read it, as MuseScore 4's does not
        /// (`HairpinRamps.resolveRamp`). MuseScore's default of 0 is normalized to nil at decode time.
        public var veloChange: Int?
        public var veloChangeMethod: VeloChangeMethod
        /// MuseScore `<voiceAssignment>` (or an older file's `<dynType>`): the voices the hairpin plays in.
        public var voiceAssignment: VoiceAssignment

        public init(
            subtype: Subtype,
            veloChange: Int? = nil,
            veloChangeMethod: VeloChangeMethod = .normal,
            voiceAssignment: VoiceAssignment = .allInInstrument,
        ) {
            self.subtype = subtype
            self.veloChange = veloChange
            self.veloChangeMethod = veloChangeMethod
            self.voiceAssignment = voiceAssignment
        }
    }

    /// MuseScore `<Ottava>` payload. The subtype string drives the
    /// pitch shift applied during MIDI playback.
    /// C++: `mu::engraving::Ottava`.
    public struct OttavaPayload: Sendable, Equatable {
        /// One of MuseScore's documented ottava subtypes. Unknown
        /// subtypes round-trip via `.other(rawValue)` and fall back
        /// to the `8va` shift (+12) for playback.
        public enum Subtype: Sendable, Equatable {
            case eightVA // 8va — up one octave
            case eightVB // 8vb — down one octave
            case fifteenMA // 15ma — up two octaves
            case fifteenMB // 15mb — down two octaves
            case twentyTwoMA // 22ma — up three octaves
            case twentyTwoMB // 22mb — down three octaves
            case other(String)

            public init(rawValue: String) {
                switch rawValue {
                case "8va": self = .eightVA
                case "8vb": self = .eightVB
                case "15ma": self = .fifteenMA
                case "15mb": self = .fifteenMB
                case "22ma": self = .twentyTwoMA
                case "22mb": self = .twentyTwoMB
                default: self = .other(rawValue)
                }
            }

            /// Pitch shift in semitones for MIDI playback. Unknown
            /// subtypes fall back to `8va` (+12).
            public var semitones: Int {
                switch self {
                case .eightVA: 12
                case .eightVB: -12
                case .fifteenMA: 24
                case .fifteenMB: -24
                case .twentyTwoMA: 36
                case .twentyTwoMB: -36
                case .other: 12
                }
            }

            public var rawValue: String {
                switch self {
                case .eightVA: return "8va"
                case .eightVB: return "8vb"
                case .fifteenMA: return "15ma"
                case .fifteenMB: return "15mb"
                case .twentyTwoMA: return "22ma"
                case .twentyTwoMB: return "22mb"
                case let .other(s): return s
                }
            }
        }

        public var subtype: Subtype
        /// MuseScore `<numbersOnly>` — a per-element override of
        /// `ScoreStyle.ottavaNumbersOnly`. `nil` = inherit the style.
        /// C++: `Pid::NUMBERS_ONLY`, written unconditionally by
        /// `TWrite::write(const Ottava*)` (twrite.cpp:2445).
        public var numbersOnly: Bool?

        public init(subtype: Subtype, numbersOnly: Bool? = nil) {
            self.subtype = subtype
            self.numbersOnly = numbersOnly
        }
    }

    /// MuseScore `<Vibrato>` payload. The subtype selects which SMuFL
    /// glyph is repeated along the vibrato marking during rendering.
    /// C++: `mu::engraving::Vibrato`.
    public struct VibratoPayload: Sendable, Equatable {
        public var type: VibratoType
        /// User-set width, speed and on/off; `.unset` plays the type's built-in values.
        public var playback: VibratoPlayback

        public init(type: VibratoType, playback: VibratoPlayback = .unset) {
            self.type = type
            self.playback = playback
        }
    }
}
