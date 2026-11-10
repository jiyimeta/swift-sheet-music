import SheetMusicCore
import SheetMusicFoundation

extension MidiRenderer {
    /// A one-note vibrato mark's wave, carried from a tie chain's head to the chords that continue it: the mark is
    /// written once, on the head, and the player keeps shaking for as long as the note sounds.
    struct TiedVibrato: Equatable {
        let wave: VibratoWave
        let anchorTick: Int
    }

    /// The pitch movements one chord's own marks ask for over the span it sounds, `onset ..< onset + span`: a wave for
    /// each one-note vibrato mark (`VibratoWave.articulation`) and a curve for each chord line that plays
    /// (`PitchEnvelope.chordLine`). A chord continuing a tie with no mark of its own carries on with `tiedVibrato`,
    /// which this updates for the chord after.
    static func chordModulations(
        _ chord: Chord,
        onset: Int,
        span: Int,
        channel: Int,
        division: Int,
        tiedVibrato: inout TiedVibrato?,
    ) -> [PitchModulation] {
        let end = onset + max(1, span)
        var waves = chord.articulations
            .compactMap { VibratoWave.articulation($0.kind, playback: $0.vibratoPlayback, division: division) }
            .map { TiedVibrato(wave: $0, anchorTick: onset) }
        // A mark of its own that is set not to play still ends the tied wave: the note was told to stop shaking.
        let hasOwnMark = chord.articulations.contains { $0.kind.vibratoDefaults != nil }
        if waves.isEmpty, !hasOwnMark, chord.notes.contains(where: { $0.tieBack != nil }), let tied = tiedVibrato {
            waves = [tied]
        }
        tiedVibrato = chord.notes.contains(where: { $0.tieForward != nil }) ? waves.first : nil
        let vibratos = waves.map {
            PitchModulation(
                channel: channel, startTick: onset, endTick: end, shape: .vibrato($0.wave, anchorTick: $0.anchorTick),
            )
        }
        let chordLines = chord.chordLines.filter(\.plays).map {
            PitchModulation(
                channel: channel, startTick: onset, endTick: end,
                shape: .envelope(.chordLine($0.kind, playback: $0.playback)),
            )
        }
        return vibratos + chordLines
    }
}
