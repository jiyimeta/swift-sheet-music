#if SHEET_MUSIC_HAS_APPLE_PLATFORM_TEST_SUPPORT
    import Foundation
    @testable import SheetMusicPDF
    import Testing

    /// `ignore_regions_px`: the label glyphs that are neither a detector target nor background, carried to the
    /// trainer as boxes its heatmap loss skips (`Training/model/dataset.py`, `losses.focal`).
    struct OMRPrepIgnoreRegionTests {
        private let transform = PageTransform(dpi: 300, widthPx: 833, heightPx: 417, deskewDegrees: 0)

        @Test func onlyOutOfVocabularyGlyphsAndUnnamedRestsBecomeIgnoreRegions() {
            let page = OMRPrepTestPages.cleanWithClasses(
                ["unknownECA5", "unknownEAAF", "restOther", "stem", "staff5Lines", "fine", "noteheadBlack"],
                widthPt: 200, heightPt: 100, dpi: 300,
            )
            let regions = OMRPrepTargets.ignoreRegions(page: page, transform: transform, scale: 1)
            #expect(regions.count == 3)
            // The two lists never overlap: a class is a target or ignored or background, never two of them.
            let targets = OMRPrepTargets.glyphs(page: page, transform: transform, scale: 1).glyphs
            #expect(targets.map(\.className) == ["noteheadBlack"])
        }

        /// The box is the ink box under the same point map as the targets: [36, 68, 48, 76] pt at 300 dpi on a
        /// 417 px page is x 150...200, y 417 - 316.67 ... 417 - 283.33.
        @Test func aRegionIsTheInkBoxInTargetPixels() throws {
            let page = OMRPrepTestPages.cleanWithClasses(["unknownECA5"], widthPt: 200, heightPt: 100, dpi: 300)
            let box = try #require(OMRPrepTargets.ignoreRegions(page: page, transform: transform, scale: 1).first)
            let perPoint = 300.0 / 72.0
            let expected: [Double] = [150, 417 - 76 * perPoint, 200, 417 - 68 * perPoint]
            for (got, want) in zip(box, expected) {
                #expect(abs(got - want) < 1e-6)
            }
            let half = try #require(OMRPrepTargets.ignoreRegions(page: page, transform: transform, scale: 0.5).first)
            for (a, b) in zip(box, half) {
                #expect(abs(b - a / 2) < 1e-9)
            }
        }

        @Test func aPageWithoutRegionsWritesTheBytesItWroteBefore() throws {
            let json = try #require(String(bytes: OMRPrepSchema.encodeCanonical(.sample()), encoding: .utf8))
            #expect(!json.contains("ignore_regions_px"))
            var withRegions = OMRPrepPage.sample()
            withRegions.ignoreRegionsPx = [[1, 2, 3, 4]]
            let data = try OMRPrepSchema.encodeCanonical(withRegions)
            #expect(try JSONDecoder().decode(OMRPrepPage.self, from: data) == withRegions)
        }

        @Test func aPrepJSONFromBeforeTheFieldStillDecodes() throws {
            let old = try OMRPrepSchema.encodeCanonical(.sample())
            let decoded = try JSONDecoder().decode(OMRPrepPage.self, from: old)
            #expect(decoded.ignoreRegionsPx == nil)
        }
    }
#endif
