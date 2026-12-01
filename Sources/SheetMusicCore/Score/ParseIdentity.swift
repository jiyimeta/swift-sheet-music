import SheetMusicFoundation

/// How a parse mints the identifiers a file does not carry.
///
/// `.random` is what every parse did before this existed and stays the default: a fresh `EIDAllocator()` per minting
/// site, with a random actor. `.derivedFromSource` makes the actor a function of the bytes being parsed, so two
/// devices that parse the same bytes mint the same identifiers. A host that lets two independently imported copies of
/// one file meet later (folino's group fold) needs that: the copies only share a three-way merge base if the base's
/// staves, parts and lane elements carry the same identifiers on both sides. Columns never needed this. They already
/// take positional identifiers (`ColumnIdentity`).
///
/// **Only an explicit load is affected.** `load(_:source:_:)` scopes the identity to its body. Every parse outside one
/// keeps minting at random, the clipboard round trip (`RangeCopyPayload`) included. So do the editor and the encoder:
/// an edit is never minted from a derived actor, because two devices continuing one derived sequence would mint the
/// same identifier for different inserts.
public enum ParseIdentity: Sendable, Equatable {
    case random
    case derivedFromSource

    /// Mixed into every derived actor. **Bump it when a parser's output for identifier-less input changes shape** —
    /// elements added, removed or reordered — so that devices on different versions mint disjoint identifiers (which
    /// a three-way merge reports as a layout difference, the safe answer) instead of the same identifier for
    /// different elements. `ParseIdentityGoldenTests` fails when that happens. The package version is deliberately
    /// not mixed in: every release would then change every identifier.
    public static let epoch: UInt64 = 1

    /// Runs `body` as one load. Under `.derivedFromSource` every parse inside it mints from ONE allocator whose actor is
    /// derived from `source`: a second minting site in the same load (the loader's post-pass after the parser's, a
    /// container's fallback parse) continues the counter instead of restarting it, which would mint an identifier
    /// twice.
    public static func load<R>(_ identity: ParseIdentity, source: Data, _ body: () throws -> R) rethrows -> R {
        switch identity {
        case .random:
            return try ParseIdentityContext.$box.withValue(nil, operation: body)
        case .derivedFromSource:
            let box = ParseAllocatorBox(EIDAllocator(actor: derivedActor(source: source)))
            return try ParseIdentityContext.$box.withValue(box, operation: body)
        }
    }

    /// FNV-1a over the bytes, mixed with `epoch` through splitmix64's finalizer, then mapped into `1 ... .max - 3` —
    /// clear of `0` and `.max` (which `EIDAllocator(actor:)` refuses) and of `ColumnIdentity`'s two actors. Pure
    /// Swift on purpose: the hosts include Android and wasm, where no SHA-256 is at hand. A collision between two
    /// unrelated files costs nothing — identifiers only need to be unique within one score.
    package static func derivedActor(source: Data) -> UInt64 {
        var hash: UInt64 = 0xCBF2_9CE4_8422_2325
        for byte in source {
            hash ^= UInt64(byte)
            hash = hash &* 0x0000_0100_0000_01B3
        }
        var mixed = hash ^ (epoch &* 0x9E37_79B9_7F4A_7C15)
        mixed = (mixed ^ (mixed >> 30)) &* 0xBF58_476D_1CE4_E5B9
        mixed = (mixed ^ (mixed >> 27)) &* 0x94D0_49BB_1331_11EB
        mixed ^= mixed >> 31
        return 1 + mixed % (UInt64.max - 3)
    }
}

/// The allocator a derived load shares between its minting sites. A class so that each site advances the one value
/// in place. `@unchecked Sendable` because a load runs synchronously on the thread that called `load`, and the
/// TaskLocal that carries it is visible to that call alone.
final class ParseAllocatorBox: @unchecked Sendable {
    var allocator: EIDAllocator

    init(_ allocator: EIDAllocator) {
        self.allocator = allocator
    }
}

enum ParseIdentityContext {
    @TaskLocal static var box: ParseAllocatorBox?
}

extension Score {
    /// The minting post-pass every parser runs once its score is decoded: the current load's shared allocator when one
    /// is derived, a fresh random one otherwise.
    package mutating func assignMissingIDsForParse() {
        if let box = ParseIdentityContext.box {
            assignMissingIDs(using: &box.allocator)
        } else {
            var ids = EIDAllocator()
            assignMissingIDs(using: &ids)
        }
    }
}
