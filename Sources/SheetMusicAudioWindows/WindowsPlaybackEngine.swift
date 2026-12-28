// swiftlint:disable file_length
import Foundation
import SheetMusicAudioCore
import SheetMusicAudioSwiftySynthCore
import SheetMusicCore
import SheetMusicMIDI
import Synchronization

/// Score playback on Windows, with the Apple `PlaybackEngine`'s operations under the same names and argument labels.
///
/// **Shape.** Android's, on the same shared core and the same synth: the score's SMF (`PreparedPlayback.render` →
/// `MidiSynthPostProcess`, what `AudioMidiBridge.renderMidi` gives Android) plays through SwiftySynth's sequencer on
/// one `HostedSynth`, and the metronome through a second synth over `MetronomeSequenceBuilder`'s click sequence
/// (Android's `MetronomeMixer`, the Apple SwiftySynth backend's second sequencer). The metronome is never taken out of
/// the render, so the two transports stay in step and a mute is a level, not a reload. Output is WASAPI shared mode
/// (`CWASAPI`).
///
/// **Time.** Both sequences run on the render thread's sample clock — they move by the frames rendered. Every position
/// this engine reports is the score player's tick — unrolled, as the SMF is — projected onto the notated timeline
/// (`PlaybackUnroll`, `PlaybackTimeline`), exactly as the Apple engine's AUMIDISynth path reads its sequencer's beat.
/// The device clock (`IAudioClock`) is not used for position: it counts frames the device played, which a seek or a
/// loop wrap does not rewind. Decisions that must land on the beat — the count-in's handover, the loop's wrap, the end
/// of the score, a preview's note-off — are taken on the render thread between 64-frame chunks (`PlaybackCore`).
///
/// **Threading.** Control calls come from one thread (folino's main actor), as the Apple engine's do from its
/// `@MainActor`; the engine is `@unchecked Sendable` rather than `@MainActor` so it has no UI framework to depend on.
/// Changes that happen on their own — the end of the score, the output device going and coming back — are reported
/// through `onEvent`, on the output thread.
///
/// **Output.** The stream opens with the first `prepare` and closes with `teardown`. A pause or stop happens in the
/// players (all sounds off), and releases ring out; once nothing holds sound and nothing audible comes out, the stream
/// parks — stops, as the Apple engine pauses its graph — after `idleParkPolicy`'s grace (`OutputIdlePark`), and the
/// next play or preview starts it again. The stream follows the default output device (`AudioDeviceStream`), and an
/// engine made with no device at all works and stays silent until one appears. An engine made `.offline` opens no
/// device at all: it is for `exportAudioFile`.
public final class WindowsPlaybackEngine: @unchecked Sendable {
    /// Where the engine's sound goes.
    public enum Output: Sendable, Equatable {
        /// WASAPI on the default render device, following it as it changes — playback.
        case defaultDevice
        /// Nowhere: no device is opened, the synths are built at `sampleRate`, and they render only when something
        /// pulls them — `exportAudioFile`. The engine a host makes to export.
        case offline(sampleRate: Double)
    }

    /// Something that happened without a control call asking for it. Delivered on the output thread: hop to the UI
    /// before touching it.
    public enum Event: Sendable, Equatable {
        /// Playback reached the end of the score and stopped (`state` is now `.stopped`, the cursor cleared) — the
        /// Apple engine's end-of-score `stop()`.
        case reachedEnd
        /// The output device went away or the default device changed. The stream is closed and being reopened on the
        /// current default; `state` and the position are kept, and nothing sounds until `deviceRecovered`. Which of
        /// the two it was: `onOutputDeviceRemoved`.
        case deviceLost
        /// Output resumed on the current default device.
        case deviceRecovered
    }

    /// What the output looks like and what it has been through, for a probe to report.
    public struct Diagnostics: Sendable, Equatable {
        /// The rate the synths render at, fixed for the engine's life (the default device's rate when output first
        /// opened, 48 kHz if there was no device).
        public let sampleRate: Double
        /// The shared buffer's size in frames on the current device.
        public let bufferFrames: Int
        /// The stream latency Windows reports for the current device.
        public let latencySeconds: Double
        /// Times the device found nothing queued while running — each an audible gap.
        public let underruns: Int
        public let hasOutputDevice: Bool
        /// Streams reopened after a device change or loss (or opened after starting with no device).
        public let deviceRebuilds: Int
        /// Close to reopen, for the last rebuild.
        public let lastDeviceRebuildSeconds: Double?
        /// Loop wraps since the last prepare.
        public let loopWraps: Int
        /// How many ticks past the count-in's end the metronome was when the last handover to the score happened.
        public let lastCountInHandoverLateTicks: Int?
        /// Whether the score synth has a SoundFont. A missing or unreadable one is not an error — the engine plays
        /// silence, as the Apple and Android engines do — so this is where it shows.
        public let soundFontLoaded: Bool
        /// The stream is stopped for want of anything to play (`idleParkPolicy`).
        public let isOutputParked: Bool
        /// Times the stream parked since it opened.
        public let outputParks: Int
    }

    /// The score last prepared, and everything derived from it once.
    struct LoadedScore {
        let score: Score
        let derivation: PlaybackScoreDerivation
        let rendered: MidiFile
        let sequences: LoadedSequences
    }

    private(set) var resolver: SoundfontResolver
    let metronomeClickProvider: MetronomeClickProvider?
    private var clickResolver: MetronomeClickResolver
    let core = PlaybackCore()
    let output: Output
    /// How long the stream keeps running once nothing sounds; see `PlaybackIdleParkPolicy`.
    public let idleParkPolicy: PlaybackIdleParkPolicy
    private(set) var deviceStream: AudioDeviceStream?
    private(set) var loaded: LoadedScore?
    /// Counts the prepares, reloads and teardowns started on the control thread: an asynchronous prepare
    /// (`prepare(_:)`) whose synths finish building after another of them installs nothing.
    var prepareGeneration = 0
    /// The host's recording strips and their mapped files (`setRecordingTracks`). The host's, not the score's: they
    /// survive a prepare and a teardown, and every new score synth is handed them.
    var recordingDeck = RecordingDeck()
    /// The alignment the transport and the recordings follow (`setAlignment`), kept for the same reason.
    var alignment = RecordingAlignment()

    /// Where generated metronome-click SoundFonts go (`MetronomeClickResolver`): the user's caches directory, as on
    /// the Apple engine.
    static let clickCacheDirectory: URL? = (
        FileManager.default.urls(for: .cachesDirectory, in: .userDomainMask).first
            ?? FileManager.default.temporaryDirectory,
    ).appendingPathComponent("SheetMusicMetronomeClicks", isDirectory: true)

    /// Nothing is opened here: the output device and the synths come with the first `prepare(score:)`, so an engine
    /// can be made, and survives, with no audio device at all. With `output` `.offline` no device is ever opened.
    /// `idleParkPolicy` is the Apple engine's: how long the output stays warm after the last sound.
    public init(
        soundfontResolver: SoundfontResolver, metronomeClickProvider: MetronomeClickProvider? = nil,
        output: Output = .defaultDevice, idleParkPolicy: PlaybackIdleParkPolicy = .immediate,
    ) {
        resolver = soundfontResolver
        self.metronomeClickProvider = metronomeClickProvider
        self.output = output
        self.idleParkPolicy = idleParkPolicy
        clickResolver = MetronomeClickResolver(
            provider: metronomeClickProvider, soundfontResolver: soundfontResolver,
            cacheDirectory: Self.clickCacheDirectory,
        )
    }

    deinit {
        teardown()
    }

    // MARK: Observed state

    public var state: PlaybackState {
        core.shared.withLock { $0.state }
    }

    /// The notated position sounding now: the score player's tick through the unroll map, pinned to the start during
    /// a count-in. `nil` before a play and after a stop, as on the Apple engine.
    public var currentCursor: ScoreCursor? {
        guard let loaded else { return nil }
        let (hasCursor, tick) = core.shared.withLock { ($0.hasCursor, $0.foldedReportedScoreTick) }
        guard hasCursor else { return nil }
        return loaded.derivation.timeline.frame(atTick: loaded.derivation.unroll.notatedTick(fromUnrolled: tick))?
            .cursor
    }

    public var loopRange: LoopRange? {
        core.shared.withLock { $0.loopRange }
    }

    /// One strip per (part × instrument), plus the metronome — `PlaybackChannelLayout`'s, as on the Apple engine.
    public var mixerChannels: [MixerChannel] {
        core.shared.withLock { $0.mixerChannels }
    }

    /// Always `false`: SoundFonts load synchronously inside `prepare(score:)` / `reloadSoundfont(resolver:)`, as on
    /// the Apple engine's AUMIDISynth path.
    public var isPreparingSoundfont: Bool {
        false
    }

    /// Current playback position in seconds, snapped to the frame sounding (the Apple engine's AUMIDISynth
    /// `currentTimeSeconds`): during a count-in the start position's time, and in a loop the folded, audible one.
    /// Under an alignment (`setAlignment`), the warped second of that frame's onset.
    public var currentTimeSeconds: TimeInterval {
        guard let loaded else { return 0 }
        let tick = core.shared.withLock { $0.foldedReportedScoreTick }
        let notated = loaded.derivation.unroll.notatedTick(fromUnrolled: tick)
        guard let frame = loaded.derivation.timeline.frame(atTick: notated) else { return 0 }
        if let warped = outputSeconds(atUnrolledTick: tick - (notated - frame.tick)) {
            return warped
        }
        return frame.timeSeconds
    }

    /// Total playable duration in seconds for the loaded score (notated; warped under an alignment). Zero before
    /// `prepare(score:)`.
    public var totalTimeSeconds: TimeInterval {
        guard let loaded else { return 0 }
        if let warped = outputSeconds(atUnrolledTick: core.shared.withLock { $0.totalTicks }) {
            return warped
        }
        return loaded.derivation.timeline.totalSeconds
    }

    /// Like `currentTimeSeconds`, but continuous between frames — the Apple engine's `currentTimeSecondsContinuous`,
    /// for a pitch bar or anything else that moves between chords. Warped under an alignment;
    /// `notatedTimeSecondsContinuous` stays notated.
    public var currentTimeSecondsContinuous: TimeInterval {
        guard hasAlignment else { return notatedTimeSecondsContinuous }
        let tick = core.shared.withLock { $0.foldedReportedScoreTick }
        return outputSeconds(atUnrolledTick: tick) ?? notatedTimeSecondsContinuous
    }

    /// The loaded score's derivation, for the probe's read-backs.
    var loadedDerivation: PlaybackScoreDerivation? {
        loaded?.derivation
    }

    public var diagnostics: Diagnostics {
        var stats = deviceStream?.currentStats ?? AudioDeviceStream.Stats()
        if case let .offline(sampleRate) = output {
            stats.sampleRate = sampleRate
        }
        let (wraps, handover, soundFont) = core.shared.withLock { shared in
            (shared.loopWraps, shared.lastHandoverLateTicks, shared.session?.score.soundFontLoaded ?? false)
        }
        return Diagnostics(
            sampleRate: stats.sampleRate, bufferFrames: stats.bufferFrames, latencySeconds: stats.latencySeconds,
            underruns: stats.underruns, hasOutputDevice: stats.hasDevice, deviceRebuilds: stats.rebuilds,
            lastDeviceRebuildSeconds: stats.lastRebuildSeconds, loopWraps: wraps,
            lastCountInHandoverLateTicks: handover, soundFontLoaded: soundFont, isOutputParked: stats.isParked,
            outputParks: stats.parks,
        )
    }

    /// Called on the output thread for changes no control call asked for; see `Event`.
    public var onEvent: (@Sendable (Event) -> Void)? {
        get { core.shared.withLock { $0.onEvent } }
        set { core.shared.withLock { $0.onEvent = newValue } }
    }

    /// Called on the output thread when the device playback was going through went away — unplugged, disabled or
    /// removed — as opposed to a new default taking over while it stays (headphones plugged in). Arrives between
    /// `deviceLost` and `deviceRecovered`, at most once per loss, and usually before the stream reopens on the new
    /// default, so a host that pauses here does so before the music reaches the speakers.
    ///
    /// The engine itself neither pauses nor stops: as on Apple platforms, where a host pauses on
    /// `AVAudioSession.RouteChangeReason.oldDeviceUnavailable`, that is the host's call. A laptop whose speakers and
    /// headphone jack are one endpoint switches inside its driver, and Windows reports nothing for it.
    public var onOutputDeviceRemoved: (@Sendable () -> Void)? {
        get { core.shared.withLock { $0.onOutputDeviceRemoved } }
        set { core.shared.withLock { $0.onOutputDeviceRemoved = newValue } }
    }

    // MARK: Preparing

    /// Loads `score`: derives its timeline and mixer, renders its SMF and the metronome's, starts the output on first
    /// use and builds the synths. Playback stops, the loop is cleared and the mixer returns to the score's defaults;
    /// rate, tuning, transposition, the master stage and level monitoring survive, as on the Apple engine.
    ///
    /// Synchronous. The SoundFont is loaded only when it is not the one already loaded — an edit's re-prepare keeps
    /// the synth — and for an edited score `replaceScore(with:)` keeps everything but the sequence.
    ///
    /// - Throws: when SwiftySynth cannot make a synth or read a sequence, or the SMF cannot be written. Having no
    ///   output device is not an error.
    public func prepare(score: Score) throws {
        try prepareFully(score: score, derivation: PreparedPlayback.derive(score: score), renderedMidi: nil)
    }

    /// The swap itself (`WindowsPlaybackEngine+Replace.swift` keeps the transport around it): in place when the layout
    /// is unchanged, with `seat` set in the same critical section; else a full prepare. `play(from:in:countIn:)` calls
    /// it with no seat, since it positions the transport itself.
    func swapScore(with prepared: PreparedPlayback, seating seat: TransportSeat?) throws -> ScoreReplacementOutcome {
        // An asynchronous prepare still building its synths would install an older score over this one.
        prepareGeneration &+= 1
        guard let loaded, loaded.derivation.channelLayout == prepared.channelLayout else {
            try prepareFully(prepared)
            return .fullyPrepared
        }
        let sequences = try LoadedSequences(rendered: prepared.renderedMidi, derivation: prepared.derivation)
        let replaced = try core.shared.withLock { shared throws -> Bool in
            shared.stopPlayers(silence: .cut)
            shared.cancelPreviews()
            guard var session = shared.session else { return false }
            // Attached under the lock, in place of the old ones: see `PlayerHandle.make`.
            let players = try Self.makePlayers(
                for: sequences, score: session.score, metronome: session.metronome, rate: shared.rate,
            )
            Self.deletePlayers(of: session)
            session.scorePlayer = players.score
            session.metronomePlayer = players.metronome
            session.metronomeWholeBodyOffsetTicks = 0
            shared.session = session
            shared.install(prepared.derivation, keepingMixer: true)
            shared.applyTuning()
            shared.reassertChannelState()
            shared.applyMixerState()
            if let seat {
                shared.seat(seat)
            }
            return true
        }
        guard replaced else {
            try prepareFully(prepared)
            return .fullyPrepared
        }
        if let synth = core.shared.withLock({ $0.session?.score }) {
            installRecordings(on: synth, isNew: false, score: prepared.score)
        }
        self.loaded = LoadedScore(
            score: prepared.score, derivation: prepared.derivation, rendered: prepared.renderedMidi,
            sequences: sequences,
        )
        return .swappedInPlace
    }

    /// Swaps the SoundFont resolver and rebuilds the synths on it in place, keeping the position, the playing or
    /// paused transport, the loop, the mixer, rate and tuning — the Apple engine's `restartGraphPreservingState`. The
    /// metronome follows too: its click resolver is rebuilt on the new resolver.
    ///
    /// Before the first `prepare(score:)` this only replaces the resolver. A synth SwiftySynth cannot build leaves the
    /// old ones playing; a SoundFont it cannot load plays silence (`diagnostics.soundFontLoaded`).
    public func reloadSoundfont(resolver newResolver: SoundfontResolver) {
        // An asynchronous prepare in flight was building on the old resolver's SoundFonts.
        prepareGeneration &+= 1
        resolver = newResolver
        clickResolver = MetronomeClickResolver(
            provider: metronomeClickProvider, soundfontResolver: newResolver, cacheDirectory: Self.clickCacheDirectory,
        )
        guard let loaded else { return }
        // A prepared device engine's stream is already open; an offline engine's rate is its own.
        let sampleRate = startOutputIfNeeded()
        let rate = core.shared.withLock { $0.rate }
        let scoreSynth: SynthHandle
        let metronomeSynth: SynthHandle
        let players: (score: PlayerHandle, metronome: PlayerHandle)
        do {
            scoreSynth = try SynthHandle.make(sampleRate: sampleRate, soundFontURL: newResolver.defaultGMSoundfontURL)
            do {
                metronomeSynth = try SynthHandle.make(
                    sampleRate: sampleRate, soundFontURL: clickResolver.resolvedSoundFontURL(), effects: false,
                )
            } catch {
                scoreSynth.delete()
                throw error
            }
            // Neither synth renders yet, so their sequences can be attached outside the lock.
            do {
                players = try Self.makePlayers(
                    for: loaded.sequences, score: scoreSynth, metronome: metronomeSynth, rate: rate,
                )
            } catch {
                scoreSynth.delete()
                metronomeSynth.delete()
                throw error
            }
        } catch {
            return
        }
        // Before it renders: the stretcher goes in ahead of the first track list.
        installRecordings(on: scoreSynth, isNew: true, score: loaded.score)
        let retired = core.shared.withLock { shared -> Session? in
            let old = shared.session
            shared.adopt(Session(
                score: scoreSynth, metronome: metronomeSynth, scorePlayer: players.score,
                metronomePlayer: players.metronome,
            ))
            return old
        }
        // Nothing renders the old synths any more.
        if let retired {
            Self.deletePlayers(of: retired)
            retired.score.delete()
            retired.metronome.delete()
        }
    }

    private func prepareFully(_ prepared: PreparedPlayback) throws {
        try prepareFully(score: prepared.score, derivation: prepared.derivation, renderedMidi: prepared.renderedMidi)
    }

    func prepareFully(score: Score, derivation: PlaybackScoreDerivation, renderedMidi: MidiFile?) throws {
        // Overtakes an asynchronous prepare still building its synths (`prepare(_:)`).
        prepareGeneration &+= 1
        let layout = derivation.channelLayout
        let rendered = try renderedMidi ?? PreparedPlayback.render(score: score, channelLayout: layout)
        let sequences = try LoadedSequences(rendered: rendered, derivation: derivation)
        let sampleRate = startOutputIfNeeded()
        stop()
        let synths = try synthPlan(sampleRate: sampleRate).build()
        try install(
            score: score, derivation: derivation, rendered: rendered, sequences: sequences, sampleRate: sampleRate,
            synths: synths,
        )
    }

    /// Puts what a prepare built in place: the recordings on a new score synth, the players under the lock with the
    /// derivation and the score's mixer, then the synths it replaced deleted. Called on the engine's control thread,
    /// with nothing playing (`stop()` first). On a failure the synths `synths` built are deleted.
    func install(
        score: Score, derivation: PlaybackScoreDerivation, rendered: MidiFile, sequences: LoadedSequences,
        sampleRate: Double, synths: PreparedSynths,
    ) throws {
        let scoreSynth = synths.score
        let metronomeSynth = synths.metronome
        // Before a new synth renders: the stretcher goes in ahead of the first track list.
        installRecordings(
            on: scoreSynth, isNew: synths.built.contains { $0.isSame(as: scoreSynth) }, score: score,
        )

        let retired: Session?
        do {
            retired = try core.shared.withLock { shared throws -> Session? in
                // Sequences are attached under the lock: see `PlayerHandle.make`.
                let players = try Self.makePlayers(
                    for: sequences, score: scoreSynth, metronome: metronomeSynth, rate: shared.rate,
                )
                let old = shared.session
                shared.cancelPreviews()
                if let old {
                    Self.deletePlayers(of: old)
                }
                // A kept synth goes back to a new synth's state; `reassertChannelState` then sets what the score uses.
                if let old, old.score.isSame(as: scoreSynth) {
                    scoreSynth.systemReset()
                }
                if let old, old.metronome.isSame(as: metronomeSynth) {
                    metronomeSynth.systemReset()
                }
                shared.session = Session(
                    score: scoreSynth, metronome: metronomeSynth, scorePlayer: players.score,
                    metronomePlayer: players.metronome,
                )
                shared.sampleRate = sampleRate
                shared.install(derivation, keepingMixer: false)
                shared.applyTuning()
                shared.reassertChannelState()
                shared.applyMixerState()
                return old
            }
        } catch {
            synths.discard()
            throw error
        }
        // Nothing renders a replaced synth any more; its players went under the lock.
        if let retired {
            if !retired.score.isSame(as: scoreSynth) {
                retired.score.delete()
            }
            if !retired.metronome.isSame(as: metronomeSynth) {
                retired.metronome.delete()
            }
        }
        loaded = LoadedScore(score: score, derivation: derivation, rendered: rendered, sequences: sequences)
        // The mixer went back to the score's defaults, and with it the solo bus the recordings' gains resolve against.
        if !recordingDeck.tracks.isEmpty {
            applyRecordingMix()
        }
    }

    /// Which synths a prepare installs at `sampleRate`: a loaded synth whose SoundFont is still the one to load is kept
    /// (loading a General MIDI SoundFont takes long), the rest are to be built (`SynthPlan.build()`). Read on the
    /// control thread; nothing is built or installed here.
    func synthPlan(sampleRate: Double) -> SynthPlan {
        let current = core.shared.withLock { shared in
            shared.session.map { (score: $0.score, metronome: $0.metronome) }
        }
        let scoreURL = resolver.defaultGMSoundfontURL
        let clickURL = clickResolver.resolvedSoundFontURL()
        let keptScore = current.flatMap { kept in
            kept.score.soundFontURL == scoreURL && kept.score.sampleRate == sampleRate ? kept.score : nil
        }
        let keptMetronome = current.flatMap { kept in
            kept.metronome.soundFontURL == clickURL && kept.metronome.sampleRate == sampleRate ? kept.metronome : nil
        }
        return SynthPlan(
            sampleRate: sampleRate, keptScore: keptScore, keptMetronome: keptMetronome, scoreURL: scoreURL,
            clickURL: clickURL,
        )
    }

    /// Starts a parked stream again (`AudioDeviceStream.resume()`). Called by every control call that schedules sound
    /// — a play, a preview — after the shared state says so.
    func wakeOutput() {
        deviceStream?.resume()
    }

    /// Starts the output on first use and answers the rate the synths have to render at — for an offline engine, its
    /// own rate, with nothing started.
    func startOutputIfNeeded() -> Double {
        if case let .offline(sampleRate) = output {
            return sampleRate
        }
        if let deviceStream {
            return deviceStream.sampleRate
        }
        let core = core
        let stream = AudioDeviceStream(
            render: { buffer, frames in core.render(into: buffer, frames: frames) },
            notify: { notice in core.deliver(notice) },
            idleParkPolicy: idleParkPolicy,
        )
        stream.start()
        deviceStream = stream
        return stream.sampleRate
    }

    private static func makePlayers(
        for sequences: LoadedSequences, score: SynthHandle, metronome: SynthHandle, rate: Float,
    ) throws -> (score: PlayerHandle, metronome: PlayerHandle) {
        let scorePlayer = try PlayerHandle.make(on: score, prepared: sequences.score, rate: rate)
        do {
            return try (scorePlayer, PlayerHandle.make(on: metronome, prepared: sequences.metronome, rate: rate))
        } catch {
            scorePlayer.delete()
            throw error
        }
    }

    private static func deletePlayers(of session: Session) {
        session.scorePlayer.delete()
        session.metronomePlayer.delete()
    }

    // MARK: Teardown

    /// Stops, closes the output and frees the synths. Safe to call more than once; a later `prepare(score:)` starts
    /// everything again. The master stage, rate, tuning and transposition are kept, as on the Apple engine.
    public func teardown() {
        // An asynchronous prepare in flight must not install into a closed engine.
        prepareGeneration &+= 1
        stop()
        let retired = core.shared.withLock { shared -> Session? in
            let session = shared.session
            shared.cancelPreviews()
            shared.session = nil
            shared.strips = []
            shared.loopRange = nil
            shared.transportLoop = nil
            shared.totalTicks = 0
            return session
        }
        deviceStream?.stop()
        deviceStream = nil
        if let retired {
            Self.deletePlayers(of: retired)
            retired.score.delete()
            retired.metronome.delete()
        }
        loaded = nil
    }
}

/// The two sequences a loaded score plays — the score's own, and the metronome's — parsed for attaching, outside the
/// engine's lock.
struct LoadedSequences: Sendable {
    /// The unrolled render with the mixer-owned channels' tick-0 program and CC 7 stripped
    /// (`MidiSynthPostProcess`) — the bytes `AudioMidiBridge.renderMidi` hands Android.
    let score: HostedSynth.PreparedSequence
    /// The score's tempo map and a click on every unrolled beat (`MetronomeSequenceBuilder`), the Apple SwiftySynth
    /// backend's and Android's metronome sequence.
    let metronome: HostedSynth.PreparedSequence

    init(rendered: MidiFile, derivation: PlaybackScoreDerivation) throws {
        var midi = rendered
        MidiSynthPostProcess.apply(
            midi: &midi, mixerManagedChannels: derivation.channelLayout.liveChannelPlan.managedChannels,
        )
        score = try PlayerHandle.prepare(MidiWriter.write(midi))
        metronome = try PlayerHandle.prepare(MidiWriter.write(MetronomeSequenceBuilder.metronomeOnlySequence(
            rendered: rendered, metronomeBeats: derivation.metronomeBeats,
        )))
    }
}
