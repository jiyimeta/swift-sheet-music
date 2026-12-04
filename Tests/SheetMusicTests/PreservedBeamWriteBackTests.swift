import Foundation
@testable import SheetMusicCore
@testable import SheetMusicMSCX
import SheetMusicXMLTools
import Testing

/// A `<Beam>` read from a file stays in the voice as preserved markup, for the children the model does not hold
/// (`<eid>`, `<l1>`, `<l2>`), and is written back in place of the encoder's own; its `<visible>` and `<StemDirection>`
/// are the model's, so a `SetStemDirection` or a `SetBeamVisible` survives a save and a reopen
/// (`Voice.patchingPreservedBeam`). Before, the node went back verbatim and reopening the file undid the edit.
@Suite("A preserved <Beam> writes the model's visibility and stem direction")
struct PreservedBeamWriteBackTests {
    /// `[0]` the `<Beam>`, `[1]` its leading eighth.
    private static let leader = VoiceElementID(
        staff: StaffAddress(partIndex: 0, staffIndexInPart: 0), measureIndex: 0, voiceIndex: 0, elementIndex: 1,
    )

    private static let eid = "<eid>nsqoUhyHuiO_gGhuyKbp1rI</eid>"

    private static func eighth(_ pitch: Int, _ tpc: Int) -> String {
        "<Chord><durationType>eighth</durationType><Note><pitch>\(pitch)</pitch><tpc>\(tpc)</tpc></Note></Chord>"
    }

    /// A one-bar score whose voice is `beam`, two eighths it leads, a quarter rest and a half rest.
    private static func score(beam: String) throws -> Score {
        let rests = "<Rest><durationType>quarter</durationType></Rest><Rest><durationType>half</durationType></Rest>"
        let xml = "<voice>\(beam)\(eighth(60, 14))\(eighth(62, 16))\(rests)</voice>"
        let voice = try Voice.decode(XMLTreeParser.parse(Data(xml.utf8)))
        return Score(division: 480, parts: [Part(
            id: "1", instrument: Instrument(id: "x"), staves: [Staff(measures: [Measure(voices: [voice])])],
        )])
    }

    /// The score's one voice as the encoder writes it.
    private static func encoded(_ score: Score) throws -> XMLTreeNode {
        try score.parts[0].staves[0].measures[0].voices[0].encode()
    }

    private static func beams(_ score: Score) throws -> [XMLTreeNode] {
        try encoded(score).children.filter { $0.name == "Beam" }
    }

    /// The leading chord of `score` saved and read back.
    private static func reread(_ score: Score) throws -> Chord? {
        let voice = try Voice.decode(encoded(score))
        guard case let .chord(chord) = voice.elements[1] else { return nil }
        return chord
    }

    private static func chord(_ score: Score) -> Chord? {
        guard case let .chord(chord)? = score[leader] else { return nil }
        return chord
    }

    /// Plans `intent` as a session would (`ScoreEditSession.notationCommand`) and applies it.
    private static func applying(_ intent: EditIntent, to score: Score) throws -> Score {
        var score = score
        let command = try #require(ScoreEditSession.notationCommand(for: intent, in: score))
        _ = try command.apply(to: &score)
        return score
    }

    @Test("Down and Auto written on a beam read with <StemDirection>up</StemDirection> save as one <Beam> saying so")
    func directionRewritesThePreservedBeam() throws {
        let source = try Self.score(beam: "<Beam><StemDirection>up</StemDirection></Beam>")
        #expect(Self.chord(source)?.beamStemDirection == .up, "control: the file's direction is read")
        #expect(try Self.beams(source).first?.first("StemDirection")?.text == "up", "control: and written back")

        let down = try Self.applying(.setStemDirection(at: Self.leader, direction: .down), to: source)
        let downBeams = try Self.beams(down)
        #expect(downBeams.count == 1)
        #expect(downBeams.first?.children.map(\.name) == ["StemDirection"])
        #expect(downBeams.first?.first("StemDirection")?.text == "down")
        #expect(try Self.reread(down)?.beamStemDirection == .down)

        let auto = try Self.applying(.setStemDirection(at: Self.leader, direction: nil), to: source)
        let autoBeams = try Self.beams(auto)
        #expect(autoBeams.count == 1)
        #expect(autoBeams.first?.children.contains { $0.name == "StemDirection" } == false)
        #expect(try Self.reread(auto)?.beamStemDirection == nil)
    }

    @Test("a direction joins a preserved <Beam>'s <eid>, <l1> and <l2> in MuseScore's order, and they stay")
    func directionJoinsTheOtherChildren() throws {
        let source = try Self.score(beam: "<Beam>\(Self.eid)<l1>-12</l1><l2>-14</l2></Beam>")
        #expect(Self.chord(source)?.beamStemDirection == nil, "control: the file sets no direction")

        let down = try Self.applying(.setStemDirection(at: Self.leader, direction: .down), to: source)
        let beams = try Self.beams(down)
        #expect(beams.count == 1)
        #expect(beams.first?.children.map(\.name) == ["eid", "StemDirection", "l1", "l2"])
        #expect(beams.first?.first("StemDirection")?.text == "down")
        #expect(beams.first?.first("l1")?.text == "-12")
        #expect(beams.first?.first("l2")?.text == "-14")
        #expect(try Self.reread(down)?.beamStemDirection == .down)
    }

    @Test("hiding a beam read from a file writes <visible>0</visible> into its <Beam>; showing it takes it out")
    func visibilityRewritesThePreservedBeam() throws {
        let shown = try Self.score(beam: "<Beam>\(Self.eid)<StemDirection>up</StemDirection><l1>3</l1></Beam>")
        var hidden = shown
        _ = try SetBeamVisible(at: Self.leader, visible: false).apply(to: &hidden)
        let hiddenBeams = try Self.beams(hidden)
        #expect(hiddenBeams.count == 1)
        #expect(hiddenBeams.first?.children.map(\.name) == ["eid", "visible", "StemDirection", "l1"])
        #expect(hiddenBeams.first?.first("visible")?.text == "0")
        #expect(try Self.reread(hidden)?.beamVisible == false)

        let read = try Self.score(beam: "<Beam><visible>0</visible><l1>3</l1></Beam>")
        #expect(Self.chord(read)?.beamVisible == false, "control: the file's hidden beam is read")
        var shownAgain = read
        _ = try SetBeamVisible(at: Self.leader, visible: true).apply(to: &shownAgain)
        let shownBeams = try Self.beams(shownAgain)
        #expect(shownBeams.count == 1)
        #expect(shownBeams.first?.children.map(\.name) == ["l1"])
        #expect(try Self.reread(shownAgain)?.beamVisible == true)
    }

    @Test("a file opened and saved without an edit writes each preserved <Beam> exactly as it read it")
    func untouchedBeamsReencodeUnchanged() throws {
        // A spelling the model reads as its default (`<visible>1</visible>`, `auto`) is the file's, and stays.
        let beams = [
            "<Beam>\(Self.eid)<visible>0</visible><StemDirection>up</StemDirection><l1>3</l1><l2>5</l2></Beam>",
            "<Beam><visible>1</visible><StemDirection>auto</StemDirection></Beam>",
            "<Beam/>",
        ]
        for beam in beams {
            let source = try XMLTreeParser.parse(Data(beam.utf8))
            #expect(try Self.beams(Self.score(beam: beam)) == [source], "\(beam)")
        }
    }
}
