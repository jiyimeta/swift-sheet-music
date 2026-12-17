import json
import zipfile

from generate import build_dataset, score_groups


def mscx(*staves):
    """A minimal MuseScore 3/4 document: one Staff per argument, one single-note Chord per pitch."""
    body = "".join(
        "<Staff><Measure><voice>"
        + "".join(f"<Chord><Note><pitch>{p}</pitch></Note></Chord>" for p in pitches)
        + "</voice></Measure></Staff>"
        for pitches in staves)
    return f'<?xml version="1.0"?><museScore version="4.20"><Score>{body}</Score></museScore>'.encode()


def write_mscz(path, xml):
    with zipfile.ZipFile(path, "w") as archive:
        archive.writestr("score.mscx", xml)


TUNE = [60, 62, 64, 65, 67, 69, 71, 72, 71, 69, 67, 65, 64, 62, 60, 67, 64, 60]
OTHER = [50, 57, 53, 55, 52, 59, 48, 58, 51, 56, 49, 54, 61, 47, 63, 46, 66, 45]


def test_version_markers_leave_the_song_name():
    keys = {score_groups.name_key(s) for s in
            ["Centuries", "Centuries2 v1.2", "CENTURIES_long", "Centuries (1)", "Centuries_ver1.3", "Ｃｅｎｔｕｒｉｅｓ"]}
    assert keys == {"centuries"}


def test_a_latin_version_word_inside_another_word_is_kept():
    assert score_groups.name_key("Never_Enough") == "neverenough"
    assert score_groups.name_key("Belong") == "belong"
    assert score_groups.name_key("Evolution_of_Michael_Jackson") == "evolutionofmichaeljackson"


def test_japanese_version_words_go():
    assert score_groups.name_key("Memory_改訂版") == score_groups.name_key("Memory")
    assert score_groups.name_key("Groovynight_ソロ追加ver") == "groovynight"


def test_a_name_prefix_links_an_arrangement():
    entries = {
        "SHINY_DAYS.mscz": {"key": "shinydays", "digest": "a", "shingles": set()},
        "SHINY_DAYS_extended.mscz": {"key": "shinydaysextended", "digest": "b", "shingles": set()},
        "Demo.mscz": {"key": "demo", "digest": "c", "shingles": set()},
        "Demonstration.mscz": {"key": "demonstration", "digest": "d", "shingles": set()},
    }
    groups, _ = score_groups.group(entries)
    assert ["SHINY_DAYS.mscz", "SHINY_DAYS_extended.mscz"] in groups
    # `demo` is shorter than MIN_PREFIX: a short name says too little to merge on.
    assert ["Demo.mscz"] in groups and ["Demonstration.mscz"] in groups


def test_the_same_tune_transposed_under_another_name_is_one_group(tmp_path):
    write_mscz(tmp_path / "A song.mscz", mscx(TUNE))
    write_mscz(tmp_path / "Unrelated title.mscz", mscx([p + 5 for p in TUNE]))
    write_mscz(tmp_path / "Third.mscz", mscx(OTHER))
    result = score_groups.build(tmp_path, seed=1)
    members = [g["members"] for g in result["members"]]
    assert ["A song.mscz", "Unrelated title.mscz"] in members
    assert ["Third.mscz"] in members
    assert any(link[2].startswith("content:") for link in result["links"])


def test_exact_bytes_link_and_failures_are_counted_not_fatal(tmp_path):
    write_mscz(tmp_path / "x.mscz", mscx(OTHER))
    write_mscz(tmp_path / "y.mscz", mscx(OTHER))
    (tmp_path / "broken.mscz").write_bytes(b"not a zip")
    result = score_groups.build(tmp_path, seed=1)
    assert [["x.mscz", "y.mscz"]] == [g["members"] for g in result["members"]]
    assert result["failures"] == [{"name": "broken.mscz", "error": "BadZipFile"}]


def tune(index, length=24):
    """A different pseudo-random line per index (an LCG, so the test needs no seeded global state)."""
    state, out = index * 7919 + 17, []
    for _ in range(length):
        state = (state * 1103515245 + 12345) % 2**31
        out.append(48 + state % 30)
    return out


def test_every_version_of_a_song_shares_one_split(tmp_path):
    for index in range(30):
        title = f"Title{chr(97 + index // 26)}{chr(97 + index % 26)}"
        write_mscz(tmp_path / f"{title}.mscz", mscx(tune(index)))
        write_mscz(tmp_path / f"{title}_long.mscz", mscx(tune(index) + tune(index)))
    result = score_groups.build(tmp_path, seed=7)
    assert result["groups"] == 30
    for entry in result["members"]:
        assert len(entry["members"]) == 2
    assert {g["split"] for g in result["members"]} <= {"train", "val", "test"}


def test_the_split_is_a_pure_function_of_seed_and_group():
    assert score_groups.split_of_group("abc", 3) == score_groups.split_of_group("abc", 3)
    seen = {score_groups.split_of_group(f"g{i}", 3) for i in range(200)}
    assert seen == {"train", "val", "test"}


def test_stage_copies_the_richest_member_of_the_asked_splits_only(tmp_path):
    corpus = tmp_path / "corpus"
    corpus.mkdir()
    write_mscz(corpus / "Song.mscz", mscx(TUNE[:10]))
    write_mscz(corpus / "Song_long.mscz", mscx(TUNE))
    write_mscz(corpus / "Held.mscz", mscx(OTHER))
    groups = {"members": [
        {"id": "g1", "split": "train", "members": ["Song.mscz", "Song_long.mscz"], "in_eval": []},
        {"id": "g2", "split": "test", "members": ["Held.mscz"], "in_eval": []},
    ]}
    out = tmp_path / "staged"
    result = score_groups.stage(groups, corpus, out, ("train", "val"))
    assert result == {"staged": 1, "by_split": {"train": 1, "val": 0}}
    copies = sorted(p.name for p in out.glob("*.mscz"))
    digest = score_groups.hashlib.sha256(score_groups.read_mscx(corpus / "Song_long.mscz")).hexdigest()
    assert copies == [f"score_{digest[:16]}.mscz"]
    split_map = json.loads((out / "split-map.json").read_text())
    assert split_map == {f"extz_score_{digest[:16]}": "train"}
    selection = json.loads((out / "selection.json").read_text())
    assert [s["origin"] for s in selection] == ["Song_long.mscz"]


def test_a_staged_source_id_matches_build_dataset(tmp_path):
    # Pinned against the builder itself, not a copy of its rule: the split map is useless if the ids drift.
    (tmp_path / "score_ab.mscz").write_bytes(b"")
    (tmp_path / "score_cd.mscx").write_bytes(b"")
    built = {s["source_id"] for s in build_dataset.collect_sources(0, 0, [tmp_path], coverage=False)
             if s["kind"].startswith("extra_")}
    assert built == {score_groups.source_id_for("score_ab.mscz"), score_groups.source_id_for("score_cd.mscx")}


def test_the_old_eval_population_is_marked(tmp_path):
    write_mscz(tmp_path / "a.mscz", mscx(TUNE))
    result = score_groups.build(tmp_path, seed=1, eval_names={"a.mscz"})
    assert result["members"][0]["in_eval"] == ["a.mscz"]
