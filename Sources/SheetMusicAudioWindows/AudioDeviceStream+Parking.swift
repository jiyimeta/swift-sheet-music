import CWASAPI
import Foundation

// `AudioDeviceStream`'s parking. `render` says whether each block was quiet (`OutputIdlePark.isQuiet`); once
// `OutputIdlePark` calls for it, the output thread stops the stream (`IAudioClient::Stop`, then `Reset`) and sleeps
// until `resume()` or `stop()` — no device period, no wake, no CPU, and no running stream to keep the device or the
// system's idle sleep awake. Nothing upstream notices: the synths do not advance while nothing renders. `resume()`
// starts the same stream again — or, if the default device changed meanwhile, opens the new default at the stream's
// rate — primed with the block that carries whatever sound the caller just scheduled.

extension AudioDeviceStream {
    /// Wakes a parked stream, or calls off a park the thread is about to make. Call it after scheduling the sound —
    /// once the state the next render reads says something holds sound — so the block that primes the restarted stream
    /// carries it. Cheap when the stream is running; safe from any thread, the output thread included.
    func resume() {
        let wasParked = control.withLock { control -> Bool in
            control.wakeRequested = true
            defer { control.parked = false }
            return control.parked
        }
        if wasParked {
            wake.signal()
        }
    }

    /// Stops `stream` and sleeps until `resume()` or `stop()`. Answers the stream to go on with: the same one started
    /// again, one on the new default when the default changed meanwhile, or none when neither starts (the thread then
    /// waits for a device as after a loss). A `resume()` that came after the last render calls the park off: the stream
    /// just goes on.
    func park(_ stream: OpenStream, _ supervision: inout Supervision) -> OpenStream? {
        let parks = control.withLock { control -> Bool in
            guard !control.wakeRequested, !control.exitRequested else { return false }
            control.parked = true
            return true
        }
        guard parks else { return stream }
        _ = cwasapi_stop(stream.stream)
        // Drops what was queued — the quiet blocks — so the restart begins on the block that carries the next sound.
        _ = cwasapi_reset(stream.stream)
        idlePark.didPark()
        stats.withLock { stats in
            stats.isParked = true
            stats.parks += 1
        }
        // A loop, not one wait: a signal left over from a resume that found the thread not yet asleep must not end a
        // later park.
        while control.withLock({ $0.parked }) {
            wake.wait()
        }
        stats.withLock { $0.isParked = false }
        if exitRequested { return stream }

        var current = stream
        if let watcher = supervision.watcher, cwasapi_watch_take_change(watcher) == 1,
           cwasapi_is_current_default(stream.stream) == 0
        {
            // The default changed while parked. Nothing was playing, so there is no loss to report and no settle to
            // wait out: open the default as it is now, at the stream's rate.
            close(stream)
            guard let opened = open(rate: supervision.rate) else { return nil }
            current = opened
        }
        guard begin(current) else {
            close(current)
            return nil
        }
        return current
    }
}
