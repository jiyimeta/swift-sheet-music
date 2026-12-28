@testable import SheetMusicBridgeCore
import SheetMusicFoundation
import SheetMusicLayout
@testable import SheetMusicWasmBridge
import Testing

@Suite("layout entry points")
struct LayoutEntryTests {
    @Test("computeLayout returns decodable flat bytes")
    func computeLayoutReturnsFlatBytes() throws {
        let handle = try loadScore(bytes: jsBytes(SampleScore.mscz()))
        defer { releaseScore(handle: handle) }
        let bytes = computeLayout(
            handle: handle, pageWidthMM: 210, pageHeightMM: 297, options: layoutOptions(),
        )
        #expect(!bytes.isEmpty)
        let pages = try DrawProgramFlat.decode(bytes.bridgedData)
        let first = try #require(pages.first)
        #expect(first.widthMM == 210)
        #expect(!first.commands.isEmpty)
    }

    @Test("lyricsScale is absent on the wire at 1 and carried otherwise")
    func lyricsScaleWireIsNilAtOne() {
        let atOne = layoutOptions(lyricsScale: 1).wire.lyricsScale
        let enlarged = layoutOptions(lyricsScale: 1.5).wire.lyricsScale
        #expect(atOne == nil)
        #expect(enlarged == 1.5)
    }

    @Test("computeLayout for an unknown handle returns empty")
    func computeLayoutForUnknownHandleIsEmpty() {
        #expect(
            computeLayout(
                handle: 999_999, pageWidthMM: 210, pageHeightMM: 297, options: layoutOptions(),
            ).isEmpty,
        )
    }

    @Test("pageBreaks reports one more boundary than pages")
    func pageBreaksShape() throws {
        let handle = try loadScore(bytes: jsBytes(SampleScore.mscz()))
        defer { releaseScore(handle: handle) }
        _ = computeLayout(
            handle: handle, pageWidthMM: 210, pageHeightMM: 297, options: layoutOptions(),
        )
        let breaks = pageBreaks(handle: handle, pageHeightMM: 297)
        try #require(breaks.count >= 2)
        #expect(breaks[0] == 0)
        #expect(breaks[breaks.count - 1] > 0)
    }

    /// `pageBreaks` reads the cached document rather than re-engraving, so a
    /// handle that has never been laid out has nothing to report. Returning
    /// empty rather than laying out implicitly keeps the cost of the call
    /// predictable.
    @Test("pageBreaks before a layout returns empty")
    func pageBreaksWithoutLayoutIsEmpty() throws {
        let handle = try loadScore(bytes: jsBytes(SampleScore.mscz()))
        defer { releaseScore(handle: handle) }
        #expect(pageBreaks(handle: handle, pageHeightMM: 297).isEmpty)
    }

    @Test("releasing a score drops its cached layout")
    func releaseDropsTheCachedLayout() throws {
        let handle = try loadScore(bytes: jsBytes(SampleScore.mscz()))
        _ = computeLayout(
            handle: handle, pageWidthMM: 210, pageHeightMM: 297, options: layoutOptions(),
        )
        releaseScore(handle: handle)
        #expect(pageBreaks(handle: handle, pageHeightMM: 297).isEmpty)
    }

    @Test("page layout can produce multiple pages")
    func pageLayoutCanProduceMultiplePages() throws {
        let handle = try loadScore(bytes: jsBytes(SampleScore.mscz(score: SampleScore.longScore())))
        defer { releaseScore(handle: handle) }
        let bytes = computeLayout(
            handle: handle,
            pageWidthMM: 210,
            pageHeightMM: 80,
            options: layoutOptions(layoutMode: 2),
        )
        let pages = try DrawProgramFlat.decode(bytes.bridgedData)
        #expect(pages.count > 1)
    }

    /// Raw values as `LayoutOptionsWire.breakPolicyRaw` defines them. `0` is what the TypeScript resolver sends
    /// when a host leaves `breakPolicy` out, so it has to paginate like `.honor`.
    ///
    /// `2` (`.ignoreSystemBreaks`) is the row that matters: it still honors the authored page break, so a
    /// `pageBreaks` that read anything but `LayoutOptionsWire.breakPolicy` — the way it once read a boolean the web
    /// could only set to honor-all or ignore-all — reports one page where the layout drew two.
    @Test(
        "pageBreaks follows the cached layout break policy",
        arguments: [(0, 3), (1, 3), (2, 3), (3, 2)],
    )
    func pageBreaksFollowsCachedBreakPolicy(breakPolicyRaw: Int, expectedBoundaries: Int) throws {
        let handle = try loadScore(bytes: jsBytes(SampleScore.mscz(score: SampleScore.pageBreakScore())))
        defer { releaseScore(handle: handle) }

        _ = computeLayout(
            handle: handle,
            pageWidthMM: 210,
            pageHeightMM: 297,
            options: layoutOptions(breakPolicyRaw: breakPolicyRaw),
        )
        #expect(pageBreaks(handle: handle, pageHeightMM: 10000).count == expectedBoundaries)
    }

    /// Every system fits on one page and the box after the last bar does not, so it gets a page of its own — which
    /// ends at the box's bottom: the content's end, not the document's, whose height adds the 6 sp bottom margin.
    @Test("pageBreaks ends a frames-only last page at the content bottom")
    func pageBreaksEndAFramesOnlyPageAtTheContentBottom() throws {
        let handle = try loadScore(bytes: jsBytes(SampleScore.mscz(score: SampleScore.trailingFrameScore())))
        defer { releaseScore(handle: handle) }
        _ = computeLayout(handle: handle, pageWidthMM: 210, pageHeightMM: 297, options: layoutOptions(marginBottom: 6))
        let document = try #require(LayoutDocumentCache.value(for: Int64(handle)))
        let last = try #require(document.systems.last)
        let box = try #require(document.frames.last)
        try #require(document.size.height > box.bottom, "the bottom margin must be below the box")
        let ptToMM = 25.4 / 72
        let breaks = pageBreaks(handle: handle, pageHeightMM: Double(last.origin.y + last.size.height + 1) * ptToMM)
        #expect(breaks.count == 3)
        #expect(abs((breaks.last ?? 0) - Double(box.bottom) * ptToMM) < 1e-6)
    }

    /// Without frames the last offset is the last system's bottom, as it always was, whatever the bottom margin.
    @Test("pageBreaks of a score without frames still ends at the last system")
    func pageBreaksWithoutFramesEndAtTheLastSystem() throws {
        let handle = try loadScore(bytes: jsBytes(SampleScore.mscz(score: SampleScore.pageBreakScore())))
        defer { releaseScore(handle: handle) }
        _ = computeLayout(handle: handle, pageWidthMM: 210, pageHeightMM: 297, options: layoutOptions(marginBottom: 6))
        let document = try #require(LayoutDocumentCache.value(for: Int64(handle)))
        let last = try #require(document.systems.last)
        let breaks = pageBreaks(handle: handle, pageHeightMM: 10000)
        #expect(document.frames.isEmpty)
        #expect(breaks.count == 3)
        #expect(breaks.last == Double(last.origin.y + last.size.height) / (72.0 / 25.4))
    }

    /// The web's options reach the same resolution Android's do, so `.ignoreSystemBreaks` is not a policy one
    /// platform can express and the other cannot.
    @Test("breakPolicyRaw resolves through LayoutOptionsWire.breakPolicy")
    func breakPolicyRawResolvesThroughTheWire() {
        #expect(layoutOptions().wire.breakPolicy == .honor)
        #expect(layoutOptions(breakPolicyRaw: 2).wire.breakPolicy == .ignoreSystemBreaks)
        #expect(layoutOptions(breakPolicyRaw: 3).wire.breakPolicy == .ignoreAll)
    }

    @Test("transpose and hidden staves change flat bytes")
    func optionsAffectFlatBytes() throws {
        let transposedHandle = try loadScore(bytes: jsBytes(SampleScore.mscz()))
        defer { releaseScore(handle: transposedHandle) }
        let normal = computeLayout(
            handle: transposedHandle,
            pageWidthMM: 210,
            pageHeightMM: 297,
            options: layoutOptions(),
        ).bridgedData
        let transposed = computeLayout(
            handle: transposedHandle,
            pageWidthMM: 210,
            pageHeightMM: 297,
            options: layoutOptions(transposeSemitones: 2),
        ).bridgedData
        #expect(transposed != normal)

        let hiddenHandle = try loadScore(bytes: jsBytes(SampleScore.mscz(score: SampleScore.twoStaffScore())))
        defer { releaseScore(handle: hiddenHandle) }
        let visibleStaves = computeLayout(
            handle: hiddenHandle,
            pageWidthMM: 210,
            pageHeightMM: 297,
            options: layoutOptions(),
        ).bridgedData
        let hiddenStaff = computeLayout(
            handle: hiddenHandle,
            pageWidthMM: 210,
            pageHeightMM: 297,
            options: layoutOptions(hiddenStaves: [HiddenStaff(partIndex: 0, staffIndexInPart: 1)]),
        ).bridgedData
        #expect(hiddenStaff != visibleStaves)
    }

    @Test("installFontMetrics rejects an empty payload")
    func installRejectsEmpty() {
        #expect(installFontMetrics(bytes: jsBytes([])) == false)
    }

    @Test("installFontMetrics rejects garbage")
    func installRejectsGarbage() {
        #expect(installFontMetrics(bytes: jsBytes([0xFF, 0xFF, 0xFF, 0xFF])) == false)
    }

    @Test("installFontMetrics accepts a well-formed table")
    func installAcceptsWellFormedTable() {
        // `installFontMetrics` mutates the process-wide `FontMetrics.provider`
        // — the same global `Tests/SheetMusicTests` suites read after installing
        // the real Bravura table through `TestSupport.installFontMetrics`. Both
        // test targets link into one merged wasm test binary/process (`swift
        // package … js test` builds every declared test target together), so
        // without a restore this single-glyph synthetic table stays installed
        // for whichever `SheetMusicTests` suite happens to read
        // `FontMetrics.provider` next — silently substituting stub-shaped
        // glyph bboxes for codepoints this table never measured (e.g.
        // articulation glyphs) and failing tests that assert exact geometry,
        // with no relation to which font-metrics provider they intended to use.
        let previousProvider = FontMetrics.provider
        defer { FontMetrics.provider = previousProvider }

        // SMFT v4 with one face and a single glyph, assembled by hand so the
        // wasm suite needs no preopened directory. Layout: magic | version |
        // f64 referenceSize | u32 faceCount | (u32 nameLen + name + f32 ascent
        // + f32 descent + f32 leading + u32 glyphCount + (u32 codepoint +
        // f32 × 5) × glyphCount) × faceCount. See `FontMetricsTable.swift`.
        var bytes: [UInt8] = []
        func u32(_ v: UInt32) {
            for i in 0 ..< 4 {
                bytes.append(UInt8(truncatingIfNeeded: v >> (8 * i)))
            }
        }
        func f32(_ v: Float) {
            u32(v.bitPattern)
        }
        func f64(_ v: Double) {
            let b = v.bitPattern
            for i in 0 ..< 8 {
                bytes.append(UInt8(truncatingIfNeeded: b >> (8 * i)))
            }
        }
        func string(_ s: String) {
            let utf8 = Array(s.utf8)
            u32(UInt32(utf8.count))
            bytes.append(contentsOf: utf8)
        }
        u32(0x534D_4654)
        u32(4)
        f64(1000)
        u32(1) // faceCount
        string(SMuFLFamily.bravura)
        f32(2012) // ascent
        f32(2012) // descent
        f32(0) // leading
        u32(1) // glyphCount
        u32(0xE0A4) // noteheadBlack
        f32(295)
        f32(0)
        f32(-125)
        f32(295)
        f32(250)
        #expect(installFontMetrics(bytes: jsBytes(bytes)) == true)
    }

    private func layoutOptions(
        layoutMode: Int = 0,
        staffSize: Double = 28,
        breakPolicyRaw: Int = 0,
        collapseMultiMeasureRests: Bool = false,
        showsInvisibleElements: Bool = false,
        showsLyrics: Bool = true,
        lyricsScale: Double = 1,
        transposeSemitones: Int = 0,
        hiddenStaves: [HiddenStaff] = [],
        clefOverrides: [ClefOverride] = [],
        marginBottom: Double = -1,
    ) -> LayoutOptions {
        LayoutOptions(
            layoutMode: layoutMode,
            staffSize: staffSize,
            breakPolicyRaw: breakPolicyRaw,
            collapseMultiMeasureRests: collapseMultiMeasureRests,
            showsInvisibleElements: showsInvisibleElements,
            showsLyrics: showsLyrics,
            lyricsScale: lyricsScale,
            transposeSemitones: transposeSemitones,
            hiddenStaves: hiddenStaves,
            clefOverrides: clefOverrides,
            spacing: EngravingSpacingOptions(
                minNoteDistance: -1,
                spacePerQuarter: -1,
                systemStretch: -1,
                marginTop: -1,
                marginLeading: -1,
                marginBottom: marginBottom,
                marginTrailing: -1,
                firstSystemIndent: -1,
                continuationSystemIndent: -1,
                minStaffGap: -1,
                systemVerticalPadding: -1,
            ),
        )
    }
}
