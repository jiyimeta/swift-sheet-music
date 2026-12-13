import Foundation
@testable import SheetMusicAudioCore
@_spi(PlaybackProbe) @testable import SheetMusicAudioWindows
import SheetMusicCore
import Testing

/// `prepare(_:)`: a score derived elsewhere, its synths built off the control thread and installed on it. Offline,
/// with no SoundFont; the control thread is the main actor, as in an app.
@MainActor
struct AsyncPrepareTests {
    static func engine() -> WindowsPlaybackEngine {
        WindowsPlaybackEngine(
            soundfontResolver: Fixtures.silentResolver, output: .offline(sampleRate: CountInTransportTests.sampleRate),
        )
    }

    @Test func itInstallsTheScoreItWasGiven() async throws {
        let engine = Self.engine()
        defer { engine.teardown() }
        let score = CountInTransportTests.score(measures: 3)
        try await engine.prepare(PreparedPlayback.make(score: score))
        #expect(engine.loaded?.score == score)
        engine.play(from: .beat(measureIndex: 1, tickInMeasure: 0), in: score)
        CountInTransportTests.pull(engine, seconds: 0.2)
        #expect(engine.state == .playing)
        #expect(engine.currentCursor?.measureIndex == 1)
    }

    /// A prepare started while another builds its synths overtakes it: the first throws and installs nothing, and the
    /// score left loaded is the second's.
    @Test func aLaterPrepareOvertakesOneStillBuilding() async throws {
        let engine = Self.engine()
        defer { engine.teardown() }
        let gate = BuildGate()
        let first = try PreparedPlayback.make(score: CountInTransportTests.score(measures: 2))
        let overtaken = Task { @MainActor in try await engine.prepare(first) { try gate.build($0) } }
        try await gate.waitUntilBuilding()
        let second = CountInTransportTests.score(measures: 5)
        try engine.prepare(score: second)
        gate.release()
        await #expect(throws: CancellationError.self) { try await overtaken.value }
        #expect(engine.loaded?.score == second)
    }

    /// A teardown while the synths are being built leaves the engine torn down, with nothing installed.
    @Test func aTeardownWhileBuildingInstallsNothing() async throws {
        let engine = Self.engine()
        let gate = BuildGate()
        let prepared = try PreparedPlayback.make(score: CountInTransportTests.score())
        let overtaken = Task { @MainActor in try await engine.prepare(prepared) { try gate.build($0) } }
        try await gate.waitUntilBuilding()
        engine.teardown()
        gate.release()
        await #expect(throws: CancellationError.self) { try await overtaken.value }
        #expect(engine.loaded == nil)
    }

    /// A cancelled task installs nothing once the build it cannot interrupt has finished.
    @Test func aCancelledPrepareInstallsNothing() async throws {
        let engine = Self.engine()
        defer { engine.teardown() }
        let gate = BuildGate()
        let prepared = try PreparedPlayback.make(score: CountInTransportTests.score())
        let cancelled = Task { @MainActor in try await engine.prepare(prepared) { try gate.build($0) } }
        try await gate.waitUntilBuilding()
        cancelled.cancel()
        gate.release()
        await #expect(throws: CancellationError.self) { try await cancelled.value }
        #expect(engine.loaded == nil)
    }

    /// The build runs on a thread of its own, not the control thread (told by its marker: a thread's name reads `""`
    /// from inside it on Windows).
    @Test func theBuildRunsOnAThreadOfItsOwn() async throws {
        let onPrepareThread = try await WindowsPlaybackEngine.offControlThread {
            WindowsPlaybackEngine.isOnPrepareThread
        }
        #expect(onPrepareThread)
        #expect(!WindowsPlaybackEngine.isOnPrepareThread)
    }
}

/// A synth build that waits, on its own thread, until the test lets it go.
private final class BuildGate: @unchecked Sendable {
    private let lock = NSLock()
    private var building = false
    private let gate = DispatchSemaphore(value: 0)

    func build(_ plan: SynthPlan) throws -> PreparedSynths {
        lock.withLock { building = true }
        _ = gate.wait(timeout: .now() + 10)
        return try plan.build()
    }

    func release() {
        gate.signal()
    }

    func waitUntilBuilding() async throws {
        let deadline = Date().addingTimeInterval(10)
        while !lock.withLock({ building }) {
            try #require(Date() < deadline)
            try await Task.sleep(nanoseconds: 5_000_000)
        }
    }
}
