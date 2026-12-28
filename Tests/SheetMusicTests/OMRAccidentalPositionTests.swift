#if SHEET_MUSIC_HAS_APPLE_PLATFORM_TEST_SUPPORT
    import CoreGraphics
    import Foundation
    import SheetMusicCore
    @testable import SheetMusicPDF
    import Testing

    /// A rest or notehead on a likelier accidental's origin is dropped (`OMRAccidentalPosition`).
    struct OMRAccidentalPositionTests {
        /// A staff space of 4pt.
        static let space = 4.0

        static func scored(
            _ semantic: SMuFLSemantic, x: CGFloat, y: CGFloat, score: Double, page: Int = 0,
        ) -> OMRGlyphDetector.ScoredGlyph {
            OMRGlyphDetector.ScoredGlyph(
                glyph: ClassifiedGlyph(
                    geometry: GlyphGeometry(origin: CGPoint(x: x, y: y), advance: 8, pageIndex: page, fontSize: 0),
                    semantic: semantic,
                ),
                score: score,
            )
        }

        static func kept(_ glyphs: [OMRGlyphDetector.ScoredGlyph]) -> [SMuFLSemantic] {
            OMRAccidentalPosition.keepingAccidentals(glyphs, staffSpacingPt: space).map(\.glyph.semantic)
        }

        /// `スコア/Downloads/Monopoly.mscz`: a quarter rest at 0.32 on the first sharp (0.97) of a key change.
        @Test func aRestOnALikelierAccidentalGoes() {
            #expect(Self.kept([
                Self.scored(.rest(.quarter), x: 100, y: 512, score: 0.32),
                Self.scored(.accidentalSharp, x: 100.04, y: 512.02, score: 0.97),
                Self.scored(.accidentalSharp, x: 104.5, y: 506, score: 0.96),
            ]) == [.accidentalSharp, .accidentalSharp])
        }

        /// The key signature then reads: with the rest gone, nothing ends the leading region before the sharps.
        @Test func theKeyBehindTheDroppedRestReads() {
            // Bass staff, bottom line 500, 4pt between lines: the 3♯ ladder sits at half-steps 6, 3, 7.
            let lines: [CGFloat] = [500, 504, 508, 512, 516]
            let detected = [
                Self.scored(.clefF, x: 90, y: 512, score: 0.9),
                Self.scored(.rest(.quarter), x: 99.9, y: 512, score: 0.32),
                Self.scored(.accidentalSharp, x: 100, y: 512, score: 0.97),
                Self.scored(.accidentalSharp, x: 104.5, y: 506, score: 0.96),
                Self.scored(.accidentalSharp, x: 108.6, y: 514, score: 0.89),
                Self.scored(.noteheadBlack, x: 120, y: 508, score: 0.9),
            ]
            func keys(_ glyphs: [OMRGlyphDetector.ScoredGlyph]) -> [Int] {
                let staff = ImportStaff(
                    staff: SheetMusicPDF.Staff(pageIndex: 0, yLines: lines, xRange: 80 ... 200, barlineCandidates: []),
                    measures: [ImportMeasure(
                        xRange: 80 ... 200, glyphs: glyphs.map(\.glyph), leadingBarline: nil, trailingBarline: nil,
                        staffYLines: lines,
                    )],
                )
                return PDFImporter.scoreStateEvents(staff: staff, texts: []).compactMap {
                    guard case let .keySignature(key, atMeasureIndex: _) = $0 else { return nil }
                    return key.concertKey
                }
            }
            #expect(keys(detected).isEmpty) // the rest ends the leading region before the sharps
            #expect(keys(OMRAccidentalPosition.keepingAccidentals(detected, staffSpacingPt: Self.space)) == [3])
        }

        @Test func aNoteheadOnALikelierAccidentalGoes() {
            #expect(Self.kept([
                Self.scored(.accidentalFlat, x: 100, y: 500, score: 0.9),
                Self.scored(.noteheadBlack, x: 101, y: 500.8, score: 0.4),
            ]) == [.accidentalFlat])
        }

        /// The likelier symbol keeps the position; a terminator at the accidental's score or above stays.
        @Test func aLikelierRestStays() {
            #expect(Self.kept([
                Self.scored(.rest(.quarter), x: 100, y: 512, score: 0.8),
                Self.scored(.accidentalSharp, x: 100, y: 512, score: 0.4),
            ]) == [.rest(.quarter), .accidentalSharp])
        }

        /// A note's own accidental stands a staff space or more left of it: both stay.
        @Test func aNoteAndItsAccidentalBothStay() {
            #expect(Self.kept([
                Self.scored(.accidentalSharp, x: 100, y: 500, score: 0.9),
                Self.scored(.noteheadBlack, x: 100 + 1.2 * Self.space, y: 500, score: 0.5),
            ]) == [.accidentalSharp, .noteheadBlack])
        }

        /// Just past the window either way, and on another page, nothing coincides.
        @Test func originsOutsideTheWindowBothStay() {
            let pastX = 0.31 * Self.space
            let pastY = 0.26 * Self.space
            #expect(Self.kept([
                Self.scored(.accidentalSharp, x: 100, y: 500, score: 0.9),
                Self.scored(.rest(.eighth), x: 100 + pastX, y: 500, score: 0.3),
                Self.scored(.rest(.eighth), x: 100, y: 500 - pastY, score: 0.3),
                Self.scored(.rest(.eighth), x: 100, y: 500, score: 0.3, page: 1),
            ]) == [.accidentalSharp, .rest(.eighth), .rest(.eighth), .rest(.eighth)])
        }

        /// Inside the window at its edges, the rest goes.
        @Test func originsJustInsideTheWindowCoincide() {
            #expect(Self.kept([
                Self.scored(.accidentalNatural, x: 100, y: 500, score: 0.9),
                Self.scored(.rest(.eighth), x: 100 + 0.29 * Self.space, y: 500 + 0.24 * Self.space, score: 0.3),
            ]) == [.accidentalNatural])
        }
    }
#endif
