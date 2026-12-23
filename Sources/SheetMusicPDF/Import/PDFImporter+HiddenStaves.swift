#if canImport(CoreGraphics)
    import CoreGraphics
#endif
import Foundation
import SheetMusicCore

// Routing the parts of an under-full system — one where MuseScore's "hide empty staves" left out the staves of the
// parts resting through it — to the reference slots they belong to, and the rests that keep a hidden part's measures
// in step with everyone else's. Split out of PDFImporter+AssembleParts.swift.

extension PDFImporter {
    /// What a part shows at the start of a system that says which part it is: the clef each staff opens with, its
    /// staff size, and the instrument name MuseScore prints in the left margin (a vector page only — the raster
    /// reader has no text).
    struct PartSignature: Equatable {
        var clefs: [String?]
        var spatium: CGFloat
        var name: String?
    }

    /// A reference part as the systems laid out like the reference show it: the clefs each of its staves opened with
    /// and every name printed beside it. Pooled over all those systems, not read off the reference alone, because
    /// MuseScore prints the long instrument names on the first system and the short ones after it.
    struct SlotProfile: Equatable {
        var clefs: [Set<String>]
        var spatium: CGFloat
        var names: Set<String>
    }

    /// For each system, the reference part each of its parts fills.
    ///
    /// A system with all the reference's staves, or one the reader split or grouped differently but with as many
    /// staves, keeps the identity map (`i → i`). An under-full system — fewer parts and fewer staves — keeps the order
    /// of the parts it shows, since hiding never reorders, but which parts it left out is decided by what its parts
    /// show (`alignedParts`), not by assuming the missing ones are at the bottom: on それが答えだ！0830 the parts
    /// resting through most of the song are the third and fourth of ten, so the old top-aligned prefix handed every
    /// part below them the slots of the parts above, and the drum staff, two slots up, made a pitched part a drum kit.
    static func systemPartMappings(
        systems: [ImportSystem], reference: ImportSystem, texts: [TextGlyph],
    ) -> [[Int]] {
        let sizes = reference.parts.map(\.staves.count)
        let total = sizes.reduce(0, +)
        let underFull = systems.map { $0.parts.count < sizes.count && totalStaves($0) < total }
        guard underFull.contains(true) else { return systems.map { Array(0 ..< $0.parts.count) } }
        let signatures = systems.map { partSignatures($0, texts: texts) }
        let fullLayout = systems.indices.filter { systems[$0].parts.map(\.staves.count) == sizes }
        let profiles = slotProfiles(signatures: fullLayout.map { signatures[$0] })
        var mappings: [[Int]] = []
        var shown: Set<Int>?
        var quiet: Set<Int> = []
        for index in systems.indices {
            let neighbors = [fullLayout.last { $0 < index }, fullLayout.first { $0 > index }]
                .compactMap(\.self).map { slotProfiles(signatures: [signatures[$0]]) }
            let mapping = underFull[index]
                ? alignedParts(
                    signatures[index], to: profiles, neighbors: neighbors, previouslyShown: shown,
                    previouslyQuiet: quiet,
                )
                : Array(0 ..< systems[index].parts.count)
            mappings.append(mapping)
            shown = Set(mapping.filter { $0 < sizes.count })
            quiet = Set(zip(systems[index].parts, mapping).filter { !endsPlaying($0.0) }.map(\.1))
        }
        return mappings
    }

    /// Whether any staff of `part` holds a notehead in its last measure (`quietEndCost`).
    static func endsPlaying(_ part: ImportPart) -> Bool {
        part.staves.contains { staff in
            staff.measures.last?.glyphs.contains { isNotehead($0.semantic) } == true
        }
    }

    /// The signature of each of a system's parts. A margin text (`marginNameTexts`) belongs to the part whose staves
    /// it sits nearest, within `instrumentNameReachInSpaces`; a part's name is its texts in reading order.
    static func partSignatures(_ system: ImportSystem, texts: [TextGlyph]) -> [PartSignature] {
        let spatium = referenceLineSpacing(system)
        let left = system.parts.flatMap(\.staves).map(\.staff.xRange.lowerBound).min() ?? 0
        let bands = system.parts.map { part -> ClosedRange<CGFloat> in
            let ys = part.staves.flatMap(\.staff.yLines)
            return (ys.min() ?? 0) ... (ys.max() ?? 0)
        }
        var names: [[TextGlyph]] = Array(repeating: [], count: system.parts.count)
        for text in marginNameTexts(texts, pageIndex: system.pageIndex, left: left) {
            let distances = bands.map { band -> CGFloat in
                let y = text.origin.y
                return band.contains(y) ? 0 : min(abs(y - band.lowerBound), abs(y - band.upperBound))
            }
            guard let nearest = distances.indices.min(by: { distances[$0] < distances[$1] }),
                  distances[nearest] <= instrumentNameReachInSpaces * spatium
            else { continue }
            names[nearest].append(text)
        }
        return system.parts.indices.map { index in
            let part = system.parts[index]
            let name = names[index]
                .sorted { $0.origin.y == $1.origin.y ? $0.origin.x < $1.origin.x : $0.origin.y > $1.origin.y }
                .map(\.text).joined()
            return PartSignature(
                clefs: part.staves.map { staffInitialClef($0)?.concertClefType },
                spatium: part.staves.first.map { staffSpatium($0.staff.yLines) } ?? spatium,
                name: name.isEmpty ? nil : name,
            )
        }
    }

    /// The texts left of a system's staves (x under `left`) that make up instrument names: each one holding a letter —
    /// a measure number or a tempo mark printed beside the first staff holds none — and each letterless one set on the
    /// baseline of a name glyph, within `nameGlyphReachInEms` of it, taken glyph by glyph along the baseline so a
    /// number's second digit follows its first. MuseScore draws a name one glyph to a text, so a name's digit is a
    /// text of its own: on それが答えだ！0830 the two parts of each numbered pair read as one name, and a system showing
    /// one of them could not tell which slot it fills — the second part's entry went to the first. A measure number
    /// sits about two ems off the names' baseline.
    static func marginNameTexts(_ texts: [TextGlyph], pageIndex: Int, left: CGFloat) -> [TextGlyph] {
        let margin = texts.filter { $0.pageIndex == pageIndex && !$0.detectedFromRaster && $0.origin.x < left }
        var inName = margin.map { $0.text.unicodeScalars.contains(where: CharacterSet.letters.contains) }
        func beside(_ a: TextGlyph, _ b: TextGlyph) -> Bool {
            let em = max(a.renderedSize, b.renderedSize)
            return abs(a.origin.y - b.origin.y) <= nameBaselineToleranceInEms * em
                && abs(a.origin.x - b.origin.x) <= nameGlyphReachInEms * em
        }
        var grew = true
        while grew {
            grew = false
            for i in margin.indices where !inName[i]
                && margin.indices.contains(where: { inName[$0] && beside(margin[$0], margin[i]) })
            {
                inName[i] = true
                grew = true
            }
        }
        return margin.indices.filter { inName[$0] }.map { margin[$0] }
    }

    /// The reference's parts profiled over every system laid out like it (`signatures`, one entry per such system).
    static func slotProfiles(signatures: [[PartSignature]]) -> [SlotProfile] {
        guard let first = signatures.first else { return [] }
        return first.indices.map { index in
            let seen = signatures.map { $0[index] }
            let spatiums = seen.map(\.spatium).sorted()
            return SlotProfile(
                clefs: first[index].clefs.indices.map { staff in Set(seen.compactMap { $0.clefs[staff] }) },
                spatium: spatiums[spatiums.count / 2],
                names: Set(seen.compactMap(\.name)),
            )
        }
    }

    /// The order-preserving assignment of `parts` to `slots` that costs least (`slotCost`), taking the earliest
    /// slots among equally good ones — so a system whose parts say nothing either way stays top-aligned, as before.
    ///
    /// `previouslyShown`, the slots the system before showed, adds `shownChangeCost` for each slot this one shows
    /// or hides differently: a part rests through whole sections, so the next system mostly shows the same ones.
    /// That is what keeps a part that switched to an octave clef in its slot on a page with no names to go by — on
    /// Problem the second part turns from G to G8vb while the G8vb part below it rests, and the clefs alone read as
    /// the second part resting and the one below playing.
    ///
    /// `neighbors`, the nearest systems laid out like the reference before and after this one, each profiled alone,
    /// add `neighborClefWeight` of a clef mismatch for a part placed where that system's slot opened with another
    /// clef. The pooled `slots` remember every clef a slot ever opened with, so a part that changes clef over the song
    /// matches anything it once showed; the neighbors say what it shows around this system.
    static func alignedParts(
        _ parts: [PartSignature], to slots: [SlotProfile], neighbors: [[SlotProfile]] = [],
        previouslyShown: Set<Int>? = nil, previouslyQuiet: Set<Int> = [],
    ) -> [Int] {
        let count = parts.count
        let slotCount = slots.count
        guard count <= slotCount else { return Array(0 ..< count) }
        let hiding = slots.indices.map { slot -> Double in
            guard previouslyShown?.contains(slot) == true else { return 0 }
            return shownChangeCost + (previouslyQuiet.contains(slot) ? 0 : quietEndCost)
        }
        let showing = slots.indices.map { slot -> Double in
            guard let previouslyShown else { return 0 }
            guard previouslyShown.contains(slot) else { return shownChangeCost }
            return previouslyQuiet.contains(slot) ? quietEndCost : 0
        }
        func placed(_ part: Int, _ slot: Int) -> Double {
            let around = neighbors.reduce(0.0) { sum, profiles in
                sum + (profiles.indices.contains(slot) ? clefCost(parts[part], profiles[slot]) : 0)
            }
            return slotCost(parts[part], slots[slot]) + neighborClefWeight * around + showing[slot]
        }
        // best[i][j]: the least cost of placing parts i... into slots j...
        var best = Array(repeating: Array(repeating: Double.infinity, count: slotCount + 1), count: count + 1)
        best[count][slotCount] = 0
        for slot in stride(from: slotCount - 1, through: 0, by: -1) {
            best[count][slot] = hiding[slot] + best[count][slot + 1]
        }
        for part in stride(from: count - 1, through: 0, by: -1) {
            for slot in stride(from: slotCount - (count - part), through: 0, by: -1) {
                best[part][slot] = min(
                    placed(part, slot) + best[part + 1][slot + 1], hiding[slot] + best[part][slot + 1],
                )
            }
        }
        var mapping: [Int] = []
        var slot = 0
        for part in 0 ..< count {
            while placed(part, slot) + best[part + 1][slot + 1] > best[part][slot] + 1e-9 {
                slot += 1
            }
            mapping.append(slot)
            slot += 1
        }
        return mapping
    }

    /// How badly `part` fits `slot`: a name printed beside both pays it back, and each staff whose opening clef the
    /// slot never showed costs — a drum clef against a pitched one most, the same clef with another octave mark
    /// least — as do a different staff count or size.
    static func slotCost(_ part: PartSignature, _ slot: SlotProfile) -> Double {
        var cost = clefCost(part, slot)
        if let name = part.name, slot.names.contains(name) { cost -= instrumentNameMatchReward }
        cost += Double(abs(part.clefs.count - slot.clefs.count)) * staffCountMismatchCost
        if slot.spatium > 0, abs(part.spatium / slot.spatium - 1) > staffSizeTolerance {
            cost += staffSizeMismatchCost
        }
        return cost
    }

    /// The clef share of `slotCost`: each of `part`'s staves whose opening clef `slot` never showed.
    static func clefCost(_ part: PartSignature, _ slot: SlotProfile) -> Double {
        var cost = 0.0
        for (clef, seen) in zip(part.clefs, slot.clefs) {
            guard let clef, !seen.isEmpty, !seen.contains(clef) else { continue }
            if (clef == "PERCUSSION") != seen.contains("PERCUSSION") {
                cost += percussionClefMismatchCost
            } else if seen.contains(where: { $0.first == clef.first }) {
                cost += octaveMarkMismatchCost
            } else {
                cost += clefMismatchCost
            }
        }
        return cost
    }

    /// One whole-measure rest per measure of a system a part was hidden from, so the part's later measures stay at
    /// the measure numbers they are played at instead of moving up by the system's length.
    static func hiddenPartMeasures(count: Int) -> [Measure] {
        Array(repeating: Measure(voices: [Voice(elements: [.rest(duration: .measure)])]), count: count)
    }

    /// How far, in staff spaces, a margin name may sit from its part's staves: a two-line name centred on a staff.
    static let instrumentNameReachInSpaces: CGFloat = 2

    /// How far off a name glyph's baseline, in ems, a letterless glyph may sit and still be part of the name
    /// (`marginNameTexts`). MuseScore sets a name's glyphs on one baseline exactly; a measure number is two ems off.
    static let nameBaselineToleranceInEms: CGFloat = 0.2

    /// How far, in ems, a letterless glyph may stand from the nearest of its name's glyphs on that baseline: one glyph
    /// over, with room for a wide one.
    static let nameGlyphReachInEms: CGFloat = 1.5
    /// Outweighs any clef evidence: the name is what MuseScore prints to say which part a staff is.
    static let instrumentNameMatchReward = 4.0
    static let staffCountMismatchCost = 2.0
    static let percussionClefMismatchCost = 3.0
    static let clefMismatchCost = 1.0
    /// G against G8vb, F against F8vb: weak evidence, since a part may switch octave clefs between sections and the
    /// raster detector misses the small 8 more often than the clef.
    static let octaveMarkMismatchCost = 0.4
    /// Per slot shown or hidden unlike the system before. Moving a part to another slot shows one and hides one, 1.0
    /// together: more than an octave-mark mismatch, no more than a different clef, far less than a name.
    static let shownChangeCost = 0.5
    /// Showing a slot whose part the system before showed silent through its last measure, or hiding one whose part
    /// was still playing there. MuseScore hides a staff for resting through the whole system, and a part that rested
    /// into the line break is the likelier one to keep resting. Half `shownChangeCost`: it decides between slots the
    /// clefs and the system before leave tied, and nothing the clefs settle.
    ///
    /// On `公私混同`'s raster page the five G staves of the fourth system all open with G and no names; the fifth system
    /// shows three of them. The second and third parts held one note in that system's first measure and rested to its
    /// end, the fourth and fifth played through it — the ones the fifth system shows — but the earliest slots won.
    static let quietEndCost = 0.25
    /// Share of a clef mismatch for each neighboring full system (`alignedParts`). Half: the two neighbors together
    /// weigh what the pooled profile does, and one changed clef across a section stays under a part coming and going.
    ///
    /// On `Love Again(download)` two parts share a name and both open with G8vb on the first system; the upper one,
    /// silent through most of the song, comes back with F and later G, while the lower one keeps G8vb. Pooled, G8vb
    /// fit both slots, so every system hiding the upper part read as hiding the lower one, and the lower part's
    /// notes went to the upper part for 78 of 106 measures.
    static let neighborClefWeight = 0.5
    static let staffSizeMismatchCost = 1.0
    /// A cue- or ossia-size staff is about 70 % of a normal one; two staves of one size differ by rounding only.
    static let staffSizeTolerance: CGFloat = 0.15
}
