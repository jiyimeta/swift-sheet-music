#if SHEET_MUSIC_HAS_APPLE_PLATFORM_TEST_SUPPORT
    import CoreGraphics
    import Foundation
    @testable import SheetMusicCore
    @testable import SheetMusicPDF
    import Testing

    /// A chord takes the dot column drawn right of any of its noteheads, one dot per column
    /// (`PDFImporter.applyDots`).
    @Suite("PDF import chord dots")
    struct PDFImporterChordDotTests {
        /// Staff lines 5pt apart, so one staff space is 5pt; a notehead advances 5pt.
        private static func measure(_ glyphs: [ClassifiedGlyph]) -> ImportMeasure {
            ImportMeasure(
                xRange: 50 ... 550, glyphs: glyphs, leadingBarline: nil, trailingBarline: nil,
                staffYLines: [490, 495, 500, 505, 510],
            )
        }

        private static func glyph(_ semantic: SMuFLSemantic, x: CGFloat, y: CGFloat) -> ClassifiedGlyph {
            ClassifiedGlyph(
                geometry: GlyphGeometry(origin: CGPoint(x: x, y: y), advance: 5, pageIndex: 0, fontSize: 20),
                semantic: semantic,
            )
        }

        /// The duration read for the one stem-up chord whose heads are `heads` (x, y, midi), with `dots` after it.
        private static func chordValue(heads: [(CGFloat, CGFloat, Int)], dots: [(CGFloat, CGFloat)]) -> NoteDuration? {
            let headGlyphs = heads.map { glyph(.noteheadBlack, x: $0.0, y: $0.1) }
            let pitches = zip(heads, headGlyphs).map { head, g in
                PDFImporter.DecodedPitch(midi: head.2, tpc: 14, noteheadX: head.0, noteheadY: head.1, glyph: g)
            }
            let stem = PathSegment(
                kind: .vertical, rect: CGRect(x: 105, y: 495, width: 0, height: 30), lineWidth: 0.5, pageIndex: 0,
            )
            let glyphs = headGlyphs + dots.map { glyph(.augmentationDot, x: $0.0, y: $0.1) }
            let rhythm = PDFImporter.decodeRhythm(measure: measure(glyphs), decoded: pitches, paths: [stem])
            return rhythm.first { !$0.isRest }?.chord.duration
        }

        /// `mimicopy`: a four-note chord holding a second puts its A across the stem, and the dot column follows that
        /// head, 1.8 advances from the lead's. One column of four dots is one dot.
        @Test func aChordWithASecondTakesTheDotsRightOfItsDisplacedHead() {
            let read = Self.chordValue(
                heads: [(100, 495, 67), (105, 497.5, 69), (100, 500, 71), (100, 505, 74)],
                dots: [(109, 492.5), (109, 497.5), (109, 502.5), (109, 507.5)],
            )
            #expect(read == NoteDuration.quarter.dotted(1))
        }

        /// `Problem`: the head one column right sits a step BELOW the lead, so it is another voice's, not this
        /// chord's second, and the dot after it is that voice's.
        @Test func aHeadOneColumnRightButBelowKeepsItsDotToItself() {
            let read = Self.chordValue(heads: [(100, 500, 71), (105, 497.5, 69)], dots: [(109.5, 497.5)])
            #expect(read == .quarter)
        }

        /// Two columns half a staff space apart are a double dot.
        @Test func twoColumnsAreADoubleDot() {
            let read = Self.chordValue(heads: [(100, 500, 71)], dots: [(104.5, 502.5), (106.5, 502.5)])
            #expect(read == NoteDuration.quarter.dotted(2))
        }
    }
#endif
