#if canImport(CoreGraphics)
    import CoreGraphics
#endif
import Foundation

extension PDFImporter {
    /// Whether a RASTER vertical is only a stroke of an accidental the detector found.
    ///
    /// A natural's right stroke runs from well below its line up through its middle, and it sits right beside the
    /// note it marks. On `私らしく生きてみたい` it lay 0.62–0.72 sp right of the natural's origin, 0.2–0.28 sp left of
    /// its notehead's, and ran from about 1.6 sp below the lower head of a third to the upper one: 2.4 sp, a beamed
    /// stem's length, with a head at its end. `isStem` took it, and `stemCost`, which measures from the notehead's
    /// left edge, preferred it to the chord's real up-stem 1.28 sp to the right, so 13 beamed eighths there read as
    /// quarters (2026-12-21). A sharp's right stroke would be the same hazard on a small staff: about 0.4 sp left of
    /// its notehead, it falls inside `stemLegalityLeftSlop`'s 1.5 pt below a 3.75 pt staff space.
    ///
    /// The vector path never sees these strokes — MuseScore draws accidentals as glyphs — so the raster's own
    /// detection is the evidence: a vertical whose x falls inside a detected natural's or sharp's ink box and whose
    /// whole y-span lies within it is that glyph's ink. A real stem cannot pass the test: it sits at a notehead's edge,
    /// right of the box (the natural's head is 0.9 sp from its origin, the box ends at 0.82 sp with its slop), and
    /// it reaches two spaces or more past its outermost head, beyond the box's 1.65 sp either side of the line.
    static func liesWithinAccidental(
        _ path: PathSegment, glyphs: [ClassifiedGlyph], spatium: CGFloat,
    ) -> Bool {
        let x = path.rect.midX
        let slopX = accidentalStrokeSlopXInSpaces * spatium
        let slopY = accidentalStrokeSlopYInSpaces * spatium
        return glyphs.contains { glyph in
            guard let box = accidentalInkBoxInSpaces(glyph.semantic) else { return false }
            let origin = glyph.geometry.origin
            return x >= origin.x + box.minX * spatium - slopX
                && x <= origin.x + box.maxX * spatium + slopX
                && path.rect.minY >= origin.y + box.minY * spatium - slopY
                && path.rect.maxY <= origin.y + box.maxY * spatium + slopY
        }
    }

    /// A natural's or a sharp's ink box around its SMuFL registration point, in staff spaces — the left edge and
    /// the line it sits on, which is what the detector's origin is (`OMRDetectorDecode.Detection.originPx`). Both are
    /// centred on that line to within 0.02 sp, which is what lets this ignore the music font: Bravura's `bBoxSW` /
    /// `bBoxNE` are (0, −1.34) / (0.672, 1.364) and (0, −1.392) / (0.996, 1.4).
    ///
    /// `nil` for every other glyph. A flat's stroke is its left edge, a whole space or more left of its notehead's
    /// origin, which `stemLegalityLeftSlop` already rules out at any staff size; a double sharp has no stroke.
    static func accidentalInkBoxInSpaces(_ semantic: SMuFLSemantic) -> CGRect? {
        switch semantic {
        case .accidentalNatural: CGRect(x: 0, y: -1.34, width: 0.672, height: 2.704)
        case .accidentalSharp: CGRect(x: 0, y: -1.392, width: 0.996, height: 2.792)
        default: nil
        }
    }

    /// How far past its ink box, across, an accidental's stroke may be found, in staff spaces. The natural strokes
    /// measured on `私らしく生きてみたい` sat up to 0.05 sp past the box's right edge.
    static let accidentalStrokeSlopXInSpaces: CGFloat = 0.15

    /// How far past its ink box, up or down, an accidental's stroke may reach, in staff spaces: the raster run
    /// spills past the glyph's outline by a pixel or two at each end, and the detector places the origin to a few
    /// tenths of a point. The strokes measured there ended 0.12 sp inside this slop.
    static let accidentalStrokeSlopYInSpaces: CGFloat = 0.3
}
