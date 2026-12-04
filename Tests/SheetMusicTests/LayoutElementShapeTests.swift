#if canImport(CoreGraphics)
    import CoreGraphics
#endif
import SheetMusicCore
@testable import SheetMusicLayout
import Testing

@Suite("LayoutElementShape base skyline")
struct LayoutElementShapeTests {
    private let _installFontMetrics = TestSupport.installFontMetrics
    private let metrics = StaffMetrics(staffSize: 28) // sp = 7

    private func note(step: Int, y: CGFloat) -> LayoutChordNote {
        LayoutChordNote(
            noteID: NoteID(
                staff: StaffAddress(partIndex: 0, staffIndexInPart: 0),
                measureIndex: 0, voiceIndex: 0,
                elementIndex: 0, noteIndexInChord: 0,
            ),
            step: step, accidental: nil,
            origin: CGPoint(x: 40, y: y),
            tieForward: nil, tieBack: nil, hasGlissando: false,
        )
    }

    @Test func kindMapsChordAndExcludesStaffName() {
        let chord = LayoutElement.chord(
            notes: [note(step: 0, y: 14)], duration: .quarter,
            stem: .up, stemOrigin: CGPoint(x: 40, y: 14),
            hasArpeggio: false, arpeggioRawType: nil,
            isBeamed: false, voiceIndex: 0, stemExtension: 0,
            stemIsInvisible: false, mag: 1,
        )
        #expect(LayoutElementShape.kind(of: chord) == .chord)
        #expect(LayoutElementShape.kind(of: .staffName(
            text: "Vln", origin: .zero,
        )) == nil)
        #expect(LayoutElementShape.kind(of: .spannerSegment(
            kind: .slur, fromOrigin: .zero, toOrigin: .zero,
            continuesLeft: false, continuesRight: false, text: "", anchor: nil,
        )) == nil)
        #expect(LayoutElementShape.kind(of: .spannerSegment(
            kind: .vibrato(.guitarVibrato),
            fromOrigin: .zero, toOrigin: .zero,
            continuesLeft: false, continuesRight: false, text: "", anchor: nil,
        )) == nil)
    }

    /// A stem-up chord's shape must reach from the stem tip
    /// (3.5 sp above the top notehead) down past the notehead.
    @Test func stemUpChordShapeCoversStemTip() throws {
        let chord = LayoutElement.chord(
            notes: [note(step: 0, y: 14)], duration: .quarter,
            stem: .up, stemOrigin: CGPoint(x: 40, y: 14),
            hasArpeggio: false, arpeggioRawType: nil,
            isBeamed: false, voiceIndex: 0, stemExtension: 0,
            stemIsInvisible: false, mag: 1,
        )
        let shape = try #require(LayoutElementShape.shape(
            for: chord, id: 0, xOffset: 100, metrics: metrics,
        ))
        let box = try #require(shape.bbox)
        // Stem tip: 14 − 3.5 sp = 14 − 24.5 = −10.5.
        #expect(abs(box.minY - -10.5) < 0.01)
        // Notehead bottom: 14 + 0.5 sp = 17.5.
        #expect(box.maxY >= 17.5)
        // xOffset applied.
        #expect(box.minX > 100)
    }

    /// Stem-down mirrors it.
    @Test func stemDownChordShapeCoversStemTip() throws {
        let chord = LayoutElement.chord(
            notes: [note(step: 0, y: 14)], duration: .quarter,
            stem: .down, stemOrigin: CGPoint(x: 40, y: 14),
            hasArpeggio: false, arpeggioRawType: nil,
            isBeamed: false, voiceIndex: 0, stemExtension: 0,
            stemIsInvisible: false, mag: 1,
        )
        let shape = try #require(LayoutElementShape.shape(
            for: chord, id: 0, xOffset: 0, metrics: metrics,
        ))
        let box = try #require(shape.bbox)
        #expect(abs(box.maxY - 38.5) < 0.01) // 14 + 24.5
    }

    /// An unbeamed quarter chord of `steps` (staff steps over the middle line, which sits at y = 14).
    private func quarterChord(steps: [Int], stem: StemDirection) -> LayoutElement {
        .chord(
            notes: steps.map { note(step: $0, y: 14 - CGFloat($0) * metrics.sp / 2) }, duration: .quarter,
            stem: stem, stemOrigin: CGPoint(x: 40, y: 14),
            hasArpeggio: false, arpeggioRawType: nil,
            isBeamed: false, voiceIndex: 0, stemExtension: 0,
            stemIsInvisible: false, mag: 1,
        )
    }

    /// The stem every renderer draws for `chord` (`StemGeometry.compute`, as `ScoreLayerBuilder` and the draw program).
    private func drawnStem(of chord: LayoutElement) -> StemGeometry.Result? {
        guard case let .chord(notes, _, stem, _, _, _, _, _, stemExtension, _, _) = chord else { return nil }
        return StemGeometry.compute(
            noteOrigins: notes.map(\.origin), direction: stem, beamY: nil,
            defaultStemLength: metrics.defaultStemLength, stemExtension: stemExtension,
            stemThickness: metrics.stemThickness, sp: metrics.sp,
        )
    }

    /// A chord's stem is drawn `defaultStemLength` past its far notehead — the top note of an up-stem — and the
    /// skyline reserves it to that same y. It measured from the near notehead (the bottom note) instead, and reserved
    /// a C4-E4-G4 up-stem 1.5 sp over the G4 where 3.5 sp is drawn: a text over the chord could sit in the stem.
    @Test func multiNoteUpStemIsReservedToItsDrawnTip() throws {
        let chord = quarterChord(steps: [-6, -4, -2], stem: .up) // C4, E4, G4 in the treble staff
        let box = try #require(LayoutElementShape.shape(for: chord, id: 0, xOffset: 0, metrics: metrics)?.bbox)
        let drawn = try #require(drawnStem(of: chord))
        // The G4 at 14 + 7 = 21, the tip 3.5 sp over it: 21 − 24.5 = −3.5.
        #expect(abs(drawn.startY - -3.5) < 0.01)
        #expect(abs(box.minY - drawn.startY) < 0.01, "skyline top \(box.minY), drawn tip \(drawn.startY)")
    }

    /// The down-stem mirror: an A4-C5-E5 stem is drawn 3.5 sp under the A4, the bottom note, and reserved there — not
    /// 3.5 sp under the E5, 2 sp short.
    @Test func multiNoteDownStemIsReservedToItsDrawnTip() throws {
        let chord = quarterChord(steps: [-1, 1, 3], stem: .down) // A4, C5, E5 in the treble staff
        let box = try #require(LayoutElementShape.shape(for: chord, id: 0, xOffset: 0, metrics: metrics)?.bbox)
        let drawn = try #require(drawnStem(of: chord))
        // The A4 at 14 + 3.5 = 17.5, the tip 3.5 sp under it: 17.5 + 24.5 = 42.
        #expect(abs(drawn.endY - 42) < 0.01)
        #expect(abs(box.maxY - drawn.endY) < 0.01, "skyline bottom \(box.maxY), drawn tip \(drawn.endY)")
    }

    /// An above-arcing tie extends the shape past the notehead.
    @Test func aboveTieExtendsChordShapeUpward() throws {
        var tied = note(step: 0, y: 14)
        tied = LayoutChordNote(
            noteID: tied.noteID, step: 0, accidental: nil,
            origin: tied.origin, tieForward: 1, tieBack: nil,
            hasGlissando: false,
        )
        let chord = LayoutElement.chord(
            notes: [tied], duration: .quarter,
            stem: .down, stemOrigin: CGPoint(x: 40, y: 14),
            hasArpeggio: false, arpeggioRawType: nil,
            isBeamed: false, voiceIndex: 0, stemExtension: 0,
            stemIsInvisible: false, mag: 1,
        )
        let shape = try #require(LayoutElementShape.shape(
            for: chord, id: 0, xOffset: 0, metrics: metrics,
        ))
        let box = try #require(shape.bbox)
        // Tie apex: 14 − 1.6 sp = 14 − 11.2 = 2.8.
        #expect(box.minY <= 2.9)
    }

    /// `relativeX` is already baked into a grace chord's note and
    /// stem origins, so the shape must sit at those coordinates —
    /// not at a further offset from them.
    @Test func graceChordShapeDoesNotReapplyRelativeX() throws {
        let relativeX: CGFloat = -10.5
        let grace = LayoutElement.graceChord(
            notes: [note(step: 0, y: 14)], duration: .eighth,
            stem: .up, stemOrigin: CGPoint(x: 40, y: 14),
            relativeX: relativeX, hasSlash: false, mag: 0.7,
            voiceIndex: 0,
        )
        let shape = try #require(LayoutElementShape.shape(
            for: grace, id: 0, xOffset: 0, metrics: metrics,
        ))
        let box = try #require(shape.bbox)
        // Notehead is 1.18 sp × mag wide, centered on x = 40.
        let halfWidth = metrics.sp * 1.18 * 0.7 / 2
        #expect(abs(box.minX - (40 - halfWidth)) < 0.01)
        // The up-stem stands on the notehead's right edge where it is drawn, its 0.2 sp skyline band reaching just
        // past the head.
        let stem = try #require(StemGeometry.compute(
            noteOrigins: [CGPoint(x: 40, y: 14)], direction: .up, beamY: nil,
            defaultStemLength: metrics.defaultStemLength * 0.7, stemThickness: metrics.stemThickness * 0.7,
            sp: metrics.sp * 0.7,
        ))
        #expect(abs(box.maxX - (stem.xStem + metrics.sp * 0.1)) < 0.01)
    }

    @Test func beamShapeSpansBothEndpoints() throws {
        let beam = LayoutElement.beam(
            fromOrigin: CGPoint(x: 10, y: -5),
            toOrigin: CGPoint(x: 60, y: -12),
            direction: .up, level: 1,
        )
        let shape = try #require(LayoutElementShape.shape(
            for: beam, id: 0, xOffset: 0, metrics: metrics,
        ))
        let box = try #require(shape.bbox)
        #expect(box.minX == 10)
        #expect(box.maxX == 60)
        #expect(box.minY < -12)
        #expect(box.maxY > -5)
    }

    /// `smuflGlyphRect` feeds `.articulation` / `.fermata` /
    /// `.breath` into the BASE skyline, which every above-staff
    /// annotation clears. A vertical error there moves annotations
    /// CONSISTENTLY, so the corpus collision detector reports zero
    /// — and it does not even see these kinds, because it filters
    /// on `AutoplaceRules.isAutoplaced`. The band must therefore be
    /// pinned here, against the same runtime metrics the renderer
    /// positions the glyph with. A positive-area assertion alone
    /// cannot tell ink-on-baseline from ink-centred-on-origin,
    /// which is exactly the bug `smuflRunRect` and the old
    /// tempo-rect helper carried through nine tasks before it was caught.
    @Test func fermataShapeInkMatchesGlyphMetrics() throws {
        let fermata = LayoutElement.fermata(
            subtype: "fermataAbove", origin: CGPoint(x: 40, y: 0), anchor: nil,
        )
        let shape = try #require(LayoutElementShape.shape(
            for: fermata, id: 0, xOffset: 0, metrics: metrics,
        ))
        let box = try #require(shape.bbox)
        #expect(box.width > 0)
        #expect(box.height > 0)
        // Origin is (40, 0), so the band is the raw offsets × sp.
        let offsets = FermataGlyphMetrics.above
        let expectedTop = offsets.topOffset * metrics.sp
        let expectedBottom = offsets.bottomOffset * metrics.sp
        #expect(
            abs(box.minY - expectedTop) < 0.5,
            "ink top \(box.minY), expected \(expectedTop)",
        )
        #expect(
            abs(box.maxY - expectedBottom) < 0.5,
            "ink bottom \(box.maxY), expected \(expectedBottom)",
        )
    }

    /// Mapping only. `staffRect` used to take `staffMidY` and derive
    /// the band as `staffMidY ∓ 2 sp`, and these two tests pinned
    /// that arithmetic; it now takes both edges ready-made, so all
    /// they can do is check that the two numbers reach the rect
    /// unaltered. The derivation moved to the caller —
    /// `LayoutEngine+SystemBuild.swift`'s `staffTopLocal` /
    /// `staffBottomLocal` — and is covered end to end by
    /// `StaffLineCountSkylineTests`.
    @Test func staffRectSpansTheStaffHeight() {
        let r = LayoutElementShape.staffRect(
            xMin: 0, xMax: 500, staffTop: 14, staffBottom: 42,
        )
        #expect(r.item.kind == .staff)
        #expect(r.rect.minY == 14)
        #expect(r.rect.maxY == 42)
        #expect(r.rect.width == 500)
    }

    /// A one-line staff's top and bottom line are the same line, so
    /// equal edges must yield a degenerate rect rather than a
    /// clamped or inverted one — `staffRect` computes its height
    /// through `max(0, …)`, and this is the row that reaches that
    /// branch.
    @Test func staffRectCollapsesOnAOneLineStaff() {
        let r = LayoutElementShape.staffRect(
            xMin: 0, xMax: 500, staffTop: 14, staffBottom: 14,
        )
        #expect(r.rect.minY == 14)
        #expect(r.rect.height == 0)
    }
}

@Suite("LayoutElementShape autoplaced elements")
struct LayoutElementAutoplacedShapeTests {
    private let _installFontMetrics = TestSupport.installFontMetrics
    private let metrics = StaffMetrics(staffSize: 28) // sp = 7

    /// A long rehearsal mark must produce a WIDER rect than a short
    /// one — the character-count estimate this replaces got CJK and
    /// wide labels badly wrong.
    @Test func rehearsalMarkWidthTracksMeasuredText() throws {
        func width(_ text: String) throws -> CGFloat {
            let el = LayoutElement.rehearsalMark(
                text: text, origin: CGPoint(x: 0, y: 0),
                frame: .rectangle, color: nil, measureIndex: 0,
            )
            let shape = try #require(LayoutElementShape.shape(
                for: el, id: 0, xOffset: 0, metrics: metrics,
            ))
            return try #require(shape.bbox).width
        }
        #expect(try width("A") < width("Chorus 1"))
        #expect(try width("A") > 0)
    }

    /// The frame padding is included, so a framed mark is wider and
    /// taller than an unframed one with the same text.
    @Test func rehearsalMarkFrameAddsPadding() throws {
        func box(_ frame: TextFrameType) throws -> CGRect {
            let el = LayoutElement.rehearsalMark(
                text: "A", origin: CGPoint(x: 0, y: 0),
                frame: frame, color: nil, measureIndex: 0,
            )
            let shape = try #require(LayoutElementShape.shape(
                for: el, id: 0, xOffset: 0, metrics: metrics,
            ))
            return try #require(shape.bbox)
        }
        let plain = try box(.none)
        let framed = try box(.rectangle)
        #expect(framed.width > plain.width)
        #expect(framed.height > plain.height)
    }

    /// `.bottomLeading` anchor: a staff text's typographic box — its
    /// hit box — sits ABOVE origin.y and starts AT origin.x, and its
    /// skyline shape is the ink drawn inside it.
    @Test func bottomLeadingAnchorPlacesRectAboveOrigin() throws {
        let el = LayoutElement.staffText(
            text: "dolce", origin: CGPoint(x: 30, y: 10),
            color: nil, style: .staffText, anchor: nil,
        )
        let box = try #require(LayoutElementShape.staffTextBoxRect(for: el, metrics: metrics))
        #expect(abs(box.maxY - 10) < 0.01)
        #expect(abs(box.minX - 30) < 0.01)
        let shape = try #require(LayoutElementShape.shape(
            for: el, id: 0, xOffset: 0, metrics: metrics,
        ))
        let ink = try #require(TextInkGeometry.rects(for: el, metrics: metrics)?.first)
        let sky = try #require(shape.bbox)
        #expect(abs(sky.minX - ink.minX) < 0.01 && abs(sky.maxX - ink.maxX) < 0.01)
        #expect(abs(sky.minY - ink.minY) < 0.01 && abs(sky.maxY - ink.maxY) < 0.01)
        #expect(ink.maxY < box.maxY && ink.minY > box.minY)
    }

    /// `.center` anchor (lyrics): the rect straddles origin on both
    /// axes.
    @Test func centerAnchorStraddlesOrigin() throws {
        let el = LayoutElement.textMark(
            kind: .lyrics(color: nil), text: "sing",
            origin: CGPoint(x: 50, y: 60),
        )
        let shape = try #require(LayoutElementShape.shape(
            for: el, id: 0, xOffset: 0, metrics: metrics,
        ))
        let box = try #require(shape.bbox)
        #expect(box.minX < 50 && box.maxX > 50)
        #expect(box.minY < 60 && box.maxY > 60)
    }

    /// Tempo ink comes from the typeset runs: it starts at origin.x,
    /// straddles origin.y, and the Bravura beat glyph counts
    /// toward the width.
    @Test func tempoInkUsesTypesetRunWidths() throws {
        let el = LayoutElement.textMark(
            kind: .tempo(anchor: nil), text: "\u{E1D5} = 120",
            origin: CGPoint(x: 20, y: -14),
        )
        let shape = try #require(LayoutElementShape.shape(
            for: el, id: 0, xOffset: 0, metrics: metrics,
        ))
        let box = try #require(shape.bbox)
        #expect(abs(box.minX - 20) < 0.01)
        #expect(box.minY < -14 && box.maxY > -14)
        #expect(box.width > metrics.sp * 3)
    }

    @Test func harmonyRectUsesItsPrecomputedWidth() throws {
        let harmony = Harmony(name: "C", rootTpc: 14)
        let lh = LayoutHarmony(
            harmony: harmony, anchorX: 40, y: -18,
            runs: [], width: 33, anchor: nil,
        )
        let shape = try #require(LayoutElementShape.shape(
            for: .harmony(lh), id: 0, xOffset: 0, metrics: metrics,
        ))
        let box = try #require(shape.bbox)
        #expect(abs(box.width - 33) < 0.01)
        #expect(abs(box.minX - 40) < 0.01)
    }

    /// A dynamic's rect is its GLYPH INK, never Bravura's em box.
    ///
    /// Bravura reserves 2 em of ascent and 2 em of descent so that
    /// staff-relative glyphs fit inside one line box, so at the
    /// 4 sp dynamics size the em box is 16.1 sp tall against the
    /// 2.4 sp `mf` actually inks. The corpus scan caught it:
    /// a single `mf` claimed 8 sp of skyline above AND below its
    /// own origin and collided with the neighbouring staff's text.
    @Test func dynamicRectIsGlyphInkNotTheBravuraEmBox() throws {
        let el = LayoutElement.textMark(
            kind: .dynamic(anchor: nil), text: "mf",
            origin: CGPoint(x: 10, y: 40),
        )
        let shape = try #require(LayoutElementShape.shape(
            for: el, id: 0, xOffset: 0, metrics: metrics,
        ))
        let box = try #require(shape.bbox)
        #expect(abs(box.minX - 10) < 0.01)
        #expect(box.width > 0)
        // Ink (≈ 2.4 sp), not the 16.1 sp em box.
        #expect(box.height > metrics.sp * 0.5)
        #expect(box.height < metrics.sp * 4)
        // Pin the POSITION, not just the height: a band of the
        // right size measured off the wrong baseline would pass a
        // height-only check. A `.leadingCenter` anchor on a face
        // whose ascent equals its descent puts the baseline exactly
        // on origin.y, and `mf` inks 1.8 sp above it, with
        // Bravura's calligraphic `f` reaching 0.6 sp below.
        #expect(abs(box.minY - (40 - metrics.sp * 1.8)) < 0.5)
        #expect(abs(box.maxY - (40 + metrics.sp * 0.61)) < 0.5)
    }

    /// Tempo mixes an Edwin run with a Bravura beat glyph, so the
    /// same em-box trap applies to its glyph half: the union must
    /// use the glyph's measured ink, not Bravura's 4 em line box.
    ///
    /// It is the box of the runs every renderer draws (`LayoutRichText`), so the skyline and the page agree.
    ///
    /// The band's absolute position used to be Apple-only, because the
    /// union's edges are set by the EDWIN run's ascent and descent while the
    /// metrics table measured Bravura alone: a text face fell back to
    /// `StubFontMetricsProvider`'s 0.85 / 0.25 em, which put these two edges
    /// 0.7 pt out at this size. SMFT v4 measures Edwin too, so the CoreText
    /// provider and the table answer the same numbers and the whole test runs
    /// on every shape. That agreement is what the tight tolerance is for: it
    /// fails the moment one platform's text metrics drift from another's.
    @Test func tempoInkFromTypesetRunsDoesNotInheritTheBravuraEmBox() throws {
        let el = LayoutElement.textMark(
            kind: .tempo(anchor: nil), text: "\u{E1D5} = 120",
            origin: CGPoint(x: 20, y: -14),
        )
        let shape = try #require(LayoutElementShape.shape(
            for: el, id: 0, xOffset: 0, metrics: metrics,
        ))
        let box = try #require(shape.bbox)
        // The beat glyph reaches below the Edwin run's own
        // descent, so the union is taller than the text box…
        #expect(box.height > metrics.sp * 2)
        // …but nowhere near Bravura's 4 em (≈ 9.7 sp here).
        #expect(box.height < metrics.sp * 5)
        // The box is the typeset block's — the text's line box united with the glyph's ink, the glyph on the text's
        // baseline as MuseScore sets it — not Bravura's em box.
        let rich = LayoutRichText.tempoText("\u{E1D5} = 120", metrics: metrics)
        let expected = LayoutElementShape.textRect(rich: rich, origin: CGPoint(x: 20, y: -14), kind: .tempo)
        #expect(abs(box.minY - expected.minY) < 0.01)
        #expect(abs(box.maxY - expected.maxY) < 0.01)
    }

    @Test func melismaAndHyphenAreThinSpans() throws {
        let melisma = LayoutElement.lyricsMelisma(
            fromOrigin: CGPoint(x: 10, y: 70),
            toOrigin: CGPoint(x: 90, y: 70),
        )
        let shape = try #require(LayoutElementShape.shape(
            for: melisma, id: 0, xOffset: 0, metrics: metrics,
        ))
        let box = try #require(shape.bbox)
        #expect(box.width == 80)
        #expect(box.height > 0 && box.height < metrics.sp)
    }

    @Test func hairpinSpanCoversBothEndpoints() throws {
        let hairpin = LayoutElement.spannerSegment(
            kind: .hairpinOpen,
            fromOrigin: CGPoint(x: 10, y: 60),
            toOrigin: CGPoint(x: 100, y: 60),
            continuesLeft: false, continuesRight: false, text: "", anchor: nil,
        )
        let shape = try #require(LayoutElementShape.shape(
            for: hairpin, id: 0, xOffset: 5, metrics: metrics,
        ))
        let box = try #require(shape.bbox)
        #expect(box.minX == 15)
        #expect(box.maxX == 105)
        #expect(box.height > 0)
    }
}
