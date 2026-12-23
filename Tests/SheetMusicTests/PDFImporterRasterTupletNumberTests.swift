#if SHEET_MUSIC_HAS_APPLE_PLATFORM_TEST_SUPPORT
    import CoreGraphics
    import Foundation
    @testable import SheetMusicCore
    @testable import SheetMusicPDF
    import Testing

    /// A raster tuplet number: its size from the page's staff space, its reach to a beam beyond the band, the order
    /// its window is tried in, and how a run is matched to it.
    struct PDFImporterRasterTupletNumberTests {
        typealias Base = PDFImporterTupletApplyTests
        typealias Reach = PDFImporterTupletMarkReachTests

        static let third = NoteDuration.fraction(Fraction(numerator: 1, denominator: 24))
        static let tripletEighth = NoteDuration.fraction(Fraction(numerator: 1, denominator: 12))
        static let tripletQuarter = NoteDuration.fraction(Fraction(numerator: 1, denominator: 6))

        static func down(_ duration: NoteDuration, _ x: CGFloat) -> RhythmElement {
            Base.note(duration, x: x, stemDirection: .down)
        }

        // MARK: Size

        /// `Problem`'s drum staff (sp 4.74): the detector sized the "3" 6.2 against the vector page's em of 9.5.
        @Test func aRasterTupletNumbersEmComesFromTheStaffSpace() {
            let staffSpace: CGFloat = 4.74
            let digit = ClassifiedGlyph(
                geometry: GlyphGeometry(
                    origin: CGPoint(x: 500, y: 114),
                    advance: CGFloat(OMRGlyphDetector.advanceInSpaces) * staffSpace,
                    renderedSize: 6.2, pageIndex: 0, fontSize: 0,
                ),
                semantic: .tupletDigit(3),
            )
            let (glyphs, texts) = RasterFrontEnd.splittingTupletDigits([digit])
            #expect(glyphs.isEmpty)
            #expect(texts.count == 1)
            let em = RasterFrontEnd.tupletDigitEmInSpaces * staffSpace
            #expect(abs((texts.first?.renderedSize ?? 0) - em) < 0.001)
            #expect(texts.first?.detectedFromRaster == true)
        }

        // MARK: Reach

        /// `Reach`'s raster fixture (sp 4.75, the beams' lower edge at 123) with the number 1.55 sp from the beam:
        /// past `tupletOuterBeamGapSpatia`, inside `tupletOuterBeamGapRasterSpatia`.
        static func digit(fromRaster: Bool) -> TextGlyph {
            let em: CGFloat = 9
            let middle = 123 - 1.55 * 4.75
            var digit = PDFImporterTupletMarkTests.digit(
                "3", x: 265.9, y: middle - PDFImporter.tupletDigitInkHeightPerEm * em / 2, em: em,
            )
            digit.detectedFromRaster = fromRaster
            return digit
        }

        @Test func aRasterNumberReachesItsBeamFurtherThanAVectorOne() {
            let paths = Reach.rasterBeams + Reach.rasterStems
            let raster = Reach.marks(Self.digit(fromRaster: true), paths, yLines: Reach.rasterYLines, x: Reach.rasterX)
            #expect(raster.map(\.anchor) == [.beam])
            let vector = Reach.marks(Self.digit(fromRaster: false), paths, yLines: Reach.rasterYLines, x: Reach.rasterX)
            #expect(vector.isEmpty)
        }

        // MARK: Order

        /// `ファタール`'s second staff (sp 4), m19: a triplet of beamed eighths, then a triplet of a quarter and an
        /// eighth under a "3" the raster anchored to no bracket. That number's window reaches back over the first
        /// triplet; the beam's number has to claim its notes first.
        @Test func aBeamsNumberClaimsItsNotesBeforeAWindowsNumber() {
            var window = PDFImporter.TupletMark(
                xRange: 234.6 ... 327.5, normal: 2, actual: 3,
                digitCenterX: 281.1, digitOrigin: CGPoint(x: 279, y: 714.6), anchor: .window,
            )
            window.fromRaster = true
            var beam = PDFImporter.TupletMark(
                xRange: 244.7 ... 267.2, normal: 2, actual: 3,
                digitCenterX: 256.0, digitOrigin: CGPoint(x: 254, y: 749.1), anchor: .beam,
            )
            beam.fromRaster = true
            let elements = [
                Self.down(.quarter, 206.1),
                Base.note(.eighth, x: 241.4, stemDirection: .up),
                Base.note(.eighth, x: 251.2, stemDirection: .up),
                Base.note(.eighth, x: 260.8, stemDirection: .up),
                Self.down(.quarter, 270.7),
                Self.down(.eighth, 290.1),
                Self.down(.quarter, 299.7),
            ]
            let out = PDFImporter.applyTupletMarks(elements: elements, marks: [window, beam], spatium: 4)
            #expect(out.map(\.chord.duration) == [
                .quarter, Self.tripletEighth, Self.tripletEighth, Self.tripletEighth,
                Self.tripletQuarter, Self.tripletEighth, .quarter,
            ])
        }

        /// `ラストソング`'s drum staff (sp 4.75), m83: an eighth, then two sixteenth triplets, the first under a bracket
        /// that holds only two of its notes (its first note's head stands left of the bracket), the second on a beam.
        /// The bracket's number falls back to its window, and that window must wait for the beam to take its notes.
        @Test func aBracketFallsBackToItsWindowOnlyAfterTheBeamsHaveTakenTheirNotes() {
            var bracket = PDFImporter.TupletMark(
                xRange: 65.76 ... 84.50, normal: 2, actual: 3,
                digitCenterX: 75.2, digitOrigin: CGPoint(x: 72.6, y: 183.6), anchor: .bracket,
            )
            bracket.fallbackWindow = 42.68 ... 134.95
            bracket.fromRaster = true
            var beam = PDFImporter.TupletMark(
                xRange: 89.18 ... 107.91, normal: 2, actual: 3,
                digitCenterX: 98.3, digitOrigin: CGPoint(x: 95.6, y: 191.4), anchor: .beam,
            )
            beam.fromRaster = true
            let up = { (x: CGFloat) in Base.note(.sixteenth, x: x, stemDirection: .up) }
            let elements = [
                Self.down(.eighth, 49.53),
                Self.down(.sixteenth, 62.92), Self.down(.sixteenth, 70.34), Self.down(.sixteenth, 77.80),
                up(84.65), up(92.17), up(99.61),
                Base.note(.quarter, x: 120.07, stemDirection: .up),
            ]
            let out = PDFImporter.applyTupletMarks(elements: elements, marks: [bracket, beam], spatium: 4.75)
            #expect(out.map(\.chord.duration) == [
                .eighth, Self.third, Self.third, Self.third, Self.third, Self.third, Self.third, .quarter,
            ])
        }

        /// `愛をこめて花束を`'s top staff (sp 3.5), m61: a triplet of an eighth and a sixteenth under a bracket below
        /// the heads, which ends 0.34pt past the next triplet's first head origin. The vector page read it alike.
        @Test(arguments: [true, false])
        func aBracketsWindowStopsShortOfTheNextStemUpNote(fromRaster: Bool) {
            var bracket = PDFImporter.TupletMark(
                xRange: 88.80 ... 99.12, normal: 2, actual: 3,
                digitCenterX: 94.2, digitOrigin: CGPoint(x: 92.4, y: 505.7), anchor: .bracket,
            )
            bracket.fromRaster = fromRaster
            let up = { (duration: NoteDuration, x: CGFloat) in Base.note(duration, x: x, stemDirection: .up) }
            let elements = [
                up(.eighth, 86.07), up(.sixteenth, 93.29), up(.eighth, 98.78), up(.sixteenth, 105.75),
                up(.eighth, 111.29),
            ]
            let out = PDFImporter.applyTupletMarks(elements: elements, marks: [bracket], spatium: 3.5)
            #expect(out.map(\.chord.duration) == [
                Self.tripletEighth, Self.third, .eighth, .sixteenth, .eighth,
            ])
        }

        // MARK: Matching a run

        /// `koisuruotome`'s drum staff (sp 3.3), m76: a quarter, an eighth, three sixteenths under a "3" the raster
        /// anchored to no bracket, then two quarters. The run one note right — two sixteenths and the quarter — also
        /// scales to a quarter, and its head origins' midpoint stands 0.2pt nearer the number; half a head right, the
        /// sixteenths' run is the nearer.
        @Test func aTieBetweenRunsGoesToTheOneHalfAHeadRightOfItsHeadOrigins() {
            var mark = PDFImporter.TupletMark(
                xRange: 209.3 ... 287.8, normal: 2, actual: 3,
                digitCenterX: 248.4, digitOrigin: CGPoint(x: 246.6, y: 589.6), anchor: .window,
            )
            mark.fromRaster = true
            let elements = [
                Self.down(.quarter, 203.5), Self.down(.eighth, 226.7),
                Self.down(.sixteenth, 238.8), Self.down(.sixteenth, 245.1), Self.down(.sixteenth, 251.5),
                Self.down(.quarter, 257.8), Self.down(.quarter, 289.5),
            ]
            let out = PDFImporter.applyTupletMarks(elements: elements, marks: [mark], spatium: 3.3)
            #expect(out.map(\.chord.duration) == [
                .quarter, .eighth, Self.third, Self.third, Self.third, .quarter, .quarter,
            ])
        }

        /// `Memory_0914`'s second staff (sp 4), m31: a quarter and an eighth under a "3", in a bar of five notes. The
        /// whole bar also scales, and half a head right it stands nearer the number — but unshifted the pair is
        /// 1.9pt nearer, no tie, so the pair takes it.
        @Test func aRunNearerUnshiftedIsNoTie() {
            var mark = PDFImporter.TupletMark(
                xRange: 212.6 ... 310.7, normal: 2, actual: 3,
                digitCenterX: 261.65, digitOrigin: CGPoint(x: 259.5, y: 702.2), anchor: .window,
            )
            mark.fromRaster = true
            let elements = [
                Self.down(.quarter, 212.8), Self.down(.quarter, 252.6), Self.down(.eighth, 269.5),
                Self.down(.quarter, 280.7), Self.down(.quarter, 305.5),
            ]
            let out = PDFImporter.applyTupletMarks(elements: elements, marks: [mark], spatium: 4)
            #expect(out.map(\.chord.duration) == [
                .quarter, Self.tripletQuarter, Self.tripletEighth, .quarter, .quarter,
            ])
        }
    }
#endif
