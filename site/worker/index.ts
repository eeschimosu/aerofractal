import { COMMANDS, PREFLIGHT_DEFAULTS, URL_ACTIONS, buildAllowlistedUrl } from '../src/data/catalog';
import {
  computeLayout,
  createPresetState,
  formatTreeAscii,
  planDrop,
  type DropZone,
  type Side,
} from '../src/engine/fractalLayout';
import { handlePro, type ProEnv, type WaitlistDb } from '../src/suite-pro/pro-worker';

export interface Env extends ProEnv {
  SITE_URL?: string;
  DB?: WaitlistDb;
  API_LIMIT?: { limit(options: { key: string }): Promise<{ success: boolean }> };
  ASSETS: {
    fetch: (request: Request | URL | string) => Promise<Response>;
  };
}

const DEFAULT_SITE_ORIGIN = 'https://aerofractal.iglustar.io';
const LEGACY_REDIRECT_HOSTS = new Set(['aerofractal.ichim.me']);
const MCP_PROTOCOL_VERSION = '2025-03-26';

function resolveSiteOrigin(env?: Env): string {
  const raw = env?.SITE_URL?.trim();
  return (raw && raw.length > 0 ? raw : DEFAULT_SITE_ORIGIN).replace(/\/$/, '');
}

function buildRobotsTxt(siteOrigin: string): string {
  return [
    'User-agent: *',
    'Allow: /',
    '',
    `Sitemap: ${siteOrigin}/sitemap.xml`,
    '# Agent & API discovery:',
    `# ${siteOrigin}/llms.txt`,
    `# ${siteOrigin}/openapi.json`,
    `# ${siteOrigin}/.well-known/mcp.json`,
    '',
  ].join('\n');
}

function buildSitemapXml(siteOrigin: string): string {
  return `<?xml version="1.0" encoding="UTF-8"?>
<urlset xmlns="http://www.sitemaps.org/schemas/sitemap/0.9">
  <url>
    <loc>${siteOrigin}/</loc>
    <lastmod>2026-12-24</lastmod>
    <changefreq>weekly</changefreq>
    <priority>1.0</priority>
  </url>
  <url>
    <loc>${siteOrigin}/config</loc>
    <lastmod>2026-12-24</lastmod>
    <changefreq>weekly</changefreq>
    <priority>0.9</priority>
  </url>
  <url>
    <loc>${siteOrigin}/guide</loc>
    <lastmod>2026-12-24</lastmod>
    <changefreq>weekly</changefreq>
    <priority>0.9</priority>
  </url>
  <url>
    <loc>${siteOrigin}/commands</loc>
    <lastmod>2026-12-22</lastmod>
    <changefreq>weekly</changefreq>
    <priority>0.9</priority>
  </url>
  <url>
    <loc>${siteOrigin}/privacy</loc>
    <lastmod>2026-12-22</lastmod>
    <changefreq>monthly</changefreq>
    <priority>0.6</priority>
  </url>
  <url>
    <loc>${siteOrigin}/terms</loc>
    <lastmod>2026-12-24</lastmod>
    <changefreq>monthly</changefreq>
    <priority>0.5</priority>
  </url>
</urlset>
`;
}

function buildLlmsTxt(siteOrigin: string): string {
  return `# aerofractal

> Native Swift 6 spatial window manager for macOS 14+ forked from AeroSpace (MIT). Windows float on a living Desktop tile until you dock them by dragging, and a 460 ms picture-layer camera zooms smoothly through nested space.

## Install from source

MIT open source: https://github.com/eeschimosu/aerofractal. There is no prebuilt download; you build it on your own Mac. Needs macOS 14 or later (Apple silicon or Intel), Xcode with Swift 6, and Bash 5.

\`\`\`bash
git clone https://github.com/eeschimosu/aerofractal.git
cd aerofractal
./build-debug.sh
.debug/AeroFractalApp
\`\`\`

macOS asks for the Accessibility permission on first start. For a universal app bundle in \`.release/AeroFractal.app\`, run \`./build-release.sh --codesign-identity -\` (also needs Ruby with Bundler, fish and xcbeautify).

## Canonical URLs

- Homepage & Interactive Workbench: ${siteOrigin}/
- Config converter & key simulator (AeroSpace, yabai and skhd to aerofractal.toml, runs in the browser): ${siteOrigin}/config
- Setup & First-Run Guide: ${siteOrigin}/guide
- Commands & URL Scheme Reference: ${siteOrigin}/commands
- Privacy Policy: ${siteOrigin}/privacy
- Terms of Use: ${siteOrigin}/terms
- OpenAPI 3.1 Specification: ${siteOrigin}/openapi.json
- MCP Discovery Document: ${siteOrigin}/.well-known/mcp.json
- Streamable HTTP MCP Endpoint: ${siteOrigin}/mcp

## Core Architecture

- **Launch moves nothing:** Existing and new windows stay floating on the Desktop tile.
- **The Desktop stays between:** Floating windows store fractional coordinates relative to the Desktop tile and scale proportionally as the Desktop resizes. Docking left then right yields equal thirds with the Desktop centered.
- **460 ms picture-layer stage:** All layout transitions animate snapshots on a per-display stage; Accessibility frames apply once at rest.
- **Tab groups & dominant-colour icon collapse:** Holding a dragged window over another window's center for 400 ms creates a tab group. Tiny docked tiles collapse behind dominant-colour app icons; clicking an icon or focusing via Cmd-Tab zooms straight in.
- **Gestures & framing:** Continuous pinch/pan (with IoU best-fit snap), Cmd-Shift rectangle framing (Esc cancels), and green-button float/dock toggle share one Accessibility-only session event tap (\`gestures.enabled = false\` escape hatch).
- **Privacy & security:** Layout restore (\`~/Library/Application Support/be.ichim.aerofractal/state.json\`) uses mode \`0600\` and title hashes only (zero plain-text window titles). The \`aerofractal://\` URL handler enforces a strict 9-action allowlist and never runs shell commands.

## Primary Shortcuts (Control-Option Layer)

- \`Ctrl+Opt+Space\` (\`zoom-reset\`): Show Everything
- \`Ctrl+Opt+Down\` / \`Ctrl+Opt+Up\` (\`zoom-in\` / \`zoom-out\`): Step camera in or out
- \`Ctrl+Opt+[\` / \`Ctrl+Opt+]\` (\`zoom-back\` / \`zoom-forward\`): Camera history
- \`Ctrl+Opt+Return\` (\`zoom-in --window\`): Frame focused window (again steps back)
- \`Ctrl+Opt+Shift+1..9\` / \`Ctrl+Opt+1..9\` (\`save-view\` / \`goto-view\`): 9 saved views per display
- \`Ctrl+Opt+D\` (\`desktop toggle\`): Hide or show the Desktop
- \`Ctrl+Opt+N\` (\`split-finder\`): Open Finder docked beside the focused window

## Allowlisted URL Scheme

\`aerofractal://everything\`, \`aerofractal://back\`, \`aerofractal://forward\`, \`aerofractal://zoom-in\`, \`aerofractal://zoom-out\`, \`aerofractal://desktop\`, \`aerofractal://arrange\`, \`aerofractal://float-all\`, \`aerofractal://view/1\` through \`aerofractal://view/9\`.

## Agent & MCP Capabilities

This site exposes public read-only API routes and a Streamable HTTP MCP server at \`POST ${siteOrigin}/mcp\` with tools \`list_commands\`, \`simulate_layout\`, \`build_url_scheme\`, and \`get_macos_preflight\`. The interactive web playground also registers WebMCP browser tools via \`navigator.modelContext.registerTool\` when supported.
`;
}

export const SECURITY_HEADERS: Record<string, string> = {
  'Strict-Transport-Security': 'max-age=31536000; includeSubDomains; preload',
  'X-Frame-Options': 'DENY',
  'X-Content-Type-Options': 'nosniff',
  'Referrer-Policy': 'strict-origin-when-cross-origin',
  'Permissions-Policy': 'camera=(), microphone=(), geolocation=(), payment=()',
  'Content-Security-Policy':
    "default-src 'self'; script-src 'self'; style-src 'self' 'unsafe-inline'; font-src 'self'; img-src 'self' data:; connect-src 'self'; object-src 'none'; base-uri 'self'; frame-ancestors 'none'; upgrade-insecure-requests",
};

function jsonResponse(body: unknown, status = 200, extraHeaders: Record<string, string> = {}): Response {
  return new Response(JSON.stringify(body, null, 2), {
    status,
    headers: {
      'Content-Type': 'application/json; charset=utf-8',
      'Cache-Control': status === 200 ? 'public, max-age=300' : 'no-store',
      ...SECURITY_HEADERS,
      ...extraHeaders,
    },
  });
}

/**
 * Safari only plays a video whose server answers byte ranges. The asset binding may send the whole file, so cut the
 * range here. Clips are a few megabytes, and a header this can't read gets the whole file, as RFC 9110 allows.
 */
async function withByteRange(request: Request, res: Response): Promise<Response> {
  if (res.status !== 200) return res;
  const headers = new Headers(res.headers);
  headers.set('Accept-Ranges', 'bytes');
  const [, from = '', to = ''] = /^bytes=(\d*)-(\d*)$/.exec(request.headers.get('Range') ?? '') ?? [];
  if (request.method !== 'GET' || (!from && !to)) return new Response(res.body, { status: 200, headers });

  const body = await res.arrayBuffer();
  const size = body.byteLength;
  const start = from ? Number(from) : Math.max(0, size - Number(to));
  const end = from && to ? Math.min(Number(to), size - 1) : size - 1;
  if (from && to && Number(to) < start) return new Response(body, { status: 200, headers });
  if (start >= size) {
    headers.delete('Content-Length');
    headers.set('Content-Range', `bytes */${size}`);
    return new Response(null, { status: 416, headers });
  }
  headers.set('Content-Range', `bytes ${start}-${end}/${size}`);
  headers.set('Content-Length', String(end - start + 1));
  return new Response(body.slice(start, end + 1), { status: 206, headers });
}

function withSecurityHeaders(res: Response): Response {
  const headers = new Headers(res.headers);
  for (const [k, v] of Object.entries(SECURITY_HEADERS)) {
    if (!headers.has(k)) headers.set(k, v);
  }
  return new Response(res.body, {
    status: res.status,
    statusText: res.statusText,
    headers,
  });
}

export function buildOpenApiSpec(siteOrigin = DEFAULT_SITE_ORIGIN) {
  return {
    openapi: '3.1.0',
    info: {
      title: 'aerofractal Public Discovery & Simulation API',
      version: '1.0.0',
      description:
        'Public read-only API, layout simulator, and Streamable HTTP MCP endpoint for aerofractal, a native Swift 6 spatial window manager for macOS 14+. Each visitor gets 60 requests a minute; after that the API answers 429 with Retry-After.',
      license: {
        name: 'MIT',
        url: 'https://opensource.org/licenses/MIT',
      },
    },
    servers: [{ url: siteOrigin, description: 'Production Cloudflare Workers edge' }],
    paths: {
      '/api/health': {
        get: {
          operationId: 'getHealth',
          summary: 'Liveness check',
          responses: {
            '200': {
              description: 'The Worker is answering',
              content: {
                'application/json': {
                  schema: {
                    type: 'object',
                    required: ['ok', 'service'],
                    properties: { ok: { type: 'boolean', const: true }, service: { type: 'string', const: 'aerofractal' } },
                  },
                },
              },
            },
          },
        },
      },
      '/api/commands': {
        get: {
          operationId: 'listCommands',
          summary: 'List aerofractal CLI commands, default chords, and allowlisted URLs',
          parameters: [
            { name: 'q', in: 'query', schema: { type: 'string' }, description: 'Case-insensitive search filter' },
            {
              name: 'category',
              in: 'query',
              schema: {
                type: 'string',
                enum: ['Camera', 'Desktop & Layout', 'Views & Finder', 'Tree & Diagnostics'],
              },
            },
          ],
          responses: {
            '200': {
              description: 'Filtered command list',
              content: {
                'application/json': {
                  schema: {
                    type: 'object',
                    properties: {
                      count: { type: 'integer' },
                      commands: { type: 'array', items: { type: 'object' } },
                      urlAllowlist: { type: 'array', items: { type: 'string' } },
                    },
                  },
                },
              },
            },
          },
        },
      },
      '/api/preflight-defaults': {
        get: {
          operationId: 'getMacosPreflight',
          summary: 'Return macOS permissions and conflicting Apple defaults checklist with shell and nix-darwin snippets',
          responses: {
            '200': {
              description: 'Preflight checklist and copyable fix commands',
              content: { 'application/json': { schema: { type: 'object' } } },
            },
          },
        },
      },
      '/api/layout/simulate': {
        post: {
          operationId: 'simulateLayout',
          summary: 'Simulate aerofractal spatial tree layout, optional drop op, and list-tree ASCII output',
          requestBody: {
            required: false,
            content: {
              'application/json': {
                schema: {
                  type: 'object',
                  properties: {
                    preset: {
                      type: 'string',
                      enum: ['launch', 'dock-left', 'thirds', 'nested-tabs', 'zoomed'],
                      default: 'thirds',
                    },
                    viewport: {
                      type: 'object',
                      properties: {
                        width: { type: 'number', default: 1440 },
                        height: { type: 'number', default: 900 },
                      },
                    },
                    drop: {
                      type: 'object',
                      properties: {
                        windowId: { type: 'string', enum: ['chrome', 'ghostty', 'finder', 'notes'] },
                        kind: { type: 'string', enum: ['screen', 'window', 'tab', 'desktop-edge', 'desktop-float'] },
                        side: { type: 'string', enum: ['left', 'right', 'top', 'bottom'] },
                        targetId: { type: 'string' },
                      },
                    },
                  },
                },
              },
            },
          },
          responses: {
            '200': {
              description: 'Computed geometry and live list-tree output',
              content: { 'application/json': { schema: { type: 'object' } } },
            },
            '400': {
              description: 'Invalid simulation parameters',
              content: { 'application/json': { schema: { type: 'object' } } },
            },
          },
        },
      },
      '/.well-known/mcp.json': {
        get: {
          operationId: 'getMcpDiscovery',
          summary: 'MCP server discovery metadata',
          responses: {
            '200': {
              description: 'MCP server manifest',
              content: { 'application/json': { schema: { type: 'object' } } },
            },
          },
        },
      },
      '/mcp': {
        post: {
          operationId: 'mcpJsonRpc',
          summary: 'Streamable HTTP MCP JSON-RPC 2.0 endpoint (initialize, tools/list, tools/call)',
          requestBody: {
            required: true,
            content: {
              'application/json': {
                schema: {
                  type: 'object',
                  required: ['jsonrpc', 'method'],
                  properties: {
                    jsonrpc: { type: 'string', const: '2.0' },
                    id: { type: ['string', 'integer', 'null'] },
                    method: { type: 'string', enum: ['initialize', 'notifications/initialized', 'ping', 'tools/list', 'tools/call'] },
                    params: { type: 'object' },
                  },
                },
              },
            },
          },
          responses: {
            '200': { description: 'JSON-RPC 2.0 result or error object', content: { 'application/json': { schema: { type: 'object' } } } },
            '202': { description: 'Notification accepted' },
          },
        },
      },
    },
  };
}

const MCP_TOOLS = [
  {
    name: 'list_commands',
    description: 'Search aerofractal CLI commands, default keyboard chords, and allowlisted aerofractal:// automation URLs.',
    inputSchema: {
      type: 'object',
      properties: {
        query: { type: 'string', description: 'Optional keyword filter across command names, chords, summaries, and URLs' },
        category: {
          type: 'string',
          enum: ['Camera', 'Desktop & Layout', 'Views & Finder', 'Tree & Diagnostics'],
          description: 'Optional category filter',
        },
      },
      additionalProperties: false,
    },
  },
  {
    name: 'simulate_layout',
    description:
      'Run aerofractal spatial tree layout geometry for a choreography preset and optional drag-drop operation, returning window rectangles, seams, and list-tree ASCII output.',
    inputSchema: {
      type: 'object',
      properties: {
        preset: {
          type: 'string',
          enum: ['launch', 'dock-left', 'thirds', 'nested-tabs', 'zoomed'],
          default: 'thirds',
        },
        viewportWidth: { type: 'number', minimum: 320, maximum: 5120, default: 1440 },
        viewportHeight: { type: 'number', minimum: 240, maximum: 2880, default: 900 },
        dropWindowId: { type: 'string', enum: ['chrome', 'ghostty', 'finder', 'notes'] },
        dropKind: { type: 'string', enum: ['screen', 'window', 'tab', 'desktop-edge', 'desktop-float'] },
        dropSide: { type: 'string', enum: ['left', 'right', 'top', 'bottom'] },
        dropTargetId: { type: 'string', enum: ['chrome', 'ghostty', 'finder', 'notes'] },
      },
      additionalProperties: false,
    },
  },
  {
    name: 'build_url_scheme',
    description: 'Validate and construct an allowlisted aerofractal:// automation URL and macOS open command.',
    inputSchema: {
      type: 'object',
      required: ['action'],
      properties: {
        action: {
          type: 'string',
          enum: ['everything', 'zoom-in', 'zoom-out', 'back', 'forward', 'desktop', 'arrange', 'float-all', 'view'],
        },
        slot: { type: 'integer', minimum: 1, maximum: 9, description: 'View slot 1..9 when action is "view"' },
      },
      additionalProperties: false,
    },
  },
  {
    name: 'get_macos_preflight',
    description: 'Return macOS permissions, conflicting Apple defaults, and copyable shell / nix-darwin setup snippets.',
    inputSchema: {
      type: 'object',
      properties: {},
      additionalProperties: false,
    },
  },
];

export function buildMcpDiscovery(siteOrigin = DEFAULT_SITE_ORIGIN) {
  return {
    name: 'aerofractal',
    version: '1.0.0',
    description: 'Public read-only MCP server for aerofractal macOS spatial window manager documentation, layout simulation, and URL scheme builder.',
    endpoint: `${siteOrigin}/mcp`,
    transport: 'streamable-http',
    protocolVersion: MCP_PROTOCOL_VERSION,
    authentication: { type: 'none' },
    openapi: `${siteOrigin}/openapi.json`,
    llmsTxt: `${siteOrigin}/llms.txt`,
    tools: MCP_TOOLS.map((t) => ({ name: t.name, description: t.description })),
  };
}

const VALID_PRESETS = new Set(['launch', 'dock-left', 'thirds', 'nested-tabs', 'zoomed']);

function runSimulation(input: {
  preset?: string;
  viewportWidth?: number;
  viewportHeight?: number;
  dropWindowId?: string;
  dropKind?: string;
  dropSide?: string;
  dropTargetId?: string;
}) {
  if (input.preset !== undefined && !VALID_PRESETS.has(input.preset)) {
    return { error: `Invalid preset "${input.preset}". Expected one of: launch, dock-left, thirds, nested-tabs, zoomed.` };
  }
  const preset = (input.preset ?? 'thirds') as
    | 'launch'
    | 'dock-left'
    | 'thirds'
    | 'nested-tabs'
    | 'zoomed';
  const w = Math.min(Math.max(Number(input.viewportWidth ?? 1440) || 1440, 320), 5120);
  const h = Math.min(Math.max(Number(input.viewportHeight ?? 900) || 900, 240), 2880);

  let state = createPresetState(preset);
  if (input.dropWindowId && input.dropKind) {
    const side = (['left', 'right', 'top', 'bottom'].includes(input.dropSide ?? '') ? input.dropSide : 'left') as Side;
    let zone: DropZone | null = null;
    if (input.dropKind === 'screen') zone = { kind: 'screen', side };
    else if (input.dropKind === 'desktop-edge') zone = { kind: 'desktop-edge', side };
    else if (input.dropKind === 'desktop-float') zone = { kind: 'desktop-float' };
    else if (input.dropKind === 'window' && input.dropTargetId) {
      zone = { kind: 'window', targetId: input.dropTargetId, side };
    } else if (input.dropKind === 'tab' && input.dropTargetId) {
      zone = { kind: 'tab', targetId: input.dropTargetId };
    }
    if (zone) {
      state = { ...state, root: planDrop(state.root, input.dropWindowId, zone), cameraNodeId: null, cameraRect: null };
    }
  }

  const layout = computeLayout(state, { x: 0, y: 0, w, h });
  return {
    preset,
    viewport: { width: w, height: h },
    cameraLabel: layout.cameraLabel,
    desktopRect: layout.desktopRect,
    windows: layout.windows.map((item) => ({
      id: item.window.id,
      app: item.window.app,
      rect: item.rect,
      isFloat: item.isFloat,
      isCollapsed: item.isCollapsed,
      isParked: item.isParked,
      tabGroupId: item.tabGroupId ?? null,
    })),
    seamCount: layout.seams.length,
    listTree: formatTreeAscii(state, layout),
  };
}

function executeMcpTool(name: string, args: Record<string, unknown>) {
  switch (name) {
    case 'list_commands': {
      const q = typeof args.query === 'string' ? args.query.trim().toLowerCase() : '';
      const category = typeof args.category === 'string' ? args.category : '';
      const filtered = COMMANDS.filter((c) => {
        if (category && c.category !== category) return false;
        if (!q) return true;
        return (
          c.name.toLowerCase().includes(q) ||
          c.summary.toLowerCase().includes(q) ||
          (c.chord?.toLowerCase().includes(q) ?? false) ||
          (c.url?.toLowerCase().includes(q) ?? false)
        );
      });
      const payload = { count: filtered.length, commands: filtered };
      return {
        content: [{ type: 'text', text: JSON.stringify(payload, null, 2) }],
        structuredContent: payload,
      };
    }
    case 'simulate_layout': {
      const sim = runSimulation({
        preset: typeof args.preset === 'string' ? args.preset : undefined,
        viewportWidth: typeof args.viewportWidth === 'number' ? args.viewportWidth : undefined,
        viewportHeight: typeof args.viewportHeight === 'number' ? args.viewportHeight : undefined,
        dropWindowId: typeof args.dropWindowId === 'string' ? args.dropWindowId : undefined,
        dropKind: typeof args.dropKind === 'string' ? args.dropKind : undefined,
        dropSide: typeof args.dropSide === 'string' ? args.dropSide : undefined,
        dropTargetId: typeof args.dropTargetId === 'string' ? args.dropTargetId : undefined,
      });
      if ('error' in sim) {
        return { error: { code: -32602, message: sim.error } };
      }
      return {
        content: [{ type: 'text', text: `${sim.listTree}\n\n${JSON.stringify(sim, null, 2)}` }],
        structuredContent: sim,
      };
    }
    case 'build_url_scheme': {
      const action = typeof args.action === 'string' ? args.action : '';
      const slot = typeof args.slot === 'number' ? args.slot : undefined;
      const built = buildAllowlistedUrl(action, slot);
      if (!built) {
        return { error: { code: -32602, message: 'Invalid action or slot (slot must be integer 1..9 for action "view").' } };
      }
      return {
        content: [{ type: 'text', text: `${built.command} (${built.url})` }],
        structuredContent: built,
      };
    }
    case 'get_macos_preflight': {
      return {
        content: [{ type: 'text', text: JSON.stringify(PREFLIGHT_DEFAULTS, null, 2) }],
        structuredContent: PREFLIGHT_DEFAULTS,
      };
    }
    default:
      return { error: { code: -32601, message: `Unknown tool: ${name}` } };
  }
}

async function handleMcpRequest(request: Request): Promise<Response> {
  const corsHeaders = {
    'Access-Control-Allow-Origin': '*',
    'Access-Control-Allow-Methods': 'POST, OPTIONS',
    'Access-Control-Allow-Headers': 'Content-Type, Accept, MCP-Protocol-Version, Mcp-Session-Id',
  };

  if (request.method === 'OPTIONS') {
    return new Response(null, { status: 204, headers: { ...SECURITY_HEADERS, ...corsHeaders } });
  }
  if (request.method !== 'POST') {
    return jsonResponse(
      { error: 'method_not_allowed', message: 'Use POST /mcp with JSON-RPC 2.0.' },
      405,
      { Allow: 'POST, OPTIONS', ...corsHeaders },
    );
  }

  let parsed: unknown;
  try {
    parsed = await request.json();
  } catch {
    return jsonResponse(
      { jsonrpc: '2.0', id: null, error: { code: -32700, message: 'Parse error: invalid JSON body.' } },
      400,
      corsHeaders,
    );
  }

  if (!parsed || typeof parsed !== 'object' || Array.isArray(parsed)) {
    return jsonResponse(
      { jsonrpc: '2.0', id: null, error: { code: -32600, message: 'Invalid Request: expected JSON-RPC 2.0 object.' } },
      400,
      corsHeaders,
    );
  }

  const body = parsed as { jsonrpc?: string; id?: string | number | null; method?: string; params?: Record<string, unknown> };
  const hasId = Object.prototype.hasOwnProperty.call(body, 'id');
  const id = body.id ?? null;
  if (body.jsonrpc !== '2.0' || typeof body.method !== 'string') {
    return jsonResponse(
      { jsonrpc: '2.0', id, error: { code: -32600, message: 'Invalid Request: expected jsonrpc "2.0" and method.' } },
      400,
      corsHeaders,
    );
  }

  // JSON-RPC 2.0 notifications omit `id` and expect no result payload (202 Accepted)
  if (!hasId) {
    return new Response(null, { status: 202, headers: { ...SECURITY_HEADERS, ...corsHeaders } });
  }

  switch (body.method) {
    case 'initialize':
      return jsonResponse(
        {
          jsonrpc: '2.0',
          id,
          result: {
            protocolVersion: MCP_PROTOCOL_VERSION,
            capabilities: { tools: { listChanged: false } },
            serverInfo: { name: 'aerofractal', version: '1.0.0' },
            instructions:
              'Public read-only MCP server for aerofractal (macOS Swift 6 spatial window manager). Use list_commands, simulate_layout, build_url_scheme, or get_macos_preflight.',
          },
        },
        200,
        { 'Cache-Control': 'no-store', 'MCP-Protocol-Version': MCP_PROTOCOL_VERSION, ...corsHeaders },
      );

    case 'notifications/initialized':
      return new Response(null, { status: 202, headers: { ...SECURITY_HEADERS, ...corsHeaders } });

    case 'ping':
      return jsonResponse({ jsonrpc: '2.0', id, result: {} }, 200, { 'Cache-Control': 'no-store', ...corsHeaders });

    case 'tools/list':
      return jsonResponse(
        { jsonrpc: '2.0', id, result: { tools: MCP_TOOLS } },
        200,
        { 'Cache-Control': 'no-store', ...corsHeaders },
      );

    case 'tools/call': {
      const params = body.params ?? {};
      const toolName = typeof params.name === 'string' ? params.name : '';
      const toolArgs =
        params.arguments && typeof params.arguments === 'object' && !Array.isArray(params.arguments)
          ? (params.arguments as Record<string, unknown>)
          : {};
      if (!toolName) {
        return jsonResponse(
          { jsonrpc: '2.0', id, error: { code: -32602, message: 'Missing params.name for tools/call.' } },
          200,
          { 'Cache-Control': 'no-store', ...corsHeaders },
        );
      }
      const outcome = executeMcpTool(toolName, toolArgs);
      if ('error' in outcome && outcome.error) {
        return jsonResponse({ jsonrpc: '2.0', id, error: outcome.error }, 200, { 'Cache-Control': 'no-store', ...corsHeaders });
      }
      return jsonResponse({ jsonrpc: '2.0', id, result: outcome }, 200, { 'Cache-Control': 'no-store', ...corsHeaders });
    }

    default:
      return jsonResponse(
        { jsonrpc: '2.0', id, error: { code: -32601, message: `Method not found: ${body.method}` } },
        200,
        { 'Cache-Control': 'no-store', ...corsHeaders },
      );
  }
}

/** Where to send a plain-http visitor. Only the edge sets cf-ray, so `wrangler dev` stays on http. */
function httpsUpgrade(request: Request): Response | null {
  if (!request.url.startsWith('http:') || !request.headers.has('cf-ray')) return null;
  return new Response(null, {
    status: request.method === 'GET' || request.method === 'HEAD' ? 301 : 308,
    headers: { Location: request.url.replace('http:', 'https:') },
  });
}

export async function handleRequest(request: Request, env?: Env): Promise<Response> {
  const upgrade = httpsUpgrade(request);
  if (upgrade) return upgrade;

  const url = new URL(request.url);
  const pathname = url.pathname;
  const siteOrigin = resolveSiteOrigin(env);
  const canonicalHost = new URL(siteOrigin).hostname.toLowerCase();

  if (LEGACY_REDIRECT_HOSTS.has(url.hostname.toLowerCase()) && url.hostname.toLowerCase() !== canonicalHost) {
    const target = `${siteOrigin}${url.pathname}${url.search}`;
    const status = request.method === 'GET' || request.method === 'HEAD' ? 301 : 308;
    return new Response(null, {
      status,
      headers: {
        Location: target,
        'Cache-Control': 'public, max-age=3600',
        ...SECURITY_HEADERS,
      },
    });
  }

  if (pathname === '/robots.txt') {
    if (request.method !== 'GET' && request.method !== 'HEAD') {
      return jsonResponse({ error: 'method_not_allowed' }, 405, { Allow: 'GET, HEAD' });
    }
    return new Response(buildRobotsTxt(siteOrigin), {
      status: 200,
      headers: {
        'Content-Type': 'text/plain; charset=utf-8',
        'Cache-Control': 'public, max-age=3600',
        ...SECURITY_HEADERS,
      },
    });
  }

  if (pathname === '/sitemap.xml') {
    if (request.method !== 'GET' && request.method !== 'HEAD') {
      return jsonResponse({ error: 'method_not_allowed' }, 405, { Allow: 'GET, HEAD' });
    }
    return new Response(buildSitemapXml(siteOrigin), {
      status: 200,
      headers: {
        'Content-Type': 'application/xml; charset=utf-8',
        'Cache-Control': 'public, max-age=3600',
        ...SECURITY_HEADERS,
      },
    });
  }

  if (pathname === '/llms.txt') {
    if (request.method !== 'GET' && request.method !== 'HEAD') {
      return jsonResponse({ error: 'method_not_allowed' }, 405, { Allow: 'GET, HEAD' });
    }
    return new Response(buildLlmsTxt(siteOrigin), {
      status: 200,
      headers: {
        'Content-Type': 'text/plain; charset=utf-8',
        'Cache-Control': 'public, max-age=3600',
        ...SECURITY_HEADERS,
      },
    });
  }

  // The health check stays open for uptime monitors.
  if (env?.API_LIMIT && pathname !== '/api/health' && (pathname === '/mcp' || pathname.startsWith('/api/'))) {
    const { success } = await env.API_LIMIT.limit({ key: request.headers.get('CF-Connecting-IP') ?? 'local' });
    if (!success) {
      return jsonResponse({ error: 'rate_limited', message: 'Too many requests. Wait a minute and try again.' }, 429, {
        'Retry-After': '60',
        'Cache-Control': 'no-store',
      });
    }
  }

  if (pathname === '/mcp') {
    return handleMcpRequest(request);
  }

  if (pathname === '/openapi.json') {
    if (request.method !== 'GET' && request.method !== 'HEAD') {
      return jsonResponse({ error: 'method_not_allowed' }, 405, { Allow: 'GET, HEAD' });
    }
    return jsonResponse(buildOpenApiSpec(siteOrigin), 200);
  }

  if (pathname === '/.well-known/mcp.json') {
    if (request.method !== 'GET' && request.method !== 'HEAD') {
      return jsonResponse({ error: 'method_not_allowed' }, 405, { Allow: 'GET, HEAD' });
    }
    return jsonResponse(buildMcpDiscovery(siteOrigin), 200);
  }

  if (pathname === '/api/health') {
    if (request.method !== 'GET' && request.method !== 'HEAD') {
      return jsonResponse({ error: 'method_not_allowed' }, 405, { Allow: 'GET, HEAD' });
    }
    return jsonResponse({ ok: true, service: 'aerofractal' }, 200, { 'Cache-Control': 'no-store' });
  }

  if (pathname === '/api/commands') {
    if (request.method !== 'GET' && request.method !== 'HEAD') {
      return jsonResponse({ error: 'unauthorized', message: 'Mutating API endpoints require authentication.' }, 401);
    }
    const q = (url.searchParams.get('q') ?? '').trim().toLowerCase();
    const category = url.searchParams.get('category') ?? '';
    const filtered = COMMANDS.filter((c) => {
      if (category && c.category !== category) return false;
      if (!q) return true;
      return (
        c.name.toLowerCase().includes(q) ||
        c.summary.toLowerCase().includes(q) ||
        (c.chord?.toLowerCase().includes(q) ?? false) ||
        (c.url?.toLowerCase().includes(q) ?? false)
      );
    });
    return jsonResponse({
      count: filtered.length,
      commands: filtered,
      urlAllowlist: URL_ACTIONS.map((a) => (a.needsSlot ? 'aerofractal://view/1..9' : `aerofractal://${a.id}`)),
    });
  }

  if (pathname === '/api/preflight-defaults') {
    if (request.method !== 'GET' && request.method !== 'HEAD') {
      return jsonResponse({ error: 'unauthorized', message: 'Mutating API endpoints require authentication.' }, 401);
    }
    return jsonResponse(PREFLIGHT_DEFAULTS);
  }

  if (pathname === '/api/layout/simulate') {
    if (request.method !== 'POST') {
      return jsonResponse({ error: 'method_not_allowed', message: 'Use POST /api/layout/simulate.' }, 405, { Allow: 'POST' });
    }
    let payload: Record<string, unknown> = {};
    try {
      const text = await request.text();
      if (text.trim().length > 0) {
        const parsed: unknown = JSON.parse(text);
        if (!parsed || typeof parsed !== 'object' || Array.isArray(parsed)) {
          return jsonResponse({ error: 'invalid_json', message: 'Request body must be a JSON object.' }, 400);
        }
        payload = parsed as Record<string, unknown>;
      }
    } catch {
      return jsonResponse({ error: 'invalid_json', message: 'Request body must be valid JSON.' }, 400);
    }
    const vp = (payload.viewport as { width?: number; height?: number } | undefined) ?? {};
    const drop = (payload.drop as { windowId?: string; kind?: string; side?: string; targetId?: string } | undefined) ?? {};
    const sim = runSimulation({
      preset: typeof payload.preset === 'string' ? payload.preset : undefined,
      viewportWidth: vp.width,
      viewportHeight: vp.height,
      dropWindowId: drop.windowId,
      dropKind: drop.kind,
      dropSide: drop.side,
      dropTargetId: drop.targetId,
    });
    if ('error' in sim) {
      return jsonResponse({ error: 'invalid_request', message: sim.error }, 400);
    }
    return jsonResponse(sim, 200, { 'Cache-Control': 'no-store' });
  }

  const pro = await handlePro(request, env ?? {}, 'aerofractal', siteOrigin);
  if (pro) return pro;

  // Any other /api/* route: fail-closed 401 for mutating verbs, clean JSON 404 for GET/HEAD
  if (pathname === '/api' || pathname.startsWith('/api/')) {
    if (request.method !== 'GET' && request.method !== 'HEAD') {
      return jsonResponse({ error: 'unauthorized', message: 'Authentication required for mutating API endpoints.' }, 401);
    }
    return jsonResponse({ error: 'not_found', message: `No public API route at ${pathname}.`, path: pathname }, 404);
  }

  if (env?.ASSETS) {
    const isVideo = pathname.endsWith('.mp4');
    const found = await env.ASSETS.fetch(request);
    const assetResponse = isVideo ? await withByteRange(request, found) : found;
    const secured = withSecurityHeaders(assetResponse);
    if (secured.status === 200 || secured.status === 206) {
      if (pathname.startsWith('/_astro/')) {
        secured.headers.set('Cache-Control', 'public, max-age=31536000, immutable');
      } else if (pathname.startsWith('/samples/') || pathname === '/favicon.svg' || pathname === '/icon.png' || pathname === '/og-image.png' || pathname === '/og-image.webp') {
        secured.headers.set('Cache-Control', 'public, max-age=86400, stale-while-revalidate=604800');
      }
    }
    return secured;
  }

  return jsonResponse({ error: 'not_found', path: pathname }, 404);
}

export default {
  fetch: handleRequest,
};
