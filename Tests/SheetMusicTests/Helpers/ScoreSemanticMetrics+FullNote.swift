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
/// - `strict`: notes that agree on (part, staff, measure, onset in the measure, MIDI pitch, written duration), as a
///   multiset intersection per measure. Recall is `strict / truth`, precision `strict / read`.
/// - `onset`: the same key without the duration — the notehead is at the right time and pitch, its value is wrong.
/// - `bag`: (part, staff, pitch) over the whole staff, with no measure or time — the notehead was read at all.
///
/// Parts pair as `alignNotefulParts` pairs them, staves and measures by index; a note in a part, staff or measure
/// only one side has stays unmatched on that side. The sweep counts a file that throws as `truth` notes and nothing
/// read, so a failure lowers recall instead of leaving the population.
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

    static func fullNoteCounts(truth: Score, read: Score) -> FullNoteCounts {
        var counts = FullNoteCounts(truth: fullNoteTotal(truth), read: fullNoteTotal(read))
        let aligned = alignNotefulParts(scoreA: truth, scoreB: read)
        let partsA = aligned.scoreA.parts
        let partsB = aligned.scoreB.parts
        for partIndex in 0 ..< min(partsA.count, partsB.count) {
            for (staffA, staffB) in zip(partsA[partIndex].staves, partsB[partIndex].staves) {
                var pitchesA: [Int] = []
                var pitchesB: [Int] = []
                for (measureA, measureB) in zip(staffA.measures, staffB.measures) {
                    let notesA = fullNotes(measureA)
                    let notesB = fullNotes(measureB)
                    counts.strict += multisetIntersection(notesA, notesB)
                    counts.onset += multisetIntersection(
                        notesA.map { OnsetPitch(onset: $0.onset, pitch: $0.pitch) },
                        notesB.map { OnsetPitch(onset: $0.onset, pitch: $0.pitch) },
                    )
                }
                for measure in staffA.measures {
                    pitchesA += fullNotes(measure).map(\.pitch)
                }
                for measure in staffB.measures {
                    pitchesB += fullNotes(measure).map(\.pitch)
                }
                counts.bag += multisetIntersection(pitchesA, pitchesB)
            }
        }
        return counts
    }

    /// One `[mscz-full]` row. `failed=1` marks a file whose reading threw, so its `read=0` is not mistaken for an
    /// empty page.
    static func fullNoteRow(tag: String, counts: FullNoteCounts, failed: Bool = false) -> String {
        "\(tag) truth=\(counts.truth) read=\(counts.read) strict=\(counts.strict) onset=\(counts.onset) "
            + "bag=\(counts.bag) f1=\(counts.strictF1.map { String(format: "%.4f", $0) } ?? "n/a")"
            + (failed ? " failed=1" : "")
    }
}
