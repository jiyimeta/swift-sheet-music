@testable import SheetMusicCore
import Testing

/// A part's transposition in the walk: the pair `SetPartTransposition` writes, by occupants (tag 143, fed for a part
/// whose pair is not (0, 0)). Beside the rest of the suite in `ScoreFingerprintTests` because that file is at its
/// length budget.
extension ScoreFingerprintTests {
    private static func transposed(
        _ diatonic: Int, _ chromatic: Int, partIndex: Int = 0, of base: Score,
    ) throws -> Score {
        var score = base
        try SetPartTransposition(partIndex: partIndex, diatonic: diatonic, chromatic: chromatic).apply(to: &score)
        return score
    }

    /// The one-part fixture with its part copied, so the same pair can sit on part 0 or on part 1.
    private static func twoParts() -> Score {
        var score = EditingFixtures.twoConsecutiveC4Chords()
        score.parts = IdentifiedArray(Array(score.parts) + [score.parts[0]])
        return score
    }

    /// What keeps the pins in `defaultsHashUnchanged` valid: no fixture they use holds a transposing part, and a part
    /// at (0, 0) feeds no byte.
    @Test("a score whose every part is at (0, 0) hashes as before")
    func untransposedPartsHashAsBefore() throws {
        for fixture in [EditingFixtures.parityFixture(), EditingFixtures.replayFixture()] {
            #expect(fixture.parts.allSatisfy {
                $0.instrument.transposeDiatonic == 0 && $0.instrument.transposeChromatic == 0
            })
        }
        let plain = EditingFixtures.twoConsecutiveC4Chords()
        let written = try Self.transposed(-1, -2, of: plain)
        #expect(written.stableFingerprint != plain.stableFingerprint)
        let cleared = try Self.transposed(0, 0, of: written)
        #expect(cleared.stableFingerprint == plain.stableFingerprint)
    }

    @Test("two scores differing only in one part's pair fingerprint differently")
    func pairMovesFingerprint() throws {
        let base = Self.twoParts()
        let bFlat = try Self.transposed(-1, -2, partIndex: 1, of: base)
        let none = base
        #expect(bFlat.stableFingerprint != none.stableFingerprint)
        let octave = try Self.transposed(-7, -12, partIndex: 1, of: base)
        #expect(octave.stableFingerprint != bFlat.stableFingerprint)
    }

    @Test("the same pair on part 0 and on part 1 fingerprints differently")
    func partIndexIsVisible() throws {
        let base = Self.twoParts()
        let first = try Self.transposed(-1, -2, partIndex: 0, of: base)
        let second = try Self.transposed(-1, -2, partIndex: 1, of: base)
        #expect(first.stableFingerprint != second.stableFingerprint)
    }

    @Test("applying then undoing setPartTransposition returns the original fingerprint")
    func partTranspositionUndoRestoresFingerprint() throws {
        let original = EditingFixtures.twoConsecutiveC4Chords()
        var score = original
        let inverse = try SetPartTransposition(partIndex: 0, diatonic: -1, chromatic: -2).apply(to: &score)
        #expect(score.stableFingerprint != original.stableFingerprint)
        try inverse.apply(to: &score)
        #expect(score.stableFingerprint == original.stableFingerprint)
    }

    @Test("the diatonic and the chromatic field are each in their own place")
    func fieldOrderMatters() throws {
        let base = EditingFixtures.twoConsecutiveC4Chords()
        let one = try Self.transposed(-1, -2, of: base)
        let other = try Self.transposed(-2, -1, of: base)
        #expect(one.stableFingerprint != other.stableFingerprint)
    }
}
