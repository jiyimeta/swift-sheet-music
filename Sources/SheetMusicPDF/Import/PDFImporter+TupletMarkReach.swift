#if canImport(CoreGraphics)
    import CoreGraphics
#endif
import Foundation
import SheetMusicCore

/// TUPLET NUMBERS THE LEVEL-BRACKET AND IN-BAND-BEAM ANCHORS DO NOT REACH (see PDFImporter+TupletMark): a bracket
/// MuseScore sloped to follow its notes, and a bracket or a beam so far outside the staff that its number stands past
/// the band.
/// The brackets are read from vector paths only. A raster page has no bracket at all; its numbers search the beams
/// (`outerBeamWindow`) and then `rasterDigitWindow`.
extension PDFImporter {
    /// How far (in spatia) the line through a sloped bracket's two arm ends may pass from the digit's middle.
    ///
    /// Measured on the drum part `slopedBracketSpan` was written for: its four sloped triplet brackets pass 0.06 sp
    /// from the middle of their "3". `0.75` is headroom over that, and under the 1 sp between two staff lines, so a
    /// pair of unrelated short verticals has to line up with the digit closely to be read.
    static let tupletSlopedArmDigitTolSpatia: CGFloat = 0.75

    /// How far above or below the digit's middle (in spatia) a sloped bracket's hook may reach.
    ///
    /// Without a bound in y the nearest short vertical in x may be another system's hook: on
    /// `score_c7dcbe95223f0315` page index 0 a triplet's left hook at x 407.32 on the staff above stood nearer the
    /// "3" at 411.57 than that number's own hook at 407.23, and the number went unread. Every hook measured on the
    /// scores above touches the height of its digit's middle and ends 0.9–1.7 sp from it; a hook only has to come
    /// within `3` sp, headroom for a steeper bracket.
    static let tupletSlopedHookRiseSpatia: CGFloat = 3

    /// The outer x-span of a SLOPED bracket straddling `digit`, or nil.
    ///
    /// MuseScore slopes a bracket to follow its notes, and a sloped stroke is none of the path kinds the walk keeps,
    /// so `bracketSpan` never sees its arms. Its two hooks are vertical and are kept: a bracket is two short
    /// verticals, one each side of the digit, both hanging down from their arm (a bracket above its notes) or both
    /// standing up from it (one below, `hooksHangDown` false), and the line joining their arm ends passes through
    /// the middle of the digit.
    /// Measured on a drum part (`score_2d0b92adaddd4244`, MuseScore 4 in the MScore face): four of its seventeen
    /// triplet numbers sit on sloped brackets, and none of the four was read before. Vector only: on a raster page
    /// the short verticals include the strokes of glyphs.
    static func slopedBracketSpan(
        digit: TextGlyph, paths: [PathSegment],
        spatium: CGFloat, pageIndex: Int, hooksHangDown: Bool,
    ) -> ClosedRange<CGFloat>? {
        let extent = digitExtent(digit)
        let reach = tupletBracketArmMaxSpatia * spatium
        let middleY = digit.origin.y + tupletDigitInkHeightPerEm * digit.renderedSize / 2
        let rise = tupletSlopedHookRiseSpatia * spatium
        let hooks = paths.filter { p in
            p.kind == .vertical && p.pageIndex == pageIndex && !p.detectedFromRaster
                && p.rect.height >= 0.4 * spatium && p.rect.height <= 2 * spatium
                && p.rect.midX >= extent.lowerBound - reach && p.rect.midX <= extent.upperBound + reach
                && p.rect.maxY >= middleY - rise && p.rect.minY <= middleY + rise
        }
        guard let left = hooks.filter({ $0.rect.midX <= extent.lowerBound + 0.5 })
            .max(by: { $0.rect.midX < $1.rect.midX }),
            let right = hooks.filter({ $0.rect.midX >= extent.upperBound - 0.5 })
                .min(by: { $0.rect.midX < $1.rect.midX })
        else { return nil }
        let lo = left.rect.midX
        let hi = right.rect.midX
        guard hi > lo else { return nil }
        let middleX = (extent.lowerBound + extent.upperBound) / 2
        let fraction = (middleX - lo) / (hi - lo)
        let (leftY, rightY) = hooksHangDown ? (left.rect.maxY, right.rect.maxY) : (left.rect.minY, right.rect.minY)
        let miss = abs(leftY + (rightY - leftY) * fraction - middleY)
        guard miss <= tupletSlopedArmDigitTolSpatia * spatium else { return nil }
        return lo ... hi
    }

    /// How far (in spatia) the middle of a digit beyond the band may sit from the outer edge of the beam it numbers.
    ///
    /// Measured on three MuseScore 4 scores (`score_2d0b92adaddd4244`, `score_c7dcbe95223f0315`,
    /// `score_c982de4e36a27820`): the numbers of 19 beamed tuplets standing beyond a beam that is itself outside the
    /// staff sit 0.86–1.26 sp from that beam's nearer edge. `1.5` is headroom over that; a lyric line, the nearest
    /// other text that stands there, sits further out.
    static let tupletOuterBeamGapSpatia: CGFloat = 1.5

    /// `tupletOuterBeamGapSpatia` for a number read off raster ink, whose detected baseline can stand ~1pt further
    /// out than the text's: `Groovy_night`'s drum-staff "6" sits 1.28 sp from its beam in the vector PDF and 1.51 sp
    /// in the render.
    static let tupletOuterBeamGapRasterSpatia: CGFloat = 1.6

    /// The window of the beam numbered by a digit whose baseline stands BEYOND the band, or nil.
    ///
    /// A beam far from the staff — stems down under low notes, or up over high ones — carries its number further
    /// out still, past `tupletMarkBandSpatia`: measured at 3.8–5.5 sp from the staff on the scores above, where
    /// fourteen beamed triplets and sextuplets went unread. Out there a digit could as well belong to the next staff,
    /// so the beams have to prove they are this staff's: each lies between the staff and the digit with a stem
    /// joining it to the staff, and the outermost stands within `tupletOuterBeamGapSpatia` of the digit. The window
    /// is then the narrowest of them, as in `beamWindow`.
    ///
    /// A digit under the staff that is in the band only by its top edge takes this path too, not `beamWindow`'s:
    /// between two staves that is where the next staff's number stands over its own beam. On a six-part score in
    /// the val corpus a sextuplet's "6" 12pt under one staff and over the next one's beam was read by both, and the
    /// upper staff's triplet bar was re-timed as a sextuplet.
    ///
    /// A raster page's beams and stems take part too: the proof is the same, and a stroke of a glyph neither crosses
    /// the staff nor meets a beam. Without them a raster number beyond the band anchored to nothing — on `Problem`'s
    /// drum staff the "3" under each stems-down triplet stands 5.6 sp below the staff, and every such triplet read as
    /// three sixteenths.
    static func outerBeamWindow(
        digit: TextGlyph, paths: [PathSegment], staffYLines: [CGFloat],
        spatium: CGFloat, pageIndex: Int,
    ) -> ClosedRange<CGFloat>? {
        guard let bottomY = staffYLines.min(), let topY = staffYLines.max() else { return nil }
        let digitX = digitCenterX(digit)
        let middleY = digit.origin.y + tupletDigitInkHeightPerEm * digit.renderedSize / 2
        let above = middleY > topY
        let stems = paths.filter { $0.kind == .vertical && $0.pageIndex == pageIndex }
        let owned: [(span: ClosedRange<CGFloat>, gap: CGFloat)] = paths.compactMap { beam in
            guard beam.kind == .beam, beam.pageIndex == pageIndex,
                  beamMemberSpan(beam).contains(digitX)
            else { return nil }
            let edges = beam.quad.map { [$0.topY(at: digitX), $0.botY(at: digitX)] }
                ?? [beam.rect.minY, beam.rect.maxY]
            let gap = above ? middleY - (edges.max() ?? 0) : (edges.min() ?? 0) - middleY
            guard gap > 0, gap <= tupletBeamDigitYTolSpatia * spatium else { return nil }
            let joined = stems.contains { stem in
                stem.rect.midX >= beam.rect.minX - 0.5 && stem.rect.midX <= beam.rect.maxX + 0.5
                    && stem.rect.minY <= beam.rect.maxY + 0.5 && stem.rect.maxY >= beam.rect.minY - 0.5
                    && stem.rect.minY <= topY && stem.rect.maxY >= bottomY
            }
            return joined ? (beamMemberSpan(beam), gap) : nil
        }
        let reach = digit.detectedFromRaster ? tupletOuterBeamGapRasterSpatia : tupletOuterBeamGapSpatia
        guard let nearest = owned.map(\.gap).min(), nearest <= reach * spatium else { return nil }
        return owned.map(\.span).min { ($0.upperBound - $0.lowerBound) < ($1.upperBound - $1.lowerBound) }
    }

    /// How far (in spatia) short of the middle of a number beyond the band a stem of this staff may end, under the
    /// bracket that number labels.
    ///
    /// Measured on `アンパンマンのマーチ`'s drum staff, where a triplet's bracket stands 5 sp over the staff, clear of
    /// a beamed pair: the stem that stands on the staff ends 2.3 sp short of the number's middle. `3` is headroom
    /// over that, and under the 3.7 sp or more a number beyond the band stands from the staff's outer line, so a bar
    /// line cannot pass for such a stem.
    static let tupletOuterBracketStemReachSpatia: CGFloat = 3

    /// The span of a level bracket whose number stands BEYOND the band, or nil.
    ///
    /// MuseScore stands a bracket clear of the stems and beams under it, so over a beamed group with stems up (or
    /// under one with stems down) it can stand past `tupletMarkBandSpatia`, where its number may sit in the band of
    /// the next staff. The bracket proves it is this staff's twice: its hooks turn toward this staff (`hasHook`),
    /// and a stem standing on this staff ends inside its span within `tupletOuterBracketStemReachSpatia` of the
    /// number. A stem the raster front end traced counts as well: kept out at first, it left `My_Best_Friend`'s drum
    /// sextuplets read through their beam alone on the render, five toms as a quintuplet.
    static func outerBracketSpan(
        digit: TextGlyph, paths: [PathSegment], staffYLines: [CGFloat],
        spatium: CGFloat, pageIndex: Int,
    ) -> ClosedRange<CGFloat>? {
        guard let bottomY = staffYLines.min(), let topY = staffYLines.max() else { return nil }
        let above = digit.origin.y > topY
        guard let span = bracketSpan(
            digit: digit, paths: paths, spatium: spatium, pageIndex: pageIndex, hooksHangDown: above,
        ) else { return nil }
        let middleY = digit.origin.y + tupletDigitInkHeightPerEm * digit.renderedSize / 2
        let reach = tupletOuterBracketStemReachSpatia * spatium
        let reached = paths.contains { stem in
            guard stem.kind == .vertical, stem.pageIndex == pageIndex,
                  span.contains(stem.rect.midX), stem.rect.minY <= topY, stem.rect.maxY >= bottomY
            else { return false }
            let gap = above ? middleY - stem.rect.maxY : stem.rect.minY - middleY
            return gap > 0 && gap <= reach
        }
        return reached ? span : nil
    }

    /// The search window of a number the raster detector found: as far each side of the digit as a bracket arm can
    /// reach, inside the measure cell.
    ///
    /// A raster page carries no bracket — its only horizontal paths are staff lines — so a bracketed tuplet's number
    /// anchors to nothing, or to a beam over only some of its members, whose run cannot scale cleanly. On the clean
    /// raster of `Memory_0914` both read straight: a "3" over two eighth rests and an eighth, and a "3" over an eighth
    /// rest and two beamed eighths. The detector already says the glyph is a tuplet number, so the run is taken the
    /// way a beam's is: the clean run nearest the digit's centre, preferring one as long as the number. What it reads
    /// is kept only where it brings the voice nearer the bar (`applyTupletMarksCheckingBar`).
    static func rasterDigitWindow(
        _ digit: TextGlyph, xRange: ClosedRange<CGFloat>, spatium: CGFloat,
    ) -> ClosedRange<CGFloat> {
        let centre = digitCenterX(digit)
        let reach = tupletBracketArmMaxSpatia * spatium
        let lower = max(xRange.lowerBound, centre - reach)
        return lower ... max(lower, min(xRange.upperBound, centre + reach))
    }
}
