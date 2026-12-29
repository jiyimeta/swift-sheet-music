#if SHEET_MUSIC_HAS_APPLE_PLATFORM_TEST_SUPPORT
    import CoreGraphics
    import Foundation
    import PDFKit
    @testable import SheetMusicPDF
    import Testing

    struct PDFFontProgramTests {
        /// The anchor is a MuseScore export embedding Leland, see `LocalTestAssets`.
        @Test(.enabled(if: LocalTestAssets.pdfPath != nil))
        func extractsBaseFontAndProgramFromAnchor() throws {
            let path = try #require(LocalTestAssets.pdfPath)
            let doc = try #require(PDFDocument(url: URL(fileURLWithPath: path)))
            let page = try #require(doc.page(at: 0))
            let cgPage = try #require(page.pageRef)
            let fonts = PDFImporter.extractEmbeddedFonts(cgPage: cgPage)
            #expect(!fonts.isEmpty)
            // At least one embedded music font with a retrievable program.
            let withProgram = fonts.values.filter { $0.program != nil }
            #expect(!withProgram.isEmpty)
            for f in withProgram {
                #expect(!f.baseFont.isEmpty)
                #expect((f.program?.count ?? 0) > 1000)
                #expect(f.programKind != nil)
            }
        }
    }
#endif
