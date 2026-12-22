# Contributing to aerofractal

Thanks for helping make **aerofractal** better! Contributions of bug reports, documentation improvements, Swift/AppKit patches, and interactive web playground improvements are all welcome.

## Reporting Bugs & Suggesting Features

1. Search existing Issues and Discussions first to avoid duplicates.
2. Open a [Bug Report](.github/ISSUE_TEMPLATE/bug_report.yml) or [Feature Request](.github/ISSUE_TEMPLATE/feature_request.yml).

For window-management bugs, please include:
- macOS version and chip architecture (`arm64` / `x86_64`)
- `aerofractal --version`
- `aerofractal debug-windows` and/or `aerofractal list-tree` output
- Relevant snippet of `~/.aerofractal.toml` (with any personal details redacted)
- Clear reproduction steps (a short screen recording helps a lot)

## Development Setup

See [DEVELOPMENT.md](DEVELOPMENT.md) for full toolchain prerequisites.

### Native macOS App & CLI (Swift 6)

```bash
./build-debug.sh      # Compiles .debug/aerofractal and .debug/AeroFractalApp
./swift-test.sh       # Runs the full XCTest suite
./lint.sh             # SwiftFormat, SwiftLint, and Periphery strict unused-code scan
./generate.sh && ./script/check-uncommitted-files.sh
```

> **Note:** Keep new aerofractal code isolated in dedicated files where practical so merges from upstream AeroSpace remain clean (see [UPSTREAM.md](UPSTREAM.md)). Always use `Task.startUnstructured` instead of raw `Task.init` (enforced by `./lint.sh`).

### Website & Interactive Workbench (`site/`)

```bash
cd site
pnpm install --frozen-lockfile
pnpm dev              # Local Astro dev server
pnpm typecheck        # astro check + tsc --noEmit
pnpm lint             # oxlint
pnpm test             # Vitest unit & worker contract tests
pnpm build            # Production build
```

## Submitting a Pull Request

1. Fork the repository and create a focused branch from `main`.
2. Add or update unit tests covering your change (`Sources/AppBundleTests/` for Swift, `site/src/engine/*.test.ts` or `site/worker/*.test.ts` for the web playground).
3. Verify locally before opening the PR:
   - Swift changes: `./build-debug.sh`, `./swift-test.sh`, `./lint.sh`, and `./generate.sh && ./script/check-uncommitted-files.sh`
   - Site changes: `cd site && pnpm typecheck && pnpm lint && pnpm test && pnpm build`
4. Write a clear PR description explaining the **what**, **why**, and how you verified it.

## License

By submitting a contribution to this repository, you agree that your work will be licensed under the [MIT License](LICENSE.txt).
