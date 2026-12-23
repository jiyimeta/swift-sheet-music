#if canImport(CoreGraphics)
    import CoreGraphics
#endif
import Foundation
import SheetMusicCore

/// One rasterized page → the `buildScore` inputs for it.
///
/// This is the product path. `OMRHybridFrontEnd` in the tests keeps its
/// bisect modes as substitutions around this call, so there is exactly one
/// implementation and one set of numbers.
enum RasterFrontEnd {
    static func page(
        bitmap: GrayBitmap, pageIndex: Int, detector: any OMRGlyphDetecting,
        diagnostics: (@Sendable (PDFImportDiagnostic) -> Void)?,
    ) throws -> (walked: WalkedContent, pageSize: CGSize, detections: Int, scoreSum: Double) {
        // keepDeskewed: the detector consumes the deskewed grayscale. It is
        // opt-in because a page is ~18MB and holding one per page multiplies a
        // sweep's peak RSS by the page count — so the analysis dies here, with
        // this function's frame.
        let analysis = RasterPage.analyze(bitmap, pageIndex: pageIndex, keepDeskewed: true)
        return try assembledScored(
            analysis: analysis, pageIndex: pageIndex, detector: detector,
            diagnostics: diagnostics,
        )
    }

    /// The assembly step alone, for a caller that already holds the raster
    /// analysis. REQUIRES `analysis.deskewed != nil` (built via
    /// `RasterPage.analyze(_:pageIndex:keepDeskewed: true)`) — throws
    /// otherwise, rather than handing the detector an analysis it will
    /// silently do nothing with.
    ///
    /// The eval harness computes `RasterPageAnalysis` once per page (with
    /// `keepDeskewed: true`) because its bisect modes need it too, and
    /// re-running `RasterPage.analyze` here would pay for a second
    /// classical-CV pass over the same bitmap for no reason — this is the
    /// seam `.full` and `.detectorGlyphs` route through so their numbers
    /// and the product path's stay one computation, not two that happen to
    /// agree today.
    ///
    /// The `deskewed` check exists because `assembled` is `internal`, so
    /// it is reachable by every future caller in this module — not just
    /// `page` above and today's eval harness. `OMRGlyphDetector.glyphs`
    /// returns `[]` with NO inference and, if `diagnostics` is `nil`, no
    /// diagnostic either when handed an analysis without `deskewed` — the
    /// exact "many successful-looking rows, zero notes, no error" failure
    /// a previous task's fix round removed from the harness. Enforcing it
    /// here closes the same hole at the interface, not just at today's one
    /// call site.
    static func assembled(
        analysis: RasterPageAnalysis, pageIndex: Int, detector: any OMRGlyphDetecting,
        diagnostics: (@Sendable (PDFImportDiagnostic) -> Void)?,
    ) throws -> (walked: WalkedContent, pageSize: CGSize) {
        let result = try assembledScored(
            analysis: analysis, pageIndex: pageIndex, detector: detector, diagnostics: diagnostics,
        )
        return (result.walked, result.pageSize)
    }

    /// `assembled`, also returning how many detections were accepted and the sum of their scores.
    static func assembledScored(
        analysis: RasterPageAnalysis, pageIndex: Int, detector: any OMRGlyphDetecting,
        diagnostics: (@Sendable (PDFImportDiagnostic) -> Void)?,
    ) throws -> (walked: WalkedContent, pageSize: CGSize, detections: Int, scoreSum: Double) {
        guard let deskewed = analysis.deskewed else {
            throw SheetMusicError.malformedScore(ScoreFault(
                code: "omr.rasterFrontEnd.missingDeskewed",
                message: "RasterFrontEnd.assembled: analysis for page \(pageIndex) has no "
                    + "deskewed bitmap — build it with "
                    + "RasterPage.analyze(_:pageIndex:keepDeskewed: true), or the detector "
                    + "silently returns no glyphs with no diagnostic",
            ))
        }
        // A detector without scores adds nothing to the report's detection statistics.
        let scored = try detector.scoredGlyphs(
            pageIndex: pageIndex, analysis: analysis, diagnostics: diagnostics,
        )
        let detected = try scored?.map(\.glyph) ?? detector.glyphs(
            pageIndex: pageIndex, analysis: analysis, diagnostics: diagnostics,
        )
        let completed = addingBeamedHeads(detected, paths: analysis.paths, spacing: CGFloat(analysis.staffSpacingPt))
        let glyphs = TrebleClefOctaveCheck.apply(
            completed, bitmap: deskewed, transform: analysis.transform, staffSpacingPt: analysis.staffSpacingPt,
        )
        // No OCR: a raster page carries no title, lyrics or tempo text. The one text it does carry is a tuplet
        // number, which the detector finds as a glyph (see `splittingTupletDigits`). Its only curves are ties.
        let (musicGlyphs, texts) = splittingTupletDigits(glyphs)
        let brackets = RasterTupletBrackets.segments(
            digits: texts, bitmap: deskewed, transform: analysis.transform, staffSpacingPt: analysis.staffSpacingPt,
        )
        let ties = RasterTies.curves(
            glyphs: musicGlyphs, bitmap: deskewed, transform: analysis.transform,
            staffSpacingPt: analysis.staffSpacingPt,
        )
        let walked = WalkedContent(glyphs: musicGlyphs, texts: texts, paths: analysis.paths + brackets, curves: ties)
        return (walked, analysis.pageSizePt, scored?.count ?? 0, scored?.reduce(0) { $0 + $1.score } ?? 0)
    }

    /// A MuseScore tuplet number's em in staff spaces. Its size is staff-relative by default (10pt at the 5pt
    /// staff space, 2.0); the vector pages measured 2.00 (`Problem`), 2.02 (`unlasting`), 1.80 (`どれにしようかな`)
    /// and 1.79 (`koisuruotome`, set to 9pt). `1.9` sits within 6% of each.
    static let tupletDigitEmInSpaces: CGFloat = 1.9

    /// A tuplet number reaches the importer as TEXT on a vector page — MuseScore draws it in a text font — and
    /// `detectTupletMarks` reads it from there. The detector finds it as a `.tupletDigit` glyph, so it is handed
    /// over the same way: as a one-character text at the detected origin, with the em `tupletDigitEmInSpaces` of
    /// the page's staff space.
    ///
    /// The detector's own size for a digit is not used: against the vector page's em it read 6.0 for 7.7
    /// (`Groovynight`), 7.2 for 10.1 (`unlasting`), 6.2 for 9.5 (`Problem`) but 7.1 for 5.9 (`koisuruotome`) —
    /// near 6.5 whatever the digit. Every reader of `renderedSize` scales by it — the number's middle height, its
    /// width and so its centre — so `Problem`'s drum-staff number missed its beam, and dividing out an ink ratio
    /// moved `koisuruotome`'s centre 1pt right, onto the wrong run of a triplet.
    static func splittingTupletDigits(
        _ glyphs: [ClassifiedGlyph],
    ) -> (glyphs: [ClassifiedGlyph], texts: [TextGlyph]) {
        var music: [ClassifiedGlyph] = []
        var texts: [TextGlyph] = []
        for glyph in glyphs {
            guard case let .tupletDigit(digit) = glyph.semantic else {
                music.append(glyph)
                continue
            }
            // The advance is `OMRGlyphDetector.advanceInSpaces` of the page's staff space (see `geometry`).
            let staffSpace = glyph.geometry.advance / CGFloat(OMRGlyphDetector.advanceInSpaces)
            let emSize = tupletDigitEmInSpaces * staffSpace
            texts.append(TextGlyph(
                text: String(digit),
                fontName: "",
                fontSize: emSize,
                renderedSize: emSize,
                origin: glyph.geometry.origin,
                bbox: .zero,
                pageIndex: glyph.geometry.pageIndex,
                detectedFromRaster: true,
            ))
        }
        return (music, texts)
    }
}
