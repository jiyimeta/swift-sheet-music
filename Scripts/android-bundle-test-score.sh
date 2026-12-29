#!/usr/bin/env bash
# Copies the assets you supply into the Android example's assets directory. All destinations are gitignored.
#
# Usage:
#   Scripts/android-bundle-test-score.sh <score.mscz> [soundfont.sf2] [click-dir]
#
#   score.mscz     -> app/src/main/assets/test.mscz
#   soundfont.sf2  -> app/src/main/assets/gm.sf2 (audio playback)
#   click-dir      -> its click_strong.wav and click_weak.wav (custom metronome click)
#
# Without a SoundFont the app builds and parses scores normally; the
# Play button remains disabled (engine state stays STOPPED after prepare
# fails with AudioBackendException.NoSoundfont). GeneralUser GS from
# schristiancollins.com is a free General MIDI SoundFont.
set -euo pipefail

if [[ $# -lt 1 || $# -gt 3 ]]; then
    echo "usage: $0 <score.mscz> [soundfont.sf2] [click-dir]" >&2
    exit 2
fi

SRC_MSCZ="$1"
SRC_SF2="${2:-}"
CLICK_DIR="${3:-}"

for src in "$SRC_MSCZ" ${SRC_SF2:+"$SRC_SF2"}; do
    if [[ ! -f "$src" ]]; then
        echo "error: $src not found" >&2
        exit 1
    fi
done

ROOT="$(cd "$(dirname "$0")/.." && pwd -P)"
ASSETS_DIR="$ROOT/Examples/Android/app/src/main/assets"

mkdir -p "$ASSETS_DIR"
cp "$SRC_MSCZ" "$ASSETS_DIR/test.mscz"
echo "copied $SRC_MSCZ -> $ASSETS_DIR/test.mscz"

if [[ -n "$SRC_SF2" ]]; then
    cp "$SRC_SF2" "$ASSETS_DIR/gm.sf2"
    echo "copied $SRC_SF2 -> $ASSETS_DIR/gm.sf2"
elif [[ ! -f "$ASSETS_DIR/gm.sf2" ]]; then
    echo "WARNING: no SoundFont given — audio will be silent." >&2
fi

# ── click_strong.wav / click_weak.wav (optional — custom metronome click) ────
# When both are present the example app passes them to AndroidPlaybackEngine
# via a MetronomeClickProvider, so the metronome plays these samples instead of
# the GM drum-kit. Absent → the metronome falls back to GM (DefaultGm).

[[ -n "$CLICK_DIR" ]] || exit 0

for click in click_strong click_weak; do
    src="$CLICK_DIR/$click.wav"
    dst="$ASSETS_DIR/$click.wav"
    if [[ -f "$src" ]]; then
        cp "$src" "$dst"
        echo "copied $src -> $dst"
    else
        echo "note: $src not found — metronome uses the GM drum-kit click" >&2
    fi
done
