import SheetMusicCore

extension Voice {
    /// `element`, the one at `index`, as the encoder writes it: a preserved `<Beam>` immediately before a chord or rest
    /// carries that chord's `beamVisible` and `beamStemDirection` (`PreservedXML.patchingBeam`); any other element is
    /// itself.
    ///
    /// The decoder copies a `<Beam>`'s `<visible>` and `<StemDirection>` onto the next chord or rest AND keeps the
    /// node, for its unmodeled children (`<eid>`, `<l1>`, `<l2>`, …), and `emitBeamIfNeeded` then writes no `<Beam>` of
    /// its own before that chord. So this node is where an edit to either flag has to land: written verbatim it would
    /// put back the values the file was read with, and reopening the file would undo a `SetStemDirection` or a
    /// `SetBeamVisible`. The pairing is exactly the one `emitBeamIfNeeded` skips on.
    func patchingPreservedBeam(_ element: VoiceElement, at index: Int) -> VoiceElement {
        guard case let .preserved(markup) = element, markup.name == "Beam", index + 1 < elements.count,
              case let .chord(chord) = elements[index + 1]
        else { return element }
        return .preserved(markup.patchingBeam(visible: chord.beamVisible, stemDirection: chord.beamStemDirection))
    }
}

extension PreservedXML {
    /// This `<Beam>` with its `<visible>` and `<StemDirection>` saying `visible` and `stemDirection`: the model wins.
    ///
    /// A child that already reads as the model's value — read as the decoder reads it, the first child of that name —
    /// is left exactly as the file had it, so a file saved without an edit writes the node unchanged. One that differs
    /// is rewritten where it stands; a missing one is inserted where MuseScore's writer puts it (`TWrite::write(const
    /// Beam*)`: `writeItemProperties` — `<eid>` … `<color>`, `<visible>`, `<z>` … — then `<StemDirection>`,
    /// `<noSlope>`, `<growLeft>`, `<growRight>`, `<crossStaffMove>`, then the fragments and `<l1>` / `<l2>`); and a
    /// visible beam or Auto removes the child, since MuseScore writes neither default. Every other child keeps its
    /// place. A node left with no children is still written: the file had a `<Beam>` there, and an empty one reads as
    /// the defaults it now says.
    func patchingBeam(visible: Bool, stemDirection: StemDirectionOverride?) -> PreservedXML {
        var children = children
        let fileVisible = (children.first { $0.name == "visible" }?.text ?? "1") != "0"
        if fileVisible != visible {
            Self.set("visible", to: visible ? nil : "0", in: &children, before: Self.beamTagsAfterVisible)
        }
        let fileDirection = children.first { $0.name == "StemDirection" }
            .flatMap { StemDirectionOverride(mscxValue: $0.text) }
        if fileDirection != stemDirection {
            Self.set(
                "StemDirection", to: stemDirection?.mscxValue, in: &children, before: Self.beamTagsAfterStemDirection,
            )
        }
        return PreservedXML(name: name, attributes: attributes, text: text, children: children)
    }

    /// The `<Beam>` children MuseScore writes after `<StemDirection>` (`TWrite::write(const Beam*)`).
    private static let beamTagsAfterStemDirection: Set = [
        "noSlope", "growLeft", "growRight", "crossStaffMove", "Fragment", "l1", "l2",
    ]

    /// The `<Beam>` children MuseScore writes after `<visible>` (`TWrite::writeItemProperties`, then the beam's own).
    private static let beamTagsAfterVisible: Set = [
        "z", "placement", "positionLinkedToMaster", "appearanceLinkedToMaster", "excludeFromParts", "parentheses",
        "StemDirection", "noSlope", "growLeft", "growRight", "crossStaffMove", "Fragment", "l1", "l2",
    ]

    /// Leaves `children` with exactly one `tag` child reading `value` — the first one rewritten where it stands, else a
    /// new one before the first child named in `later` (last when there is none) — or with none when `value` is `nil`.
    private static func set(
        _ tag: String, to value: String?, in children: inout [PreservedXML], before later: Set<String>,
    ) {
        let replacement = value.map { PreservedXML(name: tag, text: $0) }
        var placed = false
        children = children.compactMap { child in
            guard child.name == tag else { return child }
            defer { placed = true }
            return placed ? nil : replacement
        }
        guard let replacement, !placed else { return }
        children.insert(replacement, at: children.firstIndex { later.contains($0.name) } ?? children.endIndex)
    }
}
