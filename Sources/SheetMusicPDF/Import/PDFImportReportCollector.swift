import Foundation
import SheetMusicCore

/// Receives a ``PDFImportReport`` while a PDF is imported. Set it as `PDFImportOptions.report`, parse, then
/// read ``snapshot()``. The importer only writes to it, never reads it back, so the parsed `Score` is the same
/// with or without one. The report is filled in even when the parse throws.
///
/// A collector belongs to ONE parse: the page readings and the glyph tiers are overwritten by each parse while the
/// counters accumulate, so reusing one gives the last parse's pages next to the sum of every parse's counts. Create a
/// fresh collector per parse.
public final class PDFImportReportCollector: @unchecked Sendable {
    private let lock = NSLock()
    private var report = PDFImportReport()

    public init() {}

    /// A copy of the report as filled in so far.
    public func snapshot() -> PDFImportReport {
        lock.lock()
        defer { lock.unlock() }
        return report
    }

    func update(_ body: (inout PDFImportReport) -> Void) {
        lock.lock()
        defer { lock.unlock() }
        body(&report)
    }
}

extension PDFImporter {
    /// Records what a walk found: the page count, each page's vector-music reading (`.notRasterized` for a page
    /// without a classified glyph until the raster fallback says otherwise), and the document's producer and
    /// creator. Called right after the walk, before anything in `buildScore` can throw.
    static func recordWalk(
        _ report: PDFImportReportCollector?,
        pageCount: Int,
        walked: WalkedContent,
        attributes: [String: Any]?,
    ) {
        guard let report else { return }
        let musicPages = Set(walked.glyphs.map(\.geometry.pageIndex))
        report.update {
            $0.pageCount = pageCount
            $0.pages = (0 ..< pageCount).map { musicPages.contains($0) ? .vectorMusic : .notRasterized }
            $0.producer = attributes?["Producer"] as? String
            $0.creator = attributes?["Creator"] as? String
        }
    }

    /// Records how the raster fallback read page `index`.
    static func recordPageReading(_ report: PDFImportReportCollector?, page index: Int, _ reading: PDFPageReading) {
        report?.update {
            if $0.pages.indices.contains(index) { $0.pages[index] = reading }
        }
    }
}

extension PDFImporter {
    /// Records which classification tier decided each vector glyph `buildScore` received. A glyph with no tier
    /// (a detector glyph) is not counted; text glyphs are not in `glyphs` at all.
    static func recordGlyphTiers(_ report: PDFImportReportCollector?, glyphs: [ClassifiedGlyph]) {
        guard let report else { return }
        var counts = PDFGlyphTierCounts()
        for case let tier? in glyphs.map(\.tier) {
            switch tier {
            case .smuflCodepoint: counts.smuflCodepoint += 1
            case .glyphName: counts.glyphName += 1
            case .outlineShape: counts.outlineShape += 1
            case .unclassified: counts.unclassified += 1
            }
        }
        report.update { $0.glyphTiers = counts }
    }

    /// Records the accepted detections of a raster page the fallback kept.
    static func recordRasterDetections(_ report: PDFImportReportCollector?, count: Int, scoreSum: Double) {
        report?.update {
            $0.rasterDetections += count
            $0.rasterDetectionScoreSum += scoreSum
        }
    }
}

extension PDFImporter {
    /// Records one `scoreStateEvents` pass: a staff that carried music counts, and counts as clefless when no clef
    /// was read for it. The same condition as the clef warning, so the two never disagree.
    static func recordStaff(_ report: PDFImportReportCollector?, sawContent: Bool, sawClef: Bool) {
        guard sawContent else { return }
        report?.update {
            $0.staves += 1
            if !sawClef { $0.stavesWithoutClef += 1 }
        }
    }
}
