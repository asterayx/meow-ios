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
trap 'rm -rf "$HEADERS_STAGE"' EXIT

XCFRAMEWORK_OUT="$OUT_DIR/MeowCore.xcframework"

assemble_xcframework_manually() {
    # Fallback when `xcodebuild -create-xcframework` cannot load IDE plugins
    # (common after an Xcode upgrade before `xcodebuild -runFirstLaunch`).
    # The slice layout matches what create-xcframework emits for two static
    # arm64 libraries (device + simulator).
    local out="$1"
    local device_lib="$2"
    local sim_lib="$3"
    local header="$4"

    rm -rf "$out"
    mkdir -p "$out/ios-arm64/Headers" "$out/ios-arm64-simulator/Headers"
    cp "$device_lib" "$out/ios-arm64/libmeow_ios_ffi.a"
    cp "$sim_lib" "$out/ios-arm64-simulator/libmeow_ios_ffi.a"
    cp "$header" "$out/ios-arm64/Headers/meow_core.h"
    cp "$header" "$out/ios-arm64-simulator/Headers/meow_core.h"

    cat >"$out/Info.plist" <<'PLIST'
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0">
<dict>
	<key>AvailableLibraries</key>
	<array>
		<dict>
			<key>BinaryPath</key>
			<string>libmeow_ios_ffi.a</string>
			<key>HeadersPath</key>
			<string>Headers</string>
			<key>LibraryIdentifier</key>
			<string>ios-arm64</string>
			<key>LibraryPath</key>
			<string>libmeow_ios_ffi.a</string>
			<key>SupportedArchitectures</key>
			<array>
				<string>arm64</string>
			</array>
			<key>SupportedPlatform</key>
			<string>ios</string>
		</dict>
		<dict>
			<key>BinaryPath</key>
			<string>libmeow_ios_ffi.a</string>
			<key>HeadersPath</key>
			<string>Headers</string>
			<key>LibraryIdentifier</key>
			<string>ios-arm64-simulator</string>
			<key>LibraryPath</key>
			<string>libmeow_ios_ffi.a</string>
			<key>SupportedArchitectures</key>
			<array>
				<string>arm64</string>
			</array>
			<key>SupportedPlatform</key>
			<string>ios</string>
			<key>SupportedPlatformVariant</key>
			<string>simulator</string>
		</dict>
	</array>
	<key>CFBundlePackageType</key>
	<string>XFWK</string>
	<key>XCFrameworkFormatVersion</key>
	<string>1.0</string>
</dict>
</plist>
PLIST
}

echo "==> xcodebuild -create-xcframework"
if ! xcodebuild -create-xcframework \
    -library "$DEVICE_LIB" -headers "$HEADERS_STAGE" \
    -library "$SIM_LIB" -headers "$HEADERS_STAGE" \
    -output "$XCFRAMEWORK_OUT"
then
    echo "warning: xcodebuild -create-xcframework failed" >&2
    echo "         (often IDESimulatorFoundation / DVTDownloads mismatch after an Xcode upgrade)" >&2
    echo "         falling back to a hand-assembled XCFramework; still fix Xcode with:" >&2
    echo "           sudo xcode-select -s /Applications/Xcode.app" >&2
    echo "           sudo xcodebuild -runFirstLaunch" >&2
    echo "         or open Xcode.app once to finish installing components" >&2
    assemble_xcframework_manually \
        "$XCFRAMEWORK_OUT" \
        "$DEVICE_LIB" \
        "$SIM_LIB" \
        "$HEADER_DST"
fi

echo "==> wrote $XCFRAMEWORK_OUT"
