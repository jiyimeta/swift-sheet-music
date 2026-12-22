import Foundation
@testable import SheetMusicCore
@testable import SheetMusicMSCX
@testable import SheetMusicXMLTools
import Testing

/// MuseScore 2 writes a voice past the first without the rests before its first note: `<tick>` gives the absolute
/// tick it starts at (`Measure::read206`). Dropped, the voice read from the measure's start — `Love_Again`'s drum
/// staff has a second voice's half note at tick 960 of its bar.
struct MS2TickPositionTests {
    private static let quarter = """
    <Chord><durationType>quarter</durationType><Note><pitch>36</pitch><tpc>14</tpc></Note></Chord>
    """

    private static func voiceChord(_ duration: String, track: Int = 21) -> String {
        """
        <Chord><track>\(track)</track><durationType>\(duration)</durationType>
          <Note><track>\(track)</track><pitch>52</pitch><tpc>18</tpc></Note></Chord>
        """
    }

    private static func measure(_ body: String, ticks: Range<Int>) throws -> Measure {
        let node = try XMLTreeParser.parse(Data("<Measure number=\"18\">\(body)</Measure>".utf8))
        return try Measure.decodeWithSystemElements(node, ms2Ticks: ticks).measure
    }

    /// The voice's elements as `shift N/D` / `chord N/D`, so an expectation reads as the voice does.
    private static func shape(_ voice: Voice) -> [String] {
        voice.elements.compactMap { element in
            switch element {
            case let .locationShift(delta): "shift \(delta.numerator)/\(delta.denominator)"
            case let .chord(chord):
                { "chord \($0.numerator)/\($0.denominator)" }(
                    chord.duration.resolved(in: Fraction(numerator: 1, denominator: 1)).asFraction,
                )
            default: nil
            }
        }
    }

    @Test func aLaterVoiceStartsAtItsTick() throws {
        let body = String(repeating: Self.quarter, count: 4) + "<tick>33600</tick>" + Self.voiceChord("half")
        let measure = try Self.measure(body, ticks: 32640 ..< 34560)
        #expect(Self.shape(measure.voices[0]) == Array(repeating: "chord 1/4", count: 4))
        #expect(Self.shape(measure.voices[1]) == ["shift 1/2", "chord 1/2"])
    }

    @Test func aVoiceStartingAtTheMeasureStartIsNotShifted() throws {
        let body = String(repeating: Self.quarter, count: 4) + "<tick>32640</tick>" + Self.voiceChord("half")
        let measure = try Self.measure(body, ticks: 32640 ..< 34560)
        #expect(Self.shape(measure.voices[1]) == ["chord 1/2"])
    }

    @Test func aGapInsideAVoiceIsKept() throws {
        let body = String(repeating: Self.quarter, count: 4)
            + "<tick>32640</tick>" + Self.voiceChord("quarter") + "<tick>33600</tick>" + Self.voiceChord("quarter")
        let measure = try Self.measure(body, ticks: 32640 ..< 34560)
        #expect(Self.shape(measure.voices[1]) == ["chord 1/4", "shift 1/4", "chord 1/4"])
    }

    @Test func aTickOutsideTheMeasureIsDropped() throws {
        let body = String(repeating: Self.quarter, count: 4) + "<tick>34560</tick>" + Self.voiceChord("half")
        let measure = try Self.measure(body, ticks: 32640 ..< 34560)
        #expect(Self.shape(measure.voices[1]) == ["chord 1/2"])
    }

    @Test func aTickBehindTheVoiceIsNotAJogBack() throws {
        let body = String(repeating: Self.quarter, count: 4)
            + "<tick>32640</tick>" + Self.voiceChord("half") + "<tick>33120</tick>" + Self.voiceChord("quarter")
        let measure = try Self.measure(body, ticks: 32640 ..< 34560)
        #expect(Self.shape(measure.voices[1]) == ["chord 1/2", "chord 1/4"])
    }

    @Test func theStaffCountsEachMeasureStartFromTheLengthsBefore() throws {
        // A one-quarter pickup (`len`), then 3/4: the second full measure starts at 480 + 1440 = 1920, so its second
        // voice's tick 2880 is two quarters in.
        let xml = """
        <Staff id="1">
          <Measure number="1" len="1/4">
            <TimeSig><sigN>3</sigN><sigD>4</sigD></TimeSig>\(Self.quarter)
          </Measure>
          <Measure number="1">\(String(repeating: Self.quarter, count: 3))</Measure>
          <Measure number="2">\(String(repeating: Self.quarter, count: 3))<tick>2880</tick>\(Self.voiceChord(
              "quarter", track: 1,
          ))</Measure>
        </Staff>
        """
        let staff = try MSCXTopLevelStaff.decode(XMLTreeParser.parse(Data(xml.utf8)))
        #expect(Self.shape(staff.measures[2].voices[1]) == ["shift 1/2", "chord 1/4"])
    }
}
