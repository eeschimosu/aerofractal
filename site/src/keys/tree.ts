import {
  collectWindows,
  normalizeTree,
  type AppWindow,
  type LayoutNode,
  type Orientation,
  type TileContainer,
} from '../engine/fractalLayout';

export type Direction = 'left' | 'right' | 'up' | 'down';
export const isDirection = (w: string): w is Direction => w === 'left' || w === 'right' || w === 'up' || w === 'down';
export const axisOf = (dir: Direction): Orientation => (dir === 'left' || dir === 'right' ? 'h' : 'v');
export const stepOf = (dir: Direction) => (dir === 'right' || dir === 'down' ? 1 : -1);
export const opposite = (o: Orientation): Orientation => (o === 'h' ? 'v' : 'h');

/** Root first, the node itself last. Empty when the node isn't in the tree */
export function pathTo(node: LayoutNode, id: string): LayoutNode[] {
  if (node.id === id) return [node];
  const children = node.kind === 'container' ? node.children : node.kind === 'desktop' ? node.floats : [];
  for (const child of children) {
    const path = pathTo(child, id);
    if (path.length) return [node, ...path];
  }
  return [];
}

/** Nested containers alternate direction, as with enable-normalization-opposite-orientation-for-nested-containers */
export function nest(container: TileContainer) {
  for (const child of container.children) {
    if (child.kind !== 'container') continue;
    if (child.orientation === container.orientation) child.orientation = opposite(container.orientation);
    nest(child);
  }
}

export function tidy(root: TileContainer): TileContainer {
  normalizeTree(root);
  nest(root);
  return root;
}

/** WEIGHT_AUTO: a window that joins a container gets an average share */
export function averageWeight(c: TileContainer): number {
  return c.children.reduce((sum, n) => sum + n.weight, 0) / (c.children.length || 1) || 1;
}

export function dockedWindows(node: LayoutNode): AppWindow[] {
  if (node.kind === 'window') return [node];
  return node.kind === 'desktop' ? [] : node.children.flatMap(dockedWindows);
}

/** The most recently focused window inside `node` */
export function latestIn(node: LayoutNode, recent: string[]): string | null {
  const windows = collectWindows(node);
  return recent.find((id) => windows.some((w) => w.id === id)) ?? windows[0]?.id ?? null;
}

export function detach(root: TileContainer, id: string): LayoutNode | null {
  const parent = pathTo(root, id).at(-2);
  if (!parent || parent.kind === 'window') return null;
  const list: LayoutNode[] = parent.kind === 'container' ? parent.children : parent.floats;
  return list.splice(list.findIndex((n) => n.id === id), 1)[0];
}

/** The window a direction lands on inside `node`: the near edge along the axis, the most recent one across it */
export function entryWindow(node: LayoutNode, dir: Direction, recent: string[]): string | null {
  if (node.kind === 'window') return node.id;
  const latest = latestIn(node, recent);
  if (node.kind === 'desktop' || !latest) return latest;
  const next =
    node.orientation === axisOf(dir) ? node.children.at(stepOf(dir) > 0 ? 0 : -1) : node.children.find((c) => pathTo(c, latest).length);
  return next ? entryWindow(next, dir, recent) : null;
}

/** The closest container that has something beside the window in this direction */
export function neighbour(root: TileContainer, id: string, dir: Direction): { parent: TileContainer; index: number } | null {
  const path = pathTo(root, id);
  for (let i = path.length - 1; i > 0; i--) {
    const parent = path[i - 1];
    if (parent.kind !== 'container' || parent.orientation !== axisOf(dir)) continue;
    const index = parent.children.indexOf(path[i] as TileContainer) + stepOf(dir);
    if (index >= 0 && index < parent.children.length) return { parent, index };
  }
  return null;
}

/** MoveCommand: past a sibling, into a neighbouring group, out of its own group, or to the edge of the display */
export function moveInTree(root: TileContainer, id: string, dir: Direction, recent: string[], newId: () => string): { root: TileContainer; how: string } | null {
  const path = pathTo(root, id);
  const holder = path.at(-2);
  if (holder?.kind !== 'container') return null;
  const index = holder.children.findIndex((c) => c.id === id);
  const beside = holder.orientation === axisOf(dir) ? holder.children[index + stepOf(dir)] : undefined;
  if (beside) {
    const [win] = holder.children.splice(index, 1);
    if (beside.kind !== 'container') {
      holder.children.splice(index + stepOf(dir), 0, win);
      return { root, how: `moved ${dir}` };
    }
    let above: TileContainer = holder;
    let into: LayoutNode = beside;
    while (into.kind === 'container' && into.orientation !== axisOf(dir)) {
      const latest = latestIn(into, recent);
      above = into;
      into = above.children.find((c) => latest && pathTo(c, latest).length) ?? above.children[0];
    }
    const target = into.kind === 'container' ? into : above;
    win.weight = averageWeight(target);
    target.children.splice(into.kind === 'container' ? 0 : target.children.indexOf(into) + 1, 0, win);
    if (target.layout === 'tabs') target.activeTabId = id;
    return { root, how: `moved ${dir}, into the next group` };
  }
  for (let i = path.length - 2; i > 0; i--) {
    const outer = path[i - 1];
    if (outer.kind !== 'container' || outer.orientation !== axisOf(dir)) continue;
    const at = outer.children.indexOf(path[i] as TileContainer) + (stepOf(dir) > 0 ? 1 : 0);
    const win = detach(root, id);
    if (!win) return null;
    win.weight = averageWeight(outer);
    outer.children.splice(at, 0, win);
    return { root, how: `moved ${dir}, out of its group` };
  }
  const win = detach(root, id);
  if (!win) return null;
  win.weight = 1;
  const inner: TileContainer = { ...root, id: newId(), weight: 1 };
  const children = stepOf(dir) > 0 ? [inner, win] : [win, inner];
  const edge = { left: 'left side', right: 'right side', up: 'top', down: 'bottom' }[dir];
  return { root: { ...root, orientation: axisOf(dir), layout: 'tiles', children }, how: `takes the whole ${edge}` };
}

/** ArrangeCommand: floats left of the Desktop's centre become columns on its left, the rest on its right, three a side at most */
export function arrangeFloats(root: TileContainer, x: (id: string) => number, y: (id: string) => number, newId: () => string): boolean {
  const holder = pathTo(root, 'desktop').at(-2);
  const desktop = pathTo(root, 'desktop').at(-1);
  if (desktop?.kind !== 'desktop' || holder?.kind !== 'container' || !desktop.floats.length) return false;
  const floats = [...desktop.floats].sort((a, b) => x(a.id) - x(b.id));
  const columns = (windows: AppWindow[]): LayoutNode[] => {
    const count = Math.min(windows.length, 3);
    return Array.from({ length: count }, (_, i) => {
      const column = windows.slice(Math.floor((i * windows.length) / count), Math.floor(((i + 1) * windows.length) / count));
      if (column.length === 1) return column[0];
      const children = column.sort((a, b) => y(a.id) - y(b.id)).map((w) => ({ ...w, weight: 1 }));
      return { kind: 'container', id: newId(), orientation: 'v', layout: 'tiles', weight: 1, children };
    });
  };
  const middle = x('desktop');
  const left = columns(floats.filter((w) => x(w.id) < middle));
  const right = columns(floats.filter((w) => x(w.id) >= middle));
  desktop.floats = [];
  if (holder.children.length === 1) holder.orientation = 'h';
  const share = desktop.weight / (left.length + right.length + 1);
  const row = [...left, desktop, ...right];
  for (const node of row) node.weight = share;
  const at = holder.children.indexOf(desktop);
  if (holder.orientation === 'h') holder.children.splice(at, 1, ...row);
  else holder.children.splice(at, 1, { kind: 'container', id: newId(), orientation: 'h', layout: 'tiles', weight: share * row.length, children: row });
  return true;
}
