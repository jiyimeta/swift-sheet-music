#if SHEET_MUSIC_HAS_APPLE_PLATFORM_TEST_SUPPORT
    import CoreGraphics
    import Foundation
    @testable import SheetMusicCore
    @testable import SheetMusicPDF
    import Testing

    /// A raster vertical that is only an accidental's stroke is not a stem, so a chord with a natural keeps its own
    /// up-stem instead of the natural's right stroke beside it (`私らしく生きてみたい`, 2026-12-21).
    ///
    /// Every verdict is bound to a `let` before `#expect` sees it: `#expect(Self.f(spatium: 5, …))` can expand to a
    /// `__checkFunctionCall` overload that discards the call's result and passes whatever it returns.
    struct PDFImporterAccidentalStrokeTests {
        /// A chord a third apart with an accidental on its lower head, at `spatium`.
        struct Fixture {
            let spatium: CGFloat
            let lines: [CGFloat]
            let lower: CGFloat
            let upper: CGFloat
            let accidentalX: CGFloat = 80
            let headX: CGFloat
            let glyphs: [ClassifiedGlyph]

            init(spatium: CGFloat, accidental: SMuFLSemantic?, headOffsetInSpaces: CGFloat) {
                let lines = (0 ..< 5).map { 100 + CGFloat($0) * spatium }
                let lower = lines[2]
                let upper = lines[2] + spatium
                let headX = accidentalX + headOffsetInSpaces * spatium
                self.spatium = spatium
                self.lines = lines
                self.lower = lower
                self.upper = upper
                self.headX = headX
                var glyphs = [lower, upper].map {
                    Self.glyph(.noteheadBlack, x: headX, y: $0, spatium: spatium)
                }
                if let accidental {
                    glyphs.append(Self.glyph(accidental, x: accidentalX, y: lower, spatium: spatium))
                }
                self.glyphs = glyphs.sorted { $0.geometry.origin.x < $1.geometry.origin.x }
            }

            static func glyph(_ semantic: SMuFLSemantic, x: CGFloat, y: CGFloat, spatium: CGFloat) -> ClassifiedGlyph {
                ClassifiedGlyph(
                    geometry: GlyphGeometry(
                        origin: CGPoint(x: x, y: y), advance: 2 * spatium,
                        renderedSize: 2.8 * spatium, pageIndex: 0, fontSize: 0,
                    ),
                    semantic: semantic,
                )
            }

            func vertical(x: CGFloat, from minY: CGFloat, to maxY: CGFloat, raster: Bool = true) -> PathSegment {
                PathSegment(
                    kind: .vertical, rect: CGRect(x: x, y: minY, width: 0, height: maxY - minY),
                    lineWidth: 0.6, pageIndex: 0, quad: nil, detectedFromRaster: raster,
                )
            }

            func isStem(_ path: PathSegment) -> Bool {
                let measure = ImportMeasure(xRange: 0 ... 200, glyphs: glyphs, staffYLines: lines)
                return PDFImporter.isStem(in: measure, path, noteheads: glyphs, spatium: spatium)
            }

            /// The natural's right stroke as measured there: 0.7 sp right of its origin, from 1.6 sp below the
            /// lower head to just under the upper one.
            var stroke: PathSegment {
                vertical(x: accidentalX + 0.7 * spatium, from: lower - 1.6 * spatium, to: upper - 0.02 * spatium)
            }

            /// The chord's own up-stem, at the noteheads' right edge, from the lower head to past the upper one.
            var upStem: PathSegment {
                vertical(x: headX + 1.28 * spatium, from: lower, to: upper + 3.5 * spatium)
            }
        }

        static func natural(spatium: CGFloat = 5) -> Fixture {
            Fixture(spatium: spatium, accidental: .accidentalNatural, headOffsetInSpaces: 0.92)
        }

        @Test func aNaturalsStrokeBesideItsChordIsNotAStem() {
            let fixture = Self.natural()
            let taken = fixture.isStem(fixture.stroke)
            #expect(!taken)
        }

        /// What makes the stroke dangerous: with no natural detected, the same vertical passes as a stem — a head
        /// sits at its end and it is within the attach window.
        @Test func withoutTheNaturalTheStrokeWouldPassAsAStem() {
            let fixture = Fixture(spatium: 5, accidental: nil, headOffsetInSpaces: 0.92)
            let taken = fixture.isStem(fixture.stroke)
            #expect(taken)
        }

        /// The chord's lower head attaches to its own up-stem, which the stroke out-scored before (it sits 0.22 sp
        /// from the head's origin, the up-stem 1.28 sp).
        @Test func theLowerHeadAttachesToItsOwnUpStem() throws {
            let fixture = Self.natural()
            let stems = [fixture.stroke, fixture.upStem].filter { fixture.isStem($0) }
            let found = PDFImporter.nearestStem(
                toX: fixture.headX, noteY: fixture.lower, stems: stems, spatium: fixture.spatium,
            )
            let chosen = try #require(found)
            #expect(chosen.stem.rect.midX == fixture.upStem.rect.midX)
        }

        /// A stem at the noteheads' left edge — a down-stem — stays a stem even when it is short enough to lie
        /// within the natural's height: it is right of the natural's box.
        @Test func aShortDownStemAtTheNoteheadsEdgeIsKept() {
            let fixture = Self.natural()
            let downStem = fixture.vertical(
                x: fixture.headX, from: fixture.lower - 1.6 * fixture.spatium, to: fixture.upper,
            )
            let taken = fixture.isStem(downStem)
            #expect(taken)
        }

        /// A sharp's right stroke on a small staff, 0.85 sp right of its origin with the notehead at 1.2 sp.
        @Test func aSharpsStrokeOnASmallStaffIsNotAStem() {
            let fixture = Fixture(spatium: 3.3, accidental: .accidentalSharp, headOffsetInSpaces: 1.2)
            let stroke = fixture.vertical(
                x: fixture.accidentalX + 0.85 * fixture.spatium,
                from: fixture.lower - 1.5 * fixture.spatium, to: fixture.upper - 0.03 * fixture.spatium,
            )
            let taken = fixture.isStem(stroke)
            #expect(!taken)
        }

        /// The vector path is untouched: there an accidental is a glyph and never a path, so a vector vertical is
        /// judged as before.
        @Test func aVectorVerticalIsJudgedAsBefore() {
            let fixture = Self.natural()
            let stroke = fixture.stroke.rect
            let vector = fixture.vertical(x: stroke.midX, from: stroke.minY, to: stroke.maxY, raster: false)
            let taken = fixture.isStem(vector)
            #expect(taken)
        }
    }
#endif
