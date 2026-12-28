#if SHEET_MUSIC_HAS_APPLE_PLATFORM_TEST_SUPPORT
    import CoreGraphics
    import Foundation
    import SheetMusicCore
    @testable import SheetMusicPDF
    import Testing

    /// A clef that changes the clef in force mid-staff is read only on its reference line (`ClefPlacement`).
    @Suite("PDF import clef placement")
    struct PDFImporterClefPlacementTests {
        /// Staff lines 4pt apart, so a half-step is 2pt: the bottom line is position 0, the top line 8.
        private static let lines: [CGFloat] = [500, 504, 508, 512, 516]

        /// The height of `position` half-steps above the bottom line.
        private static func y(_ position: CGFloat) -> CGFloat {
            500 + position * 2
        }

        private static func glyph(_ semantic: SMuFLSemantic, x: CGFloat, at position: CGFloat = 0) -> ClassifiedGlyph {
            ClassifiedGlyph(
                geometry: GlyphGeometry(origin: CGPoint(x: x, y: y(position)), advance: 4, pageIndex: 0, fontSize: 16),
                semantic: semantic,
            )
        }

        private static func measure(_ xRange: ClosedRange<CGFloat>, _ glyphs: [ClassifiedGlyph]) -> ImportMeasure {
            ImportMeasure(
                xRange: xRange, glyphs: glyphs, leadingBarline: nil, trailingBarline: nil, staffYLines: lines,
            )
        }

        /// The clef events of a two-measure staff: measure 0 opens with `opening`, then holds `first`; measure 1
        /// holds `second`.
        private static func clefs(
            opening: ClassifiedGlyph, first: [ClassifiedGlyph], second: [ClassifiedGlyph] = [],
        ) -> [String] {
            let staff = ImportStaff(
                staff: SheetMusicPDF.Staff(pageIndex: 0, yLines: lines, xRange: 50 ... 550, barlineCandidates: []),
                measures: [
                    measure(50 ... 300, [opening] + first),
                    measure(300 ... 550, second + [glyph(.noteheadBlack, x: 500, at: 4)]),
                ],
            )
            return PDFImporter.scoreStateEvents(staff: staff, texts: []).compactMap {
                guard case let .clefChange(clef, atMeasureIndex: index) = $0 else { return nil }
                return "\(clef.concertClefType)@\(index)"
            }
        }

        private static let treble = glyph(.clefG, x: 55, at: 2)

        // MARK: - The reference lines

        /// A small mid-staff G clef's origin was measured up to 0.70 half-step under its line, so these allow 0.9; a
        /// clef in the next space, a full half-step off, is refused.
        @Test func gAndFFamiliesSitOnTheSecondAndFourthLines() {
            for semantic: SMuFLSemantic in [.clefG, .clefG8vb, .clefG8va, .clefG15ma, .clefG15mb] {
                for on: CGFloat in [2, 1.3, 2.8] {
                    #expect(ClefPlacement.sitsOnReferenceLine(semantic, y: Self.y(on), staffYLines: Self.lines))
                }
                for off: CGFloat in [1, 3, 6] {
                    #expect(!ClefPlacement.sitsOnReferenceLine(semantic, y: Self.y(off), staffYLines: Self.lines))
                }
            }
            for semantic: SMuFLSemantic in [.clefF, .clefF8va, .clefF8vb, .clefF15ma, .clefF15mb] {
                for on: CGFloat in [6, 5.2, 6.8] {
                    #expect(ClefPlacement.sitsOnReferenceLine(semantic, y: Self.y(on), staffYLines: Self.lines))
                }
                for off: CGFloat in [5, 7, 2, 16] {
                    #expect(!ClefPlacement.sitsOnReferenceLine(semantic, y: Self.y(off), staffYLines: Self.lines))
                }
            }
        }

        /// Soprano to baritone: a C clef may stand on any of the five lines, never in a space or between.
        @Test func aCClefSitsOnAnyLine() {
            for line: CGFloat in [0, 2, 4, 6, 8] {
                #expect(ClefPlacement.sitsOnReferenceLine(.clefC, y: Self.y(line + 0.2), staffYLines: Self.lines))
            }
            for off: CGFloat in [3.5, 2.5, 4.5, 3, 9, -1] {
                #expect(!ClefPlacement.sitsOnReferenceLine(.clefC, y: Self.y(off), staffYLines: Self.lines))
            }
        }

        @Test func aPercussionClefAndUnknownLinesAreNotJudged() {
            #expect(ClefPlacement.sitsOnReferenceLine(.clefPercussion, y: Self.y(3.5), staffYLines: Self.lines))
            #expect(ClefPlacement.sitsOnReferenceLine(.clefC, y: Self.y(3.5), staffYLines: []))
        }

        // MARK: - Where it applies

        /// `スコア/ニコニコ動画流星群_3.mscz`: a false trailing C clef midway between the 3rd line and the space below.
        @Test func aTrailingClefBetweenLineAndSpaceIsNoChange() {
            let read = Self.clefs(opening: Self.treble, first: [
                Self.glyph(.noteheadWhole, x: 100, at: 5), Self.glyph(.clefC, x: 280, at: 3.5),
            ])
            #expect(read == ["G@0"])
        }

        @Test func aTrailingClefOnItsLineIsStillTheNextMeasuresChange() {
            let read = Self.clefs(opening: Self.treble, first: [
                Self.glyph(.noteheadWhole, x: 100, at: 5), Self.glyph(.clefC, x: 280, at: 4),
            ])
            #expect(read == ["G@0", "C@1"])
            let bass = Self.clefs(opening: Self.treble, first: [
                Self.glyph(.noteheadWhole, x: 100, at: 5), Self.glyph(.clefF, x: 280, at: 6.2),
            ])
            #expect(bass == ["G@0", "F@1"])
        }

        /// `スコア/Problem.mscz`: a small treble clef change whose origin the detector put 0.70 half-step under the
        /// 2nd line is still the change.
        @Test func aSmallTrebleChangeBelowItsLineIsStillTheChange() {
            let read = Self.clefs(opening: Self.glyph(.clefG8vb, x: 55, at: 2), first: [
                Self.glyph(.noteheadWhole, x: 100, at: 5), Self.glyph(.clefG, x: 280, at: 1.3),
            ])
            #expect(read == ["G8vb@0", "G@1"])
        }

        /// The treble clef's curl one space up, on the 3rd-line space, is off its line.
        @Test func aTrailingTrebleClefInASpaceIsNoChange() {
            let read = Self.clefs(opening: Self.glyph(.clefF, x: 55, at: 6), first: [
                Self.glyph(.noteheadWhole, x: 100, at: 5), Self.glyph(.clefG, x: 280, at: 3),
            ])
            #expect(read == ["F@0"])
        }

        @Test func aMidMeasureClefOffItsLineChangesNoNote() {
            let notes = [
                Self.treble, Self.glyph(.noteheadBlack, x: 100), Self.glyph(.clefF, x: 150, at: 4.5),
                Self.glyph(.noteheadBlack, x: 200),
            ]
            let read = PDFImporter.decodePitches(
                measure: Self.measure(50 ... 300, notes), activeClef: Clef(concertClefType: "G"),
                activeKey: KeySignature(concertKey: 0),
            ).map(\.midi)
            #expect(read == [64, 64])
            #expect(Self.clefs(opening: Self.treble, first: Array(notes.dropFirst())) == ["G@0"])
        }

        @Test func aLeadingClefPastTheFirstMeasureMustSitOnItsLine() {
            let first = [Self.glyph(.noteheadBlack, x: 100, at: 4)]
            #expect(Self.clefs(opening: Self.treble, first: first, second: [Self.glyph(.clefF, x: 310, at: 6)])
                == ["G@0", "F@1"])
            #expect(Self.clefs(opening: Self.treble, first: first, second: [Self.glyph(.clefF, x: 310, at: 7)])
                == ["G@0"])
        }

        /// A staff's opening clef is never refused: without it the staff falls back to treble.
        @Test func aStaffsOpeningClefIsReadWherever() {
            #expect(Self.clefs(opening: Self.glyph(.clefF, x: 55, at: 7), first: []) == ["F@0"])
        }
    }
#endif
