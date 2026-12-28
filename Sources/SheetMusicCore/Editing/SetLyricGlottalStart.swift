/// Sets or clears `Lyric.glottalStart` on one syllable: whether a voice singing it closes the throat before its vowel.
///
/// Only an existing, nonempty syllable takes it; anything else is refused as `.targetNotFound`. The syllable's other
/// fields, and its neighbors, are untouched. Nothing on the page changes.
///
/// > Note: This command is sugar over `ReplaceVoiceElement`, as `SetLyric` is.
public struct SetLyricGlottalStart: EditCommand {
    public let text: ScoreTextID
    public let glottalStart: Bool

    public init(_ text: ScoreTextID, _ glottalStart: Bool) {
        self.text = text
        self.glottalStart = glottalStart
    }

    public var affectedLocation: VoiceElementID {
        SetTextVisible(text, visible: true).affectedLocation
    }

    @discardableResult
    public func apply(to score: inout Score, ids _: inout EIDAllocator) throws -> any EditCommand {
        guard case let .lyric(anchor, verse) = text, let previous = Self.current(text, in: score),
              case var .chord(chord)? = score[anchor]
        else { throw Self.refused(.targetNotFound(affectedLocation)) }
        chord.lyrics[verse].glottalStart = glottalStart
        score[anchor] = .chord(chord)
        return SetLyricGlottalStart(text, previous)
    }

    /// What the syllable at `text` says today; `nil` when `text` names no syllable.
    public static func current(_ text: ScoreTextID, in score: Score) -> Bool? {
        guard case let .lyric(anchor, verse) = text,
              let lyric = SetLyric.current(at: anchor, verse: verse, in: score), !lyric.text.isEmpty
        else { return nil }
        return lyric.glottalStart
    }
}
