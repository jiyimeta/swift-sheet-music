/// How the importer read one page of a PDF.
public enum PDFPageReading: Sendable, Hashable {
    /// The vector walker found at least one classified music glyph on the page. Paths and plain text never
    /// count: an outlined engraving, or a scan with an OCR text layer, is not vector music.
    case vectorMusic
    /// The page had no vector music and the raster fallback read music from its image.
    case rasterMusic
    /// The page had no vector music and the raster fallback ran but read nothing.
    case rasterNothing
    /// The page had no vector music and the raster fallback could not read it (no page object, or
    /// rasterization or detection threw).
    case rasterFailed
    /// The page had no vector music and no raster fallback was available (no detector, or an entry point
    /// that never rasterizes).
    case notRasterized
}

/// How many classified glyphs each tier of the classification cascade answered for.
public struct PDFGlyphTierCounts: Sendable, Hashable {
    public var smuflCodepoint: Int
    public var glyphName: Int
    public var outlineShape: Int
    public var unclassified: Int

    public var total: Int {
        smuflCodepoint + glyphName + outlineShape + unclassified
    }

    public init(smuflCodepoint: Int = 0, glyphName: Int = 0, outlineShape: Int = 0, unclassified: Int = 0) {
        self.smuflCodepoint = smuflCodepoint
        self.glyphName = glyphName
        self.outlineShape = outlineShape
        self.unclassified = unclassified
    }
}

/// A structured, observe-only account of one PDF import: what the document looked like and how much of it
/// the importer could read. Filled in through ``PDFImportReportCollector``; collecting it never changes the
/// imported `Score`. `PDFImportReport()` is all zeros and empty.
public struct PDFImportReport: Sendable, Hashable {
    public var pageCount: Int
    /// One reading per page, in page order; `pages.count == pageCount` once the document has been walked.
    public var pages: [PDFPageReading]
    /// The document's `/Producer` attribute, verbatim.
    public var producer: String?
    /// The document's `/Creator` attribute, verbatim.
    public var creator: String?
    public var glyphTiers: PDFGlyphTierCounts
    public var staffMeasures: Int
    public var repairedStaffMeasures: Int
    public var unreconciledStaffMeasures: Int
    public var staves: Int
    public var stavesWithoutClef: Int
    public var unknownMusicGlyphs: Int
    public var droppedTextGlyphs: Int
    public var collapsedVoices: Int
    public var ignoredTimeSignatures: Int
    public var rasterDetections: Int
    public var rasterDetectionScoreSum: Double

    public init() {
        pageCount = 0
        pages = []
        producer = nil
        creator = nil
        glyphTiers = PDFGlyphTierCounts()
        staffMeasures = 0
        repairedStaffMeasures = 0
        unreconciledStaffMeasures = 0
        staves = 0
        stavesWithoutClef = 0
        unknownMusicGlyphs = 0
        droppedTextGlyphs = 0
        collapsedVoices = 0
        ignoredTimeSignatures = 0
        rasterDetections = 0
        rasterDetectionScoreSum = 0
    }
}
