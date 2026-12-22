#if canImport(CoreGraphics)
    import CoreGraphics
#endif
import Foundation
import SheetMusicCore

// Stem attachment (notehead → stem): resolve which vertical a notehead
// belongs to, via a joint geometric cost (x-offset + y-distance + side +
// legality). Split out of PDFImporter+BeamGroups for file length; the
// beam-membership / grouping / level logic lives there.

extension PDFImporter {
    /// Penalty (pt) added when a notehead is on the wrong side of a stem.
    /// Sized to break a near-tie between an own-stem and a neighbour without
    /// overriding a clearly-closer stem.
    static let sideMismatchPenalty: CGFloat = 4.0

    /// Max distance (pt) a real attachment's stem may sit to the LEFT of the
    /// notehead's (left-edge) origin. A stem-down stem sits at the origin
    /// (delta ≈ 0), a stem-up stem ~4–8pt to its right (delta ≥ +4); measured
    /// across the 6-score corpus, no legit attachment (up or down, any font)
    /// falls below −0.5. A stem more than this far left of the origin is
    /// geometrically a NEIGHBOUR's stem that `stemAttachWindow` reached.
    static let stemLegalityLeftSlop: CGFloat = 1.5

    /// Large additive cost for a geometrically-illegal (too-far-left) stem
    /// candidate — deprioritizes it below ANY legal stem while (unlike a hard
    /// veto) still letting a note whose ONLY candidate is such a stem fall
    /// back to it. Far larger than any real in-cell geometric cost (x-offset
    /// ≤ `stemAttachWindow` + y-distance ≤ ~2 staff-heights).
    static let stemIllegalPenalty: CGFloat = 1000

    /// Farthest, in staff spaces, a notehead's origin may sit from a vertical's span for that vertical to count as
    /// within reach of it in `stemCost`. A note's own stem starts at its head — at the centre, or at a corner for an
    /// X head — so it is within reach; a tuplet bracket's hook over the head is not. See `stemOutOfReachPenalty`.
    static let stemHeadReachInSpaces: CGFloat = 1.0

    /// Additive cost for a candidate beyond `stemHeadReachInSpaces` of the notehead: every stem within reach wins
    /// over it, and it is still taken when nothing within reach is a candidate.
    ///
    /// On `Problem`'s drum staff the sloped bracket of a sixteenth triplet hangs its left hook right over the first
    /// member, a hi-hat whose stem goes down from its corner. That stem stands right of the head's origin, so it
    /// pays `sideMismatchPenalty`, and the hook, nearer in x and on the "correct" side for a stem-up reading, came out
    /// cheaper — 6.69 against 6.75, the hook 1.37 sp above the head and the stem 0.52 sp below it: the hi-hat lost its
    /// beams and read as a triplet quarter, pushing the rest of the measure back.
    ///
    /// A hard cutoff instead cost more than it fixed (both corpora, 2026-12-21): the fallback is load-bearing.
    /// A whole-note chord in `mimicopy_等身大ガール` holds together only through the one vertical in its window (the
    /// staff below's barline), its stemless heads each becoming a separate note without it; a pedal note in
    /// `呪いの鏡` whose own stem stands just past `stemAttachWindowInSpaces` reads its sixteenth from the neighbour
    /// stem it falls back to. Each is a reading that should be fixed in its own right, not by taking away the
    /// fallback.
    static let stemOutOfReachPenalty: CGFloat = 1000

    /// Half-width of the x-window in which a vertical may be a notehead's
    /// OWN stem, in STAFF SPACES.
    ///
    /// A stem abuts its notehead's right edge (stem-up) or left edge
    /// (stem-down), and that offset is a property of the music font — it
    /// scales with the staff, it is not a fixed number of points. Measured
    /// over the 135-score real corpus (293,418 notehead-to-nearest-vertical
    /// offsets), the legitimate offsets form two tight clusters:
    ///
    ///     0.0 – 0.1 sp   stem-down (stem on the notehead's left edge)
    ///     1.2 – 1.3 sp   stem-up   (stem on the notehead's right edge)
    ///
    /// with nothing legitimate past 1.5 sp. Over the same corpus the staff
    /// space itself spans 2.4pt … 6.0pt, so the fixed ±7pt window this
    /// replaces meant 2.9 sp on the smallest staves — wide enough to reach a
    /// NEIGHBOUR's stem — and 1.18 sp on the largest, too narrow to reach the
    /// note's own. 1.4 sp both clears the 1.3 cluster and reproduces the old
    /// constant exactly at 5.0pt, the corpus's most common staff space (and
    /// the size the 7pt was tuned at), so the common case is unchanged.
    static let stemAttachWindowInSpaces: CGFloat = 1.4

    /// The same window for a RASTER-detected vertical, in staff spaces.
    ///
    /// A half note's stem-up offset is 1.33 sp in the vector corpus (its head is wider than a black one), which
    /// leaves the 1.4 sp window 0.07 sp — a third of a pixel at the eval's 215 dpi. The raster front-end places a
    /// head's origin and a stem's x each to a few tenths of a point, and on `私らしく生きてみたい` the same half-note
    /// chords measure 1.39–1.44 sp: the lead falls outside the window, its stem is dropped, and the chord splits
    /// into one-note half notes in separate voices. 1.5 sp is the corpus's "nothing legitimate past" bound.
    static let rasterStemAttachWindowInSpaces: CGFloat = 1.5

    /// The x-window (pt) for attaching a notehead to `stem` at a given staff space, widened for a raster-detected
    /// one.
    static func stemAttachWindow(spatium: CGFloat, for stem: PathSegment) -> CGFloat {
        (stem.detectedFromRaster ? rasterStemAttachWindowInSpaces : stemAttachWindowInSpaces) * spatium
    }

    /// The stem abutting a notehead at (`x`, `noteY`), with its index in
    /// `stems`. Candidates are verticals within `stemAttachWindow` in x —
    /// under the ~2 sp note-to-note spacing, so a neighbour can't be grabbed.
    ///
    /// Among the x-candidates, pick the stem minimizing a COMBINED distance
    /// (`stemCost`): x-offset + the notehead's distance from the stem's
    /// vertical span + a wrong-side penalty. A note's own stem abuts its
    /// notehead — close in x AND starting at the notehead's y, on the
    /// correct side — so the joint cost robustly resolves the correct stem
    /// when two stems share (or nearly share) an x: a second voice / octave
    /// stem at the same x is far in y; a y-coincidental neighbour from
    /// another voice is farther in x (and on the wrong side). Using x alone
    /// mis-routed a note to a y-coincidental stem in the wrong beam group
    /// (interior eighth read as a quarter); using y alone re-routed a note
    /// off its own (x-abutting) stem onto a y-overlapping neighbour
    /// (trailing note over-read as a sixteenth).
    ///
    /// `beamedEnds` (from `beamTouchedEnds`, keyed by index in `stems`) marks the end a beam meets; a head sitting
    /// at that end pays `beamedEndPenaltyInSpaces`.
    static func nearestStem(
        toX x: CGFloat, noteY: CGFloat, stems: [PathSegment], spatium: CGFloat, beamedEnds: [Int: CGFloat] = [:],
        heads: [CGPoint] = [],
    ) -> (stem: PathSegment, index: Int)? {
        guard let found = cheapestStem(
            toX: x, noteY: noteY, stems: stems, spatium: spatium, beamedEnds: beamedEnds,
        ) else { return nil }
        return ownStemInsteadOfNeighbours(
            found, toX: x, noteY: noteY, stems: stems, spatium: spatium, heads: heads,
        ) ?? found
    }

    private static func cheapestStem(
        toX x: CGFloat, noteY: CGFloat, stems: [PathSegment], spatium: CGFloat, beamedEnds: [Int: CGFloat],
    ) -> (stem: PathSegment, index: Int)? {
        let candidates = stems.enumerated().filter {
            abs($0.element.rect.midX - x) <= stemAttachWindow(spatium: spatium, for: $0.element)
        }
        func cost(_ candidate: (offset: Int, element: PathSegment)) -> CGFloat {
            let atBeamedEnd = headSitsAtBeamedEnd(
                candidate.element, noteY: noteY, beamedEnd: beamedEnds[candidate.offset], spatium: spatium,
            )
            return stemCost(candidate.element, x: x, noteY: noteY, spatium: spatium)
                + (atBeamedEnd ? beamedEndPenaltyInSpaces * spatium : 0)
        }
        guard let best = candidates.min(by: { cost($0) < cost($1) }) else { return nil }
        let startingHere = candidates.filter { candidate in
            abs(candidate.element.rect.midX - best.element.rect.midX) <= sharedStemColumnInSpaces * spatium
                && startsAt(candidate.element, noteY: noteY, beamedEnd: beamedEnds[candidate.offset], spatium: spatium)
        }
        let chosen = startingHere.min(by: { cost($0) < cost($1) }) ?? best
        return (chosen.element, chosen.offset)
    }

    /// For a head whose cheapest stem is a RASTER stem on the wrong side of it, the stem on its correct side, when
    /// another head stands on the wrong-side stem's correct side and no other head stands on this one's; nil
    /// otherwise.
    ///
    /// In a dense beamed run a stem-up note's stem ends right by the next note's head. On `私らしく生きてみたい`'s
    /// drum staff (staff space 5pt, notes 8pt apart) the raster front-end places that head 0.4pt further left than
    /// the vector reading does, which brings the previous note's stem inside `stemLegalityLeftSlop`: 0.6pt away and
    /// wrong-side it cost 4.6 against its own stem's 7.2, and the note took the previous note's second beam — a
    /// 16–16–8 read as 8–16–16. A mirrored chord second sits just as close to its lead's stem on the wrong side,
    /// but the stem on its correct side, if any, is the next note's, which that note stands on; a stem that only
    /// this head can stand on is its own.
    static func ownStemInsteadOfNeighbours(
        _ found: (stem: PathSegment, index: Int), toX x: CGFloat, noteY: CGFloat, stems: [PathSegment],
        spatium: CGFloat, heads: [CGPoint],
    ) -> (stem: PathSegment, index: Int)? {
        guard found.stem.detectedFromRaster, !heads.isEmpty,
              !standsOnCorrectSide(x: x, noteY: noteY, of: found.stem, spatium: spatium)
        else { return nil }
        // Heads of this head's own column share its stem, whichever it is: only another column's head claims one.
        let others = heads.filter { abs($0.x - x) > sharedStemColumnInSpaces * spatium }
        func claimed(_ stem: PathSegment) -> Bool {
            others.contains { standsOnCorrectSide(x: $0.x, noteY: $0.y, of: stem, spatium: spatium) }
        }
        guard claimed(found.stem) else { return nil }
        let own = stems.enumerated().filter { candidate in
            candidate.offset != found.index
                && standsOnCorrectSide(x: x, noteY: noteY, of: candidate.element, spatium: spatium)
                && !claimed(candidate.element)
        }
        guard let best = own.min(by: {
            stemCost($0.element, x: x, noteY: noteY, spatium: spatium)
                < stemCost($1.element, x: x, noteY: noteY, spatium: spatium)
        }) else { return nil }
        return (best.element, best.offset)
    }

    /// Whether a head at (`x`, `noteY`) could be `stem`'s own: within the stem window, legal, within reach in y, and
    /// on the stem's correct side (`stemCost`).
    static func standsOnCorrectSide(x: CGFloat, noteY: CGFloat, of stem: PathSegment, spatium: CGFloat) -> Bool {
        guard abs(stem.rect.midX - x) <= stemAttachWindow(spatium: spatium, for: stem),
              stem.rect.midX >= x - stemLegalityLeftSlop,
              stemYDistance(stem, noteY: noteY) <= stemHeadReachInSpaces * spatium
        else { return false }
        let stemUp = stem.rect.midY > noteY
        return stemUp ? x <= stem.rect.midX : x >= stem.rect.midX
    }

    /// How far apart in x, in staff spaces, two stems may stand and still share a column (`nearestStem`).
    ///
    /// Two voices can stand their stems in one column. On `Love Again`'s drum staff a cross stick's short up-stem
    /// (from its head to its own beam) and a quarter chord's long up-stem stand 0.1pt apart; the cross stick's head,
    /// inside the long stem's span, cost nothing in y there and joined the chord, taking its rhythm out of its voice.
    /// So among the stems in the cheapest stem's column, one that starts at the head (`startsAt`) is the head's.
    static let sharedStemColumnInSpaces: CGFloat = 0.3

    /// Whether `stem` has an end within `stemHeadReachInSpaces` of a head at `noteY` that is not the end its beam
    /// meets — the head's own end.
    static func startsAt(_ stem: PathSegment, noteY: CGFloat, beamedEnd: CGFloat?, spatium: CGFloat) -> Bool {
        let reach = stemHeadReachInSpaces * spatium
        return [stem.rect.minY, stem.rect.maxY].contains { end in
            end != beamedEnd && abs(noteY - end) <= reach
        }
    }

    /// How close, in staff spaces, a beam's band may come to a stem's end for the beam to meet the stem there
    /// (`beamTouchedEnds`).
    static let beamTouchInSpaces: CGFloat = 0.5

    /// Additive cost, in staff spaces, for a stem whose end at the notehead is the one a beam meets: a beam meets a
    /// stem at its bare end, away from the head, so a head there is another note's.
    ///
    /// On a small staff a stem-up note's stem can end right by the next note's head. On `余白計画ジングル2`'s drum
    /// staff (staff space 2.8pt) the last sixteenth of a beamed group has its stem 0.6pt left of the next note's
    /// origin, its top end 0.7pt from that head: read as the next note's down-stem it was nearer than the next note's
    /// own up-stem, 3.8pt right, and both notes lost their beams. 2 sp clears that 3pt gap at that size and stays
    /// under the out-of-reach rank.
    static let beamedEndPenaltyInSpaces: CGFloat = 2

    /// Whether a head at `noteY` sits at `stem`'s `beamedEnd`: within `stemHeadReachInSpaces` of it, and nearer it
    /// than the stem's other end. A chord's head along the stem is not at the end.
    static func headSitsAtBeamedEnd(
        _ stem: PathSegment, noteY: CGFloat, beamedEnd: CGFloat?, spatium: CGFloat,
    ) -> Bool {
        guard let beamedEnd else { return false }
        let other = beamedEnd == stem.rect.maxY ? stem.rect.minY : stem.rect.maxY
        return abs(noteY - beamedEnd) <= stemHeadReachInSpaces * spatium
            && abs(noteY - beamedEnd) < abs(noteY - other)
    }

    /// The end (its y) of each stem that a beam meets, for a stem a beam meets at exactly one end: the beam spans the
    /// stem's x (within `beamEndpointPad`) and its band there comes within `beamTouchInSpaces` of that end. Keyed
    /// by the stem's index in `stems`. A stem with a beam at both ends, or at neither, has no entry.
    static func beamTouchedEnds(stems: [PathSegment], beams: [PathSegment], spatium: CGFloat) -> [Int: CGFloat] {
        let reach = beamTouchInSpaces * spatium
        var ends: [Int: CGFloat] = [:]
        for (index, stem) in stems.enumerated() {
            let x = stem.rect.midX
            let bands = beams.compactMap { beam -> ClosedRange<CGFloat>? in
                let span = beam.quad?.xRange ?? (beam.rect.minX ... beam.rect.maxX)
                guard x >= span.lowerBound - beamEndpointPad, x <= span.upperBound + beamEndpointPad else { return nil }
                guard let quad = beam.quad else { return beam.rect.minY ... beam.rect.maxY }
                let edges = [quad.topY(at: x), quad.botY(at: x)]
                return (edges.min() ?? 0) ... (edges.max() ?? 0)
            }
            let touched = { (y: CGFloat) in
                bands.contains { $0.lowerBound - reach <= y && y <= $0.upperBound + reach }
            }
            let low = touched(stem.rect.minY)
            let high = touched(stem.rect.maxY)
            if low != high { ends[index] = high ? stem.rect.maxY : stem.rect.minY }
        }
        return ends
    }

    /// Joint stem-attachment cost: x-offset from the notehead, the
    /// notehead's y-distance from the stem's vertical span, plus a SIDE
    /// penalty when the notehead sits on the geometrically wrong side of the
    /// stem. A stem extends AWAY from its notehead: a stem-up stem (span
    /// above the notehead) attaches at the notehead's RIGHT (so the notehead
    /// is to the stem's left, `x < stemX`); a stem-down stem attaches at the
    /// left. In a dense run, a note's own (correct-side) stem and a
    /// neighbour's (wrong-side) stem can be near-equal in raw x-distance; the
    /// side penalty tips the choice to the correct-side stem so a note isn't
    /// routed onto a neighbour's higher beam level (8 over-read as 16).
    /// Two large penalties then rank whole classes of candidate below the
    /// rest: one too far left of the head (`stemIllegalPenalty`) and one out
    /// of the head's reach in y (`stemOutOfReachPenalty`).
    static func stemCost(
        _ stem: PathSegment, x: CGFloat, noteY: CGFloat, spatium: CGFloat,
    ) -> CGFloat {
        let base = abs(stem.rect.midX - x) + stemYDistance(stem, noteY: noteY)
        let stemUp = stem.rect.midY > noteY
        // Correct side: stem-up ⇒ notehead left of stem (x < stemX);
        // stem-down ⇒ notehead right of stem (x > stemX).
        let onWrongSide = stemUp ? (x > stem.rect.midX) : (x < stem.rect.midX)
        // Geometric legality (Fix D): the weak midY-based side tip above
        // MISCLASSIFIES when a notehead's y sits near a NEIGHBOUR stem's
        // midpoint, letting a hi-hat / note attach to that neighbour's stem
        // (wrong voice + wrong beam level → drum voice-order + 8→q errors). A
        // real attachment never has its stem more than `stemLegalityLeftSlop`
        // left of the notehead's origin; a candidate that does is a neighbour's
        // stem, penalized decisively so any legal stem wins.
        let illegalLeft = stem.rect.midX < x - stemLegalityLeftSlop
        let outOfReach = stemYDistance(stem, noteY: noteY) > stemHeadReachInSpaces * spatium
        return base
            + (onWrongSide ? sideMismatchPenalty : 0)
            + (illegalLeft ? stemIllegalPenalty : 0)
            + (outOfReach ? stemOutOfReachPenalty : 0)
    }

    /// Distance from `noteY` to a stem's vertical span (0 when inside).
    static func stemYDistance(
        _ stem: PathSegment, noteY: CGFloat,
    ) -> CGFloat {
        if noteY < stem.rect.minY { return stem.rect.minY - noteY }
        if noteY > stem.rect.maxY { return noteY - stem.rect.maxY }
        return 0
    }
}
