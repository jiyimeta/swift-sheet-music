#if SHEET_MUSIC_HAS_APPLE_PLATFORM_TEST_SUPPORT
    import CoreGraphics
    import Foundation
    @testable import SheetMusicCore
    @testable import SheetMusicPDF
    import Testing

    /// The counters the importer fills in `PDFImportReport` while it reconciles rhythm, reads clefs, classifies
    /// glyphs and assigns voices. Each counter fires at the site that emits its diagnostic, with or without a
    /// diagnostics callback.
    @MainActor struct PDFImportReportCounterTests {
        private final class DiagnosticSink: @unchecked Sendable {
            private let lock = NSLock()
            private var items: [PDFImportDiagnostic] = []
            func append(_ d: PDFImportDiagnostic) {
                lock.lock(); defer { lock.unlock() }
                items.append(d)
            }

            var snapshot: [PDFImportDiagnostic] {
                lock.lock(); defer { lock.unlock() }
                return items
            }
        }

        // MARK: - Fixtures

        private func note(
            _ duration: NoteDuration, x: CGFloat, stem: StemDirection = .down, lowConfidence: Bool = false,
        ) -> RhythmElement {
            var element = RhythmElement(
                chord: Chord(duration: duration, notes: [Note(pitch: 71, tpc: 14)]),
                x: x, y: 500, stemDirection: stem, beamGroup: nil,
            )
            element.lowConfidenceDuration = lowConfidence
            return element
        }

        private func reconcile(
            _ elements: [RhythmElement],
            _ timeSignature: TimeSignature = TimeSignature(numerator: 4, denominator: 4),
            diagnostics: ((PDFImportDiagnostic) -> Void)? = nil,
            report: PDFImportReportCollector,
        ) -> [RhythmElement] {
            PDFImporter.reconcileMeasureDurations(
                elements: elements, timeSignature: timeSignature, spatium: 5,
                diagnostics: diagnostics, report: report,
            )
        }

        /// Two voices that each hold one lone quarter in a 4/4 bar: a quarter cannot be inflated to the bar
        /// (a filled head is never a whole), and one note is no tuplet run, so both voices stay unreconciled.
        private var twoUnfixableVoices: [RhythmElement] {
            [note(.quarter, x: 100, stem: .up), note(.quarter, x: 100, stem: .down)]
        }

        // MARK: - Rhythm reconciliation

        @Test func aMeasureAtTheBarLengthCountsOnceAndIsClean() {
            let report = PDFImportReportCollector()
            let quarters = [100, 150, 200, 250].map { note(.quarter, x: CGFloat($0)) }
            _ = reconcile(quarters, report: report)
            let r = report.snapshot()
            #expect(r.staffMeasures == 1)
            #expect(r.repairedStaffMeasures == 0)
            #expect(r.unreconciledStaffMeasures == 0)
        }

        @Test func anEmptyMeasureIsNotCounted() {
            let report = PDFImportReportCollector()
            _ = reconcile([], report: report)
            #expect(report.snapshot().staffMeasures == 0)
        }

        @Test func aSingleNoteRepairCountsAsRepaired() {
            let report = PDFImportReportCollector()
            let oneShort = [
                note(.quarter, x: 100), note(.quarter, x: 150), note(.quarter, x: 200),
                note(.eighth, x: 250, lowConfidence: true),
            ]
            let out = reconcile(oneShort, report: report)
            // A note really was re-valued, so the counter is not just echoing "the measure was off".
            #expect(out.map(\.chord.duration) != oneShort.map(\.chord.duration))
            let r = report.snapshot()
            #expect(r.staffMeasures == 1)
            #expect(r.repairedStaffMeasures == 1)
            #expect(r.unreconciledStaffMeasures == 0)
        }

        @Test func twoUnfixableVoicesCountOneUnreconciledMeasure() {
            let report = PDFImportReportCollector()
            let sink = DiagnosticSink()
            _ = reconcile(twoUnfixableVoices, diagnostics: { sink.append($0) }, report: report)
            // Two voices warned; the measure counts once.
            #expect(sink.snapshot.count == 2)
            let r = report.snapshot()
            #expect(r.staffMeasures == 1)
            #expect(r.unreconciledStaffMeasures == 1)
            #expect(r.repairedStaffMeasures == 0)
        }

        @Test func countersFireWithoutADiagnosticsCallback() {
            let report = PDFImportReportCollector()
            _ = reconcile(twoUnfixableVoices, diagnostics: nil, report: report)
            #expect(report.snapshot().unreconciledStaffMeasures == 1)
        }

        @Test func aMeasureRestNormalizationIsNotARepair() {
            let report = PDFImportReportCollector()
            let rest = RhythmElement(
                chord: Chord(duration: .whole, notes: []),
                x: 100, y: 500, stemDirection: nil, beamGroup: nil,
            )
            let out = reconcile([rest], report: report)
            #expect(out[0].chord.duration == .measure)
            // A rest is not a note: reading a whole-rest bar as a measure rest is the routine case.
            let r = report.snapshot()
            #expect(r.staffMeasures == 1)
            #expect(r.repairedStaffMeasures == 0)
            #expect(r.unreconciledStaffMeasures == 0)
        }

        @Test func anInvalidTimeSignatureInReconcileCountsAsIgnored() {
            let report = PDFImportReportCollector()
            let out = reconcile(
                [note(.quarter, x: 100)], TimeSignature(numerator: 9, denominator: 0), report: report,
            )
            #expect(out.count == 1)
            let r = report.snapshot()
            #expect(r.ignoredTimeSignatures == 1)
            #expect(r.unreconciledStaffMeasures == 0)
        }

        // MARK: - Clef and time signature

        private func classified(_ semantic: SMuFLSemantic, x: CGFloat, y: CGFloat) -> ClassifiedGlyph {
            ClassifiedGlyph(
                geometry: GlyphGeometry(origin: CGPoint(x: x, y: y), advance: 5, pageIndex: 0, fontSize: 20),
                semantic: semantic,
            )
        }

        private func staff(_ glyphs: [ClassifiedGlyph]) -> ImportStaff {
            ImportStaff(
                staff: SheetMusicPDF.Staff(
                    pageIndex: 0, yLines: [490, 495, 500, 505, 510], xRange: 50 ... 550, barlineCandidates: [],
                ),
                measures: [
                    ImportMeasure(xRange: 50 ... 550, glyphs: glyphs, leadingBarline: nil, trailingBarline: nil),
                ],
            )
        }

        @Test func aStaffWithNoClefCountsAsClefless() {
            let report = PDFImportReportCollector()
            let glyphs = [classified(.noteheadBlack, x: 100, y: 500)]
            _ = PDFImporter.scoreStateEvents(staff: staff(glyphs), texts: [], report: report)
            let r = report.snapshot()
            #expect(r.staves == 1)
            #expect(r.stavesWithoutClef == 1)
        }

        @Test func aStaffWithAClefIsCountedButNotClefless() {
            let report = PDFImportReportCollector()
            let glyphs = [classified(.clefG, x: 60, y: 500), classified(.noteheadBlack, x: 100, y: 500)]
            _ = PDFImporter.scoreStateEvents(staff: staff(glyphs), texts: [], report: report)
            let r = report.snapshot()
            #expect(r.staves == 1)
            #expect(r.stavesWithoutClef == 0)
        }

        @Test func anEmptyStaffIsNeitherCountedNorClefless() {
            let report = PDFImportReportCollector()
            _ = PDFImporter.scoreStateEvents(staff: staff([]), texts: [], report: report)
            let r = report.snapshot()
            #expect(r.staves == 0)
            #expect(r.stavesWithoutClef == 0)
        }

        @Test func anInvalidTimeSignatureInScoreStateCountsAsIgnored() {
            let report = PDFImportReportCollector()
            // A "9" over a "0" decodes as 9/0, which the reader drops.
            let glyphs = [
                classified(.clefG, x: 60, y: 500),
                classified(.timeSignatureDigit(9), x: 80, y: 510),
                classified(.timeSignatureDigit(0), x: 80, y: 490),
            ]
            let events = PDFImporter.scoreStateEvents(staff: staff(glyphs), texts: [], report: report)
            let hasTimeSignature = events.contains {
                if case .timeSignature = $0 { true } else { false }
            }
            #expect(!hasTimeSignature)
            #expect(report.snapshot().ignoredTimeSignatures == 1)
        }

        // MARK: - Glyphs and voices

        @Test func unknownGlyphsAndDroppedCodesCountWithoutADiagnosticsCallback() {
            let report = PDFImportReportCollector()
            var options = PDFImportOptions()
            options.report = report
            let unknown = [classified(.unknown(0xE999), x: 1, y: 1), classified(.unknown(0xE998), x: 2, y: 1)]
            PDFImporter.emitUnknownGlyphDiagnostics(unknown, options: options)
            PDFImporter.emitUndecodedCodeDiagnostics(
                [
                    UndecodedCodeTally(pageIndex: 0, fontName: "F1", firstCode: 7, unmappedCodes: 3, truncatedBytes: 0),
                    UndecodedCodeTally(pageIndex: 0, fontName: "F2", firstCode: 0, unmappedCodes: 0, truncatedBytes: 0),
                ],
                options: options,
            )
            let r = report.snapshot()
            #expect(r.unknownMusicGlyphs == 2)
            // One per diagnostic: a tally with nothing dropped emits none.
            #expect(r.droppedTextGlyphs == 1)
        }

        @Test func aThirdVoiceCollidingCountsAsCollapsed() {
            let report = PDFImportReportCollector()
            // Three notes on one x onset: the third lands in a voice that already has that onset.
            let stacked = [
                note(.quarter, x: 100, stem: .up), note(.quarter, x: 100, stem: .up),
                note(.quarter, x: 100, stem: .down),
            ]
            _ = PDFImporter.assignVoices(
                elements: stacked, measureXRange: 50 ... 550,
                timeSignature: TimeSignature(numerator: 4, denominator: 4),
                staffMidY: 500, report: report,
            )
            #expect(report.snapshot().collapsedVoices == 1)
        }

        // MARK: - Parity with the diagnostics

        /// A report counter and the diagnostics it mirrors must agree on every real parse. Counters whose
        /// diagnostic never fires on a fixture are compared at zero, which still guards against over-counting.
        @Test func countersMatchTheirDiagnosticsOnTheSyntheticFixture() throws {
            guard #available(macOS 15.0, iOS 16.0, *) else { return }
            try expectCountersMatchDiagnostics([("synthetic", PDFSwiftReaderEntryTests.fixtureData())])
        }

        /// The same on every PDF in `SM_TEST_PDF_DIR` (see `LocalTestAssets`).
        @Test(.enabled(if: LocalTestAssets.pdfDirectoryPath != nil))
        func countersMatchTheirDiagnosticsOnRealFixtures() throws {
            let corpus = try URL(fileURLWithPath: #require(LocalTestAssets.pdfDirectoryPath))
            let files = try FileManager.default.contentsOfDirectory(atPath: corpus.path)
                .filter { $0.hasSuffix(".pdf") }
            #expect(!files.isEmpty)
            try expectCountersMatchDiagnostics(files.sorted().map { file in
                try (file, Data(contentsOf: corpus.appendingPathComponent(file)))
            })
        }

        private func expectCountersMatchDiagnostics(_ inputs: [(name: String, data: Data)]) throws {
            for (name, data) in inputs {
                let sink = DiagnosticSink()
                let collector = PDFImportReportCollector()
                var options = PDFImportOptions()
                options.diagnostics = { sink.append($0) }
                options.report = collector
                _ = try PDFImporter.parse(pdfData: data, options: options)
                let messages = sink.snapshot.map(\.message)
                func count(_ prefixes: String...) -> Int {
                    messages.count { message in prefixes.contains { message.hasPrefix($0) } }
                }
                let r = collector.snapshot()
                // The counter is per measure and the warning per voice, so a two-voice measure whose voices both
                // fail warns twice at one location.
                let unreconciledLocations = Set(
                    sink.snapshot.filter { $0.message.hasPrefix("Measure voice durations do not sum") }.map(\.location),
                )
                #expect(r.unreconciledStaffMeasures == unreconciledLocations.count, "\(name)")
                #expect(r.unreconciledStaffMeasures <= count("Measure voice durations do not sum"), "\(name)")
                #expect(r.stavesWithoutClef == count("no clef was read"), "\(name)")
                #expect(r.unknownMusicGlyphs == count("Unknown SMuFL codepoint"), "\(name)")
                #expect(r.droppedTextGlyphs == count("Dropped "), "\(name)")
                #expect(r.collapsedVoices == count("Voice 3+ collapsed"), "\(name)")
                let ignored = count("ignoring invalid time signature", "skipping duration reconciliation")
                #expect(r.ignoredTimeSignatures == ignored, "\(name)")
            }
        }
    }
#endif
