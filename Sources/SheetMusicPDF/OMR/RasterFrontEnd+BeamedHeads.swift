#if canImport(CoreGraphics)
    import CoreGraphics
#endif
import Foundation

// Black noteheads the detector missed at the foot of a beamed stem. Split out of RasterFrontEnd.swift.

extension RasterFrontEnd {
    /// `glyphs` with a black notehead added at the foot of every beamed stem that has none: a stem of a stem's length
    /// with a beam at one end and nothing within `beamedHeadSearchInSpaces` of the other. A beam joins noteheads, so
    /// a stem the page draws to a beam always ends in one, and black, since a beamed note is an eighth or shorter.
    ///
    /// The detector misses whole runs of them in places: on `ラストソング` the second half of each triplet bar — stem-up
    /// heads in the lower half of the staff under a beam just above it — was absent at any score while the stems,
    /// the beams and both triplet numbers were found, 116 heads over 35 staff-measures, against one to three on
    /// each of seven other songs.
    static func addingBeamedHeads(_ glyphs: [ClassifiedGlyph], paths: [PathSegment], spacing: CGFloat)
        -> [ClassifiedGlyph]
    {
        guard spacing > 0 else { return glyphs }
        let heads = glyphs.filter { PDFImporter.isNotehead($0.semantic) }
        let size = median(heads.filter { $0.semantic == .noteheadBlack }.map(\.geometry.renderedSize))
        guard let size else { return glyphs }
        let beams = paths.filter { $0.kind == .beam }
        let accidentals = glyphs.filter { accidentalSemantics.contains($0.semantic) }
        // A sharp's or a natural's upright is a vertical of a stem's length, and inside a beamed group it can reach
        // the beam: on `Dirty Work駒祭` the sharp before a beamed group's third note put a note before it. Dropped
        // before the beams are counted, or a sharp's two uprights would vouch for each other.
        let stems = paths.filter { stem in
            stem.kind == .vertical && stem.detectedFromRaster
                && beamedStemLengthInSpaces.contains(stem.rect.height / spacing)
                && !accidentals.contains { covers($0, stem, spacing: spacing) }
        }
        let held = stems.map { beamedEnd($0, beams: beams, spacing: spacing) }
        let staffLines = paths.filter {
            $0.kind == .horizontal && $0.rect.width >= staffLineMinimumLengthInSpaces * spacing
        }
        var added: [ClassifiedGlyph] = []
        for (stem, end) in zip(stems, held) {
            // A beam joins two stems at least; one that only this vertical reaches is a slur, a bracket or a
            // hairpin the raster reader took for a beam.
            guard let end, held.filter({ $0 == end }).count >= 2 else { continue }
            let up = end.up
            let x = stem.rect.midX
            let foot = up ? stem.rect.minY : stem.rect.maxY
            // A head sits on the staff or on a ledger line or two beside it. The sides of a rehearsal mark's box
            // share its top edge like two stems a beam, and its foot is a few spaces above the staff: on
            // `My SunShine` one put two notes before the first of a measure.
            let onStaff = staffLines.contains { line in
                line.pageIndex == stem.pageIndex && line.rect.minX <= x && x <= line.rect.maxX
                    && abs(line.rect.midY - foot) <= ledgerReachInSpaces * spacing
            }
            guard onStaff else { continue }
            let reach = beamedHeadSearchInSpaces * spacing
            let found = (heads + added).contains { head in
                let o = head.geometry.origin
                return abs(o.y - foot) < reach && o.x - reach < x && x < o.x + head.geometry.advance + reach
            }
            guard !found else { continue }
            let advance = blackHeadAdvanceInSpaces * spacing
            added.append(ClassifiedGlyph(
                geometry: GlyphGeometry(
                    origin: CGPoint(x: up ? x - advance : x, y: foot - footAboveCentreInSpaces * spacing),
                    advance: advance, renderedSize: size, pageIndex: stem.pageIndex, fontSize: 0,
                ),
                semantic: .noteheadBlack,
            ))
        }
        return glyphs + added
    }

    /// The beam a stem holds and which way: at its top end (`up`) or its bottom end. Nil at neither, and at both — a
    /// barline crossed by a beam reaches past it at both ends.
    struct BeamedEnd: Equatable {
        var beam: Int
        var up: Bool
    }

    /// `stem`'s `BeamedEnd` among `beams`, each beam named by its index there.
    static func beamedEnd(_ stem: PathSegment, beams: [PathSegment], spacing: CGFloat) -> BeamedEnd? {
        let x = stem.rect.midX
        func touched(_ y: CGFloat) -> Int? {
            beams.indices.first { index in
                let beam = beams[index]
                return beam.pageIndex == stem.pageIndex && beam.rect.minX - 1 <= x && x <= beam.rect.maxX + 1
                    && abs(beam.rect.midY - y) < beamTouchInSpaces * spacing
            }
        }
        switch (touched(stem.rect.maxY), touched(stem.rect.minY)) {
        case let (top?, nil): return BeamedEnd(beam: top, up: true)
        case let (nil, bottom?): return BeamedEnd(beam: bottom, up: false)
        default: return nil
        }
    }

    /// Whether `stem` is one of `accidental`'s uprights: inside its width, give or take `accidentalReachInSpaces`, and
    /// level with it.
    static func covers(_ accidental: ClassifiedGlyph, _ stem: PathSegment, spacing: CGFloat) -> Bool {
        let o = accidental.geometry.origin
        let reach = accidentalReachInSpaces * spacing
        return o.x - reach <= stem.rect.midX && stem.rect.midX <= o.x + accidental.geometry.advance + reach
            && abs(o.y - stem.rect.midY) < accidentalHeightInSpaces * spacing
    }

    static let accidentalSemantics: [SMuFLSemantic] = [
        .accidentalSharp, .accidentalFlat, .accidentalNatural, .accidentalDoubleSharp, .accidentalDoubleFlat,
    ]

    static func median(_ values: [CGFloat]) -> CGFloat? {
        let sorted = values.sorted()
        return sorted.isEmpty ? nil : sorted[sorted.count / 2]
    }

    /// A beamed stem runs from about two staff spaces (a short stem under a sloped beam) to over four (a beam
    /// lifted over a ledger-line note); outside that, a vertical is a barline, a tick or a fragment.
    static let beamedStemLengthInSpaces: ClosedRange<CGFloat> = 2.2 ... 4.6
    /// How near a beam's centre line must come to a stem's end to be the beam that stem holds.
    static let beamTouchInSpaces: CGFloat = 0.8
    /// How far from a stem's foot a detected notehead may sit and still be that stem's: a head wide, a space high.
    static let beamedHeadSearchInSpaces: CGFloat = 1.0
    /// How far outside an accidental's advance its upright may be read: the raster fit of a stroke wanders by a
    /// fraction of a space.
    static let accidentalReachInSpaces: CGFloat = 0.3
    /// How far from an accidental's origin, which sits on its note's line or space, its upright's middle may be:
    /// a flat's stem rises about two spaces above it, a sharp's uprights about one and a half each way.
    static let accidentalHeightInSpaces: CGFloat = 2.5
    /// A horizontal at least this long is a staff line, not a ledger line, a beam fragment or a text rule.
    static let staffLineMinimumLengthInSpaces: CGFloat = 20
    /// How far from the nearest staff line a head may sit: above or below the first ledger line.
    static let ledgerReachInSpaces: CGFloat = 1.5
    /// Bravura's `noteheadBlack` advance.
    static let blackHeadAdvanceInSpaces: CGFloat = 1.18
    /// A stem meets its head a little off the head's centre; measured on raster pages as about a fifth of a space
    /// above it for stems both ways.
    static let footAboveCentreInSpaces: CGFloat = 0.2
}
