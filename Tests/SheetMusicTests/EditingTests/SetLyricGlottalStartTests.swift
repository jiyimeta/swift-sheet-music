@testable import SheetMusicCore
import SheetMusicEditWire
import SheetMusicMSCX
import Testing

/// The two edits folino's singing voice writes: a syllable's glottal start (intent 102) and a metadata entry (101).
struct SetLyricGlottalStartTests {
    private static let slot = VoiceElementID(
        staff: EditingFixtures.staff0, measureIndex: 0, voiceIndex: 0, elementIndex: 1,
    )
    private static let syllable = ScoreTextID.lyric(anchor: slot, verse: 0)

    private static func score() throws -> Score {
        var score = EditingFixtures.chordAtIndex1()
        _ = try SetLyric(at: slot, verse: 0, text: "あ").apply(to: &score)
        return score
    }

    private static func command(for intent: EditIntent, in score: Score) throws -> (any EditCommand)? {
        try ScoreEditSession.command(for: intent, in: score, ids: EIDAllocator(), depth: 0)
    }

    @Test func `a syllable takes the flag, says so, and gives it back`() throws {
        var score = try Self.score()
        let before = score
        let set = EditIntent.setLyricGlottalStart(text: Self.syllable, glottalStart: true)
        let inverse = try #require(try Self.command(for: set, in: score)).apply(to: &score)
        #expect(SetLyricGlottalStart.current(Self.syllable, in: score) == true)
        #expect(score.stableFingerprint != before.stableFingerprint)
        #expect(try Self.command(for: set, in: score) == nil)
        _ = try inverse.apply(to: &score)
        #expect(score == before)
        #expect(score.stableFingerprint == before.stableFingerprint)
    }

    @Test func `text that is no syllable refuses`() throws {
        var score = try Self.score()
        let targets: [ScoreTextID] = [
            .lyric(anchor: Self.slot, verse: 1), .lyric(anchor: Self.slot, verse: -1),
            .lyric(anchor: Self.slot.withElementIndex(99), verse: 0), .rehearsalMark(measureIndex: 0),
        ]
        for target in targets {
            let command = try #require(
                try Self.command(for: .setLyricGlottalStart(text: target, glottalStart: true), in: score),
            )
            #expect(throws: SheetMusicError.self) { try command.apply(to: &score) }
        }
    }

    @Test func `retyping a syllable keeps the flag, and removing the syllable drops it`() throws {
        var score = try Self.score()
        _ = try SetLyricGlottalStart(Self.syllable, true).apply(to: &score)
        _ = try SetLyric(at: Self.slot, verse: 0, text: "お").apply(to: &score)
        #expect(SetLyricGlottalStart.current(Self.syllable, in: score) == true)
        _ = try SetLyric(at: Self.slot, verse: 0, text: nil).apply(to: &score)
        _ = try SetLyric(at: Self.slot, verse: 0, text: "お").apply(to: &score)
        #expect(SetLyricGlottalStart.current(Self.syllable, in: score) == false)
    }

    @Test func `both survive a save`() throws {
        var score = try Self.score()
        _ = try SetLyricGlottalStart(Self.syllable, true).apply(to: &score)
        _ = try SetMetaTag("singAs:忘れ", value: "ワスレ").apply(to: &score)
        let read = try MSCXParser.parse(MSCXEncoder.encode(score))
        #expect(SetLyricGlottalStart.current(Self.syllable, in: read) == true)
        #expect(read.metaTags["singAs:忘れ"] == "ワスレ")
        guard case let .chord(chord)? = read[Self.slot] else { Issue.record("missing chord"); return }
        #expect(chord.lyrics[0].preservedMarkup.isEmpty)
    }

    @Test func `a metadata entry is written, restated, removed and undone`() throws {
        var score = try Self.score()
        let before = score
        let write = EditIntent.setMetaTag(name: "k", value: "v")
        let undoWrite = try #require(try Self.command(for: write, in: score)).apply(to: &score)
        #expect(score.metaTags["k"] == "v")
        #expect(try Self.command(for: write, in: score) == nil)
        let undoRemoval = try #require(
            try Self.command(for: .setMetaTag(name: "k", value: nil), in: score),
        ).apply(to: &score)
        #expect(score.metaTags["k"] == nil)
        _ = try undoRemoval.apply(to: &score)
        #expect(score.metaTags["k"] == "v")
        _ = try undoWrite.apply(to: &score)
        #expect(score.metaTags == before.metaTags)
        #expect(try Self.command(for: .setMetaTag(name: "", value: "v"), in: score) == nil)
    }

    @Test func `both cross the wire at 101 and 102`() throws {
        let intents: [(EditIntent, UInt8)] = [
            (.setMetaTag(name: "k", value: "v"), 101), (.setMetaTag(name: "k", value: ""), 101),
            (.setMetaTag(name: "k", value: nil), 101),
            (.setLyricGlottalStart(text: Self.syllable, glottalStart: true), 102),
            (.setLyricGlottalStart(text: Self.syllable, glottalStart: false), 102),
        ]
        for (intent, index) in intents {
            let bytes = EditIntentCodec.encode(intent)
            #expect(bytes[1] == index)
            #expect(try EditIntentCodec.decode(bytes) == intent)
        }
    }
}
