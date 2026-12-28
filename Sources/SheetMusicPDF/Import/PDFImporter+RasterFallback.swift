import CoreGraphics
import Foundation
import PDFKit
import SheetMusicCore

// The raster fallback's insertion point in the Apple front-end: pages the
// vector walker found no music on are rasterized and read by the OMR
// detector, then merged into the same `WalkedContent` / page-size values
// `buildScore` already consumes.
//
// EXCLUDED from the Android build (see Package.swift) for the same reason as
// `PDFImporter+AppleEntry`: it is driven by PDFKit / CoreGraphics, and
// `PDFPageRasterizer` — a PDF page → pixels — has no Android shape yet.

extension PDFImporter {
    /// The detector this parse should use, or `nil` for "no raster fallback".
    ///
    /// `nil` is the whole contract of the default options: the caller of this
    /// function must not rasterize, must not analyze, and must not walk the
    /// pages a second time when it gets `nil` back.
    static func rasterDetector(for options: PDFImportOptions) throws -> (any OMRGlyphDetecting)? {
        if let injected = options.omrDetector { return injected }
        guard let classifier = options.omrTileClassifier else { return nil }
        return try OMRGlyphDetector(classifier: classifier)
    }

    /// Lowest resolution the fallback will rasterize at: one pixel per point.
    /// Below this a staff line is thinner than a pixel and the classical-CV
    /// stage has nothing to measure.
    static let minimumRenderDPI: Double = 72

    /// `omrRenderDPI` is public, so any `Double` can arrive here, and
    /// `PDFPageRasterizer` clamps its pixel dimensions with `max(1, …)` — a
    /// zero, negative or NaN value would therefore rasterize a 1x1 page whose
    /// only symptom is a downstream "no staff detected on this page". Clamp
    /// once per document and name the value that was rejected.
    static func renderDPI(for options: PDFImportOptions) -> Double {
        guard options.omrRenderDPI.isFinite, options.omrRenderDPI >= minimumRenderDPI else {
            options.diagnostics?(PDFImportDiagnostic(
                severity: .warning, location: "document",
                message: "OMR: omrRenderDPI is \(options.omrRenderDPI), which cannot resolve a "
                    + "staff line; rasterizing at \(minimumRenderDPI) dpi instead",
            ))
            return minimumRenderDPI
        }
        return options.omrRenderDPI
    }

    /// US Letter's short edge in points, the wider of the two papers `omrRenderDPI` is tuned for (A4's is 595).
    static let referenceShortEdgePt: Double = 612

    /// The resolution one page is rasterized at: `base`, unless the page's short edge is wider than Letter's, in which
    /// case that edge gets the pixels Letter's would at `base` and no more.
    ///
    /// An image turned into a PDF often gets a page as large in points as the image is in pixels (`sips`,
    /// `PDFPage(image:)` and many "image to PDF" tools do this), so a 1696 × 2400 px scan of an A4 page arrives as a
    /// 1696 × 2400 pt page. At `base` it would render at 7067 × 10000 px: the image upscaled four times, which adds no
    /// ink and costs time quadratically. Real paper larger than Letter loses resolution in proportion, which leaves its
    /// staff spacing near an ordinary page's at `base`.
    ///
    /// The SHORT edge decides, because a continuous score — MuseScore's continuous view, a scroll — is long on one axis
    /// only. Capped on its long edge, a 21189 × 484 pt single-system page rendered at 12 dpi, 80 px tall, and read as
    /// no staff, though its staves are engraved at ordinary size. A page's short edge spans one system's width or one
    /// system's height, so it scales with the engraving on a paper page, an image-sized page and a scroll alike.
    static func rasterDPI(base: Double, pageSize: CGSize) -> Double {
        let shortEdge = Double(min(pageSize.width, pageSize.height))
        guard shortEdge > referenceShortEdgePt else { return base }
        return base * referenceShortEdgePt / shortEdge
    }

    /// Reads every page the vector walker found no music on.
    ///
    /// "No music" means no classified glyph, NOT no content. A page whose
    /// engraving was outlined into paths — a purchased PDF re-saved through
    /// macOS Preview, a print driver that converts text to outlines — hands
    /// the walker staff lines, stems and filled notehead shapes but not one
    /// glyph, so the vector reading of it is a skeleton of empty measures.
    /// Such a page is read as an image, and the walker's paths and curves on
    /// it are DROPPED rather than merged: they are the same ink in another
    /// frame, and every raster-aware consumer gates on `detectedFromRaster`,
    /// which a surviving vector path would contradict.
    ///
    /// PER PAGE, so a document mixing a typeset title page with scanned music
    /// needs no decision from the caller. NOT containment, though: `buildScore`
    /// derives one document-wide ensemble staff count as a GCD over every
    /// page's staff count, so a raster page that miscounts can push that to
    /// `nil` and drop EVERY page — vector ones included — onto the per-page
    /// heuristic. Exercised by the mixed-document test.
    ///
    /// NON-THROWING BY DESIGN. Every failure below degrades to today's outcome
    /// FOR THAT PAGE — a warning and no content — because the fallback is an
    /// enhancement over pages the importer was going to contribute nothing for.
    /// Propagating one page's rasterization or detection failure would turn
    /// setting `omrTileClassifier` on a 200-page mixed document into a total
    /// parse failure over one page the vector path never read anyway.
    @discardableResult
    static func applyRasterFallback(
        to walked: inout WalkedContent,
        pageSizes: inout [Int: CGSize],
        document: PDFDocument,
        detector: any OMRGlyphDetecting,
        options: PDFImportOptions,
    ) -> Set<Int> {
        var rasterPages: Set<Int> = []
        let dpi = renderDPI(for: options)
        for index in 0 ..< document.pageCount {
            // Music, specifically: neither `texts` nor `paths` are consulted.
            // A scan often carries an invisible OCR text layer, and an
            // outlined engraving is nothing BUT paths; counting either as
            // music would decline exactly the pages this path exists to read.
            let hasMusic = walked.glyphs.contains { $0.geometry.pageIndex == index }
            guard !hasMusic else {
                recordPageReading(options.report, page: index, .vectorMusic)
                continue
            }
            guard let page = document.page(at: index)?.pageRef else {
                recordPageReading(options.report, page: index, .rasterFailed)
                options.diagnostics?(PDFImportDiagnostic(
                    severity: .warning, location: "page \(index)",
                    message: "OMR: this page has no vector music and cannot be rasterized "
                        + "either — PDFKit did not hand back a CGPDFPage for it",
                ))
                continue
            }
            let result: (walked: WalkedContent, pageSize: CGSize, detections: Int, scoreSum: Double)
            do {
                let pageDPI = rasterDPI(base: dpi, pageSize: page.getBoxRect(.mediaBox).size)
                let bitmap = try PDFPageRasterizer.bitmap(page: page, dpi: pageDPI)
                result = try RasterFrontEnd.page(
                    bitmap: bitmap, pageIndex: index, detector: detector,
                    diagnostics: options.diagnostics,
                )
            } catch {
                recordPageReading(options.report, page: index, .rasterFailed)
                // Same shape as the missing-`CGPDFPage` case above: say what
                // was lost, and leave the page as the vector walk left it.
                options.diagnostics?(PDFImportDiagnostic(
                    severity: .warning, location: "page \(index)",
                    message: "OMR: this page has no vector music and could not be read as an "
                        + "image either; nothing was imported from it",
                    context: "\(error)",
                ))
                continue
            }
            guard !result.walked.glyphs.isEmpty || !result.walked.paths.isEmpty else {
                recordPageReading(options.report, page: index, .rasterNothing)
                // Nothing was read. Leave the page exactly as the vector walk
                // left it — in particular its mediaBox page size, which any
                // text the walker DID find on it is measured against.
                // `RasterFrontEnd`/`OMRGlyphDetector` have already said why.
                continue
            }
            rasterPages.insert(index)
            recordPageReading(options.report, page: index, .rasterMusic)
            recordRasterDetections(options.report, count: result.detections, scoreSum: result.scoreSum)
            walked.paths.removeAll { $0.pageIndex == index }
            walked.curves.removeAll { $0.pageIndex == index }
            walked.glyphs += result.walked.glyphs
            walked.paths += result.walked.paths
            walked.curves += result.walked.curves
            // The tuplet numbers the detector found, as text (`RasterFrontEnd.splittingTupletDigits`). Added to, not
            // replacing, whatever text the vector walk found here: a scan's OCR layer stays as it was.
            walked.texts += result.walked.texts
            // The analysis's own frame, never the mediaBox: on a resampled page
            // they differ, and mixing them shifts paths relative to glyphs.
            pageSizes[index] = result.pageSize
        }
        return rasterPages
    }
}
