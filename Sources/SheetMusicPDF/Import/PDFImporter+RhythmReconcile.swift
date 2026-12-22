#if canImport(CoreGraphics)
    import CoreGraphics
#endif
import Foundation
import SheetMusicCore

// METRIC-SUM RECONCILIATION (③ of the rhythm re-architecture). A
// conservative, monotonic repair pass applied AFTER the geometry rhythm
// decode (PDFImporter+Rhythm / +Beams / +BeamGroups), per voice per
// measure.
//
// The geometry layer reads each note's value from beams / flags / dots
// independently. A group-size-1 note read via a flag is geometrically
// ambiguous (a quarter's bare stem vs an eighth's flagged stem differ by
// one short glyph), and the per-note geometry alone cannot always
// disambiguate it. The MEASURE SUM does: a voice's note + rest durations
// must total the time-signature bar length. When they don't, and exactly
// ONE low-confidence note can be re-valued to close the gap, we apply that
// single repair.
//
// The pass also normalizes the one rest reading the geometry layer cannot
// make on its own: a voice drawn as a lone whole-rest glyph is a MEASURE
// rest, whose length is the bar's, not a whole note's (see
// `normalizeMeasureRest`).
//
// In a two-voice measure it can also close a short voice with a gap the voice never wrote (`hiddenGap`): no value
// changes, only where the voice resumes.
//
// Invariants (the reason this pass is safe to run over an
// already-99.9%-correct decode):
//   * A voice that ALREADY sums to the bar length is never touched — so
//     every metrically-valid (correct) note stays byte-identical. (The
//     measure-rest normalization above is the one exception, and it only
//     ever rewrites a lone whole REST, never a note.)
//   * At most ONE note per voice is ever changed; rest counts and note
//     counts are never altered, and nothing is fabricated.
//   * A LOW-CONFIDENCE note (group-size-1 read via a flag) is preferred
//     over a high-confidence beamed note as the repair target.
//   * If no single-note repair reaches the bar length, the voice is left
//     unchanged (a `.warning` diagnostic is emitted).
// Together these make the pass MONOTONIC: it can only convert a
// metrically-invalid voice into a valid one, never regress a valid one.

extension PDFImporter {
    /// Reconcile every voice in a measure against the bar length implied by
    /// `timeSignature`. Returns the rhythm elements with at most one note
    /// per voice re-valued (see file header for invariants). Operates on the
    /// post-lyric `[RhythmElement]` list, before voice assignment, so the
    /// confidence flags set during the geometry decode are still available.
    ///
    /// `staffMidY` must be the midline `assignVoices` is given, so the voices balanced here are the voices the
    /// measure ends up with. `nil` (only for callers with no staff) falls back to the mean y of the elements.
    static func reconcileMeasureDurations(
        elements: [RhythmElement],
        timeSignature: TimeSignature,
        spatium: CGFloat,
        staffMidY: CGFloat? = nil,
        diagnostics: ((PDFImportDiagnostic) -> Void)? = nil,
        report: PDFImportReportCollector? = nil,
        location: String = "",
    ) -> [RhythmElement] {
        guard !elements.isEmpty else { return elements }
        report?.update { $0.staffMeasures += 1 }
        // Defense in depth: a mis-decoded time signature (hostile PDF input)
        // must never reach `Fraction`, whose initializer traps on a
        // non-positive denominator. `scoreStateEvents` already validates at
        // the read point, so this only fires if an invalid signature arrives
        // via some other path — skip reconciliation (a no-repair pass is
        // always metrically safe) and warn.
        guard timeSignature.numerator > 0, timeSignature.denominator > 0 else {
            report?.update { $0.ignoredTimeSignatures += 1 }
            diagnostics?(PDFImportDiagnostic(
                severity: .warning,
                location: location,
                message: "skipping duration reconciliation — invalid time "
                    + "signature \(timeSignature.numerator)/"
                    + "\(timeSignature.denominator)",
            ))
            return elements
        }
        // Bar length as a fraction OF A WHOLE NOTE: a 4/4 bar is 4/4 = one
        // whole note (1/1), a 7/8 bar is 7/8, a 3/4 bar is 3/4. This matches
        // `NoteDuration.asFraction`, where quarter = 1/4 of a whole note.
        let barLength = Fraction(
            numerator: timeSignature.numerator,
            denominator: timeSignature.denominator,
        )
        // Partition into voice groups the SAME way `assignVoices` does
        // (coincident x onset ⇒ two voices) so each group is reconciled
        // against the bar length independently. A single melodic line is a
        // single group.
        let meanY = elements.map(\.y).reduce(0, +) / CGFloat(elements.count)
        let groups = voicePartition(elements, staffMidY: staffMidY ?? meanY, barLength: barLength)
        var repaired = elements
        var anyRepaired = false
        var anyUnreconciled = false
        for group in groups {
            let outcome = reconcileVoiceGroup(
                indices: group,
                barLength: barLength,
                spatium: spatium,
                twoVoices: groups.count == 2,
                elements: &repaired,
                diagnostics: diagnostics,
                location: location,
            )
            anyRepaired = anyRepaired || outcome == .repaired
            anyUnreconciled = anyUnreconciled || outcome == .unreconciled
        }
        // Counted per call, not per voice, whether or not a diagnostics callback is set.
        if anyRepaired || anyUnreconciled {
            report?.update {
                if anyRepaired { $0.repairedStaffMeasures += 1 }
                if anyUnreconciled { $0.unreconciledStaffMeasures += 1 }
            }
        }
        return repaired
    }

    // MARK: - Voice partition (assignVoices' own)

    /// Indices of `elements` grouped by voice, in input order, taken from `voiceAssignment` — the permutation
    /// `assignVoices` applies — so reconciliation balances exactly the voices the final `Measure` carries.
    ///
    /// A local copy used to split a two-voice measure at the MEAN y of its elements instead of the staff midline.
    /// On a drum staff the two disagree for an upper-voice rest: the hi-hats above the staff lift the mean over the
    /// rest, the copy counted it in the lower voice, and the pass then "repaired" both voices against the wrong
    /// sums — the upper voice's last eighth stretched to a quarter or dotted quarter and a kick quarter cut to an
    /// eighth, while `assignVoices` put the rest back where it belongs. Raster `どれにしようかな`: 58 of the drum staff's
    /// 80 measures, against none in the vector read of the same pages.
    private static func voicePartition(
        _ elements: [RhythmElement], staffMidY: CGFloat, barLength: Fraction,
    ) -> [[Int]] {
        var groups: [[Int]] = [[], []]
        for (i, placement) in voiceAssignment(elements: elements, staffMidY: staffMidY, barLength: barLength)
            .enumerated()
        {
            groups[placement.voice].append(i)
        }
        return groups.filter { !$0.isEmpty }
    }

    // MARK: - Per-voice repair

    /// What one voice group's pass did, for the import report.
    private enum VoiceOutcome {
        case untouched, repaired, unreconciled
    }

    private static func reconcileVoiceGroup(
        indices: [Int],
        barLength: Fraction,
        spatium: CGFloat,
        twoVoices: Bool,
        elements: inout [RhythmElement],
        diagnostics: ((PDFImportDiagnostic) -> Void)?,
        location: String,
    ) -> VoiceOutcome {
        guard !indices.isEmpty else { return .untouched }
        // A voice drawn as nothing but one whole-rest glyph is a MEASURE
        // rest, not a literal whole note — resolve it against the bar
        // before any metric arithmetic looks at it.
        // Not counted as a repair: a rest is not a note, and a whole-rest bar is routine.
        if normalizeMeasureRest(indices: indices, elements: &elements) { return .untouched }
        let currentSum = indices.reduce(Fraction(numerator: 0, denominator: 1)) {
            $0 + elementFraction(elements[$1])
        }
        // INVARIANT 1: a voice already at the bar length is correct — leave
        // every note byte-identical.
        if currentSum == barLength { return .untouched }

        // Candidate note indices: every note-bearing chord (rests are never
        // re-valued).
        //
        // A tuplet member's value came from the engraved tuplet mark —
        // direct evidence, not a geometric guess — so it is a FIXED POINT
        // here. Re-valuing one would undo `applyTupletMarks` and, worse,
        // hide the neighbouring error the repair actually exists to fix.
        let noteIndices = indices.filter {
            !elements[$0].isRest && !elements[$0].inTuplet
        }
        guard !noteIndices.isEmpty else {
            emitUnreconciledWarning(diagnostics, location: location)
            return .unreconciled
        }

        // For each candidate note, the residual the voice would need that
        // note to carry so the whole voice sums to the bar length:
        //   target = barLength - (sum of every OTHER element).
        // A repair exists when `target` equals one of the allowed candidate
        // durations.
        //
        // Among the single-note repairs that reach the bar length, choose by:
        //   1. x-onset GEOMETRY (primary): the note whose re-valued duration
        //      makes the voice's cumulative time-onsets best line up with the
        //      glyphs' actual x-positions. A quarter occupies ~2× an eighth's
        //      horizontal space, so the note B UNDER-read (an eighth sitting
        //      in a quarter-wide gap) yields the lowest onset-vs-x residual
        //      when enlarged. This is the geometric ground truth and is the
        //      decisive signal (the q↔8 ambiguity at p4 m55 is a beamed eighth
        //      that B mis-grouped, so the confidence flag alone misleads).
        //   2. LOW-CONFIDENCE (secondary tie-break): when two repairs fit the
        //      x-geometry equally well, prefer the geometrically weaker note
        //      (group-size-1 flag-read) over a confident beamed note.
        var best: RepairChoice?
        for idx in noteIndices {
            let others = currentSum - elementFraction(elements[idx])
            let target = barLength - others
            guard target.numerator > 0,
                  let candidate = candidateDuration(matching: target)
            else { continue }
            // Don't "repair" to the value the note already has.
            if elements[idx].chord.duration == candidate { continue }
            // Notehead-shape legality: a FILLED (black) notehead is drawn only
            // for a quarter or shorter (its longest form, a double-dotted
            // quarter, is 7/16 < 1/2); a half / whole needs a HOLLOW head. So
            // never inflate a filled note to a half-or-longer value — that is
            // geometrically impossible and only ever papers over a drum-staff
            // voice-assignment error (地球儀 kick q→h). Leave the voice
            // unbalanced (a diagnostic) rather than fabricate a wrong half.
            if elements[idx].noteheadIsFilled,
               candidate.asFraction.numerator * 2 >= candidate.asFraction.denominator
            { continue }
            let isLow = elements[idx].lowConfidenceDuration
            let spacingErr = onsetFitResidual(
                candidateIndex: idx, indices: indices,
                candidate: candidate, elements: elements,
            )
            let choice = RepairChoice(
                index: idx, duration: candidate,
                lowConfidence: isLow, spacingError: spacingErr,
            )
            if let current = best {
                if choice.preferredOver(current) { best = choice }
            } else {
                best = choice
            }
        }
        // A short voice of a two-voice measure may have left part of the bar unwritten (`hiddenGap`).
        let deficit = barLength - currentSum
        if twoVoices, closeWithHiddenGap(indices, deficit, stretchResidual: best?.spacingError, &elements) {
            return .repaired
        }

        guard let choice = best else {
            // No single-note straight repair reaches the bar length. Before
            // giving up, try a TUPLET repair (a contiguous run of equal
            // beamed notes scaled by 2/3 closes a triplet-shaped overflow).
            // Strictly metric-gated: fires only when the run's scaling makes
            // the WHOLE voice sum to the bar exactly, so a score whose voices
            // already balance (ギブス) never reaches this path.
            if ProcessInfo.processInfo.environment["PDF_NO_TUPLET"] != "1",
               tupletRepair(
                   indices: indices, barLength: barLength,
                   currentSum: currentSum, spatium: spatium,
                   elements: &elements, location: location,
               )
            {
                return .repaired
            }
            // INVARIANT 4: no single-note repair AND no tuplet repair reaches
            // the bar length — leave the measure unchanged.
            emitUnreconciledWarning(diagnostics, location: location)
            return .unreconciled
        }
        elements[choice.index].chord.duration = choice.duration
        elements[choice.index].lowConfidenceDuration = false
        return .repaired
    }

    /// One viable single-note repair, with the tie-break keys.
    struct RepairChoice {
        var index: Int
        var duration: NoteDuration
        var lowConfidence: Bool
        /// Onset-vs-x linear-fit residual (normalized, smaller = better).
        var spacingError: CGFloat

        /// Two residuals within this fraction of each other are a genuine tie
        /// — resolved by the low-confidence flag. Kept small so that a clearly
        /// better onset-vs-x fit (the squeezed note B under-read; observed gap
        /// ~0.03 of the x-span at p4 m55) is decided by geometry, and only
        /// near-identical fits defer to the confidence signal.
        static let residualTie: CGFloat = 0.01

        /// Prefer the smaller onset-vs-x residual (geometry is primary); when
        /// two residuals tie within `residualTie`, prefer the low-confidence
        /// note (the geometrically weaker read).
        func preferredOver(_ other: RepairChoice) -> Bool {
            if abs(spacingError - other.spacingError) > Self.residualTie {
                return spacingError < other.spacingError
            }
            if lowConfidence != other.lowConfidence { return lowConfidence }
            return spacingError < other.spacingError
        }
    }

    private static func emitUnreconciledWarning(
        _ diagnostics: ((PDFImportDiagnostic) -> Void)?,
        location: String,
    ) {
        diagnostics?(PDFImportDiagnostic(
            severity: .warning,
            location: location,
            message: "Measure voice durations do not sum to the bar length "
                + "and no single-note repair was found; left unchanged.",
        ))
    }

    // MARK: - Candidate durations

    /// The `NoteDuration` whose `asFraction` equals `target`, drawn from the
    /// allowed candidate set, or nil if `target` matches none. The candidate
    /// set is: every power-of-two value whole…64th (returned as the PLAIN
    /// enum case so a repaired quarter is `.quarter`, byte-identical to how
    /// the mscx ground truth spells it — never `.fraction(1/4)`), plus
    /// single- and double-dotted half / quarter / eighth / sixteenth
    /// (returned via `.dotted()`, i.e. the same `.fraction` form the dotted
    /// decode already produces and that the ground truth carries).
    static func candidateDuration(matching target: Fraction) -> NoteDuration? {
        let powers: [NoteDuration] = [
            .whole, .half, .quarter, .eighth,
            .sixteenth, .thirtySecond, .sixtyFourth,
        ]
        for d in powers where d.asFraction == target {
            return d
        }
        let dottable: [NoteDuration] = [.half, .quarter, .eighth, .sixteenth]
        for base in dottable {
            for dots in 1 ... 2 {
                let dotted = base.dotted(dots)
                if dotted.asFraction == target { return dotted }
            }
        }
        return nil
    }

    // MARK: - Fraction helpers

    /// A rhythm element's duration as a fraction of a whole note. The only
    /// `.measure` this pass produces (`normalizeMeasureRest`) short-circuits
    /// its voice group before any sum is taken, so `.measure` is not expected
    /// here; it falls back to a whole note rather than trap on `asFraction`.
    /// Not `private`: the x-onset fit in PDFImporter+RhythmReconcileFit
    /// needs it to build each element's proposed onset.
    static func elementFraction(_ element: RhythmElement) -> Fraction {
        switch element.chord.duration {
        case .measure: return Fraction(numerator: 1, denominator: 1)
        default: return element.chord.duration.asFraction
        }
    }
}
