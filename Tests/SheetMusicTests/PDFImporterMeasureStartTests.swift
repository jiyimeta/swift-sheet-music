#if SHEET_MUSIC_HAS_APPLE_PLATFORM_TEST_SUPPORT
    import CoreGraphics
    import Foundation
    @testable import SheetMusicPDF
    import Testing

    /// Where a system's first measure starts, on the two scan artifacts that moved it: a time signature's strokes read
    /// as a barline, and staff lines that run on past the opening barline.
    struct PDFImporterMeasureStartTests {
        // MARK: - A time signature's strokes are not a barline

        /// Lines at 100…140 (space 10), so a vertical spanning them is a barline candidate.
        private static func staffPaths(verticalsAt xs: [CGFloat]) -> [PathSegment] {
            let lines = [100, 110, 120, 130, 140].map { (y: CGFloat) in
                PathSegment(
                    kind: .horizontal, rect: CGRect(x: 50, y: y, width: 450, height: 0), lineWidth: 0.5, pageIndex: 0,
                )
            }
            let verticals = xs.map {
                PathSegment(
                    kind: .vertical, rect: CGRect(x: $0, y: 100, width: 0, height: 40), lineWidth: 0.5, pageIndex: 0,
                )
            }
            return lines + verticals
        }

        private static func digit(_ value: Int, x: CGFloat, y: CGFloat) -> ClassifiedGlyph {
            ClassifiedGlyph(
                geometry: GlyphGeometry(origin: CGPoint(x: x, y: y), advance: 18, pageIndex: 0, fontSize: 40),
                semantic: .timeSignatureDigit(value),
            )
        }

        /// The upright strokes of a `4` over a `4`, joined into one staff-high vertical, as a scan gives them.
        @Test func aVerticalThroughATimeSignatureIsNoBarline() {
            let staves = PDFImporter.detectStaves(
                paths: Self.staffPaths(verticalsAt: [130, 300]),
                classified: [Self.digit(4, x: 120, y: 130), Self.digit(4, x: 120, y: 110)],
                pageIndex: 0,
            )
            #expect(staves.first?.barlineCandidates.map(\.rect.midX) == [300])
        }

        /// A barline standing just before the signature, as at a change of meter, stays.
        @Test func aBarlineBeforeATimeSignatureStays() {
            let staves = PDFImporter.detectStaves(
                paths: Self.staffPaths(verticalsAt: [115, 300]),
                classified: [Self.digit(4, x: 120, y: 130), Self.digit(4, x: 120, y: 110)],
                pageIndex: 0,
            )
            #expect(staves.first?.barlineCandidates.map(\.rect.midX).sorted() == [115, 300])
        }

        /// Another staff's signature does not take this staff's barline.
        @Test func aTimeSignatureOnAnotherStaffVetoesNothing() {
            let staves = PDFImporter.detectStaves(
                paths: Self.staffPaths(verticalsAt: [130, 300]),
                classified: [Self.digit(4, x: 120, y: 400), Self.digit(4, x: 120, y: 380)],
                pageIndex: 0,
            )
            #expect(staves.first?.barlineCandidates.map(\.rect.midX).sorted() == [130, 300])
        }

        // MARK: - Staff lines that run on past the opening barline

        /// Lines 5pt apart around `yMid`, barline candidates at `barlineXs`.
        private static func staff(yMid: CGFloat, from left: CGFloat, barlineXs: [CGFloat]) -> Staff {
            let yLines = (-2 ... 2).map { yMid + CGFloat($0) * 5 }
            let bars = barlineXs.map {
                PathSegment(
                    kind: .vertical, rect: CGRect(x: $0, y: yMid - 10, width: 0, height: 20), lineWidth: 0.5,
                    pageIndex: 0,
                )
            }
            return Staff(pageIndex: 0, yLines: yLines, xRange: left ... 550, barlineCandidates: bars)
        }

        private static func glyph(_ semantic: SMuFLSemantic, x: CGFloat, y: CGFloat) -> ClassifiedGlyph {
            ClassifiedGlyph(
                geometry: GlyphGeometry(origin: CGPoint(x: x, y: y), advance: 5, pageIndex: 0, fontSize: 20),
                semantic: semantic,
            )
        }

        /// The upper staff's lines run 50pt past the opening barline at 100, the lower one's 10pt.
        private static func measures(extra: [ClassifiedGlyph] = [], clefX: CGFloat = 110) -> [[ImportMeasure]] {
            let upper = staff(yMid: 700, from: 50, barlineXs: [100, 300, 550])
            let lower = staff(yMid: 660, from: 90, barlineXs: [100, 300, 550])
            var glyphs = extra
            for y: CGFloat in [700, 660] {
                glyphs += [
                    glyph(.clefG, x: clefX, y: y), glyph(.noteheadBlack, x: 200, y: y),
                    glyph(.noteheadBlack, x: 400, y: y),
                ]
            }
            let systems = PDFImporter.layoutSystems(
                staves: [upper, lower], paths: [], classified: glyphs, pageIndex: 0,
            )
            return systems.flatMap { $0.parts.flatMap(\.staves) }.map(\.measures)
        }

        @Test func staffLinesPastTheOpeningBarlineAddNoMeasure() {
            let staves = Self.measures()
            #expect(staves.map(\.count) == [2, 2])
            #expect(staves.first?.first?.glyphs.contains { $0.semantic == .noteheadBlack } == true)
        }

        /// A note before the first barline means that barline closes a measure: nothing is cut.
        @Test func aNoteBeforeTheFirstBarlineKeepsItsMeasure() {
            let early = Self.glyph(.noteheadBlack, x: 70, y: 700)
            let staves = Self.measures(extra: [early])
            #expect(staves.first?.first?.glyphs.contains { $0.geometry.origin.x == 70 } == true)
        }

        /// So does a clef before it — a staff whose first measure has no notehead or rest to show.
        @Test func aClefBeforeTheFirstBarlineKeepsItsMeasure() {
            let staves = Self.measures(clefX: 60)
            #expect(staves.first?.first?.glyphs.contains { $0.semantic == .clefG } == true)
            #expect(staves.first?.count == 3)
        }
    }
#endif
