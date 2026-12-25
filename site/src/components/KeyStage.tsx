import React, { useEffect, useMemo, useRef, useState } from 'react';
import { AppContent, AppIcon } from './AppWindow';
import Wallpaper from './Wallpaper';
import { computeLayout } from '../engine/fractalLayout';
import { chordFromEvent, chordSymbols, keySymbol, makeChord, modSymbols, modsFromEvent, MODIFIERS, parseChord, presetKey, type Modifier } from '../keys/chord';
import { findBinding, parseCommands, unknownCommands, type KeyConfig } from '../keys/config';
import { createSim, focusWindow, metricsFor, runCommands, shortLabel } from '../keys/simulate';

type Cap = { key: string; units?: number } | { mod: Modifier; units?: number } | { blank: string; units: number };

const keys = (names: string): Cap[] => names.split(' ').map((key) => ({ key }));

/** An ANSI Mac keyboard without its function row, named by what a QWERTY board prints */
const ROWS: Cap[][] = [
  [{ key: 'esc' }, ...keys('backtick 1 2 3 4 5 6 7 8 9 0 minus equal'), { key: 'backspace', units: 1.4 }],
  [{ key: 'tab', units: 1.5 }, ...keys('q w e r t y u i o p leftSquareBracket rightSquareBracket'), { key: 'backslash', units: 1.5 }],
  [{ blank: '⇪', units: 1.75 }, ...keys('a s d f g h j k l semicolon quote'), { key: 'enter', units: 2.25 }],
  [{ mod: 'shift', units: 2.25 }, ...keys('z x c v b n m comma period slash'), { mod: 'shift', units: 1.75 }, { key: 'up' }],
  [
    { mod: 'ctrl', units: 1.25 },
    { mod: 'alt', units: 1.25 },
    { mod: 'cmd', units: 1.5 },
    { key: 'space', units: 5 },
    { mod: 'cmd', units: 1.5 },
    { mod: 'alt', units: 1.25 },
    ...keys('left down right'),
  ],
];

const MOD_NAMES: Record<Modifier, string> = { ctrl: 'control', alt: 'option', shift: 'shift', cmd: 'command' };
const isCamera = (command: string) => /^(zoom-|goto-view|save-view)/.test(command);
const layerId = (mods: readonly Modifier[]) => MODIFIERS.filter((m) => mods.includes(m)).join('-');

/** What the demo run presses, as far as the config has keys for it */
const DEMO = [
  'focus right',
  'focus right',
  'move left',
  'swap left',
  'focus left',
  'layout tabs tiles',
  'zoom-in',
  'zoom-sibling --next',
  'zoom-in --window',
  'zoom-reset',
  'split-finder',
  'desktop toggle',
  'balance-sizes',
  'desktop toggle',
  'zoom-reset',
];

const SUGGESTIONS = [
  ...['focus', 'move', 'swap', 'join-with'].flatMap((c) => ['left', 'down', 'up', 'right'].map((d) => `${c} ${d}`)),
  'resize smart +50',
  'resize smart -50',
  'layout tabs tiles',
  'layout floating tiling',
  'layout horizontal vertical',
  'zoom-in',
  'zoom-out',
  'zoom-in --window',
  'zoom-reset',
  'zoom-back',
  'goto-view 1',
  'save-view 1',
  'arrange',
  'float-all',
  'balance-sizes',
  'desktop toggle',
  'split-finder',
  'close',
  'reload-config',
  'exec-and-forget open -a Terminal',
];

interface Props {
  config: KeyConfig;
  /** Turns on key editing. `commands` is null when the key is cleared */
  onEditKey?: (mode: string, chord: string, commands: string[] | null) => void;
}

export default function KeyStage({ config, onEditKey }: Props) {
  const rootRef = useRef<HTMLDivElement | null>(null);
  const stageRef = useRef<HTMLDivElement | null>(null);
  const flashTimer = useRef(0);
  const [size, setSize] = useState({ w: 1296, h: 400 });
  const [settled, setSettled] = useState(false);
  const [sim, setSim] = useState(createSim);
  const [echo, setEcho] = useState<{ chord: string; command: string; note: string } | null>(null);
  const [flashed, setFlashed] = useState<string | null>(null);
  const [held, setHeld] = useState<Modifier[]>([]);
  const [picked, setPicked] = useState<Modifier[] | null>(null);
  const [listening, setListening] = useState(false);
  const [demo, setDemo] = useState<number | null>(null);
  const [editing, setEditing] = useState(false);
  const [draft, setDraft] = useState<{ chord: string; command: string; error: string } | null>(null);

  useEffect(() => {
    const el = stageRef.current;
    if (!el) return;
    const observer = new ResizeObserver(() => {
      if (el.clientWidth > 0) setSize({ w: el.clientWidth, h: el.clientHeight });
    });
    observer.observe(el);
    const timer = window.setTimeout(() => setSettled(true), 120);
    return () => {
      observer.disconnect();
      window.clearTimeout(timer);
      window.clearTimeout(flashTimer.current);
    };
  }, []);

  const viewport = useMemo(() => ({ x: 0, y: 0, w: size.w, h: size.h }), [size]);
  const layout = useMemo(() => computeLayout(sim.wb, viewport, metricsFor(config, viewport.w)), [sim.wb, viewport, config]);
  const focused = layout.windows.find((w) => w.window.id === sim.wb.focusedWindowId)?.window;

  const modeName = config.modes.some((m) => m.name === sim.mode) ? sim.mode : 'main';
  const layers = useMemo(() => {
    const found = new Map<string, { mods: Modifier[]; count: number }>();
    for (const { chord } of config.modes.find((m) => m.name === modeName)?.bindings ?? []) {
      const mods = parseChord(chord)?.mods;
      if (!mods) continue;
      const layer = found.get(layerId(mods)) ?? { mods, count: 0 };
      layer.count += 1;
      found.set(layerId(mods), layer);
    }
    return [...found.values()].sort((a, b) => a.mods.length - b.mods.length || b.count - a.count);
  }, [config, modeName]);
  const layer = held.length ? held : (picked ?? layers[0]?.mods ?? []);

  const press = (chord: string): boolean => {
    const binding = findBinding(config, modeName, chord);
    if (!binding) return false;
    const result = runCommands({ ...sim, mode: modeName }, binding.commands, { config, viewport });
    setSim(result.sim);
    if (result.sim.mode !== modeName) setPicked(null);
    setEcho({ chord, command: binding.commands.join(', '), note: result.note });
    setFlashed(chord);
    window.clearTimeout(flashTimer.current);
    flashTimer.current = window.setTimeout(() => setFlashed(null), 260);
    return true;
  };

  const demoChords = useMemo(
    () => DEMO.flatMap((c) => config.modes.find((m) => m.name === 'main')?.bindings.find((b) => b.commands.length === 1 && b.commands[0] === c)?.chord ?? []),
    [config],
  );

  useEffect(() => {
    if (demo === null) return;
    const chord = demoChords[demo];
    const timer = window.setTimeout(
      () => {
        if (!chord) return setDemo(null);
        setPicked(parseChord(chord)?.mods ?? null);
        press(chord);
        setDemo(demo + 1);
      },
      demo === 0 ? 0 : Math.max(1150, config.stageMs + 500),
    );
    return () => window.clearTimeout(timer);
    // Each step moves `demo` on, so the next run sees the state this one left
    // oxlint-disable-next-line react-hooks/exhaustive-deps
  }, [demo]);

  const reset = () => {
    setSim(createSim());
    setEcho(null);
    setPicked(null);
    setDemo(null);
  };

  const onKeyDown = (e: React.KeyboardEvent) => {
    if ((e.target as HTMLElement).tagName === 'INPUT') return;
    setHeld(modsFromEvent(e));
    // ⌘ chords belong to the browser and the Mac
    if (e.metaKey || editing) return;
    const chord = chordFromEvent(e, config.keyPreset);
    if (chord && findBinding(config, modeName, chord)) {
      e.preventDefault();
      setDemo(null);
      press(chord);
    }
  };

  const onCap = (chord: string) => {
    setDemo(null);
    if (editing) {
      setDraft({ chord, command: findBinding(config, modeName, chord)?.commands.join('; ') ?? '', error: '' });
      return;
    }
    press(chord);
    rootRef.current?.focus({ preventScroll: true });
  };

  const saveDraft = (e: React.SyntheticEvent) => {
    e.preventDefault();
    if (!draft) return;
    const commands = parseCommands(draft.command);
    const [unknown] = unknownCommands(commands);
    if (unknown || !commands.length) {
      setDraft({ ...draft, error: unknown ? `aerofractal has no ${unknown} command.` : 'Type a command, or clear the key.' });
      return;
    }
    onEditKey?.(modeName, draft.chord, commands);
    setDraft(null);
  };

  const moveClass = settled ? 'stage-move' : '';
  const place = (r: { x: number; y: number; w: number; h: number }) => ({ transform: `translate3d(${r.x}px, ${r.y}px, 0)`, width: r.w, height: r.h });

  const capFor = (qwertyKey: string) => {
    const key = presetKey(qwertyKey, config.keyPreset);
    const chord = makeChord(layer, key);
    return { key, chord, binding: findBinding(config, modeName, chord) };
  };
  const bound = ROWS.flat().flatMap((cap) => {
    const found = 'key' in cap ? capFor(cap.key) : null;
    return found?.binding ? [{ ...found, binding: found.binding }] : [];
  });
  // Nine view keys would push the ones worth trying first off a phone's screen
  const isView = (b: { binding: { commands: string[] } }) => Number(/^(goto|save)-view/.test(b.binding.commands[0]));
  const keypad = [...bound].sort((a, b) => isView(a) - isView(b));

  return (
    <div
      ref={rootRef}
      tabIndex={0}
      role="group"
      aria-label="Key simulator. Press the keys of this config and the windows follow."
      className="keystage"
      onKeyDown={onKeyDown}
      onKeyUp={(e) => setHeld(modsFromEvent(e))}
      onFocus={() => setListening(true)}
      onBlur={(e) => {
        if (e.currentTarget.contains(e.relatedTarget)) return;
        setListening(false);
        setHeld([]);
      }}
    >
      <div className="display keystage-display rounded-[18px]" style={{ '--stage-ms': `${config.stageEnabled ? config.stageMs : 0}ms` } as React.CSSProperties}>
        <Wallpaper />
        <div className="mac-menubar">
          <span className="font-bold">{focused?.app ?? 'Finder'}</span>
          <span className="flex min-w-0 items-center gap-1.5">
            <span className="h-2.5 w-3.5 shrink-0 rounded-[3px] border-2 border-[var(--camera)]" aria-hidden="true" />
            <span className="truncate">In: {layout.cameraLabel}</span>
          </span>
        </div>
        <div ref={stageRef} className="keystage-screen" data-settled={settled}>
          {layout.desktopRect && (
            <div className={`desktop-tile ${moveClass}`} style={place(layout.desktopRect)}>
              <span>Desktop</span>
            </div>
          )}
          {layout.windows.map((item) => {
            const { id, app, title, accent } = item.window;
            return (
              <React.Fragment key={id}>
                {item.tabStripRect && item.tabs && !item.isParked && (
                  <div className={`tabstrip ${moveClass}`} style={place(item.tabStripRect)}>
                    {item.tabs.map((tab) => (
                      <button key={tab.id} type="button" tabIndex={-1} className="tab cursor-pointer" data-active={tab.active} aria-pressed={tab.active} onClick={() => setSim(focusWindow(sim, tab.id))}>
                        <span className="h-2 w-2 shrink-0 rounded-[3px]" style={{ backgroundColor: tab.accent }} />
                        <span className="truncate">{tab.app}</span>
                      </button>
                    ))}
                  </div>
                )}
                <div
                  className={`win ${moveClass}`}
                  data-window={id}
                  data-focused={sim.wb.focusedWindowId === id}
                  data-float={item.isFloat}
                  data-tabbed={Boolean(item.tabStripRect)}
                  inert={item.isParked}
                  onClick={() => setSim(focusWindow(sim, id))}
                  style={{
                    ...place(item.rect),
                    zIndex: item.isFloat ? 20 : 10,
                    opacity: item.isParked ? 0 : 1,
                    backgroundColor: item.isCollapsed ? accent : undefined,
                  }}
                >
                  {item.isCollapsed ? (
                    <div className="win-icon">
                      <AppIcon id={id} color={accent} size={38} />
                    </div>
                  ) : (
                    <div className="win-frame">
                      <div className="win-bar">
                        <div className="win-lights">
                          <i />
                          <i />
                          <i />
                        </div>
                        <span className="win-title">
                          {app}
                          <span> {title}</span>
                        </span>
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
        </div>
      </div>

      <div className="keystage-bar">
        <p role="status" className="keystage-echo">
          {echo ? (
            <>
              <span className="kbd-key">{chordSymbols(echo.chord)}</span>
              <code>{echo.command}</code>
              <span>{echo.note}</span>
            </>
          ) : (
            <span>{listening ? 'Press a key that has a label below.' : 'Click a key below, or click the desktop and use your own keyboard.'}</span>
          )}
        </p>
        <div className="flex flex-wrap gap-2">
          {demoChords.length > 2 && (
            <button type="button" className="control" aria-pressed={demo !== null} onClick={() => setDemo(demo === null ? 0 : null)}>
              {demo === null ? 'Watch it run' : 'Stop'}
            </button>
          )}
          <button type="button" className="control" onClick={reset}>
            Start over
          </button>
        </div>
      </div>

      <div className="keystage-board">
        <div className="keystage-layers">
          <span className="keystage-mode">{modeName === 'main' ? 'Hold' : `In ${modeName} mode, press`}</span>
          {layers.map(({ mods, count }) => (
            <button key={layerId(mods)} type="button" className="control" aria-pressed={layerId(mods) === layerId(layer)} onClick={() => setPicked(mods)}>
              {mods.length ? modSymbols(mods) : 'No modifier'} <span className="keystage-count">{count}</span>
            </button>
          ))}
          {onEditKey && (
            <button
              type="button"
              className="control sm:ml-auto"
              aria-pressed={editing}
              onClick={() => {
                setDemo(null);
                setEditing(!editing);
                setDraft(null);
              }}
            >
              {editing ? 'Done editing' : 'Edit keys'}
            </button>
          )}
        </div>

        {editing && (
          <form className="keystage-editor" onSubmit={saveDraft}>
            {draft ? (
              <>
                <span className="kbd-key">{chordSymbols(draft.chord)}</span>
                <label className="sr-only" htmlFor="key-command">
                  Command for {chordSymbols(draft.chord)}
                </label>
                <input
                  id="key-command"
                  className="field"
                  list="key-commands"
                  autoComplete="off"
                  spellCheck={false}
                  autoFocus
                  placeholder="focus left"
                  value={draft.command}
                  aria-invalid={Boolean(draft.error)}
                  aria-describedby={draft.error ? 'key-command-error' : undefined}
                  onChange={(e) => setDraft({ ...draft, command: e.target.value, error: '' })}
                />
                <datalist id="key-commands">
                  {SUGGESTIONS.map((s) => (
                    <option key={s} value={s} />
                  ))}
                </datalist>
                <button type="submit" className="control">
                  Save key
                </button>
                {findBinding(config, modeName, draft.chord) && (
                  <button
                    type="button"
                    className="control"
                    onClick={() => {
                      onEditKey?.(modeName, draft.chord, null);
                      setDraft(null);
                    }}
                  >
                    Clear key
                  </button>
                )}
                {draft.error && (
                  <span id="key-command-error" role="alert" className="text-[0.9375rem] text-[var(--camera-text)]">
                    {draft.error}
                  </span>
                )}
              </>
            ) : (
              <span>Pick modifiers, then click the key you want to change.</span>
            )}
          </form>
        )}

        {/* Pointer targets only. From a keyboard you press the real keys */}
        <div className="keyboard" data-editing={editing}>
          {ROWS.map((row, r) => (
            <div key={r} className="keyboard-row">
              {row.map((cap, i) => {
                const style = { flexGrow: cap.units ?? 1, flexBasis: `${(cap.units ?? 1) * 10}px` };
                if ('blank' in cap) return <span key={cap.blank} className="cap" style={style} aria-hidden="true"><b>{cap.blank}</b></span>;
                if ('mod' in cap) {
                  const on = layer.includes(cap.mod);
                  return (
                    <button
                      key={`${cap.mod}-${i}`}
                      type="button"
                      tabIndex={-1}
                      className="cap cap-mod"
                      style={style}
                      aria-pressed={on}
                      onClick={() => setPicked(on ? layer.filter((m) => m !== cap.mod) : [...layer, cap.mod])}
                    >
                      <b>{modSymbols([cap.mod])}</b>
                      <span>{MOD_NAMES[cap.mod]}</span>
                    </button>
                  );
                }
                const { key, chord, binding } = capFor(cap.key);
                return (
                  <button
                    key={cap.key}
                    type="button"
                    tabIndex={-1}
                    className="cap"
                    style={style}
                    disabled={!binding && !editing}
                    data-bound={Boolean(binding)}
                    data-camera={Boolean(binding && isCamera(binding.commands[0]))}
                    data-down={flashed === chord || draft?.chord === chord}
                    aria-label={binding ? `${chordSymbols(chord)}, ${binding.commands.join(', ')}` : chordSymbols(chord)}
                    title={binding?.commands.join(', ')}
                    onClick={() => onCap(chord)}
                  >
                    <b>{keySymbol(key)}</b>
                    <span>{binding ? shortLabel(binding.commands) : ''}</span>
                  </button>
                );
              })}
            </div>
          ))}
        </div>

        {/* A phone has no room for a keyboard, so it gets the keys that do something */}
        <div className="keypad">
          {keypad.map(({ chord, binding }) => (
            <button
              key={chord}
              type="button"
              className="cap"
              data-bound="true"
              data-camera={isCamera(binding.commands[0])}
              data-down={flashed === chord || draft?.chord === chord}
              onClick={() => onCap(chord)}
            >
              <b>{chordSymbols(chord)}</b>
              <span>{shortLabel(binding.commands)}</span>
            </button>
          ))}
          {keypad.length === 0 && <p className="col-span-full">No keys with these modifiers.</p>}
        </div>
      </div>
    </div>
  );
}
