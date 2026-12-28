#if SHEET_MUSIC_HAS_APPLE_PLATFORM_TEST_SUPPORT
    import CoreGraphics
    import Foundation
    @testable import SheetMusicCore
    @testable import SheetMusicPDF
    import Testing

    /// The reading changes that ship with the 20 appended detector classes (docs/omr-classes-2026-12.md, "Reading
    /// changes that ship with the classes").
    struct OMRAppendedClassReadingTests {
        // MARK: - Vector codepoints

        @Test func drumKitHeadsReadAsTheEquivalentStandardHead() {
            #expect(PDFImporter.smuflSemantic(codepoint: 0xE0DB) == .noteheadBlack)
            #expect(PDFImporter.smuflSemantic(codepoint: 0xE0C7) == .noteheadBlack)
            #expect(PDFImporter.smuflSemantic(codepoint: 0xE0B3) == .noteheadXBlack)
        }

        /// A slashed head is its plain head with a slash through it.
        @Test func slashedDrumHeadsReadAsTheirPlainHeads() {
            #expect(PDFImporter.smuflSemantic(codepoint: 0xE0CF) == .noteheadBlack)
            #expect(PDFImporter.smuflSemantic(codepoint: 0xE0D0) == .noteheadBlack)
            #expect(PDFImporter.smuflSemantic(codepoint: 0xE0D1) == .noteheadHalf)
            #expect(PDFImporter.smuflSemantic(codepoint: 0xE0D2) == .noteheadHalf)
            #expect(PDFImporter.smuflSemantic(codepoint: 0xE0D3) == .noteheadWhole)
            #expect(PDFImporter.smuflSemantic(codepoint: 0xE0D4) == .noteheadWhole)
        }

        @Test func aOneBarRepeatGlyphIsAMeasureRepeat() {
            #expect(PDFImporter.smuflSemantic(codepoint: 0xE500) == .measureRepeat)
            // The two- and four-bar repeats are not read: their bars would need the group's later members.
            #expect(PDFImporter.smuflSemantic(codepoint: 0xE501) == .unknown(0xE501))
        }

        // MARK: - Measure repeats

        private static let staffBottom: CGFloat = 400
        private static let lineGap: CGFloat = 8

        private static func y(line: Int) -> CGFloat {
            staffBottom + CGFloat(line) * lineGap
        }

        private static func glyph(
            _ semantic: SMuFLSemantic, x: CGFloat, y: CGFloat, advance: CGFloat = 6, renderedSize: CGFloat = 10,
        ) -> ClassifiedGlyph {
            ClassifiedGlyph(
                geometry: GlyphGeometry(
                    origin: CGPoint(x: x, y: y), advance: advance,
                    renderedSize: renderedSize, pageIndex: 0, fontSize: 100,
                ),
                semantic: semantic,
            )
        }

        private static func vertical(x: CGFloat, y: CGFloat, height: CGFloat, width: CGFloat) -> PathSegment {
            PathSegment(
                kind: .vertical, rect: CGRect(x: x, y: y, width: 0, height: height),
                lineWidth: width, pageIndex: 0, quad: nil,
            )
        }

        /// One staff, two bars: a whole note, then a bar holding only `secondBar`.
        private static func twoBars(secondBar: [ClassifiedGlyph]) throws -> [Measure] {
            var content = WalkedContent(glyphs: [], texts: [], paths: [], curves: [])
            for line in 0 ..< 5 {
                content.paths.append(PathSegment(
                    kind: .horizontal, rect: CGRect(x: 50, y: y(line: line), width: 420, height: 0),
                    lineWidth: 0.6, pageIndex: 0, quad: nil,
                ))
            }
            for x in [CGFloat(260), CGFloat(470)] {
                content.paths.append(vertical(x: x, y: y(line: 0), height: 4 * lineGap, width: 1))
            }
            content.glyphs.append(glyph(.clefG, x: 60, y: y(line: 1), advance: 8, renderedSize: 32))
            content.glyphs.append(glyph(.noteheadWhole, x: 150, y: y(line: 2), advance: 9))
            content.glyphs += secondBar
            let score = try PDFImporter.buildScore(
                pageCount: 1, walked: content, pageSizes: [0: CGSize(width: 595, height: 842)],
                documentAttributes: nil, options: .init(),
            )
            return try #require(score.parts.first?.staves.first?.measures)
        }

        private static func hasMeasureRepeat(_ measure: Measure) -> Bool {
            measure.voices.contains { voice in
                voice.elements.values.contains {
                    if case .measureRepeat = $0 { true } else { false }
                }
            }
        }

        @Test func aBarHoldingOnlyARepeatSignRepeatsThePreviousBar() throws {
            let measures = try Self.twoBars(secondBar: [Self.glyph(.measureRepeat, x: 360, y: Self.y(line: 2))])
            try #require(measures.count == 2)
            #expect(!Self.hasMeasureRepeat(measures[0]))
            #expect(measures[0].measureRepeatCount == nil)
            #expect(Self.hasMeasureRepeat(measures[1]))
            // Playback finds the repeat through the count (MidiRenderer.groupRepeatMarker).
            #expect(measures[1].measureRepeatCount == 1)
        }

        @Test func aRepeatSignBesideNotesIsNotAMeasureRepeat() throws {
            // A detection inside a bar that has notes of its own is a misread, and the notes win.
            let measures = try Self.twoBars(secondBar: [
                Self.glyph(.measureRepeat, x: 330, y: Self.y(line: 2)),
                Self.glyph(.noteheadWhole, x: 400, y: Self.y(line: 2), advance: 9),
            ])
            try #require(measures.count == 2)
            #expect(!Self.hasMeasureRepeat(measures[1]))
            #expect(measures[1].measureRepeatCount == nil)
        }

        @Test func aBarWithNoRepeatSignStaysAsItWas() throws {
            let measures = try Self.twoBars(secondBar: [])
            try #require(measures.count == 2)
            #expect(!Self.hasMeasureRepeat(measures[1]))
            #expect(measures[1].measureRepeatCount == nil)
        }

        // MARK: - Tuplet numbers on a raster page

        @Test func aDetectedTupletDigitIsHandedOverAsText() {
            let digit = Self.glyph(.tupletDigit(3), x: 200, y: 450, advance: 4, renderedSize: 9)
            let head = Self.glyph(.noteheadBlack, x: 210, y: 420)
            let split = RasterFrontEnd.splittingTupletDigits([head, digit])
            #expect(split.glyphs == [head])
            #expect(split.texts.count == 1)
            let text = split.texts.first
            #expect(text?.text == "3")
            #expect(text?.origin == CGPoint(x: 200, y: 450))
            // The em comes from the staff space the advance carries, not the detected size.
            let staffSpace = 4 / CGFloat(OMRGlyphDetector.advanceInSpaces)
            #expect(abs((text?.renderedSize ?? 0) - RasterFrontEnd.tupletDigitEmInSpaces * staffSpace) < 0.001)
            #expect(text?.pageIndex == 0)
            // The tuplet reader takes it as a triplet number.
            #expect(PDFImporter.tupletRatio(forDigit: text?.text ?? "").map { [$0.normal, $0.actual] } == [2, 3])
        }

        @Test func theOracleReadsATupletNumberFromTheTextOnly() throws {
            // The label file carries a tuplet number twice — as a `tuplet3` glyph for the detector and as the text
            // the importer reads — so the replay keeps only the text.
            let page = OMRPrepTestPages.cleanWithClasses(
                ["noteheadBlack", "tuplet3", "repeat1Bar"], widthPt: 200, heightPt: 100, dpi: 300,
            )
            let replay = try OMROracleFrontEnd.replay(pages: [page])
            #expect(replay.walked.glyphs.map(\.semantic) == [.noteheadBlack, .measureRepeat])
        }

        @MainActor
        @Test func theDetectorSeamTruthKeepsTheTupletNumberTheReplayDrops() throws {
            // The detector learns `tuplet3` from the label glyph, so the seam metric has to hold it as truth: without
            // it a correct tuplet detection scores as a false positive and a missed one is never counted.
            let page = OMRPrepTestPages.cleanWithClasses(
                ["noteheadBlack", "tuplet3", "repeat1Bar"], widthPt: 200, heightPt: 100, dpi: 300,
            )
            #expect(try OMROracleFrontEnd.tupletDigitGlyphs(page).map(\.semantic) == [.tupletDigit(3)])
            let transform = PageTransform(dpi: 300, widthPx: 833, heightPx: 417, deskewDegrees: 0)
            let truth = try OMRDetectorEvalSweep.seamTruth(page: page, transform: transform)
            #expect(truth.map(\.semantic).sorted { "\($0)" < "\($1)" }
                == [.measureRepeat, .noteheadBlack, .tupletDigit(3)])
        }

        @Test func aPageWithoutTupletDigitsKeepsEveryGlyph() {
            let glyphs = [
                Self.glyph(.noteheadBlack, x: 210, y: 420),
                Self.glyph(.timeSignatureDigit(3), x: 100, y: 420),
            ]
            let split = RasterFrontEnd.splittingTupletDigits(glyphs)
            #expect(split.glyphs == glyphs)
            #expect(split.texts.isEmpty)
        }
    }
#endif
