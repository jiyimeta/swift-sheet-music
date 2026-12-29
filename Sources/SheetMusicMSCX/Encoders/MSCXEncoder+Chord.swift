import SheetMusicCore
import SheetMusicFoundation
import SheetMusicXMLTools

extension Chord {
    /// Encode as a `<Chord>` (notes-bearing). Caller must guarantee
    /// `notes.isEmpty == false`; voice-level dispatch routes empty
    /// chords through `encodeAsRest()` instead.
    ///
    /// `tieForwardLocation` / `tieBackLocation` describe the
    /// `<Spanner type="Tie"><location>` payload for ties on this
    /// chord. `Voice.encode` decides which form to use based on
    /// whether the partner chord lives in the same measure or
    /// crosses the bar line. A note whose tie actually targets one of
    /// this chord's own graces overrides the corresponding argument
    /// per-note — see `graceBeforeTieBackEndpoints()` and
    /// `graceAfterTieForwardEndpoints()`.
    ///
    /// `bendNeighbourForward` / `bendNeighbourBackward` are the same two
    /// neighbour-chord deltas *unguarded* by any tie: a guitar bend needs them
    /// on chords that carry no tie at all. `previousChordTrailingBendGrace`
    /// completes the backward one when the previous chord's last after-grace
    /// is what a bend ends from — see `Chord.guitarBendBackEndpoint`.
    ///
    /// `slurEndMarkers` are the `<prev>` sides of chord-anchored spanners
    /// that *end* here; the voice walker computes them when it passes the
    /// begin chord (see `MSCXPendingSlurEnd`).
    func encodeAsChord( // swiftlint:disable:this function_body_length
        eid: EID,
        tieForwardLocation: TieLocation? = nil,
        tieBackLocation: TieLocation? = nil,
        tieForwardPartnerNotes: ChordNotes? = nil,
        tieBackPartnerNotes: ChordNotes? = nil,
        bendNeighbourForward: TieLocation? = nil,
        bendNeighbourBackward: TieLocation? = nil,
        previousChordTrailingBendGrace: Int? = nil,
        slurEndMarkers: [XMLTreeNode] = [],
        crossVoiceTieEndpoints: [Int: MSCXCrossVoiceTieEndpoints.Ends] = [:],
        options: MSCXEncoderOptions = .init(),
        staffGroup: String = "pitched",
        voiceIndex: Int = 0,
    ) -> XMLTreeNode {
        var children: [XMLTreeNode] = []
        // `<eid>` is the first child MuseScore itself writes.
        EIDXML.appendIfNeeded(eid, options: options, to: &children)
        let isPercussionV3 =
            options.targetVersion == .v3 && staffGroup == "percussion"
        if isPercussionV3 {
            // MuseScore 3 drum-track chords carry an explicit
            // `<StemDirection>` element ahead of `<durationType>` —
            // the chord's own when it has one, else voice 0 stems up,
            // voice 1+ stems down (DrumStaff convention from MS3
            // `Chord::write`).
            children.append(XMLTreeNode(
                name: "StemDirection",
                text: stemDirection?.mscxValue ?? (voiceIndex == 0 ? "up" : "down"),
            ))
        }
        appendBeamMode(to: &children, options: options)
        let chordCarriesSmall = appendChordLevelSmall(for: notes, to: &children)
        let durationStart = children.count
        appendWrittenDuration(to: &children)
        insertStaffMove(into: &children, from: durationStart)
        children += chordAnchoredSpanners(ending: slurEndMarkers, options: options)
        // Articulations sit between durationType and the first
        // <Lyrics>/<Note>: matches MuseScore's Chord::write ordering
        // and is accepted by both MS3 (3.6.2+) and MS4 readers. C++:
        //   engraving/dom/chord.cpp Chord::write — durationType →
        //   StemDirection → ChordLine / Articulation / Tremolo →
        //   Lyrics → Note.
        children += notationCluster(options: options)
        // Tremolo sits with the ChordLine / Articulation cluster — after articulations and before Lyrics / Note. A
        // two-chord tremolo is written on its first chord alone, as MuseScore 3 and 4 both write it (`Chord::write`
        // skips the second chord); the reader pairs it with the next chord (`Measure::connectTremolo`).
        if let tremolo {
            children.append(tremolo.encodeXML(targetVersion: options.targetVersion))
        }
        // Stem properties (`<Stem><visible>0</visible></Stem>`) sit
        // before Lyrics/Notes, matching MuseScore's `Chord::write`
        // ordering and the position in MS4-authored fixtures. Emitted
        // only when the stem is hidden — the default (visible) omits
        // the tag entirely.
        if !stemVisible {
            children.append(XMLTreeNode(name: "Stem", children: [
                XMLTreeNode(name: "visible", text: "0"),
            ]))
        }
        // `<StemDirection>` follows `<Stem>` and comes before the notes (`TWrite::write(const Chord*)`); only a set
        // one is written, MuseScore's `auto` being its default. A MuseScore 3 drum chord wrote it up front instead.
        if let stemDirection, !isPercussionV3 {
            children.append(XMLTreeNode(name: "StemDirection", text: stemDirection.mscxValue))
        }
        // Lyrics sit between durationType and the first <Note>: this matches MuseScore's serializer (Chord::write) and
        // is what both MS3 and MS4 readers expect.
        children += lyricNodes(options: options)
        children += heldReadingNodes()
        // Per-note overrides for a tie whose partner is one of this
        // chord's own graces rather than the neighbouring real chord
        // the `tieForwardLocation` / `tieBackLocation` arguments were
        // computed against — see `graceBeforeTieBackEndpoints()` and
        // `graceAfterTieForwardEndpoints()`. Both are empty whenever
        // this chord has no grace-tie partner, so a chord without
        // graces (or whose graces carry no matching tie) takes the
        // fallback on every note and this loop's output is unchanged.
        let graceTieBackOverrides = graceBeforeTieBackEndpoints()
        let graceTieForwardOverrides = graceAfterTieForwardEndpoints()
        for (noteIndex, note) in notes.enumerated() {
            children.append(note.encode(
                eid: notes.eid(at: noteIndex),
                // A tie into another voice names its partner there (`MSCXCrossVoiceTieEndpoints`), not in this voice.
                tieForwardEndpoint: crossVoiceTieEndpoints[noteIndex]?.forward
                    ?? graceTieForwardOverrides[noteIndex]
                    ?? tieForwardLocation.map {
                        TieEndpoint($0, notesDelta: notesDelta(
                            forPitch: note.pitch, partner: tieForwardPartnerNotes,
                        ))
                    },
                tieBackEndpoint: crossVoiceTieEndpoints[noteIndex]?.back
                    ?? graceTieBackOverrides[noteIndex]
                    ?? tieBackLocation.map {
                        TieEndpoint($0, notesDelta: notesDelta(
                            forPitch: note.pitch, partner: tieBackPartnerNotes,
                        ))
                    },
                guitarBendForwardEndpoint: guitarBendForwardEndpoint(
                    for: note, neighbourChord: bendNeighbourForward,
                ),
                guitarBendBackEndpoint: guitarBendBackEndpoint(
                    for: note,
                    neighbourChord: bendNeighbourBackward,
                    previousChordTrailingBendGrace: previousChordTrailingBendGrace,
                ),
                glissandoForwardEndpoint: glissandoForwardEndpoint(
                    forNoteAt: noteIndex,
                    neighbourChord: bendNeighbourForward,
                    nextChordNotes: tieForwardPartnerNotes,
                ),
                glissandoBackEndpoints: glissandoBackEndpoints(
                    forNoteAt: noteIndex,
                    neighbourChord: bendNeighbourBackward,
                    previousChordNotes: tieBackPartnerNotes,
                ),
                options: options,
                drumDefaultHead: isPercussionV3 ? "normal" : nil,
                chordLines: chordLines.filter { $0.noteIndex == noteIndex },
                chordCarriesSmall: chordCarriesSmall,
            ))
        }
        appendChordTail(to: &children, options: options)
        return XMLTreeNode(name: "Chord", children: children)
    }

    /// `<durationType>` (and `<dots>`) for the value the chord is drawn as, then — for a chord written doubled, a
    /// two-note tremolo's — the `<duration>` it lasts, as MuseScore writes a chord whose length is not its written
    /// value (`TWrite::writeProperties(const ChordRest*)`). `duration` is already out of any tuplet here
    /// (`encodeChord`), and so is the `<duration>`, as MuseScore's `ticks()` is.
    private func appendWrittenDuration(to children: inout [XMLTreeNode]) {
        guard isWrittenDoubled, duration != .measure, drawnDuration != duration else {
            duration.appendDurationXML(to: &children)
            return
        }
        drawnDuration.appendDurationXML(to: &children)
        let played = duration.asFraction
        children.append(XMLTreeNode(name: "duration", text: "\(played.numerator)/\(played.denominator)"))
    }

    /// Append the modeled arpeggio and chord bracket, element properties, and
    /// preserved markup after the notes, matching MuseScore's Chord child
    /// order. Rest encoding deliberately does not call this helper because a
    /// `<Rest>` cannot carry `<ChordBracket>`.
    private func appendChordTail(
        to children: inout [XMLTreeNode],
        options: MSCXEncoderOptions,
    ) {
        if let arpeggio {
            children.append(arpeggio.encode())
        }
        if let bracket {
            children.append(bracket.encode(options: options))
        }
        children.append(contentsOf: elementProperties.mscxChildren())
        appendPreservedMarkup(preservedMarkup, to: &children, options: options)
        children += elementProperties.mscxTrailingChildren()
    }

    /// The chord-anchored `<Spanner>` pair sides that belong on this
    /// chord/rest, in MuseScore's slot: immediately after the duration block,
    /// ahead of everything `TWrite::write(const Chord*, …)` adds. Its
    /// `writeProperties(const ChordRest*, …)` writes `<dots>` /
    /// `<durationType>` / `<duration>` and then, at its tail, the slur
    /// spanner loop (`rw/write/twrite.cpp:1093`, loop at `:1135`);
    /// articulations, `<Stem>` and the `<Note>`s all follow it. Both vendored
    /// fixtures show the pair right behind `<durationType>`.
    ///
    /// One deliberate divergence: MuseScore writes `<Lyrics>` *before* the
    /// spanner loop, where this encoder writes it after `<Stem>` — the
    /// package's own ordering, which predates slur support and which the
    /// existing byte-parity fixtures pin. A chord that carries both lyrics
    /// and a slur therefore differs from Studio's own byte order (both
    /// readers are order-tolerant here).
    ///
    /// End markers precede begin markers: MuseScore walks
    /// `spannerMap().findOverlapping(…)`, whose interval tree is visited in
    /// start-tick order (`thirdparty/intervaltree/IntervalTree.h`,
    /// `visit_overlapping`), and a slur ending on this chord necessarily
    /// starts earlier than one beginning on it.
    private func chordAnchoredSpanners(
        ending endMarkers: [XMLTreeNode],
        options: MSCXEncoderOptions,
    ) -> [XMLTreeNode] {
        endMarkers + slurBeginMarkers(options: options)
    }

    /// The chord-line / articulation / ornament cluster, in MuseScore's order
    /// (`engraving/dom/chord.cpp Chord::write` — durationType → StemDirection →
    /// ChordLine / Articulation / Tremolo → Lyrics → Note). `<Tremolo>` closes
    /// the cluster but is emitted by the caller, which owns the injected-tremolo
    /// rule for two-chord tremolo.
    ///
    /// Chord-level `<ChordLine>`s lead; the ones bound to a specific note
    /// (`noteIndex != nil`) are written inside that `<Note>` instead. A
    /// `noteIndex` pointing past the note list — possible when `ChordNotes`
    /// deduped a repeated pitch after decode — demotes to the chord-level form
    /// rather than dropping the element.
    ///
    /// Ornaments follow the articulations because MuseScore keeps both in one
    /// `Chord::_articulations` list and writes them in a single pass.
    private func notationCluster(options: MSCXEncoderOptions) -> [XMLTreeNode] {
        var cluster: [XMLTreeNode] = []
        for line in chordLines where !notes.indices.contains(line.noteIndex ?? -1) {
            cluster.append(line.encode(options: options))
        }
        for articulation in articulations {
            cluster.append(articulation.encode(options: options))
        }
        for ornament in ornaments {
            cluster.append(ornament.encode(options: options))
        }
        return cluster
    }

    /// The `<notes>` half of an ordinary chord-to-chord tie's
    /// `<location>`: `Location::note(partner) − Location::note(self)`.
    /// A tie's two notes always share a pitch, so the partner is found
    /// by pitch; both indices are ranks by pitch within their own chord
    /// (`MSCXLocationNoteIndex`). Zero — and so elided — whenever both
    /// chords give that pitch the same rank, which covers every tie
    /// between two single-note chords and every tie between two chords
    /// of the same shape. `nil` partner means the neighbouring chord is
    /// unknown (the encoder has no look-ahead past the next measure),
    /// which falls back to the pre-`<notes>` behaviour.
    private func notesDelta(forPitch pitch: Int, partner: ChordNotes?) -> Int {
        guard let partner, !partner.isEmpty else { return 0 }
        return MSCXLocationNoteIndex.index(ofPitch: pitch, in: partner)
            - MSCXLocationNoteIndex.index(ofPitch: pitch, in: notes)
    }

    /// Encode as a `<Rest>` (notes-empty representation). Traps via
    /// `appendDurationXML`'s precondition if `duration == .measure`;
    /// callers that may carry `.measure` rests must use the
    /// `encodeAsRest(options:in:)` overload that supplies the
    /// effective measure duration.
    ///
    /// A rest carries chord-anchored spanner markers exactly as a chord does:
    /// MuseScore anchors slurs to any `ChordRest` and writes both sides
    /// through the one `TWrite::writeProperties(const ChordRest*, …)`.
    ///
    /// Lyrics too: that writer puts a `ChordRest`'s `<Lyrics>` right after `<durationType>` / `<duration>` and before
    /// the slur loop, and a rest has no notes or articulations to come between, so the rest follows it exactly.
    func encodeAsRest(
        eid: EID,
        slurEndMarkers: [XMLTreeNode] = [],
        options: MSCXEncoderOptions = .init(),
    ) -> XMLTreeNode {
        var children: [XMLTreeNode] = []
        EIDXML.appendIfNeeded(eid, options: options, to: &children)
        appendBeamMode(to: &children, options: options)
        let durationStart = children.count
        duration.appendDurationXML(to: &children)
        insertStaffMove(into: &children, from: durationStart)
        children += lyricNodes(options: options)
        children += chordAnchoredSpanners(ending: slurEndMarkers, options: options)
        children.append(contentsOf: elementProperties.mscxChildren())
        appendPreservedMarkup(preservedMarkup, to: &children, options: options)
        children += elementProperties.mscxTrailingChildren()
        return XMLTreeNode(name: "Rest", children: children)
    }

    /// Encode as a `<Rest>` (notes-empty representation), resolving
    /// `.measure` against the supplied effective measure duration.
    /// Non-`.measure` durations behave identically to the
    /// single-argument overload.
    func encodeAsRest(
        eid: EID,
        slurEndMarkers: [XMLTreeNode] = [],
        options: MSCXEncoderOptions = .init(),
        in measureDuration: Fraction,
    ) -> XMLTreeNode {
        var children: [XMLTreeNode] = []
        EIDXML.appendIfNeeded(eid, options: options, to: &children)
        appendBeamMode(to: &children, options: options)
        let durationStart = children.count
        duration.appendDurationXML(to: &children, in: measureDuration)
        insertStaffMove(into: &children, from: durationStart)
        children += lyricNodes(options: options)
        children += chordAnchoredSpanners(ending: slurEndMarkers, options: options)
        children.append(contentsOf: elementProperties.mscxChildren())
        appendPreservedMarkup(preservedMarkup, to: &children, options: options)
        children += elementProperties.mscxTrailingChildren()
        return XMLTreeNode(name: "Rest", children: children)
    }

    /// `<BeamMode>`, written where `TWrite::writeProperties(const ChordRest*)` writes it — after the item properties,
    /// before `<small>` / `<dots>` / `<durationType>` (`rw/write/twrite.cpp:1098-1104`) — and only off its default: a
    /// chord's is `auto`; a rest's is `no`, and a rest at `auto` beams the same as at `no` (`Groups::actualBeamMode`),
    /// so a rest writes only the modes that beam over it. The 2.x and 3.x outputs name the secondary-beam breaks by
    /// their older tokens (`BeamMode.token(for:)`).
    func appendBeamMode(to children: inout [XMLTreeNode], options: MSCXEncoderOptions) {
        let isDefault = notes.isEmpty ? (beamMode == .none || beamMode == .auto) : beamMode == .auto
        if !isDefault {
            children.append(XMLTreeNode(name: "BeamMode", text: beamMode.token(for: options.targetVersion)))
        }
    }

    /// The `<Lyrics>` a chord or rest writes, one per printed verse. Empty-text placeholders (verse-padding entries
    /// inserted by the decoder when verse N exists without verse N-1) are skipped — emitting them produces stray empty
    /// syllables on screen.
    ///
    /// A syllable of symbols alone (`<text><sym>…</sym></text>`) has empty text too, but it is no placeholder: its
    /// markup still describes that text, so layout draws it (`Lyric.richText`) and its markup is written back
    /// (`Lyric.savesMarkup(options:)`). With preserved markup off it would save as an empty `<text>`, a stray
    /// syllable again, so it is skipped then.
    private func lyricNodes(options: MSCXEncoderOptions) -> [XMLTreeNode] {
        lyrics
            .filter { !$0.text.isEmpty || $0.savesMarkup(options: options) }
            .map { $0.encode(options: options) }
    }
}

extension Arpeggio {
    /// Build the modeled `<Arpeggio>` payload. Default-valued optional
    /// properties stay elided, matching MuseScore's writer.
    func encode() -> XMLTreeNode {
        var children = [
            XMLTreeNode(name: "subtype", text: String(subtype)),
        ]
        if userLen1 != 0 {
            children.append(XMLTreeNode(name: "userLen1", text: formatDouble(userLen1)))
        }
        if timeStretch != 1 {
            children.append(XMLTreeNode(name: "timeStretch", text: formatDouble(timeStretch)))
        }
        children.append(contentsOf: elementProperties.mscxChildren())
        children += elementProperties.mscxTrailingChildren()
        return XMLTreeNode(name: "Arpeggio", children: children)
    }
}

/// Write the whole-chord `<small>1</small>` when every note is small, and
/// report whether it did, so the notes can skip their own copy.
///
/// The single definition of the chord-level / per-note boundary. Both writers
/// of a `<Chord>` element call it — `Chord.encodeAsChord` and
/// `GraceChord.encode` — because a grace is written as a `<Chord>` and read
/// back by `Chord.decode`, so the two must not be able to drift apart.
///
/// `MSCXDecoder+Chord.decodeNotes` is the inverse: it normalizes a chord-level
/// `<small>` down onto every note, which is why the model carries the flag per
/// note and has no chord-level field of its own. A chord only *some* of whose
/// notes are small has no whole-chord form to write and falls through to the
/// per-note tag `Note.encode` emits. See `docs/musescore-model-parity.md` §5.2
/// for what that normalization costs on the way back out.
///
/// The empty guard matters: `allSatisfy` is vacuously true on no notes, which
/// would tag a note-less chord as small.
///
/// Position: `Pid::SMALL` is a `ChordRest` property written after `<BeamMode>`
/// and before `<dots>` / `<durationType>` in both generations —
/// `TWrite::write(const ChordRest*, …)` (`rw/write/twrite.cpp:1105`) and 3.6.2
/// `ChordRest::writeProperties` (`libmscore/chordrest.cpp:167`).
/// `Tests/SheetMusicTests/Resources/own/ornaments.mscx:90` shows the same slot
/// in MuseScore-authored data.
func appendChordLevelSmall(for notes: ChordNotes, to children: inout [XMLTreeNode]) -> Bool {
    let allSmall = !notes.isEmpty && notes.allSatisfy(\.isSmall)
    if allSmall {
        children.append(XMLTreeNode(name: "small", text: "1"))
    }
    return allSmall
}
