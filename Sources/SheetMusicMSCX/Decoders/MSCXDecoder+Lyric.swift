import SheetMusicCore
import SheetMusicFoundation
import SheetMusicXMLTools

extension Chord {
    /// Decode the `<Lyrics>` children of a `<Chord>` or `<Rest>` node — one per verse line. MuseScore anchors lyrics
    /// to any `ChordRest` (`TRead::readProperties(ChordRest*)`), so `MSCXRestDecoder` reads a rest's through here too.
    /// Verse number comes from `<no>` (0-indexed); absent = verse 0. `<syllabic>` places the syllable in a hyphenated
    /// word; `<ticks_f>` / `<ticks>` size melismas (`melismaTicks(_:)`).
    ///
    /// Gaps in the verse numbering are padded with empty placeholders so
    /// the returned array is indexable by verse; the encoder skips those
    /// again on write.
    static func decodeLyrics(_ node: XMLTreeNode) -> [Lyric] {
        var lyricsMap: [Int: Lyric] = [:]
        for lyricsNode in node.all("Lyrics") {
            let verse = Int(lyricsNode.first("no")?.text ?? "0") ?? 0
            let textNode = lyricsNode.first("text")
            // The plain projection: `<text><i>Ah</i></text>` is "Ah" — reading only the element's own character data
            // made it empty, and an empty syllable is skipped. A `<sym>` contributes nothing; its markup is preserved
            // and drawn from `Lyric.richText` beside the syllable's characters. A symbol-only syllable projects to ""
            // yet is no padding placeholder: layout spaces and draws it from its runs (`LayoutEngine.lyricHasContent`),
            // and the chord encoder writes its markup back.
            let text = textNode.map(StaffText.plainText(of:)) ?? ""
            let syllabic = (lyricsNode.first("syllabic")?.text)
                .flatMap(Syllabic.init(mscxValue:)) ?? .single
            var lyric = Lyric(
                text: text, syllabic: syllabic, ticks: melismaTicks(lyricsNode),
                verse: verse,
                properties: TextProperties.decode(lyricsNode),
                preservedMarkup: lyricsNode.preservedMarkup(
                    consuming: consumedLyricsChildren,
                ),
                preservedTextMarkup: textNode.flatMap(StaffText.preservedTextMarkup(of:)),
            )
            lyric.elementProperties = ElementProperties(decodingMSCXChildrenOf: lyricsNode)
            lyric.glottalStart = lyricsNode.first("glottalStart")?.text == "1"
            lyric.reading = lyricsNode.first("reading").flatMap { $0.text.isEmpty ? nil : $0.text }
            lyricsMap[verse] = lyric
        }
        let maxVerse = lyricsMap.keys.max() ?? -1
        guard maxVerse >= 0 else { return [] }
        return (0 ... maxVerse).map { i in
            lyricsMap[i] ?? Lyric(text: "", verse: i)
        }
    }

    /// The `<heldReading>` children of a `<Chord>`, by verse, `<no>` absent on the first as in `<Lyrics>`. One of a
    /// verse with a syllable, which no edit writes, is not looked at by a reader of `Chord.heldReadings`.
    static func decodeHeldReadings(_ node: XMLTreeNode) -> [Int: String] {
        var readings: [Int: String] = [:]
        for held in node.all("heldReading") {
            guard let text = held.first("text")?.text, !text.isEmpty else { continue }
            readings[Int(held.first("no")?.text ?? "0") ?? 0] = text
        }
        return readings
    }

    /// A melisma's length in ticks at the file's division. MuseScore 4 writes it only as `<ticks_f>`, a fraction of a
    /// whole note (`TWrite::write(const Lyrics*)`), and 4.6's reader accepts nothing else; MuseScore 3.6 wrote the
    /// integer `<ticks>` beside it. `<ticks>` wins where both are present: MuseScore 3.6 writes the same length twice,
    /// and the only other writer of both is folino up to ssm 4.14.1, which kept an unread `<ticks_f>` as preserved
    /// markup and saved it back next to the `<ticks>` of a melisma edited after import.
    private static func melismaTicks(_ lyricsNode: XMLTreeNode) -> Int {
        if let ticks = lyricsNode.first("ticks").flatMap({ Int($0.text) }) {
            return ticks
        }
        guard let length = lyricsNode.first("ticks_f").flatMap({ Fraction(mscxString: $0.text) }) else {
            return 0
        }
        return length.ticks(division: MSCXParserContext.division ?? 480)
    }

    /// Every direct `<Lyrics>` child read by `decodeLyrics`,
    /// `TextProperties.decode`, or `ElementProperties`.
    private static let consumedLyricsChildren: Set = [
        "bold", "color", "face", "framePadding", "frameType", "glottalStart", "italic",
        "no", "offset", "autoplace", "placement", "reading", "size", "strike", "syllabic", "text", "ticks",
        "ticks_f", "underline", "visible",
    ]
}
