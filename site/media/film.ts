import { lerp, range, smoothstep } from '../src/engine/scrollEngine';
import { poseStage } from './stage';
import { DISPLAY_LEVEL, drawRelief, EYE_POINT, FRAME, paneAt, tiltAt } from './relief';

const CAPTIONS = [
  { from: 2.6, to: 3.75, text: 'Launch moves nothing' },
  { from: 3.85, to: 6.45, text: 'Drag to an edge to dock' },
  { from: 6.55, to: 7.95, text: 'Split any window' },
  { from: 8.05, to: 9.35, text: 'Hold to make tabs' },
  { from: 9.42, to: 10.45, text: 'Too tight? It waits as an icon' },
  { from: 10.52, to: 12.35, text: 'Step in', key: '⌃⌥↓' },
  { from: 12.42, to: 13.35, text: 'Show everything', key: '⌃⌥Space' },
];

/** Ends where it began, so the film loops without a cut */
const depthAt = (t: number) => {
  const settle = (x: number) => x * x * x * (x * (x * 6 - 15) + 10);
  return DISPLAY_LEVEL * (t < 8 ? settle(range(t, 0.25, 2.95)) : 1 - settle(range(t, 12.6, 14.55)));
};

const byId = (id: string) => document.getElementById(id)!;

export function placeDisplay(holder: HTMLElement, depth: number): void {
  const p = paneAt(DISPLAY_LEVEL, depth);
  // A rim of amber that closes as the display fills the frame
  const rim = 0.045 * smoothstep(range(DISPLAY_LEVEL - depth, 0, 1.6));
  const scale = (p.w / FRAME.w) * (1 - rim * 2);
  const angle = tiltAt(depth);
  const x = p.x + (p.w * rim) - EYE_POINT.x;
  const y = p.y + (p.h * rim) - EYE_POINT.y;
  holder.style.transform = `translate(${EYE_POINT.x}px, ${EYE_POINT.y}px) rotate(${angle}rad) translate(${x}px, ${y}px) scale(${scale})`;
  holder.style.opacity = String(range(p.w, 40, 130));
}

export function seek(t: number): void {
  const depth = depthAt(t);
  if (depth < DISPLAY_LEVEL) drawRelief(byId('relief') as HTMLCanvasElement, depth);
  const holder = byId('holder');
  placeDisplay(holder, depth);
  poseStage(holder, t);

  const card = document.querySelector<HTMLElement>('[data-card]')!;
  const away = t < 8 ? smoothstep(range(t, 0.75, 1.35)) : 1 - smoothstep(range(t, 13.45, 14.1));
  card.style.transform = `translateX(${lerp(0, -640, away)}px)`;

  const now = CAPTIONS.find((c) => t >= c.from && t < c.to);
  const box = byId('caption');
  box.style.opacity = '0';
  if (now) {
    const shown = smoothstep(range(t, now.from, now.from + 0.22)) * (1 - smoothstep(range(t, now.to - 0.14, now.to)));
    byId('caption-text').textContent = now.text;
    byId('caption-key').textContent = now.key ?? '';
    byId('caption-key').hidden = !now.key;
    box.style.opacity = String(shown);
    box.style.transform = `translate(-50%, ${lerp(14, 0, shown)}px)`;
  }
}

