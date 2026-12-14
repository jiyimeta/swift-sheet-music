import SheetMusicCore
import SheetMusicFoundation
import SheetMusicXMLTools

/// First and second endings. MusicXML writes them as `<ending>` inside `<barline>`, usually on the first part only;
/// they become the same `.volta` spanner pair the MSCX reader builds: a begin side on the first measure of the
/// ending, lasting a number of measures, and an end marker where it stops. Both sit on the top staff.
enum MusicXMLVoltaDecoder {
    struct Volta: Equatable {
        let startMeasure: Int
        let measureCount: Int
        let endings: [Int]
        /// The `<ending>`'s own text, or the ending numbers as MuseScore prints them ("1.", "1. 2.").
        let text: String
        /// `type="stop"` draws a closing hook, `type="discontinue"` leaves the bracket open.
        let closed: Bool
    }

    /// The endings of the first part that writes any.
    static func voltas(root: XMLTreeNode) -> [Volta] {
        for part in root.all("part") {
            let voltas = voltas(part: part)
            if !voltas.isEmpty { return voltas }
        }
        return []
    }

    private static func voltas(part: XMLTreeNode) -> [Volta] {
        var found: [Volta] = []
        var open: (measure: Int, endings: [Int], text: String)?
        for (index, measure) in part.all("measure").enumerated() {
            for ending in measure.all("barline").flatMap({ $0.all("ending") }) {
                switch ending.attributes["type"] {
                case "start":
                    let endings = (ending.attributes["number"] ?? "")
                        .split { !$0.isNumber }
                        .compactMap { Int($0) }
                    guard !endings.isEmpty else { continue }
                    let text = ending.text.isEmpty ? endings.map { "\($0)." }.joined(separator: " ") : ending.text
                    open = (index, endings, text)
                case "stop", "discontinue":
                    guard let start = open else { continue }
                    found.append(Volta(
                        startMeasure: start.measure,
                        measureCount: index - start.measure + 1,
                        endings: start.endings,
                        text: start.text,
                        closed: ending.attributes["type"] == "stop",
                    ))
                    open = nil
                default:
                    continue
                }
            }
        }
        return found
    }

    static func adding(_ voltas: [Volta], to parts: [Part]) -> [Part] {
        guard !voltas.isEmpty, let part = parts.first, !part.staves.isEmpty else { return parts }
        var staves = part.staves.values
        var measures = staves[0].measures

        func insert(_ spanner: Spanner, atMeasure index: Int) {
            guard measures.indices.contains(index), !measures[index].voices.isEmpty else { return }
            var elements = measures[index].voices[0].elements.values
            elements.insert(.spanner(spanner), at: 0)
            measures[index].voices[0].elements = IdentifiedArray(elements)
        }

        // Back to front: where one ending stops on the measure the next one starts, each insertion goes to the front
        // of the voice, so the end marker lands ahead of the next begin side.
        for volta in voltas.reversed() {
            insert(
                Spanner(
                    kind: .volta,
                    rawType: "Volta",
                    nextMeasuresOffset: volta.measureCount,
                    voltaEndings: volta.endings,
                    beginText: volta.text,
                    lineProperties: Spanner.LineProperties(endHook: volta.closed ? .hook90 : Spanner.LineHookType.none),
                ),
                atMeasure: volta.startMeasure,
            )
            insert(
                Spanner(kind: .volta, rawType: "Volta", visible: false),
                atMeasure: volta.startMeasure + volta.measureCount,
            )
        }

        staves[0].measures = measures
        var result = parts
        result[0].staves = IdentifiedArray(staves)
        return result
    }
}
