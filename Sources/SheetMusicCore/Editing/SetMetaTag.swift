/// Writes one entry of the score's `<metaTag>` dictionary, or takes it out with `nil`.
///
/// For a value that belongs to the whole score and is drawn nowhere — a host's own setting that has to be saved, undone
/// and synced with the music. A credit (title, composer, …) goes through `SetScoreInfo` instead, which also engraves
/// it; this command never touches the title frame.
///
/// An empty string is a value, not a removal: a file may carry an empty tag, and undo has to give it back. An empty
/// name is refused, since the file format has nowhere to keep it.
public struct SetMetaTag: EditCommand {
    public let name: String
    public let value: String?

    public init(_ name: String, value: String?) {
        self.name = name
        self.value = value
    }

    /// The head of the score, for `SetScoreInfo`'s reason: a score-level edit has no voice element to name.
    public var affectedLocation: VoiceElementID {
        VoiceElementID(staff: Score.canonicalStaff, measureIndex: 0, voiceIndex: 0, elementIndex: 0)
    }

    @discardableResult
    public func apply(to score: inout Score, ids _: inout EIDAllocator) throws -> any EditCommand {
        guard !name.isEmpty else { throw Self.refused(.nothingToApply) }
        let previous = score.metaTags[name]
        score.metaTags[name] = value
        return SetMetaTag(name, value: previous)
    }
}
