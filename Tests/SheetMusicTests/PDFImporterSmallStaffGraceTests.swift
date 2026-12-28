#if SHEET_MUSIC_HAS_APPLE_PLATFORM_TEST_SUPPORT
    import CoreGraphics
    import SheetMusicCore
    @testable import SheetMusicPDF
    import Testing

    /// A staff drawn small keeps its notes: its noteheads are measured against its own full size, not the page's.
    @Suite("PDF import small-staff graces")
    struct PDFImporterSmallStaffGraceTests {
        private static let lines: [CGFloat] = [100, 110, 120, 130, 140]

        private static func head(x: CGFloat, size: CGFloat) -> ClassifiedGlyph {
            ClassifiedGlyph(
                geometry: GlyphGeometry(
                    origin: CGPoint(x: x, y: 120), advance: 10, renderedSize: size, pageIndex: 0, fontSize: 40,
                ),
                semantic: .noteheadBlack,
            )
        }

        private static func staff(sizes: [CGFloat]) -> ImportStaff {
            let heads = sizes.enumerated().map { head(x: 100 + 100 * CGFloat($0.offset), size: $0.element) }
            let measure = ImportMeasure(
                xRange: 50 ... 550, glyphs: heads, leadingBarline: nil, trailingBarline: nil, staffYLines: lines,
            )
            let staff = SheetMusicPDF.Staff(pageIndex: 0, yLines: lines, xRange: 50 ... 550, barlineCandidates: [])
            return ImportStaff(staff: staff, measures: [measure])
        }

        /// MuseScore's small staff: every glyph at 70%.
        @Test func aSmallStaffMeasuresAgainstItsOwnNoteheads() {
            let threshold = PDFImporter.staffGraceSizeThreshold(16, for: Self.staff(sizes: [13, 13, 13]))
            #expect(abs(threshold - 13 * PDFImporter.graceSizeRatio) < 0.001)
        }

        /// A full staff with a grace note keeps the page's threshold, so the grace note stays one.
        @Test func aFullStaffKeepsThePagesThreshold() {
            #expect(PDFImporter.staffGraceSizeThreshold(16, for: Self.staff(sizes: [19, 13, 19])) == 16)
        }

        @Test func aStaffWithoutNoteheadsKeepsThePagesThreshold() {
            #expect(PDFImporter.staffGraceSizeThreshold(16, for: Self.staff(sizes: [])) == 16)
        }

        /// Against the page's threshold every notehead of the small staff would be a grace note, and none a note.
        @Test func aSmallStaffsNotesAreRead() {
            let system = ImportSystem(
                pageIndex: 0, yRange: 100 ... 140, parts: [ImportPart(staves: [Self.staff(sizes: [13, 13, 13])])],
            )
            let score = PDFImporter.assembleScore(
                firstPageSize: nil, documentAttributes: nil, systems: [system], texts: [], classified: [], paths: [],
                graceSizeThreshold: 16, options: PDFImportOptions(),
            )
            let elements = score.parts.first?.staves.first?.measures.first?.voices.flatMap(\.elements.values) ?? []
            let notes = elements.reduce(0) { count, element in
                guard case let .chord(chord) = element else { return count }
                return count + chord.notes.count
            }
            #expect(notes == 3)
        }
    }
#endif
