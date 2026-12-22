## Summary

- What does this PR change and why?
- Related issue/discussion (if any):

## Verification checklist

- [ ] Swift changes: `./build-debug.sh`, `./swift-test.sh`, and `./lint.sh` pass cleanly
- [ ] Generated files are in sync (`./generate.sh && ./script/check-uncommitted-files.sh`)
- [ ] Site changes (if applicable): `cd site && pnpm typecheck && pnpm lint && pnpm test && pnpm build` pass cleanly
- [ ] Tests added or updated for new behavior or bug fixes
- [ ] No secrets, personal paths, or internal hostnames committed
