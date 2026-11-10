import SheetMusicFoundation

/// Rewrite a vibrato line in place: its type and its playback values, nothing else.
///
/// The line is addressed by its begin side, the `.spanner` element a selection names. Removing it and drawing a new
/// one would rebuild the spanner from a template, dropping what the user set on it — placement, line properties,
/// texts, and the payload children nothing models — so this patches the payload alone and the range stays where it
/// is. `playback` is stored normalized against the NEW type's defaults, so a value equal to that type's default is
/// `nil` and the line plays the type's built-in value.
///
/// An end side (`Spanner.isEndMarker`) carries no payload to rewrite and is refused like any other spanner that is not
/// a vibrato's begin side, as `.noSpannerAtLocation`; an element that is not a spanner at all is `.wrongElementKind`.
///
/// > Note: This command is sugar over `ReplaceVoiceElement`. See `docs/edit-commands.md`.
struct SetVibratoLine: ElementPatchCommand {
    let location: VoiceElementID
    let type: VibratoType
    let playback: VibratoPlayback

    init(at location: VoiceElementID, type: VibratoType, playback: VibratoPlayback) {
        self.location = location
        self.type = type
        self.playback = playback
    }

    func patched(_ element: VoiceElement) throws -> VoiceElement {
        guard case var .spanner(spanner) = element else {
            throw Self.refused(.wrongElementKind(at: location, expected: .spanner))
        }
        guard spanner.kind == .vibrato, !spanner.isEndMarker else {
            throw Self.refused(.noSpannerAtLocation(location))
        }
        spanner.vibrato = Spanner.VibratoPayload(
            type: type, playback: playback.normalized(against: type.playbackDefaults),
        )
        return .spanner(spanner)
    }
}
