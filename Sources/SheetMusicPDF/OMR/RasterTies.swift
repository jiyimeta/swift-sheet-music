#if canImport(CoreGraphics)
    import CoreGraphics
#endif
import Foundation
import SheetMusicCore

/// Reads a tie off the ink between two noteheads on one staff line or space, as the curve a vector page carries.
///
/// The raster page had no curve at all, so a tie into a barline never carried its note's accidental over: on
/// `私らしく生きてみたい` a chord ending one measure on a natural D ties into the next, whose first chord the key then read
/// as D♯ — twelve times. A tie joins two noteheads at the same height; this looks between each such pair for a thin
/// run of ink crossing the whole gap within `bandReachInSpaces` of their middle, and hands it over as a `CurveArc`,
/// which `PDFImporter.detectTies` pairs with the two heads as it pairs a vector one.
enum RasterTies {
    /// Two noteheads this close in height, in staff spaces, sit on the same line or space.
    static let sameLineToleranceInSpaces = 0.25
    /// How far above and below the heads' middle, in staff spaces, the tie is looked for: MuseScore draws it under or
    /// over the heads, about half a space off, and an inner tie of a chord level with them.
    static let bandReachInSpaces = 1.6
    /// A tie is a tenth to a fifth of a staff space thick at its middle; a beam is half.
    static let maxThicknessInSpaces = 0.35
    /// A black notehead's width; the gap the tie crosses starts this far right of the left head's origin.
    static let headWidthInSpaces = 1.18
    /// The tie's ink stays this far, in staff spaces, clear of each head, and is looked for only inside that.
    static let headClearanceInSpaces = 0.1
    /// The gap's ends the run must reach within, in staff spaces: an augmentation dot or a stem may sit in the way.
    static let endReachInSpaces = 0.8
    /// The longest stretch, in staff spaces, the run may break off — where it crosses a barline or a staff line.
    static let maxBreakInSpaces = 0.4
    /// The share of the gap's columns the run has ink in.
    static let minCoverage = 0.6
    /// The narrowest gap, in staff spaces, a tie is looked for in.
    static let minGapInSpaces = 0.5
    /// A notehead this close in height, in staff spaces, between the two is on their staff: the two are no tie.
    static let staffReachInSpaces = 4.0

    /// The tie arcs between same-line noteheads among `glyphs`, read off `bitmap`.
    static func curves(
        glyphs: [ClassifiedGlyph], bitmap: GrayBitmap, transform: PageTransform, staffSpacingPt: Double,
    ) -> [CurveArc] {
        guard staffSpacingPt > 0 else { return [] }
        let heads = glyphs.filter { PDFImporter.isNotehead($0.semantic) }
            .sorted { $0.geometry.origin.x < $1.geometry.origin.x }
        guard heads.count > 1 else { return [] }
        let perPoint = transform.dpi / 72
        let spacePx = staffSpacingPt * perPoint
        let threshold = RasterPage.otsuThreshold(bitmap)
        func ink(_ col: Int, _ row: Int) -> Bool {
            col >= 0 && row >= 0 && col < bitmap.width && row < bitmap.height
                && bitmap.pixels[row * bitmap.width + col] <= threshold
        }
        let space = CGFloat(staffSpacingPt)
        let sameLine = CGFloat(sameLineToleranceInSpaces) * space
        let headWidth = CGFloat(headWidthInSpaces) * space
        var arcs: [CurveArc] = []
        for (index, left) in heads.enumerated() {
            let origin = left.geometry.origin
            guard let right = heads[(index + 1)...].first(where: {
                $0.geometry.pageIndex == left.geometry.pageIndex && abs($0.geometry.origin.y - origin.y) <= sameLine
                    && $0.geometry.origin.x > origin.x + headWidth
            }), right.geometry.origin.x - origin.x <= PDFImporter.tieWidthMax + headWidth
            else { continue }
            // A tie joins a note to the next one; a head between them on the staff makes the ink a slur or a beam.
            let between = (origin.x + headWidth / 2) ... (right.geometry.origin.x - headWidth / 2)
            guard !heads.contains(where: {
                $0.geometry.pageIndex == left.geometry.pageIndex && between.contains($0.geometry.origin.x)
                    && abs($0.geometry.origin.y - origin.y) <= CGFloat(staffReachInSpaces) * space
            }) else { continue }
            let clearance = headClearanceInSpaces * staffSpacingPt
            let first = Int((Double(origin.x + headWidth) + clearance) * perPoint)
            let last = Int((Double(right.geometry.origin.x) - clearance) * perPoint)
            guard Double(last - first) >= minGapInSpaces * spacePx else { continue }
            let middle = Int((Double(transform.heightPx) - Double(origin.y) * perPoint).rounded())
            let lines = throughLines(
                middle: middle,
                outside: (
                    Int(Double(origin.x) * perPoint - lineProbeInSpaces * spacePx),
                    Int(Double(right.geometry.origin.x + headWidth) * perPoint + lineProbeInSpaces * spacePx),
                ),
                spacePx: spacePx, ink: ink,
            )
            let dark = { (col: Int, row: Int) in ink(col, row) && lines[col]?.contains { $0.contains(row) } != true }
            guard let run = trace(first: first, last: last, middle: middle, spacePx: spacePx, dark: dark) else {
                continue
            }
            let start = transform.point(x: Double(run.start.col), y: run.start.row)
            let end = transform.point(x: Double(run.end.col + 1), y: run.end.row)
            let top = transform.point(x: 0, y: run.rows.lowerBound).y
            let bottom = transform.point(x: 0, y: run.rows.upperBound).y
            arcs.append(CurveArc(
                bbox: CGRect(x: start.x, y: bottom, width: end.x - start.x, height: top - bottom),
                leftPoint: start, rightPoint: end, pageIndex: left.geometry.pageIndex,
            ))
        }
        return arcs
    }

    struct Run {
        var start: (col: Int, row: Double)
        var end: (col: Int, row: Double)
        var rows: ClosedRange<Double>
    }

    /// The best-covered thin run of ink from near column `first` to near column `last`, within `bandReachInSpaces`
    /// of row `middle`, stepping at most a pixel and a half up or down from one column to the next.
    static func trace(
        first: Int, last: Int, middle: Int, spacePx: Double, dark: (Int, Int) -> Bool,
    ) -> Run? {
        let reach = Int((bandReachInSpaces * spacePx).rounded())
        let thick = max(2, Int((maxThicknessInSpaces * spacePx).rounded()))
        let maxBreak = max(2, Int((maxBreakInSpaces * spacePx).rounded()))
        let endReach = Int((endReachInSpaces * spacePx).rounded())
        // A chain ending at (column, centre): the column it started at, its first centre, its ink columns and rows.
        struct Chain {
            var startCol: Int
            var startRow: Double
            var hits: Int
            var rows: ClosedRange<Double>
        }
        var recent: [(col: Int, centre: Double, chain: Chain)] = []
        var best: (chain: Chain, endCol: Int, endRow: Double)?
        for col in first ... last {
            var centres: [Double] = []
            var row = middle - reach
            while row <= middle + reach {
                guard dark(col, row) else {
                    row += 1
                    continue
                }
                var bottom = row
                while bottom + 1 <= middle + reach, dark(col, bottom + 1) {
                    bottom += 1
                }
                // Rows `row ... bottom` cover `row ..< bottom + 1` of the frame `transform` maps.
                if bottom - row + 1 <= thick { centres.append(Double(row + bottom + 1) / 2) }
                row = bottom + 1
            }
            recent.removeAll { col - $0.col > maxBreak + 1 }
            var here: [(col: Int, centre: Double, chain: Chain)] = []
            for centre in centres {
                let previous = recent.filter { abs($0.centre - centre) <= 1.5 * Double(col - $0.col) }
                    .max { ($0.chain.hits, -$0.chain.startCol) < ($1.chain.hits, -$1.chain.startCol) }
                var chain = previous?.chain ?? Chain(startCol: col, startRow: centre, hits: 0, rows: centre ... centre)
                chain.hits += 1
                chain.rows = min(chain.rows.lowerBound, centre) ... max(chain.rows.upperBound, centre)
                here.append((col, centre, chain))
                if chain.startCol <= first + endReach, col >= last - endReach,
                   Double(chain.hits) >= minCoverage * Double(last - first + 1),
                   chain.hits > best?.chain.hits ?? 0
                {
                    best = (chain, col, centre)
                }
            }
            recent += here
        }
        guard let best else { return nil }
        return Run(
            start: (best.chain.startCol, best.chain.startRow), end: (best.endCol, best.endRow), rows: best.chain.rows,
        )
    }

    /// How far outside the two heads, in staff spaces, a line through them is looked for. A ledger line reaches a
    /// third of a space past its head; a staff line runs on.
    static let lineProbeInSpaces = 0.5
    /// The share of the columns from one outside probe to the other a line through the heads has ink in.
    static let lineCoverage = 0.9
    /// How far past a line's rows, in staff spaces, the tie is not traced: a scanned line's edge wavers.
    static let lineMarginInSpaces = 0.1

    /// The pixels, column by column, of each line within `bandReachInSpaces` of `middle` that runs through both heads
    /// from one `outside` column to the other, with `lineMarginInSpaces` around them. A line is followed from the
    /// left column a row up or down at a time — a scanned staff line is seldom level over a few spaces — keeping its
    /// row while it can, and counts when it reaches the right column with ink in `lineCoverage` of the columns. On
    /// `SHINY_DAYS_long` the staff line through a run of notes on it was the tie traced between each two, and a D♮
    /// after two D♯ took the sharp.
    static func throughLines(
        middle: Int, outside: (left: Int, right: Int), spacePx: Double, ink: (Int, Int) -> Bool,
    ) -> [Int: [ClosedRange<Int>]] {
        let reach = Int((bandReachInSpaces * spacePx).rounded())
        let margin = max(1, Int((lineMarginInSpaces * spacePx).rounded()))
        let thick = max(2, Int((maxThicknessInSpaces * spacePx).rounded()))
        guard outside.right > outside.left else { return [:] }
        var masked: [Int: [ClosedRange<Int>]] = [:]
        var taken: [Int] = []
        for start in (middle - reach) ... (middle + reach)
            where ink(outside.left, start) && !taken.contains(where: { abs($0 - start) <= thick })
        {
            var row = start
            var hits = 0
            var path: [(col: Int, row: Int)] = []
            for col in outside.left ... outside.right {
                if let next = [row, row - 1, row + 1].first(where: { ink(col, $0) }) {
                    row = next
                    hits += 1
                }
                path.append((col, row))
            }
            guard ink(outside.right, row) || ink(outside.right, row - 1) || ink(outside.right, row + 1),
                  Double(hits) >= lineCoverage * Double(path.count)
            else { continue }
            taken.append(start)
            for (col, row) in path {
                var top = row
                var bottom = row
                while ink(col, top - 1), row - top < thick {
                    top -= 1
                }
                while ink(col, bottom + 1), bottom - row < thick {
                    bottom += 1
                }
                masked[col, default: []].append((top - margin) ... (bottom + margin))
            }
        }
        return masked
    }
}
