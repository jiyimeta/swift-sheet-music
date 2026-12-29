@testable import SheetMusicCore
import SheetMusicEditWire
import SheetMusicMSCX
import Testing

/// How one syllable is pronounced (intent 103).
struct SetLyricReadingTests {
    private static let slot = VoiceElementID(
        staff: EditingFixtures.staff0, measureIndex: 0, voiceIndex: 0, elementIndex: 1,
    )
    private static let syllable = ScoreTextID.lyric(anchor: slot, verse: 0)

    private static func score() throws -> Score {
        var score = EditingFixtures.chordAtIndex1()
        _ = try SetLyric(at: slot, verse: 0, text: "は").apply(to: &score)
        return score
    }

    private static func command(for intent: EditIntent, in score: Score) throws -> (any EditCommand)? {
        try ScoreEditSession.command(for: intent, in: score, ids: EIDAllocator(), depth: 0)
    }

    private static func reading(in score: Score) -> String? {
        SetLyricReading.syllable(syllable, in: score)?.reading
    }

    @Test func `a syllable takes a reading, says so, and gives it back`() throws {
        var score = try Self.score()
        let before = score
        let set = EditIntent.setLyricReading(text: Self.syllable, reading: "ワ")
        let inverse = try #require(try Self.command(for: set, in: score)).apply(to: &score)
        #expect(Self.reading(in: score) == "ワ")
        #expect(score.stableFingerprint != before.stableFingerprint)
        #expect(try Self.command(for: set, in: score) == nil)
        _ = try inverse.apply(to: &score)
        #expect(score == before)
        #expect(score.stableFingerprint == before.stableFingerprint)
        #expect(try Self.command(for: .setLyricReading(text: Self.syllable, reading: ""), in: score) == nil)
    }

    @Test func `text that is no syllable refuses`() throws {
        var score = try Self.score()
        let rest = VoiceElementID(staff: Self.slot.staff, measureIndex: 0, voiceIndex: 0, elementIndex: 2)
        for target in [ScoreTextID.lyric(anchor: rest, verse: 0), .rehearsalMark(measureIndex: 0)] {
            for reading in ["ワ", nil] {
                let command = try #require(
                    try Self.command(for: .setLyricReading(text: target, reading: reading), in: score),
                )
                #expect(throws: SheetMusicError.self) { try command.apply(to: &score) }
            }
        }
    }

    @Test func `the same text keeps the reading, and another text drops it until undone`() throws {
        var score = try Self.score()
        _ = try SetLyricReading(Self.syllable, "ワ").apply(to: &score)
        _ = try SetLyric(at: Self.slot, verse: 0, text: "は", syllabic: .begin).apply(to: &score)
        #expect(Self.reading(in: score) == "ワ")
        let undo = try SetLyric(at: Self.slot, verse: 0, text: "き").apply(to: &score)
        #expect(Self.reading(in: score) == nil)
        _ = try undo.apply(to: &score)
        #expect(Self.reading(in: score) == "ワ")
    }

    @Test func `a note without a syllable keeps one reading a verse, until a syllable is written`() throws {
        var score = EditingFixtures.chordAtIndex1()
        let bare = score
        for (verse, reading) in [(0, "ーイ"), (2, "ウ")] {
            let intent = EditIntent.setLyricReading(text: .lyric(anchor: Self.slot, verse: verse), reading: reading)
            let before = score
            let inverse = try #require(try Self.command(for: intent, in: score)).apply(to: &score)
            #expect(score.stableFingerprint != before.stableFingerprint)
            #expect(try Self.command(for: intent, in: score) == nil)
            var undone = score
            _ = try inverse.apply(to: &undone)
            #expect(undone == before)
        }
        #expect(Self.held(in: score) == [0: "ーイ", 2: "ウ"])
        #expect(try Self.held(in: MSCXParser.parse(MSCXEncoder.encode(score))) == [0: "ーイ", 2: "ウ"])

        let undo = try SetLyric(at: Self.slot, verse: 0, text: "は").apply(to: &score)
        #expect(Self.held(in: score) == [2: "ウ"])
        #expect(Self.reading(in: score) == nil)
        _ = try undo.apply(to: &score)
        #expect(Self.held(in: score) == [0: "ーイ", 2: "ウ"])
        for verse in [0, 2] {
            _ = try SetLyricReading(.lyric(anchor: Self.slot, verse: verse), nil).apply(to: &score)
        }
        #expect(score == bare)
        #expect(score.stableFingerprint == bare.stableFingerprint)
    }

    private static func held(in score: Score) -> [Int: String]? {
        guard case let .chord(chord)? = score[slot] else { return nil }
        return chord.heldReadings
    }

    @Test func `it survives a save`() throws {
        var score = try Self.score()
        _ = try SetLyricReading(Self.syllable, "ワ").apply(to: &score)
        let read = try MSCXParser.parse(MSCXEncoder.encode(score))
        let lyric = try #require(SetLyricReading.syllable(Self.syllable, in: read))
        #expect(lyric.reading == "ワ")
        #expect(lyric.text == "は")
        #expect(lyric.preservedMarkup.isEmpty)
    }

    @Test func `it crosses the wire at 103`() throws {
        for reading in ["ワ", nil] {
            let intent = EditIntent.setLyricReading(text: Self.syllable, reading: reading)
            let bytes = EditIntentCodec.encode(intent)
            #expect(bytes[1] == 103)
            #expect(try EditIntentCodec.decode(bytes) == intent)
        }
    }
}
