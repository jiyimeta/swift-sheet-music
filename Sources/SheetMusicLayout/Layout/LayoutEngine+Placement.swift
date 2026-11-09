// swiftlint:disable file_length
#if canImport(CoreGraphics)
    import CoreGraphics
#endif
import SheetMusicCore

/// A melisma that extends INTO a measure from an earlier measure.
/// The anchor measure (where the `<Lyrics>` element lives) is
/// handled inside `emitMelismaLine`; instances of this type describe
/// the left-hand continuation rule drawn on the following measures.
struct MelismaContinuation: Equatable {
    let voiceIndex: Int
    let verseIndex: Int
    var lyric = Lyric(text: "")
    /// Tick (within this measure's voice time) where the line
    /// terminates. Ignored when `continuesPastMeasure` is true.
    let endTick: Int
    /// The melisma spans all of this measure and keeps going into
    /// the next one — the rule should run through to the trailing
    /// barline (and beyond) so it meets up with the continuation
    /// line in the next measure without a visible gap.
    let continuesPastMeasure: Bool
}

/// Cacheable output of one staff's measure-local placement pass.
struct MeasurePlacement {
    let elements: [LayoutElement]
    let invisibleElements: [LayoutElement]
    let clef: NotatedClef
    let key: Int
    /// Index in `elements` of the generated trailing barline. `nil`
    /// when the source measure contained an explicit barline.
    let synthesizedEndBarLineIndex: Int?
    /// Elements drawn on a sibling staff — a chord or rest written here with a `staffMove`, the marks drawn with it,
    /// and the beam of a group that moved as a whole — by index in `elements`, each with its move. Placed in the
    /// target staff's own frame; `buildSystem` hands them to that staff's buffer (`relocateMovedElements`).
    var relocations: [Int: Int] = [:]
    /// The same for `invisibleElements`.
    var invisibleRelocations: [Int: Int] = [:]
    /// Beams whose members are drawn on two staves, left for `layOutCrossStaffBeams` once staff origins are known.
    var crossStaffBeams: [CrossStaffBeam] = []
}

extension LayoutEngine {
    /// Place elements of a measure in local measure coordinates.
    /// Returns the placed elements, updated clef / key context, and the
    /// synthesized trailing barline's index when one was needed.
    ///
    /// Layout strategy: non-timed leading elements (clef / key sig / time
    /// sig) are stacked left-to-right at fixed widths. Timed elements
    /// (chords and rests) are then positioned proportionally to their
    /// tick offset within the measure so the content fills the full
    /// stretched measure width.
    static func placeMeasureElements( // swiftlint:disable:this function_body_length
        measure: Measure,
        staffAddress: StaffAddress,
        measureIndex: Int,
        isPitchedStaff: Bool,
        width: CGFloat,
        metrics: StaffMetrics,
        options: ScoreViewOptions = ScoreViewOptions(),
        activeClef: NotatedClef,
        activeKey: Int = 0,
        lineGeometry: StaffLineGeometry,
        initialClefRawType: String? = nil,
        initialKeyForSynth: Int? = nil,
        headerSchedule: HeaderSchedule,
        tickColumns: [Int: CGFloat],
        division: Int,
        measureDuration: Fraction,
        drumLineMap: [Int: Int]? = nil,
        // The kit's own glyphs for its custom-headed drums, by pitch (`DrumsetEntry.noteheads`).
        drumNoteheads: [Int: DrumsetNoteheads] = [:],
        isLastMeasure: Bool = false,
        endsRepeat: Bool = false,
        isFirstSystem: Bool = false,
        incomingMelismas: [MelismaContinuation] = [],
        systemElements: [PositionedSystemElement] = [],
        textPlacementStyle: TextPlacementStyles = TextPlacementStyles(),
        // The score's chord-symbol case style: the string a chord symbol draws is measured here and in
        // `aggregatedTickWeights`, which must be given the same value.
        chordSymbolCase: ChordSymbolCaseStyle = .museScoreDefaults,
        maxAboveLyricVerse: Int = 0,
        drawsLeadingClef: Bool = true,
        followingClef: FollowingClef? = nil,
        // How many staves the part has: a fingering's default side looks at whether this is a grand staff's last.
        staffCountInPart: Int = 1,
        // The chord in the bar before that a breath at this bar's head follows, per voice (`barHeadBreathOwners`).
        barHeadBreathOwners: [Int?] = [],
        // The chords and rests of this bar drawn on a sibling staff (`LayoutEngine.movedChords`).
        movedChords: [VoiceSlot: MovedChordPlacement] = [:],
    ) -> MeasurePlacement {
        let staffMidY = metrics.staffHeight / 2 + metrics.sp * 2
        // Barlines are the one thing here measured against the staff's
        // OWN lines rather than the five-line reference frame
        // `staffMidY` establishes. `barLineSpanY` is relative to the
        // staff's top line, which in these coordinates sits at `sp * 2`.
        // For five lines this reduces to `staffMidY` ± 2 sp, i.e. the
        // former hardcoded span; a one-line staff instead gets ±2 sp
        // centered ON its single line, 2 sp higher than `staffMidY`.
        let barLineSpan = lineGeometry.barLineSpanY(sp: metrics.sp)
        let barLineMidY =
            metrics.sp * 2 + (barLineSpan.top + barLineSpan.bottom) / 2
        let barLineHalfHeight =
            (barLineSpan.bottom - barLineSpan.top) / 2
        /// Y for a clef glyph's reference line. Only the percussion
        /// clefs move with the line count — see
        /// `ClefGlyph.staffCenteringOffsetSp`.
        func clefY(rawType: String) -> CGFloat {
            staffMidY + metrics.sp * ClefGlyph.staffCenteringOffsetSp(
                for: NotatedClef(rawType: rawType),
                lineGeometry: lineGeometry,
            )
        }
        // MuseScore centers the time signature on the staff's own
        // height, exactly like the percussion clefs
        // (`TLayout`, `tlayout.cpp:6095`:
        // `yoff = spatium * (numOfLines - 1) * .5 * lineDist`), so a
        // one-line staff's C sits 2 sp above the five-line reference
        // middle rather than stranded below the single line.
        let timeSigY = staffMidY
            + metrics.sp * lineGeometry.centerOffsetSp
        // The line a rest centers on, before the voice and whole-rest
        // adjustments below. C++: `RestLayout::computeNaturalLine`
        // via `StaffLineGeometry.naturalRestLine`; `setPosY` measures
        // it down from the TOP line, which sits at `sp * 2` here.
        let restNaturalY = metrics.sp * 2
            + CGFloat(lineGeometry.naturalRestLine) * metrics.sp
        var out: [LayoutElement] = []
        // Parallel accumulator for hidden annotations that are still
        // laid out (because `options.showsInvisibleElements` is on) but
        // routed away from `out` so they don't print and don't affect
        // spacing / autoplace passes. See Task 0.7's `invisibleElements`.
        var invisibleOut: [LayoutElement] = []
        // Some voice ends the bar with a bar line of its own — shown or hidden — so none is synthesized there.
        var voiceEndsBar = false
        // Elements drawn with a moved chord that name no owner of their own — the beams of a group that moved as a
        // whole, a moved chord's fingerings and symbols — by index in `out` / `invisibleOut`, with the move; and the
        // beams across two staves.
        var movedExtraIndices: [Int: Int] = [:]
        var movedInvisibleExtraIndices: [Int: Int] = [:]
        var crossStaffBeams: [CrossStaffBeam] = []
        var currentClef = activeClef
        var currentKey = activeKey

        // The bar's own time-signature element, if any — the input `beamGroups` groups with; `nil` falls back to
        // `division`-based beats. Asked through `BeamGrouping.explicitTimeSignature` so the editor's beam-leader
        // lookup (`BeamGrouping.leader`) asks the identical question.
        let measureTimeSig = BeamGrouping.explicitTimeSignature(in: measure)
        // `measureDuration` is passed in from the caller, which derives
        // it via `[Measure].effectiveMeasureDurations()` so the
        // prevailing time signature carries forward across measures that
        // lack an explicit `<TimeSignature>` element. Used to resolve any
        // `.measure` rest via `NoteDuration.resolved(in:)`.
        // --- Should we synthesize a leading clef? ---
        //
        // MuseScore omits explicit `<Clef>` in the first measure when the
        // default is implied by the instrument (e.g. treble for voice,
        // percussion for drums). Callers pass the staff's default raw
        // type via `initialClefRawType` on the first system; if no
        // explicit `.clef(...)` leads the voice, we synthesize one so
        // the staff is readable.
        let synthesizeLeadingClef: Bool
        if let rawType = initialClefRawType,
           !firstVoiceStartsWithClef(measure: measure)
        {
            synthesizeLeadingClef = true
            currentClef = NotatedClef(rawType: rawType)
        } else {
            synthesizeLeadingClef = false
        }
        // --- Should we synthesize a leading key signature? ---
        //
        // At the start of a continuation system, engraving convention
        // redraws the currently active key signature even if the
        // measure itself has no explicit `<KeySig>`.  `activeKey`
        // carries the current concert key (positive = sharps, etc.);
        // `initialKeyForSynth` is non-nil when the caller asks for the
        // synthesis.  We skip when the key is 0 (C major — no glyph).
        let synthesizeLeadingKeySig: Bool
        if let keyForSynth = initialKeyForSynth,
           keyForSynth != 0,
           !firstVoiceHasLeadingKeySig(measure: measure)
        {
            synthesizeLeadingKeySig = true
        } else {
            synthesizeLeadingKeySig = false
        }

        // --- Pass 2: emit elements for each voice ---
        //
        // Two independent multi-voice checks:
        //
        //   `hasMultiChordVoices`  — more than one voice contains at
        //       least one chord.  Drives stem-direction forcing (voice
        //       0/2 up, 1/3 down) and skipping the whole-measure rest
        //       centering.  Matches MuseScore's `hasVoices()` for stem
        //       direction.
        //   `hasMultiContentVoices` — more than one voice has ANY
        //       timed content (chord OR rest).  Drives rest y-offset
        //       so a voice 1 that holds only rests still gets shifted
        //       below voice 0's melody line; and drives whole-rest
        //       tick anchoring so centering doesn't drop the rest
        //       onto a melody note.
        let voicesWithChords = measure.voices.count(where: { v in
            v.elements.contains {
                if case let .chord(c) = $0, !c.notes.isEmpty {
                    return true
                }
                return false
            }
        })
        let voicesWithContent = measure.voices.count(where: { v in
            v.elements.contains {
                if case .chord = $0 { return true }
                return false
            }
        })
        let hasMultiChordVoices = voicesWithChords > 1
        let hasMultiContentVoices = voicesWithContent > 1
        let isMultiVoice = hasMultiChordVoices

        var remainingSynthClef = synthesizeLeadingClef
        var remainingSynthKeySig = synthesizeLeadingKeySig
        // What a chord's trailing graces stand before: the staff's columns, in every voice. Read only for a chord that
        // has trailing graces, so a measure with none skips building them.
        let columnsOnStaff = hasTrailingGraces(measure)
            ? staffColumns(of: measure, measureDuration: measureDuration, division: division)
            : StaffColumns()
        for (voiceIdx, voice) in measure.voices.enumerated() {
            var tickCursor = 0
            var inHeader = true
            var voiceChordOutIndex: [Int: Int] = [:]
            // Tick of each emitted chord, keyed by its index in `out`.
            // Populated alongside `voiceChordOutIndex` so the post-
            // beaming fermata clearance pass can map a chord's actual
            // (post-beam) stemOrigin.y back to the tick whose skyline
            // the fermata used during its initial placement.
            var chordTickByOutIndex: [Int: Int] = [:]
            // Fermata anchors recorded during the main switch loop so
            // the post-beaming pass can re-clear each fermata against
            // the chord's actual (beam-driven) stem tip. The static
            // `voiceChordNorthByTick` / `…SouthByTick` maps used at
            // emission time only know about per-chord standalone stem
            // extensions, not the longer (or shorter) stems produced
            // by the beaming pass.
            var fermataPostProcessAnchors: [(
                outIndex: Int,
                anchorTick: Int?,
                isBelow: Bool,
            )] = []
            var expressionSnapAnchors: [ExpressionSnapAnchor] = []
            // Parallel mapping for rest members. Used by
            // `tupletLabel` so a rest in a tuplet still
            // contributes to the bracket's horizontal span.
            var voiceRestOutIndex: [Int: Int] = [:]
            // Per-verse trail used to drop hyphens between adjacent
            // syllables of the same word ("Pa-ra-di-so" → 3 dashes).
            // Mirrors MuseScore's `LyricsLayout::layoutDashes`: when
            // the previous syllable was `begin`/`middle` and the
            // current is `middle`/`end`, dashes fill the gap between
            // them. **Within-measure only, and deliberately so**: the
            // trail dies at the barline because a word spanning one
            // has to be measured across the whole SYSTEM, which is
            // where MuseScore segments its hyphen spanner and where
            // the dash count is computed. A per-measure emission of
            // that case would put a dash on each side of the barline
            // instead of one across it. `emitCrossMeasureLyricHyphens`
            // owns every pair this trail cannot see — see
            // `LayoutEngine+LyricHyphenSpans`.
            struct LyricTrail {
                let centerX: CGFloat
                let textWidth: CGFloat
                let lyricsY: CGFloat
                let syllabic: Syllabic
                let placement: TextPlacementMetadata
            }
            var previousLyric: [LyricRow: LyricTrail] = [:]
            // Pre-compute this voice's total ticks for the measure
            // so melisma emission can tell "ends inside" from
            // "crosses into next measure" without rescanning.
            let voiceTotalTicks: Int = voice.elements.reduce(0) { acc, el in
                switch el {
                case let .chord(c):
                    return acc + c.duration.resolved(in: measureDuration).ticks(division: division)
                default:
                    return acc
                }
            }

            // Forced stem direction for multi-voice measures.
            //
            // Drum staves additionally force the same voice-based rule
            // even when only one voice has chords: in MuseScore's
            // Drumset, every pitch carries a fixed `<voice>` (0/1) and
            // `<stem>` (up/down) that the input UI assigns at note
            // entry, so a properly authored drum measure has voice 0
            // chords intended for stem-up and voice 1 for stem-down
            // regardless of whether the other voice is currently
            // populated. The pitched-staff median rule would otherwise
            // flip stems on top-half drum lines (e.g. snare, mid toms).
            let isDrumStaff = drumLineMap != nil
            let forcedStem: StemDirection? = (isMultiVoice || isDrumStaff)
                ? (voiceIdx.isMultiple(of: 2) ? .up : .down)
                : nil
            // A chord that sets its own stem direction wins over `forcedStem` (`stemOverride`); a beam's settles in
            // the beaming pass below — except a beam across two staves, whose stems are known now and win over both.
            let voiceElements = voice.elements.values
            let crossBeamStems = movedChords.keys.contains { $0.voiceIndex == voiceIdx }
                ? Self.crossStaffBeamStems(
                    groups: beamGroups(
                        voice: voice, timeSignature: measureTimeSig, measureDuration: measureDuration,
                        division: division,
                    ),
                    voiceIndex: voiceIdx, movedChords: movedChords,
                )
                : [:]
            // Rest y offset when multiple voices coexist — even if the
            // second voice only carries rests, we still need to pull
            // them out of the way of voice 0's melody.
            let restVoiceOffset: CGFloat = hasMultiContentVoices
                ? (
                    voiceIdx.isMultiple(of: 2)
                        ? -metrics.sp * 2
                        : metrics.sp * 2
                )
                : 0

            // Per-tick south-skyline of chords in this voice — the
            // visual lowest Y of the chord's noteheads (and stem,
            // for stem-down). Used to push dynamics below low
            // chords so the glyph doesn't sit on top of ledger-line
            // noteheads. Mirrors MuseScore's autoplace, where a
            // Dynamic below the staff nudges its Y until it clears
            // the chord skyline at the same segment plus
            // `Sid::dynamicsMinDistance` (≈ 0.5 sp).
            let voiceChordSouthByTick: [Int: CGFloat] = {
                var map: [Int: CGFloat] = [:]
                var t = 0
                for (elementIndex, el) in voiceElements.enumerated() {
                    guard case let .chord(chord) = el else { continue }
                    let ticks = chord.duration.resolved(in: measureDuration).ticks(division: division)
                    defer { t += ticks }
                    guard !chord.notes.isEmpty else { continue }
                    // A chord drawn on a sibling staff is not in this staff's skyline (`ChordLayout`, vStaffIdx).
                    guard movedChords[VoiceSlot(voiceIndex: voiceIdx, elementIndex: elementIndex)] == nil
                    else { continue }
                    let steps: [Int] = chord.notes.map { note in
                        if let drumLine = drumLineMap?[note.pitch] {
                            return 4 - drumLine
                        }
                        return PitchStaffPosition.step(
                            midiPitch: note.pitch, tpc: note.tpc,
                            clef: currentClef,
                        ).step
                    }
                    guard let lowestStep = steps.min() else { continue }
                    let lowestNoteY = staffMidY
                        - CGFloat(lowestStep) * metrics.sp / 2
                    var south = lowestNoteY + metrics.sp * 0.5
                    let stemDir = Self.stemOverride(ofChordAt: elementIndex, in: voiceElements) ?? forcedStem
                        ?? StemDirectionRule.direction(for: steps)
                    // Stem-down on a low chord (typical of voice 2 in
                    // a piano grand staff) extends below the lowest
                    // notehead by `defaultStemLength` measured from
                    // the HIGHEST note's center, mirroring
                    // `StemRenderer`.
                    if stemDir == .down, let highestStep = steps.max() {
                        let highestNoteY = staffMidY
                            - CGFloat(highestStep) * metrics.sp / 2
                        let stemEnd = highestNoteY
                            + metrics.defaultStemLength
                        south = max(south, stemEnd)
                    }
                    map[t] = max(map[t] ?? -.infinity, south)
                }
                return map
            }()

            // Per-tick north-skyline of chords in this voice — the
            // visual highest Y (smallest value) of the chord's
            // noteheads (and stem, for stem-up). Used to push fermata
            // glyphs above the chord so the SMuFL glyph clears
            // ledger-line noteheads, stem-up endpoints, flags, and
            // beams. Mirrors MuseScore's autoplace, where a Fermata
            // above the staff nudges its Y until it clears the
            // chord's north skyline at the same segment.
            let voiceChordNorthByTick: [Int: CGFloat] = {
                var map: [Int: CGFloat] = [:]
                var t = 0
                for (elementIndex, el) in voiceElements.enumerated() {
                    guard case let .chord(chord) = el else { continue }
                    let ticks = chord.duration.resolved(in: measureDuration).ticks(division: division)
                    defer { t += ticks }
                    guard !chord.notes.isEmpty else { continue }
                    guard movedChords[VoiceSlot(voiceIndex: voiceIdx, elementIndex: elementIndex)] == nil
                    else { continue }
                    let steps: [Int] = chord.notes.map { note in
                        if let drumLine = drumLineMap?[note.pitch] {
                            return 4 - drumLine
                        }
                        return PitchStaffPosition.step(
                            midiPitch: note.pitch, tpc: note.tpc,
                            clef: currentClef,
                        ).step
                    }
                    guard let highestStep = steps.max() else { continue }
                    let highestNoteY = staffMidY
                        - CGFloat(highestStep) * metrics.sp / 2
                    var north = highestNoteY - metrics.sp * 0.5
                    let stemDir = Self.stemOverride(ofChordAt: elementIndex, in: voiceElements) ?? forcedStem
                        ?? StemDirectionRule.direction(for: steps)
                    // Stem-up on a high chord extends above the
                    // highest notehead by `defaultStemLength`
                    // measured from the LOWEST note's center,
                    // mirroring `StemRenderer`. A flag/beam adds
                    // ~0.5 sp of further vertical extent which the
                    // existing 0.5 sp buffer subsumes for v1.
                    if stemDir == .up, let lowestStep = steps.min() {
                        let lowestNoteY = staffMidY
                            - CGFloat(lowestStep) * metrics.sp / 2
                        let stemEnd = lowestNoteY
                            - metrics.defaultStemLength
                        north = min(north, stemEnd)
                    }
                    map[t] = min(map[t] ?? .infinity, north)
                }
                return map
            }()

            // Emit the synthesized leading clef exactly once, at the top
            // of the first voice to process it.
            if remainingSynthClef, let rawType = initialClefRawType {
                // **A continuation system's clef names the bar it is drawn at the head of, not the declaration
                // it redraws.** MuseScore's rule for a system-head clef (`EditClef::undoChangeClef` takes the
                // `moveClef` path for one): a change made through this glyph starts a new clef HERE, so the
                // systems before it keep the clef they were reading, and each system's restatement selects and
                // tints on its own. Naming the declaration instead — which this did until 2026-09-18 — meant
                // editing the clef on system four rewrote bar 0 and repainted every earlier system with it.
                //
                // Bar 0 is the exception and keeps `.staffDefault`: nothing precedes it, so its synthesized
                // glyph IS the staff's opening clef, which `SetStaffDefaultClef` is the command for.
                let synthAnchor: ClefAnchor = measureIndex == 0
                    ? .staffDefault(staffAddress)
                    : .restatement(staff: staffAddress, measureIndex: measureIndex)
                out.append(.clef(
                    rawType: rawType,
                    origin: CGPoint(
                        x: headerSchedule.clefX,
                        y: clefY(rawType: rawType),
                    ),
                    anchor: synthAnchor,
                ))
                remainingSynthClef = false
            }
            // Emit the synthesized leading key signature once, after
            // the clef column.
            if remainingSynthKeySig, let k = initialKeyForSynth {
                // `currentClef` is already right when the leading clef
                // was synthesized too; when the measure carries an
                // explicit one it hasn't been walked yet.
                let clef = firstVoiceLeadingClefRawType(measure: measure)
                    .map(NotatedClef.init(rawType:)) ?? currentClef
                // No naturals: this is a system-head REDRAW of the key
                // already in force, not a change. `synthesizeLeadingKeySig`
                // is false for a key of 0 anyway, so there is never
                // anything to cancel here.
                out.append(.keySignature(
                    sharps: max(0, k),
                    flats: max(0, -k),
                    clef: clef,
                    origin: CGPoint(
                        x: headerSchedule.keySigX, y: staffMidY,
                    ),
                    // Same rule the synthesized clef above follows: a system-head redraw names the bar it is
                    // drawn in, so `SetKeySignature` through it declares the key HERE — MuseScore's `KeySig
                    // ::drop`, which adds a key change at the clicked glyph's tick — and the bars before the
                    // break keep what they declared. Unpitched staves are left unaddressed, as their explicit
                    // declarations are (`SetKeySignature` writes pitched staves only).
                    identity: isPitchedStaff
                        ? .keySignature(measureIndex: measureIndex, staff: staffAddress) : nil,
                ))
                remainingSynthKeySig = false
            }

            /// x-coordinate for a timed element starting at `tick`.
            /// Always consults the shared per-measure `tickColumns` map
            /// so notes at the same tick across different staves or
            /// voices land at exactly the same x — MuseScore's segment
            /// alignment.
            func timedX(atTick tick: Int) -> CGFloat {
                tickColumns[tick]
                    ?? (headerSchedule.contentStartX + metrics.sp)
            }

            // Tick where the most recently emitted chord BEGAN. Used
            // by the fermata case to look up the north/south skyline
            // when no following chord exists in the same voice.
            var lastEmittedChordTick: Int?

            /// Emit the syllables under the chord or rest at `elementIndex`, centered on `x`: the syllable text, the
            /// hyphens back to the previous syllable of each verse, and (if the lyric extends beyond this chord) a
            /// melisma rule that stretches to the end of the last note it covers.
            ///
            /// A rest carries lyrics as a chord does — MuseScore anchors them to any `ChordRest`. Its `x` is the rest's
            /// own x, which under a full-measure rest is the middle of the bar, not the bar's first column. MuseScore
            /// lays the syllable out relative to its rest while the rest still stands at its segment
            /// (`RestLayout::layoutRest` resets its x to 0, then `LyricsLayout::layout` negates that 0); only
            /// afterwards does `MeasureLayout` center the full-measure rest, and the syllable moves with it.
            func emitLyrics( // swiftlint:disable:this function_body_length
                of chord: Chord, elementIndex: Int, x chordX: CGFloat, chordTicks: Int,
            ) {
                // Use the voice's pre-computed max south-driven
                // Y so every chord in the measure shares the
                // same lyric center (within-measure horizontal
                // alignment). The system-wide post-pass in
                // `LayoutEngine.layout` then aligns this Y
                // across measures of the same system.
                let lyricAnchor = VoiceElementID(
                    staff: staffAddress,
                    measureIndex: measureIndex,
                    voiceIndex: voiceIdx,
                    elementIndex: elementIndex,
                )
                for (verseIdx, lyric) in chord.lyrics.enumerated() {
                    let side = textPlacementStyle.side(for: .lyrics, element: lyric.elementProperties)
                    let placement = TextPlacementMetadata(
                        side: side,
                        autoplace: lyric.elementProperties.autoplace ?? true,
                        verse: verseIdx,
                        staff: staffAddress,
                        lyricAnchorCorrectionY: Double(lyricAnchorCorrectionY(
                            lyric: lyric, style: textPlacementStyle, metrics: metrics,
                        )),
                    )
                    let row = LyricRow(side: side, verse: verseIdx)
                    let origin = lyricOrigin(
                        lyric: lyric, verse: verseIdx, maxAboveVerse: maxAboveLyricVerse,
                        style: textPlacementStyle, x: chordX, lineGeometry: lineGeometry, metrics: metrics,
                    )
                    // A host that hides lyrics loses the WHOLE row:
                    // syllable, hyphens and melisma rule alike, because
                    // every decoration below is emitted only alongside a
                    // syllable that reached this point (the incoming
                    // continuations from an earlier measure are gated on
                    // the same flag where they are emitted). Nothing is
                    // routed to `invisibleOut` either — this is a display
                    // choice by the host, not the element's own `visible`
                    // flag, so `showsInvisibleElements` must not bring it
                    // back.
                    guard options.lyricsVisible else { break }
                    // A syllable of symbols alone has empty plain text and still prints: its runs do.
                    let rich = Self.lyricRichText(lyric, metrics: metrics)
                    guard !lyric.text.isEmpty || rich != nil else { continue }
                    let textWidth = Self.lyricsTextWidth(
                        lyric.text, properties: lyric.properties, rich: rich, metrics: metrics,
                    )
                    // A side change interrupts this verse's trail; it must not reconnect
                    // to an earlier syllable if a later syllable returns to that side.
                    previousLyric.removeValue(forKey: LyricRow(
                        side: side == .above ? .below : .above,
                        verse: verseIdx,
                    ))
                    // Hidden lyrics: drop entirely when toggle is
                    // off (print-by-default); when toggle is on
                    // route the syllable text to `invisibleOut`
                    // (NOT `out`) so the hidden glyph is exposed
                    // for invisible-overlay rendering but does not
                    // print. Decorations (hyphens / melisma rule)
                    // are NOT emitted for hidden lyrics — they
                    // would otherwise dangle visually without their
                    // anchor syllable. The `previousLyric` trail is
                    // still updated so a following visible
                    // syllable in the same verse hyphenates from
                    // the hidden lyric's slot rather than reaching
                    // back to an earlier visible syllable.
                    guard lyric.visible || options.showsInvisibleElements
                    else {
                        previousLyric[row] = LyricTrail(
                            centerX: origin.x,
                            textWidth: textWidth,
                            lyricsY: origin.y,
                            syllabic: lyric.syllabic,
                            placement: placement,
                        )
                        continue
                    }
                    // Verse stride 1.7 sp keeps multi-verse
                    // stacks compact while still clearing
                    // ascender/descender overlap between
                    // adjacent verse lines (≈
                    // `Sid::lyricsLineHeight = 1.0` × font
                    // height).
                    let lyricsY = origin.y
                    let lyricElement = LayoutElement.textMark(
                        kind: .lyrics(
                            color: lyric.elementProperties.color,
                            verse: verseIdx,
                            anchor: lyricAnchor,
                            placement: placement,
                            properties: lyric.properties.fontOverrides,
                        ),
                        text: lyric.text,
                        origin: origin,
                        richText: rich,
                    )
                    if lyric.visible {
                        out.append(lyricElement)
                    } else {
                        invisibleOut.append(lyricElement)
                    }
                    // Hyphens between this syllable and the
                    // previous one in the same verse. Only the
                    // CURRENT syllable must be visible; the
                    // previous endpoint may have been a hidden
                    // lyric, whose early `continue` above still
                    // recorded it in `previousLyric` — the hyphen
                    // then starts from the hidden lyric's slot
                    // (see the hidden-lyrics comment above).
                    if lyric.visible,
                       let prev = previousLyric[row],
                       connectsWithHyphen(
                           prev: prev.syllabic,
                           curr: lyric.syllabic,
                       )
                    {
                        let prevRight = prev.centerX
                            + prev.textWidth / 2
                            + metrics.sp * lyricsDashPadSp
                        let currLeft = origin.x - textWidth / 2
                            - metrics.sp * lyricsDashPadSp
                        emitLyricHyphens(
                            fromX: prevRight,
                            toX: currLeft,
                            y: prev.lyricsY,
                            placement: prev.placement,
                            metrics: metrics,
                            out: &out,
                        )
                    }
                    previousLyric[row] = LyricTrail(
                        centerX: origin.x,
                        textWidth: textWidth,
                        lyricsY: lyricsY,
                        syllabic: lyric.syllabic,
                        placement: placement,
                    )
                    // `<ticks>N</ticks>` in MuseScore marks a
                    // melisma whose visual rule reaches the
                    // chord that starts at `anchor.tick + N`.
                    // Any positive value means "draw a melisma
                    // line up to that target chord" — even when
                    // it equals the anchor chord's own duration
                    // (in which case the target is whatever
                    // chord follows the anchor).
                    if lyric.visible, lyric.ticks > 0 {
                        // `>=`: a melisma that lands exactly on
                        // the barline still needs to extend past
                        // it so the boundary-cap continuation in
                        // the next measure (see
                        // `appendContinuations`) meets it.
                        let continuesPastMeasure =
                            tickCursor + lyric.ticks
                                >= voiceTotalTicks
                        // Drop the rule down to roughly the
                        // underscore baseline of the lyric font
                        // (~`sp * 0.9` below the center anchor
                        // we use for the syllable text). Matches
                        // MuseScore's "at baseline + underline
                        // offset" placement, see
                        // `melismaLineYOffset` below.
                        let melismaLineY = lyricsY
                            + Self.melismaLineYOffset(sp: metrics.sp)
                        emitMelismaLine(
                            chordX: origin.x,
                            lyricWidth: textWidth,
                            lyricTicks: lyric.ticks,
                            lyricsY: melismaLineY,
                            tickCursor: tickCursor,
                            chordTicks: chordTicks,
                            tickColumns: tickColumns,
                            headerContentStartX:
                            headerSchedule.contentStartX,
                            measureWidth: width,
                            continuesPastMeasure: continuesPastMeasure,
                            placement: placement,
                            metrics: metrics,
                            out: &out,
                        )
                    }
                }
            }

            // Match SetKeySignature's leading signature prefix, not the geometry's tick-zero header.
            let signaturePrefixCount = voice.elements.prefix {
                switch $0 {
                case .clef, .keySignature, .timeSignature: true
                default: false
                }
            }.count
            // SetBarLine replaces only the last barline after voice zero's last chord or rest.
            let lastTimedIndex = voice.elements.lastIndex { if case .chord = $0 { true } else { false } } ?? -1
            let editableBarIndex = voiceIdx == 0 ? voice.elements.indices.last { index in
                index > lastTimedIndex && { if case .barLine = voice.elements[index] { true } else { false } }()
            } : nil

            for (voiceElemIdx, el) in voice.elements.enumerated() {
                let elementAddress = VoiceElementID(
                    staff: staffAddress, measureIndex: measureIndex,
                    voiceIndex: voiceIdx, elementIndex: voiceElemIdx,
                )
                switch el {
                case let .clef(clef):
                    // Slot-preservation: `currentClef` MUST be updated
                    // even when the clef is hidden — pitch / accidental
                    // / stem-direction passes downstream key off the
                    // active clef regardless of glyph visibility. Only
                    // the visual emission is routed by `.visible`.
                    currentClef = NotatedClef(rawType: clef.concertClefType)
                    guard clef.visible || options.showsInvisibleElements
                    else { break }
                    // A clef the bar opens with, mid-system, is drawn by
                    // the bar before, before its barline
                    // (`LayoutEngine+BarlineClef`).
                    if inHeader, voiceIdx == 0, !drawsLeadingClef { break }
                    // Past the bar's first chord or rest a clef is drawn
                    // small, as MuseScore draws it. Mid-bar it stands
                    // BEFORE the column it precedes, clear of that chord's
                    // accidentals — the room `aggregatedTickWeights`
                    // reserved for it. After the bar's last chord or rest
                    // there is no column ahead: it stands before the
                    // barline, in the room the measure keeps after its
                    // content (`TickAggregate.trailingClefWidth`). A clef's
                    // origin is its glyph's center.
                    let nextChord = voice.elements.values[(voiceElemIdx + 1)...].lazy.compactMap {
                        if case let .chord(chord) = $0 { chord } else { nil }
                    }.first
                    let clefMag: CGFloat = inHeader ? 1 : smallClefMag
                    let clefX: CGFloat = if inHeader {
                        headerSchedule.clefX
                    } else if let nextChord {
                        timedX(atTick: tickCursor) - midMeasureClefOffset(
                            rawType: clef.concertClefType, before: nextChord,
                            graceNoteMag: options.graceNoteMag, metrics: metrics,
                        )
                    } else {
                        width - metrics.sp / 2 - clefBarlineDistanceSp * metrics.sp
                            - smallClefAdvance(rawType: clef.concertClefType, metrics: metrics) / 2
                    }
                    let veID = VoiceElementID(
                        staff: staffAddress,
                        measureIndex: measureIndex,
                        voiceIndex: voiceIdx,
                        elementIndex: voiceElemIdx,
                    )
                    let element = LayoutElement.clef(
                        rawType: clef.concertClefType,
                        origin: CGPoint(
                            x: clefX,
                            y: clefY(rawType: clef.concertClefType),
                        ),
                        anchor: .explicit(veID),
                        mag: clefMag,
                    )
                    if clef.visible {
                        out.append(element)
                    } else {
                        invisibleOut.append(element)
                    }
                case let .keySignature(key):
                    // Cancellation naturals read the key this explicit
                    // signature RETIRES, so capture it before the
                    // slot-preservation update below overwrites it.
                    // Both emission paths — the measure head and the
                    // mid-measure `timedX` column — go through here.
                    let retiredKey = currentKey
                    // Slot-preservation: `currentKey` is the active
                    // signature for accidental rendering downstream;
                    // update it regardless of glyph visibility.
                    currentKey = key.concertKey
                    guard key.visible || options.showsInvisibleElements
                    else { break }
                    let keyX = inHeader ? headerSchedule.keySigX : timedX(atTick: tickCursor)
                    let element = LayoutElement.keySignature(
                        sharps: max(0, key.concertKey),
                        flats: max(0, -key.concertKey),
                        clef: currentClef,
                        naturals: KeySignatureSteps.cancellationNaturals(
                            priorKey: retiredKey,
                            newKey: key.concertKey,
                            clef: currentClef,
                        ),
                        origin: CGPoint(x: keyX, y: staffMidY),
                        identity: isPitchedStaff && voiceIdx == 0 && voiceElemIdx < signaturePrefixCount
                            ? .keySignature(measureIndex: measureIndex, staff: staffAddress) : nil,
                    )
                    if key.visible {
                        out.append(element)
                    } else {
                        invisibleOut.append(element)
                    }
                case let .timeSignature(ts):
                    guard ts.visible || options.showsInvisibleElements
                    else { break }
                    let tsX = inHeader ? headerSchedule.timeSigX : timedX(atTick: tickCursor)
                    let element = LayoutElement.timeSignature(
                        numerator: ts.numerator,
                        denominator: ts.denominator,
                        symbol: ts.symbol,
                        origin: CGPoint(x: tsX, y: timeSigY),
                        identity: .timeSignature(measureIndex: measureIndex, staff: staffAddress),
                    )
                    if ts.visible {
                        out.append(element)
                    } else {
                        invisibleOut.append(element)
                    }
                case let .barLine(b):
                    if voiceElemIdx > lastTimedIndex { voiceEndsBar = true }
                    guard b.visible || options.showsInvisibleElements
                    else { break }
                    // A trailing `<BarLine>` appears AFTER the voice's
                    // last chord/rest, so `tickCursor` sits at the
                    // measure's end tick. `tickColumns` only carries
                    // entries for ticks that host content, so end-tick
                    // lookups miss — falling back through `timedX`
                    // would land the bar at `contentStartX + sp`
                    // (the start of the measure body). Mirror the
                    // implicit-trailing-barline path and pin the bar
                    // to `width - sp/2` whenever the cursor sits on
                    // a non-content tick. Mid-measure bars (rare)
                    // still resolve via `tickColumns`.
                    let barX: CGFloat
                    if inHeader {
                        barX = metrics.sp
                    } else if let columnX = tickColumns[tickCursor] {
                        barX = columnX
                    } else {
                        barX = width - metrics.sp / 2
                    }
                    let element = LayoutElement.barLine(
                        subtype: b.subtype,
                        origin: CGPoint(x: barX, y: barLineMidY),
                        halfHeight: barLineHalfHeight,
                        measureIndex: voiceElemIdx == editableBarIndex ? measureIndex : nil,
                        role: .explicit,
                    )
                    if b.visible {
                        out.append(element)
                    } else {
                        invisibleOut.append(element)
                    }
                case let .chord(r) where r.notes.isEmpty:
                    inHeader = false
                    // A full-measure rest takes the breve rest in a bar of two whole notes or more
                    // (`measureRestBase(in:)`); the renderers learn that from `LayoutMeasure.measureRestsAreBreves`.
                    let (restBase, _) = r.duration == .measure
                        ? (Self.measureRestBase(in: measureDuration), 0)
                        : DurationInterpretation.split(r.duration)
                    // Rests sit on the staff's NATURAL line
                    // (`restNaturalY`): the middle line of a five-line
                    // staff, the single line of a one-line one. In
                    // multi-voice mode, offset by restVoiceOffset so
                    // voices don't overlap.
                    //
                    // A whole rest additionally hangs one line above —
                    // but only where MuseScore says so. That rule reads
                    // the line count and the voice offset together
                    // (`wholeRestLineMove`), and on a one-line staff it
                    // does NOT apply: the rest stays on the single
                    // line, which is also what keeps `needsLeger` below
                    // false and so draws `restWhole` rather than
                    // `restWholeLegerLine`.
                    let restY: CGFloat
                    switch restBase {
                    case .whole:
                        let move = lineGeometry.wholeRestLineMove(
                            voiceOffsetLines: Int(
                                (restVoiceOffset / metrics.sp).rounded(),
                            ),
                        )
                        restY = restNaturalY
                            + CGFloat(move) * metrics.sp
                            + restVoiceOffset
                    case .breve:
                        // MuseScore moves a breve rest one line down on a one-line staff only
                        // (`RestLayout::computeWholeOrBreveRestOffset`).
                        let move: CGFloat = lineGeometry.lineCount == 1 ? 1 : 0
                        restY = restNaturalY + move * metrics.sp + restVoiceOffset
                    default:
                        restY = restNaturalY + restVoiceOffset
                    }
                    // Center only true measure-fill markers
                    // (`NoteDuration.measure`). Typed `.whole`
                    // rests carry an explicit duration and sit on
                    // their start beat — MuseScore's data model:
                    // a "centered" rest in any voice is authored as
                    // `<durationType>measure</…>`, not
                    // `<durationType>whole</…>`. With
                    // `NoteDuration.measure` present in the model,
                    // this distinction is honored.
                    let isMeasureRest: Bool = {
                        if case .measure = r.duration { return true }
                        return false
                    }()
                    let restX: CGFloat
                    if isMeasureRest {
                        // Center the rest in the measure's chord
                        // area: midpoint of [contentStart,
                        // width − trailingPadding]. Must track
                        // `TickAggregate.trailingGap` — otherwise the
                        // rest drifts off-center whenever it is tuned —
                        // including the room a clef after the rest — or
                        // the next bar's opening clef — keeps before the
                        // barline.
                        let followingWidth = followingClef.map {
                            $0.visible ? barEndClefWidth(rawType: $0.rawType, metrics: metrics) : 0
                        } ?? 0
                        let trailingPad = metrics.sp
                            + max(barEndClefWidth(in: voice, metrics: metrics), followingWidth)
                        let edgeSum = headerSchedule.contentStartX
                            + width - trailingPad
                        restX = edgeSum / 2
                    } else {
                        restX = timedX(atTick: tickCursor)
                    }
                    let restID = RestID(
                        staff: staffAddress,
                        measureIndex: measureIndex,
                        voiceIndex: voiceIdx,
                        elementIndex: voiceElemIdx,
                    )
                    // Staff lines span y = sp*2 (top) to y = sp*6
                    // (bottom). When a whole / half rest lands
                    // outside that range — e.g. voice-2 whole
                    // rest pushed below the staff — MuseScore
                    // draws its leger-line variant glyph so the
                    // rest comes with its own short stroke.
                    let staffTopLocal = metrics.sp * 2
                    let staffBottomLocal = metrics.sp * 2
                        + metrics.staffHeight
                    // The breve rest has its leger-line variant too (`Rest::getSymbol`).
                    let hasLegerVariant = restBase == .breve
                        || restBase == .whole
                        || restBase == .half
                    let isOutsideStaff = restY < staffTopLocal
                        || restY > staffBottomLocal
                    let needsLeger = hasLegerVariant && isOutsideStaff
                    let restElement = LayoutElement.rest(
                        duration: r.duration,
                        origin: CGPoint(x: restX, y: restY),
                        voiceIndex: voiceIdx,
                        restID: restID,
                        hasLegerLine: needsLeger,
                    )
                    // Visibility: a `Chord` with empty notes is the
                    // rest case (an actual rest, not a chord). Hidden
                    // rests are routed by `chord.visible`; the slot is
                    // preserved by the unconditional `tickCursor`
                    // advance below.
                    //
                    // A rest in the first voice of a measure-repeat group's bar stands under the group's sign and is
                    // never shown — MuseScore's own "these rests are not shown" (`navigate.cpp`,
                    // `skipMeasureRepeatRests`) — so it is not drawn even with invisible elements showing. Every bar
                    // of the group, not only the later ones: MuseScore anchors a 2- or 4-bar group's sign in a middle
                    // bar, leaving the rest in bar 1, and a bar holding the sign next to a stray rest has to show the
                    // sign alone.
                    if voiceIdx == 0, measure.measureRepeatCount != nil {
                        // Not drawn; the tick still advances below.
                    } else if r.visible {
                        voiceRestOutIndex[voiceElemIdx] = out.count
                        out.append(restElement)
                    } else if options.showsInvisibleElements {
                        // Route the hidden rest into the invisible
                        // accumulator. Do NOT register
                        // `voiceRestOutIndex` for invisibleOut entries —
                        // downstream tuplet / etc. passes index `out`
                        // only. A hidden rest doesn't visually
                        // contribute to a tuplet bracket; acceptable v1.
                        invisibleOut.append(restElement)
                    }
                    // else: toggle off + hidden — skip emission. Slot
                    // is preserved by the unconditional tick advance
                    // below.
                    // The rest's syllables, under the rest (`emitLyrics`) — for a full-measure rest under the centered
                    // glyph, as MuseScore draws them. Their own `visible` decides, as under a chord, not the rest's.
                    let restTicks = r.duration.resolved(in: measureDuration).ticks(division: division)
                    emitLyrics(of: r, elementIndex: voiceElemIdx, x: restX, chordTicks: restTicks)
                    tickCursor += restTicks
                case let .chord(chord):
                    inHeader = false
                    // Every element at a shared tick lives at the same
                    // x. Flag glyphs extend ~1 sp to the right of the
                    // stem, but that's a visual-only concern — shifting
                    // the notehead itself would desynchronise flagged
                    // chords from rests (and from notes in other
                    // voices) that share the same tick.
                    let chordX = timedX(atTick: tickCursor)
                    // A chord drawn on a sibling staff reads that staff's clef, and is placed in its frame — the
                    // frame every staff shares here (top line at `sp * 2`) — so `buildSystem` can hand it over as is.
                    let moved = movedChords[VoiceSlot(voiceIndex: voiceIdx, elementIndex: voiceElemIdx)]
                    let preliminaryNotes = chord.notes.enumerated().map { noteIdx, note -> LayoutChordNote in
                        // For percussion staves, use the drum map's
                        // <line> value to position the notehead
                        // instead of the pitched diatonic formula.
                        // MuseScore line L maps to step = 4 − L
                        // (line 0 = top = step +4, line 4 = middle
                        // = step 0, line 8 = bottom = step −4).
                        let step: Int
                        if let drumLine = drumLineMap?[note.pitch] {
                            step = 4 - drumLine
                        } else {
                            step = PitchStaffPosition.step(
                                midiPitch: note.pitch, tpc: note.tpc,
                                clef: moved?.clef ?? currentClef,
                            ).step
                        }
                        let y = staffMidY - CGFloat(step) * metrics.sp / 2
                        let id = NoteID(
                            staff: staffAddress,
                            measureIndex: measureIndex,
                            voiceIndex: voiceIdx,
                            elementIndex: voiceElemIdx,
                            noteIndexInChord: noteIdx,
                        )
                        return LayoutChordNote(
                            noteID: id,
                            step: step,
                            accidental: note.accidental,
                            origin: CGPoint(x: chordX, y: y),
                            tieForward: note.tieForward,
                            tieBack: note.tieBack,
                            hasGlissando: note.glissando != nil,
                            headType: note.headType,
                            // Pure "source hidden" flag — renderers
                            // consult `LayoutSystem.showsInvisibleElements`
                            // to decide whether to gray or skip per-note.
                            isInvisible: !note.visible,
                            color: note.elementProperties.color,
                            accidentalBracket: note.accidentalBracket,
                            parentheses: note.parentheses,
                            kitNoteheads: kitNoteheads(of: note, in: drumNoteheads),
                        )
                    }
                    let stem = crossBeamStems[voiceElemIdx]
                        ?? Self.stemOverride(ofChordAt: voiceElemIdx, in: voiceElements) ?? forcedStem
                        ?? Self.movedStemDirection(moved)
                        ?? StemDirectionRule.direction(
                            for: preliminaryNotes.map(\.step),
                        )
                    let chordNotes = applyChordMirroring(
                        preliminaryNotes, stem: stem,
                    )
                    let stemExtension = tremoloStemExtension(
                        for: chord, metrics: metrics,
                    )
                    // Pass the FULL `chordNotes` list (per-note
                    // `isInvisible` flags set) so stem / beam geometry
                    // is computed from every source note regardless of
                    // per-note visibility. Renderers consult the system's
                    // `showsInvisibleElements` to decide per-note whether
                    // to gray or skip the notehead.
                    let chordMag: CGFloat = chord.notes.contains { $0.isSmall }
                        ? options.smallNoteMag
                        : 1.0
                    let mainElement: LayoutElement = .chord(
                        notes: chordNotes,
                        duration: chord.drawnDuration,
                        stem: stem,
                        stemOrigin: CGPoint(x: chordX, y: staffMidY),
                        hasArpeggio: chord.arpeggio != nil,
                        arpeggioRawType: chord.arpeggio.flatMap(arpeggioSubtype),
                        isBeamed: false,
                        voiceIndex: voiceIdx,
                        stemExtension: stemExtension,
                        stemIsInvisible: !chord.stemVisible,
                        mag: chordMag,
                    )
                    // MuseScore stores Stem visibility independently from
                    // Note visibility (see <Chord><Stem><visible> in mscx).
                    // Hiding all noteheads in a chord must NOT suppress
                    // the stem/flag/beam — only `chord.visible == false`
                    // suppresses the whole chord. Per-notehead invisibility
                    // is handled downstream via `LayoutChordNote.isInvisible`;
                    // the renderer skips drawing those noteheads (toggle off)
                    // or grays them (toggle on) while leaving stem geometry
                    // derived from the full note list.
                    let chordFullyHidden = !chord.visible
                    let mag = options.graceNoteMag
                    // Each grace's stem first: how far its flag reaches right decides how close it may stand
                    // (`beforeGraceOffsets`). MuseScore's `ChordLayout::computeUp` sends it up whatever its pitch,
                    // unless the staff has voices to tell apart — a grace on the top line is not a note on the top
                    // line, whose stem would go down.
                    let graceStem = forcedStem ?? .up
                    let beforeStems = chord.graceNotesBefore.values.map { _ in graceStem }
                    let beforeOffsets = beforeGraceOffsets(
                        of: chord, stems: beforeStems, mag: mag, metrics: metrics,
                    )
                    for (gIdx, g) in chord.graceNotesBefore.enumerated() {
                        let relX = beforeOffsets[gIdx]
                        let layoutNotes = makeGraceLayoutNotes(
                            grace: g, atX: chordX + relX,
                            staffMidY: staffMidY, metrics: metrics,
                            currentClef: currentClef,
                            staffAddress: staffAddress,
                            measureIndex: measureIndex,
                            voiceIdx: voiceIdx,
                            voiceElemIdx: voiceElemIdx,
                            graceIdx: gIdx, isAfter: false,
                            drumLineMap: drumLineMap,
                            drumNoteheads: drumNoteheads,
                            showsInvisibleElements: options.showsInvisibleElements,
                        )
                        out.append(.graceChord(
                            notes: layoutNotes,
                            duration: g.duration,
                            stem: beforeStems[gIdx],
                            stemOrigin: CGPoint(x: chordX + relX, y: staffMidY),
                            relativeX: relX,
                            hasSlash: g.graceType == .acciaccatura,
                            mag: mag,
                            voiceIndex: voiceIdx,
                        ))
                    }
                    if !chordFullyHidden {
                        voiceChordOutIndex[voiceElemIdx] = out.count
                        chordTickByOutIndex[out.count] = tickCursor
                        out.append(mainElement)
                    } else if options.showsInvisibleElements {
                        // Hidden chord with toggle on: route the main
                        // element into invisibleOut. Satellite emissions
                        // (articulations, arpeggio, tremolo, lyrics) for
                        // a fully-invisible chord still go to `out`
                        // below; in practice MuseScore hides them too
                        // when their host chord is hidden, but those
                        // passes already check `<visible>` on their own
                        // model objects (lyric / arpeggio / etc.), and
                        // the user's visual test (a wholly-hidden chord)
                        // is satisfied by suppressing the main notehead
                        // + stem + flag/beam. We do NOT register
                        // `voiceChordOutIndex` / `chordTickByOutIndex`
                        // because downstream beam / tuplet / glissando
                        // passes index `out` only and shouldn't see a
                        // fully-invisible chord.
                        invisibleOut.append(mainElement)
                    }
                    // else: toggle off + fully hidden — skip emission.
                    // Slot is preserved by the unconditional tick
                    // advance at the end of this case.
                    // Chord-level articulation glyphs. Placement mirrors
                    // MuseScore's `Chord::layoutArticulations` — see
                    // `articulationElements(for:…)`. Re-placed after the beam
                    // pass fixes a beamed chord's stem direction.
                    out.append(contentsOf: Self.articulationElements(
                        for: chord.articulations,
                        anchor: elementAddress,
                        stem: stem,
                        notes: chordNotes,
                        duration: chord.drawnDuration,
                        isBeamed: false,
                        chordX: chordX,
                        staffMidY: staffMidY,
                        lineGeometry: lineGeometry,
                        metrics: metrics,
                    ))
                    // Trailing graces stand before what follows the chord on
                    // the staff — the next column, in any voice, or the
                    // barline — as MuseScore appends them to the next segment
                    // (`LayoutEngine+GraceGroup.swift`). The room is the left
                    // ink `aggregatedTickWeights` gave that column, or the
                    // floor it gave the bar's last gap.
                    let afterStems = chord.graceNotesAfter.values.map { _ in graceStem }
                    let afterAnchor: (x: CGFloat, obstacles: [GraceObstacle])? = if chord.graceNotesAfter.isEmpty {
                        nil
                    } else if let next = columnsOnStaff.column(after: tickCursor),
                              let targets = columnsOnStaff.entries[next]
                    {
                        (
                            timedX(atTick: next),
                            afterGraceObstacles(before: targets, graceNoteMag: mag, metrics: metrics),
                        )
                    } else {
                        (
                            width - metrics.sp / 2,
                            afterGraceObstacles(
                                atBarEndOf: columnsOnStaff,
                                followingClef: followingClef.flatMap { $0.visible ? $0.rawType : nil },
                                endsRepeat: endsRepeat, metrics: metrics,
                            ),
                        )
                    }
                    let afterOffsets = afterAnchor.map {
                        afterGraceOffsets(
                            of: chord, stems: afterStems, clearing: $0.obstacles, mag: mag, metrics: metrics,
                        )
                    } ?? []
                    for (gIdx, g) in chord.graceNotesAfter.enumerated() {
                        let relX = (afterAnchor?.x ?? chordX) + afterOffsets[gIdx] - chordX
                        let layoutNotes = makeGraceLayoutNotes(
                            grace: g, atX: chordX + relX,
                            staffMidY: staffMidY, metrics: metrics,
                            currentClef: currentClef,
                            staffAddress: staffAddress,
                            measureIndex: measureIndex,
                            voiceIdx: voiceIdx,
                            voiceElemIdx: voiceElemIdx,
                            graceIdx: gIdx, isAfter: true,
                            drumLineMap: drumLineMap,
                            drumNoteheads: drumNoteheads,
                            showsInvisibleElements: options.showsInvisibleElements,
                        )
                        out.append(.graceChord(
                            notes: layoutNotes,
                            duration: g.duration,
                            stem: afterStems[gIdx],
                            stemOrigin: CGPoint(x: chordX + relX, y: staffMidY),
                            relativeX: relX,
                            hasSlash: false,
                            mag: mag,
                            voiceIndex: voiceIdx,
                        ))
                    }
                    // Jazz/brass inflection lines (fall / doit / plop /
                    // scoop). C++: `TLayout::layoutChordLine`.
                    let chordLineParts = Self.chordLineElements(
                        for: chord.chordLines,
                        chordNotes: chordNotes,
                        chordX: chordX,
                        dots: DurationInterpretation.splitNote(chord.drawnDuration).dots,
                        stem: stem,
                        staffMidY: staffMidY,
                        // The chord's own magnification — C++:
                        // `chord()->intrinsicMag()`. NOT `mag`, which is
                        // the enclosing grace-note scale (0.6).
                        mag: chordMag,
                        metrics: metrics,
                        anchor: elementAddress,
                    )
                    out.append(contentsOf: chordLineParts.visible)
                    invisibleOut.append(contentsOf: chordLineParts.invisible)
                    if let arp = chord.arpeggio,
                       arp.visible || options.showsInvisibleElements
                    {
                        let ys = chordNotes.map(\.origin.y)
                        let top = ys.min() ?? staffMidY
                        let bot = ys.max() ?? staffMidY
                        let wiggle = LayoutElement.arpeggioWiggle(
                            top: CGPoint(x: chordX, y: top),
                            bottom: CGPoint(x: chordX, y: bot),
                            subtype: arpeggioSubtype(arp),
                            anchor: elementAddress,
                        )
                        if arp.visible {
                            out.append(wiggle)
                        } else {
                            invisibleOut.append(wiggle)
                        }
                    }
                    if let trem = chord.tremolo {
                        if let bars = makeTremoloBarsElement(
                            tremolo: trem,
                            owner: elementAddress,
                            duration: chord.drawnDuration,
                            chordX: chordX,
                            chordNotes: chordNotes,
                            stem: stem,
                            stemExtension: stemExtension,
                            staffMidY: staffMidY,
                            metrics: metrics,
                            currentClef: currentClef,
                            currentVoiceElements: voice.elements.values,
                            currentVoiceElemIdx: voiceElemIdx,
                            currentTick: tickCursor,
                            measureDuration: measureDuration,
                            division: division,
                            timedX: timedX,
                            followerPlacement: {
                                movedChords[VoiceSlot(voiceIndex: voiceIdx, elementIndex: $0)]
                            },
                        ) {
                            out.append(bars)
                        }
                    }
                    let chordTicks = chord.duration
                        .resolved(in: measureDuration)
                        .ticks(division: division)
                    emitLyrics(of: chord, elementIndex: voiceElemIdx, x: chordX, chordTicks: chordTicks)
                    lastEmittedChordTick = tickCursor
                    tickCursor += chordTicks
                case let .dynamic(d):
                    // Dynamics sit below-left of the note they apply to
                    // (i.e. the next timed element at the current tick).
                    // Shift 1 sp left so the label doesn't overlap the
                    // following chord's notehead or stem.
                    guard d.visible || options.showsInvisibleElements
                    else { break }
                    let baseX = inHeader
                        ? headerSchedule.contentStartX
                        : timedX(atTick: tickCursor)
                    // Default Y: 4 sp below the staff midline (= 2 sp
                    // below the bottom staff line). When the anchor
                    // chord at the same tick extends below the staff
                    // (low ledger lines, stem-down low chord), push
                    // the Y down so the SMuFL glyph clears the chord
                    // skyline. Anchor `.leading` puts the glyph center
                    // at `origin.y` and the glyph height is ~4 sp, so
                    // a center Y of `chordSouth + 2.5 sp` leaves
                    // ~0.5 sp of clearance above the glyph top —
                    // matching MuseScore's `Sid::dynamicsMinDistance`.
                    //
                    // That 2 sp is `Sid::dynamicsPosBelow` (0, 2). An authored offset replaces it rather than adding
                    // to it, as every text's does (`placedTextPosition`): x and y both, measured where the default is.
                    let position = d.elementProperties.offset ?? Self.dynamicsPosBelow
                    let defaultDynY = staffMidY + metrics.sp * 4
                        + CGFloat(position.y - Self.dynamicsPosBelow.y) * metrics.sp
                    let chordSouth = voiceChordSouthByTick[tickCursor]
                        ?? -.infinity
                    let chordAvoid = chordSouth + metrics.sp * 2.5
                    let dynY = max(defaultDynY, chordAvoid)
                    let dynamicElement = Self.dynamicElement(
                        d, anchor: attachmentAnchor(at: elementAddress, in: voice),
                        origin: CGPoint(x: baseX - metrics.sp + CGFloat(position.x) * metrics.sp, y: dynY),
                        metrics: metrics,
                    )
                    if d.visible {
                        out.append(dynamicElement)
                    } else {
                        invisibleOut.append(dynamicElement)
                    }
                case let .fermata(f):
                    // Hidden fermata: drop entirely when the toggle is
                    // off; otherwise build the element below and route
                    // it into `invisibleOut`. Routing to `invisibleOut`
                    // skips the beam-stemtip post-process refinement
                    // (which mutates `out` by outIndex) — that's
                    // acceptable for hidden glyphs since the
                    // `anchorY` computed here (chord skyline +
                    // visualGap) is already collision-free against the
                    // pre-beam estimate; the refinement only nudges
                    // visible fermatas down further when the beam
                    // endpoint extends past the standalone-stem
                    // estimate. Hidden fermatas don't print, so a
                    // slightly less-refined Y in the invisible overlay
                    // is fine.
                    guard f.visible || options.showsInvisibleElements
                    else { break }
                    // Anchor to the chord/rest the fermata applies to.
                    // Forward search first (canonical MusicXML order:
                    // fermata before chord). Backward fallback handles
                    // MSCX layouts where Fermata appears as a sibling
                    // after Chord. Mirrors the MIDI anchor rule in
                    // `FermataRanges.collect`.
                    var lookaheadTick = tickCursor
                    var forwardChordTick: Int?
                    var forwardChordX: CGFloat?
                    for j in (voiceElemIdx + 1) ..< voice.elements.count {
                        let next = voice.elements[j]
                        switch next {
                        case .chord:
                            forwardChordTick = lookaheadTick
                            forwardChordX = timedX(atTick: lookaheadTick)
                        case let .locationShift(delta):
                            lookaheadTick += delta.ticks(division: division)
                            continue
                        default:
                            continue
                        }
                        break
                    }
                    let anchorX = forwardChordX
                        ?? lastChordOrRestX(in: out)
                        ?? (
                            inHeader
                                ? headerSchedule.contentStartX
                                : timedX(atTick: tickCursor)
                        )
                    // Y placement: subtype suffix selects which
                    // skyline to clear. "Below" mirrors using south;
                    // anything else (canonical "Above" / unspecified)
                    // uses north. Default Y is 1 sp clear of the
                    // staff; chord skyline + clearance wins when the
                    // chord pokes into that space.
                    //
                    // Fermata SMuFL glyphs are drawn with anchor
                    // .center via SwiftUI Text (see
                    // GraphicsContext+Glyph.swift), which aligns the
                    // font's TYPOGRAPHIC bbox (ascent + descent) to
                    // origin.y — NOT the visible glyph. Bravura's
                    // ascent/descent are highly asymmetric, so the
                    // visible glyph sits ~1.4 sp BELOW origin.y in
                    // screen coords (not centered on it). Use measured
                    // offsets via `FermataGlyphMetrics` so the visible
                    // glyph EDGE — not its typographic bbox — clears
                    // the chord skyline by the visual gap.
                    let anchorTick = forwardChordTick
                        ?? lastEmittedChordTick
                    // The placement (`<placement>`, else the voice) decides the side, and the glyph drawn is the
                    // subtype's form for that side, as MuseScore's layout swaps it (`FermataGlyph.drawnSubtype`).
                    let isBelow = FermataGlyph.placedBelow(
                        placement: f.elementProperties.placement, voiceIndex: voiceIdx,
                    )
                    let drawnSubtype = FermataGlyph.drawnSubtype(f.subtype, below: isBelow)
                    let visualGap = metrics.sp * 0.5
                    let anchorY: CGFloat
                    if isBelow {
                        let defaultY = staffMidY + metrics.sp * 3
                        let chordSouth = anchorTick.flatMap {
                            voiceChordSouthByTick[$0]
                        } ?? -.infinity
                        // glyph TOP in screen = origin.y + topOffset.
                        // Want: origin.y + topOffset >= chordSouth + gap.
                        let topOffset =
                            FermataGlyphMetrics.offsets(forSubtype: drawnSubtype).topOffset * metrics.sp
                        let needed = chordSouth + visualGap - topOffset
                        anchorY = max(defaultY, needed)
                    } else {
                        let defaultY = staffMidY - metrics.sp * 3
                        let chordNorth = anchorTick.flatMap {
                            voiceChordNorthByTick[$0]
                        } ?? .infinity
                        // glyph BOTTOM in screen = origin.y + bottomOffset.
                        // Want: origin.y + bottomOffset <= chordNorth - gap.
                        let bottomOffset =
                            FermataGlyphMetrics.offsets(forSubtype: drawnSubtype).bottomOffset * metrics.sp
                        let needed = chordNorth - visualGap - bottomOffset
                        anchorY = min(defaultY, needed)
                    }
                    let fermataElement = LayoutElement.fermata(
                        subtype: drawnSubtype,
                        origin: CGPoint(x: anchorX, y: anchorY),
                        anchor: attachmentAnchor(at: elementAddress, in: voice),
                    )
                    if f.visible {
                        // Only visible fermatas participate in the
                        // beam-stemtip post-process pass — that pass
                        // indexes into `out` directly and is purely a
                        // visual refinement.
                        fermataPostProcessAnchors.append((
                            outIndex: out.count,
                            anchorTick: anchorTick,
                            isBelow: isBelow,
                        ))
                        out.append(fermataElement)
                    } else {
                        invisibleOut.append(fermataElement)
                    }
                case let .measureRepeat(sign):
                    // A 1-bar sign is centered in its bar; a 2- or 4-bar one on the bar's trailing barline, which is
                    // the group's middle — the sign stands in the last bar of the group's first half
                    // (`Score::cmdAddMeasureRepeat`, `MeasureLayout::layoutMeasureElements`).
                    let count = sign.numMeasures
                    out.append(.measureRepeat(
                        count: count,
                        origin: CGPoint(x: [2, 4].contains(count) ? width - metrics.sp / 2 : width / 2, y: staffMidY),
                        restID: RestID(
                            staff: staffAddress, measureIndex: measureIndex,
                            voiceIndex: voiceIdx, elementIndex: voiceElemIdx,
                        ),
                    ))
                case .spanner:
                    // Resolved at system level in the spanner-attach pass.
                    break
                case .sticking, .expression, .capo, .stringTunings:
                    guard let spec = annotationSpec(for: el),
                          spec.properties.visible || options.showsInvisibleElements
                    else { break }
                    // At its beat's column even when it opens the measure: MuseScore places an annotation at its
                    // segment, as a staff text of the same beat stands. A string-tunings text is the exception, one
                    // spatium in from the measure's left edge.
                    let element = annotationStaffText(
                        spec, x: spec.anchorsAtMeasureStart ? metrics.sp : timedX(atTick: tickCursor),
                        textPlacementStyle: textPlacementStyle, lineGeometry: lineGeometry, metrics: metrics,
                    )
                    guard spec.properties.visible else {
                        invisibleOut.append(element)
                        break
                    }
                    if case let .expression(expression) = el, spec.properties.autoplace != false,
                       textPlacementStyle.side(for: spec.role, element: spec.properties) == .below,
                       let attachedTo = attachmentAnchor(at: elementAddress, in: voice)
                    {
                        expressionSnapAnchors.append(ExpressionSnapAnchor(
                            outIndex: out.count, attachedTo: attachedTo,
                            sharesBaseline: expression.snapToDynamics != false,
                        ))
                    }
                    out.append(element)
                case let .symbol(symbol):
                    guard symbol.visible || options.showsInvisibleElements else { break }
                    // Baseline-left at the notehead's left edge of its beat, on the staff's top line (MuseScore's
                    // segment origin), then its offset. Neither autoplaced nor part of the segment's spacing.
                    let offset = symbol.elementProperties.offset
                    let origin = CGPoint(
                        x: noteheadLeftEdge(timedX(atTick: tickCursor), sp: metrics.sp)
                            + CGFloat(offset?.x ?? 0) * metrics.sp,
                        y: staffMidY - metrics.sp * 2 + CGFloat(offset?.y ?? 0) * metrics.sp,
                    )
                    guard let figure = symbolFigure(for: symbol, origin: origin, sp: metrics.sp) else { break }
                    let element = LayoutElement.figure(
                        kind: .symbol, figure: figure, color: symbol.elementProperties.color,
                    )
                    if symbol.visible { out.append(element) } else { invisibleOut.append(element) }
                case let .ambitus(ambitus):
                    guard ambitus.visible || options.showsInvisibleElements else { break }
                    // Its own header column; one standing anywhere else starts at its beat's notehead edge.
                    let columnX = headerSchedule.ambitusX
                        ?? noteheadLeftEdge(timedX(atTick: tickCursor), sp: metrics.sp)
                    let figure = AmbitusGeometry.figure(
                        ambitus, clef: currentClef, key: currentKey, columnX: columnX,
                        staffTopY: staffMidY - metrics.sp * 2, lineCount: lineGeometry.lineCount, sp: metrics.sp,
                    )
                    let element = LayoutElement.figure(
                        kind: .ambitus, figure: figure, color: ambitus.elementProperties.color,
                    )
                    if ambitus.visible { out.append(element) } else { invisibleOut.append(element) }
                case let .figuredBass(figuredBass):
                    guard figuredBass.visible || options.showsInvisibleElements else { break }
                    let columnX = timedX(atTick: tickCursor)
                    let staffTopY = staffMidY - metrics.sp * 2
                    let figure = FiguredBassGeometry.figure(
                        figuredBass, columnX: columnX,
                        // `figuredBassYOffset`: 6 sp below the top line, where MuseScore lays every figure out.
                        topY: staffTopY + 6 * metrics.sp,
                        lineEndX: figuredBassLineEnd(
                            figuredBass, tick: tickCursor, columnX: columnX, division: division,
                            tickColumns: tickColumns, sp: metrics.sp,
                        ),
                        sp: metrics.sp,
                    )
                    let (placed, placement) = Self.placedFiguredBass(
                        figure, figuredBass, staffTopY: staffTopY, sp: metrics.sp,
                    )
                    let element = LayoutElement.figure(
                        kind: .figuredBass, figure: placed, color: figuredBass.elementProperties.color,
                        placement: placement,
                    )
                    if figuredBass.visible { out.append(element) } else { invisibleOut.append(element) }
                case let .fretDiagram(diagram):
                    guard diagram.visible || options.showsInvisibleElements else { break }
                    let elements = fretDiagramElements(
                        diagram, x: timedX(atTick: tickCursor), staffTopY: staffMidY - metrics.sp * 2,
                        metrics: metrics, chordSymbolCase: chordSymbolCase,
                    )
                    if diagram.visible { out += elements } else { invisibleOut += elements }
                case .preserved:
                    // Source-only preserved markup has no layout behavior.
                    break
                case let .locationShift(delta):
                    // Voice-level cursor shift. Adds the location's
                    // fractional delta to `tickCursor` so the next
                    // non-temporal element (text mark, dynamic,
                    // tempo, rehearsal mark) attaches at the
                    // shifted tick. Mirrors MuseScore's
                    // `setLocation` behavior during voice read.
                    tickCursor += delta.ticks(division: division)
                case let .harmony(harmony):
                    // Hidden chord symbols contribute neither glyphs
                    // nor width — drop before measurement so the
                    // pre-spacing pass and autoplace stacking ignore
                    // them. Playback (`harmony.play`) is independent
                    // of visibility. When `showsInvisibleElements` is
                    // on we still BUILD the element below, but route it
                    // into `invisibleOut` (NOT `out`) so the autoplace /
                    // stacking passes that mutate `out` continue to
                    // ignore it — hidden harmony must not widen the bar.
                    guard harmony.visible || options.showsInvisibleElements
                    else { break }
                    // Anchor at the next timed-element column (or
                    // header start while still in the header). Same
                    // anchoring rule as .staffText so multiple
                    // harmonies at the same tick share an X column
                    // (which the autoplace stacking pass relies on).
                    let stX = inHeader
                        ? headerSchedule.contentStartX
                        : timedX(atTick: tickCursor)
                    let runs = HarmonyRendering.runs(
                        for: harmony, metrics: metrics, style: chordSymbolCase,
                    )
                    let width = HarmonyRendering.width(of: runs)
                    let role = harmonyPlacementRole(harmony)
                    let side = textPlacementStyle.side(for: role, element: harmony.elementProperties)
                    let origin = placedTextOrigin(
                        text: harmony.name, role: role, properties: harmony.elementProperties,
                        style: textPlacementStyle, x: stX, lineGeometry: lineGeometry, metrics: metrics,
                        font: TextInkGeometry.font(
                            for: harmony.styleType,
                            overrides: harmony.properties,
                            metrics: metrics,
                        ), center: true,
                    )
                    let anchorX = Double(origin.x)
                    let yLocal = origin.y
                    let harmonyElement = LayoutElement.harmony(LayoutHarmony(
                        harmony: harmony,
                        anchorX: anchorX,
                        y: Double(yLocal),
                        runs: runs,
                        width: width,
                        anchor: timedAnchor(
                            atTick: tickCursor,
                            in: voice,
                            staff: staffAddress,
                            measureIndex: measureIndex,
                            voiceIndex: voiceIdx,
                            measureDuration: measureDuration,
                            division: division,
                        ),
                        placement: TextPlacementMetadata(
                            side: side,
                            autoplace: harmony.elementProperties.autoplace ?? true,
                        ),
                    ))
                    if harmony.visible {
                        out.append(harmonyElement)
                    } else {
                        invisibleOut.append(harmonyElement)
                    }
                case let .breath(b):
                    // Hidden breath: drop entirely when the toggle is
                    // off; otherwise build the element below and route
                    // it into `invisibleOut`. Same visibility wiring
                    // as `.fermata`.
                    guard b.visible || options.showsInvisibleElements
                    else { break }
                    // X placement: anchor breath to the FOLLOWING chord,
                    // not the midpoint. MuseScore reads breath as
                    // belonging to the next chord (similar to how an
                    // accidental sits left of its notehead). Glyph's
                    // right edge sits a small gap before the next
                    // chord's X.
                    // Account for THIS breath's own glyph reservation
                    // + pause when looking ahead — the next chord's
                    // `tickColumns` entry was built by the spacing
                    // pass at the post-breath tick.
                    let breathExtraTicks = breathReservationTicks(b, division: division)
                    var lookaheadTick = tickCursor + breathExtraTicks
                    var nextChordX: CGFloat?
                    for j in (voiceElemIdx + 1) ..< voice.elements.count {
                        let next = voice.elements[j]
                        switch next {
                        case .chord:
                            nextChordX = timedX(atTick: lookaheadTick)
                        case let .locationShift(delta):
                            lookaheadTick += delta.ticks(division: division)
                            continue
                        default:
                            continue
                        }
                        break
                    }
                    // Glyph advance — approximate via the bbox width.
                    // The actual advance for breath/caesura glyphs is
                    // small (~1-1.5 sp); use a conservative fallback
                    // when metrics aren't available.
                    let glyphOffsets = BreathGlyphMetrics.offsets(forKind: b.kind)
                    let bravuraEm = LayoutFont(
                        face: SMuFLFamily.bravura, pointSize: 4,
                    )
                    let codepoint = UInt16(
                        BreathGlyph.codepoint(forKind: b.kind),
                    )
                    let glyphAdvanceSp = FontMetrics.provider
                        .glyphPathBoundingBox(
                            font: bravuraEm, codepoint: codepoint,
                        )?.width ?? 1.0

                    let gapBeforeNextSp: CGFloat = 0.5
                    let originX: CGFloat
                    if let nx = nextChordX {
                        // Right-align: glyph's visible right edge sits
                        // `gapBeforeNextSp` sp left of the next chord.
                        // With anchor-.center, origin.x is the typographic
                        // CENTER, so subtract half the glyph advance.
                        let glyphRightX = nx - gapBeforeNextSp * metrics.sp
                        originX = glyphRightX
                            - (glyphAdvanceSp / 2) * metrics.sp
                    } else {
                        // No next chord in this voice — breath sits
                        // at the end of the measure, just before the
                        // bar line. MuseScore right-aligns the glyph
                        // to the bar line with a small gap, mirroring
                        // how breaths placed BETWEEN chords right-
                        // align to the next chord. The bar line lands
                        // at `width - sp/2` (see the `.barLine` arm
                        // ~line 505 for the fallback that owns this
                        // constant).
                        let barLineX = width - metrics.sp / 2
                        let glyphRightX = barLineX
                            - gapBeforeNextSp * metrics.sp
                        originX = glyphRightX
                            - (glyphAdvanceSp / 2) * metrics.sp
                    }
                    // Y placement:
                    // - Breath marks: target the visible BOTTOM edge
                    //   `0.5 sp` above the top staff line so the
                    //   glyph hangs JUST above the staff.
                    // - Caesuras: center the visible glyph on the
                    //   top staff line (MuseScore convention; the
                    //   caesura crosses through the line).
                    // With anchor-.center, the visible bottom edge
                    // sits at `origin.y + bottomOffset * sp` and the
                    // visible top edge at `origin.y + topOffset * sp`,
                    // so origin.y for bottom-clearance is
                    //   originY = targetBottomY - bottomOffset * sp
                    // and origin.y for visible-center is
                    //   originY = targetCenterY - (bottomOffset + topOffset)/2 * sp.
                    let staffTopY = staffMidY - metrics.sp * 2
                    let originY: CGFloat
                    switch b.kind {
                    case .breathMark:
                        let clearanceSp: CGFloat = 0.5
                        let targetBottomY = staffTopY - clearanceSp * metrics.sp
                        originY = targetBottomY
                            - glyphOffsets.bottomOffset * metrics.sp
                    case .caesura:
                        let visibleCenterOffsetSp =
                            (glyphOffsets.bottomOffset + glyphOffsets.topOffset) / 2
                        originY = staffTopY - visibleCenterOffsetSp * metrics.sp
                    }
                    let breathElement = LayoutElement.breath(
                        kind: b.kind,
                        origin: CGPoint(x: originX, y: originY),
                        anchor: attachmentAnchor(at: elementAddress, in: voice)
                            ?? barHeadBreathAnchor(at: elementAddress, in: voice, owners: barHeadBreathOwners),
                    )
                    if b.visible {
                        out.append(breathElement)
                    } else {
                        invisibleOut.append(breathElement)
                    }
                    // Advance the tick cursor by the breath's MIDI
                    // tick budget so subsequent chord X lookups in
                    // `tickColumns` use the post-pause tick. This
                    // keeps the layout's tick→X mapping in sync with
                    // MIDI's tick advancement (see
                    // `MidiRenderer+Voice.swift`'s `.breath` arm), so
                    // the playback cursor crosses the silence at the
                    // natural visual rate instead of racing across an
                    // undersized layout gap.
                    //
                    // TODO: multi-tempo scores — sample the tempo
                    // timeline at this breath's tick rather than
                    // hard-coding 2.0 bps (120 BPM). The current
                    // fixture is constant-tempo so the simplification
                    // is acceptable for v1.
                    // Mirrors the same advance in
                    // `LayoutEngine+Spacing.swift`'s `.breath` arm —
                    // the reservation + pause-derived ticks computed
                    // above as `breathExtraTicks`.
                    tickCursor += breathExtraTicks
                }
            }

            // Glissando emission used to happen here, pairing each
            // glissando-bearing note with the next chord in the SAME
            // measure/voice — a glissando on the last chord of a
            // measure had no "next chord" left to pair with and was
            // silently dropped. Glissandi are now resolved in a
            // document-wide post-pass (mirroring ties) that can look
            // past measure/system boundaries — see
            // `LayoutEngine.resolveGlissandi` / `.attachGlissandi` in
            // `LayoutEngine+Glissandi.swift`, hooked in from
            // `LayoutEngine.layout(...)`.

            // Beaming pass for this voice.
            let groups = beamGroups(
                voice: voice,
                timeSignature: measureTimeSig,
                measureDuration: measureDuration,
                division: division,
            )
            for group in groups {
                // A group whose members are drawn on two staves is a cross-staff beam: its stems are set here and its
                // line is drawn once the staves are placed (`layOutCrossStaffBeams`). A group that moved as a whole is
                // beamed as any other, in the target staff's frame, and its beams go there with it.
                let memberMoves = group.memberIndices.map {
                    movedChords[VoiceSlot(voiceIndex: voiceIdx, elementIndex: $0)]?.staffMove ?? 0
                }
                if Set(memberMoves).count > 1 {
                    if let beam = Self.prepareCrossStaffBeam(
                        group: group, moves: memberMoves, voice: voice, voiceIndex: voiceIdx,
                        staffAddress: staffAddress, measureIndex: measureIndex,
                        chordOutIndex: voiceChordOutIndex, out: &out,
                    ) {
                        crossStaffBeams.append(beam)
                    }
                    continue
                }
                let groupMove = memberMoves.first ?? 0
                let beamsBefore = out.count
                defer {
                    if groupMove != 0 {
                        for index in beamsBefore ..< out.count {
                            movedExtraIndices[index] = groupMove
                        }
                    }
                }
                // --- Phase 1: collect all note steps for direction ---
                var groupSteps: [Int] = []
                for memberIdx in group.memberIndices {
                    guard let outIdx = voiceChordOutIndex[memberIdx],
                          case let .chord(n, _, _, _, _, _, _, _, _, _, _)
                          = out[outIdx]
                    else { continue }
                    groupSteps.append(contentsOf: n.map(\.step))
                }
                guard groupSteps.count >= 2 else { continue }
                let groupDirection = Self.beamDirection(
                    members: group.memberIndices, in: voiceElements, staffMove: groupMove, forced: forcedStem,
                ) { StemDirectionRule.direction(for: groupSteps) }
                let stemSideDx: CGFloat = metrics.sp * 0.59
                    * (groupDirection == .up ? 1 : -1)

                // --- Phase 2: per-member anchor info + levels ---
                //
                // All four arrays are length-N (= `group.memberIndices.count`)
                // so a later `enumerated()` over `group.memberIndices` can
                // index them positionally. Members whose chord is missing
                // from `out` (e.g. routed to `invisibleOut` because the
                // chord is fully hidden) get `nil` placeholders in the
                // CGFloat / Int arrays, and `0` in `memberLevels` (a safe
                // placeholder since Phase 5 only emits runs for levels
                // >= 1).
                var memberStemXs: [CGFloat?] = []
                var anchorSteps: [Int?] = []
                var anchorYs: [CGFloat?] = []
                var memberLevels: [Int] = []
                // Beam color is derived from the beamed group's
                // noteheads — MuseScore writes `<Beam><color>` as a
                // standalone sibling element, but in practice it matches
                // the member notes' color. First colored note wins.
                var memberColors: [ScoreColor] = []
                for memberIdx in group.memberIndices {
                    guard let outIdx = voiceChordOutIndex[memberIdx],
                          case let .chord(n, _, _, so, _, _, _, _, _, _, _)
                          = out[outIdx]
                    else {
                        memberStemXs.append(nil)
                        anchorSteps.append(nil)
                        anchorYs.append(nil)
                        memberLevels.append(0)
                        continue
                    }
                    memberColors.append(contentsOf: n.compactMap(\.color))
                    memberStemXs.append(so.x + stemSideDx)
                    let anchorStep: Int
                    let anchorY: CGFloat
                    if groupDirection == .up {
                        anchorStep = n.map(\.step).max() ?? 0
                        anchorY = n.map(\.origin.y).min() ?? so.y
                    } else {
                        anchorStep = n.map(\.step).min() ?? 0
                        anchorY = n.map(\.origin.y).max() ?? so.y
                    }
                    anchorSteps.append(anchorStep)
                    anchorYs.append(anchorY)
                    if case let .chord(c) = voice.elements[memberIdx] {
                        memberLevels.append(beamLevel(c.drawnDuration))
                    } else {
                        memberLevels.append(0)
                    }
                }
                let validStemXs = memberStemXs.compactMap(\.self)
                let validAnchorSteps = anchorSteps.compactMap(\.self)
                let validAnchorYs = anchorYs.compactMap(\.self)
                guard validStemXs.count >= 2,
                      let beamStartX = validStemXs.first,
                      let beamEndX = validStemXs.last
                else { continue }

                // --- Phase 3: sloped beam line ---
                let line = computeBeamLine(
                    anchorSteps: validAnchorSteps,
                    anchorYs: validAnchorYs,
                    stemXs: validStemXs,
                    direction: groupDirection,
                    metrics: metrics,
                )
                // Shift the beam line away from the noteheads enough
                // to fit each member's beam stack + tremolo bar block
                // + clearances. Using the group max keeps the beam
                // straight (or slanted as designed) rather than
                // stepping per chord.
                var groupTremoloShift: CGFloat = 0
                for (mIdx, memberIdx) in group.memberIndices.enumerated() {
                    guard case let .chord(c) =
                        voice.elements[memberIdx],
                        let trem = c.tremolo
                    else { continue }
                    let beamH = LayoutEngine.beamStackHeight(
                        beamLevel: memberLevels[mIdx],
                        metrics: metrics,
                    )
                    let barH = LayoutEngine.barBlockHeight(
                        barCount: Int(trem.subtype.rawValue),
                        metrics: metrics,
                    )
                    // beamY → beamStack (beamH) → gap (0.5 sp) →
                    // barBlock (barH) → notehead gap (2 sp from
                    // notehead origin). MuseScore engraves a similar
                    // ~1-1.5 sp visual clearance between the bottom
                    // bar and the notehead glyph; accounting for
                    // Bravura's X / diamond head bboxes (extend
                    // ~0.66 sp above the origin) and the bar's own
                    // slant, 2 sp from the origin is what reproduces
                    // MuseScore's stem length on cymbal tremolos.
                    let required = beamH + metrics.sp * 0.5
                        + barH + metrics.sp * 2.0
                    let ext = max(
                        0, required - metrics.defaultStemLength,
                    )
                    groupTremoloShift = max(groupTremoloShift, ext)
                }
                let beamShift: CGFloat =
                    (groupDirection == .up ? -1 : 1)
                    * groupTremoloShift
                let beamSpan = beamEndX - beamStartX
                func beamYAt(_ x: CGFloat) -> CGFloat {
                    let base: CGFloat
                    if beamSpan > 0 {
                        let t = (x - beamStartX) / beamSpan
                        base = line.startY
                            + (line.endY - line.startY) * t
                    } else {
                        base = line.startY
                    }
                    return base + beamShift
                }
                // Length stays at N; nil where the chord is missing
                // (e.g. fully-invisible chord routed to invisibleOut).
                let memberStemYs: [CGFloat?] = memberStemXs.map { x in
                    x.map(beamYAt)
                }

                // --- Phase 4: rewrite each chord with its own beam y ---
                for (i, memberIdx) in group.memberIndices.enumerated() {
                    guard let outIdx = voiceChordOutIndex[memberIdx],
                          let beamY = memberStemYs[i],
                          case let .chord(
                              n,
                              d,
                              _,
                              so,
                              arp,
                              art,
                              _,
                              vi,
                              _,
                              stemHidden,
                              existingMag,
                          ) = out[outIdx]
                    else { continue }
                    // Beamed chords don't need stem-extension threading
                    // — the renderer reads beamY (= stemOrigin.y) and
                    // ignores stemExtension when isBeamed.
                    out[outIdx] = .chord(
                        notes: n,
                        duration: d,
                        stem: groupDirection,
                        stemOrigin: CGPoint(
                            x: so.x, y: beamY,
                        ),
                        hasArpeggio: arp,
                        arpeggioRawType: art,
                        isBeamed: true,
                        voiceIndex: vi,
                        stemExtension: 0,
                        stemIsInvisible: stemHidden,
                        mag: existingMag,
                    )
                    // Re-anchor any .tremoloBars element belonging to
                    // this chord so its bar block sits past the full
                    // beam stack (primary + secondary beams) for
                    // THIS chord's beam level, replacing the
                    // standalone-midstem estimate emitted before
                    // the beam pass ran.
                    reanchorBeamedTremoloBars(
                        in: &out,
                        afterChordAt: outIdx,
                        beamY: beamY,
                        stem: groupDirection,
                        beamLevel: memberLevels[i],
                        metrics: metrics,
                    )
                    // Re-place this chord's articulations: they were emitted
                    // before the beam fixed the stem direction, so a beamed
                    // chord whose per-chord stem differed from the group could
                    // have its staccato on the wrong side.
                    if case let .chord(modelChord) = voice.elements[memberIdx],
                       !modelChord.articulations.isEmpty
                    {
                        let replacements = Self.articulationElements(
                            for: modelChord.articulations,
                            anchor: VoiceElementID(
                                staff: staffAddress, measureIndex: measureIndex,
                                voiceIndex: voiceIdx, elementIndex: memberIdx,
                            ),
                            stem: groupDirection,
                            notes: n,
                            duration: modelChord.drawnDuration,
                            isBeamed: true,
                            chordX: so.x,
                            staffMidY: staffMidY,
                            lineGeometry: lineGeometry,
                            metrics: metrics,
                        )
                        var j = outIdx + 1
                        var k = 0
                        while j < out.count, k < replacements.count,
                              case let .articulation(_, oldOrigin, _, _) = out[j],
                              case let .articulation(kind, newOrigin, isAbove, anchor)
                              = replacements[k]
                        {
                            // Keep the original X (beaming changes only Y) — but
                            // a choke stands right of the heads and the flag, and
                            // the beam takes the flag away and may mirror a second.
                            out[j] = .articulation(
                                kind: kind,
                                origin: CGPoint(x: kind == .chokeCymbal ? newOrigin.x : oldOrigin.x, y: newOrigin.y),
                                isAbove: isAbove,
                                anchor: anchor,
                            )
                            j += 1
                            k += 1
                        }
                    }
                }

                // --- Phase 5: emit per-level beam runs ---
                //
                // `<Beam><visible>0</visible>` hides the BARS only. The
                // group's stems keep the lengths Phase 4 gave them and
                // still carry no flag glyphs, because the chords remain
                // beamed — MuseScore hides the beam element, it does not
                // unbeam the group. The flag lives on the group's
                // leading chord; see `Chord.beamVisible`.
                let leadIndex = group.memberIndices.first
                let beamIsVisible = leadIndex.map { idx -> Bool in
                    if case let .chord(c) = voice.elements[idx] {
                        return c.beamVisible
                    }
                    return true
                } ?? true
                guard beamIsVisible else { continue }
                let maxLvl = memberLevels.max() ?? 0
                guard maxLvl >= 1 else { continue }
                let beamColor = memberColors.first
                for lvl in 1 ... maxLvl {
                    var runStart: Int?
                    for i in 0 ..< memberLevels.count {
                        let hasThisLevel = memberLevels[i] >= lvl
                        if hasThisLevel && runStart == nil {
                            runStart = i
                        } else if !hasThisLevel, let start = runStart {
                            emitBeamRun(
                                start: start, end: i - 1,
                                level: lvl,
                                memberStemXs: memberStemXs,
                                memberStemYs: memberStemYs,
                                memberCount: memberLevels.count,
                                beamYAt: beamYAt,
                                direction: groupDirection,
                                color: beamColor,
                                metrics: metrics,
                                out: &out,
                            )
                            runStart = nil
                        }
                    }
                    if let start = runStart {
                        emitBeamRun(
                            start: start,
                            end: memberLevels.count - 1,
                            level: lvl,
                            memberStemXs: memberStemXs,
                            memberStemYs: memberStemYs,
                            memberCount: memberLevels.count,
                            beamYAt: beamYAt,
                            direction: groupDirection,
                            color: beamColor,
                            metrics: metrics,
                            out: &out,
                        )
                    }
                }
            }

            // --- Fermata post-beam re-clearance ---
            //
            // The static `voiceChordNorthByTick` / `…SouthByTick`
            // maps used during fermata emission compute each chord's
            // skyline assuming a STANDALONE `defaultStemLength` stem.
            // Beamed chords have a different stem length: the beam Y
            // is set by the GROUP's most extreme anchor (capped by
            // the slope table), so the per-chord stem reaches a
            // beam-driven endpoint that may extend further than the
            // standalone stem — particularly on the lower-anchor
            // members of a stem-up group, or the higher-anchor
            // members of a stem-down group. Recompute each fermata's
            // Y here against the actual post-beam `stemOrigin.y`
            // values now stored in `out`.
            if !fermataPostProcessAnchors.isEmpty {
                var actualStemTipByTick: [Int: CGFloat] = [:]
                for (outIdx, outEl) in out.enumerated() {
                    guard case let .chord(_, _, stemDir, stemOrigin, _, _, _, _, _, _, _) = outEl,
                          let tick = chordTickByOutIndex[outIdx]
                    else { continue }
                    // Per `LayoutEngine+Extents.swift`, the beam pass
                    // writes the BEAM-side stem endpoint into
                    // `stemOrigin.y`: smallest Y for stem-up, largest
                    // Y for stem-down. Combine across multi-voice
                    // shared ticks by taking the more extreme value
                    // in the relevant direction.
                    if let prev = actualStemTipByTick[tick] {
                        actualStemTipByTick[tick] = stemDir == .up
                            ? min(prev, stemOrigin.y)
                            : max(prev, stemOrigin.y)
                    } else {
                        actualStemTipByTick[tick] = stemOrigin.y
                    }
                }
                let fermataDefaultAboveY = staffMidY - metrics.sp * 3
                let fermataDefaultBelowY = staffMidY + metrics.sp * 3
                let visualGap = metrics.sp * 0.5
                for entry in fermataPostProcessAnchors {
                    guard entry.outIndex < out.count,
                          case let .fermata(subtype, oldOrigin, anchor) =
                          out[entry.outIndex]
                    else { continue }
                    guard let tick = entry.anchorTick,
                          let stemTip = actualStemTipByTick[tick]
                    else { continue }
                    let newY: CGFloat
                    if entry.isBelow {
                        // glyph TOP = origin.y + topOffset.
                        // Want origin.y + topOffset >= stemTip + gap.
                        let topOffset = FermataGlyphMetrics.offsets(forSubtype: subtype).topOffset
                            * metrics.sp
                        let needed = stemTip + visualGap - topOffset
                        newY = max(fermataDefaultBelowY, max(oldOrigin.y, needed))
                    } else {
                        // glyph BOTTOM = origin.y + bottomOffset.
                        // Want origin.y + bottomOffset <= stemTip - gap.
                        let bottomOffset = FermataGlyphMetrics.offsets(forSubtype: subtype).bottomOffset
                            * metrics.sp
                        let needed = stemTip - visualGap - bottomOffset
                        newY = min(fermataDefaultAboveY, min(oldOrigin.y, needed))
                    }
                    if newY != oldOrigin.y {
                        out[entry.outIndex] = .fermata(
                            subtype: subtype,
                            origin: CGPoint(x: oldOrigin.x, y: newY),
                            anchor: anchor,
                        )
                    }
                }
            }

            if !expressionSnapAnchors.isEmpty {
                snapExpressions(expressionSnapAnchors, out: &out, metrics: metrics)
            }
            emitNoteAnnotations(
                voice: voice, chordOutIndex: voiceChordOutIndex,
                context: NoteAnnotationContext(
                    measure: measure, measureDuration: measureDuration, division: division,
                    staffIndexInPart: staffAddress.staffIndexInPart, staffCountInPart: staffCountInPart,
                    lineGeometry: lineGeometry, chordTickByOutIndex: chordTickByOutIndex,
                ),
                metrics: metrics, options: options, out: &out, invisibleOut: &invisibleOut,
            ) { elementIndex, visible, invisible in
                guard let move = movedChords[VoiceSlot(voiceIndex: voiceIdx, elementIndex: elementIndex)]?.staffMove
                else { return }
                for index in visible {
                    movedExtraIndices[index] = move
                }
                for index in invisible {
                    movedInvisibleExtraIndices[index] = move
                }
            }

            // --- Tuplet brackets / numbers ---
            //
            // For each tuplet span in the voice, determine whether every
            // member sits inside a single beam group (in which case
            // MuseScore drops the bracket and shows just the number
            // above/below the beam). Otherwise draw a square bracket
            // with hooks. A hidden tuplet goes to `invisibleOut`, laid out
            // only when invisible elements are shown.
            for tuplet in voice.tupletSpans {
                guard tuplet.startIndex >= 0,
                      tuplet.endIndex < voice.elements.count,
                      tuplet.startIndex <= tuplet.endIndex,
                      tuplet.appearance.visible || options.showsInvisibleElements
                else { continue }
                let label = tupletLabel(
                    tuplet: tuplet,
                    voice: voice,
                    voiceChordOutIndex: voiceChordOutIndex,
                    voiceRestOutIndex: voiceRestOutIndex,
                    out: out,
                    beamGroups: beamGroups(
                        voice: voice,
                        timeSignature: measureTimeSig,
                        measureDuration: measureDuration,
                        division: division,
                    ),
                    staffMidY: staffMidY,
                    metrics: metrics,
                    tupletID: TupletID(
                        staff: staffAddress,
                        measureIndex: measureIndex,
                        voiceIndex: voiceIdx,
                        startElementIndex: tuplet.startIndex,
                    ),
                )
                guard let label else { continue }
                if tuplet.appearance.visible { out.append(label) } else { invisibleOut.append(label) }
            }
        }

        // The clef the next bar opens with, small, before this bar's barline
        // — the room `aggregatedTickWeights` kept after the content. It names
        // the clef where it lives, in the next bar
        // (`LayoutEngine+BarlineClef`).
        if let followingClef, followingClef.visible || options.showsInvisibleElements {
            let element = LayoutElement.clef(
                rawType: followingClef.rawType,
                origin: CGPoint(
                    x: width - metrics.sp / 2 - clefBarlineDistanceSp * metrics.sp
                        - smallClefAdvance(rawType: followingClef.rawType, metrics: metrics) / 2,
                    y: clefY(rawType: followingClef.rawType),
                ),
                anchor: .explicit(VoiceElementID(
                    staff: staffAddress, measureIndex: measureIndex + 1,
                    voiceIndex: 0, elementIndex: followingClef.elementIndex,
                )),
                mag: smallClefMag,
            )
            if followingClef.visible {
                out.append(element)
            } else {
                invisibleOut.append(element)
            }
        }

        // Trailing bar line if no voice ends the bar with one.
        // The final measure of the score gets a "end" barline
        // (thin + thick) per standard engraving convention.
        //
        // A voice's bar line counts only after its last chord or rest: one inside the bar leaves the bar's end to
        // the usual line. A hidden one counts whether or not it is drawn — MuseScore draws nothing at the end of a
        // bar whose end bar line is hidden, so synthesizing a visible bar there would defeat the visibility toggle.
        //
        // The start-repeat is synthesized from the measure flag (see
        // `computeHeaderSchedule`), which already reserved the room it
        // takes ahead of `contentStartX`. It never satisfies the
        // trailing-bar requirement.
        if let startRepeatX = headerSchedule.startRepeatX {
            out.append(.barLine(
                subtype: "start-repeat",
                origin: CGPoint(x: startRepeatX, y: barLineMidY),
                halfHeight: barLineHalfHeight,
                measureIndex: measureIndex,
                role: .startRepeat,
            ))
        }
        let synthesizedEndBarLineIndex: Int?
        if !voiceEndsBar {
            synthesizedEndBarLineIndex = out.endIndex
            out.append(.barLine(
                subtype: endsRepeat
                    ? "end-repeat"
                    : (isLastMeasure ? "end" : nil),
                origin: CGPoint(
                    x: width - metrics.sp / 2,
                    y: barLineMidY,
                ),
                halfHeight: barLineHalfHeight,
                measureIndex: measureIndex,
                role: .trailing,
            ))
        } else {
            synthesizedEndBarLineIndex = nil
        }
        // Melisma rules whose anchor syllable is in an earlier measure. Gated
        // on the same host toggle as the syllables themselves: a rule trailing
        // across a system with no syllable anywhere in sight reads as a stray
        // horizontal line, and it would also keep the below-staff extent the
        // hidden row was supposed to give back.
        for continuation in incomingMelismas where options.lyricsVisible {
            emitMelismaContinuation(
                continuation: continuation,
                staffMidY: staffMidY,
                style: textPlacementStyle,
                staff: staffAddress,
                lineGeometry: lineGeometry,
                maxAboveVerse: maxAboveLyricVerse,
                tickColumns: tickColumns,
                headerContentStartX: headerSchedule.contentStartX,
                // Only a system's first measure synthesizes the opening clef (`buildSystem`'s `j == 0`).
                isSystemHead: initialClefRawType != nil,
                measureWidth: width,
                metrics: metrics,
                out: &out,
            )
        }
        // Inject system-level elements (tempo / rehearsal mark /
        // system or staff text / swing) lifted to score level. Each
        // element renders at the X column matching its
        // MeasurePosition tick, with the same Y conventions the
        // previous voice-element-based path used. RehearsalMark is
        // anchored at measure-left (matches MuseScore's default
        // placement at the start of the bar).
        for positioned in systemElements {
            let tick = positioned.position.ticks(division: division)
            let xAtTick = tickColumns[tick]
                ?? headerSchedule.contentStartX
            switch positioned.element {
            case let .tempo(t):
                guard t.visible || options.showsInvisibleElements else { break }
                // The marking draws from its runs: its authored text and formatting, or the derived "♩ = N" in
                // MuseScore's palette spelling (`Tempo.displayedRichText`), typeset in the tempo style with the
                // marking's font override. Color rides along for the renderers. The origin is the block's top-left
                // (`LayoutRichText.anchor(for: .tempo)`) placed so the first baseline sits at `tempoPosAbove` /
                // `tempoPosBelow` (`tempoOrigin`), the line a gradual tempo change's label hangs on.
                let tempoRich = LayoutRichText(
                    t.displayedRichText, style: .tempo, overrides: t.properties.fontOverrides, metrics: metrics,
                )
                let element = LayoutElement.textMark(
                    kind: .tempo(
                        anchor: systemLaneAnchor(
                            atTick: tick, in: measure, staff: staffAddress,
                            measureIndex: measureIndex, measureDuration: measureDuration, division: division,
                        ),
                        color: t.elementProperties.color,
                        properties: t.properties.fontOverrides,
                    ),
                    text: t.text ?? "\(t.beatGlyph) = \(Tempo.printedNumber(t.beatsPerMinute))",
                    origin: tempoOrigin(
                        rich: tempoRich, side: t.elementProperties.placement ?? .above, x: xAtTick,
                        offset: t.elementProperties.offset,
                        lineGeometry: lineGeometry, metrics: metrics,
                    ),
                    richText: tempoRich,
                )
                if t.visible { out.append(element) } else { invisibleOut.append(element) }
            case let .staffText(st):
                guard st.visible || options.showsInvisibleElements else { break }
                // An annotated staff text (a play technique, a harp pedal diagram) is never a caret target: it gets
                // no `anchor`, so no text-entry command reaches it (`SetStaffText` would not address it anyway).
                if st.annotation != nil {
                    if let spec = annotationSpec(for: st) {
                        let element = annotationStaffText(
                            spec, x: xAtTick, textPlacementStyle: textPlacementStyle,
                            lineGeometry: lineGeometry, metrics: metrics,
                        )
                        if st.visible { out.append(element) } else { invisibleOut.append(element) }
                    }
                    break
                }
                let role: TextPlacementRole = st.isSystemText ? .systemText : .staffText
                let side = textPlacementStyle.side(for: role, element: st.elementProperties)
                let rich = st.richText.map {
                    LayoutRichText($0, style: st.styleType, overrides: st.properties, metrics: metrics)
                }
                let element = LayoutElement.staffText(
                    text: st.text,
                    origin: placedTextOrigin(
                        text: st.text, role: role, properties: st.elementProperties,
                        style: textPlacementStyle, x: xAtTick, lineGeometry: lineGeometry, metrics: metrics,
                        font: TextInkGeometry.font(for: st.styleType, overrides: st.properties, metrics: metrics),
                        center: false, rich: rich,
                    ),
                    color: st.color,
                    style: st.styleType,
                    anchor: systemLaneAnchor(
                        atTick: tick,
                        in: measure,
                        staff: staffAddress,
                        measureIndex: measureIndex,
                        measureDuration: measureDuration,
                        division: division,
                    ),
                    placement: TextPlacementMetadata(side: side, autoplace: st.elementProperties.autoplace ?? true),
                    properties: st.properties.fontOverrides,
                    richText: rich,
                )
                if st.visible { out.append(element) } else { invisibleOut.append(element) }
            case let .swing(s):
                guard s.visible || options.showsInvisibleElements else { break }
                let element = LayoutElement.staffText(
                    text: s.text,
                    origin: CGPoint(
                        x: xAtTick
                            + CGFloat(s.offsetX) * metrics.sp,
                        y: staffMidY - metrics.sp * 3
                            + CGFloat(s.offsetY) * metrics.sp,
                    ),
                    color: s.color,
                    style: s.isSystemText ? .systemText : .staffText,
                    // No anchor: a `<Swing>` marking is its own model element, reaching the page through this
                    // layout case only because it prints as staff text. No text-entry command addresses it, and
                    // an anchor here would let a caret opened on a staff text at the same beat resolve to the
                    // swing marking instead.
                    //
                    // It carries an `identity` instead, which is what makes it SELECTABLE: a click resolves to
                    // the mark, and the host opens its editor. The two channels are deliberately exclusive —
                    // see `LayoutElement.staffText`.
                    anchor: nil,
                    identity: systemLaneAnchor(
                        atTick: tick,
                        in: measure,
                        staff: staffAddress,
                        measureIndex: measureIndex,
                        measureDuration: measureDuration,
                        division: division,
                    ).map { ScoreElementID.swing(anchor: $0) },
                    richText: s.richText.map {
                        LayoutRichText($0, style: s.isSystemText ? .systemText : .staffText, metrics: metrics)
                    },
                )
                if s.visible { out.append(element) } else { invisibleOut.append(element) }
            case let .instrumentChange(ic):
                guard ic.visible || options.showsInvisibleElements else { break }
                // MuseScore's `instrumentChangePosAbove` is (0, -2 sp)
                // from the staff top (styledef.cpp:1622) — one spatium
                // higher than staff text, so the instruction clears a
                // "pizz."-style directive at the same tick.
                let element = LayoutElement.staffText(
                    text: ic.text,
                    origin: CGPoint(
                        x: xAtTick
                            + CGFloat(ic.offsetX) * metrics.sp,
                        y: staffMidY - metrics.sp * 4
                            + CGFloat(ic.offsetY) * metrics.sp,
                    ),
                    color: ic.color,
                    style: .instrumentChange,
                    // No anchor, for `<Swing>`'s reason: an instrument-change instruction is a separate model
                    // element that no text-entry command writes.
                    anchor: nil,
                    richText: ic.richText.map { LayoutRichText($0, style: .instrumentChange, metrics: metrics) },
                )
                if ic.visible { out.append(element) } else { invisibleOut.append(element) }
            case let .rehearsalMark(rm):
                guard rm.visible || options.showsInvisibleElements else { break }
                let originX = metrics.sp * 0.5
                let side = textPlacementStyle.side(for: .rehearsalMark, element: rm.elementProperties)
                let rich = rm.richText.map {
                    LayoutRichText($0, style: .rehearsalMark, overrides: rm.properties, metrics: metrics)
                }
                let rehearsalElement = LayoutElement.rehearsalMark(
                    text: rm.text,
                    origin: placedTextOrigin(
                        text: rm.text, role: .rehearsalMark, properties: rm.elementProperties,
                        style: textPlacementStyle, x: originX, lineGeometry: lineGeometry, metrics: metrics,
                        font: TextInkGeometry.font(for: .rehearsalMark, overrides: rm.properties, metrics: metrics),
                        center: false, padding: RehearsalMarkFrame.paddingSp(sp: metrics.sp), rich: rich,
                    ),
                    frame: rm.drawnFrame,
                    color: rm.color,
                    measureIndex: measureIndex,
                    placement: TextPlacementMetadata(side: side, autoplace: rm.elementProperties.autoplace ?? true),
                    properties: rm.properties.fontOverrides,
                    richText: rich,
                )
                if rm.visible {
                    out.append(rehearsalElement)
                } else {
                    invisibleOut.append(rehearsalElement)
                }
            }
        }
        return MeasurePlacement(
            elements: out,
            invisibleElements: invisibleOut,
            clef: currentClef,
            key: currentKey,
            synthesizedEndBarLineIndex: synthesizedEndBarLineIndex,
            relocations: relocations(of: out, moved: movedChords, extraIndices: movedExtraIndices),
            invisibleRelocations: relocations(
                of: invisibleOut, moved: movedChords, extraIndices: movedInvisibleExtraIndices,
            ),
            crossStaffBeams: crossStaffBeams,
        )
    }

    /// Invert the attachment runs used by `AdjacentElementSlot` and the mark commands.
    ///
    /// Dynamics, expressions and fermatas look forward through annotations and signatures to their timed owner;
    /// breaths look backward only through breaths. A location shift, barline, or other run boundary
    /// ends the search even when geometry happens to put a chord at the same tick. Rest owners are
    /// accepted for fermatas and breaths, matching the commands' element-kind guards. An expression's owner is what
    /// pairs it with the dynamic of its beat (`snapExpressions`).
    static func attachmentAnchor(at marking: VoiceElementID, in voice: Voice) -> VoiceElementID? {
        guard voice.elements.indices.contains(marking.elementIndex) else { return nil }
        let backwards: Bool
        let permitsRest: Bool
        switch voice.elements[marking.elementIndex] {
        case .dynamic, .expression: backwards = false; permitsRest = false
        case .fermata: backwards = false; permitsRest = true
        case .breath: backwards = true; permitsRest = true
        default: return nil
        }
        let step = backwards ? -1 : 1
        var index = marking.elementIndex + step
        while voice.elements.indices.contains(index) {
            let element = voice.elements[index]
            if case let .chord(chord) = element {
                guard permitsRest || !chord.notes.isEmpty else { return nil }
                return VoiceElementID(
                    staff: marking.staff, measureIndex: marking.measureIndex,
                    voiceIndex: marking.voiceIndex, elementIndex: index,
                )
            }
            if backwards {
                guard case .breath = element else { return nil }
            } else {
                // `AdjacentElementSlot.isAnnotation` plus `MeasureStructure.isLeadingSignature`.
                switch element {
                case .dynamic, .fermata, .harmony, .sticking, .expression, .capo, .stringTunings,
                     .figuredBass, .symbol, .fretDiagram, .spanner, .keySignature, .timeSignature, .clef:
                    break
                default: return nil
                }
            }
            index += step
        }
        return nil
    }

    /// The chord or rest a breath at the head of a bar follows — the last timed element of the bar before, in the same
    /// voice — named the way `SetBreath(after:)` names it, or `nil` when the breath is not at the bar's head or that
    /// voice of the bar before ends on no chord or rest of its own. `owners` is `barHeadBreathOwners(measureIdx:in:)`
    /// for this bar.
    ///
    /// `attachmentAnchor` answers every breath with a chord before it in its own bar; this answers the ones with none,
    /// which the command reaches over the barline (`Voice.barHeadBreathIndices`).
    static func barHeadBreathAnchor(at marking: VoiceElementID, in voice: Voice, owners: [Int?]) -> VoiceElementID? {
        guard marking.measureIndex > 0, owners.indices.contains(marking.voiceIndex),
              let owner = owners[marking.voiceIndex],
              voice.barHeadBreathIndices.contains(marking.elementIndex)
        else { return nil }
        return VoiceElementID(
            staff: marking.staff, measureIndex: marking.measureIndex - 1, voiceIndex: marking.voiceIndex,
            elementIndex: owner,
        )
    }

    /// For each voice of `staff`'s bar `measureIdx` that opens with a breath, the index of the chord or rest in the
    /// same voice of the bar before that the breath follows (`Voice.barEndBreathOwnerIndex`); `nil` for the other
    /// voices.
    ///
    /// **Empty when no voice of the bar opens with a breath**, which is nearly every bar: this value is part of the
    /// placement and system cache keys (the bar before may sit in another system), and an empty one keeps an ordinary
    /// bar's keys from ever depending on its neighbor.
    static func barHeadBreathOwners(measureIdx: Int, in staff: Staff) -> [Int?] {
        guard measureIdx > 0, measureIdx < staff.measures.count else { return [] }
        let voices = staff.measures[measureIdx].voices
        guard voices.contains(where: { !$0.barHeadBreathIndices.isEmpty }) else { return [] }
        let before = staff.measures[measureIdx - 1].voices
        return voices.indices.map { index in
            guard !voices[index].barHeadBreathIndices.isEmpty, before.indices.contains(index) else { return nil }
            return before[index].barEndBreathOwnerIndex
        }
    }

    /// The chord or rest starting at `tick` in `voice`, named the way an edit command names it.
    ///
    /// This is the inverse of the addressing every text mark uses: a chord symbol sits immediately before the
    /// element it names (`SetChordSymbol` / `AdjacentElementSlot`) and a lane mark is placed at that element's
    /// onset (`SetStaffText` / `SystemLaneSlot.position`), so both reduce to "the timed element at this tick".
    /// Layout carries the result on the emitted element so a caret can find the glyph it is editing without
    /// falling back to matching on the text itself.
    ///
    /// The walk is `chordRestIndex`, the cursor `placeMeasureElements` already keeps — asking one walker keeps
    /// the layout's answer and the model's from drifting apart, the reason `ScoreTickPosition` gives for
    /// folding `.locationShift` in everywhere.
    static func timedAnchor(
        atTick tick: Int,
        in voice: Voice,
        staff: StaffAddress,
        measureIndex: Int,
        voiceIndex: Int,
        measureDuration: Fraction,
        division: Int,
    ) -> VoiceElementID? {
        chordRestIndex(
            in: voice,
            atTick: tick,
            measureDuration: measureDuration,
            division: division,
        ).map {
            VoiceElementID(
                staff: staff,
                measureIndex: measureIndex,
                voiceIndex: voiceIndex,
                elementIndex: $0,
            )
        }
    }

    /// The chord or rest a system-lane mark at `tick` hangs on: the first voice of `measure` that has one.
    ///
    /// A lane mark is addressed by beat and staff, never by voice — `SetStaffText` reduces whatever anchor it
    /// is handed to a `MeasurePosition` — so a bar whose beat carries chords in several voices has no one right
    /// voice to name and this picks the lowest-numbered. A `VoiceElementID` is therefore a NARROWER identity
    /// than the mark actually has, and the two ways that costs a caller are stated in full on the accessor that
    /// consumes it, `LayoutDocument.staffTextOrigin(at:style:)`. Read them there before relying on this.
    static func systemLaneAnchor(
        atTick tick: Int,
        in measure: Measure,
        staff: StaffAddress,
        measureIndex: Int,
        measureDuration: Fraction,
        division: Int,
    ) -> VoiceElementID? {
        for (voiceIndex, voice) in measure.voices.enumerated() {
            if let anchor = timedAnchor(
                atTick: tick,
                in: voice,
                staff: staff,
                measureIndex: measureIndex,
                voiceIndex: voiceIndex,
                measureDuration: measureDuration,
                division: division,
            ) {
                return anchor
            }
        }
        return nil
    }

    /// Decide which notes in a chord need to render on the OPPOSITE
    /// side of the stem from the chord's natural side. Mirrors
    /// MuseScore's `ChordLayout::layoutChords2`: walk notes in
    /// step-sorted order (bottom-up for stem-up, top-down for
    /// stem-down) and flip the side whenever an adjacent pair sits
    /// less than 2 staff lines apart (a "second" or unison). Stays
    /// flipped through a cluster of consecutive seconds and returns
    /// to the default side once the gap reopens.
    static func applyChordMirroring(
        _ notes: [LayoutChordNote],
        stem: StemDirection,
    ) -> [LayoutChordNote] {
        guard notes.count >= 2 else { return notes }
        let isUp = stem == .up
        let order: [Int] = (0 ..< notes.count).sorted { i, j in
            isUp ? notes[i].step < notes[j].step
                : notes[i].step > notes[j].step
        }
        var mirrors = [Bool](repeating: false, count: notes.count)
        // `isLeft` tracks which side of the stem the current note
        // sits on. Default = the chord's natural side: left for
        // stem-up, right for stem-down. (MuseScore initializes
        // `isLeft = chord.up()` for the same reason.) `prevLine`
        // starts huge so the first iteration never registers a
        // conflict.
        var isLeft = isUp
        var prevLine = 1000
        for idx in order {
            let line = notes[idx].step
            let conflict = abs(prevLine - line) < 2
            if conflict || (isUp != isLeft) {
                isLeft.toggle()
            }
            mirrors[idx] = isUp != isLeft
            prevLine = line
        }
        return notes.enumerated().map { i, n in
            LayoutChordNote(
                noteID: n.noteID,
                step: n.step,
                accidental: n.accidental,
                origin: n.origin,
                tieForward: n.tieForward,
                tieBack: n.tieBack,
                hasGlissando: n.hasGlissando,
                headType: n.headType,
                mirror: mirrors[i],
                isInvisible: n.isInvisible,
                color: n.color,
                accidentalBracket: n.accidentalBracket,
                parentheses: n.parentheses,
                graceNoteID: n.graceNoteID,
                kitNoteheads: n.kitNoteheads,
            )
        }
    }

    /// The kit's glyphs a note draws: only a note in MuseScore's custom group reads them (`Note::noteHead`).
    fileprivate static func kitNoteheads(
        of note: Note, in drumNoteheads: [Int: DrumsetNoteheads],
    ) -> DrumsetNoteheads? {
        note.headType == "custom" ? drumNoteheads[note.pitch] : nil
    }

    /// A grace note's staff step: its drum line on a drumset staff, else its pitch under `currentClef`.
    fileprivate static func graceStep(of note: Note, currentClef: NotatedClef, drumLineMap: [Int: Int]?) -> Int {
        if let drumLine = drumLineMap?[note.pitch] {
            return 4 - drumLine
        }
        return PitchStaffPosition.step(midiPitch: note.pitch, tpc: note.tpc, clef: currentClef).step
    }

    /// Build `LayoutChordNote` values for a single `GraceChord`.
    /// Mirrors the inline notehead construction used for main chords
    /// but takes `graceIdx` / `isAfter` so synthesized `NoteID`s
    /// don't collide with the parent chord's notes, and so each head
    /// carries the real `GraceNoteID` hit testing, selection tint and
    /// caret geometry key it by (`LayoutChordNote.selectionItem`).
    fileprivate static func makeGraceLayoutNotes( // swiftlint:disable:this function_parameter_count
        grace: GraceChord,
        atX x: CGFloat,
        staffMidY: CGFloat,
        metrics: StaffMetrics,
        currentClef: NotatedClef,
        staffAddress: StaffAddress,
        measureIndex: Int,
        voiceIdx: Int,
        voiceElemIdx: Int,
        graceIdx: Int,
        isAfter: Bool,
        drumLineMap: [Int: Int]?,
        drumNoteheads: [Int: DrumsetNoteheads],
        showsInvisibleElements: Bool = false,
    ) -> [LayoutChordNote] {
        // Grace NoteIDs reuse the parent's element index but encode
        // the grace position in `noteIndexInChord` so they stay
        // unique across the (parent, grace) cluster:
        //   before-grace #i  → 1000 + i*100 + noteIdx
        //   after-grace  #i  → 2000 + i*100 + noteIdx
        // Cap at 8 graces × 16 notes per grace — well above
        // anything seen in real scores.
        let base = (isAfter ? 2000 : 1000) + graceIdx * 100
        return grace.notes.enumerated().map { noteIdx, note in
            let step = graceStep(of: note, currentClef: currentClef, drumLineMap: drumLineMap)
            let y = staffMidY - CGFloat(step) * metrics.sp / 2
            let id = NoteID(
                staff: staffAddress,
                measureIndex: measureIndex,
                voiceIndex: voiceIdx,
                elementIndex: voiceElemIdx,
                noteIndexInChord: base + noteIdx,
            )
            return LayoutChordNote(
                noteID: id,
                step: step,
                accidental: note.accidental,
                origin: CGPoint(x: x, y: y),
                tieForward: nil, tieBack: nil,
                hasGlissando: false,
                headType: note.headType,
                // Pure "source hidden" flag — renderers consult
                // `LayoutSystem.showsInvisibleElements` to decide
                // whether to gray or skip per-note.
                isInvisible: !note.visible,
                color: note.elementProperties.color,
                accidentalBracket: note.accidentalBracket,
                parentheses: note.parentheses,
                graceNoteID: GraceNoteID(
                    parent: VoiceElementID(
                        staff: staffAddress, measureIndex: measureIndex,
                        voiceIndex: voiceIdx, elementIndex: voiceElemIdx,
                    ),
                    side: isAfter ? .after : .before,
                    graceIndex: graceIdx,
                    noteIndexInGraceChord: noteIdx,
                ),
                kitNoteheads: kitNoteheads(of: note, in: drumNoteheads),
            )
        }
    }

    /// Verse-0 lyric baseline floor before any chord-driven push. Sits
    /// 2 sp below the staff by default; when a visible below-staff
    /// spanner (hairpin, pedal, ...) covers this measure, drop another
    /// ~3 sp so the spanner's glyph fits between staff and lyric.
    /// `staffBottom = staffMidY + 2 sp`; hairpin centerline rests at
    /// `staffBottom + 3 sp`, ink reaches `staffBottom + 4 sp`. Lyric
    /// baseline 1.4 sp under that leaves room for cap-height + a
    /// small visual gap.
    /// Conservative below-stem-end extent of an isolated short
    /// note's flag glyph, in points. Bravura's flag glyphs grow by
    /// ~0.5 sp per added flag tab; values here cap at 64th to match
    /// what the renderer can draw via `StemRenderer.flagGlyph`. For
    /// beamed chords the actual extent is the beam Y (computed in a
    /// later pass) — using the unbeamed flag estimate here is a
    /// safe over-allocation that keeps lyrics clear in either case.
    static func flagSouthExtent(
        duration: NoteDuration, metrics: StaffMetrics,
    ) -> CGFloat {
        switch duration {
        case .eighth: metrics.sp * 1.5
        case .sixteenth: metrics.sp * 2.0
        case .thirtySecond: metrics.sp * 2.5
        case .sixtyFourth: metrics.sp * 3.0
        default: 0
        }
    }

    /// Map a `ChordArticulation.Kind` to the renderable layout-local
    /// kind, returning `nil` for `.unknown(_)` so callers skip emission.
    static func renderableArticulationKind(
        _ kind: ChordArticulation.Kind,
    ) -> LayoutElement.ArticulationKind? {
        switch kind {
        case .staccato: .staccato
        case .staccatissimo: .staccatissimo
        case .tenuto: .tenuto
        case .accent: .accent
        case .marcato: .marcato
        case .accentStaccato: .accentStaccato
        case .marcatoStaccato: .marcatoStaccato
        case .tenutoStaccato: .tenutoStaccato
        case .tenutoAccent: .tenutoAccent
        case .marcatoTenuto: .marcatoTenuto
        case .staccatissimoStroke: .staccatissimoStroke
        case .staccatissimoWedge: .staccatissimoWedge
        case .stress: .stress
        case .unstress: .unstress
        case .softAccent: .softAccent
        case .softAccentStaccato: .softAccentStaccato
        case .softAccentTenuto: .softAccentTenuto
        case .softAccentTenutoStaccato: .softAccentTenutoStaccato
        case .muteOpen: .muteOpen
        case .muteClosed: .muteClosed
        case .harmonic: .harmonic
        case .upBow: .upBow
        case .downBow: .downBow
        case .laissezVibrer: .laissezVibrer
        case .chokeCymbal: .chokeCymbal
        case .vibratoSawtooth: .vibratoSawtooth
        case .vibratoSawtoothWide: .vibratoSawtoothWide
        case .vibratoLargeFaster: .vibratoLargeFaster
        case .vibratoLargeSlowest: .vibratoLargeSlowest
        case .unknown: nil
        }
    }

    /// Whether the articulation is placed close to the notehead (it may stay
    /// inside the staff) rather than pushed clear of the staff.
    ///
    /// Mirrors MuseScore's `Articulation::layoutCloseToNote()`: the single
    /// staccato dot and tenuto line hug the note; accent, marcato, and the
    /// combined forms (`isDouble()`, which counts the tenuto-staccato louré,
    /// tenuto-accent and marcato-tenuto) sit outside the staff. So does every
    /// mark MuseScore puts in no staccato or tenuto category
    /// (`computeCategories()`): all three staccatissimos, stress, unstress, the
    /// soft accents, the technique marks and the laissez vibrer. The choke is
    /// drawn after the note instead (`chokeOrigin`), so its answer here is unused.
    static func articulationHugsNote(
        _ kind: LayoutElement.ArticulationKind,
    ) -> Bool {
        switch kind {
        case .staccato, .tenuto: true
        case .staccatissimo, .accent, .marcato, .accentStaccato, .marcatoStaccato, .tenutoStaccato, .tenutoAccent,
             .marcatoTenuto, .staccatissimoStroke, .staccatissimoWedge, .stress, .unstress, .softAccent,
             .softAccentStaccato, .softAccentTenuto, .softAccentTenutoStaccato, .muteOpen, .muteClosed, .harmonic,
             .upBow, .downBow, .laissezVibrer, .chokeCymbal, .vibratoSawtooth, .vibratoSawtoothWide,
             .vibratoLargeFaster, .vibratoLargeSlowest:
            false
        }
    }

    /// Glyphs that always sit above the staff regardless of stem direction:
    /// the marcato family (Gould p.117 — "strong accents above the staff"),
    /// MuseScore's `articMarcatoAbove … articMarcatoTenutoBelow` range in
    /// `ChordLayout::layoutArticulations`, and the marks MuseScore anchors
    /// `TOP` (`AnchorGroup::OTHER`): brass mutes, the harmonic, bow marks. The choke, which has no placement variant
    /// either, answers `true` for its glyph's side; it is drawn after the note, beside the top head (`chokeOrigin`).
    static func articulationForcesAbove(
        _ kind: LayoutElement.ArticulationKind,
    ) -> Bool {
        switch kind {
        case .marcato, .marcatoStaccato, .marcatoTenuto, .muteOpen, .muteClosed, .harmonic, .upBow, .downBow,
             .chokeCymbal:
            true
        case .staccato, .staccatissimo, .tenuto, .accent, .accentStaccato, .tenutoStaccato, .tenutoAccent,
             .staccatissimoStroke, .staccatissimoWedge, .stress, .unstress, .softAccent, .softAccentStaccato,
             .softAccentTenuto, .softAccentTenutoStaccato, .laissezVibrer,
             // The one-note vibrato marks are MuseScore's `AnchorGroup::ARTICULATION`, not `OTHER`: they follow the
             // stem to the notehead side like an accent (MuseScore 4.6 draws them below a stem-up note).
             .vibratoSawtooth, .vibratoSawtoothWide, .vibratoLargeFaster, .vibratoLargeSlowest:
            false
        }
    }

    /// The vertical ink extent, in sp with the font's Y up, of an articulation glyph whose ink STRADDLES its baseline;
    /// `nil` for the glyphs that rest on it.
    ///
    /// Every other articulation glyph is drawn from its baseline outward — an `…Above` glyph's ink sits on the
    /// baseline, a `…Below` glyph's hangs from it, and the one-form technique marks stand on it — so placement puts
    /// the baseline at the edge nearest the note. The one-note vibrato marks are segments of SMuFL's wiggle LINES,
    /// centred on the baseline the line runs along, so the same origin left half of each inside the staff, over the
    /// notehead. MuseScore places every articulation by its bounding box (`ChordLayout::layoutArticulations`); these
    /// are the four whose box differs from "rests on the baseline". Bravura `glyphBBoxes` (`bBoxSW.y`, `bBoxNE.y`).
    static func baselineStraddlingInk(
        _ kind: LayoutElement.ArticulationKind,
    ) -> (bottom: CGFloat, top: CGFloat)? {
        switch kind {
        case .vibratoSawtooth: (-1.068, 1.06)
        case .vibratoSawtoothWide: (-1.064, 1.064)
        case .vibratoLargeFaster, .vibratoLargeSlowest: (-0.508, 1.272)
        case .staccato, .staccatissimo, .tenuto, .accent, .marcato, .accentStaccato, .marcatoStaccato, .tenutoStaccato,
             .tenutoAccent, .marcatoTenuto, .staccatissimoStroke, .staccatissimoWedge, .stress, .unstress, .softAccent,
             .softAccentStaccato, .softAccentTenuto, .softAccentTenutoStaccato, .muteOpen, .muteClosed, .harmonic,
             .upBow, .downBow, .laissezVibrer, .chokeCymbal:
            nil
        }
    }

    /// Build the `.articulation` layout elements for one chord, mirroring
    /// MuseScore's `Chord::layoutArticulations` (libmscore/chord.cpp).
    ///
    /// Round-trip-only `.unknown` kinds are filtered.
    ///
    /// Side: the stored SymId `…Above`/`…Below` suffix is glyph orientation
    /// only. For the default (CHORD) anchor MuseScore recomputes the side from
    /// stem direction on load — away from the stem, on the notehead side — so
    /// `art.anchor` is deliberately not consulted. Marcato-family glyphs always
    /// sit above. Because beaming can flip a chord's stem after the first
    /// placement pass, the beam pass re-invokes this with the group direction.
    ///
    /// Distance, close-to-note glyphs (staccato / tenuto):
    /// staff-line aware — 1 sp into a space, 1.5 sp when the note is on a staff
    /// line, and 1 sp once the note reaches the outer staff line or beyond. The
    /// reference Y is then shifted by the glyph's ink-center offset so the
    /// rendered dot lands exactly there (see `ArticulationGlyphMetrics`). Other
    /// glyphs (accent / marcato / combinations) are pushed clear of the staff.
    /// Stacking adds 1 sp per extra glyph on a side.
    ///
    /// The choke is the exception: it is drawn after the note, beside the top
    /// head (`chokeOrigin`), and takes no place in either stack. `duration`
    /// and `isBeamed` are for it — what stands right of the heads.
    static func articulationElements(
        for articulations: [ChordArticulation],
        anchor: VoiceElementID?,
        stem: StemDirection,
        notes: [LayoutChordNote],
        duration: NoteDuration,
        isBeamed: Bool,
        chordX: CGFloat,
        staffMidY: CGFloat,
        lineGeometry: StaffLineGeometry,
        metrics: StaffMetrics,
    ) -> [LayoutElement] {
        let noteYs = notes.map(\.origin.y)
        let staffTopY = staffMidY - metrics.sp * 2
        let staffBottomY = staffMidY + metrics.sp * 2
        let topLineY = staffMidY - metrics.sp * 2
        // Bottom drawn line, as MuseScore's half-space index down from
        // the top line (lines even, spaces odd) — 8 for five lines, 4
        // for three, 0 for one, where the top line IS the bottom line.
        // `step` runs the other way from the same fixed top line, so
        // the two differ only by sign and origin.
        let lastStaffLine = 4 - lineGeometry.bottomStep
        var aboveCount = 0
        var belowCount = 0
        // Room a mark taller than the 1 sp stacking slot takes beyond it, per side (`baselineStraddlingInk`).
        var aboveExtra: CGFloat = 0
        var belowExtra: CGFloat = 0
        var result: [LayoutElement] = []
        for art in articulations {
            guard let artKind = renderableArticulationKind(art.kind)
            else { continue }
            if artKind == .chokeCymbal {
                result.append(chokeArticulation(
                    anchor: anchor, notes: notes, stem: stem, duration: duration, isBeamed: isBeamed,
                    chordX: chordX, staffMidY: staffMidY, metrics: metrics,
                ))
                continue
            }
            let isAbove = articulationForcesAbove(artKind)
                ? true
                : (stem == .down)
            let positioned: CGFloat
            if articulationHugsNote(artKind) {
                positioned = closeToNoteY(
                    kind: artKind, isAbove: isAbove,
                    refY: isAbove ? (noteYs.min() ?? staffMidY) : (noteYs.max() ?? staffMidY),
                    topLineY: topLineY, lastStaffLine: lastStaffLine, metrics: metrics,
                )
            } else if isAbove {
                let baseY = (noteYs.min() ?? staffMidY) - metrics.sp * 0.5
                positioned = min(baseY, staffTopY - metrics.sp * 0.5)
            } else {
                let baseY = (noteYs.max() ?? staffMidY) + metrics.sp * 0.5
                positioned = max(baseY, staffBottomY + metrics.sp * 0.5)
            }
            let stackUnits = isAbove ? aboveCount : belowCount
            let stackOffset = metrics.sp * CGFloat(stackUnits) + (isAbove ? aboveExtra : belowExtra)
            var y = positioned + (isAbove ? -stackOffset : stackOffset)
            if let ink = baselineStraddlingInk(artKind) {
                // `y` is where a resting glyph's baseline — its edge nearest the note — goes; move this glyph's ink
                // edge nearest the note there instead (Y-down page, Y-up font).
                y += (isAbove ? ink.bottom : ink.top) * metrics.sp
                // Taller than the 1 sp slot: the next mark on this side stacks clear of the whole mark, a quarter
                // space past it.
                let room = max(0, ink.top - ink.bottom + 0.25 - 1) * metrics.sp
                if isAbove { aboveExtra += room } else { belowExtra += room }
            }
            result.append(.articulation(
                kind: artKind,
                origin: CGPoint(x: chordX, y: y),
                isAbove: isAbove,
                anchor: anchor,
            ))
            if isAbove { aboveCount += 1 } else { belowCount += 1 }
        }
        return result
    }

    /// Where a close-to-note glyph (staccato / tenuto) goes, staff-line aware: 1 sp into a space, 1.5 sp when the
    /// note is on a staff line, and 1 sp once the note reaches the outer staff line or beyond, then shifted by the
    /// glyph's ink-centre offset so the rendered mark lands exactly there. `refY` is the outermost notehead on the
    /// mark's side; `lastStaffLine` is the bottom drawn line as a half-space index down from the top line.
    private static func closeToNoteY(
        kind: LayoutElement.ArticulationKind, isAbove: Bool, refY: CGFloat, topLineY: CGFloat, lastStaffLine: Int,
        metrics: StaffMetrics,
    ) -> CGFloat {
        // `line` is MuseScore's half-space index from the top staff line (lines even, spaces odd); higher line ==
        // lower.
        let line = Int(((refY - topLineY) * 2 / metrics.sp).rounded())
        let halfSpaces = isAbove
            ? (line > 0 ? ((line + 1) & ~1) - 3 : line - 2)
            : (line < lastStaffLine ? (line & ~1) + 3 : line + 2)
        let reference = topLineY + CGFloat(halfSpaces) * 0.5 * metrics.sp
        let cp = UInt16(truncatingIfNeeded: ArticulationGlyph.codepoint(kind: kind, isAbove: isAbove))
        return reference - ArticulationGlyphMetrics.inkCenterOffset(codepoint: cp) * metrics.sp
    }
}
