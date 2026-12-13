// swiftlint:disable file_length
#if canImport(CoreGraphics)
    import CoreGraphics
#endif
import SheetMusicCore

extension LayoutEngine {
    /// One measure of one system, after `placeMeasureElements` and
    /// before the pass-2 translation into system coordinates: X is
    /// measure-local, Y is staff-local (staff top at `sp * 2`).
    ///
    /// Declared at type level rather than inside `buildSystem` so
    /// `synthesizeLineSpanners` can insert into the same buffer.
    struct UntranslatedMeasure {
        let measureIdx: Int
        /// The measure's full horizontal advance, including any
        /// end-of-system courtesy reservation at its trailing edge.
        let width: CGFloat
        /// Where the measure's own content ends — `width` minus the
        /// courtesy reservation, and so where the end barline sits.
        /// Equal to `width` for every measure that announces nothing.
        let contentWidth: CGFloat
        var perStaffElements: [Int: [LayoutElement]]
        /// Hidden annotations laid out under `showsInvisibleElements`,
        /// kept parallel to `perStaffElements` so the system-wide
        /// post-passes (lyric/melisma Y align) leave them alone.
        var perStaffInvisibleElements: [Int: [LayoutElement]]
        let staff0Measure: Measure?
        let tickCols: [Int: CGFloat]
        /// When non-nil, this entry is a multi-measure-rest run-start
        /// placeholder. Pass 2 emits a single H-bar LayoutMeasure for
        /// the run instead of the per-staff aggregation. The value is
        /// the source-measure count covered by the run.
        let multiMeasureRestCount: Int?
        /// HBox room before the measure (0 for the system's first). Every walk over the measures' x — pass 1's
        /// `xOffsets`, `extractLineSpanners` and pass 2 — advances by it before the measure.
        let leadingGap: CGFloat
        /// Beams whose chords are drawn on two staves, drawn once the staves are placed (`layOutCrossStaffBeams`).
        var crossStaffBeams: [CrossStaffBeam] = []
    }

    // MARK: - Per-system layout

    /// - Parameter widthPassAggregates: Every measure's tick aggregate as `packSystems`'s width pass computed it,
    ///   indexed by measure — what this reads when `context.cache` has no entry to serve it, rather than computing
    ///   the aggregate a second time. Empty means compute it here.
    /// - Parameter shownStaves: Which staves, in `Score.allStaves` order, this system draws
    ///   (`LayoutEngine.systemShownStaves`); empty means every one. A hidden staff is still placed — its clefs and
    ///   keys carry into the next system — but nothing of it is drawn and it takes no room: the system's
    ///   `staffOrigins`, `staffAddresses` and `staffGeometries` hold the shown staves only, under their own addresses,
    ///   and its system objects (tempo, rehearsal marks, measure numbers, …) move to the next shown staff, as
    ///   MuseScore moves them (`EngravingItem::effectiveStaffIdx`). Everything inside indexes staves score-wide.
    static func buildSystem( // swiftlint:disable:this function_body_length
        measureRange: Range<Int>,
        widths: [CGFloat],
        systemOriginY: CGFloat,
        isFirstSystem: Bool,
        trailingCourtesy: TrailingCourtesy? = nil,
        lineAggregates: [TickAggregate?] = [],
        activeClefs: inout [NotatedClef],
        activeKeys: inout [Int],
        widthPassAggregates: [TickAggregate?] = [],
        shownStaves: [Bool] = [],
        context: RenderContext,
    ) -> LayoutSystem {
        let metrics = context.metrics
        let spacing = metrics.spacing
        let allStaves = context.score.allStaves
        let flatIndexByAddress = Dictionary(
            allStaves.enumerated().map { ($1.address, $0) }, uniquingKeysWith: { first, _ in first },
        )
        func flatIndex(of address: StaffAddress) -> Int? {
            flatIndexByAddress[address]
        }
        let staves = allStaves.map(\.staff)
        let hidesStaves = shownStaves.count == staves.count && shownStaves.contains(false)
            && shownStaves.contains(true)
        func isShown(_ staffIdx: Int) -> Bool {
            !hidesStaves || shownStaves[staffIdx]
        }
        let shownIndices = staves.indices.filter(isShown)
        // Where the system's top-staff marks go — measure numbers, markers and jumps — and what the first staff's
        // spacing rule keys on.
        let topStaff = shownIndices.first ?? 0
        let addresses = allStaves.map(\.address)
        // Per-staff line geometry, parallel to `staves` (and therefore
        // to `staffOrigins`). `metrics.staffHeight` remains the
        // five-line REFERENCE height that step→Y placement is expressed
        // in; these carry each staff's own DRAWN height, which is what
        // the vertical stack below must advance by.
        let staffGeometries = staves.map {
            StaffLineGeometry(lineCount: $0.lineCount)
        }
        let staffHeights = staffGeometries.map { $0.height(sp: metrics.sp) }
        // Bracket gutter inputs: max column index +1, plus the largest
        // brace `staffCount` so tall braces (`braceLarge` /
        // `braceLarger`, whose glyph width balloons with `magx`) don't
        // overrun the staff name area.
        let gutterInfo = bracketGutterInfo(score: context.score)
        let bracketColumnCount = gutterInfo.columnCount
        let maxBraceStaffCount = gutterInfo.maxBraceStaffCount
        let partLabelWidth: CGFloat = labelWidth(
            score: context.score,
            metrics: metrics,
            useLong: isFirstSystem,
            bracketColumnCount: bracketColumnCount,
            maxBraceStaffCount: maxBraceStaffCount,
        )

        // Inter-system breathing room. MuseScore's style defaults
        // (`engraving/style/styledef.cpp`):
        //   * `staffUpperBorder` = 7sp — but it acts only on a
        //     page's *first* system, not every system; `systemGap`
        //     (configured at the exporter / view level) handles the
        //     distance between consecutive systems.
        //   * `staffDistance` = 6.5sp — total gap between adjacent
        //     staves *within* a system.
        // Our previous `topPad = bottomPad = 6sp` double-counted
        // that distance and produced systems ~50% taller than
        // MuseScore. 1sp leaves a hairline so glyph extents that
        // overshoot the staff don't graze the system above / below.
        // The value is now host-overridable.
        let topPad = metrics.sp * spacing.systemVerticalPadding
        let bottomPad = metrics.sp * spacing.systemVerticalPadding
        // Inter-staff vertical gap baseline. Combined with
        // `staffBottomPads[idx]` (lyrics / dynamics extent) and
        // the next staff's `staffTopPads` (2 sp baseline), this
        // approximates MuseScore's `Sid::staffDistance = 6.5 sp`.
        // 0.5 sp keeps total system height in line with
        // MuseScore's reference output without sacrificing
        // breathing room. The baseline is now host-overridable.
        let minGap = metrics.sp * spacing.minStaffGap

        // `staffBottomPads` is computed AFTER the untranslated
        // layout below — it depends on the actual south-skyline
        // Y of each staff (chord-pushed lyrics, melismas, etc.),
        // which only exists once `placeMeasureElements` has run.

        // --- Pass 1: place all measures untranslated ---
        //
        // Element auto-placement (e.g. `<StaffText>` getting bumped
        // above a high stem) makes each staff's vertical extent
        // dynamic — we can't size `staffTopPads` until we've seen
        // where the elements actually landed. Run `placeMeasureElements`
        // first into a per-staff buffer, then derive padding from
        // the resulting Y bounds, then translate in pass 2.
        // Per-staff effective measure durations so `placeMeasureElements`
        // receives the prevailing time signature (carried forward across
        // measures that contain no explicit `<TimeSignature>` element)
        // rather than deriving a local-scan-only fallback. Indexed as
        // `staffMeasureDurations[staffIdx]`. Read from the context — it
        // is built once at layout entry (see `LayoutEngine.layout`), NOT
        // once per system: `buildSystem` runs once per system, so
        // recomputing here would still be Θ(systems · staves · measures).
        let staffMeasureDurations = context.staffMeasureDurations
        // Cross-staff duration table for `tickColumns`, same
        // once-per-layout-call sourcing as `staffMeasureDurations` above.
        let sharedMeasureDurations = context.measureDurations
        var untranslated: [UntranslatedMeasure] = []
        var clefs = activeClefs
        var keys = activeKeys
        let plan = context.multiMeasureRestPlan
        // `widths` are slots: a measure's HBox room plus its own width.
        let gapBefore = roomsBefore(measureRange, gaps: context.horizontalGaps)
        // The measure that carries the end-of-system announcement: the
        // last one in the range that actually draws. A multi-measure-rest
        // run's interiors emit nothing, so the run's start announces for
        // them. `packSystems` reserved the width on the same index.
        let announcingMeasureIdx: Int? = trailingCourtesy == nil
            ? nil
            : measureRange.reversed().first { !plan.isInteriorOfRun($0) }
        let maxAboveVerses = staves.enumerated().map { staffIdx, staff in
            maxAboveLyricVerse(
                staff: staff, measures: measureRange, style: context.score.style.textPlacement,
                continuations: context.melismaContinuations.indices.contains(staffIdx)
                    ? context.melismaContinuations[staffIdx] : [],
                showsInvisibleElements: context.options.showsInvisibleElements,
            )
        }
        for (j, measureIdx) in measureRange.enumerated() {
            if plan.isInteriorOfRun(measureIdx) {
                // Run-interior: collapsed-bar emission is owned by the
                // run-start. Don't compute placement, don't advance the
                // active clef/key carry-over (rule 1 in the spec excludes
                // clef/key changes inside a run).
                continue
            }
            if let runLen = plan.runLength(startingAt: measureIdx) {
                // Run-start: skip per-staff placement entirely. Pass 2 will
                // synthesize an H-bar LayoutMeasure of width `widths[j]`
                // (which Task 6 set to `collapsedRunWidth`), less its HBox room.
                let staff0Measure: Measure? = measureIdx
                    < (staves.first?.measures.count ?? 0)
                    ? staves.first?.measures[measureIdx]
                    : nil
                untranslated.append(UntranslatedMeasure(
                    measureIdx: measureIdx,
                    width: widths[j] - gapBefore[j],
                    contentWidth: widths[j] - gapBefore[j] - courtesyReserve(
                        trailingCourtesy,
                        at: measureIdx,
                        announcingAt: announcingMeasureIdx,
                    ),
                    perStaffElements: [:],
                    perStaffInvisibleElements: [:],
                    staff0Measure: staff0Measure,
                    tickCols: [:],
                    multiMeasureRestCount: runLen,
                    leadingGap: gapBefore[j],
                ))
                continue
            }
            // Placement lays the measure out inside its CONTENT width;
            // the announcement lives in the reserved band beyond it, so
            // the notes never spread into the glyphs that follow the
            // end barline.
            let fullWidth = widths[j] - gapBefore[j]
            let w = fullWidth - courtesyReserve(
                trailingCourtesy,
                at: measureIdx,
                announcingAt: announcingMeasureIdx,
            )
            let synthesizeClefHere = j == 0
            let synthesizeKeySigHere = j == 0
            // A system head draws the clef it opens with in its header; any
            // other measure leaves it to the measure before, which draws it
            // before its barline (`LayoutEngine+BarlineClef`).
            let drawsLeadingClef = synthesizeClefHere
                || !leadingClefDrawnBefore(measureIdx: measureIdx, staves: staves, plan: plan)
            let schedule = computeHeaderSchedule(
                measureIdx: measureIdx,
                staves: staves,
                metrics: metrics,
                synthesizeClefForAllStaves: synthesizeClefHere,
                synthesizeKeySigForAllStaves: synthesizeKeySigHere,
                activeKeys: keys,
                leadingClefDrawnBefore: !drawsLeadingClef,
            )
            let followingClefsHere = followingClefs(after: measureIdx, staves: staves, plan: plan)
            // Reuse the aggregate `crossStaffMinimumMeasureWidth`
            // already computed for this measure during `packSystems`'s
            // width pass instead of recomputing `aggregatedTickWeights`
            // a second time. Key: `measures`, `sp`, `division`, AND
            // `measureDuration` — see `LayoutCache.Entry.measureDuration`'s
            // doc for why the prevailing (carried-forward) duration must
            // be part of the predicate, not just the measure's own
            // (unchanged) content.
            //
            // This lookup is a MISS only when `context.cache` itself is
            // nil (caching disabled): `packSystems`'s width pass always
            // populates `entries[measureIdx]` — hit or miss — for every
            // index in `0 ..< measureCount` before any system is built,
            // so a real cache always finds an entry here. Without one the
            // width pass hands its aggregates over directly.
            let cachedAggregate = context.cache?
                .entries[measureIdx]?.tickAggregate
            if cachedAggregate != nil {
                context.cache?.tickAggregateHits += 1
            }
            // As spaced with the next measure after it on this line, where that moves its floors
            // (`LayoutEngine+LyricJoin`) — the aggregate its width was justified by.
            let lineAggregate = lineAggregates.indices.contains(j) ? lineAggregates[j] : nil
            let widthPassAggregate = measureIdx < widthPassAggregates.count
                ? widthPassAggregates[measureIdx] : nil
            let aggregate = lineAggregate ?? cachedAggregate ?? widthPassAggregate ?? aggregatedTickWeights(
                staves: staves,
                measureIdx: measureIdx,
                metrics: metrics,
                division: context.score.division,
                measureDuration: measureDuration(
                    sharedMeasureDurations, at: measureIdx,
                ),
                graceNoteMag: context.options.graceNoteMag,
                chordSymbolCase: context.score.style.chordSymbolCase,
            )
            let tickCols = tickColumns(
                aggregate: aggregate,
                metrics: metrics,
                headerSchedule: schedule,
                width: w,
            )
            // `<endRepeat>` is a flag on the canonical staff's measure,
            // not a `<BarLine>` element, and it applies to the whole
            // system — so it is read once here rather than per staff.
            let endsRepeat = staves.first.map {
                measureIdx < $0.measures.count
                    && $0.measures[measureIdx].endRepeatCount != nil
            } ?? false
            var perStaff: [Int: [LayoutElement]] = [:]
            var perStaffInvisible: [Int: [LayoutElement]] = [:]
            var synthesizedEndBarLineIndices: [Int: Int] = [:]
            // Chords drawn on a sibling staff: what each staff's placement handed over, and the beams across two
            // staves. The clefs as the measure starts, because a staff placed before its sibling has already moved
            // its own entry in `clefs` to the end of the measure.
            var relocationsByStaff: [Int: (visible: [Int: Int], invisible: [Int: Int])] = [:]
            var measureCrossStaffBeams: [CrossStaffBeam] = []
            let clefsAtMeasureStart = clefs
            let laneByStaff = systemElementsByStaff(
                measureIdx: measureIdx, score: context.score, addresses: addresses, isShown: isShown,
            )
            for (staffIdx, staff) in staves.enumerated() {
                guard measureIdx < staff.measures.count else { continue }
                let m = staff.measures[measureIdx]
                let synthClef: String? = synthesizeClefHere
                    ? clefs[staffIdx].rawType
                    : nil
                let synthKey: Int? = synthesizeKeySigHere
                    ? keys[staffIdx]
                    : nil
                let part = context.score.parts[allStaves[staffIdx].address.partIndex]
                let isPitchedStaff = !part.instrument.useDrumset && staff.group != "percussion"
                let drumMap: [Int: Int]? =
                    part.instrument.useDrumset
                        ? part.instrument.drumLineMap
                        : nil
                let drumNoteheads = part.instrument.drumNoteheads
                let totalMeasures = staves.first?.measures.count ?? 0
                let lastMeasure = measureIdx == totalMeasures - 1
                let incomingMelismas = context.melismaContinuations
                    .indices.contains(staffIdx)
                    && context.melismaContinuations[staffIdx]
                    .indices.contains(measureIdx)
                    ? context.melismaContinuations[staffIdx][measureIdx]
                    : []
                let address = allStaves[staffIdx].address
                let systemElementsForStaff = laneByStaff[staffIdx] ?? []
                let measDuration = measureDuration(
                    staffMeasureDurations[staffIdx], at: measureIdx,
                )
                let laneAnchors = scoreWideLaneAnchors(
                    for: systemElementsForStaff, measureIndex: measureIdx, division: context.score.division,
                ) {
                    staves.indices.compactMap { other in
                        guard staves[other].measures.indices.contains(measureIdx) else { return nil }
                        let durations = staffMeasureDurations[other]
                        return (
                            allStaves[other].address,
                            staves[other].measures[measureIdx],
                            { measureDuration(durations, at: measureIdx) },
                        )
                    }
                }
                let staffCountInPart = context.score.parts.indices.contains(address.partIndex)
                    ? context.score.parts[address.partIndex].staves.count : 1
                let breathOwners = barHeadBreathOwners(measureIdx: measureIdx, in: staff)
                let staffMoves = movedChords(
                    in: m, staffIndexInPart: address.staffIndexInPart, of: part,
                    measureDuration: measDuration, division: context.score.division,
                    targetClefAtStart: { sibling in
                        flatIndex(of: StaffAddress(partIndex: address.partIndex, staffIndexInPart: sibling))
                            .map { clefsAtMeasureStart[$0] }
                    },
                    targetMeasure: { sibling in
                        let measures = part.staves[sibling].measures
                        return measures.indices.contains(measureIdx) ? measures[measureIdx] : nil
                    },
                )
                let placementInputs = LayoutCache.PlacementInputs(
                    measure: m,
                    isPitchedStaff: isPitchedStaff,
                    width: w,
                    metricsSp: metrics.sp,
                    activeClef: clefs[staffIdx],
                    activeKey: keys[staffIdx],
                    lineCount: staffGeometries[staffIdx].lineCount,
                    initialClefRawType: synthClef,
                    initialKeyForSynth: synthKey,
                    headerSchedule: schedule,
                    tickColumns: tickCols,
                    division: context.score.division,
                    drumLineMap: drumMap,
                    drumNoteheads: drumNoteheads,
                    isLastMeasure: lastMeasure,
                    endsRepeat: endsRepeat,
                    isFirstSystem: isFirstSystem,
                    incomingMelismas: incomingMelismas,
                    graceNoteMag: context.options.graceNoteMag,
                    systemElements: systemElementsForStaff,
                    scoreWideLaneAnchors: laneAnchors,
                    showsInvisibleElements: context.options.showsInvisibleElements,
                    lyricsVisible: context.options.lyricsVisible,
                    lyricsScale: metrics.lyricsScale,
                    measureDuration: measDuration,
                    textPlacementStyle: context.score.style.textPlacement,
                    chordSymbolCase: context.score.style.chordSymbolCase,
                    maxAboveLyricVerse: maxAboveVerses[staffIdx],
                    drawsLeadingClef: drawsLeadingClef,
                    followingClef: followingClefsHere[staffIdx],
                    staffCountInPart: staffCountInPart,
                    barHeadBreathOwners: breathOwners,
                    movedChords: staffMoves,
                )
                let els: [LayoutElement]
                let invisibleEls: [LayoutElement]
                let synthesizedEndBarLineIndex: Int?
                let newClef: NotatedClef
                let newKey: Int
                let staffRelocations: (visible: [Int: Int], invisible: [Int: Int])
                let staffCrossBeams: [CrossStaffBeam]
                if let cached = context.cache?
                    .entries[measureIdx]?.placements[staffIdx],
                    cached.inputs == placementInputs
                {
                    els = cached.elements
                    invisibleEls = cached.invisibleElements
                    synthesizedEndBarLineIndex = cached
                        .synthesizedEndBarLineIndex
                    newClef = cached.newClef
                    newKey = cached.newKey
                    staffRelocations = (cached.relocations, cached.invisibleRelocations)
                    staffCrossBeams = cached.crossStaffBeams
                    context.cache?.placementHits += 1
                } else {
                    let result = placeMeasureElements(
                        measure: m,
                        staffAddress: allStaves[staffIdx].address,
                        measureIndex: measureIdx,
                        isPitchedStaff: isPitchedStaff,
                        width: w,
                        metrics: metrics,
                        options: context.options,
                        activeClef: clefs[staffIdx],
                        activeKey: keys[staffIdx],
                        lineGeometry: staffGeometries[staffIdx],
                        initialClefRawType: synthClef,
                        initialKeyForSynth: synthKey,
                        headerSchedule: schedule,
                        tickColumns: tickCols,
                        division: context.score.division,
                        measureDuration: measDuration,
                        drumLineMap: drumMap,
                        drumNoteheads: drumNoteheads,
                        isLastMeasure: lastMeasure,
                        endsRepeat: endsRepeat,
                        isFirstSystem: isFirstSystem,
                        incomingMelismas: incomingMelismas,
                        systemElements: systemElementsForStaff,
                        scoreWideLaneAnchors: laneAnchors,
                        textPlacementStyle: context.score.style.textPlacement,
                        chordSymbolCase: context.score.style.chordSymbolCase,
                        maxAboveLyricVerse: maxAboveVerses[staffIdx],
                        drawsLeadingClef: drawsLeadingClef,
                        followingClef: followingClefsHere[staffIdx],
                        staffCountInPart: staffCountInPart,
                        barHeadBreathOwners: breathOwners,
                        movedChords: staffMoves,
                    )
                    els = result.elements
                    invisibleEls = result.invisibleElements
                    synthesizedEndBarLineIndex = result
                        .synthesizedEndBarLineIndex
                    newClef = result.clef
                    newKey = result.key
                    staffRelocations = (result.relocations, result.invisibleRelocations)
                    staffCrossBeams = result.crossStaffBeams
                    context.cache?.placementMisses += 1
                    if var entry = context.cache?.entries[measureIdx] {
                        var placement = LayoutCache.StaffPlacement(
                            inputs: placementInputs,
                            elements: els,
                            invisibleElements: invisibleEls,
                            synthesizedEndBarLineIndex: synthesizedEndBarLineIndex,
                            newClef: newClef,
                            newKey: newKey,
                        )
                        placement.relocations = result.relocations
                        placement.invisibleRelocations = result.invisibleRelocations
                        placement.crossStaffBeams = result.crossStaffBeams
                        entry.placements[staffIdx] = placement
                        context.cache?.entries[measureIdx] = entry
                    }
                }
                if !staffRelocations.visible.isEmpty || !staffRelocations.invisible.isEmpty {
                    relocationsByStaff[staffIdx] = staffRelocations
                }
                measureCrossStaffBeams += staffCrossBeams
                clefs[staffIdx] = newClef
                keys[staffIdx] = newKey
                perStaff[staffIdx] = els
                if let synthesizedEndBarLineIndex {
                    synthesizedEndBarLineIndices[staffIdx] =
                        synthesizedEndBarLineIndex
                }
                if !invisibleEls.isEmpty {
                    perStaffInvisible[staffIdx] = invisibleEls
                }
            }
            // End-of-system courtesy signatures, in the band reserved
            // past the end barline. Appended AFTER the per-measure
            // placement cache is written above — like the measure number
            // below — so a cached `StaffPlacement` never carries an
            // announcement that belongs to a boundary it knows nothing
            // about. The clef is this staff's carry-out one, which the
            // loop above just settled, so a courtesy of a change to C
            // cancels at the positions that clef actually uses.
            if let courtesy = trailingCourtesy,
               measureIdx == announcingMeasureIdx
            {
                for staffIdx in staves.indices
                    where perStaff[staffIdx] != nil
                {
                    if !courtesy.keys.isEmpty,
                       let index = synthesizedEndBarLineIndices[staffIdx],
                       let element = perStaff[staffIdx]?[index],
                       case let .barLine(subtype, origin, halfHeight, measureIndex, role) = element,
                       subtype == nil
                    {
                        perStaff[staffIdx]?[index] = .barLine(
                            subtype: "double",
                            origin: origin,
                            halfHeight: halfHeight,
                            measureIndex: measureIndex,
                            role: role,
                        )
                    }
                    perStaff[staffIdx, default: []].append(
                        contentsOf: courtesyElements(
                            courtesy,
                            staffIndex: staffIdx, staff: allStaves[staffIdx].address,
                            contentWidth: w,
                            clef: clefs[staffIdx],
                            lineGeometry: staffGeometries[staffIdx],
                            metrics: metrics,
                        ),
                    )
                }
            }
            // Chords and rests drawn on a sibling staff go to that staff's buffer, with the marks and beams drawn with
            // them — after the courtesy pass above, which still indexes each staff's buffer as placement left it.
            // A staff with no hidden element has no invisible buffer yet: what is placed is what `perStaff` holds.
            // What a staff this system hides would hand over stays with it and goes when it goes: MuseScore draws
            // nothing whose own staff is hidden, wherever it would be drawn (`Measure::visible(staffIdx)`).
            let placedStaves = Set(perStaff.keys)
            let handingOver = relocationsByStaff.filter { isShown($0.key) }
            relocateMovedElements(
                handingOver.mapValues(\.visible), in: &perStaff, placedStaves: placedStaves,
                addressOf: { allStaves[$0].address }, flatIndex: flatIndex(of:),
            )
            relocateMovedElements(
                handingOver.mapValues(\.invisible), in: &perStaffInvisible, placedStaves: placedStaves,
                addressOf: { allStaves[$0].address }, flatIndex: flatIndex(of:),
            )
            // Measure number — TOP STAFF ONLY. Engraving convention
            // places a single number above the topmost staff; how often
            // is `options.measureNumbers` (every system head by default,
            // optionally every N-th measure on top of that). Irregular
            // measures (anacrusis) suppress the label.
            //
            // The origin is measure-local, so an interval label lands
            // just left of its own leading barline exactly the way a
            // system-head label lands left of the system's.
            //
            // Emitted HERE rather than in pass 2 so the element sits in
            // the per-staff buffer the skyline autoplace pass operates
            // on. Staff-local Y: the staff top is at `sp * 2`, so
            // `sp * 2 - sp * 1.5` reproduces pass 2's
            // `staffOrigins[0].y - sp * 1.5` after translation.
            //
            // Appended AFTER the per-measure placement cache is written
            // above, so a cached `StaffPlacement` never carries a label
            // and toggling the policy cannot serve a stale one.
            //
            // "Top" is the top SHOWN staff: a measure number is a system object, and moves down with the others when
            // the top staff is hidden as empty.
            if !staves.isEmpty,
               let displayed = context.score.displayedMeasureNumber(
                   at: measureIdx,
               ),
               context.options.measureNumbers.drawsLabel(
                   displayedNumber: displayed,
                   isSystemStart: untranslated.isEmpty,
               )
            {
                perStaff[topStaff, default: []].append(.measureNumber(
                    text: "\(displayed)",
                    origin: CGPoint(
                        x: -metrics.sp * 0.5,
                        y: metrics.sp * 0.5,
                    ),
                ))
            }
            // Markers and jumps — TOP STAFF ONLY, emitted here for the measure number's reason: this is the buffer the
            // skyline autoplace pass works on, and they are what it places last. Appended after the placement cache is
            // written, like the number. Pass 2 lifts them back out into `LayoutMeasure.markers` / `.jumps`. They are
            // read from, and named after, the score's first staff, which holds them; drawn on the top shown staff.
            if let first = staves.first, measureIdx < first.measures.count, let owner = allStaves.first?.address {
                // Hidden barlines count: MuseScore lays them out with their width all the same.
                let barElements = (perStaff[topStaff] ?? []) + (perStaffInvisible[topStaff] ?? [])
                let previous = untranslated.last.map {
                    (
                        elements: ($0.perStaffElements[topStaff] ?? [])
                            + ($0.perStaffInvisibleElements[topStaff] ?? []),
                        width: $0.width, contentWidth: $0.contentWidth,
                    )
                }
                let navigation = navigationElements(
                    for: first.measures[measureIdx], measureIndex: measureIdx, staff: owner,
                    frame: NavigationFrame(
                        barLines: NavigationBarLines(
                            start: startBarLine(in: barElements, previous: previous, sp: metrics.sp),
                            end: endBarLine(in: barElements, contentWidth: w, sp: metrics.sp) ?? BarLineSpan(at: w),
                        ),
                        staffBottom: metrics.sp * 2 + staffHeights[topStaff],
                        metrics: metrics,
                        showsInvisible: context.options.showsInvisibleElements,
                    ),
                )
                if !navigation.visible.isEmpty {
                    perStaff[topStaff, default: []].append(contentsOf: navigation.visible)
                }
                // Hidden marks ride the invisible buffer: translated in pass 2 into `invisibleElements`, never in the
                // skyline, the staff pads or the autoplace pass.
                if !navigation.hidden.isEmpty {
                    perStaffInvisible[topStaff, default: []].append(contentsOf: navigation.hidden)
                }
            }
            let staff0Measure: Measure? = measureIdx
                < (staves.first?.measures.count ?? 0)
                ? staves.first?.measures[measureIdx]
                : nil
            untranslated.append(UntranslatedMeasure(
                measureIdx: measureIdx,
                width: fullWidth,
                contentWidth: w,
                perStaffElements: perStaff,
                perStaffInvisibleElements: perStaffInvisible,
                staff0Measure: staff0Measure,
                tickCols: tickCols,
                multiMeasureRestCount: nil,
                leadingGap: gapBefore[j],
                crossStaffBeams: measureCrossStaffBeams,
            ))
        }

        // Every row starts from the same staff-edge baseline. Its explicit identity is
        // carried by syllables and decorations, so autoplace can align the entire row
        // while preserving each author's offset and multiline baseline conversion.

        // --- Skyline autoplace ---
        //
        // One pass per staff over the whole system, in MuseScore's
        // `layoutSystemElements` order. Runs after the lyric-Y
        // alignment above (so verse rows are already uniform) and
        // before the Y-bounds computation below (so `staffTopPads` /
        // `staffBottomPads` measure the POST-autoplace extents).
        // Horizontal coordinates are measure-local here, so the pass
        // receives each measure's accumulated system X.
        var contentWidth: CGFloat = partLabelWidth
        var xOffsets: [CGFloat] = []
        for um in untranslated {
            contentWidth += um.leadingGap
            xOffsets.append(contentWidth)
            contentWidth += um.width
        }
        // --- Hyphen trails that cross a barline ---
        //
        // `placeMeasureElements` keeps its per-verse trail inside a
        // per-measure pass, so a word split across a barline lost its
        // hyphen. MuseScore's is a spanner segmented per SYSTEM, and
        // the dash count is computed over the whole segment — so this
        // runs here, where the system's measures and their x offsets
        // are both in hand, rather than as a longer trail. After the
        // lyric-Y alignment above (the dashes take the aligned row's
        // y) and before autoplace below (a cross-measure dash moves by
        // the same rules as a within-measure one). See
        // `LayoutEngine+LyricHyphenSpans`.
        if context.options.lyricsVisible {
            emitCrossMeasureLyricHyphens(
                into: &untranslated,
                staffCount: staves.count,
                score: context.score,
                xOffsets: xOffsets,
                metrics: metrics,
            )
        }

        // --- Line spanners into the pass-1 buffer ---
        //
        // Before the autoplace block below, not after: its writeback
        // only touches staves that already have a buffer entry, so a
        // segment inserted later into a staff without one would be
        // dropped silently.
        synthesizeLineSpanners(
            into: &untranslated,
            anchors: hidesStaves
                ? movingSystemSpanners(context.spannerAnchors, staffCount: staves.count, isShown: isShown)
                : context.spannerAnchors,
            measureRange: measureRange,
            staffCount: staves.count,
            staffGeometries: staffGeometries,
            xOffsets: xOffsets,
            systemWidth: contentWidth,
            ottavaNumbersOnly: context.score.style.ottavaNumbersOnly,
            isStaffShown: isShown,
            metrics: metrics,
        )

        // --- Hidden staves leave the buffer ---
        //
        // Everything of a staff this system hides goes here, once nothing more is written into the buffer: after the
        // placement above (which a hidden staff still runs, for the clef and key it carries out) and the passes that
        // insert into every staff's entry. From here on a hidden staff has no entry, so the skyline, the staff pads,
        // the spanner extraction and pass 2 see only the shown ones.
        if hidesStaves {
            for index in untranslated.indices {
                for staffIdx in staves.indices where !isShown(staffIdx) {
                    untranslated[index].perStaffElements[staffIdx] = nil
                    untranslated[index].perStaffInvisibleElements[staffIdx] = nil
                }
            }
        }

        do {
            for staffIdx in shownIndices {
                // The staff's OWN drawn band: placement puts the top
                // line at `sp * 2`, and a staff that draws `n` lines
                // ends its own height below that (zero for one line).
                // `metrics.staffHeight` is the five-line REFERENCE
                // height and would overshoot.
                let staffTopLocal = metrics.sp * 2
                let staffBottomLocal = staffTopLocal
                    + staffHeights[staffIdx]
                var perStaff: [[LayoutElement]] = untranslated.map {
                    $0.perStaffElements[staffIdx] ?? []
                }
                // Horizontal first: an annotation that overflows the
                // system's right edge is pulled back inside before the
                // vertical pass measures anything, so the stack it
                // computes reflects the X the renderer will actually
                // draw at. A wrapped system's edge is the width it was
                // wrapped to, not its last barline: a short last line
                // stops short of it (`shouldJustify`), and a mark there
                // may run on into the empty room past that barline, as
                // it does in MuseScore.
                HorizontalClampPass.run(
                    measures: &perStaff,
                    xOffsets: xOffsets,
                    systemLeftX: xOffsets.first ?? 0,
                    systemRightX: context.options.wrapToViewWidth
                        ? max(contentWidth, context.availableWidth) : contentWidth,
                    metrics: metrics,
                )
                SkylineAutoplacePass.run(
                    measures: &perStaff,
                    xOffsets: xOffsets,
                    systemRightX: contentWidth,
                    staffTop: staffTopLocal,
                    staffBottom: staffBottomLocal,
                    metrics: metrics,
                )
                for (mIdx, els) in perStaff.enumerated()
                    where untranslated[mIdx]
                    .perStaffElements[staffIdx] != nil
                {
                    untranslated[mIdx]
                        .perStaffElements[staffIdx] = els
                }
            }
        }

        // --- Per-staff Y bounds from the untranslated elements ---
        //
        // Mirrors MuseScore's "skyline" — the highest and lowest
        // points each staff actually paints, which feeds the
        // adaptive staff distance below. Staff top in placement
        // coords sits at `sp * 2` (see `staffMidY` in
        // `placeMeasureElements`); the bottom is at `sp * 6` for
        // a 5-line staff. Anything outside that range pushes the
        // adjacent staff away so they don't overlap.
        //
        // The bottom is per-staff: a staff that draws fewer lines
        // occupies a shorter band, so ink that a five-line staff would
        // have contained now counts as south overflow and correctly
        // widens the gap below it.
        let staffTopLocal: CGFloat = metrics.sp * 2
        let staffBottomLocals: [CGFloat] = staffHeights.map {
            staffTopLocal + $0
        }
        var staffMinY = Array(
            repeating: CGFloat.infinity, count: staves.count,
        )
        var staffMaxY = Array(
            repeating: -CGFloat.infinity, count: staves.count,
        )
        for um in untranslated {
            for (staffIdx, els) in um.perStaffElements {
                for el in els {
                    for y in elementYPoints(el, sp: metrics.sp) {
                        if y < staffMinY[staffIdx] {
                            staffMinY[staffIdx] = y
                        }
                        if y > staffMaxY[staffIdx] {
                            staffMaxY[staffIdx] = y
                        }
                    }
                }
            }
        }

        // --- Adaptive per-staff top padding ---
        let staffTopPads: [CGFloat] = staves.indices.map { idx in
            let topOverflow: CGFloat = staffMinY[idx].isFinite
                ? max(
                    0,
                    staffTopLocal - staffMinY[idx]
                        + metrics.sp * 0.5,
                )
                : 0
            // First staff falls under the system's `topPad`
            // already. For subsequent staves, MuseScore's
            // `Sid::staffDistance = 6.5 sp` is the total gap
            // between adjacent staves. We split that across
            // `staffBottomPads[idx-1] + minGap + this baseline`,
            // so the baseline carries roughly 2 sp of clearance
            // — enough that the upper staff's lyrics or staff-
            // text dynamics don't visually fuse with this
            // staff's top line. "First" is the first staff drawn.
            let baseline: CGFloat = idx == topStaff ? 0 : metrics.sp * 2
            return baseline + topOverflow
        }

        // --- Adaptive per-staff bottom padding ---
        //
        // Two sources feed the gap below a staff:
        //   - A verse-count estimate that matches MuseScore's
        //     default `Sid::staffDistance = 6.5 sp` for a staff
        //     with one verse (1.5 sp `lyricsMinBottomDistance` +
        //     1.7 sp verse stride; see
        //     `engraving/style/styledef.cpp:92-99`).
        //   - The measured south skyline (`staffMaxY`), which
        //     captures chord-pushed lyrics + melisma rules +
        //     hyphens that can dip well below the verse-count
        //     estimate when low notes / ties are present.
        //
        // We take the max so the default case stays page-count
        // compatible with MuseScore while chord-pushed measures
        // get the extra room they need (see
        // `LyricsLayout::addToSkyline`,
        // `lyricslayout.cpp:707`).
        let staffBottomPads: [CGFloat] = staves.enumerated().map { idx, staff in
            var maxLyricsVerses = 0
            for mIdx in measureRange {
                guard mIdx < staff.measures.count else { continue }
                for voice in staff.measures[mIdx].voices {
                    for el in voice.elements {
                        if case let .chord(c) = el {
                            let nonEmpty = c.lyrics.count(where: {
                                !$0.text.isEmpty
                            })
                            maxLyricsVerses = max(
                                maxLyricsVerses, nonEmpty,
                            )
                        }
                    }
                }
            }
            let basePad: CGFloat = metrics.sp * 2.5
            // The verse rows' reach at the lyric scale (`lyricRowOffset`); the 1.5 sp clearance is not a lyric size.
            let lyricsEstimate: CGFloat = maxLyricsVerses > 0
                ? metrics.sp * 1.5
                + lyricRowOffset(row: maxLyricsVerses, metrics: metrics)
                : 0
            let southExtent: CGFloat = staffMaxY[idx].isFinite
                ? max(0, staffMaxY[idx] - staffBottomLocals[idx])
                : 0
            // Clearance constant stays smaller than MuseScore's
            // raw `lyricsMinBottomDistance = 1.5 sp` because our
            // `staffTopPads` baseline already adds another ~2 sp
            // above the next staff — together they reach the
            // 1.5 sp lyric-bottom-to-next-staff minimum without
            // bloating the page count. The same 0.5 sp matches
            // MuseScore's `Sid::minVerticalDistance` for general
            // skyline padding (`styledef.cpp:772`).
            let measuredPad = southExtent + metrics.sp * 0.5
            return max(basePad, lyricsEstimate, measuredPad)
        }

        // --- Compute staffOrigins from cumulative extent ---
        //
        // Score-wide, like every other per-staff array here; only the shown staves stack. A hidden staff keeps a
        // placeholder nothing reads — it has no buffer entry left — and leaves the system's arrays at the end.
        var staffOrigins = [CGPoint](
            repeating: CGPoint(x: partLabelWidth, y: topPad), count: staves.count,
        )
        var currentY: CGFloat = topPad
        for (position, idx) in shownIndices.enumerated() {
            currentY += staffTopPads[idx]
            staffOrigins[idx] = CGPoint(
                x: partLabelWidth, y: currentY,
            )
            if position < shownIndices.count - 1 {
                // Advance past the staff just placed, by ITS drawn
                // height — a 1-line staff leaves the next staff 4 sp
                // higher than a 5-line one would.
                currentY += staffHeights[idx]
                    + staffBottomPads[idx] + minGap
            }
        }

        // Beams across two staves, now that both staves have a place.
        for index in untranslated.indices where !untranslated[index].crossStaffBeams.isEmpty {
            layOutCrossStaffBeams(
                untranslated[index].crossStaffBeams,
                in: &untranslated[index].perStaffElements,
                flatIndex: flatIndex(of:),
                staffOriginY: { staffOrigins[$0].y },
                metrics: metrics,
            )
        }

        // Build LayoutBrackets — one per visible BracketItem on each
        // staff. `span` overshooting the last staff is silently
        // clamped, mirroring MuseScore's `BracketItem::staffIdx2`.
        var brackets: [LayoutBracket] = []
        for (partIdx, part) in context.score.parts.enumerated() {
            guard let partFirstFlat = allStaves.firstIndex(where: {
                $0.address.partIndex == partIdx
            }) else { continue }
            for (staffIdxInPart, staff) in part.staves.enumerated() {
                let originFlat = partFirstFlat + staffIdxInPart
                guard originFlat < staffOrigins.count else { continue }
                for bi in staff.brackets where bi.visible
                    && bi.type != .noBracket
                {
                    let endFlat = min(
                        originFlat + bi.span - 1,
                        staffOrigins.count - 1,
                    )
                    guard let trimmed = trimmedBracketSpan(
                        bi, from: originFlat, to: endFlat, isShown: isShown, style: context.score.style,
                    ) else { continue }
                    let topY = staffOrigins[trimmed.first].y
                    // Bottom edge of the LAST spanned staff, by its
                    // own drawn height.
                    let bottomY = staffOrigins[trimmed.last].y
                        + staffHeights[trimmed.last]
                    brackets.append(LayoutBracket(
                        type: bi.type,
                        topY: topY,
                        bottomY: bottomY,
                        column: bi.column,
                        staffCount: trimmed.shownCount,
                    ))
                }
            }
        }

        // Per-Part labels. Multi-staff parts (Piano grand staff)
        // collapse to a single label centered between the topmost
        // and bottommost spanned staves, matching engraving
        // convention. Single-staff parts trivially center on their
        // one staff.
        let labels: [LayoutPartLabel] = context.score.parts.enumerated().compactMap { partIdx, part in
            let text: String
            if isFirstSystem {
                text = part.instrument.longName
                    ?? part.trackName
                    ?? ""
            } else {
                text = part.instrument.shortName ?? ""
            }
            // Locate the part's flat-staff range. A part with no
            // entries in `allStaves` (shouldn't normally happen — a
            // Part declares staves that always end up flattened)
            // is skipped silently. Only shown staves count: the name moves to the part's first shown staff and
            // centers on its shown ones, and a part with none shown has no name in this system
            // (`SystemLayout::layoutInstrumentNames`, `rendering/score/systemlayout.cpp:2748-2817`).
            guard let firstFlat = allStaves.indices.first(where: {
                allStaves[$0].address.partIndex == partIdx && isShown($0)
            }), let lastFlat = allStaves.indices.last(where: {
                allStaves[$0].address.partIndex == partIdx && isShown($0)
            }) else { return nil }
            let topY = staffOrigins[firstFlat].y
            // Bottom edge of the part's last staff, by its own drawn
            // height, so a multi-staff label stays centered on the
            // ink it labels.
            let bottomY = staffOrigins[lastFlat].y
                + staffHeights[lastFlat]
            let centerY = (topY + bottomY) / 2
            // Right-edge X for the trailing-anchored label glyphs.
            // Sits one `sp` left of the staff plus one extra `sp`
            // per bracket column, so the rightmost glyph never
            // overlaps a brace or angle bracket spine. For tall
            // braces (`staffCount ≥ 3`) the glyph width exceeds the
            // column-only allowance — `extraBraceShift` pushes the
            // label further left to maintain a 0.5 sp clearance from
            // the brace's left edge (right edge sits 0.3 sp inside
            // `staffOriginX`, glyph extends `glyphHorizontalExtent`
            // further to the left).
            let braceExtent = maxBraceStaffCount > 0
                ? BraceMetrics.glyphHorizontalExtent(
                    staffCount: maxBraceStaffCount, sp: metrics.sp,
                )
                : 0
            let extraBraceShift = max(
                0,
                braceExtent
                    - metrics.sp * 0.2
                    - CGFloat(bracketColumnCount) * metrics.sp,
            )
            let labelRightX = partLabelWidth
                - metrics.sp
                - CGFloat(bracketColumnCount) * metrics.sp
                - extraBraceShift
            return LayoutPartLabel(
                text: text,
                origin: CGPoint(x: labelRightX, y: centerY),
                elementID: .partName(partIndex: partIdx, form: isFirstSystem ? .long : .short),
            )
        }

        // --- Line spanners out of the pass-1 buffer ---
        let systemSpanners = extractLineSpanners(
            from: &untranslated,
            staffOrigins: staffOrigins,
            partLabelWidth: partLabelWidth,
            metrics: metrics,
        )

        // --- Pass 2: translate elements with adjusted origins ---
        var layoutMeasures: [LayoutMeasure] = []
        var staffLineGaps: [Range<CGFloat>] = []
        var xCursor: CGFloat = partLabelWidth
        for um in untranslated {
            xCursor += um.leadingGap
            if let gap = staffLineGap(
                after: layoutMeasures.last, room: um.leadingGap, endingAt: xCursor, sp: metrics.sp,
            ) {
                staffLineGaps.append(gap)
            }
            if let runLen = um.multiMeasureRestCount {
                // Determine barline subtype from the last source measure of
                // the run. All staves agree on barline subtype (rule 1 of
                // collapsibility excludes per-staff content differences).
                // Mirrors the placeMeasureElements convention: prefer the
                // last explicit `<BarLine>` voice element, otherwise fall
                // back to "end" (thin + thick) when the run ends at the
                // score's final measure, otherwise nil (single line).
                let lastMeasureIdx = um.measureIdx + runLen - 1
                let totalMeasures = staves.first?.measures.count ?? 0
                let isLastMeasureOfScore = lastMeasureIdx == totalMeasures - 1
                var barSubtype: String?
                var runEndsRepeat = false
                if let firstStaff = staves.first,
                   lastMeasureIdx < firstStaff.measures.count
                {
                    let lastMeasure = firstStaff.measures[lastMeasureIdx]
                    runEndsRepeat = lastMeasure.endRepeatCount != nil
                    for voice in lastMeasure.voices {
                        for el in voice.elements {
                            if case let .barLine(b) = el {
                                barSubtype = b.subtype
                            }
                        }
                    }
                }
                // Same precedence the per-measure path uses: an explicit
                // `<BarLine>` wins, then the `<endRepeat>` flag, then the
                // score-final "end", then the courtesy-key double.
                if barSubtype == nil, runEndsRepeat {
                    barSubtype = "end-repeat"
                }
                if barSubtype == nil, isLastMeasureOfScore {
                    barSubtype = "end"
                }
                if barSubtype == nil,
                   um.measureIdx == announcingMeasureIdx,
                   let courtesy = trailingCourtesy,
                   !courtesy.keys.isEmpty
                {
                    barSubtype = "double"
                }

                // Emit one H-bar + one barline per staff.
                // Count text appears only above the top staff (count == 0
                // on lower staves instructs the renderer to draw the bar
                // glyph without the number).
                var elements: [LayoutElement] = []
                for staffIdx in shownIndices {
                    guard staffIdx < staffOrigins.count else { continue }
                    let staffY = staffOrigins[staffIdx].y
                    let staffCenterY = staffY + staffHeights[staffIdx] / 2
                    elements.append(.multiMeasureRest(
                        count: runLen,
                        origin: CGPoint(
                            x: um.contentWidth / 2, y: staffCenterY,
                        ),
                    ))
                    // A run that ends the system announces too. Pass 2
                    // has already applied the staff origins here, so the
                    // staff-local glyphs get the same shift the normal
                    // path applies during translation.
                    if let courtesy = trailingCourtesy,
                       um.measureIdx == announcingMeasureIdx
                    {
                        let yOffset = staffY - metrics.sp * 2
                        elements.append(contentsOf: courtesyElements(
                            courtesy,
                            staffIndex: staffIdx, staff: allStaves[staffIdx].address,
                            contentWidth: um.contentWidth,
                            clef: clefs[staffIdx],
                            lineGeometry: staffGeometries[staffIdx],
                            metrics: metrics,
                        ).map { translate(element: $0, dy: yOffset) })
                    }
                    // Right-edge barline mirrors normal measures so the
                    // system's visible separators stay continuous. Collapsed
                    // measures bypass placeMeasureElements, so we add it
                    // here directly. The subtype from the run's last source
                    // measure carries through (e.g. final / double barlines).
                    // The renderers stroke `origin.y ± halfHeight`, so
                    // anchor to staffCenterY, not the staff top.
                    // `staffCenterY` already equals the midpoint of
                    // `barLineSpanY` for every line count (both are 0
                    // for a one-line staff), so only the half-height
                    // needs the geometry.
                    let barSpan = staffGeometries[staffIdx]
                        .barLineSpanY(sp: metrics.sp)
                    elements.append(.barLine(
                        subtype: barSubtype,
                        origin: CGPoint(
                            x: um.contentWidth, y: staffCenterY,
                        ),
                        halfHeight: (barSpan.bottom - barSpan.top) / 2,
                        // Collapsed-run proxy geometry has no source LayoutElement to propagate.
                        measureIndex: nil,
                        role: .trailing,
                    ))
                }
                let sourceMeasure = um.staff0Measure
                layoutMeasures.append(LayoutMeasure(
                    measureIndex: um.measureIdx,
                    origin: CGPoint(x: xCursor, y: 0),
                    width: um.width,
                    elements: elements,
                    markers: [],
                    jumps: [],
                    lineBreak: sourceMeasure?.lineBreak ?? false,
                    pageBreak: sourceMeasure?.pageBreak ?? false,
                    tickColumns: [:],
                    multiMeasureRest: runLen,
                ))
                xCursor += um.width
                continue
            }
            let w = um.width
            let measureIdx = um.measureIdx
            var aggregated: [LayoutElement] = []
            var aggregatedInvisible: [LayoutElement] = []
            var markers: [LayoutElement] = []
            var jumps: [LayoutElement] = []
            var dynamicExtents: [LayoutMeasure.DynamicExtent] = []
            for staffIdx in shownIndices {
                // Placement emits positions relative to "staff top
                // at sp*2" (see `staffMidY` inside
                // `placeMeasureElements`). Shift by the difference
                // so placement coords end up in system coords.
                let yOffset = staffOrigins[staffIdx].y
                    - metrics.sp * 2
                // Ledger lines are emitted here, the last point where
                // staff identity still exists (their count depends on
                // the staff's line count). Running after spacing keeps
                // `.ledgerLine` out of the width computation.
                let geometry = staffGeometries[staffIdx]
                if let els = um.perStaffElements[staffIdx] {
                    // Record dynamic spans BEFORE aggregation — after
                    // it, the staff each dynamic belongs to is gone.
                    // Only X is read, and `translate` moves Y only.
                    dynamicExtents.append(contentsOf: collectDynamicExtents(
                        in: els, staffIndex: staffIdx,
                        tickColumns: um.tickCols, metrics: metrics,
                    ))
                    let withLedgers = LedgerLinePass.insert(
                        into: els,
                        metrics: metrics,
                        firstStepAbove: geometry.firstLedgerStepAbove,
                        firstStepBelow: geometry.firstLedgerStepBelow,
                        invisibleNotes: false,
                    )
                    // Markers and jumps rode the top staff's buffer through autoplace; they leave it here for the
                    // lists the renderers, hit-testing and the bridge read them from.
                    for element in withLedgers.map({ translate(element: $0, dy: yOffset) }) {
                        switch element {
                        case .marker: markers.append(element)
                        case .jump: jumps.append(element)
                        default: aggregated.append(element)
                        }
                    }
                }
                // Hidden annotations get the same staff-local → system
                // translation so renderers can draw them at the right Y.
                if let invisible = um.perStaffInvisibleElements[staffIdx] {
                    // These are fully hidden CHORDS, whose notes normally
                    // still carry `isInvisible == false` — the renderers
                    // draw them through the ordinary chord path, so the
                    // VISIBLE subset is the one that gets ledgers here.
                    let withLedgers = LedgerLinePass.insert(
                        into: invisible,
                        metrics: metrics,
                        firstStepAbove: geometry.firstLedgerStepAbove,
                        firstStepBelow: geometry.firstLedgerStepBelow,
                        invisibleNotes: false,
                    )
                    aggregatedInvisible.append(contentsOf: withLedgers.map {
                        translate(element: $0, dy: yOffset)
                    })
                }
                // Ledgers of hidden NOTEHEADS inside a visible chord.
                // They used to be drawn inline in a 50 % group; routing
                // them through `invisibleElements` matches how every
                // other invisible element is handled, at the cost of
                // moving them above later ink in the same measure.
                if let els = um.perStaffElements[staffIdx],
                   context.options.showsInvisibleElements
                {
                    let hidden = LedgerLinePass.insert(
                        into: els,
                        metrics: metrics,
                        firstStepAbove: geometry.firstLedgerStepAbove,
                        firstStepBelow: geometry.firstLedgerStepBelow,
                        invisibleNotes: true,
                    ).filter { if case .ledgerLine = $0 { true } else { false } }
                    aggregatedInvisible.append(contentsOf: hidden.map {
                        translate(element: $0, dy: yOffset)
                    })
                }
                // Ledgers of hidden NOTEHEADS inside an already fully
                // hidden chord. These used to render at ~25 % opacity (a
                // 50 % group nested inside the invisible pass's own 50 %
                // context) before ledgers became sibling elements of the
                // chord's layer group; that nesting no longer exists, so
                // they now render at the same flat 50 % as every other
                // invisible element, matching MuseScore's single
                // `invisibleColor()`.
                if let invisible = um.perStaffInvisibleElements[staffIdx] {
                    let hidden = LedgerLinePass.insert(
                        into: invisible,
                        metrics: metrics,
                        firstStepAbove: geometry.firstLedgerStepAbove,
                        firstStepBelow: geometry.firstLedgerStepBelow,
                        invisibleNotes: true,
                    ).filter { if case .ledgerLine = $0 { true } else { false } }
                    aggregatedInvisible.append(contentsOf: hidden.map {
                        translate(element: $0, dy: yOffset)
                    })
                }
            }
            // Surface the source measure's break flags so the
            // pagination phase (page break → close page) and the
            // on-screen indicator overlay (icons at the measure's
            // top-right) can consult them without re-walking
            // `score.allStaves`.
            let sourceMeasure = staves.first
                .flatMap { $0.measures.indices.contains(measureIdx)
                    ? $0.measures[measureIdx]
                    : nil
                }
            layoutMeasures.append(LayoutMeasure(
                measureIndex: measureIdx,
                origin: CGPoint(x: xCursor, y: 0),
                width: w,
                elements: aggregated,
                markers: markers,
                jumps: jumps,
                lineBreak: sourceMeasure?.lineBreak ?? false,
                pageBreak: sourceMeasure?.pageBreak ?? false,
                tickColumns: um.tickCols,
                invisibleElements: aggregatedInvisible,
                chordNorthByTick: buildChordNorthByTick(
                    from: aggregated, tickColumns: um.tickCols,
                    sp: metrics.sp,
                ),
                dynamicExtents: dynamicExtents,
                measureRestsAreBreves: sharedMeasureDurations.indices.contains(measureIdx)
                    && Self.measureRestBase(in: sharedMeasureDurations[measureIdx]) == .breve,
                measureRepeatRests: Self.measureRepeatRests(
                    at: measureIdx, staves: shownIndices.map { staves[$0] },
                    addresses: shownIndices.map { addresses[$0] },
                ),
            ))
            xCursor += w
        }

        // Baseline height: last shown staff's bottom + bottomPad.
        let lastShown = shownIndices.last
        let lastStaffBottom = (lastShown.map { staffOrigins[$0].y } ?? topPad)
            + (lastShown.map { staffHeights[$0] } ?? metrics.staffHeight)
        let baselineHeight = lastStaffBottom + bottomPad

        // Extend to fit the actual bounding box of emitted elements so
        // nothing clips when e.g. a note lands on the 5th ledger line
        // above the top staff or a dynamic text hangs farther below the
        // bottom staff than the baseline allowed.
        // Spanner segments left `layoutMeasures` above, so they have to
        // be handed to the bbox separately — otherwise a hairpin the
        // skyline pushed below the last staff would not extend the
        // system that has to contain it.
        let bbox = elementYBounds(
            in: layoutMeasures,
            extraElements: systemSpanners,
            metrics: metrics,
        )
        let bottomSlack = max(0, bbox.max - baselineHeight) + metrics.sp * 2
        let totalHeight = baselineHeight + bottomSlack

        // Content above y=0 (e.g. a tempo glyph above staff 0 when the
        // existing topPad isn't quite enough) would clip against the
        // document's top edge. If we see it, shift every element down
        // and enlarge the system so the whole bounding box is visible.
        let topShift = max(0, -bbox.min + metrics.sp * 2)
        let adjustedMeasures = topShift > 0
            ? layoutMeasures.map { shiftMeasure($0, dy: topShift) }
            : layoutMeasures
        let adjustedStaffOrigins = topShift > 0
            ? staffOrigins.map { CGPoint(x: $0.x, y: $0.y + topShift) }
            : staffOrigins
        let adjustedSpanners = topShift > 0
            ? systemSpanners.map { translate(element: $0, dy: topShift) }
            : systemSpanners
        let adjustedLabels = topShift > 0
            ? labels.map {
                LayoutPartLabel(
                    text: $0.text,
                    origin: CGPoint(x: $0.origin.x, y: $0.origin.y + topShift),
                    elementID: $0.elementID,
                )
            }
            : labels
        let adjustedBrackets = topShift > 0
            ? brackets.map {
                LayoutBracket(
                    type: $0.type,
                    topY: $0.topY + topShift,
                    bottomY: $0.bottomY + topShift,
                    column: $0.column,
                    staffCount: $0.staffCount,
                )
            }
            : brackets

        // Hand the (possibly mutated) clef / key state back to the
        // caller so the next system continues from where this one
        // ended.
        activeClefs = clefs
        activeKeys = keys

        // The system's own staff arrays hold the shown staves only, each under its score-wide address.
        return LayoutSystem(
            origin: CGPoint(x: 0, y: systemOriginY),
            size: CGSize(width: xCursor, height: totalHeight + topShift),
            measures: adjustedMeasures,
            staffOrigins: hidesStaves ? shownIndices.map { adjustedStaffOrigins[$0] } : adjustedStaffOrigins,
            staffAddresses: shownIndices.map { addresses[$0] },
            staffGeometries: hidesStaves ? shownIndices.map { staffGeometries[$0] } : staffGeometries,
            partLabels: adjustedLabels,
            brackets: adjustedBrackets,
            spanners: adjustedSpanners,
            sp: metrics.sp,
            showsInvisibleElements: context.options.showsInvisibleElements,
            staffLineGaps: staffLineGaps,
        )
    }

    /// Build a tick → minimum (highest) notehead TOP-EDGE Y map for vibrato
    /// autoplace. Scans `elements` for `.chord` entries, reverse-maps
    /// `stemOrigin.x` to a tick via `tickColumns`, and records the minimum
    /// note top-edge Y (center − halfNoteheadHeight; smallest = highest in
    /// Y-down coords) for each tick. Y values are system-level (already
    /// translated by the per-staff Y offset). Empty when there are no chords
    /// or `tickColumns` is empty.
    ///
    /// **Why top-edge, not center:** MuseScore's skyline north is the
    /// topmost ink edge of each element. A standard SMuFL notehead is ~1 sp
    /// tall so its top edge is `center.y − 0.5 sp`. Using the center
    /// (old behaviour) lost 0.5 sp of vertical clearance, causing the
    /// vibrato to render too close to high notes.
    /// Measure-local ink spans of the dynamics in one staff's element
    /// buffer, each tagged with the tick it is anchored at.
    ///
    /// The tick is recovered from the X the dynamic was placed at.
    /// `placeMeasureElements` anchors a dynamic at `timedX(tick) − sp`
    /// (the 1 sp left shift that keeps the label off the notehead), so
    /// the anchor column is `origin.x + sp` and an exact hit in
    /// `tickColumns` is the normal case. A dynamic that precedes the
    /// measure's first timed element is placed off the header's
    /// `contentStartX` instead, landing left of every column — it
    /// belongs to the first tick at or after its anchor.
    static func collectDynamicExtents(
        in elements: [LayoutElement],
        staffIndex: Int,
        tickColumns: [Int: CGFloat],
        metrics: StaffMetrics,
    ) -> [LayoutMeasure.DynamicExtent] {
        guard !tickColumns.isEmpty else { return [] }
        var out: [LayoutMeasure.DynamicExtent] = []
        for element in elements {
            guard case let .textMark(kind, _, origin, _) = element,
                  case .dynamic = kind,
                  let tick = dynamicTick(
                      anchorX: origin.x + metrics.sp,
                      tickColumns: tickColumns,
                  ),
                  let shape = LayoutElementShape.shape(
                      for: element, id: 0, xOffset: 0, metrics: metrics,
                  ),
                  let minX = shape.rects.map(\.rect.minX).min(),
                  let maxX = shape.rects.map(\.rect.maxX).max()
            else { continue }
            out.append(LayoutMeasure.DynamicExtent(
                staffIndex: staffIndex, tick: tick,
                minX: minX, maxX: maxX,
            ))
        }
        return out
    }

    private static func dynamicTick(
        anchorX: CGFloat, tickColumns: [Int: CGFloat],
    ) -> Int? {
        for (tick, columnX) in tickColumns
            where abs(columnX - anchorX) < 0.01
        {
            return tick
        }
        return tickColumns
            .filter { $0.value >= anchorX }
            .min { $0.value < $1.value }?
            .key
    }

    private static func buildChordNorthByTick(
        from elements: [LayoutElement], tickColumns: [Int: CGFloat],
        sp: CGFloat,
    ) -> [Int: CGFloat] {
        guard !tickColumns.isEmpty else { return [:] }
        // Reverse: measure-local X → tick. Two chords at the same X
        // (same tick, different voices) both contribute to the same
        // tick's minimum.
        let xToTick: [CGFloat: Int] = Dictionary(
            tickColumns.map { ($0.value, $0.key) },
            uniquingKeysWith: { _, b in b },
        )
        let halfNoteheadHeight = sp * 0.5
        var map: [Int: CGFloat] = [:]
        for element in elements {
            guard case let .chord(notes, _, _, stemOrigin, _, _, _, _, _, _, _) = element,
                  !notes.isEmpty,
                  let tick = xToTick[stemOrigin.x]
            else { continue }
            // Note TOP = center.y − halfNoteheadHeight (Y-down: smaller = higher).
            let centerY = notes.map(\.origin.y).min() ?? stemOrigin.y
            let topY = centerY - halfNoteheadHeight
            map[tick] = min(map[tick] ?? .greatestFiniteMagnitude, topY)
        }
        return map
    }
}
