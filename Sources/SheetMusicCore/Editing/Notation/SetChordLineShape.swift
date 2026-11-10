import SheetMusicFoundation

/// Rewrite the chord lines on one side of a chord in place: their drawing (curved or straight), whether they play,
/// and their depth and length.
///
/// `SetChordLine` cannot say this: its write replaces a side's lines with one fresh chord-level line, dropping the
/// shape a user dragged (`lengthX` / `lengthY`, `path`), the note a file attached it to (`noteIndex`) and the line's
/// visibility. This keeps all of those, and the kind, so a fall stays a fall and never crosses to the other side —
/// MuseScore stores the curved and straight drawings as one `ChordLineType` with `<straight>`, and they play alike.
///
/// A side means every line on it, as it does for `SetChordLine`: a file can carry a fall on each of two notes, and
/// each is patched, keeping its own fields. `playback` is stored normalized against each line's own kind, so a value
/// equal to its default is `nil`. A chord with no line on `side` is refused as `.targetNotFound` — the line the edit
/// names is not there — and a slot holding no sounding chord as `.wrongElementKind`.
///
/// > Note: This command is sugar over `ReplaceVoiceElement`. See `docs/edit-commands.md`.
struct SetChordLineShape: ElementPatchCommand {
    let location: VoiceElementID
    let side: ChordLine.Side
    let isStraight: Bool
    let plays: Bool
    let playback: ChordLinePlayback

    init(
        at location: VoiceElementID, side: ChordLine.Side, isStraight: Bool, plays: Bool,
        playback: ChordLinePlayback,
    ) {
        self.location = location
        self.side = side
        self.isStraight = isStraight
        self.plays = plays
        self.playback = playback
    }

    func patched(_ element: VoiceElement) throws -> VoiceElement {
        guard case var .chord(chord) = element, !chord.notes.isEmpty else {
            throw Self.refused(.wrongElementKind(at: location, expected: .chord))
        }
        guard chord.chordLines.contains(where: { $0.side == side }) else {
            throw Self.refused(.targetNotFound(location))
        }
        chord.chordLines = chord.chordLines.map { line in
            guard line.side == side else { return line }
            var patched = line
            patched.isStraight = isStraight
            patched.plays = plays
            patched.playback = playback.normalized(against: line.kind.playbackDefaults)
            return patched
        }
        return .chord(chord)
    }
}
