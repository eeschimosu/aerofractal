import {
  collectWindows,
  computeLayout,
  createInitialWindows,
  createPresetState,
  findDesktop,
  findNodeById,
  nextContainerId,
  planDrop,
  type AppWindow,
  type LayoutMetrics,
  type LayoutNode,
  type Orientation,
  type Rect,
  type TileContainer,
  type WorkbenchState,
} from '../engine/fractalLayout';
import { chordSymbols } from './chord';
import { gapPoints, splitShell, type KeyConfig } from './config';
import {
  arrangeFloats,
  averageWeight,
  detach,
  dockedWindows,
  entryWindow,
  isDirection,
  latestIn,
  moveInTree,
  neighbour,
  nest,
  opposite,
  pathTo,
  stepOf,
  tidy,
} from './tree';

/** The demo stands for a display this wide. Gaps, resize steps and collapse limits are in its points */
const DISPLAY_WIDTH = 1440;
/** SeamDrag.minLength */
const MIN_TILE = 120;

export interface Sim {
  wb: WorkbenchState;
  mode: string;
  /** Focused windows, latest first */
  recent: string[];
}

export interface SimResult {
  sim: Sim;
  ok: boolean;
  note: string;
}

export interface SimContext {
  config: KeyConfig;
  viewport: Rect;
}

export function metricsFor({ gaps, collapse }: KeyConfig, stageWidth: number): LayoutMetrics {
  const scale = stageWidth / DISPLAY_WIDTH;
  return {
    innerH: gapPoints(gaps.innerH) * scale,
    innerV: gapPoints(gaps.innerV) * scale,
    outer: {
      left: gapPoints(gaps.left) * scale,
      right: gapPoints(gaps.right) * scale,
      top: gapPoints(gaps.top) * scale,
      bottom: gapPoints(gaps.bottom) * scale,
    },
    collapse: { w: collapse[0] * scale, h: collapse[1] * scale },
  };
}

/** Arc over Ghostty on the left, Notes floating in the middle, Finder on the right */
export function createSim(): Sim {
  const base = createPresetState('thirds');
  const root = tidy(planDrop(base.root, 'ghostty', { kind: 'window', targetId: 'chrome', side: 'bottom' }));
  return { wb: { ...base, root, focusedWindowId: 'chrome' }, mode: 'main', recent: ['chrome', 'finder', 'ghostty', 'notes'] };
}

const wholeLayout = (wb: WorkbenchState, ctx: SimContext) => computeLayout({ ...wb, cameraNodeId: null, cameraRect: null }, ctx.viewport, metricsFor(ctx.config, ctx.viewport.w));

/** While focus moves, floats stand in for the Desktop, ordered by where they are */
function floatsAsTiles(sim: Sim, ctx: SimContext): TileContainer {
  const root = structuredClone(sim.wb.root);
  const desktop = findDesktop(root);
  const parent = pathTo(root, 'desktop').at(-2);
  if (!desktop?.floats.length || sim.wb.desktopHidden || parent?.kind !== 'container') return root;
  const rects = wholeLayout(sim.wb, ctx).nodeRects;
  const centre = ({ id }: AppWindow) => (parent.orientation === 'h' ? rects[id].x + rects[id].w / 2 : rects[id].y + rects[id].h / 2);
  parent.children.splice(parent.children.indexOf(desktop), 1, ...[...desktop.floats].sort((a, b) => centre(a) - centre(b)));
  return root;
}

function setCamera(wb: WorkbenchState, nodeId: string | null): WorkbenchState {
  if (wb.cameraNodeId === nodeId && !wb.cameraRect) return wb;
  const history = [...wb.history.slice(0, wb.historyIndex + 1), { cameraNodeId: nodeId, cameraRect: null }];
  return { ...wb, cameraNodeId: nodeId, cameraRect: null, history, historyIndex: history.length - 1 };
}

/** The camera grows until it shows the focused window */
function widen(wb: WorkbenchState): WorkbenchState {
  if (!wb.cameraNodeId) return wb;
  const camera = pathTo(wb.root, wb.cameraNodeId);
  const holder = [...camera].reverse().find((n) => pathTo(n, wb.focusedWindowId).length > 0);
  if (!holder) return { ...wb, cameraNodeId: null };
  return holder.id === wb.cameraNodeId ? wb : setCamera(wb, holder.id === 'root' ? null : holder.id);
}

export function focusWindow(sim: Sim, id: string): Sim {
  const root = structuredClone(sim.wb.root);
  for (const node of pathTo(root, id)) {
    if (node.kind === 'container' && node.layout === 'tabs') node.activeTabId = node.children.find((c) => pathTo(c, id).length)?.id;
  }
  return { ...sim, wb: widen({ ...sim.wb, root, focusedWindowId: id }), recent: [id, ...sim.recent.filter((r) => r !== id)] };
}

export function runCommands(sim: Sim, commands: string[], ctx: SimContext): SimResult {
  let result: SimResult = { sim, ok: true, note: '' };
  for (const command of commands) {
    const next = runChain(result.sim, command.trim(), ctx);
    // `['join-with left', 'mode main']` should report the join, not the mode change
    const note = command.startsWith('mode ') && result.note ? result.note : next.note;
    result = { sim: next.sim, ok: result.ok && next.ok, note };
  }
  return result;
}

function runChain(sim: Sim, command: string, ctx: SimContext): SimResult {
  if (command.startsWith('exec-and-forget')) return run(sim, command, ctx);
  const parts = splitShell(command);
  let result = run(sim, parts[0].trim(), ctx);
  for (let i = 2; i < parts.length; i += 2) {
    const operator = parts[i - 1];
    if (!parts[i].trim() || (operator === '&&' && !result.ok) || (operator === '||' && result.ok)) continue;
    result = run(result.sim, parts[i].trim(), ctx);
  }
  return result;
}

const FLAG_VALUES = /^(stop|fail|create-implicit-container|wrap-around-\S+|workspace|all-monitors-outer-frame)$/;

function run(sim: Sim, command: string, ctx: SimContext): SimResult {
  const words = command.split(/\s+/);
  const flags = words.filter((w) => w.startsWith('--'));
  const args = words.slice(1).filter((w) => !w.startsWith('--') && !FLAG_VALUES.test(w));
  const dir = args.find(isDirection);
  const { wb } = sim;
  const id = wb.focusedWindowId;
  const focused = findNodeById(wb.root, id);
  const app = focused?.kind === 'window' ? focused.app : 'The window';
  const parent = pathTo(wb.root, id).at(-2);
  const floating = parent?.kind === 'desktop';

  const done = (next: Partial<WorkbenchState>, note: string): SimResult => ({ sim: { ...sim, wb: { ...wb, ...next } }, ok: true, note });
  const stay = (note: string): SimResult => ({ sim, ok: false, note });
  const restructured = (root: TileContainer, note: string): SimResult => {
    tidy(root);
    const cameraNodeId = wb.cameraNodeId && findNodeById(root, wb.cameraNodeId) ? wb.cameraNodeId : null;
    return { sim: { ...sim, wb: widen({ ...wb, root, cameraNodeId }) }, ok: true, note };
  };
  const focusOn = (target: string): SimResult => {
    const next = focusWindow(sim, target);
    const shown = computeLayout(next.wb, ctx.viewport, metricsFor(ctx.config, ctx.viewport.w)).windows.find((w) => w.window.id === target);
    if (!shown?.isCollapsed) return { sim: next, ok: true, note: `${shown?.window.app ?? 'The window'} has focus.` };
    // Focusing a window that shows as an icon brings it on screen
    const wbIn = setCamera(next.wb, shown.tabGroupId ?? target);
    return { sim: { ...next, wb: wbIn }, ok: true, note: `${shown.window.app} was an icon, so the camera went to it.` };
  };

  switch (words[0]) {
    case 'focus': {
      const step = { 'dfs-next': 1, 'dfs-prev': -1 }[args[0]];
      if (step) {
        const windows = dockedWindows(wb.root);
        const next = windows[windows.findIndex((w) => w.id === id) + step];
        return next ? focusOn(next.id) : stay('That is the last docked window.');
      }
      if (!dir) return stay('This demo moves focus by direction only.');
      const tiles = floatsAsTiles(sim, ctx);
      const found = neighbour(tiles, id, dir);
      const inCamera = found && (!wb.cameraNodeId || pathTo(tiles, found.parent.id).some((n) => n.id === wb.cameraNodeId));
      const from = inCamera ? found.parent.children[found.index] : /wrap-around/.test(command) ? tiles : null;
      const target = from && entryWindow(from, dir, sim.recent);
      return target ? focusOn(target) : stay(`Nothing further ${dir} of ${app}${wb.cameraNodeId ? ' in this space' : ''}.`);
    }

    case 'focus-back-and-forth': {
      const previous = sim.recent.find((r) => r !== id && findNodeById(wb.root, r));
      return previous ? focusOn(previous) : stay('No other window has had focus.');
    }

    case 'swap': {
      const root = structuredClone(wb.root);
      const found = dir && neighbour(root, id, dir);
      const other = found && entryWindow(found.parent.children[found.index], dir, sim.recent);
      const a = findNodeById(root, id);
      const b = other && findNodeById(root, other);
      if (a?.kind !== 'window' || !b || b.kind !== 'window') return stay(`Nothing ${dir ?? 'there'} of ${app} to swap with.`);
      const [first, second] = [{ ...a }, { ...b }];
      Object.assign(a, second, { weight: first.weight, placement: first.placement });
      Object.assign(b, first, { weight: second.weight, placement: second.placement });
      const swapped = restructured(root, `${first.app} and ${second.app} traded places.`);
      return { ...swapped, sim: focusWindow(swapped.sim, id) };
    }

    case 'move': {
      if (!dir) return stay('Move needs a direction.');
      if (floating) return stay(`${app} is floating. Dock it first, by dragging or with layout tiling.`);
      const moved = moveInTree(structuredClone(wb.root), id, dir, sim.recent, nextContainerId);
      return moved ? restructured(moved.root, `${app} ${moved.how}.`) : stay(`${app} can’t move ${dir}.`);
    }

    case 'join-with': {
      const root = structuredClone(wb.root);
      const found = dir && neighbour(root, id, dir);
      if (!found || !dir) return stay(`Nothing ${dir ?? 'there'} of ${app} to join.`);
      const target = found.parent.children[found.index];
      const win = detach(root, id);
      if (!win) return stay(`${app} can’t join anything.`);
      const pair: LayoutNode[] = [
        { ...win, weight: 1 },
        { ...target, weight: 1 },
      ];
      found.parent.children.splice(found.parent.children.indexOf(target), 1, {
        kind: 'container',
        id: nextContainerId(),
        orientation: opposite(found.parent.orientation),
        layout: 'tiles',
        weight: target.weight,
        children: stepOf(dir) > 0 ? pair : pair.reverse(),
      });
      return restructured(root, `${app} joined the space ${{ left: 'on its left', right: 'on its right', up: 'above it', down: 'below it' }[dir]}.`);
    }

    case 'layout':
      return changeLayout();

    case 'resize':
      return resize();

    case 'balance-sizes': {
      const root = structuredClone(wb.root);
      const even = (c: TileContainer) => {
        for (const child of c.children) {
          child.weight = 1;
          if (child.kind === 'container') even(child);
        }
      };
      even(root);
      return done({ root }, 'Every tile has an equal share.');
    }

    case 'flatten-workspace-tree': {
      const root = structuredClone(wb.root);
      const desktop = findDesktop(root);
      const windows = dockedWindows(root);
      const flat: LayoutNode[] = !desktop ? windows : root.children.includes(desktop) ? [desktop, ...windows] : [...windows, desktop];
      for (const node of flat) node.weight = 1;
      return restructured({ ...root, layout: 'tiles', children: flat }, 'Every docked window sits directly on the display.');
    }

    case 'arrange': {
      const root = structuredClone(wb.root);
      const { nodeRects } = wholeLayout(wb, ctx);
      const x = (node: string) => nodeRects[node].x + nodeRects[node].w / 2;
      const y = (node: string) => nodeRects[node].y + nodeRects[node].h / 2;
      const docked = !wb.desktopHidden && arrangeFloats(root, x, y, nextContainerId);
      return docked ? restructured(root, 'Every floating window is docked beside the Desktop.') : stay('Nothing floats on the Desktop.');
    }

    case 'float-all': {
      const root = structuredClone(wb.root);
      const desktop = findDesktop(root);
      if (!desktop) return stay('There is no Desktop here.');
      desktop.floats = collectWindows(root);
      desktop.weight = 1;
      const next = setCamera({ ...wb, root: { ...root, children: [desktop] }, desktopHidden: false }, null);
      return done(next, 'Every window floats on the Desktop.');
    }

    case 'desktop': {
      const hide = args[0] === 'hide' || (args[0] === 'toggle' && !wb.desktopHidden);
      if (!hide) return done({ desktopHidden: false }, 'The Desktop is back in its place.');
      const docked = dockedWindows(wb.root);
      if (!docked.length) return stay('Dock a window first. Then you can hide the Desktop.');
      const hidden = { ...sim, wb: { ...wb, desktopHidden: true, cameraNodeId: wb.cameraNodeId === 'desktop' ? null : wb.cameraNodeId } };
      const heir = sim.recent.find((r) => docked.some((w) => w.id === r)) ?? docked[0].id;
      return { sim: floating ? focusWindow(hidden, heir) : hidden, ok: true, note: 'The Desktop is hidden. The docked windows share its space.' };
    }

    case 'zoom-reset':
      return wb.cameraNodeId || wb.cameraRect ? done(setCamera(wb, null), 'Showing everything.') : stay('Already showing everything.');

    case 'zoom-in':
      return zoomIn();

    case 'zoom-out': {
      const up = wb.cameraNodeId && pathTo(wb.root, wb.cameraNodeId).at(-2);
      if (!up) return stay('Already showing everything.');
      return done(setCamera(wb, up.id === 'root' ? null : up.id), up.id === 'root' ? 'Showing everything.' : 'Stepped out one level.');
    }

    case 'zoom-back':
    case 'zoom-forward': {
      const back = words[0] === 'zoom-back';
      const historyIndex = wb.historyIndex + (back ? -1 : 1);
      const entry = wb.history[historyIndex];
      if (!entry) return stay(back ? 'No earlier camera position.' : 'No later camera position.');
      return done({ ...entry, historyIndex }, back ? 'Back one camera position.' : 'Forward one camera position.');
    }

    case 'zoom-sibling': {
      const holder = wb.cameraNodeId ? pathTo(wb.root, wb.cameraNodeId).at(-2) : null;
      if (!holder || holder.kind === 'window') return stay('Step in first. Then this moves to the space beside it.');
      const siblings: LayoutNode[] = (holder.kind === 'container' ? holder.children : holder.floats).filter((n) => collectWindows(n).length);
      const at = siblings.findIndex((n) => n.id === wb.cameraNodeId);
      const next = siblings[(at + (flags.includes('--prev') ? -1 : 1) + siblings.length) % siblings.length];
      const target = next && next.id !== wb.cameraNodeId ? latestIn(next, sim.recent) : null;
      if (!target) return stay('There is no other space at this level.');
      return { sim: focusWindow({ ...sim, wb: setCamera(wb, next.id) }, target), ok: true, note: 'Moved to the space beside it.' };
    }

    case 'save-view': {
      const slot = Number(args[0]);
      const view = { cameraNodeId: wb.cameraNodeId, cameraRect: wb.cameraRect, focusedWindowId: id };
      return done({ savedViews: { ...wb.savedViews, [slot]: view } }, `Saved as view ${slot}.`);
    }

    case 'goto-view': {
      const slot = Number(args[0]);
      const view = wb.savedViews[slot];
      if (!view) {
        const save = ctx.config.modes.find((m) => m.name === 'main')?.bindings.find((b) => b.commands.includes(`save-view ${slot}`));
        return stay(`View ${slot} is empty.${save ? ` Save one with ${chordSymbols(save.chord)}.` : ''}`);
      }
      const camera = view.cameraNodeId && findNodeById(wb.root, view.cameraNodeId) ? view.cameraNodeId : null;
      const moved = { ...sim, wb: setCamera(wb, camera) };
      return { sim: findNodeById(wb.root, view.focusedWindowId) ? focusWindow(moved, view.focusedWindowId) : moved, ok: true, note: `View ${slot}.` };
    }

    case 'split-finder': {
      const finder = createInitialWindows().find((w) => w.id === 'finder');
      const root = structuredClone(wb.root);
      const desktop = findDesktop(root);
      if (collectWindows(root).length >= 8 || !finder || !desktop) return stay('That is enough windows for one demo. Reset to start again.');
      const fresh: AppWindow = { ...finder, id: `finder-${nextContainerId()}`, title: 'Home' };
      desktop.floats.push(fresh);
      const beside = floating ? sim.recent.find((r) => dockedWindows(root).some((w) => w.id === r)) : id;
      const next = planDrop(root, fresh.id, beside ? { kind: 'window', targetId: beside, side: 'right' } : { kind: 'screen', side: 'right' });
      nest(next);
      return { sim: focusWindow({ ...sim, wb: setCamera({ ...wb, root: next }, null) }, fresh.id), ok: true, note: 'A new Finder window docked beside it.' };
    }

    case 'close':
    case 'close-all-windows-but-current': {
      const all = collectWindows(wb.root);
      if (all.length === 1) return stay('That is the last window in this demo.');
      const others = words[0] !== 'close';
      const root = structuredClone(wb.root);
      for (const w of all) if ((w.id !== id) === others) detach(root, w.id);
      if (others) return restructured(root, `Only ${app} is left.`);
      const heir = latestIn(root, sim.recent) ?? id;
      const next = { ...sim, wb: { ...wb, focusedWindowId: heir }, recent: sim.recent.filter((r) => r !== id) };
      tidy(root);
      const cameraNodeId = wb.cameraNodeId && findNodeById(root, wb.cameraNodeId) ? wb.cameraNodeId : null;
      return { sim: focusWindow({ ...next, wb: { ...next.wb, root, cameraNodeId } }, heir), ok: true, note: `${app} closed.` };
    }

    case 'mode': {
      if (!ctx.config.modes.some((m) => m.name === args[0])) return stay(`This config has no ${args[0]} mode.`);
      return { sim: { ...sim, mode: args[0] }, ok: true, note: args[0] === 'main' ? 'Back to the main keys.' : `The ${args[0]} keys are active.` };
    }

    case 'split':
      return stay('Split does nothing while nested containers are flattened. Use join-with.');
    case 'exec-and-forget':
      return { sim, ok: true, note: 'On your Mac this runs a shell command.' };
    case 'reload-config':
      return { sim, ok: true, note: 'On your Mac this reads the config file again.' };
    default:
      return { sim, ok: true, note: `${words[0]} needs a real Mac, so nothing moves here.` };
  }

  function zoomIn(): SimResult {
    const target = flags.includes('--window') ? id : flags.includes('--desktop') ? 'desktop' : null;
    if (target) {
      const name = target === 'desktop' ? 'The Desktop' : app;
      if (wb.cameraNodeId !== target) return done(setCamera(wb, target), `${name} fills the display. Press it again to go back.`);
      const before = wb.history[wb.historyIndex - 1];
      return done(before ? { ...before, historyIndex: wb.historyIndex - 1 } : setCamera(wb, null), 'Back to where the camera was.');
    }
    const path = pathTo(wb.root, id);
    const at = wb.cameraNodeId ? path.findIndex((n) => n.id === wb.cameraNodeId) : 0;
    const next = path[at + 1];
    if (at === -1 || !next || next.id === id) return stay(`This step stops one level above ${app}.`);
    return done(setCamera(wb, next.id), 'Stepped in one level.');
  }

  function resize(): SimResult {
    const amount = args[1]?.match(/^([+-]?)(\d+)$/);
    if (floating) return stay(`${app} is floating. Resize works on docked windows.`);
    const root = structuredClone(wb.root);
    const path = pathTo(root, id);
    const tiled = path.flatMap((node, i) => {
      const holder = path[i - 1];
      return holder?.kind === 'container' && holder.layout === 'tiles' ? [{ node, holder }] : [];
    });
    tiled.reverse();
    const smart = tiled[0]?.holder.orientation;
    const axes: Record<string, Orientation | undefined> = { width: 'h', height: 'v', smart, 'smart-opposite': smart && opposite(smart) };
    const pick = tiled.find((t) => t.holder.orientation === axes[args[0]]);
    const tiles = pick?.holder.children.filter((c) => c.kind !== 'desktop' || !wb.desktopHidden) ?? [];
    if (!pick || !amount || tiles.length < 2) return stay(`${app} has nothing beside it to take space from.`);
    const { node, holder } = pick;
    const rect = wholeLayout(wb, ctx).nodeRects[holder.id];
    const length = ((holder.orientation === 'h' ? rect.w : rect.h) * DISPLAY_WIDTH) / ctx.viewport.w;
    const toPoints = length / tiles.reduce((sum, c) => sum + c.weight, 0);
    const siblings = tiles.filter((c) => c !== node);
    const size = node.weight * toPoints;
    const floor = tiles.every((c) => c.weight * toPoints >= MIN_TILE) ? MIN_TILE : 1;
    const wanted = amount[1] ? Number(amount[0]) : Number(amount[2]) - size;
    const most = Math.min(...siblings.map((s) => Math.max(0, s.weight * toPoints - floor))) * siblings.length;
    const diff = Math.min(Math.max(wanted, -Math.max(0, size - floor)), most);
    if (Math.abs(diff) < 0.5) return stay(`${app} is as ${wanted > 0 ? 'large' : 'small'} as it can get here.`);
    node.weight += diff / toPoints;
    for (const s of siblings) s.weight -= diff / toPoints / siblings.length;
    return done({ root }, `${app} is ${Math.abs(Math.round(diff))} pt ${diff > 0 ? 'larger' : 'smaller'}.`);
  }

  function changeLayout(): SimResult {
    const holder = flags.includes('--root') ? wb.root : parent;
    const tiled = holder?.kind === 'container' ? holder : null;
    const axis = (name: string): Orientation | null => (/^(horizontal|h_)/.test(name) ? 'h' : /^(vertical|v_)/.test(name) ? 'v' : null);
    const matches = (name: string) => {
      if (name === 'floating' || name === 'tiling') return Boolean(tiled) === (name === 'tiling');
      const layout = name === 'tabs' ? 'tabs' : name.endsWith('tiles') ? 'tiles' : tiled?.layout;
      return tiled !== null && tiled.layout === layout && (axis(name) ?? tiled.orientation) === tiled.orientation;
    };
    const target = args.find((a) => !matches(a)) ?? args[0];
    if (!target || matches(target)) return stay(`${app} is already that way.`);
    if (target === 'floating') return restructured(planDrop(wb.root, id, { kind: 'desktop-float' }), `${app} floats on the Desktop.`);
    const root = structuredClone(wb.root);
    if (target === 'tiling') {
      const win = detach(root, id);
      const latest = sim.recent.find((r) => dockedWindows(root).some((w) => w.id === r));
      const beside = latest ? pathTo(root, latest).at(-2) : root;
      if (!win || beside?.kind !== 'container') return stay(`${app} can’t dock here.`);
      win.weight = averageWeight(beside);
      beside.children.splice(latest ? beside.children.findIndex((c) => c.id === latest) + 1 : beside.children.length, 0, win);
      if (beside.layout === 'tabs') beside.activeTabId = id;
      return restructured(root, `${app} is docked.`);
    }
    if (!tiled) return stay(`${app} is floating, so it has no tiles to change.`);
    const node = findNodeById(root, tiled.id);
    if (node?.kind !== 'container') return stay('Nothing to change.');
    if (target === 'tabs') {
      if (findDesktop(node)) return stay('The Desktop can’t be a tab. Join two windows first.');
      node.layout = 'tabs';
      node.activeTabId = id;
      return done({ root }, `${node.children.length} windows share one space as tabs.`);
    }
    if (target.endsWith('tiles')) node.layout = 'tiles';
    node.orientation = axis(target) ?? node.orientation;
    nest(node);
    return done({ root }, node.orientation === 'h' ? 'These spaces sit side by side.' : 'These spaces sit one above the other.');
  }
}

const ARROWS = { left: '←', right: '→', up: '↑', down: '↓' };

/** Short enough for a key cap */
export function shortLabel(commands: string[]): string {
  const command = (commands[0] ?? '').split(/;|\||&&/)[0].trim();
  const words = command.split(/\s+/);
  const dir = words.find(isDirection);
  const last = words.at(-1) ?? '';
  const named: Record<string, string> = {
    focus: 'Focus',
    move: 'Move',
    swap: 'Swap',
    'join-with': 'Join',
    'goto-view': `View ${last}`,
    'save-view': `Save ${last}`,
    'zoom-reset': 'Show all',
    'zoom-in': last === '--window' ? 'Fill' : 'Zoom in',
    'zoom-out': 'Zoom out',
    'zoom-back': 'Back',
    'zoom-forward': 'Forward',
    'zoom-sibling': last === '--prev' ? 'Previous' : 'Next',
    'split-finder': 'Finder',
    desktop: 'Desktop',
    resize: last.startsWith('-') ? 'Smaller' : 'Larger',
    'balance-sizes': 'Balance',
    'flatten-workspace-tree': 'Flatten',
    layout: /floating|tiling/.test(command) ? 'Float' : /tabs/.test(command) ? 'Tabs' : 'Tiles',
    'float-all': 'Float all',
    'focus-back-and-forth': 'Last',
    'close-all-windows-but-current': 'Close all',
    'macos-native-fullscreen': 'Full',
    'macos-native-minimize': 'Minimize',
    'focus-monitor': 'Display',
    'move-node-to-monitor': 'To display',
    'reload-config': 'Reload',
    'exec-and-forget': 'Run',
    mode: last === 'main' ? 'Done' : `${last.charAt(0).toUpperCase()}${last.slice(1, 9)}`,
  };
  const label = named[words[0]] ?? words[0].charAt(0).toUpperCase() + words[0].slice(1, 9);
  return dir && /^(focus|move|swap|join-with)$/.test(words[0]) ? `${label} ${ARROWS[dir]}` : label;
}
