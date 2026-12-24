import { FILM_STEPS, type FilmKeyframe } from '../content';
import {
  computeLayout,
  createFilmNestedStates,
  createPresetState,
  formatTreeAscii,
  planDrop,
  type ComputedLayout,
  type Rect,
  type WorkbenchState,
} from './fractalLayout';
import { driveBySection, lerp, prefersReducedMotion, range, smoothstep } from './scrollEngine';

/** The app's 240 × 160 pt limit as a share of a laptop display, rounded up so the same tiles collapse at every width */
const COLLAPSE_SHARE = { w: 0.175, h: 0.17 };

const FILM_WINDOWS = ['chrome', 'ghostty', 'finder', 'notes', 'xcode', 'mail'] as const;

export function filmStates(): Record<FilmKeyframe, WorkbenchState> {
  const thirds = createPresetState('thirds');
  return {
    thirds,
    split: {
      ...thirds,
      root: planDrop(thirds.root, 'ghostty', { kind: 'window', targetId: 'chrome', side: 'bottom' }),
      focusedWindowId: 'ghostty',
    },
    tabs: createPresetState('nested-tabs'),
    ...createFilmNestedStates(),
  };
}

const mix = (a: Rect, b: Rect, t: number): Rect => ({
  x: lerp(a.x, b.x, t),
  y: lerp(a.y, b.y, t),
  w: lerp(a.w, b.w, t),
  h: lerp(a.h, b.h, t),
});

function place(el: HTMLElement, r: Rect): void {
  el.style.transform = `translate3d(${r.x.toFixed(1)}px, ${r.y.toFixed(1)}px, 0)`;
  el.style.width = `${Math.max(0, r.w).toFixed(1)}px`;
  el.style.height = `${Math.max(0, r.h).toFixed(1)}px`;
}

const findWindow = (layout: ComputedLayout, id: string) => layout.windows.find((w) => w.window.id === id);
const visibleStrip = (layout: ComputedLayout) => layout.windows.find((w) => w.tabStripRect && !w.isParked)?.tabStripRect;

export function initScrollFilm(): void {
  const byId = (id: string) => document.getElementById(id)!;
  const section = byId('film');
  const screen = byId('film-screen');
  const desktop = byId('film-desktop');
  const strip = byId('film-tabstrip');
  const stepEl = byId('film-step');
  const title = byId('film-title');
  const body = byId('film-body');
  const chord = byId('film-chord');
  const cam = byId('film-cam');
  const tree = byId('film-tree');
  const wins = FILM_WINDOWS.map((id) => ({ id, el: byId(`film-win-${id}`) }));

  const states = filmStates();
  let layouts = {} as Record<FilmKeyframe, ComputedLayout>;
  let stage = { w: 0, h: 0 };

  // Layout size, not the transformed box, so the tiles always fill the display
  const measure = () => {
    if (screen.clientWidth === stage.w && screen.clientHeight === stage.h) return;
    stage = { w: screen.clientWidth, h: screen.clientHeight };
    layouts = Object.fromEntries(
      Object.entries(states).map(([key, state]) => [key, computeLayout(state, { x: 0, y: 0, ...stage })]),
    ) as Record<FilmKeyframe, ComputedLayout>;
  };

  const collapseBelow = () => ({ w: Math.max(stage.w * COLLAPSE_SHARE.w, 84), h: stage.h * COLLAPSE_SHARE.h });

  let shown = -1;

  const render = (p: number) => {
    measure();
    const scaled = Math.min(p * FILM_STEPS.length, FILM_STEPS.length - 0.0001);
    const index = Math.floor(scaled);
    const step = FILM_STEPS[index];
    const fromKey = FILM_STEPS[Math.max(0, index - 1)].to;
    const from = layouts[fromKey];
    const to = layouts[step.to];
    // Move first, then rest long enough to read
    const t = smoothstep(range(scaled - index, 0, 0.62));

    if (from.desktopRect && to.desktopRect) place(desktop, mix(from.desktopRect, to.desktopRect, t));

    const stripA = visibleStrip(from);
    const stripB = visibleStrip(to);
    if (stripA || stripB) {
      const notes = (layout: ComputedLayout, h: number): Rect => {
        const r = findWindow(layout, 'notes')!.rect;
        return { ...r, h };
      };
      const h = (stripA ?? stripB)!.h;
      place(strip, mix(stripA ?? notes(from, h), stripB ?? { ...notes(to, h), y: notes(to, h).y - h }, t));
    }
    strip.style.opacity = String(lerp(stripA ? 1 : 0, stripB ? 1 : 0, t));

    const limit = collapseBelow();
    for (const { id, el } of wins) {
      const a = findWindow(from, id);
      const b = findWindow(to, id);
      if (!a && !b) {
        el.style.opacity = '0';
        continue;
      }
      // A window that is not open yet grows out of the one it splits
      const parent = (layout: ComputedLayout) => findWindow(layout, 'ghostty')!;
      const start = a ?? parent(from);
      const end = b ?? parent(to);
      const rect = mix(start.rect, end.rect, t);
      const now = t > 0.5 ? end : start;
      place(el, rect);
      el.style.opacity = lerp(a && !a.isParked ? 1 : 0, b && !b.isParked ? 1 : 0, t).toFixed(3);
      el.style.zIndex = now.isFloat ? '20' : '10';
      el.dataset.float = String(now.isFloat);
      el.dataset.tabbed = String(Boolean(now.tabStripRect));
      el.dataset.collapsed = String(!now.isFloat && (rect.w < limit.w || rect.h < limit.h));
      el.dataset.focused = String((t > 0.5 ? states[step.to] : states[fromKey]).focusedWindowId === id);
    }

    if (index !== shown) {
      shown = index;
      stepEl.textContent = `${index + 1} / ${FILM_STEPS.length}`;
      title.textContent = step.title;
      body.textContent = step.body;
      chord.textContent = step.chord;
      cam.textContent = `In: ${to.cameraLabel}`;
      tree.textContent = formatTreeAscii(states[step.to], to);
    }
  };

  // The server-rendered first frame is in percent; from here on the controller places everything in pixels
  [desktop, ...wins.map((w) => w.el)].forEach((el) => {
    el.style.left = '0';
    el.style.top = '0';
  });

  if (prefersReducedMotion()) {
    const still = (FILM_STEPS.findIndex((s) => s.to === 'nested') + 0.9) / FILM_STEPS.length;
    render(still);
    new ResizeObserver(() => render(still)).observe(screen);
    return;
  }
  driveBySection(section, render);
}
