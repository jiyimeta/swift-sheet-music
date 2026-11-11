import SheetMusicFoundation

/// Sums one track's `PitchModulation`s onto its pitch wheel, after the emit and before `MicrotonalPitchWheel`.
///
/// The emit writes the wheel only for what moves a NOTE — a portamento, a bend, a slide — and leaves it centred
/// otherwise. A vibrato, a fall or a scoop rides on top of that: on a channel a modulation covers, every wheel value
/// becomes the emit's own value plus the sum of the distinct modulations active at that tick (an identical one from a
/// second voice on the channel counts once), sampled every `stepTicks` and written only when it changes. Where no
/// modulation is active the wheel is exactly what the emit wrote, so a track without one comes out unchanged.
///
/// - **Order.** A sample due at a tick goes in ahead of that tick's note-ons and wheel events, so a scoop's starting
///   offset is on the wheel before its note-on strikes and a fall's return to the note is before the next note-on —
///   but after the tick's controller setup, so the header's reset at tick 0 cannot undo it.
/// - **The release.** A modulation that ends while a key still sounds on its channel, or as one strikes, hands the
///   wheel back at its end. One that ends on a silent channel — a fall's span ends where its note-off falls — holds
///   its last value until `releaseTicks` after the channel's last note-off, or until the next note-on if that comes
///   first: the rule `MicrotonalPitchWheel` keeps an offset by, so the falling note's release tail does not jump back
///   to the written pitch. A modulation another piece of the same wave carries on from (a line's next bar) is not held.
/// - **The end.** A modulation that runs (or holds) past the last event is cut at the end of the track, where the
///   wheel goes back to the emit's value, so a sequence that loops does not start its next pass bent.
///
/// The microtonal pass after this one reads every wheel value as an effect to carry its base on, so a quarter-tone
/// flat note with a vibrato shakes around the quarter-tone.
enum PitchModulationPass {
    static func apply(
        _ events: [TimedMidiEvent], modulations: [PitchModulation], stepTicks: Int, releaseTicks: Int,
    ) -> [TimedMidiEvent] {
        guard !modulations.isEmpty else { return events }
        // One channel has one wheel: the same fall (or vibrato) written in two voices that share it is one movement of
        // that wheel, not two summed into twice the depth.
        var seen: Set<PitchModulation> = []
        let distinct = modulations.filter { seen.insert($0).inserted }
        let held = held(distinct, sounding: ChannelSounding.spans(in: events), releaseTicks: releaseTicks)
        let byChannel = Dictionary(grouping: held, by: \.modulation.channel)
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

    /// Each modulation with the tick its channel gets the wheel back at (see "The release" above).
    private static func held(
        _ modulations: [PitchModulation], sounding: [Int: ChannelSounding], releaseTicks: Int,
    ) -> [HeldModulation] {
        let starts = Set(modulations.map { Continuation(channel: $0.channel, tick: $0.startTick, shape: $0.shape) })
        return modulations.map { modulation in
            let end = modulation.endTick
            guard !starts.contains(Continuation(channel: modulation.channel, tick: end, shape: modulation.shape)),
                  let channel = sounding[modulation.channel]
            else { return HeldModulation(modulation: modulation, releaseTick: end) }
            return HeldModulation(
                modulation: modulation, releaseTick: channel.releaseTick(after: end, releaseTicks: releaseTicks),
            )
        }
    }

    /// Every tick some channel's wheel is re-read at: each modulation's span at `stepTicks`, its end, and the tick it
    /// hands the wheel back at, where the wheel returns to the emit's value. Sorted by tick, then channel, so the
    /// output order does not depend on the order the modulations were collected in.
    private static func sampleTicks(
        _ byChannel: [Int: [HeldModulation]], stepTicks: Int,
    ) -> [(tick: Int, channel: Int)] {
        var ticks: [(tick: Int, channel: Int)] = []
        for (channel, modulations) in byChannel {
            var unique: Set<Int> = []
            for held in modulations where held.modulation.endTick > held.modulation.startTick {
                unique.formUnion(stride(from: held.modulation.startTick, to: held.modulation.endTick, by: stepTicks))
                unique.insert(held.modulation.endTick)
                unique.insert(held.releaseTick)
            }
            ticks.append(contentsOf: unique.map { ($0, channel) })
        }
        return ticks.sorted { ($0.tick, $0.channel) < ($1.tick, $1.channel) }
    }

    /// A modulation and the tick its channel's wheel comes back at — its end, or later when it ends on a silent
    /// channel. Between the two it holds the value it reached at its end.
    private struct HeldModulation {
        let modulation: PitchModulation
        let releaseTick: Int

        func cents(at tick: Int) -> Double {
            modulation.cents(at: min(tick, modulation.endTick))
        }
    }

    /// A piece of a wave starting at `tick`: the piece ending there is continued rather than released.
    private struct Continuation: Hashable {
        let channel: Int
        let tick: Int
        let shape: PitchModulation.Shape
    }

    /// One channel's modulations, read at ticks that never go backwards: those started so far are moved into `active`
    /// and the released ones dropped, so a long track with a mark on every chord does not rescan every mark per sample.
    private struct ChannelModulations {
        let byStart: [HeldModulation]
        var nextIndex = 0
        var active: [HeldModulation] = []

        init(_ modulations: [HeldModulation]) {
            byStart = modulations.sorted { $0.modulation.startTick < $1.modulation.startTick }
        }

        mutating func cents(at tick: Int) -> Double {
            while nextIndex < byStart.count, byStart[nextIndex].modulation.startTick <= tick {
                active.append(byStart[nextIndex])
                nextIndex += 1
            }
            active.removeAll { $0.releaseTick <= tick }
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

        init(modulationsByChannel: [Int: [HeldModulation]]) {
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

/// When one channel sounds: the spans in which at least one of its keys is down, built from the track's note-ons and
/// note-offs. Ports are not told apart, as `PitchModulation.channel` does not tell them apart.
private struct ChannelSounding {
    /// Sorted, disjoint, half-open.
    private(set) var spans: [Range<Int>] = []

    /// Each channel's spans in `events` (sorted by tick).
    static func spans(in events: [TimedMidiEvent]) -> [Int: ChannelSounding] {
        var down: [Int: [Int: Int]] = [:]
        var opened: [Int: Int] = [:]
        var result: [Int: ChannelSounding] = [:]
        for event in events {
            switch event.event {
            case let .noteOn(channel, pitch, velocity) where velocity > 0:
                if down[channel, default: [:]].values.reduce(0, +) == 0 { opened[channel] = event.tick }
                down[channel, default: [:]][pitch, default: 0] += 1
            case let .noteOn(channel, pitch, _), let .noteOff(channel, pitch, _):
                guard let count = down[channel]?[pitch], count > 0 else { continue }
                down[channel]?[pitch] = count - 1
                if down[channel, default: [:]].values.reduce(0, +) == 0, let start = opened[channel] {
                    result[channel, default: ChannelSounding()].close(start ..< max(start, event.tick))
                }
            default:
                continue
            }
        }
        return result
    }

    private mutating func close(_ span: Range<Int>) {
        if let last = spans.last, last.upperBound >= span.lowerBound {
            spans[spans.count - 1] = last.lowerBound ..< max(last.upperBound, span.upperBound)
        } else {
            spans.append(span)
        }
    }

    /// When a modulation ending at `tick` hands the wheel back: at `tick` while a key still sounds there or one strikes
    /// there; otherwise `releaseTicks` after the last note-off, or at the next note-on if that comes first — never
    /// before `tick`. A channel with nothing struck before `tick` gets it back at `tick`.
    func releaseTick(after tick: Int, releaseTicks: Int) -> Int {
        // The first span starting after `tick`; the one before it, if any, is the last to start at or before it.
        var low = 0
        var high = spans.count
        while low < high {
            let middle = (low + high) / 2
            if spans[middle].lowerBound <= tick { low = middle + 1 } else { high = middle }
        }
        guard low > 0 else { return tick }
        let previous = spans[low - 1]
        if previous.upperBound > tick || previous.lowerBound == tick { return tick }
        let released = previous.upperBound + releaseTicks
        let next = low < spans.count ? spans[low].lowerBound : released
        return max(tick, min(released, next))
    }
}
