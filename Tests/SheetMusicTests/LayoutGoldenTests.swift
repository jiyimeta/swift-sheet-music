#if os(macOS)
    import CryptoKit
    import Foundation
    import SheetMusicCore
    @testable import SheetMusicLayout
    @testable import SheetMusicMSCX
    import Testing

    /// Golden digest of layout output across every committed fixture.
    /// Gated by `SM_LAYOUT_GOLDEN=1`.
    ///
    /// Always writes `.build/layout-golden.txt`, then verifies it two
    /// ways:
    ///
    /// * Against `.build/layout-golden-baseline.txt` when that file is
    ///   present — a full-text comparison, so a failure names the first
    ///   differing line. The baseline is gitignored; delete it to
    ///   re-record.
    /// * Against `expectedDigestSHA256` otherwise. That constant is
    ///   committed, so the gate is real for CI and for a contributor who
    ///   has never recorded a baseline (whole-branch review finding 4:
    ///   before this, a missing baseline made the whole suite silently
    ///   return after "recorded only", leaving the branch's headline
    ///   evidence unreproducible by anyone but its author). The failure
    ///   is less readable than the full-text diff, which is why the
    ///   baseline path is kept and preferred.
    ///
    /// Re-recording is therefore a TWO-step operation: delete the
    /// baseline, re-run to write it, and update `expectedDigestSHA256`
    /// from the hash this test prints.
    @Suite("LayoutGolden", .serialized, .enabled(
        if: ProcessInfo.processInfo.environment["SM_LAYOUT_GOLDEN"] == "1",
    ))
    struct LayoutGoldenTests {
        private let _installApple = TestSupport.installApple

        /// SHA-256 of the full digest text, committed so the gate can
        /// fire without a local `.build/layout-golden-baseline.txt`.
        /// Regenerate whenever the digest legitimately changes — the
        /// test prints the actual hash on mismatch.
        ///
        /// Re-recorded 2026-09-09 for the text-entry branch. The diff
        /// against main was READ before this was updated, not
        /// regenerated to make the gate pass: all 28 changed lines are
        /// `el` lines gaining the `anchor:` field that `0357c5be` added
        /// to staff text and harmonies. Every origin, width and advance
        /// is byte-identical, so no engraving moved.
        ///
        /// It was ALREADY stale before this branch: main (9b7fe860)
        /// hashes to 426372bf3096e388ee11ca885ec44752c308334e8e6adabe2c
        /// c82f125a58c0cd, not to the value that was committed here.
        /// Whatever moved on main was never re-recorded and nobody saw
        /// it, because this suite is `.enabled(if: SM_LAYOUT_GOLDEN)`
        /// and is therefore SKIPPED by every ordinary `swift test`. A
        /// gate nothing runs is a gate that rots; that is worth fixing
        /// separately from this constant.
        ///
        /// **Where that stale value came from, traced 2026-09-10.**
        /// `e7314362…` first appears at `3348a8a2`, a MERGE commit
        /// ("Merge remote-tracking branch 'origin/main' into
        /// feature/scratch-creation-m1", 2026-08-29). No non-merge
        /// commit in this history introduces it; the last value anyone
        /// recorded deliberately was `3cbdef0b…` at `d026b7d5`. So it
        /// entered as a conflict resolution that picked a side — and
        /// the content of this file is a MEASUREMENT, where neither
        /// side of a conflict is right and the only correct resolution
        /// is to re-run and record. `git log -S` does not find it,
        /// because history simplification skips merge commits; use
        /// `git log --all -- <path>` instead. That drift
        /// (`e7314362` -> `426372bf`) is still un-diagnosed and is an
        /// open item on main, needing the tree at `3348a8a2`.
        ///
        /// **Re-recorded 2026-09-10 for the `c270a2bb` merge.**
        /// `fcf4d078` ("measure the header's key column as ink") is
        /// NOT an ancestor of `44353d0d`, the commit that recorded
        /// `7bc79806…`: the header-ink change and the text-entry batch
        /// lived on branches that could not see each other, and
        /// `c270a2bb` is the first tree containing both. Two
        /// internally-consistent lineages, only one of which had
        /// re-recorded — so the digest moves there and only there.
        ///
        /// The diff was READ, not regenerated to green. 1063 lines
        /// changed; on every one of them ONLY numbers changed (no
        /// element appeared, disappeared, or altered a non-geometric
        /// field), and every moved number is a coordinate. Splitting
        /// them: 1493 are x-only. The 18 that touch a y are 15
        /// `guitarBend.vertex` (a bend apex derived from its own
        /// horizontal span, whose endpoints' y are unchanged) and 3
        /// `chord.stemOrigin` differing in the last floating-point bit
        /// (38.284400000000005 -> 38.2844). Nothing vertical moved.
        ///
        /// That last fact also VERIFIES `169a5807`'s CHANGELOG claim
        /// that "every default reproduces the previous output
        /// exactly": injectable margins, inter-staff gap and system
        /// padding would all move y, and no y moved. That claim had
        /// been unverified since it landed.
        /// **Re-recorded for the selectable-element identity phase.**
        /// 174 lines changed, and every one of them changed only by
        /// gaining an identity field — `TextMarkKind.tempo` and
        /// `.dynamic` acquiring an `anchor:`, and `spannerSegment`
        /// acquiring its own. Checked the way the previous re-record
        /// was, but on the axis that matters when the TEXT of a line
        /// necessarily changes: every coordinate was extracted from
        /// both documents in order and compared. 4987 geometry values
        /// before, 4987 after, byte-identical. Identity was added;
        /// nothing moved.
        ///
        /// **The rule this gate cannot tell you on its own.** A green
        /// digest is silence about any element kind the corpus holds
        /// no instance of — those lines are ABSENT, not unchanged, and
        /// absence and agreement look identical from here. So before
        /// treating a green run as coverage for a kind, grep the
        /// recorded text for that kind and see whether it appears at
        /// all. Checking that on the day this was recorded, fermatas,
        /// breaths and articulations each appeared zero times, so the
        /// identity work on them rests entirely on
        /// `LayoutElementIdentityTests` and not at all on this digest.
        /// Widening the corpus is the better fix than remembering.
        /// Re-recorded again when key signatures, time signatures,
        /// barlines and voltas gained identity. Same check, same
        /// result: every coordinate extracted from both documents in
        /// order, all of them byte-identical, and the only lines that
        /// changed were those four kinds gaining an anchor.
        ///
        /// A trap worth naming, because it nearly produced a false
        /// alarm here: a spanner segment's line begins `spanner`, not
        /// `el`, so a filter written to enumerate `el <kind>(` misses
        /// voltas entirely and reports them as unchanged when they
        /// changed. Whatever tool you use to classify a diff of this
        /// file, check it against a line you KNOW moved before
        /// believing what it says about the ones you don't.
        ///
        /// **Re-recorded when tie arcs gained identity.** Paired by line
        /// index (3890 lines before and after), 24 lines changed and
        /// every one is a `spanner tieArc(` line whose only change is an
        /// appended `identity:` field: 10 ties naming their two notes,
        /// 14 slurs still `nil` until slur identity lands. Every other
        /// line is byte-identical, and all 24 arc lines in the corpus
        /// changed, so none was skipped. The classifier was checked
        /// against a line known to move: its sample tie line matched,
        /// character for character, the line derived by hand before the
        /// run.
        ///
        /// **Re-recorded when chord slurs gained identity.** The same 14
        /// slur arcs that were `identity: nil` above now name their owner
        /// and slur ordinal; 14 of 3890 lines changed, each only by that
        /// `nil` becoming a `.slur(.chord(...))` value, and no arc line is
        /// left `nil`. The corpus holds no standalone slur, so that
        /// storage form rests on `LayoutSpannerIdentityTests` alone. The
        /// sample line again matched the one derived by hand.
        ///
        /// **Re-recorded when jumps and markers gained identity.** 8 of
        /// 3890 lines changed — 4 `mk marker(` and 4 `jp jump(` lines —
        /// each only by an appended `identity:` naming the drawn staff,
        /// the measure and the list index; no other line moved. Both
        /// sample lines matched the ones derived by hand before the run.
        ///
        /// **Re-recorded when text font overrides reached layout.** The
        /// tree this branched from already hashed to d0750a60… rather than
        /// the committed f4f11d06…, so the constant was stale before this
        /// change too. Against that parent's recorded digest (3889 lines
        /// both sides): every `staffText` / `rehearsalMark` / lyric and tempo
        /// `textMark` line gains its new payload, and once the empty ones
        /// (`properties` all nil, tempo `color: nil`) are stripped from both
        /// digests, 64 of 66 fixture blocks are identical to the character.
        /// The two that move are `guitarbend_simple.mscx` (both wraps, 30
        /// lines each): its two `<SystemText>` carry `<size>7</size>`, now
        /// measured at 7 pt instead of the style's 10, so the texts sit
        /// lower and the system is 3.1 pt shorter. No other fixture carries
        /// a face, size or style override or a tempo color.
        ///
        /// **Re-recorded when signature and grace-note identities joined
        /// the text-font branch.** 644 of 3890 lines changed, each only in
        /// an identity payload: a key or time signature's trailing
        /// `measureIndex: Optional(n)` became `identity:` naming the same
        /// bar plus the glyph's staff, and every `LayoutChordNote` gained a
        /// `graceNoteID` (`nil` on ordinary heads, the grace's own address
        /// on grace heads). With those two payloads rewritten back to the
        /// bare bar index and the grace id dropped on both sides, the merged
        /// digest and the text-font branch's are identical line for line.
        ///
        /// **Re-recorded when a system-head clef became a restatement of its
        /// own bar.** 11 of 3890 lines changed — every one an `el clef(` whose
        /// `anchor:` went from `.staffDefault(staff)` to
        /// `.restatement(staff:measureIndex:)` naming the bar that opens its
        /// system (m7 twice, and m4…m36 in steps of 4, across two
        /// fixtures). Line counts match
        /// (3890 both sides), nothing but that payload differs on any changed
        /// line, and with the `anchor:` field normalized away the two digests
        /// are identical. No `el keySignature(` line moved, and the reason is
        /// worth recording rather than reading as agreement: scanning both
        /// digests, all 44 key lines name the bar they are drawn in ALREADY,
        /// so the corpus holds no system-head key redraw of an earlier bar's
        /// declaration. The key half of this change rests on
        /// `LayoutMeasureIdentityTests` and the restatement suite, not here.
        ///
        /// **Re-recorded when a glissando line gained identity.** 4 of 3890 lines changed, and they are all four
        /// `spanner glissandoLine(` lines the corpus holds: each gains a trailing `start:` naming the note it is
        /// drawn from, and nothing else on the line moves. With that field stripped from the new digest the two
        /// files are identical byte for byte (`diff -q` on the normalized copy), so no engraving moved.
        ///
        /// **Re-recorded once more where the two met.** Measured against the glissando branch's own digest, the
        /// merged one differs on exactly the 11 `el clef(` lines the restatement change owns and on nothing else
        /// — so the merge is the union of the two, with neither change moving what the other draws.
        ///
        /// **Re-recorded 2026-09-20 for the macOS-polish-9 branch, after reading the diff** — a worktree at the
        /// merge base wrote its own `layout-golden.txt` and the two were compared line by line. Twelve lines
        /// differ, all of them `el staffText(` gaining the `identity:` field that `bbe69797` added for swing. Every
        /// origin, every property and every anchor is byte-identical, so nothing engraved moved. The branch's other
        /// layout work (beams not crossing a tuplet boundary, the blank score's credits, the courtesy-signature
        /// cursor frame) is absent from this diff because no committed fixture exercises it — the same reason the
        /// lyric-spacing change came out byte-identical.
        ///
        /// **Re-recorded 2026-10-12 for the trailing-grace branch, which found the constant stale since 3.5.0.**
        /// Digests were written at four trees and read line by line (3889 lines in each). 3.5.0 (`10632031`) hashes
        /// to the `acda1d10…` that was committed here, so that is where the gate last held. Then:
        ///
        /// - `6f1e943c` (an accidental no longer lands on the previous note): 158 lines in eight fixtures —
        ///   `guitarbend_{gracebend,prebend,simple,tied}`, `midi01`–`03`, `testMeasureRepeats` — numbers only, the
        ///   collision floor widening gaps before accidentals at the natural width and the wrapped layout following.
        /// - From there to 4.8.0 (`faeba706`): every `el clef(` line gains a trailing `mag:` (393 lines, payload
        ///   only — with it stripped, no clef line differs), and the two fixtures with leading graces move (78
        ///   lines), the grace group of `0358917d`. Nothing else.
        /// - This branch: 125 lines, all in the five fixtures that hold graces (`grace_after`,
        ///   `guitarbend_gracebend`, `guitarbend_prebend`, `guitarbend_release_twice`,
        ///   `single_note_multi_appoggiatura_post`). The trailing graces move from right after their chord to
        ///   before what follows it (`grace_after`'s from 1.5 sp after its quarter to right before the rest), the
        ///   leading groups move by the padding-table distances, and two `graceChord` lines change `stem:` from
        ///   down to up. In `grace_after`, the up stem reaches above the staff, so the unwrapped system grows and
        ///   everything in it moves down 4.95 pt. No fixture without a grace changed.
        ///
        /// **Re-recorded 2026-10-14 for import-fidelity W1 (rich text), after reading the diff** against a digest
        /// written on the untouched 4.9.0 tree. 146 of 3889 lines changed: 138 are text elements and title entries
        /// gaining `richText: nil` and nothing else, and 8 gain a non-nil `richText:` — the four elements in the
        /// corpus whose source `<text>` is formatted, each in both wrap modes: the `<sym>segno</sym>` markers of
        /// `repeat52` and `repeat53` (which drew the word "segno" and now draw the glyph) and `guitarbend_simple`'s
        /// two `<font size="7"/>` system texts (already `<size>7</size>`, so set at the size they had). With
        /// `richText: nil` stripped from the new digest, those 8 lines are the only difference, and a word diff of
        /// them finds additions only: no origin, size or system height moved anywhere (markers are inert in the
        /// skyline autoplace pass, so the segno glyph's taller ink moves nothing).
        ///
        /// **Re-recorded 2026-10-14 when the corpus gained lyrics.** Until then it held no lyric at all — no
        /// `lyricHyphen`, no `lyricsMelisma`, no sung syllable — so every change to lyric layout, including 4.10.0's
        /// removal of the melisma table from the cache keys, rested on other evidence. `lyrics_verses_melisma.mscx`
        /// adds two verses, words hyphenated within and across bars, and melismas inside a bar, across a barline and
        /// across a forced system break. The digest was diffed against the one written just before the fixture was
        /// added (which hashed to the previous `4135ad82…`): the 66 existing blocks are identical to the character,
        /// and the only change is the new fixture's two blocks, 174 lines.
        ///
        /// **Re-recorded 2026-10-14 for import-fidelity W2 (tempo) and its merge with 4.10.0, after reading the
        /// diff** block by block (fixture and wrap mode). Against the W1 digest of the 33 older fixtures, 658 of their
        /// lines changed, all of them explained: 52 `spannerSegment` lines gain Task 12's `richText: nil` (40 with
        /// nothing else; the 12 voltas of `repeat52`, `repeat53` and `testVoltaTemp` also move with their system);
        /// 32 tempo `textMark` lines gain their typeset runs, the MuseScore 2/3 markings now drawing their ♩; and the
        /// other 574 lines, every one in the twelve fixtures with a `<Tempo>`, move by a single y offset per block
        /// (+6.61 to +10.73 pt): a tempo now hangs by its baseline 2 sp above the staff (`tempoPosAbove`) and its
        /// metronome glyph is Bravura at `tempoMusicalSymbolSize` 20, so the box is taller and pushes the system down.
        /// No fixture without a tempo changed except by `richText: nil`. Against 4.10.0's own digest, the lyrics
        /// fixture's 52 changed lines gain W1's `richText: nil` and nothing else.
        ///
        /// **Re-recorded 2026-10-15 for import-fidelity W3 (markers and jumps), after reading the diff** block by block
        /// against W2's digest, rewritten on a worktree at W2's last commit (it hashed to `f5d31d24…`, the constant
        /// above). 8 of 4063 lines changed, all in `repeat52` and `repeat53`, one marker and one jump per block: the
        /// markers read as segnos (`.other` → `.segno`, text "segno" → ""), set in MuseScore's repeat style and
        /// centered on their bar's start barline (x 4.0 → −10.38, y 40.26 → 42.60); the jumps gain their runs ("D.S."
        /// in Edwin) and stand above the staff ending on their bar's end barline (y 82.26 below the staff → 43.76
        /// above it); every one gains `color: nil` and its above, autoplaced `placement:`. No system origin, system
        /// height or page size moved, and no other fixture changed.
        ///
        /// **Re-recorded 2026-10-15 for import-fidelity W6 (glyph and line variants), after reading the diff** against
        /// the W3 digest above (W4 and W5 left it unchanged). 52 of 4063 lines changed, every one a `spannerSegment`
        /// line identical up to its `richText:` field: the 36 hairpin wedges of `testSingleNoteDynamics` and
        /// `spanner_offsets_score_end` gain a `lineDetail` (Task 7's member; a wedge now carries its end-text detail),
        /// and the 16 voltas of `repeat52`, `repeat53`, `testVoltaDynamic` and `testVoltaTemp` gain their authored
        /// text (`repeat52`'s "1,3", "2,4", …) as bold 11 `richText`. No origin,
        /// size, system height or page moved. The corpus holds no pedal, text line, palm mute, let ring, guitar line,
        /// hairpin line, non-plain fermata, caesura variant or chord-symbol case style, so the W6 geometry those
        /// carry is pinned by its own suites (`TextLineBaseGeometryTests`, `LineLabelRunsLayoutTests`,
        /// `HairpinVoltaTextLayoutTests`, `FermataGlyphVariantsTests`, `HarmonyCaseTests`), not here.
        ///
        /// **Re-recorded 2026-10-16 when a chord symbol became a floor on its beat instead of weight in it, after
        /// reading the diff** against origin/main's digest (`ee59ea6d…`, which the volta, title-frame, fret-diagram,
        /// fingering and skyline-stem fixes before it left unchanged). One block of 68 moved: `harmony-basic` at
        /// natural width, 6 lines. Its third bar, a measure rest under "F#m7b5/A" (62.69 pt), narrows from 141.29 to
        /// the empty bar's 109.20 pt — the symbol, from x 14 to 76.69, still ends 29 pt short of its barline — and
        /// the two bars after it, the system and the block shift left by the 32.09 pt it gave up. Wrapped, every
        /// block is identical: there the bars already stretched past what their symbols need.
        ///
        /// **Re-recorded 2026-10-16 for import-fidelity W7 (frames and images), after reading the diff** against the
        /// digest above (`02d33e22…`; W7 was rebased onto it, and its own lines came out the same as against the W6
        /// digest it was first read against). 6 of 4063 lines changed, all in the `wrap=true` blocks of `repeat52` and
        /// `repeat53` — the only top-level fixtures with a box after the title, a `<TBox>` before measure 0. In each,
        /// that TBox is now laid out between the title block and system 0, which moves down by 80.669 pt (title →
        /// TBox 1 sp, the title's `bottomGap`; the TBox's own 17.669 pt; TBox → system 8 sp, its `bottomGap`): the
        /// `size=` height grows 173.264 → 253.933, `sys[0]`'s origin.y goes 70 → 150.669, and one new `frames` line
        /// lists the box. The `wrap=false` blocks lay out no frames and did not change; no fixture has an `<HBox>`,
        /// a second `<VBox>` or a picture, so W7's other geometry is pinned by its own suites
        /// (`FrameStreamPlacerTests`, `FrameLayoutTests`, `HorizontalFrameLayoutTests`, `LayoutPaginatorTests`).
        ///
        /// **Re-recorded 2026-10-17 when a syllable became a floor on the distance to the next syllable instead of
        /// weight in its note's gap, after reading the diff** against the digest above (`f386db1d…`, which 4.13.0
        /// left unchanged). Two blocks of 68 moved, both `lyrics_verses_melisma`, the only fixture with lyrics. At
        /// natural width five of its six bars narrow (m[0] 248.07 → 207.24 pt, m[3] 149.45 → 124.83; the whole
        /// rests' m[2] keeps 109.20) because natural width stretches weight 1.5× and the syllables no longer ride
        /// along; the system shrinks 975.86 → 853.11 pt. Wrapped, every measure keeps its width and origin and only
        /// the columns inside move toward their durations' spacing. Rendered and read: no two syllables, dashes or
        /// melisma lines touch in either.
        ///
        /// **Re-recorded 2026-10-18 when a justified system began sharing its leftover room by one stretch across
        /// every measure (`justifiedWidths`) instead of scaling each measure's width by one ratio, after reading the
        /// diff** against the digest above (`679f8627…`). 19 blocks of 68 moved, every one `wrap=true`; no block
        /// changed its system count or which measures a system holds. In each, the width a system hands its measures
        /// is redistributed: the measure carrying the system's clef and key narrows (`repeat52` m[0] 206.39 → 178.23,
        /// `testSingleNoteDynamics` m[0] 295.91 → 245.08) because its header no longer takes a share of the stretch,
        /// and measures of one rhythm come out equally wide (`harmony-basic`'s m[1]–m[4] at 160.55, where the bar its
        /// chord symbol had widened stood at 185.64). Rendered and read: `lyrics_verses_melisma`'s bars 1 and 2 now
        /// space their quarters alike.
        ///
        /// **Re-recorded 2026-10-18 for part names becoming selectable, on the tree that already holds the two
        /// spacing records above, after checking the diff mechanically** against the digest above (`e4928f1b…`):
        /// every one of the 387 `label` lines gains an `elementID: Optional(…partName(partIndex:form:))` field, and
        /// nothing else changes — with that field stripped from the label lines, the digest hashes to `e4928f1b…`
        /// exactly. No origin moved. (The same change measured alone against `f386db1d…` gave `10666dba…`.)
        ///
        /// **Re-recorded 2026-10-18 when the line a piece ends on stopped being justified below 30% fill
        /// (`LayoutEngine.shouldJustify`, MuseScore's `lastSystemFillLimit`), after reading the diff** against the
        /// digest above (`f346efca…`, which the cross-barline syllable pairs left unchanged). 8 blocks of 68 moved,
        /// every one `wrap=true` and a single system of one bar — `midi01`–`03`, `multiPartMixedStaves`,
        /// `single_note_multi_appoggiatura_post`, `slur_ms4_glissando_legato`, `spanner_offsets_score_end`,
        /// `testMidiPort`. Each system shrinks from the 900 pt line to its natural width (`midi01` 900 → 253.65), and
        /// the block now reads exactly as its `wrap=false` twin. Rendered and read: `slur_ms4_glissando_legato`'s
        /// slurs and glissandi follow their notes in.
        ///
        /// **Re-recorded 2026-10-18 when a hyphen's ends moved to MuseScore's `lyricsDashPad` and a dash too short to
        /// draw began to be widened to `lyricsDashMinLength` rather than dropped, after reading the diff** against the
        /// digest above (`0dabfba9…`). Three lines of one block moved, `lyrics_verses_melisma` `wrap=false`: one
        /// dash lengthens 1.79 → 4.20 pt about the same center (37.30), and one dash that had not been drawn at all
        /// appears, 2.80 pt (0.4 sp) long. Rendered and read: every hyphenated word shows its dashes, none touching a
        /// syllable. (The bar-end grace floor fixed in the same change moves nothing here: no fixture has trailing
        /// graces at a bar's end on a line close to its minimum.)
        ///
        /// **Re-recorded 2026-10-18 when a measure's natural width began to stretch only its gaps, the default
        /// stretch moved 1.5 → 1.25 and short spans stopped being split evenly, after reading the diff** against
        /// the digest above (`19487551…`). 50 blocks of 68 moved. Every `wrap=false` block narrows — the header and
        /// the room around the content no longer stretch, and the gaps stretch less (`harmony-basic` 679.49 → 513.42,
        /// `testSingleNoteDynamics` 4283.62 → 3037.76). Wrapped, one block changes its lines: `testMeasureRepeats`
        /// goes from 7 + 4 to all 11 on one line. Seven one-line `wrap=true` blocks whose natural width now fills
        /// less than 30% of the line are left at it rather than stretched (`grace_after` 914 → 269.22), reading as
        /// their `wrap=false` twins; the others keep their lines and move their columns. Rendered and read:
        /// `testMeasureRepeats` wrapped and `harmony-basic` horizontal.
        ///
        /// **Re-recorded 2026-10-19 when a wrapped document stayed as wide as the line it was wrapped to and the
        /// horizontal clamp took that width as a wrapped system's edge, after reading the diff** against the digest
        /// above (`c2564d9f…`). 14 lines in 13 blocks moved, every one `wrap=true` and one of the one-line pieces the
        /// short-last-line change left at their natural width: 13 `size` lines go back to the 914 pt they read before
        /// it (`grace_after` 269.22 → 914), and one element moves — `slur_ms4_glissando_legato`'s tempo mark, which
        /// had been pulled 2.05 pt back inside the last barline, sits on its own column again (63.47 → 65.52), running
        /// on into the empty room past the line. No system, column or other element moved.
        ///
        /// **Re-recorded 2026-10-22 when a measure repeat became a slot and an arpeggio named its chord, after reading
        /// the diff** against the digest above (`1e67ec4a…`). 58 lines in two blocks changed and nothing moved: the 14
        /// `measureRepeat` lines carry their slot's `restID` and the 10 `arpeggioWiggle` lines their chord's `anchor`,
        /// each identical to before once that field is set aside; and `testMeasureRepeats` draws 10 rests fewer —
        /// the first voice's rests in the bars of a group, which stand under the group's sign and which MuseScore
        /// never draws (most of them in a 2- or 4-bar group's bars around the sign MuseScore anchors in a middle bar).
        ///
        /// **Re-recorded 2026-10-22 when a 2- or 4-bar measure repeat took its own glyph and count, after reading the
        /// diff** against the digest above (`2b063143…`). Only `testMeasureRepeats` changed, 66 lines in each wrap
        /// mode. Its six 2- and 4-bar signs carry their count and stand on their bar's trailing barline (x =
        /// width − sp/2) instead of the 1-bar symbol in the bar's middle. Every other changed line is the staves moving
        /// down by one shift each — 1.32 pt for the upper staff, 22.46 pt for the lower — to make room for the count
        /// above the lower staff's signs, which the sign's shape now holds as MuseScore's does
        /// (`ChordLayout::fillShape(MeasureRepeat)` adds `numberRect`). Checked line by line; nothing else moved.
        ///
        /// **Re-recorded 2026-10-22 when a chord note carried its kit's custom-head glyphs (`kitNoteheads`).** No
        /// fixture has a custom head, so the field reads `nil` on all 588 lines it appears on; with
        /// `, kitNoteheads: nil` stripped, the digest is the one above (`b74058a0…`) byte for byte.
        ///
        /// **Re-recorded 2026-10-26 when a chord's `<StemDirection>` was drawn, after reading the diff** against the
        /// digest above (`da049f89…`). Only `testMeasureRepeats` changed, 5 lines in each wrap mode, and each is a
        /// chord element whose stem flips up → down: five unbeamed quarters the file writes `<StemDirection>down`,
        /// which MuseScore draws down (`ChordLayout::computeUp`) and the layout used to turn up by their notes'
        /// position. No note, column or other element moved.
        ///
        /// **Re-recorded 2026-10-30 when a score's own `lastSystemFillLimit` began to decide whether its last line is
        /// justified, and a line break on the last bar to justify it, after reading the diff** against the digest above
        /// (`cce2fd4b…`). 2 blocks of 70 moved, both `wrap=true`, a single system, and from a file that writes
        /// `<lastSystemFillLimit>0</lastSystemFillLimit>`: `testArpeggio` (14 lines, 251.76 → 900) and `testMidiPort`
        /// (300 lines, 169.59 → 900) go back to the full line MuseScore draws them at. Neither has a line break, and
        /// no fixture ends on a bar with one, so the last-bar break moved nothing here. The other files that set the
        /// limit to 0 already fill 30% of their line. Rendered and read: `testArpeggio`'s arpeggios and tempo mark
        /// follow their chords out across the line.
        ///
        /// **Re-recorded 2026-11-06 when an engraved text's authored offset began to replace its style's position
        /// instead of adding to it (`LayoutEngine.placedTextPosition`), after reading the diff** — against origin/main
        /// `14bc507e`, which already wrote `a642a27a…` here, not the `da6b4846…` above: the layout commits since
        /// `2136f055` (grace-note slurs, ties into another staff, the cymbal choke, breaths) were never re-recorded,
        /// and their diffs were NOT read in this one. This change moved 6 blocks of 72, both wrap modes of
        /// `guitarbend_gracebend`, `guitarbend_simple` and `guitarbend_slightbend`: each writes a tempo at
        /// `<offset y="-5.03"/>` and system texts at `y="-2.84"` / `"-2.16"`, which used to add the style's -2 sp and
        /// now replace it, so every text and the system's top move 2 sp down (height 131.47 → 117.47 at `wrap=true`).
        /// Nothing else moved; a lyric's offset had no fixture. Rendered `guitarbend_simple` at 1100 pt and read it
        /// against MuseScore 4.7's own render: the tempo's baseline 5.0 sp over the top line (MuseScore 4.8), the
        /// system texts 2.9 / 2.2 sp (2.5 / 2.0), in MuseScore's order.
        ///
        /// **Re-recorded 2026-11-09 when a chord's `<BeamMode>` began to decide its beam (`BeamGrouping.groups`), after
        /// reading the diff** against origin/main `925ce7ce` (`07d8349c…`, which matched the hash here). 4 blocks of 72
        /// moved, both wrap modes of the two top-level fixtures whose main chords carry a mode, both `no`:
        /// `slur_grace_selectionfilter` (24 chords, 68 / 66 lines) and `tie_cross_voice_split184061` (3, 54 / 54). The
        /// chords that were beamed are now flagged, so their elements, the slurs drawn from their stems and the system
        /// height move; nothing else did. The `guitarbend_*` fixtures carry their modes on graces, which are not
        /// grouped, and did not move. Rendered `tie_cross_voice_split184061` and read it against MuseScore 4.7's own
        /// render: the dotted eighth and the sixteenth stand flagged, as there.
        ///
        /// **Re-recorded 2026-11-21 when the ledger line took MuseScore's `ledgerLineWidth` (0.16 sp, was 0.195), after
        /// checking the diff mechanically** against origin/main `a42edfae` (`f539778f…`, which matched the hash here on
        /// the Mac that recorded this; another Mac wrote `c0bd5460…` for the same main, so compare main with main
        /// before reading a digest across machines). 114 lines in 30 blocks changed, every one a `ledgerLine`'s
        /// `thickness:` (1.365 → 1.12 at sp 7, the grace and cue lines in proportion); line counts are equal (4285) and
        /// no coordinate moved. The staff line, stem, slur and lyric-line widths of the same change are not in this
        /// digest.
        ///
        /// **Re-recorded 2026-12-01 when a staff text's skyline shape became its ink, after checking the diff
        /// mechanically** against the digest of `0c6774f9` (which matched the hash here: the stemless-chord fix before
        /// it moved nothing in this corpus). 3 of 72 blocks changed. In each, every changed line is a staff or system
        /// text or a pure vertical shift by its system's staff-origin change (line counts equal, no x moved):
        /// `slur_grace_selectionfilter` no-wrap, whose four staff texts stack in one row and each comes 0.496 sp nearer
        /// the one under it (0.496, 0.992, 1.488, 1.984 sp nearer the staff — Edwin's descent less the ink under the
        /// baseline), and wrapped, where the text at each system's top comes 0.496 sp nearer the staff;
        /// `guitarbend_simple` no-wrap, whose "time 0.25->0.75" stacked over "time 0->1.0" comes 0.378 sp nearer it
        /// and the tempo text over both 0.409 sp nearer the staff. System heights shrink by the same amounts.
        ///
        /// **Re-recorded 2026-12-01 when a note on the middle line began to stem down (MuseScore's
        /// `computeAutoStemDirection`), after checking the diff mechanically** against the digest just above. 6 lines
        /// in 4 of 72 blocks changed, each an `el chord` differing only in `stem:`, a single unbeamed note at step 0
        /// gone from `.up` to `.down` — the old median rule's answer before, the outside-in pairing's after:
        /// `slur_ms3_exchangevoices` (1 chord, both wraps) and `staff-line-count` (the B4 of the five-line and of the
        /// three-line staff, both wraps). Line counts are equal and no other line moved; no beam in the corpus changed
        /// direction.
        ///
        /// **Re-recorded 2026-12-02 when a chord's stem began to reserve the skyline from its far notehead, where it is
        /// drawn, after checking the diff mechanically** against the digest just above (which matched the hash here).
        /// 42 lines in 2 of 72 blocks changed, both wrap modes of `testArpeggio`, and every changed number moved by
        /// the same +10.948 pt (1.564 sp): the staff and everything on it shift down while the tempo mark over bar 2's
        /// first F4-A4-D5 up-stem chord keeps its place. Its ink bottom was 1.436 sp over the top line, 1.06 sp inside
        /// the drawn stem (tip 2.5 sp over the line, 3.5 sp over the D5); it now clears the tip by 0.5 sp, at 3.0 sp.
        /// Line counts are equal (4284), no x moved and no text changed. MuseScore's rule shortens that stem to 2.5 sp
        /// (`calcDefaultStemLength`, derived, not rendered), so its tempo would sit 1 sp lower: the stem-length gap
        /// ssm has not ported, not this fix.
        private static let expectedDigestSHA256 =
            "6a71b554866ac536f1713069958ebca1a0921b53b90d4b2585509885a8c53bce"

        @Test("write digest")
        func writeDigest() throws {
            guard #available(macOS 15.0, *) else { return }
            let resources = URL(fileURLWithPath: "Tests/SheetMusicTests/Resources")
            let names = try FileManager.default
                .contentsOfDirectory(atPath: resources.path)
                .filter { $0.hasSuffix(".mscx") }
                .sorted()

            var out = ""
            for name in names {
                let data = try Data(
                    contentsOf: resources.appendingPathComponent(name),
                )
                guard let score = try? MSCXParser.parse(data) else {
                    out += "\(name)\tPARSE-FAILED\n"
                    continue
                }
                for wrap in [true, false] {
                    let opts = ScoreViewOptions(wrapToViewWidth: wrap)
                    let width = wrap
                        ? 900
                        : LayoutEngine.naturalContentWidth(
                            score: score, options: opts,
                        )
                    let doc = LayoutEngine.layout(
                        score: score, options: opts, availableWidth: width,
                    )
                    out += digest(
                        of: doc,
                        label: "\(name)\twrap=\(wrap)",
                    )
                }
            }

            let dest = URL(fileURLWithPath: ".build/layout-golden.txt")
            try out.write(to: dest, atomically: true, encoding: .utf8)
            print(
                "wrote \(dest.path): \(names.count) fixtures, "
                    + "\(out.count) bytes",
            )

            try verifyAgainstBaseline(out)
        }

        /// SHA-256 of `text`, lowercase hex.
        private func sha256(_ text: String) -> String {
            SHA256.hash(data: Data(text.utf8))
                .map { String(format: "%02x", $0) }
                .joined()
        }

        /// Compares `out` against `.build/layout-golden-baseline.txt` if
        /// present, recording a detailed first-diff on mismatch. Split out
        /// of `writeDigest` to keep that function under the lint length cap.
        private func verifyAgainstBaseline(_ out: String) throws {
            let hash = sha256(out)
            print("layout-golden sha256: \(hash)")
            let baseline = URL(
                fileURLWithPath: ".build/layout-golden-baseline.txt",
            )
            guard let expected = try? String(
                contentsOf: baseline, encoding: .utf8,
            ) else {
                // No local baseline — fall back to the committed hash so
                // the gate still fires (review finding 4). Delete the
                // baseline and re-run to get the readable diff back.
                print("no baseline at \(baseline.path) — checking committed hash")
                #expect(
                    hash == Self.expectedDigestSHA256,
                    Comment(
                        rawValue: "layout digest changed: sha256 \(hash) != "
                            + "committed \(Self.expectedDigestSHA256). If this "
                            + "is intended, update expectedDigestSHA256 in "
                            + "LayoutGoldenTests.swift.",
                    ),
                )
                return
            }
            // The committed hash must stay in sync with the recorded
            // baseline, or the no-baseline path above would gate on a
            // stale value that nobody ever sees fail locally.
            #expect(
                sha256(expected) == Self.expectedDigestSHA256,
                Comment(
                    rawValue: "expectedDigestSHA256 is stale relative to "
                        + "\(baseline.path): baseline hashes to "
                        + "\(sha256(expected)).",
                ),
            )
            if out != expected {
                let got = out.split(
                    separator: "\n", omittingEmptySubsequences: false,
                )
                let want = expected.split(
                    separator: "\n", omittingEmptySubsequences: false,
                )
                var firstDiff = "line count \(want.count) -> \(got.count)"
                for i in 0 ..< min(got.count, want.count)
                    where got[i] != want[i]
                {
                    firstDiff = "line \(i + 1):\n  expected: \(want[i])"
                        + "\n  actual:   \(got[i])"
                    break
                }
                Issue.record("layout output changed — \(firstDiff)")
            }
            #expect(out == expected)
        }

        /// Everything a renderer reads, in a stable textual form.
        /// `LayoutElement` and friends have no Set / Dictionary payloads,
        /// so `String(describing:)` is deterministic across runs.
        private func digest(
            of doc: LayoutDocument, label: String,
        ) -> String {
            var s = "\(label)\tsize=\(f(doc.size.width))x\(f(doc.size.height))"
                + "\tsystems=\(doc.systems.count)\n"
            s += metricsLine(doc.metrics)
            if let title = doc.titleFrame {
                s += "  title \(String(describing: title))\n"
            }
            // Printed only when present, so a document without them keeps
            // every line it had before the frame stream existed.
            if !doc.titleImages.isEmpty {
                s += "  titleImages \(String(describing: doc.titleImages))\n"
            }
            for frame in doc.frames {
                s += "  frames \(String(describing: frame))\n"
            }
            for (i, sys) in doc.systems.enumerated() {
                s += digest(ofSystem: sys, index: i)
            }
            return s
        }

        /// `StaffMetrics`' stored properties, through `f()`. Every other
        /// `StaffMetrics` property (glyph size, stem thickness, spacing…)
        /// is a pure function of `sp`, so `sp` changing is what a
        /// renderer's mis-sizing would show up as here.
        private func metricsLine(_ metrics: StaffMetrics) -> String {
            "  metrics staffHeight=\(f(metrics.staffHeight))"
                + " sp=\(f(metrics.sp))\n"
        }

        private func digest(ofSystem sys: LayoutSystem, index i: Int) -> String {
            // `showsInvisibleElements` is not just a renderer hint: it is
            // an input to `MeasureLayerDiffPlanner.systemFrameIsUnchanged`,
            // i.e. it decides whether an edit takes the incremental
            // measure diff or a full system rebuild. Digest it.
            var s = "  sys[\(i)] origin=\(f(sys.origin.x)),\(f(sys.origin.y))"
                + " size=\(f(sys.size.width))x\(f(sys.size.height))"
                + " sp=\(f(sys.sp))"
                + " showsInvisible=\(sys.showsInvisibleElements)\n"
            for (idx, o) in sys.staffOrigins.enumerated() {
                let addr = idx < sys.staffAddresses.count
                    ? String(describing: sys.staffAddresses[idx])
                    : "MISSING"
                s += "    staffOrigin \(f(o.x)),\(f(o.y)) addr=\(addr)\n"
            }
            // Printed only when present, so a system without an HBox's room keeps every line it had.
            if !sys.staffLineGaps.isEmpty {
                let gaps = sys.staffLineGaps.map { "\(f($0.lowerBound))..<\(f($0.upperBound))" }
                s += "    staffLineGaps \(gaps.joined(separator: " "))\n"
            }
            for l in sys.partLabels {
                s += "    label \(String(describing: l))\n"
            }
            for b in sys.brackets {
                s += "    bracket \(String(describing: b))\n"
            }
            for el in sys.spanners {
                s += "    spanner \(String(describing: el))\n"
            }
            for el in sys.invisibleSpanners {
                s += "    invSpanner \(String(describing: el))\n"
            }
            for m in sys.measures {
                s += digest(ofMeasure: m)
            }
            return s
        }

        private func digest(ofMeasure m: LayoutMeasure) -> String {
            var s = "    m[\(m.measureIndex)] origin="
                + "\(f(m.origin.x)),\(f(m.origin.y))"
                + " w=\(f(m.width)) mmr=\(String(describing: m.multiMeasureRest))"
                + " lineBreak=\(m.lineBreak) pageBreak=\(m.pageBreak)\n"
            for el in m.elements {
                s += "      el \(String(describing: el))\n"
            }
            for el in m.markers {
                s += "      mk \(String(describing: el))\n"
            }
            for el in m.jumps {
                s += "      jp \(String(describing: el))\n"
            }
            for el in m.invisibleElements {
                s += "      iv \(String(describing: el))\n"
            }
            return s
        }

        /// Normalizes the destructured system/measure geometry (origins,
        /// sizes, `sp`) to 4 decimal places so float-formatting noise
        /// can't masquerade as a layout change, while a real 0.001 pt
        /// shift still shows up.
        ///
        /// This is deliberately NOT applied inside `LayoutElement` /
        /// `LayoutBracket` / `LayoutPartLabel` / `LayoutTitleFrame`
        /// payloads — those are compared via `String(describing:)` at
        /// full precision instead. Reproducing `f()`'s clamp there would
        /// need a hand-written serializer per case, and the raw
        /// `String(describing:)` form is strictly stricter: it catches
        /// everything a clamped form would plus sub-0.0001 bit-level
        /// differences. That bias is correct for this harness — a
        /// legitimate refactor that shifts a float by less than 4
        /// decimal places inside an element payload will fail this test
        /// and must be investigated, not rounded away.
        private func f(_ v: CGFloat) -> String {
            String(format: "%.4f", v)
        }
    }
#endif
