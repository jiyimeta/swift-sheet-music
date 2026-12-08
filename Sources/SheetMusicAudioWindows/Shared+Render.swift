import Foundation
import SheetMusicAudioCore

// The render thread's half of `Shared`: one device callback cut into 64-frame chunks, the transport decisions taken
// between them (`PlaybackTransportStepper`), the preview deadlines, and the output stage. Everything here runs under
// `PlaybackCore.shared`'s lock, on the output thread.

extension Shared {
    mutating func render(
        into buffer: UnsafeMutablePointer<Float>, frames: Int, scratch: UnsafeMutablePointer<Float>,
    ) -> RenderOutcome {
        var outcome = RenderOutcome()
        guard let session else {
            buffer.update(repeating: 0, count: frames * 2)
            outcome.quiet = true
            return outcome
        }
        let chunk = PlaybackCore.chunkFrames
        var offset = 0
        while offset + chunk <= frames {
            renderChunk(session: session, into: buffer + offset * 2, scratch: scratch, outcome: &outcome)
            offset += chunk
        }
        if offset < frames {
            (buffer + offset * 2).update(repeating: 0, count: (frames - offset) * 2)
        }
        applyOutputStage(to: buffer, frames: frames, outcome: &outcome)
        outcome.quiet = OutputIdlePark.isQuiet(holdsSound: holdsSound, peak: Self.peak(of: buffer, frames: frames))
        return outcome
    }

    /// One `chunkFrames` block: both synths through `HostedSynth.renderMix` (the recordings mixed onto the score, the
    /// score's speed following the alignment and the metronome's following the score's), the metronome summed in,
    /// then everything decided between blocks.
    private mutating func renderChunk(
        session: Session, into out: UnsafeMutablePointer<Float>, scratch: UnsafeMutablePointer<Float>,
        outcome: inout RenderOutcome,
    ) {
        let chunk = PlaybackCore.chunkFrames
        // The metronome is rendered even while silent, so the click transport keeps in step with the score's (the
        // Apple backend keeps its muted metronome transport running for the same reason: an unmute lands on the beat).
        session.score.writeMix(metronome: session.metronome, frames: chunk, into: out, metronomeInto: scratch)
        let clickLevel = metronomeLevel
        if clickLevel > 0 {
            for index in 0 ..< chunk * 2 {
                out[index] += scratch[index] * clickLevel
            }
        }
        renderedFrames += Int64(chunk)

        if state == .playing {
            // The block just rendered carried out any seek the running score player had been asked for.
            if scoreRunning {
                pendingScoreTick = nil
                if awaitingWrapLanding {
                    awaitingWrapLanding = false
                    lastWrapLandingTick = session.scorePlayer.tick
                }
                // The probe's trace, when one is recording (the tick is not read otherwise).
                clockTrace?.record(renderedFrames: renderedFrames, tick: session.scorePlayer.tick)
            }
            if let deferred = deferredSeek {
                deferredSeek = nil
                performDeferredSeek(deferred, session: session)
            } else {
                step(session: session, outcome: &outcome)
            }
            if reassertPending, scoreRunning, pendingScoreTick == nil {
                reassertPending = false
                reassertChannelState()
            }
        }

        if let deadline = previewDeadline, renderedFrames >= deadline.frame {
            previewDeadline = nil
            for voice in previewPolicy.endVoices(generation: deadline.generation) {
                // Note-offs, as Android ends its previews: the synth needs none of the CC 120 workarounds the
                // AUMIDISynth path has, and the release rings out, since the stream parks only once it is quiet.
                // Allocates nothing beyond the policy's own array (a handful of voices, one tap's).
                sendPreviewNoteOff(channel: Int32(voice.channel), pitch: Int32(voice.pitch))
            }
        }
    }

    /// Something is still meant to sound, whatever the block carried: the transport playing (a count-in included), a
    /// tap preview waiting for its note-off, a held preview. The output does not park while it is true.
    var holdsSound: Bool {
        state == .playing || countIn != nil || previewDeadline != nil || sustainedPreview != nil
    }

    /// The loudest sample of `frames` interleaved stereo frames, as they leave for the device.
    private static func peak(of buffer: UnsafeMutablePointer<Float>, frames: Int) -> Float {
        var peak: Float = 0
        for index in 0 ..< frames * 2 {
            peak = max(peak, abs(buffer[index]))
        }
        return peak
    }

    /// The metronome's level in the mix: its strip's volume, or nothing while its strip is muted — except during a
    /// count-in, which sounds whatever the metronome toggle says (the Apple engine's always-on pre-roll track).
    var metronomeLevel: Float {
        countIn != nil || !metronomeMuted ? metronomeVolume : 0
    }

    /// Asks `PlaybackTransportStepper` what the positions call for and does it.
    private mutating func step(session: Session, outcome: inout RenderOutcome) {
        var scoreTick = pendingScoreTick ?? session.scorePlayer.tick
        // A player that has sent its sequence's last event stops advancing: to the stepper that is the end (a loop
        // reaching that far still wraps first).
        if scoreRunning, pendingScoreTick == nil, session.scorePlayer.isDone {
            scoreTick = max(scoreTick, totalTicks)
        }
        let metronome = session.metronomePlayer
        var metronomeTick = metronome.tick
        // A sequence that has run out stops advancing: during a count-in it counts as having got to the score's start.
        // (The count-in's sequence carries the whole body behind its first pass, past the pre-roll, so this is a
        // guard, not the path.)
        if let countIn, metronome.isDone {
            metronomeTick = max(metronomeTick, countIn.preRollTicks)
        }
        let actions = PlaybackTransportStepper.step(PlaybackTransportStepper.Snapshot(
            isPlaying: true, scoreTick: scoreTick, metronomeTick: metronomeTick,
            metronomeOffsetTicks: metronomeOffsetTicks,
            metronomeWrapOffsetTicks: session.metronomeWholeBodyOffsetTicks, loop: transportLoop, countIn: countIn,
            totalTicks: totalTicks,
        ))
        let positions = (score: scoreTick, metronome: metronomeTick)
        for action in actions {
            perform(action, session: session, at: positions, outcome: &outcome)
        }
    }

    private mutating func perform(
        _ action: PlaybackTransportStepper.Action, session: Session, at positions: (score: Int, metronome: Int),
        outcome: inout RenderOutcome,
    ) {
        let scoreTickAtStep = positions.score
        let metronomeTick = positions.metronome
        switch action {
        case .allNotesOff:
            session.score.allNotesOff()
            session.metronome.allNotesOff()
        case let .seekScore(tick):
            session.scorePlayer.seek(to: tick)
            // A player that ran off the end of its sequence ignores a seek until played again.
            if !session.scorePlayer.isPlaying {
                session.scorePlayer.play()
            }
            pendingScoreTick = tick
            reassertPending = true
        case let .seekMetronome(tick, offsetTicks):
            // Out of a count-in's first pass, the jump lands on the whole body behind it, which has every beat (the
            // first pass keeps only those from its start on) — the Apple backend's loop wrap, on one sequence.
            metronomeOffsetTicks = offsetTicks
            session.metronomePlayer.seek(to: tick)
            if !session.metronomePlayer.isPlaying {
                session.metronomePlayer.play()
            }
        case let .startScore(tick):
            session.scorePlayer.seek(to: tick)
            session.scorePlayer.play()
            scoreRunning = true
            pendingScoreTick = tick
            reassertPending = true
            if let countIn {
                lastHandoverLateTicks = metronomeTick - countIn.preRollTicks
            }
            countIn = nil
        case .wrapped:
            loopWraps += 1
            lastWrapDetectedTick = scoreTickAtStep
            awaitingWrapLanding = true
        case .stopAtEnd:
            // The Apple engine's end-of-score `stop()`, rewinding to the top. The stepper already sent notes-off.
            stopPlayers(silence: .release)
            rewind(to: 0)
            state = .stopped
            hasCursor = false
            outcome.reachedEnd = true
            outcome.onEvent = onEvent
        }
    }

    private mutating func performDeferredSeek(_ seek: DeferredSeek, session: Session) {
        session.score.allNotesOff()
        session.metronome.allNotesOff()
        session.scorePlayer.seek(to: seek.scoreTick)
        if !session.scorePlayer.isPlaying {
            session.scorePlayer.play()
        }
        session.metronomePlayer.seek(to: seek.metronomeTick)
        if !session.metronomePlayer.isPlaying {
            session.metronomePlayer.play()
        }
        pendingScoreTick = seek.scoreTick
        reassertPending = true
    }

    /// Master gain, then the level reading (post-gain, pre-shaping — what the output stage is being asked to deal
    /// with, Android's rule), then the soft clip when chosen.
    private mutating func applyOutputStage(
        to buffer: UnsafeMutablePointer<Float>, frames: Int, outcome: inout RenderOutcome,
    ) {
        let gain = outputGain
        let clips = outputStage == .softClip
        let handler = levelHandler
        guard gain != 1 || clips || handler != nil else { return }
        let count = frames * 2
        var peak: Float = 0
        var sumSquares: Double = 0
        var outputPeak: Float = 0
        for index in 0 ..< count {
            var sample = buffer[index] * gain
            if handler != nil {
                peak = max(peak, abs(sample))
                sumSquares += Double(sample) * Double(sample)
            }
            if clips {
                sample = SoftClip.apply(sample)
            }
            outputPeak = max(outputPeak, abs(sample))
            buffer[index] = sample
        }
        lastOutputPeak = outputPeak
        if let handler, count > 0 {
            // Both channels pooled by mean square before the root, as the Apple engine's tap does.
            outcome.level = MixLevel(peak: peak, rms: Float((sumSquares / Double(count)).squareRoot()))
            outcome.levelHandler = handler
        }
    }
}
