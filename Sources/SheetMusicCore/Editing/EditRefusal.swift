import SheetMusicFoundation

/// Why the editing engine refused an edit: the structured payload of
/// `SheetMusicError.invalidEdit`, and the value behind
/// `ScoreEditSession.lastRefusal`. Apps switch over `reason` to produce
/// their own localized copy; bridges surface `code` + `developerDescription`.
public struct EditRefusal: Sendable, Hashable {
    /// The command or entry point that refused, as a type/function name:
    /// `"DeleteVoiceElement"`, `"undo"`, `"writeNote"`. An identifier for
    /// logs and triage, never prose.
    public let operation: String
    public let reason: Reason

    public init(operation: String, reason: Reason) {
        self.operation = operation
        self.reason = reason
    }

    /// What kind of element a command needed at its target.
    public enum ExpectedKind: String, Sendable {
        case chord
        case rest
        case chordOrRest
        case timed
        case tuplet
        case clef
        /// An element that carries `ElementProperties`, and so has a `<visible>` flag to write. Every
        /// `VoiceElement` case except `.measureRepeat` and `.locationShift`.
        case engravable
        case spanner
    }

    public enum Reason: Sendable, Hashable {
        case targetNotFound(VoiceElementID)
        case noteNotFound(NoteID)
        case staffNotFound(StaffAddress)
        case wrongElementKind(at: VoiceElementID, expected: ExpectedKind)
        case insufficientRoom(neededTicks: Int, availableTicks: Int)
        case blockedByUntimedElement(at: VoiceElementID)
        case insideTuplet(at: VoiceElementID)
        case indivisibleTuplet(targetTicks: Int, actualNotes: Int)
        case invalidTupletRatio(actualNotes: Int, normalNotes: Int)
        case tupletOverlap(rangeStart: Int, rangeEnd: Int, tupletStart: Int, tupletEnd: Int)
        case duplicatePitch(Int)
        case emptyPayload
        /// A clipboard payload could not be read back into a score at all — `PasteRange` was handed bytes that
        /// are not the document this package writes. A pasteboard can hold anything, so this is ordinary input
        /// rather than a bug. It deliberately carries NO score address: nothing about the score being pasted
        /// into is wrong, and naming a slot in it would point a host's copy at the innocent party.
        case unreadablePayload
        /// `PasteRange` was asked to plan or apply, but the `ScoreEditSession` it ran through carries no
        /// `payloadReader` — the default every session is constructed with, which refuses rather than guess at a
        /// format it cannot read. Distinct from `.unreadablePayload` on purpose: that reason means the bytes were
        /// looked at and rejected, so a host reads it as "bad clipboard contents"; this one means the bytes were
        /// never looked at at all, so a host reads it as "wire up `MSCXParser.parse` at the seam that links
        /// `SheetMusicMSCX`" — sending it to its own wiring rather than to the clipboard.
        case noPayloadReader
        case nothingToUndo
        case nothingToRedo
        case compositeTooDeep(limit: Int)
        case nothingToApply
        /// A score must keep at least one measure; `DeleteMeasure` refuses when it would remove the last one.
        case cannotDeleteOnlyMeasure
        /// A score must keep at least one part; `RemovePart` refuses when it would remove the last one. Distinct
        /// from `.targetNotFound` on purpose: a host showing "no such part" when the user tried to delete their
        /// only instrument is telling them something untrue.
        case cannotRemoveLastPart
        /// A score's OPENING key signature is the score's key, not a change to it; `RemoveKeySignature` refuses at
        /// measure 0. Distinct from `.targetNotFound` for the same reason `.cannotRemoveLastPart` is: there IS a
        /// signature there, and a host saying otherwise would be telling the user something untrue. The way to
        /// change what bar 1 declares is `.setKeySignature`, which has no "remove" to refuse.
        case cannotRemoveInitialSignature
        /// Re-barring a region at a new meter would put a new barline inside a tuplet. A tuplet is an
        /// indivisible rhythmic unit — its members' lengths are the tuplet's to decide — so the region is
        /// refused rather than re-spelled into something no engraver would write. `measureIndex` names the
        /// PRE-EDIT bar the tuplet lives in, so a host can point at it.
        case rebarWouldSplitTuplet(measureIndex: Int)
        /// Re-barring a region at a new meter would move a barline marker — a repeat sign, a `Marker` /
        /// `Jump`, or a special barline — off the barline it marks. Such a marker only means anything ON a
        /// barline, so the region is refused rather than have it silently slide. `measureIndex` names the
        /// PRE-EDIT bar carrying the marker.
        case rebarWouldDisplaceBarlineMarker(measureIndex: Int)
        /// The numbers given for a meter do not name a signature that can be written at all — the numerator is
        /// outside `1...63` (MuseScore's own ceiling) or the denominator is not one of `1, 2, 4, 8, 16, 32`, the
        /// powers of two a note duration exists for. `SetTimeSignature` refuses rather than re-bar a region at a
        /// length nothing can engrave. A host's picker never produces these; a command built directly can.
        case invalidTimeSignatureValue(numerator: Int, denominator: Int)
        /// A meter was paired with a symbol that does not stand for it — a C over bars that are not four
        /// quarters long, a ¢ over bars that are not two halves. The numbers are writable and the symbol is
        /// real; it is the PAIR that means nothing, so `SetTimeSignature` refuses rather than engrave a
        /// signature whose glyph contradicts the bar length it declares. `TimeSignatureSymbol.conventionalMeter`
        /// is the pairing each symbol expects. A score read from a file keeps such a pair — the parser preserves
        /// what it was given; this refusal is only about WRITING one.
        case timeSignatureSymbolMismatch(
            symbol: TimeSignatureSymbol, numerator: Int, denominator: Int,
        )
        /// A rehearsal mark whose text is empty (or whitespace only) is not a mark — it would engrave as a bare
        /// frame with nothing in it. `SetRehearsalMark` refuses rather than write one. A host's sheet disables its
        /// confirm button on an empty field, so this is what a command built directly answers, the same role
        /// `.invalidTimeSignatureValue` plays for `SetTimeSignature`.
        case emptyRehearsalMarkText
        /// `CreateVoice` was asked for a voice the measure already has. Distinct from `.targetNotFound` for the
        /// reason `.cannotRemoveLastPart` is: the voice IS there, and a host saying otherwise would be telling
        /// the user something untrue — the caller should be writing into it rather than creating it.
        case voiceAlreadyExists(staff: StaffAddress, measureIndex: Int, voiceIndex: Int)
        /// A repeat that plays fewer than twice is not a repeat; `SetRepeatBarLines` refuses an `endRepeatCount`
        /// below 2 rather than write a barline the layout would engrave but that means nothing.
        case invalidRepeatCount(Int)
        /// `SetMeasureRepeat` was asked for a span that is not a measure repeat MuseScore can write: a length
        /// other than 1, 2 or 4 bars, or one of those lengths running off the end of the score. Distinct from
        /// `.targetNotFound` because the measure the caller named DOES exist — it is the group that does not fit.
        case invalidMeasureRepeatSpan(numMeasures: Int)
        /// A member of the span `SetMeasureRepeat` was asked to turn into a measure repeat cannot take one: it
        /// already belongs to a repeat group, has no voice at all, or carries an upper voice holding something other
        /// than notes and rests. The sign replaces the bar's notes and rests in every voice, but a measure repeat is
        /// one voice, so an annotation in an upper voice would have nowhere to go; `measureIndex` names the bar.
        case measureRepeatSpanNotEmpty(measureIndex: Int)
        /// `MoveToVoice` was given a destination that is not another voice of the SAME bar of the same staff —
        /// a different measure, a different staff, or the voice the element is already in. Moving to a voice is
        /// a vertical move at a fixed tick; anything else is a different edit (a paste, or a staff change).
        case voiceMismatch(from: VoiceRef, to: VoiceRef)
        /// The destination voice has no free span for `MoveToVoice` to drop the chord into: something in the
        /// span is not a rest it may split and overwrite — a sounding note, or a rest inside a tuplet whose
        /// length is the tuplet's to decide — or the voice simply ENDS before the span, a legal shape a partly
        /// filled voice has. Refused rather than overwritten, since the span's contents would otherwise be
        /// destroyed to make room, and rather than written short, which would drop the moved chord entirely.
        case destinationNotFree(VoiceElementID)
        /// `TransposeRange` was asked for more than two octaves in one step. MuseScore's transpose dialog stops
        /// there too; anything wider is two edits, and a relayed payload is data this must bound.
        case invalidTransposition(semitones: Int)
        /// `SetPartTransposition` named a part with no pitch to move: a drum kit, or a part whose every staff is
        /// percussion (`Part.isTransposable`).
        case partNotTransposable(partIndex: Int)
        /// `SetPartTransposition` was given a semitone count outside `Instrument.transposeChromaticRange` or a step
        /// count outside `Instrument.transposeDiatonicRange`; a relayed payload is data this must bound.
        case partTranspositionOutOfRange(diatonic: Int, chromatic: Int)
        /// `TransposeScore` found a chord it could not move: one of its notes (a grace note counts) would land
        /// outside MIDI 0…127. The whole move is refused rather than written with that chord left behind, because
        /// a whole-score transposition changes bars nobody is looking at — `TransposeRange` makes the opposite
        /// call for the opposite reason, its target being the handful of bars on screen.
        case transpositionOutOfRange(at: VoiceElementID, semitones: Int)
        /// `AddIntervalToSelection` was asked for an interval MuseScore's Alt+1…9 does not name: `|steps|` must be
        /// 1 (unison) … 9 (ninth).
        case invalidInterval(steps: Int)
        /// A staff or system text whose text is empty (or whitespace only) is not a mark — it would engrave as
        /// nothing. `SetStaffText` refuses rather than write one, the rule `.emptyRehearsalMarkText` states for
        /// a rehearsal mark, under its own name so a host's copy can say which field was empty.
        case emptyStaffText
        /// A chord symbol whose text is empty (or whitespace only) is not a symbol — it would engrave as nothing.
        /// `SetChordSymbol` refuses rather than write one; removing a symbol is spelled `name: nil`. The rule
        /// `.emptyStaffText` states for staff text, under its own name so a host's copy can say which field was
        /// empty.
        case emptyChordSymbol
        /// A negative verse cannot address a lyric row: verse numbers are zero-based array indices.
        /// `SetLyric` refuses rather than let an invalid index reach the chord's lyrics array, under its own name
        /// so a host can distinguish a bad verse selector from a missing chord.
        case invalidVerse(Int)
        /// Moving a syllable never swaps with or displaces a nonempty destination row.
        case occupiedLyricVerse(Int)
        /// A lyric whose text is empty (or whitespace only) is not a syllable — it would engrave as nothing.
        /// `SetLyric` refuses rather than write one; removing a syllable is spelled `lyric: nil`. The refusal has
        /// its own name so a host's copy can identify the lyric field rather than report generic empty input.
        case emptyLyricText
        /// A notation payload whose partner is named by ADJACENCY has no partner to name. `SetTremolo` with
        /// `.between` needs the next timed element of the voice to be a chord — a rest, a bar line or the end of
        /// the measure leaves the pair half-written, and a `.between` with no follower decodes back as no tremolo
        /// (`MSCXDecoder+Voice.resolveTremoloPairs`). `SetGlissando` needs any later sounding chord in the voice,
        /// since its destination is implicit. `at` names the element the write was asked for, not the missing one.
        case noNextChord(at: VoiceElementID)
        /// `SetArpeggio` was asked to spread a chord that holds fewer than two notes. An arpeggio distributes a
        /// chord's notes in time; on a single note it engraves a wiggle with nothing to distribute, which is why
        /// MuseScore's palette refuses it too. Clearing an arpeggio is NOT refused — a chord that lost a note
        /// while carrying one must stay editable.
        case chordTooSmall(at: VoiceElementID, noteCount: Int)
        /// `SetDots` was asked for a dot count this slot cannot be spelled with: its duration decomposes into no
        /// (base, dots) pair — a `.measure` rest, or an irregular `.fraction` such as a tuplet-scaled member —
        /// or the count itself is outside the 0…3 this package writes. Distinct from `.wrongElementKind`, which
        /// is about the element's KIND: the element here is a perfectly good chord or rest whose LENGTH has no
        /// dotted spelling.
        case notDottable(at: VoiceElementID)
        /// `SetBeamVisible` was asked to HIDE (`visible == false`) a chord that belongs to no beam group — a
        /// quarter, a lone eighth, the only chord between two rests. The beam flag is read from a group's leading
        /// chord and from nowhere else, so writing `false` here would change nothing on screen and put a `<Beam>`
        /// in front of an unbeamable note in the saved file. Distinct from `.wrongElementKind`: the element IS a
        /// chord. Gates the write only — SHOWING (`visible == true`) an ungrouped chord is never refused, so a flag
        /// orphaned by a group dissolving out from under it stays clearable.
        case notBeamed(at: VoiceElementID)
        /// `SetStemDirection` was pointed at a chord whose beam is drawn across two staves — its members' effective
        /// staff moves differ (`Part.effectiveStaffMove`). The layout draws such a beam's stems from the staff each
        /// chord sits on and ignores any set direction (`LayoutEngine.crossStaffBeamStems`), and what MuseScore
        /// changes there instead — the beam's cross-staff move — is not modelled, so a write would change nothing on
        /// the page. `Beam::setDirection` skips such a beam too (`m_cross`). Distinct from `.wrongElementKind`: the
        /// element IS a chord.
        case crossStaffBeam(at: VoiceElementID)
        /// A spanner of this kind already begins at this position. Spec §3.2 makes "already there" a refusal
        /// rather than a `.nothingToApply`, which is what makes each `set…Spanner` intent idempotent in the
        /// restating sense without the planner having to compare payloads it cannot fully see.
        case duplicateSpanner(at: VoiceElementID, kind: Spanner.Kind)
        /// `RemoveSpanner` found no spanner of the kind it was asked for: a chord with no slur in
        /// `Chord.spanners`, or a `.spanner` element of a different kind. Distinct from `.targetNotFound` for the
        /// reason `.cannotRemoveLastPart` is — the element IS there, it just carries nothing to remove.
        case noSpannerAtLocation(VoiceElementID)
        /// A non-`invalidEdit` error escaped a command: a bug kept visible
        /// rather than crashed on. Constructed only by
        /// `ScoreEditSession.refusal(for:operation:)`; the free text is a
        /// stringified foreign error, not authored prose.
        case unexpected(description: String)
        case noTieBetween(start: NoteID, end: NoteID)
    }

    /// `"<operation>: <derived English>"`.
    public var developerDescription: String {
        "\(operation): \(reasonDescription)"
    }

    private var reasonDescription: String {
        switch reason {
        case let .targetNotFound(location):
            "no element at \(location)"
        case let .noteNotFound(noteID):
            "no note at \(noteID)"
        case let .staffNotFound(address):
            "no staff at \(address)"
        case let .wrongElementKind(location, expected):
            "element at \(location) is not \(expected.description)"
        case let .insufficientRoom(neededTicks, availableTicks):
            "not enough room in the measure (need \(neededTicks), have \(availableTicks))"
        case let .blockedByUntimedElement(location):
            "element at \(location) has no duration"
        case let .insideTuplet(location):
            "element at \(location) is inside a tuplet"
        case let .indivisibleTuplet(targetTicks, actualNotes):
            "cannot divide \(targetTicks) ticks into \(actualNotes) tuplet notes"
        case let .invalidTupletRatio(actualNotes, normalNotes):
            "invalid tuplet ratio \(actualNotes):\(normalNotes)"
        case let .tupletOverlap(rangeStart, rangeEnd, tupletStart, tupletEnd):
            "tuplet range \(tupletStart)..<\(tupletEnd) overlaps \(rangeStart)..<\(rangeEnd)"
        case let .duplicatePitch(pitch):
            "pitch \(pitch) already exists in the chord"
        case .emptyPayload:
            "empty payload"
        case .unreadablePayload:
            "the payload could not be read as a score"
        case .noPayloadReader:
            "no payload reader was supplied"
        case .nothingToUndo:
            "nothing to undo"
        case .nothingToRedo:
            "nothing to redo"
        case let .compositeTooDeep(limit):
            "composite edit exceeded depth limit \(limit)"
        case .nothingToApply:
            "intent resolved to nothing to apply"
        case .cannotDeleteOnlyMeasure:
            "a score must keep at least one measure"
        case .cannotRemoveLastPart:
            "a score must keep at least one part"
        case .cannotRemoveInitialSignature:
            "a score's opening signature cannot be removed"
        case let .rebarWouldSplitTuplet(measureIndex):
            "re-barring would split the tuplet in measure \(measureIndex)"
        case let .rebarWouldDisplaceBarlineMarker(measureIndex):
            "re-barring would displace the barline marker on measure \(measureIndex)"
        case let .invalidTimeSignatureValue(numerator, denominator):
            "unwritable time signature \(numerator)/\(denominator)"
        case let .timeSignatureSymbolMismatch(symbol, numerator, denominator):
            "time signature symbol \(symbol) does not stand for \(numerator)/\(denominator)"
        case .emptyRehearsalMarkText:
            "rehearsal mark text is empty"
        case let .voiceAlreadyExists(staff, measureIndex, voiceIndex):
            "measure \(measureIndex) of \(staff) already has voice \(voiceIndex)"
        case let .invalidRepeatCount(count):
            "a repeat must play at least twice (got \(count))"
        case let .invalidMeasureRepeatSpan(numMeasures):
            "a measure repeat spans 1, 2 or 4 bars that exist (got \(numMeasures))"
        case let .measureRepeatSpanNotEmpty(measureIndex):
            "measure \(measureIndex) cannot take a measure repeat"
        case let .voiceMismatch(from, to):
            "cannot move from \(from) to \(to): the destination must be another voice of the same bar"
        case let .destinationNotFree(location):
            "element at \(location) is in the way of the moved chord"
        case let .invalidTransposition(semitones):
            "a transposition spans at most two octaves (got \(semitones))"
        case let .partNotTransposable(partIndex):
            "part \(partIndex) has no pitch to transpose (a drum kit or an all-percussion part)"
        case let .partTranspositionOutOfRange(diatonic, chromatic):
            "a part's transposition spans at most \(Instrument.transposeChromaticRange.upperBound) semitones and "
                + "\(Instrument.transposeDiatonicRange.upperBound) steps either way (got \(diatonic) steps, "
                + "\(chromatic) semitones)"
        case let .transpositionOutOfRange(location, semitones):
            "moving by \(semitones) semitones would push the chord at \(location) outside MIDI 0…127"
        case let .invalidInterval(steps):
            "an interval is ±1 (unison) … ±9 (ninth) (got \(steps))"
        case .emptyStaffText:
            "staff text is empty"
        case .emptyChordSymbol:
            "chord symbol text is empty"
        case let .occupiedLyricVerse(verse):
            "Lyric verse \(verse) is already occupied."
        case let .invalidVerse(verse):
            "lyric verse must be zero or greater (got \(verse))"
        case .emptyLyricText:
            "lyric text is empty"
        case let .noNextChord(location):
            "no following chord after \(location)"
        case let .chordTooSmall(location, noteCount):
            "chord at \(location) has \(noteCount) note(s); an arpeggio needs at least 2"
        case let .notDottable(location):
            "element at \(location) has no dotted spelling for that dot count"
        case let .notBeamed(location):
            "element at \(location) is not in a beam group"
        case let .crossStaffBeam(location):
            "element at \(location) is in a beam drawn across two staves"
        case let .duplicateSpanner(location, kind):
            "a \(kind.rawValue) spanner already begins at \(location)"
        case let .noSpannerAtLocation(location):
            "no spanner to remove at \(location)"
        case let .unexpected(description):
            "unexpected error: \(description)"
        case let .noTieBetween(start, end):
            "no tie between \(start) and \(end)"
        }
    }
}

extension EditRefusal.ExpectedKind {
    fileprivate var description: String {
        switch self {
        case .chord:
            "a chord"
        case .rest:
            "a rest"
        case .chordOrRest:
            "a chord or rest"
        case .timed:
            "a timed element"
        case .tuplet:
            "a tuplet"
        case .clef:
            "a clef"
        case .engravable:
            "an element that carries visibility"
        case .spanner:
            "a spanner"
        }
    }
}
