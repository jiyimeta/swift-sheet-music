#if SHEET_MUSIC_HAS_APPLE_PLATFORM_TEST_SUPPORT
    import CoreGraphics
    import Foundation
    import SheetMusicCore
    @testable import SheetMusicPDF
    import Testing

    /// A clef drawn between a measure's notes changes the staff from there on: the notes after it read under it, and
    /// so does the next measure, which does not draw it again.
    @Suite("PDF import mid-measure clefs")
    struct PDFImporterMidMeasureClefTests {
        /// Staff lines 5pt apart; the bottom line, y 490, is E4 under the treble clef and G2 under the bass clef.
        private static let lines: [CGFloat] = [490, 495, 500, 505, 510]
        /// The 4th line, where a bass clef's origin sits (`ClefPlacement`).
        private static let fLine: CGFloat = 505

        private static func glyph(_ semantic: SMuFLSemantic, x: CGFloat, y: CGFloat = 490) -> ClassifiedGlyph {
            ClassifiedGlyph(
                geometry: GlyphGeometry(origin: CGPoint(x: x, y: y), advance: 5, pageIndex: 0, fontSize: 20),
                semantic: semantic,
            )
        }

        private static func measure(_ xRange: ClosedRange<CGFloat>, _ glyphs: [ClassifiedGlyph]) -> ImportMeasure {
            ImportMeasure(
                xRange: xRange, glyphs: glyphs, leadingBarline: nil, trailingBarline: nil, staffYLines: lines,
            )
        }

        private static func pitches(_ glyphs: [ClassifiedGlyph], opening: String = "G") -> [Int] {
            PDFImporter.decodePitches(
                measure: measure(50 ... 300, glyphs), activeClef: Clef(concertClefType: opening),
                activeKey: KeySignature(concertKey: 0),
            ).map(\.midi)
        }

        @Test func aClefBetweenTheNotesChangesTheNotesAfterIt() {
            let read = Self.pitches([
                Self.glyph(.clefG, x: 60), Self.glyph(.noteheadBlack, x: 100),
                Self.glyph(.clefF, x: 150, y: Self.fLine), Self.glyph(.noteheadBlack, x: 200),
            ])
            #expect(read == [64, 43])
        }

        @Test func anAccidentalAfterTheChangeReadsUnderTheNewClef() {
            let read = Self.pitches([
                Self.glyph(.noteheadBlack, x: 100), Self.glyph(.clefF, x: 150, y: Self.fLine),
                Self.glyph(.accidentalSharp, x: 190), Self.glyph(.noteheadBlack, x: 200),
            ])
            #expect(read == [64, 44])
        }

        /// The courtesy clef before the barline is the next measure's change, not this one's.
        @Test func aClefAfterTheLastNoteLeavesThisMeasureAlone() {
            let read = Self.pitches([
                Self.glyph(.noteheadBlack, x: 100), Self.glyph(.noteheadBlack, x: 200),
                Self.glyph(.clefF, x: 250, y: Self.fLine),
            ])
            #expect(read == [64, 64])
        }

        /// Opens in the bass clef, because a percussion staff is anchored like a treble one: from the treble clef the
        /// misread would not show.
        @Test func aPercussionClefBetweenTheNotesIsNoChange() {
            let read = Self.pitches([
                Self.glyph(.noteheadBlack, x: 100), Self.glyph(.clefPercussion, x: 150),
                Self.glyph(.noteheadBlack, x: 200),
            ], opening: "F")
            #expect(read == [43, 43])
        }

        @Test func theChangeHoldsIntoTheNextMeasure() {
            let staff = ImportStaff(
                staff: SheetMusicPDF.Staff(pageIndex: 0, yLines: Self.lines, xRange: 50 ... 550, barlineCandidates: []),
                measures: [
                    Self.measure(50 ... 300, [
                        Self.glyph(.clefG, x: 60), Self.glyph(.noteheadBlack, x: 100),
                        Self.glyph(.clefF, x: 150, y: Self.fLine), Self.glyph(.noteheadBlack, x: 200),
                    ]),
                    Self.measure(300 ... 550, [Self.glyph(.noteheadBlack, x: 350)]),
                ],
            )
            let clefs: [String] = PDFImporter.scoreStateEvents(staff: staff, texts: []).compactMap {
                guard case let .clefChange(clef, atMeasureIndex: index) = $0 else { return nil }
                return "\(clef.concertClefType)@\(index)"
            }
            #expect(clefs == ["G@0", "F@1"])
        }
    }
#endif
