#if SHEET_MUSIC_HAS_APPLE_PLATFORM_TEST_SUPPORT
    import CoreGraphics
    import Foundation
    @testable import SheetMusicCore
    @testable import SheetMusicPDF
    import Testing

    /// Measure reconciliation balances each voice against the bar, so it has to split a two-voice measure into the
    /// same voices `assignVoices` builds from it — otherwise it "repairs" sums that no voice of the result has.
    struct PDFImporterReconcileVoiceTests {
        private func element(
            _ duration: NoteDuration, x: CGFloat, y: CGFloat, stem: StemDirection?, rest: Bool = false,
        ) -> RhythmElement {
            RhythmElement(
                chord: Chord(duration: duration, notes: rest ? [] : [Note(pitch: 71, tpc: 14)]),
                x: x, y: y, stemDirection: stem, beamGroup: nil,
            )
        }

        /// A drum-style 2/4 bar, page space (y up), staff midline at 500: the upper voice is an eighth rest just
        /// above the midline, then two hi-hats well above the staff; the lower voice is two kicks. Both voices
        /// already fill the bar. The hi-hats lift the mean y of the elements (513) over the rest (505), which is
        /// the case a split at the mean got wrong.
        private var drumBar: [RhythmElement] {
            [
                element(.eighth, x: 100, y: 505, stem: nil, rest: true),
                element(.eighth, x: 140, y: 560, stem: .up),
                element(.quarter, x: 180, y: 560, stem: .up),
                element(.quarter, x: 100, y: 470, stem: .down),
                element(.quarter, x: 180, y: 470, stem: .down),
            ]
        }

        @Test func anUpperRestBelowTheMeanYStaysInTheUpperVoice() {
            let input = drumBar
            let out = PDFImporter.reconcileMeasureDurations(
                elements: input,
                timeSignature: TimeSignature(numerator: 2, denominator: 4),
                spatium: 5,
                staffMidY: 500,
            )
            #expect(out.map(\.chord.duration) == input.map(\.chord.duration))
        }

        @Test func theVoicesBalancedAreTheVoicesAssigned() {
            let reconciled = PDFImporter.reconcileMeasureDurations(
                elements: drumBar,
                timeSignature: TimeSignature(numerator: 2, denominator: 4),
                spatium: 5,
                staffMidY: 500,
            )
            let voices = PDFImporter.assignVoices(
                elements: reconciled,
                measureXRange: 90 ... 220,
                timeSignature: TimeSignature(numerator: 2, denominator: 4),
                staffMidY: 500,
            )
            let sums = voices.map { voice in
                voice.elements.reduce(Fraction(numerator: 0, denominator: 1)) { sum, element in
                    guard case let .chord(chord) = element else { return sum }
                    return sum + chord.duration.asFraction
                }
            }
            #expect(sums == [Fraction(numerator: 1, denominator: 2), Fraction(numerator: 1, denominator: 2)])
        }
    }
#endif
