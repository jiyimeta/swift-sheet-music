#if SHEET_MUSIC_HAS_APPLE_PLATFORM_TEST_SUPPORT
    import Foundation
    import Testing

    /// `OMR_MSCZ_LIST_FILE`'s filter: a song group split's population, named from Python.
    @MainActor
    struct MSCZCaseListTests {
        /// A name written decomposed on disk (`ガ` as `カ` + U+3099) is still found by its composed spelling, and a
        /// file the list does not name is not swept.
        @Test func aListedNameMatchesWhicheverNormalizationTheDiskUses() throws {
            let base = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
            defer { try? FileManager.default.removeItem(at: base) }
            let mscz = base.appendingPathComponent("mscz/dir")
            let pdf = base.appendingPathComponent("pdf/dir")
            try FileManager.default.createDirectory(at: mscz, withIntermediateDirectories: true)
            try FileManager.default.createDirectory(at: pdf, withIntermediateDirectories: true)
            let decomposed = "ガ".decomposedStringWithCanonicalMapping
            for stem in [decomposed, "other"] {
                try Data().write(to: mscz.appendingPathComponent("\(stem).mscz"))
                try Data().write(to: pdf.appendingPathComponent("\(stem).pdf"))
            }
            let cases = MSCZGroundTruthSweep.cases(
                msczRoot: base.appendingPathComponent("mscz"), pdfRoot: base.appendingPathComponent("pdf"),
                limit: 0, listed: ["dir/ガ.mscz".precomposedStringWithCanonicalMapping],
            )
            #expect(cases.count == 1)
            #expect(cases.first?.name.precomposedStringWithCanonicalMapping == "dir/ガ.mscz")
            let all = MSCZGroundTruthSweep.cases(
                msczRoot: base.appendingPathComponent("mscz"), pdfRoot: base.appendingPathComponent("pdf"), limit: 0,
            )
            #expect(all.count == 2)
        }
    }
#endif
