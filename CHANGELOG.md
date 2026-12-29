# Changelog

All notable changes to this project are documented in this file. The
format is based on [Keep a Changelog](https://keepachangelog.com/en/1.1.0/),
and this project adheres to
[Semantic Versioning](https://semver.org/spec/v2.0.0.html).

## [Unreleased]

### Added

- **Recordings can lead in ahead of a start.** `PlaybackEngine.recordingLeadInSeconds` (default 0) has the recordings
  start sounding that many seconds before the start position while the score transport, the metronome and the cursor
  wait, so what a take places just before its first note — a sung consonant, a breath — is heard instead of cut. The
  seconds are warped ones, the recordings' time at 100 % as `RecordingSegment` counts it: the wait lasts them ÷ the
  rate, and from the top the recordings play warped seconds before 0 (a segment's `outputStart` may be negative).
  Every start honors it on a backend that plays recordings, with a recording set: a play from a cursor, a count-in, and
  a resume after `pause()`. A count at least as long keeps its length, the recordings coming in under its end; a
  shorter one waits, its transport too, until the lead-in has run the difference. The body reads the recordings on from
  where the lead-in left them, with neither a jump nor a fade, and the read-ahead covers the lead-in's seconds
  (`RecordingPrefetch.ranges(…, leadInSeconds:)`). `SynthBackend` gains `play(recordingLeadInSeconds:)` and
  `play(afterCountInSeconds:recordingLeadInSeconds:)`, which default to the plain calls for a backend that cannot play
  recordings; `SwiftySynthBackend` implements both. At 0 every start is the one it was. A loop wrap, a seek while
  playing and an export do not lead in. **Apple only so far:** Android's engine, which holds the score for a count-in
  in Kotlin, and Windows' engine do not lead in yet; the render core they would share — `HeldStart`, which divides a
  held start between a count-in and a lead-in, and `PlaybackAlignmentState.mixRecordingLeadIn` — is in
  `SheetMusicAudioSwiftySynthCore`.
- **A syllable can ask for a glottal start.** `Lyric.glottalStart` (default `false`) says a voice singing the syllable
  closes the throat before its vowel. It is saved as `<glottalStart>1</glottalStart>` in `<Lyrics>`, which MuseScore
  skips; nothing is engraved. `EditIntent.setLyricGlottalStart(text:glottalStart:)` (wire index 102) writes it.
- **A syllable can carry its pronunciation.** `Lyric.reading` (default `nil`) is how the syllable is pronounced where
  that differs from how it is written. It is saved as `<reading>` in `<Lyrics>`, which MuseScore skips; nothing is
  engraved, and writing another text over the syllable drops it. `EditIntent.setLyricReading(text:reading:)` (wire
  index 103) writes it. On a note a syllable is held over, the same intent writes `Chord.heldReadings`, by verse —
  how the word goes on there — saved as `<heldReading>` in `<Chord>`, which MuseScore skips too.
- **`EditIntent.setMetaTag(name:value:)`** (wire index 101) writes or removes one `<metaTag>` as an undoable, syncable
  edit, for a host's own whole-score setting. A source-breaking addition for a host that switches over `EditIntent`
  exhaustively, as every appended intent is.

### Fixed

- **PDF import: a PDF with no tempo marking gets its system measures.** The importer left `Score.systemMeasures` empty
  unless it read a "♩ = NN", so a host that aligns a recording through them found no measures. There is now one per
  measure either way, empty where the page has no marking.

## [4.56.0] - 2026-12-27

### Added

- **OMR: the detector vocabulary grows from 62 to 82 classes, appended** (`docs/omr-classes-2026-12.md`): the notes
  and dot of a tempo mark (so the detector stops reading the mark's note as a note; read as `.unknown`, as before),
  the tuplet numbers 3, 5 and 6 (handed to the importer as text, where the vector path already reads them), the
  one-bar measure repeat (a bar holding only the sign becomes a one-bar `MeasureRepeat`), the diamond, triangle-down
  and circle-X drum heads (read as the black or x head they stand for), and dynamics and articulations split out of
  their buckets by codepoint (still read as the bucket). `OMRModelManifest.validate()` now accepts a class list that
  is a prefix of the vocabulary, so a 62-class model trained before the append still loads.
- **OMR: ties are read off raster pages.** A thin run of ink between two noteheads on one staff position, with the
  staff and ledger lines through both heads left out first, is handed to the importer as a curve that `detectTies`
  pairs like a vector tie, so a note tied over a barline keeps its accidental.
- **PDF import: one-line percussion staves** are read, and a slashed drum head is read as its plain head.
- **`Training/`**: `--init-from` grows the heatmap head for appended classes; `--stop-after N` / `--resume` split a
  run across sessions; a real-score corpus is grouped by song and split by group; ignore regions for glyphs outside
  the vocabulary; `--augment scanphoto` (scan and phone-photo tile corruption: perspective, shadow, vignette, paper
  tone, motion blur) with `--scanphoto-legacy-p`; fixed-severity degradation profiles for evaluation
  (`Training/generate/profiles/eval_*.toml`); and a training supplement with mid-system clefs, G8va clefs,
  small-staff flags and colored notes.
- `SWIFT_SHEET_MUSIC_FAST_TEST_MODULE=1` (opt-in, env-gated) compiles the test module unoptimized under `-c release`
  for the OMR evaluation harnesses; a consumer resolving the package by version never sees it.

### Changed

- **OMR: the bundled detector is the 82-class model `cls82ypf-e3`.** It is the 82-class fine-tune of the previous
  model with mid-staff clefs added to its training data, then fine-tuned 4 more epochs with scan and phone-photo
  augmentation. Measured on the full real-score corpus, raster full-note F1 with this release's importer:
  - clean pages, val / test: 0.9650 / 0.9575 (the best clean 82-class candidate without photo augmentation:
    0.9658 / 0.9579);
  - photo-like pages (test, 125 files, profile `eval_photo_flat`): 0.713, against 0.600 for that candidate;
  - light scans read the same with every candidate (about 0.947); heavy scans and strong perspective read about
    0.04 with every candidate, which puts their limit in the importer's measure assembly, not the detector.
- **Debug builds: `ScoreEditor`'s identity gates walk the score once a seam, not three or four times.** Each apply,
  undo and redo in a debug build checked the whole score's structural identifiers — a set taken before the command,
  then separate walks for uniqueness, allocator coverage and tuplet endpoints (undo and redo one more to compare
  sets), each building intermediate arrays. One walk now answers both identifier gates and collects the set, and the
  editor keeps that set as the next seam's "before" set, since only its own seams change the score. On a 6-staff,
  127-bar score (9157 identifiers) the gate went from 17.9 ms to 5.9 ms, the "before" set an apply took (9.3 ms) is
  free, and an undo or redo of an inserted measure from 54 ms to 25 ms. The gates check exactly what they did; release
  builds have none of this code.

### Fixed

- **MSCX: a MuseScore 2 voice that starts mid-measure is placed at its `<tick>`.** MuseScore 2 writes a later voice
  without the rests before its first note; the decoder dropped every `<tick>`, so such a voice read from its
  measure's start. It now fills the gap with the same `.locationShift` a MuseScore 3/4 `<location>` gives (forward
  only; a `<tick>` outside the measure keeps the old behavior).
- **PDF import / OMR, clefs:** a mid-staff clef that restates the staff's clef is read back over its octave sibling
  when the detector split its confidence between them; a clef that changes the clef in force mid-staff is read only
  near its reference line (a C clef within 0.4 half-step, a G or F clef within 0.9; a staff's opening clef is never
  refused); a treble clef's octave is settled by the ink of its 8, looked for at cue size for a mid-system change; a
  sub-threshold clef is taken where a staff begins without one; a bass clef with an 8 beside a guitar clef reads as
  plain F; notes after a clef change drawn mid-measure are read under it.
- **PDF import / OMR, rests and accidentals:** a rest or notehead on an accidental of higher score is dropped, so it
  no longer ends a key change's leading region; one rest is kept per detector position, as for clefs; the
  augmentation dot after a rest is read; a measure rest the line cannot hold gets a voice of its own; a tempo mark's
  digit no longer counts as a multi-measure rest count, which is read only just above the staff.
- **PDF import / OMR, keys and time signatures:** a key block or key cancellation that lost one accidental to the
  detector is read; key accidentals match the ladder within 0.75 of a step and stay off the first note; a small
  staff's one-accidental key no longer pairs with a note; a tied chord's accidentals carry across the barline; a lone
  time-signature digit is read as the system's signature, and a digit off the staff is not read.
- **PDF import / OMR, raster staves, stems and beams:** staff lines are placed at their pixels' centres, weighted by
  segment width, and kept when the renderer split them across two grey rows; three kinds of staff the line pass lost
  are kept; six evenly spaced lines drop the shorter end; staff spacing is the most common gap; a missed grand-staff
  brace no longer splits a system; stems are admitted down to 2.25 staff spaces and an accidental's stroke or stacked
  chord heads no longer pass as one; a beam crossing a staff line is kept, a stem column no longer links a notehead
  into a beam, beam levels stop counting past the one capping a stem, and a beamlet shorter than the beam minimum is
  kept on a stem; a head stays on its own stem in a dense beamed run, and the black notehead missed at the foot of a
  beamed stem is added.
- **PDF import / OMR, tuplets:** raster tuplet numbers reach the tuplet reader, are sized from the staff space, are
  read on sloped brackets, under the staff and over far beams, and anchor to a raster beam beyond the band; tuplet
  members are taken by voice and side; a traced raster stem can prove an outer bracket.
- **PDF import / OMR, voices and parts:** coincident rests and stemless notes move out of a stemmed note's voice; a
  same-stem unison stays in its chord; a short second voice splits at the gap it never wrote; measure durations are
  reconciled over the voices `assignVoices` builds; an under-full system (MuseScore's "hide empty staves") routes its
  shown parts to the slots they belong to, using the clefs, staff size and margin names (digits drawn as their own
  glyphs kept in the name), the full systems around it, and which parts were still playing into the line break, and
  fills the hidden parts' measures with rests.
- **PDF import / OMR, pages:** a continuous-view page is read through a normalization view instead of refused; an
  image-sized page rasterizes at A4's pixel budget and a page's short edge caps its resolution; the skew search
  visits the angle it refines; scan artifacts no longer add a measure at a system's start.

## [4.55.0] - 2026-12-19

### Fixed

- **`SheetMusicRenderWindows`: PDF pages drawn off screen use WARP, Direct3D's software rasterizer, never the GPU.**
  `ScorePDF.pixels` / `cd2d_pdf_render_pixels` and the PDF pages worker (`cd2d_pdf_renderer_*`) each made a hardware
  D3D11 device on a thread other than the UI's, so two of the GPU driver's devices could work at once in one process,
  beside the surface's. Intel's D3D11 driver on an Iris 540 (igd10um64gen11.DLL 31.0.101.2112) crashes the process
  when they do: 0xc0000005 at offset 0x34434d. folino's tests drawing pages two at a time crashed 2 runs in 72; one at
  a time, none in 72. Every call that reaches the GPU driver now comes from the UI thread, and the surface keeps its
  hardware device. WARP draws the same pages: at most 2.2% of a page's pixels differ by more than 8 of 255
  (antialiasing at edges), and its ink by under 0.4%, so no line is drawn thicker or thinner. The cost on that machine,
  as medians:
  - Creating a device, drawing on it and releasing it per call (`ScorePDF.pixels`) is faster on WARP: a 400 px
    wordmark in 7.9 ms (hardware 30.8), a 1920 px page in 41.1 ms (57.0), a 3840 px page in 96.4 ms (126.8).
  - On one device kept for many pages, as the worker draws, a 1920 px page takes about the same on either.
  - A dense 3840 px page takes up to a fifth longer on WARP (157 ms against 150).
  - WARP spends 1.5 to 3 times the process CPU.
  A fast discrete GPU would draw these pages sooner, but the work stays off the UI thread.

## [4.54.0] - 2026-12-14

### Added

- **`ScoreViewOptions.lyricsScale` / `LayoutOptionsWire.lyricsScale` / `ScorePageOptions.lyricsScale`: lyrics engraved
  larger, with the score laid out again around them.** The engine accepts any finite, positive multiplier (1.0, the
  default, is the engine's own size); a value that is not finite or not positive reads as 1, in the layout cache's keys
  as everywhere else. folino's hosts clamp it to 1.0–2.0, the range the layout was checked at. The wasm bridge's
  `LayoutOptions` init takes `lyricsScale` with a default of 1, so existing Swift callers compile unchanged. It scales
  the lyric font, the syllable widths and spacing, the pitch between verses, the space the lyrics take below the staff,
  and the hyphen and melisma geometry (dash length and padding, the melisma rule's start gap and minimum length). It does
  not scale instrument names, the distance from the staff to the first lyric line, or `maxDashDistance`. The hyphen and melisma line thickness grows by
  the square root of the scale (lines x sqrt(scale)). At 1.0 the output is byte-identical to before. Decisions: the
  0.25 sp gap between lyric rows is not scaled; and at a scale other than 1 the melisma continuation rule (drawn from a
  previous measure, minimum length 0.5 sp) and `emitMelismaLine` (minimum length 0.5 sp x scale) can disagree on a very
  short melisma, one drawing a rule where the other does not.
- **`WindowsPlaybackEngine.prepare(_:)` (`SheetMusicAudioWindows`): a prepare from a score derived elsewhere, with its
  slow half off the control thread.** It takes a `PreparedPlayback`, starts the output and installs on the calling thread
  (`nonisolated(nonsending)`), and builds the sequences and the synths — each SoundFont read whole, ~200 MB for a
  General MIDI font on Windows — on a thread of its own rather than the cooperative pool. A later prepare, an in-place swap, a
  SoundFont reload, a teardown or a cancel while it builds makes it install nothing and throw `CancellationError`. In
  folino on Windows it took the main thread's hold when a score opens from 159–679 ms to 59–127 ms in a release build.
  `prepare(score:)` and `replaceScore(with:)` behave as before.

## [4.53.0] - 2026-12-13

### Added

- **`PDFImportReport` (`SheetMusicCore`): what a PDF parse read, observed and never acted on.** Pass a
  `PDFImportReportCollector` as `PDFImportOptions.report` (`SheetMusicPDF`) and read `snapshot()` afterwards; a collector
  belongs to one parse, so set a fresh one per parse. The report counts each page's reading (vector, raster or unread),
  the producer and creator, the staff measures repaired and the ones left unreconciled, the staves with and without a
  clef, the unknown music glyphs, the glyph-classification tiers, the raster detection count and score sum, the dropped
  text glyphs, the collapsed voices and the ignored time signatures. It is filled on success and on a thrown parse, and
  the parsed `Score` is the same with or without a collector.
- **The MSCZ ground-truth harness prints one `[mscz-report]` line per file and mode**, with the report's counters, so a
  corpus run shows what each PDF was read as next to how well it scored.

### Fixed

- **Release test builds compile again.** `swift test -c release` (and `Scripts/mscz-corpus-eval.sh`, which builds
  release) failed to compile the test target since 4.49.0, because five test files named the DEBUG-only
  `EditingIdentityInvariants`; they are guarded now, and the tests that do not need it still run in release.
## [4.52.0] - 2026-12-11

### Added

- **Each Windows capture endpoint says which bus it is on.** `WindowsAudioCapture.Device.enumeratorName` carries the
  endpoint's `PKEY_Device_EnumeratorName` (`BTHENUM`, `USB`, `HDAUDIO`, …) and `.bus` reads it as an `AudioEndpointBus`
  (`SheetMusicAudioCore`: `builtIn`, `usb`, `bluetooth`, `unknown`; `init(windowsEnumeratorName:)`), so a host can
  prefer the PC's own microphone when the default input is a Bluetooth headset, as the Mac does from Core Audio's
  transport type.
- **`LayoutDocument.stickyMeasureIndex(atDocumentX:)`**: the measure whose clef, key and time a horizontal strip's
  sticky header shows — the one under `x`, and past either end of the first system the nearer end's, rather than nil.
- **The Windows engine parks an idle output, as the Apple engine parks its graph.** `WindowsPlaybackEngine` kept its
  WASAPI stream running from the first `prepare` to `teardown`, rendering silence on every device period while a score
  was merely loaded — measured in folino's QA as 62–203 ms of CPU per 10 s with a score open, and a running stream keeps
  the device and the system's idle sleep awake. The render thread now stops the stream (`IAudioClient::Stop`, `Reset`)
  and sleeps once nothing holds sound and nothing audible comes out, and the next `play`, `playPreview` or
  `previewNoteOn` starts it again, primed with the block that carries the sound (a default device that changed
  meanwhile is opened instead). `WindowsPlaybackEngine(…, idleParkPolicy:)` takes the Apple engine's policy; the
  Windows engine cannot read a Bluetooth transport yet, so `.deferredOnBluetoothOutput` keeps its grace on every
  output. `Diagnostics.isOutputParked` and `outputParks` show it.
- **`PlaybackIdleParkPolicy` in `SheetMusicAudioCore`.** `PlaybackEngine.IdleParkPolicy` is now a typealias of it, so
  existing code compiles unchanged; the decision of when a render-thread output parks is `OutputIdlePark` (package),
  which reads what came out rather than timers, so a release or reverb tail always rings out before a park.

### Fixed

- **The Apple `StickyHeaderView` scrolled past the last bar shows the last bar's header, not bar 1's.** It read
  `measureIndex(atDocumentX:) ?? 0`, where `LayoutBridge.stickyHeaderDocument` (since 4.35.0) clamps to the last
  measure; `LayoutDocument.stickyTrailingX` had the same `?? 0`. All three read `stickyMeasureIndex` now.

## [4.51.0] - 2026-12-09

### Added

- **Text boxes as `/FreeText` annotations.** `PDFPageAnnotation.freeText(PDFFreeTextAnnotation)` writes, in both
  `ScorePDFWriter.write` and `PDFIncrementalAnnotator.append`, an annotation a viewer lets the reader select, edit and
  delete: `/Rect`, `/Contents` (UTF-16 for anything past printable ASCII), `/Q` from `PDFTextAlignment`, no border and
  no fill (`/BS << /W 0 >>`, no `/C`), and a `/DA` that names `/Helv` (`/HeBo` when `bold`) at `fontSize` in the box's
  colour, with a `/DR` saying which face that is, so a viewer that lays the text out again after an edit uses its own
  Helvetica. What is drawn is the appearance: the host's glyph outlines (`[PDFPathElement]`, curves or flattened
  figures) filled in the box's colour with the nonzero rule, in a form whose `/BBox` is the `/Rect` — so no font is
  embedded and the box looks the same in every viewer. Appended to an encrypted original, the annotation's strings are
  encrypted under its own object's key. A box with no text, nothing to draw, no area or no size is left out, as is
  unrepresentable geometry. `PDFPageAnnotation` gains a case: a host switching over it exhaustively needs one for it.

## [4.50.0] - 2026-12-06

### Added

- **`Staff.openingKey`, the concert key in force before a staff's first key element.** Public and read-only, and not
  an initializer parameter: it is 0 on every stored score, and only `Score.writtenPitchView()` and
  `Score.transposed(bySemitones:)` set it, moving it on the staves they shift the same way they move key elements.
  `activeKey(staff:measureIndex:)`, the transpose's key histogram, accidental suppression, the layout's key carry and
  MIDI's key timeline and opening key signature start from it. Display state only: no encoder, decoder, wire projection
  or fingerprint reads or writes it.
- **`MSCXEncoderOptions.writesTransposingOpeningKey`, for a file handed to MuseScore.** A transposing staff whose
  first bar declares no key signature gets one written at its head: concert C, with the written key beside it
  (`<actualKey>`, or `<accidental>` for MuseScore 3), after the clefs the bar opens with. MuseScore draws a staff with
  no `<KeySig>` in its written C, so a B♭ part in concert C opened with no signature and a sharp on every F♯; with the
  option it opens in D major. Off by default, and meant for exports and shares, not for a file the host saves and
  reads back: decoded, the added key is an element of the bar, so every element after it moves one place along, and
  a host naming elements by their position would see them shift between a copy that read the export and one that did
  not.

### Changed

- **Note entry and playback on a keyless transposed staff follow the key that is drawn.** Entry on a transposing
  staff (`MeasureAccidentals.plannedConcertPitch`) plans in `writtenPitchView()`, which now opens a keyless staff in
  its written key: on a B♭ part in a keyless C score, typing C gives written C♯, concert B, where it used to give
  concert B♭. MIDI rendered from a `transposed(bySemitones:)` copy of a keyless score takes its ornaments' and
  glissandi's notes from the transposed key: moved up a tone, a trill on concert A5 alternates B5 with C♯6, not C6,
  and the track opens with D major's key signature event.
- **`ShapeItemKind` has a `.trill` case**, the skyline kind of a trill line's segment, which
  `LayoutElementShape.kind(of:)` now returns for it instead of `nil`. A host switching over the enum exhaustively
  needs a case for it.

### Fixed

- **A C-major staff with no key signature shows its written or transposed key.** MuseScore saves no key signature for
  C major, and the MSCX encoder does the same, so a reloaded C-major score had no key element for
  `Score.writtenPitchView()` or `Score.transposed(bySemitones:)` to move. A B♭ part's view spelled its notes in D
  major (concert E5 read F♯5 with no sharp) but drew no key signature, and `activeKey(staff:measureIndex:)` said C.
  The two views now move the staff's `openingKey`, and the layout draws it at the head of every system, the first
  included, until a real key element replaces it; `LayoutEngine.naturalContentWidth` reserves its column on the
  first bar, so a horizontal layout at that width keeps its room. A key element at the head of bar 0 is still the key
  the staff opens in, so the layout draws no naturals for it. No element, ID or tick changes.
- **Recordings decode on Windows into a folder named outside ASCII.** The PCM cache writer
  (`RecordingPCMCacheWriter`) and Media Foundation's decodes (`MediaFoundationAudio.decodePCM16`,
  `decodeRecordingCache`) opened, removed and renamed their files through the narrow C calls, which Windows reads in
  the system's ANSI code page rather than as the UTF-8 Swift passes: under a user folder named in Japanese, say, the
  output could not be created (`EILSEQ`). They now take the path as UTF-16 through the wide calls there. A second
  decode of the same cache key now replaces the file on Windows as the writer said it did, where `rename` had refused
  the existing destination (`EEXIST`); on other platforms nothing changes. `MappedRecording` already opened its file
  with `CreateFileW`.
- **A trill line (`tr~~~~`) is placed where MuseScore 4 places it.** It sat 4 sp over the staff whatever was there,
  drew through high notes and their articulations, and pushed nothing out of its way. Its `tr` now sits 0.5 sp over
  the top line (`trillPosAbove`), or 2 sp under the staff in voices 2 and 4, and the skyline pass moves it first of
  every annotation, `trillMinDistance` 0.5 sp clear of the notes, stems and articulations under it, from the ink of
  its glyphs; dynamics, staff text, tempo and the rest are placed after it and clear it in turn. The line starts at its
  notehead's left edge, not its center — a black notehead's, so under a whole note it starts about 0.25 sp inside the
  wider head — and stops 1 sp before the note or barline that ends it, or before a clef or grace notes standing there
  on its own staff (`Trill::trillLinePos`). Across a system break it stops 0.25 sp before the barline and resumes 1 sp
  after the next system's clef, key and time signature, or at the first note if that comes sooner, where it used to
  run to 2 sp from the system's edge and start again under the clef. A trill now counts toward the room a staff keeps
  above and below it, as MuseScore's skyline does, so a staff with a trill pushed up over high notes sits further from
  the staff above.

## [4.49.0] - 2026-12-05

### Added

- **A part's transposition can be changed.** `SetPartTransposition(partIndex:diatonic:chromatic:)` writes the pair of
  `Instrument.transposeDiatonic` and `Instrument.transposeChromatic` and nothing else: the score stores concert pitch,
  so the sound stays where it was and only what the part's player reads (notes, key signature, clef) moves.
  `Instrument.diatonicSteps(forChromatic:)` gives the diatonic steps that pair with a chromatic count, so a host that
  names only semitones keeps one interval (B♭ is (−1, −2)), and `Part.isTransposable` says which parts have a
  transposition to change. `EditIntent.setPartTransposition(at:diatonic:chromatic:)` relays it, refused for a part with
  no pitch to transpose (a drum kit, an all-percussion part) or a pair outside ±48 semitones
  (`Instrument.transposeChromaticRange`) or ±29 steps (`Instrument.transposeDiatonicRange`), planned to nothing when
  the part already holds the pair. It adds two `EditRefusal.Reason` cases a host's exhaustive switch must handle:
  `partNotTransposable(partIndex:)`, code `edit.partNotTransposable`, and
  `partTranspositionOutOfRange(diatonic:chromatic:)`, code `edit.partTranspositionOutOfRange`. The planner bounds
  the relayed intents (`setPartTransposition`, `addPart`) and the MSCX decoder reads an out-of-range file pair as
  (0, 0); `SetPartTransposition.apply` does not re-check, and undo restores through the inverse command. Wire index 100:
  three zig-zag `i32` fields, the part index, the diatonic steps and the semitones, in tags 1 to 3.
  `ReplayChain.partTransposition` replays it through the JNI bridge, the web facade and the Kotlin codec.
- **The stable fingerprint covers each part's transposition.** `Score.stableFingerprint` walks `transposeDiatonic` and
  `transposeChromatic` by occupants — tag 143, the part's index and the two fields for a part whose pair is not
  (0, 0) — so a transposition write moves it and its undo restores it. A score with no transposing part hashes as
  before; one holding a transposing part (a B♭ clarinet read from an `.mscz`, say) hashes differently across this
  version boundary.
- **A load can mint the identifiers a file does not carry from its bytes.** `ParseIdentity.derivedFromSource`, passed
  as `identity:` to `ScoreLoader.loadScore(bytes:sourceFilename:identity:)`, `loadScoreWithDiagnostics` and
  `loadScore(contentsOf:identity:)`, derives the minting actor from the source bytes. Two devices that parse the same
  MusicXML, MIDI or pre-4.4 MuseScore file then mint the same staff, part and lane-element identifiers (columns were
  already positional), so independently imported copies of one file share a three-way merge base.
  - The default, `.random`, is unchanged. So are parses outside a load, the encoder and the editor, which keep minting
    at random.
  - Every minting site within one load advances one shared allocator, so the loader's post-pass and a container's
    fallback parse cannot mint an identifier twice. `ParseIdentity.load(_:source:_:)` scopes the identity to a
    host's own parse.
  - `ParseIdentity.epoch` is mixed into every derived actor. Bump it when a parser's output shape for
    identifier-less input changes; `ParseIdentityGoldenTests` pins the identifiers it mints for real fixtures and fails
    when that happens.
  - The PDF importer still mints at random: OMR output is not the same across devices, so nothing can rely on it.

### Fixed

- **A note's saved written spelling follows the respelled written key.** The MSCX encoder wrote `<tpc2>` as the
  concert spelling plus the instrument's fifths offset while it wrote the written key respelled into −7…+7, so where
  the two differ (a B♭ part in concert F♯ major is saved in A♭ major) MuseScore opened the part with notes spelled
  G♯ and accidentals where the score draws A♭. `<tpc2>` now moves by the respelled written key minus the concert key
  of each measure, as `Score.writtenPitchView()` does, per staff and per key change. Files whose written key is not
  respelled are byte-identical.
- **A transposition read from a file stays in range.** A part whose `<transposeDiatonic>` or `<transposeChromatic>`
  falls outside ±29 steps or ±48 semitones, or is not a number, now reads as no transposition (0, 0), both fields
  together. An element the file omits still reads as 0.
- **An added part cannot carry a transposition out of range.** `EditIntent.addPart` is refused as
  `partTranspositionOutOfRange` when its plan's pair is outside the same ranges.

## [4.48.0] - 2026-12-02

### Added

- **A score's default text position can be set.** `SetTextPlacementStyle(role:side:position:)` writes the Style's
  position for one text role on one side (`style.textPlacement[role].positionAbove` / `positionBelow`, the
  `<…PosAbove>` / `<…PosBelow>` rows) — what every text of the role without an offset of its own is placed at — and
  `nil` clears it back to the role's built-in default; the role's placement and the other side are left as they were.
  The inverse restores the previous value, `nil` included. `EditIntent.setTextPlacementStyle(role:side:position:)`
  relays it, planned to nothing when the Style already holds the value (wire index 99; the role as its raw string,
  the side as one byte, 0 above and 1 below, and the position as a presence flag with two doubles, an unknown role or
  side refused).
- **A stem direction can be set.** `SetStemDirection(at:direction:)` writes Up, Down or Auto (`nil`) where MuseScore
  writes it: an unbeamed chord's own `stemDirection`; for a beamed chord the beam's, as `Beam::setDirection` does — the
  group leader's `beamStemDirection` and every member's own take the value, a beam direction left on another member is
  cleared, and nothing at all is written when the beam already holds it; for a two-note tremolo pair, both chords' own,
  as `TremoloTwoChord::setDirection` does. A rest is refused as `.wrongElementKind`, and a beam across two staves as
  the new `EditRefusal.Reason.crossStaffBeam(at:)` (`edit.crossStaffBeam`), since the layout ignores a set direction
  there; a host that switches over the reasons has a case to add. The inverse restores every chord it changed.
  `EditIntent.setStemDirection(at:direction:)` relays it, planned to nothing when the beam, the pair or the chord
  already holds the value (wire index 98; the direction as one byte, 0 Auto, 1 up, 2 down, any other refused).
  Readers for a host: `SetStemDirection.unit(of:in:)`, the chord whose write governs a location (two chords with one
  unit are one write); `governing(at:in:)`, the set direction the layout reads first for that unit;
  `current(at:in:)`, the chord's own value, which MuseScore's inspector shows.
- **`LayoutDocument.drawnStemDirections(of:)`** reports the stem each requested chord is drawn with, read from the
  laid-out document in its own addressing (a cross-staff chord is found on the staff it is drawn on, a hidden chord
  drawn grey among the hidden elements); a chord that is not laid out, and a rest, are absent. A host asks it to flip a
  chord whose direction the score leaves to the layout.
- **Lyric entry can stop on every rest.** `LyricInputPlanner.plan(typing:terminatedBy:at:in:rests:)`,
  `nextCursor(from:in:rests:)` and `previousCursor(from:in:rests:)` take a `RestStops`: `.withSyllable`, the default
  and MuseScore's `navigateToLyrics`, stops only on a rest that already carries a syllable on the verse; `.every` stops
  on each rest, for Space, hyphen and underscore alike, so a syllable — a word's last letter, a shout — can be typed
  under a rest without selecting it first. MuseScore has no such mode; it is a host preference. Existing callers are
  unchanged. The macOS example has a "Stop on every rest" toggle in its sidebar.
- **`RhythmSpelling.isPickupBar(staff:measureIndex:meter:barTicks:division:)`** answers whether a bar is a pickup by
  the rule every edit spells a span with (MuseScore's narrow `isAnacrusis`): shorter than its meter, and the staff's
  first bar, irregular, or after a section break. A host that lays out spans of its own for `durations(...)` reads
  `isPickup` here instead of restating the rule.

### Changed

- **`Score.stableFingerprint` covers the Style's text positions.** The positions `SetTextPlacementStyle` writes
  (`style.textPlacement[role].positionAbove` / `positionBelow`) are mixed in by occupants: tag 141 above and 142
  below, each followed by the role's raw value and the two coordinates, in `TextPlacementRole` order. A position with a
  non-finite coordinate, which a save does not write, feeds nothing. A mirror that missed a Style edit used to agree;
  it now differs. The role's placement and every other Style field stay out. A score whose Style holds no position
  hashes as before, and so does every committed replay golden but the `textPlacementStyle` chain's. **A score read
  from a MuseScore 4 `.mscz` does hold them**: MuseScore 4 writes every style value into `score_style.mss`, and the
  decoder keeps each `<…PosAbove>` / `<…PosBelow>` it reads, so such a score, and any score saved from one, has a new
  fingerprint. Nothing in this package and no known host persists a fingerprint: the hosts compare two copies held in
  one process, and an edit relay between two separately linked engines is gated by `engineVersionStamp`, so nothing
  needs migrating. A host that compares a fingerprint computed before 4.48.0 with one computed after must re-baseline
  rather than read the mismatch as drift.

### Fixed

- **The Style's default text side reads and writes MuseScore's `0` / `1`.** MuseScore writes a Style's
  `<staffTextPlacement>`, `<lyricsPlacement>` and the other default sides as the integer of `PlacementV` — `0` above,
  `1` below (`MStyle::save`) — and reads them with `toInt()`. The decoder took only the words "above" / "below", so a
  MuseScore score's side came in as no value and, its tag being consumed, was dropped from the next save; and the
  "below" the encoder wrote read as above in MuseScore. The side is read and written as the integer now, and the words
  written before still read. An element's own `<placement>` stays a word, as MuseScore writes it.
- **A chord's stem is reserved in the skyline from its far notehead, where it is drawn.** Every renderer draws an
  unbeamed stem 3.5 sp past the far notehead — the top note of an up-stem, the bottom note of a down-stem — but the
  skyline measured it from the near one, so a chord of more than one note had its stem reserved short by the chord's
  span (C4-E4-G4 up: 1.5 sp over the G4, where 3.5 sp is drawn), and a text, dynamic or tempo mark over an up-stem
  chord, or under a down-stem one, could be placed in the drawn stem. It is reserved to the drawn tip now, as
  MuseScore's chord shape holds the stem it draws (`ChordLayout::fillShape`), and the per-tick chord extents that place
  fermatas measure it the same way. "Text" over C4-E4-G4 rises from 0.970 sp to 1.0 sp over the top line, 0.5 sp over
  the tip. A single note does not move, and no stem is drawn differently. A single-chord tremolo still centers its bars
  on a stem measured from the near notehead (`stemEndpoints`), which moves drawing and is left for the stem-length work
  (kept as a known issue).
- **A note on the middle line stems down, as in MuseScore.** `StemDirectionRule.direction(for:)` sent a chord up when
  its median step was at or below the middle line; it is now MuseScore's `computeAutoStemDirection`: the notes are
  paired from the outside in, the first pair not balanced about the middle line decides, and a chord balanced all the
  way in — a single middle-line note among them — goes down. A beam applies it to the distinct staff positions of its
  notes, as `BeamLayout::layout1` does. A B4 quarter or half no longer lifts the staff text over it (2.496 sp, now
  MuseScore's 0.970 sp). The per-tick chord extents that place dynamics and fermatas now reserve a stem only where one
  is drawn, so a middle-line whole note stemming down pushes no dynamic below it. An expression snapped to a dynamic
  the skyline then moves off the clef's box stays behind it (kept as a known issue; MuseScore aligns the pair after
  autoplace).
- **A staff text's skyline shape is its ink, as in MuseScore.** The skyline cleared a staff or system text's
  typographic box, which reaches Edwin's 0.526 sp descent under the baseline, so a pushed text without descenders sat
  about half a space too far from what pushed it ("Text" over an A4's up-stem: ink bottom 1.996 sp over the top line,
  now 1.5 sp, 0.5 sp over the tip), and every staff text was nudged 0.026 sp off its default place by the staff's own
  clearance. It is now the ink the renderers draw (`TextInkGeometry`), as MuseScore's text shape is each fragment's
  tight rect; a text with no ink keeps its box. This covers every style drawn through the `.staffText` case (staff and
  system text, expressions, instrument changes, swing markings, fingerings). Hit targets do not move: a swing
  marking is still clicked in its typographic box.
- **A chord drawn without a stem keeps none in the skyline.** Every chord reserved a 3.5 sp stem, so a whole note or
  a breve on the middle line held an invisible obstacle 1.5 sp over the staff and pushed the staff text above it to
  2.496 sp, where MuseScore leaves it at 0.970 sp. A stem is reserved now only where one is drawn — the renderers and
  the skyline share `StemGeometry.hasStem(_:)` — and a stem set invisible reserves none, as in MuseScore's chord shape
  (`ChordLayout::fillShape`). A figured bass placed above a whole note had sat a space over the top line only on that
  stem; it now sits 0.5 sp over it, half a space under MuseScore's, whose figure shape is its items' line boxes (kept as
  a known issue).
- **A part added to a score with a pickup keeps the pickup.** `AddPart` built every bar of the new part at the nominal
  length of its meter: it copied the reference staff's key and time signatures but not the bar's `actualLength` or
  `irregular`, so the new part's anacrusis (and any short bar) lasted a full bar and the part ran ahead of the score
  from there on. Both are now copied, bar by bar.
- **A beam's visibility or stem direction set by an edit survives a save where the file had a `<Beam>`.** The decoder
  keeps a file's `<Beam>` in the voice for the children the model does not hold (`<eid>`, `<l1>`, `<l2>`), and the
  encoder wrote it back verbatim in place of its own, so the `<visible>` and `<StemDirection>` it was read with came
  back on reopening and undid a `SetBeamVisible` or a `SetStemDirection`. That node now carries what its leading chord's
  `beamVisible` and `beamStemDirection` say — the child rewritten where it stands, inserted where MuseScore writes it,
  or removed for the default — with every other child kept; a node no edit touched is written exactly as it was read.

## [4.47.0] - 2026-11-26

### Added

- **A chord's ornaments are drawn.** Trills, turns, mordents and the rest of MuseScore's ornament palette
  (`Chord.ornaments`, every `ChordOrnament.Kind` but `.unknown`) were read from a file and written back, and no
  renderer drew them. Each is placed as MuseScore's `layoutArticulations2` places it: above for an upper voice and below
  for a lower one, on the stem's side where several voices sound, outside the chord's articulations, stem, beam and
  heads and outside the staff, 0.4 sp apart, with the accidentals the file carries at 0.6 of its size. A fermata or a
  tuplet's number over it moves out. Apple, Android, Windows and the web draw it through `LayoutElement.figure`
  (new `LayoutFigure.Kind.ornament(anchor:kind:)`), so a host that switches over the kind has a case to add. The cue
  note MuseScore may draw beside the chord is not drawn.
- **Ornaments can be entered, selected and removed.** `SetOrnament(at:kind:present:)` puts one kind on a chord or takes
  it off, as MuseScore's `Score::toggleArticulation` does: a different kind is added beside the one that is there, and a
  write leaves an ornament of the kind that is already there as it is, with its intervals, accidentals, anchor and
  playback. `EditIntent.setOrnament(at:kind:present:)` relays it (wire index 97; the kind as its
  `ChordOrnament.Kind.mscxToken`, an unknown token as `.unknown`). A drawn ornament is an item,
  `ScoreElementID.ornament(anchor:kind:)` (wire choice 19) and `ScoreHitTarget.ornament(anchor:kind:)`: a click on its
  glyphs or its accidentals selects it, the selection color reaches it on Apple and in the draw program — over the
  author's color — and `removalCommand` takes it off. A host that switches over either enum has a case to add; the
  Kotlin `ScoreElementID` has `Ornament(anchor, kind)`.
- **`ChordOrnament.anchor`** (`ChordOrnament.Anchor`): the side the author put an ornament on, MuseScore's `<anchor>`,
  which was kept only as preserved markup. MuseScore 3's five anchors are read as the three MuseScore 4 has.
- **Ornaments play.** A chord's trill, mordent, turn or other ornament (`Chord.ornaments`), and every chord under a
  trill line, sound as the notes MuseScore 4's playback gives them (`OrnamentsRenderer`), in playback, in audio export
  and in the MIDI file. The neighbor is the key's, read with the accidentals earlier in the bar, unless the ornament
  states its interval; a trill runs on through a tie. An ornament with `<play>0</play>`, a symbol MuseScore's playback
  has no realization for, and a drum staff play the note plain. The MIDI file follows the same table, not the one
  MuseScore's own MIDI export has. The interval of a trill line's own ornament is not read yet: it alternates with
  the second above.

### Changed

- **Grace notes are on the beat in playback and audio export**, as MuseScore 4 plays them (`GraceChordCtx`): a slashed
  grace starts on the beat and delays its note by a 64th, where it used to sound before the beat in time taken from
  the note before. A lone unslashed grace takes its written length, up to half of the note (two thirds in a compound
  meter); a run gets a 64th each. `MidiRenderer.renderForPlayback(score:)` and `render(score:emittingChokes:)` — now
  documented as the render a synthesizer plays, whatever `emittingChokes` says — place them so; `render(score:)`, the
  file a user exports, keeps the placement of MuseScore's MIDI export. A chord with a guitar bend chain keeps the old
  placement everywhere.

### Fixed

- **A vibrato line keeps its type when saved; so does a trill.** `Spanner.payloadElement` had no branch for either, so
  the `<subtype>` was never written and all four vibrato types came back `guitarVibrato` (a trill came back as the
  default `trill`). Both now write `<subtype>` first, and the payload's children nothing models are kept in
  `payloadMarkup`, as a gradual tempo change's are.
- **A diatonic glissando plays in the key in force, not the score's first.** The voice walk started every bar from the
  first bar's key signature and saw only the signatures in its own voice and bar, so a change in an earlier bar, or one
  written in voice 1 while voice 2 plays, was lost — on every pass of a repeat and after a jump alike. The key is now
  the staff's (`KeyTimeline`, which the ornaments read too): the one where the glissando stands, or, when it slides over
  a barline, the one of the bar it ends in, as MuseScore's `chromaticPitchSteps` reads it. A measure repeat plays the
  key of the bar it repeats.
- **A range copy cut short by the range's end keeps what is on its last note.** A note that starts in the range and
  sounds past its end is copied shortened, and the copy kept only its notes, arpeggio, bracket and lyrics. As in
  MuseScore, where the shortened chord is the same chord (`read460.cpp:602-633`), it keeps everything: articulations,
  ornaments, grace notes, chord lines, a single-chord tremolo, its stem, beam and visibility settings, and the tie into
  it from a copied note. Where its new length takes several tied notes the first has the marks, and the tremolo runs
  through them all — also where a barline does the cutting, and there the lyric and the arpeggio no longer repeat on the
  notes after the first. A two-note tremolo whose pair the range's end cuts is taken off, and both notes are written as
  long as they last.

## [4.46.0] - 2026-11-21

### Added

- **`StrokeRaster.pen(widthMM:pxPerMM:)` (SheetMusicBridgeCore)**: the pen a draw-program walker strokes with, as Qt's
  raster engine draws MuseScore's lines — a stroke a device pixel wide or wider at its own width; a thinner one one
  pixel wide at an opacity of its width (`qpaintengine_raster.cpp` fast pen, `qcosmeticstroker.cpp`), with no snapping
  to the pixel grid; a zero or invalid width as the device's hairline. `StrokeRaster.color(_:opacity:)` scales a
  colour's alpha by it.
- **`TieArcGeometry.crescent(from:to:above:sp:)`** and **`SpannerGeometry.slurCrescent(from:to:sp:)`**: a tie's and a
  slur's filled shape, computed once for every renderer. The slur's is MuseScore's (`SlurTieLayout::computeBezier`,
  `computeMidThickness`, `TDraw::draw(SlurSegment)`): 0.05 sp at the tips (`slurEndWidth`), 0.21 sp at the shoulder
  of a slur 4 sp or longer (`slurMidWidth`), less for a shorter one (`slurMidThicknessSp(lengthSp:)`).
- **`StaffMetrics.ledgerLineThickness`** (MuseScore's `ledgerLineWidth`, 0.16 sp) and
  **`StaffMetrics.lyricsLineThickness`** (`lyricsLineThickness` / `lyricsDashLineThickness`, 0.1 sp).

### Changed

- **Lines are drawn at MuseScore's default widths.** A staff line is 0.11 sp (was 0.13), a stem 0.10 sp (was 0.12;
  a grace or cue stem still scaled by its chord's magnification) and a ledger line 0.16 sp (was 1.5 staff lines,
  0.195 sp) — `styledef.cpp`'s `staffLineWidth`, `stemWidth` and `ledgerLineWidth`. The line that joins a system's
  staves at its start is drawn at the staff line's width as before, so it thins with it. Barlines, hairpins, voltas,
  ottavas and tuplet brackets keep their widths. Layout does not move: the stem's width offsets nothing a layout
  golden records, and the ledger lines' own thickness is all `LayoutGoldenTests`' digest changed.
- **A slur is a filled crescent on every platform**, as MuseScore draws it, where every renderer stroked one curve at
  a constant 0.15 sp. `SpannerRenderer`, `ScoreLayerBuilder`'s slur layer (now a filled layer, not a stroked one) and
  the draw program (move, cubic, line, cubic, fill) all draw `slurCrescent`. Dotted and dashed slurs are still not
  modeled.
- **A tie is one crescent everywhere.** The Apple renderer already filled MuseScore's crescent; the draw program
  stroked one curve at a constant 0.13 sp, which Android, the web and Windows drew as an even arc. `encodeTieArc` now
  emits the crescent as two cubics and a fill, from `TieArcGeometry.crescent` (the Apple render is pixel-identical).
- **A lyric's melisma line and hyphen are 0.1 sp in the draw program**, as Apple has drawn them: the draw program used
  0.13 sp. All three renderers read `StaffMetrics.lyricsLineThickness`.
- **Windows strokes with `StrokeRaster.pen`** (`DrawCommandWalker`, dimming the colour for that stroke alone), where it
  raised every stroke to 1.5 device pixels at full opacity: on a 96 dpi screen a staff line drew about 1.7 times its
  width at zoom 100% and more the further out it zoomed. Android's `ScoreCanvas` and the web's `canvas.ts` keep their
  1.5 px floor for now.

### Deprecated

- **`Direct2DPageRenderer.minStrokePx` (Windows)**: nothing reads it since the walker strokes with `StrokeRaster.pen`.

## [4.45.1] - 2026-11-20

### Fixed

- **`SheetMusicEngine.version` reads the release again.** It stayed "4.14.1" from 4.14.2 through 4.45.0 — release
  commits moved only this file — so `versionStamp` was the same in every build of that range, and a host's
  engine-skew gate (Android compares the library's `.so` with its own image before opening an edit session) let any
  pairing of them through. It now reads the release, and `Scripts/check-engine-version.py` keeps it there: Lint fails
  a push whose newest `CHANGELOG.md` heading differs from the constant, and the Android publish workflow refuses a tag
  that differs. A host whose two images come from different releases at or after this one now sees the skew, where
  before it saw none.
- **A scanned PDF page whose staff spacing the OMR misread no longer crashes the import.** `OMRPrepNormalize` scaled
  the page by `target / spacing`, so a misread spacing of a pixel or less asked for a page dozens to thousands of
  times the original's area: allocating it (1–5 GB) trapped (folino 2.4.1–2.5.0, Crashlytics `8e17057a`), and a scale
  large enough to be infinite trapped converting the size to `Int`. A normalized page is now sized in `Double` and
  refused past `OMRPrepNormalize.maximumPixelCount` (64 MP; a real 300 dpi page is about 9 MP) before anything is
  allocated, so the detector reads nothing from that page and reports that it could not normalize its spacing.

## [4.45.0] - 2026-11-20

### Added

- **`WindowsAudioCapture` (Windows)**: the microphone, as WASAPI capture beside the playback output — shared mode,
  event-driven, mono 32-bit float at the rate asked for (Windows mixes the device's channels down and converts its
  rate, `AUTOCONVERTPCM`). Each packet goes to `samples` on a Pro Audio thread at the length it came, unscaled; a packet
  the device marked silent goes as that many zeros. `start()` opens the first stream before it returns, so the system's
  privacy setting refusing the app throws `.accessDenied` and a machine with no microphone `.noDevice`
  (`WindowsAudioCaptureError`). `inputDevices()` lists the active capture endpoints with their names and which is the
  default, and `init(deviceID:)` opens one of them. Following the default, a new default microphone or the stream's
  device going away closes the stream and opens again after playback's 250 ms settle, reported as `.lost`, `.removed`
  and `.recovered(format)`. `Format` carries the stream latency and the device period for a host's latency model;
  `Format` and `Device` have public initializers for a host's fakes and tests.
- `cwasapi_capture_*` (the stream, and `cwasapi_capture_devices` with its `cwasapi_device_list_*` accessors) and
  `cwasapi_is_access_denied`. The endpoint watcher keeps a capture flag of its own
  (`cwasapi_watch_take_capture_change`), so a new default microphone does not wake playback.
- **`Direct2DFrameCanvas.Picture` (Windows)**: `makePicture(pixels:widthPx:heightPx:)` copies a BGRA picture onto the
  canvas once, and `draw(_:in:opacity:)` draws it frame after frame without copying it again, the pixels
  `draw(pixels:…)` draws. That copy was a score video's page in full every frame: 5.9 ms of the 18.4 ms folino-qa took
  to draw a 1358 × 1920 page-turn frame. Only the canvas that made a picture draws it; another throws instead of losing
  the frame. In C: `cd2d_picture_create`, `cd2d_draw_picture`, `cd2d_picture_release`.

### Changed

- **A score's timing questions no longer walk the staff on every call.** `onset(of:)`, `end(of:)`,
  `effectiveMeasureDuration(at:measureIndex:)`, `resolveTickInMeasure(for:)`, `onsetNoteIDs(of:)` and
  `voiceElements(in:)` each rebuilt the staff's measure-duration table from all its bars — in a bar without a time
  signature, every element of every voice — and one selection question paid that two to six times. Each `Staff` now
  keeps the table, built on its first read, until its `measures` change; a copy shares it until one of them changes its
  bars. On a six-staff, 127-measure score (release build, median per call over its 4,934 chords and rests):
  `effectiveMeasureDuration` 11.6 → 0.17 µs, `resolveTickInMeasure` 11.7 → 0.22 µs, `chronologicalBounds(of:)`
  23.4 → 0.47 µs, `voiceElements(in:)` over one slot 86.0 → 4.0 µs. Writing an element and asking again went from 8.5
  to 8.9 µs. `Score.effectiveMeasureDurations(partIndex:staffIndex:)`, the edit planners and the layout's cursor frame
  read the same table. `Staff.measures` is now computed over the stored bars, and its `_modify` keeps a write into one
  bar in place from any module; `Staff`'s `==` still compares the bars alone.
- **`MP4VideoWriter` converts a frame to NV12 in one pass (Windows)**, two rows at a time and eight pixels per SSE2
  step, with the same bytes as before (the first converter stays as `cmf_bgra_to_nv12_reference`, and
  `NV12ConversionTests` hold the two together at six sizes in BT.709 and BT.601). On folino-qa, writing a 30 fps
  page-turn score video, the conversion went from 17.4 to 4.4 ms a frame and the write from 0.85× to 1.26× real time.
  The converter is Windows-free C in `cmf_nv12.c`.

## [4.44.0] - 2026-11-17

### Added

- **`MP4VideoWriter`'s `rateControl:` (Windows)**: `.quality(0…100)` asks Media Foundation's H.264 encoder for Quality
  mode, High profile and a key frame every half second — how Apple's AVAssetWriter spends the same average bit rate,
  as a ceiling. An encoder that keeps another mode is asked for unconstrained VBR with `videoBitRate` as its mean, and
  one that refuses the profile or the parameters outright is opened again at its defaults; `acceptedRateControl` reads
  back what it took. A still score page at 1358 × 1920, 30 fps, came out at 1.9 Mbit/s against 9.5 at constant bit
  rate (folino-qa's hardware encoder), with an SSIM of 0.999 between the two. The default stays `.constantBitRate`.
- `cmf_mp4_open` takes `video_quality` (-1 for the encoder's defaults) and `cmf_mp4_rate_control` reads back the
  encoder's mode; `strmiids` is linked for `IID_ICodecAPI`.

## [4.43.0] - 2026-11-16

### Added

- **Annotating an encrypted original PDF.** `PDFIncrementalAnnotator.append(_:to:crypto:)` appends ink and highlights
  to a file encrypted by the standard security handler whose user password is empty (an owner-password-only original,
  revisions 2 to 6: RC4 40–128, AES-128, AES-256): the original bytes stay, the update carries `/Encrypt` and `/ID`,
  and what it adds is encrypted under the file's own key and methods, so the file opens where it opened before, with
  the restrictions it had. It does not read `/P`; a caller that honors the owner's restrictions asks
  `PDFIncrementalAnnotator.permissions(of:)` first, which reads them without a key (`PDFPermissions`,
  `allowsAnnotations` = bit 6, `allowsPrinting` = bit 3). `append(_:to:)` still refuses an encrypted original.
- **`PDFCryptoPrimitives`**: MD5, SHA-256/384/512, RC4, AES-CBC and random bytes — the operations the handler is built
  from, every rule of which is portable Swift. `PDFPlatformCrypto.primitives` supplies them from CryptoKit and
  CommonCrypto on Apple platforms and from CNG on Windows (`bcrypt` is linked there); elsewhere it is nil, and a host
  that has them (Android's `javax.crypto`) passes its own. No new dependency.
- `pageSizes(of:crypto:)` and `pageBoxes(of:crypto:)` read an encrypted original's pages with given primitives, or
  refuse it with nil.
- `PDFAppendError.passwordRequired`: a file whose empty user password does not open it.

### Changed

- `pageSizes(of:)` and `pageBoxes(of:)` read an encrypted original with `PDFPlatformCrypto.primitives`, so on Apple
  platforms and Windows they now return its pages where they threw `.encrypted` before. Android is unchanged.

### Fixed

- `BravuraFont.register` no longer reads CoreText's error after releasing it. When Bravura was already registered
  (`kCTFontManagerErrorAlreadyRegistered`, as after a host's `SheetMusicFonts.register(urls:)`), it took the error
  retained and then read it again unretained, which could crash in `objc_retain`. It now takes it once and reads its
  code from that reference.

## [4.42.0] - 2026-11-16

### Added

- **`MediaFoundationAudio.encodeAAC(sourcePath:outputPath:sampleRate:channels:bitRate:progress:isCancelled:)`**
  (Windows): any audio file Media Foundation decodes, read at the asked rate and channel count and encoded as AAC-LC
  into an MPEG-4 file — what a host's recording import stores. Microsoft's encoder takes 44.1 or 48 kHz, one or two
  channels and 96–192 kbit/s; anything else throws `.unsupportedFormat` before a file is made. Progress after each
  block, a cancel between blocks (`.cancelled`), and any failure removes the output. The encode leads with
  `aacEncoderPrimingFrames` (2112) of silence, returned as `Encoded.primingFrames` for the host to state in the file's
  edit list: Microsoft's encoder primes nothing a decoder sees and its sink states no priming, and AVFoundation trims
  2112 frames from such a file whatever its edit list says — so the file reads the same on every decoder.
- **`MediaFoundationAudio.Reader(path:sampleRate:channels:)`** and `cmf_audio_reader_open_as`: a reader asked for a
  rate and channel count other than the stream's, which Media Foundation's source reader converts to.

## [4.41.0] - 2026-11-16

### Added

- **`ScoreItemID.mappingStaves(_:)`**: an identity with every staff it names passed through a mapping and everything
  else left alone — what a host needs to keep a selection on the same music once `MovePart`, `RemovePart` or
  `AddPart` has renumbered the parts. A rehearsal mark and a barline pass through; a tie maps both ends; `nil` when
  a staff it names is gone.
- **`SystemLaneSlot.anchor(at:measureIndex:in:)`** (and an overload over staves a caller already holds): the chord or
  rest a score-wide lane mark — a tempo, a system text, a system swing — is addressed by, the lowest voice of the first
  staff in score order that starts one at its beat. `LayoutEngine` now emits exactly this as such a mark's anchor,
  whatever staff draws it, so a host can re-derive the identity a tap on the mark reports without a layout.

### Fixed

- **The score's tempo, rehearsal marks and system texts stay on the top staff when a part moves or is inserted at
  the top.** `MovePart` used to re-stamp every system-lane element through the permutation, so a tempo or a rehearsal
  mark written on the top staff by name (`originalStaff` (0, 0), as every imported file and `Score.blank` write one)
  stayed with the part that had been first and printed over it in the middle of the system; `AddPart(at: 0)` pushed
  it down onto the old first part the same way. A score-wide mark now keeps its staff ROW through a move — the top
  staff's stay on whichever staff is on top, as MuseScore's `Score::sortStaves` leaves a system object on track 0,
  and a lower staff's (MuseScore's linked copy on a system-object staff) stays at its row, as
  `Score::sortSystemObjects` keeps it — and an insertion at the top leaves the top staff's on top
  (`moveDownWhenAddingStaves`). Staff-bound marks still follow their part.
- **The top staff's measure flags, voltas and gradual tempo changes stay on top across `MovePart`, `RemovePart` and
  `AddPart(at: 0)`.** The voltas and rit. lines live in the top staff's voices, so a move off the top took them with
  the part and removing the first part deleted them; an insertion at the top left them, and the repeat flags, on the
  part now second. `SystemSpannerHoist` moves them onto the staff that becomes the top one — a volta to the head of
  its bar, a gradual tempo change before the chord or rest that staff starts at its beat (it stays where it is when
  that staff starts nothing there) — beside the measure flags `MeasureFlagsHoist` moves. Every inverse restores the
  two top staves whole.
- **`RemovePart` removes the part's own staff-bound system-lane elements** — a staff text, a staff swing, an
  instrument change — with it, as MuseScore deletes a removed staff's annotations. They used to re-anchor on the
  first staff like a tempo: a `pizz.` printed over the first part, and an instrument change switched the first
  part's sound. A score-wide element is still re-anchored there, unless the top staff already carries the same mark at
  the same beat — then it was a copy, and goes with its staff instead of doubling the mark on top. The inverse
  restores the whole lane.
- **A system text, tempo or system swing at a beat the top staff starts nothing on can be selected and removed.**
  A writer places one at the beat of whatever chord it is handed, on any staff, and layout draws it on the top staff;
  asked of that staff alone, layout gave it no anchor — no `textID`, no hit, and a tap on it fell through to the
  note below. Its anchor is now `SystemLaneSlot.anchor(at:measureIndex:in:)`'s, which `SetStaffText`, `SetTempo`
  and `SetSwing` resolve to the same beat. A staff text keeps its own staff's chord: it is matched by its staff.

## [4.40.0] - 2026-11-15

### Added

- **`WindowsPlaybackEngine` plays a score's recordings (Windows),** as the Apple and Android engines do: one
  SwiftySynth render (`HostedSynth.renderMix`) mixes them onto the score synth, the score's speed follows their
  alignment from each block start and the metronome's follows it, and a count-in counts at the speed of the measure it
  counts into. The Apple engine's API under the same names: `RecordingTrack` (a PCM cache file, its offset,
  transposition and strip mix), `setRecordingTracks(_:)`, `setRecordingMix(id:volume:isMuted:isSoloed:)`,
  `setAlignment(warp:segments:)` / `(warp:segments:trackSegments:)`, `hasAlignment`, `notatedTimeSecondsContinuous`,
  `notatedSeconds(forReportedSeconds:)`, `reportedSeconds(forNotatedSeconds:)` and `prefetchRecordings()`; under an
  alignment `currentTimeSeconds`, `currentTimeSecondsContinuous` and `totalTimeSeconds` report warped seconds and
  `seek(toTimeSeconds:)` / `skip(by:)` take them. Recordings sit on the instrument strips' solo bus, follow the
  reader's transposition, and survive a prepare and a SoundFont reload. Away from 100 % or transposed they are read
  through Signalsmith Stretch, now built on Windows too (Signalsmith Linear's own FFT, as on Android).
- **`MediaFoundationAudio` (Windows): a recording's probe and decode through Media Foundation's source reader** — any
  audio or video file with an audio stream Windows decodes, to 16-bit PCM at the stream's own rate and channels:
  `probe(path:)` (status — read, unreadable, protected, no audio track — AAC-LC, bit rate, rate, channels, duration),
  `decodePCM16(sourcePath:outputPath:)`, `decodeRecordingCache(sourcePath:directory:cacheKey:)` into
  `RecordingPCMCacheWriter`'s format, a block-by-block `Reader`, and `isDecoderAvailable` (false on a Windows "N"
  edition without the Media Feature Pack; Media Foundation is loaded at run time, as for the encoders). Its reader
  trims the priming of Media Foundation's own AAC encoder, so no constant is subtracted.
- **`Direct2DFrameCanvas.writePNG(to:)` (Windows):** the frame as a PNG file, for a host whose UI takes an image file
  (WinUI's `BitmapImage`) — folino's score video dialog shows its still preview so. Over `cd2d_write_png`, which
  `Direct2DPageRenderer.renderPNG` already used.

### Changed

- **`MappedRecording` maps its file on Windows** (`CreateFileMapping` / `MapViewOfFile`, `PrefetchVirtualMemory` for
  `prefetch`) instead of reading it whole: a long recording costs address space rather than resident memory, and
  opening it no longer waits for the whole read. WebAssembly keeps the whole-file read.

### Fixed

- **`MP4VideoWriter` (Windows): the colours are right on every player.** Media Foundation's H.264 encoders,
  software and hardware, write no colour description into the stream, though the types they are handed carry it.
  A player then guessed the matrix by the picture's height: BT.601 for SD, BT.709 for HD. The writer always wrote
  BT.709, so an SD video's colours came back up to 24 levels off.
  - The frames are now written in the matrix a player assumes for their height: BT.601 below 720 rows, BT.709 from
    720.
  - Once the file is complete, the writer adds a `colr` (nclx) box to the video sample entry. It names that matrix,
    BT.709 primaries and transfer, and studio range, for the players that read it. The box grows only `moov`, which
    Media Foundation writes after the media, so no chunk offset moves.
  - Hardware encoders are allowed again.
  - `MP4VideoWriterTests` reads the `colr` box from the container and the decoded NV12 values at each height. It no
    longer reads a decoder's interpretation of either.

## [4.39.0] - 2026-11-15

### Added

- **`ScorePDF.pixels(page:pxPerMM:)` is public (Windows).** A page drawn whole on white, as BGRA premultiplied pixels,
  for a host to rasterize once and composite itself — folino's score video draws its wordmark from it on a
  `Direct2DFrameCanvas` (`draw(pixels:…opacity:)`). Unchanged otherwise; it was the one-shot path `ScorePDFTests` and
  `PDFPageWorker` already used.
- **`ScoreSurface.bundledMetricsTableFile` (Windows): the bundled `sheet-music.smft`'s path**, beside
  `bundledFontFiles`, for a host that measures one piece of work in the table's own scope rather than through the
  provider `installWindowsFontMetrics()` installs — folino's score video lays out in it, as Apple's and Android's do.
- **`ScorePages.tinted(argb:ids:credit:)`: a selected title-block credit drawn in the selection color.** A credit is
  not a `ScoreItemID`, so `ids` could not name it; `credit` draws that credit's engraved line in `argb` on the page that
  holds the title block, as Apple's `ScoreView(selectedCredit:)` and Android's `nativeEncodeDrawProgram` already do.
  `nil` (the default) gives the pages `tinted(argb:ids:)` gave, byte for byte.
- **`ScoreSurface.Overlay.darkenRect(page:rect:argb:)` (Windows): a band laid under the ink.** Its color, opaque, is
  kept only where it is darker than what is there (Direct2D's minimum blend), so on white paper it shows as that color
  and black ink stays black — a staff highlight that reads as Apple's `.multiply` does. Over colored ink it gives the
  darker of the two, close to a multiply but not equal to one. A target that cannot blend so draws it as `fillRect`
  would, and `ScoreSurface.darkensOverlays` says which happened. A new case of `Overlay`: a host that switches over it
  exhaustively needs one more arm.

### Changed

- **`Direct2DFrameCanvas.paint(_: [DrawCommand] / ArraySlice<DrawCommand>, …)` are `package` now (Windows)** — public
  since 4.37.0, but `DrawCommand` is SheetMusicBridgeCore's, which is not a product, so no host could call them; a host
  paints a score with `paint(_ pages: ScorePages, …)`. Not a breaking change for that reason. The Lint workflow now runs
  `Scripts/check-windows-public-api.py`, which would have caught them and ran nowhere before.

## [4.38.0] - 2026-11-14

### Added

- **`Direct2DFrameCanvas.paint(_ pages: ScorePages, page:systems:pxPerMM:offsetPx:)` (Windows): a frame canvas paints a
  score's own pages.** With `systems`, only those systems' runs — no title block, no box between systems — each walked
  as `ScoreSurface` walks a tile's, from the draw program's default state; without, the whole page. The pages' commands
  stay `package`: a host hands the `ScorePages` it computed. For a score video's modes that show systems, and the page
  turn that shows a page.
- **`Direct2DFrameCanvas.pushClip(x:y:width:height:)` / `popClip()` (Windows):** an axis-aligned clip in canvas
  pixels, nested clips intersecting; `copyPixels(into:)` throws while one is still pushed. `CDirect2D` gains
  `cd2d_push_clip` / `cd2d_pop_clip`.
- **`Direct2DFrameCanvas.draw(pixels:widthPx:heightPx:in:opacity:)` (Windows):** BGRA premultiplied pixels stretched
  over a rect at one opacity — a picture rasterized once and composited every frame, such as a wordmark. `CDirect2D`
  gains `cd2d_draw_bitmap`.

## [4.37.0] - 2026-11-13

### Added

- **`Direct2DFrameCanvas` (Windows, `SheetMusicRenderWindows`): an offscreen canvas drawn on frame after frame.** Made
  once with its fonts loaded once; each frame `clear(argb:)`, as many `paint(_:pxPerMM:offsetPx:)` calls of draw
  commands and of `ScoreSurface.Overlay`s as it shows (each culled to the canvas), then `copyPixels(into:)` /
  `pixels()` (BGRA premultiplied, top-down). The walk and the overlay painting are `ScoreSurface`'s; a frame equals
  `Direct2DPageRenderer`'s one-shot render of the same commands. For a host's score video. `CDirect2D` gains
  `cd2d_clear`, which begins drawing again on a WIC canvas after its pixels were read.
- **`MP4VideoWriter` (Windows, `SheetMusicAudioWindows`): H.264 + AAC into an MP4 through Media Foundation.** BGRA
  frames (top-down) and interleaved 16-bit PCM in; each stream's times from what has been written. Media Foundation is
  loaded at run time behind `CMediaFoundation`'s existing loader (`cmf_mp4_*`), so a Windows "N" edition without the
  Media Feature Pack still starts its host: there `isAvailable` is false and `init` throws `.unavailable`. Frames are
  converted to NV12 in BT.709 studio range here and the stream is tagged so — the converter Media Foundation inserts for
  RGB input ignored the tags and shifted colours by up to 13 levels. `probe(_:)` reads a file back (duration, size,
  codecs).
- **`WindowsPlaybackEngine.exportAudioFile(…, countIn:)`**, defaulting to `false`: the count live playback plays from
  the range's start, through the same path (`play(from:in:countIn:)`), in front of the music — the file longer by the
  pre-roll over the rate, as the Apple engine's export is. A start with no count-in exports as if it were `false`. The
  export's stall check no longer takes the score parked at its start during the count for a stopped transport.

## [4.36.0] - 2026-11-12

### Added

- **A selected text's ink frame on Android, and the credit hit test and frame.** `nativeSelectionInkFrames` now
  answers a `.text` item with one frame, `ScoreHitTester.textHitRect(for:)` (the union of the text's ink) in
  millimetres, where it used to answer empty. Two new JNI entry points, `nativeCreditTextHit(scoreHandle, xMm, yMm)`
  and `nativeCreditTextFrame(scoreHandle, fieldCode)`, answer a new `CreditTextFrameWire` (`fieldCode`, `xMm`, `yMm`,
  `widthMm`, `heightMm`, and `spMm`, one staff space, for a host sizing a control off the line; generated Kotlin
  `CreditTextFrame` / `CreditTextFrameCodec`) for the title-block credit under a point (reach: a quarter of a staff
  space) or for a given field; both answer empty data for an unknown handle, nothing cached, no credit there or an
  unknown code. The field table behind `ScoreInfoWriteWire` is now the public `ScoreInfoFieldCode` (`code(of:)` /
  `field(code:)`), with the same order, so existing wire bytes are unchanged.
- **`ScoreView` draws a selected credit in the selection color.** A new `selectedCredit: ScoreInfoWrite.Field?`
  parameter on both initializers (default `nil`) names a title-block credit the host holds as its selection: its
  engraved text, the line `LayoutDocument.creditTextLine(for:)` reports, is filled with `voiceColors[0]`, the color a
  selected tempo text takes, instead of ink. With `nil` the title block's layers are unchanged.
- **The Android selection tint carries a credit.** `SelectionTintWire` gains an optional `creditFieldCode` (a
  `ScoreInfoFieldCode`; generated Kotlin `SelectionTint.creditFieldCode: Int? = null`), and `nativeEncodeDrawProgram`
  brackets that credit's engraved text in the tint's color, with or without ids beside it. A payload without the field
  is byte-identical to before and still decodes; without a credit the draw program is unchanged byte for byte.

### Changed

- **A selected text is tinted in the Android draw program.** `LayoutBridge.buildCommands(layout:tint:)` now brackets a
  lyric, a staff or system text, a chord symbol (accidental runs included) and a rehearsal mark (text and frame) in
  the selection color when its `LayoutElement.textItemID` is in the tint's IDs, the way Apple's renderer tints every
  layer of a selected text. The tint wins over the text's author color, and the color after the text is the ambient
  one. A text whose ID is among a range's expanded IDs is tinted too. With no tint, the program is unchanged byte for
  byte.

## [4.35.0] - 2026-11-12

### Added

- **`ScorePageOptions.revealedStaff`, carried to the layout as `LayoutOptionsWire.revealedStaff`.** A portable host's
  editing caret now keeps its system whole as the Apple `ScoreView`'s does (`ScoreViewOptions.revealedStaff`): the
  system holding the caret's measure, which "hide empty staves" would draw without the caret's staff, draws every staff
  instead, and no other system changes. On the wire it is a new `RevealedStaffWire` (part, staff, measure), appended to
  `LayoutOptionsWire` as an optional field: an older blob decodes with nothing revealed and lays out as before, the
  generated Kotlin `LayoutOptionsWire` gets `revealedStaff: RevealedStaffWire? = null`, and a negative index reveals
  nothing (`LayoutOptionsWire.revealedStaffValue`).
- **`ScorePages.stickyHeader(scrollXPt:)`** — a horizontal strip's sticky pane (the clef, key and time signature in
  force, the staff names and the bracket, MuseScore's continuous-view panel) as a one-page `ScorePages`, so a Windows
  host can draw it on a `ScoreSurface` of its own pinned at the viewport's leading edge. It is the draw program the
  Android bridge already had (`LayoutBridge.stickyHeaderPage`), now also as a document
  (`LayoutBridge.stickyHeaderDocument`). Drawn black on white; a host shows it at MuseScore's 50 % by laying a 50 %
  white over it.

### Fixed

- **The sticky pane scrolled past the last measure shows the last measure's header, as documented.** It showed the
  first measure's (`LayoutBridge.stickyHeaderPage` read "right of the last measure" as bar 1), so on Android a pane
  whose trailing edge passed the end of the strip jumped back to the opening clef and key.

## [4.34.1] - 2026-11-10

### Fixed

- **`SheetMusicAudioCore` compiles on Windows again.** 4.34.0's `MappedRecording` and `RecordingPCMCacheWriter` read
  the C `errno`, which Windows' CRT defines only as a macro Swift does not import, so every Windows build of the
  package failed with `cannot find 'errno' in scope`. On Windows they now read it through `_errno()`; the other
  platforms read `errno` as before.

## [4.34.0] - 2026-11-10

### Added

- **`LoopRange.contains(_:)` and `LoopRange.seekTick(_:whilePlaying:)`** — the one rule for where a seek lands with an
  A–B loop set: snapped to the loop's start while playing, where it was sent while stopped or paused. The Apple and
  the Windows engine both seek by it.
- **Recordings and the alignment on Android (`AndroidPlaybackEngine.setRecordingTracks`, `setRecordingMix`,
  `recordings`, `setAlignment(warpSpans, segments, trackSegments)`, `hasAlignment`, `notatedSeconds(reportedSeconds)`,
  `reportedSeconds(notatedSeconds)`).** Android's engine mixes decoded recordings with the score and follows a time
  warp and segment tables as Apple's `PlaybackEngine` does, with Kotlin mirrors of its types (`RecordingTrack`,
  `PlaybackTimeWarpSpan`, `RecordingSegment`, `PlaybackAlignment`). The tracks and the alignment belong to the host and
  survive `prepare` and `teardown`; a track that keeps its id and `pcmPath` keeps its mapping and its place while its
  mix, offset or transposition changes, and a gain change ramps over 5 ms. A recording strip sits on the instrument
  strips' solo bus, the reader's transposition reaches it, and away from 100 % or transposed it is read through
  Signalsmith Stretch. Under an alignment `currentTimeSeconds` and `totalTimeSeconds` report warped seconds,
  `seek(toTimeSeconds)` and `skip` take them, and a count-in counts at the warped speed of the measure it counts into;
  the conversions to and from the notated timeline are the score synth's, so a host no longer restates the warp in
  Kotlin. An invalid warp throws `IllegalArgumentException` whether or not a score is prepared, and a prepare drops a
  track list or an alignment its new synth refuses (a file deleted since), so `recordings` and `hasAlignment` say what
  plays. The recordings' pages are read ahead after a play, a seek and every ten cursor polls, and the audio export
  carries the recordings and the alignment and counts in by the same rule. The score, its recordings and the click
  render in one native call per block, the click's speed following the score's, and the render no longer waits on the
  synth driver's control calls (a track list mapping its files, an alignment, a SoundFont load, a clock read), which
  take a lock of their own.
- **`RecordingPcmDecoder` (Kotlin) decodes a recording into the PCM cache file a `RecordingTrack` plays** — Android's
  counterpart of Apple's `RecordingPCMCache.prepare`. MediaExtractor and MediaCodec decode a `content:` or `file:` URI,
  or a path, in any format the platform reads (AAC/M4A, MP3, FLAC, Ogg, WAV, …) at the source's own sample rate, float
  output converted as Apple converts it and more than two channels cut to the front pair; the Swift writer writes
  `<cacheKey>-<Hz>.pcm`, header last and renamed into place. A valid file already there is reused, looked up under the
  rate the decoder puts out as well as the container's (HE-AAC's SBR doubles it). The decode waits on the codec only
  when neither its input nor its output side can move. Cancelling the caller stops it between buffers, removes the
  partial file and reaches the caller as its cancellation, not as a `DecodeException`.
- **`RecordingPCMCacheFormat`, `RecordingPCMCacheWriter` and `MappedRecording.init(path:)` (`SheetMusicAudioCore`).**
  The PCM cache file's layout is defined once (`RecordingPCMCacheFormat.fileName(cacheKey:sampleRate:)`,
  `wholeHertz(_:)`), and a platform decoder that produces its own samples writes it through `RecordingPCMCacheWriter`
  (`existingFile(directory:cacheKey:sampleRate:)`, `append(interleavedStereo:frameCount:)`,
  `append(mono:frameCount:)`, `finish()`, `cancel()`): a temporary file, the header last, one rename into place. It is
  what Android's decoder calls over JNI. Apple's `RecordingPCMCache` writes the same bytes as before.

### Changed

- **`MappedRecording` and `RecordingTrackRender` are declared in `SheetMusicAudioCore`**, and the recording mix behind
  `SwiftySynthBackend` (the direct and stretched mix, the stretch groups, the gain ramps, the strip's gain and solo
  rule) moved into the portable targets, so Android's synth runs the same code. `SheetMusicAudioApple` keeps both names
  as public typealiases, so code that imports `SheetMusicAudio` or `SheetMusicAudioApple` compiles unchanged; only a
  target that has adopted the `MemberImportVisibility` upcoming feature and imports `SheetMusicAudioApple` alone needs
  an `import SheetMusicAudioCore` to reach their initializers and properties. Where there is no `mmap` (WebAssembly,
  Windows) `MappedRecording` reads the file whole. No Apple-visible behavior changes.
- **`SheetMusicAudioSignalsmith` is declared on every platform but Windows, and the Android JNI library links it.**
  Android reads recordings away from 100 % through Signalsmith Stretch, on Signalsmith Linear's own C++ FFT; the
  Accelerate FFT and its link stay Apple-only. An Android app that ships the AAR now ships Signalsmith Stretch and
  Signalsmith Linear, MIT-licensed, and should carry the notices `NOTICE` credits them with.

### Fixed

- **The Windows engine's stopped or paused seek past an A–B loop stays where it was sent**, as the Apple engine does.
  `WindowsPlaybackEngine.seek(to:)` used to snap it to the loop's start whatever the state, so a tap past the section
  to set a new B landed on A. It now seeks by `LoopRange.seekTick(_:whilePlaying:)`, and the cursor and the current
  time read where the seek put it; playing from there starts at the loop's start, as before. A pause just past B
  reads and resumes where the loop's wrap would have put it. The Android engine (`AndroidPlaybackEngine.seek`) still
  snaps a stopped seek.

## [4.33.0] - 2026-11-09

### Added

- **`SetGradualTempoChange(over:type:factor:)`** — writes a gradual tempo change (rit., accel., rall., …) over a range,
  placed like `SetTextLine` and the other line spanners and refused the same way (`.duplicateSpanner` where one already
  begins, `.targetNotFound` for a range that resolves to nothing). It carries what MuseScore's palette puts on one: the
  type, its abbreviation as the begin text and in parentheses as the continuation text (`rit.` / `(rit.)`), so it
  draws the conventional label; `.undefined` writes a bare line. `factor` is the target tempo as a multiple of the
  tempo where the change starts, `nil` for the type's default. The tempo map ramps over the new line and the MSCX
  encoder writes it as `<Spanner type="GradualTempoChange">`.
- **`EditIntent.setGradualTempoChange(over:type:factor:)` (wire index 96)** — the same edit as an intent, so a host
  that relays intents (an Android or web mirror session) can write the line too. It follows the spanner group's rules:
  a second one where one already begins is refused as `.duplicateSpanner`, and `removeSpanner(kind:
  .gradualTempoChange)` takes it off. An unknown type spelling on the wire is a decode failure.

### Changed

- **A note preview sounds through mute and solo while the transport is stopped or paused.** A tapped or entered note
  (`playPreview`) and a held key (`previewNoteOn`) on a part that is muted, or shut out by another channel's solo,
  used to be silent: the preview strikes the part's own channel, and the mixer held that channel's CC 7 at 0. Mute
  and solo choose what the playback is heard with, and a preview is the user asking to hear that one note, so every
  engine now opens the channel to its slider before the note-on (`MixerChannel.previewGain`) and closes it again
  before the transport starts — on the Apple engine on both the SwiftySynth and the AUMIDISynth path, on Windows,
  and on Android (to the channel's remembered CC 7). While the score plays a preview keeps playback's level: it
  strikes the channel the music is on, and opening it would bring the muted part back in under the music.

## [4.32.0] - 2026-11-09

### Added

- **A staff hidden on its own reads as hidden (`Staff.isVisibleInScore`).** MuseScore 4 writes
  `<isStaffVisible>0</isStaffVisible>` into a part's `<Staff>` when one staff is hidden with its eye in the Instruments
  panel — the left hand of a piano, say. The MSCX decoder used to keep the tag as preserved markup only, so a host
  could not see it and showed the staff. It now reads it the way MuseScore's `readBool()` does (only a non-zero
  integer is visible), and the encoder writes it back, only for a hidden staff, after `<defaultClef>` and before
  `<bracket>` as MuseScore does. Like `Part.isVisibleInScore`, it says what the file hides; the layout engine still
  draws every staff it is given.
- **`Score.authoredHiddenStaffAddresses`** — every staff the file hides in the score: all staves of a part with
  `isVisibleInScore == false`, and each staff with its own `isVisibleInScore == false`. A host seeds it into its
  hidden-staff set; the example app's Mac view does.
- **`StaffWire.isAuthoredHidden`** (in `PartsStavesWire`) — 1 when `authoredHiddenStaffAddresses` holds the staff, so
  an Android host seeds the same set without combining the part and staff flags itself.
- **MuseScore's "hide empty staves" settings are read and written (`AutoOnOff`, `Staff.hideWhenEmpty`,
  `Staff.showIfSystemEmpty`, `Part.hideWhenEmpty`, `Part.hideStavesWhenIndividuallyEmpty`, and `ScoreStyle`'s
  `hideEmptyStaves`, `dontHideStavesInFirstSystem`, `alwaysShowBracketsWhenHidingStaves` and
  `alwaysShowSquareBracketsWhenHidingStaves`).** The part and staff tags were kept as preserved markup. A 4.60
  file's `auto` / `on` / `off` strings are read as they are; an older file's staff integers (MuseScore 3 and 4.0–4.5,
  most files in the wild) are converted into the part and staff settings exactly as MuseScore 4.6 converts them,
  against the score's `<hideEmptyStaves>` — inline or from the container's `score_style.mss`. The 4.60 output writes
  the strings where MuseScore does (a staff's after `<defaultClef>`, a part's after `<trackName>`); the 3.02 output
  writes each staff's integer, losing only an `on` multi-staff part that hides its staves together, which reads back
  as following the style. The four style keys are read for layout and saved as the file had them, like
  `lastSystemFillLimit`.
- **The layout hides empty staves as MuseScore 4.6 does (`ScoreViewOptions.hidesEmptyStaves`, default on).** Each
  system leaves out the staves those settings hide while they are empty in it: by the staff's own setting, else its
  part's, else the style — which spares the first system, and the first after a section break, while
  `dontHideStavesInFirstSystem` is on. A staff stays for a note, a measure repeat, a visible staff annotation
  (dynamic, chord symbol, staff text, …) or a staff spanner reaching into the system, hidden ones and slurs included;
  a part hiding its staves together keeps them while any one has content; a system left empty gets back its
  `showIfSystemEmpty` staves or its first. Line breaks are decided first, so hiding never moves one. A system that
  hides a staff has no row for it — `staffOrigins`, `staffAddresses` and `staffGeometries` hold the shown staves under
  their score-wide addresses, so `flatIndex(for:)` returns nil — and draws nothing of it; brackets are trimmed to the
  shown staves (dropped at one staff unless the style keeps them), part names move to the part's shown staves, and
  tempo marks, rehearsal marks, measure numbers, markers, jumps and voltas move to the first shown staff. Ties across a
  system break, post-pass spanners and the sticky header now find a staff by its address rather than its row.
- **`Score.asksToHideEmptyStaves`** — whether some staff of the score hides while empty under the score's own
  settings, so a host that lets the reader switch hiding on and off can start it on for a score that asks for it.
- **`ScoreViewOptions.revealedStaff`** — where a host's editing caret is (a staff in a measure). The system holding it
  that would hide that staff draws every staff instead, so a caret never sits on a staff the page leaves out; the
  other systems hide as before. It is not part of the layout cache's keys, so a caret moving through the score lays
  out again only the systems it opens or closes.
- **A chord's or rest's manual beaming is honored (`BeamMode`, `Chord.beamMode`).** MuseScore writes `<BeamMode>` when
  a beam is broken or joined by hand (`begin`, `mid`, `end`, `no`, `begin16`, `begin32`); the decoder kept it as
  preserved markup and the layout beamed by the time signature alone. The beam grouping now starts a beam where a chord
  says `begin`, leaves a `no` chord unbeamed, ends after `end`, and carries a beam across a rest marked `mid`, as
  MuseScore's `BeamLayout` does; the encoder writes the mode back where MuseScore does. The MusicXML import sets the
  same mode from `<beam>` (`begin` / `continue` / `end`, and a chord with no `<beam>` amid beamed ones), as MuseScore's
  `computeBeamMode` does, so an imported file beams as its exporter drew it.
- **Notes drawn on the other staff of a part are read, written and drawn (`Chord.staffMove`).** MuseScore writes
  `<staffMove>` (MuseScore 2: `<move>`) on a chord crossed to the staff above (−1) or below (+1) — a right hand's run
  dipping into the bass staff. The decoder kept it as preserved markup, so the notes were drawn on their own staff,
  against its clef, with ledger lines down the page. Now `Part.effectiveStaffMove(_:fromStaff:)` and
  `Score.effectiveStaffMove(of:at:)` give the move MuseScore applies (0 for a move off the part, onto a hidden staff or
  onto a staff of another type), and the layout places such a chord against the target staff's clef and draws it — with its stem,
  flag, dots, accidentals and articulations — on that staff, its stem pointing back toward its own staff; a beam group
  moved as a whole does the same. A beam whose chords lie on both staves is drawn between them, its stems meeting it
  from both sides, centered between the innermost noteheads and slanted as MuseScore's `calculateAnchorsCross` slants
  it (the re-centering MuseScore does for secondary beams stacked on one side is not). A moved chord shares the
  accidental state of the staff it is drawn on; a tie into or out of one still pairs; a staff that receives moved
  notes does not hide as empty; and `Score.filtered(hidingStaves:)` re-expresses a move against the staves it keeps,
  clearing one whose target it removes.

## [4.31.0] - 2026-11-08

### Added

- **`PlaybackTimeWarp.stretchRange` is public** — the stretches a span may have (`0.02 ... 50`), which
  `PlaybackTimeWarp(spans:)` checks. A host that builds a warp from its own timing clamps or merges its spans to it
  instead of keeping a copy of the bounds.
- **A recording track can have a segment table of its own (`PlaybackEngine.setAlignment(warp:segments:trackSegments:)`,
  `SynthBackend.setPlaybackAlignment(warp:segments:trackSegments:)`).** A track whose id is a key of `trackSegments`
  plays from that table, whose source seconds are the track's own file seconds, so its `offsetSeconds` is not applied;
  every other track plays from the shared `segments` at its offset, as before. `setAlignment(warp:segments:)` is the
  call with no tables, so a host that places each track on the timeline on its own can move one track without the
  others. `hasAlignment` counts a non-empty table of a track's own, and the read-ahead and the audio export follow the
  tables. On `SwiftySynthBackend` tracks read through a stretcher group by transposition and table, so equal tables
  share a stretcher pair. A table changed while playing is swapped into its group in place, as the shared table is:
  the stretcher jumps, with its usual crossfade, only where the new table moves what it plays, so a host can push a
  table per pointer event while the user drags a track. Only a change that regroups the tracks — two tracks that
  shared a table no longer do, or a track joins another's — restarts the groups it changes. A backend that does not
  implement the new requirement plays every track from the shared table.

### Changed

- **Windows: a preview right after a pause or stop goes to the synth at once.** `WindowsPlaybackEngine` held a
  preview's messages back until a score player stopped while playing had rendered one more block, because a FluidSynth
  player sent its All Sound Off in that block and cut the preview. A SwiftySynth sequence cuts its voices inside
  `stop()` itself, so the hold (`Shared.scoreStopUnrendered`, `heldPreviewMessages`) only delayed the preview by one
  block and is gone. The probe's `previewRightAfterPause` checks that ten previews in a row still sound.
- **`NOTICE` credits Signalsmith Stretch and Signalsmith Linear**, the MIT-licensed time-stretcher vendored in
  `Sources/CSignalsmithStretch` since 4.23.0, with both copyright lines and the permission notice, so an application
  that ships `SheetMusicAudioSignalsmith` has the notices the MIT License asks it to carry.

## [4.30.0] - 2026-11-07

### Added

- **`nativeRangeBoxFrames(scoreHandle:selectionBytes:)`** (Android JNI, Kotlin `SheetMusicJNI.nativeRangeBoxFrames`) —
  the outline a range selection draws, which Android had no way to draw: for the cached layout, one
  `LayoutSystem.rangeBoxRect(selectedIDs:metrics:)` per system the selection reaches, moved by the system's origin into
  document millimetres, plus `StaffMetrics.rangeBoxLineWidth` once, as a **`RangeBoxFramesCodec`** payload
  (`SheetMusicEditWire`; `lineWidthMm`, then `frames` of `RangeBoxFrameWire` `xMm`/`yMm`/`widthMm`/`heightMm`). It
  takes the `SelectionTintCodec` payload `nativeEncodeDrawProgram` takes, re-addressed past the cache entry's hidden
  staves and expanded the same way, so the box surrounds exactly what the tint lights. The wire sits where
  `:SheetMusicAudioAndroid`'s `editGeometry` codegen scans, so the AAR carries a Kotlin `RangeBoxFramesCodec`. Empty
  when there is no box: an unknown handle, no cached layout, an undecodable payload, or no selected note or rest laid
  out.
- **`nativeSelectionInkFrames(scoreHandle:itemBytes:)`** (Android JNI, Kotlin `SheetMusicJNI.nativeSelectionInkFrames`)
  — where a selected clef or engraved element (a mark) is drawn, so an Android host can hang a control off the glyph
  the reader selected: for the cached layout, `ScoreHitTester.clefHitRects(for:)` for a `.clef` or
  `elementHitRects(for:)` for an `.element`, one rect per place drawn (a hairpin across a system break, a signature and
  its courtesy announcement), in document millimetres, plus `StaffMetrics.sp` once, as a **`SelectionInkFramesCodec`**
  payload (`SheetMusicEditWire`; `spMm`, then `frames` of `SelectionInkFrameWire` `xMm`/`yMm`/`widthMm`/`heightMm`).
  It takes the `ScoreItemIDCodec` payload `nativeEditingCaretFrame` takes and re-addresses it past the cache entry's
  hidden staves the same way — one function both verbs now call. The wire sits where `:SheetMusicAudioAndroid`'s
  `editGeometry` codegen scans, so the AAR carries a Kotlin `SelectionInkFramesCodec`. Empty for an unknown handle, no
  cached layout, undecodable bytes, an item on a hidden staff, any item that is not a clef or an element, or one drawn
  nowhere.

### Fixed

- **The Android mirror edit session reads a pasted range.** `nativeBeginEditSession` built its `ScoreEditSession` with
  the refusing payload reader, so a relayed `.pasteRange` (and the undo after it) was refused with `.noPayloadReader`
  and every Android paste fell into a full resync. The session now reads payloads with `MSCXParser.parse`.
- **`.writeNote` unties the note it writes over.** Typing a pitch over a tied note used to re-pitch it with a bare
  `SetNotePitch`, which kept `tieForward` / `tieBack`; `TiePlanner` pairs ties by rank rather than by pitch, so
  `DanglingTies` saw nothing to seal. The neighbour then never sounded (its `tieBack` suppresses the note-on), and the
  next `.setNotePitch` on either note walked the leftover chain and moved both. The write now removes notehead 0's ties
  at both ends first, in the same undo step and whatever the new pitch — the written note is a new note, as in
  MuseScore. An untied write still plans to the bare command it always did.

## [4.29.2] - 2026-11-06

### Fixed

- **A syllable under a full-measure rest stands under the centered rest, and its offset counts from there**, as
  MuseScore draws it. 4.29.1 drew it at the bar's first column. MuseScore does lay the syllable out at the rest's
  segment (`RestLayout::layoutRest` resets the rest's x, `LyricsLayout::layout` negates it), but relative to the rest,
  and `MeasureLayout` centers a full-measure rest only afterwards — the syllable moves with it. The empty caret of lyric
  entry under such a rest follows (`lyricEntryOrigin` now centers it on `timedElementOrigin`). Spacing is unchanged:
  MuseScore spaces the bar with the syllable still at its segment, as this package already did.

## [4.29.1] - 2026-11-06

### Fixed

- **A syllable under a rest is read, drawn, spaced and saved.** MuseScore anchors lyrics to any `ChordRest`, but the
  MSCX rest decoder left a `<Rest>`'s `<Lyrics>` as preserved markup — kept on save, never drawn — and the MusicXML
  import dropped a rest's `<lyric>` outright.
  - `MSCXRestDecoder` reads `<Lyrics>` into the rest's `Chord.lyrics` (`Chord.decodeLyrics`, shared with chords), and
    `encodeAsRest` writes them back in MuseScore's slot, right after `<durationType>` / `<duration>`. A score that
    already carried them as preserved markup reads them on its next open.
  - Layout draws them at the rest's segment column — under a full-measure rest, the bar's first column, not the
    centered rest, as `LyricsLayout::layout` places them — with the hyphens and melisma rules a chord's get.
  - Spacing treats them as a chord's: a rest's syllable is a demand on its column, and the syllable before it reaches
    to it rather than past it (`nextLyricBearingChord`).
  - The MusicXML import keeps a rest's `<lyric>`s (`addLyrics(…, cr, …)` in MuseScore's import).
  - **The MusicXML import reads a `<lyric>`'s side and `relative-x`**, as `MusicXmlParserLyric::parse` does: above
    for `placement="above"` or, without one, a positive `default-y` + `relative-y`; and a `relative-x` becomes the
    offset's x, at the score's `<defaults><scaling>`, beside the style's y for that side.
  - **Lyric entry reaches rests as MuseScore's does.** `SetLyric` / `SetLyrics` write a rest's syllables (they
    refused a rest). `LyricInputPlanner` advances and steps back to the next chord, or to a rest that already carries
    a syllable on that verse, and passes every other rest (`NotationInteraction::navigateToLyrics`); the new
    `nextCursor(from:in:)` moves the same way without writing, for a host's →. An empty caret under a rest stands at
    its segment column, where the syllable is drawn (`lyricEntryOrigin`).
- **An engraved text's authored `<offset>` replaces its style's position instead of adding to it**, as MuseScore's
  does: a text is laid out at its staff edge and drawn at that plus `Pid::OFFSET`, whose default IS the style's
  position, so a file writes the whole offset once the text was moved. Adding the style's position on top of it
  placed every moved text too far out by that much — a lyric MuseScore wrote at `<offset x="4.16" y="3"/>` (moved
  right along its row) a row's worth below it, staff text 1 sp too high, system text and a tempo marking 2 sp.
  - `LayoutEngine.placedTextPosition` is the one rule, for every text `placedTextOrigin` places — lyrics, staff and
    system text, chord symbols and Roman / Nashville numbers, rehearsal marks, Expression, Sticking, harp pedal
    diagrams and the annotations laid out as staff text — and for tempo markings (`tempoOrigin`).
  - The lyric caret (`lyricLineY`, `lyricEntryOrigin`) and the verse row a moved syllable is recovered from
    (`lyricAnchorCorrectionY`, now given the score's style) follow it.
  - `SetTextOffset` writes the same thing, measured from the side's staff edge; `nil` still restores the style.
  - Marks and jumps already read their offset this way, from the staff edge with no style part, and are unchanged.
  - **A dynamic's authored offset is read at all**, by the same rule: it replaces `Sid::dynamicsPosBelow` (0, 2),
    x and y. Layout ignored it, so a dynamic moved by hand in MuseScore sat at the default.

## [4.29.0] - 2026-11-05

### Changed

- **`WindowsPlaybackEngine` plays through SwiftySynth (`HostedSynth`), the synth the Apple and Android apps use, in
  place of FluidSynth.** Its public API is unchanged; what it sounds like now matches the Mac.
  - Nothing outside the package is linked for playback any more: the `CFluidSynth` system-library target and the
    `libfluidsynth-3` link are gone, so a Windows build no longer passes FluidSynth's include / lib paths and an app
    no longer ships its DLLs or LGPL text.
  - The output level is the Mac's (`windowsOutputGain` 1), about 8 dB below the FluidSynth engine's.
  - The cymbal choke ignores a held sustain pedal, as on the Mac.
  - A metronome count-in keeps its click after an A–B loop wraps to before the count's start: the count-in click
    sequence carries the whole body (`MetronomeSequenceBuilder.countInSequenceWithWholeBody`).
- **`WindowsPlaybackEngine.replaceScore(with:)` keeps the transport, as the Apple engine's does.** Playing goes on
  from the same measure, paused stays paused there, and the loop survives. It used to stop and rewind.
- **`HostedSynth.programSelect` prefetches only when the selection changes.** A host that sends the same program again
  starts no task.
- **SwiftySynth 0.4.2** (exact), the release that builds on Windows again.

### Added

- **`WindowsPlaybackEngine.playPreview(noteIDs:in:duration:velocity:)`**: a tap sounds every note that starts on its
  beat, as one audition, as the Apple engine's does.
- **`MetronomeSequenceBuilder.countInSequenceWithWholeBody(...)`** and **`metronomeTick(forScoreTick:offset:)`**:
  portable, for any one-sequence-per-synth host.
- **`HostedSynth`**: `prepareSequence(smf:)` / `attach(_:)`, `allSoundsOff()`, `resetHostState()`, `activeVoiceCount`,
  `hasSoundFont`, `recordedProgram(channel:)` and `recordedTuning(channel:)`.
- **`HostedSequence`**: `totalTicks`, `isAtEnd` and `isPlaying`. All additive; Android's calls are unchanged.

### Fixed

- **Windows draws a frame's picture.** `DrawCommandWalker` skipped `drawImage`; it now decodes the bytes with WIC
  once per canvas resources (`cd2d_draw_image`, cached by content) and stretches them over the rectangle with
  Direct2D, as `DrawProgramCGRenderer` does on the Mac. Bytes WIC cannot read draw nothing.
- **An edited frame's tiles are redrawn on Windows.** `ScoreSurface.replaceCommands` keyed spans by system index
  alone, so the title block and every frame shared one key and only the first was compared; spans without a system
  are now told apart by their place on the page (`SpanKey`).

### Notes

- The Windows suites that need a General MIDI font are skipped without one: `ChokeTests`, `OnsetPreviewTests` and
  (with `SSM_CALIBRATION=1`) `CalibrationTests`, gated on `SSM_TEST_SF2`. CI does not run them, and does not run
  `SheetMusicAudioWindowsTests` or `SheetMusicRenderWindowsTests` at all (Windows only). They were run on a Windows
  machine for this release.

## [4.28.0] - 2026-11-04

### Added

- **`GraceChord.spanners` and `Spanner.nextGraceIndex`: a slur can begin or end on a grace note.** A grace's slur
  begins are stored on the grace as an ordinary chord's are on the chord, their offsets measured from the parent
  chord's tick, which the grace shares; a slur ending on a grace names it by MuseScore's `<location><grace>` index,
  which `Chord.grace(atMuseScoreGraceIndex:)` and `Chord.museScoreGraceIndex(side:index:)` map to and from a grace
  slot. Both fields are additive with defaults, so no existing call site changes.

### Changed

- **A tie side the MSCX reader still has to drop is reported under a code naming the shape of its tie**, in place of
  the single `mscx.tie.unpairedSide`: `mscx.tie.unpairedSide.crossStaff` (its `<location>` names another staff),
  `.crossVoice` (another voice), `.distant` (a note past the neighbouring chord — over other chords or rests, or more
  bars on), `.noPartner` (the neighbouring chord, where nothing carries the other half), `.grace` (a grace note's tie),
  `.noLocation` (MuseScore 2's `<Tie id>` / `<endSpanner>`, or a `<next>` / `<prev>` without a `<location>`) and
  `.museScore5` (MuseScore 5's `<Tie>` naming its start note by `<eid>`). The message carries the raw `<location>`
  deltas. A host matching the old code exactly should match the `mscx.tie.unpairedSide` prefix instead.

### Fixed

- **A tie into another staff of the part, or past the chords in between, is kept, drawn, played and written back.**
  MuseScore looks for a tie's partner in every track of the part and pairs the two halves it wrote by `<location>`
  however far apart they are, so piano scores carry ties from one hand into the other (`<staves>±1</staves>`: a note
  held across, or a broken chord moved to the other staff whose notes each tie into the chord they sustain into —
  MuseScore's `vtest/scores/tie-4.mscz` and `tie-18.mscz`), and MuseScore 3.02 tied over a hidden rest into the next
  bar. Everything that paired a tie's ends walked one staff, so the reader dropped both halves and the note was struck
  again. `DetachedTies` (Core) finds them by one rule that the reader, layout, playback, `TiePlanner`, the dangling-tie
  pass, accidental visibility and the writer share; the reader takes such a tie only where the file names the same
  partner, and the writer names it with `<staves>` and its true `<measures>` / `<fractions>`. Playback holds the note
  from its first strike to the end of the last note of the tie, across the staves' tracks. The dangling-tie pass now
  looks at every staff of the part, two bars either side of an edit.
- **A MuseScore 5 tie is read.** MuseScore 5 writes a tie once, as a `<Tie>` on its end note whose `<startElement>`
  names the start note's `<eid>`; the reader took that `<Tie>` for a MuseScore 2 tie start on the end note, so the tie
  was lost and the end note's flag dangled.
- **A slur that begins on a grace note is kept, drawn and saved.** The acciaccatura or appoggiatura slurred into its
  principal note is a slur on the grace chord in MuseScore, and it was dropped with `mscx.chord.spannerDropped`
  ("grace-note <Spanner type="Slur"> is not modeled"). It now decodes into `GraceChord.spanners`, is drawn from the
  grace notehead — below the up-stemmed grace, as MuseScore's `SlurTieLayout::computeUp` puts it — and is written back
  with both halves in the right `<Chord>`s and the `<grace>` indices MuseScore pairs them by. It is drawn but not
  selectable: no `SlurID` case reaches a slur stored on a grace. A range copy carries it when it ends in its own grace
  run (the common case) and leaves it behind otherwise; `FormatRhythms` protects its end like a chord's slur. A grace
  slur that reaches another chord is not re-anchored by the bar-structure edits (insert / delete measure, time
  signature, re-time), which keep its offsets as written.
- **A slur that ends on a grace note ends there, not on the grace's chord.** `<next><location><grace>` was dropped with
  `mscx.slur.locationDropped` and the slur re-homed onto the chord the grace belongs to; it is now read, drawn to the
  grace and written back. Over a 615-file MuseScore 4 corpus `mscx.chord.spannerDropped` now fires in 7 files instead
  of 13 (all seven are `HammerOnPullOff`, a different spanner) and `mscx.slur.locationDropped` in 2 instead of 7 (a
  voice hop and a staff hop); over 672 MuseScore 3 files both fall to none, from 4 and 2.
- **A chord-anchored slur whose ends share a tick writes `<next><location/></next>`, not a bare `<next/>`.** MuseScore
  reads a `<next>` without a `<location>` as no begin side at all (`ConnectorInfoReader::readEndpointLocation` keeps
  `Location::absolute()`), so the grace slurred into its own principal — the shape with no offset — would not have
  read back.
- **`SetGraceNotes` keeps the slur on a grace the caller restates.** Graces are matched ignoring their slurs and a
  matched slot keeps its own, so a host that rebuilds the list from what it shows (the wire form carries no slurs) no
  longer strips one when it adds a grace.

- **A PDF whose measure changes clef, key or time keeps that measure's tuplets.** Prepending the clef / key / time
  elements rebuilt the first voice without its tuplets, so the triplets in that measure lost their spans, were written
  as `<durationType>measure</durationType>`, and the `.mscx` the import produced failed to read back
  (`mscx.chord.invalidDurationType`). 36 of a 658-PDF corpus failed this way; none do now.
- **A MuseScore 2 glissando is read, and its end is no longer taken for a tie's.** MuseScore 2 puts a glissando on its
  start note as `<Glissando id="N">` and ends it with the note-level `<endSpanner id="N"/>` a tie also ends with. Every
  such end was read as a tie end, found no partner and was reported as `mscx.tie.unpairedSide`, while the glissando
  itself was kept only as unread markup — neither drawn nor played. An `<endSpanner>` is now a tie end only when its id
  names a `<Tie>`, and the `<Glissando>` decodes like MuseScore 4's. In a 671-file corpus the warning fell from 253
  occurrences in 40 files to 60 in 3 (those three are MuseScore 3 ties that jump a rest).
- **`XMLTreeSerializer` drops the characters XML 1.0 cannot carry** (C0 controls other than tab / LF / CR, U+FFFE,
  U+FFFF). Written raw, a control character from a PDF's text layer made a file `XMLTreeParser` rejected
  (`control character in character data`).
- **Windows: a zoomed-out page keeps its staff lines apart.** The Direct2D walk floored every stroke at 1.5 px, wider
  than a quarter of a staff space below ~3.75 px/mm, so at zoom 25% on a 100% display the five lines merged into a
  gray band and every line read as bold. The floor is now 1.5 px or 0.4 mm, whichever is thinner; at reading sizes
  nothing changes. Android, the web and the RenderPreviews walk keep their fixed floor.
- Windows playback: the FluidSynth reverb now matches SwiftySynth's (the Apple and Android engines) — explicit
  `synth.reverb.*` settings in place of FluidSynth 2.6.1's defaults, whose tail rang about half as long again; every
  0.35–2.5 s window of a measured tail is within 3 dB of SwiftySynth's.
- Windows playback: the metronome and count-in play dry (no reverb or chorus on the click synth), as SwiftySynth's
  click synth does.
- Windows playback: a choked cymbal stops. FluidSynth ignored the render's choke marker and a note-off does not end
  a crash (it releases over ~48 s), so a choked crash rang on; the marker now cuts the channel's voices at that key to
  SwiftySynth's 0.05 s release, in live playback, after a seek, in the count-in and in export.

## [4.27.0] - 2026-11-03

### Added

- **The Android engine bends an audition by the note's microtonal offset**, as the Apple engine does: a clicked
  quarter-tone flat is heard a quarter tone low rather than on the plain semitone.
  `AndroidPlaybackEngine.playPreviewNotes` takes `PreviewNote`s — a note sounding its own pitch is bent by its own
  accidental, read from the score; an explicit pitch (a grace note auditioned through its parent's `NoteID`) by the
  `cents` given with it. `playPreview(notes)` and `playOnsetPreview` bend each note by its own offset. The Windows
  engine still sounds the plain semitone.
- **`NotePreviewPolicy` decides the pitch wheel too** (`begin(voices:bends:…)`, `PreviewPlan.pitchBends`,
  `moveWheel(to:)`, `releaseWheel()`): which channel keeps which offset — one channel carries one wheel, so a beat sounds
  under its last key's, as playback does — and when a bent channel goes back to the center. The Apple engine's own copy
  of that rule moved into it, so both engines run one. `Synthesizer.sendAuditionPitchBend(channel:value:)`
  (`SheetMusicAudioSwiftySynthCore`) sends the bend sensitivity and the wheel for both SwiftySynth hosts.
- **`AndroidPlaybackEngine.JniBridge` gains `previewRoute(…, pitch, cents)` and `previewPolicyBegin(…, voices, bends,
  …)`**, which carry the wheel: the route answers it as a fifth element, and the plan's `pitchBends` say which wheel
  moves where. Their defaults fall to the existing `previewRoute(…, pitch)` and `previewPolicyBegin(…, voices, …)`, so
  a bridge that does not implement them still auditions every note, routed, on the plain semitone. Under them, the JNI
  pair moves together: `nativePreviewRoute` takes `cents`, `nativePreviewPolicyBegin` takes the struck notes' wheels
  (`PreviewBendPairs`), and `nativeSynthPitchBend` is new.

## [4.26.0] - 2026-11-03

### Added

- **`SetElementVisible.slot(of:in:)` resolves the slot that shows or hides a selected mark.** A dynamic, a fermata
  and a breath are addressed by the chord they belong to (`ScoreElementID.anchor`), so a host that wrote
  `SetElementVisible` at the anchor hid the chord and left the mark standing. This answers the mark's own slot — and
  `nil` for a mark written on its chord or note (an articulation, an arpeggio, a tie, …), which carries no flag the
  command writes.

### Fixed

- **A seek past an A–B loop while stopped or paused stays where it was sent** (Apple engine). It snapped to the loop's
  start, so a tap past the section — to set a new B there — sent the cursor back to A, and only a second tap stuck
  (user report). Playing, a seek outside the loop still snaps to its start, and playback started from a cursor parked
  outside the loop still begins at the loop's start, so the section keeps looping. The Android engine already left the
  reported cursor where it was sent; the Windows engine still snaps.
- **A previewed beat whose keys want different microtonal offsets sounds the way playback does** (Apple engine). One
  channel carries one pitch wheel, and the preview bent it to the first microtonal key of the beat, while playback
  leaves it at the last key struck (voice by voice, chord order within each) — so a tapped chord could sound a quarter
  tone away from the same chord played. The preview now takes the last key's offset too, a plain key's center
  included. Sounding each key at its own offset would need a channel per key, in playback as well as in the preview.
- **A range copy carries the breath after its last chord** (`R`, ⌘C / ⌘V). It was dropped, and since a range delete
  takes that breath, cutting a selection that ended on a breath and pasting it lost the breath altogether.
  Copy, paste and `R` now carry it, as MuseScore does, so a cut and paste moves it. A pasted breath that lands on a
  barline closes the bar before it rather than opening the next one, and replaces the breath already at that tick
  instead of standing beside it. The breath on the range's first tick still stays behind: it closes the chord before
  the range.
- **Copying a passage no longer gives its first note the marks of the note before it** (⌘C / ⌘V). A dynamic, fermata,
  chord symbol, sticking, expression text, capo, string tuning, figured bass, symbol or fret diagram on the note just
  ahead of the selection was pasted onto the passage's first note. A mark on the passage's own first note still comes
  along, and `R` was never affected.

## [4.25.0] - 2026-11-02

### Added

- **`SetBreath.current(after:in:)` is public.** It answers the breath `SetBreath(after:)` would replace or remove, so
  a host that reads a breath before writing it (a clipboard copying the selected one) asks the command rather than
  re-walking the voice itself.
- **A preview can strike several notes together.** `PlaybackEngine.playPreview(noteIDs:in:duration:velocity:)` (Apple)
  and `AndroidPlaybackEngine.playPreview(notes:)` sound their notes as one audition: struck together, ended together,
  and cut together by the next preview. The single-note `playPreview`s are that call with one note. The Windows engine
  still strikes one note per preview.
  `NotePreviewPolicy.begin(voices:velocity:isDrum:ringMilliseconds:)` plans it; a `(channel, pitch)` named twice is
  struck once, and an empty list plans nothing and leaves the ringing audition alone.
- **`Score.onsetNoteIDs(of:)`** answers every note starting on the beat a note or rest sits on, in every voice of its
  staff — what a tap on a beat should sound, so a drum part written as hands in voice 1 and feet in voice 2 sounds the
  kick with the cymbal, and a tap on voice 1's rest still sounds voice 2. `AndroidPlaybackEngine.playOnsetPreview(item)`
  sounds it from Kotlin through the same Swift.

### Changed

- **`NotePreviewPolicy` tracks an audition's notes as a list.** `PreviewPlan.supersededVoices` / `voices`,
  `NotePreviewPolicy.soundingVoices`, `endVoices(generation:)` and `silenceVoices()` replace the single-note
  `supersedes` / `voice`, `sounding`, `end(generation:)` and `silence()`, which are deprecated and answer the first
  note. The Android JNI preview-policy entry points take and answer notes packed `channel, pitch` a byte each
  (`PreviewVoicePairs`), and `PreviewPlan`'s wire carries the two lists.
- **`SetBreath` takes a rest as it takes a chord.** It writes, replaces and removes the breath after a rest, as
  MuseScore drops one on any chord or rest (`Rest::acceptDrop` → `ChordRest::acceptDrop`); it used to refuse a rest
  with `wrongElementKind`. A host that offers breaths on notes only keeps gating on its own selection.
- **`DeleteRange` takes the breaths of the slots it deletes.** A breath goes with the chord or rest it follows: every
  breath whose owner the range covers goes — the one after the range's last slot too, and the one at the head of the
  next bar when the range covers the slot ending the bar before — and one whose owner lies outside the range stays.
  A range of nothing but rests still takes its breaths, and the covered slots either side of a taken breath fill as
  one run of rests. Until now every breath was carried over, so a deleted bar kept its breath behind the measure
  rest.

### Fixed

- **`Score.resolveTickInMeasure(for:)` counts a voice's `.locationShift` jogs and measure repeats**, as every other
  walker in the package does (`VoiceElement.cursorAdvance`). It summed chords alone, so a cursor on an element after a
  jog reported a beat the file is not positioned at — and a preview routed by that tick could pick the wrong
  instrument after a mid-score change. `Score.onsetNoteIDs(of:)` measures onsets the same way.
- **A breath written at the head of a bar can be selected, replaced and deleted.** A file can carry a breath ahead of
  a bar's first chord, where it follows the previous bar's last chord — MuseScore's element paste re-homes a
  `<Breath>` by tick and leaves it there, and its reader keeps it. It was drawn, but its glyph had no identity
  (`LayoutElement.breath`'s `anchor` was `nil`), so it could not be selected, and `SetBreath(after:)` on that chord
  could not reach it. The glyph now names the chord ending the bar before — the correction MuseScore's range paste
  makes (`read460.cpp:719`) — and `SetBreath` replaces or removes it through that chord when the chord's own bar has
  no breath after it. A new breath is still written into the chord's own bar. The breath stays where the file put it,
  so drawing, playback and MSCX round-trips are unchanged.
- **A breath after a rest can be selected and deleted.** Its glyph had no identity either — the layout named a breath's
  owner only when it was a chord with notes — so a breath left behind a rest (a cleared bar's, before `DeleteRange`
  took them) could not be selected or removed. It now names the rest, within a bar and across the barline, and a
  bar-head breath after a bar ending on a rest is that rest's.

## [4.24.0] - 2026-10-31

### Added

- **Android `exportAudioFile(…, masterGain:, masterOutputStage:)`.** The export scales the mix — score and click — by
  `masterGain` and shapes it with `masterOutputStage` before the encoder, where live playback applies `setMasterGain`
  and `setMasterOutputStage`, as Apple's export does. Until now an Android export applied no master gain at all. The
  defaults (1, `NONE`) leave the samples exactly as rendered; a host that calibrates its live output passes the same
  gain and stage here.

### Changed

- **swiftysynth 0.4.1.** The SwiftySynth backend renders about 10× faster in a host's unoptimized (Debug) build, so a
  Debug build plays back in real time, with rendered PCM unchanged. Also fixes `SoundFont(data:)` / `MidiFile(data:)`
  reading garbage from a `Data` of 14 bytes or fewer in optimized builds.
- **Android plays through SwiftySynth instead of FluidSynth.** `sheet-music-audio-android` renders score, metronome,
  count-in, note previews and audio export with the synthesizer the Apple backend uses, built with the same settings
  (`SwiftySynthVoicing`), so a SoundFont sounds the same on both and a choked cymbal (`ChokeMarker`) stops on Android
  too. The Kotlin engine's transport, mixer and output are unchanged; the synth and its sequencer live in Swift
  (`SheetMusicAudioSwiftySynthCore`'s `HostedSynth` / `HostedSequence`) inside `libSheetMusicAndroidJNI.so`, rendered
  by one JNI call per synth per output block that allocates nothing. A `file:` SoundFont URI is memory-mapped in place
  rather than copied into the cache. The synth renders at unity gain, as the Apple backend's does; FluidSynth's built-in
  gain of 2.0 (+6 dB) is gone, so the output is quieter until the host calibrates it the way Apple hosts do — through
  `setMasterGain` and `exportAudioFile(masterGain:)`, with `MasterOutputStage.SOFT_CLIP`. FluidSynth, its C++ shim and
  its CMake / Prefab build are gone from the module, and with them the LGPL obligation for apps that ship it.
  **Breaking for Kotlin hosts:** `AudioBackendException.FluidSynthInit` is now `SynthInit`.
- **`SoundFontCache` moved to the new `SheetMusicAudioSwiftySynthCore` target**, with the score and metronome synth
  settings and the choke dispatch the Apple `SwiftySynthBackend` now builds through.

## [4.23.0] - 2026-10-31

### Added

- **`PlayedMeasure`, `PlayedMeasures.make(score:)` and `PreparedPlayback.playedMeasures`.** Every measure as playback
  plays it, repeats and jumps unrolled, with its pass number, its start and end on the transport's seconds at the
  notated tempo, the transport second of each click beat in it, and its length in click beats (0.5 for an eighth-note
  pickup in 4/4), so a host can turn its own alignment into a time warp over the transport clock. A host can build one
  field by field too, for its own tests.
- **`PlaybackTimeWarp`.** A host can stretch the score's playback to an external timing: a list of spans on the
  transport's seconds, each saying how long it must last at 100 % rate, with the sequencer speed following per span.
  A span stretched to under 0.02 or over 50 times the notated speed is rejected as `.invalidSpan`.
- **`RecordingPCMCache` and `MappedRecording`.** Recordings are decoded once into an Int16 stereo PCM cache file that is
  memory-mapped for playback, so long recordings cost address space rather than resident memory. `PlaybackEngine`
  asks for the pages each recording plays over the next two seconds ahead of the render thread — while playing, and
  at once after a seek, a loop wrap or a new alignment or track list — so a page dropped under memory pressure is
  asked for again before the render thread reaches it, rather than when it does.
- **Tempo and transposition keep a recording's pitch and timing (`RecordingStretcher`, `RecordingStretcherFactory`,
  `SwiftySynthBackend(sampleRate:stretcherFactory:)`, the `SheetMusicAudioSignalsmith` product).** Away from 100 %,
  or with a track transposed, a recording is read through a time stretcher instead of being sped up or slowed down
  with its pitch: Signalsmith Stretch (MIT), behind a protocol so another stretcher can replace it.
- **Recordings on the SwiftySynth transport (`SynthBackend.setRecordingTracks(_:)`,
  `setPlaybackAlignment(warp:segments:)`, `RecordingTrackRender`).** `SwiftySynthBackend` mixes mapped recordings into
  its own render, read at the position its transport is at, so they stay locked to the synthesized parts and the click;
  an alignment change applies while playing, from the next synthesizer block, without stopping or seeking it.
- **Recording tracks on `PlaybackEngine` (`RecordingTrack`, `setRecordingTracks(_:)`,
  `setRecordingMix(id:volume:isMuted:isSoloed:)`, `setAlignment(warp:segments:)`, `hasAlignment`).** Recordings mix
  with the score at their strip's volume and mute, on one solo bus with the instrument strips (the click stays off it),
  follow the reader's transposition, take an alignment while playing without stopping it, and a gain change ramps
  instead of clicking. A track that keeps its id and file keeps its mapping across `setRecordingTracks(_:)`, so a
  change of mix never restarts a recording read through a stretcher. With an alignment set, `currentTimeSeconds`,
  `currentTimeSecondsContinuous`, `totalTimeSeconds`, `seek(toTimeSeconds:)` and `skip(by:)` speak the recording's
  warped seconds, repeats played out. `notatedTimeSecondsContinuous` stays on the notated timeline for what is drawn against the score, and
  `notatedSeconds(forReportedSeconds:)` / `reportedSeconds(forNotatedSeconds:)` convert between the two clocks (a
  notated second in a repeat reports at its first pass). The tracks and the alignment belong to the host and survive
  `prepare(score:)`: a host switching scores clears them.
- **Exports include recordings and follow the alignment (`exportAudioFile(…)`).** Through an injected backend the
  file carries the recordings at their strips' mix, on the same solo bus as live, and follows the alignment — a warped
  score or range lasts its warped length. An export's count-in (`countIn: true`) follows it too: under a warp it
  counts at the speed of the measure it counts into, as live.
- **The cymbal choke (`ChordArticulation.Kind.chokeCymbal`, `ChokeMarker`,
  `MidiRenderer.render(score:emittingChokes:)`).** The choke mark is modeled, drawn (SMuFL `pictChokeCymbal` after the
  note, at the upper right of the chord's top notehead as Weinberg / PAS print it, with room made for it in the
  spacing; MuseScore draws the same file's mark above the chord), read and written in MSCX as `<Articulation><subtype>pictChokeCymbal</subtype>`
  (a file that already carries it, decoded as `.unknown` until now, becomes the kind with no migration), and read from
  MusicXML's `<other-articulation smufl="pictChokeCymbal"/>` and `<other-technical smufl="pictChokeCymbal"/>`. It
  plays as "stop at the end of the written value": the playback render and the audio export put `ChokeMarker` (CC
  110, value = key) at the note-off of each choked tie chain — on a drum kit (`Instrument.useDrumset`) for the chord's cymbal keys only
  (`ChordArticulation.Kind.chokedCymbalKeys`), on a pitched staff for every note — and `SwiftySynthBackend` turns it
  into `Synthesizer.choke(key:on:)`, so the cymbal stops within 50 ms. The SMF export (`render(score:)`) carries no
  marker. AUMIDISynth and the Android FluidSynth engine ignore the controller and play the mark as written for now.
  Splitting a drum chord sends the choke only to the parts holding a cymbal. Requires swiftysynth 0.4.0
  (`Synthesizer.choke(key:on:)`).

### Changed

- **A line break on a score's last bar justifies its last line.** The short line a piece ends on is otherwise left at
  its natural width (`lastSystemFillLimit`); a break on the last bar comes before nothing, so it now asks for the full
  line a break leaves on every other line. Only while the layout honors the break (`LayoutBreakPolicy`): a reflow that
  ignores system breaks still leaves the line short, and a frame after the last bar does not count. A section's last
  line is unchanged. MuseScore does not read a last-bar break this way; it keeps the break and draws the line by its
  fill limit alone.
- **Format Rhythms writes no dotted rest where the beat is undotted.** In 2/2, 2/4, 3/4, 4/4, 5/4 and 3/8 a rest is
  spelled without dots — an eighth and a sixteenth rest from beat 4 stay two rests, and a dotted rest already in the
  score is written out; where units group in threes (6/8, 9/8, 12/8, and the group of three in 5/8 and 7/8) a rest may
  still take one dot, for the dotted beat. `RhythmSpellingPolicy.museScore` keeps MuseScore's one-dot cap everywhere.
- **Format Rhythms shows a weaker beat a 16th syncopation hides.** In simple time, a note that starts and ends off the
  beat and crosses beat 2 or 4 (the middle of 2/2) with an end finer than the half beat now splits at the beat: a
  `16th~16th` tie across beat 4 stays a tie instead of becoming an eighth, and a written 16th–8th–16th is tied across
  the beat. On the half-beat grid nothing changes (8th–quarter–8th, merged or written, stays), nor for a note with an
  end on a beat, which the dot level decides as before. A note written as one dotted half beat (a dotted eighth in
  x/4, as in 3+3+2 and 2+3+3) is kept as written and never created by a merge. MuseScore's reading is unchanged.
  `midBarSyncopations == .allow` selects MuseScore's reading for both changes, so `.museScore` intents replay as before
  and the edit wire is unchanged.

### Fixed

- **A score's own `lastSystemFillLimit` decides whether its short last line is justified
  (`ScoreStyle.lastSystemFillLimit`).** The limit was fixed at MuseScore's default 0.3, so a score that set it to 0 —
  every last line justified — had its last line drawn short. It is read from `<Style>` and the tag is kept as written.
- **Playing or exporting from the measure after a repeat starts on that measure.** `SwiftySynthBackend` backed a seek
  off half a tick on the notated clock and then projected it onto the unrolled one, which put the downbeat after a
  backward jump at the end of the earlier pass: in `|: A :| B`, play-from-B replayed A's repeat first. A seek now
  projects the onset and backs off on the unrolled clock. An export through an injected backend also never handed its
  offline instance the unrolled time map, so a range after a repeat began wherever the sequence played at the range's
  notated second. And `UnrolledTimeMap` compared a notated instant against each measure-play's end rebuilt from
  running sums, which with a tempo change before the repeat could round one ULP past the next measure's start; the
  downbeat after the repeat then projected a whole pass early (480 of 40 401 integer tempo pairs from 40 to 240 BPM).

## [4.22.1] - 2026-10-30

### Fixed

- **(Android) An M4A or MP3 export no longer hangs at its end.** When the codec held every input buffer as the export
  finished, `AacM4aEncoder` and `Mp3MediaCodecEncoder` waited for the end-of-stream output before they had queued the
  end-of-stream input, and `exportAudioFile` never returned (seen on a Pixel 8a: the file stopped growing with no
  `moov` box and the call spun in `dequeueOutputBuffer`). A full codec is now drained without that wait until the
  end-of-stream buffer goes in.

## [4.22.0] - 2026-10-30

### Added

- **`CountInBeats.Result.preRollSeconds(division:)`** — how long the count-in's pre-roll lasts on the sequence clock
  (rate 1): `preRollTicks` at `microsecondsPerQuarter`, the whole-BPM tempo every pre-roll sequence is seeded with.
  It is the one conversion every engine and host reads; at a playback rate other than 1 the output lasts this divided
  by the rate.

- **`UnrolledTimeMap.unrolledLength(of:)` and `UnrolledTimeMap.measurePlays`** — how long a timeline plays with its
  repeats and jumps (the end of the last measure-play, or the notated length without a repeat plan), and every
  measure-play with its start and duration on both the unrolled and the notated clock.

- **(Apple) `PlaybackEngine.exportAudioFile(…, countIn:)`** — an export can count in, as live playback does:
  `countIn: true` puts the count `play(from:in:countIn:)` plays from the range's start in front of the music, on both
  the AUMIDISynth pipeline and an injected backend's offline instance. The clicks sound at the metronome strip's
  volume whatever the metronome toggle says, and the file grows by `preRollSeconds(division:)` divided by the export's
  rate. A start with no count-in exports as `countIn: false`, which stays the default. The Apple example app's export
  sheet gains a Count-in toggle.

- **`AndroidPlaybackEngine.exportAudioFile(…, countIn = true)`** — the Android export can count in too, with the
  count live playback plays from the range's start: the shared count-in click sequence on the metronome's transport,
  with the score held for exactly the pre-roll's length of output (`CountInWire.totalSeconds` divided by the rate).
  The clicks sound whatever the metronome toggle says. A start with no count-in exports as `countIn = false`, which
  stays the default. `countIn` sits before `progress`: named arguments and a trailing `progress` lambda compile as
  before, but a call passing `progress` as the fifth positional argument no longer does — name it.

- **`FontMetrics.withProvider(_:operation:)`** — runs a computation with a font-metrics provider of its own: every
  `FontMetrics.provider` read the task makes (layout, the draw program's encoding, a PDF writer's chrome, drawing)
  answers from it, and the process-wide provider is never touched. Task-local, so child tasks inherit it and other
  threads do not. It is how a host lays one computation out with other metrics than its views use.

- **`fontMetricsTableProvider(_:)` is public** (SheetMusicPages) — the provider `installFontMetricsTable(_:)` installs,
  made without installing it, for use inside `withProvider`. Its doc states what it answers for what the table lacks:
  the stub for a missing face, the stub's per-character estimate for a missing character, and Edwin as the drawn face
  of every text face that is not Bravura.

- **`ScorePages.encodedDrawProgram()`** (SheetMusicPages) — the pages a host computed, as the encoded draw program the
  same release's Kotlin `DrawProgramReader.decode` reads: every page in one payload, byte for byte what the Android
  Reader's `nativeComputeLayout` returns for the same score and options when there are no page margins. It is how an
  Android host lays out in its own Swift code — `ScorePages.compute` inside `FontMetrics.withProvider`, which a JNI
  entry reading the library's process-wide metrics cannot see — and draws the result in Kotlin
  (`drawScoreCommands`). The bytes are fixed when `compute` returns; encoding them measures nothing.

- **`ScorePages.systemCommandRanges(onPage:)`** (SheetMusicPages) — each system's run of a page's draw commands, for a
  host that draws one system at a time: in command order and covering the page's commands exactly, each run with the
  system's index in `document.systems`, or `nil` for the title block and a box between systems. A run replayed alone
  from the draw program's default state paints what the whole page paints there.

- **(Apple) `TitleFrameLayerBuilder.build(frame:images:width:height:)` is public** (SheetMusicUI) — the layer tree of
  a box's content, the title block with `LayoutDocument.titleImages` or a frame between systems with its own, for a
  host that draws a box outside `ScoreView`. It resolves every outline at the call, in the face the current
  `FontMetrics.provider` draws it in, so a tree built inside a `withProvider` scope keeps Edwin after the scope ends.

- **(Apple) `SheetMusicFonts.portableMetricsTableURL` and `SheetMusicFonts.bravuraURL`** — `SheetMusicLayoutApple`
  now bundles `sheet-music-styled.smft`, the portable table Android and Windows lay out with, so an Apple host can lay
  a computation out exactly as those platforms do (`fontMetricsTableProvider` inside `withProvider`); `bravuraURL` is
  the bundled `Bravura.otf`, the music-face bytes `ScorePDFFonts(smufl:…)` embeds. Either is `nil` when the host's
  copy of the module's resource bundle lacks the file — a stale incremental embed, which a clean build of the host
  replaces; a host missing the bundle altogether traps in `Bundle.module` on the first read instead.

- **(Apple) Under a non-CoreText `FontMetrics.provider` the Apple renderers draw every text in the provider's
  `renderingTextFont`** — Edwin under the portable table — so a layout the table measured is drawn in the faces it
  was measured in. The renderers read whichever provider is current when they draw: one scoped with `withProvider`,
  or one installed process-wide. That covers the styled texts (`ResolvedTextStyle`, which took each style's raw face),
  the system-semibold labels (tuplet numbers, volta labels, the Canvas's measure numbers and staff names) and the
  title block's system face, on the CALayer tree and the Canvas alike. CoreText output is unchanged.

- **(Android) `Canvas.drawScoreCommands(commands, pxPerMM, fontProvider, originXPx, originYPx, clipPx, styledText)`**
  — replays a draw program onto an `android.graphics.Canvas` outside Compose, such as one backed by a `Bitmap`:
  document millimetre (x, y) lands at pixel (originXPx + x·pxPerMM, originYPx + y·pxPerMM), `clipPx` (canvas
  pixels, before the origin shift) bounds the ink, and the canvas's save stack is restored on return. It is the
  renderer `ScoreCanvas` draws with, and `ScorePdfExporter` now replays each PDF page through it, so there is one
  code path. All but the first three parameters are defaulted.

- **(Android) `StyledTextTypefaces` and `bundledStyledTextTypefaces(context)`** — real bold, italic and bold-italic
  text faces (the bundled `Edwin-Bold.otf`, `Edwin-Italic.otf` and `Edwin-BdIta.otf`). Passed as
  `drawScoreCommands(…, styledText = …)`, styled runs draw in them instead of synthesizing bold and italic from the
  text face, which is what a layout measured with `sheet-music-styled.smft` needs. Without them the output is
  unchanged.

- **`RevoiceDrumStaff`, `RevoicePreview` and `EditIntent.revoiceDrumStaff(staff:assignments:policy:)` (wire index
  95).** Re-voices a drum staff by pitch as one undo step: every note moves to the voice its pitch is assigned, so a
  staff converts to one voice or to hands and feet (kicks and pedal hi-hat in voice 2). A bar already in the target form
  is not touched, a rest-only voice beyond the target's count goes, and a bar that cannot be converted without changing
  what plays is left as written. `RevoiceDrumStaff.preview(in:)` reports which bars it would rewrite and which it would
  leave, so a host can tell the user. A mark that only draws (the open and closed hi-hat signs, say) goes to the lowest
  part when a chord splits, where one that changes how a note plays goes to every part. The intent resolves to
  nothing to apply when no bar needs re-voicing.

### Fixed

- **(Android) An audio export of a score with repeats or jumps no longer stops at the notated length.** The export
  range stayed in notated ticks while its player runs the unrolled sequence; both ends are now mapped onto the
  player's clock, the score's end to the unrolled total. A region that stops short of the score's end ends at its
  mapped start plus its notated span, as the live A-B loop plays it, so a region spanning a repeat exports one pass.
  Apple and Windows range exports still end at the first occurrence of the notated end, a known divergence for a
  range spanning a repeat; whole-score exports agree.
- **(Apple) An audio export of a score ending on D.C. / D.S. al Fine (or al Coda) no longer runs past the music with
  silence.** The export mapped the notated end of the score onto the unrolled clock, which lies after the last
  measure-play when the music stops at the Fine; it now ends where the last measure-play ends.
- **(Apple) A SwiftySynth count-in waits out the whole count at any playback rate.** The metronome transport plays the
  pre-roll at the playback rate, but `SwiftySynthBackend.play(afterCountInSeconds:)` held the score for the
  sequence-clock length, so at half speed the music started half way through the count. The hold is now
  `seconds / rate` of output, and `SynthBackend.play(afterCountInSeconds:)` documents `seconds` as sequence-clock
  time.
- **The count-in's length is measured at the tempo its clicks play.** The Apple engine's backend hold and the web
  `countInSeconds` converted the pre-roll at the unrounded start tempo, while the count sequence plays at that tempo
  rounded to a whole BPM — at 92.5 BPM the count lasts 2.581 s, and the music came in 14 ms behind it. Android's
  `CountInWire.totalSeconds` and beat offsets carried the same error, though its live count hands over by tick and
  reads the total only as a timeout. All of them now read `preRollSeconds(division:)`.
- **(Apple) `PlaybackEngine.replaceScore(with:)` no longer rebuilds the synth when only a strip's own mix changed.** A
  part's level, sound, mute, solo or name in the score — what a mixer's "save to score" writes — counted as a new
  channel layout, so the swap re-prepared and the SwiftySynth backend reloaded its SoundFont, cutting playing music
  for as long as that took (49–76 ms with GeneralUser GS). Such a swap now stays in place
  (`PlaybackChannelLayout.hasSameChannels(as:)`), and the mixer takes each setting the score changed while keeping
  the listener's others (`takingChangedDefaults`), so `.swappedInPlace` no longer means the mixer is untouched: a host
  with its own layer of mixer settings re-applies it after either outcome. Strips added, removed or moved to another
  channel, and a part that becomes a drum kit, still re-prepare. The Windows and Android engines decide as before.

### Fixed

- **A PDF whose engraving is outlined into paths is read as an image.** A purchased PDF re-saved through macOS
  Preview, or a print driver that converts text to outlines, carries staff lines, stems and filled notehead shapes
  but not one glyph, and the raster fallback only read pages with no vector content at all — so such a page was read
  as a skeleton of empty measures and the import failed. The fallback now reads every page the vector walker found no
  classified glyph on, and drops that page's vector paths and curves instead of merging them, since they are the same
  ink in another frame. Pages with music glyphs, and every parse without `omrTileClassifier`, are unchanged.
- **A percussion clef read inside a pitched system no longer turns the whole part into a drum staff.** On a page read
  as an image, the detector can take an end-repeat barline's two thick strokes for a percussion clef, and one such
  clef anywhere made `staffIsPercussion` remap every note of the part to drum keys. A percussion clef inside a
  raster-read system that did not open with one is now dropped; a real drum staff opens every system with its clef.
- **A MusicXML file whose title straddles byte 256 loads.** `ScoreLoader.sniff` tells mscx from MusicXML by the root
  element in the first 256 bytes, and decoded them as strict UTF-8 — so when a multibyte title near the top of the
  file (music21 and MuseScore both write `<work-title>` there) was cut mid-character, the decode returned nil and a
  valid file was refused with `bridge.scoreFormat.unrecognized`. The root names are now matched as bytes.

## [4.21.0] - 2026-10-26

### Fixed

- **A note after a tie over the barline restates its accidental, as MuseScore does.** A note tied into a bar carries
  its alteration without drawing it, so the reader has not seen that alteration written in the new bar — but both the
  layout's suppression pass (`Score.suppressingRedundantAccidentals()`) and the editor's renotation
  (`MeasureAccidentals.renotationCommands`) counted the tied note as if it had, so an F♯ later in the bar after a
  tied-over F♯ drew no ♯, and an F♮ after a tied-over F♮ under D major drew no ♮. A tied note that draws no accidental
  now marks its line the way MuseScore's `TIE_CONTEXT` does, and the next note on the line restates its accidental
  even when the alteration is the same; the note after that is covered by the restatement as usual. A tied note that
  shows its own accidental (a user-forced one) marks nothing, and neither does a tie inside one bar. A score saved by
  MuseScore with such a restated ♯ now shows it, where the layout used to hide it.
- **A tied note follows MuseScore's tie rule for its own accidental.** A tied note spelled like the note it is tied
  from draws no automatic accidental — the tie carries the alteration, and MuseScore takes such a glyph off
  (`Chord::cmdUpdateNotes`) — so an imported score that stored one on the far side of a tie no longer shows it, and
  renotation takes it off too. A tie that changes the spelling (F♯ held on as G♭) is a new note to the eye: renotation
  now gives the tied note its own accidental, where it used to leave every tied note's glyph alone. The note a tie
  comes from is found the way playback pairs ties (`MeasureAccidentalWalk.tieStartTPCs`); a tied note whose start
  is a grace note keeps the glyph it has.
- **Grace notes take part in the bar's accidentals, in MuseScore's order.** Both passes read a chord's grace notes
  before it, then the chord, then its grace notes after (`Chord::cmdUpdateNotes`): a grace note's accidental now
  covers the note it leads into, a redundant one on the grace itself is suppressed, renotation keeps a grace note's
  glyph true like any other note's, and a letter key reads the grace notes earlier in the bar. They used to be left
  out of the state entirely, so a C♯ grace before a C♯ drew two sharps and a D♯ grace written with no glyph stayed
  without one. The parity edit-replay golden's fingerprint after step 43 (a D♯4 acciaccatura) moves accordingly.
- **A letter key after a tie over the barline writes the key's spelling.** `MeasureAccidentals.plannedPitch` /
  `plannedConcertPitch` read the alteration in force through a note tied into the bar, so the letter F after a
  tied-over F♯ in C major wrote F♯ with no glyph. It now skips a tied note that draws no accidental of its own, as
  MuseScore's `Measure::findAccidental` does, so the letter writes F♮ and renotation gives it its ♮.
- **Two notes of one chord on the same line at different alterations both draw their accidental.** With F and F♯ in
  one chord, the F drew no ♮ where C major already reads F natural, and an F♯ after an earlier F♯ in the bar drew no ♯
  when its chord also held an F — so the two noteheads on one line could not be told apart. Both passes now keep the
  glyph of a note whose chord holds another on its line at a different alteration, as MuseScore's `hasAlteredUnison`
  does; the bar's state is left as it was. The pitch-and-tpc spelling the two passes each carried is now one
  (`AccidentalLineState.spelling`).
- **A MusicXML tuplet is a tuplet.** The import shortened each member by its `<time-modification>` and made no
  `Voice.tuplets` entry, so the page showed no bracket or number, and a MuseScore save wrote every member as a bare
  fraction (`<durationType>measure</durationType><duration>1/12</duration>`), which MuseScore opens as whole notes.
  Members now group into tuplets as MuseScore's import groups them (`MusicXmlTupletState`): a tuplet starts at
  `<tuplet type="start">` or at the first modified note without one, and stops at `<tuplet type="stop">`, at a note
  whose time is not modified, at the next start, when an unmarked one is full (by `<normal-type>`, or the smallest
  member's value) or at the bar line. A tuplet stopped short is padded with a rest and what follows moves after it, as
  MuseScore pads it (`missingTupletDuration`); a rest two thirds as long as its `<type>` — Encore's unmarked triplet
  rest — keeps its `<duration>` and counts as 3:2, where it used to take its type's full length and overfill the bar.
  The ratio is kept as written (6:4), a two-note tremolo's 2:1 makes no tuplet, and the start mark's `bracket`,
  `show-number` and `placement` set `Tuplet.appearance`. A note whose ratio differs from the open tuplet's starts its
  own, where MuseScore would count it into the open one. Reading the MusicXML again makes the tuplets; a score already
  saved from an earlier import keeps its members as bare fractions.
- **A saved tuplet keeps its `<baseNote>` when a `<Beam>` precedes its first note.** MuseScore writes a beam the user
  changed between `<Tuplet>` and the tuplet's first note, so the tuplet's range opened on that preserved `<Beam>`, and
  the encoder, looking for the unit only at the range's first element, wrote no `<baseNote>` — MuseScore 3 crashes on
  such a tuplet and MuseScore 4 cannot measure it. The unit now comes from the first chord or rest in the range.
- **A MusicXML bar shorter than its time signature keeps its length.** The import gave no bar an `actualLength`, so
  a pickup or a short bar was laid out and saved as a full one. A bar now takes MuseScore's length — the longest part's,
  rounded to whole 128ths (`determineMeasureLength`) — and keeps it as `actualLength` (MuseScore's `len`) where it is
  not the time signature's. The measure clock now moves by a note's `<type>`, dots and `<time-modification>` rather
  than its `<duration>`, as MuseScore's `checkTiming` does, so a file whose `<duration>`s are a little off no longer
  places its directions, or measures its bars, by them.
- **A MusicXML accidental the key already implies stays drawn.** The import read every written accidental as
  `auto`, so a courtesy flat under a key with that flat was the redundant glyph `suppressingRedundantAccidentals`
  hides — gone from the page and from a MuseScore save. A written sharp, flat or natural whose alteration is the
  key's on its line is now a `user` accidental, as MuseScore's import makes it (`markUserAccidentals`), unless an
  earlier note of the measure on that line took an accidental the key does not imply.
- **MusicXML bar lines and repeats land where MuseScore puts them.** An end bar line went into whichever voice wrote
  the measure's last note, and a bar line inside the measure at the end of that voice; both now go into the first
  voice, the inner one at its own tick. A repeat was set on every staff of the part that wrote it and is now the
  measure's, kept on the score's first staff as the model keeps every repeat (`SetRepeatBarLines`). Only a
  light-heavy backward or heavy-light forward bar line — or a repeat with no style — is a repeat, as in MuseScore's
  `determineBarLineType`: a light-heavy repeat end no longer adds an `end` bar line of its own, and another style with
  a repeat draws that style and repeats nothing. `<repeat times>` is the end repeat's count (it was always 2),
  `heavy-heavy` is MuseScore's `double-heavy` (it was `heavy`), a light-heavy bar line away from the end is `end`
  (it was `final`, no MuseScore type), and a style MuseScore does not read makes no bar line.
- **A stem direction a file sets is drawn.** The layout chose every stem itself, so a MuseScore score's flipped
  stems and a MusicXML `<stem>` came out the other way, and so did the beams, articulations and tuplet brackets that
  follow them. The model now holds a chord's direction (`Chord.stemDirection`, MSCX `<Chord><StemDirection>`) and a
  beam's (`Chord.beamStemDirection` on the chord that leads it, MSCX `<Beam><StemDirection>`), and the layout follows
  MuseScore's order: a chord's own direction beats its voice's side unless a beam holds it; a beam's beats every
  rule, then the voice's side, then the first member that sets its own. A two-note tremolo's chords share the
  first one's direction, or else the second's (`TremoloLayout::calcIsUp`). The MusicXML import puts a note's
  `<stem>` where MuseScore's does (`handleBeamAndStemDir`): on the beam when the note begins one, on the chord when no
  beam holds it. `<stem>none</stem>` is not read yet.
- **A two-note tremolo lasts as long as it is meant to, and MusicXML tremolos are read.** MuseScore writes a two-note
  tremolo's chords twice as long as they last — `<durationType>half</durationType><duration>1/4</duration>` — and the
  decoder took the written half as the length, so MuseScore's own pair of halves sounded a whole and overfilled its
  bar. `Chord.isWrittenDoubled` now says a chord is written twice its `duration`: the decoder reads such a pair with
  its true length, the layout draws it by `Chord.drawnDuration` (heads, flags, beams, dots) and the encoder writes
  both back. `SetTremolo` doubles and restores both chords' written value as it makes and breaks a pair, as
  MuseScore's `Chord::setTremoloTwoChord` does, so two quarters under the tremolo draw as halves and still fill a
  half. The MusicXML import reads `<tremolo>`, which it ignored: one on a note alone becomes its tremolo, and a
  start and stop become a pair written doubled, the tremolo's 2 taken out of a tuplet's time modification as
  MuseScore takes it (a triplet written 6:2 is 3:2). A score saved before keeps its pairs as they were written —
  a pair saved without a `<duration>` still lasts its written value. The parity replay's step 46, which makes a
  two-note tremolo, has a new fingerprint for it.
- **A MusicXML pickup is left out of the bar numbers.** A `<measure implicit="yes">` was numbered like any other, so
  every bar after a pickup carried a number one too high. A measure any part calls implicit is now `irregular`, as
  MuseScore's import makes it (`setIrregular`). A measure number the file skips or repeats still restarts nothing:
  the model has no per-measure number offset (MuseScore's `noOffset`).
- **MusicXML accidentals read as MuseScore reads them.** The import knew five names and dropped every other
  `<accidental>`, and ignored its attributes. It now takes MuseScore's whole table (`musicXmlString2accidentalType`):
  quarter tones, arrows, slashes, commas, triple sharps and flats, `sori` and `koron`, and `other` with a `smufl`
  glyph from the sets MuseScore reads; `natural-sharp` and `natural-flat` are the plain sharp and flat, as there. A
  cautionary or editorial accidental is `user`, in parentheses or brackets as MuseScore puts them unless the file
  says `parentheses="no"` or `bracket="no"`, and `parentheses="yes"` / `bracket="yes"` bracket any accidental. A
  microtonal accidental is always `user` (`markUserAccidentals`). An accidental's color and cue size are not read.
- **A bar line inside a bar no longer takes the bar's end line away, and a hidden end bar line hides it.** The layout
  drew the usual end line only when no voice held a bar line anywhere in the bar, so a dashed line in a bar's middle
  — a MuseScore score's mid-measure `<BarLine>`, or a MusicXML `location="middle"` one — left that bar with no end
  line; and it ignored a hidden bar line when deciding, so a hidden end bar line got a plain visible one drawn in its
  place, where MuseScore draws nothing. Only a bar line after a voice's last chord or rest now ends the bar, hidden or
  not.
- **MusicXML `none`, `tick` and `short` bar lines are MuseScore's.** `none` made no bar line and is now a hidden
  normal one, as MuseScore makes it; `tick` and `short` kept their names as subtypes MuseScore does not have, which a
  MuseScore save wrote and MuseScore read as plain bar lines. They are now normal bar lines carrying the
  `<spanFromOffset>` / `<spanToOffset>` MuseScore gives them (`createBarline`), so a save opens in MuseScore as a tick
  or a short bar line; ssm still draws them across the whole staff. A score that ends on one of the three ends on a
  plain bar line instead, as MuseScore's import ends it.
- **A tremolo is saved the way MuseScore saves it.** The encoder wrote every tremolo under MuseScore 3's name
  `<Tremolo>`, a MuseScore 4 save included, and wrote a two-note tremolo on both of its chords, where MuseScore 3 and
  4 write it on the first alone and pair it with the next chord as they read it. A MuseScore 4 save now writes
  `<TremoloSingleChord>` / `<TremoloTwoChord>`, a MuseScore 3 save `<Tremolo>`, each on the first chord only. A file
  saved before, with the copy on the second chord, still reads as one pair.
- **Every MusicXML creator is a meta tag.** The import kept a `<creator>` only when it was the composer, lyricist or
  arranger; MuseScore names a meta tag after any creator's type, so a `poet` or an `editor` now comes in too. A creator
  with no type is still the composer. MuseScore's testTremolo, whose poet showed it, now compares against the `.mscx`
  MuseScore 4.7.4 writes, its one- and two-note tremolos included.

## [4.20.0] - 2026-10-24

### Added

- **A measure repeat is a slot, as MuseScore's `MeasureRepeat` is a `Rest` of its bar's length.** The `%` sign now
  advances its voice's cursor by the bar it stands for, so `Score.voiceElements(in:)` takes it into a range,
  `Score.items(inRangeFrom:to:)` names it as the bar's rest (so a range selection over its bar is lit and boxed), the
  `ElementNavigator` walk stops on it, and the layout names it as the bar's rest: `LayoutElement.measureRepeat` carries
  a `restID`, a click on the sign hit-tests as `.rest`, and `LayoutElement.restSlot` answers for a rest and a sign
  alike. A rest the first voice of a group's bar holds under the sign is never drawn and the walk passes it
  (MuseScore's `skipMeasureRepeatRests`) — in every bar of the group, since MuseScore anchors a 2- or 4-bar group's
  sign in a middle bar, and in a bar holding the sign beside a stray rest.
- **Deleting a sign dissolves its group** — `.delete` on it, and a range delete covering it — back into measure rests,
  from the group's first bar (`Score::deleteItem`).
- **A measure repeat travels through ⌘C / ⌘V and `R`.** A group the range covers whole is carried beside the copied
  material and formed again where it lands on a barline over bars as long as its own; misaligned, it lands as rests.
  A destination group the paste or duplicate writes into is dissolved first. `Score.clipboardDocument(for:)` keeps a
  sign by its tick, as it keeps a rest.
- **Line spanners are selectable**: a trill, a vibrato, a text line, a palm mute, a let ring, a gradual tempo change
  and a guitar chord-text line now name their slot (`ScoreElementID.spanner`), which `RemoveSpanner` takes.
- **An arpeggio, a chord line and a tremolo are selectable** — `ScoreElementID.arpeggio`, `.chordLine` and `.tremolo`
  (wire choices 16–18), the matching `ScoreHitTarget` cases, and removal through `SetArpeggio` / `SetChordLine` /
  `SetTremolo` with nothing to write. A tremolo's bars are hit ahead of the stem they cross, as a beam's are.
- **`EditIntent.removeSlur(SlurID)`** (wire index 93) — the one slur a selection names, where `removeSpanner(kind:
  .slur)` takes every slur of a chord.
- **`LayoutMeasure.measureRepeatRests`** — the rests a measure-repeat group's bar holds under its sign, which nothing
  draws. A range on one (what a click in a group bar the sign does not stand in selects) now draws its box across the
  bar, as a measure rest's does; it drew nothing.
- **`MeasureRepeatGlyph.inkRect` / `numberRect` / `numberCenter` / `drawnRect` / `numberCodepoint`** — where a sign's
  ink and its bar count sit around its layout origin (Bravura's `glyphBBoxes`).
- **A channel's mute and solo.** `InstrumentChannel.isMuted` / `.isSoloed`, read and written as MuseScore 3's
  `<Channel><mute>` / `<solo>` (written only when set; MuseScore 4 still reads them as a compatibility setting when
  the file has no `audiosettings.json`). The live mixer (`PlaybackChannelLayout.mixerChannels`) starts from them, so a
  score that solos a part plays that part alone until a host changes it. They are not part of `LiveChannelPlan`'s
  dedup key: a muted instance of an instrument still shares its strip.
- **`EditIntent.setStripMix([StripMix])` (wire index 94).** Writes mixer strips' volume, program, mute and solo into
  the score as one undo step — a host's "save this mix to the score". A strip is addressed by the sound-timeline
  points that play on it; `LiveChannelPlan.timelineIndices(partIndex:ordinal:)` maps a live strip to them. An
  instrument point writes its instrument's primary channel, and the volume, mute and solo of its other channels no
  technique sounds through yet (so a technique added later sounds the way the instrument was left); a play technique
  sounding through one of the instrument's own channels writes that channel; a technique with no channel of its own is
  skipped, and `SetStripMix.canWrite(_:in:)` tells a host which strips the score has nowhere to keep.
- **`PlaybackEngine.IdleParkPolicy` — keep the graph warm after the last sound.** The engine parks an idle graph with
  `AVAudioEngine.pause()`, and on a Bluetooth output the `start()` that resumes it blocks the main thread for
  0.2–0.55 s (AirPods Pro on macOS 27; ~30 ms on built-in speakers): a lag before every preview or play that follows
  a pause, with the frame drawing whatever the user just entered waiting behind it. `PlaybackEngine(…, idleParkPolicy:)`
  takes `.deferred(grace:)`, which keeps the graph running for the grace after the last sound so the next one needs no
  restart, or `.deferredOnBluetoothOutput(grace:)`, which does so only while the output is a Bluetooth device. The
  grace counts from the last sound — a transport that played, a preview that rang; pausing a transport that was not
  playing, as a host does right after `prepare(score:)`, still parks at once. The default, `.immediate`, keeps the
  existing behavior, and is the one iOS needs: a running graph is "audio active" to Control Center. One difference
  under every policy: a host's `pause()` of a transport that was not playing no longer cuts short a software-synth
  preview's release tail that is still being waited out — the park waits for the tail, as the preview's own drain does.
- **Microtonal accidentals sound.** A note under a quarter-tone flat, a Sagittal arrow or any other glyph with a cent
  offset now plays that far from its key: the renderer puts the offset on the channel's pitch wheel while the note
  sounds (`CompatMidiRender`'s `playNote`), in live playback, audio export and the exported MIDI alike. A bend or slide
  on such a note rides on the offset, and a bend onto a microtonal note stops where MuseScore's does. The wheel is the
  channel's, so notes of different offsets that overlap on one channel share the last one struck — as in MuseScore's
  own MIDI. `Accidental.centOffset` gives each glyph's offset, MuseScore's verbatim — including its zeros for the
  Extended Helmholtz-Ellis, equal-tempered and enharmonic glyphs, which still play their stored pitch.
- **A previewed note sounds its microtonal offset too** (Apple `PlaybackEngine.playPreview`). The preview bends its
  channel by the note's `centOffset` before striking it and recentres for the next plain note; a sustained preview
  recentres when it ends, and a transport start recentres first. `SynthBackend.sendPitchBend(channel:value:)` carries
  the wheel (a no-op by default); `SwiftySynthBackend` sets the channel's bend range to the ±12 semitones the wheel
  value is scaled to (RPN 0:0, `MidiEvent.pitchBendSensitivity`) before each bend, because a channel no playback has
  reached is still at the General MIDI ±2 and would bend a sixth as far. Windows and Android previews still sound the
  stored semitone.
- **`Note.shifted(oneStepOf:up:in:)` moves a note one microtonal step** — a quarter tone (`MicrotonalStep.quarterTone`,
  spelled in Stein-Zimmermann or Gould's arrows) or a twelfth of a tone (`.twelfthTone`, Wyschnegradsky or Spartan
  Sagittal), the sibling of `shifted(bySemitones:in:)`. It steps from where the note sounds, keeps the note's letter
  while the notation has a glyph for it, and spells a semitone it lands on as ↑ / ↓ would. `MicrotonalNotation(writing:)`
  names the notation an accidental belongs to, so a caller can keep a score in the notation it is written in.
- **`Tuplet.appearance`** (`TupletAppearance`): a tuplet's own side (`direction`), number (`numberType` — the count,
  the ratio, or none), bracket (`bracketType`), base element properties (`visible`, `color`, `offset`) and the
  `<Tuplet>` children it does not model. `TupletSpan.appearance` carries it alongside, like `eid`. An unset setting
  follows the style; layout reads it as MuseScore's default style, since the score's own `<tupletNumberType>` and
  friends are kept but not yet read. `TupletBracketGeometry.labelHalfWidth(for:sp:)` and the `labelHalfWidth`
  argument of `segments(from:to:isAbove:sp:labelHalfWidth:)` size the bracket's gap to the label.
- **`LayoutEngine.naturalContentWidth(score:options:cache:)`** keeps each measure's natural width in the `LayoutCache`
  the following `layout(score:options:availableWidth:cache:)` call uses, which is how a horizontal host lays out — at
  exactly that width. The walk used to measure every measure of the score on every call, a one-note edit included, and
  the layout then measured each one again for its own widths; now a measure is measured once for both, and again only
  when one of its inputs changes. The two-argument form is unchanged and keeps no cache.

### Changed

- **`Voice.==` compares each tuplet's appearance**, which `TupletSpan.==` leaves out as it leaves out `eid`.
- **A range delete that covers every member of a tuplet removes the tuplet** and fills its span with rests, as
  MuseScore's `cmdDeleteTuplet` does; a tuplet only partly covered keeps its bracket as before.
- **A 2- or 4-bar measure repeat is engraved as MuseScore engraves it**: its own glyph (`repeat2Bars` /
  `repeat4Bars`) centered on the group's middle barline, with the bar count above the staff
  (`TLayout::layoutMeasureRepeat`). Every sign used to draw as the 1-bar symbol in the middle of its bar.
  `LayoutElement.measureRepeat` now carries the sign's count, and its skyline shape includes the number.
- **`SetMeasureRepeat` writes the sign in MuseScore's anchor bar**: the last bar of an even group's first half, so the
  second bar of a 4-bar group (`Score::cmdAddMeasureRepeat`). It wrote every sign in the group's first bar.
- **A system never ends inside a measure-repeat group**: a line that would split one closes before the group instead,
  as MuseScore's `noBreak` on a group's bars makes it — unless the group opens the line, or an authored break splits it.
- **A click selects a measure repeat by its ink** — its glyph, and a 2- or 4-bar sign's number — with half a space of
  reach, as MuseScore hits an element by its shape. It used a rest's box, which spans the whole staff, so a click above
  or below the sign selected the sign instead of the bar. The event columns the near-miss rescue reads use the same box.
- **`Accidental.semitoneOffset` is MuseScore's `AccidentalVal` for Wyschnegradsky's six twelfths**, a semitone (it was
  zero), so `SetAccidental` with `.sixTwelfthFlat` / `.sixTwelfthSharp` moves the note a semitone as MuseScore does.
  Every other microtonal glyph still stores the natural letter, its alteration riding in `centOffset`.
- **Laying out a long score is faster**, with identical output (the layout and cursor frames of 47 scores compare byte
  for byte with the code before this change). On a 508-measure, six-staff score with 4,300 lyrics, thread CPU time
  interleaved against that code on the same machine, a one-note edit in horizontal mode (the natural-width walk and the
  layout) went from 91–117 to 52–64 ms. Two costs went:
  - The horizontal pair measured every measure twice (above), and a layout without a cache computed each measure's tick
    aggregate twice — once for its width and once to place it. The placement now takes the width pass's.
  - Every staff of every measure collected its columns for trailing grace notes, copying each chord, and every chord
    read its accidentals' glyph bounds for leading grace notes — whether or not it had any.
- **The playback cursor resolves a beat without walking the score.** A `.beat` cursor re-derived every staff's measure
  durations from its whole measure list on each update, 0.55–0.64 ms on that score; `LayoutDocument` now keeps the
  durations its layout computed, and the same frames cost 0.03–0.04 ms.

### Fixed

- **A staff's opening clef is MuseScore's header clef.** Since 4.1 MuseScore files a `<Clef>` under its `HeaderClef`
  segment on `<isHeader>1</isHeader>` alone (`read460/measureread.cpp`), and the encoder never wrote the tag — so a
  clef the first bar opens with, one `SetClef` wrote there or one a MusicXML import brought in, opened in MuseScore as
  the staff's default clef plus a clef change after the time signature. A 4.x save now tags the first clef in voice 0
  of a staff's first bar ahead of its first chord or rest; the decoder consumes the tag rather than preserving it, so
  it cannot follow a clef copied elsewhere. A 3.x save leaves it out — that reader decides by position.
- **A MusicXML `<notehead>` keeps its shape.** Its value was read for the `parentheses` attribute only, so every shaped
  head a file named — an open hi-hat's `circle-x`, a cymbal's `x`, a `diamond`, the shape notes — came in as a plain
  head. It now sets `Note.headType` to MuseScore's head group for it (`convertNotehead` in `importmusicxmlpass2.cpp`):
  `circle-x` → `xcircle`, `x` → `cross`, `cross` → `plus`, `triangle` → `triangle-up`, and so on; a value MuseScore has
  no group for keeps the normal head, as there.
- **A MusicXML drum part is engraved on its staff.** Its notes take their General MIDI pitch from `<instrument>`, but
  the part was given no kit, so the layout had no line for that pitch and placed each note as a pitched one — a bass
  drum's 36 as C2, octaves below the staff. The part's kit is now built as MuseScore builds it (`setDrumset` /
  `initDrumset`): a drum for every instrument with a `<midi-unpitched>`, named by its `<instrument-name>`, taking the
  line, head and stem its notes were written with — the last note deciding — and the General MIDI kit's for a drum no
  note plays. Its five-line staves become percussion staves (`setStaffTypePercussion`), so a saved part also reads as
  a drum kit in MuseScore.
- **A MusicXML drum part makes no instrument changes.** Its `<instrument>` names a drum of the kit, but the import
  read it as the part switching instruments, so every bar whose last drum differed from the bar before's drew that
  drum's name above the staff and switched the part's sound to an instrument with no kit. MuseScore makes no instrument
  change in a drum part (`setPartInstruments`), and neither does this import now.
- **A drum in MuseScore's custom notehead group draws its own glyphs, and keeps them through a save.** MuseScore
  writes such a drum — the stock Drumset's China cymbal, drawn `noteheadHeavyXHat` — as `<head>normal</head>` plus
  `<noteheads>` with a SMuFL glyph per duration, and its notes as `<head>custom</head>`, which it resolves through the
  kit. The kit kept `normal` and dropped the glyphs, so the notes drew a plain black head and a save wrote the drum
  back as a normal one. `DrumsetEntry.noteheads` (`DrumsetNoteheads`) now holds them, with `head` `"custom"`; the
  layout hands a custom note its kit's glyphs (`LayoutChordNote.kitNoteheads`, `Instrument.drumNoteheads`), and
  `NoteheadGlyph.codepoint(…, kitNoteheads:)` picks the one for its duration — on every renderer. A custom note with no
  kit to read draws normal, as on a pitched staff in MuseScore.
- **A drum's `<variants>` and its percussion-panel place (`<panelRow>` / `<panelColumn>`) survive a save**
  (`DrumsetEntry.preservedMarkup`). MuseScore 4.5+ writes the panel place on every drum of its stock kits; a save
  dropped it from all of them.
- **A graph rebuild of a transport that is not playing parks the graph again.** After an audio configuration change
  or `reloadSoundfont(resolver:)`, a transport with no cursor — the state a host leaves right after `prepare(score:)` —
  had nothing to re-seat, and the graph `prepare` restarted kept running until something else sounded: holding the
  output device, and on iOS reading as "playing" to Control Center. A transport with a cursor re-seated by playing
  and pausing, which kept the graph warm as if it had just sounded. A rebuild now parks as the transport stood before
  it: at once, or at the end of a grace it was already waiting out.
- **A held software-synth preview's release rings out.** `previewNoteOff(pitch:)` parked the graph right after the
  note-off, freezing the synth mid-release; the frozen tail resumed on the next preview. It now waits out
  `NotePreviewPolicy.releaseTailMilliseconds` first, as a tap preview's drain does.
- **A saved tuplet names its own unit as `<baseNote>`, so MuseScore no longer rejects its bar as incomplete.**
  MuseScore takes a tuplet's length as `baseNote × normalNotes`, but the encoder wrote the first member's written
  duration there: a sixteenth triplet opening on an eighth (an eighth and a sixteenth) was saved as an eighth triplet,
  twice its length, and MuseScore 4 refused the file as corrupt ("Incomplete measure … Found: 27/24. Expected: 4/4.").
  The unit is now the members' written durations summed over `actualNotes`, falling back to the first member only for
  a tuplet whose members do not add up to a nameable unit; a dotted unit also writes `<baseDots>`, which was dropped.
- **A tuplet's hidden number or bracket stays hidden through a save, and on the page.** The MSCX decoder kept only a
  `<Tuplet>`'s ratio, so a tuplet the author set to show no number, a ratio, no bracket, a forced bracket, a forced
  side, or nothing at all (`<visible>0</visible>`) came back in its default look on the next save — and was drawn that
  way. `<direction>`, `<numberType>`, `<bracketType>` and the base element properties are now read and written back,
  and the rest (`<p1>` / `<p2>` bracket ends, bracket width, font overrides) is kept as preserved markup. `<Number>`
  is still not written: MuseScore makes the number on layout, and MuseScore 4's `tuplet` style name inside it is one
  MuseScore 3 does not know. Layout follows the settings: the ratio reads "3:2", no number leaves the bracket unbroken
  (`TupletLayout::layout`), a marking forced to the noteheads' side keeps a bracket there, and a hidden tuplet is
  drawn only among the invisible elements. A label longer than one digit — "10", "3:2" — gets a wider gap in the
  bracket, which used to run into it.
- **A sextuplet reads as 6:4, not 3:2.** The decoder held a tuplet's ratio as a `Fraction`, which reduces, so a 6:4
  sextuplet was drawn and saved with a "3" over it (still in the right time). It now keeps `<normalNotes>` and
  `<actualNotes>` as written. `Score.stableFingerprint` hashes the ratio, so a file holding such a tuplet hashes
  differently from a client before this version.

## [4.19.0] - 2026-10-22

Two additive changes ship together: the tempo marking's copy and paste, and Windows' clipped fill.

### Added

- **A tempo marking can be copied and pasted as it stands.** `SetTempo.tempo(at:in:)` is public — the whole stored
  `Tempo`, where `current(at:in:)` reads a marking as it plays (an "a tempo" as the tempo it reinstates, without its
  words or type). `SetTempo.marking(copying:)` turns it into the marking that writes it back: stored number and beat,
  words (or a derived text), `<play>`, and the new `Marking.textType` / `Marking.followText`, which a write states
  over whatever the text edit makes of them (`nil`, the default, leaves them). The markup, offsets, font, color and
  visibility are not carried. The planner's no-op test compares a marking that states either with the stored tempo
  rather than with `current`. `SetTempoIntentWire` carries the two as optional tags 10 and 11, absent unless set, so
  existing intents' bytes are unchanged. **Mixed-version collaboration:** an older client skips the two tags and
  applies the rest — a pasted "a tempo" arrives there as an ordinary marking with the words "a tempo".
- **Windows: a fill clipped to a region** — `ScoreSurface.Overlay.clippedFillPath(page:id:figures:argb:clip:)` fills
  `fillPath`'s figures only inside `ScoreSurface.OverlayClip` (polygons, even-odd or nonzero), intersected once by
  Direct2D (`CombineWithGeometry`, `cd2d_shape_create_clipped`) and cached like any overlay shape; a new clip on the
  same id rebuilds it. folino draws iOS's pixel-erased ink with it (a stroke whose mask hides part of it).
  `ScoreSurface.rasterizeOverlays(_:widthPx:heightPx:pxPerMM:)` is `@_spi(Testing)`: the surface's own painting of
  overlays into BGRA pixels, for a host's pixel tests. Windows-only code; Apple, Android and wasm are unchanged.

## [4.18.0] - 2026-10-22

### Added

- **`PDFIncrementalAnnotator.pageBoxes(of:)`** reads each page's media box, its displayed crop box (clipped to the
  media box) and its `/Rotate` as a quarter turn, inherited through the page tree — the inputs `pageSizes(of:)`
  derives the displayed space from. A host that relates `append`'s displayed space to a viewer showing the page by
  its media box (folino's reader places page ink that way) needs both boxes and the turn, not just the displayed
  size. New public types `PDFPageBoxes` and `PDFUserBox`.

## [4.17.0] - 2026-10-21

### Changed

- **Edits spell the durations they invent against the bar's meter.** The rests a shortened note leaves, the tied
  pieces of a note crossing a barline, the rests a range delete leaves, a time-signature change's cut notes and
  padding, a pasted slot's leftover and overshoot, `SplitRest`, and range copy's re-spelled and trimmed elements are
  now spelled the way `FormatRhythms` writes a span under `RhythmSpellingPolicy.default` — the meter in force,
  dotted values, beats shown in rests, a pickup right-aligned — instead of by `DurationChangeAlgorithm
  .alignedDurations`, which knew no meter and never wrote a dot. So a 3/4 re-bar writes a dotted half rather than a
  half tied to a quarter, three eighth rests from the downbeat of 6/8 are one dotted-quarter rest, and formatting
  right after an edit finds nothing to do in what the edit wrote. A span the speller cannot cover to the tick falls
  back to `alignedDurations`; durations inside a tuplet are still spelled in the tuplet's written time.
  `alignedDurations` / `alignedRests` remain public.
- **`MidiRenderer` gates a tie chain as a whole.** An instrument's gate time (the share of a note that sounds) was
  applied to the LAST link of a chain only, so a dotted half released at 95% of three beats but a half tied to a
  quarter at two beats plus 95% of one. Every link is now gated and the links add up, as MuseScore's
  `CompatMidiRender` does, so a held note releases at the same tick however it is spelled. This moves the release
  of tied notes on any instrument whose default gate is below 100.
- **`FormatRhythms` merges a tie chain through a preserved `<Beam>` marker** — the node MuseScore writes for a
  hand-set beam, before the chord its beam starts on. The marker goes with that chord: beams regroup from the new
  durations. A marker that hides its beam still stops the merge.
- **Every tied continuation an edit writes carries no accidental** (`DurationChangeAlgorithm.makeChordChain`, cross-bar
  input, range copy), as MuseScore writes them; the head, and a first piece with no tie into it, keep theirs.

### Fixed

- **`FormatRhythms` no longer repeats an accidental on the tied pieces it writes.** A chord split into a tied chain
  copied its notes' accidental onto every continuation; an AUTO one was hidden as redundant, but a USER-role one (a
  courtesy, a bracketed sign) was drawn again on each piece. Continuations now carry no accidental, as MuseScore
  writes them; the head keeps its own.
- **`RhythmSpelling.durations` answers `[]` instead of trapping on a meter it cannot read** — a numerator or
  denominator that is not positive, or a denominator that does not divide a whole note into whole ticks (3/7) — and
  on an empty or negative span. `FormatRhythms` skips such a bar.

## [4.16.0] - 2026-10-21

### Added

- **`NoteDuration.breve` and `.long`** — two and four whole notes, MuseScore's `V_BREVE` / `V_LONG`. A MuseScore file
  holding either did not import at all (`mscx.chord.invalidDurationType` / `mscx.rest.unknownDurationType`), and
  MusicXML read `<type>breve</type>` / `<type>long</type>` as a whole note, half or a quarter of its length. Both now
  read, play, write back as `<durationType>breve|long</durationType>`, and draw as MuseScore draws them: the breve
  head (`noteheadDoubleWhole`) for both, a stem on the long only, and the breve / longa rests. A dotted breve is
  engraved as one, and so is a breve in a tuplet (`DurationInterpretation.splitNote`). `NoteDurationWire` and
  `Score.stableFingerprint` give them the kinds after `.fraction`'s — 12 and 13 — so no kind a shipped reader knows
  changes meaning; a reader older than this one refuses them rather than guessing.
- **`NoteDuration.fiveHundredTwelfth` and `.oneThousandTwentyFourth`** — MuseScore's `V_512TH` / `V_1024TH`, which
  likewise made a file fail to import. They read, write back, beam with seven and eight beams, and take kinds 14 and 15.
  Their tick lengths truncate at the score's division as the 128th's and 256th's already do (480 ticks a quarter: 3 and
  1 ticks), and their rests draw as the 64th rest, as those do.
- **A full-measure rest in a bar of two whole notes or more draws as the breve rest**, as MuseScore draws it
  (`Rest::isBreveRest`): `LayoutMeasure.measureRestsAreBreves` tells a renderer so, and the rest element keeps `.measure`
  for the cursor and the range box. `RestGlyph.codepoint(duration:hasLegerLine:measureRestsAreBreves:)` applies it.
- These add cases to a public enum, so an exhaustive `switch` over `NoteDuration` outside the package needs four new
  arms.

### Fixed

- **The MSCX writer names the partner voice of a tie into another voice** (`<voices>` in `<location>`), as MuseScore
  writes it. 4.15.1 read such ties but wrote them pointing into the tie's own voice, so MuseScore dropped them from a
  file this package wrote.

## [4.15.1] - 2026-10-21

### Fixed

- **Pressing Play no longer crashes on a score with beats closer than a sixteenth.** The metronome track released each
  click a sixteenth after it sounded, so where the next beat came sooner — a pickup shorter than a sixteenth, a 32nd-note
  meter, a measure that ends just past a beat — the note-off landed after the next note-on, and `MidiWriter` stopped the
  process on the backwards delta. The SwiftySynth backend and the Android bridge write that track on every play, with the
  metronome on or off. A click is now released at the next click when that comes first, and `MidiWriter.write` throws
  `SheetMusicError.malformedScore` (code `midi.track.eventsOutOfOrder`) for a track out of tick order instead of trapping.
- **A MuseScore 2 score keeps its accidentals.** MuseScore 2 names an accidental in words (`sharp`, `natural`, `double
  flat`, …) where MuseScore 3 and 4 write the SMuFL name, and the reader knew only the latter: every accidental of a
  MuseScore 2 file was dropped with an `mscx.accidental.unsupportedSubtype` warning, and the score was drawn without
  them. The words now map as MuseScore's own `Read206` table maps them.
- **Two more MuseScore 2 values read as MuseScore reads them**: `<head>3</head>` is a triangle-down notehead (was
  triangle-up), and a breath's integer `<subtype>` 2 / 3 is a curved caesura / a caesura (both were a comma, with a
  warning).
- **A tie MuseScore made into another voice is kept, drawn and played as one held note.** MuseScore ties a note to the
  note of the same pitch where the chord ends in whichever voice of the staff holds one (`searchTieNote`), so where
  voices part or merge the tie crosses voices. Everything that paired a tie's two ends walked one voice, so the reader
  dropped both halves (`mscx.tie.unpairedSide`, about one in ten folino 2.1 users' files) and the note was struck again.
  The ends are now found by MuseScore's rule (`CrossVoiceTies`) in the reader's pairing, the layout's tie pass,
  playback's tied-pitch walk and `TiePlanner` — which also keeps the dangling-tie pass from removing them after an
  edit nearby. The layout's tie pass now also keeps two voices that hold the same pitch tied at once apart. Not yet
  covered: the MSCX writer still names the tie's own voice in `<location>`, so MuseScore drops such a tie from a file
  this package wrote (this package's reader pairs it again).
- **A MuseScore 2 measure keeps its voice numbers.** Voices 0 and 2 with nothing in voice 1 were read as voices 0 and 1,
  so the third voice drew as the second and its ties to a measure where it kept its number were dropped. An empty voice
  now holds its place, as MuseScore 3 and 4's `<voice/>` placeholder does.

## [4.15.0] - 2026-10-19

### Changed

- **Lines break the way MuseScore 4 breaks them, and a measure's natural width stretches only its gaps.** A wrapped
  system used to close once its measures' whole widths — header, room around the content and all — stretched by
  `systemStretch` overran the line, and a span of up to twelve measures between breaks was split evenly; together they
  set about a fifth more lines than MuseScore on a corpus of real scores. A line now takes measures while their natural
  width — the minimum with only the gaps stretched, everything else counted once — still fits, and closes at the first
  that does not, as `SystemLayout::collectSystem` fills one; nothing is split evenly. `EngravingSpacing.systemStretch`
  defaults to **1.25** (was 1.5), the value that reproduces MuseScore's breaks best on that corpus (against MuseScore
  4.7.4's own: 0.46 → 0.57 Jaccard over line starts, 6 → 14 of 47 scores exact, +255 → −39 lines of 1083). A
  horizontal layout and a short last line take the same natural widths, so the first measure is no longer the widest
  one for its header. A host that set `systemStretch` itself keeps its value; one that tracked the default moves with
  it.

### Fixed

- **The last syllable of a bar and the first of the next no longer run into each other.** A syllable's room to the
  next one was measured only up to the end of its own bar, so a long syllable on a bar's last note and another on the
  next bar's first note could overlap across the barline wherever the line was packed tight — always at natural width
  in a horizontal layout. The pair now gets the same room as two syllables in one bar whenever the second bar follows
  the first on the same line: a floor on the first bar's gaps from its last syllable to the barline, as MuseScore
  shares the push over the gaps after the earlier syllable and justifies the line with it as their springs'
  pre-tension. A syllable may still run across the barline, and a bar that ends a line makes no room for the next
  line's first syllable.

- **A short last line is no longer stretched across the page.** The line a piece ends on — or a section, at a section
  break — is left at its natural width when that fills less than 30% of the line, as MuseScore leaves it
  (`Sid::lastSystemFillLimit`, `SystemLayout::shouldBeJustified`). A one-bar score was spread over the whole line, its
  quarters a quarter of the page apart. A short line with music after it is still justified. The wrapped document
  stays as wide as the line it was wrapped to, and a staff text, system text, tempo or rehearsal mark near the end of
  such a line stays on its column and runs on into the room past the last barline instead of being pulled back inside
  it — the horizontal clamp's edge is the line's width, not where the line stops.

- **A hyphen no longer disappears between two syllables set close together.** Its span stood 0.3 sp off each syllable,
  more than the 0.5 sp spacing reserves for a dash, so wherever that floor held the pair apart nothing was drawn. The
  ends now stand MuseScore's `lyricsDashPad` (0.05 sp) off the syllables and a span shorter than `lyricsDashMinLength`
  (0.4 sp) is widened about its center, as MuseScore draws every connected pair's dash.

- **Grace notes after a bar's last chord no longer run into it on a tightly spaced line.** Their room before the
  barline was computed a whole staff space short, which only a line stretched well past its minimum hid.

## [4.14.2] - 2026-10-18

### Fixed

- **A melisma in a MuseScore 4 file is read, and a saved melisma is read by MuseScore 4.6.** MuseScore 4 writes a
  syllable's melisma only as `<ticks_f>`, a fraction of a whole note; the decoder read the integer `<ticks>` MuseScore
  3 wrote beside it and nothing else, so every melisma of a score saved by MuseScore 4 was dropped and its syllables
  drew no extender line. `<ticks_f>` is now read at the file's division (`<ticks>` still wins where a file has both).
  The v4 encoder writes `<ticks_f>` too: MuseScore 4.6 and later skip a `<ticks>` on a lyric, so a melisma saved as
  one was lost when the file was opened there. v3 output keeps `<ticks>`.

## [4.14.1] - 2026-10-18

### Fixed

- **The Android audio module compiles again.** 4.14.0's `ScoreElementIDWire` choice 15 (`partName`) generated Kotlin
  codecs for a `ScoreElementID.PartName` and a `PartNameForm` the module did not declare, so `SheetMusicAudioAndroid`
  failed to compile and 4.14.0 published no AAR. Both are now declared, mirroring the Swift types.

## [4.14.0] - 2026-10-18

### Added

- **Part names are selectable** — the name at the left of a system (the long name on the first system, the
  abbreviation on every system after it) is an element with an identity, `ScoreElementID.partName(partIndex:form:)`,
  addressed as `SetPartNames` addresses it, with a new `PartNameForm` (`.long` / `.short`) saying which of the two the
  label shows. `LayoutPartLabel` carries it (`elementID`, defaulting to `nil` for hand-built labels),
  `ScoreHitTester.hitTest(at:)` reports it as `ScoreHitTarget.partName` after every other rung, `elementHitRects(for:)`
  returns one box per system the name is drawn on (every abbreviation of a part is one identity), and the Apple layer
  renderer tints a selected name. An empty name draws nothing and is not a target. `ScoreElementIDWire` appends choice
  15 for it; a part name has no `removalCommand`. Not yet tinted by the Android draw program.

- **`EditIntent.formatRhythms(scope:policy:)` (wire 91), `FormatRhythms`, `FormatRhythmsScope`, `RhythmSpelling` and
  `RhythmSpellingPolicy`: re-spell a score's rhythms the way the meter writes them, as one undo step.** The scope is
  the whole score, one bar of one staff, or a range; a range takes only the spans lying entirely inside it, because
  clipping a span at the edge would tie into territory the caller did not select. Ties that join what one note could
  say are merged, and what a bar line or a beat would hide is split, by MuseScore's metric rules with three knobs: how
  many augmentation dots a note may carry (`dotLevel`), whether a note may cross the middle of the bar
  (`midBarSyncopations`), and whether a rest may cross an unstressed beat (`beatCrossingRests`). `.default` is
  folino's own taste (two dots, syncopations split, written beat-crossing rests kept) and `.museScore` is what
  MuseScore's own regroup produces. Markings are never dropped: a span carrying a slur end, a lyric melisma target, a
  grace note or any other marking it could not carry over is left as written. A pickup bar is right-aligned, each bar
  is read by its own meter, and tuplets are untouched. What sounds never changes, with one known exception:
  `MidiRenderer` applies an instrument's articulation gate to the last tie link only, so on an instrument whose
  default gate is below 100% a re-spelled note's release can move. A span the note values cannot cover to the tick
  (a non-tuplet third of a whole) is carried as written.

- **`EditIntent.retimeRun(at:durations:)` (wire 92) and `RetimeRun`: a run of notes re-timed in place, as one undo
  step.** The run is the `durations.count` consecutive chords and rests of `at`'s bar and voice, starting at `at`,
  and each takes the length at its position and keeps everything else — pitches and spelling, lyrics,
  articulations, ties into and out of the run. The marks between them (a dynamic, a chord symbol, a spanner
  marker) stay where they are in element order, so each moves with the chord after it, and the element count
  never changes, so no index anywhere moves. A rest in the run stays a rest. The voice's slurs and lines whose begin
  or end the re-time moves have their `<next>` offsets restated so both ends stay on the same elements, its lyric
  melismas are restated to end on the same chord, and a staff text of the run's staff on a member's onset moves
  with it — unless another voice of the staff starts an element at that tick, when the text may be that
  element's and stays. Tempo, swing and system text stay where they are. The case this exists for is a mistyped
  dotted eighth and sixteenth that should have been two eighths: `SetDurationInRange` shortens by filling with
  rests and lengthens by swallowing what follows, and a paste of a rebuilt run clears the spanners reaching into
  it, so neither can say it. Refused, reusing existing reasons, as `.targetNotFound` when `at` does not resolve or
  fewer members remain in the bar, `.wrongElementKind` when `at` is not a chord or rest or `.measure` is asked of a
  chord with notes, `.insideTuplet` for a member inside a tuplet, and `.insufficientRoom` when the new total
  differs from the old or a length is not positive; durations the run already has resolve to nothing to apply.

### Fixed

- **A syllable no longer widens its notes' gaps in a stretched bar.** The room a syllable needs to the next one was
  weight in the gap after its note, and weight stretches with the line, so every justified bar of equal notes was
  spaced by its syllables' widths: eight eighths under "ん じゅ じゃ な い の よ" stood 1.50 / 3.30 / 4.31 / 3.30 /
  2.28 / 2.28 / 2.28 sp apart times one factor however wide the line was, where MuseScore spaces them evenly, and a
  bar at natural width (stretched 1.5×) gave its syllables half again the room they need. A syllable is now a floor on
  the distance to the next syllable's column — shared by weight over the gaps in between, as a chord symbol's room is
  over its beat — so it widens a gap only where the two would otherwise collide. A syllable two or more notes before
  the next one also used to reserve only its share of that distance, on the gap after its own note; the whole
  distance is now kept, spread over every gap up to the next syllable.

- **A justified system spaces equal notes equally in every bar.** It used to scale each bar's width by one ratio, so a
  bar got more of the line's leftover room the wider its minimum was — for the system's clef and key, a syllable, a
  chord symbol or an accidental — and its notes stood further apart than the same rhythm's in the next bar: one
  system of eighths ran from 1.75 to 9.8 sp. The leftover is now shared the way MuseScore's springs share it
  (`HorizontalSpacing::justifySystem`): one stretch for every gap on the line, a gap already held open by a floor
  taking nothing until the others have caught up with it, and the header, the room around a bar's content and a
  courtesy announcement staying as wide as they are. Which measures a system holds does not change.

## [4.13.0] - 2026-10-17

### Added

- **MusicXML directions have a clock** — the importer now keeps a per-measure tick cursor (notes advance it,
  `<backup>` and `<forward>` move it, a direction's `<offset>` is added) and splices a direction's element into the
  staff named by `<staff>` at that tick, jogging the voice exactly as MuseScore's `<location>` does. The first
  direction to use it is a dynamic named by its element (`<f/>`, `<mp/>`), imported with MuseScore's velocity.

- **MusicXML words become the text MuseScore makes of them** — a `<direction>`'s `<words>` import as a staff text, a
  system text (`system="only-top"`), an Expression (italic words below the staff), a play-technique annotation (from
  `<sound pizzicato>`, `<play>`, or — with the new internal text-type inference — words such as "pizz." and "con
  sord."), or a Sticking, with `font-weight`, `font-style`, `underline`, `line-through`, `font-size` and `font-family`
  kept as markup and `color` as the element's color. A rehearsal mark now sits at its real tick on the direction's staff, and loses to words in the
  same direction, as in MuseScore.

- **MusicXML tempo** — `<metronome>`, `<sound tempo>` (in a direction or directly in a measure) and the words beside
  them import as MuseScore builds them: a tempo text with its real tempo and beat (so MuseScore's own "a tempo" arrives
  at the tempo it exported, not 120), a hidden "♩ = N" for a bare `<sound tempo>`, and a second tempo on a tick that
  already holds one is dropped, across parts. With the new internal text-type inference, words such as "Allegro" and
  "a tempo" are tempo texts.

- **MusicXML dynamics as MuseScore reads them** — `<sound dynamics>` sets the velocity (×0.9, clamped),
  `<other-dynamics>` text keeps its words ("subito p" is a `p` with its own text), several elements in one `<dynamics>`
  are several dynamics, two dynamics joined by a hyphen are one, and — with text-type inference — words that are a
  dynamic ("mf", "sfz") become one. A dynamic takes the `<dynamics>` color and the direction's `print-object`.

- **MusicXML wedges** — `<wedge>` crescendos and diminuendos import as hairpins that start and end where the file says,
  honoring `<offset>`, `number`, a stop that arrives first, and a start on the bar line (which belongs to the next bar);
  one without a stop is dropped, as in MuseScore.

- **MusicXML octave shifts and pedals** — `<octave-shift>` imports as an 8va / 8vb / 15ma / 15mb / 22ma / 22mb line
  whose notes are written the octave lower (or higher) the line implies and keep their sounding pitch, and `<pedal>`
  start / change / stop / resume / sostenuto / discontinue import as the pedal lines MuseScore builds, with their hooks
  and signs.

- **MusicXML lines** — `<bracket>`, `<dashes>` and wavy lines import as text lines and trill lines; with text-type
  inference, "cresc." / "dim." become hairpin lines and "rit." / "accel." / … gradual tempo changes, ended by the next
  dynamic, tempo text or fermata within 24 quarter notes, as MuseScore ends them. An inferred line has no continue
  text (MuseScore's file carries none). This closes the gradual-tempo gap behind `testTempoLineFermata`.

- **MusicXML from Finale and Sibelius** — a file's `<software>` is read; Finale's dynamic-font letters import as
  dynamics, Sibelius's metronome words ("q. = c. 78") and MetTimes symbols as a tempo text with its symbols and tempo,
  and a Sibelius ottava ends at the note after its stop.

### Fixed

- **A hairpin, dynamic or Expression imported from MusicXML keeps its side.** MuseScore stores the side of each of
  these as its `<direction>`, set from the direction's `placement`, else from `default-y`, else above on a vocal staff
  (a part named Voice, Soprano, Alto, … exactly as MuseScore lists them) and below on any other; an inferred cresc. /
  dim. line takes only the `placement` attribute, and an Expression, made only below the staff, is always below. The
  import now carries it, so a saved score puts each of them where MuseScore does.

- **An opaque black `color` on a MusicXML direction is no color.** Black is every element's default, and MuseScore
  writes a color only when it differs from it; an imported ottava, wedge, pedal, text or dynamic marked `#000000`
  (as Sibelius writes them) no longer carries an explicit color into the saved score.

- **An imported rehearsal mark draws in regular weight, as MuseScore draws it.** MuseScore puts an empty `<b></b>`
  before the mark's text — "explicitly turn bold off" — unless the text is bold already; the import took the plain
  letter, so folino drew it in the style's bold. Its formatting (font, size, weight, style) is now read as words are.

- **A multi-staff MusicXML part gets its brace.** MuseScore gives every part of two or more staves a brace unless a
  part-group bracketing that part alone already does; the import left a piano part with none. The brace sits in
  column 0, so the gutter has no empty column before it.

- **A MusicXML score that ends without a bar line ends with a normal one.** MuseScore writes an explicit normal bar
  line into every staff's last measure in that case, or it would draw a light-heavy final bar line; the import now does
  the same.

- **A MuseScore 5 score keeps its brackets and braces.** MuseScore 5 writes a staff's bracket as `<BracketItem>`
  (`<type>`, `<bracketSpan>`, `<level>`, `<visible>`) instead of the 4.x `<bracket type span col>` attribute form; ssm
  read only the 4.x form, so a piano part from MuseScore 5 drew no brace. The 5.x form now reads into the same
  brackets and saves in the 4.x form; a group bracket, which ssm does not model, stays in the file as it was.

- **A MusicXML score keeps its encoder.** `<encoding><encoder>` is imported as the `encoder` meta tag, as MuseScore
  imports it.

- **At one tick, a staff text imported from MusicXML comes before a rehearsal mark, tempo or system text**, in the
  order MuseScore adds them (it adds system elements once the whole score is read).

- **A MusicXML `<coda/>` with `<sound tocoda>` is one To Coda, not a Coda and a To Coda** — a direction makes the one
  repeat MuseScore picks from its `<sound>` (coda, da capo, dal segno, fine, segno, to coda, in that order), else from
  its segno or coda sign; a D.S. with a `tocoda` or `fine` attribute is a jump that plays until there, not a jump plus a
  marker; a second coda in a bar is dropped; two segnos at one tick are one Segno labeled `segnoii`; a repeat with no
  text stays visible with its type's default text, as in MuseScore; and a bar-end item written at the next bar's start
  (or a bar-start item at the previous bar's end) lands in the bar MuseScore puts it in.

- **An ottava now shifts the playback of every voice on its staff**, as MuseScore applies it, not only the voice that
  carries the line. A second voice under an 8va — a MusicXML `<backup>` voice, or any voice of a score whose ottava
  sits in voice 1 — played an octave away from the pitch it sounds in MuseScore.

## [4.12.0] - 2026-10-17

### Added

- **`SpannerGeometry.voltaLabelOrigin(from:to:label:sp:)` and `SpannerGeometry.voltaInk(…)`** — where a volta's typeset
  label hangs by its top-left, and the ink a volta segment covers (line, hooks and label).
- **`FrameText.singleLineText`** — the text with each newline (a run of them too) replaced by one space and the ends
  trimmed, for hosts whose displays show a multi-line title on one line.
- **The Android and web readers draw `drawImage`** — the Kotlin readers (the `SheetMusicComposeAndroid` AAR and the
  Examples app) read draw program v9 and decode the new image command (`DrawCommand.DrawImage`, bytes compared by
  content), include its rect in a band's bounds, and draw it with `BitmapFactory`, decoded at a power-of-two
  `inSampleSize` that keeps its long side within twice the destination's and 2048 px, into a 32 MiB cache keyed by the
  command's content hash (computed once per command; a hit confirms the bytes); a picture Android cannot decode draws
  nothing. The web reader reads the flat format v3 (a blob table after the
  string table, opcode 13), bounds-checks the blob index, includes the rect in band bounds, and draws through a cached
  `createImageBitmap` decode (`drawPage` / `drawTile` take `onImageReady` to repaint once a picture has decoded). A v8
  Kotlin reader or a v2 web reader refuses a v9 stream instead of mis-reading it. The Kotlin half is compile-checked by
  the Android stream at the folino re-pin, not here.
- **`TextFrame`, `HorizontalFrame`, `FrameImage` and `Score.pictures`** — the box model the layout uses: a text frame
  (MuseScore's TBox: one text, gaps, margins in mm), a horizontal frame (HBox: width and its left / right gap), the
  pictures a vertical frame holds (`ScoreFrame.images`, with `<Image>`'s size, auto-scale, aspect lock and offset), and
  an `.mscz`'s picture payloads keyed by their `<path>`. `ScoreFrame` also gains `topGapSp`, `bottomGapSp` and
  `autoSize` (`nil` = MuseScore's defaults: 7 sp gaps, auto-sized), and `pageBreakAfter` reads a `<LayoutBreak>` page
  break kept in a box's preserved markup.
- **TBox, HBox and picture boxes now decode and save as typed values** — a `<TBox>` reads into `TextFrame` (its text,
  `topGap` / `bottomGap`, margins in mm), an `<HBox>` into `HorizontalFrame` (width and its two gaps), and a `<VBox>`'s
  `<Image>` children into `ScoreFrame.images`. Each writes back in MuseScore's child order, a written value is always
  written back, and anything the model does not represent (`createSystemHeader`, an `<Image>` under a TBox, an image's
  `z`) is kept in the preserved markup. A fret box (`<FBox>`) stays opaque.
- **`Score.pictures`: an `.mscz`'s `Pictures/` payloads travel with the score and `MSCZWriter` writes them back** —
  `MSCZReader` loads the `Pictures/<path>` bytes every VBox `<Image>` names (a missing one is a `mscz.picture.missing`
  diagnostic, a name that escapes the archive `mscz.picture.badName`), and the two `MSCZWriter.write(score:…)` overloads
  store each picture an image still references, so a save with no host sidecar keeps them. An entry a host already
  passes in `extraEntries` is not written twice; a picture whose `<Image>` was removed is dropped. `Score ==` compares
  `pictures`; `stableFingerprint` does not.
- **`LayoutDocument.frames`, `LayoutFrame`, `LayoutFrameImage`: a mid-score box as layout geometry** — the engine can now
  lay out a `<VBox>` (texts by the title builder, `max(10 sp, content)` tall unless `<boxAutoSize>` is 0, pictures fitted
  or sized as written) or a `<TBox>` (its text at the margins, height = text + margins) as a `LayoutFrame`, and place the
  stream between systems by MuseScore's `minDistance` rule (`FrameStreamPlacer`). `LayoutDocument` gains defaulted
  `frames` and `titleImages` (the leading box's pictures, in document coordinates) and `frames(inDocumentYRange:)`; a
  picture that cannot be read, an SVG, or a missing payload lays out nothing. Not applied yet: a TBox text's `<offset>`
  (`FrameText.offsetMm`, kept and saved), so a text MuseScore draws moved from the margins sits at them here.
- **A VBox or TBox after the title block is laid out in the page stream** — in wrap mode with the title block on, every
  box after the leading one becomes a `LayoutDocument.frames` entry between the systems, in final document coordinates
  (margins included): a box before measure 0 sits between the title and the first system, a trailing one below the
  last system, and the document's height includes it. The leading box's pictures land in `LayoutDocument.titleImages`
  whenever the title block is laid out (horizontal mode included), and the title block grows to the lowest of them so
  a fixed-size picture cannot overlap the first system. Horizontal mode and `includeTitleFrame: false` lay out no
  frames. A score whose only box is its title block lays out exactly as before.
- **An HBox between two measures leaves its width as horizontal room** — `widthSp` (5 sp when unset) plus its left and
  right gaps, summed over the boxes before one measure, opens before the measure the box sits before, in wrap and
  horizontal mode alike. The room counts when a system is filled, so it can move a measure onto the next system; it is
  never stretched, and a justified system gives its measures the available width minus the room, so the system still
  ends at the page width (MuseScore's `justifySystem`). A box before a system's first measure, before measure 0, after
  the last measure or inside a collapsed multi-measure rest takes no room; one at a collapsed run's start sits before
  the run. Line spanners, hyphens and every other measure-relative position follow the measures they belong to.
- **An HBox's room is blank: staff lines stop at the barline before it and resume at the next measure** — MuseScore's
  staff lines belong to measures, so a box has none. `LayoutSystem.staffLineGaps` (system-local x ranges, empty
  without room) runs from the right edge of the barline that closes the measure before the box (the same rule that ends
  the lines at a system's last barline) to where the next measure starts. The Apple Canvas and layer renderers and the
  draw program (Android, web, Windows, the PDF writer) draw each staff line as one run per side, and
  `LayoutDocument.staffBands` gives one band per run, so a highlighted staff is not shaded in the box either. A score
  without an HBox between two measures lays out, and emits its draw program, byte for byte as before; the Apple Canvas
  and layer renderers now end a staff line at `staffLineEndX` itself instead of at its start plus its width, which can
  move that end by one ulp. Not modeled yet: MuseScore redraws
  the clef (and key) after an HBox by default (`createSystemHeader`); ssm starts the next measure without them.
- **The paginators honor a frame's page break and give a frames-only last page** — a new
  `LayoutDocument.paginate(pageHeight:policy:)` cuts the systems into pages with the frames taken into account, and
  `.page` mode, the wasm `pageBreaks`, the JNI `nativePageBreaks` and `PDFExporter.export(score:)` all cut through it.
  A VBox or TBox with a `page` `<LayoutBreak>` ends its page as MuseScore's does: the box stays at the bottom of the
  page it closes — that page must hold it under its last system — and the next page starts below it, at the system
  after it. Not under `.ignoreAll`, as for a measure's page break: the layout sets `LayoutFrame.pageBreakAfter` only
  when its `ScoreViewOptions.breakPolicy` honors page breaks, so it is false under `.ignoreAll`. The new
  `LayoutDocument.pageTop(ofPageStartingAt:)` is where a page starts — the previous system's bottom, or the bottom of
  the boxes with a page break above its first system — and the `.page` lift, `LayoutBridge.PagePlacement` and the
  page-break offsets use it; a PDF batch starts there when a frame sits above its first system, and at that system's
  own top otherwise, as before. Pass `paginate` the break policy the document was laid out with. The boxes after the
  last system — a break box among them too — move together to a page of their own when they do not fit under it, or
  when a page break on the last measure closed its page; that page is the empty range
  `systems.count ..< systems.count`, a PDF batch with no systems. Any other box
  belongs to the page whose first system follows it, unless it carries the break —
  `subdocument(systems:yOffset:isLastPage:)` carries the boxes whose top lies between its page's top and the next
  page's, lifted with the page, and grows to them; the last page takes the trailing ones — and the first `.page` page
  keeps the title's pictures and its frames. The page-break offsets end at the lowest frame when it is below the last
  system (never at the bottom margin). New, all defaulted: `LayoutPaginator.paginate(…, pageBreaksBefore:,
  trailingFramesBottom:)` and `PDFExporter.paginate(…, pageBreaksBefore:, trailingFramesBottom:,
  systemsWithFrameAbove:)`, where `pageBreaksBefore` maps a system to the bottom of the break boxes above it, and a PDF
  page whose first system has a plain frame above it starts at the previous system's bottom so the frame is not lost
  between two pages. A score without frames paginates, and reports its page offsets, exactly as before. Differences
  from MuseScore: a system that does not fit on its page together with the break box under it moves to the next page
  with the box (MuseScore moves only the box); two break boxes between the same two systems both stay on the page
  above (MuseScore gives the second a page of its own); and a break before the first system makes no cover page.
- **Draw program v9: `drawImage`, and boxes in the program** — `DrawCommand.drawImage(data:x:y:w:h:)` (discriminator
  13, appended at the tail, so nothing renumbers) carries a picture's PNG or JPEG bytes and the rectangle they fill, in
  mm with the top-left corner at `x`, `y`; the reader decodes and scales them and draws nothing for a payload it cannot
  decode. The color and the dash do not apply to a picture; an open `setRotation` does, as it does to every command
  drawn under it (the layout emits no picture inside one). `LayoutBridge` now draws every box between systems
  (`LayoutDocument.frames`): its texts as the title block's are drawn, at the box's own top, then its pictures, each box
  in a `SystemSpan` of its own (`systemIndex` nil) just before the system below it, so the spans still follow the page
  top to bottom; the title block's pictures (`titleImages`) follow its texts inside its span. `DrawCommandBounds`
  counts a picture's whole rectangle, and page margins move it as they move everything else. A score without a box
  after the title and without a picture draws the same commands, byte for byte, as before.
- **PDF export and the preview renderer draw `drawImage`** — `ScorePDFWriter` embeds a picture as an image XObject
  (`/Im1`, …) placed by `q w 0 0 h x y cm /ImN Do Q`, once per distinct file however often it is drawn: a JPEG as it
  is (`DCTDecode`, device gray / RGB / CMYK by its component count, `/Decode` only for a CMYK file with an Adobe
  marker), an 8-bit non-interlaced gray, RGB or palette PNG as its own deflate stream with PNG predictors
  (`FlateDecode`, `/Predictor 15`), the palette as `/Indexed`. The writer reads headers only and decodes nothing. A
  picture it cannot hold — a 16-bit or interlaced PNG, or bytes that are neither format — draws nothing, and a PNG's
  `tRNS`, gamma and ICC chunks are ignored. The picture is drawn inside its own `q … Q` with the fill alpha reset, so
  an open translucent color never reaches it. The `render-previews` CoreGraphics walk draws the picture through
  `ImageIO` with high-quality interpolation, decoding each file once per render.
- **PDF export of PNGs with alpha** — an 8-bit non-interlaced RGBA or gray+alpha PNG is inflated, unfiltered and split
  into a color image (`FlateDecode`, device RGB or gray) and an 8-bit `/DeviceGray` soft mask the color image names in
  `/SMask`, so the picture's transparency survives in the PDF. A chunk length or image size that overflows a 32-bit
  `Int` makes the file unreadable (no picture) instead of trapping, and a picture that would inflate past 64 MiB of
  samples (a 4096 × 4096 RGBA picture still fits) is refused rather than allocated.
- **The Apple screen, print and PDF export draw boxes and pictures** — `ScoreView` draws every box between systems
  (`LayoutDocument.frames`) at its `originY`, mounted by `visibleRect` with the systems' test, and the title block
  with its pictures (`titleImages`) in both modes. A box's texts are set as the title block's are; each picture is an
  image layer stretched to its rect, decoded by ImageIO at no more than 2048 px on its long side into a cache of at
  most 96 MB (a file ImageIO cannot read is remembered, not retried). `PDFExporter.export(score:)` and
  `export(document:sheets:…)` draw on each page the boxes that belong to it (the page whose first system follows the
  box, or the page a box with a page break closes; a box after the last system on the last page, a frames-only page
  included) and the title's pictures on the first, so a host's own
  `Sheet`s need no new field; `PDFPageView` and the `PDFPageLayerView` preview take defaulted `frames` and
  `titleImages`. A picture ImageIO cannot read draws nothing. A score without a box after the title block and without
  a picture draws exactly as before. `render-previews` draws the boxes too: `SM_SCORE` renders always, and
  `SM_PARITY_TITLE=1` lays out the title block and the boxes and draws them on both sides of the parity diff.

### Changed

- **The WebAssembly size ceiling is 5 MiB** (`CEILING_BYTES` in `Scripts/wasm-size.sh`, was 4.5 MiB) — the boxes and
  pictures took the portable graph's brotli size to 4,824,468 bytes. The nightly check warns past it; nothing gates
  on it.
- **`ScoreBlock` gains `.textFrame` and `.horizontalFrame`** — breaking for an exhaustive `switch` over it.
  `.opaqueFrame` and its `Kind.horizontal` / `.text` stay for source compatibility.
- **The Windows walker accepts `drawImage` and draws nothing for it (tracked by a folino `PARITY(windows)` row)** —
  `SheetMusicRenderWindows`' `DrawCommandWalker` reads a v9 program that carries pictures without failing and skips
  each picture, so a Windows page shows a box's texts but not its pictures until the Windows renderer decodes them.
- **A frame forces a system break on both sides and replaces the system gap with MuseScore's frame distance** — a VBox
  or TBox between two measures always ends the system before it, whatever `breakPolicy` says (MuseScore collects no
  measures across a box), and bounds the balanced-wrap span like an authored break. The systems around it sit
  `max(gap, 2 sp)` away — its `topGap` above, its `bottomGap` below, 7 sp when unset — instead of the engine's
  `systemGap`; a box right after the title block sits `max(title bottomGap, box topGap)` below it. A box inside a
  multi-measure-rest run attaches before the run. An `<HBox>` is not a break.
- **Draw program v9 and flat format v3: a v8 program or SMDF v2 stream is refused by a v9 reader, and a v9 one by a v8
  reader (no reader skips an unknown opcode) — hosts move their Swift, Kotlin and TypeScript readers together** —
  `DrawProgram.version` is 9 and `DrawProgramFlat.version` 3. The flat header gains a blob table after the string
  table (`i32 blobCount`, then `i32 byteLen` + bytes each, deduplicated by content), and opcode 13's record carries
  `[x, y, w, h]` in its slots and the blob index in its integer; `DrawProgramFlat.DecodeError` gains `badBlobIndex`.
  Neither format can step over a command it does not know, so an older reader never mis-parses a newer stream or drops
  a picture silently: a v8 Swift or Kotlin reader fails on the version word (or, when the stream carries a picture,
  earlier on the unknown discriminator 13), and a v2 TypeScript reader on the version word before it reads a record.

### Fixed

- **A wavy glissando no longer tilts everything drawn after it on Android and the web.** The draw program's
  `setRotation` is a state command — the next one replaces the rotation in force — and a wavy glissando sends one per
  wiggle with a single reset after the run. The Compose renderer and `canvas.ts` stacked each one onto the canvas
  instead, so the reset undid only the last: the rest of the page (or band) came out rotated by every other wiggle's
  angle, and a tap no longer landed on the note drawn under it. Both now close the open rotation before opening the
  next, and close one left open at the end of a run, as the PDF writer and the Windows walker already did. The
  RenderPreviews CoreGraphics walk had the same fault and is fixed with them.
- **A volta's label is no longer struck through by its own bracket.** It hangs inside the hook as MuseScore draws it:
  aligned LEFT, BASELINE at `voltaOffset` (0.6, 2.2) sp below the line's left end (`styledef.cpp:625-626`), and the
  hooks drop `voltaHook` 2.2 sp instead of 1 sp. It used to be centered half a spatium under the line, so the line ran
  through the upper half of every "1." and "Last time", authored or synthesized. A volta's vertical extent and skyline
  shape now measure that ink instead of a band centered on the line. `voltaLabelOrigin(from:to:sp:)` keeps its meaning,
  the point a plain label hung by `(0, 0.5)` takes, now on the same baseline.
- **A title-block text broken over lines keeps every line inside its frame.** The frame grew only by one line per text,
  so when the frame's own `<height>` was not already tall enough a two-line subtitle ("First line<br/>arr. Second") lost
  its second line under the first system — at a 20 pt staff the frame stopped 11 pt short of it. The frame now reaches
  each top-anchored text's last line, measured by the placement the renderers draw from.
- **A fret diagram's `<orientation>` is read and written as MuseScore spells it, "vertical" / "horizontal"**
  (`TConv::toXml(Orientation)`). ssm read and wrote the enum ordinal, so a horizontal diagram from MuseScore drew
  upright and lost its orientation on save, and a diagram ssm saved as horizontal went to MuseScore as `1`, which
  MuseScore reads as vertical. A number is now kept as `Orientation.other` — read upright, as MuseScore reads it — and
  written back unchanged.
- **An offset cannot push a stacked fingering into its chord.** MuseScore's autoplace lifts a fingering moved into its
  chord back out to where it stacked — MuseScore 4.7 draws a right-hand "i" with `<offset y="1.5"/>` exactly where it
  draws it without one — so the "i" sat on the stem tip inside the staff in folino and above the staff in MuseScore.
  A stacked, autoplaced fingering now keeps no part of its offset that points into its chord; an offset away from it
  or along it still moves it, and one with `<autoplace>0</autoplace>` takes its offset whole.
- **Autoplace sees a stem where it is drawn.** A chord's skyline put its stem on the chord's column — the notehead's
  center — while every renderer draws it on the notehead's edge (`StemGeometry.compute`), so with two voices on a staff
  a dynamic could sit on the other voice's down-stem: `dynamics-voices` bar 2's f overlapped the half notes' stem. The
  skyline stem now stands where it is drawn, and the f clears it.
- **A chord symbol no longer widens its beat in a stretched bar.** Its width was weight in its beat, and weight
  stretches with the line, so every justified bar with chord symbols spaced its beats by the symbols' widths:
  `chord-symbol-case`'s four quarters stood 275 / 415 / 323 px apart in folino where MuseScore spaces them evenly, and
  a bar at natural width (stretched 1.5×) widened each symbol's beat by half again. A symbol is now a floor on the span
  of the element it names — room the beat must keep, shared by weight over any other voice's columns inside it — so it
  widens a beat only where it would otherwise run into the next symbol.
- **Saving a one-line title or subtitle unchanged keeps its line breaks, also when another credit changed** —
  `SetScoreInfo.isRestatement` compared a write to the raw engraved text, so the one-line form
  (`FrameText.singleLineText`) of a multi-line title was a real edit and flattened "A\nB" to "A B". It now also counts
  the one-line form of the current value as a restatement, through the same joining rule. And since the hosts send
  every field on save, `SetScoreInfo.apply` writes the field's current text, line breaks included, for any write that
  restates it in either form, so changing the composer no longer flattens a two-line subtitle; a credit stored only in
  its metaTag is still engraved. The cost: removing nothing but a line break ("A\nB" → "A B") through `SetScoreInfo`
  is now a no-op, since the one-line form counts as unchanged.
- **An inline credit editor over a bold title shows and measures bold** — `CreditTextLine.font` was always the regular
  title face, so the editor over a `<b>` title showed regular text. `CreditTextLine` now reports `isBold` / `isItalic`
  (true when every text run of the line is), `font` carries those traits, and a line without rich runs is measured in
  the face it is drawn in — the provider's `renderingTextFont` of that font, so under the table provider (wasm,
  Android) the Edwin the draw program sets it in rather than the stub's fallback for the system face.
- **A VBox's `topGap` / `bottomGap` and its `<Image>` children are no longer opaque** — they were kept as preserved
  markup that no layout or host could read; they now decode into `ScoreFrame.topGapSp`, `bottomGapSp`, `autoSize`
  (`<boxAutoSize>`) and `images`.
- **A frame text's unmodeled `<style>` is written back** — a TBox text's `frame` style or a user style on a VBox text
  decoded to `.other` and was dropped on save; `FrameText.otherStyleName` now keeps the name as written.
- **A line or page break on the last measure of a collapsed multi-measure rest ends the system** — the planner closes a
  run at an authored break, so the break sits on the run's last measure, which the packer skipped without checking it:
  with the rest collapsed, the measures after the run joined its system — unless the break fell within the system's
  first 12 measures (`balancedSpanLimit`), where the balanced wrap already ended the system at it. The same check now
  ends the system before a frame that follows a collapsed run.

## [4.11.0] - 2026-10-16

### Added

- **Pedal playback is built, and switched off in this release.** `MidiRenderer.render(score:)` and
  `renderForPlayback(score:)` still send no CC64: the Android and Windows engines have not yet been checked for
  releasing the damper when playback stops, and a held damper there would keep every later note ringing. The renderer
  behind the switch sends CC64 on at a pedal's start and off at its end on the part's channel, following the repeat
  plan; touching pedals release before they press, a pedal cut by a jump is released, `<play>0</play>` silences one (a
  hidden pedal still sounds, as in MuseScore); every pedalled channel opens with CC64 = 0, so a chase that lands
  before the channel's first pedal finds a released damper; and every staff's pedals go out in the part's first
  track as one stream, each projected through its own staff's bars, so a grand staff's lower-staff release cannot
  follow the upper staff's press at the same tick. The Apple engine already releases the damper when playback stops.
- **`Breath.CaesuraStyle.chant` and `.singleStroke`** — MuseScore's `chantCaesura` (U+E8F8) and `caesuraSingleStroke`
  (U+E4D7). They used to decode as a comma and re-save as `breathMarkComma`. They are appended after `.curved`, so the
  edit-wire style index of every existing caesura is unchanged.
- **Expression text and stickings are drawn** — an `<Expression>` ("dolce") draws below the staff in MuseScore's
  expression style (italic, 10 pt), snapped 0.5 sp (0.2 sp after an f) to the right of the dynamic on its beat and on
  that dynamic's baseline — the pair ignore each other in autoplace, as in MuseScore — and a `<Sticking>` draws centered
  on its notehead below the staff; `<placement>`, `<offset>`, `<autoplace>`, `<visible>`, `<color>` and the element's
  font overrides are honored, and a hidden one is a ghost when invisible elements are shown.
- **Capo and string-tunings texts are drawn** — a `<Capo>` draws its text above the staff at its beat in the staff-text
  style, falling back to MuseScore's "Capo 2" / "No capo" when its text is empty (a partial capo with an empty text
  draws nothing: the instrument's strings are not known at layout), and a `<StringTunings>` draws its text in the 9 pt
  string-tunings style one spatium from its measure's left edge, any symbol in it at the music font's size as
  MuseScore sets it (`hasSymbolScale`).
- **Play-technique annotations and harp pedal diagrams are modeled** — a `<PlayTechAnnotation>` ("pizz.", "arco",
  "tremolo", "mute", "open", "harmonics" …) and a `<HarpPedalDiagram>` are staff texts that also carry their technique /
  pedal state (`StaffText.annotation`), draw their text (the harp diagram's pedal glyphs, centered, above the staff,
  at the music font's size — a space a pedal, as MuseScore sets them; its text mode below) and are written back as
  MuseScore writes them — properties at their defaults omitted — instead of surviving as unmodeled markup. Neither is a
  caret target. A MuseScore 3 staff text that MuseScore 4 converts to a
  technique ("pizzicato", "arco", or a channel switch to "tremolo") is converted here too. A MuseScore 3 target writes
  the text as a plain `<StaffText>`.
- **Play techniques change the sound** — a play-technique annotation switches its part to the instrument's matching
  `<Channel>` (pizzicato, tremolo, mute, open, distortion, overdriven, harmonics, jazz) from its beat — on the MIDI
  channel that `<Channel>` already has, as MuseScore does — or to MuseScore's General MIDI sound for the instrument
  (string pizzicato 45, section tremolo 44 and mute 49, brass mute 59, guitar mute 28 / harmonics 31 / distortion 30 /
  overdrive 29 / jazz 26; bank 0, a channel of its own), until a natural or open annotation, the next technique or an
  instrument change. It is a point on the part's sound timeline like an instrument change, so the exported SMF, the
  live mixer (one more row per technique sound, "Violin (Pizzicato)", after the part's instrument rows), the audition
  and every platform's engine follow. A General MIDI sound takes its channel only after every part's instruments have
  theirs, so a technique never moves another instrument's channel or mixer row; with the 15 melodic channels spent it
  plays as its instrument rather than sharing another instrument's channel. Instrument families are matched by whole
  MuseScore id (a contrabassoon is no contrabass).
  Annotations with the play flag off change nothing; techniques with no sound of their own (détaché, martelé, col
  legno, sul ponticello, sul tasto, vibrato, legato, the handbell techniques) play the instrument's normal sound, so
  one after a pizzicato ends it, as natural does. A breath earlier in the bar no longer carries a note across a
  technique switch, an instrument change, a capo, a dynamic, an ottava or a swing marking: they stand at the bar's
  nominal positions, and the pause was being counted in the tick they were looked up at.
- **A capo transposes playback** — a `<Capo>` that is active and transposes playback (every MuseScore 4.6 file, and
  4.7's "playback" mode) adds its fret to the sounding pitch of the notes of its staff, in every voice, from its beat
  until the next capo, except on the strings it skips (MuseScore `Note::ottaveCapoFret`). A capo that transposes the
  notation or the tab only, and an inactive one, change nothing.
- **`<Symbol>` annotations are drawn** — a standalone `<Symbol>` (a segment annotation, or a child of a note) draws its
  SMuFL glyph by name from its beat's notehead edge on the staff's top line (a note's from the note, on its line), with
  its `<offset>`; a symbol naming its own `<font>` is `4 sp × symbolsSize` and turned by `symbolAngle`, one without is
  the normal size, upright (MuseScore's rule). A name outside the glyph table draws nothing and round-trips.
- **Fingerings are drawn** — piano finger numbers, right-hand guitar letters and circled string numbers are placed per
  chord, centered on the notehead, above or below by MuseScore's rule (another voice and a stem-down chord, or the last
  staff of a multi-staff part; `<placement>` wins), cleared 0.5 sp from the chord, the staff and a beamed stem tip and
  stacked outward a quarter of their ink height apart, a string number circled around its ink (MuseScore's tight
  text box); a lone unbeamed note among other voices takes its fingering 1.5 sp off the note instead; a left-hand
  guitar fingering stands left of its note on its line. They are stacked from the chord's own extremes rather than the
  skyline, do not widen the chord's spacing, and grace-note fingerings are not drawn.
- **Ambitus is drawn** — an `<Ambitus>` draws its two noteheads on the rows their pitches and the clef give (head
  group, head type and mirror honored), the accidentals the key calls for (computed at layout, as MuseScore does), the
  connecting line (0.12 sp, 0.8 sp short of each head; off with `hasLine`) and the ledger lines, in a header column
  between the key and the time signature padded by MuseScore's 0.5 sp `ambitusMargin`. Scores without an ambitus lay
  out exactly as before.
- **Figured bass is drawn** — a `<FiguredBass>` draws its figures under the staff (6 sp from the top line), or over it
  when placed above, the digit of each centered under its note, items stacked a line apart (line pitch and baseline
  measured off MuseScore's own engraving), with accidentals, crosses, slashed digits, parentheses and continuation
  lines (to 1.5 sp past the last chord of the figure's length, within its bar). MuseScore's own MScoreBC font is not
  shipped, so the glyphs are SMuFL's `figbass*` set sized to MScoreBC's digit: a slashed or backslashed digit
  is the raised form where SMuFL has one, the digit with a combining mark elsewhere. Text that did not parse as figures
  draws as its lines.
- **Fret diagrams are drawn** — the grid (`<strings>` strings, `<frets>` rows, 0.7 sp apart), the nut (a hairline when
  offset or `showNut` is off), dots (normal, cross, square, triangle), open / muted markers, every barre, the fret number
  of an offset diagram and the nested chord name above it, vertical or horizontal, centered on its beat's notehead with
  its bottom 1 sp above the staff. The per-string fingering digits and the slur-style barre are not drawn, and the
  diagram is not lifted by autoplace.
- **SMuFL names for annotations** — `SMuFLCodepoint.byName` resolves `ornament*`, `csymAccidental*`, `guitarString*`,
  `strings*`, `fingering*` and `tremolo*` (207 names), so `<sym>` in a harp or string-tunings text and a `<Symbol>`
  naming an ornament draw as glyphs.
- **`CGRect.isEmpty` on the portable geometry types** (Android and WebAssembly builds), as `CGRectIsEmpty`: no width
  or no height.
- **`VoiceAssignment`, on `Dynamic` and `Spanner.HairpinPayload`** (import-fidelity W4): MuseScore's
  `<voiceAssignment>` — the whole instrument (the default), the staff, or the voice it is written in — and an older
  file's `<dynType>`, read as MuseScore 4 reads them and saved where MuseScore writes them (`<dynType>0</dynType>` for
  the staff when saving for MuseScore 3).
- **A dynamic keeps its own text, `<play>` and `<veloChangeSpeed>`** — `Dynamic.text` and `preservedTextMarkup`
  (`nil` while it prints its subtype), `playsBack`, `velocityChangeSpeed` (`Dynamic.VelocityChangeSpeed`), all
  defaulted; `richText`, `displayedRichText` (what it prints when it is not its glyphs) and `customXMLText` (its text as
  MuseScore xml text, what a copy carries).
- **Markers and jumps keep their own properties.** `Marker.elementProperties` / `Jump.elementProperties` read and write
  `<visible>`, `<color>`, `<offset>`, `<placement>` and `<autoplace>`; `Marker.centersOnSymbol` is MuseScore's "Center on
  symbol" (`<markerCenterOnSymbol>`) and `Marker.musicSymbolSize` its `<musicSymbolSize>`. They were kept as unread
  markup. Offset, color and symbol size are written after `<style>`, which would reset them in MuseScore, and a
  marker's offset and color after `<markerType>` too: a type whose side differs from the style read so far re-applies
  the other repeat style, so a Fine read with `repeat_left` or no `<style>` lost both. Layout and the renderers apply
  these properties from the layout changes of this release on.
- **`TextStyleType.repeatLeft` / `.repeatRight`** — MuseScore's repeat text styles (Edwin 10, regular, spatium-dependent,
  18-point symbols), the styles markers and jumps are set in. **Breaking** for an exhaustive switch over `TextStyleType`.
- **MuseScore's Da Coda, Da Doppia Coda and Custom markers** — `Marker.Kind.daCoda`, `.daDoubleCoda` and `.user`,
  which read as `.other` before. `Marker.Kind.isRightMarker` names the types that stand at their bar's end,
  `Marker.Kind.defaultXMLText` the text MuseScore gives a marker of each type, and `Marker.displayedRichText` /
  `Jump.displayedRichText` what one prints: its markup's runs, its words, or for a marker without text its type's
  default — a codetta's two codas, "To ⟨coda⟩", "Fine".
- **`RichText`** (SheetMusicCore) — MuseScore's formatted text: lines of runs (`RichTextRun`: `.text` or `.symbol`),
  each a string or a SMuFL symbol carrying a `RichTextFormat` — bold / italic / underline / strike, font face and size,
  and super- or subscript (`RichTextFormat.VerticalAlign`). Built by MuseScore's own format state machine
  (`TextBase::createBlocks`) from a `<text>` element's markup (`init(markup:)`, `init(content:)`) or from the same
  markup held as a string (`init(xmlText:)`, the `<beginText>` form). `plainText` is the projection a text carrier
  stores: characters in source order, a line break per line, nothing for a symbol.
  `PreservedTextMarkup.richText(ifCurrentFor:)` reads the markup only while it still describes the text.
- **`richText`** on the text carriers layout draws from their runs — `StaffText`, `Swing`, `InstrumentChange`,
  `RehearsalMark`, `Marker`, `Jump`, `Lyric`, `FrameText` — the formatted text its preserved markup describes, while
  the plain `text` is unedited; `nil` otherwise.
- **`SMuFLCodepoint.byName(_:)` resolves the SMuFL names MuseScore writes inside text** — dynamics, metronome notes,
  the segno/coda, fermata, caesura/breath, keyboard and harp pedal, fretboard, figured-bass and articulation families,
  the `text*` family (tempo and swing text notes, beams and tuplets) and the `lyrics*` elisions
  (242 names, `Tools/smufl/glyphnames-text-symbols.json`, extracted by `Scripts/extract_glyphnames_text_symbols.py`).
  `GenSMuFLTables` merges them into the by-name table only; it no longer writes `import Foundation` into the tables.
  The 14 hand-written constants the subset lacks (trill sigils, ottava family) now live in
  `SMuFLCodepoints+HandWritten.swift`, which the generator never touches.
- **`LayoutRichText`** (SheetMusicLayout) — a `RichText` typeset once at layout time, as `LayoutHarmony` is: its
  `lines` (`LayoutRichTextLine`: `runs`, `width`, `ascent`, `descent`), each run a `LayoutRichTextRun` with its
  `content` (`.text` or `.symbol(codepoint:)`) and its `font` (the element's font with the run's bold / italic / face /
  size / script applied, or Bravura at the style's musical-symbol size for a `<sym>`), and the block's `ink`.
  `positionedRuns(at:anchor:)` (`LayoutRichTextPositionedRun`: content, font, baseline) and `decorations(at:anchor:)`
  (`LayoutRichTextDecoration`: the underline and strike-through bars, with their `rect`) place it by the plain-text
  anchor rule, so a single unformatted run measures exactly as plain text does. Pen positions, advances and line
  metrics stay internal: a renderer draws the placed runs.
- **`Tempo` keeps what MuseScore writes beside the number** — `text` (the authored marking as plain text; `nil` while
  derived), `preservedTextMarkup`, `followText`, `textType` (`TempoTextType`: `.normal`, `.aTempo`, `.tempoPrimo`),
  `playsBack` and `preservedMarkup`, all defaulted so every existing initializer is unchanged; `richText` reads the
  authored formatting while it is current. The fingerprint covers the four fields `SetTempo` writes (occupant tags
  111–114), so a score whose tempos are all derived hashes exactly as before.
- **A tempo marking's text, derived or authored.** `Tempo.displayedRichText` is what a marking prints — its authored
  runs, its authored plain text, or the derived marking in MuseScore's palette spelling (the beat's `metNote…` glyph, a
  `space` and `metAugmentationDot`s for a dotted beat, then " = N"). `Tempo.printedNumber(_:)` spells the number to two
  decimals, without a point when integral, and as the empty string when it is not finite.
- **`ResolvedTempoMap`** — the tempo a score plays at, position by position (MuseScore's `TempoMap`): measure-relative
  `Point`s (bps, role `.marking` / `.ramp`, the beat to count it in) with `point(inForceAtMeasure:tickInMeasure:)`,
  `beatsPerSecond(atMeasure:tickInMeasure:)` and `points(inMeasure:)`; `Score.resolvedTempoMap()` builds it. The SMF
  writer's tempo metas, the fermata bookends, the `PlaybackTimeline` cursor timeline, the notated clock and the
  quarter-BPM readout (`effectiveQuarterBpm(at:)`) read it now, and so do the voice walker's breath / arpeggio
  arithmetic and every bar-length walker's breath pause; only `governingTempo` still walks the lane's `<Tempo>`s,
  because it answers which marking governs a position, not what plays there.
- **Gradual tempo changes are their own spanner kind** — `Spanner.Kind.gradualTempoChange` with a
  `GradualTempoChangePayload` (`GradualTempoChangeType`, an optional factor and its MuseScore default, the easing
  `Spanner.ChangeMethod`, `playsBack`) whose other children (hooks, line style, `<Segment>` offsets) are kept and
  written back. They used to decode as `.other` and lose their whole payload on save. Every line spanner now models
  `continueText` and `endText` beside `beginText`.
- **`SetTempo` writes a marking's text and `<play>`** — `SetTempo.Marking.text` (`.keep`, `.derive`, `.set(String)`)
  and `playsBack`, and `Marking.beatsPerMinute` reads and writes the number in the marking's own beat.
  `SetTempo.current(at:in:)` reads the marking as it plays (an "a tempo" its reinstated tempo); `SetTempo.inForce(at:in:)`
  reads what plays at a beat without a marking. `SetTempoIntentWire` carries the two as optional tags 6–8, absent for a
  number-only edit, whose bytes are unchanged while it is unstamped (a stamped one costs 2 more bytes, for tag 9). `Marking.numberEdit` (tag 9) states whether the sender edited the number
  and beat, so a replay applies what was meant even when an earlier tempo changed first; a host stamps it with
  `SetTempo.stamped(_:at:in:)`, and without it (an older sender) the receiver infers it as before.
  **Mixed-version collaboration.** A 4.11.0 client that receives a number-only tempo edit from an older client also
  rewrites the text equation and turns an "a tempo" into an ordinary marking, which the older client did not do. An
  older client that receives a 4.11.0 edit applies the number and beat and drops the text, play and number-edit fields
  (tags 6–9). `stableFingerprint` covers tempo text (tag 111), so such a split is detected but not repaired; groups
  that mix versions should update. Three more differences reach a group that mixes versions: an older client refuses
  an edit message that carries a chant or single-stroke caesura (breath styles 4 and 5) or one of the new marker kinds
  (`.daCoda`, `.daDoubleCoda`, `.user`) as an unknown choice; and an older client keeps a `<PlayTechAnnotation>` or
  `<HarpPedalDiagram>` as a preserved voice element where 4.11.0 lifts it out of the voice as a staff text, so the two
  address every chord after one in its bar by a different element index.

- **`NotatedClock` and `Score.notatedClock(tempoMap:)`** — `seconds(at:clock:)`, `cursor(atSeconds:clock:)` and
  `rehearsalMarks(clock:)` accept a cached clock, so per-frame callers skip the tempo-map build.
- **Text-line spanners keep their line properties** — `Spanner.lineProperties` (hooks, line visibility, line type,
  dash, width, hook heights, `<play>`), `Spanner.chordTextLine` (`HarmonicMark`, `Rasgueado`, `PickScrape`,
  `WhammyBar` were `Kind.other`) and `Spanner.payloadMarkup`: a pedal's variant, a text line's hooks and a `<Segment>`
  offset now survive a save instead of being dropped.
- **`LayoutElement.lineSpanX`** — the X span between a spanner segment's, tie's, glissando's or lyric line's two
  ends, `nil` for any other element.

### Changed

- **Pedals, text lines, palm mutes, let rings and the guitar lines lay out from one text-line geometry** — begin label,
  line, hooks and end label as MuseScore's `layoutTextLineBaseSegment` (`SpannerGeometry.textLineBase`,
  `TextLineBaseParts`, `TextLineBaseStyle`). A pedal is its label and a line (or its hooks, or its ✱), no longer a 'Ped'
  glyph and a ✱ glyph at the two ends. Selection and the skyline see the segment as its parts — each label and each
  piece of line or hook — as MuseScore's segment shape does, so the empty corner above a long line is not part of it.
  Each stroke carries its own dash pattern (`TextLineBaseParts.strokes: [TextLineBaseStroke]`): a dash starts and ends
  every piece, a 90° T hook is always solid, and a dotted line is round dots on a two-line-width period. An end label
  starts at the line's end (the line stops half a space short), as MuseScore's left-positioned end text does; the
  gradual tempo line's end label follows the same rule. The draw program, which cannot draw a round cap yet, draws a
  dotted line as square dots.
- **`Spanner.Kind` gains `chordTextLine`** — a client switching over it exhaustively must handle it.
- **`LayoutElement.spannerSegment` gains a trailing `lineDetail: LayoutLineDetail?`** (default `nil`): the segment's end
  label and its resolved hooks, line visibility, line type, width and dash. Constructions are unchanged; a positional
  pattern needs one more `_`. `LayoutElement.SpannerKind` gains `chordTextLine(Spanner.ChordTextLine)`, and a volta
  segment now carries its authored text as `richText`.
- **Breaking: `HarmonyRendering.runs(for:metrics:style:)` and `caretOffsets(for:metrics:style:)` require the
  chord-symbol case style** — a host that measured with MuseScore's defaults while the score lower-cased its minor
  chords placed the caret against "Cm7" over a drawn "cm7". Pass `LayoutDocument.chordSymbolCase` (new: the style the
  document was laid out with, carried by `subdocument`) or `score.style.chordSymbolCase`. A host that builds a
  `LayoutDocument` itself must pass the score's `chordSymbolCase` (or copy it from the document it rebuilds); the
  initializer defaults to `.museScoreDefaults`, and a lower-cased score's caret then measures the wrong string.
- **`Breath.CaesuraStyle` gains two cases** — a client switching over it exhaustively must handle `.chant` and
  `.singleStroke`.
- **Breaking: `TextStyleType` and `TextPlacementRole` gain the annotation styles** — `TextStyleType` gains
  `expression`, `sticking`, `fingering`, `lhGuitarFingering`, `rhGuitarFingering`, `stringNumber`, `stringTunings`,
  `harpPedalDiagram`, `harpPedalTextDiagram` and `fretDiagramFretNumber` with MuseScore 4's fonts, sizes and symbol
  sizes, and `TextPlacementRole` gains `expression`, `sticking`, `harpPedalDiagram` and `harpPedalTextDiagram`, whose
  `<…Placement>` / `<…PosAbove>` / `<…PosBelow>` style keys a score can now carry. An exhaustive switch over either
  needs the new cases.
- **Breaking: `LayoutElement.figure`** — one layout case for strokes, ellipses and glyph runs (`LayoutFigure`), which
  carries `<Symbol>`s, the ambitus, figured bass, fret diagrams and circled string numbers. Every renderer draws it
  from its primitives — the draw program with the opcodes it already has. An exhaustive switch over `LayoutElement`
  needs the new case.
- **Breaking: `FretDiagram` stores every barre** — `barres` replaces the stored `barre`, and the initializer takes
  `barres:` instead of `barre:`. `barre` stays as the first barre: setting it replaces or removes the first only, so
  `barre = nil` on a two-barre diagram leaves one. `fretOffset`, `showNut` and `orientation` are modeled too, optional
  so an absent tag stays absent. A second barre used to be dropped on save.
- **`LiveChannelPlan.dedupedOrdinal(partIndex:timelineIndex:)` indexes the sound timeline** — the part's instrument
  points and its play techniques' sounds. Without a technique that is the instrument timeline, index for index; with
  one, an `instrumentTimeline(forPart:)` index names another point. Technique strips are numbered after the part's
  instruments in first-appearance order, so a technique added earlier in the score renumbers the technique strips
  after it (instrument strips never move).
- **Staff-text edits and range copies leave play techniques and harp diagrams alone** — `SetStaffText` (and the
  `.setStaffText` intent) never reads, writes, renames or removes an annotated staff text: writing beside "pizz." adds a
  second element, and removing the beat's words — or an empty text-entry commit on a beat whose only text is a
  technique — leaves the technique. A range copy does not carry one, so a cut leaves it in place, a pasted text does
  not replace it, and `Score.rangeTextIDs(for:)` / `rangeTextRemovals(for:)` do not name it — as for the unmodeled
  markup it was before.
- **Breaking: `EditIntent.setDynamic` carries the dynamic's own text** — `setDynamic(at:subtype:xmlText:)`, `xmlText`
  defaulted to `nil`: building it as before still compiles, a pattern binding two values does not, nor does
  destructuring `SetDynamicIntentWire.decoded()`, which returns the text as a third value.
  `SetDynamic(at:subtype:xmlText:)` writes the text with the subtype, as MuseScore's drop does, so the palette's own
  subtype over "subito p" brings back a plain p. The text is read as untrusted — it can come from a peer or another
  app's pasteboard — so its nesting is bounded and a tag or attribute whose name is not a plain word is dropped.
  `SetDynamicIntentWire` carries it as optional tag 4, absent for a dynamic without its own text, whose bytes are
  unchanged. A peer built before tag 4 skips it and applies the subtype keeping its old text, and its fingerprint
  does not hash a dynamic's text, so the two scores differ unnoticed until both update.
- **A hairpin aims where MuseScore 4's playback aims it** (import-fidelity, owner decision c): at the dynamic on its end
  when that dynamic lies in its direction, otherwise one MuseScore 4 level past where it starts — p to mp, mf to f
  (`MuseScoreDynamicLevels`) — instead of staying flat; `<veloChange>`, which MuseScore 4 does not read, no longer sets
  the change. A part of hairpins with no dynamics now climbs a level per crescendo, as MuseScore 4 plays it. Two
  differences stay deliberately: a dynamic written under a hairpin is still a checkpoint the hairpin climbs to (MuseScore
  4's curve writes over it), and the curve is linear whatever `<veloChangeMethod>` says.
- **`Dynamic.defaultVelocity(for:)` is MuseScore's whole `dynList`** (import-fidelity F4.5): sf, sfz, sfp, sfpp, rf,
  rfz, fz, r and s are 112, sff and sffz 126, sfff and sfffz 127, fp and m 96, pf and n 49, z 80, pppppp 1, ffffff 127 —
  all 80 before but the plain levels. A palette `sf` is now saved with `<velocity>112</velocity>`, as MuseScore saves
  it.
- **Breaking: `MarkerGlyph` is removed.** A marker draws its `displayedRichText`; there is no glyph-or-label choice to
  make any more.
- **`LayoutElement.marker` / `.jump` carry `color:` and `placement:`** (defaults nil). Construction sites compile
  unchanged; a positional pattern on either case needs two more `_`.
- **Every marker and jump is measured, reserved and hit-tested by its runs.** Layout typesets each one's
  `displayedRichText` in MuseScore's repeat style (`TextStyleType.repeatLeft` / `.repeatRight`) and `LayoutElement.marker` /
  `.jump` always carry it; one built without `richText` has no ink, box or hit. The marker's `text` payload is the
  printed text's plain projection, no longer its label. A segno or coda used to be hit by its glyph's ink but reserved
  by its label word, and every label was measured in Edwin while drawn in the system face.
- **Breaking: `Marker.Kind` has three more cases** (`.daCoda`, `.daDoubleCoda`, `.user`), so an exhaustive switch over
  it no longer compiles. The raw values of the existing cases are unchanged.
- **`resolvedTempoMap()` skips voices with no gradual tempo change** when looking for ramps (performance).
  `HairpinRamps.collect(tempoMap:)` and `MidiRenderer.renderVoice(tempoMap:)` now require the tempo map; the silent
  120 BPM default is gone. Both are internal, so this is not a public API break.
- **A number edit changes only the equation in a marking's words** (import-fidelity owner decision b): the text is
  read as MuseScore reads it, an equation alone becomes derived, words around an equation get the new number written
  in — counted in the beat the text prints, in the markup too, so the glyph and formatting stay; a host that changes
  the beat itself gets the glyph rewritten with it — and words alone keep their words, the number changing what plays
  only. Editing "Allegro ♩ = 144" no longer saves the old 144 beside the new `<tempo>`. A deliberate deviation from
  MuseScore, whose `updateTempo` never changes a marking's type: an "a tempo" or "tempo primo" whose number is edited
  becomes an ordinary marking with the same words, because an edited number that playback ignored would be worse.
  A host that only toggles `playsBack` on such a marking no longer counts as editing its number. The equation
  rewritten is the one the classifier matched (the first of its beat in document order), in the markup and in the
  plain text alike: a number behind a formatting tag is reached, and one the markup cannot reach drops the stale
  markup and rewrites the same equation in the plain text, never an earlier "x = 3".
- **`LayoutElement.spannerSegment` gains a trailing `richText: LayoutRichText?`** (default `nil`): the typeset label of
  a kind that draws formatted text (a gradual tempo change). Constructions are unchanged; a positional pattern needs one
  more `_` (`case let .spannerSegment(kind, from, to, _, _, _, _, _)`). `LayoutElement` is non-exhaustive by contract.
- **`LayoutElement`'s text cases carry their formatted text.** `.staffText`, `.rehearsalMark`, `.marker`, `.jump` and
  `.textMark` gain a last associated value `richText: LayoutRichText? = nil`. Construction sites compile unchanged; a
  positional pattern needs one more `_` (a new payload member is a minor change for `LayoutElement`, `CONTRIBUTING.md`).
- **Layout measures formatted text by its runs.** A staff or system text, swing or instrument-change text, rehearsal
  mark, marker, jump or lyric whose markup is current carries its `LayoutRichText`. A staff text's and a rehearsal
  mark's placement, and every such element's ink rects, skyline box, rehearsal frame and vertical extent, come from the
  runs; the skyline box takes in the runs' ink, so a symbol taller than its line's text (a segno inside a text marker)
  stays inside it and inside the marker's hit rect. `TextInkGeometry.rehearsalFrame(text:font:origin:sp:frame:rich:)` takes
  the runs as a new last parameter, `rich: LayoutRichText? = nil`. A lyric's ink and skyline box follow its runs, and
  its horizontal spacing, hyphens and melisma rule clear the wider of its plain text and its runs — an elision
  (`<sym>lyricsElision</sym>`) widens the syllable, and a syllable of symbols alone is laid out instead of skipped —
  while its row baseline still comes from the plain lyric font. `LayoutFrameText.richText` and
  `LayoutTitleFrame.PlacedLine.positionedRuns` / `decorations` carry a title block's runs line by line; a rich line
  steps by its own ascent and descent, so a line set larger no longer runs into the next. `CreditTextLine.frame` of a
  formatted credit is the ink of the runs drawn, so a bold or resized title's tap target and inline editor cover it.
- **The plain `text` of a formatted carrier changed.** It is now the characters in source order, with `<br/>` as a
  line break and no `<sym>` names (see Fixed), so `Score.stableFingerprint` of a score holding formatted text differs
  from 4.9.0's for the same file. The MSCX bytes written for unedited markup are unchanged.
- **`FrameText.text` can hold `"\n"`.** A title-block text with a `<br/>` now keeps it as a line break instead of
  joining the lines; a client showing a title, subtitle, composer or lyricist on one line has to handle it.
- **The metronome glyph sits on the text's baseline at MuseScore's tempo symbol size** (20 pt at the reference
  spatium) rather than ink-centered at the text's size, and a number prints to two decimals ("♩ = 74.8"), as the saved
  text says. A text run in MuseScore's `ScoreText` face typesets as music glyphs, so a MuseScore 2/3 metronome mark
  draws as the note it is in every formatted text. `TextInkGeometry.tempoRuns` and `TextInkGeometry.PositionedRun`
  (package) are removed (see Removed for the public `MusicTextRuns`).
- **SMF tempo metas are written into the first track only**, as MuseScore's export does; a `<Tempo>` whose
  `originalStaff` is another staff used to put its meta on that staff's track (and so did not reach a player that
  reads the conductor track alone).
- **`ScoreView(document:…, visibleRect:)` mounts part of a system.** Within a system the rect does not span from end
  to end, only the measures whose frame meets it and the system-level spanners whose span does get layers, and a new
  rect mounts and unmounts the difference, keeping the rest. A horizontal document is one system, so until now it
  was mounted whole whatever the rect: a 508-measure, six-staff score came to 60,667 layers and about 104 MB, against
  4,982 layers and 8.6 MB for a window and a window either side. A rect that spans every system end to end, as a
  vertical reader's band does, mounts exactly what it did before.
- **Laying out a long system is faster**, with identical output. Skyline autoplace measured every element against
  every rect already placed on its staff — after copying them all to drop the ones it ignores — so it grew with the
  square of the system's length; a horizontally engraved score is one system. `Skyline` now indexes its rects by
  column of X and answers the overlap from the rects in the query's columns. A 508-measure, six-staff score laid out
  horizontally: 3.2–3.4 s → 1.1–1.7 s, interleaved on a loaded machine.
- **`ScoreHitTester.hitTest(at:)` no longer measures the whole score when nothing is under the point.** Its element
  rung measured every element and spanner for any point the earlier rungs declined — about 7 ms on a 508-measure
  score, on every pointer move for a host that asks then. It now measures only the systems, measures and spanners
  that could reach the point; the answer is unchanged.
- **`LayoutDocument.cursorFrame(for: .item(…))` reads the item's own measure** before scanning every element of the
  score for it.
- **The AUMIDISynth metronome is no longer built when a `SynthBackend` is injected.** The backend sounds the click on
  its own synth; the extra unit was attached, loaded with the click SoundFont and never heard.

### Removed

- **`MusicTextRuns`** (SheetMusicLayout) — the public splitter of a string into Bravura and text runs. No renderer in
  the package used it once tempo markings were typeset from runs (`LayoutRichText`); a host that split such strings
  itself reads `LayoutRichText` (or `SMuFLCodepoint`) instead.
- **`SpannerGeometry.pedal`, `.hairpinLine`, `.textLine`, `.voltaLabel` and `PedalInkGeometry`** (with `PedalGlyphs`,
  `HairpinLineParts`, `TextLineParts`, `VoltaLabel`) — superseded by `SpannerGeometry.textLineBase`,
  `SpannerGeometry.wedgeText` and `SpannerGeometry.voltaLabelOrigin`.

### Fixed

- **A hairpin line and a wedge draw their authored text, and a volta its authored text** ('poco a poco cresc.', 'Last
  time'); hairpin lines use MuseScore's dashed line and `(cresc.)` continuation; volta labels are MuseScore's bold 11.
  A volta with authored text draws only that text; one without keeps its synthesized endings label. A gradual tempo
  line's dashes are distributed over its length, as MuseScore draws them.

- **Chord-symbol root and bass case follow MuseScore.** `<rootCase>` / `<bassCase>` were decoded with the wrong
  numbers (MuseScore: -1 auto, 0 capital, 1 lower, 2 upper), and the stored case was always honored, where MuseScore
  honors it only with *Automatic capitalization* off and otherwise derives it from the score style: *Lowercase minor
  chords*, *Lowercase bass notes* and *All caps note names* (`ScoreStyle.chordSymbolCase`, read from `<Style>` and still
  saved verbatim). Only a lower or upper case is written back: MuseScore draws auto and capital alike and reads an
  absent tag as capital, so a `-1` in a source file is not kept.
- **The draw program draws a text line's label at the Apple size** (it used the larger jump text size), with the same
  continue/end text, hooks and dashes — Android, Windows, web and the PDF writer follow with no code change.
- **The Apple renderers draw a text line's label in MuseScore's plain Edwin**, not in an italic system font, and draw its
  continue and end text and its hooks (the layer renderer and the Canvas agree).
- **Text-line, palm-mute and let-ring labels that hold only a `<sym>` are no longer empty** — every line label is typeset
  as runs, so a symbol is a glyph.
- **A pedal's hooks survive MuseScore reopening the file with its texts.** MuseScore's pedal reader clears the begin and
  continue texts when it meets a `<beginHookType>` and resets the end text at `<lineVisible>`, so a pedal now writes
  those tags before its texts, as MuseScore does (`TWrite::write(const Pedal*)`).
- **An authored empty line text is kept.** `<beginText></beginText>` is how MuseScore removes a style default (a
  pedal's "Ped", a hairpin line's "cresc."); it decoded as no text and was dropped on save, so the default came back. It
  now reads as `""`, draws nothing and is written back as an empty element.
- **A fermata or breath in a MuseScore file plays at MuseScore's length.** MuseScore omits `<timeStretch>` and `<pause>`
  at its own defaults (2.0 for a plain fermata, 3.0 for long, 4.0 for very long, 0 for every breath and caesura — the
  2.0 in its palette is not a file default; confirmed on MuseScore 4.7.4's MIDI export); ssm read the absent tag as
  1.5 and 0.5. The tag is now read and written against MuseScore's defaults (`Fermata.fileDefaultTimeStretch(for:)`,
  `Breath.fileDefaultPause(for:)`); what folino's menu inserts is unchanged. **A score an earlier ssm saved plays
  differently on reopen** when it holds a fermata or caesura at ssm's old insertion default, which was written as no
  tag: a plain fermata holds 2.0 (was 1.5), a long one 3.0 (2.0), a very long one 4.0 (3.0), a short Henze one 1.5
  (1.25), and a caesura or breath that paused 0.5 / 0.25 / 0.75 no longer pauses. Such a file cannot be told apart from
  MuseScore's own, which already played this way.
- **A MusicXML fermata, breath mark or caesura imports the way MuseScore imports it.** The hold is the subtype's file
  default (2.0 for a plain fermata, where ssm gave 1.5) and the pause is 0 (where a caesura got 0.5), and the
  `double-dot` and `half-curve` fermata shapes and the `single` caesura read as the Henze fermatas and the single-stroke
  caesura instead of the plain fermata and caesura.
- **Every MuseScore fermata subtype draws its own glyph.** Short, long, very short, very long and the Henze fermatas
  drew the plain fermata, and every `*Below` form except `fermataBelow` drew the upright glyph under the staff. As in
  MuseScore, the side is the fermata's placement — its `<placement>`, else below for the second and fourth voice — and
  the glyph is the subtype's form for that side, with its measured ink offsets (`FermataGlyph.placedBelow`,
  `FermataGlyph.drawnSubtype`, `FermataGlyphMetrics.offsets(forSubtype:)`); a MusicXML `type="inverted"` fermata is
  placed below. `LayoutElement.fermata(subtype:)` now carries the form drawn at its side, not the model's subtype, and
  a fermata with no `<placement>` in a second or fourth voice now hangs below the staff (as in MuseScore), including
  one folino inserted there.
- **A pedal mark is drawn at MuseScore's size** — the "Ped." and "✱" symbols in a pedal's label are the music font at
  its full size, as MuseScore sets a pedal's text symbols, not the staff-text symbol size. A whammy bar lies below the
  staff, as MuseScore draws it.
- **A saved fret diagram keeps its offset, nut, size and orientation for MuseScore** — `<fretOffset>`, `<showNut>`,
  `<orientation>`, `<minDistance>` and `<mag>` were written after `<fretDiagram>`, where MuseScore's reader skips every
  child; they now precede it, in MuseScore's order.
- **Changing a dynamic's subtype drops its old text** (import-fidelity F4.6): `SetDynamic` kept the preserved `<text>`,
  so MuseScore went on showing "subito p" over a dynamic changed to f.
- **An `other-dynamics` dynamic saves without `<velocity>`** (import-fidelity): MuseScore's other dynamics have no
  velocity and it writes none; this library wrote the 80 its decoder stands in, so a word like "dolce" gained a tag on
  every save that MuseScore never writes.
- **A dynamic plays in every voice its assignment reaches — both hands of a piano by default** (import-fidelity,
  MuseScore 4 playback — owner decision c): a dynamic or a hairpin plays in every staff and voice of its instrument
  unless its `<voiceAssignment>` narrows it to its staff or its own voice, and on one tick the narrower assignment wins
  — before, a dynamic played in its own voice only, so a left hand without dynamics stayed at mf under a right-hand pp.
  A hairpin is resolved once, on the staff and voice it is written in — it aims only for an end dynamic written there,
  and waits for a two-level change only when the change is written there — and plays that one curve in every voice it
  reaches. A measure repeat replays its source's accents and two-level changes as well as its levels, and a replayed
  level ends a hairpin's hold; it does not yet replay its source's hairpins, which MuseScore 4 does.
- **A repeat or a jump carries the dynamic level in force** (import-fidelity, MuseScore 4 playback — owner decision c):
  a return to bar 1 starts with the level the music left with — a hairpin's held level too, an accent's never —
  instead of mf, and a run of measures hears only the hairpins that reach into it, so a hold from before a repeat's
  start no longer leaks into the repeat. MuseScore's MIDI export still resets to mf; `MidiExportTests` records the
  difference.
- **fp, pf, sfp and sfpp change between their two levels** (import-fidelity F4.4, MuseScore 4 playback — owner decision
  c): the chord on the dynamic plays the first level (f, or p for pf), notes starting during the change take its six
  steps, and the second level (p, pp, f) is the running level from then on. The change lasts MuseScore's
  `velocityChangeLength` — 0.4 s, `<veloChangeSpeed>` slow 0.65 s, fast 0.25 s — at the tempo the map has where the
  dynamic stands. A crescendo starting on one starts once the change is done, from the second level; one ending on one
  aims for its first. Each played its stored velocity throughout before (fp 96, pf 49, sfp and sfpp 112).
- **sf, sfz, rf, rfz, sff, sffz, sfff and sfffz accent their own chord** (import-fidelity F4.4, MuseScore 4 playback —
  owner decision c): the chord on the dynamic's tick plays the accent's level (f, ff, fff), every stroke and grace of
  it, and the level the dynamics had in force before it comes back with the next chord — as in MuseScore 4, not a
  hairpin's held level: an accent after a crescendo drops back to the level the crescendo started from. A crescendo
  starting on an accent starts from its level; one ending on it climbs to it. Each set a running level until the next
  dynamic before, at MuseScore 3's velocity.
- **Dynamics MuseScore 4 does not play no longer change the level** (import-fidelity F4.2–F4.4): fz, m, r, s, z,
  `other-dynamics`, a token MuseScore does not know, and any dynamic with `<play>0</play>` leave the running level, the
  hairpins' targets and their held levels alone (`Dynamic.PlaybackRole.none`); fz, r and s set 112 before,
  `other-dynamics` 80. Niente (`n`) is MuseScore 4's softest level — velocity 1 — so a diminuendo to it fades out; it
  played p (49) before.
- **A dynamic with its own text draws it** (import-fidelity F4.1, F4.2): "subito p", "più ⟨f⟩" and an
  `other-dynamics` word are typeset from their runs (`LayoutRichText.ElementKind.dynamic`) — words in the dynamics style
  (Edwin 10 italic, the dynamic's font override), `<sym>` glyphs in Bravura at the plain glyphs' 4 sp — starting where a
  plain dynamic starts, on its baseline. They drew the bare subtype before, and `other-dynamics` its name. Measured,
  hit-tested, autoplaced and hairpin-snapped by the runs; drawn by both Apple renderers and the draw program (no new
  opcode). A dynamic printing its subtype is laid out exactly as before.
- **A MuseScore dynamic's own text, `<play>` and `<veloChangeSpeed>` are read and saved as the model's**
  (import-fidelity F4.1–F4.3): `<text>` (words, `<sym>` glyphs, formatting) becomes `Dynamic.text` and its markup,
  `<play>0</play>` `playsBack`, `<veloChangeSpeed>` `velocityChangeSpeed`; they are written back where MuseScore writes
  them — `<play>` and `<veloChangeSpeed>` after `<velocity>`, `<text>` last — instead of riding as unmodeled XML that an
  edit could leave stale.
- **A marker's or jump's own properties are applied.** A hidden one draws nothing and takes no space — greyed and
  selectable when invisible elements are shown — and still steers playback (a hidden To Coda or D.S. is common in files
  arranged for playback); its offset moves it before autoplace, as MuseScore does; `<placement>below` sets it under the
  staff; `<autoplace>0` keeps it where it was put; its color reaches every renderer and the draw program; "Center on
  symbol" off aligns a segno or coda marker by its edge; `<musicSymbolSize>` sizes its symbols.
- **PDF import labels its markers as MuseScore does (F3.7):** a Coda `codab`, a To Coda `coda`. To Coda was labeled
  `to-coda`, which no jump targets, and the Coda `coda`, which a D.S. al Coda took for its To Coda. An imported segno
  or coda keeps no text of its own, so it prints MuseScore's glyph for its type; Fine and To Coda keep the words the
  PDF printed, which are their default text too.
- **Saved markers open in MuseScore as the same type, label and text (F3.4, F3.5).** `<markerType>` is MuseScore's name
  (`codab`, `coda`, `codasym`, `dacoda`, `dadblcoda`, `user` for the types MuseScore lacks) where it was this library's
  raw value, which MuseScore read as Custom; it comes after `<text>` and `<label>`, as MuseScore writes it; `<label>` is
  the effective label; and a marker without text writes no `<text>`, so MuseScore gives it its type's default. Markers
  inserted in folino no longer open in MuseScore blank and label-less (and unreachable for its D.S. al Coda), and
  folino's Coda no longer opens as To Coda.
- **MuseScore's marker types read as MuseScore reads them (F3.1–F3.3).** A Coda (`<markerType>codab`) is a Coda — it
  read as an unknown type and printed the word "codab"; a To Coda (`coda`) is a To Coda, no longer a Coda glyph;
  `codasym`, `dacoda`, `dadblcoda` and `user` are their own kinds; a format-4.60 marker without `<markerType>` is a
  Fine. A MuseScore 3 or 4.0–4.5 file, which writes no `<markerType>`, takes each marker's type from its `<label>` as
  MuseScore does. Files this library saved with its old spellings (`toCoda`, `other`, a label-less `coda`, and a
  `coda` its MusicXML or PDF import labeled `coda`, told from a To Coda by its empty or "Coda" text) reopen as what
  they were. A Fine now orders after its bar's segno in playback, as a right marker. MusicXML: `<coda/>` is a Coda
  labeled `codab` (it was labeled `coda`, a To Coda's target), `<sound tocoda>` a To Coda.
- **Markers and jumps stand where MuseScore puts them, autoplaced.** A jump ends on its bar's end barline above the
  staff (it hung below the staff from 4 sp before the barline, running past a final barline); a Fine, To Coda, Da Coda
  ends on the end barline; a segno or coda — and the coda of To ⟨coda⟩ — is centered on its barline; a custom marker
  starts at its bar's start. They are placed last by the skyline, as MuseScore does, so a mark no longer collides with
  a staff text or another mark in its bar, and the system reserves the height they are lifted to.
- **Varied segno, varied coda and codetta draw their own glyphs (F3.6)** — the serpent segno, the square coda, two
  codas — and every marker and jump draws in MuseScore's Edwin instead of the system's semibold face (jumps were also
  italic), the same on Apple and through the draw program: each draws its text's runs, a segno or coda being a symbol
  run of its marker's default text.
- **A hidden spanner (hairpin, pedal, volta, ottava, rit./accel., …) no longer loses its payload on save.** A begin
  side hidden with `<visible>0</visible>` used to be re-encoded as a bare `<prev/>` end marker, which dropped its type,
  factor, easing, text and `<next>`, so MuseScore reopened the score with no ramp. `Spanner.isEndMarker` now carries
  the side explicitly (derived from `visible == false` when absent, set from the payload by the MSCX decoder);
  `visible` means visibility only. The score fingerprint changes only for hidden begin sides.
- **A `<tempo>` of 0 or below, or a gradual tempo change with a factor of 0 or below, no longer traps.** A read
  `<tempo>` is clamped to 5…999 BPM as MuseScore does (`Tempo.clampedBeatsPerSecond`); a stored factor ≤ 0 reads as
  0.01 through `effectiveFactor`; the count-in tempo (`CountInBeats.Result.microsecondsPerQuarter`) no longer divides
  by zero below 0.5 BPM.
- **The notated clock integrates every tempo-map point.** `Score.notatedDurationSeconds`, `seconds(at:)`,
  `cursor(atSeconds:)` and `rehearsalMarks()` used to read only each bar's downbeat tempo; seek-bar totals and scrub
  positions now agree with `PlaybackTimeline` and the SMF through a rit./accel. or a mid-bar tempo marking.
- **A tempo marking hangs on its first baseline, and `<sym>space</sym>` advances in the music font** (import-fidelity
  W2): `tempoAlign` is LEFT, BASELINE, so the first baseline sits at `tempoPosAbove` (2 sp over the top line) or, with
  `<placement>below`, `tempoPosBelow` (3 sp under the bottom one) — the line a gradual tempo change's label hangs on —
  where ssm centered the text on that point and drew a tempo half a space lower than the `rit.` beside it. The tempo is
  placed by its top-left like that label (`LayoutRichText.anchor(for: .tempo)` is `(0, 0)`), and autoplace takes its
  side from where it sits. A `space` symbol is U+0020 in the ScoreText family at the symbol size
  (`TextBase::createBlocks`), so a dotted tempo's note-to-dot gap is the music font's space, not the text font's.
- **Gradual tempo changes draw as MuseScore draws them** (import-fidelity F2.7): the label in the tempo change style
  (Edwin 12 bold, symbols at 12) — `<beginText>`, `<continueText>` on a later system, nothing when the file has none —
  and a 0.15 sp line dashed at 6 / 9 line widths from half a space after it, above the staff
  (`LayoutElement.SpannerKind.gradualTempoChange`; `SpannerGeometry.gradualTempoChange`). The label sits on its
  baseline with the line lifted half its width above it (`tempoChangeAlign` LEFT, BASELINE), 2 sp over the staff
  (`tempoChangePosAbove`). They used to draw as a solid generic text line.
- **Breath pauses and arpeggios follow the tempo where they stand** (import-fidelity F2.9). A caesura's pause is
  converted to ticks at the tempo map's value at the breath — in the voice walk, in `measureTicks` (and so in every
  bar-length consumer: the repeat plan, swing, hairpins, ottavas, fermata bookends) and in both `PlaybackTimeline`
  walks — instead of at 120 BPM in all but the first staff's voice 0. Audio, every staff and the cursor now agree after
  a pause at any tempo; an arpeggio spreads at the same tempo on every staff.
- **After a repeat jump the SMF plays the notated tempo** (import-fidelity F2.10). At a jump's target the first track
  re-states the tempo in force there when the track plays another one there and nothing on that downbeat states it,
  so audio and the cursor (which already replayed each span at its notated tempo, as MuseScore's playback does) no
  longer drift apart after a rit. or a tempo change before a repeat — or after a fermata ending the bar before the
  jump, whose restore takes the tempo of the bar that follows in notation. MuseScore's own export carries the previous
  tempo across the jump; `testVoltaTemp`'s reference differs from this SMF by exactly that one event.
- **A fermata on a bar's first chord holds on every pass of that bar, and only there.** The SMF filed its hold's
  start under the bar ENDING on that barline, so it fired wherever that bar ended: a fermata on the bar after `:‖`
  slowed the whole repeated pass from the jump back, and one on a repeat target's or a second ending's downbeat did not
  hold on the pass that jumped there. The cursor, which times each pass by its own bar, already played it this way.
- **Gradual tempo changes play** (import-fidelity F2.7): rit., rall., accel. and the other eight MuseScore types ramp
  the tempo map as MuseScore does — from the tempo in force where the change starts to that times its factor
  (`<tempoChangeFactor>` or the type's default), in `max(8, ticks / division)` eased steps (`<tempoEasingMethod>`), a
  step never overwriting a tempo text, `<play>0</play>` leaving the line silent. MuseScore's own `tempomap_tests.cpp`
  expectations pass against its own scores. The SMF, the cursor timeline, the notated clock and the count-in follow.
- **"a tempo", "tempo primo" and a muted marking play as in MuseScore** (import-fidelity F2.1, F2.2, F2.6). The tempo
  map takes MuseScore's text pass: "a tempo" that follows its text reinstates the tempo in force where it stands,
  "tempo primo" the first ordinary marking (or 120 BPM), a marking with `<play>0</play>` sets nothing, and one position
  holds one tempo, the last marking there winning. The SMF, the cursor timeline, the notated clock and the count-in
  all follow. `Score.effectiveTempo(at:)` returns what plays at a position, with the beat to count it in;
  `governingTempo(at:)` still returns the governing marking.
- **A tempo marking draws what it says** (import-fidelity F2.1–F2.5): "a tempo", "tempo primo", Italian terms,
  "Allegro ♩ = 144" and "♩ = ♪" draw their own text and formatting instead of a regenerated "♩ = N". Every marking is
  typeset from runs (`LayoutRichText`) on the layer tree, the Canvas and the draw program alike, so its ink, its skyline
  and its pixels agree.
- **A MuseScore tempo marking opens and saves as written** (import-fidelity F2.8). `Tempo.decode` keeps the marking's
  text and formatting, `<type>` (a tempo, tempo primo), `<play>`, `<followText>` and the children nothing models; a
  text that is exactly the marking this library prints decodes as derived, so a marking made here stays derived after
  a save and a reopen. Saving writes MuseScore's order (`<play>`, `<tempo>`, `<followText>`, `<type>`, …, `<text>`) and
  the authored text verbatim instead of rewriting every marking as "♩ = N". A `<Tempo>` without text opens hidden, as
  MuseScore opens it.
- **Formatted text keeps its characters in order and its line breaks.** A `<text>` holding markup read its own
  characters first and its tags' afterwards, so `<b>Solo</b> ad lib.` read "ad lib.Solo", a `<br/>` vanished ("poco a
  pococresc."), and a `<sym>`'s SMuFL name leaked in as text. Staff and system text, swing and instrument-change text,
  rehearsal marks, expression, fingering, sticking, capo, string tunings, figured bass and glissando labels now read
  characters in source order, `<br/>` as a line break and `<sym>` as nothing — it is a glyph. Markers and jumps, which
  read only the `<text>` element's own characters, keep formatted words (`<b>D.S. al Coda</b>`). An unedited text still
  writes its markup back byte for byte.
- **A glissando label that is only a symbol survives a save.** It projected to empty text and was read back as a
  cleared label.
- **A formatted lyric is sung and drawn.** `<text><i>Ah</i></text>` read as an empty syllable, which layout skipped.
  A syllable of symbols alone is drawn and saved back with its markup, rather than skipped as an empty one.
- **A chord symbol's `<name>` no longer takes in a symbol's name.** It read a child element's characters after its
  own, so `C7<sym>coda</sym>` read "C7coda"; it now reads the characters in source order and nothing for a `<sym>`.
- **The title block keeps its line breaks and its bold lines.** A `<br/>` in a title, subtitle, composer or lyricist
  text joined the lines, and a text written entirely inside `<b>` was dropped — from the score and from the saved file.
  A title line holding only symbols is now kept (with empty text) instead of dropped.
- **A line spanner's begin text no longer prints its markup.** MuseScore writes `<beginText>` as an escaped string
  (`&lt;b&gt;rit.&lt;/b&gt;`), and a text line, palm mute or let-ring label drew the tags literally. The label is now
  the text's plain projection (`RichText(xmlText:)`).
- **Formatted text draws formatted on Apple.** Bold, italic, underlined, struck-through, resized and super- or
  subscript runs, and SMuFL symbols inside text (`senza <sym>keyboardPedalPed</sym>`, a coda inside a marker), draw run
  by run in the CALayer tree, the Canvas / PDF path and the title block, at the positions layout measured. Every text
  used to draw in one font. A marker whose text is only a symbol (`<text><sym>segno</sym></text>` with no
  `<markerType>`) drew its `<label>` as a word ("segno") — its plain text is empty, so layout fell back to the label;
  it now draws the glyph.
- **Formatted text draws formatted on Android, Windows, the web and in the portable PDF writer.** The draw program
  carries each run as the opcodes it already had — a `.text` per text run inside its own `setTextStyle`, a SMuFL
  `.glyph` per symbol, a stroked line per underline or strike-through — at the positions layout measured, anchored as
  the Apple renderers anchor each kind. Staff text, lyrics, rehearsal marks, markers, jumps and title lines are
  covered, and so are tempo markings (typeset from runs, see above); expression text marks still emit plain text on the
  wire, and their formatting arrives with the dynamics workstream. No opcode was added and the wire stays v8, so no reader changes. A `<font face>`
  override reaches the wire only as the face id `TextFontMapping` can name; Apple honors the face itself.
- **`PlaybackEngine.teardown()` lets go of the score.** It kept the last prepared score, so a host sharing one engine
  across windows held the last closed score, model and all, for the rest of the process; and a `reloadSoundfont`
  after the teardown re-prepared that score and restarted the graph. The new SoundFont now waits for the next
  `prepare(score:)`, as it does on an engine that never had a score.

## [4.10.0] - 2026-10-14

### Added

- **`ScoreView(document:…, visibleRect:)`** mounts only the systems whose frame meets `visibleRect`, in document
  coordinates. The view keeps the document's full size, so scrolling, hit testing and overlays that map document
  coordinates are unaffected; an unmounted system is simply not drawn. `nil`, the default, mounts every system, as
  before. A host scrolling a long score passes its viewport grown by however much it wants ready beyond it: every
  mounted system is a full layer tree, and a 500-measure, six-staff score came to 65,000 layers and about 100 MB with
  all of them mounted.

### Changed

- **Relayout of a long score is several times faster**, with identical output. Measured on a 508-measure, six-staff
  score with 4,300 lyrics, interleaved against 4.9.0 on the same machine: a one-note edit in vertical mode
  58–64 → 18–22 ms, a relayout that hits the cache throughout 51–56 → 18–21 ms, and a one-note edit in horizontal mode
  3.9–4.0 s → 0.28 s. Four costs went:
  - The system and placement cache keys compared a score-wide table of every lyric's melisma length on every lookup.
    The table held nothing but each lyric's own `ticks`, which the keys already carry in their measures; it is gone.
  - `LayoutSystem` rebuilt its `eventColumns` index on every copy — once when packing moves a system down, and once for
    each spanner pass. A copy now keeps its base's index, which depends only on the measures and spatium it shares.
  - The skyline pass built two `Set`s for every pair of shape rects it compared, to ask whether they were a dynamic and
    a hairpin.
  - Every slur and line spanner re-derived its staff's measure durations to resolve its end.
- **Opening a score and changing its width is faster**: `AppleFontMetricsProvider` caches its per-string answers —
  `typographicWidth`, `inkBounds`, `textInkBounds` — by text and font, and the layer renderer caches Bravura fonts per
  size, SMuFL glyph outlines and set lines of text. Each used to build a fresh `CTLine` or glyph path per occurrence.
  Each cache empties itself at a fixed size.
- **A system that only moved keeps its layers.** The incremental renderer rebuilt every system below an edit that
  changed one system's height, because it compared each system's `origin`; the layer tree is drawn in system-local
  coordinates and never reads it.
- **The SwiftySynth backend no longer holds its SoundFont's samples in memory** (swiftysynth 0.3.0). The font is read
  in place from a mapping of its file, so only the samples a score actually plays are paged in, as clean pages that do
  not count toward the app's memory footprint. With the ~200 MB General MIDI font, that was ~205 MB of dirty memory
  for as long as any score was open. To keep a not-yet-played instrument from reading the disk on the render thread,
  the backend reads in every preset a loaded sequence sounds, and every program the mixer sets, on a utility thread
  first.

### Fixed

- **A metronome turned down to zero and back up mid-playback stays on the beat** (SwiftySynth backend). At zero gain
  the click is not rendered, so its transport froze exactly as a mute freezes it, but only un-muting reseeked it to
  the score's position; every click after turning the volume back up came late by however long it had been silent.

## [4.9.0] - 2026-10-13

### Added

- **`AndroidPlaybackEngine.playPreview(noteId, pitch, durationMillis, velocity)`** (Android) — sounds `pitch` in
  `noteId`'s place, on the instrument the note's staff plays there, with the same ring, supersede and release as
  `playPreview(noteId)`. For a note no `NoteID` names: a grace note, which its host auditions through its parent's
  `NoteID` — same staff, same tick — at the grace's own pitch.

### Changed

- **The Android engine's `replaceScore` keeps the transport**, as the Apple engine's has since 4.8.0: a playing engine
  keeps playing, a paused one stays paused, and the cursor and the loop are found again in the edited score at the same
  measure and offset, through the same `PlaybackTimeline` helpers the Apple engine now uses
  (`measurePosition(ofCursor:)`, `cursor(at:)`, `measureLoop(of:)`, `loopRange(at:)`). An Android host edits the
  prepared score in place, so the engine keeps a copy of the score it last prepared to measure against
  (`nativeSnapshotScore`) and carries both across in Swift (`nativeCarryCursor`, `nativeCarryLoop`).
  `AndroidPlaybackEngine.JniBridge` gains `snapshotScore`, `releaseScore`, `carryCursor` and `carryLoop`, whose
  defaults keep no copy — a bridge that does not implement them still stops and rewinds on a swap.
  `WindowsPlaybackEngine.replaceScore(with:)` still stops and rewinds.

### Fixed

- **A chord's trailing grace notes stand before what follows it.** They stood a fixed 1.5 sp per grace right of their
  own chord, and that much was added to the chord's spacing weight. MuseScore appends them to the next segment that
  holds anything on the staff (`ChordLayout::appendGraceNotes`): they now stand right before the next chord or rest,
  in any voice — left of that chord's own leading graces — or before the barline when nothing follows in the bar, and
  their room is a collision floor on that gap rather than an addition to it.
- **A grace keeps the distances MuseScore's padding table gives it.** 0.45 sp (`graceToMainNoteDist`) is a grace
  head's distance from a note or rest; from an accidental it is 0.35 sp scaled by the two items' sizes, from a barline
  `noteBarDistance`. A grace's flag keeps 0.35 sp (scaled) from a note, a rest, and an accidental it would cross — it
  used to ride over every accidental, through the sharp of the note it led into when the two stood at one height. An
  accidental wholly above or below the flag still lets it pass.
- **A grace note's stem goes up whatever its pitch.** Graces took a note's rule, so one on or above the middle line
  pointed down. MuseScore (`ChordLayout::computeUp`) sends every grace's stem up and turns it only for voices — down in
  the second voice, as the staff's notes go.
- **An Android pause with nothing playing leaves the transport where it stands.** `AndroidPlaybackEngine.pause()`
  stopped the score and click players whatever the state, so a pause that arrived while paused or prepared — a lost
  audio focus, a media controller's pause — undid a seek made since: fluid_player applies a seek on its next render,
  so the stop re-seated it at its stale tick, and a player stopped before its first play refuses any later seek past
  tick 0 (FluidSynth 2.4.6). The next play started away from the cursor the readout showed. Only a running
  transport's players are stopped now.
- **The Android transport resolves its positions against the score it is playing.** The cursor and the time readout,
  seeks, the loop and the count-in were resolved against the score behind the prepared handle — which an Android host
  edits in place and adopts only later — so an edit that added or removed time before the playhead moved the cursor
  away from the music until the edit was adopted. They now resolve against the engine's copy of the score it prepared,
  the one `replaceScore` carries the transport from, as the Apple engine resolves against the timeline it prepared.
  A note audition, `earliest(of:)` and an export still read the score as it stands.
- **An Android note audition sounds the instrument its staff plays at that note.** `playPreview(noteId)` always used
  the part's opening instrument, so a note after a mid-score instrument change was heard in the wrong one. It now
  routes through `PreviewRouting` — the rule the Apple and Windows engines apply — via `nativePreviewRoute`, with the
  instrument changes of the score the engine prepared, whose channels are the ones on the synth.
  `AndroidPlaybackEngine.JniBridge` gains `previewRoute`, whose default does not route: a bridge that does not
  implement it still sounds the opening instrument. `previewNoteOn(pitch, onStaff)`, the held note, still sounds the
  opening instrument: it has no tick to route by (Apple's takes one).
- **Transposing a whole score, or a long range, no longer slows down with the square of its length.** For every chord
  it visited, the range walk rebuilt the staff's bar-length table and the transposition rescanned the staff's key
  signatures from bar 1, and the session planned a whole-score transposition three times per apply. The walk now reads
  both off tables built once (asserted unchanged by its steps in debug builds), and the session plans `.transposeScore`
  once, handing back the planned composite as it does for `.deleteRange`. The edited score is unchanged — byte for
  byte, in five transpositions of a 130-bar, six-part score and their undos. On that score a whole-score transposition
  went from 0.23–0.33 s to 0.011–0.019 s in release and from 11–21 s to 0.16–0.18 s in a debug build; a range over the
  whole score from 0.38 s to 0.03 s, and from 16–18 s to 0.4 s.
- **MusicXML grace notes import as grace notes.** The importer ignored `<grace>`, so each grace was read as an
  ordinary note of its `<type>`: it took voice time, overfilled its measure and pushed everything after it late, and
  the grace itself was lost. Graces are now read as MuseScore reads them (`importmusicxmlpass2.cpp`): a slashed one
  is an acciaccatura, an unslashed one an appoggiatura — or `grace4` / `grace16` / `grace32` by its `<type>` — a
  `<chord/>` grace joins the grace chord before it, and they lead into the next chord of their voice. Graces a slur or
  wavy line ends on, and graces left at the end of a measure, lean back on the chord before them as after-graces. One
  difference from MuseScore: graces wait for a chord of their own voice, where MuseScore pools a measure's graces
  across voices.
- **`SheetMusicEngine.version` reads `4.9.0`.** It had stayed at `2.0.1` through every release from 2.1.0 to 4.8.0, so
  all of them stamped alike and a host comparing the stamps of its two Android images could not tell them apart.

## [4.8.0] - 2026-10-11

### Changed

- **`PlaybackEngine.replaceScore(with:)` keeps the transport.** It used to stop and rewind like `prepare(score:)`, so
  a host that took each edit into playback sent its player back to the top of the piece, and one that read the
  cursor going nil as the end of the score took the swap for it. Now a playing engine keeps playing, a paused one
  stays paused, and the cursor and the loop are found again in the edited score at the same measure and offset — the
  coordinate an edit elsewhere leaves standing, where a notated tick or a positional item ID would not — kept inside
  the score when the edit shortened it. A paused backend engine is seated silently, so `currentTimeSeconds` already
  agrees with the cursor. The full-prepare fallback (a changed channel layout, the AUMIDISynth path) carries the
  transport over too. `WindowsPlaybackEngine.replaceScore(with:)` and the Android engine's `replaceScore` still stop
  and rewind.

### Fixed

- **A chord's leading grace notes stand clear of its accidentals.** Each grace stood a fixed 1.5 sp further left of
  its chord, so a grace on a note with an accidental was drawn over the accidental. The group is now laid out the way
  MuseScore lays it (`TLayout::layoutGraceNotesGroup`): right to left, 0.3 sp between graces (`graceToGraceNoteDist`)
  and 0.45 sp clear of the chord's own ink, accidentals included (`graceToMainNoteDist`). A grace's flag keeps clear of
  the noteheads to its right only, riding over their accidentals as it does in MuseScore.
- **Leading grace notes take only the room their gap lacks.** They added 1.5 sp per grace to the previous column's
  spacing weight, which the system's stretch then multiplied, so one acciaccatura spread its beat several staff spaces
  wider than MuseScore does. The group is now part of its chord's left ink — a collision floor on the gap, as
  MuseScore's shapes are — and graces on a bar's first chord widen the bar's lead-in instead of being drawn across its
  barline. A mid-bar clef before such a chord stands left of its graces. Trailing graces are unchanged.
- **A paused graph rebuild before the SoundFont has loaded resumes where it paused.** `restartGraphPreservingState()`
  (a SoundFont reload, an audio configuration change) kept the cursor on that path but left the transport stopped, so
  the next `play(from: nil)` started at the top of the piece. It now pauses there, as a paused score swap does.

## [4.7.0] - 2026-10-11

### Changed

- **`SetMeasureRepeat` replaces the bar's music, as MuseScore does.** It used to refuse any bar that was not already
  an empty single voice, so writing a `%` over a bar of notes — or over the two voices of rests a whole-bar delete
  left behind — did nothing. Now the notes and rests become the sign (voice 1) or go (the upper voices), and
  everything else in voice 1 — signatures, clefs, barlines, annotations — stays in order; undo brings the bar back
  whole. Still refused: a bar already in a group, and one whose upper voice holds anything but notes and rests.
- **`DeleteRange` over a whole bar leaves one voice.** When the range covers every timed slot of every voice of a
  bar, the upper voices that held nothing but notes and rests are removed rather than each left as a measure rest of
  their own; one carrying a dynamic or another non-timed element stays. A partly covered bar is unchanged.

### Fixed

- **`WAVEncoding` and `AIFFEncoding` on a 32-bit host.** Their size limits were `Int(UInt32.max)`, which traps where
  an `Int` is 32 bits, so the first header written on WebAssembly crashed. The limits now clamp to what an `Int`
  counts before the header is taken off, and a frame count whose byte size overflows saturates instead of trapping.

## [4.6.0] - 2026-10-11

### Added

- **Audio-file export on Windows.** `WindowsPlaybackEngine.exportAudioFile(to:score:format:range:progress:)`, the
  Apple engine's signature and errors: WAV and AIFF in every `PCMBitDepth` (`.float32` AIFF is AIFF-C, written at the
  URL given), and M4A through Media Foundation's AAC encoder (44.1 or 48 kHz, 96–192 kbit/s); not MP3, which macOS does
  not write either. The file is the engine's own render — the same synths, transport and output stage
  the speakers get — pulled as fast as FluidSynth computes, and it runs to where the transport ends: the whole
  unrolled score, repeats included. A live engine renders through an offline twin and keeps playing.
  `WindowsPlaybackEngine.canExport(_:)` says what the running Windows can write: Media Foundation is loaded at run
  time, so a Windows "N" edition without the Media Feature Pack still starts and simply has no AAC.
- **`WindowsPlaybackEngine.Output`** — `.offline(sampleRate:)` makes an engine that opens no audio device, for
  exporting; `.defaultDevice`, the default, is what it always did.
- **`WAVEncoding`** and **`AIFFEncoding`** in SheetMusicAudioCore: RIFF/WAVE and AIFF / AIFF-C bytes for a host that
  writes no audio files itself.

### Fixed

- **Apple: an exported file ends where the score does.** It stopped at the onset of the score's last beat — a one-bar
  4/4 at 120 exported 1.5 s of its 2 — and, for a score with repeats, at its notated length while the sequencer was
  playing the unrolled one. The render now lasts from the range's start to its end on the unrolled clock.

## [4.5.0] - 2026-10-08

### Added

- **Incremental annotations for existing PDFs.** `PDFIncrementalAnnotator` reports each page's displayed size
  and appends ink and highlights while preserving the original bytes and existing annotations. Classic
  cross-reference tables, xref streams, and object streams are supported; encrypted or unreadable files fail
  cleanly, and so does a stream that would decode past 32 MiB rather than inflate until memory runs out.
  Nonfinite or unrepresentable annotation geometry is omitted by both PDF writers.
- **Page annotations in vector PDF exports.** `ScorePDFWriter.write` accepts ink with clipped filled appearances
  and rectangle highlights with multiply blending, addressed by zero-based page index. Files without annotations
  retain their existing bytes.
- **`ScorePDFWriter.write(_:fonts:title:drawsPageChrome:annotations:)`** — `drawsPageChrome: true` prints the
  score's header and footer (`score.style.pageChrome`, macros from `score.metaTags`) in the margins of `.page`-mode
  pages, by `PageChromeRenderer`'s rules: what Apple's `PDFExporter` prints, now for the portable writer (Windows,
  Android). Off by default, so existing callers write the same bytes. Annotations are drawn over the chrome.
- **`ScorePageOptions.drawsInvisibleElements`** (and `drawsInvisibleElements:` on `LayoutBridge.computePages` /
  `encodePagesWithSpans`) — `false` keeps the room a `showsInvisibleElements` layout gives invisible elements and draws
  nothing in it: the container elements, the invisible spanners and invisible notes inside visible chords, as
  `ScoreCanvasDrawing.drawSystem(drawsInvisibleElements:)` does for Apple's print. `true`, the default, draws them
  gray as before.

### Changed

- **The PDF importer and the incremental writer read PDF syntax with one parser.** The object model, the object
  parser and `/FlateDecode` that `SheetMusicPDF`'s reader and `SheetMusicPDFWriter` each kept are one internal module,
  `SheetMusicPDFSyntax`: the writer parses strictly (malformed syntax is unreadable) and the importer leniently (it
  keeps what it read), from the same code; the content-stream tokenizer reads its names and strings through it too.
  For the importer this brings the writer's limits — nesting deeper than 64 levels is refused rather than recursed
  into, and a stream that would decode past 256 MiB is skipped like an undecodable one — and two readings the writer
  already had: a name keeps one character per byte, so two names that are not valid UTF-8 no longer decode to the same
  string, and an unescaped end of line in a literal string reads as a line feed.
- **`libSheetMusicAndroidJNI.so` exports its `Java_*` entry points and nothing else.** The AAR's build
  (`Scripts/android-build-libs.sh`) links it with `Scripts/android-jni-exports.map`; before, it exported every public
  symbol of every module linked into it — 16,592 names, 73 of them looked up by the JVM — and carried their symbol
  tables. No library links against it, so nothing else needed them. The flag is set by that script alone
  (`SWIFT_SHEET_MUSIC_JNI_LIBRARY=1`), so a consumer that resolves this package by version still never sees
  `.unsafeFlags`.
- **The AAR ships only the Swift runtime libraries something in it loads.** `Scripts/android-build-libs.sh` stages
  the DT_NEEDED closure of `libSheetMusicAndroidJNI.so` and `libSwiftJava.so` (and `libswiftCore.so`, which the Java
  side loads by name) instead of the SDK's whole runtime directory. FoundationNetworking, FoundationXML,
  `_Differentiation`, SwiftOnoneSupport, Distributed, RegexBuilder, `_Volatile` and Observation are no longer in it —
  about 6 MB per ABI every consumer's APK carried. A host whose own Swift library needs one of them stages it itself.
- **The WebAssembly size check left the push path and only warns.** `Scripts/wasm-size.sh` was the longest step in
  CI — a second, release-mode build of the whole portable graph, 14 of the wasm job's 28 minutes — so every push to
  `main` and every release waited on a ceiling that is a line drawn at ordinary growth, not a limit anything depends
  on. It now runs nightly at 06:00 JST and on demand (`.github/workflows/wasm-size-nightly.yml`), an over-ceiling
  result is a warning on that run (the script exits 2 for it, distinct from being unable to measure), and
  `Scripts/preflight.sh --wasm` warns and carries on. The regression it was built for, a plain `import Foundation` in
  a portable target, stays a hard failure through SwiftLint's `no_foundation_umbrella` in the Lint job.

## [4.4.0] - 2026-10-07

### Added

- **`nativeMeasureColumnIDs(scoreHandle:)`** (Android JNI, Kotlin `SheetMusicJNI.nativeMeasureColumnIDs`) — the
  measure column identities of the score the cached layout was built from, as `[MeasureColumnIDWire]` index-aligned
  with its measures (`""` for an unassigned column), read from the cache entry's own score so the table describes the
  same revision as the layout anchors are drawn against. A host maps a stored anchor's identity back to a measure index
  through it, so ink follows its bar when bars are inserted or deleted before it. Empty for an unknown handle or no
  cached layout.
- **`nativeEditingHitTarget(scoreHandle:xMm:yMm:)`** (Android JNI, Kotlin `SheetMusicJNI.nativeEditingHitTarget`) —
  the raw `ScoreHitTester.hitTest(at:)` answer for a tap, as the `ScoreItemIDCodec` item its target names
  (`selectableItem`), re-addressed past the cached layout's hidden staves like `nativeEditingHitTest`. That verb's
  policy drops clefs, engraved elements and text on purpose; a host that selects the thing clicked reads this beside it.
- **`AndroidPlaybackEngine.replaceScore(scoreHandle)`** (Android) — adopts an edited score without rebuilding the
  synth: the SoundFont presets, the metronome synth, the output stream and every mixer setting stay, and only the
  player and the click sequence are rebuilt from the re-rendered score. Returns a `ScoreReplacementOutcome`
  (`SWAPPED_IN_PLACE` / `FULLY_PREPARED` / `IGNORED_WHILE_EXPORTING`), mirroring Apple's
  `PlaybackEngine.replaceScore(with:)`: a changed channel layout, or an engine with nothing prepared, falls back to a
  full `prepare`. The transport returns to the start and the loop is cleared, as after `prepare`.
- **`LayoutDocument.staffBands(verticalPaddingSp:)`** (`SheetMusicLayout`) and **`StaffBand`** — every staff's band
  in every system: from the staff's start to the end of the system's staff lines, over its barline span, widened by
  the padding above and below. The one implementation of the rectangle a host shades to highlight a staff.
- **`nativeStaffBands(scoreHandle:verticalPaddingSp:)`** (Android JNI, Kotlin `SheetMusicJNI.nativeStaffBands`) —
  those bands for the cached layout as `[StaffBandWire]`: the staff in full-score addressing (re-addressed past the
  cache entry's hidden staves, which have no band) and the rectangle in document millimetres. Empty for an unknown
  handle or no cached layout.
- **`installFontMetricsTable(_:)`** is now reachable from **`SheetMusicPages`**. It lived in `SheetMusicBridgeCore`,
  which is not a product, so a host laying out a print with `ScorePages.compute` without CoreText — Android's PDF
  export — had no way to install the measured table first. Same signature; nothing called the old location.
- **Print resources in the Android AAR** (`SheetMusicComposeAndroid`, `assets/fonts/`): `Edwin-Italic.otf`,
  `Edwin-Bold.otf`, `Edwin-BdIta.otf` and `sheet-music-styled.smft`, so an Android host can lay out and write a PDF in
  Swift with the faces the writer embeds and a table whose bold and italic records measure them. About 533 KB.
- **`ScorePDFFonts(outlines:)`**, **`ScorePDFGlyphOutline`** and **`ScorePDFTextStyle`** (`SheetMusicPDFWriter`) — for
  a character neither its face nor a fallback file carries, the outline the host's text engine draws it with: closed
  contours in em units, y up from the baseline. The writer fills it at the character's pen position, scaled by the font
  size, in the current color, after the line's text object, and keeps the character as invisible text so the PDF can
  still be searched for it. Asked once per character and style; without one, the character is invisible text alone,
  byte for byte as before. For a host whose fallback fonts cannot be embedded — Android's CJK system faces are CFF.

### Changed

- **`.setKeySignature` / `.setTimeSignature` declare a key or meter a bar only inherits, instead of planning to
  nothing.** Only a bar that already declares that value (bar 0 declares the score's whether or not one is written)
  is a restatement now. The declaration bounds a change written before it — a key runs, and a meter re-bars, only up
  to the next declared one — so a host changes just a span by writing the value that should come back at its end
  first, as MuseScore keeps such a signature (`undoChangeKeySig`, `cmdAddTimeSig`). A meter declared at a bar that
  inherits it is written into the leading run on every staff without re-barring: the barlines are already where it
  puts them.
- **A clef written after a bar's first chord or rest is drawn small**, as MuseScore draws it (`Sid::smallClefMag`,
  `LayoutEngine.smallClefMag` = 0.8); a clef at the head of a bar stays full size. `LayoutElement.clef` gains a
  `mag` member (default 1) that every renderer — the CALayer and Canvas paths and the draw program the Android,
  Windows and PDF renderers read — applies to the glyph's point size, about its reference line; the clef hit
  rectangles shrink with it. A client that destructures the case binds one more value.
- **A clef a bar opens with is drawn at the end of the bar before it, small, before the barline** — MuseScore's
  spelling of a clef change at a barline (`undoChangeClef` moves such a clef to the end of the previous bar), and no
  longer full size after the barline with a header column of its own. A bar that opens a system still draws the clef
  in its header, and the system before announces it the same small way (MuseScore's courtesy clef). Not after a
  section break, nor after a bar collapsed into a multi-measure rest. The model is unchanged: the clef stays in the
  bar it governs, and every glyph of it names it there (`LayoutEngine+BarlineClef`).

### Fixed

- **The Android draw program tints a selected clef or engraved element** — a signature, a barline, a tie, a
  dynamic… Its selection tint bracketed only notes, rests and tuplets, so a clef or mark a click had selected drew
  black. It now attaches the tint the way Apple's renderer does: a clef by `.clef(anchor)`, everything else by
  `LayoutElement.elementItemID`. A tinted mark in the "Show Invisible" pass restores that pass's gray after itself.
- **The Android draw program keeps the "Show Invisible" gray after a selected or author-colored element** in that
  pass. A selected hidden chord, rest or tuplet, or a hidden lyric, tempo mark or beam with its own color, reset the
  paint to black, so its own stem and every invisible element drawn after it lost their gray.
- **A clef written in the middle of a bar no longer draws on top of the note it governs.** The layout placed it at
  the next column's own x and the spacing made no room for it. It now stands before that column, its ink 0.8 sp clear
  of the notehead (`Sid::clefKeyRightMargin`) or 0.6 sp of the chord's leftmost accidental, and the column's
  collision floor reserves its width, so the note before it is kept clear at any stretch.
- **A clef written after a bar's last chord or rest stands before the barline.** It used to be drawn where no column
  was found for it — at the start of the bar's content, over its first note. MuseScore spells a clef change at a
  barline this way, so every such change in an imported score was drawn there. It now stands 0.5 sp before the
  barline (`Sid::clefBarlineDistance`), and the measure keeps room for it after its content
  (`TickAggregate.trailingClefWidth`).
- **Picking a symbol (C, ¢) over a pickup bar draws it.** The pickup's own signature was rewritten in place with the
  new numbers only, so the symbol never appeared and the edit left an undo step that changed nothing.

## [4.3.0] - 2026-10-05

### Added

- **`ScorePDF`** (Windows, `SheetMusicRenderWindows`) — a PDF opened by Windows' own PDF engine
  (`Windows.Data.Pdf`, reached through WRL in `CDirect2D`): its page count, each page's size in millimetres, and
  `writePNG(page:pxPerMM:to:)` for a thumbnail. `Sendable`, so a host opens it off the UI thread; a path may separate
  with `/` as `URL.path` does on Windows. Throws for a file Windows cannot read.
- **`ScoreSurface.setPDF(_:)`** (Windows) — the surface shows a PDF's pages where `setPages(_:)` shows a score's: the
  same `Frame`, page placement (millimetres from each paper's top-left) and overlays. A PDF page costs what its content
  costs however little of it is drawn, so pages are cached a page at a time — whole up to a 4096 px side, past that the
  part around the view — and drawn on a worker thread of their own, never in a frame. **`isDrawingPDFPages`** says a
  host should keep drawing frames until the pages it asked for arrive; **`unreadablePDFPages`** names the pages Windows
  could not draw, which show blank and are not retried.
- **`SheetMusicPages`** — a portable product with `ScorePages`, `ScorePageOptions`, `ScorePagePlacement`,
  `PageRectMM` and `PagePointMM`, moved out of `SheetMusicRenderWindows` (which re-exports it, so a Windows host's
  imports are unchanged): a score laid out and cut into pages, for any host that draws or writes them.
- **`SheetMusicPDFWriter`** — a portable PDF writer: `ScorePDFWriter.write(_:fonts:title:)` writes `ScorePages` as a
  vector PDF in Swift alone, each face embedded once and whole (Type0 / CIDFontType0 over `FontFile3 /OpenType`,
  Identity-H, a `ToUnicode` map), text placed at the installed metrics provider's offsets, a character the face lacks
  kept as invisible text so the PDF can still be searched. `ScorePDFFonts` takes the five faces (Bravura and Edwin's
  four), which the Windows renderer bundles; through `system:` the platform UI face the notation labels were measured
  in; and through `fallback:` the fonts the host's text engine draws a line's other characters in (Japanese, most
  often) — host files (`ScorePDFFontFile`, a collection's face included) embedded as TrueType (`CIDFontType2`,
  `FontFile2`) cut to the glyphs drawn, when their license allows. Its output reads back as music through
  `SheetMusicPDF`'s Swift reader.
- **`ScorePDFFonts.windows()`** (Windows) — the screen's faces for a PDF: the bundled ones, the Segoe UI file
  DirectWrite draws the notation labels from, and the fonts DirectWrite falls back to for characters neither has.
- **`windows-render-probe --pdf` / `--write-pdf`** (Windows probes) — the PDF surface's timings, cache and parity, and
  the writer's output drawn by Windows against the same pages drawn by Direct2D.
- **`LayoutSystem.rangeBoxRect(selectedIDs:metrics:)`** and **`StaffMetrics.rangeBoxLineWidth`** — the range
  selection's outline on a system, in system coordinates, for a renderer without Core Animation (a Windows reader
  draws it as an overlay). `ScoreLayerBuilder.drawRangeBoxes` now strokes this rectangle, so Apple's box is unchanged:
  the time the selection occupies rather than its ink, and the end staves' own line spans. Moved from SheetMusicUI.

### Changed

- Missing score-column IDs now derive from their source index using reserved actor `UInt64.max - 1`. If a partial
  file already uses that candidate, ascending missing columns take the first unused counter from reserved actor
  `UInt64.max - 2`, starting at one. Both actors are excluded from random allocation. The same input bytes produce
  the same column IDs across parses and devices; existing IDs and all other elements' allocation remain unchanged.
  An edited v4 save persists these IDs. Hosts sharing annotations must deploy this rule on all platforms together.
- Annotation anchor primitives divide collapsed multi-measure rests into equal-width source-measure slots.
  `resolveAnchor(at:)` returns the slot's measure and tick zero with a slot-relative offset; `anchorReferencePoint`
  resolves interior measures to their slot's left edge. Non-collapsed layouts retain their existing behavior.

### Fixed

- **Bold and italic text on Windows is as wide as the layout measured it.** The Windows renderer draws Edwin's own
  bold, italic and bold-italic faces, but laid them out by the web's metrics table, whose styled records keep the
  regular face's advances (the browser strokes and shears the regular outlines). A bold title or tempo mark therefore
  drew wider than its measured box. `SheetMusicRenderWindows` now bundles a table of its own
  (`GenFontMetrics --family-styles`): the web's Bravura and regular Edwin, and styled records measured from the styled
  files. Web and Android are unchanged.
- **The system face's caret offsets on Windows include kerning.** `WindowsFontMetricsProvider` measured the system
  face's widths and ink through DirectWrite's laid-out text but answered its caret offsets with lone advances; it now
  answers them from the same layout, so a character placed at its offset — as the PDF writer places them — sits where
  the screen draws it.
- **The Swift PDF reader reads compressed streams on Windows and WebAssembly.** `PDFFlate` asked zlib for
  `windowBits` 47 (zlib or gzip, detected); the zlib vendored there is built with `NO_GZIP`, which refuses 47, so every
  `/FlateDecode` stream failed to inflate and every PDF read as one without content (`pdf.content.empty`). A
  `/FlateDecode` stream is always the zlib format, so the reader now asks for exactly that (15). Apple's path
  (Compression) and Android's system zlib are unaffected.

## [4.2.0] - 2026-10-04

### Added

- **`LayoutDocument.editingMeasureHit(at:)`** — the bar a point falls in, for the tap that lands inside a bar but on
  none of its elements: a staff owns its own lines ±1 staff space, bars are half-open in x, and a collapsed
  multi-measure rest answers its whole run (`EditingMeasureHit.measures`). Ask `editingHitTest` first; this one answers
  for every point inside a bar. Moved from folino so Apple and Android editors run one rule.
- **`nativeEditingMeasureHitTest`** (Android) and **`EditMeasureHitCodec` / `EditMeasureHitWire`**
  (`SheetMusicEditWire`) — `LayoutDocument.editingMeasureHit(at:)` across the JNI boundary, full-score addressed
  through the cached layout's hidden staves like `nativeEditingHitTest`. The Kotlin model and codec
  (`EditMeasureHit`, `EditMeasureHitCodec`) are generated beside `EditCaretFrame`.
- **`editingMeasureHit`** (WebAssembly) — the browser twin of `nativeEditingMeasureHitTest`, lowered to scalars
  (`EditMeasureHit`) like `editingHitTest`.
- **`nativeResolveFullScoreAnchor` / `nativeFullScoreAnchorReferencePoint`** (Android) — the anchor primitives in
  full-score addressing, for a host that stores anchors and lets the reader hide staves. A layout with staves hidden
  numbers its staves after the filter, so the existing pair stamps a captured stroke with the filtered staff and draws
  a stored one against it. The new pair translates both ways through the hidden set the cached layout was computed
  from, the rule `nativeEditingHitTest` follows, and an identity on a hidden staff answers the `spMm == 0` sentinel.
  Same wires; with nothing hidden, the same bytes. The existing pair is unchanged.
- **`LayoutOptionsWire.writtenPitch`** — set it to draw each transposing part at the pitch its player reads
  (`Score.writtenPitchView()`), applied after the clef overrides and before `transposeSemitones`, Apple's order. It is
  off by default, so every existing host keeps concert pitch, and it is opt-in because a host that transforms the score
  itself before handing it over (a Windows host feeding `ScorePages`) would otherwise move a transposing part twice.
  Appended as wire tag 19 with a default; the generated Kotlin `LayoutOptionsWire` gains `writtenPitch: UByte = 0u`.
  The flag lives on `LayoutOptionsWire` only (Android, and direct `LayoutBridge` / `computePages` callers): the
  browser's `LayoutOptions` and Windows' `ScorePageOptions` do not expose it. `LayoutOptionsWire` also gains a public
  `drawsWrittenPitch` accessor.
- **Caret geometry for engraved text and harmony names.** `FontMetricsProvider.caretOffsets(text:font:)`
  returns single-line UTF-16 boundary positions; `characterIndex(forOffset:text:font:)` chooses a legal
  grapheme boundary. `selectionOffsets(text:font:range:)` returns visual selection fragments, including
  disjoint spans for mixed-direction text on Apple. Apple uses full CoreText shaping; portable providers
  default to cumulative grapheme advances and a conservative selection span.
  `HarmonyRendering.caretOffsets(for:metrics:)` follows rendered text and accidental runs,
  including generated root/bass/parenthesis placement, without adding indices outside `Harmony.name`.
- **`LayoutBridge.PagePlacement`** and `LayoutBridge.pagePlacement(document:options:pageHeightMM:margins:)`: where
  `encodePagesWithSpans` draws a document's points — each page's top in document points and the margins it is moved
  in by — with `page(containingDocumentY:)`, `pageMM(fromDocumentX:y:page:)` and its inverse. A host placing its own
  marks (ink, a playback cursor) on `.page`-mode pages reads the numbers the drawing used; `.vertical` and
  `.horizontal` are one unlifted page without margins. The page cut and lift are shared with the drawing, so the two
  cannot drift.
- **Windows: `ScorePages.placement`**, a `ScorePagePlacement`: that mapping for the pages a surface draws, in the
  module's own types (`PagePointMM`), since `LayoutBridge` is not a product.
- **Windows: `ScoreSurface.Overlay.fillPath(page:id:figures:argb:)`** and `PagePointMM` — closed figures in page
  millimetres filled as one nonzero shape, so a translucent ink stroke is laid down once where it crosses itself.
  Drawn straight through Direct2D, without a draw command per vertex. The on-screen probe measures 300 such strokes
  per frame (`ink 300 strokes work p99 <= 16 ms`).
- **Windows: `WindowsPlaybackEngine.currentTimeSecondsContinuous`** is public, as on the Apple engine: the score time
  continuous between frames, for a pitch bar.
- **Windows: `WindowsPlaybackEngine.onOutputDeviceRemoved`** — called when the device playback was going through
  went away (unplugged, disabled, removed), as opposed to a new default taking over while it stays, which
  `deviceLost` / `deviceRecovered` report alike. Arrives between the two, at most once per loss, usually before the
  stream reopens on the new default; the engine itself plays on, so pausing — what the Apple hosts do on
  `.oldDeviceUnavailable` — is the host's call. A handler rather than a new `Event` case, so an exhaustive `switch`
  over `Event` keeps compiling.
- **Tenuto-staccato (louré).** `ChordArticulation.Kind.tenutoStaccato` reads and writes MuseScore's
  `articTenutoStaccatoAbove` / `…Below`, draws SMuFL U+E4B2 / U+E4B3 clear of the staff (MuseScore's
  `isDouble()` placement), and plays from the instrument's "portato" preset, 67% when it names none. It decoded
  as `.unknown` before, so a part marked this way showed and played nothing. `LayoutElement.ArticulationKind`
  and `ScoreArticulationKindWire` (appended, choice 8) gain the same case, and so does the Kotlin
  `ScoreArticulationKind` model.
- **The rest of MuseScore's Articulations palette.** `ChordArticulation.Kind` gains `tenutoAccent`,
  `marcatoTenuto`, `staccatissimoStroke`, `staccatissimoWedge`, `stress`, `unstress`, `softAccent`,
  `softAccentStaccato`, `softAccentTenuto`, `softAccentTenutoStaccato`, `muteOpen` / `muteClosed`
  (`brassMuteOpen` / `brassMuteClosed`), `harmonic` (`stringsHarmonic`) and `upBow` / `downBow`
  (`stringsUpBow` / `stringsDownBow`), with `ChordArticulation.Kind.modeled` listing every known kind. Each reads
  and writes its MuseScore subtype — the five technique marks bare, since they have no `Above` / `Below` pair
  (`hasPlacementVariants`) — and draws its SMuFL glyph: the technique marks and the marcato range above the staff
  (MuseScore's `AnchorGroup::OTHER` and forced-up marcato), the combined forms clear of it. Playback follows each
  mark's halves the way `accentStaccato` always has: the stroke and wedge play as staccatissimo, the soft-accent
  forms from their staccato / tenuto / portato half, `tenutoAccent` and `marcatoTenuto` at full length with the
  accent velocity. These decoded as `.unknown` before and showed and played nothing. `LayoutElement.ArticulationKind`,
  `ScoreArticulationKindWire` (appended, choices 9–23) and the Kotlin `ScoreArticulationKind` model gain the same
  cases.
- **Laissez vibrer as an articulation.** `ChordArticulation.Kind.laissezVibrer` reads and writes
  `articLaissezVibrerAbove` / `…Below` — how MuseScore before 4.5 stored the mark — and draws SMuFL U+E4BA / U+E4BB
  clear of the staff. It plays as written. It decoded as `.unknown` and showed nothing before. MuseScore 4.5's own
  form, a `<LaissezVib>` tie on the note, is not modeled and still rides through as preserved markup.
  `ScoreArticulationKindWire` (appended, choice 24) and the Kotlin model gain the case.
- **MusicXML import reads articulations.** `<notations><articulations>` and the bow, stopped, open and harmonic marks
  under `<technical>` become `Chord.articulations` by MuseScore's table (`convertArticulationToSymId`):
  `strong-accent` is marcato, `spiccato` the staccatissimo stroke, `detached-legato` the louré, `stopped` / `open` the
  brass mutes, a natural `harmonic` the string harmonic.
  `placement` sets the side, as does a `strong-accent`'s `type` when no placement is given. A `<chord/>` tone's
  marks join the host chord, each kind once. They were dropped before.
- **`Clef.writtenClefType`** — the clef a reader sees with Concert Pitch off: `transposingClefType`, else the
  concert type.

### Changed

- **MuseScore 3's ornaments decode as ornaments.** MuseScore 3 (and 4.0) wrote a trill, mordent or turn as an
  `<Articulation>` with an ornament SymId; it decoded as an `.unknown` articulation. It now lands in
  `Chord.ornaments` as the `ChordOrnament` it names, with its `ornamentStyle` and `play`, as MuseScore 4.1 converts it
  on load (`CompatUtils::replaceOldWithNewOrnaments`) — every ornament kind this package models, while
  `brassMuteClosed` stays an articulation. A v4 encode writes it as `<Ornament>`; a v3 encode writes the
  `<Articulation>` back. The engraver and the MIDI renderer still read no ornament, MuseScore 4's or 3's, so nothing
  draws or sounds differently yet: the change puts both spellings in the one place that work will read.

### Fixed

- **Windows: a preview started in the same moment as a pause is no longer cut.** FluidSynth's stopped player sends
  All Sound Off on its channels in its next rendered block, and a preview note-on that arrived before that block went
  with it — most of the time, since the next block is up to a device period away. The engine now holds a preview's
  messages until that block is rendered and sends them right after, at most one 64-frame block (1.3 ms at 48 kHz)
  late.
- **A `.vertical` page is as wide as its widest system.** It was cut at the requested width, so a measure wider than
  the line — which the engine gives a system of its own — ran off the page and was clipped by a renderer that clips
  at the page (Windows, Android). The page now widens to that system's right edge, the rule `.page` sheets with
  margins already follow; music that fits keeps the requested width, byte for byte.
- **A page whose music fits its line is no longer a rounding error wider.** A justified system can end an ulp past
  the line in floating point — on Windows' portable metrics a 180 mm page came out 180.00000000000003 mm, and on the
  Mac `.page` with margins widened `testVoltaDynamic`'s sheets to 210.00000000000006 mm. Only an overflow of more than
  0.01 pt now widens a page, in both modes.
- **`writtenPitchView()` draws each clef's transposing type**, as MuseScore does whenever Concert Pitch is off.
  It drew the concert clef over written-pitch notes, so a bass part saved with F 8vb (concert) / F 8va
  (transposing) read two octaves away from where it sits. `clefInForce(at:)`, `authoredClef(at:)` and the
  clef intent's no-op check read `writtenClefType` to match.
- **A transposed note keeps the accidental its bar calls for.** `writtenPitchView()` and `transposed(bySemitones:)`
  re-derived every glyph from the key signature alone, so an A♭ that cancels an A♮ earlier in the bar lost its ♭.
  A note now shows a glyph exactly when the stored one did, spelling its new alteration; a microtonal glyph
  passes through.
- **MIDI import keeps notes shorter than half a grid step.** Both ends snapped to the same grid point and the
  note was dropped — which emptied whole drum parts written as fixed blips (a 10-tick hit at 480 PPQ). Such a
  note now keeps one step, MuseScore's `findQuantizedNoteOffTime` rule, and a drum note is lengthened to the next
  hit in its voice, the end of its beat or the barline (MuseScore's `minimizeNumberOfRests`), so an eighth-note
  hi-hat reads as eighths.
- **MIDI import measures bars by the conductor track's meter.** The bar timeline read time signatures from the
  note-bearing tracks only, so a Format 1 file — meter on track 0, which carries no notes — imported a 3/4 piece in
  4/4 bars under a 3/4 signature. Every track's time signatures count now, as in MuseScore's `createMTrackList`.
- **MIDI import ends on a whole bar.** The last bar stopped at the final note's release whenever that fell inside
  the bar — always, for a file whose only notes are drum hits, since a drum slice carries no `endOfTrack`. MuseScore
  rounds the end up to the barline (`createMeasures`), and so does the importer now.
- **A staccatissimo clears the staff.** It hugged the note like a staccato dot, but MuseScore puts it in neither the
  staccato nor the tenuto category (`Articulation::computeCategories`), so `layoutCloseToNote()` is false and it sits
  outside the staff like an accent. A staccatissimo on a note inside the staff moves out.
- **A clef always writes `<transposingClefType>`.** A `<Clef>` naming only its concert type reads back in MuseScore
  with the transposing type at G (`TRead::read(Clef*)`), and MuseScore shows the transposing type by default — so a
  bass clef set in folino opened in MuseScore as a treble clef. The decoder folds a transposing type equal to the
  concert one to `nil`, so such a clef still reads back equal to itself; the MusicXML decoder spells its one clef the
  same way.

## [4.1.0] - 2026-10-02

### Added

- **A range copy, paste and repeat (`R`) carry the staff and system texts inside the range.** They live in the
  system lane, which the range copy never walked, so ⌘C / ⌘V and `R` dropped every "pizz." in the range. A staff
  text is carried when its staff is covered and a system text when the range covers the canonical staff (MuseScore
  keeps system text on the top staff's track); the clipboard payload carries them through the `.mscx` round trip,
  and a paste replaces a text of the same kind on the same beat and staff and leaves every other text alone, as
  MuseScore's paste does. Two same-kind texts on one beat travel as two.
- **`Score.rangeTextRemovals(for:)`** — the `.setStaffText(anchor:text: nil, isSystemText:)` removals a host composes
  before `.deleteRange` to make a Cut take the range's texts with it, one per anchor and kind.
- **A range selection lights the staff and system texts its copy carries.** `SelectionExpansion.selectedIDs(for:in:)`
  adds them to a `.range`, so every renderer tints them through the layers a selected text already uses.
  `Score.rangeTextIDs(for:)` and `Score.rangeTextIDs(inRangeFrom:to:)` name them as the layout does
  (`LayoutElement.textID`), resolved by the copy's own rule, so what is lit and what is copied are one set.

### Changed

- **`SetStaffText` stores the text as given**, leading and trailing spaces and line breaks included, as MuseScore
  does: a staff text ending in a line break keeps its empty last line, which a caret that has just broken the line
  needs to see engraved. A text that is nothing but whitespace is still refused as `.emptyStaffText`. A host that
  relied on the trimming should trim before writing.
- **`NoteDuration.resolved(in:)` answers in the decoder's spelling**: the named case for an undotted base value
  (`.whole` for a 4/4 bar, not `.fraction(1/1)`), a `.fraction` for anything else (`NoteDuration.canonical(_:)`). A
  note typed into an empty bar is now `==` to itself after a save and load, with the same `stableFingerprint`.

### Fixed

- **MuseScore keeps a glissando this package wrote.** The begin side was written with a bare `<next/>` and the end
  note carried nothing, so MuseScore's connector reader (3.6.2 and 4.x) discarded the spanner. Both notes now carry a
  `<location>`, and a `.v3` target writes `<glissandoStyle>` in MuseScore 3's spelling (`whitekeys`, `blackkeys`,
  `diatonic`, `portamento`), which the decoder now accepts too.
- **A multi-line staff or system text above a staff pushes that staff down by all of its lines.** The staff spacing
  read the text by its bottom anchor alone, so a three-line text above a lower staff rose into the lyrics of the
  staff above it.

## [4.0.0] - 2026-10-01

Windows joins the supported platforms, the draw program moves to wire v8, and the compatibility shims 3.x kept are
gone. Every source change a host may need is under Changed and Removed, each with who it affects and what to do.

### Added

- **Windows (x64) is a supported platform.** On a Windows host with the swift.org Swift 6.3.3 toolchain the package
  builds the Apple-free shape Android builds — Core, MSCX, MusicXML, MIDI, Loader, Layout, AudioCore, EditWire, Zip
  and PDF import — and its tests pass there. Two Windows-only products draw and play a score:
  `SheetMusicRenderWindows` (Direct2D + DirectWrite) and `SheetMusicAudioWindows` (FluidSynth + WASAPI). The manifest
  recognizes a Windows host by itself; no environment variable is needed. The README's Windows section covers the
  toolchain, the FluidSynth DLL and what a host calls.
- **`ScoreSurface` draws draw-program pages on screen** (`SheetMusicRenderWindows`). Its `attach` creates a
  composition swap chain for the app's XAML `SwapChainPanel` — the app hands it to
  `ISwapChainPanelNative::SetSwapChain` — sized in physical pixels, so text and lines are not stretched at 150 % or
  200 %, and `resize` follows the panel's size and composition scale. A score's `ScorePages` (`setPages(_:)`) are
  rasterized into tiles by walking only the systems that cross each tile, and kept in a 64 MB least-recently-drawn
  cache; each `draw(_:)` blits the visible tiles and draws the frame's overlays — a playback cursor, selection
  frames: `.fillRect` / `.strokeRect` on a `PageRectMM` — on top. `setPages(_:)` with pages of the same count and
  sizes as those shown (a selection tint, an edit that kept the pagination) drops only the tiles the changed systems
  reach. While a zoom gesture runs (`Frame.isGesture`) the settled tiles are drawn scaled, and 100 ms after its last
  frame they are rasterized at the new scale. When the device is lost the surface rebuilds it and its tiles, and
  `draw(_:)` returns `.deviceRecreated(newSwapChain:)` for the app to attach again. Use a surface on the thread that
  created it.
  Measured in a release build on a 2-core Core i5 at a display scale of 2: first frame 21.6 ms, scroll p99 14.6 ms,
  zoom-gesture p99 6.6 ms, settle 35.8 ms.
- **`ScorePages.compute(score:pageWidthMM:pageHeightMM:options:)` lays a score out for `ScoreSurface`**
  (`SheetMusicRenderWindows`), per a `ScorePageOptions`: the display options the Android bridge takes, typed —
  the mode (`.vertical`, `.horizontal`, `.page`), the staff size, hidden staves and clef overrides by `StaffAddress`,
  transposition, lyrics, the `LayoutBreakPolicy`, multi-measure rests, the `MeasureNumberPolicy`, the system gap,
  the title block, the grace and small note sizes and the engraving spacing — with `nil` where those options mean
  "the engine's own". `ScorePageOptions.default` is what the portable bridges lay out with when given no options. The
  result keeps the `LayoutDocument` and the filtered score, and `tinted(argb:ids:)` re-encodes the same pages with a
  selection drawn in a color, as Android's selection re-encode does. The pages' draw commands stay inside the
  package: no public signature in `SheetMusicRenderWindows` names a type of `SheetMusicBridgeCore`, which is not a
  product. In `.page` mode `ScorePageOptions.pageMarginsMM` (a `PageMarginsMM`, `.zero` by default) puts the pages on
  paper as the Apple page deck does — engraved into the printable width, cut by the printable height and drawn inside
  the margins, every page widened alike when the music overflows the printable width, as `pageSizeMM(_:)` reports.
- **`Direct2DPageRenderer.renderPNG(pages:page:pxPerMM:fontFiles:to:)` writes one page to a PNG** through the same
  walker — a thumbnail, an image export. The same walk is how the parity gate compares Windows with the Mac: over
  the 30 sample scores, the Direct2D pages differ from the Mac's CoreGraphics walk of the same pages by 0.004 % of
  pixels on average.
- **`installWindowsFontMetrics(tableBytes:)` installs the layout's font metrics on Windows.** It installs
  `sheet-music.smft` (the measured Bravura and Edwin table the web and Android packages ship) and measures the
  platform UI face — Segoe UI, which notation labels are laid out and drawn in on Windows — with DirectWrite, through
  the same text layout the renderer draws with, so a right-aligned part label ends where the layout anchored it
  (within 0.5 px, checked on Windows). Call it once, before the first layout. It throws when the bytes do not decode
  or Segoe UI cannot be resolved.
- **`SheetMusicRenderWindows` bundles the fonts and the metrics table a Windows host needs**, so a host no longer
  copies them out of this repository: `ScoreSurface()` draws with the bundled Bravura and four Edwin faces
  (`ScoreSurface.bundledFontFiles` lists their paths), and `installWindowsFontMetrics()` installs the bundled
  `sheet-music.smft`, which matches the package revision by construction. They are SwiftPM resources, so a deployed
  app ships the `swift-sheet-music_SheetMusicRenderWindows.resources` folder beside its executable. The
  `fontFiles:` / `tableBytes:` forms stay for a host that ships its own; a Mac test pins every bundled copy byte-equal
  to its source.
- **`WindowsPlaybackEngine` plays a score with the Apple `PlaybackEngine`'s operations, under the same names and
  argument labels** (`SheetMusicAudioWindows`):
  - preparing: `prepare(score:)`, `replaceScore(with:)`, `reloadSoundfont(resolver:)`, `teardown()`;
  - transport: `play(from:in:countIn:)`, `pause()`, `stop()`, `seek(to:)`, `seek(toTimeSeconds:)`, `skip(by:)`;
  - loops: `setLoop(from:to:)`, `setLoop(from:throughEndOf:)`, `clearLoop()`;
  - speed and pitch: `setRate(_:)`, `setTranspose(semitones:)`, `setMasterTuning(cents:)`;
  - mixer: `setVolume`, `setMuted`, `setSoloed` and `setProgram(forChannel:to:)` over `mixerChannels`, the metronome
    strip included; `setMasterGain(_:)`, `setMasterOutputStage(_:)`, `startLevelMonitoring(_:)` /
    `stopLevelMonitoring()`;
  - previews: `playPreview(noteID:in:duration:velocity:)`, `previewNoteOn(pitch:onStaff:velocity:atTick:)`,
    `previewNoteOff(pitch:)`;
  - state: `state`, `currentCursor`, `currentTimeSeconds`, `totalTimeSeconds`, `loopRange`, `diagnostics`, and
    `onEvent` for what happens without a call — the end of the score, the output device lost and recovered.

  FluidSynth renders — the score and the metronome each on a synth driven by FluidSynth's own MIDI player, as on
  Android — and WASAPI plays in shared mode. The count-in's handover, the loop's wrap, the end of the score and a
  preview's note-off are decided on the audio thread between 64-frame chunks, so none of them waits on the UI thread.
  The output follows the default device: a device change or loss reopens the stream on the current default at the
  engine's rate, keeping the state and the position, and an engine made with no device at all works and stays silent
  until one appears. The score plays through the resolver's `defaultGMSoundfontURL`, one General MIDI SoundFont.
  Controls come from one thread; `onEvent` and the level handler run on the audio thread. On the Windows machine the
  scripted playback checks — drift, seeks, loops, rate, count-in, mixer read-backs, a forced device loss — pass 52 of
  52, with no underruns.
- **The layout bridge returns each page's commands with a span per system** (`LayoutBridge.computePages`, in the
  package-internal `SheetMusicBridgeCore`; what `ScorePages` is built on): the system's contiguous range of the
  page's commands and a frame holding everything those commands paint, spanners that reach past the system included.
  A renderer that draws a page in pieces walks only the systems crossing a piece, and a span walked alone from the
  default state paints what the full walk paints there. `computeWithDocument`'s bytes are unchanged.
- **`MasterTuning.effectiveCents(tuning:transposeSemitones:isPercussion:)`**: the cents a channel is retuned by — the
  A4 calibration plus the transposition on a melodic channel, the calibration alone on percussion. The Apple and
  Windows engines both call it.
- **Draw program wire v8** (the format change itself is under Changed): `DrawCommand.fillPath`,
  `DrawProgram.FontID.system` and `DrawCommand.TextStyleFlag.semibold`; on the web `fillPath`, `FontId.system` and
  `TEXT_STYLE_SEMIBOLD`; in Kotlin `DrawCommand.FillPath`, `FontID.SYSTEM` and `TextStyleFlag.SEMIBOLD`. Every
  draw-program reader — Direct2D, Compose, the web canvas and the Mac parity walk — now fills sloped beams with the
  corners the Apple renderer uses, and the Windows renderer draws notation labels in Segoe UI Semibold where the
  Apple renderer uses the system semibold. Over the 30 sample scores the Windows pages now differ from the Apple
  renderer by 0.521 % of pixels on average, the notation labels' ink excluded since the two platforms' system faces
  differ by design; with 3.x's wire it was 1.117 %.

### Changed

- **`MixLevel` and `MasterOutputStage` moved from `SheetMusicAudioApple` to `SheetMusicAudioCore`**, which the
  Windows engine shares. Affects code that imports `SheetMusicAudioApple` directly and names either type; the
  `SheetMusicAudio` umbrella re-exports both modules, so its users are unaffected. Migrate:
  `import SheetMusicAudioCore`.
- **`ScoreReplacementOutcome` moved from `SheetMusicAudioApple` to `SheetMusicAudioCore`** (the Windows engine's
  `replaceScore(with:)` returns it too). Affects the same code as the entry above. Migrate:
  `import SheetMusicAudioCore`.
- **`WindowsPlaybackEngine` (Windows only) now mirrors the Apple `PlaybackEngine`'s operations**, and the surface it
  had on the `windows-support` branch before this release is gone: `init(soundFontPath:)`, `load(_:)`, `play()`,
  `position`, `totalPlayerSeconds`, `isAtEnd`, `isRunning` and `channelPrograms`. Affects anything written against
  that probe-stage surface; no earlier release shipped it. Migrate: `init(soundfontResolver:metronomeClickProvider:)`,
  `prepare(score:)`, `play(from:in:countIn:)`, `currentCursor`, `currentTimeSeconds`, `state`, `onEvent`.
- **`SynthBackend` no longer supplies defaults for `play(afterCountInSeconds:)`, `setMetronomeVolume(_:)`,
  `setUnrolledTimeMap(_:)` and `makeOfflineInstance(sampleRate:)`** — each default silently dropped a feature. The
  `isReady`, `onReadyChanged` and `isAtEnd` defaults stay. Affects custom `SynthBackend` conformers, test doubles
  included, that relied on any of the four; `SwiftySynthBackend` users are unaffected. Migrate: implement all four.
  The old behavior, if it is really what the backend means: `play(afterCountInSeconds:)` calls `play()`, the two
  setters do nothing, `makeOfflineInstance` returns `nil` (the export then falls back to AUMIDISynth). A time-based
  transport that ignores `setUnrolledTimeMap` seeks into the wrong measure-play on any score with repeats.
- **`PlaybackEngine.previewNoteOn(pitch:onStaff:velocity:atTick:)` and the Windows engine's twin no longer default
  `atTick` to `0`.** Affects every caller of `previewNoteOn` that omitted `atTick`. Migrate: pass the tick of the
  note's position (the caret or selection tick). The channel is resolved at that tick, so after a mid-score
  instrument change only the right tick auditions the new instrument; `0` always sounds the part's opening one.
- **`FontMetricsProvider` no longer supplies defaults for `textInkBounds(text:font:)` and `leading(font:)`**, so a new
  provider cannot inherit the approximation without saying so (the `renderingTextFont(_:)` identity default stays).
  Affects custom `FontMetricsProvider` conformers that relied on either; `AppleFontMetricsProvider`,
  `StubFontMetricsProvider` and the metrics-table provider are unaffected. Migrate: implement both.
  `StubFontMetricsProvider` shows the old approximation — each line's horizontal ink over an `ascent + descent` band,
  and a `leading` of 0 — so delegate to one only if that is really what the provider means; one with glyph outlines
  should bound its real ink.
- **`LayoutSystem.init` no longer defaults `staffAddresses` and `staffGeometries` to `[]`** — the default through
  which `LayoutEngine.stickyHeaderSystem` had been dropping the addresses (see Fixed). Affects code that constructs a
  `LayoutSystem` directly, test fixtures mostly. Migrate: pass both. `[]` is still accepted, but it means no
  `StaffAddress` → flat-index map (`flatIndex(for:)` answers `nil`) and every staff five-line. To change a laid-out
  system, use `addingSpanners(_:)` / `movedBy(dy:)` rather than calling `init` again.
- **`LayoutDocument.lyricLineY(at:verse:…)`, `lyricEntryOrigin(at:…)` and `textEntryOrigin(kind:at:text:…)` take
  `placementStyle:`, `elementProperties:` and `textProperties:` without defaults, and the verse-0 `lyricLineY(at:)`
  overload is gone.** Affects callers that omitted any of the three, or called `lyricLineY(at:)`. Migrate: pass the
  score's `style.textPlacement`, the mark's element properties and its font — for a syllable
  `LyricInputPlanner.lyric(at:in:)?.elementProperties ?? .default` and `….properties ?? TextProperties()`, for a text
  annotation `SetElementPlacement.currentProperties(for:in:) ?? .default` and
  `SetTextFont.current(_:in:) ?? TextProperties()`. The lyric functions still accept `placementStyle: nil`, which
  keeps the old no-style answer. For verse 0,
  `lyricLineY(at:verse: 0, placementStyle:elementProperties:textProperties:)`.
- **Web: `LayoutOptions.honorLayoutBreaks` (`@jiyimeta/sheet-music-web`) is replaced by
  `breakPolicy?: "honor" | "ignoreSystemBreaks" | "ignoreAll"`** (default `"honor"`); the raw wasm `LayoutOptions`
  struct's `honorLayoutBreaks: Bool` is `breakPolicyRaw: Int`, numbered as `LayoutOptionsWire` numbers it. Affects
  web hosts that pass `honorLayoutBreaks`. TypeScript flags it; plain JavaScript does not, and
  `honorLayoutBreaks: false` is then ignored — breaks are honored. Migrate: `breakPolicy: "ignoreAll"` for
  `honorLayoutBreaks: false`; drop `honorLayoutBreaks: true`.
- **The font-metrics install is renamed**: wasm / web `installSMuFLMetrics` → `installFontMetrics`, JNI
  `nativeInstallSMuFLMetrics` → `nativeInstallFontMetrics` (Kotlin `SheetMusicJNI` and the Swift entry point).
  Affects every web and Android host — the install is required before layout. Migrate: rename the call. Same payload
  (`sheet-music.smft` / `FontMetricsBuilder.buildTable`), same `Boolean` result.
- **Draw program wire v8: `DrawProgram.version` 7 → 8 and the flat SMDF format 1 → 2.** `DrawCommand.italicText`
  (superseded by `setTextStyle` in v7) is gone, so `setTextStyle` is discriminator / opcode 11; `fillPath` (12, no
  payload) closes and fills the current path; `DrawProgram.FontID.system` (`0x02`) and
  `DrawCommand.TextStyleFlag.semibold` (`1 << 2`) are new. Every decoder rejects a stream of the other version.
  Affects hosts that decode the draw program themselves (a custom renderer, or a stored v7 stream), and code that
  switches over `DrawCommand` / `FontID` exhaustively. The shipped readers — the Apple parity walk, Direct2D, Kotlin
  (`SheetMusicComposeAndroid`), web — follow in this release. Migrate: re-encode stored streams with 4.0.0. A custom
  reader: handle `fillPath` (nonzero fill, then start a new path — like `stroke`, it ends the path), treat `system`
  as the platform UI face (the text face where there is none), weight 600 for `semibold` unless `bold` is also set;
  drop `italicText` (italic is the `setTextStyle` bit).
- **Sloped beams are filled quadrilaterals, and text carries the face the layout measured it in.** A beam is
  `moveTo`, three `lineTo` and `fillPath` rather than a thick stroke along its center line. On the Apple provider,
  notation labels (part names, measure numbers, staff names, jumps, marker text) are `system` + `semibold`; the
  portable providers keep emitting `textRoman` regular. The title block is included: its title, subtitle, composer
  and lyricist lines used to be measured and named in Edwin whatever the provider, while the Apple renderer sets them
  in the system face, so a reader of an Apple-produced stream drew a title that differed from the Apple screen. They
  are now measured in the face the Apple renderer draws (one definition, which both read) and named for it —
  `system` with no style bit on the Apple and Windows providers (Segoe UI on Windows), `textRoman` regular,
  byte for byte as before, on the table providers. An unnamed part no longer emits an empty part-label text.
  Affects snapshot / golden tests of draw-program bytes or rendered pages with beams, notation labels or a title
  block. Migrate: re-record them; nothing else changes.

### Removed

- **`MasterOutputStage.peakLimiter` is gone, with the `AUPeakLimiter` node behind it** (live playback and export),
  and so is Kotlin's `MasterOutputStage.PEAK_LIMITER`, which already behaved as `NONE`. Affects hosts that select the
  peak limiter. Migrate: `.softClip` to keep a boost from clipping hard (loudness keeps rising with the gain, unlike
  the limiter), or `.none`.
- **Kotlin `AndroidPlaybackEngine.setMasterVolume(volume:)` is gone** (deprecated since the gain was uncapped).
  Affects Android hosts still calling it. Migrate: `setMasterGain(gain)` — same value, same behavior.
- **`Instrument.init` no longer takes `drumLineMap:`**; the `drumLineMap` property stays, readable and assignable.
  Affects callers that built a drum kit from lines alone. Migrate: `drumset: GMDrumset.entries` for the GM kit (what
  `drumLineMap: GMPercussion.drumLineMap` built), or the host's own `[Int: DrumsetEntry]`. For a custom line map,
  `drumset:` with `GMDrumset.entry(forPitch:line:)` per pitch, or build the instrument and assign
  `instrument.drumLineMap` — either gives each pitch the GM name, head and voice on the line asked for, as the
  parameter did.
- **`RehearsalMark.FrameKind` (a typealias) is gone.** Affects code that names it. Migrate: `TextFrameType`, the same
  type.
- **`BravuraFont.familyName` is gone** (`BravuraFont.register` stays). Affects Apple hosts that name it. Migrate:
  `SMuFLFamily.bravura` from `SheetMusicLayout` — the same string, `"Bravura"`.
- **`LayoutOptionsWire.honorLayoutBreaks` is gone — from the Swift init and from the generated Kotlin
  `LayoutOptionsWire` — and `breakPolicyRaw = 0` now means `.honor` instead of deferring to it.** Its wire tag (3) is
  reserved, so every other field keeps its tag and a blob that still carries it decodes. Affects hosts that build a
  `LayoutOptionsWire`. One that sent `honorLayoutBreaks = 1` (every shipped host) only has to drop the argument.
  **One that sent `0` and left `breakPolicyRaw` at `0` compiles once the argument is dropped and silently starts
  honoring breaks.** Migrate: drop the argument. To ignore breaks, set `breakPolicyRaw`: `3` ignores line and page
  breaks (what `honorLayoutBreaks = 0` meant), `2` ignores line breaks only, `1` or `0` honors both.
- **Kotlin `SheetMusicJNI.nativeEditingHitTest` (and the Swift `nativeEditingHitTest` behind it) no longer takes
  `optionsBytes`**, which was reserved and ignored. Affects Android callers of `nativeEditingHitTest`. Migrate: drop
  the argument — `nativeEditingHitTest(scoreHandle, xMm, yMm, activeVoice)`. The hit is still re-addressed past the
  hidden staves the cached layout was computed with.
- **Kotlin `BravuraMetricsBuilder` is gone** (deprecated since the table began carrying the text face too). Affects
  Android hosts still calling `BravuraMetricsBuilder.buildTable(assets)`. Migrate:
  `FontMetricsBuilder.buildTable(assets)` — same signature, same bytes.
- **Web: `assets/bravura.smft` is no longer in `@jiyimeta/sheet-music-web`.** It was the pre-2.5.0 name, shipped as
  a byte copy of `assets/sheet-music.smft`. Affects web hosts that still fetch or bundle `bravura.smft`: the fetch now
  404s, and a host that keeps serving an old copy gets `installFontMetrics` → `false` once the table format moves on.
  Migrate: fetch `assets/sheet-music.smft` from the package version you load.

### Fixed

- **Android's `nativePageBreaks` and the web's `pageBreaks` honor `.ignoreSystemBreaks`.** They read the old
  boolean instead of resolving the break policy through `LayoutOptionsWire.breakPolicy`, as the layout itself does,
  so with `breakPolicyRaw = 2` (`.ignoreSystemBreaks`) and the boolean at `0` they reported one page where the draw
  program honored the authored page breaks. The web can now ask for `.ignoreSystemBreaks` at all
  (`breakPolicy: "ignoreSystemBreaks"`).
- **`LayoutEngine.stickyHeaderSystem` keeps the template system's staff addresses.** It built its system through the
  `staffAddresses: []` default, so on the sticky header `flatIndex(for:)` answered `nil` for every staff.
- **Audio export silences a channel exactly as playback does.** A channel both muted and soloed was silent in
  playback but sounded in the exported file; export now uses playback's rule (mute wins), on both the AUMIDISynth
  and the injected-backend export paths. On Android, playback and export now both follow the same rule as Apple:
  a muted + soloed strip engages solo and stays silent.

### Not included in 4.0.0

- **PDF export off Apple platforms.** `PDFExporter` draws through SwiftUI and CoreGraphics; Android and Windows import
  PDFs but do not write them.
- **Audio-file export on Windows.** `WindowsPlaybackEngine` has no `exportAudioFile`.
- **Windows on arm64.** Nothing has been built or run there; x64 is the only verified architecture.
- **Windows CI.** There is no hosted Windows runner; a release is checked on a Windows machine by a manual gate (see
  the README's Windows section).
- **Reading scanned PDFs (OMR) off Apple platforms.** The detector runs on Core ML (`SheetMusicOMRModel`).
- **Semibold notation labels on Android and the web.** Their layout measures notation labels in Edwin regular and
  draws them so; a stream from the Apple provider, which carries `system` + `semibold`, draws there in the text face
  at regular weight. The wire already carries both, so a later minor release can add the face and its metrics
  without a format change.

## [3.7.1] - 2026-09-30

### Fixed

- **The Android build compiles again.** `PDFExporter+Sheets.swift` (new in 3.7.0) imports CoreGraphics and SwiftUI
  but was missing from `SheetMusicPDF`'s Android exclude list, so the JNI cross-compile stopped at
  `no such module 'CoreGraphics'` and 3.7.0's Android modules were never published.
- **`SheetMusicAudioAndroid` compiles again.** The hand-written Kotlin `ScoreElementID` model lacked the `Swing`
  case the generated codec decodes `ScoreElementIDWire.swing(anchor:)` into, which had broken the Kotlin compile
  on every push since swing directives landed.

## [3.7.0] - 2026-09-30

### Added

- **`PDFExporter.export(document:sheets:score:options:)` prints pages the host already laid out.** A host whose
  screen shows the score as pages of its own — its own paper, margins and page breaks — hands over the systems on
  each page and where the page starts, and the PDF is exactly those pages, with the score's own header and footer in
  their margins. `export(score:options:)` is now built on it and draws the same PDF it did before.
- **Invisible elements can keep their room and not print.** `PDFExporter.SheetOptions.drawsInvisibleElements`
  (and the same parameter on `PDFPageView` and `ScoreCanvasDrawing.drawSystem`) omits what a layout made with
  `showsInvisibleElements` parked as invisible, without moving anything else — so a host can print the layout its
  screen shows, where hidden marks still take their room, without printing the marks.

### Fixed

- **The Canvas renderer draws multi-measure rests.** `ScoreCanvasDrawing` skipped `.multiMeasureRest`, so
  `PDFPageView` — and every PDF of a layout that collapses rest runs — printed an empty bar where the screen showed the
  H-bar and its count. It now draws both, as the CALayer renderer does.

## [3.6.2] - 2026-09-29

### Fixed

- **A tuplet with a dangling endpoint no longer traps the range copy.** `Voice.tupletSpans` resolves an endpoint
  that names no element to `-1`, and `RangeCopySource.tupletBounds` formed the closed range `start ... -1` over it,
  which traps ("Range requires lowerBound <= upperBound"). Such a tuplet only comes from an external `.mscx`; nothing
  this package writes produces one. Both range-copy walks now skip an unresolved span, as `tupletMemberLocations`
  already did. The same shared resolution check now also protects `SelectionExpansion`, `RemoveTuplet`,
  `TupletDurationChange`, and `DurationChangeAlgorithm` from dangling spans.
- **Draw-program stems sit where the Apple renderer's do.** Android and the
  web canvas drew every stem half a stem-width too far from the notehead. Their
  shared stem geometry now applies MuseScore's line-width correction.

## [3.6.1] - 2026-09-25

### Changed

- **Backends loading one SoundFont share one parse.** Every `SwiftySynthBackend`
  used to parse its own copy of the font — the high-quality General MIDI font is
  ~200 MB in memory — so an export rendering beside live playback held two, and
  rendering several parts in parallel held one per render. Loads now go through
  a shared cache keyed by the file's path, size and modification date: a font
  some backend still holds is handed out again, concurrent loads of one file
  parse it once, and nothing is kept once the last synth using it lets go.

### Fixed

- **A saved tempo marking opens in MuseScore on one line.** The encoder wrote
  the marking's `<text>` pretty-printed — each `<sym>` and the number on its
  own indented line, the number wrapped in `<b>` — and MuseScore showed the
  note glyph and "= 120" on two lines. The marking is now written inline
  through `mixedContent`, exactly as MuseScore's own writer does:
  `<text><sym>metNoteQuarterUp</sym> = 120</text>`. Decoding reads both shapes.
- **A range selection tints the grace notes of the chords in it.**
  `SelectionExpansion.selectedIDs(for:in:)` expanded a `.range` through
  `Score.items(inRangeFrom:to:)`, which names notes and rests only, so every head
  in a range lit up but the graces — although a range transposition moves them.
  The range now adds a `.graceNote` for each grace, both sides, of every chord in
  it. `items(inRangeFrom:to:)` is unchanged: it is also the range editing
  commands address.

## [3.6.0] - 2026-09-22

### Added

- **`SheetMusicEditWire` is exported on every platform**, not only under
  `SWIFT_SHEET_MUSIC_ANDROID=1`. The target itself has no JNI and no Apple
  dependency — its own declaration has said so since the product was first
  gated — so there was nothing for the gate to protect, and it cost an Apple
  consumer the one thing the module is for. `SheetMusicEditWire` and
  `SheetMusicUI` are exported by mutually exclusive branches of the manifest,
  so an iOS or macOS host that wanted `EditIntentCodec` could not link it at
  all: the two products could not resolve in one evaluation. A host that
  replicates an edit over the network needs the same intent wire an Android
  mirror session already uses, and now it can name it.

  Additive: the Android product set is unchanged (the declaration moved out of
  the `isAndroid` block rather than being duplicated), no target's dependencies
  changed, and nothing about the wire format moved.
- **A tuplet member's length can be changed** (`SetChordDuration`, `SetRestDuration`, and so `.setChordDuration` /
  `.setRestDuration`). Both used to refuse anything inside a tuplet. Inside one, the requested length is the WRITTEN
  value and the tuplet's ratio scales it, as MuseScore's `Score::changeCRlen` does with its `tuplet` argument: on
  the first of three triplet eighths a quarter becomes a triplet quarter that takes the second note's time, so the
  beat divides 2:1, and a sixteenth leaves a triplet-sixteenth rest inside the bracket. The tuplet's own time never
  changes — asking for more than the bracket has left is refused (`insufficientRoom`) rather than tearing it down —
  and the bracket's end follows its new last member. Members are written as the MSCX decoder writes them
  (`written × normalNotes / actualNotes`), so the encoder and the renderers read the result like any decoded
  tuplet. Still refused: a nested tuplet, and the range forms (`SetDurationInRange`, `SetDotsInRange`).

### Changed

- **`respellInKey` keeps a note's place relative to the scale** (`TransposeScore`, `TransposeRange`). A moved note's
  tpc now moves round the line of fifths by as many fifths as its key does, so a chromatic note stays the same
  chromatic degree: in B major a G♮ is ♭6, and moved down three semitones into A♭ major it is written F♭ — it used
  to be re-spelled E♮, the plainest name for its new pitch, which threw away what the reader knew about the note.
  With `transposeKeySignatures` off the notes are spelled for the key the music would have moved to. A spelling
  past 𝄫 / 𝄪 is read back twelve fifths to its enharmonic. The diatonic notes of a key come out as before — every
  existing expectation of the old rule held under the new one.
- **A note's color is its notehead's.** The stem and flag no longer take the first colored note's color, and the
  augmentation dots and (on Android) the accidental no longer take their note's: all draw in ink, in all three
  renderers (`ScoreLayerBuilder`, the SwiftUI canvas, the Android draw program). That is how MuseScore draws a
  colored `Note` — `<Stem>`, `<Hook>`, `<NoteDot>` and `<Accidental>` are elements with colors of their own — and all
  a selection highlights. A MuseScore file that colored those elements themselves now shows them in ink, since the
  model carries no color for them.
- **`README.md`'s product table lists `SheetMusicEditWire` and
  `SheetMusicZip`.** Both are exported on every platform and neither appeared
  in the table a consumer picks from, which for a reader choosing dependencies
  made them invisible.
- **`docs/development/webassembly.md` points at the ceiling the script
  enforces** rather than restating a number: `CEILING_BYTES` in
  `Scripts/wasm-size.sh` is 4.5 MiB, and the doc still said the 4 MB it was
  raised from. The same file now also says what a wasm run leaves in
  `git status` — `Package.resolved` with `originHash` as the only changed line
  and no pin moved, which is noise to discard rather than commit.

### Fixed

- **The `<eid>` reference table said the opposite of what MuseScore does.**
  `docs/development/mscx-preserved-markup.md` still claimed that 4.6 does not
  use `<eid>` and regenerates identities on load. Both halves are false, and
  `PreservedMarkupPolicy` corrected them in 3.5.0 — in the code comment that
  sends the reader to this very table, which went on contradicting it. The row
  now gives the reason that is actually true (a modeled carrier's encoder
  writes its own `<eid>`, so preserving it too would emit the id twice), and
  `LastEID` is split out as the id-issuing counter it is rather than any
  element's identity. Two decoder test comments carried the same "regenerated"
  wording and are corrected with it. Comments and documentation only.
- **An octave re-spelled the note it only meant to lift.** `Note.shifted(bySemitones:in:)` walks the chromatic
  rule one semitone at a time, and twelve steps do not come back to where they started: under C major an E♭
  moved up an octave landed on D♯. A whole number of octaves now keeps the tpc and the written accidental, which
  is MuseScore's Ctrl+↑ / Ctrl+↓ — and what `TransposeRange` over a range selection now does with ±12.
- **`TransposeScore` by an octave rewrote a seven-accidental key.** The key was read back through the −7…+7
  window like any other move, so C♯ major moved an octave became D♭ major. A whole number of octaves leaves every
  key where it was, as the command's own documentation already said it did.
- **Every edit to a drum bar wrote sharps and flats into it.**
  `MeasureAccidentals.renotationCommands(in:changedFrom:)` — the pass `ScoreEditSession` runs after each edit —
  renotated percussion bars against their notes' tpcs, and a MuseScore drumset spells its pitches (closed hi-hat
  F♯, ride E♭, crash C♯). It now skips a `useDrumset` part and a `"percussion"` staff, as its `measureRange:`
  sibling already did.
- **A percussion staff draws no accidental.** `Score.suppressingRedundantAccidentals()` — the layout's first pass —
  drops every accidental on a drumset part or a `"percussion"` staff, grace notes and USER-forced ones included, so a
  score the bug above already wrote into renders the way MuseScore draws it. The model is untouched.
- **An accidental no longer lands on the previous note.** The horizontal spacing knew how far apart two columns
  should be but not what hangs off their sides, so at a system's minimum width — and whenever a host packed music
  densely through `EngravingSpacing.systemStretch` — a ♯ or ♭ sat on top of the notehead before it. Each gap now has
  a collision floor, per staff, from the previous column's noteheads, dots and rests to the next column's
  accidentals, padded as MuseScore's `paddingtable.cpp` pads them (0.35 sp after a note or dot, 0.45 sp after a
  rest), and every gap is laid out as `max(floor, k · weight)`: the stretch spreads the weights and leaves a gap an
  accidental already pushed open alone until the others catch up — MuseScore's
  `HorizontalSpacing::spaceAgainstPreviousSegments`, where spacing density divides only the natural width. A measure
  with an accidental squeezed in it is therefore wider at its minimum, and a little wider at the default stretch;
  one without is laid out exactly as before.
- **A horizontal layout at a stretch below 1 drew measures narrower than their notes.** `systemStretch` scaled each
  measure's minimum width down with it, so every column past the first spilled over the barline onto the next
  measure. A measure now stays at its minimum below a stretch of 1, which is where a wrapped system's hard ceiling
  already held it.

## [3.5.0] - 2026-09-20

### Added

- **`[Measure].anacrusisOffsets()`** — how far into a notional full bar each measure's content starts, which is 0
  for every ordinary bar and the shortfall for a pickup. MuseScore's `Measure::anacrusisOffset()`
  (`engraving/dom/measure.cpp`). Anything that reads a beat position out of a tick needs it; swing is the first
  caller, and the bug below is what it was written for.
- **`SwingUnit` is `Codable`**, so a host can persist a chosen unit. The raw values are the case names rather than
  the MSCX tokens — `mscxString` owns that spelling, and a preference file has no business being tied to
  MuseScore's.

### Fixed

- **Swing read its grid from the score's tick 0, so a pickup inverted every pair.** `startTick % swingBeat ==
  unitTicks` is the whole of the up-beat test, so everything turns on where the ticks are counted from. A 1/8
  pickup is 240 ticks and an eighth pair is 480, so every bar line after the pickup sat at `tick % 480 == 240` —
  exactly the up-beat test — and the two halves of every pair swapped roles for the rest of the piece. Down-beats
  played short, up-beats long. A sixteenth pair is 240 ticks, which the same shift leaves alone, so the report
  arrived as "eighth swing is backwards, sixteenth swing is fine" and read as a bug in the unit rather than in
  the grid the unit is measured on.

  Both walks now measure from the bar and add the pickup's shortfall, the way
  `chord->rtick() + chord->measure()->anacrusisOffset()` does: `MidiRenderer+Voice` renders the note-ons and
  `SwingOnsetShifts` tells the playback cursor how far each onset moved, and a cursor reading a different grid
  from the notes it follows steps against them.

- **A pickup bar emitted a whole bar's worth of beat stops.** `PlaybackTimeline`'s beat loop counted
  `ts.numerator` steps off each bar's start, which is the bar's length only when the bar is as long as its meter
  says. A 1/8 pickup in 12/8 produced twelve beats spanning 2880 ticks, eleven of which sat inside the bars that
  follow while still labelled as measure 0; the cursor snapped back to the pickup on every one and jumped forward
  again on the next real item. Bounded by the bar's own `effectiveMeasureDurations` entry instead.

  `MetronomeBeat.metronomeBeats(score:)` has always had this bound and `CountInBeats` has its own
  `anacrusisShim`; those are the three places in this layer that derive a bar's beats from its meter, and this
  was the one that skipped the check.

- **A lyric's spacing ran to the next NOTE rather than to the next syllable.** `lyricsPairWidth` asked the
  immediate neighbour's gap for `curWidth / 2 + inter + nextWidth / 2` whatever was written under it, so a long
  word under one note in the middle of an otherwise plain run tore a wide hole beside it; MuseScore leaves the
  run evenly spaced and lets the text spill over its neighbours, because a lyric only has to clear another lyric.
  And the walk stopped at the first REST and reported "no lyric follows", so the syllable before a rest bought
  the same room against nothing.

  The constraint now runs to the next chord that actually carries a syllable and is divided by the tick gaps in
  between. Adjacent syllables are unchanged, which is the common case and why the layout golden corpus comes out
  byte-identical.

### Changed

- **Playback runs to the end of the score, empty bars and all** (`renderForPlayback`), matching MuseScore. It
  stopped at the barline of the last bar holding sound, on the grounds that a new score is padded out with empty
  bars long before it is filled in. `PlaybackTimeline` has always walked to the notated end, so the seek bar
  showed a length the transport refused to play; the two now agree on any score whose bars hold what their meter
  says. EXPORT is unchanged: `render(score:)` still ends one tick after the final note-off, which is what
  MuseScore's own file does.

## [3.4.1] - 2026-09-19

### Fixed

- **A score imported from a MIDI file now arrives identified.** SMF carries no identifiers, so
  `MidiImporter` assembles every slot unassigned and something has to fill them at a chokepoint.
  `ScoreLoader.loadScore` has one, but a host that dispatches on the file extension itself calls
  `SheetMusic.loadScore(midiData:)`, which lands in `MidiImporter.parse` and never passes through
  `ScoreLoader` — so an imported `.mid` reached that host with every part, staff, measure column,
  voice element and note unidentified. `MSCXEncoder.encode` fills the gaps on the way out, which kept
  saving working and hid this, but it fills a copy with a fresh allocator: two saves of the same score
  wrote different `<eid>`s, and the identifiers written to the file were not the ones the host held.
  The importer now assigns at its own chokepoint, the way `MSCXParser`, `MusicXMLDecoder`,
  `PDFImporter` and `Score.blank` already do.

  `ScoreProducerIdentityTests` covered every other producer with a direct-call test and MIDI only
  through `ScoreLoader`, which assigns after every producer and so passes whether or not the producer
  has a chokepoint of its own; `midiImporterIdentifiesItsScore` closes that gap.

## [3.4.0] - 2026-09-19

The set of things a click can name grew — a glissando line, a grace note, each
restated clef and key signature, and each staff's own copy of a key or time
signature. Per CONTRIBUTING's versioning section the selection identity types
(`ScoreItemID`, `ScoreElementID`, `ScoreHitTarget`, `ClefAnchor`) are
non-exhaustive by contract, so growing them is a minor. A host that switches
exhaustively over one of them — deliberately, because it wants the compiler to
stop at every site — has arms to add; the entries below say where and what the
reference host answered. A host that would rather be told than stopped can
carry `@unknown default`.

### Changed

- **Selection identity: a restated clef or key signature names the bar it is drawn in, so an edit through it starts there.**
  The clef and key a continuation system redraws at its head declare nothing, and they used to carry the identity of
  the declaration they redraw. That made the glyph clickable at the cost of the wrong edit: changing the clef on
  system four rewrote the declaration back in bar 0, so every earlier system changed with it, and one identity was
  shared by every restatement, so selecting one tinted them all. Both now name the bar at their own system's head —
  MuseScore's rule (`EditClef::undoChangeClef` takes its `moveClef` path for a system-head clef; `KeySig::drop` adds
  a key change at the clicked glyph's tick). A host turns a click on a restated clef into
  `SetClef(before:)` at voice 0's first chord or rest of that bar, and a click on a restated key signature into
  `SetKeySignature(measureIndex:)` on it, which adds a declaration where the bar had none; `RemoveKeySignature`
  there plans to nothing, as it does on any bar that declares no key.

  `ClefAnchor` gains `case restatement(staff: StaffAddress, measureIndex: Int)` — **breaking for exhaustive
  switches**, and a new wire choice index 2 (`ClefAnchorWire`; 0 and 1 are unchanged). It resolves to the clef in
  force at the head of that bar, which is `Score.clefInForce(at:)` at element 0. The first system's synthesized
  opening clef still carries `.staffDefault`, the identity `SetStaffDefaultClef` addresses, and an explicit clef
  still carries `.explicit`. `LayoutElement.keySignature`'s `identity` names the bar the glyph is drawn in; the one
  glyph that still names another bar is the end-of-system courtesy announcement, which names the bar it announces.
  A system-head key redraw on an unpitched staff now carries no identity, matching its explicit declarations.
  `LayoutEngine.declaringClefAnchor` / `declaringKeySignatureMeasure` are gone with the rule they served, and
  `ScoreHitTester.clefHitRects(for:)` answers with one rectangle per anchor rather than one per system.
- **Selection identity: a glissando line is a selectable item.** Hit testing could not report a glissando at all: the layout
  drew the line with no identity, so `ScoreHitTester` skipped it, the renderer had nothing to tint, and a host had
  no way to open a properties popover on a line the user had clicked. `ScoreElementID.glissando(start:)` and
  `ScoreHitTarget.glissando(start:)` name it by the note it is stored on — `Note.glissando` on that note IS the
  glissando, and its end is implicit (the next chord) — so `SetGlissando(at: start, glissando:)` edits every
  property through a read–modify–write and `ScoreElementID.removalCommand` answers `SetGlissando(at: start,
  glissando: nil)`. No glissando property is new.

  The line takes a click within 0.7 sp of the ink it is drawn with, measured in the line's own rotated frame — the
  centerline for a straight stroke (the tie and slur reach), the wiggle glyphs' ink for a wavy one — plus the
  label's ink where a label is drawn, and never its bounding box, which for a slanted line covers the empty
  triangles beside it. A notehead still wins every click it claims: engraved elements are the last rung of the
  ladder, and the line stops 0.8 sp short of each head. `elementHitRects(for:)` answers one rectangle per drawn
  half, so a host anchors a popover to the half that was hit; the CALayer renderer registers every stroke, wiggle
  glyph and label under the identity, so a selected glissando tints whole.

  Host churn, within the non-exhaustive contract: `LayoutElement.glissandoLine` gains a trailing `start: NoteID?`
  (defaulted, so construction sites compile unchanged; a positional pattern over the case needs one more `_`), and
  the new `ScoreElementID` / `ScoreHitTarget` cases each need an arm in an exhaustive switch. Both halves of a line
  split across a system break carry the same `start`. `ScoreElementIDWire` appends choice 13; every existing tag is
  unchanged.

- **Selection identity: a key or time signature identity names the staff of the glyph that was selected.**
  `ScoreElementID.keySignature` / `.timeSignature` and `ScoreHitTarget.keySignature` / `.timeSignature` are now
  `(measureIndex:staff:)`, and `LayoutElement.keySignature` / `.timeSignature` carry an `identity: ScoreElementID?`
  in place of `measureIndex: Int?`. One bar draws a signature on every staff, and every one of those glyphs used to
  answer to the same bar address, so a click on one selected — and tinted — the whole column. Now a click selects
  the glyph it landed on, as in MuseScore. The commands are unchanged: `SetKeySignature` and `SetTimeSignature`
  still take only the bar, so identities that differ only in `staff` address the same edit
  (`measureIndexIfAddressedByBar` still answers it). `ScoreElementID.staffIfAddressed` is new; `ScoreItemID.staff`
  reads it. The filtered-score re-addressing (`engineCursorForFilteredTap`, `translateCursorForHiddenStaves`,
  `ScoreEditingAddressMap`) re-stamps a signature's staff like any other staff-owned identity, and a barline is now
  the only element that passes through with no staff. `ScoreElementIDWire` choices 5 and 6 carry
  `(measureIndex, staff)` in place of a bare index; the bytes are a host↔bridge transport nothing persists. The
  Android Kotlin mirrors follow: `ScoreElementID.KeySignature` / `.TimeSignature` take `(measureIndex, staff)`, and
  `ScoreItemID.GraceNote` and `GraceNoteID` are new beside the grace-note selection above — a generated codec
  references those hand-written classes by name, so a Kotlin host that spells either one itself needs the same edit.

- **Line- and page-break badges are drawn as outlines.** `BreakIndicatorOverlay` (Apple) and the Compose
  `BreakIndicatorOverlay` drew a solid colored plate with a white glyph, and a page break used the filled `doc.fill`
  symbol; at the end of every broken measure that block pulled the eye away from the notation it annotates. Both
  now draw the glyph alone in the badge's hue — a return arrow for a line break, an outlined page for a page
  break — at the same position and size.

- **A text's authored font is measured and drawn, not just saved.** `TextProperties`' face, size and bold/italic
  on a lyric, a staff or system text, a rehearsal mark and a tempo marking were written by `SetTextFont` and
  round-tripped through MSCX, but layout measured and both Apple renderers drew every one of them in its style's
  default font — only a chord symbol honored them. Layout now measures the override wherever it measures the
  text (ink and hit rects, the skyline, the lyric row's baseline, and for a lyric its width in chord spacing,
  hyphens and the melisma start), and the CALayer and Canvas renderers draw it. A tempo marking's author color is
  drawn too. The Android draw program carries size and bold/italic through its existing `.text` size and
  `setTextStyle`, and color through `setColor` — including a lyric's color, which it had never emitted; the
  face has no opcode and stays unsupported there, as it is for chord symbols. The draw-program format is
  unchanged. A rehearsal mark also draws an authored `frameType` while its own `frame` is the default rectangle,
  which is the frame the MSCX encoder saves.

  A text that sets no face, size or style lays out exactly as before: the override path is taken only when one
  of those three is set, so frame-only properties change nothing, and the lyric width keeps its long-standing
  system-font measurement. Instrument-name width, which shares that measurement, is untouched.

  To carry the font to the renderers, `LayoutElement.staffText` and `.rehearsalMark` gain a trailing
  `properties: TextProperties` (face, size and style only), `TextMarkKind.lyrics` gains the same, and
  `TextMarkKind.tempo` gains `color` and `properties`. All are defaulted, so construction sites compile unchanged;
  a positional pattern over these cases needs one more `_`.

- **Renaming a part renames it in MuseScore too: `SetPartNames` writes a new long name to `Part.trackName`.**
  That field is MuseScore's part name (`<Part><trackName>`), which MuseScore 3.6 and 4.0–4.7 show in the Mixer, the
  instrument list and the Parts dialog, while the long name is only the label engraved at the staff; a rename used
  to write the label alone, so MuseScore showed the new name on the page and the old one everywhere else. Only a
  changed long name moves it — an edit to the abbreviation alone keeps a part name the file set apart from its
  label — and the inverse restores it, so one undo still takes the whole rename back. `Instrument.trackName`, the
  instrument's own name, is untouched. The documentation that called `Part.trackName` the instrument's name was
  wrong and is corrected; a host that read it back to say what a renamed part plays should read
  `Instrument.trackName` instead.

### Added

- **`MidiRenderer.xFromYBezier(_:easeIn:easeOut:)` is public.** A host editing a glissando's `easeIn` / `easeOut`
  can now draw the timing curve from the same function the portamento pitch-bend ramp rides, instead of from a
  lookalike of its own.

- **A host can edit the title block in place: `LayoutDocument.creditTextLines`, `creditTextLine(at:tolerance:)` and
  `creditTextLine(for:)`.** Each `CreditTextLine` names the `ScoreInfoWrite.Field` it is, its text and size, the
  anchor point and horizontal alignment the renderer places it by, and its box in document coordinates — enough to
  find the credit under a double-click and to sit an inline editor over it, then write it back with
  `.setScoreInfo`. Only what that command can write back is reported: the first frame text of each field's style,
  on one line. The placement the renderers draw from moved down beside it as `LayoutTitleFrame.placedLines(origin:)`
  (with `LayoutFrameText.Anchor.horizontalFraction`), so the screen, the PDF and a host's editor read one answer.

- **A tempo marking's color and font are editable.** `SetElementColor.Target.tempo(anchor:)` colors the tempo
  at a chord or rest's beat — the address `SetTempo` and `ScoreElementID.tempo` already use — and the new
  `SetTempoFont` / `EditIntent.setTempoFont(anchor:patch:)` applies `SetTextFont`'s three-state patch to it. Both
  plan through `ScoreEditSession` with the usual no-op and `.targetNotFound` rules and undo like the text
  commands. On the wire the color target is appended as index 2 of `ElementColorTargetWire` and the font intent
  as index 89 (`SetTempoFontIntentWire`, the anchor followed by intent 78's patch fields); no earlier index moves.
  `stableFingerprint` now feeds a tempo's color (tag 105) and font overrides (106…110) by occupants, so a score
  without them keeps its hash. A tempo was not given a `ScoreTextID`, which would have let one mark be selected
  under two names.

- **`PreparedPlayback` and `PlaybackEngine.replaceScore(with:)` move score-derived playback work ahead of Play.**
  Hosts can render an edited score away from the main actor, then swap it into an existing backend-backed engine
  without rebuilding its SoundFont, metronome, audio graph, or user mixer state when the channel layout is unchanged.

- **Selection identity: a grace note is a selectable item.** Nothing could name one before — a grace chord is not a voice
  element, so no `NoteID` reaches it — which left a click on a grace head selecting the chord beside it and the arrow
  keys walking straight past it. New:
  - `GraceNoteID` (`parent: VoiceElementID`, `side: .before / .after`, `graceIndex`, `noteIndexInGraceChord`), with
    `staff` / `measureIndex` / `voiceIndex` / `elementIndex` answered from the parent, `Score[graceNoteID]`,
    `Score.graceChord(at:)`, `Chord.graceNotes(on:)`, and `Score.eid(at:)` / `Score.graceNotePosition(of:)` for
    following one across an edit.
  - **`ScoreItemID.graceNote` and `ScoreHitTarget.graceNote` — both appended cases, so an exhaustive `switch` over
    either in a host stops compiling.** `ScoreItemID.graceNoteID` reads the payload. `ScoreItemIDWire` gains choice
    6 (`GraceNoteIDWire`); choices 0–5 are unchanged.
  - `LayoutChordNote.graceNoteID` (set on every head of a `.graceChord` layout element) and
    `LayoutChordNote.selectionItem`, which is `.graceNote` for a grace head and `.note(noteID)` otherwise. A grace
    head's `noteID` stays the synthetic layout key it was. `LayoutChordNote.moved(to:)` shifts a head without
    dropping the identity; the layout's translate pass and the three renderers now use it.
  - The notehead rung of `ScoreHitTester` tests grace heads (reach scaled by their `mag`): a grace head wins over
    an ordinary head only when strictly nearer, so a measure without graces answers exactly as before.
    `hitTest(at:)`, `itemID(at:)`, `selectableItem` and `LayoutDocument.editingHitTest` all pass the grace through.
  - The CALayer path registers a grace head's layers — and the Android draw program decides its tint — by
    `selectionItem`, so a selected grace tints alone and a selected note never tints its graces.
  - `LayoutDocument.cursorFrame(for:in:)` and `editingCaretRect(for:in:minimumWidth:)` frame a grace note's own
    column instead of answering `nil`.
  - The filtered-staff re-addressing (`engineCursorForFilteredTap`, `translateCursorForHiddenStaves`,
    `ScoreEditingAddressMap`) re-stamps a grace note's parent onto the other staff numbering.
  - `ElementNavigator.nextChordRest(after:in:)` / `previousChordRest(before:in:)`: MuseScore's plain-arrow walk
    (`Navigation::nextChordRest` / `prevChordRest` with `skipGrace = false`). Within a voice it runs
    `… chord → its after-graces → next chord's before-graces → next chord`, crosses barlines like
    `nextTimedElement`, and lands on a chord's note 0 — the representative the selection vocabulary already uses.
  The wasm bridge's `EditHitItem` has no grace fields yet, so a web tap on a grace head reports no item. Editing a
  single grace note is out of scope; `SetGraceNotes` still replaces a chord's lists wholesale.

### Fixed

- **Copying the first note of a bar no longer takes the bar's clef with it.** A range copy carried every
  clef and breath from its first tick on, so copying a note out of a score's first bar — or out of any bar that
  opens with a clef change — put that clef on the clipboard, and pasting it anywhere else wrote a clef change
  nobody asked for. MuseScore starts a range at its first ChordRest segment and writes the clipboard from there
  (`Score::selectRange`, `TWrite::writeSegments`); the Clef and Breath segments at the same tick sort ahead of it
  and are never copied. `RangeCopySource` now leaves a clef or breath standing exactly on the range's first tick
  behind, which covers ⌘C/⌘V and `R` alike. The segment annotations at that tick — a dynamic, a chord symbol —
  still come along, and a clef change anywhere later in the range is still carried.

- **A melisma's extender line runs unbroken through a mid-system clef, key, meter or start-repeat change.** The
  line's continuation in each later measure started after whatever header that measure drew, while the previous
  measure's rule stops at the barline, so the line showed a gap exactly as wide as the change (26–44 pt on a
  28-point staff). The glyphs sit inside the staff and the rule runs below it, so there was nothing to avoid:
  only a system's first measure now starts the rule past its header, which is where MuseScore pulls a
  `LyricsLine` segment in (`lyricslayout.cpp:765-779`).

- **The Android workflows set up the SDK again.** `android-actions/setup-android`'s default package list still
  names the obsolete `tools` package, and Google has since withdrawn it from the SDK repository, so
  `sdkmanager tools` now exits on `Failed to find package 'tools'` and takes the whole job down before a single
  Swift file is compiled. Both workflows ask for `platform-tools` alone; nothing here used the legacy SDK Tools.

- **`EditSessionReplayPropertiesTest` replays the whole properties chain again.** The properties-inspector
  project grew `ReplayChain.properties` from eleven steps to seventeen and re-recorded its assets, but the
  device-side `EXPECTED_STEP_COUNT` stayed at eleven, so the instrumented run failed on the golden count
  (`expected:<12> but was:<18>`) — an emulator run was the only thing that ever read that constant. A new host
  gate in `EditReplayGoldenTests` reads each Kotlin replay test's constant out of its source and compares it
  with the chain's step count, so the next chain to grow fails in `swift test` rather than on a device.

- **The mixer's patch-option assertion is awaited.** `playback.spec.ts` called a Playwright matcher without
  awaiting it, so the test returned before the assertion resolved and it then ran against a closed page
  (`Protocol error … session closed`, `Received: undefined`). Same code, green or red depending on timing.

## [3.3.0] - 2026-09-15

### Added

- **`EditIntent.transposeScore(semitones:transposeKeySignatures:respellInKey:)` (wire 88) and `TransposeScore`:
  MuseScore's Tools ▸ Transpose over the whole score, as one undo step.** The difference from `TransposeRange`
  is what the operation MEANS rather than how much of the score it covers: this is a change of key, so the key
  signatures move with the notes and what the piece claims to be in stays true of what it plays. Every bar that
  declares a key moves, not just the first, so a modulation keeps its distance from the new home key; bar 1
  moves whether or not it writes a signature down, because C major is spelled by an absent signature as often
  as by an empty one. The keys are written first and the notes planned against the result, so `respellInKey`
  spells each note in the key it lands in — a C-major piece moved up two semitones reads in D with F♯ and C♯ in
  the signature, not in C with an accidental on every one of them. A key moves seven fifths per semitone, read
  back into the −7…+7 a signature can be written with by taking the reading with FEWER accidentals (C up a
  semitone is D♭, not C♯); the tritone is the one genuine tie and the direction of travel breaks it, up landing
  on the sharp side and down on the flat side.

  Refused entire as `.transpositionOutOfRange` — a new refusal reason — when any note could not move and stay
  inside MIDI 0…127. `TransposeRange` leaves such a note where it is, and the two differ on purpose: a range
  transpose is a local edit the user is looking at, while a whole-score move that left three notes behind
  would change the music in a place nobody is looking. Chord symbols do not move (`docs/edit-commands.md` §C,
  "Chord-symbol transposition" — a written symbol carries no transposable root).

- **`EditIntent.setDotsInRange(over:dots:)` (wire 87) and `SetDotsInRange`: MuseScore's `.` key over a range
  selection, as one undo step.** The range form of `SetDots`, and it cannot be spelled as `SetDurationInRange`
  because a dot count is not a length: each slot keeps the BASE it is spelled with today and only the dots
  move, so a range holding a quarter and an eighth becomes a dotted quarter and a dotted eighth rather than two
  of one thing. Written in ascending onset order with an onset a lengthening already swallowed skipped, the
  rule every range command follows. Refused whole when any element is inside a tuplet and for a count outside
  0…3; a slot whose length has no dotted spelling — a `.measure` rest — is skipped rather than refused, because
  an empty bar is an ordinary thing to find inside a range and one of them must not take the whole command
  down.

### Fixed

- **Deleting one end of a tie no longer leaves the other end silent, or sounding forever.** A tie is a link
  between two notes and only one of them is addressed when the other is removed, so every edit that took a
  chord out of a voice left the survivor pointing at nothing. That is audible rather than cosmetic, because
  `MidiRenderer` reads the two flags the way MuseScore does: `tieBack` suppresses the note-on (the sound is
  supposed to be running already) and `tieForward` suppresses the note-off (the sound is supposed to continue).
  A survivor left with a dangling `tieBack` was therefore never struck and simply did not play; one left with a
  dangling `tieForward` was never released and sounded until something else stopped it. Two faces of one bug,
  and which one a user saw depended only on which end of the tie they deleted.

  Fixed with a post-edit pass (`DanglingTies`) hung where `ScoreEditSession` already hangs the accidental
  repairs, and rolled into the same undo step. That reaches every command that can strand a tie —
  `DeleteVoiceElement`, `DeleteRange`, the full-measure-rest collapse, `DeleteMeasure`, `RemoveNoteFromChord`,
  and every lengthening that swallows the element after it — rather than making nine commands each remember the
  rule. MuseScore clears both ends of every tie a removed chord carried
  (`editing/addremoveelement.cpp:203-224`); this reaches the same state from the other direction, by asking
  each surviving flag whether it still has a partner. The scan covers the bars whose bytes moved plus one on
  each side, since a tie crosses at most one barline and the survivor's own bar is byte-identical.

- **A transposition moves a chord's grace notes with it.** `TransposeRange` moved the chord's own notes and
  left its ornaments sounding in the key the music had just left. Grace notes are the one pitched thing in the
  model a `NoteID` cannot address — `Chord.graceNotesBefore` / `graceNotesAfter` hold whole `GraceChord`s
  rather than notes of the parent chord — so `SetNotePitch` could not reach them; they now move via a
  whole-element replace at `.same` identity, every slot identifier surviving. `TransposeScore` shares the same
  arithmetic, so both commands spell an ornament the same way.

## [3.2.0] - 2026-09-14

### Added

- **`EditIntent.duplicateRange(over:)` (wire 85) and `DuplicateRange`: MuseScore's `R`, repeating a range
  selection immediately after itself across measures, staves and voices.** An element whose onset falls
  inside the range but sounds past its end is truncated to what remains, never copied whole — except a
  tuplet member, which is never truncated, because MuseScore forbids the partial tuplet that truncation
  would create. A tuplet the copy carries survives only where every one of its members fits a single
  destination bar; a destination tuplet the copy cuts only partly is torn down and its uncovered remainder
  refilled with plain rests, the same way MuseScore's own paste destroys one. The copy carries the range's
  own clefs and breaths and its whole staff-annotation family — dynamics, fermatas, chord symbols,
  sticking, expression, capos, string tunings, figured bass, symbols and fret diagrams — plus any slur or
  line spanner whose anchor and resolved end both lie inside the range. Landing, it clears the
  destination's staff annotations under it, and of what it carries only a clef, a breath or a chord symbol
  can supersede a destination element: those are the kinds a segment holds one of per track, so a copied
  one takes the destination's place at that tick rather than standing beside it. It also shortens a
  destination hairpin, ottava, trill or vibrato reaching into its span, removes a destination slur that
  does the same outright, removes any other spanner lying wholly inside the span along with the material it
  was anchored to, and clears the tie on either boundary neighbor — across a barline too — that pointed
  into the material it just overwrote. Bars are appended when the copy runs past the end of the score. A
  range covering staves that are barred differently over the copied span — a pickup bar written on one
  staff and not on another — refuses with `insufficientRoom`, because the copy's offset is one subtraction
  for every staff and two barrings cannot both be right.

  Two of these deviate from MuseScore on purpose. Appending bars at the score's end is one: MuseScore's own
  `R` does nothing there, because it anchors the repeated material on the ChordRest FOLLOWING the selection
  and a repeat landing past the last bar has none to anchor on, where this package appends the bars a host
  would otherwise have to insert by hand first. Refusing a range whose selection cuts a tuplet only partly is
  NOT a deviation — MuseScore refuses too (`Selection::canCopy`'s `checkStartForPartialCopy` /
  `checkEndForPartialCopy` set `MsError::SOURCE_PARTIAL_TUPLET`, `select.cpp:1394-1465`, and `R` checks
  `canCopy()` before doing anything, `notationinteraction.cpp:5297`); naming which of the range's two bounds
  landed inside the bracket is this package's own nicety, not a divergence. The real second deviation is what
  happens when the copy's DESTINATION starts inside a tuplet: MuseScore's paste bails out of the whole
  operation silently there (`if (dst->isInsideTupletOnStaff(dstStaffIdx)) { done = true; break; }`, with no
  error, `read460.cpp:415-418`), while this package tears the tuplet down and proceeds — the same as it does
  for a tuplet the span only reaches later — because destroying at one end and bailing at the other would be
  incoherent.

- **`EditIntent.pasteRange(at:payload:)` (wire 86) and `PasteRange`: MuseScore's ⌘V, pasting a copied range back
  into a score.** The payload is not a fragment addressed against the score it was cut from — it is a small,
  self-contained `.mscx` document, so a paste can land in a different score, or a different window, with neither
  one knowing about the other. Two symbols are now public because a host cannot wire ⌘C/⌘V without them:
  `Score.clipboardDocument(for:) -> Score?` builds the payload document a ⌘C puts on the clipboard (a host
  encodes the result with `MSCXEncoder` before it reaches a real pasteboard), and `Score.chronologicalBounds(of:)`
  orders a range's two bounds by onset rather than by address — the fact a host needs to place the ⌘V caret at
  whichever bound sounds first, since the two may fall on either staff in either order. Once a host's own
  reader — in practice `MSCXParser.parse`, supplied because `SheetMusicMSCX` cannot be imported from this module
  without a cycle — turns the payload's bytes back into a `Score`, a paste is `DuplicateRange`'s own write pass
  with the payload standing in for the range: every rule a duplicate obeys — tuplets that only survive where they
  fit, ties sealed across the destination barline, staff annotations cleared and superseded, measures appended
  past the end — a paste obeys for free.

  `clipboardDocument(for:)` answers `nil` for a REFUSED copy as well as for an empty selection, and a host has to
  read it as one: a range that cuts a tuplet — covering some of its members but not all — cannot be copied, so
  the pasteboard must be left alone and the user told, rather than an empty payload written. That is MuseScore's
  own answer (`NotationInteraction::copySelection` asks `Selection::canCopy()` first and reports
  `SOURCE_PARTIAL_TUPLET`, `select.cpp:1410, 1446, 1454`), and it is the only answer consistent with `R`, which
  refuses the identical selection: ⌘C and ⌘V are together the same operation `R` is, so one of them quietly
  producing untupleted material where `R` said no would be the two disagreeing about one selection. A copy that
  starts mid-bar is rebased rather than barline-padded, the way MuseScore's `<StaffList>` is, so the payload's
  own bars line up with its material; the meter a copied bar inherits when it declares none of its own does not
  cost that bar its tuplets; and a hairpin, pedal, ottava, trill, vibrato, text line, palm mute or let ring
  anchored inside the copied span travels with it, as a slur already did.

  A copied single rest pastes as nothing, matching MuseScore — but that is a rule a host enforces, not one this
  package imposes: no `acceptDrop` in MuseScore's tree accepts a `REST`, so a one-element copy of one is refused
  at the destination, silently. A RANGE of rests copies and pastes normally, as it must: `voiceElements(in:)`
  names rests as well as chords — a rest is a chord carrying no notes — so empty bars carve into a payload like
  any others. Reading MuseScore's own clipboard format is not implemented — this
  package produces and reads only its own `.mscx` payload — and a host's branch by pasteboard type is the
  extension point where that, and a single-element payload, would join.

- **A host can now let a reader click a clef, a signature or a barline and get the answer they aimed at.**
  Every engraved element gets the same half staff space of reach text already had (`elementHitTolerance`), so a
  barline hairline and a two-space-wide clef stop being targets a pointer has to land on exactly; highlight
  geometry is unchanged, because the padding is a click affordance and not the mark's frame. A key or time
  signature tests the UNION of its glyphs rather than each accidental's ink separately — the run is engraved as
  one column and read as one mark, so the gaps between four sharps are no longer dead. Everything else keeps its
  ink separate on purpose: a spanner clipped across a system break contributes one rect per segment, and unioning
  those would claim the page between them. `elementHitRects(for:)` and `clefHitRects(for:)` are added beside the
  singular forms, returning one rectangle per place in document order rather than their envelope, because an
  identity can now be drawn in places that sit systems apart and a host floating a control beside a selection
  needs somewhere sensible to put it. `ClefGlyph.inkExtentSp(for:)` reports a clef's real ink, measured with
  CoreText against the Bravura this package ships rather than copied out of the metadata JSON: a G clef's curl
  runs 4.4 sp above the G line while its tail hangs 2.6 sp below it, so the old symmetrical 2.5 sp box opened a
  control over the curl instead of above it. The hit TEST is untouched — it has its own tolerance and never read
  these rectangles.

### Changed

- **A restated clef or signature now names what it restates, where before it named nothing.** A courtesy
  key/time signature at a system's trailing edge, and the clef every continuation system opens with, carried no
  identity: a restatement declares nothing, so there was nothing to edit at it. That is right about the model and
  wrong about the page — on system four the restated clef is the only clef on screen, and answering "not a thing"
  to a click on it is wrong however defensible the rule is. A courtesy announcement now names the bar it
  announces, and a continuation clef the declaration in force (`LayoutEngine.declaringClefAnchor`,
  `LayoutEngine.declaringKeySignatureMeasure(before:staff:)`). A redraw still must not name its OWN bar: that
  would invent a declaration the score does not contain, and an edit addressed there would write one. The sticky
  header stays unanchored — it is chrome drawn over the score rather than the score itself.

- **Deleting now means "turn what I selected into rests", and nothing more.** Both delete intents
  used to reach outside the selection: `.delete(at:)` collapsed the whole bar-voice to a measure rest
  whenever every OTHER timed slot happened to be a rest already, so deleting the half note in a bar of
  "half note + half rest" swallowed a rest nobody had selected; and `.deleteRange(over:)` resolved to
  nothing at all when the range held no chord, so selecting a bar's two half rests and deleting did
  nothing. Both collapses are now gated on COVERAGE: a bar-voice becomes one measure rest when the
  edit clears every timed slot it has, and otherwise keeps every slot the edit did not name. The
  half-note bar now gives back two half rests, and a range of nothing but rests that covers its bar
  collapses like any other full-bar selection. **This changes the score a host's ⌫ produces** — a
  behavior change, not an API one: nothing a host calls has changed shape, so a host picks it up by
  updating and needs no edits of its own.
- **A range delete re-spells what it cleared on the metric grid.** The covered slots of each bar-voice
  are replaced by the rests that total their combined length
  (`DurationChangeAlgorithm.alignedDurations`, the same fill a shortened note leaves behind), so two
  dotted eighths deleted together come back as a quarter rest plus an eighth rest rather than as two
  dotted eighth rests, and beats 2–4 of a 4/4 bar come back as a quarter plus a half. Slots outside
  the range are untouched, a clef inside it keeps its exact tick, and tuplet members keep their own
  length and their bracket. A run whose fill lands on the very lengths it replaced keeps each rest's
  identifier and spelling, so a covered `.measure` rest is not rewritten as the literal `.whole` that
  totals the same ticks. `.delete(at:)` is unchanged here: one slot still becomes one rest of its own
  length, the way MuseScore distinguishes a click-delete from a range delete.
- `FullMeasureRestCollapse.plan(deleting:in:)` keeps its signature and answers the new rule for the
  one slot it names. The general form it now delegates to is new:
  `plan(clearing:in:of:)`, taking the set of element indices being cleared and the `VoiceRef` they
  live in. `DeleteRange` plans one `ReplaceVoiceElements` per touched bar-voice instead of one
  `DeleteVoiceElement` per chord followed by a collapse pass.

## [3.1.0] - 2026-09-12

### Added

- **A host's Properties inspector can now write a note's cue size and mute flag, and an engraved
  text's offset and collision-avoidance override, and can read the flag that governs a beam's
  visibility.** `SetNoteSmall(at:isSmall:)` writes MuseScore's `<small>` per note; `SetNotePlay(at:play:)`
  writes `<play>`, muting the note for MIDI while leaving the notehead drawn. `SetTextOffset(_:offset:)`
  writes an authored offset in spatium units and `SetTextAutoplace(_:autoplace:)` writes the
  collision-avoidance override; `nil` on either restores the styled position or inherits the default
  (`true`). Both take a `ScoreTextID` — lyric, staff/system text, harmony, rehearsal mark — because
  those four are the only carriers whose `offset` and `autoplace` the layout actually reads. A note, a
  chord, a dynamic and a spanner all carry `ElementProperties` with the same two fields, but on those
  kinds the values are stored and round-tripped without ever reaching the page, so the commands do not
  accept them. `SetBeamVisible.current(at:in:)` is now public: `Chord.beamVisible` is meaningful only
  on the chord that starts a beam group, so this accessor resolves the group's leader before reading it.
  `nil` means "this selection is in no beam group", not "the beam is hidden" — a host must not collapse
  the two into one unchecked checkbox. `SetBeamVisible` writes exactly where it is pointed, because its
  inverse must land on the same slot — so a host constructing the command directly must aim it at
  `SetBeamVisible.leader(of:in:)`, now also public, rather than at the selected chord. A host driving
  `EditIntent.setBeamVisible` needs none of this: the planner re-targets from any member to the leader
  (`ScoreEditSession+VisibilityPlanning.swift`).

- **A score's credits can be written.** `EditIntent.setScoreInfo(writes:)` (wire tag 84) and the
  `SetScoreInfo` command behind it write a score's title, subtitle, composer, arranger, lyricist and
  copyright. A `ScoreInfoWrite` names a CREDIT rather than a storage location, and each one reaches
  BOTH places a score keeps one: the `<metaTag>`, and — for the four roles MuseScore gives a text
  style — the engraved title block. Arranger and copyright have no VBox style (a copyright is a page
  footer macro), so those two are metadata-only, and that is not a gap to fill later. A score with no
  leading `<VBox>` gets one, at `Score.blank`'s own 10sp, which is what MuseScore's "Add > Text >
  Title" does to an empty score. The inverse restores `blocks` and `metaTags` wholesale rather than
  per field, which is what makes undo exact for a frame the command created, for imported per-text
  offsets and preserved markup, and for a `<metaTag>` that was absent rather than empty. Plural for
  `setLyricSyllables`' reason: a credits form saves every field at once and one Save is one undo step.

- **`NotatedClef` knows which note its middle line carries** — `middleLineDiatonicStep` and
  `middleLinePitch`. `SheetMusicLayout` now derives a notehead's staff step from that property
  instead of keeping its own copy of the table, since note input needs the same anchor.
  `Score.clefInForce(at:)` answers which clef a reader is under at a location, carrying mid-score
  clef changes forward — unlike `authoredClef(at:)`, which answers only for the start of a staff.

- **`MidiRenderer.renderForPlayback(score:)`** — `render(score:)`'s output carried to the barline the
  music stops in, for a caller handing the sequence to a transport rather than writing a file.

### Changed

- **A near miss now resolves to the nearest element, and how near "near" is became the host's to
  say.** `LayoutDocument.editingHitTest(at:activeVoice:)` gained a `nearMissTolerance:` parameter,
  defaulted to the fingertip value it has always used, so existing callers are unchanged. The
  tolerance describes the POINTING DEVICE rather than the score: a fingertip needs several staff
  spaces of help to land on a notehead, while a pointer that is given the same reach selects notes
  the user clicked nowhere near — measured at seven staff spaces on a 14-point staff, which is more
  than a staff height and a half.

  Two things behind it changed with it. The rescue used to take the FIRST id out of a 44 × 44 slop
  box, which is document order, so a click that fell between two notes resolved to the one on its
  left however much closer the one on its right was; it now takes the nearest. And "within the slop
  box" became "within `nearMissTolerance` of the element's own hit target", measured by
  `ScoreHitTester.itemIDs(near:within:)` (new, public) to an `EventColumn`'s bbox — which already
  carries the radius the ladder accepts — so the number now reads as one thing: how far past an
  element's own target a click may miss and still mean it.

  `LayoutDocument.editingSlopHalfExtent` is renamed `editingNearMissTolerance` to match, same value.

### Fixed

- **Note input ignored the clef.** With no previous note to measure against, a letter key fell back to
  octave 4 whatever the staff said — A on a bass staff landed three ledger lines above it, and on a
  freshly created score that is every note typed until the first one lands. The octave now comes from
  the clef, ported from MuseScore's own `Score::resolveNoteInputParams`: the anchor is
  `line2pitch(4, clef, Key::C)`, which on a five-line staff is the middle line. The tritone tie-break
  is asymmetric on purpose (`delta < -6`, not `<=`), so a letter exactly six semitones from the anchor
  takes the LOWER octave — F under a treble clef is F4, not the F5 an upward tie would pick.

  **This moves the treble staff too**, which is the change a host will see first: C, D and E now land
  an octave above middle C, inside the staff, where the octave-4 default put them one and two ledger
  lines below it. A is unchanged. Percussion staves are unchanged — they place by drum line, not by
  letter, so their clefs anchor on the treble's middle line.

- **Playback stopped the instant the last note released.** What ends playback is the transport running
  out, and a rest emits no MIDI event, so end-of-track sat one tick past the final note-off: a bar
  holding a quarter note and three quarter rests stopped a beat in. Hosts should hand a transport
  `MidiRenderer.renderForPlayback(score:)`, which carries the sequence to the barline of the bar the
  music stops in — not to the end of the score, which on a template padded out with empty bars would
  answer an abrupt stop with a long silence. `render(score:)` is deliberately unchanged and stays
  byte-faithful to MuseScore's own export, whose end-of-track also sits one tick past the final
  note-off; a file and a playback are different lengths on purpose.

- **A cue note no longer loses its size on save.** `Note.isSmall` was decode-only: the decoder read
  MuseScore's `<small>`, but no encoder ever wrote it back, so a note read as a cue note from an `.mscx`
  file was silently full-sized again the next time the score was saved. The 2-pass byte gate could not
  see this, since both passes dropped the flag identically. It is now written in the shape MuseScore
  uses — one chord-level `<small>` when every note of a chord is small, and a per-note `<small>` when
  only some are — including on grace chords. Because the model holds one flag per note and has no
  chord-level field of its own, an all-small chord is always written in the chord-level spelling now,
  regardless of which spelling the source file used. In MuseScore those are two different properties —
  chord-level `small` scales the stem and hook as well as the notehead, note-level `small` scales only
  the notehead — so a single-note cue chord that a file spelled at the note level can render with a
  smaller stem and hook after a round trip through this package. The gap is deliberate rather than an
  oversight: the alternative (always writing note-level) would turn an authored cue chord into
  small noteheads on a full-size stem, the commoner shape and the larger visible loss. Recorded in
  `docs/musescore-model-parity.md` §5.2.

### Notes

- `EditIntent` gains `.setNoteSmall`, `.setNotePlay`, `.setTextOffset` and `.setTextAutoplace`
  (wire tags 80–83) and `.setScoreInfo` (wire tag 84). It is a public non-frozen enum, so a host
  switching over it exhaustively needs a `default` clause. No public symbol was removed and no
  signature changed.

- **Two behavior changes a host may need to tell its own users about**, both described under Fixed:
  the octave a letter key writes with nothing before it (including on a treble staff), and the length
  of a playback sequence for a host that adopts `renderForPlayback`.
## [3.0.0] - 2026-09-12

### Added

- **Text is measured from the face that actually draws it.** `FontMetricsProvider` gained
  `textInkBounds(text:font:)` — real ink relative to the first line's baseline, Y-up, nil when
  there is none — and `renderingTextFont(_:)`, the face a host can actually draw; `LayoutFont`
  gained `isItalic`. Both requirements ship default implementations, so a provider written
  against the old protocol still compiles and keeps answering with the previous typographic
  approximation until it overrides them.

  Hit rectangles for the four text kinds, the tempo, dynamic, measure-number, staff-name, jump
  and marker labels, and the pedal obstacle the skyline reserves (`PedalInkGeometry`, now shared
  by hits and the south skyline rather than measured twice) all come from that ink. The shipped
  `.smft` metrics table was regenerated carrying Edwin's italic and bold-italic records beside
  the regular and bold ones, measured with the synthesis each renderer paints with — Android's
  own `Paint`, the browser's stroke-then-shear. **The format version stays 4** because faces are
  a name-keyed dictionary: an `.smft` a host bundled before this release still loads and simply
  answers a styled request with the regular record, until it is regenerated with
  `Tools/GenFontMetrics`. A face or codepoint the table does not carry still falls through to
  the stub, and the table's per-glyph union still cannot reproduce kerning, ligatures or font
  fallback, so that part remains an approximation.

- **A host that hides staves can still edit the score behind them.** `ScoreEditingAddressMap`
  translates a displayed `ScoreItemID` to its full-score address and back, and refuses rather
  than guessing — unlike playback cursor translation, an unresolved staff address cannot become
  a beat and pass through. It carries the optional full-score text preview too, so an
  in-progress text edit maps through existing voice-slot identities and a preview-only slot
  never acquires a commit target. `ScoreEditingSelection` holds a selection together with the
  address space its positions were written in and transitions it across preview updates and
  layout-mode changes, so a later render cannot reinterpret new positions as old ones. In the
  display copy, staff-owned lane marks leave with their owner while score-wide ones (tempo,
  rehearsal marks, system text, swing) stay above the first visible staff; the committed lane
  and its identifiers are untouched.

- **The Mac example drives the four property commands by hand.** A selection-properties panel
  applies `SetElementColor`, `SetElementPlacement`, `SetTextFont` and `SetLyricVerse` to the
  selected text through the existing undo/redo path, so §B has a way to be exercised without a
  test.

- **Ties, slurs, jumps and markers are selectable and tinted on Apple.**
  Ties and chord-attached slurs keep one identity across split-system
  segments; standalone slurs name their own voice slot. Tie and slur hits
  measure distance to the rendered curve's centerline, with a **0.7 sp**
  tolerance. Jump text and text-family markers use the same text rectangles
  and 0.25 sp padding as shipped text kinds; glyph-family markers use glyph
  ink, with no text-rectangle fallback.

  `RemoveTie`, `RemoveSlur`, `RemoveJump` and `RemoveMarker` remove one
  addressed element and return an inverse that restores its prior values.
  `ScoreElementID.removalCommand` resolves these four kinds without a score
  lookup; older engraved-element kinds return nil. `RemoveTie` requires a
  non-nil outgoing link matching the other note's incoming link; absent,
  half-present or mismatched links are refused as `noTieBetween`.
  `RemoveSlur` counts only slur entries, including hidden ones, on a chord
  or rest, or removes a standalone slur slot. `RemoveSpanner` is unchanged
  and still removes every matching chord slur. Navigation removal affects
  only the addressed staff; duplicate copies on other staves remain.

  The Mac example supports click-and-Delete through the Core resolver.
  Selection stays in layout coordinates for tint; element Delete maps its
  staff addresses back to the full score, uses the existing undo/redo path,
  and clears element selection after any adopted edit. A stale-address
  failure leaves the selection in place and displays the error; unsupported kinds get a
  kind-specific message.

  **Identities are positional.** Removal renumbers later list entries or
  voice slots, so hosts must drop or re-derive a held selection. Navigation
  marks can still share an origin: at overlapping ink only the first-emitted
  mark is point-hittable, an existing engraving defect. Authored colours on
  these kinds are not rendered, so colour editing for them is not supported
  yet. The current Android/Web editing paths do not select engraved
  elements, and these four commands have no `EditIntent` / edit-command wire
  cases yet. The golden corpus contains no standalone slur; that storage
  form's coverage comes from unit tests.

- **Twelve engraved elements other than text are now selectable.** A click
  reports, and a selection tints, dynamics, fermatas, breath marks, tempo
  marks, articulations, hairpins, pedals, octave lines, key signatures,
  time signatures, barlines and voltas. `ScoreItemID` gained one case,
  `.element(ScoreElementID)`, whose nine kinds nest inside it for the reason
  `ScoreTextID` already established: the four positional accessors have to
  answer for every case, and every exhaustive switch elsewhere gains one arm
  instead of nine. `ScoreHitTarget` mirrors it case for case, so a hit
  becomes a selection by re-wrapping, with no translation table to drift.

  **An identity is the address its editing command accepts, and for several
  kinds that is a NEIGHBOUR.** `SetDynamic`, `SetFermata` and `SetBreath`
  require a chord or rest and then search the adjacent attachment run;
  `SetTempo` takes the timed element the mark sits on while the mark lives
  in `SystemMeasure.elements`. So those identities name the chord, not the
  marking's own slot — following `ScoreTextID.harmony`, which already does
  exactly that. An identity naming a slot no command accepts would be a
  selection you cannot act on. The precision this loses is precision the
  editing layer never had: two markings of the same kind in one run are
  indistinguishable to the command too.

  Where an element is drawn but no command can reach it — a mid-bar key
  change, a mid-measure explicit barline, a courtesy restatement — it
  reports no identity, deliberately, and is not a hit target.

  Two switches that FAILED OPEN are now exhaustive, which was most of the
  point: `ScoreHitTester.itemID(at:)` and the web fixture generator both
  ended in `default: return nil`, so a new hit-target case would have
  vanished silently through either.

- **A selected element's colour, placement, font and verse can be edited.**
  `SetElementColor` (76), `SetElementPlacement` (77), `SetTextFont` (78) and
  `SetLyricVerse` (79) empty §B of `docs/edit-commands.md`, which reopened
  when engraved text became selectable.

  The address splits three ways rather than one: `ScoreTextID` for the four
  text kinds, `NoteID` for a single notehead, `VoiceElementID` for a chord.
  `VoiceElementID` cannot name an individual note, and recolouring a whole
  chord when the user selected one notehead would be a different edit from
  the one they asked for.

  `SetTextFont` carries a patch whose every field distinguishes three
  states — leave alone, clear, set — because conflating the first two
  silently discards data. It carries all five `TextProperties` fields
  rather than the three the renderer draws: baking today's renderer gap
  into a wire format would make it permanent, and the gap is not.

  `SetLyricVerse` is a re-index of `Chord.lyrics`, not a field write. An
  occupied destination is refused rather than swapped. Neighbours are
  deliberately not repaired — repair is driven by the terminator the user
  typed and a verse move has none — so a hyphen or melisma the syllable
  participated in can be left pointing at a row it no longer occupies.

- **Engraving spacing and document margins are host-injectable.**
  `ScoreViewOptions.spacing` carries a new `EngravingSpacing`: a minimum
  distance between adjacent note columns, the per-quarter horizontal advance,
  the natural system-stretch ratio, the four document margins, the first- and
  continuation-system indent floors, the inter-staff gap floor, and the padding
  above and below each system. Values are in staff spaces — not points — so
  they survive a change of `staffSize`, and so they read in the same units as
  the MuseScore style values they correspond to. `systemStretch` is the one
  unitless ratio.

  `minNoteDistance` is genuinely new behavior rather than a renamed constant.
  The engine had no column-to-column floor at all: the nearest thing was a
  per-element weight floor inside `durationWidth`, and that weight gets prorated
  across intervening tick boundaries, so an individual gap could fall below it.
  The new floor is applied in `aggregatedTickWeights` and only between adjacent
  columns — the last gap in a measure is barline clearance, not a column gap.
  It defaults to `0`, which is a no-op; MuseScore's `Sid::minNoteDistance`
  default is `0.25`.

  **Margins sit outside `availableWidth`, and do not move system breaks.**
  `availableWidth` is the width offered to the music; the document comes back
  wider by the margins. That is not new — the engine has always added a 2 sp
  right margin on top of `availableWidth` — this release only gives that
  2 sp a name and three siblings. A host that needs the document to fit a
  container should subtract its margins from what it passes in, or use
  `fixedLayoutWidth`. Wrapping deliberately ignores the margins so that
  adjusting whitespace never reflows a system.

  Every default reproduces the previous output exactly. The option reaches
  Apple, PDF (`PDFExporter.Options.spacing`), Android (`LayoutOptionsWire`),
  and the browser (`LayoutOptions.spacing`). On the wire the nested struct and
  all of its fields are optional, so a Kotlin host built before this release
  compiles unchanged and keeps the engine defaults; the browser surface uses a
  negative sentinel instead, because its TypeScript resolver fills every field
  regardless.

  PDF hosts should note that `EngravingPage` already supplies the page margins
  and `PDFPageView` maps document coordinates by them, so a non-default
  `spacing.margins` acts as a second margin inside the page margin.

- **A lyric keystroke is one undo step.** `EditIntent.setLyricSyllables(writes:)` carries a list rather
  than a single write because one keystroke can be up to three `SetLyric`s — the syllable typed, and the
  repair of a neighbour whose hyphen or melisma the terminator changed. Bundling them at the intent means
  the host cannot accidentally record two undo steps for one key, and one rule decides the bundling for
  both the plan and the intent. Wire index 74.

- **Engraved text can be hit-tested.** `ScoreHitTarget` gained `.lyric(anchor:verse:)`,
  `.staffText(anchor:style:)`, `.harmony(anchor:)` and `.rehearsalMark(measureIndex:)`, and
  `ScoreHitTester.textHitRect(for:)` hands back the box behind a hit — the **ink** box, not a padded one,
  because a highlight drawn on the padded box is visibly larger than the type. Text ranks eighth in the
  hit ladder, so a notehead click never reports text.

  This rests on staff text, harmonies and rehearsal marks now carrying **identity** in the layout. Before
  that they could only be found by matching their text and position, which is not identity: the same
  string at two places, or a string that changes as it is typed, defeats it. The proximity fallback that
  existed for it is deleted.

- **A text can be selected and is tinted like a selected notehead.** `ScoreItemID` gained one case,
  `.text(ScoreTextID)`, whose four kinds carry the same case names, labels and payloads as the hit
  target's — so a hit becomes a selection by re-wrapping, with no translation table to drift. The tint is
  **per syllable**, matching MuseScore, where `Lyrics` is one element per syllable and nothing in the
  selection path treats a verse row as a unit. A rehearsal mark's frame is tinted with it; hyphens and
  melisma lines are not, since they carry their own colour.

- **`SetTextVisible` hides the text rather than the chord under it.** `SetElementVisible` takes a
  `VoiceElementID`, so on a lyric it hid the chord: a lyric is a field inside `Chord.lyrics`, and staff
  text, system text and rehearsal marks are `SystemElement`s in the lane. One command covers all four
  because the identity is already one type and only the address differs; its chord-symbol arm delegates
  to `SetElementVisible`, where the write already existed and only the address was missing — and that
  address is an `internal` slot search, so no host could have supplied it. Wire index 75.

### Changed

- **Score elements carry stable identifiers, and every edit command takes the allocator that mints
  them. This is source-breaking for hosts that define commands or write into the score directly.**
  An `EID` is carried by each of these elements:
  - parts, staves and measure columns;
  - voice elements and tuplets;
  - grace chords;
  - notes, both a chord's own notes and the notes inside its grace chords;
  - system-lane elements (tempo, rehearsal marks, staff and system text, swing, instrument changes).

  The identifier survives an edit that moves the element, such as a re-barring, a part move or an
  inserted measure, and undo and redo restore it exactly. Equality and `stableFingerprint` still see values
  only: two parses of one file compare equal, and no golden moved. The edit wire (`SheetMusicEditWire`)
  does not carry identifiers yet — each mirror reserves a tag against the day it does, but attaching one
  there is later work.

  **Identifiers now persist to MSCX.** A host that saves a score and reloads it — including through a
  real MuseScore Studio round trip — gets back the same identifier on: parts, staves and measure columns;
  chords (including grace chords), their notes, and rests; tuplets; and every voice-lane and system-lane
  annotation this library models as one of MuseScore's own engraving items — clefs, key and time
  signatures, barlines, dynamics, symbols, measure repeats, fermatas, breath marks, harmony/chord symbols,
  sticking, expression text, capo, string tunings, ambitus, figured bass and fret diagrams on the voice
  lane; tempo marks, rehearsal marks, staff and system text, swing, and instrument changes on the system
  lane. A score that reaches the encoder with any element still unidentified — built by hand rather than
  loaded, or otherwise missing a slot — is filled with fresh identifiers rather than refused: a save never
  fails over an identifier.

  Two things a host should not rely on yet:
  - **`<Part><eid>` is this library's own tag** — MuseScore's writer has none, so it is minted fresh at
    every parse of a file this library has not saved before. It is stable from that first save onward, but
    the first save of a MuseScore-authored file will not match a later one.
  - **A `.spanner` voice element's identifier does not persist.** The `<Spanner>` wrapper MuseScore writes
    is not itself an engraving item — the real identifier lives on the payload it wraps — and modeling that
    needs this library's per-subtype field ordering untangled first.
  - **`MSCXEncoder.encode` is not byte-stable for a score that still has unassigned identifiers**,
    because it fills them on a local copy with a fresh, randomly-actored `EIDAllocator` on every call —
    saving the same in-memory score twice can write different `<eid>` bytes each time, and since the fill
    never reaches the caller's own value, the host's in-memory score keeps those elements `.invalid` while
    the file gets real identifiers, so looking an element up by identifier after a save will not match
    what is on disk. A host that wants either stable bytes across repeated saves or in-memory identifiers
    that match the file should call `score.assignMissingIDs(using:)` with its own `EIDAllocator` once
    before saving and keep the mutated result; `score.hasUnassignedIDs` says whether that call would do
    anything. Exposing the allocator on the encode call itself is left for a later phase.

  `RehearsalMark`'s round trip is unmeasured: no fixture in this repository carries one.

  **What breaks at compile time, and how to migrate:**

  - **`EditCommand`'s requirement is now `apply(to:ids:)`.** A command that implements only `apply(to:)` no
    longer conforms. To migrate:
    - rename the method;
    - pass `&ids` into every nested `apply`;
    - mint new slots with `ids.next()`.

    `apply(to:)` survives as a convenience that runs the command with a fresh allocator. Use it for a
    one-off call, never inside another command's `apply`.
  - **These collections are now `IdentifiedArray`s:** `Score.parts`, `Score.systemMeasures`, `Part.staves`,
    `Voice.elements`, `Voice.tuplets`, `Chord.graceNotesBefore` / `graceNotesAfter` and
    `SystemMeasure.elements`. Reads are unchanged, but the subscript is get-only.
    - To change an element, use `updateValue(at:_:)`, nested once per identified level.
    - To get a plain array, use `.values`.
    - To restructure, use `insert(_:at:id:)`, `replaceSubrange(_:with:)`, `removeSubrange(_:)`,
      `removeAll(where:)` or `remove(eid:)`.

    `Staff.measures` and `Measure.voices` stay plain arrays. `Score.init` and `Part.init` now take
    `IdentifiedArray` too: an array literal still works, but a `[Part]` variable needs `IdentifiedArray(parts)`.
  - **`Tuplet` stores `first` / `last: TupletEndpoint` instead of `startIndex` / `endIndex`.** An endpoint is
    `.index` before identifiers are assigned and `.element(EID)` after.
    - The index initializer remains.
    - Read positions from `Voice.tupletSpans`, and compare tuplets through it too: `Tuplet`'s own `==`
      distinguishes the two endpoint forms.
  - **`ReplaceVoiceElements` takes `slots: [VoiceSlot]` and `tupletSlots: [TupletSlot]`.** Each slot says
    whether it keeps an existing identifier (`.keep(eid)`) or is new (`.fresh`). Its `elements` and `tuplets`
    properties are gone.
  - **`ChordNotes` is no longer a `MutableCollection` or a `RangeReplaceableCollection`.** A note slot's
    identifier has to survive a value change and be assigned on an insertion, which a plain subscript
    setter or `RangeReplaceableCollection`'s requirements cannot express. `chord.notes[i] = note`,
    `append`, `insert(_:at:)` and `remove(at:)` no longer compile — and so does anything `MutableCollection`
    supplies on top: `sort()`, `sorted(by:)` returning `Self`, `swapAt(_:_:)` and `partition(by:)`. A host
    sorting noteheads by pitch, or otherwise reordering a chord's notes, breaks with no direct replacement:
    - a value change is `updateNote(at:)`;
    - an addition is `tryAppend(_:id:)`;
    - a removal is `remove(eid:)`;
    - a wholesale reorder has no dedicated method — rebuild with `ChordNotes(pairs)`, pairing each existing
      note's current `eid(at:)` with its `Note` in the new order, and assign the result back to
      `chord.notes` directly.
  - **`DurationChangeAlgorithm.makeChordChain(from:durations:)` now requires `onsetOwnership:`, a new
    public `OnsetOwnership` enum with no default.** A host building a tied chain (splitting a chord across
    a re-barring, or continuing one after a partial-overshoot edit) must now say which case applies:
    `.headIsOnset` when the first piece genuinely carries the source chord's onset, so it keeps the
    source's note identifiers; `.allContinuation` when every piece — including the first — is new
    continuation material whose onset was already consumed elsewhere, so every piece mints fresh
    identifiers instead.

  **Lookup by identifier:**
  - `score[eid:]`, `position(of:)` and `eid(at:)` translate between an identifier and the positional
    addresses that hit-testing and selection still produce, for top-level voice elements.
  - `Score.eid(at: NoteID)` and `Score.notePosition(of: EID)` are the equivalent pair for notes: they
    cover a chord's own top-level notes, not the notes nested inside its grace chords — a grace note's
    identifier has no `NoteID` to resolve to and looks up as `nil`.
  - Positions move under edits: to follow an element across one, take `eid(at:)` before the edit and
    `position(of:)` after it.
  - Identifiers are assigned on entry by `ScoreEditor`, `ScoreEditSession`, `ScoreLoader`, the MusicXML
    parser, PDF import and `Score.blank`.
  - `MSCXParser`, `MSCZReader` and `MidiImporter` called directly leave them unassigned until an editor
    adopts the score. Until then, `eid(at:)` returns nil.

  **Debug builds check every editing seam.** They assert that:
  - no identifier is duplicated;
  - no identifier was minted outside the live allocator;
  - undo and redo restore the identifier set;
  - tuplet endpoints name ordered members of their voice.

  A host command trips these assertions if it rebuilds a voice from a plain array or mints from a snapshot of
  `ScoreEditor.idAllocator`. Release builds carry no checks.

  **What breaks at runtime, not at compile time:** `SetNotePitch` now *throws* `.duplicatePitch` when the
  target pitch collides with another note already in the chord, where it previously applied nothing and
  returned successfully. A host that retunes a note into an existing pitch used to get a silent no-op; it
  now gets a refused edit it must catch. Nothing else about the call site changes, so this is the one
  migration item a host is likely to find last — after everything that failed to compile is already fixed.

### Fixed

- **Engraved labels are measured and drawn from one description of the face.** Tempo, dynamic,
  measure-number, staff-name, jump and marker text had the layout and the renderer each deciding
  a font and a baseline for themselves; they now share `NotationTextStyle` and the provider's
  ink. Android's golden page and the browser's page snapshot moved by a few pixels as a result:
  the ink sits where it is painted now, not where a typographic band estimated it was.

- **A circled rehearsal mark encloses its own ink.** The circle's diameter was
  `max(width, height)` of the *typographic* box, so a wide or tall label — "1サビ", anything
  multi-line — painted ink outside the stroke it was supposed to be inside. It now grows to
  clear every ink corner radially, with the frame padding and half the stroke width as the
  clearance, and rendering, hit bounds and the skyline all take the frame from one function.

- **A hidden lyric verse no longer moves the visible rows in print.** `maxAboveLyricVerse`
  counted only visible syllables while the ghost rows a host renders for invisible elements sit
  in the same ordering; the two now share an ordering exactly when ghosts are shown. Print
  layout therefore stops reserving a row for a verse nobody can see.

- **A lyric row keeps its verse order across the staff, and an authored offset stops dragging
  the caret.** Verses were ordered only where syllables overlapped horizontally, so a verse 2
  syllable in a bar where verse 1 is silent could settle inside verse 1's row; row bands are now
  staff-wide, and a movable row only ever moves outward. Separately, `TextPlacementMetadata`
  carries `lyricAnchorCorrectionY` — the authored Y offset plus the multiline centring — so
  subtracting it from a syllable's final origin recovers the row the caret has to sit on
  instead of following one offset syllable.

- **Text placement reaches rendering and autoplace.** Above / below for lyrics, staff and system
  text, rehearsal marks and harmonies resolves in the order element override, score style, kind
  default. It uses the real staff height, the multiline baseline and the rehearsal frame's
  padding, and hit regions follow the new ink position. `ScoreStyle.textPlacement` keeps the
  per-role positions from MSCX / mss and does not lose them when saving to v3.
  `ElementProperties.autoplace` treats nil as true; an element that sets it false becomes a
  fixed obstacle rather than moving. A lyric's row is keyed by side and verse, so hyphens,
  melismas and system continuations hold the same row across several verses. Generic placement
  on notes and chords is inert for rendering and changes neither pitch nor stem direction. The
  empty editing caret uses the same placement style, which fixes a click near a lyric falling
  through to the note's near-miss rescue.

- **`stableFingerprint` can see colour, placement and text properties.**
  It could not, and each of the three would have let the golden replay gate
  pass on a no-op: the mirror reports a FAILED write and a successful one as
  identical when the field it wrote is not hashed. That is not hypothetical
  here — `SetTextVisible` shipped before visibility was hashed, and the first
  recording of that chain produced 9 distinct fingerprints for 16 steps.
  Harmony's colour was the odd one out among the four text kinds; placement
  had no parameter in the shared occupancy helper at all; `TextProperties`
  was unhashed on all four carriers. Closed by occupying free tags strictly
  by occupants, so a score with none of those set hashes exactly as before
  and the committed literal hashes are unmoved. `Spanner.placement`, hashed
  by an older path since before that helper existed, is untouched.

- **Clicking an engraved element hits its ink, not a collision box.** The
  hit boxes for barlines, pedals and signatures came from
  `LayoutElementShape`, which is a COLLISION approximation rather than an ink
  measurement — a fact that stayed hidden because for text the two coincide.
  A double barline's box covered the gap BETWEEN its two strokes and neither
  stroke; a pedal is drawn as glyphs while its box was an endpoint span, so
  of 1,307 points inside the painted ink the box missed 1,075; a key
  signature's box was a fixed ±1.5 sp around the FIRST glyph while
  accidentals advance 1.4 sp each, leaving every signature of three or more
  accidentals — D, A, E, B, F sharp major and their flat-side equivalents —
  partly unclickable. All three now measure ink from the constants and
  metrics the renderer draws with.

  `LayoutElementShape` itself is deliberately unchanged: widening it changes
  what the skyline believes and can move engraving. That it under-reports is
  a separate, older defect, and a live one — the barline rect feeds collision
  avoidance on one-line staves and the pedal rect does so on ordinary ones,
  so an element autoplaced beside either can overlap ink the skyline does not
  know about.

- **A wide key signature no longer collides with the time signature beside
  it.** The header's key column was sized from a COUNT of accidentals
  (`sp * (glyphs + 1.5)`) while the renderers stride by 1.4 sp and center each
  glyph on its stride, and the time signature's first digit was centered on the
  column edge rather than starting there. From four accidentals up the two rows
  of ink met: at seven sharps the last one landed 1.26 sp inside the numbers,
  most of a glyph.

  Both columns are now measured as ink and separated the way MuseScore
  separates them — a padding between the two elements' shapes,
  `Sid::keyTimesigDistance` (1 sp) from `paddingtable.cpp`, rather than a
  distance between column starts that silently assumed each column contained
  its own glyphs. `LayoutEngine.headerColumns` owns that arithmetic for both
  the per-measure schedule and the sticky header pane, and the end-of-system
  courtesy band — which had already been given ink-based sizing for the same
  reason — now shares its constants.

  Headers with a key signature of four or more accidentals get wider; every
  other header moves by less than a staff space. Nothing changes in the
  distance from the time signature to the first note.

- **A lyric line belongs to one staff.** `lyricLineY` scanned the measure for a verse-0 mark, but
  `LayoutMeasure.elements` aggregates every staff in staff order, so an unfiltered scan handed every
  caret the topmost lyric-carrying staff's line. Measured on two parts at sp 7: with no lyrics the two
  staves answered 73.5 / 136.5, correctly; with one syllable on the lower staff both answered 147.7. The
  no-mark fallback was already staff-aware, which is exactly why an empty bar looked right and one
  syllable broke every staff at once.

- **A lane mark is found by its beat, not by its element index.** `staffTextOrigin` could not match two
  anchors its own documentation named: another voice at the same beat (layout anchors the mark to the
  lowest-numbered voice present) and a system text queried from any staff but the canonical one (element
  5 of a bar in part 2 is not element 5 of that bar on staff 0). It now resolves the anchor to a tick and
  asks the layout what it filed there, calling into the placement code's own arithmetic rather than
  restating it. The beat is relaxed; the staff is not.

- **A lyric hyphen crosses a barline and a system break.** The trail reset per measure, so a word split
  across a barline silently lost its hyphen — which real lyrics do constantly. MuseScore draws the hyphen
  as a per-**system** spanner rather than a trail, and that decides the shape: a short barline crossing
  gets one dash across the barline, not one per side. Both halves of a system break are drawn, including
  MuseScore's `lyricsDashMinLength` back-off.

- **Deselecting restores the ink a layer was built with.** It reset to a global ink colour instead, so
  author-supplied `<color>` on a text — and on a notehead, which was already broken this way — was lost
  the first time the element was selected.

- **`stableFingerprint` hashes a text's visibility.** It did not, so the replay mirror called a failed
  hide equal to a successful one: the first recording of the visibility chain produced 9 distinct
  fingerprints for 16 steps. Closed by occupying free tags, so no existing fingerprint moved.

- **The layout golden's committed digest was stale.** The gate is `.enabled(if: SM_LAYOUT_GOLDEN == "1")`
  and is therefore skipped by an ordinary `swift test`, which is how it drifted unseen — main's own output
  had already stopped matching the committed hash before this work began. Re-recorded after reading the
  diff rather than to make the gate pass: every changed line was an `el` line gaining its new `anchor:`
  field, with every origin, width and advance byte-identical. Note the corpus contains no lyrics and no
  rehearsal marks, so a green gate is not coverage for those.

- **Android instrumented tests now run in CI.** The step shipped in 2.6.0 never
  passed a CI run: GitHub's arm64 macOS runners cannot start any Android
  emulator (`HVF error: HV_UNSUPPORTED`), arm64 Linux runners have no
  `/dev/kvm`, and Intel `macos-13` is retired. An x86_64 Linux emulator is the
  only accelerated option left, so the APKs are assembled in the macOS job and
  executed in a new `ubuntu-latest` job.

  `ScoreCanvasGoldenTest` consequently compares its arm64-recorded golden PNG
  on a different ABI. If the architecture changes the rasterization beyond the
  existing tolerance, record a second golden for the CI ABI rather than
  loosening the tolerance until a vanished glyph can pass. The runner also pins
  the expected instrumentation packages and a per-package test-count floor, so
  a module or registered test cannot drop out of the gate unnoticed.

## [2.6.0] - 2026-09-07

### Added

- **Common time, cut time and the two cut signs are drawn, written and
  editable.** MuseScore's `<subtype>` on a `<TimeSig>` — the C, the ¢ and the
  two rarer slashed cut signs — rode through this library as preserved markup:
  it round-tripped, but nothing modeled it, nothing drew it, and no edit could
  write one.

  `TimeSignature.symbol` models it as `TimeSignatureSymbol`, whose raw values
  ARE MuseScore's `TimeSigType` integers. It decides only how the signature is
  DRAWN: `numerator` and `denominator` remain the sole authority for how long a
  bar is — the same split `TimeSig::sig()` / `TimeSig::timeSigType()` keeps
  upstream — so playback, re-barring and beam grouping never read it.

  MSCX decodes and encodes `<subtype>`, written first and only when it is not
  `NORMAL`, exactly where `TWrite::write(const TimeSig*, …)` writes it; a
  numeric signature's bytes are unchanged, and an unrecognized value falls back
  to the numbers with a `mscx.timeSig.unknownSubtype` diagnostic. MusicXML
  reads `<time symbol="common" | "cut">`, and the PDF importer keeps the symbol
  it already detected instead of flattening a C into a 4 over a 4.

  All three renderers — the SwiftUI `Canvas`, the `CALayer` builder and the
  portable bridge Android and the browser read — pick their glyph through
  `TimeSignatureLayout.symbolCodepoint` and place it with `symbolDy`, so they
  cannot disagree; the end-of-system courtesy announces the symbol rather than
  the numbers it stands for. No wire-format version bump was needed, because
  the bridge emits glyph runs.

  `.setTimeSignature` carries the symbol rather than gaining an intent of its
  own — `<subtype>` is a property of the one `TimeSig` element, and a separate
  intent would make placing a C two undo steps, the second of which re-barred
  nothing. A symbol paired with a meter it does not stand for is refused as
  `.timeSignatureSymbolMismatch`; the parser stays permissive, since that rule
  governs what may be WRITTEN. `SetTimeSignatureIntentWire` gains a fourth
  field, which is why `step-16.bin` and the web replay fixture move.

- **Chord diagrams are modeled.** `<FretDiagram>` reached the model only as
  preserved markup. It now decodes into `VoiceElement.fretDiagram`, carrying
  the string markers and dots, the barre, the nested `<Harmony>` and the
  diagram's dimensions. Marker and dot tokens follow `Fingering.Role` — a
  closed enum with an `.other` escape that keeps an unrecognized token, which
  is better than upstream, where an unknown name collapses to a default and is
  lost.

  The encoder's element order is load-bearing and is pinned by a test:
  MuseScore's reader sets `haveReadNew` when it meets `<fretDiagram>` and skips
  every later child (`read460/tread.cpp:802-807`), and `<Harmony>` is read in
  that same loop — so anything emitted after `<fretDiagram>` would be discarded
  without a diagnostic, and neither existing gate can see it. The old
  compatibility block rides in preserved markup rather than being regenerated:
  MuseScore writes it after `<fretDiagram>` and never reads it back.

- **`SheetMusicZip` is a library product, so a host can write a container that
  is not an `.mscz`.** `MSCZWriter` always writes `META-INF/container.xml` and
  a main `.mscx`, which is the wrong shape for a host container built around a
  PDF-backed score that has no `.mscx` at all. `ZipWriter`, `ZipReader` and
  `ZipCompressionMethod` have been public since they were written; only their
  reachability changes, and the alternative was a second zip implementation in
  the consumer.

- **Any interval, not just a third and an octave.**
  `IntervalPlanner.note(_:above:keySig:)` takes the interval NUMBER with its
  sign and is now the one implementation of `Score::addInterval`'s rule;
  `AddIntervalToSelection` calls it too, so the range command and a client's
  single-note path cannot drift. A whole number of octaves keeps the
  reference's own spelling instead of re-reading the key (MuseScore's
  `useOctaveRule`), because an octave above a C♯ is a C♯, not the C the
  signature spells. `AddIntervalToSelection` also accepts a TENTH: MuseScore
  offers 1…10 (its `Alt+0` is the tenth, not the octave), and refusing ±10 made
  one of its ten rows unreachable over a range for no reason the engine could
  give.

- **An `.mscz` can carry entries this library does not model, and hand them
  back on the next read.** `MSCZWriter` wrote exactly two entries and
  `MSCZReader` dropped everything else, so a host whose score file keeps a
  sidecar beside the `.mscx` — annotations, per-score playback preferences,
  ink — had no way to write one, and a read-and-rewrite erased what was
  already there, `audiosettings.json` included.

  The four `write` overloads that take a main file name now take
  `extraEntries: [MSCZExtraEntry]` as well, appended after
  `META-INF/container.xml` and the main `.mscx` in the order given, each with
  its own compression method (`.stored` for bytes that are already
  compressed). `MSCZReader.extraEntries(in:excluding:)` returns every entry
  that is neither of those two, in archive order, so a host round-trips its
  own container by handing the list straight back. `audiosettings.json` is in
  that list: `parse(_:)` still applies it to the `Score`, and a host that
  passes it back through now preserves MuseScore 4's per-part presets instead
  of silently dropping them.

  A path is rejected before a byte is written when it is empty, absolute,
  contains a `..` segment, names `META-INF/container.xml` or the main entry,
  or repeats an earlier one — each with its own `mscz.extraEntry.*` fault
  code. Nested paths are allowed; the main entry's no-slash rule is unchanged,
  because that one governs `container.xml`.

  This library knows nothing about what a host stores. MuseScore addresses
  archive members by name and opens such a container, but its own writer has
  no pass-through, so a container whose sidecar must survive a save in
  MuseScore should not be named `.mscz`.

- **Lyrics and score text can be typed, not only read.** `SetLyric` writes one
  syllable at one verse on one chord, taking scalars rather than a `Lyric` so
  it can own the invariant that a chord's `lyrics` array is indexed by verse:
  it pads intervening verses, trims trailing empties, and preserves each
  existing lyric's properties and preserved markup. Its inverse is a snapshot
  of the whole array, so undo restores verses the command never named.

  Two stateless planners turn keystrokes into commands.
  `LyricInputPlanner` implements MuseScore's three syllabic transition tables
  for Space, hyphen and underscore, plus a rule for a syllable typed next to
  an existing one — `.end` after a `.begin` or `.middle` neighbour, otherwise
  `.single` — which replaces the transient empty object MuseScore uses to
  reach the same result. `TextInputPlanner` does the same for staff text,
  system text, chord symbols and rehearsal marks. Neither holds state, so a
  host can drive them from a caret, a test, or a replayed intent.

  A lyric layout mark now carries its verse and its anchor, which is what
  lets a caret sit on the engraved origin instead of near it. That identity
  also fixes a pre-existing bug: system-wide lyric alignment keyed on the
  minimum Y across the system, so a verse-2 mark was pulled onto the verse-1
  line whenever the first staff of a system had no verse 1.

  The macOS and iOS example apps both grow an inline editor built on this.
  It engraves a screen-only score — committed score plus the pending command,
  through the normal engraving pass — so a rehearsal mark's frame, staff-text
  avoidance and alignment are identical before and after commit rather than
  approximately so.

- **Inline MuseScore text markup now survives MSCX round trips.** Text-bearing
  score values keep their existing plain `text` while carrying the original
  `<text>` subtree opaquely, including interleaved character data and `<b>`,
  `<i>`, `<u>`, `<sym>`, and `<font>` elements. The encoder restores that
  subtree only while its legacy plain-text flattening still equals the modeled
  text, so an edit automatically drops stale formatting. MuseScore's inline
  font markup is a state machine rather than a tree of styled runs: an empty
  `<b></b>` or `<font face="…"/>` changes the style of everything that follows.
  That shape is deliberately preserved verbatim instead of being assigned
  premature text-run semantics. Tempo markings remain regenerated from their
  modeled tempo fields, and `Score.strippingPreservedMarkup()` clears the new
  markup along with the rest, so a stripped score still carries no source-only
  XML.

- **Every element carries a placement, not just spanners.** `Placement` is now
  a top-level type on `ElementProperties`, so an element's side of the staff
  round-trips wherever MuseScore writes `<placement>` — ornaments, fingerings,
  sticking, expression marks, capos, ambitus and the rest, which previously
  kept it only as opaque markup. `Spanner.placement` is unchanged for callers.
  Placement stays out of `stableFingerprint`, alongside offsets, because it is
  positioning rather than content.

- **Element offsets are shared, and element colors are written back.**
  `ElementProperties` gains `offset`, a new `ScoreOffset` value in spatium
  units, and `color` is no longer decode-only. Six types keep their
  `offsetX` / `offsetY` as sugar over the shared field, so no call site
  changes; `nil` now distinguishes an absent `<offset>` from an explicit
  zero one. Thirteen element kinds that previously dropped one or both
  properties on a round trip — ornaments, fingerings, sticking, expression
  marks, chord brackets, engraving symbols and harmonies among them — now
  preserve them. `<color>` is written after preserved markup so that a
  `<style>` on the same element cannot reset it on the next read; MuseScore
  writes the two in the opposite order and loses author color as a result.

- **Frames between systems survive a round trip.** MuseScore lets a score carry
  frames alongside its measures — a title block, a horizontal gap before a coda,
  a block of prose, a row of chord diagrams. This library kept exactly one of
  them: the title frame at the very top. Every other frame, including a vertical
  frame appearing later in the piece, was dropped the moment a score was opened
  and saved.

  `Score.blocks` now holds them in document position, each recording the measure
  index it sits before. `Score.titleFrame` still means what it always meant and
  is now a view onto the first of those blocks, so nothing that reads it changes.

  Only the vertical frame is typed, because the layout engine draws the title
  block out of it. Horizontal, text, and fret frames are carried whole instead:
  nothing in this library lays them out, so nothing needs their fields typed,
  and a verbatim subtree is a more honest thing to hand back than a half-filled
  model. Typing them is what a slice that teaches the layout engine about them
  would do.

  Frames are a property of the score rather than of any one staff — MuseScore
  writes them under the first staff only — so they live beside the measures
  rather than inside them, and adding or removing a staff cannot disturb them.

  **Nothing is engraved differently.** The frames are preserved, not drawn; a
  horizontal frame still occupies no width and a text frame still shows no text.
  What changes is that opening and saving a score no longer discards them.

- **Note-attached engraving symbols are modeled.** A direct `<Symbol>` child
  of `<Note>` now round-trips as an `EngravingSymbol` in `Note.symbols`,
  including its open-ended SMuFL name, score font, size, angle, visibility,
  and nested or future content through preserved markup. The legacy
  notehead-parenthesis glyph names remain owned exclusively by
  `Note.parentheses`, so they are not emitted twice.

- **Chord brackets are modeled.** MuseScore's `<ChordBracket>` now round-trips
  as `Chord.bracket`, including its hook length, hook direction, right-side
  flag, visibility, and unmodeled inherited `Arpeggio` properties through
  preserved markup. The element remains chord-only and is never written on a
  rest.

- **A `<Symbol>` attached to a segment is modeled.** MuseScore lets a score
  carry an arbitrary SMuFL glyph anywhere, and uses it as the escape hatch for
  notation it has no element for. The note-attached form shipped a day earlier
  as `Note.symbols`; the form that sits in the voice stream on its own reached
  the model only as an opaque preserved subtree. It is now
  `VoiceElement.symbol(EngravingSymbol)`.

  **No new model type.** Both positions decode into the same `EngravingSymbol`,
  which keeps an unrecognized glyph name verbatim rather than resolving it —
  MuseScore itself would rewrite an unknown name to `noSym` on its next save, so
  a round trip through this library preserves more than a round trip through
  MuseScore.

  **Nothing engraves or sounds one yet** — this is round-trip fidelity only.

- **Figured bass is modeled.** `<FiguredBass>` is the thoroughbass notation a
  continuo part carries under the staff — stacked figures, each optionally with
  an accidental before or after it, brackets around any part of it, and a
  continuation line. It reached the model only as an opaque preserved subtree.

  `VoiceElement.figuredBass(FiguredBass)` carries the figures as
  `FiguredBassItem` values, the tick span, and whether the group sits on a note
  or between notes.

  **The element writes itself two mutually exclusive ways, and which one is a
  property of the data, not the file version.** MuseScore parses the typed text
  into figures; when that parse fails it writes the raw text instead. Both forms
  are modeled — `items` when the file used figures, `text` when it did not — and
  the encoder branches the way MuseScore does. When figures are present the
  reader regenerates the text from them and discards whatever the file said, so
  this library does the same: `text` is authoritative only when `items` is
  empty. It is the one field in this parity work that is a stored value or a
  derived one depending on the data.

  **An absent `<onNote>` means true, not false.** MuseScore writes the tag only
  when the value is false, so the ordinary case — figures attached to a note —
  is written with no tag at all. Defaulting to false would silently move every
  such figure between the notes. This is the same class of trap as `Capo`'s
  fret position but the opposite in its details: there the C++ member
  initializer was the misleading answer, here it is the correct one. What
  settles it in both cases is the writer's omission condition, which is the only
  place that always says what an absent tag means.

  Text-style children survive as preserved markup rather than being consumed:
  the figure form emits `<size>`, `<align>` and friends as direct children, so
  a score with an edited figured-bass style keeps them. **Nothing engraves a
  figured bass yet** — this is round-trip fidelity only.

- **The ambitus is modeled.** `<Ambitus>` is the range indicator a choral or
  early-music part carries at its start — the highest and lowest note the part
  ever reaches, drawn as two noteheads joined by a line. It sits in the voice
  stream on its own segment, and reached the model only as an opaque preserved
  subtree.

  `VoiceElement.ambitus(Ambitus)` carries the four pitch and tpc values, the
  notehead group, notehead type and mirror direction, the connecting line's
  presence and width, and an optional accidental at each end.

  **The pitches are what the file says, not what the staff implies.** MuseScore
  derives an ambitus from the music when you ask it to, but its reader calls
  `setTopPitch(value, applyLogic: false)`, which skips both the tpc derivation
  and the normalization — it deliberately opts out of its own logic when
  reading, so the written values are author intent. They round-trip verbatim
  here, unnormalized and unvalidated.

  **`<head>` is kept as text rather than mapped.** MuseScore 4.6 writes this
  element's notehead group, notehead type and mirror as integer ordinals, while
  writing the very same properties as names on a `<Note>` — the difference is
  per element, not per version, and the ordinal form drops out again in 5.x. The
  decoder therefore accepts both spellings and the encoder writes the ordinal
  form 4.6 uses. The notehead group's ~30-value enum is not mapped: this library
  models noteheads nowhere else as an enum, so the tag's text is carried through
  unchanged and the semantic mapping is deferred rather than guessed at.

  Everything inside the nested `<Accidental>` beyond its subtype is lost, the
  same tradeoff `ChordOrnament` already carries. **Nothing draws an ambitus
  yet** — this is round-trip fidelity only.

- **Capos and string tunings are modeled.** `<Capo>` and `<StringTunings>` are
  the two fretted-instrument annotations that sit in the voice stream: a capo
  says which fret the player has clamped and which strings it skips, and a
  string-tunings mark says what the instrument is retuned to from that point
  on. Both reached the model only as opaque preserved subtrees.

  `VoiceElement` gains `.capo(Capo)` and `.stringTunings(StringTunings)`. They
  are voice elements rather than `SystemElement`s because upstream gives them
  `ElementFlag::ON_STAFF` and no system flag — hiding the guitar staff should
  take its capo with it, unlike a tempo mark. `StringTunings.stringData` reuses
  the `StringData` value this release also added under `<Instrument>`, so the
  same tuning type now serves both places MuseScore writes one.

  **An absent tag on a `<Capo>` does not mean zero.** MuseScore omits a
  property equal to its `propertyDefault`, and `Capo`'s defaults are `active =
  true` and `fretPosition = 1` — not the `false` / `0` that its C++ struct's
  field initializers suggest. So the most ordinary capo in existence, active at
  fret 1, is written with neither tag present. Decoding those as false and 0
  would silently turn an active capo inactive, and a capo changes sounding
  pitch. The decoder follows `propertyDefault`, and keeps an absent tag
  distinct from an unparseable one — MuseScore's reader turns
  `<fretPosition>abc</fretPosition>` into 0, which means "no capo", not 1. The
  encoder writes those three scalars unconditionally so a round trip cannot
  re-introduce the ambiguity.

  `Capo.transposeMode` is optional rather than a plain value because that tag
  is a MuseScore **4.7** property while this encoder declares 4.60. `nil` means
  the source carried none, and none is then written, so a file this library
  produces never gains a tag its target version does not know. The two elements
  themselves are 4.1 and later.

  `<style>`, `<placement>`, font overrides and the `StaffTextBase` channel and
  swing tags stay in preserved markup. **Neither element is engraved or
  sounded yet** — in particular no capo transposition is applied to playback;
  this is round-trip fidelity only.

- **Fretted-instrument tuning is modeled.** `<StringData>` is what tells a
  reader which pitch each string of a guitar, bass, or banjo is tuned to, and
  how many frets it has. This library kept `Note.string` and `Note.fret` but
  had nowhere to read the tuning from, so a tablature position was a pair of
  numbers with nothing to interpret them against.

  `Instrument.stringData` now holds a `StringData`: the fret count and one
  `InstrumentString` per string, in file order, each carrying MuseScore's
  `open` and `useFlat` flags. MuseScore 2's `<Tablature>` spelling decodes to
  the same value and is written back out as `<StringData>`.

  Three upstream behaviors are deliberately not reproduced, because this
  value's job is to give back the file it read: `instrString::startFret` is
  derived at load time upstream and never serialized, so it is absent here;
  the fret count is kept as written rather than being overwritten with 24 the
  way MuseScore's reader does for a five-string banjo; and an empty tuning is
  written back rather than dropped, which is what MuseScore does with one.

  The list of strings is positional — `Note.string` is an index into it — so a
  `<string>` whose pitch will not parse keeps its slot at pitch 0 rather than
  disappearing and renumbering every string after it.

  **Nothing converts a pitch to a string and fret yet.** The tuning is modeled
  so that validating or recomputing a tablature position has somewhere to read
  from; the conversion itself, along with capo handling, fret diagrams, and
  string tunings, is still missing. See `docs/musescore-model-parity.md` §4.1.

- **Sticking and expression marks are modeled.** `<Sticking>` and
  `<Expression>` are MuseScore's drum R/L indications and its expressive text
  (`dolce`, `espressivo`) — a segment annotation each, written into the voice
  stream ahead of the chord they sit on. Both reached the model only as opaque
  preserved subtrees.

  `VoiceElement` gains `.sticking(Sticking)` and `.expression(ExpressionText)`,
  so both now keep their position in the voice stream as modeled values rather
  than as source XML. `ExpressionText` carries `snapToDynamics` as `Bool?`,
  because MuseScore writes that tag only when it is unstyled and differs from
  the style's value — an absent tag means "follow the style", which is not the
  same as `false`. `SetElementVisible` accepts both, and the edit planner now
  counts them as part of a segment's annotation run, so setting a dynamic on a
  chord that also carries a sticking replaces the existing dynamic instead of
  adding a second one.

  The Swift type is `ExpressionText`, not `Expression`, because `Foundation`'s
  Predicate API already defines `Expression` and this library re-exports
  `Foundation` from `SheetMusicFoundation`. The MSCX tag is unchanged.

  `<style>`, `<placement>`, `<offset>`, font overrides, and the voice-assignment
  properties stay in preserved markup — unlike `Fingering`, whose style says
  what the number means, a style on these two is ordinary text styling.
  Inline markup inside `<text>` flattens to plain text, the limitation
  `StaffText` has. Two version notes: `<Expression>` is a MuseScore 4.1 element,
  so a v3-target encode emits something MuseScore 3 drops, and it is not
  down-converted to the expression-styled `<StaffText>` that MuseScore 3 wrote,
  because reading that back would produce a `StaffText`. **Engraving and
  playback are unchanged** — neither mark is laid out or sounded; this is
  round-trip fidelity only.

- **The Android bridge can write a score, name a failure, and select a range.**
  Three capabilities the Swift side had all along and the JNI surface never
  exposed, so an Android host could reach less of this library than the library
  could do.

  `nativeLoadScore` had no counterpart: a host could open a score, lay it out,
  play it and edit it through `nativeApplyEditIntent`, and then had nowhere to
  put the result. `ScoreEncodeBridge` / `nativeEncodeScore` /
  `ScoreHandle.encodeToMscx()` write `.mscx` and `.mscz`, with the
  MS3-compatibility target and the `emitPreservedMarkup` escape hatch an Apple
  host already had.

  `nativeLoadScore` also answers `0` for every failure — a corrupt ZIP, an
  unrecognized format and a structurally invalid `<Measure>` are one answer,
  where an Apple host gets a `ScoreFault` whose dotted `code` is a localization
  key. `ScoreHandle.loadWithDiagnostics` returns that code and, just as
  importantly, the parser's non-fatal diagnostics: the parsers are permissive by
  design, so an unknown ornament is *dropped* and the score loads anyway, and
  this was the only thing standing between a host and telling its user that part
  of their file did not survive the trip. `ScoreLoader.loadScore` is now a
  projection of a new `loadScoreWithDiagnostics`, so there is still exactly one
  switch over `SniffedFormat`.

  `nativeItemIDsInRect` exposes `ScoreHitTester.itemIDs(in:)` — the marquee query
  the Apple example drags a rubber band with, which has always cross-compiled and
  had no entry point, leaving Android hosts able to select one item at a time.

- **Android and browser hosts can reach the rest of `ScoreViewOptions`.**
  `LayoutOptionsWire` carried five of twelve knobs and `LayoutBridge` hard-coded
  the rest: the measure-number policy was pinned to `.systemStart`, the
  multi-measure-rest threshold to 2, the system gap to `staffSize × 1.25`, the
  two glyph magnifications were unreachable, and the three-way
  `LayoutBreakPolicy` was flattened into a boolean that could not express
  `.ignoreSystemBreaks` at all. Eight appended fields, each defaulting to what
  the bridge hard-coded.

- **`ScorePdfExporter` on Android.** PDF export was Apple-only, so a host could
  engrave a score and not hand the user a printable page, while the PDF
  *importer* had shipped on Android all along. It replays the same draw program
  the screen renders into `PdfDocument`, one page per `EncodablePage`, with
  glyphs staying vector — and reuses the screen renderer through
  `CanvasDrawScope` rather than interpreting the command list a second time.

- **`AndroidPlaybackEngine` gains master gain above unity, a master output
  stage, a level meter, held preview notes, and a SoundFont swap.**
  `setMasterGain` replaces a `setMasterVolume` that clamped to 0…1, leaving a
  host with no way to calibrate a quiet SoundFont; `setMasterOutputStage`
  chooses what happens past full scale (`SoftClip` is a port of the Swift curve);
  `startLevelMonitoring` reports peak and RMS post-gain and pre-shaping;
  `previewNoteOn` / `previewNoteOff` sound a note for as long as it is held,
  which a note-input UI needs and the fixed-duration `playPreview` cannot give
  it; and `reloadSoundfont` swaps the bank without tearing the engine down and
  losing the transport position, the loop and every mixer setting.

- **`Score.metaTags` reaches Android whole.** `ScoreMetadataWire` carried
  `workTitle` and `composer` alone, so a host could not show a copyright line, an
  arranger or a lyricist the file plainly states. The map is carried key-sorted,
  because `Dictionary` iteration order is seeded per process and an unsorted
  encode would make the same score produce different bytes on every run.

- **Break indicators reach non-Apple hosts.** `nativeBreakIndicators` /
  `BreakIndicatorOverlay` mark the measures carrying an explicit `<LayoutBreak>`,
  which `LayoutOptionsWire.breakIndicatorVisibilityRaw` could ask for and nothing
  answered. The rule for which measure earns a badge moved out of the SwiftUI
  overlay into `SheetMusicLayout.BreakIndicators` so both renderers read one
  spelling: a badge that appears on one platform and not the other — or on a
  measure whose break the current `LayoutBreakPolicy` is ignoring — is a lie
  about the file. The policy therefore gates before the visibility does.

- **The continuous-view sticky header reaches non-Apple hosts.**
  `nativeStickyHeaderProgram` / `StickyHeaderPane` freeze the current clef, key
  signature, time signature and instrument name at a horizontal view's left edge,
  so a reader scrolled past bar 1 can still see what key and metre they are in.
  `SheetMusicUI.StickyHeaderView` has done this on Apple; no other host could,
  because the pane is a *synthesized* system rather than a slice of the score and
  nothing bridged the synthesis. The synthesis itself
  (`LayoutEngine.stickyHeaderSystem`) was already portable, so the pane comes
  back as an ordinary one-page draw program — one renderer, and a change to how a
  clef is drawn reaches the pane for free.

- **Kotlin can author an edit intent, not just relay one.** The wirelet
  registration for `SheetMusicEditWire/Intent` was deliberately absent, so
  `nativeApplyEditIntent` could only take bytes produced elsewhere: an Android
  host could hit-test, place a caret, apply, undo and redo, and never originate
  an edit, while an Apple host had the whole `EditCommand` set and the browser a
  typed `EditIntent` union. `emitModels` generates the models as well as the
  codecs, which is what makes the registration possible. Proven against Swift's
  own bytes rather than against itself: the 87 committed edit-replay step assets
  all decode and re-encode byte-identically through the generated codec.

- **`armeabi-v7a` is an opt-in ABI rather than an unsupported one.** Three
  READMEs said "not supported"; measured, the Swift Android SDK carries the
  triple and runtime, the NDK has the sysroot, and both native dependencies of
  the audio module ship the ABI. `SHEET_MUSIC_ANDROID_ABIS=…,armeabi-v7a
  Scripts/android-build-libs.sh` links and stages it. It stays out of the default
  because a third full cross-compile costs a third more wall clock on every
  build, for a shrinking share of API-28-and-later devices.

- **`Android/SheetMusicComposeAndroid/README.md`** — the module is published and
  named in the root README's artifact table and was the only one of the three
  AARs without a README of its own.

### Fixed

- **The title block stays sharp at any zoom, and no longer draws a black
  hairline down its trailing edge.** `TitleFrameView` was still the SwiftUI
  `Canvas` every renderer used to be, and a `Canvas` rasterises once at its
  layout size — so magnifying the page magnified that bitmap while the
  engraving under it stayed crisp. It is a `CAShapeLayer` tree now, built from
  the same glyph outlines and re-rendered at whatever scale the host ends up
  at, which is the move `SystemLayerView` made for the systems and nobody had
  made for the title block.

  The PDF exporter keeps drawing through `TitleFrameRenderer` — a
  `GraphicsContext` writing into a PDF is resolution-independent already — and
  the two now share `placedLines`, so every decision about WHERE a line goes is
  made once and screen and export cannot drift apart.

  The white paper comes from the host view's own backing layer rather than a
  filled rect, which retires the hairline: the old canvas was declared
  `opaque: true` and filled the width it was ASKED for rather than the size it
  was laid out at, so a rounding step's worth of pixels stayed black down the
  frame's trailing edge.

- **A pause leaves nothing sounding, so the next preview is alone.**
  `SwiftySynthBackend.pause()` only cleared `isPlaying`. Stopping the transport
  stops event dispatch, so the note-offs belonging to whatever was sounding at
  that instant never arrived and those voices stayed in their sustain segment
  for as long as the backend existed. Parking the `AVAudioEngine` right
  afterwards hid it the way a freeze-frame hides motion: `playPreview` un-parks
  the graph to sound a single note, and the frozen chord came back with it, and
  `renderCountIn`'s "a note left ringing decays naturally" was false for a
  voice that was never released.

  `SwiftySynthPausedVoiceTests` measures it without hardware or ears — render
  two seconds, pause, render five more offline. Before this the final slice
  still peaked at 0.024 against 0.111 while playing; after it, silence. What it
  costs: a note held across a pause no longer resumes ringing when playback
  resumes, because the sequencer does not re-articulate it — which is what
  MuseScore and every DAW do with a pause. The AU path had the identical hole,
  and since `AVAudioSequencer.stop()` is Apple's, the engine sends All Sound
  Off across its attached units instead.

- **The selection range box measures the time it covers, not the ink it is
  drawn with.** Both horizontal edges came straight off notehead origins. The
  right edge stopped at the last selected notehead's own x, so the box ended in
  the middle of the note it was supposed to contain; it now runs to just before
  the next onset column, or to the measure's closing barline when the selection
  ends the bar. The left edge started at the ink even when the ink is centered,
  so a box around a whole-measure rest began halfway through a bar it covers
  whole; a `.measure` rest now contributes the bar's first beat.

  Both edges read `LayoutMeasure.tickColumns`, the cross-staff tick→x map
  placement already produces, so "the next onset" means the next segment
  boundary anywhere in the system. Both are floored by what the old measurement
  produced, so the box can only grow — a notehead nudged right of its own
  column can never pull an edge in past the glyph it is drawn around.

- **A letter key added to a chord lands above it, not below.**
  `NoteInputPlanner.pitch(forLetter:above:)` and
  `MeasureAccidentals.LetterOctave` split the octave choice into the two
  questions it always was: a letter writing at the caret wants the octave
  nearest what was just played, while a letter stacking onto a chord wants the
  lowest one above what is already there. MuseScore branches on exactly this
  (`resolveNoteInputParams`), and answering both with "nearest" put the note
  below as often as above — A added to a chord topped by C3 came out A2.

- **`Score.strippingPreservedMarkup()` now reaches the system lane.** It walked
  `blocks` and `parts` and stopped there, so `Score.systemMeasures` — where the
  decoder lifts tempo marks, rehearsal marks, staff text, swing directives and
  instrument changes — was never visited, and a score stripped for comparison
  still carried source-only XML. Only `.instrumentChange` reaches a bag (on the
  `Instrument` it swaps in, and below that its `StringData` and channels), which
  is why it took a mid-score instrument change to expose. The per-instrument
  clearing is now one helper shared with the `parts` walk instead of three
  repeated lines.

- **A fingering on a grace note kept its preserved markup.** The chord and
  grace-chord walks each expanded `Note` themselves and had drifted: the grace
  side cleared `symbols` but not `fingerings`. Both now call one `Note` helper,
  so attaching a new child to `Note` is a one-place edit.

- **The strip walk is now covered by a gate that does not need a maintained
  list.** Each existing test names the bags it checks, which only proves the
  author remembered their own type — the two bugs above are what that misses. A
  new test reflects over every committed fixture's stripped `Score` and fails on
  any preserved-markup property left non-empty anywhere in it, reporting the
  path, and asserts the corpus had markup to begin with so an all-empty corpus
  cannot pass it vacuously. It matches a property by name — any label holding
  both "preserved" and "markup" — rather than by type, so a second kind of bag
  added later is covered rather than invisible to the gate meant to find bags.
  Its limit is the corpus, not the list: a shape no fixture contains — a
  fingering on a grace note, as it happens — still needs a test of its own, and
  has one.

- **A measure's manual stretch and its measure-number offset no longer vanish
  on save.** Both are things an engraver sets by hand — widening one bar to fit
  a dense passage, nudging a bar number away from a collision — and opening such
  a score and saving it silently discarded them.

  The cause was in how the reader declares what it understands. Anything it does
  not claim is carried through untouched, so the way to lose something is to
  claim it and then not store it. These two were claimed and dropped, and no
  test could see it: the check that guards against exactly this loss compares
  what a set of sample scores contains before and after a round trip, and none
  of those samples happened to use either feature. One that does has been added.


### Changed

- **Score text is drawn at its real weight everywhere, not only on Apple
  (`DrawProgram` v7).** MuseScore's role defaults set tempo marks, rehearsal
  marks and instrument-change text bold, and jazz chord symbols, free-form
  dynamics and glissando labels italic. The Apple renderer applied all of it
  through `ResolvedTextStyle`; the draw program had no way to say "bold", so
  every other renderer over the same layout drew regular upright text.

  v7 appends `setTextStyle(flags:)` — a state opcode beside `setColor` /
  `setDash` / `setRotation`, carrying a bitmask so a third trait costs no wire
  change. `italicText` said the same thing in a second way for two call sites and
  is superseded: still decoded, no longer emitted.

  Three renderers consume this program, not two: the Compose module, the
  browser's `@jiyimeta/sheet-music-web`, and the Examples app's fork of the
  Compose one. All three decode the opcode, apply bold and italic, and restate an
  active style at each band boundary — the browser's flat decoder throws on an
  unknown opcode, so a stream with bold text would otherwise have failed to draw
  a page at all rather than drawing it in the wrong weight.

  The metrics move with it, and that is why this is one change rather than two: a
  rehearsal mark's frame is sized from the measured text, so a renderer that can
  draw bold fed by a table that can only measure regular puts the letters through
  the right-hand edge of their own box — strictly worse than the consistent
  regular-weight rendering it replaces. `FontWeight` gains `.bold`,
  `FontMetricsTable` resolves it through a `"<face>-Bold"` record — and **neither
  producer writes one**, which is a measured result rather than an omission.
  Building that record on Android with `Paint.isFakeBoldText` (the emboldening
  the renderer paints with, since Edwin ships as one Roman face) and running it
  on a device reported an advance for 'A' of 721.9961 against the regular face's
  721.9961: Skia's synthetic bold thickens strokes without widening advances, and
  CoreText has no bold member to resolve either. The record would be a duplicate,
  and the fallback's numbers are the correct ones — `drawText` advances by the
  amounts it measures, so a rehearsal-mark frame sized from the regular face fits
  the bold text inside it. `FontMetricsBuilderTest` now pins that equality, so if
  a future Android release does widen synthetic bold, the one place that would
  notice says so. **No SMFT version bump** either way: faces are a name-keyed
  dictionary, and the convention is there for a host that ships a real bold file.

- **CI runs all three Android modules' unit tests.** The workflow named
  `:SheetMusicAudioAndroid` alone, and `:SheetMusicComposeAndroid` is downstream
  of it — so the module that decodes the draw program and paints it was neither
  built nor tested on any push, and its one test ran only at release-tag time in
  the publish workflow, which is not a gate. The same job now also runs the
  instrumented tests on an emulator, which is the first time
  `FontMetricsBuilderTest`, `EditSessionReplayTest` and
  `EditSessionReplayParityTest` have run anywhere.

  They pass. On an API 35 arm64 emulator: 5 tests, 0 failures, both
  `replayMatchesHostGoldens` methods among them — the original edit chain and the
  frozen 92-step parity one, each relayed step by step from Kotlin across JNI
  into a second, separately-linked image of the engine, with equal fingerprints
  at every step. `docs/edit-commands.md` recorded that run as "the one
  outstanding verification for this project"; it now records the result.

  `ScoreCanvasGoldenTest` joins them, and it is the first thing anywhere that
  looks at what the Android renderer actually draws: it engraves a score, paints
  page 0 into a `Bitmap` through the same `drawCommands` the screen uses, and
  compares it to a committed PNG. The Swift suite asserts on the draw *program*
  and the Kotlin unit tests on band arithmetic; neither can see a glyph that
  stopped drawing or a paint state that leaked past its `setColor`. Its fixture
  carries a bold tempo mark and a framed bold rehearsal mark on purpose — a
  golden taken from a score with no styling would match another picture of a
  score with no styling while the style path silently broke.


## [2.5.0] - 2026-09-04

### Added

- `ScoreViewOptions.fixedLayoutWidth` pins the wrap width of vertical-scroll
  mode so the engraving stops re-flowing when its container resizes — a
  window resize scrolls or zooms instead of re-wrapping every system.
  Default `nil` keeps existing behavior, which follows the container width.

- **Chord ornaments are modeled.** MuseScore 4 split `Ornament` out of
  `Articulation` so that a trill, turn, or mordent could carry the state that
  makes it sound — which scale degree the auxiliary note takes above and below
  the written note, whether that note draws an accidental, and whether the
  realization starts on the upper note. This library modeled none of it, and
  read `<Ornament>` as an unrecognized element.

  `Chord.ornaments` now holds `ChordOrnament` values: the 23 symbols
  MuseScore's master ornaments palette offers plus an `.unknown` escape for
  anything outside it, both intervals, the accidental pair, and
  `ornamentShowAccidental` / `ornamentShowCueNote` / `startOnUpperNote` /
  `ornamentStyle` / `play`. A `.mscx` round trip is typed rather than opaque,
  and a v3 encode degrades each ornament to the `<Articulation>` spelling
  MuseScore 3 understands.

  Three things stay outside the model on purpose. The cue-note `<Chord>` is a
  value MuseScore recomputes from the parent chord on every layout, so holding
  it here would go stale the moment that note is edited; `<direction>` and
  `<placement>` are base `Articulation` properties that `ChordArticulation`
  does not model either. Both ride through a round trip as preserved markup.
  MuseScore 3's spelling of an ornament — `<Articulation>` with an `ornament…`
  SymId — keeps decoding as an articulation, because converting it would change
  the element shape a round trip produces.

  **Playback and engraving are unchanged.** The MIDI renderer does not yet
  realize an ornament into notes and the engraver does not place its glyph; the
  intervals are modeled so that both have somewhere to read them from.

- **Note fingerings are modeled.** `<Fingering>` was an unrecognized `<Note>`
  child, so a finger number, a guitar-hand fingering, or a string number
  reached the model only as an opaque preserved subtree — in scores where it is
  some of the most common notation on the page.

  `Note.fingerings` holds `Fingering` values, several per note where the
  notation calls for it. Upstream the four variants are *text styles*, but on
  this element the style is what says whether "2" means a finger, a hand, or a
  string, so it is modeled as the element's role; a style outside the family is
  kept verbatim rather than collapsing to the default.

  `<placement>`, `<offset>`, and font overrides stay in preserved markup, and
  inline markup inside `<text>` flattens to plain text — the same limitation
  `StaffText` has. Engraving does not place a fingering glyph yet.

### Changed

- **Reading a `.mscx` and writing it back no longer deletes what the model
  does not cover.** The decoder skipped every element it did not recognize and
  the encoder wrote only what the model held, so opening a MuseScore score
  here and saving it erased fret diagrams, figured bass, excerpts, `<Order>`,
  `<Synthesizer>`, `<StringData>`, chord stem directions, note playback
  `<Events>`, and most of `<Style>`. It did so silently, and no test could see
  it: the 2-pass idempotency gate compares pass 1 with pass 2, and what was
  dropped on read is already absent from pass 1.

  Each MSCX decoder now declares the child tags it consumes and hands the rest
  to the model as `PreservedXML`, which the encoder writes back after its own
  output. A `<voice>` child keeps its position in the stream as the new
  `VoiceElement.preserved` case, because a `<Symbol>` or `<FiguredBass>`
  between two chords means "attached at that tick". Capturing only the
  *unconsumed* children is what makes this safe under editing: nothing the
  model represents is ever in a bag, so a preserved copy cannot resurrect
  content an edit removed.

  Measured over the committed fixtures, the `parent/child` element pairs lost
  on a round trip fall from 248 to 82, and the remainder are allowlisted with
  a stated reason in the new preservation gate.

  **Preserved markup is source fidelity, not a semantic guarantee.** An edit
  can leave a preserved `<Excerpt>` describing the part layout of the original
  score. Hosts that would rather not carry it can encode with
  `MSCXEncoderOptions.emitPreservedMarkup` set to `false`, or call
  `Score.strippingPreservedMarkup()`.

  Two fixes fell out of the work. `<Arpeggio>` was decoded into
  `Chord.arpeggio` and then never written, so arpeggios and their
  `<timeStretch>` / `<userLen1>` vanished on every save; the encoder now emits
  them. And a `.mscz` whose style lives in `score_style.mss` keeps that file's
  unmodeled style keys when its inline `<Style>` is written back.

  See `docs/development/mscx-preserved-markup.md`.

- **The metrics table measures the text face too, and is served under a new
  name.** Through SMFT v3 the table carried Bravura alone, so on Android and in
  the browser every non-SMuFL face — Edwin, which is what MuseScore's
  `Sid::*FontFace` defaults all name — answered from `StubFontMetricsProvider`:
  0.85 / 0.25 em against Edwin's measured 0.737 / 0.263, a `leading` of 0
  against Edwin's 0.2 em, and, for every advance, a *bucket estimate* rather
  than a table (digits 0.5, uppercase 0.65, lowercase 0.5, punctuation 0.3 em).
  Lyric rows landed about 1.4 pt off, a tempo mark's Edwin half about 0.7 pt,
  multi-line annotations stacked one line gap tight, and every rehearsal-mark
  frame, harmony width and lyric width was sized off five averages.

  SMFT v4 carries several faces: the vertical metrics moved out of the header
  into a per-face record, `leading` joined them, and the face's name precedes
  them as length-prefixed UTF-8. Faces are matched case-insensitively, because
  a score's `<font face="…">` is author-supplied text. A face the table does
  not carry still falls through to the stub, and a codepoint a carried face
  lacks falls through *per scalar* — Edwin has no CJK at all, so a Japanese
  lyric keeps the stub's 1 em per ideograph.

  **Renamed, but not breaking — both old names keep working through 2.x.**
  The browser asset is now `assets/sheet-music.smft`, and
  `BravuraMetricsBuilder` is now `FontMetricsBuilder` (same
  `buildTable(assets:)` shape), because neither is Bravura-only any more.
  A host on the old names is not broken by this release:
  `assets/bravura.smft` still ships, as a byte copy of the new table that
  `preflight.sh` pins equal, and `BravuraMetricsBuilder` remains as a
  deprecated object forwarding to `FontMetricsBuilder`. **Both shims are
  removed in 3.0.0** — move to the new names when you upgrade, not when
  they disappear. Nothing changed on the Swift side: the table type was
  never public API.

  A v3 table does make `installSMuFLMetrics` return `false`, so a host
  pinning its own pre-2.5.0 copy of the table must ship the new one.
  Android hosts should serve `fonts/Edwin-Roman.otf` from the same
  `AssetManager` as `fonts/Bravura.otf` to get the text face; it is
  optional, and a host without it keeps the pre-v4 text estimates rather
  than failing. `installSMuFLMetrics` and `nativeInstallSMuFLMetrics` keep
  their names.

  **Text WIDTHS still differ between Apple and the other two platforms, by up
  to 0.1 em.** `AppleFontMetricsProvider` measures through `CTLine`, which
  kerns; the table sums per-glyph advances, which cannot. Measured on Edwin at
  a 1000 pt reference: `P.` 99 units, `AV` 96, `Va`/`Yo` 84, and the other way
  for `rit.` (−28) and `Piano` (−17); digits do not kern at all. That is well
  inside the error this change removed — the stub called every uppercase letter
  0.65 em against Edwin's 0.722 for `A` alone — but it is not zero, and only
  the vertical metrics are now identical across platforms.

  Android's table also carries four fewer text codepoints than the browser's
  (865 against 869), verified on a Pixel 8a. Edwin's `cmap` maps 866 at or
  above U+0020; CoreText resolves three compatibility codepoints the font does
  not contain (U+2010 and U+2011 to the U+002D glyph, U+A789 to U+003A) and
  Skia does not, while U+00AD SOFT HYPHEN is mapped but measures as blank under
  Skia and as inked under CoreText. All four are punctuation whose stub
  estimate lands within 0.04 em of Edwin's own advance.

- `FontMetricsBuilder` reads each font's `cmap` itself rather than asking
  `Paint.hasGlyph` which codepoints a face has. `hasGlyph` consults the system
  fallback chain even for a `Typeface.createFromAsset` face: measured on a
  Pixel 8a it claimed Edwin covers CJK, kana and emoji, and a BMP walk driven
  by it built a 55,093-entry text face — every codepoint the device can render
  in any font, each measured against whatever font Android would have
  substituted — where the font has 866. It cost the SMuFL face a glyph too
  (3,411 against CoreText's 3,410). `getTextWidths` and `getTextPath`
  substitute the same way, so the walk is now restricted up front by the file's
  own `cmap`. `FontMetricsBuilderTest` runs on a device and pins the built
  table against the committed one, which is the only check that would have
  caught any of this.

- Two exact-Y assertions that had to stay Apple-only — the tempo mark's band in
  `LayoutElementShapeTests` and the lyric row's drop in `SkylineAutoplaceTests`
  — now run on every platform shape, at a tolerance tight enough to fail if one
  platform's text metrics drift from another's. `TestSupport.installApple`
  registers the repo's `Edwin-Roman.otf` to make that comparison honest:
  `CTFontCreateWithName` answers an unregistered family with the system font, so
  the suite had been measuring Helvetica while calling it Edwin.

### Fixed

- **A system that announces the next system's key or time change engraved
  the announcement outside the staff.** `staffLineEndX` clipped the staff
  lines to the terminal barline while `courtesyElements` placed the glyphs
  past it, so the accidentals and numerals floated in blank space. The
  lines now span the reserved band to the measure's right edge whenever an
  announcement is present, which is what MuseScore does
  (`TLayout::layoutStaffLines` lays out the whole measure, announce
  segments included).

  That boundary also takes a double barline now, but only before a **key**
  signature: MuseScore's `keySigCourtesyBarlineMode` defaults to
  `DOUBLE_BEFORE_COURTESY` while `timeSigCourtesyBarlineMode` is
  `ALWAYS_SINGLE`, so a time-signature announcement stays single, and a
  synthesized barline is never upgraded mid-system, over an explicit
  barline, or over a repeat end. Checked against MuseScore v4.6.4, the
  release this project targets.

- **Android and the browser drew every barline as one thin line.** The
  portable bridge discarded the barline subtype, so final, repeat and
  double barlines were indistinguishable from a normal one. Each subtype
  now renders with the offsets the Apple renderers use, shared through
  `BarLineGeometry`, and repeat dots draw as SMuFL `repeatDot` glyphs
  because `DrawCommand` has no arbitrary-path fill. One known difference
  remains: the bridge scales its dot to the 0.3 sp the Apple renderers
  already filled rather than Bravura's natural 0.4 sp ink — unifying on
  the SMuFL size would move every Apple repeat barline, so it is a
  follow-up rather than part of this fix.

- `PagedScoreView` was reverting seven caller options to their defaults —
  `includeTitleFrame`, `breakIndicatorVisibility`, `graceNoteMag`,
  `smallNoteMag`, `showsInvisibleElements`, `measureNumbers` and
  `lyricsVisible` — because it rebuilt `ScoreViewOptions` field by field
  instead of copying the caller's value. **This is a user-visible behavior
  change on upgrade**: any host that set one of those options and used
  paged mode was silently getting the default instead. `PagedScoreView` now
  copies the caller's options and only forces `wrapToViewWidth` on.
- Playback follows a change of audio output. `AVAudioEngine` stops itself when
  the I/O configuration changes — the user picks a different output device on a
  Mac, headphones come out on iOS — and nothing observed that, so the score went
  silent while `PlaybackEngine.state` still reported `.playing`. The engine now
  rebuilds its graph on the new route, keeping the cursor, the transport (playing
  stays playing, paused stays paused) and every mixer strip. Offline exports,
  which render on their own engine, are untouched.
- An automatic graph rebuild that fails is no longer silent: the error lands in
  the new `PlaybackEngine.lastGraphRestartError` and the transport reports
  `.stopped` instead of an inaudible `.playing`. This also covers the SoundFont
  hot-swap (`reloadSoundfont(resolver:)`), whose failure was previously
  unobservable by design.

## [2.4.1] - 2026-09-04

### Fixed

- **A `.mscz` saved by MuseScore 4.4+ lost its entire score `<Style>`, so a
  score-level swing played straight.** Those versions write the style block to a
  separate `score_style.mss` entry in the container and omit it from the `.mscx`
  altogether; `MSCZReader` read only the `.mscx` and silently substituted
  MuseScore's built-in defaults — swing off, 1.75 mm staff space, A4. Scores
  that carry their swing as an in-piece `<swing>` directive were unaffected,
  which is why the loss showed up as "swing works in some scores but not this
  one". The reader now reads `score_style.mss` into the style before the score
  body and lets an inline `<Style>` override it tag by tag, the order MuseScore
  itself uses (`MscLoader::loadMscz`). Besides swing this restores the score's
  real staff size and page geometry to PDF export. A style file that will not
  parse is reported as a `mscz.styleFile.*` diagnostic and the score still
  loads.

## [2.4.0] - 2026-09-03

### Added

- **M4A and AIFF export in the browser.** `PlaybackEngine.exportAudio` takes a
  `format` and returns the bytes together with the MIME type and file extension
  to call them, so a host no longer hardcodes both; `exportWav` stays as the
  shorthand it was. M4A goes through WebCodecs' `AudioEncoder` and an ISOBMFF
  muxer written in the package — `MediaRecorder` would also mux MP4 but records
  in real time, which would undo the point of rendering offline. The muxer
  writes an edit list so the encoder's 2,048 frames of analysis delay stay out
  of the presentation: without it the file decodes, holds the right audio and
  reports a plausible duration while starting 46 ms after the WAV from the same
  render. AIFF needs no browser capability at all and was missing only because
  WAV went first. `supportedExportFormats()` reports what this browser can
  actually write.

- Scanned (image-only) PDFs import. `PDFImporter.parse` and `parseWithGeometry` rasterize every page the
  vector walker finds no music on and read it through an optical music recognition detector — when, and only
  when, `PDFImportOptions.omrTileClassifier` is set. Left `nil`, the importer does exactly what it did before:
  no rasterization, no model load, no new code path. The decision is per page, so a typeset title page followed
  by scanned music needs no choice from the caller — though a page with no vector music on it, that cover
  included, does pay one detector pass (about 1.5 s per page in a Release build; many times that in Debug).
  `omrRenderDPI` (default 300) sets the resolution and is clamped, with a warning, below 72. A page that cannot be rasterized or read costs a warning and its own
  content, never the document. Nothing textual comes off a scanned page — there is no OCR.
- `SheetMusicOMRModel`, a new Apple-only product bundling the trained detector as a compiled Core ML model
  (~1.1 MB) behind `CoreMLTileClassifier`. Separately linkable, so a consumer that never reads scans carries
  none of it; `SheetMusicPDF` does not depend on it. `CoreMLTileClassifier(modelRoot:)` loads an external
  checkpoint instead. The portable half of the detector — tiling, head decoding, merging, and the assembly of
  detected glyphs with the classical-CV staff lines, stems and beams into the importer's own content model —
  lives in `SheetMusicPDF` behind the public `OMRTileClassifier` protocol, which is the whole platform seam an
  ONNX or other backend has to implement.
- A raster page hands the importer one clef per position — the highest-scoring one. The detector's own
  suppression is per class, so a clef and its octave variant on the same spot both survive it, and the
  reader took whichever came first in the glyph list.
- `PDFImportOptions` and `PDFImportDiagnostic` are `Sendable`, so a host can build the options on one actor,
  parse on another, and carry the diagnostics back. `CoreMLTileClassifier()` is a synchronous `throws`
  initializer — the bundled model is precompiled and nothing in its load awaits; only `init(modelRoot:)`,
  which compiles at run time, stays `async`.
- `SM_PDF_OMR=1` on `swift run render-previews` reads the `SM_PDF` file with the bundled model.
- `Training/`: the Python pipeline that generates the synthetic dataset, trains the detector and exports the
  bundled model, with its own tests; `Scripts/mscz-corpus-prep.sh` / `mscz-corpus-eval.sh` score the raster
  path against a `.mscz` corpus's own answers.
- **Every notation feature the `Score` model can express now has a named `EditCommand` reaching it, short of the
  handful `docs/edit-commands.md` §C still lists** — the edit-command parity project
  (`docs/superpowers/specs/2026-09-02-edit-command-parity-design.md`): forty-four
  commands, reachable as `EditIntent` cases at wire indices 30–73, planned by `ScoreEditSession`, and pinned by a
  second cross-platform replay chain (`editReplay-parity/`, Swift + WebAssembly + Kotlin) that is now frozen at
  ninety-two steps like the first — never extended or re-recorded again, so a new command opens a new chain. A
  "nil clears" mark is one intent whose payload is optional (a value writes or replaces, `nil` removes); an intent
  that restates what the score already says plans to nothing and is refused rather than recorded as an empty undo
  step; every score location travels as a nested reference-family struct (`MeasureRef`, `PartRef`, `VoiceRef`,
  `VoiceElementRange`, `Sources/SheetMusicCore/Score/References/`) resolved only through `Score.canonicalStaff` /
  `score.contains(_:)` / `score[part:]` / `score[voice:]` / `score[measure:staff:]` / `score[system:]` /
  `score.voiceElements(in:)`, each mirror reserving its next wire tag, so a future stable identity can attach
  without moving a byte. `docs/edit-commands.md` §A lists them all; §C is now the true list of what is still out
  of reach.
  - Structural (30–34): `SetLayoutBreak` (line / page / section break on a measure), `SetBarLine` (a measure's
    visible end-barline style), `SetRepeatBarLines` (`startRepeat` / `endRepeatCount`, which MuseScore treats as
    measure-level state rather than a barline subtype), `SetMeasureRepeat` (1, 2 or 4 empty bars ↔ a `%` group),
    `MoveToVoice` (same tick, another voice, rests split around it). `Measure.Flags` groups the seven
    measure-level fields MuseScore writes on the first staff only, and a new `MeasureFlagsHoist` pass keeps them
    on the canonical staff across `RemovePart` / `MovePart`.
  - Range (35–40): `TransposeRange` (±1…24 semitones, tie chains moved whole with the accidental on the head
    alone, optionally re-spelled in the key), `AddIntervalToSelection` (Alt+1…9 above, Shift+Alt+1…9 below),
    `DeleteRange` (collapsing the bar-voices it emptied), `SetAccidentalsInRange`, `SetDurationInRange`,
    `RespellRange`. Each takes a `VoiceElementRange` whose bounds may be given in either order, and each is one
    `CompositeEditCommand` — therefore one undo step — built by a shared `RangeEditPlanner`: targets run in
    ascending onset order, re-found by tick in the score the previous step produced, so an onset a lengthening
    already swallowed is skipped (`[q q q q]` to half is `[h h]`, as in MuseScore), and any refusal rolls the
    whole range back.
  - Marks (41–49): `SetClef` / `RemoveClef`, `SetTempo` (a `SetTempo.Marking(beatsPerSecond:beatNote:beatDots:)`
    — the metronome mark alone, since `Tempo` has no text field), `SetStaffText` (staff or, with `isSystemText`,
    system), `SetDynamic`, `SetFermata`, `SetBreath`, `SetJumps`, `SetMarkers`. "Immediately before" means an
    attachment run — the stretch of annotations and signatures ending at the chord — so a command finds its
    element by predicate anywhere in the run and inserts nearest the chord. Lane marks are addressed by the chord
    or rest they sit on rather than by a raw tick.
  - Note / chord (50–57): `SetArticulation` (a SET, not a toggle: the intent carries `present`, so a replay is
    idempotent, and a write replaces every entry of the same kind), `SetGraceNotes` (both lists at once),
    `SetTremolo` (a `.between` span needs a following chord), `SetArpeggio` (needs two notes to spread, and
    travels as a subtype alone so re-sending it does not reset `timeStretch`), `SetGlissando` (the destination is
    the next chord), `SetDots` (0–3, delegating the retiming to `SetChordDuration` / `SetRestDuration` and
    raising their refusals under their own names), `SetChordLine`, `SetNoteParentheses`.
  - Visibility (58–61): `SetElementVisible` (any voice element carrying `ElementProperties`; a measure repeat and
    a location shift carry none and are refused), `SetNoteVisible`, `SetStemVisible`, `SetBeamVisible` — whose
    flag lives on the beam group's LEADING chord, so the intent may name any member and the planner re-targets.
    No flag cascades onto another: MuseScore's `V` on a notehead also hides its stem and beam, and here that is a
    host-side `.composite` of the three intents, which keeps each flag its own undoable fact.
  - Spanners (62–72): `SetSlur`, `SetHairpin`, `SetPedal`, `SetVolta`, `SetOttava`, `SetTextLine`, `SetTrill`,
    `SetVibrato`, `SetPalmMute`, `SetLetRing` and `RemoveSpanner`, all routed through one internal
    `SpannerPlacement` engine over three storage forms — a slur in `Chord.spanners` at its start chord, a line
    spanner as a `.spanner` element immediately before its start chord, a volta measure-granular at index 0 of
    the range's first measure on the canonical staff — with `Spanner.offsets(from:to:in:)` spelling MuseScore's
    `<next>` block byte-for-byte. Restating a spanner is refused as `duplicateSpanner` rather than silently
    ignored, so a host toggles by pairing a `set…` with `RemoveSpanner`; note the one asymmetry, that `SetVolta`
    re-homes any range to the canonical staff while `RemoveSpanner` is staff-literal, so the paired removal
    addresses `SetVolta.affectedLocation`. `Chord.spanners` now feeds `Score.stableFingerprint` by occupants, so
    a chord carrying no spanner hashes exactly as before.
  - Harmony (73): `SetChordSymbol` writes, retypes or removes the chord symbol on a chord or rest — MuseScore
    parents a harmony on any chord-rest, and a lead sheet's symbols over rests are its ordinary shape. `name` is
    the whole text as the page shows it ("Am7", "bVII", "C/E"), so every write nils `rootTpc` / `bassTpc`,
    including on a MuseScore-authored symbol it retypes, whose root letter the renderer would otherwise keep
    prefixing; a written symbol therefore carries no transposable root, and transposing chord symbols stays out
    of scope. Parentheses, offsets, `play`, font overrides and visibility survive a retype. Text is trimmed, and
    empty after trimming is refused as `EditRefusal.Reason.emptyChordSymbol`.
  - Public API the commands needed, now reachable on its own: `Dynamic.defaultVelocity(for:)` exposes MuseScore's
    dynamics table on `Dynamic` itself; `RespellMode` (`.simplest` / `.preferSharps` / `.preferFlats`) and
    `PitchSpelling.tpc(forPitch:keySig:mode:)` are the spelling seam `RespellRange` and
    `TransposeRange(respellInKey:)` both go through; `NoteDuration.baseAndDots()` inverts `dotted(_:)`; and
    `ChordArticulation.Kind.mscxToken` / `init(mscxToken:)` moved the MSCX token table into Core with both MSCX
    paths delegating to it.
    `Arpeggio.timeStretch` / `userLen1` and `ChordLine.isWavy` are deliberately not on the v1 wire, which keeps
    intents scalar; they stay reachable by building the command directly.
  - New `EditRefusal` cases across the project: `Reason.invalidRepeatCount`, `.invalidMeasureRepeatSpan`,
    `.measureRepeatSpanNotEmpty`, `.voiceMismatch`, `.destinationNotFree`, `.invalidTransposition(semitones:)`,
    `.invalidInterval(steps:)`, `.emptyStaffText`, `.noNextChord(at:)`, `.chordTooSmall(at:noteCount:)`,
    `.notDottable(at:)`, `.notBeamed(at:)`, `.duplicateSpanner(at:kind:)`, `.noSpannerAtLocation(_:)`,
    `.emptyChordSymbol`; and `ExpectedKind.clef`, `.engravable`, `.spanner`. `noNextChord` and `chordTooSmall`
    gate the write only — clearing an arpeggio or a glissando is never refused. `tupletPrecedesSlot` was added
    and removed within the project and never shipped: tuplet members store their sounding length, so every tick
    walker was already ratio-aware and the refusal guarded nothing.

### Changed

- **MP3 export is refused in the browser, explicitly.** No browser ships an
  encoder for it — WebCodecs has no `mp3` codec and `MediaRecorder` rejects
  `audio/mpeg` — and bundling a wasm LAME would put an LGPL dependency in an MIT
  package whose only runtime dependency is the WASI shim. `exportAudio({ format:
  "mp3" })` throws and `supportedExportFormats()` never lists it, which is the
  state Android already reaches on a device whose MediaCodec has no MP3 encoder.
- The bundled detector is retrained. A clef's octave variant — `clefF8va` and the rest — was engraved in the
  training data only as a lone staff or as a wall of cue-size mid-bar changes, never as the full-size clef of
  one staff among several in an ordinary score, and on real engraving the reader's confidence split between
  the clef and its plain sibling so that neither was read. Over 200 real scores it now reads all 475 of them
  where it read 242, and over the whole 657-score corpus the raster path gains 610 pitch points and 371
  duration points against the previous model, with the vector path byte-identical. Known residual: a
  `clefG8vb` is sometimes read as `clefG15mb`, priced at −37 points over that corpus.
- `parseWithGeometry` takes the same raster fallback as `parse`. Its geometry side-car carries no rects and no
  page size for a page read this way — the page's glyphs are positioned in the analysis frame, not the
  displayed page's user space, and a cursor silently a few points off the ink is worse than none — and an
  `info` diagnostic names those pages; vector pages keep their geometry untouched. The entry points that never
  rasterize, `parseUsingSwiftReader` and the Android entry, say so with an `info` diagnostic instead of
  ignoring the classifier silently.
- The tuplet reader pads a raster-detected beam's member window by the same endpoint pad every other reader
  of a beam's range applies: a fitted raster slab stops inside its outermost stems, so the raw range dropped
  an end note and the mark with it. Vector beams are read raw, as before — padding them too moved one real
  corpus score, and the 141-score vector corpus is byte-identical with the pad confined to raster beams.
- A staff whose clef never arrived is reported as a warning instead of being assumed treble in silence, and a
  key-signature block the reader turned down is reported with what it read. Diagnostics only; the score is
  unchanged.
- Pages read by the detector get a per-part clef consensus: a system-initial clef the detector was unsure
  about is resolved against the same part's other systems, since a part's clef is one fact re-engraved every
  system. Confined to detector-read pages, so vector output is untouched.
- The example Mac app's "Import Music PDF…" reads scans through the bundled model and runs the import off the
  main thread.

### Fixed

- **Articulations, fermatas and breath marks on Android and in the browser sit
  where Apple draws them**, instead of about 1.2 staff spaces (~3 mm) too low.
  The SMuFL metrics table both platforms engrave with carried per-glyph boxes
  but not the face's ascent and descent, so the provider answered those from a
  stub's 0.85 / 0.25 em — and `(ascent − descent) / 2`, which is how a centred
  glyph finds its baseline, came out 0.3 em instead of Bravura's 0. The table
  is now SMFT v3 with the pair in its header: `Tools/GenBravuraMetrics` writes
  it for the browser and `BravuraMetricsBuilder.buildTable` for Android, and
  `installSMuFLMetrics` / `nativeInstallSMuFLMetrics` refuse a v2 table rather
  than engrave off it. A host that serves its own copy of `bravura.smft` must
  take the regenerated one from `Web/sheet-music-web/assets/`.
- A hidden beam now survives a save. `MSCXDecoder` read `<Beam><visible>0</visible></Beam>` onto the following
  chord or rest and the layout honored it, but no encoder ever wrote the element back, so a score whose beam was
  hidden in MuseScore opened correctly and was silently saved with the beam shown. `MSCXEncoder` now writes the
  `<Beam>` sibling before the chord or rest that leads the group, exactly where MuseScore's `TWrite` puts it —
  after the chord's grace notes, before the `<Chord>` / `<Rest>` — and only for the hidden state, so a visible
  beam still writes nothing.
- A tempo saved through this package is no longer invisible in MuseScore 4. `MSCXEncoder` wrote a `<Tempo>` with
  its `<tempo>` alone, and MuseScore 4 draws a tempo marking only through its text, so every tempo this package
  wrote re-opened as an empty marking on the page. The encoder now derives the printed marking from the beat,
  dots and BPM and writes it as the `<sym>` markup MuseScore's own palette uses, with `<followText>1</followText>`
  beside it — which is also what lets the decoder recover the beat from the printed number, so encode → parse →
  encode is a fixed point. A file whose printed marking disagreed with its `<tempo>` re-emerges with the marking
  its `<tempo>` means.
- `Score+FermataHolds`' comment on where a fermata sits was backwards: MuseScore 4's MSCX writes it BEFORE the
  chord it holds, like MusicXML, not after. Only the comment was wrong — the resolver already searched forward
  first, and its backward fallback stays for producers that trail the fermata after the chord.
- Repeat barlines now render. Nothing in `SheetMusicLayout` turned `Measure.startRepeat` / `endRepeatCount` into
  barline geometry — only `MultiMeasureRestPlanner` read the flags — so every MuseScore-authored score with
  repeats rendered without repeat dots. `LayoutEngine+SystemBuild` now synthesizes start-/end-repeat barlines from
  the flags, without double-drawing where an explicit `.barLine` of the same subtype is already present.
- Measure flags now survive `RemovePart` and `MovePart`. Both re-anchor brackets and system elements when the
  canonical staff (part 0, staff 0) changes hands, but left layout breaks, markers, jumps and repeat flags on the
  demoted staff — invisible to layout and export, which read them from the first staff only. A new
  `MeasureFlagsHoist` pass moves the flag column onto the new canonical staff and clears the old one, with the
  inverse carrying both staves' pre-image columns so undo stays byte-exact.
- `SplitRest` remaps tuplet indices after a split. Splitting a rest inside a measure that also holds a tuplet
  later in the voice shifted every subsequent element right by one without adjusting the tuplets' stored index
  ranges, so a later `RemoveTuplet` or duration edit could target the wrong elements.
- `Arpeggio.isAscending` treated MuseScore subtype 4 as a *down* arpeggio. MuseScore's order is `3` bracket, `4`
  up-straight, `5` down-straight (`TConv`'s `ARPEGGIO_TYPES`), so a file using either straight arpeggio played its
  notes in the wrong order — 4 top-down and 5 bottom-up. Subtypes 0–3, which is everything in this repo's
  fixtures, are unaffected.
- `ScoreEditor.undo()` / `.redo()` no longer drop the stack entry when the inverse they replay refuses. Both
  popped their entry off the stack before applying it, so a throwing inverse vanished while the score stayed
  untouched, desynchronizing the undo history from the score for every undo/redo after it. Both now apply first
  and pop only on success.
- Every command that moves barlines left a chord-anchored slur's `nextMeasuresOffset` stale.
  `MeasureStructure.adjustSpannerOffsets` and `SetTimeSignature`'s re-bar path both walked `.spanner` voice
  elements only, so a slur — whose begin side lives in `Chord.spanners`, not as its own voice element — kept an
  offset counting bars of the old barring: pointing at the wrong end chord after an `InsertMeasure` /
  `DeleteMeasure` inside its span, and at the wrong moment entirely after a `.setTimeSignature` re-bar, which
  re-derives both the measure and the fraction half of the endpoint. A delete whose span ENDED at the deleted bar
  also came back one measure short from undo. All three walks now move both shapes by the same rule, and every
  write addresses the exact `Chord.spanners` slot, so a chord carrying an inner and an outer slur restates only
  the one whose endpoint moved.

## [2.3.1] - 2026-08-31

### Fixed

- `GMDrumset` engraves every drum where MuseScore Studio engraves it. The table's lines came from nowhere
  anyone could name and agreed with MuseScore on five of twenty-seven pitches: the kick sat a line above the
  space it belongs in, every tom was two lines off, and the low floor tom was written stems-down in the feet
  voice although it is played by hand. Seven heads were wrong too — most visibly the open hi-hat, which wore
  the closed hi-hat's plain cross and so could not be told apart from it. All of it is now transcribed from
  `share/instruments/instruments.xml`'s `<Instrument id="drumset">`, the block MuseScore itself builds a
  Drumset part from, with `smDrumset` covering the four pitches that block omits.
- Nothing migrates: a score written before this carries its own `<Drum>` lines and keeps them, because its
  notes are already engraved where the file says. The new values reach newly authored kits — `Score.blank`'s
  drum part, a MIDI import's invented kit, and a host writing drums through `SetDrumsetEntry`.

## [2.3.0] - 2026-08-31

### Added

- `SetPartNames` renames a part: the long name engraved at the left of the first system, and the abbreviation
  engraved there on every system after it. Both names travel in one command, so a host editing both gets one
  undo step rather than two that can be taken back into a half-renamed score, and `nil` clears rather than
  leaving a name alone — a part with no abbreviation engraves no label from the second system on, which is a
  thing a score can want to say. Reachable as `EditIntent.setPartNames`, which resolves to nothing to apply
  when both names already read that way, and over the wire as case 29.
- `Part.trackName` and `Instrument.id` are deliberately untouched by the rename, so a part called "なおき" keeps
  playing the piano it is: the sound, the transposition and the drum kit all key off the id, and `trackName` is
  where a host reads the instrument's own name back from.

### Fixed

- A part rename now invalidates the systems that draw its label. `LayoutCache.SystemInputs` carried no part
  name, and a rename touches no measure and no system-lane element — so every other input stayed bit-identical,
  the cached system was served, and the staff kept its old name on screen. The label the system actually draws
  is part of the key now (the long name on the first system, the abbreviation on the others), which also
  re-wraps the system when a longer name widens its opening indent.
- `EditIntentCodec.decode` bounds nesting while it parses, not after. The depth limit only ever ran on the
  finished tree, so a deeply nested `composite` payload overflowed the stack building that tree and never
  reached the guard. On WebAssembly the overflow did not even crash there: the shadow stack is 128 KiB and
  wasm-ld's default layout puts `.bss` directly beneath it, so the recursion overwrote the allocator's own
  state and the process died later inside an unrelated `malloc`. Both bridges feed this decoder bytes from
  the host — the browser's from JavaScript — behind a `try?` that cannot catch a stack overflow. Encoded
  bytes are unchanged, and the accepted nesting depth (8) is unchanged.
- WebAssembly artifacts link with a 1 MiB shadow stack (`-z stack-size`) and `--stack-first`, so an overflow
  traps at the function responsible instead of silently corrupting static memory. This restored the
  WebAssembly CI job, which 2.2.0 shipped red.

## [2.2.0] - 2026-08-30

### Added

- `GMDrumset` publishes the General MIDI drum kit as one table — line, notehead, voice, stem and name per
  pitch — absorbing the three private functions the MSCX encoder held them in, and `GMPercussion.drumLineMap`
  becomes its lines-only projection.
- `Instrument.drumset`: a score's own drum kit, decoded whole from `<Drum>` instead of for its `<line>` alone,
  so an imported chart keeps the notehead, voice, stem, name and shortcut it was written with and re-encodes
  to them. `Instrument.drumLineMap` is unchanged as the lines-only view, readable and writable as before.
- `CreateVoice` / `SplitRest` / `SetNoteHead` / `SetDrumsetEntry` edit commands, with
  `EditIntent.createVoice(staff:measureIndex:voiceIndex:)` / `.splitRest(at:tickOffset:)` /
  `.setNoteHead(at:headType:)` / `.setDrumsetEntry(partIndex:pitch:entry:)` and `EditIntentCodec` wire support
  (indices 25…28) — what drum note entry needs to route a key to its own voice, write at a caret's tick, give a
  note a cross notehead, and repair a kit that never named the drum being written. `.createVoice` and
  `.setDrumsetEntry` both plan to nothing when the score already says what they would write.
- `Score.blank(_:)` + `BlankScoreTemplate`: build an empty score in code — any number of parts, each with
  its own staves, instrument names, GM program, transposition pair and optional drum kit, plus `.normal`
  bracket groups over part ranges (SATB, string quartet). `Part.init(blankPlan:id:measures:)` is the
  per-part half, reusable by a command that appends a part to an existing score.
- `GMPercussion.drumLineMap`: the GM drum pitch → staff-line table, promoted out of the MIDI importer so an
  imported kit and an authored one place the same drum on the same line.
- `InsertMeasure` / `DeleteMeasure`: structural edit commands that insert or remove a full measure column
  (every staff plus the parallel `SystemMeasure`), each other's inverse. Inserting or deleting bar 0
  re-homes the score-start key/time/clef signatures onto the new first bar, mirroring MuseScore, and both
  commands fix up any `Spanner.nextMeasuresOffset` that spans the edit point. `DeleteMeasure` refuses to
  remove a score's last measure (`EditRefusal.Reason.cannotDeleteOnlyMeasure`).
- `EditIntent.insertMeasure(at:)` / `.deleteMeasure(at:)`: the host-facing intents `ScoreEditSession` plans
  into `InsertMeasure` / `DeleteMeasure`, with `EditIntentCodec` wire support (indices 14…15).
- `AddPart` / `RemovePart`: structural edit commands that add or drop a whole part, each other's inverse. A
  new part is built through the same `Part.init(blankPlan:id:measures:)` a blank score uses, and its bars are
  measure rests carrying the score's signature skeleton — the key / time signature each existing bar declares,
  so a mid-score signature change stays consistent across staves. Clefs are not copied; the part declares its
  own. Brackets follow the global staff order in both directions: one whose span crosses the insertion point
  grows by the inserted staff count, and a removal shrinks it or re-anchors it onto the first staff it still
  covers (`Score.filtered(hidingStaves:)`'s pass, now shared). A system element anchored into a removed part
  re-anchors on the score's first staff rather than being dropped, so a tempo survives its instrument, and
  `RemovePart` refuses to remove a score's last part.
- `EditIntent.addPart(plan:at:)`: the host-facing intent `ScoreEditSession` plans into `AddPart`, carrying a
  `BlankScoreTemplate.PartPlan` — the recipe, not a built part, so both images construct the same one — with
  `EditIntentCodec` wire support (index 16).
- `MovePart`: reorders the parts — a removal followed by an insertion of the same `Part` value, so
  `MovePart(from: 0, to: 1)` over `[A, B, C]` gives `[B, A, C]`. Its own inverse in shape
  (`MovePart(from: to, to: from)`), carrying the pre-image of every bracket and system-element anchor so the undo
  is byte-exact. `originalStaff` addresses are re-stamped through the permutation, and each bracket follows its
  anchor staff carrying its declared span — spans are not rewritten, matching MuseScore's `Score::sortStaves`;
  capping a span at the system's end stays a draw-time concern of `LayoutEngine.buildBrackets`.
- `EditIntent.removePart(at:)` / `.movePart(from:to:)`: the host-facing intents `ScoreEditSession` plans into
  `RemovePart` / `MovePart`, with `EditIntentCodec` wire support (indices 17…18). `.movePart(from: n, to: n)`
  resolves to nothing to apply rather than pushing an undo entry that restores the score to itself.
- `EditRefusal.Reason.cannotRemoveLastPart` (`edit.cannotRemoveLastPart`): what `RemovePart` refuses a last-part
  removal with. It used to borrow `.cannotDeleteOnlyMeasure`; a host switching over the reason can now tell the
  two structural minimums apart.
- `ScoreEditSession.partIndexMapping` / `consumePartIndexMapping()` / `isPartMappingIdentity`: where every part
  that existed at the last consume point (or at `init`) is now, `nil` for one that was removed. A host keys
  per-part state — mixer strips, per-staff flags — by index, and add / remove / move renumber underneath it; this
  is the map to migrate that state through. Derived by diffing `Part.id` snapshots, so undo and redo need no
  special handling, and cumulative rather than per-edit, so a host reads it once when it is ready to write.
  Duplicate ids in the baseline (a malformed file) yield the identity mapping rather than a guess.

### Changed

- A `.composite` intent's members are now planned one after another, each against the score the members before it
  left — not all against the score the composite started from. Every planner that reads the score (the cross-bar
  planners, the `.measure` promotion, the full-measure collapse) is asking about the state its own command will
  meet, and a write into a voice an earlier member creates used to ask that question of a voice that was not there
  yet.
- `NotePreviewPolicy` in `SheetMusicAudioCore` now owns those decisions for
  both platforms: which audition supersedes which, how long a drum rings
  against a melodic note, and how long the audio graph has to keep rendering
  after a note-off. `AndroidPlaybackEngine` reaches it over JNI
  (`nativePreviewPolicy*`) and executes the plan it answers with; the MIDI
  messages each engine sends are still its own, because FluidSynth and
  AUMIDISynth genuinely differ there. Android previously held a hand-written
  copy of the Apple engine's state machine, which is how it came to be
  missing both of the behaviours above.
- Android's master-tuning RPN comes from the shared `MasterTuning`
  (`nativeMasterTuningControlChanges`) rather than a Kotlin port of the same
  arithmetic kept in step by golden assertions on each side. Goldens catch a
  change made twice and made differently; they say nothing about a change
  made once.

### Fixed

- Re-anchoring brackets no longer leaves a hole in the bracket gutter. `column` is a horizontal coordinate —
  a bracket's spine sits at `staffOriginX - 0.5 sp - column * sp` and the gutter is sized `maxColumn + 1` — so a
  group bracket left at column 1 after the brace at column 0 went away with its part drew one `sp` further left
  than anything needed and reserved a column nothing occupied. `Score.reanchoredBrackets` now renumbers the
  columns still occupied onto `0 ..< n`, which fixes `RemovePart` (whose result is saved to the file) and
  `filtered(hidingStaves:)` (whose result is only displayed) in one place. The renumbering is global rather than
  per anchor staff, so brackets that share a column keep sharing one.
- Note auditions on Android no longer go missing while notes are entered
  quickly, and no longer click. A new audition now supersedes the one it
  replaces and invalidates its pending end — without which the old note's
  end fired on its own schedule and silenced the new one, audible only when
  the two shared a channel and pitch, so it presented as intermittent. The
  output stream is also held open past the note-off for the note's release,
  which used to be cut off mid-decay on every audition sounded from an idle
  reader. The Apple engine has carried both behaviours for a long time.

## [2.1.0] - 2026-08-29

### Added

- Guitar bends. MuseScore 4 `<GuitarBend>` spanners decode into the note
  model (with `<fret>` / `<string>`), encode back with real endpoint
  `<location>` markers, lay out as angular or slight bend geometry, draw
  in both the Canvas and CALayer renderers, and play: a bend chain sounds
  as one note whose pitch-wheel curve follows the written shape, grace-note
  bends and tied chains included.
- Legacy MuseScore 3 bends. The older `<Bend>` element — a curve of
  `<point>` pairs rather than a spanner — decodes into a `LegacyBend`
  model, lays out and draws through the same renderers, plays through the
  pitch wheel, and is written back into MuseScore 4's writer slot.
- Slurs between chords. Chord-anchored slur spanners decode and encode
  (with computed end markers, and hidden slurs staying hidden), and arc
  through the tie attach pass rather than being dropped.
- `SM_VELOCITY_DIR=… swift run render-previews` writes a note-on velocity
  digest for every score under a directory: count, a fingerprint over
  every `(tick, pitch, velocity)` triple, and min / mean / max. Playback
  work had no before/after gate — a dynamics change can move every note
  in a corpus without moving a pixel, so the PNG diff sees nothing.

### Changed

- Hairpins play the dynamics written along them. A wedge climbs to each
  mark, arriving on the beat it is written on, and carries on from there:
  every level played is either a mark the score states or an interpolation
  between two of them. A mark that contradicts the wedge — a crescendo
  running into a quieter mark — is not climbed to; that stretch stays
  flat and the mark still sounds at its own tick.
- A hairpin with nothing to aim at no longer invents a level. Previously
  a wedge with no bracketing dynamic ramped by ±10; that number is in no
  score, and it compounds — 31 of the 72 hairpin-bearing scores in the
  test corpus carry hairpins and not one dynamic. MuseScore 3.6 leaves
  such a wedge silent (`Hairpin::veloChange` defaults to 0), and both
  MuseScore generations export it flat. Scores that relied on the old
  behavior now need the dynamic written in.
- The level a hairpin reaches holds until the next dynamic, and a second
  wedge starts from it, as in both MuseScore generations. A crescendo is
  no longer undone by its own last note.

### Fixed

- A hairpin's end is measured from the hairpin, not from the bar line.
  MuseScore's `<location>` is relative to the spanner's own tick, so a
  wedge written from beat 4 to the next downbeat carries
  `<measures>1</measures><fractions>-7/8</fractions>`; measuring that
  from the bar line put the end *before* the start and collapsed the ramp
  to a single tick, which played as no crescendo at all. 27 of 667 corpus
  scores change. `OttavaRanges` and the layout's `endAnchor` already
  resolved it correctly — this was the third copy of the rule.
- A tremolo under a hairpin swells across its own strokes. The velocity
  was sampled once at the chord onset, flattening exactly the notes meant
  to carry the swell — a drum roll under a crescendo is the case this is
  written for.
- A crowded hairpin no longer draws backwards. The wedge is built with
  its apex at its start and its mouth at its end, so a span whose ends
  cross comes out mirrored, and a crescendo reads on the page as a
  diminuendo. Wedges now keep MuseScore's one-spatium minimum.
- A closed `FluidSynthDriver` is inert rather than fatal on Android.
- Opening a MuseScore 1 file says so, instead of reporting a MusicXML
  root element that was never going to be there. MuseScore 1 keeps the
  score's children directly under `<museScore>`, so the reader failed on
  a missing `<Score>` and the `.mscz` path then replaced even that with
  the MusicXML fallback's complaint. A `.mscz` whose container yielded a
  `<museScore>` document now reports the MuseScore reader's verdict.
- A slur starting on a rest arcs below without the parity branch, and a
  grace-note slur drop is diagnosed rather than silent.
- `<location>` is written measures-first in every target version. The v4
  writer emitted fractions-first, which MuseScore reads either way but
  no MuseScore-written file spells.
- Dropped `<Bend>` / `<GuitarBend>` properties and unread `<location>`
  fields on a chord-anchored slur are reported as diagnostics rather
  than skipped silently.

### Notes

- `LayoutElement` gains `.guitarBend` and `.legacyBend`, and
  `TextStyleType` gains `.bend`. Both are public non-frozen enums, so a
  host switching over them exhaustively needs a `default` clause. No
  public symbol was removed and no signature changed.
- Known, unchanged in this release: `.mscz` containers written with ZIP
  data descriptors (bit 3) cannot be opened; one corpus score is unstable
  across a second encoder pass (a trailing `<Tempo>` `<location>` moves
  from `1/4` to `5/8`); tremolo stroke counts are a fixed count per
  subtype rather than MuseScore's duration ÷ stroke length.

## [2.0.1] - 2026-08-26

### Fixed

- The Android audio writer is joined before its `AudioTrack` is released.
  `OboeStream.close()` released the track straight after `stop()`, and `stop()`
  only *asked* the writer to end: it spends most of its life inside
  `AudioTrack.write(..., WRITE_BLOCKING)`, a blocking native call rather than a
  suspension point, so `cancel()` could not reach it. Freeing the track under a
  thread still writing to it crashed natively inside
  `BpBinder::onLastStrongRef` — intermittently, and with a backtrace naming
  teardown rather than whatever triggered it. The same window let the writer
  call back into its `Producer` after `close()` returned, while
  `AndroidPlaybackEngine.teardown` was already tearing down the synth and the
  metronome mixer, so one missing join exposed three objects. `pause()` /
  `flush()` now precede the cancel, since they are what actually returns a
  parked write, and the join is bounded so a writer stuck beyond this class's
  reach cannot hang the caller. Reached far more often by a host that
  re-prepares playback per edit than by one that only tears down on leaving.
- A 64th flag anchors back along the stem, so its Y gets its own bound in the
  PDF importer.
- The PDF importer reads 5, 7 and 9 tuplet digits, not only 3 and 6.

## [2.0.0] - 2026-08-25

### Fixed

- `LayoutOptionsWire.showsLyrics` declares its compatible default, so the
  generated Kotlin `data class` gives it one too. 1.15.0 appended the field
  without one, and although the wire stayed readable by hosts that had never
  heard of it, the generated constructor gained a required ninth parameter —
  so every Kotlin host stopped compiling against a release that was supposed
  to be compatible with it. `1` is the value the field's own documentation
  already names as the safe direction (anything but an explicit `0` shows
  lyrics, which is what every release before 1.15.0 did), so a host that
  omits it gets exactly its previous behaviour. Requires swift-wirelet's
  Kotlin emitter to carry declared defaults.

### Added

- A durable playback position on the WebAssembly bridge. `playerSecondsForPosition` and
  `positionAtPlayerSeconds` convert between player seconds and a `{measureIndex, tickInMeasure}`
  musical address, and `PlaybackEngine` now parks its transport on the address rather than on a time.
  Seconds depend on the tempo map and on note durations, so an edit changes what a stored second
  means; an address does not. Android already carried this — `ScoreCursor` crosses its JNI boundary
  in both directions — and the wasm surface lost it when the cursor round trip was folded into a
  single call.
- Rehearsal marks, staff descriptors and measure frames on the WebAssembly bridge, closing the three
  gaps against the Android surface that had no recorded reason to exist. `rehearsalMarkCount` /
  `rehearsalMark` carry each mark's text, measure and player-clock seek target — every mark the score
  has, with `-1` seconds for one whose cursor does not resolve, because a navigation index missing a
  letter is worse than an entry that cannot be seeked to. `staffDescriptorCount` /
  `staffDescriptor` flatten the parts/staves tree the way `mixerStrip` indexes. `measureFrame` takes
  a measure index rather than Android's encoded cursor, since a browser host holds one.
- **A virtualized viewer, with zoom.** The browser example keeps canvases only for the tiles near the
  viewport and drops the rest, so what it rasterizes is bounded by the viewport rather than by the
  score: 80.4 MB of canvas for a 1,757 mm fixture and 151.8 MB for a 149-part score become 18–37 MB
  for both. `planViewportTiles` and `reconcileMounts` are exported for hosts that want the same
  policy. Zoom re-rasterizes at the new scale instead of upscaling a bitmap, and preserves the
  document position under the top of the viewport; `staffSize` remains the separate control that
  re-engraves. Scrolling still does not redraw — the compositor pans the mounted canvases.
- **Editing in the browser.** `Score` gains `beginEditing` / `endEditing`, a typed `applyEdit` over all
  thirteen scalar `EditIntent` cases, `applyEditIntentBytes` for a relayed composite, `undo` / `redo`,
  `editState`, `hitTest` and `caretRect`. An accepted edit publishes back into the same handle, so
  every downstream consumer keeps working across it. `EditReplayScript`'s fourteen steps now replay
  through the browser facade against the same fingerprint chain the Apple host and the Android device
  assert, so "the browser edits what the app does" is pinned rather than assumed.
- **Band culling in the browser renderer.** `splitIntoBands` slices a page's draw program into
  self-contained horizontal bands — a port of Android's `ScoreBands.kt` — and `drawTile` paints a
  tile from only the bands whose ink reaches it. A page too tall for one canvas previously walked
  its whole command list once per tile; on a 1757 mm fixture a 100 mm tile now walks 10% of the
  page. `drawPage` is unchanged for pages that fit a single canvas.
- **Layout options on the WebAssembly bridge.** `computeLayout` takes a `LayoutOptions` struct —
  layout mode, staff size, break handling, multi-measure rests, invisible elements, lyrics,
  transposition, hidden staves and clef overrides — reaching the settings Android's display
  inspector has had. The browser facade fills every field from the vertical default, so a caller
  that passes none gets what it got before.
- **Playback in the browser.** `@jiyimeta/sheet-music-web/playback` plays a score, follows it with
  a cursor, and supports a measure-range loop with its highlight, a metronome, a count-in, a
  playback rate and a mixer (per-strip patch, level and mute). The synth is the host's: Swift
  renders the score and metronome SMFs and answers positional questions, and the default engine is
  spessasynth_lib, declared as an optional peer dependency so a viewer never downloads one. A
  different synth can be substituted by implementing `SynthHost`.
- `mixerStripCount` / `mixerStrip` on the WebAssembly bridge, and `Score.mixerStrips()` on the
  browser facade. `PlaybackEngine` asserts each strip's patch and level at load and after every
  transport move — the sequence carries neither, by design, so that a backward seek cannot replay
  them over a live override.
- Click-to-seek, and a count-in from anywhere rather than only a downbeat. `playerSecondsAtPoint`
  resolves a point in document millimetres to the nearest playable element (`nearestEngineCursor`,
  as on Android) and folds the cursor round trip into one call; `renderCountInMetronomeMidi` and
  `countInSeconds` now take a position on the player's clock, which is what lets `CountInBeats`
  schedule the partial lead-in a mid-bar start needs.
- Solo, master tuning and a replaceable metronome click on the browser mixer.
  `setStripSoloed` silences everything not soloed while remembering each strip's own mute
  underneath; `setMasterTuning` sends the MIDI master-tuning RPN built by
  `SheetMusicAudioCore.MasterTuning`, so an A4 calibration means the same thing here as on iOS and
  Android; `setMetronomeClickSoundFont` layers a bank from `buildClickSoundFont` ahead of the
  score's, on the metronome synth only.
- **Audio export in the browser.** `PlaybackEngine.exportWav()` renders the score — or a measure
  range — to 16-bit PCM offline and faster than real time, carrying the mixer as it stands. The
  mixer travels as a snapshot of the live synth rather than being re-applied, so the file cannot
  drift from what is being heard. `encodeWav` is exported separately, and `SynthHost.renderOffline`
  is the optional seam a custom synth implements — the counterpart of Apple's
  `SynthBackend.makeOfflineInstance`. WAV only for now: M4A and MP3 need WebCodecs or
  `MediaRecorder`.
- `gmInstrumentNames` / `gmInstrumentFamilies` on the WebAssembly bridge, and
  `SheetMusic.gmInstruments()` on the browser facade: the 128 General MIDI patches with their
  families, for a mixer's patch picker. Read out of `SheetMusicAudioCore.GMInstrument`, the same
  table the iOS and Android mixers show — Android loads it over JNI for the same reason.
- Eleven `@JS` entry points on the WebAssembly bridge behind that — `renderMidi`,
  `renderMetronomeMidi`, `renderCountInMetronomeMidi`, `countInSeconds`, `playbackSummary`,
  `metronomeBeats`, `cursorRectAtPlayerSeconds`, `playerSecondsForMeasure`,
  `measureIndexAtPlayerSeconds`, `loopPlayerSeconds`, `loopHighlightRects` — plus
  `buildClickSoundFont`, which the Android bridge has had since the metronome landed.
- `SheetMusicBridgeCore.PlaybackClock`: the projection between a browser sequencer's seconds clock
  and the notated score. Android round-trips through unrolled ticks because FluidSynth reports one;
  a Web Audio sequencer reports seconds, and `UnrolledTimeMap` already speaks them on both sides.
- `SheetMusicLoader`, a small static product holding the one decision about
  which parser a score payload belongs to. `ScoreLoader.sniff` /
  `loadScore(bytes:sourceFilename:)` / `loadScore(contentsOf:)` are the logic
  `ScoreBridge` used to own privately; `ScoreBridge` now delegates and keeps its
  API, and `SheetMusic` gains matching `loadScore(bytes:)` /
  `loadScore(contentsOf:)` overloads. It exists because a consumer that parses
  score files in its own image could not reach `ScoreBridge` at all — it lives in
  `SheetMusicBridgeCore`, which is not exported, and the one product that carries
  it is `.dynamic`, while a `Score` cannot cross between two `SheetMusicCore`
  copies. So such a consumer wrote the format table out again, and the copy fell
  behind: Folino's Android edit session read every stored score as a MuseScore
  container, and silently refused to open over the four other formats its own
  importer accepts. A static target compiles into each image, which is what lets
  one declaration serve them all. `sourceFilename` carries the MIDI title
  fallback that a byte-level entry point would otherwise drop.
- Kotlin codecs for the two editing-geometry payloads, `SelectionTint` and
  `EditCaretFrame`. `nativeEncodeDrawProgram` takes the first and
  `nativeEditingCaretFrame` answers with the second, but both live in
  `SheetMusicEditWire/Geometry` while the Android codegen only ever scanned
  `SheetMusicEditWire/Path` — so a Kotlin host could call either entry point and
  had no way to build or read its payload. Hand-writing one would have put a
  second spelling of a frozen schema in a second language, which is the thing a
  single shared wire product exists to prevent. The two types move into their own
  directory (a `schemaPaths` entry must resolve to exactly one directory, and the
  edit-*intent* vocabulary in the neighbouring `Intent/` must stay unemitted —
  Kotlin never builds an intent) and a new `editGeometry` source set emits them,
  models included. Byte agreement with the Swift codecs is pinned by
  `editCaretFrame-v1.bin` / `selectionTint-v1.bin` in the existing cross-language
  golden set.

### Changed

- **Breaking.** A tapped `.tuplet` now crosses `Score.engineCursorForFilteredTap` and
  `translateCursorForHiddenStaves` re-addressed like `.note` and `.rest`, instead of passing through
  in the rendered document's numbering. With a hidden staff ahead of a tuplet's own staff in the same
  part, a hit-test result fed into an edit intent named the wrong staff. Hosts holding a tuplet id
  across a visibility change now hold the full-score address; the `.tuplet` special-cases in the
  Android geometry bridge are gone with the mixed contract that forced them.
- `LayoutDocument.editingCaretRect` resolves a caret for a selected tuplet, anchored to the column of
  the bracket's first member. It previously returned nil, because it goes through `cursorFrame` and a
  playback head never sits on a bracket — correct for a playback head, wrong for an editing caret.
- `releaseScore` on the WebAssembly bridge also ends any open edit session, so a session cannot
  outlive its handle.
- **Breaking.** `computeLayout` on the WebAssembly bridge takes a `LayoutOptions` argument. There is
  no options-less overload: two entry points into the same engraver drift, and the browser facade
  supplies the defaults instead.
- **Breaking.** The WebAssembly bridge's byte-blob faces take and return `Uint8Array` rather than
  `number[]`. BridgeJS lowered a `[UInt8]` parameter one wasm import call per byte and lifted a
  `[UInt8]` return into a boxed JavaScript array; `loadScore` on a 1 MB score went from 41.8 ms to
  16.6 ms. The `[Double]` faces are unchanged — their payloads are small and cross once per user
  action.
- `pageBreaks` on the WebAssembly bridge derives its break policy from the options the document was
  laid out with, as Android does, instead of always honouring layout breaks. Previously unobservable
  because options could not be set; now it would answer with boundaries the document does not have.
- **Breaking.** `SheetMusicError.malformedScore` and
  `SheetMusicError.corruptedContainer` now carry a structured `ScoreFault`
  instead of a free-text reason, and `SheetMusicError.invalidEdit` now carries
  an `EditRefusal` with a typed refusal `reason`. Hosts should switch over the
  structured payloads and use their stable codes for presentation instead of
  matching English strings.
- `AudioMidiBridge` and `LoopHighlightTickResolver` moved from `SheetMusicAndroidJNI` to
  `SheetMusicBridgeCore`, so Android and WebAssembly share one implementation. The `native*` entry
  points stayed behind — jextract only makes a JNI symbol where the declaration physically sits.
  No behaviour change on Android.

### Fixed

- A layout computed while an edit lands is no longer cached against the edited
  handle. `nativeComputeLayout` reads the score at its start and files the
  document at its end without the edit lock, so an intent applied in between left
  a layout of the *old* score cached against a handle whose score was new —
  invisible to the fingerprint gate, which compares scores rather than layouts.
  `LayoutDocumentCache` now carries a per-handle generation: the compute stamps
  it before reading, `nativeApplyEditIntent` / undo / redo advance it through
  `invalidate`, and a store whose stamp has been superseded is refused, leaving
  the cache empty rather than stale. Empty is the right answer — the edit has
  already requested the recompute that repopulates it, and in the meantime
  `nativeEditingHitTest` returns nothing instead of naming an element the user
  did not tap, which since 1.11.0 would have become the target of the next edit.


## [1.15.0] - 2026-08-17

### Added

- `Score.fermataHolds()` — every fermata resolved to the chord it holds, merged across staves. It
  is now the single derivation of that anchoring: `MidiRenderer`'s tempo bookends and the
  notated-time API both read it, so the SMF's idea of a hold and the score's cannot drift apart.
- `MidiRenderer.swingOnsetShifts(score:)` — how far swing pushes each sounding chord's onset, for
  callers that need the audible attack without the renderer.

### Fixed

- `notatedDurationSeconds`, `seconds(at:)` and `cursor(atSeconds:)` count fermata holds. They summed
  each bar's tick length at its governing tempo and stopped there, so a score with fermatas reported
  as shorter than it plays and every elapsed / total readout drawn from them ran short by the sum of
  every hold.
- `PlaybackTimeline.frame(atTime:)` — the cursor's own lookup — follows the AUDIBLE onset, so the
  playhead steps onto a swung eighth when it sounds rather than up to a tenth of a beat early. The
  new `Frame.soundedTimeSeconds` carries it; `timeSeconds`, `frame(atTick:)`, `seconds(atTick:)` and
  `totalSeconds` are unchanged, so nothing that addresses the score by position moves.

### Added

- `sheet-music-compose-android` is published. Its publication block has been
  complete since the module landed, but every release so far ran only the two
  other publish tasks, so the module existed at no released coordinate and a
  consumer that wanted the score canvas or the playback-cursor overlay could not
  resolve it at all. **All three Android coordinates must now be pinned to the
  same version.** `DrawProgramReader` validates the draw-program version the
  native library produces, so a mismatched pair throws at the first strip drawn
  — on a device, in a feature nothing would connect back to a version line. The
  module's `proguard-consumer.pro` now records *why* it contributes no consumer
  keep rules, its keep-rule story being consumer-facing for the first time: it
  is ordinary Kotlin and Compose with no reflective entry point, no JNI
  registration and nothing looked up by name, and the rules that do matter
  belong to `sheet-music-android`, which owns the JNI boundary, and to the app.

- `ScoreViewOptions.lyricsVisible` (default `true`), with `showsLyrics` appended
  to `LayoutOptionsWire` as a ninth field for the Android bridge. The engraver's
  only lyric gate was MuseScore's per-element `visible` flag, which is the
  score's own authoring state rather than a display choice, so a host offering a
  "show lyrics" switch had nowhere to put it. Hiding removes the whole lyric row
  — the syllables, the hyphens between them, the melisma rule that follows a
  held syllable, and the continuation segments an earlier measure's melisma
  pushes into later ones — and nothing is routed to the invisible container
  either, so `showsInvisibleElements` cannot bring it back. The engraved
  document is therefore genuinely shorter, which is the point: a host fitting a
  fixed-height notation strip to the engraved height gets a different number,
  where a gate that suppressed the glyphs but kept their vertical slot would
  change nothing on screen. On the wire, anything other than an explicit `0`
  shows lyrics, so a host that has not been updated keeps the behaviour every
  earlier release had.

- `groupRawValue` on the staff-params wire (tag 13), carrying `Staff.group`. The
  only percussion signal the wire had was `isDrums`, derived from the part's
  `instrument.useDrumset` — but a pitched-percussion staff (timpani,
  glockenspiel) has `useDrumset == false` while its `<StaffType group="…">`
  still reads "percussion", so an Android host keying a drum-kit UI on `isDrums`
  alone over-offered exactly the staves Apple hides. Appending is safe for an
  **older** consumer meeting a **newer** payload — it skips the tag — and not
  the other way round: the generated decoder throws when a declared tag is
  absent, so a build carrying the new decoder must not meet a native library
  older than the field. The AAR and the `.so` ship in one artifact, so the only
  way to produce that is a partial version pin across the three coordinates.

- `nativeSecondsAtTick(scoreHandle, unrolledTick)`, bridging
  `PlaybackTimeline.seconds(atTick:)` — public and Android-compatible for
  several releases with no JNI symbol. The only position an Android host could
  read was `nativeFrameAtTick`, whose `timeSeconds` snaps to a frame onset, and
  interpolating two polled frames cannot recover the value in between because
  those times are themselves quantized: the result steps once per note however
  often it is sampled. The tick is in the same unrolled coordinates the
  FluidSynth player reports, fractional ticks included. An unknown handle
  returns `-1` rather than `0`, since `0` is a real position.

- `AndroidPlaybackEngine.audioClockPosition()`, returning the transport's tick
  together with `AudioTrack.getTimestamp()`'s frame position and the
  `System.nanoTime()` instant that frame was presented, so a host can
  extrapolate a playhead from the audio clock. `currentTimeSeconds` and
  `currentCursor` are written from a 33 ms poll, so their timestamp is when the
  poll observed the transport rather than when the audio was heard, and anything
  smoothing between polls inherited the poll's jitter. A read rather than a
  flow, on purpose — publishing it would put it back on the poll's cadence and
  lose the only thing it adds. Nullable, because `getTimestamp` is best-effort
  by contract (it reports nothing before enough audio has been written, and
  nothing at all on routes that carry no timestamp), so a host can tell "no
  better information" from "position zero". Purely additive: neither existing
  flow changes, and a host that never calls it behaves exactly as before.

### Changed

- The whole-score transpose clamp widens from ±7 to ±12 semitones. A diminished
  fifth either way was too narrow for what the feature exists for — moving a
  song out of its written key for a singer routinely needs an octave — and the
  MIDI coarse-tuning RPN carries ±64 semitones, so the old bound bought nothing.
  The clamp lives in three places and they move together: the Apple engine's
  `setTranspose`, `AndroidPlaybackEngine.setTranspose`, and the notation half in
  `LayoutOptionsWire.transposeDelta`. Widening only the audio side would leave a
  score sounding transposed past the narrower bound while still reading in the
  written key, which is worse than either limit alone. The doc comments that
  spelled out the old range — including the one on the wire field, which is
  mirrored into the generated Java — move with it.

### Fixed

- **Android:** the playback transport no longer confuses the notated score
  clock with the unrolled render it actually plays. `AndroidPlaybackEngine`
  reads notated ticks out of `frameForCursor`, `itemEndTick` and the timeline
  summary's `totalTicks`, but everything it hands the FluidSynth player
  (`seekTick`) or reads back from it (`currentTick`) is in the repeat- and
  jump-expanded coordinates of the rendered SMF — and the two were used
  interchangeably. The read direction was already translated (`frameAtTick`
  maps the player's tick back through the unroll); the write direction was not.
  On a score with a repeat this made A-B looping unusable rather than
  inaccurate: an A-B region placed *after* a repeat had its end compared against
  a player position that was already past it, so the wrap fired the instant the
  repeat finished — before a note of the selected region had sounded — and then
  seeked to the notated start tick, which in transport coordinates lands inside
  the repeat. The result cycled two bars the user had not selected and never
  reached the ones they had. `setLoopFullScore` truncated the same way, and the
  same misprojection sent `seek(ScoreCursor)`, `seek(toTimeSeconds)` and `skip`
  to the wrong measure once a repeat had been passed, while `skip` additionally
  fed a notated estimate to `frameAtTick`, which takes unrolled ticks. A score
  without a repeat plan is unaffected — the two clocks are the same map there,
  which is why this survived the Apple-side fix and every existing loop test.
  `loopRange` is unchanged and still notated: it is a region of the *score*, so
  that is what a host persists and maps back through its own measure table. The
  engine now caches the region's projection onto the transport alongside it,
  deriving the end as `start + notated span` rather than projecting the end tick
  separately, so a loop over a repeated bar covers that bar's own pass instead
  of swallowing the repeat's second take. The projection itself is
  `PlaybackUnroll.firstUnrolledTick(forNotated:)` — the rule the Apple engine
  already schedules by, now hoisted out of `PlaybackEngine` so both platforms
  share one implementation — reached through the new
  `nativeUnrolledTickForNotated` JNI entry point. `JniBridge` gains a matching
  member with an identity default, so a bridge predating the entry point keeps
  today's behaviour.

- **Android:** an offline audio export now reproduces the live engine's
  transpose and A4 calibration. Transposed playback is a tuning shift on the
  melodic channels rather than a re-render, so the SMF the exporter loads holds
  the *authored* pitches — and `ExportEngineSnapshot` carried the mixer, the
  metronome and the rate but no pitch state at all, while the exporter builds
  its own synth, which starts at concert pitch. A score transposed on screen
  therefore exported in its original key, and an A4 calibration was dropped the
  same way: silently, on every device, with the file itself the only evidence.
  The snapshot gains `masterTuningCents` and `transposeSemitones`, populated
  from the live engine where the mixer is captured, and `AudioExporter` applies
  them through the same MIDI Master Tuning RPN the live engine uses — melodic
  channels take calibration + transpose at 100 cents per semitone, percussion
  the calibration alone, so a transposed score's kit stays where it was written.
  That split is the one Apple's `PlaybackEngine+Export` already makes. Zero is
  skipped rather than sent as a no-op RPN, mirroring the live engine's guard at
  prepare, so an untuned export emits exactly the sequence it emitted before.

- **Android:** a Standard MIDI File can be imported. `MidiImporter` has always
  existed and Apple hosts call it directly, but the Android score bridge sniffed
  ZIP, `<museScore` and `<score-partwise>`/`<score-timewise>` only, so a `.mid`
  fell through to `loadScore`'s `.unknown` case and threw — which a host
  surfaces as a failure to load the score. The `MThd` header chunk is now one of
  four recognized magics and routes to `MidiImporter.parse`. This closes a
  parity gap rather than fixing a regression: `.mid` import has never worked
  through the Android bridge in any release. It adds no dependency and no native
  size — `SheetMusicAndroidJNI` already depends on `SheetMusicMIDI` for MIDI
  rendering — and the JNI signature is unchanged, so a host needs nothing beyond
  accepting the extension at its file picker. The importer's `sourceFilename`
  hint stays `nil`; the host titles the score from the picker's display name.

- `nativeCursorFrame` and `nativeLoopHighlightRects` no longer describe payloads
  that have not existed for several releases, in the direction that costs a
  consumer the most: both KDocs named a byte layout precise enough to write a
  reader from — a `u16` version word followed by microsecond `i64`s — and a
  reader written from either decodes garbage. `nativeLoopHighlightRects` had
  three mutually inconsistent accounts in circulation. The wire is wirelet TLV,
  and both now name the generated codec to decode with (`DecodedFrameCodec` and
  `RectCodec` respectively). `nativeMeasureFrame` refers to `nativeCursorFrame`
  for its format, so it is corrected with it. No signature and no wire change.

- `SheetMusicEngine.version` names this release. It still read `1.13.1` at tag
  `1.14.0` — that release commit changed only a CHANGELOG heading. Nothing was
  broken by it, since both images derive their stamp from the same constant and
  so agreed with each other, but the constant feeds the Android version-skew
  gate through `nativeEngineVersionStamp`, and a stamp that names the wrong
  release is exactly what a skew gate cannot afford.

- A `<MeasureRepeat>` bar now occupies its bar on `PlaybackTimeline`'s measure
  spine. The spine counted chords and breath pauses only, while
  `MidiRenderer.measureTicks` counts the marker's own duration, so every measure
  after a `𝄎` started a full bar early on the cursor's timeline and the playhead
  ran a measure ahead of the audio for the rest of the piece. `totalTicks` was
  short by a bar for a score ending on one, too.

- An A-B loop is now projected onto the transport's own coordinates before it is
  compared against or seeked with. `LoopRange` is a region of the score, so it is
  stored (and handed back to the host) in notated ticks — but the transport plays
  `MidiRenderer.render`'s UNROLLED sequence, where the same bar sits at one
  position per pass and generally at none of its notated ticks. On a score with a
  repeat, a region after it therefore wrapped a measure-play early and then
  replayed from wherever the sequence happened to be that many notated seconds
  in, i.e. a different passage than the one the host had highlighted. The new
  projection resolves the region's first occurrence and carries the span across,
  so a loop over a repeated bar covers that bar's own pass rather than swallowing
  the repeat's second take.

  The same confusion ran through every other transport move — `seek(to:)`,
  `play(from:)`, the count-in's base position and its metronome offset — which
  all handed a notated tick straight to the sequencer. `SynthBackend` gains
  `setUnrolledTimeMap(_:)` (default no-op, so existing conformers are unaffected)
  and `SwiftySynthBackend` runs both `seek(toTick:)` and `currentTick` through it,
  which is what lets the engine keep speaking notated ticks throughout.

- **Apple example apps:** exporting while a transposition was active wrote the
  file in the *authored* key. Every export entry point handed the raw loaded
  score to the serializer, so `Score.transposed(bySemitones:)` only ever reached
  the on-screen engraving — PDF, MSCX (MS4 / MS3), MSCZ and MIDI all silently
  reverted. The macOS app now serializes the transposed score for the file
  exports and the full display transform for PDF (a PDF is a rendering, so it
  matches the view, hidden staves and all; a saved `.mscx` / `.mscz` keeps the
  staves the source file marked `<show>0</show>` rather than dropping music on
  save). The iOS app's PDF export takes the same transform. Audio export is
  deliberately unchanged — the offline render reproduces transposition as a
  tuning shift from the engine snapshot, so transposing the score there too
  would double it.

  The library itself was never affected; `TransposedScoreExportTests` now pins
  that (transpose → encode → reparse keeps the keys and pitches for MSCX, MSCZ
  and MIDI) so a future regression is unambiguously attributable.

- A fermata is now one score-global tempo fact rather than a per-staff one, which
  fixes two bugs at once on any score that has both a fermata and a tempo marking.

  `render(score:)` realises a fermata's hold as a pair of tempo bookends around
  the held chord, and it used to build that pair separately for every staff,
  against the tempo markings `filterSystemElements` routes to *that* staff. A
  system-level `<Tempo>` goes to the canonical staff alone, so every other staff
  computed its hold against the 120 BPM default and emitted a CLOSE event
  restoring 120 BPM. Tempo metas are score-global once a sequencer merges the
  tracks, so that bogus restore outranked the real marking — a score marked
  ♩=79 after a fermata played the rest of the piece at 120 BPM. The bookends are
  now computed once, from the union of every staff's fermatas against the whole
  of `systemMeasures`, and emitted into the first track only.

- `PlaybackTimeline` folds the same fermata bookends into its own tempo map, via
  the new `MidiRenderer.fermataTempoBookends(score:)`. A fermata carries no
  notated duration, so a timeline built from `<Tempo>` markings alone never held
  — leaving the playback cursor running ahead of the audio by the hold's extra
  time, permanently, from the first fermata onward, and taking every elapsed-time
  read and A-B loop boundary with it.

## [1.14.0] - 2026-08-14

### Added

- `PlaybackEngine.AudioSessionPolicy`, a new `init` parameter that decides when
  the engine claims the process-wide `AVAudioSession`. `prepare(score:)` used to
  unconditionally take an exclusive `.playback` session, so a host that prepares
  a score when a screen merely *opens* interrupted whatever the user had playing
  in another app long before they asked for any sound — and a note-tap preview,
  which rides the session `prepare` left active, inherited that.

  - `.exclusiveOnPrepare` (default) is the previous behavior, unchanged.
  - `.mixUntilPlay` prepares with `.mixWithOthers` — other apps keep playing and
    `playPreview` mixes over them — and drops it on the first `play(...)`, so the
    interruption lands on the user's press of play. A re-prepare after that (a
    SoundFont hot-swap) does not demote the session back to mixing; `teardown()`
    resets the claim.
  - `.hostManaged` has the engine never touch `AVAudioSession`, for a host with
    its own session requirements (a tuner holding `.playAndRecord` for live pitch
    tracking) that would otherwise undo the engine's category write after every
    `prepare`.

  The 48 kHz preferred-rate pin that un-sticks a wedged system I/O rate now runs
  on the `.mixUntilPlay` escalation too, not only at prepare: while mixing, the
  app that already owns the route decides the rate, so going exclusive is the
  first moment the request can be granted.

### Fixed

- Key signatures are now placed against the clef in force, so an F-clef staff's
  accidentals sit a line lower than a G-clef staff's instead of on the treble
  positions. MuseScore keeps one 14-entry line table per clef
  (`ClefInfo::lines`, `engraving/dom/clef.cpp:50-83` — the first seven for
  sharps, the last seven for flats) and `TLayout::layoutKeySig` scans back for
  the clef segment at the key signature's own tick before placing a single
  glyph. This project had one hard-coded treble table, and
  `LayoutElement.keySignature` carried no clef for a renderer to consult, so
  every clef drew the treble cluster; a bass staff's E♭ major read a third too
  high. The tables are transcribed rather than derived because two of them are
  not the treble table shifted uniformly: the tenor (C4) and soprano (C1) rows
  raise individual accidentals by an octave to keep the cluster off ledger
  lines, so tenor F♯ sits *below* C♯. The three renderers (SwiftUI, CALayer,
  and the Android draw-command bridge) now all resolve their steps through
  `KeySignatureSteps` — the CALayer path had grown its own third copy of the
  treble table.
- Chord symbols imported from MuseScore no longer read a perfect fourth too
  high, and no longer lose their slash bass. Two independent defects on the
  same path:
  - The TPC → letter table was anchored one fifth away. `Tpc` starts at
    `TPC_F_BBB = -8` (`engraving/dom/pitchspelling.h:40-51`), putting the
    naturals at `F = 13, C = 14, …` — the origin `SheetMusicCore.PitchSpelling`
    and `PitchStaffPosition` already document — while `HarmonyRendering`
    assumed `F = 14`. Every root came out a fifth flatward: an imported `Fm7`
    rendered `B♭m7`, `E♭M7` rendered `A♭M7`. Confirmed against MuseScore 4.7.4
    itself, which writes `<root>13</root>` for an F root.
  - MuseScore 4.6 renamed the slash-bass tag from `<base>` to `<bass>` (and
    `<baseCase>` to `<bassCase>`) — compare `rw/read460/tread.cpp:2957-2986`
    with `rw/read410/tread.cpp:2991`. The decoder read only the historical
    spelling, so `Fm7/B♭` from a current MuseScore imported as `Fm7`. Both
    spellings are accepted now.
- MuseScore-v4 export no longer loses every chord symbol. We declare
  `version="4.60"`, so MuseScore reads the file with read460 — which does not
  recognize `<name>` / `<root>` / `<base>` as direct children of `<Harmony>`
  and drops them, leaving a `Harmony` with no `HarmonyInfo`, which
  `TWrite::write` then skips entirely. The v4 encoder now emits the
  `<harmonyInfo>` wrapper and the `<bass>` / `<bassCase>` spellings; the v3
  target keeps the flat layout its readers expect. Measured with MuseScore
  4.7.4: 0 of 4 chord symbols survived the round trip before, 4 of 4 after.
- Transposing a score now moves its chord symbols with the notes.
  `Score.transposed(bySemitones:)` shifted key signatures and chords but let
  `.harmony` fall through untouched, so a transposed lead sheet's symbols named
  the original key while the staff under them named the new one.
  `Harmony.rootTpc` / `bassTpc` now shift by the same fifths delta the notes
  use, preserving each root's degree in the key; `Harmony.name` is only the
  quality suffix and a text-only symbol (no root TPC) passes through unchanged.
- Grace notes now sit where MuseScore puts them, in both directions. MuseScore
  stores every grace of a chord — before *and* after type — in one vector and
  writes the whole vector **ahead of** the parent chord's own `<Chord>`
  (`TWrite::write(const Chord*, …)` iterating `Chord::graceNotes()`); its
  reader mirrors that, buffering every consecutive grace-type `<Chord>` and
  attaching the run to the **next** normal chord, splitting it by grace-type
  tag rather than by file position (`MeasureRead::readVoice`). This project
  did neither: the encoder wrote after-graces *behind* their owner and the
  decoder attached them by walking *backwards* to the most recent chord. The
  two were exact mirrors of each other, so this library's own round trip was
  byte-clean and no existing test could see any of it, while both directions
  of real MuseScore interop were wrong — an after-grace written on chord *N*
  was read by MuseScore as belonging to chord *N+1* (or dropped when no chord
  followed in the bar), and an after-grace in a genuine MuseScore file was
  read here as belonging to chord *N-1* (or dropped when its owner opened the
  bar). Settled against upstream fixtures rather than inferred:
  `midirenderer_data/grace_after.mscx` writes a `<grace8after/>` ahead of the
  very first chord of its measure, a position no "after-graces follow their
  owner" reading can explain.

  The split back out of that single run is asymmetric — `graceNotesBefore()`
  filters it forward, `graceNotesAfter()` filters it **in reverse** — so a
  multi-note Nachschlag was also being read (and played) back-to-front.
  Pinned against upstream's own playback expectation for
  `single_note_multi_appoggiatura_post`, whose file order is `<grace32after/>`
  A4 then `<grace16after/>` G4 but whose sounding order is F4 → G4 → A4.
  `Chord.graceNotesAfter` holds the sounding order, so it is reversed on the
  way in and out. Both fixtures are now in the test suite, which is the only
  kind of evidence that can answer these questions — this project's own
  parse → encode → parse round trip is blind to all of them by construction.

- A grace tie now names the right chord in the direction that leaves the
  parent. A grace shares its parent chord's tick, so "zero delta, same
  measure" is right only for the tie direction that stays inside the parent;
  sounding order fixes which that is. A before-grace sounds ahead of its
  parent, so its `tieBack` can only come from the *previous* main chord; an
  after-grace sounds past its parent, so its `tieForward` reaches the *next*
  one. Both were previously written as the zero-delta location, naming the
  parent — a partner MuseScore then fails to match, dropping the tie on
  reload. Where no such neighbour chord exists, no `<location>` is written at
  all rather than a confident guess, which could additionally mis-connect the
  tie to whatever note happens to sit at the named position.

- A tied Nachschlag — a main note tying forward into one of its own
  `graceNotesAfter` — now carries `<next><location><grace>N</grace></location>`,
  the mirror of the tied-acciaccatura fix shipped in 1.13.1. It was
  deliberately left out then: an after-grace was written behind its owner, so
  a computed ordinal would have named a grace of the wrong chord. The ordinal
  itself is now derived from the combined before + after file run rather than
  from the position within `graceNotesBefore` alone, which is what
  `Location::graceIndex` actually means.

- Ties involving a **multi-note** chord survive a reload — grace ties and
  ordinary chord-to-chord ties alike. MuseScore's endpoint match compares full
  `Location` equality including `m_note`, and no tie this project wrote emitted
  `<notes>`, so the comparison was always `0 − 0`. That is correct only when
  both tied notes are alone in their chords (or rank the same in both); any
  other pairing — a note that ranks second in one chord and is alone in the
  other, say — was silently dropped by MuseScore on reload. Both sides of both
  tie kinds now emit the delta. The index is the note's rank **by pitch**
  within its chord (`Chord::notes()` is kept pitch-sorted by `Chord::add`), not
  its position among the `<Note>` elements, which this project's `ChordNotes`
  does not sort. A tie leaving the last chord of a measure needs the next
  measure's first chord to measure against, which the measure-at-a-time encoder
  cannot see on its own; `Staff.encodeTopLevel` now supplies that one-measure
  look-ahead.

  Known gap: a tie between a grace of one chord and a note of the
  *neighbouring* chord — a Nachschlag tied into the next note — is written
  correctly on the grace's own side but not on the other, whose `<location>`
  would need `<grace>` naming an ordinal in a chord it has no view of. Such a
  tie is still dropped on reload, as it was before.

- The count-in works again on the SwiftySynth backend — the path every live
  playback takes — where it had two bugs a host reported together: it never
  counted at all while a loop was active, and when it did count it clicked
  with the score SoundFont's GM wood block instead of the host's click
  samples. "Repeat whole score" pushes a whole-score loop into the engine, so
  for anyone practising with repeat on, the count-in simply did nothing.

  Both came from the same decision. The backend path built its count-in by
  shifting the SCORE SMF behind a click track baked into it. That click
  therefore played on the score synth — which loads the score's SoundFont; the
  metronome synth is the one holding `metronomeSoundfontURL` — and it left
  every score-tick read (seek, loop wrap, end detection) speaking a shifted
  coordinate space, which is why a loop had to suppress the count-in rather
  than compose with it.

  The count now runs the way the Android engine already ran it: the score's
  SMF is the ordinary un-shifted build, `plan.beats` fill `[0, preRollTicks)`
  ahead of the body on the METRONOME transport, and the backend holds the
  score transport for the pre-roll (`SynthBackend.play(afterCountInSeconds:)`)
  while that transport counts. The hold is counted in frames on the render
  thread, so the downbeat lands where the count says it does rather than on
  whichever buffer noticed a deadline had passed, and the pre-roll is forced
  audible through the mute flag — counting in is an explicit request, not the
  metronome toggle.

  `SynthBackend` gains `play(afterCountInSeconds:)` (default: plain `play()`)
  and `loadMetronomeSequence(_:offsetSeconds:)`, the offset being how far
  ahead of the score transport a count-in sequence runs. The AUMIDISynth path
  (offline export) is unchanged — it routes its pre-roll track to the
  metronome AU and was always correct.
- An `AVAudioSession` interruption no longer leaves `PlaybackEngine.state`
  claiming `.playing`. When another app started non-mixing playback — opening
  Music while a score played in the background — iOS deactivated this app's
  session and the `AVAudioEngine` stopped rendering, but nothing reached the
  transport: the sequencer / backend was still nominally started, so a host's
  play button kept showing "pause" (and its Now Playing entry kept claiming to
  be playing) for audio that had already gone silent. The engine now observes
  `AVAudioSession.interruptionNotification` and pauses on `.began`, for every
  `AudioSessionPolicy`. `.ended` is left to the host: whether to resume — and
  whether resuming is even wanted while the interrupter is still playing — is an
  app-level decision, so a host already driving resume from its own session
  observation is unaffected.

  Relatedly, under `.mixUntilPlay` an audition now always sounds on a mixing
  session — `playPreview` / `previewNoteOn` put the category back and hand the
  exclusive claim in, unless they are overlaid on live playback. Previously the
  exclusive category a `play(...)` escalated to stayed in place for the rest of
  the engine's life, and the engine re-activates the session implicitly whenever
  it starts its `AVAudioEngine` to sound a note — so once a score had been
  played, a single tap-audition cut off whatever else was playing. That happens
  with no interruption to react to: iOS does not interrupt an app that is not
  making a sound, so a paused engine holding an exclusive category is never told
  that another app has taken over. Only an explicit `play(...)` takes the route
  back.

## [1.13.1] - 2026-08-13

### Fixed

- Scores with grace notes now survive a save. The MSCX encoder writes grace
  notes back out — `Chord.graceNotesBefore` / `graceNotesAfter` were decoded
  but never encoded — `rg -i grace Sources/SheetMusicMSCX/Encoders/` returned
  nothing — so a parse → encode → parse round trip silently dropped every
  acciaccatura / appoggiatura / grace4-32(after) in a score. Grace chords are
  now emitted as their own `<Chord>` siblings (immediately before the parent
  for the "before" types, immediately after for the "after" types), carrying
  their own un-scaled duration — they never consume tuplet or voice-cursor
  time, matching the decoder.

  Also: `Voice.encodeChord`'s tuplet-unscaling rebuilt `Chord` from an
  explicit field list, with a comment warning that new fields must be
  propagated there by hand or silently dropped on encode — that rebuild is
  itself what dropped the grace fields. Replaced with a copy-and-mutate
  (`var unscaledChord = chord; unscaledChord.duration = …`), which forwards
  every field by construction and closes this class of bug for any future
  `Chord` field.

  A follow-up review flagged that a grace note tied forward into its main
  note — the single most common grace-tie figure — encoded the tie's
  `<Spanner type="Tie"><next>` with no `<location>` child at all. Checked
  against MuseScore Studio's own source rather than assumed: a grace chord
  shares its parent chord's tick, so this is a zero-delta, same-measure tie,
  and MuseScore's writer represents that as a *present but empty*
  `<location/>` (every field equals its default and is elided) — not as an
  absent `<location>`. The distinction matters on reload: MuseScore Studio's
  reader treats an absent `<location>` as "position unknown" and silently
  drops the tie, so the previous output would have lost the tie the moment a
  real user reopened the file in MuseScore Studio, even though this
  library's own round trip couldn't see the problem (its decoder only checks
  for `<next>` / `<prev>`, not their contents). Fixed the grace side by
  giving the grace encoder the same zero-delta `TieLocation` the ordinary
  same-measure tie path already knows how to write, in both tie directions.

  A second review pass caught that a tie reconnects on reload only when
  *both* endpoint records match — the grace side alone was not enough. The
  main note's side of the same tie was still written by the ordinary
  chord-to-chord path, which computes its location from the *previous real
  chord*'s duration: the wrong partner entirely when that tie is actually to
  one of the chord's own `graceNotesBefore`, producing either a wrong
  fraction or (when the tied grace opens the piece, with no previous chord
  at all) the same tie-losing bare `<prev/>` this release already fixed on
  the grace side. MuseScore instead writes `<prev><location><grace>0</grace>
  </location></prev>` — `<grace>` names which of the chord's own graces the
  tie belongs to (`Location::graceIndex`), and carries no `<fractions>`
  (also zero, also elided). Since this project's tie model is presence-only
  (no pointer from a tie to its partner note), the encoder now recognizes
  the shape structurally: a chord whose note has `tieBack` set, matched by
  pitch against a `graceNotesBefore` note with `tieForward` set. The match
  is used only when unambiguous — a chord without matching grace notes, or
  where the pitch match isn't unique, is byte-identical to before this
  paragraph, which a chord-shaped regression suite now pins alongside the
  positive cases.

  **Narrower than it may sound: single-note chords only.** MuseScore's
  endpoint match also compares each side's note index within its own chord
  (`Location::note`), and neither this fix nor the grace side emits a
  `<notes>` delta, so the comparison is always `0 - 0`. That is correct
  exactly when both the tied main note and the tied grace note are the only
  note in their respective chords — the common case this fix targets. A
  multi-note main chord whose tied note sits at index ≥ 1 (or a multi-note
  grace chord likewise) still drops the tie on reload. Not a regression —
  the pre-fix bare `<prev/>`/`<next/>` failed those cases identically — but
  a complete fix needs `<notes>` deltas computed on both tie sides, which is
  a separate, non-trivial change and not done here.

  **Known gap, left in place rather than guessed at:** the mirror direction
  — a main note tying forward into its own trailing `graceNotesAfter` note
  (a tied Nachschlag) — is not fixed. Investigating it surfaced an issue in
  the grace-writing fix above, new with this release rather than
  pre-existing: this encoder places a chord's `graceNotesAfter` `<Chord>`
  elements *after* that chord in the file, but MuseScore's own writer places
  every grace — before or after type alike — *before* the chord it
  decorates, with the type tag controlling only rendering and playback
  timing, not file position. MuseScore's reader buffers grace-type chords
  and attaches the whole run to the *next* normal chord it finds, with no
  flush at the end of a voice/measure — so an after-grace written where this
  encoder puts it is either displaced onto the following chord, or, if none
  follows, silently dropped on reload with nothing to report. Either way
  this affects an after-grace's read-time attachment independent of any tie.
  A tie location computed against this project's current placement would
  look confident and be wrong, so the ordinary (already non-reconnecting)
  location is left in place for that direction instead. Fixing the
  underlying placement — which affects every score with an after-grace,
  independent of ties — is a larger, separate change and needs its own
  follow-up.

- The engine version stamp (`SheetMusicEngine.version`) is bumped to
  `1.13.1`, matching this release. It had been left at `1.12.0` since that
  tag — this constant is the entire basis of the Android version-skew gate
  (two copies of the engine loaded in one process compare it before opening
  an edit session), so a stale value meant the gate was comparing the wrong
  thing.

- The metronome strip's volume reaches an injected `SynthBackend`. Such a
  backend mixes its own click, and the volume stopped at the AUMIDISynth
  `MetronomeController` — so on the backend path the click always mixed at
  unity: the strip could mute the click but not turn it down, while offline
  export (AUMIDISynth) obeyed the same slider. Measured, not inferred: before
  this, rendering the same click at volume 1.0 and 0.25 gave a byte-identical
  peak.

  `SynthBackend` gains `setMetronomeVolume(_:)`, defaulted to a no-op in the
  protocol extension so existing conformers are source-compatible, and
  `SwiftySynthBackend` scales its metronome mix by it (skipping the mix
  entirely at zero gain, as it already does while muted). The host-facing API
  is unchanged — `PlaybackEngine.setVolume(forChannel: .metronome, to:)`
  already expressed this.

  Not addressed here: on the backend path the click is mixed into the
  backend's output and therefore rides `masterGain`, where the AUMIDISynth
  metronome deliberately joins the master stage after it. Equalizing that
  needs the backend to expose a second output node, and is a design question
  (should the click follow the score's gain?) rather than a slip.

## [1.13.0] - 2026-08-12

### Fixed

- A host-supplied metronome click (`MetronomeClickProvider.clickSamples` /
  `.soundFont`) is heard during playback on an injected `SynthBackend`. Such a
  backend renders the metronome on a synth of its own, and `SwiftySynthBackend`
  built that synth from the SCORE's SoundFont — so the resolved click SF2 only
  ever reached the AUMIDISynth `MetronomeController`, which never sounds on the
  backend path, and playback clicked with the score font's GM notes 76 / 77
  (Hi / Low Wood Block) instead of the host's samples. Offline export, still on
  AUMIDISynth, used the custom click all along, so the two disagreed. Present
  since v1.1.0, which decoupled the metronome onto its own transport.

  The click SoundFont now travels with the score's: `SynthBackend.prepare`
  takes a `metronomeSoundfontURL` (**source-breaking** for out-of-tree
  conformers — pass `nil` to keep the old sharing), `PlaybackEngine` fills it
  from the same `MetronomeClickResolver` the AUMIDISynth path uses, and
  `SwiftySynthBackend` loads it into the metronome synth. `nil` — a
  `.defaultGM` host, or none at all — still shares the score font, so the GM
  wood block remains the fallback.

  The metronome tests that covered this asserted `peak > 0`, which a wood block
  satisfies as readily as a click sample; the new coverage discriminates by
  duration instead.

## [1.12.0] - 2026-08-12

### Fixed

- The editing caret's band and the editing hit-test's on-staff gate
  follow the staff's own line count. Both were written against
  `StaffMetrics.staffHeight`, which is 4 sp for every staff — the height
  of a FIVE-line one — and 1.11.0 is the release that made that false:
  it reads `Staff.lineCount`, draws each staff its own number of lines,
  and stacks staves by their own height. So on a 3-line staff the caret
  ran 2 sp past the bottom line and the gate reached into the next
  staff's paper, where a tap was rescued to a note in the staff above
  it; on a 1-line staff, whose own height is zero, the band was the
  right 6 sp but hung 2 sp too low, straddling nothing. Both now measure
  through `StaffLineGeometry.barLineSpanY(sp:)` — the same per-staff
  span the barline, the playback cursor and the loop highlight already
  use, including MuseScore's ±2 sp special case for a single line
  (`dom/barline.cpp:256-291`), which is what keeps the caret a visible
  column there. Five-line staves are unchanged.

- The range-selection box's two edges follow the end staves' line counts
  too, for the same reason and through the same span. Measured with
  `StaffMetrics.staffHeight` the box overshot a three-line bottom staff
  by 2 sp, and around a one-line staff it enclosed the paper below the
  single line rather than the line itself. Five-line staves are
  unchanged.

### Added

- A ninth `EditIntent` case, `.writeRest(at:duration:)`, wire discriminator 13 — the rest key's own meaning: make
  this timed slot a rest of THIS length, whatever is in it now. Over a rest that is the re-time `.setRestDuration`
  already did; over a note it is the delete paired with the re-time, as one undo step. A length outrunning the bar
  is spelled as a run of rests across the barline, and one filling the bar from beat one is promoted to `.measure`,
  both from the same planners `.setRestDuration` uses.

  Not expressible as `.composite([.delete, .setRestDuration])`, which is what makes it a case rather than a
  convenience: `.delete` collapses a bar it empties into a single measure rest, so the re-time would then be
  splicing a bar that had already lost the subdivision — throwing away the very length the caller was stating.
  `.delete` keeps its collapse, because a delete key means "empty this" while this means "make it this long", and
  the two want opposite spellings of the same underlying edit.

  The payload is the existing `SlotDurationIntentWire`, shared with `.setRestDuration` and `.setChordDuration`: the
  three really do carry the same two scalars, and the discriminator is the only thing telling them apart on the
  wire.

### Changed

- `DurationInterpretation` moved from `SheetMusicLayout` down into `SheetMusicCore`. Splitting a written duration
  into a base value plus augmentation dots is arithmetic over `NoteDuration` — the type never touched layout, and
  its old home put it out of reach of anything that depends on Core without depending on layout, which is exactly
  what a platform-neutral editing core is. **Not source-breaking:** `SheetMusicLayout` now carries
  `@_exported import SheetMusicCore`, so every existing `import SheetMusicLayout` call site resolves the name
  unchanged. That re-export is worth having on its own — `SheetMusicLayout`'s public API is written in Core's
  vocabulary (`Score`, `ScoreItemID`, `StaffAddress`, `NoteDuration`), so a consumer already needs those names in
  scope, and `SheetMusicUI` has said so one layer up since before this.

## [1.11.0] - 2026-08-12

### Fixed

- Soloing a part no longer silences the metronome. The mixer built a
  metronome strip alongside the instrument strips and then applied one
  rule to all of them — "while any channel is soloed, every non-soloed
  channel is silent" — but nothing ever solos the click, so the moment a
  user soloed a part to practise it the click went with it, with the
  host's metronome toggle still reading "on". The metronome is now off
  the solo bus, the way a DAW's click is: it answers to its own mute
  alone, and it can't silence the instruments either. Solo between
  instruments is unchanged. This also settles a split inside this
  package — the Android engine never put the click in `mixerChannels`,
  so only the Apple engine had the bug.

- A drum strip's kit can be changed, and the score's authored kit is
  applied at all. A program change on the GM drum channel selects the
  KIT, but `loadProgram` refused channel 9 outright and
  `rebuildMixerChannels` reported `program: nil` for a `useDrumset`
  strip — so a host's kit picker changed nothing, and, because
  `postProcessForMIDISynth` strips the SMF's tick-0 program for every
  mixer-managed channel and the drum channel is one, the kit the score
  asked for never arrived either: every drum part played whatever the
  SoundFont's default kit happened to be. The strip now reports its
  program, the change reaches the synth (bank 128 on the percussion unit
  for the AUMIDISynth path; a plain program change for the SwiftySynth
  backend, whose percussion channel already interprets it as the kit),
  and the new `MixerChannel.isDrums` tells a host to offer the drum
  catalog rather than the melodic one. `program == nil` now means the
  metronome and nothing else.

- A mixer strip reports the instrument that drives it, rather than the
  part's own label. The instrument name read `<longName>` first, but
  MuseScore prints `longName` at the left of the staff — it is the PART's
  label, and an arranger routinely sets it to the voice ("Soprano 1", or
  just "S") while `<trackName>` keeps the instrument ("ボーカル",
  "ピアノ"). So a strip answered "which instrument is this" with the part's
  own name; that then equalled the part label, the parenthesised suffix
  was suppressed as a stutter, and a part which genuinely changed
  instrument mid-score showed a row that never said what it was. The
  order is now `trackName` → `longName` → `id`. Scores whose two names
  agree — including the `instrument-change` fixture, so the committed
  `instrumentParams-v1.bin` golden is unmoved — are unaffected.

- The SwiftUI Canvas renderer — which backs PDF export and the paged view
  — draws grace chords. It had never drawn them at all, so a grace note
  was simply missing from an exported page while the CALayer renderer on
  screen showed it.

- The Android modules build again. `SheetMusicEditWire`, added in this
  release, is also the wirelet codegen's schema scan root for
  `:SheetMusicAudioAndroid`, and moving the score-address codecs into it
  stopped seven Kotlin codecs — `ScoreItemID`, `NoteID`, `RestID`,
  `TupletID`, `VoiceElementID`, `StaffAddress`, `ClefAnchor` — from being
  generated, while the generated `ScoreCursorCodec`/`AudioExportRangeCodec`
  and `AndroidPlaybackEngine` kept referencing them. Nothing on the Apple
  side could see it: the whole Swift suite stayed green while the AAR would
  not compile. The target is now split into `Path/` (scanned) and `Intent/`,
  with a second wirelet source set covering the former; Kotlin package names
  are unchanged.

### Added

- `MixerChannel.isSoloable`, `false` for the metronome. Hosts hide the
  solo control on a strip that reports `false`, the same way a `nil`
  `program` hides the program picker. `PlaybackEngine.setSoloed` ignores
  a channel that isn't on the solo bus, so `isSoloed` can never read back
  `true` there whatever the host sends.

- `MixerChannel.isDrums`, so a host offers the drum-kit catalog rather
  than the melodic one on a strip whose program is a kit. Distinct from
  the `program == nil` test it replaces, which now identifies only the
  metronome — see the drum-kit fix above.

- `MixerChannel.partName` and `MixerChannel.instrumentName`, beside the
  composed `name`. A mixer laid out in groups titles the group with the
  part and labels the row with the instrument, and neither is recoverable
  from `name`: it drops the instrument entirely for a part that has one,
  so a host splitting on the parentheses would get nothing back for
  exactly those strips. Both halves are reported whatever `name` shows.
  `partName` is empty and `instrumentName` is `nil` on the metronome,
  which belongs to no part.

- `LiveChannelPlan.labels(for:in:)` returns those three as a
  `StripLabels`, and is now the single implementation of the naming rule.
  It was written twice — `PlaybackEngine+Mixer.stripName` and
  `AudioMidiBridge.instrumentParams`, the latter carrying a comment
  promising it "mirrors stripName exactly". Both call the shared function
  now, so the Apple mixer and the Android wire cannot drift apart; the
  committed `instrumentParams-v1.bin` golden holds the wire byte-identical
  across the lift.

- `EditIntent` and `ScoreEditSession` let a host relay a scalar edit — a note write, a duration change, a delete,
  or several bundled into one undo step — to a second copy of the score, so an Android host can keep a mirror
  session in step with its own authoritative one. `Score.stableFingerprint` is a deterministic 64-bit digest of
  the mutable musical content, for confirming two copies agree.
- `ScoreEditSession.lastRefusalReason` reports why the last `apply` call returned `false` — the only diagnostic
  available when a mirror session and its authoritative counterpart disagree.
- Seven JNI entry points expose an edit session to Android: `nativeBeginEditSession`, `nativeApplyEditIntent`,
  `nativeEditUndo`, `nativeEditRedo`, `nativeEndEditSession`, `nativeScoreFingerprint`, and
  `nativeEngineVersionStamp`.
- `HandleTable.replace` swaps the value behind an existing handle and reports whether the write landed, so a
  handle released mid-edit is told apart from one that isn't.
- `SheetMusicEngine.version` and `SheetMusicEngine.versionStamp` provide a build identity. On Android two
  separately linked images of the engine coexist in one process — the host app's and its library's — and a
  mismatch (a stale `.so`) can cause silent score divergence. `versionStamp` lets a host compare its own
  compiled-in stamp against the one it reads from the library over JNI before opening an edit session, so it can
  refuse to open one on a mismatch instead of risking a corrupted score. No host does this comparison yet; that is
  downstream work this library only makes possible.
- The note-input planning logic moved into `SheetMusicCore/Editing/Planners/`, `public`, so `ScoreEditSession` can
  reach it directly instead of Folino's `EditorViewModel` being the only caller: `MeasureAccidentals` (accidental
  renotation after a pitch/spelling change), `CrossBarInputPlanner` (a note or rest write that overruns its bar
  chains a tied continuation into the next one instead of refusing), `FullMeasureRestCollapse` (a delete that
  empties a bar collapses to one `.measure` rest), `NoteInputPlanner`, `TiePlanner`, `IntervalPlanner`,
  `StaffStepPitch`, `ElementNavigator` (`TiePlanner` depends on its `nextTimedElement`/`previousTimedElement`, so
  it moved too), and `RestDurationPromotion` (a rest write that exactly fills its bar from beat one is promoted to
  the `.measure` spelling, matching the rest key's own behavior).
- Seven new `EditIntent` cases and their `EditIntentWire` discriminators (5…11, appended after the five SP0
  cases): `.setNotePitch`, `.setAccidental`, `.addNoteToChord`, `.removeNoteFromChord`, `.setTie`,
  `.createTuplet`, `.removeTuplet`. Together with the five SP0 cases (`.inputNote`, `.setRestDuration`,
  `.setChordDuration`, `.delete`, `.composite`), every edit `ScoreEditSession` can plan is now reachable from a
  relayed intent.
- An eighth new `EditIntent` case, `.writeNote(at:pitch:tpc:duration:)`, wire discriminator 12 — the letter key on a
  slot that ALREADY holds a note: re-pitch it and re-time it in one undo step. Distinct from `.inputNote`, which
  targets a rest, and deliberately not expressible as `.setChordDuration` followed by `.setNotePitch`: when the
  length outruns the bar the note is spelled as a tied chain, the chain is planned by cloning one chord into every
  link, and the two-intent form would therefore retune only the chain's head and leave its tail tied to it at the
  old pitch.
- `TiePlanner.tieChain(containing:in:)` returns every notehead a note is tied to, in voice order, including itself —
  walked in both directions, so the chain is the same whichever member the caller holds, and an untied note comes
  back as a chain of one. Within a chord the n-th tie out pairs with the n-th tie in (the rule `MidiRenderer`
  already resolves tied pitches by), not the n-th in-chord index, which would pair the wrong voices whenever only
  some of a chord's notes are tied.
- A new Android-gated `SheetMusicEditWire` library product carries every wire codec Folino's own `FolinoEditorJNI`
  would otherwise have had to hand-duplicate: `EditIntentCodec`, `PathIDCodecs`, `StaffAddressCodec`,
  `ScoreItemIDCodec`, `ClefAnchorCodec`, and the new `EditGeometryCodec` (`SelectionTintCodec`,
  `EditCaretFrameCodec`). It links as its own `.so`-independent target — `SheetMusicAndroidJNI` and a consuming
  app both statically pull it in, so what has to match between the two images is the wire *schema*, not a shared
  runtime instance.
- `LayoutDocument.editingHitTest(at:activeVoice:)` answers "what score item is under this tap" — notehead, stem,
  or a near-miss rescued through a 44×44-point slop box gated to the tapped staff, with a same-slop-box voice
  preference — the same policy Folino's `EditorViewModel.displayedItem(at:)` implemented, now available to any
  `LayoutDocument` including one built on Android. `LayoutDocument.editingCaretRect(for:in:minimumWidth:)`
  answers the companion question, the rect an edit caret or selection outline should draw for one score item,
  narrowed to that item's own staff band.
- `nativeEncodeDrawProgram` re-derives a cached layout's draw program with a selection's notehead/accidental
  (not the whole chord), rest glyph, or tuplet marking recolored — without relaying out. An empty selection
  reproduces the untinted bytes exactly.
- Three new JNI entry points complete the editing surface Android needs: `nativeEditingHitTest`,
  `nativeEditingCaretFrame`, and `nativeEncodeDrawProgram` (re-tints a cached draw program from a selection,
  reproducing `nativeComputeLayout`'s page assembly exactly in every layout mode — vertical, horizontal, and
  paginated).
- `Score.stableFingerprint`'s walk was widened to see everything a planner's element copy carries: on `Note` —
  `accidentalBracket`, `accidentalRole`, `glissando`, `headType`, `parentheses`, `isSmall`, `play`, `visible`; on
  `Chord` — `arpeggio`, `lyrics`, `graceNotesBefore`/`graceNotesAfter` (content, not just count), `articulations`,
  `tremolo`, `chordLines`, `stemVisible`, `beamVisible`. See "Changed" below for what this means for a fingerprint
  stored before this release.
- Per-staff line counts. `SheetMusicCore.Staff.lineCount` carries
  MuseScore's `<StaffType><lines>`, so a 1-line or 3-line percussion staff
  keeps its own number of drawn lines end to end: the MSCX reader takes it,
  the MSCX writer writes it back, the MusicXML importer reads it from
  `<attributes><staff-details><staff-lines>`, and all three renderers draw
  it. It defaults to 5, and a five-line staff engraves byte-identically to
  before.
- `SheetMusicLayout.StaffLineGeometry` owns every line-count-dependent
  constant: the staff's drawn height, its top and bottom line in `step`
  units, where its ledger lines begin, its barline span, a rest's natural
  line, and MuseScore's whole-rest line move.
  `LayoutSystem.staffGeometries` carries one per staff, parallel to
  `staffOrigins`, and `LayoutSystem.geometry(atFlatIndex:)` reads it
  (falling back to `.standard`). Everything that used to derive a vertical
  from `StaffMetrics.staffHeight` — barline spans, the playback cursor,
  the loop highlight, the skyline band, ledger lines, the centered
  percussion clef and time signature — goes through this type now. Notes,
  pitched clefs and key signatures deliberately do not: MuseScore anchors
  those to the five-line reference frame however many lines are drawn.
- Ledger lines are engraved once by the layout engine
  (`SheetMusicLayout.LedgerLinePass`) and emitted as
  `LayoutElement.ledgerLine`, instead of being re-derived inside each
  renderer. Bounding a ledger line by the staff's own line count needs the
  staff identity, which only the engine still has.

### Changed

- `ScoreEditor` is no longer `@MainActor`. **Source-breaking:** a `@MainActor final class` is implicitly
  `Sendable`, and `ScoreEditor` no longer is, so a consumer storing one in a `Sendable` type, or capturing it in a
  `@Sendable` closure or a detached `Task`, will now fail to compile. The Android JNI process pumps no main run
  loop, so a main-actor hop from an entry point would be scheduled and never resumed; the editor has to be
  drivable synchronously from whatever thread calls in.
- `Selection/` — `ScoreSelection`, `ScoreHitTarget`, `ScoreHitTester`, `ScoreHitTester+Marquee`, and the newly
  extracted `SelectionExpansion` — moved from `SheetMusicUI` down to `SheetMusicLayout`, so an Android host (which
  cannot import `SheetMusicUI`, an Apple-only SwiftUI target) can hit-test and expand a selection too.
  **Source-breaking only for a consumer that imports `SheetMusicLayout` by name directly**: `SheetMusicUI` already
  carried (and still carries) a whole-module `@_exported import SheetMusicLayout`, so any existing `import
  SheetMusicUI` call site keeps compiling and resolving these four types unchanged — nothing to do there.
- `ScoreEditSession.apply` now plans every intent through the planners above instead of mapping it straight onto
  one command. **Source-behavior change, not source-breaking:** the same intent can now produce more commands
  bundled into the same undo step — an out-of-key pitch write may ride in with its own accidental repair, and a
  note or rest write that overruns its bar may chain a tied continuation across the barline instead of being
  refused. One `apply` call is still one undo step either way; a host that inspects the *count* or *shape* of the
  resulting commands (rather than treating them as opaque) is the only thing that could observe a difference.
- `.setChordDuration` reaches across the barline, as `.setRestDuration` already did. The engine refuses any
  single-slot lengthening that would cross a barline, so a host's length key read as dead at every barline — the
  very hole `CrossBarInputPlanner` was written to close on the input side. The chain is planned from the chord
  ALREADY in the slot, so its other notes, articulations, grace notes and ties survive into the continuation. No
  `.measure` promotion here, unlike the rest case: `.measure` is a rest-only spelling.
- `.setNotePitch` retunes the whole tie chain the named note belongs to, not that notehead alone. A tie says these
  noteheads are one sounding note, and `MidiRenderer` reads it that way — it carries the head's pitch through the
  chain — so retuning one member left two different pitches joined by a tie, unperformable and still sounding at
  the old pitch. The accidental lands on the chain's head alone, matching MuseScore and `MeasureAccidentals`, which
  skips tied-back notes when it renotates a measure. **Source-behavior change, not source-breaking:** an untied note
  is a chain of one and still plans to a bare `SetNotePitch`.
- **Every `Score.stableFingerprint` value changes** as a consequence of the widened walk above — this is not a
  bug, it is the point (the walk previously blind to a planner's own repairs now sees them). A host comparing a
  fingerprint it computed and stored under 1.10.1 or earlier against one computed under 1.11.0 will see them
  disagree even for an unedited score, and must re-baseline rather than treat the mismatch as drift.
- **Breaking.** `SheetMusicLayout.LayoutElement.barLine` carries a third
  associated value, `halfHeight: CGFloat` — the distance from the stroke's
  center Y to each of its ends — and
  `SheetMusicLayout.BarLineGeometry.halfHeightSp` is removed. The span is
  no longer a constant: a three-line staff spans ±1 sp, and a one-line
  staff spans ±2 sp about its single line rather than collapsing to a dot.
  Read `halfHeight` off the `.barLine` payload, or call
  `StaffLineGeometry.barLineSpanY(sp:)` where you have the staff's geometry
  but not the element.
- **Breaking.** `SheetMusicLayout.LayoutElement` gains `case ledgerLine`,
  which breaks exhaustive switches in consuming code. A renderer that
  ignores the new case draws no ledger lines at all — the engine no longer
  expects renderers to derive them for themselves.
- A `LayoutSystem` rebuilt by hand must forward `staffGeometries`. The
  parameter is defaulted to `[]` so the initializer stays
  source-compatible, and `[]` means "every staff is five-line" — so
  omitting it compiles, passes, and silently reverts that system's staves
  to five-line geometry. The two copy-shaped rebuilds the library needs
  are `LayoutSystem.addingSpanners(_:)` and `LayoutSystem.movedBy(dy:)`,
  which carry every field forward; prefer them to re-invoking `init`.

## [1.10.1] - 2026-08-12

### Fixed

- A tuplet whose members are all rests engraves its number and bracket.
  The emitter required at least one chord to anchor the marking against
  and returned early otherwise, so a triplet of rests printed as three
  plain rests with nothing saying three-in-the-time-of-two — the marking
  is the only thing that distinguishes them. Rests already widened the
  bracket's span; now they can carry it alone, and the vertical anchor
  falls back to the middle line, placing the bracket where a middle-line
  note would have put it. Sample `30-rest-tuplet` covers both the
  all-rest tuplet and the note-then-rests one.

- PDF import reads chords and note values correctly on scores engraved at
  a larger-than-typical staff size. The importer matched a notehead to its
  stem within a fixed ±7pt window, but a stem abuts its notehead's edge at
  a distance set by the music font — 1.2–1.3 staff spaces, measured over
  the whole reference corpus — so the window is only correct at one page
  scale. On a piano score engraved at a 5.95pt staff space every stem-up
  stem sat 7.41pt away, 0.41pt outside the window: 577 noteheads found no
  stem at all, each becoming its own one-note chord, and every value that
  depended on beam attachment collapsed to a quarter. The window is now
  1.4 staff spaces, which reproduces the old constant exactly at the
  corpus's most common staff space.

- PDF import produces the same `Score` for the same page regardless of
  the order the PDF's content stream happened to emit its glyphs.
  `buildScore` was sensitive to that order in about thirty places — not
  only comparators, but first-minimum scans, greedy consume-in-arrival
  loops, and readers that break at the first content glyph — so an
  identical glyph multiset in a different order could decode to a
  different score. The four glyph/path streams are now canonicalized once
  on entry (`WalkedContent.canonicalized()`), which makes every
  downstream array a function of the content; the order chosen (page,
  then bottom-up, then left-to-right, then a total order over the
  semantic and every remaining field) was decided by measuring both
  directions against the reference corpus.

- PDF import no longer drops noteheads on deep ledger lines. The
  capture band around a staff was exactly three staff spaces, and a piano
  bass routinely writes 3.0–4.5 spaces out; on one page 25 of 271
  noteheads were captured by no staff at all, which read as chords
  losing their lower notes. The band is now five spaces, the neighbouring
  staff still being excluded by the midpoint clamp that was added after
  the band was first narrowed.

- PDF import reads a chord that contains a SECOND as one chord. The
  engraver has to mirror one head of a second across the stem, so the two
  heads never share an x column, and the cluster rule demanded one within
  a fixed 2.5pt. The window is now 1.35 staff spaces — measured to sit
  between the mirror offset (1.2 sp) and the minimum note-to-note
  spacing (~1.5 sp) — and a mirrored head must also be at a different
  staff position, since merging a unison would delete a note.

- PDF import reads a chord's stem direction from the whole chord rather
  than from its lowest notehead, so a wide chord whose stem barely clears
  the near head is no longer read as pointing the other way (which put it
  in the wrong voice).

- PDF import matches a flag to the stem it hangs from. A flag attaches at
  the stem's bare end — measured over the reference corpus, 53,058 of the
  ~54,000 flags sharing a stem's x column sit within 0.04 staff spaces of
  that end — but the importer looked for it in a fixed 4–22pt window
  measured from the lead notehead. An engraving-correct stem is 28pt long
  at an 8pt staff space, outside that window, so the eighth read as a
  quarter; and on a CHORD the stem's bare end is a chord-height farther
  from the lead notehead, so a flagged chord lost its flag at any staff
  size.

- PDF import decides which note an augmentation dot belongs to by the
  notehead's own width rather than a fixed 12pt. Measured over the
  reference corpus, a note's own dot sits 0.8–1.2 notehead-advances to its
  right and nothing at all sits at 1.3–1.4, so the bound is now 1.35
  advances; 12pt was 1.0 advance on the largest staves (clipping real
  dots) and 2.5 on the smallest (admitting the following note's dot).

- PDF import reads a rest that sits outside the staff, recognizes the
  repeat dot MuseScore actually draws (`repeatDot` U+E044, never the
  combined `repeatDots` U+E043), and classifies seven glyph families the
  importer had names for but never produced.

## [1.10.0] - 2026-08-11

### Added

- Mid-score instrument changes are read, engraved, played and written
  back. `SheetMusicCore.InstrumentChange` models the instruction text
  plus the `Instrument` that takes over from that position, stored as a
  `SystemElement` on `Score.systemMeasures` — the same lift `<StaffText>`
  and `<RehearsalMark>` already take, so no tick map lives on `Part`.
  `Score.instrumentTimeline(forPart:)` derives the time-keyed view,
  mirroring how `Tempo` is stored as a system element and read through
  `TempoTimeline`. Both the MSCX and the MusicXML importers produce it:
  MSCX from `<InstrumentChange>` (and the encoder writes it back in
  MuseScore's own element order), MusicXML by synthesizing a change
  wherever consecutive notes reference a different `<score-instrument>`.
  A change whose instrument is unusable still engraves its text and
  contributes no timeline point, so a malformed reference can never
  silently re-instrument a part.

- Playback follows the score. `MidiRenderer` allocates one MIDI channel
  per change INSTANCE rather than per distinct instrument — that is what
  keeps the exported SMF MuseScore-exact, since three separate "to Piano"
  changes each embed their own `<Channel>` — and every note is emitted on
  the channel in force at its own tick. A tie chain sounds entirely on
  the channel in force at its head, so a change landing between a tie's
  head and tail cannot leave a stuck note. Every program change still
  sits at tick 0; nothing is emitted mid-stream.

- `SheetMusicMIDI.LiveChannelPlan` collapses the rendered multi-port
  channel set onto the 16 channels a live synth has. Within a part, two
  instruments share one live channel when their `InstrumentChannel`s
  agree on the six sounding fields; instances MuseScore gave different
  channel numbers to still merge, and an instance the author retuned in
  the mixer keeps its own. `MidiChannelRemap` applies the plan to a
  rendered `MidiFile`, and `SheetMusicAudioCore.InstrumentChannel` is now
  `Hashable`.

- The mixer has one strip per instrument. A part that changes instrument
  mid-score shows a strip for each, named after the instrument rather
  than the staff, on both Apple and Android. Auditioning a program from
  the mixer previews the instrument at the playback cursor.

- Line spanners are placed by the skyline autoplace pass instead of a
  fixed band under the staff. `buildSystem` now draws the segments
  itself, so a hairpin, ottava, pedal or text line enters the staff
  skyline before the lyric category the way MuseScore orders it
  (`systemlayout.cpp:1276-1297`) — a lyric clears the segment's actual
  position rather than a guessed reservation, and a segment pushed down
  by a collision reserves its own height so the system grows to hold it.
  The old `belowStaffSpannerCoverage` walk and the flat 7.4 sp verse-0
  floor it fed are gone; the corpus is byte-identical across the
  change, so the skyline subsumes the hack exactly.

- Trill, palm mute and let ring are modelled rather than falling
  through to a text line printing their own type name.
  `Spanner.Kind.trill` carries a `TrillPayload` whose `TrillType`
  (`trill`, `upprall`, `downprall`, `prallprall`) drives a symbol line
  — start sigil, fill copies sized off the real glyph advances, and an
  optional right-end cap — matching `TrillSegment::symbolLine`.
  `Spanner.Kind.palmMute` and `.letRing` take their style-default
  labels ("P.M." / "let ring") over a dashed line, overridable by an
  authored `<beginText>`. Placement follows MuseScore: trill above the
  staff, the other two below.

- `Spanner.beginText` and `Spanner.placement` carry MuseScore's
  `<beginText>` and `<placement>`. Both are `nil` when the author left
  the property styled, which is exactly what the absence of the element
  means upstream — MuseScore writes the tag only once the property
  stops being styled (`twrite.cpp:578`) — so a round trip no longer
  invents an override the file did not contain.

- `ScoreStyle.ottavaNumbersOnly` (MSCX `<ottavaNumbersOnly>`, C++
  `Sid::ottavaNumbersOnly`). When true — MuseScore's default — an
  octave line is labelled with the bare number rather than the full
  `8va` / `15ma` form, the alta/bassa distinction being carried by the
  line's side of the staff.

- Per-note velocity overrides. `Note.userVelocity` and
  `Note.velocityType` model MuseScore's `<velocity>` / `<veloType>`,
  and `Note.customizedVelocity(_:)` resolves the sounding velocity the
  way `Note::customizeVelocity` does: `0` means "no override",
  `.offset` applies a signed percentage to the dynamic's velocity, and
  `.user` replaces it outright. The decoder resolves an absent
  `<veloType>` from the file's own generation rather than from a single
  default, because MuseScore 3 defaulted to `.offset` and wrote the tag
  explicitly while MuseScore 4 defaults to `.user` and stops writing it.
  The MSCX encoder writes both back, and the MIDI renderer honours them.

- The MIDI importer preserves recorded noteOn velocities. It previously
  read a velocity only to tell an attack from a release and then
  discarded it, so — the import path emitting no `Dynamic`s — a
  dynamically shaped take came back uniformly mezzo-forte. The velocity
  now survives the pairing, voicing and cross-barline carry passes and
  is stamped on the note as an absolute override, as
  `setMusicNotesFromMidi` does upstream.

- The master output stage is selectable. `MasterOutputStage` offers
  `.none` (the new default), `.softClip` and `.peakLimiter`, and
  `PlaybackEngine` applies the chosen one after the master gain.
  `.none` is the default because it is the only setting under which the
  master gain behaves like a volume control the whole way up; the
  limiter this engine used to apply unconditionally holds its ceiling
  by *reducing* gain, so above unity the control runs backwards —
  measured on a steady sine, 8× drive lands 2.4 dB quieter than 1×.
  `.softClip` bends the peaks instead, trading a hard edge for
  progressive harmonic distortion.

- Level metering. `PlaybackEngine` can report a `MixLevel` per captured
  buffer, carrying `peak` and `rms` so a host can see both what clips
  and what sounds loud — their ratio is the crest factor, which is why
  a mix can sit at the ceiling and still feel quiet. The tap sits after
  the master gain and the metronome sum but *before* the output stage,
  so the reported level is the true pre-limiting one, and `peak` is
  unclamped so real overshoot past full scale is visible.

### Changed

- **Breaking.** `SheetMusicAudioCore.MixerChannel.Kind.staff(Int)` is
  replaced by `.instrument(partIndex:ordinal:)`. A mixer strip is a
  (part × distinct instrument) pair now, not a staff, so a grand staff
  still has one strip while a clarinet doubling on saxophone has two.
  `ordinal` indexes the part's deduped instruments in first-appearance
  order and is stable for a given score.

- **Breaking.** `SheetMusicCore.SystemElement` gains
  `case instrumentChange` and `SheetMusicCore.TextStyleType` gains
  `case instrumentChange`. Both break exhaustive switches in consuming
  code, and the latter also changes `allCases`' order.

- **Breaking.** `SheetMusicLayout.LayoutElement.staffText`'s
  `isSystemText: Bool` becomes `style: TextStyleType`. The flag could
  only say "staff or system"; a third text style needed a third value,
  and carrying the style type means the renderer reads its font and
  placement defaults from one table instead of inferring them.

- **Breaking (Android).** `MixerChannel.staffIndex` is gone, and
  `AndroidPlaybackEngine.setStaffMuted` / `setStaffSoloed` /
  `setStaffVolume` / `setStaffProgram` take `(partIndex, ordinal)` in
  place of `staffIndex` — the Kotlin mirror of the `MixerChannel.Kind`
  change above.

- `MidiRenderer.staffChannels(score:)` now explicitly reports each
  staff's part's ORDINAL-0 (tick-0) strip. It always meant "the channel
  this staff's track starts on"; with instrument changes that is one of
  several channels the track uses, so the accessor's contract is stated
  rather than implied.

### Fixed

- A hairpin's direction is read from its `<subtype>` rather than from
  the `type` attribute, and a spanner's variant is resolved from its
  payload rather than from the type string. The string form could not
  distinguish the variants MuseScore spells in the subtype, so a
  decrescendo could engrave as a crescendo.

- The autoplace category order matches MuseScore's. Ottavas and pedals
  are laid out and put into the skyline before lyrics
  (`systemlayout.cpp:1294-1295`); with the order inverted a pedal was
  pushed below the lyric rows instead of the lyrics clearing it. Text
  lines move up to just after hairpins, and a hairpin leaves the
  dynamics group to be placed individually — the pair is exempt from
  each other in the skyline, so sharing the group's single offset let
  one ledger-line note under a hairpin drag every dynamic on the staff
  down with it. The categories were inert placeholders until spanner
  segments began reaching the pass, which is why the error survived.

- A spanner's per-element `<placement>` and `numbersOnly` survive an
  MSCX round trip.

- A harmony's parentheses and root/bass case are engraved.
  `<leftParen/>`, `<rightParen/>`, `<rootCase>` and `<baseCase>` were
  decoded and round-tripped, but the renderer only ever read
  `harmony.name`, so `(C7)` engraved as `C7`. The re-casing touches the
  root and bass *letter* only, leaving the accidental markers alone, so
  `Bb` lowercases to `bb` — B flat — rather than reading as a double
  flat, and a wrapping paren is transparent to slice parsing so
  `(bVII)` keeps its leading accidental.

- A `<Spanner type="TextLine">` gets its label back. `<beginText>` is a
  `TextLineBase` property riding on the payload child of any
  line-shaped spanner, and the decoder dropped it, so an authored text
  line engraved with no text at all.

- An ottava's label is drawn as SMuFL glyphs rather than as text,
  which is what MuseScore does.

- **Android:** a part whose instrument declares one of MuseScore's
  "expressive" banks no longer plays silently. Those presets implement
  single-note dynamics by putting roughly 80 dB of attenuation under
  CC2 control; MuseScore streams CC2 while playing, this engine never
  sent it, and a MIDI channel starts at CC2 = 0 — so the preset sat at
  the fully attenuated end with no error reported anywhere. Android is
  the only backend that honours the score's declared bank, which is why
  Apple was unaffected.

- **Android:** both SoundFont caches notice when the bytes behind a URI
  change. They were keyed on identity that never changes when the file
  does, and refreshed only when their copy was missing, so a host that
  ships its SoundFont as an asset served the first copy it ever made
  forever — observed as a device playing a 215 MB font two months after
  a 32 MB one had been staged in its place. The driver now compares
  lengths, and the asset resolver re-extracts whenever the APK is newer
  than the copy; a provider that reports no length keeps the previous
  behavior rather than paying a multi-hundred-megabyte copy per launch.

- **PDF import:** a grand staff's two staves form a barline quorum. The
  consensus that rejects a vertical only one staff sees was gated to
  systems of three staves or more, so a piano grand staff — which is
  exactly two — always fell back to the raw union and any single-staff
  stray became a system-wide measure boundary. Upstream creates a
  barline on every staff of a real boundary
  (`measurelayout.cpp:1559-1583`), so two staves are a quorum. On the
  corpus's worst-scoring entry this took the measure count from 57 to
  the ground truth's 55 and positional pitch from 8% to 37%, and it is
  the only score in the 141-score gate that moved.

- **PDF import:** a chord's notes are ordered by pitch rather than by
  glyph arrival, so the same page yields the same `Score` whatever
  order its content stream happens to emit the noteheads in. Content
  order carries no musical convention to preserve, and ascending pitch
  is what MuseScore itself sorts a chord into (`Chord::add`).

- **PDF import:** noteheads drawn from the SMuFL optional range are
  recovered rather than dropped.

- **Android example:** the example app compiles again — its
  `ScoreViewModel` call site was never updated when `transposeSemitones`
  was added to `LayoutOptionsWire`. Nothing caught it: `swift test`
  does not build `Examples/`, and both the preflight script and CI stop
  at the library's `assembleRelease`.

## [1.9.0] - 2026-08-06

### Added

- `ScoreViewOptions.measureNumbers` chooses how often a measure-number
  label is engraved. The default `.systemStart` is what the engine did
  before — one label above the first measure of each system.
  `.interval(every:)` adds a label to every N-th measure, and
  `.everyMeasure` is `.interval(every: 1)`. System heads keep their
  label under every policy, so widening the interval never removes a
  number the reader could already see, and an anacrusis stays unlabeled
  because the exclusion lives in `Score.displayedMeasureNumber(at:)`.
  MuseScore spells this as `Sid::measureNumberSystem` +
  `Sid::measureNumberInterval`; the label still rides on the top staff
  only. `render-previews` reads it from `SM_MEASURE_NUMBERS`.

## [1.8.0] - 2026-08-02

### Added

- `Score.effectiveMeasureDuration(at:measureIndex:)` resolves what a
  `.measure` duration means in one measure on one staff. It reads that
  staff's own measure list, because `actualLength` — unlike the time
  signature — is per-measure and can differ between staves, and falls
  back to 4/4 for an out-of-range staff or measure. It walks the whole
  list, so a loop should keep using `effectiveMeasureDurations()` and an
  index.

### Fixed

- A PDF containing a tuplet exports an `.mscz` that can be reopened. The
  importer recognized the tuplet and baked the ratio into each member's
  duration, but emitted no `Tuplet` span. The MSCX encoder un-scales a
  member through its enclosing tuplet, so a member with none around it
  fell through to `<durationType>measure</durationType>`, which the Chord
  decoder refuses. Both scaling sites now record the ratio and voice
  assembly groups consecutive same-ratio members into a span — which also
  gets the bracket and number engraved. The breakage went unseen until
  imported PDFs started being written to disk as scores.

- Writing a note into an empty bar no longer produces a chord spelled
  `.measure`. `InputNote` built the new chord with the full-measure
  rest's own duration, and `.measure` is a rest-only spelling: layout
  resolved it against the bar and drew the note correctly, so the score
  looked right while `MSCXEncoder` trapped on save — a crash landing far
  from the edit that caused it. The bar's actual length is resolved on
  the way in instead; the inverse still restores the `.measure` rest as
  it was spelled, so undo leaves the empty bar exactly as it found it.

## [1.7.0] - 2026-08-02

### Added

- `FontMetricsProvider.leading(font:)` reports the extra vertical space a
  face asks for between consecutive lines, on top of `ascent + descent`.
  Only multi-line text consults it. The requirement ships with a default
  of 0, so existing conformers — the stub and Android's
  `SMuFLMetricsTable`-backed provider — keep compiling unchanged;
  `AppleFontMetricsProvider` returns `CTFontGetLeading`.

### Fixed

- Annotation text no longer runs past the end of a system. Nothing in the
  layout had ever moved an element horizontally: placement put a
  `<StaffText>` at its tick column plus the author's `<offset>` without
  consulting its width, so a text anchored near the final barline
  overflowed the page and the host clipped it. The new
  `HorizontalClampPass` pulls `.staffText` / `.systemText` / `.tempo` /
  `.rehearsalMark` back inside the system's bounds, shifting only as far
  as the overflow demands, and runs before the vertical pass so X is
  final when collisions are measured. Lyrics and `.harmony` are out of
  scope. Text that already fits is untouched.

- Multi-line annotations are measured line by line.
  `LayoutElementShape.textRect` handed a multi-line payload straight to
  `typographicWidth`, which laid every line out on one `CTLine`: the box
  came out as wide as the concatenation and one line tall, while the
  renderers stack the lines. The width is now the widest line and the
  height the whole stack, which also corrects the skyline's vertical box
  for those annotations.

- Seeking no longer flattens the mixer on the injected-backend path.
  `PlaybackEngine.seek(to:)` — and therefore `skip(by:)`, which every
  seek bar, lock-screen scrubber, and ±N-second button routes through —
  repositioned the transport without re-asserting the mixer. A backend
  seek resets the synth's channels to their GM defaults, and the tick-0
  CC 7 / programChange that would otherwise be chased back are stripped
  for mixer-managed channels precisely so the mixer stays the sole
  authority, so the user's per-staff volume, mute, solo, and program
  silently reverted on every seek until the next `play()` re-applied
  them. Every other backend-seek site already re-asserted; this one is
  now consistent with them.

- `SwiftySynthBackend` no longer drops the whole-score tuning on a seek.
  `MidiFileSequencer.seek` resets the synthesizer before it chases, just
  as `sequencer.play` does in `loadSequence`, so the RPN pair carrying
  the A4 calibration and the transpose was wiped with nothing in the SMF
  to restore it — a lock-screen skip or a loop wrap quietly returned
  playback to concert pitch. `setTuning` is contracted to persist across
  transport operations; the backend now re-asserts it after a seek, the
  same way `loadSequence` already did.

## [1.6.0] - 2026-07-29

### Added

- Tuplet marks are read from PDF. The importer detects a bracketed mark
  from its number and arms, anchors a beamed mark to its narrowest beam,
  and scales the members inside a detected mark's span — read before
  lyrics and before metric reconciliation, so a tuplet member is never
  re-valued afterwards and its digits are not mistaken for a lyric.

- `PlaybackEngine.timedPosition` pairs the current playback position with
  the host-clock instant it corresponds to, in a single read. Sampling a
  node's `lastRenderTime` next to a separately-read position admits up to
  one IO buffer (~23 ms) of unknown error; this has no interval between
  two reads to be wrong about, so a host aligning an independently
  captured recording against playback can project the score's time-0
  instant onto the shared host clock exactly. `nil` — never a wrong
  number — whenever a pairing is unavailable.

- `LayoutMeasure.hasSameRenderContent(as:)` reports whether two layout
  measures would draw identically once placed, ignoring their horizontal
  origin. A renderer that caches per-measure drawing uses it to decide
  between reusing, repositioning, and rebuilding.

- `PdfParseResultWire.playableElementCount` — how many chord/rest elements
  the PDF importer actually reconstructed, across every staff and voice.
  A PDF outside the importer's scope (a Chrome "print to PDF", a scan)
  still yields staff lines and measure cells, so the resulting `Score` is
  structurally valid and completely empty; a host that only checked "did
  the parse throw" would show the reader a playable transport that runs
  one second and plays silence. The count is reported as a fact, not a
  verdict — the host decides what is worth playing. Additive and
  defaulted, so existing construction sites are unaffected.

### Changed

- Note entry on a large score is roughly 9× faster end to end. On a
  1300-measure × 6-staff score in horizontal (no-wrap) layout, a
  one-note edit went from ~216 ms to ~24 ms per keystroke in a Release
  build; a cold layout of the same score went from 335 ms to 38 ms
  horizontally and from 427 ms to 36 ms vertically. Two independent
  causes:
  - `LayoutEngine`'s spacing pass was O(measures²).
    `aggregatedTickWeights` re-derived one measure's effective duration
    by walking its staff's entire measure list, once per measure — 97 %
    of a one-note edit's layout time on a 1300-measure score. The
    durations are now computed once per layout call and carried on the
    render context. The per-measure `LayoutCache` entry additionally
    shares one tick aggregation between the width pass and the placement
    pass instead of computing it twice.
  - Editing one note rebuilt the entire `CALayer` tree. Each measure's
    layers now live in their own container layer, and `ScoreView`
    rebuilds only the measures whose drawn content changed, repositioning
    the ones that merely shifted horizontally. An edit no longer calls
    the full system builder at all.

  Rendered output is unchanged: a layout digest over every bundled
  fixture and the rendered reference images are both byte-identical
  across the change.

### Fixed

- The per-measure layout cache could serve stale note positions. Its key
  covered a measure's own content but not the prevailing measure
  duration, which carries forward from earlier measures — so editing a
  time signature could leave a later measure containing a full-bar rest
  laid out against the old bar length.

- The Android AAR is published again. `android-publish.yml` triggered
  only on `v*` tags, but the tag prefix was dropped after 1.2.2, so no
  Android artifact was published for 1.2.3 through 1.5.1. The workflow
  now matches both spellings.

- PDF import accuracy, across several passes:
  - Text from a simple font is decoded through the font's own encoding
    rather than assumed Latin-1, and a CMap text run's origin is recorded
    at its start instead of one advance past it.
  - Lyrics snap by comparing syllable and notehead **centres**, and the
    candidate gate now uses the same centre the snap does, so the two
    can no longer disagree.
  - A staccato dot is no longer read as an augmentation dot; a lone whole
    rest is read as a measure rest rather than a whole note; fractional
    beams narrower than 4 pt are accepted; and the leading key/time
    region ends at content rather than at the first notehead.
  - Tier 4 shape matching measures a glyph against the staff, not just
    its own silhouette.

- `AVAudioSequencer.hostTimeForBeats:error:` raises an Objective-C
  exception — rather than populating its `NSError **` — in a window right
  at playback start, where `isPlaying` reports `true` before the
  underlying `MusicPlayer` is actually playing. Swift cannot catch an
  NSException and no pre-call guard closes the race, since `isPlaying` is
  itself the check that lies. The call now goes through a small
  Objective-C shim that folds the raising path and the documented
  error-pointer path into one failure result.

- The playback cursor skipped a centered rest based on a tick count; it
  now keys on `.measure` duration, which is what actually centers it.

## [1.5.1] - 2026-07-27

### Fixed

- `SheetMusicPDF` is now exported as a library product on Android as well
  as Apple. 1.5.0 made the importer buildable for Android but left the
  product inside the Apple-only block, so a cross-compiling consumer got
  *"product 'SheetMusicPDF' … not found in package 'swift-sheet-music'"*
  and could not reach `parseUsingSwiftReader`,
  `parseWithGeometryUsingSwiftReader` or `summaryUsingSwiftReader` at all.
  The target's Android shape already excludes every Apple-only file and
  depends only on Core + Layout, so exporting it pulls in no Apple
  framework.

## [1.5.0] - 2026-07-27

### Added

- The PDF importer's geometry side-car is now available on Android, so a
  host can draw a playback cursor on the original imported PDF and
  resolve taps on it back to score positions. Previously only the Apple
  front-end could produce it: `parseWithGeometry` lived in the
  PDFKit-gated entry point, and Android could only ask for a bare
  `Score`.
  - `PDFImporter.parseUsingSwiftReader(pdfData:options:)`,
    `parseWithGeometryUsingSwiftReader(pdfData:options:)` and
    `summaryUsingSwiftReader(pdfData:)` are the Foundation-only entry
    points driven by the pure-Swift PDF reader. They are compiled on
    **both** platforms — Android uses them as its only front-end, and on
    Apple they stay reachable so the test suite exercises the exact code
    Android runs. `PDFImporter+AndroidEntry` is now a thin re-export of
    them.
  - `PDFDocumentSummary` (page count + `/Title`) reads a PDF's metadata
    without decoding any notation, so a library can name an imported
    file without paying for a parse.
  - JNI: `nativeLoadScoreWithGeometryFromPDF`, `nativePdfCursorRect`,
    `nativePdfHitTest`, `nativePdfPageSizes` and
    `nativeReleasePdfGeometry`, with `PdfRectWire`, `PdfPageSizesWire`,
    `PdfDiagnosticWire` and `PdfParseResultWire` as their wire types.
    The geometry stays behind an opaque handle — only a rectangle or a
    cursor ever crosses the boundary, so cursor lookup and hit-testing
    are not re-implemented per platform. Every rectangle leaving and
    every point arriving is converted between PDF user space (y-up) and
    top-left page space on the Swift side, so a caller works in one
    convention.
  - Kotlin: `PdfScoreHandle` (score handle + geometry handle +
    importer diagnostics, releasing both on `close()`) and
    `PdfDiagnostic`.

- A tiered glyph-classification cascade for PDF import. The importer no
  longer depends on a PDF naming its glyphs the way MuseScore's Bravura
  export does: it extracts the embedded font program and encoding from
  the font dictionary, resolves a simple font's character codes to real
  glyph IDs, and classifies through a glyph-name table before falling
  back to shape matching against rasterized Bravura exemplars. Tier 4
  (shape matching) is **off by default** behind
  `PDFImportOptions.enableShapeMatching`; a per-font music-font gate
  keeps it from firing on text fonts. `RawGlyph` is replaced by the
  format-neutral `GlyphGeometry`, and glyphs are classified at front-end
  emission rather than downstream.

- MuseScore's skyline autoplace, ported as a system layout pass.
  `LayoutShape`, `Skyline` (north/south lines with a staff-line filter)
  and `AutoplaceRules` (distance and ignore tables) replace the four
  per-measure autoplace approximations, and autoplaced element shapes are
  now measured from font metrics.

- Android: transposed notation and playback, with drum staves exposed to
  hosts; count-in (pre-roll) before playback; and the metronome's MIDI is
  now shared, with Android's click rendered from it rather than from a
  parallel implementation.

- A corpus annotation-collision detector under `Tools`, which walks
  system spanners and uses true 2D AABB overlap.

### Fixed

- Layout: a hairpin no longer collides with the dynamic at its own
  start/end tick; a hidden mid-measure voice no longer draws a full-width
  bar; melismas bucket by their own row offset rather than raw Y; SMuFL
  runs are measured by glyph ink rather than the Bravura em box; the
  tempo beat glyph's ink is centred on its origin as `ScoreLayerBuilder`
  draws it; and grace chords are no longer double-shifted.

- PDF import: Tier 2 no longer reads ordinary digits as time-signature
  digits; the classifier cache is keyed by glyph ID as well as codepoint;
  a simple-font text run is placed at its start rather than its end; and
  `GlyphClassifier` gate races and full-Bravura rejection are fixed.

- Android: count-in sounds with the metronome switched off, and the
  metronome plays off a transport instead of firing clicks directly.

## [1.4.0] - 2026-07-25

### Added

- `Part.isVisibleInScore` — MuseScore's `<Part><show>` "hide instrument
  in the main score" flag is now decoded and modelled. It is read
  identically from MuseScore 3 (id-less `<Part>`, `<Staff id="N">`) and
  MuseScore 4 (`<Part id="N">`, id-less `<Staff>`) files, where `<show>`
  sits at the same position as a direct child of `<Part>`; absent or
  `<show>1</show>` decodes as visible. The encoder round-trips it,
  emitting `<show>0</show>` only for hidden parts (matching MuseScore,
  which omits it when visible). The flag is display-only: hosts drive
  the actual hiding through `Score.filtered(hidingStaves:)`, so the part
  stays in the model and in playback and a reader can reveal it.

### Fixed

- `Score.filtered(hidingStaves:)` mishandled brackets that span several
  single-staff parts (e.g. a five-part vocal group under one section
  bracket). It re-spanned brackets within a single part, clamping the
  span to that part's staff count — so hiding a staff below the group
  collapsed the whole bracket onto its anchor staff, and hiding the
  anchor's part dropped the bracket entirely. Bracket survival, span,
  and anchor are now recomputed over the global (flattened) staff order,
  so a cross-part bracket contracts correctly around hidden staves and
  re-anchors onto the first surviving staff when its own anchor is
  hidden. Staff- and part-dropping semantics are unchanged.

## [1.3.0] - 2026-07-24

### Added

- Fall, doit, plop and scoop — MuseScore's `<ChordLine>` — are now
  imported, laid out, drawn and exported. They previously vanished on
  import: the element was not modelled anywhere, so the MSCX decoder's
  permissive skip dropped it silently and nothing downstream could draw
  it. Covers all twelve palette variants (the default curved shapes, the
  straight "slide in/out" forms, and the wavy "rough" forms, which use
  the SMuFL `brassFallRoughShort` / `brassLiftShort` glyphs), on the
  SwiftUI Canvas renderer, the CALayer renderer and the Android draw
  program. `Chord.chordLines` carries them; both the `<Chord>`-level and
  `<Note>`-nested MSCX forms round-trip, including a user-dragged
  `<Path>`. Geometry is ported from MuseScore 4's
  `TLayout::layoutChordLine` and verified against its own PDF output.
  MIDI is deliberately unaffected — MuseScore's SMF export ignores chord
  lines too.
- Chord lines take part in horizontal spacing, mirroring upstream: a
  line widens the gap to its neighbour only when the two shapes
  vertically intersect, and never against a barline.

### Fixed

- `MSCXEncoder`'s chord rebuild in `encodeChord` no longer drops
  chord-attached fields it does not name explicitly.

## [1.2.6] - 2026-07-22

### Fixed

- Staves voiced through SF2 note-on modulators — most visibly
  MuseScore_General's Acoustic Grand Piano — no longer render near-silent on the
  SwiftySynth backend. Bumps swiftysynth 0.1.2 → 0.2.0 and enables
  `SynthesizerSettings.enableModulators`, so the synth applies each region's
  note-on velocity/key modulators (attenuation, filter cutoff/Q, pitch/LFO/
  envelope depths, tune, reverb/chorus sends) once at note start. swiftysynth's
  MeltySynth port had discarded these, collapsing the piano's velocity-crossfade
  layering; the ON-path loudness now matches FluidSynth 3.5.5 within ~0.2 dB.

## [1.2.5] - 2026-07-22

Fixes another defect in the injected-`SynthBackend` playback path introduced in
1.2.0, when live playback moved from AUMIDISynth to SwiftySynth. Hosts on the
built-in AUMIDISynth path were not affected.

### Fixed

- `PlaybackEngine.skip(by:)` now works on the injected `SynthBackend` path. It
  guarded on the AUMIDISynth `sequencer`, which is never built when a backend is
  injected (`play` returns early into `backendPlay`), so every relative seek was
  a silent no-op — a host's seek bar, the lock-screen scrubber
  (`changePlaybackPositionCommand`), and the ±N-second skip buttons were all
  dead. `skip(by:)` now routes its resolved target frame through `seek(to:)` when
  a backend is injected, reusing the same count-in pre-roll drop, loop snap, and
  `currentCursor` update as an absolute seek.

## [1.2.4] - 2026-07-20

### Changed

- `PlaybackEngine.setMasterGain(_:)` no longer caps the gain at 3.0. Negative
  values are still clamped to zero; there is no upper bound. The ceiling was a
  product decision in the wrong layer: how loud playback should be depends on
  the synth backend's output level and on what the host is trying to sound
  like, neither of which the engine can judge. A host calibrating a quiet
  backend against a louder reference can legitimately need more than 3×, and
  the cap left it with no recourse. The downstream peak limiter still prevents
  hard clipping, so the host owns the loudness/limiting trade-off.

## [1.2.3] - 2026-07-20

Fixes four defects in the injected-`SynthBackend` playback path introduced in
1.2.0, when live playback moved from AUMIDISynth to SwiftySynth. Hosts on the
built-in AUMIDISynth path were not affected by any of them.

### Fixed

- Playback now stops when it reaches the end of the score, and a whole-score
  repeat now loops. The cursor poll compared a frame-snapped tick against
  offset-valued boundaries: `SwiftySynthBackend.currentTick` is a
  `PlaybackTimeline.frame(atTime:)` lookup, `frames` carries note onsets only,
  and `frame(atTime:)` clamps to the last one — so the polled tick saturated at
  the final onset while both boundaries (`totalTicks` and the loop end from
  `itemEndTicks`) sit strictly past it. Neither was ever reached, so the engine
  stayed `.playing` forever with the cursor parked on the last note, and a loop
  covering the whole score never wrapped. End-of-score detection now asks the
  transport (`SynthBackend.isAtEnd`) instead of comparing against the timeline,
  and the loop wrap compares in score-space seconds.
- The playback cursor now tracks the audio on scores with repeats or jumps.
  The transport plays the unrolled render (repeats expanded) but its position
  was looked up directly in the notated timeline, so from the second
  measure-play onward the cursor ran a full measure-play ahead, then froze on
  the last frame once the unrolled position passed the notated duration.
- `currentTimeSeconds` / `currentTimeSecondsContinuous` — what a host publishes
  as elapsed playback time — carried the same drift and freeze, and
  `currentTimeSecondsContinuous` was additionally quantized to note onsets
  despite documenting itself as interpolating within a frame. All three backend
  reads now share one derivation from the transport's own clock.
- Playback through the SwiftySynth backend is 6 dB louder.
  `Synthesizer.masterVolume` was left at MeltySynth's C# default of 0.5, so
  every voice was attenuated before the engine's own gain stage. It now runs at
  unity and lets `setMasterGain` own the level.

### Added

- `SynthBackend.isAtEnd`, the transport's own end-of-sequence signal, with a
  default of `false` for backends that cannot report one.
- `PlaybackUnroll.Span` and `.spans` are now public, so an unrolled↔notated
  seconds projection can be built from another module.

## [1.2.2] - 2026-07-20

### Fixed

- Single-note audition through an injected `SynthBackend` (e.g. SwiftySynth)
  now sounds at the correct instrument and volume. A preview drives the synth
  directly rather than through the sequencer, so — unlike playback — it never
  received the mixer's program / channel volume: the async SoundFont load
  leaves the synth's channels at General-MIDI defaults at `prepare` time, and
  a prior playback's sequencer resets them too, so an audition sounded on
  program 0 (piano) at the default volume (near-inaudible for many parts).
  `playPreview` / `previewNoteOn` now re-assert the staff channel's program +
  volume immediately before each note-on.
- An injected-backend audition no longer clicks off its release tail, and a
  prior audition's tail no longer bleeds into the next one. Parking the audio
  engine right after the preview's note-off froze a software synth's render
  thread mid-release; the park is now deferred until the release tail has
  rendered out (a newer preview cancels the pending park). The AUMIDISynth
  path was unaffected and is unchanged.

### Changed

- Bumped the SwiftySynth dependency 0.1.1 → 0.1.2.

## [1.2.1] - 2026-07-19

### Fixed

- Glissandi that cross a measure boundary are now drawn. A glissando on the
  last chord of a measure — whose target is the first note of the next
  measure — was silently dropped, because line emission ran per-measure and
  only paired a note with the next chord *within the same measure*. Glissando
  geometry now resolves in a post-pass (mirroring tie resolution), pairing a
  note with the next chord of its voice across measure — and system —
  boundaries.
- Glissandi that cross a system break render as two legible segments: a
  labelled departure stub at the source note and an arrival stub reaching the
  target note, each held to a bounded staff-relative (pitch-space) slope
  clamped to ±1.5 sp so the line can never plunge across neighbouring staves.

### Added

- Sustained tap-preview API on `PlaybackEngine`: `previewNoteOn(pitch:onStaff:velocity:)`
  starts a held preview note (e.g. a bar press-hold) and `previewNoteOff(pitch:)`
  releases it — distinct from the existing fixed-duration
  `playPreview(noteID:in:duration:velocity:)`. Works on both the built-in
  AUMIDISynth path and an injected `SynthBackend` (e.g. SwiftySynth), and
  correctly interleaves with an in-flight tap preview in either order.
- Asynchronous SoundFont loading in `SwiftySynthBackend`: `prepare(soundfontURL:)`
  now reads + parses the SoundFont (tens to hundreds of MB) off the main actor
  instead of freezing the UI. `SynthBackend` gained `isReady` / `onReadyChanged`
  (with a synchronous-backend default), and `PlaybackEngine` surfaces
  `isPreparingSoundfont` and defers a play requested mid-load until the synth is
  ready. A superseding reload / teardown cancels the prior in-flight load. The
  AUMIDISynth path stays synchronous and always ready.

### Changed

- Bumped the `swiftysynth` dependency to 0.1.1, which bulk-copies the SoundFont
  sample chunk (per-sample read loop → single `memcpy`) — orders of magnitude
  faster to load a large font, especially in unoptimized debug builds.

## [1.1.1] - 2026-07-19

### Added

- Android JNI anchor primitives for freehand annotation: `nativeResolveAnchor`
  (a document-millimetre point → its `ResolvedAnchor`) and
  `nativeAnchorReferencePoint` (batched `[AnchorIdentity]` → `[AnchorRefPoint]`,
  with an `spMm == 0` sentinel per unresolved anchor so the array stays
  positionally aligned), plus their `SheetMusicJNI` Kotlin facade. Thin,
  app-agnostic wrappers over the shipped `SheetMusicLayout.resolveAnchor` /
  `anchorReferencePoint`, mirroring the `nearestCursor` bridge — the affine bake
  stays in the consumer's shared code.

## [1.0.0] - 2026-07-10

First public release.

### Added

- MuseScore `.mscx` / `.mscz` import and export, targeting MuseScore 4
  (default) or MuseScore-3.6.2-flavoured output
  (`MSCXEncoderOptions(targetVersion: .v3)`).
- MusicXML `.musicxml` / `.mxl` import.
- A typed, `Sendable` value-type score model (`SheetMusicCore`) with
  parse diagnostics (`parseWithDiagnostics`).
- Score → Standard MIDI File rendering, verified against MuseScore's own
  `midiexport_tests.cpp` fixtures via semantic-equivalence comparison.
- A pure-geometry layout engine (`SheetMusicLayout`) with a
  `FontMetricsProvider` dependency-injection seam.
- SwiftUI notation viewer (`SheetMusicUI`) with a moving playback cursor,
  and PDF export (`SheetMusicPDF`).
- AVFoundation-backed playback and audio-file export (`SheetMusicAudio`),
  including a configurable count-in / pre-roll click.
- Experimental PDF-score import.
- Android: the Foundation-only subset cross-compiled via the Swift Android
  SDK, plus Kotlin AAR modules for JNI bridging and FluidSynth + Oboe
  playback.

[Unreleased]: https://github.com/jiyimeta/swift-sheet-music/compare/3.0.0...HEAD
[3.0.0]: https://github.com/jiyimeta/swift-sheet-music/compare/2.6.0...3.0.0
[2.1.0]: https://github.com/jiyimeta/swift-sheet-music/compare/2.0.1...2.1.0
[2.0.1]: https://github.com/jiyimeta/swift-sheet-music/compare/2.0.0...2.0.1
[2.0.0]: https://github.com/jiyimeta/swift-sheet-music/compare/1.15.0...2.0.0
[1.13.1]: https://github.com/jiyimeta/swift-sheet-music/compare/1.13.0...1.13.1
[1.13.0]: https://github.com/jiyimeta/swift-sheet-music/compare/1.12.0...1.13.0
[1.12.0]: https://github.com/jiyimeta/swift-sheet-music/compare/1.11.0...1.12.0
[1.11.0]: https://github.com/jiyimeta/swift-sheet-music/compare/1.10.1...1.11.0
[1.10.1]: https://github.com/jiyimeta/swift-sheet-music/compare/1.10.0...1.10.1
[1.10.0]: https://github.com/jiyimeta/swift-sheet-music/compare/1.9.0...1.10.0
[1.9.0]: https://github.com/jiyimeta/swift-sheet-music/compare/1.8.0...1.9.0
[1.8.0]: https://github.com/jiyimeta/swift-sheet-music/compare/1.7.0...1.8.0
[1.7.0]: https://github.com/jiyimeta/swift-sheet-music/compare/1.6.0...1.7.0
[1.6.0]: https://github.com/jiyimeta/swift-sheet-music/compare/1.5.1...1.6.0
[1.5.1]: https://github.com/jiyimeta/swift-sheet-music/compare/1.5.0...1.5.1
[1.5.0]: https://github.com/jiyimeta/swift-sheet-music/compare/1.4.0...1.5.0
[1.4.0]: https://github.com/jiyimeta/swift-sheet-music/compare/1.3.0...1.4.0
[1.3.0]: https://github.com/jiyimeta/swift-sheet-music/compare/1.2.6...1.3.0
[1.2.6]: https://github.com/jiyimeta/swift-sheet-music/compare/1.2.5...1.2.6
[1.2.5]: https://github.com/jiyimeta/swift-sheet-music/compare/1.2.4...1.2.5
[1.2.4]: https://github.com/jiyimeta/swift-sheet-music/compare/1.2.3...1.2.4
[1.2.3]: https://github.com/jiyimeta/swift-sheet-music/compare/v1.2.2...1.2.3
[1.2.2]: https://github.com/jiyimeta/swift-sheet-music/compare/v1.2.1...v1.2.2
[1.2.1]: https://github.com/jiyimeta/swift-sheet-music/compare/v1.2.0...v1.2.1
[1.1.1]: https://github.com/jiyimeta/swift-sheet-music/releases/tag/v1.1.1
[1.0.0]: https://github.com/jiyimeta/swift-sheet-music/releases/tag/v1.0.0
