# aerofractal Brand Identity & Design System

## 1. Brand Concept
**Optical Precision × Nested Spatial Calm.**
aerofractal combines the architectural discipline of Swiss instruments with tactile macOS spatial window craft. The visual metaphor is a camera aperture locking onto a nested space inside a living Desktop layout.

## 2. Visual Mark & App Icon
- **Canonical vector mark:** [`docs/assets/aerofractal-mark.svg`](assets/aerofractal-mark.svg)
- **macOS App Icon (1024×1024):** [`resources/Assets.xcassets/AppIcon.appiconset/icon.png`](../resources/Assets.xcassets/AppIcon.appiconset/icon.png) and [`docs/assets/icon.png`](assets/icon.png)
- **OG Social Card (1200×630):** `site/public/og-image.webp`, with the same card as PNG for readers that can't open WebP (copied to [`docs/assets/og-image.png`](assets/og-image.png)). Rendered from [`scripts/og-card.html`](../scripts/og-card.html), which has the commands
- **Hero artwork:** `site/src/assets/nested-light.webp` and `nested-dark.webp`, plus `-small` versions for phones. It carries the install panel at the foot of the home page, the social card and the README banner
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
| `--surface` | `#FFFFFF` | `#19243A` | Controls and inputs |
| `--panel` | white, 76% | `#1E2B46`, 72% | Glass panels, tables, the toolbar |
| `--field-1` to `-3` | ice, periwinkle, aqua | the same hues, deep | The soft colour field behind the glass |
| `--text` | `#0F1B2D` | `#EEF3FB` | Headings and labels |
| `--text-2` | `#42526A` | `#B6C3D9` | Prose |
| `--line` | `#CFDAE6` | `#2F3F5E` | Hairlines |
| `--action` | `#214CE0` | `#A3B8FF` | Buttons, links, command names, drop previews |
| `--camera` | `#C25F00` | `#FFB020` | The focused window and the camera, nothing else |
| `--frame` | `#14803C` | `#4FD07D` | The rectangle drawn with ⌘⇧ |

Text meets WCAG AA (4.5:1, or 3:1 at large sizes) in both themes.

**Wallpaper:** nested panes in the golden ratio, lit from the top left, with one amber pane. It is the brand mark's nesting at display size, drawn in `site/src/components/Wallpaper.tsx`. It stays plain because windows cover most of it.

**Hero artwork:** the same nesting as a rendered relief that winds in to a single amber pane. Use it where that pane stays visible, not behind windows. The dark picture is the light one relit, so the geometry holds when the theme changes. The artwork was made with an image model and has no text in it; type is always set in code.

**Shape:** controls are pills, panels have an 18 px radius, windows keep the 10 px radius of the app.

**macOS app:** follows the system appearance. Use materials with `.primary` or `labelColor` text, never fixed white or grey.

## 4. Typography
Two families on the web, self-hosted through Fontsource:
- **Display & Body:** `Space Grotesk`, tight tracking on headings, sentence case everywhere.
- **Commands and code:** `JetBrains Mono`, only for CLI commands, URLs, tree dumps and TOML. Shortcut keycaps use the Mac system font, because JetBrains Mono draws ⌃⌥ as one shape.
- **Native macOS app and the windows shown on the site:** SF Pro / SF Mono.

## 5. Voice & Copy Principles
- Concrete, mechanical, and calm. Describe exact behavior ("Launch moves nothing", "The Desktop stays between", "460 ms spring") instead of buzzwords.
- Never claim features that are unshipped or untested. Distinguish cleanly between what compiles/passes unit tests and what awaits signed real-window validation.
