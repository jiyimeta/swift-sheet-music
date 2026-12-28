import Foundation
@testable import SheetMusicCore
import SheetMusicLoader
import SheetMusicMSCX
import Testing

/// The identifiers a derived load mints for real fixtures, pinned by digest.
///
/// **This is the cross-process check.** Each `swift test` run is a fresh process with its own `Hasher` seed, so a
/// decoder whose element order depended on `Dictionary` / `Set` iteration would mint different identifiers from one
/// run to the next — invisible to an in-process comparison, and to `Score ==`, which ignores identifiers. A digest
/// that holds across runs (and across machines, in CI) rules that out.
///
/// **When a digest changes, a parser's output shape changed:** bump `ParseIdentity.epoch` and re-pin the digests,
/// so that devices on the old and new versions mint disjoint identifiers rather than one identifier for two different
/// elements.
@Suite("Parse identity goldens")
struct ParseIdentityGoldenTests {
    private enum Fixture: String, CaseIterable {
        case musicXML = "slide-portamento.musicxml"
        case midi = "midi01-ref.mid"
        case museScore3 = "legacybend_ms3_canonical.mscx"
        case museScoreArchive = "test_lyrics.mscz"

        func bytes() throws -> Data {
            switch self {
            case .musicXML:
                try Data(contentsOf: #require(
                    TestResources.url(forResource: "slide-portamento", withExtension: "musicxml"),
                ))
            case .midi:
                try Data(contentsOf: #require(TestResources.url(forResource: "midi01-ref", withExtension: "mid")))
            case .museScore3:
                try MSCXFixtureLoader.mscxData("legacybend_ms3_canonical")
            case .museScoreArchive:
                try MSCXFixtureLoader.msczData("test_lyrics")
            }
        }

        /// FNV-1a over the encoded identifiers, in traversal order. Recorded under `ParseIdentity.epoch == 1`.
        var expectedDigest: UInt64 {
            switch self {
            case .musicXML: 3_612_065_667_570_843_893
            case .midi: 15_675_204_592_472_779_446
            case .museScore3: 17_859_851_969_448_912_694
            case .museScoreArchive: 2_661_945_812_220_177_106
            }
        }
    }

    private func load(_ data: Data, _ identity: ParseIdentity) throws -> Score {
        try ScoreLoader.loadScore(bytes: data, sourceFilename: "fixture", identity: identity)
    }

    #if DEBUG
        private func digest(_ score: Score) -> UInt64 {
            var hash: UInt64 = 0xCBF2_9CE4_8422_2325
            for id in EditingIdentityInvariants.identifiers(in: score) {
                for byte in Array("\(id.stringValue);".utf8) {
                    hash ^= UInt64(byte)
                    hash = hash &* 0x0000_0100_0000_01B3
                }
            }
            return hash
        }
    #endif

    private func staffIDs(_ score: Score) -> [EID] {
        score.parts.flatMap { part in part.staves.indices.map { part.staves.eid(at: $0) } }
    }

    #if DEBUG
        @Test(arguments: Fixture.allCases)
        private func derivedIdentifiersMatchTheGolden(_ fixture: Fixture) throws {
            let score = try load(fixture.bytes(), .derivedFromSource)
            #expect(digest(score) == fixture.expectedDigest, "\(fixture.rawValue) digest \(digest(score))")
        }
    #endif

    /// The goldens are only worth something if the fixture's staves are minted by the derived actor rather than
    /// carried by the file — a fixture whose staves carry `<eid>` would pin the file's identifiers and say nothing
    /// about the parse.
    @Test(arguments: Fixture.allCases)
    private func eachFixtureIsMintedByTheDerivedActor(_ fixture: Fixture) throws {
        let data = try fixture.bytes()
        let score = try load(data, .derivedFromSource)
        let actor = ParseIdentity.derivedActor(source: data)
        #expect(!staffIDs(score).isEmpty)
        #expect(staffIDs(score).allSatisfy { $0.first == actor }, "\(fixture.rawValue) staves carry other IDs")
    }

    #if DEBUG
        @Test(arguments: Fixture.allCases)
        private func twoDerivedLoadsAgree(_ fixture: Fixture) throws {
            let data = try fixture.bytes()
            let first = try load(data, .derivedFromSource)
            let second = try load(data, .derivedFromSource)
            #expect(digest(first) == digest(second))
        }
    #endif

    @Test func theDefaultLoadStaysRandom() throws {
        let data = try Fixture.musicXML.bytes()
        let first = try ScoreLoader.loadScore(bytes: data)
        let second = try ScoreLoader.loadScore(bytes: data)
        #expect(staffIDs(first) != staffIDs(second))
    }

    /// A file that carries its own identifiers keeps them: the derived actor only fills what the file left out.
    @Test func fileBorneIdentifiersWin() throws {
        let data = try MSCXFixtureLoader.mscxData("midi01")
        let derived = try load(data, .derivedFromSource)
        let random = try load(data, .random)
        #expect(staffIDs(derived) == staffIDs(random))
        #expect(derived.systemMeasures.indices.map { derived.systemMeasures.eid(at: $0) }
            == random.systemMeasures.indices.map { random.systemMeasures.eid(at: $0) })
    }
}
