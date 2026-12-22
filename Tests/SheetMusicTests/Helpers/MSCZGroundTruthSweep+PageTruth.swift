#if SHEET_MUSIC_HAS_APPLE_PLATFORM_TEST_SUPPORT
    @testable import SheetMusicCore
    @testable import SheetMusicPDF

    /// The page-faithful score: the truth a perfect reader of the PAGE would produce, as against the sounding truth the
    /// `.mscz` holds.
    ///
    /// Two things a score knows are not on its page, so no reading can recover them and the sounding truth counts them
    /// as misses whatever the importer does:
    ///
    /// - A transposing part's sound. The PDF prints written pitch and the importer sets no transposition, and the page
    ///   does not say which part transposes: in the corpus, parts named just "Bass" are 20 transposing against 109 not,
    ///   and the two populations' written registers overlap (a transposing and a non-transposing bass both sit at a
    ///   written mean of 45.9). So the expected pitch is the written one, except where the page does carry the cue:
    ///   an octave-transposing part printed with the decorated bass clef (`F8va`), which `disambiguateF8vaClef` reads
    ///   at its sound on purpose.
    /// - Which of the drums that share a staff position and notehead was meant (acoustic bass drum 35 against bass drum
    ///   36, hi-mid tom 48 against high tom 50, …). The expected pitch is the one the importer reads at the place the
    ///   score's own drumset draws the note.
    ///
    /// The expected pitch comes from the truth file alone, never from the reading (a best-of-two-truths score would
    /// credit a reader that drops the clef's "8"). The sounding score stays beside it in every row and summary: the gap
    /// between the two is what the importer does not recover, and `transposed` / `drums` count the notes in it.
    struct MSCZPageTruth {
        var score: Score
        /// Staves of transposing parts whose expected pitch is the written one, and their notes.
        var transposed = MSCZStaffNoteCount()
        /// Percussion staves with a note whose expected drum differs from the one written, and those notes.
        var drums = MSCZStaffNoteCount()

        /// True when the page-faithful truth is the sounding one.
        var isSounding: Bool {
            transposed.notes == 0 && drums.notes == 0
        }
    }

    struct MSCZStaffNoteCount: Equatable {
        var staves = 0
        var notes = 0

        static func += (lhs: inout Self, rhs: Self) {
            lhs.staves += rhs.staves
            lhs.notes += rhs.notes
        }
    }

    /// The page-faithful side of a sweep's totals.
    struct MSCZPageTotals {
        var notes = ScoreSemanticMetrics.FullNoteCounts()
        var transposed = MSCZStaffNoteCount()
        var drums = MSCZStaffNoteCount()
    }

    extension MSCZGroundTruthSweep {
        static func pageTruth(_ score: Score) -> MSCZPageTruth {
            var score = score
            var transposed = MSCZStaffNoteCount()
            var drums = MSCZStaffNoteCount()
            score.parts.mapValues { part in
                var part = part
                let instrument = part.instrument
                part.staves.mapValues { staff in
                    var staff = staff
                    let percussion = staff.group == "percussion"
                    let chromatic = percussion || keepsSound(staff, chromatic: instrument.transposeChromatic)
                        ? 0 : instrument.transposeChromatic
                    let changed = remapPitches(in: &staff) { note, duration in
                        percussion
                            ? pageDrum(note, duration: duration, drumset: instrument.drumset) : note.pitch - chromatic
                    }
                    if changed > 0 {
                        percussion
                            ? (drums += MSCZStaffNoteCount(staves: 1, notes: changed))
                            : (transposed += MSCZStaffNoteCount(staves: 1, notes: changed))
                    }
                    return staff
                }
                return part
            }
            return MSCZPageTruth(score: score, transposed: transposed, drums: drums)
        }

        /// `read` scored against the page-faithful truth of `truth`, the sounding score reused when the two truths are
        /// one. A reading that threw (`read == nil`) counts the page truth's notes with nothing read.
        static func pageScore(
            _ truth: Score, read: Score?, sounding: ScoreSemanticMetrics.FullNoteCounts,
        ) -> (counts: ScoreSemanticMetrics.FullNoteCounts, truth: MSCZPageTruth) {
            let page = pageTruth(truth)
            guard let read else { return (.init(truth: ScoreSemanticMetrics.fullNoteTotal(page.score)), page) }
            guard !page.isSounding else { return (sounding, page) }
            return (ScoreSemanticMetrics.fullNoteEvaluation(truth: page.score, read: read).counts, page)
        }

        /// The rows' and the summary's page-faithful fields.
        static func pageDetail(_ counts: ScoreSemanticMetrics.FullNoteCounts, truth: MSCZPageTruth) -> String {
            "pageStrict=\(counts.strict) pageF1=\(counts.strictF1.map { String(format: "%.4f", $0) } ?? "n/a") "
                + "transposed=\(truth.transposed.staves)/\(truth.transposed.notes) "
                + "drums=\(truth.drums.staves)/\(truth.drums.notes)"
        }

        static func pageSummary(_ page: MSCZPageTotals) -> String {
            func ratio(_ matched: Int, _ compared: Int) -> String {
                compared > 0 ? String(format: "%.4f", Double(matched) / Double(compared)) : "n/a"
            }
            let notes = page.notes
            return "pageTruth=\(notes.truth) pageRead=\(notes.read) pageStrict=\(notes.strict) "
                + "pageRecall=\(ratio(notes.strict, notes.truth)) pagePrecision=\(ratio(notes.strict, notes.read)) "
                + "pageF1=\(ratio(2 * notes.strict, notes.truth + notes.read)) "
                + "transposedStaves=\(page.transposed.staves) transposedNotes=\(page.transposed.notes) "
                + "drumStaves=\(page.drums.staves) drumNotes=\(page.drums.notes)"
        }

        /// An octave-transposing staff written with the decorated bass clef sounds where the page puts it: the clef's
        /// +12 cancels the instrument's −12, and the importer reads it there.
        private static func keepsSound(_ staff: SheetMusicCore.Staff, chromatic: Int) -> Bool {
            guard chromatic == -12 else { return chromatic == 0 }
            return staff.measures.contains { measure in
                measure.voices.contains { voice in
                    voice.elements.contains { element in
                        guard case let .clef(clef) = element else { return false }
                        return clef.transposingClefType == "F8va"
                    }
                }
            }
        }

        /// The drum the importer reads where the score's drumset draws `note`: its line, and a cross or a round
        /// notehead. A drum the kit does not list keeps its key.
        private static func pageDrum(_ note: Note, duration: NoteDuration, drumset: [Int: DrumsetEntry]) -> Int {
            guard let entry = drumset[note.pitch] else { return note.pitch }
            let head = note.headType ?? entry.head
            let isX = crossHeadGroups.contains(head) || head == "custom" && entry.noteheads.map {
                crossGlyphs.contains(customGlyph($0, for: duration))
            } == true
            return PDFImporter.percussionMidi(stepsAbove: 8 - entry.line, isX: isX)
        }

        /// The MuseScore head groups whose glyphs the importer reads as a cross head (`smuflSemantic`): the plain X,
        /// the circled X a GM kit gives its open hi-hat, and the X in a hollow head. Taken for round heads, the
        /// circled X expected a tom where the importer reads a hi-hat: `Fanfare`'s 195 open hi-hats, in both copies.
        private static let crossHeadGroups: Set = ["cross", "xcircle", "withx"]

        /// The X noteheads, which the importer reads as a cross head (`smuflSemantic`).
        private static let crossGlyphs: Set = [
            "noteheadXBlack", "noteheadXHalf", "noteheadXWhole", "noteheadCircleX", "noteheadVoidWithX",
        ]

        /// The glyph MuseScore's custom head group draws for a note of `duration`: the kit's quarter glyph for every
        /// black notehead (`Problem`'s claves draw `noteheadXBlack` for their eighths). A tuplet member, whose value
        /// names no plain duration, is taken for a black one.
        private static func customGlyph(_ heads: DrumsetNoteheads, for duration: NoteDuration) -> String {
            switch duration.baseAndDots()?.base {
            case .long, .breve: heads.breve
            case .whole: heads.whole
            case .half: heads.half
            default: heads.quarter
            }
        }

        /// Every note of `staff` given the pitch `pitch` returns. Returns how many notes changed.
        private static func remapPitches(
            in staff: inout SheetMusicCore.Staff, _ pitch: (Note, NoteDuration) -> Int,
        ) -> Int {
            var changed = 0
            for measure in staff.measures.indices {
                for voice in staff.measures[measure].voices.indices {
                    staff.measures[measure].voices[voice].elements.mapValues { element in
                        guard case var .chord(chord) = element else { return element }
                        chord.notes.mapValues { note in
                            var note = note
                            let page = pitch(note, chord.duration)
                            if page != note.pitch { changed += 1 }
                            note.pitch = page
                            return note
                        }
                        return .chord(chord)
                    }
                }
            }
            return changed
        }
    }
#endif
