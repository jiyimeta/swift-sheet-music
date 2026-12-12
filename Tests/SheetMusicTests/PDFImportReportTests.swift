#if SHEET_MUSIC_HAS_APPLE_PLATFORM_TEST_SUPPORT
    import CoreGraphics
    import CoreText
    import Foundation
    import PDFKit
    @testable import SheetMusicCore
    import SheetMusicOMRModel
    @testable import SheetMusicPDF
    import Testing

    /// The observe-only `PDFImportReport`: what it records per page, and that recording it never moves the
    /// parsed `Score`.
    @MainActor struct PDFImportReportTests {
        // MARK: - Fixtures

        typealias Fixtures = PDFImporterRasterFallbackTests

        /// One page of Helvetica text and no music at all, carrying `/Creator` in its info dictionary.
        static func textOnlyPDF(creator: String? = nil) throws -> Data {
            let data = NSMutableData()
            var box = CGRect(x: 0, y: 0, width: 300, height: 200)
            var info: [String: Any] = [:]
            if let creator { info[kCGPDFContextCreator as String] = creator }
            guard let consumer = CGDataConsumer(data: data),
                  let context = CGContext(consumer: consumer, mediaBox: &box, info as CFDictionary)
            else {
                throw Fixtures.FixtureError.cannotBuildPDF
            }
            context.beginPDFPage(nil)
            let font = CTFontCreateWithName("Helvetica" as CFString, 14, nil)
            let line = CTLineCreateWithAttributedString(
                NSAttributedString(string: "Hello", attributes: [.font: font]),
            )
            context.textPosition = CGPoint(x: 40, y: 100)
            CTLineDraw(line, context)
            context.endPDFPage()
            context.closePDF()
            return data as Data
        }

        static func faultCode(_ body: () throws -> some Any) -> String? {
            do {
                _ = try body()
                return nil
            } catch let SheetMusicError.malformedScore(fault) {
                return fault.code
            } catch {
                return "\(error)"
            }
        }

        // MARK: - Tests

        @Test func vectorFixtureReportsEveryPageAsVectorMusic() throws {
            guard #available(macOS 15.0, iOS 16.0, *) else { return }
            let collector = PDFImportReportCollector()
            var options = PDFImportOptions()
            options.report = collector
            _ = try PDFImporter.parse(pdfData: PDFSwiftReaderEntryTests.fixtureData(), options: options)
            let r = collector.snapshot()
            #expect(r.pageCount >= 1)
            #expect(r.pageCount == r.pages.count)
            #expect(r.pages.allSatisfy { $0 == .vectorMusic })
        }

        @Test func swiftReaderEntryMarksPagesWithoutMusicNotRasterized() throws {
            let data = try Fixtures.imageOnlyPDF(Fixtures.staffBitmap())
            let collector = PDFImportReportCollector()
            var options = PDFImportOptions()
            options.report = collector
            #expect(throws: (any Error).self) {
                try PDFImporter.parseUsingSwiftReader(pdfData: data, options: options)
            }
            let r = collector.snapshot()
            #expect(r.pageCount == 1)
            #expect(r.pages == [.notRasterized])
        }

        @Test func textOnlyPDFThrowsNoStaffAndStillReportsPages() throws {
            let collector = PDFImportReportCollector()
            var options = PDFImportOptions()
            options.report = collector
            let data = try Self.textOnlyPDF()
            let code = Self.faultCode { try PDFImporter.parse(pdfData: data, options: options) }
            #expect(code == "pdf.staff.noneDetected")
            let r = collector.snapshot()
            #expect(r.pageCount >= 1)
            #expect(r.pages.count == r.pageCount)
        }

        @Test(.enabled(if: Fixtures.bravuraAvailable))
        func mixedDocumentReportsVectorAndRasterPages() throws {
            let collector = PDFImportReportCollector()
            var options = PDFImportOptions()
            options.omrTileClassifier = try CoreMLTileClassifier()
            options.omrRenderDPI = Fixtures.renderDPI
            options.report = collector
            _ = try PDFImporter.parse(pdfData: Fixtures.mixedPDF(), options: options)
            let r = collector.snapshot()
            #expect(r.pageCount == 2)
            #expect(r.pages == [.vectorMusic, .rasterMusic])
        }

        @Test(.enabled(if: Fixtures.bravuraAvailable))
        func failingRasterPageIsRasterFailed() throws {
            let collector = PDFImportReportCollector()
            var options = PDFImportOptions()
            options.omrDetector = Fixtures.FailingDetector()
            options.omrRenderDPI = Fixtures.renderDPI
            options.report = collector
            _ = try PDFImporter.parse(pdfData: Fixtures.mixedPDF(), options: options)
            #expect(collector.snapshot().pages == [.vectorMusic, .rasterFailed])
        }

        @Test func producerAndCreatorAreRead() throws {
            let data = try Self.textOnlyPDF(creator: "Report Test Creator")
            let expectedProducer = try #require(
                PDFDocument(data: data)?.documentAttributes?[PDFDocumentAttribute.producerAttribute] as? String,
            )
            #expect(!expectedProducer.isEmpty)

            let apple = PDFImportReportCollector()
            var appleOptions = PDFImportOptions()
            appleOptions.report = apple
            _ = try? PDFImporter.parse(pdfData: data, options: appleOptions)

            let swiftReader = PDFImportReportCollector()
            var readerOptions = PDFImportOptions()
            readerOptions.report = swiftReader
            _ = try? PDFImporter.parseUsingSwiftReader(pdfData: data, options: readerOptions)

            for r in [apple.snapshot(), swiftReader.snapshot()] {
                #expect(r.creator == "Report Test Creator")
                #expect(r.producer == expectedProducer)
            }
        }

        @Test(.enabled(if: Fixtures.bravuraAvailable))
        func collectorDoesNotChangeTheScore() throws {
            guard #available(macOS 15.0, iOS 16.0, *) else { return }
            let vectorData = try PDFSwiftReaderEntryTests.fixtureData()
            let plainVector = try PDFImporter.parse(pdfData: vectorData)
            var collected = PDFImportOptions()
            collected.report = PDFImportReportCollector()
            #expect(try PDFImporter.parse(pdfData: vectorData, options: collected) == plainVector)

            let staffData = try Fixtures.vectorPDF()
            let plainStaff = try PDFImporter.parse(pdfData: staffData)
            var collectedStaff = PDFImportOptions()
            collectedStaff.report = PDFImportReportCollector()
            #expect(try PDFImporter.parse(pdfData: staffData, options: collectedStaff) == plainStaff)

            let mixedData = try Fixtures.mixedPDF()
            var plainMixedOptions = PDFImportOptions()
            plainMixedOptions.omrTileClassifier = try CoreMLTileClassifier()
            plainMixedOptions.omrRenderDPI = Fixtures.renderDPI
            let plainMixed = try PDFImporter.parse(pdfData: mixedData, options: plainMixedOptions)
            var collectedMixed = plainMixedOptions
            collectedMixed.report = PDFImportReportCollector()
            #expect(try PDFImporter.parse(pdfData: mixedData, options: collectedMixed) == plainMixed)
        }
    }
#endif
