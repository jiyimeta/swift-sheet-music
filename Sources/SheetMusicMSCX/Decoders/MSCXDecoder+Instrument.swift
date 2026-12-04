import SheetMusicCore
import SheetMusicFoundation
import SheetMusicXMLTools

extension Instrument {
    /// Every `<Instrument>` child this decoder reads. Anything else
    /// becomes preserved markup — see `PreservedXML`.
    ///
    /// Two entries look preservable and are not.
    ///
    /// `<instrumentId>` genuinely loses information — MuseScore writes
    /// the `id` ATTRIBUTE as the instrument-template id and the ELEMENT
    /// as the MusicXML Sound ID, two different values, and this decoder
    /// collapses them by reading the element only as a fallback. But it
    /// cannot be recovered through preserved markup, because the
    /// encoder SYNTHESIZES `<instrumentId>drum.group.set</instrumentId>`
    /// for a percussion kit: a programmatically built drumset score
    /// would encode, decode back with that synthesized tag captured as
    /// preserved markup, and no longer compare equal to itself.
    /// Recovering the Sound ID needs `Instrument` to model it.
    ///
    /// `<InstrumentLabel>` is MuseScore 5's wrapper for `<longName>` /
    /// `<shortName>`, which are read out of it above and re-emitted in
    /// MuseScore 4's direct-child form. Preserving the wrapper too
    /// would write the same names twice and leave the copy stale the
    /// moment a host renames the instrument.
    ///
    /// `<Tablature>` is MuseScore 2's spelling for `<StringData>`. Both are
    /// consumed, and the encoder re-emits the typed value as `<StringData>`.
    private static let consumedInstrumentChildren: Set = [
        "Articulation", "Channel", "Drum", "InstrumentLabel", "instrumentId",
        "longName", "maxPitchA", "maxPitchP", "minPitchA", "minPitchP",
        "shortName", "StringData", "Tablature", "trackName", "transposeChromatic",
        "transposeDiatonic", "useDrumset",
    ]

    /// Every `<Drum>` child this decoder reads. The rest — MuseScore 4.5+'s `<variants>`, `<panelRow>` and
    /// `<panelColumn>` — becomes the entry's preserved markup.
    private static let consumedDrumChildren: Set = [
        "head", "line", "name", "noteheads", "shortcut", "stem", "voice",
    ]

    /// The `<transposeDiatonic>` / `<transposeChromatic>` pair, both defaulting to 0 when omitted. A pair with either
    /// value outside `Instrument`'s ranges, or text that is not an `Int` (non-numeric, or too long to fit), reads as
    /// (0, 0) — both fields, never one — so a file cannot put an unbounded value into arithmetic such as
    /// `writtenFifthsOffset`. An off-table in-range pair such as (−2, −2) reads as written.
    private static func transposition(of node: XMLTreeNode) -> (diatonic: Int, chromatic: Int) {
        func value(_ name: String) -> Int? {
            guard let text = node.first(name)?.text else { return 0 }
            return Int(text)
        }
        guard let diatonic = value("transposeDiatonic"), let chromatic = value("transposeChromatic"),
              transpositionIsInRange(diatonic: diatonic, chromatic: chromatic)
        else { return (0, 0) }
        return (diatonic, chromatic)
    }

    static func decode(_ node: XMLTreeNode) throws -> Instrument {
        // Both `<Instrument id="...">` and `<Instrument><instrumentId>...` forms exist;
        // some scores omit both — fall back to "" rather than failing.
        let id = node.attributes["id"] ?? node.first("instrumentId")?.text ?? ""
        let articulations = try node.all("Articulation").map { try InstrumentArticulation.decode($0) }
        let channelNodes = node.all("Channel")
        let channels: [InstrumentChannel]
        if channelNodes.isEmpty {
            channels = [InstrumentChannel()]
        } else {
            channels = try channelNodes.map { try InstrumentChannel.decode($0) }
        }
        // MuseScore 5.x wraps longName/shortName inside <InstrumentLabel>;
        // MuseScore 4.x has them as direct children. Accept either.
        let label = node.first("InstrumentLabel")
        let longName = label?.first("longName")?.text ?? node.first("longName")?.text
        let shortName = label?.first("shortName")?.text ?? node.first("shortName")?.text
        let preservedMarkup = node.preservedMarkup(consuming: consumedInstrumentChildren)
        // <useDrumset>1</useDrumset> marks the instrument as a percussion kit.
        // The renderer routes drumset parts to GM channel 10 (0-indexed: 9).
        let useDrumset = (node.first("useDrumset")?.text).flatMap { Int($0) } == 1
        // <Drum pitch="42"><head>cross</head><line>-1</line><voice>0</voice><name>…</name><stem>1</stem></Drum>
        // — the whole per-pitch engraving entry. `<line>` is the one child that is load-bearing enough to skip
        // the entry over: without it there is nothing to place the notehead by. The others fall back to the GM
        // conventions rather than dropping the drum, because a `<Drum>` that reaches MuseScore without them is
        // ignored outright.
        var drumset: [Int: DrumsetEntry] = [:]
        for drum in node.all("Drum") {
            guard let pitchStr = drum.attributes["pitch"],
                  let pitch = Int(pitchStr),
                  let lineStr = drum.first("line")?.text,
                  let line = Int(lineStr) else { continue }
            let fallback = GMDrumset.entry(forPitch: pitch, line: line)
            // `<noteheads>` makes the drum MuseScore's custom group whatever `<head>` says: MuseScore writes that
            // group as a normal head plus its glyphs, so a 2.x reader still draws the drum (`Drumset::save`,
            // `readDrumProperties`).
            let noteheads = drum.first("noteheads").map(DrumsetNoteheads.decode)
            drumset[pitch] = DrumsetEntry(
                name: drum.first("name")?.text ?? fallback.name,
                head: noteheads == nil ? drum.first("head")?.text ?? fallback.head : "custom",
                line: line,
                voiceIndex: (drum.first("voice")?.text).flatMap { Int($0) } ?? fallback.voiceIndex,
                stem: (drum.first("stem")?.text).flatMap { Int($0) } ?? fallback.stem,
                shortcut: drum.first("shortcut")?.text,
                noteheads: noteheads,
                preservedMarkup: drum.preservedMarkup(consuming: consumedDrumChildren),
            )
        }
        let pair = transposition(of: node)
        return Instrument(
            id: id,
            longName: longName,
            shortName: shortName,
            trackName: node.first("trackName")?.text,
            minPitchPlayable: node.first("minPitchP").flatMap { Int($0.text) },
            maxPitchPlayable: node.first("maxPitchP").flatMap { Int($0.text) },
            minPitchAmateur: node.first("minPitchA").flatMap { Int($0.text) },
            maxPitchAmateur: node.first("maxPitchA").flatMap { Int($0.text) },
            articulations: articulations,
            channels: channels,
            useDrumset: useDrumset,
            drumset: drumset,
            stringData: StringData.decode(inInstrument: node),
            // `<transposeDiatonic>` / `<transposeChromatic>` are omitted for a concert-pitch
            // instrument; both default to 0, which `Instrument` reads as non-transposing.
            transposeDiatonic: pair.diatonic,
            transposeChromatic: pair.chromatic,
            preservedMarkup: preservedMarkup,
        )
    }
}

extension DrumsetNoteheads {
    /// `<noteheads>`: a SMuFL glyph name under each duration's `NoteHeadType` tag (`readDrumProperties`). A duration
    /// it does not name keeps MuseScore's default glyph.
    static func decode(_ node: XMLTreeNode) -> DrumsetNoteheads {
        var noteheads = DrumsetNoteheads()
        for child in node.children {
            switch child.name {
            case "whole": noteheads.whole = child.text
            case "half": noteheads.half = child.text
            case "quarter": noteheads.quarter = child.text
            case "breve": noteheads.breve = child.text
            default: continue
            }
        }
        return noteheads
    }
}
