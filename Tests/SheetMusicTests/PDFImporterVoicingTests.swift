#if SHEET_MUSIC_HAS_APPLE_PLATFORM_TEST_SUPPORT
    import CoreGraphics
    import Foundation
    @testable import SheetMusicCore
    @testable import SheetMusicPDF
    import Testing

    struct PDFImporterVoicingTests {
        // MARK: - Fixtures

        private func element(
            x: CGFloat,
            y: CGFloat,
            duration: NoteDuration,
            stem: StemDirection? = .up,
            midi: Int = 60,
        ) -> RhythmElement {
            let note = Note(pitch: midi, tpc: 14)
            return RhythmElement(
                chord: Chord(duration: duration, notes: [note]),
                x: x,
                y: y,
                stemDirection: stem,
                beamGroup: nil,
            )
        }

        private func rest(
            x: CGFloat, y: CGFloat, duration: NoteDuration,
        ) -> RhythmElement {
            RhythmElement(
                chord: Chord(duration: duration, notes: []),
                x: x,
                y: y,
                stemDirection: nil,
                beamGroup: nil,
            )
        }

        private let xRange: ClosedRange<CGFloat> = 50 ... 550
        private let four4 = TimeSignature(numerator: 4, denominator: 4)
        private let staffMidY: CGFloat = 500

        // MARK: - Tests

        @Test func sequentialQuartersAreOneVoice() {
            // 4 quarters in 4/4. xRange spans 500 px → 125 px per quarter,
            // so elements must be spaced at least 125 px apart for the
            // intervals to be disjoint.
            let elements = [
                element(x: 50, y: 500, duration: .quarter),
                element(x: 175, y: 500, duration: .quarter),
                element(x: 300, y: 500, duration: .quarter),
                element(x: 425, y: 500, duration: .quarter),
            ]
            let voices = PDFImporter.assignVoices(
                elements: elements,
                measureXRange: xRange,
                timeSignature: four4,
                staffMidY: staffMidY,
            )
            #expect(voices.count == 1)
            #expect(voices[0].elements.count == 4)
        }

        @Test func overlappingNotesAreMultiVoice() {
            // Half (stem-up) at x=100 covers 0..2 quarters; quarter
            // (stem-down) at x=100 starts at 0 — they overlap.
            let half = element(x: 100, y: 500, duration: .half, stem: .up)
            let quarter = element(x: 100, y: 500, duration: .quarter, stem: .down)
            let voices = PDFImporter.assignVoices(
                elements: [half, quarter],
                measureXRange: xRange,
                timeSignature: four4,
                staffMidY: staffMidY,
            )
            #expect(voices.count == 2)
            #expect(voices[0].elements == [.chord(half.chord)])
            #expect(voices[1].elements == [.chord(quarter.chord)])
        }

        @Test func stemDirectionDecidesVoice() {
            let up = element(x: 100, y: 500, duration: .quarter, stem: .up)
            let down = element(x: 100, y: 500, duration: .quarter, stem: .down)
            // Add a half-note stem-up at the same location to force overlap
            // (two coincident quarters alone would have identical intervals
            // and still trigger multi-voice; explicit overlap keeps the
            // intent obvious.)
            let voices = PDFImporter.assignVoices(
                elements: [up, down],
                measureXRange: xRange,
                timeSignature: four4,
                staffMidY: staffMidY,
            )
            #expect(voices.count == 2)
            #expect(voices[0].elements == [.chord(up.chord)])
            #expect(voices[1].elements == [.chord(down.chord)])
        }

        @Test func aHighRestAtAStemUpNotesXTakesTheOtherVoice() {
            // Multi-voice trigger: stem-up half + rest at same x. The rest sits above the staff midline, which alone
            // would say voice 1 — the half's voice. One voice cannot hold both at one onset, so the rest moves to
            // voice 2 and the half keeps the voice its stem gives it.
            let half = element(x: 100, y: 500, duration: .half, stem: .up)
            let r = rest(x: 100, y: 520, duration: .quarter)
            let voices = PDFImporter.assignVoices(
                elements: [half, r],
                measureXRange: xRange,
                timeSignature: four4,
                staffMidY: staffMidY,
            )
            #expect(voices.count == 2)
            #expect(voices[0].elements == [.chord(half.chord)])
            #expect(voices[1].elements == [.chord(r.chord)])
        }

        @Test func restBelowMidlineGoesToVoice2() {
            let half = element(x: 100, y: 500, duration: .half, stem: .up)
            let r = rest(x: 100, y: 480, duration: .quarter)
            let voices = PDFImporter.assignVoices(
                elements: [half, r],
                measureXRange: xRange,
                timeSignature: four4,
                staffMidY: staffMidY,
            )
            #expect(voices.count == 2)
            #expect(voices[0].elements == [.chord(half.chord)])
            #expect(voices[1].elements == [.chord(r.chord)])
        }

        @Test func stemlessHighChordVoice1() {
            // Two whole-note chords at same x, no stem, different y.
            let high = element(x: 100, y: 520, duration: .whole, stem: nil)
            let low = element(x: 100, y: 480, duration: .whole, stem: nil)
            let voices = PDFImporter.assignVoices(
                elements: [high, low],
                measureXRange: xRange,
                timeSignature: four4,
                staffMidY: staffMidY,
            )
            #expect(voices.count == 2)
            #expect(voices[0].elements == [.chord(high.chord)])
            #expect(voices[1].elements == [.chord(low.chord)])
        }

        @Test func voice1CollisionEmitsDiagnostic() {
            // Three coincident chords all wanting voice 1: stem-up + a
            // stemless-high + another stem-up. The 2nd-and-later voice-1
            // assignments at the same x trigger the warning.
            let up1 = element(x: 100, y: 500, duration: .quarter, stem: .up)
            let up2 = element(x: 100, y: 500, duration: .quarter, stem: .up, midi: 64)
            let down = element(x: 100, y: 500, duration: .quarter, stem: .down)
            var captured: [PDFImportDiagnostic] = []
            let voices = PDFImporter.assignVoices(
                elements: [up1, up2, down],
                measureXRange: xRange,
                timeSignature: four4,
                staffMidY: staffMidY,
                diagnostics: { captured.append($0) },
                location: "page 1, measure 1",
            )
            #expect(voices.count == 2)
            #expect(captured.contains { $0.severity == .warning })
        }

        /// A drum line beamed under the staff (every stem down) beside the other voice's half rests, also under the
        /// staff: stem and height both say voice 2 for everything. A rest at a note's x cannot share its voice, so
        /// the rests move out and the notes keep one unbroken line.
        @Test func aRestAtANotesXLeavesTheNotesVoice() {
            let firstRest = rest(x: 100, y: 470, duration: .half)
            let secondRest = rest(x: 300, y: 470, duration: .half)
            let notes = [100, 150, 200, 250, 300, 350, 400, 450].map {
                element(x: CGFloat($0), y: 495, duration: .eighth, stem: .down)
            }
            let voices = PDFImporter.assignVoices(
                elements: [firstRest] + notes + [secondRest],
                measureXRange: xRange,
                timeSignature: four4,
                staffMidY: staffMidY,
            )
            #expect(voices.count == 2)
            #expect(voices[0].elements == [.chord(firstRest.chord), .chord(secondRest.chord)])
            #expect(Array(voices[1].elements) == notes.map { VoiceElement.chord($0.chord) })
        }

        /// The same bars as a raster page reads them: the crash over the line comes out stem-up, so voice 1 holds it,
        /// and the half rest after it still sits under the staff at a note of the down line. It moves to the crash's
        /// voice, which has nothing at its x.
        @Test func aRestAtANotesXLeavesTheNotesVoiceWhenTheOtherVoiceHasNotes() {
            let crash = element(x: 100, y: 521, duration: .half, stem: .up, midi: 49)
            let r = rest(x: 300, y: 470, duration: .half)
            let notes = [100, 150, 200, 250, 300, 350, 400, 450].map {
                element(x: CGFloat($0), y: 495, duration: .eighth, stem: .down)
            }
            let voices = PDFImporter.assignVoices(
                elements: [crash] + notes + [r],
                measureXRange: xRange,
                timeSignature: four4,
                staffMidY: staffMidY,
            )
            #expect(voices.count == 2)
            #expect(voices[0].elements == [.chord(crash.chord), .chord(r.chord)])
            #expect(Array(voices[1].elements) == notes.map { VoiceElement.chord($0.chord) })
        }

        /// A rest where both voices already hold a note has no voice to go to, and stays where its height puts it.
        @Test func aRestStaysWhenBothVoicesHoldItsX() {
            let up = element(x: 100, y: 510, duration: .half, stem: .up)
            let down = element(x: 100, y: 490, duration: .half, stem: .down)
            let r = rest(x: 100, y: 470, duration: .half)
            let voices = PDFImporter.assignVoices(
                elements: [up, down, r],
                measureXRange: xRange,
                timeSignature: four4,
                staffMidY: staffMidY,
            )
            #expect(voices[0].elements == [.chord(up.chord)])
            #expect(voices[1].elements == [.chord(down.chord), .chord(r.chord)])
        }

        /// A rest at no note's x stays in the notes' line — it is a rest inside that voice, and moving it would pull
        /// the notes after it forward.
        @Test func aRestBetweenTheNotesStaysInTheirVoice() {
            let coincident = rest(x: 100, y: 470, duration: .half)
            let inner = rest(x: 225, y: 495, duration: .eighth)
            let first = element(x: 100, y: 495, duration: .eighth, stem: .down)
            let last = element(x: 350, y: 495, duration: .eighth, stem: .down)
            let voices = PDFImporter.assignVoices(
                elements: [coincident, first, inner, last],
                measureXRange: xRange,
                timeSignature: four4,
                staffMidY: staffMidY,
            )
            #expect(voices[0].elements == [.chord(coincident.chord)])
            #expect(voices[1].elements == [.chord(first.chord), .chord(inner.chord), .chord(last.chord)])
        }

        /// A crash held as a whole note above the staff's middle, beside a stem-up line: height says voice 1 for the
        /// whole note too, but it cannot share an onset with the line's first note, so it takes voice 2.
        @Test func aStemlessNoteAtAStemmedNotesXTakesTheOtherVoice() {
            let line = [100, 225, 350].map {
                element(x: CGFloat($0), y: 505, duration: .quarter, stem: .up)
            }
            let crash = element(x: 101, y: 515, duration: .whole, stem: nil, midi: 49)
            let voices = PDFImporter.assignVoices(
                elements: [line[0], crash, line[1], line[2]],
                measureXRange: xRange,
                timeSignature: four4,
                staffMidY: staffMidY,
            )
            #expect(voices.count == 2)
            #expect(Array(voices[0].elements) == line.map { VoiceElement.chord($0.chord) })
            #expect(voices[1].elements == [.chord(crash.chord)])
        }

        /// With both voices already at that onset, there is no voice left to give the stemless note: it stays where
        /// its height put it.
        @Test func aStemlessNoteStaysWhenBothVoicesHoldItsX() {
            let up = element(x: 100, y: 505, duration: .quarter, stem: .up)
            let down = element(x: 100, y: 495, duration: .quarter, stem: .down, midi: 36)
            let whole = element(x: 100, y: 515, duration: .whole, stem: nil, midi: 49)
            let voices = PDFImporter.assignVoices(
                elements: [up, down, whole],
                measureXRange: xRange,
                timeSignature: four4,
                staffMidY: staffMidY,
            )
            #expect(voices[0].elements == [.chord(up.chord), .chord(whole.chord)])
            #expect(voices[1].elements == [.chord(down.chord)])
        }

        /// One voice's measure rest is centred in the bar, at none of the other voice's onsets, so nothing marks the
        /// measure as two voices — but the notes already fill the bar, and laid in their line the rest put every note
        /// after it a bar late. It takes the voice its height gives it, and the notes keep one unbroken line.
        @Test func aWholeRestTheLineCannotHoldTakesItsOwnVoice() {
            let notes = [100, 160, 220, 280, 340, 400, 460, 520].map {
                element(x: CGFloat($0), y: 495, duration: .eighth, stem: .down, midi: 36)
            }
            let measureRest = rest(x: 300, y: 505, duration: .whole)
            let elements = Array(notes[..<3]) + [measureRest] + Array(notes[3...])
            let voices = PDFImporter.assignVoices(
                elements: elements,
                measureXRange: xRange,
                timeSignature: four4,
                staffMidY: staffMidY,
            )
            #expect(voices.count == 2)
            #expect(voices[0].elements == [.chord(measureRest.chord)])
            #expect(Array(voices[1].elements) == notes.map { VoiceElement.chord($0.chord) })
        }

        /// In a bar longer than a whole note the whole rest can be the line's own: 6/4 written whole rest + half.
        @Test func aWholeRestThatFitsTheBarStaysInTheLine() {
            let wholeRest = rest(x: 150, y: 505, duration: .whole)
            let half = element(x: 400, y: 495, duration: .half, stem: .down)
            let voices = PDFImporter.assignVoices(
                elements: [half, wholeRest],
                measureXRange: xRange,
                timeSignature: TimeSignature(numerator: 6, denominator: 4),
                staffMidY: staffMidY,
            )
            #expect(voices.count == 1)
            #expect(voices[0].elements == [.chord(wholeRest.chord), .chord(half.chord)])
        }
    }
#endif
