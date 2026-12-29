# Edit-command coverage

Inventory of MuseScore-style score-editing operations against this
package's `Score` data model. Use it to plan further edit-command
work without re-deriving the universe each time.

The model lives in `Sources/SheetMusicCore/Score/`. The active
edit-command implementations live in
`Sources/SheetMusicCore/Editing/`.

---

## Policy: implement composables as named commands too

Many edit operations can in principle be expressed as a Composite
of one or two `ReplaceVoiceElement` calls plus some inline data
mutation by the caller. That's "composable" — no new
domain-specific algorithm is required.

**We still implement those as named `EditCommand` values, marked
in DocC as sugar.** The named-command form earns its keep on three
axes:

1. **Intent** — `SetTie(from:to:...)` reads as a music-theory
   operation; the equivalent Composite of two ReplaceVoiceElement
   constructions reads as plumbing.
2. **Centralised validation** — even when the validation is
   minimal (e.g. "noteIndex in range"), having one place that
   owns it avoids drift across consumers.
3. **Future re-use** — additional consumers (CLI, tests, plugins,
   future editors) get the same named operation for free.

The DocC convention used to mark a sugar command:

```swift
/// > Note: This command is sugar over
/// > `ReplaceVoiceElement` (× N) + `CompositeEditCommand`. It
/// > exists to give the operation a domain-meaningful name and
/// > to centralise the small bit of validation it performs;
/// > callers can equally well construct the equivalent
/// > Composite directly.
```

When a command's body is purely a Composite over primitives,
include this note. When it has a non-trivial algorithm
(`SetChordDuration`, `PasteVoiceElement{,s}`, `CompositeEditCommand`,
`ReplaceVoiceElement{,s}`), no note is needed — those carry their
own substantive logic.

---

## A. Implemented

| Command | Trigger in macOS example | Sugar? |
| --- | --- | --- |
| `InputNote` | note-input letter keys (writes a note into a rest) | — |
| `SetNotePitch` | ↑ / ↓ (±1 semitone) | — |
| `SetAccidental` | toolbar (♭♭ ♭ ♮ ♯ 𝄪 + clear) | sugar |
| `AddNoteToChord` | Shift+letter | sugar |
| `RemoveNoteFromChord` | Shift+Backspace | sugar |
| `DeleteVoiceElement` | Backspace / forward Delete | sugar |
| `SetTie` | `+` | sugar |
| `SetLyrics` | ⌘L (inline TextField) | sugar |
| `SetLyric` | not in the example — driven by `LyricInputPlanner` | sugar |
| `SetChordDuration` | 1..7 (chord selected) | — |
| `SetRestDuration` | 1..7 (rest selected) | — |
| `ReplaceVoiceElement` | primitive (used by note-input letter keys) | primitive |
| `ReplaceVoiceElements` | primitive | primitive |
| `PasteVoiceElement` | ⌘V (single element, rebalanced within the measure) | — |
| `PasteVoiceElements` | ⌘V (range, multi-element, tuplet-aware, within one measure) | — |
| `DuplicateRange` | `R` (repeat selection: copies the range to just after itself; appends bars when the copy runs past the end of the score; carries the range's own clefs, breaths, slurs and lines and its staff annotations — dynamics, fermatas, chord symbols, expression, sticking, capos, string tunings, figured bass, symbols and fret diagrams. Landing, it clears the destination's staff annotations under it, except a clef, breath or chord symbol at the same tick: a copied one supersedes, a copied one arrived replaces the destination one. The rules MuseScore's own paste applies) | — |
| `PasteRange` | ⌘V (a copied range: writes a clipboard payload's material — a small, self-contained `Score` of its own, so it may have come from another score or another window — into the destination through `DuplicateRange`'s own write pass, so every rule a duplicate obeys a paste obeys too) | sugar |
| `InsertMeasure` | menu command (structural) | — |
| `DeleteMeasure` | menu command (structural) | — |
| `CreateTuplet` | ⌘+digit on a non-tuplet element | — |
| `RemoveTuplet` | ⌘+digit on an existing tuplet member | — |
| `AddPart` | not in the example — driven by a host app's instruments sheet | — |
| `RemovePart` | not in the example — driven by a host app's instruments sheet | — |
| `MovePart` | not in the example — driven by a host app's instruments sheet | — |
| `SetKeySignature` | not in the example — driven by a host app's signature sheet | — |
| `RemoveKeySignature` | not in the example — driven by a host app's signature sheet | — |
| `SetTimeSignature` | not in the example — driven by a host app's signature sheet; carries the `TimeSignatureSymbol` (C / ¢ / the two cut signs) alongside the meter | — |
| `RemoveTimeSignature` | not in the example — driven by a host app's signature sheet | — |
| `SetStaffDefaultClef` | not in the example — driven by a host app's clef picker | — |
| `SetRehearsalMark` | menu command (system lane) — set / rename a bar's mark | — |
| `RemoveRehearsalMark` | menu command (system lane) — clear a bar's mark | — |
| `CreateVoice` | not in the example — the drum pad, writing into a voice the bar lacks | — |
| `SplitRest` | not in the example — the drum pad's column caret, landing inside a rest | — |
| `SetNoteHead` | not in the example — the drum pad, writing a cross-head hi-hat | sugar |
| `SetDrumsetEntry` | not in the example — the drum pad, repairing a kit that never named this drum | — |
| `SetPartNames` | not in the example — driven by a host app's instruments sheet | — |
| `SetLayoutBreak` | not in the example — host command registry | — |
| `SetBarLine` | not in the example — host command registry | sugar |
| `SetRepeatBarLines` | not in the example — host command registry | — |
| `SetMeasureRepeat` | not in the example — host command registry | — |
| `MoveToVoice` | not in the example — host command registry | sugar |
| `TransposeRange` | not in the example — host command registry | sugar |
| `TransposeScore` | not in the example — host command registry (a change of KEY over the whole score: the key signatures move with the notes, every declaring bar and bar 1 included, and the notes are spelled in the key they land in. Refused entire when a note would leave MIDI 0…127 — the opposite call from `TransposeRange`, which leaves such a note where the user can see it) | sugar |
| `AddIntervalToSelection` | not in the example — host command registry | sugar |
| `DeleteRange` | not in the example — host command registry | sugar |
| `SetAccidentalsInRange` | not in the example — host command registry | sugar |
| `SetDurationInRange` | not in the example — host command registry | sugar |
| `RespellRange` | not in the example — host command registry | sugar |
| `SetClef` | not in the example — host command registry | sugar |
| `RemoveClef` | not in the example — host command registry | sugar |
| `SetTempo` | not in the example — host command registry | — |
| `SetTempoFont` | not in the example — a host's text inspector (a tempo marking's face / size / style, by `SetTempo`'s anchor) | — |
| `SetStaffText` | not in the example — host command registry | — |
| `SetDynamic` | not in the example — host command registry | sugar |
| `SetFermata` | not in the example — host command registry | sugar |
| `SetBreath` | not in the example — host command registry | sugar |
| `SetJumps` | not in the example — host command registry | — |
| `SetMarkers` | not in the example — host command registry | — |
| `SetArticulation` | not in the example — host command registry | sugar |
| `SetOrnament` | not in the example — host command registry (one ornament kind on or off a chord; a write keeps an ornament of the kind that is already there, a clear takes every one of the kind; `EditIntent.setOrnament`, wire index 97) | sugar |
| `SetGraceNotes` | not in the example — host command registry | sugar |
| `SetTremolo` | not in the example — host command registry | sugar |
| `SetArpeggio` | not in the example — host command registry | sugar |
| `SetGlissando` | not in the example — host command registry | sugar |
| `SetDots` | not in the example — host command registry | sugar |
| `SetDotsInRange` | not in the example — host command registry (each element keeps its own base, so a quarter and an eighth dot to 3/8 and 3/16; a length with no dotted spelling is skipped rather than refused) | sugar |
| `FormatRhythms` | not in the example — host command registry (a range, one bar or the whole score; re-spells ties, dots and rests by the meter, never dropping a slur, lyric melisma, grace note or any other marking — a span that cannot be rewritten safely is left as written; tuplets untouched) | — |
| `RetimeRun` | not in the example — folino's pattern edit (gives a run of chords and rests in one bar and one voice a new length each, in place: a dotted eighth and a sixteenth become two eighths with their pitches, lyrics, ties and articulations, the marks between them stay before the chord they preceded, the voice's slurs, lines and melismas reaching into the run are restated to end on the same elements, and a staff text on a member's onset moves with it unless another voice of the staff starts an element there. The new total must equal the old — nothing is filled in or swallowed, which is what sets it apart from `SetDurationInRange`) | sugar |
| `RevoiceDrumStaff` | the macOS example's toolbar "Drum Voices" menu (`ContentViewMac.swift`) and a host's drum voice conversion (re-voices a drum staff by pitch: one voice, or hands and feet; a bar it cannot convert without changing the sound is left as written) | — |
| `SetChordLine` | not in the example — host command registry | sugar |
| `SetNoteParentheses` | not in the example — host command registry | sugar |
| `SetElementVisible` | not in the example — host command registry | sugar |
| `SetNoteVisible` | not in the example — host command registry | sugar |
| `SetStemVisible` | not in the example — host command registry | sugar |
| `SetStemDirection` | not in the example — host command registry (MuseScore's Stem direction, and the explicit value a Flip writes: an unbeamed chord's own, a beam's — the leader's `beamStemDirection` and every member's own, as `Beam::setDirection` writes them, clearing a beam direction left on another member, and nothing at all when the beam already holds the value — or both chords' own in a two-note tremolo pair, as `TremoloTwoChord::setDirection` writes them; a beam across two staves is refused; `EditIntent.setStemDirection`, wire index 98) | sugar |
| `SetBeamVisible` | not in the example — host command registry | sugar |
| `SetSlur` | not in the example — host command registry | sugar |
| `SetHairpin` | not in the example — host command registry | sugar |
| `SetPedal` | not in the example — host command registry | sugar |
| `SetVolta` | not in the example — host command registry | sugar |
| `SetOttava` | not in the example — host command registry | sugar |
| `SetTextLine` | not in the example — host command registry | sugar |
| `SetTrill` | not in the example — host command registry | sugar |
| `SetVibrato` | not in the example — host command registry | sugar |
| `SetPalmMute` | not in the example — host command registry | sugar |
| `SetLetRing` | not in the example — host command registry | sugar |
| `SetGradualTempoChange` | not in the example — host command registry (a rit. / accel. line carrying the palette's abbreviation; `EditIntent.setGradualTempoChange`, wire index 96) | sugar |
| `RemoveSpanner` — unchanged: removes every matching slur in the chord's spanners list, not one ordinal; other kinds remove their standalone slot | not in the example — host command registry | sugar |
| `SetChordSymbol` | not in the example — host command registry | sugar |
| `SetTextVisible` | not in the example — a host's properties panel, on a selected text | partly sugar |
| `RemoveTie(start:end:)` — clears only a non-nil matching start-forward/end-back pair, preserving other links; absent, half-present or mismatched links are refused as `noTieBetween` | Backspace / forward Delete on a selected tie | validated sugar over `SetTie` |
| `RemoveSlur(_:)` — removes one chord/rest slur by slur-only ordinal (hidden entries included), or one standalone voice slot; does not remove sibling slurs | Backspace / forward Delete on a selected slur | sugar over `ReplaceVoiceElement` / `ReplaceVoiceElements` |
| `RemoveJump(staff:measureIndex:index:)` — removes one entry from that staff's jumps list; other staves' duplicate copies remain | Backspace / forward Delete on a selected jump | staff-scoped read–replace–write sugar |
| `RemoveMarker(staff:measureIndex:index:)` — removes one entry from that staff's markers list; other staves' duplicate copies remain | Backspace / forward Delete on a selected marker | staff-scoped read–replace–write sugar |
| `ScoreElementID.removalCommand` — resolves tie, slur, jump, marker, glissando and ornament identities (a glissando resolves to `SetGlissando(at: start, glissando: nil)`, the command that also edits it, and an ornament to `SetOrnament(at: anchor, kind: kind, present: false)`); returns nil for the previous twelve visual kinds, including legacy `.spanner` identities | selected-element Delete dispatch | factory, not an `EditCommand` |
| `CompositeEditCommand` | infrastructure for atomic multi-step edits | infrastructure |

Undo / redo is delivered by `ScoreEditor` (one inverse per applied
command).

The four individual removal commands have no `EditIntent` or edit-command
wire cases yet. A glissando is the exception the resolver already crosses:
its removal is `SetGlissando`, which relays as `.setGlissando(at:glissando:)`
like any other glissando edit. The current Android/Web editing paths do not select engraved
elements: `LayoutDocument+Editing.swift` drops their hit targets and the
wasm `EditEntry+Geometry.swift` DTO drops `.element`. Identity wire support
does not make those hosts selectable. The Core commands and resolver are
available directly; the resolver takes no score and leaves stale-address
validation to `apply`.

Every accepted removal's inverse restores the prior values: matching tie
links exactly as they were, a chord/rest slur at its original
raw list index, a standalone slur with the voice's tuplet ranges, and a
navigation list on the same owning staff. `SetJumps` / `SetMarkers` remain
canonical-staff setters and are not used to remove another staff's entry.
`affectedLocation` is the tie's start slot, the slur's anchor, or the supplied
navigation staff/measure at voice 0 and element 0, respectively.
Identities are positional: removing an earlier list entry or voice slot
renumbers later entries, so a host must drop or re-derive its held selection.
The Mac example keeps layout-space selection for tint, re-addresses only
element Delete through `engineCursorForFilteredTap`, and clears the selection
after a successful removal.

Every command from `SetLayoutBreak` through `SetChordSymbol` is also an
`EditIntent` case (wire indices 30–73, `EditIntentCodec.swift`'s case
list) and a step of the frozen parity replay chain (`ReplayChain.parity`).
`CompositeEditCommand`, listed last as infrastructure, is not: it
predates the project and keeps its own earlier wire index.

`SetTextVisible` is intent **75**, and its chain is `ReplayChain.lyrics`
(steps 7–15) rather than `parity`, which is frozen. Intent **74**
(`setLyricSyllables`, steps 1–6 of the same chain) has no command of its
own — it carries a list of `SetLyric` writes so one keystroke is one undo
step — which is why it appears nowhere in the table above.

`SetOrnament` is intent **97**, and its chain is `ReplayChain.ornaments`;
4.47.0 carried it, so the index is final.

`SetStemDirection` is intent **98**, and its chain is
`ReplayChain.stemDirection`.

`SetTextVisible` is marked *partly* sugar because only one of its four
arms is: a chord symbol is a `VoiceElement`, so that arm delegates to
`SetElementVisible`, and what the command adds there is the address —
`ScoreTextID.harmony(anchor:)` names the chord the symbol sits on, not the
symbol's own slot. The lyric, staff-text and rehearsal-mark arms write
model fields no other command reaches.

---

## B. To-do checklist

The edit-command parity project
(`docs/superpowers/specs/2026-09-02-edit-command-parity-design.md`,
intents 30–73) emptied this section: every operation the `Score` model
could express had a named command in §A. It re-opened when engraved text
became selectable (spec 2026-09-07) and the properties a host wants for a
selected text turned out to be a different set from the ones a note has.
`SetTextVisible` (75) closed the first of them. **The remaining four
closed on 2026-09-10** (spec `2026-09-10-selection-and-editing-design.md`):
`SetElementColor` (76), `SetElementPlacement` (77), `SetTextFont` (78)
and `SetLyricVerse` (79). §B is empty again.

Each of the four carried a surprise, and they are recorded here because
the next person will otherwise re-derive them:

| Command | What the row above got wrong |
| --- | --- |
| `SetElementColor` (76) | The row said the field sits on the four text kinds. It is also on `Note` and `Chord` — but **`Chord.elementProperties.color` reaches nothing**: the layout takes a chord's colour from its notes. Five carriers, not six, and the exclusion is named in the command's doc comment so nobody completes the set later. |
| `SetElementPlacement` (77) | Lyric、StaffText / SystemText、RehearsalMark、Harmonyはelement override → score style → kind defaultの順でsideを解決し、実staff edgeからbaselineを配置します。offset後もsideを維持してautoplaceし、`autoplace=false` は固定位置のobstacleとして扱います。Lyricのhyphen / melisma / system continuationはsideとverseでrowを共有します。Note / Chordのgeneric placementは保存・編集できますが、pitchやstem directionを変更せず描画上inertです。 |
| `SetTextFont` (78) | The row said "`TextProperties` on all four". True of storage, false of use: only Harmony resolves it, and only `face`, `size` and bold/italic from `style` — not underline, strike, `frameType` or `framePadding`. And **none of the four was hashed** by `stableFingerprint`, so the fingerprint work had to grow before the command could exist. *(Since closed: lyric, staff/system text and rehearsal mark now measure and draw `face`, `size` and bold/italic too, and a rehearsal mark its `frameType` while its own `frame` is the default rectangle. The tempo marking takes the same patch through `SetTempoFont` (89) and its color through `SetElementColor.Target.tempo`.)* |
| `SetLyricVerse` (79) | The row said `SetLyric` owns the repair invariant. It does not — repair lives in `LyricInputPlanner` and is driven by the terminator the user typed. A verse move has no terminator, so **neighbours are deliberately not repaired**, and a hyphen or melisma the syllable participated in can be left pointing at a row it no longer occupies. An occupied destination is refused rather than swapped. |

The shape common to all four: the row described what the model
**stores**, and the work turned on what the system **does** with it.
Those are different questions and only the second needs a function body.

Apart from those, new commands start with a gap from §C, or with a new
feature altogether; either way they open a new wire chain rather than
extending the frozen parity one (`ReplayChain`).

The properties-inspector project
(`.superpowers/sdd/2026-09-12-properties-inspector-write-surface/`)
reopened §B a third time — extending `ReplayChain.properties`, the same
non-frozen chain 76–79 opened, rather than starting a fourth — with four
more commands: `SetNoteSmall` (80), `SetNotePlay` (81), `SetTextOffset`
(82) and `SetTextAutoplace` (83). Same convention:

| Command | What the row above got wrong |
| --- | --- |
| `SetNoteSmall` (80) | Closes the §C row this replaced (now deleted): it claimed neither `Chord` nor `Note` carried a scale or cue flag. False — `Note.isSmall` already round-tripped through MSCX decode and drove the layout's `chordMag` (a chord draws small when any of its notes is); only the encoder had no arm for `<small>`, so a cue note loaded correctly and was silently dropped on save. That gap is fixed alongside this command. Deliberately per-note with no whole-chord form: MuseScore's chord-wide `<small>` is normalized onto the notes at decode, so `Chord` carries no field of its own — a host wanting the chord-wide checkbox composes one command per note. |
| `SetNotePlay` (81) | The mirror image of `SetNoteVisible`: `Note.play` governs MIDI output only (`MidiRenderer+*`, including its tremolo / glissando / bend realizations) and leaves the notehead drawn. Hiding a note does not silence it and muting it does not hide it — neither command derives the other. |
| `SetTextOffset` (82) / `SetTextAutoplace` (83) | Both take a `ScoreTextID` — lyric, staff/system text, harmony, rehearsal mark — not a note, chord or spanner, because those four kinds are the only carriers whose `offset` and `autoplace` the layout reads. `offset` is read in one place, `LayoutEngine.placedTextOrigin`, whose callers cover exactly those four kinds across five call sites: the fifth places the text-entry cursor from the same authored offset, one more reader of the same four kinds rather than a fifth kind. `autoplace` is read at four `TextPlacementMetadata(autoplace:)` sites in `LayoutEngine+Placement.swift`, one per kind, plus two more construction sites for the lyric kind's own continuation rows (`LayoutEngine+Lyrics.swift`, `LayoutEngine+LyricHyphenSpans.swift`) — more sites, still the same four kinds, not a repo-wide claim of "nowhere else". `ElementProperties` carries both fields on every engravable — a note, a chord, a dynamic and a spanner all store and round-trip them — but there they are storing-but-inert, the same pattern `SetElementColor` (76) already found for `Chord.elementProperties.color`. |

`SetTextPlacementStyle` (intent index 99) is the score-wide counterpart of `SetTextOffset`: it writes the Style's default position for one text role on one side (`style.textPlacement[role].positionAbove` / `positionBelow`, nil clearing it), which every text of that role without an offset of its own reads. It addresses no element, so it has nothing to refuse; its `affectedLocation` is the first slot of bar 0, where a rehearsal mark is anchored. On the wire the role is its raw string, the side one byte (0 above, 1 below), and the position a presence flag plus two doubles (zero placeholders when absent). Its chain is `ReplayChain.textPlacementStyle`. Since 4.48.0 `Score.stableFingerprint` walks the positions this command writes, by occupants (tag 141 above, 142 below, each with the role's raw value and both coordinates, in `TextPlacementRole` order; a non-finite position, which no save writes, feeds nothing), so a mirror that missed a Style write disagrees. The role's placement and every other Style field stay out of the hash, and so does the per-text `offset` `SetTextOffset` writes: a "Set as score default" that writes the Style and clears the text's offset is seen only by its Style half. The chain's chord-visibility writes, from before the walk covered the Style, stay as they were recorded.

`SetPartTransposition` (intent index 100) changes a part's `Instrument.transposeDiatonic` / `transposeChromatic` and nothing else: the score stores concert pitch, so the sound stays and only what the part's player reads moves. The planner refuses a part with no pitch to transpose (`Part.isTransposable`) and a pair outside ±48 semitones or ±29 steps, and plans nothing when the part already holds the pair; `Instrument.diatonicSteps(forChromatic:)` supplies the steps that pair with a semitone count. On the wire the part index, the diatonic steps and the semitones are three zig-zag `i32` fields in tags 1 to 3. Its chain is `ReplayChain.partTransposition`. Since 4.49.0 `Score.stableFingerprint` walks a part's transposition (tag 143, by occupants: a part at (0, 0) feeds nothing), so each write of a new pair moves a fingerprint; the chain still hides a chord after its first write, which proves later steps apply on top of a changed score.

`SetMetaTag` (intent index 101) writes or removes one entry of `Score.metaTags`: a host's own whole-score setting, saved and synced with the music and drawn nowhere. It never touches the title frame; a credit goes through `SetScoreInfo`. `Score.stableFingerprint` does not walk `metaTags`, so a mirror that missed one of these writes still agrees.

`SetLyricGlottalStart` (intent index 102) sets `Lyric.glottalStart` on one syllable, for a voice that sings the score. Nothing is engraved for it; the fingerprint walks it by occupants (tag 144). Retyping a syllable keeps the flag and removing the syllable drops it.

`SetLyricReading` (intent index 103) sets `Lyric.reading` on one syllable: how it is pronounced where that differs from how it is written, in whatever spelling the host uses. Nothing is engraved for it; the fingerprint walks it by occupants (tag 145). It belongs to the text it was given for, so `SetLyric` with another text drops it, and with the same text keeps it. On a chord with no syllable in the verse it sets `Chord.heldReadings` instead (tag 146): how the note goes on under a syllable held from before. Writing a syllable there drops it.

---

## C. Still out of reach

Everything else this checklist used to list here — articulations,
grace notes, tremolo, note color / visibility, stem/beam mode,
layout breaks, chord symbols, spanners — already existed in
`Sources/SheetMusicCore/Score/` and rendered; it only lacked an edit
command. The edit-command parity project
(`docs/superpowers/specs/2026-09-02-edit-command-parity-design.md`)
gave each one an edit command, landed in seven groups: Structural
(intents 30–34), Range (35–40), Marks (41–49), Note / chord (50–57),
Visibility (58–61), Spanners (62–72) and Harmony (73). The macOS
score-text-entry project (spec 2026-09-07) added two more: lyric
keystrokes (74) and an engraved text's own visibility (75).

What is left below is the true remainder — the rows that need the
`Score` model to grow, plus the ones the parity groups recorded as
deliberately out of their v1 (each is a spec §3.4 amendment). Nothing
else is known to be missing:

| Feature | Why it is out of reach today |
| --- | --- |
| An ornament's intervals, accidentals, style, playback and side | `SetOrnament` (#97) writes and removes a kind; the rest of `ChordOrnament` round-trips through MSCX, is drawn and played, and no command writes it. |
| Stem direction of a cross-staff beam or a grace chord | `SetStemDirection` refuses a beam across two staves (`.crossStaffBeam`): MuseScore's Flip moves such a beam's split instead (`BEAM_CROSS_STAFF_MOVE`, `Score::cmdFlip`), a field the model does not carry. A grace chord keeps its `<StemDirection>` only as preserved markup, so nothing can write it. |
| Slash notation | no dedicated voice element represents it — a slash is neither a `Chord` nor a `Rest` in the model. |
| Figured bass | no dedicated annotation type carries it — the model has nothing analogous to `Harmony` for a figured-bass numeral. |
| Pedal line style | `Spanner` has no pedal-style payload — `SetPedal` (#64) writes `rawType = "Pedal"` only. |
| Chord-symbol transposition | `SetChordSymbol` (#73) writes `Harmony.name` and nils `rootTpc` / `bassTpc` (and nils them on a file-authored symbol it retypes), so a written symbol carries no transposable root. |
| Tempo text words ("Allegro") | `Tempo` has no text field; `SetTempo.Marking` is the metronome mark alone, and the encoder synthesizes the `<text>` from it. |
| A lane element at a tick no chord starts | tempo / staff text are addressed by the chord or rest they sit on (spec §2.3); a `<location>`-jogged file-authored lane element cannot be removed. |
| A clef MuseScore wrote at the end of a bar | outside any attachment run; `SetClef` on the next bar's first chord inserts a second clef instead of replacing it (`RemoveClef` removes it explicitly). |
| Dynamics on rests | `SetDynamic` requires a chord with notes; MuseScore allows a dynamic on a rest. |
| 4-bar measure-repeat anchor | `SetMeasureRepeat` writes the `%` into the group's first bar; MuseScore anchors it in bar `numMeasures / 2`. Playback searches the whole group, so only the file differs. |
| Cross-bar lengthening in a range | `SetDurationInRange` refuses a lengthening that crosses the bar line (`insufficientRoom`); no tied chain is spelled. |
| Ties on added-interval notes | `AddIntervalToSelection` adds notes without ties even where the source note is tied. |
| Arpeggio stretch, `userLen1`, wavy chord line | `Arpeggio.timeStretch` / `userLen1` and `ChordLine.isWavy` are on the model and round-trip, but the v1 wire keeps intents scalar and carries none of them; reachable only by building the command (or a `ReplaceVoiceElement`) directly. |
| A second chord line on one chord | `SetChordLine` writes one line per chord and drops a second one a file may legitimately carry. |

---

## History

The queue in §B was worked in this order: tuplets, measures and parts,
signatures, rehearsal marks, drum entry (M1–M6), then the parity
project's seven groups — structural, range, marks, note / chord,
visibility, spanners, harmony — one merge each, 2026-09-02 …
2026-09-03.

### What proved it, at the close (2026-09-03)

Stated as measurement, so a later reader can tell evidence from
intention:

- **Swift, the whole package:** 4100 tests in 698 suites pass. Two
  known issues are unrelated to editing and predate the project (a PDF
  text-glyph bbox case, and a hairpin MIDI velocity-ramp follow-up).
- **The parity replay chain is frozen** at 92 steps: `goldens.txt` is
  93 lines, `editReplay-parity/` holds 87 `step-*.bin` files (92 steps
  less the 5 undos), and 61 of the 93 recorded fingerprints are
  distinct against a floor of 57. It is never extended or re-recorded
  again; a new command opens a new chain.
- **Browser (WebAssembly):** 131 of 131 vitest tests pass across 12
  files, 0 skipped. `edit.test.ts` drives BOTH chains — the original
  and the 92-step parity one — through the wasm facade, asserting each
  step's acceptance as well as the fingerprint. **Build the wasm binary
  before trusting that suite**: with no binary in the tree the edit
  tests SKIP and the run is still green, which is a suite that verified
  nothing.
- **MSCX save idempotency:** every score of a 669-file external corpus
  that the reader accepts — 668 of them — encodes byte-identically on
  pass 1 and pass 2, 0 differing. (The 669th is a MuseScore 1.x file,
  outside this reader's stated scope.) A permanent version of this
  gate, always-on over the in-tree fixtures and opt-in over an external
  corpus, lands separately.
- **Not run, at the close:** the Kotlin `EditSessionReplayParityTest`. It
  is device-only instrumentation, and the chain had grown to 92 steps
  with 87 step assets that test had never consumed. Running it on a
  device was the one outstanding verification for this project.

### Run, 2026-09-04

It passes. `:SheetMusicAndroid:connectedDebugAndroidTest` on an API 35
arm64 emulator: 5 tests, 0 failures, both `replayMatchesHostGoldens`
methods among them — the original chain and the 92-step parity one, each
relayed step by step from Kotlin across JNI into a second,
separately-linked image of the engine, with equal fingerprints at every
step. That is the claim the whole Android editing design rests on, and it
now has a result rather than an intention.

The instrumented suite is also wired into CI (`.github/workflows/android-audio.yml`),
so it stays run rather than being re-discovered as unrun later.
