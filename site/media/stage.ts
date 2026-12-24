/** Plays the layout engine against a clock. Every frame is a pure function of time, so renders repeat exactly. */
import { filmStates } from '../src/engine/scrollFilmController';
import { lerp, range, smoothstep } from '../src/engine/scrollEngine';
import { computeLayout, createPresetState, type ComputedLayout, type Rect } from '../src/engine/fractalLayout';

const SCREEN: Rect = { x: 0, y: 0, w: 1200, h: 641 };
const COLLAPSE = { w: 210, h: 109 };
const SETTLE = 0.46;

const states = { launch: createPresetState('launch'), left: createPresetState('dock-left'), ...filmStates() };
type Key = keyof typeof states;
const layouts = Object.fromEntries(
  Object.entries(states).map(([key, state]) => [key, computeLayout(state, SCREEN)]),
) as Record<Key, ComputedLayout>;

interface Point { x: number; y: number }
interface Beat {
  to: Key;
  start: number;
  /** Camera and layout moves: how long they take */
  length?: number;
  /** Drags: which window, when it arrives, when it is let go, and where the pointer ends */
  drag?: { id: string; arrive: number; release: number; at: Point };
}

/** Releases and camera steps land on the eighth notes of score.mjs: 128 bpm, so 0.234 s apart */
const NOTE = 60 / 128 / 2;
export const BEATS: Beat[] = [
  { to: 'left', start: 3.7, drag: { id: 'chrome', arrive: 4.2, release: 19 * NOTE, at: { x: 12, y: 300 } } },
  { to: 'thirds', start: 5.1, drag: { id: 'finder', arrive: 5.62, release: 25 * NOTE, at: { x: 1182, y: 280 } } },
  { to: 'split', start: 6.6, drag: { id: 'ghostty', arrive: 7.15, release: 32 * NOTE, at: { x: 205, y: 560 } } },
  { to: 'tabs', start: 8.05, drag: { id: 'notes', arrive: 8.5, release: 38 * NOTE, at: { x: 1000, y: 300 } } },
  { to: 'nested', start: 40 * NOTE, length: SETTLE },
  { to: 'dive1', start: 45 * NOTE, length: 0.7 },
  { to: 'dive2', start: 49 * NOTE, length: 0.7 },
  { to: 'nested', start: 53 * NOTE, length: 0.8 },
];

const ease = (t: number) => 1 - (1 - t) ** 3;
const mix = (a: Rect, b: Rect, t: number): Rect => ({
  x: lerp(a.x, b.x, t), y: lerp(a.y, b.y, t), w: lerp(a.w, b.w, t), h: lerp(a.h, b.h, t),
});
const find = (layout: ComputedLayout, id: string) => layout.windows.find((w) => w.window.id === id);
const stripOf = (layout: ComputedLayout) => layout.windows.find((w) => w.tabStripRect && !w.isParked)?.tabStripRect;

function place(el: HTMLElement, r: Rect): void {
  el.style.transform = `translate(${r.x}px, ${r.y}px)`;
  el.style.width = `${Math.max(0, r.w)}px`;
  el.style.height = `${Math.max(0, r.h)}px`;
}

const grip = (r: Rect): Point => ({ x: r.x + r.w * 0.45, y: r.y + 15 });

function cursorAt(time: number): Point & { opacity: number } {
  let from: Point = { x: 640, y: 420 };
  let since = 2.9;
  let key: Key = 'launch';
  for (const beat of BEATS) {
    if (!beat.drag) break;
    const { drag } = beat;
    const start = grip(find(layouts[key], drag.id)!.rect);
    if (time < beat.start) {
      const t = smoothstep(range(time, since, beat.start - 0.04));
      return { x: lerp(from.x, start.x, t), y: lerp(from.y, start.y, t), opacity: range(time, 2.9, 3.15) };
    }
    if (time < drag.release) {
      const t = smoothstep(range(time, beat.start, drag.arrive));
      return { x: lerp(start.x, drag.at.x, t), y: lerp(start.y, drag.at.y, t) - Math.sin(t * Math.PI) * 26, opacity: 1 };
    }
    from = drag.at;
    since = drag.release + 0.1;
    key = beat.to;
  }
  return { ...from, opacity: 1 - range(time, since, since + 0.35) };
}

export function poseStage(root: HTMLElement, time: number): void {
  const part = (name: string) => root.querySelector<HTMLElement>(`[data-part="${name}"]`)!;
  const index = BEATS.findLastIndex((b) => time >= b.start);
  const beat = BEATS[Math.max(0, index)];
  const fromKey: Key = index > 0 ? BEATS[index - 1].to : 'launch';
  const from = layouts[fromKey];
  const to = layouts[beat.to];
  const { drag } = beat;

  // While a window is dragged its neighbours make room; it joins them once released
  const room = drag
    ? smoothstep(range(time, drag.arrive - 0.16, drag.arrive + 0.2))
    : smoothstep(range(time, beat.start, beat.start + beat.length!));
  const drop = drag ? ease(range(time, drag.release, drag.release + SETTLE)) : room;

  place(part('desktop'), mix(from.desktopRect!, to.desktopRect!, room));

  const strip = part('strip');
  const [a, b] = [stripOf(from), stripOf(to)];
  if (a || b) place(strip, mix(a ?? b!, b ?? { ...a!, x: a!.x + SCREEN.w }, room));
  strip.style.opacity = String(a || b ? lerp(a ? 1 : 0, 1, room) : 0);

  const cursor = cursorAt(time);
  part('cursor').style.transform = `translate(${cursor.x - 2}px, ${cursor.y - 2}px)`;
  part('cursor').style.opacity = String(cursor.opacity);

  const preview = part('preview');
  preview.style.opacity = '0';
  if (drag) {
    const target = find(to, drag.id)!;
    const strip = target.tabStripRect;
    place(preview, strip ? { ...target.rect, y: strip.y, h: target.rect.h + strip.h } : target.rect);
    preview.style.opacity = String(range(time, drag.arrive - 0.12, drag.arrive + 0.08) * (1 - range(time, drag.release, drag.release + 0.2)));
  }

  for (const el of root.querySelectorAll<HTMLElement>('[data-win]')) {
    const id = el.dataset.win!;
    const start = find(from, id);
    const end = find(to, id);
    if (!start && !end) {
      el.style.opacity = '0';
      continue;
    }
    // A window that is not open yet grows out of the one it splits
    const first = start ?? find(from, 'ghostty')!;
    const last = end ?? find(to, 'ghostty')!;
    const held = drag?.id === id && index >= 0;
    let rect = mix(first.rect, last.rect, room);
    if (held) {
      const g = grip(first.rect);
      const p = cursorAt(Math.min(time, drag.release - 0.0001));
      rect = mix({ ...first.rect, x: first.rect.x + p.x - g.x, y: first.rect.y + p.y - g.y }, last.rect, drop);
    }
    place(el, rect);
    el.style.opacity = String(lerp(start && !start.isParked ? 1 : 0, end && !end.isParked ? 1 : 0, drop));
    const float = held ? drop < 0.6 : (room > 0.5 ? last : first).isFloat;
    el.style.zIndex = held && drop < 1 ? '30' : float ? '20' : '10';
    el.dataset.float = String(float);
    el.dataset.tabbed = String(Boolean((drop > 0.5 ? last : first).tabStripRect));
    const focus = held || (drag ? time < beat.start : room <= 0.5) ? (held ? id : states[fromKey].focusedWindowId) : states[beat.to].focusedWindowId;
    el.dataset.focused = String(focus === id);
    const tight = float || held ? 9 : Math.min(rect.w / COLLAPSE.w, rect.h / COLLAPSE.h);
    el.querySelector<HTMLElement>('.stage-icon')!.style.opacity = String(1 - range(tight, 1, 1.22));
  }
  part('camera').textContent = `In: ${(room > 0.5 ? to : from).cameraLabel}`;
}
