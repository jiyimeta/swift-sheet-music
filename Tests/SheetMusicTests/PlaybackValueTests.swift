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

    @Test func resolutionFallsBackToDefaults() {
        let saw = VibratoType.sawtooth.playbackDefaults
        let r = VibratoPlayback(widthCents: 30).resolved(against: saw)
        #expect(r.widthCents == 30)
        #expect(r.cyclesPerQuarter == 2)
        let c = ChordLinePlayback(lengthFraction: 0.8).resolved(against: ChordLine.Kind.plop.playbackDefaults)
        #expect(c.depthSemitones == 4)
        #expect(c.lengthFraction == 0.8)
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
