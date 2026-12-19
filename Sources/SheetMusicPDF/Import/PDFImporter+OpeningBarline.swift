#if canImport(CoreGraphics)
    import CoreGraphics
#endif
import Foundation

extension PDFImporter {
    /// The x a system's first measure starts at, when the staves' left ends overshoot the opening barline.
    ///
    /// A vector staff's lines start at the opening barline. A scanned staff's lines are recovered from pixels, and on
    /// the first system they can run on to the left over the instrument names and the bracket — by a different amount
    /// on every staff: 73, 48, 43, 88 and 68pt on ギブス, whose opening barline stands at 94.7. `coalesceCloseSplits`
    /// then keeps the empty sliver before the barline on the staves that overshoot by more than `minCellWidth` and
    /// merges it away on the one that does not, so the staves' cell indices stop lining up; the sliver survives
    /// `dropContentFreeNarrowCells`, which needs every staff to agree, and four of the five parts gain a leading
    /// measure (92 measures against 91, f1 0.24 with the notes read whole).
    ///
    /// Taken only when it is plainly the opening barline: the system has at least two staves (so the barline union is
    /// a consensus), no notehead or rest stands left of it, and the system's clefs stand right of it — a staff whose
    /// first barline closes a measure has its clef, and usually its notes, before it. `nil` otherwise, and the staves
    /// keep their own left ends.
    static func openingBarline(
        of system: ImportSystem, unionMidXs: [CGFloat], classified: [ClassifiedGlyph],
    ) -> CGFloat? {
        let staves = system.parts.flatMap(\.staves).map(\.staff)
        guard staves.count >= 2, let first = unionMidXs.min() else { return nil }
        let heights = staves.map { ($0.yLines.max() ?? 0) - ($0.yLines.min() ?? 0) }.sorted()
        let reach = heights[heights.count / 2]
        let band = (system.yRange.lowerBound - reach) ... (system.yRange.upperBound + reach)
        let own = classified.filter {
            $0.geometry.pageIndex == system.pageIndex && band.contains($0.geometry.origin.y)
        }
        var clefRight = false
        for glyph in own {
            let left = glyph.geometry.origin.x < first
            if isNotehead(glyph.semantic), left { return nil }
            if case .rest = glyph.semantic, left { return nil }
            if OMRClefReserve.isClef(glyph.semantic) {
                if left { return nil }
                clefRight = true
            }
        }
        return clefRight ? first : nil
    }
}
