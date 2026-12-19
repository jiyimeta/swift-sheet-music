#if canImport(CoreGraphics)
    import CoreGraphics
#endif
import Foundation

/// Clef detections that scored under τ, taken back only where a staff begins without one.
///
/// A staff with no clef reads with whatever clef the importer falls back to, so every note on it can move by an
/// octave or more. The 82-class detector leaves twice as many staves clefless as run6 (val + test: 158 against 78 of
/// ~23,000, 2026-12-19), and the clefs it misses are there at a lower score: `clefG8vb` at 0.17 and 0.27 where τ is
/// 0.30 on the two songs probed. Lowering τ for clefs everywhere would also let in clef-like ink mid-staff, read as
/// a clef change; this takes a sub-τ clef only where a clef is known to belong.
///
/// A candidate is taken when all of these hold, in the page's staff spaces:
/// - a kept clef that starts its staff stands in the same column (within 1 sp across), so it is a system's clef
///   column and not a mid-staff change;
/// - no kept or already-taken clef is in its staff (within 3 sp up or down — two clefs of one staff differ by at
///   most 2 sp, the next staff's by more than 4);
/// - nothing but a brace is to its left in its staff, so it starts the staff;
/// - at least three staff lines run within 2.5 sp above or below its origin, so it sits on a staff.
enum OMRClefReserve {
    /// The lowest score a clef cell is decoded at for the reserve.
    static let floor = 0.10

    static func admit(
        _ reserve: [OMRGlyphDetector.ScoredGlyph], kept: [ClassifiedGlyph], paths: [PathSegment],
        staffSpacingPt: Double,
    ) -> [OMRGlyphDetector.ScoredGlyph] {
        let space = CGFloat(staffSpacingPt)
        guard space > 0, !reserve.isEmpty else { return [] }
        let keptClefs = kept.filter { isClef($0.semantic) }
        let columns = keptClefs.filter { startsItsStaff($0.geometry.origin, kept: kept, space: space) }
            .map(\.geometry.origin.x)
        guard !columns.isEmpty else { return [] }
        var clefs = keptClefs.map(\.geometry.origin)
        var admitted: [OMRGlyphDetector.ScoredGlyph] = []
        for candidate in reserve.sorted(by: { $0.score > $1.score }) {
            let origin: CGPoint = candidate.glyph.geometry.origin
            let inColumn = columns.contains { (column: CGFloat) in abs(column - origin.x) <= space }
            let occupied = clefs.contains { (clef: CGPoint) in
                abs(clef.x - origin.x) <= 2 * space && abs(clef.y - origin.y) <= 3 * space
            }
            guard inColumn, !occupied, startsItsStaff(origin, kept: kept, space: space),
                  staffLines(near: origin, paths: paths, space: space) >= 3
            else { continue }
            admitted.append(candidate)
            clefs.append(origin)
        }
        return admitted
    }

    static func isClef(_ semantic: SMuFLSemantic) -> Bool {
        switch semantic {
        case .clefG, .clefF, .clefC, .clefPercussion, .clefG8vb, .clefG8va, .clefG15ma, .clefG15mb,
             .clefF8va, .clefF8vb, .clefF15ma, .clefF15mb:
            true
        default:
            false
        }
    }

    /// Whether no kept glyph other than a brace or a clef lies left of `origin` in its staff's band.
    static func startsItsStaff(_ origin: CGPoint, kept: [ClassifiedGlyph], space: CGFloat) -> Bool {
        !kept.contains { glyph in
            guard glyph.semantic != .brace, !isClef(glyph.semantic) else { return false }
            let other = glyph.geometry.origin
            return other.x < origin.x - space / 2 && abs(other.y - origin.y) <= 3 * space
        }
    }

    /// The number of distinct staff-line heights within 2.5 sp of `origin` among horizontals that reach the clef's
    /// span. Raster staff lines arrive broken at glyphs, so a line counts when any piece of it overlaps the span.
    static func staffLines(near origin: CGPoint, paths: [PathSegment], space: CGFloat) -> Int {
        let heights = paths.filter { path in
            path.kind == .horizontal && path.rect.maxX >= origin.x - space && path.rect.minX <= origin.x + 4 * space
                && abs(path.rect.midY - origin.y) <= 2.5 * space
        }.map(\.rect.midY).sorted()
        var count = 0
        var last: CGFloat?
        for height in heights where last.map({ height - $0 > space / 3 }) ?? true {
            count += 1
            last = height
        }
        return count
    }
}
