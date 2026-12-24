import React, { useCallback, useEffect, useMemo, useRef, useState } from 'react';
import {
  bestFitCameraNode,
  computeLayout,
  createLaunchState,
  createPresetState,
  findNodeById,
  formatTreeAscii,
  planDrop,
  resizeSeam,
  selectFrameSpaces,
  tearOffTab,
  type ComputedWindow,
  type DropZone,
  type FrameSelection,
  type Rect,
  type SeamRect,
  type Side,
  type TileContainer,
  type WorkbenchState,
} from '../engine/fractalLayout';
import { prefersReducedMotion } from '../engine/scrollEngine';
import { AppContent, AppIcon } from './AppWindow';
import Wallpaper from './Wallpaper';

interface WebMcpToolDefinition {
  name: string;
  description: string;
  inputSchema: Record<string, unknown>;
  execute: (args: Record<string, unknown>) => Promise<unknown> | unknown;
}

interface NavigatorModelContext {
  registerTool?: (tool: WebMcpToolDefinition) => unknown;
  unregisterTool?: (name: string) => void;
}

type PresetId = 'launch' | 'dock-left' | 'thirds' | 'nested-tabs' | 'zoomed';

const PRESETS: { id: PresetId; label: string; hint: string }[] = [
  { id: 'launch', label: 'Launch', hint: 'Nothing has moved. Drag a title bar to an edge.' },
  { id: 'dock-left', label: 'Dock left', hint: 'Arc is docked. The other windows still float.' },
  { id: 'thirds', label: 'Desktop between', hint: 'Arc and Finder are docked. Drag a title bar or a gap.' },
  { id: 'nested-tabs', label: 'Split and tab', hint: 'Ghostty took half of Arc. Notes is a tab on Finder.' },
  { id: 'zoomed', label: 'Zoom in', hint: 'The camera is on the left column. Step out to go back.' },
];

const TAB_HOLD_MS = 400;
const DRAG_THRESHOLD_PX = 4;

function nodeLabel(root: TileContainer, nodeId: string, windows: ComputedWindow[]): string {
  if (nodeId === 'desktop') return 'Desktop';
  const direct = windows.find((w) => w.window.id === nodeId);
  if (direct) return direct.window.app;
  const node = findNodeById(root, nodeId);
  if (!node) return 'pane';
  if (node.kind === 'desktop') return 'Desktop';
  if (node.kind === 'window') return node.app;
  const names: string[] = [];
  const collect = (n: TileContainer['children'][number]) => {
    if (n.kind === 'window') names.push(n.app);
    else if (n.kind === 'desktop') names.push('Desktop');
    else n.children.forEach(collect);
  };
  collect(node);
  return names.length > 0 ? names.slice(0, 2).join(' + ') : 'group';
}

function resolveDropZone(
  point: { x: number; y: number },
  viewport: Rect,
  draggedId: string,
  layout: ReturnType<typeof computeLayout>,
): DropZone | null {
  const edgeMargin = Math.max(24, Math.min(36, viewport.w * 0.045));
  if (point.x <= edgeMargin) return { kind: 'screen', side: 'left' };
  if (point.x >= viewport.w - edgeMargin) return { kind: 'screen', side: 'right' };
  if (point.y >= viewport.h - edgeMargin) return { kind: 'screen', side: 'bottom' };

  for (const w of layout.windows) {
    if (w.isFloat || w.isParked || w.window.id === draggedId) continue;
    const r = w.rect;
    if (point.x >= r.x && point.x <= r.x + r.w && point.y >= r.y && point.y <= r.y + r.h) {
      const rx = (point.x - r.x) / r.w;
      const ry = (point.y - r.y) / r.h;
      const band = 0.24;
      if (rx < band) return { kind: 'window', targetId: w.window.id, side: 'left' };
      if (rx > 1 - band) return { kind: 'window', targetId: w.window.id, side: 'right' };
      if (ry < band) return { kind: 'window', targetId: w.window.id, side: 'top' };
      if (ry > 1 - band) return { kind: 'window', targetId: w.window.id, side: 'bottom' };
      return { kind: 'tab', targetId: w.window.id };
    }
  }

  if (layout.desktopRect) {
    const d = layout.desktopRect;
    if (point.x >= d.x && point.x <= d.x + d.w && point.y >= d.y && point.y <= d.y + d.h) {
      const rx = (point.x - d.x) / d.w;
      const ry = (point.y - d.y) / d.h;
      const band = 0.16;
      if (rx < band) return { kind: 'desktop-edge', side: 'left' };
      if (rx > 1 - band) return { kind: 'desktop-edge', side: 'right' };
      if (ry > 1 - band) return { kind: 'desktop-edge', side: 'bottom' };
      return { kind: 'desktop-float' };
    }
  }

  return { kind: 'desktop-float' };
}

function rectsEqual(a: Rect | null, b: Rect | null): boolean {
  if (a === b) return true;
  if (!a || !b) return false;
  return (
    Math.abs(a.x - b.x) < 1e-4 &&
    Math.abs(a.y - b.y) < 1e-4 &&
    Math.abs(a.w - b.w) < 1e-4 &&
    Math.abs(a.h - b.h) < 1e-4
  );
}

function zoneDescription(zone: DropZone | null): string {
  if (!zone) return '';
  if (zone.kind === 'screen') return `Dock ${zone.side}`;
  if (zone.kind === 'window') return `Split ${zone.side}`;
  if (zone.kind === 'tab') return 'Add as a tab';
  if (zone.kind === 'desktop-edge') return `Dock ${zone.side} of the Desktop`;
  return 'Float on Desktop';
}

function ToolIcon({ d, fill }: { d: string; fill?: string }) {
  return (
    <svg viewBox="0 0 16 16" fill="none" stroke="currentColor" strokeWidth={1.5} strokeLinecap="round" strokeLinejoin="round" aria-hidden="true">
      {fill && <path d={fill} fill="currentColor" stroke="none" opacity={0.35} />}
      <path d={d} />
    </svg>
  );
}

// Option turns letters into symbols on a Mac (⌥D types ∂), so chords with it are read by physical key
const OPTION_KEYS: Record<string, string> = { KeyR: 'r', KeyD: 'd', KeyF: 'f', KeyT: 't', BracketLeft: '[', BracketRight: ']' };

export default function FractalWorkbench() {
  const stageRef = useRef<HTMLDivElement | null>(null);
  const pinchTimerRef = useRef<number | null>(null);
  const keyFlashTimerRef = useRef<number | null>(null);
  const pointerNormRef = useRef<{ x: number; y: number }>({ x: 0.5, y: 0.5 });

  const [stageSize, setStageSize] = useState<{ w: number; h: number }>({ w: 960, h: 540 });
  const [activePreset, setActivePreset] = useState<PresetId | null>('launch');
  const [state, setState] = useState<WorkbenchState>(() => createPresetState('launch'));
  const [showTree, setShowTree] = useState<boolean>(false);
  const [frameModeArmed, setFrameModeArmed] = useState<boolean>(false);
  const [pinchZoom, setPinchZoom] = useState<number | null>(null);
  const [activeKey, setActiveKey] = useState<string | null>(null);
  const [statusNote, setStatusNote] = useState<string>(PRESETS[0].hint);

  const [dragState, setDragState] = useState<{
    windowId: string;
    pointer: { x: number; y: number };
    zone: DropZone | null;
  } | null>(null);

  const [seamDrag, setSeamDrag] = useState<{
    seam: SeamRect;
    startPointer: number;
    startRoot: TileContainer;
  } | null>(null);

  const [frameDrag, setFrameDrag] = useState<{
    origin: { x: number; y: number };
    current: { x: number; y: number };
    selection: FrameSelection | null;
  } | null>(null);

  const flashKey = useCallback((k: string) => {
    setActiveKey(k);
    if (keyFlashTimerRef.current !== null) window.clearTimeout(keyFlashTimerRef.current);
    keyFlashTimerRef.current = window.setTimeout(() => {
      keyFlashTimerRef.current = null;
      setActiveKey(null);
    }, 360);
  }, []);

  useEffect(() => {
    const el = stageRef.current;
    if (!el) return;
    const update = () => {
      if (el.clientWidth > 0 && el.clientHeight > 0) {
        setStageSize({ w: el.clientWidth, h: el.clientHeight });
      }
    };
    update();
    const ro = new ResizeObserver(update);
    ro.observe(el);
    return () => ro.disconnect();
  }, []);

  const viewport: Rect = useMemo(() => ({ x: 0, y: 0, w: stageSize.w, h: stageSize.h }), [stageSize]);
  const baseLayout = useMemo(() => computeLayout(state, viewport), [state, viewport]);

  const previewState = useMemo(() => {
    if (dragState?.zone) {
      return {
        ...state,
        root: planDrop(state.root, dragState.windowId, dragState.zone),
        cameraNodeId: null,
        cameraRect: null,
      };
    }
    if (pinchZoom !== null) {
      const side = Math.min(Math.max(1 / pinchZoom, 0.28), 1.35);
      const ax = Math.min(Math.max(pointerNormRef.current.x, 0.15), 0.85);
      const ay = Math.min(Math.max(pointerNormRef.current.y, 0.15), 0.85);
      const x = Math.min(Math.max(ax - side * ax, -0.15), 1 - side + 0.15);
      const y = Math.min(Math.max(ay - side * ay, -0.15), 1 - side + 0.15);
      return {
        ...state,
        cameraNodeId: null,
        cameraRect: { x, y, w: side, h: side },
      };
    }
    return state;
  }, [state, dragState, pinchZoom]);

  const activeLayout = useMemo(() => computeLayout(previewState, viewport), [previewState, viewport]);

  const previewTargetRect = useMemo(() => {
    if (!dragState?.zone) return null;
    const match = activeLayout.windows.find((w) => w.window.id === dragState.windowId);
    return match?.rect ?? null;
  }, [activeLayout, dragState]);

  const pushCamera = useCallback(
    (nextNodeId: string | null, nextRect: Rect | null, note: string) => {
      setActivePreset(null);
      setStatusNote(note);
      setState((prev) => {
        if (prev.cameraNodeId === nextNodeId && rectsEqual(prev.cameraRect, nextRect)) return prev;
        const trimmed = prev.history.slice(0, prev.historyIndex + 1);
        trimmed.push({ cameraNodeId: nextNodeId, cameraRect: nextRect });
        return {
          ...prev,
          cameraNodeId: nextNodeId,
          cameraRect: nextRect,
          history: trimmed,
          historyIndex: trimmed.length - 1,
        };
      });
    },
    [],
  );

  useEffect(() => {
    return () => {
      if (pinchTimerRef.current !== null) window.clearTimeout(pinchTimerRef.current);
      if (keyFlashTimerRef.current !== null) window.clearTimeout(keyFlashTimerRef.current);
    };
  }, []);

  const selectPreset = useCallback((id: PresetId) => {
    setActivePreset(id);
    setFrameModeArmed(false);
    setPinchZoom(null);
    setState(createPresetState(id));
    const found = PRESETS.find((p) => p.id === id);
    if (found) setStatusNote(found.hint);
  }, []);

  const introTimersRef = useRef<number[]>([]);
  const cancelIntro = useCallback(() => {
    introTimersRef.current.forEach((t) => window.clearTimeout(t));
    introTimersRef.current = [];
  }, []);

  // The opening acts out the headline: four windows float, then two of them dock. Any input stops it
  useEffect(() => {
    if (prefersReducedMotion()) {
      selectPreset('thirds');
      return;
    }
    introTimersRef.current = [
      window.setTimeout(() => selectPreset('dock-left'), 1100),
      window.setTimeout(() => selectPreset('thirds'), 2100),
    ];
    return cancelIntro;
  }, [selectPreset, cancelIntro]);

  const handleZoomOut = useCallback(() => {
    if (!state.cameraNodeId && !state.cameraRect) {
      setStatusNote('Already showing everything.');
      return;
    }
    if (state.cameraRect) {
      pushCamera(null, null, 'Showing everything.');
      return;
    }
    const findParentId = (node: TileContainer, target: string): string | null => {
      for (const child of node.children) {
        if (child.id === target) return node.id === 'root' ? null : node.id;
        if (child.kind === 'desktop' && child.floats.some((f) => f.id === target)) {
          return child.id;
        }
        if (child.kind === 'container') {
          const inner = findParentId(child, target);
          if (inner !== null || child.children.some((c) => c.id === target)) return inner;
        }
      }
      return null;
    };
    const parentId = findParentId(state.root, state.cameraNodeId!);
    pushCamera(parentId, null, parentId ? 'Stepped out one level.' : 'Showing everything.');
  }, [state, pushCamera]);

  const handleHistoryStep = useCallback((dir: -1 | 1) => {
    setActivePreset(null);
    setState((prev) => {
      const nextIdx = prev.historyIndex + dir;
      if (nextIdx < 0 || nextIdx >= prev.history.length) return prev;
      const entry = prev.history[nextIdx];
      setStatusNote(dir < 0 ? 'Went back one view.' : 'Went forward one view.');
      return {
        ...prev,
        cameraNodeId: entry.cameraNodeId,
        cameraRect: entry.cameraRect,
        historyIndex: nextIdx,
      };
    });
  }, []);

  const handleToggleDesktop = useCallback(() => {
    setActivePreset(null);
    setState((prev) => {
      const hasDocked = prev.root.children.some((c) => c.kind !== 'desktop');
      if (!prev.desktopHidden && !hasDocked) {
        setStatusNote('Dock a window first. Then you can hide the Desktop.');
        return prev;
      }
      const nextHidden = !prev.desktopHidden;
      setStatusNote(nextHidden ? 'Desktop hidden. The docked windows share its space.' : 'Desktop is back in its place.');
      return {
        ...prev,
        desktopHidden: nextHidden,
        cameraNodeId: nextHidden && prev.cameraNodeId === 'desktop' ? null : prev.cameraNodeId,
      };
    });
  }, []);

  const handleArrange = useCallback(() => {
    setActivePreset(null);
    setState((prev) => {
      let nextRoot = prev.root;
      const desktop = findNodeById(nextRoot, 'desktop');
      if (desktop && desktop.kind === 'desktop') {
        const sides: Side[] = ['left', 'right', 'left', 'right'];
        desktop.floats.forEach((f, idx) => {
          nextRoot = planDrop(nextRoot, f.id, { kind: 'screen', side: sides[idx % sides.length] });
        });
      }
      setStatusNote('Every floating window is docked beside the Desktop.');
      return { ...prev, root: nextRoot, cameraNodeId: null, cameraRect: null };
    });
  }, []);

  const handleFloatAll = useCallback(() => {
    setActivePreset('launch');
    setState(createLaunchState());
    setStatusNote('Every window floats on the Desktop again.');
  }, []);

  const handleGreenButton = useCallback((win: ComputedWindow) => {
    setActivePreset(null);
    setState((prev) => {
      const zone: DropZone = win.isFloat ? { kind: 'screen', side: 'left' } : { kind: 'desktop-float' };
      const nextRoot = planDrop(prev.root, win.window.id, zone);
      setStatusNote(win.isFloat ? `${win.window.app} is docked.` : `${win.window.app} floats on the Desktop.`);
      return { ...prev, root: nextRoot, cameraNodeId: null, cameraRect: null };
    });
  }, []);

  const handleSelectTab = useCallback((groupId: string, tabId: string) => {
    setState((prev) => {
      const nextRoot = structuredClone(prev.root);
      const group = findNodeById(nextRoot, groupId);
      if (group && group.kind === 'container' && group.layout === 'tabs') {
        group.activeTabId = tabId;
      }
      return { ...prev, root: nextRoot, focusedWindowId: tabId };
    });
  }, []);

  const handleTearOffTab = useCallback((tabId: string, appName: string) => {
    setActivePreset(null);
    setState((prev) => ({
      ...prev,
      root: tearOffTab(prev.root, tabId),
      focusedWindowId: tabId,
    }));
    setStatusNote(`${appName} is its own window again.`);
  }, []);

  const handleQuickAction = useCallback(
    (action: 'left' | 'right' | 'float' | 'frame') => {
      const target = activeLayout.windows.find((w) => w.window.id === state.focusedWindowId);
      if (!target) return;
      if (action === 'frame') {
        pushCamera(
          state.cameraNodeId === target.window.id ? null : target.window.id,
          null,
          state.cameraNodeId === target.window.id ? 'Showing everything.' : `Zoomed in to ${target.window.app}.`,
        );
        return;
      }
      const zone: DropZone =
        action === 'float' ? { kind: 'desktop-float' } : { kind: 'screen', side: action };
      setActivePreset(null);
      setState((prev) => ({
        ...prev,
        root: planDrop(prev.root, target.window.id, zone),
        cameraNodeId: null,
        cameraRect: null,
      }));
      setStatusNote(`${target.window.app}: ${zoneDescription(zone).toLowerCase()}.`);
    },
    [activeLayout.windows, state.focusedWindowId, state.cameraNodeId, pushCamera],
  );

  const settlePinchZoom = useCallback(
    (zoomValue: number) => {
      const side = Math.min(Math.max(1 / zoomValue, 0.28), 1.35);
      const ax = Math.min(Math.max(pointerNormRef.current.x, 0.15), 0.85);
      const ay = Math.min(Math.max(pointerNormRef.current.y, 0.15), 0.85);
      const camRect = {
        x: Math.min(Math.max(ax - side * ax, 0), Math.max(0, 1 - side)),
        y: Math.min(Math.max(ay - side * ay, 0), Math.max(0, 1 - side)),
        w: Math.min(side, 1),
        h: Math.min(side, 1),
      };
      const bestNode = bestFitCameraNode(camRect, state, viewport);
      setPinchZoom(null);
      pushCamera(
        bestNode,
        null,
        bestNode ? 'Settled on the closest space.' : 'Showing everything.',
      );
    },
    [state, viewport, pushCamera],
  );

  const treeAscii = useMemo(() => formatTreeAscii(state, activeLayout), [state, activeLayout]);

  const liveSnapshotRef = useRef({
    state,
    activeLayout,
    treeAscii,
    selectPreset,
    pushCamera,
    handleZoomOut,
    handleHistoryStep,
    handleToggleDesktop,
    handleArrange,
    handleFloatAll,
  });

  useEffect(() => {
    liveSnapshotRef.current = {
      state,
      activeLayout,
      treeAscii,
      selectPreset,
      pushCamera,
      handleZoomOut,
      handleHistoryStep,
      handleToggleDesktop,
      handleArrange,
      handleFloatAll,
    };
  });

  // WebMCP: safely register interactive workbench tools when navigator.modelContext is available
  useEffect(() => {
    const nav = typeof navigator !== 'undefined' ? (navigator as Navigator & { modelContext?: NavigatorModelContext }) : undefined;
    const mc = nav?.modelContext;
    if (!mc || typeof mc.registerTool !== 'function') return;

    const toolNames = [
      'aerofractal_set_preset',
      'aerofractal_apply_drop',
      'aerofractal_camera_action',
      'aerofractal_inspect_tree',
    ];
    const disposers: Array<() => void> = [];

    const register = (tool: WebMcpToolDefinition) => {
      try {
        const res = mc.registerTool?.({
          ...tool,
          execute: (args) => {
            cancelIntro();
            return tool.execute(args);
          },
        });
        if (typeof res === 'function') {
          disposers.push(res as () => void);
        }
      } catch {
        // Ignore browser-specific WebMCP registration errors gracefully
      }
    };

    register({
      name: 'aerofractal_set_preset',
      description: 'Switch the interactive aerofractal spatial desktop workbench to one of the choreography presets.',
      inputSchema: {
        type: 'object',
        required: ['preset'],
        properties: {
          preset: { type: 'string', enum: ['launch', 'dock-left', 'thirds', 'nested-tabs', 'zoomed'] },
        },
      },
      execute: (args) => {
        const preset = typeof args?.preset === 'string' ? args.preset : 'thirds';
        const valid: PresetId[] = ['launch', 'dock-left', 'thirds', 'nested-tabs', 'zoomed'];
        if (!valid.includes(preset as PresetId)) {
          return { ok: false, error: `Unknown preset: ${preset}` };
        }
        liveSnapshotRef.current.selectPreset(preset as PresetId);
        return { ok: true, preset };
      },
    });

    register({
      name: 'aerofractal_apply_drop',
      description: 'Dock, split, tab, or float a window inside the live aerofractal workbench.',
      inputSchema: {
        type: 'object',
        required: ['windowId', 'kind'],
        properties: {
          windowId: { type: 'string', enum: ['chrome', 'ghostty', 'finder', 'notes'] },
          kind: { type: 'string', enum: ['screen', 'window', 'tab', 'desktop-edge', 'desktop-float'] },
          side: { type: 'string', enum: ['left', 'right', 'top', 'bottom'] },
          targetId: { type: 'string', enum: ['chrome', 'ghostty', 'finder', 'notes'] },
        },
      },
      execute: (args) => {
        const windowId = typeof args?.windowId === 'string' ? args.windowId : '';
        const kind = typeof args?.kind === 'string' ? args.kind : '';
        const side = (['left', 'right', 'top', 'bottom'].includes(String(args?.side ?? '')) ? String(args.side) : 'left') as Side;
        const targetId = typeof args?.targetId === 'string' ? args.targetId : '';
        let zone: DropZone | null = null;
        if (kind === 'screen') zone = { kind: 'screen', side };
        else if (kind === 'desktop-edge') zone = { kind: 'desktop-edge', side };
        else if (kind === 'desktop-float') zone = { kind: 'desktop-float' };
        else if (kind === 'window' && targetId) zone = { kind: 'window', targetId, side };
        else if (kind === 'tab' && targetId) zone = { kind: 'tab', targetId };

        if (!windowId || !zone) {
          return { ok: false, error: 'Invalid drop arguments.' };
        }
        setActivePreset(null);
        setState((prev) => ({
          ...prev,
          root: planDrop(prev.root, windowId, zone),
          cameraNodeId: null,
          cameraRect: null,
          focusedWindowId: windowId,
        }));
        setStatusNote(`${windowId}: ${zoneDescription(zone).toLowerCase()}.`);
        return { ok: true, windowId, zone };
      },
    });

    register({
      name: 'aerofractal_camera_action',
      description: 'Run a camera or Desktop command in the live aerofractal workbench.',
      inputSchema: {
        type: 'object',
        required: ['action'],
        properties: {
          action: {
            type: 'string',
            enum: ['everything', 'step-out', 'back', 'forward', 'toggle-desktop', 'arrange', 'float-all', 'toggle-tree'],
          },
        },
      },
      execute: (args) => {
        const action = typeof args?.action === 'string' ? args.action : '';
        const snap = liveSnapshotRef.current;
        switch (action) {
          case 'everything':
            snap.pushCamera(null, null, 'Showing everything.');
            return { ok: true, action };
          case 'step-out':
            snap.handleZoomOut();
            return { ok: true, action };
          case 'back':
            snap.handleHistoryStep(-1);
            return { ok: true, action };
          case 'forward':
            snap.handleHistoryStep(1);
            return { ok: true, action };
          case 'toggle-desktop':
            snap.handleToggleDesktop();
            return { ok: true, action };
          case 'arrange':
            snap.handleArrange();
            return { ok: true, action };
          case 'float-all':
            snap.handleFloatAll();
            return { ok: true, action };
          case 'toggle-tree':
            setShowTree((v) => !v);
            return { ok: true, action };
          default:
            return { ok: false, error: `Unknown camera action: ${action}` };
        }
      },
    });

    register({
      name: 'aerofractal_inspect_tree',
      description: 'Return the current aerofractal list-tree ASCII output, camera label, and window geometry.',
      inputSchema: { type: 'object', properties: {} },
      execute: () => {
        const snap = liveSnapshotRef.current;
        return {
          cameraLabel: snap.activeLayout.cameraLabel,
          desktopHidden: snap.state.desktopHidden,
          focusedWindowId: snap.state.focusedWindowId,
          listTree: snap.treeAscii,
          windows: snap.activeLayout.windows.map((w) => ({
            id: w.window.id,
            app: w.window.app,
            rect: w.rect,
            isFloat: w.isFloat,
            isCollapsed: w.isCollapsed,
            isParked: w.isParked,
          })),
        };
      },
    });

    return () => {
      for (const dispose of disposers) {
        try {
          dispose();
        } catch {
          // Ignore cleanup errors
        }
      }
      if (typeof mc.unregisterTool === 'function') {
        for (const name of toolNames) {
          try {
            mc.unregisterTool(name);
          } catch {
            // Ignore cleanup errors
          }
        }
      }
    };
  }, []);

  const handleDoubleClickWindow = useCallback(
    (winId: string, appName: string) => {
      if (state.cameraNodeId === winId) {
        handleHistoryStep(-1);
      } else {
        pushCamera(winId, null, `Zoomed in to ${appName}. Double-click again to go back.`);
      }
    },
    [state.cameraNodeId, handleHistoryStep, pushCamera],
  );

  const handleDoubleClickDesktop = useCallback(() => {
    if (state.cameraNodeId === 'desktop') {
      handleHistoryStep(-1);
    } else {
      pushCamera('desktop', null, 'Zoomed in to the Desktop. Double-click again to go back.');
    }
  }, [state.cameraNodeId, handleHistoryStep, pushCamera]);

  const toStagePoint = useCallback((clientX: number, clientY: number) => {
    const rect = stageRef.current?.getBoundingClientRect();
    if (!rect) return { x: 0, y: 0 };
    return { x: clientX - rect.left, y: clientY - rect.top };
  }, []);

  const dragStateRef = useRef(dragState);
  dragStateRef.current = dragState;
  const seamDragRef = useRef(seamDrag);
  seamDragRef.current = seamDrag;
  const frameDragRef = useRef(frameDrag);
  frameDragRef.current = frameDrag;
  const baseLayoutRef = useRef(baseLayout);
  baseLayoutRef.current = baseLayout;
  const viewportRef = useRef(viewport);
  viewportRef.current = viewport;
  const stateRef = useRef(state);
  stateRef.current = state;

  const pendingDragRef = useRef<{
    windowId: string;
    startClient: { x: number; y: number };
    startStage: { x: number; y: number };
  } | null>(null);

  const startPendingDrag = useCallback(
    (windowId: string, clientX: number, clientY: number) => {
      const startStage = toStagePoint(clientX, clientY);
      pendingDragRef.current = { windowId, startClient: { x: clientX, y: clientY }, startStage };
      const onMove = (ev: PointerEvent) => {
        const pending = pendingDragRef.current;
        if (!pending || pending.windowId !== windowId) return;
        const dist = Math.hypot(ev.clientX - pending.startClient.x, ev.clientY - pending.startClient.y);
        if (dist < DRAG_THRESHOLD_PX) return;
        cleanup();
        setDragState({ windowId, pointer: toStagePoint(ev.clientX, ev.clientY), zone: null });
      };
      const cleanup = () => {
        pendingDragRef.current = null;
        window.removeEventListener('pointermove', onMove);
        window.removeEventListener('pointerup', cleanup);
        window.removeEventListener('pointercancel', cleanup);
      };
      window.addEventListener('pointermove', onMove);
      window.addEventListener('pointerup', cleanup, { once: true });
      window.addEventListener('pointercancel', cleanup, { once: true });
    },
    [toStagePoint],
  );

  const isDragging = dragState !== null;
  const isSeamDragging = seamDrag !== null;
  const isFrameDragging = frameDrag !== null;

  useEffect(() => {
    if (!isDragging) return;
    // Over another window's centre a tab forms only after a hold, as in the app
    let hold: { targetId: string; timer: number; done: boolean } | null = null;
    const endHold = () => {
      if (hold) window.clearTimeout(hold.timer);
      hold = null;
    };
    const onMove = (e: PointerEvent) => {
      const current = dragStateRef.current;
      if (!current) return;
      const pt = toStagePoint(e.clientX, e.clientY);
      const zone = resolveDropZone(pt, viewportRef.current, current.windowId, baseLayoutRef.current);
      if (zone?.kind !== 'tab') {
        endHold();
        setDragState({ windowId: current.windowId, pointer: pt, zone });
        return;
      }
      if (hold?.targetId !== zone.targetId) {
        endHold();
        setStatusNote('Keep holding to add it as a tab.');
        hold = {
          targetId: zone.targetId,
          done: false,
          timer: window.setTimeout(() => {
            if (hold) hold.done = true;
            setDragState((prev) => prev && { ...prev, zone });
          }, TAB_HOLD_MS),
        };
      }
      setDragState({ windowId: current.windowId, pointer: pt, zone: hold?.done ? zone : null });
    };
    const onUp = () => {
      const current = dragStateRef.current;
      if (current?.zone) {
        const appliedZone = current.zone;
        setActivePreset(null);
        setState((prev) => ({
          ...prev,
          root: planDrop(prev.root, current.windowId, appliedZone),
          cameraNodeId: null,
          cameraRect: null,
          focusedWindowId: current.windowId,
        }));
        setStatusNote(`${zoneDescription(appliedZone)}.`);
      }
      setDragState(null);
    };
    const onCancel = () => {
      setDragState(null);
      setStatusNote('Drag cancelled.');
    };
    window.addEventListener('pointermove', onMove);
    window.addEventListener('pointerup', onUp, { once: true });
    window.addEventListener('pointercancel', onCancel, { once: true });
    return () => {
      window.removeEventListener('pointermove', onMove);
      window.removeEventListener('pointerup', onUp);
      window.removeEventListener('pointercancel', onCancel);
      endHold();
    };
  }, [isDragging, toStagePoint]);

  useEffect(() => {
    if (!isSeamDragging) return;
    const onMove = (e: PointerEvent) => {
      const current = seamDragRef.current;
      if (!current) return;
      const pt = toStagePoint(e.clientX, e.clientY);
      const axis = current.seam.orientation === 'h' ? pt.x : pt.y;
      const deltaPx = axis - current.startPointer;
      const axisSpan = current.seam.orientation === 'h' ? viewportRef.current.w : viewportRef.current.h;
      const deltaFraction = deltaPx / Math.max(200, axisSpan * 0.65);
      setActivePreset(null);
      setState((prev) => ({
        ...prev,
        root: resizeSeam(
          current.startRoot,
          current.seam.parentId,
          current.seam.beforeId,
          current.seam.afterId,
          deltaFraction,
        ),
      }));
    };
    const onUp = () => {
      setStatusNote('Only the two tiles beside the gap changed size.');
      setSeamDrag(null);
    };
    const onCancel = () => {
      const current = seamDragRef.current;
      if (current) {
        setState((prev) => ({ ...prev, root: current.startRoot }));
      }
      setSeamDrag(null);
      setStatusNote('Resize cancelled.');
    };
    window.addEventListener('pointermove', onMove);
    window.addEventListener('pointerup', onUp, { once: true });
    window.addEventListener('pointercancel', onCancel, { once: true });
    return () => {
      window.removeEventListener('pointermove', onMove);
      window.removeEventListener('pointerup', onUp);
      window.removeEventListener('pointercancel', onCancel);
    };
  }, [isSeamDragging, toStagePoint]);

  useEffect(() => {
    if (!isFrameDragging) return;
    const onMove = (e: PointerEvent) => {
      const current = frameDragRef.current;
      if (!current) return;
      const pt = toStagePoint(e.clientX, e.clientY);
      const rect: Rect = {
        x: Math.min(current.origin.x, pt.x),
        y: Math.min(current.origin.y, pt.y),
        w: Math.abs(pt.x - current.origin.x),
        h: Math.abs(pt.y - current.origin.y),
      };
      const selection = selectFrameSpaces(rect, stateRef.current, viewportRef.current);
      setFrameDrag({ origin: current.origin, current: pt, selection });
    };
    const onUp = () => {
      const current = frameDragRef.current;
      if (current?.selection) {
        const { count, cameraRect } = current.selection;
        pushCamera(null, cameraRect, `Framed ${count} ${count === 1 ? 'space' : 'spaces'}.`);
      }
      setFrameDrag(null);
      setFrameModeArmed(false);
    };
    const onCancel = () => {
      setFrameDrag(null);
      setFrameModeArmed(false);
      setStatusNote('Framing cancelled.');
    };
    const onKey = (e: KeyboardEvent) => {
      if (e.key === 'Escape') {
        setFrameDrag(null);
        setFrameModeArmed(false);
        setStatusNote('Framing cancelled.');
      }
    };
    window.addEventListener('pointermove', onMove);
    window.addEventListener('pointerup', onUp, { once: true });
    window.addEventListener('pointercancel', onCancel, { once: true });
    window.addEventListener('keydown', onKey);
    return () => {
      window.removeEventListener('pointermove', onMove);
      window.removeEventListener('pointerup', onUp);
      window.removeEventListener('pointercancel', onCancel);
      window.removeEventListener('keydown', onKey);
    };
  }, [isFrameDragging, toStagePoint, pushCamera]);

  const handleSaveOrGotoView = useCallback(
    (slot: number, save: boolean) => {
      if (save) {
        setState((prev) => ({
          ...prev,
          savedViews: {
            ...prev.savedViews,
            [slot]: {
              cameraNodeId: prev.cameraNodeId,
              cameraRect: prev.cameraRect,
              focusedWindowId: prev.focusedWindowId,
            },
          },
        }));
        setStatusNote(`Saved as view ${slot}.`);
        return;
      }
      const saved = state.savedViews[slot];
      if (!saved) {
        setState((prev) => ({
          ...prev,
          savedViews: {
            ...prev.savedViews,
            [slot]: {
              cameraNodeId: prev.cameraNodeId,
              cameraRect: prev.cameraRect,
              focusedWindowId: prev.focusedWindowId,
            },
          },
        }));
        setStatusNote(`Saved as view ${slot}. Click ${slot} to come back.`);
        return;
      }
      pushCamera(saved.cameraNodeId, saved.cameraRect, `View ${slot}.`);
    },
    [state.savedViews, pushCamera],
  );

  const handleWorkbenchKeyDown = useCallback(
    (e: React.KeyboardEvent<HTMLDivElement>) => {
      if (e.metaKey || (e.ctrlKey && !e.altKey)) return;
      const key = (e.altKey && OPTION_KEYS[e.code]) || e.key.toLowerCase();
      if (e.key === 'Escape') {
        if (frameModeArmed || frameDrag) {
          setFrameModeArmed(false);
          setFrameDrag(null);
          setStatusNote('Framing cancelled.');
        } else {
          flashKey('ArrowUp');
          handleZoomOut();
        }
        return;
      }
      if (key === 'r' || (e.ctrlKey && e.altKey && e.code === 'Space')) {
        e.preventDefault();
        flashKey('r');
        pushCamera(null, null, 'Showing everything.');
      } else if (key === '[') {
        flashKey('[');
        handleHistoryStep(-1);
      } else if (key === ']') {
        flashKey(']');
        handleHistoryStep(1);
      } else if (key === 'd') {
        flashKey('d');
        handleToggleDesktop();
      } else if (key === 'f') {
        flashKey('f');
        setFrameModeArmed((v) => !v);
        setStatusNote('Drag a rectangle over the spaces you want. Esc cancels.');
      } else if (key === 't') {
        setShowTree((v) => !v);
      } else if (e.key === 'ArrowUp') {
        e.preventDefault();
        flashKey('ArrowUp');
        handleZoomOut();
      } else if (e.key === 'ArrowDown') {
        e.preventDefault();
        flashKey('ArrowDown');
        handleQuickAction('frame');
      } else if (e.key === 'Enter' && e.target === e.currentTarget) {
        e.preventDefault();
        flashKey('ArrowDown');
        handleQuickAction('frame');
      } else if (/^Digit[1-3]$/.test(e.code)) {
        handleSaveOrGotoView(Number(e.code.slice(-1)), e.shiftKey);
      }
    },
    [frameModeArmed, frameDrag, flashKey, handleZoomOut, handleQuickAction, pushCamera, handleHistoryStep, handleToggleDesktop, handleSaveOrGotoView],
  );

  const pinchZoomRef = useRef(pinchZoom);
  pinchZoomRef.current = pinchZoom;
  const settlePinchZoomRef = useRef(settlePinchZoom);
  settlePinchZoomRef.current = settlePinchZoom;

  useEffect(() => {
    const el = stageRef.current;
    if (!el) return;
    const onWheel = (e: WheelEvent) => {
      if (!e.ctrlKey && !e.altKey) return;
      e.preventDefault();
      const s = stateRef.current;
      const currentZoom =
        pinchZoomRef.current ?? (s.cameraRect ? 1 / s.cameraRect.w : s.cameraNodeId ? 1.8 : 1);
      const nextZoom = Math.min(Math.max(currentZoom * (1 - e.deltaY * 0.008), 0.72), 2.5);
      pinchZoomRef.current = nextZoom;
      setPinchZoom(nextZoom);
      setStatusNote('Release to settle on the closest space.');
      if (pinchTimerRef.current !== null) window.clearTimeout(pinchTimerRef.current);
      pinchTimerRef.current = window.setTimeout(() => {
        pinchTimerRef.current = null;
        settlePinchZoomRef.current(nextZoom);
      }, 260);
    };
    el.addEventListener('wheel', onWheel, { passive: false });
    return () => {
      el.removeEventListener('wheel', onWheel);
    };
  }, []);

  const draggedWindow = dragState
    ? activeLayout.windows.find((w) => w.window.id === dragState.windowId)?.window
    : null;

  const frameBox: Rect | null = frameDrag
    ? frameDrag.selection?.outline ?? {
        x: Math.min(frameDrag.origin.x, frameDrag.current.x),
        y: Math.min(frameDrag.origin.y, frameDrag.current.y),
        w: Math.abs(frameDrag.current.x - frameDrag.origin.x),
        h: Math.abs(frameDrag.current.y - frameDrag.origin.y),
      }
    : null;

  const focusedWindow = activeLayout.windows.find((w) => w.window.id === state.focusedWindowId)?.window;
  const moveClass = seamDrag || pinchZoom !== null ? '' : 'stage-move';

  return (
    <div
      id="workbench"
      tabIndex={0}
      onKeyDown={handleWorkbenchKeyDown}
      onKeyDownCapture={cancelIntro}
      onPointerDownCapture={cancelIntro}
      role="group"
      aria-label="Try aerofractal: a working Mac desktop with four windows"
      className="grid w-full grid-cols-1 gap-3.5 rounded-[18px] lg:grid-cols-[auto_1fr]"
    >
      <div
        role="tablist"
        aria-label="Example layouts"
        onKeyDown={(e) => {
          if (!['ArrowLeft', 'ArrowRight', 'Home', 'End'].includes(e.key)) return;
          e.preventDefault();
          e.stopPropagation();
          const currentIdx = Math.max(0, PRESETS.findIndex((p) => p.id === activePreset));
          const nextIdx =
            e.key === 'Home'
              ? 0
              : e.key === 'End'
                ? PRESETS.length - 1
                : (currentIdx + (e.key === 'ArrowRight' ? 1 : -1) + PRESETS.length) % PRESETS.length;
          const next = PRESETS[nextIdx];
          selectPreset(next.id);
          document.getElementById(`preset-tab-${next.id}`)?.focus();
        }}
        className="seg order-1 flex-wrap justify-self-start"
      >
        {PRESETS.map((preset) => {
          const active = activePreset === preset.id;
          return (
            <button
              key={preset.id}
              id={`preset-tab-${preset.id}`}
              role="tab"
              type="button"
              aria-selected={active}
              aria-controls="workbench-stage-panel"
              tabIndex={active || (!activePreset && preset.id === 'thirds') ? 0 : -1}
              onClick={() => selectPreset(preset.id)}
            >
              {preset.label}
            </button>
          );
        })}
      </div>

      <p
        role="status"
        className="order-3 self-center text-[0.9375rem] leading-snug lg:order-2 lg:justify-self-end lg:text-right"
      >
        {statusNote}
      </p>

      <div
        id="workbench-stage-panel"
        role="tabpanel"
        aria-labelledby={activePreset ? `preset-tab-${activePreset}` : undefined}
        className="display order-2 rounded-[18px] lg:order-3 lg:col-span-2"
      >
        <Wallpaper />

        <div className="mac-menubar">
          <span className="font-bold">{focusedWindow?.app ?? 'Finder'}</span>
          <span className="flex min-w-0 items-center gap-1.5" title="The menu bar names the space the camera is in">
            <span className="h-2.5 w-3.5 shrink-0 rounded-[3px] border-2 border-[var(--camera)]" aria-hidden="true" />
            <span className="truncate">In: {activeLayout.cameraLabel}</span>
          </span>
        </div>

        <div
          ref={stageRef}
          onPointerMove={(e) => {
            const pt = toStagePoint(e.clientX, e.clientY);
            if (stageSize.w > 0 && stageSize.h > 0) {
              pointerNormRef.current = { x: pt.x / stageSize.w, y: pt.y / stageSize.h };
            }
          }}
          onPointerDown={(e) => {
            const wantsFrame = frameModeArmed || (e.metaKey && e.shiftKey);
            if (!wantsFrame) return;
            e.preventDefault();
            const pt = toStagePoint(e.clientX, e.clientY);
            setFrameDrag({ origin: pt, current: pt, selection: null });
          }}
          className={`relative h-[clamp(330px,50svh,460px)] w-full overflow-hidden select-none lg:h-[clamp(400px,calc(100svh-430px),680px)] ${
            frameModeArmed ? 'cursor-crosshair touch-none' : ''
          }`}
        >
          {activeLayout.desktopRect && (
            <div
              onDoubleClick={handleDoubleClickDesktop}
              className={`desktop-tile ${moveClass}`}
              style={{
                transform: `translate3d(${activeLayout.desktopRect.x}px, ${activeLayout.desktopRect.y}px, 0)`,
                width: activeLayout.desktopRect.w,
                height: activeLayout.desktopRect.h,
              }}
            >
              <span>Desktop</span>
            </div>
          )}

          {/* Where the window will land */}
          {dragState?.zone && previewTargetRect && (
            <div
              className="pointer-events-none absolute top-0 left-0 z-30 flex items-center justify-center rounded-[10px] border-2 border-[var(--action)] bg-[color-mix(in_srgb,var(--surface)_55%,transparent)] backdrop-blur-md transition-[transform,width,height] duration-200 ease-out motion-reduce:transition-none"
              style={{
                transform: `translate3d(${previewTargetRect.x}px, ${previewTargetRect.y}px, 0)`,
                width: previewTargetRect.w,
                height: previewTargetRect.h,
              }}
            >
              <span className="rounded-[7px] bg-[var(--text)] px-2.5 py-1 text-center text-[13px] font-medium text-[var(--ground)]">
                {zoneDescription(dragState.zone)}
              </span>
            </div>
          )}

          {activeLayout.windows.map((item) => {
            const { id, app, title, accent } = item.window;
            if (dragState?.windowId === id) return null;

            return (
              <React.Fragment key={id}>
                {item.tabStripRect && item.tabs && !item.isParked && (
                  <div
                    className={`tabstrip ${moveClass}`}
                    style={{
                      transform: `translate3d(${item.tabStripRect.x}px, ${item.tabStripRect.y}px, 0)`,
                      width: item.tabStripRect.w,
                      height: item.tabStripRect.h,
                    }}
                  >
                    {item.tabs.map((tab) => (
                      <button
                        key={tab.id}
                        type="button"
                        aria-pressed={tab.active}
                        onClick={() => item.tabGroupId && handleSelectTab(item.tabGroupId, tab.id)}
                        className="tab cursor-pointer"
                        data-active={tab.active}
                      >
                        <span className="h-2 w-2 shrink-0 rounded-[3px]" style={{ backgroundColor: tab.accent }} />
                        <span className="truncate">{tab.app}</span>
                      </button>
                    ))}
                    <button
                      type="button"
                      onClick={() => handleTearOffTab(id, app)}
                      title={`Tear ${app} off onto the Desktop`}
                      aria-label={`Tear ${app} off onto the Desktop`}
                      className="ml-auto h-6 min-w-6 shrink-0 cursor-pointer rounded-[5px] text-[13px] leading-none text-[var(--text-2)] hover:bg-[var(--win-fill)] hover:text-[var(--text)]"
                    >
                      ↗
                    </button>
                  </div>
                )}

                <div
                  onClick={() => {
                    if (frameModeArmed) return;
                    setState((prev) => ({ ...prev, focusedWindowId: id }));
                  }}
                  inert={item.isParked}
                  className={`win ${moveClass}`}
                  data-window={id}
                  data-focused={state.focusedWindowId === id}
                  data-float={item.isFloat}
                  data-tabbed={Boolean(item.tabStripRect)}
                  style={{
                    transform: `translate3d(${item.rect.x}px, ${item.rect.y}px, 0)`,
                    width: item.rect.w,
                    height: item.rect.h,
                    zIndex: item.isFloat ? 20 : 10,
                    opacity: item.isParked ? 0 : 1,
                    pointerEvents: item.isParked || frameModeArmed ? 'none' : 'auto',
                    backgroundColor: item.isCollapsed ? accent : undefined,
                  }}
                >
                  {item.isCollapsed ? (
                    <button
                      type="button"
                      className="win-icon cursor-pointer"
                      aria-label={`${app} is too small to use here. Zoom in to it.`}
                      onClick={() => pushCamera(item.tabGroupId ?? id, null, `Zoomed in to ${app}.`)}
                    >
                      <AppIcon id={id} color={accent} size={44} />
                    </button>
                  ) : (
                    <div className="win-frame">
                      <div
                        onDoubleClick={(e) => {
                          e.stopPropagation();
                          handleDoubleClickWindow(id, app);
                        }}
                        onPointerDown={(e) => {
                          if (frameModeArmed || (e.metaKey && e.shiftKey)) return;
                          if ((e.target as HTMLElement).closest('.win-lights')) return;
                          setState((prev) => (prev.focusedWindowId === id ? prev : { ...prev, focusedWindowId: id }));
                          startPendingDrag(id, e.clientX, e.clientY);
                        }}
                        className="win-bar cursor-grab touch-none active:cursor-grabbing"
                      >
                        <div className="win-lights">
                          <i />
                          <i />
                          <button
                            type="button"
                            aria-label={item.isFloat ? `Dock ${app}` : `Float ${app}`}
                            title={item.isFloat ? 'Dock this window' : 'Float this window'}
                            onClick={(e) => {
                              e.stopPropagation();
                              handleGreenButton(item);
                            }}
                          />
                        </div>
                        <button type="button" className="win-title cursor-[inherit] text-left" aria-label={`Select ${app}`}>
                          {app}
                          <span> {title}</span>
                        </button>
                      </div>
                      <div className="win-body">
                        <AppContent id={id} />
                      </div>
                    </div>
                  )}
                </div>
              </React.Fragment>
            );
          })}

          {!dragState &&
            !frameModeArmed &&
            pinchZoom === null &&
            activeLayout.seams.map((seam) => {
              const isHoriz = seam.orientation === 'h';
              const beforeName = nodeLabel(state.root, seam.beforeId, activeLayout.windows);
              const afterName = nodeLabel(state.root, seam.afterId, activeLayout.windows);
              return (
                <div
                  key={`${seam.id}-${activePreset ?? 'custom'}`}
                  role="separator"
                  tabIndex={0}
                  aria-orientation={isHoriz ? 'vertical' : 'horizontal'}
                  aria-label={`Resize ${beforeName} and ${afterName}`}
                  aria-valuemin={0}
                  aria-valuemax={100}
                  aria-valuenow={Math.round(isHoriz ? (seam.rect.x / viewport.w) * 100 : (seam.rect.y / viewport.h) * 100)}
                  onKeyDown={(e) => {
                    const step = { ArrowLeft: -1, ArrowUp: -1, ArrowRight: 1, ArrowDown: 1 }[e.key];
                    if (!step) return;
                    e.preventDefault();
                    e.stopPropagation();
                    setActivePreset(null);
                    setState((prev) => ({
                      ...prev,
                      root: resizeSeam(prev.root, seam.parentId, seam.beforeId, seam.afterId, step * 0.04),
                    }));
                  }}
                  onPointerDown={(e) => {
                    e.preventDefault();
                    const pt = toStagePoint(e.clientX, e.clientY);
                    setSeamDrag({
                      seam,
                      startPointer: isHoriz ? pt.x : pt.y,
                      startRoot: structuredClone(state.root),
                    });
                  }}
                  className={`group seam-handle absolute z-30 flex touch-none items-center justify-center rounded-full ${
                    isHoriz ? 'cursor-col-resize' : 'cursor-row-resize'
                  }`}
                  style={{
                    left: seam.rect.x - (isHoriz ? 7 : 0),
                    top: seam.rect.y - (isHoriz ? 0 : 7),
                    width: seam.rect.w + (isHoriz ? 14 : 0),
                    height: seam.rect.h + (isHoriz ? 0 : 14),
                  }}
                >
                  <span
                    className={`rounded-full bg-white opacity-80 shadow-[0_0_0_1px_rgba(15,35,70,0.28)] transition-opacity duration-150 group-hover:opacity-100 ${
                      isHoriz ? 'h-14 w-[7px]' : 'h-[7px] w-14'
                    }`}
                  />
                </div>
              );
            })}

          {/* The ⌘⇧ framing rectangle, green as in the app */}
          {frameBox && (
            <div
              className="pointer-events-none absolute top-0 left-0 z-40 rounded-[10px] border-2 border-[var(--frame)] bg-[var(--frame-wash)]"
              style={{
                transform: `translate3d(${frameBox.x}px, ${frameBox.y}px, 0)`,
                width: frameBox.w,
                height: frameBox.h,
              }}
            >
              <span className="absolute top-2 left-2 rounded-[7px] bg-[var(--text)] px-2.5 py-1 text-[13px] font-medium whitespace-nowrap text-[var(--ground)]">
                {frameDrag?.selection
                  ? `Release to frame ${frameDrag.selection.count} ${frameDrag.selection.count === 1 ? 'space' : 'spaces'}`
                  : 'Drag over the spaces you want'}
              </span>
            </div>
          )}

          {/* The dragged window, shrunk under the pointer */}
          {dragState && draggedWindow && (
            <div
              className="pointer-events-none absolute z-40 -translate-x-1/2 -translate-y-1/2"
              style={{ left: dragState.pointer.x, top: dragState.pointer.y }}
            >
              <div className="win h-24 w-36" data-float="true" style={{ position: 'relative' }}>
                <div className="win-frame">
                  <div className="win-bar">
                    <span className="win-title">{draggedWindow.app}</span>
                  </div>
                  <div className="win-icon" style={{ backgroundColor: draggedWindow.accent }}>
                    <AppIcon id={draggedWindow.id} color={draggedWindow.accent} size={32} />
                  </div>
                </div>
              </div>
            </div>
          )}
        </div>
      </div>

      <div role="group" aria-label="Commands" className="toolbar order-4 lg:col-span-2 xl:justify-between">
        <div role="group" aria-label="Focused window" className="tool-group">
          <button type="button" className="tool" onClick={() => handleQuickAction('left')}>
            <ToolIcon d="M2 3h12v10H2zM7 3v10" fill="M2 3h5v10H2z" />
            Dock left
          </button>
          <button type="button" className="tool" onClick={() => handleQuickAction('right')}>
            <ToolIcon d="M2 3h12v10H2zM9 3v10" fill="M9 3h5v10H9z" />
            Dock right
          </button>
          <button type="button" className="tool" onClick={() => handleQuickAction('float')}>
            <ToolIcon d="M2 3h12v10H2zM5 6h6v4H5z" fill="M5 6h6v4H5z" />
            Float
          </button>
        </div>

        <div role="group" aria-label="Camera" className="tool-group">
          <button type="button" className="tool" title="⌃⌥Space, or R here" data-on={activeKey === 'r'} onClick={() => pushCamera(null, null, 'Showing everything.')}>
            Show everything
          </button>
          <button
            type="button"
            className="tool"
            title="⌃⌥↓ or ⌃⌥↩, or ↓ here"
            aria-pressed={state.cameraNodeId === state.focusedWindowId}
            data-on={activeKey === 'ArrowDown'}
            onClick={() => handleQuickAction('frame')}
          >
            Zoom to window
          </button>
          <button type="button" className="tool" title="⌃⌥↑, or ↑ here" data-on={activeKey === 'ArrowUp'} onClick={handleZoomOut}>
            Step out
          </button>
          <button
            type="button"
            className="tool"
            title="⌃⌥[, or [ here"
            aria-label="Camera back"
            data-on={activeKey === '['}
            disabled={state.historyIndex <= 0}
            onClick={() => handleHistoryStep(-1)}
          >
            <ToolIcon d="M13 8H3M7 4 3 8l4 4" />
          </button>
          <button
            type="button"
            className="tool"
            title="⌃⌥], or ] here"
            aria-label="Camera forward"
            data-on={activeKey === ']'}
            disabled={state.historyIndex >= state.history.length - 1}
            onClick={() => handleHistoryStep(1)}
          >
            <ToolIcon d="M3 8h10M9 4l4 4-4 4" />
          </button>
        </div>

        <div role="group" aria-label="Layout" className="tool-group">
          <button
            type="button"
            className="tool"
            title="⌘⇧-drag, or F here"
            aria-pressed={frameModeArmed}
            onClick={() => {
              setFrameModeArmed((v) => !v);
              setStatusNote(frameModeArmed ? 'Framing is off.' : 'Drag a rectangle over the spaces you want. Esc cancels.');
            }}
          >
            Frame spaces
          </button>
          <button type="button" className="tool" title="⌃⌥D, or D here" data-on={activeKey === 'd'} onClick={handleToggleDesktop}>
            {state.desktopHidden ? 'Show Desktop' : 'Hide Desktop'}
          </button>
          <button type="button" className="tool" onClick={handleArrange}>
            Arrange
          </button>
          <button type="button" className="tool" title="T here" aria-expanded={showTree} onClick={() => setShowTree((v) => !v)}>
            Layout tree
          </button>
        </div>

        <div role="group" aria-label="Saved views" className="tool-group">
          <span className="pr-1 pl-2.5 text-[0.875rem] text-[var(--text-2)]">Views</span>
          {[1, 2, 3].map((slot) => {
            const saved = Boolean(state.savedViews[slot]);
            return (
              <button
                key={slot}
                type="button"
                onClick={(e) => handleSaveOrGotoView(slot, e.shiftKey)}
                aria-label={saved ? `Go to view ${slot}` : `Save this view as ${slot}`}
                title={saved ? 'Click to go there, Shift-click to replace' : 'Click to save this view'}
                className="tool"
                data-on={saved}
              >
                {slot}
              </button>
            );
          })}
        </div>
      </div>

      {showTree && (
        <pre className="code-block order-5 lg:col-span-2">
          <code>{`$ aerofractal list-tree\n${treeAscii}`}</code>
        </pre>
      )}
    </div>
  );
}
