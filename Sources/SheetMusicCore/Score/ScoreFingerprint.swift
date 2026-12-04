import SheetMusicFoundation

/// A deterministic 64-bit digest of everything score *editing* can change, for comparing two copies of a score that
/// live in different processes or — on Android — in two separately linked images of this module.
///
/// Deliberately not built on `Hashable` / `Hasher`: those are seeded per process, so two images would disagree about
/// identical scores. FNV-1a is fixed by its constants and gives the same answer everywhere.
///
/// Scope is the mutable musical content — element kind, timing, pitch, spelling, ties, tuplet ratios. Everything
/// else is out, which keeps the walk cheap, but "engraving trivia" undersells how much that actually excludes —
/// spelled out here so the next person adding an intent knows exactly what this walk is blind to, rather than
/// discovering it by omission:
///
/// - `Chord.elementProperties` IS covered, by occupants: `visible == false` and a set `color` each feed a
///   unique tag; a default (visible, uncolored) chord feeds nothing. See `ScoreFingerprintHasher+Parity.swift`.
/// - `Note.elementProperties.color` IS covered the same way — `visible` was already fed unconditionally via
///   `Note.visible`. Still not covered: `fret` and `string` (the tablature position, a rendering of the pitch
///   this walk already covers) and `guitarBend` / `guitarBendBack` (import-only notation, set by no edit
///   command).
/// - `Chord.spanners` IS covered, by occupants: a chord carrying one or more spanner begins (a slur, in
///   practice) feeds tag 32, the count and each spanner's identity via `combine(_ spanner:)`; a chord with an
///   empty array feeds nothing, so every score without slurs hashes as it did before. Added with group 6's
///   `SetSlur` / `RemoveSpanner`. See `ScoreFingerprintHasher+Parity.swift`.
/// - `Lyric.elementProperties` IS covered, by occupants (visible tag 61, color 62) — brought in by
///   `SetTextVisible` (intent 75), which hides a syllable without touching the chord it hangs from, and would
///   otherwise be an edit no mirror could disagree about.
/// - Not covered within the nested types the walk now recurses into: `Arpeggio.elementProperties` and
///   `ChordLine.elementProperties` (visibility/color on those attachments, same reasoning as the two bullets
///   above), plus `ChordLine.path` (hand-drawn Bezier control points) — all display-only, none of it set by
///   any edit command in this package today.
/// - `Measure`'s `startRepeat`, `endRepeatCount`, `measureRepeatCount`, `markers`, `jumps`, `lineBreak`,
///   `pageBreak`, `sectionBreak` ARE covered, by occupants — see `ScoreFingerprintHasher+Parity.swift`'s
///   `combineFlags(_:)`. `actualLength` and `irregular` were already covered — M3's re-barring writes both — and
///   so is `Staff.measures.count`; `Staff.defaultClefType` is not.
/// - Not covered on the system lane: `Score.systemMeasures`'s ELEMENTS are covered (measure index, position and the
///   fields that give each one its musical identity), but the lane's LENGTH is not — an empty `SystemMeasure` and an
///   absent one are indistinguishable to this walk, deliberately, so that a score built in memory and the same score
///   parsed from MSCX still agree; see `combineSystemLane`. Nor is the display trivia hanging off each element —
///   `offsetX` / `offsetY`, `RehearsalMark.frame`, `InstrumentChange.isUserInitialized`.
///   TextProperties on lyric, staff/system text, rehearsal mark and harmony are included by occupants
///   (tags 85...104), and on a tempo marking (106...110), including fields not yet drawn, because SetTextFont
///   and SetTempoFont write all five overrides.
///   Same reasoning as the `Chord` / `Note` bullets above. The exceptions are `elementProperties` on a
///   rehearsal mark (visible tag 63, color 64) and on a staff / system text (65, 66), which `SetTextVisible`
///   writes, and a tempo's color (105), which `SetElementColor` writes; the lane's other cases still carry theirs
///   unhashed. A tempo's text fields — authored text (111), follow-text off (112), text type (113) and play off
///   (114) — are covered by occupants as well, because `SetTempo` writes them; its preserved markup is not. A
///   dynamic's own text is covered by occupant 115 — as MuseScore xml text, markup included, because `SetDynamic`
///   writes both.
/// - Not covered on a chord diagram: `FretDiagram.fretOffset`, `showNut` and `orientation`. No edit writes them, and
///   a client before 4.11 kept them as preserved markup, so a version that hashed them would disagree with one that
///   could not see them. Its barres beyond the first ARE covered (tag 116): a client before 4.11 dropped them.
/// - Not covered on a spanner: `lineProperties`, `chordTextLine` and `payloadMarkup` (4.11). No edit writes them, and
///   a client before 4.11 dropped them, so hashing them would make the two disagree on every pedal with a hook. The
///   guitar lines' `kind` IS covered, and moved in 4.11 from `other` to `chordTextLine`: a score holding one hashes
///   differently across that boundary, as one holding an annotation does. The 4.11 decoder also reads some values
///   differently from a client before 4.11 — a fermata's absent `<timeStretch>` and a breath's absent `<pause>`
///   (MuseScore's file defaults), an authored empty line text (`""`, was nil), and the chant / single-stroke
///   caesuras (were a comma) — and all of those are hashed, so the same file hashes differently across that boundary.
/// - Not covered on a tuplet: `Tuplet.appearance` (4.20). No edit writes it, and a client before 4.20 dropped it.
///   Its ratio IS covered, and the 4.20 decoder reads it differently: a client before 4.20 reduced a 6:4 sextuplet
///   to 3:2, so a file holding one hashes differently across that boundary.
/// - The Style IS covered where an edit writes it (4.48): the text positions `SetTextPlacementStyle` (intent 99)
///   writes, `style.textPlacement[role].positionAbove` / `positionBelow`, by occupants — tag 141 above and 142 below,
///   each followed by the role's raw value and the two coordinates, in `TextPlacementRole` order — and fed after the
///   system lane, so a Style holding no position feeds the bytes it always did. A position with a non-finite
///   coordinate feeds nothing, since no save writes it. A score read from a MuseScore 4 `.mscz` holds a position for
///   most roles and sides (MuseScore writes every style value into `score_style.mss`, defaults included), so such a
///   score hashes differently across that boundary. Not covered: the role's `placement` (no edit writes it, and the
///   decoder does not read MuseScore's integer form of it yet, so a version that fixed that would disagree with one
///   that could not) and every other `ScoreStyle` field — spatium, page layout and chrome, swing, aligns — none of
///   which an edit writes.
/// - A part's transposition IS covered where an edit writes it (since 4.49.0): `Instrument.transposeDiatonic` and
///   `transposeChromatic`, which `SetPartTransposition` (intent 100) writes, by occupants — tag 143 for a part whose
///   pair is not (0, 0), followed by the part's index, the diatonic steps and the semitones — fed after the Style, so a
///   score with no transposing part feeds the bytes it always did. A score holding a transposing part (a B♭ clarinet
///   read from an `.mscz`, say) therefore hashes differently across that boundary. Not covered: the rest of the
///   `Instrument` — no edit writes it.
/// - Not covered on a text: the `offset` and `autoplace` `SetTextOffset` / `SetTextAutoplace` (intents 82 / 83)
///   write, deliberately (`ElementPropertyFingerprintTests` pins it): most MuseScore files author an `<offset>`, and
///   hashing it would move them all. So a host's "set as score default", a Style write plus clearing the text's own
///   offset, is seen only by its Style half: a mirror that missed the offset half still agrees.
/// - The walk's own shape: it emits a flat sequence of staff blocks with no part/staff-count delimiter, so two
///   scores whose staves are grouped into parts differently — but which total the same number of staves — hash
///   identically.
///
/// Apart from a text's offset and auto-place, nothing this list leaves out is reachable by any `EditIntent` this
/// package accepts today; either way the walk's contract still holds: a difference it cannot see is a missed
/// detection, never a false alarm. But that contract is only as good as this list — the next edit command that
/// touches one of these fields must add it here, not assume it already is.
extension Score {
    public var stableFingerprint: Int64 {
        var hash = FNV1a()
        for part in parts {
            for staff in part.staves {
                hash.combine(staff.measures.count)
                for measure in staff.measures {
                    hash.combine(measure.actualLength)
                    hash.combine(measure.irregular)
                    hash.combineFlags(measure) // by occupants — feeds nothing for a default measure
                    hash.combine(measure.voices.count)
                    for voice in measure.voices {
                        hash.combine(voice.elements.count)
                        for element in voice.elements {
                            hash.combine(element)
                        }
                        let tupletSpans = voice.tupletSpans
                        hash.combine(tupletSpans.count)
                        for tuplet in tupletSpans {
                            hash.combine(tuplet.actualNotes)
                            hash.combine(tuplet.normalNotes)
                            hash.combine(tuplet.startIndex)
                            hash.combine(tuplet.endIndex)
                        }
                    }
                }
            }
        }
        hash.combineSystemLane(systemMeasures.values)
        // Last, and by occupants: a score whose Style holds no text position feeds exactly the bytes it did before.
        hash.combineOccupied(style.textPlacement)
        // After the Style, and by occupants: a score with no transposing part feeds exactly the bytes it did before.
        hash.combineOccupiedTranspositions(parts)
        return Int64(bitPattern: hash.value)
    }
}

extension FNV1a {
    /// Feeds `Score.systemMeasures` by its OCCUPANTS rather than by its length: a score built in memory leaves the
    /// array empty, while the same score parsed from MSCX carries one (usually empty) `SystemMeasure` per bar, and a
    /// walk that hashed `systemMeasures.count` would call those two spellings of the same score different. Every
    /// element carries its own measure index instead, so an empty lane and an absent one feed identical bytes while a
    /// tempo that moved between bars — which is exactly what a re-bar does to one — still shows.
    ///
    /// The total element count goes in first for the reason `combine(_ string:)` is length-prefixed: without it two
    /// adjacent elements could blur into one, and the lane is the last thing the walk feeds, so nothing else would
    /// delimit it.
    fileprivate mutating func combineSystemLane(_ systemMeasures: [SystemMeasure]) {
        var elementCount = 0
        for systemMeasure in systemMeasures {
            elementCount += systemMeasure.elements.count
        }
        combine(elementCount)
        for (measureIndex, systemMeasure) in systemMeasures.enumerated() {
            for positioned in systemMeasure.elements {
                combine(measureIndex)
                combine(positioned.position.offset)
                combine(positioned.originalStaff)
                combine(positioned.element)
            }
        }
    }
}
