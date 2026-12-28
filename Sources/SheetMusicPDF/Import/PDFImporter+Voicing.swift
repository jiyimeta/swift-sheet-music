#if canImport(CoreGraphics)
    import CoreGraphics
#endif
import Foundation
import SheetMusicCore

extension PDFImporter {
    /// Assign rhythm elements to voices based on coincident x-onsets and
    /// stem direction / y-position. Single-voice when no two elements
    /// begin at (near) the same x position; otherwise split into voice 1 /
    /// voice 2 with stem direction (or rest y-position) deciding placement.
    /// Voice 3+ collisions collapse into voice 1 with a warning
    /// diagnostic at this measure's location.
    ///
    /// Voicing does not consult beam groups: every `RhythmElement`
    /// is treated as its own rhythmic unit.
    static func assignVoices(
        elements: [RhythmElement],
        measureXRange: ClosedRange<CGFloat>,
        timeSignature: TimeSignature,
        staffMidY: CGFloat,
        diagnostics: ((PDFImportDiagnostic) -> Void)? = nil,
        report: PDFImportReportCollector? = nil,
        location: String = "",
    ) -> [Voice] {
        guard !elements.isEmpty else { return [] }
        // A measure is two-voice only when two elements share an x ONSET
        // — i.e. they begin at (near) the same horizontal position, the
        // visual signature of two simultaneous voices. A single melodic
        // line never stacks two onsets at the same x.
        //
        // The previous trigger — temporal-interval overlap from estimated
        // durations — fired spuriously: beam-based durations were not yet
        // decoded then, so every beamed run read as `.quarter`, inflating each
        // note's estimated width so x-adjacent notes "overlapped" and a
        // single melodic line scattered across two voices (observed: 116
        // phantom two-voice measures and 245 measures with an empty voice 0
        // against a score that is entirely single-voice). Coincident x
        // onset is the robust, duration-independent signal.
        // Permutation shared with the geometry collector (`voiceAssignment`)
        // so the side-car's element indices always match the voices built
        // here. A two-voice measure always emits exactly two voices (the
        // second may be empty), matching A's indexing.
        let bar = barLength(of: timeSignature)
        let placements = voiceAssignment(elements: elements, staffMidY: staffMidY, barLength: bar)
        let voiceCount = hasCoincidentOnset(elements) || wholeRestBesideNotes(elements, barLength: bar) != nil ? 2 : 1
        var ordered = [[(position: Int, element: RhythmElement)]](
            repeating: [], count: voiceCount,
        )
        for (i, p) in placements.enumerated() {
            ordered[p.voice].append((p.position, elements[i]))
        }
        return ordered.map { bucket -> Voice in
            var elems: [VoiceElement] = []
            var ratios: [(normal: Int, actual: Int)?] = []
            var occupied: Set<RoundedX> = []
            for (_, u) in bucket.sorted(by: { $0.position < $1.position }) {
                let key = RoundedX(u.x)
                if occupied.contains(key) {
                    emitVoice3Warning(diagnostics, report: report, location: location)
                }
                if let gap = u.hiddenGapBefore {
                    elems.append(.locationShift(delta: gap))
                    ratios.append(nil)
                }
                elems.append(.chord(u.chord))
                ratios.append(u.tupletRatio)
                occupied.insert(key)
            }
            return Voice(elements: elems, tuplets: tuplets(from: ratios))
        }
    }

    /// Groups consecutive same-ratio members into `Tuplet` spans.
    ///
    /// A scaled duration alone is not enough: the MSCX encoder un-scales a member through its enclosing `Tuplet`, and
    /// a member with no tuplet around it falls back to `<durationType>measure</durationType>` — a form the Chord
    /// decoder rejects, so an exported score containing one cannot be reopened. Emitting the span also lets the layout
    /// engine draw the bracket and number the engraving shows.
    private static func tuplets(from ratios: [(normal: Int, actual: Int)?]) -> [Tuplet] {
        var out: [Tuplet] = []
        var index = 0
        while index < ratios.count {
            guard let ratio = ratios[index] else {
                index += 1
                continue
            }
            var end = index
            while end + 1 < ratios.count,
                  let next = ratios[end + 1],
                  next == ratio
            {
                end += 1
            }
            out.append(Tuplet(
                normalNotes: ratio.normal,
                actualNotes: ratio.actual,
                startIndex: index,
                endIndex: end,
            ))
            index = end + 1
        }
        return out
    }

    /// Pure permutation `assignVoices` applies, exposed so the geometry
    /// collector can learn each element's final (voiceIndex, position)
    /// without re-deriving the value path. One entry per input element, in
    /// INPUT order; uses the same `hasCoincidentOnset` / `voiceFor`
    /// decisions `assignVoices` uses, so the two never disagree.
    ///
    /// `barLength` (`barLength(of:)`) must be the bar `assignVoices` is given, for the same reason; `nil` never
    /// splits off a whole rest (`wholeRestBesideNotes`).
    static func voiceAssignment(
        elements: [RhythmElement], staffMidY: CGFloat, barLength: Fraction?,
    ) -> [(voice: Int, position: Int)] {
        guard !elements.isEmpty else { return [] }
        if hasCoincidentOnset(elements) {
            var result = [(voice: Int, position: Int)](
                repeating: (0, 0), count: elements.count,
            )
            var counts = [0, 0]
            // voiceFor == 1 (stem-up / high) → voice index 0 (v1);
            // else → voice index 1 (v2). Mirrors the [v1, v2] order.
            let voices = separatingCoincidentStemlessNotes(
                elements,
                voices: separatingCoincidentRests(
                    elements, voices: elements.map { voiceFor($0, staffMidY: staffMidY) == 1 ? 0 : 1 },
                ),
            )
            for (i, v) in voices.enumerated() {
                result[i] = (v, counts[v])
                counts[v] += 1
            }
            return result
        }
        // Single voice: x-sorted into voice 0; position = rank in x. A whole rest the line cannot hold
        // (`wholeRestBesideNotes`) takes the voice its height gives it, and the line the other one.
        let split = wholeRestBesideNotes(elements, barLength: barLength)
        let restVoice = split.map { voiceFor(elements[$0], staffMidY: staffMidY) == 1 ? 0 : 1 } ?? 0
        let lineVoice = split == nil ? 0 : 1 - restVoice
        let order = elements.indices.sorted { elements[$0].x < elements[$1].x }
        var result = [(voice: Int, position: Int)](
            repeating: (0, 0), count: elements.count,
        )
        var counts = [0, 0]
        for inputIdx in order {
            let voice = inputIdx == split ? restVoice : lineVoice
            result[inputIdx] = (voice, counts[voice])
            counts[voice] += 1
        }
        return result
    }

    /// Where each element lands in its voice's element list as `assignVoices` builds it: its position, plus one for
    /// every hidden gap (`hiddenGapBefore`) written as a `.locationShift` up to and including its own. One entry per
    /// input element, in input order.
    static func voiceElementIndices(
        elements: [RhythmElement], placements: [(voice: Int, position: Int)],
    ) -> [Int] {
        placements.map { placement in
            placement.position + zip(elements, placements).count { element, other in
                other.voice == placement.voice && other.position <= placement.position
                    && element.hiddenGapBefore != nil
            }
        }
    }

    /// The bar `timeSignature` gives, in whole notes; `nil` for a signature `Fraction` cannot hold.
    static func barLength(of timeSignature: TimeSignature) -> Fraction? {
        guard timeSignature.numerator > 0, timeSignature.denominator > 0 else { return nil }
        return Fraction(numerator: timeSignature.numerator, denominator: timeSignature.denominator)
    }

    /// The index of a measure's one whole rest when, laid in one line with its notes, it would run the line past the
    /// bar. MuseScore centres a voice's measure rest in the bar, at no note's x, so the measure read as one voice and
    /// the rest was laid among the other voice's notes, every note after it a bar late: on
    /// `Radioactive`'s drum staff the hands rest a bar over a kick-and-snare line (13 bars, 120 notes in the corpus).
    ///
    /// Only when the line overflows: a whole rest beside a half in 6/4 is that bar's own line. A `.measure` rest counts
    /// as whole, as the reconciliation pass that sets it does, so the placement it is given matches the one before.
    static func wholeRestBesideNotes(_ elements: [RhythmElement], barLength: Fraction?) -> Int? {
        guard let barLength, elements.contains(where: { !$0.isRest }) else { return nil }
        let wholeRests = elements.indices.filter {
            elements[$0].isRest && [NoteDuration.whole, .measure].contains(elements[$0].chord.duration)
        }
        guard wholeRests.count == 1 else { return nil }
        let line = elements.reduce(Fraction(numerator: 0, denominator: 1)) { $0 + elementFraction($1) }
        let over = line - barLength
        return over.numerator * over.denominator > 0 ? wholeRests[0] : nil
    }

    /// A rest that begins at a note's x is in the other voice than that note — one voice cannot hold both at one
    /// onset — but the stem / rest rule can still file the two together. A drum line beamed under the staff has its
    /// stems down (voice 2 by stem) while the other voice's rests sit under the staff too (voice 2 by height), so
    /// every element landed in voice 2 and the rests were laid end to end with the notes: on `So_Obvious` each half
    /// rest pushed the next beat's notes back by a half.
    ///
    /// Each rest standing at the x of a note in its own voice moves to the other voice, when that voice has nothing
    /// at that x; the notes keep the voice their stems give them. A rest at no note's x stays with the notes, as a rest
    /// inside their line. The other voice need not be empty: on a raster page of the same `So_Obvious` bars the
    /// crash over the line read stem-up, so voice 1 held it, and the half rest after it still sat in the down line.
    static func separatingCoincidentRests(_ elements: [RhythmElement], voices: [Int]) -> [Int] {
        var out = voices
        for i in elements.indices where elements[i].isRest {
            let coincident = elements.indices.filter {
                $0 != i && abs(elements[$0].x - elements[i].x) < coincidentOnsetTolerance
            }
            guard coincident.contains(where: { voices[$0] == voices[i] && !elements[$0].isRest }),
                  !coincident.contains(where: { voices[$0] != voices[i] })
            else { continue }
            out[i] = 1 - voices[i]
        }
        return out
    }

    /// A stemless note — a whole note — that begins at a stemmed note's x is in the other voice than that note, for
    /// the same reason as a rest (`separatingCoincidentRests`): the stem decides the stemmed note's voice, while the
    /// stemless one's comes only from its height, which says nothing about the other voice. On a drum staff a crash
    /// held as a whole note stands beside the stem-up line it sounds under; when its height also said voice 1, the
    /// two were laid end to end and the crash started after the line's first note.
    ///
    /// The stemless note moves only when the other voice has nothing at that x — with three elements at one onset
    /// there is no voice left to give it.
    static func separatingCoincidentStemlessNotes(_ elements: [RhythmElement], voices: [Int]) -> [Int] {
        var out = voices
        for i in elements.indices where !elements[i].isRest && elements[i].stemDirection == nil {
            let coincident = elements.indices.filter {
                $0 != i && abs(elements[$0].x - elements[i].x) < coincidentOnsetTolerance
            }
            let besideAStemmedNote = coincident.contains {
                out[$0] == out[i] && !elements[$0].isRest && elements[$0].stemDirection != nil
            }
            guard besideAStemmedNote, !coincident.contains(where: { out[$0] != out[i] }) else { continue }
            out[i] = 1 - out[i]
        }
        return out
    }

    /// How close in x, in points, two elements' onsets are to count as one (see `hasCoincidentOnset`).
    static let coincidentOnsetTolerance: CGFloat = 3

    /// True when two distinct elements begin at (near) the same x. A
    /// notehead and its own chord-mates already collapsed into one
    /// `RhythmElement` upstream, so two elements at the same x genuinely
    /// represent two voices sounding together. Tolerance ~half a notehead
    /// (3pt) absorbs PDF coordinate jitter.
    private static func hasCoincidentOnset(_ elements: [RhythmElement]) -> Bool {
        let xs = elements.map(\.x).sorted()
        for i in 1 ..< xs.count where abs(xs[i] - xs[i - 1]) < coincidentOnsetTolerance {
            return true
        }
        return false
    }

    private static func emitVoice3Warning(
        _ diagnostics: ((PDFImportDiagnostic) -> Void)?,
        report: PDFImportReportCollector?,
        location: String,
    ) {
        report?.update { $0.collapsedVoices += 1 }
        diagnostics?(PDFImportDiagnostic(
            severity: .warning,
            location: location,
            message: "Voice 3+ collapsed into voice 1/2",
        ))
    }
}

// MARK: - Voice placement

extension PDFImporter {
    private static func voiceFor(
        _ element: RhythmElement, staffMidY: CGFloat,
    ) -> Int {
        if element.isRest {
            return element.y > staffMidY ? 1 : 2
        }
        switch element.stemDirection {
        case .up: return 1
        case .down: return 2
        case .none: return element.y > staffMidY ? 1 : 2
        }
    }
}

// MARK: - Helpers

extension PDFImporter {
    /// Round x to the nearest point so coincident-but-jittered glyph
    /// positions hash to the same bucket when checking for voice
    /// collisions.
    fileprivate struct RoundedX: Hashable {
        let value: Int
        init(_ x: CGFloat) {
            value = Int((x * 2).rounded())
        }
    }
}
