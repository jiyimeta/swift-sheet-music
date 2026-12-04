@testable import SheetMusicCore
import Testing

struct ScoreTransposeTests {
    // MARK: - respelledKey

    @Test func respelledKeyKeepsInRangeValues() {
        #expect(Score.respelledKey(3) == 3)
        #expect(Score.respelledKey(7) == 7) // C# major stays C# (not Db)
        #expect(Score.respelledKey(-7) == -7) // Cb major stays Cb
    }

    @Test func respelledKeyClampsOverflow() {
        #expect(Score.respelledKey(8) == -4) // 8 sharps → Ab major
        #expect(Score.respelledKey(-8) == 4) // 8 flats → E major
        #expect(Score.respelledKey(14) == 2) // → D major
    }

    /// The loop `respelledKey` used to be: the reference its constant-time form must equal.
    private static func loopedRespelledKey(_ key: Int) -> Int {
        var k = key
        while k > 7 {
            k -= 12
        }
        while k < -7 {
            k += 12
        }
        return k
    }

    @Test func respelledKeyEqualsTheReferenceLoopOverASweep() {
        for key in -200 ... 200 {
            #expect(Score.respelledKey(key) == Self.loopedRespelledKey(key), "key \(key)")
        }
        #expect(Score.respelledKey(7) == 7)
        #expect(Score.respelledKey(-7) == -7)
        #expect(Score.respelledKey(8) == -4)
        #expect(Score.respelledKey(-8) == 4)
    }

    @Test func respelledKeyFoldsTheExtremesInConstantTime() {
        // Int.max = 9223372036854775807 ≡ 7 (mod 12) and Int.min = -9223372036854775808 ≡ 4 (mod 12), so the
        // fold lands on 7 and 4; the old loops would run about 7.7e17 times.
        #expect(Score.respelledKey(Int.max) == 7)
        #expect(Score.respelledKey(Int.min) == 4)
    }

    // MARK: - transposed(bySemitones:)

    private func makeCMajorScore(
        useDrumset: Bool = false,
        group: String = "pitched",
    ) -> Score {
        let note = Note(pitch: 60, tpc: 14)
        let chord = Chord(duration: .quarter, notes: ChordNotes([note]))
        let voice = Voice(elements: [
            .keySignature(KeySignature(concertKey: 0)),
            .chord(chord),
        ])
        let staff = Staff(group: group, measures: [Measure(voices: [voice])])
        let inst = Instrument(id: "i", longName: "i", useDrumset: useDrumset)
        return Score(division: 480, parts: [
            Part(id: "p0", instrument: inst, staves: [staff]),
        ])
    }

    private func firstNote(_ score: Score) -> Note? {
        guard case let .chord(c) = score.parts[0].staves[0]
            .measures[0].voices[0].elements[1] else { return nil }
        return c.notes.first
    }

    private func firstKey(_ score: Score) -> Int? {
        guard case let .keySignature(k) = score.parts[0].staves[0]
            .measures[0].voices[0].elements[0] else { return nil }
        return k.concertKey
    }

    @Test func transposeZeroIsIdentity() {
        let score = makeCMajorScore()
        #expect(score.transposed(bySemitones: 0) == score)
    }

    @Test func transposeUpTwoShiftsPitchAndKey() {
        let out = makeCMajorScore().transposed(bySemitones: 2)
        #expect(firstNote(out)?.pitch == 62)
        #expect(firstKey(out) == 2)
    }

    @Test func transposeDownThreeShiftsPitch() {
        let out = makeCMajorScore().transposed(bySemitones: -3)
        #expect(firstNote(out)?.pitch == 57)
    }

    @Test func drumsetPartIsNotTransposed() {
        let out = makeCMajorScore(useDrumset: true).transposed(bySemitones: 2)
        #expect(firstNote(out)?.pitch == 60)
        #expect(firstKey(out) == 0)
    }

    @Test func percussionStaffIsNotTransposed() {
        let out = makeCMajorScore(group: "percussion").transposed(bySemitones: 5)
        #expect(firstNote(out)?.pitch == 60)
    }

    @Test func tickStructurePreservedSoCursorsStayValid() {
        let score = makeCMajorScore()
        let out = score.transposed(bySemitones: 4)
        #expect(
            out.parts[0].staves[0].measures[0].voices[0].elements.count
                == score.parts[0].staves[0].measures[0].voices[0].elements.count,
        )
    }

    @Test func transposePreservesChromaticSpellingRelativeToKey() {
        // B♭ (tpc 12, pitch 70) in G major (key +1), transposed +1 semitone.
        // The key becomes A♭ major (-4) and the note must stay a *lowered*
        // scale degree → C♭ (tpc 7, flat), NOT B♮ (tpc 13).
        let note = Note(pitch: 70, tpc: 12, accidental: .flat)
        let chord = Chord(duration: .quarter, notes: ChordNotes([note]))
        let voice = Voice(elements: [
            .keySignature(KeySignature(concertKey: 1)),
            .chord(chord),
        ])
        let staff = Staff(group: "pitched", measures: [Measure(voices: [voice])])
        let inst = Instrument(id: "i", longName: "i")
        let score = Score(division: 480, parts: [
            Part(id: "p0", instrument: inst, staves: [staff]),
        ])
        let out = score.transposed(bySemitones: 1)
        guard case let .keySignature(k) = out.parts[0].staves[0]
            .measures[0].voices[0].elements[0],
            case let .chord(c) = out.parts[0].staves[0]
                .measures[0].voices[0].elements[1],
                let n = c.notes.first
        else {
            Issue.record("unexpected transposed structure")
            return
        }
        #expect(k.concertKey == -4) // A♭ major
        #expect(n.pitch == 71)
        #expect(n.tpc == 7) // C♭, not B♮ (tpc 13)
        #expect(n.accidental == .flat)
    }

    @Test func transposePreservesDoubleAlterationSpelling() {
        // A♭ (tpc 10, pitch 68) in G major (key +1), transposed +1 semitone.
        // It must stay a *doubly-lowered* scale degree → B𝄫 (tpc 5,
        // double-flat) in A♭ major, NOT A♮ (tpc 17).
        let note = Note(pitch: 68, tpc: 10, accidental: .flat)
        let chord = Chord(duration: .quarter, notes: ChordNotes([note]))
        let voice = Voice(elements: [
            .keySignature(KeySignature(concertKey: 1)),
            .chord(chord),
        ])
        let staff = Staff(group: "pitched", measures: [Measure(voices: [voice])])
        let inst = Instrument(id: "i", longName: "i")
        let score = Score(division: 480, parts: [
            Part(id: "p0", instrument: inst, staves: [staff]),
        ])
        let out = score.transposed(bySemitones: 1)
        guard case let .chord(c) = out.parts[0].staves[0]
            .measures[0].voices[0].elements[1],
            let n = c.notes.first
        else {
            Issue.record("unexpected transposed structure")
            return
        }
        #expect(n.pitch == 69)
        #expect(n.tpc == 5) // B𝄫, not A♮ (tpc 17)
        #expect(n.accidental == .doubleFlat)
    }

    /// Which notes carry a glyph is decided by the BAR, not the key alone, and a transposition moves every note
    /// and the key by the same interval — so the set of notes that need one does not change. Under E♭ major an
    /// A♮ followed by an A♭ needs the ♭ back; transposed +2 into F major that is B♮ then B♭, and the B♭ still
    /// needs its ♭ even though F major's signature spells it. Re-deriving the glyph from the key drops it.
    @Test func transposeKeepsAnAccidentalTheBarCallsFor() {
        let notes = [
            Note(pitch: 69, tpc: 17, accidental: .natural), // A♮4
            Note(pitch: 68, tpc: 10, accidental: .flat), // A♭4, cancelling the ♮
            Note(pitch: 68, tpc: 10), // A♭4, already in force
        ]
        let voice = Voice(elements: [.keySignature(KeySignature(concertKey: -3))]
            + notes.map { .chord(Chord(duration: .quarter, notes: ChordNotes([$0]))) })
        let staff = Staff(group: "pitched", measures: [Measure(voices: [voice])])
        let score = Score(division: 480, parts: [
            Part(id: "p0", instrument: Instrument(id: "i", longName: "i"), staves: [staff]),
        ])
        let out = score.transposed(bySemitones: 2)
        let transposed = (1 ... 3).map { index -> Note? in
            guard case let .chord(c) = out.parts[0].staves[0].measures[0].voices[0].elements[index] else {
                return nil
            }
            return c.notes.first
        }
        #expect(transposed.map { $0?.tpc } == [19, 12, 12]) // B♮, B♭, B♭
        #expect(transposed.map { $0?.accidental } == [.natural, .flat, nil])
    }

    @Test func transposePreservesTieMetadata() {
        // A tie spanning a key change keeps its forward/back markers. Here
        // both sections stay in range under the chosen offset (D♭→E, B♭→C♯),
        // so the tied D♮ is spelled consistently as E♯ on both ends.
        let origin = Note(pitch: 62, tpc: 16, tieForward: 1)
        let cont = Note(pitch: 62, tpc: 16, tieBack: 1)
        let m0 = Measure(voices: [Voice(elements: [
            .keySignature(KeySignature(concertKey: -5)),
            .chord(Chord(duration: .quarter, notes: ChordNotes([origin]))),
        ])])
        let m1 = Measure(voices: [Voice(elements: [
            .keySignature(KeySignature(concertKey: -2)),
            .chord(Chord(duration: .quarter, notes: ChordNotes([cont]))),
        ])])
        let staff = Staff(group: "pitched", measures: [m0, m1])
        let inst = Instrument(id: "i", longName: "i")
        let score = Score(division: 480, parts: [
            Part(id: "p0", instrument: inst, staves: [staff]),
        ])
        let out = score.transposed(bySemitones: 3)
        func note(measure: Int) -> Note? {
            guard case let .chord(c) = out.parts[0].staves[0]
                .measures[measure].voices[0].elements[1] else { return nil }
            return c.notes.first
        }
        #expect(note(measure: 0)?.tieForward == 1)
        #expect(note(measure: 1)?.tieBack == 1)
        #expect(note(measure: 0)?.tpc == 25) // E♯
        #expect(note(measure: 1)?.tpc == 25) // E♯ (consistent)
    }

    // MARK: - modulation enharmonic-key selection

    /// Build a single-staff score from `(key, measureCount)` sections; each
    /// section opens with its key signature, every measure holds one note.
    private func makeModulatingScore(_ sections: [(key: Int, measures: Int)]) -> Score {
        var measures: [Measure] = []
        for section in sections {
            for index in 0 ..< section.measures {
                var elements: [VoiceElement] = []
                if index == 0 {
                    elements.append(.keySignature(KeySignature(concertKey: section.key)))
                }
                elements.append(.chord(Chord(
                    duration: .quarter, notes: ChordNotes([Note(pitch: 60, tpc: 14)]),
                )))
                measures.append(Measure(voices: [Voice(elements: elements)]))
            }
        }
        let staff = Staff(group: "pitched", measures: measures)
        let inst = Instrument(id: "i", longName: "i")
        return Score(division: 480, parts: [Part(id: "p", instrument: inst, staves: [staff])])
    }

    private func keySignatures(_ score: Score) -> [Int] {
        var result: [Int] = []
        for measure in score.parts[0].staves[0].measures {
            for element in measure.voices[0].elements {
                if case let .keySignature(k) = element { result.append(k.concertKey) }
            }
        }
        return result
    }

    @Test func modulationDbBbBup3PrefersSharpForLongerKeys() {
        // Db(long)→Bb(med)→B(short), +3 → E→C#→D: the prominent Db & Bb
        // sections keep sharp spelling (E, C#); the brief B section is the
        // one forced to respell (D).
        let score = makeModulatingScore([(-5, 4), (-2, 2), (5, 1)])
        #expect(keySignatures(score.transposed(bySemitones: 3)) == [4, 7, 2])
    }

    @Test func modulationDbBbBup1SacrificesBriefKey() {
        let score = makeModulatingScore([(-5, 4), (-2, 2), (5, 1)])
        #expect(keySignatures(score.transposed(bySemitones: 1)) == [2, 5, 0]) // D, B, C
    }

    @Test func modulationCEbCdown1KeepsAllInRange() {
        let score = makeModulatingScore([(0, 2), (-3, 2), (0, 2)])
        #expect(keySignatures(score.transposed(bySemitones: -1)) == [5, 2, 5]) // B, D, B
    }

    @Test func modulationCCsharpUp1ChoosesFlatToStayInRange() {
        let score = makeModulatingScore([(0, 2), (7, 2)])
        #expect(keySignatures(score.transposed(bySemitones: 1)) == [-5, 2]) // Db, D
    }

    // MARK: - Chord symbols

    /// A chord symbol names the same harmony the notes spell, so it has
    /// to move with them. Leaving `.harmony` out of the transform put a
    /// transposed lead sheet's symbols a whole interval away from the
    /// notes and key signature under them. MuseScore transposes the
    /// harmony root / bass by the same fifths (`Transpose::transposeTpc`).
    private func makeLeadSheet(concertKey: Int, harmony: Harmony) -> Score {
        let note = Note(pitch: 60, tpc: 14)
        let chord = Chord(duration: .quarter, notes: ChordNotes([note]))
        let voice = Voice(elements: [
            .keySignature(KeySignature(concertKey: concertKey)),
            .harmony(harmony),
            .chord(chord),
        ])
        return Score(division: 480, parts: [Part(
            id: "p0",
            instrument: Instrument(id: "i", longName: "i"),
            staves: [Staff(measures: [Measure(voices: [voice])])],
        )])
    }

    private func firstHarmony(_ score: Score) -> Harmony? {
        guard case let .harmony(h) = score.parts[0].staves[0]
            .measures[0].voices[0].elements[1] else { return nil }
        return h
    }

    @Test func harmonyRootAndBassTransposeWithTheNotes() {
        // C major, Cmaj7/F (root TPC 14, bass 13) up 2 → D major,
        // Dmaj7/G (16 / 15).
        let score = makeLeadSheet(
            concertKey: 0,
            harmony: Harmony(name: "maj7", rootTpc: 14, bassTpc: 13),
        )
        let out = score.transposed(bySemitones: 2)
        #expect(firstHarmony(out)?.rootTpc == 16)
        #expect(firstHarmony(out)?.bassTpc == 15)
        // …and the name suffix is untouched.
        #expect(firstHarmony(out)?.name == "maj7")
    }

    @Test func harmonyMovesByTheSameFifthsAsTheKey() {
        // E♭ major (−3), Fm7 (root TPC 13) down 2 → D♭ major (−5),
        // E♭m7 (11). The root keeps its degree in the key.
        let score = makeLeadSheet(
            concertKey: -3, harmony: Harmony(name: "m7", rootTpc: 13),
        )
        let out = score.transposed(bySemitones: -2)
        #expect(firstKey(out) == -5)
        #expect(firstHarmony(out)?.rootTpc == 11)
    }

    @Test func textOnlyHarmonyIsLeftAlone() {
        // No root TPC — the symbol is literal text MuseScore could not
        // parse, so there is nothing to transpose.
        let score = makeLeadSheet(
            concertKey: 0, harmony: Harmony(name: "N.C."),
        )
        let out = score.transposed(bySemitones: 3)
        #expect(firstHarmony(out)?.rootTpc == nil)
        #expect(firstHarmony(out)?.name == "N.C.")
    }

    // MARK: - A staff with no opening key signature

    /// One bar holding a whole concert E5 (pitch 76, tpc 18), on a staff that declares `headKey` at its head — or,
    /// for `nil`, no key at all, as a reloaded C-major file has it. `transposing` makes the part a B♭ instrument.
    private func eFive(headKey: Int?, transposing: Bool = false) -> Score {
        let head: [VoiceElement] = headKey.map { [.keySignature(KeySignature(concertKey: $0))] } ?? []
        let elements = head + [.chord(Chord(duration: .whole, notes: ChordNotes([Note(pitch: 76, tpc: 18)])))]
        let inst = Instrument(
            id: "i", longName: "i", transposeDiatonic: transposing ? -1 : 0, transposeChromatic: transposing ? -2 : 0,
        )
        let staff = Staff(measures: [Measure(voices: [Voice(elements: elements)])])
        return Score(division: 480, parts: [Part(id: "p0", instrument: inst, staves: [staff])])
    }

    private func lastNote(_ score: Score) -> Note? {
        guard case let .chord(c) = score.parts[0].staves[0].measures[0].voices[0].elements.last else { return nil }
        return c.notes.first
    }

    /// With no key element to rewrite, the staff's opening key carries the transposition: +2 opens in D major, so
    /// concert E5 reads F♯5 with no glyph of its own under a signature that now exists.
    @Test func transposeMovesAKeylessStaffsOpeningKey() {
        let out = eFive(headKey: nil).transposed(bySemitones: 2)
        #expect(out.parts[0].staves[0].openingKey == 2)
        #expect(out.activeKey(staff: StaffAddress(partIndex: 0, staffIndexInPart: 0), measureIndex: 0) == 2)
        #expect(lastNote(out)?.pitch == 78)
        #expect(lastNote(out)?.tpc == 20) // F♯
        #expect(lastNote(out)?.accidental == nil)
    }

    /// The reader's transpose over a B♭ part's written view. A keyless staff must come out as the same staff with an
    /// explicit C-major head does — opening key, key in force, note. +6 is the tritone, whose two candidate offsets
    /// meet at A♭ only by respelling one of them (D + 6 fifths is 8 sharps); at −1 the key histogram decides the
    /// offset, and reading the keyless staff as C there would give C♯ where the declared one gives D♭.
    @Test(arguments: [6, -1])
    func transposingAWrittenViewOfAKeylessStaff(delta: Int) {
        let keyless = eFive(headKey: nil, transposing: true).writtenPitchView().transposed(bySemitones: delta)
        let declared = eFive(headKey: 0, transposing: true).writtenPitchView().transposed(bySemitones: delta)
        let staff = StaffAddress(partIndex: 0, staffIndexInPart: 0)
        let declaredKey = declared.activeKey(staff: staff, measureIndex: 0)
        #expect(keyless.parts[0].staves[0].openingKey == declaredKey)
        #expect(keyless.activeKey(staff: staff, measureIndex: 0) == declaredKey)
        #expect(lastNote(keyless) == lastNote(declared))
    }
}
