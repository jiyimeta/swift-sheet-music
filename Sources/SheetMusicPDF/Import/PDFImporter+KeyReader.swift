#if canImport(CoreGraphics)
    import CoreGraphics
#endif
import Foundation
import SheetMusicCore

/// Key-signature reading. A key signature is the leading run of same-type
/// accidental glyphs at the canonical staff positions for the clef;
/// structural ladder matching (not note proximity) separates it from a
/// local accidental on the first melodic note. Split out of
/// PDFImporter+ScoreState.swift to keep each file within the length cap.
extension PDFImporter {
    // MARK: - Key signature

    /// Canonical key-signature accidental ladder for a **treble (G)** staff,
    /// expressed as `stepsAbove` the bottom staff line (0 = bottom line).
    /// Sharps engrave in the order F,C,G,D,A,E,B; flats in B,E,A,D,G,C,F.
    /// (Treble bottom line = E = diatonic step 2.)
    ///
    /// For any other clef family the whole ladder shifts by
    /// `(2 - bottomStep)`: a bass staff (bottom G, step 4) shifts every
    /// position **down by 2**, an alto C staff (bottom F, step 3) by 1. The
    /// shift is confirmed empirically on the corpus (G / G8vb: shift 0; F: −2,
    /// e.g. 地球儀 p5 flats at sa 2,5 and カゲロウ p6 flats at sa 2,5,1).
    static let trebleSharpLadder = [8, 5, 9, 6, 3, 7, 4]
    static let trebleFlatLadder = [4, 7, 3, 6, 2, 5, 1]

    /// Read the leading key signature, if any, by **structural block
    /// recognition** against the per-clef canonical accidental ladder.
    ///
    /// A real key signature is the x-leading run of same-type accidentals
    /// whose staff positions (`stepsAbove` the bottom line) match the clef's
    /// canonical ladder prefix, packed x-cohesively (~one line-spacing apart).
    /// Matching by ladder position — not by "is this accidental near a note?"
    /// — fixes two failure modes of the old proximity heuristic on dense
    /// staves (half-step ≈ 1.7pt):
    /// - **K-a (absolute-tolerance bleed)**: the block's last accidental sat a
    ///   full diatonic step from the first note yet within the old fixed
    ///   `dy ≤ 2pt` gate, so it was wrongly treated as that note's local
    ///   accidental and dropped from the key (君と −4→−3, カゲロウ p6 −3→−2).
    /// - **K-b (block accidental pairing the first note)**: a melody opening
    ///   ON a key-signature pitch put the block's last accidental at the
    ///   note's exact y, so the old heuristic paired it away (地球儀 −2→−1).
    ///
    /// The ladder is octave-independent (positions are relative to the bottom
    /// line), so it needs only the clef **family** — supplied via the staff
    /// anchor's `bottomStep`. When no anchor is available (degenerate staff
    /// lines) it falls back to the legacy proximity reader.
    ///
    /// `runningKey` is the key currently in force. When the leading region
    /// carries a NEW sharp/flat block it wins outright (the block gives the
    /// signature, and any leading naturals ahead of it are just the outgoing
    /// key's cancellation). When there is NO sharp/flat block, a leading
    /// naturals block that cancels the running key is a change TO C MAJOR —
    /// `readNaturalsCancellation` recognizes it (see there for why this is
    /// the only naturals case the block path can't already handle).
    static func readKey(
        sorted: [ClassifiedGlyph], clef: Clef, yLines: [CGFloat],
        runningKey: KeySignature,
        diagnostics: ((PDFImportDiagnostic) -> Void)? = nil,
        location: String = "",
    ) -> KeySignature? {
        guard let anchor = staffAnchor(clef: clef, yLines: yLines),
              anchor.lineSpacing > 0
        else { return readKeyLegacy(sorted: sorted) }
        let halfStep = anchor.lineSpacing / 2

        // Gather the leading accidentals up to (but not including) the first
        // CONTENT glyph — a notehead or a rest. Content ends the leading
        // region: anything after it is melodic, or the trailing courtesy
        // cancellation `readTrailingKey` applies at i + 1. Stopping at a
        // notehead alone let a rest-only measure swallow that courtesy as its
        // own key — see `isLeadingRegionTerminator`.
        var sharpAccs: [(index: Int, sa: CGFloat, x: CGFloat)] = []
        var flatAccs: [(index: Int, sa: CGFloat, x: CGFloat)] = []
        var naturalAccs: [(index: Int, sa: CGFloat, x: CGFloat)] = []
        for (i, g) in sorted.enumerated() {
            if isLeadingRegionTerminator(g.semantic) { break }
            guard let alt = accidentalAlteration(g.semantic) else { continue }
            let sa = (g.geometry.origin.y - anchor.bottomY) / halfStep
            if alt > 0 {
                sharpAccs.append((i, sa, g.geometry.origin.x))
            } else if alt < 0 {
                flatAccs.append((i, sa, g.geometry.origin.x))
            } else {
                naturalAccs.append((i, sa, g.geometry.origin.x))
            }
        }

        let shift = 2 - anchor.bottomStep
        let hugs = { (i: Int) in pairsWithFollowingNotehead(at: i, in: sorted, lineSpacing: anchor.lineSpacing) }
        let sharpN = keyLadderMatch(
            sharpAccs.map { (sa: $0.sa, x: $0.x) },
            ladder: trebleSharpLadder.map { $0 + shift },
            lineSpacing: anchor.lineSpacing,
            hugsNote: { hugs(sharpAccs[$0].index) },
        ).positions
        let flatN = keyLadderMatch(
            flatAccs.map { (sa: $0.sa, x: $0.x) },
            ladder: trebleFlatLadder.map { $0 + shift },
            lineSpacing: anchor.lineSpacing,
            hugsNote: { hugs(flatAccs[$0].index) },
        ).positions
        reportRefusedBlock(
            sharpAccs.map { (sa: $0.sa, x: $0.x) }, matched: sharpN, kind: "sharp",
            ladder: trebleSharpLadder.map { $0 + shift }, anchor: anchor, clef: clef,
            diagnostics: diagnostics, location: location,
        )
        reportRefusedBlock(
            flatAccs.map { (sa: $0.sa, x: $0.x) }, matched: flatN, kind: "flat",
            ladder: trebleFlatLadder.map { $0 + shift }, anchor: anchor, clef: clef,
            diagnostics: diagnostics, location: location,
        )
        // No new sharp/flat block: the only remaining key event is a
        // naturals-only cancellation of the running key to C major.
        guard max(sharpN, flatN) > 0 else {
            return readNaturalsCancellation(
                naturalAccs: naturalAccs, runningKey: runningKey,
                anchor: anchor, sorted: sorted,
            )
        }

        // Safety valve — a **single** ladder[0]-aligned accidental that also
        // HUGS the following notehead (same staff line, immediately left) is a
        // local accidental on the first note, not a one-accidental key. This
        // is exactly the guard that kept a measure opening on a flatted /
        // sharped melodic note from reading as a spurious ±1 key (the Gibbs
        // 25-measure regression). Longer runs are unambiguously key blocks — a
        // melody never opens on two same-type accidentals both on ladder
        // positions — so the valve is scoped to count == 1.
        if max(sharpN, flatN) == 1 {
            let only = sharpN == 1 ? sharpAccs[0] : flatAccs[0]
            if pairsWithFollowingNotehead(at: only.index, in: sorted, lineSpacing: anchor.lineSpacing) {
                return nil
            }
        }
        return sharpN >= flatN
            ? KeySignature(concertKey: sharpN)
            : KeySignature(concertKey: -flatN)
    }

    /// A mid-score key change to a signature with FEWER accidentals is
    /// engraved as a **naturals-only cancellation** — one ♮ at each of the
    /// outgoing key's canonical ladder positions, with no new sharps/flats
    /// following. `readKey`'s sharp/flat-block path already reads every OTHER
    /// naturals case correctly (a change to another sharp/flat key shows the
    /// new block, which the block path counts and returns — the leading
    /// naturals are ignored harmlessly). The ONE case it can't see is the
    /// change to C major, where nothing but naturals is drawn: the block
    /// path finds `sharpN == flatN == 0` and would return nil, leaving the
    /// outgoing key wrongly in force (チャンカパーナ 3♯→C at m66; SHINY_DAYS
    /// 3♯→C at m8). MuseScore cancels EXACTLY the running key's accidentals,
    /// so a naturals block matching the running key's full ladder (`n ==
    /// |runningKey|`), x-cohesive, is that change → C major.
    ///
    /// Guards mirror the block reader: no running accidentals to cancel ⇒
    /// nothing to do; and a lone natural (running key ±1) that HUGS the
    /// following note is a local accidental, not a cancellation.
    private static func readNaturalsCancellation(
        naturalAccs: [(index: Int, sa: CGFloat, x: CGFloat)],
        runningKey: KeySignature, anchor: StaffAnchor,
        sorted: [ClassifiedGlyph],
    ) -> KeySignature? {
        let outgoing = runningKey.concertKey
        guard outgoing != 0, !naturalAccs.isEmpty else { return nil }
        let shift = 2 - anchor.bottomStep
        let ladder = (outgoing > 0 ? trebleSharpLadder : trebleFlatLadder)
            .map { $0 + shift }
        let naturals = naturalAccs.map { (sa: $0.sa, x: $0.x) }
        let full = abs(outgoing)
        let n = ladderPrefixCount(naturals, ladder: ladder, lineSpacing: anchor.lineSpacing)
        // A naturals-only cancellation cancels the WHOLE running key — a
        // partial naturals block would leave residual accidentals that are
        // shown as sharps/flats (handled by the block path), never as bare
        // naturals. Requiring the full count also makes a stray single
        // courtesy natural (which only reaches count 1 when |runningKey|==1)
        // fall to the hug guard below rather than firing spuriously.
        //
        // The one exception is a block of three or more short by one: a detector packs the naturals of a
        // cancellation tightly and loses one of them (`SHINY_DAYS_long`'s 3♯→C, read as ♮ at F and C on one staff
        // and at F and G on another, so two staves stayed in A major for fifteen bars each). Two or more naturals
        // in the running key's own ladder order, with nothing drawn but naturals, cancel nothing else.
        let oneLost = full >= 3
            && ladderCountSkippingOne(naturals, ladder: Array(ladder.prefix(full)), lineSpacing: anchor.lineSpacing)
            .accidentals == full - 1
        guard n == full || oneLost else { return nil }
        if n == 1, pairsWithFollowingNotehead(at: naturalAccs[0].index, in: sorted, lineSpacing: anchor.lineSpacing) {
            return nil
        }
        return KeySignature(concertKey: 0)
    }

    /// `ladderPrefixCount` that may pass over one ladder position, whose neighbors then sit up to twice the usual
    /// gap apart: the accidentals matched, and the ladder positions they reach (one more when one was passed over).
    static func ladderCountSkippingOne(
        _ accs: [(sa: CGFloat, x: CGFloat)], ladder: [Int], lineSpacing: CGFloat,
    ) -> (accidentals: Int, positions: Int) {
        let maxGap = lineSpacing * 1.6
        var n = 0
        var next = 0
        var skipped = false
        var prevX: CGFloat?
        for acc in accs {
            if next < ladder.count, isOnLadder(acc.sa, ladder[next]) {
                if let prevX, acc.x - prevX > maxGap { break }
                next += 1
            } else if !skipped, next + 1 < ladder.count, isOnLadder(acc.sa, ladder[next + 1]) {
                if let prevX, acc.x - prevX > maxGap * 2 { break }
                skipped = true
                next += 2
            } else {
                break
            }
            n += 1
            prevX = acc.x
        }
        return (n, next)
    }

    /// A naturals-only cancellation engraved as a COURTESY at the END of a
    /// measure — the ♮ block drawn after the last note, just before the
    /// barline, when the change to C major falls on the next system's first
    /// measure (a system-break key change: MuseScore shows the cancellation
    /// at the end of the outgoing system and nothing at the incoming
    /// system's start, so the leading reader never sees it —
    /// チャンカパーナ 3♯→C effective m27, drawn trailing in m26). The caller
    /// applies the returned key at measure `i + 1`, mirroring
    /// `readTrailingClef`.
    ///
    /// Scoped to naturals only: a courtesy that introduces a NON-C key shows
    /// that key's sharp/flat block, which the NEXT system's leading measure
    /// re-shows and `readKey` reads there — so a trailing sharp/flat is left
    /// alone here (returning nil) to avoid a miscount. `readNaturalsCancellation`
    /// enforces the full-ladder match.
    static func readTrailingKey(
        sorted: [ClassifiedGlyph], clef: Clef, yLines: [CGFloat],
        runningKey: KeySignature,
    ) -> KeySignature? {
        guard runningKey.concertKey != 0,
              let anchor = staffAnchor(clef: clef, yLines: yLines),
              anchor.lineSpacing > 0
        else { return nil }
        var lastContentX: CGFloat?
        for g in sorted {
            let isRest = if case .rest = g.semantic { true } else { false }
            if isNotehead(g.semantic) || isRest { lastContentX = g.geometry.origin.x }
        }
        guard let lastContentX else { return nil }
        let halfStep = anchor.lineSpacing / 2
        var naturalAccs: [(index: Int, sa: CGFloat, x: CGFloat)] = []
        for (i, g) in sorted.enumerated() where g.geometry.origin.x > lastContentX {
            guard let alt = accidentalAlteration(g.semantic) else { continue }
            if alt != 0 { return nil }
            let sa = (g.geometry.origin.y - anchor.bottomY) / halfStep
            naturalAccs.append((i, sa, g.geometry.origin.x))
        }
        return readNaturalsCancellation(
            naturalAccs: naturalAccs, runningKey: runningKey,
            anchor: anchor, sorted: sorted,
        )
    }

    /// Longest prefix of `accs` (x-ordered, single accidental type) that
    /// matches `ladder` position-by-position **and** stays x-cohesive
    /// (consecutive members within ~1.5 line spacings — key-signature
    /// accidentals pack ~one space apart). Stops at the first position failing
    /// either test, so a trailing local accidental beyond the block (wider x
    /// gap, or off the ladder) is never absorbed.
    /// Say when a run that LOOKS like a key signature was turned down on
    /// position — wholly, or truncated part-way.
    ///
    /// `ladderPrefixCount` compares the rounded step index with `==`, so an
    /// accidental half a line spacing off its canonical position does not
    /// weaken the match, it ends it. From a vector PDF that never happens: a
    /// glyph's origin is the font's own. From a raster front-end the origin
    /// carries error, and the outcome is a score whose key is absent or short
    /// with NOTHING recorded — the reader cannot tell "there was no key
    /// signature" from "there was one and its accidentals missed the ladder",
    /// which are opposite bugs. Naming both the positions seen and the ones
    /// expected turns that into a two-second reading.
    ///
    /// Scoped to a COHESIVE RUN OF AT LEAST TWO, matching the reader's own
    /// notion of a block: a lone leading accidental is a local accidental far
    /// more often than a one-accidental key (`pairsWithFollowingNotehead`
    /// guards exactly that), and reporting it would fire on ordinary music.
    /// The clef is named because the ladder is anchored to it: `shift` is
    /// `2 - bottomStep`, which is 0 for the G family and −2 for the F family,
    /// so a staff whose clef went unread is compared against a ladder a whole
    /// line spacing away from where its accidentals actually sit. That shows
    /// up here as every position off by the same 2 steps — a signature no
    /// other cause produces, and one that says the bug is in the CLEF, not in
    /// the accidentals this message is about.
    private static func reportRefusedBlock(
        _ accs: [(sa: CGFloat, x: CGFloat)], matched: Int, kind: String,
        ladder: [Int], anchor: StaffAnchor, clef: Clef,
        diagnostics: ((PDFImportDiagnostic) -> Void)?, location: String,
    ) {
        guard let diagnostics else { return }
        var run = 0
        var prevX: CGFloat?
        for acc in accs {
            if let prevX, acc.x - prevX > anchor.lineSpacing * 1.6 { break }
            run += 1
            prevX = acc.x
        }
        guard run >= 2, run > matched else { return }
        let seen = accs.prefix(run).map { String(Int($0.sa.rounded())) }.joined(separator: ",")
        let expected = ladder.prefix(run).map(String.init).joined(separator: ",")
        diagnostics(PDFImportDiagnostic(
            severity: .warning, location: location,
            message: "read \(matched) of \(run) leading \(kind)s as a key signature: "
                + "the rest sit off the canonical ladder for the \(clef.concertClefType) clef "
                + "in force here",
            context: "steps above the bottom staff line — seen [\(seen)], "
                + "ladder [\(expected)]",
        ))
    }

    static func ladderPrefixCount(
        _ accs: [(sa: CGFloat, x: CGFloat)], ladder: [Int], lineSpacing: CGFloat,
    ) -> Int {
        let maxGap = lineSpacing * 1.6
        var n = 0
        var prevX: CGFloat?
        for acc in accs {
            guard n < ladder.count, isOnLadder(acc.sa, ladder[n]) else { break }
            if let prevX, acc.x - prevX > maxGap { break }
            n += 1
            prevX = acc.x
        }
        return n
    }

    /// Legacy proximity-based key reader — retained only as the fallback when
    /// no staff anchor is available (degenerate / missing staff lines, where
    /// the measure also decodes no pitched content, so the value is moot).
    private static func readKeyLegacy(sorted: [ClassifiedGlyph]) -> KeySignature? {
        var sharps = 0
        var flats = 0
        for (i, glyph) in sorted.enumerated() {
            // Content (notehead OR rest) ends the leading region — same
            // boundary the anchored path uses. See
            // `isLeadingRegionTerminator`.
            if isLeadingRegionTerminator(glyph.semantic) {
                return finalize(sharps: sharps, flats: flats)
            }
            switch glyph.semantic {
            case .accidentalSharp:
                if !pairsWithFollowingNotehead(at: i, in: sorted) { sharps += 1 }
            case .accidentalFlat, .accidentalNatural:
                if !pairsWithFollowingNotehead(at: i, in: sorted), case .accidentalFlat = glyph.semantic { flats += 1 }
            default: continue
            }
        }
        return finalize(sharps: sharps, flats: flats)
    }

    /// True when the accidental at `index` is a LOCAL accidental: a
    /// notehead follows it at (near) the same y and close in x — the
    /// visual signature of an accidental modifying that single note,
    /// rather than a key-signature accidental (which sits at a canonical
    /// staff position with the notes spaced well to its right).
    ///
    /// With the staff's `lineSpacing`, "same line" stays under a step and "close" within 2.5 spaces: on Happiness's
    /// 3.5 pt staves the fixed 2 pt and 14 pt reached a one-flat key change's first note a step away (or 3.3 spaces
    /// off on the flat's own line), so three staves kept the outgoing five flats.
    static func pairsWithFollowingNotehead(
        at index: Int, in sorted: [ClassifiedGlyph], lineSpacing: CGFloat? = nil,
    ) -> Bool {
        let acc = sorted[index]
        guard index + 1 < sorted.count else { return false }
        for j in (index + 1) ..< sorted.count {
            let g = sorted[j]
            switch g.semantic {
            case .noteheadBlack, .noteheadHalf,
                 .noteheadWhole, .noteheadDoubleWhole,
                 .noteheadXBlack, .noteheadXHalf, .noteheadXWhole:
                let dx = g.geometry.origin.x - acc.geometry.origin.x
                let dy = abs(g.geometry.origin.y - acc.geometry.origin.y)
                // Local accidental: notehead is just to the right (≤ 14 pt,
                // and 2.5 spaces) on the same staff line (≤ 2 pt, under a step).
                let maxDx = lineSpacing.map { min(14, $0 * 2.5) } ?? 14
                let maxDy = lineSpacing.map { min(2, $0 / 2 * 0.95) } ?? 2
                return dx >= 0 && dx <= maxDx && dy <= maxDy
            default:
                continue
            }
        }
        return false
    }

    private static func finalize(sharps: Int, flats: Int) -> KeySignature? {
        if sharps > 0 { return KeySignature(concertKey: sharps) }
        if flats > 0 { return KeySignature(concertKey: -flats) }
        return nil
    }
}
