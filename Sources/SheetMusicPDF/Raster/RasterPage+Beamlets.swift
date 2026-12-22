import Foundation

/// Beamlets shorter than `beamMinExtentInSpaces`. Split out of RasterPage+Beams.swift.
extension RasterPage {
    /// Shortest beamlet: a broken secondary beam, kept down to this length when it stands on a stem.
    ///
    /// On a small staff MuseScore's beamlet runs about 1.07 sp (`幕が上がる`, 3.75 pt spacing: the 16ths of a
    /// 16th–8th–16th figure, 127 notes read as eighths). Lowering `beamMinExtentInSpaces` to 0.95 for every interval
    /// took those back but also read an eighth rest's flag (`Yes_Forever`) and a third-level sliver under a 16th pair
    /// (`魅惑のバニラ`) as beams. A beamlet is at most two levels deep and one of its ends is a stem; neither of those
    /// is, so only a one- or two-level interval with a stem at an end (`endsOnStem`) is held to this length.
    static let beamletMinExtentInSpaces = 0.95

    /// How far a stem must run on past a beamlet's band, in staff spaces. A beamed stem runs about 2.5 sp or more
    /// beyond its beams; an eighth rest's slanted stroke holds a single column for a fraction of a staff space.
    static let beamletStemRunInSpaces = 1.5

    /// Whether an interval too short for `beamMinExtentInSpaces` is a beamlet: one or two levels, at least
    /// `beamletMinExtentInSpaces` long, with a stem at one end.
    static func isBeamlet(_ interval: [BeamColumn], mask: InkMask, spacingPx: Double) -> Bool {
        guard let first = interval.first, let last = interval.last, first.levels <= 2,
              Double(last.x - first.x + 1) >= beamletMinExtentInSpaces * spacingPx
        else { return false }
        return endsOnStem(interval, mask: mask, spacingPx: spacingPx)
    }

    /// Whether a column within a stem's width of either end of `interval` (the stem column itself is bridged, so it
    /// lies just outside) is inked for `beamletStemRunInSpaces` straight on from the band, above or below it.
    static func endsOnStem(_ interval: [BeamColumn], mask: InkMask, spacingPx: Double) -> Bool {
        guard let first = interval.first, let last = interval.last,
              let top = interval.map(\.y0).min(), let bottom = interval.map(\.y1).max()
        else { return false }
        let reach = max(1, Int((beamBridgeInSpaces * spacingPx).rounded()))
        let run = max(1, Int((beamletStemRunInSpaces * spacingPx).rounded()))
        func inked(_ x: Int, _ rows: ClosedRange<Int>) -> Bool {
            rows.lowerBound >= 0 && rows.upperBound < mask.height && rows.allSatisfy { mask[x, $0] }
        }
        let ends = Array((first.x - reach) ... (first.x + 1)) + Array((last.x - 1) ... (last.x + reach))
        return ends.contains { x in
            x >= 0 && x < mask.width
                && (inked(x, (bottom + 1) ... (bottom + run)) || inked(x, (top - run) ... (top - 1)))
        }
    }
}
