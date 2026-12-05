#if canImport(CoreGraphics)
    import CoreGraphics
#endif
import SheetMusicCore
import SheetMusicFoundation

/// Trill-line geometry: which SMuFL glyphs a `TrillType` is built
/// from, and how they tile along the segment.
extension SpannerGeometry {
    /// The SMuFL glyphs a trill line is built from. `end` is non-nil
    /// only for the zig-zag forms, which MuseScore terminates with a
    /// dedicated right-end glyph.
    /// C++: `tlayout.cpp:6313-6328` (`TrillSegment::symbolLine` args).
    public struct TrillSymbols: Sendable, Equatable {
        public let start: UInt32
        public let fill: UInt32
        public let end: UInt32?
    }

    /// `continuesLeft` marks a continuation segment: MuseScore drops
    /// the sigil and starts with the fill glyph (`tlayout.cpp:6344`).
    public static func trillSymbols(
        type: TrillType, continuesLeft: Bool = false,
    ) -> TrillSymbols {
        switch type {
        case .trill:
            return TrillSymbols(
                start: continuesLeft
                    ? SMuFLCodepoint.wiggleTrill
                    : SMuFLCodepoint.ornamentTrill,
                fill: SMuFLCodepoint.wiggleTrill,
                end: nil,
            )
        case .prallprall:
            return TrillSymbols(
                start: SMuFLCodepoint.wiggleTrill,
                fill: SMuFLCodepoint.wiggleTrill,
                end: nil,
            )
        case .upprall, .downprall:
            let sigil = type == .upprall
                ? SMuFLCodepoint.ornamentBottomLeftConcaveStroke
                : SMuFLCodepoint.ornamentLeftVerticalStroke
            return TrillSymbols(
                start: continuesLeft
                    ? SMuFLCodepoint.ornamentZigZagLineNoRightEnd
                    : sigil,
                fill: SMuFLCodepoint.ornamentZigZagLineNoRightEnd,
                end: SMuFLCodepoint.ornamentZigZagLineWithRightEnd,
            )
        }
    }

    /// Lay a trill's glyph sequence out along `from`…`to`.
    ///
    /// Mirrors `TrillSegment::symbolLine` (`trill.cpp:82-122`): emit
    /// the start glyph, then `lrint((width − startAdvance − endAdvance)
    /// / fillAdvance)` fill copies, then the end glyph when the form
    /// has one. Advances come from the caller because only the
    /// platform font provider can measure them.
    public static func trillGlyphRun(
        from: CGPoint, to: CGPoint,
        symbols: TrillSymbols,
        startAdvance: CGFloat,
        fillAdvance: CGFloat,
        endAdvance: CGFloat,
    ) -> [(codepoint: UInt32, origin: CGPoint)] {
        guard fillAdvance > 0 else { return [] }
        let width = to.x - from.x
        let fillCount = max(0, lrint(Double(
            (width - startAdvance - endAdvance) / fillAdvance,
        )))
        var codepoints: [UInt32] = [symbols.start]
        codepoints.append(
            contentsOf:
            Array(repeating: symbols.fill, count: Int(fillCount)),
        )
        if let end = symbols.end { codepoints.append(end) }

        var out: [(codepoint: UInt32, origin: CGPoint)] = []
        var x = from.x
        for (index, codepoint) in codepoints.enumerated() {
            out.append((codepoint, CGPoint(x: x, y: from.y)))
            if index == 0 {
                x += startAdvance
            } else if symbols.end != nil, index == codepoints.count - 1 {
                x += endAdvance
            } else {
                x += fillAdvance
            }
        }
        return out
    }

    /// The ink of a trill segment drawn from `from` to `to`: the start glyph, the run of fill glyphs as one rect, and
    /// the zig-zag forms' end glyph, each the glyph outline's bounds where `trillGlyphRun` puts it — the same run and
    /// the same advances the renderers draw. A `TrillSegment`'s shape is its symbols' shape
    /// (`TLayout::fillTrillSegmentShape`, `tlayout.cpp:6364-6374`), and that is what `autoplaceSpannerSegment` places
    /// it by and what later annotations clear. `nil` when the font provider has no outline for a glyph.
    ///
    /// Renderers anchor each glyph's vertical center at `from.y`, which puts the baseline `(ascent − descent) / 2`
    /// below it — zero for Bravura, whose ascent and descent are equal, so `from.y` is the `tr`'s baseline.
    static func trillInk(
        type: TrillType, continuesLeft: Bool, from: CGPoint, to: CGPoint, sp: CGFloat,
    ) -> [CGRect]? {
        let provider = FontMetrics.provider
        // pointSize 4 ⇒ 1 em = 4 units ⇒ 1 unit = 1 sp; the advances are measured at the size the glyphs are drawn.
        let em = LayoutFont(face: SMuFLFamily.bravura, pointSize: 4)
        let drawn = LayoutFont(face: SMuFLFamily.bravura, pointSize: sp * 4)
        func advance(_ codepoint: UInt32) -> CGFloat {
            guard let scalar = UnicodeScalar(codepoint) else { return 0 }
            return provider.typographicWidth(text: String(Character(scalar)), font: drawn)
        }
        let symbols = trillSymbols(type: type, continuesLeft: continuesLeft)
        let run = trillGlyphRun(
            from: from, to: to, symbols: symbols,
            startAdvance: advance(symbols.start),
            fillAdvance: advance(symbols.fill),
            endAdvance: symbols.end.map(advance) ?? 0,
        )
        guard !run.isEmpty else { return nil }
        let baseline = from.y + (provider.ascent(font: em) - provider.descent(font: em)) / 2 * sp
        var start: CGRect?
        var fill: CGRect?
        var end: CGRect?
        for (index, glyph) in run.enumerated() {
            guard let box = provider.glyphPathBoundingBox(
                font: em, codepoint: UInt16(truncatingIfNeeded: glyph.codepoint),
            ), box.width > 0, box.height > 0 else { return nil }
            let rect = CGRect(
                x: glyph.origin.x + box.minX * sp, y: baseline - box.maxY * sp,
                width: box.width * sp, height: box.height * sp,
            )
            if index == 0 {
                start = rect
            } else if symbols.end != nil, index == run.count - 1 {
                end = rect
            } else {
                fill = fill.map { $0.union(rect) } ?? rect
            }
        }
        return [start, fill, end].compactMap(\.self)
    }
}
