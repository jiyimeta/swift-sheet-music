@testable import SheetMusicCore
import SheetMusicEditWire
import Testing

/// Writes that carry vibrato and chord-line playback values, and the three edits that rewrite such a mark in place
/// (`setVibratoLine`, `setVibratoMark`, `setChordLineShape`): the values land normalized against the kind's defaults,
/// every field the edit does not name survives, a target that is not there is refused, and one undo restores the score.
@Suite("Mark playback edits")
struct MarkPlaybackEditTests {
    private static let flute = StaffAddress(partIndex: 0, staffIndexInPart: 0)

    private static func slot(_ measure: Int, _ element: Int) -> VoiceElementID {
        VoiceElementID(staff: flute, measureIndex: measure, voiceIndex: 0, elementIndex: element)
    }

    private static func range(_ measure: Int, _ from: Int, _ to: Int) -> VoiceElementRange {
        VoiceElementRange(start: slot(measure, from), end: slot(measure, to))
    }

    /// Bar 0 of the parity fixture is `[ts, C4, D4, r, r]`; a line drawn over C4 and D4 lands at element 1.
    private static let lineSlot = slot(0, 1)
    private static let chordSlot = slot(0, 1)

    private static func spanner(_ score: Score, at id: VoiceElementID = lineSlot) -> Spanner? {
        guard case let .spanner(spanner)? = score[id] else { return nil }
        return spanner
    }

    private static func chord(_ score: Score, at id: VoiceElementID = chordSlot) -> Chord? {
        guard case let .chord(chord)? = score[id] else { return nil }
        return chord
    }

    /// A sawtooth vibrato line over C4 and D4 carrying a placement, line properties and a label of its own, so an edit
    /// that rebuilt the spanner from a template instead of patching it would lose them.
    private static func scoreWithVibratoLine() throws -> Score {
        var score = EditingFixtures.parityFixture()
        _ = try SetVibrato(over: range(0, 1, 2), type: .sawtooth).apply(to: &score)
        var line = try #require(spanner(score))
        line.placement = .below
        line.lineProperties = Spanner.LineProperties(lineWidth: 0.3, playsBack: false)
        line.beginText = "vib."
        score[lineSlot] = .spanner(line)
        return score
    }

    private static func seededChord(articulations: [ChordArticulation] = [], lines: [ChordLine] = []) -> Score {
        var score = EditingFixtures.parityFixture()
        score[chordSlot] = .chord(Chord(
            duration: .quarter, notes: [Note(pitch: 60, tpc: 14), Note(pitch: 64, tpc: 18)],
            articulations: articulations, chordLines: lines,
        ))
        return score
    }

    // MARK: - Writing with values

    @Test("setVibrato writes its playback values normalized against the type's defaults")
    func setVibratoWritesValues() throws {
        let session = ScoreEditSession(score: EditingFixtures.parityFixture())
        let playback = VibratoPlayback(widthCents: 30, cyclesPerQuarter: 2, plays: false)
        #expect(session.apply(.setVibrato(over: Self.range(0, 1, 2), type: .sawtooth, playback: playback)))
        let line = try #require(Self.spanner(session.score))
        // A sawtooth's default speed is 2 cycles per quarter, so that half is stored as "the default".
        #expect(line.vibrato == Spanner.VibratoPayload(
            type: .sawtooth, playback: VibratoPlayback(widthCents: 30, plays: false),
        ))
    }

    @Test("setArticulation writes a vibrato mark's values, and ignores them on any other kind")
    func setArticulationWritesValues() {
        let session = ScoreEditSession(score: Self.seededChord())
        let playback = VibratoPlayback(widthCents: 80, cyclesPerQuarter: 1)
        #expect(session.apply(.setArticulation(
            at: Self.chordSlot, kind: .vibratoLargeSlowest, anchor: nil, present: true, vibratoPlayback: playback,
        )))
        #expect(session.apply(.setArticulation(
            at: Self.chordSlot, kind: .staccato, anchor: .above, present: true, vibratoPlayback: playback,
        )))
        // Large slowest plays 1 cycle per quarter by default, so only the width is stored.
        #expect(Self.chord(session.score)?.articulations == [
            ChordArticulation(kind: .vibratoLargeSlowest, vibratoPlayback: VibratoPlayback(widthCents: 80)),
            ChordArticulation(kind: .staccato, anchor: .above),
        ])
    }

    @Test("a setArticulation that restates a mark's values plans to nothing; new values plan the write")
    func setArticulationPlanner() {
        let score = Self.seededChord(articulations: [
            ChordArticulation(kind: .vibratoSawtooth, vibratoPlayback: VibratoPlayback(widthCents: 30)),
        ])
        let restate = EditIntent.setArticulation(
            at: Self.chordSlot, kind: .vibratoSawtooth, anchor: nil, present: true,
            vibratoPlayback: VibratoPlayback(widthCents: 30, cyclesPerQuarter: 2),
        )
        #expect(ScoreEditSession.notationCommand(for: restate, in: score) == nil)
        let stock = EditIntent.setArticulation(at: Self.chordSlot, kind: .vibratoSawtooth, anchor: nil, present: true)
        #expect(ScoreEditSession.notationCommand(for: stock, in: score) is SetArticulation)
    }

    // MARK: - setVibratoLine

    @Test("a vibrato line edit writes type and values and keeps range, placement, line properties and text")
    func vibratoLineKeepsEverythingElse() throws {
        var score = try Self.scoreWithVibratoLine()
        let before = score
        let original = try #require(Self.spanner(score))
        let playback = VibratoPlayback(widthCents: 40, cyclesPerQuarter: 5, plays: false)
        let inverse = try SetVibratoLine(at: Self.lineSlot, type: .guitarVibratoWide, playback: playback)
            .apply(to: &score)
        var expected = original
        // A wide guitar vibrato's default width is 40 cents, so that value is stored as "the default".
        expected.vibrato = Spanner.VibratoPayload(
            type: .guitarVibratoWide, playback: VibratoPlayback(cyclesPerQuarter: 5, plays: false),
        )
        #expect(Self.spanner(score) == expected)
        #expect(Self.spanner(score)?.placement == .below)
        #expect(Self.spanner(score)?.lineProperties == Spanner.LineProperties(lineWidth: 0.3, playsBack: false))
        _ = try inverse.apply(to: &score)
        #expect(score == before)
    }

    @Test("a vibrato line edit is refused unless the slot holds a vibrato's begin side")
    func vibratoLineRefusals() throws {
        var score = try Self.scoreWithVibratoLine()
        _ = try SetPedal(over: Self.range(2, 0, 1)).apply(to: &score)
        let session = ScoreEditSession(score: score)
        let edit: (VoiceElementID) -> EditIntent = { .setVibratoLine(at: $0, type: .sawtooth, playback: .unset) }
        #expect(!session.apply(edit(Self.slot(0, 2))))
        #expect(session.lastRefusal?.reason == .wrongElementKind(at: Self.slot(0, 2), expected: .spanner))
        #expect(!session.apply(edit(Self.slot(2, 0))))
        #expect(session.lastRefusal?.reason == .noSpannerAtLocation(Self.slot(2, 0)))
        #expect(!session.apply(edit(Self.slot(0, 40))))
        #expect(session.lastRefusal?.reason == .targetNotFound(Self.slot(0, 40)))

        var endMarker = try #require(Self.spanner(score))
        endMarker.isEndMarker = true
        score[Self.lineSlot] = .spanner(endMarker)
        let endSession = ScoreEditSession(score: score)
        #expect(!endSession.apply(edit(Self.lineSlot)))
        #expect(endSession.lastRefusal?.reason == .noSpannerAtLocation(Self.lineSlot))
    }

    @Test("a vibrato line edit that changes nothing plans to nothing; one that changes plans the edit")
    func vibratoLinePlanner() throws {
        let score = try Self.scoreWithVibratoLine()
        // A sawtooth's default width is 24 cents, so stating it restates the unset line.
        let restate = EditIntent.setVibratoLine(
            at: Self.lineSlot, type: .sawtooth, playback: VibratoPlayback(widthCents: 24),
        )
        #expect(ScoreEditSession.spannerCommand(for: restate, in: score) == nil)
        let wider = EditIntent.setVibratoLine(at: Self.lineSlot, type: .sawtoothWide, playback: .unset)
        #expect(ScoreEditSession.spannerCommand(for: wider, in: score) is SetVibratoLine)
        let missing = EditIntent.setVibratoLine(at: Self.slot(0, 40), type: .sawtooth, playback: .unset)
        #expect(ScoreEditSession.spannerCommand(for: missing, in: score) is SetVibratoLine)
    }

    // MARK: - setVibratoMark

    @Test("a vibrato mark edit replaces the first mark of its kind, keeping its anchor and every other mark")
    func vibratoMarkReplacesFirst() throws {
        var score = Self.seededChord(articulations: [
            ChordArticulation(kind: .staccato, anchor: .above),
            ChordArticulation(kind: .vibratoSawtooth, anchor: .below),
            ChordArticulation(kind: .vibratoSawtooth),
        ])
        let before = score
        let inverse = try SetVibratoMark(
            at: Self.chordSlot, from: .vibratoSawtooth, to: .vibratoLargeFaster,
            playback: VibratoPlayback(widthCents: 50, cyclesPerQuarter: 6),
        ).apply(to: &score)
        // Large faster's default width is 50 cents, so only the speed is stored.
        #expect(Self.chord(score)?.articulations == [
            ChordArticulation(kind: .staccato, anchor: .above),
            ChordArticulation(
                kind: .vibratoLargeFaster, anchor: .below, vibratoPlayback: VibratoPlayback(cyclesPerQuarter: 6),
            ),
            ChordArticulation(kind: .vibratoSawtooth),
        ])
        _ = try inverse.apply(to: &score)
        #expect(score == before)
    }

    /// Two marks of one kind both play, doubling the width: turning the sawtooth into the large-faster mark the chord
    /// already carries leaves one large-faster mark, where the sawtooth stood, with the edit's values.
    @Test("a vibrato mark edit onto a kind the chord already carries leaves one mark of it")
    func vibratoMarkEditDropsTheOtherMarkOfItsNewKind() throws {
        var score = Self.seededChord(articulations: [
            ChordArticulation(kind: .vibratoSawtooth, anchor: .below),
            ChordArticulation(kind: .staccato),
            ChordArticulation(kind: .vibratoLargeFaster),
        ])
        _ = try SetVibratoMark(
            at: Self.chordSlot, from: .vibratoSawtooth, to: .vibratoLargeFaster,
            playback: VibratoPlayback(cyclesPerQuarter: 6),
        ).apply(to: &score)
        #expect(Self.chord(score)?.articulations == [
            ChordArticulation(
                kind: .vibratoLargeFaster, anchor: .below, vibratoPlayback: VibratoPlayback(cyclesPerQuarter: 6),
            ),
            ChordArticulation(kind: .staccato),
        ])
    }

    @Test("a vibrato mark edit is refused without that mark, for a kind that is not a vibrato, and on a rest")
    func vibratoMarkRefusals() {
        let session = ScoreEditSession(score: Self.seededChord(articulations: [
            ChordArticulation(kind: .staccato), ChordArticulation(kind: .vibratoSawtooth),
        ]))
        let chord = Self.chordSlot
        let rest = Self.slot(0, 3)
        let cases: [(EditIntent, EditRefusal.Reason)] = [
            // No large-slowest mark on the chord.
            (
                .setVibratoMark(at: chord, from: .vibratoLargeSlowest, to: .vibratoSawtooth, playback: .unset),
                .targetNotFound(chord),
            ),
            // A staccato is not a vibrato mark, in either position.
            (
                .setVibratoMark(at: chord, from: .staccato, to: .vibratoSawtooth, playback: .unset),
                .targetNotFound(chord),
            ),
            (
                .setVibratoMark(at: chord, from: .vibratoSawtooth, to: .staccato, playback: .unset),
                .targetNotFound(chord),
            ),
            (
                .setVibratoMark(at: rest, from: .vibratoSawtooth, to: .vibratoSawtooth, playback: .unset),
                .wrongElementKind(at: rest, expected: .chord),
            ),
        ]
        for (intent, reason) in cases {
            #expect(!session.apply(intent))
            #expect(session.lastRefusal?.reason == reason)
        }
    }

    @Test("a vibrato mark edit that changes nothing plans to nothing")
    func vibratoMarkPlanner() {
        let score = Self.seededChord(articulations: [
            ChordArticulation(kind: .vibratoSawtoothWide, vibratoPlayback: VibratoPlayback(plays: false)),
        ])
        let restate = EditIntent.setVibratoMark(
            at: Self.chordSlot, from: .vibratoSawtoothWide, to: .vibratoSawtoothWide,
            playback: VibratoPlayback(widthCents: 50, plays: false),
        )
        #expect(ScoreEditSession.notationCommand(for: restate, in: score) == nil)
        let louder = EditIntent.setVibratoMark(
            at: Self.chordSlot, from: .vibratoSawtoothWide, to: .vibratoSawtoothWide, playback: .unset,
        )
        #expect(ScoreEditSession.notationCommand(for: louder, in: score) is SetVibratoMark)
    }

    // MARK: - setChordLineShape

    private static let customFall = ChordLine(
        kind: .fall, lengthX: 1.5, lengthY: -0.5,
        path: [.init(kind: .moveTo, x: 0, y: 0), .init(kind: .lineTo, x: 2, y: 1)], noteIndex: 0,
    )

    @Test("a chord line edit patches every line on its side and keeps each one's own fields")
    func chordLineShapePatchesSide() throws {
        var score = Self.seededChord(lines: [
            Self.customFall, ChordLine(kind: .doit, noteIndex: 1), ChordLine(kind: .scoop),
        ])
        let before = score
        let inverse = try SetChordLineShape(
            at: Self.chordSlot, side: .exit, isStraight: true, plays: false,
            playback: ChordLinePlayback(depthSemitones: 6, lengthFraction: 0.5),
        ).apply(to: &score)
        var fall = Self.customFall
        fall.isStraight = true
        fall.plays = false
        // A fall's and a doit's default length is half the note, so only the depth is stored.
        fall.playback = ChordLinePlayback(depthSemitones: 6)
        let doit = ChordLine(
            kind: .doit, isStraight: true, plays: false, noteIndex: 1,
            playback: ChordLinePlayback(depthSemitones: 6),
        )
        #expect(Self.chord(score)?.chordLines == [fall, doit, ChordLine(kind: .scoop)])
        _ = try inverse.apply(to: &score)
        #expect(score == before)
    }

    @Test("a chord line edit is refused when the chord has no line on that side, and on a rest")
    func chordLineShapeRefusals() {
        let session = ScoreEditSession(score: Self.seededChord(lines: [ChordLine(kind: .fall)]))
        #expect(!session.apply(.setChordLineShape(
            at: Self.chordSlot, side: .entry, isStraight: false, plays: true, playback: .unset,
        )))
        #expect(session.lastRefusal?.reason == .targetNotFound(Self.chordSlot))
        #expect(!session.apply(.setChordLineShape(
            at: Self.slot(0, 3), side: .exit, isStraight: false, plays: true, playback: .unset,
        )))
        #expect(session.lastRefusal?.reason == .wrongElementKind(at: Self.slot(0, 3), expected: .chord))
    }

    @Test("a chord line edit that changes nothing plans to nothing")
    func chordLineShapePlanner() {
        let score = Self.seededChord(lines: [ChordLine(kind: .scoop, playback: ChordLinePlayback(depthSemitones: 2))])
        let restate = EditIntent.setChordLineShape(
            at: Self.chordSlot, side: .entry, isStraight: false, plays: true,
            playback: ChordLinePlayback(depthSemitones: 2, lengthFraction: 0.3),
        )
        #expect(ScoreEditSession.notationCommand(for: restate, in: score) == nil)
        let straight = EditIntent.setChordLineShape(
            at: Self.chordSlot, side: .entry, isStraight: true, plays: true,
            playback: ChordLinePlayback(depthSemitones: 2),
        )
        #expect(ScoreEditSession.notationCommand(for: straight, in: score) is SetChordLineShape)
    }

    // MARK: - One undo step

    @Test("each in-place edit is one undo step through the session")
    func oneUndoStepEach() throws {
        var score = try Self.scoreWithVibratoLine()
        score[Self.slot(0, 2)] = .chord(Chord(
            duration: .quarter, notes: [Note(pitch: 60, tpc: 14)],
            articulations: [ChordArticulation(kind: .vibratoSawtooth)], chordLines: [ChordLine(kind: .fall)],
        ))
        let session = ScoreEditSession(score: score)
        let intents: [EditIntent] = [
            .setVibratoLine(at: Self.lineSlot, type: .guitarVibrato, playback: VibratoPlayback(widthCents: 90)),
            .setVibratoMark(
                at: Self.slot(0, 2), from: .vibratoSawtooth, to: .vibratoSawtoothWide,
                playback: VibratoPlayback(plays: false),
            ),
            .setChordLineShape(
                at: Self.slot(0, 2), side: .exit, isStraight: true, plays: true,
                playback: ChordLinePlayback(lengthFraction: 0.8),
            ),
        ]
        for intent in intents {
            let before = session.score
            #expect(session.apply(intent))
            #expect(session.score != before)
            #expect(session.undo())
            #expect(session.score == before)
        }
    }

    // MARK: - Replicas

    /// A host applies the intent it built and relays the bytes; a peer applies what it decodes. The wire carries
    /// thousandths, so the two scores agree only if the model never stores a finer value — off-grid values, and one
    /// that rounds onto the default (24.0004 cents on a sawtooth), included.
    @Test("an off-grid value written locally equals what a peer stores from the relayed intent")
    func relayedWriteMatchesLocalWrite() throws {
        var score = try Self.scoreWithVibratoLine()
        score[Self.slot(0, 2)] = .chord(Chord(
            duration: .quarter, notes: [Note(pitch: 60, tpc: 14)],
            articulations: [ChordArticulation(kind: .vibratoSawtooth)], chordLines: [ChordLine(kind: .fall)],
        ))
        // Identified up front: each session would otherwise mint its own identifiers for the chord inserted above, and
        // the two scores would differ by those alone.
        var ids = EIDAllocator()
        score.assignMissingIDs(using: &ids)
        let intents: [EditIntent] = [
            .setVibratoLine(
                at: Self.lineSlot, type: .sawtooth,
                playback: VibratoPlayback(widthCents: 24.0004, cyclesPerQuarter: 2.71828),
            ),
            .setVibratoMark(
                at: Self.slot(0, 2), from: .vibratoSawtooth, to: .vibratoSawtooth,
                playback: VibratoPlayback(widthCents: 37.4821),
            ),
            .setChordLineShape(
                at: Self.slot(0, 2), side: .exit, isStraight: false, plays: true,
                playback: ChordLinePlayback(depthSemitones: 6.66666, lengthFraction: 0.12345),
            ),
        ]
        for intent in intents {
            let sender = ScoreEditSession(score: score)
            let peer = ScoreEditSession(score: score)
            #expect(sender.apply(intent))
            #expect(try peer.apply(EditIntentCodec.decode(EditIntentCodec.encode(intent))))
            #expect(sender.score == peer.score)
        }
    }
}
