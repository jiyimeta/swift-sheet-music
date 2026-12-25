"""Trains `net.SymbolNet` on a `prep.PrepIndex`: AdamW + a per-epoch
cosine schedule, fp32 throughout (no AMP — this slice is
correctness-first; mixed precision on MPS is a variable nobody wants in
the first end-to-end number), on CPU or Apple's MPS backend. `main` is
also the CLI entry point (`python -m model.train ...` or
`Training/.venv/bin/python Training/model/train.py ...`).

Writes two files under `--out`: `checkpoint.pt` (the best-validation-loss
epoch's `model_state_dict`, plus the hyperparameters and the epoch/loss it
was saved at) and `train.log` (every hyperparameter, the resolved package
versions, and one line per epoch) — so a later run that sweeps the open
parameters can attribute its results table to an exact, reproducible
configuration.
"""

from __future__ import annotations

import argparse
import importlib.metadata as metadata
import json
import os
import platform
import random
import time
from pathlib import Path

import numpy as np
import torch
from torch.utils.data import DataLoader, WeightedRandomSampler

from . import augment, dataset, losses, net, prep

#: Fixed per the brief; not exposed as a CLI flag.
_WEIGHT_DECAY = 1e-4

#: Versions worth recording for run attribution — the same set pinned in
#: Training/requirements.txt. Queried via package metadata rather than
#: imported, so this module only imports what it actually uses.
_TRACKED_PACKAGES = (
    "torch", "numpy", "pillow", "coremltools", "onnx", "scipy", "pypdfium2",
)


def _parse_args(argv: list[str] | None) -> argparse.Namespace:
    parser = argparse.ArgumentParser(
        description="Train SymbolNet on a prep root.")
    parser.add_argument("--prep-root", required=True, type=Path, nargs="+",
                         help="One or more prep roots, concatenated. Passing "
                              "the clean and the degraded export together is "
                              "how the model is trained on both; the split is "
                              "keyed on (source_id, page_index), so a page "
                              "held out of one root is held out of all of "
                              "them.")
    parser.add_argument("--out", required=True, type=Path)
    parser.add_argument("--init-from", type=Path, default=None,
                         help="A checkpoint.pt whose weights start the run "
                              "(fine-tuning) instead of a fresh "
                              "initialization. Its vocabulary must be this "
                              "one or a prefix of it: the vocabulary is "
                              "append-only, so a narrower head is an older "
                              "vocabulary, whose rows are copied while the "
                              "appended classes start from a fresh "
                              "initialization. A wider head, or one whose "
                              "stored class list is not a prefix, is "
                              "refused. The optimizer and schedule start "
                              "fresh.")
    parser.add_argument("--split-map", type=Path, default=None,
                         help="JSON object source_id -> train|val|test. "
                              "Overrides the page hash for the sources it "
                              "names (real scores split by song group, "
                              "generate.score_groups); a test source is "
                              "then never trained or validated on.")
    parser.add_argument("--epochs", type=int, default=10)
    parser.add_argument("--batch", type=int, default=16)
    parser.add_argument("--lr", type=float, default=1e-3)
    parser.add_argument("--tile", type=int, default=384)
    parser.add_argument("--overlap", type=int, default=64)
    parser.add_argument("--seed", type=int, default=0)
    parser.add_argument("--device", type=str, default=None,
                         help="Force a device (e.g. 'cpu'); default: mps "
                              "if available, else cpu.")
    parser.add_argument("--limit", type=int, default=None,
                         help="Cap the number of pages loaded from "
                              "--prep-root, before splitting — for fast "
                              "local iteration over a large real root.")
    parser.add_argument("--samples-per-epoch", type=int, default=None,
                         help="Tiles drawn per epoch. Default: the train "
                              "split's size. Pin it when comparing runs "
                              "whose train splits differ in size — adding "
                              "a second --prep-root doubles the split, and "
                              "an unpinned epoch would then also double "
                              "the optimizer steps, confounding the data "
                              "change with a schedule change.")
    parser.add_argument("--augment", type=str, default="photometric",
                         choices=["none", "photometric", "scanphoto"],
                         help="Training-tile augmentation (train split "
                              "only). 'scanphoto' "
                              "(model.augment.ScanPhotoAugment) adds scan / "
                              "phone-photo corruption — paper tone, uneven "
                              "light and shadow, morphology, motion blur, "
                              "low-res resampling, show-through, "
                              "binarization, JPEG — on top of a 30%% share "
                              "of the legacy photometric path; still "
                              "intensity-only, so labels are untouched. "
                              "Default 'photometric' "
                              "(model.augment.PhotometricAugment), decided "
                              "by the 2026-08-28 measurement: against an "
                              "otherwise-identical clean run it moved "
                              "held-out DEGRADED recall 0.8530 -> 0.9732 "
                              "on a corruption never trained on, and cost "
                              "nothing on clean. Pass 'none' only to "
                              "reproduce the pre-augmentation checkpoints "
                              "(run1/run2/run3).")
    parser.add_argument("--scanphoto-legacy-p", type=float, default=None,
                         help="With --augment scanphoto, the share of tiles "
                              "that take the legacy photometric path "
                              "instead (ScanPhotoAugment.legacy_p, default "
                              "0.3). A fine-tune that should keep a clean "
                              "checkpoint's reading raises it.")
    parser.add_argument("--workers", type=int, default=None,
                         help="DataLoader worker processes. Default: "
                              "cpu_count - 2, capped at 8. 0 loads in the "
                              "training process. Measured: the loader "
                              "spends ~80%% of a tile's wall clock in "
                              "PIL decode (17.9 ms of 22.4 ms), and every "
                              "one of a page's ~30 tiles re-decodes the "
                              "whole page PNG, so this is the flag that "
                              "moves epoch time. Does NOT change results: "
                              "DataLoader yields batches in sampler order "
                              "whatever the worker count "
                              "(test_loader_batches_are_worker_count_"
                              "invariant pins that).")
    parser.add_argument("--stop-after", type=int, default=None,
                         help="Exit cleanly after this many epochs of THIS "
                              "invocation, leaving a checkpoint_last.pt that "
                              "--resume continues. For a multi-hour run on a "
                              "machine that is also needed for other work: "
                              "train while it is free, continue later.")
    parser.add_argument("--resume", action="store_true",
                         help="Continue the run in --out from its "
                              "checkpoint_last.pt: weights, optimizer, "
                              "schedule, sampler and random state. Every "
                              "other flag must repeat the run's own, except "
                              "--workers, which may change (it changes how "
                              "fast tiles arrive, not which). With --workers "
                              "0 the resumed run is the uninterrupted one bit "
                              "for bit; with workers, the restarted workers "
                              "draw their augmentation from fresh seeds.")
    return parser.parse_args(argv)


def _resolve_device(requested: str | None) -> torch.device:
    if requested:
        return torch.device(requested)
    if torch.backends.mps.is_available():
        return torch.device("mps")
    return torch.device("cpu")


def _seed_everything(seed: int) -> None:
    random.seed(seed)
    np.random.seed(seed)
    torch.manual_seed(seed)


def _package_versions() -> dict[str, str]:
    versions = {"python": platform.python_version()}
    for name in _TRACKED_PACKAGES:
        try:
            versions[name] = metadata.version(name)
        except metadata.PackageNotFoundError:
            versions[name] = "not-installed"
    return versions


def _resolve_workers(requested: int | None) -> int:
    """`--workers` if given, else `cpu_count - 2` capped at 8 — two cores
    left for the training process itself and the OS, and a cap because
    the loader saturates well before every core is a worker."""
    if requested is not None:
        if requested < 0:
            raise ValueError(f"--workers must be >= 0, got {requested}")
        return requested
    return max(0, min(8, (os.cpu_count() or 1) - 2))


def _make_loader(ds: dataset.SymbolTiles, batch_size: int,
                  sampler: WeightedRandomSampler | None,
                  workers: int = 0) -> DataLoader:
    """The loader for one split.

    `num_workers > 0` is the whole reason this function has a knob: a
    tile costs 22.4 ms in-process and 17.9 ms of that is PIL decoding the
    ENTIRE page PNG, which every one of a page's ~30 tiles does again
    from scratch. Measured on this dataset at batch 16: 359 ms/batch at
    0 workers, 125 at 4, 65 at 8 — a 5.5x on the loader.

    macOS starts workers by SPAWN, not fork, so each one re-imports torch
    and unpickles the dataset (~107 MB over the full 4650-page prep root).
    `persistent_workers` keeps that a once-per-run cost rather than a
    once-per-epoch one; without it an 8-epoch run pays it 16 times. It
    also means the caller MUST be under `if __name__ == "__main__"` —
    `main` is, via this module's own entry point.
    """
    extra: dict = {}
    if workers > 0:
        extra = {"num_workers": workers, "persistent_workers": True,
                 "prefetch_factor": 4}
    if sampler is not None:
        return DataLoader(ds, batch_size=batch_size, sampler=sampler, **extra)
    return DataLoader(ds, batch_size=batch_size, shuffle=False, **extra)


def _run_epoch(model: net.SymbolNet, loader: DataLoader,
                optimizer: torch.optim.Optimizer, device: torch.device,
                train: bool) -> float:
    """One pass over `loader`: forward, the three losses summed, and
    (only when `train`) backward + optimizer step. Returns the mean loss
    over batches (0.0 if `loader` yields none)."""
    model.train(train)
    total_loss = 0.0
    batches = 0
    context = torch.enable_grad() if train else torch.no_grad()
    with context:
        for image, hm, off, geom, mask in loader:
            image = image.to(device)
            hm = hm.to(device)
            off = off.to(device)
            geom = geom.to(device)
            mask = mask.to(device)

            hm_logits, offset_pred, geom_pred = model(image)
            loss = (losses.focal(hm_logits, hm)
                    + losses.masked_l1(offset_pred, off, mask)
                    + losses.masked_l1(geom_pred, geom, mask))

            if train:
                optimizer.zero_grad()
                loss.backward()
                optimizer.step()

            total_loss += float(loss.detach())
            batches += 1
    return total_loss / max(1, batches)


def _save_checkpoint(path: Path, model: net.SymbolNet, epoch: int,
                      val_loss: float | None, hyperparams: dict,
                      resume: dict | None = None) -> None:
    state = {
        "model_state_dict": model.state_dict(),
        "epoch": epoch,
        "val_loss": val_loss,
        "hyperparams": hyperparams,
        # The class each heatmap row stands for, so a later run started from this one can check its rows.
        "classes": list(prep.VOCABULARY),
    }
    if resume is not None:
        state["resume"] = resume
    torch.save(state, path)


_HEATMAP_KEYS = ("heatmap_head.weight", "heatmap_head.bias")


def _load_initial_weights(model: net.SymbolNet, checkpoint: dict) -> int:
    """Loads `--init-from` weights into `model`, growing the heatmap head when the checkpoint predates classes
    appended to the vocabulary since. Returns how many rows were appended (0 for the same vocabulary).

    The vocabulary is append-only (`generate.vocabulary`), so a checkpoint with fewer heatmap rows was trained on
    the first rows of this one: those rows are copied, and the appended rows keep the model's own initialization
    (the empty prior every fresh class starts from). Every other tensor must match exactly. A checkpoint that
    stores its class list must be a prefix of this vocabulary; an older one (run6) stores none and is taken on the
    append-only rule.
    """
    state = dict(checkpoint["model_state_dict"])
    current = model.heatmap_head.weight.shape[0]
    rows = state[_HEATMAP_KEYS[0]].shape[0]
    stored = checkpoint.get("classes")
    if stored is not None and list(stored) != list(prep.VOCABULARY)[:len(stored)]:
        raise RuntimeError("--init-from: the checkpoint's class list is not a prefix of this vocabulary")
    if stored is not None and len(stored) != rows:
        raise RuntimeError(f"--init-from: the checkpoint lists {len(stored)} classes for {rows} heatmap rows")
    if rows > current:
        raise RuntimeError(f"--init-from: the checkpoint's head has {rows} classes, more than this vocabulary's "
                           f"{current}; the vocabulary only grows")
    if rows < current:
        grown = model.state_dict()
        for key in _HEATMAP_KEYS:
            tensor = grown[key].clone()
            tensor[:rows] = state[key]
            state[key] = tensor
    # `strict=True` refuses a missing or extra key, and any other shape difference is a size mismatch it raises on.
    model.load_state_dict(state, strict=True)
    return current - rows


#: Hyperparameters a resume may change: see `--resume`.
_RESUMABLE_CHANGES = frozenset({"workers"})


def _resume_mismatch(saved: dict, current: dict) -> list[str]:
    """The hyperparameters a resume would change, other than the ones it
    may (`_RESUMABLE_CHANGES`)."""
    keys = (set(saved) | set(current)) - _RESUMABLE_CHANGES
    return sorted(k for k in keys if saved.get(k) != current.get(k))


def _resume_state(optimizer: torch.optim.Optimizer, scheduler,
                   sampler_generator: torch.Generator,
                   train_ds: dataset.SymbolTiles, best_val: float,
                   saved: bool, log_lines: list[str]) -> dict:
    """Everything an epoch boundary carries besides the weights, in types
    `torch.load(weights_only=True)` reads back (numpy's and Python's
    generator states as plain lists)."""
    name, keys, pos, has_gauss, cached = np.random.get_state()
    augment_rng = train_ds._rng.getstate() if train_ds._rng is not None else None
    return {
        "optimizer": optimizer.state_dict(),
        "scheduler": scheduler.state_dict(),
        "sampler_generator": sampler_generator.get_state(),
        "torch_rng": torch.get_rng_state(),
        "numpy_rng": [name, keys.tolist(), pos, has_gauss, cached],
        "python_rng": _plain_random_state(random.getstate()),
        "augment_rng": None if augment_rng is None else _plain_random_state(augment_rng),
        "best_val": best_val, "saved": saved, "log_lines": list(log_lines),
    }


def _plain_random_state(state: tuple) -> list:
    version, internal, gauss = state
    return [version, list(internal), gauss]


def _random_state(plain: list) -> tuple:
    version, internal, gauss = plain
    return (version, tuple(internal), gauss)


def _restore(path: Path, hyperparams: dict, model: net.SymbolNet,
             optimizer: torch.optim.Optimizer, scheduler,
             sampler_generator: torch.Generator,
             train_ds: dataset.SymbolTiles) -> tuple[int, float, bool, list[str]]:
    """Loads `path` into the run's live objects; returns the epoch to start
    at, the best val loss and whether a best checkpoint was saved so far,
    and the log lines written so far."""
    if not path.exists():
        raise ValueError(f"--resume: {path} does not exist — there is no "
                          "run in --out to continue")
    checkpoint = torch.load(path, map_location="cpu", weights_only=True)
    state = checkpoint.get("resume")
    if state is None:
        raise ValueError(f"--resume: {path} carries no resume state (written "
                          "before --resume existed): its optimizer and "
                          "schedule are lost, so it can start a new run "
                          "through --init-from but not continue this one")
    mismatch = _resume_mismatch(checkpoint["hyperparams"], hyperparams)
    if mismatch:
        raise ValueError(f"--resume: this invocation's {mismatch} differ "
                          f"from the run's own; a resume with other flags "
                          "would be another run")
    model.load_state_dict(checkpoint["model_state_dict"], strict=True)
    optimizer.load_state_dict(state["optimizer"])
    scheduler.load_state_dict(state["scheduler"])
    sampler_generator.set_state(state["sampler_generator"])
    torch.set_rng_state(state["torch_rng"])
    name, keys, pos, has_gauss, cached = state["numpy_rng"]
    np.random.set_state((name, np.array(keys, dtype=np.uint32), pos, has_gauss, cached))
    random.setstate(_random_state(state["python_rng"]))
    if state["augment_rng"] is not None:
        train_ds._rng = random.Random()
        train_ds._rng.setstate(_random_state(state["augment_rng"]))
    return checkpoint["epoch"] + 1, state["best_val"], state["saved"], list(state["log_lines"])


def main(argv: list[str] | None = None) -> int:
    args = _parse_args(argv)
    _seed_everything(args.seed)
    device = _resolve_device(args.device)
    args.out.mkdir(parents=True, exist_ok=True)

    workers = _resolve_workers(args.workers)
    hyperparams = {
        "prep_root": [str(r) for r in args.prep_root], "out": str(args.out),
        "epochs": args.epochs, "batch": args.batch, "lr": args.lr,
        "weight_decay": _WEIGHT_DECAY, "tile": args.tile,
        "overlap": args.overlap, "seed": args.seed, "device": str(device),
        "limit": args.limit, "workers": workers, "augment": args.augment,
        "init_from": str(args.init_from) if args.init_from else None,
        "split_map": str(args.split_map) if args.split_map else None,
    }
    # Only when set, so every earlier run's hyperparams line reads exactly as before.
    if args.scanphoto_legacy_p is not None:
        hyperparams["scanphoto_legacy_p"] = args.scanphoto_legacy_p
    split_map = None
    if args.split_map is not None:
        split_map = json.loads(args.split_map.read_text(encoding="utf-8"))
        unknown = sorted({v for v in split_map.values()} - {"train", "val", "test"})
        if unknown:
            raise ValueError(f"--split-map names a split that does not exist: {unknown}")
    log_lines = [
        f"hyperparams {json.dumps(hyperparams, sort_keys=True)}",
        f"versions {json.dumps(_package_versions(), sort_keys=True)}",
    ]

    index = prep.PrepIndex(args.prep_root)
    if args.limit is not None:
        index.pages = index.pages[:args.limit]

    train_ds = dataset.SymbolTiles(index, "train", tile=args.tile,
                                    overlap=args.overlap, seed=args.seed,
                                    augment=augment.from_name(args.augment, args.scanphoto_legacy_p),
                                    split_map=split_map)
    val_ds = dataset.SymbolTiles(index, "val", tile=args.tile,
                                  overlap=args.overlap, seed=args.seed,
                                  split_map=split_map)
    # An empty val split used to be tolerated: every epoch logged
    # `val_loss=nan`, no epoch ever beat `best_val = inf`, and the run
    # still wrote a checkpoint — the LAST epoch's weights, not the best
    # ones, with `val_loss: None` inside it. Nothing said so. The P3d
    # round hit it through a small `--limit` (the split is a hash of
    # (source_id, page_index), so a short enough page prefix can land
    # entirely in train) and the only symptom was a model that had
    # trained past its own best epoch. Refuse instead: there is no
    # legitimate run of this trainer with nothing to validate against.
    if len(val_ds) == 0:
        raise ValueError(
            f"the val split of {[str(r) for r in args.prep_root]} is empty "
            f"({len(index.pages)} pages loaded"
            + (f", capped by --limit {args.limit}" if args.limit is not None else "")
            + f", {len(train_ds)} train tiles) — every epoch would report "
            "val_loss=nan and the checkpoint would silently be the last "
            "epoch's weights rather than the best. Raise --limit or point "
            "--prep-root at a root with more sources.")

    # How many tiles one epoch draws. Defaults to the train split's size,
    # which is what "an epoch" normally means — but the sampler draws WITH
    # REPLACEMENT, so the number is already a schedule knob rather than a
    # pass over the data.
    #
    # It has to be settable because the comparison this round runs needs
    # it. Adding the degraded prep root to `--prep-root` doubles the train
    # split, and leaving this at `len(train_ds)` would double the
    # optimizer steps per epoch as well — so a clean-only run and a
    # clean+degraded run would differ in TWO ways at once, and no result
    # could be attributed to the data. Pinning it makes the pool the only
    # difference.
    samples_per_epoch = args.samples_per_epoch or len(train_ds)
    hyperparams["samples_per_epoch"] = samples_per_epoch
    sampler_generator = torch.Generator().manual_seed(args.seed)
    train_sampler = (
        WeightedRandomSampler(train_ds.weights, num_samples=samples_per_epoch,
                               replacement=True, generator=sampler_generator)
        if len(train_ds) > 0 else None
    )
    train_loader = _make_loader(train_ds, args.batch, train_sampler, workers)
    val_loader = _make_loader(val_ds, args.batch, None, workers)

    model = net.SymbolNet(num_classes=len(prep.VOCABULARY))
    # A resume loads the run's own weights below, so the starting checkpoint is not read again (it may be gone).
    if args.init_from is not None and not args.resume:
        appended = _load_initial_weights(model, torch.load(args.init_from, map_location="cpu", weights_only=True))
        if appended:
            print(f"--init-from: {appended} appended classes start fresh", flush=True)
    model = model.to(device)
    optimizer = torch.optim.AdamW(model.parameters(), lr=args.lr,
                                   weight_decay=_WEIGHT_DECAY)
    scheduler = torch.optim.lr_scheduler.CosineAnnealingLR(
        optimizer, T_max=max(1, args.epochs))

    checkpoint_path = args.out / "checkpoint.pt"
    best_val = float("inf")
    saved = False
    start_epoch = 0
    if args.resume:
        start_epoch, best_val, saved, log_lines = _restore(
            args.out / "checkpoint_last.pt", hyperparams, model, optimizer,
            scheduler, sampler_generator, train_ds)
        log_lines.append(f"resumed after epoch={start_epoch - 1} workers={workers}")
    last_epoch = start_epoch - 1
    for epoch in range(start_epoch, args.epochs):
        last_epoch = epoch
        epoch_started = time.monotonic()
        train_loss = _run_epoch(model, train_loader, optimizer, device,
                                 train=True)
        val_loss = (_run_epoch(model, val_loader, optimizer, device,
                                train=False)
                    if len(val_loader) > 0 else None)
        scheduler.step()

        val_text = "nan" if val_loss is None else f"{val_loss:.6f}"
        line = (f"epoch={epoch} train_loss={train_loss:.6f} "
                f"val_loss={val_text} lr={scheduler.get_last_lr()[0]:.6g} "
                f"epoch_seconds={time.monotonic() - epoch_started:.1f}")
        log_lines.append(line)
        stopping = (args.stop_after is not None and epoch + 1 < args.epochs
                    and epoch + 1 - start_epoch >= args.stop_after)
        if stopping:
            log_lines.append(f"stopped after epoch={epoch} (continue with --resume)")
        # Flushed after EVERY epoch, and echoed to stdout, rather than
        # written once at the end: a multi-hour run that is killed
        # otherwise leaves a `checkpoint.pt` with no record of what
        # produced it, and there is no way to watch an epoch's wall clock
        # while it is still deciding whether the schedule fits.
        print(line, flush=True)
        (args.out / "train.log").write_text("\n".join(log_lines) + "\n")

        # The LAST epoch's weights, every epoch, next to the best-val
        # one. Two reasons, and the second is the important one:
        #
        # - A run long enough to be killed (an epoch is MPS-bound at
        #   ~20 min on this host, so an 8-epoch run is hours) otherwise
        #   leaves only whatever epoch last improved val loss, which can
        #   be epoch 0.
        # - **Selecting on val loss is itself under suspicion here.** The
        #   previous round's val loss rose monotonically from epoch 1
        #   while held-out seam recall matched train recall exactly (see
        #   "Held out at scale"), so the quantity the checkpoint is chosen
        #   by is not the quantity the model is judged on. Keeping the
        #   last epoch makes that comparable instead of unrecoverable.
        #
        # The best-val update comes first so the resume state saved with
        # the last checkpoint already counts this epoch.
        if val_loss is not None and val_loss < best_val:
            best_val = val_loss
            _save_checkpoint(checkpoint_path, model, epoch, val_loss,
                              hyperparams)
            saved = True
        _save_checkpoint(
            args.out / "checkpoint_last.pt", model, epoch, val_loss,
            hyperparams,
            resume=_resume_state(optimizer, scheduler, sampler_generator,
                                 train_ds, best_val, saved, log_lines))
        if stopping:
            return 0

    # An empty val split is refused above, so the remaining way to reach
    # this is a val loss that is NaN in every epoch (NaN < inf is False,
    # so nothing is ever "best"). Keep the fallback so a run still leaves
    # weights behind, but it now means "training diverged", not "there was
    # nothing to validate against".
    if not saved:
        _save_checkpoint(checkpoint_path, model, last_epoch, None,
                          hyperparams)

    best_text = "nan" if best_val == float("inf") else f"{best_val:.6f}"
    log_lines.append(f"done best_val_loss={best_text} "
                      f"checkpoint={checkpoint_path}")
    (args.out / "train.log").write_text("\n".join(log_lines) + "\n")
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
