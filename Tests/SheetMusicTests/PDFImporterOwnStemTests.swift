#if SHEET_MUSIC_HAS_APPLE_PLATFORM_TEST_SUPPORT
    import CoreGraphics
    import Foundation
    @testable import SheetMusicPDF
    import Testing

    /// A dense beamed run of up-stems measured off `私らしく生きてみたい`'s raster drum staff (staff space 5pt, x moved
    /// by −6100): three heads 8pt apart, each with its up-stem about 7pt right of its origin, so a stem ends 1.1pt
    /// left of the next head's origin — inside `stemLegalityLeftSlop`, and cheaper than that head's own stem.
    struct PDFImporterOwnStemTests {
        static let spatium: CGFloat = 5

        static func stem(x: CGFloat, from low: CGFloat, to high: CGFloat, raster: Bool = true) -> PathSegment {
            PathSegment(
                kind: .vertical, rect: CGRect(x: x, y: low, width: 0, height: high - low), lineWidth: 0.5, pageIndex: 0,
                quad: nil, detectedFromRaster: raster,
            )
        }

        static let heads = [CGPoint(x: 111.5, y: 161), CGPoint(x: 119.5, y: 161), CGPoint(x: 127.5, y: 163)]

        static func stems(raster: Bool = true) -> [PathSegment] {
            [
                stem(x: 118.6, from: 160, to: 177, raster: raster),
                stem(x: 126.4, from: 161, to: 177, raster: raster),
                stem(x: 134.2, from: 162, to: 178, raster: raster),
            ]
        }

        static func chosen(_ head: CGPoint, heads: [CGPoint] = heads, stems: [PathSegment] = stems()) -> Int? {
            PDFImporter.nearestStem(toX: head.x, noteY: head.y, stems: stems, spatium: spatium, heads: heads)?.index
        }

        /// The last head takes its own stem, which no other head stands on, not the middle head's.
        @Test func aHeadTakesTheStemOnlyItStandsOnOverItsNeighboursStem() {
            #expect(Self.chosen(Self.heads[2]) == 2)
            #expect(Self.chosen(Self.heads[1]) == 1)
            #expect(Self.chosen(Self.heads[2], heads: []) == 1)
        }

        /// A second head in the last head's column — a stacked drum — shares its stem rather than claiming it.
        @Test func aHeadInTheSameColumnDoesNotClaimTheStem() {
            let stacked = Self.heads + [CGPoint(x: 127.6, y: 166)]
            #expect(Self.chosen(Self.heads[2], heads: stacked) == 2)
        }

        /// When another column's head stands on the right-hand stem too, it is not this head's alone: the cheapest
        /// stem stands.
        @Test func aStemAnotherColumnStandsOnIsNotTaken() {
            let crowded = Self.heads + [CGPoint(x: 130, y: 165)]
            #expect(Self.chosen(Self.heads[2], heads: crowded) == 1)
        }

        /// A down-stem head placed 0.3pt left of its own stem sits on that stem's wrong side, but no other column's
        /// head stands on it: it keeps it rather than move to another voice's up-stem to its right.
        @Test func aWrongSideStemNoOtherColumnStandsOnIsKept() {
            let stems = [Self.stem(x: 100.3, from: 153, to: 170), Self.stem(x: 106.5, from: 171, to: 188)]
            let head = CGPoint(x: 100, y: 170)
            #expect(Self.chosen(head, heads: [head], stems: stems) == 0)
        }

        /// The vector reading places heads exactly and is left as it was.
        @Test func vectorStemsAreLeftToTheCheapestChoice() {
            #expect(Self.chosen(Self.heads[2], stems: Self.stems(raster: false)) == 1)
        }
    }
#endif
