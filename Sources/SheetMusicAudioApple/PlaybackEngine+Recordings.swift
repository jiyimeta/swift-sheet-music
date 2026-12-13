import Foundation
import SheetMusicAudioCore

/// One recording on the engine's mixer: a decoded PCM cache file (`RecordingPCMCache`) placed against the reference
/// recording's time, with its strip's mix. A recording strip sits on the same solo bus as the instrument strips
/// (`PlaybackEngine.setRecordingMix(id:volume:isMuted:isSoloed:)`).
public struct RecordingTrack: Sendable {
    /// Unique in a track list and stable across `setRecordingTracks(_:)` calls: a track whose id was already playing
    /// carries on from where it is.
    public let id: String
    /// The PCM cache file to play, mapped by `setRecordingTracks(_:)`, and kept mapped by later calls for as long as
    /// the track keeps its `id` and this URL.
    public let pcmFile: URL
    /// Seconds into the reference recording's time at which this file starts.
    public var offsetSeconds: TimeInterval
    /// The track's own transposition, on top of the reader's (`PlaybackEngine.setTranspose(semitones:)`).
    public var transposeSemitones: Int
    /// Linear gain in `0...1`, as an instrument strip's (`MixerChannel.volume`).
    public var volume: Float
    public var isMuted: Bool
    public var isSoloed: Bool

    public init(
        id: String, pcmFile: URL, offsetSeconds: TimeInterval = 0, transposeSemitones: Int = 0, volume: Float = 1,
        isMuted: Bool = false, isSoloed: Bool = false,
    ) {
        self.id = id
        self.pcmFile = pcmFile
        self.offsetSeconds = offsetSeconds
        self.transposeSemitones = transposeSemitones
        self.volume = volume
        self.isMuted = isMuted
        self.isSoloed = isSoloed
    }
}

/// A recording the engine holds: the host's description, kept current by `setRecordingMix`, and its mapped PCM.
struct LoadedRecordingTrack {
    var track: RecordingTrack
    let recording: MappedRecording
}

/// One track as the engine last handed it to the backend, so a mixer pass that resolves to the same tracks can send
/// nothing.
struct RecordingRenderKey: Equatable {
    let id: String
    let recording: ObjectIdentifier
    let offsetSeconds: TimeInterval
    let gain: Float
    let transposeSemitones: Double

    init(_ render: RecordingTrackRender) {
        id = render.id
        recording = ObjectIdentifier(render.recording)
        offsetSeconds = render.offsetSeconds
        gain = render.gain
        transposeSemitones = render.transposeSemitones
    }
}

extension PlaybackEngine {
    // MARK: Tracks and mix

    /// Replaces the recordings mixed with the score, each played at its strip's mix. Callable while playing: a track
    /// whose `id` was already playing carries on from where it is.
    ///
    /// A track that keeps its `id` and its `pcmFile` keeps the mapping it has, so a list that changes only a track's
    /// mix, offset or transposition hands the backend the same recording, and a backend reading it through a stretcher
    /// carries on rather than restarting it. A file rewritten in place under the same URL is therefore not re-read: a
    /// new file needs a new URL (`RecordingPCMCache` keys its files by content) or a new `id`.
    ///
    /// Every other file is mapped before anything changes: a file that cannot be (`MappedRecording.Failure`) throws,
    /// and the recordings already playing stay as they were. A soloed track silences every unsoloed instrument strip,
    /// so the instrument strips are re-applied too. On a backend that cannot play recordings
    /// (`SynthBackend.canPlayRecordings`) the tracks are kept and their solos still count, but nothing sounds.
    ///
    /// The tracks belong to the host, not to the score: they survive `prepare(score:)` and `teardown()`, as the
    /// alignment does (`setAlignment(warp:segments:)`). A host that switches to another score clears both
    /// (`setRecordingTracks([])`, `setAlignment(warp: nil, segments: [])`), or sets the new score's, before it plays.
    public func setRecordingTracks(_ tracks: [RecordingTrack]) throws {
        let loaded = try tracks.map { track in
            let kept = recordings.first { $0.track.id == track.id && $0.track.pcmFile == track.pcmFile }
            return try LoadedRecordingTrack(
                track: track, recording: kept?.recording ?? MappedRecording(pcmFile: track.pcmFile),
            )
        }
        recordings = loaded
        // Hand the list over even if it resolves to what was sent: a new mapping can reuse a released one's address,
        // and with it the `ObjectIdentifier` the comparison reads.
        sentRecordingRenders = nil
        applyMixerState()
        prefetchRecordings()
    }

    /// Sets a recording strip's volume (linear, applied clamped to `0...1`), mute and solo, as `setVolume`, `setMuted`
    /// and `setSoloed` set an instrument strip's. Solo is one bus across both kinds: while any instrument strip or
    /// recording is soloed, only the soloed ones sound, and un-soloing all of them gives each its own mute back. The
    /// metronome stays off the bus. No-op for an id not in the track list.
    public func setRecordingMix(id: String, volume: Float, isMuted: Bool, isSoloed: Bool) {
        guard let index = recordings.firstIndex(where: { $0.track.id == id }) else { return }
        recordings[index].track.volume = volume
        recordings[index].track.isMuted = isMuted
        recordings[index].track.isSoloed = isSoloed
        applyMixerState()
    }

    /// The recordings as the backend mixes them: each strip's volume, or 0 when it is muted or another strip is
    /// soloed; the reader's transposition plus the track's own.
    func recordingRenders(soloing: Bool) -> [RecordingTrackRender] {
        recordings.map { loaded in
            let track = loaded.track
            return RecordingTrackRender.resolved(
                id: track.id, recording: loaded.recording, offsetSeconds: track.offsetSeconds,
                transposeSemitones: track.transposeSemitones, readerTransposeSemitones: transposeSemitones,
                volume: track.volume, isMuted: track.isMuted, isSoloed: track.isSoloed, soloing: soloing,
            )
        }
    }

    /// Hands the backend the recordings as they resolve now, unless that is what it already has. The ids are the
    /// host's, so a backend keeps every playing track's position through a change of gain or transposition.
    func pushRecordingTracks(soloing: Bool) {
        let renders = recordingRenders(soloing: soloing)
        let keys = renders.map(RecordingRenderKey.init)
        guard keys != sentRecordingRenders else { return }
        sentRecordingRenders = keys
        backend?.setRecordingTracks(renders)
    }

    // MARK: Alignment

    /// The alignment the transport and the recordings follow: `warp` sets how long each stretch of the transport's
    /// clock lasts (nil = the notated tempo), and `segments` which seconds of the reference recording sound at each
    /// warped second. Callable while playing: it is a table swap on the backend, never a stop, a seek or a reload, and
    /// the new speed applies from its next synthesizer block.
    ///
    /// While one is set (`hasAlignment`), `currentTimeSeconds`, `currentTimeSecondsContinuous` and
    /// `totalTimeSeconds` report warped seconds at 100 % rate — the recording's time, which is what a seek bar under
    /// it shows — and `seek(toTimeSeconds:)` and `skip(by:)` take them. `notatedTimeSecondsContinuous` stays on the
    /// notated timeline, and `notatedSeconds(forReportedSeconds:)` / `reportedSeconds(forNotatedSeconds:)` convert
    /// between the two clocks. `setAlignment(warp: nil, segments: [])` clears it.
    ///
    /// The alignment belongs to the host, not to the score: it survives `prepare(score:)` and `teardown()`, as the
    /// recordings do (`setRecordingTracks(_:)`). A host that switches to another score clears both, or sets the new
    /// score's, before it plays.
    ///
    /// Every track plays from `segments` at its offset: this is `setAlignment(warp:segments:trackSegments:)` with no
    /// table of a track's own, and clears any such table set before.
    public func setAlignment(warp: PlaybackTimeWarp?, segments: [RecordingSegment]) {
        setAlignment(warp: warp, segments: segments, trackSegments: [:])
    }

    /// The alignment with segment tables of a track's own, for tracks placed on the timeline each on its own: a track
    /// whose `id` is a key of `trackSegments` plays from that table, whose source seconds are the track's own file
    /// seconds, so its `offsetSeconds` is not applied. Every other track plays from `segments` at its offset, as
    /// `setAlignment(warp:segments:)` has it. Callable while playing, as that one is: a table change is a table swap
    /// too, and a track read through a stretcher jumps, crossfaded, only where its new table moves what it plays. A
    /// change that regroups the stretched tracks (two tracks that shared a table no longer do) restarts the groups it
    /// changes, with the same crossfade.
    public func setAlignment(
        warp: PlaybackTimeWarp?, segments: [RecordingSegment], trackSegments: [String: [RecordingSegment]],
    ) {
        alignmentWarp = warp
        alignmentSegments = segments
        alignmentTrackSegments = trackSegments
        alignmentSpeedTable = TransportSpeedTable(warp: warp)
        alignmentSchedule = RecordingSchedule(segments: segments)
        alignmentTrackSchedules = trackSegments.mapValues { RecordingSchedule(segments: $0) }
        backend?.setPlaybackAlignment(warp: warp, segments: segments, trackSegments: trackSegments)
        prefetchRecordings()
    }

    /// Whether the transport follows an alignment: one with a span, a shared segment or a segment of a track's own
    /// table is set, on a backend that plays recordings. Time is then reported on the warped clock
    /// (`setAlignment(warp:segments:)`).
    public var hasAlignment: Bool {
        guard backend?.canPlayRecordings == true else { return false }
        return !(alignmentWarp?.spans.isEmpty ?? true) || !alignmentSegments.isEmpty
            || alignmentTrackSegments.values.contains { !$0.isEmpty }
    }

    // MARK: Lead-in

    /// The lead-in a start asks the backend for: `recordingLeadInSeconds` when there is a recording to lead in with,
    /// on a backend that plays them; 0 otherwise, and a start then holds nothing back.
    var startRecordingLeadInSeconds: TimeInterval {
        guard recordingLeadInSeconds.isFinite, recordingLeadInSeconds > 0, let backend, backend.canPlayRecordings,
              !recordings.isEmpty
        else { return 0 }
        return recordingLeadInSeconds
    }

    /// Starts `backend`'s transport — after a count-in of `afterCountInSeconds` (the sequence clock's) when given —
    /// with the recordings leading in when `startRecordingLeadInSeconds` asks for it, and through the plain calls
    /// otherwise, so a start without a lead-in is exactly the one it always was.
    func startBackend(_ backend: any SynthBackend, afterCountInSeconds countIn: TimeInterval?) {
        let leadIn = startRecordingLeadInSeconds
        switch (countIn, leadIn > 0) {
        case let (countIn?, true): backend.play(afterCountInSeconds: countIn, recordingLeadInSeconds: leadIn)
        case let (countIn?, false): backend.play(afterCountInSeconds: countIn)
        case (nil, true): backend.play(recordingLeadInSeconds: leadIn)
        case (nil, false): backend.play()
        }
    }

    // MARK: Reading ahead

    /// Wall-clock seconds of each recording read in ahead of the transport.
    nonisolated static let recordingPrefetchAheadSeconds = RecordingPrefetch.aheadSeconds
    /// File seconds read in behind each stretch as well: a stretcher primed at a jump is fed the input before it.
    nonisolated static let recordingPrefetchBehindSeconds = RecordingPrefetch.behindSeconds
    /// Cursor polls (about 30 a second) between read-aheads while playing.
    static let recordingPrefetchTickInterval = 10

    /// Asks for the pages each recording plays over the next couple of seconds to be read in now, so the render thread
    /// does not fault on them (`MappedRecording.prefetch(seconds:)`): from where the transport is, and while a loop is
    /// set also from its start, where the wrap lands. Called on the main actor after a play, a seek, a loop wrap, a new
    /// alignment or track list, and every `recordingPrefetchTickInterval` cursor polls while playing. The position is
    /// the transport's, turned into each track's file seconds by the warp and the track's table
    /// (`recordingSchedule(for:shared:own:)`); nothing of the render thread's own state is read. From the transport's
    /// position the window opens `startRecordingLeadInSeconds` earlier, which a start's lead-in plays first.
    func prefetchRecordings() {
        recordingPrefetchCountdown = Self.recordingPrefetchTickInterval
        guard let backend, backend.canPlayRecordings, !recordings.isEmpty else { return }
        var origins = [(transport: backend.currentPositionSeconds, leadIn: startRecordingLeadInSeconds)]
        if let loop = transportLoop { origins.append((transport: loop.startSeconds, leadIn: 0)) }
        for loaded in recordings {
            let reading = Self.recordingSchedule(
                for: loaded.track, shared: alignmentSchedule, own: alignmentTrackSchedules,
            )
            for origin in origins {
                let ranges = Self.recordingPrefetchRanges(
                    transportSeconds: origin.transport, rate: Double(pendingRate), table: alignmentSpeedTable,
                    schedule: reading.schedule, offset: reading.offset, leadInSeconds: origin.leadIn,
                )
                for seconds in ranges {
                    loaded.recording.prefetch(seconds: seconds)
                }
            }
        }
    }

    /// The table a track's file seconds come from, and the offset they are read at: its own table at offset 0 when
    /// `setAlignment(warp:segments:trackSegments:)` gave it one, since that table is in the file's seconds already;
    /// the shared table at the track's `offsetSeconds` otherwise.
    nonisolated static func recordingSchedule(
        for track: RecordingTrack, shared: RecordingSchedule, own: [String: RecordingSchedule],
    ) -> (schedule: RecordingSchedule, offset: TimeInterval) {
        RecordingPrefetch.schedule(forTrack: track.id, offsetSeconds: track.offsetSeconds, shared: shared, own: own)
    }

    /// The file seconds a track plays from transport second `transportSeconds` on, `recordingPrefetchAheadSeconds` of
    /// wall-clock time at `rate` (and never fewer warped seconds than that), each stretch widened back by
    /// `recordingPrefetchBehindSeconds` for the history a stretcher is primed with. `table` turns the transport second
    /// into a warped one and `schedule` the warped window into the track's file, at its `offset`. The window opens
    /// `leadInSeconds` warped seconds before the transport second, for a start whose recordings lead in.
    nonisolated static func recordingPrefetchRanges(
        transportSeconds: TimeInterval, rate: Double, table: TransportSpeedTable, schedule: RecordingSchedule,
        offset: TimeInterval, leadInSeconds: TimeInterval = 0,
    ) -> [Range<TimeInterval>] {
        RecordingPrefetch.ranges(
            transportSeconds: transportSeconds, rate: rate, table: table, schedule: schedule, offset: offset,
            leadInSeconds: leadInSeconds,
        )
    }
}
