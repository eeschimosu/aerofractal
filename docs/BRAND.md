# aerofractal Brand Identity & Design System

## 1. Brand Concept
**Optical Precision × Nested Spatial Calm.**
aerofractal combines the architectural discipline of Swiss instruments with tactile macOS spatial window craft. The visual metaphor is a camera aperture locking onto a nested space inside a living Desktop layout.

## 2. Visual Mark & App Icon
- **Canonical vector mark:** [`docs/assets/aerofractal-mark.svg`](assets/aerofractal-mark.svg)
- **macOS App Icon (1024×1024):** [`resources/Assets.xcassets/AppIcon.appiconset/icon.png`](../resources/Assets.xcassets/AppIcon.appiconset/icon.png) and [`docs/assets/icon.png`](assets/icon.png)
- **OG Social Card (1200×630):** [`docs/assets/og-image.png`](assets/og-image.png), a capture of the site's light-theme playground under the headline; the site serves the copy in `site/public/`
- **Icon generator:** [`scripts/render-brand-assets.swift`](../scripts/render-brand-assets.swift)

**Mark anatomy:**
1. Deep midnight optical slate squircle chassis (`#0D1526` → `#070C17`) with subtle top specular bevel.
2. Three-column balanced spatial composition: left docked pane, tactile vertical seam pill, recessed dashed center Desktop with two proportional floating cards, and subdivided right column.
3. Luminous amber-copper camera aperture frame (`#F59E0B` → `#D97706`) framing a nested fractal branch in the lower right.

## 3. Color Palette
Light is the default. The site opens light for every new visitor, whatever the system setting; dark is a choice made with the header toggle and kept in `localStorage.theme`. Both themes use the same roles, defined in `site/src/styles/global.css` (page) and `display.css` (windows and wallpaper).

| Token | Light | Dark | Role |
|---|---|---|---|
| `--ground` | `#EAF0F7` | `#111A2B` | Page canvas |
| `--surface` | `#FFFFFF` | `#19243A` | Panels, tables, controls |
| `--text` | `#0F1B2D` | `#EEF3FB` | Headings and labels |
| `--text-2` | `#42526A` | `#B6C3D9` | Prose |
| `--line` | `#CFDAE6` | `#2F3F5E` | Hairlines |
| `--action` | `#214CE0` | `#A3B8FF` | Buttons, links, command names, drop previews |
| `--camera` | `#E0720A` | `#FFB020` | The focused window and the camera, nothing else |
| `--frame` | `#1F9D4D` | `#4FD07D` | The rectangle drawn with ⌘⇧ |

Text meets WCAG AA (4.5:1, or 3:1 at large sizes) in both themes.

**Wallpaper:** nested panes in the golden ratio, lit from the top left, with one amber pane. It is the brand mark's nesting at display size, drawn in `site/src/components/Wallpaper.tsx`.

**macOS app:** follows the system appearance. Use materials with `.primary` or `labelColor` text, never fixed white or grey.

## 4. Typography
Two families on the web, self-hosted through Fontsource:
- **Display & Body:** `Space Grotesk`, tight tracking on headings, sentence case everywhere.
- **Commands and code:** `JetBrains Mono`, only for CLI commands, URLs, tree dumps and TOML. Shortcut keycaps use the Mac system font, because JetBrains Mono draws ⌃⌥ as one shape.
- **Native macOS app and the windows shown on the site:** SF Pro / SF Mono.

## 5. Voice & Copy Principles
- Concrete, mechanical, and calm. Describe exact behavior ("Launch moves nothing", "The Desktop stays between", "460 ms spring") instead of buzzwords.
- Never claim features that are unshipped or untested. Distinguish cleanly between what compiles/passes unit tests and what awaits signed real-window validation.
