#if SHEET_MUSIC_HAS_APPLE_PLATFORM_TEST_SUPPORT
    import CoreGraphics
    import Foundation
    @testable import SheetMusicPDF
    import Testing

    /// `beamLevels` credits a partial-beam stub to the stem it hangs off. The geometry is measured off a MuseScore
    /// export (spatium 4.75pt, stems down): a thirty-second beamed to a dotted eighth, so the thirty-second carries
    /// the primary beam plus two stubs, the second and third levels.
    struct PDFImporterBeamStubLevelTests {
        private let spatium: CGFloat = 4.75

        private func stem(x: CGFloat, from lo: CGFloat, to hi: CGFloat) -> PathSegment {
            PathSegment(
                kind: .vertical, rect: CGRect(x: x, y: lo, width: 0, height: hi - lo), lineWidth: 0.5, pageIndex: 0,
            )
        }

        private func beam(from x0: CGFloat, to x1: CGFloat, bottom: CGFloat, top: CGFloat) -> PathSegment {
            PathSegment(
                kind: .beam,
                rect: CGRect(x: x0, y: bottom, width: x1 - x0, height: top - bottom),
                lineWidth: 0,
                pageIndex: 0,
                quad: BeamQuad(
                    xRange: x0 ... x1, topSlope: 0, topIntercept: top, botSlope: 0, botIntercept: bottom, pageIndex: 0,
                ),
            )
        }

        private let stems: [CGFloat] = [162.8, 173.9]
        private var noteheads: [CGPoint] {
            [CGPoint(x: 162, y: 741), CGPoint(x: 173, y: 741)]
        }

        private func levels(_ beams: [PathSegment]) -> [Int: Int] {
            PDFImporter.computeBeamLevels(
                stems: stems.map { stem(x: $0, from: 724, to: 740) },
                beams: beams,
                noteheadOrigins: noteheads,
                spatium: spatium,
            )
        }

        /// The third-level stub sits ~1.5 spatia in from the stem's beamed end. It used to be tested against a
        /// 1.2-spatium band around its near edge, which it missed by 0.3pt, and the thirty-second read as a sixteenth.
        @Test func aThirtySecondsThirdLevelStubCounts() {
            let found = levels([
                beam(from: 162, to: 174, bottom: 723, top: 725),
                beam(from: 162, to: 168, bottom: 726, top: 728),
                beam(from: 162, to: 168, bottom: 730, top: 732),
            ])
            #expect(found[0] == 3)
            #expect(found[1] == 1)
        }

        /// A stub out by the notehead end is not the stem's — the beamed end decides, as it does for a full beam, so a
        /// neighbour's stub grazing the notehead does not add a level.
        @Test func aStubByTheNoteheadEndDoesNotCount() {
            let found = levels([
                beam(from: 162, to: 174, bottom: 723, top: 725),
                beam(from: 162, to: 168, bottom: 736, top: 738),
            ])
            #expect(found[0] == 1)
            #expect(found[1] == 1)
        }

        /// A stub that the stem stops short of is not on it, however close to the beamed end: a neighbour staff's
        /// stub 5–6pt past a stem's end gave a dotted eighth a sixteenth's level.
        @Test func aStubBeyondTheStemsEndIsNotItsOwn() {
            let found = levels([
                beam(from: 162, to: 174, bottom: 723, top: 725),
                beam(from: 156, to: 162, bottom: 717, top: 719),
            ])
            #expect(found[0] == 1)
        }

        /// A stub hangs off the stem at one of its ends; a stem passing under its middle is not its owner.
        @Test func aStemUnderAStubsMiddleIsNotItsOwner() {
            let found = levels([
                beam(from: 162, to: 174, bottom: 723, top: 725),
                beam(from: 158, to: 168, bottom: 726, top: 728),
            ])
            #expect(found[0] == 1)
        }
    }
#endif
