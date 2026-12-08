import Foundation
import SheetMusicAudioCore
@testable import SheetMusicAudioWindows
import SheetMusicCore
import Testing

/// The output parks — its WASAPI stream stopped, the thread asleep — when nothing sounds, and the next play or preview
/// starts it again (`OutputIdlePark`, `AudioDeviceStream`'s **Parking**). On the default render device, so only where
/// the machine has one; with no SoundFont, since the park follows what holds sound and what comes out, and a silent
/// font makes the tails zero.
@Suite(.serialized, .enabled(if: OutputDeviceProbe.isAvailable))
struct IdleParkDeviceTests {
    static let staff = StaffAddress(partIndex: 0, staffIndexInPart: 0)

    /// One staff, two bars of quarter-note Cs in 4/4: 4 s at the default tempo.
    static func score() -> Score {
        let first = Voice(elements: [.timeSignature(TimeSignature(numerator: 4, denominator: 4))] + bar())
        let second = Voice(elements: bar())
        let staff = Staff(measures: [Measure(voices: [first]), Measure(voices: [second])])
        return Score(division: 480, parts: [Part(id: "p0", instrument: Instrument(id: "i"), staves: [staff])])
    }

    /// Four quarter-note Cs, each element made afresh (as a parser makes them) rather than one value repeated.
    private static func bar() -> [VoiceElement] {
        (0 ..< 4).map { _ in .chord(Chord(duration: .quarter, notes: [Note(pitch: 60, tpc: 14)])) }
    }

    static let firstNote = NoteID(staff: staff, measureIndex: 0, voiceIndex: 0, elementIndex: 1, noteIndexInChord: 0)

    /// Waits up to `seconds` for `condition`, checking every 20 ms. Answers whether it came true.
    private static func wait(seconds: Double, until condition: () -> Bool) -> Bool {
        let deadline = Date().addingTimeInterval(seconds)
        while Date() < deadline {
            if condition() { return true }
            Thread.sleep(forTimeInterval: 0.02)
        }
        return condition()
    }

    private static func makeEngine(_ policy: PlaybackIdleParkPolicy = .immediate) throws -> WindowsPlaybackEngine {
        let engine = WindowsPlaybackEngine(soundfontResolver: Fixtures.silentResolver, idleParkPolicy: policy)
        try engine.prepare(score: score())
        return engine
    }

    /// A prepared score with nothing played holds the device for the minimum quiet only, whatever the grace.
    @Test func aLoadedScoreWithNothingPlayedParks() throws {
        let engine = try Self.makeEngine(.deferred(grace: .seconds(60)))
        defer { engine.teardown() }
        #expect(Self.wait(seconds: 3) { engine.diagnostics.isOutputParked })
        #expect(engine.diagnostics.outputParks == 1)
    }

    @Test func aPreviewWakesAParkedOutputWhichParksAgainOnceItHasRung() throws {
        let engine = try Self.makeEngine()
        defer { engine.teardown() }
        let score = Self.score()
        #expect(Self.wait(seconds: 3) { engine.diagnostics.isOutputParked })
        engine.playPreview(noteID: Self.firstNote, in: score)
        #expect(Self.wait(seconds: 0.5) { !engine.diagnostics.isOutputParked })
        #expect(Self.wait(seconds: 3) { engine.diagnostics.isOutputParked })
        #expect(engine.diagnostics.outputParks == 2)
    }

    /// A held preview holds the output however long it is held; its note-off lets it park.
    @Test func aHeldPreviewHoldsTheOutputUntilReleased() throws {
        let engine = try Self.makeEngine()
        defer { engine.teardown() }
        #expect(Self.wait(seconds: 3) { engine.diagnostics.isOutputParked })
        engine.previewNoteOn(pitch: 60, onStaff: 0, atTick: 0)
        #expect(Self.wait(seconds: 0.5) { !engine.diagnostics.isOutputParked })
        Thread.sleep(forTimeInterval: 1.5)
        #expect(!engine.diagnostics.isOutputParked)
        engine.previewNoteOff(pitch: 60)
        #expect(Self.wait(seconds: 3) { engine.diagnostics.isOutputParked })
    }

    /// Playing holds the output through a silent font's silence; the transport moves on the restarted stream, and a
    /// pause lets it park.
    @Test func playingHoldsTheOutputAndAPauseLetsItPark() throws {
        let engine = try Self.makeEngine()
        defer { engine.teardown() }
        let score = Self.score()
        #expect(Self.wait(seconds: 3) { engine.diagnostics.isOutputParked })
        engine.play(in: score)
        #expect(Self.wait(seconds: 0.5) { !engine.diagnostics.isOutputParked })
        Thread.sleep(forTimeInterval: 1)
        #expect(!engine.diagnostics.isOutputParked)
        #expect(engine.currentTimeSeconds > 0.5)
        engine.pause()
        #expect(Self.wait(seconds: 3) { engine.diagnostics.isOutputParked })
    }

    /// After a sound, `deferred` keeps the output warm for its grace before parking.
    @Test func deferredKeepsTheOutputWarmForItsGrace() throws {
        let engine = try Self.makeEngine(.deferred(grace: .seconds(2)))
        defer { engine.teardown() }
        let score = Self.score()
        #expect(Self.wait(seconds: 3) { engine.diagnostics.isOutputParked })
        engine.playPreview(noteID: Self.firstNote, in: score)
        #expect(Self.wait(seconds: 0.5) { !engine.diagnostics.isOutputParked })
        // The 0.3 s ring, then 2 s of quiet: still warm at 1.5 s.
        Thread.sleep(forTimeInterval: 1.5)
        #expect(!engine.diagnostics.isOutputParked)
        #expect(Self.wait(seconds: 3) { engine.diagnostics.isOutputParked })
    }

    /// `teardown()` ends a parked stream's thread: nothing waits on a wake that never comes.
    @Test func teardownEndsAParkedStream() throws {
        let engine = try Self.makeEngine()
        #expect(Self.wait(seconds: 3) { engine.diagnostics.isOutputParked })
        engine.teardown()
        #expect(!engine.diagnostics.hasOutputDevice)
    }
}

/// Whether this machine has a default render device, for `IdleParkDeviceTests`' trait — outside the suite, since a
/// suite's own trait cannot read the suite's statics (`@Suite` resolves them circularly).
enum OutputDeviceProbe {
    static let isAvailable: Bool = {
        let engine = WindowsPlaybackEngine(soundfontResolver: Fixtures.silentResolver)
        defer { engine.teardown() }
        guard (try? engine.prepare(score: IdleParkDeviceTests.score())) != nil else { return false }
        return engine.diagnostics.hasOutputDevice
    }()
}
