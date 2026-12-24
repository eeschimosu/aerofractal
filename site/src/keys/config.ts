import { canonicalChord, type KeyPreset } from './chord';

/** A gap in points, or the per-display array form that aerofractal and AeroSpace share */
export type GapValue = number | unknown[];

export interface Binding {
  chord: string;
  commands: string[];
}

export interface Mode {
  name: string;
  bindings: Binding[];
}

export interface KeyConfig {
  startAtLogin: boolean;
  autoReload: boolean;
  stageEnabled: boolean;
  stageMs: number;
  dock: boolean;
  gestures: boolean;
  focusFollowsMouse: boolean;
  collapse: [number, number];
  gaps: { innerH: GapValue; innerV: GapValue; left: GapValue; right: GapValue; top: GapValue; bottom: GapValue };
  keyPreset: KeyPreset;
  modes: Mode[];
  /** Settings with no control on the page, kept word for word */
  extra: Record<string, unknown>;
}

/** CmdKind in Sources/Common/cmdArgs/cmdArgsManifest.swift, minus `eval` and `subscribe`, which a binding can't use */
export const COMMAND_NAMES = `arrange balance-sizes close close-all-windows-but-current config debug-windows desktop dont-arrange echo enable
  exec-and-forget false flatten-workspace-tree float-all focus focus-back-and-forth focus-monitor goto-view join-with layout list-apps
  list-exec-env-vars list-modes list-monitors list-tree list-windows macos-native-fullscreen macos-native-minimize mode move
  move-mouse move-node-to-monitor reload-config resize run-callback save-view split split-finder swap test test-not
  trigger-binding true volume zoom-back zoom-forward zoom-in zoom-out zoom-reset zoom-sibling`.split(/\s+/);

const bind = (pairs: [string, string][]): Binding[] => pairs.map(([chord, command]) => ({ chord, commands: [command] }));

/** The ⌃⌥ keys of docs/config-examples/default-config.toml */
export const CAMERA_KEYS: readonly Binding[] = bind([
  ['alt-ctrl-space', 'zoom-reset'],
  ['alt-ctrl-up', 'zoom-out'],
  ['alt-ctrl-down', 'zoom-in'],
  ['alt-ctrl-leftSquareBracket', 'zoom-back'],
  ['alt-ctrl-rightSquareBracket', 'zoom-forward'],
  ['alt-ctrl-enter', 'zoom-in --window'],
  ['alt-ctrl-shift-down', 'zoom-sibling --next'],
  ['alt-ctrl-shift-up', 'zoom-sibling --prev'],
  ['alt-ctrl-n', 'split-finder'],
  ['alt-ctrl-d', 'desktop toggle'],
]);

const SLOTS = [1, 2, 3, 4, 5, 6, 7, 8, 9];

export const VIEW_KEYS: readonly Binding[] = bind([
  ...SLOTS.map((n): [string, string] => [`alt-ctrl-${n}`, `goto-view ${n}`]),
  ...SLOTS.map((n): [string, string] => [`alt-ctrl-shift-${n}`, `save-view ${n}`]),
]);

export function defaultConfig(): KeyConfig {
  return {
    startAtLogin: false,
    autoReload: false,
    stageEnabled: true,
    stageMs: 460,
    dock: true,
    gestures: true,
    focusFollowsMouse: false,
    collapse: [240, 160],
    gaps: { innerH: 10, innerV: 10, left: 5, right: 5, top: 5, bottom: 5 },
    keyPreset: 'qwerty',
    modes: [
      { name: 'main', bindings: structuredClone([...CAMERA_KEYS, ...VIEW_KEYS]) },
      { name: 'frame', bindings: [{ chord: 'esc', commands: ['mode main'] }] },
    ],
    extra: {
      'enable-normalization-flatten-containers': true,
      'enable-normalization-opposite-orientation-for-nested-containers': true,
      'on-focused-monitor-changed': ['move-mouse monitor-lazy-center'],
    },
  };
}

export function gapPoints(gap: GapValue): number {
  if (typeof gap === 'number') return gap;
  const fallback = gap.at(-1);
  return typeof fallback === 'number' ? fallback : 0;
}

export function findBinding(config: KeyConfig, modeName: string, chord: string): Binding | undefined {
  const wanted = canonicalChord(chord);
  return config.modes.find((m) => m.name === modeName)?.bindings.find((b) => canonicalChord(b.chord) === wanted);
}

/** Splits on `;`, `|`, `&&` and `||` outside quotes. Operators sit at the odd positions */
export function splitShell(command: string): string[] {
  const parts = [''];
  let quote = '';
  for (let i = 0; i < command.length; i++) {
    const c = command[i];
    if (quote) {
      if (c === quote) quote = '';
    } else if (c === '"' || c === "'") {
      quote = c;
    } else if (c === ';' || c === '|' || c === '&') {
      const operator = c !== ';' && command[i + 1] === c ? c + c : c;
      parts.push(operator, '');
      i += operator.length - 1;
      continue;
    }
    parts[parts.length - 1] += c;
  }
  return parts;
}

/** What someone types for a key: `;` starts the next command, except inside a shell command */
export function parseCommands(text: string): string[] {
  const shell = text.trim().match(/^(exec-and-forget\s.*?)(?:;\s*(mode [\w-]+))?$/);
  if (shell) return shell.slice(1).filter(Boolean);
  const parts = splitShell(text).map((p) => p.trim());
  if (parts.some((p, i) => i % 2 === 1 && p !== ';')) return [text.trim()];
  return parts.filter((p, i) => i % 2 === 0 && p);
}

/** The commands in one binding that aerofractal doesn't have */
export function unknownCommands(commands: string[]): string[] {
  return commands
    .flatMap((c) => (c.startsWith('exec-and-forget ') ? [] : splitShell(c).filter((_, i) => i % 2 === 0)))
    .map((c) => c.trim().split(/\s+/)[0])
    .filter((name) => !COMMAND_NAMES.includes(name));
}
