import SheetMusicCore
import SheetMusicFoundation

/// One vibrato line of a voice in original (pre-repeat) ticks, already cut to whole cycles of its wave.
struct VibratoRange: Equatable {
    let startTick: Int
    /// Half-open, and a whole number of `wave` cycles after `startTick`.
    let endTick: Int
    let wave: VibratoWave
}

/// The vibrato lines a voice plays — MuseScore's compat renderer, `doRenderSpanners`' `isVibrato` branch
/// (`compat/midi/compatmidirenderinternal.cpp:1494-1507`): the wave runs over the line's ticks on its voice's channel,
/// whatever notes or rests sit under it, and stops on the last whole cycle (`collectVibrato` ends at
/// `offTime − duration % period`, "to make more smooth of the end"); a line shorter than one cycle plays nothing.
/// A line that sets its own speed is the exception: it plays its whole length (see `collect`).
enum VibratoRanges {
    static func collect(staff: Staff, voiceIndex: Int, division: Int, tempoMap: ResolvedTempoMap) -> [VibratoRange] {
        var ranges: [VibratoRange] = []
        var measureBase = 0
        let measureDurations = staff.measures.effectiveMeasureDurations()
        for (measureIndex, measure) in staff.measures.enumerated() {
            let measureDuration = measureIndex < measureDurations.count
                ? measureDurations[measureIndex]
                : Fraction(numerator: 4, denominator: 4)
            if measure.voices.indices.contains(voiceIndex) {
                var runningTick = measureBase
                for element in measure.voices[voiceIndex].elements {
                    switch element {
                    case let .spanner(spanner) where spanner.kind == .vibrato && !spanner.isEndMarker:
                        let endTick = OttavaRanges.computeEndTick(
                            startTick: runningTick, startMeasureIndex: measureIndex, spanner: spanner,
                            measures: staff.measures, division: division, tempoMap: tempoMap,
                        )
                        let playback = spanner.vibrato?.playback ?? .unset
                        guard playback.plays else { break }
                        let wave = VibratoWave.line(
                            spanner.vibrato?.type ?? .guitarVibrato, playback: playback, division: division,
                        )
                        if playback.cyclesPerQuarter != nil {
                            // A speed the user chose is taken at its word: no cut to whole cycles, and a line shorter
                            // than one cycle still plays its opening part.
                            if endTick > runningTick {
                                ranges.append(VibratoRange(startTick: runningTick, endTick: endTick, wave: wave))
                            }
                        } else {
                            let cycles = wave.periodTicks > 0 ? (endTick - runningTick) / wave.periodTicks : 0
                            if cycles > 0 {
                                ranges.append(VibratoRange(
                                    startTick: runningTick, endTick: runningTick + cycles * wave.periodTicks,
                                    wave: wave,
                                ))
                            }
                        }
                    case let .chord(chord):
                        runningTick += chord.duration.resolved(in: measureDuration).ticks(division: division)
                    case let .locationShift(delta):
                        runningTick += delta.ticks(division: division)
                    default:
                        break
                    }
                }
            }
            measureBase += MidiRenderer.measureTicks(
                measure: measure, division: division, measureDuration: measureDuration,
                measureIndex: measureIndex, tempoMap: tempoMap,
            )
        }
        return ranges
    }

    /// The pieces of `ranges` one played bar covers, in playback ticks. The bar spans `barStart ..< barEnd` in original
    /// ticks and is played `originalTickDelta` ticks earlier than that; each piece keeps its line's own start as the
    /// wave's anchor, so consecutive bars join into one wave and a repeated bar plays its part of it again.
    static func modulations(
        in ranges: [VibratoRange],
        barStart: Int,
        barEnd: Int,
        originalTickDelta: Int,
        channel: (Int) -> Int,
    ) -> [PitchModulation] {
        ranges.compactMap { range in
            let start = max(range.startTick, barStart)
            let end = min(range.endTick, barEnd)
            guard start < end else { return nil }
            return PitchModulation(
                channel: channel(start),
                startTick: start - originalTickDelta,
                endTick: end - originalTickDelta,
                shape: .vibrato(range.wave, anchorTick: range.startTick - originalTickDelta),
            )
        }
    }
}
