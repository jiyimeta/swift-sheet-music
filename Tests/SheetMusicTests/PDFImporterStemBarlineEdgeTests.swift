#if SHEET_MUSIC_HAS_APPLE_PLATFORM_TEST_SUPPORT
    import CoreGraphics
    import Foundation
    @testable import SheetMusicCore
    @testable import SheetMusicPDF
    import Testing

    /// `isStem` refuses a full-staff-height vertical at a measure's edge as that edge's barline, and "at the edge"
    /// is measured in staff spaces, so a small staff's last stem is not mistaken for its barline.
    struct PDFImporterStemBarlineEdgeTests {
        static let measureEnd: CGFloat = 200

        static func staffYLines(spatium: CGFloat) -> [CGFloat] {
            (0 ..< 5).map { 100 + CGFloat($0) * spatium }
        }

        static func notehead(x: CGFloat, y: CGFloat, spatium: CGFloat) -> ClassifiedGlyph {
            ClassifiedGlyph(
                geometry: GlyphGeometry(
                    origin: CGPoint(x: x, y: y), advance: spatium * 1.2,
                    renderedSize: spatium * 4, pageIndex: 0, fontSize: 0,
                ),
                semantic: .noteheadBlack,
            )
        }

        /// Whether a raster vertical `insetInSpaces` inside the measure's right edge, running from the bottom line
        /// to the top one with a notehead on the bottom line at its stem-up side, is taken for a stem.
        static func isStem(spatium: CGFloat, insetInSpaces: CGFloat) -> Bool {
            let lines = staffYLines(spatium: spatium)
            let x = measureEnd - insetInSpaces * spatium
            let head = notehead(x: x - 1.2 * spatium, y: lines[0], spatium: spatium)
            let vertical = PathSegment(
                kind: .vertical,
                rect: CGRect(x: x, y: lines[0] - 0.3, width: 0, height: lines[4] - lines[0] + 0.3),
                lineWidth: 0.7, pageIndex: 0, quad: nil, detectedFromRaster: true,
            )
            let measure = ImportMeasure(xRange: 0 ... measureEnd, glyphs: [head], staffYLines: lines)
            return PDFImporter.isStem(in: measure, vertical, noteheads: [head], spatium: spatium)
        }

        /// `Treasure_既存譜2`: on a 3.3 pt staff the last note's up-stem sat 3.7 pt (1.12 sp) inside the barline. A
        /// fixed 4 pt edge took it for the barline.
        ///
        /// Each verdict is bound to a `let` before `#expect` sees it: `#expect(Self.isStem(spatium:…))` expands to a
        /// `__checkFunctionCall` overload that discards the call's result ("result of call … is unused") and passes
        /// whatever the call returns.
        @Test func aSmallStaffsLastStemIsNotItsBarline() {
            let found = Self.isStem(spatium: 3.3, insetInSpaces: 3.7 / 3.3)
            #expect(found)
        }

        /// The barline itself, at the edge, is still refused on that staff — even with a notehead beside it.
        @Test func aSmallStaffsBarlineIsStillRefused() {
            let found = Self.isStem(spatium: 3.3, insetInSpaces: 0.06)
            #expect(!found)
        }

        /// At the 5 pt staff space the old 4 pt was set at, the edge is where it was: 3.9 pt in is still the
        /// barline's, 4.1 pt in is not.
        @Test func theEdgeIsUnchangedAtFivePoints() {
            let inside = Self.isStem(spatium: 5, insetInSpaces: 3.9 / 5)
            let outside = Self.isStem(spatium: 5, insetInSpaces: 4.1 / 5)
            #expect(!inside)
            #expect(outside)
        }
    }
#endif
