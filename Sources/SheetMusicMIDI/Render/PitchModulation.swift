import SheetMusicCore
import SheetMusicFoundation

/// A pitch-wheel movement a mark asks of one channel over a tick span — a vibrato line, a one-note vibrato mark, a fall
/// or a scoop. The emit does not write it: it is collected while the voice is walked and summed onto the wheel
/// afterwards by `PitchModulationPass`, on top of whatever the emit itself put there (a portamento, a bend), the way
/// MuseScore's `PitchWheelRenderer` sums every wheel function a channel carries.
struct PitchModulation: Equatable {
    var channel: Int
    /// First tick the movement applies at.
    var startTick: Int
    /// Half-open: at `endTick` the movement is over and the wheel is back to what the emit put there.
    var endTick: Int
    var shape: Shape

    enum Shape: Equatable {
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
struct VibratoWave: Equatable {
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
    static func line(_ type: VibratoType, division: Int) -> VibratoWave {
        switch type {
        case .guitarVibrato:
            VibratoWave(lowCents: 0, highCents: 20, periodTicks: division / 3)
        case .guitarVibratoWide:
            VibratoWave(lowCents: 0, highCents: 40, periodTicks: division * 2 / 5)
        case .sawtooth:
            VibratoWave(lowCents: -24, highCents: 24, periodTicks: division / 2)
        case .sawtoothWide:
            VibratoWave(lowCents: -50, highCents: 50, periodTicks: division / 2)
        }
    }

    /// The wave a one-note vibrato MARK plays over its chord, `nil` for every other articulation. MuseScore plays none
    /// of these four; the sawtooth pair plays as the lines of the same name, and the two large ones take the wide
    /// sawtooth's depth at the speed their names give.
    static func articulation(_ kind: ChordArticulation.Kind, division: Int) -> VibratoWave? {
        switch kind {
        case .vibratoSawtooth:
            line(.sawtooth, division: division)
        case .vibratoSawtoothWide:
            line(.sawtoothWide, division: division)
        case .vibratoLargeFaster:
            VibratoWave(lowCents: -50, highCents: 50, periodTicks: division / 4)
        case .vibratoLargeSlowest:
            VibratoWave(lowCents: -50, highCents: 50, periodTicks: division)
        case .staccato, .staccatissimo, .tenuto, .accent, .marcato, .accentStaccato, .marcatoStaccato,
             .tenutoStaccato, .staccatissimoStroke, .staccatissimoWedge, .stress, .unstress, .softAccent,
             .softAccentStaccato, .softAccentTenuto, .softAccentTenutoStaccato, .tenutoAccent, .marcatoTenuto,
             .muteOpen, .muteClosed, .harmonic, .upBow, .downBow, .laissezVibrer, .chokeCymbal, .unknown:
            nil
        }
    }
}

/// A pitch curve over a note: the offset at 0 %, 10 %, … 100 % of its span, joined by straight lines — the eleven-point
/// pitch patterns of MuseScore 4's articulation profiles.
struct PitchEnvelope: Equatable {
    var points: [Double]

    func cents(atFraction fraction: Double) -> Double {
        guard let last = points.last else { return 0 }
        let position = min(1, max(0, fraction)) * Double(points.count - 1)
        let index = Int(position.rounded(.down))
        guard index + 1 < points.count else { return last }
        let within = position - Double(index)
        return points[index] + (points[index + 1] - points[index]) * within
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
    static func chordLine(_ kind: ChordLine.Kind) -> PitchEnvelope {
        switch kind {
        case .fall:
            PitchEnvelope(points: [0, 0, 0, 0, 0, 0, -200, -400, -600, -800, -1000])
        case .doit:
            PitchEnvelope(points: [0, 0, 0, 0, 0, 0, 200, 400, 600, 800, 1000])
        case .plop:
            PitchEnvelope(points: [400, 200, 100, 0, 0, 0, 0, 0, 0, 0, 0])
        case .scoop:
            PitchEnvelope(points: [-400, -200, -100, 0, 0, 0, 0, 0, 0, 0, 0])
        }
    }
}
