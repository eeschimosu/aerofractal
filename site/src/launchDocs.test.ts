import { describe, expect, it } from 'vitest';
import DIRECTORIES from '../../docs/DIRECTORIES_AND_BACKLINKS.md?raw';
import PACK from '../../docs/LAUNCH_PACK.md?raw';
import SOCIAL_TEXT from '../../docs/SOCIAL_30D.json?raw';

const SITE = 'https://aerofractal.iglustar.io';
// Paths only; nothing here is loaded
const SITE_FILES = Object.keys({ ...import.meta.glob('./pages/*.astro'), ...import.meta.glob('../public/*', { query: '?url' }) });
const DOC_FILES = Object.keys(import.meta.glob('../../docs/**/*.{md,json}'));

interface Post {
  day: number;
  date: string;
  weekday: string;
  platform: string;
  format: string;
  gate: string;
  status: string;
  title?: string;
  body?: string;
  write_by_hand_from?: string[];
  link: string;
  asset?: string;
  subreddit?: string;
}
interface Short {
  id: string;
  duration_s: number;
  gate: string;
  status: string;
  beats: { from_s: number; to_s: number }[];
}
const SOCIAL = JSON.parse(SOCIAL_TEXT) as { gates: Record<string, string>; calendar: Post[]; shorts: Short[] };

const DAY_MS = 86_400_000;
const DAY_ONE = Date.parse('2027-01-04T00:00:00Z');
const RELEASE_DAY = 8;

describe('social calendar', () => {
  it('covers all 30 days with matching dates and weekdays', () => {
    expect(new Set(SOCIAL.calendar.map((p) => p.day)).size).toBe(30);
    for (const post of SOCIAL.calendar) {
      const date = new Date(DAY_ONE + (post.day - 1) * DAY_MS);
      expect(post.date).toBe(date.toISOString().slice(0, 10));
      expect(post.weekday).toBe(date.toLocaleDateString('en-US', { weekday: 'long', timeZone: 'UTC' }));
    }
  });

  it('holds every post as a draft behind a known gate that its date respects', () => {
    for (const post of [...SOCIAL.calendar, ...SOCIAL.shorts]) {
      expect(post.status).toBe('draft');
      expect(Object.keys(SOCIAL.gates)).toContain(post.gate);
    }
    for (const post of SOCIAL.calendar) {
      if (post.gate === 'release') expect(post.day).toBeGreaterThanOrEqual(RELEASE_DAY);
      if (post.gate === 'repo_30_days') expect(post.date >= '2027-01-21').toBe(true);
      expect(Boolean(post.body) || Boolean(post.write_by_hand_from?.length)).toBe(true);
    }
  });

  it('keeps X posts within 280 characters, counting the link as 23 and a space', () => {
    for (const post of SOCIAL.calendar.filter((p) => p.platform === 'x')) {
      expect([...(post.body ?? '')].length + 24, `day ${post.day}`).toBeLessThanOrEqual(280);
    }
  });

  it('gives every short a script with beats that run end to end', () => {
    const ids = SOCIAL.shorts.map((s) => s.id);
    for (const post of SOCIAL.calendar.filter((p) => p.format === 'short')) expect(ids).toContain(post.asset);
    for (const short of SOCIAL.shorts) {
      expect(short.beats[0].from_s).toBe(0);
      short.beats.slice(1).forEach((beat, i) => expect(beat.from_s).toBe(short.beats[i].to_s));
      expect(short.beats.at(-1)?.to_s).toBe(short.duration_s);
    }
  });

  it('follows the venue rules the launch pack records', () => {
    const on = (subreddit: string) => SOCIAL.calendar.filter((p) => p.subreddit === subreddit);
    for (const post of on('r/macapps')) expect(post.title).toMatch(/^\[OS\] /);
    for (const post of on('r/macos')) expect(post.weekday).toBe('Saturday');
    for (const post of on('r/unixporn')) expect(post.title).toMatch(/^\[aerofractal\] /);
    for (const post of SOCIAL.calendar.filter((p) => p.platform === 'hacker-news')) {
      expect(post.title).toMatch(/^Show HN: /);
      expect(post.title?.length).toBeLessThanOrEqual(80);
      expect(post.body).toBeUndefined();
    }
  });
});

describe('launch pack and directory listings', () => {
  it('fits the Product Hunt limits', () => {
    const description = PACK.match(/<!-- ph-description -->([\s\S]*?)<!-- \/ph-description -->/)?.[1].trim() ?? '';
    expect(description.length).toBeGreaterThan(0);
    expect(description.length).toBeLessThanOrEqual(500);
    const tagline = PACK.match(/\| Tagline \| 60 \| `(.+?)` \|/)?.[1] ?? '';
    expect(tagline.length).toBeGreaterThan(0);
    expect(tagline.length).toBeLessThanOrEqual(60);
  });

  it('uses the canonical host and only links to pages and files that exist', () => {
    for (const text of [PACK, DIRECTORIES, SOCIAL_TEXT]) {
      expect(text).not.toContain('ichim.me');
      for (const [, path] of text.matchAll(/https:\/\/aerofractal\.iglustar\.io(\/[\w./-]*)?/g)) {
        const page = (path ?? '/').replace(/[.]$/, '');
        const file = page === '/' ? './pages/index.astro' : /\.\w+$/.test(page) ? `../public${page}` : `./pages${page}.astro`;
        expect(SITE_FILES, `${SITE}${page}`).toContain(file);
      }
    }
    for (const text of [PACK, DIRECTORIES]) {
      for (const [, target] of text.matchAll(/\]\((?!https?:|#)([^)#]+)\)/g)) {
        expect(DOC_FILES).toContain(`../../docs/${target}`);
      }
    }
  });

  it('has a valid applications.json entry', () => {
    const entry = JSON.parse(DIRECTORIES.match(/```json\n([\s\S]*?)```/)?.[1] ?? 'null') as Record<string, unknown>;
    expect(entry.official_site).toBe(SITE);
    expect(entry.short_description).toMatch(/\.$/);
  });
});
