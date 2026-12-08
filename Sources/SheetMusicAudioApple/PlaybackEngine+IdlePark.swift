@preconcurrency import AVFoundation
import Foundation
import SheetMusicAudioCore
#if os(macOS)
    import CoreAudio
#endif

extension PlaybackEngine {
    /// How long the audio graph keeps running once nothing is sounding — `PlaybackIdleParkPolicy`, which the Windows
    /// engine takes too. The engine *parks* an idle graph with `AVAudioEngine.pause()`; on a Bluetooth output the
    /// `AVAudioEngine.start()` that follows blocks the calling (main) thread, and the frame that draws whatever the
    /// user just entered waits behind it. Pausing a transport that was not playing (a host parking the graph right
    /// after `prepare(score:)`) is not a sound and parks at once.
    public typealias IdleParkPolicy = PlaybackIdleParkPolicy

    /// Resume the graph for a preview about to sound. A graph that was parked — or about to be — now owes its park
    /// back once the preview ends, unless a playing transport owns it.
    func wakeGraphForPreview() {
        let wasParked = !engine.isRunning || pendingIdlePark != nil
        cancelPendingIdlePark()
        if !engine.isRunning {
            try? engine.start()
        }
        if wasParked, state != .playing {
            graphOwesIdlePark = true
        }
    }

    /// Resume the graph for transport playback. `throws` what `AVAudioEngine.start()` throws, as the call it replaces
    /// did.
    func wakeGraphForPlayback() throws {
        cancelPendingIdlePark()
        if !engine.isRunning {
            try engine.start()
        }
    }

    /// Something stopped sounding: park the graph after the policy's grace, or after `minimumDelay` when that is
    /// longer — the software synth's release tail must render out before a pause freezes it. A grace of zero parks
    /// synchronously, which is what keeps `.immediate` exactly the behavior from before the policy existed.
    func requestIdlePark(minimumDelay: Duration = .zero) {
        guard graphOwesIdlePark, state != .playing else { return }
        cancelPendingIdlePark()
        let delay = max(minimumDelay, idleParkGrace)
        guard delay > .zero else {
            parkIdleGraph()
            return
        }
        pendingIdlePark = Task { @MainActor [weak self] in
            try? await Task.sleep(for: delay)
            guard let self, !Task.isCancelled else { return }
            firePendingIdlePark()
        }
    }

    /// A transport stopped. One that was playing has just sounded, so the graph stays warm for the grace. One that
    /// was not — a host parking the graph after `prepare(score:)`, a score swap re-seating a paused transport — parks
    /// at once, unless a park from an earlier sound is already pending, which keeps its own deadline.
    func requestIdleParkAfterTransportStop(wasPlaying: Bool) {
        graphOwesIdlePark = true
        if wasPlaying {
            requestIdlePark()
        } else if pendingIdlePark == nil {
            parkIdleGraph()
        }
    }

    /// Forget any owed or pending park — `prepare(score:)` leaves the graph running on purpose, `teardown()` has just
    /// stopped it outright, and a graph rebuild decides its park afresh.
    func resetIdlePark() {
        cancelPendingIdlePark()
        graphOwesIdlePark = false
    }

    /// `true` while a park is scheduled but has not run. Not host-facing; lets a test tell a warm graph waiting out
    /// its grace from one nobody will park.
    var isIdleParkPending: Bool {
        pendingIdlePark != nil
    }

    /// Run the pending park now instead of at the end of its grace, exactly as the timer would. Test-only: the grace
    /// is wall-clock, and a test should not sleep through it.
    func firePendingIdleParkForTesting() {
        guard pendingIdlePark != nil else { return }
        cancelPendingIdlePark()
        firePendingIdlePark()
    }

    private func firePendingIdlePark() {
        pendingIdlePark = nil
        // A preview that began during the grace cancelled this park; one still sounding at the deadline owns the
        // park through its own drain.
        guard !isPreviewSounding else { return }
        parkIdleGraph()
    }

    private func parkIdleGraph() {
        guard graphOwesIdlePark, state != .playing else { return }
        graphOwesIdlePark = false
        if engine.isRunning {
            engine.pause()
        }
    }

    private func cancelPendingIdlePark() {
        pendingIdlePark?.cancel()
        pendingIdlePark = nil
    }

    private var idleParkGrace: Duration {
        // Read the output only when the policy depends on it: a CoreAudio property read per idle moment otherwise.
        guard case .deferredOnBluetoothOutput = idleParkPolicy else {
            return idleParkPolicy.grace(outputIsBluetooth: false)
        }
        return idleParkPolicy.grace(outputIsBluetooth: isOutputBluetooth)
    }

    /// Whether the graph's output is a Bluetooth device right now. `internal` so a test can check it reads the device
    /// the graph actually plays through.
    var isOutputBluetooth: Bool {
        #if os(macOS)
            guard let unit = engine.outputNode.audioUnit else { return false }
            var device = AudioDeviceID(kAudioObjectUnknown)
            var size = UInt32(MemoryLayout<AudioDeviceID>.size)
            guard AudioUnitGetProperty(
                unit, kAudioOutputUnitProperty_CurrentDevice, kAudioUnitScope_Global, 0, &device, &size,
            ) == noErr else { return false }
            var address = AudioObjectPropertyAddress(
                mSelector: kAudioDevicePropertyTransportType,
                mScope: kAudioObjectPropertyScopeGlobal,
                mElement: kAudioObjectPropertyElementMain,
            )
            var transport: UInt32 = 0
            size = UInt32(MemoryLayout<UInt32>.size)
            guard AudioObjectGetPropertyData(device, &address, 0, nil, &size, &transport) == noErr else { return false }
            return transport == kAudioDeviceTransportTypeBluetooth || transport == kAudioDeviceTransportTypeBluetoothLE
        #elseif os(iOS) || os(tvOS) || os(watchOS)
            let bluetooth: Set<AVAudioSession.Port> = [.bluetoothA2DP, .bluetoothLE, .bluetoothHFP]
            return AVAudioSession.sharedInstance().currentRoute.outputs.contains { bluetooth.contains($0.portType) }
        #else
            return false
        #endif
    }
}
