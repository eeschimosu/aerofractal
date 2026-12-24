/** What the demo windows show. The playground and the scroll sequence render the same markup. */

const SITE_HOST = new URL(import.meta.env.SITE ?? 'https://aerofractal.iglustar.io').host;

const ICON_PATHS: Record<string, string> = {
  chrome: 'M5 17v-1a7 7 0 0 1 14 0v1M9.5 17v-1a2.5 2.5 0 0 1 5 0v1',
  ghostty: 'M6 8l4 4-4 4M13 16h5',
  finder: 'M8 8v2M16 8v2M7 14.5c3 2.6 7 2.6 10 0',
  notes: 'M6 8h12M6 12h12M6 16h7',
  xcode: 'M9 7l-4 5 4 5M15 7l4 5-4 5',
  mail: 'M5 7.5h14v9H5zM5.5 8l6.5 5 6.5-5',
};

/** The key simulator opens more Finder windows: `finder-split-12` and so on */
const appOf = (id: string) => id.split('-')[0];

export function AppIcon({ id, color, size = 40 }: { id: string; color: string; size?: number }) {
  return (
    <svg
      className="app-icon"
      width={size}
      height={size}
      viewBox="0 0 24 24"
      fill="none"
      stroke={color}
      strokeWidth={2.2}
      strokeLinecap="round"
      strokeLinejoin="round"
      aria-hidden="true"
    >
      <path d={ICON_PATHS[appOf(id)]} />
    </svg>
  );
}

const FOLDERS = ['Desktop', 'Documents', 'Sources', 'Downloads'];

const FILES = [
  ['SeamPanel.swift', '3 KB'],
  ['StageController.swift', '27 KB'],
  ['TabStripPanel.swift', '8 KB'],
  ['CollapseRule.swift', '8 KB'],
  ['PinchController.swift', '6 KB'],
  ['CollapsedPanel.swift', '4 KB'],
  ['FrameOutlinePanel.swift', '3 KB'],
  ['PreflightWindow.swift', '16 KB'],
  ['MenuBar.swift', '14 KB'],
] as const;

const CODE_AFTER_GUARD = `
  let pill = NSRect(x: bounds.midX - w / 2,
                    y: bounds.midY - h / 2,
                    width: w, height: h)
  NSColor.white.setFill()
  NSBezierPath(roundedRect: pill,
               xRadius: 3.5,
               yRadius: 3.5).fill()
}`;

export function AppContent({ id }: { id: string }) {
  switch (appOf(id)) {
    case 'chrome':
      return (
        <div className="app">
          <span className="app-url">{SITE_HOST}/guide</span>
          <div className="app-h">Setup and first run</div>
          <div style={{ marginTop: '0.5em' }}>
            Turn off macOS edge tiling first, so drags to the screen edge reach aerofractal.
          </div>
          <div className="app-toml">{'stage.duration-ms = 460\ncollapse.below = [240, 160]\ngestures.enabled = true'}</div>
          <div className="app-h" style={{ fontSize: '1.15em' }}>
            Permissions
          </div>
          <div style={{ marginTop: '0.4em' }}>
            Accessibility is required. Screen Recording is optional: without it, moving windows show as icons.
          </div>
        </div>
      );
    case 'ghostty':
      return (
        <div className="app app-term">
          <i>$</i>
          {' aerofractal list-tree\nworkspace 1\n'}
          <u>└ h_tiles</u>
          {'\n  ├ Arc\n  ├ desktop\n  │ ├ Ghostty\n  │ └ Notes\n  └ Finder'}
        </div>
      );
    case 'finder':
      return (
        <div className="app app-finder">
          <div>
            {FOLDERS.map((name) => (
              <div key={name} className="app-row" data-on={name === 'Sources' ? 'folder' : undefined}>
                <span>{name}</span>
              </div>
            ))}
          </div>
          <div>
            {FILES.map(([name, size], i) => (
              <div key={name} className="app-row" data-on={i === 0 ? 'file' : undefined}>
                <span>{name}</span>
                <span>{size}</span>
              </div>
            ))}
          </div>
        </div>
      );
    case 'xcode':
      return (
        <div className="app app-code">
          <em>override func</em>
          {' draw(_: NSRect) {\n  '}
          <em>guard let</em>
          {' seam '}
          <em>else</em>
          {' { '}
          <em>return</em>
          {' }'}
          {CODE_AFTER_GUARD}
        </div>
      );
    case 'mail':
      return (
        <div className="app">
          <b>Apple Developer</b>
          <div className="app-h" style={{ marginTop: '0.25em' }}>
            Your Mac software was notarized
          </div>
          <div style={{ marginTop: '0.6em' }}>AeroFractal-v0.5.0.dmg</div>
        </div>
      );
    default:
      return (
        <div className="app">
          <div className="app-h" style={{ marginTop: 0 }}>
            Before 0.5
          </div>
          <div className="app-check">Launch moves nothing</div>
          <div className="app-check">Desktop stays between</div>
          <div className="app-check">Tabs tear off</div>
          <div className="app-check" data-open="true">
            Two displays
          </div>
        </div>
      );
  }
}
