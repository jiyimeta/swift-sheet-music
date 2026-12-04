import SheetMusicCore
import SheetMusicFoundation
import SheetMusicXMLTools

extension Voice {
    /// Emit a chord's grace chords into the voice stream.
    ///
    /// Grace chords are siblings of the parent `<Chord>`, not children
    /// of it — see `GraceChord.encode`. *Every* grace goes ahead of its
    /// parent, after-graces included, in the single file order
    /// `Chord.mscxFileOrderedGraces` defines; MuseScore's reader
    /// attaches the whole run to the next normal chord and splits it by
    /// grace-type tag, never by file position. They carry their own
    /// duration and are never folded into the voice-total /
    /// previous-chord-duration bookkeeping: graces don't consume voice
    /// time, mirroring the decoder's `pendingGraces` buffer, which is
    /// likewise kept off `Voice.elements` and its cursor advance.
    ///
    /// A grace whose tie leaves the parent chord needs the parent's own
    /// neighbour-chord delta — the grace shares the parent's tick, so
    /// the two are the same value. The unguarded `…Delta` forms are
    /// used because the parent chord itself need not carry any tie.
    ///
    /// A slur ending on a grace gets its `<prev>` marker in that grace's
    /// `<Chord>`: the ones begun earlier in the voice are claimed from
    /// `state` at the parent's `position`, and the ones begun within this
    /// same run come from `runEnds`.
    private func emitGraceChords(
        of chord: Chord,
        at position: Fraction,
        runEnds: MSCXRunSlurEnds,
        isLastChord: Bool,
        voiceBarLength: Fraction,
        carryIn: VoiceTieCarry,
        state: inout EncodeState,
        options: MSCXEncoderOptions,
    ) {
        guard !(chord.graceNotesBefore.isEmpty && chord.graceNotesAfter.isEmpty)
        else { return }
        let forwardDelta = forwardTieDelta(
            chord: chord,
            isLastChordOfVoice: isLastChord,
            voiceBarLength: voiceBarLength,
        )
        let backwardDelta = backwardTieDelta(
            isFirstChordOfVoice: !state.seenChordInVoice,
            previousChordDuration: state.previousChordDuration,
            prevVoiceTotal: carryIn.prevVoiceTotal,
        )
        for (graceIndex, (grace, listIndex)) in chord.mscxFileOrderedGracesWithListIndex.enumerated() {
            let graceEID = grace.graceType.isAfter
                ? chord.graceNotesAfter.eid(at: listIndex)
                : chord.graceNotesBefore.eid(at: listIndex)
            let slurEndMarkers = state.claimSlurEndMarkers(forGraceIndex: graceIndex, at: position)
                + (runEnds.onGrace[graceIndex] ?? [])
            state.children.append(grace.encode(
                eid: graceEID,
                parentChord: chord,
                parentForwardTieLocation: forwardDelta,
                parentBackwardTieLocation: backwardDelta,
                listIndex: listIndex,
                slurEndMarkers: slurEndMarkers,
                options: options,
            ))
        }
    }

    /// Map each chord-bearing element index to the note list of the
    /// chord a forward tie from there would land on: the next
    /// chord-bearing element in this voice, or — for the last one —
    /// `nextMeasureFirstChordNotes`, the first chord of this voice in
    /// the following measure. Mirrors exactly which chord
    /// `forwardTieLocation` computes its delta towards, so both halves
    /// of a `<location>` always describe the same partner.
    static func forwardTiePartnerNotes(
        in elements: [VoiceElement],
        nextMeasureFirstChordNotes: ChordNotes?,
    ) -> [Int: ChordNotes] {
        var result: [Int: ChordNotes] = [:]
        var pending = nextMeasureFirstChordNotes
        for index in elements.indices.reversed() {
            guard case let .chord(chord) = elements[index] else { continue }
            if let pending { result[index] = pending }
            pending = chord.notes
        }
        return result
    }

    /// `<Beam>` is a SIBLING before the chord or rest that leads the group, the way MuseScore writes it
    /// (`TWrite::write(const Chord*)`: graces, then `writeChordRestBeam`, then the chord) and the way the decoder
    /// reads it back (`takePendingBeam` lands on the next chord / rest). Only what differs from the default is
    /// written — `<visible>0</visible>` for a hidden beam, then the beam's `<StemDirection>` (`TWrite::write(const
    /// Beam*)`) — and nothing at all for a visible beam left to the layout, as `<Stem>` does.
    ///
    /// Skipped when a preserved `<Beam>` already sits immediately before this chord: that node came from the
    /// source and is written with its `<visible>` and `<StemDirection>` made to say this chord's values
    /// (`patchingPreservedBeam`), so synthesizing a second one would write the tags twice. This is the voice-stream
    /// form of the rule that the encoder's own output wins over preserved markup of the same name (spec §3.5.1) —
    /// here the encoder's values are written into the preserved node, which got there first.
    private func emitBeamIfNeeded(
        element: VoiceElement,
        index: Int,
        state: inout EncodeState,
        options: MSCXEncoderOptions,
    ) {
        guard case let .chord(chord) = element, !chord.beamVisible || chord.beamStemDirection != nil else { return }
        if options.emitPreservedMarkup, index > elements.startIndex,
           case let .preserved(markup) = elements[index - 1], markup.name == "Beam"
        {
            return
        }
        var children: [XMLTreeNode] = []
        if !chord.beamVisible { children.append(XMLTreeNode(name: "visible", text: "0")) }
        if let direction = chord.beamStemDirection {
            children.append(XMLTreeNode(name: "StemDirection", text: direction.mscxValue))
        }
        state.children.append(XMLTreeNode(name: "Beam", children: children))
    }

    func emitElement(
        element: VoiceElement,
        index: Int,
        plan: IterationPlan,
        carryIn: VoiceTieCarry,
        state: inout EncodeState,
        options: MSCXEncoderOptions,
        staffGroup: String,
        voiceIndex: Int,
    ) throws {
        if case .preserved = element, !options.emitPreservedMarkup {
            return
        }
        let voiceBarLength = plan.voiceBarLength
        let effectiveDuration = plan.effectiveDuration
        let isLastChord = if case .chord = element { index == plan.lastChordIndex } else { false }
        // The chord's own position within the measure, read before the
        // cursor advances past it: both halves of the chord-anchored slur
        // bookkeeping — the end markers landing here and the begin sides
        // registering their targets — are measured from it, and so are
        // its graces', which share its tick.
        let chordPosition = state.voiceTotal
        var runEnds = MSCXRunSlurEnds()
        if case let .chord(chord) = element {
            runEnds = chord.runSlurEnds()
            emitGraceChords(
                of: chord,
                at: chordPosition,
                runEnds: runEnds,
                isLastChord: isLastChord,
                voiceBarLength: voiceBarLength,
                carryIn: carryIn,
                state: &state,
                options: options,
            )
        }
        emitBeamIfNeeded(
            element: element, index: index, state: &state, options: options,
        )
        let slurEndMarkers = state.claimSlurEndMarkers(
            forChordRest: element, at: chordPosition,
        ) + runEnds.onChord
        try state.children.append(encode(
            element: patchingPreservedBeam(element, at: index),
            eid: elements.eid(at: index),
            activeTuplets: state.stack,
            previousChordDuration: state.previousChordDuration,
            isFirstChordOfVoice: !state.seenChordInVoice,
            isLastChordOfVoice: isLastChord,
            prevVoiceTotal: carryIn.prevVoiceTotal,
            voiceBarLength: voiceBarLength,
            effectiveDuration: effectiveDuration,
            previousChordNotes: state.previousChordNotes,
            forwardTiePartnerNotes: plan.forwardTiePartnerNotes[index],
            previousChordTrailingBendGrace: state.previousChordTrailingBendGrace,
            slurEndMarkers: slurEndMarkers,
            crossVoiceTieEndpoints: plan.crossVoiceTieEndpoints[index] ?? [:],
            isHeaderClef: index == plan.headerClefIndex,
            options: options,
            staffGroup: staffGroup,
            voiceIndex: voiceIndex,
        ))
        advanceWriteCursor(
            past: element,
            chordPosition: chordPosition,
            effectiveDuration: effectiveDuration,
            state: &state,
        )
    }

    /// Move the write cursor past the element just emitted, and record
    /// the per-chord bookkeeping the cross-measure tie offsets need.
    ///
    /// Chords and rests advance it by their resolved duration;
    /// `.locationShift` advances it by the jog's delta. That second
    /// case is not optional bookkeeping: the reader keeps ONE tick and
    /// a `<location>` moves it (`ReadContext::setLocation`), so a
    /// `voiceTotal` that only summed durations would describe a tick
    /// the file is not positioned at, and the system-element
    /// interleave — plus `flushRemainingSystemElements`' deltas —
    /// would measure a lifted mark's `<location>` from the wrong
    /// place.
    private func advanceWriteCursor(
        past element: VoiceElement,
        chordPosition: Fraction,
        effectiveDuration: Fraction,
        state: inout EncodeState,
    ) {
        // Fraction defines `+` but no `+=`; rewriting the accumulations
        // below as shorthand would not compile.
        if case let .locationShift(delta) = element {
            // swiftlint:disable:next shorthand_operator
            state.voiceTotal = state.voiceTotal + delta
            return
        }
        guard case let .chord(chord) = element else { return }
        // Register the end targets of the begin sides this chord/rest
        // carries, so a later chord in this voice can claim them.
        state.pendingSlurEnds.append(
            contentsOf: chord.pendingSlurEnds(at: chordPosition),
        )
        // Resolve `.measure` so `asFraction` cannot trap when
        // accumulating the voice total / previous-chord duration
        // for cross-measure tie offsets.
        let chordFrac = chord.duration
            .resolved(in: effectiveDuration)
            .asFraction
        state.previousChordDuration = chordFrac
        state.previousChordNotes = chord.notes
        state.previousChordTrailingBendGrace = chord.mscxTrailingAfterGraceBendIndex
        state.seenChordInVoice = true
        // swiftlint:disable:next shorthand_operator
        state.voiceTotal = state.voiceTotal + chordFrac
    }

    private func encode(
        element: VoiceElement,
        eid: EID,
        activeTuplets: [TupletSpan],
        previousChordDuration: Fraction?,
        isFirstChordOfVoice: Bool,
        isLastChordOfVoice: Bool,
        prevVoiceTotal: Fraction?,
        voiceBarLength: Fraction,
        effectiveDuration: Fraction,
        previousChordNotes: ChordNotes? = nil,
        forwardTiePartnerNotes: ChordNotes? = nil,
        previousChordTrailingBendGrace: Int? = nil,
        slurEndMarkers: [XMLTreeNode] = [],
        crossVoiceTieEndpoints: [Int: MSCXCrossVoiceTieEndpoints.Ends] = [:],
        isHeaderClef: Bool = false,
        options: MSCXEncoderOptions = .init(),
        staffGroup: String = "pitched",
        voiceIndex: Int = 0,
    ) throws -> XMLTreeNode {
        switch element {
        case let .chord(chord):
            return try encodeChord(
                chord: chord,
                eid: eid,
                activeTuplets: activeTuplets,
                previousChordDuration: previousChordDuration,
                isFirstChordOfVoice: isFirstChordOfVoice,
                isLastChordOfVoice: isLastChordOfVoice,
                prevVoiceTotal: prevVoiceTotal,
                voiceBarLength: voiceBarLength,
                effectiveDuration: effectiveDuration,
                previousChordNotes: previousChordNotes,
                forwardTiePartnerNotes: forwardTiePartnerNotes,
                previousChordTrailingBendGrace: previousChordTrailingBendGrace,
                slurEndMarkers: slurEndMarkers,
                crossVoiceTieEndpoints: crossVoiceTieEndpoints,
                options: options,
                staffGroup: staffGroup,
                voiceIndex: voiceIndex,
            )
        case let .keySignature(key): return key.encode(eid: eid, options: options)
        case let .timeSignature(time): return time.encode(eid: eid, options: options)
        case let .clef(clef): return clef.encode(eid: eid, isHeader: isHeaderClef, options: options)
        case let .dynamic(dynamic): return dynamic.encode(eid: eid, options: options)
        case let .barLine(barLine): return barLine.encode(eid: eid, options: options)
        case let .harmony(harmony): return harmony.encode(eid: eid, options: options)
        case let .sticking(sticking): return sticking.encode(eid: eid, options: options)
        case let .expression(expression): return expression.encode(eid: eid, options: options)
        case let .capo(capo): return capo.encode(eid: eid, options: options)
        case let .stringTunings(tunings): return tunings.encode(eid: eid, options: options)
        case let .ambitus(ambitus): return ambitus.encode(eid: eid, options: options)
        case let .figuredBass(figuredBass): return figuredBass.encode(eid: eid, options: options)
        case let .symbol(symbol): return symbol.encode(eid: eid, options: options)
        case let .fretDiagram(diagram): return diagram.encode(eid: eid, options: options)
        case let .preserved(markup):
            return XMLTreeNode(preserved: markup)
        case let .measureRepeat(measureRepeat):
            return measureRepeat.encode(eid: eid, options: options, in: effectiveDuration)
        case let .fermata(fermata):
            return fermata.encode(eid: eid, options: options)
        case let .breath(breath):
            return breath.encode(eid: eid, options: options)
        case let .locationShift(delta):
            // Inverse of the inline `<location>` decode: the
            // voice-level cursor shift is `<location><fractions>N/D
            // </fractions></location>`. Negative numerators jog
            // backwards so the next non-temporal element attaches at
            // a sub-chord tick offset.
            return XMLTreeNode(
                name: "location",
                children: [XMLTreeNode(
                    name: "fractions",
                    text: "\(delta.numerator)/\(delta.denominator)",
                )],
            )
        // No `eid` here — see `Spanner.encode`'s doc comment for why the
        // voice-level `<Spanner>` carrier was reverted to `.invalid`.
        case let .spanner(spanner): return spanner.encode(options: options)
        }
    }
}
