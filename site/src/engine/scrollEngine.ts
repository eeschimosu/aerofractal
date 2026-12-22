const clamp01 = (v: number): number => Math.min(1, Math.max(0, v));

export const lerp = (a: number, b: number, t: number): number => a + (b - a) * t;
export const range = (v: number, a: number, b: number): number => clamp01((v - a) / Math.max(1e-6, b - a));
export const smoothstep = (t: number): number => {
  const x = clamp01(t);
  return x * x * (3 - 2 * x);
};

export function prefersReducedMotion(): boolean {
  return window.matchMedia('(prefers-reduced-motion: reduce)').matches;
}

/**
 * Calls `render` with 0–1 progress through a section taller than the viewport. Progress eases toward the scroll
 * position, so a mouse wheel moves the camera smoothly while the page itself scrolls natively. The loop runs only
 * while the section is on screen and progress is still settling.
 */
export function driveBySection(section: HTMLElement, render: (p: number) => void): void {
  let current = -1;
  let raf = 0;
  let last = 0;
  let visible = false;

  const target = () => {
    const rect = section.getBoundingClientRect();
    return clamp01(-rect.top / Math.max(1, rect.height - window.innerHeight));
  };

  const tick = (now: number) => {
    const goal = target();
    // A frame's timestamp can predate the wake that requested it
    const dt = Math.min(0.05, Math.max(0, now - last) / 1000);
    last = now;
    current = Math.abs(goal - current) < 0.0004 ? goal : lerp(current, goal, 1 - Math.exp(-14 * dt));
    render(current);
    raf = current === goal ? 0 : window.requestAnimationFrame(tick);
  };

  const wake = () => {
    if (!visible || raf) return;
    last = performance.now();
    raf = window.requestAnimationFrame(tick);
  };

  current = target();
  render(current);

  new IntersectionObserver(([entry]) => {
    visible = entry.isIntersecting;
    if (visible) wake();
  }).observe(section);
  window.addEventListener('scroll', wake, { passive: true });
  new ResizeObserver(() => render(current)).observe(section);
}
