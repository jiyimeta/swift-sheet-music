import Foundation
@testable import SheetMusicCore
@testable import SheetMusicMIDI
import Testing

@Suite("SetPartTransposition")
struct SetPartTranspositionTests {
    private static let flute = BlankScoreTemplate.PartPlan(
        instrumentID: "flute", longName: "Flute", shortName: "Fl.", staves: [.init(clefType: "G")], gmProgram: 73,
    )

    /// One part in concert E♭ major holding notes and a chord symbol over two bars, the part's pair set from the
    /// start — so a score built with a pair and a score changed to it can be compared page for page.
    private static func score(diatonic: Int = 0, chromatic: Int = 0) -> Score {
        var plan = flute
        plan.transposeDiatonic = diatonic
        plan.transposeChromatic = chromatic
        var score = Score.blank(BlankScoreTemplate(
            title: "t", parts: [plan], concertKey: -3, timeNumerator: 4, timeDenominator: 4,
            tempoBPM: 120, measureCount: 2,
        ))
        score.parts.updateValue(at: 0) { partValue in
            partValue.staves.updateValue(at: 0) { staffValue in
                for measureIndex in 0 ..< 2 {
                    var elements = staffValue.measures[measureIndex].voices[0].elements.values
                    elements.removeAll { element in
                        if case let .chord(chord) = element { return chord.notes.isEmpty }
                        return false
                    }
                    elements.append(.harmony(Harmony(name: "Fm7", rootTpc: 11)))
                    elements.append(.chord(Chord(duration: .half, notes: [Note(pitch: 67, tpc: 15)])))
                    elements.append(.chord(Chord(duration: .half, notes: [Note(pitch: 70, tpc: 12)])))
                    staffValue.measures[measureIndex].voices[0].elements = IdentifiedArray(elements)
                }
            }
        }
        return score
    }

    private static let staff = StaffAddress(partIndex: 0, staffIndexInPart: 0)

    @Test("setting B♭ on a flute writes the pair and nothing else")
    func writesThePairOnly() {
        let original = Self.score()
        let session = ScoreEditSession(score: original)
        #expect(session.apply(.setPartTransposition(at: 0, diatonic: -1, chromatic: -2)))

        let instrument = session.score.parts[0].instrument
        #expect(instrument.transposeDiatonic == -1)
        #expect(instrument.transposeChromatic == -2)
        var expected = original.parts[0].instrument
        expected.transposeDiatonic = -1
        expected.transposeChromatic = -2
        #expect(instrument == expected)
        for (before, after) in zip(original.parts[0].staves, session.score.parts[0].staves) {
            #expect(before.measures == after.measures)
        }

        var expectedScore = original
        expectedScore.parts.updateValue(at: 0) { partValue in
            partValue.instrument.transposeDiatonic = -1
            partValue.instrument.transposeChromatic = -2
        }
        #expect(session.score == expectedScore)
    }

    @Test(
        "the written page equals a score created with that instrument",
        arguments: [(-1, -2, -1), (-7, -12, nil), (-2, -3, -6)] as [(Int, Int, Int?)],
    )
    func writtenPageMatchesCreation(diatonic: Int, chromatic: Int, writtenKey: Int?) {
        let session = ScoreEditSession(score: Self.score())
        #expect(session.apply(.setPartTransposition(at: 0, diatonic: diatonic, chromatic: chromatic)))

        let changed = session.score.writtenPitchView()
        let built = Self.score(diatonic: diatonic, chromatic: chromatic).writtenPitchView()
        #expect(changed == built)
        if let writtenKey {
            #expect(changed.activeKey(staff: Self.staff, measureIndex: 0) == writtenKey)
        }
        #expect(changed != Self.score().writtenPitchView())
    }

    @Test("playback is unchanged")
    func playbackUnchanged() throws {
        let original = Self.score()
        let before = try [UInt8](MidiWriter.write(MidiRenderer.renderForPlayback(score: original)))
        let session = ScoreEditSession(score: original)
        #expect(session.apply(.setPartTransposition(at: 0, diatonic: -2, chromatic: -3)))
        let after = try [UInt8](MidiWriter.write(MidiRenderer.renderForPlayback(score: session.score)))
        #expect(!before.isEmpty)
        #expect(before == after)
    }

    @Test("undo restores the old pair in one step, and redo re-applies it")
    func undoRedo() {
        let original = Self.score(diatonic: -1, chromatic: -2)
        let session = ScoreEditSession(score: original)
        #expect(session.apply(.setPartTransposition(at: 0, diatonic: -7, chromatic: -12)))
        #expect(session.score.parts[0].instrument.transposeChromatic == -12)
        let changed = session.score

        #expect(session.undo())
        #expect(session.score == original)
        #expect(!session.canUndo)

        #expect(session.redo())
        #expect(session.score == changed)
    }

    @Test("the same pair is a no-op")
    func samePairIsNoOp() throws {
        let score = Self.score(diatonic: -1, chromatic: -2)
        let command = try ScoreEditSession.command(
            for: .setPartTransposition(at: 0, diatonic: -1, chromatic: -2), in: score, ids: EIDAllocator(), depth: 0,
        )
        #expect(command == nil)

        let session = ScoreEditSession(score: score)
        #expect(!session.apply(.setPartTransposition(at: 0, diatonic: -1, chromatic: -2)))
        #expect(!session.canUndo)
        #expect(session.score == score)
    }

    @Test("an index naming no part is refused as a missing target")
    func outOfRangeRefused() {
        let score = Self.score()
        let session = ScoreEditSession(score: score)
        #expect(!session.apply(.setPartTransposition(at: 5, diatonic: -1, chromatic: -2)))
        guard case .targetNotFound? = session.lastRefusal?.reason else {
            Issue.record("expected .targetNotFound, got \(String(describing: session.lastRefusal?.reason))")
            return
        }
        #expect(session.score == score)
    }

    @Test("a drumset part and an all-percussion part are refused")
    func unpitchedPartsRefused() {
        let drums = Score.blank(BlankScoreTemplate(
            title: "t",
            parts: [.init(instrumentID: "drumset", staves: [.init(clefType: "PERC")], isDrums: true)],
            measureCount: 1,
        ))
        let drumSession = ScoreEditSession(score: drums)
        #expect(!drumSession.apply(.setPartTransposition(at: 0, diatonic: -1, chromatic: -2)))
        #expect(drumSession.lastRefusal?.reason == .partNotTransposable(partIndex: 0))
        #expect(drumSession.score == drums)

        var percussion = Self.score()
        percussion.parts.updateValue(at: 0) { partValue in
            partValue.staves.updateValue(at: 0) { $0.group = "percussion" }
        }
        let percussionSession = ScoreEditSession(score: percussion)
        #expect(!percussionSession.apply(.setPartTransposition(at: 0, diatonic: -1, chromatic: -2)))
        #expect(percussionSession.lastRefusal?.reason == .partNotTransposable(partIndex: 0))
        #expect(percussionSession.score == percussion)
    }

    @Test("a chromatic outside the range is refused", arguments: [49, -49])
    func outOfRangeChromaticRefused(chromatic: Int) {
        let score = Self.score()
        let session = ScoreEditSession(score: score)
        #expect(!session.apply(.setPartTransposition(at: 0, diatonic: 0, chromatic: chromatic)))
        #expect(session.lastRefusal?.reason == .partTranspositionOutOfRange(diatonic: 0, chromatic: chromatic))
        #expect(session.score == score)
    }

    @Test("a pair outside either range is refused", arguments: [(Int(Int32.max), 0), (30, 48), (-30, -48), (0, 49)])
    func outOfRangePairRefused(diatonic: Int, chromatic: Int) {
        let score = Self.score()
        let session = ScoreEditSession(score: score)
        #expect(!session.apply(.setPartTransposition(at: 0, diatonic: diatonic, chromatic: chromatic)))
        #expect(session.lastRefusal?.reason == .partTranspositionOutOfRange(diatonic: diatonic, chromatic: chromatic))
        #expect(session.score == score)
    }

    @Test("the extreme pairs inside both ranges are accepted", arguments: [(-29, -48), (29, 48)])
    func extremePairAccepted(diatonic: Int, chromatic: Int) {
        let session = ScoreEditSession(score: Self.score())
        #expect(session.apply(.setPartTransposition(at: 0, diatonic: diatonic, chromatic: chromatic)))
        #expect(session.score.parts[0].instrument.transposeDiatonic == diatonic)
        #expect(session.score.parts[0].instrument.transposeChromatic == chromatic)
    }
}
