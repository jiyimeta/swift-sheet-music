#if SHEET_MUSIC_HAS_APPLE_PLATFORM_TEST_SUPPORT
    @testable import SheetMusicCore
    @testable import SheetMusicPDF
    import Testing

    /// A note tied across a barline keeps its source's pitch, accidental included, which the page does not redraw.
    struct PDFImporterTiePitchTests {
        private static func note(
            _ pitch: Int, tpc: Int, forward: Bool = false, back: Bool = false, accidental: Accidental? = nil,
        ) -> Note {
            var note = Note(pitch: pitch, tpc: tpc)
            note.tieForward = forward ? 1 : nil
            note.tieBack = back ? 1 : nil
            note.accidental = accidental
            return note
        }

        /// Two bars, one chord each, the first tied into the second; the pass's result for the second.
        private static func continuation(from first: [Note], to second: [Note]) -> [Int] {
            let bars = [first, second].map { notes in
                Measure(voices: [Voice(elements: [.chord(Chord(duration: .half, notes: ChordNotes(notes)))])])
            }
            var parts = [Part(
                id: "piano", instrument: Instrument(id: "piano"),
                staves: [SheetMusicCore.Staff(measures: bars)],
            )]
            PDFImporter.propagateTiePitches(parts: &parts)
            guard case let .chord(chord) = parts[0].staves[0].measures[1].voices[0].elements[0] else { return [] }
            return chord.notes.map(\.pitch)
        }

        /// 私らしく: a D♮ and G♯ dyad under six sharps, tied over the barline, read back as D♯ from the key signature.
        @Test func aChordTiedOverTheBarlineKeepsItsNatural() {
            let pitches = Self.continuation(
                from: [Self.note(62, tpc: 16, forward: true), Self.note(68, tpc: 22, forward: true)],
                to: [Self.note(63, tpc: 23, back: true), Self.note(68, tpc: 22, back: true)],
            )
            #expect(pitches == [62, 68])
        }

        /// Only the note on the source's own step adopts it: a tied-back member with no source on its step keeps its
        /// pitch.
        @Test func aChordMemberOnAnotherStepIsLeftAlone() {
            // The F♯ comes first: a wrong adoption there would not collide with a pitch already in the chord, which
            // `ChordNotes.updateNote` rolls back.
            let pitches = Self.continuation(
                from: [Self.note(62, tpc: 16, forward: true)],
                to: [Self.note(66, tpc: 20, back: true), Self.note(63, tpc: 23, back: true)],
            )
            #expect(pitches == [66, 62])
        }

        /// A continuation that carries its own accidental is read from it, not from the tie.
        @Test func aContinuationWithItsOwnAccidentalKeepsIt() {
            let pitches = Self.continuation(
                from: [Self.note(62, tpc: 16, forward: true), Self.note(68, tpc: 22, forward: true)],
                to: [Self.note(63, tpc: 23, back: true, accidental: .sharp), Self.note(68, tpc: 22, back: true)],
            )
            #expect(pitches == [63, 68])
        }

        /// A single note adopts its source across the barline when it sits on the source's step: ギブス's E♭ read back
        /// as E♮.
        @Test func aSingleNoteTieAdoptsItsSource() {
            let pitches = Self.continuation(
                from: [Self.note(63, tpc: 11, forward: true)],
                to: [Self.note(64, tpc: 18, back: true)],
            )
            #expect(pitches == [63])
        }

        /// A single note on another step is not the source held on: a tie joins one step, so the curve was something
        /// else.
        @Test func aSingleNoteOnAnotherStepIsLeftAlone() {
            let pitches = Self.continuation(
                from: [Self.note(63, tpc: 11, forward: true)],
                to: [Self.note(62, tpc: 16, back: true)],
            )
            #expect(pitches == [62])
        }
    }
#endif
