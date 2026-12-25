<p align="center">
  <picture>
    <source media="(prefers-color-scheme: dark)" srcset="site/src/assets/nested-dark.webp" />
    <img src="site/src/assets/nested-light.webp" alt="A relief of nested panes that winds in to one amber pane" width="820" />
  </picture>
</p>

<p align="center">
  <img src="docs/assets/aerofractal-mark.svg" alt="aerofractal mark" width="88" height="88" />
</p>

<h1 align="center">aerofractal</h1>

<p align="center">
  <strong>A native Swift 6 spatial window manager for macOS.</strong><br />
  Windows float on a living Desktop until you dock them, and a 460 ms camera zooms through nested space.
</p>

<p align="center">
  <a href="https://aerofractal.iglustar.io"><strong>Try the Live Interactive Playground &rarr;</strong></a>
  &nbsp;&middot;&nbsp;
  <a href="https://aerofractal.iglustar.io/guide">Setup Guide</a>
  &nbsp;&middot;&nbsp;
  <a href="https://aerofractal.iglustar.io/commands">Commands &amp; URL Scheme</a>
  &nbsp;&middot;&nbsp;
  <a href="LICENSE.txt">MIT License</a>
</p>

<p align="center">
  <img alt="macOS 14+" src="https://img.shields.io/badge/macOS-14%2B-0f1b2d?style=flat-square" />
  <img alt="Swift 6" src="https://img.shields.io/badge/Swift-6-214ce0?style=flat-square" />
  <img alt="License: MIT" src="https://img.shields.io/badge/License-MIT-1f9d4d?style=flat-square" />
  <img alt="No SIP Disable" src="https://img.shields.io/badge/SIP-Enabled%20(Userspace)-e0720a?style=flat-square" />
</p>

<p align="center">
  <a href="https://aerofractal.iglustar.io">
    <picture>
      <source media="(prefers-color-scheme: dark)" srcset="docs/assets/playground-dark.webp" />
      <img src="docs/assets/playground-light.webp" alt="The browser playground: Arc docked left, Finder docked right, and the Desktop between them with two floating windows" width="820" />
    </picture>
  </a>
</p>

<p align="center">
  <a href="site/public/samples/demo.mp4">
    <img src="site/public/samples/demo-poster.webp" alt="Play the demo: the camera zooms through nested panes to a Mac desktop" width="820" />
  </a>
  <br />
  <a href="site/public/samples/demo.mp4"><strong>&#9654; Watch the 15-second demo</strong></a> (an animation drawn with the playground's layout engine)
</p>

---

## Why aerofractal?

Most macOS tilers force a binary choice: rigid tile-everything grids that ambush every dialog on launch, or manual window snappers with no layout tree or keyboard automation.

**aerofractal** is a clean-room spatial window manager forked from [AeroSpace](https://github.com/nikitabobko/AeroSpace) (MIT). It keeps AeroSpace's zero-SIP userspace reliability, scriptable tree, CLI, and TOML configuration — and replaces rigid workspaces with a **mouse-first Desktop tile** and a **fractal camera**:

- **Launch moves nothing.** Every open window stays right where macOS put it, floating on the Desktop. New windows open as floats.
- **The Desktop is a tile.** It sits inside the layout tree like any docked window. Dock a window left and another right, and the Desktop stays centered between them while its floating windows scale proportionally inside it.
- **See where a window lands before you let go.** Drag any title bar to a screen edge (equal shares: halves, thirds, quarters), a window edge (splits only that window), the bottom edge (full-width row), or the middle of the Desktop (float again). Neighbors slide aside live around a frosted drop preview.
- **460 ms picture-layer camera — zero mid-flight AX jitter.** During every dock, seam drag, close, or camera zoom, a per-display stage renders live window snapshots smoothly over your wallpaper. Real Accessibility (`AXUIElement`) frames are applied **once at rest**.
- **Seams, tab groups & dominant-colour collapse.** Drag any gap between tiles to resize only its two neighbors. Hold a dragged window over another window's center for 400 ms to create a tab group. Windows squeezed below `collapse.below` (default `240 × 160 pt`) or an app's minimum size fold cleanly into dominant-colour app-icon tiles — click or `⌘Tab` to zoom straight in.
- **Continuous gestures & saved views.** `⌥`-pinch anywhere (or pinch/pan on bare wallpaper) to zoom continuously and snap on release, `⌘⇧`-drag to draw a framing rectangle, click the green button to toggle float &harr; dock, and save up to 9 views per display.

> **Try it in 10 seconds without installing anything:** [aerofractal.iglustar.io](https://aerofractal.iglustar.io) runs the layout engine in your browser with drag-to-dock, 400 ms tab holds, draggable seams, camera zoom, and a Light/Dark theme toggle.
>
> **Coming from AeroSpace, yabai or skhd?** [aerofractal.iglustar.io/config](https://aerofractal.iglustar.io/config) converts your config in the browser, lists every line it changed or left out, and lets you press the resulting keys on a simulated desktop before you install anything.

---

## Architecture

aerofractal ships two tightly aligned components in one repository:

```text
aerofractal/
├── Sources/
│   ├── AppBundle/          # Native macOS app (Swift 6, AppKit + SwiftUI)
│   │   ├── tree/           # Living Desktop node, TilingContainer (.tiles / .tabs), CameraHistory, Seams
│   │   ├── layout/         # Pure TreeGeometry, DropPlanner, RectCamera, single-pass AX layout
│   │   ├── mouse/          # Title-bar drag gate, adjacent-sibling resize, double-click, event tap
│   │   ├── ui/             # Stage (460 ms picture layer), Dock overlay, TabStrip, Collapse, Setup & Diagnostics
│   │   └── command/        # CLI/TOML command handlers + strict 9-action aerofractal:// URL router
│   ├── Cli/                # `aerofractal` CLI client (UNIX socket IPC)
│   ├── Common/             # Shared argument parser, AST, and metadata
│   └── AppBundleTests/     # 648 XCTest unit tests (pure geometry, camera, stage, tabs, collapse, config)
├── site/                   # Interactive web workbench & docs (Astro 5 + React 19 + Tailwind CSS v4)
│   ├── src/engine/         # Browser port of the fractal layout & drop engine (Vitest-tested)
│   ├── src/keys/           # Config converter and key simulator; ConfigTest.swift parses its output
│   ├── src/components/     # FractalWorkbench (WebMCP-enabled), ScrollFilm, CommandExplorer
│   └── worker/             # Cloudflare Worker: OpenAPI 3.1, Streamable HTTP MCP (/mcp), security headers
├── docs/                   # Config presets, brand system, architecture plans, man pages
├── script/ & scripts/      # Signing, notarized DMG pipeline, Homebrew cask generator, wm-switch
└── xcode/                  # XcodeGen project spec (ENABLE_HARDENED_RUNTIME: YES)
```

### Privacy & Safety by Construction
- **Isolated identity:** Bundle ID `be.ichim.aerofractal`, CLI `aerofractal`, socket `/tmp/be.ichim.aerofractal-$USER.sock`, and config `~/.aerofractal.toml` (or `~/.config/aerofractal/aerofractal.toml`) — runs side-by-side with AeroSpace without colliding.
- **No Input Monitoring required:** The optional gesture event tap (`gestures.enabled = true`) observes only mouse, scroll, and gesture events, never keystrokes.
- **Title-hashed persistence:** Restart state (`~/Library/Application Support/be.ichim.aerofractal/state.json`) is stored with mode `0600` using window IDs and title hashes only — zero plain-text window titles saved.
- **Strict URL allowlist:** `aerofractal://` accepts only `back`, `forward`, `zoom-out`, `zoom-in`, `everything`, `desktop`, `arrange`, `float-all`, and `view/1`–`view/9`.

---

## Build & Install

Requires **macOS 14+** (Apple Silicon or Intel) and **Xcode (Swift 6)** with **Bash 5** (`brew install bash` or Nix).

### 1. Build & Test from Source

```bash
git clone https://github.com/eeschimosu/aerofractal.git
cd aerofractal

# Compile debug CLI (.debug/aerofractal) and server (.debug/AeroFractalApp)
./build-debug.sh

# Run the full Swift unit test suite (648 tests)
./swift-test.sh

# Run SwiftFormat, SwiftLint, and Periphery strict scan
./lint.sh
```

Run the debug build directly (or pass `--config-path` for a scratch config):

```bash
.debug/AeroFractalApp
# In another terminal:
.debug/aerofractal list-tree
```

### 2. Universal `.app` Bundle & Notarized DMG

To build a universal (`arm64` + `x86_64`) release app bundle and CLI in `.release/`:

```bash
# Local ad-hoc signed universal build
./build-release.sh --codesign-identity -

# Developer ID signed + Apple notarized & stapled DMG (for distribution)
./script/notarize-dmg.sh \
  --build-version 1.0.0 \
  --codesign-identity "Developer ID Application: <Name> (<TEAM_ID>)" \
  --key-path "/path/to/AuthKey.p8" \
  --key-id "<KEY_ID>" \
  --issuer-path "/path/to/issuer-id.txt"
```

> **Prebuilt DMG & Homebrew Cask:** Universal notarized DMG packaging (`script/notarize-dmg.sh`) and the Homebrew Cask release pack ([`docs/RELEASE_PACK.md`](docs/RELEASE_PACK.md)) are ready; binary downloads will be published on the [GitHub Releases](https://github.com/eeschimosu/aerofractal/releases) page once `v1.0.0` is tagged.

### 3. First-Run Setup & Switching from AeroSpace

1. Open **Setup & Diagnostics** from the aerofractal menu bar icon to inspect Accessibility, Screen Recording (for live 460 ms snapshots; falls back to dominant-colour icon tiles without it), and conflicting macOS defaults with one-click shell & `nix-darwin` snippets.
2. Copy the default config preset if you want to customize bindings:
   ```bash
   cp docs/config-examples/default-config.toml ~/.aerofractal.toml
   ```
3. Already running AeroSpace via Home Manager / launchd? Switch cleanly without losing windows:
   ```bash
   scripts/wm-switch fractal   # stops AeroSpace, launches aerofractal
   scripts/wm-switch aero      # quits aerofractal (restores windows), restarts AeroSpace
   ```

### 4. Run the Interactive Web Playground Locally

```bash
cd site
pnpm install --frozen-lockfile
pnpm dev          # http://localhost:4321
pnpm typecheck && pnpm lint && pnpm test && pnpm build
```

---

## Default Shortcuts & Gestures

Defined in [`docs/config-examples/default-config.toml`](docs/config-examples/default-config.toml):

| Input | Command | Action |
|---|---|---|
| `⌃⌥Space` | `zoom-reset` | Show everything (whole layout) |
| `⌃⌥↓` / `⌃⌥↑` | `zoom-in` / `zoom-out` | Step in or out one level |
| `⌃⌥[` / `⌃⌥]` | `zoom-back` / `zoom-forward` | Navigate camera history |
| `⌃⌥↩` | `zoom-in --window` | Fill screen with focused window (press again to return) |
| `⌃⌥⇧↓` / `⌃⌥⇧↑` | `zoom-sibling --next` / `--prev` | Step across sibling branches |
| `⌃⌥⇧1–9` / `⌃⌥1–9` | `save-view` / `goto-view` | Save or recall up to 9 views per display |
| `⌃⌥D` | `desktop toggle` | Hide or restore the Desktop tile in its slot |
| `⌃⌥N` | `split-finder` | Open Finder docked beside the focused window |
| **Title-bar drag** | Mouse docking | Dock to screen edge, window edge, or drop on Desktop to float |
| **400 ms center hold** | Tab group | Stack dragged window into a tab strip (drag tab out to tear off) |
| **Seam drag** | Adjacent resize | Resize the two neighboring tiles without shifting anything else |
| **Double-click title bar / wallpaper** | Frame toggle | Fill screen with that window or the Desktop (again to return) |
| **`⌥`-pinch / wallpaper pinch & pan** | Continuous zoom | Smoothly zoom the camera and snap on release |
| **`⌘⇧`-drag** (`Esc` cancels) | Frame rectangle | Draw a green framing rectangle around any set of tiles |
| **Green window button** (`⌥`-click native) | Float &harr; dock | Toggle floating vs. docked for the clicked window |

### CLI & URL Automation

Every action is scriptable from the terminal, Raycast, Alfred, or Shortcuts:

```bash
aerofractal list-tree
aerofractal zoom-in --window
aerofractal save-view 1
aerofractal dont-arrange --app com.1password.1password

# Strict allowlisted URL scheme:
open aerofractal://everything
open aerofractal://view/1
```

See the full searchable command reference at [aerofractal.iglustar.io/commands](https://aerofractal.iglustar.io/commands).

---

## Contributing & Security

- **Contributing:** See [CONTRIBUTING.md](CONTRIBUTING.md) and [DEVELOPMENT.md](DEVELOPMENT.md).
- **Security:** See [SECURITY.md](SECURITY.md) for our threat model and private vulnerability reporting process.
- **Upstream sync:** See [UPSTREAM.md](UPSTREAM.md) for how aerofractal tracks upstream AeroSpace releases.

## Credits

- Forked from [AeroSpace](https://github.com/nikitabobko/AeroSpace) by Nikita Bobko (MIT). aerofractal preserves full MIT attribution; see [LICENSE.txt](LICENSE.txt) and [legal/README.md](legal/README.md).
- Spatial Desktop and camera interaction model inspired by [Trellis WM](https://trelliswm.app). aerofractal is a clean-room open-source implementation and contains no Trellis code.
