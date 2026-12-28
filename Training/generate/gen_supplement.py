"""The 2026-12 supplement: three detector gaps the epoch-7 model showed on the real val/test corpus that more of the
existing data cannot close, each answered by the scores that put the missing ink in front of the model.

- `sup_g8va_*` -- the treble 8va clef as a full-size, system-start clef among ordinary staves. The real training
  corpus has none (0 of 4 faces carry one; `clefG8vb` has thousands), and the synthetic ones are mostly cue-size
  mid-bar changes (`gen_coverage.cov_clef_changes`) or the eight sources `gen_clefctx` draws, where `G8va` is one
  clef in twelve. Measured: `せいみつ_マリーゴールド(10)` reads two of its three systems' `G8va` as `clefG15ma` and
  falls from 100 to 14.7 full-note. The same scores as `gen_clefctx`, under a prior that makes `G8va` the octave clef
  a staff most often carries; the two-octave clefs stay out, so the supplement adds no weight to the sibling it is
  confused with.
- `sup_smallflag_*` -- eighth and sixteenth flags on a small staff (70% spatium) beside a full-size one. The
  classifier misses those flags on the corpus' small staves (staff space 3.3-3.4 pt), and the importer then reads
  the flag's thick end as a stray beam fragment: about 250 notes over val+test.
- `sup_color_*` -- noteheads painted in light colors. Gray-scaling turns them into pale heads (an orange
  (255,170,0) head has luminance 0.69) whose scores split across black / half / x and never reach the threshold:
  867 colored notes over four val/test songs, every one of them lost on the raster side.

Written as `.mscx` files for `build_dataset generate --extra-sources`, so the supplement renders as a root of its own
next to the existing ones without re-rendering them (`python -m generate.gen_supplement --seed S --out DIR`).
Deterministic per seed.
"""
from __future__ import annotations

import argparse
from pathlib import Path

import numpy as np

from generate import gen_clefctx
from generate.gen_texture import _DIATONIC_PITCHES, _walk_measure
from generate.mscx_builder import PartSpec, clef_change, mscx_document, natural_chord, rest, time_sig

#: Sources per family. Each renders once per face (8 faces at `--per-face 1`).
G8VA_SOURCES = 12
SMALL_FLAG_SOURCES = 4
COLOR_SOURCES = 4

#: Bars per small-flag and color source: two pages or so at the default spatium range.
_BARS = 12

#: `sup_g8va` clef prior: plain clefs stay the majority neighbour (as in `gen_clefctx`), `G8va` takes most of the
#: rest, and the octave clefs real scores do carry fill the remainder so `G8va` is not the only non-plain shape.
_G8VA_SHARE = 0.35
_OTHER_COMMON = ["G8vb", "F8va", "F8vb", "C3"]

#: Note colors for `sup_color`, as `(r, g, b)`. Mostly light ones -- the failure is a head paler than half gray --
#: with two darker hues so a colored head is not always a pale one.
COLORS = [
    (255, 170, 0),    # orange, luminance 0.69: the measured case
    (160, 160, 160),  # light gray, 0.63
    (128, 128, 128),  # gray, 0.50
    (255, 105, 180),  # pink, 0.62
    (100, 180, 255),  # light blue, 0.66
    (220, 200, 0),    # yellow, 0.73
    (0, 120, 255),    # blue, 0.40
    (230, 0, 0),      # red, 0.27
]
_COLOR_SHARE = 0.6


def _draw_g8va_heavy(rng) -> str:
    roll = rng.random()
    if roll < gen_clefctx._PLAIN_SHARE:
        return str(rng.choice(gen_clefctx._PLAIN))
    if roll < gen_clefctx._PLAIN_SHARE + _G8VA_SHARE:
        return "G8va"
    return str(rng.choice(_OTHER_COMMON))


def g8va_sources(seed: int, count: int = G8VA_SOURCES) -> list[tuple[str, str]]:
    return gen_clefctx.clefctx_sources(seed, count, draw_clef=_draw_g8va_heavy, prefix="sup_g8va")


def _walk(rng, idx: int, low: int, high: int) -> int:
    return int(np.clip(idx + int(rng.integers(-3, 4)), low, high))


def _flag_bar(rng, idx: int, low: int, high: int, first: bool) -> tuple[str, int]:
    """One 4/4 bar of unbeamed eighths and sixteenths (16 ticks of a sixteenth), so every note draws a flag. The
    walk spans the staff, so stems go both ways."""
    body = [time_sig(4, 4)] if first else []
    ticks = 0
    while ticks < 16:
        duration, length = ("eighth", 2) if 16 - ticks >= 2 and rng.random() < 0.55 else ("16th", 1)
        idx = _walk(rng, idx, low, high)
        body.append(natural_chord(_DIATONIC_PITCHES[idx], duration=duration, no_beam=True))
        ticks += length
    return "\n".join(body), idx


def _plain_bar(rng, idx: int, low: int, high: int, first: bool, color_share: float = 0.0) -> tuple[str, int]:
    """One 4/4 bar of quarters, halves and beamed eighths; each note colored with probability `color_share`."""
    body = [time_sig(4, 4)] if first else []
    ticks = 0
    while ticks < 16:
        choices = [("half", 8), ("quarter", 4), ("eighth", 2)]
        duration, length = choices[int(rng.integers(0, 3))]
        if length > 16 - ticks:
            duration, length = ("quarter", 4) if 16 - ticks >= 4 else ("eighth", 2)
        idx = _walk(rng, idx, low, high)
        if rng.random() < 0.06:
            body.append(rest(duration))
        else:
            color = COLORS[int(rng.integers(0, len(COLORS)))] if rng.random() < color_share else None
            body.append(natural_chord(_DIATONIC_PITCHES[idx], duration=duration, color=color))
        ticks += length
    return "\n".join(body), idx


def _range(base: int) -> tuple[int, int, int]:
    """Index range of the diatonic pitches within a ninth either side of `base`, and `base`'s own index."""
    idx = _DIATONIC_PITCHES.index(base)
    return idx, max(0, idx - 5), min(len(_DIATONIC_PITCHES) - 1, idx + 5)


def _measures(rng, base: int, bar) -> list[str]:
    idx, low, high = _range(base)
    out = []
    for m in range(_BARS):
        body, idx = bar(rng, idx, low, high, m == 0)
        out.append(body)
    return out


def small_flag_sources(seed: int, count: int = SMALL_FLAG_SOURCES) -> list[tuple[str, str]]:
    """A small treble staff of flagged notes above a full-size staff of ordinary ones -- a vocal line over its
    accompaniment, the layout the corpus' small staves come from."""
    child_seeds = np.random.default_rng(seed + 1).integers(0, 2**32, size=count)
    sources = []
    for i in range(count):
        rng = np.random.default_rng(int(child_seeds[i]))
        lower_clef, lower_base = ("F", 50) if rng.random() < 0.5 else ("G", 72)
        parts = [
            PartSpec(name="Voice", small=True, measures=_measures(rng, 72, _flag_bar)),
            PartSpec(name="Piano", clef=lower_clef, measures=_measures(rng, lower_base, _plain_bar)),
        ]
        sources.append((f"sup_smallflag_{i:04d}", mscx_document(parts)))
    return sources


def color_sources(seed: int, count: int = COLOR_SOURCES) -> list[tuple[str, str]]:
    """Two or three ordinary staves whose notes are colored more often than not."""
    child_seeds = np.random.default_rng(seed + 2).integers(0, 2**32, size=count)
    sources = []
    for i in range(count):
        rng = np.random.default_rng(int(child_seeds[i]))
        staves = [("G", 72), ("G", 72), ("F", 50)][: int(rng.integers(2, 4))]

        def colored(rng, idx, low, high, first):
            return _plain_bar(rng, idx, low, high, first, color_share=_COLOR_SHARE)

        parts = [PartSpec(name=f"Part {n + 1}", clef=clef, measures=_measures(rng, base, colored))
                 for n, (clef, base) in enumerate(staves)]
        sources.append((f"sup_color_{i:04d}", mscx_document(parts)))
    return sources


#: Sources in the mid-system clef family (`--family midclef`, 2026-12-26).
MIDCLEF_SOURCES = 16

#: `sup_midclef` staff-default prior. `G8vb` leads: the measured failure is a small mid-system `G8vb` read as
#: `clefG15mb`. The two-octave clefs stay out entirely, as in `sup_g8va`, so the family adds no weight to the sibling
#: the small `G8vb` is confused with.
_MIDCLEF_DEFAULTS = [("G8vb", 0.35), ("G", 0.25), ("F", 0.15), ("G8va", 0.1), ("F8vb", 0.05), ("F8va", 0.05),
                     ("C3", 0.05)]
#: The clef a staff changes to and back from. Each default's partners are the clefs real scores switch it with.
_MIDCLEF_PARTNERS = {
    "G8vb": ["G", "G", "G8va", "F"], "G": ["G8vb", "G8vb", "G8va", "F"], "F": ["G", "G8vb", "F8vb"],
    "G8va": ["G", "G8vb"], "F8vb": ["F", "G8vb"], "F8va": ["F", "G"], "C3": ["G", "F"],
}


def _draw_weighted(rng, table: list[tuple[str, float]]) -> str:
    tokens = [token for token, _ in table]
    weights = np.array([weight for _, weight in table])
    return str(rng.choice(tokens, p=weights / weights.sum()))


def _changing_staff(rng, clef: str, n_measures: int) -> list[str]:
    """A staff that leaves its default clef for a partner and comes back every two to four bars, so the clef in force
    is restated small at a barline in mid-system -- the courtesy clef MuseScore draws before the bar a change starts.
    Notes follow the clef in force, so the staff reads like a real part changing register."""
    partner = str(rng.choice(_MIDCLEF_PARTNERS[clef]))
    current = clef
    next_change = int(rng.integers(2, 5))
    measures = []
    for m in range(n_measures):
        prefix = ""
        if m == next_change:
            current = partner if current == clef else clef
            prefix = clef_change(current) + "\n"
            next_change = m + int(rng.integers(2, 5))
        body = _walk_measure(rng, gen_clefctx.CLEF_BASES[current], False, m == 0)
        measures.append(prefix + body)
    return measures


def midclef_sources(seed: int, count: int = MIDCLEF_SOURCES) -> list[tuple[str, str]]:
    """Multi-part scores in which most staves change clef in mid-system and change back, `G8vb` the clef most often
    restated. Unchanging staves stay the neighbours (one in three), as in `gen_clefctx`."""
    child_seeds = np.random.default_rng(seed + 3).integers(0, 2**32, size=count)
    sources = []
    for i in range(count):
        rng = np.random.default_rng(int(child_seeds[i]))
        n_measures = int(rng.integers(12, 21))
        n_parts = int(rng.integers(2, 7))
        names = list(rng.permutation(gen_clefctx._PART_NAMES)[:n_parts])
        parts = []
        for name in names:
            clef = _draw_weighted(rng, _MIDCLEF_DEFAULTS)
            if rng.random() < 2 / 3:
                measures = _changing_staff(rng, clef, n_measures)
            else:
                measures = gen_clefctx._staff_measures(rng, clef, n_measures)
            parts.append(PartSpec(name=str(name), clef=clef, measures=measures))
        sources.append((f"sup_midclef_{i:04d}", mscx_document(parts)))
    return sources


def supplement_sources(seed: int) -> list[tuple[str, str]]:
    return g8va_sources(seed) + small_flag_sources(seed) + color_sources(seed)


#: `--family` choices. `all` is the 2026-12-24 supplement, unchanged; `midclef` writes only the 2026-12-26 family, as a
#: root of its own so the earlier root is not re-rendered.
FAMILIES = {"all": supplement_sources, "midclef": midclef_sources}


def main(argv=None) -> int:
    parser = argparse.ArgumentParser(description=__doc__.splitlines()[0])
    parser.add_argument("--seed", type=int, required=True)
    parser.add_argument("--out", type=Path, required=True)
    parser.add_argument("--family", choices=sorted(FAMILIES), default="all")
    args = parser.parse_args(argv)
    args.out.mkdir(parents=True, exist_ok=True)
    sources = FAMILIES[args.family](args.seed)
    for source_id, text in sources:
        (args.out / f"{source_id}.mscx").write_text(text, encoding="utf-8")
    print(f"wrote {len(sources)} sources to {args.out}")
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
