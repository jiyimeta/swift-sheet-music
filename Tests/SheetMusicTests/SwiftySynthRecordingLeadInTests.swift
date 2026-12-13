#if SHEET_MUSIC_HAS_APPLE_PLATFORM_TEST_SUPPORT
    #if canImport(SwiftySynth)
        import AVFoundation
        import Foundation
        @testable import SheetMusicAudioApple
        @testable import SheetMusicAudioCore
        @testable import SheetMusicAudioSwiftySynth
        import Testing

        extension AudioEngineSerial {
            /// The recordings' lead-in on `SwiftySynthBackend`: the recordings start sounding before the start
            /// position while the score transport and the metronome wait, so what a take places just before its first
            /// note — a sung consonant — is heard.
            ///
            /// The take is a linear ramp, one step per frame, so every sample says which frame of the file was read:
            /// the lead-in's frames and the body's can be checked against the second each should play, and a dip or a
            /// fade at the junction would stand out against a level far from zero. Offline rendering, through the rig
            /// and fixtures of `SwiftySynthRecordingRenderTests`.
            @Suite("SwiftySynth recording lead-in")
            @MainActor
            struct SwiftySynthRecordingLeadInTests {
                typealias Fixtures = SwiftySynthRecordingRenderTests
                typealias Rig = SwiftySynthRecordingRenderTests.Rig

                static let sampleRate = Fixtures.sampleRate
                static let leadIn = 0.15
                /// 0.15 s at 44.1 kHz.
                static let leadInFrames = 6615
                /// The playhead's fade-in, which a lead-in starting from silence still opens with.
                static let fadeFrames = Fixtures.fadeFrames

                /// A take whose frame `n` holds `n − 16384`: a ramp through zero at frame 16384, 0.74 s long.
                static func rampTake() throws -> MappedRecording {
                    try Fixtures.recording(rate: 44100, frames: 32768) { Int16($0 - 16384) }
                }

                /// What the ramp take plays at frame `frame` of its file, interpolated as the playhead reads it.
                static func ramp(atFileFrame frame: Double) -> Float {
                    Float((frame - 16384) / 32768)
                }

                /// The largest distance of `samples[range]` from what `fileFrame` says each output frame should read.
                static func largestDeviation(
                    _ samples: [Float], over range: Range<Int>, fileFrame: (Int) -> Double,
                ) -> Float {
                    range.map { abs(samples[$0] - ramp(atFileFrame: fileFrame($0))) }.max() ?? .infinity
                }

                /// Whether an onset (`onsetOffset`) is on its frame or up to a block and a half after it: SwiftySynth
                /// sounds a note at the first 64-frame block start at or after its time.
                static func isOnTime(_ onset: Int?) -> Bool {
                    onset.map { $0 >= 0 && $0 <= 96 } == true
                }

                /// The ramp take, heard from warped second `outputStart` on.
                static func rampSegments(from outputStart: Double) -> [RecordingSegment] {
                    [RecordingSegment(sourceStart: 0, sourceEnd: 0.7, outputStart: outputStart)]
                }

                // MARK: Without a count-in

                /// At the top of a score whose first phrase starts 0.15 s before it, the lead-in plays warped seconds
                /// −0.15 ..< 0: the file's first 0.15 s, which a start at 0 never reached. The body then reads on from
                /// file second 0.15 without a break.
                @Test("from the top, the lead-in plays the phrase's opening before warped second 0, then the body")
                func leadInFromTheTopPlaysBeforeZero() async throws {
                    let font = try Fixtures.writeClickSoundFont()
                    defer { try? FileManager.default.removeItem(at: font) }
                    let rig = try await Rig.make(score: Fixtures.silentScore(), font: font)
                    defer { rig.finish() }
                    try rig.backend.setRecordingTracks([RecordingTrackRender(id: "take", recording: Self.rampTake())])
                    rig.backend.setPlaybackAlignment(warp: nil, segments: Self.rampSegments(from: -0.15))
                    rig.backend.play(recordingLeadInSeconds: Self.leadIn)
                    let samples = try rig.render(seconds: 0.4)

                    // Output frame k reads warped second −0.15 + k / 44 100, which is file frame k.
                    let whole = Self.largestDeviation(samples, over: Self.fadeFrames ..< samples.count) { Double($0) }
                    #expect(whole < 1e-4, "largest deviation from the take's own frames: \(whole)")
                    let junction = Self.leadInFrames
                    let around = Self.largestDeviation(samples, over: junction - 300 ..< junction + 300) { Double($0) }
                    let message = "around the body's first frame: \(samples[junction - 1]) | \(samples[junction]), "
                        + "largest deviation \(around)"
                    #expect(around < 1e-4, Comment(rawValue: message))
                    #expect(abs(samples[junction] - Self.ramp(atFileFrame: Double(junction))) < 1e-4)
                }

                /// The score's note at tick 0 waits out the lead-in: before it nothing sounds, and it starts on the
                /// lead-in's last frame. Without the lead-in the same note sounds at frame 0 — the probe's control.
                @Test("the score transport and its notes wait out the lead-in")
                func notesWaitOutTheLeadIn() async throws {
                    let font = try Fixtures.writeClickSoundFont()
                    defer { try? FileManager.default.removeItem(at: font) }
                    let score = Fixtures.clickScore(ticks: [0])

                    let plain = try await Rig.make(score: score, font: font)
                    plain.backend.play()
                    let control = try plain.render(seconds: 0.3)
                    plain.finish()

                    let rig = try await Rig.make(score: score, font: font)
                    defer { rig.finish() }
                    rig.backend.play(recordingLeadInSeconds: Self.leadIn)
                    let samples = try rig.render(seconds: 0.3)

                    let unheld = Fixtures.onsetOffset(in: control, expected: 0, window: 2000, threshold: 0.05)
                    #expect(Self.isOnTime(unheld), "without a lead-in: \(String(describing: unheld))")
                    let onset = Fixtures.onsetOffset(
                        in: samples, expected: Self.leadInFrames, window: 2000, threshold: 0.05,
                    )
                    #expect(Self.isOnTime(onset), "with the lead-in: \(String(describing: onset))")
                    let early = samples[..<Self.leadInFrames].map(abs).max() ?? 1
                    #expect(early == 0, "before the lead-in ends the score peaks at \(early)")
                }

                /// From a position inside the take, the lead-in plays the 0.15 s before it — which a start there used
                /// to skip, fading in at the position itself.
                @Test("from a position inside the take, the lead-in plays the 0.15 s before it")
                func leadInFromAPositionPlaysTheSecondsBeforeIt() async throws {
                    let font = try Fixtures.writeClickSoundFont()
                    defer { try? FileManager.default.removeItem(at: font) }
                    let rig = try await Rig.make(score: Fixtures.silentScore(), font: font)
                    defer { rig.finish() }
                    try rig.backend.setRecordingTracks([RecordingTrackRender(id: "take", recording: Self.rampTake())])
                    rig.backend.setPlaybackAlignment(warp: nil, segments: Self.rampSegments(from: 0))
                    // Tick 240 is 0.25 s; the seek parks half a tick before it, where the body starts.
                    rig.backend.seek(toTick: 240)
                    let start = rig.backend.currentPositionSeconds
                    try #require(start > 0.2 && start < 0.3, "parked at \(start) s")
                    rig.backend.play(recordingLeadInSeconds: Self.leadIn)
                    let samples = try rig.render(seconds: 0.3)

                    let first = start * Self.sampleRate - Double(Self.leadInFrames)
                    let deviation = Self.largestDeviation(samples, over: Self.fadeFrames ..< samples.count) {
                        first + Double($0)
                    }
                    #expect(deviation < 1e-4, "largest deviation from file frames \(first) on: \(deviation)")
                }

                /// At half speed the lead-in lasts twice its seconds and reads the take at half speed, as the music
                /// after it does.
                @Test("at half speed the lead-in lasts twice as long and reads the take at half speed")
                func leadInFollowsTheRate() async throws {
                    let font = try Fixtures.writeClickSoundFont()
                    defer { try? FileManager.default.removeItem(at: font) }
                    let held = 2 * Self.leadInFrames

                    let take = try await Rig.make(score: Fixtures.silentScore(), font: font)
                    try take.backend.setRecordingTracks([RecordingTrackRender(id: "take", recording: Self.rampTake())])
                    take.backend.setPlaybackAlignment(warp: nil, segments: Self.rampSegments(from: -0.15))
                    take.backend.setRate(0.5)
                    take.backend.play(recordingLeadInSeconds: Self.leadIn)
                    let samples = try take.render(seconds: 0.6)
                    take.finish()

                    let notes = try await Rig.make(score: Fixtures.clickScore(ticks: [0]), font: font)
                    defer { notes.finish() }
                    notes.backend.setRate(0.5)
                    notes.backend.play(recordingLeadInSeconds: Self.leadIn)
                    let heard = try notes.render(seconds: 0.6)

                    let deviation = Self.largestDeviation(samples, over: Self.fadeFrames ..< samples.count) {
                        Double($0) / 2
                    }
                    #expect(deviation < 1e-4, "largest deviation from half-speed reading: \(deviation)")
                    let onset = Fixtures.onsetOffset(in: heard, expected: held, window: 2000, threshold: 0.05)
                    #expect(Self.isOnTime(onset), "the note at half speed: \(String(describing: onset))")
                    #expect((heard[..<held].map(abs).max() ?? 1) == 0)
                }

                // MARK: With a count-in

                /// A 0.5 s count holds the score for 0.5 s with or without the lead-in; the recordings come in under
                /// its last 0.15 s and carry on into the body.
                @Test("a count-in at least as long as the lead-in keeps its length, the take sounding in its last part")
                func longCountInKeepsItsLength() async throws {
                    let font = try Fixtures.writeClickSoundFont()
                    defer { try? FileManager.default.removeItem(at: font) }
                    let count = Fixtures.frame(0.5)
                    let leadStart = count - Self.leadInFrames

                    let take = try await Rig.make(score: Fixtures.silentScore(), font: font)
                    try take.backend.setRecordingTracks([RecordingTrackRender(id: "take", recording: Self.rampTake())])
                    take.backend.setPlaybackAlignment(warp: nil, segments: Self.rampSegments(from: -0.15))
                    take.backend.play(afterCountInSeconds: 0.5, recordingLeadInSeconds: Self.leadIn)
                    let samples = try take.render(seconds: 0.8)
                    take.finish()

                    let notes = try await Rig.make(score: Fixtures.clickScore(ticks: [0]), font: font)
                    defer { notes.finish() }
                    notes.backend.play(afterCountInSeconds: 0.5, recordingLeadInSeconds: Self.leadIn)
                    let heard = try notes.render(seconds: 0.8)

                    let before = samples[..<leadStart].map(abs).max() ?? 1
                    #expect(before == 0, "before the lead-in the take peaks at \(before)")
                    let heardFrom = leadStart + Self.fadeFrames
                    let deviation = Self.largestDeviation(samples, over: heardFrom ..< samples.count) {
                        Double($0 - leadStart)
                    }
                    #expect(deviation < 1e-4, "largest deviation from the take from \(leadStart) on: \(deviation)")
                    let onset = Fixtures.onsetOffset(in: heard, expected: count, window: 2000, threshold: 0.05)
                    #expect(Self.isOnTime(onset), "the body's note: \(String(describing: onset))")
                    #expect((heard[..<count].map(abs).max() ?? 1) == 0)
                }

                /// A 0.1 s count under a 0.3 s lead-in: the hold lasts 0.3 s, the count's first click comes 0.2 s in
                /// — its transport waits too — and the body's note at 0.3 s. The take sounds from the first frame.
                @Test("a count-in shorter than the lead-in waits for it, and the hold lasts the lead-in")
                func shortCountInWaitsForTheLeadIn() async throws {
                    let font = try Fixtures.writeClickSoundFont()
                    defer { try? FileManager.default.removeItem(at: font) }
                    let held = Fixtures.frame(0.3)
                    let countStart = held - Fixtures.frame(0.1)

                    let take = try await Rig.make(score: Fixtures.silentScore(), font: font)
                    try take.backend.setRecordingTracks([RecordingTrackRender(id: "take", recording: Self.rampTake())])
                    take.backend.setPlaybackAlignment(warp: nil, segments: Self.rampSegments(from: -0.3))
                    take.backend.play(afterCountInSeconds: 0.1, recordingLeadInSeconds: 0.3)
                    let samples = try take.render(seconds: 0.5)
                    take.finish()

                    let clicks = try await Rig.make(score: Fixtures.clickScore(ticks: [0]), font: font)
                    defer { clicks.finish() }
                    // The count's click on the metronome transport, 0.1 s ahead of the score's.
                    clicks.backend.loadMetronomeSequence(Fixtures.clickScore(ticks: [0]), offsetSeconds: 0.1)
                    clicks.backend.play(afterCountInSeconds: 0.1, recordingLeadInSeconds: 0.3)
                    let heard = try clicks.render(seconds: 0.5)

                    let deviation = Self.largestDeviation(samples, over: Self.fadeFrames ..< samples.count) {
                        Double($0)
                    }
                    #expect(deviation < 1e-4, "largest deviation from the take's own frames: \(deviation)")
                    let click = Fixtures.onsetOffset(in: heard, expected: countStart, window: 2000, threshold: 0.05)
                    #expect(Self.isOnTime(click), "the count's click: \(String(describing: click))")
                    #expect((heard[..<countStart].map(abs).max() ?? 1) == 0)
                    let note = Fixtures.onsetOffset(in: heard, expected: held, window: 2000, threshold: 0.05)
                    #expect(Self.isOnTime(note), "the body's note: \(String(describing: note))")
                }
            }
        }
    #endif
#endif
