import SheetMusicFoundation

/// Rewrite a one-note vibrato mark in place: turn the chord's first `from` mark into a `to` mark playing `playback`,
/// keeping where it sits.
///
/// The articulation toggle cannot say this: a write of `to` would append a second mark beside the first, and taking
/// `from` off and putting `to` on is two steps that lose the anchor between them. Only the first `from` entry changes,
/// so a chord a file gave two of keeps the second as it was. `playback` is stored normalized against `to`'s defaults.
///
/// Both kinds must be one of the four vibrato marks (`ChordArticulation.Kind.vibratoDefaults != nil`): no other kind
/// carries these values. A chord with no `from` mark, or a `from` or `to` outside the four, is refused as
/// `.targetNotFound` — the vibrato mark the edit names is not there to rewrite, and no other reason names a mark rather
/// than a slot; a slot holding no sounding chord is `.wrongElementKind`.
///
/// > Note: This command is sugar over `ReplaceVoiceElement`. See `docs/edit-commands.md`.
struct SetVibratoMark: ElementPatchCommand {
    let location: VoiceElementID
    let from: ChordArticulation.Kind
    let to: ChordArticulation.Kind
    let playback: VibratoPlayback

    init(
        at location: VoiceElementID, from: ChordArticulation.Kind, to: ChordArticulation.Kind,
        playback: VibratoPlayback,
    ) {
        self.location = location
        self.from = from
        self.to = to
        self.playback = playback
    }

    func patched(_ element: VoiceElement) throws -> VoiceElement {
        guard case var .chord(chord) = element, !chord.notes.isEmpty else {
            throw Self.refused(.wrongElementKind(at: location, expected: .chord))
        }
        guard from.vibratoDefaults != nil, let defaults = to.vibratoDefaults,
              let index = chord.articulations.firstIndex(where: { $0.kind == from })
        else {
            throw Self.refused(.targetNotFound(location))
        }
        chord.articulations[index] = ChordArticulation(
            kind: to, anchor: chord.articulations[index].anchor,
            vibratoPlayback: playback.normalized(against: defaults),
        )
        return .chord(chord)
    }
}
