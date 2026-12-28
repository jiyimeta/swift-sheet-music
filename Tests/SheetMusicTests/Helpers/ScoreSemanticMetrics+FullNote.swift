import Foundation
import SheetMusicCore

/// Full-note agreement: every note of every chord, in every voice, staff and part, counted once.
///
/// The legacy pitch and duration percentages compare the FIRST note of each chord on the FIRST staff of each part,
/// position by position, over the measures both sides have. A dropped chord member, a missing second staff, an
/// extra voice or a run of measures one side lacks never reaches their denominator, and a file that throws or reads
/// nothing has no percentage at all. This family counts all of them:
///
/// - `truth` / `read`: every note on each side. Grace notes are left out: they sit off the beat grid, and neither
///   front-end reads them as a voice's members.
/// - `strict`: notes that agree on (staff, measure, onset in the measure, MIDI pitch, written duration), as a
///   multiset intersection per measure. Recall is `strict / truth`, precision `strict / read`.
/// - `onset`: the same key without the duration — the notehead is at the right time and pitch, its value is wrong.
/// - `bag`: (staff, pitch) over the whole staff, with no measure or time — the notehead was read at all.
///
/// Staves pair by `staffPairing`: every staff of every part in score order on each side, matched in order by what
/// they hold, so how the reading GROUPED staves into parts costs nothing here (the summary row's part counts show
/// it), while a staff only one side has, and a note in a measure only one side has, stays unmatched on that side.
/// Measures pair by index. The sweep counts a file that throws as `truth` notes and nothing read, so a failure lowers
/// recall instead of leaving the population.
///
/// Pairing parts instead (`alignNotefulParts`, kept as `partPaired` for comparison) moved two songs by 20 and 59
/// points on one model's reading errors that the other model did not happen to make: a braced pair of choir parts
/// read as one part, plus a shifted system, set every later part against its neighbor; two stray notes in an
/// all-rest piano set the piano against the truth's drum kit.
extension ScoreSemanticMetrics {
    struct FullNoteCounts: Equatable {
        var truth = 0
        var read = 0
        var strict = 0
        var onset = 0
        var bag = 0

        static func += (lhs: inout Self, rhs: Self) {
            lhs.truth += rhs.truth
            lhs.read += rhs.read
            lhs.strict += rhs.strict
            lhs.onset += rhs.onset
            lhs.bag += rhs.bag
        }

        /// `2·strict / (truth + read)`, the harmonic mean of strict recall and precision. nil when neither side
        /// has a note, so an empty pair is left out of a mean rather than counted as perfect or as zero.
        var strictF1: Double? {
            truth + read > 0 ? 2 * Double(strict) / Double(truth + read) : nil
        }
    }

    struct FullNote: Hashable {
        var onset: Fraction
        var pitch: Int
        var duration: Fraction
    }

    struct OnsetPitch: Hashable {
        var onset: Fraction
        var pitch: Int
    }

    /// Every chord member of every voice in `measure`, with its onset from the measure's start.
    ///
    /// A voice's cursor advances by each chord's or rest's written duration — tuplet scaling is already in a
    /// member's `NoteDuration` — and by every `.locationShift`. A measure rest fills its bar and carries no note,
    /// so it ends the walk of its voice.
    static func fullNotes(_ measure: Measure) -> [FullNote] {
        var out: [FullNote] = []
        for voice in measure.voices {
            var cursor = Fraction(numerator: 0, denominator: 1)
            walk: for element in voice.elements {
                switch element {
                case let .chord(chord):
                    if chord.duration == .measure { break walk }
                    let length = chord.duration.asFraction
                    for note in chord.notes {
                        out.append(FullNote(onset: cursor, pitch: note.pitch, duration: length))
                    }
                    cursor += length
                case let .locationShift(delta):
                    cursor += delta
                default:
                    continue
                }
            }
        }
        return out
    }

    static func fullNoteTotal(_ score: Score) -> Int {
        var total = 0
        for part in score.parts {
            for staff in part.staves {
                for measure in staff.measures {
                    total += fullNotes(measure).count
                }
            }
        }
        return total
    }

    static func multisetIntersection<T: Hashable>(_ a: [T], _ b: [T]) -> Int {
        var remaining: [T: Int] = [:]
        for item in a {
            remaining[item, default: 0] += 1
        }
        var matched = 0
        for item in b {
            if let left = remaining[item], left > 0 {
                remaining[item] = left - 1
                matched += 1
            }
        }
        return matched
    }

    /// One staff pair `staffPairing` chose: indices into each side's staves in score order.
    struct StaffPair: Equatable {
        var truth: Int
        var read: Int
    }

    /// One file's full-note figures, with what an auditor needs to check them: the staff pairing they rest on and
    /// the part-paired figure they replaced.
    struct FullNoteEvaluation {
        var counts: FullNoteCounts
        /// The same counts with parts paired by `alignNotefulParts` and staves by index, the definition before
        /// 2026-12-19, printed beside the gating figure so a change between the two is visible per song.
        var partPaired: FullNoteCounts
        var pairing: [StaffPair]
        var truthStaves: Int
        var readStaves: Int

        /// The row's extra fields. `pairing=index` when every staff paired with the one at its own index; otherwise
        /// the pairs as `truth:read`, so a staff left out on either side shows by its absence.
        var detail: String {
            let identity = truthStaves == readStaves && pairing.allSatisfy { $0.truth == $0.read }
                && pairing.count == truthStaves
            let pairs = identity ? "index" : pairing.map { "\($0.truth):\($0.read)" }.joined(separator: ",")
            return "partStrict=\(partPaired.strict) "
                + "partF1=\(partPaired.strictF1.map { String(format: "%.4f", $0) } ?? "n/a") "
                + "staves=\(truthStaves)/\(readStaves) pairing=\(pairs.isEmpty ? "none" : pairs)"
        }
    }

    /// Every staff of every part, in score order.
    static func flatStaves(_ score: Score) -> [Staff] {
        score.parts.flatMap { Array($0.staves) }
    }

    static func fullNoteCounts(truth: Score, read: Score) -> FullNoteCounts {
        fullNoteEvaluation(truth: truth, read: read).counts
    }

    static func fullNoteEvaluation(truth: Score, read: Score) -> FullNoteEvaluation {
        let totals = FullNoteCounts(truth: fullNoteTotal(truth), read: fullNoteTotal(read))
        let stavesA = flatStaves(truth)
        let stavesB = flatStaves(read)
        let pairing = staffPairing(truth: stavesA, read: stavesB)
        var counts = totals
        for pair in pairing {
            addMatches(stavesA[pair.truth], stavesB[pair.read], to: &counts)
        }
        var partPaired = totals
        let aligned = alignNotefulParts(scoreA: truth, scoreB: read)
        let partsA = aligned.scoreA.parts
        let partsB = aligned.scoreB.parts
        for partIndex in 0 ..< min(partsA.count, partsB.count) {
            for (staffA, staffB) in zip(partsA[partIndex].staves, partsB[partIndex].staves) {
                addMatches(staffA, staffB, to: &partPaired)
            }
        }
        return FullNoteEvaluation(
            counts: counts, partPaired: partPaired, pairing: pairing,
            truthStaves: stavesA.count, readStaves: stavesB.count,
        )
    }

    /// The strict, onset and bag matches of one staff pair, measures by index.
    private static func addMatches(_ staffA: Staff, _ staffB: Staff, to counts: inout FullNoteCounts) {
        for (measureA, measureB) in zip(staffA.measures, staffB.measures) {
            let notesA = fullNotes(measureA)
            let notesB = fullNotes(measureB)
            counts.strict += multisetIntersection(notesA, notesB)
            counts.onset += multisetIntersection(notesA.map(onsetPitch), notesB.map(onsetPitch))
        }
        counts.bag += multisetIntersection(staffPitches(staffA), staffPitches(staffB))
    }

    private static func onsetPitch(_ note: FullNote) -> OnsetPitch {
        OnsetPitch(onset: note.onset, pitch: note.pitch)
    }

    private static func staffPitches(_ staff: Staff) -> [Int] {
        staff.measures.flatMap { fullNotes($0).map(\.pitch) }
    }

    /// The order-preserving staff pairing with the most notes in common: a Needleman–Wunsch alignment of the two
    /// staff sequences with no gap cost, so staves cannot cross (a swapped pair is not rescued) and a staff one side
    /// lacks is skipped rather than shifting every staff after it.
    ///
    /// A pair's weight is its onset matches (measure, onset, pitch — what the metric counts, but blind to a wrong
    /// value), which tells apart voices in the same range with different rhythms. Ties go, in order, to the larger
    /// whole-staff pitch overlap, to more pairs (two empty staves at the same place pair rather than both being
    /// skipped), and to pairs nearer their own index, which also makes identical staves pair deterministically.
    static func staffPairing(truth stavesA: [Staff], read stavesB: [Staff]) -> [StaffPair] {
        let measuresA = stavesA.map { $0.measures.map { fullNotes($0).map(onsetPitch) } }
        let measuresB = stavesB.map { $0.measures.map { fullNotes($0).map(onsetPitch) } }
        let pitchesA = stavesA.map(staffPitches)
        let pitchesB = stavesB.map(staffPitches)
        typealias Tally = (onset: Int, bag: Int, pairs: Int, drift: Int)
        func better(_ lhs: Tally, _ rhs: Tally) -> Bool {
            (lhs.onset, lhs.bag, lhs.pairs, lhs.drift) > (rhs.onset, rhs.bag, rhs.pairs, rhs.drift)
        }
        enum Step { case pair, skipTruth, skipRead }
        let rows = stavesA.count + 1
        let columns = stavesB.count + 1
        var best = [[Tally]](repeating: [Tally](repeating: (0, 0, 0, 0), count: columns), count: rows)
        var step = [[Step]](repeating: [Step](repeating: .pair, count: columns), count: rows)
        for i in 0 ..< rows {
            for j in 0 ..< columns where i > 0 || j > 0 {
                var chosen: (Tally, Step)?
                if i > 0, j > 0 {
                    let previous = best[i - 1][j - 1]
                    let onset = zip(measuresA[i - 1], measuresB[j - 1])
                        .reduce(0) { $0 + multisetIntersection($1.0, $1.1) }
                    chosen = ((
                        previous.onset + onset,
                        previous.bag + multisetIntersection(pitchesA[i - 1], pitchesB[j - 1]),
                        previous.pairs + 1,
                        previous.drift - abs(i - j),
                    ), .pair)
                }
                if i > 0, chosen.map({ better(best[i - 1][j], $0.0) }) ?? true {
                    chosen = (best[i - 1][j], .skipTruth)
                }
                if j > 0, chosen.map({ better(best[i][j - 1], $0.0) }) ?? true {
                    chosen = (best[i][j - 1], .skipRead)
                }
                if let chosen {
                    best[i][j] = chosen.0
                    step[i][j] = chosen.1
                }
            }
        }
        var pairs: [StaffPair] = []
        var i = rows - 1
        var j = columns - 1
        while i > 0 || j > 0 {
            switch step[i][j] {
            case .pair:
                pairs.append(StaffPair(truth: i - 1, read: j - 1))
                i -= 1
                j -= 1
            case .skipTruth: i -= 1
            case .skipRead: j -= 1
            }
        }
        return pairs.reversed()
    }

    /// One `[mscz-full]` row. `failed=1` marks a file whose reading threw, so its `read=0` is not mistaken for an
    /// empty page. `detail` is `FullNoteEvaluation.detail`, after the counts so a reader of the first fields is
    /// unaffected.
    static func fullNoteRow(tag: String, counts: FullNoteCounts, failed: Bool = false, detail: String = "") -> String {
        "\(tag) truth=\(counts.truth) read=\(counts.read) strict=\(counts.strict) onset=\(counts.onset) "
            + "bag=\(counts.bag) f1=\(counts.strictF1.map { String(format: "%.4f", $0) } ?? "n/a")"
            + (detail.isEmpty ? "" : " \(detail)")
            + (failed ? " failed=1" : "")
    }
}
