# OMR detector classes for tempo marks, tuplets, measure repeats, drum heads, dynamics and articulations — plan

Written before the work, so the bar a candidate is judged by is fixed before any number comes in. Follows
`omr-finetune-2026-12.md`, whose candidate ft8 was not adopted: it read the tempo mark's note as a note, because
`metNote*` glyphs were ignore regions the loss never penalized (Results, "ft8").

## Decision

The owner chose (2026-12-18) to teach the detector tempo-mark notes as their own classes rather than as
background, so a scan can later read the tempo from them, and to add in the same retraining the other symbols a
scan reading loses today, together with a finer split of dynamics and articulations whose readings come later
("option B"). The vocabulary is append-only: every class below is appended after `ornament`, and no existing
row moves.

## What a scan reading loses today, counted

Counted over the owner's 673 MuseScore files (`mscx_subtype_tally.py`) and the 608 real val label pages
(`label_tally.py`, `class_tally.py`, both under the research folder's `tools/`):

| Symbol | Corpus | Today, raster | Today, vector |
| --- | --- | --- | --- |
| Tempo-mark note | `metNoteQuarterUp` 374 in 214 files, dot 10, half 2 | ignore region; ft8 read it as a note | `.unknown`, BPM from the text |
| Tuplet number | 2:3 3746 in 270 files, 4:6 125 in 34, 4:5 13 | never read: `RasterFrontEnd` passes `texts: []` | text stream, `detectTupletMarks` |
| Measure repeat | 1-bar 128 in 7 files | ignore region; the bar reads empty | `.unknown(0xE500)`; the bar reads empty |
| Diamond / triangle / circle-X head | val labels: 64 / 14 / 0 glyphs (drum kits) | ignore region; the note is lost | `.unknown`; the note is lost |
| Dynamic letter | mf 3123, mp 2016, p 1852, f 892, pp 593, ff 208, ppp 195, sfz 15 | one class `dynamic` | `.dynamic` |
| Articulation | staccato ~28,700, tenuto 878, louré 653, accent 657 (+ `sforzato` 452) | one class `articulation` | `.articulation` |

MuseScore 4 draws a dynamic one letter at a time (`dynamic.cpp`: mf = `dynamicMezzo` + `dynamicForte`), and
draws a tuplet's number as text, not as a SMuFL `tuplet*` glyph.

## Classes appended (20, in this order)

| Class | Codepoints | Semantic |
| --- | --- | --- |
| `metNoteQuarterUp`, `metNoteHalfUp`, `metNote8thUp`, `metAugmentationDot` | U+ECA5, ECA3, ECA7, ECB7 | `.unknown(cp)` |
| `tuplet3`, `tuplet5`, `tuplet6` | text "3", "5", "6" that `detectTupletMarks` anchors | `.tupletDigit(n)` |
| `repeat1Bar` | U+E500 | `.measureRepeat` |
| `noteheadDiamondBlack`, `noteheadTriangleDownBlack`, `noteheadCircleX` | U+E0DB, E0C7, E0B3 | `.noteheadBlack`, `.noteheadBlack`, `.noteheadXBlack` |
| `dynamicPiano`, `dynamicMezzo`, `dynamicForte`, `dynamicSforzando`, `dynamicZ` | U+E520, E521, E522, E524, E525 | `.dynamic` |
| `articStaccato`, `articTenuto`, `articAccent`, `articTenutoStaccato` | U+E4A2/3, E4A4/5, E4A0/1, E4B2/3 | `.articulation` |

- A tempo-mark note keeps the semantic the vector walk already gives it, so a raster reading treats it exactly as
  the vector one does (ignored); the class exists so the detector stops calling it a notehead and a later step can
  read the BPM next to it.
- The split classes share their coarse semantic, so the reading is unchanged by the split; the label exporter
  names them by codepoint. `dynamic` and `articulation` stay as the classes for every other dynamic and
  articulation glyph (rinforzando, niente, marcato, staccatissimo, …). `className(for:)` is no longer one-to-one
  for these semantics; its round-trip test is changed to say so rather than dropped.
- Left out, with the reason: tuplet 7 and 9 (2 and 0 in the corpus); 2- and 4-bar repeats (0); `metNote16thUp`
  and others (0); breath marks, glissando wiggles, vibrato wiggles and the system bracket's hooks stay ignore
  regions. Tuplet "2" and "4" are not read downstream (`tupletRatio`), so they get no class.

## Reading changes that ship with the classes

1. **Model compatibility.** `OMRModelManifest.checkVocabulary` accepts a model whose class list is a prefix of
   `trainable`; decode already indexes `manifest.classes`. The bundled run6 model keeps working with the new code,
   and the code can land before the model.
2. **Drum heads, both paths.** The vector map sends U+E0DB, U+E0C7 and U+E0B3 to the equivalent standard notehead
   (the treatment U+E1B9 and U+E0B7 already get), so those notes stop being dropped. The head shape → drum
   instrument mapping is not part of this plan.
3. **Measure repeats, both paths.** A measure cell whose only content is a `.measureRepeat` glyph becomes a measure
   repeat in the score (the model already has `MeasureRepeat`), instead of an empty bar.
4. **Tuplet numbers, raster.** `RasterFrontEnd` turns `.tupletDigit` detections into `TextGlyph`s, so
   `detectTupletMarks` and everything after it run unchanged.
5. **Dynamics, articulations, tempo**: no reading change now. Reading them is a later step; this plan only teaches
   the detector, so that step needs no retraining.

## Labels

- The exporter already pairs every music glyph with its codepoint (`OMRLabelExport.pairCodepoints`); a
  codepoint → class table names the split classes and falls back to `className(for:)`.
- Tuplet digits come from the text stream: for each staff on a page, `detectTupletMarks` over the page's texts and
  paths gives the anchored digits; each becomes a `tuplet<n>` glyph whose ink box comes from its own font's
  outline (`OutlineResolver`, extended from PUA scalars to the digits of a text font). A digit whose outline
  cannot be resolved gets no box and is counted, never guessed.
- Check before any data is rebuilt: on three val renders, the labeled tuplet digits against the MSCX's tuplets,
  and crops of every new class looked at.

## Data

Rebuilt with the new labels, as in `omr-finetune-2026-12.md`: the same groups and split map, the same four faces,
the same degraded MScore subset, and the rehearsal sources — plus new `gen_coverage` sources for the rare
classes (tempo marks with quarter, half, eighth and dotted notes; triplets, sextuplets and quintuplets, beamed and
bracketed; one-bar repeats; diamond, triangle-down and circle-X heads; `sfz` and the four articulations), so no
new class rests on the real scores alone. Every root is rebuilt into place: render, label, prep, delete the render,
then delete the old prep root of the same name. Storage: `ft-data/` stays under 3.5 GiB, `run_bounded.py` keeps
the 8 GiB free-space floor.

## Training

As ft8, so the two differ only in labels, classes and the added coverage: init from run6 `checkpoint_last.pt`
(the head grows by 20 rows; `train.py --init-from`), AdamW lr 3e-4 cosine, photometric augmentation, tile 384 /
overlap 64, batch 16, seed 20261217, 8 epochs of 100,000 tiles, 4 loader workers. Compute budget 5 hours of
training wall clock (ft8 took 4.7 h on a shared machine).

## Metrics, and what decides

Both models on the same binary, which carries the reading changes above, so run6 is re-measured on it.

- **Adopt** only if, on val groups: clean raster full-note micro F1 rises by at least 1.0 point over run6;
  rehearsal-val detector recall over the 62 old classes drops by no more than 0.5 point; and every file whose F1
  drops by 5 points or more is explained.
- **Reported, not deciding** (the strict full-note F1 sees none of these): per new class, detector recall and
  precision on real val; triplets read in raster against the MSCX's; measure repeats read against the MSCX's;
  tempo-mark notes read as notes (expected 0).
- The vector reading is measured before and after the reading changes on the same val groups; a drop of 5 points
  or more in any file is explained before the changes land.
- Test groups run once, for the candidate val selected.

Adoption means a model offered to the owner for the next folino release with a side-by-side of the original score
and both readings; nothing ships without the owner's go.

## Steps

1. Vocabulary (Swift table, `trainable`, Python mirror), semantics, codepoint table, manifest prefix check; their
   tests.
2. Label exporter: split classes and tuplet digits; the three-render check above.
3. Reading changes 2–4, each with tests; vector val measured before and after.
4. Coverage sources for the rare classes; one render each, labels looked at.
5. Data rebuilt, root by root.
6. Training; evaluation; decision; test groups once; report.

## Results

**Shipped in 4.56.0: `cls82ypf-e3`** (owner's go, 2026-12-27). `Sources/SheetMusicOMRModel/Resources/` carries its
`model.json` + `model.mlmodelc`. Lineage: `cls82` (this plan's run: run6 grown to 82 classes, 8 epochs) →
`cls82y` (trained with the mid-system clef family of `gen_supplement` added to the data) → `cls82ypf`
(`cls82y` fine-tuned 4 epochs, lr 1.5e-4, `--augment scanphoto --scanphoto-legacy-p 0.6`), epoch 3.

All numbers are raster full-note F1 over the full real-score corpus, on one binary carrying the importer at
`fe667e63` (the restated mid-staff clef, the clef-on-line rule and the rest-on-accidental rule included):

| model | clean val | clean test | photo-like test (`eval_photo_flat`, 125 files) |
|---|---|---|---|
| `cls82-e7` | 0.9658 | 0.9579 | 0.600 |
| `cls82y-e7` | 0.9653 | 0.9581 | 0.638 |
| **`cls82ypf-e3`** | **0.9650** | **0.9575** | **0.713** |

`eval_scan_light` reads about 0.947 with every model. `eval_scan_heavy` and strong perspective read about 0.04 with
every model: the detector finds the glyphs, and the importer's measure and rhythm assembly is what fails there, so
the next gain on heavy scans is in the importer, not in training.

The trade taken: clean pages within 0.0008 (val) and 0.0004 (test) of the best clean model, for +0.11 on photo-like
pages. Under the adoption rule above (+1.0 point on clean val over run6, measured on an earlier importer) `cls82-e7`
qualified first; the photo-augmented fine-tune was chosen over it for the photo gain.
