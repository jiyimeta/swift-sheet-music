import SheetMusicFoundation

/// Where a copied stream lands: the same material, measured from a new absolute tick, cut at every measure
/// boundary it crosses.
///
/// A chord cut by a boundary becomes a tied chain (each side spelled against its bar's meter by `BarMeter`, tied
/// through), a rest becomes rests spelled the same way. A tuplet survives only when every one of its members lands
/// inside one piece — a bracket cannot span a barline, and the members still sound right without it because their
/// stored durations are sounding ticks. A non-timed element the stream carries (`lengthTicks == 0`) is placed at its
/// own offset, joining the piece that owns that tick — for a breath on a barline, the bar it closes — without consuming
/// any of the bar's budget.
enum RangeCopyPlacement {
    struct Piece {
        let measureIndex: Int
        let startTickInMeasure: Int
        let elements: [VoiceElement]
        /// Index ranges into `elements` that a carried tuplet covers, with the source tuplet's ratio and appearance.
        let tuplets: [(range: ClosedRange<Int>, normalNotes: Int, actualNotes: Int, appearance: TupletAppearance)]
    }

    /// Where a tuplet member landed, so a tuplet split across pieces (never carried) can be told apart from one
    /// that stayed together.
    private struct TupletMember {
        let measureIndex: Int
        let elementIndex: Int
    }

    /// The pieces under construction, one destination measure at a time.
    ///
    /// Ticks only ever advance, so a stream never returns to a measure it has left: `open(measure:at:)` on a
    /// different measure therefore closes the one before it, and a given measure index owns at most one `Piece`.
    private struct Accumulator {
        private(set) var pieces: [Piece] = []
        /// The current piece's elements. Readable so a caller can name the slice it just appended.
        private(set) var elements: [VoiceElement] = []
        private var measureIndex: Int?
        private var startTickInMeasure = 0

        /// Starts the piece for `measure` — whose first element sits at `tick` within it — or continues the one
        /// already open there.
        mutating func open(measure: Int, at tick: Int) {
            guard measureIndex != measure else { return }
            flush()
            measureIndex = measure
            startTickInMeasure = tick
        }

        mutating func append(_ element: VoiceElement) {
            elements.append(element)
        }

        mutating func append(contentsOf newElements: [VoiceElement]) {
            elements.append(contentsOf: newElements)
        }

        mutating func flush() {
            guard let measure = measureIndex, !elements.isEmpty else { return }
            pieces.append(Piece(
                measureIndex: measure, startTickInMeasure: startTickInMeasure, elements: elements, tuplets: [],
            ))
            elements = []
            measureIndex = nil
        }
    }

    /// Places every element of `stream` at `destinationTick + (its absoluteTick - sourceStartTick)`, cutting
    /// only what overhangs a destination barline.
    /// Returns `nil` when the destination runs past `geometry.totalTicks` — the caller appends bars and retries.
    ///
    /// Whatever has to be re-spelled is spelled against the destination bar's meter, read from `staff` (the
    /// destination staff, appended bars included); without one every bar reads as 4/4.
    static func pieces(
        of stream: RangeCopySource.Stream, at destinationTick: Int, sourceStartTick: Int,
        geometry: RangeCopyGeometry, division: Int, staff: Staff? = nil,
    ) -> [Piece]? {
        func bar(_ measure: Int) -> BarMeter {
            let barTicks = geometry.measureLength(measure)
            guard let staff else {
                return BarMeter(numerator: 4, denominator: 4, barTicks: barTicks, isPickup: false, division: division)
            }
            return BarMeter(staff: staff, measureIndex: measure, barTicks: barTicks, division: division)
        }
        var accumulator = Accumulator()
        // Where each source tuplet's members ended up, keyed by its index into `stream.tuplets`.
        var tupletMembers: [Int: [TupletMember]] = [:]

        for (absoluteTick, lengthTicks, element) in breakingCutTremoloPairs(stream.elements, division: division) {
            guard case let .chord(chord) = element else {
                // A non-timed element the copy carries — a clef, a dynamic, a chord symbol. It is placed at its
                // own offset and nothing else: it has no extent, so the cut path below would have nothing to
                // cut, and it must not move the cursor, or whatever shares its tick would land a beat late.
                let landing = destinationTick + (absoluteTick - sourceStartTick)
                // A breath on a barline closes the bar before it (`RangeCopyGeometry.position(closingAt:)`) rather
                // than opening the next — and on the staff's last barline it needs no bar appended after it.
                let closesItsBar = if case .breath = element { true } else { false }
                let found = closesItsBar
                    ? geometry.position(closingAt: landing)
                    : geometry.position(atAbsolute: landing)
                guard let position = found else { return nil }
                accumulator.open(measure: position.measure, at: position.tick)
                accumulator.append(element)
                continue
            }
            var cursor = destinationTick + (absoluteTick - sourceStartTick)
            var remaining = lengthTicks // resolved against the SOURCE bar by RangeCopySource
            var isFirstPart = true
            while remaining > 0 {
                guard let position = geometry.position(atAbsolute: cursor) else { return nil }
                let measureEnd = geometry.measureStarts[position.measure] + geometry.measureLength(position.measure)
                let partTicks = min(remaining, measureEnd - cursor)
                let isLastPart = partTicks == remaining
                accumulator.open(measure: position.measure, at: position.tick)
                let startIndex = accumulator.elements.count
                if isFirstPart, isLastPart {
                    accumulator.append(contentsOf: destinationSpelling(
                        of: chord, at: position, length: partTicks, geometry: geometry, division: division,
                        bar: bar(position.measure),
                    ))
                } else {
                    accumulator.append(contentsOf: cutPieces(
                        of: chord, ticks: partTicks, rtickStart: position.tick, bar: bar(position.measure),
                        isHead: isFirstPart, endsElement: isLastPart,
                    ))
                }
                record(
                    &tupletMembers, of: stream, coveringSourceTick: absoluteTick,
                    measure: position.measure, elementIndices: startIndex ..< accumulator.elements.count,
                )
                cursor += partTicks
                remaining -= partTicks
                isFirstPart = false
            }
        }
        accumulator.flush()
        var result = accumulator.pieces
        attachTuplets(tupletMembers, of: stream, to: &result)
        return result.isEmpty ? nil : result
    }

    /// Files `elementIndices` — the slots one source element just filled in the piece for `measure` — under every
    /// source tuplet whose tick span covers that element's own onset.
    private static func record(
        _ tupletMembers: inout [Int: [TupletMember]], of stream: RangeCopySource.Stream,
        coveringSourceTick absoluteTick: Int, measure: Int, elementIndices: Range<Int>,
    ) {
        for (tupletIndex, tuplet) in stream.tuplets.enumerated()
            where tuplet.startTick <= absoluteTick && absoluteTick < tuplet.endTick
        {
            tupletMembers[tupletIndex, default: []].append(
                contentsOf: elementIndices.map { TupletMember(measureIndex: measure, elementIndex: $0) },
            )
        }
    }

    /// How an element that fits its destination bar whole is spelled there.
    ///
    /// A stored duration travels verbatim — decomposing it would un-dot a dotted note and shred a tuplet member
    /// — but only while it still describes the whole element. Two things make that untrue. `.measure` is not a
    /// length: it is a reference to whichever bar the element sits in, resolved anew wherever it is read.
    /// Written verbatim into a bar of a different length it silently becomes that bar's length instead of the
    /// source's, so it is expanded here to the source's real ticks (`length`, which `RangeCopySource` already
    /// resolved against the SOURCE bar) and re-spelled against the destination. And `RangeCopySource` clamps
    /// `length` when the element's onset was inside the range but it sounded past the range's own end — a
    /// truncated element no longer has its stored duration either, so it takes the same re-spelling as
    /// `.measure` rather than traveling with a duration that describes more than the `length` it was given.
    ///
    /// It goes back to `.measure` only where the destination agrees — a rest starting at tick 0 and exactly
    /// filling the bar — which is the spelling `DeleteRange`'s collapse produces and the MSCX encoder expects,
    /// whatever the meter. Anything else is spelled against the destination bar's meter (`BarMeter`).
    private static func destinationSpelling(
        of chord: Chord, at position: ScoreTickPosition, length: Int, geometry: RangeCopyGeometry, division: Int,
        bar: BarMeter,
    ) -> [VoiceElement] {
        let fillsBar = position.tick == 0 && length == geometry.measureLength(position.measure)
        if chord.notes.isEmpty, fillsBar { return [.rest(duration: .measure)] }
        // `NoteDuration.ticks(division:)` traps on `.measure`, so it is checked first; every other case is safe
        // to resolve directly since it carries its own fixed tick count.
        let matchesStored: Bool
        if case .measure = chord.duration {
            matchesStored = false
        } else {
            matchesStored = chord.duration.ticks(division: division) == length
        }
        guard !matchesStored else { return [.chord(chord)] }
        return cutPieces(
            of: chord, ticks: length, rtickStart: position.tick, bar: bar, isHead: true, endsElement: true,
        )
    }

    /// `elements` with no two-note tremolo left on a pair the range's end cuts. MuseScore takes it off the note before
    /// a shortened one, so that no pair has two lengths (`read460.cpp:606-625`), and refuses to copy a pair cut in its
    /// first note (`checkEndForPartialCopy`, `dom/select.cpp:1434`) — that note lands here with no partner. Both are
    /// then written as long as they last (`Chord.isWrittenDoubled`).
    private static func breakingCutTremoloPairs(
        _ elements: [RangeCopySource.CopiedElement], division: Int,
    ) -> [RangeCopySource.CopiedElement] {
        func unpair(_ chord: inout Chord) {
            chord.tremolo = nil
            chord.isWrittenDoubled = false
        }
        var result = elements
        var before: Int?
        for (index, entry) in elements.enumerated() {
            guard case var .chord(chord) = entry.element else { continue }
            defer { before = index }
            // A `.measure` length is the bar's own, and no chord of that length is half of a pair.
            if case .measure = chord.duration { continue }
            guard !chord.notes.isEmpty, chord.duration.ticks(division: division) > entry.lengthTicks else { continue }
            if chord.tremolo?.span == .between { unpair(&chord) }
            if let before, case var .chord(first) = result[before].element, first.tremolo?.span == .between {
                unpair(&first)
                result[before].element = .chord(first)
                chord.isWrittenDoubled = false
            }
            result[index].element = .chord(chord)
        }
        return result
    }

    /// `chord` re-spelled as `ticks` worth of material starting at `rtickStart` within the destination measure:
    /// the part of an overhanging element that lies in one bar, or a whole element whose stored duration no longer
    /// says how long it is. `isHead` marks the call that carries the source chord's own onset; `endsElement`
    /// marks the call that reaches the far end of the whole (possibly multi-piece) element. Every piece besides
    /// the true head ties back to what came before it, and every piece besides the true tail ties forward to
    /// more material.
    ///
    /// The head is the source chord with another duration, so it keeps everything on it — a shortened copy is the
    /// same `Chord` in MuseScore too (`read460.cpp:602-633`). What follows it keeps the notes and a single-chord
    /// tremolo, and nothing else (`Score::pasteChordRest`, `dom/paste.cpp:163-206`; `Chord::removeMarkings(true)`,
    /// `dom/chord.cpp:2045`).
    private static func cutPieces(
        of chord: Chord, ticks: Int, rtickStart: Int, bar: BarMeter, isHead: Bool, endsElement: Bool,
    ) -> [VoiceElement] {
        guard !chord.notes.isEmpty else {
            return bar.rests(forTicks: ticks, at: rtickStart)
        }
        let durations = bar.durations(forTicks: ticks, at: rtickStart, isRest: false)
        guard !durations.isEmpty else { return [] }

        var pieces: [VoiceElement] = []
        if isHead {
            var head = chord
            head.duration = durations[0]
            let isWhole = endsElement && durations.count == 1
            pieces.append(isWhole ? .chord(head) : settingTie(.chord(head), forward: 1))
        }
        pieces += DurationChangeAlgorithm.makeChordChain(
            from: chord, durations: Array(isHead ? durations.dropFirst() : durations[...]),
            onsetOwnership: .allContinuation,
        ).map { piece in
            // `makeChordChain` takes its first piece for the onset, which here it never is.
            transforming(piece) {
                $0.arpeggio = nil
                $0.bracket = nil
                $0.lyrics = []
                $0.heldReadings = [:]
                $0.tremolo = chord.tremolo?.span == .single ? chord.tremolo : nil
            }
        }

        // Every piece but the true head of the element is a continuation, so it always ties back to what came
        // before it — `makeChordChain` only knows about ITS OWN slice and clears `tieBack` on its own first piece.
        let firstContinuationIndex = isHead ? 1 : 0
        if pieces.indices.contains(firstContinuationIndex) {
            pieces[firstContinuationIndex] = DurationChangeAlgorithm.clearingAccidentals(
                settingTie(pieces[firstContinuationIndex], back: 1),
            )
        }
        // The last piece produced here ties forward to more material unless this call reaches the true end.
        if !endsElement, let lastIndex = pieces.indices.last {
            pieces[lastIndex] = settingTie(pieces[lastIndex], forward: 1)
        }
        return pieces
    }

    /// Sets `tieBack` and/or `tieForward` to `back`/`forward` on every note of a chord element. A `nil` argument
    /// leaves that side of the tie as the element already has it.
    private static func settingTie(_ element: VoiceElement, back: Int? = nil, forward: Int? = nil) -> VoiceElement {
        transforming(element) { chord in
            for index in chord.notes.indices {
                chord.notes.updateNote(at: index) {
                    if let back { $0.tieBack = back }
                    if let forward { $0.tieForward = forward }
                }
            }
        }
    }

    private static func transforming(_ element: VoiceElement, _ transform: (inout Chord) -> Void) -> VoiceElement {
        guard case var .chord(chord) = element else { return element }
        transform(&chord)
        return .chord(chord)
    }

    /// Keeps a tuplet only when every recorded member shares one destination measure, converting its member
    /// indices into the `ClosedRange<Int>` each `Piece` carries. Ticks always advance, so a stream never revisits
    /// a measure once it has left it — a given measure index owns at most one `Piece`.
    private static func attachTuplets(
        _ tupletMembers: [Int: [TupletMember]], of stream: RangeCopySource.Stream, to result: inout [Piece],
    ) {
        for (tupletIndex, members) in tupletMembers.sorted(by: { $0.key < $1.key }) {
            guard stream.tuplets.indices.contains(tupletIndex), let firstMeasure = members.first?.measureIndex,
                  members.allSatisfy({ $0.measureIndex == firstMeasure }),
                  let pieceIndex = result.firstIndex(where: { $0.measureIndex == firstMeasure })
            else { continue }
            let indices = members.map(\.elementIndex)
            guard let low = indices.min(), let high = indices.max() else { continue }
            let tuplet = stream.tuplets[tupletIndex]
            let piece = result[pieceIndex]
            result[pieceIndex] = Piece(
                measureIndex: piece.measureIndex, startTickInMeasure: piece.startTickInMeasure,
                elements: piece.elements,
                tuplets: piece.tuplets + [(
                    range: low ... high,
                    normalNotes: tuplet.normalNotes,
                    actualNotes: tuplet.actualNotes,
                    appearance: tuplet.appearance,
                )],
            )
        }
    }
}
