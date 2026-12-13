#if SHEET_MUSIC_HAS_APPLE_PLATFORM_TEST_SUPPORT
    import Foundation
    @testable import SheetMusicAudioApple
    @testable import SheetMusicAudioCore
    import SheetMusicCore
    import Testing

    extension AudioEngineSerial {
        /// `PlaybackEngine.recordingLeadInSeconds` against `RecordingBackend`: which starts ask the backend for the
        /// recordings' lead-in, and which start as before. What a lead-in sounds like is
        /// `SwiftySynthRecordingLeadInTests`'.
        @Suite("PlaybackEngine recording lead-in")
        @MainActor
        final class PlaybackEngineRecordingLeadInTests {
            private struct NullResolver: SoundfontResolver {
                func soundfontURL(forBank _: UInt8, program _: UInt8, isDrums _: Bool) -> URL? {
                    nil
                }

                var defaultGMSoundfontURL: URL? {
                    nil
                }
            }

            private let backend: RecordingBackend
            private let score: Score
            private let engine: PlaybackEngine
            private let file: URL

            init() throws {
                file = try PCMCacheFixture.write(rate: 44100, frames: 4410) { _ in 1000 }
                backend = RecordingBackend()
                score = Self.makeScore()
                engine = PlaybackEngine(soundfontResolver: NullResolver(), backend: backend)
                try engine.prepare(score: score)
            }

            deinit {
                try? FileManager.default.removeItem(at: file)
            }

            /// Two 4/4 measures of quarters at the default 120 BPM, so a count-in has a whole measure to count.
            private static func makeScore() -> Score {
                let quarter = Chord(duration: .quarter, notes: [Note(pitch: 60, tpc: 14)])
                let first = Voice(elements: [.timeSignature(TimeSignature(numerator: 4, denominator: 4))]
                    + Array(repeating: VoiceElement.chord(quarter), count: 4))
                let second = Voice(elements: Array(repeating: VoiceElement.chord(quarter), count: 4))
                let part = Part(
                    id: "p",
                    instrument: Instrument(id: "i", channels: [InstrumentChannel(program: 0)]),
                    staves: [Staff(measures: [Measure(voices: [first]), Measure(voices: [second])])],
                )
                return Score(division: 480, parts: [part])
            }

            private func setTake() throws {
                try engine.setRecordingTracks([RecordingTrack(id: "take", pcmFile: file)])
            }

            @Test("a start from a cursor, a count-in and a resume after a pause all ask for the lead-in")
            func everyStartAsksForTheLeadIn() throws {
                try setTake()
                engine.recordingLeadInSeconds = 0.15

                engine.play(from: nil, in: score)
                #expect(backend.recordingLeadInSeconds == 0.15)
                #expect(backend.countInSeconds == nil)

                engine.pause()
                engine.play(from: nil, in: score)
                #expect(backend.recordingLeadInSeconds == 0.15, "a resume after a pause")

                engine.stop()
                engine.play(from: nil, in: score, countIn: true)
                let countIn = try #require(backend.countInSeconds)
                #expect(countIn > 0)
                #expect(backend.recordingLeadInSeconds == 0.15, "a count-in start")
                #expect(backend.playCallCount == 3)
            }

            @Test("a lead-in of 0, no recording, or a backend that cannot play them starts as before")
            func plainStartsStayPlain() throws {
                // The default is 0.
                try setTake()
                engine.play(from: nil, in: score)
                #expect(backend.recordingLeadInSeconds == nil)
                engine.stop()

                // No recording to lead in with.
                engine.recordingLeadInSeconds = 0.15
                try engine.setRecordingTracks([])
                engine.play(from: nil, in: score, countIn: true)
                #expect(backend.countInSeconds != nil)
                #expect(backend.recordingLeadInSeconds == nil)
                engine.stop()

                // A backend that mixes no recordings.
                try setTake()
                backend.canPlayRecordings = false
                engine.play(from: nil, in: score)
                #expect(backend.recordingLeadInSeconds == nil)
                #expect(backend.playCallCount == 3)
            }
        }
    }
#endif
