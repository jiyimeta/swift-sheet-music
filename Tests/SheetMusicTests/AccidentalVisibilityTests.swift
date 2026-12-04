import Foundation
@testable import SheetMusicCore
@testable import SheetMusicMSCX
@testable import SheetMusicXMLTools
import Testing

/// Tests for redundant auto-accidental suppression
/// (`Score.suppressingRedundantAccidentals()`) and `<role>` decoding.
struct AccidentalVisibilityTests {
    // MARK: - Builders

    /// Build a single-staff score from a list of measures, where each
    /// measure is a list of (note, duration) entries forming voice 0.
    /// An optional concert key is declared at the start of measure 0.
    private static func score(
        key: Int? = nil,
        measures: [[(note: Note, duration: NoteDuration)]],
    ) -> Score {
        var builtMeasures: [Measure] = []
        for (measureIndex, entries) in measures.enumerated() {
            var elements: [VoiceElement] = []
            if measureIndex == 0, let key {
                elements.append(.keySignature(KeySignature(concertKey: key)))
            }
            for entry in entries {
                elements.append(.chord(Chord(
                    duration: entry.duration, notes: [entry.note],
                )))
            }
            builtMeasures.append(Measure(voices: [Voice(elements: elements)]))
        }
        let staff = Staff(measures: builtMeasures)
        let part = Part(id: "1", instrument: Instrument(id: "x"), staves: [staff])
        return Score(division: 480, parts: [part])
    }

    /// The accidental on staff 0, measure `m`, the `c`-th chord (ignoring
    /// any leading key signature), note 0.
    private static func accidental(
        _ score: Score, measure m: Int, chord c: Int,
    ) -> Accidental? {
        let elements = score.parts[0].staves[0].measures[m].voices[0].elements
        let chords = elements.compactMap { element -> Chord? in
            if case let .chord(chord) = element { return chord }
            return nil
        }
        return chords[c].notes[0].accidental
    }

    /// Concrete notes (octave 4 unless noted). pitch / tpc pairs verified
    /// against MuseScore's TPC line-of-fifths.
    private static func cSharp4(role: AccidentalRole = .auto) -> Note {
        Note(pitch: 61, tpc: 21, accidental: .sharp, accidentalRole: role)
    }

    private static func cNatural4(role: AccidentalRole = .auto) -> Note {
        Note(pitch: 60, tpc: 14, accidental: .natural, accidentalRole: role)
    }

    private static func eNatural4(role: AccidentalRole = .auto) -> Note {
        Note(pitch: 64, tpc: 18, accidental: .natural, accidentalRole: role)
    }

    private static func fSharp4(role: AccidentalRole = .auto) -> Note {
        Note(pitch: 66, tpc: 20, accidental: .sharp, accidentalRole: role)
    }

    private static func eFlat4(role: AccidentalRole = .auto) -> Note {
        Note(pitch: 63, tpc: 11, accidental: .flat, accidentalRole: role)
    }

    // MARK: - Suppress redundant AUTO

    @Test("E natural in C major (auto) → accidental removed")
    func redundantNaturalInCMajorSuppressed() {
        let s = Self.score(measures: [[(Self.eNatural4(), .quarter)]])
        let out = s.suppressingRedundantAccidentals()
        #expect(Self.accidental(out, measure: 0, chord: 0) == nil)
    }

    @Test("Second C# after first C# (both auto) → second removed, first kept")
    func secondSharpSuppressedFirstKept() {
        let s = Self.score(measures: [[
            (Self.cSharp4(), .quarter),
            (Self.cSharp4(), .quarter),
        ]])
        let out = s.suppressingRedundantAccidentals()
        #expect(Self.accidental(out, measure: 0, chord: 0) == .sharp)
        #expect(Self.accidental(out, measure: 0, chord: 1) == nil)
    }

    /// A display view's staff can open in a key no element declares — a B♭ part's written view of a keyless C-major
    /// file opens in D (`Staff.openingKey`). The state is seeded from it: an F♮ cancels the opening F♯ and keeps its
    /// glyph, and an F♯ in the next bar is covered and loses its own.
    @Test("A staff's opening key seeds the state")
    func openingKeySeedsTheState() {
        var s = Self.score(measures: [
            [(Note(pitch: 65, tpc: 13, accidental: .natural), .quarter)],
            [(Self.fSharp4(), .quarter)],
        ])
        s.parts.updateValue(at: 0) { $0.staves.updateValue(at: 0) { $0.openingKey = 2 } }
        let out = s.suppressingRedundantAccidentals()
        #expect(Self.accidental(out, measure: 0, chord: 0) == .natural)
        #expect(Self.accidental(out, measure: 1, chord: 0) == nil)
    }

    @Test("F# in G major (auto) → removed")
    func keySharpSuppressed() {
        let s = Self.score(key: 1, measures: [[(Self.fSharp4(), .quarter)]])
        let out = s.suppressingRedundantAccidentals()
        #expect(Self.accidental(out, measure: 0, chord: 0) == nil)
    }

    // MARK: - KEEP must NOT suppress

    @Test("First C# in C major → kept")
    func neededSharpKept() {
        let s = Self.score(measures: [[(Self.cSharp4(), .quarter)]])
        let out = s.suppressingRedundantAccidentals()
        #expect(Self.accidental(out, measure: 0, chord: 0) == .sharp)
    }

    @Test("Natural cancels prior sharp in same measure → kept")
    func cancellingNaturalKept() {
        let s = Self.score(measures: [[
            (Self.cSharp4(), .quarter),
            (Self.cNatural4(), .quarter),
        ]])
        let out = s.suppressingRedundantAccidentals()
        #expect(Self.accidental(out, measure: 0, chord: 0) == .sharp)
        // The natural cancels the prior sharp on the same line — needed.
        #expect(Self.accidental(out, measure: 0, chord: 1) == .natural)
    }

    @Test("Redundant accidental with USER role → kept")
    func userRoleAlwaysKept() {
        let s = Self.score(measures: [[(Self.eNatural4(role: .user), .quarter)]])
        let out = s.suppressingRedundantAccidentals()
        #expect(Self.accidental(out, measure: 0, chord: 0) == .natural)
    }

    @Test("After measure boundary the needed accidental reappears (state reset)")
    func stateResetsAtBarline() {
        let s = Self.score(measures: [
            [(Self.cSharp4(), .whole)],
            [(Self.cSharp4(), .whole)],
        ])
        let out = s.suppressingRedundantAccidentals()
        // Both kept: the second measure starts a fresh state, so its C#
        // is again needed against the C-major key signature.
        #expect(Self.accidental(out, measure: 0, chord: 0) == .sharp)
        #expect(Self.accidental(out, measure: 1, chord: 0) == .sharp)
    }

    // MARK: - A tie across the barline

    @Test("A note after a tied-over sharp keeps its restated sharp; the one after it is covered")
    func tiedOverSharpIsRestated() {
        var start = Self.fSharp4()
        start.tieForward = 1
        let tied = Note(pitch: 66, tpc: 20, tieBack: 1)
        let s = Self.score(measures: [
            [(start, .whole)],
            [(tied, .quarter), (Self.fSharp4(), .quarter), (Self.fSharp4(), .quarter)],
        ])
        let out = s.suppressingRedundantAccidentals()
        #expect(Self.accidental(out, measure: 0, chord: 0) == .sharp)
        #expect(Self.accidental(out, measure: 1, chord: 0) == nil)
        // MuseScore's TIE_CONTEXT: the tied note drew no ♯, so the next F♯ restates it…
        #expect(Self.accidental(out, measure: 1, chord: 1) == .sharp)
        // …and that restatement covers the note after it.
        #expect(Self.accidental(out, measure: 1, chord: 2) == nil)
    }

    @Test("A tied-over note that shows its own sharp covers the next one")
    func tiedOverVisibleSharpCovers() {
        var start = Self.fSharp4()
        start.tieForward = 1
        var tied = Self.fSharp4(role: .user)
        tied.tieBack = 1
        let s = Self.score(measures: [
            [(start, .whole)],
            [(tied, .quarter), (Self.fSharp4(), .quarter)],
        ])
        let out = s.suppressingRedundantAccidentals()
        #expect(Self.accidental(out, measure: 1, chord: 0) == .sharp)
        #expect(Self.accidental(out, measure: 1, chord: 1) == nil)
    }

    @Test("A tied note spelled like its start draws no automatic accidental, and the next note restates")
    func tiedNoteDropsItsAutomaticAccidental() {
        var start = Self.fSharp4()
        start.tieForward = 1
        var tied = Self.fSharp4()
        tied.tieBack = 1
        let s = Self.score(measures: [
            [(start, .whole)],
            [(tied, .quarter), (Self.fSharp4(), .quarter)],
        ])
        let out = s.suppressingRedundantAccidentals()
        #expect(Self.accidental(out, measure: 1, chord: 0) == nil)
        #expect(Self.accidental(out, measure: 1, chord: 1) == .sharp)
    }

    @Test("A tie that changes the spelling keeps the tied note's accidental")
    func enharmonicTieKeepsAccidental() {
        var start = Self.fSharp4()
        start.tieForward = 1
        let tied = Note(pitch: 66, tpc: 8, accidental: .flat, tieBack: 1) // G♭4
        let s = Self.score(measures: [
            [(start, .whole)],
            [(tied, .quarter), (Note(pitch: 66, tpc: 8, accidental: .flat), .quarter)],
        ])
        let out = s.suppressingRedundantAccidentals()
        #expect(Self.accidental(out, measure: 1, chord: 0) == .flat)
        #expect(Self.accidental(out, measure: 1, chord: 1) == nil)
    }

    @Test("A grace note is read before its chord: its sharp covers the chord's, a redundant one goes")
    func graceNotesJoinTheState() {
        let graces = [
            GraceChord(graceType: .acciaccatura, duration: .eighth, notes: [Self.eNatural4()]),
            GraceChord(graceType: .acciaccatura, duration: .eighth, notes: [Self.cSharp4()]),
        ]
        let chord = Chord(duration: .quarter, notes: [Self.cSharp4()], graceNotesBefore: graces)
        let staff = Staff(measures: [Measure(voices: [Voice(elements: [.chord(chord)])])])
        let part = Part(id: "1", instrument: Instrument(id: "x"), staves: [staff])
        let out = Score(division: 480, parts: [part]).suppressingRedundantAccidentals()
        guard case let .chord(result) = out.parts[0].staves[0].measures[0].voices[0].elements[0]
        else { Issue.record("chord"); return }
        #expect(result.graceNotesBefore[0].notes[0].accidental == nil) // E♮ in C major
        #expect(result.graceNotesBefore[1].notes[0].accidental == .sharp)
        #expect(result.notes[0].accidental == nil) // covered by the grace's ♯
    }

    @Test("F and F♯ in one chord both keep their accidental, even where the bar already covers one")
    func alteredUnisonKeepsBoth() {
        let fNatural4 = Note(pitch: 65, tpc: 13, accidental: .natural, accidentalRole: .auto)
        let staff = Staff(measures: [Measure(voices: [Voice(elements: [
            .chord(Chord(duration: .quarter, notes: [fNatural4, Self.fSharp4()])), // ♮ covered by C major
            .chord(Chord(duration: .quarter, notes: [Self.fSharp4()])), // covered by the chord's F♯
            .chord(Chord(duration: .quarter, notes: [Self.fSharp4(), fNatural4])), // ♯ covered by the F♯ before
            .chord(Chord(duration: .quarter, notes: [fNatural4])), // covered, and alone in its chord
        ])])])
        let part = Part(id: "1", instrument: Instrument(id: "x"), staves: [staff])
        let out = Score(division: 480, parts: [part]).suppressingRedundantAccidentals()
        let chords = out.parts[0].staves[0].measures[0].voices[0].elements.compactMap { element -> Chord? in
            if case let .chord(chord) = element { return chord }
            return nil
        }
        #expect(chords[0].notes.map(\.accidental) == [.natural, .sharp])
        #expect(chords[1].notes.map(\.accidental) == [nil])
        #expect(chords[2].notes.map(\.accidental) == [.sharp, .natural])
        #expect(chords[3].notes.map(\.accidental) == [nil])
    }

    // MARK: - Regression: every accidental needed → none removed

    @Test("All-needed accidentals → none removed")
    func allNeededUnchanged() {
        let s = Self.score(measures: [[
            (Self.cSharp4(), .quarter), // C# vs C-major C♮ — needed
            (Self.eFlat4(), .quarter), // E♭ vs C-major E♮ — needed
            (Self.fSharp4(), .quarter), // F# vs C-major F♮ — needed
        ]])
        let out = s.suppressingRedundantAccidentals()
        #expect(Self.accidental(out, measure: 0, chord: 0) == .sharp)
        #expect(Self.accidental(out, measure: 0, chord: 1) == .flat)
        #expect(Self.accidental(out, measure: 0, chord: 2) == .sharp)
        /// Pitches must be untouched.
        func notePitch(measure m: Int, chord c: Int) -> Int {
            let chords = out.parts[0].staves[0].measures[m].voices[0].elements
                .compactMap { e -> Chord? in
                    if case let .chord(chord) = e { return chord }
                    return nil
                }
            return chords[c].notes[0].pitch
        }
        #expect(notePitch(measure: 0, chord: 0) == 61)
        #expect(notePitch(measure: 0, chord: 1) == 63)
        #expect(notePitch(measure: 0, chord: 2) == 66)
    }

    @Test("Bracket is cleared together with the suppressed accidental")
    func bracketClearedOnSuppress() {
        var note = Self.eNatural4()
        note.accidentalBracket = .parenthesis
        let s = Self.score(measures: [[(note, .quarter)]])
        let out = s.suppressingRedundantAccidentals()
        let chords = out.parts[0].staves[0].measures[0].voices[0].elements
            .compactMap { e -> Chord? in
                if case let .chord(chord) = e { return chord }
                return nil
            }
        #expect(chords[0].notes[0].accidental == nil)
        #expect(chords[0].notes[0].accidentalBracket == .none)
    }

    // MARK: - Decode <role>

    private func parseNote(_ xml: String) throws -> Note {
        let node = try XMLTreeParser.parse(Data(xml.utf8))
        return try Note.decode(node)
    }

    @Test("<role>1</role> decodes to .user")
    func decodesUserRole() throws {
        let xml = """
        <Note><pitch>61</pitch><tpc>20</tpc>\
        <Accidental><subtype>accidentalSharp</subtype><role>1</role></Accidental></Note>
        """
        let note = try parseNote(xml)
        #expect(note.accidentalRole == .user)
    }

    @Test("Absent <role> decodes to .auto")
    func absentRoleDefaultsToAuto() throws {
        let xml = """
        <Note><pitch>61</pitch><tpc>20</tpc>\
        <Accidental><subtype>accidentalSharp</subtype></Accidental></Note>
        """
        let note = try parseNote(xml)
        #expect(note.accidentalRole == .auto)
    }

    @Test("<role>0</role> decodes to .auto")
    func explicitZeroRoleIsAuto() throws {
        let xml = """
        <Note><pitch>61</pitch><tpc>20</tpc>\
        <Accidental><subtype>accidentalSharp</subtype><role>0</role></Accidental></Note>
        """
        let note = try parseNote(xml)
        #expect(note.accidentalRole == .auto)
    }

    @Test("Note with no <Accidental> defaults to .auto role")
    func noAccidentalElementDefaultsToAuto() throws {
        let note = try parseNote("<Note><pitch>60</pitch><tpc>14</tpc></Note>")
        #expect(note.accidentalRole == .auto)
    }

    // MARK: - Percussion draws none

    /// A C♯ crash, an F♯ hi-hat and a USER-forced natural, with a sharped grace note in front of the crash — every
    /// one of which a pitched staff would keep.
    private static func percussionScore(group: String, useDrumset: Bool) -> Score {
        let grace = GraceChord(graceType: .acciaccatura, duration: .eighth, notes: ChordNotes([Self.fSharp4()]))
        let voice = Voice(elements: [
            .chord(Chord(duration: .quarter, notes: [Self.cSharp4()], graceNotesBefore: [grace])),
            .chord(Chord(duration: .quarter, notes: [Self.fSharp4()])),
            .chord(Chord(duration: .half, notes: [Self.eNatural4(role: .user)])),
        ])
        var instrument = Instrument(id: "drumset")
        instrument.useDrumset = useDrumset
        let staff = Staff(group: group, measures: [Measure(voices: [voice])])
        return Score(division: 480, parts: [Part(id: "1", instrument: instrument, staves: [staff])])
    }

    /// MuseScore never computes an accidental for a drum note, and one that reached the model anyway — an edit that
    /// moved a kit piece by a semitone — is not drawn: grace notes and USER-forced ones included.
    @Test("A percussion staff or a drumset part draws no accidental", arguments: [
        ("percussion", false), ("pitched", true), ("percussion", true),
    ])
    func percussionDrawsNone(group: String, useDrumset: Bool) {
        let out = Self.percussionScore(group: group, useDrumset: useDrumset).suppressingRedundantAccidentals()
        for chord in 0 ..< 3 {
            #expect(Self.accidental(out, measure: 0, chord: chord) == nil, "chord \(chord)")
        }
        guard case let .chord(crash) = out.parts[0].staves[0].measures[0].voices[0].elements[0] else {
            Issue.record("the first element is not the crash")
            return
        }
        #expect(crash.graceNotesBefore.first?.notes.first?.accidental == nil)
        #expect(crash.notes.first?.pitch == 61, "a drop, never a respelling: the kit piece stays the kit piece")
    }
}
