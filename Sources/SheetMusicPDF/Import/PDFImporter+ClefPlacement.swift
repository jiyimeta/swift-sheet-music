#if canImport(CoreGraphics)
    import CoreGraphics
#endif
import Foundation
import SheetMusicCore

/// Whether a clef glyph sits where a clef is drawn: its origin on the staff line the clef names.
///
/// A clef's origin is its reference point — the treble clef's curl on the 2nd line (G), the bass clef's dots around
/// the 4th line (F), the C clef's centre on the line it makes middle C (alto 3rd, tenor 4th; soprano to baritone use
/// the other lines). An engraving program places it there, and a raster detector is trained on those origins, so a
/// real clef lands near its line — how near depends on the clef (below).
///
/// A false detection need not. `cls82ypf-e3` put a lone `clefC` at 0.35 — just over τ — at the end of one measure of
/// `スコア/ニコニコ動画流星群_3.mscz`, 3.50 half-steps above the bottom line, midway between the 3rd line and the
/// space below it. Read as a trailing clef it changed the staff to the alto clef for the rest of its single-system
/// page: every note moved a step, and every later key change was refused, because the key ladder is anchored to the
/// clef in force. So a clef that would change the clef in force mid-staff — trailing, mid-measure, or leading a
/// measure other than the staff's first — is read only when it sits on its line. A staff's opening clef is left
/// alone: refusing one leaves the staff in the treble fallback, which is worse than any misplaced clef.
///
/// The tolerance differs by clef, because the detector places the two kinds of reference point with different
/// precision (val + test probe, `cls82y-e7`, 2026-12-26):
/// - A C clef's reference point is its vertical centre, which the detector finds as closely as a notehead's:
///   within 0.4 half-step of a line. The origin case at 0.50 is refused; so are a mid-staff `clefC` at 0.41
///   (`スコア/脱法ロック_ver1.1.mscz`) and at 0.94 (`スコア/自作以外/アンパンマンのマーチ春ラ版.mscz`), and both songs
///   read better without them.
/// - A G or F clef's reference point sits off-centre in a tall glyph, and on a small mid-staff clef the detector's
///   origin falls well below the line: real treble-clef changes stood at 1.30, 1.38, 1.53, 1.59 and 1.60, up to
///   0.70 half-step under the 2nd line (`スコア/Problem.mscz`, `スコア/ワイルド_アット_ハート_formatted_mobile.mscz`,
///   `スコア/自作以外/Love_Again(download).mscz`, `スコア/自作以外/愛なんだ .mscz`). A 0.4 tolerance refused them and
///   moved the following measures an octave. So these take 0.9: 0.2 clear of the furthest real one, and still short
///   of a clef in the next space (1.0) or on another staff (a `clefF` 10 half-steps off on
///   `スコア/Downloads/Theater_ぴのグリ_v1.5_formatted.mscz`, refused, to that song's gain).
///
/// A percussion clef names no line and is always taken, as is any clef on a staff whose lines are unknown.
enum ClefPlacement {
    /// How far, in half-steps (a staff space is two), a C clef's centre may stand from the nearest line.
    static let cTolerance: CGFloat = 0.4
    /// How far, in half-steps, a G or F clef's origin may stand from its reference line.
    static let gfTolerance: CGFloat = 0.9

    /// The reference line of a clef glyph, in half-steps above the bottom line: nil for a clef that may stand on any
    /// line (the C clef) or that names none (percussion), and for a non-clef.
    static func referencePosition(_ semantic: SMuFLSemantic) -> CGFloat? {
        switch semantic {
        case .clefG, .clefG8vb, .clefG8va, .clefG15ma, .clefG15mb: 2
        case .clefF, .clefF8va, .clefF8vb, .clefF15ma, .clefF15mb: 6
        default: nil
        }
    }

    /// Whether the clef glyph `semantic` with origin height `y` stands on its reference line of the staff whose
    /// lines are `staffYLines` (ascending, bottom line first). A non-clef, a percussion clef, and a staff with fewer
    /// than two lines are always on the line, so the caller reads them as before.
    static func sitsOnReferenceLine(_ semantic: SMuFLSemantic, y: CGFloat, staffYLines: [CGFloat]) -> Bool {
        guard let bottom = staffYLines.first, let top = staffYLines.last, staffYLines.count >= 2, top > bottom
        else { return true }
        let halfStep = (top - bottom) / CGFloat(staffYLines.count - 1) / 2
        let position = (y - bottom) / halfStep
        if let reference = referencePosition(semantic) {
            return abs(position - reference) <= gfTolerance
        }
        guard semantic == .clefC else { return true }
        // Any of the five lines: the nearest even position, clamped to the staff.
        let line = min(max((position / 2).rounded() * 2, 0), CGFloat(2 * (staffYLines.count - 1)))
        return abs(position - line) <= cTolerance
    }
}

extension PDFImporter {
    /// A clef glyph engraved AFTER this measure's last notehead / rest — the small courtesy clef MuseScore draws just
    /// before the barline when the clef changes at the FOLLOWING measure boundary. Returns the clef the change
    /// introduces (the caller applies it at measure `i + 1`), or nil when the measure carries no post-content clef.
    ///
    /// A mid-system clef change is drawn ONCE, as this trailing glyph in measure i's cell — it is NOT re-shown at the
    /// start of measure i+1 (only system-leading clefs are re-shown). Without reading it every mid-system clef change
    /// was missed until the next system re-showed the clef, shifting a run of measures an octave (カゲロウ p0 m68 read
    /// G8vb where truth is G → the whole cell an octave low). Emitting the change at i+1 is idempotent with the next
    /// system's leading re-read: both set the same clef at the same measure index.
    ///
    /// A clef off its reference line (`ClefPlacement`) is no change and is passed over.
    static func readTrailingClef(from sorted: [ClassifiedGlyph], staffYLines: [CGFloat]) -> Clef? {
        // x of the last content glyph (notehead or rest). A clef strictly to its right is a trailing courtesy clef; a
        // clef to its left is the measure's own leading clef (handled by `readClef`), not a change.
        var lastContentX: CGFloat?
        for g in sorted {
            let isRest = if case .rest = g.semantic { true } else { false }
            if isNotehead(g.semantic) || isRest {
                lastContentX = g.geometry.origin.x
            }
        }
        guard let lastContentX else { return nil }
        for g in sorted where g.geometry.origin.x > lastContentX {
            if let clef = clef(for: g.semantic),
               ClefPlacement.sitsOnReferenceLine(g.semantic, y: g.geometry.origin.y, staffYLines: staffYLines)
            {
                return clef
            }
        }
        return nil
    }
}
