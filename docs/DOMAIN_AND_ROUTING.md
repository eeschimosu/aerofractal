# aerofractal Domain & Cloudflare Workers Routing

The canonical interactive website and documentation live at `https://aerofractal.iglustar.io` (env-driven via `SITE_URL`). The legacy host `https://aerofractal.ichim.me` stays attached as a Cloudflare custom domain and issues a `301` (`308` for non-GET/HEAD) redirect to `https://aerofractal.iglustar.io` so existing links never break.

## 1. Domain & Routing Architecture

| Host / Path | Target | Purpose |
|---|---|---|
| `aerofractal.iglustar.io` (canonical `SITE_URL`) | Cloudflare Workers Static Assets (`site/dist`) | Flagship landing page, interactive Fractal Workbench, `/guide`, `/commands`, OpenAPI 3.1, and Streamable HTTP MCP (`/mcp`) |
| `aerofractal.ichim.me` (legacy redirect) | Same Cloudflare Worker (`301` / `308` → `https://aerofractal.iglustar.io`) | Preserves all previous links and bookmarks |
| GitHub Releases | Signed universal `.dmg` / `.zip` | Notarized macOS release binaries, SHA-256 checksums, Homebrew Cask source |

## 2. Cloudflare Workers Configuration (`site/wrangler.jsonc`)

- Uses **Cloudflare Workers Static Assets** (`assets.directory = "./dist"`, `assets.not_found_handling = "404-page"`, `assets.html_handling = "drop-trailing-slash"`, `assets.run_worker_first = true`).
- Enforces `workers_dev: false` so preview `*.workers.dev` hostnames are not exposed.
- Keeps the Cloudflare account ID out of source control — supply `CLOUDFLARE_ACCOUNT_ID` via the environment when deploying.
- Drives canonical URLs, `robots.txt`, `sitemap.xml`, `llms.txt`, `openapi.json`, and `/.well-known/mcp.json` from `SITE_URL`.

## 3. Build & Deploy

```bash
cd site
pnpm install --frozen-lockfile
pnpm typecheck && pnpm lint && pnpm test && pnpm build
CLOUDFLARE_ACCOUNT_ID="<your-account-id>" npx wrangler deploy
```
