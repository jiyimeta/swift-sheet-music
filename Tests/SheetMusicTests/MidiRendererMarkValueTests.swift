@testable import SheetMusicCore
@testable import SheetMusicMIDI
import Testing

/// What a mark's own values, and the chords around it, do to the wheel it bends: values a host sets outside what
/// storage would hold, a mark's own width and speed, a chord carrying lines on both sides.
@Suite("MIDI mark values")
struct MidiRendererMarkValueTests {
    private typealias Probe = GuitarBendMidiProbe

    private static let center = MidiEvent.pitchBendCenter

    /// One 4/4 bar of `elements` on a plain instrument.
    private static func score(_ elements: [VoiceElement]) -> Score {
        let instrument = Instrument(id: "test", articulations: [InstrumentArticulation()])
        let staff = Staff(measures: [Measure(voices: [Voice(elements: elements)])])
        return Score(division: 480, parts: [Part(id: "P1", instrument: instrument, staves: [staff])])
    }

    private static func note(_ duration: NoteDuration, pitch: Int = 60) -> Chord {
        Chord(duration: duration, notes: [Note(pitch: pitch, tpc: 14)])
    }

    private static func bends(_ elements: [VoiceElement]) throws -> [(tick: Int, value: Int)] {
        try Probe.bends(in: #require(MidiRenderer.render(score: score(elements)).tracks.first))
    }

    private static func marked(_ kind: ChordArticulation.Kind, _ playback: VibratoPlayback) -> VoiceElement {
        var chord = note(.quarter)
        chord.articulations = [ChordArticulation(kind: kind, vibratoPlayback: playback)]
        return .chord(chord)
    }

    private static func fall(_ playback: ChordLinePlayback) -> VoiceElement {
        var chord = note(.quarter)
        chord.chordLines = [ChordLine(kind: .fall, playback: playback)]
        return .chord(chord)
    }

    private static func line(_ playback: VibratoPlayback) -> VoiceElement {
        .spanner(Spanner(
            kind: .vibrato, rawType: "Vibrato", nextFractionsOffset: Fraction(numerator: 1, denominator: 1),
            vibrato: Spanner.VibratoPayload(type: .sawtooth, playback: playback),
        ))
    }

    private static let next = VoiceElement.chord(note(.quarter, pitch: 62))

    private static func same(_ lhs: [(tick: Int, value: Int)], _ rhs: [(tick: Int, value: Int)]) -> Bool {
        lhs.map(\.tick) == rhs.map(\.tick) && lhs.map(\.value) == rhs.map(\.value)
    }

    // MARK: - Raw values

    /// `ChordArticulation.vibratoPlayback`, `ChordLine.playback` and the vibrato payload are public: a host can build
    /// a speed of zero or a width that is not a number, which used to trap in `Int(division / speed)` and
    /// `MidiEvent.pitchBendValue(cents:)`. They play as storage would hold them.
    @Test("A vibrato mark set to speed zero plays at the slowest speed instead of trapping")
    func zeroSpeedMarkPlaysClamped() throws {
        let zero = try Self.bends([Self.marked(.vibratoSawtooth, VibratoPlayback(cyclesPerQuarter: 0)), Self.next])
        let slowest = try Self.bends([
            Self.marked(.vibratoSawtooth, VibratoPlayback(cyclesPerQuarter: 0.25)), Self.next,
        ])
        #expect(!zero.isEmpty)
        #expect(Self.same(zero, slowest))
    }

    @Test("A vibrato line whose width is not a number plays its type's width")
    func nanWidthLinePlaysDefault() throws {
        let nan = try Self.bends([Self.line(VibratoPlayback(widthCents: .nan)), .chord(Self.note(.whole))])
        let unset = try Self.bends([Self.line(.unset), .chord(Self.note(.whole))])
        #expect(!nan.isEmpty)
        #expect(Self.same(nan, unset))
    }

    @Test("A fall of infinite depth plays its kind's depth")
    func infiniteDepthFallPlaysDefault() throws {
        let infinite = try Self.bends([Self.fall(ChordLinePlayback(depthSemitones: .infinity)), Self.next])
        let unset = try Self.bends([Self.fall(.unset), Self.next])
        #expect(!infinite.isEmpty)
        #expect(Self.same(infinite, unset))
    }
}
