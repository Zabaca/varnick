---
title: What a Linux Fredrin Worker can build and check
resource:
  - .fredrin/setup.sh
  - .claude/skills/verify-app/
  - site/
  - Makefile
  - scripts/check-apps.sh
---

# What a Linux Fredrin Worker can build and check

Fredrin Workers run on Linux. Of this repository only `site/` runs there. `site/` is varnick.com: one Cloudflare Worker (`site/src/index.ts`) serving `site/src/page.html` (`site/README.md`).

- **Set up:** `.fredrin/setup.sh` installs wrangler and Playwright's headless Chromium under `~/.cache/varnick-tools`, outside the repository, so `site/` keeps no `package.json`. A Worker has no root, so the script downloads the system libraries Chromium lacks as Debian packages and unpacks them there. It is idempotent.
- **Verify the site:** the `verify-app` skill (`.claude/skills/verify-app/`) launches `wrangler dev`, drives the page at 390 px and 1280 px, keeps screenshots and `evidence.json` in `.scratch/verify-app/`, and stops only what it started.
- **Not on Linux:** the macOS app (`Package.swift`, `Sources/`, `Packages/`) builds only through the `Makefile` on macOS: Swift for macOS, codesigning and the prebuilt `mlx.metallib` (`docs/building.md`). Every `make check-*` target needs `swift`, or macOS's `plutil` and `osascript` (`check-apps`), or the Bun that `make build` fetches (`check-scratch`). Probed 2026-12-01: each fails on a Worker. A Worker says so in its PR, and the user verifies by hand after `make run` on a Mac (`CLAUDE.md`, Working here).

## Conventions a Worker follows here

Each has one home. This list points to it:

- **Where work starts:** a problem in `docs/problems/<slug>/`, whose option files are the specs. Tickets are local markdown in `.scratch/<feature>/issues/` (`docs/agents/issue-tracker.md`). The repository is public, so no private names go into commits (same file, "This repository is public").
- **Writing docs, agents and skills:** each meaning lives in one place, and everywhere else points to it (`CLAUDE.md`, "Writing docs, agents and skills").
- **Build and run:** through the `Makefile`, on macOS only (`CLAUDE.md`, "Working here"). Restarts are the user's call.
- **Deploying varnick.com:** only by a maintainer, with `zbc apply` in `deploy/` (`site/README.md`). See [the trap](../traps/deploy-or-build-from-a-worker.md).
