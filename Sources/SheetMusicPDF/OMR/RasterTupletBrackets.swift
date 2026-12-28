#if canImport(CoreGraphics)
    import CoreGraphics
#endif
import Foundation
import SheetMusicCore

/// Reads a tuplet bracket off the ink around a raster tuplet number, as the path segments a vector page carries.
///
/// The raster page hands the importer staff lines, stems and beams, but no other line, so a number without a beam had
/// only its own window to go by (`PDFImporter.rasterDigitWindow`) — and a mixed triplet (`アンパンマンのマーチ`'s quarter
/// and two eighths) slips a note at its edge. MuseScore draws the bracket as two thin arms level with the number's
/// middle, one on each side of it, each ending in a hook toward the notes. Where both arms and both hooks are there,
/// this returns them as `.horizontal` and `.vertical` segments, and `PDFImporter.bracketSpan` reads them as it reads
/// the vector ones.
enum RasterTupletBrackets {
    /// How far above and below the number's middle, in staff spaces, an arm's row is looked for.
    static let armRowReachInSpaces = 0.6
    /// The widest gap, in staff spaces, between the number's edge and its arm's inner end.
    static let armGapInSpaces = 1.2
    static let armMinLengthInSpaces = 0.5
    /// `PDFImporter.tupletBracketArmMaxSpatia`; a staff line or a longer line runs past it.
    static let armMaxLengthInSpaces = 12.0
    /// A bracket line is a tenth of a staff space; a beam is half.
    static let armMaxThicknessInSpaces = 0.3
    /// MuseScore's hook is a staff space long; a stem is longer.
    static let hookLengthInSpaces = 0.5 ... 2.0

    struct Arm {
        var row: Int
        var inner: Int
        var outer: Int
        var thickness: Int
        var hook: ClosedRange<Int>
    }

    /// The bracket segments around each raster number in `digits` that has two hooked arms.
    static func segments(
        digits: [TextGlyph], bitmap: GrayBitmap, transform: PageTransform, staffSpacingPt: Double,
    ) -> [PathSegment] {
        guard staffSpacingPt > 0, !digits.isEmpty else { return [] }
        let threshold = RasterPage.otsuThreshold(bitmap)
        let perPoint = transform.dpi / 72
        let spacePx = staffSpacingPt * perPoint
        func dark(_ col: Int, _ row: Int) -> Bool {
            col >= 0 && row >= 0 && col < bitmap.width && row < bitmap.height
                && bitmap.pixels[row * bitmap.width + col] <= threshold
        }
        var out: [PathSegment] = []
        for digit in digits {
            let extent = PDFImporter.digitExtent(digit)
            let left = Int((Double(extent.lowerBound) * perPoint).rounded())
            let right = Int((Double(extent.upperBound) * perPoint).rounded())
            let middleY = Double(digit.origin.y + PDFImporter.tupletDigitInkHeightPerEm / 2 * digit.renderedSize)
            let middle = Int((Double(transform.heightPx) - middleY * perPoint).rounded())
            guard let leftArm = arm(from: left, step: -1, middle: middle, spacePx: spacePx, dark: dark),
                  let rightArm = arm(from: right, step: 1, middle: middle, spacePx: spacePx, dark: dark),
                  abs(leftArm.row - rightArm.row) <= max(1, Int(0.3 * spacePx))
            else { continue }
            for side in [leftArm, rightArm] {
                out += pieces(of: side, transform: transform, pageIndex: digit.pageIndex)
            }
        }
        return out
    }

    /// The longest thin, hooked run of ink starting within `armGapInSpaces` of `edge` and running away from the
    /// number (`step` −1 left, +1 right), on a row within `armRowReachInSpaces` of `middle`.
    static func arm(
        from edge: Int, step: Int, middle: Int, spacePx: Double, dark: (Int, Int) -> Bool,
    ) -> Arm? {
        let reach = max(1, Int((armRowReachInSpaces * spacePx).rounded()))
        let gap = max(2, Int((armGapInSpaces * spacePx).rounded()))
        let maxLength = Int((armMaxLengthInSpaces * spacePx).rounded())
        var best: (row: Int, inner: Int, outer: Int)?
        for row in (middle - reach) ... (middle + reach) {
            var col = edge + step
            var travelled = 1
            while !dark(col, row), travelled < gap {
                col += step
                travelled += 1
            }
            guard dark(col, row) else { continue }
            let inner = col
            var outer = col
            var misses = 0
            while misses <= 1, abs(col - inner) <= maxLength {
                col += step
                if dark(col, row) {
                    outer = col
                    misses = 0
                } else {
                    misses += 1
                }
            }
            guard abs(outer - inner) <= maxLength else { continue }
            if abs(outer - inner) > abs((best?.outer ?? 0) - (best?.inner ?? 0)) || best == nil {
                best = (row, inner, outer)
            }
        }
        guard let best, Double(abs(best.outer - best.inner) + 1) >= armMinLengthInSpaces * spacePx else { return nil }
        let mid = (best.inner + best.outer) / 2
        var top = best.row
        var bottom = best.row
        while dark(mid, top - 1), best.row - top < Int(spacePx) {
            top -= 1
        }
        while dark(mid, bottom + 1), bottom - best.row < Int(spacePx) {
            bottom += 1
        }
        let thickness = bottom - top + 1
        guard Double(thickness) <= max(2, armMaxThicknessInSpaces * spacePx),
              let hook = hook(at: best.outer, step: step, top: top, bottom: bottom, spacePx: spacePx, dark: dark)
        else { return nil }
        return Arm(row: best.row, inner: best.inner, outer: best.outer, thickness: thickness, hook: hook)
    }

    /// The rows of a hook leaving the arm (rows `top...bottom`) up or down at its outer end, within a pixel or two of
    /// `outer`, when one runs `hookLengthInSpaces`.
    static func hook(
        at outer: Int, step: Int, top: Int, bottom: Int, spacePx: Double, dark: (Int, Int) -> Bool,
    ) -> ClosedRange<Int>? {
        let limit = Int((hookLengthInSpaces.upperBound * spacePx).rounded()) + 2
        var found: ClosedRange<Int>?
        for col in [outer, outer - step, outer - 2 * step] {
            var up = top
            while dark(col, up - 1), top - up <= limit {
                up -= 1
            }
            var down = bottom
            while dark(col, down + 1), down - bottom <= limit {
                down += 1
            }
            for (length, rows) in [(Double(top - up), up ... bottom), (Double(down - bottom), top ... down)]
                where hookLengthInSpaces.contains(length / spacePx)
            {
                found = rows
            }
            if found != nil { break }
        }
        return found
    }

    /// An arm and its hook as page-space segments.
    ///
    /// The outer end sits at the hook's middle, half a line's width in from the ink's outer edge, where a vector
    /// page's path puts it. At the ink's edge, `ラストソング`'s drum staff (m83) had a bracket end 0.5 pt past the
    /// vector one, on the next triplet's first note, and the window took that note in place of its own first.
    static func pieces(of arm: Arm, transform: PageTransform, pageIndex: Int) -> [PathSegment] {
        let half = Double(arm.thickness) / 2
        let rightward = arm.outer >= arm.inner
        let outerX = rightward ? Double(arm.outer) + 1 - half : Double(arm.outer) + half
        let innerX = rightward ? Double(arm.inner) : Double(arm.inner) + 1
        // Row `r` covers `r ..< r + 1` of the frame `transform` maps; its middle is half a row down.
        let start = transform.point(x: min(innerX, outerX), y: Double(arm.row) + 0.5)
        let end = transform.point(x: max(innerX, outerX), y: Double(arm.row) + 0.5)
        let hookTop = transform.point(x: outerX, y: Double(arm.hook.lowerBound))
        let hookBottom = transform.point(x: outerX, y: Double(arm.hook.upperBound + 1))
        let width = CGFloat(Double(arm.thickness) * 72 / transform.dpi)
        return [
            PathSegment(
                kind: .horizontal, rect: CGRect(x: start.x, y: start.y, width: end.x - start.x, height: 0),
                lineWidth: width, pageIndex: pageIndex, quad: nil, detectedFromRaster: true,
            ),
            PathSegment(
                kind: .vertical,
                rect: CGRect(
                    x: hookTop.x,
                    y: min(hookTop.y, hookBottom.y),
                    width: 0,
                    height: abs(hookTop.y - hookBottom.y),
                ),
                lineWidth: width, pageIndex: pageIndex, quad: nil, detectedFromRaster: true,
            ),
        ]
    }
}
