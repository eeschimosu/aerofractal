import { describe, expect, it } from 'vitest';
import { parse } from 'smol-toml';
import { canonicalChord, chordFromEvent, chordSymbols } from './chord';
import { COMMAND_NAMES, defaultConfig, findBinding, parseCommands, unknownCommands } from './config';
import { groupReport, migrate, MigrationError, type Migration } from './migrate';
import { createSim, metricsFor, runCommands, shortLabel, type Sim } from './simulate';
import { computeLayout } from '../engine/fractalLayout';
import { writeToml } from './write';
import { packConfig, unpackConfig } from './share';
import AEROSPACE from './samples/aerospace.toml?raw';
import SKHD from './samples/skhd.txt?raw';
import SHIPPED from '../../../docs/config-examples/default-config.toml?raw';
import COMMAND_MANIFEST from '../../../Sources/Common/cmdArgs/cmdArgsManifest.swift?raw';


const viewport = { x: 0, y: 0, w: 1440, h: 810 };

const command = (m: Migration, chord: string, mode = 'main') => findBinding(m.config, mode, chord)?.commands;
const fateOf = (m: Migration, start: string) => m.report.find((l) => l.from.startsWith(start))?.fate;

/** A config in the spirit of real dotfiles: per-display gaps, rules, nested quotes, dvorak, a named workspace */
const DOTFILES = `
config-version = 2
after-startup-command = ['exec-and-forget borders active_color=0xffe1e3e4 width=5.0']
exec-on-workspace-change = ['/bin/bash', '-c', 'sketchybar --trigger change']
key-mapping.preset = 'dvorak'
key-mapping.key-notation-to-key-code.unicorn = 'u'
accordion-padding = 30
[gaps]
inner.horizontal = 8
inner.vertical = 8
outer.top = [{ monitor.main = 16 }, { monitor."built-in.*" = 32 }, 24]
[exec.env-vars]
PATH = '/opt/homebrew/bin:\${PATH}'
[[on-window-detected]]
if.app-id = 'com.apple.finder'
run = 'layout floating'
[[on-window-detected]]
if.app-id = 'com.tinyspeck.slackmacgap'
run = 'move-node-to-workspace S'
[mode.main.binding]
alt-enter = '''exec-and-forget osascript -e 'tell application "Terminal" to activate' '''
shift-alt-h = 'move left'
alt-s = 'workspace S'
alt-w = 'workspace web'
alt-f = 'fullscreen'
alt-u = 'workspace-back-and-forth'
alt-n = 'workspace --wrap-around next'
alt-o = 'focus right || focus-monitor right'
alt-p = 'fullscreen; focus left'
alt-comma = 'layout accordion horizontal vertical'
alt-v = 'split vertical'
alt-q = []
alt-r = 'mode resize'
[mode.resize.binding]
h = 'resize width -50'
esc = 'mode main'
`;

describe('config migration', () => {
  it.each([
    ['default', () => writeToml(defaultConfig())],
    ['aerospace', () => writeToml(migrate(AEROSPACE).config)],
    ['skhd', () => writeToml(migrate(SKHD).config)],
    ['dotfiles', () => writeToml(migrate(DOTFILES).config)],
  ])('writes the %s config that ConfigTest.swift feeds to the app’s own parser', async (name, build) => {
    const toml = build();
    expect(() => parse(toml)).not.toThrow();
    await expect(toml).toMatchFileSnapshot(`./__fixtures__/${name}.toml`);
  });

  it('matches the keys in docs/config-examples/default-config.toml', () => {
    const shipped = migrate(SHIPPED, { addCameraKeys: false });
    const sort = (m: Migration['config']) => m.modes.map((x) => ({ ...x, bindings: [...x.bindings].sort((a, b) => a.chord.localeCompare(b.chord)) }));
    expect(sort(shipped.config)).toEqual(sort(defaultConfig()));
    expect(shipped.report.every((l) => l.fate === 'kept')).toBe(true);
    expect({ ...shipped.config, modes: [], extra: {} }).toEqual({ ...defaultConfig(), modes: [], extra: {} });
  });

  it('turns AeroSpace workspaces into views and keeps focus, move, resize and modes', () => {
    const m = migrate(AEROSPACE);
    expect(command(m, 'alt-h')).toEqual(['focus left']);
    expect(command(m, 'alt-shift-l')).toEqual(['move right']);
    expect(command(m, 'alt-3')).toEqual(['goto-view 3']);
    expect(command(m, 'alt-shift-3')).toEqual(['save-view 3']);
    expect(command(m, 'alt-tab')).toEqual(['zoom-back']);
    expect(command(m, 'alt-comma')).toEqual(['layout tabs tiles']);
    expect(command(m, 'alt-b')).toBeUndefined();
    expect(command(m, 'alt-shift-h', 'service')).toEqual(['join-with left', 'mode main']);
    expect(command(m, 'alt-ctrl-space')).toEqual(['zoom-reset']);
    expect(fateOf(m, 'persistent-workspaces')).toBe('dropped');
    // A 0 pt gap would leave nothing to drag
    expect(m.config.gaps.innerH).toBe(10);
  });

  it('reads real-world dotfiles', () => {
    const m = migrate(DOTFILES);
    expect(command(m, 'alt-shift-h')).toEqual(['move left']);
    expect(command(m, 'alt-s')).toEqual(['goto-view 1']);
    expect(command(m, 'alt-w')).toEqual(['goto-view 2']);
    expect(command(m, 'alt-f')).toEqual(['zoom-in --window']);
    expect(command(m, 'alt-n')).toEqual(['zoom-sibling --next']);
    expect(command(m, 'alt-o')).toEqual(['focus right || focus-monitor right']);
    expect(command(m, 'alt-p')).toEqual(['zoom-in --window; focus left']);
    expect(command(m, 'alt-v')).toBeUndefined();
    expect(m.config.extra['on-window-detected']).toHaveLength(1);
    expect(m.config.gaps.top).toHaveLength(3);
    expect(m.config.keyPreset).toBe('dvorak');
  });

  it('never carries shell commands out of a shared link', () => {
    const toml = writeToml(migrate(DOTFILES, { allowShell: false }).config);
    expect(toml).not.toMatch(/exec|osascript|borders|homebrew/);
    const skhd = writeToml(migrate(SKHD, { allowShell: false }).config);
    expect(skhd).not.toMatch(/exec|Ghostty/);
    const hidden = "[mode.main.binding]\nalt-a = 'focus left; exec-and-forget rm x'\nalt-b = '  exec-and-forget rm x'\nalt-c = 'eval exec-and-forget rm x'\nalt-d = 'focus \"; exec-and-forget rm x; \"'";
    expect(writeToml(migrate(hidden, { allowShell: false }).config)).not.toMatch(/rm x/);
  });

  it('takes a mode name and nothing else after an skhd semicolon', () => {
    const source = 'alt - h ; main; exec-and-forget rm x\nalt - j ; main || exec-and-forget rm x\nalt - k ; resize';
    for (const allowShell of [true, false]) {
      const m = migrate(source, { allowShell });
      expect(writeToml(m.config)).not.toMatch(/exec-and-forget|rm x/);
      expect(command(m, 'alt-k')).toEqual(['mode resize']);
      expect(m.report.filter((l) => l.fate === 'dropped')).toHaveLength(2);
    }
  });

  it('converts yabai and skhd', () => {
    const m = migrate(SKHD);
    expect(m.source).toBe('skhd');
    expect(command(m, 'alt-l')).toEqual(['focus right']);
    expect(command(m, 'alt-shift-k')).toEqual(['swap up']);
    expect(command(m, 'alt-shift-a')).toEqual(['resize width +40']);
    expect(command(m, 'alt-shift-d')).toEqual(['resize width -40']);
    expect(command(m, 'alt-shift-2')).toEqual(['save-view 2']);
    expect(command(m, 'alt-enter')).toEqual(['exec-and-forget open -na Ghostty']);
    expect(m.config.gaps).toEqual({ innerH: 12, innerV: 12, left: 12, right: 12, top: 12, bottom: 12 });
  });

  it('reads skhd modes, key codes and display fallbacks', () => {
    const m = migrate(
      ':: resize @ : echo hi\nalt - r ; resize\nresize < h : yabai -m window --resize left:-20:0\nresize < escape ; default\n' +
        'hyper - 0x2F : yabai -m window --focus west || yabai -m display --focus west',
    );
    expect(command(m, 'alt-r')).toEqual(['mode resize']);
    expect(command(m, 'h', 'resize')).toEqual(['resize width +20']);
    expect(command(m, 'esc', 'resize')).toEqual(['mode main']);
    expect(command(m, 'alt-ctrl-cmd-shift-period')).toEqual(['focus --boundaries all-monitors-outer-frame left']);
  });

  it('says where the file is broken', () => {
    expect(() => migrate("alt-h = 'focus left'\nalt-j = focus")).toThrow(/Line 2/);
    expect(() => migrate('  \n# nothing')).toThrow(MigrationError);
  });

  it('reads its own output back unchanged', () => {
    const first = writeToml(migrate(DOTFILES).config);
    expect(writeToml(migrate(first).config)).toBe(first);
  });

  it('knows the commands the app knows', () => {
    const manifest = COMMAND_MANIFEST.split('func initSubcommands')[0];
    const cases = [...manifest.matchAll(/^ {4}case (\w+)(?: = "([\w-]+)")?$/gm)].map((m) => m[2] ?? m[1]);
    expect([...COMMAND_NAMES].sort()).toEqual(cases.filter((c) => c !== 'eval' && c !== 'subscribe').sort());
  });

  it('groups the report with changes first', () => {
    const groups = groupReport(migrate(AEROSPACE).report);
    expect(groups[0].fate).toBe('changed');
    expect(groups.at(-1)?.fate).toBe('kept');
  });
});

describe('config links', () => {
  it('carries a config in the link and back', async () => {
    const toml = writeToml(migrate(AEROSPACE).config);
    const hash = await packConfig(toml);
    expect(hash).toMatch(/^#c=[\w-]+$/);
    expect(hash.length).toBeLessThan(2000);
    expect(await unpackConfig(hash)).toBe(toml);
    expect(await unpackConfig('#report')).toBeNull();
  });

  it('refuses a link that unpacks into more than a config', async () => {
    await expect(unpackConfig(await packConfig('a'.repeat(5_000_000)))).rejects.toThrow(/more than a config/);
    await expect(unpackConfig('#c=nonsense')).rejects.toThrow();
  });
});

describe('chords', () => {
  const event = (code: string, mods: Partial<Record<'altKey' | 'ctrlKey' | 'metaKey' | 'shiftKey', boolean>> = {}) => ({
    code,
    altKey: false,
    ctrlKey: false,
    metaKey: false,
    shiftKey: false,
    ...mods,
  });

  it('reads the physical key, so ⌥H is not ˙', () => {
    expect(chordFromEvent(event('KeyH', { altKey: true, shiftKey: true }), 'qwerty')).toBe('alt-shift-h');
    expect(chordFromEvent(event('KeyJ', { altKey: true }), 'dvorak')).toBe('alt-h');
    expect(chordFromEvent(event('KeyN', { altKey: true }), 'colemak')).toBe('alt-k');
  });

  it('normalizes and prints chords the way the menu bar does', () => {
    expect(canonicalChord('shift-ctrl-alt-1')).toBe('alt-ctrl-shift-1');
    expect(canonicalChord('alt-nope')).toBeNull();
    expect(chordSymbols('alt-ctrl-shift-1')).toBe('⌃⌥⇧1');
  });
});

describe('key simulator', () => {
  const config = migrate(AEROSPACE).config;
  const ctx = { config, viewport };
  const press = (sim: Sim, ...commands: string[]) => commands.reduce((s, c) => runCommands(s, [c], ctx).sim, sim);
  const layout = (sim: Sim) => computeLayout(sim.wb, viewport, metricsFor(config, viewport.w));
  const rect = (sim: Sim, id: string) => layout(sim).windows.find((w) => w.window.id === id)!.rect;

  it('moves focus through tiles and floats, and stops at the edge', () => {
    const start = createSim();
    expect(press(start, 'focus right').wb.focusedWindowId).toBe('notes');
    expect(press(start, 'focus right', 'focus right').wb.focusedWindowId).toBe('finder');
    expect(press(start, 'focus down').wb.focusedWindowId).toBe('ghostty');
    expect(runCommands(start, ['focus left'], ctx).ok).toBe(false);
    expect(press(start, 'focus --boundaries-action wrap-around-the-workspace left').wb.focusedWindowId).toBe('finder');
  });

  it('moves a window out of its group, into the next one, and to an edge', () => {
    const out = press(createSim(), 'move right');
    expect(rect(out, 'chrome').h).toBeCloseTo(rect(out, 'finder').h);
    expect(rect(out, 'chrome').x).toBeGreaterThan(rect(out, 'ghostty').x);
    const top = press(createSim(), 'focus right', 'focus right', 'move up');
    expect(rect(top, 'finder').w).toBeCloseTo(1440);
    expect(rect(top, 'finder').y).toBeCloseTo(0);
  });

  it('refuses to move a floating window, then docks it', () => {
    const notes = press(createSim(), 'focus right');
    expect(runCommands(notes, ['move left'], ctx).ok).toBe(false);
    const docked = press(notes, 'layout floating tiling');
    expect(layout(docked).windows.find((w) => w.window.id === 'notes')!.isFloat).toBe(false);
    expect(layout(press(docked, 'layout floating tiling')).windows.find((w) => w.window.id === 'notes')!.isFloat).toBe(true);
  });

  it('resizes by points and keeps every tile usable', () => {
    const start = createSim();
    const wider = press(start, 'resize width +50');
    // Weights share the length with the gaps in it, so a window gains a little less than it asked for
    const gained = rect(wider, 'chrome').w - rect(start, 'chrome').w;
    expect(gained).toBeGreaterThan(48);
    expect(gained).toBeLessThanOrEqual(50);
    const max = press(start, 'resize width +5000');
    expect(rect(max, 'finder').w).toBeGreaterThan(110);
    expect(rect(press(max, 'balance-sizes'), 'finder').w).toBeCloseTo(rect(start, 'finder').w);
  });

  it('makes tabs out of a group but never out of the Desktop', () => {
    const tabs = press(createSim(), 'layout tabs tiles');
    expect(layout(tabs).windows.find((w) => w.window.id === 'ghostty')!.isParked).toBe(true);
    expect(runCommands(press(createSim(), 'focus right', 'focus right'), ['layout tabs'], ctx).ok).toBe(false);
  });

  it('saves a view and comes back to it', () => {
    const saved = press(createSim(), 'zoom-in', 'save-view 2', 'zoom-reset');
    expect(saved.wb.cameraNodeId).toBeNull();
    expect(press(saved, 'goto-view 2').wb.cameraNodeId).not.toBeNull();
    expect(runCommands(saved, ['goto-view 7'], ctx).note).toContain('⌥⇧7');
  });

  it('fills the screen with a window and goes back on the second press', () => {
    const filled = press(createSim(), 'zoom-in --window');
    expect(filled.wb.cameraNodeId).toBe('chrome');
    expect(press(filled, 'zoom-in --window').wb.cameraNodeId).toBeNull();
    // Focus that leaves the space widens the camera
    expect(press(filled, 'focus-back-and-forth').wb.cameraNodeId).toBeNull();
  });

  it('runs a mode and reports the command, not the way out', () => {
    const service = press(createSim(), 'mode service');
    expect(service.mode).toBe('service');
    const joined = runCommands(service, ['join-with right', 'mode main'], ctx);
    expect(joined.sim.mode).toBe('main');
    expect(joined.note).toContain('joined');
  });

  it('runs chains the way the app does', () => {
    const start = createSim();
    expect(press(start, 'focus left || focus right').wb.focusedWindowId).toBe('notes');
    expect(press(start, 'focus left && focus right').wb.focusedWindowId).toBe('chrome');
    expect(press(start, 'focus right; focus right').wb.focusedWindowId).toBe('finder');
    expect(shortLabel(['focus right || focus-monitor right'])).toBe('Focus →');
  });

  it('reads what someone types for a key', () => {
    expect(parseCommands('join-with left; mode main')).toEqual(['join-with left', 'mode main']);
    expect(parseCommands('focus left || focus-monitor left')).toEqual(['focus left || focus-monitor left']);
    expect(parseCommands('exec-and-forget say "a; b"; echo c; mode main')).toEqual(['exec-and-forget say "a; b"; echo c', 'mode main']);
    expect(parseCommands('  ')).toEqual([]);
    expect(unknownCommands(['focus left; workspace 1'])).toEqual(['workspace']);
  });

  it('survives every command in every order without losing a window', () => {
    const commands = config.modes.flatMap((m) => m.bindings.flatMap((b) => b.commands)).concat(['arrange', 'float-all', 'swap right', 'swap up', 'layout tiling', 'join-with up', 'zoom-sibling --next']);
    let seed = 7;
    let sim = createSim();
    for (let i = 0; i < 4000; i++) {
      seed = (seed * 1103515245 + 12345) % 2147483648;
      const next = commands[seed % commands.length];
      if (/^(close|split-finder)/.test(next)) continue;
      sim = runCommands(sim, [next], ctx).sim;
      const { windows } = layout(sim);
      expect(new Set(windows.map((w) => w.window.id)).size, next).toBe(4);
      expect(windows.every((w) => Number.isFinite(w.rect.x) && w.rect.w > 0 && w.rect.h > 0), next).toBe(true);
      expect(windows.some((w) => w.window.id === sim.wb.focusedWindowId), next).toBe(true);
    }
  });

  it('labels every default key in ten characters or fewer', () => {
    for (const b of [...config.modes, ...defaultConfig().modes].flatMap((m) => m.bindings)) {
      expect(shortLabel(b.commands).length, b.commands[0]).toBeLessThanOrEqual(10);
    }
  });
});
