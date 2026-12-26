#if SHEET_MUSIC_HAS_APPLE_PLATFORM_TEST_SUPPORT
    import CoreGraphics
    import Foundation
    @testable import SheetMusicPDF
    import Testing

    /// A 10-pt staff space and one staff whose treble clef's origin is at y 310: the staff's clef at x 60, a
    /// notehead at x 120, and a mid-staff clef at x 200. Centres are taken at the origins, with a 5-px radius.
    struct OMRClefRestatementTests {
        static let radiusPx = 5.0

        static func scored(
            _ semantic: SMuFLSemantic, _ x: CGFloat, _ y: CGFloat = 310, score: Double,
        ) -> OMRGlyphDetector.ScoredGlyph {
            OMRGlyphDetector.ScoredGlyph(
                glyph: ClassifiedGlyph(
                    geometry: GlyphGeometry(origin: CGPoint(x: x, y: y), advance: 25, renderedSize: 40, pageIndex: 0),
                    semantic: semantic,
                ),
                score: score,
            )
        }

        static func restated(
            _ kept: [OMRGlyphDetector.ScoredGlyph], candidates: [OMRGlyphDetector.ScoredGlyph],
        ) -> [SMuFLSemantic] {
            OMRClefRestatement.restate(
                kept, keptCenters: kept.map(\.glyph.geometry.origin),
                candidates: candidates, candidateCenters: candidates.map(\.glyph.geometry.origin),
                radiusPx: radiusPx, staffSpacingPt: 10,
            ).map(\.glyph.semantic)
        }

        static func staff(start: SMuFLSemantic = .clefG8vb, mid: SMuFLSemantic) -> [OMRGlyphDetector.ScoredGlyph] {
            [
                scored(start, 60, score: 0.865), scored(.noteheadBlack, 120, 315, score: 0.9),
                scored(mid, 200, score: 0.458),
            ]
        }

        /// `ラストソング`'s restated `clefG8vb` at 0.330 beside a `clefG15mb` at 0.458 — 0.72 of it — reads back.
        @Test func aRestatementAtTheRatioReplacesItsOctaveSibling() {
            let found = Self.restated(
                Self.staff(mid: .clefG15mb), candidates: [Self.scored(.clefG8vb, 200.5, score: 0.330)],
            )
            #expect(found == [.clefG8vb, .noteheadBlack, .clefG8vb])
        }

        @Test func aRestatementUnderTheRatioDoesNot() {
            let found = Self.restated(
                Self.staff(mid: .clefG15mb), candidates: [Self.scored(.clefG8vb, 200.5, score: 0.25)],
            )
            #expect(found == [.clefG8vb, .noteheadBlack, .clefG15mb])
        }

        /// A restatement off the position — more than the radius away — is another glyph.
        @Test func aCandidateOutsideTheRadiusDoesNot() {
            let found = Self.restated(
                Self.staff(mid: .clefG15mb), candidates: [Self.scored(.clefG8vb, 210, score: 0.4)],
            )
            #expect(found == [.clefG8vb, .noteheadBlack, .clefG15mb])
        }

        /// A clef that starts its staff is the staff's own clef, not a restatement: nothing left of it but clefs.
        @Test func aClefThatStartsItsStaffIsUnaffected() {
            let kept = [Self.scored(.clefG8vb, 60, score: 0.865), Self.scored(.clefG15mb, 90, score: 0.458)]
            let found = Self.restated(kept, candidates: [Self.scored(.clefG8vb, 90.5, score: 0.40)])
            #expect(found == [.clefG8vb, .clefG15mb])
        }

        /// G → F is a real clef change, whatever scored beside it.
        @Test func aChangeOfBaseIsUnaffected() {
            let found = Self.restated(
                Self.staff(mid: .clefF), candidates: [Self.scored(.clefG8vb, 200.5, score: 0.40)],
            )
            #expect(found == [.clefG8vb, .noteheadBlack, .clefF])
        }

        /// With no clef left of it on its staff there is nothing to restate; a clef on another staff is not one.
        @Test func noClefToTheLeftLeavesItUnaffected() {
            let kept = [
                Self.scored(.clefG8vb, 60, 400, score: 0.865), Self.scored(.noteheadBlack, 120, 315, score: 0.9),
                Self.scored(.clefG15mb, 200, score: 0.458),
            ]
            let found = Self.restated(kept, candidates: [Self.scored(.clefG8vb, 200.5, score: 0.40)])
            #expect(found == [.clefG8vb, .noteheadBlack, .clefG15mb])
        }

        /// The F family restates as the G family does.
        @Test func anFRestatementReplacesItsOctaveSibling() {
            let found = Self.restated(
                Self.staff(start: .clefF, mid: .clefF8vb), candidates: [Self.scored(.clefF, 200, score: 0.35)],
            )
            #expect(found == [.clefF, .noteheadBlack, .clefF])
        }

        @Test func basesGroupTheOctaveSiblings() {
            #expect([SMuFLSemantic.clefG, .clefG8vb, .clefG8va, .clefG15mb, .clefG15ma].map(OMRClefRestatement.base)
                == [.g, .g, .g, .g, .g])
            #expect([SMuFLSemantic.clefF, .clefF8vb, .clefF8va, .clefF15mb, .clefF15ma].map(OMRClefRestatement.base)
                == [.f, .f, .f, .f, .f])
            #expect(OMRClefRestatement.base(.clefC) == nil)
            #expect(OMRClefRestatement.base(.clefPercussion) == nil)
        }
    }
#endif
