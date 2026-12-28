#if canImport(CoreGraphics)
    import CoreGraphics
#endif
import Foundation

extension PDFImporter {
    /// Drops the barline candidates that run through a time signature.
    ///
    /// A vector PDF draws a time signature as text, so no path ever runs through one. A scan has no text: the raster
    /// front-end recovers verticals from pixels, and the upright strokes of two stacked digits — a `4` over a `4` —
    /// join into one vertical as tall as the staff, which `barlineCandidates` accepts. It stands in every staff of
    /// the system, so `systemBarlineUnion`'s quorum keeps it, and the opening measure splits in two: the clef and key
    /// signature on one side, the notes on the other, and every later measure one index late (アンパンマンのマーチ,
    /// 6 staves, f1 0.09 with its notes read almost whole). A real barline never passes through a time signature: it
    /// stands before one, with a margin, so the test is the glyph's interior and not its edges.
    static func droppingTimeSignatureStrokes(
        _ staves: [Staff], classified: [ClassifiedGlyph], pageIndex: Int,
    ) -> [Staff] {
        let signatures = classified.filter {
            $0.geometry.pageIndex == pageIndex && isTimeSignature($0.semantic)
        }
        guard !signatures.isEmpty else { return staves }
        return staves.map { staff in
            guard let lo = staff.yLines.min(), let hi = staff.yLines.max(), hi > lo else { return staff }
            let space = (hi - lo) / 4
            let own = signatures.filter {
                $0.geometry.origin.y >= lo - space && $0.geometry.origin.y <= hi + space
            }
            guard !own.isEmpty else { return staff }
            var kept = staff
            kept.barlineCandidates = staff.barlineCandidates.filter { candidate in
                !own.contains { runsThrough(candidate.rect.midX, $0) }
            }
            return kept
        }
    }

    /// The middle 80% of the glyph's advance: wide enough for a digit's upright stroke, narrow enough that a barline
    /// standing just before the signature is never inside it.
    private static func runsThrough(_ x: CGFloat, _ glyph: ClassifiedGlyph) -> Bool {
        let left = glyph.geometry.origin.x
        let width = glyph.geometry.advance
        guard width > 0 else { return false }
        return x > left + width * 0.1 && x < left + width * 0.9
    }

    static func isTimeSignature(_ semantic: SMuFLSemantic) -> Bool {
        switch semantic {
        case .timeSignatureDigit, .timeSignatureCommon, .timeSignatureCutTime: true
        default: false
        }
    }
}
