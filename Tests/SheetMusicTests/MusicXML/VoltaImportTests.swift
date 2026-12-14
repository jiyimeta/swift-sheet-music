import Foundation
@testable import SheetMusic
@testable import SheetMusicCore
@testable import SheetMusicMIDI
@testable import SheetMusicMusicXML
import Testing

/// `<ending>` barlines become volta spanners, so playback takes the right ending on each pass.
struct VoltaImportTests {
    /// Four measures, `|: 1 | 2 (ending 1) :| 3 (ending 2) | 4`.
    private static func score(endingTwoType: String = "stop", endingText: String = "") throws -> Score {
        func note(_ barlines: String = "", left: String = "", number: Int) -> String {
            let time = "<time><beats>4</beats><beat-type>4</beat-type></time>"
            let attributes = number == 1 ? "<attributes><divisions>1</divisions>\(time)</attributes>" : ""
            return """
            <measure number="\(number)">
              \(attributes)
              \(left)
              <note><pitch><step>C</step><octave>4</octave></pitch><duration>4</duration><type>whole</type></note>
              \(barlines)
            </measure>
            """
        }
        let xml = """
        <?xml version="1.0" encoding="UTF-8"?>
        <score-partwise version="4.0">
          <part-list><score-part id="P1"><part-name>Flute</part-name></score-part></part-list>
          <part id="P1">
            \(note(left: #"<barline location="left"><repeat direction="forward"/></barline>"#, number: 1))
            \(note(
                #"<barline location="right"><ending number="1" type="stop"/><repeat direction="backward"/></barline>"#,
                left: "<barline location=\"left\"><ending number=\"1\" type=\"start\">\(endingText)</ending></barline>",
                number: 2,
            ))
            \(note(
                "<barline location=\"right\"><ending number=\"2\" type=\"\(endingTwoType)\"/></barline>",
                left: #"<barline location="left"><ending number="2" type="start"/></barline>"#,
                number: 3,
            ))
            \(note(number: 4))
          </part>
        </score-partwise>
        """
        return try SheetMusic.loadScore(bytes: Data(xml.utf8))
    }

    private static func beginSides(_ score: Score) -> [(measure: Int, spanner: Spanner)] {
        score.parts[0].staves[0].measures.enumerated().flatMap { index, measure in
            measure.voices[0].elements.values.compactMap { element in
                guard case let .spanner(spanner) = element, spanner.kind == .volta, !spanner.isEndMarker
                else { return nil }
                return (index, spanner)
            }
        }
    }

    @Test func importsBothEndings() throws {
        let voltas = try Self.beginSides(Self.score())
        #expect(voltas.map(\.measure) == [1, 2])
        #expect(voltas.map(\.spanner.voltaEndings) == [[1], [2]])
        #expect(voltas.map(\.spanner.nextMeasuresOffset) == [1, 1])
        #expect(voltas.map(\.spanner.beginText) == ["1.", "2."])
    }

    @Test func playbackSkipsTheFirstEndingOnTheSecondPass() throws {
        let unroll = try MidiRenderer.playbackUnroll(score: Self.score())
        #expect(unroll.spans.map(\.measureIndex) == [0, 1, 0, 2, 3])
    }

    @Test func discontinueLeavesTheBracketOpen() throws {
        let voltas = try Self.beginSides(Self.score(endingTwoType: "discontinue"))
        #expect(voltas.map { $0.spanner.lineProperties?.endHook } == [.hook90, Spanner.LineHookType.none])
    }

    @Test func keepsTheEndingsOwnText() throws {
        let voltas = try Self.beginSides(Self.score(endingText: "1st time"))
        #expect(voltas.first?.spanner.beginText == "1st time")
    }
}
