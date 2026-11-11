/// The playback values a user can set on a vibrato line or a one-note vibrato mark. A `nil` value means "the kind's
/// built-in default", so a score that never touched them encodes, fingerprints and renders exactly as before.
public struct VibratoPlayback: Sendable, Equatable {
    /// Peak pitch offset in cents. `nil` = the kind's default.
    public var widthCents: Double?
    /// Wave cycles per quarter note (period ticks = `division / cyclesPerQuarter`). `nil` = the kind's default.
    public var cyclesPerQuarter: Double?
    /// Whether the mark bends the pitch at all — MuseScore's own `<play>` on the vibrato line or the articulation, so
    /// MuseScore and this package read one switch off a file. A vibrato line's only one: its `lineProperties` are
    /// neither read nor written.
    public var plays: Bool

    public init(widthCents: Double? = nil, cyclesPerQuarter: Double? = nil, plays: Bool = true) {
        self.widthCents = widthCents
        self.cyclesPerQuarter = cyclesPerQuarter
        self.plays = plays
    }

    public static let unset = VibratoPlayback()

    public var isUnset: Bool {
        self == .unset
    }

    public static let widthRange: ClosedRange<Double> = 5 ... 200
    public static let speedRange: ClosedRange<Double> = 0.25 ... 8

    /// Clamps each present value into its range and onto the thousandths grid, then drops a value that equals the
    /// kind's default (within 1e-9), so that "set to the default" and "never set" are one state. See `normalize` for
    /// why the grid.
    public func normalized(against defaults: VibratoDefaults) -> VibratoPlayback {
        VibratoPlayback(
            widthCents: Self.normalize(widthCents, range: Self.widthRange, default: defaults.widthCents),
            cyclesPerQuarter: Self.normalize(
                cyclesPerQuarter, range: Self.speedRange, default: defaults.cyclesPerQuarter,
            ),
            plays: plays,
        )
    }

    /// The width and speed the renderer plays: each value as storage would hold it (`normalized`), the default where
    /// none is set. Decoders and intents already normalize, but these fields are public, so a host can build a speed
    /// of zero or a width that is not a number, and the renderer divides by one and converts the other to an `Int`.
    public func resolved(against defaults: VibratoDefaults) -> (widthCents: Double, cyclesPerQuarter: Double) {
        let stored = normalized(against: defaults)
        return (stored.widthCents ?? defaults.widthCents, stored.cyclesPerQuarter ?? defaults.cyclesPerQuarter)
    }

    /// One playback value as the model stores it: `nil` for a value that is absent or not finite, otherwise clamped
    /// into `range`, rounded to the nearest thousandth (half away from zero), and `nil` again when that lands on the
    /// default.
    ///
    /// The rounding is the edit wire's own (`PlaybackWire` in SheetMusicEditWire carries thousandths), done here so the
    /// model never holds a value the wire cannot carry: a host applying the intent it built and a peer applying the
    /// bytes relayed to it store the same thing, so their MSCX and fingerprints agree. It runs before the default
    /// comparison because a value one rounding away from the default (24.0004 cents on a sawtooth) must become the
    /// default on both sides, not on the peer's alone. A non-finite value has no wire form either — NaN would also
    /// survive the clamp — so it is dropped rather than stored.
    static func normalize(_ value: Double?, range: ClosedRange<Double>, default def: Double) -> Double? {
        guard let value, value.isFinite else { return nil }
        let clamped = min(max(value, range.lowerBound), range.upperBound)
        let quantized = (clamped * 1000).rounded(.toNearestOrAwayFromZero) / 1000
        return abs(quantized - def) < 1e-9 ? nil : quantized
    }
}

/// A vibrato kind's built-in playback values — what the MIDI renderer plays when nothing is set.
public struct VibratoDefaults: Sendable, Equatable {
    public let widthCents: Double
    public let cyclesPerQuarter: Double
    /// Guitar vibrato only bends up from the written pitch.
    public let isUpOnly: Bool

    public init(widthCents: Double, cyclesPerQuarter: Double, isUpOnly: Bool) {
        self.widthCents = widthCents
        self.cyclesPerQuarter = cyclesPerQuarter
        self.isUpOnly = isUpOnly
    }
}

extension VibratoType {
    /// Mirrors `VibratoWave.line` in SheetMusicMIDI, which this module cannot see.
    public var playbackDefaults: VibratoDefaults {
        switch self {
        case .guitarVibrato: VibratoDefaults(widthCents: 20, cyclesPerQuarter: 3, isUpOnly: true)
        case .guitarVibratoWide: VibratoDefaults(widthCents: 40, cyclesPerQuarter: 2.5, isUpOnly: true)
        case .sawtooth: VibratoDefaults(widthCents: 24, cyclesPerQuarter: 2, isUpOnly: false)
        case .sawtoothWide: VibratoDefaults(widthCents: 50, cyclesPerQuarter: 2, isUpOnly: false)
        }
    }
}

extension ChordArticulation.Kind {
    /// Mirrors `VibratoWave.articulation` in SheetMusicMIDI. `nil` for a kind that is not a one-note vibrato mark.
    public var vibratoDefaults: VibratoDefaults? {
        switch self {
        case .vibratoSawtooth: VibratoDefaults(widthCents: 24, cyclesPerQuarter: 2, isUpOnly: false)
        case .vibratoSawtoothWide: VibratoDefaults(widthCents: 50, cyclesPerQuarter: 2, isUpOnly: false)
        case .vibratoLargeFaster: VibratoDefaults(widthCents: 50, cyclesPerQuarter: 4, isUpOnly: false)
        case .vibratoLargeSlowest: VibratoDefaults(widthCents: 50, cyclesPerQuarter: 1, isUpOnly: false)
        case .staccato, .staccatissimo, .tenuto, .accent, .marcato, .accentStaccato, .marcatoStaccato,
             .tenutoStaccato, .tenutoAccent, .marcatoTenuto, .staccatissimoStroke, .staccatissimoWedge, .stress,
             .unstress, .softAccent, .softAccentStaccato, .softAccentTenuto, .softAccentTenutoStaccato, .muteOpen,
             .muteClosed, .harmonic, .upBow, .downBow, .laissezVibrer, .chokeCymbal, .unknown:
            nil
        }
    }
}
