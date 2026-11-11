@testable import SheetMusicCore
@testable import SheetMusicMIDI
import Testing

/// Where a modulation hands the wheel back (`PitchModulationPass`): a fall's or a vibrato's return to the note waits
/// for the note's release, as a microtonal offset's does (`MicrotonalPitchWheel`), so the release tail does not jump
/// back to the written pitch.
@Suite("MIDI pitch modulation release")
struct PitchModulationReleaseTests {
    private typealias Probe = GuitarBendMidiProbe

    private static let center = MidiEvent.pitchBendCenter
    /// `MidiRenderer.renderTrack`'s release: half a 480-tick quarter.
    private static let releaseTicks = 240

    /// One 4/4 bar of `elements` on a plain instrument, with `second` as a second voice on the same staff (and so on
    /// the same channel) when given.
    private static func score(_ elements: [VoiceElement], second: [VoiceElement]? = nil) -> Score {
        let instrument = Instrument(id: "test", articulations: [InstrumentArticulation()])
        let voices = [Voice(elements: elements)] + (second.map { [Voice(elements: $0)] } ?? [])
        let staff = Staff(measures: [Measure(voices: voices)])
        return Score(division: 480, parts: [Part(id: "P1", instrument: instrument, staves: [staff])])
    }

    private static func note(_ duration: NoteDuration, pitch: Int = 60) -> Chord {
        Chord(duration: duration, notes: [Note(pitch: pitch, tpc: 14)])
    }

    private static func fall(_ duration: NoteDuration = .quarter, pitch: Int = 60) -> Chord {
        var chord = note(duration, pitch: pitch)
        chord.chordLines = [ChordLine(kind: .fall)]
        return chord
    }

    private static func rest(_ duration: NoteDuration) -> Chord {
        Chord(duration: duration, notes: [])
    }

    private static func track(_ score: Score) throws -> MidiTrack {
        try #require(MidiRenderer.render(score: score).tracks.first)
    }

    private static func noteOff(of pitch: Int, in track: MidiTrack) throws -> Int {
        try #require(Probe.noteOffs(in: track).first { $0.pitch == pitch }).tick
    }

    /// The first centred wheel event after the fall has started down.
    private static func restore(in track: MidiTrack) -> (tick: Int, value: Int)? {
        let bends = Probe.bends(in: track)
        guard let deepest = bends.firstIndex(where: { $0.value < center }) else { return nil }
        return bends[deepest...].first { $0.value == center }
    }

    @Test("A fall before a rest keeps its bend through the note-off and returns once the release has rung")
    func fallBeforeRestHoldsThroughRelease() throws {
        let track = try Self.track(Self.score([
            .chord(Self.fall()), .chord(Self.rest(.quarter)), .chord(Self.note(.half, pitch: 62)),
        ]))
        let off = try Self.noteOff(of: 60, in: track)
        let restore = try #require(Self.restore(in: track))
        #expect(restore.tick == off + Self.releaseTicks)
        let bends = Probe.bends(in: track)
        let atNoteOff = try #require(bends.last { $0.tick <= off })
        #expect(atNoteOff.value < Probe.wheel(semitones: -9))
        // Nothing lifts the wheel between the note-off and the restore.
        #expect(bends.filter { $0.tick > off && $0.tick < restore.tick }.allSatisfy { $0.value < Self.center })
    }

    @Test("A fall whose next note comes before the release has rung returns just before that note strikes")
    func fallBeforeShortRestReturnsAtNextNoteOn() throws {
        let track = try Self.track(Self.score([
            .chord(Self.fall()), .chord(Self.rest(.sixteenth)), .chord(Self.note(.quarter, pitch: 62)),
        ]))
        let nextOn = try #require(Probe.noteOns(in: track).first { $0.pitch == 62 }).tick
        #expect(try nextOn < (Self.noteOff(of: 60, in: track)) + Self.releaseTicks)
        let restore = try #require(Self.restore(in: track))
        #expect(restore.tick == nextOn)
        // …and ahead of that note-on, so its attack is on pitch.
        let strike = try #require(track.events.firstIndex {
            if case let .noteOn(_, 62, velocity) = $0.event { velocity > 0 } else { false }
        })
        let lastBendBefore = track.events[..<strike].last {
            if case .pitchBend = $0.event { true } else { false }
        }
        #expect(lastBendBefore?.event == .pitchBend(channel: 0, value: Self.center))
    }

    @Test("A fall straight into the next note returns at that note's attack")
    func fallIntoNextNoteReturnsAtAttack() throws {
        let track = try Self.track(Self.score([.chord(Self.fall()), .chord(Self.note(.quarter, pitch: 62))]))
        let nextOn = try #require(Probe.noteOns(in: track).first { $0.pitch == 62 }).tick
        #expect(Self.restore(in: track)?.tick == nextOn)
    }

    /// A guitar vibrato over the first half of a whole note: the note still sounds where the line stops, so the wheel
    /// goes back there rather than waiting for a release that has not begun.
    @Test("A vibrato line ending in the middle of a held note returns at its end")
    func vibratoLineEndingMidNoteReturnsAtItsEnd() throws {
        let line = VoiceElement.spanner(Spanner(
            kind: .vibrato, rawType: "Vibrato", nextFractionsOffset: Fraction(numerator: 1, denominator: 2),
            vibrato: Spanner.VibratoPayload(type: .guitarVibrato),
        ))
        let bends = try Probe.bends(in: Self.track(Self.score([line, .chord(Self.note(.whole))])))
        #expect(bends.last?.tick == 960)
        #expect(bends.last?.value == Self.center)
    }

    /// The track ends one tick after its last note-off; the wheel is centred there even though the fall's release has
    /// not rung out, so a sequence that loops does not start its next pass bent and the track grows no longer.
    @Test("A fall on the last note is cut at the end of the track")
    func fallOnLastNoteIsCutAtEndOfTrack() throws {
        let track = try Self.track(Self.score([.chord(Self.note(.quarter, pitch: 62)), .chord(Self.fall())]))
        let end = try #require(track.events.last)
        #expect(end.event == .endOfTrack)
        #expect(try end.tick == (Self.noteOff(of: 60, in: track)) + 1)
        let last = try #require(Probe.bends(in: track).last)
        #expect(last.tick == end.tick)
        #expect(last.value == Self.center)
    }

    // MARK: - One wheel, one movement

    /// Two voices on one staff share a channel, and so a wheel: the same fall written in both is one fall, not two
    /// summed into twenty semitones.
    @Test("The same fall on the same beat in two voices of one channel bends the wheel as one fall")
    func identicalFallsInTwoVoicesPlayOnce() throws {
        let tail = VoiceElement.chord(Self.note(.quarter, pitch: 62))
        let single = try Probe.bends(in: Self.track(Self.score([.chord(Self.fall()), tail])))
        let doubled = try Probe.bends(in: Self.track(Self.score(
            [.chord(Self.fall()), tail],
            second: [.chord(Self.fall(pitch: 55)), .chord(Self.note(.quarter, pitch: 57))],
        )))
        #expect(doubled.map(\.tick) == single.map(\.tick))
        #expect(doubled.map(\.value) == single.map(\.value))
    }
}
