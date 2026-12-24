# Development

aerofractal is a native Swift 6 / AppKit macOS application (minimum macOS 14) paired with an Astro 5 + React 19 interactive web playground under [`site/`](site/).

## Prerequisites (macOS)

| Tool | Purpose |
|---|---|
| Xcode (Swift 6.3+ / 6.4) | Swift compilation, XCTest suite, and `.app` bundle builds |
| Bash 5 (`script/setup.sh` requires Bash >= 5) | Build, lint, and generation scripts (`brew install bash` or Nix `nixpkgs#bash`) |
| XcodeGen, SwiftFormat, SwiftLint, Periphery | Downloaded on demand into `.deps/` by `script/install-dep.sh` |
| Ruby (Bundler), Fish, `xcbeautify` (optional) | Needed only for full `./build-release.sh` (man pages, shell completions, formatted Xcode logs) |
| Node.js 22+ & pnpm (optional) | Needed only for the web playground under `site/` |

## Generate, build, test, and lint

`build-debug.sh` runs `generate.sh --ignore-xcodeproj --ignore-cmd-help` (version, git hash, and subcommand metadata) and compiles the CLI, debug server binary, and test target via Swift Package Manager.

```bash
./build-debug.sh          # -> .debug/aerofractal (CLI) and .debug/AeroFractalApp (server)
./swift-test.sh           # Runs the full XCTest suite (636 unit tests)
./lint.sh                 # SwiftFormat, SwiftLint, and Periphery strict unused-code scan
./generate.sh && ./script/check-uncommitted-files.sh   # Regenerates Xcode project & generated Swift files
```

### Toolchain notes

- **Swift 6.4 compatibility:** `NWConnectionEx.swift` gates `unsafe` on `withUnsafeBytes(of:)` with `#if compiler(<6.4)`, so `-warnings-as-errors` builds cleanly on both Swift 6.3.x and 6.4.
- **Periphery on Swift 6.4:** `./lint.sh` invokes Periphery with `--build-system native` so the debug index store is written to `.build/debug/index/store`.
- **Release CLI path:** `./build-release.sh` resolves the universal CLI path via `swift build --show-bin-path`.
- **Nix shell helper:** If you use Nix instead of Homebrew, run release builds inside:
  `nix shell nixpkgs#ruby nixpkgs#fish nixpkgs#xcbeautify -c ./build-release.sh --codesign-identity -`

### Web playground (`site/`)

```bash
cd site
pnpm install --frozen-lockfile
pnpm dev          # Local Astro dev server
pnpm typecheck    # astro check + tsc --noEmit
pnpm lint         # oxlint
pnpm test         # Vitest unit & worker contract tests
pnpm build        # Production static + worker bundle
pnpm media        # Re-render the demo video and launch gallery (see docs/launch-gallery/README.md)
```

## Running the dev build alongside AeroSpace

aerofractal uses an isolated bundle ID, UNIX socket, and config path, so it never reads AeroSpace's configuration or collides with its socket:

| | AeroSpace | aerofractal debug | aerofractal release |
|---|---|---|---|
| Bundle ID | `bobko.aerospace` | `be.ichim.aerofractal.debug` | `be.ichim.aerofractal` |
| Socket | `/tmp/bobko.aerospace-$USER.sock` | `/tmp/be.ichim.aerofractal.debug-$USER.sock` | `/tmp/be.ichim.aerofractal-$USER.sock` |
| Config | `~/.config/aerospace/aerospace.toml` | `~/.config/aerofractal/aerofractal.toml` or `~/.aerofractal.toml` | same |
| CLI | `aerospace` | `.debug/aerofractal` | `aerofractal` |

Only one window manager should manage windows at a time. If you already run AeroSpace via Home Manager / launchd, [`scripts/wm-switch`](scripts/wm-switch) toggles between them cleanly:

```bash
scripts/wm-switch status
scripts/wm-switch fractal   # stops AeroSpace, launches AeroFractal.app or .debug/AeroFractalApp
scripts/wm-switch aero      # quits aerofractal (restoring windows), restarts AeroSpace
```

The debug binary has no `.app` bundle, so macOS prompts Accessibility permission for the terminal that launches it.
Use `script/reset-accessibility-permission-for-debug.sh` to reset only `be.ichim.aerofractal.debug`, or run against a scratch config with:

```bash
.debug/AeroFractalApp --config-path /path/to/test.toml
```

The gesture event tap (pinch, pan, ⌘⇧ framing, green traffic-light toggle) listens only to mouse, scroll, and gesture events — never keystrokes — so Accessibility permission covers it and Input Monitoring is not requested. Disable the event tap at any time with `gestures.enabled = false`.

## Recommended macOS defaults

macOS intercepts several inputs that overlap with aerofractal's default controls. The built-in **Setup & Diagnostics** window (in the menu bar) inspects these live and provides one-click shell and `nix-darwin` snippets:

| Setting | Why |
|---|---|
| Disable symbolic hotkey 61 (`⌃⌥Space`, "Select next input source") | Frees `⌃⌥Space` for `zoom-reset` |
| `NSGlobalDomain AppleActionOnDoubleClick = None` | Prevents macOS from zooming/minimizing when double-clicking a title bar to frame a window |
| `com.apple.WindowManager EnableTilingByEdgeDrag = false` & `EnableTopTilingByEdgeDrag = false` | Prevents macOS native edge tiling from fighting screen-edge docking |
| `com.apple.WindowManager EnableStandardClickToShowDesktop = false` | Prevents wallpaper double-clicks from triggering macOS Reveal Desktop |
| `com.apple.WindowManager GloballyEnabled = false` | Disables Stage Manager so aerofractal owns window placement |

Equivalent `nix-darwin` snippet:

```nix
system.defaults.WindowManager = {
  EnableTilingByEdgeDrag = false;
  EnableTopTilingByEdgeDrag = false;
  EnableStandardClickToShowDesktop = false;
  GloballyEnabled = false;
};
```

## Release build, Developer ID signing & notarized DMG

`./build-release.sh` builds universal (`arm64` + `x86_64`) binaries and `AeroFractal.app` from `xcode/project.yml` (`ENABLE_HARDENED_RUNTIME: YES`), writes outputs to `.release/` (`AeroFractal.app`, `aerofractal`, `AeroFractal-v<ver>.zip`), and signs with hardened runtime + secure timestamp whenever a `Developer ID Application:` identity is supplied (or ad-hoc `-` for local/CI builds).

To build, Developer-ID sign, package into a UDZO `.dmg`, notarize via `xcrun notarytool`, staple both `AeroFractal.app` and the `.dmg`, and verify with `codesign`, `spctl`, and `xcrun stapler validate`:

```bash
./script/notarize-dmg.sh \
  --build-version 0.5.0 \
  --codesign-identity "Developer ID Application: <Name> (<TEAM_ID>)" \
  --key-path "/path/to/AuthKey.p8" \
  --key-id "<KEY_ID>" \
  --issuer-path "/path/to/issuer-id.txt"
```

`script/notarize-dmg.sh` also accepts `CODESIGN_IDENTITY`, `ASC_KEY_PATH`, `ASC_KEY_ID`, and `ASC_ISSUER_PATH` environment variables. It never prints key or issuer contents and verifies `.release/AeroFractal.app`, `.release/aerofractal`, `.release/AeroFractal-v<ver>.dmg`, and the mounted `AeroFractal.app` inside the DMG.
