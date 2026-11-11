#if canImport(CoreGraphics)
    import CoreGraphics
#endif
@testable import SheetMusicCore
@testable import SheetMusicLayout
import Testing

/// A chord holds one entry line (plop, scoop) and one exit line (fall, doit): a write replaces the lines on its own
/// side and keeps the other, a clear names a side or both, and the identity, the layout and the hit test name a side.
@Suite("Chord line sides")
struct ChordLineSidesTests {
    private let _installFontMetrics = TestSupport.installFontMetrics
    private static let flute = StaffAddress(partIndex: 0, staffIndexInPart: 0)
    private static let target = VoiceElementID(staff: flute, measureIndex: 0, voiceIndex: 0, elementIndex: 1)

    private static func lines(_ score: Score, _ id: VoiceElementID = target) -> [ChordLine]? {
        guard case let .chord(chord)? = score[id] else { return nil }
        return chord.chordLines
    }

    private static func seeded(_ lines: [ChordLine]) -> Score {
        var score = EditingFixtures.parityFixture()
        score[target] = .chord(Chord(
            duration: .quarter, notes: [Note(pitch: 60, tpc: 14), Note(pitch: 64, tpc: 18)], chordLines: lines,
        ))
        return score
    }

    // MARK: - SetChordLine

    @Test("a fall on a scooped chord keeps the scoop")
    func fallKeepsScoop() throws {
        var score = Self.seeded([ChordLine(kind: .scoop)])
        _ = try SetChordLine(at: Self.target, kind: .fall, isStraight: false).apply(to: &score)
        #expect(Self.lines(score) == [ChordLine(kind: .scoop), ChordLine(kind: .fall)])
    }

    @Test("a doit replaces the fall and keeps the scoop, and undo restores both")
    func doitReplacesExitOnly() throws {
        var score = Self.seeded([ChordLine(kind: .scoop), ChordLine(kind: .fall)])
        let before = score
        let inverse = try SetChordLine(at: Self.target, kind: .doit, isStraight: true).apply(to: &score)
        #expect(Self.lines(score) == [ChordLine(kind: .scoop), ChordLine(kind: .doit, isStraight: true)])
        _ = try inverse.apply(to: &score)
        #expect(score == before)
    }

    @Test("clearing the exit side leaves the scoop; clearing with no side clears both")
    func clearsBySide() throws {
        var score = Self.seeded([ChordLine(kind: .scoop), ChordLine(kind: .fall)])
        _ = try SetChordLine(at: Self.target, kind: nil, isStraight: false, side: .exit).apply(to: &score)
        #expect(Self.lines(score) == [ChordLine(kind: .scoop)])
        score = Self.seeded([ChordLine(kind: .scoop), ChordLine(kind: .fall)])
        _ = try SetChordLine(at: Self.target, kind: nil, isStraight: false, side: nil).apply(to: &score)
        #expect(Self.lines(score) == [])
    }

    /// MuseScore can attach a line to one note, so an imported chord may carry a fall on each of two notes. A palette
    /// write means every line on that side: both note-bound falls go, and one chord-level fall replaces them, where
    /// the first of them stood.
    @Test("a palette fall over two note-bound falls and a scoop leaves one chord-level fall and the scoop")
    func writeReplacesEveryLineOnItsSide() throws {
        var score = Self.seeded([
            ChordLine(kind: .fall, noteIndex: 0), ChordLine(kind: .fall, noteIndex: 1), ChordLine(kind: .scoop),
        ])
        _ = try SetChordLine(at: Self.target, kind: .fall, isStraight: false).apply(to: &score)
        #expect(Self.lines(score) == [ChordLine(kind: .fall, noteIndex: nil), ChordLine(kind: .scoop)])
    }

    /// A write puts its line where the side's first line stood, so the lines keep the order the file wrote them in:
    /// replacing the fall of `[fall, plop]` gives `[doit, plop]`, not `[plop, doit]`.
    @Test("a doit replacing the fall of a fall and a plop takes the fall's place")
    func replacementKeepsTheOrder() throws {
        var score = Self.seeded([ChordLine(kind: .fall), ChordLine(kind: .plop)])
        _ = try SetChordLine(at: Self.target, kind: .doit, isStraight: false).apply(to: &score)
        #expect(Self.lines(score) == [ChordLine(kind: .doit), ChordLine(kind: .plop)])
    }

    /// Restating the fall used to move it behind the plop: the planner saw a different array, planned a command and
    /// left an undo step that only reordered the MSCX.
    @Test("restating the fall of a fall and a plop plans nothing and leaves no undo step")
    func restatingKeepsTheOrderAndPlansNothing() {
        let score = Self.seeded([ChordLine(kind: .fall), ChordLine(kind: .plop)])
        let restate = EditIntent.setChordLine(at: Self.target, kind: .fall, isStraight: false)
        #expect(ScoreEditSession.notationCommand(for: restate, in: score) == nil)
        let session = ScoreEditSession(score: score)
        #expect(!session.apply(restate))
        #expect(session.lastRefusal?.reason == .nothingToApply)
        #expect(!session.canUndo)
        #expect(Self.lines(session.score) == [ChordLine(kind: .fall), ChordLine(kind: .plop)])
    }

    @Test("a written line's playback is stored normalized against its kind's defaults")
    func playbackIsNormalized() throws {
        var score = Self.seeded([])
        let custom = ChordLinePlayback(depthSemitones: 7, lengthFraction: 0.5)
        _ = try SetChordLine(at: Self.target, kind: .fall, isStraight: false, playback: custom).apply(to: &score)
        // A fall's default length is 0.5, so that half of the value is stored as "the default".
        #expect(Self.lines(score)?.first?.playback == ChordLinePlayback(depthSemitones: 7))
    }

    @Test("the removal of a side's identity removes that side alone")
    func removalBySide() throws {
        var score = Self.seeded([ChordLine(kind: .scoop), ChordLine(kind: .fall)])
        let removal = try #require(ScoreElementID.chordLine(anchor: Self.target, side: .entry).removalCommand)
        _ = try removal.apply(to: &score)
        #expect(Self.lines(score) == [ChordLine(kind: .fall)])
    }

    /// A side's identity names every line on it, so the two falls a file bound to two notes go together.
    @Test("removing the exit side removes both note-bound falls and keeps the scoop")
    func removalBySideTakesEveryLineOnIt() throws {
        var score = Self.seeded([
            ChordLine(kind: .fall, noteIndex: 0), ChordLine(kind: .scoop), ChordLine(kind: .fall, noteIndex: 1),
        ])
        let removal = try #require(ScoreElementID.chordLine(anchor: Self.target, side: .exit).removalCommand)
        _ = try removal.apply(to: &score)
        #expect(Self.lines(score) == [ChordLine(kind: .scoop)])
    }

    // MARK: - Planning

    @Test("a restating write plans to nothing, and a write on the empty side plans to the command")
    func planner() {
        let score = Self.seeded([ChordLine(kind: .scoop), ChordLine(kind: .fall)])
        let restate = EditIntent.setChordLine(at: Self.target, kind: .fall, isStraight: false)
        #expect(ScoreEditSession.notationCommand(for: restate, in: score) == nil)
        // A value equal to the kind's default is the default, so it restates too.
        let defaults = EditIntent.setChordLine(
            at: Self.target, kind: .fall, isStraight: false, playback: ChordLinePlayback(depthSemitones: 10),
        )
        #expect(ScoreEditSession.notationCommand(for: defaults, in: score) == nil)
        let deeper = EditIntent.setChordLine(
            at: Self.target, kind: .fall, isStraight: false, playback: ChordLinePlayback(depthSemitones: 7),
        )
        #expect(ScoreEditSession.notationCommand(for: deeper, in: score) is SetChordLine)
        let scooped = Self.seeded([ChordLine(kind: .scoop)])
        #expect(ScoreEditSession.notationCommand(for: restate, in: scooped) is SetChordLine)
        let clearExit = EditIntent.setChordLine(at: Self.target, kind: nil, isStraight: false, side: .exit)
        #expect(ScoreEditSession.notationCommand(for: clearExit, in: scooped) == nil)
        #expect(ScoreEditSession.notationCommand(for: clearExit, in: score) is SetChordLine)
    }

    // MARK: - Layout and hit testing

    /// A whole note carrying a scoop into it and a fall out of it, alone in its bar so nothing else draws near it.
    private static func layoutScore() -> Score {
        var chord = Chord(duration: .whole, notes: [Note(pitch: 67, tpc: 15)])
        chord.chordLines = [ChordLine(kind: .scoop), ChordLine(kind: .fall)]
        let measures = [
            Measure(voices: [Voice(elements: [
                .clef(Clef(concertClefType: "G")),
                .keySignature(KeySignature(concertKey: 0)),
                .timeSignature(TimeSignature(numerator: 4, denominator: 4)),
                .chord(chord),
            ])]),
        ]
        return Score(division: 480, parts: [
            Part(id: "1", instrument: Instrument(id: "piano"), staves: [Staff(measures: measures)]),
        ])
    }

    private static let layoutAnchor = VoiceElementID(staff: flute, measureIndex: 0, voiceIndex: 0, elementIndex: 3)

    @Test("layout draws each line with its own side, and the two identities differ")
    func layoutNamesSides() {
        let document = LayoutEngine.layout(score: Self.layoutScore(), options: ScoreViewOptions(), availableWidth: 2000)
        let drawn = document.systems.flatMap(\.measures).flatMap(\.elements).filter {
            if case .chordLine = $0 { true } else { false }
        }
        let sides = drawn.map { element -> ChordLine.Side? in
            guard case let .chordLine(_, _, _, _, side) = element else { return nil }
            return side
        }
        #expect(sides == [.entry, .exit])
        #expect(drawn.compactMap(\.elementID) == [
            .chordLine(anchor: Self.layoutAnchor, side: .entry), .chordLine(anchor: Self.layoutAnchor, side: .exit),
        ])
    }

    @Test("a click on each line selects that side", arguments: [ChordLine.Side.entry, .exit])
    func hitTestNamesSide(_ side: ChordLine.Side) throws {
        guard #available(macOS 15.0, iOS 16.0, *) else { return }
        let document = LayoutEngine.layout(score: Self.layoutScore(), options: ScoreViewOptions(), availableWidth: 2000)
        let tester = ScoreHitTester(document: document)
        let target = ScoreHitTarget.chordLine(anchor: Self.layoutAnchor, side: side)
        let rect = try #require(tester.elementHitRect(for: target))
        #expect(tester.hitTest(at: CGPoint(x: rect.midX, y: rect.midY)) == target)
    }
}
