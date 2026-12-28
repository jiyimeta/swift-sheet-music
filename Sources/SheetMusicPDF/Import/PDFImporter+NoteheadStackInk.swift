#if canImport(CoreGraphics)
    import CoreGraphics
#endif
import Foundation

extension PDFImporter {
    /// Whether a RASTER vertical is only the ink of noteheads stacked in a chord.
    ///
    /// Two noteheads a third apart touch, so a column through their centres runs unbroken from the lower head's
    /// bottom to the upper head's top: 2.0–2.15 staff spaces, the length of a short beamed stem. The ring sides of
    /// stacked whole notes do the same. Below the 2.25 sp length floor none of it survives; at 2.0 it does, and
    /// `isStem` gave it to the lower head — its end sits on that head — so the head left its chord for a voice of
    /// its own, as a stemless quarter (mimicopy_等身大ガール, the middle C under 16th chords in 12 measures: −6 pt).
    /// Measured there: x at the head's centre (+0.63 sp from its origin, a real stem sits at its edge, +1.28),
    /// 0.38–0.48 sp wide, spanning −0.55…+1.55 sp around the lower head with the next head 1 sp above.
    ///
    /// A stem always reaches past the outermost head of its chord — by its whole length on the free end — so the
    /// test is whether the vertical's whole y-span is covered by the heads whose x-extent contains it, each taken
    /// as its centre ± (half a space + `noteheadStackSlopInSpaces`). The slop covers ink spilling past the nominal
    /// height (the stacked whole notes reach 0.65–0.69 sp past their centres); it is a small fraction of any stem's
    /// free end, so it cannot swallow a real stem.
    static func liesWithinStackedNoteheads(
        _ path: PathSegment, noteheads: [ClassifiedGlyph], spatium: CGFloat,
    ) -> Bool {
        let x = path.rect.midX
        let halfHeight = spatium * (0.5 + noteheadStackSlopInSpaces)
        let spans = noteheads
            .filter { g in
                guard isNotehead(g.semantic) else { return false }
                return x >= g.geometry.origin.x && x <= g.geometry.origin.x + spatium * noteheadWidthInSpaces
            }
            .map { (lo: $0.geometry.origin.y - halfHeight, hi: $0.geometry.origin.y + halfHeight) }
            .sorted { $0.lo < $1.lo }
        var covered = path.rect.minY
        for span in spans {
            if span.lo > covered { return false }
            covered = max(covered, span.hi)
            if covered >= path.rect.maxY { return true }
        }
        return false
    }

    /// How far past the nominal half-space a stacked notehead's ink may reach, in staff spaces.
    static let noteheadStackSlopInSpaces: CGFloat = 0.25

    /// A notehead's ink width, in staff spaces — the x-extent a stacked head's column must fall inside. Not the
    /// glyph's `advance`, which is two staff spaces on both front-ends (`OMRGlyphDetector.advanceInSpaces`) and
    /// would reach into the next column; 1.3 is the black notehead's width the detector predicted when this test
    /// was measured.
    static let noteheadWidthInSpaces: CGFloat = 1.3
}
