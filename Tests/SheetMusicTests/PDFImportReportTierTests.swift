#if SHEET_MUSIC_HAS_APPLE_PLATFORM_TEST_SUPPORT
    import CoreGraphics
    import Foundation
    @testable import SheetMusicCore
    @testable import SheetMusicPDF
    import Testing

    /// The glyph-classification tiers and raster detection scores of the `PDFImportReport`.
    @MainActor struct PDFImportReportTierTests {
        typealias Fixtures = PDFImporterRasterFallbackTests

        /// Answers every page with fixed glyphs at fixed scores.
        struct ScoredStubDetector: OMRGlyphDetecting {
            static let scores = [0.5, 0.25, 0.125]

            func glyphs(
                pageIndex: Int, analysis: RasterPageAnalysis,
                diagnostics: (@Sendable (PDFImportDiagnostic) -> Void)?,
            ) throws -> [ClassifiedGlyph] {
                try scoredGlyphs(pageIndex: pageIndex, analysis: analysis, diagnostics: diagnostics)?.map(\.glyph) ?? []
            }

            func scoredGlyphs(
                pageIndex: Int, analysis _: RasterPageAnalysis,
                diagnostics _: (@Sendable (PDFImportDiagnostic) -> Void)?,
            ) throws -> [OMRGlyphDetector.ScoredGlyph]? {
                Self.scores.enumerated().map { offset, score in
                    OMRGlyphDetector.ScoredGlyph(
                        glyph: ClassifiedGlyph(
                            geometry: GlyphGeometry(
                                origin: CGPoint(x: 30 + 20 * offset, y: 40), advance: 10,
                                renderedSize: 40, pageIndex: pageIndex, fontSize: 0,
                            ),
                            semantic: .clefG,
                        ),
                        score: score,
                    )
                }
            }
        }

        @Test func aSMuFLFixtureIsAllCodepointTier() throws {
            guard #available(macOS 15.0, iOS 16.0, *) else { return }
            let collector = PDFImportReportCollector()
            var options = PDFImportOptions()
            options.report = collector
            _ = try PDFImporter.parse(pdfData: PDFSwiftReaderEntryTests.fixtureData(), options: options)
            let tiers = collector.snapshot().glyphTiers
            #expect(tiers.smuflCodepoint > 0)
            #expect(tiers.glyphName == 0)
            #expect(tiers.outlineShape == 0)
        }

        /// A legacy font names its music glyphs through `/Differences` and uses no SMuFL codepoint. The walk is
        /// driven directly, then `buildScore` records the tiers before it finds no staff and throws.
        @Test func aLegacyFontFixtureUsesGlyphNames() {
            var font = PDFImporter.EmbeddedFont()
            font.differences = [0x51: "noteheadBlack"]
            let state = PDFPageState(pageIndex: 0)
            state.fontSize = 10
            state.activeClassifier = GlyphClassifier(font: font)
            emitShow([0x51, 0x51], state: state)
            #expect(state.glyphs.count == 2)

            let collector = PDFImportReportCollector()
            var options = PDFImportOptions()
            options.report = collector
            let walked = WalkedContent(glyphs: state.glyphs, texts: state.texts, paths: [], curves: [])
            #expect(throws: (any Error).self) {
                try PDFImporter.buildScore(
                    pageCount: 1, walked: walked, pageSizes: [0: CGSize(width: 300, height: 200)],
                    documentAttributes: nil, options: options,
                )
            }
            let tiers = collector.snapshot().glyphTiers
            #expect(tiers.glyphName == 2)
            #expect(tiers.smuflCodepoint == 0)
            #expect(tiers.total == 2)
        }

        @Test(.enabled(if: Fixtures.bravuraAvailable))
        func rasterDetectionsAreCountedWithTheirScores() throws {
            let collector = PDFImportReportCollector()
            var options = PDFImportOptions()
            options.omrDetector = ScoredStubDetector()
            options.omrRenderDPI = Fixtures.renderDPI
            options.report = collector
            _ = try PDFImporter.parse(pdfData: Fixtures.mixedPDF(), options: options)
            let r = collector.snapshot()
            #expect(r.pages == [.vectorMusic, .rasterMusic])
            #expect(r.rasterDetections == ScoredStubDetector.scores.count)
            #expect(abs(r.rasterDetectionScoreSum - ScoredStubDetector.scores.reduce(0, +)) < 1e-9)
            // Detector glyphs carry no tier: only the vector page's glyphs are tiered.
            #expect(r.glyphTiers.total > 0)
            #expect(r.glyphTiers.unclassified == 0)
        }

        /// Answers with glyphs but has no scores of its own.
        struct UnscoredStubDetector: OMRGlyphDetecting {
            func glyphs(
                pageIndex: Int, analysis: RasterPageAnalysis,
                diagnostics: (@Sendable (PDFImportDiagnostic) -> Void)?,
            ) throws -> [ClassifiedGlyph] {
                try ScoredStubDetector().glyphs(pageIndex: pageIndex, analysis: analysis, diagnostics: diagnostics)
            }
        }

        @Test(.enabled(if: Fixtures.bravuraAvailable))
        func aDetectorWithoutScoresAddsNoDetectionStats() throws {
            let collector = PDFImportReportCollector()
            var options = PDFImportOptions()
            options.omrDetector = UnscoredStubDetector()
            options.omrRenderDPI = Fixtures.renderDPI
            options.report = collector
            _ = try PDFImporter.parse(pdfData: Fixtures.mixedPDF(), options: options)
            let r = collector.snapshot()
            #expect(r.pages == [.vectorMusic, .rasterMusic])
            #expect(r.rasterDetections == 0)
            #expect(r.rasterDetectionScoreSum == 0)
        }

        @Test(.enabled(if: Fixtures.bravuraAvailable))
        func tiersAndScoresDoNotChangeTheScore() throws {
            guard #available(macOS 15.0, iOS 16.0, *) else { return }
            let vectorData = try PDFSwiftReaderEntryTests.fixtureData()
            let plainVector = try PDFImporter.parse(pdfData: vectorData)
            var collectedVector = PDFImportOptions()
            collectedVector.report = PDFImportReportCollector()
            #expect(try PDFImporter.parse(pdfData: vectorData, options: collectedVector) == plainVector)

            let mixedData = try Fixtures.mixedPDF()
            var plainMixedOptions = PDFImportOptions()
            plainMixedOptions.omrDetector = ScoredStubDetector()
            plainMixedOptions.omrRenderDPI = Fixtures.renderDPI
            let plainMixed = try PDFImporter.parse(pdfData: mixedData, options: plainMixedOptions)
            var collectedMixed = plainMixedOptions
            collectedMixed.report = PDFImportReportCollector()
            #expect(try PDFImporter.parse(pdfData: mixedData, options: collectedMixed) == plainMixed)
        }

        @Test func aTierIsNotPartOfAGlyphsIdentity() {
            let geometry = GlyphGeometry(origin: .zero, advance: 1, pageIndex: 0, fontSize: 1)
            let a = ClassifiedGlyph(geometry: geometry, semantic: .clefG, tier: .smuflCodepoint)
            let b = ClassifiedGlyph(geometry: geometry, semantic: .clefG, tier: nil)
            #expect(a == b)
            #expect(Set([a, b]).count == 1)
        }
    }
#endif
