import SheetMusicCore
import SheetMusicFoundation
import SheetMusicXMLTools

extension Staff {
    /// Encode the per-Part `<Staff>` declaration block — staff type,
    /// bracket information, default clef. Measures are emitted by
    /// `encodeTopLevel(staffID:)` separately.
    ///
    /// `legacyHideMode` is the pre-4.60 `<hideWhenEmpty>` integer the 3.02 output gives this staff, which depends on
    /// its part (`HideWhenEmptyDecoding.legacyModes(of:globalHideEmptyStaves:)`); nil writes none. The 4.60 output
    /// ignores it and writes `hideWhenEmpty` itself.
    func encodeDeclaration(
        eid: EID, staffID: String, options: MSCXEncoderOptions = .init(), legacyHideMode: Int? = nil,
    ) -> XMLTreeNode {
        var children: [XMLTreeNode] = []
        // `<eid>` is the first child MuseScore itself writes
        // (twrite.cpp:2751-2755) — the "staff" carrier. Never to be
        // confused with the top-level `<Staff id="N">` measure body,
        // which carries no `<eid>` at all.
        EIDXML.appendIfNeeded(eid, options: options, to: &children)
        var staffTypeChildren: [XMLTreeNode] = [
            XMLTreeNode(name: "name", text: staffType),
        ]
        // Only non-default line counts are written, so existing
        // five-line output stays byte-identical.
        if lineCount != 5 {
            staffTypeChildren.append(
                XMLTreeNode(name: "lines", text: String(lineCount)),
            )
        }
        appendPreservedMarkup(
            staffTypePreservedMarkup,
            to: &staffTypeChildren,
            options: options,
        )
        children.append(XMLTreeNode(
            name: "StaffType",
            attributes: ["group": group],
            children: staffTypeChildren,
        ))
        if let defaultClefType {
            children.append(XMLTreeNode(
                name: "defaultClef", text: defaultClefType,
            ))
        }
        // After `<defaultClef>` and before `<isStaffVisible>`, each only when not the default, as MuseScore writes them
        // (`TWrite::write(const Staff*)`, rw/write/twrite.cpp:2780-2788). `<cutaway>`, which sits between the two,
        // stays preserved markup and is written with the rest of it below.
        switch options.targetVersion {
        case .v4:
            if hideWhenEmpty != .auto {
                children.append(XMLTreeNode(name: "hideWhenEmpty", text: hideWhenEmpty.rawValue))
            }
        case .v2, .v3:
            if let legacyHideMode {
                children.append(XMLTreeNode(name: "hideWhenEmpty", text: String(legacyHideMode)))
            }
        }
        if showIfSystemEmpty {
            children.append(XMLTreeNode(name: "showIfSystemEmpty", text: "1"))
        }
        // Only a hidden staff carries the flag, after `<defaultClef>` and before `<bracket>`, as MuseScore writes it
        // (`TWrite::write(const Staff*)`, rw/write/twrite.cpp:2795-2797).
        if !isVisibleInScore {
            children.append(XMLTreeNode(name: "isStaffVisible", text: "0"))
        }
        for bracket in brackets {
            var bracketAttrs: [String: String] = [
                "type": String(bracket.type.rawValue),
                "span": String(bracket.span),
                "col": String(bracket.column),
            ]
            if !bracket.visible { bracketAttrs["visible"] = "0" }
            children.append(XMLTreeNode(
                name: "bracket", attributes: bracketAttrs,
            ))
        }
        appendPreservedMarkup(preservedMarkup, to: &children, options: options)
        return XMLTreeNode(
            name: "Staff",
            attributes: ["id": staffID],
            children: children,
        )
    }

    /// Encode the top-level `<Staff id="N">` block carrying measures.
    /// Pass score-level `blocks` only for staff index 0 of part index 0;
    /// they are emitted at their positions in the measure stream.
    ///
    /// `systemElementsByMeasure[i]` (when supplied) is the set of
    /// system elements destined for this staff at measure index `i`.
    /// They're injected into voice 0 of that measure as voice
    /// elements with `<location>` shifts to match their
    /// `MeasurePosition`. Empty or out-of-range entries skip the
    /// injection.
    /// `effectiveMeasureDurations[i]` is the effective duration of
    /// measure `i` (from `[Measure].effectiveMeasureDurations()`),
    /// forwarded to each measure's encoder so `.measure` rests can
    /// resolve against the prevailing TimeSignature × actualLength.
    /// An empty array (the default) keeps the historical 4/4
    /// fallback for source-compat — safe until decoders start
    /// emitting `.measure` rests.
    ///
    /// `columnEIDs[i]` (when supplied) is the "column" identifier for
    /// measure `i` — `Score.systemMeasures.eid(at: i)`. Pass this only
    /// for the score's first staff (address (0, 0)); every other
    /// staff's call must leave it empty, matching MuseScore's own
    /// writer, which emits `<Measure><eid>` for that one staff only.
    ///
    /// `writtenNoteFifthsShifts[i]` is the line-of-fifths shift from a note's concert tpc to its `<tpc2>` in measure
    /// `i` (`MSCXEncoderOptions.writtenNoteFifthsShift`); a measure past the end keeps `options`' own shift, or the
    /// part's whole `writtenFifthsOffset` where that is unset.
    func encodeTopLevel(
        staffID: String,
        blocks: [PositionedScoreBlock] = [],
        systemElementsByMeasure: [[(eid: EID, element: PositionedSystemElement)]] = [],
        effectiveMeasureDurations: [Fraction] = [],
        columnEIDs: [EID],
        options: MSCXEncoderOptions = .init(),
        tieEndpoints: MSCXCrossVoiceTieEndpoints? = nil,
        writtenNoteFifthsShifts: [Int] = [],
    ) throws -> XMLTreeNode {
        var children: [XMLTreeNode] = []
        // Thread per-voice tie-carry data across measures so a tie
        // that crosses a measure boundary can encode the
        // `<measures>±1</measures>` form (which MuseScore Studio
        // requires to disambiguate cross-bar ties from same-bar
        // offsets — the same-`<fractions>`-only encoding makes
        // MuseScore match the wrong destination chord).
        var carry: [Voice.VoiceTieCarry] = []
        // A tie into another voice or staff, or past the chords in between, names a partner the voice-at-a-time walk
        // cannot see. The part's caller supplies the ties into its other staves; a staff on its own has only its own.
        let crossVoiceTies = tieEndpoints ?? MSCXCrossVoiceTieEndpoints(measures: measures)
        for (measureIndex, measure) in measures.enumerated() {
            children.append(contentsOf: blocks.lazy
                .filter { $0.beforeMeasureIndex == measureIndex }
                .map { $0.block.encode(options: options) })
            let injection: [(eid: EID, element: PositionedSystemElement)] =
                measureIndex < systemElementsByMeasure.count
                    ? systemElementsByMeasure[measureIndex]
                    : []
            let measureDuration = measureIndex < effectiveMeasureDurations.count
                ? effectiveMeasureDurations[measureIndex]
                : Fraction(numerator: 4, denominator: 4)
            // A tie leaving the last chord of a measure lands on the
            // next measure's first chord of the same voice; its note
            // list is what that tie's `<notes>` delta is measured
            // against. The encoder is otherwise strictly
            // measure-at-a-time with a forward-only carry, so this one
            // look-ahead is supplied from here, where every measure is
            // in hand. See `Chord.encodeAsChord`'s `notesDelta`.
            let nextFirstChordNotes = measureIndex + 1 < measures.count
                ? measures[measureIndex + 1].voices.map(Self.firstChordNotes)
                : []
            let measureEID = measureIndex < columnEIDs.count
                ? columnEIDs[measureIndex]
                : .invalid
            var measureOptions = options
            if measureIndex < writtenNoteFifthsShifts.count {
                measureOptions.writtenNoteFifthsShift = writtenNoteFifthsShifts[measureIndex]
            } else if measureOptions.writtenNoteFifthsShift == 0 {
                // No per-measure shift was supplied: the part's whole offset, as before shifts were per measure.
                measureOptions.writtenNoteFifthsShift = options.writtenFifthsOffset
            }
            let result = try measure.encode(
                eid: measureEID,
                carryInVoiceTieCarries: carry,
                isFirstMeasureOfStaff: measureIndex == 0,
                options: measureOptions,
                staffGroup: group,
                voice0SystemElements: injection,
                effectiveDuration: measureDuration,
                nextMeasureFirstChordNotes: nextFirstChordNotes,
                crossVoiceTieEndpoints: crossVoiceTies.forMeasure(measureIndex),
            )
            children.append(result.node)
            carry = result.carryOutVoiceTieCarries
        }
        children.append(contentsOf: blocks.lazy
            .filter { $0.beforeMeasureIndex >= measures.count }
            .map { $0.block.encode(options: options) })
        return XMLTreeNode(
            name: "Staff",
            attributes: ["id": staffID],
            children: children,
        )
    }

    /// The note list of the voice's first chord-bearing element — the
    /// destination a tie out of the previous measure points at. Rests
    /// are chord-bearing elements too (notes-empty), matching how
    /// `Voice.forwardTieLocation` picks the chord it measures towards.
    private static func firstChordNotes(of voice: Voice) -> ChordNotes? {
        for element in voice.elements {
            if case let .chord(chord) = element { return chord.notes }
        }
        return nil
    }
}
