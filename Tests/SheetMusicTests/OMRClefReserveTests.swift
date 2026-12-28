#if SHEET_MUSIC_HAS_APPLE_PLATFORM_TEST_SUPPORT
    import CoreGraphics
    import Foundation
    @testable import SheetMusicPDF
    import Testing

    /// A 10-pt staff space and two staves of one system: the upper one's lines at y 300–340, the lower one's at
    /// 200–240. A treble clef's origin is on its staff's second line from the bottom — 310 and 210 — and the system's
    /// clefs stand at x 60, right of a brace at 45.
    struct OMRClefReserveTests {
        static let paths: [PathSegment] = [200, 210, 220, 230, 240, 300, 310, 320, 330, 340].map { y in
            PathSegment(
                kind: .horizontal, rect: CGRect(x: 40, y: y, width: 500, height: 0), lineWidth: 1, pageIndex: 0,
                quad: nil,
            )
        }

        static func glyph(_ semantic: SMuFLSemantic, _ x: CGFloat, _ y: CGFloat) -> ClassifiedGlyph {
            ClassifiedGlyph(
                geometry: GlyphGeometry(origin: CGPoint(x: x, y: y), advance: 25, renderedSize: 40, pageIndex: 0),
                semantic: semantic,
            )
        }

        static func reserve(_ semantic: SMuFLSemantic, _ x: CGFloat, _ y: CGFloat) -> OMRGlyphDetector.ScoredGlyph {
            OMRGlyphDetector.ScoredGlyph(glyph: glyph(semantic, x, y), score: 0.17)
        }

        static func admitted(_ reserve: [OMRGlyphDetector.ScoredGlyph], kept: [ClassifiedGlyph]) -> [CGPoint] {
            OMRClefReserve.admit(reserve, kept: kept, paths: paths, staffSpacingPt: 10).map(\.glyph.geometry.origin)
        }

        static let upperStart: [ClassifiedGlyph] = [
            glyph(.brace, 45, 205), glyph(.clefG, 60, 310), glyph(.noteheadBlack, 120, 315),
        ]

        @Test func aStaffThatBeginsWithoutAClefTakesTheReserveClef() {
            let found = Self.admitted([Self.reserve(.clefG8vb, 60.5, 210)], kept: Self.upperStart)
            #expect(found == [CGPoint(x: 60.5, y: 210)])
        }

        @Test func aStaffThatAlreadyHasAClefTakesNone() {
            let kept = Self.upperStart + [Self.glyph(.clefF, 60, 230)]
            #expect(Self.admitted([Self.reserve(.clefG8vb, 60, 210)], kept: kept).isEmpty)
        }

        /// A clef change in the upper staff at x 200 does not make x 200 a clef column: it does not begin its staff.
        @Test func aReserveClefInsideAStaffIsNotTaken() {
            let kept = Self.upperStart + [
                Self.glyph(.clefF, 200, 330), Self.glyph(.noteheadBlack, 120, 215),
            ]
            #expect(Self.admitted([Self.reserve(.clefG, 200, 210)], kept: kept).isEmpty)
        }

        @Test func aReserveClefOffTheStaffLinesIsNotTaken() {
            #expect(Self.admitted([Self.reserve(.clefG, 60, 270)], kept: Self.upperStart).isEmpty)
        }

        // MARK: - A clef change scored under τ

        /// The upper staff's barline at x 226, 2.6 sp right of a clef change at x 200.
        static let barline = PathSegment(
            kind: .vertical, rect: CGRect(x: 226, y: 300, width: 0, height: 40), lineWidth: 1, pageIndex: 0, quad: nil,
        )

        static func changes(_ semantic: SMuFLSemantic, score: Double = 0.26, withBarline: Bool = true) -> [CGPoint] {
            let candidate = OMRGlyphDetector.ScoredGlyph(glyph: glyph(semantic, 200, 310), score: score)
            return OMRClefReserve.admit(
                [candidate], kept: upperStart, paths: paths + (withBarline ? [barline] : []), staffSpacingPt: 10,
            ).map(\.glyph.geometry.origin)
        }

        /// `Problem`'s cue `clefG8vb` at 0.26, 2.7 sp before its barline on a treble staff.
        @Test func aTrebleClefChangeBeforeABarlineIsTaken() {
            #expect(Self.changes(.clefG8vb) == [CGPoint(x: 200, y: 310)])
        }

        @Test func aClefChangeWithNoBarlineAfterItIsNotTaken() {
            #expect(Self.changes(.clefG8vb, withBarline: false).isEmpty)
        }

        /// The staff's own clef again changes nothing; an octave-15 class or a low score is as likely stray ink.
        @Test(arguments: [(SMuFLSemantic.clefG, 0.26), (.clefG15mb, 0.26), (.clefG8vb, 0.12)])
        func aClefChangeThatChangesNothingOrIsUnsureIsNotTaken(semantic: SMuFLSemantic, score: Double) {
            #expect(Self.changes(semantic, score: score).isEmpty)
        }

        @Test func aPageWithNoKeptClefTakesNone() {
            let kept = [Self.glyph(.noteheadBlack, 120, 315)]
            #expect(Self.admitted([Self.reserve(.clefG, 60, 310)], kept: kept).isEmpty)
        }
    }
#endif
