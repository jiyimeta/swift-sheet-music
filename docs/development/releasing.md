# Releasing

This document covers cutting a swift-sheet-music version: the release commit,
the CI runs a tag waits for, the tag, and the Android publish the tag starts.
How a change is numbered (major, minor or patch) is in `CONTRIBUTING.md`,
"Versioning and API compatibility".

## Who decides

- **A version is cut only when the owner asks for a release.** Finished work, a
  green CI, or a host waiting on a fix is not such a request. Work that is done
  but not released sits on `main` under `## [Unreleased]`.
- **Pushing `main` is not a release.** An agent may merge to `main` and push it
  with a plain push (never a force push) once the change's gates are green. The
  release heading, the engine version bump and the tag wait for the owner.
- **Before the tag, list everything else that could ride this version** — open
  bugs, gaps noticed during the work, including the ones deliberately left
  alone — each with what including it costs, and let the owner choose. A
  finding raised after the tag costs either a second release or a known bug
  left out.
- **Say so first when a release stops short.** If the release commit is not
  pushed, or pushed but not tagged, the report opens with that: the owner has
  believed a release was out when it was not (2026-10-16).
- A change to audio is not held back for a listening check. What can be
  measured automatically (golden bytes, SMF event lists, mixer program values)
  is a gate; how it sounds is found in use and fixed then (owner, 2026-08-12).

## 1. Pick the number

Fetch first, then read both the newest `## [X.Y.Z]` heading in `origin/main`'s
`CHANGELOG.md` and the newest tag:

```bash
git fetch origin --tags
git show origin/main:CHANGELOG.md | grep -m1 '^## \['
git tag --sort=-creatordate | head -3
```

They can disagree: a release commit has sat on `main` without its tag (3.6.0,
2026-09-22). Numbering from the tags alone collides with that commit; numbering
from the CHANGELOG alone leaves a version with a heading and no tag. When they
disagree, ask the owner which number to use.

## 2. The release commit

One commit, `chore(release): swift-sheet-music X.Y.Z`, containing all three:

- `CHANGELOG.md`: `## [X.Y.Z] - YYYY-MM-DD` inserted directly below
  `## [Unreleased]`.
- `Sources/SheetMusicCore/SheetMusicEngine.swift`:
  `public static let version = "X.Y.Z"`.
- `Tests/SheetMusicTests/EditingTests/SheetMusicEngineTests.swift`: both
  expectations — the version string and `versionStamp`, which is FNV-1a 64 over
  the version's UTF-8 bytes read as a signed `Int64`:

  ```python
  import sys
  h = 0xCBF29CE484222325
  for b in sys.argv[1].encode("utf-8"):
      h = ((h ^ b) * 0x100000001B3) & 0xFFFFFFFFFFFFFFFF
  print(h - (1 << 64) if h >= (1 << 63) else h)
  ```

  Saved as a file and run with `python3 <file> 4.54.0`, it prints
  `-2189198340263026008`, the value the 4.54.0 test expects.

`Scripts/check-engine-version.py` runs in the Lint job on every push and fails
when the constant is not the newest CHANGELOG heading; the Android publish
workflow runs it with `--expect <tag>` and publishes nothing on a mismatch.
Hosts compare `SheetMusicEngine.version` across the JNI boundary to refuse a
mismatched `.so`, so a release that skips the bump defeats that check: from
4.14.2 to 4.45.0 the constant stayed "4.14.1".

## 3. Keep CI to one round

- **Put the release commit in the same push as the last code change.** A
  release-only commit pushed afterwards runs CI again (about 30 minutes), and
  the tag waits for it (4.4.0, 2026-10-07).
- **Run CI on the branch before `main`.** This repository does not use pull
  requests. Dispatch both workflows on the branch:

  ```bash
  gh workflow run ci.yml --ref <branch>
  gh workflow run android-audio.yml --ref <branch>
  ```

  `android-audio.yml` (about 50 minutes) otherwise runs only on a push to
  `main`, and it is where the Kotlin tests run.
- **Push nothing else to `main` while the release commit's CI runs.** `ci.yml`
  cancels an in-progress run when a newer push reaches the same ref
  (`concurrency: ci-${{ github.ref }}`, `cancel-in-progress: true`). After
  2.5.0 a doc commit pushed right behind the release cancelled its run, and the
  tagged commit never had a completed CI (2026-09-04). If that happens, re-run
  the cancelled run.
- The maintainer account bypasses branch protection, so a push to `main` prints
  `Bypassed rule violations … Required status check "Build & test (Apple)"` and
  goes through. That is expected; it is why the tag waits for the runs below.

## 4. Wait for every run, then tag

- **List every run for the release commit and wait for all of them:**

  ```bash
  gh run list --commit <full sha>
  ```

  A push to `main` starts `CI` (Apple, Lint and WebAssembly jobs) and
  `Android audio module`. 3.7.0 was tagged on `CI` alone while its Android run
  was red. Wait for the runs the `main` push started too, not only the
  dispatched branch runs: 4.52.0's `main` run was red on a known load flake
  (`HostedSynthRealTimeTests`, "allocates nothing after warm-up"); re-run such
  a job and see it green before tagging (2026-12-12).
- **Never push `main` and the tag together.** 1.7.0 went out that way with a
  red CI.
- **Tag lightweight, without a `v`:**

  ```bash
  git tag X.Y.Z <sha>
  git push origin X.Y.Z
  ```

  The tag starts `android-publish.yml`, which publishes the three Android
  modules at `X.Y.Z` to GitHub Packages. Releases up to 1.2.2 were tagged
  `vX.Y.Z`; the workflow still accepts that spelling, but do not use it.

## What has turned a release's CI red

- **A new Apple-only source file** that is missing from the Android and
  Apple-free excludes in `Package.swift` (3.7.0's Android run).
- **A wire change without its Kotlin model.** Wirelet's generated codecs refer
  to the hand-written models under
  `Android/SheetMusicAudioAndroid/src/main/kotlin/…/model/` by name; change the
  model in the same commit as the `@WireFormat` or wire-choice change
  (3.6.2–3.7.0, 4.14.0).
- **An assertion on an asset the runner does not have** (a font the test does
  not register, a SoundFont, a `.mscz`). CoreText silently answers an
  unregistered family with the system font, so such a test passes on a machine
  with the font installed and fails on the runner (1.7.0). Register the asset
  the way `TestSupport.installApple` registers the repository's Edwin, or gate
  the test with `.enabled(if:)` as `swiftySynthAssetsAvailable` does.
- **An `AndroidPlaybackEngineTest` that plays without tearing down.** A test
  that calls `engine.play()` ends with `engine.teardown()`; left playing, the
  final drain spins in virtual time until `OutOfMemoryError` (4.33.0).
- **A portable target changed without a wasm run.** Run the wasm tests locally
  (`docs/development/webassembly.md`) or dispatch `ci.yml` on the branch before
  the push (4.6.0).

## Releasing together with another session

When a second session's change joins a release already in progress, it branches
from the head of the release branch so the CHANGELOG does not conflict. The
joining session may fast-forward-push its own commits — the head from before it
merged the release branch — to `main` first. It never pushes the merge commit,
which would carry the release owner's unfinished work into `main`. The release
owner then fast-forwards onto it.
