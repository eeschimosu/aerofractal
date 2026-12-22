import { useEffect, useMemo, useRef, useState } from 'react';
import { COMMANDS, URL_ACTIONS, buildAllowlistedUrl, type UrlActionId } from '../data/catalog';

const CATEGORIES = ['All', 'Camera', 'Desktop & Layout', 'Views & Finder', 'Tree & Diagnostics'] as const;

export default function CommandExplorer() {
  const [query, setQuery] = useState('');
  const [category, setCategory] = useState<(typeof CATEGORIES)[number]>('All');
  const [copied, setCopied] = useState<string | null>(null);
  const [urlAction, setUrlAction] = useState<UrlActionId>('view');
  const [viewSlot, setViewSlot] = useState<number>(1);
  const copyTimerRef = useRef<number | null>(null);

  useEffect(() => {
    return () => {
      if (copyTimerRef.current !== null) window.clearTimeout(copyTimerRef.current);
    };
  }, []);

  const built = buildAllowlistedUrl(urlAction, viewSlot) ?? {
    url: 'aerofractal://everything',
    command: 'open aerofractal://everything',
  };
  const builtCommand = built.command;

  const filtered = useMemo(() => {
    const q = query.trim().toLowerCase();
    return COMMANDS.filter((item) => {
      if (category !== 'All' && item.category !== category) return false;
      if (!q) return true;
      return (
        item.name.toLowerCase().includes(q) ||
        item.summary.toLowerCase().includes(q) ||
        (item.chord?.toLowerCase().includes(q) ?? false) ||
        (item.url?.toLowerCase().includes(q) ?? false)
      );
    });
  }, [query, category]);

  const copyText = async (text: string) => {
    try {
      if (!navigator.clipboard?.writeText) return;
      await navigator.clipboard.writeText(text);
      setCopied(text);
      if (copyTimerRef.current !== null) window.clearTimeout(copyTimerRef.current);
      copyTimerRef.current = window.setTimeout(() => {
        copyTimerRef.current = null;
        setCopied((prev) => (prev === text ? null : prev));
      }, 1800);
    } catch {
      // Clipboard write unavailable or denied; do not show false "Copied" state
    }
  };

  return (
    <div className="space-y-6">
      <div className="flex flex-col gap-4 md:flex-row md:items-center md:justify-between">
        <div
          role="tablist"
          aria-label="Filter commands by category"
          onKeyDown={(e) => {
            if (!['ArrowLeft', 'ArrowRight', 'Home', 'End'].includes(e.key)) return;
            e.preventDefault();
            const currentIdx = Math.max(0, CATEGORIES.indexOf(category));
            const nextIdx =
              e.key === 'Home'
                ? 0
                : e.key === 'End'
                  ? CATEGORIES.length - 1
                  : (currentIdx + (e.key === 'ArrowRight' ? 1 : -1) + CATEGORIES.length) % CATEGORIES.length;
            const next = CATEGORIES[nextIdx];
            setCategory(next);
            document.getElementById(`cmd-tab-${nextIdx}`)?.focus();
          }}
          className="seg flex-wrap self-start"
        >
          {CATEGORIES.map((cat, idx) => (
            <button
              key={cat}
              id={`cmd-tab-${idx}`}
              role="tab"
              type="button"
              aria-selected={category === cat}
              aria-controls="commands-tabpanel"
              tabIndex={category === cat ? 0 : -1}
              onClick={() => setCategory(cat)}
            >
              {cat}
            </button>
          ))}
        </div>

        <label className="block w-full md:w-72">
          <span className="sr-only">Filter commands</span>
          <input
            type="search"
            value={query}
            onChange={(e) => setQuery(e.target.value)}
            placeholder="Filter commands"
            className="min-h-[44px] w-full rounded-[11px] border border-[var(--line-2)] bg-[var(--surface)] px-4 text-[1rem] text-[var(--text)] placeholder:text-[var(--text-3)]"
          />
        </label>
      </div>

      <div
        id="commands-tabpanel"
        role="tabpanel"
        aria-labelledby={`cmd-tab-${Math.max(0, CATEGORIES.indexOf(category))}`}
        tabIndex={0}
        className="panel overflow-hidden"
      >
        <table className="cmd-table w-full border-collapse text-left">
          <thead>
            <tr className="border-b border-[var(--line)] text-[0.9375rem] text-[var(--text-2)]">
              <th scope="col" className="px-6 py-4 font-medium">Command</th>
              <th scope="col" className="px-6 py-4 font-medium">Shortcut</th>
              <th scope="col" className="px-6 py-4 font-medium">What it does</th>
              <th scope="col" className="px-6 py-4 font-medium text-right">CLI</th>
            </tr>
          </thead>
          <tbody>
            {filtered.length === 0 ? (
              <tr>
                <td colSpan={4} className="px-6 py-12 text-center text-[var(--text-2)]">
                  <div>
                    No commands match &ldquo;{query.trim()}&rdquo;{category !== 'All' ? ` in ${category}` : ''}.
                  </div>
                  <button
                    type="button"
                    onClick={() => {
                      setQuery('');
                      setCategory('All');
                    }}
                    className="control mt-4"
                  >
                    Clear filters
                  </button>
                </td>
              </tr>
            ) : (
              filtered.map((cmd) => (
                <tr key={cmd.name} className="border-b border-[var(--line)] last:border-b-0">
                  <td className="sm:px-6 sm:py-4 sm:align-top">
                    <div className="font-mono text-[0.9375rem] font-medium text-[var(--action)]">{cmd.name}</div>
                    {cmd.url && (
                      <div className="mt-1 font-mono text-[0.8125rem] text-[var(--text-3)]">{cmd.url}</div>
                    )}
                  </td>
                  <td className="sm:px-6 sm:py-4 sm:align-top whitespace-nowrap">
                    {cmd.chord ? (
                      <span className="kbd-key">{cmd.chord}</span>
                    ) : (
                      <span className="font-mono text-[0.8125rem] text-[var(--text-3)]">No shortcut</span>
                    )}
                  </td>
                  <td className="max-w-[46ch] sm:px-6 sm:py-4 sm:align-top text-[0.9375rem] text-[var(--text-2)]">{cmd.summary}</td>
                  <td className="sm:px-6 sm:py-4 sm:align-top sm:text-right whitespace-nowrap">
                    <button
                      type="button"
                      onClick={() => void copyText(cmd.example)}
                      className="control"
                      aria-label={`Copy ${cmd.name}`}
                    >
                      {copied === cmd.example ? 'Copied' : 'Copy'}
                    </button>
                  </td>
                </tr>
              ))
            )}
          </tbody>
        </table>
      </div>

      {/* Interactive allowlisted URL builder */}
      <div className="panel p-6 sm:p-8">
        <h2 className="text-[1.5rem]">Build a link</h2>
        <p className="mt-2">
          Pick an action and copy the command into Raycast, Stream Deck, Shortcuts or a shell alias.
        </p>
        <div className="mt-5 flex flex-col gap-3 sm:flex-row sm:items-center">
          <select
            aria-label="Select URL action"
            value={urlAction}
            onChange={(e) => setUrlAction(e.target.value as UrlActionId)}
            className="min-h-[44px] rounded-[11px] border border-[var(--line-2)] bg-[var(--surface)] px-3 text-[1rem] text-[var(--text)]"
          >
            {URL_ACTIONS.map((a) => (
              <option key={a.id} value={a.id}>
                {a.label}
              </option>
            ))}
          </select>

          {urlAction === 'view' && (
            <select
              aria-label="Select saved view slot"
              value={viewSlot}
              onChange={(e) => setViewSlot(Number(e.target.value))}
              className="min-h-[44px] rounded-[11px] border border-[var(--line-2)] bg-[var(--surface)] px-3 text-[1rem] text-[var(--text)]"
            >
              {[1, 2, 3, 4, 5, 6, 7, 8, 9].map((slot) => (
                <option key={slot} value={slot}>
                  Slot {slot}
                </option>
              ))}
            </select>
          )}

          <div className="flex flex-1 items-center justify-between gap-3 rounded-[11px] bg-[var(--surface-2)] py-1 pr-1 pl-4 min-w-0">
            <code className="truncate">{builtCommand}</code>
            <button
              type="button"
              onClick={() => void copyText(builtCommand)}
              className="control"
            >
              {copied === builtCommand ? 'Copied' : 'Copy'}
            </button>
          </div>
        </div>
      </div>
    </div>
  );
}
