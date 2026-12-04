import Foundation
@testable import SheetMusicCore
@testable import SheetMusicLayout
@testable import SheetMusicMSCX
import Testing

#if !canImport(CoreGraphics)
    private typealias CGFloat = SheetMusicLayout.CGFloat
    private typealias CGPoint = SheetMusicLayout.CGPoint
#endif

/// Where the skyline leaves a staff text written over one chord of a one-staff treble score, against MuseScore 4's
/// render of the same score. The text's default place already is MuseScore's — its baseline 1 sp above the top line,
/// its ink bottom 0.970 sp above it in both — so every difference pinned here is a push the skyline gave the text that
/// MuseScore's did not.
@Suite("Staff text over one chord, against MuseScore's skyline")
struct StaffTextSkylineParityTests {
    private let _installFontMetrics = TestSupport.installFontMetrics

    /// The laid-out text and chord, in staff spaces ABOVE the top staff line (positive is up).
    private struct Placed {
        let baseline: CGFloat
        let inkBottom: CGFloat
        /// The tip of the chord's stem when it goes up and is drawn; `nil` otherwise.
        let upStemTip: CGFloat?
        /// The chord's stem direction; `nil` over a rest.
        let stem: StemDirection?
    }

    /// A chord of one note, `pitch` spelled `tpc`, with `extra` written inside the `<Chord>`.
    static func chord(pitch: Int, tpc: Int, duration: String, extra: String = "") -> String {
        chord(notes: [(pitch, tpc)], duration: duration, extra: extra)
    }

    /// A chord of `notes`, each a pitch and its spelling.
    static func chord(notes: [(pitch: Int, tpc: Int)], duration: String, extra: String = "") -> String {
        """
        <Chord>
          <durationType>\(duration)</durationType>\(extra)
          \(notes.map { "<Note><pitch>\($0.pitch)</pitch><tpc>\($0.tpc)</tpc></Note>" }.joined(separator: "\n"))
        </Chord>
        """
    }

    /// The stem direction of every chord laid out over `events`, left to right.
    static func stems(over events: String) throws -> [StemDirection] {
        let score = try MSCXParser.parse(Data(mscx(text: "Text", event: events).utf8))
        let document = LayoutEngine.layout(score: score, options: ScoreViewOptions(staffSize: 28), availableWidth: 800)
        return document.systems.flatMap(\.measures).flatMap(\.elements).compactMap { element in
            if case let .chord(_, _, stem, _, _, _, _, _, _, _, _) = element { stem } else { nil }
        }
    }

    static let quarterRest = "<Rest><durationType>quarter</durationType></Rest>"

    /// One 4/4 bar on a treble staff: `text` over `event`.
    static func mscx(text: String, event: String) -> String {
        """
        <?xml version="1.0" encoding="UTF-8"?>
        <museScore version="4.60">
          <Score>
            <Division>480</Division>
            <Part id="1">
              <Staff id="1"><StaffType group="pitched"><name>stdNormal</name></StaffType></Staff>
              <Instrument id="i1"><longName>Flute</longName></Instrument>
            </Part>
            <Staff id="1">
              <Measure>
                <voice>
                  <Clef><concertClefType>G</concertClefType><transposingClefType>G</transposingClefType></Clef>
                  <TimeSig><sigN>4</sigN><sigD>4</sigD></TimeSig>
                  <StaffText><text>\(text)</text></StaffText>
                  \(event)
                </voice>
              </Measure>
            </Staff>
          </Score>
        </museScore>
        """
    }

    private static func place(text: String = "Text", over event: String) throws -> Placed {
        let score = try MSCXParser.parse(Data(mscx(text: text, event: event).utf8))
        let document = LayoutEngine.layout(score: score, options: ScoreViewOptions(staffSize: 28), availableWidth: 800)
        let metrics = document.metrics
        let sp = metrics.sp
        let system = try #require(document.systems.first)
        let topLine = try #require(system.staffOrigins.first).y
        let measure = try #require(system.measures.first)
        func above(_ y: CGFloat) -> CGFloat {
            (topLine - measure.origin.y - y) / sp
        }

        let mark = try #require(measure.elements.first { element in
            if case .staffText = element { true } else { false }
        })
        guard case let .staffText(shown, origin, _, style, _, _, properties, _, rich) = mark else {
            throw TestFailure.notStaffText
        }
        #expect(rich == nil, "a plain text is measured by its plain font")
        let font = TextInkGeometry.font(for: style, overrides: properties, metrics: metrics)
        // Bottom-leading, the anchor every renderer draws a staff text at.
        let baseline = TextInkGeometry.baselineOrigin(
            text: shown, font: font, origin: origin, anchor: CGPoint(x: 0, y: 1),
        )
        let ink = try #require(TextInkGeometry.rects(for: mark, metrics: metrics)?.first)

        var stem: StemDirection?
        var tip: CGFloat?
        for case let .chord(notes, duration, direction, _, _, _, isBeamed, _, stemExtension, stemIsInvisible, mag)
        in measure.elements {
            stem = direction
            if direction == .up, !isBeamed, !stemIsInvisible, StemGeometry.hasStem(duration),
               let geometry = StemGeometry.compute(
                   noteOrigins: notes.map(\.origin), direction: .up, beamY: nil,
                   defaultStemLength: metrics.defaultStemLength * mag, stemExtension: stemExtension, sp: sp * mag,
               )
            {
                tip = above(geometry.startY)
            }
        }
        return Placed(baseline: above(baseline.y), inkBottom: above(ink.maxY), upStemTip: tip, stem: stem)
    }

    enum TestFailure: Error {
        case notStaffText
    }

    // MARK: - A chord that draws no stem has none in the skyline

    /// MuseScore's chord shape adds the stem only when the chord has one (`ChordLayout::fillShape`,
    /// `chordlayout.cpp:3392`; `Chord::shouldHaveStem` asks `TDuration::hasStem`), so a whole note on the middle line
    /// leaves nothing above the staff that a rest would not: the text stays where it is over a rest (MuseScore's ink
    /// bottom: 0.970 sp above the top line). ssm had a 3.5 sp stem rect on every chord and pushed it to 2.496 sp.
    @Test(
        "a chord drawn without a stem pushes a staff text no further than a rest does",
        arguments: ["whole", "breve"],
    )
    func stemlessChordOnTheMiddleLineLeavesTheTextWhereARestDoes(duration: String) throws {
        let rest = try Self.place(over: Self.quarterRest)
        let placed = try Self.place(over: Self.chord(pitch: 71, tpc: 19, duration: duration))
        #expect(
            abs(placed.baseline - rest.baseline) < 0.001,
            "baseline \(placed.baseline) sp above the top line, \(rest.baseline) over a rest",
        )
    }

    /// A stem `<visible>0</visible>` is not in MuseScore's skyline either: the chord shape takes the stem only when
    /// `stem->addToSkyline()`, which is false for an INVISIBLE element (`EngravingItem::addToSkyline`). An A4 quarter's
    /// up-stem would otherwise reach 1 sp over the top line.
    @Test("an invisible stem pushes a staff text no further than a rest does")
    func invisibleStemLeavesTheTextWhereARestDoes() throws {
        let rest = try Self.place(over: Self.quarterRest)
        let placed = try Self.place(over: Self.chord(
            pitch: 69, tpc: 17, duration: "quarter", extra: "\n<Stem><visible>0</visible></Stem>",
        ))
        #expect(placed.stem == .up)
        #expect(
            abs(placed.baseline - rest.baseline) < 0.001,
            "baseline \(placed.baseline) sp above the top line, \(rest.baseline) over a rest",
        )
    }

    /// A chord's up-stem is drawn 3.5 sp over its top note, and the skyline reserves it there (`ChordLayout::fillShape`
    /// takes the drawn stem). Over C4-E4-G4 the tip is 0.5 sp over the top line — MuseScore draws the same 3.5 sp, no
    /// shortening applying to a G4 — so "Text" clears it by 0.5 sp, ink bottom 1.0 sp over the line. ssm measured the
    /// stem from the C4 instead, reserved it 1.5 sp under the line, and left the text at its default 0.970 sp, in the
    /// stem.
    @Test("a staff text clears a chord's up-stem from its top note, where the stem is drawn")
    func pushedTextClearsAChordsStemFromItsTopNote() throws {
        let placed = try Self.place(over: Self.chord(notes: [(60, 14), (64, 18), (67, 15)], duration: "quarter"))
        let tip = try #require(placed.upStemTip)
        #expect(abs(tip - 0.5) < 0.001, "the stem tip \(tip) sp above the top line")
        #expect(
            abs(placed.inkBottom - (tip + 0.5)) < 0.001,
            "ink bottom \(placed.inkBottom) sp above the top line, the stem tip \(tip)",
        )
    }

    // MARK: - A staff text's skyline shape is its ink

    /// MuseScore's text shape is the tight bounding rect of each fragment (`TextLayout::layoutTextBlock`), so over an
    /// empty staff "Text" keeps its default place: baseline 1 sp over the top line, ink bottom 0.970 sp. The
    /// typographic box ssm cleared reached Edwin's 0.526 sp descent under the baseline, 0.474 sp over the line — inside
    /// the 0.5 sp minimum distance, so every staff text was nudged 0.026 sp up (ink bottom 0.996 sp).
    @Test("over a rest a staff text keeps its default place, baseline 1 sp over the top line")
    func overAnEmptyStaffTheTextKeepsItsDefaultPlace() throws {
        let placed = try Self.place(over: Self.quarterRest)
        #expect(abs(placed.baseline - 1) < 0.001, "baseline \(placed.baseline) sp above the top line")
        #expect(abs(placed.inkBottom - 0.970) < 0.005, "ink bottom \(placed.inkBottom) sp above the top line")
    }

    /// Over an obstacle, autoplace clears the ink by the minimum distance (`Autoplace::autoplaceSegmentElement`,
    /// `Sid::staffTextMinDistance` 0.5 sp) whatever the text's descenders: the bottom of "Text" and of the p in
    /// "pizz." both sit 0.5 sp over an A4's up-stem tip. ssm cleared the typographic box instead, which left "Text"
    /// 0.996 sp over the tip (ink bottom 1.996 sp over the top line) and "pizz." 0.622 sp over it. MuseScore's ink
    /// bottoms, 1.261 and 1.247 sp, are about a quarter space lower again: by its code it shortens a stem that would
    /// reach past the staff (`StemLayout::calcDefaultStemLength`, `maxReduction`), which ssm does not.
    @Test("a pushed staff text clears a stem tip by 0.5 sp of paper under its ink", arguments: ["Text", "pizz."])
    func pushedTextClearsTheStemTipByItsInk(text: String) throws {
        let placed = try Self.place(text: text, over: Self.chord(pitch: 69, tpc: 17, duration: "quarter"))
        let tip = try #require(placed.upStemTip)
        #expect(
            abs(placed.inkBottom - (tip + 0.5)) < 0.001,
            "ink bottom \(placed.inkBottom) sp above the top line, the stem tip \(tip)",
        )
    }

    /// The skyline's ink is not a hit target's: a staff text drawn as an element — a swing marking — is still clicked
    /// in its typographic box, which reaches the font's descent under the baseline. A point 0.8 sp under the baseline
    /// of "Text" is inside that box and its 0.5 sp of reach, and outside its ink and the same reach.
    @Test("a swing marking is clicked in its typographic box, not in the skyline's ink")
    func swingMarkingKeepsItsTypographicHitBox() throws {
        guard #available(macOS 15.0, *) else { return }
        let score = try MSCXParser.parse(Data(Self.mscx(text: "Text", event: Self.quarterRest).utf8))
        let document = LayoutEngine.layout(score: score, options: ScoreViewOptions(staffSize: 28), availableWidth: 800)
        let anchor = VoiceElementID(
            staff: StaffAddress(partIndex: 0, staffIndexInPart: 0), measureIndex: 0, voiceIndex: 0, elementIndex: 0,
        )
        let origin = CGPoint(x: 40, y: 60)
        let swing = LayoutElement.staffText(
            text: "Text", origin: origin, color: nil, style: .systemText, anchor: nil, identity: .swing(anchor: anchor),
        )
        let font = TextInkGeometry.font(for: .systemText, metrics: document.metrics)
        let baseline = TextInkGeometry.baselineOrigin(
            text: "Text", font: font, origin: origin, anchor: CGPoint(x: 0, y: 1),
        )
        let ink = try #require(TextInkGeometry.rects(for: swing, metrics: document.metrics)?.first)
        let point = CGPoint(x: ink.midX, y: baseline.y + 0.8 * document.metrics.sp)
        #expect(point.y > ink.maxY + ScoreHitTester.elementHitTolerance * document.metrics.sp)
        let hit = ScoreHitTester(document: document).hitElement(elements: [swing], base: .zero, point: point)
        #expect(hit == ScoreHitTarget(elementID: .swing(anchor: anchor)))
    }

    // MARK: - A note on the middle line stems down

    /// MuseScore sends a note on the middle line down (`ChordLayout::computeUp` → `computeAutoStemDirection`, whose
    /// tie is not up), so a B4 quarter or half leaves nothing over the staff and "Text" keeps its default place, ink
    /// bottom 0.970 sp over the top line. ssm sent it up and pushed the text over the tip, to 2.496 sp.
    @Test("a B4 on the middle line stems down and leaves a staff text where it is", arguments: ["quarter", "half"])
    func middleLineNoteStemsDown(duration: String) throws {
        let placed = try Self.place(over: Self.chord(pitch: 71, tpc: 19, duration: duration))
        #expect(placed.stem == .down)
        #expect(abs(placed.baseline - 1) < 0.001, "baseline \(placed.baseline) sp above the top line")
    }

    /// E5 and E4 put nothing over the staff either way — E5 stems down, E4's up-stem ends half a space under the top
    /// line — so "Text" stays at its default place over both, as in MuseScore (0.970 sp).
    @Test("over an E5 or an E4 a staff text keeps its default place", arguments: [76, 64])
    func outerSpaceNotesLeaveTheText(pitch: Int) throws {
        let placed = try Self.place(over: Self.chord(pitch: pitch, tpc: 18, duration: "quarter"))
        #expect(placed.stem == (pitch == 76 ? .down : .up))
        #expect(abs(placed.inkBottom - 0.970) < 0.005, "ink bottom \(placed.inkBottom) sp above the top line")
    }

    /// A beam's direction counts each staff position its notes hold once (`BeamLayout::layout1` pairs the lines of a
    /// `std::set` of note positions): G4 + D5 then A4 + D5 hold G4, A4 and D5 — G4 and D5 balance, and A4 paired with
    /// itself sends the beam up. Counting D5 twice would have balanced A4 with it and sent it down.
    @Test("a beam pairs the distinct staff positions of its notes")
    func beamPairsDistinctPositions() throws {
        let events = [
            Self.chord(notes: [(67, 15), (74, 16)], duration: "eighth"),
            Self.chord(notes: [(69, 17), (74, 16)], duration: "eighth"),
        ].joined(separator: "\n")
        #expect(try Self.stems(over: events) == [.up, .up])
    }

    /// Two B4 eighths under one beam go down with it, as a single B4 does.
    @Test("a beam of middle-line notes stems down")
    func middleLineBeamStemsDown() throws {
        let b4 = Self.chord(pitch: 71, tpc: 19, duration: "eighth")
        #expect(try Self.stems(over: b4 + "\n" + b4) == [.down, .down])
    }
}
