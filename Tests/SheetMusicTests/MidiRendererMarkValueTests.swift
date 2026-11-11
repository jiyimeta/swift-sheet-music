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

    // MARK: - A mark's own values

    /// A sawtooth mark set to 60 cents at one cycle a beat: its first crest is a quarter of the way through the cycle,
    /// at tick 120, and its trough at 360 — the stock mark (24 cents, two cycles) crests at 60 and never passes 24.
    @Test("A vibrato mark's own width and speed reach the wheel")
    func markWidthAndSpeedReachTheWheel() throws {
        let bends = try Self.bends([
            Self.marked(.vibratoSawtooth, VibratoPlayback(widthCents: 60, cyclesPerQuarter: 1)), Self.next,
        ])
        #expect(bends.contains { $0.tick == 120 && $0.value == MidiEvent.pitchBendValue(cents: 60) })
        #expect(bends.contains { $0.tick == 360 && $0.value == MidiEvent.pitchBendValue(cents: -60) })
        let stock = try Self.bends([Self.marked(.vibratoSawtooth, .unset), Self.next])
        #expect(stock.map(\.value).max() == MidiEvent.pitchBendValue(cents: 24))
    }

    // MARK: - Both sides

    /// A scoop into the note and a fall out of it: the wheel starts four semitones down before the attack, is back on
    /// the note within the scoop's 30 %, holds through the middle, and drops in the second half.
    @Test("A chord with a scoop and a fall plays both, the scoop first")
    func entryAndExitLinesBothPlayInOrder() throws {
        var chord = Self.note(.quarter)
        chord.chordLines = [ChordLine(kind: .scoop), ChordLine(kind: .fall)]
        let track = try #require(MidiRenderer.render(score: Self.score([.chord(chord), Self.next])).tracks.first)
        let strike = try #require(track.events.firstIndex {
            if case let .noteOn(_, 60, velocity) = $0.event { velocity > 0 } else { false }
        })
        let atAttack = track.events[..<strike].last { if case .pitchBend = $0.event { true } else { false } }
        #expect(atAttack?.event == .pitchBend(channel: 0, value: MidiEvent.pitchBendValue(cents: -400)))
        let bends = Probe.bends(in: track)
        let settled = try #require(bends.first { $0.tick > 0 && $0.value == Self.center })
        #expect(settled.tick <= 150)
        #expect(bends.filter { $0.tick > settled.tick && $0.tick < 240 }.allSatisfy { $0.value == Self.center })
        let deepest = try #require(bends.min { $0.value < $1.value })
        #expect(deepest.tick > 240 && deepest.tick < 480)
        #expect(deepest.value <= Probe.wheel(semitones: -9))
    }

    // MARK: - Tie chains

    /// A fall on a half note tied to a quarter: the note sounds for 1440 ticks, so the fall holds for the first 720
    /// and drops over the last 720 — it used to drop over the half and snap back up while the tie went on.
    @Test("A fall on a tie chain's first chord bends over the end of the chain")
    func fallOnTieHeadSpansTheChain() throws {
        var head = Chord(duration: .half, notes: [Note(pitch: 60, tpc: 14, tieForward: 0)])
        head.chordLines = [ChordLine(kind: .fall)]
        let tail = Chord(duration: .quarter, notes: [Note(pitch: 60, tpc: 14, tieBack: 0)])
        let bends = try Self.bends([.chord(head), .chord(tail), Self.next])
        #expect(bends.filter { $0.tick < 720 }.allSatisfy { $0.value == Self.center })
        let deepest = try #require(bends.min { $0.value < $1.value })
        #expect(deepest.tick > 960 && deepest.tick < 1440)
        #expect(deepest.value <= Probe.wheel(semitones: -9))
        // Down from the middle of the chain to its end, with no return while the tie sounds.
        #expect(bends.filter { $0.tick > 720 && $0.tick < 1440 }.allSatisfy { $0.value < Self.center })
        #expect(bends.first { $0.tick >= 1440 }?.value == Self.center)
    }

    /// A scoop slides into the struck note, so a scoop on a tie's head keeps its own chord's span.
    @Test("A scoop on a tie chain's first chord settles within that chord")
    func scoopOnTieHeadKeepsItsChord() throws {
        var head = Chord(duration: .half, notes: [Note(pitch: 60, tpc: 14, tieForward: 0)])
        head.chordLines = [ChordLine(kind: .scoop)]
        let tail = Chord(duration: .quarter, notes: [Note(pitch: 60, tpc: 14, tieBack: 0)])
        let bends = try Self.bends([.chord(head), .chord(tail), Self.next])
        // 0.3 of the half is 288 ticks: the scoop is back on the note well before the tie.
        let settled = try #require(bends.first { $0.value == Self.center && $0.tick > 0 })
        #expect(settled.tick <= 290)
    }
}
