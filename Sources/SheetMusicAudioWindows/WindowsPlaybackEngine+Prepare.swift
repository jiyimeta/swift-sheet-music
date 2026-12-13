import Foundation
import SheetMusicAudioCore
import SheetMusicCore

// A prepare from a score derived elsewhere, with its slow half off the control thread (`prepare(_:)`): which synths it
// needs (`SynthPlan`), building them anywhere, and what the build hands back to be installed (`PreparedSynths`).

extension WindowsPlaybackEngine {
    /// Loads a score derived elsewhere (`PreparedPlayback.make(score:)`, which may itself run off the control thread):
    /// `prepare(score:)` without deriving the score again, and with its slow half off the control thread — the
    /// sequences SwiftySynth plays, and the SoundFonts read and the synths built on them, a General MIDI font (~200 MB)
    /// read whole on Windows. The output is started and what is built installed on the calling thread, as
    /// `prepare(score:)` does them (`nonisolated(nonsending)`: called from the main actor, it comes back to it), so it
    /// is called from the engine's control thread like every other control call. Playback stops, the loop is cleared
    /// and the mixer returns to the score's defaults only once the synths are built, not when it is called.
    ///
    /// A prepare that another prepare, a `reloadSoundfont(resolver:)` or a `teardown()` overtakes while its synths are
    /// being built installs nothing and throws `CancellationError`, deleting what it built; so does one whose task is
    /// cancelled, once the build it cannot interrupt has finished.
    ///
    /// - Throws: as `prepare(score:)` does, or `CancellationError`.
    public nonisolated(nonsending) func prepare(_ prepared: PreparedPlayback) async throws {
        try await prepare(prepared) { plan in try plan.build() }
    }

    /// `prepare(_:)` with the synths built by `build`, on the build's thread: a test's seam to hold the build.
    nonisolated(nonsending) func prepare(
        _ prepared: PreparedPlayback, build: @escaping @Sendable (SynthPlan) throws -> PreparedSynths,
    ) async throws {
        prepareGeneration &+= 1
        let generation = prepareGeneration
        let sampleRate = startOutputIfNeeded()
        let plan = synthPlan(sampleRate: sampleRate)
        let derivation = prepared.derivation
        let rendered = prepared.renderedMidi
        let (sequences, synths) = try await Self.offControlThread {
            let sequences = try LoadedSequences(rendered: rendered, derivation: derivation)
            return try (sequences, build(plan))
        }
        guard generation == prepareGeneration, !Task.isCancelled else {
            synths.discard()
            throw CancellationError()
        }
        stop()
        try install(
            score: prepared.score, derivation: derivation, rendered: rendered, sequences: sequences,
            sampleRate: sampleRate, synths: synths,
        )
    }

    /// Runs `work` on a thread of its own and returns what it returns: a build that reads a SoundFont whole blocks its
    /// thread for up to seconds, which on the cooperative pool would hold one of a two-core machine's two threads.
    static func offControlThread<Value: Sendable>(
        _ work: @escaping @Sendable () throws -> Value,
    ) async throws -> Value {
        try await withCheckedThrowingContinuation { continuation in
            let thread = Thread {
                Thread.current.threadDictionary[prepareThreadMarker] = true
                continuation.resume(with: Result { try work() })
            }
            thread.name = "SheetMusicAudioWindows prepare"
            thread.start()
        }
    }

    /// The thread-dictionary key `offControlThread` sets on its thread: a thread's `name` reads `""` from inside it on
    /// Windows, so this is how a test tells that thread from the caller's.
    static let prepareThreadMarker = "SheetMusicAudioWindows.prepare"

    /// Whether the calling thread is one `offControlThread` started.
    static var isOnPrepareThread: Bool {
        Thread.current.threadDictionary[prepareThreadMarker] != nil
    }
}

/// The synths a prepare installs at one sample rate: those it keeps, and the SoundFonts of those it has to build.
struct SynthPlan: Sendable {
    let sampleRate: Double
    /// The loaded score synth, when its SoundFont is still the one to load.
    let keptScore: SynthHandle?
    /// The loaded metronome synth, likewise.
    let keptMetronome: SynthHandle?
    let scoreURL: URL?
    let clickURL: URL?

    /// Builds the synths the plan does not keep, loading their SoundFonts. Touches nothing of the engine's, so it may
    /// run on any thread; a synth built before a failure is deleted.
    func build() throws -> PreparedSynths {
        var built: [SynthHandle] = []
        do {
            let score: SynthHandle
            if let keptScore {
                score = keptScore
            } else {
                score = try SynthHandle.make(sampleRate: sampleRate, soundFontURL: scoreURL)
                built.append(score)
            }
            let metronome: SynthHandle
            if let keptMetronome {
                metronome = keptMetronome
            } else {
                metronome = try SynthHandle.make(sampleRate: sampleRate, soundFontURL: clickURL, effects: false)
                built.append(metronome)
            }
            return PreparedSynths(score: score, metronome: metronome, built: built)
        } catch {
            built.forEach { $0.delete() }
            throw error
        }
    }
}

/// What `SynthPlan.build()` hands back: the score and metronome synths to install, and which of them are new.
struct PreparedSynths: Sendable {
    let score: SynthHandle
    let metronome: SynthHandle
    let built: [SynthHandle]

    /// Deletes the synths built for an install that does not happen. Only before anything renders them.
    func discard() {
        built.forEach { $0.delete() }
    }
}
