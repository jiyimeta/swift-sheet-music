#if SHEET_MUSIC_HAS_APPLE_PLATFORM_TEST_SUPPORT
    import CoreGraphics
    import Foundation
    @testable import SheetMusicCore
    @testable import SheetMusicPDF
    import Testing

    /// At 72 dpi one pixel is one point, and a clef at page point (50, 150) of a 200-pt page has its origin on row 50;
    /// with a 40-pt clef (10-pt staff space) its "8" band is rows 79..<85, columns 54..<72.
    struct TrebleClefOctaveCheckTests {
        static let transform = PageTransform(dpi: 72, widthPx: 200, heightPx: 200, deskewDegrees: 0)

        static func page(ink rects: [(x: Range<Int>, y: Range<Int>)]) -> GrayBitmap {
            var pixels = [UInt8](repeating: 255, count: 200 * 200)
            for rect in rects {
                for y in rect.y {
                    for x in rect.x {
                        pixels[y * 200 + x] = 0
                    }
                }
            }
            return GrayBitmap(pixels: pixels, width: 200, height: 200, dpi: 72)
        }

        static func glyph(_ semantic: SMuFLSemantic, at origin: CGPoint = CGPoint(x: 50, y: 150)) -> ClassifiedGlyph {
            ClassifiedGlyph(
                geometry: GlyphGeometry(origin: origin, advance: 25, renderedSize: 40, pageIndex: 0, fontSize: 0),
                semantic: semantic,
            )
        }

        static func settle(_ glyphs: [ClassifiedGlyph], on bitmap: GrayBitmap) -> [SMuFLSemantic] {
            TrebleClefOctaveCheck.apply(glyphs, bitmap: bitmap, transform: transform, staffSpacingPt: 10)
                .map(\.semantic)
        }

        @Test func anEightUnderThePlainClefMakesItOctaveDown() {
            let bitmap = Self.page(ink: [(58 ..< 68, 79 ..< 85)])
            #expect(Self.settle([Self.glyph(.clefG)], on: bitmap) == [.clefG8vb])
        }

        /// A tail that ends just above the band (2.8 staff spaces down) is not an "8".
        @Test func noEightMakesAnOctaveClefPlain() {
            let bitmap = Self.page(ink: [(54 ..< 72, 70 ..< 78)])
            #expect(Self.settle([Self.glyph(.clefG8vb)], on: bitmap) == [.clefG])
        }

        @Test func otherGlyphsAndAClefWhoseBandLeavesThePageStayAsDetected() {
            let bitmap = Self.page(ink: [(58 ..< 68, 79 ..< 85)])
            let nearBottom = Self.glyph(.clefG8vb, at: CGPoint(x: 50, y: 20))
            #expect(Self.settle([Self.glyph(.noteheadBlack), nearBottom], on: bitmap) == [.noteheadBlack, .clefG8vb])
        }

        /// A detected size far off the page's staves falls back to the page's spacing; a cue-size one is kept.
        @Test func theClefSpaceFallsBackToThePageOnlyWhenTheDetectedSizeIsImplausible() {
            var cue = Self.glyph(.clefG)
            cue.geometry.renderedSize = 30
            #expect(TrebleClefOctaveCheck.clefSpacePt(cue, staffSpacingPt: 10) == 7.5)
            var wild = Self.glyph(.clefG)
            wild.geometry.renderedSize = 100
            #expect(TrebleClefOctaveCheck.clefSpacePt(wild, staffSpacingPt: 10) == 10)
        }
    }
#endif
