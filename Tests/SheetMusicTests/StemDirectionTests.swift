#if os(macOS)
    @testable import SheetMusicLayout
    @testable import SheetMusicUI
    import Testing

    /// `StemDirectionRule` is MuseScore's `ChordLayout::computeAutoStemDirection`: the notes are paired from the
    /// outside in, and the first pair not balanced about the middle line decides; a chord balanced all the way in goes
    /// down. Steps count up from the middle line.
    @Suite("StemDirectionRule")
    struct StemDirectionTests {
        @Test("Single note below middle line → stem up")
        func belowMiddle() {
            guard #available(macOS 15.0, *) else { return }
            #expect(StemDirectionRule.direction(for: [-3]) == .up)
        }

        @Test("Single note above middle line → stem down")
        func aboveMiddle() {
            guard #available(macOS 15.0, *) else { return }
            #expect(StemDirectionRule.direction(for: [3]) == .down)
        }

        /// MuseScore's `computeUp` reads `computeAutoStemDirection(...) > 0` as up, so the tie it returns (0) is down.
        @Test("Single note on middle line → stem down (MuseScore's tie)")
        func onMiddle() {
            guard #available(macOS 15.0, *) else { return }
            #expect(StemDirectionRule.direction(for: [0]) == .down)
        }

        @Test("Chord balanced about the middle line all the way in → stem down")
        func chordBalanced() {
            guard #available(macOS 15.0, *) else { return }
            #expect(StemDirectionRule.direction(for: [-2, 0, 2]) == .down)
            #expect(StemDirectionRule.direction(for: [-4, -1, 1, 4]) == .down)
        }

        @Test("Chord [0, 3] → stem down")
        func chordMedianOnePointFive() {
            guard #available(macOS 15.0, *) else { return }
            #expect(StemDirectionRule.direction(for: [0, 3]) == .down)
        }

        @Test("Chord [1, 2] → stem down")
        func chordMedianPositive() {
            guard #available(macOS 15.0, *) else { return }
            #expect(StemDirectionRule.direction(for: [1, 2]) == .down)
        }

        /// The outermost pair decides, not the median: one note far below outweighs two just above (MuseScore's
        /// distances 3 and −2 sum to 1, up), where the median, 2, said down.
        @Test("The outermost pair decides, not the median")
        func outermostPairDecides() {
            guard #available(macOS 15.0, *) else { return }
            #expect(StemDirectionRule.direction(for: [-3, 2, 2]) == .up)
            #expect(StemDirectionRule.direction(for: [-5, 1, 2]) == .up)
        }

        /// A balanced outer pair hands the decision to the next pair in: −4 + 4 ties, −3 + 1 sends it up.
        @Test("A balanced outer pair hands the decision inward")
        func balancedPairMovesInward() {
            guard #available(macOS 15.0, *) else { return }
            #expect(StemDirectionRule.direction(for: [-4, -3, 1, 4]) == .up)
            #expect(StemDirectionRule.direction(for: [-4, -1, 3, 4]) == .down)
        }

        /// The steps are paired in staff order whatever order they come in, as MuseScore's notes are
        /// (`Chord::sortNotes`, `noteIsBefore`).
        @Test("Steps are paired in staff order")
        func unsortedSteps() {
            guard #available(macOS 15.0, *) else { return }
            #expect(StemDirectionRule.direction(for: [2, -3, 2]) == .up)
        }

        /// A chord with no notes is a rest, which MuseScore sends up outside a beam (`ChordLayout::computeUp`).
        @Test("Empty input → up")
        func emptyDefault() {
            guard #available(macOS 15.0, *) else { return }
            #expect(StemDirectionRule.direction(for: []) == .up)
        }
    }
#endif
