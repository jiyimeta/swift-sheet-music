@testable import SheetMusicCore
import Testing

@Suite("Playback value types")
struct PlaybackValueTests {
    @Test func defaultsMatchTheRendererTables() {
        func d(_ w: Double, _ c: Double, _ up: Bool) -> VibratoDefaults {
            VibratoDefaults(widthCents: w, cyclesPerQuarter: c, isUpOnly: up)
        }
        #expect(VibratoType.guitarVibrato.playbackDefaults == d(20, 3, true))
        #expect(VibratoType.guitarVibratoWide.playbackDefaults == d(40, 2.5, true))
        #expect(VibratoType.sawtooth.playbackDefaults == d(24, 2, false))
        #expect(VibratoType.sawtoothWide.playbackDefaults == d(50, 2, false))
        #expect(ChordArticulation.Kind.vibratoSawtooth.vibratoDefaults == d(24, 2, false))
        #expect(ChordArticulation.Kind.vibratoSawtoothWide.vibratoDefaults == d(50, 2, false))
        #expect(ChordArticulation.Kind.vibratoLargeFaster.vibratoDefaults == d(50, 4, false))
        #expect(ChordArticulation.Kind.vibratoLargeSlowest.vibratoDefaults == d(50, 1, false))
        #expect(ChordArticulation.Kind.accent.vibratoDefaults == nil)
        #expect(ChordArticulation.Kind.unknown(subtype: "x").vibratoDefaults == nil)

        #expect(ChordLine.Kind.fall.playbackDefaults == ChordLineDefaults(depthSemitones: 10, lengthFraction: 0.5))
        #expect(ChordLine.Kind.doit.playbackDefaults == ChordLineDefaults(depthSemitones: 10, lengthFraction: 0.5))
        #expect(ChordLine.Kind.plop.playbackDefaults == ChordLineDefaults(depthSemitones: 4, lengthFraction: 0.3))
        #expect(ChordLine.Kind.scoop.playbackDefaults == ChordLineDefaults(depthSemitones: 4, lengthFraction: 0.3))
    }

    @Test func normalizationStoresNilForDefaults() {
        let saw = VibratoType.sawtooth.playbackDefaults
        #expect(
            VibratoPlayback(widthCents: 24, cyclesPerQuarter: 3).normalized(against: saw)
                == VibratoPlayback(widthCents: nil, cyclesPerQuarter: 3),
        )
        #expect(VibratoPlayback(widthCents: 900).normalized(against: saw).widthCents == 200)
        #expect(VibratoPlayback(cyclesPerQuarter: 0.01).normalized(against: saw).cyclesPerQuarter == 0.25)
        #expect(VibratoPlayback(plays: false).normalized(against: saw).plays == false)

        let fall = ChordLine.Kind.fall.playbackDefaults
        #expect(ChordLinePlayback(depthSemitones: 0.2).normalized(against: fall).depthSemitones == 1)
        #expect(ChordLinePlayback(depthSemitones: 10, lengthFraction: 2).normalized(against: fall)
            == ChordLinePlayback(depthSemitones: nil, lengthFraction: 1))
    }

    /// The wire carries thousandths, so the model stores nothing finer: a value off that grid lands on it, one that
    /// rounds to the default becomes the default, and a value no wire field can hold is no value at all.
    @Test func normalizationQuantizesToTheWiresThousandths() {
        let saw = VibratoType.sawtooth.playbackDefaults
        #expect(VibratoPlayback(widthCents: 37.4821).normalized(against: saw).widthCents == 37.482)
        // 0.0625 is exactly 62.5 thousandths: half away from zero gives 0.063, banker's rounding would give 0.062.
        #expect(VibratoPlayback(cyclesPerQuarter: 4.0625).normalized(against: saw).cyclesPerQuarter == 4.063)
        // 24.0004 rounds to 24, a sawtooth's default width, so it is stored as "the default".
        #expect(VibratoPlayback(widthCents: 24.0004).normalized(against: saw).widthCents == nil)
        #expect(VibratoPlayback(widthCents: .nan, cyclesPerQuarter: .infinity).normalized(against: saw) == .unset)
        #expect(VibratoPlayback(widthCents: -.infinity).normalized(against: saw).widthCents == nil)

        let scoop = ChordLine.Kind.scoop.playbackDefaults
        #expect(ChordLinePlayback(depthSemitones: 6.66666).normalized(against: scoop).depthSemitones == 6.667)
        #expect(ChordLinePlayback(lengthFraction: 0.3004).normalized(against: scoop).lengthFraction == nil)
        #expect(ChordLinePlayback(depthSemitones: .nan).normalized(against: scoop) == .unset)
    }

    @Test func resolutionFallsBackToDefaults() {
        let saw = VibratoType.sawtooth.playbackDefaults
        let r = VibratoPlayback(widthCents: 30).resolved(against: saw)
        #expect(r.widthCents == 30)
        #expect(r.cyclesPerQuarter == 2)
        let c = ChordLinePlayback(lengthFraction: 0.8).resolved(against: ChordLine.Kind.plop.playbackDefaults)
        #expect(c.depthSemitones == 4)
        #expect(c.lengthFraction == 0.8)
    }

    /// The values are public, so a host can hand the renderer one no decoder or intent would store: resolution filters
    /// it as storage does — clamped into range, and a value that is not finite reads as the default.
    @Test func resolutionClampsRawValues() {
        let saw = VibratoType.sawtooth.playbackDefaults
        #expect(VibratoPlayback(cyclesPerQuarter: 0).resolved(against: saw).cyclesPerQuarter == 0.25)
        #expect(VibratoPlayback(cyclesPerQuarter: -3).resolved(against: saw).cyclesPerQuarter == 0.25)
        #expect(VibratoPlayback(cyclesPerQuarter: .nan).resolved(against: saw).cyclesPerQuarter == 2)
        #expect(VibratoPlayback(widthCents: .nan).resolved(against: saw).widthCents == 24)
        #expect(VibratoPlayback(widthCents: .infinity).resolved(against: saw).widthCents == 24)
        #expect(VibratoPlayback(widthCents: 9999).resolved(against: saw).widthCents == 200)

        let fall = ChordLine.Kind.fall.playbackDefaults
        #expect(ChordLinePlayback(depthSemitones: .infinity).resolved(against: fall).depthSemitones == 10)
        #expect(ChordLinePlayback(depthSemitones: 99).resolved(against: fall).depthSemitones == 12)
        #expect(ChordLinePlayback(lengthFraction: .nan).resolved(against: fall).lengthFraction == 0.5)
        #expect(ChordLinePlayback(lengthFraction: 0).resolved(against: fall).lengthFraction == 0.1)
    }

    @Test func unsetIsTheDefaultState() {
        #expect(VibratoPlayback.unset.isUnset)
        #expect(!VibratoPlayback(plays: false).isUnset)
        #expect(ChordLinePlayback.unset.isUnset)
        #expect(!ChordLinePlayback(depthSemitones: 3).isUnset)
    }

    @Test func sidesFollowTheKind() {
        #expect(ChordLine.Kind.plop.side == .entry)
        #expect(ChordLine.Kind.scoop.side == .entry)
        #expect(ChordLine.Kind.fall.side == .exit)
        #expect(ChordLine.Kind.doit.side == .exit)
        #expect(ChordLine(kind: .doit).side == .exit)
    }

    @Test func storedFieldsDefaultToUnsetAndParticipateInEquality() {
        #expect(Spanner.VibratoPayload(type: .sawtooth).playback.isUnset)
        #expect(ChordArticulation(kind: .vibratoSawtooth).vibratoPlayback.isUnset)
        #expect(ChordLine(kind: .fall).playback.isUnset)

        let p = VibratoPlayback(widthCents: 30)
        #expect(Spanner.VibratoPayload(type: .sawtooth, playback: p) != Spanner.VibratoPayload(type: .sawtooth))
        #expect(
            ChordArticulation(kind: .vibratoSawtooth, vibratoPlayback: p)
                != ChordArticulation(kind: .vibratoSawtooth),
        )
        var line = ChordLine(kind: .fall)
        line.playback = ChordLinePlayback(depthSemitones: 3)
        #expect(line != ChordLine(kind: .fall))
    }
}
