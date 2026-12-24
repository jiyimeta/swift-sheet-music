#if canImport(CoreGraphics)
    import CoreGraphics
#endif
import Foundation
import SheetMusicCore

/// Settles a detected treble clef's octave by the ink where its "8" would be.
///
/// `clefG` and `clefG8vb` are the same glyph but for a small "8" under the tail, and one clef read as the other moves
/// every note of its staff by an octave. The 82-class detector confuses them both ways (real val: `clefG8vb` false
/// positives 4 → 74, `clefG` 123 → 71, from run6 to epoch 7), while the "8" is plain ink at a fixed place below the
/// clef's origin. So the raster front end looks there and keeps the class the ink says.
///
/// The band is in the clef's own staff spaces (`renderedSize / 4`, so a smaller clef change scales with it) below its
/// origin, the G line. Measured on the labelled MuseScore renders of the real val set in Leland, Bravura, Petaluma and
/// MScore (2026-12-19): the "8" covers 2.7–3.6 sp (Petaluma 2.3–3.4) and a plain treble clef's tail ends by 2.7 sp
/// (Petaluma 2.3). Over the 2.9–3.9 sp band, every `clefG8vb` had at least 6% ink and all but one of 2644 `clefG`
/// none; the band below is narrowed to keep a detected origin's error clear of the plain clef's tail.
enum TrebleClefOctaveCheck {
    struct Band {
        var top: Double
        var bottom: Double
        var left: Double
        var right: Double
    }

    static let band = Band(top: 2.85, bottom: 3.45, left: 0.4, right: 2.2)
    /// Ink share of the band above which the "8" is taken to be there.
    static let inkFraction = 0.03

    /// `glyphs` with every `clefG` / `clefG8vb` set to the class the band's ink says; every other glyph unchanged.
    /// `staffSpacingPt` stands in for a clef whose detected size is missing or implausible next to the page's staves.
    static func apply(
        _ glyphs: [ClassifiedGlyph], bitmap: GrayBitmap, transform: PageTransform, staffSpacingPt: Double,
    ) -> [ClassifiedGlyph] {
        guard glyphs.contains(where: { $0.semantic == .clefG || $0.semantic == .clefG8vb }) else { return glyphs }
        let threshold = RasterPage.otsuThreshold(bitmap)
        let peerSizes = fullSizes(glyphs)
        return glyphs.map { glyph in
            guard glyph.semantic == .clefG || glyph.semantic == .clefG8vb else { return glyph }
            let space = clefSpacePt(
                glyph, staffSpacingPt: staffSpacingPt, peerSize: peerSizes[glyph.semantic],
                isChange: isClefChange(glyph, among: glyphs, staffSpacingPt: staffSpacingPt),
            )
            guard space > 0, let share = inkShare(
                below: glyph.geometry.origin, spacePt: space, bitmap: bitmap, transform: transform,
                threshold: threshold,
            ) else { return glyph }
            var settled = glyph
            settled.semantic = share >= inkFraction ? .clefG8vb : .clefG
            return settled
        }
    }

    /// Peer sizes below this share of the page's full-size clefs of the same class mark a cue-size clef change.
    /// MuseScore draws a clef change at 80% (`ラストソング`'s mid-system `clefG8vb`: 31.8 against 39.3–40.0 for the
    /// system-start ones); a full-size `clefG` the detector called `clefG8vb` is about 90% of them, since the "8" makes
    /// the octave clef taller, and shrinking its band would reach into the plain clef's tail.
    static let cueSizeRange = 0.6 ... 0.85

    /// The median detected size of each treble-clef class on the page, for a class with at least three clefs.
    static func fullSizes(_ glyphs: [ClassifiedGlyph]) -> [SMuFLSemantic: Double] {
        var sizes: [SMuFLSemantic: [Double]] = [:]
        for glyph in glyphs where glyph.semantic == .clefG || glyph.semantic == .clefG8vb {
            sizes[glyph.semantic, default: []].append(Double(glyph.geometry.renderedSize))
        }
        return sizes.filter { $0.value.count >= 3 }.mapValues { $0.sorted()[$0.count / 2] }
    }

    /// The clef's staff space in points: its detected size over 4, unless that is missing or more than 30% off the
    /// page's measured spacing, then the page's — scaled down for a cue-size clef change, whose "8" sits higher.
    ///
    /// The raster detector's size is the clef's height (about 7 staff spaces), not its font size, so for its clefs the
    /// first reading never holds and the page's spacing is what is used. Measured against `peerSize`, the median of the
    /// page's clefs of the same class, a clef inside `cueSizeRange` is a clef change drawn small.
    ///
    /// A clef with music before it on its staff (`isChange`) is a clef change, which engravers draw small, so its
    /// space is the cue size's even when its detected size says otherwise: on `大声ダイヤモンド` a mid-system cue
    /// `clefG8vb` came out as tall as the page's full-size plain clefs (35.3 against 35), its "8" lay above the
    /// full-size band, and the octave clef read plain, moving four measures up an octave.
    static func clefSpacePt(
        _ glyph: ClassifiedGlyph, staffSpacingPt: Double, peerSize: Double? = nil, isChange: Bool = false,
    ) -> Double {
        let detected = Double(glyph.geometry.renderedSize) / 4
        guard staffSpacingPt > 0 else { return detected }
        guard detected > 0 else { return staffSpacingPt }
        let ratio = detected / staffSpacingPt
        if ratio >= 0.6, ratio <= 1.3 { return detected }
        let share = peerSize.map { Double(glyph.geometry.renderedSize) / $0 } ?? 0
        if cueSizeRange.contains(share) { return staffSpacingPt * share }
        return isChange ? staffSpacingPt * cueScale : staffSpacingPt
    }

    /// The size MuseScore draws a clef change at, relative to a system-start clef.
    static let cueScale = 0.8

    /// Whether a notehead or rest lies to the clef's left on its own staff — from 2.5 staff spaces below its origin
    /// (the G line) to 4 above, the staff and a ledger line either side — so the clef changes the clef mid-system.
    static func isClefChange(_ clef: ClassifiedGlyph, among glyphs: [ClassifiedGlyph], staffSpacingPt: Double) -> Bool {
        guard staffSpacingPt > 0 else { return false }
        let origin = clef.geometry.origin
        return glyphs.contains { other in
            let isRest = if case .rest = other.semantic { true } else { false }
            guard PDFImporter.isNotehead(other.semantic) || isRest else { return false }
            let dy = Double(other.geometry.origin.y - origin.y) / staffSpacingPt
            return other.geometry.origin.x < origin.x - CGFloat(staffSpacingPt) && dy >= -2.5 && dy <= 4
        }
    }

    /// The share of ink pixels in `band` below `origin` (page points, y up), or nil when the band leaves the page.
    static func inkShare(
        below origin: CGPoint, spacePt: Double, bitmap: GrayBitmap, transform: PageTransform, threshold: UInt8,
    ) -> Double? {
        let perPoint = transform.dpi / 72
        let originX = Double(origin.x) * perPoint
        // PDF y up → raster rows down: a point `k` staff spaces below the origin is `k · space` rows lower.
        let originRow = Double(transform.heightPx) - Double(origin.y) * perPoint
        let spacePx = spacePt * perPoint
        let x0 = Int((originX + band.left * spacePx).rounded())
        let x1 = Int((originX + band.right * spacePx).rounded())
        let y0 = Int((originRow + band.top * spacePx).rounded())
        let y1 = Int((originRow + band.bottom * spacePx).rounded())
        guard x0 >= 0, y0 >= 0, x1 <= bitmap.width, y1 <= bitmap.height, x1 > x0, y1 > y0 else { return nil }
        var ink = 0
        for y in y0 ..< y1 {
            let row = y * bitmap.width
            for x in x0 ..< x1 where bitmap.pixels[row + x] <= threshold {
                ink += 1
            }
        }
        return Double(ink) / Double((x1 - x0) * (y1 - y0))
    }
}
