#if SHEET_MUSIC_HAS_APPLE_PLATFORM_TEST_SUPPORT
    import CoreGraphics
    import Foundation
    @testable import SheetMusicCore
    @testable import SheetMusicPDF
    import Testing

    /// A raster vertical ending inside a beam is a stem, so the notehead may sit farther from its other end than the
    /// 0.5 sp gate allows a bare vertical. Measured off `SHINY_DAYS_long`'s drum staff (sp 4.3, raster): the second
    /// sixteenth of a beamed pair, its head 3.0 pt (0.70 sp) from where its stem starts.
    struct PDFImporterBeamedStemHeadTests {
        static let spatium: CGFloat = 4.3
        static let lines: [CGFloat] = [468, 473, 477, 481, 486]

        static func notehead(y: CGFloat) -> ClassifiedGlyph {
            ClassifiedGlyph(
                geometry: GlyphGeometry(
                    origin: CGPoint(x: 352.9, y: y), advance: spatium * 1.2,
                    renderedSize: spatium * 4, pageIndex: 0, fontSize: 0,
                ),
                semantic: .noteheadBlack,
            )
        }

        static let stem = PathSegment(
            kind: .vertical, rect: CGRect(x: 358.6, y: 485.0, width: 0, height: 12.5),
            lineWidth: 0.7, pageIndex: 0, quad: nil, detectedFromRaster: true,
        )

        static func beam(bottom: CGFloat, top: CGFloat) -> PathSegment {
            PathSegment(
                kind: .beam, rect: CGRect(x: 342.2, y: bottom, width: 16.6, height: top - bottom),
                lineWidth: 0, pageIndex: 0,
                quad: BeamQuad(
                    xRange: 342.2 ... 358.8, topSlope: 0, topIntercept: top, botSlope: 0, botIntercept: bottom,
                    pageIndex: 0,
                ),
            )
        }

        static let beams = [beam(bottom: 495.6, top: 497.5), beam(bottom: 492.2, top: 494.4)]

        static func isStem(headY: CGFloat, beams: [PathSegment]) -> Bool {
            let head = notehead(y: headY)
            let measure = ImportMeasure(xRange: 299 ... 552, glyphs: [head], staffYLines: lines)
            return PDFImporter.isStem(in: measure, stem, noteheads: [head], spatium: spatium, beams: beams)
        }

        @Test func aBeamedStemReachesAHeadPastTheBareGate() {
            let found = Self.isStem(headY: 482, beams: Self.beams)
            #expect(found)
        }

        @Test func withoutTheBeamTheGateIsUnchanged() {
            let found = Self.isStem(headY: 482, beams: [])
            #expect(!found)
        }

        @Test func aBeamedStemStillRefusesAHeadOverASpaceAway() {
            let found = Self.isStem(headY: 485 - 1.1 * Self.spatium, beams: Self.beams)
            #expect(!found)
        }
    }
#endif
