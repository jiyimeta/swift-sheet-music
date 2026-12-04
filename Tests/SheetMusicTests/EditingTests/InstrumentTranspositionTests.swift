@testable import SheetMusicCore
import Testing

@Suite("InstrumentTransposition")
struct InstrumentTranspositionTests {
    @Test func defaultsAreNonTransposing() {
        let piano = Instrument(id: "piano")
        #expect(piano.transposeDiatonic == 0)
        #expect(piano.transposeChromatic == 0)
        #expect(!piano.isTransposing)
        #expect(piano.writtenPitchOffset == 0)
        #expect(piano.writtenFifthsOffset == 0)
    }

    @Test func bFlatClarinetOffsets() {
        let clarinet = Instrument(id: "clarinet", transposeDiatonic: -1, transposeChromatic: -2)
        #expect(clarinet.isTransposing)
        #expect(clarinet.writtenPitchOffset == 2)
        #expect(clarinet.writtenFifthsOffset == 2)
    }

    @Test func fHornAndAltoSaxAndOctaveOffsets() {
        let horn = Instrument(id: "horn", transposeDiatonic: -4, transposeChromatic: -7)
        #expect(horn.writtenPitchOffset == 7)
        #expect(horn.writtenFifthsOffset == 1)
        let altoSax = Instrument(id: "alto-sax", transposeDiatonic: -5, transposeChromatic: -9)
        #expect(altoSax.writtenPitchOffset == 9)
        #expect(altoSax.writtenFifthsOffset == 3)
        let contrabass = Instrument(id: "contrabass", transposeDiatonic: -7, transposeChromatic: -12)
        #expect(contrabass.writtenPitchOffset == 12)
        #expect(contrabass.writtenFifthsOffset == 0)
    }

    @Test(arguments: [
        (0, 0), (1, 1), (2, 1), (3, 2), (4, 2), (5, 3), (6, 3), (7, 4), (8, 5), (9, 5), (10, 6), (11, 6), (12, 7),
        (-2, -1), (-3, -2), (-7, -4), (-9, -5), (-12, -7), (-14, -8), (-21, -12), (-38, -22), (48, 28), (-48, -28),
    ])
    func `chromatic maps to MuseScore's diatonic steps`(chromatic: Int, diatonic: Int) {
        #expect(Instrument.diatonicSteps(forChromatic: chromatic) == diatonic)
    }

    @Test func `the semitone range is four octaves each way`() {
        #expect(Instrument.transposeChromaticRange == -48 ... 48)
        #expect(Instrument.transposeDiatonicRange == -29 ... 29)
    }

    @Test func `a drum kit and an all-percussion part are not transposable`() {
        let pitched = Staff()
        let percussion = Staff(group: "percussion")
        let plain = Part(id: "p", instrument: Instrument(id: "flute"), staves: [pitched])
        #expect(plain.isTransposable)
        let kit = Part(id: "k", instrument: Instrument(id: "drums", useDrumset: true), staves: [pitched])
        #expect(!kit.isTransposable)
        let allPercussion = Part(id: "a", instrument: Instrument(id: "perc"), staves: [percussion, percussion])
        #expect(!allPercussion.isTransposable)
        let mixed = Part(id: "m", instrument: Instrument(id: "mix"), staves: [percussion, pitched])
        #expect(mixed.isTransposable)
    }

    @Test func `the refusal codes are stable strings`() {
        let notTransposable = EditRefusal(operation: "SetPartTransposition", reason: .partNotTransposable(partIndex: 0))
        #expect(notTransposable.code == "edit.partNotTransposable")
        let outOfRange = EditRefusal(
            operation: "SetPartTransposition", reason: .partTranspositionOutOfRange(diatonic: 0, chromatic: 49),
        )
        #expect(outOfRange.code == "edit.partTranspositionOutOfRange")
    }
}
