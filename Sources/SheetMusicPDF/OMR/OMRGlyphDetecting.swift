import Foundation

/// The seam a raster front-end's symbol classifier fills: one page's raster
/// analysis in, classified glyphs in PDF page points out.
///
/// INTERNAL, and it must stay that way: `RasterPageAnalysis` and
/// `ClassifiedGlyph` are importer internals, and a public protocol mentioning
/// them would drag both into the package's API permanently. The public
/// extension point is `OMRTileClassifier`, whose types this module owns.
protocol OMRGlyphDetecting: Sendable {
    func glyphs(
        pageIndex: Int, analysis: RasterPageAnalysis,
        diagnostics: (@Sendable (PDFImportDiagnostic) -> Void)?,
    ) throws -> [ClassifiedGlyph]

    /// The same glyphs with the score each was accepted at, or `nil` for a detector that has no scores. Only the
    /// import report reads them.
    func scoredGlyphs(
        pageIndex: Int, analysis: RasterPageAnalysis,
        diagnostics: (@Sendable (PDFImportDiagnostic) -> Void)?,
    ) throws -> [OMRGlyphDetector.ScoredGlyph]?
}

extension OMRGlyphDetecting {
    /// A detector with no scores of its own reports none, rather than inventing a value.
    func scoredGlyphs(
        pageIndex _: Int, analysis _: RasterPageAnalysis,
        diagnostics _: (@Sendable (PDFImportDiagnostic) -> Void)?,
    ) throws -> [OMRGlyphDetector.ScoredGlyph]? {
        nil
    }
}
