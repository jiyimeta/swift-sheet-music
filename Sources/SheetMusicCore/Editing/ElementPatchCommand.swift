import SheetMusicFoundation

/// A command that rewrites one voice element in place from what is there now — read, modify, write — so every field
/// it does not name survives. `SetVibratoLine`, `SetVibratoMark` and `SetChordLineShape` are the three.
///
/// One `patched(_:)` serves both halves of an edit: `apply` stores what it returns, and the planner compares it with
/// the element as it stands, so a patch that would leave the element unchanged plans to nothing and the two can never
/// disagree about what "unchanged" means. The inverse is the pre-image (`ReplaceVoiceElement`, identity `.same`), the
/// pattern `SetChordLine` uses: a patch over several lines, or over fields the command does not name, has no single
/// command of its own kind that restores it.
protocol ElementPatchCommand: EditCommand {
    var location: VoiceElementID { get }

    /// The element once this command's patch has run over `element`, or a refusal when `element` is not something it
    /// edits.
    func patched(_ element: VoiceElement) throws -> VoiceElement
}

extension ElementPatchCommand {
    var affectedLocation: VoiceElementID {
        location
    }

    @discardableResult
    func apply(to score: inout Score, ids _: inout EIDAllocator) throws -> any EditCommand {
        guard let element = score[location] else {
            throw Self.refused(.targetNotFound(location))
        }
        score[location] = try patched(element)
        return ReplaceVoiceElement(at: location, with: element, identity: .same)
    }

    /// `nil` when the patch would leave the element as it is; the command itself otherwise — including when `apply`
    /// would refuse, so the refusal is raised there and recorded rather than read as nothing to do.
    func unlessRestating(in score: Score) -> (any EditCommand)? {
        guard let element = score[location], let patched = try? patched(element) else { return self }
        return patched == element ? nil : self
    }
}
