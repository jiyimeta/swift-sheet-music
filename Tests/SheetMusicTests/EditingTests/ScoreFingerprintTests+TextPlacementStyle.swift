@testable import SheetMusicCore
import Testing

/// The Style's text positions in the walk: the positions `SetTextPlacementStyle` writes, by occupants (tag 141 above,
/// 142 below), finite only. Beside the rest of the suite in `ScoreFingerprintTests` because that file is at its length
/// budget.
extension ScoreFingerprintTests {
    private static let raised = ScoreOffset(x: 0, y: -4)

    private static func styled(_ role: TextPlacementRole, _ side: Placement, _ position: ScoreOffset?) throws -> Score {
        var score = EditingFixtures.twoConsecutiveC4Chords()
        try SetTextPlacementStyle(role: role, side: side, position: position).apply(to: &score)
        return score
    }

    /// What keeps the pins in `defaultsHashUnchanged` valid: their fixtures' Style holds no position, and a Style
    /// whose only overrides are placements and fields outside `textPlacement` feeds no byte either.
    @Test("a Style holding no position hashes as before; its placement and other fields stay out")
    func styleWithoutPositionsHashesAsBefore() {
        let plain = EditingFixtures.parityFixture()
        #expect(plain.style.textPlacement == TextPlacementStyles())
        #expect(EditingFixtures.replayFixture().style.textPlacement == TextPlacementStyles())
        var restyled = plain
        restyled.style.textPlacement[.staffText].placement = .below
        restyled.style.textPlacement[.lyrics].placement = .above
        restyled.style.spatium = 2
        #expect(restyled.style != plain.style)
        #expect(restyled.stableFingerprint == plain.stableFingerprint)
    }

    @Test("a Style position write moves the fingerprint; restoring it brings the original back")
    func stylePositionWriteMovesFingerprint() throws {
        let original = EditingFixtures.twoConsecutiveC4Chords().stableFingerprint
        var written = EditingFixtures.twoConsecutiveC4Chords()
        let inverse = try SetTextPlacementStyle(role: .staffText, side: .above, position: Self.raised)
            .apply(to: &written)
        #expect(written.stableFingerprint != original)
        var restored = written
        try SetTextPlacementStyle(role: .staffText, side: .above, position: nil).apply(to: &restored)
        #expect(restored.stableFingerprint == original)
        var undone = written
        try inverse.apply(to: &undone)
        #expect(undone.stableFingerprint == original)
    }

    @Test("the same position above and below, and on two roles, hashes four ways")
    func sideAndRoleAreVisible() throws {
        let fingerprints = try [
            Self.styled(.staffText, .above, Self.raised),
            Self.styled(.staffText, .below, Self.raised),
            Self.styled(.systemText, .above, Self.raised),
            Self.styled(.systemText, .below, Self.raised),
        ].map(\.stableFingerprint)
        #expect(Set(fingerprints).count == 4)
    }

    @Test("a position's two coordinates are both in the hash, each in its own place")
    func coordinatesAreVisible() throws {
        let fingerprints = try [
            ScoreOffset(x: 1, y: 2), ScoreOffset(x: 2, y: 1), ScoreOffset(x: 1, y: 3),
        ].map { try Self.styled(.lyrics, .below, $0).stableFingerprint }
        #expect(Set(fingerprints).count == 3)
    }

    /// Neither the command nor the wire refuses a non-finite position, the encoder does not write one and the layout
    /// reads its role's default instead, so a hash that fed it would split a mirror from the copy a resync reloads.
    @Test("a position with a non-finite coordinate feeds nothing", arguments: [
        ScoreOffset(x: .nan, y: -4), ScoreOffset(x: 0, y: .infinity), ScoreOffset(x: -.infinity, y: .nan),
    ])
    func nonFinitePositionIsIgnored(position: ScoreOffset) throws {
        let finite = try Self.styled(.lyrics, .below, ScoreOffset(x: 0, y: 5))
        var withNonFinite = finite
        try SetTextPlacementStyle(role: .staffText, side: .above, position: position).apply(to: &withNonFinite)
        #expect(withNonFinite.style.textPlacement[.staffText].positionAbove != nil)
        #expect(withNonFinite.stableFingerprint == finite.stableFingerprint)
    }
}
