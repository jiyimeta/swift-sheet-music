import SheetMusicAudioCore

// The recordings' lead-in: a start that holds the score transport for a moment while the recordings already sound, so
// what a recording places just before the start position — a sung consonant ahead of its note, a breath — is heard
// instead of cut. Meanwhile the recordings run on a clock of their own, on warped seconds at the user's rate, that
// reaches the body's first frame as the lead-in runs out; the body then reads them from exactly where the lead-in left
// them, so the junction is neither a jump nor a fade.
//
// A count-in shares the hold: each runs in the hold's last frames, so both end on the body's first frame
// (`HeldStart.nextSlice`).

/// One slice of a held start (`HeldStart.nextSlice`): frames over which the score transport waits, and what else
/// happens during them.
package struct HeldStartSlice: Equatable {
    package let frames: Int
    /// The metronome transport counts in: it advances and its clicks sound.
    package let countsIn: Bool
    /// The recordings sound, on the lead-in's clock (`PlaybackAlignmentState.mixRecordingLeadIn`).
    package let leadsIn: Bool

    package init(frames: Int, countsIn: Bool, leadsIn: Bool) {
        self.frames = frames
        self.countsIn = countsIn
        self.leadsIn = leadsIn
    }
}

/// How the frames before a start's body are shared between its count-in and its recordings' lead-in.
package enum HeldStart {
    /// The next slice of a start that still owes `countInFrames` of count-in and `leadInFrames` of lead-in, at most
    /// `limit` frames long; nil when neither is owed or `limit` is not positive.
    ///
    /// The score transport waits for the longer of the two, and each runs in the wait's last frames, so both end on
    /// the body's first frame: a count-in at least as long as the lead-in keeps its length, the recordings coming in
    /// under its end; a shorter one waits, its transport too, until the lead-in has run the difference. A slice ends
    /// where the shorter one joins, so every frame of it does the same. With no lead-in owed the one slice is the
    /// count-in's, as long as it always was.
    package static func nextSlice(countInFrames: Int, leadInFrames: Int, limit: Int) -> HeldStartSlice? {
        let countIn = max(0, countInFrames)
        let leadIn = max(0, leadInFrames)
        let held = max(countIn, leadIn)
        guard held > 0, limit > 0 else { return nil }
        let countsIn = countIn == held
        let leadsIn = leadIn == held
        let untilJoined = countsIn && leadsIn ? held : held - min(countIn, leadIn)
        return HeldStartSlice(frames: min(limit, untilJoined), countsIn: countsIn, leadsIn: leadsIn)
    }
}

extension PlaybackAlignmentState {
    /// The frames a lead-in of `seconds` lasts: warped seconds — the recordings' time at 100 %, as their segments count
    /// it — at the user's rate, so at half speed it lasts twice as long, as the music does. 0 for no lead-in.
    package func recordingLeadInFrames(seconds: Double, sampleRate: Double) -> Int {
        guard seconds.isFinite, seconds > 0, sampleRate > 0 else { return 0 }
        return Int((seconds / userSpeed * sampleRate).rounded())
    }

    /// Mixes the next frames of the lead-in into `left` / `right` — all of them, or the frames still owed
    /// (`recordingLeadInFramesRemaining`) when that is fewer — and counts them off. The recordings advance `userSpeed`
    /// warped seconds per second, on a clock laid out at each call to reach the warped second of `bodyTransportStart`
    /// — where the waiting transport stands, the body's first frame — as the lead-in runs out; a table swap or a
    /// reposition during the lead-in therefore moves only what is still to come. Allocation-free.
    package mutating func mixRecordingLeadIn(
        into left: UnsafeMutableBufferPointer<Float>, _ right: UnsafeMutableBufferPointer<Float>,
        bodyTransportStart: Double, sampleRate: Double,
    ) {
        let frames = min(left.count, recordingLeadInFramesRemaining)
        guard frames > 0 else { return }
        let outputPerFrame = userSpeed / sampleRate
        let bodyOutput = speedTable.outputSeconds(atTransport: bodyTransportStart)
        let clock = ChunkClock(
            outputStart: bodyOutput - Double(recordingLeadInFramesRemaining) * outputPerFrame,
            outputPerFrame: outputPerFrame,
        )
        RecordingRender.mixRecordings(
            into: UnsafeMutableBufferPointer(rebasing: left[0 ..< frames]),
            UnsafeMutableBufferPointer(rebasing: right[0 ..< frames]),
            clock: clock, sampleRate: sampleRate, alignment: &self,
        )
        recordingLeadInFramesRemaining -= frames
    }
}
