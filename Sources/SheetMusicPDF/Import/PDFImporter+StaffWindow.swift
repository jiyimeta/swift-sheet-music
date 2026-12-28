#if canImport(CoreGraphics)
    import CoreGraphics
#endif
import Foundation

extension PDFImporter {
    /// True when the five line clusters from `i` are evenly spaced and all span their system: a staff.
    static func isStaffWindow(_ clusters: [[PathSegment]], _ lineYs: [CGFloat], at i: Int) -> Bool {
        guard i >= 0, i + 4 < lineYs.count else { return false }
        return gapCV(Array(lineYs[i ... (i + 4)])) < 0.1 && linesSpanOneSystem(clusters[i ... (i + 4)])
    }

    /// The start of the staff found at `i`: `i`, or `i + 1` when six evenly spaced lines make a staff either way and
    /// the lowest of them is shorter than the highest.
    ///
    /// A row of ledger lines one space below a staff can bridge into a run long enough for `linesSpanOneSystem`: on
    /// the raster of `Radioactive20190128` (page index 1) the sixteenths under a bass staff, on ledger lines through
    /// three measures, made one over half the staff's width. The walk runs up the page, so the window that took it
    /// came first, moved every pitch on the staff two steps and left the staff's real top line over. Of the two ends
    /// a staff can drop, the real line spans the whole system and the ledger row does not; above a staff the same
    /// comparison keeps the window that starts at `i`.
    static func staffWindowDroppingTheShorterEnd(
        _ clusters: [[PathSegment]], _ lineYs: [CGFloat], from i: Int,
    ) -> Int {
        guard isStaffWindow(clusters, lineYs, at: i + 1),
              lineExtent(clusters[i]) < lineExtent(clusters[i + 5])
        else { return i }
        return i + 1
    }

    static func lineExtent(_ cluster: [PathSegment]) -> CGFloat {
        (cluster.map(\.rect.maxX).max() ?? 0) - (cluster.map(\.rect.minX).min() ?? 0)
    }
}
