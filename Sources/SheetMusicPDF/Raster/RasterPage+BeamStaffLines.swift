#if canImport(CoreGraphics)
    import CoreGraphics
#endif
import Foundation

/// A beam that crosses a staff line, and the line it picks up on the way.
///
/// The beam pass reads the FULL mask, staff lines included, so wherever a beam's edge meets a line the two are one
/// run: that column's edge sits on the line instead of on the beam. On a beam that crosses a line at a slant, those
/// columns are a contiguous stretch on each edge — where the top edge passes the line, and again where the bottom edge
/// does — and each moves its edge out by the line's thickness and whatever grey joined them, which is more than
/// `beamStraightnessInSpaces` on a small staff. That is not speckle: the stretch is too long for the trimmed refit's
/// `beamTrimKeepFraction`, so the whole beam went, and every note under it read as a quarter.
///
/// Measured 2026-12-21 with the quarter probe on the clean raster of val+test: of the eighths the vector reads beamed
/// and the raster reads as quarters with no beam, 859 sat under an interval the straightness gate dropped with a
/// staff line inside the band; 23 songs lost 7 or more notes this way, `Groovynight_ソロ追加ver` 72.
extension RasterPage {
    /// A staff line's own pixels, in the deskewed raster: the rows of its core, over the columns every one of those
    /// rows covers.
    struct StaffLineBand {
        var x0: Int
        var x1: Int
        var rows: ClosedRange<Int>
    }

    /// Least share of an interval's columns each edge must keep once its staff-line columns are left out.
    ///
    /// A line touches each edge over a stretch about `(line + 2 px) / slope` wide, and the top edge and the bottom
    /// edge pass the line at different columns, so a slanted beam keeps most of both. Half is where a fit stops being
    /// a line through the edge and becomes an extrapolation from one end of it.
    static let beamStaffLineFreeKeepFraction = 0.5

    /// `staffLineSegments` and each line's `StaffLineBand`, from one pass over the mask.
    static func staffLines(
        _ mask: InkMask, spacingPx: Double, transform: PageTransform, pageIndex: Int,
    ) -> (segments: [PathSegment], bands: [StaffLineBand]) {
        let found = lineBlobs(mask, spacingPx: spacingPx, transform: transform)
        return (
            found.map { segment(from: $0, spacingPx: spacingPx, transform: transform, pageIndex: pageIndex) },
            found.map { staffLineBand(from: $0, spacingPx: spacingPx) },
        )
    }

    /// The band fitted with each edge's staff-line columns left out of THAT edge's fit, or nil.
    ///
    /// Runs only on an interval both `bandFit` passes rejected, so every beam they emit is emitted as before. A column
    /// is left out of the top fit when its top row lies on a line (within a pixel), and out of the bottom fit when its
    /// bottom row does; the other edge of that column still counts. Each edge must keep
    /// `beamStaffLineFreeKeepFraction` of the columns and clear the same straightness gate, trimmed like `bandFit`'s
    /// second pass (`straightFit`).
    ///
    /// The fitted band must then be as thick as the interval's beams at both ends. The two edges are now fitted on
    /// different columns — at the extreme, the top on one half of the interval and the bottom on the other — so each
    /// can be straight while together they describe a band no beam has; a beam is the ladder's thickness at every
    /// column, and that is what the check holds them to.
    static func staffLineFreeFit(
        for interval: [BeamColumn], tops: [(Double, Double)], bottoms: [(Double, Double)],
        staffLines: [StaffLineBand], spacingPx: Double,
    ) -> (top: EdgeFit, bottom: EdgeFit, firstX: Int, lastX: Int)? {
        guard let first = interval.first, let last = interval.last,
              let yLo = interval.map(\.y0).min(), let yHi = interval.map(\.y1).max()
        else { return nil }
        let near = staffLines.filter {
            $0.x1 >= first.x && $0.x0 <= last.x && $0.rows.upperBound + 1 >= yLo && $0.rows.lowerBound - 1 <= yHi
        }
        guard !near.isEmpty else { return nil }
        func onLine(_ y: Int, x: Int) -> Bool {
            near.contains { $0.x0 <= x && x <= $0.x1 && $0.rows.lowerBound - 1 <= y && y <= $0.rows.upperBound + 1 }
        }
        let topKept = interval.indices.filter { !onLine(interval[$0].y0, x: interval[$0].x) }
        let bottomKept = interval.indices.filter { !onLine(interval[$0].y1, x: interval[$0].x) }
        let need = beamStaffLineFreeKeepFraction * Double(interval.count)
        let gate = beamStraightnessInSpaces * spacingPx
        guard topKept.count < interval.count || bottomKept.count < interval.count,
              Double(topKept.count) >= need, Double(bottomKept.count) >= need,
              let topFit = straightFit(topKept.map { tops[$0] }, gate: gate),
              let botFit = straightFit(bottomKept.map { bottoms[$0] }, gate: gate)
        else { return nil }
        let thick = [first.x, last.x].allSatisfy { x in
            let thickness = botFit.y(at: Double(x)) - topFit.y(at: Double(x))
            return beamLevels(runLengthPx: thickness, spacingPx: spacingPx) == first.levels
        }
        guard thick else { return nil }
        return (topFit, botFit, first.x, last.x)
    }

    /// One edge's line through `points` within `gate`, or nil: the plain fit, or else the refit without the points
    /// that miss it, when they are no more than `beamTrimKeepFraction` allows — `bandFit`'s trim, on the columns the
    /// staff lines left. On `ランデブー` two slanted beams over two staff lines each kept a straight edge between the
    /// lines but for the one column at the stem, 2.5 px off against a 1.3 px gate, and four eighths read as quarters.
    static func straightFit(_ points: [(Double, Double)], gate: Double) -> EdgeFit? {
        guard let fit = leastSquares(points) else { return nil }
        if maxResidual(points, fit) <= gate { return fit }
        let kept = points.filter { abs($0.1 - fit.y(at: $0.0)) <= gate }
        guard Double(kept.count) >= beamTrimKeepFraction * Double(points.count),
              let refit = leastSquares(kept), maxResidual(kept, refit) <= gate
        else { return nil }
        return refit
    }
}
