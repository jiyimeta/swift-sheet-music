import Foundation
@testable import SheetMusicCore
@testable import SheetMusicLayout
@testable import SheetMusicMSCX
import Testing

#if !canImport(CoreGraphics)
    /// On Android and WebAssembly, Foundation's own CoreGraphics shims also export `CGPoint`
    /// (see `Sources/SheetMusicLayout/Fonts/CGTypes+Android.swift`), so anchor explicitly to
    /// SheetMusicLayout's own definition instead of leaving it ambiguous.
    ///
    /// `private typealias` keeps this file-scoped — a module-scope `typealias CGPoint` here
    /// would collide with the same pattern in every other file in this target that needs it.
    private typealias CGPoint = SheetMusicLayout.CGPoint
#endif

@Suite("InstrumentChange layout")
struct InstrumentChangeLayoutTests {
    /// Eager FontMetricsProvider install — required by any test that hits
    /// `LayoutEngine.layout(...)` directly. See TestSupport.
    private let _installFontMetrics = TestSupport.installFontMetrics

    @Test("instrumentChange is Edwin 10pt bold, unframed")
    func styleDefaults() {
        let defaults = TextStyleType.instrumentChange.museScoreDefault
        #expect(defaults.face == "Edwin")
        #expect(defaults.size == 10)
        #expect(defaults.style == [.bold])
        #expect(defaults.frameType == .none)
        #expect(defaults.spatiumDependent == true)
    }

    @Test("staffText carries a style, and the skyline routes each one")
    func shapeKindPerStyle() {
        let origin = CGPoint(x: 10, y: 20)
        let staff = LayoutElement.staffText(
            text: "pizz.", origin: origin, color: nil, style: .staffText, anchor: nil,
        )
        let system = LayoutElement.staffText(
            text: "Swing", origin: origin, color: nil, style: .systemText, anchor: nil,
        )
        let change = LayoutElement.staffText(
            text: "to Accordion", origin: origin, color: nil,
            style: .instrumentChange, anchor: nil,
        )
        #expect(LayoutElementShape.kind(of: staff) == .staffText)
        #expect(LayoutElementShape.kind(of: system) == .systemText)
        // Instrument change reuses the staffText skyline slot: it is
        // staff-attached text with the same autoplace behaviour.
        #expect(LayoutElementShape.kind(of: change) == .staffText)
    }

    @Test("vertical translate preserves the style")
    func translatePreservesStyle() {
        let element = LayoutElement.staffText(
            text: "to Accordion",
            origin: CGPoint(x: 0, y: 0),
            color: nil,
            style: .instrumentChange,
            anchor: nil,
        )
        let moved = LayoutEngine.translate(element: element, dy: 12)
        guard case let .staffText(_, origin, _, style, _, _, _, _, _) = moved else {
            Issue.record("expected .staffText")
            return
        }
        #expect(style == .instrumentChange)
        #expect(origin.y == 12)
    }

    @Test("a visible change keeps its offset while staff text uses its baseline and staff clearance")
    func emitsElement() throws {
        let url = try #require(
            TestResources.url(
                forResource: "instrument-change", withExtension: "mscx",
            ),
        )
        let data = try Data(contentsOf: url)
        var score = try MSCXParser.parse(data)
        let anchorStaff = score.systemMeasures[2].elements
            .first { positioned in
                if case .instrumentChange = positioned.element { return true }
                return false
            }?.originalStaff
        // Add a "pizz."-style staff text on the SAME staff but at a
        // DIFFERENT tick (measure 0's downbeat, vs. the fixture's
        // instrument change on measure 2) so its bounding box never
        // overlaps the instrument change's in X — same-kind text
        // items that DO overlap get pushed apart by the skyline
        // autoplace pass (`AutoplaceRules.shouldIgnoreEachOther`:
        // same-kind text collides), which would corrupt a same-tick
        // comparison. Staying on the same staff keeps both elements
        // under the identical per-staff Y translate applied when
        // they're lifted into system space, so their DIFFERENCE below
        // is exact regardless of that (unrelated) transform.
        score.systemMeasures.updateValue(at: 0) { column in
            let pairs = column.elements.indices.map { (column.elements.eid(at: $0), column.elements[$0]) }
            column.elements = IdentifiedArray(pairs + [(
                .invalid,
                PositionedSystemElement(
                    position: .start,
                    element: .staffText(StaffText(text: "pizz.")),
                    originalStaff: anchorStaff,
                ),
            )])
        }
        let document = LayoutEngine.layout(
            score: score, options: ScoreViewOptions(), availableWidth: 800,
        )
        let texts = document.systems
            .flatMap(\.measures)
            .flatMap(\.elements)
            .compactMap { element -> (text: String, origin: CGPoint, style: TextStyleType)? in
                guard case let .staffText(text, origin, _, style, _, _, _, _, _) = element
                else { return nil }
                return (text, origin, style)
            }
        #expect(texts.contains { $0.text == "to Accordion" && $0.style == .instrumentChange })
        let change = try #require(
            texts.first { $0.text == "to Accordion" && $0.style == .instrumentChange },
        )
        let pizz = try #require(texts.first { $0.text == "pizz." && $0.style == .staffText })
        // Instrument changes retain their legacy anchor at staffTop - 2 sp. Staff text uses baseline staffTop - 1 sp
        // (its origin a descent below that), and its skyline shape is its ink: the p of "pizz." reaches about 0.4 sp
        // under the baseline, so it clears the staff's 0.5 sp minimum distance and nothing moves it.
        let font = TextInkGeometry.font(for: .staffText, metrics: document.metrics)
        let descent = FontMetrics.provider.descent(font: font)
        let gap = document.metrics.sp + descent
        #expect(abs(pizz.origin.y - change.origin.y - gap) < 0.001)
    }

    @Test("an invisible change is not drawn by default")
    func invisibleChangeIsNotDrawnByDefault() throws {
        let url = try #require(
            TestResources.url(
                forResource: "instrument-change", withExtension: "mscx",
            ),
        )
        var score = try MSCXParser.parse(Data(contentsOf: url))
        // Flip the fixture's single change to invisible.
        for measureIndex in score.systemMeasures.indices {
            for elementIndex in score.systemMeasures[measureIndex].elements.indices {
                guard case var .instrumentChange(change) =
                    score.systemMeasures[measureIndex].elements[elementIndex].element
                else { continue }
                change.visible = false
                score.systemMeasures.updateValue(at: measureIndex) { column in
                    column.elements.updateValue(at: elementIndex) { $0.element = .instrumentChange(change) }
                }
            }
        }
        let document = LayoutEngine.layout(
            score: score, options: ScoreViewOptions(), availableWidth: 800,
        )
        let drawn = document.systems
            .flatMap(\.measures)
            .flatMap(\.elements)
            .contains { element in
                guard case let .staffText(text, _, _, _, _, _, _, _, _) = element
                else { return false }
                return text == "to Accordion"
            }
        #expect(drawn == false)
    }
}
