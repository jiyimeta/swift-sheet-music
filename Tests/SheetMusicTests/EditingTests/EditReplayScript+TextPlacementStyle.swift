@testable import SheetMusicCore

extension EditReplayScript {
    /// Six steps over `EditingFixtures.twoConsecutiveC4Chords()` covering intent 99, `setTextPlacementStyle`: a
    /// position written for one role above the staff, cleared again (`nil` crosses as its own presence flag), the
    /// clearing undone, and a second role's position written below the staff's first.
    ///
    /// `Score.stableFingerprint` does not walk the Style (its doc comment lists what it is blind to), so a style write
    /// alone moves no fingerprint. The script therefore hides and shows the first chord (`setElementVisible`) around
    /// the style writes: that is what gives the chain its fingerprint spread and what proves every step was applied
    /// and every undo took, while the style intents themselves are held to being accepted on every platform and to
    /// their exact bytes.
    ///
    /// No step inserts or removes a voice element, so the two chords stay at elements 1 and 2.
    ///
    /// Hand-derived fingerprint spread (one-based steps, initial state S0): step 1 leaves S0; step 2 introduces S1 (the
    /// first chord hidden); steps 3 and 4 (the clearing and its undo) stay at S1; step 5 stays at S1; step 6 shows the
    /// chord again, S0. Seven observations, two distinct states; the floor is two.
    ///
    /// The undo follows the lyrics chain's convention: no `.redo` step, since the device harness interprets a missing
    /// `step-N.bin` as undo. Zero-based asset index 3 is the only missing step file.
    static func textPlacementStyle(staff: StaffAddress) -> [EditReplayStep] {
        let first = VoiceElementID(staff: staff, measureIndex: 0, voiceIndex: 0, elementIndex: 1)
        return [
            // Step 1: a position above the staff for staff text (presence flag 1).
            .intent(.setTextPlacementStyle(role: .staffText, side: .above, position: ScoreOffset(x: 0, y: -4))),
            // Step 2: the only step that moves the fingerprint.
            .intent(.setElementVisible(at: first, visible: false)),
            // Steps 3/4: clear that position (presence flag 0, zero placeholders), then undo the clearing.
            .intent(.setTextPlacementStyle(role: .staffText, side: .above, position: nil)),
            .undo,
            // Step 5: another role, the other side, a fractional x.
            .intent(.setTextPlacementStyle(role: .romanNumeral, side: .below, position: ScoreOffset(x: 0.5, y: 3))),
            // Step 6: back to the initial fingerprint.
            .intent(.setElementVisible(at: first, visible: true)),
        ]
    }
}
