#if canImport(CoreGraphics)
    import CoreGraphics
#endif
import SheetMusicCore

extension LayoutDocument {
    /// Absolute document-coord stem origin for the chord at
    /// `voiceElementID`. Searches every system / measure / element
    /// and matches by `(measureIndex, voiceIndex, elementIndex)`.
    ///
    /// Returns `nil` when the location resolves to a non-chord element
    /// (e.g. a rest at that index) or when the index is out of range.
    public func chordStemOrigin(
        at id: VoiceElementID,
    ) -> CGPoint? {
        for system in systems {
            for measure in system.measures
                where measure.measureIndex == id.measureIndex
            {
                for el in measure.elements {
                    guard case let .chord(
                        notes, _, _, stemOrigin,
                        _, _, _, voiceIdx, _, _, _,
                    ) = el
                    else { continue }
                    guard voiceIdx == id.voiceIndex,
                          let firstNote = notes.first,
                          firstNote.noteID.staff == id.staff,
                          firstNote.noteID.elementIndex == id.elementIndex
                    else { continue }
                    return CGPoint(
                        x: system.origin.x + measure.origin.x + stemOrigin.x,
                        y: system.origin.y + measure.origin.y + stemOrigin.y,
                    )
                }
            }
        }
        return nil
    }

    /// Final lyric row Y. An existing syllable wins; an empty editor supplies the score's style and the syllable's
    /// element properties, so the displayed document never has to be mixed with a model address.
    ///
    /// `placementStyle` is the score's `style.textPlacement`. `nil` is a deliberate answer, not an omission: it
    /// says the caller has no style, so an engraved row of the requested verse is taken from either side, and a
    /// row nothing is engraved on falls back to the default style's placement. `elementProperties` is the
    /// syllable's own (`.default` for one not yet written). `textProperties` is the syllable's authored font
    /// (`TextProperties()` when it has none): a syllable in its own font shares the row's baseline, so its center —
    /// what this returns — sits off the row's by `LayoutEngine.lyricCenterShift`.
    public func lyricLineY(
        at voiceElementID: VoiceElementID, verse: Int,
        placementStyle: TextPlacementStyles?,
        elementProperties: ElementProperties,
        textProperties: TextProperties,
    ) -> CGFloat? {
        let style = placementStyle ?? TextPlacementStyles()
        let side = style.side(for: .lyrics, element: elementProperties)
        let ownShift = LayoutEngine.lyricCenterShift(properties: textProperties, metrics: metrics)
        for system in systems {
            guard let measure = system.measures.first(where: { $0.measureIndex == voiceElementID.measureIndex }),
                  let staffIndex = system.flatIndex(for: voiceElementID.staff),
                  system.staffOrigins.indices.contains(staffIndex) else { continue }
            var candidates: [(verse: Int, side: Placement, y: CGFloat)] = []
            for el in measure.elements {
                guard case let .textMark(.lyrics(_, markVerse, anchor, metadata, _), _, point, _) = el,
                      anchor?.staff == voiceElementID.staff else { continue }
                let y = system.origin.y + measure.origin.y + point.y
                if anchor == voiceElementID, markVerse == verse { return y }
                // Fixed neighbors do not share the target's automatic row displacement.
                guard elementProperties.autoplace != false, metadata?.autoplace != false else { continue }
                let rowY = y - CGFloat(metadata?.lyricAnchorCorrectionY ?? 0)
                    + CGFloat(LayoutEngine.lyricRowDisplacementY(elementProperties, style: style)) * system.sp
                candidates.append((markVerse, metadata?.side ?? .below, rowY))
            }
            if let exact = candidates
                .first(where: { $0.verse == verse && (placementStyle == nil || $0.side == side) })
            {
                return exact.y + ownShift
            }
            let maxAboveVerse = system.measures.flatMap(\.elements).compactMap { element -> Int? in
                guard element.textPlacement?.side == .above,
                      element.textPlacement?.staff == voiceElementID.staff else { return nil }
                return element.textPlacement?.verse
            }.max() ?? 0
            if let nearest = candidates.filter({ $0.side == side })
                .min(by: { abs($0.verse - verse) < abs($1.verse - verse) }),
                side == .below || verse <= maxAboveVerse
            {
                // Rows step the stride at the lyric scale (`LayoutEngine.lyricRowOffset`'s step).
                return nearest.y
                    + CGFloat(verse - nearest.verse) * system.sp * lyricVerseStrideInSpatiums * metrics.lyricsScale
                    + ownShift
            }
            let position = LayoutEngine.placedTextPosition(
                role: .lyrics, properties: elementProperties, style: style, side: side,
            )
            let geometry = system.geometry(atFlatIndex: staffIndex)
            let edge = system.origin.y + system.staffOrigins[staffIndex].y
                + (side == .above ? 0 : geometry.height(sp: system.sp))
            // The row's offset as `LayoutEngine.lyricOrigin` places it, signed away from the staff.
            let rowOffset = side == .above
                ? -LayoutEngine.lyricRowOffset(
                    row: max(verse, maxAboveVerse) - verse, sp: system.sp, scale: metrics.lyricsScale,
                )
                : LayoutEngine.lyricRowOffset(row: verse, sp: system.sp, scale: metrics.lyricsScale)
            let baseline = CGPoint(
                x: 0,
                y: edge + CGFloat(position.y) * system.sp
                    + rowOffset,
            )
            let center = LayoutEngine.textPlacementOrigin(
                text: "", font: TextInkGeometry.font(for: .lyricsOdd, overrides: textProperties, metrics: metrics),
                baseline: baseline, center: true,
            ).y
            guard metrics.lyricsScale != 1 else { return center }
            return center + LayoutEngine.lyricScaleRecentering(metrics: metrics)
        }
        return nil
    }
}
