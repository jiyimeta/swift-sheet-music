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

        /// The raster detector's size is a clef's height, so the page's spacing stands in; a clef 80% the size of the
        /// page's others of its class is a clef change drawn small, while 90% is a full-size clef of the other class.
        @Test func aClefFourFifthsTheSizeOfItsPeersMeasuresItsBandInItsOwnSmallerSpace() {
            var cue = Self.glyph(.clefG8vb)
            cue.geometry.renderedSize = 32
            #expect(TrebleClefOctaveCheck.clefSpacePt(cue, staffSpacingPt: 5, peerSize: 40) == 4)
            var plain = Self.glyph(.clefG8vb)
            plain.geometry.renderedSize = 36
            #expect(TrebleClefOctaveCheck.clefSpacePt(plain, staffSpacingPt: 5, peerSize: 40) == 5)
            #expect(TrebleClefOctaveCheck.clefSpacePt(cue, staffSpacingPt: 5) == 5)
        }

        /// `ラストソング`'s mid-system octave clef: its "8" (rows 61..<64 at a 4-pt space) lies above the band a 5-pt
        /// space would look in (rows 64..<67), and two full-size octave clefs on the page say this one is small.
        @Test func aCueSizeOctaveClefKeepsItsEightAmongFullSizeOnes() {
            let bitmap = Self.page(ink: [(52 ..< 59, 61 ..< 64)])
            var cue = Self.glyph(.clefG8vb)
            cue.geometry.renderedSize = 32
            var full = Self.glyph(.clefG8vb, at: CGPoint(x: 120, y: 120))
            full.geometry.renderedSize = 40
            let settled = TrebleClefOctaveCheck.apply(
                [cue, full, full], bitmap: bitmap, transform: Self.transform, staffSpacingPt: 5,
            )
            #expect(settled[0].semantic == .clefG8vb)
        }

        /// `大声ダイヤモンド`'s mid-system octave clef, detected as tall as the page's plain clefs: a note before it on
        /// its staff makes it a clef change, so its "8" is looked for at the cue size (rows 61..<64 at a 4-pt space)
        /// rather than in the full-size band (rows 64..<67), which is blank.
        @Test func aClefAfterANoteOnItsStaffLooksForItsEightAtCueSize() {
            let bitmap = Self.page(ink: [(52 ..< 59, 61 ..< 64)])
            var change = Self.glyph(.clefG)
            change.geometry.renderedSize = 40
            var full = Self.glyph(.clefG, at: CGPoint(x: 10, y: 120))
            full.geometry.renderedSize = 40
            let note = Self.glyph(.noteheadBlack, at: CGPoint(x: 30, y: 152))
            let settle = { (glyphs: [ClassifiedGlyph]) in
                TrebleClefOctaveCheck.apply(glyphs, bitmap: bitmap, transform: Self.transform, staffSpacingPt: 5)[0]
                    .semantic
            }
            #expect(settle([change, full, full, full, note]) == .clefG8vb)
            // The control: with no music before it, the same clef is a system-start one, measured at full size.
            #expect(settle([change, full, full, full]) == .clefG)
        }
    }
#endif
