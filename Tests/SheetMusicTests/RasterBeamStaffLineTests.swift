#if SHEET_MUSIC_HAS_APPLE_PLATFORM_TEST_SUPPORT
    import CoreGraphics
    import Foundation
    @testable import SheetMusicPDF
    import Testing

    /// A beam that crosses a staff line picks the line up on each edge where it passes it (`staffLineFreeFit`).
    struct RasterBeamStaffLineTests {
        static let spacing = 12.0

        /// A staff line two rows thick, rows 100 and 101, across the page.
        static let line = RasterPage.StaffLineBand(x0: 20, x1: 379, rows: 100 ... 101)

        static func beams(_ bmp: GrayBitmap, staffLines: [RasterPage.StaffLineBand]) -> [PathSegment] {
            RasterPage.beamSegments(
                RasterPage.binarize(bmp), spacingPx: spacing,
                transform: RasterBeamTests.transform(bmp), pageIndex: 0, staffLines: staffLines,
            )
        }

        /// A 6-row beam (half a staff space at 12 px) falling from row 90 to row 104 across the line. Its top edge
        /// passes the line where it sits at row 102 and its bottom edge where it ends at row 99: in both stretches the
        /// line joins the beam's run and moves that edge 2 px out, past the 1.44 px straightness gate, over about 14
        /// columns each — 14% of the beam, more than the trimmed refit may drop.
        static func beamAcrossTheLine() -> GrayBitmap {
            var bmp = RasterBeamTests.page()
            RasterTestBitmaps.hLine(&bmp, y: 100, x0: 20, x1: 380, thickness: 2)
            RasterBeamTests.slopedBeam(&bmp, x0: 60, x1: 260, y0: 90, dy: 14, thickness: 6)
            return bmp
        }

        @Test func aBeamCrossingAStaffLineIsFoundOnceTheLineIsKnown() {
            let segs = Self.beams(Self.beamAcrossTheLine(), staffLines: [Self.line])
            #expect(segs.count == 1)
            #expect(abs(Double(segs.first?.quad?.topSlope ?? 0) - -0.07) < 0.02)
            #expect(abs(Double(segs.first?.rect.minX ?? 0) - 60 * 72 / 300) < 1)
            #expect(abs(Double(segs.first?.rect.maxX ?? 0) - 260 * 72 / 300) < 1)
        }

        /// The control: the same ink, with no staff line handed to the beam pass, is what the straightness gate
        /// rejected before.
        @Test func withoutTheStaffLineTheSameBeamIsRejected() {
            #expect(Self.beams(Self.beamAcrossTheLine(), staffLines: []).isEmpty)
        }

        /// The wiring: `analyze` hands the staff lines it found to the beam pass. A staff of two-row lines, 12 px
        /// apart, with the same falling beam across its middle line — and across the line above at its start. The
        /// lines sit on rows divisible by 4 because the skew estimator samples every fourth row; off them, it sees
        /// only the beam and "deskews" the page by the beam's slope.
        @Test func analyzeHandsItsStaffLinesToTheBeamPass() {
            var bmp = RasterTestBitmaps.blank(widthPx: 1200, heightPx: 400, dpi: 300)
            for i in 0 ..< 5 {
                RasterTestBitmaps.hLine(&bmp, y: 148 + 12 * i, x0: 60, x1: 1140, thickness: 2)
            }
            RasterBeamTests.slopedBeam(&bmp, x0: 400, x1: 600, y0: 162, dy: 14, thickness: 6)
            let analysis = RasterPage.analyze(bmp, pageIndex: 0)
            #expect(analysis.deskewDegrees == 0)
            #expect(analysis.paths.count(where: { $0.kind == .beam }) == 1)
        }

        /// Each edge, fitted on its own columns, is straight, but the band the two describe is 10 px thick where a
        /// beam is 6: the top was fitted on the left half and the bottom on the right half, and no beam has that
        /// band.
        @Test func edgesThatDescribeNoBeamThicknessAreRejected() {
            let interval = (0 ..< 40).map { x in
                x < 20
                    ? RasterPage.BeamColumn(x: x, y0: 95, y1: 101, levels: 1)
                    : RasterPage.BeamColumn(x: x, y0: 100, y1: 104, levels: 1)
            }
            let band = RasterPage.StaffLineBand(x0: 0, x1: 39, rows: 100 ... 101)
            let fit = RasterPage.staffLineFreeFit(
                for: interval,
                tops: interval.map { (Double($0.x), Double($0.y0)) },
                bottoms: interval.map { (Double($0.x), Double($0.y1 + 1)) },
                staffLines: [band], spacingPx: Self.spacing,
            )
            #expect(fit == nil)
        }

        /// The edges left once the line's columns are out are trimmed like `bandFit`'s: a falling beam across the line
        /// whose first column, at the stem, sits 3 px above the rest of its top edge, against a 1.44 px gate.
        @Test func oneColumnOffTheEdgeAtTheStemIsTrimmed() {
            let interval = (0 ..< 100).map { x in
                let top = 90 + Int((0.14 * Double(x)).rounded())
                return RasterPage.BeamColumn(x: x, y0: x == 0 ? top - 3 : top, y1: top + 5, levels: 1)
            }
            let fit = RasterPage.staffLineFreeFit(
                for: interval,
                tops: interval.map { (Double($0.x), Double($0.y0)) },
                bottoms: interval.map { (Double($0.x), Double($0.y1 + 1)) },
                staffLines: [RasterPage.StaffLineBand(x0: 0, x1: 99, rows: 100 ... 101)], spacingPx: Self.spacing,
            )
            #expect(fit != nil)
            #expect(abs((fit?.top.y(at: 0) ?? 0) - 90) < 1)
        }

        /// The band is the LINE's rows, not the blob's box: a row of foreign ink merged above or below the line is
        /// narrower than the line and stays out.
        @Test func theBandIsTheLineCoreNotTheBlobBox() {
            let blob = RasterPage.LineBlob(
                x0: 20, x1: 319, yTop: 99, yBottom: 102,
                rowWidths: [40, 300, 300, 40],
                rowX0: [100, 20, 20, 100], rowX1: [139, 319, 319, 139],
            )
            let band = RasterPage.staffLineBand(from: blob, spacingPx: Self.spacing)
            #expect(band.rows == 100 ... 101)
            #expect(band.x0 == 20)
            #expect(band.x1 == 319)
        }
    }
#endif
