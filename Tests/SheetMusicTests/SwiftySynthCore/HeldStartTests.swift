#if canImport(SheetMusicAudioSwiftySynthCore)
    import SheetMusicAudioSwiftySynthCore
    import Testing

    /// How a held start shares its frames between the count-in and the recordings' lead-in: each in the hold's last
    /// frames, so both end on the body's first frame.
    struct HeldStartTests {
        /// The slices `HeldStart.nextSlice` cuts from the given debts in calls of at most `limit` frames.
        private static func slices(countIn: Int, leadIn: Int, limit: Int) -> [HeldStartSlice] {
            var countIn = countIn
            var leadIn = leadIn
            var slices: [HeldStartSlice] = []
            while let slice = HeldStart.nextSlice(countInFrames: countIn, leadInFrames: leadIn, limit: limit) {
                slices.append(slice)
                if slice.countsIn { countIn -= slice.frames }
                if slice.leadsIn { leadIn -= slice.frames }
            }
            return slices
        }

        @Test func `without a lead-in the count-in is one slice, as long as it always was`() {
            #expect(Self.slices(countIn: 300, leadIn: 0, limit: 512) == [
                HeldStartSlice(frames: 300, countsIn: true, leadsIn: false),
            ])
            #expect(HeldStart.nextSlice(countInFrames: 0, leadInFrames: 0, limit: 512) == nil)
            #expect(HeldStart.nextSlice(countInFrames: -5, leadInFrames: 0, limit: 512) == nil)
        }

        @Test func `a count-in longer than the lead-in keeps its length, the lead-in in its last frames`() {
            #expect(Self.slices(countIn: 1000, leadIn: 300, limit: 4096) == [
                HeldStartSlice(frames: 700, countsIn: true, leadsIn: false),
                HeldStartSlice(frames: 300, countsIn: true, leadsIn: true),
            ])
        }

        @Test func `a count-in shorter than the lead-in waits until the lead-in has run the difference`() {
            #expect(Self.slices(countIn: 100, leadIn: 300, limit: 4096) == [
                HeldStartSlice(frames: 200, countsIn: false, leadsIn: true),
                HeldStartSlice(frames: 100, countsIn: true, leadsIn: true),
            ])
            #expect(Self.slices(countIn: 0, leadIn: 300, limit: 4096) == [
                HeldStartSlice(frames: 300, countsIn: false, leadsIn: true),
            ])
        }

        @Test func `a slice never outruns the render call`() {
            let slices = Self.slices(countIn: 1000, leadIn: 300, limit: 256)
            #expect(slices.allSatisfy { $0.frames <= 256 })
            #expect(slices.filter { !$0.leadsIn }.map(\.frames).reduce(0, +) == 700)
            #expect(slices.filter(\.leadsIn).map(\.frames).reduce(0, +) == 300)
            #expect(HeldStart.nextSlice(countInFrames: 1000, leadInFrames: 300, limit: 0) == nil)
        }
    }
#endif
