#if SHEET_MUSIC_HAS_APPLE_PLATFORM_TEST_SUPPORT
    import CoreGraphics
    import Foundation
    @testable import SheetMusicPDF
    import Testing

    struct PDFImporterStaffLinesTests {
        @Test func detectsFiveEvenlySpacedLinesAsStaff() {
            let paths = horizontals(at: [100, 110, 120, 130, 140], xRange: 50 ... 500)
            let staves = PDFImporter.detectStaves(paths: paths, classified: [], pageIndex: 0)
            #expect(staves.count == 1)
            #expect(staves.first?.yLines.count == 5)
            #expect(staves.first?.xRange == 50 ... 500)
        }

        /// A row of ledger lines one space below a staff, bridged into one 105pt run as the raster front-end does, is
        /// evenly spaced with the staff's lines and comes first in the walk. It is not a staff line: the staff keeps
        /// its own five.
        @Test func aBridgedRowOfLedgerLinesIsNotAStaffLine() {
            let lines = horizontals(at: [100, 110, 120, 130, 140], xRange: 50 ... 500)
            let ledgerRow = horizontals(at: [90], xRange: 120 ... 225)
            let staves = PDFImporter.detectStaves(paths: ledgerRow + lines, classified: [], pageIndex: 0)
            #expect(staves.count == 1)
            #expect(staves.first?.yLines == [100, 110, 120, 130, 140])
        }

        /// …and one bridged through three measures, past half the staff's width, as under `Radioactive20190128`'s
        /// bass staff: both windows are staves, and the staff drops the shorter end.
        @Test func aLedgerRowOverHalfTheStaffStillGivesWayToTheStaffsOwnLine() {
            let lines = horizontals(at: [100, 110, 120, 130, 140], xRange: 50 ... 500)
            let ledgerRow = horizontals(at: [90], xRange: 120 ... 420)
            let staves = PDFImporter.detectStaves(paths: ledgerRow + lines, classified: [], pageIndex: 0)
            #expect(staves.count == 1)
            #expect(staves.first?.yLines == [100, 110, 120, 130, 140])
        }

        /// The same row on the other side of the staff, where the walk meets the staff first, is dropped the same way.
        @Test func aLedgerRowOnTheFarSideIsDroppedToo() {
            let lines = horizontals(at: [100, 110, 120, 130, 140], xRange: 50 ... 500)
            let ledgerRow = horizontals(at: [150], xRange: 120 ... 420)
            let staves = PDFImporter.detectStaves(paths: lines + ledgerRow, classified: [], pageIndex: 0)
            #expect(staves.count == 1)
            #expect(staves.first?.yLines == [100, 110, 120, 130, 140])
        }

        /// A 100pt segment 1.7pt above a staff's fourth line, within the merge tolerance — the flat top of a slur the
        /// raster front-end emitted on `Love Again(download)` — joins that line's cluster. It does not move the line:
        /// averaged plainly it would, by 0.85pt against a 4.7pt spacing, and the staff would fail the evenness gate.
        @Test func aShortSegmentBesideALineDoesNotMoveIt() {
            let ys: [CGFloat] = [100, 104.7, 109.4, 114.1, 118.8]
            let lines = horizontals(at: ys, xRange: 50 ... 500)
            let slurTop = horizontals(at: [115.8], xRange: 200 ... 300)
            let staves = PDFImporter.detectStaves(paths: lines + slurTop, classified: [], pageIndex: 0)
            #expect(staves.count == 1)
            let fourth = staves.first?.yLines.sorted()[3] ?? 0
            #expect(abs(fourth - 114.1) < 0.5)
        }

        /// One line carried 11pt further left than the other four — the middle line of `365日`'s first system on the
        /// clean raster — does not move where the staff starts: that 11pt would otherwise become a measure of its own.
        @Test func oneLineReachingFurtherDoesNotMoveTheStaffEdge() {
            let ys: [CGFloat] = [100, 110, 120, 130, 140]
            let lines = horizontals(at: [100, 110, 130, 140], xRange: 58 ... 552)
                + horizontals(at: [120], xRange: 47 ... 552)
            let staves = PDFImporter.detectStaves(paths: lines, classified: [], pageIndex: 0)
            #expect(staves.count == 1)
            #expect(staves.first?.yLines.sorted() == ys)
            #expect(abs((staves.first?.xRange.lowerBound ?? 0) - 58) < 0.5)
        }

        @Test func ignoresFourLineBand() {
            let paths = horizontals(at: [100, 110, 120, 130], xRange: 50 ... 500)
            let staves = PDFImporter.detectStaves(paths: paths, classified: [], pageIndex: 0)
            #expect(staves.isEmpty)
        }

        @Test func detectsStaff5LinesGlyphPath() {
            let glyph = ClassifiedGlyph(
                geometry: GlyphGeometry(
                    origin: CGPoint(x: 50, y: 100), advance: 450,
                    pageIndex: 0, fontSize: 24,
                ),
                semantic: .staff5Lines,
            )
            let staves = PDFImporter.detectStaves(paths: [], classified: [glyph], pageIndex: 0)
            #expect(staves.count == 1)
            #expect(staves.first?.yLines.count == 5)
            // lineSpacing = fontSize / 4 = 6, midline = 100 -> [88,94,100,106,112]
            #expect(staves.first?.yLines == [88, 94, 100, 106, 112])
            #expect(staves.first?.xRange == 50 ... 500)
        }

        @Test func deduplicatesGlyphAndPathDetections() {
            let paths = horizontals(at: [100, 110, 120, 130, 140], xRange: 50 ... 500)
            let glyph = ClassifiedGlyph(
                geometry: GlyphGeometry(
                    origin: CGPoint(x: 50, y: 120), advance: 450,
                    pageIndex: 0, fontSize: 24,
                ),
                semantic: .staff5Lines,
            )
            let staves = PDFImporter.detectStaves(paths: paths, classified: [glyph], pageIndex: 0)
            #expect(staves.count == 1)
        }

        /// The treble clef's spine as the raster front-end assembles it from short slanted runs: as tall as the staff,
        /// but standing 0.88 sp above the bottom line and 1.06 sp over the top one. A raster barline must reach within
        /// half a space of both lines; the same geometry from a vector path keeps the one-space reach.
        @Test func aRasterVerticalOffTheOuterLinesIsNoBarline() {
            let lines = horizontals(at: [100, 110, 120, 130, 140], xRange: 50 ... 500)
            func vertical(raster: Bool, from y0: CGFloat, to y1: CGFloat) -> PathSegment {
                PathSegment(
                    kind: .vertical, rect: CGRect(x: 200, y: y0, width: 0, height: y1 - y0),
                    lineWidth: 0.5, pageIndex: 0, detectedFromRaster: raster,
                )
            }
            func candidates(_ v: PathSegment) -> Int? {
                let staves = PDFImporter.detectStaves(paths: lines + [v], classified: [], pageIndex: 0)
                return staves.first?.barlineCandidates.count
            }
            #expect(candidates(vertical(raster: true, from: 108.8, to: 150.6)) == 0)
            #expect(candidates(vertical(raster: false, from: 108.8, to: 150.6)) == 1)
            // A raster barline as the scans draw it: within 0.17 sp of both lines.
            #expect(candidates(vertical(raster: true, from: 98.3, to: 140.9)) == 1)
        }

        @Test func collectsBarlineCandidates() {
            var paths = horizontals(at: [100, 110, 120, 130, 140], xRange: 50 ... 500)
            paths.append(PathSegment(
                kind: .vertical,
                rect: CGRect(x: 200, y: 100, width: 0, height: 40),
                lineWidth: 0.5,
                pageIndex: 0,
            ))
            let staves = PDFImporter.detectStaves(paths: paths, classified: [], pageIndex: 0)
            #expect(staves.first?.barlineCandidates.count == 1)
        }
    }

    private func horizontals(at ys: [CGFloat], xRange: ClosedRange<CGFloat>) -> [PathSegment] {
        ys.map {
            PathSegment(
                kind: .horizontal,
                rect: CGRect(
                    x: xRange.lowerBound,
                    y: $0,
                    width: xRange.upperBound - xRange.lowerBound,
                    height: 0,
                ),
                lineWidth: 0.5,
                pageIndex: 0,
            )
        }
    }
#endif
