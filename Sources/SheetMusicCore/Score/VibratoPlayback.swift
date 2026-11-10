/// The playback values a user can set on a vibrato line or a one-note vibrato mark. A `nil` value means "the kind's
/// built-in default", so a score that never touched them encodes, fingerprints and renders exactly as before.
public struct VibratoPlayback: Sendable, Equatable {
    /// Peak pitch offset in cents. `nil` = the kind's default.
    public var widthCents: Double?
    /// Wave cycles per quarter note (period ticks = `division / cyclesPerQuarter`). `nil` = the kind's default.
    public var cyclesPerQuarter: Double?
    /// Whether the mark bends the pitch at all.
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

    /// Clamps each present value into its range, then drops a value that equals the kind's default (within 1e-9), so
    /// that "set to the default" and "never set" are one state.
    public func normalized(against defaults: VibratoDefaults) -> VibratoPlayback {
        VibratoPlayback(
            widthCents: Self.normalize(widthCents, range: Self.widthRange, default: defaults.widthCents),
            cyclesPerQuarter: Self.normalize(
                cyclesPerQuarter, range: Self.speedRange, default: defaults.cyclesPerQuarter,
            ),
            plays: plays,
        )
    }

    public func resolved(against defaults: VibratoDefaults) -> (widthCents: Double, cyclesPerQuarter: Double) {
        (widthCents ?? defaults.widthCents, cyclesPerQuarter ?? defaults.cyclesPerQuarter)
    }

    static func normalize(_ value: Double?, range: ClosedRange<Double>, default def: Double) -> Double? {
        guard let value else { return nil }
        let clamped = min(max(value, range.lowerBound), range.upperBound)
        return abs(clamped - def) < 1e-9 ? nil : clamped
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
