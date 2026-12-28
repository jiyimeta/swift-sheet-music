#if SHEET_MUSIC_HAS_APPLE_PLATFORM_TEST_SUPPORT
    import CoreGraphics
    import Foundation
    import SheetMusicCore
    @testable import SheetMusicPDF
    import Testing

    /// A system's staves share their meter. A staff whose signature came out as a lone digit — the detector kept
    /// the 4 of a 6/4 and missed the 6 — takes the signature the system's other staves read whole, rather than
    /// the lone digit's `n/4` fallback.
    struct PDFImporterSystemTimeTests {
        private func synthStaff() -> SheetMusicPDF.Staff {
            SheetMusicPDF.Staff(
                pageIndex: 0, yLines: [490, 495, 500, 505, 510], xRange: 50 ... 550, barlineCandidates: [],
            )
        }

        private func digit(_ n: Int, y: CGFloat) -> ClassifiedGlyph {
            ClassifiedGlyph(
                geometry: GlyphGeometry(origin: CGPoint(x: 60, y: y), advance: 5, pageIndex: 0, fontSize: 20),
                semantic: .timeSignatureDigit(n),
            )
        }

        private var rest: ClassifiedGlyph {
            ClassifiedGlyph(
                geometry: GlyphGeometry(origin: CGPoint(x: 150, y: 500), advance: 5, pageIndex: 0, fontSize: 20),
                semantic: .rest(.whole),
            )
        }

        /// One staff whose single measure opens with `digits` (numerator high at y 506, denominator at 494).
        private func staff(_ digits: [ClassifiedGlyph]) -> ImportStaff {
            ImportStaff(staff: synthStaff(), measures: [
                ImportMeasure(xRange: 50 ... 300, glyphs: digits + [rest], leadingBarline: nil, trailingBarline: nil),
            ])
        }

        private func stacked(_ numerator: Int, _ denominator: Int) -> ImportStaff {
            staff([digit(numerator, y: 506), digit(denominator, y: 494)])
        }

        private var loneFour: ImportStaff {
            staff([digit(4, y: 494)])
        }

        private func times(_ events: [ScoreStateEvent]) -> [[Int]] {
            events.compactMap {
                if case let .timeSignature(t, atMeasureIndex: _) = $0 { [t.numerator, t.denominator] } else { nil }
            }
        }

        @Test func aLoneDigitTakesTheSystemsSignature() {
            let events = PDFImporter.scoreStateEvents(
                staff: loneFour, texts: [], systemTime: [0: TimeSignature(numerator: 6, denominator: 4)],
            )
            #expect(times(events) == [[6, 4]])
        }

        /// With no signature from the system the fallback stands as it was.
        @Test func aLoneDigitWithoutASystemSignatureStaysItsFallback() {
            #expect(times(PDFImporter.scoreStateEvents(staff: loneFour, texts: [])) == [[4, 4]])
        }

        /// A staff that read both digits keeps its own reading.
        @Test func aStackedReadKeepsItsOwnSignature() {
            let events = PDFImporter.scoreStateEvents(
                staff: stacked(3, 4), texts: [], systemTime: [0: TimeSignature(numerator: 6, denominator: 4)],
            )
            #expect(times(events) == [[3, 4]])
        }

        /// Lone digits do not vote: two lone 4s read as 4/4 would otherwise outvote the one whole 6/4.
        @Test func theWholeReadsOutvoteLoneDigits() {
            let consensus = PDFImporter.systemTimeConsensus([loneFour, loneFour, stacked(6, 4)])
            #expect(consensus[0].map { [$0.numerator, $0.denominator] } == [6, 4])
        }

        @Test func theMostStavesWin() {
            let consensus = PDFImporter.systemTimeConsensus([stacked(6, 4), stacked(3, 4), stacked(6, 4)])
            #expect(consensus[0].map { [$0.numerator, $0.denominator] } == [6, 4])
        }

        /// A tie names no signature.
        @Test func aTieNamesNoSignature() {
            #expect(PDFImporter.systemTimeConsensus([stacked(6, 4), stacked(3, 4)])[0] == nil)
        }
    }
#endif
