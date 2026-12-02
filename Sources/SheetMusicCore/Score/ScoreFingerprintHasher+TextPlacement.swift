import SheetMusicFoundation

extension FNV1a {
    /// The Style's text positions, BY OCCUPANTS: tag 141 for a role's `positionAbove`, 142 for its `positionBelow`,
    /// each followed by the role's raw value and the two coordinates. A role with no position feeds nothing, so a score
    /// whose Style holds none hashes as it did before the Style entered the walk.
    ///
    /// The roles are walked in `TextPlacementRole.allCases` order, never the styles' own dictionary, whose order is
    /// seeded per process; the raw value is the wire's spelling of the role, already frozen by intent 99. The role's
    /// `placement` stays out — `Score.stableFingerprint`'s doc comment says why.
    mutating func combineOccupied(_ styles: TextPlacementStyles) {
        for role in TextPlacementRole.allCases {
            let style = styles[role]
            combineOccupiedPosition(style.positionAbove, of: role, tag: 141)
            combineOccupiedPosition(style.positionBelow, of: role, tag: 142)
        }
    }

    /// A position with a non-finite coordinate feeds nothing: the encoder does not write one and the layout reads the
    /// role's default in its place (`TextPlacementStyles.position(for:side:)`), so it does not survive a save, and a
    /// copy that hashed it would disagree with its own reload.
    private mutating func combineOccupiedPosition(_ position: ScoreOffset?, of role: TextPlacementRole, tag: Int) {
        guard let position, position.x.isFinite, position.y.isFinite else { return }
        combine(tag)
        combine(role.rawValue)
        combine(position.x)
        combine(position.y)
    }
}
