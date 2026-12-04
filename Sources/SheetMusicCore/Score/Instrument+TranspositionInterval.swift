extension Instrument {
    /// The semitone span a part's transposition may take, four octaves each way. Wider than any real instrument (the
    /// lowest, subcontrabass ones, sound about 38 semitones below their page), and narrow enough that a relayed value
    /// is bounded data.
    public static let transposeChromaticRange: ClosedRange<Int> = -48 ... 48

    /// The diatonic steps a part's transposition may take: the 28 steps of `transposeChromaticRange`'s four octaves,
    /// plus one for an augmented or diminished pairing such as (−2, −2). Keeps `writtenFifthsOffset` (12·d − 7·c) small
    /// enough that no platform's `Int` overflows on it.
    public static let transposeDiatonicRange: ClosedRange<Int> = -29 ... 29

    /// Whether a (diatonic, chromatic) pair is inside both ranges. The one place a pair entering the model from outside
    /// (a file, a relayed intent, an added part) is judged, so every caller refuses or defaults the same pairs.
    package static func transpositionIsInRange(diatonic: Int, chromatic: Int) -> Bool {
        transposeDiatonicRange.contains(diatonic) && transposeChromaticRange.contains(chromatic)
    }

    /// The diatonic steps that pair with a chromatic transposition, so `transposeDiatonic` and `transposeChromatic`
    /// stay one interval: a clarinet in B♭ is (−1, −2), never (−1, −3). It is MuseScore's
    /// `Interval::chromatic2diatonic` (`src/engraving/dom/interval.cpp`) for the case where a user names only the
    /// semitones: seven steps per octave, and within an octave the semitone count maps to
    /// `0, 1, 1, 2, 2, 3, 3, 4, 5, 5, 6, 6`. The sign applies to the whole, so a downward interval mirrors the upward
    /// one: −3 is −2 steps, a minor third down.
    public static func diatonicSteps(forChromatic chromatic: Int) -> Int {
        let withinOctave = [0, 1, 1, 2, 2, 3, 3, 4, 5, 5, 6, 6]
        let magnitude = abs(chromatic)
        let steps = (magnitude / 12) * 7 + withinOctave[magnitude % 12]
        return chromatic < 0 ? -steps : steps
    }
}

extension Part {
    /// Whether a transposition means anything for this part. A drum kit has no pitch to move, and a part whose
    /// every staff is percussion writes unpitched lines, so changing its `transposeDiatonic` / `transposeChromatic`
    /// would only shift how a score reader labels it. A part with no staves yet is not refused: nothing in it says
    /// it is unpitched.
    public var isTransposable: Bool {
        if instrument.useDrumset { return false }
        return staves.isEmpty || !staves.allSatisfy { $0.group == "percussion" }
    }
}
