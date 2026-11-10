import SheetMusicCore
import SheetMusicFoundation
import SheetMusicXMLTools

/// The `<ssmWidth>`, `<ssmSpeed>`, `<ssmPlay>`, `<ssmDepth>` and `<ssmLength>` children that carry a user's vibrato and
/// chord-line playback values. MuseScore has no such properties, so each is written only when the value is present: a
/// score that never set one encodes exactly as it did before, and MuseScore ignores the unknown children.
enum PlaybackValueCodec {
    static let vibratoChildren: Set = ["ssmWidth", "ssmSpeed", "ssmPlay"]
    static let chordLineChildren: Set = ["ssmDepth", "ssmLength"]

    /// A finite number, or nil when the child is absent or its text is malformed, `nan` or `inf`.
    private static func number(_ node: XMLTreeNode, _ name: String) -> Double? {
        guard let text = node.first(name)?.text,
              let value = Double(text.trimmingWhitespaceAndNewlines()),
              value.isFinite
        else { return nil }
        return value
    }

    fileprivate static func child(_ name: String, _ value: Double?) -> [XMLTreeNode] {
        value.map { [XMLTreeNode(name: name, text: formatDouble($0))] } ?? []
    }

    /// The values read from `node`, clamped and de-defaulted against `defaults`. `<ssmPlay>` is off exactly for `0`.
    static func decodeVibrato(_ node: XMLTreeNode, defaults: VibratoDefaults) -> VibratoPlayback {
        VibratoPlayback(
            widthCents: number(node, "ssmWidth"),
            cyclesPerQuarter: number(node, "ssmSpeed"),
            plays: node.first("ssmPlay")?.text.trimmingWhitespaceAndNewlines() != "0",
        ).normalized(against: defaults)
    }

    /// An `<Articulation>` by its subtype. Only a one-note vibrato mark carries playback values; on any other kind the
    /// `ssm` children are ignored.
    static func decodeArticulation(_ node: XMLTreeNode, subtype: String) -> ChordArticulation {
        var articulation = ChordArticulation.fromSubtypeXML(subtype)
        if let defaults = articulation.kind.vibratoDefaults {
            articulation.vibratoPlayback = decodeVibrato(node, defaults: defaults)
        }
        return articulation
    }

    static func decodeChordLine(_ node: XMLTreeNode, defaults: ChordLineDefaults) -> ChordLinePlayback {
        ChordLinePlayback(
            depthSemitones: number(node, "ssmDepth"),
            lengthFraction: number(node, "ssmLength"),
        ).normalized(against: defaults)
    }
}

extension VibratoPlayback {
    func mscxChildren() -> [XMLTreeNode] {
        var children = PlaybackValueCodec.child("ssmWidth", widthCents)
            + PlaybackValueCodec.child("ssmSpeed", cyclesPerQuarter)
        if !plays {
            children.append(XMLTreeNode(name: "ssmPlay", text: "0"))
        }
        return children
    }
}

extension ChordLinePlayback {
    func mscxChildren() -> [XMLTreeNode] {
        PlaybackValueCodec.child("ssmDepth", depthSemitones) + PlaybackValueCodec.child("ssmLength", lengthFraction)
    }
}
