@testable import SheetMusicCore
@testable import SheetMusicLayout
import Testing

/// `SetStemDirection` — MuseScore's Properties ▸ Stem direction, and the explicit value a Flip writes: an unbeamed
/// chord's own direction, a beam's (`Beam::setDirection`, which writes every member's own too), a two-note tremolo
/// pair's start chord.
@Suite("SetStemDirection")
struct SetStemDirectionTests {
    private let _installFontMetrics = TestSupport.installFontMetrics

    private static let staff = StaffAddress(partIndex: 0, staffIndexInPart: 0)

    private static func slot(_ element: Int, voice: Int = 0) -> VoiceElementID {
        VoiceElementID(staff: staff, measureIndex: 0, voiceIndex: voice, elementIndex: element)
    }

    private static func chord(_ score: Score, _ id: VoiceElementID) -> Chord? {
        guard case let .chord(chord)? = score[id] else { return nil }
        return chord
    }

    private static func reason(of error: SheetMusicError?) -> EditRefusal.Reason? {
        guard case let .invalidEdit(refusal)? = error else { return nil }
        return refusal.reason
    }

    private static let tpc = [60: 14, 62: 16, 64: 18, 65: 13, 67: 15, 72: 14, 74: 16, 76: 18, 77: 13]

    private static func chord(_ pitch: Int, _ duration: NoteDuration) -> Chord {
        Chord(duration: duration, notes: [Note(pitch: pitch, tpc: tpc[pitch] ?? 14)])
    }

    /// A one-measure, one-staff score holding `voices`.
    private static func score(_ voices: [[VoiceElement]]) -> Score {
        Score(division: 480, parts: [Part(
            id: "1", instrument: Instrument(id: "x"),
            staves: [Staff(measures: [Measure(voices: voices.map { Voice(elements: $0) })])],
        )])
    }

    /// `[e e e e h]`: elements 0…3 one beam group led by 0, element 4 unbeamed.
    private static func fourEighths(_ pitches: [Int] = [60, 62, 64, 65], edit: (inout [Chord]) -> Void = { _ in })
        -> Score
    {
        var eighths = pitches.map { chord($0, .eighth) }
        edit(&eighths)
        return score([eighths.map { .chord($0) } + [.chord(chord(67, .half))]])
    }

    // MARK: - Writes

    @Test("an unbeamed chord writes its own direction, and the inverse takes it back")
    func unbeamedWritesOwnAndUndoes() throws {
        var score = Self.score([[.chord(Self.chord(60, .quarter)), .chord(Self.chord(64, .quarter))]])
        let before = score
        let inverse = try SetStemDirection(at: Self.slot(0), direction: .up).apply(to: &score)
        #expect(Self.chord(score, Self.slot(0))?.stemDirection == .up)
        #expect(Self.chord(score, Self.slot(0))?.beamStemDirection == nil)
        #expect(Self.chord(score, Self.slot(1))?.stemDirection == nil)
        _ = try inverse.apply(to: &score)
        #expect(Self.chord(score, Self.slot(0))?.stemDirection == nil)
        #expect(score == before)
    }

    @Test("a beam write sets the leader's beam direction and every member's own; the inverse restores each")
    func beamWriteSetsLeaderAndEveryMember() throws {
        // Member 1 carries a value of its own and member 3 a stray beam direction, so the inverse has to restore
        // members one by one.
        var score = Self.fourEighths {
            $0[1].stemDirection = .up
            $0[3].beamStemDirection = .up
        }
        let before = score
        let inverse = try SetStemDirection(at: Self.slot(2), direction: .down).apply(to: &score)
        let members = (0 ..< 4).map { Self.chord(score, Self.slot($0)) }
        #expect(members.map { $0?.stemDirection } == [.down, .down, .down, .down])
        #expect(members.map { $0?.beamStemDirection } == [.down, nil, nil, nil])
        #expect(Self.chord(score, Self.slot(4))?.stemDirection == nil) // the half is in no group
        _ = try inverse.apply(to: &score)
        #expect((0 ..< 4).map { Self.chord(score, Self.slot($0))?.beamStemDirection } == [nil, nil, nil, .up])
        #expect((0 ..< 4).map { Self.chord(score, Self.slot($0))?.stemDirection } == [nil, .up, nil, nil])
        #expect(score == before)
    }

    @Test("Auto on a beam clears a member's stray beam direction, which the layout would otherwise still draw")
    @available(macOS 15.0, iOS 16.0, *)
    func beamAutoClearsStrayBeamDirection() {
        // Two directed beams merged by a later edit leave a beam direction on a member that is not the leader. The
        // layout reads the first member carrying one, so the beam is not Auto although the leader's field is.
        var score = Self.fourEighths([72, 74, 76, 77]) { $0[2].beamStemDirection = .up }
        #expect(Self.stems(score).first?.prefix(4) == [.up, .up, .up, .up])
        let session = ScoreEditSession(score: score)
        #expect(session.apply(.setStemDirection(at: Self.slot(0), direction: nil)))
        score = session.score
        #expect((0 ..< 4).map { Self.chord(score, Self.slot($0))?.beamStemDirection } == [nil, nil, nil, nil])
        #expect(Self.stems(score).first?.prefix(4) == [.down, .down, .down, .down]) // high notes: automatic
    }

    @Test("a beam write equal to the beam's own direction writes nothing at all, members included")
    func beamWriteEqualToBeamWritesNothing() throws {
        // The lone-eighth edge (spec §6.1): Up on a lone eighth, then a second eighth after it — the beam is Auto
        // and the member keeps its Up.
        let score = Self.fourEighths { $0[0].stemDirection = .up }
        let session = ScoreEditSession(score: score)
        #expect(!session.apply(.setStemDirection(at: Self.slot(1), direction: nil)))
        #expect(session.lastRefusal?.reason == .nothingToApply)
        #expect(Self.chord(session.score, Self.slot(0))?.stemDirection == .up)
        // The command built directly answers the same way: MuseScore's `if (direction() == d) return`.
        var direct = score
        _ = try SetStemDirection(at: Self.slot(1), direction: nil).apply(to: &direct)
        #expect(direct == score)
        // Down, then Auto, returns the group to automatic.
        #expect(session.apply(.setStemDirection(at: Self.slot(1), direction: .down)))
        #expect(session.apply(.setStemDirection(at: Self.slot(1), direction: nil)))
        #expect((0 ..< 4).map { Self.chord(session.score, Self.slot($0))?.stemDirection } == [nil, nil, nil, nil])
        #expect(Self.chord(session.score, Self.slot(0))?.beamStemDirection == nil)
    }

    /// A two-note tremolo pair of halves at C4 and E4 — low enough that the automatic rule draws them up.
    private static func tremoloPair(start: StemDirectionOverride? = nil, follower: StemDirectionOverride? = nil)
        -> Score
    {
        var first = chord(60, .half)
        first.tremolo = Tremolo(subtype: .r8, span: .between)
        first.stemDirection = start
        var second = chord(64, .half)
        second.stemDirection = follower
        return score([[.chord(first), .chord(second)]])
    }

    @Test("a two-note tremolo pair writes both chords' own direction, from either chord", arguments: [0, 1])
    func tremoloPairWritesBothChords(at element: Int) throws {
        var score = Self.tremoloPair()
        let before = score
        let inverse = try SetStemDirection(at: Self.slot(element), direction: .down).apply(to: &score)
        #expect(Self.chord(score, Self.slot(0))?.stemDirection == .down)
        #expect(Self.chord(score, Self.slot(1))?.stemDirection == .down)
        _ = try inverse.apply(to: &score)
        #expect(score == before)
    }

    @Test("Auto on a pair whose follower carries its own direction returns both chords to automatic")
    @available(macOS 15.0, iOS 16.0, *)
    func tremoloPairAutoReturnsBothToAutomatic() {
        // The shape a MusicXML import gives a pair: the direction on the second chord, the first unset.
        let imported = Self.tremoloPair(follower: .down)
        #expect(Self.stems(imported).first == [.down, .down])
        let session = ScoreEditSession(score: imported)
        #expect(session.apply(.setStemDirection(at: Self.slot(0), direction: nil)))
        #expect(Self.chord(session.score, Self.slot(0))?.stemDirection == nil)
        #expect(Self.chord(session.score, Self.slot(1))?.stemDirection == nil)
        #expect(SetStemDirection.current(at: Self.slot(1), in: session.score) == nil)
        #expect(Self.stems(session.score).first == [.up, .up])
        // Both chords now hold Auto: restating it plans to nothing.
        #expect(!session.apply(.setStemDirection(at: Self.slot(1), direction: nil)))
        #expect(session.lastRefusal?.reason == .nothingToApply)
    }

    // MARK: - Refusals

    @Test("a rest — a chord with no notes — is refused as the wrong kind and is no unit")
    func restRefused() {
        var score = Self.score([[.chord(Chord(duration: .quarter, notes: [])), .chord(Self.chord(60, .quarter))]])
        #expect(SetStemDirection.unit(of: Self.slot(0), in: score) == nil)
        let direct = #expect(throws: SheetMusicError.self) {
            _ = try SetStemDirection(at: Self.slot(0), direction: .up).apply(to: &score)
        }
        #expect(Self.reason(of: direct) == .wrongElementKind(at: Self.slot(0), expected: .chord))
        let session = ScoreEditSession(score: score)
        #expect(!session.apply(.setStemDirection(at: Self.slot(0), direction: nil)))
        #expect(session.lastRefusal?.reason == .wrongElementKind(at: Self.slot(0), expected: .chord))
    }

    @Test("a beam drawn across two staves is refused")
    func crossStaffBeamRefused() {
        var moved = Self.chord(62, .eighth)
        moved.staffMove = 1
        let score = Score(division: 480, parts: [Part(
            id: "1", instrument: Instrument(id: "piano"),
            staves: [
                Staff(measures: [Measure(voices: [Voice(elements: [
                    .chord(Self.chord(60, .eighth)), .chord(moved), .rest(duration: .quarter), .rest(duration: .half),
                ])])]),
                Staff(measures: [Measure(voices: [Voice(elements: [.rest(duration: .whole)])])]),
            ],
        )])
        #expect(SetBeamVisible.leader(of: Self.slot(1), in: score) == Self.slot(0)) // one beam group
        #expect(SetStemDirection.unit(of: Self.slot(1), in: score) == nil)
        let session = ScoreEditSession(score: score)
        #expect(!session.apply(.setStemDirection(at: Self.slot(1), direction: .up)))
        #expect(session.lastRefusal?.reason == .crossStaffBeam(at: Self.slot(1)))
        #expect(session.score == score)
    }

    // MARK: - Readers

    @Test("unit, governing and current read the field each rank keeps")
    func unitAndGoverning() {
        var beam = Self.fourEighths { $0[1].stemDirection = .down }
        for member in 0 ..< 4 {
            #expect(SetStemDirection.unit(of: Self.slot(member), in: beam) == Self.slot(0))
        }
        #expect(SetStemDirection.unit(of: Self.slot(4), in: beam) == Self.slot(4))
        // A member's own value is no beam's: nothing is set at the beam's rank.
        #expect(SetStemDirection.governing(at: Self.slot(1), in: beam) == nil)
        #expect(SetStemDirection.current(at: Self.slot(1), in: beam) == .down)
        #expect(SetStemDirection.current(at: Self.slot(2), in: beam) == nil)
        // A beam direction on a member other than the leader still ranks first, as the layout reads it.
        guard case var .chord(third)? = beam[Self.slot(2)] else { return #expect(Bool(false)) }
        third.beamStemDirection = .up
        beam[Self.slot(2)] = .chord(third)
        #expect(SetStemDirection.governing(at: Self.slot(0), in: beam) == .up)
        #expect(SetStemDirection.current(at: Self.slot(1), in: beam) == .down)

        var start = Self.chord(60, .half)
        start.tremolo = Tremolo(subtype: .r8, span: .between)
        var follower = Self.chord(64, .half)
        follower.stemDirection = .down
        var pair = Self.score([[.chord(start), .chord(follower)]])
        #expect(SetStemDirection.unit(of: Self.slot(1), in: pair) == Self.slot(0))
        #expect(SetStemDirection.unit(of: Self.slot(0), in: pair) == Self.slot(0))
        #expect(SetStemDirection.governing(at: Self.slot(0), in: pair) == .down) // the follower's, start unset
        start.stemDirection = .up
        pair[Self.slot(0)] = .chord(start)
        #expect(SetStemDirection.governing(at: Self.slot(1), in: pair) == .up) // the start's wins
        #expect(SetStemDirection.current(at: Self.slot(1), in: pair) == .down)

        let rest = Self.score([[.rest(duration: .quarter)]])
        #expect(SetStemDirection.unit(of: Self.slot(0), in: rest) == nil)
        #expect(SetStemDirection.unit(of: Self.slot(5), in: rest) == nil)
    }

    // MARK: - Layout

    @Test("a beam write turns a group the voice's side draws, in a measure split into voices")
    @available(macOS 15.0, iOS 16.0, *)
    func beamWriteBeatsVoiceSide() throws {
        // MuseScore's voice 1 (index 0) is forced up in a two-voice bar, over notes high enough to point down.
        var score = Self.score([
            [72, 74, 76, 77].map { .chord(Self.chord($0, .eighth)) } + [.chord(Self.chord(67, .half))],
            [.chord(Self.chord(55, .whole))],
        ])
        #expect(Self.stems(score).first?.prefix(4) == [.up, .up, .up, .up])
        _ = try SetStemDirection(at: Self.slot(1), direction: .down).apply(to: &score)
        #expect(Self.stems(score).first?.prefix(4) == [.down, .down, .down, .down])
    }

    /// Each voice's chord stems in the laid-out score.
    @available(macOS 15.0, iOS 16.0, *)
    private static func stems(_ score: Score) -> [[StemDirection]] {
        let doc = LayoutArticulationTests.laidOut(score)
        var stems: [Int: [StemDirection]] = [:]
        for element in doc.systems.first?.measures.first?.elements ?? [] {
            if case let .chord(_, _, stem, _, _, _, _, voiceIndex, _, _, _) = element {
                stems[voiceIndex, default: []].append(stem)
            }
        }
        return stems.keys.sorted().map { stems[$0] ?? [] }
    }
}
