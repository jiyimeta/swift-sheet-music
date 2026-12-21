#if canImport(CoreGraphics)
    import CoreGraphics
#endif
import Foundation

/// One-line percussion staves (MuseScore's `perc1Line`: a clap, a tambourine). `pathDetectedStaves` looks only for
/// five evenly spaced lines, so such a staff was never found and every note on it was lost: 840 notes across the
/// val+test corpus, 287 of them on one staff of `私らしく生きてみたい`.
extension PDFImporter {
    /// How far, in staff spaces, a lone line's ends may lie from a five-line staff's for the two to share a system.
    /// A vector one-line staff's ends match its system's to 0.1 sp; the clean raster starts its line 0.9 sp late.
    static let oneLineEndTolerance: CGFloat = 1.5

    /// Least distance, in staff spaces, from a lone line to the nearest line of another staff. A one-line staff
    /// spans two spaces either side of its line, and the closest measured stood 6.4 sp from its neighbour.
    static let oneLineMinClearance: CGFloat = 4

    /// Where a one-line staff's percussion clef stands, in staff spaces right of its line's start: 0.85–1.0 on the
    /// vector, 0.9–1.5 on the clean raster.
    static let oneLineClefReach: ClosedRange<CGFloat> = -1 ... 3

    /// Add a staff for every lone wide line that is a one-line percussion staff.
    ///
    /// A lone line is one: its ends are a five-line staff's ends (it spans its system), it stands clear of every
    /// staff, and a percussion clef opens it. Measured on the vector pages of the 12 songs that have such staves or
    /// share their layout, every lone line whose ends matched a staff's was one, opened by its clef; the clef is
    /// still required, since a volta or a frame line could span a system. The staff gets the five `yLines` a staff
    /// centred on the line would have: MuseScore lays it out that way (its barlines reach two spaces either side of
    /// the line, and its rests and clef sit on the line as on a five-line middle line), so barlines, glyph bands and
    /// rests work as on any staff. Only its drums read differently (`percussionAnchor`).
    static func appendOneLineStaves(
        clusters: [[PathSegment]], paths: [PathSegment], classified: [ClassifiedGlyph], pageIndex: Int,
        noteheads: [ClassifiedGlyph], into staves: inout [Staff],
    ) {
        let clefs = classified.filter { glyph in
            guard glyph.geometry.pageIndex == pageIndex, case .clefPercussion = glyph.semantic else { return false }
            return true
        }
        guard !clefs.isEmpty else { return }
        let fiveLine = staves.filter { $0.drawnLineCount == 5 && staffSpace($0) > 0 }
        for cluster in clusters {
            let y = lineY(cluster)
            let start = cluster.map(\.rect.minX).min() ?? 0
            let end = cluster.map(\.rect.maxX).max() ?? 0
            let sharing = fiveLine.filter { staff in
                let reach = oneLineEndTolerance * staffSpace(staff)
                return abs(start - staff.xRange.lowerBound) <= reach && abs(end - staff.xRange.upperBound) <= reach
            }
            guard let system = sharing.min(by: { distance(from: y, to: $0) < distance(from: y, to: $1) }) else {
                continue
            }
            let space = staffSpace(system)
            guard staves.allSatisfy({ distance(from: y, to: $0) >= oneLineMinClearance * space }) else { continue }
            let opened = clefs.contains { clef in
                let across = (clef.geometry.origin.x - start) / space
                return oneLineClefReach.contains(across) && abs(clef.geometry.origin.y - y) <= space * 0.5
            }
            guard opened else { continue }
            var staff = makeStaff(
                yLines: (-2 ... 2).map { y + CGFloat($0) * space },
                xRange: min(start, system.xRange.lowerBound) ... max(end, system.xRange.upperBound),
                paths: paths,
                pageIndex: pageIndex,
                noteheads: noteheads,
            )
            staff.drawnLineCount = 1
            staves.append(staff)
        }
    }

    /// The anchor a one-line staff's drums read from.
    ///
    /// MuseScore numbers a one-line staff's drums from its line as it numbers a five-line staff's from the top line
    /// (`perc1Line` has no step offset), so a drum drawn on the line is drumset line 0, the five-line top line's.
    /// Every one-line instrument in the corpus sits there. The staff's `yLines` are centred on the line, so its drums
    /// read from a bottom line two spaces further down: a notehead on the line is 8 steps above it.
    static func percussionAnchor(_ anchor: StaffAnchor, drawnLineCount: Int) -> StaffAnchor {
        guard drawnLineCount == 1 else { return anchor }
        var shifted = anchor
        shifted.bottomY -= 2 * anchor.lineSpacing
        return shifted
    }

    private static func staffSpace(_ staff: Staff) -> CGFloat {
        guard let lo = staff.yLines.min(), let hi = staff.yLines.max() else { return 0 }
        return (hi - lo) / 4
    }

    /// How far `y` lies outside the band of `staff`'s lines: 0 inside it.
    private static func distance(from y: CGFloat, to staff: Staff) -> CGFloat {
        guard let lo = staff.yLines.min(), let hi = staff.yLines.max() else { return .infinity }
        return max(0, lo - y, y - hi)
    }
}
