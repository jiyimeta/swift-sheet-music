#if SHEET_MUSIC_HAS_APPLE_PLATFORM_TEST_SUPPORT
    import CoreGraphics
    import Foundation
    @testable import SheetMusicPDF
    import Testing

    /// A level bracket between two staves whose number stands past the band of the staff it numbers and inside the
    /// band of the next one. Copied, rounded, from `アンパンマンのマーチ`'s vector PDF: a drum triplet of a rest and a
    /// beamed pair, its bracket 5 sp over the drum staff and its "3" 0.8pt inside the band under the staff above.
    struct PDFImporterTupletOuterBracketTests {
        typealias Base = PDFImporterTupletMarkTests
        typealias Reach = PDFImporterTupletMarkReachTests

        static let drumYLines = Reach.lines(top: 389.0, spacing: 3.0)
        static let upperYLines = Reach.lines(top: 422.0, spacing: 3.0)
        static let cellX: ClosedRange<CGFloat> = 241.6 ... 309.8
        static let digit = Base.digit("3", x: 297.7, y: 401.8, em: 6.1)
        static let bracket: [PathSegment] = [
            Base.seg(.horizontal, x: 290.6, y: 404.1, w: 6.2),
            Base.seg(.horizontal, x: 301.6, y: 403.6, w: 6.3),
            Base.seg(.vertical, x: 290.6, y: 401.0, h: 3.1),
            Base.seg(.vertical, x: 307.9, y: 400.5, h: 3.1),
        ]
        /// The beamed pair: the snare's stem stands on the staff, the hi-hat's starts over it.
        static let standingStem = Base.seg(.vertical, x: 300.3, y: 385.0, h: 12.0)
        static let pair: [PathSegment] = [
            Base.seg(.vertical, x: 306.3, y: 392.0, h: 6.0),
            Base.beam(xLo: 300.3, xHi: 306.3, yLo: 396.0, yHi: 399.0),
        ]

        static func marks(_ yLines: [CGFloat], _ paths: [PathSegment]) -> [PDFImporter.TupletMark] {
            Reach.marks(digit, bracket + paths, yLines: yLines, x: cellX)
        }

        /// Its hooks hang toward the drums, away from the staff above, whose band the number is in.
        @Test func aBracketHangingOverTheStaffBelowIsNotTheStaffAbovesNumber() {
            #expect(Self.marks(Self.upperYLines, [Self.standingStem] + Self.pair).isEmpty)
        }

        /// Nor do its hooks read as a sloped bracket of the staff above: with the hi-hat's short stem gone, the line
        /// through their arm ends passes through the number's middle.
        @Test func itsHooksAloneDoNotReadAsASlopedBracketOfTheStaffAbove() {
            #expect(Self.marks(Self.upperYLines, []).isEmpty)
        }

        @Test func aBracketPastTheBandOverItsOwnStemIsRead() {
            let found = Self.marks(Self.drumYLines, [Self.standingStem] + Self.pair)
            #expect(found.map(\.anchor) == [.bracket])
            #expect(abs((found.first?.xRange.lowerBound ?? 0) - 290.6) < 0.01)
            #expect(abs((found.first?.xRange.upperBound ?? 0) - 307.9) < 0.01)
        }

        /// A stem the raster front end traced proves it as well: `My_Best_Friend`'s drum sextuplets kept their bracket
        /// only in the vector PDF, and on its render read the five toms under the beam as a quintuplet.
        @Test func aRasterStemUnderTheBracketProvesItToo() {
            var traced = Self.standingStem
            traced.detectedFromRaster = true
            #expect(Self.marks(Self.drumYLines, [traced] + Self.pair).map(\.anchor) == [.bracket])
        }

        /// Without a stem standing on the staff under it, nothing says the bracket is this staff's.
        @Test func aBracketPastTheBandWithNoStemOfThisStaffUnderItIsNotRead() {
            #expect(Self.marks(Self.drumYLines, Self.pair).isEmpty)
        }

        /// A stem standing on the staff but ending 6 sp short of the number does not reach the bracket either.
        @Test func aStemEndingFarUnderTheBracketDoesNotProveIt() {
            let short = Base.seg(.vertical, x: 300.3, y: 380.0, h: 6.0)
            #expect(Self.marks(Self.drumYLines, [short] + Self.pair).isEmpty)
        }
    }
#endif
