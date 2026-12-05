import SheetMusicCore
import SheetMusicFoundation
import SheetMusicXMLTools

extension Voice {
    /// Build the `<voice>` element.
    ///
    /// Tuplets are emitted as `<Tuplet>` … `<endTuplet/>` markers
    /// around the elements they cover. Chord/rest durations within
    /// a tuplet are un-scaled (divided by the product of every
    /// containing tuplet's ratio) so the parser's positional
    /// re-scaling reproduces the original fraction. Properly
    /// nested tuplets — disjoint or fully containing — are
    /// supported; truly overlapping ranges throw.
    func encode(options: MSCXEncoderOptions = .init()) throws -> XMLTreeNode {
        try encode(carryIn: VoiceTieCarry(), options: options).node
    }

    /// Convenience overload threading drum-staff context: callers that
    /// already know the staff group and voice index can request
    /// percussion-aware emission without pre-building a `VoiceTieCarry`.
    func encode(
        staffGroup: String,
        voiceIndex: Int,
        options: MSCXEncoderOptions = .init(),
    ) throws -> XMLTreeNode {
        try encode(
            carryIn: VoiceTieCarry(),
            options: options,
            staffGroup: staffGroup,
            voiceIndex: voiceIndex,
        ).node
    }

    /// Carry data threaded measure-to-measure for cross-measure tie
    /// location math. `prevChordDuration` is the played duration of
    /// the last chord in the previous measure's voice — used as the
    /// magnitude of a `<prev>` location's negative offset.
    /// `prevVoiceTotal` is that voice's total played duration (= bar
    /// length) — used to compute the source's position-within-its-bar
    /// for `<measures>-1</measures><fractions>P</fractions>` form.
    /// `prevChordNotes` is that chord's note list, which the `<notes>`
    /// half of a backward tie's `<location>` is measured against — see
    /// `TieEndpoint`.
    /// `prevChordTrailingBendGrace` is that chord's
    /// `mscxTrailingAfterGraceBendIndex` — the `<grace>` ordinal a guitar
    /// bend's `<prev>` needs when the bend started on the previous chord's
    /// last after-grace rather than on the chord itself.
    /// `pendingSlurEnds` are chord-anchored spanner end markers whose begin
    /// side was passed in an earlier measure of this same voice and whose
    /// target measure has not been reached yet — see `MSCXPendingSlurEnd`.
    struct VoiceTieCarry {
        var prevChordDuration: Fraction?
        var prevVoiceTotal: Fraction?
        var prevChordNotes: ChordNotes?
        var prevChordTrailingBendGrace: Int?
        var pendingSlurEnds: [MSCXPendingSlurEnd]

        init(
            prevChordDuration: Fraction? = nil,
            prevVoiceTotal: Fraction? = nil,
            prevChordNotes: ChordNotes? = nil,
            prevChordTrailingBendGrace: Int? = nil,
            pendingSlurEnds: [MSCXPendingSlurEnd] = [],
        ) {
            self.prevChordDuration = prevChordDuration
            self.prevVoiceTotal = prevVoiceTotal
            self.prevChordNotes = prevChordNotes
            self.prevChordTrailingBendGrace = prevChordTrailingBendGrace
            self.pendingSlurEnds = pendingSlurEnds
        }
    }

    /// Encode the voice with cross-measure tie carry-in. Returns the
    /// encoded `<voice>` plus the carry-out (last chord duration and
    /// total voice played duration) for the next measure.
    ///
    /// `isStaffHead` is true only for voice 0 of measure 0 of a staff.
    /// MuseScore Studio's writer omits the implicit C-major key
    /// signature at the staff head — emitting `<KeySig><concertKey>0
    /// </concertKey></KeySig>` causes Studio to display a redundant
    /// "natural" sign at the start of the system on file open. We
    /// mirror that omission here — for the key as *written*, which on a
    /// transposing part (`options.writtenFifthsOffset != 0`) is not the
    /// concert one.
    ///
    /// `systemElements` (typically only non-empty for voice 0) are
    /// interleaved into the chord/rest stream at their natural cursor
    /// positions, matching the document order MuseScore Studio writes.
    /// Elements whose position falls on a chord boundary need no
    /// `<location>` shift — the cursor is already there. Elements whose
    /// position falls past the final chord boundary are emitted with a
    /// trailing forward shift.
    /// `effectiveDuration` is the containing measure's effective
    /// duration (TimeSignature × actualLength). Used to resolve
    /// `.measure` rests and to drive cross-measure tie offsets when
    /// a voice contains a measure-filling rest. The 4/4 default is
    /// a source-compatibility shim for callers that do not
    /// supply it; non-`.measure` voices behave identically with or
    /// without the real value, but callers encoding voices that
    /// contain `.measure` rests must supply the effective duration.
    func encode(
        carryIn: VoiceTieCarry,
        isStaffHead: Bool = false,
        options: MSCXEncoderOptions = .init(),
        staffGroup: String = "pitched",
        voiceIndex: Int = 0,
        systemElements: [(eid: EID, element: PositionedSystemElement)] = [],
        effectiveDuration: Fraction = Fraction(numerator: 4, denominator: 4),
        nextMeasureFirstChordNotes: ChordNotes? = nil,
        crossVoiceTieEndpoints: [Int: [Int: MSCXCrossVoiceTieEndpoints.Ends]] = [:],
    ) throws -> (node: XMLTreeNode, carryOut: VoiceTieCarry) {
        try Self.validateProperlyNested(tupletSpans)
        var plan = makeIterationPlan(
            isStaffHead: isStaffHead,
            effectiveDuration: effectiveDuration,
            nextMeasureFirstChordNotes: nextMeasureFirstChordNotes,
            writtenFifthsOffset: options.writtenFifthsOffset,
            tagsHeaderClef: options.targetVersion == .v4,
            writesOpeningKey: options.writesTransposingOpeningKey,
            staffGroup: staffGroup,
        )
        plan.crossVoiceTieEndpoints = crossVoiceTieEndpoints
        var state = EncodeState(carryIn: carryIn)
        let sortedSys = Self.sortedSystemElements(systemElements)
        var sysIdx = Self.emitSystemElementsAtCursor(
            sortedSys, from: 0,
            cursor: state.voiceTotal, into: &state.children, options: options,
        )
        for (index, element) in elements.enumerated() {
            try iterate(
                element: element,
                index: index,
                plan: plan,
                carryIn: carryIn,
                state: &state,
                options: options,
                staffGroup: staffGroup,
                voiceIndex: voiceIndex,
            )
            sysIdx = Self.emitSystemElementsAtCursor(
                sortedSys, from: sysIdx,
                cursor: state.voiceTotal, into: &state.children, options: options,
            )
        }
        if plan.openingKeyIndex == elements.count {
            state.children.append(Self.encodeOpeningKey(options: options))
        }
        sysIdx = Self.flushRemainingSystemElements(
            sortedSys, from: sysIdx,
            cursor: &state.voiceTotal, into: &state.children, options: options,
        )
        return (
            XMLTreeNode(name: "voice", children: state.children),
            VoiceTieCarry(
                prevChordDuration: state.previousChordDuration,
                prevVoiceTotal: state.voiceTotal,
                prevChordNotes: state.previousChordNotes,
                prevChordTrailingBendGrace: state.previousChordTrailingBendGrace,
                pendingSlurEnds: MSCXPendingSlurEnd
                    .carriedToNextMeasure(state.pendingSlurEnds),
            ),
        )
    }

    /// Everything the encode loop needs that doesn't change between
    /// iterations: the tuplet open/close indices, the last chord's
    /// index, the bar length, and the forward-tie partner map.
    private func makeIterationPlan(
        isStaffHead: Bool,
        effectiveDuration: Fraction,
        nextMeasureFirstChordNotes: ChordNotes?,
        writtenFifthsOffset: Int,
        tagsHeaderClef: Bool,
        writesOpeningKey: Bool,
        staffGroup: String,
    ) -> IterationPlan {
        // At a given startIndex, push outer tuplets (longer range)
        // before inner ones so the close-side LIFO pops innermost first.
        var startsByIndex: [Int: [TupletSpan]] = [:]
        for tuplet in tupletSpans {
            startsByIndex[tuplet.startIndex, default: []].append(tuplet)
        }
        for key in startsByIndex.keys {
            startsByIndex[key]?.sort { $0.endIndex > $1.endIndex }
        }
        var endCountByIndex: [Int: Int] = [:]
        for tuplet in tupletSpans {
            endCountByIndex[tuplet.endIndex, default: 0] += 1
        }
        // Index of the last chord-bearing element in this voice. A
        // chord at this index whose `tieForward` is set ties into
        // the *next* measure (no further chord follows here), so the
        // forward location gets the `<measures>1</measures>` form
        // instead of `<fractions>chord.duration</fractions>`.
        var lastChordIndex: Int?
        for (i, el) in elements.enumerated() {
            if case .chord = el { lastChordIndex = i }
        }
        return IterationPlan(
            startsByIndex: startsByIndex,
            endCountByIndex: endCountByIndex,
            lastChordIndex: lastChordIndex,
            voiceBarLength: resolvedBarLength(effectiveDuration: effectiveDuration),
            effectiveDuration: effectiveDuration,
            // Staff-head suppression of an implicit C-major KeySig: drop
            // the very first VoiceElement when this voice sits at the
            // staff head and that element is a `keySignature` whose
            // WRITTEN key is C major. Tuplets do not span key signatures,
            // so the open/close tuplet bookkeeping at index 0 is
            // unaffected.
            dropInitialZeroKeySig: shouldDropInitialZeroKeySig(
                isStaffHead: isStaffHead,
                writtenFifthsOffset: writtenFifthsOffset,
            ),
            // A percussion staff takes no key, as `SetKeySignature` and `writtenPitchView()` leave it out.
            openingKeyIndex: isStaffHead && writesOpeningKey && staffGroup != "percussion"
                ? Self.openingKeyInsertionIndex(
                    in: elements.values, writtenFifthsOffset: writtenFifthsOffset,
                    tupletStarts: tupletSpans.map(\.startIndex),
                )
                : nil,
            headerClefIndex: isStaffHead && tagsHeaderClef ? Self.headerClefIndex(in: elements.values) : nil,
            forwardTiePartnerNotes: Self.forwardTiePartnerNotes(
                in: elements.values,
                nextMeasureFirstChordNotes: nextMeasureFirstChordNotes,
            ),
        )
    }

    /// Per-iteration state of the voice-encoding loop. Bundled so
    /// the loop body can stay below the function-body-length limit
    /// after factoring out `emitElement`.
    struct EncodeState {
        var children: [XMLTreeNode] = []
        var stack: [TupletSpan] = []
        var previousChordDuration: Fraction?
        /// The note list of the same chord `previousChordDuration`
        /// measures — the partner a backward tie's `<notes>` delta is
        /// taken against.
        var previousChordNotes: ChordNotes?
        /// The `<grace>` ordinal of that same chord's last after-grace when it
        /// begins a guitar bend — see `VoiceTieCarry`.
        var previousChordTrailingBendGrace: Int?
        var seenChordInVoice = false
        var voiceTotal = Fraction(numerator: 0, denominator: 1)
        /// Chord-anchored spanner end markers still looking for their chord.
        /// Records for *this* measure carry `measuresAway == 0`; the walk
        /// claims one when the cursor reaches its `fraction`.
        var pendingSlurEnds: [MSCXPendingSlurEnd]

        init(carryIn: VoiceTieCarry) {
            previousChordDuration = carryIn.prevChordDuration
            previousChordNotes = carryIn.prevChordNotes
            previousChordTrailingBendGrace = carryIn.prevChordTrailingBendGrace
            pendingSlurEnds = carryIn.pendingSlurEnds
        }

        /// Take the end markers that belong on a chord/rest at `position`,
        /// removing them from the pending list. Order among several markers
        /// on one chord is the order their begin sides were seen, which is
        /// start-tick order — what MuseScore's own spanner-map walk produces.
        ///
        /// Non-chord elements claim nothing: a `<KeySig>` or `<Dynamic>` shares
        /// the cursor position but is not a `ChordRest` and cannot host the
        /// marker, and claiming there would consume the record.
        mutating func claimSlurEndMarkers(
            forChordRest element: VoiceElement,
            at position: Fraction,
        ) -> [XMLTreeNode] {
            guard case .chord = element else { return [] }
            return claimSlurEndMarkers(at: position, graceIndex: nil)
        }

        /// Take the end markers that belong on the grace with MuseScore `<grace>` index `graceIndex` of the chord
        /// at `position` — a slur that ends on that grace rather than on the chord.
        mutating func claimSlurEndMarkers(forGraceIndex graceIndex: Int, at position: Fraction) -> [XMLTreeNode] {
            claimSlurEndMarkers(at: position, graceIndex: graceIndex)
        }

        private mutating func claimSlurEndMarkers(at position: Fraction, graceIndex: Int?) -> [XMLTreeNode] {
            func belongsHere(_ end: MSCXPendingSlurEnd) -> Bool {
                end.measuresAway == 0 && end.fraction == position && end.targetGraceIndex == graceIndex
            }
            let claimed = pendingSlurEnds.filter(belongsHere)
            guard !claimed.isEmpty else { return [] }
            pendingSlurEnds.removeAll(where: belongsHere)
            return claimed.map { $0.marker() }
        }
    }

    /// The staff-head `<KeySig>` may only be dropped when BOTH halves of the signature are C major
    /// — the concert key and the written one — because the omission has to be lossless in both
    /// directions and nothing recreates the element on the way back in.
    ///
    /// - The written key must be 0 because the omission mirrors MuseScore's own: it stands for the
    ///   signature Studio *displays* by default. On a transposing part the written key of concert
    ///   C is not C (a B♭ clarinet writes D major), so dropping it there renders the part a whole
    ///   tone out.
    /// - The concert key must be 0 for the mirror case: a B♭ part in concert B♭ major
    ///   (`concertKey -2`, offset `+2`) has a written key of exactly 0. Dropping it loses the −2,
    ///   the decoder brings the part back at concert C, and the next save writes written D — two
    ///   fifths of drift per round trip. MuseScore's compat repair only runs for
    ///   `mscVersion < 420`, so our v4 output would never be repaired.
    ///
    /// With a non-transposing part the two conditions coincide and this is the original
    /// `concertKey == 0` test.
    private func shouldDropInitialZeroKeySig(
        isStaffHead: Bool, writtenFifthsOffset: Int,
    ) -> Bool {
        guard isStaffHead, let first = elements.first else { return false }
        if case let .keySignature(key) = first,
           key.concertKey == 0,
           Score.respelledKey(key.concertKey + writtenFifthsOffset) == 0
        {
            return true
        }
        return false
    }

    /// Of a staff's first bar, voice 0: the clef the staff opens with — the first one before anything moves the
    /// cursor off the bar's first tick — which MuseScore files under the `HeaderClef` segment. `nil` when the bar
    /// declares no clef there, and the staff opens with its default clef (`Staff.defaultClefType`).
    ///
    /// Position is the whole rule, as it is in MuseScore, where only the first measure's tick-0 clef can be a
    /// header (`Score::undoChangeClef` moves a change at a later bar's head to the end of the bar before). The
    /// order among the leading elements does not matter: the editor writes the clef ahead of the key and the meter
    /// (`SetClef`), an import may put it after them, and the reader sorts segments by type either way. A second clef
    /// at the same tick is written without the tag.
    static func headerClefIndex(in elements: [VoiceElement]) -> Int? {
        for (index, element) in elements.enumerated() {
            switch element {
            case .clef: return index
            case .chord, .measureRepeat, .locationShift: return nil
            default: continue
            }
        }
        return nil
    }

    /// Encode a lifted `SystemElement` to its MSCX node. Mirrors the
    /// dispatch in `encode(element:…)` for what used to be voice
    /// element cases — the actual per-type encoders are unchanged.
    static func encodeSystem(
        _ element: SystemElement,
        eid: EID,
        options: MSCXEncoderOptions = .init(),
    ) -> XMLTreeNode {
        switch element {
        case let .tempo(tempo): return tempo.encode(eid: eid, options: options)
        case let .rehearsalMark(rehearsalMark): return rehearsalMark.encode(eid: eid, options: options)
        case let .staffText(staffText): return staffText.encode(eid: eid, options: options)
        case let .swing(swing): return swing.encode(eid: eid, options: options)
        case let .instrumentChange(change): return change.encode(eid: eid, options: options)
        }
    }

    private static func validateProperlyNested(_ tuplets: [TupletSpan]) throws {
        // A laminar family: every pair is disjoint or fully nested.
        for (i, current) in tuplets.enumerated() {
            for other in tuplets.dropFirst(i + 1) {
                let disjoint = current.endIndex < other.startIndex
                    || other.endIndex < current.startIndex
                let currentContainsOther = current.startIndex <= other.startIndex
                    && current.endIndex >= other.endIndex
                let otherContainsCurrent = other.startIndex <= current.startIndex
                    && other.endIndex >= current.endIndex
                if !(disjoint || currentContainsOther || otherContainsCurrent) {
                    throw SheetMusicError.malformedScore(
                        ScoreFault(
                            code: "mscx.encoder.tupletsOverlap",
                            message: "Tuplets [\(current.startIndex)..."
                                + "\(current.endIndex)] and [\(other.startIndex)..."
                                + "\(other.endIndex)] overlap without "
                                + "nesting; MSCXEncoder accepts only "
                                + "properly nested or disjoint tuplets.",
                            location: "\(current.startIndex)...\(current.endIndex)",
                        ),
                    )
                }
            }
        }
    }
}
