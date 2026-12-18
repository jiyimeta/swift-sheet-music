#if SHEET_MUSIC_HAS_APPLE_PLATFORM_TEST_SUPPORT
    import CoreGraphics
    import CoreText
    import Foundation
    import PDFKit
    @testable import SheetMusicCore
    @testable import SheetMusicPDF

    /// Tuplet numbers as label glyphs (docs/omr-classes-2026-12.md).
    ///
    /// MuseScore draws a tuplet's number as TEXT (style `tupletFontFace`, Edwin italic), so the walk hands it over
    /// as a `TextGlyph` and no codepoint names it. The importer's own reader decides which digits are tuplet
    /// numbers — `detectTupletMarks` keeps a digit only when a bracket or a beam anchors it — and the label
    /// follows that decision, so a fingering or a measure number is never labeled a tuplet. A digit the reader
    /// misses stays unlabeled ink.
    ///
    /// The box comes from the text font's own outline, the way a music glyph's does, and is nil when the outline
    /// cannot be reached: the glyph is then written with a null `bbox_pt` and counted in `bboxMissing`, never
    /// given a guessed box.
    extension OMRLabelExport {
        /// The tuplet numbers on one page that have a detector class, as glyphs of semantic `.tupletDigit`, each
        /// with the text it came from.
        nonisolated static func tupletDigitGlyphs(
            content: WalkedContent, pageIndex: Int,
        ) -> [(glyph: ClassifiedGlyph, text: TextGlyph)] {
            let staves = PDFImporter.detectStaves(
                paths: content.paths, classified: content.glyphs, pageIndex: pageIndex,
            )
            let pageTexts = content.texts.filter { $0.pageIndex == pageIndex }
            var out: [(glyph: ClassifiedGlyph, text: TextGlyph)] = []
            // A digit between two staves can be claimed by both; the first claim wins.
            var claimed: [CGPoint] = []
            for staff in staves {
                let marks = PDFImporter.detectTupletMarks(
                    texts: pageTexts, paths: content.paths,
                    staffYLines: staff.yLines, xRange: staff.xRange, pageIndex: pageIndex,
                )
                for mark in marks {
                    let semantic = SMuFLSemantic.tupletDigit(mark.actual)
                    guard OMRGlyphVocabulary.detectorTable.contains(where: { $0.semantic == semantic }),
                          !claimed.contains(mark.digitOrigin),
                          let text = pageTexts.first(where: { $0.origin == mark.digitOrigin })
                    else { continue }
                    claimed.append(mark.digitOrigin)
                    let extent = PDFImporter.digitExtent(text)
                    let glyph = ClassifiedGlyph(
                        geometry: GlyphGeometry(
                            origin: text.origin,
                            advance: extent.upperBound - extent.lowerBound,
                            renderedSize: text.renderedSize,
                            pageIndex: pageIndex,
                            fontSize: text.fontSize,
                        ),
                        semantic: semantic,
                    )
                    out.append((glyph, text))
                }
            }
            return out
        }

        /// Text-font outlines, per page and font resource. A MuseScore text font is an Identity-H subset like
        /// the music font, so the CID is the glyph ID (`buildIndex`).
        final class TextOutlineResolver {
            private let document: PDFDocument
            private var resourcesByPage: [Int: Resources] = [:]
            private var emBoxCache: [String: CGRect?] = [:]

            private struct Resources {
                var cmaps: [String: PDFImporter.ToUnicodeCMap] = [:]
                var fonts: [String: PDFImporter.EmbeddedFont] = [:]
                var ctFonts: [String: CTFont] = [:]
                /// Resource → first scalar → lowest CID, built once per resource.
                var cidByScalar: [String: [Unicode.Scalar: UInt32]] = [:]
            }

            init(document: PDFDocument) {
                self.document = document
            }

            /// The ink box of `text`'s one character in page space, or nil when its outline cannot be reached.
            func inkBox(_ text: TextGlyph) -> CGRect? {
                let trimmed = text.text.trimmingCharacters(in: .whitespacesAndNewlines)
                guard trimmed.unicodeScalars.count == 1, let scalar = trimmed.unicodeScalars.first,
                      let em = emBox(pageIndex: text.pageIndex, resource: text.fontName, scalar: scalar)
                else { return nil }
                return OMRLabelExport.inkBBox(
                    outlineAt1000: em, origin: text.origin, renderedSize: text.renderedSize,
                )
            }

            private func emBox(pageIndex: Int, resource: String, scalar: Unicode.Scalar) -> CGRect? {
                let key = "\(pageIndex)|\(resource)|\(scalar.value)"
                if let hit = emBoxCache[key] { return hit }
                var result: CGRect?
                if let found = lookup(pageIndex: pageIndex, resource: resource, scalar: scalar),
                   let path = CTFontCreatePathForGlyph(found.font, CGGlyph(truncatingIfNeeded: found.cid), nil),
                   !path.isEmpty
                {
                    result = path.boundingBoxOfPath
                }
                emBoxCache[key] = result
                return result
            }

            private func lookup(
                pageIndex: Int, resource: String, scalar: Unicode.Scalar,
            ) -> (font: CTFont, cid: UInt32)? {
                var page = resourcesByPage[pageIndex] ?? load(pageIndex)
                defer { resourcesByPage[pageIndex] = page }
                if page.cidByScalar[resource] == nil, let cmap = page.cmaps[resource] {
                    var inverse: [Unicode.Scalar: UInt32] = [:]
                    for cid in UInt32(0) ... 0xFFFF {
                        guard let first = cmap.firstScalar(cid: cid), inverse[first] == nil else { continue }
                        inverse[first] = cid
                    }
                    page.cidByScalar[resource] = inverse
                }
                guard let cid = page.cidByScalar[resource]?[scalar] else { return nil }
                if page.ctFonts[resource] == nil, let program = page.fonts[resource]?.program,
                   let font = makeCTFont(program: program)
                {
                    page.ctFonts[resource] = font
                }
                guard let font = page.ctFonts[resource] else { return nil }
                return (font, cid)
            }

            private func load(_ pageIndex: Int) -> Resources {
                guard let cgPage = document.page(at: pageIndex)?.pageRef else { return Resources() }
                return Resources(
                    cmaps: PDFImporter.extractFontCMaps(cgPage: cgPage).cmaps,
                    fonts: PDFImporter.extractEmbeddedFonts(cgPage: cgPage),
                )
            }
        }
    }
#endif
