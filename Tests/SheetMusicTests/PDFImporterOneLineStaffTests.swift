#if SHEET_MUSIC_HAS_APPLE_PLATFORM_TEST_SUPPORT
    import CoreGraphics
    import Foundation
    import SheetMusicCore
    @testable import SheetMusicPDF
    import Testing

    /// A one-line percussion staff is found from its line, laid out as a staff centred on it, and reads a drum on the
    /// line as drumset line 0.
    @Suite("PDF import one-line staves")
    struct PDFImporterOneLineStaffTests {
        /// A five-line staff 10pt apart from x 50 to 500, and a lone line at y 40, six spaces below its bottom line.
        private static let staffLines: [CGFloat] = [100, 110, 120, 130, 140]

        private static func horizontals(at ys: [CGFloat], xRange: ClosedRange<CGFloat>) -> [PathSegment] {
            ys.map {
                PathSegment(
                    kind: .horizontal,
                    rect: CGRect(x: xRange.lowerBound, y: $0, width: xRange.upperBound - xRange.lowerBound, height: 0),
                    lineWidth: 0.5,
                    pageIndex: 0,
                )
            }
        }

        private static func glyph(_ semantic: SMuFLSemantic, x: CGFloat, y: CGFloat) -> ClassifiedGlyph {
            ClassifiedGlyph(
                geometry: GlyphGeometry(origin: CGPoint(x: x, y: y), advance: 10, pageIndex: 0, fontSize: 40),
                semantic: semantic,
            )
        }

        private static func staves(
            line y: CGFloat, from x: ClosedRange<CGFloat> = 50 ... 500, clef: Bool = true, clefAt: CGFloat = 9,
        ) -> [SheetMusicPDF.Staff] {
            let paths = horizontals(at: staffLines, xRange: 50 ... 500) + horizontals(at: [y], xRange: x)
            let glyphs = clef ? [glyph(.clefPercussion, x: x.lowerBound + clefAt, y: y)] : []
            return PDFImporter.detectStaves(paths: paths, classified: glyphs, pageIndex: 0)
        }

        @Test func aLoneLineAPercussionClefOpensIsAStaff() {
            let oneLine = Self.staves(line: 40).filter { $0.drawnLineCount == 1 }
            #expect(oneLine.map(\.yLines) == [[20, 30, 40, 50, 60]])
            #expect(oneLine.first?.xRange == 50 ... 500)
        }

        @Test func aLoneLineWithoutAClefIsNotAStaff() {
            #expect(Self.staves(line: 40, clef: false).count == 1)
        }

        /// The clef stands six spaces into the line, where a mid-system clef change would, not where a staff opens.
        @Test func aLineWhoseClefIsFarFromItsStartIsNotAStaff() {
            #expect(Self.staves(line: 40, clefAt: 60).count == 1)
        }

        /// It starts ten spaces into the system: a line drawn across part of it, as a volta's or a frame's is.
        @Test func aLineThatDoesNotSpanItsSystemIsNotAStaff() {
            #expect(Self.staves(line: 40, from: 150 ... 500).count == 1)
        }

        /// Two and a half spaces below the staff, where its own one-line neighbour could not stand.
        @Test func aLineCloseToAStaffIsNotAStaff() {
            #expect(Self.staves(line: 75).count == 1)
        }

        /// The line count reaches the staff's measures, where its drums are read.
        @Test func aOneLineStaffsMeasuresKnowItHasOneLine() {
            let systems = PDFImporter.layoutSystems(
                staves: Self.staves(line: 40), paths: [], classified: [], pageIndex: 0,
            )
            let measures = systems.flatMap { $0.parts.flatMap(\.staves) }.flatMap(\.measures)
            let counts = Dictionary(grouping: measures) { $0.staffYLines.min() ?? 0 }
                .mapValues { Set($0.map(\.staffDrawnLineCount)) }
            #expect(counts == [20: [1], 100: [5]])
        }

        private static func drum(drawnLines: Int) -> Int? {
            let measure = ImportMeasure(
                xRange: 50 ... 300, glyphs: [glyph(.noteheadBlack, x: 100, y: 40)], leadingBarline: nil,
                trailingBarline: nil, staffYLines: [20, 30, 40, 50, 60], staffDrawnLineCount: drawnLines,
            )
            return PDFImporter.decodePitches(
                measure: measure,
                activeClef: Clef(concertClefType: "PERCUSSION"),
                activeKey: KeySignature(concertKey: 0),
            ).first?.midi
        }

        /// On a one-line staff the drum on the line is drumset line 0, a round head there the high tom; on a
        /// five-line staff the same spot is its middle line, the snare.
        @Test func aDrumOnTheLineReadsAsTheTopLine() {
            #expect(Self.drum(drawnLines: 1) == 50)
            #expect(Self.drum(drawnLines: 5) == 38)
        }
    }
#endif
