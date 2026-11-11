import SheetMusicFoundation

/// Write (or clear) a jazz / brass inflection line on a chord — a fall, doit, plop or scoop, curved or straight.
///
/// A chord holds one ENTRY line (plop, scoop — it approaches the note) and one EXIT line (fall, doit — it leaves it),
/// so a scoop into the note and a fall out of it, an ordinary pairing, coexist. A write replaces the lines on its
/// kind's side (`ChordLine.Kind.side`) and keeps the other side's; `kind: nil` clears the lines on `side`, or every
/// line when `side` is `nil` too. A side means every line on it: a file can carry several (MuseScore attaches a line
/// to one note, `noteIndex`, so an imported chord may hold a fall on each of two notes), and a write replaces them all
/// with one chord-level line, a clear removes them all.
///
/// That is why the inverse is the pre-image — a `ReplaceVoiceElement`, not another `SetChordLine`: a side that held
/// several lines, or lines with fields this command does not name, has no single `SetChordLine` that restores it.
/// Same reasoning as `SetArticulation`'s.
///
/// A written line keeps `ChordLine`'s `init` defaults for the fields this command does not name: `isWavy`, `plays`,
/// `lengthX` / `lengthY`, `path` and `noteIndex` are what a palette drop produces, and `playback` is stored normalized
/// against the kind's defaults, so a value equal to the default is `nil`. `isWavy` in particular is NOT reachable
/// through this command — a caller wanting the rough-slide variant builds the `ChordLine` and writes it with
/// `ReplaceVoiceElement`. The gap is deliberate rather than forgotten.
///
/// > Note: This command is sugar over `ReplaceVoiceElement`. See `docs/edit-commands.md`.
public struct SetChordLine: EditCommand {
    public let location: VoiceElementID
    public let kind: ChordLine.Kind?
    public let isStraight: Bool
    /// The side a clear removes, both when `nil`. A write's side is its kind's, so a write does not read this.
    let side: ChordLine.Side?
    /// The written line's depth and length; a clear does not read this.
    let playback: ChordLinePlayback

    public init(
        at location: VoiceElementID,
        kind: ChordLine.Kind?,
        isStraight: Bool,
        side: ChordLine.Side? = nil,
        playback: ChordLinePlayback = .unset,
    ) {
        self.location = location
        self.kind = kind
        self.isStraight = isStraight
        self.side = side
        self.playback = playback
    }

    /// The chord's lines once this command's write or clear has run over `current` — what `apply` stores and what the
    /// planner compares against, so the two cannot disagree about which lines a side covers.
    ///
    /// A written line takes the place of the first line it replaces, and goes last only when its side had none: the
    /// lines keep the order the file wrote them in, so restating a fall on `[fall, plop]` gives `[fall, plop]` back —
    /// which the planner reads as nothing to do — rather than moving it behind the plop.
    static func resulting(
        _ current: [ChordLine],
        kind: ChordLine.Kind?,
        isStraight: Bool,
        side: ChordLine.Side?,
        playback: ChordLinePlayback,
    ) -> [ChordLine] {
        guard let kind else {
            guard let side else { return [] }
            return current.filter { $0.side != side }
        }
        let line = ChordLine(
            kind: kind, isStraight: isStraight, playback: playback.normalized(against: kind.playbackDefaults),
        )
        var lines = current.filter { $0.side != kind.side }
        let place = current.firstIndex { $0.side == kind.side }.map { first in
            current[..<first].count { $0.side != kind.side }
        }
        lines.insert(line, at: place ?? lines.count)
        return lines
    }

    public var affectedLocation: VoiceElementID {
        location
    }

    /// The chord's lines, or `nil` when `location` names no chord — what the planner compares against so a
    /// restating write plans to nothing.
    static func current(at location: VoiceElementID, in score: Score) -> [ChordLine]? {
        guard case let .chord(chord)? = score[location], !chord.notes.isEmpty else { return nil }
        return chord.chordLines
    }

    @discardableResult
    public func apply(to score: inout Score, ids: inout EIDAllocator) throws -> any EditCommand {
        guard let element = score[location] else {
            throw Self.refused(.targetNotFound(location))
        }
        guard case var .chord(chord) = element, !chord.notes.isEmpty else {
            throw Self.refused(.wrongElementKind(at: location, expected: .chord))
        }
        // The pre-image is the inverse's whole payload: a side that carried several lines, or lines carrying fields
        // this command does not name, has no single `SetChordLine` that restores it.
        let inverse = ReplaceVoiceElement(at: location, with: element, identity: .same)
        chord.chordLines = Self.resulting(
            chord.chordLines, kind: kind, isStraight: isStraight, side: side, playback: playback,
        )
        score[location] = .chord(chord)
        return inverse
    }
}

/// Write the round parentheses drawn around one notehead — MuseScore's editorial / cautionary / "ghost" note.
///
/// `.none` is the clear. The value is not an `Optional`: `NoteParentheses` already has a "no parentheses" case, so
/// an `Optional` would give the same state two spellings and the wire two encodings of it.
///
/// > Note: This command is sugar over `ReplaceVoiceElement`, the same shape `SetNoteHead` has. See
/// > `docs/edit-commands.md`.
public struct SetNoteParentheses: EditCommand {
    public let location: NoteID
    public let parentheses: NoteParentheses

    public init(at location: NoteID, parentheses: NoteParentheses) {
        self.location = location
        self.parentheses = parentheses
    }

    public var affectedLocation: VoiceElementID {
        VoiceElementID(location)
    }

    /// The note's parentheses, or `nil` when `location` names no note — what a planner reads to decide whether an
    /// intent restates the score.
    static func current(at location: NoteID, in score: Score) -> NoteParentheses? {
        score[location]?.parentheses
    }

    @discardableResult
    public func apply(to score: inout Score, ids: inout EIDAllocator) throws -> any EditCommand {
        guard let oldNote = score[location] else {
            throw Self.refused(.noteNotFound(location))
        }
        let elementID = VoiceElementID(location)
        guard case var .chord(chord) = score[elementID] else {
            throw Self.refused(.wrongElementKind(at: elementID, expected: .chord))
        }
        chord.notes.updateNote(at: location.noteIndexInChord) { $0.parentheses = parentheses }
        score[elementID] = .chord(chord)
        return SetNoteParentheses(at: location, parentheses: oldNote.parentheses)
    }
}
