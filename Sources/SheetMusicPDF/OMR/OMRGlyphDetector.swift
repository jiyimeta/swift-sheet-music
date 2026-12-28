#if canImport(CoreGraphics)
    import CoreGraphics
#endif
import Foundation
import SheetMusicCore

/// The portable half of the P3d detector: everything except one tile's
/// forward pass.
///
/// normalize → tile → `OMRTileClassifier.run` → decode → merge → map back
/// through the normalization scale and the deskew transform into page points.
struct OMRGlyphDetector: OMRGlyphDetecting {
    /// One classified glyph together with the heatmap score that produced
    /// it — the one number `ClassifiedGlyph` itself does not carry.
    struct ScoredGlyph {
        let glyph: ClassifiedGlyph
        let score: Double
    }

    private let classifier: any OMRTileClassifier
    /// Sees every page's glyphs WITH their scores, after decode + merge and
    /// before they enter `WalkedContent`. A measurement tap only: the
    /// product path passes `nil` and the harness reads a class's confidence
    /// where the importer sees only "present at τ or not". It cannot change
    /// what the detector returns.
    private let observer: (@Sendable (_ pageIndex: Int, _ glyphs: [ScoredGlyph]) -> Void)?
    private var manifest: OMRModelManifest {
        classifier.manifest
    }

    init(
        classifier: any OMRTileClassifier,
        observer: (@Sendable (_ pageIndex: Int, _ glyphs: [ScoredGlyph]) -> Void)? = nil,
    ) throws {
        try classifier.manifest.validate()
        self.classifier = classifier
        self.observer = observer
    }

    func glyphs(
        pageIndex: Int, analysis: RasterPageAnalysis,
        diagnostics: (@Sendable (PDFImportDiagnostic) -> Void)?,
    ) throws -> [ClassifiedGlyph] {
        try scored(pageIndex: pageIndex, analysis: analysis, diagnostics: diagnostics).map(\.glyph)
    }

    func scoredGlyphs(
        pageIndex: Int, analysis: RasterPageAnalysis,
        diagnostics: (@Sendable (PDFImportDiagnostic) -> Void)?,
    ) throws -> [ScoredGlyph]? {
        try scored(pageIndex: pageIndex, analysis: analysis, diagnostics: diagnostics)
    }

    private func scored(
        pageIndex: Int, analysis: RasterPageAnalysis,
        diagnostics: (@Sendable (PDFImportDiagnostic) -> Void)?,
    ) throws -> [ScoredGlyph] {
        // A page with no staff yields no glyphs, exactly as it yields no
        // paths — there is no staff space to normalize against.
        guard analysis.staffSpacingPx > 0, let deskewed = analysis.deskewed else {
            diagnostics?(PDFImportDiagnostic(
                severity: .warning, location: "page \(pageIndex)",
                message: "OMR: no staff detected on this page; no symbols read from it",
            ))
            return []
        }
        // A view, not a normalized bitmap: a continuous-view page normalizes to hundreds of megapixels, and the
        // tiles are all the detector needs of it.
        guard let normalized = OMRPrepNormalize.view(
            deskewed, staffSpacingPx: analysis.staffSpacingPx,
            targetStaffSpacePx: manifest.staffSpacePx,
        ) else {
            diagnostics?(PDFImportDiagnostic(
                severity: .warning, location: "page \(pageIndex)",
                message: "OMR: cannot normalize a staff spacing of "
                    + "\(analysis.staffSpacingPx)px to the model's \(manifest.staffSpacePx)px",
            ))
            return []
        }
        // Clefs are decoded down to the reserve's floor; those under τ wait in `reserve` for `OMRClefReserve`, and
        // everything else — the tap included — sees only what cleared τ, as before.
        let decoded = try tiles(over: normalized, clefFloor: OMRClefReserve.floor)
        let inReserve = decoded.map {
            manifest.classes[$0.classIndex].hasPrefix("clef") && Double($0.score) <= manifest.threshold
        }
        let detections = decoded.indices.filter { !inReserve[$0] }.map { decoded[$0] }
        if detections.isEmpty {
            diagnostics?(PDFImportDiagnostic(
                severity: .warning, location: "page \(pageIndex)",
                message: "OMR: the detector found no symbols at threshold \(manifest.threshold)",
            ))
        }
        let scored = try detections.map {
            try ScoredGlyph(
                glyph: classify($0, pageIndex: pageIndex, analysis: analysis, scale: normalized.scale),
                score: $0.score,
            )
        }
        // The tap sees everything the decode produced, siblings included:
        // that is the measurement. What leaves is one clef per position.
        observer?(pageIndex, scored)
        let radiusPx = manifest.nmsRadiusSp * manifest.staffSpacePx
        let family = detections.map { Self.positionFamily(manifest.classes[$0.classIndex]) }
        let keptIndices = Self.onePerPositionIndices(
            scored, detections: detections, family: family, radiusPx: radiusPx,
        )
        let reserveIndices = decoded.indices.filter { inReserve[$0] }
        let reserve = try reserveIndices.map {
            try ScoredGlyph(
                glyph: classify(decoded[$0], pageIndex: pageIndex, analysis: analysis, scale: normalized.scale),
                score: decoded[$0].score,
            )
        }
        // Every clef the decode produced, at τ or in the reserve, may be the restatement a kept clef hides.
        let clefIndices = detections.indices.filter { family[$0] == .clef }
        let restated = OMRClefRestatement.restate(
            keptIndices.map { scored[$0] }, keptCenters: keptIndices.map { detections[$0].centerPx },
            candidates: clefIndices.map { scored[$0] } + reserve,
            candidateCenters: clefIndices.map { detections[$0].centerPx } + reserveIndices.map { decoded[$0].centerPx },
            radiusPx: radiusPx, staffSpacingPt: analysis.staffSpacingPt,
        )
        // A rest or notehead on a likelier accidental's origin is false (`OMRAccidentalPosition`).
        let kept = OMRAccidentalPosition.keepingAccidentals(restated, staffSpacingPt: analysis.staffSpacingPt)
        // A restatement taken from the reserve is not admitted again: its own origin now occupies its staff.
        return kept + OMRClefReserve.admit(
            reserve, kept: kept.map(\.glyph), paths: analysis.paths, staffSpacingPt: analysis.staffSpacingPt,
        )
    }

    /// A position holds one clef. The decode's NMS is per class, so a clef
    /// and its octave sibling — `clefF` and `clefF8va` on the same cell,
    /// which is how a real render's split confidence comes out — both
    /// survive it when both clear τ, and the importer's `readClef` then
    /// takes whichever the glyph order puts first. It has no score to
    /// prefer one by; this pass does. Highest score first, a clef within
    /// `radiusPx` (the merge's own dedupe radius, in normalized pixels) of
    /// a kept clef is dropped. Non-clef classes pass through untouched, in
    /// their original order.
    ///
    /// A position holds one rest too: on `Uma Thurman`'s dotted-sixteenth run a thirty-second rest also cleared τ as
    /// a sixteenth on the same cell, the extra rest overfilled the measure, and its rests went to a second voice.
    /// Two voices' rests at one x stand two staff spaces or more apart, far outside the radius.
    ///
    /// And one time-signature digit: on `丸の内サディスティック`'s 6/4 a numerator decoded as both 6 and 3 on one
    /// staff and as 6 and 5 on another, and `readTime` took whichever the glyph order put first. A numerator and
    /// its denominator stand two staff spaces apart, and two digits side by side a digit's width.
    static func onePerPosition(
        _ scored: [ScoredGlyph], detections: [OMRDetectorDecode.Detection], family: [PositionFamily?],
        radiusPx: Double,
    ) -> [ScoredGlyph] {
        onePerPositionIndices(scored, detections: detections, family: family, radiusPx: radiusPx).map { scored[$0] }
    }

    /// The indices `onePerPosition` keeps, in their original order.
    static func onePerPositionIndices(
        _ scored: [ScoredGlyph], detections: [OMRDetectorDecode.Detection], family: [PositionFamily?],
        radiusPx: Double,
    ) -> [Int] {
        precondition(scored.count == detections.count && family.count == detections.count)
        var kept: [Int] = [] // indices kept, highest score first
        var dropped = Set<Int>()
        for i in scored.indices.filter({ family[$0] != nil }).sorted(by: { scored[$0].score > scored[$1].score }) {
            let center = detections[i].centerPx
            let shadowed = kept.contains { j in
                family[j] == family[i]
                    && hypot(detections[j].centerPx.x - center.x, detections[j].centerPx.y - center.y) <= radiusPx
            }
            if shadowed { dropped.insert(i) } else { kept.append(i) }
        }
        return scored.indices.filter { !dropped.contains($0) }
    }

    /// The classes of which a position holds one (`onePerPosition`).
    enum PositionFamily { case clef, rest, timeSignature }

    static func positionFamily(_ className: String) -> PositionFamily? {
        if className.hasPrefix("clef") { return .clef }
        if className.hasPrefix("rest") { return .rest }
        if className.hasPrefix("timeSig") { return .timeSignature }
        return nil
    }

    /// Runs every tile of `bitmap` through the classifier and merges the
    /// per-tile detections into one page-space list. Detections come back
    /// from `decode` in the TILE's local pixel space;
    /// `OMRDetectorDecode.merge` translates them to page space.
    ///
    /// Internal rather than private so the unit tests can drive tiling and
    /// head-shape validation without constructing a page analysis.
    func tiles(over bitmap: GrayBitmap) throws -> [OMRDetectorDecode.Detection] {
        try tiles(over: OMRPrepNormalize.View(identity: bitmap))
    }

    /// `clefFloor`, when below τ, decodes the clef classes down to it (`OMRClefReserve`); every other class stays at τ.
    func tiles(
        over bitmap: OMRPrepNormalize.View, clefFloor: Double? = nil,
    ) throws -> [OMRDetectorDecode.Detection] {
        let xs = OMRTiling.origins(extent: bitmap.width, tile: manifest.tile, overlap: manifest.overlap)
        let ys = OMRTiling.origins(extent: bitmap.height, tile: manifest.tile, overlap: manifest.overlap)
        let classThresholds = clefFloor.flatMap { floor -> [Double]? in
            guard floor > 0, floor < manifest.threshold else { return nil }
            return manifest.classes.map { $0.hasPrefix("clef") ? floor : manifest.threshold }
        }
        var perTile: [(origin: CGPoint, detections: [OMRDetectorDecode.Detection])] = []
        for oy in ys {
            for ox in xs {
                let heads = try classifier.run(tile: tile(from: bitmap, originX: ox, originY: oy))
                let channels = heads.heatmap.count / max(1, heads.height * heads.width)
                guard channels == manifest.classes.count else {
                    throw SheetMusicError.malformedScore(ScoreFault(
                        code: "omr.detector",
                        message: "OMR detector: heatmap has \(channels) channels, manifest "
                            + "lists \(manifest.classes.count) classes",
                    ))
                }
                perTile.append((
                    origin: CGPoint(x: ox, y: oy),
                    detections: OMRDetectorDecode.decode(
                        heatmap: heads.heatmap, offset: heads.offset, geom: heads.geom,
                        classes: channels, width: heads.width, height: heads.height,
                        stride: manifest.stride, staffSpacePx: manifest.staffSpacePx,
                        threshold: manifest.threshold, topK: manifest.topK, classThresholds: classThresholds,
                    ),
                ))
            }
        }
        return OMRDetectorDecode.merge(
            perTile, pageWidth: bitmap.width, pageHeight: bitmap.height,
            tile: manifest.tile, overlap: manifest.overlap,
            nmsRadiusPx: manifest.nmsRadiusSp * manifest.staffSpacePx,
        )
    }

    /// One tile as normalized `[Float]`, row-major: `manifest.tile`² pixels,
    /// normalized `(byte / 255 - mean) / std`. Pages narrower/shorter than one
    /// tile are zero-padded on the right/bottom rather than resized, which is
    /// the only case `OMRTiling.origins` lets a tile extend past the bitmap.
    ///
    /// PINNED ARITHMETIC — see the plan's Task 5. The pad is a literal `0.0`
    /// in NORMALIZED space (written first, before the crop loop), and the
    /// normalization is computed in `Double` and narrowed once. Both mirror
    /// `Training/model/dataset.py::_load_tile_image`; a drift in either is a
    /// silent numeric divergence from the trained model.
    private func tile(from bitmap: OMRPrepNormalize.View, originX: Int, originY: Int) -> [Float] {
        let tile = manifest.tile
        var values = [Float](repeating: 0, count: tile * tile)
        let maxX = min(tile, bitmap.width - originX)
        let maxY = min(tile, bitmap.height - originY)
        guard maxX > 0, maxY > 0 else { return values }
        for y in 0 ..< maxY {
            for x in 0 ..< maxX {
                let raw = Double(bitmap[originX + x, originY + y]) / 255.0
                values[y * tile + x] = Float((raw - manifest.mean) / manifest.std)
            }
        }
        return values
    }

    /// Maps one normalized-page-space detection into a `ClassifiedGlyph` in
    /// PDF page points: divide by the normalization scale to reach deskewed
    /// pixels, then `PageTransform.point` to reach page points. `semantic`
    /// returning `nil` here is a programming error `OMRModelManifest.validate`
    /// already excludes at load time, so it throws rather than skipping the
    /// glyph.
    private func classify(
        _ detection: OMRDetectorDecode.Detection, pageIndex: Int,
        analysis: RasterPageAnalysis, scale: Double,
    ) throws -> ClassifiedGlyph {
        let className = manifest.classes[detection.classIndex]
        guard let semantic = OMRGlyphVocabulary.semantic(forClassName: className) else {
            throw SheetMusicError.malformedScore(ScoreFault(
                code: "omr.detector",
                message: "OMR detector: no semantic for class \(className) — "
                    + "validate() should have caught this at load time",
            ))
        }
        return ClassifiedGlyph(
            geometry: Self.geometry(
                of: detection, pageIndex: pageIndex, transform: analysis.transform, scale: scale,
                staffSpacePx: manifest.staffSpacePx,
            ),
            semantic: semantic,
        )
    }

    /// A glyph's `advance` in staff spaces, as the importer reads it.
    ///
    /// The vector walker does not measure a glyph's width: it records half the font's em for every glyph
    /// (`glyphAdvance`, `fontSize * 0.5`), and a SMuFL em is four staff spaces, so the advance is two staff
    /// spaces whatever the glyph. The importer uses it as the staff size and calibrated against it, in advances:
    /// an augmentation dot sits 0.5–1.35 advances right of its notehead (`dotOwnerMaxAdvances`), a staccato
    /// within 0.4 across and 0.32–0.9 above or below.
    ///
    /// The detector's advance is a different length — the ink box's width it was trained on (`prep.Glyph`),
    /// about 1.3 staff spaces for a black notehead. Passed through, it put a dot 1.3–1.9 advances from its
    /// notehead, past the 1.35 ceiling, and on four mscz songs 362 of 715 dots attached to nothing (vector:
    /// 0 of 722) — the dotted eighths read as eighths. So a raster glyph is given the walker's convention, and
    /// the predicted width is not used.
    static let advanceInSpaces = 2.0

    /// One detection's geometry in PDF page points: divide by the normalization scale to reach deskewed pixels,
    /// then `PageTransform.point` to reach page points. The advance is `advanceInSpaces` of the page's staff
    /// space (`staffSpacePx` is the normalized one the detector ran at), never the predicted ink width.
    static func geometry(
        of detection: OMRDetectorDecode.Detection, pageIndex: Int, transform: PageTransform, scale: Double,
        staffSpacePx: Double,
    ) -> GlyphGeometry {
        let deskewedX = Double(detection.originPx.x) / scale
        let deskewedY = Double(detection.originPx.y) / scale
        let perPixel = 72.0 / transform.dpi
        return GlyphGeometry(
            origin: transform.point(x: deskewedX, y: deskewedY),
            advance: CGFloat(advanceInSpaces * staffSpacePx / scale * perPixel),
            renderedSize: CGFloat(Double(detection.renderedSizePx) / scale * perPixel),
            pageIndex: pageIndex,
            fontSize: 0,
        )
    }
}
