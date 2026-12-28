#if canImport(CoreGraphics)
    import CoreGraphics
#endif
import Foundation

/// A mid-staff clef that restates its staff's clef, read back where the detector scored an octave sibling higher.
///
/// A score restates its staff's clef mid-line in small size far more often than it changes the staff to an octave
/// sibling of the clef it has (`clefG8vb` → `clefG15mb`, `clefF` → `clefF8vb`). The detector does not know that: on a
/// small restated clef it splits its confidence among the siblings, and the highest one wins `onePerPosition`. On
/// `スコア/ラストソング(公開用).ver2.3.mscz` a staff in `clefG8vb` from its start restates `clefG8vb` mid-line; the
/// position decoded as `clefG15mb` at 0.458 and `clefG8vb` at 0.330 (under τ, so in the clef reserve), the staff-start
/// clef to its left at 0.865, and eight measures after it read an octave low. Retraining with more mid-staff clefs
/// did not move those scores.
///
/// So a kept clef is replaced by the clef before it on its staff when all of these hold:
/// - it does not start its staff (`OMRClefReserve.startsItsStaff`), so it is a change and not a system's clef;
/// - the nearest kept clef left of it on its staff (more than 1 sp left, within 3 sp up or down — the lookup
///   `OMRClefReserve.isTrebleChange` makes) differs from it but has the same base: the G family (`clefG`, `clefG8vb`,
///   `clefG8va`, `clefG15mb`, `clefG15ma`) or the F family. A change of base (G → F) is a real clef change and is
///   never overridden; `clefC` and the percussion clef have no siblings;
/// - a decoded candidate of that clef — kept by τ but dropped by `onePerPosition`, or in the reserve — stands within
///   `onePerPosition`'s radius of it, at `ratio` of its score or more.
enum OMRClefRestatement {
    /// The share of the winner's score the restatement needs. The origin case is at 0.72.
    static let ratio = 0.6

    /// The base a clef's octave siblings share.
    enum Base { case g, f }

    static func base(_ semantic: SMuFLSemantic) -> Base? {
        switch semantic {
        case .clefG, .clefG8vb, .clefG8va, .clefG15mb, .clefG15ma: .g
        case .clefF, .clefF8vb, .clefF8va, .clefF15mb, .clefF15ma: .f
        default: nil
        }
    }

    /// `kept` with each restated clef replaced by its candidate; every other glyph unchanged and in place.
    ///
    /// `keptCenters` and `candidateCenters` are the detections' centres in normalized pixels, where `radiusPx`
    /// (`onePerPosition`'s) applies; the staff lookups use the glyphs' origins in page points.
    static func restate(
        _ kept: [OMRGlyphDetector.ScoredGlyph], keptCenters: [CGPoint],
        candidates: [OMRGlyphDetector.ScoredGlyph], candidateCenters: [CGPoint],
        radiusPx: Double, staffSpacingPt: Double,
    ) -> [OMRGlyphDetector.ScoredGlyph] {
        precondition(kept.count == keptCenters.count && candidates.count == candidateCenters.count)
        let space = CGFloat(staffSpacingPt)
        guard space > 0, !candidates.isEmpty else { return kept }
        let glyphs = kept.map(\.glyph)
        var result = kept
        // Left to right, so a restatement read back here is the clef the next one on its staff restates.
        let clefs = kept.indices.filter { OMRClefReserve.isClef(kept[$0].glyph.semantic) }
            .sorted { kept[$0].glyph.geometry.origin.x < kept[$1].glyph.geometry.origin.x }
        for i in clefs {
            let winner = result[i]
            let origin = winner.glyph.geometry.origin
            guard let family = base(winner.glyph.semantic),
                  !OMRClefReserve.startsItsStaff(origin, kept: glyphs, space: space) else { continue }
            let left = clefs.filter { j in
                let other = result[j].glyph.geometry.origin
                return other.x < origin.x - space && abs(other.y - origin.y) <= 3 * space
            }.max { result[$0].glyph.geometry.origin.x < result[$1].glyph.geometry.origin.x }
            guard let left else { continue }
            let restated = result[left].glyph.semantic
            guard restated != winner.glyph.semantic, base(restated) == family else { continue }
            let center = keptCenters[i]
            let best = candidates.indices.filter { k in
                candidates[k].glyph.semantic == restated && candidates[k].score >= ratio * winner.score
                    && hypot(candidateCenters[k].x - center.x, candidateCenters[k].y - center.y) <= radiusPx
            }.max { candidates[$0].score < candidates[$1].score }
            if let best { result[i] = candidates[best] }
        }
        return result
    }
}
