#if SHEET_MUSIC_HAS_APPLE_PLATFORM_TEST_SUPPORT
    import CoreGraphics
    import SheetMusicCore
    @testable import SheetMusicPDF
    import Testing

    /// The bass clef drawn with an "8" is read at its plain bass-clef pitch in a score that writes a guitar with the
    /// octave-down treble clef, and keeps its octave elsewhere unless the register tests say otherwise.
    @Suite("PDF import F8va slots")
    struct PDFImporterF8vaSlotTests {
        /// One single-staff part per entry, top to bottom, each opening with the clef given and holding no notes.
        private static func system(_ clefs: [SMuFLSemantic], pageIndex: Int) -> ImportSystem {
            let parts = clefs.indices.map { index in
                let top = 700 - 60 * CGFloat(index)
                let lines = (0 ..< 5).map { top - 40 + 10 * CGFloat($0) }
                let staff = SheetMusicPDF.Staff(
                    pageIndex: pageIndex, yLines: lines, xRange: 50 ... 550, barlineCandidates: [],
                )
                let clef = ClassifiedGlyph(
                    geometry: GlyphGeometry(
                        origin: CGPoint(x: 55, y: top - 30), advance: 20, renderedSize: 28, pageIndex: pageIndex,
                        fontSize: 0,
                    ),
                    semantic: clefs[index],
                )
                let measure = ImportMeasure(
                    xRange: 50 ... 550, glyphs: [clef], leadingBarline: nil, trailingBarline: nil, staffYLines: lines,
                )
                return ImportPart(staves: [ImportStaff(staff: staff, measures: [measure])])
            }
            let bottom = 700 - 60 * CGFloat(clefs.count - 1) - 40
            return ImportSystem(pageIndex: pageIndex, yRange: bottom ... 700, parts: parts)
        }

        private static func overrides(_ clefsBySystem: [[SMuFLSemantic]]) -> [Int: String] {
            let systems = clefsBySystem.enumerated().map { system($1, pageIndex: $0) }
            let mappings = systems.map { Array($0.parts.indices) }
            return PDFImporter.resolveF8vaSlots(
                systems: systems, shape: PDFImporter.partShape(from: systems[0]), mappings: mappings,
            ).mapValues(\.concertClefType)
        }

        @Test func aGuitarClefBesideItMakesTheBassClefWithAnEightPlainF() {
            let found = Self.overrides(Array(repeating: [.clefG, .clefG8vb, .clefF8va], count: 2))
            #expect(found == [2: "F"])
        }

        @Test func withoutAGuitarClefTheBassClefWithAnEightKeepsItsOctave() {
            let found = Self.overrides(Array(repeating: [.clefG, .clefG, .clefF8va], count: 2))
            #expect(found.isEmpty)
        }

        /// A plain treble clef the detector took for the octave-down one in one system of three is no guitar.
        @Test func oneSystemReadingTheGuitarClefIsNotEnough() {
            let found = Self.overrides([
                [.clefG, .clefG, .clefF8va], [.clefG, .clefG8vb, .clefF8va], [.clefG, .clefG, .clefF8va],
            ])
            #expect(found.isEmpty)
        }
    }
#endif
