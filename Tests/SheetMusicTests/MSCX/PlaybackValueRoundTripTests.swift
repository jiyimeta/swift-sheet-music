import Foundation
@testable import SheetMusicCore
@testable import SheetMusicMIDI
@testable import SheetMusicMSCX
import Testing

/// The user's vibrato / chord-line playback values ride in `<ssmWidth>`, `<ssmSpeed>`, `<ssmDepth>` and `<ssmLength>`,
/// each written only when present, so a score that never set one saves exactly as before. A vibrato's on/off switch is
/// MuseScore's own `<play>`, which every spanner and every articulation reads and writes.
@Suite("Playback value MSCX round-trip")
struct PlaybackValueRoundTripTests {
    typealias Vibrato = VibratoTrillRoundTripTests

    static func vibratoScore(_ children: String = "", type: String = "guitarVibrato") throws -> Score {
        try MSCXParser.parse(Data(Vibrato.mscx(
            spanner: "Vibrato",
            payload: "<Vibrato><subtype>\(type)</subtype>\(children)</Vibrato>",
        ).utf8))
    }

    static func vibratoPlayback(_ score: Score) throws -> VibratoPlayback {
        try #require(Vibrato.beginSpanner(score, kind: .vibrato).vibrato).playback
    }

    static func articulationScore(subtype: String = "wiggleSawtooth", children: String = "") throws -> Score {
        try ChordLineRoundTripTests.parse(ChordLineRoundTripTests.mscx(
            chordLineXML: "<Articulation><subtype>\(subtype)</subtype>\(children)</Articulation>",
        ))
    }

    static func articulation(_ score: Score) throws -> ChordArticulation {
        try #require(ChordLineRoundTripTests.firstChord(score).articulations.first)
    }

    static func chordLineScore(_ children: String = "", subtype: Int = 1) throws -> Score {
        try ChordLineRoundTripTests.parse(ChordLineRoundTripTests.mscx(
            chordLineXML: "<ChordLine><subtype>\(subtype)</subtype>\(children)</ChordLine>",
        ))
    }

    static func chordLine(_ score: Score) throws -> ChordLine {
        try #require(ChordLineRoundTripTests.firstChord(score).chordLines.first)
    }

    // MARK: - Vibrato line

    @Test
    func vibratoValuesRoundTrip() throws {
        let score = try Self.vibratoScore("<play>0</play><ssmWidth>35.5</ssmWidth><ssmSpeed>4</ssmSpeed>")
        let expected = VibratoPlayback(widthCents: 35.5, cyclesPerQuarter: 4, plays: false)
        #expect(try Self.vibratoPlayback(score) == expected)

        let (xml, reparsed) = try Vibrato.save(score)
        #expect(xml.contains("<ssmWidth>35.5</ssmWidth>"))
        #expect(xml.contains("<ssmSpeed>4</ssmSpeed>"))
        #expect(xml.contains("<play>0</play>"))
        #expect(try Self.vibratoPlayback(reparsed) == expected)
    }

    // MARK: - Vibrato line: MuseScore's <play>

    /// The way MuseScore 4 saves a vibrato line set not to play: `<play>0</play>` after the `<subtype>`
    /// (`TWrite::write(const Vibrato*)` → `writeProperties(const Spanner*)` → `Pid::PLAY`).
    @Test
    func museScoreSilencedVibratoReadsAsNotPlaying() throws {
        let score = try Self.vibratoScore("<play>0</play>", type: "vibratoSawtooth")
        #expect(try Self.vibratoPlayback(score) == VibratoPlayback(plays: false))
        let track = try #require(MidiRenderer.render(score: score).tracks.first)
        #expect(!track.events.contains { if case .pitchBend = $0.event { true } else { false } })
    }

    @Test
    func silencedVibratoWritesPlayOnceAfterItsSubtypeAndResavesIdentically() throws {
        let (xml, reparsed) = try Vibrato.save(Self.vibratoScore("<play>0</play>", type: "vibratoSawtooth"))
        #expect(xml.components(separatedBy: "<play>").count == 2)
        #expect(Self.follows("<play>0</play>", "<subtype>vibratoSawtooth</subtype>", in: xml))
        #expect(try Vibrato.save(reparsed).xml == xml)
    }

    @Test
    func playingVibratoWritesNoPlay() throws {
        for children in ["", "<play>1</play>"] {
            let (xml, reparsed) = try Vibrato.save(Self.vibratoScore(children))
            #expect(!xml.contains("<play>"), "children: '\(children)'")
            #expect(try Self.vibratoPlayback(reparsed).plays)
        }
    }

    /// A vibrato's switch is `VibratoPlayback.plays` alone: its line properties are neither read nor written, so a
    /// spanner built in code with both set still writes one `<play>`, from the vibrato's own value.
    @Test
    func vibratoPlayComesFromItsPlaybackAlone() throws {
        var score = try Self.vibratoScore()
        let voice = score.parts[0].staves[0].measures[0].voices[0]
        let index = try #require(voice.elements.firstIndex {
            if case let .spanner(spanner) = $0 { spanner.kind == .vibrato && !spanner.isEndMarker } else { false }
        })
        let slot = VoiceElementID(
            staff: StaffAddress(partIndex: 0, staffIndexInPart: 0), measureIndex: 0, voiceIndex: 0,
            elementIndex: index,
        )
        var line = try Vibrato.beginSpanner(score, kind: .vibrato)
        line.lineProperties = Spanner.LineProperties(playsBack: false)
        score[slot] = .spanner(line)
        #expect(try !Vibrato.save(score).xml.contains("<play>"))

        line.vibrato?.playback = VibratoPlayback(plays: false)
        score[slot] = .spanner(line)
        #expect(try Vibrato.save(score).xml.components(separatedBy: "<play>").count == 2)
    }

    @Test
    func vibratoWithoutPlayOrValuesSavesAsBefore() throws {
        let (xml, reparsed) = try Vibrato.save(Self.vibratoScore())
        #expect(!xml.contains("<play>"))
        #expect(!xml.contains("ssm"))
        #expect(Self.follows("</Vibrato>", "<subtype>guitarVibrato</subtype>", in: xml))
        #expect(try Vibrato.save(reparsed).xml == xml)
    }

    /// Whether `later` comes right after `earlier` in `xml`, whitespace between them aside.
    private static func follows(_ later: String, _ earlier: String, in xml: String) -> Bool {
        guard let first = xml.range(of: earlier) else { return false }
        return xml[first.upperBound...].drop { $0.isWhitespace }.hasPrefix(later)
    }

    @Test
    func vibratoOrderIsSubtypeThenPayloadMarkupThenSsmChildren() throws {
        let score = try Self.vibratoScore("<foo>1</foo><ssmWidth>35</ssmWidth>")
        let (xml, _) = try Vibrato.save(score)
        let subtype = try #require(xml.range(of: "<subtype>guitarVibrato</subtype>"))
        let foo = try #require(xml.range(of: "<foo>1</foo>"))
        let width = try #require(xml.range(of: "<ssmWidth>35</ssmWidth>"))
        #expect(subtype.lowerBound < foo.lowerBound)
        #expect(foo.lowerBound < width.lowerBound)
    }

    @Test
    func unsetVibratoWritesNoSsmChild() throws {
        let (xml, reparsed) = try Vibrato.save(Self.vibratoScore())
        #expect(!xml.contains("ssm"))
        #expect(try Self.vibratoPlayback(reparsed) == .unset)
    }

    @Test
    func vibratoPlayAndSsmChildrenAreNotLeftInThePayloadBag() throws {
        let score = try Self.vibratoScore("<play>0</play><ssmWidth>35</ssmWidth><ssmSpeed>4</ssmSpeed>")
        #expect(try Vibrato.beginSpanner(score, kind: .vibrato).payloadMarkup.isEmpty)
    }

    @Test
    func vibratoMalformedValuesDecodeAsAbsent() throws {
        for text in ["abc", "nan", "inf", "-inf", ""] {
            let score = try Self.vibratoScore("<ssmWidth>\(text)</ssmWidth><ssmSpeed>\(text)</ssmSpeed>")
            #expect(try Self.vibratoPlayback(score) == .unset, "text: '\(text)'")
        }
    }

    @Test
    func vibratoOutOfRangeValuesAreClamped() throws {
        let score = try Self.vibratoScore("<ssmWidth>9999</ssmWidth><ssmSpeed>0.01</ssmSpeed>")
        let playback = try Self.vibratoPlayback(score)
        #expect(playback.widthCents == 200)
        #expect(playback.cyclesPerQuarter == 0.25)
    }

    @Test
    func vibratoDefaultEqualValueDecodesAsNil() throws {
        // guitarVibrato's defaults are 20 cents at 3 cycles per quarter.
        let score = try Self.vibratoScore("<ssmWidth>20</ssmWidth><ssmSpeed>3</ssmSpeed>")
        #expect(try Self.vibratoPlayback(score) == .unset)
    }

    /// MuseScore reads `<play>` as an integer (`XmlReader::readBool`, `readInt() != 0`), and text that is not one —
    /// `false`, an empty element — reads as 0. Absent, the vibrato plays.
    @Test
    func vibratoPlayReadsAsMuseScoreReadsIt() throws {
        for text in ["0", "false", ""] {
            let score = try Self.vibratoScore("<play>\(text)</play>")
            #expect(try Self.vibratoPlayback(score).plays == false, "text: '\(text)'")
        }
        for text in ["1", "2"] {
            let score = try Self.vibratoScore("<play>\(text)</play>")
            #expect(try Self.vibratoPlayback(score).plays == true, "text: '\(text)'")
        }
        #expect(try Self.vibratoPlayback(Self.vibratoScore()).plays == true)
    }

    // MARK: - Vibrato articulation

    @Test
    func articulationValuesRoundTrip() throws {
        let score = try Self.articulationScore(
            children: "<play>0</play><ssmWidth>30</ssmWidth><ssmSpeed>3.5</ssmSpeed>",
        )
        let expected = VibratoPlayback(widthCents: 30, cyclesPerQuarter: 3.5, plays: false)
        #expect(try Self.articulation(score).kind == .vibratoSawtooth)
        #expect(try Self.articulation(score).vibratoPlayback == expected)

        let (xml, reparsed) = try Vibrato.save(score)
        #expect(xml.contains("<ssmWidth>30</ssmWidth>"))
        #expect(xml.contains("<ssmSpeed>3.5</ssmSpeed>"))
        #expect(xml.contains("<play>0</play>"))
        #expect(try Self.articulation(reparsed).vibratoPlayback == expected)
    }

    // MARK: - Vibrato articulation: MuseScore's <play>

    /// MuseScore writes an articulation's `<play>0</play>` right after its `<subtype>`
    /// (`TWrite::writeProperties(const Articulation*)`), and reads it back (`setPlayArticulation`).
    @Test
    func museScoreSilencedArticulationReadsAsNotPlaying() throws {
        let score = try Self.articulationScore(children: "<play>0</play>")
        #expect(try Self.articulation(score).vibratoPlayback == VibratoPlayback(plays: false))
        let track = try #require(MidiRenderer.render(score: score).tracks.first)
        #expect(!track.events.contains { if case .pitchBend = $0.event { true } else { false } })
    }

    @Test
    func silencedArticulationWritesPlayOnceAfterItsSubtypeAndResavesIdentically() throws {
        let (xml, reparsed) = try Vibrato.save(Self.articulationScore(children: "<play>0</play>"))
        #expect(xml.components(separatedBy: "<play>").count == 2)
        #expect(Self.follows("<play>0</play>", "<subtype>wiggleSawtooth</subtype>", in: xml))
        #expect(try Vibrato.save(reparsed).xml == xml)
    }

    @Test
    func playingArticulationWritesNoPlay() throws {
        for children in ["", "<play>1</play>"] {
            let (xml, reparsed) = try Vibrato.save(Self.articulationScore(children: children))
            #expect(!xml.contains("<play>"), "children: '\(children)'")
            #expect(try Self.articulation(reparsed).vibratoPlayback.plays)
        }
    }

    @Test
    func articulationSsmChildrenFollowSubtype() throws {
        let score = try Self.articulationScore(children: "<ssmWidth>30</ssmWidth>")
        let (xml, _) = try Vibrato.save(score)
        let subtype = try #require(xml.range(of: "<subtype>wiggleSawtooth</subtype>"))
        let width = try #require(xml.range(of: "<ssmWidth>30</ssmWidth>"))
        #expect(subtype.upperBound <= width.lowerBound)
    }

    @Test
    func unsetArticulationWritesNoSsmChild() throws {
        let (xml, reparsed) = try Vibrato.save(Self.articulationScore())
        #expect(!xml.contains("ssm"))
        #expect(try Self.articulation(reparsed).vibratoPlayback == .unset)
    }

    @Test
    func nonVibratoArticulationIgnoresSsmChildren() throws {
        let score = try Self.articulationScore(subtype: "articStaccatoAbove", children: "<ssmWidth>30</ssmWidth>")
        #expect(try Self.articulation(score).vibratoPlayback == .unset)
        let (xml, _) = try Vibrato.save(score)
        #expect(!xml.contains("ssm"))
    }

    @Test
    func articulationMalformedAndOutOfRangeValues() throws {
        let malformed = try Self.articulationScore(children: "<ssmWidth>nan</ssmWidth><ssmSpeed>x</ssmSpeed>")
        #expect(try Self.articulation(malformed).vibratoPlayback == .unset)

        let wide = try Self.articulationScore(children: "<ssmWidth>1</ssmWidth><ssmSpeed>100</ssmSpeed>")
        let playback = try Self.articulation(wide).vibratoPlayback
        #expect(playback.widthCents == 5)
        #expect(playback.cyclesPerQuarter == 8)

        // wiggleSawtooth's defaults are 24 cents at 2 cycles per quarter.
        let same = try Self.articulationScore(children: "<ssmWidth>24</ssmWidth><ssmSpeed>2</ssmSpeed>")
        #expect(try Self.articulation(same).vibratoPlayback == .unset)
    }

    // MARK: - Chord line

    @Test
    func chordLineValuesRoundTrip() throws {
        let score = try Self.chordLineScore("<ssmDepth>7</ssmDepth><ssmLength>0.75</ssmLength>")
        let expected = ChordLinePlayback(depthSemitones: 7, lengthFraction: 0.75)
        #expect(try Self.chordLine(score).playback == expected)

        let (xml, reparsed) = try Vibrato.save(score)
        #expect(xml.contains("<ssmDepth>7</ssmDepth>"))
        #expect(xml.contains("<ssmLength>0.75</ssmLength>"))
        #expect(try Self.chordLine(reparsed).playback == expected)
    }

    @Test
    func chordLineSsmChildrenFollowLengthYAndPrecedeProperties() throws {
        let score = try Self.chordLineScore(
            "<lengthY>2</lengthY><ssmDepth>7</ssmDepth><visible>0</visible>",
        )
        let (xml, _) = try Vibrato.save(score)
        let lengthY = try #require(xml.range(of: "<lengthY>2</lengthY>"))
        let depth = try #require(xml.range(of: "<ssmDepth>7</ssmDepth>"))
        let visible = try #require(xml.range(of: "<visible>0</visible>"))
        #expect(lengthY.upperBound <= depth.lowerBound)
        #expect(depth.upperBound <= visible.lowerBound)
    }

    @Test
    func unsetChordLineWritesNoSsmChild() throws {
        let (xml, reparsed) = try Vibrato.save(Self.chordLineScore())
        #expect(!xml.contains("ssm"))
        #expect(try Self.chordLine(reparsed).playback == .unset)
    }

    @Test
    func chordLineMalformedOutOfRangeAndDefaultValues() throws {
        let malformed = try Self.chordLineScore("<ssmDepth>inf</ssmDepth><ssmLength>zz</ssmLength>")
        #expect(try Self.chordLine(malformed).playback == .unset)

        let clamped = try Self.chordLineScore("<ssmDepth>50</ssmDepth><ssmLength>0.01</ssmLength>")
        let playback = try Self.chordLine(clamped).playback
        #expect(playback.depthSemitones == 12)
        #expect(playback.lengthFraction == 0.1)

        // A scoop's defaults are 4 semitones over 0.3 of the note.
        let same = try Self.chordLineScore("<ssmDepth>4</ssmDepth><ssmLength>0.3</ssmLength>", subtype: 4)
        #expect(try Self.chordLine(same).playback == .unset)
    }
}
