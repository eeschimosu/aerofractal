export const RELEASE = {
  version: '0.5.0',
  file: 'AeroFractal-v0.5.0.dmg',
  size: '10.4 MB',
  sha256: '3deeea5341e83ff8c272ce4332b8925769b3141df7db133fcf668825795925b0',
} as const;

export type FilmKeyframe = 'thirds' | 'split' | 'tabs' | 'nested' | 'dive1' | 'dive2';

/** Each step moves the display to `to`, then holds it there. The first one starts and stays */
export const FILM_STEPS: readonly { to: FilmKeyframe; title: string; body: string; chord: string }[] = [
  {
    to: 'thirds',
    title: 'Three equal spaces',
    body: 'Arc and Finder are docked. The Desktop keeps the middle, and two windows still float on it.',
    chord: 'Drag to a screen edge',
  },
  {
    to: 'split',
    title: 'Split one window',
    body: 'Ghostty takes the lower half of Arc. Finder does not move.',
    chord: 'Drag to a window edge',
  },
  {
    to: 'tabs',
    title: 'Hold to make a tab',
    body: 'Hold Notes over the middle of Finder for 400 ms and the two share one space.',
    chord: 'Drag and hold',
  },
  {
    to: 'nested',
    title: 'Too small to use? It waits as an icon',
    body: 'Xcode and Mail split Ghostty’s space until neither is readable, so aerofractal shows their icons instead.',
    chord: 'Under 240 × 160 pt',
  },
  {
    to: 'dive1',
    title: 'Step in',
    body: 'The left column fills the display, and the icons open into windows again.',
    chord: '⌃⌥↓',
  },
  {
    to: 'dive2',
    title: 'Step in again',
    body: 'One level deeper, every window in this corner is a comfortable size.',
    chord: '⌃⌥↓',
  },
  {
    to: 'nested',
    title: 'Show everything',
    body: 'One shortcut takes you back out to the whole layout.',
    chord: '⌃⌥Space',
  },
];

export const SHORTCUTS = [
  { chord: '⌃⌥Space', command: 'zoom-reset', effect: 'Show the whole layout' },
  { chord: '⌃⌥↓  ⌃⌥↑', command: 'zoom-in, zoom-out', effect: 'Step in or out one level' },
  { chord: '⌃⌥[  ⌃⌥]', command: 'zoom-back, zoom-forward', effect: 'Go back and forward through where you have been' },
  { chord: '⌃⌥↩', command: 'zoom-in --window', effect: 'Fill the screen with this window; again to return' },
  { chord: '⌃⌥⇧1–9', command: 'save-view', effect: 'Save this view; ⌃⌥1–9 brings it back' },
  { chord: '⌃⌥D', command: 'desktop toggle', effect: 'Hide the Desktop, or bring it back' },
  { chord: '⌃⌥N', command: 'split-finder', effect: 'Open Finder docked beside this window' },
  { chord: '⌘⇧-drag', command: 'mouse only', effect: 'Draw a rectangle around the spaces you want to see' },
] as const;

export const COMPARISON = [
  {
    capability: 'When it starts',
    snap: 'Moves nothing',
    tiler: 'Tiles every open window',
    aerofractal: 'Moves nothing',
  },
  {
    capability: 'Floating windows',
    snap: 'No layout to belong to',
    tiler: 'Sit on top of the tiles',
    aerofractal: 'Live in a Desktop tile and scale with it',
  },
  {
    capability: 'Seeing more or less',
    snap: 'No',
    tiler: 'Switch workspaces',
    aerofractal: 'Zoom the layout by keyboard, pinch or rectangle',
  },
  {
    capability: 'Windows sharing a space',
    snap: 'No',
    tiler: 'Accordion',
    aerofractal: 'Tabs, and icons when a tile gets too small',
  },
  {
    capability: 'Automation',
    snap: 'Limited',
    tiler: 'CLI and TOML',
    aerofractal: 'CLI, TOML and aerofractal:// links',
  },
] as const;
