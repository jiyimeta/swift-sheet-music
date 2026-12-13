// swiftlint:disable file_length
#if canImport(CoreGraphics)
    import CoreGraphics
#endif
import SheetMusicCore

extension LayoutEngine {
    /// Per-measure shared header layout. All staves in a multi-staff
    /// system use the same x-positions for clef / key sig / time sig
    /// so that a drum or tab staff (which has no key signature) still
    /// places its time signature at the same x as a pitched staff that
    /// does. Without this, drum/tab time signatures would slide left
    /// and break vertical alignment across the system.
    struct HeaderSchedule: Equatable {
        let clefX: CGFloat
        let keySigX: CGFloat
        let timeSigX: CGFloat
        /// X of the synthesized start-repeat barline, when the canonical
        /// staff's measure carries `startRepeat`. `contentStartX`
        /// already includes the room it takes.
        let startRepeatX: CGFloat?
        let contentStartX: CGFloat
        /// Left edge of the ambitus column (its heads' and accidentals' bbox), between the key and the time
        /// signature; `nil` when no staff's measure opens with an ambitus.
        var ambitusX: CGFloat?
    }

    /// Clearance between the key signature's last accidental and the
    /// time signature's first digit, measured edge to edge on the INK
    /// rather than between the columns' nominal starts.
    ///
    /// MuseScore's `keyTimesigDistance` (1 sp, `style/styledef.cpp`),
    /// applied in `paddingtable.cpp` as
    /// `table[ElementType::KEYSIG][ElementType::TIMESIG]` — a padding
    /// between the two elements' SHAPES, which for a key signature is
    /// the union of its accidentals' bounding boxes
    /// (`TLayout::layoutKeySig`). Sizing the column from an accidental
    /// count instead is what let the last sharp of a wide key reach
    /// into the numbers.
    static func keyTimeSignatureGap(sp: CGFloat) -> CGFloat {
        sp
    }

    /// Horizontal room a key signature of `glyphCount` accidentals takes
    /// in a header, INCLUDING the clearance to whatever follows it.
    ///
    /// The ink comes from the renderers' own stride and glyph width
    /// (`KeySignatureSteps.inkWidth`), not from a per-accidental
    /// estimate: `sp * (glyphCount + 1.5)` is narrower than the row it
    /// has to hold from four accidentals up, which is what used to drag
    /// the time signature back over the last sharp. A key that draws
    /// nothing takes no column and needs no gap.
    static func keySignatureColumnWidth(
        glyphCount: Int, sp: CGFloat,
    ) -> CGFloat {
        guard glyphCount > 0 else { return 0 }
        return KeySignatureSteps.inkWidth(glyphCount: glyphCount, sp: sp)
            + keyTimeSignatureGap(sp: sp)
    }

    /// Right edge of the key-signature column whose FIRST accidental is
    /// anchored at `anchorX` — the anchor sits half a glyph inside the
    /// column's ink edge (renderers center that glyph on it), and the
    /// column runs `keySignatureColumnWidth` from there. For readers
    /// that hold a placed element rather than the schedule that placed
    /// it.
    static func keySignatureColumnEnd(
        anchorX: CGFloat, glyphCount: Int, sp: CGFloat,
    ) -> CGFloat {
        anchorX - KeySignatureSteps.glyphWidth(sp: sp) / 2
            + keySignatureColumnWidth(glyphCount: glyphCount, sp: sp)
    }

    /// How much ink a header's time-signature column holds, accumulated
    /// over every staff that carries one — polymetric scores can differ
    /// staff to staff, and the column has to hold the widest.
    struct TimeSignatureInk: Equatable {
        /// Horizontal span of the drawn row.
        var width: CGFloat = 0
        /// Half the glyph that OPENS the row, which is how far inside
        /// the column's left edge the origin sits: renderers center that
        /// glyph on the origin.
        var leadHalf: CGFloat = 0

        mutating func widen(
            numerator: Int, denominator: Int,
            symbol: TimeSignatureSymbol, sp: CGFloat,
        ) {
            width = max(width, TimeSignatureLayout.inkWidth(
                numerator: numerator, denominator: denominator,
                symbol: symbol, sp: sp,
            ))
            leadHalf = max(leadHalf, TimeSignatureLayout.glyphWidth(
                symbol: symbol, sp: sp,
            ) / 2)
        }
    }

    /// Where the header's three columns land, given how much ink each
    /// one holds. Shared by the per-measure `HeaderSchedule` and the
    /// sticky header pane so the pane never drifts from the score it
    /// floats over.
    struct HeaderColumns: Equatable {
        /// Anchor of the clef glyph, which renderers center on it.
        let clefX: CGFloat
        /// Left edge of the key signature column — where its ink starts,
        /// half a glyph LEFT of `keySigX`. Callers that align something
        /// to the clef's right edge (the sticky pane's staff-name label)
        /// want this, not the anchor.
        let keySigInkLeft: CGFloat
        /// Anchor of the FIRST accidental, half a glyph inside the
        /// column, because `KeySignatureRenderer` centers each glyph on
        /// its stride.
        let keySigX: CGFloat
        /// Left edge of the ambitus column, right after the key signature's (zero wide without an ambitus).
        let ambitusX: CGFloat
        /// Row origin of the time signature, half a glyph inside its own
        /// column for the same reason.
        let timeSigX: CGFloat
        /// Right edge of the last column's ink. No trailing pad — a
        /// caller that wants one adds its own.
        let contentEndX: CGFloat
    }

    /// Lay the header columns out from the ink each one holds.
    ///
    /// This is the arithmetic MuseScore performs with shapes and its
    /// padding table: the distance between two header elements is
    /// measured between their bounding boxes and padded by a style
    /// value — `keyTimesigDistance` for this pair
    /// (`rendering/paddingtable.cpp`, `style/styledef.cpp`). Measuring
    /// between COLUMN STARTS instead, as this used to, silently assumes
    /// every column contains its own ink.
    static func headerColumns(
        staffStartX: CGFloat = 0,
        clefWidth: CGFloat,
        keyGlyphCount: Int,
        timeSigInk: TimeSignatureInk,
        ambitusWidth: CGFloat = 0,
        metrics: StaffMetrics,
    ) -> HeaderColumns {
        let clefX = staffStartX + metrics.sp * 2
        let keySigInkLeft = clefX + clefWidth
        let keySigX = keyGlyphCount > 0
            ? keySigInkLeft + KeySignatureSteps.glyphWidth(sp: metrics.sp) / 2
            : keySigInkLeft
        let ambitusX = keySigInkLeft + keySignatureColumnWidth(
            glyphCount: keyGlyphCount, sp: metrics.sp,
        )
        let timeSigInkLeft = ambitusX + ambitusWidth
        return HeaderColumns(
            clefX: clefX,
            keySigInkLeft: keySigInkLeft,
            keySigX: keySigX,
            ambitusX: ambitusX,
            timeSigX: timeSigInkLeft + timeSigInk.leadHalf,
            contentEndX: timeSigInkLeft + timeSigInk.width,
        )
    }

    /// Compute the shared header schedule for `measureIdx` across all
    /// staves. Each column's width is the max width consumed by any
    /// staff that carries that element, so staves lacking an element
    /// simply skip its slot (empty visual space).
    ///
    /// `synthesizeKeySigForAllStaves` + `activeKeys` reserve header width for a key signature even when the measure has
    /// no literal `<KeySig>` — used at the start of every system to redraw the currently active key: a continuation
    /// system's carried key, or the first system's opening key (`openingKeys(of:)`).
    ///
    /// `leadingClefDrawnBefore`: the clef this measure opens with is drawn
    /// at the end of the measure before it (`LayoutEngine+BarlineClef`),
    /// so it takes no column here — unless the measure opens a system
    /// (`synthesizeClefForAllStaves`), whose header draws it anyway.
    static func computeHeaderSchedule(
        measureIdx: Int,
        staves: [Staff],
        metrics: StaffMetrics,
        synthesizeClefForAllStaves: Bool,
        synthesizeKeySigForAllStaves: Bool = false,
        activeKeys: [Int]? = nil,
        leadingClefDrawnBefore: Bool = false,
    ) -> HeaderSchedule {
        var clefWidth: CGFloat = 0
        var keyGlyphCount = 0
        var timeSigInk = TimeSignatureInk()

        for (idx, staff) in staves.enumerated() {
            guard measureIdx < staff.measures.count else { continue }
            let measure = staff.measures[measureIdx]
            // On the first system, every staff draws a clef (either
            // explicit or synthesized). Ensure the clef column is sized
            // even when no staff has a literal <Clef>.
            if synthesizeClefForAllStaves {
                clefWidth = max(clefWidth, metrics.sp * 2)
            }
            // When a continuation system synthesises the active key
            // signature, reserve width based on that staff's carried
            // key — even if the measure itself has no literal
            // <KeySig> element.
            if synthesizeKeySigForAllStaves,
               let keys = activeKeys,
               idx < keys.count,
               keys[idx] != 0
            {
                keyGlyphCount = max(keyGlyphCount, abs(keys[idx]))
            }
            let carriedKey: Int = {
                guard let keys = activeKeys, idx < keys.count else {
                    return 0
                }
                return keys[idx]
            }()
            let leading = measure.voices.first?.elements ?? []
            for el in leading {
                var stop = false
                switch el {
                case .clef where !leadingClefDrawnBefore:
                    clefWidth = max(clefWidth, metrics.sp * 2)
                case let .keySignature(k):
                    // A change that lands on C draws no signature of its
                    // own but a full row of cancellation naturals over
                    // the outgoing key's positions, so the column is as
                    // wide as that key was. `activeKeys` is what makes
                    // this visible; callers that don't pass it (the
                    // measure-width pass) get the naturals' advance from
                    // `cancellationNaturalWidths` instead.
                    let glyphs = k.concertKey != 0
                        ? abs(k.concertKey) : abs(carriedKey)
                    keyGlyphCount = max(keyGlyphCount, glyphs)
                case let .timeSignature(ts):
                    timeSigInk.widen(
                        numerator: ts.numerator,
                        denominator: ts.denominator,
                        symbol: ts.symbol,
                        sp: metrics.sp,
                    )
                case .chord:
                    stop = true
                default:
                    break
                }
                if stop { break }
            }
        }

        return headerSchedule(
            clefWidth: clefWidth,
            keyGlyphCount: keyGlyphCount,
            timeSigInk: timeSigInk,
            ambitusWidth: ambitusColumnWidth(
                measureIdx: measureIdx, staves: staves, activeKeys: activeKeys, sp: metrics.sp,
            ),
            staves: staves,
            measureIdx: measureIdx,
            metrics: metrics,
        )
    }

    /// The widest ambitus any staff's measure opens with (`AmbitusGeometry.columnWidth`), its accidentals spelled
    /// against the measure's own key declaration before it, else the carried key; 0 when none does.
    private static func ambitusColumnWidth(
        measureIdx: Int, staves: [Staff], activeKeys: [Int]?, sp: CGFloat,
    ) -> CGFloat {
        var width: CGFloat = 0
        for (idx, staff) in staves.enumerated() where measureIdx < staff.measures.count {
            var key = activeKeys.flatMap { idx < $0.count ? $0[idx] : nil } ?? 0
            for element in staff.measures[measureIdx].voices.first?.elements ?? [] {
                if case .chord = element { break }
                if case let .keySignature(signature) = element { key = signature.concertKey }
                if case let .ambitus(ambitus) = element {
                    width = max(width, AmbitusGeometry.columnWidth(ambitus, key: key, sp: sp))
                }
            }
        }
        return width
    }

    /// Turn the per-column ink `computeHeaderSchedule` measured into the
    /// schedule's x-coordinates. Split out so that function's body stays
    /// inside the project's length limit.
    private static func headerSchedule(
        clefWidth: CGFloat,
        keyGlyphCount: Int,
        timeSigInk: TimeSignatureInk,
        ambitusWidth: CGFloat,
        staves: [Staff],
        measureIdx: Int,
        metrics: StaffMetrics,
    ) -> HeaderSchedule {
        let columns = headerColumns(
            clefWidth: clefWidth,
            keyGlyphCount: keyGlyphCount,
            timeSigInk: timeSigInk,
            ambitusWidth: ambitusWidth,
            metrics: metrics,
        )
        let clefX = columns.clefX
        let keySigX = columns.keySigX
        let timeSigX = columns.timeSigX
        // Room between the time signature's ANCHOR and the first note's
        // column, unchanged from when the header's columns were nominal:
        // `sp * 3` for the signature plus `sp * 0.5` of clearance, with
        // `tickColumns` adding one more sp before the first anchor. It
        // stays anchor-relative on purpose — this is padding to the
        // content, not a claim about how much ink the meter holds, and
        // the two must not be confused again. Every meter's ink fits
        // inside it (a two-digit row strides 3.12 sp from the column's
        // left edge, 2.26 sp from the anchor).
        var contentStartX = timeSigInk.width > 0
            ? timeSigX + metrics.sp * 3.5
            : columns.contentEndX
        // Repeat flags live on the canonical staff only
        // (`Score.canonicalStaff`); MuseScore generates the barline from
        // the flag rather than storing a `<BarLine>` element, so this is
        // where it is generated here too.
        let startsRepeat = staves.first.map {
            measureIdx < $0.measures.count
                && $0.measures[measureIdx].startRepeat
        } ?? false
        let startRepeatX: CGFloat? = startsRepeat
            ? contentStartX + metrics.sp * 0.4
            : nil
        if startsRepeat {
            // Thick + thin stroke + dots + a gap before the first note.
            contentStartX += metrics.sp * 1.75
        }
        return HeaderSchedule(
            clefX: clefX,
            keySigX: keySigX,
            timeSigX: timeSigX,
            startRepeatX: startRepeatX,
            contentStartX: contentStartX,
            ambitusX: ambitusWidth > 0 ? columns.ambitusX : nil,
        )
    }

    /// Width a single-system layout of `score` would occupy at its uncompressed minimum. Sum of per-measure minimum
    /// widths + the first-system part-label reservation + the key column the first bar's head draws for a staff that
    /// opens in a key no element declares (`Staff.openingKey`).
    ///
    /// Used by `ScoreView` as the `minWidth` floor so the view doesn't
    /// collapse when a parent proposes nil/tiny width (e.g. inside
    /// `ScrollView([.vertical, .horizontal])`).
    public static func naturalContentWidth(
        score: Score, options: ScoreViewOptions,
    ) -> CGFloat {
        naturalContentWidth(score: score, options: options, cache: nil)
    }

    /// `naturalContentWidth(score:options:)`, keeping each measure's width in `cache`.
    ///
    /// Pass the cache the `layout(score:options:availableWidth:cache:)` call that follows uses — a horizontal host
    /// lays out at exactly this width. Without it, every call measured every measure afresh, so a one-note edit in a
    /// long score paid for the whole score here before the layout's own cache could help; and the layout then
    /// measured each measure a second time for its own widths. With it, a measure is measured once for both, and only
    /// when one of its inputs changed.
    public static func naturalContentWidth(
        score: Score, options: ScoreViewOptions, cache: LayoutCache?,
    ) -> CGFloat {
        let metrics = layoutMetrics(for: options)
        let partLabelWidth: CGFloat = 80
        let staves = score.allStaves.map(\.staff)
        guard let firstStaff = staves.first else {
            return partLabelWidth + metrics.sp * 8
        }
        let measureCount = firstStaff.measures.count
        guard measureCount > 0 else {
            return partLabelWidth + metrics.sp * 8
        }
        var total: CGFloat = partLabelWidth
        let durations = effectiveMeasureDurationsAcrossStaves(staves: staves)
        // Same out-of-band addition `packSystems` makes: a change to C
        // reserves the outgoing key's row for its cancellation naturals,
        // which a per-measure schedule cannot see.
        let cancellations = cancellationNaturalWidths(
            staves: staves, metrics: metrics,
        )
        // Rebuilt in place, as `packSystems` rebuilds `entries`: an entry is
        // carried forward only while its inputs still match.
        let priorEntries = cache?.naturalWidthEntries ?? [:]
        cache?.naturalWidthEntries = [:]
        var aggregates: [TickAggregate?] = []
        for i in 0 ..< measureCount {
            let inputs = WidthInputs(
                measureIdx: i, staves: staves, measureDuration: measureDuration(durations, at: i),
                metrics: metrics, division: score.division, options: options,
                chordSymbolCase: score.style.chordSymbolCase,
            )
            let entry: LayoutCache.Entry = if let prior = priorEntries[i], prior.matches(inputs) {
                prior
            } else if let laidOut = cache?.entries[i], laidOut.matches(inputs) {
                // The last layout measured this measure from these same inputs.
                laidOut.widthOnly
            } else {
                widthEntry(measureIdx: i, inputs: inputs, staves: staves, metrics: metrics)
            }
            cache?.naturalWidthEntries[i] = entry
            aggregates.append(entry.tickAggregate)
            total += entry.minWidth + (i < cancellations.count ? cancellations[i] : 0)
        }
        // The line opens with bar 0, whose head `packSystems` widens for the key a staff opens in when no signature in
        // the bar's leading run declares it (`openingKeys(of:)`): only on a display view of a keyless staff, since
        // `openingKey` is 0 on a stored score and a declared key takes its own room, so a stored score gains exactly 0.
        // The key column alone — that head also redraws a clef on a staff whose first bar states none, which this
        // estimate has never counted, and counting it now would widen every horizontal layout.
        total += synthHeaderColumns(
            staves: staves, measureIdx: 0, activeKeys: openingKeys(of: staves), metrics: metrics,
        ).key
        // One line, so every measure but the last has the next after it (`packSystems`' join growth).
        let joined = lyricJoinedAggregates(aggregates, staves: staves, metrics: metrics)
        for (alone, joined) in zip(aggregates, joined) {
            guard let alone, let joined else { continue }
            total += max(metrics.sp * 4, joined.minimumContentWidth) - max(metrics.sp * 4, alone.minimumContentWidth)
        }
        return total
    }

    /// Result of `aggregatedTickWeights`. A named type (rather than a
    /// tuple) so `LayoutCache` can store it between the width pass and
    /// the placement pass.
    struct TickAggregate: Equatable {
        let sortedTicks: [Int]
        let gapWeights: [CGFloat]
        /// Least width of each gap in `gapWeights`, whatever the stretch — what keeps an accidental off the previous
        /// note (`LayoutEngine+ColumnCollision.swift`). `0` where nothing collides, which is most gaps.
        var gapFloors: [CGFloat]
        let totalWeight: CGFloat
        let measureEnd: Int
        /// The room a clef written after the measure's last chord or rest takes before its barline, on whichever
        /// staff needs the most (`barEndClefWidth`); `0` when there is none. Kept after the content rather than in
        /// the last gap, so the clef stays by the barline however far the content stretches — and added to the
        /// trailing gap by both the width (`crossStaffMinimumMeasureWidthWithAggregate`) and the placement
        /// (`tickColumns`), which must agree.
        var trailingClefWidth: CGFloat = 0
        /// How far left of the FIRST column its leading grace notes reach, on whichever staff they reach furthest
        /// (`ColumnInk.graceReach`); `0` when it has none.
        var leadingGraceReach: CGFloat = 0
        /// The first and the last syllable of every voice that carries one, which the syllables of the neighboring
        /// bars have to clear across the barline (`LayoutEngine.lyricJoinDemands`).
        var voiceSyllables: [VoiceSyllables] = []

        /// One voice's first and last syllable in a bar: their columns' ticks, their widths (`chordLyricMaxWidth`),
        /// and whether the last is followed by a dash, which wants the wider room (`lyricsPairWidth`).
        struct VoiceSyllables: Equatable {
            let staff: Int
            let voice: Int
            let firstTick: Int
            let firstWidth: CGFloat
            let lastTick: Int
            let lastWidth: CGFloat
            let lastDashed: Bool
        }

        /// The least width of the gaps from the first column to the one at `tick`: what stands between the two
        /// however the measure is stretched.
        func minimumWidth(ofGapsBefore tick: Int) -> CGFloat {
            sortedTicks.indices.reduce(0) { $0 + (sortedTicks[$1] < tick ? max(gapFloors[$1], gapWeights[$1]) : 0) }
        }

        /// This aggregate with its floors raised so each of `demands` has its room over its tick span
        /// (`LayoutEngine.applySpanFloors`).
        func raisingFloors(to demands: [(startTick: Int, endTick: Int, width: CGFloat)]) -> TickAggregate {
            var raised = self
            LayoutEngine.applySpanFloors(
                demands, sortedTicks: sortedTicks, gapWeights: gapWeights, to: &raised.gapFloors,
            )
            return raised
        }

        /// What a measure's width counts after its content (`crossStaffMinimumMeasureWidthWithAggregate`): 1 sp plus
        /// any bar-end clef. Placement does not leave the sp empty: `tickColumns` hands it to the content (its
        /// `leadingGap - sp` term), so a measure at its minimum width spreads one sp more over its gaps — which
        /// `justifiedWidths` counts on — and its last gap runs to the measure's right edge less the bar-end clef,
        /// one gap from its last column as every column stands one gap from the next. The barline is drawn `sp / 2`
        /// inside that edge; a floor that needs room before the barline measures from there (the bar-end graces in
        /// `aggregatedTickWeights`, a whole sp short while this said otherwise).
        func trailingGap(sp: CGFloat) -> CGFloat {
            sp + trailingClefWidth
        }

        /// The room between `HeaderSchedule.contentStartX` and the first column: 1 sp, or as much more as the first
        /// column's leading graces need to end no further left than 1 sp before `contentStartX` — about 1 sp after a
        /// plain barline, MuseScore's distance in its rendering of the report's bars. Graces on a bar's first chord
        /// used to get no room at all and were drawn across the barline (reported 2026-10-11). Both the width
        /// (`crossStaffMinimumMeasureWidthWithAggregate`) and the placement (`tickColumns`) add it, and must agree.
        func leadingGap(sp: CGFloat) -> CGFloat {
            max(sp, leadingGraceReach - sp)
        }

        /// `Σ max(floor, k · weight)`: the gaps' total width at stretch `k`.
        func contentWidth(atStretch k: CGFloat) -> CGFloat {
            zip(gapWeights, gapFloors).reduce(0) { $0 + max($1.1, k * $1.0) }
        }

        /// The gaps' total at `k = 1`, the least they can be placed in without a collision. Equal to `totalWeight`
        /// when no floor binds.
        var minimumContentWidth: CGFloat {
            contentWidth(atStretch: 1)
        }

        /// How much wider the floors make this measure's content at `stretch` than stretching its weights alone
        /// would: `0` when no floor binds there. `contentFloor` is the least content width a measure is given
        /// (`crossStaffMinimumMeasureWidth`'s 4 sp).
        func collisionGrowth(atStretch stretch: CGFloat, contentFloor: CGFloat) -> CGFloat {
            let stretchedWeights = stretch * max(contentFloor, totalWeight)
            return max(stretchedWeights, contentWidth(atStretch: stretch)) - stretchedWeights
        }
    }

    /// Shared x-coordinate for every unique tick in a measure, computed
    /// across all voices of all staves.  Mirrors MuseScore's segment
    /// concept: notes at the same tick share one horizontal position
    /// no matter which staff or voice they live in.
    ///
    /// Algorithm (pro-rated gap aggregation):
    /// 1. Collect every unique tick at which ANY voice has a timed
    ///    element starting, plus the measure end (the "fence post"
    ///    after the last tick).
    /// 2. For each pair of consecutive ticks `(t_i, t_{i+1})`, compute
    ///    the minimum horizontal space needed — the MAX across voices
    ///    of the element active at `t_i` scaled to the portion of its
    ///    duration that falls inside `(t_i, t_{i+1})`.  Pro-rating is
    ///    what keeps a long voice-1 element (e.g. a whole note) from
    ///    stealing space from voice 0's uniform quarters, while still
    ///    reserving enough room for its own tick boundaries.
    /// 3. Prefix-sum the gap weights.  Because gap weights are
    ///    non-negative, the resulting x sequence is MONOTONIC — no
    ///    tick ever lands left of an earlier one, even when voices
    ///    have different element counts.
    ///
    /// Returns an empty map when the measure has no timed content.
    ///
    /// Core: place tick columns from an already-computed aggregate.
    /// Shared by `packSystems` (via `crossStaffMinimumMeasureWidth`,
    /// which computes the same aggregate for the measure's minimum
    /// width) and `buildSystem`, so the two passes place identical
    /// segment weights without recomputing `aggregatedTickWeights`
    /// twice per measure.
    static func tickColumns(
        aggregate agg: TickAggregate,
        metrics: StaffMetrics,
        headerSchedule: HeaderSchedule,
        width: CGFloat,
    ) -> [Int: CGFloat] {
        guard !agg.sortedTicks.isEmpty else { return [:] }

        // The same `trailingGap` the measure's width was given
        // (`crossStaffMinimumMeasureWidthWithAggregate`). Its sp comes back
        // to the content through `leadingGap - sp` below, so the content runs
        // to the right edge less the bar-end clef (`TickAggregate.trailingGap`).
        let trailingGap = agg.trailingGap(sp: metrics.sp)
        // Floor `contentWidth` at `minimumContentWidth`: even when callers
        // hand us a `width` smaller than the cross-staff aggregated
        // minimum, never squeeze gaps below their declared per-segment
        // minimum — that would re-introduce the lyric overlap that
        // `lyricsPairWidth` is supposed to prevent, and put accidentals
        // on the previous note (`gapFloors`). Excess width spreads
        // proportionally to the weights, so the measure can stretch but
        // cannot collapse.
        let leadingGap = agg.leadingGap(sp: metrics.sp)
        let contentWidth = max(
            agg.minimumContentWidth,
            max(
                metrics.sp * 4,
                width - headerSchedule.contentStartX - (leadingGap - metrics.sp) - trailingGap,
            ),
        )
        let baseX = headerSchedule.contentStartX + leadingGap

        var tickToX: [Int: CGFloat] = [:]
        let proportional = agg.totalWeight > 0 ? contentWidth / agg.totalWeight : 0
        let floorsBind = agg.gapFloors.indices.contains {
            agg.gapFloors[$0] > proportional * agg.gapWeights[$0]
        }
        guard floorsBind else {
            // Pure proportional spread — the arithmetic every measure
            // without a binding floor has always been placed by.
            var cumulative: CGFloat = 0
            for (i, t) in agg.sortedTicks.enumerated() {
                let fraction = agg.totalWeight > 0
                    ? cumulative / agg.totalWeight : 0
                tickToX[t] = baseX + fraction * contentWidth
                cumulative += agg.gapWeights[i]
            }
            return tickToX
        }
        let gaps = filledGaps(
            weights: agg.gapWeights, floors: agg.gapFloors,
            content: contentWidth,
        )
        var x = baseX
        for (i, t) in agg.sortedTicks.enumerated() {
            tickToX[t] = x
            x += gaps[i]
        }
        return tickToX
    }

    /// Convenience for callers with no cached aggregate.
    ///
    /// - Parameter measureDuration: The effective duration of
    ///   `measureIdx` — the value at that index in the cross-staff
    ///   `effectiveMeasureDurationsAcrossStaves` table. Used to resolve
    ///   any `.measure`-duration element via `NoteDuration.resolved(in:)`.
    ///   `.measure` durations ARE produced today — by
    ///   `MSCXDecoder+MeasureRepeat.swift`, `MSCXDecoder+Voice.swift`,
    ///   and `MusicXMLDecoder+Note.swift` — so this must be the real
    ///   per-measure value, not a hardcoded 4/4.
    /// - Parameter graceNoteMag: The size grace notes are drawn at; the
    ///   engine's own default when the caller has no options to hand.
    static func tickColumns(
        staves: [Staff],
        measureIdx: Int,
        metrics: StaffMetrics,
        headerSchedule: HeaderSchedule,
        width: CGFloat,
        division: Int,
        measureDuration: Fraction,
        graceNoteMag: CGFloat = ScoreViewOptions().graceNoteMag,
        chordSymbolCase: ChordSymbolCaseStyle = .museScoreDefaults,
    ) -> [Int: CGFloat] {
        tickColumns(
            aggregate: aggregatedTickWeights(
                staves: staves, measureIdx: measureIdx,
                metrics: metrics, division: division,
                measureDuration: measureDuration,
                graceNoteMag: graceNoteMag,
                chordSymbolCase: chordSymbolCase,
            ),
            metrics: metrics,
            headerSchedule: headerSchedule,
            width: width,
        )
    }

    /// Cross-staff aggregated minimum measure width — the smallest
    /// `width` for which `tickColumns` can place every chord/rest
    /// without squeezing any segment below its declared weight.
    ///
    /// Per-staff `minimumMeasureWidth` undercounts when other staves
    /// subdivide a long element: the cross-tick aggregation in
    /// `tickColumns` produces a larger `totalWeight` than any single
    /// staff's sum (e.g. m.32 of test.mscx — Lead's Pa-ra-di-so!
    /// eighths squeezed below 21 sp because V.P.'s 16ths split
    /// Lead's quarter rest into two gaps, each charged the floor
    /// minimum). Using THIS function for layout's per-measure width
    /// keeps the spacing engine and the placement engine in sync.
    ///
    /// - Parameter measureDuration: The effective duration of
    ///   `measureIdx` — the value at that index in the cross-staff
    ///   `effectiveMeasureDurationsAcrossStaves` table. See
    ///   `tickColumns`' matching parameter doc for why this must be the
    ///   real per-measure value.
    static func crossStaffMinimumMeasureWidth(
        staves: [Staff],
        measureIdx: Int,
        metrics: StaffMetrics,
        headerSchedule: HeaderSchedule,
        division: Int,
        measureDuration: Fraction,
        graceNoteMag: CGFloat,
        chordSymbolCase: ChordSymbolCaseStyle,
    ) -> CGFloat {
        crossStaffMinimumMeasureWidthWithAggregate(
            staves: staves, measureIdx: measureIdx,
            metrics: metrics, headerSchedule: headerSchedule,
            division: division, measureDuration: measureDuration,
            graceNoteMag: graceNoteMag, chordSymbolCase: chordSymbolCase,
        ).width
    }

    /// Variant of `crossStaffMinimumMeasureWidth` that also hands back
    /// the `TickAggregate` it computed, so `packSystems` can store it
    /// in the per-measure cache for `buildSystem`'s `tickColumns` to
    /// reuse instead of recomputing `aggregatedTickWeights` a second
    /// time for the same measure.
    static func crossStaffMinimumMeasureWidthWithAggregate(
        staves: [Staff],
        measureIdx: Int,
        metrics: StaffMetrics,
        headerSchedule: HeaderSchedule,
        division: Int,
        measureDuration: Fraction,
        graceNoteMag: CGFloat,
        chordSymbolCase: ChordSymbolCaseStyle,
    ) -> (width: CGFloat, aggregate: TickAggregate) {
        let agg = aggregatedTickWeights(
            staves: staves, measureIdx: measureIdx,
            metrics: metrics, division: division,
            measureDuration: measureDuration,
            graceNoteMag: graceNoteMag,
            chordSymbolCase: chordSymbolCase,
        )
        // Must match `tickColumns`' trailingGap so the spacing engine
        // and the placement engine size every measure identically.
        let trailingGap = agg.trailingGap(sp: metrics.sp)
        let contentWidth = max(metrics.sp * 4, agg.minimumContentWidth)
        // baseX = contentStartX + leadingGap; the rightmost tick lands at
        // baseX + contentWidth; trailing barline / gap follows.
        let width = headerSchedule.contentStartX + agg.leadingGap(sp: metrics.sp)
            + contentWidth + trailingGap
        return (width, agg)
    }

    /// Effective duration of every measure index across `staves`.
    ///
    /// Reproduces the derivation `aggregatedTickWeights` used to do
    /// inline: for each index, read from the FIRST staff whose measure
    /// list covers that index. Staves of unequal length therefore behave
    /// exactly as before. Doing it inline was O(measures²) — the inline
    /// version walked a whole staff per measure.
    ///
    /// This function itself is still O(measures) per call, so call it
    /// ONCE per layout and thread the result through — do not call it
    /// per-measure or per-system. `LayoutEngine.layout(score:options:
    /// availableWidth:cache:)` computes it once into
    /// `RenderContext.measureDurations`; `packSystems` and `buildSystem`
    /// read that field rather than calling this again. The only other
    /// caller is `naturalContentWidth`, a standalone static with no
    /// `RenderContext`, which computes its own copy once for itself.
    static func effectiveMeasureDurationsAcrossStaves(
        staves: [Staff],
    ) -> [Fraction] {
        let perStaff = staves.map { $0.measures.effectiveMeasureDurations() }
        let measureCount = perStaff.map(\.count).max() ?? 0
        var out: [Fraction] = []
        out.reserveCapacity(measureCount)
        for i in 0 ..< measureCount {
            var value = Fraction(numerator: 4, denominator: 4)
            for durations in perStaff where i < durations.count {
                value = durations[i]
                break
            }
            out.append(value)
        }
        return out
    }

    /// Safe read from a table produced by
    /// `effectiveMeasureDurationsAcrossStaves`. Out-of-range indices fall
    /// back to 4/4, matching the old inline default.
    static func measureDuration(
        _ table: [Fraction], at index: Int,
    ) -> Fraction {
        index >= 0 && index < table.count
            ? table[index]
            : Fraction(numerator: 4, denominator: 4)
    }

    /// Per-segment aggregation primitive shared by `tickColumns` (uses
    /// it to place chord x-positions) and
    /// `crossStaffMinimumMeasureWidth` (uses it to size the measure
    /// so the placement never has to squeeze). Keeping a single
    /// algorithm avoids the bug where the two diverged and the
    /// minimum width undersized the layout.
    ///
    /// - Parameter measureDuration: The effective duration of
    ///   `measureIdx`, passed in by the caller from the cross-staff
    ///   `effectiveMeasureDurationsAcrossStaves` table rather than
    ///   re-derived here. Used to resolve any `.measure`-duration chord
    ///   or rest via `NoteDuration.resolved(in:)` — `.measure` durations
    ///   ARE produced today (`MSCXDecoder+MeasureRepeat.swift`,
    ///   `MSCXDecoder+Voice.swift`, `MusicXMLDecoder+Note.swift`), so
    ///   this can't be a fixed constant.
    static func aggregatedTickWeights( // swiftlint:disable:this function_body_length
        staves: [Staff],
        measureIdx: Int,
        metrics: StaffMetrics,
        division: Int,
        measureDuration: Fraction,
        graceNoteMag: CGFloat,
        chordSymbolCase: ChordSymbolCaseStyle,
    ) -> TickAggregate {
        struct TimedElement {
            let startTick: Int
            let endTick: Int
            /// Mutable so a chord line pointing LEFT can widen the gap
            /// that was already recorded for the PREVIOUS element.
            var weight: CGFloat
        }
        var voiceElements: [[TimedElement]] = []
        // The room each chord symbol needs over the element it names, and each syllable needs up to the next syllable,
        // as a floor on that span rather than weight in it: weight stretches with the line, so a symbol or a syllable
        // carried as weight widened its notes' gaps in every justified bar, where MuseScore spaces by duration and lets
        // a symbol or a syllable push only where it would collide (`applySpanFloors`).
        var spanDemands: [(startTick: Int, endTick: Int, width: CGFloat)] = []
        var allTicks: Set<Int> = []
        var measureEnd = 0
        // A clef the NEXT bar opens with stands before this one's barline
        // (`LayoutEngine+BarlineClef`), in the same room a clef after this
        // bar's own last chord takes.
        let followingClefs = followingClefs(after: measureIdx, staves: staves, plan: nil)
            .map { $0?.visible == true ? $0 : nil }
        var trailingClefWidth = followingClefs.compactMap(\.self)
            .map { barEndClefWidth(rawType: $0.rawType, metrics: metrics) }
            .max() ?? 0
        let endsRepeat = staves.first.map {
            measureIdx < $0.measures.count && $0.measures[measureIdx].endRepeatCount != nil
        } ?? false
        // Per staff, tick → what its chords and rests there hang off the
        // column's sides, for `collisionFloors`.
        var inks: [[Int: ColumnInk]] = []
        var voiceSyllables: [TickAggregate.VoiceSyllables] = []
        // Trailing graces with nothing after them in the bar, which stand
        // before its barline: their chord's tick, the reach of that chord's
        // column, and how far left of the barline the group reaches.
        var barEndGraces: [(tick: Int, columnReach: CGFloat, reach: CGFloat)] = []

        for (staffIndex, staff) in staves.enumerated() where measureIdx < staff.measures.count {
            var staffInks: [Int: ColumnInk] = [:]
            defer { inks.append(staffInks) }
            for (voiceIndex, voice) in staff.measures[measureIdx].voices.enumerated() {
                var elements: [TimedElement] = []
                var tick = 0
                // Width demand contributed by any `.harmony` not yet
                // attached to a chord/rest at this tick. Becomes a span
                // demand of the next timed element, so the chord segment
                // reserves enough room for the chord symbol.
                var pendingHarmonyWidth: CGFloat = 0
                // Previous notes-bearing chord, for the backward reach of
                // a left-pointing chord line (plop / scoop).
                var previousChord: Chord?
                // A visible clef written after this voice's first timed
                // element — mid-bar, drawn before the NEXT column rather
                // than in the header — waiting to widen that column's left
                // reach (`midMeasureClefOffset`).
                var pendingClefType: String?
                /// The column ink of `chord`, reaching left past a pending
                /// mid-bar clef when one precedes it.
                func ink(of chord: Chord) -> ColumnInk {
                    var ink = columnInk(of: chord, graceNoteMag: graceNoteMag, metrics: metrics)
                    if let rawType = pendingClefType {
                        ink.left = midMeasureClefReach(
                            rawType: rawType, before: chord, graceNoteMag: graceNoteMag, metrics: metrics,
                        )
                        pendingClefType = nil
                    }
                    return ink
                }
                // A clef still pending once the voice ends follows its last timed element: it stands before the
                // barline, in room the measure keeps after its content (`trailingClefWidth`).
                defer {
                    if let rawType = pendingClefType {
                        trailingClefWidth = max(trailingClefWidth, barEndClefWidth(rawType: rawType, metrics: metrics))
                    }
                }
                var lyricSpacing = VoiceLyricSpacing(voice.elements.values, metrics: metrics)
                // Each syllable's demand reaches the column of the next chord that carries one, whose tick is known
                // only once the walk gets there: the demands wait on that chord's index, its tick is recorded here.
                var lyricDemands: [(startTick: Int, nextIndex: Int, width: CGFloat)] = []
                var chordTicks: [Int: Int] = [:]
                // The voice's first and latest syllable so far, for the bars either side (`lyricJoinDemands`).
                var firstSyllable: (tick: Int, width: CGFloat)?
                var lastSyllable: (tick: Int, width: CGFloat, dashed: Bool)?
                defer {
                    for demand in lyricDemands {
                        guard let endTick = chordTicks[demand.nextIndex] else { continue }
                        spanDemands.append((demand.startTick, endTick, demand.width))
                    }
                    if let firstSyllable, let lastSyllable {
                        voiceSyllables.append(TickAggregate.VoiceSyllables(
                            staff: staffIndex, voice: voiceIndex,
                            firstTick: firstSyllable.tick, firstWidth: firstSyllable.width,
                            lastTick: lastSyllable.tick, lastWidth: lastSyllable.width, lastDashed: lastSyllable.dashed,
                        ))
                    }
                }
                for (idx, el) in voice.elements.enumerated() {
                    switch el {
                    case let .chord(c) where !c.notes.isEmpty:
                        // Graces take no weight. The next chord's leading ones
                        // are part of its column's left ink (`columnInk`), and
                        // this chord's trailing ones part of the left ink of
                        // whatever follows it on the staff (below the voice
                        // loop): a floor on the gap rather than an addition
                        // to it — MuseScore's shapes
                        // (`LayoutEngine+GraceGroup.swift`).
                        //
                        // Jazz inflection lines are part of the chord's
                        // shape upstream, so they widen the neighbouring
                        // gaps — a left-pointing scoop/plop reaches back
                        // into the gap already recorded for the previous
                        // element.
                        let inflection = chordLineSpacing(
                            c.chordLines,
                            anchorSteps: spacingSteps(of: c),
                            previousSteps: previousChord.map(spacingSteps(of:)),
                            nextSteps: nextSpacingChord(
                                in: voice.elements.values, after: idx,
                            ).map(spacingSteps(of:)),
                            metrics: metrics,
                        )
                        if inflection.leftward > 0, let last = elements.indices.last {
                            elements[last].weight = max(
                                elements[last].weight, inflection.leftward,
                            )
                        }
                        let baseWeight = max(
                            durationWidth(c.duration, metrics: metrics),
                            inflection.rightward,
                        )
                        let end = tick + c.duration.resolved(in: measureDuration).ticks(division: division)
                        if pendingHarmonyWidth > 0 {
                            spanDemands.append((tick, end, pendingHarmonyWidth))
                            pendingHarmonyWidth = 0
                        }
                        let syllableWidth = lyricSpacing.width(at: idx, lyrics: c.lyrics)
                        if syllableWidth > 0 {
                            firstSyllable = firstSyllable ?? (tick, syllableWidth)
                            lastSyllable = (tick, syllableWidth, lyricsCarryDash(c.lyrics))
                        }
                        if let demand = lyricSpacing.demand(at: idx, lyrics: c.lyrics) {
                            lyricDemands.append((tick, demand.nextIndex, demand.width))
                        }
                        chordTicks[idx] = tick
                        elements.append(TimedElement(
                            startTick: tick, endTick: end, weight: baseWeight,
                        ))
                        staffInks[tick, default: ColumnInk()].formUnion(ink(of: c))
                        previousChord = c
                        allTicks.insert(tick)
                        tick = end
                    case let .chord(r):
                        // Empty chord = rest.
                        let baseWeight = durationWidth(
                            r.duration, metrics: metrics,
                        )
                        let end = tick + r.duration.resolved(in: measureDuration).ticks(division: division)
                        if pendingHarmonyWidth > 0 {
                            spanDemands.append((tick, end, pendingHarmonyWidth))
                            pendingHarmonyWidth = 0
                        }
                        // A syllable under a rest is room its column keeps, as under a chord: MuseScore puts every
                        // `ChordRest`'s lyrics in its segment's shape. Placement draws it at this column.
                        let syllableWidth = lyricSpacing.width(at: idx, lyrics: r.lyrics)
                        if syllableWidth > 0 {
                            firstSyllable = firstSyllable ?? (tick, syllableWidth)
                            lastSyllable = (tick, syllableWidth, lyricsCarryDash(r.lyrics))
                        }
                        if let demand = lyricSpacing.demand(at: idx, lyrics: r.lyrics) {
                            lyricDemands.append((tick, demand.nextIndex, demand.width))
                        }
                        chordTicks[idx] = tick
                        elements.append(TimedElement(
                            startTick: tick, endTick: end, weight: baseWeight,
                        ))
                        staffInks[tick, default: ColumnInk()].formUnion(ink(of: r))
                        allTicks.insert(tick)
                        tick = end
                    case let .clef(clef) where !elements.isEmpty && clef.visible:
                        pendingClefType = clef.concertClefType
                    case let .harmony(harmony) where harmony.visible:
                        // Pre-measure so the next chord/rest segment
                        // carries demand to host the symbol without
                        // colliding with the next chord. + 0.5 sp gap.
                        let runs = HarmonyRendering.runs(
                            for: harmony, metrics: metrics, style: chordSymbolCase,
                        )
                        pendingHarmonyWidth = max(
                            pendingHarmonyWidth,
                            CGFloat(HarmonyRendering.width(of: runs))
                                + metrics.sp * 0.5,
                        )
                    case let .breath(b):
                        // EVERY breath reserves a fixed visual slot
                        // for its glyph (regardless of pause). Without
                        // this, two consecutive breath marks in the
                        // same gap (e.g. one between chords, one at
                        // the end of a measure) collapse on top of
                        // each other because no spacing element is
                        // alive across them. The reservation is given
                        // in ticks so the existing tick→X mapping
                        // produces ~one quarter's worth of breathing
                        // room (≈ 2 sp at default spacing).
                        //
                        // Breaths with `pause > 0` (caesuras with
                        // their pause-seconds) additionally advance
                        // the tick cursor by the MIDI tick budget so
                        // subsequent chords sit at their post-pause
                        // ticks and `tickColumns` produces matching
                        // keys for the placement walker
                        // (`breathReservationTicks`).
                        tick += breathReservationTicks(b, division: division)
                    case let .locationShift(delta):
                        // A voice that starts part-way through the
                        // measure (`<location><fractions>3/4`) — this
                        // MUST advance the cursor by the same amount
                        // `placeMeasureElements` does, or the columns
                        // this function emits are keyed by ticks the
                        // placement walker never asks for. It then
                        // falls back to the header X and stacks the
                        // whole voice at the measure's left edge.
                        tick += delta.ticks(division: division)
                    default:
                        break
                    }
                }
                if !elements.isEmpty {
                    voiceElements.append(elements)
                    measureEnd = max(measureEnd, tick)
                }
            }
            // A chord's trailing graces stand before the next column on the
            // staff, in any voice, or before the barline; either way they are
            // left ink of what they stand before (`LayoutEngine+GraceGroup`).
            guard hasTrailingGraces(staff.measures[measureIdx]) else { continue }
            let columns = staffColumns(
                of: staff.measures[measureIdx], measureDuration: measureDuration, division: division,
            )
            for (tick, entries) in columns.entries {
                for chord in entries.map(\.element) where !chord.graceNotesAfter.isEmpty {
                    if let next = columns.column(after: tick), let targets = columns.entries[next] {
                        let reach = afterGraceReach(
                            of: chord,
                            clearing: afterGraceObstacles(
                                before: targets, graceNoteMag: graceNoteMag, metrics: metrics,
                            ),
                            mag: graceNoteMag, metrics: metrics,
                        )
                        staffInks[next, default: ColumnInk()].left = max(staffInks[next]?.left ?? 0, reach)
                    } else {
                        let reach = afterGraceReach(
                            of: chord,
                            clearing: afterGraceObstacles(
                                atBarEndOf: columns, followingClef: followingClefs[staffIndex]?.rawType,
                                endsRepeat: endsRepeat, metrics: metrics,
                            ),
                            mag: graceNoteMag, metrics: metrics,
                        )
                        barEndGraces.append((tick, staffInks[tick]?.reach ?? 0, reach))
                    }
                }
            }
        }

        guard !allTicks.isEmpty else {
            return TickAggregate(
                sortedTicks: [], gapWeights: [], gapFloors: [],
                totalWeight: 0, measureEnd: 0,
            )
        }
        let sortedTicks = allTicks.sorted()

        var gapWeights: [CGFloat] = []
        gapWeights.reserveCapacity(sortedTicks.count)
        for i in 0 ..< sortedTicks.count {
            let tStart = sortedTicks[i]
            let tEnd = i + 1 < sortedTicks.count
                ? sortedTicks[i + 1]
                : measureEnd
            let gapTicks = tEnd - tStart
            guard gapTicks > 0 else {
                gapWeights.append(0)
                continue
            }
            var maxGap: CGFloat = 0
            for elements in voiceElements {
                for el in elements where el.startTick <= tStart
                    && el.endTick > tStart
                {
                    let duration = el.endTick - el.startTick
                    guard duration > 0 else { break }
                    let share = el.weight
                        * CGFloat(gapTicks) / CGFloat(duration)
                    maxGap = max(maxGap, share)
                    break
                }
            }
            // A floor on the distance between two ADJACENT note columns.
            // The final entry spans the last tick to the measure end, which
            // is barline clearance rather than a column-to-column gap.
            if i + 1 < sortedTicks.count {
                maxGap = max(
                    maxGap,
                    metrics.sp * metrics.spacing.minNoteDistance,
                )
            }
            gapWeights.append(maxGap)
        }

        let totalWeight = gapWeights.reduce(0, +)
        let firstTick = sortedTicks[0]
        var gapFloors = collisionFloors(
            inks: inks, sortedTicks: sortedTicks, gapWeights: gapWeights,
        )
        applySpanFloors(spanDemands, sortedTicks: sortedTicks, gapWeights: gapWeights, to: &gapFloors)
        // Trailing graces before the barline. The last gap runs to the
        // measure's right edge less any bar-end clef — `tickColumns` hands the
        // trailing gap's sp to the content (`justifiedWidths` relies on it) —
        // and the barline is drawn `sp / 2` inside that edge, so it stands
        // `trailingClefWidth - sp / 2` past the last gap. What the group needs
        // beyond that, and beyond the gaps between its chord and the last
        // column, is the last gap's floor. This used to take the barline as
        // `sp / 2` PAST the last gap, a whole sp short, which only a line
        // stretched well past its minimum hid: at natural width the graces
        // ran into their own chord.
        if let last = gapWeights.indices.last {
            for grace in barEndGraces {
                guard let from = sortedTicks.firstIndex(of: grace.tick) else { continue }
                let spanned = gapWeights[from ..< last].reduce(0, +)
                gapFloors[last] = max(
                    gapFloors[last],
                    grace.columnReach + grace.reach + metrics.sp / 2 - trailingClefWidth - spanned,
                )
            }
            // A mark drawn after a staff's last note (the choke, `ColumnInk.markReach`) stands before the same
            // barline.
            for staffInks in inks {
                guard let tick = staffInks.keys.max(), let markReach = staffInks[tick]?.markReach, markReach > 0,
                      let from = sortedTicks.firstIndex(of: tick)
                else { continue }
                let spanned = gapWeights[from ..< last].reduce(0, +)
                gapFloors[last] = max(gapFloors[last], markReach + metrics.sp / 2 - trailingClefWidth - spanned)
            }
        }
        return TickAggregate(
            sortedTicks: sortedTicks, gapWeights: gapWeights,
            gapFloors: gapFloors,
            totalWeight: totalWeight, measureEnd: measureEnd,
            trailingClefWidth: trailingClefWidth,
            leadingGraceReach: inks.compactMap { $0[firstTick]?.graceReach }.max() ?? 0,
            voiceSyllables: voiceSyllables,
        )
    }

    /// Extra width the FIRST measure of a system needs beyond its
    /// natural `minimumMeasureWidth` to fit the clef + key signature
    /// that engraving redraws at every system head.
    ///
    /// `minimumMeasureWidth` only counts elements physically present
    /// inside the measure's `<voice>`. When wrapping promotes an
    /// interior measure to a system head, `computeHeaderSchedule`
    /// synthesises a clef + key signature at the line start — eating
    /// into the chord content area without anyone having reserved the
    /// space. The result is squeezed lyrics that overlap each other,
    /// despite the same measure spacing fine in horizontal mode.
    /// We compute the synth overhead here and add it to the first
    /// measure's width during system packing.
    ///
    /// `leadingClefDrawnBefore`: the natural width left out the clef the
    /// measure opens with, which mid-system is drawn at the end of the bar
    /// before (`computeHeaderSchedule`'s parameter of the same name), so a
    /// system head pays for that clef's column too.
    static func synthHeaderOverhead(
        staves: [Staff],
        measureIdx: Int,
        activeKeys: [Int],
        metrics: StaffMetrics,
        leadingClefDrawnBefore: Bool = false,
    ) -> CGFloat {
        let columns = synthHeaderColumns(
            staves: staves, measureIdx: measureIdx, activeKeys: activeKeys, metrics: metrics,
            leadingClefDrawnBefore: leadingClefDrawnBefore,
        )
        return columns.clef + columns.key
    }

    /// `synthHeaderOverhead` in its two parts: the clef column a staff whose measure states no clef (or whose clef the
    /// bar before drew) gets back, and the key column the carried key needs past the measure's own leading signature,
    /// each the widest across staves. `naturalContentWidth` reserves the key part alone.
    static func synthHeaderColumns(
        staves: [Staff],
        measureIdx: Int,
        activeKeys: [Int],
        metrics: StaffMetrics,
        leadingClefDrawnBefore: Bool = false,
    ) -> (clef: CGFloat, key: CGFloat) {
        var clefBoost: CGFloat = 0
        var keyBoost: CGFloat = 0
        for (staffIdx, staff) in staves.enumerated() {
            guard measureIdx < staff.measures.count else { continue }
            let measure = staff.measures[measureIdx]
            let activeKey = staffIdx < activeKeys.count
                ? activeKeys[staffIdx] : 0
            var hasExplicitClef = false
            var explicitKeyWidth: CGFloat = 0
            scan: for el in measure.voices.first?.elements ?? [] {
                switch el {
                case .clef:
                    hasExplicitClef = true
                case let .keySignature(k):
                    // Same substitution `computeHeaderSchedule` makes: a
                    // change to C occupies the outgoing key's row with
                    // cancellation naturals, so it is not a narrow
                    // zero-glyph signature the synth has to widen past.
                    let glyphs = k.concertKey != 0
                        ? abs(k.concertKey) : abs(activeKey)
                    explicitKeyWidth = max(
                        explicitKeyWidth,
                        keySignatureColumnWidth(
                            glyphCount: glyphs, sp: metrics.sp,
                        ),
                    )
                case .chord:
                    break scan
                default:
                    continue
                }
            }
            if !hasExplicitClef || leadingClefDrawnBefore {
                clefBoost = max(clefBoost, metrics.sp * 2)
            }
            if activeKey != 0 {
                let synthKeyW = keySignatureColumnWidth(
                    glyphCount: abs(activeKey), sp: metrics.sp,
                )
                keyBoost = max(
                    keyBoost,
                    max(0, synthKeyW - explicitKeyWidth),
                )
            }
        }
        return (clefBoost, keyBoost)
    }

    /// Extra width each measure needs for the cancellation naturals a
    /// key change landing on C draws — one entry per measure index.
    ///
    /// The per-measure width pass is deliberately blind to what precedes
    /// a measure (`LayoutCache.Entry`'s predicate is that measure's own
    /// content), but naturals depend on the key that was in force
    /// BEFORE the change. So the advance is computed here, from a single
    /// forward walk of the score, and added on top of the cached widths
    /// — the same shape `synthHeaderOverhead` uses for the system head.
    ///
    /// The delta is the whole key column: `computeHeaderSchedule`
    /// reserves `keySignatureColumnWidth(|outgoing key|)` once it can
    /// see the carried key, against the nothing a width pass reserves
    /// for a signature it reads as zero-accidental. Counting every
    /// explicit signature in the voice — not just the leading run —
    /// covers the mid-measure `timedX` path too.
    static func cancellationNaturalWidths(
        staves: [Staff],
        metrics: StaffMetrics,
    ) -> [CGFloat] {
        let measureCount = staves.map(\.measures.count).max() ?? 0
        guard measureCount > 0 else { return [] }
        // Key in force per staff, carried forward measure by measure from the key each staff opens in —
        // mirroring `placeMeasureElements`' `activeKey`.
        var keys = openingKeys(of: staves)
        var widths = [CGFloat](repeating: 0, count: measureCount)
        for measureIdx in 0 ..< measureCount {
            var widest: CGFloat = 0
            for (staffIdx, staff) in staves.enumerated() {
                guard measureIdx < staff.measures.count else { continue }
                var staffWidth: CGFloat = 0
                for el in staff.measures[measureIdx].voices.first?
                    .elements ?? []
                {
                    guard case let .keySignature(k) = el else { continue }
                    if k.concertKey == 0, keys[staffIdx] != 0 {
                        staffWidth += keySignatureColumnWidth(
                            glyphCount: abs(keys[staffIdx]),
                            sp: metrics.sp,
                        )
                    }
                    keys[staffIdx] = k.concertKey
                }
                widest = max(widest, staffWidth)
            }
            widths[measureIdx] = widest
        }
        return widths
    }

    /// Anchor-to-anchor room a chord's jazz inflection lines demand from
    /// their neighbours.
    ///
    /// A `ChordLine` is part of the chord's shape upstream — it is added
    /// by `ChordLayout::fillShape`'s `item->el()` loop
    /// (`rendering/score/chordlayout.cpp`), so `HorizontalSpacing` has
    /// to clear it. But upstream only *sometimes* charges for it:
    ///
    ///  * `doComputeKerningType` returns `KerningType::KERNING` for a
    ///    chord line against anything but a barline. Plain `KERNING`
    ///    hits the `default: break` arm of `minHorizontalDistance`'s
    ///    switch, contributing **nothing** — the line is free to tuck in
    ///    beside the neighbour.
    ///  * That only changes when the two shape rectangles **vertically
    ///    intersect**, in which case the earlier branch applies the full
    ///    `r1.right() − r2.left() + padding` clearance.
    ///  * Against a barline the kerning type is `ALLOW_COLLISION`, so a
    ///    line on the last chord of a measure costs nothing at all.
    ///
    /// So the reservation is conditional on vertical overlap with the
    /// neighbouring chord, and absent at a barline. `neighbourSteps` is
    /// nil when there is no neighbouring chord on that side.
    ///
    /// Magnitude, with MuseScore's defaults
    /// (`paddingTable[CHORDLINE][*] = 0.35 sp`, Bravura notehead
    /// half-width 0.59 sp):
    ///
    ///     0.59 + 0.33 (horOffset) + 1.2 (reach) + 0.08 (half stroke)
    ///          + 0.59 + 0.35 (padding)  =  3.14 sp
    ///
    /// We land on the same figure via the shared `noteheadHalfExtent`
    /// (0.7 sp) plus `minNoteDistance`-equivalent slack.
    ///
    /// Measured at full size: this pass has no access to
    /// `ScoreViewOptions.smallNoteMag`, and over-reserving for a
    /// cue-sized chord only ever leaves a little extra air.
    static func chordLineSpacing(
        _ lines: [ChordLine],
        anchorSteps: [Int],
        previousSteps: [Int]?,
        nextSteps: [Int]?,
        metrics: StaffMetrics,
    ) -> (leftward: CGFloat, rightward: CGFloat) {
        guard !lines.isEmpty else { return (0, 0) }
        let halfHead = noteheadHalfExtent(sp: metrics.sp)
        let reach = halfHead
            + ChordLineGeometry.horizontalOffsetSp * metrics.sp
            + ChordLineGeometry.horizontalLengthSp * metrics.sp
            + ChordLineGeometry.thickness(sp: metrics.sp)
            + halfHead
        var leftward: CGFloat = 0
        var rightward: CGFloat = 0
        for line in lines where line.visible {
            let neighbour = line.isToTheLeft ? previousSteps : nextSteps
            // No neighbouring chord on that side means the line faces a
            // barline, which upstream lets it collide with outright.
            guard let neighbour, !neighbour.isEmpty,
                  chordLineOverlapsNeighbour(
                      line, anchorSteps: anchorSteps, neighbourSteps: neighbour,
                  )
            else { continue }
            if line.isToTheLeft {
                leftward = max(leftward, reach)
            } else {
                rightward = max(rightward, reach)
            }
        }
        return (leftward, rightward)
    }

    /// Whether a chord line's vertical band intersects the neighbouring
    /// chord's noteheads — the `intersects(ay1, ay2, by1, by2, …)` test
    /// in `HorizontalSpacing::minHorizontalDistance`.
    ///
    /// Bands are in staff spaces relative to the anchor note's centre,
    /// y growing downward. Only noteheads are considered: the neighbour's
    /// stem is either on its far side (stem up, drawn at the notehead's
    /// right) or exactly at its notehead's left edge (stem down), so the
    /// notehead is always the binding rectangle.
    static func chordLineOverlapsNeighbour(
        _ line: ChordLine, anchorSteps: [Int], neighbourSteps: [Int],
    ) -> Bool {
        // The anchor is the chord's up-note (largest step = highest).
        guard let anchor = anchorSteps.max() else { return false }
        let offset = ChordLineGeometry.verticalOffsetSp
        let length = ChordLineGeometry.verticalLengthSp
        let lineTop = line.isBelow ? offset : -(offset + length)
        let lineBottom = line.isBelow ? offset + length : -offset

        // Staff steps grow upward; screen y grows downward, and one step
        // is half a staff space.
        let deltas = neighbourSteps.map { -0.5 * CGFloat($0 - anchor) }
        guard let top = deltas.min(), let bottom = deltas.max() else {
            return false
        }
        return lineBottom > top - 0.5 && lineTop < bottom + 0.5
    }

    /// Staff steps of a chord's notes. The clef cancels out because only
    /// differences between chords are ever compared, so a fixed treble
    /// reference is safe here.
    static func spacingSteps(of chord: Chord) -> [Int] {
        chord.notes.map {
            PitchStaffPosition.step(
                midiPitch: $0.pitch, tpc: $0.tpc, clef: .treble,
            ).step
        }
    }

    /// The next notes-bearing chord in a voice, or nil at a barline.
    static func nextSpacingChord(
        in elements: [VoiceElement], after index: Int,
    ) -> Chord? {
        for element in elements[(index + 1)...] {
            if case let .chord(chord) = element, !chord.notes.isEmpty {
                return chord
            }
        }
        return nil
    }

    static func durationWidth(
        _ dur: NoteDuration, metrics: StaffMetrics,
    ) -> CGFloat {
        // Linear in quarter-equivalent length, with a minimum floor so
        // very short notes (32nd, 64th) don't collapse to zero space.
        let quarters: Double
        switch dur {
        case .long: quarters = 16
        case .breve: quarters = 8
        case .whole: quarters = 4
        case .half: quarters = 2
        case .quarter: quarters = 1
        case .eighth: quarters = 0.5
        case .sixteenth: quarters = 0.25
        case .thirtySecond: quarters = 0.125
        case .sixtyFourth: quarters = 0.0625
        case .oneTwentyEighth: quarters = 1.0 / 32
        case .twoFiftySixth: quarters = 1.0 / 64
        case .fiveHundredTwelfth: quarters = 1.0 / 128
        case .oneThousandTwentyFourth: quarters = 1.0 / 256
        case .measure:
            // Renders as a whole-rest glyph; allocate whole-rest width.
            quarters = 4
        case let .fraction(f):
            quarters = Double(f.numerator) / Double(f.denominator) * 4
        }
        let baseWidth = metrics.spacePerQuarter * CGFloat(quarters)
        // Per-note clearance floor. MuseScore's
        // `Sid::shortestNoteDistance` is 1.5 sp baseline. Going
        // higher (e.g. 1.8 sp) for flagged notes would protect
        // against flag/beam collision, but it also pushes
        // 4-measure systems with rapid 16ths over the available
        // width — breaking the systems-per-line balance the
        // explicit LayoutBreaks expect. We accept the tighter
        // 16th-note spacing in exchange.
        let floor = metrics.sp * 1.5
        return max(baseWidth, floor)
    }

    /// Minimum tick-to-tick (chord-anchor to next-anchor) distance so
    /// the current chord's lyric and the next voice element's lyric
    /// don't overlap, with extra room for a connecting dash when the
    /// current syllable is BEGIN/MIDDLE.
    ///
    /// Mirrors MuseScore's `HorizontalSpacing::computeLyricsPadding`
    /// (`engraving/rendering/score/horizontalspacing.cpp:1586`) plus
    /// the default style values:
    ///
    ///   * `lyricsDashMinLength`  = 0.4 sp
    ///   * `lyricsDashPad`        = 0.05 sp (×2)
    ///   * `lyricsDashForce`      = true
    ///   * `lyricsMinDistance`    = 0.25 sp
    ///
    /// Lyrics are rendered centered on the chord anchor, so the center
    /// distance must clear `halfL1 + interSyllable + halfL2`. The
    /// previous implementation used only the CURRENT chord's lyric
    /// width and assumed symmetry — fine for uniform Latin runs but
    /// wrong when a wide syllable follows a narrow one (CJK / ASCII
    /// mix) or when font measurement under-reports advance.
    ///
    /// Returns 0 when the current chord has no lyric — duration spacing
    /// still applies via `durationWidth`.
    ///
    /// **The constraint runs to the next SYLLABLE, not to the next
    /// note.** A lyric only has to clear another lyric; over a note that
    /// carries none it is free to spill into that note's space, which is
    /// what MuseScore does and what this used to get wrong. The old rule
    /// asked the immediate neighbour's gap for `curWidth / 2 + 0.25 sp`
    /// even when nothing was written under it, so one long syllable in
    /// the middle of an otherwise plain run tore a hole beside it while
    /// MuseScore left the run evenly spaced (user report, 2026-09-20).
    ///
    /// **It is a floor, not weight.** `aggregatedTickWeights` makes it
    /// the least distance between the two syllables' columns, shared by
    /// weight over the gaps in between (`applySpanFloors`), so it widens
    /// a gap only where the syllables would otherwise collide. As weight
    /// it stretched with the line: every justified bar of equal notes
    /// was spaced by its syllables' widths (user report, 2026-10-17).
    ///
    /// With no following syllable at all there is nothing to clear, so
    /// the answer is 0 and the tail of the line stays at duration
    /// spacing.
    static func lyricsPairWidth(
        currentLyrics: [Lyric],
        nextLyrics: [Lyric]?,
        metrics: StaffMetrics,
    ) -> CGFloat {
        let curWidth = chordLyricMaxWidth(currentLyrics, metrics: metrics)
        guard curWidth > 0, let nextLyrics else { return 0 }
        return lyricsPairWidth(
            currentLyrics: currentLyrics, currentWidth: curWidth,
            nextWidth: chordLyricMaxWidth(nextLyrics, metrics: metrics), metrics: metrics,
        )
    }

    /// `lyricsPairWidth(currentLyrics:nextLyrics:metrics:)` from the two chords' widths (`chordLyricMaxWidth`),
    /// already measured — what a voice walk that measures each chord once hands it (`VoiceLyricSpacing`).
    static func lyricsPairWidth(
        currentLyrics: [Lyric], currentWidth: CGFloat, nextWidth: CGFloat, metrics: StaffMetrics,
    ) -> CGFloat {
        lyricsPairWidth(
            currentWidth: currentWidth, nextWidth: nextWidth, dashed: lyricsCarryDash(currentLyrics), metrics: metrics,
        )
    }

    /// `lyricsPairWidth(currentLyrics:currentWidth:nextWidth:metrics:)` with the current syllable's dash already read
    /// (`lyricsCarryDash`) — what a pair across a barline has from the bars' aggregates (`lyricJoinDemands`).
    ///
    /// The widths come already at the lyric scale (`chordLyricMaxWidth`); the room between the two syllables — a dash
    /// and its pads, or the plain gap — is a lyric size too, so it is multiplied here.
    static func lyricsPairWidth(
        currentWidth: CGFloat, nextWidth: CGFloat, dashed: Bool, metrics: StaffMetrics,
    ) -> CGFloat {
        guard currentWidth > 0, nextWidth > 0 else { return 0 }
        let inter: CGFloat = dashed
            ? metrics.sp * 0.5 * metrics.lyricsScale
            : metrics.sp * 0.25 * metrics.lyricsScale
        return currentWidth / 2 + inter + nextWidth / 2
    }

    /// Whether a printed syllable among `lyrics` is followed by a dash (`.begin` / `.middle`), which wants the wider
    /// room between it and the next syllable (`lyricsPairWidth`).
    static func lyricsCarryDash(_ lyrics: [Lyric]) -> Bool {
        lyrics.contains { lyric in
            lyricHasContent(lyric)
                && (lyric.syllabic == .begin || lyric.syllabic == .middle)
        }
    }

    /// Widest rendered lyric in a chord (verse-aware: takes the max
    /// across verses). Returns 0 when no syllable prints anything.
    /// A syllable with typeset runs is as wide as they are when they
    /// are the wider (`lyricsTextWidth(_:properties:rich:metrics:)`):
    /// an elision glyph, or a syllable of symbols alone.
    static func chordLyricMaxWidth(
        _ lyrics: [Lyric], metrics: StaffMetrics,
    ) -> CGFloat {
        var widest: CGFloat = 0
        for lyric in lyrics where lyricHasContent(lyric) {
            let rich = lyricRichText(lyric, metrics: metrics)
            let width = lyricsTextWidth(lyric.text, properties: lyric.properties, rich: rich, metrics: metrics)
            widest = max(widest, width)
        }
        return widest
    }

    /// The next chord or rest after `startIndex` that actually CARRIES a
    /// syllable — the one whose column the syllable at `startIndex` has
    /// to clear — and its position in `elements`.
    ///
    /// Notes and rests without a syllable, and untimed elements (clefs,
    /// key signatures, barlines) are stepped over. The old
    /// `nextChordLyrics` stopped at the first rest and reported "no
    /// lyric follows", which made the syllable before a rest demand its
    /// full half-width of the rest's own gap. A rest that carries a
    /// syllable is a stop like a note that does: MuseScore lays lyrics
    /// out on any `ChordRest`.
    ///
    /// `nil` when no syllable follows in this voice at all.
    static func nextLyricBearingChord(
        in elements: [VoiceElement], after startIndex: Int,
    ) -> (lyrics: [Lyric], index: Int)? {
        guard startIndex + 1 < elements.count else { return nil }
        for j in (startIndex + 1) ..< elements.count {
            if case let .chord(nc) = elements[j], nc.lyrics.contains(where: lyricHasContent) {
                return (nc.lyrics, j)
            }
        }
        return nil
    }
}

/// One voice's lyric demands (`lyricsPairWidth`), with each lyric-bearing chord's width measured once.
///
/// A spacing walk asks for a chord's width twice — as the current syllable of its own pair, and before that as the
/// next one of the pair ahead of it — and a formatted syllable is typeset each time it is measured
/// (`LayoutEngine.chordLyricMaxWidth`). The width measured as the next one is carried to the chord's own pair, so a
/// walk that asks in element order measures every chord once; asked out of order, a chord is simply measured again.
/// The numbers are `lyricsPairWidth(currentLyrics:nextLyrics:metrics:)`'s, to the bit.
struct VoiceLyricSpacing {
    private let elements: [VoiceElement]
    private let metrics: StaffMetrics
    /// The last next-chord measured: its index in `elements` and its width.
    private var carried: (index: Int, width: CGFloat)?

    init(_ elements: [VoiceElement], metrics: StaffMetrics) {
        self.elements = elements
        self.metrics = metrics
    }

    /// The widest syllable under the chord or rest at `index` (`lyrics`), `0` when none prints: carried from the pair
    /// before when that one measured it, and carried on to this chord's own pair.
    mutating func width(at index: Int, lyrics: [Lyric]) -> CGFloat {
        if let carried, carried.index == index { return carried.width }
        let width = LayoutEngine.chordLyricMaxWidth(lyrics, metrics: metrics)
        carried = (index, width)
        return width
    }

    /// The distance the syllables under the chord or rest at `index` (`lyrics`) need between its column and the column
    /// of the next chord or rest that carries one, at `nextIndex` in `elements`; `nil` when this one carries no
    /// syllable or none follows it in the voice.
    mutating func demand(at index: Int, lyrics: [Lyric]) -> (width: CGFloat, nextIndex: Int)? {
        let current = width(at: index, lyrics: lyrics)
        guard current > 0,
              let next = LayoutEngine.nextLyricBearingChord(in: elements, after: index)
        else { return nil }
        let nextWidth = LayoutEngine.chordLyricMaxWidth(next.lyrics, metrics: metrics)
        carried = (next.index, nextWidth)
        let width = LayoutEngine.lyricsPairWidth(
            currentLyrics: lyrics, currentWidth: current, nextWidth: nextWidth, metrics: metrics,
        )
        return width > 0 ? (width, next.index) : nil
    }
}
