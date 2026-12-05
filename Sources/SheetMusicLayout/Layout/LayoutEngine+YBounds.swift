#if canImport(CoreGraphics)
    import CoreGraphics
#endif
import SheetMusicCore

extension LayoutEngine {
    /// Compute the y extent (min/max) of every placed element across all
    /// measures of a system. Used to size the system so notes on far
    /// ledger lines, tempo glyphs, dynamics, etc. don't clip.
    /// - Parameter extraElements: system-scoped elements that are not
    ///   held by any measure — the line spanners `buildSystem` lifts
    ///   into `LayoutSystem.spanners` — in the same coordinate space as
    ///   `measures`.
    static func elementYBounds(
        in measures: [LayoutMeasure],
        extraElements: [LayoutElement] = [],
        metrics: StaffMetrics,
    ) -> (min: CGFloat, max: CGFloat) {
        var minY = CGFloat.infinity
        var maxY = -CGFloat.infinity
        // Glyph metrics are anchored at their center; extend by one sp
        // in every direction so the reported bounds cover the rendered
        // pixels, not just the anchor point.
        let glyphPad = metrics.sp
        func accumulate(_ el: LayoutElement) {
            if let rects = TextInkGeometry.rects(for: el, metrics: metrics) {
                for rect in rects {
                    minY = min(minY, rect.minY)
                    maxY = max(maxY, rect.maxY)
                }
                return
            }
            for p in elementYPoints(el, sp: metrics.sp) {
                minY = min(minY, p - glyphPad)
                maxY = max(maxY, p + glyphPad)
            }
        }
        for measure in measures {
            for el in measure.elements + measure.markers + measure.jumps {
                accumulate(el)
            }
        }
        for el in extraElements {
            accumulate(el)
        }
        if !minY.isFinite { minY = 0 }
        if !maxY.isFinite { maxY = 0 }
        return (minY, maxY)
    }

    /// y values contributed by a single LayoutElement.
    ///
    /// Pass `sp` to have `.spannerSegment` contribute its full ink band
    /// instead of just the anchor line. An ottava's label box is 2.5 sp
    /// tall and a text line's 2.2 sp, so the ±1 sp `glyphPad` in
    /// `elementYBounds` under-reserves them; a hairpin (1.4 sp) and a
    /// pedal (1.5 sp) happen to fit inside it. Callers that only want a
    /// representative Y — verse-row bucketing — leave it nil.
    static func elementYPoints(
        _ element: LayoutElement, sp: CGFloat? = nil,
    ) -> [CGFloat] {
        switch element {
        case let .textMark(.tempo, _, p, rich):
            // A tempo's origin is the block's top-left, so its first (and last) baseline stand in for the text, as a
            // staff text's baseline-side origin does — the top would reserve a line of height the text never fills.
            guard let rich else { return [p.y] }
            return [p.y + rich.firstBaseline, p.y + (rich.lineBaselines.last ?? 0)]
        case let .measureRepeat(count, p, _):
            // A 2- or 4-bar sign's number stands above the staff, past the `glyphPad` the sign itself is given.
            guard let sp, let number = MeasureRepeatGlyph.numberRect(forCount: count, sp: sp) else { return [p.y] }
            return [p.y, p.y + number.minY]
        case let .clef(_, p, _, _),
             let .keySignature(_, _, _, _, p, _),
             let .timeSignature(_, _, _, p, _),
             let .barLine(_, p, _, _, _),
             let .textMark(_, _, p, _),
             let .fermata(_, p, _),
             let .breath(_, p, _),
             let .articulation(_, p, _, _),
             let .multiMeasureRest(_, p),
             let .measureNumber(_, p),
             let .staffName(_, p),
             let .rehearsalMark(_, p, _, _, _, _, _, _),
             let .rest(_, p, _, _, _),
             let .note(_, _, _, _, p, _, _, _):
            return [p.y]
        case .marker, .jump:
            return navigationYPoints(element)
        case let .staffText(text, p, _, style, _, _, properties, _, rich):
            return staffTextYPoints(text: text, origin: p, style: style, properties: properties, sp: sp, rich: rich)
        case let .chord(notes, _, _, so, _, _, _, _, _, _, _):
            return notes.map(\.origin.y) + [so.y]
        case let .graceChord(notes, _, _, so, _, _, _, _):
            return notes.map(\.origin.y) + [so.y]
        case let .beam(from, to, _, _, _):
            // fromOrigin, toOrigin, direction, level — only endpoints
            // contribute to the bbox at the primary-beam y; secondary
            // bars stack a fraction of sp away and are accounted for
            // by the generic glyphPad in elementYBounds.
            return [from.y, to.y]
        case .spannerSegment:
            return spannerSegmentYPoints(element, sp: sp)
        case let .tieArc(from, to, _, _),
             let .glissandoLine(from, to, _, _, _),
             let .lyricsMelisma(from, to, _),
             let .lyricHyphen(from, to, _),
             // Never wider than the note it serves — the outermost
             // note's own step already dominates this Y (see
             // `LedgerLinePass`), so folding it in here is harmless.
             let .ledgerLine(from, to, _):
            return [from.y, to.y]
        case let .guitarBend(from, vertex, to, _):
            // The vertex is the extreme point of both shapes — the peak
            // of an angular bend's polyline, and the slight bend's cubic
            // control point (which the curve never reaches, so this
            // over-reserves slightly rather than clipping).
            return [from.y, vertex.y, to.y]
        case let .legacyBend(shape):
            return legacyBendYPoints(shape: shape, sp: sp)
        case let .arpeggioWiggle(top, bot, _, _):
            return [top.y, bot.y]
        case let .chordLine(shape, origin, _, _):
            return chordLineYPoints(shape: shape, origin: origin)
        case let .tremoloBars(anchor, _, _):
            switch anchor {
            case let .single(c): return [c.y]
            case let .between(left, right): return [left.y, right.y]
            }
        case let .tupletLabel(from, to, _, _, _, _):
            return [from.y, to.y]
        case let .figure(_, figure, _, _):
            return figure.ink.isEmpty ? [] : [figure.ink.minY, figure.ink.maxY]
        case let .harmony(lh):
            return [CGFloat(lh.y)]
        }
    }

    /// A marker's or jump's skyline box, top and bottom (`LayoutElementShape.navigationLabelRect(for:)`). Autoplace
    /// lifts them in the per-staff pass-1 buffer and `buildSystem`'s top padding reads these points, so they must reach
    /// the top of what is drawn — a coda stacked over a segno stands several spaces above its anchor. The origin alone
    /// for a mark without runs.
    private static func navigationYPoints(_ element: LayoutElement) -> [CGFloat] {
        if let box = LayoutElementShape.navigationLabelRect(for: element) { return [box.minY, box.maxY] }
        switch element {
        case let .marker(_, _, origin, _, _, _, _), let .jump(_, origin, _, _, _, _): return [origin.y]
        default: return []
        }
    }

    /// Y extent of a staff or system text: its anchor, plus — for a multi-line text — the bottom of its first line.
    ///
    /// The anchor is the bottom of the whole stack (`textPlacementOrigin`), and the stack grows DOWN from the first
    /// line's baseline, so for text above a staff every line after the first sits between the anchor and the staff
    /// while the first line rises above it by the whole stack height. The per-staff skyline in `buildSystem` reads
    /// only these points, and was tuned for a one-line text whose top the anchor alone under-reserves by one line;
    /// reporting the first line's bottom keeps exactly that tuning for every line count. Without it a three-line
    /// text above a lower staff overlapped the upper staff's lyrics and its own below text. A one-line text reports
    /// the anchor twice, so nothing laid out before this changes. Callers that pass no `sp` only want a
    /// representative Y and get the anchor alone.
    private static func staffTextYPoints(
        text: String, origin: CGPoint, style: TextStyleType, properties: TextProperties, sp: CGFloat?,
        rich: LayoutRichText?,
    ) -> [CGFloat] {
        if let rich, let first = rich.lines.first {
            guard sp != nil, rich.lines.count > 1 else { return [origin.y] }
            return [origin.y, origin.y - (rich.size.height - first.ascent - first.descent)]
        }
        guard let sp, text.contains("\n") else { return [origin.y] }
        let font = TextInkGeometry.font(for: style, overrides: properties, metrics: StaffMetrics(staffSize: sp * 4))
        let provider = FontMetrics.provider
        let extra = TextInkGeometry.typographicSize(text: text, font: font).height
            - provider.ascent(font: font) - provider.descent(font: font)
        return [origin.y, origin.y - extra]
    }

    /// Y extent of a legacy bend: every piece's own points, plus the top
    /// of each label's text box.
    ///
    /// A `.label` anchor is the leg's tip and the text sits ABOVE it, so
    /// the anchor alone under-reserves by a line. 1.5 sp ≈ the 8 pt Edwin
    /// line (`TextStyleType.bend`) at the default spatium — a conservative
    /// reservation in the same spirit as the `.guitarBend` vertex comment.
    /// Callers that pass no `sp` only want a representative Y, so they get
    /// the anchor unpadded.
    private static func legacyBendYPoints(
        shape: LegacyBendShape, sp: CGFloat?,
    ) -> [CGFloat] {
        shape.pieces.flatMap { piece -> [CGFloat] in
            switch piece {
            case let .line(from, to):
                return [from.y, to.y]
            case let .curve(from, control1, control2, to):
                return [from.y, control1.y, control2.y, to.y]
            case let .arrow(tip, _):
                return [tip.y]
            case let .label(_, anchor):
                guard let sp else { return [anchor.y] }
                return [anchor.y, anchor.y - sp * 1.5]
            }
        }
    }

    /// Y extent of a chord line. Split out of `elementYPoints` to keep
    /// that function under the 60-line body limit.
    private static func chordLineYPoints(
        shape: ChordLineShape, origin: CGPoint,
    ) -> [CGFloat] {
        switch shape {
        case let .path(segments):
            // The path can run a full spatium above / below its origin,
            // so both extremes must reach the bbox.
            let box = ChordLineGeometry.boundingBox(of: segments)
            return [origin.y + box.minY, origin.y + box.maxY]
        case .glyph:
            // Centre-anchored; the generic glyphPad in `elementYBounds`
            // covers the ink extent.
            return [origin.y]
        }
    }

    /// Y extent of a spanner segment: its full ink band when `sp` is
    /// known, otherwise just the anchor line.
    private static func spannerSegmentYPoints(_ segment: LayoutElement, sp: CGFloat?) -> [CGFloat] {
        guard case let .spannerSegment(kind, from, to, continuesLeft, continuesRight, _, _, richText, detail) = segment
        else { return [] }
        guard let sp else { return [from.y, to.y] }
        if case .volta = kind {
            let ink = SpannerGeometry.voltaInk(
                from: from, to: to, continuesLeft: continuesLeft, continuesRight: continuesRight, label: richText,
                sp: sp,
            )
            return [ink.minY, ink.maxY]
        }
        if kind == .gradualTempoChange {
            let ink = SpannerGeometry.gradualTempoChangeInk(
                from: from, to: to, label: richText, endLabel: detail?.endRichText, sp: sp,
            )
            return [ink.minY, ink.maxY]
        }
        if case let .trill(type) = kind,
           let ink = SpannerGeometry.trillInk(type: type, continuesLeft: continuesLeft, from: from, to: to, sp: sp),
           let top = ink.map(\.minY).min(), let bottom = ink.map(\.maxY).max()
        {
            return [top, bottom]
        }
        if let ink = SpannerGeometry.textLineSegmentInk(
            kind: kind, from: from, to: to, label: richText, detail: detail, sp: sp,
        ) {
            return [ink.minY, ink.maxY]
        }
        let half = SpannerGeometry.segmentThickness(
            kind: kind, sp: sp,
        ) / 2
        return [
            from.y - half, to.y - half,
            from.y + half, to.y + half,
        ]
    }

    /// Shift lyric text and lyric hyphens by `dy`. Excludes
    /// melisma rules, which are snapped absolutely by
    /// `setMelismaAbsoluteY` after this pass.
    static func shiftLyricTextY(
        _ element: LayoutElement, dy: CGFloat,
    ) -> LayoutElement {
        func bump(_ p: CGPoint) -> CGPoint {
            CGPoint(x: p.x, y: p.y + dy)
        }
        switch element {
        case let .textMark(.lyrics(color, verse, anchor, placement, properties), text, p, richText):
            return .textMark(
                kind: .lyrics(
                    color: color, verse: verse, anchor: anchor, placement: placement, properties: properties,
                ),
                text: text,
                origin: bump(p),
                richText: richText,
            )
        case let .lyricHyphen(from, to, placement):
            return .lyricHyphen(
                fromOrigin: bump(from), toOrigin: bump(to), placement: placement,
            )
        default:
            return element
        }
    }

    /// Force every `.lyricsMelisma` to `y` regardless of its
    /// originating Y. See the call site in the system-wide
    /// alignment pass for the rationale.
    static func setMelismaAbsoluteY(
        _ element: LayoutElement, y: CGFloat,
    ) -> LayoutElement {
        if case let .lyricsMelisma(from, to, placement) = element {
            return .lyricsMelisma(
                fromOrigin: CGPoint(x: from.x, y: y),
                toOrigin: CGPoint(x: to.x, y: y),
                placement: placement,
            )
        }
        return element
    }

    static func shiftMeasure(
        _ measure: LayoutMeasure, dy: CGFloat,
    ) -> LayoutMeasure {
        LayoutMeasure(
            measureIndex: measure.measureIndex,
            origin: measure.origin,
            width: measure.width,
            elements: measure.elements.map { translate(element: $0, dy: dy) },
            markers: measure.markers.map { translate(element: $0, dy: dy) },
            jumps: measure.jumps.map { translate(element: $0, dy: dy) },
            lineBreak: measure.lineBreak,
            pageBreak: measure.pageBreak,
            tickColumns: measure.tickColumns,
            multiMeasureRest: measure.multiMeasureRest,
            // Carry hidden annotations through the top-shift pass too,
            // shifted by the same dy so they stay aligned with the
            // visible content the renderer draws alongside them.
            invisibleElements: measure.invisibleElements
                .map { translate(element: $0, dy: dy) },
            // Shift chord north Y values by the same dy so vibrato
            // autoplace remains valid after a top-clip correction.
            chordNorthByTick: measure.chordNorthByTick.mapValues { $0 + dy },
            // Dynamic extents are horizontal only — a vertical shift
            // leaves them valid as-is.
            dynamicExtents: measure.dynamicExtents,
            measureRestsAreBreves: measure.measureRestsAreBreves,
            measureRepeatRests: measure.measureRepeatRests,
        )
    }
}
