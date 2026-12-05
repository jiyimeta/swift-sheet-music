#if canImport(CoreGraphics)
    import CoreGraphics
#endif
import SheetMusicCore

/// Where a trill line's segment starts and stops, in the pass-1 buffer of `buildSystem` (measure-local elements,
/// system X from `xOffsets`).
///
/// MuseScore places a trill by its own grips, not the ones the other lines share (`Trill::trillLinePos`,
/// `trill.cpp:266-335`): the start is the start chord's segment X — the left edge of its notehead — and the end is
/// the segment X of whatever stands at the end tick, walked back over every segment at that tick (so a line ending
/// with the bar stops at the barline, or at a clef before it), less 1 sp, and less again for a clef or leading grace
/// notes there. A segment cut by a system break follows the rules every line shares (`TLayout::layoutSystem`,
/// `tlayout.cpp:6637-6663`): it stops `lineEndToBarlineDistance` 0.25 sp before the system's last barline
/// (`Measure::endingXForOpenEndedLines`) and resumes `headerToLineStartDistance` 1 sp after the next system's header,
/// or at its first note if that comes sooner (`Measure::firstNoteRestSegmentX`).
extension LayoutEngine {
    /// `Sid::headerToLineStartDistance`.
    static let headerToLineStartDistanceSp: CGFloat = 1
    /// `Sid::lineEndToBarlineDistance`.
    static let lineEndToBarlineDistanceSp: CGFloat = 0.25

    /// Where a trill's line — its glyphs' baseline — sits relative to the staff top: `trillPosAbove` = (0, -0.5 sp)
    /// over the top line, or `trillPosBelow` = (0, 2 sp) under the staff's height (`styledef.cpp:349-350`;
    /// `TLayout::layoutTrillSegment` moves a below one down by `staffHeight`, `tlayout.cpp:6289-6291`). Autoplace takes
    /// it from there, `trillMinDistance` = 0.5 sp off what is already in the skyline.
    static func trillBandOffsetY(belowStaff: Bool, lineGeometry: StaffLineGeometry, metrics: StaffMetrics) -> CGFloat {
        belowStaff ? lineGeometry.height(sp: metrics.sp) + metrics.sp * 2 : -metrics.sp * 0.5
    }

    /// The segment's two edges in system X. `startLocal` / `endLocal` index `untranslated` for the bars the segment
    /// starts and ends in on this system.
    static func trillEdges( // swiftlint:disable:this function_parameter_count
        anchor: SpannerAnchor,
        clip: SystemClip,
        untranslated: [UntranslatedMeasure],
        startLocal: Int,
        endLocal: Int,
        xOffsets: [CGFloat],
        isStaffShown: (Int) -> Bool,
        metrics: StaffMetrics,
    ) -> (from: CGFloat, to: CGFloat) {
        let sp = metrics.sp
        let start = untranslated[startLocal]
        let end = untranslated[endLocal]
        let staffElements = end.perStaffElements[anchor.startStaff] ?? []
        let from: CGFloat = if clip.continuesLeft {
            xOffsets[startLocal] + continuationStartX(
                start, isStaffShown: isStaffShown, metrics: metrics,
            )
        } else if let column = start.tickCols[anchor.startTick] {
            xOffsets[startLocal] + column - noteheadHalfWidth(sp: sp)
        } else {
            startX(
                anchor: anchor,
                measure: SpannerMeasureGeometry(
                    originX: xOffsets[startLocal], width: start.width, tickColumns: start.tickCols,
                ),
                metrics: metrics,
            )
        }
        let to: CGFloat
        if clip.continuesRight {
            let barLine = endBarLine(in: staffElements, contentWidth: end.contentWidth, sp: sp)?.minX
                ?? end.contentWidth
            to = xOffsets[endLocal] + barLine - sp * lineEndToBarlineDistanceSp
        } else if anchor.endTick > 0, let column = end.tickCols[anchor.endTick] {
            let previous = end.tickCols.values.filter { $0 < column }.max() ?? -.infinity
            let before = leftmostInk(
                of: staffElements, between: previous, and: column, metrics: metrics,
            )
            to = xOffsets[endLocal] + min(column - noteheadHalfWidth(sp: sp), before ?? .infinity) - sp
        } else {
            let barLine = endBarLine(in: staffElements, contentWidth: end.contentWidth, sp: sp)?.minX
                ?? end.contentWidth
            let last = end.tickCols.values.max() ?? -.infinity
            let clef = leftmostInk(of: staffElements, between: last, and: barLine, metrics: metrics)
            to = xOffsets[endLocal] + min(barLine, clef ?? .infinity) - sp
        }
        return (from, max(from, to))
    }

    /// Half a black notehead: a chord's column is its notehead's centre, and MuseScore's segment X — where a trill
    /// starts — is its left edge. A whole note is centred on the same column.
    private static func noteheadHalfWidth(sp: CGFloat) -> CGFloat {
        StemGeometry.attachDx(sp: sp)
    }

    /// Measure-local X where a segment carried over from the previous system starts: 1 sp after the right edge of the
    /// header's ink on every shown staff (0.25 sp after a start repeat), or the first note's left edge if that is
    /// sooner — `Measure::firstNoteRestSegmentX(true)` (`measure.cpp:3325-3357`). The header is what stands left of
    /// the first column; the courtesy signatures at the bar's end stand right of it.
    private static func continuationStartX(
        _ measure: UntranslatedMeasure, isStaffShown: (Int) -> Bool, metrics: StaffMetrics,
    ) -> CGFloat {
        let sp = metrics.sp
        guard let firstColumn = measure.tickCols.values.min() else { return sp * 2 }
        let firstNote = firstColumn - noteheadHalfWidth(sp: sp)
        var header: (right: CGFloat, margin: CGFloat)?
        for (staff, elements) in measure.perStaffElements where isStaffShown(staff) {
            for element in elements {
                guard let ink = headerInk(element, metrics: metrics), ink.minX < firstColumn,
                      ink.maxX > header?.right ?? -.infinity
                else { continue }
                let startRepeat = if case let .barLine(subtype, _, _, _, _) = element {
                    subtype == "start-repeat"
                } else { false }
                header = (
                    ink.maxX,
                    sp * (startRepeat ? lineEndToBarlineDistanceSp : headerToLineStartDistanceSp),
                )
            }
        }
        guard let header else { return firstNote }
        return min(header.right + header.margin, firstNote)
    }

    /// The left edge of the ink of the clefs and leading grace notes standing strictly between two columns: what
    /// MuseScore's walk back over the end tick's segments finds before the end chord or barline, and stops the line
    /// short of (`trill.cpp:302-327`).
    private static func leftmostInk(
        of elements: [LayoutElement], between lower: CGFloat, and upper: CGFloat, metrics: StaffMetrics,
    ) -> CGFloat? {
        var left: CGFloat?
        for element in elements {
            let ink: CGRect?
            switch element {
            case .clef:
                ink = headerInk(element, metrics: metrics)
            case let .graceChord(_, _, _, _, relativeX, _, _, _) where relativeX < 0:
                ink = LayoutElementShape.shape(for: element, id: 0, xOffset: 0, metrics: metrics)?.bbox
            default:
                ink = nil
            }
            guard let ink, ink.midX > lower, ink.midX < upper else { continue }
            left = min(left ?? .infinity, ink.minX)
        }
        return left
    }

    /// Horizontal ink of a clef, key signature, time signature or start repeat, measure-local; `nil` for anything
    /// else. Only X is meaningful. The glyphs are placed as the renderers place them: a clef centred on its origin by
    /// its advance (`mag` scaling it), key-signature accidentals and time-signature digits each centred on their own
    /// X by their ink width.
    private static func headerInk(_ element: LayoutElement, metrics: StaffMetrics) -> CGRect? {
        let sp = metrics.sp
        switch element {
        case let .clef(rawType, origin, _, mag):
            let glyph = ClefGlyph.glyph(for: NotatedClef(rawType: rawType)).codepoint
            let half = bravuraAdvance(glyph, metrics: metrics) * mag / 2
            return CGRect(x: origin.x - half, y: origin.y, width: half * 2, height: 0)
        case let .keySignature(sharps, flats, clef, naturals, origin, _):
            let glyph = sharps > 0 ? SMuFLCodepoint.accidentalSharp : SMuFLCodepoint.accidentalFlat
            let run = naturals.map { _ in SMuFLCodepoint.accidentalNatural }
                + KeySignatureSteps.steps(sharps: sharps, flats: flats, clef: clef).map { _ in glyph }
            return glyphRunInk(run.enumerated().map { index, codepoint in
                (codepoint, origin.x + CGFloat(index) * KeySignatureSteps.advance(sp: sp))
            }, metrics: metrics)
        case let .timeSignature(numerator, denominator, symbol, origin, _):
            if let glyph = TimeSignatureLayout.symbolCodepoint(symbol) {
                return glyphRunInk([(glyph, origin.x)], metrics: metrics)
            }
            let offsets = TimeSignatureLayout.rowOffsets(numerator: numerator, denominator: denominator, sp: sp)
            let rows = [(numerator, offsets.numeratorOffsetX), (denominator, offsets.denominatorOffsetX)]
            return glyphRunInk(rows.flatMap { value, dx in
                String(value).enumerated().map { index, character in
                    (
                        SMuFLCodepoint.timeSigDigit(Int(String(character)) ?? 0),
                        origin.x + dx + CGFloat(index) * TimeSignatureLayout.digitAdvance(sp: sp),
                    )
                }
            }, metrics: metrics)
        case let .barLine(subtype, origin, _, _, _) where subtype == "start-repeat":
            let span = BarLineSpan(subtype: subtype, originX: origin.x, sp: sp)
            return CGRect(x: span.minX, y: origin.y, width: span.maxX - span.minX, height: 0)
        default:
            return nil
        }
    }

    /// The horizontal span of glyphs each centred on its X by its ink width, as the renderers draw key and time
    /// signatures. `nil` when the run is empty or no glyph has an outline.
    private static func glyphRunInk(_ glyphs: [(UInt32, CGFloat)], metrics: StaffMetrics) -> CGRect? {
        let font = LayoutFont(face: SMuFLFamily.bravura, pointSize: metrics.glyphFontSize)
        var minX: CGFloat?
        var maxX: CGFloat?
        for (codepoint, centerX) in glyphs {
            guard let box = FontMetrics.provider.glyphPathBoundingBox(
                font: font, codepoint: UInt16(truncatingIfNeeded: codepoint),
            ), box.width > 0 else { continue }
            minX = min(minX ?? .infinity, centerX - box.width / 2)
            maxX = max(maxX ?? -.infinity, centerX + box.width / 2)
        }
        guard let minX, let maxX else { return nil }
        return CGRect(x: minX, y: 0, width: maxX - minX, height: 0)
    }
}
