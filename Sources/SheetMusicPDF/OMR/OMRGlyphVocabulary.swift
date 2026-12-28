import Foundation
import SheetMusicCore

/// Stable string names for `SMuFLSemantic` cases — the label-format
/// class vocabulary (spec §7.1). The DETECTOR vocabulary is the
/// concrete classes below (64, then 84 from 2026-12); `stem` / `staff5Lines` / `unknownXXXX` are
/// also representable but excluded from the detector vocabulary.
///
/// `className(for:)` is TOTAL: every `SMuFLSemantic` value maps to a
/// name. `semantic(forClassName:)` round-trips every name that
/// `className(for:)` can produce, with exactly one deliberate
/// exception: `restOther`, the shared fallback for `.rest(.fraction)`
/// and `.rest(.measure)`. That name discards the duration's
/// parameters, so the reverse direction cannot reconstruct which rest
/// it was and `semantic(forClassName: "restOther")` returns `nil` on
/// purpose — do not turn this into a fabricated duration. Gate P0-G1
/// (Task 6) needs the oracle replay to compare `Score` values
/// exactly; a silent wrong-but-plausible duration would corrupt that
/// gate, while `nil` fails loudly as intended.
///
/// ORDER IS FROZEN: `Training/generate/vocabulary.py` mirrors this
/// list 1:1 and COCO category ids are positions in it. Append-only.
///
/// Two rows are marked `// UNREACHABLE`, and the marker is load-
/// bearing — `Training/tests/test_vocabulary.py` parses it and
/// asserts it against `vocabulary.UNREACHABLE`. `fine` and `toCoda`
/// have no SMuFL glyph at all (the specification has only `coda`
/// U+E048 and `codaSquare` U+E049); MuseScore engraves both markers
/// as WORDS, so they arrive in the text stream, and `TextGlyph`
/// carries no ink box by design. Nothing can ever emit a detector
/// box for them. They stay in the list because it is append-only,
/// and gate P3c-G3 subtracts them from its denominator rather than
/// reporting a shortfall no run can ever fix. `PDFImporter+Structure`
/// does recover both markers — from that text stream — so the
/// score-level path has them and only the seam-level path cannot.
///
/// --- Task 3 additions below, not part of the original comment above ---
///
/// This type is the Task 3 home for that table (moved from
/// `Tests/SheetMusicTests/Helpers/OMRLabelClassNames.swift`).
/// `className(for:)` itself stays in that Tests file, reaching this
/// table via `@testable import SheetMusicPDF`.
///
/// FROZEN. `classes` in an exported `model.json` must equal `trainable`
/// in order — a model whose class 7 means something other than
/// this table's class 7 builds a plausible-looking score out of the wrong
/// symbols, with no crash and no diagnostic. `OMRModelManifest.checkVocabulary`
/// is the gate; this is the reference it checks against. A model from before
/// the last append carries a PREFIX of `trainable`, and is accepted.
///
/// Since 2026-12 the table is no longer one row per semantic: the SPLIT rows
/// (`splitClassByCodepoint`) share a semantic with an older row, so
/// class → semantic is many-to-one, and semantic → class names the OLDER row.
enum OMRGlyphVocabulary {
    /// (className, semantic) — one row per detector class.
    static let detectorTable: [(className: String, semantic: SMuFLSemantic)] = [
        ("brace", .brace),
        ("noteheadDoubleWhole", .noteheadDoubleWhole),
        ("noteheadWhole", .noteheadWhole),
        ("noteheadHalf", .noteheadHalf),
        ("noteheadBlack", .noteheadBlack),
        ("noteheadXWhole", .noteheadXWhole),
        ("noteheadXHalf", .noteheadXHalf),
        ("noteheadXBlack", .noteheadXBlack),
        ("flag8thUp", .flag8thUp),
        ("flag8thDown", .flag8thDown),
        ("flag16thUp", .flag16thUp),
        ("flag16thDown", .flag16thDown),
        ("flag32ndUp", .flag32ndUp),
        ("flag32ndDown", .flag32ndDown),
        ("flag64thUp", .flag64thUp),
        ("flag64thDown", .flag64thDown),
        ("augmentationDot", .augmentationDot),
        ("restWhole", .rest(.whole)),
        ("restHalf", .rest(.half)),
        ("restQuarter", .rest(.quarter)),
        ("rest8th", .rest(.eighth)),
        ("rest16th", .rest(.sixteenth)),
        ("rest32nd", .rest(.thirtySecond)),
        ("rest64th", .rest(.sixtyFourth)),
        ("clefG", .clefG),
        ("clefG8va", .clefG8va),
        ("clefG8vb", .clefG8vb),
        ("clefG15ma", .clefG15ma),
        ("clefG15mb", .clefG15mb),
        ("clefF", .clefF),
        ("clefF8va", .clefF8va),
        ("clefF8vb", .clefF8vb),
        ("clefF15ma", .clefF15ma),
        ("clefF15mb", .clefF15mb),
        ("clefC", .clefC),
        ("clefPercussion", .clefPercussion),
        ("accidentalSharp", .accidentalSharp),
        ("accidentalFlat", .accidentalFlat),
        ("accidentalNatural", .accidentalNatural),
        ("accidentalDoubleSharp", .accidentalDoubleSharp),
        ("accidentalDoubleFlat", .accidentalDoubleFlat),
        ("timeSig0", .timeSignatureDigit(0)),
        ("timeSig1", .timeSignatureDigit(1)),
        ("timeSig2", .timeSignatureDigit(2)),
        ("timeSig3", .timeSignatureDigit(3)),
        ("timeSig4", .timeSignatureDigit(4)),
        ("timeSig5", .timeSignatureDigit(5)),
        ("timeSig6", .timeSignatureDigit(6)),
        ("timeSig7", .timeSignatureDigit(7)),
        ("timeSig8", .timeSignatureDigit(8)),
        ("timeSig9", .timeSignatureDigit(9)),
        ("timeSigCommon", .timeSignatureCommon),
        ("timeSigCutTime", .timeSignatureCutTime),
        ("repeatBarlineDots", .repeatBarlineDots),
        ("segno", .segno),
        ("coda", .coda),
        ("dalSegno", .dalSegno),
        ("daCapo", .daCapo),
        ("fine", .fine), // UNREACHABLE: no SMuFL glyph, drawn as text
        ("toCoda", .toCoda), // UNREACHABLE: no SMuFL glyph, drawn as text
        ("fermata", .fermata),
        ("dynamic", .dynamic),
        ("articulation", .articulation),
        ("ornament", .ornament),
        // --- Appended 2026-12 (docs/omr-classes-2026-12.md). ---
        // Tempo-mark notes keep the semantic the vector walk gives them, so a raster reading ignores them exactly as
        // a vector one does; the classes exist so the detector stops calling them noteheads.
        ("metNoteQuarterUp", .unknown(0xECA5)),
        ("metNoteHalfUp", .unknown(0xECA3)),
        ("metNote8thUp", .unknown(0xECA7)),
        ("metAugmentationDot", .unknown(0xECB7)),
        ("tuplet3", .tupletDigit(3)),
        ("tuplet5", .tupletDigit(5)),
        ("tuplet6", .tupletDigit(6)),
        ("repeat1Bar", .measureRepeat),
        // SPLIT classes: each shares a coarse semantic with an older row, so a reading treats it as that row does;
        // the label exporter names them by codepoint (`splitClassByCodepoint`).
        ("noteheadDiamondBlack", .noteheadBlack),
        ("noteheadTriangleDownBlack", .noteheadBlack),
        ("noteheadCircleX", .noteheadXBlack),
        ("dynamicPiano", .dynamic),
        ("dynamicMezzo", .dynamic),
        ("dynamicForte", .dynamic),
        ("dynamicSforzando", .dynamic),
        ("dynamicZ", .dynamic),
        ("articStaccato", .articulation),
        ("articTenuto", .articulation),
        ("articAccent", .articulation),
        ("articTenutoStaccato", .articulation),
    ]

    /// The SPLIT classes' codepoints: a glyph drawn with one of these is labeled with this class, not with the class
    /// its semantic names (`dynamic`, `articulation`, `noteheadBlack`, …). Above and below forms are one class. Every
    /// other glyph of those semantics keeps the older class.
    static let splitClassByCodepoint: [UInt32: String] = [
        0xE0DB: "noteheadDiamondBlack",
        0xE0C7: "noteheadTriangleDownBlack",
        0xE0B3: "noteheadCircleX",
        0xE520: "dynamicPiano",
        0xE521: "dynamicMezzo",
        0xE522: "dynamicForte",
        0xE524: "dynamicSforzando",
        0xE525: "dynamicZ",
        0xE4A2: "articStaccato", 0xE4A3: "articStaccato",
        0xE4A4: "articTenuto", 0xE4A5: "articTenuto",
        0xE4A0: "articAccent", 0xE4A1: "articAccent",
        0xE4B2: "articTenutoStaccato", 0xE4B3: "articTenutoStaccato",
    ]

    static let detectorVocabulary: [String] = detectorTable.map(\.className)

    private static let semanticByName: [String: SMuFLSemantic] =
        Dictionary(uniqueKeysWithValues: detectorTable.map { ($0.className, $0.semantic) })

    /// The trainable classes (62, then 82 from 2026-12), in frozen table order. The model's
    /// class index IS this array's index. A model trained before classes were appended carries a prefix of this
    /// list, which `OMRModelManifest` accepts: decode indexes the model's own `classes`.
    ///
    /// (Task 3 note, not in the original comment): concretely this is
    /// `detectorVocabulary` minus the two UNREACHABLE rows (`fine`,
    /// `toCoda`) and the reserved/non-detector names (`stem`,
    /// `staff5Lines`, `restOther`, `unknown*`), none of which appear in
    /// `detectorVocabulary` to begin with.
    static let trainable: [String] = [
        "brace",
        "noteheadDoubleWhole",
        "noteheadWhole",
        "noteheadHalf",
        "noteheadBlack",
        "noteheadXWhole",
        "noteheadXHalf",
        "noteheadXBlack",
        "flag8thUp",
        "flag8thDown",
        "flag16thUp",
        "flag16thDown",
        "flag32ndUp",
        "flag32ndDown",
        "flag64thUp",
        "flag64thDown",
        "augmentationDot",
        "restWhole",
        "restHalf",
        "restQuarter",
        "rest8th",
        "rest16th",
        "rest32nd",
        "rest64th",
        "clefG",
        "clefG8va",
        "clefG8vb",
        "clefG15ma",
        "clefG15mb",
        "clefF",
        "clefF8va",
        "clefF8vb",
        "clefF15ma",
        "clefF15mb",
        "clefC",
        "clefPercussion",
        "accidentalSharp",
        "accidentalFlat",
        "accidentalNatural",
        "accidentalDoubleSharp",
        "accidentalDoubleFlat",
        "timeSig0",
        "timeSig1",
        "timeSig2",
        "timeSig3",
        "timeSig4",
        "timeSig5",
        "timeSig6",
        "timeSig7",
        "timeSig8",
        "timeSig9",
        "timeSigCommon",
        "timeSigCutTime",
        "repeatBarlineDots",
        "segno",
        "coda",
        "dalSegno",
        "daCapo",
        "fermata",
        "dynamic",
        "articulation",
        "ornament",
        "metNoteQuarterUp",
        "metNoteHalfUp",
        "metNote8thUp",
        "metAugmentationDot",
        "tuplet3",
        "tuplet5",
        "tuplet6",
        "repeat1Bar",
        "noteheadDiamondBlack",
        "noteheadTriangleDownBlack",
        "noteheadCircleX",
        "dynamicPiano",
        "dynamicMezzo",
        "dynamicForte",
        "dynamicSforzando",
        "dynamicZ",
        "articStaccato",
        "articTenuto",
        "articAccent",
        "articTenutoStaccato",
    ]

    /// `"restOther"` deliberately returns `nil` — it has no unique inverse,
    /// see the type doc comment.
    static func semantic(forClassName name: String) -> SMuFLSemantic? {
        if let s = semanticByName[name] { return s }
        switch name {
        case "stem": return .stem
        case "staff5Lines": return .staff5Lines
        case "rest128th": return .rest(.oneTwentyEighth)
        case "rest256th": return .rest(.twoFiftySixth)
        default: break
        }
        if name.hasPrefix("unknown"), name.count > "unknown".count,
           let cp = UInt32(name.dropFirst("unknown".count), radix: 16)
        {
            return .unknown(cp)
        }
        return nil
    }
}
