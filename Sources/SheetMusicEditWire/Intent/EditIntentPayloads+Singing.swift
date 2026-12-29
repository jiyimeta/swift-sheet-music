import SheetMusicCore
import SheetMusicFoundation
import Wirelet

// Payload structs for intents 101 to 103 (folino's singing voice). The rules of `EditIntentCodec.swift`'s file-level
// comment apply unchanged: every field is mandatory, and an optional crosses as a `has` + value pair.

/// Intent 101. Tag 1 the entry's name, tag 2 whether it has a value (0 removes the entry), tag 3 the value; "" when
/// `hasValue == 0`.
@WireFormat
public struct SetMetaTagIntentWire {
    public var name: String
    public var hasValue: UInt8
    public var value: String

    public init(name: String, value: String?) {
        self.name = name
        hasValue = value == nil ? 0 : 1
        self.value = value ?? ""
    }

    public func decoded() -> (name: String, value: String?) {
        (name, hasValue == 0 ? nil : value)
    }
}

/// Intent 102. Tag 1 the text's identity (only a lyric is accepted by the command), tag 2 the flag, 0 or 1.
@WireFormat
public struct SetLyricGlottalStartIntentWire {
    public var text: ScoreTextIDWire
    public var glottalStart: UInt8

    public init(text: ScoreTextID, glottalStart: Bool) {
        self.text = ScoreTextIDWire(from: text)
        self.glottalStart = glottalStart ? 1 : 0
    }

    public func decoded() -> (text: ScoreTextID, glottalStart: Bool) {
        (text.decoded(), glottalStart != 0)
    }
}

/// Intent 103. Tag 1 the text's identity (only a lyric is accepted by the command), tag 2 whether it has a reading (0
/// clears it), tag 3 the reading; "" when `hasReading == 0`.
@WireFormat
public struct SetLyricReadingIntentWire {
    public var text: ScoreTextIDWire
    public var hasReading: UInt8
    public var reading: String

    public init(text: ScoreTextID, reading: String?) {
        self.text = ScoreTextIDWire(from: text)
        hasReading = reading == nil ? 0 : 1
        self.reading = reading ?? ""
    }

    public func decoded() -> (text: ScoreTextID, reading: String?) {
        (text.decoded(), hasReading == 0 ? nil : reading)
    }
}
