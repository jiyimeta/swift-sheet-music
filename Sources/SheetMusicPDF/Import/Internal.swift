#if canImport(CoreGraphics)
    import CoreGraphics
#endif
import Foundation
import SheetMusicCore

// Internal types shared across `PDFImporter+<Stage>` extensions. All
// declarations here are deliberately `internal` (default visibility) —
// only the `PDFImporter` façade and `PDFImportOptions` are public.

/// The front-end contract: everything `buildScore` needs to know about a
/// glyph's placement, independent of how the glyph was recognized.
///
/// A vector front-end fills this from the PDF text matrix; a raster (OMR)
/// front-end fills it from a detected component's bounding box. Hashable so
/// passes can key side tables by glyph identity.
struct GlyphGeometry: Hashable {
    /// Text origin in PDF page coordinates (origin = bottom-left).
    var origin: CGPoint
    /// Horizontal advance to the next glyph, in points. A raster front-end
    /// supplies the component's bounding-box width.
    var advance: CGFloat
    /// Effective page-space rendered size. Separates a grace / cue notehead
    /// (~70%) from a full one. A raster front-end supplies bounding-box height
    /// relative to staff spacing.
    var renderedSize: CGFloat = 0
    var pageIndex: Int
    /// VECTOR-ONLY. The PDF text-space font size. Read solely by the
    /// `staff5Lines` path in `PDFImporter+StaffLines.swift` (MuseScore drawing
    /// a whole staff as one glyph). A raster front-end detects staff lines
    /// directly, never reaches that path, and may leave this 0.
    var fontSize: CGFloat = 0
}

/// One straight or rectangular path segment captured from m/l/re
/// content-stream operators. Used by staff-line and barline detection.
///
/// `.beam` is a filled near-horizontal parallelogram captured from a
/// `m l l l (h) f` quad — MuseScore renders each beam line that way.
/// Its `rect` is the page-space bounding box (so x-extent spans the
/// stems it connects and y-extent straddles the stem ends). The rhythm
/// pass counts overlapping `.beam` segments per stem to derive
/// eighth / sixteenth / thirty-second durations.
struct PathSegment: Equatable {
    enum Kind { case horizontal, vertical, rectangle, beam }
    var kind: Kind
    var rect: CGRect // collapsed bounding box; horizontal/vertical degenerate rects are 1-D
    var lineWidth: CGFloat
    var pageIndex: Int
    /// Sloped-beam geometry, set only on `.beam` segments. The axis-aligned
    /// `rect` inflates a sloped beam's height to ~7pt (the slope spans the
    /// x-range), which mis-associates interior / neighbour-staff stems; the
    /// quad keeps the true ~2pt-thick parallelogram so membership can be
    /// tested against the interpolated top / bottom edge at a stem's own x.
    var quad: BeamQuad?
    /// True when this segment was recovered from PIXELS rather than read
    /// from a PDF content stream.
    ///
    /// The distinction is not cosmetic — it says whether the seam's
    /// disjoint-ink assumption holds. A vector PDF strokes barlines and
    /// stems as paths and draws clefs, accidentals and time signatures as
    /// GLYPHS, so `paths` and `glyphs` never describe the same ink, and a
    /// consumer may treat any vertical as a stroke the engraver drew as a
    /// stroke. A raster front-end sees only ink: an accidental's vertical
    /// stroke arrives as a `.vertical` indistinguishable, by geometry
    /// alone, from a note stem.
    ///
    /// Consumers that need the stricter reading gate on this flag, so the
    /// vector path — where it is always false — keeps its behavior
    /// exactly. See `PDFImporter.isStem` and `PDFImporter.beamMemberSpan`.
    /// Every raster constructor sets it — verticals, beams and staff lines
    /// alike — so a consumer can rely on it regardless of `kind`.
    var detectedFromRaster = false
}

/// One beam line captured as a thin sloped parallelogram, preserving its
/// slope so the rhythm pass can test stem membership against the
/// interpolated beam edge at the stem's own x (rather than the inflated
/// axis-aligned bounding box). `topY(x)` / `botY(x)` give the upper /
/// lower edge y at any x; thickness is ~2pt for a single beam.
///
/// MuseScore draws each beam line as a filled 4-corner quad (`m l l l f`).
/// The four page-space corners are split into a top pair and a bottom pair;
/// each pair is fit to a line `y = m·x + b`. Page coordinates throughout.
struct BeamQuad: Equatable {
    var xRange: ClosedRange<CGFloat>
    var topSlope: CGFloat
    var topIntercept: CGFloat
    var botSlope: CGFloat
    var botIntercept: CGFloat
    var pageIndex: Int

    /// Upper-edge y at `x` (clamped to the beam's x-range so a stem just
    /// outside the drawn span still reads the nearest edge).
    func topY(at x: CGFloat) -> CGFloat {
        let xc = min(max(x, xRange.lowerBound), xRange.upperBound)
        return topSlope * xc + topIntercept
    }

    /// Lower-edge y at `x` (clamped as in `topY`).
    func botY(at x: CGFloat) -> CGFloat {
        let xc = min(max(x, xRange.lowerBound), xRange.upperBound)
        return botSlope * xc + botIntercept
    }
}

/// A filled curved subpath captured from `c`/`v`/`y` Bezier operators —
/// the candidate geometry for a tie or slur. `bbox` is the page-space
/// bounding box; `leftPoint` / `rightPoint` are the extreme on-path
/// vertices (a tie's two notehead anchors). Ties are short, flat arcs
/// joining two SAME-pitch noteheads at adjacent x; slurs are longer or
/// join different pitches. The tie decoder filters on those criteria.
struct CurveArc: Equatable {
    var bbox: CGRect
    var leftPoint: CGPoint
    var rightPoint: CGPoint
    var pageIndex: Int
}

/// Semantic interpretation of a glyph (PDFImporter+SMuFL).
/// `NoteDuration` and `UInt32` are `Equatable`, so synthesized
/// conformance carries through here.
enum SMuFLSemantic: Equatable, Hashable {
    /// SMuFL `brace` U+E000 — the curly brace engraved at the left margin of
    /// every system for a grand-staff instrument. The decisive, font-
    /// independent grand-staff coupling signal (see PDFImporter+Coupling).
    case brace
    case noteheadBlack, noteheadHalf, noteheadWhole, noteheadDoubleWhole
    /// X-noteheads (U+E0A9 black / U+E0A8 half / U+E0A7 whole). Drawn on
    /// drum staves for cymbals / hi-hat. Treated as noteheads everywhere
    /// (clustering, rhythm, pitch) so percussion notes survive as notes.
    case noteheadXBlack, noteheadXHalf, noteheadXWhole
    case stem, flag8thUp, flag8thDown, flag16thUp, flag16thDown,
         flag32ndUp, flag32ndDown, flag64thUp, flag64thDown
    case augmentationDot
    case rest(NoteDuration)
    case clefG, clefF, clefC, clefPercussion
    case clefG8vb // U+E052 gClef8vb — treble clef sounding an octave lower
    /// Octave-transposed clefs (U+E051/E053/E054 g-family,
    /// U+E063/E064/E065/E066 f-family). 8va/8vb = ±1 octave,
    /// 15ma/15mb = ±2 octaves relative to the plain G / F clef.
    case clefG8va, clefG15ma, clefG15mb
    case clefF8va, clefF8vb, clefF15ma, clefF15mb
    case accidentalSharp, accidentalFlat, accidentalNatural,
         accidentalDoubleSharp, accidentalDoubleFlat
    case timeSignatureDigit(Int) // 0-9
    case timeSignatureCommon, timeSignatureCutTime
    case staff5Lines // U+E003 (when MuseScore renders the staff as one glyph)
    case repeatBarlineDots
    case segno, coda, dalSegno, daCapo, fine, toCoda
    case fermata // out of scope but classified so it can be ignored cleanly
    case dynamic, articulation, ornament // out of scope buckets
    /// SMuFL `repeat1Bar` U+E500: the bar repeats the one before it.
    case measureRepeat
    /// A tuplet's number. The vector walk never yields it (MuseScore draws the number as TEXT, which
    /// `detectTupletMarks` reads from the text stream); the detector does, and the raster front-end hands it on as
    /// a `TextGlyph` so the same tuplet code reads both.
    case tupletDigit(Int)
    case unknown(UInt32) // emits info-diagnostic
}

/// A glyph with its semantic. Stage [3] output — the unit every front-end
/// produces and the whole decode pipeline consumes.
///
/// `tier` records which classification tier decided a VECTOR glyph's semantic, for the import report only; a
/// detector glyph carries `nil`. It is left out of `==` and `hash(into:)` on purpose: glyphs are compared and
/// collected into sets, and a field that only the report reads must not change which glyphs are equal.
struct ClassifiedGlyph: Hashable {
    var geometry: GlyphGeometry
    var semantic: SMuFLSemantic
    var tier: PDFGlyphTier?

    init(geometry: GlyphGeometry, semantic: SMuFLSemantic, tier: PDFGlyphTier? = nil) {
        self.geometry = geometry
        self.semantic = semantic
        self.tier = tier
    }

    static func == (lhs: Self, rhs: Self) -> Bool {
        lhs.geometry == rhs.geometry && lhs.semantic == rhs.semantic
    }

    func hash(into hasher: inout Hasher) {
        hasher.combine(geometry)
        hasher.combine(semantic)
    }
}

/// The tier of the glyph-classification cascade that decided a vector glyph's semantic. A result of `.unknown`
/// is `.unclassified` whichever tier ran last.
enum PDFGlyphTier {
    case smuflCodepoint, glyphName, outlineShape, unclassified
}

/// A non-music-glyph text run (lyrics, tempo text, title, …).
/// Captured as ordinary Unicode by the content-stream walker.
struct TextGlyph {
    var text: String
    var fontName: String
    /// The RAW `Tf` operand, in TEXT space — the CTM has NOT been applied.
    /// Two scores at the same physical size can carry wildly different
    /// values (ギブス draws its digits at `Tf` 40 under a 0.2 CTM;
    /// ロビンソン at `Tf` 89 under a 0.06 one), so this is NOT comparable
    /// across scores and NOT a page-space length. Use `renderedSize` for
    /// anything geometric. Kept as-is because the lyric row/run grouping in
    /// PDFImporter+Lyrics and +Text is calibrated against these raw values.
    var fontSize: CGFloat
    /// Page-space em size — `fontSize` with the text-matrix × CTM scale
    /// applied, the same quantity `GlyphGeometry.renderedSize` carries for
    /// music glyphs. This is the one font metric here that is directly
    /// comparable to page coordinates.
    var renderedSize: CGFloat = 0
    var origin: CGPoint
    /// NEVER POPULATED. The only construction site
    /// (`PDFImporter+ContentStream+TextShow.swift`, `emitTextGlyph`) hardcodes
    /// `.zero`, and nothing assigns it afterwards, so every reader silently
    /// gets an empty rect at the page origin. Do not build on it. Existing
    /// readers that are degraded by this and awaiting the fix:
    /// `PDFImporter+Structure.swift` lines 118, 178, 274 and 286
    /// (rehearsal-mark / volta detection). Deferred deliberately — turning it
    /// on changes those detectors' output and needs its own corpus gate.
    var bbox: CGRect
    var pageIndex: Int
    /// A tuplet number the raster detector found (`RasterFrontEnd.splittingTupletDigits`), not text a PDF carries.
    /// The importer hands these to the tuplet reader only: a raster page has no OCR, so one is never a lyric
    /// syllable, a title or a tempo marking.
    var detectedFromRaster = false
}

/// Output of stage [4]. One staff (5-line band) on a page.
struct Staff {
    var pageIndex: Int
    var yLines: [CGFloat] // five y-coordinates (top → bottom or bottom → top, fixed by detector)
    var xRange: ClosedRange<CGFloat>
    /// Vertical path segments inside `xRange` whose y-extent covers
    /// the full staff height. These become barline candidates.
    var barlineCandidates: [PathSegment]
    /// How many of `yLines` the page draws: 5, or 1 for a one-line percussion staff, whose `yLines` are the five a
    /// staff centred on its line would have (`appendOneLineStaves`).
    var drawnLineCount = 5
}

/// Output of stage [5]. The page → system → part → staff → measure tree.
struct ImportSystem {
    var pageIndex: Int
    var yRange: ClosedRange<CGFloat>
    var parts: [ImportPart]
}

struct ImportPart {
    var staves: [ImportStaff]
}

struct ImportStaff {
    var staff: Staff
    var measures: [ImportMeasure]
}

struct ImportMeasure {
    /// Page-coordinate x range of this measure cell, used for x→time
    /// conversion in the voicing pass.
    var xRange: ClosedRange<CGFloat>
    var glyphs: [ClassifiedGlyph] // glyphs whose origin falls in xRange
    var leadingBarline: PathSegment? // path on the left edge
    var trailingBarline: PathSegment? // path on the right edge
    /// Five staff-line y-coordinates (ascending) for the staff this
    /// measure belongs to. Used by the pitch decoder to map notehead
    /// y → diatonic step. Empty when constructed by callers that
    /// don't need pitch information (e.g. ScoreState tests).
    var staffYLines: [CGFloat] = []
    /// The staff's `Staff.drawnLineCount`.
    var staffDrawnLineCount = 5
}

/// Stage [5b] output — score-state events, in x-order, per staff.
enum ScoreStateEvent {
    case clefChange(Clef, atMeasureIndex: Int)
    case timeSignature(TimeSignature, atMeasureIndex: Int)
    case keySignature(KeySignature, atMeasureIndex: Int)
    case tempo(Tempo, atMeasureIndex: Int)
}

// MARK: - Stage [6] rhythm decoding

/// Stem direction inferred from the relative y of the stem's far end
/// against the lead notehead. Local to the PDF importer; the public
/// score model has no equivalent flag (stems are auto-laid in
/// engraving, not stored on chords).
enum StemDirection: Equatable { case up, down }

/// Stage [6] output — one chord (or rest) decoded from a measure's
/// glyph cluster. `chord.notes.isEmpty` ⇔ this element is a rest;
/// the rest of the codebase uses the same "empty-notes Chord = rest"
/// convention (see `VoiceElement`).
struct RhythmElement {
    var chord: Chord
    var x: CGFloat
    var y: CGFloat
    var stemDirection: StemDirection?
    var beamGroup: Int?
    /// Whether this chord's note value was decoded from a WEAK geometric
    /// signal: a group-size-1 note read via a flag glyph, or a stem whose
    /// beam level came from interior inheritance rather than a direct
    /// beam-spanning count. Such notes are the preferred candidates for the
    /// metric-sum reconciliation pass (PDFImporter+RhythmReconcile), which
    /// repairs a voice whose durations don't sum to the bar length by
    /// changing exactly one low-confidence note. High-confidence beamed
    /// notes are left untouched. Defaults to `false` (rests, whole / half
    /// notes, and directly-beamed black noteheads).
    var lowConfidenceDuration = false

    /// Whether this chord's lead notehead is FILLED (black / X-black). A
    /// filled notehead is drawn for a quarter or shorter (quarter, eighth,
    /// 16th, … — optionally dotted, max a double-dotted quarter = 7/16); a
    /// half / whole / breve has a HOLLOW head. The metric-sum reconciliation
    /// pass (PDFImporter+RhythmReconcile) uses this to refuse to inflate a
    /// filled note to a half-or-longer value — geometrically impossible, so
    /// such a "repair" only ever papers over a voice-assignment error on a
    /// drum staff (the 地球儀 kick q→h over-inflation). Defaults to `true`
    /// (the common black notehead / irrelevant for rests, which are never
    /// re-valued); set from the lead glyph in `assembleChord`.
    var noteheadIsFilled = true

    /// Whether this element's duration was set from an engraved tuplet
    /// mark (`PDFImporter+TupletApply`). Such a value comes from direct
    /// evidence — the number and its bracket or beam — so the metric-sum
    /// reconciliation pass must treat it as a fixed point and never pick it
    /// as its single-note repair target. Without this, reconciliation
    /// "repairs" a freshly-scaled 1/6 straight back out again.
    ///
    /// The ratio itself is carried alongside so voice assembly can emit a real `Tuplet`. Without it the scaled
    /// `.fraction` duration is the ONLY trace a tuplet was recognized, and the MSCX encoder — which un-scales a
    /// member through its enclosing `Tuplet` — has nothing to un-scale through: it falls back to
    /// `<durationType>measure</durationType>`, which the Chord decoder rejects, so the exported file cannot be
    /// reopened. Anything that scales a duration MUST record the ratio here.
    var tupletRatio: (normal: Int, actual: Int)?

    var inTuplet: Bool {
        tupletRatio != nil
    }

    /// Part of the bar that this element's voice leaves unwritten just before it. MuseScore lets a second voice
    /// drop its rests, and the voice then resumes after a stretch no glyph covers. The metric-sum reconciliation sets
    /// it (`hiddenGap`), and `assignVoices` writes it as a `.locationShift` ahead of the element.
    var hiddenGapBefore: Fraction?

    /// Per-note rects (PDF page coords, y-up), aligned 1:1 with
    /// `chord.notes` in deduped survivor order. Populated only on the
    /// geometry-capture path (`parseWithGeometry`); empty for rests and on
    /// the plain `parse` path. Purely additive — no value-path code reads
    /// this, so it cannot affect pitch/duration parity.
    var noteRects: [PDFElementRect] = []
    /// Chord union (or rest glyph) rect — the onset column for this element.
    /// `nil` on the plain `parse` path.
    var onsetRect: PDFElementRect?

    var isRest: Bool {
        chord.notes.isEmpty
    }
}
