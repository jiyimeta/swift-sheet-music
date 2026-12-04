@testable import SheetMusicCore

extension EditReplayScript {
    /// Six steps over `EditingFixtures.twoConsecutiveC4Chords()` covering intent 100, `setPartTransposition`: B♭
    /// written for the one pitched part, a free minus three semitones (its diatonic steps from
    /// `Instrument.diatonicSteps(forChromatic:)`, so the pair stays one interval), that write undone and made again,
    /// and the octave down.
    ///
    /// `Score.stableFingerprint` walks a part's transposition (tag 143, by occupants), so every transposition write
    /// that changes the pair moves a fingerprint, and the chain holds the engines to the same value for each pair. The
    /// script still hides the first chord (`setElementVisible`) after the first write, as it did before the fingerprint
    /// could see a pair: that proves the later steps are applied on top of a changed score. The chord stays hidden, so
    /// the last fingerprint differs from the first, as the determinism suite's "the script actually edits something"
    /// requires. Taking the hide out would leave four distinct states instead of five and gain nothing, so it stays.
    ///
    /// No step inserts or removes a voice element, so the two chords stay at elements 1 and 2.
    ///
    /// Hand-derived fingerprint spread (one-based steps; a state is the part's pair and whether the chord is hidden;
    /// initial state S0 is (0, 0) shown): step 1 introduces S1, B♭ shown; step 2 introduces S2, B♭ hidden; step 3
    /// introduces S3, the free pair hidden; step 4, the undo, returns to S2; step 5 returns to S3; step 6 introduces
    /// S4, the octave down hidden. Seven observations, five distinct states; the floor is five.
    ///
    /// The redo follows the lyrics chain's convention: no `.redo` step, since the device harness interprets a missing
    /// `step-N.bin` as undo and `EditReplayStep.redo` has no wire representation it can commit. Step 5 applies the
    /// undone intent again, which is what a redo does to the score. Zero-based asset index 3 is the only missing step
    /// file.
    static func partTransposition(staff: StaffAddress) -> [EditReplayStep] {
        let first = VoiceElementID(staff: staff, measureIndex: 0, voiceIndex: 0, elementIndex: 1)
        let freeSemitones = -3
        let free = EditIntent.setPartTransposition(
            at: staff.partIndex,
            diatonic: Instrument.diatonicSteps(forChromatic: freeSemitones),
            chromatic: freeSemitones,
        )
        return [
            // Step 1: B♭, the clarinet's pair.
            .intent(.setPartTransposition(at: staff.partIndex, diatonic: -1, chromatic: -2)),
            // Step 2: the one step that moves the fingerprint without writing a transposition.
            .intent(.setElementVisible(at: first, visible: false)),
            // Steps 3 to 5: a free pair, undone, then made again.
            .intent(free),
            .undo,
            .intent(free),
            // Step 6: the octave down.
            .intent(.setPartTransposition(at: staff.partIndex, diatonic: -7, chromatic: -12)),
        ]
    }
}
