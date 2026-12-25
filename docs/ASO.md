# aerofractal: store listing

Draft. Nothing here is submitted. Full text and checklists: [Launch pack](LAUNCH_PACK.md).

| Field | Value | Limit |
|---|---|---|
| Name | `aerofractal Window Manager` | 26 / 30 |
| Subtitle | `Windows float until you dock` | 28 / 30 |
| Keywords | `tiling,snap,split,layout,workspace,desktop,zoom,keyboard,shortcut,multitasking,display,organize` | 95 / 100 |

The keywords leave out words from the name and subtitle, which Apple already searches, and other companies' product names, which guideline 2.3.7 rejects.

| Record | Value |
|---|---|
| Distribution | Notarised download from GitHub Releases, later a Homebrew cask. Not the Mac App Store: a window manager needs the Accessibility API, which sandboxed apps cannot use |
| Bundle ID | `be.ichim.aerofractal` |
| Version | `1.0.0` |
| Categories | Productivity / Utilities |
| Website and support | https://aerofractal.iglustar.io |
| Privacy policy | https://aerofractal.iglustar.io/privacy |
| Privacy manifest | `resources/PrivacyInfo.xcprivacy`: nothing collected, no tracking. Apple's required-reason API list does not cover macOS |
| Account deletion | No account. |
