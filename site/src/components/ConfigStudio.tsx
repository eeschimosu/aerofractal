import { useEffect, useMemo, useRef, useState } from 'react';
import KeyStage from './KeyStage';
import { canonicalChord } from '../keys/chord';
import { defaultConfig, gapPoints, type KeyConfig } from '../keys/config';
import { groupReport, migrate, MigrationError, type Fate, type MigrateOptions, type ReportLine } from '../keys/migrate';
import { packConfig, unpackConfig } from '../keys/share';
import { writeToml } from '../keys/write';
import aerospaceSample from '../keys/samples/aerospace.toml?raw';
import skhdSample from '../keys/samples/skhd.txt?raw';

type Source = 'aerospace' | 'yabai' | 'aerofractal' | 'yours' | 'link';

const SOURCES: { id: Source; label: string; about: string }[] = [
  { id: 'aerospace', label: 'AeroSpace', about: 'This is the config AeroSpace ships with.' },
  { id: 'yabai', label: 'yabai + skhd', about: 'This is a typical yabairc and skhdrc.' },
  { id: 'aerofractal', label: 'aerofractal', about: 'This is the config aerofractal ships with.' },
  { id: 'yours', label: 'Paste yours', about: 'This is your file.' },
];

const FATE_LABEL: Record<Fate, string> = { changed: 'Changed', dropped: 'Left out', added: 'Added', kept: 'Kept' };

interface Loaded {
  config: KeyConfig;
  report: ReportLine[];
}

const convert = (text: string, options?: MigrateOptions): Loaded => {
  const { config, report } = migrate(text, options);
  return { config, report };
};

function load(source: Source): Loaded {
  if (source === 'aerospace') return convert(aerospaceSample);
  if (source === 'yabai') return convert(skhdSample);
  return { config: defaultConfig(), report: [] };
}

function Slider({ label, unit, value, min, max, step = 1, onChange }: { label: string; unit: string; value: number; min: number; max: number; step?: number; onChange: (v: number) => void }) {
  return (
    <label className="grid gap-1">
      <span className="flex justify-between gap-3 text-[0.9375rem]">
        <span>{label}</span>
        <span className="text-[var(--text-2)] tabular-nums">
          {value} {unit}
        </span>
      </span>
      <input type="range" className="slider" min={min} max={max} step={step} value={value} onChange={(e) => onChange(Number(e.target.value))} />
    </label>
  );
}

function Check({ label, checked, onChange }: { label: string; checked: boolean; onChange: (v: boolean) => void }) {
  return (
    <label className="check">
      <input type="checkbox" checked={checked} onChange={(e) => onChange(e.target.checked)} />
      <span>{label}</span>
    </label>
  );
}

export default function ConfigStudio() {
  const [source, setSource] = useState<Source>('aerospace');
  const [loaded, setLoaded] = useState<Loaded>(() => load('aerospace'));
  const [text, setText] = useState('');
  const [error, setError] = useState('');
  const [done, setDone] = useState<'copy' | 'link' | 'fail' | null>(null);
  const doneTimer = useRef(0);

  const { config, report } = loaded;
  const toml = useMemo(() => writeToml(config), [config]);
  const groups = useMemo(() => groupReport(report), [report]);
  const count = (fate: Fate) => report.filter((l) => l.fate === fate).length;

  const read = (value: string, from: Source, options?: MigrateOptions) => {
    setError('');
    if (!value.trim()) return;
    try {
      setLoaded(convert(value, options));
      setSource(from);
    } catch (e) {
      if (!(e instanceof MigrationError)) throw e;
      setError(e.message);
    }
  };

  useEffect(() => {
    const fromLink = () =>
      unpackConfig(window.location.hash).then(
        (shared) => {
          if (shared) read(shared, 'link', { allowShell: false, addCameraKeys: false });
        },
        () => setError('The config in this link is damaged. Ask for the link again, or paste the file.'),
      );
    void fromLink();
    window.addEventListener('hashchange', fromLink);
    return () => {
      window.removeEventListener('hashchange', fromLink);
      window.clearTimeout(doneTimer.current);
    };
  }, []);

  const pick = (next: Source) => {
    setError('');
    setSource(next);
    if (next === 'yours') read(text, 'yours');
    else setLoaded(load(next));
    if (window.location.hash) window.history.replaceState(null, '', window.location.pathname);
  };

  const set = (change: Partial<KeyConfig>) => setLoaded((prev) => ({ ...prev, config: { ...prev.config, ...change } }));

  const editKey = (modeName: string, chord: string, commands: string[] | null) =>
    set({
      modes: config.modes.map((mode) => {
        if (mode.name !== modeName) return mode;
        const at = mode.bindings.findIndex((b) => canonicalChord(b.chord) === chord);
        const bindings = [...mode.bindings];
        if (commands === null) bindings.splice(at, 1);
        else bindings.splice(at === -1 ? bindings.length : at, at === -1 ? 0 : 1, { chord, commands });
        return { ...mode, bindings };
      }),
    });

  const finish = (what: 'copy' | 'link' | 'fail') => {
    setDone(what);
    window.clearTimeout(doneTimer.current);
    doneTimer.current = window.setTimeout(() => setDone(null), 2400);
  };

  const copy = (value: string, what: 'copy' | 'link') =>
    navigator.clipboard.writeText(value).then(
      () => finish(what),
      () => finish('fail'),
    );

  const copyLink = async () => {
    // Shell commands and their paths are nobody else's business, so they stay out of the link
    const shared = writeToml(migrate(toml, { allowShell: false, addCameraKeys: false }).config);
    const hash = await packConfig(shared);
    await copy(`${window.location.origin}${window.location.pathname}${hash}`, 'link');
  };

  const download = () => {
    const url = URL.createObjectURL(new Blob([toml], { type: 'application/toml' }));
    const a = document.createElement('a');
    a.href = url;
    a.download = 'aerofractal.toml';
    a.click();
    window.setTimeout(() => URL.revokeObjectURL(url), 1000);
  };

  const { gaps } = config;
  const outer = Math.max(...[gaps.left, gaps.right, gaps.top, gaps.bottom].map(gapPoints));
  const waiting = source === 'yours' && !text.trim();
  const about = error
    ? 'The desktop below still has the last config that worked.'
    : source === 'link' ? 'This config came in a link. Shell commands are left out of links.' : SOURCES.find((s) => s.id === source)?.about;

  return (
    <div>
      <div className="flex flex-col gap-3 md:flex-row md:items-center md:justify-between">
        <div className="seg flex-wrap self-start" role="group" aria-label="Where the keys come from">
          {SOURCES.map((s) => (
            <button key={s.id} type="button" aria-pressed={source === s.id} onClick={() => pick(s.id)}>
              {s.label}
            </button>
          ))}
        </div>
        <p role="status" className="text-[0.9375rem] leading-snug md:text-right">
          {waiting && !error ? 'Paste a file and the keys below become yours.' : about}
          {report.length > 0 && !waiting && !error && (
            <>
              {' '}
              {count('kept')} settings and keys kept, {count('changed')} changed,{' '}
              <a href="#report" className="link">
                {count('dropped')} left out
              </a>
              .
            </>
          )}
        </p>
      </div>

      {(source === 'yours' || error) && (
        <div className="panel mt-3.5 p-4 sm:p-5">
          <div className="flex flex-wrap items-center justify-between gap-3">
            <label htmlFor="your-config" className="font-semibold">
              aerospace.toml, skhdrc, yabairc or aerofractal.toml
            </label>
            <label className="control file-control">
              Choose a file
              <input
                type="file"
                className="sr-only"
                onChange={async (e) => {
                  const file = e.target.files?.[0];
                  e.target.value = '';
                  if (!file) return;
                  const value = file.size > 100_000 ? null : await file.text();
                  setSource('yours');
                  if (value === null) return setError('This file is too long to be a config.');
                  setText(value);
                  read(value, 'yours');
                }}
              />
            </label>
          </div>
          <textarea
            id="your-config"
            className="field mt-3 h-44 w-full resize-y font-mono text-[0.84rem] leading-[1.6]"
            spellCheck={false}
            autoCapitalize="off"
            autoCorrect="off"
            placeholder={"[mode.main.binding]\n    alt-h = 'focus left'"}
            value={text}
            aria-invalid={Boolean(error)}
            aria-describedby="your-config-note"
            onChange={(e) => {
              setText(e.target.value);
              read(e.target.value, 'yours');
            }}
          />
          <p id="your-config-note" role={error ? 'alert' : undefined} className={`mt-2 text-[0.9375rem] ${error ? 'font-medium text-[var(--camera-text)]' : ''}`}>
            {error || 'Your file is converted in this tab and never uploaded.'}
          </p>
        </div>
      )}

      <div className="mt-3.5">
        <KeyStage key={source} config={config} onEditKey={editKey} />
      </div>
      {source !== 'aerofractal' && (
        <p className="mt-3 text-[0.9375rem]">AeroSpace or skhd takes these keys first if it is running on this Mac. Click them instead.</p>
      )}

      <section className="mt-20 grid gap-x-14 gap-y-10 lg:grid-cols-[5fr_7fr]" aria-labelledby="settings-title">
        <div>
          <h2 id="settings-title">Set the feel</h2>
          <p className="mt-4 max-w-[46ch]">The desktop above follows these as you change them.</p>
        </div>
        <div className="grid gap-x-10 gap-y-5 sm:grid-cols-2">
          <Slider label="Gap between windows" unit="pt" min={6} max={40} value={gapPoints(gaps.innerH)} onChange={(v) => set({ gaps: { ...gaps, innerH: v, innerV: v } })} />
          <Slider label="Gap at the screen edge" unit="pt" min={0} max={60} value={outer} onChange={(v) => set({ gaps: { ...gaps, left: v, right: v, top: v, bottom: v } })} />
          <Slider label="Glide" unit="ms" min={100} max={1500} step={20} value={config.stageMs} onChange={(v) => set({ stageMs: v })} />
          <Slider label="Show an icon below this width" unit="pt" min={0} max={500} step={10} value={config.collapse[0]} onChange={(v) => set({ collapse: [v, Math.round((v * 2) / 3)] })} />
          <div className="grid gap-x-10 sm:col-span-2 sm:grid-cols-2">
            <Check label="Animate layout changes" checked={config.stageEnabled} onChange={(v) => set({ stageEnabled: v })} />
            <Check label="Dock by dragging to an edge" checked={config.dock} onChange={(v) => set({ dock: v })} />
            <Check label="Pinch, pan and framing gestures" checked={config.gestures} onChange={(v) => set({ gestures: v })} />
            <Check label="Focus follows the mouse" checked={config.focusFollowsMouse} onChange={(v) => set({ focusFollowsMouse: v })} />
            <Check label="Start at login" checked={config.startAtLogin} onChange={(v) => set({ startAtLogin: v })} />
            <Check label="Reload when the file changes" checked={config.autoReload} onChange={(v) => set({ autoReload: v })} />
          </div>
        </div>
      </section>

      <section id="report" className="mt-20 grid gap-x-14 gap-y-12 lg:grid-cols-[5fr_7fr]" aria-label="Your new config">
        <div className="min-w-0">
          <h2>What changed</h2>
          {groups.length === 0 ? (
            <p className="mt-4 max-w-[46ch]">Nothing to convert. This is aerofractal’s own config, with your edits.</p>
          ) : (
            <div className="mt-5 border-b border-[var(--line)]">
              {groups.map((g, i) => (
                <details key={`${g.fate}-${g.note}`} className="report-group" open={i < 2 || undefined}>
                  <summary>
                    <span className="report-fate" data-fate={g.fate}>
                      {FATE_LABEL[g.fate]}
                    </span>
                    <span className="min-w-0 flex-1">{g.note || 'These work the same in aerofractal.'}</span>
                    <span className="text-[var(--text-2)] tabular-nums">{g.lines.length}</span>
                  </summary>
                  <ul>
                    {g.lines.map((l, n) => (
                      <li key={n}>
                        {l.from && <code>{l.from}</code>}
                        {l.to && l.to !== l.from && l.fate !== 'kept' && <code data-to>{l.to}</code>}
                      </li>
                    ))}
                  </ul>
                </details>
              ))}
            </div>
          )}
        </div>

        <div className="min-w-0">
          <div className="flex flex-wrap items-center justify-between gap-4">
            <h2>Your file</h2>
            <div className="flex flex-wrap gap-2">
              <button type="button" className="btn" onClick={download}>
                Download aerofractal.toml
              </button>
              <button type="button" className="control min-h-[46px]" onClick={() => copy(toml, 'copy')}>
                {done === 'copy' ? 'Copied' : 'Copy'}
              </button>
              <button type="button" className="control min-h-[46px]" onClick={copyLink}>
                {done === 'link' ? 'Link copied' : 'Copy link'}
              </button>
            </div>
          </div>
          <span role="status" className={done === 'fail' ? 'mt-3 block text-[0.9375rem]' : 'sr-only'}>
            {done === 'fail' ? 'Your browser blocked the clipboard. Select the text below and copy it.' : done === 'copy' ? 'Config copied' : done === 'link' ? 'Link copied' : ''}
          </span>
          <pre className="code-block mt-5 max-h-[560px] overflow-y-auto" tabIndex={0} role="region" aria-label="aerofractal.toml" data-own-copy>
            <code>{toml}</code>
          </pre>
          <p className="mt-4 max-w-[62ch]">
            Put the file at <code>~/.config/aerofractal/aerofractal.toml</code> and run <code>aerofractal reload-config</code>. Keep only one config: with a second one at <code>~/.aerofractal.toml</code>, aerofractal reads neither and shows an error. A link holds the whole config except its shell commands.
          </p>
        </div>
      </section>
    </div>
  );
}
