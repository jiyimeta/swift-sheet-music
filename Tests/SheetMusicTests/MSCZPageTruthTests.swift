#if SHEET_MUSIC_HAS_APPLE_PLATFORM_TEST_SUPPORT
    @testable import SheetMusicCore
    import Testing

    /// The page-faithful truth: what a perfect reader of the page produces, where the page cannot say what the score
    /// sounds like.
    @MainActor
    @Suite("MSCZ sweep page-faithful truth")
    struct MSCZPageTruthTests {
        private static func note(_ pitch: Int, head: String? = nil) -> Note {
            var note = Note(pitch: pitch, tpc: 14)
            note.headType = head
            return note
        }

        private static func staff(
            _ notes: [Note], group: String = "pitched", clef: Clef? = nil,
        ) -> SheetMusicCore.Staff {
            let chords = notes.map { VoiceElement.chord(Chord(duration: .quarter, notes: [$0])) }
            let elements = (clef.map { [VoiceElement.clef($0)] } ?? []) + chords
            return SheetMusicCore.Staff(group: group, measures: [Measure(voices: [Voice(elements: elements)])])
        }

        private static func pitches(_ score: Score) -> [[Int]] {
            score.parts.flatMap(\.staves).map { staff in
                staff.measures.flatMap(\.voices).flatMap { Array($0.elements) }.flatMap { element -> [Int] in
                    guard case let .chord(chord) = element else { return [] }
                    return chord.notes.map(\.pitch)
                }
            }
        }

        /// A B♭ part is printed a tone above its sound, and the page does not say it transposes.
        @Test func aTransposingPartIsExpectedAtItsWrittenPitch() {
            let part = Part(
                id: "tpt", instrument: Instrument(id: "tpt", transposeDiatonic: -1, transposeChromatic: -2),
                staves: [Self.staff([Self.note(58), Self.note(60)])],
            )
            let page = MSCZGroundTruthSweep.pageTruth(Score(division: 480, parts: [part]))
            #expect(Self.pitches(page.score) == [[60, 62]])
            #expect(page.transposed == MSCZStaffNoteCount(staves: 1, notes: 2))
            #expect(!page.isSounding)
        }

        /// An octave-transposing bass printed in plain bass clef reads an octave above its sound; printed with the
        /// decorated bass clef it reads at its sound, as the importer resolves that clef.
        @Test func onlyTheDecoratedBassClefKeepsAnOctaveTransposingPartAtItsSound() {
            let bass = Instrument(id: "bass", transposeDiatonic: -7, transposeChromatic: -12)
            let decorated = Clef(concertClefType: "F8vb", transposingClefType: "F8va")
            let parts: IdentifiedArray<Part> = [
                Part(id: "plain", instrument: bass, staves: [Self.staff([Self.note(40)])]),
                Part(id: "decorated", instrument: bass, staves: [Self.staff([Self.note(40)], clef: decorated)]),
            ]
            let page = MSCZGroundTruthSweep.pageTruth(Score(division: 480, parts: parts))
            #expect(Self.pitches(page.score) == [[52], [40]])
            #expect(page.transposed == MSCZStaffNoteCount(staves: 1, notes: 1))
        }

        /// Two drums drawn on the same line with the same notehead are one drum on the page; a drum the kit does not
        /// list keeps its key.
        @Test func aDrumIsExpectedAsTheOneTheImporterReadsWhereTheKitDrawsIt() {
            let kit: [Int: DrumsetEntry] = [
                35: DrumsetEntry(name: "kick 2", head: "normal", line: 7, voiceIndex: 1, stem: 2),
                36: DrumsetEntry(name: "kick", head: "normal", line: 7, voiceIndex: 1, stem: 2),
                42: DrumsetEntry(name: "hat", head: "cross", line: -1, voiceIndex: 0, stem: 1),
            ]
            let notes = [Self.note(35), Self.note(36), Self.note(42, head: "cross"), Self.note(81)]
            let drums = Part(
                id: "drums", instrument: Instrument(id: "drumset", useDrumset: true, drumset: kit),
                staves: [Self.staff(notes, group: "percussion")],
            )
            let page = MSCZGroundTruthSweep.pageTruth(Score(division: 480, parts: [drums]))
            #expect(Self.pitches(page.score) == [[36, 36, 42, 81]])
            #expect(page.drums == MSCZStaffNoteCount(staves: 1, notes: 1))
            #expect(page.transposed == MSCZStaffNoteCount())
        }

        /// MuseScore's custom head group draws the kit's own glyph: a cross where that glyph is an X, as `Problem`'s
        /// claves draw `noteheadXBlack`, and a round head otherwise.
        @Test func aCustomHeadedDrumIsExpectedWithTheHeadItsKitDraws() {
            let kit: [Int: DrumsetEntry] = [
                75: DrumsetEntry(
                    name: "claves", head: "custom", line: 0, voiceIndex: 0, stem: 1,
                    noteheads: DrumsetNoteheads(quarter: "noteheadXBlack"),
                ),
                69: DrumsetEntry(
                    name: "cabasa", head: "custom", line: 0, voiceIndex: 0, stem: 1,
                    noteheads: DrumsetNoteheads(quarter: "noteheadDiamondBlack"),
                ),
            ]
            let notes = [Self.note(75, head: "custom"), Self.note(69, head: "custom")]
            let drums = Part(
                id: "drums", instrument: Instrument(id: "drumset", useDrumset: true, drumset: kit),
                staves: [Self.staff(notes, group: "percussion")],
            )
            let page = MSCZGroundTruthSweep.pageTruth(Score(division: 480, parts: [drums]))
            #expect(Self.pitches(page.score) == [[51, 50]])
        }

        /// Every head the importer reads as an X is expected as one: the circled X of a GM kit's open hi-hat and the
        /// X in a hollow head, by head group or as a custom head's glyph. Taken for round heads, an open hi-hat above
        /// the staff was expected as a high tom.
        @Test func everyXHeadIsExpectedAsACross() {
            let kit: [Int: DrumsetEntry] = [
                46: DrumsetEntry(name: "open hat", head: "xcircle", line: -1, voiceIndex: 0, stem: 1),
                57: DrumsetEntry(name: "crash 2", head: "withx", line: -1, voiceIndex: 0, stem: 1),
                59: DrumsetEntry(
                    name: "ride 2", head: "custom", line: -1, voiceIndex: 0, stem: 1,
                    noteheads: DrumsetNoteheads(quarter: "noteheadCircleX"),
                ),
                50: DrumsetEntry(name: "high tom", head: "normal", line: -1, voiceIndex: 0, stem: 1),
            ]
            let notes = [
                Self.note(46, head: "xcircle"), Self.note(57), Self.note(59, head: "custom"), Self.note(50),
            ]
            let drums = Part(
                id: "drums", instrument: Instrument(id: "drumset", useDrumset: true, drumset: kit),
                staves: [Self.staff(notes, group: "percussion")],
            )
            let page = MSCZGroundTruthSweep.pageTruth(Score(division: 480, parts: [drums]))
            #expect(Self.pitches(page.score) == [[42, 42, 42, 50]])
        }

        @Test func aScoreWithNeitherIsItsOwnPageTruth() {
            let part = Part(id: "piano", instrument: Instrument(id: "piano"), staves: [Self.staff([Self.note(60)])])
            let page = MSCZGroundTruthSweep.pageTruth(Score(division: 480, parts: [part]))
            #expect(Self.pitches(page.score) == [[60]])
            #expect(page.isSounding)
        }

        /// The summary carries the page-faithful score beside the sounding one, with the notes behind the gap.
        @Test func theSummaryReportsBothScores() {
            var totals = MSCZGroundTruthSweep.Totals()
            var truth = MSCZPageTruth(score: Score(division: 480, parts: []))
            truth.transposed = MSCZStaffNoteCount(staves: 1, notes: 4)
            MSCZGroundTruthSweep.recordFullNotes(
                .init(truth: 4, read: 4, strict: 0, onset: 0, bag: 4), tag: "[t][ok]", failed: false,
                page: (.init(truth: 4, read: 4, strict: 4, onset: 4, bag: 4), truth), totals: &totals,
            )
            let line = MSCZGroundTruthSweep.summaryLine(mode: .raster, totals: totals)
            #expect(line.contains("fullF1=0.0000"))
            #expect(line.contains("pageF1=1.0000"))
            #expect(line.contains("transposedStaves=1 transposedNotes=4"))
        }
    }
#endif
