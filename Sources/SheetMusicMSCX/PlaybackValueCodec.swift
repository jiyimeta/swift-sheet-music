import SheetMusicCore
import SheetMusicFoundation
import SheetMusicXMLTools

/// The children that carry a user's vibrato and chord-line playback values.
///
/// - **The values** — `<ssmWidth>`, `<ssmSpeed>`, `<ssmDepth>` and `<ssmLength>`. MuseScore has no width, speed, depth
///   or length for these marks, so each is ssm's own child, written only when the value is present: a score that never
///   set one encodes exactly as it did before, and MuseScore ignores the unknown children.
/// - **The switch** — MuseScore's own `<play>`. Every spanner reads and writes it, a vibrato line included
///   (`TRead::readProperties(Spanner*)` → `setPlaySpanner`, `TWrite::writeProperties(const Spanner*)` → `Pid::PLAY`),
///   and so does every articulation (`setPlayArticulation`, `TWrite::writeProperties(const Articulation*)`). A mark
///   set not to play is written `<play>0</play>`, one that plays writes nothing (MuseScore's default), so MuseScore
///   and ssm read the same switch off the same file.
enum PlaybackValueCodec {
    /// What a vibrato line's payload reads here, so its bag keeps no stale copy of any of them.
    static let vibratoChildren: Set = ["ssmWidth", "ssmSpeed", "play"]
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

    /// `<play>` as MuseScore reads it: an integer read (`XmlReader::readBool` is `readInt()`, and text that is not an
    /// integer — `false`, an empty element — reads as 0), so present it plays only for a nonzero integer; absent, it
    /// plays.
    private static func plays(_ node: XMLTreeNode) -> Bool {
        guard let text = node.first("play")?.text else { return true }
        return (Int(text.trimmingWhitespaceAndNewlines()) ?? 0) != 0
    }

    /// The values read from `node` — a `<Vibrato>` payload or an `<Articulation>` — clamped and de-defaulted against
    /// `defaults`, and its `<play>`.
    static func decodeVibrato(_ node: XMLTreeNode, defaults: VibratoDefaults) -> VibratoPlayback {
        VibratoPlayback(
            widthCents: number(node, "ssmWidth"),
            cyclesPerQuarter: number(node, "ssmSpeed"),
            plays: plays(node),
        ).normalized(against: defaults)
    }

    /// An `<Articulation>` by its subtype. Only a one-note vibrato mark carries playback values and reads `<play>`; on
    /// any other kind those children are ignored.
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
    /// MuseScore's `<play>0</play>` for a mark set not to play, nothing for one that plays. It goes right after the
    /// `<subtype>`: where MuseScore writes an articulation's, and a vibrato line's when its placement and offset are
    /// styled (`TWrite::write(const Vibrato*)` writes those two first when they are not).
    func mscxPlayChild() -> [XMLTreeNode] {
        plays ? [] : [XMLTreeNode(name: "play", text: "0")]
    }

    /// The width and speed, each only when set.
    func mscxChildren() -> [XMLTreeNode] {
        PlaybackValueCodec.child("ssmWidth", widthCents) + PlaybackValueCodec.child("ssmSpeed", cyclesPerQuarter)
    }
}

extension ChordLinePlayback {
    func mscxChildren() -> [XMLTreeNode] {
        PlaybackValueCodec.child("ssmDepth", depthSemitones) + PlaybackValueCodec.child("ssmLength", lengthFraction)
    }
}
