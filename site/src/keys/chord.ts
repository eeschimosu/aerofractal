/** Key chords as aerofractal writes them (`alt-shift-h`). Notation and presets follow Sources/AppBundle/config/keysMap.swift */

export const MODIFIERS = ['alt', 'ctrl', 'cmd', 'shift'] as const;
export type Modifier = (typeof MODIFIERS)[number];
export type KeyPreset = 'qwerty' | 'dvorak' | 'colemak';

export interface Chord {
  mods: Modifier[];
  key: string;
}

const MOD_SYMBOLS: Record<Modifier, string> = { ctrl: '⌃', alt: '⌥', shift: '⇧', cmd: '⌘' };
const MAC_ORDER: Modifier[] = ['ctrl', 'alt', 'shift', 'cmd'];

const KEY_SYMBOLS: Record<string, string> = {
  minus: '-',
  equal: '=',
  period: '.',
  comma: ',',
  slash: '/',
  backslash: '\\',
  quote: '’',
  semicolon: ';',
  backtick: '`',
  leftSquareBracket: '[',
  rightSquareBracket: ']',
  sectionSign: '§',
  space: 'Space',
  enter: '↩',
  esc: 'Esc',
  backspace: '⌫',
  forwardDelete: '⌦',
  tab: '⇥',
  left: '←',
  right: '→',
  up: '↑',
  down: '↓',
  pageUp: '⇞',
  pageDown: '⇟',
  home: '↖',
  end: '↘',
};

/** Physical key (KeyboardEvent.code) to its notation on a QWERTY board */
const CODE_TO_KEY: Record<string, string> = {
  Minus: 'minus',
  Equal: 'equal',
  Period: 'period',
  Comma: 'comma',
  Slash: 'slash',
  Backslash: 'backslash',
  Quote: 'quote',
  Semicolon: 'semicolon',
  Backquote: 'backtick',
  BracketLeft: 'leftSquareBracket',
  BracketRight: 'rightSquareBracket',
  IntlBackslash: 'sectionSign',
  Space: 'space',
  Enter: 'enter',
  Escape: 'esc',
  Backspace: 'backspace',
  Delete: 'forwardDelete',
  Tab: 'tab',
  ArrowLeft: 'left',
  ArrowRight: 'right',
  ArrowUp: 'up',
  ArrowDown: 'down',
  PageUp: 'pageUp',
  PageDown: 'pageDown',
  Home: 'home',
  End: 'end',
  NumpadClear: 'keypadClear',
  NumpadDecimal: 'keypadDecimalMark',
  NumpadDivide: 'keypadDivide',
  NumpadEnter: 'keypadEnter',
  NumpadEqual: 'keypadEqual',
  NumpadSubtract: 'keypadMinus',
  NumpadMultiply: 'keypadMultiply',
  NumpadAdd: 'keypadPlus',
};
for (const letter of 'abcdefghijklmnopqrstuvwxyz') CODE_TO_KEY[`Key${letter.toUpperCase()}`] = letter;
for (let n = 0; n <= 9; n++) {
  CODE_TO_KEY[`Digit${n}`] = String(n);
  CODE_TO_KEY[`Numpad${n}`] = `keypad${n}`;
}
for (let n = 1; n <= 20; n++) CODE_TO_KEY[`F${n}`] = `f${n}`;

const KEYS = new Set(Object.values(CODE_TO_KEY));

const row = (keys: string) => keys.split(' ');
const PHYSICAL = row(
  'minus equal q w e r t y u i o p leftSquareBracket rightSquareBracket backslash a s d f g h j k l semicolon quote z x c v b n m comma period slash',
);
const PRESET_KEYS: Record<Exclude<KeyPreset, 'qwerty'>, string[]> = {
  dvorak: row(
    'leftSquareBracket rightSquareBracket quote comma period p y f g c r l slash equal backslash a o e u i d h t n s minus semicolon q j k x b m w v z',
  ),
  colemak: row(
    'minus equal q w f p g j l u y semicolon leftSquareBracket rightSquareBracket backslash a r s t d h n e i o quote z x c v b k m comma period slash',
  ),
};

/** The notation printed on a physical QWERTY key once the preset is applied */
export function presetKey(qwertyKey: string, preset: KeyPreset): string {
  if (preset === 'qwerty') return qwertyKey;
  const at = PHYSICAL.indexOf(qwertyKey);
  return at === -1 ? qwertyKey : PRESET_KEYS[preset][at];
}

export function isKey(key: string): boolean {
  return KEYS.has(key);
}

export function makeChord(mods: Iterable<Modifier>, key: string): string {
  const set = new Set(mods);
  return [...MODIFIERS.filter((m) => set.has(m)), key].join('-');
}

export function parseChord(raw: string): Chord | null {
  const parts = raw.trim().split('-');
  const key = parts.pop() ?? '';
  if (!KEYS.has(key)) return null;
  if (!parts.every((p): p is Modifier => (MODIFIERS as readonly string[]).includes(p))) return null;
  return { mods: MODIFIERS.filter((m) => parts.includes(m)), key };
}

/** Two spellings of one chord compare equal: `shift-alt-h` and `alt-shift-h` */
export function canonicalChord(raw: string): string | null {
  const chord = parseChord(raw);
  return chord && makeChord(chord.mods, chord.key);
}

export function keySymbol(key: string): string {
  if (KEY_SYMBOLS[key]) return KEY_SYMBOLS[key];
  if (key.startsWith('keypad')) return `Num ${key.slice(6)}`;
  return key.toUpperCase();
}

export function modSymbols(mods: readonly Modifier[]): string {
  return MAC_ORDER.filter((m) => mods.includes(m))
    .map((m) => MOD_SYMBOLS[m])
    .join('');
}

export function chordSymbols(raw: string): string {
  const chord = parseChord(raw);
  return chord ? modSymbols(chord.mods) + keySymbol(chord.key) : raw;
}

export interface KeyInput {
  code: string;
  altKey: boolean;
  ctrlKey: boolean;
  metaKey: boolean;
  shiftKey: boolean;
}

export function modsFromEvent(e: KeyInput): Modifier[] {
  return MODIFIERS.filter((m) => ({ alt: e.altKey, ctrl: e.ctrlKey, cmd: e.metaKey, shift: e.shiftKey })[m]);
}

/** Reads the physical key, because ⌥ turns H into ˙ in `event.key` */
export function chordFromEvent(e: KeyInput, preset: KeyPreset): string | null {
  const key = CODE_TO_KEY[e.code];
  return key ? makeChord(modsFromEvent(e), presetKey(key, preset)) : null;
}
