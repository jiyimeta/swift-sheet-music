#if SHEET_MUSIC_HAS_APPLE_PLATFORM_TEST_SUPPORT
    import CoreGraphics
    import Foundation
    @testable import SheetMusicCore
    @testable import SheetMusicPDF
    import Testing

    /// A tuplet number the raster detector found, on a page that carries no bracket: the shapes `Memory_0914` read
    /// straight on its clean raster.
    struct PDFImporterRasterTupletTests {
        typealias Apply = PDFImporterTupletApplyTests
        typealias Base = PDFImporterTupletMarkTests

        static let yLines: [CGFloat] = [140, 135, 130, 125, 120]
        static let cell: ClosedRange<CGFloat> = 50 ... 300
        static let spatium: CGFloat = 5

        /// A "3" whose baseline is at `baseline` (1.4 spaces above the top line by default), its middle at `centre`.
        static func digit(centre: CGFloat, baseline: CGFloat = 147, fromRaster: Bool = true) -> TextGlyph {
            let probe = Base.digit("3", x: 0, y: baseline, em: 10)
            var glyph = Base.digit("3", x: centre - PDFImporter.digitCenterX(probe), y: baseline, em: 10)
            glyph.detectedFromRaster = fromRaster
            return glyph
        }

        static func read(_ elements: [RhythmElement], digit: TextGlyph, paths: [PathSegment] = []) -> [RhythmElement] {
            let staff = yLines.map { Base.seg(.horizontal, x: cell.lowerBound, y: $0, w: 250) }
            let marks = PDFImporter.detectTupletMarks(
                texts: [digit], paths: staff + paths, staffYLines: yLines, xRange: cell, pageIndex: 0,
            )
            return PDFImporter.applyTupletMarks(elements: elements, marks: marks, spatium: spatium)
        }

        static let twelfth = NoteDuration.fraction(Fraction(numerator: 1, denominator: 12))

        /// Two eighth rests and an eighth under a "3", with no beam: nothing anchors the number but itself.
        @Test func aRasterNumberWithNothingUnderItTakesTheRunItCentresOn() {
            let elements = [
                Apply.note(.quarter, x: 60),
                Apply.rest(.eighth, x: 110), Apply.rest(.eighth, x: 120), Apply.note(.eighth, x: 130),
                Apply.note(.quarter, x: 200),
            ]
            let out = Self.read(elements, digit: Self.digit(centre: 120))
            #expect(out.map(\.chord.duration) == [.quarter, Self.twelfth, Self.twelfth, Self.twelfth, .quarter])
        }

        /// An eighth rest and two beamed eighths under a "3": the beam over the two notes anchors the number, but
        /// two eighths scale to 1/12, which nothing spells, so the run is taken from the wider window.
        @Test func aRasterNumberOverABeamOnPartOfItsRunFallsBackToItsOwnWindow() {
            let elements = [
                Apply.note(.quarter, x: 60),
                Apply.rest(.eighth, x: 106), Apply.note(.eighth, x: 120), Apply.note(.eighth, x: 130),
                Apply.note(.quarter, x: 200),
            ]
            let beam = Base.beam(xLo: 118, xHi: 136, yLo: 150, yHi: 152, fromRaster: true)
            let out = Self.read(elements, digit: Self.digit(centre: 120), paths: [beam])
            #expect(out.map(\.chord.duration) == [.quarter, Self.twelfth, Self.twelfth, Self.twelfth, .quarter])
        }

        /// A 2/4 bar read through `applyTupletMarksCheckingBar`, with a raster "3" 3.6 spaces under the bottom line
        /// whose middle is at `centre`.
        static func readCheckingBar(_ elements: [RhythmElement], centre: CGFloat) -> [RhythmElement] {
            let staff = yLines.map { Base.seg(.horizontal, x: cell.lowerBound, y: $0, w: 250) }
            let marks = PDFImporter.detectTupletMarks(
                texts: [digit(centre: centre, baseline: 102)], paths: staff, staffYLines: yLines, xRange: cell,
                pageIndex: 0,
            )
            return PDFImporter.applyTupletMarksCheckingBar(
                elements: elements, marks: marks, spatium: spatium,
                timeSignature: TimeSignature(numerator: 2, denominator: 4), staffMidY: 130,
            )
        }

        /// A bar that already adds up keeps its values: an eighth rest and a quarter under a number that is the next
        /// staff's, as on `丸の内サディスティック191229`, would scale to a quarter and leave the bar an eighth short.
        @Test func aWindowReadThatBreaksAFullBarIsDropped() {
            let elements = [
                Apply.note(.eighth, x: 60), Apply.rest(.eighth, x: 110), Apply.note(.quarter, x: 125),
            ]
            let out = Self.readCheckingBar(elements, centre: 117)
            #expect(out.map(\.chord.duration) == [.eighth, .eighth, .quarter])
        }

        /// A bar an eighth too long is the triplet read straight: the same number under two eighth rests and an
        /// eighth makes it add up, so the window's reading stays.
        @Test func aWindowReadThatFillsTheBarIsKept() {
            let elements = [
                Apply.note(.quarter, x: 60),
                Apply.rest(.eighth, x: 110), Apply.rest(.eighth, x: 120), Apply.note(.eighth, x: 130),
            ]
            let out = Self.readCheckingBar(elements, centre: 120)
            #expect(out.map(\.chord.duration) == [.quarter, Self.twelfth, Self.twelfth, Self.twelfth])
        }

        /// The same number in a vector text font anchors to nothing: a vector page draws its brackets, so a number
        /// without one is some other text.
        @Test func aVectorNumberWithNothingUnderItIsLeftAlone() {
            let elements = [
                Apply.rest(.eighth, x: 110), Apply.rest(.eighth, x: 120), Apply.note(.eighth, x: 130),
            ]
            let out = Self.read(elements, digit: Self.digit(centre: 120, fromRaster: false))
            #expect(out.map(\.chord.duration) == [.eighth, .eighth, .eighth])
        }
    }
#endif
