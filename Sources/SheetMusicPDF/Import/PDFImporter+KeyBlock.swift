#if canImport(CoreGraphics)
    import CoreGraphics
#endif
import Foundation
import SheetMusicCore

extension PDFImporter {
    /// The indices in `sorted` of the accidentals that draw `key` at the measure's start: the leading run of its
    /// type on its clef's ladder, as `readKey` reads it, when that run is the whole key; otherwise none.
    ///
    /// They are the key, so no note's local accidental: `pairAccidentalsPositional` binds an accidental to a
    /// notehead up to 3.5 half-steps right of it and 0.9 of a half-step off its y, which reaches a key's last
    /// accidental to a first note a step away. On `Treasure`'s raster pages the A♭ of three flats sat 1 pt low,
    /// paired with the G that opens each system, and turned every G of the measure into G♭.
    static func keySignatureIndices(
        sorted: [ClassifiedGlyph], clef: Clef, yLines: [CGFloat], key: KeySignature,
    ) -> Set<Int> {
        guard key.concertKey != 0,
              let anchor = staffAnchor(clef: clef, yLines: yLines),
              anchor.lineSpacing > 0
        else { return [] }
        let halfStep = anchor.lineSpacing / 2
        let sharps = key.concertKey > 0
        var accs: [(index: Int, sa: CGFloat, x: CGFloat)] = []
        for (i, g) in sorted.enumerated() {
            if isLeadingRegionTerminator(g.semantic) { break }
            guard let alt = accidentalAlteration(g.semantic), sharps ? alt > 0 : alt < 0 else { continue }
            accs.append((i, (g.geometry.origin.y - anchor.bottomY) / halfStep, g.geometry.origin.x))
        }
        let shift = 2 - anchor.bottomStep
        let match = keyLadderMatch(
            accs.map { (sa: $0.sa, x: $0.x) },
            ladder: (sharps ? trebleSharpLadder : trebleFlatLadder).map { $0 + shift },
            lineSpacing: anchor.lineSpacing,
            hugsNote: { pairsWithFollowingNotehead(at: accs[$0].index, in: sorted, lineSpacing: anchor.lineSpacing) },
        )
        guard match.positions == abs(key.concertKey) else { return [] }
        return Set(accs.prefix(match.accidentals).map(\.index))
    }

    /// How far along its clef's ladder a leading run of same-type accidentals reaches, as the accidentals matched
    /// and the ladder positions they cover: `ladderPrefixCount`, or the run with one position passed over when a
    /// detector lost one accidental from inside the block (`ladderCountSkippingOne`).
    ///
    /// Only past the block's first accidental, and with three or more found: on a raster page of `僕らの永遠103`
    /// the D♭ of a bass staff's five flats, on its middle line, went undetected, the key read three
    /// flats, and every G♭ and D♭ there read natural. Two accidentals one position apart are as likely a one-flat key
    /// and the first note's own flat, so they still read as the prefix says.
    ///
    /// Nor when the accidental the pass reaches hugs the note after it (`hugsNote`, given its index in `accs`): that
    /// is the first note's own accidental two ladder places on. On `それが答えだ` a five-sharp key and a sharp on the
    /// first B read as seven sharps, and every B of the system as C.
    static func keyLadderMatch(
        _ accs: [(sa: CGFloat, x: CGFloat)], ladder: [Int], lineSpacing: CGFloat,
        hugsNote: (Int) -> Bool,
    ) -> (accidentals: Int, positions: Int) {
        let n = ladderPrefixCount(accs, ladder: ladder, lineSpacing: lineSpacing)
        let skipping = ladderCountSkippingOne(accs, ladder: ladder, lineSpacing: lineSpacing)
        guard n >= 1, skipping.accidentals >= 3, skipping.positions > n,
              skipping.positions == skipping.accidentals + 1,
              !hugsNote(skipping.accidentals - 1)
        else { return (n, n) }
        return skipping
    }

    /// How far, in diatonic steps, a key accidental may sit from its ladder position and still be on it.
    ///
    /// Positions were rounded to whole steps and then compared, so detector error of half a step decided the key.
    /// On raster pages a key accidental's origin scatters about its line or space: across the 64,654 key-block
    /// accidentals of val + test it sat 0.10–0.12 step low on average while the staff lines sat half a pixel high
    /// (see `RasterPage.segment`), and a few sat nearly half a step off. On `脱法ロック` the first of three flats read
    /// 3.47 for 4 and the key was none; on `ワイルド_アット_ハート` the third of five read 3.51 for 3 and the key was
    /// two. Neighbouring places on either ladder are three or four steps apart, so 0.75 cannot take one for the
    /// next; a whole step off still ends the run, as before.
    static let keyLadderToleranceSteps: CGFloat = 0.75

    static func isOnLadder(_ position: CGFloat, _ step: Int) -> Bool {
        abs(position - CGFloat(step)) < keyLadderToleranceSteps
    }
}
