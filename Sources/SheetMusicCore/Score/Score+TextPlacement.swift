import SheetMusicFoundation

/// What the layout uses to place one engraved text: its placement role and side, the Style's position for them, and
/// the text's own authored offset and auto-place flag.
public struct TextPlacementReading: Sendable, Equatable {
    public let role: TextPlacementRole
    /// The side the layout places the text on: its own placement, else the Style's, else the role's default.
    public let side: Placement
    /// The Style's position for `role` and `side`: the score's override, or MuseScore's default.
    public let styledPosition: ScoreOffset
    /// The text's own authored offset, which replaces the styled position rather than adding to it.
    public let offset: ScoreOffset?
    /// The text's own authored auto-place flag.
    public let autoplace: Bool?

    /// Where the layout puts the text's baseline, relative to its staff edge.
    public var effectivePosition: ScoreOffset {
        offset ?? styledPosition
    }
}

extension Score {
    /// The placement reading of `text`, or nil when the text is absent.
    public func textPlacement(of text: ScoreTextID) -> TextPlacementReading? {
        guard let properties = TextElementProperties.current(text, in: self) else { return nil }
        let role: TextPlacementRole
        switch text {
        case .lyric:
            role = .lyrics
        case let .staffText(_, style):
            role = TextPlacementRole(isSystemText: style == .systemText)
        case let .harmony(anchor):
            guard let harmony = SetChordSymbol.current(at: anchor, in: self) else { return nil }
            role = TextPlacementRole(harmony: harmony)
        case .rehearsalMark:
            role = .rehearsalMark
        }
        let side = style.textPlacement.side(for: role, element: properties)
        return TextPlacementReading(
            role: role, side: side,
            styledPosition: style.textPlacement.position(for: role, side: side),
            offset: properties.offset, autoplace: properties.autoplace,
        )
    }
}
