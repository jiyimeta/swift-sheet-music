@testable import SheetMusicCore
@testable import SheetMusicMIDI
import Testing

/// Vibrato lines, one-note vibrato marks and chord lines bend the pitch wheel on top of whatever the notes do
/// (`PitchModulation`, `PitchModulationPass`).
@Suite("MIDI pitch modulation")
struct MidiRendererPitchModulationTests {
    private typealias Probe = GuitarBendMidiProbe

    private static let center = MidiEvent.pitchBendCenter

    private static func wheel(cents: Double) -> Int {
        MidiEvent.pitchBendValue(cents: cents)
    }

    /// One 4/4 bar of `elements` on a plain (or drum) instrument.
    private static func score(_ elements: [VoiceElement], drums: Bool = false) -> Score {
        let instrument = Instrument(id: "test", articulations: [InstrumentArticulation()], useDrumset: drums)
        let staff = Staff(measures: [Measure(voices: [Voice(elements: elements)])])
        return Score(division: 480, parts: [Part(id: "P1", instrument: instrument, staves: [staff])])
    }

    private static func vibratoLine(_ type: VibratoType, over fraction: Fraction) -> VoiceElement {
        .spanner(Spanner(
            kind: .vibrato, rawType: "Vibrato", nextFractionsOffset: fraction,
            vibrato: Spanner.VibratoPayload(type: type),
        ))
    }

    private static func note(_ duration: NoteDuration, pitch: Int = 60) -> Chord {
        Chord(duration: duration, notes: [Note(pitch: pitch, tpc: 14)])
    }

    private static func bends(_ score: Score) throws -> [(tick: Int, value: Int)] {
        let file = try MidiRenderer.render(score: score)
        return try Probe.bends(in: #require(file.tracks.first))
    }

    // MARK: - The wave

    @Test("A guitar vibrato starts on the note and only ever bends up")
    func guitarWaveIsUpOnly() {
        let wave = VibratoWave.line(.guitarVibrato, division: 480)
        #expect(wave.periodTicks == 160)
        #expect(wave.cents(atTicksFromStart: 0) == 0)
        #expect(wave.cents(atTicksFromStart: 80) == 20)
        #expect(wave.cents(atTicksFromStart: 160) == 0)
        #expect((0 ..< 160).allSatisfy { wave.cents(atTicksFromStart: $0) >= 0 })
    }

    @Test("A whammy vibrato starts on the note, rises first and swings as far below as above")
    func sawtoothWaveIsCentered() {
        let wave = VibratoWave.line(.sawtooth, division: 480)
        #expect(wave.periodTicks == 240)
        #expect(wave.cents(atTicksFromStart: 0) == 0)
        #expect(wave.cents(atTicksFromStart: 60) == 24)
        #expect(wave.cents(atTicksFromStart: 180) == -24)
        #expect(wave.cents(atTicksFromStart: 240) == 0)
    }

    @Test("A fall holds the note for half its length, then drops ten semitones")
    func fallEnvelope() {
        let fall = PitchEnvelope.chordLine(.fall)
        #expect(fall.cents(atFraction: 0.5) == 0)
        #expect(fall.cents(atFraction: 0.75) == -500)
        #expect(fall.cents(atFraction: 1) == -1000)
    }

    // MARK: - Lines

    /// A guitar vibrato over a whole note: the wheel rises to +20 cents and back, never goes under the note, and is
    /// centred again when the line ends.
    @Test("A vibrato line shakes the note it covers")
    func vibratoLineShakes() throws {
        let bends = try Self.bends(Self.score([
            Self.vibratoLine(.guitarVibrato, over: Fraction(numerator: 1, denominator: 1)),
            .chord(Self.note(.whole)),
        ]))
        let values = bends.map(\.value)
        #expect(values.max() == Self.wheel(cents: 20))
        #expect(values.min() == Self.center)
        #expect(bends.contains { $0.tick == 80 && $0.value == Self.wheel(cents: 20) })
        #expect(bends.last?.value == Self.center)
        #expect(bends.last?.tick == 1920)
    }

    @Test("A wide sawtooth line swings fifty cents either side")
    func sawtoothWideLineSwingsBothWays() throws {
        let values = try Self.bends(Self.score([
            Self.vibratoLine(.sawtoothWide, over: Fraction(numerator: 1, denominator: 2)),
            .chord(Self.note(.half)),
            .chord(Self.note(.half, pitch: 62)),
        ])).map(\.value)
        #expect(values.max() == Self.wheel(cents: 50))
        #expect(values.min() == Self.wheel(cents: -50))
    }

    /// MuseScore stops the wave on its last whole cycle and plays nothing for a line shorter than one.
    @Test("A line shorter than one cycle of its wave plays nothing")
    func shortLineIsSilent() throws {
        let bends = try Self.bends(Self.score([
            Self.vibratoLine(.sawtooth, over: Fraction(numerator: 1, denominator: 16)),
            .chord(Self.note(.whole)),
        ]))
        #expect(bends.isEmpty)
    }

    // MARK: - Marks

    @Test("A large fast vibrato mark shakes its own note fifty cents either side, four times a beat")
    func largeFasterMarkShakes() throws {
        var chord = Self.note(.quarter)
        chord.articulations = [ChordArticulation(kind: .vibratoLargeFaster)]
        let bends = try Self.bends(Self.score([.chord(chord), .chord(Self.note(.quarter, pitch: 62))]))
        #expect(bends.contains { $0.tick == 30 && $0.value == Self.wheel(cents: 50) })
        #expect(bends.contains { $0.tick == 90 && $0.value == Self.wheel(cents: -50) })
        // Over by the next note: nothing moves the wheel after the mark's own quarter.
        #expect(bends.allSatisfy { $0.tick <= 480 })
        #expect(bends.last?.value == Self.center)
    }

    @Test("A vibrato mark on a tie's head keeps shaking through the tied note")
    func markCarriesThroughTie() throws {
        var head = Chord(duration: .half, notes: [Note(pitch: 60, tpc: 14, tieForward: 0)])
        head.articulations = [ChordArticulation(kind: .vibratoLargeSlowest)]
        let tail = Chord(duration: .half, notes: [Note(pitch: 60, tpc: 14, tieBack: 0)])
        let bends = try Self.bends(Self.score([.chord(head), .chord(tail)]))
        let inTail = bends.filter { $0.tick > 960 && $0.tick < 1920 }.map(\.value)
        #expect(inTail.contains(Self.wheel(cents: 50)))
        #expect(inTail.contains(Self.wheel(cents: -50)))
    }

    @Test("A plain note leaves the wheel alone")
    func plainNoteIsUntouched() throws {
        #expect(try Self.bends(Self.score([.chord(Self.note(.whole))])).isEmpty)
    }

    // MARK: - Chord lines

    /// A fall on the first of two quarters: centred for its first half, down to −10 semitones by its end, and back on
    /// the note before the second quarter strikes.
    @Test("A fall bends its note down in its second half and lets the next note start on pitch")
    func fallBendsDown() throws {
        var fall = Self.note(.quarter)
        fall.chordLines = [ChordLine(kind: .fall)]
        let file = try MidiRenderer.render(score: Self.score([.chord(fall), .chord(Self.note(.quarter, pitch: 62))]))
        let track = try #require(file.tracks.first)
        let bends = Probe.bends(in: track)
        #expect(bends.filter { $0.tick < 240 }.allSatisfy { $0.value == Self.center })
        // The last sample is 10 ticks short of the end, so the deepest value is a little short of −1000.
        let deepest = try #require(bends.map(\.value).min())
        #expect(deepest <= Self.wheel(cents: -950) && deepest >= Self.wheel(cents: -1000))
        let secondOn = try #require(track.events.firstIndex {
            if case let .noteOn(_, 62, velocity) = $0.event { velocity > 0 } else { false }
        })
        let lastBendBefore = track.events[..<secondOn].last {
            if case .pitchBend = $0.event { true } else { false }
        }
        #expect(lastBendBefore?.event == .pitchBend(channel: 0, value: Self.center))
    }

    @Test("A scoop puts its starting offset on the wheel before its note strikes")
    func scoopStartsBelow() throws {
        var scoop = Self.note(.quarter)
        scoop.chordLines = [ChordLine(kind: .scoop)]
        let file = try MidiRenderer.render(score: Self.score([.chord(scoop)]))
        let track = try #require(file.tracks.first)
        let firstOn = try #require(track.events.firstIndex {
            if case let .noteOn(_, _, velocity) = $0.event { velocity > 0 } else { false }
        })
        let bendBefore = track.events[..<firstOn].last {
            if case .pitchBend = $0.event { true } else { false }
        }
        #expect(bendBefore?.event == .pitchBend(channel: 0, value: Self.wheel(cents: -400)))
        #expect(Probe.bends(in: track).last?.value == Self.center)
    }

    @Test("A chord line that is set not to play leaves the wheel alone")
    func silentChordLine() throws {
        var fall = Self.note(.quarter)
        fall.chordLines = [ChordLine(kind: .fall, plays: false)]
        #expect(try Self.bends(Self.score([.chord(fall)])).isEmpty)
    }

    @Test("A drum kit's marks bend nothing")
    func drumsAreUntouched() throws {
        var fall = Self.note(.quarter, pitch: 38)
        fall.chordLines = [ChordLine(kind: .fall)]
        fall.articulations = [ChordArticulation(kind: .vibratoLargeFaster)]
        let bends = try Self.bends(Self.score([
            Self.vibratoLine(.sawtooth, over: Fraction(numerator: 1, denominator: 1)), .chord(fall),
        ], drums: true))
        #expect(bends.isEmpty)
    }

    // MARK: - Values set on a mark

    private static let wholeNote = Fraction(numerator: 1, denominator: 1)

    private static func vibratoLine(
        _ type: VibratoType, playback: VibratoPlayback, over fraction: Fraction,
    ) -> VoiceElement {
        .spanner(Spanner(
            kind: .vibrato, rawType: "Vibrato", nextFractionsOffset: fraction,
            vibrato: Spanner.VibratoPayload(type: type, playback: playback),
        ))
    }

    @Test("A width set on a line is the peak the wheel reaches")
    func lineWidthSetsThePeak() throws {
        let values = try Self.bends(Self.score([
            Self.vibratoLine(.sawtooth, playback: VibratoPlayback(widthCents: 60), over: Self.wholeNote),
            .chord(Self.note(.whole)),
        ])).map(\.value)
        #expect(values.max() == Self.wheel(cents: 60))
        #expect(values.min() == Self.wheel(cents: -60))
    }

    @Test("A speed set on a line moves its first crest: one cycle a quarter peaks at tick 240")
    func lineSpeedSetsThePeriod() throws {
        let wave = VibratoWave.line(.guitarVibrato, playback: VibratoPlayback(cyclesPerQuarter: 1), division: 480)
        #expect(wave.periodTicks == 480)
        let bends = try Self.bends(Self.score([
            Self.vibratoLine(.guitarVibrato, playback: VibratoPlayback(cyclesPerQuarter: 1), over: Self.wholeNote),
            .chord(Self.note(.whole)),
        ]))
        #expect(bends.contains { $0.tick == 240 && $0.value == Self.wheel(cents: 20) })
    }

    @Test("A mark set not to play writes no wheel")
    func silentMark() throws {
        var chord = Self.note(.quarter)
        chord.articulations = [ChordArticulation(
            kind: .vibratoLargeFaster, vibratoPlayback: VibratoPlayback(plays: false),
        )]
        #expect(try Self.bends(Self.score([.chord(chord), .chord(Self.note(.quarter, pitch: 62))])).isEmpty)
    }

    @Test("A line set not to play writes no wheel")
    func silentLine() throws {
        #expect(try Self.bends(Self.score([
            Self.vibratoLine(.sawtooth, playback: VibratoPlayback(plays: false), over: Self.wholeNote),
            .chord(Self.note(.whole)),
        ])).isEmpty)
    }

    @Test("A line with a set speed is not cut to whole cycles, so a short one still plays")
    func setSpeedKeepsAShortLine() throws {
        let slow = VibratoPlayback(cyclesPerQuarter: 0.25)
        let withSpeed = try Self.bends(Self.score([
            Self.vibratoLine(.sawtooth, playback: slow, over: Fraction(numerator: 1, denominator: 16)),
            .chord(Self.note(.whole)),
        ]))
        #expect(!withSpeed.isEmpty)
        let without = try Self.bends(Self.score([
            Self.vibratoLine(.sawtooth, over: Fraction(numerator: 1, denominator: 16)),
            .chord(Self.note(.whole)),
        ]))
        #expect(without.isEmpty)
    }

    @Test("A fall's depth sets how far it drops")
    func fallDepth() throws {
        var fall = Self.note(.quarter)
        fall.chordLines = [ChordLine(kind: .fall, playback: ChordLinePlayback(depthSemitones: 5))]
        let deepest = try #require(Self.bends(Self.score([.chord(fall), .chord(Self.note(.quarter, pitch: 62))]))
            .map(\.value).min())
        // The last sample is tick 470, so the deepest value is a little short of −500 (−479).
        #expect(deepest <= Self.wheel(cents: -450) && deepest >= Self.wheel(cents: -500))
    }

    @Test("A fall's length sets where it starts: over the whole note it is already down at the middle")
    func fallLength() throws {
        var fall = Self.note(.quarter)
        fall.chordLines = [ChordLine(kind: .fall, playback: ChordLinePlayback(lengthFraction: 1))]
        let bends = try Self.bends(Self.score([.chord(fall), .chord(Self.note(.quarter, pitch: 62))]))
        let atMiddle = try #require(bends.first { $0.tick == 240 })
        #expect(atMiddle.value < Self.center)
    }

    @Test("An envelope's breakpoints reproduce today's curves when nothing is set")
    func envelopeBreakpoints() {
        // 0.3 / 3 is not exactly 0.1 in floating point, so the plop's second breakpoint reads within a hair of 200.
        #expect(abs(PitchEnvelope.chordLine(.plop).cents(atFraction: 0.1) - 200) < 1e-9)
        #expect(PitchEnvelope.chordLine(.plop).cents(atFraction: 0.3) == 0)
        #expect(PitchEnvelope.chordLine(.scoop).cents(atFraction: 0) == -400)
        let shallowDoit = PitchEnvelope.chordLine(.doit, playback: ChordLinePlayback(depthSemitones: 2))
        #expect(shallowDoit.cents(atFraction: 1) == 200)
    }

    // MARK: - On top of the notes

    /// A vibrato over a portamento: the slide still arrives (+2 semitones at its end) and the wave rides on it.
    @Test("A vibrato rides on a portamento rather than replacing it")
    func vibratoRidesOnPortamento() throws {
        var start = Note(pitch: 60, tpc: 14)
        start.glissando = Glissando(style: .portamento)
        let bends = try Self.bends(Self.score([
            Self.vibratoLine(.sawtooth, over: Fraction(numerator: 1, denominator: 1)),
            .chord(Chord(duration: .half, notes: [start])),
            .chord(Self.note(.half, pitch: 62)),
        ]))
        let slide = bends.filter { $0.tick < 960 }.map(\.value)
        // The slide still gets (close to) its two semitones…
        #expect(slide.max().map { $0 >= Probe.wheel(semitones: 1.9) } == true)
        // …and no longer only climbs: a portamento alone never comes back down on its way up.
        #expect(zip(slide, slide.dropFirst()).contains { $1 < $0 })
    }
}
