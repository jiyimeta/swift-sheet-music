#if canImport(CoreGraphics)
    import CoreGraphics
#endif
import Foundation
@testable import SheetMusicCore
@testable import SheetMusicLayout
@testable import SheetMusicMSCX
import Testing

#if !canImport(CoreGraphics)
    private typealias CGFloat = SheetMusicLayout.CGFloat
    private typealias CGRect = SheetMusicLayout.CGRect
#endif

/// A trill line (`tr~~~~`) placed as MuseScore 4 places it: the `tr` sits half a space over the staff
/// (`trillPosAbove`, 2 sp under it for `trillPosBelow`), a trill in voice 2 or 4 goes below, autoplace pushes it clear
/// of what is under it by `trillMinDistance` 0.5 sp before any text is placed, the line starts at its note's left edge
/// and stops 1 sp before the note or barline that ends it (`Trill::trillLinePos`), and a segment that crosses a system
/// break stops 0.25 sp before the barline and resumes 1 sp after the next system's header.
@Suite("Trill line placement")
struct TrillLinePlacementTests {
    private let _installFontMetrics = TestSupport.installFontMetrics

    private struct Segment {
        let system: Int
        let fromX: CGFloat
        let toX: CGFloat
        let y: CGFloat
        let continuesLeft: Bool
        let continuesRight: Bool
    }

    private static func mscx(_ measures: String) -> Data {
        Data("""
        <?xml version="1.0" encoding="UTF-8"?>
        <museScore version="4.20">
          <Score>
            <Division>480</Division>
            <Part id="1">
              <Staff id="1"><StaffType group="pitched"><name>stdNormal</name></StaffType></Staff>
              <trackName>P</trackName>
              <Instrument id="flute"><instrumentId>wind.flutes.flute</instrumentId></Instrument>
            </Part>
            <Staff id="1">\(measures)</Staff>
          </Score>
        </museScore>
        """.utf8)
    }

    private static func layout(_ measures: String) throws -> LayoutDocument {
        let score = try MSCXParser.parse(mscx(measures))
        return LayoutEngine.layout(score: score, options: ScoreViewOptions(), availableWidth: 800)
    }

    private static func trills(_ document: LayoutDocument) -> [Segment] {
        document.systems.enumerated().flatMap { index, system in
            system.spanners.compactMap { element -> Segment? in
                guard case let .spannerSegment(.trill, from, to, continuesLeft, continuesRight, _, _, _, _) = element
                else { return nil }
                return Segment(
                    system: index, fromX: from.x, toX: to.x, y: from.y,
                    continuesLeft: continuesLeft, continuesRight: continuesRight,
                )
            }
        }
    }

    /// A Bravura glyph's ink in staff spaces, Y up from the baseline (the em is 4 sp at point size 4).
    private static func glyphBox(_ codepoint: UInt32) throws -> CGRect {
        try #require(FontMetrics.provider.glyphPathBoundingBox(
            font: LayoutFont(face: SMuFLFamily.bravura, pointSize: 4), codepoint: UInt16(codepoint),
        ))
    }

    /// System-local X of the chord column at `tick` in the system's `measure`-th bar.
    private static func column(_ system: LayoutSystem, measure: Int, tick: Int) throws -> CGFloat {
        let bar = system.measures[measure]
        return try bar.origin.x + #require(bar.tickColumns[tick])
    }

    /// System-local left edge of the barline that ends the system's `measure`-th bar.
    private static func barLineLeft(_ system: LayoutSystem, measure: Int, sp: CGFloat) throws -> CGFloat {
        let bar = system.measures[measure]
        let ends = bar.elements.compactMap { element -> (subtype: String?, x: CGFloat)? in
            guard case let .barLine(subtype, origin, _, _, _) = element else { return nil }
            return (subtype, origin.x)
        }
        let end = try #require(ends.max { $0.x < $1.x })
        return bar.origin.x + LayoutEngine.BarLineSpan(subtype: end.subtype, originX: end.x, sp: sp).minX
    }

    /// The union of the skyline shapes of the system's elements of `kinds` whose ink overlaps `minX ... maxX`.
    private static func obstacles(
        _ document: LayoutDocument, system: Int, kinds: Set<ShapeItemKind>, minX: CGFloat, maxX: CGFloat,
    ) -> [CGRect] {
        document.systems[system].measures.flatMap { bar in
            bar.elements.compactMap { element -> CGRect? in
                guard let kind = LayoutElementShape.kind(of: element), kinds.contains(kind),
                      let box = LayoutElementShape.shape(
                          for: element, id: 0, xOffset: bar.origin.x, metrics: document.metrics,
                      )?.bbox,
                      box.maxX >= minX, box.minX <= maxX
                else { return nil }
                return box
            }
        }
    }

    private static let wholeNoteToTheBarline = """
    <Measure><voice>
      <TimeSig><sigN>4</sigN><sigD>4</sigD></TimeSig>
      <Spanner type="Trill"><Trill><subtype>trill</subtype></Trill>
        <next><location><measures>1</measures></location></next></Spanner>
      <Chord><durationType>whole</durationType><Note><pitch>72</pitch><tpc>14</tpc></Note></Chord>
    </voice></Measure>
    <Measure><voice>
      <Spanner type="Trill"><prev><location><measures>-1</measures></location></prev></Spanner>
      <Chord><durationType>whole</durationType><Note><pitch>72</pitch><tpc>14</tpc></Note></Chord>
    </voice></Measure>
    """

    private static let quartersToBeatThree = """
    <Measure><voice>
      <TimeSig><sigN>4</sigN><sigD>4</sigD></TimeSig>
      <Spanner type="Trill"><Trill><subtype>trill</subtype></Trill>
        <next><location><fractions>1/2</fractions></location></next></Spanner>
      <Chord><durationType>quarter</durationType><Note><pitch>72</pitch><tpc>14</tpc></Note></Chord>
      <Chord><durationType>quarter</durationType><Note><pitch>72</pitch><tpc>14</tpc></Note></Chord>
      <Spanner type="Trill"><prev><location><fractions>-1/2</fractions></location></prev></Spanner>
      <Chord><durationType>quarter</durationType><Note><pitch>72</pitch><tpc>14</tpc></Note></Chord>
      <Chord><durationType>quarter</durationType><Note><pitch>72</pitch><tpc>14</tpc></Note></Chord>
    </voice></Measure>
    <Measure><voice>
      <Chord><durationType>whole</durationType><Note><pitch>72</pitch><tpc>14</tpc></Note></Chord>
    </voice></Measure>
    """

    // MARK: - Vertical

    @Test("alone over the staff, the tr sits 0.5 sp up and is pushed only to clear the top line by 0.5 sp")
    func sitsHalfASpaceOverTheStaff() throws {
        let document = try Self.layout(Self.wholeNoteToTheBarline)
        let sp = document.metrics.sp
        let trill = try #require(Self.trills(document).first)
        let top = document.systems[trill.system].staffOrigins[0].y
        // `trillPosAbove` puts the baseline at -0.5 sp; the tr's ink reaches below its baseline, and autoplace keeps
        // that ink 0.5 sp off the top line (`trillMinDistance`).
        let inkBelowBaseline = try max(0, -Self.glyphBox(SMuFLCodepoint.ornamentTrill).minY)
        #expect(abs(trill.y - (top - sp * 0.5 - inkBelowBaseline * sp)) < sp * 0.01)
    }

    @Test("a trill in voice 2 goes below the staff and clears the voice's stems by 0.5 sp")
    func voiceTwoGoesBelow() throws {
        let document = try Self.layout("""
        <Measure>
          <voice>
            <TimeSig><sigN>4</sigN><sigD>4</sigD></TimeSig>
            <Chord><durationType>half</durationType><Note><pitch>76</pitch><tpc>18</tpc></Note></Chord>
            <Chord><durationType>half</durationType><Note><pitch>76</pitch><tpc>18</tpc></Note></Chord>
          </voice>
          <voice>
            <Spanner type="Trill"><Trill><subtype>trill</subtype></Trill>
              <next><location><fractions>1/2</fractions></location></next></Spanner>
            <Chord><durationType>half</durationType><Note><pitch>67</pitch><tpc>15</tpc></Note></Chord>
            <Spanner type="Trill"><prev><location><fractions>-1/2</fractions></location></prev></Spanner>
            <Chord><durationType>half</durationType><Note><pitch>67</pitch><tpc>15</tpc></Note></Chord>
          </voice>
        </Measure>
        <Measure><voice>
          <Chord><durationType>whole</durationType><Note><pitch>76</pitch><tpc>18</tpc></Note></Chord>
        </voice></Measure>
        """)
        let sp = document.metrics.sp
        let trill = try #require(Self.trills(document).first)
        let top = document.systems[trill.system].staffOrigins[0].y
        #expect(trill.y > top + document.metrics.staffHeight)
        let chords = Self.obstacles(document, system: trill.system, kinds: [.chord], minX: trill.fromX, maxX: trill.toX)
        let lowest = try #require(chords.map(\.maxY).max())
        let inkTop = try trill.y - Self.glyphBox(SMuFLCodepoint.ornamentTrill).maxY * sp
        #expect(abs(inkTop - (lowest + sp * 0.5)) < sp * 0.01)
    }

    @Test("a trill over high accented notes is pushed up until its tr clears the accents by 0.5 sp")
    func clearsAccentsAboveHighNotes() throws {
        let accented = """
        <Chord><durationType>quarter</durationType>
          <Articulation><subtype>articAccentAbove</subtype></Articulation>
          <Note><pitch>91</pitch><tpc>15</tpc></Note></Chord>
        """
        let document = try Self.layout("""
        <Measure><voice>
          <TimeSig><sigN>4</sigN><sigD>4</sigD></TimeSig>
          <Spanner type="Trill"><Trill><subtype>trill</subtype></Trill>
            <next><location><fractions>1/2</fractions></location></next></Spanner>
          \(accented)
          \(accented)
          <Spanner type="Trill"><prev><location><fractions>-1/2</fractions></location></prev></Spanner>
          <Chord><durationType>half</durationType><Note><pitch>72</pitch><tpc>14</tpc></Note></Chord>
        </voice></Measure>
        """)
        let sp = document.metrics.sp
        let trill = try #require(Self.trills(document).first)
        let below = Self.obstacles(
            document, system: trill.system, kinds: [.chord, .articulation], minX: trill.fromX, maxX: trill.toX,
        )
        let highest = try #require(below.map(\.minY).min())
        let inkBottom = try trill.y - Self.glyphBox(SMuFLCodepoint.ornamentTrill).minY * sp
        #expect(abs(inkBottom - (highest - sp * 0.5)) < sp * 0.01)
    }

    @Test("staff text is placed after the trill, so it goes over it rather than the trill over the text")
    func staffTextClearsTheTrill() throws {
        let document = try Self.layout("""
        <Measure><voice>
          <TimeSig><sigN>4</sigN><sigD>4</sigD></TimeSig>
          <StaffText><text>dolce</text></StaffText>
          <Spanner type="Trill"><Trill><subtype>trill</subtype></Trill>
            <next><location><fractions>1/2</fractions></location></next></Spanner>
          <Chord><durationType>quarter</durationType><Note><pitch>72</pitch><tpc>14</tpc></Note></Chord>
          <Chord><durationType>quarter</durationType><Note><pitch>72</pitch><tpc>14</tpc></Note></Chord>
          <Spanner type="Trill"><prev><location><fractions>-1/2</fractions></location></prev></Spanner>
          <Chord><durationType>half</durationType><Note><pitch>72</pitch><tpc>14</tpc></Note></Chord>
        </voice></Measure>
        """)
        let sp = document.metrics.sp
        let trill = try #require(Self.trills(document).first)
        let text = try #require(Self.obstacles(
            document, system: trill.system, kinds: [.staffText], minX: trill.fromX, maxX: trill.toX,
        ).first)
        let inkTop = try trill.y - Self.glyphBox(SMuFLCodepoint.ornamentTrill).maxY * sp
        #expect(abs(text.maxY - (inkTop - sp * 0.5)) < sp * 0.01)
    }

    // MARK: - Horizontal

    @Test("the line starts at its note's left edge, even under a whole note")
    func startsAtTheNoteheadLeftEdge() throws {
        let document = try Self.layout(Self.wholeNoteToTheBarline)
        let sp = document.metrics.sp
        let trill = try #require(Self.trills(document).first)
        let column = try Self.column(document.systems[trill.system], measure: 0, tick: 0)
        // A chord's column is its black notehead's centre; MuseScore's segment X is that notehead's left edge, and a
        // whole note is centred on it.
        #expect(abs(trill.fromX - (column - sp * 0.59)) < sp * 0.01)
    }

    @Test("ending at a barline, the line stops 1 sp before it")
    func endingAtABarlineStopsOneSpaceShort() throws {
        let document = try Self.layout(Self.wholeNoteToTheBarline)
        let sp = document.metrics.sp
        let trill = try #require(Self.trills(document).first)
        let barLine = try Self.barLineLeft(document.systems[trill.system], measure: 0, sp: sp)
        #expect(abs(trill.toX - (barLine - sp)) < sp * 0.01)
    }

    @Test("ending mid-measure, the line stops 1 sp before the note that ends it")
    func endingMidMeasureStopsOneSpaceBeforeTheNote() throws {
        let document = try Self.layout(Self.quartersToBeatThree)
        let sp = document.metrics.sp
        let trill = try #require(Self.trills(document).first)
        let start = try Self.column(document.systems[trill.system], measure: 0, tick: 0)
        let end = try Self.column(document.systems[trill.system], measure: 0, tick: 960)
        #expect(abs(trill.fromX - (start - sp * 0.59)) < sp * 0.01)
        #expect(abs(trill.toX - (end - sp * 0.59 - sp)) < sp * 0.01)
    }

    @Test("across a system break the line stops 0.25 sp before the barline and resumes 1 sp after the header")
    func acrossASystemBreak() throws {
        let quarter = "<Chord><durationType>quarter</durationType><Note><pitch>74</pitch><tpc>16</tpc></Note></Chord>"
        let document = try Self.layout("""
        <Measure>
          <LayoutBreak><subtype>line</subtype></LayoutBreak>
          <voice>
            <KeySig><concertKey>2</concertKey></KeySig>
            <TimeSig><sigN>4</sigN><sigD>4</sigD></TimeSig>
            \(quarter)\(quarter)
            <Spanner type="Trill"><Trill><subtype>trill</subtype></Trill>
              <next><location><measures>1</measures><fractions>-1/4</fractions></location></next></Spanner>
            \(quarter)\(quarter)
          </voice>
        </Measure>
        <Measure><voice>
          \(quarter)
          <Spanner type="Trill"><prev><location><measures>-1</measures><fractions>1/4</fractions></location></prev>
          </Spanner>
          \(quarter)\(quarter)\(quarter)
        </voice></Measure>
        """)
        let sp = document.metrics.sp
        let segments = Self.trills(document)
        try #require(segments.count == 2)
        let first = segments[0]
        let second = segments[1]
        #expect(first.continuesRight && !first.continuesLeft)
        #expect(second.continuesLeft && !second.continuesRight)
        let firstSystem = document.systems[first.system]
        let lastBar = firstSystem.measures.count - 1
        let barLine = try Self.barLineLeft(firstSystem, measure: lastBar, sp: sp)
        #expect(abs(first.toX - (barLine - sp * 0.25)) < sp * 0.01)

        // The next system's header ends with the key signature: its last sharp's ink, then `headerToLineStartDistance`
        // 1 sp, unless the first note comes sooner.
        let secondSystem = document.systems[second.system]
        let bar = secondSystem.measures[0]
        let keyRights = bar.elements.compactMap { element -> CGFloat? in
            guard case let .keySignature(sharps, flats, clef, naturals, origin, _) = element else { return nil }
            let count = naturals.count + KeySignatureSteps.steps(sharps: sharps, flats: flats, clef: clef).count
            let sharp = FontMetrics.provider.glyphPathBoundingBox(
                font: LayoutFont(face: SMuFLFamily.bravura, pointSize: sp * 4),
                codepoint: UInt16(SMuFLCodepoint.accidentalSharp),
            )
            return bar.origin.x + origin.x + CGFloat(count - 1) * KeySignatureSteps.advance(sp: sp)
                + (sharp?.width ?? 0) / 2
        }
        let keyRight = try #require(keyRights.first)
        let firstNote = try Self.column(secondSystem, measure: 0, tick: 0) - sp * 0.59
        #expect(abs(second.fromX - min(keyRight + sp, firstNote)) < sp * 0.01)
        let end = try Self.column(secondSystem, measure: 0, tick: 480)
        #expect(abs(second.toX - (end - sp * 0.59 - sp)) < sp * 0.01)
    }
}
