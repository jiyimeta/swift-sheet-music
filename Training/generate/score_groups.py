"""Group a real-score corpus by song, and split it by group.

`prep.split_of` splits a page on `(source_id, page_index)`, which is right for the generated sources (one coverage
family per source must reach training) and wrong for a corpus of real scores: one song saved as `Song.mscz`,
`Song (1).mscz`, `Song_ver1.3.mscz` and `Song_long.mscz` is four sources, so its pages would sit on both sides of
the train / evaluation boundary and an evaluation on it would measure memory. This module puts every version of a
song in one group and every group, whole, in one split.

Two files are one song when any of these links them, transitively:

- `exact`   the same main `.mscx` bytes;
- `name`    the same normalized file name (`name_key`), or one name key a prefix of another of at least
            `MIN_PREFIX` characters (`shinydays` / `shinydayslong`);
- `content` interval shingles of the melody lines overlap with Jaccard >= `CONTENT_JACCARD` — the same tune
            transposed, re-voiced or cut, under an unrelated name.

Grouping errs toward merging: two songs merged cost an independent group, one song split costs a leaked evaluation.

Usage:
    python3 -m generate.score_groups group --root ~/Documents/MuseScore3 --seed 20261217 --out groups.json \
        [--eval-list names.txt]
    python3 -m generate.score_groups stage --groups groups.json --root ~/Documents/MuseScore3 \
        --out-dir sources/ [--splits train val] [--per-group 1]

The outputs carry file names, so they belong beside the corpus, never in the repository.
"""

from __future__ import annotations

import argparse
import hashlib
import json
import re
import sys
import unicodedata
import xml.etree.ElementTree as ET
import zipfile
from pathlib import Path

MIN_PREFIX = 5
CONTENT_JACCARD = 0.5
SHINGLE = 6
MAX_XML_BYTES = 32 * 1024 * 1024

#: Words that mark a version or an arrangement of the same song rather than another song. Matched after NFKC and
#: lowercasing, anywhere in the name, as whole tokens or as a trailing run.
VERSION_WORDS = (
    "ver", "version", "long", "short", "full", "swing", "converted", "acappella", "copy", "final", "draft",
    "改訂版", "改", "最新", "古", "完成", "修正", "ソロ追加",
)


def name_key(stem: str) -> str:
    """The part of a file name that names the song.

    NFKC folds full-width forms; bracketed and parenthesized runs (`(1)`, `【…】`, `[v2]`) go, then version
    markers (`ver1.3`, `v2`, the words in `VERSION_WORDS`), then everything but letters, so `Centuries2 v1.2`,
    `Centuries` and `CENTURIES_long` all read `centuries`.
    """
    text = unicodedata.normalize("NFKC", stem).lower()
    text = re.sub(r"[(\[【（{].*?[)\]】）}]", " ", text)
    text = re.sub(r"(?<![a-z])v(?:er(?:sion)?)?\s*\.?\s*\d+(?:\.\d+)*", " ", text)
    for word in sorted(VERSION_WORDS, key=len, reverse=True):
        if word.isascii():
            # A Latin word only as its own token: `never` and `belong` keep their letters.
            text = re.sub(rf"(?<![a-z]){word}(?![a-z])", " ", text)
        else:
            text = text.replace(word, " ")
    return "".join(ch for ch in text if ch.isalpha())


def _main_mscx(archive: zipfile.ZipFile) -> zipfile.ZipInfo:
    candidates = [i for i in archive.infolist()
                  if i.filename.lower().endswith(".mscx") and not i.filename.startswith("__MACOSX/")]
    if len(candidates) == 1:
        return candidates[0]
    container = ET.fromstring(archive.read("META-INF/container.xml"))
    roots = {e.get("full-path") for e in container.iter() if e.tag.rsplit("}", 1)[-1] == "rootfile"}
    mains = [i for i in candidates if i.filename in roots and "/" not in i.filename]
    if len(mains) != 1:
        raise ValueError("ambiguous main .mscx")
    return mains[0]


def read_mscx(path: Path) -> bytes:
    if path.suffix.lower() == ".mscx":
        return path.read_bytes()
    with zipfile.ZipFile(path) as archive:
        info = _main_mscx(archive)
        if info.file_size > MAX_XML_BYTES:
            raise ValueError("main .mscx exceeds the read budget")
        return archive.read(info)


def melody_lines(xml: bytes) -> list[list[int]]:
    """Per staff, the top note of each chord in document order — a line that survives re-voicing."""
    root = ET.fromstring(xml)
    score = root if root.tag == "Score" else root.find("Score")
    if score is None:
        score = root
    lines = []
    for staff in score.findall("Staff"):
        line = []
        for chord in staff.iter("Chord"):
            pitches = [int(p.text) for p in chord.iter("pitch") if p.text and p.text.strip().lstrip("-").isdigit()]
            if pitches:
                line.append(max(pitches))
        if line:
            lines.append(line)
    return lines


def shingles(lines: list[list[int]], size: int = SHINGLE) -> set[tuple[int, ...]]:
    """Interval n-grams over every line, so a transposed copy shares them."""
    out: set[tuple[int, ...]] = set()
    for line in lines:
        steps = [b - a for a, b in zip(line, line[1:])]
        out.update(tuple(steps[i:i + size]) for i in range(len(steps) - size + 1))
    return out


def jaccard(a: set, b: set) -> float:
    if not a or not b:
        return 0.0
    return len(a & b) / len(a | b)


class _UnionFind:
    def __init__(self, items):
        self.parent = {item: item for item in items}

    def find(self, item):
        while self.parent[item] != item:
            self.parent[item] = self.parent[self.parent[item]]
            item = self.parent[item]
        return item

    def union(self, a, b):
        ra, rb = self.find(a), self.find(b)
        if ra != rb:
            self.parent[max(ra, rb)] = min(ra, rb)


def group(entries: dict[str, dict]) -> tuple[list[list[str]], list[tuple[str, str, str]]]:
    """`entries[name] = {"key", "digest", "shingles"}` -> groups (sorted members) and the links that made them."""
    names = sorted(entries)
    uf = _UnionFind(names)
    links: list[tuple[str, str, str]] = []

    def link(a, b, why):
        if uf.find(a) != uf.find(b):
            links.append((a, b, why))
        uf.union(a, b)

    by_digest: dict[str, str] = {}
    by_key: dict[str, str] = {}
    for name in names:
        entry = entries[name]
        if entry["digest"] in by_digest:
            link(by_digest[entry["digest"]], name, "exact")
        by_digest.setdefault(entry["digest"], name)
        if entry["key"]:
            if entry["key"] in by_key:
                link(by_key[entry["key"]], name, "name")
            by_key.setdefault(entry["key"], name)
    keys = sorted(by_key)
    for i, short in enumerate(keys):
        if len(short) < MIN_PREFIX:
            continue
        for longer in keys[i + 1:]:
            if not longer.startswith(short):
                break
            link(by_key[short], by_key[longer], "name-prefix")
    # Content: candidate pairs share a rare shingle; verified by exact Jaccard.
    index: dict[tuple[int, ...], list[str]] = {}
    for name in names:
        for shingle in entries[name]["shingles"]:
            index.setdefault(shingle, []).append(name)
    checked = set()
    for members in index.values():
        if len(members) > 40:  # a scale or an ostinato every song has says nothing about the song
            continue
        for i, a in enumerate(members):
            for b in members[i + 1:]:
                if (a, b) in checked or uf.find(a) == uf.find(b):
                    continue
                checked.add((a, b))
                score = jaccard(entries[a]["shingles"], entries[b]["shingles"])
                if score >= CONTENT_JACCARD:
                    link(a, b, f"content:{score:.2f}")
    groups: dict[str, list[str]] = {}
    for name in names:
        groups.setdefault(uf.find(name), []).append(name)
    return sorted(groups.values()), links


def group_id(members: list[str], keys: dict[str, str]) -> str:
    """Stable across corpus growth as long as the group's smallest name key stays: hashed, so it leaks no title."""
    anchor = min(keys[m] or m for m in members)
    return hashlib.sha256(anchor.encode()).hexdigest()[:12]


def split_of_group(gid: str, seed: int) -> str:
    """70 / 10 / 20 by group. Wider than `prep.split_of`'s test share: a real-score test set is what the
    evaluation of a model trained on real scores rests on, and it is small."""
    bucket = int.from_bytes(hashlib.sha256(f"{seed}:{gid}".encode()).digest()[:4], "big") % 100
    if bucket < 70:
        return "train"
    return "val" if bucket < 80 else "test"


def build(root: Path, seed: int, eval_names: set[str] | None = None) -> dict:
    entries: dict[str, dict] = {}
    failures = []
    for path in sorted(p for p in root.rglob("*") if p.is_file() and p.suffix.lower() in (".mscz", ".mscx")):
        name = path.relative_to(root).as_posix()
        try:
            xml = read_mscx(path)
            entries[name] = {"key": name_key(path.stem), "digest": hashlib.sha256(xml).hexdigest(),
                             "shingles": shingles(melody_lines(xml))}
        except (ValueError, KeyError, zipfile.BadZipFile, ET.ParseError) as error:
            failures.append({"name": name, "error": type(error).__name__})
    groups, links = group(entries)
    keys = {n: e["key"] for n, e in entries.items()}
    out_groups = []
    for members in groups:
        gid = group_id(members, keys)
        out_groups.append({
            "id": gid, "split": split_of_group(gid, seed), "members": members,
            "in_eval": sorted(m for m in members if eval_names and m in eval_names),
        })
    counts = {s: sum(1 for g in out_groups if g["split"] == s) for s in ("train", "val", "test")}
    files = {s: sum(len(g["members"]) for g in out_groups if g["split"] == s) for s in ("train", "val", "test")}
    return {
        "seed": seed, "rule": {"min_prefix": MIN_PREFIX, "content_jaccard": CONTENT_JACCARD, "shingle": SHINGLE},
        "files": len(entries), "groups": len(out_groups), "group_splits": counts, "file_splits": files,
        "failures": failures, "links": [list(link) for link in links], "members": out_groups,
    }


def source_id_for(copy_name: str) -> str:
    """The id `build_dataset.collect_sources` gives a file passed through `--extra-sources`."""
    path = Path(copy_name)
    return f"{'extz' if path.suffix.lower() == '.mscz' else 'ext'}_{path.stem}"


def stage(groups: dict, root: Path, out_dir: Path, splits: tuple[str, ...], per_group: int = 1) -> dict:
    """Copy `per_group` members of every group in `splits` into `out_dir` for `build_dataset --extra-sources`,
    and write the split map the trainer reads (`train.py --split-map`).

    A group's members are near-duplicates, so the most note-rich ones are taken rather than all of them. A copy
    is named by its main `.mscx` digest — `score_<sha256[:16]>` — so neither the directory nor a source id
    carries a title. Members of a split not asked for are never copied: a test group cannot reach training by
    being staged by mistake.
    """
    out_dir.mkdir(parents=True, exist_ok=True)
    selection, split_map = [], {}
    for entry in groups["members"]:
        if entry["split"] not in splits:
            continue
        ranked = []
        for name in entry["members"]:
            path = root / name
            xml = read_mscx(path)
            notes = sum(len(line) for line in melody_lines(xml))
            ranked.append((-notes, name, hashlib.sha256(xml).hexdigest(), path))
        for minus_notes, name, digest, path in sorted(ranked)[:per_group]:
            copy = f"score_{digest[:16]}{path.suffix.lower()}"
            (out_dir / copy).write_bytes(path.read_bytes())
            split_map[source_id_for(copy)] = entry["split"]
            selection.append({"origin": name, "copy": copy, "group": entry["id"], "split": entry["split"],
                              "melody_notes": -minus_notes})
    (out_dir / "selection.json").write_text(json.dumps(selection, ensure_ascii=False, indent=1) + "\n",
                                            encoding="utf-8")
    (out_dir / "split-map.json").write_text(json.dumps(split_map, indent=1, sort_keys=True) + "\n",
                                            encoding="utf-8")
    return {"staged": len(selection), "by_split": {s: sum(1 for x in selection if x["split"] == s) for s in splits}}


def main(argv=None) -> int:
    parser = argparse.ArgumentParser(description=__doc__.split("\n\n")[0])
    sub = parser.add_subparsers(dest="cmd", required=True)
    group_cmd = sub.add_parser("group", help="group a corpus and split it")
    group_cmd.add_argument("--root", type=Path, required=True)
    group_cmd.add_argument("--seed", type=int, required=True)
    group_cmd.add_argument("--out", type=Path, required=True)
    group_cmd.add_argument("--eval-list", type=Path,
                           help="one corpus-relative name per line, the old eval population")
    stage_cmd = sub.add_parser("stage", help="copy groups' representatives for build_dataset --extra-sources")
    stage_cmd.add_argument("--groups", type=Path, required=True, help="the `group` command's output")
    stage_cmd.add_argument("--root", type=Path, required=True)
    stage_cmd.add_argument("--out-dir", type=Path, required=True)
    stage_cmd.add_argument("--splits", nargs="+", default=["train", "val"], choices=["train", "val", "test"])
    stage_cmd.add_argument("--per-group", type=int, default=1)
    args = parser.parse_args(argv)
    if args.cmd == "stage":
        groups = json.loads(args.groups.read_text(encoding="utf-8"))
        result = stage(groups, args.root.expanduser().resolve(), args.out_dir, tuple(args.splits), args.per_group)
        print(f"[score-groups][stage] staged={result['staged']} by_split={result['by_split']} dir={args.out_dir}")
        return 0
    eval_names = None
    if args.eval_list:
        eval_names = {line.strip() for line in args.eval_list.read_text(encoding="utf-8").splitlines() if line.strip()}
    result = build(args.root.expanduser().resolve(), args.seed, eval_names)
    args.out.write_text(json.dumps(result, ensure_ascii=False, indent=1) + "\n", encoding="utf-8")
    print(f"[score-groups] files={result['files']} groups={result['groups']} "
          f"group_splits={result['group_splits']} file_splits={result['file_splits']} "
          f"failures={len(result['failures'])}")
    return 0


if __name__ == "__main__":
    sys.exit(main())
