#if canImport(CoreGraphics)
    import CoreGraphics
#endif
import Foundation
import SheetMusicCore

// TUPLET APPLICATION. Given the marks `detectTupletMarks` found, scale the
// members inside each mark's span by `normal/actual`.
//
// This runs BEFORE `reconcileMeasureDurations` on purpose. Scaling a
// tuplet leaves the voice short or long by exactly the collateral error a
// neighbouring note carries (a tuplet read straight is routinely
// compensated by an adjacent note read one value off), and the existing
// single-note metric repair is already good at closing that. Detection
// first, arithmetic second.

extension PDFImporter {
    /// How far (in spatia) a candidate run's x-midpoint may sit from the
    /// digit's centre. Generous because MuseScore centres the number over
    /// the STEMS while `RhythmElement.x` is the notehead's origin, a
    /// constant offset of roughly one notehead width. Used ONLY for the
    /// `.beam` distance tie-break — see `tupletWindowSlackSpatia` for the
    /// (separate) window-membership tolerance.
    static let tupletRunCentreTolSpatia: CGFloat = 2

    /// How far (in spatia) right of the midpoint of a run's notehead origins MuseScore centres its number: half a
    /// black notehead (1.18 sp wide). A bracket runs from the first head's left edge to the last stem or head's
    /// right edge, a beam from the first stem to the last — over stems up a whole head right, over stems down
    /// none — so half a head is the bracket's offset and within half a head of a beam's.
    ///
    /// It decides only between runs whose unshifted distances tie (`tupletRunCentreTieSpatia`): a raster triplet of
    /// sixteenths before a quarter (`koisuruotome`'s drum staff) tied within 0.1pt with the run one note right, and
    /// that run took the number. Ranking every run by it instead let a whole bar of five notes (`Memory_0914`'s
    /// second staff), as centred under the number once shifted, outrank the triplet 1.9pt (0.48 sp) nearer
    /// unshifted.
    static let tupletRunCentreOffsetSpatia: CGFloat = 0.59

    /// How near (in spatia) two runs' unshifted distances from the number must be for
    /// `tupletRunCentreOffsetSpatia` to choose between them: under the 0.48 sp `Memory_0914` kept apart.
    static let tupletRunCentreTieSpatia: CGFloat = 0.25

    /// How far (in spatia) a member's notehead origin may sit outside a
    /// mark's span and still count as inside it. A bracket arm or beam
    /// quad is anchored to the STEM, but `RhythmElement.x` is the
    /// notehead ORIGIN — SMuFL `noteheadBlack` is ~1.18 sp wide, so for
    /// the common stem-up case (stem to the notehead's right) the origin
    /// sits roughly one notehead width left of its own stem. Applied
    /// direction-aware per element in `windowIndices`, never uniformly:
    /// too generous a reach here can swallow a whole unrelated neighbour
    /// (MuseScore's tightest successive-notehead distance is ~1.43 sp).
    ///
    /// `1.25` vs. the 1.18sp notehead width above: the extra 0.07sp is
    /// headroom, not a separate measurement — chosen as a loose bound
    /// rounded up from the notehead figure, not derived from a corpus fit.
    /// `distractorJustOutsideSlackStaysUnscaled` /
    /// `bracketRetriesWithTheStrictWindowWhenSlackOverreaches` in
    /// `PDFImporterTupletApplyTests.swift` pin this exact value as
    /// load-bearing (proven by deliberately mutating it to 2 and back).
    static let tupletWindowSlackSpatia: CGFloat = 1.25

    /// `tupletWindowSlackSpatia` for a bracket read off raster ink (`RasterTupletBrackets`). Over stems up the bracket
    /// starts at the first stem, a head and a stem's width right of the head's origin: on `公私混同`'s first staff (m56)
    /// that was 6.2 pt, 1.31 of the staff space the raster page measured (4.75 against the vector's 5.0), so the first
    /// note fell outside its triplet and the other two read straight. The next element stands about two spaces away.
    static let tupletRasterBracketSlackSpatia: CGFloat = 1.4

    /// How far (in spatia) a bracket's right end is pulled in for a stem-up note. A stem-up member's origin stands
    /// well left of that end: the bracket ends at the last stem, or under the heads past the last head. The next
    /// note's origin can stand at the end itself. On `愛をこめて花束を`'s top staff (m61, sp 3.5) triplets of an eighth
    /// and a sixteenth had brackets under the heads; each one's last member stood 1.66 sp in from the end and the
    /// next triplet's first note 0.1 sp, so every window took that note too, and its last two scaled cleanly — on the
    /// raster page and the vector page alike.
    static let tupletBracketRightTrimSpatia: CGFloat = 0.5

    /// The widened window's slack below a STEM-DOWN note's origin, in spatia.
    ///
    /// A stem-down note's stem sits at its origin only for a round head. An X head's stem meets it at a corner,
    /// inside the glyph: on `Problem`'s drum staff a hi-hat's origin stood at 127.71 and its stem at 128.0, and the
    /// sloped bracket's left hook, drawn at the stem, put the span's lower bound at 127.95. The hi-hat fell outside its
    /// own triplet, the other two members failed the clean-sum gate on their own, and the triplet read straight,
    /// pushing the rest of the measure back. That miss was 0.24 pt, 0.05 sp; `0.1` covers it twice over and still
    /// keeps out a stem-down note a quarter space left of the span (`stemDownDistractorJustOutsideTheSpanGetsNoSlack`).
    static let tupletStemDownSlackSpatia: CGFloat = 0.1

    /// How far (in spatia) past the middle line, on the side away from a bracket's number, a rest stands that is the
    /// other voice's.
    ///
    /// MuseScore moves each voice's rests toward its own stems: on `My_Best_Friend`'s drum staff the upper voice's
    /// rests stand 1.0 and 2.0 sp over the middle line and the lower voice's 0.85 and 2.0 sp under it, while a single
    /// voice's rests (`公私混同`'s eighth rests in its triplets) stand on it. `0.5` splits them.
    static let tupletOtherVoiceRestSpatia: CGFloat = 0.5

    /// Apply every mark, scaling its members' durations and flagging them
    /// `inTuplet`. Marks whose member run fails the clean-sum gate are
    /// dropped and their notes left at their straight values. `staffMidY`, the middle line, tells a bracket's own
    /// rests from the other voice's (`ownRests`).
    static func applyTupletMarks(
        elements: [RhythmElement],
        marks: [TupletMark],
        spatium: CGFloat,
        staffMidY: CGFloat? = nil,
    ) -> [RhythmElement] {
        guard !marks.isEmpty, !elements.isEmpty else { return elements }
        var out = elements
        var claimed = Set<Int>()
        // A bracket or beam proves which notes its number labels; a raster number's own window only guesses. Left
        // in x order, the guess on `ファタール`'s second staff (m19), reaching left over the first triplet, took its
        // last eighth before the beam's number could.
        // A bracket or beam that does not scale falls back to its number's window only after every other bracket and
        // beam has taken its notes: on `ラストソング`'s drum staff (m83) a bracket that held two of its three notes
        // fell back at once, and its window took the next triplet's first note before that triplet's beam could.
        var guesses: [TupletMark] = []
        for mark in marks where mark.anchor != .window {
            let before = claimed.count
            applyMark(mark, elements: &out, claimed: &claimed, spatium: spatium, staffMidY: staffMidY)
            if claimed.count == before, let window = mark.fallbackWindow {
                var wide = mark
                (wide.xRange, wide.anchor, wide.fallbackWindow) = (window, .window, nil)
                guesses.append(wide)
            }
        }
        for mark in guesses + marks.filter({ $0.anchor == .window }) {
            applyMark(mark, elements: &out, claimed: &claimed, spatium: spatium, staffMidY: staffMidY)
        }
        return out
    }

    /// `applyTupletMarks`, keeping what a raster number read through its own window (`rasterDigitWindow`) only in a
    /// voice that it brings nearer the bar length.
    ///
    /// The window is no proof the number is this staff's. A triplet read straight leaves its voice a third of the
    /// run too long, so re-timing a run that was a triplet brings the voice nearer the bar, and re-timing one that
    /// was not takes a correct voice away from it. On `丸の内サディスティック191229` the bottom staff's numbers, 2.6–3.3 sp
    /// above it and 3.2–3.9 sp under the staff above, re-timed that upper staff's whole bars in six places; on
    /// `Memory_0914` numbers at the same distance under their own staff were its triplets. The bar tells them apart
    /// where the distance cannot.
    static func applyTupletMarksCheckingBar(
        elements: [RhythmElement], marks: [TupletMark], spatium: CGFloat,
        timeSignature: TimeSignature, staffMidY: CGFloat,
    ) -> [RhythmElement] {
        let read = applyTupletMarks(elements: elements, marks: marks, spatium: spatium, staffMidY: staffMidY)
        let anchored = marks.filter { $0.anchor != .window }.map { mark in
            var anchored = mark
            anchored.fallbackWindow = nil
            return anchored
        }
        guard anchored != marks, timeSignature.numerator > 0, timeSignature.denominator > 0 else { return read }
        let strict = applyTupletMarks(elements: elements, marks: anchored, spatium: spatium, staffMidY: staffMidY)
        let bar = Fraction(numerator: timeSignature.numerator, denominator: timeSignature.denominator)
        var voices: [Int: [Int]] = [:]
        for (index, placement) in voiceAssignment(elements: elements, staffMidY: staffMidY, barLength: bar)
            .enumerated()
        {
            voices[placement.voice, default: []].append(index)
        }
        var out = strict
        for indices in voices.values where barMiss(indices, read, bar) < barMiss(indices, strict, bar) {
            for index in indices {
                out[index] = read[index]
            }
        }
        return out
    }

    /// How far the voice at `indices` is from `bar`, in whole notes.
    private static func barMiss(_ indices: [Int], _ elements: [RhythmElement], _ bar: Fraction) -> Double {
        let sum = indices.reduce(Fraction(numerator: 0, denominator: 1)) { total, index in
            total + elements[index].chord.duration.asFraction
        }
        let miss = sum - bar
        return abs(Double(miss.numerator) / Double(miss.denominator))
    }

    private static func applyMark(
        _ mark: TupletMark, elements: inout [RhythmElement], claimed: inout Set<Int>, spatium: CGFloat,
        staffMidY: CGFloat?,
    ) {
        let widened = windowIndices(mark: mark, in: elements, claimed: claimed, widen: true, spatium: spatium)
        if mark.anchor == .bracket {
            guard widened.count >= 2 else { return }
            let sided = staffMidY.map { ownRests(widened, of: mark, in: elements, staffMidY: $0, spatium: spatium) }
            let strict = windowIndices(mark: mark, in: elements, claimed: claimed, widen: false, spatium: spatium)
            for window in [widened, strict, sided ?? []] where window.count >= 2 {
                guard let scale = cleanScale(window, in: elements, mark: mark) else { continue }
                apply(window, scale: scale, to: &elements, claimed: &claimed)
                return
            }
        } else {
            // A raster beam's window is tried with its pad trimmed first (`windowIndices`), then whole: its `.beam`
            // anchor may stand for a bracket whose last member stands past the beam. On `unlasting`'s top staff a
            // triplet of two beamed sixteenths and a quarter had the quarter's head 1.1pt past the beam's end.
            let rasterBeam = mark.anchor == .beam && mark.fromRaster
            let padded = rasterBeam
                ? windowIndices(
                    mark: mark, in: elements, claimed: claimed, widen: true, trimRasterPad: false, spatium: spatium,
                )
                : []
            for window in [widened, padded] where window.count >= 2 {
                // The window, slack and pad together, reaches past the beam's ends; the other voice's rest there
                // (`Groovynight`'s drum staff: a quarter rest 1.2pt past a sixteenth triplet's last stem, 2.6 sp
                // under the middle line with the number above) made a run nearer the number than the triplet's own.
                let own = rasterBeam
                    ? staffMidY.map { ownRests(window, of: mark, in: elements, staffMidY: $0, spatium: spatium) }
                    ?? window
                    : window
                guard let run = bestRun(own, in: elements, mark: mark, spatium: spatium),
                      let scale = cleanScale(run, in: elements, mark: mark) else { continue }
                apply(run, scale: scale, to: &elements, claimed: &claimed)
                return
            }
        }
    }

    /// The widened window of a `.bracket` mark without the rests that stand on the far side of the middle line from
    /// its number (`tupletOtherVoiceRestSpatia`).
    ///
    /// A `.bracket` mark's span is authoritative, so `applyMark` tries the widened window first; if slack swept in a
    /// neighbour that breaks the clean-sum gate, it retries with the STRICT (unwidened) window, and then with this one,
    /// before giving up on the whole mark. Losing an authoritative bracket entirely to a slack heuristic is worse than
    /// falling back to exact containment. This last window is for the other voice's rest under the bracket: on
    /// `My_Best_Friend`'s drum staff the lower voice's eighth rest stood under a sextuplet (a rest and five toms), and
    /// with it the run did not scale cleanly.
    private static func ownRests(
        _ widened: [Int], of mark: TupletMark, in elements: [RhythmElement], staffMidY: CGFloat, spatium: CGFloat,
    ) -> [Int] {
        let above = mark.digitOrigin.y > staffMidY
        return widened.filter { idx in
            guard elements[idx].isRest else { return true }
            let past = above ? staffMidY - elements[idx].y : elements[idx].y - staffMidY
            return past < tupletOtherVoiceRestSpatia * spatium
        }
    }

    /// Indices of unclaimed elements inside `mark`'s span, in x-order.
    /// `widen` toggles the notehead-origin-vs-stem slack
    /// (`tupletWindowSlackSpatia`), applied per element and direction-
    /// aware rather than uniformly:
    ///   * A REST has no stem to anchor to, so it gets the slack on BOTH
    ///     sides — except under a vector `.beam` mark, which gets none: MuseScore leaves a tuplet's bracket off only
    ///     when its first and last members are notes on one beam, so a rest in a beam-anchored tuplet stands between
    ///     the beam's stems. On `Groovynight`'s drum staff the other voice's rests just past a sixteenth triplet's
    ///     beam (a sixteenth rest 1.8pt, a quarter rest 2.3pt past its last stem) made a run nearer the digit than
    ///     the triplet's own first note did, and took its place. A raster mark keeps the slack (`fromRaster`): its
    ///     `.beam` anchor may stand for a bracket whose edge member is a rest, and `applyMark` drops the other
    ///     voice's rests from its window by height instead (`ownRests`).
    ///   * A stem-UP (or direction-unknown) note's origin sits left of its
    ///     own stem, so it gets the slack on the LOWER bound only.
    ///   * A stem-DOWN note's origin sits at or just left of its own stem
    ///     (a round head's stem at its edge, an X head's at its corner), so
    ///     it gets only `tupletStemDownSlackSpatia` below the lower bound.
    /// The upper bound is never widened for a note: the rightmost true
    /// member's stem sits at or inside the mark's right edge already, so
    /// widening there only risks admitting the NEXT (non-member) note.
    ///
    /// For a stem-up note it is narrowed back under a raster beam: `beamMemberSpan` pads a raster beam's range by
    /// `beamEndpointPad` so its outermost STEMS fall inside, but a stem-up note's origin stands a notehead left of its
    /// stem, so the pad at the right only reached the next note's origin. On `Groovynight`'s drum staff (sp 3.3)
    /// sixteenth triplets 6.8pt apart took the next triplet's first note and dropped their own first. `applyMark`
    /// retries with the pad kept (`trimRasterPad: false`) when the trimmed window does not scale.
    private static func windowIndices(
        mark: TupletMark, in elements: [RhythmElement], claimed: Set<Int>,
        widen: Bool, trimRasterPad: Bool = true, spatium: CGFloat,
    ) -> [Int] {
        let rasterBracket = mark.anchor == .bracket && mark.fromRaster
        let slack = widen ? (rasterBracket ? tupletRasterBracketSlackSpatia : tupletWindowSlackSpatia) * spatium : 0
        let stemDownSlack = widen ? tupletStemDownSlackSpatia * spatium : 0
        // A raster beam's range comes padded by `beamMemberSpan`; this takes the pad back off where it overreaches.
        let rasterBeamPad = trimRasterPad && mark.anchor == .beam && mark.fromRaster ? beamEndpointPad : 0
        let stemUpTrim = rasterBeamPad + (mark.anchor == .bracket ? tupletBracketRightTrimSpatia * spatium : 0)
        return elements.indices
            .filter { idx in
                guard !claimed.contains(idx) else { return false }
                let element = elements[idx]
                let lower: CGFloat
                let upper: CGFloat
                if element.isRest {
                    let restSlack = mark.anchor == .beam && !mark.fromRaster ? 0 : slack
                    lower = mark.xRange.lowerBound - restSlack
                    upper = mark.xRange.upperBound + restSlack
                } else if element.stemDirection == .down {
                    lower = mark.xRange.lowerBound - stemDownSlack
                    upper = mark.xRange.upperBound
                } else {
                    lower = mark.xRange.lowerBound - slack
                    upper = mark.xRange.upperBound - stemUpTrim
                }
                return element.x >= lower && element.x <= upper
            }
            .sorted { elements[$0].x < elements[$1].x }
    }

    /// Scale every element in `run` by `scale` and flag it `inTuplet`.
    private static func apply(
        _ run: [Int], scale: (normal: Int, actual: Int),
        to elements: inout [RhythmElement], claimed: inout Set<Int>,
    ) {
        for idx in run {
            let f = elements[idx].chord.duration.asFraction
            elements[idx].chord.duration = .fraction(Fraction(
                numerator: f.numerator * scale.normal,
                denominator: f.denominator * scale.actual,
            ))
            elements[idx].tupletRatio = scale
            elements[idx].lowConfidenceDuration = false
            claimed.insert(idx)
        }
    }

    /// The mark's ratio, if scaling `run` by it lands on a clean written
    /// value; nil otherwise. A real tuplet always fills a plain (possibly
    /// dotted) note value: three sixteenths ⇒ 3/16 × 2/3 = 1/8, a triplet
    /// quarter + eighth ⇒ 3/8 × 2/3 = 1/4. Two straight eighths ⇒ 1/4 × 2/3
    /// = 1/6, which nothing spells, so the run is not a tuplet.
    private static func cleanScale(
        _ run: [Int], in elements: [RhythmElement], mark: TupletMark,
    ) -> (normal: Int, actual: Int)? {
        var sum = Fraction(numerator: 0, denominator: 1)
        for idx in run {
            // Already scaled by an earlier mark in this same pass (or by
            // an upstream stage): never double-scale. This is the exact
            // signal — unlike a denominator%3 check, it still catches a
            // DOTTED member whose scaled result degenerates to a
            // power-of-two-looking `.fraction` (e.g. a dotted quarter's
            // 3/8 scales to 1/4, whose denominator no longer betrays that
            // it was already scaled).
            guard !elements[idx].inTuplet else { return nil }
            switch elements[idx].chord.duration {
            case .measure: return nil
            case let .fraction(f):
                // An existing raw tuplet-shaped fraction not caught by the
                // `inTuplet` flag above (e.g. produced by some other
                // decode path): refuse rather than scale twice. Dotted
                // members are otherwise legal and fall through to `sum +=`.
                guard f.denominator % 3 != 0 else { return nil }
                sum += f
            default:
                sum += elements[idx].chord.duration.asFraction
            }
        }
        let scaled = Fraction(
            numerator: sum.numerator * mark.normal,
            denominator: sum.denominator * mark.actual,
        )
        guard candidateDuration(matching: scaled) != nil else { return nil }
        return (mark.normal, mark.actual)
    }

    /// The contiguous sub-run of `window` that scales cleanly and whose x-midpoint sits nearest the digit's centre,
    /// preferring a run of exactly `mark.actual` members over any other.
    ///
    /// A sextuplet of sixteenths holds clean sub-runs: any three of its members scale to an eighth. Nearest-centre
    /// alone then picks the middle three, because a stem-up note's origin sits a notehead left of its stem, which puts
    /// the whole run's midpoint left of the digit — and the bar comes out a sixteenth long, for the reconciler to cut
    /// from some other note. When the members are equal, the run as long as the printed number is the tuplet itself.
    /// A run of that length that does not scale cleanly is never taken, and a tuplet of unequal members (an eighth
    /// and two sixteenths under a "3") still falls back to nearest-centre.
    private static func bestRun(
        _ window: [Int], in elements: [RhythmElement],
        mark: TupletMark, spatium: CGFloat,
    ) -> [Int]? {
        var best: (run: [Int], exact: Bool, distance: CGFloat, shifted: CGFloat)?
        for start in window.indices {
            for end in (start + 1) ..< window.count {
                let run = Array(window[start ... end])
                guard cleanScale(run, in: elements, mark: mark) != nil
                else { continue }
                let lo = elements[run[0]].x
                let hi = elements[run[run.count - 1]].x
                let distance = abs((lo + hi) / 2 - mark.digitCenterX)
                guard distance <= tupletRunCentreTolSpatia * spatium
                else { continue }
                let shifted = abs((lo + hi) / 2 + tupletRunCentreOffsetSpatia * spatium - mark.digitCenterX)
                let candidate = (run: run, exact: run.count == mark.actual, distance: distance, shifted: shifted)
                guard let current = best else {
                    best = candidate
                    continue
                }
                if candidate.exact != current.exact {
                    if candidate.exact { best = candidate }
                } else if abs(distance - current.distance) <= tupletRunCentreTieSpatia * spatium {
                    if shifted < current.shifted { best = candidate }
                } else if distance < current.distance {
                    best = candidate
                }
            }
        }
        return best?.run
    }
}
