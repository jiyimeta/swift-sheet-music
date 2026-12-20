#if SHEET_MUSIC_HAS_APPLE_PLATFORM_TEST_SUPPORT
    import CoreGraphics
    import Foundation
    @testable import SheetMusicPDF
    import Testing

    /// `binarizeWithStaffLineInk`: a thin staff line the renderer split across two rows of half-grey is still a line
    /// for the staff-line pass, and nothing else becomes one.
    struct RasterStaffLineInkTests {
        /// Five 1px lines 12px apart, the middle one replaced by two rows of grey — the shape the clean raster of an A3
        /// page at 218 dpi gave a line that straddled a row boundary (grey 149 and 179 there, against a threshold of
        /// 141; here 140 and 170, since this page's threshold comes from its own histogram).
        static func pageWithASplitLine() -> GrayBitmap {
            var bmp = RasterTestBitmaps.blank(widthPx: 900, heightPx: 300, dpi: 300)
            for row in [120, 132, 156, 168] {
                RasterTestBitmaps.hLine(&bmp, y: row, x0: 45, x1: 855, thickness: 1)
            }
            for x in 45 ..< 855 {
                bmp[x, 144] = 140
                bmp[x, 145] = 170
            }
            return bmp
        }

        static func transform(_ bmp: GrayBitmap) -> PageTransform {
            PageTransform(dpi: bmp.dpi, widthPx: bmp.width, heightPx: bmp.height, deskewDegrees: 0)
        }

        /// The raster row each segment sits on (`PageTransform.point` flips y).
        static func lineRows(_ segs: [PathSegment], _ bmp: GrayBitmap) -> [Double] {
            segs.map { Double(bmp.height) - Double($0.rect.midY) * bmp.dpi / 72.0 }.sorted()
        }

        @Test func aLineSplitAcrossTwoGreyRowsIsStillAStaffLine() {
            let bmp = Self.pageWithASplitLine()
            let masks = RasterPage.binarizeWithStaffLineInk(bmp)
            let spacing = RasterPage.estimateStaffSpacingPx(masks.ink) ?? 0
            #expect(abs(spacing - 12) <= 1)
            // The plain mask loses the split line — the failure this exists for.
            let plain = RasterPage.staffLineSegments(
                masks.ink, spacingPx: spacing, transform: Self.transform(bmp), pageIndex: 0,
            )
            #expect(plain.count == 4)
            let segs = RasterPage.staffLineSegments(
                masks.staffLineInk, spacingPx: spacing, transform: Self.transform(bmp), pageIndex: 0,
            )
            #expect(segs.count == 5)
            // The recovered line sits on its darker row, not a row off: the five stay evenly spaced.
            let rows = Self.lineRows(segs, bmp)
            #expect(rows.count == 5)
            if rows.count == 5 { #expect(abs(rows[2] - 144) <= 1) }
        }

        /// Faint grey beside a solid line, and two rows of light paper noise, are not staff-line ink: a pixel has to be
        /// at least half as dark as the threshold asks before its neighbour can make it ink.
        @Test func faintGreyIsNotStaffLineInk() {
            var bmp = RasterTestBitmaps.staff(widthPx: 900, heightPx: 300, dpi: 300, topY: 120, spacingPx: 12)
            for x in 45 ..< 855 {
                bmp[x, 121] = 230
                bmp[x, 200] = 200
                bmp[x, 201] = 200
            }
            let masks = RasterPage.binarizeWithStaffLineInk(bmp)
            #expect(masks.staffLineInk.bits == masks.ink.bits)
        }

        /// The grey edge columns of a vertical stroke are not staff-line ink, although each pairs with the grey above
        /// and below it. Taken, they carried the staff's lines a pixel into a system's bracket, which moved the staff's
        /// left end past the bracket's brace-shaped pieces and coupled two parts into one.
        @Test func theGreyEdgesOfAVerticalStrokeAreNotStaffLineInk() {
            var bmp = RasterTestBitmaps.staff(widthPx: 900, heightPx: 300, dpi: 300, topY: 120, spacingPx: 12)
            RasterTestBitmaps.vLine(&bmp, x: 30, y0: 110, y1: 180, thickness: 3)
            for y in 110 ..< 180 {
                bmp[29, y] = 160
                bmp[33, y] = 160
            }
            let masks = RasterPage.binarizeWithStaffLineInk(bmp)
            #expect(!masks.ink[29, 150] && !masks.ink[33, 150])
            #expect(masks.staffLineInk.bits == masks.ink.bits)
        }

        /// The plain mask every other pass reads is still the flattened page at Otsu's threshold, nothing added.
        @Test func thePlainMaskIsUnchanged() {
            let bmp = Self.pageWithASplitLine()
            let flat = RasterPage.flattenBackground(bmp)
            let threshold = RasterPage.otsuThreshold(flat)
            #expect(RasterPage.binarize(bmp).bits == flat.pixels.map { $0 <= threshold })
        }
    }
#endif
