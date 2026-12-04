import SheetMusicCore
import SheetMusicXMLTools

extension TextPlacementStyles {
    private static let fields: [(TextPlacementRole, String, String?)] = [
        (.lyrics, "lyrics", "lyricsPlacement"),
        (.staffText, "staffText", "staffTextPlacement"),
        (.systemText, "systemText", "systemTextPlacement"),
        (.rehearsalMark, "rehearsalMark", "rehearsalMarkPlacement"),
        (.harmonyA, "chordSymbolA", "harmonyPlacement"),
        (.harmonyB, "chordSymbolB", nil),
        (.romanNumeral, "romanNumeral", nil),
        (.nashvilleNumber, "nashvilleNumber", nil),
        (.expression, "expression", "expressionPlacement"),
        (.sticking, "sticking", "stickingPlacement"),
        (.harpPedalDiagram, "harpPedalDiagram", "harpPedalDiagramPlacement"),
        (.harpPedalTextDiagram, "harpPedalTextDiagram", "harpPedalTextDiagramPlacement"),
    ]

    static var consumedTags: Set<String> {
        Set(fields.flatMap { _, prefix, side in
            [prefix + "PosAbove", prefix + "PosBelow"] + (side.map { [$0] } ?? [])
        })
    }

    mutating func overlay(_ node: XMLTreeNode) {
        for (role, prefix, side) in Self.fields {
            var style = self[role]
            if let side, let node = node.first(side) {
                style.placement = Self.placement(node.text)
            }
            if let node = node.first(prefix + "PosAbove") { style.positionAbove = Self.position(node) }
            if let node = node.first(prefix + "PosBelow") { style.positionBelow = Self.position(node) }
            self[role] = style
        }
    }

    /// A Style's default side is a `PlacementV`, which MuseScore writes as its integer value — `MStyle::save` turns an
    /// enum into an `int`, and `MStyle::read` reads it back with `toInt()` — so `0` is above and `1` below. The words
    /// "above" / "below", which this package wrote before 4.48.0, still read; anything else is no value. An element's
    /// own `<placement>` is not this: MuseScore writes it as the word (`TConv::toXml(PlacementV)`), and
    /// `ElementProperties` reads it.
    private static func placement(_ text: String) -> Placement? {
        switch text {
        case "0", Placement.above.rawValue: .above
        case "1", Placement.below.rawValue: .below
        default: nil
        }
    }

    /// The value MuseScore writes for `placement` in a Style (`int(PlacementV)`): `0` above, `1` below. MuseScore reads
    /// the word "below" as `0`, above.
    private static func mscxValue(_ placement: Placement) -> String {
        switch placement {
        case .above: "0"
        case .below: "1"
        }
    }

    private static func position(_ node: XMLTreeNode) -> ScoreOffset? {
        guard let x = node.attributes["x"].flatMap(Double.init), x.isFinite,
              let y = node.attributes["y"].flatMap(Double.init), y.isFinite else { return nil }
        return ScoreOffset(x: x, y: y)
    }

    func mscxChildren() -> [XMLTreeNode] {
        var children: [XMLTreeNode] = []
        for (role, prefix, side) in Self.fields {
            let style = self[role]
            if let side, let placement = style.placement {
                children.append(XMLTreeNode(name: side, text: Self.mscxValue(placement)))
            }
            for (name, point) in [
                (prefix + "PosAbove", style.positionAbove),
                (prefix + "PosBelow", style.positionBelow),
            ] {
                guard let point, point.x.isFinite, point.y.isFinite else { continue }
                children.append(XMLTreeNode(name: name, attributes: ["x": String(point.x), "y": String(point.y)]))
            }
        }
        return children
    }
}
