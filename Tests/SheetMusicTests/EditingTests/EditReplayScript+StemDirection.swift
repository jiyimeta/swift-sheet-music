@testable import SheetMusicCore

extension EditReplayScript {
    /// Five steps over `EditingFixtures.quarterAndFourBeamedEighths()` covering intent 98, `setStemDirection`, with
    /// each of its three direction bytes: Up on the unbeamed quarter, Down on the beam group addressed through its
    /// second member (the write lands on the leader's beam direction and every member's own), an undo of that, Auto
    /// on the quarter, and the explicit Up a Flip of the group writes, addressed through the leader — the chord
    /// `SetStemDirection.unit(of:in:)` names, which a host performing a Flip writes once per unit.
    ///
    /// No step inserts or removes a voice element — a direction lives inside its chord — so the quarter stays at
    /// element 1 and the group at 3…6.
    ///
    /// Hand-derived fingerprint spread (one-based steps, initial state S0): step 1 introduces S1 (the quarter up), step
    /// 2 S2 (the quarter up, the group down); step 3 undoes to S1; step 4 takes the quarter back to Auto, S0 again;
    /// step 5 introduces S3 (the group up). Six observations, four distinct states; the floor is four.
    ///
    /// The undo follows the lyrics chain's convention: no `.redo` step, since the device harness interprets a missing
    /// `step-N.bin` as undo. Zero-based asset index 2 is the only missing step file.
    static func stemDirection(staff: StaffAddress) -> [EditReplayStep] {
        let quarter = VoiceElementID(staff: staff, measureIndex: 0, voiceIndex: 0, elementIndex: 1)
        let leader = VoiceElementID(staff: staff, measureIndex: 0, voiceIndex: 0, elementIndex: 3)
        let secondMember = VoiceElementID(staff: staff, measureIndex: 0, voiceIndex: 0, elementIndex: 4)
        return [
            // Step 1: an unbeamed chord writes its own direction (byte 1).
            .intent(.setStemDirection(at: quarter, direction: .up)),
            // Steps 2/3: a non-leader member writes the whole beam (byte 2), then the write is undone.
            .intent(.setStemDirection(at: secondMember, direction: .down)),
            .undo,
            // Step 4: Auto (byte 0) clears the quarter's direction.
            .intent(.setStemDirection(at: quarter, direction: nil)),
            // Step 5: the group drawn down by Auto, flipped to an explicit Up at its unit.
            .intent(.setStemDirection(at: leader, direction: .up)),
        ]
    }
}
