import SheetMusicCore
@testable import SheetMusicLayout
import Testing

/// `LayoutDocument.drawnStemDirections(of:)` reports the stem a chord is drawn with, which a host asks before it
/// flips one that the score leaves to the layout.
@Suite("Drawn stem directions")
struct LayoutDrawnStemDirectionTests {
    private let _installFontMetrics = TestSupport.installFontMetrics

    @Test("a low and a high quarter report the directions the layout chose")
    @available(macOS 15.0, iOS 16.0, *)
    func autoMatchesLayout() {
        let doc = Self.laidOut([[.chord(Self.quarter(60)), .chord(Self.quarter(77))]])
        let drawn = doc.drawnStemDirections(of: [Self.id(0), Self.id(1)])
        #expect(drawn == [Self.id(0): .up, Self.id(1): .down])
    }

    @Test("a direction the score sets is the one reported")
    @available(macOS 15.0, iOS 16.0, *)
    func setDirectionReported() {
        var high = Self.quarter(77)
        high.stemDirection = .up
        let doc = Self.laidOut([[.chord(Self.quarter(60)), .chord(high)]])
        #expect(doc.drawnStemDirections(of: [Self.id(1)]) == [Self.id(1): .up])
    }

    @Test("the members of a beam report the beam's one direction")
    @available(macOS 15.0, iOS 16.0, *)
    func beamedMembersShareTheBeam() {
        let doc = Self.laidOut([[
            .chord(Self.eighth(60)), .chord(Self.eighth(79)), .chord(Self.half(64)), .chord(Self.quarter(64)),
        ]])
        let drawn = doc.drawnStemDirections(of: [Self.id(0), Self.id(1)])
        #expect(drawn.count == 2)
        #expect(Set(drawn.values).count == 1)
    }

    @Test("two voices report each side")
    @available(macOS 15.0, iOS 16.0, *)
    func twoVoicesReportEachSide() {
        let doc = Self.laidOut([[.chord(Self.whole(72))], [.chord(Self.whole(55))]])
        let drawn = doc.drawnStemDirections(of: [Self.id(0, voice: 0), Self.id(0, voice: 1)])
        #expect(drawn == [Self.id(0, voice: 0): .up, Self.id(0, voice: 1): .down])
    }

    @Test("a chord that is not laid out, or is a rest, is absent")
    @available(macOS 15.0, iOS 16.0, *)
    func missingChordAbsent() {
        let doc = Self.laidOut([[.chord(Self.quarter(60)), .chord(Chord(duration: .quarter, notes: []))]])
        #expect(doc.drawnStemDirections(of: [Self.id(1), Self.id(9)]).isEmpty)
        #expect(doc.drawnStemDirections(of: [Self.id(0)]).count == 1)
    }

    // MARK: - Helpers

    private static func id(_ element: Int, voice: Int = 0) -> VoiceElementID {
        VoiceElementID(
            staff: StaffAddress(partIndex: 0, staffIndexInPart: 0), measureIndex: 0,
            voiceIndex: voice, elementIndex: element,
        )
    }

    private static func chord(_ duration: NoteDuration, _ pitch: Int) -> Chord {
        Chord(duration: duration, notes: [Note(pitch: pitch, tpc: 18)])
    }

    private static func eighth(_ pitch: Int) -> Chord {
        chord(.eighth, pitch)
    }

    private static func quarter(_ pitch: Int) -> Chord {
        chord(.quarter, pitch)
    }

    private static func half(_ pitch: Int) -> Chord {
        chord(.half, pitch)
    }

    private static func whole(_ pitch: Int) -> Chord {
        chord(.whole, pitch)
    }

    @available(macOS 15.0, iOS 16.0, *)
    private static func laidOut(_ voices: [[VoiceElement]]) -> LayoutDocument {
        LayoutArticulationTests.laidOut(Score(division: 480, parts: [Part(
            id: "1", instrument: Instrument(id: "x"),
            staves: [Staff(measures: [Measure(voices: voices.map { Voice(elements: $0) })])],
        )]))
    }
}
