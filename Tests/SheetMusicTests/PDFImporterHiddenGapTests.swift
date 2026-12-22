#if SHEET_MUSIC_HAS_APPLE_PLATFORM_TEST_SUPPORT
    import CoreGraphics
    import Foundation
    @testable import SheetMusicCore
    @testable import SheetMusicPDF
    import Testing

    /// A voice of a two-voice measure that resumes after a stretch it never wrote (MuseScore lets a second voice drop
    /// its rests) is split at the gap, not closed by stretching one of its notes.
    struct PDFImporterHiddenGapTests {
        private let fourFour = TimeSignature(numerator: 4, denominator: 4)

        /// A note at `onset` (whole notes) on a bar spaced 240 pt to the whole note from x = 100, page space (y up),
        /// staff midline at 500: upper-voice notes sit well above it with their stems up, lower-voice notes below.
        private func note(
            _ duration: NoteDuration, at onset: Double, upper: Bool, pitch: Int = 42,
        ) -> RhythmElement {
            RhythmElement(
                chord: Chord(duration: duration, notes: [Note(pitch: pitch, tpc: 14)]),
                x: CGFloat(100 + 240 * onset), y: upper ? 560 : 470,
                stemDirection: upper ? .up : .down, beamGroup: nil,
            )
        }

        /// The lower voice of every two-voice bar here: four kick quarters.
        private var kicks: [RhythmElement] {
            [0, 0.25, 0.5, 0.75].map { note(.quarter, at: $0, upper: false, pitch: 36) }
        }

        private func reconcile(_ elements: [RhythmElement]) -> [RhythmElement] {
            PDFImporter.reconcileMeasureDurations(
                elements: elements, timeSignature: fourFour, spatium: 5, staffMidY: 500,
            )
        }

        /// `Problem`'s hi-hats: two eighths and six 16ths, then nothing over beat 3 but the kick, then two more
        /// 16ths. The voice is a quarter short, and the only single-note repair is an eighth stretched to a dotted
        /// quarter, which would put every hi-hat after it late.
        private var hiHatsWithAGap: [RhythmElement] {
            [note(.eighth, at: 0, upper: true), note(.eighth, at: 0.125, upper: true)]
                + [0.25, 0.3125, 0.375, 0.4375, 0.5, 0.5625, 0.8125, 0.9375].map {
                    note(.sixteenth, at: $0, upper: true)
                }
        }

        @Test func aVoiceThatResumesAfterAnUnwrittenStretchIsSplitThere() {
            let input = hiHatsWithAGap + kicks
            let out = reconcile(input)
            #expect(out.map(\.chord.duration) == input.map(\.chord.duration))
            let gaps = out.enumerated().compactMap { index, element in
                element.hiddenGapBefore.map { (index, $0) }
            }
            #expect(gaps.map(\.0) == [8])
            #expect(gaps.map(\.1) == [Fraction(numerator: 1, denominator: 4)])
        }

        /// Twelve 16ths and then nothing: a quarter short, which no single 16th can take up (it would be 5/16).
        @Test func aVoiceThatOnlyEndsEarlyTakesNoGap() {
            let hiHats = (0 ..< 12).map { note(.sixteenth, at: Double($0) / 16, upper: true) }
            let out = reconcile(hiHats + kicks)
            #expect(out.allSatisfy { $0.hiddenGapBefore == nil })
        }

        @Test func aOneVoiceMeasureTakesNoGap() {
            let out = reconcile(hiHatsWithAGap)
            #expect(out.allSatisfy { $0.hiddenGapBefore == nil })
        }

        /// Stretching the eighth just before the gap gives every note the onset the gap would, so the fit cannot
        /// choose between them, and the stretch, the repair the pass made before gaps existed, stays.
        @Test func aStretchThatGivesTheSameOnsetsStays() {
            let hiHats = [0, 0.0625, 0.125, 0.1875].map { note(.sixteenth, at: $0, upper: true) }
                + [note(.eighth, at: 0.25, upper: true)]
                + [0.625, 0.6875, 0.75, 0.8125, 0.875, 0.9375].map { note(.sixteenth, at: $0, upper: true) }
            let out = reconcile(hiHats + kicks)
            #expect(out.allSatisfy { $0.hiddenGapBefore == nil })
            #expect(out[4].chord.duration == NoteDuration.quarter.dotted(1))
        }

        /// The spacing puts the gap before a triplet's last note, where it would split the triplet in two.
        @Test func aGapNeverOpensInsideATuplet() {
            let triplet = NoteDuration.fraction(Fraction(numerator: 1, denominator: 12))
            var hiHats = [0, 0.125, 0.25].map { note(.eighth, at: $0, upper: true) }
                + [0.375, 0.4583, 0.7917].map { note(triplet, at: $0, upper: true) }
                + [note(.eighth, at: 0.875, upper: true)]
            for index in 3 ... 5 {
                hiHats[index].tupletRatio = (normal: 2, actual: 3)
            }
            let out = reconcile(hiHats + kicks)
            #expect(out[5].hiddenGapBefore == nil)
        }

        @Test func aGapIsWrittenAsALocationShiftAheadOfItsNote() {
            var hiHats = [note(.eighth, at: 0, upper: true, pitch: 40)]
                + [0.5, 0.5833, 0.6667].map { note(.eighth, at: $0, upper: true, pitch: 41) }
            for index in 1 ... 3 {
                hiHats[index].tupletRatio = (normal: 2, actual: 3)
            }
            hiHats[1].hiddenGapBefore = Fraction(numerator: 3, denominator: 8)
            let voices = PDFImporter.assignVoices(
                elements: hiHats + kicks, measureXRange: 90 ... 350, timeSignature: fourFour, staffMidY: 500,
            )
            let upper = voices[0].elements.values
            #expect(upper.count == 5)
            #expect(upper[1] == .locationShift(delta: Fraction(numerator: 3, denominator: 8)))
            #expect(voices[0].tupletSpans.map(\.startIndex) == [2])
            #expect(voices[0].tupletSpans.map(\.endIndex) == [4])
        }

        /// The geometry side-car finds each note by its index in the voice, which a gap's shift moves.
        @Test func theSideCarIndexCountsTheShift() {
            var elements = [0, 0.125, 0.75, 0.875].enumerated().map { index, onset in
                note(.eighth, at: onset, upper: true, pitch: 50 + index)
            } + kicks
            elements[2].hiddenGapBefore = Fraction(numerator: 1, denominator: 2)
            let voices = PDFImporter.assignVoices(
                elements: elements, measureXRange: 90 ... 350, timeSignature: fourFour, staffMidY: 500,
            )
            let placements = PDFImporter.voiceAssignment(
                elements: elements, staffMidY: 500, barLength: Fraction(numerator: 1, denominator: 1),
            )
            let indices = PDFImporter.voiceElementIndices(elements: elements, placements: placements)
            for (index, element) in elements.enumerated() {
                let placed = voices[placements[index].voice].elements.values[indices[index]]
                #expect(placed == .chord(element.chord))
            }
        }
    }
#endif
