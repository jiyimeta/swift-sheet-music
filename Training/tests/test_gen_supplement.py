import xml.etree.ElementTree as ET
from collections import Counter

from generate import gen_clefctx, gen_supplement, validate_mscx


def test_deterministic_seed_sensitive_and_named():
    a = gen_supplement.supplement_sources(7)
    assert a == gen_supplement.supplement_sources(7)
    assert a != gen_supplement.supplement_sources(8)
    ids = [source_id for source_id, _ in a]
    assert len(ids) == len(set(ids))
    assert sum(i.startswith("sup_g8va_") for i in ids) == gen_supplement.G8VA_SOURCES
    assert sum(i.startswith("sup_smallflag_") for i in ids) == gen_supplement.SMALL_FLAG_SOURCES
    assert sum(i.startswith("sup_color_") for i in ids) == gen_supplement.COLOR_SOURCES


def test_every_source_is_measure_valid():
    for source_id, text in gen_supplement.supplement_sources(7):
        assert ET.fromstring(text).get("version") == "3.02"
        assert list(validate_mscx.measure_problems(text)) == [], source_id


def test_g8va_is_the_commonest_octave_clef_and_two_octave_clefs_stay_out():
    joined = "\n".join(t for _, t in gen_supplement.g8va_sources(7, count=40))
    seen = Counter({token: joined.count(f"<defaultClef>{token}</defaultClef>") for token in gen_clefctx.CLEF_BASES})
    others = [seen[t] for t in ("G8vb", "F8va", "F8vb", "C3")]
    assert seen["G8va"] > 2 * max(others), seen
    assert all(seen[t] == 0 for t in gen_clefctx._RARE), seen


def test_clefctx_defaults_are_unchanged_by_the_new_arguments():
    assert gen_clefctx.clefctx_sources(7, 3) == gen_clefctx.clefctx_sources(
        7, 3, draw_clef=gen_clefctx._draw_clef, prefix="clx")


def test_small_flag_sources_put_unbeamed_short_notes_on_a_small_staff():
    for _, text in gen_supplement.small_flag_sources(7):
        root = ET.fromstring(text)
        parts = root.findall("Score/Part")
        assert [p.findtext("Staff/StaffType/small") for p in parts] == ["1", None]
        small_staff = root.findall("Score/Staff")[0]
        chords = small_staff.findall(".//Chord")
        assert chords
        assert {c.findtext("durationType") for c in chords} == {"eighth", "16th"}
        assert all(c.findtext("BeamMode") == "no" for c in chords)


def test_color_sources_color_most_notes_with_the_listed_colors():
    colored = plain = 0
    for _, text in gen_supplement.color_sources(7):
        for note in ET.fromstring(text).iter("Note"):
            color = note.find("color")
            if color is None:
                plain += 1
                continue
            colored += 1
            assert tuple(int(color.get(k)) for k in "rgb") in gen_supplement.COLORS
    assert colored > plain > 0, (colored, plain)


def test_main_writes_one_file_per_source(tmp_path):
    assert gen_supplement.main(["--seed", "7", "--out", str(tmp_path)]) == 0
    written = sorted(p.stem for p in tmp_path.glob("*.mscx"))
    assert written == sorted(i for i, _ in gen_supplement.supplement_sources(7))


def test_midclef_sources_are_valid_deterministic_and_separate_from_the_default_family():
    a = gen_supplement.midclef_sources(7)
    assert a == gen_supplement.midclef_sources(7)
    assert a != gen_supplement.midclef_sources(8)
    assert [i for i, _ in a] == [f"sup_midclef_{n:04d}" for n in range(gen_supplement.MIDCLEF_SOURCES)]
    assert not any(i.startswith("sup_midclef_") for i, _ in gen_supplement.supplement_sources(7))
    for source_id, text in a:
        assert ET.fromstring(text).get("version") == "3.02"
        assert list(validate_mscx.measure_problems(text)) == [], source_id


def test_midclef_changes_restate_g8vb_most_and_never_use_two_octave_clefs():
    changes = Counter()
    for _, text in gen_supplement.midclef_sources(7, count=40):
        for clef in ET.fromstring(text).iter("Clef"):
            changes[clef.findtext("concertClefType")] += 1
    assert sum(changes.values()) > 200, changes
    assert changes["G8vb"] == max(changes.values()), changes
    assert all(changes[t] == 0 for t in gen_clefctx._RARE), changes
    for _, text in gen_supplement.midclef_sources(7, count=40):
        assert all(f"<defaultClef>{t}</defaultClef>" not in text for t in gen_clefctx._RARE)


def test_a_change_returns_to_the_staff_default_and_never_repeats_the_clef_in_force():
    for _, text in gen_supplement.midclef_sources(7, count=20):
        root = ET.fromstring(text)
        defaults = [p.findtext("Staff/defaultClef") or "G" for p in root.findall("Score/Part")]
        for staff, default in zip(root.findall("Score/Staff"), defaults):
            current = default
            for clef in staff.iter("Clef"):
                token = clef.findtext("concertClefType")
                assert token != current
                current = token


def test_main_writes_the_midclef_family_alone(tmp_path):
    assert gen_supplement.main(["--seed", "7", "--family", "midclef", "--out", str(tmp_path)]) == 0
    written = sorted(p.stem for p in tmp_path.glob("*.mscx"))
    assert written == [i for i, _ in gen_supplement.midclef_sources(7)]
