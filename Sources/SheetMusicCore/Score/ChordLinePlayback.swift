/// The playback values a user can set on a chord line (fall, doit, plop, scoop). A `nil` value means "the kind's
/// built-in default"; the on/off switch is `ChordLine.plays`.
public struct ChordLinePlayback: Sendable, Equatable {
    /// How far the pitch travels, in semitones. `nil` = the kind's default.
    public var depthSemitones: Double?
    /// The share of the note the bend takes (the tail for an exit, the head for an entry). `nil` = the default.
    public var lengthFraction: Double?

    public init(depthSemitones: Double? = nil, lengthFraction: Double? = nil) {
        self.depthSemitones = depthSemitones
        self.lengthFraction = lengthFraction
    }

    public static let unset = ChordLinePlayback()

    public var isUnset: Bool {
        self == .unset
    }

    public static let depthRange: ClosedRange<Double> = 1 ... 12
    public static let lengthRange: ClosedRange<Double> = 0.1 ... 1

    /// Clamps each present value into its range and onto the thousandths grid, then drops a value that equals the
    /// kind's default (within 1e-9). `VibratoPlayback.normalize` says why the grid.
    public func normalized(against defaults: ChordLineDefaults) -> ChordLinePlayback {
        ChordLinePlayback(
            depthSemitones: VibratoPlayback.normalize(
                depthSemitones, range: Self.depthRange, default: defaults.depthSemitones,
            ),
            lengthFraction: VibratoPlayback.normalize(
                lengthFraction, range: Self.lengthRange, default: defaults.lengthFraction,
            ),
        )
    }

    /// The depth and length the renderer plays: each value as storage would hold it (`normalized`), the default where
    /// none is set — so a value a host built outside the range plays clamped and one that is not finite plays the
    /// default, as `VibratoPlayback.resolved` says why.
    public func resolved(against defaults: ChordLineDefaults) -> (depthSemitones: Double, lengthFraction: Double) {
        let stored = normalized(against: defaults)
        return (stored.depthSemitones ?? defaults.depthSemitones, stored.lengthFraction ?? defaults.lengthFraction)
    }
}

/// A chord line kind's built-in playback values.
public struct ChordLineDefaults: Sendable, Equatable {
    public let depthSemitones: Double
    public let lengthFraction: Double

    public init(depthSemitones: Double, lengthFraction: Double) {
        self.depthSemitones = depthSemitones
        self.lengthFraction = lengthFraction
    }
}

extension ChordLine {
    /// Whether the line leaves the note (`exit`: fall, doit) or approaches it (`entry`: plop, scoop).
    public enum Side: Sendable, Hashable, CaseIterable {
        case entry
        case exit
    }

    public var side: Side {
        kind.side
    }
}

extension ChordLine.Kind {
    /// Mirrors `PitchEnvelope.chordLine` in SheetMusicMIDI, which this module cannot see.
    public var playbackDefaults: ChordLineDefaults {
        switch self {
        case .fall, .doit: ChordLineDefaults(depthSemitones: 10, lengthFraction: 0.5)
        case .plop, .scoop: ChordLineDefaults(depthSemitones: 4, lengthFraction: 0.3)
        }
    }

    public var side: ChordLine.Side {
        switch self {
        case .plop, .scoop: .entry
        case .fall, .doit: .exit
        }
    }
}
