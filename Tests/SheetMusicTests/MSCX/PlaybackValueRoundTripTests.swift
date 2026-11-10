import Foundation
@testable import SheetMusicCore
@testable import SheetMusicMSCX
import Testing

/// The user's vibrato / chord-line playback values ride in `<ssmWidth>`, `<ssmSpeed>`, `<ssmPlay>`, `<ssmDepth>` and
/// `<ssmLength>`, each written only when present, so a score that never set one saves exactly as before.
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
        let score = try Self.vibratoScore("<ssmWidth>35.5</ssmWidth><ssmSpeed>4</ssmSpeed><ssmPlay>0</ssmPlay>")
        let expected = VibratoPlayback(widthCents: 35.5, cyclesPerQuarter: 4, plays: false)
        #expect(try Self.vibratoPlayback(score) == expected)

        let (xml, reparsed) = try Vibrato.save(score)
        #expect(xml.contains("<ssmWidth>35.5</ssmWidth>"))
        #expect(xml.contains("<ssmSpeed>4</ssmSpeed>"))
        #expect(xml.contains("<ssmPlay>0</ssmPlay>"))
        #expect(try Self.vibratoPlayback(reparsed) == expected)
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
    func vibratoSsmChildrenAreNotLeftInThePayloadBag() throws {
        let score = try Self.vibratoScore("<ssmWidth>35</ssmWidth><ssmSpeed>4</ssmSpeed><ssmPlay>0</ssmPlay>")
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

    @Test
    func vibratoPlayIsFalseOnlyForZero() throws {
        let off = try Self.vibratoScore("<ssmPlay>0</ssmPlay>")
        #expect(try Self.vibratoPlayback(off).plays == false)
        for text in ["1", "yes", ""] {
            let score = try Self.vibratoScore("<ssmPlay>\(text)</ssmPlay>")
            #expect(try Self.vibratoPlayback(score).plays == true, "text: '\(text)'")
        }
    }

    // MARK: - Vibrato articulation

    @Test
    func articulationValuesRoundTrip() throws {
        let score = try Self.articulationScore(
            children: "<ssmWidth>30</ssmWidth><ssmSpeed>3.5</ssmSpeed><ssmPlay>0</ssmPlay>",
        )
        let expected = VibratoPlayback(widthCents: 30, cyclesPerQuarter: 3.5, plays: false)
        #expect(try Self.articulation(score).kind == .vibratoSawtooth)
        #expect(try Self.articulation(score).vibratoPlayback == expected)

        let (xml, reparsed) = try Vibrato.save(score)
        #expect(xml.contains("<ssmWidth>30</ssmWidth>"))
        #expect(xml.contains("<ssmSpeed>3.5</ssmSpeed>"))
        #expect(xml.contains("<ssmPlay>0</ssmPlay>"))
        #expect(try Self.articulation(reparsed).vibratoPlayback == expected)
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
