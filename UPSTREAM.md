# Upstream

aerofractal is a fork of [AeroSpace](https://github.com/nikitabobko/AeroSpace) (MIT, Nikita Bobko).

| | |
|---|---|
| Base tag | `v0.21.3-Beta` (there is no plain `v0.21.3` tag) |
| Base commit | `d56e1637c3a1ed660d0cadd7534e94fb3218d1c3` |
| Forked on | 2026-10-14 |
| Remote | `upstream` = `https://github.com/nikitabobko/AeroSpace.git` |

aerofractal retains the full upstream commit history from `v0.21.3-Beta` so upstream fixes can continue to be merged cleanly.

## Merging a new upstream release

```bash
git fetch upstream --tags
git tag -l 'v0.*' --sort=-v:refname | head        # pick the new tag, e.g. v0.22.0-Beta
git checkout -b upstream/v0.22.0 main
git merge v0.22.0-Beta                            # resolve conflicts; keep our renames (see below)
# build + test on the Mac (DEVELOPMENT.md), then PR into main
```

Hot spots for conflicts: the identity rename (`Package.swift`, `xcode/project.yml`,
`Sources/Common/appMetadata.swift`, `Sources/AppBundle/config/ConfigFile.swift`, the
`script/`/`*.sh` build scripts) and the camera/stage hook points documented in `docs/plans/`. Keep new aerofractal code in new
files where possible so merges stay small.

After a merge, update the table above (base tag + commit).
