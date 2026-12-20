import Foundation

/// The raster front-end: page bitmap → the `paths` stream of
/// `WalkedContent`. Caseless enum, mirroring `PDFImporter`'s shape.
enum RasterPage {}

extension RasterPage {
    /// Otsu's global threshold — the grey level maximizing between-class
    /// variance.
    ///
    /// Global rather than local (Sauvola and friends) on purpose: the
    /// input class is engraved print, and the illumination a scanner
    /// introduces is removed by `flattenBackground` before this runs. A
    /// local method here would be a second unmeasured variable solving a
    /// problem the first one already solved.
    static func otsuThreshold(_ bitmap: GrayBitmap) -> UInt8 {
        var histogram = [Double](repeating: 0, count: 256)
        for pixel in bitmap.pixels {
            histogram[Int(pixel)] += 1
        }
        let total = Double(bitmap.pixels.count)
        guard total > 0 else { return 128 }
        var sumAll = 0.0
        for (value, count) in histogram.enumerated() {
            sumAll += Double(value) * count
        }

        var weightBelow = 0.0
        var sumBelow = 0.0
        var bestVariance = 0.0
        var bestLow = 0
        var bestHigh = 0
        for t in 0 ..< 256 {
            weightBelow += histogram[t]
            sumBelow += Double(t) * histogram[t]
            guard weightBelow > 0 else { continue }
            let weightAbove = total - weightBelow
            guard weightAbove > 0 else { break }
            let meanBelow = sumBelow / weightBelow
            let meanAbove = (sumAll - sumBelow) / weightAbove
            let spread = meanBelow - meanAbove
            let variance = weightBelow * weightAbove * spread * spread
            if variance > bestVariance {
                bestVariance = variance
                bestLow = t
                bestHigh = t
            } else if variance == bestVariance, bestVariance > 0 {
                bestHigh = t
            }
        }
        // The MIDPOINT of the maximizing plateau, not its first member.
        // A cleanly printed page is close to two-valued, and then EVERY
        // threshold between the two values scores identically — taking
        // the first would put the threshold hard against the ink, where
        // one grey level of noise is enough to lose a staff line. The
        // plateau midpoint sits between the modes, which is what the
        // criterion means to say.
        //
        // A page with a single grey level has no between-class variance
        // at any split, so the plateau is never entered and this returns
        // 0: nothing is ink, which is the right reading of blank paper.
        return UInt8((bestLow + bestHigh) / 2)
    }

    /// Divide out a coarse background estimate — the per-block paper
    /// level — so that one global threshold stays usable under the
    /// scanner profile's illumination gradient.
    ///
    /// The block maximum is the estimate because paper is the brightest
    /// thing in any block that contains engraving; a mean would be pulled
    /// down by the ink it is supposed to ignore.
    static func flattenBackground(_ bitmap: GrayBitmap, blockPx: Int = 64) -> GrayBitmap {
        let blocksX = max(1, (bitmap.width + blockPx - 1) / blockPx)
        let blocksY = max(1, (bitmap.height + blockPx - 1) / blockPx)
        var background = [Double](repeating: 255, count: blocksX * blocksY)
        for by in 0 ..< blocksY {
            for bx in 0 ..< blocksX {
                var brightest: UInt8 = 0
                for y in by * blockPx ..< min(bitmap.height, (by + 1) * blockPx) {
                    for x in bx * blockPx ..< min(bitmap.width, (bx + 1) * blockPx) {
                        brightest = max(brightest, bitmap[x, y])
                    }
                }
                background[by * blocksX + bx] = Double(max(brightest, 1))
            }
        }
        var out = bitmap
        for y in 0 ..< bitmap.height {
            let by = min(blocksY - 1, y / blockPx)
            for x in 0 ..< bitmap.width {
                let bx = min(blocksX - 1, x / blockPx)
                let level = background[by * blocksX + bx]
                let scaled = Double(bitmap[x, y]) * 255.0 / level
                out[x, y] = UInt8(min(255.0, max(0.0, scaled)))
            }
        }
        return out
    }

    /// Flatten, then threshold. `true` is ink.
    static func binarize(_ bitmap: GrayBitmap) -> InkMask {
        binarizeWithStaffLineInk(bitmap).ink
    }

    /// `binarize`'s mask, and beside it the mask the staff-line pass reads: the same ink plus the pixels of a thin
    /// line the renderer split across two rows.
    ///
    /// A staff line about a pixel and a half thick lands on one row as solid ink when it is centred on that row, and
    /// on two rows as two half-greys when it straddles their boundary — and Otsu's threshold, set between paper and
    /// ink, keeps neither half. The line is then simply absent from the mask, `detectStaves` has four lines where the
    /// staff has five, and the whole staff is lost with everything on it. Measured on the clean raster of
    /// `Uma Thurman` (an A3 page at 218 dpi): 48 of its 174 staves were lost this way, each with exactly one line
    /// missing; on page 0 the lost line at y 371.4 sat on two rows of grey 149 and 179 against a threshold of 141,
    /// while its neighbour 5pt away sat on one row of grey 0.
    ///
    /// So a pixel also counts as staff-line ink when it is at least half as dark as the threshold asks AND it and
    /// its darker vertical neighbour that is not ink together are as dark as one ink pixel — the darkness a split
    /// line keeps — AND neither horizontal neighbour is solid ink. Paper noise does not pair that way, and
    /// anything `binarize` calls ink stays ink, so this only adds. Only the staff-line pass reads it: the verticals,
    /// the beams and the spacing estimate keep the plain mask they were measured on.
    ///
    /// The solid-ink exclusion is what keeps the mask from moving a staff's ends. The grey edge column of a bracket
    /// pairs with itself down its whole height; taken, it carried the lines a pixel further into the bracket, and
    /// `braceCoupling`, which takes a brace only left of the staff's left end, dropped some of a group bracket's
    /// brace-shaped pieces and coupled two single-staff parts into one (`Just The Way You Are_ⅲ`: raster 0.93 → 0.65,
    /// with the glyphs and every staff's position unchanged).
    static func binarizeWithStaffLineInk(_ bitmap: GrayBitmap) -> (ink: InkMask, staffLineInk: InkMask) {
        let flat = flattenBackground(bitmap)
        let threshold = otsuThreshold(flat)
        let reach = 255 - Int(threshold)
        let width = flat.width
        let height = flat.height
        var bits = [Bool](repeating: false, count: flat.pixels.count)
        var lineBits = [Bool](repeating: false, count: flat.pixels.count)
        for y in 0 ..< height {
            for x in 0 ..< width {
                let i = y * width + x
                let darkness = 255 - Int(flat.pixels[i])
                if darkness >= reach {
                    bits[i] = true
                    lineBits[i] = true
                    continue
                }
                guard darkness * 2 >= reach else { continue }
                // A split line is greys between greys. A grey with solid ink beside it is that ink's anti-aliased
                // edge: above or below a stroke it would thicken the stroke, and to the left or right of one — a
                // stem, a barline, a bracket — the column of greys pairs with itself all the way down, so taking it
                // would widen every vertical by a pixel.
                let left = x > 0 ? 255 - Int(flat.pixels[i - 1]) : 0
                let right = x + 1 < width ? 255 - Int(flat.pixels[i + 1]) : 0
                guard left < reach, right < reach else { continue }
                let above = y > 0 ? 255 - Int(flat.pixels[i - width]) : 0
                let below = y + 1 < height ? 255 - Int(flat.pixels[i + width]) : 0
                let partner = max(above < reach ? above : 0, below < reach ? below : 0)
                lineBits[i] = darkness + partner >= reach
            }
        }
        return (
            InkMask(bits: bits, width: width, height: height),
            InkMask(bits: lineBits, width: width, height: height),
        )
    }
}
