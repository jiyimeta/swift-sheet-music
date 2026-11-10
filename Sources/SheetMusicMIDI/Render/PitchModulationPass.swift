import SheetMusicFoundation

/// Sums one track's `PitchModulation`s onto its pitch wheel, after the emit and before `MicrotonalPitchWheel`.
///
/// The emit writes the wheel only for what moves a NOTE — a portamento, a bend, a slide — and leaves it centred
/// otherwise. A vibrato, a fall or a scoop rides on top of that: on a channel a modulation covers, every wheel value
/// becomes the emit's own value plus the sum of the modulations active at that tick, sampled every `stepTicks` and
/// written only when it changes. Where no modulation is active the wheel is exactly what the emit wrote, so a track
/// without one comes out unchanged.
///
/// - **Order.** A sample due at a tick goes in ahead of that tick's note-ons and wheel events, so a scoop's starting
///   offset is on the wheel before its note-on strikes and a fall's return to the note is before the next note-on —
///   but after the tick's controller setup, so the header's reset at tick 0 cannot undo it.
/// - **The end.** A modulation that runs past the last event is cut at the end of the track, where the wheel goes back
///   to the emit's value, so a sequence that loops does not start its next pass bent.
///
/// The microtonal pass after this one reads every wheel value as an effect to carry its base on, so a quarter-tone
/// flat note with a vibrato shakes around the quarter-tone.
enum PitchModulationPass {
    static func apply(_ events: [TimedMidiEvent], modulations: [PitchModulation], stepTicks: Int) -> [TimedMidiEvent] {
        guard !modulations.isEmpty else { return events }
        let byChannel = Dictionary(grouping: modulations, by: \.channel)
        let samples = sampleTicks(byChannel, stepTicks: max(1, stepTicks))
        var pass = Pass(modulationsByChannel: byChannel)
        var nextSample = 0
        for event in events {
            // A sample due at this very tick waits for the note-on (or the wheel event, or the end) it has to precede,
            // so the track header's controller setup at tick 0 goes out first and cannot reset it.
            let takesThisTick = Self.isPrecededBySamples(event.event)
            while nextSample < samples.count,
                  samples[nextSample].tick < event.tick || (takesThisTick && samples[nextSample].tick == event.tick)
            {
                pass.sample(samples[nextSample])
                nextSample += 1
            }
            if event.event == .endOfTrack {
                pass.restoreEveryChannel(at: event.tick)
                nextSample = samples.count
            }
            pass.process(event)
        }
        while nextSample < samples.count {
            pass.sample(samples[nextSample])
            nextSample += 1
        }
        return pass.output
    }

    private static func isPrecededBySamples(_ event: MidiEvent) -> Bool {
        switch event {
        case let .noteOn(_, _, velocity): velocity > 0
        case .pitchBend, .endOfTrack: true
        default: false
        }
    }

    /// Every tick some channel's wheel is re-read at: each modulation's span at `stepTicks`, and its end, where the
    /// wheel returns to the emit's value. Sorted by tick, then channel, so the output order does not depend on the
    /// order the modulations were collected in.
    private static func sampleTicks(
        _ byChannel: [Int: [PitchModulation]], stepTicks: Int,
    ) -> [(tick: Int, channel: Int)] {
        var ticks: [(tick: Int, channel: Int)] = []
        for (channel, modulations) in byChannel {
            var unique: Set<Int> = []
            for modulation in modulations where modulation.endTick > modulation.startTick {
                unique.formUnion(stride(from: modulation.startTick, to: modulation.endTick, by: stepTicks))
                unique.insert(modulation.endTick)
            }
            ticks.append(contentsOf: unique.map { ($0, channel) })
        }
        return ticks.sorted { ($0.tick, $0.channel) < ($1.tick, $1.channel) }
    }

    /// One channel's modulations, read at ticks that never go backwards: those started so far are moved into `active`
    /// and the ended ones dropped, so a long track with a mark on every chord does not rescan every mark per sample.
    private struct ChannelModulations {
        let byStart: [PitchModulation]
        var nextIndex = 0
        var active: [PitchModulation] = []

        init(_ modulations: [PitchModulation]) {
            byStart = modulations.sorted { $0.startTick < $1.startTick }
        }

        mutating func cents(at tick: Int) -> Double {
            while nextIndex < byStart.count, byStart[nextIndex].startTick <= tick {
                active.append(byStart[nextIndex])
                nextIndex += 1
            }
            active.removeAll { $0.endTick <= tick }
            return active.reduce(0) { $0 + $1.cents(at: tick) }
        }
    }

    private struct Pass {
        var modulationsByChannel: [Int: ChannelModulations]
        /// The emit's own wheel value on each channel, as an offset from centre.
        var effect: [Int: Int] = [:]
        /// The value last written on each channel.
        var written: [Int: Int] = [:]
        var output: [TimedMidiEvent] = []

        init(modulationsByChannel: [Int: [PitchModulation]]) {
            self.modulationsByChannel = modulationsByChannel.mapValues(ChannelModulations.init)
        }

        mutating func sample(_ sample: (tick: Int, channel: Int)) {
            let value = wheel(on: sample.channel, at: sample.tick)
            guard written[sample.channel] != value else { return }
            write(value, on: sample.channel, at: sample.tick)
        }

        mutating func process(_ event: TimedMidiEvent) {
            guard case let .pitchBend(channel, value) = event.event, modulationsByChannel[channel] != nil else {
                output.append(event)
                return
            }
            effect[channel] = value - MidiEvent.pitchBendCenter
            write(wheel(on: channel, at: event.tick), on: channel, at: event.tick)
        }

        /// Every channel back to the emit's value at `tick`, for a modulation the track ends inside.
        mutating func restoreEveryChannel(at tick: Int) {
            for channel in modulationsByChannel.keys.sorted() {
                let value = MidiEvent.pitchBendCenter + (effect[channel] ?? 0)
                if let last = written[channel], last != value {
                    write(value, on: channel, at: tick)
                }
            }
        }

        private mutating func wheel(on channel: Int, at tick: Int) -> Int {
            let cents = modulationsByChannel[channel]?.cents(at: tick) ?? 0
            let modulation = MidiEvent.pitchBendValue(cents: cents) - MidiEvent.pitchBendCenter
            let value = MidiEvent.pitchBendCenter + (effect[channel] ?? 0) + modulation
            return min(MidiEvent.pitchBendRange.upperBound, max(MidiEvent.pitchBendRange.lowerBound, value))
        }

        private mutating func write(_ value: Int, on channel: Int, at tick: Int) {
            written[channel] = value
            output.append(TimedMidiEvent(tick: tick, event: .pitchBend(channel: channel, value: value)))
        }
    }
}
