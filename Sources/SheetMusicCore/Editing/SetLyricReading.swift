/// Sets or clears `Lyric.reading` on one syllable: how it is pronounced where that differs from how it is written.
///
/// Only an existing, nonempty syllable takes it; anything else is refused as `.targetNotFound`. An empty reading is the
/// same as `nil`. The syllable's other fields, and its neighbors, are untouched. Nothing on the page changes.
///
/// > Note: This command is sugar over `ReplaceVoiceElement`, as `SetLyric` is.
public struct SetLyricReading: EditCommand {
    public let text: ScoreTextID
    public let reading: String?

    public init(_ text: ScoreTextID, _ reading: String?) {
        self.text = text
        self.reading = reading.flatMap { $0.isEmpty ? nil : $0 }
    }

    public var affectedLocation: VoiceElementID {
        SetTextVisible(text, visible: true).affectedLocation
    }

    @discardableResult
    public func apply(to score: inout Score, ids _: inout EIDAllocator) throws -> any EditCommand {
        guard case let .lyric(anchor, verse) = text, let lyric = Self.syllable(text, in: score),
              case var .chord(chord)? = score[anchor]
        else { throw Self.refused(.targetNotFound(affectedLocation)) }
        chord.lyrics[verse].reading = reading
        score[anchor] = .chord(chord)
        return SetLyricReading(text, lyric.reading)
    }

    /// The syllable at `text`; `nil` when `text` names none.
    static func syllable(_ text: ScoreTextID, in score: Score) -> Lyric? {
        guard case let .lyric(anchor, verse) = text,
              let lyric = SetLyric.current(at: anchor, verse: verse, in: score), !lyric.text.isEmpty
        else { return nil }
        return lyric
    }
}
