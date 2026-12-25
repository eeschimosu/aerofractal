# Decision Inbox: aerofractal

Open decisions for the maintainer. Steps and drafts are in [`docs/LAUNCH_PACK.md`](docs/LAUNCH_PACK.md) and [`docs/RELEASE_PACK.md`](docs/RELEASE_PACK.md). Nothing is posted, submitted or released without a yes here.

## Open
- [ ] **Open the Pro sale?** The site shows Free and Pro with prices, and says Pro is not on sale. Before opening: build what the Pro rows promise, publish signed builds, confirm the VAT treatment and that `support@iglustar.io` receives mail. Then create an Ed25519 key pair and set `STRIPE_SECRET_KEY`, `PRO_SIGNING_KEY` (private key, PKCS#8, base64) and `PRO_SALES=open` on the Worker (`site/worker`). `PRO_SALES=test` with a Stripe test key tries it without real money. On the day it opens, send the one email we promised to the addresses in table `pro_waitlist` of the D1 database `aerofractal-waitlist`, then delete them.
- [ ] **Publish a GitHub Release for `v1.0.0`?** It needs a fresh notarized build. Until then the site only offers the build from source.
- [ ] **Publish a Homebrew cask in our own tap?** It needs the release first.
- [ ] **Write the Show HN, r/opensource and r/commandline texts by hand.**
- [ ] **Turn on private vulnerability reporting?** It is off, but `SECURITY.md` already sends people there.
- [ ] **DevHunt:** pay $49 for a launch slot, or use the free listing?

## Done
- [x] The site lives at `https://aerofractal.iglustar.io`; `aerofractal.ichim.me` redirects to it.
- [x] The site shows source install steps instead of a promised download (24 December 2026).
- [x] CI checks and builds `site/` on every push to `main` (`.github/workflows/ci-site.yml`).
