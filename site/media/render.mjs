// Renders the demo film and the launch gallery. From site/: `pnpm media`. Needs ffmpeg, cwebp and a Chromium
// (CHROMIUM=/path/to/chrome, or one installed with `pnpm exec playwright-core install chromium`).
// Pass `film` or `gallery` to render only one of them.
import { execFileSync, spawn } from 'node:child_process';
import { mkdirSync, mkdtempSync, rmSync } from 'node:fs';
import { availableParallelism, tmpdir } from 'node:os';
import { join } from 'node:path';
import { fileURLToPath } from 'node:url';
import { chromium } from 'playwright-core';

const FPS = 60;
const FRAMES = 15 * FPS;
const POSTER_AT = 2.32;
const PORT = 4398;
const ORIGIN = `http://localhost:${PORT}`;
const SITE = fileURLToPath(new URL('..', import.meta.url));
const SAMPLES = join(SITE, 'public/samples');
const GALLERY = join(SITE, '../docs/launch-gallery');
const only = process.argv[2];
const work = mkdtempSync(join(tmpdir(), 'aerofractal-media-'));
const run = (cmd, args) => execFileSync(cmd, args, { stdio: ['ignore', 'inherit', 'inherit'] });

const server = spawn(
  process.execPath,
  ['node_modules/astro/astro.js', 'dev', '--config', 'media/astro.config.mjs', '--port', String(PORT)],
  { cwd: SITE, stdio: 'ignore' },
);

async function open(path, options) {
  const browser = await chromium.launch({ executablePath: process.env.CHROMIUM || undefined });
  const page = await browser.newPage(options);
  page.on('pageerror', (error) => {
    throw error;
  });
  await page.goto(ORIGIN + path);
  // On a cold start Vite bundles dependencies and reloads the page
  await page.waitForFunction(() => window.ready, null, { timeout: 15_000 });
  await page.evaluate(() => document.fonts.ready);
  return { browser, page };
}

async function film() {
  mkdirSync(SAMPLES, { recursive: true });
  const size = { viewport: { width: 1200, height: 675 }, deviceScaleFactor: 1.6 };
  const shoot = async (page, time, path) => {
    await page.evaluate((t) => window.seek(t), time);
    await page.screenshot({ path });
  };
  let next = 0;
  const worker = async () => {
    const { browser, page } = await open('/render-film', size);
    while (next < FRAMES) {
      const frame = next++;
      await shoot(page, frame / FPS, join(work, `${String(frame).padStart(4, '0')}.png`));
    }
    await browser.close();
  };
  await Promise.all(Array.from({ length: Math.max(1, availableParallelism() - 1) }, worker));

  run(process.execPath, [join(SITE, 'media/score.mjs'), join(work, 'score.wav')]);
  run('ffmpeg', [
    '-v', 'error', '-y', '-framerate', String(FPS), '-i', join(work, '%04d.png'), '-i', join(work, 'score.wav'),
    '-vf', 'scale=out_color_matrix=bt709:out_range=tv,format=yuv420p', '-af', 'loudnorm=I=-16:TP=-1.5:LRA=11',
    '-c:v', 'libx264', '-preset', 'slow', '-profile:v', 'high', '-crf', '19', '-maxrate', '2400k', '-bufsize', '4800k',
    '-colorspace', 'bt709', '-color_primaries', 'bt709', '-color_trc', 'bt709', '-g', '120',
    '-c:a', 'aac', '-b:a', '128k', '-ar', '48000', '-t', '15', '-movflags', '+faststart', join(SAMPLES, 'demo.mp4'),
  ]);
  const poster = join(work, `${String(Math.round(POSTER_AT * FPS)).padStart(4, '0')}.png`);
  run('cwebp', ['-quiet', '-q', '84', '-resize', '1280', '720', poster, '-o', join(SAMPLES, 'demo-poster.webp')]);
}

async function gallery() {
  mkdirSync(GALLERY, { recursive: true });
  const { browser, page } = await open('/render-gallery', { viewport: { width: 1270, height: 760 } });
  // The converter hydrates inside its frame
  await page.waitForTimeout(1500);
  for (const id of await page.$$eval('[data-slide]', (slides) => slides.map((s) => s.id))) {
    await page.evaluate((slide) => window.show(slide), id);
    const png = join(work, `${id}.png`);
    await page.screenshot({ path: png });
    run('cwebp', ['-quiet', '-q', '92', '-sharp_yuv', png, '-o', join(GALLERY, `${id}.webp`)]);
  }
  await browser.close();
}

try {
  for (let tries = 0; ; tries += 1) {
    const up = await fetch(`${ORIGIN}/render-film`).then((r) => r.ok, () => false);
    if (up) break;
    if (tries > 60) throw new Error('The media server did not start');
    await new Promise((resolve) => setTimeout(resolve, 500));
  }
  for (const path of ['/render-film', '/render-gallery']) await (await open(path)).browser.close();
  if (only !== 'gallery') await film();
  if (only !== 'film') await gallery();
} finally {
  server.kill();
  rmSync(work, { recursive: true, force: true });
}
