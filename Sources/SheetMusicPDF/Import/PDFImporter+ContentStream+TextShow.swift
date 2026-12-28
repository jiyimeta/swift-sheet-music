#if canImport(CoreGraphics)
    import CoreGraphics
#endif
import Foundation
import SheetMusicCore

// Text-show emission for the content-stream walker. Split out of the
// operator-callback file so neither exceeds the 400-line file cap. The
// `Tj` / `TJ` / `'` / `"` callbacks (in PDFImporter+ContentStream+Operators)
// call `emitShow`, which routes each decoded scalar to a music
// `ClassifiedGlyph` (SMuFL PUA) or a `TextGlyph` text run.

typealias TextShowState = PDFPageState
private typealias State = TextShowState

/// SMuFL Private Use Area range. A decoded scalar inside this range is
/// a music glyph (Leland / LelandText) → ClassifiedGlyph; otherwise it's
/// ordinary text → TextGlyph.
private let smuflPUARange: ClosedRange<UInt32> = 0xE000 ... 0xF8FF

/// Emit a show-string operand for a font with a usable ToUnicode CMap.
/// Iterate the operand in codes, map each through the CMap, and route the
/// decoded scalar(s): PUA scalars become a `ClassifiedGlyph` at the current
/// per-glyph origin; non-PUA scalars accumulate into a `TextGlyph` text run.
///
/// THE CODE WIDTH COMES FROM THE FONT'S `/Subtype`, never from the presence
/// of a CMap. A Type0 font shows 2-byte CIDs (Identity-H); every simple font
/// shows 1-byte character codes, and MuseScore 4 emits its music fonts both
/// ways — Leland as CID TrueType in one export and as Type 1C, WITH a
/// `/ToUnicode` CMap, in another. Deciding on CMap presence read the simple
/// font's codes in pairs, so every synthesized CID missed the CMap and a
/// whole score decoded to zero notes. A simple font's CMap is not discarded
/// here: it is exactly what maps Leland's codes to SMuFL PUA codepoints.
///
/// MuseScore positions each music glyph with its own `Tm`/`cm` (observed
/// in ギブス.pdf: one BT/ET block per glyph, `Td [0 0]`), so the
/// current-text-matrix origin is already the accurate per-glyph origin.
/// We still advance the text matrix per glyph so any back-to-back codes
/// in a single run land at successive positions.
func emitShow(_ bytes: [UInt8], state: TextShowState) {
    guard let cmap = state.activeCMap, !cmap.isEmpty else {
        #if canImport(CoreGraphics)
            if let classifier = state.activeClassifier, classifier.canClassifyWithoutCMap {
                emitShowSimpleFont(bytes, state: state, classifier: classifier)
                return
            }
        #endif
        emitText(decodeString(bytes, state: state), state: state)
        return
    }
    let length = bytes.count
    guard length > 0 else { return }
    let codeWidth = state.activeFontIsType0 ? 2 : 1

    var pending = PendingTextRun()
    var i = 0
    while i + codeWidth <= length {
        var cid: UInt32 = 0
        for byte in bytes[i ..< (i + codeWidth)] {
            cid = (cid << 8) | UInt32(byte)
        }
        i += codeWidth
        guard let scalars = cmap.scalars(cid: cid), let first = scalars.first
        else {
            // NEVER a silent drop: tallied per font and reported through
            // `PDFImportOptions.diagnostics` — see `UndecodedCodeTally`.
            state.recordUndecodedCode(cid)
            advanceTextMatrix(state: state, glyphCount: 1)
            continue
        }
        let (semantic, tier) = classifyCode(cid, codepoint: first.value, state: state)
        if isMusicGlyph(semantic: semantic, codepoint: first.value, state: state) {
            flushPendingRun(&pending, state: state)
            let origin = currentOrigin(state: state)
            let advance = glyphAdvance(state: state)
            state.glyphs.append(ClassifiedGlyph(
                geometry: GlyphGeometry(
                    origin: origin,
                    advance: advance,
                    renderedSize: renderedSize(state: state),
                    pageIndex: state.pageIndex,
                    fontSize: state.fontSize,
                ),
                semantic: semantic,
                tier: tier,
            ))
            advanceTextMatrix(state: state, glyphCount: 1)
        } else {
            // Capture the origin BEFORE this code's advance, so the run is
            // recorded where its ink starts rather than one advance past it.
            let start = currentOrigin(state: state)
            for s in scalars {
                pending.append(s, startingAt: start)
            }
            advanceTextMatrix(state: state, glyphCount: 1)
        }
    }
    // An odd trailing byte shouldn't happen for Identity-H, but a byte the
    // decode threw away is content leaving the pipeline whether or not the
    // producer was well formed — so it is tallied, not ignored. Same rule,
    // same reason, as the unmapped-code drop above.
    if i < length {
        state.recordTruncatedTrailingBytes(length - i, firstByte: UInt32(bytes[i]))
    }
    flushPendingRun(&pending, state: state)
}

/// Resolve one CMap-decoded code to a semantic.
///
/// Tier 1 (SMuFL PUA codepoint) answers every glyph in every MuseScore /
/// Dorico / Finale 27+ PDF. For a non-SMuFL-encoded producer (Finale
/// Maestro, Sibelius Opus, …) `activeClassifier` widens this with Tier 2
/// (glyph name) / Tier 4 (outline shape).
///
/// The two lower tiers' keys depend on the font's kind. A Type0 CID is NOT
/// a character code in a simple font's own encoding, so `/Differences`
/// (Tier 2's key space) must not be indexed with it, and the CID doubles as
/// Tier 4's glyph ID. A simple font's code IS that character code, and its
/// glyph ID has to be resolved through the font's own encoding exactly as
/// the CMap-less simple path does (`emitShowSimpleFont`).
private func classifyCode(
    _ code: UInt32, codepoint: UInt32, state: State,
) -> (semantic: SMuFLSemantic, tier: PDFGlyphTier) {
    #if canImport(CoreGraphics)
        let cascaded = state.activeClassifier.map { classifier in
            state.activeFontIsType0
                ? classifier.classifyTiered(
                    codepoint: codepoint, characterCode: nil,
                    glyphID: CGGlyph(truncatingIfNeeded: code),
                )
                : classifier.classifyTiered(
                    codepoint: codepoint, characterCode: code,
                    glyphID: classifier.resolveGlyphID(code: code),
                )
        } ?? unclassifiedOrCodepointTier(PDFImporter.smuflSemantic(codepoint: codepoint))
    #else
        let cascaded = unclassifiedOrCodepointTier(PDFImporter.smuflSemantic(codepoint: codepoint))
    #endif
    return optionalRangeFallback(cascaded, codepoint: codepoint, state: state)
}

/// Tier 1b — see `PDFImporter+SMuFLOptionalRange.swift`. Applied here, at
/// the one place both the CoreGraphics cascade and the Foundation-only
/// Android path converge, so a single site fixes both; the classifier
/// itself is CoreText-based and does not exist on Android.
///
/// Only ever *rescues* a glyph the cascade left `.unknown`, so it cannot
/// override a tier that answered, and only for a font that carried
/// standard-SMuFL evidence in its own CMap.
private func optionalRangeFallback(
    _ result: (semantic: SMuFLSemantic, tier: PDFGlyphTier), codepoint: UInt32, state: State,
) -> (semantic: SMuFLSemantic, tier: PDFGlyphTier) {
    guard case .unknown = result.semantic,
          !state.disableSMuFLCodepointTier,
          state.activeCMapHasStandardSMuFLEvidence,
          let aliased = PDFImporter.smuflOptionalRangeSemantic(codepoint: codepoint)
    else { return result }
    return (aliased, .smuflCodepoint)
}

/// The tier of a codepoint-only answer, for a font with no classifier: Tier 1 or nothing.
private func unclassifiedOrCodepointTier(_ semantic: SMuFLSemantic) -> (semantic: SMuFLSemantic, tier: PDFGlyphTier) {
    if case .unknown = semantic { return (semantic, .unclassified) }
    return (semantic, .smuflCodepoint)
}

/// Route a decoded scalar to the music stream or the text stream.
///
/// A non-PUA scalar becomes music ONLY when a tier positively identifies
/// it; a PUA scalar no tier recognizes still becomes an `.unknown` music
/// glyph exactly as before, so the diagnostic path for MuseScore's own
/// byte-identical output is unchanged.
///
/// TESTING ONLY: `anchorMusicToPUARange` (see
/// `PDFImportOptions.anchorMusicGlyphsToPUARange`) forces this decision to
/// depend solely on the raw codepoint, ignoring what the classifier
/// answered, so the Tier-1 ablation promotes the same codepoint set
/// regardless of which tier supplied the semantic.
private func isMusicGlyph(
    semantic: SMuFLSemantic, codepoint: UInt32, state: State,
) -> Bool {
    if state.anchorMusicToPUARange { return smuflPUARange.contains(codepoint) }
    if case .unknown = semantic { return smuflPUARange.contains(codepoint) }
    return true
}

/// A text run accumulating inside one show-string operand, carrying the
/// text origin as of the moment its FIRST code was appended.
///
/// The origin has to be captured up front because both show loops advance
/// the text matrix per code: reading `currentOrigin` at flush time would
/// place the whole run at the position AFTER its last code.
///
/// Used by BOTH show paths. The simple-font path has always used it — a
/// legacy font puts a whole word in one `Tj`, so flush-time origins were
/// off by the run's full width. The Type0 / CMap path used to read the
/// origin at flush time on the argument that MuseScore emits one BT/ET
/// block per glyph, making a run one code and the error "small". It is not
/// negligible: one approximate advance is `fontSize * 0.5 * ctmScale`,
/// which is 3.0pt on 君とParadiso — enough to push a tuplet digit's left
/// edge past the right arm of its own bracket (the arm gate missed by
/// exactly 1.10pt) and to bias the digit's centre off a 10.6pt beam.
private struct PendingTextRun {
    private(set) var text = ""
    private(set) var origin: CGPoint = .zero

    var isEmpty: Bool {
        text.isEmpty
    }

    /// The simple-font path decodes a byte through the font's own encoding,
    /// which can yield more than one scalar.
    mutating func append(_ decoded: String, startingAt start: CGPoint) {
        if text.isEmpty { origin = start }
        text += decoded
    }

    mutating func append(_ scalar: Unicode.Scalar, startingAt start: CGPoint) {
        if text.isEmpty { origin = start }
        text.unicodeScalars.append(scalar)
    }
}

/// Emit an accumulated run at the origin it STARTED at, then reset.
private func flushPendingRun(_ run: inout PendingTextRun, state: State) {
    guard !run.isEmpty else { return }
    emitTextGlyph(run.text, at: run.origin, state: state)
    run = PendingTextRun()
}

#if canImport(CoreGraphics)
    /// Emit a show-string operand for a simple font with NO usable
    /// `/ToUnicode` but a usable embedded program or `/Differences` — the
    /// legacy-music-font case (Maestro, Opus, Sonata) P1 targets. A simple
    /// font uses 1-byte codes, not Identity-H's 2.
    ///
    /// The byte is a CHARACTER CODE in the font's own encoding: the key Tier
    /// 2 looks up in `/Encoding /Differences`, and — after being decoded
    /// through the declared base encoding and the embedded font's own cmap
    /// (`resolveGlyphID`) — the route to the glyph ID Tier 4 needs. It is
    /// NOT itself a glyph ID; treating it as one is what left real Finale
    /// output with zero notes.
    ///
    /// NO corpus coverage: every corpus PDF is MuseScore output with a
    /// proper CMap, so this path is exercised only by unit tests and by the
    /// real-file acceptance check.
    private func emitShowSimpleFont(
        _ bytes: [UInt8], state: State, classifier: GlyphClassifier,
    ) {
        var pending = PendingTextRun()
        for byte in bytes {
            let code = UInt32(byte)
            let (semantic, tier) = classifier.classifyTiered(
                codepoint: code, characterCode: code,
                glyphID: classifier.resolveGlyphID(code: code),
            )
            if case .unknown = semantic {
                // Not music, so it is text — and a simple font's text bytes
                // are character codes in its own encoding, not Latin-1.
                let decoded = state.activeSimpleFontDecoder?.text(code: code)
                    ?? String(Unicode.Scalar(byte))
                pending.append(decoded, startingAt: currentOrigin(state: state))
                advanceTextMatrix(state: state, glyphCount: 1)
                continue
            }
            flushPendingRun(&pending, state: state)
            let origin = currentOrigin(state: state)
            let advance = glyphAdvance(state: state)
            state.glyphs.append(ClassifiedGlyph(
                geometry: GlyphGeometry(
                    origin: origin,
                    advance: advance,
                    renderedSize: renderedSize(state: state),
                    pageIndex: state.pageIndex,
                    fontSize: state.fontSize,
                ),
                semantic: semantic,
                tier: tier,
            ))
            advanceTextMatrix(state: state, glyphCount: 1)
        }
        flushPendingRun(&pending, state: state)
    }
#endif

/// Page-space origin of the current text position.
private func currentOrigin(state: State) -> CGPoint {
    CGPoint.zero.applying(state.textMatrix).applying(state.ctm)
}

/// Effective page-space rendered glyph size. The Tf operand (`fontSize`)
/// is uniform across the score (100pt in ギブス.pdf); the per-glyph size
/// is set by the combined text-matrix × CTM scale. A grace / cue notehead
/// is drawn through a down-scaled matrix, so this is the discriminating
/// signal. Uses the uniform scale = sqrt(|det|) of the combined matrix.
private func renderedSize(state: State) -> CGFloat {
    let m = state.textMatrix.concatenating(state.ctm)
    let det = abs(m.a * m.d - m.b * m.c)
    return state.fontSize * sqrt(det)
}

/// Approximate per-glyph advance in page points. The CIDFont /W widths
/// are not consulted (every observed music glyph is placed by its own
/// absolute matrix, so the advance is cosmetic here). Estimate from the
/// font size scaled by the CTM so the value is in page units.
private func glyphAdvance(state: State) -> CGFloat {
    let scale = sqrt(abs(state.ctm.a * state.ctm.d - state.ctm.b * state.ctm.c))
    return state.fontSize * 0.5 * scale
}

/// Advance the text matrix by an approximate glyph width so any
/// subsequent code in the same run lands further along.
private func advanceTextMatrix(state: State, glyphCount: Int) {
    let approxAdvance = state.fontSize * 0.5 * CGFloat(glyphCount)
    state.textMatrix = CGAffineTransform(translationX: approxAdvance, y: 0)
        .concatenating(state.textMatrix)
}

/// Decode a Tj/TJ string operand for fonts WITHOUT a usable CMap.
///
/// A simple font that declares `/Differences` or a base encoding is decoded
/// through it — its bytes are character codes in that encoding, and reading
/// them as anything else is what turned real Finale text into mojibake above
/// 0x7F (see `SimpleFontTextDecoder`).
///
/// Anything else keeps the legacy reading: UTF-8 first, Latin-1 second. Test
/// fixtures use Helvetica with ASCII bytes — treating them as UTF-8 is
/// correct there — and a Type0 font declaring `Identity-H` shows 2-byte
/// codes this must not walk one byte at a time.
private func decodeString(_ bytes: [UInt8], state: State) -> String {
    guard !bytes.isEmpty else { return "" }
    if let decoder = state.activeSimpleFontDecoder { return decoder.decode(bytes) }
    let data = Data(bytes)
    if let utf8 = String(bytes: data, encoding: .utf8) { return utf8 }
    return String(bytes: data, encoding: .isoLatin1) ?? ""
}

/// Emit a `TextGlyph` for a decoded text run at the current text
/// origin in page coordinates, then advance the text matrix by an
/// approximate width so subsequent `Tj`s in the same run land
/// further right (tests don't pin advance precision).
private func emitText(_ text: String, state: State) {
    guard !text.isEmpty else { return }
    emitTextGlyph(text, at: currentOrigin(state: state), state: state)
    let approxAdvance = state.fontSize * 0.5 * CGFloat(text.count)
    state.textMatrix = CGAffineTransform(translationX: approxAdvance, y: 0)
        .concatenating(state.textMatrix)
}

/// Append a `TextGlyph` at `origin` in page coordinates (no advance — the
/// caller decides whether/how to advance the text matrix).
private func emitTextGlyph(_ text: String, at origin: CGPoint, state: State) {
    state.texts.append(TextGlyph(
        text: text,
        fontName: state.fontName,
        fontSize: state.fontSize,
        renderedSize: renderedSize(state: state),
        origin: origin,
        bbox: .zero,
        pageIndex: state.pageIndex,
    ))
}
