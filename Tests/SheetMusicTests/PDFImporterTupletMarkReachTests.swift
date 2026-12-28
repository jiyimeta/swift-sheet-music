#if SHEET_MUSIC_HAS_APPLE_PLATFORM_TEST_SUPPORT
    import CoreGraphics
    import Foundation
    import SheetMusicCore
    @testable import SheetMusicPDF
    import Testing

    /// Tuplet numbers the anchor tests in `PDFImporterTupletMarkTests` did not reach: a bracket MuseScore sloped
    /// to follow its notes, a bracket under the staff, a beam far outside it, and a number between two staves.
    /// Every fixture is copied from a MuseScore 4 render (the label files of `score_2d0b92adaddd4244` and
    /// `score_c7dcbe95223f0315`, and one val-corpus PDF's paths).
    struct PDFImporterTupletMarkReachTests {
        typealias Base = PDFImporterTupletMarkTests

        static func lines(top: CGFloat, spacing: CGFloat) -> [CGFloat] {
            (0 ..< 5).map { top - CGFloat($0) * spacing }
        }

        static func staff(_ yLines: [CGFloat], x: ClosedRange<CGFloat>) -> [PathSegment] {
            yLines.map { Base.seg(.horizontal, x: x.lowerBound, y: $0, w: x.upperBound - x.lowerBound) }
        }

        static func marks(
            _ digit: TextGlyph, _ paths: [PathSegment], yLines: [CGFloat], x: ClosedRange<CGFloat>,
        ) -> [PDFImporter.TupletMark] {
            PDFImporter.detectTupletMarks(
                texts: [digit], paths: staff(yLines, x: x) + paths, staffYLines: yLines, xRange: x, pageIndex: 0,
            )
        }

        // MARK: A sloped bracket above the staff

        /// 2d0b page index 1: the drum staff's top line at 132.59, a "3" over a bracket that falls 6.6pt left to
        /// right. Only the two hooks survive the walk; the arms are sloped strokes.
        static let slopedYLines = lines(top: 132.59, spacing: 5.09)
        static let slopedX: ClosedRange<CGFloat> = 67.52 ... 267.11
        static let slopedDigit = Base.digit("3", x: 142.49, y: 140.41, em: 10.26)
        static func slopedHooks(drop: CGFloat = 0) -> [PathSegment] {
            [
                Base.seg(.vertical, x: 133.91, y: 142.05 - drop, h: 5.08),
                Base.seg(.vertical, x: 156.03, y: 135.42 - drop, h: 5.09),
                Base.seg(.vertical, x: 133.99, y: 95.79, h: 36.72), // the first note's stem
                // Another staff's bracket hook, nearer the digit in x than this bracket's own: on c7dc page
                // index 0 one such hook left a triplet unread.
                Base.seg(.vertical, x: 136.5, y: 40.0, h: 5.08),
            ]
        }

        @Test func aSlopedBracketAnchorsItsDigitBetweenItsHooks() {
            let found = Self.marks(Self.slopedDigit, Self.slopedHooks(), yLines: Self.slopedYLines, x: Self.slopedX)
            #expect(found.count == 1)
            #expect(found.first?.anchor == .bracket)
            #expect(abs((found.first?.xRange.lowerBound ?? 0) - 133.91) < 0.01)
            #expect(abs((found.first?.xRange.upperBound ?? 0) - 156.03) < 0.01)
        }

        /// The same hooks a spatium lower: the line through them no longer passes the digit's middle, so they are
        /// two short strokes that happen to stand either side of it.
        @Test func hooksWhoseLineMissesTheDigitAnchorNothing() {
            let found = Self.marks(
                Self.slopedDigit, Self.slopedHooks(drop: 5.09), yLines: Self.slopedYLines, x: Self.slopedX,
            )
            #expect(found.isEmpty)
        }

        // MARK: A bracket under the staff

        /// c7dc page index 0: a triplet under the staff (bottom line 653.45), its number's baseline 3.2 sp below the
        /// bottom line but its top 1.9 sp below it. The arms are 2.54pt, just under half a spatium, and rise 1pt
        /// left to right.
        static let underYLines = lines(top: 673.79, spacing: 5.085)
        static let underX: ClosedRange<CGFloat> = 399.78 ... 567.09
        static let underDigit = Base.digit("3", x: 446.0, y: 637.2, em: 9.24)
        static var underBracket: [PathSegment] {
            [
                Base.seg(.horizontal, x: 441.69, y: 639.81, w: 2.54),
                Base.seg(.vertical, x: 441.69, y: 639.69, h: 5.09),
                Base.seg(.horizontal, x: 452.5, y: 640.85, w: 2.54),
                Base.seg(.vertical, x: 455.04, y: 640.97, h: 5.08),
                Base.seg(.vertical, x: 452.39, y: 648.37, h: 14.32), // a stem down into the staff
            ]
        }

        @Test func aBracketUnderTheStaffIsMeasuredFromTheDigitsTop() {
            let found = Self.marks(Self.underDigit, Self.underBracket, yLines: Self.underYLines, x: Self.underX)
            #expect(found.count == 1)
            #expect(found.first?.anchor == .bracket)
            #expect(abs((found.first?.xRange.lowerBound ?? 0) - 441.69) < 0.01)
            #expect(abs((found.first?.xRange.upperBound ?? 0) - 455.04) < 0.01)
        }

        // MARK: A beam far outside the staff

        /// 2d0b page index 2: stems down under a drum staff (bottom line 142.62), the beam 3.3 sp below it and its
        /// "3" further down still, 5 sp from the staff.
        static let farYLines = lines(top: 162.97, spacing: 5.0875)
        static let farX: ClosedRange<CGFloat> = 67.52 ... 354.87
        static let farDigit = Base.digit("3", x: 271.3, y: 113.8, em: 10.26)
        static let farBeams: [PathSegment] = [
            Base.beam(xLo: 234.95, xHi: 285.43, yLo: 123.55, yHi: 126.09),
            Base.beam(xLo: 262.8, xHi: 285.43, yLo: 127.37, yHi: 129.91),
            Base.beam(xLo: 234.95, xHi: 249.54, yLo: 127.37, yHi: 129.91),
        ]
        static let farStems: [PathSegment] = [
            Base.seg(.vertical, x: 235.28, y: 124.82, h: 12.64),
            Base.seg(.vertical, x: 249.21, y: 124.82, h: 29.32),
            Base.seg(.vertical, x: 263.13, y: 124.82, h: 19.15),
            Base.seg(.vertical, x: 274.11, y: 124.82, h: 38.06),
            Base.seg(.vertical, x: 285.1, y: 124.82, h: 12.64),
        ]

        @Test func aDigitBeyondAFarBeamIsReadWhenAStemJoinsThatBeamToTheStaff() {
            let found = Self.marks(Self.farDigit, Self.farBeams + Self.farStems, yLines: Self.farYLines, x: Self.farX)
            #expect(found.count == 1)
            #expect(found.first?.anchor == .beam)
            // The secondary over the triplet's three, not the primary over the whole group.
            #expect(abs((found.first?.xRange.lowerBound ?? 0) - 262.8) < 0.01)
            #expect(abs((found.first?.xRange.upperBound ?? 0) - 285.43) < 0.01)
        }

        /// Without a stem into this staff the beam could be the next staff's, and so could the digit.
        @Test func aFarBeamWithNoStemIntoTheStaffAnchorsNothing() {
            let found = Self.marks(Self.farDigit, Self.farBeams, yLines: Self.farYLines, x: Self.farX)
            #expect(found.isEmpty)
        }

        /// Twice as far beyond the beam as MuseScore sets a number, the digit is something else's.
        @Test func aDigitWellBeyondAFarBeamAnchorsNothing() {
            let distant = Base.digit("3", x: 271.3, y: 113.8 - 5.09, em: 10.26)
            let found = Self.marks(distant, Self.farBeams + Self.farStems, yLines: Self.farYLines, x: Self.farX)
            #expect(found.isEmpty)
        }

        // MARK: A raster number beyond the band

        /// `Problem`'s drum staff on its raster render, page index 2 m8: stems down under the staff, the raster-fitted
        /// beams 3 sp below its bottom line and the detector's "3" 5.6 sp below it.
        static let rasterYLines = lines(top: 160, spacing: 4.75)
        static let rasterX: ClosedRange<CGFloat> = 60 ... 349
        static var rasterDigit: TextGlyph {
            var digit = Base.digit("3", x: 265.9, y: 114.4, em: 6.0)
            digit.detectedFromRaster = true
            return digit
        }

        static let rasterBeams: [PathSegment] = [
            Base.beam(xLo: 228, xHi: 279, yLo: 123, yHi: 126, fromRaster: true),
            Base.beam(xLo: 257, xHi: 280, yLo: 127, yHi: 129, fromRaster: true),
        ]

        static func rasterStem(x: CGFloat, from lo: CGFloat, to hi: CGFloat) -> PathSegment {
            var stem = Base.seg(.vertical, x: x, y: lo, h: hi - lo)
            stem.detectedFromRaster = true
            return stem
        }

        /// The stems the raster detector fitted: the middle one stands on the staff.
        static let rasterStems: [PathSegment] = [
            rasterStem(x: 257.3, from: 123, to: 144),
            rasterStem(x: 268.6, from: 123, to: 161),
            rasterStem(x: 279.8, from: 123, to: 137),
        ]

        /// A raster page's beam and stem prove the number is this staff's the same way a vector page's do. Before
        /// they counted, the number anchored to nothing and each such triplet read as three sixteenths.
        @Test func aRasterDigitBeyondARasterBeamIsReadWhenARasterStemJoinsThatBeamToTheStaff() {
            let found = Self.marks(
                Self.rasterDigit, Self.rasterBeams + Self.rasterStems, yLines: Self.rasterYLines, x: Self.rasterX,
            )
            #expect(found.count == 1)
            #expect(found.first?.anchor == .beam)
            // The secondary over the triplet's three, widened to its stems by `beamMemberSpan`, not the primary.
            #expect((found.first?.xRange.lowerBound ?? .infinity) <= 257.3)
            #expect((found.first?.xRange.lowerBound ?? 0) > 240)
            #expect((found.first?.xRange.upperBound ?? 0) >= 279.8)
        }

        /// A raster vertical that does not reach the staff — the stroke of a glyph, or a stem of the next staff —
        /// proves nothing.
        @Test func aRasterBeamWhoseStemsStopShortOfTheStaffAnchorsNothing() {
            let short = [257.3, 268.6, 279.8].map { Self.rasterStem(x: $0, from: 123, to: 137) }
            let found = Self.marks(
                Self.rasterDigit, Self.rasterBeams + short, yLines: Self.rasterYLines, x: Self.rasterX,
            )
            #expect(found.isEmpty)
        }

        // MARK: A number between two staves

        /// A six-part score from the val corpus, page index 5: a sextuplet's "6" between two staves, 12pt under the
        /// upper one (bottom line 355.13) and over the lower one's two beams, whose stems run down into the lower
        /// staff (top line 330.75). Under the upper staff the digit is in the band by its top edge only.
        static let gapUpperYLines = lines(top: 367.61, spacing: 3.118)
        static let gapLowerYLines = lines(top: 330.75, spacing: 3.118)
        static let gapX: ClosedRange<CGFloat> = 54.53 ... 194.69
        static let gapDigit = Base.digit("6", x: 173.07, y: 343.27, em: 5.64)
        static let gapLowerBeams: [PathSegment] = [
            Base.beam(xLo: 160.07, xHi: 189.73, yLo: 339.33, yHi: 341.67),
            Base.beam(xLo: 160.07, xHi: 189.73, yLo: 336.99, yHi: 339.33),
        ]
        static let gapLowerStems: [PathSegment] = [
            Base.seg(.vertical, x: 160.24, y: 326.57, h: 13.54),
            Base.seg(.vertical, x: 165.25, y: 331.25, h: 8.99),
            Base.seg(.vertical, x: 173.31, y: 326.57, h: 13.88),
            Base.seg(.vertical, x: 179.55, y: 329.69, h: 10.93),
            Base.seg(.vertical, x: 184.55, y: 328.13, h: 12.62),
            Base.seg(.vertical, x: 189.56, y: 328.13, h: 12.75),
        ]

        @Test func aNumberBetweenTwoStavesIsReadOnlyByTheStaffWhoseBeamItNumbers() {
            let paths = Self.gapLowerBeams + Self.gapLowerStems
            let upper = Self.marks(Self.gapDigit, paths, yLines: Self.gapUpperYLines, x: Self.gapX)
            #expect(upper.isEmpty)
            let lower = Self.marks(Self.gapDigit, paths, yLines: Self.gapLowerYLines, x: Self.gapX)
            #expect(lower.count == 1)
            #expect(lower.first?.anchor == .beam)
            #expect(lower.first?.actual == 6)
        }

        /// The same bar's notes as the importer read them: an eighth, then the sextuplet of sixteenths, stems up.
        /// Any three of six sixteenths scale to a clean eighth, and the middle three sit nearest the digit, since
        /// each origin is a notehead left of its stem. Taking them left the bar a sixteenth long, and the
        /// reconciler cut the eighth two beats earlier to fit — four onsets lost on that score.
        @Test func aSextupletOfEqualNotesScalesAllSixNotTheMiddleThree() throws {
            let paths = Self.gapLowerBeams + Self.gapLowerStems
            let mark = try #require(Self.marks(Self.gapDigit, paths, yLines: Self.gapLowerYLines, x: Self.gapX).first)
            let note = PDFImporterTupletApplyTests.note
            let sextuplet: [CGFloat] = [156.36, 161.37, 169.43, 175.66, 180.67, 185.68]
            let elements = [note(.eighth, 143.66, 60, .up)] + sextuplet.map { note(.sixteenth, $0, 60, .up) }
            let out = PDFImporter.applyTupletMarks(elements: elements, marks: [mark], spatium: 3.118)
            #expect(out[0].chord.duration == .eighth)
            #expect(out[0].tupletRatio == nil)
            let sixth = NoteDuration.fraction(Fraction(numerator: 1, denominator: 24))
            for member in out.dropFirst() {
                #expect(member.chord.duration == sixth)
                #expect(member.tupletRatio?.actual == 6)
            }
        }
    }
#endif
