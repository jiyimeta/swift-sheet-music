#if SHEET_MUSIC_HAS_APPLE_PLATFORM_TEST_SUPPORT
    import Foundation
    @testable import SheetMusicCore
    @testable import SheetMusicLoader
    @testable import SheetMusicPDF

    /// Ground-truth sweep over a `.mscz` corpus (`scripts/mscz-corpus-prep.sh`
    /// prepared the PDFs).
    ///
    ///     .mscz ──MuseScore CLI──> PDF ──rasterize──> image-only PDF ──> Score
    ///       └──────────────────── ground truth ──────────────────────────┘
    ///
    /// Every file carries its own answer, which no copyrighted-PDF corpus can
    /// offer, and the engraving is MuseScore's real one rather than the
    /// training generator's — the axis the synthetic eval set cannot cover.
    ///
    /// Runs in one of two modes, and a round normally runs BOTH:
    ///
    /// - `.vector` reads the typeset PDF with today's default options. This
    ///   is the CEILING, not a control to be skipped: it is the same
    ///   documents, the same metric functions and the same ground truth, so
    ///   `raster` minus `vector` is what the OMR path costs. An absolute
    ///   raster percentage on a corpus nobody has measured before says
    ///   nothing on its own — a low number could as easily be this corpus
    ///   being hard, or the importer being weak somewhere with no OMR in it
    ///   at all.
    /// - `.raster` re-wraps the same PDF as images (`MSCZScanSimulator`) and
    ///   reads it through `omrTileClassifier`.
    ///
    /// A third mode, `.external`, scores another OMR system's reading of the
    /// same PDFs — a MusicXML file per score under `root`, at the score's
    /// relative path — against the same truth with the same metric, so an
    /// outside engine is compared on this corpus rather than on its own
    /// benchmark. The reading is produced outside this harness; a missing
    /// file is a `failed` row, since an engine that produced nothing failed.
    @MainActor
    enum MSCZGroundTruthSweep {
        enum Mode: Equatable {
            case vector
            case raster
            case external(label: String, root: URL)

            var tag: String {
                switch self {
                case .vector: "vector"
                case .raster: "raster"
                case let .external(label, _): "external-\(label)"
                }
            }
        }

        /// One corpus entry: the score and the PDF MuseScore made from it.
        struct Case {
            var mscz: URL
            var pdf: URL
            /// Path shown in the per-file row, relative to the corpus root,
            /// so a row names a score rather than a 90-character path.
            var name: String
        }

        struct Totals {
            var files = 0
            /// Both sides parsed and the score-level metric was computed.
            var scored = 0
            /// The ground-truth `.mscz` itself would not load. Counted apart
            /// from `failed`: nothing was measured, but nothing about the
            /// importer was measured either.
            var truthFailed = 0
            /// The PDF side threw — for `.raster` that includes "the page
            /// yielded nothing", which is a real result, not a harness fault.
            var failed = 0
            var pitchPcts: [Double] = []
            var durPcts: [Double] = []
            var notesTruth = 0
            var notesRead = 0
            /// `ScoreSemanticMetrics.FullNoteCounts` summed over every file whose truth loaded, a reading that
            /// threw included as its truth notes with nothing read.
            var fullNotes = ScoreSemanticMetrics.FullNoteCounts()
            /// Per-file strict F1 over the same files: 0 for a failed or empty reading of a score with notes.
            var fullNoteF1s: [Double] = []
            /// The same files scored against `pageTruth` (MSCZGroundTruthSweep+PageTruth.swift).
            var page = MSCZPageTotals()
        }

        /// Pair every `*.mscz` under `msczRoot` with the PDF the prep script
        /// wrote at the same relative path under `pdfRoot`.
        ///
        /// Sorted by relative path and truncated AFTER sorting, so `limit`
        /// selects the same prefix on every run: a sweep whose population
        /// changes between runs cannot be compared against its own earlier
        /// numbers, which is the whole point of running it twice.
        /// `matching`, when set, keeps only the scores whose relative path
        /// contains it. A 657-file sweep takes the better part of an hour, and
        /// reading one file's rows is otherwise an hour's wait — which is
        /// enough friction to make "look at the actual divergence" the step
        /// that gets skipped in favor of guessing from the summary row.
        /// `listed`: corpus-relative names to keep — a song group's split (`Training/generate/score_groups.py`), named
        /// from Python, whose Unicode normalization need not be the enumerator's. No conversion is needed for that:
        /// `String` equality and hashing are canonical equivalence, so a decomposed name on disk is its composed
        /// spelling in the list (`MSCZCaseListTests`).
        static func cases(
            msczRoot: URL, pdfRoot: URL, limit: Int, matching: String? = nil, listed: Set<String>? = nil,
        ) -> [Case] {
            let root = msczRoot.standardizedFileURL.path
            let walker = FileManager.default.enumerator(atPath: root)
            var relatives: [String] = []
            while let entry = walker?.nextObject() as? String {
                if entry.hasSuffix(".mscz") { relatives.append(entry) }
            }
            if let matching { relatives = relatives.filter { $0.contains(matching) } }
            if let listed { relatives = relatives.filter { listed.contains($0) } }
            var out: [Case] = []
            for relative in relatives.sorted() {
                let pdf = pdfRoot.appendingPathComponent(
                    (relative as NSString).deletingPathExtension + ".pdf",
                )
                guard FileManager.default.fileExists(atPath: pdf.path) else { continue }
                out.append(Case(
                    mscz: msczRoot.appendingPathComponent(relative), pdf: pdf, name: relative,
                ))
                if limit > 0, out.count >= limit { break }
            }
            return out
        }

        /// NON-THROWING per file, like `applyRasterFallback` itself: one
        /// unreadable score in a 669-file corpus must cost that file's row,
        /// not the run. The counters above are what makes a skipped file
        /// visible, since a sweep that quietly drops its hard cases reports
        /// the average of its easy ones.
        static func sweep(
            cases: [Case], mode: Mode, scanDPI: Double, options: PDFImportOptions,
            dumpDivergence: Bool = false,
        ) -> Totals {
            var totals = Totals()
            for item in cases {
                totals.files += 1
                guard let truth = loadTruth(item, totals: &totals) else { continue }
                var parseOptions = options
                let collector = PDFImportReportCollector()
                parseOptions.report = collector
                let tag = "[mscz-report][\(mode.tag)][\(item.name)]"
                do {
                    let read = try autoreleasepool {
                        try readPDF(item, mode: mode, scanDPI: scanDPI, options: parseOptions)
                    }
                    let percents = score(item, truth: truth, read: read, mode: mode, totals: &totals)
                    printReport(tag, collector, percents.pitch, percents.duration)
                    let evaluation = ScoreSemanticMetrics.fullNoteEvaluation(truth: truth, read: read)
                    recordFullNotes(
                        evaluation.counts, tag: "[mscz-full][\(mode.tag)][\(item.name)]", failed: false,
                        detail: evaluation.detail, page: pageScore(truth, read: read, sounding: evaluation.counts),
                        totals: &totals,
                    )
                    if dumpDivergence { dump(item, truth: truth, read: read, mode: mode) }
                } catch {
                    totals.failed += 1
                    print("[mscz-fail] mode=\(mode.tag) file=\(item.name) error=\(error)")
                    printReport(tag, collector, 0, 0) // a thrown parse is a real failure, not "nothing to compare"
                    recordFailedFullNotes(truth, tag: "[mscz-full][\(mode.tag)][\(item.name)]", totals: &totals)
                }
            }
            return totals
        }

        private static func loadTruth(_ item: Case, totals: inout Totals) -> Score? {
            do {
                return try visibleTruth(ScoreLoader.loadScore(contentsOf: item.mscz))
            } catch {
                totals.truthFailed += 1
                print("[mscz-truth-fail] file=\(item.name) error=\(error)")
                return nil
            }
        }

        private static func readPDF(
            _ item: Case, mode: Mode, scanDPI: Double, options: PDFImportOptions,
        ) throws -> Score {
            switch mode {
            case .vector:
                return try PDFImporter.parse(pdfURL: item.pdf, options: options)
            case .raster:
                let data = try MSCZScanSimulator.imageOnlyPDF(of: item.pdf, dpi: scanDPI)
                return try PDFImporter.parse(pdfData: data, options: options)
            case let .external(_, root):
                let reading = root.appendingPathComponent(
                    (item.name as NSString).deletingPathExtension + ".musicxml",
                )
                return try ScoreLoader.loadScore(contentsOf: reading)
            }
        }

        /// One file's row plus its contribution to the totals. The row is
        /// `ScoreSemanticMetrics.summaryRow`, unchanged, so these numbers sit
        /// in the same TSV shape as the synthetic and real-corpus sweeps.
        @discardableResult
        private static func score(
            _ item: Case, truth: Score, read: Score, mode: Mode, totals: inout Totals,
        ) -> (pitch: Double?, duration: Double?) {
            let aligned = ScoreSemanticMetrics.alignNotefulParts(scoreA: truth, scoreB: read)
            print(ScoreSemanticMetrics.summaryRow(
                tag: "[mscz-\(mode.tag)][\(item.name)]", scoreA: truth, scoreB: read,
                pdfRecovered: true, aligned: aligned, hiddenLoss: 0,
            ))
            totals.scored += 1
            totals.notesTruth += ScoreSemanticMetrics.contentTotals(truth).notes
            totals.notesRead += ScoreSemanticMetrics.contentTotals(read).notes
            let pitch = ScoreSemanticMetrics.measureAlignedPitchMatch(
                scoreA: aligned.scoreA, scoreB: aligned.scoreB,
            )
            if pitch.pos.c > 0 {
                totals.pitchPcts.append(Double(pitch.pos.m) / Double(pitch.pos.c))
            }
            let dur = ScoreSemanticMetrics.measureAlignedDurationMatch(
                scoreA: aligned.scoreA, scoreB: aligned.scoreB,
            )
            if dur.match.c > 0 {
                totals.durPcts.append(Double(dur.match.m) / Double(dur.match.c))
            }
            return (
                ScoreSemanticMetrics.percent(pitch.pos.m, pitch.pos.c),
                ScoreSemanticMetrics.percent(dur.match.m, dur.match.c),
            )
        }

        /// What the summary row cannot say: WHERE the two scores stop
        /// agreeing, and what each side actually holds there.
        ///
        /// A row like `pitch%=0% dur%=100%` — every duration right, every
        /// pitch wrong — has at least two explanations that call for fixes in
        /// completely different places: the read staves paired in a different
        /// order than the truth's (this harness's alignment), or every pitch
        /// off by a constant (a misread clef). The summary row cannot tell
        /// them apart, and the measure dump can.
        ///
        /// Prints the staff layout of both sides too, since a part/staff
        /// regrouping is the alignment hypothesis's own signature. Each staff carries its note count (`65m:201n`), so
        /// which read part the pairing set against which truth part can be followed by eye.
        private static func dump(_ item: Case, truth: Score, read: Score, mode: Mode) {
            let tag = "[mscz-diverge][\(mode.tag)][\(item.name)]"
            for (label, score) in [("A(truth)", truth), ("B(read)", read)] {
                let shape = score.parts.map { part in
                    part.staves.map { staff in
                        let notes = staff.measures.reduce(0) { $0 + ScoreSemanticMetrics.fullNotes($1).count }
                        return "\(ScoreSemanticMetrics.staffIsPercussion(staff) ? "perc" : "pitched")"
                            + ":\(staff.measures.count)m:\(notes)n"
                    }.joined(separator: "+")
                }.joined(separator: " | ")
                print("\(tag) \(label) parts=[\(shape)]")
            }
            let aligned = ScoreSemanticMetrics.alignNotefulParts(scoreA: truth, scoreB: read)
            let report = ScoreSemanticMetrics.firstDivergenceReport(
                scoreA: aligned.scoreA, scoreB: aligned.scoreB,
            )
            for line in (report ?? "no divergence").split(separator: "\n") {
                print("\(tag) \(line)")
            }
        }

        /// How many glyphs of each class each front-end saw on the same
        /// document — the step BEFORE asking why a score came out wrong.
        ///
        /// A missing clef in the built score has two possible causes needing
        /// fixes in unrelated places: the detector never saw the glyph, or it
        /// saw it and something downstream refused it. Counting classes tells
        /// them apart, and does it WITHOUT reconciling the two front-ends'
        /// coordinate frames — the raster analysis frame and the PDF's page
        /// space differ on a resampled page, so any position-based comparison
        /// would need reframing first and would confound a frame bug with a
        /// detection one. Counts need no frame at all.
        ///
        /// The vector walk is a legitimate truth here for exactly the reason
        /// the sweep runs both modes: it reads the same document, and its
        /// score against the `.mscz` is 0.99.
        static func glyphCensus(_ item: Case, scanDPI: Double, options: PDFImportOptions) throws {
            let vector = try PDFImporter.walkDocument(
                PDFImporter.openDocument(Data(contentsOf: item.pdf)),
            ).content.glyphs
            var raster: [ClassifiedGlyph] = []
            if let detector = try PDFImporter.rasterDetector(for: options) {
                let scan = try PDFImporter.openDocument(
                    MSCZScanSimulator.imageOnlyPDF(of: item.pdf, dpi: scanDPI),
                )
                for index in 0 ..< scan.pageCount {
                    guard let page = scan.page(at: index)?.pageRef else { continue }
                    try autoreleasepool {
                        let bitmap = try PDFPageRasterizer.bitmap(page: page, dpi: scanDPI)
                        raster += try RasterFrontEnd.page(
                            bitmap: bitmap, pageIndex: index, detector: detector,
                            diagnostics: nil,
                        ).walked.glyphs
                    }
                }
            }
            printCensus(item, vector: vector, raster: raster)
        }

        /// Where a detected clef goes: onto the staff that needs it, onto
        /// another one, or nowhere.
        ///
        /// `scoreStateEvents` reads a clef out of a MEASURE's glyph list, and
        /// a staff whose clef never lands there is read as treble. The census
        /// above proves the clef was detected on the page; this counts how
        /// many of those survive into a measure, which splits the remaining
        /// question in two — and the two halves want fixes in unrelated
        /// places:
        ///
        ///   `inMeasures < onPage`   the clef is captured by NO staff, so the
        ///                           question is `filterGlyphs`' band or the
        ///                           staff's x range;
        ///   `inMeasures == onPage`  it is captured by the WRONG staff, so the
        ///                           question is the origin the detector
        ///                           reports for a tall glyph.
        ///
        /// A third mechanism hides behind the second and gets its own count:
        /// `readClef` scans a measure only up to its first NOTEHEAD, so a clef
        /// sitting in the right measure but ordered after one is never read.
        /// Without `behindNotehead` that case is indistinguishable from
        /// wrong-staff capture, and it wants a third fix again.
        ///
        /// Both counts are taken for both front-ends, because the number that
        /// matters is the DIFFERENCE: the vector walk runs the same structure
        /// pass over the same document, so whatever it does is what "working"
        /// looks like here.
        static func clefCapture(_ item: Case, scanDPI: Double, options: PDFImportOptions) throws {
            let vector = try PDFImporter.walkDocument(
                PDFImporter.openDocument(Data(contentsOf: item.pdf)),
            )
            let vectorAccidentals = report(
                item, mode: "vector", walked: vector.content, pageCount: vector.pageSizes.count,
            )
            guard let classifier = options.omrTileClassifier else { return }
            // The product detector, with its measurement tap attached: the
            // clef probe below wants each candidate's SCORE, which
            // `ClassifiedGlyph` does not carry, and the tap is the only way
            // to read one without changing what the detector returns.
            let scored = ScoredGlyphSink()
            let detector = try OMRGlyphDetector(classifier: classifier) { _, glyphs in
                scored.append(glyphs)
            }
            let scan = try PDFImporter.openDocument(
                MSCZScanSimulator.imageOnlyPDF(of: item.pdf, dpi: scanDPI),
            )
            var raster = WalkedContent(glyphs: [], texts: [], paths: [], curves: [])
            for index in 0 ..< scan.pageCount {
                guard let page = scan.page(at: index)?.pageRef else { continue }
                try autoreleasepool {
                    let bitmap = try PDFPageRasterizer.bitmap(page: page, dpi: scanDPI)
                    let one = try RasterFrontEnd.page(
                        bitmap: bitmap, pageIndex: index, detector: detector, diagnostics: nil,
                    ).walked
                    raster.glyphs += one.glyphs
                    raster.paths += one.paths
                }
            }
            let rasterAccidentals = report(
                item, mode: "raster", walked: raster, pageCount: scan.pageCount,
            )
            compareAccidentals(item, vector: vectorAccidentals, raster: rasterAccidentals)
            clefProbe(item, vector: vector.content, raster: raster, scored: scored.snapshot)
            clefExtras(item, vector: vector.content, raster: raster, scored: scored.snapshot)
        }

        /// The observer closure is `@Sendable`; this is the lock around the
        /// array it appends to.
        private final class ScoredGlyphSink: @unchecked Sendable {
            private let lock = NSLock()
            private var items: [OMRGlyphDetector.ScoredGlyph] = []

            func append(_ glyphs: [OMRGlyphDetector.ScoredGlyph]) {
                lock.lock(); defer { lock.unlock() }
                items += glyphs
            }

            var snapshot: [OMRGlyphDetector.ScoredGlyph] {
                lock.lock(); defer { lock.unlock() }
                return items
            }
        }

        /// What the raster front-end put where the vector one read a clef.
        ///
        /// `stavesWithClef` says a staff HAS no clef; it cannot say whether
        /// the detector proposed the wrong class there, proposed nothing, or
        /// put the right glyph somewhere the capture band could not reach.
        /// Those three want fixes in three different places (training data,
        /// decode threshold, capture geometry), so the probe holds the two
        /// front-ends' glyph lists side by side at the SAME page coordinate
        /// and prints the raster neighborhood of every vector clef.
        ///
        /// Gated on `OMR_MSCZ_CLEF_PROBE=1` — two lines per clef in the
        /// document, which is 276 lines for a 23-system sextet.
        ///
        /// The second line, `[mscz-clefcand]`, is the same neighborhood with
        /// each candidate's heatmap SCORE (`class@score@distance`). Run under
        /// `OMR_DECODE_THRESHOLD=0.02` it lists what the heatmap holds below
        /// the shipped τ as well, so one sweep answers, offline and for any
        /// decode rule, what τ=0.30 keeps, what a sibling-aware rule would
        /// pick, and how a split between a clef and its octave variant is
        /// distributed across the corpus — the question the training round
        /// after the consensus pass is built around.
        private static func clefProbe(
            _ item: Case, vector: WalkedContent, raster: WalkedContent,
            scored: [OMRGlyphDetector.ScoredGlyph],
        ) {
            guard ProcessInfo.processInfo.environment["OMR_MSCZ_CLEF_PROBE"] == "1" else { return }
            // A clef is ~4 staff spaces tall, so a neighborhood of 12pt at
            // MuseScore's default staff size covers the glyph and a little
            // around it without reaching the next staff.
            let radius: CGFloat = 12
            for clef in vector.glyphs where isClef(clef) {
                let page = clef.geometry.pageIndex
                let at = clef.geometry.origin
                let near = raster.glyphs
                    .filter { $0.geometry.pageIndex == page }
                    .map { ($0, hypot($0.geometry.origin.x - at.x, $0.geometry.origin.y - at.y)) }
                    .filter { $0.1 <= radius }
                    .sorted { $0.1 < $1.1 }
                    .map { "\(OMRLabelClassNames.className(for: $0.0.semantic))@\(round($0.1 * 10) / 10)" }
                let head = "[\(item.name)] page=\(page) "
                    + "vector=\(OMRLabelClassNames.className(for: clef.semantic)) "
                    + "at=(\(round(at.x * 10) / 10),\(round(at.y * 10) / 10)) "
                print("[mscz-clefprobe]\(head)raster=[\(near.joined(separator: " "))]")
                let candidates = scored
                    .filter { $0.glyph.geometry.pageIndex == page }
                    .map { ($0, hypot($0.glyph.geometry.origin.x - at.x, $0.glyph.geometry.origin.y - at.y)) }
                    .filter { $0.1 <= radius }
                    .sorted { $0.0.score > $1.0.score }
                    .map {
                        "\(OMRLabelClassNames.className(for: $0.0.glyph.semantic))"
                            + "@\(round($0.0.score * 1000) / 1000)@\(round($0.1 * 10) / 10)"
                    }
                print("[mscz-clefcand]\(head)candidates=[\(candidates.joined(separator: " "))]")
            }
        }

        private static func isAccidental(_ glyph: ClassifiedGlyph) -> Bool {
            OMRLabelClassNames.className(for: glyph.semantic).hasPrefix("accidental")
        }

        /// The structure pass, in `buildScore`'s own order — canonicalize,
        /// detect staves per page, derive ONE document-wide ensemble size,
        /// then lay out systems. Reproducing the order matters: the ensemble
        /// size is a document-wide input to every page's system clustering,
        /// so a per-page shortcut here would measure a pipeline the importer
        /// never runs.
        /// Returns each staff's accidental count, in traversal order, so the
        /// caller can hold the two front-ends' lists side by side.
        @discardableResult
        private static func report(
            _ item: Case, mode: String, walked incoming: WalkedContent, pageCount: Int,
        ) -> [Int] {
            let walked = incoming.canonicalized()
            var stavesByPage: [[SheetMusicPDF.Staff]] = []
            for page in 0 ..< pageCount {
                stavesByPage.append(PDFImporter.detectStaves(
                    paths: walked.paths.filter { $0.pageIndex == page },
                    classified: walked.glyphs.filter { $0.geometry.pageIndex == page },
                    pageIndex: page,
                ))
            }
            let ensembleSize = PDFImporter.ensembleStaffCount(stavesByPage)
            var staves = 0
            var stavesWithClef = 0
            var inMeasures = 0
            var behindNotehead = 0
            var inForce: [String: Int] = [:]
            var accidentalsPerStaff: [Int] = []
            for page in 0 ..< pageCount {
                let systems = PDFImporter.layoutSystems(
                    staves: stavesByPage[page], paths: walked.paths,
                    classified: walked.glyphs, pageIndex: page, ensembleSize: ensembleSize,
                )
                // One line per page: each system's staves per part (`1+2+1`), so a dropped or regrouped staff can be
                // found by page without a measure dump.
                let layout = systems.map { $0.parts.map { "\($0.staves.count)" }.joined(separator: "+") }
                print("[mscz-layout][\(mode)][\(item.name)] page=\(page) detected=\(stavesByPage[page].count) "
                    + "systems=[\(layout.joined(separator: " | "))]")
                for system in systems {
                    for part in system.parts {
                        for staff in part.staves {
                            staves += 1
                            var clefs = 0
                            for measure in staff.measures {
                                let counts = clefCounts(measure)
                                clefs += counts.total
                                behindNotehead += counts.behindNotehead
                            }
                            inMeasures += clefs
                            if clefs > 0 { stavesWithClef += 1 }
                            inForce[firstClefClass(staff) ?? "(none)", default: 0] += 1
                            accidentalsPerStaff.append(staff.measures.reduce(0) { total, measure in
                                total + measure.glyphs.count(where: isAccidental)
                            })
                        }
                    }
                }
            }
            let onPage = walked.glyphs.count(where: isClef)
            print("[mscz-clefcap][\(mode)][\(item.name)] onPage=\(onPage) "
                + "inMeasures=\(inMeasures) behindNotehead=\(behindNotehead) "
                + "staves=\(staves) stavesWithClef=\(stavesWithClef)")
            for name in inForce.keys.sorted() {
                print("[mscz-inforce][\(mode)][\(item.name)] clef=\(name) staves=\(inForce[name] ?? 0)")
            }
            return accidentalsPerStaff
        }

        /// Does an accidental leave one staff and arrive on its neighbour?
        ///
        /// That is the shape a capture-band bug takes, and it is the last
        /// standing explanation for a key block whose positions match the F
        /// ladder on a staff the reader holds under a G clef: the accidentals
        /// belong to the staff below and were captured by the one above.
        ///
        /// A TRANSFER and a plain miscount look the same in a total, so the
        /// two are separated here: a staff that loses `n` while an ADJACENT
        /// staff gains `n` is a transfer; a staff that loses with no
        /// neighbouring gain is a detection difference. Index-wise, because
        /// both front-ends walk page → system → part → staff in the same
        /// order — and refused outright when the staff counts differ, since
        /// then position `i` is not the same staff on both sides and every
        /// number below would be fiction.
        private static func compareAccidentals(
            _ item: Case, vector: [Int], raster: [Int],
        ) {
            let tag = "[mscz-accshift][\(item.name)]"
            guard vector.count == raster.count else {
                print("\(tag) staffCount vector=\(vector.count) raster=\(raster.count)"
                    + " — not comparable staff by staff")
                return
            }
            var transferred = 0
            var unpaired = 0
            var lines: [String] = []
            for (index, (v, r)) in zip(vector, raster).enumerated() where v != r {
                let delta = r - v
                let neighbours = [index - 1, index + 1].filter { vector.indices.contains($0) }
                let paired = neighbours.contains { raster[$0] - vector[$0] == -delta }
                if paired { transferred += 1 } else { unpaired += 1 }
                if lines.count < 12 {
                    lines.append("\(tag) staff=\(index) vector=\(v) raster=\(r) "
                        + "delta=\(delta > 0 ? "+" : "")\(delta) "
                        + "neighbourOffsets=\(neighbours.map { raster[$0] - vector[$0] }) "
                        + "\(paired ? "TRANSFER" : "unpaired")")
                }
            }
            for line in lines {
                print(line)
            }
            print("\(tag) staves=\(vector.count) differing=\(transferred + unpaired) "
                + "transfer=\(transferred) unpaired=\(unpaired)")
        }

        /// The clef class `readClef` would put in force for this staff: the
        /// first one it meets scanning each measure in x-order, stopping at
        /// the measure's first notehead — its own rule, mirrored.
        ///
        /// Counting the clef that is IN FORCE, rather than the clefs present,
        /// is the distinction the earlier counts could not make: a staff can
        /// hold its correct clef and still be read under a different one, if a
        /// spurious detection precedes it.
        private static func firstClefClass(_ staff: ImportStaff) -> String? {
            for measure in staff.measures {
                let sorted = measure.glyphs.sorted { $0.geometry.origin.x < $1.geometry.origin.x }
                for glyph in sorted {
                    if isClef(glyph) {
                        return OMRLabelClassNames.className(for: glyph.semantic)
                    }
                    if PDFImporter.isNotehead(glyph.semantic) { break }
                }
            }
            return nil
        }

        /// Classified test-side rather than through the importer's own
        /// `clef(for:)`, which is private — the same vocabulary the census
        /// uses, so the two numbers are comparable.
        private static func isClef(_ glyph: ClassifiedGlyph) -> Bool {
            OMRLabelClassNames.className(for: glyph.semantic).hasPrefix("clef")
        }

        /// A measure's clefs, and how many of them `readClef` can never see
        /// because a notehead precedes them in x-order.
        private static func clefCounts(_ measure: ImportMeasure) -> (total: Int, behindNotehead: Int) {
            let sorted = measure.glyphs.sorted { $0.geometry.origin.x < $1.geometry.origin.x }
            var total = 0
            var behind = 0
            var sawNotehead = false
            for glyph in sorted {
                if isClef(glyph) {
                    total += 1
                    if sawNotehead { behind += 1 }
                } else if PDFImporter.isNotehead(glyph.semantic) {
                    sawNotehead = true
                }
            }
            return (total, behind)
        }

        private static func printCensus(
            _ item: Case, vector: [ClassifiedGlyph], raster: [ClassifiedGlyph],
        ) {
            func histogram(_ glyphs: [ClassifiedGlyph]) -> [String: Int] {
                var out: [String: Int] = [:]
                for glyph in glyphs {
                    out[OMRLabelClassNames.className(for: glyph.semantic), default: 0] += 1
                }
                return out
            }
            let (v, r) = (histogram(vector), histogram(raster))
            let tag = "[mscz-census][\(item.name)]"
            for name in Set(v.keys).union(r.keys).sorted() {
                print("\(tag) class=\(name) vector=\(v[name] ?? 0) raster=\(r[name] ?? 0)")
            }
        }
    }

    extension MSCZGroundTruthSweep {
        /// `n/a` rather than `0.0000` over an empty population, for the
        /// reason `OMRDetectorEvalHarness.printScoreSummary` gives: a zero
        /// that means "nothing was scored" reads as a real, terrible score.
        static func summaryLine(mode: Mode, totals: Totals) -> String {
            func fmt(_ values: [Double], _ stat: ([Double]) -> Double) -> String {
                values.isEmpty ? "n/a" : String(format: "%.4f", stat(values))
            }
            func mean(_ values: [Double]) -> Double {
                values.reduce(0, +) / Double(values.count)
            }
            return "[mscz][SUMMARY] mode=\(mode.tag) files=\(totals.files) "
                + "scored=\(totals.scored) truthFailed=\(totals.truthFailed) "
                + "failed=\(totals.failed) "
                + "pitchP50=\(fmt(totals.pitchPcts) { OMRDetectorMetrics.percentile($0, 0.5) }) "
                + "pitchMean=\(fmt(totals.pitchPcts, mean)) "
                + "durP50=\(fmt(totals.durPcts) { OMRDetectorMetrics.percentile($0, 0.5) }) "
                + "durMean=\(fmt(totals.durPcts, mean)) "
                + "notesTruth=\(totals.notesTruth) notesRead=\(totals.notesRead) "
                + fullNoteSummary(totals)
        }

        /// The full-note fields of the summary line. Micro ratios pool every note of every file; `fullMacroF1`
        /// averages the per-file F1, so one long score cannot carry the corpus.
        static func fullNoteSummary(_ totals: Totals) -> String {
            func ratio(_ matched: Int, _ compared: Int) -> String {
                compared > 0 ? String(format: "%.4f", Double(matched) / Double(compared)) : "n/a"
            }
            let full = totals.fullNotes
            let macro = totals.fullNoteF1s.isEmpty
                ? "n/a"
                : String(format: "%.4f", totals.fullNoteF1s.reduce(0, +) / Double(totals.fullNoteF1s.count))
            return "fullTruth=\(full.truth) fullRead=\(full.read) fullStrict=\(full.strict) "
                + "fullOnset=\(full.onset) fullBag=\(full.bag) "
                + "fullRecall=\(ratio(full.strict, full.truth)) fullPrecision=\(ratio(full.strict, full.read)) "
                + "fullF1=\(ratio(2 * full.strict, full.truth + full.read)) fullMacroF1=\(macro) "
                + pageSummary(totals.page)
        }

        /// A reading that threw: the truth's notes, sounding and page-faithful, with nothing read.
        static func recordFailedFullNotes(_ truth: Score, tag: String, totals: inout Totals) {
            recordFullNotes(
                .init(truth: ScoreSemanticMetrics.fullNoteTotal(truth)), tag: tag, failed: true,
                page: pageScore(truth, read: nil, sounding: .init()), totals: &totals,
            )
        }

        /// `page` is the file scored against `pageTruth`; without it the page-faithful score is the sounding one.
        static func recordFullNotes(
            _ counts: ScoreSemanticMetrics.FullNoteCounts, tag: String, failed: Bool, detail: String = "",
            page: (counts: ScoreSemanticMetrics.FullNoteCounts, truth: MSCZPageTruth)? = nil,
            totals: inout Totals,
        ) {
            let pageCounts = page?.counts ?? counts
            let pageText = page.map { pageDetail($0.counts, truth: $0.truth) } ?? ""
            let fullDetail = [detail, pageText].filter { !$0.isEmpty }.joined(separator: " ")
            print(ScoreSemanticMetrics.fullNoteRow(tag: tag, counts: counts, failed: failed, detail: fullDetail))
            totals.fullNotes += counts
            totals.page.notes += pageCounts
            if let truth = page?.truth {
                totals.page.transposed += truth.transposed
                totals.page.drums += truth.drums
            }
            if let f1 = counts.strictF1 {
                totals.fullNoteF1s.append(f1)
            }
        }
    }

    extension MSCZGroundTruthSweep {
        /// The truth as the PDF prints it. A part or staff MuseScore does not show (Instruments ▸ Visible off) is not
        /// in the PDF the reading comes from, so no reading can score its notes: counting them capped those songs'
        /// recall by the same amount whatever the importer did (`おっくせんまん` lost 768 of 2828 notes to one such part).
        /// The same holds for a single note made invisible (`<visible>0</visible>`): `脱法ロック` hides 1901 notes
        /// on two of its staves.
        static func visibleTruth(_ score: Score) -> Score {
            var score = score
            score.parts.removeAll { !$0.isVisibleInScore }
            score.parts.mapValues { part in
                var part = part
                part.staves.removeAll { !$0.isVisibleInScore }
                part.staves.mapValues { staff in
                    var staff = staff
                    staff.measures = staff.measures.map(withoutInvisibleNotes)
                    return staff
                }
                return part
            }
            score.parts.removeAll { $0.staves.isEmpty }
            return score
        }

        /// The measure without the notes MuseScore does not draw. A chord left with none is the rest the PDF shows in
        /// its place (a rest is a chord without notes), so the voice keeps its timing.
        private static func withoutInvisibleNotes(_ measure: Measure) -> Measure {
            var measure = measure
            for voice in measure.voices.indices {
                measure.voices[voice].elements.mapValues { element in
                    guard case var .chord(chord) = element, !chord.notes.isEmpty else { return element }
                    let shown = chord.visible ? chord.notes.filter(\.visible) : []
                    guard shown.count < chord.notes.count else { return element }
                    chord.notes = ChordNotes(shown)
                    return .chord(chord)
                }
            }
            return measure
        }
    }

    extension MSCZGroundTruthSweep {
        static func printReport(_ tag: String, _ report: PDFImportReportCollector, _ pitch: Double?, _ dur: Double?) {
            print(reportLine(tag: tag, report: report.snapshot(), pitchPercent: pitch, durationPercent: dur))
        }

        /// One `key=value` calibration line per file and mode, for reading the importer's own report
        /// against real accuracy. Values are numbers a regex `key=([-0-9.]+)` reads; the file name lives
        /// only in the bracketed `tag`.
        static func reportLine(
            tag: String, report: PDFImportReport, pitchPercent: Double?, durationPercent: Double?,
        ) -> String {
            func count(_ kinds: PDFPageReading...) -> Int {
                report.pages.filter { kinds.contains($0) }.count
            }
            let tiers = report.glyphTiers
            let pitch = pitchPercent.map { String(format: "%.2f", $0) } ?? "na"
            let dur = durationPercent.map { String(format: "%.2f", $0) } ?? "na"
            return "\(tag) pitch=\(pitch) dur=\(dur) "
                + "pages=\(report.pageCount) vector=\(count(.vectorMusic)) raster=\(count(.rasterMusic)) "
                + "unread=\(count(.rasterNothing, .rasterFailed, .notRasterized)) "
                + "staffMeasures=\(report.staffMeasures) repaired=\(report.repairedStaffMeasures) "
                + "unreconciled=\(report.unreconciledStaffMeasures) staves=\(report.staves) "
                + "clefless=\(report.stavesWithoutClef) musicGlyphs=\(tiers.total) "
                + "unknown=\(report.unknownMusicGlyphs) dropped=\(report.droppedTextGlyphs) "
                + "collapsed=\(report.collapsedVoices) ignoredTS=\(report.ignoredTimeSignatures) "
                + "detections=\(report.rasterDetections) "
                + "scoreSum=\(String(format: "%.2f", report.rasterDetectionScoreSum)) "
                + "smufl=\(tiers.smuflCodepoint) named=\(tiers.glyphName) shape=\(tiers.outlineShape) "
                + "unclassified=\(tiers.unclassified)"
        }
    }
#endif
