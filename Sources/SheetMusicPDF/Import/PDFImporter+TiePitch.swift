import Foundation
import SheetMusicCore

// TIE-PITCH PROPAGATION. A conservative, monotonic post-pass that fixes a
// tied-back note whose pitch was decoded WITHOUT the accidental that the
// tie carries forward from its source note.
//
// Why this is needed: pitch is decoded per measure, with measure-local
// accidental semantics (PDFImporter+Pitch). A note tied across a barline
// (or from an earlier note within the bar) inherits its predecessor's
// pitch — including any accidental — but MuseScore does NOT redraw the
// accidental on the continuation note, so the per-measure decoder, seeing
// no accidental and no key-signature alteration on that step, reads the
// natural pitch. Example: ギブス p0 m10 n0 is tied back from m9's E♭4
// (63); with no flat glyph in m10 the decoder read E♮4 (64).
//
// The tie geometry itself is already recovered correctly (the tie-forward
// / tie-back flags on A and B agree), so the fix is purely to make a
// tied-back note's pitch equal the pitch of the note it is tied FROM — the
// musical invariant that defines a tie. Two consecutive notes of a tie
// chain are adjacent in their voice's note sequence, so walking each
// voice's notes in order and copying the source pitch onto each tied-back
// continuation is exact.
//
// Monotonicity: a tied-back note whose decoded pitch ALREADY equals its
// source's (the common case — the accidental was visible, or none was
// needed) is left byte-identical. Only a genuine mismatch is repaired, and
// only by adopting the source pitch, so no correctly-decoded pitch can
// regress.

extension PDFImporter {
    /// Propagate pitch (and tpc) along tie chains across every staff of the
    /// assembled parts. See file header for the rationale and invariants.
    static func propagateTiePitches(parts: inout [Part]) {
        for pi in parts.indices {
            for si in parts[pi].staves.indices {
                parts[pi].staves.updateValue(at: si) { staffValue in
                    propagateTiePitches(staff: &staffValue)
                }
            }
        }
    }

    /// Propagate tie pitches within one staff, independently per voice
    /// index. A tie lives in a single voice, so the continuation note is the
    /// next note in that voice's cross-measure sequence.
    private static func propagateTiePitches(staff: inout SheetMusicCore.Staff) {
        // Maximum voice count across the staff's measures.
        let voiceCount = staff.measures.map(\.voices.count).max() ?? 0
        for vi in 0 ..< voiceCount {
            propagateTiePitches(staff: &staff, voiceIndex: vi)
        }
    }

    /// Address of one note-bearing chord within a staff: (measure, voice,
    /// element). Used to mutate the chord in place after walking the
    /// sequence.
    private struct ChordAddress {
        var measure: Int
        var voice: Int
        var element: Int
    }

    private static func propagateTiePitches(
        staff: inout SheetMusicCore.Staff, voiceIndex vi: Int,
    ) {
        // Collect, in temporal order, the addresses of note-bearing chords
        // in this voice across all measures.
        var sequence: [ChordAddress] = []
        for (mi, measure) in staff.measures.enumerated() {
            guard vi < measure.voices.count else { continue }
            for (ei, el) in measure.voices[vi].elements.enumerated() {
                if case let .chord(c) = el, !c.notes.isEmpty {
                    sequence.append(ChordAddress(measure: mi, voice: vi, element: ei))
                }
            }
        }
        guard sequence.count >= 2 else { return }

        // Walk consecutive chords; when the earlier carries tie-forward notes
        // and the later tie-back notes, copy each source pitch onto its
        // continuation. A continuation pairs with the tied-forward note written
        // on its own staff step: the decoder reads the step right and misses
        // only the alteration, so the step survives the very error being
        // repaired. 私らしく's two- and four-note chords tied across a barline
        // lost their D♮ and E♮ to the key signature while only single notes
        // were paired. A single note on another step than its source keeps its
        // pitch too: a tie joins one step, so that curve was not one, and
        // pairing single notes outright cost ランデブー 6 notes and
        // Treasure_既存譜2 13 on their vector pages.
        for k in 0 ..< (sequence.count - 1) {
            guard let source = chord(staff: staff, at: sequence[k]),
                  source.notes.contains(where: { $0.tieForward != nil })
            else { continue }
            adoptPitches(staff: &staff, at: sequence[k + 1], from: source)
        }
    }

    private static func chord(staff: SheetMusicCore.Staff, at addr: ChordAddress) -> Chord? {
        guard case let .chord(c) = staff.measures[addr.measure].voices[addr.voice].elements[addr.element]
        else { return nil }
        return c
    }

    /// The written staff step of a note — letter and octave, ignoring the
    /// alteration — from its tpc (`(tpc + 1) % 7` walks F C G D A E B) and
    /// the octave its letter's natural pitch lies nearest.
    static func writtenStep(_ note: Note) -> Int {
        let letterByFifth = [3, 0, 4, 1, 5, 2, 6] // F C G D A E B → C D E F G A B
        let naturalSemitone = [0, 2, 4, 5, 7, 9, 11]
        let letter = letterByFifth[((note.tpc + 1) % 7 + 7) % 7]
        let octave = Int((Double(note.pitch - naturalSemitone[letter]) / 12).rounded())
        return octave * 7 + letter
    }

    /// Adopt the tied-forward source pitches + tpc onto the chord at `addr`'s
    /// tied-back notes, but ONLY where they differ (preserves byte-identity
    /// for the already-correct common case — the monotonicity guarantee).
    private static func adoptPitches(
        staff: inout SheetMusicCore.Staff,
        at addr: ChordAddress,
        from source: Chord,
    ) {
        guard var c = chord(staff: staff, at: addr) else { return }
        let sources = source.notes.filter { $0.tieForward != nil }
        var changed = false
        for idx in c.notes.indices {
            let current = c.notes[idx]
            // Guard against a false-positive tie (a slur misread as a tie)
            // clobbering a correctly-decoded pitch. A REAL tie continuation
            // never redraws an accidental, so a tied-back note that carries its
            // OWN written accidental (decoded from a paired accidental glyph)
            // already has the right pitch. Example: 群青 p3 m84's F♯♯3 (55)
            // carries its own double-sharp; a spurious tie would otherwise
            // overwrite it with the source's 54. Continuation notes that
            // genuinely need repair carry NO accidental (that is why the
            // decoder missed the tied pitch), so ギブス's repairs are unaffected.
            guard current.tieBack != nil, current.accidental == nil else { continue }
            let step = writtenStep(current)
            guard let from = sources.first(where: { writtenStep($0) == step }),
                  current.pitch != from.pitch || current.tpc != from.tpc
            else { continue }
            c.notes.updateNote(at: idx) { note in
                note.pitch = from.pitch
                note.tpc = from.tpc
            }
            changed = true
        }
        guard changed else { return }
        staff.measures[addr.measure].voices[addr.voice].elements.updateValue(at: addr.element) { $0 = .chord(c) }
    }
}
