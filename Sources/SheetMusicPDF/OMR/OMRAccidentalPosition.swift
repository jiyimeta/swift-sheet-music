#if canImport(CoreGraphics)
    import CoreGraphics
#endif
import Foundation

/// A rest or notehead detected on an accidental's own origin, at a lower score, is dropped: the accidental keeps the
/// position.
///
/// Engraving never draws two symbols on one origin, so when the detector reports an accidental and a rest (or a
/// notehead) there, one of them is false. The importer cannot tell which — `ClassifiedGlyph` carries no score — and a
/// false one does damage out of proportion to its size: a rest or a notehead is measure content, and the first one
/// ends a measure's leading region (`PDFImporter.isLeadingRegionTerminator`), so a key signature drawn after it is
/// read as no key at all. On `スコア/Downloads/Monopoly.mscz` `cls82ypf-e3` put a quarter rest at 0.32 — just over τ
/// — on the first sharp (0.97) of a 6♯ → 3♯ change, at the same x and the same height to a hundredth of a staff
/// space; `readKey` stopped at the rest, saw no sharps, and the staff stayed in 6♯ to the end of its single-system
/// page. Here, where the scores still are, the likelier symbol wins the position; the rest also no longer overfills
/// the measure it was read into.
///
/// Coinciding means origins within `maxDx` across and `maxDy` up or down, in the page's staff spaces: 0.3 sp, and
/// half a half-step. A real note's accidental stands a full staff space or more to its left, and a rest in another
/// voice above or below a key signature a staff space or more away. A terminator at the accidental's score or above
/// stays, as before.
enum OMRAccidentalPosition {
    /// The widest horizontal gap, in staff spaces, between two origins that coincide.
    static let maxDx: CGFloat = 0.3
    /// The widest vertical gap, in staff spaces, between two origins that coincide: half a half-step.
    static let maxDy: CGFloat = 0.25

    /// `glyphs` without each rest or notehead that coincides with an accidental of higher score, in their order.
    static func keepingAccidentals(
        _ glyphs: [OMRGlyphDetector.ScoredGlyph], staffSpacingPt: Double,
    ) -> [OMRGlyphDetector.ScoredGlyph] {
        let space = CGFloat(staffSpacingPt)
        guard space > 0 else { return glyphs }
        let accidentals = glyphs.filter { PDFImporter.accidentalAlteration($0.glyph.semantic) != nil }
        guard !accidentals.isEmpty else { return glyphs }
        return glyphs.filter { candidate in
            guard PDFImporter.isLeadingRegionTerminator(candidate.glyph.semantic) else { return true }
            let origin = candidate.glyph.geometry.origin
            return !accidentals.contains { accidental in
                let other = accidental.glyph.geometry.origin
                return accidental.glyph.geometry.pageIndex == candidate.glyph.geometry.pageIndex
                    && accidental.score > candidate.score
                    && abs(other.x - origin.x) <= maxDx * space && abs(other.y - origin.y) <= maxDy * space
            }
        }
    }
}
