import SheetMusicFoundation

/// FNV-1a, 64-bit. Fixed constants, no seed — that is the whole point.
///
/// Split out of `ScoreFingerprint.swift` when the walk outgrew the file-length budget; the two are one unit and the
/// contract that governs both — what the walk covers and what it is blind to — is stated over there, on
/// `Score.stableFingerprint`. Internal rather than `private` only because the type spans several files — this one,
/// `+Parity`, and `+Occupants` — each of which was split off when the previous one reached the file-length budget:
/// nothing outside this module may see it. For the same reason the shared helpers those files call
/// (`combineTristate`, the two `combinePresence` overloads) are internal rather than file-private.
struct FNV1a {
    private(set) var value: UInt64 = 0xCBF2_9CE4_8422_2325

    mutating func combine(_ byte: UInt8) {
        value ^= UInt64(byte)
        value &*= 0x0000_0100_0000_01B3
    }

    mutating func combine(_ int: Int) {
        var bits = UInt64(bitPattern: Int64(int))
        for _ in 0 ..< 8 {
            combine(UInt8(truncatingIfNeeded: bits))
            bits >>= 8
        }
    }

    mutating func combine(_ flag: Bool) {
        combine(flag ? 1 : 0)
    }

    /// Feeds a `Double`'s raw bit pattern, 8 bytes, the same shape as `combine(_ int:)`.
    mutating func combine(_ double: Double) {
        var bits = double.bitPattern
        for _ in 0 ..< 8 {
            combine(UInt8(truncatingIfNeeded: bits))
            bits >>= 8
        }
    }

    /// Feeds a string's UTF-8 bytes, length-prefixed so two adjacent fields can never blur into each other (e.g. an
    /// empty string followed by "x" hashing the same as "x" followed by an empty string).
    mutating func combine(_ string: String) {
        combine(string.utf8.count)
        for byte in string.utf8 {
            combine(byte)
        }
    }

    /// `nil` gets the `-1` sentinel `combine(_ accidental:)` already established: a real string's length-prefixed
    /// encoding always starts with a non-negative count, which can never equal `-1`'s bit pattern.
    mutating func combine(_ string: String?) {
        guard let string else {
            combine(-1)
            return
        }
        combine(string)
    }

    mutating func combine(_ fraction: Fraction) {
        combine(fraction.numerator)
        combine(fraction.denominator)
    }

    /// Explicit 0/1 presence byte rather than a value-encoded sentinel, for the reason `combine(_ arpeggio:)`
    /// spells out: `Fraction.numerator` is a plain `Int` with no guaranteed range, so a `-1` sentinel could be
    /// mistaken for the first half of a real `Fraction(-1, d)`. The `nil` case is the `0` marker and nothing else,
    /// which no present case (always `1` followed by the fraction's own two fields) can produce.
    mutating func combine(_ fraction: Fraction?) {
        guard let fraction else {
            combine(0)
            return
        }
        combine(1)
        combine(fraction)
    }

    /// Same presence-byte shape as `combine(_ fraction:)` — both of a `StaffAddress`'s fields are unbounded `Int`s.
    mutating func combine(_ address: StaffAddress?) {
        guard let address else {
            combine(0)
            return
        }
        combine(1)
        combine(address.partIndex)
        combine(address.staffIndexInPart)
    }

    mutating func combine(_ duration: NoteDuration) {
        switch duration {
        case .whole: combine(1)
        case .half: combine(2)
        case .quarter: combine(3)
        case .eighth: combine(4)
        case .sixteenth: combine(5)
        case .thirtySecond: combine(6)
        case .sixtyFourth: combine(7)
        case .oneTwentyEighth: combine(8)
        case .twoFiftySixth: combine(9)
        case .measure: combine(10)
        case let .fraction(f):
            combine(11)
            combine(f)
        // Appended in 4.16: the numbering is shared with `NoteDurationWire`'s kind, and neither may renumber.
        case .breve: combine(12)
        case .long: combine(13)
        case .fiveHundredTwelfth: combine(14)
        case .oneThousandTwentyFourth: combine(15)
        }
    }

    /// `nil` gets a sentinel distinct from every real spelling: an `Accidental` is a non-empty raw-value string, so
    /// its length-prefixed encoding can never collide with the `-1` sentinel `combine(_ int:)` produces.
    mutating func combine(_ accidental: Accidental?) {
        guard let accidental else {
            combine(-1)
            return
        }
        combine(accidental.rawValue)
    }

    /// `nil` sentinel matches `combine(_ accidental:)`: `style`'s tag below is `0...4`, never `-1`.
    mutating func combine(_ glissando: Glissando?) {
        guard let glissando else {
            combine(-1)
            return
        }
        switch glissando.style {
        case .chromatic: combine(0)
        case .diatonic: combine(1)
        case .whiteKeys: combine(2)
        case .blackKeys: combine(3)
        case .portamento: combine(4)
        }
        switch glissando.visualType {
        case .straight: combine(0)
        case .wavy: combine(1)
        }
        combine(glissando.easeIn)
        combine(glissando.easeOut)
        combine(glissando.text)
    }

    mutating func combine(_ note: Note) {
        combine(note.pitch)
        combine(note.tpc)
        combine(note.accidental)
        combine(note.tieForward ?? -1)
        combine(note.tieBack ?? -1)
        combine(note.accidentalBracket.rawValue)
        combine(note.accidentalRole.rawValue)
        combine(note.glissando)
        combine(note.headType)
        switch note.parentheses {
        case .none: combine(0)
        case .left: combine(1)
        case .right: combine(2)
        case .both: combine(3)
        }
        combine(note.isSmall)
        combine(note.play)
        combine(note.visible)
        combineOccupied(note.fingerings, tag: 36)
        combineOccupied(note.symbols, tag: 46)
        combineOccupied(note.elementProperties.placement, tag: 84)
        if let color = note.elementProperties.color {
            combine(31)
            combine(color.red)
            combine(color.green)
            combine(color.blue)
            combine(color.alpha)
        }
    }

    /// `Arpeggio.subtype` is a plain `Int` (not an enum), so — unlike `combine(_ accidental:)`'s raw-value string
    /// or `combine(_ tremolo:)`'s raw-value enum — no type guarantees its range; a value-encoded sentinel like
    /// `-1` could alias a malformed-but-real `subtype`. Feed an explicit 0/1 presence byte instead: the `nil`
    /// case is then the single byte `0` and nothing else, which no non-nil case (always `1` followed by more
    /// bytes) can ever produce.
    mutating func combine(_ arpeggio: Arpeggio?) {
        guard let arpeggio else {
            combine(0)
            return
        }
        combine(1)
        combine(arpeggio.subtype)
        combine(arpeggio.timeStretch)
        combine(arpeggio.userLen1)
    }

    mutating func combine(_ lyric: Lyric) {
        combine(lyric.text)
        switch lyric.syllabic {
        case .single: combine(0)
        case .begin: combine(1)
        case .middle: combine(2)
        case .end: combine(3)
        }
        combine(lyric.ticks)
        combine(lyric.verse)
        // Brought in by `SetTextVisible` (intent 75): a hidden syllable is a state an edit can now reach, so a
        // mirror that failed to apply the hide has to disagree here. BY OCCUPANTS, so a score whose syllables are
        // all visible and uncolored feeds exactly the bytes it did before — which is what keeps every committed
        // replay golden and the layout golden unmoved. Font overrides also feed only occupied fields.
        combineOccupied(lyric.elementProperties, visibleTag: 61, colorTag: 62, placementTag: 80)
        combineOccupied(lyric.properties, firstTag: 85)
        if lyric.glottalStart { combine(144) }
        if let reading = lyric.reading {
            combine(145)
            combine(reading)
        }
    }

    /// Recurses into the grace chord's own notes (via `combine(_ note:)`) rather than hashing a count, so a
    /// planner that copies the wrong pitch into a grace note — not just the wrong number of them — is caught.
    mutating func combine(_ graceChord: GraceChord) {
        combine(graceChord.graceType.mscxTag)
        combine(graceChord.duration)
        combine(graceChord.notes.count)
        for note in graceChord.notes {
            combine(note)
        }
        // By occupants, like `Chord.spanners`: a grace that begins no slur feeds nothing, so every committed
        // fingerprint of a score without one stays put.
        combineOccupied(graceChord.spanners, tag: 123)
    }

    mutating func combine(_ articulation: ChordArticulation) {
        // Tags 0…6 and 8 are the original modeled kinds and 7 is `.unknown`; every kind added since takes the next
        // free tag after them, in `Kind.modeled` order.
        if case let .unknown(subtype) = articulation.kind {
            combine(7)
            combine(subtype)
        } else if let index = ChordArticulation.Kind.modeled.firstIndex(of: articulation.kind) {
            combine(index < 7 ? index : index + 1)
        }
        guard let anchor = articulation.anchor else {
            combine(-1)
            return
        }
        switch anchor {
        case .above: combine(0)
        case .below: combine(1)
        }
    }

    /// `nil` sentinel matches `combine(_ accidental:)`: `Tremolo.Subtype`'s raw values are `1...4`, never `-1`.
    mutating func combine(_ tremolo: Tremolo?) {
        guard let tremolo else {
            combine(-1)
            return
        }
        combine(Int(tremolo.subtype.rawValue))
        switch tremolo.span {
        case .single: combine(0)
        case .between: combine(1)
        }
        combine(tremolo.strokeStyle.rawValue)
    }

    /// Covers the chord line's identity and shape (`kind`, the straight/wavy/plays flags, its extent, and which
    /// note it anchors to) but not `path` (hand-drawn Bezier control points) or `elementProperties` — hand-drawn
    /// curve geometry and visibility/color are display-only, in the same spirit as the exclusions this file's doc
    /// comment lists; no edit command in this package sets either.
    mutating func combine(_ chordLine: ChordLine) {
        switch chordLine.kind {
        case .fall: combine(0)
        case .doit: combine(1)
        case .plop: combine(2)
        case .scoop: combine(3)
        }
        combine(chordLine.isStraight)
        combine(chordLine.isWavy)
        combine(chordLine.plays)
        combine(chordLine.lengthX)
        combine(chordLine.lengthY)
        combine(chordLine.noteIndex ?? -1)
    }

    mutating func combine(_ chord: Chord) {
        combine(chord.duration)
        combine(chord.notes.count)
        for note in chord.notes {
            combine(note)
        }
        combine(chord.arpeggio)
        combine(chord.lyrics.count)
        for lyric in chord.lyrics {
            combine(lyric)
        }
        for (verse, reading) in chord.heldReadings.sorted(by: { $0.key < $1.key }) {
            combine(146)
            combine(verse)
            combine(reading)
        }
        combine(chord.graceNotesBefore.count)
        for graceChord in chord.graceNotesBefore {
            combine(graceChord)
        }
        combine(chord.graceNotesAfter.count)
        for graceChord in chord.graceNotesAfter {
            combine(graceChord)
        }
        combine(chord.articulations.count)
        for articulation in chord.articulations {
            combine(articulation)
        }
        combineOccupied(chord.ornaments, tag: 33)
        combineOccupied(chord.bracket, tag: 43)
        combine(chord.tremolo)
        combine(chord.chordLines.count)
        for chordLine in chord.chordLines {
            combine(chordLine)
        }
        combine(chord.stemVisible)
        combine(chord.beamVisible)
        combineOccupied(chord.stemDirection, tag: 120)
        combineOccupied(chord.beamStemDirection, tag: 121)
        // By occupants too: a chord written as long as it lasts — every chord but a two-note tremolo's — feeds nothing.
        if chord.isWrittenDoubled { combine(122) }
        combineOccupied(chord.spanners, tag: 32)
        combineOccupied(chord.elementProperties, visibleTag: 29, colorTag: 30, placementTag: 68)
    }

    /// Unlike `combine(_ element: VoiceElement)`'s marker cases, every case here is fed the fields that give the
    /// element its musical identity, not a tag alone. Re-barring MOVES these elements between columns rather than
    /// rewriting them, and a tag alone cannot tell two same-kind elements that swapped bars apart from two that
    /// stayed put — the position and measure index `combineSystemLane` feeds would be identical either way.
    ///
    /// What stays out is the display trivia hanging off each one (`offsetX` / `offsetY`,
    /// `RehearsalMark.frame`, `InstrumentChange.isUserInitialized`), in the same spirit as this file's other
    /// exclusions. Font properties stay out except on StaffText, RehearsalMark and Tempo, whose five fields
    /// SetTextFont / SetTempoFont write and which are now included by occupants.
    ///
    /// `elementProperties` was on that list until `SetTextVisible` (intent 75) started writing it on a rehearsal
    /// mark and on a staff / system text. Those two cases now feed it BY OCCUPANTS, so a lane whose marks are all
    /// visible and uncolored feeds the bytes it always did. A tempo feeds its color the same way (tag 105) since
    /// `SetElementColor.Target.tempo` writes it; the other two cases still feed none, because nothing writes theirs.
    mutating func combine(_ element: SystemElement) {
        switch element {
        case let .tempo(tempo):
            combine(0)
            combine(tempo.beatsPerSecond)
            combine(tempo.beatNote)
            combine(tempo.beatDots)
            combineOccupiedColor(tempo.elementProperties.color, tag: 105)
            combineOccupied(tempo.properties, firstTag: 106)
            combineOccupiedTempoText(tempo)
        case let .rehearsalMark(mark):
            combine(1)
            combine(mark.text)
            combineOccupied(mark.elementProperties, visibleTag: 63, colorTag: 64, placementTag: 81)
            combineOccupied(mark.properties, firstTag: 90)
        case let .staffText(text):
            combine(2)
            combine(text.text)
            combine(text.isSystemText)
            combineOccupied(text.elementProperties, visibleTag: 65, colorTag: 66, placementTag: 82)
            combineOccupied(text.properties, firstTag: 95)
        case let .swing(swing):
            combine(3)
            combine(swing.text)
            combine(swing.unit.rawValue)
            combine(swing.ratio)
            combine(swing.isSystemText)
        case let .instrumentChange(change):
            combine(4)
            combine(change.text)
            combine(change.instrument?.id)
        }
    }
}
