#if canImport(CoreGraphics)
    import CoreGraphics
#endif
import Foundation
import SheetMusicCore

// HIDDEN-GAP REPAIR, the metric-sum reconciliation's answer for a voice that is short because part of it was never
// written. MuseScore lets a second voice drop its rests, so the voice resumes after a stretch of the bar that no
// glyph covers. The single-note repair can only close such a voice by stretching one of its notes, which moves
// every later note off its column: on `Problem`'s drum staff a hi-hat eighth stretched to a dotted quarter over a
// 16th-note line put every later hi-hat of its bar late. Split at the gap instead, each of the song's three copies
// reads 32 more notes right.

extension PDFImporter {
    /// Closes a short voice with a hidden gap (`hiddenGap`) when one lines its notes up clearly better than
    /// `stretchResidual`, the `onsetFitResidual` of the best single-note repair (`nil` when there is none), and says
    /// whether it did. Stretching the note just before the gap gives the same onsets as the gap, so that tie goes to
    /// the stretch, the repair the pass made before gaps existed.
    static func closeWithHiddenGap(
        _ indices: [Int], _ deficit: Fraction, stretchResidual: CGFloat?, _ elements: inout [RhythmElement],
    ) -> Bool {
        guard deficit.numerator > 0,
              let gap = hiddenGap(indices: indices, deficit: deficit, elements: elements),
              stretchResidual.map({ gap.residual < $0 - RepairChoice.residualTie }) ?? true
        else { return false }
        elements[gap.index].hiddenGapBefore = deficit
        return true
    }

    /// The element of a short voice that most likely follows an unwritten gap, and how well the voice's onsets then
    /// follow its x positions (`lineFitResidual`); `nil` when the voice has fewer than three elements or when no gap
    /// fits clearly better than leaving the voice to end early. The gap is `deficit`, the whole of what the voice
    /// lacks. It never opens inside a tuplet, which would split the tuplet in two, nor before the first element: the
    /// voice's own spacing cannot tell a late start from an early one.
    static func hiddenGap(
        indices: [Int], deficit: Fraction, elements: [RhythmElement],
    ) -> (index: Int, residual: CGFloat)? {
        let ordered = indices.sorted { elements[$0].x < elements[$1].x }
        guard ordered.count >= 3, deficit.numerator > 0 else { return nil }
        let short = gapFitResidual(ordered: ordered, gapBefore: nil, deficit: deficit, elements: elements)
        var best: (index: Int, residual: CGFloat)?
        for position in 1 ..< ordered.count {
            if elements[ordered[position]].inTuplet, elements[ordered[position - 1]].inTuplet { continue }
            let residual = gapFitResidual(
                ordered: ordered, gapBefore: position, deficit: deficit, elements: elements,
            )
            if best.map({ residual < $0.residual }) ?? true {
                best = (ordered[position], residual)
            }
        }
        guard let best, best.residual < short - RepairChoice.residualTie else { return nil }
        return best
    }

    /// `lineFitResidual` of the voice's onsets against its x positions, with `deficit` added before the element at
    /// `gapBefore` (an index into `ordered`), or nowhere when it is `nil`.
    private static func gapFitResidual(
        ordered: [Int], gapBefore: Int?, deficit: Fraction, elements: [RhythmElement],
    ) -> CGFloat {
        var ts: [CGFloat] = []
        var xs: [CGFloat] = []
        var cumulative = CGFloat(0)
        for (position, index) in ordered.enumerated() {
            if position == gapBefore {
                cumulative += CGFloat(deficit.numerator) / CGFloat(deficit.denominator)
            }
            ts.append(cumulative)
            xs.append(elements[index].x)
            let fraction = elementFraction(elements[index])
            cumulative += CGFloat(fraction.numerator) / CGFloat(fraction.denominator)
        }
        return lineFitResidual(ts: ts, xs: xs)
    }
}
