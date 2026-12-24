// The site's own config plus two routes that exist only while rendering media. `pnpm build` never sees them.
// Their paths must not match a file in this folder, or Vite serves the file instead.
import { fileURLToPath } from 'node:url';
import site from '../astro.config.mjs';

const page = (name) => fileURLToPath(new URL(name, import.meta.url));

export default {
  ...site,
  devToolbar: { enabled: false },
  integrations: [
    ...site.integrations,
    {
      name: 'media-routes',
      hooks: {
        'astro:config:setup': ({ injectRoute }) => {
          injectRoute({ pattern: '/render-film', entrypoint: page('film.astro') });
          injectRoute({ pattern: '/render-gallery', entrypoint: page('gallery.astro') });
        },
      },
    },
  ],
};
