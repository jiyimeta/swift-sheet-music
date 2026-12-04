#if canImport(CoreGraphics)
    import CoreGraphics
#endif
@testable import SheetMusicCore
@testable import SheetMusicLayout
import Testing

@Suite("KeySignatureSteps")
struct KeySignatureStepsTests {
    @Test(arguments: NotatedClef.allCases)
    func sharpsAndFlatsCoverSevenAccidentals(clef: NotatedClef) {
        #expect(KeySignatureSteps.sharps(for: clef).count == 7)
        #expect(KeySignatureSteps.flats(for: clef).count == 7)
    }

    @Test func sharpOrderStartsAtFSharpEndsAtBSharp() {
        // F♯ sits on the top line (step 4); B♯ ends on the middle line
        // (step 0).
        #expect(KeySignatureSteps.sharps(for: .treble).first == 4)
        #expect(KeySignatureSteps.sharps(for: .treble).last == 0)
    }

    @Test func flatOrderStartsAtBFlatEndsAtFFlat() {
        // B♭ sits on the middle line (step 0); F♭ ends 1.5 spaces below
        // (step -3).
        #expect(KeySignatureSteps.flats(for: .treble).first == 0)
        #expect(KeySignatureSteps.flats(for: .treble).last == -3)
    }

    /// Every table is MuseScore's `ClefInfo::lines` row for that clef
    /// (`engraving/dom/clef.cpp:50-83`) read as `step = 4 - line`.
    /// Getting these wrong puts a bass staff's accidentals on the
    /// treble positions — a whole third off, which is what a user
    /// reported seeing on an F-clef staff.
    @Test func bassClefLowersTheTrebleClusterByOneLine() {
        #expect(
            KeySignatureSteps.sharps(for: .bass)
                == [2, -1, 3, 0, -3, 1, -2],
        )
        #expect(
            KeySignatureSteps.flats(for: .bass)
                == [-2, 1, -3, 0, -4, -1, -5],
        )
        // F♯ on the 4th line (F3), B♭ on the 2nd line (B2).
        #expect(KeySignatureSteps.sharps(for: .bass).first == 2)
        #expect(KeySignatureSteps.flats(for: .bass).first == -2)
    }

    @Test func octaveVariantsShareTheirBaseClefTable() {
        for clef: NotatedClef in [.treble8va, .treble8vb, .treble15ma, .treble15mb] {
            #expect(
                KeySignatureSteps.sharps(for: clef)
                    == KeySignatureSteps.sharps(for: .treble),
            )
        }
        for clef: NotatedClef in [.bass8va, .bass8vb] {
            #expect(
                KeySignatureSteps.sharps(for: clef)
                    == KeySignatureSteps.sharps(for: .bass),
            )
        }
    }

    @Test func cClefTablesMatchMuseScore() {
        #expect(
            KeySignatureSteps.sharps(for: .alto) == [3, 0, 4, 1, -2, 2, -1],
        )
        #expect(
            KeySignatureSteps.flats(for: .alto) == [-1, 2, -2, 1, -3, 0, -4],
        )
        // Tenor is NOT a uniform shift of the treble table: F♯ drops an
        // octave to stay off ledger lines, so it sits BELOW C♯.
        #expect(
            KeySignatureSteps.sharps(for: .tenor) == [-2, 2, -1, 3, 0, 4, 1],
        )
        #expect(
            KeySignatureSteps.flats(for: .tenor) == [1, 4, 0, 3, -1, 2, -2],
        )
        #expect(
            KeySignatureSteps.sharps(for: .soprano) == [-1, 3, 0, 4, 1, 5, 2],
        )
        #expect(
            KeySignatureSteps.flats(for: .soprano) == [2, -2, 1, -3, 0, -4, -1],
        )
        #expect(
            KeySignatureSteps.sharps(for: .baritone) == [0, 4, 1, 5, 2, -1, 3],
        )
        #expect(
            KeySignatureSteps.flats(for: .baritone) == [3, -1, 2, -2, 1, -3, 0],
        )
    }

    @Test func stepsTakesOnlyTheAccidentalsInTheKey() {
        #expect(
            KeySignatureSteps.steps(sharps: 2, flats: 0, clef: .bass)
                == [2, -1],
        )
        #expect(
            KeySignatureSteps.steps(sharps: 0, flats: 3, clef: .bass)
                == [-2, 1, -3],
        )
        #expect(
            KeySignatureSteps.steps(sharps: 0, flats: 0, clef: .bass)
                .isEmpty,
        )
    }

    @Test func advanceIs1Point4Sp() {
        let sp: CGFloat = 5
        #expect(KeySignatureSteps.advance(sp: sp) == 7)
    }

    @Test func stepDyFlipsSignForYDown() {
        let sp: CGFloat = 4
        // Positive step = up = negative dy.
        #expect(KeySignatureSteps.stepDy(step: 2, sp: sp) == -4)
        #expect(KeySignatureSteps.stepDy(step: 0, sp: sp) == 0)
        #expect(KeySignatureSteps.stepDy(step: -1, sp: sp) == 2)
    }
}

/// End-to-end: the layout engine must hand the renderers the clef
/// that is in force, so an F-clef staff's flats are drawn a line
/// lower than a G-clef staff's.
@Suite("Key signature clef placement")
struct KeySignatureClefPlacementTests {
    /// `LayoutEngine.layout` asserts a real FontMetrics provider.
    private let _installFontMetrics = TestSupport.installFontMetrics

    private func keySignatureElements(
        clefType: String,
    ) -> [LayoutElement] {
        let note = Note(pitch: 60, tpc: 14)
        let chord = Chord(duration: .quarter, notes: ChordNotes([note]))
        let voice = Voice(elements: [
            .clef(Clef(concertClefType: clefType)),
            .keySignature(KeySignature(concertKey: -2)),
            .timeSignature(TimeSignature(numerator: 4, denominator: 4)),
            .chord(chord),
        ])
        let score = Score(
            division: 480,
            parts: [Part(
                id: "P1",
                instrument: Instrument(id: "voice"),
                staves: [Staff(measures: [Measure(voices: [voice])])],
            )],
        )
        let doc = LayoutEngine.layout(
            score: score,
            options: ScoreViewOptions(),
            availableWidth: 800,
        )
        return doc.systems.flatMap(\.measures)
            .flatMap(\.elements)
            .filter { if case .keySignature = $0 { true } else { false } }
    }

    @Test func layoutTagsKeySignatureWithTheClefInForce() {
        guard case let .keySignature(_, _, bassClef, _, _, _) =
            keySignatureElements(clefType: "F").first
        else {
            Issue.record("no key signature laid out for the F clef staff")
            return
        }
        #expect(bassClef == .bass)
        guard case let .keySignature(_, _, trebleClef, _, _, _) =
            keySignatureElements(clefType: "G").first
        else {
            Issue.record("no key signature laid out for the G clef staff")
            return
        }
        #expect(trebleClef == .treble)
    }
}

/// A staff with no key element — a C-major file as it reloads, since a head key of 0 is not saved — shown at written
/// pitch for a B♭ part opens in D (`Staff.openingKey`). The layout draws that key at the head of every system, the
/// first included, as it redraws a carried key, until a real element takes over.
@Suite("Opening key at system heads")
struct OpeningKeySystemHeadTests {
    /// `LayoutEngine.layout` asserts a real FontMetrics provider.
    private let _installFontMetrics = TestSupport.installFontMetrics

    /// Four bars of one whole concert E5, a line break after bar 1 so bar 2 opens the second system. `transposing`
    /// makes the part a B♭ instrument; `headKey` declares a concert key at the head of bar 0, `laterKey` at the head of
    /// bar `laterKey.measure`. With neither, no bar declares a key.
    private func score(transposing: Bool, headKey: Int? = nil, laterKey: (measure: Int, key: Int)? = nil) -> Score {
        func bar(_ index: Int) -> Measure {
            var elements: [VoiceElement] = []
            if index == 0, let headKey {
                elements.append(.keySignature(KeySignature(concertKey: headKey)))
            }
            if index == 0 {
                elements.append(.timeSignature(TimeSignature(numerator: 4, denominator: 4)))
            }
            if let laterKey, laterKey.measure == index {
                elements.append(.keySignature(KeySignature(concertKey: laterKey.key)))
            }
            elements.append(.chord(Chord(duration: .whole, notes: ChordNotes([Note(pitch: 76, tpc: 18)]))))
            return Measure(voices: [Voice(elements: elements)], lineBreak: index == 1)
        }
        let instrument = transposing
            ? Instrument(id: "clarinet", transposeDiatonic: -1, transposeChromatic: -2)
            : Instrument(id: "voice")
        let staff = Staff(defaultClefType: "G", measures: (0 ..< 4).map(bar))
        return Score(division: 480, parts: [Part(id: "P1", instrument: instrument, staves: [staff])])
    }

    /// `score` laid out at written pitch, as a host showing a transposing part draws it.
    private func layout(_ score: Score) -> LayoutDocument {
        LayoutEngine.layout(score: score.writtenPitchView(), options: ScoreViewOptions(), availableWidth: 900)
    }

    /// Every key signature `measure` draws: its accidentals, its cancelling naturals and its first glyph's x.
    private func keySignatures(_ measure: LayoutMeasure) -> [(sharps: Int, flats: Int, naturals: [Int], x: CGFloat)] {
        measure.elements.compactMap { element in
            guard case let .keySignature(sharps, flats, _, naturals, origin, _) = element else { return nil }
            return (sharps, flats, naturals, origin.x)
        }
    }

    private func firstNoteheadX(_ measure: LayoutMeasure) -> CGFloat? {
        for element in measure.elements {
            if case let .chord(notes, _, _, _, _, _, _, _, _, _, _) = element, let first = notes.first {
                return first.origin.x
            }
        }
        return nil
    }

    private func measure(_ index: Int, in doc: LayoutDocument) throws -> LayoutMeasure {
        try #require(doc.systems.flatMap(\.measures).first { $0.measureIndex == index })
    }

    /// Both systems open with D major's two sharps, and their first note clears the second one.
    @Test func everySystemHeadDrawsTheOpeningKey() throws {
        let doc = layout(score(transposing: true))
        try #require(doc.systems.count >= 2)
        let advance = KeySignatureSteps.advance(sp: doc.metrics.sp)
        for system in doc.systems.prefix(2) {
            let head = try #require(system.measures.first)
            let keys = keySignatures(head)
            #expect(keys.count == 1)
            let key = try #require(keys.first)
            #expect(key.sharps == 2)
            #expect(key.flats == 0)
            #expect(key.naturals.isEmpty)
            let noteX = try #require(firstNoteheadX(head))
            #expect(noteX >= key.x + advance * 2)
        }
    }

    /// The same keyless staff on a concert-pitch part opens in C and draws no signature anywhere.
    @Test func aConcertKeylessStaffDrawsNoKey() {
        let doc = layout(score(transposing: false))
        #expect(doc.systems.flatMap(\.measures).flatMap(keySignatures).isEmpty)
    }

    /// A later change to concert B♭ reads C for the part, so its signature cancels the opening D major's two sharps.
    @Test func aLaterChangeToCCancelsTheOpeningKey() throws {
        let doc = layout(score(transposing: true, laterKey: (measure: 3, key: -2)))
        let bar = try measure(3, in: doc)
        let key = try #require(keySignatures(bar).first)
        #expect(key.sharps == 0)
        #expect(key.flats == 0)
        #expect(key.naturals.count == 2)
        let noteX = try #require(firstNoteheadX(bar))
        #expect(noteX >= key.x + KeySignatureSteps.advance(sp: doc.metrics.sp) * 2)
    }

    /// A key declared at the head of bar 0 is the key the staff opens in, not a change from `Staff.openingKey`, which
    /// the view moved along with it: concert B♭ written C draws no naturals, and no room for the sharps of the D the
    /// opening key reads — the time signature stands off the empty key exactly as on a concert staff declaring C.
    @Test func aHeadKeyIsNotAChangeFromTheOpeningKey() throws {
        let head = try measure(0, in: layout(score(transposing: true, headKey: -2)))
        let key = try #require(keySignatures(head).first)
        #expect(key.sharps == 0)
        #expect(key.flats == 0)
        #expect(key.naturals.isEmpty)
        let concert = try measure(0, in: layout(score(transposing: false, headKey: 0)))
        let concertKey = try #require(keySignatures(concert).first)
        let timeOffset = try #require(timeSignatureX(head)) - key.x
        let concertTimeOffset = try #require(timeSignatureX(concert)) - concertKey.x
        #expect(abs(timeOffset - concertTimeOffset) < 0.001)
    }

    /// A horizontal host lays the score out at exactly `naturalContentWidth` (`LayoutBridge+Document`), so the line
    /// must not end past it — on the concert score, the control, nor on the written view, whose synthesized two sharps
    /// ran 2.6 pt past it when the estimate left them out. That only fails because the column (23.8 pt) outgrew the
    /// estimate's slack here (21.2 pt: its fixed part-label reservation, less the natural stretch and the synthesized
    /// clef it has never counted), so the written line is also held to end exactly as far from its estimate as the
    /// concert line: its bars are the concert ones with their E5s at F♯5, which D major spells with no accidental.
    @Test func theHorizontalEstimateReservesTheOpeningKey() {
        let options = ScoreViewOptions(wrapToViewWidth: false)
        /// How far past the estimate the line laid out at it ends.
        func overrun(_ score: Score) -> CGFloat {
            let estimate = LayoutEngine.naturalContentWidth(score: score, options: options)
            let doc = LayoutEngine.layout(score: score, options: options, availableWidth: estimate)
            let lineEnd = doc.systems.map { $0.origin.x + $0.size.width }.max() ?? 0
            return lineEnd - estimate
        }
        let concert = overrun(score(transposing: false))
        let written = overrun(score(transposing: true).writtenPitchView())
        #expect(concert <= 0.5)
        #expect(written <= 0.5)
        #expect(abs(written - concert) < 0.5, "written \(written), concert \(concert)")
    }

    private func timeSignatureX(_ measure: LayoutMeasure) -> CGFloat? {
        measure.elements.lazy.compactMap { element -> CGFloat? in
            guard case let .timeSignature(_, _, _, origin, _) = element else { return nil }
            return origin.x
        }.first
    }
}
