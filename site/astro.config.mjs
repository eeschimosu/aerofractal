import { defineConfig } from 'astro/config';
import cspHashes from './scripts/csp-hashes.mjs';
import react from '@astrojs/react';
import tailwindcss from '@tailwindcss/vite';

const SITE_URL = (process.env.SITE_URL || 'https://aerofractal.iglustar.io').replace(/\/$/, '');

export default defineConfig({
  site: SITE_URL,
  trailingSlash: 'never',
  build: {
    format: 'file',
  },
  integrations: [react(), cspHashes()],
  vite: {
    plugins: [tailwindcss()],
    // The CSP allows fonts from this origin only, so none may be inlined as data: URIs
    build: { assetsInlineLimit: (file) => (file.endsWith('.woff2') ? false : undefined) },
  },
});
