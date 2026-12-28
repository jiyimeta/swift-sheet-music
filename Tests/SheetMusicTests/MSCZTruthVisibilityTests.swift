#if SHEET_MUSIC_HAS_APPLE_PLATFORM_TEST_SUPPORT
    @testable import SheetMusicCore
    import Testing

    /// The mscz sweep scores a reading against the truth the PDF prints: a part or staff MuseScore does not show is
    /// not in the PDF, so it is not in the truth either.
    @MainActor
    @Suite("MSCZ sweep truth visibility")
    struct MSCZTruthVisibilityTests {
        private static func part(_ id: String, visible: Bool = true, staves: [Bool] = [true]) -> Part {
            Part(
                id: id, instrument: Instrument(id: id, longName: id),
                staves: IdentifiedArray(staves.map { Staff(isVisibleInScore: $0) }), isVisibleInScore: visible,
            )
        }

        @Test func aPartTheScoreDoesNotShowIsNotInTheTruth() {
            let score = Score(division: 480, parts: [
                Self.part("lead"), Self.part("pad", visible: false), Self.part("bass"),
            ])
            let truth = MSCZGroundTruthSweep.visibleTruth(score)
            #expect(truth.parts.map(\.id) == ["lead", "bass"])
        }

        @Test func aStaffTheScoreDoesNotShowIsNotInTheTruth() {
            let score = Score(division: 480, parts: [
                Self.part("piano", staves: [true, false]), Self.part("organ", staves: [false]),
            ])
            let truth = MSCZGroundTruthSweep.visibleTruth(score)
            #expect(truth.parts.map(\.id) == ["piano"])
            #expect(truth.parts.first?.staves.count == 1)
        }

        /// A note made invisible leaves the truth; a chord left with no note stays as a rest of its length.
        @Test func aNoteTheScoreDoesNotDrawIsNotInTheTruth() {
            func note(_ pitch: Int, visible: Bool = true) -> Note {
                var note = Note(pitch: pitch, tpc: 14)
                note.visible = visible
                return note
            }
            let measure = Measure(voices: [Voice(elements: [
                .chord(Chord(duration: .quarter, notes: [note(60), note(64, visible: false)])),
                .chord(Chord(duration: .half, notes: [note(67, visible: false)])),
                .chord(Chord(duration: .quarter, notes: [note(72)])),
            ])])
            var part = Self.part("lead")
            part.staves.mapValues { staff in
                var staff = staff
                staff.measures = [measure]
                return staff
            }
            let truth = MSCZGroundTruthSweep.visibleTruth(Score(division: 480, parts: [part]))
            let elements = truth.parts.first?.staves.first?.measures.first?.voices.first?.elements
            let chords = Array(elements ?? []).compactMap { element -> Chord? in
                guard case let .chord(chord) = element else { return nil }
                return chord
            }
            #expect(chords.map { $0.notes.map(\.pitch) } == [[60], [], [72]])
            #expect(chords.map(\.duration) == [.quarter, .half, .quarter])
        }
    }
#endif
