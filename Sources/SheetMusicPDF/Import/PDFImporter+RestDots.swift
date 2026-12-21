#if canImport(CoreGraphics)
    import CoreGraphics
#endif
import Foundation
import SheetMusicCore

extension PDFImporter {
    /// How far right of a rest glyph's origin its augmentation dot sits, in staff spaces.
    static let restDotAcross: ClosedRange<CGFloat> = 1.0 ... 2.25
    /// How far above a rest glyph's origin its augmentation dot sits, in staff spaces.
    static let restDotAbove: ClosedRange<CGFloat> = 0.0 ... 1.0

    /// A rest's duration with the augmentation dots drawn after it.
    ///
    /// Rests used to keep the bare value of their glyph: only notes looked for dots. A dotted rest then left its voice
    /// a dot short, and the metric repair filled the bar by lengthening a neighbor instead — the 16th hi-hat after
    /// every dotted-eighth rest of `愛なんだ(改)` read as an eighth, 72 bars long. val+test hold 642 visible dotted
    /// rests over 54 songs.
    ///
    /// Measured over eight of those songs (338 dotted rests in their truth), vector and raster alike: every dot no
    /// notehead's own-dot window covers sits 1.25–2.0 staff spaces right of the rest's origin and 0.25–0.5 above it,
    /// and there are exactly 338 of them in vector. The windows here leave a margin around that. A dot a notehead's
    /// window also covers stays the note's (five such, all 1.75 spaces across).
    static func restDuration(
        _ duration: NoteDuration, rest: ClassifiedGlyph, glyphs: [ClassifiedGlyph], spatium: CGFloat,
    ) -> NoteDuration {
        guard spatium > 0 else { return duration }
        let dots = glyphs.count { dot in
            guard case .augmentationDot = dot.semantic else { return false }
            let across = (dot.geometry.origin.x - rest.geometry.origin.x) / spatium
            let above = (dot.geometry.origin.y - rest.geometry.origin.y) / spatium
            return restDotAcross.contains(across) && restDotAbove.contains(above)
                && !glyphs.contains { isNotehead($0.semantic) && dotWindowCovers(dot, head: $0) }
        }
        return dots > 0 ? duration.dotted(dots) : duration
    }

    /// Does `dot` sit where `head`'s own augmentation dot would: right of it by more than half its advance and less
    /// than `dotOwnerMaxAdvances`, within 4pt up or down? See `applyDots` for the measurements behind each bound.
    static func dotWindowCovers(_ dot: ClassifiedGlyph, head: ClassifiedGlyph) -> Bool {
        let advance = head.geometry.advance
        let minDX = advance > 0 ? advance * 0.5 : 0
        let maxDX = advance > 0 ? advance * dotOwnerMaxAdvances : 12
        let dx = dot.geometry.origin.x - head.geometry.origin.x
        return dx > minDX && dx < maxDX && abs(dot.geometry.origin.y - head.geometry.origin.y) < 4
    }
}
