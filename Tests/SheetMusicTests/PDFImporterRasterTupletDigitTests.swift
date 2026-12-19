#if SHEET_MUSIC_HAS_APPLE_PLATFORM_TEST_SUPPORT
    import CoreGraphics
    import Foundation
    @testable import SheetMusicCore
    @testable import SheetMusicPDF
    import Testing

    /// A tuplet number the detector finds on a raster page reaches the tuplet reader, and nothing else.
    ///
    /// The detector hands a tuplet number over as text (`RasterFrontEnd.splittingTupletDigits`), but the fallback
    /// merged only a raster page's glyphs and paths, so the number never arrived and every raster triplet was read
    /// at its plain value (`Memory_0914`: 0.99 full-note F1 read as vector, 0.58 as a scan).
    extension PDFImporterRasterFallbackTests {
        @Test func theFallbackKeepsTheTupletNumbersARasterPageCarries() throws {
            let document = try PDFImporter.openDocument(Self.imageOnlyPDF(Self.staffBitmap()))
            let walk = try PDFImporter.walkDocument(document)
            var content = walk.content
            var pageSizes = walk.pageSizes
            var options = PDFImportOptions()
            options.omrRenderDPI = Self.renderDPI
            let rasterPages = PDFImporter.applyRasterFallback(
                to: &content, pageSizes: &pageSizes,
                document: document, detector: TupletDigitDetector(), options: options,
            )

            try #require(rasterPages == [0], "the page must be read as an image, or nothing below is measured")
            #expect(content.texts.map(\.text) == ["3"])
            #expect(content.texts.map(\.detectedFromRaster) == [true])
            #expect(content.glyphs.map(\.semantic) == [.noteheadBlack])
        }

        /// Answers every page with one notehead and one triplet number above it.
        struct TupletDigitDetector: OMRGlyphDetecting {
            func glyphs(
                pageIndex: Int, analysis _: RasterPageAnalysis,
                diagnostics _: (@Sendable (PDFImportDiagnostic) -> Void)?,
            ) throws -> [ClassifiedGlyph] {
                [.noteheadBlack, .tupletDigit(3)].enumerated().map { offset, semantic in
                    ClassifiedGlyph(
                        geometry: GlyphGeometry(
                            origin: CGPoint(x: 100, y: 150 + CGFloat(offset) * 20), advance: 6,
                            renderedSize: 8, pageIndex: pageIndex, fontSize: 8,
                        ),
                        semantic: semantic,
                    )
                }
            }
        }
    }

    struct PDFImporterRasterTupletDigitTests {
        private static let staffBottom: CGFloat = 400
        private static let lineGap: CGFloat = 8

        private static func y(line: Int) -> CGFloat {
            staffBottom + CGFloat(line) * lineGap
        }

        private static func glyph(
            _ semantic: SMuFLSemantic, x: CGFloat, y: CGFloat, advance: CGFloat = 9, renderedSize: CGFloat = 10,
        ) -> ClassifiedGlyph {
            ClassifiedGlyph(
                geometry: GlyphGeometry(
                    origin: CGPoint(x: x, y: y), advance: advance,
                    renderedSize: renderedSize, pageIndex: 0, fontSize: 100,
                ),
                semantic: semantic,
            )
        }

        private static func segment(_ kind: PathSegment.Kind, x: CGFloat, y: CGFloat, w: CGFloat = 0, h: CGFloat = 0)
            -> PathSegment
        {
            PathSegment(
                kind: kind, rect: CGRect(x: x, y: y, width: w, height: h), lineWidth: 0.6, pageIndex: 0, quad: nil,
            )
        }

        private static func digit(_ text: String, x: CGFloat, y: CGFloat, raster: Bool) -> TextGlyph {
            var glyph = TextGlyph(
                text: text, fontName: raster ? "" : "FreeSerif", fontSize: 10, renderedSize: 10,
                origin: CGPoint(x: x, y: y), bbox: .zero, pageIndex: 0,
            )
            glyph.detectedFromRaster = raster
            return glyph
        }

        /// One staff, one bar closed at x 470, a treble clef, then `glyphs` / `paths` / `texts`.
        private static func bar(
            glyphs: [ClassifiedGlyph], paths: [PathSegment] = [], texts: [TextGlyph],
        ) throws -> Measure {
            var content = WalkedContent(glyphs: [], texts: texts, paths: paths, curves: [])
            for line in 0 ..< 5 {
                content.paths.append(segment(.horizontal, x: 50, y: y(line: line), w: 420))
            }
            content.paths.append(segment(.vertical, x: 470, y: y(line: 0), h: 4 * lineGap))
            content.glyphs.append(glyph(.clefG, x: 60, y: y(line: 1), advance: 8, renderedSize: 32))
            content.glyphs += glyphs
            let score = try PDFImporter.buildScore(
                pageCount: 1, walked: content, pageSizes: [0: CGSize(width: 595, height: 842)],
                documentAttributes: nil, options: .init(),
            )
            return try #require(score.parts.first?.staves.first?.measures.first)
        }

        private static func chords(_ measure: Measure) -> [Chord] {
            measure.voices.flatMap { voice in
                voice.elements.values.compactMap { element -> Chord? in
                    if case let .chord(chord) = element { chord } else { nil }
                }
            }
        }

        /// Three quarters under a bracket with a "3" over its gap, then a half note.
        private static func tripletBar(digitIsRaster: Bool?) throws -> Measure {
            let heads = [165, 190, 215].map { glyph(.noteheadBlack, x: CGFloat($0), y: y(line: 2)) }
            let bracket = [
                segment(.horizontal, x: 150, y: 447, w: 45),
                segment(.horizontal, x: 205, y: 447, w: 45),
                segment(.vertical, x: 150, y: 443, h: 4),
                segment(.vertical, x: 250, y: 443, h: 4),
            ]
            return try bar(
                glyphs: heads + [glyph(.noteheadHalf, x: 320, y: y(line: 2))],
                paths: bracket,
                texts: digitIsRaster.map { [digit("3", x: 197, y: 445, raster: $0)] } ?? [],
            )
        }

        @Test func aRasterTupletNumberRetimesTheNotesUnderItsBracket() throws {
            let tuplet = Fraction(numerator: 1, denominator: 6)
            let read = try Self.chords(Self.tripletBar(digitIsRaster: true))
            #expect(read.filter { $0.duration.asFraction == tuplet }.count == 3)
            // The vector number does the same, and with no number nothing is re-timed — so the bracket alone is not
            // what the first expectation measured.
            let vector = try Self.chords(Self.tripletBar(digitIsRaster: false))
            #expect(vector.filter { $0.duration.asFraction == tuplet }.count == 3)
            let none = try Self.chords(Self.tripletBar(digitIsRaster: nil))
            #expect(none.allSatisfy { $0.duration.asFraction != tuplet })
        }

        /// A raster page has no OCR, so a number it carries is never a sung syllable, even when nothing anchors it
        /// as a tuplet. The same number from a PDF's text layer stays a lyric candidate, as it always was.
        @Test func aRasterTupletNumberWithNoAnchorIsNoLyric() throws {
            let whole = Self.glyph(.noteheadWhole, x: 150, y: Self.y(line: 2))
            let raster = try Self.bar(glyphs: [whole], texts: [Self.digit("3", x: 150, y: 385, raster: true)])
            #expect(Self.chords(raster).flatMap(\.lyrics).isEmpty)
            let vector = try Self.bar(glyphs: [whole], texts: [Self.digit("3", x: 150, y: 385, raster: false)])
            #expect(Self.chords(vector).flatMap(\.lyrics).map(\.text) == ["3"])
        }
    }
#endif
