import SheetMusicFoundation

/// How long an engine's audio output keeps running once nothing is sounding.
///
/// An engine *parks* an idle output — the Apple engine pauses its `AVAudioEngine`, the Windows engine stops its WASAPI
/// stream — so that it stops holding the output device: a running output keeps the device, and with it the system's
/// idle sleep, awake, costs CPU on every device period, and on iOS flips Control Center to "playing" over a paused
/// score.
///
/// Parking costs a restart, and on a Bluetooth output that restart is expensive: `AVAudioEngine.start()` waits for the
/// device to resume streaming, which on AirPods blocks the calling (main) thread for 0.2–0.55 s against ~30 ms on
/// built-in speakers (measured on macOS 27, 2026-10-22) — a lag before every preview or play that follows a pause.
/// Keeping the output warm for a while after the last sound means the next one needs no restart at all.
///
/// The grace always counts from the last *sound* — a transport that played, a preview that rang. An output that has not
/// sounded since it last started (a host preparing a score and nothing more) parks at once, so loading a score never
/// holds the output device on its own.
public enum PlaybackIdleParkPolicy: Sendable, Equatable {
    /// Park as soon as nothing sounds (a release tail still rings out first). The default, and the only choice on iOS,
    /// where a warm graph flips Control Center to "playing".
    case immediate

    /// Keep the output running for `grace` after the last sound, whatever the output device.
    case deferred(grace: Duration)

    /// `deferred(grace:)` while the output is a Bluetooth device, `immediate` otherwise — the restart is only expensive
    /// over Bluetooth, so holding a wired or built-in output buys nothing. The output is read at each idle moment, so
    /// connecting or disconnecting headphones takes effect at the next one. An engine that cannot tell a Bluetooth
    /// output (the Windows one, so far) keeps the grace on every output: it errs toward the warm output.
    case deferredOnBluetoothOutput(grace: Duration)

    /// The grace this policy asks for after a sound, on an output that is (or is not) Bluetooth.
    package func grace(outputIsBluetooth: Bool) -> Duration {
        switch self {
        case .immediate:
            .zero
        case let .deferred(grace):
            grace
        case let .deferredOnBluetoothOutput(grace):
            outputIsBluetooth ? grace : .zero
        }
    }
}

/// Decides, one rendered callback at a time, when an output that renders on its own thread should park — the Windows
/// engine's, whose render thread sees every block it hands the device.
///
/// It reads what came out rather than keeping timers: a block is *quiet* when nothing holds sound (no transport
/// playing or counting in, no preview held or waiting for its note-off) and its loudest sample is below
/// `quietPeak`. A release tail, a reverb's decay, a preview's ring are all loud enough to keep the output running, so
/// nothing is frozen mid-sound by a park — a frozen tail would resume, stale, on the next sound. The output parks
/// once it has been quiet for `minimumQuietSeconds`, or for the policy's grace when it has sounded since it last
/// started. Any block that is not quiet starts the count again.
package struct OutputIdlePark: Sendable, Equatable {
    /// The loudest sample a quiet block may carry: -100 dBFS, far below anything audible and above the denormal dust a
    /// decaying filter can leave behind.
    package static let quietPeak: Float = 1.0e-5

    /// The quiet an output always waits out before parking, whatever the policy: enough that the gap between two notes
    /// of one gesture does not stop and restart the device, short enough that a loaded score with nothing playing
    /// parks within a second.
    package static let minimumQuietSeconds = 0.5

    package let policy: PlaybackIdleParkPolicy
    /// Frames rendered quiet in a row, up to the latest block.
    private(set) var quietFrames = 0
    /// Something has sounded since the output last started or parked: the grace applies.
    private(set) var hasSounded = false

    package init(policy: PlaybackIdleParkPolicy) {
        self.policy = policy
    }

    /// Whether a block that `holdsSound` (transport playing or counting in, a preview held or due a note-off) and
    /// peaked at `peak` is quiet.
    package static func isQuiet(holdsSound: Bool, peak: Float) -> Bool {
        !holdsSound && peak < quietPeak
    }

    /// Counts one rendered block of `frames` at `sampleRate`, `quiet` per `isQuiet`. Answers `true` when the output
    /// should park now; the caller parks and calls `didPark()`. `outputIsBluetooth` is `nil` where the output's
    /// transport cannot be read, which counts as Bluetooth: the policy's grace is kept rather than lost.
    package mutating func observe(frames: Int, quiet: Bool, sampleRate: Double, outputIsBluetooth: Bool?) -> Bool {
        guard quiet else {
            quietFrames = 0
            hasSounded = true
            return false
        }
        quietFrames += frames
        let grace = policy.grace(outputIsBluetooth: outputIsBluetooth ?? true)
        let waitSeconds = hasSounded ? max(Self.minimumQuietSeconds, Self.seconds(grace)) : Self.minimumQuietSeconds
        return Double(quietFrames) >= waitSeconds * sampleRate
    }

    /// The output parked, or started afresh: nothing has sounded since, and the quiet count starts over.
    package mutating func didPark() {
        quietFrames = 0
        hasSounded = false
    }

    private static func seconds(_ duration: Duration) -> Double {
        let parts = duration.components
        return Double(parts.seconds) + Double(parts.attoseconds) * 1.0e-18
    }
}
