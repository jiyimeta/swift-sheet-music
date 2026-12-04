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

    /// A hidden chord is drawn grey where the host shows hidden elements, which is where an editor runs — and so can be
    /// selected and flipped there; the layout parks it in `invisibleElements`, not `elements`.
    @Test("a hidden chord drawn grey reports its stem")
    @available(macOS 15.0, iOS 16.0, *)
    func hiddenChordReported() {
        var hidden = Self.quarter(77)
        hidden.visible = false
        let score = Self.score([[.chord(Self.quarter(60)), .chord(hidden)]])
        let doc = LayoutEngine.layout(
            score: score, options: ScoreViewOptions(showsInvisibleElements: true), availableWidth: 800,
        )
        let parked = doc.systems.flatMap(\.measures).flatMap(\.invisibleElements)
        #expect(parked.contains { if case .chord = $0 { true } else { false } }, "control: the chord is parked")
        #expect(doc.drawnStemDirections(of: [Self.id(0), Self.id(1)]) == [Self.id(0): .up, Self.id(1): .down])
    }

    /// `LayoutEngine` hands a moved chord to the buffer of the staff it is drawn on, but its notes keep the address of
    /// the staff it is written on — the address a host asks with.
    @Test("a chord moved to the staff below is found under the address of the staff it is written on")
    @available(macOS 15.0, iOS 16.0, *)
    func movedChordFoundUnderItsHomeAddress() throws {
        let score = try CrossStaffFixture.parse(CrossStaffFixture.piano(
            treble: [CrossStaffFixture.chord([(48, 14)], move: 1) + CrossStaffFixture.rest("quarter")
                + CrossStaffFixture.rest("half")],
            bass: [CrossStaffFixture.rest("measure")],
        ))
        let treble = score.parts[0].staves[0].measures[0].voices[0].elements.values
        let index = try #require(treble.firstIndex { if case .chord = $0 { true } else { false } })
        guard case let .chord(moved) = treble[index] else { return }
        #expect(moved.staffMove == 1, "control: the chord is written on the treble staff and moved down")
        let home = Self.id(index)
        #expect(Set(LayoutArticulationTests.laidOut(score).drawnStemDirections(of: [home]).keys) == [home])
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

    private static func score(_ voices: [[VoiceElement]]) -> Score {
        Score(division: 480, parts: [Part(
            id: "1", instrument: Instrument(id: "x"),
            staves: [Staff(measures: [Measure(voices: voices.map { Voice(elements: $0) })])],
        )])
    }

    @available(macOS 15.0, iOS 16.0, *)
    private static func laidOut(_ voices: [[VoiceElement]]) -> LayoutDocument {
        LayoutArticulationTests.laidOut(score(voices))
    }
}
