#if canImport(CoreGraphics)
    import CoreGraphics
#endif
import Foundation

extension PDFImporter {
    /// How far, in spatia, a stem's beamed end may sit outside a beam's band and still be the end that beam caps.
    static let tipBeamContainSpatia: CGFloat = 0.25
    /// How far, in spatia, past the outer edge of the beam capping a stem a beam's middle may lie and still be one of
    /// that stem's own.
    static let beyondTipBeamSpatia: CGFloat = 0.5

    /// Whether a full `beam` lies out past the beam that caps `stem` — beyond the stem's tip, where none of its own
    /// beams can be: a stem's beams stack from its tip back toward the notehead, so once the tip sits inside one,
    /// everything further out belongs to other stems.
    ///
    /// Level counting otherwise takes any beam within `BeamReach.full` (2 sp) of the beamed end. On `DESIRE2`'s drum
    /// staff the beam group drawn above the hi-hats lies 2 sp past the hi-hat beam; the raster stems came out 1.3pt
    /// longer than their vector twins, which put that beam 9.95pt from the tip, inside the reach, and read the snare
    /// eighth and the hi-hat sixteenths below it one level short (an eighth as a sixteenth, a sixteenth as a 32nd) in
    /// a dozen bars. A stem whose end is measured short caps on no beam, so it keeps the generous reach.
    static func liesBeyondTipBeam(
        _ beam: PathSegment, stem s: StemInfo, fullBeams: [PathSegment], reach: BeamReach, spatium: CGFloat,
    ) -> Bool {
        guard let tip = s.beamedEndY else { return false }
        let sp = spatium > 0 ? spatium : 4
        let outward: CGFloat = tip >= (s.loY + s.hiY) / 2 ? 1 : -1
        let contain = tipBeamContainSpatia * sp
        let capping = fullBeams
            .filter { fullBeamSpans($0, stem: s, reach: reach) }
            .map { beamBand($0, at: s.x) }
            .filter { $0.lowerBound - contain ... $0.upperBound + contain ~= tip }
        guard let outerEdge = outward > 0
            ? capping.map(\.upperBound).max()
            : capping.map(\.lowerBound).min()
        else { return false }
        let band = beamBand(beam, at: s.x)
        let middle = (band.lowerBound + band.upperBound) / 2
        return (middle - outerEdge) * outward > beyondTipBeamSpatia * sp
    }

    /// A beam's vertical band at `x`: the quad's two edges there, or the drawn rect for a beam without one.
    static func beamBand(_ beam: PathSegment, at x: CGFloat) -> ClosedRange<CGFloat> {
        guard let q = beam.quad else { return beam.rect.minY ... beam.rect.maxY }
        let a = q.topY(at: x)
        let b = q.botY(at: x)
        return min(a, b) ... max(a, b)
    }
}
