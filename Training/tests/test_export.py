import hashlib
import json
import subprocess
from pathlib import Path

import coremltools as ct
import onnx
import pytest
import torch

from model import export, net, prep


def _write_checkpoint(path: Path, num_classes: int, width: int,
                       prep_root: str = "/data/prep", seed: int = 42) -> None:
    """A checkpoint.pt in exactly `train._save_checkpoint`'s shape, at a
    tiny `width` so `export.main`'s Core ML / ONNX conversion runs in a
    fraction of a second in tests — `width` is a pure speed knob here
    (export.py reads architecture back from the checkpoint's own tensor
    shapes, never from a CLI flag), independent of `tile`, which a real
    export varies."""
    torch.manual_seed(0)
    model = net.SymbolNet(num_classes=num_classes, width=width)
    torch.save({
        "model_state_dict": model.state_dict(),
        "epoch": 3,
        "val_loss": 0.1234,
        "hyperparams": {"prep_root": prep_root, "seed": seed, "tile": 384,
                         "overlap": 64, "epochs": 4},
    }, path)


def test_a_checkpoint_from_before_the_vocabulary_grew_exports_its_own_classes(tmp_path):
    # run6 was trained on the first 62 classes. Its manifest must list
    # those 62, not the grown vocabulary: the Swift loader checks the
    # class count against the model's channels.
    rows = 62
    assert rows < len(prep.VOCABULARY)
    checkpoint = tmp_path / "checkpoint.pt"
    _write_checkpoint(checkpoint, num_classes=rows, width=4)
    out = tmp_path / "out"

    exit_code = export.main([
        "--checkpoint", str(checkpoint), "--out", str(out),
        "--tile", "384", "--staff-space-px", "12.0", "--overlap", "64",
    ])
    assert exit_code == 0
    meta = json.loads((out / "model.json").read_text())
    assert meta["classes"] == list(prep.VOCABULARY)[:rows]


def test_a_checkpoint_wider_than_the_vocabulary_is_refused():
    wide = net.SymbolNet(num_classes=len(prep.VOCABULARY) + 1, width=4)
    with pytest.raises(ValueError, match="only"):
        export._model_classes(wide)


def test_model_json_records_everything_swift_needs(tmp_path):
    checkpoint = tmp_path / "checkpoint.pt"
    _write_checkpoint(checkpoint, num_classes=len(prep.VOCABULARY), width=4)
    out = tmp_path / "out"

    exit_code = export.main([
        "--checkpoint", str(checkpoint), "--out", str(out),
        "--tile", "384", "--staff-space-px", "12.0", "--overlap", "64",
    ])
    assert exit_code == 0

    meta = json.loads((out / "model.json").read_text())
    assert meta["classes"] == prep.VOCABULARY          # order is the class index
    assert meta["staff_space_px"] == 12.0
    assert meta["tile"] == 384 and meta["overlap"] == 64
    assert meta["stride"] == 4
    assert set(meta) >= {"classes", "staff_space_px", "tile", "overlap",
                          "stride", "mean", "std", "threshold", "top_k",
                          "nms_radius_sp", "commit", "prep_root", "seed",
                          "training_config_hash", "decode_defaults_measured"}

    # The VALUES behind those required keys, not just their presence: a
    # manifest carrying one training run's prep_root/seed while actually
    # describing another checkpoint's weights is exactly the silent
    # prep-root/model mismatch the brief's docstring warns about for
    # "classes" — this pins the same failure mode for provenance.
    assert meta["prep_root"] == "/data/prep"
    assert meta["seed"] == 42
    # commit must be real repository state, not a hard-coded placeholder:
    # this worktree's HEAD is a 40-hex-char sha (verified independently of
    # export.py, by asking git directly, not by re-deriving export.py's
    # own answer).
    want_commit = subprocess.run(
        ["git", "rev-parse", "HEAD"], cwd=Path(__file__).resolve().parent,
        capture_output=True, text=True, check=True).stdout.strip()
    assert meta["commit"] == want_commit
    assert len(meta["commit"]) == 40

    # training_config_hash pins the TRAINING RUN (lr/epochs/tile/overlap/
    # ...), distinct from commit (which pins the CODE) and from
    # prep_root/seed (which two different runs over the same data could
    # share). Recomputed independently from the exact hyperparams dict
    # _write_checkpoint saved, rather than trusting export.py's own
    # formula — a stub value or a hash of the wrong dict would fail this.
    want_hash = hashlib.sha256(json.dumps(
        {"prep_root": "/data/prep", "seed": 42, "tile": 384, "overlap": 64,
         "epochs": 4}, sort_keys=True).encode()).hexdigest()
    assert meta["training_config_hash"] == want_hash

    # Still a placeholder at export time — Task 17's sweep is what flips
    # this, and that task does not exist yet.
    assert meta["decode_defaults_measured"] is False


def test_the_onnx_graph_loads_and_has_three_outputs(tmp_path):
    checkpoint = tmp_path / "checkpoint.pt"
    _write_checkpoint(checkpoint, num_classes=5, width=4)
    out = tmp_path / "out"
    export.main([
        "--checkpoint", str(checkpoint), "--out", str(out),
        "--tile", "64", "--staff-space-px", "12.0", "--overlap", "16",
    ])

    model = onnx.load(str(out / "model.onnx"))
    onnx.checker.check_model(model)
    assert len(model.graph.output) == 3


def test_the_coreml_package_exists_and_takes_a_single_tile(tmp_path):
    checkpoint = tmp_path / "checkpoint.pt"
    _write_checkpoint(checkpoint, num_classes=5, width=4)
    out = tmp_path / "out"
    export.main([
        "--checkpoint", str(checkpoint), "--out", str(out),
        "--tile", "64", "--staff-space-px", "12.0", "--overlap", "16",
    ])

    spec = ct.models.MLModel(str(out / "model.mlpackage")).get_spec()
    assert [i.name for i in spec.description.input] == ["image"]
    assert [o.name for o in spec.description.output] == [
        "heatmap", "offset", "geom"]
    # The Swift side indexes the outputs by these names; a rename here is
    # a silent load failure there, not a compile error.


def test_checkpoint_random_exports_an_untrained_network_with_no_checkpoint_file(tmp_path):
    # A later gate (P3d-G1) exports an UNTRAINED network to measure the
    # floor before any training run exists, so the floor is not chosen
    # after seeing a result it likes. "random" must work with no
    # checkpoint file anywhere on disk, at the real (default-width, full
    # vocabulary) architecture, and the manifest must say plainly that
    # this run has no training provenance to report rather than silently
    # carrying over the previous export's prep_root/seed.
    out = tmp_path / "out"
    exit_code = export.main([
        "--checkpoint", "random", "--out", str(out),
        "--tile", "64", "--staff-space-px", "12.0", "--overlap", "16",
    ])
    assert exit_code == 0
    assert (out / "model.mlpackage").exists()
    assert (out / "model.onnx").exists()

    meta = json.loads((out / "model.json").read_text())
    assert meta["checkpoint"] == "random"
    assert meta["prep_root"] is None
    assert meta["seed"] is None
    assert meta["classes"] == prep.VOCABULARY
    # There is no training run to hash — a hash of {} would masquerade as
    # a real, reproducible answer instead of "nothing to hash here."
    assert meta["training_config_hash"] is None

    spec = ct.models.MLModel(str(out / "model.mlpackage")).get_spec()
    assert [o.name for o in spec.description.output] == [
        "heatmap", "offset", "geom"]


def test_decode_defaults_measured_flag_is_present_and_false_for_a_fresh_export(tmp_path):
    # threshold/top_k/nms_radius_sp are unmeasured placeholders (plan
    # spec §11 — a later sweep, Task 17, sets them from real val
    # performance). Nothing in export.py has ever run that sweep, so
    # every export this module can currently produce must say so
    # explicitly rather than looking exactly like a measured field.
    checkpoint = tmp_path / "checkpoint.pt"
    _write_checkpoint(checkpoint, num_classes=5, width=4)
    out = tmp_path / "out"
    export.main([
        "--checkpoint", str(checkpoint), "--out", str(out),
        "--tile", "64", "--staff-space-px", "12.0", "--overlap", "16",
    ])

    meta = json.loads((out / "model.json").read_text())
    assert "decode_defaults_measured" in meta
    assert meta["decode_defaults_measured"] is False


def test_export_writes_a_compiled_model_directory(tmp_path):
    """The Swift side loads model.mlmodelc directly; export must produce
    it. `export.py`'s CLI entry point is `main(argv)`, not a bare
    `export_model(checkpoint=..., out_dir=...)` function — this test uses
    the same `main([...])` convention as every other test in this file,
    with `--checkpoint random` so no checkpoint file is needed (P3d-G1's
    floor path) and `--tile 64` to keep the Core ML conversion + compile
    fast."""
    out = tmp_path / "model-root"
    exit_code = export.main([
        "--checkpoint", "random", "--out", str(out),
        "--tile", "64", "--staff-space-px", "12.0", "--overlap", "16",
    ])
    assert exit_code == 0
    compiled = out / "model.mlmodelc"
    assert compiled.is_dir(), f"{compiled} missing; export only wrote {sorted(p.name for p in out.iterdir())}"
    # coremlcompiler emits a coremldata.bin inside; an empty directory is a
    # silent failure that would surface only as a load error in Swift.
    assert (compiled / "coremldata.bin").exists()


def test_a_checkpoint_trained_at_a_different_width_still_round_trips(tmp_path):
    # export.py must read (width, num_classes) back from the checkpoint's
    # own tensor shapes, not assume the training default (width=32). A
    # hard-coded width=32 makes model.load_state_dict raise a shape
    # mismatch the moment a checkpoint of any other width is exported;
    # this test uses width=6, distinct from every other test's width=4,
    # specifically so a hard-coded width cannot pass it by coincidence.
    checkpoint = tmp_path / "checkpoint.pt"
    _write_checkpoint(checkpoint, num_classes=7, width=6)
    out = tmp_path / "out"
    exit_code = export.main([
        "--checkpoint", str(checkpoint), "--out", str(out),
        "--tile", "64", "--staff-space-px", "12.0", "--overlap", "16",
    ])
    assert exit_code == 0
    assert (out / "model.mlpackage").exists()
