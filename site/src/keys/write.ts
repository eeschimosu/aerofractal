import { stringify } from 'smol-toml';
import type { KeyConfig } from './config';

/** Literal strings keep shell commands readable. JSON strings are valid TOML for what a literal can't hold */
function tomlString(value: string): string {
  const literal = !value.includes("'") && [...value].every((c) => c >= ' ' && c !== '\u007f');
  return literal ? `'${value}'` : JSON.stringify(value).replaceAll('\u007f', '\\u007f');
}

function tomlValue(value: unknown): string {
  if (typeof value === 'string') return tomlString(value);
  if (Array.isArray(value) && value.every((v) => typeof v === 'string')) return `[${value.map(tomlString).join(', ')}]`;
  return stringify({ v: value }).trim().replace(/^v = /, '');
}

const isObject = (v: unknown) => typeof v === 'object' && v !== null && !Array.isArray(v);
const needsTable = (v: unknown) => isObject(v) || (Array.isArray(v) && v.length > 0 && v.every(isObject));

export function writeToml(config: KeyConfig): string {
  const { gaps } = config;
  const extra = Object.entries(config.extra);
  const lines = [
    '# aerofractal config, made at https://aerofractal.iglustar.io/config',
    '# Save as ~/.config/aerofractal/aerofractal.toml or ~/.aerofractal.toml, not both',
    'config-version = 2',
    '',
    `start-at-login = ${config.startAtLogin}`,
    `auto-reload-config = ${config.autoReload}`,
    ...extra.filter(([, v]) => !needsTable(v)).map(([key, value]) => `${key} = ${tomlValue(value)}`),
    `focus-follows-mouse.enabled = ${config.focusFollowsMouse}`,
    '',
    '# Layout changes glide for this long, then each window is resized once',
    `stage.enabled = ${config.stageEnabled}`,
    `stage.duration-ms = ${config.stageMs}`,
    '# Drag a title bar to an edge to dock the window',
    `dock.enabled = ${config.dock}`,
    '# A docked window smaller than this shows its app icon',
    `collapse.below = [${config.collapse.join(', ')}]`,
    '# Pinch, pan, the framing rectangle and the green button',
    `gestures.enabled = ${config.gestures}`,
    '',
    `key-mapping.preset = '${config.keyPreset}'`,
    '',
    '# The gap between two docked windows is the handle you drag to resize them',
    `gaps.inner.horizontal = ${tomlValue(gaps.innerH)}`,
    `gaps.inner.vertical = ${tomlValue(gaps.innerV)}`,
    `gaps.outer.left = ${tomlValue(gaps.left)}`,
    `gaps.outer.right = ${tomlValue(gaps.right)}`,
    `gaps.outer.top = ${tomlValue(gaps.top)}`,
    `gaps.outer.bottom = ${tomlValue(gaps.bottom)}`,
  ];
  for (const mode of config.modes) {
    const name = /^[\w-]+$/.test(mode.name) ? mode.name : JSON.stringify(mode.name);
    lines.push('', `[mode.${name}.binding]`);
    for (const { chord, commands } of mode.bindings) {
      lines.push(`    ${chord} = ${commands.length === 1 ? tomlString(commands[0]) : tomlValue(commands)}`);
    }
  }
  for (const [key, value] of extra) if (needsTable(value)) lines.push('', stringify({ [key]: value }).trim());
  return `${lines.join('\n')}\n`;
}
