import SheetMusicCore

extension LayoutEngine {
    /// The concert key each staff opens in, the seed of every walk that carries a key across measures: the key the
    /// first bar declares in voice 0's leading run (the elements before its first chord, as
    /// `firstVoiceHasLeadingKeySig` reads it), else `Staff.openingKey`.
    ///
    /// A key at the head of bar 0 is the key the staff opens in, never a change from `Staff.openingKey`: a display
    /// transform moves the two together, so a concert B♭ head on a B♭ part reads C beside an opening key of D, and
    /// carrying D into it would draw two cancelling naturals and reserve their column where nothing changed. On a
    /// stored score `openingKey` is 0, so the seed differs from the 0 every walk used to start from only on a staff
    /// whose first bar declares its key, and only by being that key — which draws and reserves what the change from 0
    /// did, since naturals are drawn only for a change landing on C (`KeySignatureSteps.cancellationNaturals`).
    static func openingKeys(of staves: [Staff]) -> [Int] {
        staves.map { staff in
            var key = staff.openingKey
            for element in staff.measures.first?.voices.first?.elements ?? [] {
                if case .chord = element { break }
                if case let .keySignature(signature) = element { key = signature.concertKey }
            }
            return key
        }
    }
}
