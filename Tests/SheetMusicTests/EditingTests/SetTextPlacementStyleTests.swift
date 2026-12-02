@testable import SheetMusicCore
import Testing

@Suite("SetTextPlacementStyle")
struct SetTextPlacementStyleTests {
    private static let staff = StaffAddress(partIndex: 0, staffIndexInPart: 0)
    /// The chord both staff texts are written on. No chord symbol is inserted, so it stays in slot 1.
    private static let anchor = VoiceElementID(staff: staff, measureIndex: 0, voiceIndex: 0, elementIndex: 1)
    private static let secondAnchor = VoiceElementID(staff: staff, measureIndex: 0, voiceIndex: 0, elementIndex: 2)
    private static let plain = ScoreTextID.staffText(anchor: anchor, style: .staffText)
    /// A staff text of the same role on the next chord, given an offset of its own.
    private static let moved = ScoreTextID.staffText(anchor: secondAnchor, style: .staffText)

    @Test("Writing the above position sets it and leaves the below position unset")
    func writesAbove() throws {
        var score = EditingFixtures.twoConsecutiveC4Chords()
        try SetTextPlacementStyle(role: .staffText, side: .above, position: ScoreOffset(x: 0, y: -4)).apply(to: &score)
        let style = score.style.textPlacement[.staffText]
        #expect(style.positionAbove == ScoreOffset(x: 0, y: -4))
        #expect(style.positionBelow == nil)
    }

    @Test("Writing the below position leaves the above position and the placement alone")
    func writesBelowOnly() throws {
        var score = EditingFixtures.twoConsecutiveC4Chords()
        score.style.textPlacement[.staffText] = TextPlacementStyle(
            placement: .below, positionAbove: ScoreOffset(x: 0, y: -4),
        )
        try SetTextPlacementStyle(role: .staffText, side: .below, position: ScoreOffset(x: 1, y: 6)).apply(to: &score)
        #expect(score.style.textPlacement[.staffText] == TextPlacementStyle(
            placement: .below, positionAbove: ScoreOffset(x: 0, y: -4), positionBelow: ScoreOffset(x: 1, y: 6),
        ))
    }

    @Test("A nil position clears the authored one")
    func nilClears() throws {
        var score = EditingFixtures.twoConsecutiveC4Chords()
        score.style.textPlacement[.lyrics] = TextPlacementStyle(positionBelow: ScoreOffset(x: 0, y: 5))
        try SetTextPlacementStyle(role: .lyrics, side: .below, position: nil).apply(to: &score)
        #expect(score.style.textPlacement[.lyrics].positionBelow == nil)
        #expect(score.style.textPlacement.position(for: .lyrics, side: .below) == TextPlacementRole.lyrics
            .defaultPosition(on: .below))
    }

    @Test("The inverse restores the previous value, nil and non-nil alike", arguments: [
        (nil as ScoreOffset?, ScoreOffset(x: 0, y: -4) as ScoreOffset?),
        (ScoreOffset(x: 0, y: -4), ScoreOffset(x: 2, y: -6)),
        (ScoreOffset(x: 0, y: -4), nil),
    ])
    func inverseRestores(before: ScoreOffset?, after: ScoreOffset?) throws {
        var score = EditingFixtures.twoConsecutiveC4Chords()
        score.style.textPlacement[.staffText].positionAbove = before
        let original = score
        let inverse = try SetTextPlacementStyle(role: .staffText, side: .above, position: after).apply(to: &score)
        #expect(score.style.textPlacement[.staffText].positionAbove == after)
        try inverse.apply(to: &score)
        #expect(score == original)
        #expect(score.style.textPlacement[.staffText].positionAbove == before)
    }

    @Test("The planner returns nil for a write equal to the current value and a command otherwise")
    func planning() {
        var score = EditingFixtures.twoConsecutiveC4Chords()
        score.style.textPlacement[.staffText].positionAbove = ScoreOffset(x: 0, y: -4)
        func plan(_ role: TextPlacementRole, _ side: Placement, _ position: ScoreOffset?) -> (any EditCommand)? {
            ScoreEditSession.propertyCommand(
                for: .setTextPlacementStyle(role: role, side: side, position: position), in: score,
            )
        }
        #expect(plan(.staffText, .above, ScoreOffset(x: 0, y: -4)) == nil)
        #expect(plan(.staffText, .below, nil) == nil)
        #expect(plan(.staffText, .above, ScoreOffset(x: 0, y: -5)) is SetTextPlacementStyle)
        #expect(plan(.staffText, .above, nil) is SetTextPlacementStyle)
        #expect(plan(.staffText, .below, ScoreOffset(x: 0, y: -4)) is SetTextPlacementStyle)
        #expect(plan(.systemText, .above, ScoreOffset(x: 0, y: -4)) is SetTextPlacementStyle)
    }

    @Test("The session routes the intent to the command")
    func sessionRouting() throws {
        let score = EditingFixtures.twoConsecutiveC4Chords()
        let intent = EditIntent.setTextPlacementStyle(
            role: .staffText, side: .above, position: ScoreOffset(x: 0, y: -4),
        )
        let command = try #require(try ScoreEditSession.command(for: intent, in: score, ids: EIDAllocator(), depth: 0))
        #expect(command is SetTextPlacementStyle)
    }

    @Test("The affected location is the first slot of bar 0 on the canonical staff")
    func affectedLocation() {
        let command = SetTextPlacementStyle(role: .lyrics, side: .below, position: nil)
        #expect(command.affectedLocation == VoiceElementID(
            staff: Self.staff, measureIndex: 0, voiceIndex: 0, elementIndex: 0,
        ))
    }

    @Test("A text with no offset reads the new Style position; one with its own offset keeps it")
    func layoutReadsStylePosition() throws {
        var score = EditingFixtures.twoConsecutiveC4Chords()
        try SetStaffText(anchor: Self.anchor, text: "pizz.", isSystemText: false).apply(to: &score)
        try SetStaffText(anchor: Self.secondAnchor, text: "arco", isSystemText: false).apply(to: &score)
        let own = ScoreOffset(x: 1.5, y: -7)
        try SetTextOffset(Self.moved, offset: own).apply(to: &score)
        let styled = ScoreOffset(x: 0, y: -4)
        try SetTextPlacementStyle(role: .staffText, side: .above, position: styled).apply(to: &score)
        #expect(score.textPlacement(of: Self.plain)?.effectivePosition == styled)
        #expect(score.textPlacement(of: Self.moved)?.effectivePosition == own)
    }
}
