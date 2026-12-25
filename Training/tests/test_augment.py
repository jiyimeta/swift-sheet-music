import random

import numpy as np
import pytest

from model import augment


def _gradient(size: int = 32) -> np.ndarray:
    """A gradient, not a constant: a constant image is invariant under
    contrast AND gamma AND blur, so it cannot tell any of those apart from
    the identity."""
    y, x = np.mgrid[0:size, 0:size]
    return ((x + y) / (2.0 * (size - 1))).astype(np.float32)


def test_a_zero_probability_config_is_the_identity():
    # `--augment none` skips the call entirely, but the all-zero config is
    # what proves each probability really gates its own op — every op
    # below is switched on individually against this baseline.
    image = _gradient()
    out = augment.NONE.apply(image, random.Random(0))
    assert out is image or np.array_equal(out, image)


@pytest.mark.parametrize("field", ["contrast", "gamma", "blur", "noise", "speckle"])
def test_each_op_changes_the_image_when_it_alone_is_enabled(field):
    # One op at a time, at probability 1. Without this a config whose
    # dispatch dropped an op — a copy-pasted `if self.blur_p` guarding the
    # noise branch, say — would still pass a test that only checks "the
    # output differs from the input".
    image = _gradient()
    kwargs = {f"{f}_p": 0.0 for f in ["contrast", "gamma", "blur", "noise", "speckle"]}
    kwargs[f"{field}_p"] = 1.0
    if field == "blur":
        kwargs["blur_sigma"] = (0.8, 0.8)
    if field == "noise":
        kwargs["noise_sigma"] = (0.05, 0.05)
    if field == "speckle":
        kwargs["speckle_fraction"] = (0.05, 0.05)
    if field == "gamma":
        kwargs["gamma"] = (2.0, 2.0)
    if field == "contrast":
        kwargs["contrast_gain"] = (1.5, 1.5)
        kwargs["contrast_bias"] = (0.05, 0.05)
    cfg = augment.PhotometricAugment(**kwargs)

    out = cfg.apply(image, random.Random(0))
    assert not np.array_equal(out, image), f"{field} did not change the image"
    assert out.shape == image.shape
    assert out.dtype == np.float32
    assert 0.0 <= out.min() and out.max() <= 1.0


#: Every op forced on. Used wherever a test must exercise the branches
#: that draw from numpy rather than from `rng` directly — under the
#: DEFAULT probabilities those branches may simply not fire for the seed a
#: test happens to pick, and a test that never enters a branch cannot say
#: anything about it. (Measured: with the defaults, replacing the noise
#: branch's seeded generator with a global `np.random.default_rng()` left
#: the reproducibility test GREEN.)
_ALL_ON = augment.PhotometricAugment(
    contrast_p=1.0, gamma_p=1.0,
    blur_p=1.0, blur_sigma=(0.7, 0.7),
    noise_p=1.0, noise_sigma=(0.04, 0.04),
    speckle_p=1.0, speckle_fraction=(0.01, 0.01),
)


@pytest.mark.parametrize("cfg_name", ["default", "all_on"])
def test_the_same_rng_state_reproduces_the_same_output(cfg_name):
    # The whole augmentation must be a function of the passed RNG alone —
    # no module-level `np.random` calls, which would make a run
    # irreproducible and would not show up in any other assertion here.
    # The `all_on` arm is the one that actually pins it; the `default` arm
    # is kept because it is the configuration a real run uses.
    image = _gradient()
    cfg = augment.PhotometricAugment() if cfg_name == "default" else _ALL_ON
    a = cfg.apply(image, random.Random(1234))
    b = cfg.apply(image, random.Random(1234))
    assert np.array_equal(a, b)


def test_different_rng_states_give_different_output():
    # Anti-vacuity for the test above: if `apply` ignored the RNG and
    # returned a fixed transform, the reproducibility test would pass too.
    image = _gradient()
    cfg = augment.PhotometricAugment()
    outs = [cfg.apply(image, random.Random(seed)) for seed in range(6)]
    assert any(not np.array_equal(outs[0], o) for o in outs[1:])


@pytest.mark.parametrize("speckle_p", [1.0, 0.0])
def test_the_result_stays_in_range_under_extreme_parameters(speckle_p):
    # Contrast can push below 0 and gamma of a negative is nan; heavy
    # noise leaves the range outright. A nan reaching the model shows up
    # as a nan loss many minutes later with nothing pointing back here.
    #
    # The `speckle_p=0` arm exists because the speckle op happens to run
    # LAST and rebuilds its output from a clipped array, so with speckle
    # on it masks a missing final clip: deleting `np.clip` from the return
    # left the speckle-on arm GREEN. Turning speckle off makes additive
    # noise the last op, and then the final clip is load-bearing.
    image = _gradient()
    cfg = augment.PhotometricAugment(
        contrast_p=1.0, contrast_gain=(3.0, 3.0), contrast_bias=(-0.5, -0.5),
        gamma_p=1.0, gamma=(0.3, 0.3),
        blur_p=1.0, blur_sigma=(2.0, 2.0),
        noise_p=1.0, noise_sigma=(0.5, 0.5),
        speckle_p=speckle_p, speckle_fraction=(0.2, 0.2),
    )
    for seed in range(20):
        out = cfg.apply(image, random.Random(seed))
        assert np.isfinite(out).all(), f"non-finite output at seed {seed}"
        assert 0.0 <= out.min() and out.max() <= 1.0


def test_from_name_rejects_an_unknown_mode():
    assert augment.from_name("none") is None
    assert isinstance(augment.from_name("photometric"), augment.PhotometricAugment)
    assert isinstance(augment.from_name("scanphoto"), augment.ScanPhotoAugment)
    with pytest.raises(ValueError, match="unknown --augment"):
        augment.from_name("gemoetric")


def test_from_name_sets_the_scanphoto_legacy_share():
    assert augment.from_name("scanphoto").legacy_p == 0.3
    assert augment.from_name("scanphoto", None).legacy_p == 0.3
    assert augment.from_name("scanphoto", 0.6).legacy_p == 0.6
    with pytest.raises(ValueError, match="scanphoto-legacy-p"):
        augment.from_name("scanphoto", 1.5)


def test_the_legacy_photometric_output_is_byte_identical_to_before_scanphoto():
    # Adding `ScanPhotoAugment` must not move a single bit of the default
    # augmentation that every recorded run used. The digest was taken from
    # the pre-change code (2026-12-26) over 64 seeds of a fixed random tile.
    import hashlib

    aug = augment.from_name("photometric")
    base = np.random.default_rng(20261226).random((384, 384)).astype(np.float32)
    digest = hashlib.sha256()
    for seed in range(64):
        out = aug.apply(base, random.Random(seed))
        digest.update(np.ascontiguousarray(out).tobytes())
        digest.update(str(out.dtype).encode())
    assert digest.hexdigest() == (
        "18301af672c7f99566bf9fd8ea72645e9ae7b88e23f74e9f3c4d0df04ca0237d")


# --- ScanPhotoAugment -------------------------------------------------------

#: One entry per op: the overrides (on top of `SCANPHOTO_NONE`) that force
#: that op alone on, at its STRONGEST setting. Shared by the "changes the
#: image" and the position test, so an op added to one is in both.
_SCANPHOTO_OPS = {
    "legacy": dict(legacy_p=1.0, legacy=_ALL_ON),
    "tone": dict(tone_p=1.0, tone_paper=(0.62, 0.62), tone_ink=(0.30, 0.30)),
    "ramp": dict(illum_p=1.0, ramp_p=1.0, ramp_drop=(0.35, 0.35), shadow_p=0.0, vignette_p=0.0),
    "shadow": dict(illum_p=1.0, ramp_p=0.0, shadow_p=1.0, shadow_depth=(0.5, 0.5),
                   shadow_softness=(4.0, 4.0), vignette_p=0.0),
    "vignette": dict(illum_p=1.0, ramp_p=0.0, shadow_p=0.0, vignette_p=1.0,
                     vignette_k=(0.35, 0.35)),
    "contrast": dict(contrast_p=1.0, contrast_gain=(1.30, 1.30), contrast_bias=(-0.12, -0.12)),
    "gamma": dict(gamma_p=1.0, gamma=(1.50, 1.50)),
    "thicken": dict(morph_p=1.0, morph_thicken_frac=1.0),
    "thin": dict(morph_p=1.0, morph_thicken_frac=0.0),
    "blur": dict(blur_p=1.0, blur_sigma=(1.6, 1.6)),
    "motion": dict(motion_p=1.0, motion_length=(7.0, 7.0)),
    "resample": dict(resample_p=1.0, resample_scale=(0.45, 0.45)),
    "bleed": dict(bleed_p=1.0, bleed_alpha=(0.2, 0.2)),
    "noise": dict(noise_p=1.0, noise_sigma=(0.06, 0.06)),
    "speckle": dict(speckle_p=1.0, speckle_fraction=(0.004, 0.004)),
    "threshold": dict(threshold_p=1.0, threshold=(0.5, 0.5)),
    "jpeg": dict(jpeg_p=1.0, jpeg_quality=(20, 20)),
}


def _scanphoto(op: str) -> augment.ScanPhotoAugment:
    from dataclasses import replace
    return replace(augment.SCANPHOTO_NONE, **_SCANPHOTO_OPS[op])


def _score_like(size: int = 96) -> np.ndarray:
    """White paper with dark strokes, plus a gradient band, so every op has
    both edges (blur, morphology, resample, JPEG) and mid-tones (threshold,
    gamma) to act on."""
    img = np.ones((size, size), dtype=np.float32)
    for row in range(20, 70, 10):
        img[row, 8:88] = 0.0
    img[30:62, 40:42] = 0.0
    img[40:46, 50:58] = 0.0
    img[76:90, :] = np.linspace(0.0, 1.0, size, dtype=np.float32)[None, :]
    return img


def test_a_zero_probability_scanphoto_config_is_the_identity():
    image = _score_like()
    out = augment.SCANPHOTO_NONE.apply(image, random.Random(0))
    assert out is image


@pytest.mark.parametrize("op", sorted(_SCANPHOTO_OPS))
def test_each_scanphoto_op_changes_the_image_when_it_alone_is_forced(op):
    image = _score_like()
    out = _scanphoto(op).apply(image, random.Random(3))
    assert not np.array_equal(out, image), f"{op} did not change the image"
    assert out.shape == image.shape
    assert out.dtype == np.float32
    assert np.isfinite(out).all()
    assert 0.0 <= out.min() and out.max() <= 1.0


#: Every scanphoto op forced on together, at its strongest — the arm that
#: enters every numpy-drawing branch.
_SCANPHOTO_ALL_ON = augment.ScanPhotoAugment(
    legacy_p=0.0, tone_p=1.0, illum_p=1.0, ramp_p=1.0, shadow_p=1.0, vignette_p=1.0,
    contrast_p=1.0, gamma_p=1.0, morph_p=1.0, blur_p=1.0, motion_p=1.0,
    resample_p=1.0, bleed_p=1.0, noise_p=1.0, noise_sigma=(0.06, 0.06),
    speckle_p=1.0, speckle_fraction=(0.004, 0.004), threshold_p=1.0, jpeg_p=1.0,
)


@pytest.mark.parametrize("cfg_name", ["default", "all_on"])
def test_scanphoto_keeps_range_dtype_and_shape(cfg_name):
    cfg = augment.ScanPhotoAugment() if cfg_name == "default" else _SCANPHOTO_ALL_ON
    for size in (_score_like(), np.random.default_rng(1).random((64, 80)).astype(np.float32)):
        for seed in range(25):
            out = cfg.apply(size, random.Random(seed))
            assert out.shape == size.shape
            assert out.dtype == np.float32
            assert np.isfinite(out).all(), f"non-finite at seed {seed}"
            assert 0.0 <= out.min() and out.max() <= 1.0


@pytest.mark.parametrize("cfg_name", ["default", "all_on"])
def test_scanphoto_same_rng_state_reproduces_the_same_output(cfg_name):
    image = _score_like()
    cfg = augment.ScanPhotoAugment() if cfg_name == "default" else _SCANPHOTO_ALL_ON
    for seed in (0, 7, 1234):
        a = cfg.apply(image, random.Random(seed))
        b = cfg.apply(image, random.Random(seed))
        assert np.array_equal(a, b)


def test_scanphoto_different_rng_states_give_different_output():
    image = _score_like()
    cfg = augment.ScanPhotoAugment()
    outs = [cfg.apply(image, random.Random(seed)) for seed in range(6)]
    assert any(not np.array_equal(outs[0], o) for o in outs[1:])


def _blob(size: int = 64, radius: float = 6.0) -> np.ndarray:
    """An anti-aliased dark disc on white paper, centred on the tile's
    centre (pixel-centre coordinates `(size - 1) / 2`)."""
    sub = 8
    ys, xs = np.mgrid[0:size * sub, 0:size * sub]
    c = (size * sub - 1) / 2.0
    inside = ((xs - c) ** 2 + (ys - c) ** 2) <= (radius * sub) ** 2
    cover = inside.reshape(size, sub, size, sub).mean(axis=(1, 3))
    return (1.0 - cover).astype(np.float32)


def _ink_centroid(out: np.ndarray, paper: np.ndarray) -> np.ndarray:
    """Centroid of the ink relative to what the same op made of blank paper.

    `paper` is the op applied, with the same RNG state, to an all-white
    tile. Every draw is independent of pixel values, so the two runs see the
    same field, the same noise and the same specks; dividing by `paper`
    cancels a lighting field and a tone change exactly, and leaves the ink.
    Pixels the op made black on blank paper (pepper specks) say nothing
    about the ink and are skipped."""
    valid = paper > 0.05
    weight = np.zeros_like(out, dtype=np.float64)
    weight[valid] = np.clip(1.0 - out[valid] / paper[valid], 0.0, 1.0)
    ys, xs = np.mgrid[0:out.shape[0], 0:out.shape[1]]
    total = weight.sum()
    assert total > 10.0, "the op erased the blob"
    return np.array([(weight * xs).sum() / total, (weight * ys).sum() / total])


@pytest.mark.parametrize("op", sorted(set(_SCANPHOTO_OPS) - {"bleed"}))
def test_scanphoto_ops_preserve_ink_position(op):
    # Intensity ops are label-safe only if they move no ink. The ways one
    # can move it without anyone noticing are sub-pixel: an even-sized blur
    # kernel, a 2x2 morphology footprint at its default origin, a resample
    # that mixes pixel-centre and corner alignment. Each shifts a glyph by
    # about half a pixel — invisible by eye, and a label error on every
    # tile. Bleed-through is exempt: it ADDS mirrored ink by design.
    cfg = _scanphoto(op)
    blob = _blob()
    blank = np.ones_like(blob)
    expected = np.array([(blob.shape[1] - 1) / 2.0, (blob.shape[0] - 1) / 2.0])
    assert np.allclose(_ink_centroid(blob, blank), expected, atol=1e-6)
    for seed in range(8):
        out = cfg.apply(blob, random.Random(seed))
        paper = cfg.apply(blank, random.Random(seed))
        moved = np.linalg.norm(_ink_centroid(out, paper) - expected)
        assert moved < 0.5, f"{op} moved the ink {moved:.3f} px at seed {seed}"


def test_binarization_follows_the_local_paper_not_an_absolute_grey():
    # A shadowed half page (paper 0.33) with ink on both halves. An absolute
    # cut anywhere in 0.35-0.75 floods the shadowed paper black; a scanner
    # app's background-relative cut keeps paper white and ink black on both
    # sides. And a tile with no ink at all must stay white rather than
    # binarize at its own paper level.
    cfg = _scanphoto("threshold")
    page = np.ones((96, 96), dtype=np.float32)
    page[:, 48:] = 0.33
    page[20:24, 8:40] = 0.0
    page[20:24, 56:88] = 0.08
    for cut in (0.35, 0.5, 0.75):
        out = augment._binarize(page, cut)
        # The paper estimate is a 15 px max filter, so within ~12 px of this
        # deliberately HARD shadow edge the shadowed side still sees the lit
        # paper (the same halo a real adaptive threshold leaves); the checks
        # stay clear of it.
        assert out[60:90, 4:44].min() == 1.0 and out[60:90, 62:92].min() == 1.0, cut
        assert out[21:23, 12:36].max() == 0.0 and out[21:23, 62:84].max() == 0.0, cut
        absolute = (page > cut).astype(np.float32)
        assert not (absolute[60:90, 62:92].min() == 1.0 and absolute[21:23, 62:84].max() == 0.0)
    blank = np.ones((64, 64), dtype=np.float32)
    assert np.array_equal(cfg.apply(blank, random.Random(0)), blank)


def test_the_motion_kernel_is_centred_and_normalized():
    for length in (3.0, 4.5, 7.0):
        for angle in np.linspace(0.0, np.pi, 7):
            k = augment.motion_kernel(length, float(angle))
            assert k.shape[0] == k.shape[1] and k.shape[0] % 2 == 1
            assert np.isclose(k.sum(), 1.0, atol=1e-6)
            ys, xs = np.mgrid[0:k.shape[0], 0:k.shape[1]]
            c = (k.shape[0] - 1) / 2.0
            assert abs((k * xs).sum() - c) < 1e-5 and abs((k * ys).sum() - c) < 1e-5
