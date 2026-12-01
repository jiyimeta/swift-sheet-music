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
    struct Placement {
        let baseline: CGFloat
        let inkBottom: CGFloat
        /// The tip of the chord's stem when it goes up and is drawn; `nil` otherwise.
        let upStemTip: CGFloat?
        /// The chord's stem direction; `nil` over a rest.
        let stem: StemDirection?
    }

    /// A chord of one note, `pitch` spelled `tpc`, with `extra` written inside the `<Chord>`.
    static func chord(pitch: Int, tpc: Int, duration: String, extra: String = "") -> String {
        """
        <Chord>
          <durationType>\(duration)</durationType>\(extra)
          <Note><pitch>\(pitch)</pitch><tpc>\(tpc)</tpc></Note>
        </Chord>
        """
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

    static func place(text: String = "Text", over event: String) throws -> Placement {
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
        return Placement(baseline: above(baseline.y), inkBottom: above(ink.maxY), upStemTip: tip, stem: stem)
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
}
