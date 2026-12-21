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
    }
#endif
