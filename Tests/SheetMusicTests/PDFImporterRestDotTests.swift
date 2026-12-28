#if SHEET_MUSIC_HAS_APPLE_PLATFORM_TEST_SUPPORT
    import CoreGraphics
    import Foundation
    @testable import SheetMusicCore
    @testable import SheetMusicPDF
    import Testing

    /// A rest takes the augmentation dot drawn after it: 1.25–2.0 staff spaces right of the rest glyph's origin and
    /// 0.25–0.5 above it, where MuseScore puts it (`PDFImporter.restDuration`).
    @Suite("PDF import rest dots")
    struct PDFImporterRestDotTests {
        /// Staff lines 5pt apart, so one staff space is 5pt.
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

        private static func restValue(_ glyphs: [ClassifiedGlyph]) -> NoteDuration? {
            let rhythm = PDFImporter.decodeRhythm(measure: measure(glyphs), decoded: [], paths: [])
            return rhythm.first { $0.isRest }?.chord.duration
        }

        @Test func theDotAfterARestDotsIt() {
            let read = Self.restValue([
                Self.glyph(.rest(.eighth), x: 100, y: 505), Self.glyph(.augmentationDot, x: 107.5, y: 507.5),
            ])
            #expect(read == NoteDuration.eighth.dotted(1))
        }

        /// Three spaces across is a later note's dot.
        @Test func aDotFartherRightIsNotTheRests() {
            let read = Self.restValue([
                Self.glyph(.rest(.eighth), x: 100, y: 505), Self.glyph(.augmentationDot, x: 115, y: 507.5),
            ])
            #expect(read == .eighth)
        }

        /// A dot below the rest's origin is a lower voice's.
        @Test func aDotBelowTheRestIsNotTheRests() {
            let read = Self.restValue([
                Self.glyph(.rest(.eighth), x: 100, y: 505), Self.glyph(.augmentationDot, x: 107.5, y: 500),
            ])
            #expect(read == .eighth)
        }

        /// The dot sits where both the note's own dot and the rest's would; the note keeps it.
        @Test func aDotANoteOwnsStaysTheNotes() {
            let head = Self.glyph(.noteheadBlack, x: 100, y: 500)
            let glyphs = [
                Self.glyph(.rest(.eighth), x: 98, y: 497.5), head, Self.glyph(.augmentationDot, x: 105, y: 500),
            ]
            let pitch = PDFImporter.DecodedPitch(midi: 71, tpc: 14, noteheadX: 100, noteheadY: 500, glyph: head)
            let stem = PathSegment(
                kind: .vertical, rect: CGRect(x: 100, y: 500, width: 0, height: 30), lineWidth: 0.5, pageIndex: 0,
            )
            let rhythm = PDFImporter.decodeRhythm(measure: Self.measure(glyphs), decoded: [pitch], paths: [stem])
            #expect(rhythm.first { $0.isRest }?.chord.duration == .eighth)
            #expect(rhythm.first { !$0.isRest }?.chord.duration == NoteDuration.quarter.dotted(1))
        }
    }
#endif
