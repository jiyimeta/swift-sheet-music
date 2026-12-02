@testable import SheetMusicCore
import Testing

@Suite("Text placement reading")
struct TextPlacementReadingTests {
    private static let staff = StaffAddress(partIndex: 0, staffIndexInPart: 0)
    /// The chord the marks are written on, before the chord symbol is inserted in front of it.
    private static let written = VoiceElementID(staff: staff, measureIndex: 0, voiceIndex: 0, elementIndex: 1)
    /// The same chord once `SetChordSymbol` has inserted the harmony before it and shifted it one slot.
    private static let anchor = VoiceElementID(staff: staff, measureIndex: 0, voiceIndex: 0, elementIndex: 2)
    private static let staffText = ScoreTextID.staffText(anchor: anchor, style: .staffText)
    private static let systemText = ScoreTextID.staffText(anchor: anchor, style: .systemText)
    private static let lyric = ScoreTextID.lyric(anchor: anchor, verse: 0)
    private static let rehearsal = ScoreTextID.rehearsalMark(measureIndex: 0)
    private static let harmony = ScoreTextID.harmony(anchor: anchor)

    private static func populated() throws -> Score {
        var score = EditingFixtures.twoConsecutiveC4Chords()
        try SetLyric(at: written, verse: 0, text: "la", syllabic: .single).apply(to: &score)
        try SetStaffText(anchor: written, text: "pizz.", isSystemText: false).apply(to: &score)
        try SetStaffText(anchor: written, text: "Swing", isSystemText: true).apply(to: &score)
        try SetRehearsalMark(measureIndex: 0, text: "A").apply(to: &score)
        try SetChordSymbol(at: written, name: "Am7").apply(to: &score)
        return score
    }

    @Test("Each text kind reads its role, side and the Style's default position")
    func roleSideAndDefaults() throws {
        let score = try Self.populated()
        let cases: [(ScoreTextID, TextPlacementRole, Placement, Double)] = [
            (Self.staffText, .staffText, .above, -1),
            (Self.systemText, .systemText, .above, -2),
            (Self.lyric, .lyrics, .below, 3),
            (Self.rehearsal, .rehearsalMark, .above, -2),
        ]
        for (text, role, side, y) in cases {
            let reading = try #require(score.textPlacement(of: text))
            #expect(reading.role == role)
            #expect(reading.side == side)
            #expect(reading.styledPosition == ScoreOffset(x: 0, y: y))
            #expect(reading.offset == nil)
            #expect(reading.autoplace == nil)
            #expect(reading.effectivePosition == ScoreOffset(x: 0, y: y))
        }
    }

    @Test("A chord symbol's role follows its harmony type", arguments: [
        (HarmonyType.standard, TextPlacementRole.harmonyA),
        (.roman, .romanNumeral),
        (.nashville, .nashvilleNumber),
    ])
    func harmonyRole(type: HarmonyType, role: TextPlacementRole) throws {
        var score = try Self.populated()
        let slot = try #require(SetChordSymbol.harmonySlot(at: Self.anchor, in: score))
        guard case var .harmony(value)? = score[slot] else {
            Issue.record("missing harmony")
            return
        }
        value.harmonyType = type
        score[slot] = .harmony(value)
        #expect(score.textPlacement(of: Self.harmony)?.role == role)
        #expect(TextPlacementRole(harmony: value) == role)
    }

    @Test("A Style position override replaces the default")
    func styleOverride() throws {
        var score = try Self.populated()
        score.style.textPlacement[.staffText] = TextPlacementStyle(positionAbove: ScoreOffset(x: 0, y: -4))
        let reading = try #require(score.textPlacement(of: Self.staffText))
        #expect(reading.styledPosition == ScoreOffset(x: 0, y: -4))
        #expect(reading.effectivePosition == ScoreOffset(x: 0, y: -4))
    }

    @Test("The text's own placement picks the side and that side's position")
    func ownPlacement() throws {
        var score = try Self.populated()
        try SetElementPlacement(.text(Self.staffText), placement: .below).apply(to: &score)
        let reading = try #require(score.textPlacement(of: Self.staffText))
        #expect(reading.side == .below)
        #expect(reading.styledPosition == ScoreOffset(x: 0, y: 2.5))
    }

    @Test("An authored offset wins over the Style position, and the autoplace flag is carried")
    func ownOffsetAndAutoplace() throws {
        var score = try Self.populated()
        try SetTextOffset(Self.staffText, offset: ScoreOffset(x: 1, y: -3)).apply(to: &score)
        try SetTextAutoplace(Self.staffText, autoplace: false).apply(to: &score)
        let reading = try #require(score.textPlacement(of: Self.staffText))
        #expect(reading.offset == ScoreOffset(x: 1, y: -3))
        #expect(reading.autoplace == false)
        #expect(reading.styledPosition == ScoreOffset(x: 0, y: -1))
        #expect(reading.effectivePosition == ScoreOffset(x: 1, y: -3))
    }

    @Test("An absent text reads as nil")
    func absent() throws {
        let score = try Self.populated()
        #expect(score.textPlacement(of: .lyric(anchor: Self.anchor, verse: 5)) == nil)
        #expect(score.textPlacement(of: .rehearsalMark(measureIndex: 1)) == nil)
        let other = VoiceElementID(staff: Self.staff, measureIndex: 0, voiceIndex: 0, elementIndex: 0)
        #expect(score.textPlacement(of: .staffText(anchor: other, style: .staffText)) == nil)
    }
}
