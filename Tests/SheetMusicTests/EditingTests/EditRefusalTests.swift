@testable import SheetMusicCore
import Testing

@Suite("EditRefusal")
struct EditRefusalTests {
    private static let staff = StaffAddress(partIndex: 0, staffIndexInPart: 0)
    private static let voiceID = VoiceElementID(
        staff: staff,
        measureIndex: 1,
        voiceIndex: 2,
        elementIndex: 3,
    )
    private static let noteID = NoteID(
        staff: staff,
        measureIndex: 1,
        voiceIndex: 2,
        elementIndex: 3,
        noteIndexInChord: 4,
    )

    @Test("DeleteVoiceElement reports a typed targetNotFound refusal")
    func deleteVoiceElementReportsTargetNotFound() {
        var score = ScoreEditor(score: EditingFixtures.fourQuarterRests()).score
        let outOfRange = VoiceElementID(
            staff: Self.staff,
            measureIndex: 99,
            voiceIndex: 0,
            elementIndex: 0,
        )
        do {
            _ = try DeleteVoiceElement(at: outOfRange).apply(to: &score)
            Issue.record("expected invalidEdit")
        } catch let error as SheetMusicError {
            guard case let .invalidEdit(refusal) = error else {
                Issue.record("wrong error: \(error)")
                return
            }
            #expect(refusal.reason == .targetNotFound(outOfRange))
        } catch {
            Issue.record("unexpected error: \(error)")
        }
    }

    @Test("EditRefusal reason codes are stable identifiers and unique")
    func reasonCodesAreIdentifiersAndUnique() {
        let codes = Self.sampleReasons.map {
            EditRefusal(operation: "Test", reason: $0).code
        }
        #expect(Set(codes).count == codes.count)
        for code in codes {
            #expect(code.hasPrefix("edit."))
            #expect(code.allSatisfy { $0.isLetter || $0.isNumber || $0 == "." })
        }
    }

    @Test("wrongElementKind spells out the kind the command needed")
    func wrongElementKindNamesTheExpectedKind() {
        let refusal = EditRefusal(
            operation: "SetElementVisible",
            reason: .wrongElementKind(at: Self.voiceID, expected: .engravable),
        )
        #expect(refusal.code == "edit.wrongElementKind")
        #expect(refusal.developerDescription.hasSuffix("is not an element that carries visibility"))
    }

    private static var sampleReasons: [EditRefusal.Reason] {
        [
            .targetNotFound(voiceID),
            .noteNotFound(noteID),
            .staffNotFound(staff),
            .wrongElementKind(at: voiceID, expected: .chord),
            .insufficientRoom(neededTicks: 480, availableTicks: 240),
            .blockedByUntimedElement(at: voiceID),
            .insideTuplet(at: voiceID),
            .indivisibleTuplet(targetTicks: 480, actualNotes: 7),
            .invalidTupletRatio(actualNotes: 1, normalNotes: 0),
            .tupletOverlap(rangeStart: 1, rangeEnd: 2, tupletStart: 2, tupletEnd: 4),
            .duplicatePitch(60),
            .emptyPayload,
            .nothingToUndo,
            .nothingToRedo,
            .compositeTooDeep(limit: 8),
            .nothingToApply,
            .cannotDeleteOnlyMeasure,
            .cannotRemoveLastPart,
            .cannotRemoveInitialSignature,
            .rebarWouldSplitTuplet(measureIndex: 2),
            .rebarWouldDisplaceBarlineMarker(measureIndex: 3),
            .invalidTimeSignatureValue(numerator: 0, denominator: 3),
            .timeSignatureSymbolMismatch(symbol: .common, numerator: 3, denominator: 4),
            .emptyRehearsalMarkText,
            .voiceAlreadyExists(staff: staff, measureIndex: 0, voiceIndex: 1),
            .invalidRepeatCount(1),
            .invalidMeasureRepeatSpan(numMeasures: 3),
            .measureRepeatSpanNotEmpty(measureIndex: 1),
            .voiceMismatch(from: VoiceRef(voiceID), to: VoiceRef(staff: staff, measureIndex: 1, voiceIndex: 0)),
            .destinationNotFree(voiceID),
            .invalidTransposition(semitones: 25),
            .invalidInterval(steps: 0),
            .emptyStaffText,
            .emptyChordSymbol,
            .invalidVerse(-1),
            .emptyLyricText,
            .noNextChord(at: voiceID),
            .chordTooSmall(at: voiceID, noteCount: 1),
            .notDottable(at: voiceID),
            .notBeamed(at: voiceID),
            .crossStaffBeam(at: voiceID),
            .duplicateSpanner(at: voiceID, kind: .hairpin),
            .noSpannerAtLocation(voiceID),
            .unexpected(description: "boom"),
            .noTieBetween(start: noteID, end: noteID),
        ]
    }
}
