#if SHEET_MUSIC_HAS_APPLE_PLATFORM_TEST_SUPPORT
    import CoreGraphics
    import SheetMusicCore
    @testable import SheetMusicPDF
    import Testing

    /// A multi-measure rest's count is read from the digits just above each staff, and only those.
    @Suite("PDF import multi-measure rest count")
    struct PDFImporterMultiMeasureRestTests {
        /// One empty measure on a staff whose lines sit 10pt apart from `bottomY`, holding `glyphs`.
        private func staff(bottomY: CGFloat, glyphs: [ClassifiedGlyph]) -> ImportStaff {
            let lines = (0 ..< 5).map { bottomY + 10 * CGFloat($0) }
            let staff = SheetMusicPDF.Staff(pageIndex: 0, yLines: lines, xRange: 50 ... 550, barlineCandidates: [])
            let measure = ImportMeasure(
                xRange: 50 ... 550, glyphs: glyphs, leadingBarline: nil, trailingBarline: nil, staffYLines: lines,
            )
            return ImportStaff(staff: staff, measures: [measure])
        }

        /// A count digit `spaces` staff spaces above the top line of the staff whose bottom line is at `bottomY`.
        private func digit(_ value: Int, spacesAbove spaces: CGFloat, bottomY: CGFloat) -> ClassifiedGlyph {
            ClassifiedGlyph(
                geometry: GlyphGeometry(
                    origin: CGPoint(x: 300, y: bottomY + 40 + 10 * spaces), advance: 6, pageIndex: 0, fontSize: 20,
                ),
                semantic: .timeSignatureDigit(value),
            )
        }

        private func measureCounts(_ staves: [ImportStaff]) -> [Int] {
            let system = ImportSystem(pageIndex: 0, yRange: 0 ... 400, parts: staves.map { ImportPart(staves: [$0]) })
            return PDFImporter.expandMultiMeasureRests([system])[0].parts.flatMap(\.staves).map(\.measures.count)
        }

        @Test func aCountJustAboveTheStaffExpandsTheRest() {
            #expect(measureCounts([staff(bottomY: 100, glyphs: [digit(2, spacesAbove: 1.5, bottomY: 100)])]) == [2])
        }

        /// The tempo mark's digit far above the top staff, read as an 8, does not outvote the 2 read just above the
        /// bottom one — `アイデア#0043` on the clean raster.
        @Test func aDigitFarAboveTheStaffIsNotACount() {
            let counts = measureCounts([
                staff(bottomY: 300, glyphs: [digit(8, spacesAbove: 4.3, bottomY: 300)]),
                staff(bottomY: 100, glyphs: [digit(2, spacesAbove: 1.4, bottomY: 100)]),
            ])
            #expect(counts == [2, 2])
        }
    }
#endif
