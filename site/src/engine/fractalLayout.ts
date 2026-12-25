export type Orientation = 'h' | 'v';
export type ContainerLayout = 'tiles' | 'tabs';
export type Side = 'left' | 'right' | 'top' | 'bottom';

export interface Rect {
  x: number;
  y: number;
  w: number;
  h: number;
}

export interface FloatPlacement {
  fx: number;
  fy: number;
  fw: number;
  fh: number;
}

export interface AppWindow {
  kind: 'window';
  id: string;
  app: string;
  title: string;
  accent: string;
  weight: number;
  placement?: FloatPlacement;
}

export interface DesktopNode {
  kind: 'desktop';
  id: 'desktop';
  weight: number;
  hidden: boolean;
  floats: AppWindow[];
}

export interface TileContainer {
  kind: 'container';
  id: string;
  orientation: Orientation;
  layout: ContainerLayout;
  weight: number;
  activeTabId?: string;
  children: LayoutNode[];
}

export type LayoutNode = AppWindow | DesktopNode | TileContainer;

export type DropZone =
  | { kind: 'screen'; side: Side }
  | { kind: 'window'; targetId: string; side: Side }
  | { kind: 'tab'; targetId: string }
  | { kind: 'desktop-edge'; side: Side }
  | { kind: 'desktop-float' };

export interface SeamRect {
  id: string;
  parentId: string;
  beforeId: string;
  afterId: string;
  orientation: Orientation;
  rect: Rect;
}

export interface ComputedWindow {
  window: AppWindow;
  rect: Rect;
  isFloat: boolean;
  isCollapsed: boolean;
  isParked: boolean;
  tabGroupId?: string;
  tabStripRect?: Rect;
  tabs?: { id: string; app: string; title: string; active: boolean; accent: string }[];
}

export interface ComputedLayout {
  desktopRect: Rect | null;
  windows: ComputedWindow[];
  seams: SeamRect[];
  nodeRects: Record<string, Rect>;
  cameraLabel: string;
}

export interface WorkbenchState {
  root: TileContainer;
  desktopHidden: boolean;
  cameraNodeId: string | null;
  cameraRect: Rect | null;
  focusedWindowId: string;
  history: { cameraNodeId: string | null; cameraRect: Rect | null }[];
  historyIndex: number;
  savedViews: Record<number, { cameraNodeId: string | null; cameraRect: Rect | null; focusedWindowId: string }>;
}

export const INNER_GAP = 10;
export const OUTER_GAP = 10;
export const TAB_STRIP_HEIGHT = 32;
export const COLLAPSE_BELOW = { w: 155, h: 108 };

/** Gaps and collapse limits in stage pixels. The config page passes its own; everything else uses the defaults */
export interface LayoutMetrics {
  innerH: number;
  innerV: number;
  outer: { left: number; right: number; top: number; bottom: number };
  collapse: { w: number; h: number };
}

export function createInitialWindows(): AppWindow[] {
  return [
    {
      kind: 'window',
      id: 'chrome',
      app: 'Arc',
      title: 'Setup guide',
      accent: '#d97757',
      weight: 1,
      placement: { fx: 0.04, fy: 0.10, fw: 0.43, fh: 0.42 },
    },
    {
      kind: 'window',
      id: 'ghostty',
      app: 'Ghostty',
      title: '~/code/aerofractal',
      accent: '#3d2e25',
      weight: 1,
      placement: { fx: 0.51, fy: 0.10, fw: 0.45, fh: 0.42 },
    },
    {
      kind: 'window',
      id: 'finder',
      app: 'Finder',
      title: 'Sources',
      accent: '#c06040',
      weight: 1,
      placement: { fx: 0.04, fy: 0.55, fw: 0.43, fh: 0.40 },
    },
    {
      kind: 'window',
      id: 'notes',
      app: 'Notes',
      title: 'Before 0.5',
      accent: '#d4a276',
      weight: 1,
      placement: { fx: 0.51, fy: 0.55, fw: 0.45, fh: 0.40 },
    },
  ];
}

export function createLaunchState(): WorkbenchState {
  const wins = createInitialWindows();
  const root: TileContainer = {
    kind: 'container',
    id: 'root',
    orientation: 'h',
    layout: 'tiles',
    weight: 1,
    children: [
      {
        kind: 'desktop',
        id: 'desktop',
        weight: 1,
        hidden: false,
        floats: wins,
      },
    ],
  };
  return {
    root,
    desktopHidden: false,
    cameraNodeId: null,
    cameraRect: null,
    focusedWindowId: 'chrome',
    history: [{ cameraNodeId: null, cameraRect: null }],
    historyIndex: 0,
    savedViews: {},
  };
}

export function cloneNode<T extends LayoutNode>(node: T): T {
  return structuredClone(node);
}

export function findNodeById(root: LayoutNode, id: string): LayoutNode | null {
  if (root.id === id) return root;
  if (root.kind === 'container') {
    for (const child of root.children) {
      const found = findNodeById(child, id);
      if (found) return found;
    }
  } else if (root.kind === 'desktop') {
    for (const f of root.floats) {
      if (f.id === id) return f;
    }
  }
  return null;
}

export function findParentOf(root: TileContainer, targetId: string): TileContainer | null {
  for (const child of root.children) {
    if (child.id === targetId) return root;
    if (child.kind === 'container') {
      const found = findParentOf(child, targetId);
      if (found) return found;
    }
  }
  return null;
}

export function findDesktop(root: TileContainer): DesktopNode | null {
  for (const child of root.children) {
    if (child.kind === 'desktop') return child;
    if (child.kind === 'container') {
      const found = findDesktop(child);
      if (found) return found;
    }
  }
  return null;
}

export function collectWindows(node: LayoutNode): AppWindow[] {
  if (node.kind === 'window') return [node];
  if (node.kind === 'desktop') return [...node.floats];
  return node.children.flatMap(collectWindows);
}

function removeWindowFromTree(root: TileContainer, windowId: string): AppWindow | null {
  for (let i = 0; i < root.children.length; i++) {
    const child = root.children[i];
    if (child.kind === 'window' && child.id === windowId) {
      root.children.splice(i, 1);
      return child;
    }
    if (child.kind === 'desktop') {
      const idx = child.floats.findIndex((f) => f.id === windowId);
      if (idx !== -1) {
        const [win] = child.floats.splice(idx, 1);
        return win;
      }
    }
    if (child.kind === 'container') {
      const found = removeWindowFromTree(child, windowId);
      if (found) return found;
    }
  }
  return null;
}

export function normalizeTree(root: TileContainer): void {
  const clean = (container: TileContainer, isRoot: boolean) => {
    for (let i = container.children.length - 1; i >= 0; i--) {
      const child = container.children[i];
      if (child.kind === 'container') {
        clean(child, false);
        if (child.children.length === 0) {
          container.children.splice(i, 1);
        } else if (child.children.length === 1) {
          const sole = child.children[0];
          sole.weight = child.weight;
          container.children.splice(i, 1, sole);
        } else if (child.layout === 'tabs') {
          if (!child.activeTabId || !child.children.some((c) => c.id === child.activeTabId)) {
            child.activeTabId = child.children[0].id;
          }
        }
      }
    }
    if (isRoot && container.children.length === 1 && container.children[0].kind === 'container') {
      const only = container.children[0];
      if (only.layout === 'tiles') {
        container.orientation = only.orientation;
        container.children = only.children;
      }
    }
  };
  clean(root, true);
}

let containerCounter = 10;
export function nextContainerId(): string {
  containerCounter += 1;
  return `split-${containerCounter}`;
}

export function planDrop(rootInput: TileContainer, windowId: string, zone: DropZone): TileContainer {
  const root = cloneNode(rootInput);
  const dragged = removeWindowFromTree(root, windowId);
  if (!dragged) return root;
  normalizeTree(root);

  if (zone.kind === 'desktop-float') {
    const desktop = findDesktop(root);
    if (desktop) {
      dragged.placement = dragged.placement ?? { fx: 0.12, fy: 0.12, fw: 0.56, fh: 0.58 };
      desktop.floats.push(dragged);
    } else {
      root.children.push(dragged);
    }
    normalizeTree(root);
    return root;
  }

  if (zone.kind === 'screen') {
    const sideOrientation: Orientation = zone.side === 'left' || zone.side === 'right' ? 'h' : 'v';
    const isStart = zone.side === 'left' || zone.side === 'top';
    if (root.children.length === 1) {
      root.orientation = sideOrientation;
    }
    if (root.orientation === sideOrientation) {
      const share = 1 / (root.children.length + 1);
      for (const child of root.children) child.weight = share;
      dragged.weight = share;
      if (isStart) root.children.unshift(dragged);
      else root.children.push(dragged);
    } else {
      const existing: TileContainer = {
        kind: 'container',
        id: nextContainerId(),
        orientation: root.orientation,
        layout: 'tiles',
        weight: 0.5,
        children: root.children,
      };
      dragged.weight = 0.5;
      root.orientation = sideOrientation;
      root.children = isStart ? [dragged, existing] : [existing, dragged];
    }
    normalizeTree(root);
    return root;
  }

  if (zone.kind === 'tab') {
    const targetParent = findParentOf(root, zone.targetId);
    if (!targetParent) return rootInput;
    if (targetParent.layout === 'tabs') {
      dragged.weight = 1;
      targetParent.children.push(dragged);
      targetParent.activeTabId = dragged.id;
    } else {
      const idx = targetParent.children.findIndex((c) => c.id === zone.targetId);
      if (idx === -1) return rootInput;
      const target = targetParent.children[idx];
      const group: TileContainer = {
        kind: 'container',
        id: nextContainerId(),
        orientation: 'h',
        layout: 'tabs',
        weight: target.weight,
        activeTabId: dragged.id,
        children: [{ ...target, weight: 1 }, { ...dragged, weight: 1 }],
      };
      targetParent.children.splice(idx, 1, group);
    }
    normalizeTree(root);
    return root;
  }

  const targetId = zone.kind === 'desktop-edge' ? 'desktop' : zone.targetId;
  let parent = findParentOf(root, targetId);
  if (!parent) return rootInput;
  let effectiveTargetId = targetId;
  // Splitting a window that lives inside a tab group splits the tab group itself
  // rather than nesting a tiling container inside a `tabs` container.
  if (parent.layout === 'tabs') {
    const grandParent = findParentOf(root, parent.id);
    if (!grandParent) return rootInput;
    effectiveTargetId = parent.id;
    parent = grandParent;
  }
  const idx = parent.children.findIndex((c) => c.id === effectiveTargetId);
  if (idx === -1) return rootInput;
  const target = parent.children[idx];

  const sideOrientation: Orientation = zone.side === 'left' || zone.side === 'right' ? 'h' : 'v';
  const isStart = zone.side === 'left' || zone.side === 'top';

  if (parent.layout === 'tiles' && parent.orientation === sideOrientation) {
    const half = target.weight / 2;
    target.weight = half;
    dragged.weight = half;
    parent.children.splice(isStart ? idx : idx + 1, 0, dragged);
  } else {
    const wrapped: TileContainer = {
      kind: 'container',
      id: nextContainerId(),
      orientation: sideOrientation,
      layout: 'tiles',
      weight: target.weight,
      children: isStart
        ? [{ ...dragged, weight: 0.5 }, { ...target, weight: 0.5 }]
        : [{ ...target, weight: 0.5 }, { ...dragged, weight: 0.5 }],
    };
    parent.children.splice(idx, 1, wrapped);
  }

  normalizeTree(root);
  return root;
}

export function resizeSeam(
  rootInput: TileContainer,
  parentId: string,
  beforeId: string,
  afterId: string,
  deltaFractionOfPair: number,
): TileContainer {
  const root = cloneNode(rootInput);
  const parent = findNodeById(root, parentId);
  if (!parent || parent.kind !== 'container') return root;
  const before = parent.children.find((c) => c.id === beforeId);
  const after = parent.children.find((c) => c.id === afterId);
  if (!before || !after) return root;

  const pairTotal = before.weight + after.weight;
  const minWeight = pairTotal * 0.16;
  const nextBefore = Math.min(Math.max(before.weight + pairTotal * deltaFractionOfPair, minWeight), pairTotal - minWeight);
  before.weight = nextBefore;
  after.weight = pairTotal - nextBefore;
  return root;
}

function layoutTreeRecursive(
  node: LayoutNode,
  rect: Rect,
  desktopHidden: boolean,
  nodeRects: Record<string, Rect>,
  seams: SeamRect[],
  gaps: { innerH: number; innerV: number },
): void {
  nodeRects[node.id] = rect;
  if (node.kind === 'window') return;

  if (node.kind === 'desktop') {
    if (desktopHidden) return;
    const pad = 8;
    const headerH = 26;
    const innerW = Math.max(48, rect.w - pad * 2);
    const innerH = Math.max(48, rect.h - headerH - pad);

    // When the Desktop tile is compressed (e.g. centered third on desktop or narrow mobile),
    // stack its floats cleanly without overlapping or overflowing the bottom border.
    if (rect.w < 500 && node.floats.length > 0) {
      const count = node.floats.length;
      const gap = count > 2 ? 4 : 8;
      const availableH = Math.max(20, rect.h - headerH - pad);
      const rawSlotH = (availableH - gap * Math.max(0, count - 1)) / count;
      const slotH = Math.max(16, rawSlotH);
      const slotW = Math.min(innerW, Math.max(Math.min(96, innerW), innerW * 0.94));
      const x = rect.x + (rect.w - slotW) / 2;
      const maxBottom = rect.y + rect.h - pad;
      node.floats.forEach((floatWin, idx) => {
        const y = Math.min(rect.y + headerH + idx * (slotH + gap), maxBottom - 16);
        const h = Math.max(16, Math.min(slotH, maxBottom - y));
        nodeRects[floatWin.id] = { x, y, w: slotW, h };
      });
      return;
    }

    for (const floatWin of node.floats) {
      const p = floatWin.placement ?? { fx: 0.1, fy: 0.1, fw: 0.5, fh: 0.5 };
      const w = Math.min(innerW, Math.max(Math.min(110, innerW), p.fw * rect.w));
      const h = Math.min(innerH, Math.max(Math.min(72, innerH), p.fh * rect.h));
      const rawX = rect.x + p.fx * rect.w;
      const rawY = rect.y + headerH + p.fy * innerH;
      const x = Math.min(Math.max(rawX, rect.x + pad), rect.x + rect.w - pad - w);
      const y = Math.min(Math.max(rawY, rect.y + headerH), rect.y + rect.h - pad - h);
      nodeRects[floatWin.id] = { x, y, w, h };
    }
    return;
  }

  if (node.layout === 'tabs') {
    const contentRect: Rect = {
      x: rect.x,
      y: rect.y + TAB_STRIP_HEIGHT,
      w: rect.w,
      h: Math.max(30, rect.h - TAB_STRIP_HEIGHT),
    };
    for (const child of node.children) {
      layoutTreeRecursive(child, contentRect, desktopHidden, nodeRects, seams, gaps);
    }
    return;
  }

  const visibleChildren = node.children.filter((c) => !(c.kind === 'desktop' && desktopHidden));
  if (visibleChildren.length === 0) return;

  const totalWeight = visibleChildren.reduce((sum, c) => sum + c.weight, 0) || 1;
  const gap = node.orientation === 'h' ? gaps.innerH : gaps.innerV;
  const totalGap = gap * Math.max(0, visibleChildren.length - 1);
  const available = (node.orientation === 'h' ? rect.w : rect.h) - totalGap;
  let cursor = node.orientation === 'h' ? rect.x : rect.y;

  const childRects: { child: LayoutNode; rect: Rect }[] = [];
  for (let i = 0; i < visibleChildren.length; i++) {
    const child = visibleChildren[i];
    const span = Math.max(24, (child.weight / totalWeight) * available);
    const childRect: Rect =
      node.orientation === 'h'
        ? { x: cursor, y: rect.y, w: span, h: rect.h }
        : { x: rect.x, y: cursor, w: rect.w, h: span };
    childRects.push({ child, rect: childRect });
    layoutTreeRecursive(child, childRect, desktopHidden, nodeRects, seams, gaps);
    cursor += span + gap;
  }

  for (let i = 0; i < childRects.length - 1; i++) {
    const a = childRects[i];
    const b = childRects[i + 1];
    seams.push({
      id: `${node.id}:${a.child.id}|${b.child.id}`,
      parentId: node.id,
      beforeId: a.child.id,
      afterId: b.child.id,
      orientation: node.orientation,
      rect:
        node.orientation === 'h'
          ? { x: a.rect.x + a.rect.w, y: rect.y, w: gap, h: rect.h }
          : { x: rect.x, y: a.rect.y + a.rect.h, w: rect.w, h: gap },
    });
  }
}

function mapRect(rect: Rect, from: Rect, to: Rect): Rect {
  const sx = from.w > 0 ? to.w / from.w : 1;
  const sy = from.h > 0 ? to.h / from.h : 1;
  return {
    x: to.x + (rect.x - from.x) * sx,
    y: to.y + (rect.y - from.y) * sy,
    w: rect.w * sx,
    h: rect.h * sy,
  };
}

export function computeLayout(state: WorkbenchState, viewport: Rect, metrics?: LayoutMetrics): ComputedLayout {
  const outer = metrics?.outer ?? { left: OUTER_GAP, right: OUTER_GAP, top: OUTER_GAP, bottom: OUTER_GAP };
  const innerViewport: Rect = {
    x: viewport.x + outer.left,
    y: viewport.y + outer.top,
    w: viewport.w - outer.left - outer.right,
    h: viewport.h - outer.top - outer.bottom,
  };

  // 1. Lay out full canvas at root (camera = nil)
  const canvasRects: Record<string, Rect> = {};
  const canvasSeams: SeamRect[] = [];
  layoutTreeRecursive(state.root, innerViewport, state.desktopHidden, canvasRects, canvasSeams, {
    innerH: metrics?.innerH ?? INNER_GAP,
    innerV: metrics?.innerV ?? INNER_GAP,
  });

  // 2. Determine active camera source rect on the canvas
  let cameraSource = innerViewport;
  let cameraLabel = 'Everything';
  const cameraNode = state.cameraNodeId ? findNodeById(state.root, state.cameraNodeId) : null;

  if (state.cameraRect) {
    cameraSource = {
      x: innerViewport.x + state.cameraRect.x * innerViewport.w,
      y: innerViewport.y + state.cameraRect.y * innerViewport.h,
      w: Math.max(10, state.cameraRect.w * innerViewport.w),
      h: Math.max(10, state.cameraRect.h * innerViewport.h),
    };
    cameraLabel = 'Custom Frame';
  } else if (cameraNode && canvasRects[cameraNode.id]) {
    cameraSource = canvasRects[cameraNode.id];
    if (cameraNode.kind === 'desktop') cameraLabel = 'Desktop';
    else if (cameraNode.kind === 'window') cameraLabel = cameraNode.app;
    else {
      const wins = collectWindows(cameraNode);
      cameraLabel = wins.length > 1 ? `${wins[0].app} + ${wins.length - 1}` : wins[0]?.app ?? 'Space';
    }
  }

  // 3. Transform every node rect through T_C (canvasSource -> innerViewport)
  const nodeRects: Record<string, Rect> = {};
  for (const [id, r] of Object.entries(canvasRects)) {
    nodeRects[id] = mapRect(r, cameraSource, innerViewport);
  }
  const seams: SeamRect[] = canvasSeams.map((s) => ({
    ...s,
    rect: mapRect(s.rect, cameraSource, innerViewport),
  }));

  const inCameraIds = new Set<string>();
  if (!cameraNode && !state.cameraRect) {
    for (const w of collectWindows(state.root)) inCameraIds.add(w.id);
  } else if (cameraNode) {
    for (const w of collectWindows(cameraNode)) inCameraIds.add(w.id);
  } else if (state.cameraRect) {
    for (const w of collectWindows(state.root)) {
      const r = nodeRects[w.id];
      if (!r) continue;
      const intersects =
        r.x + r.w > innerViewport.x + 2 &&
        r.x < innerViewport.x + innerViewport.w - 2 &&
        r.y + r.h > innerViewport.y + 2 &&
        r.y < innerViewport.y + innerViewport.h - 2;
      if (intersects) inCameraIds.add(w.id);
    }
  }

  // A phone-sized display would collapse every third, so the width limit shrinks with it
  const collapseWidth = metrics?.collapse.w ?? Math.min(COLLAPSE_BELOW.w, Math.max(84, viewport.w * 0.25));
  const collapseHeight = metrics?.collapse.h ?? COLLAPSE_BELOW.h;

  // Walk tree to build computed windows (with tab strips, collapse flags, parked state)
  const windows: ComputedWindow[] = [];
  const visit = (node: LayoutNode, tabGroup?: TileContainer) => {
    if (node.kind === 'desktop') {
      if (state.desktopHidden) {
        for (const f of node.floats) {
          windows.push({
            window: f,
            rect: nodeRects[f.id] ?? { x: -400, y: 0, w: 200, h: 150 },
            isFloat: true,
            isCollapsed: false,
            isParked: true,
          });
        }
        return;
      }
      for (const f of node.floats) {
        const rect = nodeRects[f.id] ?? innerViewport;
        windows.push({
          window: f,
          rect,
          isFloat: true,
          isCollapsed: false,
          isParked: !inCameraIds.has(f.id),
        });
      }
      return;
    }

    if (node.kind === 'container') {
      if (node.layout === 'tabs') {
        for (const child of node.children) visit(child, node);
      } else {
        for (const child of node.children) visit(child);
      }
      return;
    }

    const rect = nodeRects[node.id] ?? innerViewport;
    const isCameraRoot = cameraNode?.id === node.id || (tabGroup && cameraNode?.id === tabGroup.id);
    const isBehindTab = tabGroup != null && (tabGroup.activeTabId ?? tabGroup.children[0]?.id) !== node.id;
    const groupRect = tabGroup ? nodeRects[tabGroup.id] ?? rect : rect;
    const isCollapsed =
      !isCameraRoot &&
      inCameraIds.has(node.id) &&
      !isBehindTab &&
      (groupRect.w < collapseWidth || groupRect.h < collapseHeight);

    const tabs = tabGroup
      ? tabGroup.children
          .filter((c): c is AppWindow => c.kind === 'window')
          .map((t) => ({
            id: t.id,
            app: t.app,
            title: t.title,
            active: t.id === (tabGroup.activeTabId ?? tabGroup.children[0]?.id),
            accent: t.accent,
          }))
      : undefined;

    windows.push({
      window: node,
      rect: isCollapsed && tabGroup ? groupRect : rect,
      isFloat: false,
      isCollapsed,
      isParked: !inCameraIds.has(node.id) || isBehindTab,
      tabGroupId: tabGroup?.id,
      tabStripRect: tabGroup && !isCollapsed ? { x: groupRect.x, y: groupRect.y, w: groupRect.w, h: TAB_STRIP_HEIGHT } : undefined,
      tabs,
    });
  };

  visit(state.root);

  const desktopRect = state.desktopHidden ? null : nodeRects.desktop ?? null;
  return { desktopRect, windows, seams, nodeRects, cameraLabel };
}

export function createPresetState(preset: 'launch' | 'dock-left' | 'thirds' | 'nested-tabs' | 'zoomed'): WorkbenchState {
  const base = createLaunchState();
  if (preset === 'launch') return base;

  const afterLeft = planDrop(base.root, 'chrome', { kind: 'screen', side: 'left' });
  if (preset === 'dock-left') {
    return { ...base, root: afterLeft, focusedWindowId: 'chrome' };
  }

  const afterThirds = planDrop(afterLeft, 'finder', { kind: 'screen', side: 'right' });
  if (preset === 'thirds') {
    return { ...base, root: afterThirds, focusedWindowId: 'finder' };
  }

  const afterSplit = planDrop(afterThirds, 'ghostty', { kind: 'window', targetId: 'chrome', side: 'bottom' });
  const afterTab = planDrop(afterSplit, 'notes', { kind: 'tab', targetId: 'finder' });
  if (preset === 'nested-tabs') {
    return { ...base, root: afterTab, focusedWindowId: 'notes' };
  }

  // Zoomed onto the left column (Chrome / Ghostty)
  const leftColumn = afterTab.children.find((c) => c.kind === 'container');
  return {
    ...base,
    root: afterTab,
    cameraNodeId: leftColumn?.id ?? 'chrome',
    focusedWindowId: 'ghostty',
    history: [
      { cameraNodeId: null, cameraRect: null },
      { cameraNodeId: leftColumn?.id ?? 'chrome', cameraRect: null },
    ],
    historyIndex: 1,
  };
}

/**
 * Film-only nested state: starts from `nested-tabs` and adds two transient windows (`xcode`, `mail`)
 * inside Ghostty's cell so their on-screen size crosses COLLAPSE_BELOW (155×108) and collapses to icons,
 * then blooms back into full windows when the camera dives 2 levels deep.
 */
export function createFilmNestedStates(): {
  nested: WorkbenchState;
  dive1: WorkbenchState;
  dive2: WorkbenchState;
} {
  const base = createPresetState('nested-tabs');
  const withExtras = cloneNode(base.root);
  const desktop = findDesktop(withExtras);
  const xcode: AppWindow = {
    kind: 'window',
    id: 'xcode',
    app: 'Xcode',
    title: 'SeamPanel.swift',
    accent: '#5a7490',
    weight: 1,
  };
  const mail: AppWindow = {
    kind: 'window',
    id: 'mail',
    app: 'Mail',
    title: 'Inbox',
    accent: '#6e9a62',
    weight: 1,
  };
  if (desktop) {
    desktop.floats.push(xcode, mail);
  }
  const split1 = planDrop(withExtras, 'xcode', { kind: 'window', targetId: 'ghostty', side: 'right' });
  const split2 = planDrop(split1, 'mail', { kind: 'window', targetId: 'xcode', side: 'bottom' });

  const leftCol = split2.children.find((c): c is TileContainer => c.kind === 'container' && c.layout === 'tiles');
  const deepBranch = leftCol?.children.find((c): c is TileContainer => c.kind === 'container' && c.layout === 'tiles');

  const nested: WorkbenchState = {
    ...base,
    root: split2,
    cameraNodeId: null,
    cameraRect: null,
    focusedWindowId: 'xcode',
  };
  const dive1: WorkbenchState = {
    ...nested,
    cameraNodeId: leftCol?.id ?? 'ghostty',
    focusedWindowId: 'xcode',
  };
  const dive2: WorkbenchState = {
    ...nested,
    cameraNodeId: deepBranch?.id ?? 'xcode',
    focusedWindowId: 'xcode',
  };
  return { nested, dive1, dive2 };
}

export function tearOffTab(rootInput: TileContainer, windowId: string): TileContainer {
  return planDrop(rootInput, windowId, { kind: 'desktop-float' });
}

export interface FrameSelection {
  count: number;
  outline: Rect;
  cameraRect: Rect;
}

function rectIntersection(a: Rect, b: Rect): Rect | null {
  const x1 = Math.max(a.x, b.x);
  const y1 = Math.max(a.y, b.y);
  const x2 = Math.min(a.x + a.w, b.x + b.w);
  const y2 = Math.min(a.y + a.h, b.y + b.h);
  if (x2 <= x1 || y2 <= y1) return null;
  return { x: x1, y: y1, w: x2 - x1, h: y2 - y1 };
}

function rectUnion(a: Rect, b: Rect): Rect {
  const x1 = Math.min(a.x, b.x);
  const y1 = Math.min(a.y, b.y);
  const x2 = Math.max(a.x + a.w, b.x + b.w);
  const y2 = Math.max(a.y + a.h, b.y + b.h);
  return { x: x1, y: y1, w: x2 - x1, h: y2 - y1 };
}

function intersectionOverUnion(a: Rect, b: Rect): number {
  const inter = rectIntersection(a, b);
  if (!inter) return 0;
  const overlap = inter.w * inter.h;
  const union = a.w * a.h + b.w * b.h - overlap;
  return union > 0 ? overlap / union : 0;
}

/** Exact port of FrameSnap.select: selects spaces covered > 50% by dragRect and returns their snapped outline + root fraction cameraRect */
export function selectFrameSpaces(
  dragRect: Rect,
  state: WorkbenchState,
  viewport: Rect,
): FrameSelection | null {
  const innerViewport: Rect = {
    x: viewport.x + OUTER_GAP,
    y: viewport.y + OUTER_GAP,
    w: viewport.w - OUTER_GAP * 2,
    h: viewport.h - OUTER_GAP * 2,
  };
  const current = computeLayout(state, viewport);
  const rootLayout = computeLayout({ ...state, cameraNodeId: null, cameraRect: null }, viewport);

  const candidates: { id: string; screen: Rect; frac: Rect; hasWindow: boolean }[] = [];
  const seenRects: Rect[] = [];

  for (const w of current.windows) {
    if (w.isFloat || w.isParked) continue;
    const keyId = w.tabGroupId ?? w.window.id;
    const screen = current.nodeRects[keyId] ?? w.rect;
    const canvas = rootLayout.nodeRects[keyId];
    if (!canvas || screen.w <= 0 || screen.h <= 0) continue;
    if (seenRects.some((r) => Math.abs(r.x - screen.x) < 1 && Math.abs(r.y - screen.y) < 1 && Math.abs(r.w - screen.w) < 1)) {
      continue;
    }
    seenRects.push(screen);
    candidates.push({
      id: keyId,
      screen,
      frac: {
        x: (canvas.x - innerViewport.x) / innerViewport.w,
        y: (canvas.y - innerViewport.y) / innerViewport.h,
        w: canvas.w / innerViewport.w,
        h: canvas.h / innerViewport.h,
      },
      hasWindow: true,
    });
  }

  if (current.desktopRect && rootLayout.desktopRect) {
    const desktop = findDesktop(state.root);
    const hasFloats = Boolean(desktop && desktop.floats.length > 0);
    candidates.push({
      id: 'desktop',
      screen: current.desktopRect,
      frac: {
        x: (rootLayout.desktopRect.x - innerViewport.x) / innerViewport.w,
        y: (rootLayout.desktopRect.y - innerViewport.y) / innerViewport.h,
        w: rootLayout.desktopRect.w / innerViewport.w,
        h: rootLayout.desktopRect.h / innerViewport.h,
      },
      hasWindow: hasFloats,
    });
  }

  const selected = candidates.filter((c) => {
    const inter = rectIntersection(dragRect, c.screen);
    return inter !== null && inter.w * inter.h > (c.screen.w * c.screen.h) / 2;
  });

  if (selected.length === 0 || !selected.some((s) => s.hasWindow)) return null;
  let outline = selected[0].screen;
  let cameraRect = selected[0].frac;
  for (let i = 1; i < selected.length; i++) {
    outline = rectUnion(outline, selected[i].screen);
    cameraRect = rectUnion(cameraRect, selected[i].frac);
  }
  return { count: selected.length, outline, cameraRect };
}

/** Exact port of Workspace.bestFit(for:): picks the tree node with largest IoU against cameraRect */
export function bestFitCameraNode(
  cameraRect: Rect,
  state: WorkbenchState,
  viewport: Rect,
): string | null {
  const innerViewport: Rect = {
    x: viewport.x + OUTER_GAP,
    y: viewport.y + OUTER_GAP,
    w: viewport.w - OUTER_GAP * 2,
    h: viewport.h - OUTER_GAP * 2,
  };
  const rootLayout = computeLayout({ ...state, cameraNodeId: null, cameraRect: null }, viewport);
  let bestId: string | null = null;
  let bestScore = intersectionOverUnion(cameraRect, { x: 0, y: 0, w: 1, h: 1 });

  const visit = (node: LayoutNode) => {
    if (node.kind === 'desktop') {
      if (state.desktopHidden || node.floats.length === 0) return;
      const r = rootLayout.nodeRects[node.id];
      if (!r) return;
      const frac = {
        x: (r.x - innerViewport.x) / innerViewport.w,
        y: (r.y - innerViewport.y) / innerViewport.h,
        w: r.w / innerViewport.w,
        h: r.h / innerViewport.h,
      };
      const score = intersectionOverUnion(cameraRect, frac);
      if (score >= bestScore) {
        bestScore = score;
        bestId = node.id;
      }
      return;
    }

    const r = rootLayout.nodeRects[node.id];
    if (r && node.id !== 'root') {
      const frac = {
        x: (r.x - innerViewport.x) / innerViewport.w,
        y: (r.y - innerViewport.y) / innerViewport.h,
        w: r.w / innerViewport.w,
        h: r.h / innerViewport.h,
      };
      const score = intersectionOverUnion(cameraRect, frac);
      if (score >= bestScore) {
        bestScore = score;
        bestId = node.id;
      }
    }
    if (node.kind === 'container') {
      if (node.layout === 'tabs') return;
      for (const child of node.children) visit(child);
    }
  };

  visit(state.root);
  return bestId;
}

export function formatTreeAscii(state: WorkbenchState, computed: ComputedLayout): string {
  const byId = new Map(computed.windows.map((w) => [w.window.id, w]));
  const lines: string[] = ['workspace display-1'];

  const renderNode = (node: LayoutNode, prefix: string, isLast: boolean) => {
    const branch = isLast ? '└ ' : '├ ';
    const childPrefix = prefix + (isLast ? '  ' : '│ ');
    const isCamera = state.cameraNodeId === node.id || (node.id === 'root' && !state.cameraNodeId && !state.cameraRect);
    const camTag = isCamera ? ' [camera]' : '';

    if (node.kind === 'window') {
      const info = byId.get(node.id);
      const flags: string[] = [];
      if (state.focusedWindowId === node.id) flags.push('*');
      if (info?.isCollapsed) flags.push('collapsed');
      if (info?.isParked) flags.push('parked');
      const suffix = flags.length > 0 ? ` (${flags.join(', ')})` : '';
      lines.push(`${prefix}${branch}${node.app} · ${node.title}${camTag}${suffix}`);
      return;
    }

    if (node.kind === 'desktop') {
      const stateTag = state.desktopHidden ? ' [hidden]' : '';
      lines.push(`${prefix}${branch}desktop${stateTag}${camTag}`);
      node.floats.forEach((f, idx) => renderNode(f, childPrefix, idx === node.floats.length - 1));
      return;
    }

    const kindLabel = node.layout === 'tabs' ? 'tabs' : `${node.orientation}_tiles`;
    lines.push(`${prefix}${branch}${kindLabel}${camTag}`);
    node.children.forEach((child, idx) => renderNode(child, childPrefix, idx === node.children.length - 1));
  };

  renderNode(state.root, '', true);
  return lines.join('\n');
}
