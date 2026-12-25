# aerofractal launch pack

Status: draft. Nothing in this file has been posted, submitted or published. Venue rules were checked on 24 December 2026.

Companion files: [SOCIAL_30D.json](SOCIAL_30D.json) (calendar and ten short video scripts), [DIRECTORIES_AND_BACKLINKS.md](DIRECTORIES_AND_BACKLINKS.md) (listings), [RELEASE_PACK.md](RELEASE_PACK.md) (build, sign, notarize, cask).

## 1. Where it stands

| Item | State on 24 December 2026 |
|---|---|
| Website, playground, config converter | Live at `https://aerofractal.iglustar.io` |
| Source | Public, MIT, 648 unit tests |
| GitHub Release | None. **This blocks Show HN, Product Hunt, r/macapps and every app directory** |
| Notarized DMG | Built, but older than the latest fixes in the app. Build a new one before publishing |
| Homebrew | No tap and no cask |
| Repository age | Created 22 December 2026. Some venues want 30 days, so 21 January 2027 |
| Stars | 1 |

**Recommendation:** publish the release first, then launch. The website can be shared today; the app can't be downloaded, and Show HN asks for something people can try.

## 2. Positioning

**One line:** a window manager for the Mac where windows float until you dock them.

**Who it is for:** people who tried a tiling manager and turned it off because it rearranged everything, and people on snapping tools who want the layout to stay.

**What only it does:**

1. Launch moves nothing. The Desktop is one tile in the layout, and undocked windows keep floating on it.
2. One layout per display with a camera, in place of workspaces. Step in, step out, save nine views.
3. Your old config comes along. `/config` converts AeroSpace, yabai and skhd files and lets you press the keys before you install.

### Against the alternatives

| | aerofractal | AeroSpace | yabai | Rectangle |
|---|---|---|---|---|
| At launch | Moves nothing | Tiles open windows | Tiles, if set to `bsp` | Moves nothing |
| Layout | Tree with a Desktop tile | Tree per workspace | Binary tree per Space | None kept; windows are placed one at a time |
| More room | Camera and nine saved views | Its own workspaces | macOS Spaces | macOS Spaces |
| Resizing neighbours | Drag the gap | Keys, or drag a window edge | Keys, or drag | No |
| Tabs across apps | Yes | Stacked layout | Stack | No |
| Config | TOML, compatible with most of AeroSpace’s | TOML | Shell script, usually with skhd | Settings window |
| System Integrity Protection | Stays on | Stays on | Stays on for tiling; some features need it partly off | Stays on |
| Licence and price | MIT, free | MIT, free | MIT, free | MIT, free; Rectangle Pro is paid |
| Maturity | New | Widely used, public beta | Years of use | Years of use |

**Say this when asked**

- *Why not AeroSpace?* Use AeroSpace if you like workspaces. aerofractal is a fork of it, for people who want one layout and floating windows.
- *Why not yabai?* yabai can do things aerofractal can’t, such as moving Spaces, and some of those need SIP partly disabled.
- *Why not Rectangle?* Rectangle is simpler, and enough if you place a window and move on.

**Don’t say**

- That Rectangle can’t tile. It has Tile in Rows and Columns; it doesn’t re-tile on its own.
- That yabai needs SIP off. Only some features do.
- That aerofractal is faster than anything. Nobody has measured it.
- That every config converts completely. The page lists what it leaves out, and that is the better story.

## 3. Checklist

### Release (needs the owner’s go)

- [ ] Run the two acceptance scripts on real windows: [v0.4](plans/v0.4-first-run-like-trellis.md) and [v0.5](plans/v0.5-pro-features.md).
- [ ] Rebuild, sign, notarize and staple the DMG from the current `main` ([RELEASE_PACK.md](RELEASE_PACK.md), sections 1 and 2).
- [ ] Install it on a Mac that has never run aerofractal. Check Gatekeeper, both permission prompts and Setup & Diagnostics.
- [ ] Create the GitHub Release as a draft, check the hashes, publish.
- [ ] Update the website: file, size, SHA-256, a real download button, `llms.txt`.
- [ ] Turn on private vulnerability reporting in the repository settings.
- [ ] Go through the open Dependabot alerts (45 on 24 December) and fix or dismiss each with a reason.

### Homebrew

- [ ] Create `eeschimosu/homebrew-tap` with the cask from RELEASE_PACK.md. A personal tap has no popularity bar.
- [ ] Document the full name: `brew install --cask eeschimosu/tap/aerofractal`. Homebrew 6 asks people to trust third-party taps; the full name trusts this one cask only.
- [ ] Leave the official `homebrew/cask` for later. A cask submitted by its own author needs 90 forks, 90 watchers or 225 stars, a repository at least 30 days old, and a build that passes Gatekeeper.

### Domain and pages

- [x] `https://aerofractal.iglustar.io` serves `/`, `/config`, `/guide`, `/commands` and `/privacy`.
- [x] The old host redirects.
- [x] `sitemap.xml`, `robots.txt`, `llms.txt`, the OpenAPI file and the MCP endpoint answer.
- [ ] Repository topics: add `macos-app`, `menubar`, `swift6` and `yabai` (limit 20, six in use).

### Material to record

- [ ] 30 seconds on real windows, no sound: start, dock left, dock right, drag a gap, make a tab, zoom, show everything.
- [ ] 20 seconds of `/config`: paste, press two keys, download.
- [ ] Three stills at 1270 × 760 for Product Hunt.
- [ ] A 240 × 240 icon under 2 MB.

## 4. Suggested order

| Day | Date | What |
|---|---|---|
| 1 | Mon 4 Jan | Share the browser demo and the converter. Send MacStories a signed build and a pitch |
| 8 | Mon 11 Jan | GitHub Release and Homebrew tap |
| 9 | Tue 12 Jan | Show HN |
| 11 | Thu 14 Jan | r/macapps |
| 12 | Fri 15 Jan | r/unixporn |
| 13 | Sat 16 Jan | r/macos (promotion is Saturdays only) |
| 16 | Tue 19 Jan | Product Hunt |
| 18 | Thu 21 Jan | Repository is 30 days old. r/commandline opens up from here |

Late December is a poor time to launch: reviewers are away and Show HN gets one good chance.

## 5. Show HN

Hacker News doesn’t accept generated or AI-edited text, for posts or comments. So this section holds facts, not a draft. Type the post yourself.

**Before you post**

- The download works from a clean Mac. Show HN is for things people can try.
- Your account is not brand new. New accounts are restricted from posting Show HNs.
- Nobody has been asked to vote or comment.

**Title:** starts with `Show HN:`, says what it is, no praise, no exclamation marks. Name the fork in the title so nobody has to point it out.

**Link:** the website or the repository. The playground is the stronger first click.

**Facts worth telling, in your own words**

- It is a fork of AeroSpace by Nikita Bobko, MIT. What you kept: the Accessibility-based tiling, TOML config, CLI. What you removed: workspaces.
- The interaction model was inspired by Trellis WM and written from scratch.
- Why you started, what annoyed you, and which part you use daily. Only you know this, and it is what people reply to.
- The animation: each display gets a layer with snapshots that move for 460 ms; the real windows are resized once at the end. Without Screen Recording permission, app icons move instead.
- The Desktop is a node in the tree, so floating windows scale with it.
- The mouse event tap never sees the keyboard, and one setting turns it off.
- Saved state has window IDs and hashed titles, file mode 0600. The app makes no internet connections.
- The website converts AeroSpace, yabai and skhd configs in the browser. One of the app’s own unit tests parses the converter’s output.
- How you used AI while writing it. People will ask.

**Questions to have an answer for**

| Question | Facts |
|---|---|
| Why does it need Screen Recording? | Only for the snapshots during movement. It works without it |
| Why a fork and not a pull request? | It removes workspaces, which AeroSpace is built around |
| Does it work with Stage Manager? | Turn Stage Manager off; Setup & Diagnostics checks for it |
| How does it behave with Electron apps, or apps with a minimum size? | It remembers the minimum size and shows an icon below it |
| Will you keep up with AeroSpace? | See `UPSTREAM.md` |
| Is there a paid version? | No |

## 6. Product Hunt

Launch from a personal account. A new account waits a week, or less if it subscribes to the newsletter. Launches start at midnight Pacific and can be scheduled 30 days ahead. Never ask for upvotes.

| Field | Limit | Draft |
|---|---|---|
| Name | 40 | `aerofractal` |
| Tagline | 60 | `Mac windows float until you dock them. Then zoom.` |
| Tags | 3 | Mac, Productivity, Open Source |
| Price | | Free |
| Links | | Website, GitHub |

**Description (limit 500)**

<!-- ph-description -->
aerofractal is a free, open-source window manager for the Mac. It moves nothing when it starts. Drag a window to an edge to dock it; the rest keep floating on the Desktop. Drag a gap to resize two windows together, hold one window over another to make tabs, and zoom into any part of the layout. Coming from AeroSpace or yabai? Paste your config on the website, try the keys in the browser and download the converted file.
<!-- /ph-description -->

**Maker comment**

> Hi, I’m the developer.
>
> Tiling managers on the Mac rearrange everything the moment you start them. Snapping tools don’t, but they also don’t remember a layout. aerofractal docks only what you drag to an edge and leaves the rest floating.
>
> It is a fork of AeroSpace by Nikita Bobko, which did the hard parts, and the zooming Desktop was inspired by Trellis WM. The code is MIT.
>
> It needs macOS 14 and the Accessibility permission. It has no virtual workspaces, so if you live in ten of them, AeroSpace is the better tool.
>
> You can try all of it in the browser before you install. I’d like to know which app misbehaves first on your Mac.

**Gallery (1270 × 760, three or more):** five slides are ready in [launch-gallery](launch-gallery/README.md), with their order and alt text: the headline, docking with the Desktop between, tabs and icons, the camera, and the converter. The same page covers the 15-second demo video.

## 7. Reddit

Drafts for each subreddit are in SOCIAL_30D.json. Reddit blocked automated reading of the rules pages, so the rules below come from secondary sources. **Read the sidebar before each post.**

| Subreddit | What to know |
|---|---|
| r/macapps | One app post per developer every 30 days. Reported minimums: 60-day account, 200 karma. Starts with `[OS]`, names a problem, compares two rivals, states the price, says it is yours. A removed post still uses the slot. If the account is too new, use the monthly App Pile thread |
| r/unixporn | `[aerofractal] description`. At least two windows from different apps; terminals count as one. Post a details comment with the config. Confirm macOS is allowed |
| r/macos | Promotion on Saturdays only, by UTC |
| r/commandline | Repository at least 30 days old. No GUI-only tools, so write about the CLI. Say how AI was used and list alternatives |
| r/opensource | `Promotional` flair, less than 10% self-promotion. AI-written posts can get you banned, so write it yourself |
| r/swift | Expects a history there. Write about the animation code, not the app |

## 8. AeroSpace community

Discussions are open in the AeroSpace repository, under `general`. There is no show-and-tell category, and forks have been mentioned there before without trouble. One post, once, that starts with thanks, says what the fork removes, and doesn’t suggest anyone should leave.

## 9. First week

- Answer every comment on launch day. Say “I don’t know” when you don’t.
- Turn each reported problem into an issue and link it in the reply.
- Watch three things: downloads per release file, issues opened, and what people paste into the converter that it can’t read. The last one only shows up if they tell you, because the page sends nothing back.
- Ship a fix release within a week if anything loses or hides a window.

## 10. Needs the owner

1. Go for the GitHub Release, on a fresh notarized build.
2. Go for the Homebrew tap.
3. The Show HN, r/opensource and r/commandline texts, typed by hand.
4. Repository topics and private vulnerability reporting (settings changes).
5. DevHunt costs $49 for a launch slot. The free listing needs nothing.
