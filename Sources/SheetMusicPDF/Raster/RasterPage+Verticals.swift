#if canImport(CoreGraphics)
    import CoreGraphics
#endif
import Foundation

extension RasterPage {
    /// Shortest column run emitted as a `.vertical`, in staff spaces.
    ///
    /// **This floor stopped being a classifier.** For most of this
    /// stage's life it was the only thing separating stems from the
    /// strokes inside clefs, accidentals and time signatures — ink the
    /// vector path never emits as paths at all, because MuseScore draws
    /// those as glyphs. Length cannot actually make that separation: the
    /// two populations overlap, and every value traded one against the
    /// other. Swept through the hybrid on 177 renders, back when it was
    /// the sole discriminator:
    ///
    ///     floor    pitch p50   pitch mean   dur p50   dur mean
    ///     2.0      52          46.6         38        42.0
    ///     2.5      66          54.0         51        48.5
    ///     3.0      66          54.1         52        48.6
    ///     3.5      98          65.4         55        50.3
    ///     4.0      93          64.5         38        40.7
    ///
    /// 3.5 won that trade, and it cost about 6,200 real verticals —
    /// measured directly by profiling every truth vertical over 299
    /// pages: 100% missed at 2.0 sp, 90% at 2.5, 47% at 3.0, 0.3% at 3.5.
    /// Those missing stems were the largest single item in the duration
    /// gap; substituting the ORACLE's verticals moved duration p50 from
    /// 59 to 75 against a ceiling of 82, while substituting its beams
    /// moved it to 62.
    ///
    /// The separation now happens where it can actually be made —
    /// downstream in `PDFImporter.isStem`, which has the noteheads and
    /// can ask whether one sits at an END of the vertical. With that in
    /// place the floor's job is only to keep notehead-interior ink and
    /// pure noise out, and it can drop to admit the real stems. Swept
    /// again, at the `stemHeadEndToleranceInSpaces` of the time, 0.25
    /// (that gate has since moved to 0.5; the grid below re-took this
    /// column there and 2.5 still wins):
    ///
    ///     floor         pitch p50   pitch mean   dur p50   dur mean
    ///     2.0           94          72.4         74        63.3
    ///     2.5           94          72.6         74        63.4
    ///     3.0           94          72.3         73        63.0
    ///     3.5 (+ rescue) 96         72.8         60        55.7
    ///
    /// 2.0 and 2.5 are identical, so 2.5 is chosen for the same result on
    /// less admitted ink. Exact measure counts are 142/198 at every value
    /// including the old 3.5 — structure never moved, which is the
    /// signature of a change confined to the stem consumer.
    ///
    /// **The floor and the end gate are NOT two halves of one filter**,
    /// which is worth stating because it looks like they should be — the
    /// floor cuts short junk, the gate cuts junk no notehead sits at the
    /// end of, and nobody had swept them together. Swept as a GRID on
    /// v2-eval at the gate's new 0.5, the floor does nothing at all:
    ///
    ///     floor   pitch p50   pitch mean   dur p50   dur mean
    ///     2.0     100.0       76.8         82.0      73.2
    ///     2.25    100.0       76.8         82.0      73.2
    ///     2.5     100.0       76.8         82.0      73.2
    ///     3.0      99.0       76.6         81.5      73.0
    ///
    /// Identical to the decimal below 3.0, and 3.0 is WORSE — raising it
    /// to cut false positives (which it does: seam fp 3739 -> 852) costs
    /// real beamed stems for nothing, because the gate has already
    /// rejected the junk the floor was aimed at. 2.5 stayed.
    ///
    /// **Moved to 2.25 on the MuseScore corpus**, where it is not flat.
    /// v2-eval had no stems in the band; the mscz scans do: probed on the
    /// eighths that read as quarters, ~4,900 had no stem at all, and on
    /// four of the worst songs 790 of 853 had their stem in the pixels as a
    /// run of 2.375–2.625 sp — a beamed stem that the beam meets early —
    /// just under the floor. Each one costs its note and, because the beam
    /// then spans one stem, leaves it a stub that gives the neighbour no
    /// level either. Swept with both floors moved together (82-class
    /// epoch 7, clean raster full-note F1, change against 2.5):
    ///
    ///     floor   val       test      songs down >= 5pt
    ///     2.5     0         0         -
    ///     2.375   +1.40     +2.31     none
    ///     2.25    +1.57     +2.37     none
    ///     2.125   +1.90     +2.60     1 (test)
    ///     2.0     -0.40     +2.55     2 (val)
    ///     1.75    -0.40     +2.54     2 (val)
    ///
    /// It shipped at 2.25, the lowest value then clear of two kinds of
    /// ink in the [2.0, 2.25) band that are no stems:
    ///
    /// - the treble clef's spine, which became a barline candidate in
    ///   every treble staff and gave the first system an empty measure
    ///   (the two val songs: every later measure paired one index late,
    ///   0.76 -> 0.16 on one) — a raster barline now has to reach within
    ///   half a space of the outer lines (`barlineCandidates`);
    /// - the column through the centres of chord heads a third apart,
    ///   which `isStem` gave to the lower head (−6 pt on one test song) —
    ///   now rejected by `liesWithinStackedNoteheads`.
    ///
    /// **Moved to 2.0** with both in place (same model and metric, change
    /// against 2.25): val +0.42, test +0.42, 35 songs up by 0.5 pt or
    /// more, none down by 0.5 pt, and the vector rows identical (204 of
    /// 204) — the floor is raster-only. 2.125 is the same to 0.03 pt; at
    /// 2.0 the drum stems that run 2.15–2.2 sp from an x-head to its beam
    /// are kept as well. Below 2.0 the 2.5-based sweep above was flat.
    ///
    /// `OMR_VERTICAL_MIN_SP` overrides it for a sweep — see
    /// `sweepOverride` below.
    static let verticalMinLengthInSpaces = sweepOverride("OMR_VERTICAL_MIN_SP") ?? 2.0

    /// Shortest column run kept when it TOUCHES A DETECTED BEAM, in staff
    /// spaces.
    ///
    /// A beamed note's stem is shortened — the beam comes to meet it — so
    /// the plain floor above, which sits at a free stem's length, cuts
    /// exactly the stems that carry beam membership. Measured, that is
    /// what caps duration: on `tex_0028` the note values collapse
    /// `16:14->8 8:9->3 q:13->32`, i.e. beamed notes arriving as quarters
    /// because their stems never reached the rhythm pass. The profile
    /// says ~8,400 genuine verticals live below 3.5 sp.
    ///
    /// Length alone cannot separate those from the clef and accidental
    /// strokes the floor exists to reject — but a beam can. This stage
    /// detects beams before verticals, and a clef stroke does not touch
    /// one while a shortened stem always does.
    ///
    /// Swept on 177 renders (the plain floor stays at 3.5 throughout):
    ///
    ///     beamed floor   pitch p50   pitch mean   dur p50   measures exact
    ///     (no rule)      98          65.4         55        130
    ///     1.5            83          61.4         58        127
    ///     2.5            97          65.2         58        130
    ///     3.0            97          65.2         58        130
    ///
    /// 2.5 and 3.0 are identical, so the whole gain comes from the
    /// [3.0, 3.5) band — a beamed stem is only slightly shorter than a
    /// free one. 3.0 is chosen for the same result on less admitted ink.
    /// At 1.5 the rule starts pulling in notehead-interior ink, which
    /// sits directly under a beam in a beamed chord, and costs 15 points
    /// of pitch to buy the same 3 points of duration.
    ///
    /// **SUPERSEDED, and now equal to the plain floor, which makes the
    /// beam-touch branch below unreachable.** The rule was a proxy for
    /// the question `isStem` can now ask directly — is this vertical a
    /// note's stem? — and the proxy is strictly worse. Measured at the
    /// `stemHeadEndToleranceInSpaces` of the time, 0.25:
    ///
    ///     plain / beamed   pitch p50   dur p50
    ///     3.5 / 2.5        96          60      <- rescue live
    ///     3.0 / 2.5        94          73
    ///     2.5 / 2.5        94          74      <- rescue unreachable
    ///
    /// Keeping the plain floor high enough to leave the rescue reachable
    /// costs 14 duration points to buy 2 of pitch, because the rescue
    /// only ever reaches BEAMED stems while the notehead-end predicate
    /// reaches every stem. Left in place rather than deleted: it is the
    /// only discriminator here that survives on a page whose noteheads
    /// were missed, and this value is still live as the column-run filter
    /// (`minLengthPx`) even while the branch is not. It moves with the
    /// plain floor (2.25, then 2.0), and has to: as the column-run filter
    /// it would otherwise still cut the short stems the plain floor now
    /// admits.
    ///
    /// `OMR_VERTICAL_BEAMED_MIN_SP` overrides it for a sweep — see
    /// `sweepOverride` below.
    static let verticalBeamedMinLengthInSpaces =
        sweepOverride("OMR_VERTICAL_BEAMED_MIN_SP") ?? 2.0

    /// A threshold's sweep value, read once from the environment.
    ///
    /// Both floors above feed a length filter that runs inside the
    /// column walk, so sweeping them by editing the source costs a
    /// rebuild of `SheetMusicPDF` and everything downstream PER VALUE —
    /// on a loaded machine that dwarfs the ~2 min the measurement itself
    /// takes. Reading the value here instead lets ONE release build
    /// serve every point of a sweep.
    ///
    /// Unset (or unparseable) returns `nil` and the shipped constant
    /// stands, so the default path is byte-identical to a build without
    /// this hook. Same shape as the `PDF_NO_TUPLET` / `PDF_TUPLET_DEBUG`
    /// switches in the importer: a diagnostic that is inert unless a
    /// harness asks for it.
    ///
    /// Internal rather than private because the beam fitter reads it too
    /// (`beamTrimKeepFraction`) and pays the same rebuild-per-value cost.
    static func sweepOverride(_ key: String) -> Double? {
        guard let raw = ProcessInfo.processInfo.environment[key] else { return nil }
        return Double(raw)
    }

    // NO UPPER LENGTH LIMIT, and the reason is worth keeping.
    //
    // A profile of predicted verticals said heights of 12 staff spaces
    // and above were 17 genuine against 476 spurious, which looked like
    // an easy win. Capping at 11 sp cost pitch median 52 -> 23 and exact
    // measure counts 130 -> 76.
    //
    // The profile's labels were wrong, not the detector. The vector path
    // emits a barline as ONE SEGMENT PER STAFF — nine 4.0 sp segments
    // stacked at the same x — while the raster merges the whole column
    // into one tall run, so a genuine system-spanning barline matches no
    // single truth segment by centre distance and is counted spurious.
    // It is the same representation-granularity trap as the staff-line
    // fragments, in a third disguise: whenever truth splits something
    // the raster merges, a one-to-one metric scores a correct answer as
    // a false positive.

    /// Widest run still emitted as a `.vertical`, in staff spaces.
    ///
    /// Without this, BEAMS come out as verticals. A stack of three or
    /// four fused beams is 2.00 or 2.75 staff spaces thick — above
    /// `verticalMinLengthInSpaces` — and its columns all overlap in y, so
    /// the whole beam group would group into one blob and be emitted as a
    /// vertical the width of the beam. A real vertical is a stem
    /// (~0.15 sp wide) or a barline or bracket (up to ~0.6 sp); the
    /// narrowest beam measured on this dataset is 1.30 sp long, so 1.0 sp
    /// separates the two classes with margin on both sides.
    ///
    /// SWEPT, no headroom: 0.7 measures pitch p50 94 / dur p50 78 /
    /// dur mean 65.5 and 1.5 measures 94 / 78 / 65.4 — flat across more
    /// than a factor of two, which is what a threshold sitting in a real
    /// gap between two classes looks like.
    static let verticalMaxWidthInSpaces = 1.0

    /// Inked stretches of one column, top to bottom.
    static func columnRuns(_ mask: InkMask, x: Int) -> [(y0: Int, y1: Int)] {
        var out: [(y0: Int, y1: Int)] = []
        var start: Int?
        for y in 0 ..< mask.height {
            if mask[x, y] {
                if start == nil { start = y }
            } else if let from = start {
                out.append((from, y - 1))
                start = nil
            }
        }
        if let from = start { out.append((from, mask.height - 1)) }
        return out
    }

    /// A vertical run and the columns it spans.
    private struct VerticalBlob {
        var x0: Int
        var x1: Int
        var y0: Int
        var y1: Int
    }

    /// Column runs long enough to be a stem or a barline, grouped across
    /// adjacent columns by y-overlap into one segment each.
    ///
    /// Columns are walked left to right and runs top to bottom —
    /// raster-scan order — so the emitted order is a function of the mask
    /// alone.
    static func verticalSegments(
        _ mask: InkMask, spacingPx: Double, transform: PageTransform, pageIndex: Int,
        beams: [PathSegment] = [],
    ) -> [PathSegment] {
        let minLengthPx = Int((verticalBeamedMinLengthInSpaces * spacingPx).rounded())
        var open: [VerticalBlob] = []
        var closed: [VerticalBlob] = []
        for x in 0 ..< mask.width {
            let runs = columnRuns(mask, x: x).filter { $0.y1 - $0.y0 + 1 >= minLengthPx }
            var next: [VerticalBlob] = []
            var consumed = [Bool](repeating: false, count: runs.count)
            for var blob in open {
                var extended = false
                for (i, run) in runs.enumerated()
                    where !consumed[i] && run.y0 <= blob.y1 && run.y1 >= blob.y0
                {
                    blob.y0 = min(blob.y0, run.y0)
                    blob.y1 = max(blob.y1, run.y1)
                    blob.x1 = x
                    consumed[i] = true
                    extended = true
                }
                if extended { next.append(blob) } else { closed.append(blob) }
            }
            for (i, run) in runs.enumerated() where !consumed[i] {
                next.append(VerticalBlob(x0: x, x1: x, y0: run.y0, y1: run.y1))
            }
            open = next
        }
        closed.append(contentsOf: open)

        let maxWidthPx = max(1, Int((verticalMaxWidthInSpaces * spacingPx).rounded()))
        let freeLengthPx = Int((verticalMinLengthInSpaces * spacingPx).rounded())
        let spacingPt = spacingPx * 72.0 / transform.dpi
        // Length is judged in PIXELS, on the blob, and never by
        // converting a finished segment back: the round trip through
        // points reintroduces rounding right at the threshold, and a stem
        // exactly at the floor came back as 41.999… pixels and vanished.
        return closed
            .filter { $0.x1 - $0.x0 + 1 <= maxWidthPx }
            .sorted { ($0.x0, $0.y0) < ($1.x0, $1.y0) }
            .compactMap { blob -> PathSegment? in
                let seg = segment(from: blob, transform: transform, pageIndex: pageIndex)
                if blob.y1 - blob.y0 + 1 >= freeLengthPx { return seg }
                return touchesBeam(seg, beams: beams, spacingPt: spacingPt) ? seg : nil
            }
    }

    /// Whether a vertical's x sits within a beam's x-range and its y-span
    /// reaches that beam's edges there — i.e. it is a stem the beam
    /// arrives at, rather than a stroke that merely happens to be short.
    private static func touchesBeam(
        _ seg: PathSegment, beams: [PathSegment], spacingPt: Double,
    ) -> Bool {
        let x = seg.rect.midX
        let slack = CGFloat(0.5 * spacingPt)
        for beam in beams {
            guard let quad = beam.quad, quad.xRange.contains(x) else { continue }
            let top = quad.topY(at: x)
            let bottom = quad.botY(at: x)
            if seg.rect.maxY >= bottom - slack, seg.rect.minY <= top + slack {
                return true
            }
        }
        return false
    }

    private static func segment(
        from blob: VerticalBlob, transform: PageTransform, pageIndex: Int,
    ) -> PathSegment {
        let midX = Double(blob.x0 + blob.x1 + 1) / 2
        let top = transform.point(x: midX, y: Double(blob.y0))
        let bottom = transform.point(x: midX, y: Double(blob.y1 + 1))
        let widthPt = Double(blob.x1 - blob.x0 + 1) * (72.0 / transform.dpi)
        return PathSegment(
            kind: .vertical,
            rect: CGRect(
                x: top.x, y: bottom.y, width: 0, height: top.y - bottom.y,
            ),
            lineWidth: CGFloat(widthPt),
            pageIndex: pageIndex,
            quad: nil,
            detectedFromRaster: true,
        )
    }
}
