#if SHEET_MUSIC_HAS_APPLE_PLATFORM_TEST_SUPPORT
    import CoreGraphics
    import Foundation
    @testable import SheetMusicPDF
    import Testing

    /// `Problem`'s drum staff: a sixteenth triplet whose sloped bracket stands above three stem-down notes, the first
    /// a hi-hat X head. The bracket's left hook is a short vertical right over the hi-hat, inside its stem window.
    struct PDFImporterStemReachTests {
        static let spatium: CGFloat = 4.717
        static let hiHat = CGPoint(x: 127.71, y: 134.68)

        static func vertical(x: CGFloat, from low: CGFloat, to high: CGFloat) -> PathSegment {
            PathSegment(
                kind: .vertical,
                rect: CGRect(x: x, y: low, width: 0, height: high - low),
                lineWidth: 0.5,
                pageIndex: 0,
            )
        }

        /// The hi-hat's own down-stem, meeting the X head at a corner 0.52 sp below its origin.
        static let ownStem = vertical(x: 128.02, from: 98.15, to: 132.24)
        /// The bracket's left hook, hanging from its arm 1.37 sp above the head.
        static let hook = vertical(x: 127.95, from: 141.13, to: 145.84)

        /// The own stem stands right of the head's origin and pays the wrong-side penalty: 6.75 against the hook's
        /// 6.69 before the hook was ranked out of reach.
        @Test func aBracketHookAboveAnXHeadIsNotItsStem() throws {
            let chosen = try #require(PDFImporter.nearestStem(
                toX: Self.hiHat.x, noteY: Self.hiHat.y, stems: [Self.hook, Self.ownStem], spatium: Self.spatium,
            ))
            #expect(chosen.stem == Self.ownStem)
        }

        /// Out of reach ranks a vertical last; it does not take it away. A whole-note chord or a head whose own stem
        /// stands past the window reads through the one vertical left to it.
        @Test func aVerticalOutOfReachIsStillTheLastResort() throws {
            let chosen = try #require(PDFImporter.nearestStem(
                toX: Self.hiHat.x, noteY: Self.hiHat.y, stems: [Self.hook], spatium: Self.spatium,
            ))
            #expect(chosen.stem == Self.hook)
        }
    }
#endif
