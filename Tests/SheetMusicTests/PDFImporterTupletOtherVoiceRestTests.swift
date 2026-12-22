#if SHEET_MUSIC_HAS_APPLE_PLATFORM_TEST_SUPPORT
    import CoreGraphics
    import Foundation
    import SheetMusicCore
    @testable import SheetMusicPDF
    import Testing

    /// A bracket over one voice of a two-voice staff, with the other voice's rest under it. Copied, rounded, from
    /// `My_Best_Friend`'s drum staff (middle line 476.6, staff space 4.25): a sextuplet of a sixteenth rest and five
    /// sixteenth toms, stems up, with the bass drum's eighth rest standing under its fourth tom.
    struct PDFImporterTupletOtherVoiceRestTests {
        typealias Base = PDFImporterTupletApplyTests

        static let staffMidY: CGFloat = 476.6
        static let spatium: CGFloat = 4.25
        static let mark = PDFImporter.TupletMark(
            xRange: 337.6 ... 382.8, normal: 4, actual: 6, digitCenterX: 360.1,
            digitOrigin: CGPoint(x: 358.0, y: 500.3), anchor: .bracket,
        )

        static func rest(_ duration: NoteDuration, x: CGFloat, y: CGFloat) -> RhythmElement {
            var rest = Base.rest(duration, x: x)
            rest.y = y
            return rest
        }

        static var elements: [RhythmElement] {
            [
                Base.note(.eighth, x: 335.3, stemDirection: .down), // the bass drum
                rest(.sixteenth, x: 335.3, y: 485.0), // the sextuplet's rest, over the middle line
                Base.note(.sixteenth, x: 343.3, stemDirection: .up),
                Base.note(.sixteenth, x: 351.3, stemDirection: .up),
                rest(.eighth, x: 359.3, y: 468.0), // the bass drum's rest, under it
                Base.note(.sixteenth, x: 359.3, stemDirection: .up),
                Base.note(.sixteenth, x: 367.4, stemDirection: .up),
                Base.note(.sixteenth, x: 375.4, stemDirection: .up),
            ]
        }

        @Test func theOtherVoicesRestUnderTheBracketIsNotItsMember() {
            let out = PDFImporter.applyTupletMarks(
                elements: Self.elements, marks: [Self.mark], spatium: Self.spatium, staffMidY: Self.staffMidY,
            )
            let sixth = NoteDuration.fraction(Fraction(numerator: 1, denominator: 24))
            #expect(out.map(\.chord.duration) == [.eighth, sixth, sixth, sixth, .eighth, sixth, sixth, sixth])
        }
    }
#endif
