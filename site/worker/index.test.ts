import { describe, expect, it } from 'vitest';
import LLMS_TXT from '../public/llms.txt?raw';
import { handleRequest } from './index';

describe('aerofractal Cloudflare Worker (OpenAPI, MCP, API & security)', () => {
  it('serves /robots.txt directly with User-agent, Allow, and Sitemap directives', async () => {
    const res = await handleRequest(new Request('https://aerofractal.iglustar.io/robots.txt'));
    expect(res.status).toBe(200);
    expect(res.headers.get('content-type')).toContain('text/plain');
    expect(res.headers.get('strict-transport-security')).toContain('max-age=');
    const body = await res.text();
    expect(body).toContain('User-agent: *');
    expect(body).toContain('Allow: /');
    expect(body).toContain('Sitemap: https://aerofractal.iglustar.io/sitemap.xml');
  });

  it('serves valid OpenAPI 3.1 JSON with all security headers', async () => {
    const res = await handleRequest(new Request('https://aerofractal.iglustar.io/openapi.json'));
    expect(res.status).toBe(200);
    expect(res.headers.get('strict-transport-security')).toContain('max-age=');
    expect(res.headers.get('x-frame-options')).toBe('DENY');
    expect(res.headers.get('x-content-type-options')).toBe('nosniff');
    expect(res.headers.get('content-security-policy')).toContain("default-src 'self'");
    const body = (await res.json()) as { openapi: string; paths: Record<string, unknown> };
    expect(body.openapi).toBe('3.1.0');
    expect(body.paths['/mcp']).toBeDefined();
    expect(body.paths['/api/commands']).toBeDefined();
  });

  it('serves /.well-known/mcp.json discovery metadata', async () => {
    const res = await handleRequest(new Request('https://aerofractal.iglustar.io/.well-known/mcp.json'));
    expect(res.status).toBe(200);
    const body = (await res.json()) as { endpoint: string; transport: string; tools: unknown[] };
    expect(body.endpoint).toBe('https://aerofractal.iglustar.io/mcp');
    expect(body.transport).toBe('streamable-http');
    expect(body.tools.length).toBeGreaterThanOrEqual(4);
  });

  it('returns clean JSON 404 on GET /api/__nonexistent__ and fail-closed 401 on mutating /api/* writes', async () => {
    const notFound = await handleRequest(new Request('https://aerofractal.iglustar.io/api/__nonexistent__'));
    expect(notFound.status).toBe(404);
    expect(notFound.headers.get('content-type')).toContain('application/json');
    const nfBody = (await notFound.json()) as { error: string; path: string };
    expect(nfBody.error).toBe('not_found');
    expect(nfBody.path).toBe('/api/__nonexistent__');

    const unauth = await handleRequest(
      new Request('https://aerofractal.iglustar.io/api/presets', { method: 'POST', body: '{}' }),
    );
    expect(unauth.status).toBe(401);
  });

  it('handles Streamable HTTP MCP initialize, tools/list, and tools/call', async () => {
    const initRes = await handleRequest(
      new Request('https://aerofractal.iglustar.io/mcp', {
        method: 'POST',
        headers: { 'Content-Type': 'application/json' },
        body: JSON.stringify({ jsonrpc: '2.0', id: 1, method: 'initialize', params: {} }),
      }),
    );
    expect(initRes.status).toBe(200);
    const initBody = (await initRes.json()) as { result: { serverInfo: { name: string } } };
    expect(initBody.result.serverInfo.name).toBe('aerofractal');

    const listRes = await handleRequest(
      new Request('https://aerofractal.iglustar.io/mcp', {
        method: 'POST',
        headers: { 'Content-Type': 'application/json' },
        body: JSON.stringify({ jsonrpc: '2.0', id: 2, method: 'tools/list' }),
      }),
    );
    const listBody = (await listRes.json()) as { result: { tools: { name: string }[] } };
    expect(listBody.result.tools.map((t) => t.name)).toContain('simulate_layout');

    const callRes = await handleRequest(
      new Request('https://aerofractal.iglustar.io/mcp', {
        method: 'POST',
        headers: { 'Content-Type': 'application/json' },
        body: JSON.stringify({
          jsonrpc: '2.0',
          id: 3,
          method: 'tools/call',
          params: { name: 'build_url_scheme', arguments: { action: 'view', slot: 3 } },
        }),
      }),
    );
    const callBody = (await callRes.json()) as { result: { structuredContent: { url: string; command: string } } };
    expect(callBody.result.structuredContent.url).toBe('aerofractal://view/3');
    expect(callBody.result.structuredContent.command).toBe('open aerofractal://view/3');

    const simRes = await handleRequest(
      new Request('https://aerofractal.iglustar.io/mcp', {
        method: 'POST',
        headers: { 'Content-Type': 'application/json' },
        body: JSON.stringify({
          jsonrpc: '2.0',
          id: 4,
          method: 'tools/call',
          params: { name: 'simulate_layout', arguments: { preset: 'thirds', dropWindowId: 'notes', dropKind: 'tab', dropTargetId: 'finder' } },
        }),
      }),
    );
    const simBody = (await simRes.json()) as { result: { structuredContent: { listTree: string } } };
    expect(simBody.result.structuredContent.listTree).toContain('tabs');

    const notifyRes = await handleRequest(
      new Request('https://aerofractal.iglustar.io/mcp', {
        method: 'POST',
        headers: { 'Content-Type': 'application/json' },
        body: JSON.stringify({ jsonrpc: '2.0', method: 'notifications/initialized' }),
      }),
    );
    expect(notifyRes.status).toBe(202);

    const pingRes = await handleRequest(
      new Request('https://aerofractal.iglustar.io/mcp', {
        method: 'POST',
        headers: { 'Content-Type': 'application/json' },
        body: JSON.stringify({ jsonrpc: '2.0', id: 5, method: 'ping' }),
      }),
    );
    expect(pingRes.status).toBe(200);

    const badGet = await handleRequest(new Request('https://aerofractal.iglustar.io/mcp', { method: 'GET' }));
    expect(badGet.status).toBe(405);
  });

  it('serves /api/commands, /api/preflight-defaults, and validates /api/layout/simulate', async () => {
    const cmdRes = await handleRequest(new Request('https://aerofractal.iglustar.io/api/commands?q=zoom'));
    expect(cmdRes.status).toBe(200);
    const cmdBody = (await cmdRes.json()) as { count: number; commands: { name: string }[] };
    expect(cmdBody.count).toBeGreaterThanOrEqual(4);

    const pfRes = await handleRequest(new Request('https://aerofractal.iglustar.io/api/preflight-defaults'));
    expect(pfRes.status).toBe(200);
    const pfBody = (await pfRes.json()) as { conflicts: unknown[]; shellFixSnippet: string };
    expect(pfBody.conflicts.length).toBeGreaterThanOrEqual(5);
    expect(pfBody.shellFixSnippet).toContain('AppleActionOnDoubleClick');

    const okSim = await handleRequest(
      new Request('https://aerofractal.iglustar.io/api/layout/simulate', {
        method: 'POST',
        headers: { 'Content-Type': 'application/json' },
        body: JSON.stringify({ preset: 'nested-tabs', viewport: { width: 1280, height: 800 } }),
      }),
    );
    expect(okSim.status).toBe(200);
    const okSimBody = (await okSim.json()) as { listTree: string };
    expect(okSimBody.listTree).toContain('tabs');

    const badSim = await handleRequest(
      new Request('https://aerofractal.iglustar.io/api/layout/simulate', {
        method: 'POST',
        headers: { 'Content-Type': 'application/json' },
        body: JSON.stringify({ preset: 'does-not-exist' }),
      }),
    );
    expect(badSim.status).toBe(400);
  });

  it('caches the social card in both formats for a day', async () => {
    const ASSETS = { fetch: async () => new Response('image') };
    for (const path of ['/og-image.webp', '/og-image.png']) {
      const res = await handleRequest(new Request(`https://aerofractal.iglustar.io${path}`), { ASSETS });
      expect(res.headers.get('cache-control')).toContain('max-age=86400');
    }
  });

  it('answers byte ranges for the demo video, which Safari needs to play it', async () => {
    const ASSETS = { fetch: async () => new Response('0123456789', { headers: { 'Content-Type': 'video/mp4' } }) };
    const get = (range?: string) =>
      handleRequest(
        new Request('https://aerofractal.iglustar.io/samples/demo.mp4', { headers: range ? { Range: range } : {} }),
        { ASSETS },
      );
    for (const [range, body, contentRange] of [
      ['bytes=0-1', '01', 'bytes 0-1/10'],
      ['bytes=4-', '456789', 'bytes 4-9/10'],
      ['bytes=8-99', '89', 'bytes 8-9/10'],
      ['bytes=-3', '789', 'bytes 7-9/10'],
    ]) {
      const res = await get(range);
      expect(res.status, range).toBe(206);
      expect(res.headers.get('content-range')).toBe(contentRange);
      expect(res.headers.get('content-type')).toBe('video/mp4');
      expect(res.headers.get('cache-control')).toContain('max-age=86400');
      expect(res.headers.get('x-content-type-options')).toBe('nosniff');
      expect(await res.text()).toBe(body);
    }
    expect((await get('bytes=10-')).status).toBe(416);
    for (const range of [undefined, 'bytes=5-2', 'bytes=0-1,4-5']) {
      const res = await get(range);
      expect(res.status).toBe(200);
      expect(res.headers.get('accept-ranges')).toBe('bytes');
      expect(await res.text()).toBe('0123456789');
    }
  });

  it('redirects legacy aerofractal.ichim.me requests to canonical https://aerofractal.iglustar.io', async () => {
    const getRes = await handleRequest(new Request('https://aerofractal.ichim.me/guide?tab=cli'));
    expect(getRes.status).toBe(301);
    expect(getRes.headers.get('location')).toBe('https://aerofractal.iglustar.io/guide?tab=cli');
    expect(getRes.headers.get('strict-transport-security')).toContain('max-age=');

    const postRes = await handleRequest(
      new Request('https://aerofractal.ichim.me/mcp', { method: 'POST', body: '{}' }),
    );
    expect(postRes.status).toBe(308);
    expect(postRes.headers.get('location')).toBe('https://aerofractal.iglustar.io/mcp');
  });

  it('supports env-driven SITE_URL override for custom domain cutovers', async () => {
    const mockEnv = {
      SITE_URL: 'https://aerofractal.app',
      ASSETS: { fetch: async () => new Response('ok') },
    };
    const robotsRes = await handleRequest(new Request('https://aerofractal.app/robots.txt'), mockEnv);
    expect(await robotsRes.text()).toContain('Sitemap: https://aerofractal.app/sitemap.xml');

    const sitemapRes = await handleRequest(new Request('https://aerofractal.app/sitemap.xml'), mockEnv);
    expect(sitemapRes.status).toBe(200);
    const sitemap = await sitemapRes.text();
    expect(sitemap).toContain('<loc>https://aerofractal.app/guide</loc>');
    expect(sitemap).toContain('<loc>https://aerofractal.app/terms</loc>');

    const llmsRes = await handleRequest(new Request('https://aerofractal.app/llms.txt'), mockEnv);
    expect(llmsRes.status).toBe(200);
    expect(await llmsRes.text()).toContain('https://aerofractal.app/mcp');

    const mcpRes = await handleRequest(new Request('https://aerofractal.app/.well-known/mcp.json'), mockEnv);
    const mcpBody = (await mcpRes.json()) as { endpoint: string; openapi: string };
    expect(mcpBody.endpoint).toBe('https://aerofractal.app/mcp');
    expect(mcpBody.openapi).toBe('https://aerofractal.app/openapi.json');
  });

  it('rejects null/non-object JSON payloads cleanly, handles generic MCP notifications, and sets immutable cache on /_astro/*', async () => {
    const nullMcp = await handleRequest(
      new Request('https://aerofractal.iglustar.io/mcp', {
        method: 'POST',
        headers: { 'Content-Type': 'application/json' },
        body: 'null',
      }),
    );
    expect(nullMcp.status).toBe(400);
    const nullMcpBody = (await nullMcp.json()) as { error: { code: number } };
    expect(nullMcpBody.error.code).toBe(-32600);

    const cancelNotif = await handleRequest(
      new Request('https://aerofractal.iglustar.io/mcp', {
        method: 'POST',
        headers: { 'Content-Type': 'application/json' },
        body: JSON.stringify({ jsonrpc: '2.0', method: 'notifications/cancelled', params: { requestId: 1 } }),
      }),
    );
    expect(cancelNotif.status).toBe(202);

    const nullSim = await handleRequest(
      new Request('https://aerofractal.iglustar.io/api/layout/simulate', {
        method: 'POST',
        headers: { 'Content-Type': 'application/json' },
        body: 'null',
      }),
    );
    expect(nullSim.status).toBe(400);

    const assetEnv = {
      SITE_URL: 'https://aerofractal.iglustar.io',
      ASSETS: { fetch: async () => new Response('console.log(1)', { status: 200, headers: { 'Content-Type': 'text/javascript' } }) },
    };
    const hashed = await handleRequest(new Request('https://aerofractal.iglustar.io/_astro/app.abc123.js'), assetEnv);
    expect(hashed.headers.get('cache-control')).toBe('public, max-age=31536000, immutable');
  });

  it('answers GET /api/health with 200 JSON and refuses writes', async () => {
    const res = await handleRequest(new Request('https://aerofractal.iglustar.io/api/health'));
    expect(res.status).toBe(200);
    expect(res.headers.get('content-type')).toContain('application/json');
    expect(res.headers.get('cache-control')).toBe('no-store');
    expect(await res.json()).toEqual({ ok: true, service: 'aerofractal' });

    const post = await handleRequest(new Request('https://aerofractal.iglustar.io/api/health', { method: 'POST' }));
    expect(post.status).toBe(405);
  });

  it('limits /api and /mcp per visitor, and leaves the health check and pages open', async () => {
    const keys: string[] = [];
    const env = {
      ASSETS: { fetch: async () => new Response('page') },
      API_LIMIT: {
        limit: async ({ key }: { key: string }) => {
          keys.push(key);
          return { success: false };
        },
      },
    };
    const get = (path: string, init: RequestInit = {}) =>
      handleRequest(new Request(`https://aerofractal.iglustar.io${path}`, { headers: { 'CF-Connecting-IP': '192.0.2.7' }, ...init }), env);
    for (const res of [await get('/api/commands'), await get('/api/lead', { method: 'POST' }), await get('/mcp', { method: 'POST' })]) {
      expect(res.status).toBe(429);
      expect(res.headers.get('retry-after')).toBe('60');
    }
    expect(keys[0]).toBe('192.0.2.7');
    expect((await get('/api/health')).status).toBe(200);
    expect((await get('/llms.txt')).status).toBe(200);
  });

  it('serves llms.txt with source install steps, equal to the static copy', async () => {
    const body = await (await handleRequest(new Request('https://aerofractal.iglustar.io/llms.txt'))).text();
    expect(body).toContain('git clone https://github.com/eeschimosu/aerofractal.git');
    expect(body).not.toMatch(/coming soon/i);
    expect(LLMS_TXT.trim()).toBe(body.trim());
  });
});
