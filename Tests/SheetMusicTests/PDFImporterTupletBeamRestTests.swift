#if SHEET_MUSIC_HAS_APPLE_PLATFORM_TEST_SUPPORT
    import CoreGraphics
    import Foundation
    @testable import SheetMusicCore
    @testable import SheetMusicPDF
    import Testing

    /// A rest and a beam-anchored tuplet, measured off `Groovynight`'s drum staff (staff space 4.25pt): sixteenth
    /// triplets under their own secondary beams, with the other voice's rests standing just past a beam's last stem.
    struct PDFImporterTupletBeamRestTests {
        typealias Base = PDFImporterTupletApplyTests

        static let twentyFourth = NoteDuration.fraction(Fraction(numerator: 1, denominator: 24))

        static func applied(_ elements: [RhythmElement], beam: ClosedRange<CGFloat>, digit: CGFloat)
            -> [RhythmElement]
        {
            PDFImporter.applyTupletMarks(
                elements: elements, marks: [Base.mark(beam, anchor: .beam, digitCenterX: digit)], spatium: 4.25,
            )
        }

        /// The other voice's sixteenth rest 1.8pt past the beam's last stem, by the next note: with it, the run of the
        /// last two members and the rest scaled cleanly and sat nearer the digit than the triplet itself.
        @Test func aRestPastTheBeamIsNotTheTripletsMember() {
            let out = Self.applied([
                Base.rest(.eighth, x: 104.8),
                Base.note(.sixteenth, x: 104.8, stemDirection: .up),
                Base.note(.sixteenth, x: 112.2, stemDirection: .up),
                Base.note(.sixteenth, x: 119.5, stemDirection: .up),
                Base.rest(.sixteenth, x: 126.8),
                Base.note(.sixteenth, x: 126.8, stemDirection: .up),
            ], beam: 109.9 ... 125.0, digit: 117.4)
            #expect(out.map(\.chord.duration) == [
                .eighth, Self.twentyFourth, Self.twentyFourth, Self.twentyFourth, .sixteenth, .sixteenth,
            ])
        }

        /// A quarter rest 2.3pt past the beam made a triplet quarter with the last two members, as cleanly.
        @Test func aQuarterRestPastTheBeamStaysAQuarter() {
            let out = Self.applied([
                Base.note(.sixteenth, x: 100.5, stemDirection: .up),
                Base.note(.sixteenth, x: 108.3, stemDirection: .up),
                Base.note(.sixteenth, x: 116.2, stemDirection: .up),
                Base.rest(.quarter, x: 124.0),
            ], beam: 105.6 ... 121.7, digit: 113.6)
            #expect(out.map(\.chord.duration) == [Self.twentyFourth, Self.twentyFourth, Self.twentyFourth, .quarter])
        }

        /// A raster number keeps the rest's slack: `公私混同`'s render anchors to their beams the eighth triplets whose
        /// third member, a rest past the beam, its vector PDF brackets (staff space 4.75pt).
        @Test func aRasterBeamMarkStillTakesTheRestPastItsBeam() {
            var mark = Base.mark(6513.5 ... 6528.1, anchor: .beam, digitCenterX: 6524.1)
            mark.fromRaster = true
            let out = PDFImporter.applyTupletMarks(
                elements: [
                    Base.note(.eighth, x: 6508.7, stemDirection: .up),
                    Base.note(.eighth, x: 6520.0, stemDirection: .up),
                    Base.rest(.eighth, x: 6529.2),
                ],
                marks: [mark], spatium: 4.75,
            )
            let twelfth = NoteDuration.fraction(Fraction(numerator: 1, denominator: 12))
            #expect(out.map(\.chord.duration) == [twelfth, twelfth, twelfth])
        }

        /// The mark carries where its number was read.
        @Test func aMarkSaysWhetherItsNumberWasReadOffRasterInk() {
            let marks = [false, true].map { fromRaster in
                var digit = PDFImporterTupletMarkTests.digit("3", x: 461.16, y: 126.1)
                digit.detectedFromRaster = fromRaster
                return PDFImporter.detectTupletMarks(
                    texts: [digit], paths: PDFImporterTupletMarkTests.truncatedDrumBeams,
                    staffYLines: PDFImporterTupletMarkTests.drumYLines, xRange: PDFImporterTupletMarkTests.drumCellX,
                    pageIndex: 0,
                ).first
            }
            #expect(marks.map { $0?.anchor } == [.beam, .beam])
            #expect(marks.map { $0?.fromRaster } == [false, true])
        }

        /// A rest between the beam's stems is still a member.
        @Test func aRestUnderTheBeamIsAMember() {
            let out = Self.applied([
                Base.note(.sixteenth, x: 100.5, stemDirection: .up),
                Base.rest(.sixteenth, x: 109.0),
                Base.note(.sixteenth, x: 116.2, stemDirection: .up),
            ], beam: 105.6 ... 121.7, digit: 113.6)
            #expect(out.map(\.chord.duration) == [Self.twentyFourth, Self.twentyFourth, Self.twentyFourth])
        }
    }
#endif
