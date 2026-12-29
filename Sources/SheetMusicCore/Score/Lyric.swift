import SheetMusicFoundation

/// Where a syllable sits inside a hyphenated word. Mirrors
/// MuseScore's `<syllabic>` mscx element.
///
/// - `.single`: stand-alone word (or no syllabic info).
/// - `.begin`: first syllable of a word; a hyphen is drawn between
///   this and the next syllable.
/// - `.middle`: a middle syllable; hyphens on both sides.
/// - `.end`: last syllable; hyphen only to the left.
public enum Syllabic: Sendable, Equatable {
    case single
    case begin
    case middle
    case end

    /// Parse the value of an mscx `<syllabic>` element. Returns nil
    /// for unknown values so the caller can fall back to `.single`.
    public init?(mscxValue: String) {
        switch mscxValue {
        case "single": self = .single
        case "begin": self = .begin
        case "middle": self = .middle
        case "end": self = .end
        default: return nil
        }
    }
}

/// One lyric syllable attached to a `Chord` (for a single verse).
///
/// C++: `mu::engraving::Lyrics` (subset). The combination of
/// `syllabic` and `ticks` drives melisma rendering. A zero value means
/// no melisma; any positive value draws a line from this syllable to
/// the chord beginning at `anchor.tick + ticks` (`LayoutEngine+Placement`).
public struct Lyric: Sendable, Equatable {
    public var text: String
    public var preservedTextMarkup: PreservedTextMarkup?
    public var syllabic: Syllabic
    /// Melisma length in MIDI ticks at the score's division. Zero means
    /// no melisma; any positive value targets the chord beginning at
    /// `anchor.tick + ticks` (`LayoutEngine+Placement`).
    public var ticks: Int
    /// Verse number (0-indexed). Even verses (0, 2, …) inherit from
    /// `TextStyleType.lyricsOdd`; odd indices (1, 3, …) from
    /// `lyricsEven`. MuseScore numbers them the same way internally.
    public var verse: Int
    /// Per-element font overrides. `nil`-fields inherit from
    /// `lyricsOdd` / `lyricsEven` (both Edwin 10 pt by default).
    public var properties: TextProperties
    /// Base element properties shared with every engravable element.
    /// Carries `<visible>`, `<color>`, `<offset>`, and `<placement>`; see
    /// `ElementProperties`.
    public var elementProperties: ElementProperties
    /// MuseScore `<visible>0</visible>` flag. Sugar over
    /// `elementProperties.visible`. Playback / MIDI is unaffected.
    public var visible: Bool {
        get { elementProperties.visible }
        set { elementProperties.visible = newValue }
    }

    /// Whether a voice singing this syllable closes the throat before its vowel (a glottal stop) instead of joining it
    /// to the note before. Nothing is engraved for it. Written as `<glottalStart>1</glottalStart>`, an element of this
    /// library's own: MuseScore skips it, and a file without it reads `false`.
    public var glottalStart = false

    /// How this one syllable is pronounced, where that differs from how it is written: 「は」 read ワ. The host decides
    /// the spelling. Nothing is engraved for it. Written as `<reading>`, an element of this library's own like
    /// `<glottalStart>`; `nil` is pronounced as written. It belongs to the text it was given for, so writing another
    /// text over the syllable drops it (`SetLyric`).
    public var reading: String?

    /// Source XML children this model does not represent.
    public var preservedMarkup: [PreservedXML] = []

    public init(
        text: String,
        syllabic: Syllabic = .single,
        ticks: Int = 0,
        verse: Int = 0,
        properties: TextProperties = TextProperties(),
        visible: Bool = true,
        preservedMarkup: [PreservedXML] = [],
        preservedTextMarkup: PreservedTextMarkup? = nil,
    ) {
        self.text = text
        self.preservedTextMarkup = preservedTextMarkup
        self.syllabic = syllabic
        self.ticks = ticks
        self.verse = verse
        self.properties = properties
        self.preservedMarkup = preservedMarkup
        elementProperties = ElementProperties(visible: visible)
    }

    /// Style row this lyric inherits from, picked by verse parity.
    public var styleType: TextStyleType {
        verse.isMultiple(of: 2) ? .lyricsOdd : .lyricsEven
    }
}
