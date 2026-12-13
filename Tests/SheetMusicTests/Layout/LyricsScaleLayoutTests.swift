import Foundation
import SheetMusicCore
@testable import SheetMusicLayout
import Testing

#if !canImport(CoreGraphics)
    /// On Android and WebAssembly, Foundation's own CoreGraphics shims also export the CG types, so anchor to
    /// SheetMusicLayout's own definitions instead of leaving them ambiguous (see `BreathLayoutTests`).
    private typealias CGFloat = SheetMusicLayout.CGFloat
    private typealias CGPoint = SheetMusicLayout.CGPoint
    private typealias CGRect = SheetMusicLayout.CGRect
#endif

/// `ScoreViewOptions.lyricsScale` — the host's lyric size multiplier, applied by the engine.
///
/// Every claim compares two layouts of the same score that differ only in the scale, so the numbers asserted are the
/// engine's own: an ink width that grows with the font, a stride between verse rows that grows with it, a staff below
/// that moves down to make room, and a staff-side edge that does not move.
@Suite("LayoutEngine — lyrics scale")
struct LyricsScaleLayoutTests {
    private let _installFontMetrics = TestSupport.installFontMetrics

    private static let staffSize: CGFloat = 20
    private static let sp: CGFloat = staffSize / 4

    // MARK: - Fixtures

    private static func lyric(
        _ text: String, _ syllabic: Syllabic = .single, verse: Int, ticks: Int = 0, above: Bool = false,
        size: Double? = nil,
    ) -> Lyric {
        var value = Lyric(
            text: text, syllabic: syllabic, ticks: ticks, verse: verse, properties: TextProperties(size: size),
        )
        if above { value.elementProperties = ElementProperties(placement: .above) }
        return value
    }

    private static func chord(_ pitch: Int, _ lyrics: [Lyric], duration: NoteDuration = .quarter) -> VoiceElement {
        .chord(Chord(duration: duration, notes: ChordNotes([Note(pitch: pitch, tpc: 14)]), lyrics: lyrics))
    }

    private static func score(_ staves: [[Measure]], longName: String? = nil) -> Score {
        Score(division: 480, parts: IdentifiedArray(staves.enumerated().map { index, measures in
            Part(
                id: "P\(index + 1)", instrument: Instrument(id: "voice", longName: longName),
                staves: [Staff(measures: measures)],
            )
        }))
    }

    /// Two staves. Staff 1's first bar carries three verses of long syllables that drive its spacing, the hyphenated
    /// word "Glo-ri-a" in verse 1 and a melisma on its last syllable; its second bar carries verses 1 and 2 only, so a
    /// verse-3 row there has to be derived rather than read off a syllable. Staff 2 carries no lyrics.
    private static func mainScore() -> Score {
        let first = Measure(voices: [Voice(elements: [
            chord(65, [
                lyric("Glo", .begin, verse: 0), lyric("Wonderful", verse: 1), lyric("Shining", verse: 2),
            ]),
            chord(67, [
                lyric("ri", .middle, verse: 0), lyric("Beautiful", verse: 1), lyric("brightly", verse: 2),
            ]),
            chord(69, [
                lyric("a", .end, verse: 0, ticks: 480), lyric("Marvelous", verse: 1), lyric("morning", verse: 2),
            ]),
            chord(67, [lyric("Splendid", verse: 1), lyric("sunrise", verse: 2)]),
        ])])
        let second = Measure(voices: [Voice(elements: [
            chord(65, [lyric("la", verse: 0), lyric("la", verse: 1)], duration: .whole),
        ])])
        let lower = Measure(voices: [Voice(elements: [chord(67, [], duration: .whole)])])
        return score([[first, second], [lower, lower]])
    }

    /// One staff, three bars. Bar 1 carries verses 1 and 3 with verse 2 left empty, so no row sits between them for the
    /// staff-wide row bands (`LyricRowBands`) to push verse 3 off its stride; bar 2 carries verse 1 only, so a verse-3
    /// row there is derived from it; bar 3 carries no syllable, so a row there comes from the style alone. The notes
    /// are C5, in the staff's third space, so no notehead or ledger line below the staff pushes verse 1 off its style
    /// row either (a C4 does, by 0.22 sp at 1.0, which `lyricLineY`'s style row does not know about).
    private static func skippedVerseScore() -> Score {
        score([[
            Measure(voices: [Voice(elements: [
                chord(72, [lyric("la", verse: 0), lyric("", verse: 1), lyric("lo", verse: 2)], duration: .whole),
            ])]),
            Measure(voices: [Voice(elements: [chord(72, [lyric("li", verse: 0)], duration: .whole)])]),
            Measure(voices: [Voice(elements: [chord(72, [], duration: .whole)])]),
        ]])
    }

    /// One staff whose only verse is placed above it.
    private static func aboveScore() -> Score {
        score([[Measure(voices: [Voice(elements: [
            chord(65, [lyric("Glo", verse: 0, above: true)], duration: .half),
            chord(67, [lyric("ria", verse: 0, above: true)], duration: .half),
        ])])]])
    }

    /// One bar of four quarters whose syllables are far wider than a quarter's spacing, so the bar's width is the
    /// syllables'. `size` sets an authored size override on every syllable (the Edwin measurement path).
    private static func lyricDrivenScore(size: Double?) -> Score {
        score([[Measure(voices: [Voice(elements: ["Wonderful", "Beautiful", "Marvelous", "Splendid"].map {
            chord(67, [lyric($0, verse: 0, size: size)])
        })])]])
    }

    /// `count` bars of four quarters on G4, each note carrying `verses` verses of a syllable with a descender.
    private static func verseBars(_ count: Int, verses: Int) -> [Measure] {
        let words = ["sing", "the", "long", "song"]
        return (0 ..< count).map { _ in
            Measure(voices: [Voice(elements: words.map { word in
                chord(67, (0 ..< verses).map { lyric(word, verse: $0) })
            })])
        }
    }

    private static func layout(
        _ score: Score, scale: CGFloat? = nil, cache: LayoutCache? = nil, wrapWidth: CGFloat? = nil,
    ) -> LayoutDocument {
        var options = ScoreViewOptions(
            staffSize: staffSize, wrapToViewWidth: wrapWidth != nil, includeTitleFrame: false,
        )
        if let scale { options.lyricsScale = scale }
        return LayoutEngine.layout(score: score, options: options, availableWidth: wrapWidth ?? 4000, cache: cache)
    }

    // MARK: - Probes

    /// A syllable as laid out, in document coordinates.
    private struct PlacedLyric {
        let text: String
        let verse: Int
        let measureIndex: Int
        let origin: CGPoint
        let ink: CGRect?
    }

    private static func placedLyrics(_ document: LayoutDocument) -> [PlacedLyric] {
        var result: [PlacedLyric] = []
        for system in document.systems {
            for measure in system.measures {
                let dx = system.origin.x + measure.origin.x
                let dy = system.origin.y + measure.origin.y
                for element in measure.elements {
                    guard case let .textMark(.lyrics(_, verse, _, _, _), text, origin, _) = element else { continue }
                    let ink = TextInkGeometry.rects(for: element, metrics: document.metrics)?.first
                    result.append(PlacedLyric(
                        text: text, verse: verse, measureIndex: measure.measureIndex,
                        origin: CGPoint(x: origin.x + dx, y: origin.y + dy),
                        ink: ink?.offsetBy(dx: dx, dy: dy),
                    ))
                }
            }
        }
        return result
    }

    private static func placed(_ text: String, in document: LayoutDocument) throws -> PlacedLyric {
        try #require(placedLyrics(document).first { $0.text == text })
    }

    /// The top line of the staff at flat index `index` in the first system, in document coordinates.
    private static func staffTop(_ index: Int, in document: LayoutDocument) throws -> CGFloat {
        let system = try #require(document.systems.first)
        return system.origin.y + system.staffOrigins[index].y
    }

    /// Whether `element` is lyric ink: a syllable, its hyphen or its melisma line.
    private static func isLyricInk(_ element: LayoutElement) -> Bool {
        switch element {
        case .textMark(.lyrics, _, _, _), .lyricHyphen, .lyricsMelisma: true
        default: false
        }
    }

    /// The top of the ink of the staff at `staffIndex` in `system`, in document coordinates: its top line, or whatever
    /// of its own (lyrics aside) stands above it — a clef, a measure number. An element belongs to the staff whose
    /// center its skyline box's center is nearest.
    private static func staffInkTop(_ staffIndex: Int, in system: LayoutSystem, metrics: StaffMetrics) -> CGFloat {
        let centers = system.staffOrigins.map { $0.y + system.sp * 2 }
        var top = system.staffOrigins[staffIndex].y
        for measure in system.measures {
            for element in measure.elements where !isLyricInk(element) {
                guard let shape = LayoutElementShape.shape(
                    for: element, id: 0, xOffset: 0, metrics: metrics,
                ) else { continue }
                for item in shape.rects {
                    let rect = item.rect.offsetBy(dx: 0, dy: measure.origin.y)
                    let nearest = centers.indices.min { abs(centers[$0] - rect.midY) < abs(centers[$1] - rect.midY) }
                    guard nearest == staffIndex else { continue }
                    top = min(top, rect.minY)
                }
            }
        }
        return system.origin.y + top
    }

    /// The bottom of the lowest syllable ink of `system`, in document coordinates.
    private static func lyricInkBottom(_ system: LayoutSystem, metrics: StaffMetrics) throws -> CGFloat {
        let bottoms = system.measures.flatMap { measure in
            measure.elements.compactMap { element -> CGFloat? in
                guard case .textMark(.lyrics, _, _, _) = element,
                      let ink = TextInkGeometry.rects(for: element, metrics: metrics)?.first else { return nil }
                return system.origin.y + measure.origin.y + ink.maxY
            }
        }
        return try #require(bottoms.max())
    }

    // MARK: - Size

    @Test func syllableInkWidthScales() throws {
        let unit = try #require(Self.placed("Wonderful", in: Self.layout(Self.mainScore(), scale: 1)).ink)
        let scaled = try #require(Self.placed("Wonderful", in: Self.layout(Self.mainScore(), scale: 1.5)).ink)
        #expect(abs(scaled.width / unit.width - 1.5) < 0.015)
    }

    @Test func nextSyllableMovesRight() throws {
        let unit = try Self.placed("Beautiful", in: Self.layout(Self.mainScore(), scale: 1))
        let scaled = try Self.placed("Beautiful", in: Self.layout(Self.mainScore(), scale: 1.5))
        #expect(scaled.origin.x > unit.origin.x)
    }

    @Test(arguments: [nil, 10.0] as [Double?])
    func firstStepNotNarrower(size: Double?) throws {
        let score = Self.lyricDrivenScore(size: size)
        let unit = try #require(Self.layout(score, scale: 1).systems.first?.measures.first)
        let step = try #require(Self.layout(score, scale: 1.1).systems.first?.measures.first)
        // Strictly wider: the bar is the syllables' width, so the first 10 % step widens it rather than switching the
        // measurement to a narrower path.
        #expect(step.width > unit.width)
    }

    @Test func instrumentNameIndentUnchanged() throws {
        let named = Self.score([[Measure(voices: [Voice(elements: [
            Self.chord(67, [Self.lyric("Wonderful", verse: 0)], duration: .whole),
        ])])]], longName: "Soprano")
        let unit = try #require(Self.layout(named, scale: 1).systems.first?.measures.first)
        let scaled = try #require(Self.layout(named, scale: 2).systems.first?.measures.first)
        #expect(scaled.origin.x == unit.origin.x)
    }

    // MARK: - Rows

    @Test func versesDoNotOverlapAtDouble() throws {
        let document = Self.layout(Self.mainScore(), scale: 2)
        let rows = try ["Glo", "Wonderful", "Shining"].map { try Self.placed($0, in: document) }
        let inks = try rows.map { try #require($0.ink) }
        #expect(!inks[0].intersects(inks[1]))
        #expect(!inks[1].intersects(inks[2]))
        #expect(!inks[0].intersects(inks[2]))
        // At least the scaled stride apart. Adjacent rows end up further apart than that, at 1.0 as at 2.0: a row's
        // box (its font's ascent + descent, 2 sp at 1.0) is taller than the 1.7 sp stride, and the staff-wide row
        // bands (`LyricRowBands`) push each row clear of the one inside it. The exact scaled stride is asserted where
        // no row sits between two verses (`lyricLineYMatchesPlacedRow`).
        let stride = Self.sp * 1.7 * 2
        #expect(rows[1].origin.y - rows[0].origin.y > stride - Self.sp * 0.01)
        #expect(rows[2].origin.y - rows[1].origin.y > stride - Self.sp * 0.01)
    }

    @Test func staffSideEdgeStays() throws {
        func gap(_ scale: CGFloat) throws -> CGFloat {
            let document = Self.layout(Self.mainScore(), scale: scale)
            let ink = try #require(Self.placed("Glo", in: document).ink)
            return try ink.minY - (Self.staffTop(0, in: document) + Self.sp * 4)
        }
        #expect(try gap(2) >= gap(1) - Self.sp * 0.2)
    }

    @Test func aboveStaffRowsGrowUpward() throws {
        /// Both relative to the staff's top line: the system itself moves down to make room for the taller row.
        func probe(_ scale: CGFloat) throws -> (gap: CGFloat, center: CGFloat) {
            let document = Self.layout(Self.aboveScore(), scale: scale)
            let syllable = try Self.placed("Glo", in: document)
            let ink = try #require(syllable.ink)
            let top = try Self.staffTop(0, in: document)
            return (top - ink.maxY, syllable.origin.y - top)
        }
        let unit = try probe(1)
        let scaled = try probe(2)
        #expect(scaled.gap >= unit.gap - Self.sp * 0.2)
        #expect(scaled.center < unit.center)
    }

    @Test func staffBelowMovesDown() throws {
        let unit = try Self.staffTop(1, in: Self.layout(Self.mainScore(), scale: 1))
        let scaled = try Self.staffTop(1, in: Self.layout(Self.mainScore(), scale: 2))
        #expect(scaled > unit)
    }

    /// The gap, in sp, from the lowest syllable of a staff carrying `verses` verses down to the ink of the staff below
    /// it in the same system — a second part with no lyrics.
    private static func staffClearance(_ scale: CGFloat, verses: Int) throws -> CGFloat {
        let lower = Measure(voices: [Voice(elements: [chord(71, [], duration: .whole)])])
        let document = layout(score([verseBars(2, verses: verses), [lower, lower]]), scale: scale)
        let system = try #require(document.systems.first)
        let bottom = try lyricInkBottom(system, metrics: document.metrics)
        return (staffInkTop(1, in: system, metrics: document.metrics) - bottom) / sp
    }

    /// The gap, in sp, from the lowest syllable of a system carrying `verses` verses down to the ink of the next
    /// system — the same part, wrapped.
    private static func systemClearance(_ scale: CGFloat, verses: Int) throws -> CGFloat {
        let document = layout(score([verseBars(8, verses: verses)]), scale: scale, wrapWidth: 300)
        try #require(document.systems.count >= 2)
        let bottom = try lyricInkBottom(document.systems[0], metrics: document.metrics)
        return (staffInkTop(0, in: document.systems[1], metrics: document.metrics) - bottom) / sp
    }

    /// The last verse row clears whatever sits below it, at 100 % and at 200 %.
    ///
    /// Measured 2026-12-14 (Apple font metrics), lowest syllable ink to the ink below:
    ///
    ///     verses  scale  staff below   next system
    ///     4       1.0    1.12 sp       11.86 sp
    ///     4       2.0    0.24 sp       11.87 sp
    ///     3       1.0    1.12 sp
    ///     3       2.0    0.41 sp
    ///
    /// The staff gap shrinks as the scale grows: with four verses (and with any verse count once low notes push the
    /// rows) the pad under the staff is the measured one, read at the last row's center (`staffBottomPads`), so the
    /// half of a scaled syllable that hangs below its center eats into the 2 sp the staff below keeps above itself.
    /// At 200 % that still leaves a gap; this test is what notices if it stops doing so.
    @Test(arguments: [1.0, 2.0] as [Double], [3, 4])
    func versesClearStaffBelow(scale: Double, verses: Int) throws {
        #expect(try Self.staffClearance(CGFloat(scale), verses: verses) > 0)
        #expect(try Self.systemClearance(CGFloat(scale), verses: verses) > 0)
    }

    private static func lyricLineY(_ document: LayoutDocument, measureIndex: Int, verse: Int) -> CGFloat? {
        document.lyricLineY(
            at: VoiceElementID(
                staff: StaffAddress(partIndex: 0, staffIndexInPart: 0), measureIndex: measureIndex, voiceIndex: 0,
                elementIndex: 0,
            ),
            verse: verse, placementStyle: nil, elementProperties: .default, textProperties: TextProperties(),
        )
    }

    @Test func lyricLineYMatchesPlacedRow() throws {
        let document = Self.layout(Self.skippedVerseScore(), scale: 1.5)
        let first = try Self.placed("la", in: document)
        let third = try Self.placed("lo", in: document)
        // Nothing pushes verse 3 here, so it sits exactly two scaled strides below verse 1.
        #expect(abs(third.origin.y - first.origin.y - Self.sp * 1.7 * 1.5 * 2) < Self.sp * 0.01)
        // Bar 2 has no verse-3 syllable, so its row comes from the nearest verse there, two scaled strides below.
        let derived = try #require(Self.lyricLineY(document, measureIndex: 1, verse: 2))
        #expect(abs(derived - third.origin.y) < Self.sp * 0.01)
        // Bar 3 has no syllable at all, so its rows come from the style, at the same scale.
        let styledFirst = try #require(Self.lyricLineY(document, measureIndex: 2, verse: 0))
        let styledThird = try #require(Self.lyricLineY(document, measureIndex: 2, verse: 2))
        #expect(abs(styledFirst - first.origin.y) < Self.sp * 0.01)
        #expect(abs(styledThird - third.origin.y) < Self.sp * 0.01)
    }

    // MARK: - Caching and the unit scale

    @Test func warmCacheMatchesCold() {
        let score = Self.mainScore()
        let cache = LayoutCache()
        _ = Self.layout(score, scale: 1, cache: cache)
        let warm = Self.layout(score, scale: 1.5, cache: cache)
        let cold = Self.layout(score, scale: 1.5)
        #expect(warm.systems.flatMap(\.measures).map(\.width) == cold.systems.flatMap(\.measures).map(\.width))
        #expect(Self.placedLyrics(warm).map(\.origin) == Self.placedLyrics(cold).map(\.origin))
    }

    @Test func unitScaleUnchanged() {
        #expect(Self.layout(Self.mainScore()) == Self.layout(Self.mainScore(), scale: 1))
    }

    /// A host that does not clamp can send a scale that is not finite and positive. The engine reads it as `1`, and
    /// reads it so in its cache keys too: a NaN left in the system key never equals itself, so every system would
    /// miss the cache on every layout.
    @Test(arguments: [.nan, .infinity, 0, -1] as [Double])
    func invalidScaleReadsAsUnitAndKeepsTheCache(scale: Double) {
        let score = Self.mainScore()
        #expect(Self.layout(score, scale: CGFloat(scale)) == Self.layout(score))
        let cache = LayoutCache()
        _ = Self.layout(score, scale: CGFloat(scale), cache: cache)
        let hits = cache.systemHits
        _ = Self.layout(score, scale: CGFloat(scale), cache: cache)
        #expect(cache.systemHits > hits)
    }
}
