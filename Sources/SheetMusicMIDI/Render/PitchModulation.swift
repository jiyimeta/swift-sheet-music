import SheetMusicCore
import SheetMusicFoundation

/// A pitch-wheel movement a mark asks of one channel over a tick span — a vibrato line, a one-note vibrato mark, a fall
/// or a scoop. The emit does not write it: it is collected while the voice is walked and summed onto the wheel
/// afterwards by `PitchModulationPass`, on top of whatever the emit itself put there (a portamento, a bend), the way
/// MuseScore's `PitchWheelRenderer` sums every wheel function a channel carries.
struct PitchModulation: Hashable {
    var channel: Int
    /// First tick the movement applies at.
    var startTick: Int
    /// Half-open: at `endTick` the movement is over. The wheel goes back to what the emit put there at once while the
    /// channel still sounds, or after its release when it does not (`PitchModulationPass`).
    var endTick: Int
    var shape: Shape

    enum Shape: Hashable {
        /// A periodic wave whose phase is counted from `anchorTick`, so the pieces of one line laid end to end (one
        /// per bar, one per tied chord) read as one unbroken wave.
        case vibrato(VibratoWave, anchorTick: Int)
        /// A curve stretched over the whole span.
        case envelope(PitchEnvelope)
    }

    func isActive(at tick: Int) -> Bool {
        tick >= startTick && tick < endTick
    }

    /// How far the movement takes the pitch at `tick`, in cents.
    func cents(at tick: Int) -> Double {
        switch shape {
        case let .vibrato(wave, anchorTick):
            wave.cents(atTicksFromStart: tick - anchorTick)
        case let .envelope(envelope):
            envelope.cents(atFraction: Double(tick - startTick) / Double(max(1, endTick - startTick)))
        }
    }
}

/// A triangle wave between two pitch offsets — the shape MuseScore's compat renderer gives a vibrato line
/// (`collectVibrato`, `compat/midi/compatmidirenderinternal.cpp:286`, `asin(sin(2πx))`).
struct VibratoWave: Hashable {
    var lowCents: Double
    var highCents: Double
    /// One full cycle, in ticks. Counted in ticks rather than seconds, as MuseScore counts it: the wave keeps its
    /// place against the beat, and a faster tempo shakes faster.
    var periodTicks: Int

    /// The offset `ticks` after the wave starts.
    ///
    /// **The wave starts on the written pitch and moves up first.** A guitar vibrato (`0…+20`) starts at its bottom, a
    /// whammy vibrato (`−24…+24`) half-way up its rising side — so no attack is struck off pitch, and a span of whole
    /// cycles ends where it began.
    func cents(atTicksFromStart ticks: Int) -> Double {
        let span = highCents - lowCents
        guard periodTicks > 0, span > 0 else { return 0 }
        let startPhase = min(1, max(0, -lowCents / span)) / 2
        var phase = Double(ticks) / Double(periodTicks) + startPhase
        phase -= phase.rounded(.down)
        let rise = phase < 0.5 ? 2 * phase : 2 - 2 * phase
        return lowCents + span * rise
    }
}

extension VibratoWave {
    /// The wave a vibrato LINE plays: MuseScore's `getVibratoParams` (`compatmidirenderinternal.cpp:1409-1446`), with
    /// its periods scaled from MuseScore's 480-tick quarter to `division`.
    ///
    /// MuseScore's pitch unit there is 2 cents — its scale is `2 · limit / amplitude / 100` at the 12-semitone wheel
    /// this renderer's header also sets, the same ×2 `collectBend` folds in — so its `0…10` is `0…+20` cents.
    ///
    /// **One deliberate difference: the wave spans `low…high`, as MuseScore's table declares it.** MuseScore's own
    /// formula, `amplitude · asin(sin 2πx) · 2/π + low` with `amplitude = high − low`, swings `±amplitude` around
    /// `low`: a guitar vibrato the table calls "up only" goes as far below the note as above it, and the wide sawtooth
    /// dives 150 cents under the note to rise 50 over it. The table's intent is the one played here.
    ///
    /// A value the mark sets (`playback`) replaces the type's width or speed; unset values give the table's numbers.
    /// The wave is built here whether or not the mark plays — the caller owns `playback.plays`.
    static func line(_ type: VibratoType, playback: VibratoPlayback = .unset, division: Int) -> VibratoWave {
        wave(defaults: type.playbackDefaults, playback: playback, division: division)
    }

    /// The wave a one-note vibrato MARK plays over its chord, `nil` for every other articulation and for a mark set
    /// not to play. MuseScore plays none of these four; the sawtooth pair plays as the lines of the same name, and the
    /// two large ones take the wide sawtooth's depth at the speed their names give.
    static func articulation(
        _ kind: ChordArticulation.Kind, playback: VibratoPlayback = .unset, division: Int,
    ) -> VibratoWave? {
        guard let defaults = kind.vibratoDefaults, playback.plays else { return nil }
        return wave(defaults: defaults, playback: playback, division: division)
    }

    private static func wave(defaults: VibratoDefaults, playback: VibratoPlayback, division: Int) -> VibratoWave {
        let (width, speed) = playback.resolved(against: defaults)
        return VibratoWave(
            lowCents: defaults.isUpOnly ? 0 : -width,
            highCents: width,
            periodTicks: Int((Double(division) / speed).rounded()),
        )
    }
}

/// A pitch curve over a note: the offset at a few breakpoints of its span (0 … 1), joined by straight lines. Two
/// breakpoints may share a fraction (a curve that starts at once); the later one wins there.
struct PitchEnvelope: Hashable {
    struct Breakpoint: Hashable {
        var fraction: Double
        var cents: Double
    }

    var breakpoints: [Breakpoint]

    func cents(atFraction fraction: Double) -> Double {
        guard let first = breakpoints.first, let last = breakpoints.last else { return 0 }
        let position = min(1, max(0, fraction))
        guard position > first.fraction else { return first.cents }
        for (lower, upper) in zip(breakpoints, breakpoints.dropFirst()) where position <= upper.fraction {
            let width = upper.fraction - lower.fraction
            guard width > 0 else { return upper.cents }
            return lower.cents + (upper.cents - lower.cents) * (position - lower.fraction) / width
        }
        return last.cents
    }
}

extension PitchEnvelope {
    /// What a chord line plays: the `Fall` / `Doit` / `Plop` / `Scoop` pitch patterns of MuseScore 4's wind and string
    /// profiles (`framework/mpe/resources/general_{winds,strings}_articulations_profile.json`, identical in both), at
    /// 50 pitch levels to the semitone (`mpe::PITCH_LEVEL_STEP`). MuseScore picks the pattern by `ChordLineType` alone
    /// (`ChordLineMetaParser`), so a straight or wavy line — a slide — plays as its curved kind.
    ///
    /// Two differences from MuseScore, both so a note keeps its place: every instrument plays the curve (MuseScore's
    /// keyboard, voice and percussion profiles carry no pattern, so a piano's fall is silent there), and a plop or a
    /// scoop slides in from the beat rather than from 30 % of the note earlier (MuseScore's `timestampOffset: -3000`).
    ///
    /// A value the line sets (`playback`) replaces the kind's depth (semitones) or length (share of the note): an exit
    /// line holds the note and drops over its last `length`, an entry line starts `depth` away and settles in its
    /// first `length`, through the half and quarter of that offset MuseScore's pattern passes at a third and two
    /// thirds of the way.
    static func chordLine(_ kind: ChordLine.Kind, playback: ChordLinePlayback = .unset) -> PitchEnvelope {
        let (depth, length) = playback.resolved(against: kind.playbackDefaults)
        let offset = depth * 100
        switch kind {
        case .fall:
            return exit(offset: -offset, length: length)
        case .doit:
            return exit(offset: offset, length: length)
        case .plop:
            return entry(offset: offset, length: length)
        case .scoop:
            return entry(offset: -offset, length: length)
        }
    }

    private static func exit(offset: Double, length: Double) -> PitchEnvelope {
        PitchEnvelope(breakpoints: [
            Breakpoint(fraction: 0, cents: 0),
            Breakpoint(fraction: 1 - length, cents: 0),
            Breakpoint(fraction: 1, cents: offset),
        ])
    }

    private static func entry(offset: Double, length: Double) -> PitchEnvelope {
        PitchEnvelope(breakpoints: [
            Breakpoint(fraction: 0, cents: offset),
            Breakpoint(fraction: length / 3, cents: offset / 2),
            Breakpoint(fraction: length * 2 / 3, cents: offset / 4),
            Breakpoint(fraction: length, cents: 0),
            Breakpoint(fraction: 1, cents: 0),
        ])
    }
}
