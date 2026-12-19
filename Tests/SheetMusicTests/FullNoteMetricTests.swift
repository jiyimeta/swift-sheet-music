#if SHEET_MUSIC_HAS_APPLE_PLATFORM_TEST_SUPPORT
    import Foundation
    @testable import SheetMusicCore
    import Testing

    /// The full-note family counts what the legacy first-note, first-staff percentages cannot see. Each case below
    /// is one the legacy metric scores as perfect, or cannot score at all.
    struct FullNoteMetricTests {
        static func chord(_ pitches: [Int], _ duration: NoteDuration = .quarter) -> VoiceElement {
            .chord(Chord(duration: duration, notes: ChordNotes(pitches.map { Note(pitch: $0, tpc: 14) })))
        }

        /// One part; `staves[staff][measure]` is that measure's single voice.
        static func score(_ staves: [[[VoiceElement]]]) -> Score {
            let built = staves.map { measures in
                Staff(measures: measures.map { Measure(voices: [Voice(elements: $0)]) })
            }
            let part = Part(id: "1", instrument: Instrument(id: "x"), staves: IdentifiedArray(built))
            return Score(division: 480, parts: [part])
        }

        /// One part per inner array; `parts[part][staff]` is that staff's single measure.
        static func parts(_ parts: [[[VoiceElement]]]) -> Score {
            var ids = EIDAllocator(actor: 42)
            var built: [Part] = []
            for (index, staves) in parts.enumerated() {
                let staffList = staves.map { Staff(measures: [Measure(voices: [Voice(elements: $0)])]) }
                built.append(Part(
                    id: "\(index)", instrument: Instrument(id: "x\(index)"), staves: IdentifiedArray(staffList),
                ))
            }
            var score = Score(division: 480, parts: IdentifiedArray(built))
            score.assignMissingIDs(using: &ids)
            return score
        }

        /// Two parts braced together and read as one two-staff part: the notes are all there, and the grouping is
        /// the summary row's business, not this metric's.
        @Test func twoPartsReadAsOneGrandStaffLoseNoNotes() {
            let truth = Self.parts([[[Self.chord([72])]], [[Self.chord([67])]], [[Self.chord([48])]]])
            let read = Self.parts([[[Self.chord([72])], [Self.chord([67])]], [[Self.chord([48])]]])
            let evaluation = ScoreSemanticMetrics.fullNoteEvaluation(truth: truth, read: read)
            #expect(evaluation.counts == .init(truth: 3, read: 3, strict: 3, onset: 3, bag: 3))
            #expect(evaluation.detail.hasSuffix("staves=3/3 pairing=index"))
        }

        /// A staff lost from the middle is skipped, not paired with its neighbor — whichever part holds the fewest
        /// notes. Part pairing leaves the truth's sparsest part out (here the first) and shifts the rest.
        @Test func aLostStaffInTheMiddleDoesNotShiftTheStavesAfterIt() {
            let truth = Self.parts([
                [[Self.chord([72])]],
                [[Self.chord([67]), Self.chord([65]), Self.chord([64])]],
                [[Self.chord([48]), Self.chord([50])]],
            ])
            let read = Self.parts([[[Self.chord([72])]], [[Self.chord([48]), Self.chord([50])]]])
            let evaluation = ScoreSemanticMetrics.fullNoteEvaluation(truth: truth, read: read)
            #expect(evaluation.counts == .init(truth: 6, read: 3, strict: 3, onset: 3, bag: 3))
            #expect(evaluation.pairing == [.init(truth: 0, read: 0), .init(truth: 2, read: 1)])
            #expect(evaluation.partPaired.strict == 2)
            #expect(evaluation.detail == "partStrict=2 partF1=0.4444 staves=3/2 pairing=0:0,2:1")
        }

        /// Notes in a staff the truth leaves empty cost precision there and nowhere else.
        @Test func strayNotesInAnEmptyStaffCostOnlyPrecision() {
            let truth = Self.parts([[[Self.chord([72])]], [[]], [[Self.chord([48])]]])
            let read = Self.parts([[[Self.chord([72])]], [[Self.chord([60])]], [[Self.chord([48])]]])
            let evaluation = ScoreSemanticMetrics.fullNoteEvaluation(truth: truth, read: read)
            #expect(evaluation.counts == .init(truth: 2, read: 3, strict: 2, onset: 2, bag: 2))
            #expect(evaluation.detail.hasSuffix("pairing=index"))
        }

        @Test func aDroppedChordMemberCostsRecallWhereTheFirstNoteMetricSeesNothing() {
            let truth = Self.score([[[Self.chord([60, 64, 67]), Self.chord([62])]]])
            let read = Self.score([[[Self.chord([60]), Self.chord([62])]]])
            let legacy = ScoreSemanticMetrics.measureAlignedPitchMatch(scoreA: truth, scoreB: read)
            #expect(legacy.pos.m == legacy.pos.c)
            let full = ScoreSemanticMetrics.fullNoteCounts(truth: truth, read: read)
            #expect(full == .init(truth: 4, read: 2, strict: 2, onset: 2, bag: 2))
        }

        @Test func aMissingSecondStaffStaysInTheDenominator() {
            let truth = Self.score([[[Self.chord([72])]], [[Self.chord([48])]]])
            let read = Self.score([[[Self.chord([72])]]])
            let full = ScoreSemanticMetrics.fullNoteCounts(truth: truth, read: read)
            #expect(full == .init(truth: 2, read: 1, strict: 1, onset: 1, bag: 1))
            #expect(full.strictF1 == 2.0 / 3.0)
        }

        @Test func aWrongValueKeepsTheOnsetButLosesTheStrictMatch() {
            let truth = Self.score([[[Self.chord([60]), Self.chord([62])]]])
            let read = Self.score([[[Self.chord([60]), Self.chord([62], .half)]]])
            let full = ScoreSemanticMetrics.fullNoteCounts(truth: truth, read: read)
            #expect(full == .init(truth: 2, read: 2, strict: 1, onset: 2, bag: 2))
        }

        /// A barline read where there is none moves every later note into the next measure: nothing matches by
        /// measure and onset, and the bag still shows every notehead was read.
        @Test func aShiftedMeasureKeepsOnlyTheBag() {
            let truth = Self.score([[[Self.chord([60])], [Self.chord([62])]]])
            let read = Self.score([[[], [Self.chord([60])], [Self.chord([62])]]])
            let full = ScoreSemanticMetrics.fullNoteCounts(truth: truth, read: read)
            #expect(full == .init(truth: 2, read: 2, strict: 0, onset: 0, bag: 2))
        }

        @Test func everyVoiceAndTupletMemberHasItsOwnOnset() {
            let third = Fraction(numerator: 1, denominator: 12)
            let measure = Measure(voices: [
                Voice(elements: [
                    Self.chord([60], .fraction(third)), Self.chord([62], .fraction(third)),
                    Self.chord([64], .fraction(third)),
                    .locationShift(delta: Fraction(numerator: 1, denominator: 4)), Self.chord([65]),
                ]),
                Voice(elements: [Self.chord([48], .half)]),
            ])
            let onsets = ScoreSemanticMetrics.fullNotes(measure).map(\.onset)
            #expect(onsets == [
                Fraction(numerator: 0, denominator: 1), third, Fraction(numerator: 1, denominator: 6),
                Fraction(numerator: 1, denominator: 2), Fraction(numerator: 0, denominator: 1),
            ])
        }

        @Test func aMeasureRestHasNoNotesAndEndsItsVoice() {
            let measure = Measure(voices: [Voice(elements: [.rest(duration: .measure)])])
            #expect(ScoreSemanticMetrics.fullNotes(measure).isEmpty)
        }

        @Test func twoEmptySidesHaveNoF1() {
            let empty = ScoreSemanticMetrics.FullNoteCounts()
            #expect(empty.strictF1 == nil)
            #expect(ScoreSemanticMetrics.FullNoteCounts(truth: 3).strictF1 == 0)
        }

        /// A reading that threw keeps its truth notes in the totals and its zero in the mean — the population the
        /// headline number averages over is the corpus, not whatever happened to parse.
        @Test @MainActor func aFailedFileStaysInTheFullNoteDenominator() {
            var totals = MSCZGroundTruthSweep.Totals()
            MSCZGroundTruthSweep.recordFullNotes(
                .init(truth: 4, read: 4, strict: 4, onset: 4, bag: 4), tag: "[t][ok]", failed: false,
                totals: &totals,
            )
            MSCZGroundTruthSweep.recordFullNotes(
                .init(truth: 4), tag: "[t][threw]", failed: true, totals: &totals,
            )
            #expect(totals.fullNotes == .init(truth: 8, read: 4, strict: 4, onset: 4, bag: 4))
            #expect(totals.fullNoteF1s == [1, 0])
            let line = MSCZGroundTruthSweep.summaryLine(mode: .raster, totals: totals)
            #expect(line.contains("fullRecall=0.5000"))
            #expect(line.contains("fullPrecision=1.0000"))
            #expect(line.contains("fullMacroF1=0.5000"))
        }

        @Test @MainActor func anEmptySweepPrintsNoFullNoteScore() {
            let line = MSCZGroundTruthSweep.summaryLine(mode: .raster, totals: MSCZGroundTruthSweep.Totals())
            #expect(line.contains("fullRecall=n/a"))
            #expect(line.contains("fullMacroF1=n/a"))
        }

        @Test func aFailedRowSaysSo() {
            let row = ScoreSemanticMetrics.fullNoteRow(tag: "[t]", counts: .init(truth: 2), failed: true)
            #expect(row == "[t] truth=2 read=0 strict=0 onset=0 bag=0 f1=0.0000 failed=1")
        }
    }
#endif
