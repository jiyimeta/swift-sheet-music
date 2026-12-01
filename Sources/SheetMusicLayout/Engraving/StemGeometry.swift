#if canImport(CoreGraphics)
    import CoreGraphics
#endif
import SheetMusicCore
import SheetMusicFoundation

/// Stem placement math for a chord.
///
/// Encodes the Bravura-anchored attach offset, the standard
/// `tip + stemLength` extension when the chord is not beamed, and the
/// "beam Y substitutes for the stem terminus" rule that gives every
/// stem in a beam group the same outer endpoint.
public enum StemGeometry {
    /// Whether a chord of `duration` is drawn with a stem: every value but a whole note and a breve — a long has one,
    /// as in MuseScore (`TDuration::hasStem`, which `Chord::shouldHaveStem` asks). `duration` is the chord's drawn
    /// duration; its dots and tuplet scaling are read off it (`DurationInterpretation.splitNote`), so a base value
    /// passes through unchanged.
    ///
    /// The one answer every renderer and the skyline share, so a stem is reserved exactly where one is drawn.
    public static func hasStem(_ duration: NoteDuration) -> Bool {
        switch DurationInterpretation.splitNote(duration).base {
        case .whole, .breve: false
        default: true
        }
    }

    /// Horizontal distance from a Bravura `noteheadBlack` center to
    /// the stem. Derived from Bravura's published `stemUpSE.x = 1.18 sp`
    /// (half-width when glyphs are drawn with a `.center` anchor):
    /// `|stem_x − center| = 0.59 sp`.
    public static func attachDx(sp: CGFloat) -> CGFloat {
        sp * 0.59
    }

    public struct Result: Equatable, Sendable {
        public let xStem: CGFloat
        public let startY: CGFloat
        public let endY: CGFloat

        public init(xStem: CGFloat, startY: CGFloat, endY: CGFloat) {
            self.xStem = xStem
            self.startY = startY
            self.endY = endY
        }
    }

    /// Compute stem geometry for a chord whose noteheads sit at
    /// `noteOrigins` (in screen coordinates, y-down).
    ///
    /// - Parameters:
    ///   - noteOrigins: Notehead origin points in any order. Empty array
    ///     yields `nil`.
    ///   - direction: Which side of the chord the stem sits on.
    ///   - beamY: When non-nil, substitutes for the natural stem-tip y
    ///     on the beam side. Used so every stem in a beam group ends on
    ///     the same beam bar.
    ///   - defaultStemLength: Natural extension of an unbeamed stem from
    ///     the outermost notehead.
    ///   - stemExtension: Additional length (e.g. extra leger-line
    ///     headroom). Defaults to 0.
    ///   - stemThickness: MuseScore's `lineWidthCorrection`. Moves the
    ///     stem center half the line width toward the notehead so the far
    ///     edge lands on the SMuFL anchor. Defaults to 0.
    ///   - sp: Staff-space size, used by `attachDx`.
    public static func compute(
        noteOrigins: [CGPoint],
        direction: StemDirection,
        beamY: CGFloat?,
        defaultStemLength: CGFloat,
        stemExtension: CGFloat = 0,
        stemThickness: CGFloat = 0,
        sp: CGFloat,
    ) -> Result? {
        guard !noteOrigins.isEmpty else { return nil }
        let xs = noteOrigins.map(\.x)
        let ys = noteOrigins.map(\.y)
        let attach = attachDx(sp: sp)
        let xMin = xs.min() ?? 0
        let xMax = xs.max() ?? 0
        let yTop = ys.min() ?? 0
        let yBot = ys.max() ?? 0
        switch direction {
        case .up:
            return Result(
                xStem: xMax + attach - stemThickness / 2,
                startY: beamY ?? (yTop - defaultStemLength - stemExtension),
                endY: yBot,
            )
        case .down:
            return Result(
                xStem: xMin - attach + stemThickness / 2,
                startY: yTop,
                endY: beamY ?? (yBot + defaultStemLength + stemExtension),
            )
        }
    }
}
