@testable import SheetMusicCore
import SheetMusicEditWire
import Testing
import Wirelet

/// Round trips, discriminator pins and hand-mutated-wire refusals for the note / chord payloads (intents 50…57,
/// edit-command parity group 4, and 98…99, the in-place vibrato-mark and chord-line edits). Its own file, like
/// `EditIntentCodecMarkTests`, because `EditIntentCodecTests.swift` is past SwiftLint's 400-line budget already.
@Suite("EditIntentCodec — notation payloads")
struct EditIntentCodecNotationTests {
    private static let staff = StaffAddress(partIndex: 1, staffIndexInPart: 1)
    private static let slot = VoiceElementID(staff: staff, measureIndex: 2, voiceIndex: 1, elementIndex: 3)
    private static let note = NoteID(
        staff: staff, measureIndex: 2, voiceIndex: 1, elementIndex: 3, noteIndexInChord: 1,
    )

    private static let grace = GraceChord(
        graceType: .acciaccatura, duration: .eighth,
        notes: [Note(pitch: 59, tpc: 13, accidental: .flat), Note(pitch: 62, tpc: 16)],
    )

    /// Both shapes of every optional, a two-element nested list, an unknown articulation token, a non-default
    /// stroke style and a wavy glissando with text — so a dropped flag, a mis-tagged nested list or a swapped
    /// table entry cannot survive looking right.
    private static let cases: [EditIntent] = [
        .setArticulation(at: slot, kind: .staccato, anchor: .below, present: true),
        .setArticulation(at: slot, kind: .marcatoStaccato, anchor: nil, present: false),
        .setArticulation(at: slot, kind: .unknown(subtype: "articSoftAccentAbove"), anchor: .above, present: true),
        .setGraceNotes(at: slot, before: [grace], after: [
            GraceChord(graceType: .grace16after, duration: .sixteenth, notes: [Note(pitch: 67, tpc: 15)]),
        ]),
        .setGraceNotes(at: slot, before: [], after: []),
        .setTremolo(at: slot, tremolo: Tremolo(subtype: .r64, span: .between, strokeStyle: .z)),
        .setTremolo(at: slot, tremolo: nil),
        .setArpeggio(at: slot, subtype: 5),
        .setArpeggio(at: slot, subtype: nil),
        .setGlissando(at: note, glissando: Glissando(
            style: .portamento, visualType: .wavy, easeIn: 30, easeOut: 70, text: "gliss.",
        )),
        .setGlissando(at: note, glissando: Glissando(style: .diatonic, text: nil)),
        .setGlissando(at: note, glissando: nil),
        .setDots(at: slot, dots: 3),
        .setDots(at: slot, dots: 0),
        .setChordLine(at: slot, kind: .scoop, isStraight: true),
        .setChordLine(at: slot, kind: nil, isStraight: false),
        .setChordLine(at: slot, kind: nil, isStraight: false, side: .entry),
        .setChordLine(at: slot, kind: nil, isStraight: true, side: .exit),
        .setChordLine(at: slot, kind: .fall, isStraight: false, side: .exit),
        .setNoteParentheses(at: note, parentheses: .both),
        .setNoteParentheses(at: note, parentheses: .none),
        // Playback values: every field present, and each one alone, so a field written under another's tag fails.
        .setArticulation(
            at: slot, kind: .vibratoSawtooth, anchor: nil, present: true,
            vibratoPlayback: VibratoPlayback(widthCents: 30.5, cyclesPerQuarter: 0.25, plays: false),
        ),
        .setArticulation(
            at: slot, kind: .vibratoLargeFaster, anchor: nil, present: true,
            vibratoPlayback: VibratoPlayback(cyclesPerQuarter: 7.125),
        ),
        .setChordLine(
            at: slot, kind: .doit, isStraight: true,
            playback: ChordLinePlayback(depthSemitones: 6, lengthFraction: 0.3),
        ),
        .setChordLine(at: slot, kind: .plop, isStraight: false, playback: ChordLinePlayback(lengthFraction: 1)),
        .setVibratoMark(at: slot, from: .vibratoSawtooth, to: .vibratoLargeSlowest, playback: .unset),
        .setVibratoMark(
            at: slot, from: .vibratoLargeFaster, to: .vibratoSawtoothWide,
            playback: VibratoPlayback(widthCents: 200, cyclesPerQuarter: 8, plays: false),
        ),
        .setChordLineShape(at: slot, side: .entry, isStraight: false, plays: true, playback: .unset),
        .setChordLineShape(
            at: slot, side: .exit, isStraight: true, plays: false,
            playback: ChordLinePlayback(depthSemitones: 12, lengthFraction: 0.1),
        ),
    ]

    /// `slot` and `note` at the score's origin, so a payload's bytes can be spelled out in full.
    private static let originSlot = VoiceElementID(
        staff: StaffAddress(partIndex: 0, staffIndexInPart: 0), measureIndex: 0, voiceIndex: 0, elementIndex: 0,
    )

    /// `VoiceElementIDWire` for `originSlot`: the staff `(0, 0)` as a nested field, then three zero indices.
    static let originSlotBytes: [UInt8] = [0x0A, 0x04, 0x08, 0x00, 0x10, 0x00, 0x10, 0x00, 0x18, 0x00, 0x20, 0x00]

    @Test("every notation intent survives an encode/decode round trip", arguments: cases)
    func roundTrips(intent: EditIntent) throws {
        #expect(try EditIntentCodec.decode(EditIntentCodec.encode(intent)) == intent)
    }

    /// The `bytes[1]` framing assumption `EditIntentCodecTests` states: every payload here stays under 128 bytes
    /// at these small indices — `setGraceNotes` is pinned with EMPTY lists for exactly that reason, which also
    /// pins the empty-array framing of the outer list.
    @Test func `the wire discriminators stay where they were`() {
        let staff = StaffAddress(partIndex: 0, staffIndexInPart: 0)
        let slot = VoiceElementID(staff: staff, measureIndex: 0, voiceIndex: 0, elementIndex: 0)
        let note = NoteID(staff: staff, measureIndex: 0, voiceIndex: 0, elementIndex: 0, noteIndexInChord: 0)
        #expect(EditIntentCodec.encode(.setArticulation(at: slot, kind: .tenuto, anchor: nil, present: false))[1] == 50)
        #expect(EditIntentCodec.encode(.setGraceNotes(at: slot, before: [], after: []))[1] == 51)
        #expect(EditIntentCodec.encode(.setTremolo(at: slot, tremolo: nil))[1] == 52)
        #expect(EditIntentCodec.encode(.setArpeggio(at: slot, subtype: nil))[1] == 53)
        #expect(EditIntentCodec.encode(.setGlissando(at: note, glissando: nil))[1] == 54)
        #expect(EditIntentCodec.encode(.setDots(at: slot, dots: 0))[1] == 55)
        #expect(EditIntentCodec.encode(.setChordLine(at: slot, kind: nil, isStraight: false))[1] == 56)
        #expect(EditIntentCodec.encode(.setNoteParentheses(at: note, parentheses: .none))[1] == 57)
        #expect(EditIntentCodec.encode(.setGraceNotes(at: slot, before: [], after: [])).count < 128)
        let mark = EditIntent.setVibratoMark(at: slot, from: .vibratoSawtooth, to: .vibratoSawtooth, playback: .unset)
        #expect(EditIntentCodec.encode(mark)[1] == 98)
        let shape = EditIntent.setChordLineShape(
            at: slot, side: .exit, isStraight: false, plays: true, playback: .unset,
        )
        #expect(EditIntentCodec.encode(shape)[1] == 99)
    }

    private static func roundTrip(_ intent: EditIntent) throws -> EditIntent {
        try EditIntentCodec.decode(EditIntentCodec.encode(intent))
    }

    /// The playback values are optional trailing tags, written only when present, so an intent without them keeps the
    /// bytes it had before they existed — spelled out here in full rather than compared with another encode, which
    /// would pass for any layout at all — and a payload recorded by an older build decodes as `.unset`.
    @Test func `an articulation or chord line intent without values keeps its old bytes`() throws {
        let slot: [UInt8] = [0x0A, 0x0C] + Self.originSlotBytes
        let tenuto: [UInt8] = [0x12, 0x0B] + Array("articTenuto".utf8)
        let articulationFlags: [UInt8] = [0x18, 0x00, 0x20, 0x00, 0x28, 0x00]
        let articulation = EditIntent.setArticulation(at: Self.originSlot, kind: .tenuto, anchor: nil, present: false)
        let articulationBytes: [UInt8] = [0x24, 50, 0x0A, 0x21] + slot + tenuto + articulationFlags
        #expect(Array(EditIntentCodec.encode(articulation)) == articulationBytes)
        let line = EditIntent.setChordLine(at: Self.originSlot, kind: nil, isStraight: false)
        let lineBytes: [UInt8] = [0x17, 56, 0x0A, 0x14] + slot + [0x10, 0x00, 0x18, 0x01, 0x20, 0x00]
        #expect(Array(EditIntentCodec.encode(line)) == lineBytes)

        let silent = EditIntent.setArticulation(
            at: Self.originSlot, kind: .vibratoSawtooth, anchor: nil, present: true,
            vibratoPlayback: VibratoPlayback(plays: false),
        )
        let stock = EditIntent.setArticulation(
            at: Self.originSlot, kind: .vibratoSawtooth, anchor: nil, present: true,
        )
        // "Plays" is one tag holding 1, written only when the mark is silenced.
        #expect(EditIntentCodec.encode(silent).count == EditIntentCodec.encode(stock).count + 2)
        guard case let .setArticulation(_, _, _, _, playback) = try Self.roundTrip(stock) else {
            Issue.record("expected an articulation intent")
            return
        }
        #expect(playback == .unset)
    }

    /// Values travel as thousandths, rounded half away from zero: 0.0625 is exactly 62.5 thousandths and comes back as
    /// 0.063, where banker's rounding would give 0.062; a value with no fourth decimal comes back exactly.
    @Test func `playback values travel as thousandths`() throws {
        let intent = EditIntent.setVibratoMark(
            at: Self.slot, from: .vibratoSawtooth, to: .vibratoSawtooth,
            playback: VibratoPlayback(widthCents: 12.3456, cyclesPerQuarter: 0.0625),
        )
        guard case let .setVibratoMark(_, _, _, playback) = try Self.roundTrip(intent) else {
            Issue.record("expected a vibrato mark intent")
            return
        }
        #expect(playback == VibratoPlayback(widthCents: 12.346, cyclesPerQuarter: 0.063))
        let line = EditIntent.setChordLineShape(
            at: Self.slot, side: .exit, isStraight: false, plays: true,
            playback: ChordLinePlayback(depthSemitones: 0.0625, lengthFraction: 0.75),
        )
        guard case let .setChordLineShape(_, _, _, _, linePlayback) = try Self.roundTrip(line) else {
            Issue.record("expected a chord line shape intent")
            return
        }
        #expect(linePlayback == ChordLinePlayback(depthSemitones: 0.063, lengthFraction: 0.75))
    }

    /// The tremolo tables are three hand-written `u8` maps whose encoders fall back to index 0 for a value the
    /// table lacks. The round trip pins their contents, so a swapped entry fails here rather than in a host's file.
    @Test func `every tremolo shape survives`() throws {
        for bars in [Tremolo.Subtype.r8, .r16, .r32, .r64] {
            for span in [Tremolo.Span.single, .between] {
                for stroke in [Tremolo.StrokeStyle.default, .traditional, .z] {
                    let intent = EditIntent.setTremolo(
                        at: Self.slot, tremolo: Tremolo(subtype: bars, span: span, strokeStyle: stroke),
                    )
                    #expect(try EditIntentCodec.decode(EditIntentCodec.encode(intent)) == intent)
                }
            }
        }
    }

    @Test func `every glissando style, chord line kind and parenthesis survives`() throws {
        for style in [Glissando.Style.chromatic, .diatonic, .whiteKeys, .blackKeys, .portamento] {
            for visual in [Glissando.VisualType.straight, .wavy] {
                let intent = EditIntent.setGlissando(
                    at: Self.note, glissando: Glissando(style: style, visualType: visual),
                )
                #expect(try EditIntentCodec.decode(EditIntentCodec.encode(intent)) == intent)
            }
        }
        #expect(ChordLine.Kind.allCases.count == 4)
        for kind in ChordLine.Kind.allCases {
            let intent = EditIntent.setChordLine(at: Self.slot, kind: kind, isStraight: false)
            #expect(try EditIntentCodec.decode(EditIntentCodec.encode(intent)) == intent)
        }
        for parens in [NoteParentheses.none, .left, .right, .both] {
            let intent = EditIntent.setNoteParentheses(at: Self.note, parentheses: parens)
            #expect(try EditIntentCodec.decode(EditIntentCodec.encode(intent)) == intent)
        }
    }

    /// The side is optional tag 5, written only when named, so an intent without one encodes exactly as one did before
    /// the side existed — and such a payload, recorded by an older build, decodes as "both sides".
    @Test func `a chord line intent without a side keeps its old bytes`() throws {
        let plain = EditIntent.setChordLine(at: Self.slot, kind: nil, isStraight: false)
        let sided = EditIntent.setChordLine(at: Self.slot, kind: nil, isStraight: false, side: .exit)
        #expect(EditIntentCodec.encode(sided).count == EditIntentCodec.encode(plain).count + 2)
        let decoded = try EditIntentCodec.decode(EditIntentCodec.encode(plain))
        guard case let .setChordLine(_, _, _, side, _) = decoded else {
            Issue.record("expected a chord line intent")
            return
        }
        #expect(side == nil)
    }

    /// The nested list: a grace chord holding two notes inside a list holding two chords, plus the shape a chord
    /// with NO notes takes — the inner empty list, which is the framing a flat mirror would get wrong.
    @Test func `the nested grace lists round-trip, including an empty inner list`() throws {
        let empty = GraceChord(graceType: .grace4, duration: .quarter, notes: [])
        let intent = EditIntent.setGraceNotes(
            at: Self.slot, before: [Self.grace, empty], after: [Self.grace],
        )
        #expect(try EditIntentCodec.decode(EditIntentCodec.encode(intent)) == intent)
    }

    @Test func `values outside the hand-written tables are refused`() {
        var tremolo = SetTremoloIntentWire(location: Self.slot, tremolo: Tremolo(subtype: .r8))
        tremolo.subtype = 5
        #expect(throws: (any Error).self) {
            try EditIntentCodec.decode(EditIntentWire.setTremolo(tremolo).encodeToData())
        }
        var arpeggio = SetArpeggioIntentWire(location: Self.slot, subtype: 1)
        arpeggio.subtype = 6
        #expect(throws: (any Error).self) {
            try EditIntentCodec.decode(EditIntentWire.setArpeggio(arpeggio).encodeToData())
        }
        var dots = SetDotsIntentWire(location: Self.slot, dots: 1)
        dots.dots = 4
        #expect(throws: (any Error).self) {
            try EditIntentCodec.decode(EditIntentWire.setDots(dots).encodeToData())
        }
        var parens = SetNoteParenthesesIntentWire(location: Self.note, parentheses: .both)
        parens.parentheses = 4
        #expect(throws: (any Error).self) {
            try EditIntentCodec.decode(EditIntentWire.setNoteParentheses(parens).encodeToData())
        }
        for side: UInt8 in [0, 3] {
            var line = SetChordLineIntentWire(location: Self.slot, kind: nil, isStraight: false, side: .entry)
            line.side = side
            #expect(throws: WireFormatError.unknownChoiceDiscriminator(UInt32(side))) {
                try EditIntentCodec.decode(EditIntentWire.setChordLine(line).encodeToData())
            }
            var shape = SetChordLineShapeIntentWire(
                location: Self.slot, side: .entry, isStraight: false, plays: true, playback: .unset,
            )
            shape.side = side
            #expect(throws: WireFormatError.unknownChoiceDiscriminator(UInt32(side))) {
                try EditIntentCodec.decode(EditIntentWire.setChordLineShape(shape).encodeToData())
            }
        }
        var grace = SetGraceNotesIntentWire(location: Self.slot, before: [Self.grace], after: [])
        grace.before[0].graceType = "quaver"
        #expect(throws: WireFormatError.unknownChoiceDiscriminator(0)) {
            try EditIntentCodec.decode(EditIntentWire.setGraceNotes(grace).encodeToData())
        }
    }

    /// An articulation token the Core table does not know is the deliberate exception to the raw-string rule: it
    /// decodes to `.unknown(subtype:)` rather than throwing, so a mark round-tripped out of a file this package
    /// does not model is still toggleable. Pinned so a later "tighten the decoder" change has to argue with it.
    @Test func `an unknown articulation token decodes to unknown rather than throwing`() throws {
        let intent = EditIntent.setArticulation(
            at: Self.slot, kind: .unknown(subtype: "handbellsMartellato"), anchor: nil, present: true,
        )
        #expect(try EditIntentCodec.decode(EditIntentCodec.encode(intent)) == intent)
    }
}
