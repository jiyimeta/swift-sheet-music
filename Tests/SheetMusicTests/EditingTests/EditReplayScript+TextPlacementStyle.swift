@testable import SheetMusicCore

extension EditReplayScript {
    /// Six steps over `EditingFixtures.twoConsecutiveC4Chords()` covering intent 99, `setTextPlacementStyle`: a
    /// position written for one role above the staff, cleared again (`nil` crosses as its own presence flag), the
    /// clearing undone, and a second role's position written below the staff and then cleared.
    ///
    /// `Score.stableFingerprint` does not walk the Style (its doc comment lists what it is blind to), so a style write
    /// alone moves no fingerprint. The script therefore hides the first chord (`setElementVisible`) among the style
    /// writes and leaves it hidden: that gives the chain a fingerprint spread and a last state that differs from the
    /// first, while the style intents themselves are held to being accepted on every platform and to their exact
    /// bytes.
    ///
    /// No step inserts or removes a voice element, so the two chords stay at elements 1 and 2.
    ///
    /// Hand-derived fingerprint spread (one-based steps, initial state S0): step 1 leaves S0; step 2 introduces S1 (the
    /// first chord hidden); steps 3 and 4 (the clearing and its undo) stay at S1; steps 5 and 6 stay at S1, so the
    /// last state differs from the first. Seven observations, two distinct states; the floor is two.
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
            // Step 6: that second role's position cleared, so `nil` crosses for both sides' worth of roles; the chord
            // stays hidden, which keeps the last fingerprint apart from the first.
            .intent(.setTextPlacementStyle(role: .romanNumeral, side: .below, position: nil)),
        ]
    }
}
