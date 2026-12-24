#if canImport(CoreGraphics)
    import CoreGraphics
#endif
import Foundation

extension PDFImporter {
    /// Distil straight horizontal path segments + `staff5Lines` glyphs
    /// into 5-line `Staff` records on a single page.
    static func detectStaves(
        paths: [PathSegment],
        classified: [ClassifiedGlyph],
        pageIndex: Int,
    ) -> [Staff] {
        let clusters = clusterHorizontals(paths, pageIndex: pageIndex)
        // Notehead origins on this page, used by `barlineCandidates` to
        // reject note stems by a font-independent geometric test (a stem
        // always has a notehead within ~one notehead width; a barline does
        // not). Captured once here and threaded down.
        let noteheads = classified.filter {
            $0.geometry.pageIndex == pageIndex && isNotehead($0.semantic)
        }
        // Musical content (noteheads + rests) on this page, used to decide
        // whether a wide co-linear staff-line segment past the wide-cluster
        // span is a REAL measure (e.g. a clef / key-change bar the clustering
        // gate dropped) rather than a content-free phantom margin — see
        // `extendXRangeWithNarrowSegments`.
        let contentGlyphs = classified.filter {
            guard $0.geometry.pageIndex == pageIndex else { return false }
            if isNotehead($0.semantic) { return true }
            if case .rest = $0.semantic { return true }
            return false
        }
        var staves = pathDetectedStaves(
            clusters: clusters,
            paths: paths,
            pageIndex: pageIndex,
            noteheads: noteheads,
            contentGlyphs: contentGlyphs,
        )
        appendGlyphDetectedStaves(
            classified: classified,
            paths: paths,
            pageIndex: pageIndex,
            noteheads: noteheads,
            into: &staves,
        )
        appendOneLineStaves(
            clusters: clusters, paths: paths, classified: classified, pageIndex: pageIndex, noteheads: noteheads,
            into: &staves,
        )
        return droppingTimeSignatureStrokes(staves, classified: classified, pageIndex: pageIndex)
            .sorted { midline($0.yLines) < midline($1.yLines) }
    }

    // `midline(_:)` is shared from PDFImporter+Layout (internal static).

    /// Maximum midY distance for two co-linear horizontal segments to be
    /// treated as the SAME staff line. Must be **smaller than the staff
    /// line spacing** (the gap between adjacent lines of a 5-line staff),
    /// otherwise the five lines of one staff coalesce into a single
    /// cluster and the 5-window detector mis-reads three stacked staves as
    /// one tall band.
    ///
    /// Observed line spacing in MuseScore exports is ~4pt at this print
    /// size (and ~10pt at smaller sizes); the dashes that make up ONE line
    /// share a midY within ≤0.5pt. A 2pt tolerance safely coalesces the
    /// dashes of one line while keeping adjacent lines distinct even at the
    /// tightest spacing seen.
    static let lineMergeTolerance: CGFloat = 2.0

    /// Width gate for **line clustering** (`> 50pt`). This is intentionally
    /// CONSERVATIVE: it must admit only full-width staff lines so the
    /// even-spacing CV test in `pathDetectedStaves` sees an unpolluted line
    /// sequence. A *heavily-justified final bar* draws its five staff-line
    /// segments only ~20-30pt wide; admitting those here would not help (they
    /// belong to a staff already detected from its wider segments) and WOULD
    /// risk a non-staff decoration of similar width (hairpin, tuplet bracket,
    /// short rule) landing within `lineMergeTolerance` of a real line and
    /// dragging that line's averaged midY enough to break the CV test —
    /// dropping the whole staff (observed on ギブス page 5: a 22pt stroke at
    /// y≈165 sat 1.7pt from a real line and lost the staff). The narrow
    /// final-bar segments are instead folded into the OWNING staff's xRange by
    /// `extendXRangeWithNarrowSegments`, which keys on the staff's own line
    /// y's so a stray decoration can't corrupt detection. lineWidth is NOT
    /// gated (see below).
    ///
    /// lineWidth is intentionally NOT gated: real MuseScore PDFs report staff
    /// `w` operands ≥ ~1.8pt (MS3) or ≥ ~1pt (MS4), so any lineWidth threshold
    /// would either reject genuine staves or admit beams. The CV<0.1 5-window
    /// in `pathDetectedStaves` does the actual non-staff rejection.
    static let lineClusterWidthGate: CGFloat = 50

    /// Filter horizontal segments on the page and cluster them by midY.
    /// Co-linear dash segments of one staff line coalesce; adjacent staff
    /// lines stay separate (see `lineMergeTolerance`).
    private static func clusterHorizontals(
        _ paths: [PathSegment],
        pageIndex: Int,
    ) -> [[PathSegment]] {
        let horiz = paths.filter {
            $0.pageIndex == pageIndex
                && $0.kind == .horizontal
                && $0.rect.width > lineClusterWidthGate
        }
        var clusters: [[PathSegment]] = []
        for seg in horiz.sorted(by: { $0.rect.midY < $1.rect.midY }) {
            if let last = clusters.last, let lastSeg = last.last,
               abs(seg.rect.midY - lastSeg.rect.midY) < lineMergeTolerance
            {
                clusters[clusters.count - 1].append(seg)
            } else {
                clusters.append([seg])
            }
        }
        return clusters
    }

    /// Slide a 5-window over consecutive y-clusters; CV < 0.1 ⇒ staff.
    ///
    /// Line POSITION comes only from the wide (`> lineClusterWidthGate`)
    /// segments, keeping the CV test robust. After a staff is found, its
    /// xRange is EXTENDED with any narrow horizontal segment co-linear with
    /// one of the staff's five lines — this reaches the staff line segments of
    /// a heavily-justified final bar that the clustering gate (correctly)
    /// dropped, so the staff's xRange reaches the system's closing barline and
    /// the final measure cell is created (see F5 / 群青日和 m5).
    private static func pathDetectedStaves(
        clusters: [[PathSegment]],
        paths: [PathSegment],
        pageIndex: Int,
        noteheads: [ClassifiedGlyph],
        contentGlyphs: [ClassifiedGlyph],
    ) -> [Staff] {
        let pageHoriz = paths.filter {
            $0.pageIndex == pageIndex && $0.kind == .horizontal
        }
        let spacing = medianLineSpacing(pageHoriz)
        var staves: [Staff] = []
        let lineYs = clusters.map(lineY)
        var i = 0
        while i + 4 < lineYs.count {
            if isStaffWindow(clusters, lineYs, at: i) {
                i = staffWindowDroppingTheShorterEnd(clusters, lineYs, from: i)
                let ys = Array(lineYs[i ... (i + 4)])
                let xRange = extendXRangeWithNarrowSegments(
                    staffXRange(clusters[i ... (i + 4)]), lineYs: ys, spacing: spacing,
                    pageHoriz: pageHoriz, contentGlyphs: contentGlyphs,
                )
                staves.append(makeStaff(
                    yLines: ys,
                    xRange: xRange,
                    paths: paths,
                    pageIndex: pageIndex,
                    noteheads: noteheads,
                ))
                i += 5
            } else {
                i += 1
            }
        }
        return staves
    }

    /// Where a staff starts and ends: the middle of its five lines' starts, and of their ends.
    ///
    /// A staff's lines start and end together, so the outermost of them is not the staff's edge when ink beside one
    /// line carried it further. Measured on the clean raster of `365日` (page 0): the first system's middle line ran
    /// 11pt left of the other four, the staff started there, the system's opening barline then fell inside it, and the
    /// 11pt before it became a measure of its own that put that staff a measure behind every other for the whole score.
    /// A vector staff's lines share their ends, so the middle is the outermost.
    private static func staffXRange(_ window: ArraySlice<[PathSegment]>) -> ClosedRange<CGFloat> {
        let starts = window.map { $0.map(\.rect.minX).min() ?? 0 }.sorted()
        let ends = window.map { $0.map(\.rect.maxX).max() ?? 0 }.sorted()
        return starts[starts.count / 2] ... ends[ends.count / 2]
    }

    /// Least horizontal extent, as a fraction of the widest of the five, that every line of a staff must reach.
    static let staffLineMinExtentFractionOfStaff: CGFloat = 0.5

    /// True when no line of a five-line window is much shorter than the others: a staff's lines all span its system.
    ///
    /// Evenly spaced is not enough. A row of ledger lines one space below a staff, bridged by the raster front-end
    /// into one run, is evenly spaced with the staff's own lines, and the window that takes it — the first one, since
    /// the walk runs up the page from its lowest y — moves every pitch on the staff two steps and leaves the staff's
    /// real top line over. Measured on the clean raster once split staff lines were recovered
    /// (`RasterPage.binarizeWithStaffLineInk`): such rows came out 92–106pt wide against staff lines of 477–510pt
    /// (`Just The Way You Are_ⅲ`, `然らば`), over the page-relative floor
    /// `RasterPage.staffLineMinWidthFractionOfWidest` and under half their staff. The vector walk never sees one — its
    /// ledger lines are short segments `lineClusterWidthGate` drops.
    static func linesSpanOneSystem(_ window: ArraySlice<[PathSegment]>) -> Bool {
        let extents = window.map { cluster -> CGFloat in
            (cluster.map(\.rect.maxX).max() ?? 0) - (cluster.map(\.rect.minX).min() ?? 0)
        }
        guard let widest = extents.max(), widest > 0 else { return false }
        return extents.allSatisfy { $0 >= widest * staffLineMinExtentFractionOfStaff }
    }

    /// Where one line of a cluster is: its segments' midY, weighted by their width.
    ///
    /// Not their plain mean. A cluster takes every wide segment within `lineMergeTolerance`, and on the raster that
    /// includes ink that only lies along a line: measured on the clean raster of `Love Again(download)` (page index 2),
    /// the flat top of a 109pt slur a third of a space above a staff's fourth line came out as its own segment, the
    /// mean put the line 0.7pt off against a 4.7pt spacing, and the evenness gate dropped the staff. Weighted, a 527pt
    /// line outvotes it. A vector line's dashes share one y, so their weights do not move it.
    static func lineY(_ cluster: [PathSegment]) -> CGFloat {
        let width = cluster.map(\.rect.width).reduce(0, +)
        guard width > 0 else { return cluster.map(\.rect.midY).reduce(0, +) / CGFloat(max(1, cluster.count)) }
        return cluster.map { $0.rect.midY * $0.rect.width }.reduce(0, +) / width
    }

    /// Coefficient of variation of pairwise gaps in a y-sequence.
    static func gapCV(_ ys: [CGFloat]) -> CGFloat {
        let gaps = zip(ys.dropFirst(), ys).map { $0 - $1 }
        guard !gaps.isEmpty else { return .infinity }
        let mean = gaps.reduce(0, +) / CGFloat(gaps.count)
        let variance = gaps
            .map { ($0 - mean) * ($0 - mean) }
            .reduce(0, +) / CGFloat(gaps.count)
        return mean > 0 ? sqrt(variance) / mean : .infinity
    }

    /// Synthesise a staff from each `staff5Lines` glyph — but ONLY in
    /// regions where path detection found no staff. The glyph fallback
    /// exists for documents that draw the staff as one `U+E003` glyph
    /// instead of stroked lines; when stroked lines ARE present (the
    /// common case), the path detector is authoritative and the glyph
    /// must not add a near-duplicate staff offset by a few points.
    ///
    /// Dedup is therefore a **y-band overlap** test (not a midline match
    /// within 5pt): the glyph's origin.y may be a baseline rather than the
    /// optical midline, so an exact-midline test let a ~10pt-offset glyph
    /// slip past and create a phantom 6th staff per system.
    private static func appendGlyphDetectedStaves(
        classified: [ClassifiedGlyph],
        paths: [PathSegment],
        pageIndex: Int,
        noteheads: [ClassifiedGlyph],
        into staves: inout [Staff],
    ) {
        for g in classified where g.geometry.pageIndex == pageIndex {
            guard case .staff5Lines = g.semantic else { continue }
            let yMid = g.geometry.origin.y
            let lineSpacing = g.geometry.fontSize / 4 // SMuFL design metric
            let ys = (0 ..< 5).map { yMid - lineSpacing * 2 + lineSpacing * CGFloat($0) }
            // Skip if this glyph's y-band overlaps any path-detected staff
            // (with a one-line-spacing slop for baseline/midline drift).
            let gLo = (ys.first ?? yMid) - lineSpacing
            let gHi = (ys.last ?? yMid) + lineSpacing
            let overlaps = staves.contains { s in
                let sLo = s.yLines.first ?? 0
                let sHi = s.yLines.last ?? 0
                return gLo <= sHi && sLo <= gHi
            }
            if overlaps { continue }
            let xMin = g.geometry.origin.x
            let xMax = g.geometry.origin.x + g.geometry.advance
            staves.append(makeStaff(
                yLines: ys,
                xRange: xMin ... xMax,
                paths: paths,
                pageIndex: pageIndex,
                noteheads: noteheads,
            ))
        }
    }

    static func makeStaff(
        yLines: [CGFloat],
        xRange: ClosedRange<CGFloat>,
        paths: [PathSegment],
        pageIndex: Int,
        noteheads: [ClassifiedGlyph],
    ) -> Staff {
        Staff(
            pageIndex: pageIndex,
            yLines: yLines,
            xRange: xRange,
            barlineCandidates: barlineCandidates(
                in: paths,
                xRange: xRange,
                yRange: (yLines.first ?? 0) ... (yLines.last ?? 0),
                pageIndex: pageIndex,
                noteheads: noteheads,
            ),
        )
    }

    private static func barlineCandidates(
        in paths: [PathSegment],
        xRange: ClosedRange<CGFloat>,
        yRange: ClosedRange<CGFloat>,
        pageIndex: Int,
        noteheads: [ClassifiedGlyph],
    ) -> [PathSegment] {
        // A true barline is a stand-alone vertical that SPANS the staff
        // height — from (near) the top line to (near) the bottom line.
        // The previous predicate merely required intersection, so every
        // note stem / ledger / bracket arm that crossed the staff band was
        // counted as a barline, inflating measure counts (observed: a
        // single system staff split into 79 "measures"). Require the
        // path's y-extent to cover ≥ 85% of the staff height and to reach
        // close to both the top and bottom staff lines.
        let staffHeight = yRange.upperBound - yRange.lowerBound
        guard staffHeight > 0 else { return [] }
        // The five staff lines span four inter-line gaps, so one staff space
        // (spatium) is a quarter of the staff height. All tolerances below
        // are expressed as multiples of this, NOT absolute points, so the
        // rule holds across print sizes and music fonts.
        let spatium = staffHeight / 4
        // Tolerance ≈ one inter-line gap — a barline may overshoot or fall
        // just short of the outer lines.
        let tol = max(spatium, 2)

        // FONT-INDEPENDENT stem rejection. The previous round gated on
        // stroke width (barline ≥ 1.3× staff-line width), calibrated to one
        // Leland score where bars were ~3.6pt and stems ~2.2pt. On MScore /
        // Bravura exports a note stem is strokes about as thick as a
        // barline, so that gate admitted stems as barlines → nearly every
        // note's stem became a measure boundary (observed: 君とParadiso
        // 112→633, 地球儀 62→440, カゲロウ 192→1921).
        //
        // The decisive, font-independent signal is the NOTEHEAD: a note stem
        // ALWAYS abuts its own notehead (within ~one notehead width), while a
        // real barline never has a notehead that close — the measure's last
        // note ends with the engraving right-margin before the bar, and the
        // next measure's first note opens after the bar's left margin. So a
        // vertical is a STEM (rejected) when a notehead origin lies just to
        // its LEFT (stem-up attaches at the notehead's right edge) or
        // essentially overlaps it (stem-down / chord). Empirically across the
        // corpus, stem noteheads sit ≤ ~1.3 spatium to the left while real
        // barlines have no notehead within ≥ ~3 spatium on that side; 2.0
        // spatium is a safe split. A tight right window (0.6 spatium) catches
        // stem-down / overlapping noteheads without rejecting a barline whose
        // next-measure note opens ~1.5 spatium to its right.
        let leftReject = spatium * 2.0
        let rightReject = spatium * 0.6
        // Notehead membership is restricted to this staff's own y-band
        // (≈ 3 ledger positions outside each outer line) so a neighbouring
        // staff's notes can't veto this staff's barlines.
        let yBand = spatium * 3
        let yLo = yRange.lowerBound - yBand
        let yHi = yRange.upperBound + yBand
        let staffNoteheads = noteheads.filter {
            $0.geometry.origin.y >= yLo && $0.geometry.origin.y <= yHi
        }

        // DEFENSE-IN-DEPTH for a heavily-justified FINAL bar. The staff's
        // xRange is derived from its surviving staff-line segments (plus the
        // narrow-segment extension); when the last bar's narrow segments are
        // missing entirely, or end a hair short of the engraved barline, the
        // genuine full-height closing barline can sit just OUTSIDE [lo, hi] and
        // the strict `contains` test drops it → the final measure vanishes.
        // Pad the membership window by HALF a staff space so a barline within
        // that slop of either edge is still owned by this staff. The slop is
        // tiny relative to a measure (≤ ½ space), so it can't pull in a
        // neighbouring measure's interior barline.
        let xSlop = spatium * 0.5
        let xLoPad = xRange.lowerBound - xSlop
        let xHiPad = xRange.upperBound + xSlop

        return paths.filter { p in
            guard p.pageIndex == pageIndex, p.kind == .vertical,
                  p.rect.midX >= xLoPad, p.rect.midX <= xHiPad
            else { return false }
            let coverage = p.rect.height
            guard coverage >= staffHeight * 0.85 else { return false }
            // Endpoints must straddle the staff: top reaches near the upper
            // line, bottom reaches near the lower line.
            //
            // A RASTER vertical must reach closer: half a staff space. The
            // raster front-end assembles a vertical from the column runs of
            // adjacent columns, so a slanted stroke made of short runs comes
            // out as one blob as tall as their union — the treble clef's
            // spine, once the length floor admits 2.0 sp runs, stands 4.1 sp
            // tall in every treble staff of a system, ~6pt right of its
            // opening barline, 0.88 sp above the bottom line and 1.06 sp over
            // the top one. Inside the one-space reach it became a candidate
            // in enough staves to clear `systemBarlineUnion`'s quorum, and the
            // system gained an empty measure that set every later one an
            // index late (Now_is_the_time 0.76 -> 0.16). Raster barlines on
            // the same pages end within 0.17 sp of both lines. Vector paths
            // keep the old reach, so the vector path is unchanged.
            let reach = p.detectedFromRaster ? spatium * 0.5 : tol
            let reachesTop = p.rect.maxY >= yRange.upperBound - reach
            let reachesBottom = p.rect.minY <= yRange.lowerBound + reach
            guard reachesTop, reachesBottom else { return false }
            // Reject if a notehead abuts this vertical (⇒ it is a note stem).
            let x = p.rect.midX
            let hasAbuttingNotehead = staffNoteheads.contains { g in
                let d = g.geometry.origin.x - x // + ⇒ notehead is right of vertical
                return d >= -leftReject && d <= rightReject
            }
            return !hasAbuttingNotehead
        }
    }
}
