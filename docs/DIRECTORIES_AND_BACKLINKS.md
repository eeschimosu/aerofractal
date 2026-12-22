# aerofractal — Directory, Community & Backlink Dossier

*Drafts only. Review every link and publish the first signed GitHub Release (`v0.5.0`) before submitting externally.*

## Canonical Links & Metadata

| Field | Value |
|---|---|
| **Product Name** | aerofractal |
| **Homepage & Interactive Playground** | `https://aerofractal.iglustar.io` |
| **Setup Guide** | `https://aerofractal.iglustar.io/guide` |
| **Commands Reference** | `https://aerofractal.iglustar.io/commands` |
| **Privacy Policy** | `https://aerofractal.iglustar.io/privacy` |
| **Source Repository (MIT)** | `https://github.com/eeschimosu/aerofractal` |
| **Platform** | macOS 14+ (Apple Silicon & Intel Universal, Swift 6, zero SIP disable) |
| **Upstream Credit** | Forked from [AeroSpace](https://github.com/nikitabobko/AeroSpace) by Nikita Bobko (MIT); spatial interaction model inspired by Trellis WM (clean-room implementation). |

---

## 1. Show HN (`news.ycombinator.com/submit`)

**Title:**
`Show HN: aerofractal – Open-source spatial window manager for macOS (AeroSpace fork)`

**URL:**
`https://aerofractal.iglustar.io`

**Author First Comment (paste immediately after submitting):**

> Hi HN! I built aerofractal, a native Swift 6 spatial window manager for macOS 14+ forked from Nikita Bobko's AeroSpace (MIT).
>
> Most macOS tilers force a trade-off: rigid tile-everything grids that ambush every ad-hoc window on launch, or manual snappers with no layout tree or automation. aerofractal keeps AeroSpace's userspace Accessibility foundation (no SIP disable), TOML config, and CLI, and changes the layout model around three ideas:
>
> 1. **Launch moves nothing — the Desktop is a tile.** Every window stays floating on the Desktop until you drag its title bar to a screen edge or window edge. Dock one window left and another right, and the Desktop stays centered between them while your floating windows scale proportionally inside it.
> 2. **460 ms picture-layer stage (zero mid-flight AX resize jitter).** During every dock, seam drag, close, or camera zoom, an opaque per-display stage renders live window snapshots over the wallpaper. Real Accessibility (`AXUIElement`) frames are applied once at rest. Without Screen Recording permission it degrades cleanly to dominant-colour app-icon tiles.
> 3. **Fractal camera, tabs, and icon collapse.** Instead of switching rigid workspaces, a camera zooms through the tree (`Ctrl+Opt+Down/Up/Space`, `Opt`-pinch, or `Cmd+Shift`-drag a framing rectangle). Hold a dragged window over another window's center for 400 ms to form a tab strip. Docked tiles squeezed below `240x160 pt` (or an app's own minimum size) fold into dominant-colour app-icon tiles — click or `Cmd+Tab` to zoom straight in.
>
> A few engineering/privacy details:
> - Isolated bundle ID (`be.ichim.aerofractal`), UNIX socket, and config (`~/.aerofractal.toml`), plus `scripts/wm-switch` so you can test side-by-side with AeroSpace.
> - Restart state (`state.json`, mode `0600`) stores window IDs and cryptographic title hashes only — zero plain-text window titles on disk.
> - Optional session event tap (`gestures.enabled = true`) observes only mouse/scroll/gesture events (no keyboard input, no Input Monitoring permission).
> - Strict 9-action `aerofractal://` URL allowlist (`everything`, `back`, `forward`, `zoom-in`, `zoom-out`, `desktop`, `arrange`, `float-all`, `view/1..9`).
>
> You can try drag-to-dock, 400 ms tab holds, draggable seams, and camera zoom directly in the browser at https://aerofractal.iglustar.io, and inspect or build the Swift 6 source (636 unit tests) at https://github.com/eeschimosu/aerofractal.
>
> Huge credit to Nikita Bobko for AeroSpace's MIT codebase, and credit to Trellis WM for inspiring the spatial Desktop-and-camera interaction model (aerofractal is a clean-room MIT implementation). Happy to answer any questions about the Swift/AppKit stage, AX settle guards, or tree geometry!

---

## 2. Product Hunt

- **Name:** aerofractal
- **Tagline (<= 60 chars):** `Spatial macOS window manager — float, dock, and zoom`
- **Website:** `https://aerofractal.iglustar.io`
- **GitHub:** `https://github.com/eeschimosu/aerofractal`
- **Pricing:** Free / Open Source (MIT)
- **Topics:** `Mac`, `Open Source`, `Productivity`, `Developer Tools`

**Description:**
> aerofractal is an open-source, native Swift 6 spatial window manager for macOS 14+, forked from AeroSpace (MIT).
>
> Launch moves nothing — every window floats on a living Desktop tile until you drag it to an edge. Dock left and right and the Desktop stays centered between them while floats scale cleanly. Every layout change glides across a 460 ms picture-layer stage so Accessibility frames only apply once at rest. Includes draggable seams, 400 ms tab-group holds, dominant-colour icon collapse for small tiles, 9 saved views per display, continuous pinch/pan zoom, TOML config, CLI, and a strict `aerofractal://` URL scheme.
>
> Try the full layout model interactively in your browser before installing.

**Maker First Comment:**
> Hey Product Hunt! We built aerofractal because we loved AeroSpace's zero-SIP tree, CLI, and TOML config, but wanted a calm, mouse-first macOS Desktop where launching the window manager doesn't ambush every open window.
>
> Everything is MIT open source, built natively in Swift 6 with zero network telemetry and title-hashed local state (`0600`). Full credit to Nikita Bobko's AeroSpace for the rock-solid foundation, and to Trellis WM for inspiring the spatial Desktop metaphor.
>
> You can test docking, seams, tab groups, and zooming right on the homepage (`https://aerofractal.iglustar.io`) in 10 seconds — would love your feedback!

---

## 3. AlternativeTo

- **Name:** aerofractal
- **Website:** `https://aerofractal.iglustar.io`
- **Source Code:** `https://github.com/eeschimosu/aerofractal`
- **Platform:** macOS (14+)
- **License:** Open Source (MIT)
- **Tags:** `window-manager`, `tiling-window-manager`, `macos`, `spatial`, `swift`, `open-source`
- **Alternative To:** AeroSpace, yabai, Rectangle, Magnet, Amethyst, Trellis WM

**Description:**
> aerofractal is a native Swift 6 open-source spatial window manager for macOS 14+, forked from AeroSpace (MIT). Unlike rigid tile-everything window managers, aerofractal moves nothing on launch: windows float on a Desktop tile that lives inside the layout tree. Drag title bars to screen or window edges to dock with live previews, resize adjacent tiles via seams, merge windows into tab groups with a 400 ms hold, collapse tiny tiles into dominant-colour app icons, and zoom smoothly through nested layouts with a 460 ms picture-layer camera. Works entirely in userspace (no SIP disable) with full CLI, TOML configuration, and zero telemetry.

---

## 4. MacUpdate

- **App Name:** aerofractal
- **Developer:** eeschimosu (Open Source, MIT)
- **Homepage:** `https://aerofractal.iglustar.io`
- **Download / Releases:** `https://github.com/eeschimosu/aerofractal/releases`
- **Requirements:** macOS 14.0 Sonoma or later (Apple Silicon & Intel Universal)
- **License:** Free / Open Source (MIT)

**Short Summary:**
> Native Swift 6 spatial window manager for macOS: windows float on a living Desktop until you dock them, and a 460 ms camera zooms through nested space.

**Full Description:**
> aerofractal brings mouse-first spatial window management and keyboard-driven tree automation together in a native Swift 6 macOS app forked from AeroSpace (MIT).
>
> Key features:
> - **Calm first run:** Launching aerofractal moves nothing; existing and new windows float on the Desktop tile.
> - **Live drag-to-dock & seams:** Drag title bars to screen edges for equal shares, window edges for local splits, or the Desktop center to float again. Drag any gap to resize only its two neighbors.
> - **460 ms smooth camera:** Zoom in, out, back, forward, or frame any window (`Ctrl+Opt` shortcuts, `Opt`-pinch, or `Cmd+Shift` rectangle framing) using a picture-layer stage that applies Accessibility frames once at rest.
> - **Tabs & icon collapse:** Hold a dragged window over another for 400 ms to create a tab group; tiny docked tiles fold into clickable dominant-colour app icons.
> - **Scriptable & private:** Full CLI, `~/.aerofractal.toml` config, 9 saved views per display, strict `aerofractal://` allowlist, zero network telemetry, and no SIP disable required.

---

## 5. Reddit — `r/macapps`

**Title:**
`[Open Source / MIT] aerofractal – A native Swift 6 spatial window manager for macOS where windows float until you dock them (AeroSpace fork + browser playground)`

**Body:**
> Hi r/macapps! I've been building **aerofractal**, an open-source (MIT) native Swift 6 window manager for macOS 14+ forked from Nikita Bobko's [AeroSpace](https://github.com/nikitabobko/AeroSpace).
>
> **Try it in your browser first (no install):** https://aerofractal.iglustar.io
> **Source code (MIT):** https://github.com/eeschimosu/aerofractal
>
> **How it differs from standard tilers & snappers:**
> - **Launch moves nothing.** Your open windows stay floating on the Desktop until you choose to dock one.
> - **The Desktop stays between.** Dock left, dock right — the Desktop sits in the middle third and its floating windows scale proportionally inside it.
> - **460 ms picture-layer camera.** Zoom through nested tiles with keyboard (`⌃⌥↓/↑/Space`), `⌥`-pinch, or `⌘⇧`-drag framing. Real AX frames apply once at rest so windows don't jitter mid-resize.
> - **Tabs & icon collapse.** Hold a dragged window over another window's center for 400 ms to create a tab strip. Tiles squeezed too small automatically fold into dominant-colour app-icon tiles.
> - **Scriptable & private.** Full CLI (`aerofractal list-tree`, etc.), TOML config, zero SIP disable, zero telemetry, and title-hashed local state (`0600`). Built-in **Setup & Diagnostics** window checks permissions and conflicting macOS defaults with one-click copy fixes.
>
> Full attribution to Nikita Bobko for AeroSpace (MIT) and inspiration credit to Trellis WM for the spatial Desktop concept (clean-room implementation). If you already use AeroSpace, aerofractal uses its own bundle ID/socket and includes `scripts/wm-switch` to toggle safely between the two. Feedback and edge-case reports welcome!

---

## 6. Reddit — `r/macos`

**Title:**
`aerofractal (MIT, Swift 6): a zero-SIP spatial window manager for macOS that leaves your windows floating until you dock them`

**Body:**
> I built an open-source macOS 14+ window manager forked from AeroSpace (MIT) for people who want structured tiling and keyboard speed without giving up a floating Desktop.
>
> Instead of tiling every window on startup, aerofractal treats the Desktop itself as a tile in the layout tree. Drag any window to an edge to dock it (equal thirds, splits, or full-width bottom row), drag gaps to resize adjacent tiles, hold 400 ms over a window to tab them, and zoom through nested layouts with a 460 ms picture-layer camera.
>
> - Live interactive browser demo: https://aerofractal.iglustar.io
> - Source & docs (MIT): https://github.com/eeschimosu/aerofractal
> - Privacy: zero network calls, no SIP disable, no Input Monitoring permission (mouse-only gesture tap, toggleable via `gestures.enabled = false`).
>
> Would love to hear how it fits (or clashes with) your macOS multi-monitor / Stage Manager workflows!

---

## 7. MacRumors Forums (`macOS Apps` subforum)

**Thread Title:**
`aerofractal (Open Source / MIT) – Native Swift 6 spatial window manager for macOS 14+`

**Post:**
> Sharing **aerofractal**, an open-source (MIT) Swift 6 spatial window manager for macOS 14+ forked from AeroSpace.
>
> Unlike classic tilers that immediately tile every open app, aerofractal moves nothing on launch: your windows stay floating on a Desktop tile that lives inside the layout. Drag title bars to dock into halves/thirds/splits, drag gaps to resize neighbors, hold 400 ms to create tab groups, and zoom through nested spaces in 460 ms using keyboard shortcuts (`⌃⌥Space`, `⌃⌥↓/↑`), `⌥`-pinch, or `⌘⇧`-drag framing.
>
> - Try the interactive web playground: https://aerofractal.iglustar.io
> - Setup guide & macOS defaults checklist: https://aerofractal.iglustar.io/guide
> - GitHub repository (MIT, Universal Apple Silicon + Intel): https://github.com/eeschimosu/aerofractal
>
> Runs completely in userspace (SIP stays enabled), collects zero telemetry, and includes a built-in Setup & Diagnostics panel. Full credit to Nikita Bobko's AeroSpace for the MIT foundation.

---

## 8. Draft PR for `awesome-macos` (e.g., `jaywcjlove/awesome-mac` / `iCHAIT/awesome-macOS`)

*Draft only — do not open an external PR until `v0.5.0` release binaries are published and Eduard gives the go.*

**PR Title:**
`Add aerofractal under Window Management`

**Markdown Entry (Window Management section):**
```markdown
* [aerofractal](https://aerofractal.iglustar.io) - Open-source native Swift 6 spatial window manager (AeroSpace fork) where windows float on a living Desktop tile until docked, with a 460 ms zooming camera, tab groups, and icon collapse. [![Open-Source Software][oss icon]](https://github.com/eeschimosu/aerofractal)
```
*(Adjust badge syntax to match the target repository's `CONTRIBUTING.md` format.)*

**PR Description:**
> Adds **aerofractal** (`https://aerofractal.iglustar.io` / `https://github.com/eeschimosu/aerofractal`) under Window Management:
> - Native Swift 6, macOS 14+ Universal, MIT license, zero SIP disable.
> - Forked from AeroSpace (MIT) with a spatial Desktop-in-tree layout, 460 ms picture-layer camera, drag-to-dock previews, seams, tab groups, and dominant-colour icon collapse.
> - Includes an interactive browser playground at `https://aerofractal.iglustar.io`.

---

## 9. Draft Post for AeroSpace Ecosystem Discussions (`nikitabobko/AeroSpace` Discussions — Show and Tell)

*Draft only — respectful downstream community share. Never post without Eduard's approval.*

**Title:**
`aerofractal: a mouse-first spatial Desktop & zooming camera fork of AeroSpace (MIT)`

**Body:**
> First, a huge thank-you to @nikitabobko and everyone contributing to AeroSpace — AeroSpace's zero-SIP userspace architecture, tree model, TOML parser, and CLI are rock solid and made this experiment possible.
>
> I've been working on a downstream MIT fork called **aerofractal** (`https://github.com/eeschimosu/aerofractal`) that keeps AeroSpace's core tree, CLI, and TOML config while exploring a different interaction model (inspired by Trellis WM, clean-room implementation):
>
> - **Desktop-in-tree:** Instead of rigid workspaces, every display has a single tree containing a `Desktop` node that holds floating windows with fractional placements. Launching moves nothing; docking left and right keeps the Desktop centered.
> - **460 ms picture-layer stage:** Transitions animate window snapshots over the wallpaper and apply `AXUIElement` frames once at rest to eliminate mid-flight resize jitter.
> - **Mouse-first docking, seams, tabs & icon collapse:** Title-bar drags preview drop zones live, gaps act as adjacent-only resize seams, 400 ms center holds create `.tabs` containers, and tiles below `collapse.below` (or an app's remembered minimum size) collapse into clickable dominant-colour icon tiles.
> - **Camera & gestures:** `zoom-in`, `zoom-out`, `zoom-reset`, `zoom-back/forward`, `zoom-sibling`, 9 saved views per display, `⌥`-pinch zoom, and `⌘⇧` framing rectangle.
>
> **Zero collision with AeroSpace:** aerofractal uses its own bundle ID (`be.ichim.aerofractal`), UNIX socket, and config path (`~/.aerofractal.toml`), and includes `scripts/wm-switch` if anyone wants to try it alongside an existing AeroSpace setup.
>
> Live browser demo (no install needed): https://aerofractal.iglustar.io
> Full MIT license & upstream sync notes: `LICENSE.txt` and `UPSTREAM.md` in the repo.
>
> Feedback from fellow AeroSpace users is very welcome!

---

## 10. Pre-Submission Verification Checklist

- [ ] `v0.5.0` signed, notarized, and stapled universal `.dmg` published on GitHub Releases (`eeschimosu/aerofractal/releases/tag/v0.5.0`).
- [ ] `https://aerofractal.iglustar.io` homepage updated with the live DMG download link & Homebrew Cask install snippet.
- [ ] `https://aerofractal.iglustar.io/privacy`, `/guide`, `/commands`, `/llms.txt`, `/openapi.json`, and `/.well-known/mcp.json` all return HTTP `200`.
- [ ] 45–60 s crisp 60 fps silent macOS screen recording captured on real windows for Show HN / X / `r/macapps`.
- [ ] External submissions executed only after Eduard's explicit go.
