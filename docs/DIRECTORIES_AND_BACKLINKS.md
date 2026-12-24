# aerofractal directories and backlinks

Status: draft. Nothing here has been submitted. Every listing below except GitHub topics needs a published release first. Rules were checked on 24 December 2026; items marked *secondary* come from third-party sources, so read the venue’s own page before submitting.

Launch texts for Show HN, Product Hunt and Reddit are in [LAUNCH_PACK.md](LAUNCH_PACK.md) and [SOCIAL_30D.json](SOCIAL_30D.json).

## Shared facts

| Field | Value |
|---|---|
| Name | aerofractal |
| Website | `https://aerofractal.iglustar.io` |
| Config converter | `https://aerofractal.iglustar.io/config` |
| Guide | `https://aerofractal.iglustar.io/guide` |
| Commands | `https://aerofractal.iglustar.io/commands` |
| Privacy | `https://aerofractal.iglustar.io/privacy` |
| Source | `https://github.com/eeschimosu/aerofractal` |
| Licence and price | MIT, free |
| Requires | macOS 14 or later, Apple silicon or Intel |
| Category | Window management, menu bar, utilities |
| Credit | Fork of [AeroSpace](https://github.com/nikitabobko/AeroSpace) by Nikita Bobko (MIT). Interaction model inspired by Trellis WM, written from scratch |

**Short (one sentence):** Window manager where windows float until you dock them, with a zooming camera in place of workspaces.

**Medium:** aerofractal is a free, open-source window manager for the Mac. It moves nothing when it starts. Drag a window to an edge to dock it, drag a gap to resize two windows, hold one over another to make tabs, and zoom into any part of the layout. It reads TOML config, has a command line, and leaves System Integrity Protection on.

## Overview

| Venue | Ready when | Cost | Link type |
|---|---|---|---|
| GitHub topics | Now, with the owner’s go | Free | Internal |
| awesome-mac | Release is out | Free | GitHub README |
| open-source-mac-os-apps | Release is out | Free | GitHub README |
| AlternativeTo | Release is out | Free; optional paid review | Directory |
| MacStories | Signed build, two weeks’ notice | Free | Editorial |
| r/unixporn | Release is out | Free | Community |
| DevHunt | Release is out | Listing free, launch slot $49 | Nofollow on the free listing |
| MacUpdate | Direct DMG link | Free | Directory |
| Homebrew tap | Release is out | Free | n/a |
| Homebrew official cask | 225 stars, or 90 forks or watchers; repository 30 days old | Free | n/a |

## 1. GitHub topics

Limit 20. In use: `aerospace`, `macos`, `productivity`, `swift`, `tiling-window-manager`, `window-manager`.

Add: `macos-app` (7,033 repositories), `menubar` (6,537), `swift6` (783), `yabai` (225, justified by the converter).

```bash
gh repo edit eeschimosu/aerofractal --add-topic macos-app,menubar,swift6,yabai
```

## 2. awesome-mac (`jaywcjlove/awesome-mac`)

- One pull request per app, one sentence, alphabetical, in **Window Management**.
- Keep `README.md`, `README-zh.md`, `README-ja.md` and `README-ko.md` in step.
- Follows the format AeroSpace already uses there.

```markdown
* [aerofractal](https://github.com/eeschimosu/aerofractal) - Window manager where windows float until you dock them. [![][OSS]](https://github.com/eeschimosu/aerofractal) ![][FREE]
```

Pull request title: `Add aerofractal to Window Management`

> Adds aerofractal, an MIT-licensed window manager for macOS 14 and later. It is a fork of AeroSpace that replaces workspaces with a Desktop tile and a zooming camera. I am the author.

## 3. open-source-mac-os-apps (`serhii-londar/open-source-mac-os-apps`)

Edit `applications.json` only, in alphabetical order by title. The description ends with a full stop.

```json
{
  "short_description": "Window manager where windows float until you dock them, with a zooming camera in place of workspaces.",
  "categories": ["window-management", "menubar", "utilities"],
  "repo_url": "https://github.com/eeschimosu/aerofractal",
  "title": "aerofractal",
  "icon_url": "https://aerofractal.iglustar.io/icon.png",
  "screenshots": ["https://aerofractal.iglustar.io/og-image.png"],
  "official_site": "https://aerofractal.iglustar.io",
  "languages": ["swift"]
}
```

Replace the screenshot with one of the real app before submitting.

## 4. AlternativeTo (*secondary*)

Needs a verified email and an app people can download. The free queue is reported to take months; a paid priority review is optional and needs the owner’s go.

- **Alternative to:** AeroSpace, yabai, Amethyst, Rectangle, Magnet
- **Licence:** Open source, free
- **Platform:** Mac
- **Features:** Window tiling, floating windows, tabbed windows, keyboard shortcuts, command line, config file
- **Description:** use the medium text above.

## 5. MacStories

Contacts are on the About page; there is no form. They test apps themselves and don’t take paid reviews. Write at least two weeks before the date, and not during major holidays. Don’t copy the pitch to several editors at once.

**Subject:** aerofractal, a free Mac window manager that moves nothing at launch

> Hi,
>
> I make aerofractal, a free and open-source window manager for macOS 14 and later. I plan to launch it on [date].
>
> When it starts, nothing moves. You dock the windows you want by dragging them to an edge, and the rest keep floating on the Desktop. In place of Spaces there is one layout per display that you zoom into, by keyboard or by pinching.
>
> You can try the layout in your browser at https://aerofractal.iglustar.io. A signed and notarized build is here: [private link].
>
> It is a fork of AeroSpace by Nikita Bobko, and it asks for the Accessibility permission. Screen Recording is optional and only used for animation.
>
> I’m happy to answer anything.
>
> [name]

## 6. r/unixporn (*secondary*)

- Title: `[aerofractal] One layout, zoomed instead of switched [OC]`. The window manager goes in the brackets, no OS tag.
- Show at least two windows from two different apps. Terminals count as one app.
- Post a details comment right away: config, wallpaper source, font, terminal theme, bar.
- Confirm on the live sidebar that macOS setups are welcome.

Details comment:

> WM: aerofractal, my fork of AeroSpace (MIT). Terminal: Ghostty. Font: JetBrains Mono. Config: [link made with “Copy link” on https://aerofractal.iglustar.io/config]. Wallpaper: [source].

## 7. DevHunt

Sign in with GitHub. The free listing has a nofollow link. A launch slot costs $49, which needs the owner’s go. Voting uses GitHub or Google accounts; don’t ask for votes.

- **Tagline:** Mac windows float until you dock them. Then zoom.
- **Category:** Developer tools, open source
- **Description:** use the medium text above.

## 8. MacUpdate

Use Add App. It needs a direct link to a `.dmg`, `.zip` or `.pkg`, and staff review each entry.

- **Download:** `https://github.com/eeschimosu/aerofractal/releases/download/v0.5.0/AeroFractal-v0.5.0.dmg` (does not exist until the release is published)
- **Requirements:** macOS 14.0 or later
- **Description:** use the medium text above.

## 9. Homebrew

- **Own tap:** no popularity bar. Tell people the full name, `brew install --cask eeschimosu/tap/aerofractal`, because Homebrew 6 asks for trust per tap and the full name covers this cask only.
- **Official cask:** a cask submitted by its author needs 90 forks, 90 watchers or 225 stars, a repository at least 30 days old, and a build that passes Gatekeeper. Earliest date by age: 21 January 2027.

The cask file is in [RELEASE_PACK.md](RELEASE_PACK.md).

## 10. AeroSpace discussions

`nikitabobko/AeroSpace`, category `general`. Post once, thank the project first, say what the fork removes, and don’t tag anyone.

> AeroSpace made this possible, so thank you to everyone who works on it.
>
> I made an MIT fork called aerofractal that tries a different model: no workspaces, one layout per display, and a Desktop tile where windows float until you dock them. A camera zooms through the layout.
>
> It has its own bundle ID, socket and config path, so both can be installed, and `scripts/wm-switch` in the repository switches between them. There is a page that shows what an AeroSpace config turns into, including what it can’t keep: https://aerofractal.iglustar.io/config
>
> Source: https://github.com/eeschimosu/aerofractal

## 11. MacRumors forums

macOS Apps subforum. Needs the release. Read the forum’s self-promotion rules that day; they were not checked here.

**Title:** aerofractal, a free window manager that leaves windows floating until you dock them

> I made aerofractal, a free and open-source window manager for macOS 14 and later. It moves nothing when it starts. Drag a window to an edge to dock it, drag a gap to resize two windows, hold one over another to make tabs, and zoom into any part of the layout.
>
> Try it in the browser first: https://aerofractal.iglustar.io
> Source: https://github.com/eeschimosu/aerofractal
>
> It is a fork of AeroSpace and keeps System Integrity Protection on.

## Before submitting anywhere

- [ ] The release page and the DMG open from a clean Mac.
- [ ] The website has a real download button.
- [ ] Screenshots show the real app, with no private windows, names or notifications.
- [ ] The venue’s own rules page was read that day.
- [ ] The owner said go for that venue.
