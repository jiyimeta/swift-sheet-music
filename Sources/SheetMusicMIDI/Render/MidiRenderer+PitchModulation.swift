import SheetMusicCore
import SheetMusicFoundation

extension MidiRenderer {
    /// What a tie chain hands on from chord to chord while its note sounds (`chordModulations`).
    struct TiedMarks: Equatable {
        /// The head's one-note vibrato mark: written once, on the head, it shakes for as long as the note sounds.
        var vibrato: TiedVibrato?
        /// Exit lines (fall, doit) on chords that tie forward, waiting for the chain's end: the note leaves its pitch
        /// where it stops sounding, so each line spans from its own chord's onset to the end of the chain's last chord.
        var exits: [TiedExit] = []

        /// The exit lines of a chain the walk never saw close, ending where its last chord did.
        mutating func flush() -> [PitchModulation] {
            defer { exits = [] }
            return exits.flatMap(\.modulations)
        }
    }

    /// A one-note vibrato mark's wave, carried from a tie chain's head to the chords that continue it.
    struct TiedVibrato: Equatable {
        let wave: VibratoWave
        let anchorTick: Int
    }

    /// One chord's exit lines, stretched to the end of the tie chain they ride on.
    struct TiedExit: Equatable {
        let envelopes: [PitchEnvelope]
        let channel: Int
        let onset: Int
        /// The end of the last chain chord seen so far.
        var end: Int

        var modulations: [PitchModulation] {
            envelopes.map { PitchModulation(channel: channel, startTick: onset, endTick: end, shape: .envelope($0)) }
        }
    }

    /// The pitch movements one chord's own marks ask for over the span it sounds, `onset ..< onset + span`: a wave for
    /// each one-note vibrato mark (`VibratoWave.articulation`) and a curve for each chord line that plays
    /// (`PitchEnvelope.chordLine`). A chord continuing a tie with no mark of its own carries on with the head's
    /// vibrato, and an exit line on a chord that ties forward waits in `tied` for the chain's last chord; this updates
    /// `tied` for the chord after, and answers the waiting exit lines the chain closes (or breaks off) with.
    static func chordModulations(
        _ chord: Chord,
        onset: Int,
        span: Int,
        channel: Int,
        division: Int,
        tied: inout TiedMarks,
    ) -> [PitchModulation] {
        let end = onset + max(1, span)
        let tiesBack = chord.notes.contains { $0.tieBack != nil }
        let tiesForward = chord.notes.contains { $0.tieForward != nil }
        var closed = continueExits(&tied, to: end, tiesBack: tiesBack, tiesForward: tiesForward)

        var waves = chord.articulations
            .compactMap { VibratoWave.articulation($0.kind, playback: $0.vibratoPlayback, division: division) }
            .map { TiedVibrato(wave: $0, anchorTick: onset) }
        // A mark of its own that is set not to play still ends the tied wave: the note was told to stop shaking.
        let hasOwnMark = chord.articulations.contains { $0.kind.vibratoDefaults != nil }
        if waves.isEmpty, !hasOwnMark, tiesBack, let carried = tied.vibrato {
            waves = [carried]
        }
        tied.vibrato = tiesForward ? waves.first : nil
        let vibratos = waves.map {
            PitchModulation(
                channel: channel, startTick: onset, endTick: end, shape: .vibrato($0.wave, anchorTick: $0.anchorTick),
            )
        }

        let lines = chord.chordLines.filter(\.plays)
        // An entry line slides into the struck note, so it keeps this chord's span whatever follows.
        let ownSpan = lines.filter { !tiesForward || $0.side == .entry }.map {
            PitchModulation(
                channel: channel, startTick: onset, endTick: end,
                shape: .envelope(.chordLine($0.kind, playback: $0.playback)),
            )
        }
        let exits = lines.filter { $0.side == .exit }.map { PitchEnvelope.chordLine($0.kind, playback: $0.playback) }
        if tiesForward, !exits.isEmpty {
            tied.exits.append(TiedExit(envelopes: exits, channel: channel, onset: onset, end: end))
        }
        closed += vibratos + ownSpan
        return closed
    }

    /// Moves the waiting exit lines on to this chord: a chord continuing the chain stretches them to its `end` and,
    /// when the chain stops here, answers them; a chord that does not continue it answers them as they were — the chain
    /// broke off before it, so they end where it did.
    private static func continueExits(
        _ tied: inout TiedMarks, to end: Int, tiesBack: Bool, tiesForward: Bool,
    ) -> [PitchModulation] {
        guard !tied.exits.isEmpty else { return [] }
        guard tiesBack else { return tied.flush() }
        for index in tied.exits.indices {
            tied.exits[index].end = end
        }
        return tiesForward ? [] : tied.flush()
    }
}
