#if SHEET_MUSIC_HAS_APPLE_PLATFORM_TEST_SUPPORT
    import CoreGraphics
    import Foundation
    @testable import SheetMusicPDF
    import Testing

    /// Three ways a raster staff line went missing or moved while the page around it was clean: a long beam hanging
    /// from it, a rest bar joining it to the next line, and a final system too short for the page-relative width floor.
    struct RasterStaffLineRecoveryTests {
        static func transform(_ bmp: GrayBitmap) -> PageTransform {
            PageTransform(dpi: bmp.dpi, widthPx: bmp.width, heightPx: bmp.height, deskewDegrees: 0)
        }

        /// Where on the raster each segment sits, continuous: row `r` spans `r ..< r + 1` (`PageTransform.point`
        /// flips y).
        static func lineRows(_ segs: [PathSegment], _ bmp: GrayBitmap) -> [Double] {
            segs.map { Double(bmp.height) - Double($0.rect.midY) * bmp.dpi / 72.0 }.sorted()
        }

        /// Five 2px lines 21px apart over x 100–1100, their tops at rows 100, 121, 142, 163 and 184.
        static func staff() -> GrayBitmap {
            var bmp = RasterTestBitmaps.blank(widthPx: 1200, heightPx: 400, dpi: 300)
            for i in 0 ..< 5 {
                RasterTestBitmaps.hLine(&bmp, y: 100 + 21 * i, x0: 100, x1: 1100, thickness: 2)
            }
            return bmp
        }

        /// A 2px line on rows 100 and 101 covers 100 ..< 102, so its centre is 101.
        static let lineCenters: [Double] = [101, 122, 143, 164, 185]

        /// A flat beam half a space thick hanging from the second line, over 65% of its width — the shape under a
        /// staff of `DESIRE` that put the line 1pt low and lost the staff.
        @Test func aBeamHangingFromALineDoesNotMoveIt() {
            var bmp = Self.staff()
            RasterTestBitmaps.hLine(&bmp, y: 123, x0: 300, x1: 950, thickness: 10)
            let segs = RasterPage.staffLineSegments(
                RasterPage.binarize(bmp), spacingPx: 21, transform: Self.transform(bmp), pageIndex: 0,
            )
            let rows = Self.lineRows(segs, bmp)
            #expect(rows.count == 5)
            for (row, center) in zip(rows, Self.lineCenters) {
                #expect(abs(row - center) <= 0.5)
            }
        }

        /// A rest bar filling the space between the second and the middle line, so the two lines are one blob — the
        /// shape of a multimeasure rest on `Groovynight_ソロ追加ver` that lost a staff its middle line.
        @Test func twoLinesJoinedByARestBarAreStillTwoLines() {
            var bmp = Self.staff()
            RasterTestBitmaps.hLine(&bmp, y: 123, x0: 400, x1: 700, thickness: 19)
            let segs = RasterPage.staffLineSegments(
                RasterPage.binarize(bmp), spacingPx: 21, transform: Self.transform(bmp), pageIndex: 0,
            )
            let rows = Self.lineRows(segs, bmp)
            #expect(rows.count == 5)
            for (row, center) in zip(rows, Self.lineCenters) {
                #expect(abs(row - center) <= 0.5)
            }
        }

        /// A full system over x 100–2000, a final system over x 100–400 — under a fifth of the full width, which the
        /// page-relative floor alone would drop — and five equally narrow rows starting mid-page at x 700, which it
        /// still must.
        @Test func aShortFinalSystemIsKeptWhereItStartsAtTheSystemEdge() {
            var bmp = RasterTestBitmaps.blank(widthPx: 2100, heightPx: 600, dpi: 300)
            for i in 0 ..< 5 {
                RasterTestBitmaps.hLine(&bmp, y: 100 + 12 * i, x0: 100, x1: 2000, thickness: 1)
                RasterTestBitmaps.hLine(&bmp, y: 300 + 12 * i, x0: 100, x1: 400, thickness: 1)
                RasterTestBitmaps.hLine(&bmp, y: 450 + 12 * i, x0: 700, x1: 1000, thickness: 1)
            }
            let segs = RasterPage.staffLineSegments(
                RasterPage.binarize(bmp), spacingPx: 12, transform: Self.transform(bmp), pageIndex: 0,
            )
            let rows = Self.lineRows(segs, bmp)
            #expect(rows.count == 10)
            #expect(rows.allSatisfy { $0 < 400 })
            #expect(rows.count(where: { $0 >= 300 }) == 5)
        }
    }
#endif
