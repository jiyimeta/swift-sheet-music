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
        var accs: [(index: Int, sa: Int, x: CGFloat)] = []
        for (i, g) in sorted.enumerated() {
            if isLeadingRegionTerminator(g.semantic) { break }
            guard let alt = accidentalAlteration(g.semantic), sharps ? alt > 0 : alt < 0 else { continue }
            accs.append((i, Int(((g.geometry.origin.y - anchor.bottomY) / halfStep).rounded()), g.geometry.origin.x))
        }
        let shift = 2 - anchor.bottomStep
        let n = ladderPrefixCount(
            accs.map { (sa: $0.sa, x: $0.x) },
            ladder: (sharps ? trebleSharpLadder : trebleFlatLadder).map { $0 + shift },
            lineSpacing: anchor.lineSpacing,
        )
        guard n == abs(key.concertKey) else { return [] }
        return Set(accs.prefix(n).map(\.index))
    }
}
