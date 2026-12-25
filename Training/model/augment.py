"""Photometric augmentation for the detector's training tiles.

Why this module exists: `Training/model/` had **no augmentation of any
kind**, and `run1` was fitted on the clean prep root only. The two
symptoms line up with that exactly — overfitting from epoch 1 (train loss
falls 11x while val rises monotonically), and a degraded-set recall of
0.6676 against a clean 0.9657 on a corruption the model had never seen one
example of.

**Photometric only, deliberately.** Every op here is a per-pixel or
per-neighbourhood intensity change: it moves no glyph, so the heatmap /
offset / geom / mask targets `SymbolTiles.__getitem__` builds stay exactly
correct. A geometric augmentation (rotation, scale, shear) would have to
transform those four target planes as well, and a mismatch there does not
crash — it silently trains the geometry heads against the wrong answer,
which is the failure mode this program has already paid for twice. That is
a separate change with its own gate, not a parameter of this one.

**Broader than the eval corruption, on purpose.** The frozen eval set is
degraded by `generate/profiles/scanner.toml`. If training reproduced those
exact parameters, a degraded-set improvement would partly measure
"trained on the test transform". The ranges below are wider and are not
read from that profile.

`ScanPhotoAugment` (`--augment scanphoto`) extends the same idea toward
scanned pages and phone photos: paper/ink tone, uneven lighting and
shadows, morphology, motion blur, low-resolution capture, show-through,
binarization and JPEG — still intensity-only, and still label-safe.

Reproducibility: every op draws from a caller-supplied `random.Random`, so
a run is reproducible for a fixed (seed, worker count). It is NOT
reproducible across different `--workers` values, because which worker
draws which tile changes — that is the same caveat any stochastic
augmentation carries, and `--workers 0` removes it.
"""

from __future__ import annotations

import io
import random
from dataclasses import dataclass

import numpy as np
from PIL import Image
from scipy.ndimage import (correlate, gaussian_filter, grey_dilation, grey_erosion,
                           maximum_filter)


@dataclass(frozen=True)
class PhotometricAugment:
    """Probabilities and ranges for the five ops, all independent.

    A probability of 0 disables its op, so a configuration of all zeros is
    the identity — which `test_a_zero_probability_config_is_the_identity`
    pins, since that is the property an `--augment none` run relies on.
    """

    #: gain/bias about mid-grey: `clip(gain * (x - 0.5) + 0.5 + bias)`
    contrast_p: float = 0.8
    contrast_gain: tuple[float, float] = (0.75, 1.30)
    contrast_bias: tuple[float, float] = (-0.12, 0.12)

    #: `x ** gamma` — ink thickening / thinning, the dominant difference
    #: between a clean render and a photocopy
    gamma_p: float = 0.6
    gamma: tuple[float, float] = (0.70, 1.50)

    #: gaussian blur in normalized pixels (S = 12 px per staff space, so
    #: 1.1 px is under a tenth of a staff space — enough to soften a stem
    #: edge, not enough to merge two ledger lines)
    blur_p: float = 0.5
    blur_sigma: tuple[float, float] = (0.0, 1.10)

    #: additive gaussian sensor noise
    noise_p: float = 0.6
    noise_sigma: tuple[float, float] = (0.0, 0.06)

    #: salt-and-pepper specks — scanner dust and toner dropout
    speckle_p: float = 0.35
    speckle_fraction: tuple[float, float] = (0.0, 0.004)

    def apply(self, image: np.ndarray, rng: random.Random) -> np.ndarray:
        """`image` is float32 in [0, 1]; the result is too, same shape.

        Ops compose in a fixed order — tone, then optics, then sensor —
        because that is the order a real scan applies them, and because a
        fixed order keeps the composition reproducible from the RNG
        stream alone.
        """
        out = image
        copied = False

        if self.contrast_p > 0 and rng.random() < self.contrast_p:
            gain = rng.uniform(*self.contrast_gain)
            bias = rng.uniform(*self.contrast_bias)
            out = gain * (out - 0.5) + 0.5 + bias
            copied = True

        if self.gamma_p > 0 and rng.random() < self.gamma_p:
            gamma = rng.uniform(*self.gamma)
            # `**` on a negative value is nan, and the contrast step above
            # can push a pixel below zero, so clip before the power.
            out = np.clip(out, 0.0, 1.0) ** gamma
            copied = True

        if self.blur_p > 0 and rng.random() < self.blur_p:
            sigma = rng.uniform(*self.blur_sigma)
            if sigma > 0:
                out = gaussian_filter(out.astype(np.float32), sigma=sigma)
                copied = True

        if self.noise_p > 0 and rng.random() < self.noise_p:
            sigma = rng.uniform(*self.noise_sigma)
            if sigma > 0:
                # Drawn from a numpy Generator seeded off the SAME stream,
                # so the whole augmentation is a function of `rng` alone.
                noise_rng = np.random.default_rng(rng.getrandbits(63))
                out = out + noise_rng.normal(0.0, sigma, size=out.shape)
                copied = True

        if self.speckle_p > 0 and rng.random() < self.speckle_p:
            fraction = rng.uniform(*self.speckle_fraction)
            count = int(round(fraction * out.size))
            if count > 0:
                speck_rng = np.random.default_rng(rng.getrandbits(63))
                flat = np.clip(out, 0.0, 1.0).astype(np.float32).reshape(-1).copy()
                idx = speck_rng.integers(0, flat.size, size=count)
                flat[idx] = (speck_rng.random(count) < 0.5).astype(np.float32)
                out = flat.reshape(out.shape)
                copied = True

        if not copied:
            # Nothing fired. Return the input untouched rather than a
            # clipped copy: an "identity" that still allocates and clips
            # would hide a config that never augments anything.
            return image
        return np.clip(out, 0.0, 1.0).astype(np.float32)


#: Every probability zeroed — the identity, used by `--augment none`.
NONE = PhotometricAugment(
    contrast_p=0.0, gamma_p=0.0, blur_p=0.0, noise_p=0.0, speckle_p=0.0,
)


@dataclass(frozen=True)
class ScanPhotoAugment:
    """Scan- and phone-photo-like corruption of a training tile.

    Same value convention as `PhotometricAugment`: float32 in [0, 1], paper
    bright (1.0), ink dark (0.0). Same safety argument too: every op is a
    per-pixel or symmetric-neighbourhood intensity change on the tile, so
    no glyph moves and the targets `SymbolTiles.__getitem__` builds stay
    correct. "Symmetric" is load-bearing — an even-sized kernel, a 2x2
    morphology footprint at its default origin or a corner-aligned resample
    each shift ink by half a pixel, which is a label error that crashes
    nothing. `test_scanphoto_ops_preserve_ink_position` pins it per op.

    With probability `legacy_p` a tile gets exactly the legacy
    `PhotometricAugment` path instead (so the old distribution stays in the
    mix). Otherwise the ops below run in a fixed order — paper/ink tone,
    lighting, ink response, optics, resampling, show-through, sensor,
    binarization, compression — each gated by its own probability. Every
    probability at 0 (and `legacy_p` at 0) is the identity.

    Every random draw comes from the passed `random.Random` and none depends
    on pixel values, so the same RNG state gives the same output, and two
    images run through the same state see the same draws (the position test
    relies on that).
    """

    #: probability of running the legacy photometric path instead
    legacy_p: float = 0.3
    legacy: PhotometricAugment = PhotometricAugment()

    #: paper/ink tone: `ink + (paper - ink) * x` — off-white or grey paper,
    #: faded ink
    tone_p: float = 0.5
    tone_paper: tuple[float, float] = (0.62, 1.0)
    tone_ink: tuple[float, float] = (0.0, 0.30)

    #: illumination field, multiplicative (light falls on paper and ink
    #: alike, so dark ink barely changes while paper dims)
    illum_p: float = 0.5
    #: linear ramp in a random direction, dropping by up to this much
    ramp_p: float = 1.0
    ramp_drop: tuple[float, float] = (0.0, 0.35)
    #: soft half-plane shadow (a hand, the phone, the page curl)
    shadow_p: float = 0.4
    shadow_depth: tuple[float, float] = (0.1, 0.5)
    shadow_softness: tuple[float, float] = (4.0, 60.0)
    #: `1 - k * r**2`, r = distance from a random in-tile centre over the
    #: tile diagonal (so r <= 1 and the field stays >= 1 - k)
    vignette_p: float = 0.5
    vignette_k: tuple[float, float] = (0.0, 0.35)

    #: legacy contrast and gamma (same parameterization as
    #: `PhotometricAugment`)
    contrast_p: float = 0.8
    contrast_gain: tuple[float, float] = (0.75, 1.30)
    contrast_bias: tuple[float, float] = (-0.12, 0.12)
    gamma_p: float = 0.6
    gamma: tuple[float, float] = (0.70, 1.50)

    #: grey erosion / dilation with a 2x2 element, centred (see `_morph2`).
    #: `morph_thicken_frac` of the time ink thickens, otherwise it thins.
    morph_p: float = 0.25
    morph_thicken_frac: float = 0.5

    #: gaussian defocus
    blur_p: float = 0.5
    blur_sigma: tuple[float, float] = (0.0, 1.6)
    #: hand-shake motion blur: a centred line kernel of this length, random
    #: angle
    motion_p: float = 0.15
    motion_length: tuple[float, float] = (3.0, 7.0)

    #: low-resolution capture: down by this factor, back up to the tile size
    resample_p: float = 0.3
    resample_scale: tuple[float, float] = (0.45, 0.9)

    #: show-through of the verso, stood in for by the tile mirrored
    #: left-right (moves no recto ink; it adds faint ink that has no label,
    #: which is what real show-through does)
    bleed_p: float = 0.15
    bleed_alpha: tuple[float, float] = (0.05, 0.2)

    #: legacy sensor noise and speckle
    noise_p: float = 0.6
    noise_sigma: tuple[float, float] = (0.0, 0.06)
    speckle_p: float = 0.35
    speckle_fraction: tuple[float, float] = (0.0, 0.004)

    #: a driver's / scanner app's hard binarization; the cut is a fraction
    #: of the way from the ink level to the LOCAL paper level (see
    #: `_binarize`), not an absolute grey value
    threshold_p: float = 0.10
    threshold: tuple[float, float] = (0.35, 0.75)

    #: JPEG round trip (8-bit, so it also quantizes)
    jpeg_p: float = 0.4
    jpeg_quality: tuple[int, int] = (20, 85)

    def apply(self, image: np.ndarray, rng: random.Random) -> np.ndarray:
        """`image` is float32 in [0, 1]; the result is too, same shape."""
        if self.legacy_p > 0 and rng.random() < self.legacy_p:
            return self.legacy.apply(image, rng)

        out = image.astype(np.float32)
        copied = False
        h, w = out.shape

        if self.tone_p > 0 and rng.random() < self.tone_p:
            paper = rng.uniform(*self.tone_paper)
            ink = rng.uniform(*self.tone_ink)
            out = ink + (paper - ink) * np.clip(out, 0.0, 1.0)
            copied = True

        if self.illum_p > 0 and rng.random() < self.illum_p:
            field = _illumination_field(self, h, w, rng)
            if field is not None:
                out = out * field
                copied = True

        if self.contrast_p > 0 and rng.random() < self.contrast_p:
            gain = rng.uniform(*self.contrast_gain)
            bias = rng.uniform(*self.contrast_bias)
            out = gain * (out - 0.5) + 0.5 + bias
            copied = True

        if self.gamma_p > 0 and rng.random() < self.gamma_p:
            gamma = rng.uniform(*self.gamma)
            out = np.clip(out, 0.0, 1.0) ** gamma
            copied = True

        if self.morph_p > 0 and rng.random() < self.morph_p:
            thicken = rng.random() < self.morph_thicken_frac
            out = _morph2(np.asarray(out, dtype=np.float32), thicken)
            copied = True

        if self.blur_p > 0 and rng.random() < self.blur_p:
            sigma = rng.uniform(*self.blur_sigma)
            if sigma > 0:
                out = gaussian_filter(np.asarray(out, dtype=np.float32), sigma=sigma)
                copied = True

        if self.motion_p > 0 and rng.random() < self.motion_p:
            length = rng.uniform(*self.motion_length)
            angle = rng.uniform(0.0, np.pi)
            kernel = motion_kernel(length, angle)
            out = correlate(np.asarray(out, dtype=np.float32), kernel, mode="nearest")
            copied = True

        if self.resample_p > 0 and rng.random() < self.resample_p:
            scale = rng.uniform(*self.resample_scale)
            out = _down_up(np.asarray(out, dtype=np.float32), scale)
            copied = True

        if self.bleed_p > 0 and rng.random() < self.bleed_p:
            alpha = rng.uniform(*self.bleed_alpha)
            clipped = np.clip(out, 0.0, 1.0)
            out = clipped - alpha * (1.0 - clipped[:, ::-1])
            copied = True

        if self.noise_p > 0 and rng.random() < self.noise_p:
            sigma = rng.uniform(*self.noise_sigma)
            if sigma > 0:
                noise_rng = np.random.default_rng(rng.getrandbits(63))
                out = out + noise_rng.normal(0.0, sigma, size=out.shape).astype(np.float32)
                copied = True

        if self.speckle_p > 0 and rng.random() < self.speckle_p:
            fraction = rng.uniform(*self.speckle_fraction)
            count = int(round(fraction * out.size))
            if count > 0:
                speck_rng = np.random.default_rng(rng.getrandbits(63))
                flat = np.clip(out, 0.0, 1.0).astype(np.float32).reshape(-1).copy()
                idx = speck_rng.integers(0, flat.size, size=count)
                flat[idx] = (speck_rng.random(count) < 0.5).astype(np.float32)
                out = flat.reshape(out.shape)
                copied = True

        if self.threshold_p > 0 and rng.random() < self.threshold_p:
            cut = rng.uniform(*self.threshold)
            out = _binarize(np.asarray(out, dtype=np.float32), cut)
            copied = True

        if self.jpeg_p > 0 and rng.random() < self.jpeg_p:
            quality = rng.randint(*self.jpeg_quality)
            out = _jpeg_roundtrip(np.asarray(out, dtype=np.float32), quality)
            copied = True

        if not copied:
            return image
        return np.clip(out, 0.0, 1.0).astype(np.float32)


def _illumination_field(cfg: ScanPhotoAugment, h: int, w: int,
                        rng: random.Random) -> np.ndarray | None:
    """The product of the enabled lighting components, or None if none
    fired. Draw order is fixed and independent of the image."""
    field = None
    ys = np.arange(h, dtype=np.float32).reshape(-1, 1)
    xs = np.arange(w, dtype=np.float32).reshape(1, -1)

    if cfg.ramp_p > 0 and rng.random() < cfg.ramp_p:
        drop = rng.uniform(*cfg.ramp_drop)
        theta = rng.uniform(0.0, 2.0 * np.pi)
        proj = xs * np.float32(np.cos(theta)) + ys * np.float32(np.sin(theta))
        lo, hi = float(proj.min()), float(proj.max())
        t = (proj - lo) / max(hi - lo, 1e-6)
        part = 1.0 - np.float32(drop) * t
        field = part if field is None else field * part

    if cfg.shadow_p > 0 and rng.random() < cfg.shadow_p:
        depth = rng.uniform(*cfg.shadow_depth)
        softness = rng.uniform(*cfg.shadow_softness)
        theta = rng.uniform(0.0, 2.0 * np.pi)
        px = rng.uniform(0.0, w - 1.0)
        py = rng.uniform(0.0, h - 1.0)
        d = (xs - px) * np.float32(np.cos(theta)) + (ys - py) * np.float32(np.sin(theta))
        s = 1.0 / (1.0 + np.exp(-np.clip(d / np.float32(softness), -40.0, 40.0)))
        part = 1.0 - np.float32(depth) * s
        field = part if field is None else field * part

    if cfg.vignette_p > 0 and rng.random() < cfg.vignette_p:
        k = rng.uniform(*cfg.vignette_k)
        cx = rng.uniform(0.0, w - 1.0)
        cy = rng.uniform(0.0, h - 1.0)
        diag2 = float(h * h + w * w)
        r2 = ((xs - cx) ** 2 + (ys - cy) ** 2) / np.float32(diag2)
        part = 1.0 - np.float32(k) * np.minimum(r2, 1.0)
        field = part if field is None else field * part

    return None if field is None else field.astype(np.float32)


def _morph2(image: np.ndarray, thicken: bool) -> np.ndarray:
    """2x2 grey erosion (ink is dark, so a min filter thickens it) or
    dilation (thins it), made position-neutral.

    A 2x2 footprint has no centre pixel: at any one origin it grows (or
    shrinks) the ink on one side only, a half-pixel shift in x and y. The
    mean of the two diagonally opposite origins grows both sides by half a
    pixel each — the same amount of ink, centred."""
    op = grey_erosion if thicken else grey_dilation
    a = op(image, size=(2, 2), origin=(0, 0), mode="nearest")
    b = op(image, size=(2, 2), origin=(-1, -1), mode="nearest")
    return (0.5 * (a + b)).astype(np.float32)


def motion_kernel(length: float, angle: float) -> np.ndarray:
    """A normalized line kernel of `length` px at `angle` (radians), on an
    odd-sized grid and point-symmetric about its centre pixel, so it blurs
    without moving anything. Samples along the segment are splatted
    bilinearly in symmetric pairs."""
    radius = int(np.ceil(length / 2.0))
    size = 2 * radius + 1
    kernel = np.zeros((size, size), dtype=np.float64)
    count = max(2, int(np.ceil(length)) * 2 + 1)
    half = (length - 1.0) / 2.0
    c, s = np.cos(angle), np.sin(angle)
    for t in np.linspace(-half, half, count):
        x = radius + t * c
        y = radius + t * s
        x0, y0 = int(np.floor(x)), int(np.floor(y))
        fx, fy = x - x0, y - y0
        for yy, xx, wgt in ((y0, x0, (1 - fx) * (1 - fy)), (y0, x0 + 1, fx * (1 - fy)),
                            (y0 + 1, x0, (1 - fx) * fy), (y0 + 1, x0 + 1, fx * fy)):
            if 0 <= yy < size and 0 <= xx < size:
                kernel[yy, xx] += wgt
    kernel /= kernel.sum()
    return kernel.astype(np.float32)


def _down_up(image: np.ndarray, scale: float) -> np.ndarray:
    """Down-sample by `scale` and back to the original size. PIL resizes
    with pixel-centre alignment in both directions (output pixel centre
    `(i + 0.5) / scale - 0.5`), so the round trip loses detail but keeps
    every edge where it was."""
    h, w = image.shape
    small = (max(1, int(round(w * scale))), max(1, int(round(h * scale))))
    pil = Image.fromarray(np.ascontiguousarray(image, dtype=np.float32))  # mode "F"
    down = pil.resize(small, Image.Resampling.BILINEAR)
    up = down.resize((w, h), Image.Resampling.BILINEAR)
    return np.asarray(up, dtype=np.float32)


def _binarize(image: np.ndarray, cut: float) -> np.ndarray:
    """Hard black/white at `cut` of the way from ink to the local paper.

    An absolute cut after the lighting ops floods whole shadowed or
    grey-paper regions black and, after the tone op lifts ink to 0.3, wipes
    the ink instead (measured on 200 synthetic tiles with the other ops at
    their defaults: 45 tiles had more than 10% of their paper turn black,
    and 26 kept under 40% of their ink). A scanner binarizes an evenly lit
    page, and a phone scanner app binarizes against the local background,
    so normalize first: paper level from a smoothed 15 px max filter, ink
    level from the 1st percentile. That brought the same counts to 16 and
    11. The ink level is capped at 0.5 so a tile with no ink at all (blank
    paper, where the percentile IS the paper) stays white instead of
    thresholding at the paper level itself. Every step is a symmetric
    filter or a per-pixel op, so nothing moves."""
    paper = gaussian_filter(maximum_filter(image, size=15, mode="nearest"), 4.0)
    ink = min(float(np.percentile(image, 1.0)), 0.5)
    level = ink + cut * (paper - ink)
    return (image > level).astype(np.float32)


def _jpeg_roundtrip(image: np.ndarray, quality: int) -> np.ndarray:
    u8 = np.round(np.clip(image, 0.0, 1.0) * 255.0).astype(np.uint8)
    buf = io.BytesIO()
    Image.fromarray(u8).save(buf, format="JPEG", quality=int(quality))
    buf.seek(0)
    with Image.open(buf) as im:
        return np.asarray(im.convert("L"), dtype=np.float32) / 255.0


#: Every probability zeroed — the identity. Tests switch ops on one at a
#: time against it.
SCANPHOTO_NONE = ScanPhotoAugment(
    legacy_p=0.0, tone_p=0.0, illum_p=0.0, contrast_p=0.0, gamma_p=0.0,
    morph_p=0.0, blur_p=0.0, motion_p=0.0, resample_p=0.0, bleed_p=0.0,
    noise_p=0.0, speckle_p=0.0, threshold_p=0.0, jpeg_p=0.0,
)


def from_name(name: str) -> PhotometricAugment | ScanPhotoAugment | None:
    """`--augment` values. `none` returns `None` rather than `NONE` so the
    dataset can skip the call entirely and a run with augmentation off
    costs nothing at all."""
    if name == "none":
        return None
    if name == "photometric":
        return PhotometricAugment()
    if name == "scanphoto":
        return ScanPhotoAugment()
    raise ValueError(
        f"unknown --augment {name!r}; expected 'none', 'photometric' or 'scanphoto'")
