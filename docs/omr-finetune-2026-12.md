# OMR detector fine-tune, December 2026 — the plan fixed before training

Written before the first training step, so a result cannot move the bar it is judged by. Every number below that
is a limit or a threshold was set here; measurements are recorded under "Results" as they arrive.

## Why fine-tune, and from what

- The shipped detector is **run6** (`run6-clefctx/checkpoint_last.pt`, the bundled `model.json` names it), trained
  on ~9300 synthetic pages: coverage families, textures and clef contexts in eight faces, clean and degraded.
- Those datasets were deleted in September; regenerating them is about 51 GB and is out of budget. A fresh model
  is therefore not an option at the scale that made run6. Fine-tuning run6 is: its weights load, strict, into
  the current `SymbolNet` (62 classes, 568,996 parameters).
- What run6 never saw is the owner's kind of score: multi-part pop arrangements with lyrics, chord symbols, tempo
  marks and text. The fine-tune adds renders of those, and keeps synthetic renders as rehearsal so the rare
  classes the real scores lack are not forgotten.

## Data

- **Real scores**: the owner's corpus grouped by song (`generate/score_groups.py`: same bytes, same normalized
  name or name prefix, or melody-interval Jaccard >= 0.5). 674 files, 443 groups, split by group 70/10/20 with
  seed 20261217: 306 train, 43 val, 94 test groups. One representative per group (most melody notes) is rendered
  by MuseScore 4, the groups spread over four faces (Leland, Bravura, MScore, Petaluma) by a hash of the copy
  name. **Test groups are never rendered for training**; `train.py --split-map` pins every real page to its
  group's split.
- **Rehearsal**: `gen_coverage` (28 sources), plus textures and clef contexts, in all eight ms4 faces, split by
  page hash as before.
- **Degraded copies** through `generate/profiles/scanner.toml` (`build_dataset freeze`) for the first two pages of
  every rehearsal render and of every render in ONE real-score face bucket (MScore), about 800 pages. The renders
  came to 5058 real pages (about 15 a score) and 903 rehearsal pages, and run6's degraded prep root cost 1.16 MB
  a page (5.4 GB for 4637 pages), so degrading every page would take the whole storage budget twice over. The
  subset is hard-linked into its own root (no extra space) and frozen there. Every train tile is still
  photometrically augmented, which on 2026-08-28 moved held-out degraded recall 0.8530 -> 0.9732 on a corruption
  never trained on.
- **Ignore regions**: label glyphs outside the vocabulary (`unknown*`) and `restOther` are written as
  `ignore_regions_px`; the heatmap loss skips them instead of learning them as background.

## Budgets

- **Storage**: everything under `ft-data/`, at most 3.5 GiB for the whole fine-tune (renders, labels, prep roots,
  checkpoints), monitored by `run_bounded.py` with an 8 GiB free-space floor. Raw renders may be deleted once
  their prep roots exist; they are regenerable.
- **Compute**: at most 4 hours of MPS training wall clock for the run that is compared, and one pilot epoch
  before it to size the schedule.

## Schedule

- Init from run6 `checkpoint_last.pt`; AdamW, lr 3e-4 (a third of run6's), cosine to 0, photometric
  augmentation, tile 384 / overlap 64, batch 16, seed 20261217.
- `--samples-per-epoch` pinned so the epoch count, not the pool size, sets the step count; the value is chosen
  from the pilot epoch's wall clock to fit the compute budget.
- Both `checkpoint.pt` (best val loss) and `checkpoint_last.pt` are kept; val loss has misled checkpoint selection
  before (Training/README, "selecting the checkpoint on val loss was wrong"), so the candidate is chosen on the
  metrics below, not on val loss.

## Metrics, and what decides

Measured for run6 and for the candidate on **the same binary**, only the model root differing:

1. **Detector seam on held-out pages** (`OMR_DETECT_EVAL`): recall, precision, origin error — on real-score val
   pages, and on rehearsal val pages (the forgetting check).
2. **End to end, full-note** (`MSCZGroundTruthEvalHarness`, `[mscz-full]` rows): strict F1 of (onset, pitch,
   value) over every chord note and voice, failed files in the denominator, on the owner's own exported PDFs
   through the 300 dpi scan path. Files whose vector reading is below 0.8 F1 are a PDF/MSCZ mismatch and are
   reported apart.

Decided on val; reported once on test:

- **Adopt** the candidate only if, on val groups, raster full-note micro F1 improves by at least 1.0 point, and
  rehearsal-val detector recall drops by no more than 0.5 point. Every file whose F1 drops by 5 points or more is
  explained before adoption.
- **Stop training early** if real-val detector recall has not improved over run6 after two epochs.
- The test-group numbers are run once, for the candidate that val selected, and reported as they come out.

Adoption here means a model offered to the owner for the next folino release, with a side-by-side of the
original score and both readings; nothing ships without the owner's go.

## Results

### Data as built (2026-12-17)

| Prep root | Pages | Glyphs | Ignore regions |
| --- | --- | --- | --- |
| real-Leland / Bravura / Petaluma / MScore | 1161 / 1168 / 1322 / 1404 | 284k / 295k / 319k / 370k | 1965 / 1518 / 1867 / 1963 |
| real-MScore degraded (first two pages a render) | 164 | 37k | 285 |
| rehearsal | 903 | 136k | 0 |
| rehearsal degraded, two shards | 241 + 247 | 40k + 39k | 0 |

Train 5679 pages (195,032 tiles), val 765 pages (26,463 tiles); the 166 test pages are rehearsal pages by page hash
(real test groups were never rendered). Prep failures 0 in every root. Departures from the Data section, decided
before training: the degraded rehearsal subset was frozen in two render shards, because a degraded raw page
costs ~3.5 MB (noise does not compress) and all 489 at once hit the 3.5 GiB budget; eight continuous-view MScore
pages over 60 MP were left out of the degraded subset (PIL refuses past 179 MP). Peak under `ft-data/`
3.17 GB, 2.28 GB after the train raw renders were deleted.

### run6, the baseline (exported through the same path as a candidate, `OMR_MODEL_ROOT`)

- Detector seam, real val renders (41 renders, 608 pages): recall 0.9692, precision 0.9917, origin error
  0.0356 sp.
- Detector seam, rehearsal val pages (73): recall 0.8716, precision 0.8595. The adoption floor is therefore
  recall 0.8666.
- Full-note, val groups (67 scores with a PDF twin; 10 below 0.8 vector F1 are reported apart): raster micro F1
  0.7925 over all, **0.8380 over the 57 clean ones** (macro 0.8369); vector 0.9221 / 0.9702. The adoption bar is
  therefore clean raster micro F1 0.8480.
- Pilot epoch (100,000 tiles, then the 26,463-tile val pass): 1535 s, val loss 0.277. The compared run was sized
  from it at 8 epochs of 100,000 tiles (about 3.4 h).
- First attempt at the compared run, 2026-12-17: paused at 20:50 at the owner's request (memory and CPU were
  needed for other work), still inside epoch 0, and killed at 00:15 by `run_bounded.py`'s 8 GiB free-space floor
  while paused — swap grew under the memory pressure (8 of 9 GB in use) and took the free space down, though
  `ft-data/` itself had not grown. No epoch had finished, so nothing carried over. `train.py` gained
  `--stop-after N` and `--resume` so a run can be split across sessions and survive such a kill at the cost of at
  most one epoch; with `--workers 0` a resumed run equals the uninterrupted one bit for bit (tested), with workers
  the restarted workers draw fresh augmentation seeds. The compute budget counts training wall clock only, summed
  over the sessions.
- The five continuous-view pages that read empty before the normalization view all read now: full-note raster F1
  0.899, 0.795, 0.784, 0.787, and 0.001 for 私らしく生きてみたい, whose own vector reading is 0.39 (a PDF/MSCZ
  mismatch).

### ft8, the compared run (2026-12-18)

- Trained 8 epochs of 100,000 tiles from run6, as planned, in three sessions: epoch 0 with 8 loader workers
  (1902 s); stopped right after it and resumed with 4 workers because the machine's memory was short (the run's
  footprint went from 14 GB to 11 GB, the epoch time from about 1900 s to about 2000 s); killed once more at 13:04
  two minutes into epoch 7 by the free-space floor (an outside dip to 4.3 GB free; `ft-data/` peaked at 2.30 GB)
  and resumed. Epoch times 1805–2746 s, **16,786 s in all: about 4.7 h, over the 4 h compute budget** by about
  40 minutes — the pilot's 1535 s epoch was measured on a quiet machine; this run shared it with other work, and
  spent part of epoch 4 on battery with the lid shut. Val loss 0.2725 after epoch 0, best 0.2673 after epoch 6,
  0.2754 after epoch 7; the candidate is `checkpoint_last.pt` (epoch 7), per the plan.
- Early-stop check after epoch 1: real-val recall 0.9743 against run6's 0.9692 — improved, so training went on.
- **Detector seam, epoch 7** (same binary, `OMR_MODEL_ROOT` = `ft-models/ft8-e7`):
  - real val renders (608 pages): recall **0.9767** (run6 0.9692), precision 0.9920 (0.9917), origin error 0.0254
    (0.0356);
  - rehearsal val pages (73): recall **0.9526** (run6 0.8716; floor 0.8666), precision 0.9771 (0.8595) — no
    forgetting on what run6 was trained on.
- **Full-note, val groups, clean 57**: raster micro F1 **0.8174 against run6's 0.8380 (−2.1 points)**; macro
  0.8249 (0.8369). The candidate misses the adoption bar (0.8480) and is **not adopted**. Over all 67: 0.7763
  (0.7925). Order-free note recall (bag) rose, 0.9561 against 0.9447; onset recall fell, 0.8331 against 0.8554.
- Files that moved by 5 points or more: four better (BGM_20250522, ニコニコ動画流星群（仮）v1.6, 未来へ, 花瓶の花) and
  two worse, both versions of one song — Now_Is_the_Time_plus2 0.709 → 0.097 and アイデア#1594 0.747 → 0.103.
  Explained: on page 1 the candidate reads the tempo mark's note (♩ = 124, above the first staff, level with the
  time signature) as a quarter note at pitch 72, placed before the first measure's content in that one staff;
  the reading gains a leading measure (127 → 128) and every later onset in all six parts shifts by it. Per page,
  run6 reads 761 staff measures (one missing on page 3, which the score assembly absorbs) and the candidate 763
  (page 3 fixed, one extra on page 1). Painting the tempo mark out of page 1 and reading it again gives 90 staff
  measures with either model — the right count. Cause in training: `metNoteQuarterUp` and the other tempo-mark
  notes are written as ignore regions (`prep.PrepPage.ignore_regions`), so the fine-tune on the owner's scores,
  where nearly every first page carries one, never penalized a notehead prediction on them. run6 was not taught
  them either way — its synthetic pages carry no tempo marks (none in the 176 rehearsal pages' labels) — it simply
  did not fire on them. The detector seam cannot see this — a prediction inside an ignore region counts neither
  way.
- Not a measurement result, and not used for the decision: without those two files the paired clean F1 would be
  0.8444 → 0.8592. The test groups were not run, since val selected no candidate.
