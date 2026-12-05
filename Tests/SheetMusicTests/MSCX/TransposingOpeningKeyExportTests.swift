import Foundation
@testable import SheetMusicCore
@testable import SheetMusicMSCX
import Testing

/// `MSCXEncoderOptions.writesTransposingOpeningKey`: a transposing staff that opens with no key signature element gets
/// one written at its head, so MuseScore draws the written key — D major for a B♭ clarinet in concert C — instead of
/// a bare staff with an accidental on every F♯.
@Suite("Transposing staff opening key on export")
struct TransposingOpeningKeyExportTests {
    /// A B♭ clarinet (written a tone up, offset +2) in concert C whose first bar holds `head` ahead of one whole-note
    /// concert B♭4, over `measureCount` bars — what a flute part saved in C, read back without its dropped C-major
    /// signature and then set to B♭, looks like.
    private static func keylessClarinet(head: [VoiceElement] = [], measureCount: Int = 1) -> Score {
        var score = Score.blank(BlankScoreTemplate(
            title: "T",
            parts: [.init(
                instrumentID: "clarinet",
                staves: [.init(clefType: "G")],
                transposeDiatonic: -1,
                transposeChromatic: -2,
            )],
            measureCount: measureCount,
        ))
        score.parts.updateValue(at: 0) { partValue in
            partValue.staves.updateValue(at: 0) { staffValue in
                staffValue.measures[0].voices[0].elements = IdentifiedArray(head + [
                    .timeSignature(TimeSignature(numerator: 4, denominator: 4)),
                    .chord(Chord(duration: .whole, notes: [Note(pitch: 70, tpc: 12)])),
                ])
            }
        }
        return score
    }

    private static func xml(_ score: Score, version: MSCXVersion = .v4, opening: Bool) throws -> String {
        var options = MSCXEncoderOptions(targetVersion: version)
        options.writesTransposingOpeningKey = opening
        return try #require(String(bytes: MSCXEncoder.encode(score, options: options), encoding: .utf8))
    }

    private static func count(_ tag: String, in xml: String) -> Int {
        xml.components(separatedBy: tag).count - 1
    }

    private static func offset(of tag: String, in xml: String) throws -> String.Index {
        try #require(xml.range(of: tag)).lowerBound
    }

    /// The first `<KeySig>`'s children, whitespace dropped.
    private static func keySigBody(in xml: String) throws -> String {
        let open = try #require(xml.range(of: "<KeySig>"))
        let close = try #require(xml.range(of: "</KeySig>", range: open.upperBound ..< xml.endIndex))
        return String(xml[open.upperBound ..< close.lowerBound].filter { !$0.isWhitespace })
    }

    @Test("a keyless transposing staff gets its written key at the head", arguments: [MSCXVersion.v3, .v4])
    func keylessTransposingStaffGetsWrittenKey(version: MSCXVersion) throws {
        let score = Self.keylessClarinet()
        #expect(try !Self.xml(score, version: version, opening: false).contains("<KeySig>"))

        let xml = try Self.xml(score, version: version, opening: true)
        #expect(Self.count("<KeySig>", in: xml) == 1)
        let body = try Self.keySigBody(in: xml)
        switch version {
        case .v2, .v3:
            #expect(body == "<accidental>2</accidental>")
        case .v4:
            #expect(body == "<concertKey>0</concertKey><actualKey>2</actualKey>")
        }
        #expect(try Self.offset(of: "<KeySig>", in: xml) < Self.offset(of: "<TimeSig>", in: xml))
    }

    @Test("the key goes after the staff's opening clef")
    func keyFollowsOpeningClef() throws {
        let score = Self.keylessClarinet(head: [.clef(Clef(concertClefType: "G"))])
        let xml = try Self.xml(score, opening: true)
        #expect(try Self.offset(of: "<Clef>", in: xml) < Self.offset(of: "<KeySig>", in: xml))
        #expect(try Self.offset(of: "<KeySig>", in: xml) < Self.offset(of: "<TimeSig>", in: xml))
    }

    @Test("a tuplet that opens on the opening clef stays after the key")
    func keyStaysOutsideTupletOpeningOnClef() throws {
        var score = Self.keylessClarinet()
        score.parts.updateValue(at: 0) { partValue in
            partValue.staves.updateValue(at: 0) { staffValue in
                let triplet = Chord(duration: .quarter, notes: [Note(pitch: 70, tpc: 12)])
                staffValue.measures[0].voices[0] = Voice(
                    elements: [.clef(Clef(concertClefType: "G"))] + Array(repeating: .chord(triplet), count: 3)
                        + [.chord(Chord(duration: .half, notes: [Note(pitch: 70, tpc: 12)]))],
                    tuplets: [Tuplet(normalNotes: 2, actualNotes: 3, startIndex: 0, endIndex: 3)],
                )
            }
        }
        let xml = try Self.xml(score, opening: true)
        #expect(try Self.offset(of: "<KeySig>", in: xml) < Self.offset(of: "<Tuplet>", in: xml))
    }

    @Test("a key after the meter in the bar's leading run is the staff's opening key")
    func keyAfterMeterInLeadingRunIsNotDoubled() throws {
        var score = Self.keylessClarinet()
        score.parts.updateValue(at: 0) { partValue in
            partValue.staves.updateValue(at: 0) { staffValue in
                staffValue.measures[0].voices[0].elements = IdentifiedArray([
                    .timeSignature(TimeSignature(numerator: 4, denominator: 4)),
                    .keySignature(KeySignature(concertKey: 3)),
                    .chord(Chord(duration: .whole, notes: [Note(pitch: 70, tpc: 12)])),
                ])
            }
        }
        let xml = try Self.xml(score, opening: true)
        #expect(Self.count("<KeySig>", in: xml) == 1)
        #expect(xml.contains("<concertKey>3</concertKey>"))
    }

    @Test("a percussion staff of a transposing part takes no key")
    func percussionStaffTakesNoKey() throws {
        var score = Self.keylessClarinet()
        score.parts.updateValue(at: 0) { partValue in
            partValue.staves.updateValue(at: 0) { $0.group = "percussion" }
        }
        #expect(try !Self.xml(score, opening: true).contains("<KeySig>"))
    }

    @Test("a staff that declares its opening key keeps exactly that one")
    func declaredOpeningKeyIsNotDoubled() throws {
        let score = Self.keylessClarinet(head: [.keySignature(KeySignature(concertKey: -1))])
        let xml = try Self.xml(score, opening: true)
        #expect(Self.count("<KeySig>", in: xml) == 1)
        #expect(xml.contains("<concertKey>-1</concertKey>"))
    }

    @Test("only the first bar gets it")
    func onlyTheFirstBar() throws {
        let xml = try Self.xml(Self.keylessClarinet(measureCount: 3), opening: true)
        #expect(Self.count("<KeySig>", in: xml) == 1)
    }

    @Test("a concert-pitch staff is left alone")
    func concertPitchStaffIsLeftAlone() throws {
        let score = Score.blank(BlankScoreTemplate(
            title: "T", parts: [.init(instrumentID: "flute", staves: [.init(clefType: "G")])], measureCount: 1,
        ))
        #expect(try !Self.xml(score, opening: true).contains("<KeySig>"))
    }

    @Test("reading the export back gives the staff its key as concert C")
    func exportReadsBackAsConcertC() throws {
        var options = MSCXEncoderOptions(targetVersion: .v4)
        options.writesTransposingOpeningKey = true
        let decoded = try MSCXParser.parse(MSCXEncoder.encode(Self.keylessClarinet(), options: options))
        let head = decoded.parts[0].staves[0].measures[0].voices[0].elements[0]
        #expect(head == .keySignature(KeySignature(concertKey: 0)))
    }
}
