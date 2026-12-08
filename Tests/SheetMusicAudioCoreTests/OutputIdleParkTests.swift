@testable import SheetMusicAudioCore
import Testing

/// When an output that renders on its own thread parks (the Windows engine's): after the minimum quiet when nothing
/// has sounded since it started, after the policy's grace when something has, and never while anything holds sound or
/// is still audible.
struct OutputIdleParkTests {
    private let rate = 48000.0
    /// One WASAPI-sized callback: 10 ms at 48 kHz.
    private let block = 480

    /// Feeds `seconds` of blocks, all `quiet` or all not, and answers how many blocks in the first park call came — nil
    /// when none did.
    private func feed(
        _ park: inout OutputIdlePark, seconds: Double, quiet: Bool, bluetooth: Bool? = false,
    ) -> Int? {
        let blocks = Int((seconds * rate / Double(block)).rounded())
        let parkedAt = (0 ..< blocks).first { _ in
            park.observe(frames: block, quiet: quiet, sampleRate: rate, outputIsBluetooth: bluetooth)
        }
        return parkedAt.map { $0 + 1 }
    }

    @Test func aBlockIsQuietOnlyWhenNothingHoldsSoundAndNothingIsAudible() {
        #expect(OutputIdlePark.isQuiet(holdsSound: false, peak: 0))
        #expect(OutputIdlePark.isQuiet(holdsSound: false, peak: 0.5e-5))
        // A tail at -90 dBFS still rings.
        #expect(!OutputIdlePark.isQuiet(holdsSound: false, peak: 3.2e-5))
        // A transport playing a silent passage, or a held preview of a decayed note, still holds the output.
        #expect(!OutputIdlePark.isQuiet(holdsSound: true, peak: 0))
    }

    /// A loaded score with nothing played: the output parks after the minimum quiet, whatever the grace — loading a
    /// score never holds the device on its own.
    @Test func anOutputThatHasNotSoundedParksAfterTheMinimumWhateverTheGrace() throws {
        var park = OutputIdlePark(policy: .deferred(grace: .seconds(60)))
        let blocks = try #require(feed(&park, seconds: 2, quiet: true))
        #expect(Double(blocks * block) / rate == OutputIdlePark.minimumQuietSeconds)
    }

    @Test func immediateParksAfterTheMinimumQuietFollowingASound() throws {
        var park = OutputIdlePark(policy: .immediate)
        #expect(feed(&park, seconds: 1, quiet: false) == nil)
        let blocks = try #require(feed(&park, seconds: 2, quiet: true))
        #expect(Double(blocks * block) / rate == OutputIdlePark.minimumQuietSeconds)
    }

    @Test func deferredWaitsOutItsGraceAfterASound() throws {
        var park = OutputIdlePark(policy: .deferred(grace: .seconds(3)))
        _ = feed(&park, seconds: 0.1, quiet: false)
        let blocks = try #require(feed(&park, seconds: 5, quiet: true))
        #expect(Double(blocks * block) / rate == 3)
    }

    /// A tail or a second note inside the grace starts the quiet over: the grace counts from the last sound.
    @Test func aSoundInsideTheGraceStartsTheCountOver() throws {
        var park = OutputIdlePark(policy: .deferred(grace: .seconds(2)))
        _ = feed(&park, seconds: 0.1, quiet: false)
        #expect(feed(&park, seconds: 1.5, quiet: true) == nil)
        _ = feed(&park, seconds: 0.1, quiet: false)
        let blocks = try #require(feed(&park, seconds: 3, quiet: true))
        #expect(Double(blocks * block) / rate == 2)
    }

    @Test func bluetoothDecidesTheGraceOnlyUnderTheBluetoothPolicy() throws {
        var wired = OutputIdlePark(policy: .deferredOnBluetoothOutput(grace: .seconds(4)))
        _ = feed(&wired, seconds: 0.1, quiet: false)
        let wiredBlocks = try #require(feed(&wired, seconds: 5, quiet: true, bluetooth: false))
        #expect(Double(wiredBlocks * block) / rate == OutputIdlePark.minimumQuietSeconds)

        var bluetooth = OutputIdlePark(policy: .deferredOnBluetoothOutput(grace: .seconds(4)))
        _ = feed(&bluetooth, seconds: 0.1, quiet: false, bluetooth: true)
        let bluetoothBlocks = try #require(feed(&bluetooth, seconds: 5, quiet: true, bluetooth: true))
        #expect(Double(bluetoothBlocks * block) / rate == 4)
    }

    /// An output whose transport cannot be read keeps a Bluetooth-only grace: the warm output costs a minute of a
    /// stream, the cold one a lag before every note on a Bluetooth headset.
    @Test func anUnreadableOutputKeepsTheBluetoothGrace() throws {
        var unknown = OutputIdlePark(policy: .deferredOnBluetoothOutput(grace: .seconds(4)))
        _ = feed(&unknown, seconds: 0.1, quiet: false, bluetooth: nil)
        let blocks = try #require(feed(&unknown, seconds: 5, quiet: true, bluetooth: nil))
        #expect(Double(blocks * block) / rate == 4)
    }

    /// After a park the output starts afresh: a resume that brings no sound parks again after the minimum.
    @Test func aParkForgetsTheSound() throws {
        var park = OutputIdlePark(policy: .deferred(grace: .seconds(3)))
        _ = feed(&park, seconds: 0.1, quiet: false)
        _ = try #require(feed(&park, seconds: 4, quiet: true))
        park.didPark()
        let blocks = try #require(feed(&park, seconds: 2, quiet: true))
        #expect(Double(blocks * block) / rate == OutputIdlePark.minimumQuietSeconds)
    }

    @Test func theGraceNeverDropsBelowTheMinimum() throws {
        var park = OutputIdlePark(policy: .deferred(grace: .milliseconds(100)))
        _ = feed(&park, seconds: 0.1, quiet: false)
        let blocks = try #require(feed(&park, seconds: 2, quiet: true))
        #expect(Double(blocks * block) / rate == OutputIdlePark.minimumQuietSeconds)
    }

    @Test func thePolicyGraceIsShared() {
        #expect(PlaybackIdleParkPolicy.immediate.grace(outputIsBluetooth: true) == .zero)
        #expect(PlaybackIdleParkPolicy.deferred(grace: .seconds(5)).grace(outputIsBluetooth: false) == .seconds(5))
        #expect(PlaybackIdleParkPolicy.deferredOnBluetoothOutput(grace: .seconds(5)).grace(outputIsBluetooth: false)
            == .zero)
        #expect(PlaybackIdleParkPolicy.deferredOnBluetoothOutput(grace: .seconds(5)).grace(outputIsBluetooth: true)
            == .seconds(5))
    }
}
