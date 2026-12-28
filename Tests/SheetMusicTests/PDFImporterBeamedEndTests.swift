#if SHEET_MUSIC_HAS_APPLE_PLATFORM_TEST_SUPPORT
    import CoreGraphics
    import Foundation
    @testable import SheetMusicPDF
    import Testing

    /// A beam meets a stem at its bare end, away from the head. On a small drum staff (staff space 2.8pt, measured
    /// off `余白計画ジングル2`) a beamed eighth and two sixteenths are followed by a sixteenth whose head sits 0.7pt
    /// from the last sixteenth's beamed end and 0.6pt right of its stem: read as that head's down-stem, the stem is
    /// nearer than the head's own up-stem 3.8pt right, and both notes read as quarters.
    struct PDFImporterBeamedEndTests {
        static let spatium: CGFloat = 2.8

        static func stem(x: CGFloat, from low: CGFloat, to high: CGFloat) -> PathSegment {
            PathSegment(
                kind: .vertical, rect: CGRect(x: x, y: low, width: 0, height: high - low), lineWidth: 0.3, pageIndex: 0,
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

        /// Eighth, sixteenth, sixteenth with stems up from heads at y 89, then two sixteenths with stems up from
        /// heads at 99 and 97. Each up-stem stands 3.8pt right of its head's origin, inside the 3.92pt window.
        static let heads = [
            CGPoint(x: 158.6, y: 89), CGPoint(x: 165.2, y: 89), CGPoint(x: 171.6, y: 89),
            CGPoint(x: 176.0, y: 99), CGPoint(x: 180.4, y: 97),
        ]
        static let stems = [
            stem(x: 162.4, from: 89.5, to: 98.3), stem(x: 169.0, from: 90.3, to: 98.3),
            stem(x: 175.4, from: 90.3, to: 98.3), stem(x: 179.8, from: 99.5, to: 107.5),
            stem(x: 184.2, from: 98.8, to: 107.3),
        ]
        static let beams = [
            beam(from: 162.2, to: 175.5, bottom: 97.6, top: 99.0),
            beam(from: 168.9, to: 175.5, bottom: 95.5, top: 96.9),
            beam(from: 179.6, to: 184.4, bottom: 106.1, top: 108.2),
            beam(from: 179.6, to: 184.4, bottom: 104.0, top: 106.1),
        ]

        @Test func aHeadByAnotherStemsBeamedEndTakesItsOwnStem() throws {
            let ends = PDFImporter.beamTouchedEnds(stems: Self.stems, beams: Self.beams, spatium: Self.spatium)
            #expect(ends[2] == 98.3)
            let chosen = try #require(PDFImporter.nearestStem(
                toX: Self.heads[3].x, noteY: Self.heads[3].y, stems: Self.stems, spatium: Self.spatium,
                beamedEnds: ends,
            ))
            #expect(chosen.index == 3)
        }

        /// The last sixteenth's beamed end is the one its beams meet, not the far end from the next note's head.
        @Test func theBeamsSayWhichEndIsBeamed() {
            let levels = PDFImporter.computeBeamLevels(
                stems: Self.stems, beams: Self.beams, noteheadOrigins: Self.heads, spatium: Self.spatium,
            )
            #expect(levels == [0: 1, 1: 2, 2: 2, 3: 2, 4: 2], "\(levels.sorted { $0.key < $1.key })")
        }

        /// Only a head at the end counts: a chord's upper head along a stem-up stem, more than a staff space below the
        /// beam, is the stem's own.
        @Test func aChordsHeadAlongTheStemIsNotAtTheBeamedEnd() {
            let stem = Self.stem(x: 100, from: 100, to: 110)
            let at = PDFImporter.headSitsAtBeamedEnd(stem, noteY: 109.3, beamedEnd: 110, spatium: Self.spatium)
            let along = PDFImporter.headSitsAtBeamedEnd(stem, noteY: 106.5, beamedEnd: 110, spatium: Self.spatium)
            #expect(at && !along)
        }
    }
#endif
