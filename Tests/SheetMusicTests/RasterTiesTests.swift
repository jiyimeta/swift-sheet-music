#if SHEET_MUSIC_HAS_APPLE_PLATFORM_TEST_SUPPORT
    import CoreGraphics
    import Foundation
    @testable import SheetMusicCore
    @testable import SheetMusicPDF
    import Testing

    /// At 72 dpi one pixel is one point. Two black noteheads on one space of a 200-pt page with a 10-pt staff space,
    /// at x 40 and 120, y 150 (row 50): the gap between them runs from column 53 to 118.
    struct RasterTiesTests {
        static let transform = PageTransform(dpi: 72, widthPx: 200, heightPx: 200, deskewDegrees: 0)

        static func head(x: CGFloat, y: CGFloat = 150) -> ClassifiedGlyph {
            ClassifiedGlyph(
                geometry: GlyphGeometry(
                    origin: CGPoint(x: x, y: y), advance: 20, renderedSize: 40, pageIndex: 0, fontSize: 0,
                ),
                semantic: .noteheadBlack,
            )
        }

        static let heads = [head(x: 40), head(x: 120)]

        /// A tie under the heads: two pixels thick, bowing from row 56 down to row 59 and back.
        static let tie: [(x: Range<Int>, y: Range<Int>)] = (53 ..< 119).map { col in
            let bow = Int((3 * sin(Double.pi * Double(col - 53) / 65)).rounded())
            return (x: col ..< col + 1, y: 56 + bow ..< 58 + bow)
        }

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

        static func curves(
            _ rects: [(x: Range<Int>, y: Range<Int>)], heads: [ClassifiedGlyph] = heads,
        ) -> [CurveArc] {
            RasterTies.curves(glyphs: heads, bitmap: page(ink: rects), transform: transform, staffSpacingPt: 10)
        }

        @Test func aThinRunAcrossTheGapIsTheTieTheImporterPairs() {
            let arcs = Self.curves(Self.tie)
            #expect(arcs.count == 1)
            // Both ends sit on rows 56 and 57, which cover 56 ..< 58: their middle is 57, page y 143. The mean of the
            // row indices, 56.5, put the tie half a point high.
            #expect(arcs.first?.leftPoint.y == 143)
            #expect(arcs.first?.rightPoint.y == 143)
            let marks = PDFImporter.detectTies(curves: arcs, noteheads: Self.heads)
            #expect(marks.forward == [PDFImporter.NoteheadID(Self.heads[0].geometry)])
            #expect(marks.back == [PDFImporter.NoteheadID(Self.heads[1].geometry)])
        }

        @Test func noInkIsNoTie() {
            #expect(Self.curves([]).isEmpty)
        }

        /// A beam is half a staff space thick.
        @Test func aThickRunIsNoTie() {
            #expect(Self.curves([(x: 53 ..< 119, y: 56 ..< 61)]).isEmpty)
        }

        @Test func aRunThatStopsHalfwayIsNoTie() {
            #expect(Self.curves(Array(Self.tie.prefix(30))).isEmpty)
        }

        /// A note between the two makes the ink a slur: `Am I ready` read A G A with the last A tied to the first.
        @Test func aNoteBetweenTheTwoMakesItNoTie() {
            #expect(Self.curves(Self.tie, heads: Self.heads + [Self.head(x: 80, y: 160)]).isEmpty)
        }

        /// A staff line runs on past both heads.
        @Test func aStaffLineIsNoTie() {
            #expect(Self.curves([(x: 0 ..< 200, y: 55 ..< 56)]).isEmpty)
        }

        /// A scanned staff line falls a row every seventy columns or so.
        @Test func aSlopingStaffLineIsNoTie() {
            let line = (0 ..< 200).map { col in (x: col ..< col + 1, y: 54 + col / 70 ..< 55 + col / 70) }
            #expect(Self.curves(line).isEmpty)
        }

        /// The staff line's rows are left out, not the band around it.
        @Test func aTieClearOfAStaffLineIsStillATie() {
            #expect(Self.curves(Self.tie + [(x: 0 ..< 200, y: 63 ..< 64)]).count == 1)
        }
    }
#endif
