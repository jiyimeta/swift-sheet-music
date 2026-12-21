#if SHEET_MUSIC_HAS_APPLE_PLATFORM_TEST_SUPPORT
    import CoreGraphics
    import Foundation
    @testable import SheetMusicCore
    @testable import SheetMusicPDF
    import Testing

    /// A raster chord whose heads sit a few tenths of a point off where the vector path puts them.
    ///
    /// The geometry is `私らしく生きてみたい`'s half-note chords as the raster front-end reads them, at a 5pt staff
    /// space: the column's lead 1.44 sp left of its stem (vector: 1.33 sp) and the mirrored second 1.38 sp right of
    /// the lead (vector: 1.26 sp). Both sit just past windows that the vector corpus sized with no margin to spare —
    /// `stemAttachWindowInSpaces` (1.4) and `chordMateWindowInSpaces` (1.35) — and each miss splits the chord.
    struct PDFImporterRasterChordStemTests {
        private func head(
            x: CGFloat, y: CGFloat, midi: Int, _ semantic: SMuFLSemantic = .noteheadHalf,
        ) -> (ClassifiedGlyph, PDFImporter.DecodedPitch) {
            let g = ClassifiedGlyph(
                geometry: GlyphGeometry(origin: CGPoint(x: x, y: y), advance: 10, pageIndex: 0, fontSize: 20),
                semantic: semantic,
            )
            return (g, PDFImporter.DecodedPitch(midi: midi, tpc: 14, noteheadX: x, noteheadY: y, glyph: g))
        }

        private func stem(x: CGFloat, yMin: CGFloat, yMax: CGFloat, raster: Bool = true) -> PathSegment {
            var path = PathSegment(
                kind: .vertical,
                rect: CGRect(x: x, y: yMin, width: 0, height: yMax - yMin),
                lineWidth: 0.5, pageIndex: 0,
            )
            path.detectedFromRaster = raster
            return path
        }

        private func decode(
            _ heads: [(ClassifiedGlyph, PDFImporter.DecodedPitch)], stems: [PathSegment],
        ) -> [RhythmElement] {
            PDFImporter.decodeRhythm(
                measure: ImportMeasure(
                    xRange: 50 ... 550, glyphs: heads.map(\.0),
                    leadingBarline: nil, trailingBarline: nil,
                    staffYLines: [490, 495, 500, 505, 510],
                ),
                decoded: heads.map(\.1),
                paths: stems,
            )
        }

        /// The chord as read: lead 7.2pt (1.44 sp) left of the stem, the mirrored second 6.9pt (1.38 sp) right
        /// of the lead.
        @Test func aRasterHalfNoteChordPastBothVectorWindowsStaysOneChord() {
            let rhythm = decode(
                [
                    head(x: 100.0, y: 493.4, midi: 58),
                    head(x: 100.2, y: 505.9, midi: 66),
                    head(x: 100.3, y: 498.4, midi: 61),
                    head(x: 106.9, y: 500.9, midi: 63),
                ],
                stems: [stem(x: 107.2, yMin: 492, yMax: 523)],
            )
            #expect(rhythm.count == 1)
            #expect(rhythm.first?.chord.notes.map(\.pitch).sorted() == [58, 61, 63, 66])
            #expect(rhythm.first?.stemDirection == .up)
        }

        /// The stem window alone: no mirrored head, the lead 1.44 sp from its stem.
        @Test func aRasterLeadJustPastTheVectorStemWindowKeepsItsStem() {
            let rhythm = decode(
                [head(x: 100.0, y: 493.4, midi: 58), head(x: 100.3, y: 498.4, midi: 61)],
                stems: [stem(x: 107.2, yMin: 492, yMax: 523)],
            )
            #expect(rhythm.count == 1)
            #expect(rhythm.first?.chord.notes.count == 2)
            #expect(rhythm.first?.stemDirection == .up)
        }

        /// The vector path keeps its window: the same geometry from a content stream is not a chord, because a
        /// vector stem never sits 1.44 sp off its head (see `stemAttachWindowInSpaces`).
        @Test func theSameGeometryFromVectorPathsKeepsTheVectorWindow() {
            let rhythm = decode(
                [head(x: 100.0, y: 493.4, midi: 58), head(x: 100.3, y: 498.4, midi: 61)],
                stems: [stem(x: 107.2, yMin: 492, yMax: 523, raster: false)],
            )
            #expect(rhythm.count == 2)
        }

        /// The mate window alone: the lead within reach of its stem (1.33 sp), the mirrored second 1.40 sp off it.
        @Test func aRasterMirroredSecondJustPastTheVectorMateWindowJoinsTheChord() {
            let rhythm = decode(
                [head(x: 100.0, y: 493.4, midi: 58), head(x: 107.0, y: 495.9, midi: 60)],
                stems: [stem(x: 106.65, yMin: 492, yMax: 523)],
            )
            #expect(rhythm.count == 1)
            #expect(rhythm.first?.chord.notes.count == 2)
        }

        /// What the wider mate window must not take: the next note of a dense run, 1.45 sp on, a second above the
        /// lead and closer to the lead's stem than to its own. Its own stem is what tells it from a mirror — in both
        /// directions: it attaches to the lead's stem, so when it leads a cluster of its own the first note, which
        /// reaches only that stem, must not join it as its mirror either.
        @Test func aDenseNextNoteWithItsOwnStemIsNotAMirror() {
            let rhythm = decode(
                [
                    head(x: 100.0, y: 493.4, midi: 58, .noteheadBlack),
                    head(x: 107.25, y: 495.9, midi: 60, .noteheadBlack),
                ],
                stems: [
                    stem(x: 106.5, yMin: 492, yMax: 523),
                    stem(x: 113.75, yMin: 495, yMax: 526),
                ],
            )
            #expect(rhythm.map { $0.chord.notes.map(\.pitch) } == [[58], [60]])
        }
    }
#endif
