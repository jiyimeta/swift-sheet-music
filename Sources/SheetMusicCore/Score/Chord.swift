import SheetMusicFoundation

/// A simultaneously-sounding group of notes with a shared duration.
/// C++: `mu::engraving::Chord` (subset).
public struct Chord: Sendable, Equatable {
    public var duration: NoteDuration
    /// Notes belonging to this chord. The pitch-uniqueness
    /// invariant lives in `ChordNotes` itself: assignments,
    /// appends, and in-place mutations all dedupe by `Note.pitch`.
    public var notes: ChordNotes
    /// Optional arpeggio that spreads the chord's notes in time.
    public var arpeggio: Arpeggio?
    /// Optional vertical bracket attached directly to this chord. MuseScore
    /// models it as an `Arpeggio` subclass, but writes distinct
    /// `<ChordBracket>` bracket-specific properties and no subtype.
    public var bracket: ChordBracket?
    /// Lyrics syllable(s) attached to this chord, one per verse line.
    /// Most scores use a single verse (index 0). C++: `mu::engraving::Lyrics`.
    public var lyrics: [Lyric]
    /// How this chord is pronounced in a verse it has no syllable of its own in, by verse: a note a syllable is
    /// held over, where the word goes on changing (the second note of "boy"). A verse's syllable, once written,
    /// carries `Lyric.reading` instead. Nothing is engraved for it. Written as `<heldReading>`, an element of this
    /// package that MuseScore skips.
    public var heldReadings: [Int: String] = [:]
    /// Grace notes that play *before* this chord. Stored in mscx
    /// (left-to-right) order. They don't consume voice time —
    /// `MidiRenderer+Grace` steals from this chord's head or the
    /// previous chord's tail to fit them in.
    public var graceNotesBefore: IdentifiedArray<GraceChord>
    /// Grace notes that play *after* this chord. Same conventions
    /// as `graceNotesBefore`; their playback time is stolen from
    /// the tail of this chord.
    public var graceNotesAfter: IdentifiedArray<GraceChord>
    /// Chord-level articulations (staccato / staccatissimo / tenuto and
    /// round-trip-preserved unknowns). C++: `Chord::_articulations`.
    public var articulations: [ChordArticulation]
    /// Trills, turns, and mordents attached to this chord. MuseScore 4 writes
    /// these as `<Ornament>`, a sibling of `<Articulation>` that it split off
    /// to carry the auxiliary-note intervals; MuseScore 3 wrote the same
    /// symbols as plain `<Articulation>` elements, and those still decode into
    /// `articulations` as `.unknown`. C++: `Chord::_articulations` holds both,
    /// discriminated by `EngravingItem::isOrnament()`.
    public var ornaments: [ChordOrnament]
    /// Tremolo notation attached to this chord. For two-note tremolo
    /// (`.between`), this value is held by the *start* chord of the
    /// pair; the follower is identified by adjacency in the voice's
    /// element list.
    public var tremolo: Tremolo?
    /// Jazz/brass inflection lines (fall / doit / plop / scoop) hanging
    /// off this chord. A chord may carry several — e.g. a scoop into
    /// the note and a fall out of it. C++: `Chord::_chordLines`.
    public var chordLines: [ChordLine]
    /// Spanners anchored on this chord/rest — the begin side of
    /// `<Spanner>` children MuseScore nests inside `<Chord>`/`<Rest>`
    /// (slurs foremost; `TWrite::writeProperties(const ChordRest*, …)`
    /// writes spanner start markers there). The end side is not stored:
    /// the encoder recomputes it from the begin offsets. v1 consumers
    /// handle `.slur`; other kinds, if placed here programmatically,
    /// encode through the same machinery. (Decoding does *not* fill them:
    /// a non-slur chord-level `<Spanner>` warns and is dropped.)
    /// C++: `Spanner` anchored `Anchor::SEGMENT`/chord-rest.
    public var spanners: [Spanner]
    /// Base element properties shared with every engravable element.
    /// Carries `<visible>` and `<color>`; see `ElementProperties`.
    public var elementProperties: ElementProperties
    /// MuseScore `<visible>0</visible>` flag. Sugar over
    /// `elementProperties.visible`. Playback / MIDI is unaffected.
    /// Also covers rests (a rest is a `Chord` with `notes: []`).
    public var visible: Bool {
        get { elementProperties.visible }
        set { elementProperties.visible = newValue }
    }

    /// Visibility of this chord's stem, independent of note visibility.
    /// MuseScore `<Stem><visible>0</visible></Stem>` inside `<Chord>`.
    /// Default `true`. When false, the stem (and flag) glyphs are
    /// suppressed; the noteheads are NOT affected and continue to be
    /// governed by per-note `Note.visible` / `Chord.visible`.
    public var stemVisible: Bool

    /// Visibility of the beam of the group this chord *leads*.
    /// MuseScore `<Beam><visible>0</visible></Beam>`, which appears as a
    /// SIBLING of `<Chord>` in the voice stream, immediately before the
    /// group it applies to.
    ///
    /// The flag lives on the leading chord because that is where
    /// MuseScore puts it: its reader attaches the `<Beam>` object it
    /// just read to the FIRST following ChordRest and then clears the
    /// pending reference (`rw/read410/measureread.cpp:263` —
    /// `startingBeam->add(chord); startingBeam = nullptr;`). The beam
    /// then owns the whole group, so one flag governs every member.
    ///
    /// Because the flag belongs to the group rather than to this chord, a consumer reading it off an arbitrary
    /// member gets a value that governs nothing. `SetBeamVisible.current(at:in:)` resolves the group's leader and
    /// returns the flag that does govern — use it rather than this property whenever the chord in hand is not
    /// known to be the leader.
    ///
    /// Default `true`. When false the beam BARS are not drawn; the
    /// chords are still beamed logically, so no flag glyphs appear
    /// either. Independent of `stemVisible` and of note visibility —
    /// MuseScore never derives a beam's visibility from its chords.
    /// The `<Beam>` element's custom beam fragments are not modelled; its `<StemDirection>` is `beamStemDirection`.
    public var beamVisible: Bool
    /// The direction this chord's stem is set to, nil to leave it to the layout. MuseScore `<StemDirection>` inside
    /// `<Chord>`; MusicXML `<stem>` on a note no beam holds. It wins over every automatic rule, the voice's side
    /// included, but not over a beam — a beamed chord's stem is its beam's (`ChordLayout::computeUp`).
    public var stemDirection: StemDirectionOverride?
    /// The direction set on the beam this chord leads, nil to leave it to the layout — MuseScore's
    /// `<Beam><StemDirection>`, a sibling of the chord in the voice stream that belongs to the beam the chord starts,
    /// which is why it lives here as `beamVisible` does; MusicXML's `<stem>` on the note that begins a `<beam>`. It
    /// wins over every rule for the beam's direction (`BeamLayout::layout1`).
    public var beamStemDirection: StemDirectionOverride?
    /// The chord is written twice as long as it lasts — a two-note tremolo's chord, which MuseScore writes so: adding
    /// the tremolo doubles each chord's written type and keeps its length (`Chord::setTremoloTwoChord`), and a file
    /// says it with a `<durationType>` twice its `<duration>`. `duration` stays the time the chord takes; the value it
    /// is drawn as is `drawnDuration`.
    public var isWrittenDoubled = false
    /// How this chord or rest joins the beam around it — MuseScore `<BeamMode>`. `auto` (the default) leaves it to
    /// the meter; a rest at `auto` is never beamed, as in MuseScore (`Groups::actualBeamMode`), while a rest at `begin`
    /// / `mid` / `end` is beamed over. Honored by `BeamGrouping.groups`.
    public var beamMode: BeamMode = .auto
    /// How many staves of its part this chord or rest is drawn away from its own — MuseScore `<staffMove>` (MuseScore 2
    /// `<move>`): +1 the staff below (a piano's right hand reaching into the left hand's staff), −1 the staff above, 0
    /// (the default) its own (`ChordRest::m_staffMove`, `dom/chordrest.h:93-96`). The chord still belongs to its own
    /// staff — its address, voice, playback and lyrics stay there — and is only drawn on the other one, under that
    /// staff's clef. A file may hold a value the score cannot honor (no such staff in the part, a hidden or unpitched
    /// one); the value is kept as written and the layout reads it through `Part.effectiveStaffMove(_:fromStaff:)`,
    /// which draws such a chord on its own staff, as MuseScore does (`ChordRest::checkStaffMoveValidity`).
    public var staffMove = 0
    /// Source XML children this model does not represent.
    public var preservedMarkup: [PreservedXML] = []

    public init(
        duration: NoteDuration,
        notes: ChordNotes,
        arpeggio: Arpeggio? = nil,
        bracket: ChordBracket? = nil,
        lyrics: [Lyric] = [],
        graceNotesBefore: [GraceChord] = [],
        graceNotesAfter: [GraceChord] = [],
        articulations: [ChordArticulation] = [],
        ornaments: [ChordOrnament] = [],
        tremolo: Tremolo? = nil,
        chordLines: [ChordLine] = [],
        spanners: [Spanner] = [],
        visible: Bool = true,
        stemVisible: Bool = true,
        beamVisible: Bool = true,
        stemDirection: StemDirectionOverride? = nil,
        beamStemDirection: StemDirectionOverride? = nil,
        preservedMarkup: [PreservedXML] = [],
    ) {
        self.duration = duration
        self.notes = notes
        self.arpeggio = arpeggio
        self.bracket = bracket
        self.lyrics = lyrics
        self.graceNotesBefore = IdentifiedArray(graceNotesBefore)
        self.graceNotesAfter = IdentifiedArray(graceNotesAfter)
        self.articulations = articulations
        self.ornaments = ornaments
        self.tremolo = tremolo
        self.chordLines = chordLines
        self.spanners = spanners
        self.stemVisible = stemVisible
        self.beamVisible = beamVisible
        self.stemDirection = stemDirection
        self.beamStemDirection = beamStemDirection
        self.preservedMarkup = preservedMarkup
        elementProperties = ElementProperties(visible: visible)
    }
}
