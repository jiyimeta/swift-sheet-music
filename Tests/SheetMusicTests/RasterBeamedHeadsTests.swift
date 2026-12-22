#if SHEET_MUSIC_HAS_APPLE_PLATFORM_TEST_SUPPORT
    import CoreGraphics
    import Foundation
    import SheetMusicCore
    @testable import SheetMusicPDF
    import Testing

    /// Black noteheads the raster detector missed at the foot of a beamed stem (`RasterFrontEnd.addingBeamedHeads`).
    /// The fixture is one raster measure of a MuseScore 4 render: a triplet bar whose second half the detector found
    /// stems, a beam and a number for, but no heads.
    struct RasterBeamedHeadsTests {
        typealias Base = PDFImporterTupletMarkTests

        static let spacing: CGFloat = 4.75

        static func stem(x: CGFloat, from lo: CGFloat, to hi: CGFloat) -> PathSegment {
            var stem = Base.seg(.vertical, x: x, y: lo, h: hi - lo)
            stem.detectedFromRaster = true
            return stem
        }

        static func head(x: CGFloat, y: CGFloat) -> ClassifiedGlyph {
            ClassifiedGlyph(
                geometry: GlyphGeometry(
                    origin: CGPoint(x: x, y: y), advance: 5.6, renderedSize: 5.2, pageIndex: 0, fontSize: 0,
                ),
                semantic: .noteheadBlack,
            )
        }

        /// The detected head of the first half, on a stem down to a beam under the staff.
        static let detected = [head(x: 2037, y: 765)]
        static let firstHalf: [PathSegment] = [
            stem(x: 2037.7, from: 750, to: 766),
            Base.beam(xLo: 2018, xHi: 2037, yLo: 750, yHi: 753, fromRaster: true),
        ]
        /// The second half: three stems up to a beam above the staff, with no heads detected. MuseScore drew the
        /// heads at (2047, 763), (2057, 763) and (2066, 760).
        static let secondHalf: [PathSegment] = [
            stem(x: 2053.5, from: 764, to: 778),
            stem(x: 2063.3, from: 764, to: 777),
            stem(x: 2072.5, from: 761, to: 777),
            Base.beam(xLo: 2053, xHi: 2072, yLo: 774, yHi: 778, fromRaster: true),
        ]

        /// The staff the measure stands on, its lines read as long raster horizontals.
        static let staff: [PathSegment] = [756, 760.75, 765.5, 770.25, 775].map {
            var line = Base.seg(.horizontal, x: 1900, y: $0, w: 300)
            line.detectedFromRaster = true
            return line
        }

        static func added(_ glyphs: [ClassifiedGlyph], _ paths: [PathSegment]) -> [CGPoint] {
            let completed = RasterFrontEnd.addingBeamedHeads(glyphs, paths: Self.staff + paths, spacing: spacing)
            return completed.dropFirst(glyphs.count).map(\.geometry.origin)
        }

        @Test func aStemUpToABeamWithNoHeadGetsABlackHeadLeftOfItsFoot() {
            let origins = Self.added(Self.detected, Self.firstHalf + Self.secondHalf)
            let drawn = [CGPoint(x: 2047, y: 763), CGPoint(x: 2057, y: 763), CGPoint(x: 2066, y: 760)]
            #expect(origins.count == 3)
            for (origin, truth) in zip(origins, drawn) {
                #expect(abs(origin.x - truth.x) < 1.5 && abs(origin.y - truth.y) < 0.6, "\(origin) vs \(truth)")
            }
        }

        @Test func aStemDownToABeamWithNoHeadGetsABlackHeadAtItsFoot() {
            let group = [
                Self.stem(x: 1990.4, from: 750, to: 766),
                Self.stem(x: 2008.5, from: 750, to: 766),
                Base.beam(xLo: 1990, xHi: 2008, yLo: 750, yHi: 753, fromRaster: true),
            ]
            let origins = Self.added([], group)
                + Self.added(Self.detected + [Self.head(x: 2008, y: 765)], group + Self.firstHalf)
            // Alone, no black head on the page says how large one is drawn, so nothing is added.
            #expect(origins.count == 1)
            if let origin = origins.first {
                #expect(abs(origin.x - 1989) < 1.5 && abs(origin.y - 765) < 0.6, "\(origin)")
            }
        }

        /// A "beam" only one vertical reaches is a slur, a bracket or a hairpin the raster reader took for one: on
        /// `Now_is_the_time` such a vertical put a quarter note after the last note of four measures.
        @Test func aVerticalAloneOnItsBeamGetsNoHead() {
            let lone = [
                Self.stem(x: 2100, from: 760, to: 777),
                Base.beam(xLo: 2095, xHi: 2140, yLo: 775, yHi: 779, fromRaster: true),
            ]
            #expect(Self.added(Self.detected, lone).isEmpty)
        }

        /// A sharp inside a beamed group: its two uprights are verticals of a stem's length that reach the beam, and
        /// they would vouch for each other, but they stand inside the detected sharp.
        @Test func aSharpsUprightsUnderABeamGetNoHead() {
            let sharp = ClassifiedGlyph(
                geometry: GlyphGeometry(
                    origin: CGPoint(x: 2058, y: 765), advance: 4.6, renderedSize: 9.5, pageIndex: 0, fontSize: 0,
                ),
                semantic: .accidentalSharp,
            )
            let group = [
                Self.stem(x: 2053.5, from: 764, to: 778),
                Self.stem(x: 2059.5, from: 762, to: 776),
                Self.stem(x: 2062, from: 763, to: 777),
                Self.stem(x: 2072.5, from: 761, to: 777),
                Base.beam(xLo: 2053, xHi: 2072, yLo: 774, yHi: 778, fromRaster: true),
            ]
            let heads = Self.detected + [Self.head(x: 2047, y: 763), Self.head(x: 2066, y: 760), sharp]
            #expect(Self.added(heads, group).isEmpty)
        }

        /// A rehearsal mark's box above the staff: its sides share its top edge like two stems a beam, but their foot
        /// is two and a half spaces above the top line, where no head goes.
        @Test func aBoxAboveTheStaffGetsNoHead() {
            let box = [
                Self.stem(x: 2067.6, from: 787, to: 803),
                Self.stem(x: 2075.1, from: 787, to: 802),
                Base.beam(xLo: 2067, xHi: 2075, yLo: 801, yHi: 803, fromRaster: true),
            ]
            #expect(Self.added(Self.detected, box).isEmpty)
        }

        @Test func aVerticalWithABeamAtBothEndsOrAtNeitherGetsNoHead() {
            let crossed = [
                Self.stem(x: 2060, from: 755, to: 775),
                Base.beam(xLo: 2050, xHi: 2070, yLo: 773, yHi: 777, fromRaster: true),
                Base.beam(xLo: 2050, xHi: 2070, yLo: 753, yHi: 757, fromRaster: true),
            ]
            let bare = [Self.stem(x: 2100, from: 760, to: 775)]
            #expect(Self.added(Self.detected, crossed + bare).isEmpty)
        }
    }
#endif
