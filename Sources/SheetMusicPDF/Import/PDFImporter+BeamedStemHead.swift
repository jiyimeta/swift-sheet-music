#if canImport(CoreGraphics)
    import CoreGraphics
#endif
import Foundation

extension PDFImporter {
    /// How close a notehead must sit to the head end of a RASTER vertical whose OTHER end lies inside a beam, in staff
    /// spaces — twice `stemHeadEndToleranceInSpaces`.
    ///
    /// The 0.5 sp gate is there to refuse an accidental's or a stacked notehead's stroke, which is centred on the note
    /// rather than ending at it. Neither of those ends inside a beam, so a vertical that does is a stem, and the gate's
    /// only job left is to say which notehead it belongs to. On `SHINY_DAYS_long`'s drum staff the stem-up eighths and
    /// sixteenths start 2.0 pt (0.47 sp) from their head in the vector; the raster put one head 2.14 pt from its stem's
    /// end against a 2.13 pt gate, so the second note of a beamed pair lost its stem and read as a quarter, in a dozen
    /// bars (2026-12-24).
    static let beamedStemHeadEndToleranceInSpaces: CGFloat = 1.0

    /// How far past a beam's band a vertical's end may stop and still count as ending in it, in staff spaces.
    static let stemEndInBeamSpatia: CGFloat = 0.25

    /// Whether a notehead at `headY` sits at one end of the raster vertical `stem` — within
    /// `stemHeadEndToleranceInSpaces` of it, or within `beamedStemHeadEndToleranceInSpaces` when the other end lies
    /// in one of `beams`.
    static func rasterHeadSitsAtStemEnd(
        _ headY: CGFloat, stem: PathSegment, beams: [PathSegment], spatium: CGFloat,
    ) -> Bool {
        let toTop = abs(headY - stem.rect.minY)
        let toBottom = abs(headY - stem.rect.maxY)
        if min(toTop, toBottom) <= stemHeadEndToleranceInSpaces * spatium { return true }
        let farEnd = toTop <= toBottom ? stem.rect.maxY : stem.rect.minY
        guard min(toTop, toBottom) <= beamedStemHeadEndToleranceInSpaces * spatium else { return false }
        return endsInBeam(farEnd, x: stem.rect.midX, beams: beams, spatium: spatium)
    }

    /// Whether some beam spanning `x` has a band holding `y`, padded by `stemEndInBeamSpatia`.
    static func endsInBeam(_ y: CGFloat, x: CGFloat, beams: [PathSegment], spatium: CGFloat) -> Bool {
        let pad = stemEndInBeamSpatia * spatium
        return beams.contains { beam in
            guard beam.rect.minX - pad ... beam.rect.maxX + pad ~= x else { return false }
            let band = beamBand(beam, at: x)
            return band.lowerBound - pad ... band.upperBound + pad ~= y
        }
    }
}
