/**
 * The site's wallpaper made endless. Each pane keeps the golden share of the one around it: right, bottom, left, then
 * top. Margins are a share of the pane, so every fourth pane is an exact smaller copy and the camera never runs out.
 */
import type { Rect } from '../src/engine/fractalLayout';

export const FRAME = { w: 1200, h: 675 };
/** The pane that holds the display. A multiple of four, so it has the shape of the frame */
export const DISPLAY_LEVEL = 12;

const GOLDEN = 0.618;
const MARGIN = 0.028;
const TILT = (-16 * Math.PI) / 180;

function cut(p: Rect, turn: number): Rect {
  const keep = { ...p };
  if (turn === 0) keep.x += p.w * (1 - GOLDEN);
  if (turn === 1) keep.y += p.h * (1 - GOLDEN);
  if (turn % 2 === 0) keep.w *= GOLDEN;
  else keep.h *= GOLDEN;
  return {
    x: keep.x + p.w * MARGIN,
    y: keep.y + p.h * MARGIN,
    w: keep.w - p.w * MARGIN * 2,
    h: keep.h - p.h * MARGIN * 2,
  };
}

const TURN: Rect[] = [{ x: 0, y: 0, ...FRAME }];
for (let i = 0; i < 4; i += 1) TURN.push(cut(TURN[i], i));
const SCALE = { x: TURN[4].w / FRAME.w, y: TURN[4].h / FRAME.h };
const EYE = { x: TURN[4].x / (1 - SCALE.x), y: TURN[4].y / (1 - SCALE.y) };

/** Pane `level` as seen by a camera at `depth`, before the tilt */
export function paneAt(level: number, depth: number): Rect {
  const turn = ((level % 4) + 4) % 4;
  const full = (level - turn - depth) / 4;
  const p = TURN[turn];
  const sx = SCALE.x ** full;
  const sy = SCALE.y ** full;
  return { x: EYE.x + (p.x - EYE.x) * sx, y: EYE.y + (p.y - EYE.y) * sy, w: p.w * sx, h: p.h * sy };
}

/** Level when the display fills the frame, tilted on the way there */
export const tiltAt = (depth: number): number => TILT * (1 - depth / DISPLAY_LEVEL);
export const EYE_POINT = EYE;

export function drawRelief(canvas: HTMLCanvasElement, depth: number): void {
  const css = getComputedStyle(document.documentElement);
  const color = (name: string) => css.getPropertyValue(name).trim();
  const fills = ['--wp-sun', '--wp-1', '--wp-2', '--wp-3', '--wp-4'].map(color);
  const ctx = canvas.getContext('2d')!;
  const ratio = canvas.width / FRAME.w;
  ctx.setTransform(ratio, 0, 0, ratio, 0, 0);
  ctx.fillStyle = fills[4];
  ctx.fillRect(0, 0, FRAME.w, FRAME.h);
  ctx.translate(EYE.x, EYE.y);
  ctx.rotate(tiltAt(depth));
  ctx.translate(-EYE.x, -EYE.y);

  for (let level = Math.floor(depth) - 9; level <= DISPLAY_LEVEL; level += 1) {
    const p = paneAt(level, depth);
    if (p.w < 0.5) break;
    ctx.fillStyle = fills[(((level - DISPLAY_LEVEL) % 5) + 5) % 5];
    ctx.fillRect(p.x, p.y, p.w, p.h);
    const cast = Math.min(p.w, p.h) * 0.13;
    ctx.fillStyle = color('--wp-shadow');
    ctx.beginPath();
    ctx.moveTo(p.x, p.y);
    ctx.lineTo(p.x + p.w, p.y);
    ctx.lineTo(p.x + p.w, p.y + cast);
    ctx.lineTo(p.x + cast, p.y + cast);
    ctx.lineTo(p.x + cast, p.y + p.h);
    ctx.lineTo(p.x, p.y + p.h);
    ctx.fill();
    ctx.strokeStyle = color('--wp-lip');
    ctx.lineWidth = Math.min(2.2, Math.max(0.3, p.w * 0.004));
    ctx.beginPath();
    ctx.moveTo(p.x + p.w, p.y);
    ctx.lineTo(p.x + p.w, p.y + p.h);
    ctx.lineTo(p.x, p.y + p.h);
    ctx.stroke();
  }
}
