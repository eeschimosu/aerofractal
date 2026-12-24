# aerofractal — macOS Release Pack & Homebrew Cask Guide

This runbook covers Gate 2 distribution for **aerofractal**: building the universal macOS `.app` and CLI, Developer ID signing with Hardened Runtime + secure timestamp, Apple notarization and stapling, GitHub Release publishing, and the Homebrew Cask template for `eeschimosu/homebrew-tap`.

> **Secrets rule:** Never commit Developer ID team IDs, App Store Connect API keys (`.p8`), key IDs, issuer UUIDs, or personal paths into the repository. Always supply them via CLI flags or environment variables at release time.

---

## 1. Pre-Release Quality Gate

Run from the repository root on macOS 14+ (Xcode with Swift 6, Bash 5):

```bash
# 1. Regenerate project metadata and confirm clean tree
./generate.sh && ./script/check-uncommitted-files.sh

# 2. Build debug products and run full Swift unit test suite (648 tests)
./build-debug.sh
./swift-test.sh

# 3. Format, lint, and strict unused-code scan
./lint.sh

# 4. Validate website & Cloudflare Worker contracts
(cd site && pnpm install --frozen-lockfile && pnpm typecheck && pnpm lint && pnpm test && pnpm build)

# 5. Verify zero leaked secrets across full git history
gitleaks detect --source .
```

Also complete the real-window acceptance scripts in [docs/plans/v0.4-first-run-like-trellis.md](plans/v0.4-first-run-like-trellis.md) and [docs/plans/v0.5-pro-features.md](plans/v0.5-pro-features.md) on real macOS apps before tagging.

---

## 2. Build, Developer-ID Sign, Notarize & Staple DMG

`script/notarize-dmg.sh` builds universal (`arm64` + `x86_64`) binaries with Hardened Runtime (`ENABLE_HARDENED_RUNTIME: YES` in `xcode/project.yml`), signs `AeroFractal.app` and `aerofractal` with `--timestamp`, notarizes and staples `AeroFractal.app`, packages a UDZO `.dmg` (containing `AeroFractal.app`, `Applications` symlink, `bin/aerofractal`, and `LICENSE.txt`), signs/notarizes/staples the `.dmg`, and mounts it read-only to verify Gatekeeper acceptance.

```bash
export VERSION="0.5.0"
export CODESIGN_IDENTITY="Developer ID Application: <Full Name> (<TEAM_ID>)"
export ASC_KEY_PATH="/path/to/AuthKey.p8"
export ASC_KEY_ID="<KEY_ID>"
export ASC_ISSUER_PATH="/path/to/issuer-id.txt"

# If using Nix for ruby / fish / xcbeautify:
nix shell nixpkgs#ruby nixpkgs#fish nixpkgs#xcbeautify -c \
  ./script/notarize-dmg.sh --build-version "$VERSION"
```

### Independent Verification Commands

Confirm every artifact passes Apple Gatekeeper and stapler checks before upload:

```bash
codesign --verify --deep --strict --verbose=2 .release/AeroFractal.app
spctl --assess --type exec -v .release/AeroFractal.app
xcrun stapler validate .release/AeroFractal.app

codesign --verify --strict --verbose=2 ".release/AeroFractal-v${VERSION}.dmg"
spctl --assess --type open --context context:primary-signature -v ".release/AeroFractal-v${VERSION}.dmg"
xcrun stapler validate ".release/AeroFractal-v${VERSION}.dmg"

codesign --verify --strict --verbose=2 .release/aerofractal
```

Generate the release checksum manifest:

```bash
(cd .release && shasum -a 256 "AeroFractal-v${VERSION}.dmg" "AeroFractal-v${VERSION}.zip" > SHA256SUMS.txt)
cat .release/SHA256SUMS.txt
```

---

## 3. GitHub Release (`v0.5.0`)

Tag only from a clean, verified `main` commit:

````bash
git tag -a "v${VERSION}" -m "aerofractal v${VERSION}"
git push origin "v${VERSION}"

gh release create "v${VERSION}" \
  ".release/AeroFractal-v${VERSION}.dmg" \
  ".release/AeroFractal-v${VERSION}.zip" \
  ".release/SHA256SUMS.txt" \
  --draft \
  --title "aerofractal v${VERSION}" \
  --notes-file - <<'EOF'
## aerofractal v0.5.0

Native Swift 6 spatial window manager for macOS 14+ (Apple Silicon & Intel Universal), forked from [AeroSpace](https://github.com/nikitabobko/AeroSpace) (MIT).

### Highlights
- **Living Desktop tile:** Launch moves nothing; floating windows scale proportionally inside the Desktop tile.
- **460 ms picture-layer camera:** Smooth animated docking, seams, and zoom with Accessibility frames applied once at rest.
- **Tab groups & dominant-colour icon collapse:** 400 ms center-hold tabs and clickable icon tiles for compact spaces.
- **Gestures & saved views:** `⌥`-pinch zoom, `⌘⇧` framing rectangle, green-button float/dock toggle, 9 saved views per display, CLI, TOML config, and strict 9-action `aerofractal://` allowlist.
- **Signed & Notarized:** Universal (`arm64` + `x86_64`) Hardened Runtime build, Developer ID signed, Apple notarized, and stapled.

### Install
- **DMG:** Download `AeroFractal-v0.5.0.dmg`, drag `AeroFractal.app` to `/Applications`, and optionally copy `bin/aerofractal` onto your `PATH`.
- **Homebrew:**
  ```bash
  brew install --cask eeschimosu/tap/aerofractal
  ```

### Verification
Check SHA-256 against `SHA256SUMS.txt`:
```bash
shasum -a 256 -c SHA256SUMS.txt
```

Full setup guide & interactive browser playground: https://aerofractal.iglustar.io
EOF
````

Inspect the draft release in GitHub UI, verify assets and SHA-256 sums, then publish.

---

## 4. Homebrew Cask Template (`Casks/aerofractal.rb`)

Once `v0.5.0` is published on GitHub Releases, commit the following cask to **`eeschimosu/homebrew-tap`** at `Casks/aerofractal.rb` (replacing `<DMG_SHA256>` with the exact SHA-256 from `SHA256SUMS.txt`).

Because `AeroFractal-v0.5.0.dmg` and its bundled `AeroFractal.app` are Developer ID signed, notarized, and stapled, no `xattr -d com.apple.quarantine` workaround is required.

```ruby
cask "aerofractal" do
  version "0.5.0"
  sha256 "<DMG_SHA256>"

  url "https://github.com/eeschimosu/aerofractal/releases/download/v#{version}/AeroFractal-v#{version}.dmg",
      verified: "github.com/eeschimosu/aerofractal/"
  name "aerofractal"
  desc "Spatial window manager with a living Desktop tile and zooming camera"
  homepage "https://aerofractal.iglustar.io/"

  livecheck do
    url :url
    strategy :github_latest
  end

  depends_on macos: :sonoma

  app "AeroFractal.app"
  binary "#{staged_path}/bin/aerofractal"

  uninstall quit: "be.ichim.aerofractal"

  zap trash: [
    "~/Library/Application Support/be.ichim.aerofractal",
    "~/Library/Preferences/be.ichim.aerofractal.plist",
    "~/Library/Saved Application State/be.ichim.aerofractal.savedState",
    "~/.aerofractal.toml",
    "~/.config/aerofractal",
  ]
end
```

### Local Cask Audit & Install Test (Via Tap)

Add `Casks/aerofractal.rb` to your local tap checkout (`$(brew --repository eeschimosu/tap)`), then audit and test via the tap token (Homebrew disables auditing raw file paths):

```bash
brew audit --cask --strict eeschimosu/tap/aerofractal
brew style eeschimosu/tap/aerofractal
brew install --cask eeschimosu/tap/aerofractal
aerofractal --version
brew uninstall --cask aerofractal
```

End-user install command once `eeschimosu/homebrew-tap` is live:

```bash
brew tap eeschimosu/tap
brew install --cask aerofractal
# or in one step:
brew install --cask eeschimosu/tap/aerofractal
```

---

## 5. Post-Release Website Cutover Checklist

After publishing the GitHub Release and Homebrew Cask:

1. Update `site/src/content.ts` (`RELEASE.version`, `RELEASE.file`, `RELEASE.size`, `RELEASE.sha256`) with the published DMG metadata.
2. Update `site/src/pages/index.astro` (replace `"Not public yet."` with the direct GitHub Release DMG download button and `brew install --cask eeschimosu/tap/aerofractal` snippet).
3. Update `site/public/llms.txt` availability line.
4. Run `cd site && pnpm typecheck && pnpm lint && pnpm test && pnpm build`, commit with `5597952+eeschimosu@users.noreply.github.com`, push to `origin/main`, and redeploy via `CLOUDFLARE_ACCOUNT_ID="<id>" npx wrangler deploy`.
