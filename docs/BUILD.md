# meow-ios build guide

> **Status:** bootstrap. The numbers below are the toolchain combinations we
> expect; verify on Apple Silicon with Xcode 26.4 before relying on them in
> CI.

## Toolchain requirements

| Component | Pinned version | Notes |
|-----------|----------------|-------|
| macOS | 15.x (Apple Silicon) | Required for iOS 26 SDK. |
| Xcode | 26.4 | Bundled clang + iOS 26 simulator. |
| Swift | 6.0 | Project uses strict concurrency. |
| Rust | 1.82+ | `rustup target add aarch64-apple-ios aarch64-apple-ios-sim` |
| xcodegen | 2.40+ | `brew install xcodegen` |
| cbindgen | 0.28+ | Installed as a Cargo dev-dependency. |

## One-time setup

```sh
brew install xcodegen
# Use rustup's Rust — Homebrew `rust`/`cargo` cannot see iOS targets and
# produces `error[E0463]: can't find crate for core` for aarch64-apple-ios.
curl --proto '=https' --tlsv1.2 -sSf https://sh.rustup.rs | sh
rustup target add aarch64-apple-ios aarch64-apple-ios-sim
```

Confirm the active tools are rustup-managed before building:

```sh
which cargo rustc          # should be ~/.cargo/bin/…
rustc --print sysroot      # …/toolchains/<name>-…
ls "$(rustc --print sysroot)/lib/rustlib" | grep apple-ios
```

If `which cargo` points at Homebrew (`/opt/homebrew/bin/cargo`), either
`brew uninstall rust` or put `~/.cargo/bin` ahead of Homebrew on `PATH`.
Then re-run `rustup target add aarch64-apple-ios aarch64-apple-ios-sim`
for the toolchain `rustup show` reports as active.

After an Xcode upgrade, finish installing system components before
`xcodebuild -create-xcframework` will work:

```sh
sudo xcode-select -s /Applications/Xcode.app
sudo xcodebuild -runFirstLaunch
# or simply open Xcode.app once
```

`scripts/build-rust.sh` falls back to a hand-assembled XCFramework if
`create-xcframework` fails on a plugin load error, but you should still
run the commands above so the rest of the Xcode toolchain is healthy.

## Signing

### Protocol features (meow-rs)

`core/rust/meow-ios-ffi/Cargo.toml` uses `default-features = false` and an
explicit slim set (saves PacketTunnel RSS vs full meow-config defaults):

| Feature | Status |
|---------|--------|
| `ss` + `ech-tls-tunnel` | on |
| `trojan` | on |
| `hysteria2` | on |
| `anytls` | on (TCP + **UDP-over-TCP v2** + **ALPN**) |
| `boring-tls` | on (ECH / fingerprint) |
| `vless` / `vmess` / `snell` | **off** (memory) |
| TUIC / WireGuard / Hysteria1 | not in meow-rs / not enabled |

AnyTLS UDP/ALPN is applied via
`core/rust/patches/meow-rs-anytls-udp-alpn.patch` during
`./scripts/build-rust.sh` (until upstream meow-rs lands the same).

After changing Cargo features or patches, re-run `./scripts/build-rust.sh` so
`MeowCore.xcframework` picks up the new symbols.

Bundle IDs (app + Network Extension must stay a parent/child pair):

| Target | Bundle ID |
|--------|-----------|
| meow-ios | `com.asterayx.meow` |
| PacketTunnel | `com.asterayx.meow.PacketTunnel` |
| App Group | `group.com.asterayx.meow` |
| Keychain access group | `$(AppIdentifierPrefix)com.asterayx.meow` |

`project.yml` pins `DEVELOPMENT_TEAM = EL6G8M5A96` for both app and
PacketTunnel. Override via `Local.xcconfig` / `prod.env` for release scripts
if you need a different team.

Build paths:

- **Simulator builds** — no paid signing required; Xcode uses its ad-hoc "Sign
  to Run Locally" identity automatically.
- **Device builds** — Network Extension requires a paid Apple Developer
  Program membership. On [developer.apple.com](https://developer.apple.com)
  register both App IDs above with **Network Extensions** (Packet Tunnel) and
  **App Groups** (`group.com.asterayx.meow`), then open Xcode → Signing &
  Capabilities and let Automatic signing mint profiles. For command-line
  builds, put release overrides in `Local.xcconfig`:

```xcconfig
// Local build settings — DO NOT COMMIT
DEVELOPMENT_TEAM = EL6G8M5A96
APP_STORE_CONNECT_API_KEY_P8 = /absolute/path/to/AuthKey_<ASC_KEY_ID>.p8
```

  `scripts/build-release.sh` passes `-xcconfig Local.xcconfig` to `xcodebuild`
  and reads `DEVELOPMENT_TEAM` from there by default. It also reads
  `APP_STORE_CONNECT_API_KEY_P8` (or `SIGN_KEY_PATH`) so local release
  credentials live in one place.
- **CI release** (tag push → `release.yml`) uses App Store Connect API
  secrets (`APP_STORE_CONNECT_API_KEY_P8` / `KEY_ID` / `ISSUER_ID`).

## Regenerating the Xcode project

`project.yml` is the source of truth. `meow-ios.xcodeproj` is git-ignored
and generated output — never hand-edit `project.pbxproj`. If you add or
rename a target, source folder, or dependency, resync with:

```sh
./scripts/generate-xcodeproj.sh   # wraps `xcodegen generate`
```

If adding a new test bundle or source path and the generator misbehaves,
`xcodegen generate` can be invoked directly from the repo root to surface
its diagnostics. CI always regenerates from `project.yml`, so any drift
between the checked-in `project.yml` and a hand-edited `project.pbxproj`
will be silently overwritten.

## Native library builds

There is no Go toolchain. The NetworkExtension memory ceiling (50 MB resident
on iOS) forbids the Go runtime, so the proxy engine is
[`meow-rs`](https://github.com/madeye/meow-rs) embedded into our FFI
crate as a Cargo dependency. Only one static library ships.

`scripts/build-rust.sh` produces `MeowCore/Frameworks/MeowCore.xcframework`
and the `MeowCore/include/meow_core.h` header. Both the app and extension
link the same XCFramework directly — there is no `MIHOMO_CORE_LINKED`
conditional; the framework is declared `optional: true` in `project.yml`
so source compiles before the `.a` exists, but link fails without it.

```sh
./scripts/build-rust.sh   # → MeowCore.xcframework
```

### Rust notes

- `crate-type = ["staticlib"]` — iOS cannot load dylibs from third-party
  locations, so we link statically into the extension.
- `profile.release`: `opt-level = "z"`, LTO, `panic = "abort"` — keeps the
  binary under the NetworkExtension memory ceiling.
- Xcode's default Release strip leaves Swift/Obj-C metadata in the linked
  binary; a `strip -Sx` postBuildScript on the `meow-ios` and `PacketTunnel`
  targets (see `project.yml`) takes the `.appex` from ~8.8 MB to ~5.6 MB,
  under the 8 MB TEST_STRATEGY §8.1 ceiling. Removing that script will fail
  QA's CI size gate.
- `cbindgen` emits `meow_core.h` from `build.rs` on every build.
- meow-rs crates pulled as git deps (`meow-common`, `meow-config`,
  `meow-dns`, `meow-tunnel`, `meow-api`, `meow-proxy`) from
  `github.com/madeye/meow-rs`. The FFI crate owns the tokio runtime,
  hosts the meow-rs engine directly, and dispatches tun2socks flows
  in-process through `meow_tunnel::tcp::handle_tcp` — no SOCKS5 loopback.

## Running locally

1. Generate the Xcode project: `./scripts/generate-xcodeproj.sh`
2. (Optional while UI-only) Build the native lib: `./scripts/build-rust.sh`
3. Open `meow-ios.xcodeproj`, select the `meow-ios` scheme.
4. Run on an iOS 26 simulator or a provisioned device.

For a signed device-ready Release build from the command line, use:

```sh
./scripts/build-release.sh
```

To build and install onto a connected iPhone:

```sh
./scripts/build-release.sh --device <device-id> --install
```

The script writes Xcode outputs into `build/DerivedData`, refreshes Swift
packages in `build/SourcePackages`, rebuilds `MeowCore.xcframework` by
default, and emits the final `.app` path on success. Use `--xcconfig <path>`
or `--team <TEAM_ID>` only if you need to override `Local.xcconfig`.

When the XCFramework is absent the Swift source still compiles; engine
operations log a warning and no-op. CI marks the native build required for
the release configuration.

## App Group & entitlements

- App Group: `group.com.asterayx.meow`
- NetworkExtension capability: `packet-tunnel-provider`
- Team: `<TEAM_ID>` — managed via the App Store Connect API key under
  `~/.appstoreconnect/AuthKey_<ASC_KEY_ID>.p8`.

Both targets share the App Group; the provider bundle id is
`io.github.madeye.meow.PacketTunnel` and is embedded in the main app bundle.

## Troubleshooting

- **`error: ld: library not found for -lmeow_ios_ffi`** — run
  `./scripts/build-rust.sh`. The XCFramework is optional in `project.yml`
  (`optional: true`) so the app compiles without it, but any target's link
  step still fails if a referenced symbol is used.
- **Simulator runs but no VPN prompt** — `NETunnelProviderManager` requires
  the VPN configuration to be installed and accepted at least once per
  simulator. Check `Settings ▸ VPN & Device Management`.
- **`Swift strict concurrency` errors** — `SWIFT_STRICT_CONCURRENCY: complete`
  is enabled; preferred fix is `@MainActor` or `Sendable` conformance rather
  than widening visibility.
