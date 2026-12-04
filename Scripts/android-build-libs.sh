#!/usr/bin/env bash
# Build SheetMusicAndroidJNI for each enabled Android ABI and stage .so files
# (plus Swift runtime stubs) into Android/SheetMusicAndroid/src/main/jniLibs/.
set -euo pipefail

# Use the open-source swift.org toolchain paired with the Android SDK.
# Prepend it to PATH so plain `swift` resolves to it — the swiftly shim on
# some hosts ignores TOOLCHAINS, and Apple's Xcode swiftc produces
# incompatible swiftmodules.
if TOOLCHAIN_BIN="$("$(dirname "$0")/swift-org-toolchain.sh")"; then
    export PATH="$TOOLCHAIN_BIN:$PATH"
fi
# Under Xcode 27 the toolchain cannot compile Package.swift against Xcode's macOS SDK; see swift-org-toolchain.sh.
if HOST_SDK="$("$(dirname "$0")/swift-org-toolchain.sh" host-sdk)"; then
    export SDKROOT="$HOST_SDK"
fi
export SWIFT_SHEET_MUSIC_ANDROID=1
# Links the library with Scripts/android-jni-exports.map, so it exports its Java_* entry points and nothing else.
# Only this build sets it: see `isJNILibraryBuild` in Package.swift.
export SWIFT_SHEET_MUSIC_JNI_LIBRARY=1

ROOT="$(cd "$(dirname "$0")/.." && pwd -P)"
JNI_DIR="$ROOT/Android/SheetMusicAndroid/src/main/jniLibs"
SDK_BUNDLE="$HOME/Library/org.swift.swiftpm/swift-sdks/swift-6.3.3-RELEASE_android.artifactbundle"
# `--swift-sdk <triple>` filters by triple, and more than one installed bundle can match it (a
# 6.3.2 and a 6.3.3 Android SDK both answer to `aarch64-unknown-linux-android28`). SwiftPM then
# picks one and only warns — so the library could be compiled against 6.3.2's SDK while the
# runtime staged below comes out of the 6.3.3 bundle named in SDK_BUNDLE. Point the search at a
# directory holding just that bundle so exactly one candidate matches.
if [[ ! -d "$SDK_BUNDLE" ]]; then
    echo "error: Swift Android SDK not found at $SDK_BUNDLE" >&2
    exit 1
fi
SDK_SEARCH_DIR="$(mktemp -d)"
trap 'rm -rf "$SDK_SEARCH_DIR"' EXIT
ln -s "$SDK_BUNDLE" "$SDK_SEARCH_DIR/$(basename "$SDK_BUNDLE")"

# Actual layout (Swift 6.3.3 Android SDK):
#   $SDK_BUNDLE/swift-android/swift-resources/usr/lib/swift-<arch>/android/libswiftCore.so
# The plan-assumed path ($SDK_BUNDLE/swift-android/sysroot/usr/lib/<arch>)
# does not exist in this release; use swift-resources instead.
RUNTIME_BASE="$SDK_BUNDLE/swift-android/swift-resources/usr/lib"

# Locate the NDK so we can also stage libc++_shared.so per ABI. The Swift
# runtime depends on it but it's an NDK artifact, not part of the Swift
# Android SDK. Honour ANDROID_NDK_HOME if set, else auto-discover under
# $ANDROID_HOME/ndk/<version>/ (pick the newest version present).
if [[ -z "${ANDROID_NDK_HOME:-}" ]]; then
    sdk_root="${ANDROID_HOME:-$HOME/Library/Android/sdk}"
    if [[ -d "$sdk_root/ndk" ]]; then
        ANDROID_NDK_HOME="$(ls -d "$sdk_root"/ndk/*/ 2>/dev/null | sort -V | tail -1 | sed 's:/$::')"
    fi
fi
if [[ -z "${ANDROID_NDK_HOME:-}" || ! -d "$ANDROID_NDK_HOME" ]]; then
    echo "error: could not locate Android NDK; set ANDROID_NDK_HOME" >&2
    exit 1
fi
NDK_LIB_BASE="$ANDROID_NDK_HOME/toolchains/llvm/prebuilt/darwin-x86_64/sysroot/usr/lib"
# Reads each staged library's DT_NEEDED entries, so only the runtime libraries something loads are staged.
READELF="$ANDROID_NDK_HOME/toolchains/llvm/prebuilt/darwin-x86_64/bin/llvm-readelf"
if [[ ! -x "$READELF" ]]; then
    echo "error: llvm-readelf not found at $READELF" >&2
    exit 1
fi

mkdir -p "$JNI_DIR"

# Each entry: "<triple>:<abi>:<swift-arch-dir>:<ndk-triple>"
# Bash 3.2 (macOS default) doesn't support declare -A; use a plain array of colon-delimited tuples.
TARGETS=(
    "aarch64-unknown-linux-android28:arm64-v8a:swift-aarch64:aarch64-linux-android"
    "x86_64-unknown-linux-android28:x86_64:swift-x86_64:x86_64-linux-android"
    "armv7-unknown-linux-android28:armeabi-v7a:swift-armv7:arm-linux-androideabi"
)

# Allow restricting to a subset of ABIs for faster local iteration.
# Comma-separated list of ABI names (e.g. "arm64-v8a", "x86_64",
# "arm64-v8a,x86_64").
#
# The DEFAULT is deliberately not "all of TARGETS": armeabi-v7a is opt-in.
# It builds — the Swift Android SDK carries `armv7-unknown-linux-android28`
# and a `swift-armv7` runtime, the NDK has the matching sysroot, and the
# audio module's Oboe dependency ships the ABI — but adding it to
# every local build and every CI run costs a third full cross-compile of the
# package, roughly a third more wall clock, for an ABI whose share of API-28+
# devices is small and shrinking. Opt in with
# `SHEET_MUSIC_ANDROID_ABIS=arm64-v8a,x86_64,armeabi-v7a` when producing a
# release that needs it.
SHEET_MUSIC_ANDROID_ABIS="${SHEET_MUSIC_ANDROID_ABIS:-arm64-v8a,x86_64}"
filtered=()
for entry in "${TARGETS[@]}"; do
    rest="${entry#*:}"
    abi="${rest%%:*}"
    if [[ ",${SHEET_MUSIC_ANDROID_ABIS}," == *",${abi},"* ]]; then
        filtered+=("$entry")
    fi
done
if [[ ${#filtered[@]} -eq 0 ]]; then
    echo "error: SHEET_MUSIC_ANDROID_ABIS='${SHEET_MUSIC_ANDROID_ABIS}' matched no known ABIs" >&2
    exit 1
fi
TARGETS=("${filtered[@]}")
echo "==> Building ABIs: ${SHEET_MUSIC_ANDROID_ABIS}"

for entry in "${TARGETS[@]}"; do
    triple="${entry%%:*}"
    rest="${entry#*:}"
    abi="${rest%%:*}"
    rest="${rest#*:}"
    arch="${rest%%:*}"
    ndk_triple="${rest#*:}"

    echo
    echo "==> Building libSheetMusicAndroidJNI.so for $abi ($triple)"
    swift build --package-path "$ROOT" \
                --product SheetMusicAndroidJNI \
                --swift-sdks-path "$SDK_SEARCH_DIR" \
                --swift-sdk "$triple" \
                -c release

    src_so="$ROOT/.build/$triple/release/libSheetMusicAndroidJNI.so"
    dst_dir="$JNI_DIR/$abi"
    # Clean stale artifacts (e.g. a previous run's libSheetMusicJNI.so under
    # the old product name, or runtime .so files that were renamed/removed
    # in an SDK update) so APK stays lean and there are no surprises.
    rm -rf "$dst_dir"
    mkdir -p "$dst_dir"
    cp "$src_so" "$dst_dir/"

    # swift-java's SwiftJava runtime ships as its own .so; stage it so the
    # JNI library can resolve symbols at load time.
    cp "$ROOT/.build/$triple/release/libSwiftJava.so" "$dst_dir/"

    echo "==> Staging Swift runtime stubs into $dst_dir"
    runtime_src="$RUNTIME_BASE/$arch/android"
    if [[ ! -d "$runtime_src" ]]; then
        echo "error: Swift runtime not found at $runtime_src" >&2
        echo "      Re-derive the path from your installed Swift Android SDK." >&2
        exit 1
    fi
    # Stage the runtime libraries the two libraries above load, and the ones those load in turn — the DT_NEEDED
    # closure, read from the binaries rather than listed by hand. libswiftCore.so is seeded as well because the Java
    # side loads it by name. Copying the whole runtime directory shipped seven libraries nothing loads
    # (FoundationNetworking, FoundationXML, _Differentiation, SwiftOnoneSupport, Distributed, RegexBuilder, _Volatile:
    # 6 MB per ABI) in every consumer's APK. A host's own Swift library that needs one of them stages it itself.
    staged=""
    pending=(libSheetMusicAndroidJNI.so libSwiftJava.so libswiftCore.so)
    while [[ ${#pending[@]} -gt 0 ]]; do
        lib="${pending[0]}"
        if [[ ${#pending[@]} -gt 1 ]]; then pending=("${pending[@]:1}"); else pending=(); fi
        if [[ ! -f "$dst_dir/$lib" ]]; then
            cp -L "$runtime_src/$lib" "$dst_dir/"
            staged="$staged $lib"
        fi
        for dep in $("$READELF" -d "$dst_dir/$lib" | sed -n 's/.*(NEEDED).*\[\(.*\)\]/\1/p'); do
            if [[ -f "$runtime_src/$dep" && ! -f "$dst_dir/$dep" ]]; then
                pending+=("$dep")
            fi
        done
    done
    echo "    runtime:$staged"

    # libswiftCore.so links against libc++_shared.so (NDK C++ runtime),
    # which is NOT staged by the Swift Android SDK. Pull it from the NDK.
    ndk_libcxx="$NDK_LIB_BASE/$ndk_triple/libc++_shared.so"
    if [[ -f "$ndk_libcxx" ]]; then
        cp -L "$ndk_libcxx" "$dst_dir/"
    else
        echo "error: libc++_shared.so not found at $ndk_libcxx" >&2
        exit 1
    fi
done

# Stage swift-java-generated Java bindings into the Android module's
# sources. We copy rather than referencing the SwiftPM plugin output
# directly so the Android Gradle Plugin sees stable input paths under
# version control conventions, and so editor / lint tooling resolves
# imports without needing to know about .build/plugins/.../.
GEN_JAVA_SRC="$ROOT/.build/plugins/outputs/$(basename "$ROOT")/SheetMusicAndroidJNI/destination/JExtractSwiftPlugin/src/generated/java"
GEN_JAVA_DST="$ROOT/Android/SheetMusicAndroid/src/main/java-generated"
if [[ -d "$GEN_JAVA_SRC" ]]; then
    echo
    echo "==> Staging generated Java bindings → $GEN_JAVA_DST"
    rm -rf "$GEN_JAVA_DST"
    mkdir -p "$GEN_JAVA_DST"
    cp -R "$GEN_JAVA_SRC"/. "$GEN_JAVA_DST/"
else
    echo "warning: generated Java bindings not found at $GEN_JAVA_SRC" >&2
    echo "         did the build complete cleanly?" >&2
fi

echo
echo "Done. libSheetMusicAndroidJNI.so + libSwiftJava.so + runtime staged under:"
echo "  $JNI_DIR/{arm64-v8a,x86_64}/"
echo
echo "Next: place ~/Desktop/test.mscz and run"
echo "      Scripts/android-bundle-test-score.sh"
