# Launch gallery

Status: draft. Nothing here has been uploaded or posted.

Five 1270 × 760 WebP slides for Product Hunt, in upload order, and for any Show HN follow-up that needs a picture. If a form refuses WebP, convert with `dwebp slide.webp -o slide.png`.

| Slide | Alt text |
|---|---|
| [`1-float-until-you-dock.webp`](1-float-until-you-dock.webp) | Windows float until you dock them. A Mac desktop inside an amber pane |
| [`2-desktop-in-between.webp`](2-desktop-in-between.webp) | Finder is dragged to the right edge and a preview shows where it will land. Arc is docked left and the Desktop stays between |
| [`3-tabs-and-icons.webp`](3-tabs-and-icons.webp) | Finder and Notes share a space as tabs, and three small tiles show app icons |
| [`4-step-in.webp`](4-step-in.webp) | The whole layout with one corner framed in amber, beside the same corner filling the display |
| [`5-bring-your-config.webp`](5-bring-your-config.webp) | The config converter lists what it changed next to the finished file |

The video is [`site/public/samples/demo.mp4`](../../site/public/samples/demo.mp4): 15 seconds, 1920 × 1080 at 60 fps, with music, and it loops without a cut. Product Hunt takes video as a YouTube link, so it would need uploading there first.

**Say what it is.** The slides and the video are drawn by the website’s layout engine. They are not recordings of the Mac app, so don’t caption them as one. Slide 5 is the real converter page.

## Rendering

From `site/`, with ffmpeg, cwebp and a Chromium installed:

```bash
pnpm install --frozen-lockfile
pnpm exec playwright-core install chromium   # or set CHROMIUM=/path/to/chrome
pnpm media                                   # about 2.5 minutes; `pnpm media gallery` takes 10 seconds
```

The sources are in `site/media/`. The soundtrack is synthesised by `score.mjs`, so there is no music to license.
