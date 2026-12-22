#if SHEET_MUSIC_HAS_APPLE_PLATFORM_TEST_SUPPORT
    import CoreGraphics
    import Foundation
    @testable import SheetMusicPDF
    import Testing

    /// Beams shorter than `beamMinExtentInSpaces` (1.1 sp, 13.2 px here) but at least `beamletMinExtentInSpaces`
    /// (0.95 sp, 11.4 px). Each beam ink runs over x 102..<114, 12 px or 1.0 sp; a stem, where there is one, stands
    /// at its left end on x 100..<102, so the stem column is bridged and the interval is the same 12 px either way.
    struct RasterBeamletTests {
        typealias Base = RasterBeamTests

        static func beamlet(thickness: Int = 6) -> GrayBitmap {
            var bmp = Base.page()
            RasterTestBitmaps.hLine(&bmp, y: 80, x0: 102, x1: 114, thickness: thickness)
            return bmp
        }

        static func stem(_ bmp: inout GrayBitmap) {
            RasterTestBitmaps.vLine(&bmp, x: 100, y0: 80, y1: 130, thickness: 2)
        }

        /// `幕が上がる`'s 16th–8th–16th figure on a 3.75 pt staff: each 16th's beamlet is about 1.07 sp.
        @Test func aBeamletOnAStemIsKeptAndTheSameInkWithoutOneIsNot() {
            var onStem = Self.beamlet()
            Self.stem(&onStem)
            #expect(Base.beams(onStem).count == 1)
            #expect(Base.beams(Self.beamlet()).isEmpty)
        }

        /// `Yes_Forever`: an eighth rest's flag, whose stroke runs off it on a slant, holds no column long enough to be
        /// a stem.
        @Test func anEighthRestsFlagIsNotABeamlet() {
            var bmp = Self.beamlet()
            for row in 0 ..< 34 {
                RasterTestBitmaps.vLine(&bmp, x: 113 - row / 4, y0: 86 + row, y1: 87 + row, thickness: 1)
            }
            #expect(Base.beams(bmp).isEmpty)
        }

        /// `魅惑のバニラ`: a short third level is not a beamlet, even on a stem.
        @Test func aShortThreeLevelStackIsNotABeamlet() {
            var bmp = Self.beamlet(thickness: 24)
            Self.stem(&bmp)
            #expect(Base.beams(bmp).isEmpty)
        }

        /// Under `beamletMinExtentInSpaces` nothing is kept: 10 px is 0.83 sp.
        @Test func aStubUnderTheBeamletLengthIsNotKeptEvenOnAStem() {
            var bmp = Base.page()
            RasterTestBitmaps.hLine(&bmp, y: 80, x0: 102, x1: 112, thickness: 6)
            Self.stem(&bmp)
            #expect(Base.beams(bmp).isEmpty)
        }
    }
#endif
