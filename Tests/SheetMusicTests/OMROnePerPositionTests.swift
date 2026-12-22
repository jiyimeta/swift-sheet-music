#if SHEET_MUSIC_HAS_APPLE_PLATFORM_TEST_SUPPORT
    import CoreGraphics
    import Foundation
    import SheetMusicCore
    @testable import SheetMusicPDF
    import Testing

    /// `OMRGlyphDetector.onePerPosition` at the eval manifest's radius: 0.5 sp of a 12 px staff space.
    struct OMROnePerPositionTests {
        static let radiusPx = 6.0

        static func detection(at center: CGPoint, score: Double) -> OMRDetectorDecode.Detection {
            OMRDetectorDecode.Detection(
                classIndex: 0, score: score, centerPx: center, originPx: center, advancePx: 10, renderedSizePx: 20,
            )
        }

        static func scored(_ semantic: SMuFLSemantic, score: Double) -> OMRGlyphDetector.ScoredGlyph {
            OMRGlyphDetector.ScoredGlyph(
                glyph: ClassifiedGlyph(
                    geometry: GlyphGeometry(
                        origin: .zero, advance: 10, renderedSize: 20, pageIndex: 0, fontSize: 0,
                    ),
                    semantic: semantic,
                ),
                score: score,
            )
        }

        /// Each entry: semantic, family, centre, score. Returns the semantics kept, in input order.
        static func kept(
            _ entries: [(SMuFLSemantic, OMRGlyphDetector.PositionFamily?, CGPoint, Double)],
        ) -> [SMuFLSemantic] {
            OMRGlyphDetector.onePerPosition(
                entries.map { scored($0.0, score: $0.3) },
                detections: entries.map { detection(at: $0.2, score: $0.3) },
                family: entries.map(\.1),
                radiusPx: radiusPx,
            ).map(\.glyph.semantic)
        }

        /// `Uma Thurman`'s thirty-second rest, also decoded as a sixteenth on the same cell: the likelier one stays.
        @Test func twoRestsOnOneCellKeepTheLikelierOne() {
            let cell = CGPoint(x: 100, y: 100)
            #expect(Self.kept([
                (.rest(.sixteenth), .rest, cell, 0.4),
                (.rest(.thirtySecond), .rest, CGPoint(x: 101, y: 100), 0.8),
            ]) == [.rest(.thirtySecond)])
        }

        /// Two voices' rests at one x stand staff spaces apart: both stay.
        @Test func twoVoicesRestsAtOneXBothStay() {
            #expect(Self.kept([
                (.rest(.eighth), .rest, CGPoint(x: 100, y: 80), 0.9),
                (.rest(.eighth), .rest, CGPoint(x: 100, y: 116), 0.5),
            ]) == [.rest(.eighth), .rest(.eighth)])
        }

        /// Only one family shadows its own: a rest and a clef on one cell both stay, and so does a notehead.
        @Test func otherFamiliesOnTheSameCellStay() {
            let cell = CGPoint(x: 100, y: 100)
            #expect(Self.kept([
                (.rest(.quarter), .rest, cell, 0.9),
                (.clefG, .clef, cell, 0.5),
                (.noteheadBlack, nil, cell, 0.4),
            ]) == [.rest(.quarter), .clefG, .noteheadBlack])
        }

        /// The manifest's class names map to the families: every rest and clef class, and nothing else.
        @Test func restAndClefClassesAreTheFamilies() {
            #expect(["rest16th", "rest32nd", "restWhole"].map(OMRGlyphDetector.positionFamily) == [.rest, .rest, .rest])
            #expect(["clefG", "clefF8va"].map(OMRGlyphDetector.positionFamily) == [.clef, .clef])
            #expect(OMRGlyphDetector.positionFamily("noteheadBlack") == nil)
        }

        /// A time-signature digit is a family of its own: a 6 and a 3 on one cell are one digit.
        @Test func timeSignatureClassesAreAFamily() {
            #expect(["timeSig3", "timeSig6", "timeSigCommon"].map(OMRGlyphDetector.positionFamily)
                == [.timeSignature, .timeSignature, .timeSignature])
        }

        /// Clefs keep the pass they had: an octave sibling on the same cell goes.
        @Test func aClefsOctaveSiblingOnTheSameCellGoes() {
            let cell = CGPoint(x: 100, y: 100)
            #expect(Self.kept([(.clefF, .clef, cell, 0.6), (.clefF8va, .clef, cell, 0.7)]) == [.clefF8va])
        }
    }
#endif
