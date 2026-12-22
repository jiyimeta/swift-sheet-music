#if canImport(CoreGraphics)
    import CoreGraphics
#endif
import Foundation
import SheetMusicCore

// TIME-SIGNATURE READING for the score-state walk
// (PDFImporter+ScoreState). Split out of that file to keep each under the
// SwiftLint length cap, mirroring PDFImporter+KeyReader.

extension PDFImporter {
    /// The LEADING time signature of a measure, or nil when it declares
    /// none. Scans left-to-right and stops at the first CONTENT glyph — a
    /// signature past it is the courtesy announcing the NEXT measure's
    /// change, not this measure's own (see `isLeadingRegionTerminator`).
    ///
    /// Digits off the staff (`isOffStaffDigit`) are not read; an empty `staffYLines` keeps every digit.
    ///
    /// A lone digit gives way to `systemTime`, the signature the system's other staves read at this measure
    /// (`systemTimeConsensus`): a lone digit is half a signature whose other half the detector missed, and its
    /// `n/4` fallback re-metered the staff. Raster `丸の内サディスティック`: staff 1 kept only the 4 of a 6/4,
    /// read 4/4, and reconciliation cut the first note of 58 bars to fit.
    static func readTime(
        from glyphs: [ClassifiedGlyph], staffYLines: [CGFloat] = [], systemTime: TimeSignature? = nil,
    ) -> TimeSignature? {
        guard let read = readTimeDetail(from: glyphs, staffYLines: staffYLines) else { return nil }
        if read.isLoneDigit, let systemTime { return systemTime }
        return read.signature
    }

    /// A measure's own leading signature, and whether it came from a lone digit (`parseStackedDigits`' fallback).
    struct TimeRead {
        var signature: TimeSignature
        var isLoneDigit = false
    }

    static func readTimeDetail(from glyphs: [ClassifiedGlyph], staffYLines: [CGFloat] = []) -> TimeRead? {
        let glyphs = glyphs.filter { !isOffStaffDigit($0, staffYLines: staffYLines) }
        for glyph in glyphs {
            if isLeadingRegionTerminator(glyph.semantic) { return nil }
            switch glyph.semantic {
            // The page drew a symbol, so the meter it stands for is the one to report — and the symbol
            // itself is kept, so re-engraving the imported score draws the C the page had rather than a 4
            // over a 4.
            case .timeSignatureCommon:
                return TimeRead(signature: TimeSignature(numerator: 4, denominator: 4, symbol: .common))
            case .timeSignatureCutTime:
                return TimeRead(signature: TimeSignature(numerator: 2, denominator: 2, symbol: .cutCommon))
            case .timeSignatureDigit:
                return parseStackedDigits(from: glyphs)
            default: continue
            }
        }
        return nil
    }

    /// Per measure index of one system, the signature its staves read from more than a lone digit, when one
    /// reading has more staves than any other. A system's staves share their meter; the staves that read it whole
    /// outvote a detector miss on one of them.
    static func systemTimeConsensus(_ staves: [ImportStaff]) -> [Int: TimeSignature] {
        var votes: [Int: [[Int]: (signature: TimeSignature, count: Int)]] = [:]
        for staff in staves {
            for (index, measure) in staff.measures.enumerated() {
                let sorted = measure.glyphs.sorted { $0.geometry.origin.x < $1.geometry.origin.x }
                guard let read = readTimeDetail(from: sorted, staffYLines: measure.staffYLines),
                      !read.isLoneDigit
                else { continue }
                let key = [read.signature.numerator, read.signature.denominator]
                votes[index, default: [:]][key, default: (read.signature, 0)].count += 1
            }
        }
        return votes.compactMapValues { readings in
            let ranked = readings.values.sorted { $0.count > $1.count }
            guard let first = ranked.first, ranked.count == 1 || first.count > ranked[1].count else { return nil }
            return first.signature
        }
    }

    /// Group digit glyphs by x-cluster (within 3pt). Within a cluster
    /// the higher-y glyph is the numerator and the lower-y glyph is
    /// the denominator. Side-by-side digits (two distinct x-clusters)
    /// are read as `num / denom`.
    ///
    /// Takes the LEFTMOST cluster pair, so a measure carrying both its own
    /// leading signature and a trailing courtesy still reads the leading one.
    private static func parseStackedDigits(
        from glyphs: [ClassifiedGlyph],
    ) -> TimeRead? {
        let digits = collectDigits(from: glyphs)
        guard !digits.isEmpty else { return nil }
        let clusters = clusterDigitsByX(digits)
        let firstCluster = clusters[0]
        if firstCluster.count >= 2 {
            let sortedByY = firstCluster.sorted { $0.y > $1.y }
            return TimeRead(signature: TimeSignature(
                numerator: sortedByY[0].n,
                denominator: sortedByY[1].n,
            ))
        }
        if clusters.count >= 2 {
            return TimeRead(signature: TimeSignature(
                numerator: firstCluster[0].n,
                denominator: clusters[1][0].n,
            ))
        }
        return TimeRead(signature: TimeSignature(numerator: firstCluster[0].n, denominator: 4), isLoneDigit: true)
    }

    private struct DigitGlyph {
        var x: CGFloat
        var y: CGFloat
        var n: Int
    }

    private static func collectDigits(
        from glyphs: [ClassifiedGlyph],
    ) -> [DigitGlyph] {
        glyphs.compactMap { g in
            if case let .timeSignatureDigit(n) = g.semantic {
                return DigitGlyph(x: g.geometry.origin.x, y: g.geometry.origin.y, n: n)
            }
            return nil
        }
    }

    /// How far past the outer staff line, in staff spaces, a time-signature digit's origin may sit.
    static let timeSignatureDigitReachInSpaces: CGFloat = 1

    /// True for a time-signature digit whose origin lies more than `timeSignatureDigitReachInSpaces` outside the
    /// staff. A signature's digits are engraved on the staff — their origins sit about 1 and 3 spaces above the
    /// bottom line, in the vector walk and the detector alike — while the detector also reads a MEASURE NUMBER
    /// above a system's first bar as a digit. Such a lone digit read as `n/4` (`parseStackedDigits`' fallback)
    /// re-metered the staff from there on, and reconciliation then stretched one note in every bar to fill the
    /// phantom 5/4. Measured on five raster songs: every one of the 9 phantom signatures was a single digit 6.5–7.7
    /// spaces above the bottom line, and every real one sat within 0.9–3.0. Raster `ランデブー`: 69 of the top
    /// staff's 122 measures differed from the vector read. The vector walk sees measure numbers as text, not digits.
    static func isOffStaffDigit(_ glyph: ClassifiedGlyph, staffYLines: [CGFloat]) -> Bool {
        guard case .timeSignatureDigit = glyph.semantic,
              staffYLines.count >= 2,
              let top = staffYLines.max(), let bottom = staffYLines.min(), top > bottom
        else { return false }
        let reach = (top - bottom) / CGFloat(staffYLines.count - 1) * timeSignatureDigitReachInSpaces
        let y = glyph.geometry.origin.y
        return y > top + reach || y < bottom - reach
    }

    private static func clusterDigitsByX(
        _ digits: [DigitGlyph],
    ) -> [[DigitGlyph]] {
        let sorted = digits.sorted { $0.x < $1.x }
        var clusters: [[DigitGlyph]] = []
        for digit in sorted {
            if let lastDigit = clusters.last?.last,
               abs(digit.x - lastDigit.x) < 3
            {
                clusters[clusters.count - 1].append(digit)
            } else {
                clusters.append([digit])
            }
        }
        return clusters
    }
}
