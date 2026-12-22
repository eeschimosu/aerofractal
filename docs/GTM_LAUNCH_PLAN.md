# aerofractal Go-to-Market & Launch Plan

*Status: Release roadmap & positioning notes.*

## 1. Positioning
**One-liner:** *The open-source macOS spatial window manager where windows float until you dock them, and a camera zooms through nested space.*

**Category wedge:**
- **vs. AeroSpace / yabai:** Keeps AeroSpace's battle-tested i3-style tree, TOML config, CLI, and zero-SIP reliability, while replacing rigid tile-everything behavior with a mouse-first Desktop, frosted live drop previews, seams, tab groups, and 460 ms picture-layer animations.
- **vs. Trellis WM:** Clean-room, MIT open-source, fully scriptable via CLI + TOML + `aerofractal://` URLs, zero docked-window paywall limits, and private local state persistence (title hashes only).
- **vs. Rectangle / Raycast Window Management:** Goes beyond static half/third snapping into recursive nested spaces, a continuous zooming camera, tab groups, and automatic icon collapse.

## 2. Ideal Customer Profiles (ICPs)

1. **Disillusioned macOS Tilers (Primary):** Developers who tried AeroSpace or yabai, loved the scriptable tree and keyboard speed, but got tired of every dialog and ad-hoc window snapping into a rigid grid on launch.
2. **Spatial & Mouse-First Builders:** Designers, founders, and macOS power users drawn to Trellis's fluid spatial Desktop metaphor who want an open-source, inspectable, scriptable Swift 6 tool they can customize in TOML or Nix.
3. **Multi-Monitor / Ultrawide Engineers:** People juggling 15–30 windows across 5K Studio Displays who benefit immediately from icon collapse, 9 saved views per display, and ⌘⇧ rectangle framing.

## 3. Landing Funnel (`aerofractal.iglustar.io`)

1. **Hook (Above the Fold):** Monumental headline (*"Windows float until you dock them."*) directly above the **Live Interactive Fractal Workbench**. Visitors physically drag a window to an edge, see the Desktop stay between with scaling floats, drag a seam, merge a tab group, and zoom the camera in 10 seconds — no video required.
2. **Proof & Depth:** Architectural breakdown of the Desktop-in-tree model, 460 ms picture-layer stage (zero mid-flight AX resize jitter), dominant-colour icon collapse, and searchable `/commands` reference.
3. **Frictionless Onboarding:** `/guide` + built-in native **Setup & Diagnostics** window inside the macOS app that inspects Accessibility, Screen Recording, and the 5 conflicting macOS defaults with one-click copy fixes (shell + `nix-darwin`).
4. **Distribution (Post-Acceptance):**
   - Signed & notarized universal `.dmg` / `.zip` on GitHub Releases.
   - Homebrew Cask (`brew install --cask aerofractal`) + Nix flake / Home Manager module.

## 4. Pre-Launch Gates (Before Going Public)

1. **Real-window acceptance:** Run the v0.4 10-step script ([v0.4-first-run-like-trellis.md](plans/v0.4-first-run-like-trellis.md)) and v0.5 10-step script ([v0.5-pro-features.md](plans/v0.5-pro-features.md)) on real macOS windows (Chrome, Ghostty, Finder, Notes, Electron apps).
2. **Code signing & notarization:** Build, Developer-ID sign, notarize, and staple the universal `AeroFractal.app` and `.dmg` via `./script/notarize-dmg.sh`.
3. **Public release:** Tag `v0.5.0` and publish the first GitHub Release with SHA-256 checksums and Homebrew Cask.
4. **60-second silent screen capture:** Record one crisp 60 fps clip on a 5K display showing: Launch (nothing moves) → Left dock → Right dock (Desktop between) → Seam drag → Tab merge → ⌥-pinch zoom → Icon collapse & click zoom.

## 5. Launch Channels & Angles

| Channel | Angle | Format |
|---|---|---|
| **Show HN** | *"Show HN: Aerofractal – Open-source spatial window manager for macOS (AeroSpace fork)"* | Technical write-up on the picture-layer 460 ms stage (why real AX frames only apply once at rest), clean-room Desktop-in-tree architecture, and link to the live browser playground. |
| **X / Twitter** | 45-second crisp 60 fps clip + direct link to the interactive browser workbench | Lead with the visual hook: *"Launch moves nothing. Drag left, drag right — the Desktop stays between, and a camera zooms through the tree. Built in Swift 6, MIT."* |
| **r/macapps & r/unixporn** | Showcase of mouse-first docking + TOML/Nix reproducibility | Side-by-side of interactive mouse flow and `aerofractal list-tree` / TOML config. |
| **AeroSpace / Nix communities** | Respectful downstream credit + `scripts/wm-switch` side-by-side coexistence | Highlight full MIT attribution to Nikita Bobko and zero-collision testing via separate bundle ID/socket. |
