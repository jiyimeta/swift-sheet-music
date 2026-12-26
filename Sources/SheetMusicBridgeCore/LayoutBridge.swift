import SheetMusicCore

// swiftlint:disable file_length
import SheetMusicFoundation
import SheetMusicLayout

#if !canImport(CoreGraphics)
    /// On Android, Foundation's CoreGraphics shims also export `CGPoint`
    /// and `CGFloat`, clashing with SheetMusicLayout's stubs. Anchor to the
    /// Layout definitions so that `LayoutElement` associated values and
    /// `StaffLineGeometry`'s arguments match the parameter types.
    private typealias CGPoint = SheetMusicLayout.CGPoint
    private typealias CGFloat = SheetMusicLayout.CGFloat
#endif

/// Converts a `Score` into a binary draw-program payload for the Android
/// Compose renderer.
///
/// ### Coordinate units
/// `LayoutEngine` works in typographic points (pt). This bridge converts all
/// coordinates to millimetres before encoding so that the Kotlin renderer can
/// work in physical units directly.
///   1 pt = 25.4 / 72 mm ≈ 0.3528 mm
///
/// ### Pagination
/// `LayoutDocument` has no built-in pagination boundary — it is a flat list
/// of `LayoutSystem` values stacked vertically. For Phase 4 (audio-deferred)
/// this bridge emits **one page** containing all systems. The `pageWidthMM`
/// and `pageHeightMM` parameters are used as the page dimensions in the
/// draw-program header and as the `availableWidth` hint to `LayoutEngine`
/// (converted back to pt). Real multi-page pagination is a future task.
///
/// ### Draw commands emitted
/// First the title block — its texts, then its pictures — and each box between systems (`LayoutDocument.frames`, see
/// `LayoutBridge+Frames`) just before the system below it. For each `LayoutSystem` the bridge emits:
/// 1. Each staff's own lines — `StaffLineGeometry.lineCount` of them, which
///    is five only for a standard staff (moveTo + lineTo + stroke triples,
///    one per run: an HBox's room breaks every line in two).
/// 2. Per `LayoutMeasure`: its elements — clef glyphs, time-sig glyphs,
///    note-head glyphs, rest glyphs, and barline strokes. Unknown/unhandled
///    element types fall back to a small `fillRect` placeholder.
public enum LayoutBridge { // swiftlint:disable:this type_body_length
    // MARK: - Unit conversion

    /// Points to millimetres: 1 pt = 25.4 / 72 mm.
    private static let ptToMM = 25.4 / 72.0

    // MARK: - Public API

    /// Lay out `score` and encode the result as a draw-program payload.
    ///
    /// - Parameters:
    ///   - score: The parsed score.
    ///   - pageWidthMM: Viewport / page width in millimetres.
    ///   - pageHeightMM: Viewport / page height in millimetres.
    /// - Returns: Encoded draw program bytes (magic + version + page list).
    public static func compute(
        score: Score,
        pageWidthMM: Double,
        pageHeightMM: Double,
    ) -> Data {
        computeWithDocument(
            score: score,
            pageWidthMM: pageWidthMM,
            pageHeightMM: pageHeightMM,
            options: .verticalDefault,
        ).encoded
    }

    // MARK: - Command builder

    static func buildCommands(
        layout: LayoutDocument,
        tint: (argb: UInt32, ids: Set<ScoreItemID>)? = nil,
        creditTint: (argb: UInt32, field: ScoreInfoWrite.Field)? = nil,
    ) -> [DrawCommand] {
        buildCommandsWithSpans(layout: layout, tint: tint, creditTint: creditTint).commands
    }

    /// `buildCommands`, also returning each system's run of commands (and the title block's) — see `SystemSpan`.
    /// The commands are the same either way.
    ///
    /// `drawsInvisibleElements` `false` leaves out what the layout parked as invisible — the measures'
    /// `invisibleElements`, the system's `invisibleSpanners`, and invisible notes inside visible chords — while every
    /// other mark stays where that layout put it, as Apple's print does
    /// (`ScoreCanvasDrawing.drawSystem(drawsInvisibleElements:)`). `true` (the default) draws them gray; a layout made
    /// without `showsInvisibleElements` parks nothing.
    static func buildCommandsWithSpans( // swiftlint:disable:this function_body_length
        layout: LayoutDocument,
        // Selection re-encode: `nil` (the default) reproduces today's output byte-for-byte — every
        // `tintColor(for:tint:)` lookup below short-circuits to `nil` and no `.setColor` bracket is emitted
        // that wasn't already. Non-nil brackets the draw commands for every `ScoreItemID` in `ids` with
        // `.setColor(argb: argb)` … `.setColor(argb: blackARGB)`. `ids` is expected to already be expanded
        // (see `LayoutBridge+Selection.swift`'s doc comment) — this function does no expansion of its own.
        tint: (argb: UInt32, ids: Set<ScoreItemID>)? = nil,
        // A selected title-block credit (not a `ScoreItemID`, so `tint` cannot name it) and the selection color —
        // apart from `tint` because a credit selection carries no ids. `nil` reproduces the untinted title block
        // byte for byte; see `appendTitleFrame(_:originY:creditTint:into:)`.
        creditTint: (argb: UInt32, field: ScoreInfoWrite.Field)? = nil,
        drawsInvisibleElements: Bool = true,
    ) -> (commands: [DrawCommand], spans: [SystemSpan]) {
        var out: [DrawCommand] = []
        var spans: [SystemSpan] = []
        /// Closes the span that started at `start`: its frame is `frameMM` joined with its commands' bounds.
        func closeSpan(systemIndex: Int?, from start: Int, frameMM: DrawRect) {
            var bounds = DrawCommandBounds()
            for command in out[start...] {
                bounds.add(command)
            }
            spans.append(SystemSpan(
                systemIndex: systemIndex,
                commandRange: start ..< out.count,
                frameMM: bounds.bounds.map { $0.union(frameMM) } ?? frameMM,
            ))
        }
        let metrics = layout.metrics
        let context = MetricsContext(
            sp: Double(metrics.sp),
            glyphSize: Double(metrics.glyphFontSize),
            defaultStemLength: Double(metrics.defaultStemLength),
            stemThickness: Double(metrics.stemThickness),
            lyricsLineThickness: Double(metrics.lyricsLineThickness),
            lyricsScale: Double(metrics.lyricsScale),
        )
        let staffLineThickness = Double(metrics.staffLineThickness)

        // ── 0. Title block ──────────────────────────────────────────────────
        // The leading `<VBox>` (title / subtitle / composer / lyricist) sits at
        // y = 0 … `titleFrame.height`; the systems below were already shifted
        // down by that height. Mirrors the Apple `TitleFrameView`.
        if let titleFrame = layout.titleFrame {
            let start = out.count
            appendTitleFrame(titleFrame, creditTint: creditTint, into: &out)
            // Its pictures, in document coordinates, inside its span after its texts.
            appendImages(layout.titleImages, originY: 0, into: &out)
            closeSpan(systemIndex: nil, from: start, frameMM: DrawRect(
                x: 0, y: 0, width: Double(layout.size.width) * ptToMM, height: Double(titleFrame.height) * ptToMM,
            ))
        }

        // The boxes between systems, top to bottom: each just before the first system below it (those after the last
        // system at the end), in a span of its own, so a walker of the spans meets the page in order.
        var pendingFrames = layout.frames[...]
        /// Emits, each in its own span, the pending frames whose top is above `limitY` (all of them for nil).
        func emitFrames(above limitY: Double?) {
            while let frame = pendingFrames.first {
                if let limitY, Double(frame.originY) >= limitY { return }
                pendingFrames.removeFirst()
                let start = out.count
                appendFrames([frame], into: &out)
                closeSpan(
                    systemIndex: nil, from: start,
                    frameMM: frameBoxMM(frame, documentWidthPt: Double(layout.size.width)),
                )
            }
        }

        for (systemIndex, system) in layout.systems.enumerated() {
            emitFrames(above: Double(system.origin.y))
            let spanStart = out.count
            let sysOriginX = Double(system.origin.x)
            let sysOriginY = Double(system.origin.y)
            // Clip at the terminal barline on a plain system end, or span
            // through the trailing announcement band when it carries
            // courtesy signatures.
            let endX = BarLineGeometry.staffLineEndX(for: system)
            let showsInvisible = system.showsInvisibleElements && drawsInvisibleElements

            // ── 1. Staff lines ──────────────────────────────────────────────
            // One triple per run: an HBox's room breaks every line in two.
            for (staffIndex, staffOrigin) in system.staffOrigins.enumerated() {
                let runs = BarLineGeometry.staffLineSegments(for: system, startX: staffOrigin.x, staffEndX: endX)
                let oy = Double(staffOrigin.y) + sysOriginY
                let geometry = system.geometry(atFlatIndex: staffIndex)
                for line in 0 ..< geometry.lineCount {
                    let y = oy + Double(
                        geometry.lineY(line, sp: CGFloat(context.sp)),
                    )
                    for run in runs {
                        out.append(.moveTo(
                            x: (Double(run.lowerBound) + sysOriginX) * ptToMM,
                            y: y * ptToMM,
                        ))
                        out.append(.lineTo(
                            x: (Double(run.upperBound) + sysOriginX) * ptToMM,
                            y: y * ptToMM,
                        ))
                        out.append(.stroke(width: staffLineThickness * ptToMM))
                    }
                }
            }

            // ── 2. Measure elements ─────────────────────────────────────────
            for measure in system.measures {
                let mox = Double(measure.origin.x) + sysOriginX
                let moy = Double(measure.origin.y) + sysOriginY

                for element in measure.elements {
                    encodeElement(
                        element,
                        measureOriginX: mox,
                        measureOriginY: moy,
                        metrics: context,
                        showsInvisible: showsInvisible,
                        tint: tint,
                        measureRestsAreBreves: measure.measureRestsAreBreves,
                        into: &out,
                    )
                }

                // Markers (measure numbers, coda / segno, …) and jumps
                // (D.S. / D.C. / Fine, …) live in their own per-measure
                // arrays, not `elements`. The Apple renderer walks them
                // separately (see `ScoreCanvasDrawing.drawSystem`); mirror
                // that so they don't silently vanish on Android.
                for element in measure.markers + measure.jumps {
                    encodeElement(
                        element,
                        measureOriginX: mox,
                        measureOriginY: moy,
                        metrics: context,
                        showsInvisible: showsInvisible,
                        tint: tint,
                        into: &out,
                    )
                }
            }

            // ── 3. System spanners ──────────────────────────────────────────
            // Tie arcs, slurs, hairpins, etc. that attachTies/spanners
            // hang off the system after the per-measure walk. Their
            // origins are in system-local coords, so pass sysOriginX/Y
            // as the "measure" origin and zero-relative element offsets
            // will resolve correctly.
            for element in system.spanners {
                encodeElement(
                    element,
                    measureOriginX: sysOriginX,
                    measureOriginY: sysOriginY,
                    metrics: context,
                    showsInvisible: showsInvisible,
                    tint: tint,
                    into: &out,
                )
            }

            // ── 4. System start: barline + brackets / braces ────────────────
            // The vertical bar joining all staves at the left edge plus each
            // `BracketItem`'s brace / bracket — see `LayoutBridge+Brackets`.
            appendSystemStart(
                for: system,
                sysOriginX: sysOriginX,
                sysOriginY: sysOriginY,
                sp: context.sp,
                staffLineThickness: staffLineThickness,
                into: &out,
            )

            // ── 4. Invisible elements (MuseScore "Show Invisible") ──────────
            if drawsInvisibleElements {
                appendInvisibleElements(
                    of: system,
                    systemOriginX: sysOriginX,
                    systemOriginY: sysOriginY,
                    metrics: context,
                    tint: tint,
                    into: &out,
                )
            }

            closeSpan(systemIndex: systemIndex, from: spanStart, frameMM: DrawRect(
                x: sysOriginX * ptToMM,
                y: sysOriginY * ptToMM,
                width: Double(system.size.width) * ptToMM,
                height: Double(system.size.height) * ptToMM,
            ))
        }
        emitFrames(above: nil)
        return (out, spans)
    }

    /// Draw the system's invisible-container elements in MuseScore gray.
    ///
    /// With `showsInvisibleElements` on, the layout engine parks elements
    /// authored `visible == false` in parallel `invisibleElements` /
    /// `invisibleSpanners` containers instead of dropping them. Mirror the
    /// Apple renderers (`ScoreCanvas` / `ScoreLayerBuilder`): draw them in
    /// MuseScore's `invisibleColor()` = #808080 (50 % black on white), then
    /// restore black. The DrawProgram has no group-opacity opcode, so the
    /// gray is applied via `setColor` around the whole invisible pass.
    /// No-op when the system has nothing parked as invisible.
    private static func appendInvisibleElements(
        of system: LayoutSystem,
        systemOriginX sysOriginX: Double,
        systemOriginY sysOriginY: Double,
        metrics context: MetricsContext,
        tint: (argb: UInt32, ids: Set<ScoreItemID>)?,
        into out: inout [DrawCommand],
    ) {
        let hasInvisible = system.measures.contains { !$0.invisibleElements.isEmpty }
            || !system.invisibleSpanners.isEmpty
        guard hasInvisible else { return }
        out.append(.setColor(argb: invisibleARGB))
        for measure in system.measures where !measure.invisibleElements.isEmpty {
            let mox = Double(measure.origin.x) + sysOriginX
            let moy = Double(measure.origin.y) + sysOriginY
            for element in measure.invisibleElements {
                encodeElement(
                    element,
                    measureOriginX: mox,
                    measureOriginY: moy,
                    metrics: context,
                    showsInvisible: true,
                    tint: tint,
                    ambientArgb: invisibleARGB,
                    measureRestsAreBreves: measure.measureRestsAreBreves,
                    into: &out,
                )
            }
        }
        for element in system.invisibleSpanners {
            encodeElement(
                element,
                measureOriginX: sysOriginX,
                measureOriginY: sysOriginY,
                metrics: context,
                showsInvisible: true,
                tint: tint,
                ambientArgb: invisibleARGB,
                into: &out,
            )
        }
        out.append(.setColor(argb: blackARGB))
    }

    /// MuseScore `invisibleColor()` = #808080 — 50 % black on white. Opaque
    /// gray ARGB (0xAARRGGBB) for the `setColor` opcode, used to draw
    /// elements parked in the invisible containers and per-note-invisible
    /// noteheads when the "Show Invisible" toggle is on.
    static let invisibleARGB: UInt32 = 0xFF80_8080
    /// Plain opaque black — the default paint, re-asserted after a colored
    /// or invisible run so subsequent commands paint normally.
    static let blackARGB: UInt32 = 0xFF00_0000

    /// Scalar metrics passed down to per-element encoders so they don't
    /// each re-derive sp / glyph size / stem geometry from `StaffMetrics`.
    struct MetricsContext {
        let sp: Double
        let glyphSize: Double
        let defaultStemLength: Double
        let stemThickness: Double
        let lyricsLineThickness: Double
        /// `StaffMetrics.lyricsScale` of the document being encoded.
        var lyricsScale: Double = 1
    }

    // MARK: - Per-element encoder

    // swiftlint:disable:next cyclomatic_complexity function_body_length
    private static func encodeElement(
        _ element: LayoutElement,
        measureOriginX mox: Double,
        measureOriginY moy: Double,
        metrics ctx: MetricsContext,
        // When true, a chord's per-note-invisible noteheads are drawn grayed
        // (the caller has already set the ambient color for the invisible
        // pass); when false they are dropped. Only chord/graceChord consult it.
        showsInvisible: Bool,
        // Selection re-encode — see `buildCommands(layout:tint:)`'s doc comment. Threaded down so
        // chord/graceChord/rest/tupletLabel can bracket their own draw commands with `.setColor`.
        tint: (argb: UInt32, ids: Set<ScoreItemID>)?,
        // The color in force around this element, restored after a selected mark's tint: black, or the invisible
        // pass's gray so a tinted invisible mark does not turn the rest of that pass black.
        ambientArgb: UInt32 = LayoutBridge.blackARGB,
        // The enclosing measure's `LayoutMeasure.measureRestsAreBreves`; only a full-measure rest consults it.
        measureRestsAreBreves: Bool = false,
        into out: inout [DrawCommand],
    ) {
        let sp = ctx.sp
        let glyphSize = ctx.glyphSize
        // A selected clef or engraved element takes the selection color, the way Apple's renderer attaches an
        // element's ink to `elementItemID` and a clef's to `.clef(anchor)` — one predicate for what a click selects
        // and what a selection tints. Notes, rests and tuplets bracket their own commands below.
        // A selected text (`textItemID`) takes the same bracket; its author color is suppressed below.
        let markArgb = selectionTintColor(for: element, tint: tint)
        if let markArgb { out.append(.setColor(argb: markArgb)) }
        defer { if markArgb != nil { out.append(.setColor(argb: ambientArgb)) } }
        switch element {
        case let .clef(rawType, origin, _, mag):
            let (codepoint, yOffsetSp) = ClefGlyph.glyph(
                for: NotatedClef(rawType: rawType),
            )
            // `mag` scales the glyph about its reference line, which stays the staff's.
            emitCenterAnchoredGlyph(
                codepoint: codepoint,
                cxPt: mox + Double(origin.x),
                cyPt: moy + Double(origin.y) + Double(yOffsetSp) * sp,
                sizePt: glyphSize * Double(mag),
                into: &out,
            )

        case let .timeSignature(numerator, denominator, symbol, origin, _):
            encodeTimeSignature(
                numerator: numerator,
                denominator: denominator,
                symbol: symbol,
                originX: mox + Double(origin.x),
                originY: moy + Double(origin.y),
                sp: sp,
                glyphSize: glyphSize,
                into: &out,
            )

        case let .keySignature(sharps, flats, clef, naturals, origin, _):
            encodeKeySignature(
                sharps: sharps,
                flats: flats,
                clef: clef,
                naturals: naturals,
                originX: mox + Double(origin.x),
                originY: moy + Double(origin.y),
                sp: sp,
                glyphSize: glyphSize,
                into: &out,
            )

        case let .chord(
            notes, duration, stem, stemOrigin, _, _, isBeamed, _, stemExtension, _, mag,
        ):
            encodeChord(
                notes: notes, duration: duration, stem: stem,
                stemOriginY: Double(stemOrigin.y),
                isBeamed: isBeamed, stemExtension: Double(stemExtension),
                mag: Double(mag),
                measureOriginX: mox, measureOriginY: moy,
                metrics: ctx, showsInvisible: showsInvisible, tint: tint, ambientArgb: ambientArgb, into: &out,
            )

        case let .graceChord(notes, duration, stem, stemOrigin, _, hasSlash, mag, _):
            encodeChord(
                notes: notes, duration: duration, stem: stem,
                stemOriginY: Double(stemOrigin.y),
                isBeamed: false, stemExtension: 0,
                mag: Double(mag),
                measureOriginX: mox, measureOriginY: moy,
                metrics: ctx, showsInvisible: showsInvisible, tint: tint, ambientArgb: ambientArgb, into: &out,
            )
            // Acciaccatura slash across the (reduced) grace stem.
            if hasSlash {
                emitGraceSlash(
                    notes: notes, stem: stem, mag: Double(mag),
                    measureOriginX: mox, measureOriginY: moy,
                    metrics: ctx, into: &out,
                )
            }

        case let .rest(duration, origin, _, restID, hasLegerLine):
            // Split base duration + dot count, mirroring `encodeChord` and
            // iOS `ScoreCanvas`. `RestGlyph.codepoint` only understands base
            // durations; passing a dotted `.fraction(...)` straight through
            // falls back to a 64th rest. Render the base glyph, then emit the
            // augmentation dots separately. iOS uses `onStaffLine: true` for
            // all rest dots, so match that.
            let (baseDur, dotCount) = DurationInterpretation.split(duration)
            // Selection tint brackets the rest glyph only, never its augmentation dots — mirrors Apple's
            // `drawRest` (`ScoreLayerBuilder+Notation.swift`), which returns only the glyph layer for
            // `+Element.swift` to `context.attach` to `.rest(rid)`; `drawRest`'s own `drawDots` call is a
            // sibling that attaches nothing, so a selected rest's dots stay at the ambient color on Apple too.
            let restArgb = LayoutBridge.tintColor(for: .rest(restID), tint: tint)
            if let restArgb { out.append(.setColor(argb: restArgb)) }
            emitCenterAnchoredGlyph(
                codepoint: RestGlyph.codepoint(
                    duration: baseDur, hasLegerLine: hasLegerLine, measureRestsAreBreves: measureRestsAreBreves,
                ),
                cxPt: mox + Double(origin.x),
                cyPt: moy + Double(origin.y),
                sizePt: glyphSize,
                into: &out,
            )
            if restArgb != nil { out.append(.setColor(argb: ambientArgb)) }
            if dotCount > 0 {
                emitAugmentationDots(
                    anchorX: mox + Double(origin.x),
                    anchorY: moy + Double(origin.y),
                    count: dotCount,
                    onStaffLine: true,
                    sp: ctx.sp,
                    into: &out,
                )
            }

        case let .barLine(subtype, origin, halfHeightPt, _, _):
            // Barline origin sits at the middle of its own stroke, and
            // the engine hands over the half-height so the span follows
            // the staff's line count (4 sp tall on five lines, 2 sp on
            // three, and 4 sp centered on the line for one). Width =
            // 0.15 sp (the thin-stroke engraving default).
            let halfHeight = Double(halfHeightPt)
            let barCenterXPt = mox + Double(origin.x)
            let barCenterYPt = moy + Double(origin.y)
            let bx = barCenterXPt * ptToMM
            let byMid = barCenterYPt * ptToMM
            let thinWidth = Double(BarLineGeometry.thinThicknessSp)
            let thickWidth = Double(BarLineGeometry.thickThicknessSp)
            let doubleDx = Double(BarLineGeometry.doubleStrokeDxSp)
            let endThickDx = Double(BarLineGeometry.endThickStrokeDxSp)
            let repeatSecondDx = Double(
                BarLineGeometry.repeatSecondStrokeDxSp,
            )
            let repeatDotDx = Double(BarLineGeometry.repeatDotDxSp)
            let repeatDotCodepoint: UInt32 = 0xE044
            // U+E044 has 0.4 sp natural ink at a 4 sp em. Scale its em
            // so the ink matches the 0.3 sp circles Apple draws.
            let repeatDotGlyphSize = sp * 4 * Double(
                BarLineGeometry.repeatDotDiameterSp
                    / BarLineGeometry.bravuraRepeatDotInkSp,
            )
            let strokes: [(dxSp: Double, widthSp: Double)]
            let repeatDots: (dxSp: Double, beforeStrokes: Bool)?
            switch subtype {
            case "double":
                strokes = [(-doubleDx, thinWidth), (doubleDx, thinWidth)]
                repeatDots = nil
            case "end", "final":
                strokes = [(0, thinWidth), (endThickDx, thickWidth)]
                repeatDots = nil
            case "start-repeat":
                strokes = [(0, thickWidth), (repeatSecondDx, thinWidth)]
                repeatDots = (repeatDotDx, false)
            case "end-repeat":
                strokes = [(0, thinWidth), (repeatSecondDx, thickWidth)]
                repeatDots = (-repeatDotDx, true)
            default:
                strokes = [(0, thinWidth)]
                repeatDots = nil
            }

            func repeatDotCommands(dxSp: Double) -> [DrawCommand] {
                var commands: [DrawCommand] = []
                // Geometry names each dot by its visual center, while
                // `.glyph` takes a baseline-leading font origin. Route the
                // centers through the shared anchor conversion at the
                // scaled em size above.
                for dySp in [-0.5, 0.5] {
                    emitCenterAnchoredGlyph(
                        codepoint: repeatDotCodepoint,
                        cxPt: barCenterXPt + dxSp * sp,
                        cyPt: barCenterYPt + dySp * sp,
                        sizePt: repeatDotGlyphSize,
                        into: &commands,
                    )
                }
                return commands
            }

            if let repeatDots, repeatDots.beforeStrokes {
                out.append(contentsOf: repeatDotCommands(
                    dxSp: repeatDots.dxSp,
                ))
            }
            for stroke in strokes {
                let x = bx + stroke.dxSp * sp * ptToMM
                out.append(.moveTo(x: x, y: byMid - halfHeight * ptToMM))
                out.append(.lineTo(x: x, y: byMid + halfHeight * ptToMM))
                out.append(.stroke(
                    width: stroke.widthSp * sp * ptToMM,
                ))
            }
            if let repeatDots, !repeatDots.beforeStrokes {
                out.append(contentsOf: repeatDotCommands(
                    dxSp: repeatDots.dxSp,
                ))
            }

        case let .ledgerLine(from, to, thickness):
            // `LedgerLinePass` owns the geometry (it is the only place
            // that can see the staff's line count), so the bridge just
            // strokes the segment it was handed — the same
            // moveTo / lineTo / stroke triple used for staff lines.
            out.append(.moveTo(
                x: (mox + Double(from.x)) * ptToMM,
                y: (moy + Double(from.y)) * ptToMM,
            ))
            out.append(.lineTo(
                x: (mox + Double(to.x)) * ptToMM,
                y: (moy + Double(to.y)) * ptToMM,
            ))
            out.append(.stroke(width: Double(thickness) * ptToMM))

        case let .beam(fromOrigin, toOrigin, direction, level, color):
            // Apple's `drawBeam` quadrilateral, filled. The bar's inner edge sits the level offset off the stem-tip
            // line (0 for the primary bar; each secondary stacks toward the noteheads) and its outer edge one beam
            // thickness further, both along Y — so a sloped bar keeps vertical ends, which a stroked center line
            // cannot (its end caps tilt with the slope).
            guard level >= 1 else { break }
            let thickness = Double(BeamGeometry.beamThicknessSp) * sp
            let stackSign: Double = direction == .up ? 1 : -1
            let inner = Double(BeamGeometry.levelOffsetDy(
                level: level, stemDirection: direction, sp: CGFloat(sp),
            ))
            let outer = inner + thickness * stackSign
            let fx = (mox + Double(fromOrigin.x)) * ptToMM
            let tx = (mox + Double(toOrigin.x)) * ptToMM
            let fy = moy + Double(fromOrigin.y)
            let ty = moy + Double(toOrigin.y)
            // Beams honor the author beam <color> (matches Apple's
            // BeamRenderer); default ink otherwise.
            let beamARGB = color.flatMap(LayoutBridge.argb(from:))
            if let beamARGB { out.append(.setColor(argb: beamARGB)) }
            out.append(.moveTo(x: fx, y: (fy + inner) * ptToMM))
            out.append(.lineTo(x: tx, y: (ty + inner) * ptToMM))
            out.append(.lineTo(x: tx, y: (ty + outer) * ptToMM))
            out.append(.lineTo(x: fx, y: (fy + outer) * ptToMM))
            out.append(.fillPath)
            if beamARGB != nil {
                out.append(.setColor(argb: ambientArgb))
            }

        case let .textMark(kind, text, origin, richText):
            // Standard dynamics (p, mf, ff, sfz, …) render as bold
            // Bravura SMuFL glyphs, NOT Edwin text — mirrors Apple's
            // `TextMarkRenderer.drawDynamic`. `emitText` alone would
            // emit the literal letters in Edwin (the bug this fixes).
            // Non-symbol / other text marks keep the generic path.
            if case .dynamic = kind {
                if let richText {
                    // A dynamic's own text: its runs, placed as layout typeset them (`LayoutRichText.dynamic`).
                    emitRichText(
                        richText, origin: TextInkPoint(x: mox + Double(origin.x), y: moy + Double(origin.y)),
                        anchor: LayoutRichText.anchor(for: .dynamic), into: &out,
                    )
                } else {
                    emitDynamic(
                        text: text,
                        originX: mox + Double(origin.x),
                        originY: moy + Double(origin.y),
                        sp: sp,
                        into: &out,
                    )
                }
            } else if case let .lyrics(color, _, _, _, properties) = kind {
                // Color and font override as the Apple renderers draw them. The face is not on the wire, so
                // it stays the bundled one; size and bold/italic are.
                let argb = textAuthorArgb(color, markArgb: markArgb)
                if let argb { out.append(.setColor(argb: argb)) }
                if let richText {
                    emitRichText(
                        richText, origin: TextInkPoint(x: mox + Double(origin.x), y: moy + Double(origin.y)),
                        anchor: LayoutRichText.anchor(for: .lyric), into: &out,
                    )
                } else {
                    emitRoleText(
                        text: text, style: .lyricsOdd, properties: properties,
                        originX: mox + Double(origin.x), originY: moy + Double(origin.y),
                        sp: sp, lyricsScale: ctx.lyricsScale, anchor: CGPoint(x: 0.5, y: 0.5), into: &out,
                    )
                }
                if argb != nil { out.append(.setColor(argb: ambientArgb)) }
            } else if case let .tempo(_, color, properties) = kind {
                let argb = color.flatMap(LayoutBridge.argb(from:))
                if let argb { out.append(.setColor(argb: argb)) }
                let tempoMetrics = StaffMetrics(staffSize: CGFloat(sp) * 4)
                emitRichText(
                    richText ?? LayoutRichText.tempoText(text, properties: properties, metrics: tempoMetrics),
                    origin: TextInkPoint(x: mox + Double(origin.x), y: moy + Double(origin.y)),
                    anchor: LayoutRichText.anchor(for: .tempo), into: &out,
                )
                if argb != nil { out.append(.setColor(argb: ambientArgb)) }
            } else {
                emitText(
                    text: text,
                    style: TextRoleStyle.style(for: kind),
                    originX: mox + Double(origin.x),
                    originY: moy + Double(origin.y),
                    sp: sp,
                    into: &out,
                )
            }

        case let .staffText(text, origin, color, style, _, _, properties, _, richText):
            let argb = textAuthorArgb(color, markArgb: markArgb)
            if let argb { out.append(.setColor(argb: argb)) }
            if let richText {
                emitRichText(
                    richText, origin: TextInkPoint(x: mox + Double(origin.x), y: moy + Double(origin.y)),
                    anchor: LayoutRichText.anchor(for: .staffText), into: &out,
                )
            } else {
                emitRoleText(
                    text: text,
                    style: style,
                    properties: properties,
                    originX: mox + Double(origin.x),
                    originY: moy + Double(origin.y),
                    sp: sp,
                    anchor: CGPoint(x: 0, y: 1),
                    into: &out,
                )
            }
            if argb != nil {
                out.append(.setColor(argb: 0xFF00_0000))
            }

        // Fallback for unhandled point-origin cases: tiny placeholder rect.
        case let .note(_, _, _, _, origin, _, _, _):
            placeholderRect(atX: Double(origin.x), atY: Double(origin.y), mox: mox, moy: moy, sp: sp, into: &out)

        case let .fermata(subtype, origin, _):
            emitCenterAnchoredGlyph(
                codepoint: FermataGlyph.codepoint(forSubtype: subtype),
                cxPt: mox + Double(origin.x),
                cyPt: moy + Double(origin.y),
                sizePt: glyphSize,
                into: &out,
            )

        case let .breath(kind, origin, _):
            emitCenterAnchoredGlyph(
                codepoint: BreathGlyph.codepoint(forKind: kind),
                cxPt: mox + Double(origin.x),
                cyPt: moy + Double(origin.y),
                sizePt: glyphSize,
                into: &out,
            )

        case let .marker(kind, _, origin, _, richText, color, _):
            // A marker is its text's runs, a segno or coda included, in its author color.
            if let richText {
                let argb = navigationArgb(color, markArgb: markArgb, ambientArgb: ambientArgb)
                if let argb { out.append(.setColor(argb: argb)) }
                emitRichText(
                    richText, origin: TextInkPoint(x: mox + Double(origin.x), y: moy + Double(origin.y)),
                    anchor: LayoutRichText.anchor(for: .forMarker(kind)), into: &out,
                )
                if argb != nil { out.append(.setColor(argb: ambientArgb)) }
            }

        case let .rehearsalMark(text, origin, frame, color, _, _, properties, richText):
            encodeRehearsalMark(
                text: text,
                originX: mox + Double(origin.x),
                originY: moy + Double(origin.y),
                frame: frame,
                color: markArgb == nil ? color : nil,
                properties: properties,
                rich: richText,
                sp: sp,
                into: &out,
            )

        case let .jump(_, origin, _, richText, color, _):
            if let richText {
                let argb = navigationArgb(color, markArgb: markArgb, ambientArgb: ambientArgb)
                if let argb { out.append(.setColor(argb: argb)) }
                emitRichText(
                    richText, origin: TextInkPoint(x: mox + Double(origin.x), y: moy + Double(origin.y)),
                    anchor: LayoutRichText.anchor(for: .jump), into: &out,
                )
                if argb != nil { out.append(.setColor(argb: ambientArgb)) }
            }

        case let .measureRepeat(count, origin, restID):
            // Tinted with its slot, which selection names as a rest — as Apple's `+Element.swift` attaches it.
            let signArgb = restID.flatMap { LayoutBridge.tintColor(for: .rest($0), tint: tint) }
            if let signArgb { out.append(.setColor(argb: signArgb)) }
            emitCenterAnchoredGlyph(
                codepoint: MeasureRepeatGlyph.codepoint(forCount: count),
                cxPt: mox + Double(origin.x),
                cyPt: moy + Double(origin.y),
                sizePt: glyphSize,
                into: &out,
            )
            // A 2- or 4-bar sign's number, above it — as Apple's `drawMeasureRepeat` draws it.
            if let digit = MeasureRepeatGlyph.numberCodepoint(forCount: count),
               let center = MeasureRepeatGlyph.numberCenter(forCount: count, sp: CGFloat(sp))
            {
                emitCenterAnchoredGlyph(
                    codepoint: digit,
                    cxPt: mox + Double(origin.x + center.x),
                    cyPt: moy + Double(origin.y + center.y),
                    sizePt: glyphSize,
                    into: &out,
                )
            }
            if signArgb != nil { out.append(.setColor(argb: ambientArgb)) }

        case let .multiMeasureRest(count, origin):
            emitMultiMeasureRest(
                count: count,
                cxPt: mox + Double(origin.x),
                cyPt: moy + Double(origin.y),
                sp: sp,
                glyphSize: glyphSize,
                into: &out,
            )

        case let .measureNumber(text, origin):
            encodeNotationText(
                text: text, role: .measureNumber,
                originX: mox + Double(origin.x),
                originY: moy + Double(origin.y),
                sp: sp,
                into: &out,
            )

        case let .staffName(text, origin):
            encodeNotationText(
                text: text, role: .staffName,
                originX: mox + Double(origin.x),
                originY: moy + Double(origin.y),
                sp: sp,
                into: &out,
            )

        case let .articulation(kind, origin, isAbove, _):
            emitCenterAnchoredGlyph(
                codepoint: ArticulationGlyph.codepoint(
                    kind: kind, isAbove: isAbove,
                ),
                cxPt: mox + Double(origin.x),
                cyPt: moy + Double(origin.y),
                sizePt: glyphSize,
                into: &out,
            )

        case let .chordLine(shape, origin, thickness, _):
            encodeChordLine(
                shape: shape,
                originXPt: mox + Double(origin.x),
                originYPt: moy + Double(origin.y),
                thicknessPt: Double(thickness),
                glyphSizePt: glyphSize,
                into: &out,
            )

        case let .tieArc(fromOrigin, toOrigin, above, _):
            encodeTieArc(
                fromX: mox + Double(fromOrigin.x),
                fromY: moy + Double(fromOrigin.y),
                toX: mox + Double(toOrigin.x),
                toY: moy + Double(toOrigin.y),
                above: above,
                sp: sp,
                into: &out,
            )

        case let .lyricsMelisma(fromOrigin, toOrigin, _):
            // Thin horizontal underscore-style rule from the syllable's tail to the end of the last covered note, as
            // thick as Apple draws it (`StaffMetrics.lyricsLineThickness`).
            let fx = (mox + Double(fromOrigin.x)) * ptToMM
            let fy = (moy + Double(fromOrigin.y)) * ptToMM
            let tx = (mox + Double(toOrigin.x)) * ptToMM
            let ty = (moy + Double(toOrigin.y)) * ptToMM
            out.append(.moveTo(x: fx, y: fy))
            out.append(.lineTo(x: tx, y: ty))
            out.append(.stroke(width: ctx.lyricsLineThickness * ptToMM))

        case let .lyricHyphen(fromOrigin, toOrigin, _):
            // Short hyphen between two adjacent syllables. Same thickness as the melisma.
            let fx = (mox + Double(fromOrigin.x)) * ptToMM
            let fy = (moy + Double(fromOrigin.y)) * ptToMM
            let tx = (mox + Double(toOrigin.x)) * ptToMM
            let ty = (moy + Double(toOrigin.y)) * ptToMM
            out.append(.moveTo(x: fx, y: fy))
            out.append(.lineTo(x: tx, y: ty))
            out.append(.stroke(width: ctx.lyricsLineThickness * ptToMM))

        case let .figure(_, figure, color, _):
            // A selected ornament's author color gives way to the tint.
            encodeFigure(
                figure.translated(dx: CGFloat(mox), dy: CGFloat(moy)), color: markArgb == nil ? color : nil, into: &out,
            )

        case let .tupletLabel(fromOrigin, toOrigin, text, hasBracket, isAbove, tid):
            // The whole tuplet marking (number + bracket hooks/segments) is one visual unit under a single
            // `.tuplet(tid)` ID — matches Apple's `ScoreLayerBuilder.drawTuplet`, which attaches every one of
            // those layers to the same ID (see `ScoreLayerBuilder+Misc.swift`'s `drawTuplet`).
            let tupletArgb = tid.flatMap { LayoutBridge.tintColor(for: .tuplet($0), tint: tint) }
            if let tupletArgb { out.append(.setColor(argb: tupletArgb)) }
            encodeTupletBracket(
                fromX: mox + Double(fromOrigin.x),
                fromY: moy + Double(fromOrigin.y),
                toX: mox + Double(toOrigin.x),
                toY: moy + Double(toOrigin.y),
                text: text,
                hasBracket: hasBracket,
                isAbove: isAbove,
                sp: sp,
                into: &out,
            )
            if tupletArgb != nil { out.append(.setColor(argb: ambientArgb)) }

        case let .harmony(lh):
            encodeHarmony(
                harmony: lh,
                measureOriginX: mox, measureOriginY: moy,
                sp: sp,
                ignoreAuthorColor: markArgb != nil,
                into: &out,
            )

        case let .tremoloBars(anchor, barCount, _):
            let shiftedAnchor: TremoloAnchor
            switch anchor {
            case let .single(c):
                shiftedAnchor = .single(center: CGPoint(
                    x: CGFloat(mox) + c.x,
                    y: CGFloat(moy) + c.y,
                ))
            case let .between(left, right):
                shiftedAnchor = .between(
                    leftStemMid: CGPoint(
                        x: CGFloat(mox) + left.x,
                        y: CGFloat(moy) + left.y,
                    ),
                    rightStemMid: CGPoint(
                        x: CGFloat(mox) + right.x,
                        y: CGFloat(moy) + right.y,
                    ),
                )
            }
            let bars = TremoloGeometry.bars(
                anchor: shiftedAnchor, barCount: barCount,
                sp: CGFloat(sp),
            )
            let thickness = Double(
                TremoloGeometry.barThickness(sp: CGFloat(sp)),
            )
            for bar in bars {
                out.append(.moveTo(
                    x: Double(bar.from.x) * ptToMM,
                    y: Double(bar.from.y) * ptToMM,
                ))
                out.append(.lineTo(
                    x: Double(bar.to.x) * ptToMM,
                    y: Double(bar.to.y) * ptToMM,
                ))
                out.append(.stroke(width: thickness * ptToMM))
            }

        case let .glissandoLine(fromOrigin, toOrigin, wavy, text, _):
            encodeGlissandoLine(
                fromX: mox + Double(fromOrigin.x),
                fromY: moy + Double(fromOrigin.y),
                toX: mox + Double(toOrigin.x),
                toY: moy + Double(toOrigin.y),
                wavy: wavy,
                text: text,
                sp: sp,
                into: &out,
            )

        case let .guitarBend(fromOrigin, vertex, toOrigin, slight):
            encodeGuitarBend(
                fromXPt: mox + Double(fromOrigin.x),
                fromYPt: moy + Double(fromOrigin.y),
                vertexXPt: mox + Double(vertex.x),
                vertexYPt: moy + Double(vertex.y),
                toXPt: mox + Double(toOrigin.x),
                toYPt: moy + Double(toOrigin.y),
                slight: slight,
                spPt: sp,
                into: &out,
            )

        case let .legacyBend(shape):
            // The shape carries absolute coords, so the whole thing
            // shifts at once instead of point by point (mirrors the
            // Apple dispatch in `ScoreLayerBuilder+Element`).
            encodeLegacyBend(
                shape: shape.translated(
                    by: CGPoint(x: CGFloat(mox), y: CGFloat(moy)),
                ),
                spPt: sp,
                into: &out,
            )

        case let .spannerSegment(
            kind, fromOrigin, toOrigin, continuesLeft, continuesRight, text, _, richText, lineDetail,
        ):
            encodeSpanner(
                kind: kind,
                fromX: mox + Double(fromOrigin.x),
                fromY: moy + Double(fromOrigin.y),
                toX: mox + Double(toOrigin.x),
                toY: moy + Double(toOrigin.y),
                continuesLeft: continuesLeft,
                continuesRight: continuesRight,
                text: text,
                sp: sp,
                glyphSize: glyphSize,
                richText: richText,
                lineDetail: lineDetail,
                into: &out,
            )

        // Arpeggio — vertical stack of wiggle glyphs to the left of the
        // chord. The SMuFL glyphs are drawn horizontally in the font, so
        // each segment is rotated -90° about its anchor (mirrors
        // `ArpeggioRenderer.drawRotated` / MuseScore's `painter->rotate(-90)`).
        // The `.setRotation` state opcode rotates the canvas about the
        // glyph anchor; emit the glyph, then clear the rotation.
        case let .arpeggioWiggle(top, bottom, subtype, _):
            let segments = ArpeggioGeometry.segments(
                top: CGPoint(x: mox + Double(top.x), y: moy + Double(top.y)),
                bottom: CGPoint(
                    x: mox + Double(bottom.x), y: moy + Double(bottom.y),
                ),
                subtype: subtype,
                sp: CGFloat(sp),
            )
            for segment in segments {
                let pivotX = Double(segment.origin.x) * ptToMM
                let pivotY = Double(segment.origin.y) * ptToMM
                out.append(.setRotation(
                    radians: -Double.pi / 2, pivotX: pivotX, pivotY: pivotY,
                ))
                out.append(.glyph(
                    codepoint: segment.codepoint,
                    x: pivotX,
                    y: pivotY,
                    size: glyphSize * ptToMM,
                    fontId: .smufl,
                ))
                out.append(.setRotation(radians: 0, pivotX: 0, pivotY: 0))
            }
        }
    }
}
