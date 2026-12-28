#if SHEET_MUSIC_HAS_APPLE_PLATFORM_TEST_SUPPORT
    import CoreGraphics
    import Foundation
    @testable import SheetMusicCore
    @testable import SheetMusicPDF

    /// Codec for `OMRPageLabels` (types in `OMRLabelTypes.swift`): decode,
    /// canonical (deterministic, sorted, round-trip-exact) encode, and the
    /// `WalkedContent` → labels conversion used by the export harness.
    enum OMRLabelSchema {
        static let schemaVersion = 1

        static func decode(_ data: Data) throws -> OMRPageLabels {
            try JSONDecoder().decode(OMRPageLabels.self, from: data)
        }

        /// Canonical bytes: arrays in canonical order (§9), keys sorted,
        /// pretty-printed so dataset diffs are real diffs. Doubles are
        /// shortest-round-trip (JSONEncoder default) — bit-exact on decode.
        static func encodeCanonical(_ labels: OMRPageLabels) throws -> Data {
            let encoder = JSONEncoder()
            encoder.outputFormatting = [.prettyPrinted, .sortedKeys, .withoutEscapingSlashes]
            return try encoder.encode(canonicallySorted(labels))
        }

        /// Genuinely TOTAL order per stream (spec §9): every field of the
        /// element type participates, so two distinct elements never tie —
        /// the codec is self-sufficient for byte-identical re-encoding
        /// (P3c-G1) and never leans on `WalkedContent`'s own build order.
        /// Each comparator is a fixed lexicographic key: the leading
        /// components are the geometric primary order (top-down / y DESC,
        /// then left-right / x ASC, then a natural discriminator such as
        /// `className` or `kind`); any field not already covered by that
        /// primary key is appended, in a fixed field-declaration-ish order,
        /// as a final tie-breaker stage. The primary keys are unchanged
        /// from the original design — only the tie-breaker stages are new.
        static func canonicallySorted(_ labels: OMRPageLabels) -> OMRPageLabels {
            var out = labels
            // NB: Swift synthesizes tuple `<` only up to 6 elements, so a
            // key touching more fields than that is compared in stages:
            // `if primary != primary { return primary < primary }`, then
            // fall through to the next stage.
            out.glyphs.sort { a, b in
                // Primary: originPt (y DESC, x ASC), className.
                let ka = (-a.originPt[1], a.originPt[0], a.className)
                let kb = (-b.originPt[1], b.originPt[0], b.className)
                if ka != kb { return ka < kb }
                // Tie-break 1: bboxPt (nil sorts before any bbox, via count).
                let ba = a.bboxPt ?? []
                let bb = b.bboxPt ?? []
                if ba.count != bb.count { return ba.count < bb.count }
                for (x, y) in zip(ba, bb) where x != y {
                    return x < y
                }
                // Tie-break 2: the remaining scalar fields.
                let ta = (a.advancePt, a.renderedSizePt, a.fontSizePt)
                let tb = (b.advancePt, b.renderedSizePt, b.fontSizePt)
                return ta < tb
            }
            // Already total: kind + all 4 rectPt components + lineWidthPt
            // is every field `Path` has.
            out.paths.sort {
                (-$0.rectPt[1], $0.rectPt[0], $0.kind, $0.rectPt[2], $0.rectPt[3], $0.lineWidthPt)
                    < (-$1.rectPt[1], $1.rectPt[0], $1.kind, $1.rectPt[2], $1.rectPt[3], $1.lineWidthPt)
            }
            out.beams.sort { a, b in
                // Primary: x0, topIntercept DESC, x1, topSlope.
                let ka = (a.x0, -a.topIntercept, a.x1, a.topSlope)
                let kb = (b.x0, -b.topIntercept, b.x1, b.topSlope)
                if ka != kb { return ka < kb }
                // Tie-break 1: rectPt (all 4 components).
                let ra = (a.rectPt[0], a.rectPt[1], a.rectPt[2], a.rectPt[3])
                let rb = (b.rectPt[0], b.rectPt[1], b.rectPt[2], b.rectPt[3])
                if ra != rb { return ra < rb }
                // Tie-break 2: the remaining scalar fields.
                let ta = (a.lineWidthPt, a.botSlope, a.botIntercept)
                let tb = (b.lineWidthPt, b.botSlope, b.botIntercept)
                return ta < tb
            }
            out.curves.sort { a, b in
                // Primary: leftPt (y DESC, x ASC), rightPt (x ASC, y ASC) —
                // already every component of both points.
                let ka = (-a.leftPt[1], a.leftPt[0], a.rightPt[0], a.rightPt[1])
                let kb = (-b.leftPt[1], b.leftPt[0], b.rightPt[0], b.rightPt[1])
                if ka != kb { return ka < kb }
                // Tie-break: bboxPt (all 4 components) — the one field the
                // primary key doesn't already pin down.
                let ba = (a.bboxPt[0], a.bboxPt[1], a.bboxPt[2], a.bboxPt[3])
                let bb = (b.bboxPt[0], b.bboxPt[1], b.bboxPt[2], b.bboxPt[3])
                return ba < bb
            }
            out.texts.sort { a, b in
                // Primary: originPt (y DESC, x ASC), text, fontName.
                let ka = (-a.originPt[1], a.originPt[0], a.text, a.fontName)
                let kb = (-b.originPt[1], b.originPt[0], b.text, b.fontName)
                if ka != kb { return ka < kb }
                // Tie-break: the remaining scalar fields.
                let ta = (a.fontSizeTf, a.renderedSizePt)
                let tb = (b.fontSizeTf, b.renderedSizePt)
                return ta < tb
            }
            return out
        }

        /// Convert one page of a front-end's WalkedContent to labels.
        /// `inkBBox` supplies the detected-ink box per glyph (Task 5's
        /// outline machinery on the export path; `{ _ in nil }` in unit
        /// tests and for reserved classes). Split into per-stream helpers
        /// below to stay under the 60-line function-body lint cap.
        ///
        /// `className` names each glyph's class. The export path passes one that also reads the glyph's codepoint,
        /// which is the only thing that tells a split class (`OMRGlyphVocabulary.splitClassByCodepoint`) from the
        /// older class sharing its semantic.
        static func pageLabels(
            walked: WalkedContent, pageIndex: Int, pageSize: CGSize,
            dpi: Int, imageFile: String,
            inkBBox: (ClassifiedGlyph) -> CGRect?,
            className: (ClassifiedGlyph) -> String = { OMRLabelClassNames.className(for: $0.semantic) },
        ) -> OMRPageLabels {
            let (glyphs, census) = glyphLabels(
                walked.glyphs, pageIndex: pageIndex, inkBBox: inkBBox, className: className,
            )
            let (paths, beams) = pathLabels(walked.paths, pageIndex: pageIndex)
            let curves = curveLabels(walked.curves, pageIndex: pageIndex)
            let texts = textLabels(walked.texts, pageIndex: pageIndex)

            return canonicallySorted(OMRPageLabels(
                schema: schemaVersion,
                page: OMRPageLabels.Page(
                    index: pageIndex,
                    widthPt: Double(pageSize.width),
                    heightPt: Double(pageSize.height),
                ),
                image: OMRPageLabels.Image(
                    file: imageFile, dpi: dpi,
                    labelTransform: [1, 0, 0, 0, 1, 0, 0, 0, 1],
                    sourceSizePx: nil,
                ),
                glyphs: glyphs, paths: paths, beams: beams,
                curves: curves, texts: texts,
                census: OMRPageLabels.Census(
                    glyphsByClass: census,
                    texts: texts.count,
                ),
            ))
        }

        /// Glyph stream + the full-vocabulary census (every detector class
        /// present with a count, zero included).
        private static func glyphLabels(
            _ source: [ClassifiedGlyph], pageIndex: Int,
            inkBBox: (ClassifiedGlyph) -> CGRect?,
            className: (ClassifiedGlyph) -> String,
        ) -> (glyphs: [OMRPageLabels.Glyph], census: [String: Int]) {
            var glyphs: [OMRPageLabels.Glyph] = []
            var census: [String: Int] = [:]
            for name in OMRLabelClassNames.detectorVocabulary {
                census[name] = 0
            }
            for g in source where g.geometry.pageIndex == pageIndex {
                let name = className(g)
                census[name, default: 0] += 1
                let box = inkBBox(g).map {
                    [Double($0.minX), Double($0.minY), Double($0.maxX), Double($0.maxY)]
                }
                glyphs.append(OMRPageLabels.Glyph(
                    className: name,
                    bboxPt: box,
                    originPt: [Double(g.geometry.origin.x), Double(g.geometry.origin.y)],
                    advancePt: Double(g.geometry.advance),
                    renderedSizePt: Double(g.geometry.renderedSize),
                    fontSizePt: Double(g.geometry.fontSize),
                ))
            }
            return (glyphs, census)
        }

        /// Path stream, with `.beam` segments split off into the beam
        /// stream (only when a fitted quad is present; a quad-less beam
        /// stays a plain `.beam`-kind path).
        /// `PathSegment`s → label path / beam records.
        ///
        /// Not `private`: the raster seam harness projects a REAL
        /// front-end's paths through this same conversion so that
        /// `OMRSeamMetrics` compares like with like. Converting a
        /// prediction any other way would make the comparison a test of
        /// two converters rather than of the detector.
        static func pathLabels(
            _ source: [PathSegment], pageIndex: Int,
        ) -> (paths: [OMRPageLabels.Path], beams: [OMRPageLabels.Beam]) {
            var paths: [OMRPageLabels.Path] = []
            var beams: [OMRPageLabels.Beam] = []
            for p in source where p.pageIndex == pageIndex {
                let rect = [
                    Double(p.rect.minX), Double(p.rect.minY),
                    Double(p.rect.maxX), Double(p.rect.maxY),
                ]
                if p.kind == .beam, let q = p.quad {
                    beams.append(OMRPageLabels.Beam(
                        rectPt: rect, lineWidthPt: Double(p.lineWidth),
                        x0: Double(q.xRange.lowerBound), x1: Double(q.xRange.upperBound),
                        topSlope: Double(q.topSlope), topIntercept: Double(q.topIntercept),
                        botSlope: Double(q.botSlope), botIntercept: Double(q.botIntercept),
                    ))
                } else {
                    paths.append(OMRPageLabels.Path(
                        kind: kindName(p.kind), rectPt: rect,
                        lineWidthPt: Double(p.lineWidth),
                    ))
                }
            }
            return (paths, beams)
        }

        private static func curveLabels(
            _ source: [CurveArc], pageIndex: Int,
        ) -> [OMRPageLabels.Curve] {
            source.filter { $0.pageIndex == pageIndex }.map {
                OMRPageLabels.Curve(
                    bboxPt: [
                        Double($0.bbox.minX), Double($0.bbox.minY),
                        Double($0.bbox.maxX), Double($0.bbox.maxY),
                    ],
                    leftPt: [Double($0.leftPoint.x), Double($0.leftPoint.y)],
                    rightPt: [Double($0.rightPoint.x), Double($0.rightPoint.y)],
                )
            }
        }

        private static func textLabels(
            _ source: [TextGlyph], pageIndex: Int,
        ) -> [OMRPageLabels.Text] {
            source.filter { $0.pageIndex == pageIndex }.map {
                OMRPageLabels.Text(
                    text: $0.text, fontName: $0.fontName,
                    fontSizeTf: Double($0.fontSize),
                    renderedSizePt: Double($0.renderedSize),
                    originPt: [Double($0.origin.x), Double($0.origin.y)],
                )
            }
        }

        private static func kindName(_ kind: PathSegment.Kind) -> String {
            switch kind {
            case .horizontal: "horizontal"
            case .vertical: "vertical"
            case .rectangle: "rectangle"
            case .beam: "beam"
            }
        }
    }
#endif
