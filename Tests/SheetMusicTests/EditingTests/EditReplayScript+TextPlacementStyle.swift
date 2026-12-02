@testable import SheetMusicCore

extension EditReplayScript {
    /// Six steps over `EditingFixtures.twoConsecutiveC4Chords()` covering intent 99, `setTextPlacementStyle`: a
    /// position written for one role above the staff, cleared again (`nil` crosses as its own presence flag), the
    /// clearing undone, and a second role's position written below the staff and then cleared.
    ///
    /// `Score.stableFingerprint` walks the Style's text positions (since 4.48.0), so every style write here moves the
    /// fingerprint, and a mirror that missed or misread one disagrees. The script also hides the first chord
    /// (`setElementVisible`) among the style writes and leaves it hidden — written when the walk was still blind to the
    /// Style, to give the chain any spread at all — which keeps the last state apart from the first.
    ///
    /// No step inserts or removes a voice element, so the two chords stay at elements 1 and 2.
    ///
    /// Hand-derived fingerprint spread (one-based steps, initial state S0): step 1 introduces S1 (staff text's position
    /// above); step 2 introduces S2 (S1 with the first chord hidden); step 3 introduces S3 (the chord hidden, no
    /// position); step 4 (the undo) returns to S2; step 5 introduces S4 (S2 with roman numerals' position below); step
    /// 6 returns to S2, so the last state differs from the first. Seven observations, five distinct states; the floor
    /// is five.
    ///
    /// The undo follows the lyrics chain's convention: no `.redo` step, since the device harness interprets a missing
    /// `step-N.bin` as undo. Zero-based asset index 3 is the only missing step file.
    static func textPlacementStyle(staff: StaffAddress) -> [EditReplayStep] {
        let first = VoiceElementID(staff: staff, measureIndex: 0, voiceIndex: 0, elementIndex: 1)
        return [
            // Step 1: a position above the staff for staff text (presence flag 1).
            .intent(.setTextPlacementStyle(role: .staffText, side: .above, position: ScoreOffset(x: 0, y: -4))),
            // Step 2: the one step that is not a style write.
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
