#if SHEET_MUSIC_HAS_APPLE_PLATFORM_TEST_SUPPORT
    import CoreGraphics
    import Foundation
    @testable import SheetMusicCore
    @testable import SheetMusicPDF
    import Testing

    /// At 72 dpi one pixel is one point. A raster "3" at page point (100, 150) of a 200-pt page with a 10-pt staff
    /// space has a 19-pt em: its ink spans x 100...110.5 and its middle is row 43.
    struct RasterTupletBracketsTests {
        static let transform = PageTransform(dpi: 72, widthPx: 200, heightPx: 200, deskewDegrees: 0)

        static let digit = TextGlyph(
            text: "3", fontName: "", fontSize: 19, renderedSize: 19, origin: CGPoint(x: 100, y: 150), bbox: .zero,
            pageIndex: 0, detectedFromRaster: true,
        )

        static func page(ink rects: [(x: Range<Int>, y: Range<Int>)]) -> GrayBitmap {
            var pixels = [UInt8](repeating: 255, count: 200 * 200)
            for rect in rects {
                for y in rect.y {
                    for x in rect.x {
                        pixels[y * 200 + x] = 0
                    }
                }
            }
            return GrayBitmap(pixels: pixels, width: 200, height: 200, dpi: 72)
        }

        static func segments(_ rects: [(x: Range<Int>, y: Range<Int>)]) -> [PathSegment] {
            RasterTupletBrackets.segments(
                digits: [digit], bitmap: page(ink: rects), transform: transform, staffSpacingPt: 10,
            )
        }

        static let leftArm = (x: 60 ..< 97, y: 43 ..< 44)
        static let rightArm = (x: 114 ..< 150, y: 43 ..< 44)
        static let leftHook = (x: 60 ..< 61, y: 43 ..< 53)
        static let rightHook = (x: 149 ..< 150, y: 43 ..< 53)

        @Test func twoHookedArmsBecomeTheBracketTheImporterReads() {
            let paths = Self.segments([Self.leftArm, Self.rightArm, Self.leftHook, Self.rightHook])
            #expect(paths.filter { $0.kind == .horizontal }.count == 2)
            #expect(paths.filter { $0.kind == .vertical }.count == 2)
            #expect(paths.filter { !$0.detectedFromRaster }.isEmpty)
            let span = PDFImporter.bracketSpan(
                digit: Self.digit, paths: paths, spatium: 10, pageIndex: 0, hooksHangDown: true,
            )
            // Each end sits at its one-pixel hook's middle, as a vector path puts it.
            #expect(span == 60.5 ... 149.5)
            // …and each arm at its one-pixel row's middle, 43.5, page y 200 − 43.5, flush with the hook's top edge at
            // row 43 as the ink is: the row index alone put it half a point above the hook.
            let arms = paths.filter { $0.kind == .horizontal }.map { Double($0.rect.midY) }
            #expect(arms == [156.5, 156.5])
        }

        /// A two-pixel line ends a whole pixel in from its ink's outer edge.
        @Test func theSpanEndsAtTheHooksMiddle() {
            let paths = Self.segments([
                (x: 60 ..< 97, y: 43 ..< 45), (x: 114 ..< 150, y: 43 ..< 45),
                (x: 60 ..< 62, y: 43 ..< 53), (x: 148 ..< 150, y: 43 ..< 53),
            ])
            let span = PDFImporter.bracketSpan(
                digit: Self.digit, paths: paths, spatium: 10, pageIndex: 0, hooksHangDown: true,
            )
            #expect(span == 61 ... 149)
        }

        /// Ledger lines or stray strokes beside a number have no hooks.
        @Test func armsWithoutHooksAreNoBracket() {
            #expect(Self.segments([Self.leftArm, Self.rightArm]).isEmpty)
        }

        /// A beam is half a staff space thick, a bracket line a tenth.
        @Test func aThickLineIsNoArm() {
            let thickLeft = (x: 60 ..< 97, y: 41 ..< 46)
            let thickRight = (x: 114 ..< 150, y: 41 ..< 46)
            let hooks = [(x: 60 ..< 61, y: 41 ..< 53), (x: 149 ..< 150, y: 41 ..< 53)]
            #expect(Self.segments([thickLeft, thickRight] + hooks).isEmpty)
        }

        @Test func oneArmIsNoBracket() {
            #expect(Self.segments([Self.leftArm, Self.leftHook]).isEmpty)
        }

        /// A stroke leaving the arm's end for longer than two staff spaces is a stem, not a hook.
        @Test func aStemAtTheArmsEndIsNoHook() {
            let stems = [(x: 60 ..< 61, y: 43 ..< 80), (x: 149 ..< 150, y: 43 ..< 80)]
            #expect(Self.segments([Self.leftArm, Self.rightArm] + stems).isEmpty)
        }
    }
#endif
