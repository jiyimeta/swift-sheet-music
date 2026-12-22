#if SHEET_MUSIC_HAS_APPLE_PLATFORM_TEST_SUPPORT
    import CoreGraphics
    import Foundation
    @testable import SheetMusicPDF
    import Testing

    /// A full beam's endpoint pad scales with the staff. The geometry is the raster read of `Am I ready`'s drum
    /// staff (spatium 3.3pt, stems up): a sixteenth beamed to an eighth, the sixteenth's beamlet ending 1.4pt short
    /// of the eighth's stem — inside the absolute 1.5pt pad, outside 0.3 spatia.
    struct PDFImporterSmallStaffBeamletTests {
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

        private func levels(spatium: CGFloat) -> [Int: Int] {
            PDFImporter.computeBeamLevels(
                stems: [stem(x: 655.2, from: 90.7, to: 100.3), stem(x: 660.7, from: 87.1, to: 99.6)],
                beams: [
                    beam(from: 655.0, to: 661.0, bottom: 97.8, top: 100.3),
                    beam(from: 655.0, to: 659.3, bottom: 95.5, top: 97.8),
                ],
                noteheadOrigins: [CGPoint(x: 650, y: 89), CGPoint(x: 656, y: 86)],
                spatium: spatium,
            )
        }

        /// The beamlet is the sixteenth's alone: the eighth after it keeps one level.
        @Test func aBeamletShortOfTheNextStemIsAStub() {
            let found = levels(spatium: 3.3)
            #expect(found[0] == 2)
            #expect(found[1] == 1)
        }

        /// Full-size staves keep the pad the importer was fitted with.
        @Test func theFullSizePadStaysAtItsFittedValue() {
            #expect(PDFImporter.BeamReach.forSpatium(5).endpointPad == PDFImporter.beamEndpointPad)
            #expect(PDFImporter.BeamReach.forSpatium(6).endpointPad == PDFImporter.beamEndpointPad)
            #expect(abs(PDFImporter.BeamReach.forSpatium(3.3).endpointPad - 0.99) < 0.001)
        }
    }
#endif
