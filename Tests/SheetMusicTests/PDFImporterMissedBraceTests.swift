#if SHEET_MUSIC_HAS_APPLE_PLATFORM_TEST_SUPPORT
    import CoreGraphics
    import SheetMusicCore
    @testable import SheetMusicPDF
    import Testing

    /// A system whose grand-staff brace the reader missed is regrouped into the reference's parts, so its staves land
    /// in the same slots as every other system's.
    @Suite("PDF import missed brace")
    struct PDFImporterMissedBraceTests {
        /// One part per entry of `sizes`, staves stacked downwards from y 700 at 60pt a staff, one empty measure each.
        private func system(_ sizes: [Int], pageIndex: Int = 0) -> ImportSystem {
            var top: CGFloat = 700
            let parts = sizes.map { size in
                ImportPart(staves: (0 ..< size).map { _ in
                    let lines = (0 ..< 5).map { top - 40 + 10 * CGFloat($0) }
                    top -= 60
                    let staff = SheetMusicPDF.Staff(
                        pageIndex: pageIndex, yLines: lines, xRange: 50 ... 550, barlineCandidates: [],
                    )
                    let measure = ImportMeasure(
                        xRange: 50 ... 550, glyphs: [], leadingBarline: nil, trailingBarline: nil, staffYLines: lines,
                    )
                    return ImportStaff(staff: staff, measures: [measure])
                })
            }
            return ImportSystem(pageIndex: pageIndex, yRange: top ... 700, parts: parts)
        }

        private func shape(_ system: ImportSystem) -> [Int] {
            system.parts.map(\.staves.count)
        }

        private func bottoms(_ system: ImportSystem) -> [CGFloat] {
            system.parts.flatMap(\.staves).map { $0.staff.yLines.first ?? 0 }
        }

        @Test func aSystemSplitFinerIsRegroupedToTheReference() {
            let missed = system([1, 1, 1, 1])
            let regrouped = PDFImporter.regroupedToReference(missed, reference: system([1, 2, 1]))
            #expect(shape(regrouped) == [1, 2, 1])
            #expect(bottoms(regrouped) == bottoms(missed))
        }

        @Test func aSystemGroupedCoarserIsLeftAlone() {
            let regrouped = PDFImporter.regroupedToReference(system([1, 2, 1]), reference: system([1, 1, 1, 1]))
            #expect(shape(regrouped) == [1, 2, 1])
        }

        @Test func aSystemWhoseBoundariesDifferIsLeftAlone() {
            let regrouped = PDFImporter.regroupedToReference(system([1, 2, 1]), reference: system([2, 2]))
            #expect(shape(regrouped) == [1, 2, 1])
        }

        @Test func aSystemWithFewerStavesIsLeftAlone() {
            let regrouped = PDFImporter.regroupedToReference(system([1, 1, 1]), reference: system([1, 2, 1]))
            #expect(shape(regrouped) == [1, 1, 1])
        }

        /// Without the regrouping the page that missed the brace gives the piano's lower staff nothing and drops the
        /// bottom staff, so those two come out a measure short.
        @Test func everyStaffGetsTheMissedPagesMeasure() {
            let score = PDFImporter.assembleScore(
                firstPageSize: nil, documentAttributes: nil,
                systems: [system([1, 2, 1], pageIndex: 0), system([1, 1, 1, 1], pageIndex: 1)],
                texts: [], classified: [], paths: [], options: PDFImportOptions(),
            )
            #expect(score.parts.map(\.staves.count) == [1, 2, 1])
            #expect(score.parts.flatMap { $0.staves.map(\.measures.count) } == [2, 2, 2, 2])
        }
    }
#endif
