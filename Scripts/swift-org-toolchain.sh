#!/usr/bin/env bash
# The open-source swift.org Swift toolchain the Android and WebAssembly cross-compiles need, and the host SDK it can
# run against.
#
#   Scripts/swift-org-toolchain.sh            prints the toolchain's bin directory, or exits 1 when it is not installed
#   Scripts/swift-org-toolchain.sh host-sdk   prints a macOS SDK path to export as SDKROOT, or exits 1 when the
#                                             active Xcode's SDK is fine as it is (or no usable SDK exists)
#
# Cross-compiling needs that toolchain rather than the one Xcode ships — Apple's fork rejects the Android SDK's
# pre-built Foundation module, and it has no WebAssembly backend at all. See README "Toolchain".
#
# Two locations are searched because the .pkg installs to either, depending on how it was run:
#
#   installer -pkg … -target /                        → /Library/Developer/Toolchains
#   installer -pkg … -target CurrentUserHomeDirectory → ~/Library/Developer/Toolchains
#
# The first needs an administrator password; the second does not, which is what makes an unattended setup possible.
# Xcode and `xcrun --toolchain` read both. The system location wins when both are present, so a machine-wide install
# still takes precedence over a stale per-user one.
#
# Override the version with SWIFT_ORG_TOOLCHAIN_VERSION when bumping.
#
# `host-sdk` exists because the toolchain's HOST-side compiles (the package manifest, build-tool plugins, macros) run
# against the macOS SDK of the active Xcode, and swift-6.3.3-RELEASE cannot compile any `Package.swift` against the
# macOS 27 SDK (`unknown argument: '-target-arch-variant'`, or a crash expanding the signature of `ProcessInfo`).
# The Command Line Tools' macOS 26.x SDK makes it work again. The cross-compiled code itself is unaffected — its SDK
# is the Android artifact bundle or the Wasm SDK — so this only decides which macOS headers the tooling sees. On a
# machine whose Xcode SDK is older than 27 (every CI runner), or with no Command Line Tools SDK installed, it exits 1
# and the caller leaves SDKROOT alone.
#
# Usage:
#   if bin="$(Scripts/swift-org-toolchain.sh)"; then export PATH="$bin:$PATH"; fi
#   if sdk="$(Scripts/swift-org-toolchain.sh host-sdk)"; then export SDKROOT="$sdk"; fi
set -euo pipefail

VERSION="${SWIFT_ORG_TOOLCHAIN_VERSION:-swift-6.3.3-RELEASE}"
# The first macOS SDK major this toolchain cannot compile a manifest against.
HOST_SDK_MAJOR_LIMIT=27

toolchain_bin() {
    for base in "/Library/Developer/Toolchains" "$HOME/Library/Developer/Toolchains"; do
        candidate="$base/$VERSION.xctoolchain/usr/bin"
        if [ -x "$candidate/swift" ]; then
            printf '%s\n' "$candidate"
            return 0
        fi
    done
    return 1
}

host_sdk() {
    # Honor an explicit choice.
    if [ -n "${SDKROOT:-}" ]; then
        printf '%s\n' "$SDKROOT"
        return 0
    fi
    command -v xcrun >/dev/null 2>&1 || return 1
    active="$(xcrun --sdk macosx --show-sdk-version 2>/dev/null || true)"
    major="${active%%.*}"
    [ -n "$major" ] || return 1
    [ "$major" -ge "$HOST_SDK_MAJOR_LIMIT" ] || return 1
    # The newest Command Line Tools SDK below the limit, if one is installed.
    best=""
    for sdk in /Library/Developer/CommandLineTools/SDKs/MacOSX[0-9]*.[0-9]*.sdk; do
        [ -d "$sdk" ] || continue
        name="$(basename "$sdk" .sdk)"
        ver="${name#MacOSX}"
        [ "${ver%%.*}" -lt "$HOST_SDK_MAJOR_LIMIT" ] || continue
        if [ -z "$best" ] || [ "$(printf '%s\n%s\n' "${best##*MacOSX}" "$ver" | sort -V | tail -1)" = "$ver" ]; then
            best="$sdk"
        fi
    done
    [ -n "$best" ] || return 1
    printf '%s\n' "$best"
}

case "${1:-bin}" in
    bin) toolchain_bin ;;
    host-sdk) host_sdk ;;
    *) echo "usage: $0 [bin|host-sdk]" >&2; exit 2 ;;
esac
