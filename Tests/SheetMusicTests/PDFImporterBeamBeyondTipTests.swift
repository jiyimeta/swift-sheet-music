#if SHEET_MUSIC_HAS_APPLE_PLATFORM_TEST_SUPPORT
    import CoreGraphics
    import Foundation
    @testable import SheetMusicPDF
    import Testing

    /// A stem's beams stack from its tip back toward its head. Measured off `DESIRE2`'s drum staff (sp 5, raster):
    /// a snare eighth and two hi-hat sixteenths with stems up into the hi-hat beam, and another beam group drawn 2 sp
    /// above it. The raster stems end 1.3pt higher than their vector twins, inside the 2 sp level-counting reach of
    /// that upper beam, and the eighth read as a sixteenth and the first sixteenth as a 32nd.
    struct PDFImporterBeamBeyondTipTests {
        static let spatium: CGFloat = 5

        static func stem(x: CGFloat, from low: CGFloat, to high: CGFloat) -> PathSegment {
            PathSegment(
                kind: .vertical, rect: CGRect(x: x, y: low, width: 0, height: high - low), lineWidth: 0.6, pageIndex: 0,
            )
        }

        static func beam(from x0: CGFloat, to x1: CGFloat, bottom: CGFloat, top: CGFloat) -> PathSegment {
            PathSegment(
                kind: .beam,
                rect: CGRect(x: x0, y: bottom, width: x1 - x0, height: top - bottom),
                lineWidth: 0,
                pageIndex: 0,
                quad: BeamQuad(
                    xRange: x0 ... x1, topSlope: 0, topIntercept: top, botSlope: 0, botIntercept: bottom, pageIndex: 0,
                ),
            )
        }

        static let heads = [CGPoint(x: 358, y: 155), CGPoint(x: 379.5, y: 165), CGPoint(x: 390.5, y: 165)]
        /// The three stems under test, then the upper group's three, which start at that beam and rise from it.
        static let stems = [
            stem(x: 364.9, from: 154.6, to: 180.5), stem(x: 386.6, from: 167.0, to: 182.2),
            stem(x: 397.4, from: 167.0, to: 182.9),
            stem(x: 359.0, from: 190.4, to: 204.3), stem(x: 380.7, from: 190.4, to: 204.3),
            stem(x: 391.5, from: 190.4, to: 204.3),
        ]

        static let hiHatBeams = [
            beam(from: 364.6, to: 397.7, bottom: 177.9, top: 183.0),
            beam(from: 386.2, to: 397.9, bottom: 175.8, top: 179.2),
        ]
        static let upperBeams = [
            beam(from: 359.3, to: 391.2, bottom: 189.1, top: 191.8),
            beam(from: 380.4, to: 391.9, bottom: 193.0, top: 195.6),
        ]

        static func levels(_ beams: [PathSegment]) -> [Int: Int] {
            PDFImporter.computeBeamLevels(
                stems: stems, beams: beams, noteheadOrigins: heads, spatium: spatium,
            )
        }

        @Test func aBeamPastTheOneCappingTheStemIsNotOneOfItsLevels() {
            let levels = Self.levels(Self.hiHatBeams + Self.upperBeams)
            #expect(levels[0] == 1 && levels[1] == 2 && levels[2] == 2, "\(levels.sorted { $0.key < $1.key })")
        }

        @Test func withoutTheUpperGroupTheLevelsAreTheSame() {
            let levels = Self.levels(Self.hiHatBeams)
            #expect(levels[0] == 1 && levels[1] == 2 && levels[2] == 2, "\(levels.sorted { $0.key < $1.key })")
        }

        /// A stem measured short of its beams caps on none of them, so the reach still finds them all.
        @Test func aStemEndingShortOfItsBeamsStillReachesThem() {
            let short = [Self.stem(x: 386.6, from: 167.0, to: 172.0), Self.stems[2]]
            let levels = PDFImporter.computeBeamLevels(
                stems: short, beams: Self.hiHatBeams, noteheadOrigins: Array(Self.heads[1...]), spatium: Self.spatium,
            )
            #expect(levels[0] == 2, "\(levels)")
        }
    }
#endif
