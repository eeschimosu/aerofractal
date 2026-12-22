export type CommandCategory = 'Camera' | 'Desktop & Layout' | 'Views & Finder' | 'Tree & Diagnostics';

export interface CommandEntry {
  name: string;
  category: CommandCategory;
  chord?: string;
  url?: string;
  summary: string;
  example: string;
}

export const COMMANDS: CommandEntry[] = [
  {
    name: 'zoom-reset',
    category: 'Camera',
    chord: '⌃⌥Space',
    url: 'aerofractal://everything',
    summary: 'Zoom the camera out to show the entire display layout.',
    example: 'aerofractal zoom-reset',
  },
  {
    name: 'zoom-in',
    category: 'Camera',
    chord: '⌃⌥↓ / ⌃⌥↩',
    url: 'aerofractal://zoom-in',
    summary: 'Step one tree level toward the focused window, or frame a single window (--window) or the Desktop (--desktop).',
    example: 'aerofractal zoom-in --window',
  },
  {
    name: 'zoom-out',
    category: 'Camera',
    chord: '⌃⌥↑',
    url: 'aerofractal://zoom-out',
    summary: 'Step the camera one level outward toward the root.',
    example: 'aerofractal zoom-out',
  },
  {
    name: 'zoom-back / zoom-forward',
    category: 'Camera',
    chord: '⌃⌥[ / ⌃⌥]',
    url: 'aerofractal://back',
    summary: 'Walk backward or forward through up to 32 camera history positions.',
    example: 'aerofractal zoom-back',
  },
  {
    name: 'zoom-sibling',
    category: 'Camera',
    chord: '⌃⌥⇧↓ / ⌃⌥⇧↑',
    summary: 'Move the camera directly to the next or previous sibling container, wrapping at ends.',
    example: 'aerofractal zoom-sibling --next',
  },
  {
    name: 'desktop',
    category: 'Desktop & Layout',
    chord: '⌃⌥D',
    url: 'aerofractal://desktop',
    summary: 'Hide, show, or toggle the Desktop tile. Hidden floats park cleanly and docked windows expand into the slot.',
    example: 'aerofractal desktop toggle',
  },
  {
    name: 'arrange',
    category: 'Desktop & Layout',
    url: 'aerofractal://arrange',
    summary: 'Dock every floating window into balanced columns on either side of the Desktop.',
    example: 'aerofractal arrange',
  },
  {
    name: 'float-all',
    category: 'Desktop & Layout',
    url: 'aerofractal://float-all',
    summary: 'Undock every window in place onto the Desktop and reset the camera.',
    example: 'aerofractal float-all',
  },
  {
    name: 'dont-arrange',
    category: 'Desktop & Layout',
    summary: 'Exclude an application from layout management, keeping its windows untouched across restarts.',
    example: 'aerofractal dont-arrange --app com.1password.1password',
  },
  {
    name: 'layout',
    category: 'Desktop & Layout',
    summary: 'Switch a window between floating and tiling, or convert a container into a tab group (tabs).',
    example: 'aerofractal layout tabs',
  },
  {
    name: 'save-view / goto-view',
    category: 'Views & Finder',
    chord: '⌃⌥⇧1–9 / ⌃⌥1–9',
    url: 'aerofractal://view/1',
    summary: 'Store and recall up to 9 camera + focus snapshots per display. Survives restarts via state.json.',
    example: 'aerofractal goto-view 1',
  },
  {
    name: 'split-finder',
    category: 'Views & Finder',
    chord: '⌃⌥N',
    summary: 'Open Finder on your home directory and dock the arriving window beside the focused tile.',
    example: 'aerofractal split-finder',
  },
  {
    name: 'list-tree',
    category: 'Tree & Diagnostics',
    summary: 'Print the live layout hierarchy for the active display, marking camera root and parked windows.',
    example: 'aerofractal list-tree',
  },
  {
    name: 'reload-config',
    category: 'Tree & Diagnostics',
    summary: 'Reload ~/.aerofractal.toml live, updating hotkeys, gaps, collapse thresholds, and gesture tap state.',
    example: 'aerofractal reload-config',
  },
];

export const URL_ACTIONS = [
  { id: 'everything', label: 'Show Everything', needsSlot: false },
  { id: 'zoom-in', label: 'Zoom In', needsSlot: false },
  { id: 'zoom-out', label: 'Zoom Out', needsSlot: false },
  { id: 'back', label: 'Camera Back', needsSlot: false },
  { id: 'forward', label: 'Camera Forward', needsSlot: false },
  { id: 'desktop', label: 'Toggle Desktop', needsSlot: false },
  { id: 'arrange', label: 'Arrange Windows', needsSlot: false },
  { id: 'float-all', label: 'Float All', needsSlot: false },
  { id: 'view', label: 'Saved View (1–9)', needsSlot: true },
] as const;

export type UrlActionId = (typeof URL_ACTIONS)[number]['id'];

export function buildAllowlistedUrl(action: string, slot?: number): { url: string; command: string } | null {
  const valid = URL_ACTIONS.find((a) => a.id === action);
  if (!valid) return null;
  if (valid.needsSlot) {
    const s = slot ?? 1;
    if (!Number.isInteger(s) || s < 1 || s > 9) return null;
    const url = `aerofractal://view/${s}`;
    return { url, command: `open ${url}` };
  }
  const url = `aerofractal://${valid.id}`;
  return { url, command: `open ${url}` };
}

export const PREFLIGHT_DEFAULTS = {
  permissions: [
    {
      id: 'accessibility',
      title: 'Accessibility',
      required: true,
      detail: 'Grants window framing, title-bar docking, seams, green-button toggling, and trackpad gestures. Never reads keyboard events.',
      settingsUrl: 'x-apple.systempreferences:com.apple.preference.security?Privacy_Accessibility',
    },
    {
      id: 'screen-recording',
      title: 'Screen Recording',
      required: false,
      detail: 'Enables 460 ms live snapshot transitions. Falls back cleanly to dominant-colour app icon tiles if declined.',
      settingsUrl: 'x-apple.systempreferences:com.apple.preference.security?Privacy_ScreenCapture',
    },
  ],
  conflicts: [
    {
      id: 'double-click',
      title: 'Title-bar double-click',
      domain: 'NSGlobalDomain',
      key: 'AppleActionOnDoubleClick',
      recommended: 'None',
      fixCommand: 'defaults write NSGlobalDomain AppleActionOnDoubleClick -string None',
    },
    {
      id: 'edge-tiling',
      title: 'macOS edge tiling',
      domain: 'com.apple.WindowManager',
      key: 'EnableTilingByEdgeDrag / EnableTopTilingByEdgeDrag',
      recommended: 'false',
      fixCommand:
        'defaults write com.apple.WindowManager EnableTilingByEdgeDrag -bool false && defaults write com.apple.WindowManager EnableTopTilingByEdgeDrag -bool false',
    },
    {
      id: 'click-desktop',
      title: 'Click wallpaper to reveal desktop',
      domain: 'com.apple.WindowManager',
      key: 'EnableStandardClickToShowDesktop',
      recommended: 'false',
      fixCommand: 'defaults write com.apple.WindowManager EnableStandardClickToShowDesktop -bool false',
    },
    {
      id: 'stage-manager',
      title: 'Stage Manager',
      domain: 'com.apple.WindowManager',
      key: 'GloballyEnabled',
      recommended: 'false',
      fixCommand: 'defaults write com.apple.WindowManager GloballyEnabled -bool false',
    },
    {
      id: 'hotkey-61',
      title: 'Ctrl+Opt+Space input-source shortcut',
      domain: 'com.apple.symbolichotkeys',
      key: 'AppleSymbolicHotKeys.61.enabled',
      recommended: 'false',
      fixCommand:
        "defaults write com.apple.symbolichotkeys AppleSymbolicHotKeys -dict-add 61 '<dict><key>enabled</key><false/></dict>'",
    },
  ],
  shellFixSnippet: [
    'defaults write NSGlobalDomain AppleActionOnDoubleClick -string None',
    'defaults write com.apple.WindowManager EnableTilingByEdgeDrag -bool false',
    'defaults write com.apple.WindowManager EnableTopTilingByEdgeDrag -bool false',
    'defaults write com.apple.WindowManager EnableStandardClickToShowDesktop -bool false',
    'defaults write com.apple.WindowManager GloballyEnabled -bool false',
    "defaults write com.apple.symbolichotkeys AppleSymbolicHotKeys -dict-add 61 '<dict><key>enabled</key><false/></dict>'",
  ].join('\n'),
  nixFixSnippet: [
    'system.defaults = {',
    '  NSGlobalDomain.AppleActionOnDoubleClick = "None";',
    '  WindowManager = {',
    '    EnableTilingByEdgeDrag = false;',
    '    EnableTopTilingByEdgeDrag = false;',
    '    EnableStandardClickToShowDesktop = false;',
    '    GloballyEnabled = false;',
    '  };',
    '  CustomUserPreferences."com.apple.symbolichotkeys".AppleSymbolicHotKeys."61".enabled = false;',
    '};',
  ].join('\n'),
};
