/// Sets or clears how one lyric slot of a chord is pronounced: `Lyric.reading` on a syllable, where that differs
/// from how it is written, and `Chord.heldReadings` on a note with no syllable in the verse, where one is held over
/// it.
///
/// A slot that is no chord's is refused as `.targetNotFound`, as is a rest's without a syllable. An empty reading is
/// the same as `nil`. The syllable's other fields, and its neighbors, are untouched. Nothing on the page changes.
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
        guard case let .lyric(anchor, verse) = text, case var .chord(chord)? = score[anchor] else {
            throw Self.refused(.targetNotFound(affectedLocation))
        }
        let previous: String?
        if let lyric = Self.syllable(text, in: score) {
            previous = lyric.reading
            chord.lyrics[verse].reading = reading
        } else {
            guard verse >= 0, !chord.notes.isEmpty else { throw Self.refused(.targetNotFound(affectedLocation)) }
            previous = chord.heldReadings[verse]
            chord.heldReadings[verse] = reading
        }
        score[anchor] = .chord(chord)
        return SetLyricReading(text, previous)
    }

    /// Whether the slot already reads this way, leaving nothing to apply.
    func isRestatement(in score: Score) -> Bool {
        if let lyric = Self.syllable(text, in: score) {
            return lyric.reading == reading
        }
        guard case let .lyric(anchor, verse) = text, verse >= 0,
              case let .chord(chord)? = score[anchor], !chord.notes.isEmpty
        else { return false }
        return chord.heldReadings[verse] == reading
    }

    /// The syllable at `text`; `nil` when `text` names none.
    static func syllable(_ text: ScoreTextID, in score: Score) -> Lyric? {
        guard case let .lyric(anchor, verse) = text,
              let lyric = SetLyric.current(at: anchor, verse: verse, in: score), !lyric.text.isEmpty
        else { return nil }
        return lyric
    }
}
