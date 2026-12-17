#if SHEET_MUSIC_HAS_APPLE_PLATFORM_TEST_SUPPORT
    import CoreGraphics
    import Foundation
    @testable import SheetMusicCore
    @testable import SheetMusicPDF
    import Testing

    /// A page's raster resolution follows its size, not only `omrRenderDPI`.
    ///
    /// An image turned into a PDF often gets a page as large in points as the image is in pixels — `sips`,
    /// `PDFPage(image:)` and many "image to PDF" tools all do it — so a 1696 × 2400 px scan of an A4 page arrives as a
    /// 1696 × 2400 pt page. Rendered at 300 dpi that is 7067 × 10000 px: the scan upscaled four times, its staff
    /// spacing past the 40 px the staff estimator then accepted as a within-staff gap, and the page read as "no staff"
    /// after a minute's work. A continuous score is the opposite case: long on one axis, ordinary engraving, so only
    /// the short edge may shrink a page.
    struct PDFImporterRasterPageScaleTests {
        @Test func aPageNoLargerThanA4RendersAtTheConfiguredDPI() {
            var options = PDFImportOptions()
            options.omrRenderDPI = 300
            let base = PDFImporter.renderDPI(for: options)
            #expect(PDFImporter.rasterDPI(base: base, pageSize: CGSize(width: 595, height: 842)) == 300)
            #expect(PDFImporter.rasterDPI(base: base, pageSize: CGSize(width: 612, height: 792)) == 300)
            #expect(PDFImporter.rasterDPI(base: base, pageSize: CGSize(width: 300, height: 200)) == 300)
            options.omrRenderDPI = 400
            let higher = PDFImporter.renderDPI(for: options)
            #expect(PDFImporter.rasterDPI(base: higher, pageSize: CGSize(width: 595, height: 842)) == 400)
        }

        @Test func aLargerPageGetsNoMorePixelsAcrossThanALetterPageWould() {
            let tall = PDFImporter.rasterDPI(base: 300, pageSize: CGSize(width: 1696, height: 2400))
            #expect(abs(tall - 300 * 612 / 1696) < 0.001)
            let wide = PDFImporter.rasterDPI(base: 300, pageSize: CGSize(width: 2400, height: 1696))
            #expect(wide == tall, "the short edge decides, whichever way the page is turned")
            let shortEdgePx = 1696 * tall / 72
            #expect(abs(shortEdgePx - 612 * 300 / 72) < 0.5)
        }

        /// A continuous score is long on one axis only, and its engraving is ordinary size: the long edge must not
        /// shrink it. Measured on a 21189 × 484 pt single-system page, which an A4 cap on the long edge rendered at
        /// 12 dpi and read as no staff.
        @Test func aContinuousScoreRendersAtTheConfiguredDPI() {
            #expect(PDFImporter.rasterDPI(base: 300, pageSize: CGSize(width: 21189, height: 484)) == 300)
            #expect(PDFImporter.rasterDPI(base: 300, pageSize: CGSize(width: 484, height: 21189)) == 300)
            #expect(PDFImporter.rasterDPI(base: 300, pageSize: CGSize(width: 612, height: 14400)) == 300)
        }

        /// The import itself: an image-only strip eight times as long as it is tall, its staves 6 pt apart as on an
        /// ordinary page. Capped on its long edge it would render at about 21 dpi, its staff lines under 2 px apart.
        @Test func aContinuousScoreIsReadAsStaves() throws {
            let pageSize = CGSize(width: 6000, height: 400)
            let data = try Self.imageOnlyPDF(
                pageSize: pageSize, staffSpacingPt: 6, firstStaffY: 80, staffStep: 160,
            )
            let document = try PDFImporter.openDocument(data)
            let walk = try PDFImporter.walkDocument(document)
            var content = walk.content
            var pageSizes = walk.pageSizes
            var options = PDFImportOptions()
            options.omrRenderDPI = 150
            let rasterPages = PDFImporter.applyRasterFallback(
                to: &content, pageSizes: &pageSizes,
                document: document, detector: PDFImporterRasterFallbackTests.Tripwire(), options: options,
            )
            #expect(rasterPages == [0], "the strip's staves must be found")
            let lines = content.paths.filter { $0.pageIndex == 0 && $0.kind == .horizontal }
            #expect(lines.count >= 10, "both five-line staves must come out, got \(lines.count) lines")
        }

        /// The import itself: an image-only page twice A4's size in points, its staves 28 pt apart. At the configured
        /// 150 dpi they would render 58 px apart and read as no staff; at the page's own resolution they are 29 px
        /// apart.
        @Test func anImageSizedPageIsReadAsStaves() throws {
            let pageSize = CGSize(width: 1190, height: 1684)
            let data = try Self.imageOnlyPDF(pageSize: pageSize, staffSpacingPt: 28)
            let document = try PDFImporter.openDocument(data)
            let walk = try PDFImporter.walkDocument(document)
            var content = walk.content
            var pageSizes = walk.pageSizes
            var options = PDFImportOptions()
            options.omrRenderDPI = 150
            let rasterPages = PDFImporter.applyRasterFallback(
                to: &content, pageSizes: &pageSizes,
                document: document, detector: PDFImporterRasterFallbackTests.Tripwire(), options: options,
            )

            #expect(rasterPages == [0], "the page's staves must be found")
            let size = try #require(pageSizes[0])
            #expect(
                abs(size.width - pageSize.width) < 1 && abs(size.height - pageSize.height) < 1,
                "the raster frame must map back to the page's own points",
            )
        }

        /// A page of ordinary size whose staves are drawn large — a close-up photo saved as an A4 PDF. At 150 dpi its
        /// 28 pt staff spacing renders 58 px apart; the page's size is normal, so only the estimator can read it.
        @Test func aCloseUpOnAnA4PageIsReadAsStaves() throws {
            let pageSize = CGSize(width: 595, height: 842)
            let data = try Self.imageOnlyPDF(pageSize: pageSize, staffSpacingPt: 28)
            let document = try PDFImporter.openDocument(data)
            let walk = try PDFImporter.walkDocument(document)
            var content = walk.content
            var pageSizes = walk.pageSizes
            var options = PDFImportOptions()
            options.omrRenderDPI = 150
            let rasterPages = PDFImporter.applyRasterFallback(
                to: &content, pageSizes: &pageSizes,
                document: document, detector: PDFImporterRasterFallbackTests.Tripwire(), options: options,
            )
            #expect(rasterPages == [0], "the page's staves must be found")
        }

        // MARK: - Fixture

        /// One image-only page of `pageSize` points, drawn from a bitmap one pixel per point: two five-line staves
        /// `staffSpacingPt` apart, `staffStep` from each other's top line — far enough that the estimator cannot read
        /// them as one ten-line staff.
        static func imageOnlyPDF(
            pageSize: CGSize, staffSpacingPt: Int, firstStaffY: Int = 300, staffStep: Int = 600,
        ) throws -> Data {
            let widthPx = Int(pageSize.width), heightPx = Int(pageSize.height)
            var bitmap = RasterTestBitmaps.blank(widthPx: widthPx, heightPx: heightPx, dpi: 72)
            for band in 0 ..< 2 {
                for line in 0 ..< 5 {
                    RasterTestBitmaps.hLine(
                        &bitmap, y: firstStaffY + band * staffStep + line * staffSpacingPt,
                        x0: widthPx / 20, x1: widthPx - widthPx / 20, thickness: 2,
                    )
                }
            }
            guard let provider = CGDataProvider(data: Data(bitmap.pixels) as CFData),
                  let image = CGImage(
                      width: widthPx, height: heightPx, bitsPerComponent: 8, bitsPerPixel: 8, bytesPerRow: widthPx,
                      space: CGColorSpaceCreateDeviceGray(),
                      bitmapInfo: CGBitmapInfo(rawValue: CGImageAlphaInfo.none.rawValue),
                      provider: provider, decode: nil, shouldInterpolate: false, intent: .defaultIntent,
                  )
            else {
                throw PDFImporterRasterFallbackTests.FixtureError.cannotBuildImage
            }
            let data = NSMutableData()
            var box = CGRect(origin: .zero, size: pageSize)
            guard let consumer = CGDataConsumer(data: data),
                  let context = CGContext(consumer: consumer, mediaBox: &box, nil)
            else {
                throw PDFImporterRasterFallbackTests.FixtureError.cannotBuildPDF
            }
            context.beginPDFPage(nil)
            context.interpolationQuality = .none
            context.draw(image, in: box)
            context.endPDFPage()
            context.closePDF()
            return data as Data
        }
    }
#endif
