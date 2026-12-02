import SheetMusicFoundation

/// Writes the score Style's default position for one text role on one side, in spatium units; nil clears it so the
/// role's built-in default shows again.
///
/// This is the score-wide counterpart of `SetTextOffset`: where that command moves one text, this one moves every
/// text of the role that carries no offset of its own. It writes `score.style.textPlacement[role].positionAbove` or
/// `positionBelow` — the same fields the `<…PosAbove>` / `<…PosBelow>` Style rows decode into — and nothing else, so
/// the role's placement and the other side's position are carried through as they were.
///
/// The Style belongs to no one element, so the command has no target to refuse. Its `affectedLocation` is the first
/// slot of bar 0 on the canonical staff, the address `TextElementProperties.anchor` gives a rehearsal mark.
public struct SetTextPlacementStyle: EditCommand {
    let role: TextPlacementRole
    let side: Placement
    let position: ScoreOffset?

    public init(role: TextPlacementRole, side: Placement, position: ScoreOffset?) {
        self.role = role
        self.side = side
        self.position = position
    }

    public var affectedLocation: VoiceElementID {
        TextElementProperties.anchor(of: .rehearsalMark(measureIndex: 0))
    }

    /// The Style's own value for `role` on `side`; nil when it is not authored.
    static func current(role: TextPlacementRole, side: Placement, in score: Score) -> ScoreOffset? {
        let style = score.style.textPlacement[role]
        return side == .above ? style.positionAbove : style.positionBelow
    }

    @discardableResult
    public func apply(to score: inout Score, ids: inout EIDAllocator) throws -> any EditCommand {
        let old = Self.current(role: role, side: side, in: score)
        var style = score.style.textPlacement[role]
        if side == .above {
            style.positionAbove = position
        } else {
            style.positionBelow = position
        }
        score.style.textPlacement[role] = style
        return SetTextPlacementStyle(role: role, side: side, position: old)
    }
}
