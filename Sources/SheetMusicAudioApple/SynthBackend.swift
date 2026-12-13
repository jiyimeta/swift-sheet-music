import AVFoundation
import Foundation
import SheetMusicAudioCore
import SheetMusicMIDI

/// Pluggable synth + transport backend for `PlaybackEngine`.
///
/// `PlaybackEngine` owns the backend-agnostic orchestration (master chain,
/// mixer model, `PlaybackTimeline`, cursor timer, loop-wrap decisions, state
/// machine, public API). It delegates the parts that differ between synth
/// engines — building the synth, loading a SoundFont, per-channel note / CC /
/// program delivery, and SMF-driven transport — to a `SynthBackend`.
///
/// The built-in fallback is Apple's AUMIDISynth (`AVAudioUnitMIDIInstrument` +
/// `AVAudioSequencer`), whose code stays inline in `PlaybackEngine` and is used
/// when no backend is injected. `SwiftySynthBackend` (in the
/// `SheetMusicAudioSwiftySynth` product, wrapping the pure-Swift MIT SwiftySynth)
/// fixes AUMIDISynth's voice-stealing pathology on iOS and macOS — a host
/// constructs it and injects it.
///
/// All members are `@MainActor`: the host drives transport and mixing from the
/// main actor; a backend's own audio render thread is its private concern
/// (e.g. `SwiftySynthBackend`'s `AVAudioSourceNode` render block).
@MainActor
public protocol SynthBackend: AnyObject {
    /// The single audio node the engine connects into its score-gain mixer.
    var outputNode: AVAudioNode { get }

    /// Attach the backend's node(s) to `engine` (called once, at engine build).
    func attach(to engine: AVAudioEngine)

    /// Build / reconfigure the synth for a freshly-prepared score and load
    /// `soundfontURL`. `drumChannels` are the renderer-assigned MIDI channels
    /// that should render as percussion. Called from `prepare(score:)` and
    /// again from `reloadSoundfont(...)` (with a new URL).
    ///
    /// `metronomeSoundfontURL` is the click sound resolved from the host's
    /// `MetronomeClickProvider` (a generated click SF2, a host SF2, or `nil` for
    /// the GM drum-kit fallback). A backend that renders the metronome on its own
    /// synth MUST load it there when non-`nil`; passing only `soundfontURL` would
    /// click with the score font's GM wood blocks (notes 76 / 77) and silently
    /// ignore the host's click samples. It arrives here rather than through a
    /// second call so one `prepare` remains one atomic (possibly asynchronous)
    /// load.
    ///
    /// May load the SoundFont asynchronously (off the main actor) — a large
    /// General-MIDI font is tens of MB and parsing it on the main actor would
    /// freeze the UI. A backend that loads asynchronously reports `isReady ==
    /// false` until the synth lands and flips `onReadyChanged`; a backend that
    /// loads synchronously stays `isReady == true` throughout.
    ///
    /// Contract while `isReady == false`: transport / program / note / tuning
    /// commands (`loadSequence`, `seek`, `setProgram`, `startNote`, …) may be
    /// silently dropped because the synth doesn't exist yet. The engine honors
    /// this by deferring play until ready and re-asserting mixer + tuning state on
    /// the next `backendPlay`; a direct caller must await readiness before driving
    /// the transport.
    func prepare(
        soundfontURL: URL?, metronomeSoundfontURL: URL?, drumChannels: Set<UInt8>,
    )

    /// `false` while an asynchronous SoundFont load kicked by `prepare` is still
    /// in flight; `true` once the synth is playable. A synchronously-loading
    /// backend is always `true`. The engine reads this to defer a play requested
    /// mid-load until the synth is ready, and surfaces it as
    /// `PlaybackEngine.isPreparingSoundfont`.
    var isReady: Bool { get }

    /// Fired on the main actor whenever `isReady` flips. The engine installs a
    /// handler that updates `isPreparingSoundfont` and starts any play that was
    /// deferred while the SoundFont was loading.
    var onReadyChanged: (@MainActor (Bool) -> Void)? { get set }

    /// Load the rendered, playback-post-processed SMF into the transport.
    /// `timeline` provides tick↔seconds for backends whose transport clock is
    /// time-based (e.g. SwiftySynth) rather than tick-based.
    func loadSequence(_ midi: MidiFile, timeline: PlaybackTimeline)

    /// Hand the backend the projection between the NOTATED timeline the engine
    /// speaks in and the UNROLLED SMF it just loaded — the sequence
    /// `MidiRenderer.render` produces has repeats and jumps expanded, so the two
    /// clocks are the same only on a score without a repeat plan.
    ///
    /// Every tick the engine passes (`seek(toTick:)`) is a notated score tick and
    /// every position it reads back (`currentTick`) is expected in the same
    /// coordinates; a time-based backend has to run both through this map or it
    /// seeks into — and reports from — the wrong measure-play. Called right after
    /// `loadSequence`, and always before the next transport move.
    ///
    /// A backend whose transport is tick-based, or that maps ticks to its transport itself, may ignore the map;
    /// ignoring it is correct only on a score without a repeat plan.
    func setUnrolledTimeMap(_ map: UnrolledTimeMap)

    /// Load the metronome-only SMF (click track + the score's tempo map) onto
    /// the backend's separate metronome transport, kept in lockstep with the
    /// score. Muting it (`setMetronomeMuted`) is then a live flag flip — no
    /// score-SMF reload, so a toggle never resets the score synth's voices.
    ///
    /// `offsetSeconds` is how far AHEAD of the score transport this sequence
    /// runs. It is `0` for the ordinary body metronome and `> 0` for a count-in
    /// sequence, which carries a pre-roll the score's SMF does not: the backend
    /// adds it to every metronome seek so the two transports stay aligned once
    /// the pre-roll has elapsed.
    func loadMetronomeSequence(_ midi: MidiFile, offsetSeconds: TimeInterval)

    /// Silence / restore the metronome without reloading anything. The
    /// metronome transport keeps advancing while muted so an un-mute lands on
    /// the beat.
    func setMetronomeMuted(_ muted: Bool)

    /// Linear gain for the backend's own metronome mix (the mixer's metronome strip). Separate from
    /// `setMetronomeMuted`, which silences without turning down. Persisted by the backend across sequence /
    /// SoundFont reloads, like `setRate` / `setTuning`.
    func setMetronomeVolume(_ volume: Float)

    /// Transport control. `currentTick` is the SMF-tick clock the cursor timer
    /// polls; `seek` and loop-wrap both move the transport in tick space.
    ///
    /// **`pause()` must leave nothing sounding.** Stopping the transport stops event dispatch, so the note-offs
    /// belonging to whatever was sounding at that instant never arrive and those voices stay in their sustain
    /// segment — and the host parks the `AVAudioEngine` right afterwards, which freezes them there rather than
    /// letting them release. They are still at full amplitude the next time anything starts the graph, which is
    /// usually `playPreview` resuming it for a single note: the paused chord then comes back under the preview.
    /// A backend ends its own voices on `pause()` for the same reason it does on `stop()`.
    func play()
    func pause()
    func stop()
    func seek(toTick tick: Int)
    var currentTick: Int { get }

    /// Start playing, but hold the SCORE transport first while the metronome
    /// transport — already loaded with a count-in sequence — plays the pre-roll,
    /// so the body comes in as the count ends. The count MUST be audible during
    /// that window whatever `setMetronomeMuted` says: counting in is an explicit
    /// request, not the metronome toggle.
    ///
    /// `seconds` is on the SEQUENCE clock — the clock `loadMetronomeSequence(_:offsetSeconds:)` speaks, i.e.
    /// `CountInBeats.Result.preRollSeconds(division:)` at rate 1. The metronome transport plays the pre-roll at
    /// the rate `setRate` set, so the backend holds the score for `seconds / rate` of output; holding `seconds`
    /// would start the music part way through the count whenever the rate is not 1. A backend following an
    /// alignment (`setPlaybackAlignment(warp:segments:)`) counts at the speed it plays the measure it counts into,
    /// and holds the score for as long as that takes.
    ///
    /// The wait belongs to the backend rather than the engine because it is the
    /// only place with a sample clock: a main-actor timer would quantize the
    /// downbeat to whichever render buffer happened to notice the deadline had
    /// passed, which is audible as an unsteady count.
    func play(afterCountInSeconds seconds: TimeInterval)

    /// Raw transport position in seconds on the backend's own clock, before
    /// any score-tick mapping. `currentTick` is the identity-mapped
    /// convenience (position → timeline tick); the engine reads this raw value
    /// directly when it must account for a count-in pre-roll offset the
    /// backend's loaded SMF carries but the backend itself doesn't know about.
    var currentPositionSeconds: TimeInterval { get }

    /// Whether the transport has dispatched every message of the loaded SMF —
    /// the backend's own "the piece is over" signal, in the SMF's coordinates.
    ///
    /// This is what the engine stops on, deliberately in preference to comparing
    /// a polled position against `PlaybackTimeline`. The loaded SMF is the
    /// UNROLLED render (repeats / jumps expanded) and may additionally carry a
    /// count-in pre-roll shift, while the timeline is notated and un-shifted — so
    /// any timeline-space end comparison has to reconstruct both offsets and gets
    /// it wrong on exactly the scores where it matters. The transport already
    /// knows, in its own coordinates, whether it ran out of messages.
    ///
    /// Index-based, so release tails may still be sounding when it flips, and it
    /// reads `true` before the first `play` / after a transport reset — the engine
    /// only consults it while `.playing`, which it cannot be before a `play`.
    var isAtEnd: Bool { get }

    /// Playback speed multiplier (`1.0` = native tempo).
    func setRate(_ rate: Float)

    /// Whole-score tuning: `cents` is the A4 calibration offset from 440 Hz;
    /// `transposeSemitones` shifts pitched channels (drums stay at concert
    /// pitch). Persisted by the backend across sequence reloads.
    func setTuning(cents: Double, transposeSemitones: Int)

    /// Per-channel live control (mixer program / volume, tap preview).
    func setProgram(channel: UInt8, program: UInt8)
    func sendVolume(channel: UInt8, cc7: UInt8)
    func startNote(channel: UInt8, pitch: UInt8, velocity: UInt8)
    func stopNote(channel: UInt8, pitch: UInt8)
    /// Sets `channel`'s pitch wheel (`0…16383`, `8192` centered) — how an audition of a microtonal note sounds its
    /// offset (`PreviewRouting.pitchBend(of:in:)`). Defaults to doing nothing, which leaves such an audition on its
    /// semitone key.
    func sendPitchBend(channel: UInt8, value: UInt16)

    /// Tear down synth + transport before the engine is released.
    func teardown()

    /// A fresh, independent instance of this same backend, configured to render
    /// at `sampleRate`, for an offline audio-file export — or `nil` if this
    /// backend can't render offline, in which case the export falls back to the
    /// built-in AUMIDISynth pipeline.
    ///
    /// Why a second instance rather than the live one: `exportAudioFile` renders
    /// on a DEDICATED `AVAudioEngine` in manual-rendering mode, because
    /// `enableManualRenderingMode` is a per-engine global flag that doesn't
    /// compose with concurrent hardware-routed playback. A backend node can only
    /// be attached to one engine, and its transport carries live position /
    /// mixer state the export must not disturb, so the export needs its own.
    ///
    /// `sampleRate` is the export's output format rate, which is chosen by the
    /// host per file format and generally differs from the live engine's. A
    /// backend that fixes its render format at init (as `SwiftySynthBackend`
    /// does) MUST honor it here — a mismatch would resample the whole export.
    ///
    /// Returning `nil` is not a soft failure: exports then sound like the AUMIDISynth path, i.e. with the voice
    /// stealing this backend exists to avoid. Return `nil` only from a backend that genuinely can't render offline.
    func makeOfflineInstance(sampleRate: Double) -> (any SynthBackend)?

    // MARK: Recordings

    /// Whether this backend mixes recordings into its own render, locked to its transport
    /// (`setRecordingTracks`, `setPlaybackAlignment`). Defaults to `false`, and those then do nothing.
    var canPlayRecordings: Bool { get }

    /// `play()` with the recordings leading in: they start sounding `recordingLeadInSeconds` before where the transport
    /// stands while the score transport and the metronome wait, so what a recording places just before the start — a
    /// sung consonant ahead of its note — is heard. The seconds are warped ones, the recordings' time at 100 % as
    /// `RecordingSegment` counts it, so the wait lasts `recordingLeadInSeconds / rate` and may reach warped seconds
    /// before 0. The body then carries the recordings on from where the lead-in left them, with neither a jump nor a
    /// fade. 0 is `play()`. Defaults to `play()`, for a backend that cannot play recordings.
    func play(recordingLeadInSeconds: TimeInterval)

    /// `play(afterCountInSeconds:)` with the recordings leading in, as `play(recordingLeadInSeconds:)` has them. The
    /// count and the lead-in share the wait, each in its last part, so both end as the body comes in: a count at least
    /// as long as the lead-in keeps its length and the recordings come in under its end; a shorter one waits, its
    /// transport too, until the lead-in has run the difference. 0 is `play(afterCountInSeconds:)`. Defaults to that,
    /// for a backend that cannot play recordings.
    func play(afterCountInSeconds seconds: TimeInterval, recordingLeadInSeconds: TimeInterval)

    /// The recordings to mix, replacing the previous set. Callable while playing: a track whose `id` was already
    /// playing carries on from where it is, so a change of gain neither fades nor jumps it. Defaults to a no-op.
    func setRecordingTracks(_ tracks: [RecordingTrackRender])

    /// The alignment the transport and the recordings follow: `warp` sets how long each stretch of the transport's
    /// clock lasts (nil = the notated tempo), and `segments` say which seconds of the reference recording sound at each
    /// warped second. Callable while playing — the new speed applies from the next synthesizer block, without a stop,
    /// a seek or a reload. A recording plays only inside a segment. Defaults to a no-op.
    func setPlaybackAlignment(warp: PlaybackTimeWarp?, segments: [RecordingSegment])

    /// The alignment with segment tables of a track's own. A track whose `id` is a key of `trackSegments` plays from
    /// that table, whose source seconds are the track's own file seconds, so its `offsetSeconds` is not applied; every
    /// other track plays from `segments` at its offset, as `setPlaybackAlignment(warp:segments:)` has it. Callable
    /// while playing, as that one is. Defaults to `setPlaybackAlignment(warp:segments:)`, so a backend without tables
    /// of a track's own plays every track from `segments`.
    func setPlaybackAlignment(
        warp: PlaybackTimeWarp?, segments: [RecordingSegment], trackSegments: [String: [RecordingSegment]],
    )
}

/// One recording as a backend mixes it. Declared in SheetMusicAudioCore, where Android's engine reads it too; named
/// here as well so a host that imports only this module keeps spelling it as before.
public typealias RecordingTrackRender = SheetMusicAudioCore.RecordingTrackRender

/// A decoded recording's PCM cache file mapped into memory. Declared in SheetMusicAudioCore (see
/// `RecordingTrackRender`).
public typealias MappedRecording = SheetMusicAudioCore.MappedRecording

extension SynthBackend {
    /// Default for a backend that loads its SoundFont synchronously: it's always
    /// ready, so the engine never defers a play for it and never observes a
    /// readiness transition. A backend that loads asynchronously (e.g.
    /// `SwiftySynthBackend`) overrides both with stored properties. This keeps
    /// simple / fake backends source-compatible without boilerplate.
    public var isReady: Bool {
        true
    }

    public var onReadyChanged: (@MainActor (Bool) -> Void)? {
        get { nil }
        set { _ = newValue } // synchronous backend never fires readiness changes
    }

    /// Default for a backend with no end-of-sequence signal of its own: never
    /// reports the end, so the engine simply doesn't auto-stop it. Chosen over
    /// `true` because a wrong `true` would stop playback the moment it started,
    /// whereas a wrong `false` only leaves the host to stop it explicitly. Any
    /// backend driving a finite SMF should override this.
    public var isAtEnd: Bool {
        false
    }

    /// Default for a backend with no live pitch wheel: an audition plays on its semitone key.
    public func sendPitchBend(channel _: UInt8, value _: UInt16) {}

    /// Default for a backend that cannot mix recordings into its render.
    public var canPlayRecordings: Bool {
        false
    }

    /// Default: a plain start, the lead-in ignored (see `canPlayRecordings`).
    public func play(recordingLeadInSeconds _: TimeInterval) {
        play()
    }

    /// Default: a plain count-in start, the lead-in ignored (see `canPlayRecordings`).
    public func play(afterCountInSeconds seconds: TimeInterval, recordingLeadInSeconds _: TimeInterval) {
        play(afterCountInSeconds: seconds)
    }

    /// Default: ignored (see `canPlayRecordings`).
    public func setRecordingTracks(_: [RecordingTrackRender]) {}

    /// Default: ignored (see `canPlayRecordings`).
    public func setPlaybackAlignment(warp _: PlaybackTimeWarp?, segments _: [RecordingSegment]) {}

    /// Default: the tables of a track's own are dropped, and every track plays from `segments` at its offset.
    public func setPlaybackAlignment(
        warp: PlaybackTimeWarp?, segments: [RecordingSegment], trackSegments _: [String: [RecordingSegment]],
    ) {
        setPlaybackAlignment(warp: warp, segments: segments)
    }
}
