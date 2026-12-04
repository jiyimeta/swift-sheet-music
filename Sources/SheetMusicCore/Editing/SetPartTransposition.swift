import SheetMusicFoundation

/// Changes the transposition of the part at `partIndex`: the diatonic steps and semitones between a note as written
/// and as it sounds (B♭ clarinet: -1, -2).
///
/// The score stores concert pitch and draws a transposing part through that pair (`Score.writtenPitchView()`), so
/// writing the pair moves what the part's player reads — notes, key signature, clef — and leaves every stored pitch
/// where it was. The sound does not change, which is the point: it is the edit for a part that was entered with the
/// wrong instrument's transposition, not a transposition of the music (`TransposeScore` is that).
///
/// ## What this does NOT touch
///
/// Only `Instrument.transposeDiatonic` and `Instrument.transposeChromatic`. The instrument's id, names, channels and
/// sound stay as they are, and no staff, measure or note is rewritten, so there is nothing to re-derive and nothing
/// to re-stamp. The inverse is the same command with the pair it found.
///
/// The planner (`ScoreEditSession.structuralCommand`) refuses what has no transposition to change; the command only
/// states the index range, the way `SetPartNames` does, so the answer is the same however it is reached.
public struct SetPartTransposition: EditCommand {
    public let partIndex: Int
    public let diatonic: Int
    public let chromatic: Int

    public init(partIndex: Int, diatonic: Int, chromatic: Int) {
        self.partIndex = partIndex
        self.diatonic = diatonic
        self.chromatic = chromatic
    }

    /// The part's first staff, first bar, as `SetPartNames` reports it — where the written page changes first.
    public var affectedLocation: VoiceElementID {
        VoiceElementID(
            staff: StaffAddress(partIndex: partIndex, staffIndexInPart: 0),
            measureIndex: 0, voiceIndex: 0, elementIndex: 0,
        )
    }

    @discardableResult
    public func apply(to score: inout Score, ids: inout EIDAllocator) throws -> any EditCommand {
        guard score.parts.indices.contains(partIndex) else {
            throw Self.refused(.targetNotFound(affectedLocation))
        }

        let instrument = score.parts[partIndex].instrument
        let previousDiatonic = instrument.transposeDiatonic
        let previousChromatic = instrument.transposeChromatic

        score.parts.updateValue(at: partIndex) { partValue in
            partValue.instrument.transposeDiatonic = diatonic
            partValue.instrument.transposeChromatic = chromatic
        }

        return SetPartTransposition(partIndex: partIndex, diatonic: previousDiatonic, chromatic: previousChromatic)
    }
}
