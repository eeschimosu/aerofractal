# aerofractal Domain & Cloudflare Workers Routing

The interactive website and documentation live at `https://aerofractal.ichim.me` (env-driven via `SITE_URL` so custom domain cutovers such as `aerofractal.app` require only a config/env update).

## 1. Domain & Routing Architecture

| Host / Path | Target | Purpose |
|---|---|---|
| `aerofractal.ichim.me` (or custom `SITE_URL`) | Cloudflare Workers Static Assets (`site/dist`) | Flagship landing page, interactive Fractal Workbench, `/guide`, `/commands`, OpenAPI 3.1, and Streamable HTTP MCP (`/mcp`) |
| `releases` / GitHub Releases | Signed universal `.dmg` / `.zip` | Notarized macOS release binaries, SHA-256 checksums, Homebrew Cask source |

## 2. Cloudflare Workers Configuration (`site/wrangler.jsonc`)

- Uses **Cloudflare Workers Static Assets** (`assets.directory = "./dist"`, `assets.not_found_handling = "404-page"`, `assets.html_handling = "drop-trailing-slash"`).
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
