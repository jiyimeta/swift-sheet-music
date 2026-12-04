#if canImport(CoreGraphics)
    import CoreGraphics
#endif
import Foundation
@testable import SheetMusicCore
@testable import SheetMusicLayout
import Testing

#if !canImport(CoreGraphics)
    private typealias CGFloat = SheetMusicLayout.CGFloat
#endif

@Suite("SetTextPlacementStyle")
struct SetTextPlacementStyleTests {
    private let _installFontMetrics = TestSupport.installFontMetrics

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

    @Test("A text with no offset is read and engraved at the new Style position; one with its own offset keeps it")
    func layoutReadsStylePosition() throws {
        var score = EditingFixtures.twoConsecutiveC4Chords()
        try SetStaffText(anchor: Self.anchor, text: "pizz.", isSystemText: false).apply(to: &score)
        try SetStaffText(anchor: Self.secondAnchor, text: "arco", isSystemText: false).apply(to: &score)
        let own = ScoreOffset(x: 1.5, y: -7)
        try SetTextOffset(Self.moved, offset: own).apply(to: &score)
        // Auto-place off, so the skyline pushes neither text: each is engraved where its position puts it.
        try SetTextAutoplace(Self.plain, autoplace: false).apply(to: &score)
        try SetTextAutoplace(Self.moved, autoplace: false).apply(to: &score)
        let before = try Self.engravedHeights(in: score)
        let styled = ScoreOffset(x: 0, y: -4)
        try SetTextPlacementStyle(role: .staffText, side: .above, position: styled).apply(to: &score)
        #expect(score.textPlacement(of: Self.plain)?.effectivePosition == styled)
        #expect(score.textPlacement(of: Self.moved)?.effectivePosition == own)
        let after = try Self.engravedHeights(in: score)
        // `Sid::staffTextPosAbove` is (0, -1), so the plain text rises the 3 sp to the new -4; the moved one stays.
        #expect(abs((after.plain - before.plain) - CGFloat(-4 - -1) * Self.sp) < 0.001)
        #expect(abs(after.moved - before.moved) < 0.001)
    }

    // MARK: - Helpers

    private static let sp: CGFloat = StaffMetrics(staffSize: 28).sp

    /// The baselines of "pizz." (`plain`) and "arco" (`moved`) as the layout engraves them, measured from the staff's
    /// top line: a system is shifted so its highest ink sits at its top, so a text above the staff moves the staff, and
    /// heights are read off the staff (`TextOffsetReplacesStyleTests`).
    private static func engravedHeights(in score: Score) throws -> (plain: CGFloat, moved: CGFloat) {
        let document = LayoutEngine.layout(score: score, options: ScoreViewOptions(staffSize: 28), availableWidth: 900)
        let elements = document.systems.flatMap(\.measures).flatMap(\.elements)
        let topLine = try #require(elements.lazy.compactMap { element -> CGFloat? in
            guard case let .barLine(_, origin, halfHeight, _, _) = element else { return nil }
            return origin.y - halfHeight
        }.first)
        func baseline(of text: String) throws -> CGFloat {
            try #require(elements.lazy.compactMap { element -> CGFloat? in
                guard case let .staffText(engraved, origin, _, _, _, _, _, _, _) = element, engraved == text else {
                    return nil
                }
                return origin.y
            }.first) - topLine
        }
        return try (plain: baseline(of: "pizz."), moved: baseline(of: "arco"))
    }
}
