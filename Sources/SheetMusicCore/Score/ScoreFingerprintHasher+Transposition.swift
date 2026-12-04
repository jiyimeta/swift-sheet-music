import SheetMusicFoundation

extension FNV1a {
    /// Each part's transposition, BY OCCUPANTS: tag 143 for a part whose `transposeDiatonic` / `transposeChromatic`
    /// pair is not (0, 0), followed by the part's index and the two fields in that order. A part at (0, 0) feeds
    /// nothing, so a score with no transposing part hashes as it did before the pair entered the walk.
    ///
    /// The index is what tells the same pair on two different parts apart, since the walk's staff blocks carry no part
    /// delimiter (`Score.stableFingerprint`'s doc comment). The fields are fed in a fixed order, so (−1, −2) and
    /// (−2, −1) differ.
    mutating func combineOccupiedTranspositions(_ parts: IdentifiedArray<Part>) {
        for (index, part) in parts.enumerated() {
            let diatonic = part.instrument.transposeDiatonic
            let chromatic = part.instrument.transposeChromatic
            guard diatonic != 0 || chromatic != 0 else { continue }
            combine(143)
            combine(index)
            combine(diatonic)
            combine(chromatic)
        }
    }
}
