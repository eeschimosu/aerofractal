import { describe, expect, it } from 'vitest';
import {
  bestFitCameraNode,
  computeLayout,
  createLaunchState,
  createPresetState,
  formatTreeAscii,
  planDrop,
  resizeSeam,
  selectFrameSpaces,
  tearOffTab,
} from './fractalLayout';

const VIEWPORT = { x: 0, y: 0, w: 960, h: 540 };

describe('fractalLayout engine', () => {
  it('starts at launch with all windows floating on the Desktop', () => {
    const state = createLaunchState();
    const layout = computeLayout(state, VIEWPORT);
    expect(layout.desktopRect).not.toBeNull();
    expect(layout.windows).toHaveLength(4);
    expect(layout.windows.every((w) => w.isFloat && !w.isParked)).toBe(true);
    expect(layout.seams).toHaveLength(0);
  });

  it('keeps the Desktop in the middle with equal thirds after left and right docks', () => {
    const state = createPresetState('thirds');
    const layout = computeLayout(state, VIEWPORT);
    const chrome = layout.windows.find((w) => w.window.id === 'chrome')!;
    const finder = layout.windows.find((w) => w.window.id === 'finder')!;
    const desktop = layout.desktopRect!;

    expect(Math.abs(chrome.rect.w - desktop.w)).toBeLessThan(1);
    expect(Math.abs(finder.rect.w - desktop.w)).toBeLessThan(1);
    expect(desktop.x).toBeGreaterThan(chrome.rect.x);
    expect(finder.rect.x).toBeGreaterThan(desktop.x);
    expect(layout.seams).toHaveLength(2);
  });

  it('scales floating windows proportionally when the Desktop compresses', () => {
    const launch = computeLayout(createLaunchState(), VIEWPORT);
    const thirds = computeLayout(createPresetState('thirds'), VIEWPORT);
    const notesLaunch = launch.windows.find((w) => w.window.id === 'notes')!;
    const notesThirds = thirds.windows.find((w) => w.window.id === 'notes')!;

    expect(notesThirds.isFloat).toBe(true);
    expect(notesThirds.rect.w).toBeLessThan(notesLaunch.rect.w);
    expect(notesThirds.rect.x).toBeGreaterThanOrEqual(thirds.desktopRect!.x);
  });

  it('creates a tab group on center drop and parks the inactive tab', () => {
    const state = createPresetState('nested-tabs');
    const layout = computeLayout(state, VIEWPORT);
    const notes = layout.windows.find((w) => w.window.id === 'notes')!;
    const finder = layout.windows.find((w) => w.window.id === 'finder')!;

    expect(notes.tabGroupId).toBeDefined();
    expect(notes.tabGroupId).toBe(finder.tabGroupId);
    expect(notes.isParked).toBe(false);
    expect(finder.isParked).toBe(true);
    expect(notes.tabs).toHaveLength(2);
  });

  it('resizes only the two adjacent tiles when dragging a seam', () => {
    const state = createPresetState('thirds');
    const before = computeLayout(state, VIEWPORT);
    const seam = before.seams[0];
    const resizedRoot = resizeSeam(state.root, seam.parentId, seam.beforeId, seam.afterId, 0.15);
    const after = computeLayout({ ...state, root: resizedRoot }, VIEWPORT);

    const chromeBefore = before.windows.find((w) => w.window.id === 'chrome')!;
    const chromeAfter = after.windows.find((w) => w.window.id === 'chrome')!;
    const finderBefore = before.windows.find((w) => w.window.id === 'finder')!;
    const finderAfter = after.windows.find((w) => w.window.id === 'finder')!;

    expect(chromeAfter.rect.w).toBeGreaterThan(chromeBefore.rect.w);
    expect(after.desktopRect!.w).toBeLessThan(before.desktopRect!.w);
    expect(Math.abs(finderAfter.rect.w - finderBefore.rect.w)).toBeLessThan(0.5);
  });

  it('parks off-camera windows when zooming onto a nested branch', () => {
    const state = createPresetState('zoomed');
    const layout = computeLayout(state, VIEWPORT);
    const chrome = layout.windows.find((w) => w.window.id === 'chrome')!;
    const ghostty = layout.windows.find((w) => w.window.id === 'ghostty')!;
    const notes = layout.windows.find((w) => w.window.id === 'notes')!;

    expect(chrome.isParked).toBe(false);
    expect(ghostty.isParked).toBe(false);
    expect(notes.isParked).toBe(true);
    expect(Math.abs(chrome.rect.w - (VIEWPORT.w - 20))).toBeLessThan(2);
  });

  it('undocks a docked window back to the Desktop on float drop', () => {
    const state = createPresetState('dock-left');
    const floated = planDrop(state.root, 'chrome', { kind: 'desktop-float' });
    const layout = computeLayout({ ...state, root: floated }, VIEWPORT);
    expect(layout.windows.every((w) => w.isFloat)).toBe(true);
  });

  it('tears off a tab and dissolves the remaining single-tab group', () => {
    const state = createPresetState('nested-tabs');
    const nextRoot = tearOffTab(state.root, 'notes');
    const layout = computeLayout({ ...state, root: nextRoot }, VIEWPORT);
    const notes = layout.windows.find((w) => w.window.id === 'notes')!;
    const finder = layout.windows.find((w) => w.window.id === 'finder')!;
    expect(notes.isFloat).toBe(true);
    expect(finder.tabGroupId).toBeUndefined();
    expect(finder.isParked).toBe(false);
  });

  it('formats live list-tree ASCII output with camera and parked markers', () => {
    const state = createPresetState('zoomed');
    const layout = computeLayout(state, VIEWPORT);
    const ascii = formatTreeAscii(state, layout);
    expect(ascii).toContain('workspace display-1');
    expect(ascii).toContain('[camera]');
    expect(ascii).toContain('tabs');
    expect(ascii).toContain('parked');
  });

  it('snaps a ⌘⇧ framing rectangle to spaces covered more than 50%', () => {
    const state = createPresetState('thirds');
    const sel = selectFrameSpaces({ x: 15, y: 15, w: 600, h: 500 }, state, VIEWPORT);
    expect(sel).not.toBeNull();
    expect(sel!.count).toBe(2);
    expect(sel!.cameraRect.w).toBeGreaterThan(0.6);
    expect(sel!.cameraRect.w).toBeLessThan(0.72);
  });

  it('resolves continuous pinch cameraRect to the best-fitting node by IoU', () => {
    const state = createPresetState('thirds');
    const leftFit = bestFitCameraNode({ x: 0.0, y: 0.0, w: 0.34, h: 1.0 }, state, VIEWPORT);
    expect(leftFit).toBe('chrome');
    const fullFit = bestFitCameraNode({ x: 0.0, y: 0.0, w: 0.96, h: 1.0 }, state, VIEWPORT);
    expect(fullFit).toBeNull();
  });

  it('stacks floating windows without overlap inside compressed Desktop thirds on desktop and mobile', () => {
    const state = createPresetState('thirds');
    for (const vp of [
      { x: 0, y: 0, w: 1150, h: 420 },
      { x: 0, y: 0, w: 350, h: 310 },
    ]) {
      const layout = computeLayout(state, vp);
      const ghostty = layout.windows.find((w) => w.window.id === 'ghostty')!;
      const notes = layout.windows.find((w) => w.window.id === 'notes')!;
      expect(ghostty.rect.y + ghostty.rect.h).toBeLessThanOrEqual(notes.rect.y);
      expect(notes.rect.y + notes.rect.h).toBeLessThanOrEqual(layout.desktopRect!.y + layout.desktopRect!.h);
    }
  });

  it('splits the parent tab group cleanly when dropping onto an edge of a tabbed window', () => {
    const state = createPresetState('nested-tabs');
    const nextRoot = planDrop(state.root, 'chrome', { kind: 'window', targetId: 'notes', side: 'left' });
    const layout = computeLayout({ ...state, root: nextRoot }, VIEWPORT);
    const chrome = layout.windows.find((w) => w.window.id === 'chrome')!;
    const notes = layout.windows.find((w) => w.window.id === 'notes')!;
    const finder = layout.windows.find((w) => w.window.id === 'finder')!;

    // Tab group must remain intact (2 direct window tabs: Finder + Notes) and non-overlapping with Arc
    expect(notes.tabGroupId).toBeDefined();
    expect(notes.tabGroupId).toBe(finder.tabGroupId);
    expect(notes.tabs).toHaveLength(2);
    expect(chrome.tabGroupId).toBeUndefined();
    expect(chrome.isParked).toBe(false);
    expect(chrome.rect.x + chrome.rect.w).toBeLessThanOrEqual(notes.rect.x);
    expect(notes.isParked !== finder.isParked).toBe(true);
  });

  it('never overflows desktopRect bottom when vertically compressed with 4 floats', () => {
    const state = createLaunchState();
    const layout = computeLayout(state, { x: 0, y: 0, w: 350, h: 170 });
    const desktop = layout.desktopRect!;
    for (const w of layout.windows) {
      expect(w.rect.y + w.rect.h).toBeLessThanOrEqual(desktop.y + desktop.h);
    }
  });
});
