import SheetMusicCore
import SheetMusicFoundation
import Wirelet

// Payload structs for intents 97…99 — the in-place vibrato line, vibrato mark and chord line edits — and the encoding
// every playback value takes on the wire, here and on the three older payloads that gained one (`setArticulation`,
// `setVibrato`, `setChordLine`). Tag layouts are in `EditIntentCodec.swift`'s file comment beside the older payloads.

/// How a playback value travels: a `Double` as a fixed-point count of thousandths in an optional `u32`, and a mark's
/// on/off as an optional `u8` written only when it is OFF. Every field is optional because absence means "the kind's
/// built-in value" (`nil`) or "plays" — the state every mark starts in — so an intent that sets nothing writes no tag
/// and keeps the bytes it had before these values existed.
///
/// Fixed point rather than an `f64`: the values are set by hand on a scale where a thousandth is below anything a user
/// can hear or pick (5…200 cents, 0.25…8 cycles per quarter, 1…12 semitones, 0.1…1 of a note), an `f64` field would
/// be the wire's first optional one, and an integer is what the Kotlin and wasm mirrors carry most cheaply.
enum PlaybackWire {
    /// Thousandths, rounded half away from zero. A value the wire cannot hold is pinned to its nearest end — 0 for a
    /// negative one, which every value's range clamps above anyway — and NaN travels as absent rather than trapping.
    static func milli(_ value: Double?) -> UInt32? {
        guard let value, !value.isNaN else { return nil }
        let scaled = (value * 1000).rounded(.toNearestOrAwayFromZero)
        return UInt32(min(max(scaled, 0), Double(UInt32.max)))
    }

    static func value(_ milli: UInt32?) -> Double? {
        milli.map { Double($0) / 1000 }
    }

    /// 1 when the mark is silenced, absent when it plays.
    static func silent(_ plays: Bool) -> UInt8? {
        plays ? nil : 1
    }

    /// Any non-zero byte silences, the `visible` fields' rule for a `u8` flag.
    static func plays(_ silent: UInt8?) -> Bool {
        (silent ?? 0) == 0
    }

    static func vibrato(widthMilliCents: UInt32?, speedMilli: UInt32?, silent: UInt8?) -> VibratoPlayback {
        VibratoPlayback(
            widthCents: value(widthMilliCents), cyclesPerQuarter: value(speedMilli), plays: plays(silent),
        )
    }
}

/// Intent 97. The type is `VibratoType.rawValue`, and an unknown spelling throws — the `setVibrato` rule.
@WireFormat
public struct SetVibratoLineIntentWire {
    public var location: VoiceElementIDWire
    public var type: String
    public var widthMilliCents: UInt32?
    public var speedMilli: UInt32?
    public var silent: UInt8?

    public init(location: VoiceElementID, type: VibratoType, playback: VibratoPlayback) {
        self.location = VoiceElementIDWire(from: location)
        self.type = type.rawValue
        widthMilliCents = PlaybackWire.milli(playback.widthCents)
        speedMilli = PlaybackWire.milli(playback.cyclesPerQuarter)
        silent = PlaybackWire.silent(playback.plays)
    }

    public func decoded() throws -> (location: VoiceElementID, type: VibratoType, playback: VibratoPlayback) {
        guard let decodedType = VibratoType(rawValue: type) else {
            throw WireFormatError.unknownChoiceDiscriminator(0)
        }
        return (
            location: location.decoded(), type: decodedType,
            playback: PlaybackWire.vibrato(widthMilliCents: widthMilliCents, speedMilli: speedMilli, silent: silent),
        )
    }
}

/// Intent 98. Both kinds travel as `ChordArticulation.Kind.mscxToken`, decoded the way `setArticulation`'s is: a token
/// the Core table does not know becomes `.unknown(subtype:)` rather than throwing, and `SetVibratoMark` then refuses
/// it, since only the four vibrato kinds qualify — so a fifth vibrato mark a newer build models reaches an older one
/// as a refusal it can report, not as a payload it cannot read.
@WireFormat
public struct SetVibratoMarkIntentWire {
    public var location: VoiceElementIDWire
    public var from: String
    public var to: String
    public var widthMilliCents: UInt32?
    public var speedMilli: UInt32?
    public var silent: UInt8?

    public init(
        location: VoiceElementID, from: ChordArticulation.Kind, to: ChordArticulation.Kind,
        playback: VibratoPlayback,
    ) {
        self.location = VoiceElementIDWire(from: location)
        self.from = from.mscxToken
        self.to = to.mscxToken
        widthMilliCents = PlaybackWire.milli(playback.widthCents)
        speedMilli = PlaybackWire.milli(playback.cyclesPerQuarter)
        silent = PlaybackWire.silent(playback.plays)
    }

    public func decoded() -> (
        location: VoiceElementID, from: ChordArticulation.Kind, to: ChordArticulation.Kind, playback: VibratoPlayback,
    ) {
        (
            location: location.decoded(),
            from: ChordArticulation.Kind(mscxToken: from) ?? .unknown(subtype: from),
            to: ChordArticulation.Kind(mscxToken: to) ?? .unknown(subtype: to),
            playback: PlaybackWire.vibrato(widthMilliCents: widthMilliCents, speedMilli: speedMilli, silent: silent),
        )
    }
}

/// Intent 99. The side is mandatory here, unlike `setChordLine`'s tag 5: an in-place edit always names the line it
/// rewrites, and there is no older payload to stay compatible with.
@WireFormat
public struct SetChordLineShapeIntentWire {
    public var location: VoiceElementIDWire
    /// 1 entry, 2 exit (`ChordLine.Side.wireValue`); anything else throws.
    public var side: UInt8
    public var isStraight: UInt8
    public var depthMilliSemitones: UInt32?
    public var lengthMilli: UInt32?
    public var silent: UInt8?

    public init(
        location: VoiceElementID, side: ChordLine.Side, isStraight: Bool, plays: Bool, playback: ChordLinePlayback,
    ) {
        self.location = VoiceElementIDWire(from: location)
        self.side = side.wireValue
        self.isStraight = isStraight ? 1 : 0
        depthMilliSemitones = PlaybackWire.milli(playback.depthSemitones)
        lengthMilli = PlaybackWire.milli(playback.lengthFraction)
        silent = PlaybackWire.silent(plays)
    }

    /// Returns the intent itself rather than a tuple of its five fields, past SwiftLint's `large_tuple` limit.
    public func decoded() throws -> EditIntent {
        try .setChordLineShape(
            at: location.decoded(), side: ChordLine.Side(wireValue: side), isStraight: isStraight != 0,
            plays: PlaybackWire.plays(silent),
            playback: ChordLinePlayback(
                depthSemitones: PlaybackWire.value(depthMilliSemitones),
                lengthFraction: PlaybackWire.value(lengthMilli),
            ),
        )
    }
}
