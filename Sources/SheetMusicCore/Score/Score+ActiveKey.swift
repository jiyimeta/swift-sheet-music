import SheetMusicFoundation

extension Score {
    /// Concert-key value (`-7…+7`; flats negative) in effect at the given staff / measure location. Walks the staff's
    /// measures up to and including `measureIndex`, returning the most recent `<KeySig>` element on voice 0; before
    /// the first one it is the staff's `openingKey` — 0 (C major / A minor) on every stored score, the shifted key on a
    /// display view of a staff that declares none. 0 for a staff the score does not have.
    ///
    /// MuseScore's read path attaches key signatures to specific
    /// ticks; this helper coarsens to per-measure resolution because
    /// arrow-key transposition operates on the note's measure as a
    /// whole. Mid-measure key changes (rare in practice) take effect
    /// from the start of their measure here.
    public func activeKey(staff: StaffAddress, measureIndex: Int) -> Int {
        guard let s = self[staff] else { return 0 }
        let measures = s.measures
        let upperBound = min(measureIndex + 1, measures.count)
        var current = s.openingKey
        for idx in 0 ..< upperBound {
            guard let leadingVoice = measures[idx].voices.first else {
                continue
            }
            for el in leadingVoice.elements {
                if case let .keySignature(k) = el {
                    current = k.concertKey
                }
            }
        }
        return current
    }

    /// `activeKey(staff:measureIndex:)` for every measure of `staff` at once, indexed by measure: one pass over the
    /// staff instead of one per measure asked about. Empty for a staff the score does not have.
    package func activeKeys(staff: StaffAddress) -> [Int] {
        guard let s = self[staff] else { return [] }
        var current = s.openingKey
        return s.measures.map { measure in
            for el in measure.voices.first?.elements ?? [] {
                if case let .keySignature(k) = el {
                    current = k.concertKey
                }
            }
            return current
        }
    }

    /// Convenience: active key for the staff/measure that contains
    /// `noteID`. Equivalent to
    /// `activeKey(staff: noteID.staff,
    ///            measureIndex: noteID.measureIndex)`.
    public func activeKey(at noteID: NoteID) -> Int {
        activeKey(
            staff: noteID.staff,
            measureIndex: noteID.measureIndex,
        )
    }
}
