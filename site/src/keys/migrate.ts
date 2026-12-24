import { parse, TomlError } from 'smol-toml';
import { canonicalChord, chordSymbols, isKey, makeChord, type KeyPreset, type Modifier } from './chord';
import { CAMERA_KEYS, COMMAND_NAMES, VIEW_KEYS, defaultConfig, gapPoints, splitShell, type Binding, type GapValue, type KeyConfig, type Mode } from './config';

export type Fate = 'kept' | 'changed' | 'dropped' | 'added';

export interface ReportLine {
  fate: Fate;
  from: string;
  to: string | null;
  note: string;
}

export interface Migration {
  source: 'toml' | 'skhd';
  config: KeyConfig;
  report: ReportLine[];
}

export class MigrationError extends Error {}

export interface MigrateOptions {
  /** Off for a config that arrives in a link, so a stranger's shell commands never reach the file */
  allowShell?: boolean;
  /** Adds the ⌃⌥ camera keys, which other managers have no equivalent for */
  addCameraKeys?: boolean;
}

export const MAX_SOURCE_LENGTH = 100_000;

const COMMANDS = new Set(COMMAND_NAMES);

const NOTES = {
  view: 'Views replace workspaces. A view brings back a camera position on the same layout.',
  saveView: 'There is no other workspace to send a window to. This key now saves what you see as that view.',
  noSlot: 'Each display has nine views, so this workspace has no slot.',
  tabs: 'Accordions are tab groups here.',
  fullscreen: 'The camera fills the screen with the window. Press it again to go back.',
  zoomBack: 'Goes back to the last camera position.',
  sibling: 'Moves the camera to the space beside this one.',
  oneTree: 'Each display has one layout, so there is no workspace to move or list.',
  floats: 'Windows already float until you dock them.',
  shell: 'Shell commands are left out of a config that arrives in a link.',
  flatten: 'Split does nothing while nested containers are flattened. Use join-with.',
  noYabai: 'aerofractal has nothing like this yabai command.',
  taken: 'This key is already used in the same mode.',
  badKey: 'aerofractal doesn’t know this key.',
} as const;

const REMOVED_SETTINGS: Record<string, string> = {
  'accordion-padding': 'Tab groups have a strip and no padding.',
  'default-root-container-layout': 'The Desktop is the starting layout.',
  'default-root-container-orientation': 'The first edge you dock to sets the direction.',
  'persistent-workspaces': 'There are no workspaces to keep alive.',
  'workspace-to-monitor-force-assignment': 'Each display has a layout of its own.',
  'exec-on-workspace-change': 'There are no workspaces to change.',
  'after-login-command': 'AeroSpace removed this setting too.',
  'non-empty-workspaces-root-containers-layout-on-startup': 'Nothing is tiled when aerofractal starts.',
  'indent-for-nested-containers-with-the-same-orientation': 'AeroSpace removed this setting too.',
};

interface Translated {
  fate: 'kept' | 'changed' | 'dropped';
  to: string | null;
  note: string;
}

interface Context {
  slots: Map<string, number>;
  flattens: boolean;
  allowShell: boolean;
  /** A view command in a callback would fire on its own, for every new window or display change */
  callback: boolean;
}

const kept = (to: string): Translated => ({ fate: 'kept', to, note: '' });
const changed = (to: string, note: string): Translated => ({ fate: 'changed', to, note });
const dropped = (note: string): Translated => ({ fate: 'dropped', to: null, note });

/** The workspace a command names, without its flags */
function workspaceName(words: string[]): string | null {
  const name = words.slice(1).find((w) => !w.startsWith('--'));
  return name?.replace(/^(['"])(.*)\1$/, '$2') ?? null;
}

const isRelative = (name: string | null) => name === 'next' || name === 'prev';

function translateWords(command: string, ctx: Context): Translated {
  const words = command.trim().split(/\s+/);
  switch (words[0]) {
    case 'workspace': {
      if (ctx.callback) return dropped(NOTES.oneTree);
      const name = workspaceName(words);
      if (isRelative(name)) return changed(`zoom-sibling --${name}`, NOTES.sibling);
      const slot = ctx.slots.get(name ?? '');
      return slot ? changed(`goto-view ${slot}`, NOTES.view) : dropped(NOTES.noSlot);
    }
    case 'move-node-to-workspace': {
      if (ctx.callback) return dropped(NOTES.floats);
      const name = workspaceName(words);
      const slot = ctx.slots.get(name ?? '');
      return slot ? changed(`save-view ${slot}`, NOTES.saveView) : dropped(isRelative(name) ? NOTES.oneTree : NOTES.noSlot);
    }
    case 'workspace-back-and-forth':
      return changed('zoom-back', NOTES.zoomBack);
    case 'fullscreen':
      return changed('zoom-in --window', NOTES.fullscreen);
    case 'move-workspace-to-monitor':
    case 'summon-workspace':
    case 'list-workspaces':
      return dropped(NOTES.oneTree);
    case 'split':
      return ctx.flattens ? dropped(NOTES.flatten) : kept(command);
    case 'layout': {
      if (!words.some((w) => /^([hv]_)?accordion$/.test(w))) return kept(command);
      const flags = words.slice(1).filter((w) => w.startsWith('--'));
      const layouts = words.slice(1).filter((w) => !w.startsWith('--'));
      // `accordion horizontal vertical` cycles the direction. Tabs have none, so the key goes between tabs and tiles
      const next = layouts.map((w) => (w.endsWith('accordion') ? 'tabs' : /^(horizontal|vertical)$/.test(w) ? 'tiles' : w));
      return changed(['layout', ...flags, ...new Set(next)].join(' '), NOTES.tabs);
    }
    default:
      return COMMANDS.has(words[0]) ? kept(command) : dropped(`aerofractal has no ${words[0]} command.`);
  }
}

export function translateCommand(command: string, ctx: Context): Translated {
  const text = command.trim();
  // Without quotes and escapes, splitShell can't read a chain differently from the app
  if (!ctx.allowShell && (text.includes('exec-and-forget') || /['"\\\n]/.test(text))) return dropped(NOTES.shell);
  if (text.startsWith('exec-and-forget')) return kept(text);
  const parts = splitShell(text);
  if (parts.length === 1) return translateWords(text, ctx);
  const results = parts.map((part, i) => (i % 2 === 0 && part.trim() ? translateWords(part.trim(), ctx) : null));
  const lost = results.find((r) => r?.fate === 'dropped');
  if (lost) return lost;
  const altered = results.find((r) => r?.fate === 'changed');
  if (!altered) return kept(text);
  const joined = parts.map((part, i) => results[i]?.to ?? (part === ';' ? '; ' : ` ${part.trim()} `));
  return changed(joined.join('').trim(), altered.note);
}

function asCommands(value: unknown): string[] | null {
  if (typeof value === 'string') return value.trim() ? [value] : [];
  return Array.isArray(value) && value.every((v) => typeof v === 'string') ? value : null;
}

function outcome(results: Translated[]): { to: string[]; fate: Fate; note: string } {
  let to = results.flatMap((r) => r.to ?? []);
  const lost = results.find((r) => r.fate === 'dropped');
  // What is left of `['<lost command>', 'mode main']` would only change mode
  if (lost && to.every((c) => c.startsWith('mode '))) to = [];
  const altered = results.find((r) => r.fate === 'changed');
  const fate = to.length === 0 ? 'dropped' : lost || altered ? 'changed' : 'kept';
  return { to, fate, note: lost?.note ?? altered?.note ?? '' };
}

function translateList(from: string, commands: string[], ctx: Context, report: ReportLine[]): string[] {
  const { to, fate, note } = outcome(commands.map((c) => translateCommand(c, ctx)));
  report.push({ fate, from: `${from} = ${commands.join(', ')}`, to: to.length ? to.join(', ') : null, note });
  return to;
}

/** Workspaces 1 to 9 keep their number. Named ones take the numbers left over, in the order they are bound */
function assignSlots(commands: string[]): Map<string, number> {
  const names = commands
    .flatMap((c) => (c.startsWith('exec-and-forget') ? [] : splitShell(c)))
    .map((c) => c.trim().split(/\s+/))
    .filter((words) => words[0] === 'workspace' || words[0] === 'move-node-to-workspace')
    .map(workspaceName)
    .filter((name): name is string => name !== null && !isRelative(name));
  const slots = new Map<string, number>();
  for (const name of names) if (/^[1-9]$/.test(name)) slots.set(name, Number(name));
  const taken = new Set(slots.values());
  const free = [1, 2, 3, 4, 5, 6, 7, 8, 9].filter((n) => !taken.has(n));
  for (const name of names) {
    if (slots.has(name)) continue;
    const slot = free.shift();
    if (slot === undefined) break;
    slots.set(name, slot);
  }
  return slots;
}

type Table = Record<string, unknown>;
const isTable = (v: unknown): v is Table => typeof v === 'object' && v !== null && !Array.isArray(v) && !(v instanceof Date);

const DEFAULT_SEAM = 10;
/** Narrower than this and the gap is hard to grab with the pointer */
const MIN_SEAM = 6;

function widenSeam(config: KeyConfig, report: ReportLine[]) {
  const { gaps } = config;
  const narrow = Math.min(gapPoints(gaps.innerH), gapPoints(gaps.innerV));
  if (narrow >= MIN_SEAM) return;
  report.push({
    fate: 'changed',
    from: `inner gap = ${narrow}`,
    to: `gaps.inner = ${DEFAULT_SEAM}`,
    note: 'The gap between windows is the handle you drag to resize them, so it needs some width.',
  });
  gaps.innerH = DEFAULT_SEAM;
  gaps.innerV = DEFAULT_SEAM;
}

function readGaps(table: Table): KeyConfig['gaps'] {
  const inner = isTable(table.inner) ? table.inner : {};
  const outer = isTable(table.outer) ? table.outer : {};
  const read = (v: unknown): GapValue => {
    if (Array.isArray(v)) return v;
    return typeof v === 'number' ? Math.max(0, Math.round(v)) : 0;
  };
  return {
    innerH: read(inner.horizontal),
    innerV: read(inner.vertical),
    left: read(outer.left),
    right: read(outer.right),
    top: read(outer.top),
    bottom: read(outer.bottom),
  };
}

/** Writes one top-level setting into the config. False when the value has the wrong type */
function readSetting(key: string, value: unknown, config: KeyConfig): boolean | null {
  const enabled = isTable(value) && typeof value.enabled === 'boolean' ? value.enabled : null;
  const flag = typeof value === 'boolean' ? value : null;
  switch (key) {
    case 'start-at-login':
      config.startAtLogin = flag ?? config.startAtLogin;
      return flag !== null;
    case 'auto-reload-config':
      config.autoReload = flag ?? config.autoReload;
      return flag !== null;
    case 'enable-normalization-flatten-containers':
    case 'enable-normalization-opposite-orientation-for-nested-containers':
    case 'automatically-unhide-macos-hidden-apps':
      if (flag !== null) config.extra[key] = flag;
      return flag !== null;
    case 'focus-follows-mouse':
      config.focusFollowsMouse = enabled ?? config.focusFollowsMouse;
      return enabled !== null;
    case 'dock':
      config.dock = enabled ?? config.dock;
      return enabled !== null;
    case 'gestures':
      config.gestures = enabled ?? config.gestures;
      return enabled !== null;
    case 'stage': {
      if (!isTable(value)) return false;
      config.stageEnabled = enabled ?? config.stageEnabled;
      const ms = value['duration-ms'];
      if (typeof ms === 'number') config.stageMs = Math.min(5000, Math.max(1, Math.round(ms)));
      return true;
    }
    case 'collapse': {
      const below = isTable(value) ? value.below : null;
      if (!Array.isArray(below) || below.length !== 2 || !below.every((n) => Number.isInteger(n) && n >= 0)) return false;
      config.collapse = [below[0], below[1]];
      return true;
    }
    case 'key-mapping': {
      if (!isTable(value)) return false;
      const preset = value.preset ?? 'qwerty';
      if (preset !== 'qwerty' && preset !== 'dvorak' && preset !== 'colemak') return false;
      config.keyPreset = preset satisfies KeyPreset;
      const custom = value['key-notation-to-key-code'];
      if (isTable(custom)) config.extra[key] = { 'key-notation-to-key-code': custom };
      return true;
    }
    case 'gaps':
      if (!isTable(value)) return false;
      config.gaps = readGaps(value);
      return true;
    default:
      return null;
  }
}

const COMMAND_SETTINGS = new Set(['after-startup-command', 'on-focus-changed', 'on-focused-monitor-changed', 'on-mode-changed']);

function readSettings(root: Table, config: KeyConfig, ctx: Context, report: ReportLine[]) {
  const callback = { ...ctx, callback: true };
  const drop = (from: string, note: string) => report.push({ fate: 'dropped', from, to: null, note });

  for (const [key, value] of Object.entries(root)) {
    if (key === 'config-version' || key === 'mode') continue;
    if (REMOVED_SETTINGS[key]) {
      drop(key, REMOVED_SETTINGS[key]);
      continue;
    }
    if (COMMAND_SETTINGS.has(key)) {
      const commands = asCommands(value);
      const to = commands?.length ? translateList(key, commands, callback, report) : [];
      if (!commands) drop(key, 'This value has a type aerofractal can’t read.');
      if (to.length) config.extra[key] = to;
      else delete config.extra[key];
      continue;
    }
    if (key === 'on-window-detected' && Array.isArray(value)) {
      const rules = value.filter(isTable).flatMap((rule) => {
        const match = isTable(rule.if) ? Object.values(rule.if).join(', ') : String(rule.if ?? 'every window');
        const to = translateList(`${key} (${match})`, asCommands(rule.run) ?? [], callback, report);
        return to.length ? [{ ...rule, run: to.length === 1 ? to[0] : to }] : [];
      });
      if (rules.length) config.extra[key] = rules;
      continue;
    }
    if (key === 'exec' && isTable(value)) {
      if (ctx.allowShell) {
        config.extra.exec = value;
        report.push({ fate: 'kept', from: key, to: key, note: '' });
      } else drop(key, NOTES.shell);
      continue;
    }
    const read = readSetting(key, value, config);
    if (read) report.push({ fate: 'kept', from: key, to: key, note: '' });
    else drop(key, read === null ? 'aerofractal has no such setting.' : 'This value has a type aerofractal can’t read.');
  }
}

function addBinding(mode: Mode, binding: Binding): boolean {
  const chord = canonicalChord(binding.chord);
  if (mode.bindings.some((b) => canonicalChord(b.chord) === chord)) return false;
  mode.bindings.push(binding);
  return true;
}

function finish(config: KeyConfig, report: ReportLine[], options: MigrateOptions) {
  widenSeam(config, report);
  // translateCommand already drops these. This catches a path that forgets to go through it
  if (options.allowShell === false) {
    for (const mode of config.modes) mode.bindings = mode.bindings.filter((b) => !b.commands.some((c) => c.includes('exec-and-forget')));
  }
  let main = config.modes.find((m) => m.name === 'main');
  if (!main) {
    main = { name: 'main', bindings: [] };
    config.modes.unshift(main);
  }
  if (!config.modes.some((m) => m.name === 'frame')) {
    config.modes.push({ name: 'frame', bindings: [{ chord: 'esc', commands: ['mode main'] }] });
  }
  if (options.addCameraKeys === false) return;
  const hasViews = config.modes.some((m) => m.bindings.some((b) => b.commands.some((c) => c.startsWith('goto-view'))));
  for (const binding of structuredClone([...CAMERA_KEYS, ...(hasViews ? [] : VIEW_KEYS)])) {
    if (!addBinding(main, binding)) continue;
    report.push({
      fate: 'added',
      from: '',
      to: `${chordSymbols(binding.chord)}  ${binding.commands[0]}`,
      note: 'Keys for the camera and the Desktop, which other managers don’t have.',
    });
  }
}

function migrateToml(source: string, options: MigrateOptions): Migration {
  let root: Table;
  try {
    root = parse(source) as Table;
  } catch (e) {
    if (e instanceof TomlError) throw new MigrationError(`Line ${e.line}, column ${e.column}: this isn’t valid TOML.`);
    throw e;
  }
  if (!Object.keys(root).length) throw new MigrationError('There is nothing to read yet.');

  const config = defaultConfig();
  const report: ReportLine[] = [];
  const modes = Object.entries(isTable(root.mode) ? root.mode : {}).map(([name, mode]) => ({
    name,
    entries: isTable(mode) && isTable(mode.binding) ? Object.entries(mode.binding) : [],
  }));
  const ctx: Context = {
    slots: assignSlots(modes.flatMap((m) => m.entries.flatMap(([, v]) => asCommands(v) ?? []))),
    flattens: root['enable-normalization-flatten-containers'] !== false,
    allowShell: options.allowShell !== false,
    callback: false,
  };
  readSettings(root, config, ctx, report);

  config.modes = modes.map(({ name, entries }) => {
    const mode: Mode = { name, bindings: [] };
    for (const [rawChord, value] of entries) {
      const label = `${name === 'main' ? '' : `${name}: `}${rawChord}`;
      const commands = asCommands(value);
      const chord = canonicalChord(rawChord);
      if (!commands || !chord) {
        report.push({ fate: 'dropped', from: label, to: null, note: chord ? 'The command isn’t text.' : NOTES.badKey });
        continue;
      }
      if (!commands.length) continue;
      const to = translateList(label, commands, ctx, report);
      if (to.length && !addBinding(mode, { chord, commands: to })) {
        report[report.length - 1] = { fate: 'dropped', from: label, to: null, note: NOTES.taken };
      }
    }
    return mode;
  });
  finish(config, report, options);
  return { source: 'toml', config, report };
}

/* ---- yabai and skhd ---- */

const SKHD_MODS: Record<string, Modifier[]> = {
  alt: ['alt'],
  lalt: ['alt'],
  ralt: ['alt'],
  shift: ['shift'],
  lshift: ['shift'],
  rshift: ['shift'],
  cmd: ['cmd'],
  lcmd: ['cmd'],
  rcmd: ['cmd'],
  ctrl: ['ctrl'],
  lctrl: ['ctrl'],
  rctrl: ['ctrl'],
  hyper: ['cmd', 'alt', 'shift', 'ctrl'],
  meh: ['alt', 'shift', 'ctrl'],
};

/** skhd names and the macOS virtual key codes its docs tell people to use for punctuation */
const SKHD_KEYS: Record<string, string> = {
  return: 'enter',
  escape: 'esc',
  delete: 'forwardDelete',
  pageup: 'pageUp',
  pagedown: 'pageDown',
  '0x18': 'equal',
  '0x1b': 'minus',
  '0x1e': 'rightSquareBracket',
  '0x21': 'leftSquareBracket',
  '0x24': 'enter',
  '0x27': 'quote',
  '0x29': 'semicolon',
  '0x2a': 'backslash',
  '0x2b': 'comma',
  '0x2c': 'slash',
  '0x2f': 'period',
  '0x32': 'backtick',
};

const COMPASS: Record<string, string> = { west: 'left', east: 'right', north: 'up', south: 'down' };

function skhdChord(raw: string): string | null {
  const parts = raw.split('-').map((p) => p.trim());
  const key = parts.pop() ?? '';
  const mods = parts.join('+').split('+').map((m) => m.trim()).filter(Boolean).map((m) => SKHD_MODS[m]);
  const name = SKHD_KEYS[key.toLowerCase()] ?? key;
  return mods.every(Boolean) && isKey(name) ? makeChord(mods.flat(), name) : null;
}

function translateYabaiWindow(verb: string, arg: string, ctx: Context): Translated {
  const dir = COMPASS[arg];
  const display = dir ?? (/^(next|prev|\d+)$/.test(arg) ? arg : null);
  switch (verb) {
    case 'focus':
      if (dir) return kept(`focus ${dir}`);
      if (isRelative(arg)) return kept(`focus dfs-${arg}`);
      return arg === 'recent' ? kept('focus-back-and-forth') : dropped(NOTES.noYabai);
    case 'swap':
      return dir ? kept(`swap ${dir}`) : dropped(NOTES.noYabai);
    case 'warp':
      return dir ? changed(`move ${dir}`, 'Carries the window through the layout in that direction.') : dropped(NOTES.noYabai);
    case 'stack':
      return dropped('Hold one window over another to make a tab group.');
    case 'space': {
      const slot = ctx.slots.get(arg);
      return slot ? changed(`save-view ${slot}`, NOTES.saveView) : dropped(NOTES.oneTree);
    }
    case 'display':
      return display ? kept(`move-node-to-monitor ${display}`) : dropped(NOTES.noYabai);
    case 'close':
      return kept('close');
    case 'minimize':
      return kept('macos-native-minimize');
    case 'resize': {
      const edge = arg.match(/^(left|right|top|bottom):(-?\d+):(-?\d+)$/);
      if (!edge) return dropped(NOTES.noYabai);
      const width = edge[1] === 'left' || edge[1] === 'right';
      const outward = edge[1] === 'left' || edge[1] === 'top' ? -1 : 1;
      const grow = Number(width ? edge[2] : edge[3]) * outward;
      if (!grow) return dropped(NOTES.noYabai);
      const amount = `${grow > 0 ? '+' : '-'}${Math.abs(grow)}`;
      return changed(`resize ${width ? 'width' : 'height'} ${amount}`, 'Resizes the window. yabai moves one of its edges.');
    }
    case 'toggle':
      if (arg === 'float') return changed('layout floating tiling', 'Floats a docked window, or docks a floating one.');
      if (arg === 'zoom-fullscreen') return changed('zoom-in --window', NOTES.fullscreen);
      if (arg === 'zoom-parent') return changed('zoom-in', 'Steps the camera in by one level.');
      if (arg === 'split') return kept('layout horizontal vertical');
      if (arg === 'native-fullscreen') return kept('macos-native-fullscreen');
      return dropped(NOTES.noYabai);
    default:
      return dropped(NOTES.noYabai);
  }
}

function translateYabai(command: string, ctx: Context): Translated {
  const text = command.trim().replace(/^\S*\/yabai\b/, 'yabai').replaceAll(/["']/g, '');
  if (/^(yabai|skhd) --(restart-service|reload|start-service)/.test(text)) return changed('reload-config', 'Reloads the aerofractal config.');
  const call = text.match(/^yabai -m (\w+)\s.*?--([\w-]+)\s*(\S*)/);
  if (!call) {
    if (text.startsWith('yabai ')) return dropped(NOTES.noYabai);
    return ctx.allowShell ? kept(`exec-and-forget ${command.trim()}`) : dropped(NOTES.shell);
  }
  const [, domain, verb, arg] = call;
  if (domain === 'window') return translateYabaiWindow(verb, arg, ctx);
  if (domain === 'display' && verb === 'focus') {
    const display = COMPASS[arg] ?? (/^(next|prev|\d+)$/.test(arg) ? arg : null);
    return display ? kept(`focus-monitor ${display}`) : dropped(NOTES.noYabai);
  }
  if (domain !== 'space') return dropped(NOTES.noYabai);
  if (verb === 'balance') return kept('balance-sizes');
  if (verb === 'layout') {
    if (arg === 'stack') return changed('layout tabs', 'A stack is a tab group here.');
    if (arg === 'bsp') return changed('arrange', 'Docks every floating window.');
    if (arg === 'float') return changed('float-all', 'Puts every window back on the Desktop.');
  }
  if (verb !== 'focus') return dropped(NOTES.noYabai);
  if (arg === 'recent') return changed('zoom-back', NOTES.zoomBack);
  if (isRelative(arg)) return changed(`zoom-sibling --${arg}`, NOTES.sibling);
  const slot = ctx.slots.get(arg);
  return slot ? changed(`goto-view ${slot}`, NOTES.view) : dropped(NOTES.noSlot);
}

function translateAction(action: string, ctx: Context): Translated[] {
  const beyond = action.match(/^yabai -m window --focus (west|east|north|south)\s*\|\|\s*yabai -m display --focus \1$/);
  if (beyond) return [kept(`focus --boundaries all-monitors-outer-frame ${COMPASS[beyond[1]]}`)];
  if (!/\byabai -m/.test(action)) return [translateYabai(action, ctx)];
  const parts = splitShell(action);
  const fallback = parts.indexOf('||');
  const results = (fallback === -1 ? parts : parts.slice(0, fallback))
    .filter((part, i) => i % 2 === 0 && part.trim())
    .map((part) => translateYabai(part, ctx));
  // `--space 2; --focus 2` follows a window to its space. Saving a view already leaves you there
  return results.filter((r, i) => !(r.to?.startsWith('goto-view') && results[i - 1]?.to === r.to.replace('goto', 'save')));
}

const YABAI_PADDING: Record<string, 'left' | 'right' | 'top' | 'bottom'> = {
  left_padding: 'left',
  right_padding: 'right',
  top_padding: 'top',
  bottom_padding: 'bottom',
};

function readYabaiSettings(line: string, config: KeyConfig, report: ReportLine[]) {
  const words = line.replace(/^yabai -m config\s+(--space \S+\s+)?/, '').split(/\s+/);
  for (let i = 0; i + 1 < words.length; i += 2) {
    const [key, value] = [words[i], words[i + 1]];
    const from = `${key} ${value}`;
    const points = Number.parseInt(value, 10);
    const side = YABAI_PADDING[key];
    if (key === 'window_gap' && points >= 0) {
      config.gaps.innerH = points;
      config.gaps.innerV = points;
      report.push({ fate: 'kept', from, to: `gaps.inner = ${points}`, note: '' });
    } else if (side && points >= 0) {
      config.gaps[side] = points;
      report.push({ fate: 'kept', from, to: `gaps.outer.${side} = ${points}`, note: '' });
    } else if (key === 'focus_follows_mouse') {
      config.focusFollowsMouse = value !== 'off';
      report.push({ fate: 'kept', from, to: `focus-follows-mouse.enabled = ${value !== 'off'}`, note: '' });
    } else {
      report.push({ fate: 'dropped', from, to: null, note: 'aerofractal has no setting for this.' });
    }
  }
}

const HOTKEY = /^(?:([\w\s,]+?)\s*<\s*)?((?:[\w+\s]+?-\s*)?\w+)\s*(?:->\s*)?([:;])\s*(.+)$/;

function migrateSkhd(source: string, options: MigrateOptions): Migration {
  const config: KeyConfig = { ...defaultConfig(), modes: [{ name: 'main', bindings: [] }] };
  const report: ReportLine[] = [];
  const ctx: Context = {
    slots: new Map([1, 2, 3, 4, 5, 6, 7, 8, 9].map((n) => [String(n), n])),
    flattens: true,
    allowShell: options.allowShell !== false,
    callback: false,
  };
  const modeId = (name: string) => (name === 'default' ? 'main' : name);
  const modeNamed = (name: string) => {
    let mode = config.modes.find((m) => m.name === modeId(name));
    if (!mode) {
      mode = { name: modeId(name), bindings: [] };
      config.modes.push(mode);
    }
    return mode;
  };

  for (const raw of source.replaceAll(/\\[ \t]*\n\s*/g, ' ').split('\n')) {
    const line = raw.trim();
    if (!line || line.startsWith('#')) continue;
    const drop = (note: string) => report.push({ fate: 'dropped', from: line, to: null, note });
    const declared = line.match(/^::\s*(\w+)/);
    if (declared) modeNamed(declared[1]);
    else if (/^yabai -m config\b/.test(line)) readYabaiSettings(line, config, report);
    else if (/^yabai -m rule\b/.test(line)) drop(/manage=off/.test(line) ? NOTES.floats : 'Write window rules as on-window-detected.');
    else {
      const hotkey = line.match(HOTKEY);
      if (!hotkey) {
        drop('This line isn’t a key binding.');
        continue;
      }
      const [, modes, rawKey, kind, rawAction] = hotkey;
      const chord = skhdChord(rawKey);
      if (!chord) {
        drop(NOTES.badKey);
        continue;
      }
      const action = rawAction.trim();
      // Anything after the name would be written into the config as more commands
      if (kind === ';' && !/^\w+$/.test(action)) {
        drop('This line isn’t a key binding.');
        continue;
      }
      const { to, fate, note } = outcome(kind === ';' ? [kept(`mode ${modeId(action)}`)] : translateAction(action, ctx));
      const added = (modes?.split(',') ?? ['main']).map((m) => to.length > 0 && addBinding(modeNamed(m.trim()), { chord, commands: to }));
      if (to.length && !added.some(Boolean)) drop(NOTES.taken);
      else report.push({ fate, from: line, to: to.length ? to.join(', ') : null, note });
    }
  }
  if (!report.length) throw new MigrationError('There is nothing to read yet. Lines that start with # are skipped.');
  finish(config, report, options);
  return { source: 'skhd', config, report };
}

export function migrate(source: string, options: MigrateOptions = {}): Migration {
  if (source.length > MAX_SOURCE_LENGTH) throw new MigrationError('This file is too long to be a config.');
  const live = source.split('\n').filter((l) => l.trim() && !l.trim().startsWith('#'));
  const isSkhd = live.some((l) => /^\s*(yabai -m |::\s*\w)/.test(l) || HOTKEY.test(l.trim())) && !live.some((l) => /^\s*\[.+\]\s*(#.*)?$/.test(l));
  return isSkhd ? migrateSkhd(source, options) : migrateToml(source, options);
}

export interface ReportGroup {
  fate: Fate;
  note: string;
  lines: ReportLine[];
}

/** Same outcome for the same reason is one entry. What needs reading comes first, the largest entries on top */
export function groupReport(report: ReportLine[]): ReportGroup[] {
  const groups = new Map<string, ReportGroup>();
  for (const line of report) {
    const key = `${line.fate}|${line.note}`;
    const group = groups.get(key) ?? { fate: line.fate, note: line.note, lines: [] };
    group.lines.push(line);
    groups.set(key, group);
  }
  const order: Fate[] = ['changed', 'dropped', 'added', 'kept'];
  return [...groups.values()].sort((a, b) => order.indexOf(a.fate) - order.indexOf(b.fate) || b.lines.length - a.lines.length);
}
