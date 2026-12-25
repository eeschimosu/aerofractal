# Security Policy

## Supported Versions

| Version | Supported |
|---|---|
| `0.5.x` (`main`) | Yes |
| `< 1.0.0` | No |

## Reporting a Vulnerability

Please **do not** open a public GitHub issue for security vulnerabilities.

Instead, report vulnerabilities privately via **GitHub Security Advisories** ("Security" → "Advisories" → "Report a vulnerability" on `eeschimosu/aerofractal`).

Please include:
- A clear description of the vulnerability and affected component (macOS app, CLI/socket, `aerofractal://` URL handler, or web worker).
- Minimal reproduction steps or a proof of concept.
- Your macOS version and `aerofractal --version` output.

We aim to acknowledge reports within 48 hours and coordinate a fix before public disclosure.

## Security & Privacy Architecture

aerofractal is designed around minimal privileges and zero telemetry:

- **Zero network telemetry:** The macOS app makes no outbound network requests and collects no analytics.
- **No SIP disable required:** Like upstream AeroSpace, aerofractal runs strictly in userspace using standard macOS Accessibility APIs.
- **Scoped gesture event tap:** The optional event tap (`gestures.enabled = true`) listens only to mouse, scroll, and trackpad gesture events — never keyboard input — so Input Monitoring permission is not requested. Setting `gestures.enabled = false` removes the event tap completely.
- **Privacy-preserving local state:** Restart persistence (`~/Library/Application Support/be.ichim.aerofractal/state.json`) is written atomically with mode `0600` in a `0700` directory. It stores window IDs, app bundle IDs, display UUIDs, saved view layouts, and SHA-256 title hashes rather than plain-text window titles.
- **Strict URL scheme allowlist:** The `aerofractal://` handler accepts only a fixed allowlist (`back`, `forward`, `zoom-out`, `zoom-in`, `everything`, `desktop`, `arrange`, `float-all`, and `view/1`–`view/9`). Arbitrary CLI or shell execution via URLs is refused.
- **Hardened Runtime & Notarization:** Release builds enable macOS Hardened Runtime (`ENABLE_HARDENED_RUNTIME: YES`), secure timestamps, and Apple notarization with stapled tickets (`script/notarize-dmg.sh`).
- **Web Worker security headers:** The documentation and playground worker (`site/worker/index.ts`) enforces `Strict-Transport-Security`, `Content-Security-Policy`, `X-Frame-Options: DENY`, `X-Content-Type-Options: nosniff`, `Referrer-Policy`, and `Permissions-Policy`, with fail-closed `401` on mutating `/api/*` paths.
