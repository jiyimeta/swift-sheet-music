#if SHEET_MUSIC_HAS_APPLE_PLATFORM_TEST_SUPPORT
    import CoreGraphics
    import Foundation
    @testable import SheetMusicPDF
    import Testing

    /// Two voices standing their up-stems in one column, measured off `Love Again`'s drum staff (staff space
    /// 4.75pt): a quarter chord's long stem from its lowest head to the crash above the staff, and a cross stick's
    /// short stem from its head, inside the chord's span, up to its own beam.
    struct PDFImporterSharedStemColumnTests {
        static let spatium: CGFloat = 4.75

        static func stem(x: CGFloat, from low: CGFloat, to high: CGFloat) -> PathSegment {
            PathSegment(
                kind: .vertical, rect: CGRect(x: x, y: low, width: 0, height: high - low), lineWidth: 0.5, pageIndex: 0,
            )
        }

        static let chordStem = stem(x: 90.7, from: 195, to: 229)
        static let crossStickStem = stem(x: 90.6, from: 206, to: 217)
        static let stems = [chordStem, crossStickStem]
        static let beam = PathSegment(
            kind: .beam,
            rect: CGRect(x: 90, y: 216, width: 38, height: 2),
            lineWidth: 0,
            pageIndex: 0,
            quad: BeamQuad(
                xRange: 90 ... 128, topSlope: 0, topIntercept: 218, botSlope: 0, botIntercept: 216, pageIndex: 0,
            ),
        )

        /// The heads' origins stand 6.1pt left of the column, a black head's up-stem offset at this size.
        static func chosen(forHeadAt y: CGFloat) -> Int? {
            let ends = PDFImporter.beamTouchedEnds(stems: stems, beams: [beam], spatium: spatium)
            return PDFImporter.nearestStem(toX: 84.6, noteY: y, stems: stems, spatium: spatium, beamedEnds: ends)?
                .index
        }

        /// The cross stick's head is inside the chord stem's span, which costs nothing in y, but its own stem starts
        /// 3pt from it: it takes its own, and stays out of the chord.
        @Test func aHeadTakesTheStemThatStartsAtItOverOneThatPassesThrough() {
            #expect(Self.chosen(forHeadAt: 203) == 1)
        }

        /// The crash at the top of the chord sits at the cross stick stem's beamed end, and a chord head near the
        /// bottom of the long stem is not passed through: both keep the chord's stem.
        @Test func theChordsOwnHeadsKeepTheChordsStem() {
            #expect(Self.chosen(forHeadAt: 217) == 0)
            #expect(Self.chosen(forHeadAt: 198) == 0)
        }
    }
#endif
