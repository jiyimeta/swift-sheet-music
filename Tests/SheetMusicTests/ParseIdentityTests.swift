import Foundation
@testable import SheetMusicCore
import SheetMusicMSCX
import Testing

@Suite("Parse identity derived from the source bytes")
struct ParseIdentityTests {
    /// A pre-4.4 MuseScore document: no `<eid>` anywhere, so every slot is minted by the parse.
    private func bytes(title: String = "x", measures: Int = 3, staves: Int = 2) -> Data {
        let measure = "<Measure><voice><Rest><durationType>measure</durationType></Rest></voice></Measure>"
        let staffDecls = (1 ... staves).map { "<Staff id=\"\($0)\"/>" }.joined()
        let staffBodies = (1 ... staves).map {
            "<Staff id=\"\($0)\">\(String(repeating: measure, count: measures))</Staff>"
        }.joined()
        return Data("""
        <museScore version="3.02"><Score><Division>480</Division>
        <metaTag name="workTitle">\(title)</metaTag>
        <Part>\(staffDecls)<Instrument><trackName>Piano</trackName></Instrument></Part>
        \(staffBodies)</Score></museScore>
        """.utf8)
    }

    private func staffIDs(_ score: Score) -> [EID] {
        score.parts.flatMap { part in part.staves.indices.map { part.staves.eid(at: $0) } }
    }

    #if DEBUG
        private func nonColumnIDs(_ score: Score) -> [EID] {
            let columns = Set(score.systemMeasures.indices.map { score.systemMeasures.eid(at: $0) })
            return EditingIdentityInvariants.identifiers(in: score).filter { !columns.contains($0) }
        }
    #endif

    @Test func derivedActorIsStableForTheSameBytes() {
        let data = bytes()
        let first = ParseIdentity.derivedActor(source: data)
        let second = ParseIdentity.derivedActor(source: data)
        #expect(first == second)
        #expect(first != ParseIdentity.derivedActor(source: bytes(title: "y")))
    }

    @Test func derivedActorAvoidsTheReservedActors() {
        var generator = SystemRandomNumberGenerator()
        for _ in 0 ..< 10000 {
            let length = Int.random(in: 0 ... 32, using: &generator)
            let data = Data((0 ..< length).map { _ in UInt8.random(in: 0 ... 255, using: &generator) })
            let actor = ParseIdentity.derivedActor(source: data)
            #expect(actor >= 1 && actor <= UInt64.max - 3)
        }
    }

    @Test func aParseOutsideALoadStaysRandom() throws {
        let data = bytes()
        let first = try MSCXParser.parse(data)
        let second = try MSCXParser.parse(data)
        #expect(staffIDs(first) != staffIDs(second))
    }

    @Test func aRandomLoadStaysRandom() throws {
        let data = bytes()
        let first = try ParseIdentity.load(.random, source: data) { try MSCXParser.parse(data) }
        let second = try ParseIdentity.load(.random, source: data) { try MSCXParser.parse(data) }
        #expect(staffIDs(first) != staffIDs(second))
    }

    @Test func aDerivedLoadMintsTheSameIDsEveryTime() throws {
        let data = bytes()
        let first = try ParseIdentity.load(.derivedFromSource, source: data) { try MSCXParser.parse(data) }
        let second = try ParseIdentity.load(.derivedFromSource, source: data) { try MSCXParser.parse(data) }
        #if DEBUG
            let firstIDs = EditingIdentityInvariants.identifiers(in: first)
            #expect(firstIDs == EditingIdentityInvariants.identifiers(in: second))
        #endif
        #expect(staffIDs(first).allSatisfy { $0.first == ParseIdentity.derivedActor(source: data) })
    }

    @Test func differentBytesDeriveDifferentIDs() throws {
        let one = bytes(title: "one")
        let two = bytes(title: "two")
        let first = try ParseIdentity.load(.derivedFromSource, source: one) { try MSCXParser.parse(one) }
        let second = try ParseIdentity.load(.derivedFromSource, source: two) { try MSCXParser.parse(two) }
        #expect(staffIDs(first) != staffIDs(second))
    }

    #if DEBUG
        /// Two minting sites in one load (a parser's post-pass and the loader's, or a container's fallback parse)
        /// share one allocator, so the second continues the counter instead of restarting it.
        @Test func oneLoadAdvancesOneAllocator() throws {
            let data = bytes()
            func parseTwice() throws -> (Score, Score) {
                try ParseIdentity.load(.derivedFromSource, source: data) {
                    try (MSCXParser.parse(data), MSCXParser.parse(data))
                }
            }
            let (first, second) = try parseTwice()
            let union = nonColumnIDs(first) + nonColumnIDs(second)
            #expect(Set(union).count == union.count)
            let (again, againSecond) = try parseTwice()
            #expect(nonColumnIDs(again) == nonColumnIDs(first))
            #expect(nonColumnIDs(againSecond) == nonColumnIDs(second))
        }
    #endif
}
