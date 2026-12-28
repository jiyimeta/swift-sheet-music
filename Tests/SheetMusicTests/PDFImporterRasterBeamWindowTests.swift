#if SHEET_MUSIC_HAS_APPLE_PLATFORM_TEST_SUPPORT
    import CoreGraphics
    import Foundation
    @testable import SheetMusicCore
    @testable import SheetMusicPDF
    import Testing

    /// A raster beam's tuplet window is padded by `beamMemberSpan` so its outermost stems fall inside; these pin
    /// where `windowIndices` takes that pad back off. Positions are `Groovynight`'s drum staff (sp 3.3), m59: sixteenth
    /// triplets whose heads stand 6.8pt apart, each origin 5.3pt left of its stem.
    struct PDFImporterRasterBeamWindowTests {
        typealias Base = PDFImporterTupletApplyTests
        static let spatium: CGFloat = 3.3
        static let third = NoteDuration.fraction(Fraction(numerator: 1, denominator: 24))

        /// The second triplet's beam, 274.8...289.0 drawn, as `beamMemberSpan` hands it over; its number centred over
        /// its middle stem.
        static func mark(fromRaster: Bool = true) -> PDFImporter.TupletMark {
            var mark = PDFImporter.TupletMark(
                xRange: 273.3 ... 290.5, normal: 2, actual: 3,
                digitCenterX: 282.0, digitOrigin: .zero, anchor: .beam,
            )
            mark.fromRaster = fromRaster
            return mark
        }

        static func sixteenth(_ x: CGFloat) -> RhythmElement {
            Base.note(.sixteenth, x: x, stemDirection: .up)
        }

        @Test func theNextTripletsFirstHeadStaysOutOfARasterBeamsWindow() {
            let elements = [269.7, 276.4, 283.1, 290.1].map(Self.sixteenth)
            let out = PDFImporter.applyTupletMarks(elements: elements, marks: [Self.mark()], spatium: Self.spatium)
            #expect(out.map(\.chord.duration) == [Self.third, Self.third, Self.third, .sixteenth])
        }

        static let staffMidY: CGFloat = 80.5

        static func rest(_ duration: NoteDuration, x: CGFloat, y: CGFloat) -> RhythmElement {
            RhythmElement(chord: Chord(duration: duration, notes: []), x: x, y: y)
        }

        /// The number stands above the staff (y 104, the middle line at 80.5); the other voice's quarter rest 2.6 sp
        /// under the middle line, 1.2pt past the last stem.
        @Test func theOtherVoicesRestJustPastARasterBeamStaysOut() {
            var mark = Self.mark()
            mark.digitOrigin = CGPoint(x: 279.5, y: 104)
            let elements = [269.7, 276.4, 283.1].map(Self.sixteenth) + [Self.rest(.quarter, x: 290.2, y: 72)]
            let out = PDFImporter.applyTupletMarks(
                elements: elements, marks: [mark], spatium: Self.spatium, staffMidY: Self.staffMidY,
            )
            #expect(out.map(\.chord.duration) == [Self.third, Self.third, Self.third, .quarter])
            #expect(out[3].inTuplet == false)
        }

        /// `公私混同`'s triplets: two beamed eighths and the triplet's own eighth rest, on the middle line, after the
        /// beam. Its bracket the raster did not yield, so the number anchors to the beam, and the rest is a member.
        @Test func aTripletsOwnRestPastARasterBeamStaysAMember() {
            var mark = PDFImporter.TupletMark(
                xRange: 103.4 ... 113.2, normal: 2, actual: 3,
                digitCenterX: 108.3, digitOrigin: CGPoint(x: 106, y: 104), anchor: .beam,
            )
            mark.fromRaster = true
            let elements = [
                Base.note(.eighth, x: 100, stemDirection: .up),
                Base.note(.eighth, x: 106.8, stemDirection: .up),
                Self.rest(.eighth, x: 113.6, y: Self.staffMidY),
                Base.note(.eighth, x: 120.4, stemDirection: .up),
            ]
            let out = PDFImporter.applyTupletMarks(
                elements: elements, marks: [mark], spatium: Self.spatium, staffMidY: Self.staffMidY,
            )
            let third = NoteDuration.fraction(Fraction(numerator: 1, denominator: 12))
            #expect(out.map(\.chord.duration) == [third, third, third, .eighth])
        }

        /// `unlasting`'s top staff (sp 5): two beamed sixteenths and a quarter under one bracket the raster did not
        /// yield. The quarter's head stands 1.1pt past the beam's end, inside its pad only, so the trimmed window
        /// holds two sixteenths that do not scale, and the padded one is tried next.
        @Test func aMemberPastARasterBeamsEndIsFoundWithThePadKept() {
            var mark = PDFImporter.TupletMark(
                xRange: 398.6 ... 410.0, normal: 2, actual: 3,
                digitCenterX: 407.4, digitOrigin: .zero, anchor: .beam,
            )
            mark.fromRaster = true
            let elements = [
                Base.note(.sixteenth, x: 394.0, stemDirection: .up),
                Base.note(.sixteenth, x: 401.6, stemDirection: .up),
                Base.note(.quarter, x: 409.6, stemDirection: .up),
                Base.note(.quarter, x: 423.5, stemDirection: .up),
            ]
            let out = PDFImporter.applyTupletMarks(elements: elements, marks: [mark], spatium: 5)
            let quarterThird = NoteDuration.fraction(Fraction(numerator: 1, denominator: 6))
            #expect(out.map(\.chord.duration) == [Self.third, Self.third, quarterThird, .quarter])
        }

        /// A vector beam's range is its drawn one, unpadded, so nothing is taken off it: a last head whose origin
        /// stands 0.7pt inside the range's end stays a member.
        @Test func aVectorBeamsWindowKeepsItsEdge() {
            var mark = Self.mark(fromRaster: false)
            mark.xRange = 274.8 ... 289.0
            let elements = [274.9, 281.6, 288.3].map(Self.sixteenth)
            let out = PDFImporter.applyTupletMarks(elements: elements, marks: [mark], spatium: Self.spatium)
            #expect(out.map(\.chord.duration) == [Self.third, Self.third, Self.third])
        }
    }
#endif
