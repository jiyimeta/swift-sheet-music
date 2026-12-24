#if canImport(CoreGraphics)
    import CoreGraphics
#endif
import Foundation

/// The blob half of the staff-line pass: how inked rows become one line,
/// and where inside that blob the LINE actually is.
///
/// Split from `RasterPage+StaffLines` because the two halves change for
/// different reasons — that file holds the measured GATES, this one holds
/// the geometry they are applied to — and together they run past the
/// file-length cap.
extension RasterPage {
    /// A run and the rows it spans.
    struct LineBlob {
        var x0: Int
        var x1: Int
        var yTop: Int
        var yBottom: Int
        /// Total run width on each row from `yTop` to `yBottom`, in raster
        /// order. Kept because the bounding box alone cannot say WHERE in
        /// the blob the line is — see `staffLineCoreRowWidthFraction`.
        var rowWidths: [Int]
        /// Each row's own left and right edge, same order. Kept for the
        /// same reason `rowWidths` is, one axis over: the box says how far
        /// the blob reaches, not how far the LINE does — see
        /// `coreSpan(of:)`.
        var rowX0: [Int]
        var rowX1: [Int]
    }

    /// Vertically adjacent runs that overlap in x become one blob.
    ///
    /// Rows are walked top to bottom and runs left to right — raster-scan
    /// order — so the output is a function of the mask alone, which the
    /// determinism contract requires and the run-twice gate checks.
    static func blobs(_ runsByRow: [[(x0: Int, x1: Int)]]) -> [LineBlob] {
        var open: [LineBlob] = []
        var closed: [LineBlob] = []
        for (y, runs) in runsByRow.enumerated() {
            var next: [LineBlob] = []
            var consumed = [Bool](repeating: false, count: runs.count)
            for var blob in open {
                var extended = false
                for (i, run) in runs.enumerated()
                    where !consumed[i] && run.x0 <= blob.x1 && run.x1 >= blob.x0
                {
                    blob.x0 = min(blob.x0, run.x0)
                    blob.x1 = max(blob.x1, run.x1)
                    // Several runs of one row can join the same blob; they
                    // are all that row's contribution, so they share its
                    // slot rather than adding one each.
                    if extended {
                        let last = blob.rowWidths.count - 1
                        blob.rowWidths[last] += run.x1 - run.x0 + 1
                        blob.rowX0[last] = min(blob.rowX0[last], run.x0)
                        blob.rowX1[last] = max(blob.rowX1[last], run.x1)
                    } else {
                        blob.yBottom = y
                        blob.rowWidths.append(run.x1 - run.x0 + 1)
                        blob.rowX0.append(run.x0)
                        blob.rowX1.append(run.x1)
                        extended = true
                    }
                    consumed[i] = true
                }
                if extended { next.append(blob) } else { closed.append(blob) }
            }
            for (i, run) in runs.enumerated() where !consumed[i] {
                next.append(LineBlob(
                    x0: run.x0, x1: run.x1, yTop: y, yBottom: y,
                    rowWidths: [run.x1 - run.x0 + 1],
                    rowX0: [run.x0], rowX1: [run.x1],
                ))
            }
            open = next
        }
        return closed + open
    }

    /// Thickest, in staff spaces, that the half-width core of a blob may be and still be only the line.
    ///
    /// A staff line is about a tenth of a space thick, and a flat beam is half a space. A beam that hangs from a line
    /// joins the line's blob, and once it runs over half the line's width its rows clear
    /// `staffLineCoreRowWidthFraction` and the core takes them as line. Measured on the clean raster of `DESIRE`
    /// (page index 5, 21px a space): a 274pt beam under a staff's second line made a core of 11 rows and put the line
    /// 1pt low against a 5pt spacing, and the evenness gate dropped the staff. A core thicker than this keeps only its
    /// rows as wide as the widest — see `staffLineFullRowWidthFraction`. 0.35 sits between a degraded line's third of a
    /// space and a beam's half.
    static let staffLineMaxCoreThicknessInSpaces = 0.35

    /// How wide a row must be, against its blob's widest, to be taken for a staff line by its width alone: where the
    /// half-width core is too thick to be only line (`staffLineMaxCoreThicknessInSpaces`), and where a blob holds two
    /// lines (`lineBlobs(splitting:spacingPx:)`). Foreign ink reaches it only by spanning nearly the whole system,
    /// which a beam, a rest or a chord does not.
    static let staffLineFullRowWidthFraction = 0.9

    /// Least gap, in staff spaces, between two groups of full-width rows of one blob for them to be two lines rather
    /// than one line with an eroded row. Lines lie a space apart; a line's own rows lie within a few pixels.
    static let staffLineSplitGapInSpaces = 0.5

    /// The lines inside one blob: one per group of full-width rows, when the groups lie apart.
    ///
    /// A blob is the rows whose runs touch, and ink between two staff lines can make them touch. Measured on the clean
    /// raster of `Groovynight_ソロ追加ver` (page index 8): a multimeasure rest's bar joined a staff's second and middle
    /// lines into one blob, the blob became one segment at the second line, and the staff, a line short, was dropped.
    /// Two groups of rows as wide as the line, half a space or more apart, can only be two lines; each keeps only its
    /// own rows, and the ink between them goes with neither.
    static func lineBlobs(splitting blob: LineBlob, spacingPx: Double) -> [LineBlob] {
        guard let widest = blob.rowWidths.max(), widest > 0 else { return [blob] }
        let floor = Double(widest) * staffLineFullRowWidthFraction
        let minGap = staffLineSplitGapInSpaces * spacingPx
        var groups: [ClosedRange<Int>] = []
        for (row, width) in blob.rowWidths.enumerated() where Double(width) >= floor {
            if let last = groups.last, Double(row - last.upperBound - 1) < minGap {
                groups[groups.count - 1] = last.lowerBound ... row
            } else {
                groups.append(row ... row)
            }
        }
        guard groups.count > 1 else { return [blob] }
        return groups.map { rows in
            LineBlob(
                x0: blob.rowX0[rows].min() ?? blob.x0, x1: blob.rowX1[rows].max() ?? blob.x1,
                yTop: blob.yTop + rows.lowerBound, yBottom: blob.yTop + rows.upperBound,
                rowWidths: Array(blob.rowWidths[rows]),
                rowX0: Array(blob.rowX0[rows]), rowX1: Array(blob.rowX1[rows]),
            )
        }
    }

    /// Where the LINE is inside its blob: the width-weighted centroid of
    /// the rows contiguous with the widest one that are themselves at
    /// least `staffLineCoreRowWidthFraction` of it.
    ///
    /// NOT the bounding box's midpoint, which merged ink drags off the
    /// line — see `staffLineCoreRowWidthFraction`. Weighted rather than
    /// snapped to the widest row alone so a line whose ink covers an even
    /// number of rows still reports the half-row centre between them.
    static func centerRow(_ blob: LineBlob, spacingPx: Double) -> Double {
        let midpoint = Double(blob.yTop + blob.yBottom) / 2
        guard let core = coreRows(of: blob, spacingPx: spacingPx) else { return midpoint }
        var weight = 0.0
        var moment = 0.0
        for row in core {
            weight += Double(blob.rowWidths[row])
            moment += Double(blob.rowWidths[row]) * Double(blob.yTop + row)
        }
        guard weight > 0 else { return midpoint }
        return moment / weight
    }

    /// The rows of a blob that are the LINE: those contiguous with the
    /// widest row and themselves at least `staffLineCoreRowWidthFraction`
    /// of it — or, when those are too many rows to be only a line
    /// (`staffLineMaxCoreThicknessInSpaces`), at least
    /// `staffLineFullRowWidthFraction` of it. Indices into `rowWidths` /
    /// `rowX0` / `rowX1`.
    private static func coreRows(of blob: LineBlob, spacingPx: Double) -> ClosedRange<Int>? {
        guard let widest = blob.rowWidths.max(), widest > 0,
              let peak = blob.rowWidths.firstIndex(of: widest)
        else { return nil }
        let core = rows(of: blob, around: peak, atLeast: Double(widest) * staffLineCoreRowWidthFraction)
        guard Double(core.count) > staffLineMaxCoreThicknessInSpaces * spacingPx else { return core }
        return rows(of: blob, around: peak, atLeast: Double(widest) * staffLineFullRowWidthFraction)
    }

    /// The rows contiguous with `peak` whose width is at least `floor`.
    private static func rows(of blob: LineBlob, around peak: Int, atLeast floor: Double) -> ClosedRange<Int> {
        var first = peak
        while first > 0, Double(blob.rowWidths[first - 1]) >= floor {
            first -= 1
        }
        var last = peak
        while last + 1 < blob.rowWidths.count,
              Double(blob.rowWidths[last + 1]) >= floor
        {
            last += 1
        }
        return first ... last
    }

    /// How far a blob's LINE reaches horizontally: the interval every one
    /// of its core rows covers, not the union of what any row reached.
    ///
    /// The y half of this was fixed first, and the x half is the same
    /// defect on the other axis. `rowRuns` bridges gaps up to
    /// `staffLineGapToleranceInSpaces`, which a broken line needs; at a
    /// line's END there is nothing to reconnect to, so the same tolerance
    /// reaches sideways into whatever ink sits near it. Measured on
    /// v2-eval: the instrument name "Tenor" in the left margin of
    /// `tex_0017` page 0 sits 4.5pt from its staff, and on ONE raster row
    /// of the staff's middle line the letters bridge in — that row runs
    /// 2117px where the line's other two run 2006px, and the blob's box
    /// takes the longest. `detectStaves` then builds the staff's `xRange`
    /// from the union, so the staff starts 26.7pt (5.9 staff spaces) left
    /// of where it does, and the score picks up a measure that is not
    /// there. Across 572 staves exactly four are affected, and the two of
    /// them on scorable renders are the ONLY two renders the whole
    /// `truthStaffLines` bisect mode wins on (+19 / +23 durP50).
    ///
    /// A line is 2–4 raster rows thick and every one of those rows spans
    /// the same x, so the intersection costs a clean line nothing and
    /// costs one row of foreign ink everything — as long as the rows are
    /// only ever TOO LONG. On a degraded page they are also too SHORT:
    /// erosion eats a row's ends, and there the widest row is the truest
    /// one and the intersection throws away real line. `staffLineCoreSpanFloor`
    /// is the line between the two regimes.
    private static func coreSpan(of blob: LineBlob, spacingPx: Double) -> (x0: Int, x1: Int) {
        let box = (x0: blob.x0, x1: blob.x1)
        guard let core = coreRows(of: blob, spacingPx: spacingPx) else { return box }
        var x0 = blob.rowX0[core.lowerBound]
        var x1 = blob.rowX1[core.lowerBound]
        for row in core {
            x0 = max(x0, blob.rowX0[row])
            x1 = min(x1, blob.rowX1[row])
        }
        guard x1 > x0,
              Double(x1 - x0 + 1) >= staffLineCoreSpanFloor * Double(blob.x1 - blob.x0 + 1)
        else { return box }
        return (x0, x1)
    }

    /// The raster rows and columns of a blob's LINE — its core rows over its core span — for the beam fit to tell a
    /// beam's own edge from a staff line merged onto it (`staffLineFreeFit`).
    static func staffLineBand(from blob: LineBlob, spacingPx: Double) -> StaffLineBand {
        let core = coreRows(of: blob, spacingPx: spacingPx) ?? 0 ... (blob.yBottom - blob.yTop)
        let span = coreSpan(of: blob, spacingPx: spacingPx)
        return StaffLineBand(
            x0: span.x0, x1: span.x1, rows: (blob.yTop + core.lowerBound) ... (blob.yTop + core.upperBound),
        )
    }

    /// `centerRow` averages row INDICES, and row `r` covers `r ..< r + 1` of the continuous frame `transform` maps,
    /// so the line's centre is half a row below it. Without the half row every raster staff line sat half a pixel
    /// high against the detector's glyph origins, which are continuous: the 64,654 key accidentals of val + test
    /// read 0.10–0.12 diatonic step low on average, and a raster staff line sat ~0.25pt off its vector twin, where
    /// it now sits within 0.05pt.
    static func segment(
        from blob: LineBlob, spacingPx: Double, transform: PageTransform, pageIndex: Int,
    ) -> PathSegment {
        let midRow = centerRow(blob, spacingPx: spacingPx) + 0.5
        let span = coreSpan(of: blob, spacingPx: spacingPx)
        let left = transform.point(x: Double(span.x0), y: midRow)
        let right = transform.point(x: Double(span.x1 + 1), y: midRow)
        let thicknessPt = Double(blob.yBottom - blob.yTop + 1) * (72.0 / transform.dpi)
        return PathSegment(
            kind: .horizontal,
            rect: CGRect(x: left.x, y: left.y, width: right.x - left.x, height: 0),
            lineWidth: CGFloat(thicknessPt),
            pageIndex: pageIndex,
            quad: nil,
            detectedFromRaster: true,
        )
    }
}
