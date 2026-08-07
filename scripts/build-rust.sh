#!/usr/bin/env bash
# Build meow-ios-ffi for iOS device + simulator and pack into an XCFramework.
set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
ROOT="$(cd "$SCRIPT_DIR/.." && pwd)"
CRATE_DIR="$ROOT/core/rust/meow-ios-ffi"
OUT_DIR="$ROOT/MeowCore/Frameworks"
HEADER_SRC="$CRATE_DIR/include/meow_core.h"
HEADER_DST="$ROOT/MeowCore/include/meow_core.h"

TARGETS_REQUIRED=(aarch64-apple-ios aarch64-apple-ios-sim)
PROFILE="release"

# Match the iOS deployment target declared in project.yml so the Rust static
# libs and the Xcode targets agree on LC_BUILD_VERSION minos.
export IPHONEOS_DEPLOYMENT_TARGET="${IPHONEOS_DEPLOYMENT_TARGET:-17.0}"

# Prefer rustup's shims. A Homebrew / standalone `cargo` on PATH often has no
# iOS std even when `rustup target list --installed` looks fine — that is the
# usual cause of `error[E0463]: can't find crate for core` for aarch64-apple-ios.
if ! command -v rustup >/dev/null 2>&1; then
    echo "error: rustup is required to build MeowCore for iOS" >&2
    echo "  install from https://rustup.rs (do not use Homebrew rust for iOS targets)" >&2
    exit 1
fi

# Resolve the cargo/rustc rustup will actually drive for this directory.
CARGO="$(rustup which cargo)"
RUSTC="$(rustup which rustc)"
SYSROOT="$("$RUSTC" --print sysroot)"
ACTIVE_TOOLCHAIN="$(rustup show active-toolchain 2>/dev/null | awk '{print $1}')"

echo "==> rust toolchain"
echo "    rustup:     $(command -v rustup)"
echo "    toolchain:  ${ACTIVE_TOOLCHAIN:-unknown}"
echo "    cargo:      $CARGO  ($("$CARGO" --version))"
echo "    rustc:      $RUSTC  ($("$RUSTC" --version))"
echo "    sysroot:    $SYSROOT"

# Guard against a non-rustup cargo shadowing PATH later in the script.
if [[ "$(command -v cargo)" != "$CARGO" ]]; then
    echo "warning: PATH cargo ($(command -v cargo)) differs from rustup cargo ($CARGO)" >&2
    echo "         using rustup's cargo for this build" >&2
fi

ensure_ios_std() {
    local target="$1"
    local std_dir="$SYSROOT/lib/rustlib/$target"
    if [[ -d "$std_dir" ]]; then
        return 0
    fi

    echo "==> Adding rust-std for $target (toolchain=${ACTIVE_TOOLCHAIN:-default})"
    if [[ -n "${ACTIVE_TOOLCHAIN:-}" ]]; then
        rustup target add --toolchain "$ACTIVE_TOOLCHAIN" "$target"
    else
        rustup target add "$target"
    fi

    # Re-resolve sysroot in case rustup switched components under us.
    SYSROOT="$("$RUSTC" --print sysroot)"
    std_dir="$SYSROOT/lib/rustlib/$target"
    if [[ ! -d "$std_dir" ]]; then
        echo "error: $target std still missing after rustup target add" >&2
        echo "  expected: $std_dir" >&2
        echo "  active toolchain: ${ACTIVE_TOOLCHAIN:-unknown}" >&2
        echo "  rustc: $RUSTC" >&2
        echo "  hint: rustup target list --toolchain ${ACTIVE_TOOLCHAIN:-stable} --installed" >&2
        echo "  hint: ensure \`which cargo\` is ~/.cargo/bin/cargo (rustup), not Homebrew" >&2
        exit 1
    fi
}

for target in "${TARGETS_REQUIRED[@]}"; do
    ensure_ios_std "$target"
done

cd "$CRATE_DIR"

echo "==> cargo build --target aarch64-apple-ios (device)"
"$CARGO" build --release --target aarch64-apple-ios

echo "==> cargo build --target aarch64-apple-ios-sim (simulator)"
"$CARGO" build --release --target aarch64-apple-ios-sim

DEVICE_LIB="$CRATE_DIR/target/aarch64-apple-ios/$PROFILE/libmeow_ios_ffi.a"
SIM_LIB="$CRATE_DIR/target/aarch64-apple-ios-sim/$PROFILE/libmeow_ios_ffi.a"

if [[ ! -f "$DEVICE_LIB" || ! -f "$SIM_LIB" ]]; then
    echo "error: expected static libs missing" >&2
    exit 1
fi

mkdir -p "$OUT_DIR"
rm -rf "$OUT_DIR/MeowCore.xcframework" "$OUT_DIR/MihomoCore.xcframework"

# Ensure the header we ship to Swift matches what cbindgen emitted.
if [[ -f "$HEADER_SRC" ]]; then
    cp "$HEADER_SRC" "$HEADER_DST"
fi
# Drop the old header path if a stale copy lingers from before the rename.
rm -f "$ROOT/MeowCore/include/mihomo_core.h"

HEADERS_STAGE="$(mktemp -d)"
cp "$HEADER_DST" "$HEADERS_STAGE/meow_core.h"

echo "==> xcodebuild -create-xcframework"
xcodebuild -create-xcframework \
    -library "$DEVICE_LIB" -headers "$HEADERS_STAGE" \
    -library "$SIM_LIB" -headers "$HEADERS_STAGE" \
    -output "$OUT_DIR/MeowCore.xcframework"

rm -rf "$HEADERS_STAGE"
echo "==> wrote $OUT_DIR/MeowCore.xcframework"
