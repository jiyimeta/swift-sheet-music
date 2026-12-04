import Foundation
@testable import SheetMusicCore
import Testing

/// One end-to-end replay chain: a fixture, a script over it, and the two places its recorded output lives (an
/// Android instrumented-test asset directory and a pair of web fixture files).
///
/// The three replay suites — `EditReplayGoldenTests` (JNI wire bytes), `EditReplayWebGoldenTests` (web fixture
/// JSON, cross-checked against the Android goldens) and `EditReplayDeterminismTests` (two host sessions agreeing)
/// — are each parameterized over `all`, so adding a chain here adds it to every suite at once rather than
/// duplicating three near-identical tests per chain. Every path a suite touches (`assetsDir`, the web fixture
/// stems, the Android `goldens.txt` it cross-checks, the fixture builder, the distinct-fingerprint floor) is read
/// off the chain rather than hard-coded, which is what makes the parameterization total: a suite that still named
/// `editReplay/` directly would silently verify the standard chain twice.
struct ReplayChain: Sendable, CustomTestStringConvertible {
    /// Identifies the chain in test output; also the only thing `testDescription` shows, so it has to be short.
    let name: String
    /// Directory name under `Android/SheetMusicAndroid/src/androidTest/assets/`.
    let androidAssetDir: String
    /// File name of the instrumented test that replays this chain on a device, under
    /// `Android/SheetMusicAndroid/src/androidTest/kotlin/io/github/jiyimeta/sheetmusic/`. Read by
    /// `EditReplayGoldenTests`'s step-count gate: that test's hand-maintained `EXPECTED_STEP_COUNT` has to equal
    /// `steps(_:).count`, and nothing but an emulator run used to say so.
    let androidTestFileName: String
    /// Basename (no extension) of the chain's `Web/sheet-music-web/test/fixtures/` `.mscx` / `.json` pair.
    let webFixtureStem: String
    /// Builds a fresh score for the chain. A closure rather than a stored `Score` so every consumer starts from an
    /// independent value — the determinism test seeds two sessions and must not hand them the same instance.
    let fixture: @Sendable () -> Score
    /// The chain's steps, over the staff the caller nominates as the primary one (part 0, staff 0 in practice).
    let steps: @Sendable (StaffAddress) -> [EditReplayStep]
    /// How much fingerprint spread the chain must show. A script every step of which got refused would produce a
    /// flat sequence and "prove" determinism trivially; this floor rules that out. It is per-chain because the
    /// chains differ in length and in how many of their steps are deliberate no-ops on the fingerprint.
    let minimumDistinctFingerprints: Int

    var testDescription: String {
        name
    }

    /// `fixture()`, with every element identified before the caller ever
    /// encodes it — for a byte-stable golden MSCX comparison.
    ///
    /// `fixture()` returns every element unassigned, and `MSCXEncoder.encode`'s
    /// last-resort fill (`MSCXEncoder.swift`) mints gaps from a fresh
    /// `EIDAllocator()`, whose actor is drawn at random per process
    /// (`EIDAllocator.init()`). Since Chord/Rest/Note write `<eid>` for a v4
    /// target, encoding the bare `fixture()` twice — once now, once on the
    /// next `swift test` invocation — would write two different (but
    /// equally valid) sets of identifiers, and the committed `fixture.mscx`
    /// / web `.mscx` goldens could never compare byte-identical across runs.
    /// A fixed, non-sentinel actor makes the assignment (and so the
    /// resulting bytes) the same on every call.
    func identifiedFixture() -> Score {
        var score = fixture()
        var allocator = EIDAllocator(actor: 1)
        score.assignMissingIDs(using: &allocator)
        return score
    }

    /// SP0/SP1's original chain: twenty-three note- and slot-level steps over `EditingFixtures.replayFixture()`.
    ///
    /// One deliberate exception, 2026-10-31: the fingerprint after step 12b (removing 3/16, re-barring back to 4/4)
    /// and every one after it moved when rests stopped taking a dot where the beat is undotted. The re-bar spells its
    /// columns through `RhythmSpelling`, and two of measure 1's rest columns that were dotted eighths (from 9/16 and
    /// from 12/16) are now a sixteenth and an eighth, and an eighth and a sixteenth; nothing else in the score
    /// differs. An engine change, not a wire one: no `step-N.bin` changed.
    static let standard = ReplayChain(
        name: "standard",
        androidAssetDir: "editReplay",
        androidTestFileName: "EditSessionReplayTest.kt",
        webFixtureStem: "edit-replay",
        fixture: { EditingFixtures.replayFixture() },
        steps: { EditReplayScript.standard(staff: $0) },
        minimumDistinctFingerprints: 10,
    )

    /// The edit-command parity project's chain: ninety-two steps over `EditingFixtures.parityFixture()` covering
    /// every intent the project appended, 30…73 — the structural group in steps 1…10, the range group in steps
    /// 11…19, the mark group in steps 20…40, the note / chord group in steps 41…61, the visibility group in steps
    /// 64…72 (prepared by two `inputNote`s in steps 62 / 63), the spanner group in steps 73…88 and the harmony
    /// group in steps 89…92 — which the standard chain predates and therefore never encodes.
    ///
    /// FROZEN, like `standard`, since intent 73 landed: the catalogue is complete, so this chain is never extended
    /// and never re-recorded. A `step-N.bin`, `goldens.txt` line or `edit-replay-parity.json` byte that changes is
    /// a wire or fingerprint regression to fix, not a golden to refresh — the same reading `EditReplayGoldenTests`
    /// gives the standard chain. A future intent family starts a third chain.
    ///
    /// One deliberate exception, 2026-10-26: the fingerprint after step 43 (the acciaccatura D♯4) moved when
    /// renotation began keeping grace-note glyphs true, as MuseScore does — the grace now carries its ♯. An engine
    /// change, not a wire one: no `step-N.bin` changed, and every other fingerprint stayed put.
    ///
    /// And a second, the same day: the fingerprint after step 46 (the `.between` tremolo) moved when making a two-note
    /// tremolo began writing both chords twice as long as they last (`Chord.isWrittenDoubled`), as MuseScore's
    /// `Chord::setTremoloTwoChord` does. Again an engine change: no `step-N.bin` changed, and step 47, which breaks
    /// the pair, still lands back on step 44's fingerprint.
    static let parity = ReplayChain(
        name: "parity",
        androidAssetDir: "editReplay-parity",
        androidTestFileName: "EditSessionReplayParityTest.kt",
        webFixtureStem: "edit-replay-parity",
        fixture: { EditingFixtures.parityFixture() },
        steps: { EditReplayScript.parity(staff: $0) },
        // Actual is 61 of 93 recorded values as of the harmony group (73) landing and the chain freezing — the
        // three the group adds on top of the 58 the spanner group left. The floor keeps the margin group 5 chose
        // when it replaced a floor sitting exactly ON the actual: four below, tight enough that the harmony steps
        // are load-bearing, loose enough not to flake on a harmless coincidence.
        minimumDistinctFingerprints: 57,
    )

    /// The macOS score-text-entry project's chain (spec 2026-09-07): fifteen steps over
    /// `EditingFixtures.twoConsecutiveC4Chords()` covering both intents this project appended —
    /// `setLyricSyllables` (74) in steps 1…6 and `setTextVisible` (75) in steps 7…15. A third chain rather than a
    /// fifth group on `.parity`: see `EditReplayScript.lyrics`'s own doc comment for why `.parity`'s freeze does
    /// not extend to it, and for why 75 extended this chain instead of starting a fourth.
    ///
    /// NOT frozen, unlike `standard` and `parity`: this project's catalogue is still open, so a further intent of
    /// its own appends steps here. What that costs is stated where it is paid — appending never rewrites an
    /// existing `step-N.bin` or `goldens.txt` line, so a byte that DOES change under a recording is still a
    /// regression to read rather than a golden to refresh.
    static let lyrics = ReplayChain(
        name: "lyrics",
        androidAssetDir: "editReplay-lyrics",
        androidTestFileName: "EditSessionReplayLyricsTest.kt",
        webFixtureStem: "edit-replay-lyrics",
        fixture: { EditingFixtures.twoConsecutiveC4Chords() },
        steps: { EditReplayScript.lyrics(staff: $0) },
        // Actual is 12 of 16 recorded values (steps 3/4 and 9/10 each repeat an earlier one) — one below the
        // actual, the margin the chain chose when it was six steps long.
        minimumDistinctFingerprints: 11,
    )

    /// The selection-and-editing project's accepting-path chain for intents 76...79, extended by the
    /// properties-inspector project to 80...83. The script documents its state transitions, three-state font
    /// patch and hand-derived fingerprint floor.
    static let properties = ReplayChain(
        name: "properties",
        androidAssetDir: "editReplay-properties",
        androidTestFileName: "EditSessionReplayPropertiesTest.kt",
        webFixtureStem: "edit-replay-properties",
        fixture: { EditingFixtures.twoConsecutiveC4Chords() },
        steps: { EditReplayScript.properties(staff: $0) },
        // Initial state + seven new states from intents 76...79, plus two from the note flags (80/81) appended
        // for the properties-inspector project: `Note.isSmall` and `Note.play` are hashed, so each of steps 12
        // and 13 introduces a new state. The three offset / auto-place steps (82/83, steps 15...17) add recorded
        // steps and no distinct fingerprints — neither field is hashed, deliberately (see
        // `ElementPropertyFingerprintTests`). No recorded count supplies this floor: each of the nine authored
        // changes that do move the fingerprint must contribute to the expected spread.
        minimumDistinctFingerprints: 10,
    )

    /// Intent 97's chain, `setOrnament`: a chain of its own because `standard` and `parity` are frozen and the other
    /// two are other projects' families. Its index is final since 4.47.0 carried it.
    static let ornaments = ReplayChain(
        name: "ornaments",
        androidAssetDir: "editReplay-ornaments",
        androidTestFileName: "EditSessionReplayOrnamentsTest.kt",
        webFixtureStem: "edit-replay-ornaments",
        fixture: { EditingFixtures.twoConsecutiveC4Chords() },
        steps: { EditReplayScript.ornaments(staff: $0) },
        // The initial state and the five the script introduces, derived before recording: see the script's doc comment.
        minimumDistinctFingerprints: 6,
    )

    /// Intent 98's chain, `setStemDirection`: a chain of its own, as `ornaments` is, over a fixture that holds both an
    /// unbeamed chord and a beam group, since the command writes the two differently.
    ///
    /// **Its index is final** (`EditIntentCodec`'s doc comment): every `step-N.bin` and the web fixture's payloads are
    /// recorded against 98.
    static let stemDirection = ReplayChain(
        name: "stemDirection",
        androidAssetDir: "editReplay-stemDirection",
        androidTestFileName: "EditSessionReplayStemDirectionTest.kt",
        webFixtureStem: "edit-replay-stem-direction",
        fixture: { EditingFixtures.quarterAndFourBeamedEighths() },
        steps: { EditReplayScript.stemDirection(staff: $0) },
        // The initial state and the three the script introduces, derived before recording: see the script's doc
        // comment.
        minimumDistinctFingerprints: 4,
    )

    /// Intent 99's chain, `setTextPlacementStyle`: a chain of its own, as `stemDirection` is. Every style write in it
    /// moves `Score.stableFingerprint`, which walks the Style's text positions; the chord-visibility writes the script
    /// interleaves date from before it did (see the script's doc comment).
    ///
    /// **Its index is final** (`EditIntentCodec`'s doc comment): every `step-N.bin` and the web fixture's payloads are
    /// recorded against 99.
    ///
    /// One deliberate exception, 2026-12-02: the fingerprints after steps 1, 2, 4, 5 and 6 — every state whose Style
    /// holds a position — moved when the fingerprint began walking the Style's text positions (4.48.0); the initial one
    /// and the one after step 3 stayed put. An engine change, not a wire one: no `step-N.bin` changed.
    static let textPlacementStyle = ReplayChain(
        name: "textPlacementStyle",
        androidAssetDir: "editReplay-textPlacementStyle",
        androidTestFileName: "EditSessionReplayTextPlacementStyleTest.kt",
        webFixtureStem: "edit-replay-text-placement-style",
        fixture: { EditingFixtures.twoConsecutiveC4Chords() },
        steps: { EditReplayScript.textPlacementStyle(staff: $0) },
        // The initial state and the four the script introduces, derived before recording: see the script's doc comment.
        minimumDistinctFingerprints: 5,
    )

    /// Intent 100's chain, `setPartTransposition`: a chain of its own, as `textPlacementStyle` is.
    /// `Score.stableFingerprint` walks a part's transposition (tag 143), so each transposition write moves a
    /// fingerprint; the script keeps one chord-visibility write after the first, which proves later steps apply on top
    /// of a changed score (see the script's doc comment).
    ///
    /// **Its index is provisional** (`EditIntentCodec`'s doc comment): should 100 be renumbered before a release, every
    /// `step-N.bin` and the web fixture's payloads are re-recorded for it. That is the one re-recording this chain
    /// expects; its fingerprints do not move with it. They moved once already, 2026-12-05, when the fingerprint began
    /// walking a part's transposition: an engine change, not a wire one, so no `step-N.bin` changed.
    static let partTransposition = ReplayChain(
        name: "partTransposition",
        androidAssetDir: "editReplay-partTransposition",
        androidTestFileName: "EditSessionReplayPartTranspositionTest.kt",
        webFixtureStem: "edit-replay-part-transposition",
        fixture: { EditingFixtures.twoConsecutiveC4Chords() },
        steps: { EditReplayScript.partTransposition(staff: $0) },
        // The initial state and the four the script introduces, derived before recording: see the script's doc comment.
        minimumDistinctFingerprints: 5,
    )

    static let all: [ReplayChain] = [
        .standard, .parity, .lyrics, .properties, .ornaments, .stemDirection, .textPlacementStyle, .partTransposition,
    ]
}
