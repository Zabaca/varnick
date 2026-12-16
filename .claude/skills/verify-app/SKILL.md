---
name: verify-app
description: Launch and drive varnick.com (site/) on a Linux Fredrin Worker with wrangler dev and headless Chromium, and capture evidence. Use to verify a change to site/src/page.html or site/src/index.ts, or to check the site still serves. Not for the macOS app, which a Worker cannot build.
---

# Verify varnick.com

On a Linux Worker only `site/` runs: one Cloudflare Worker serving `site/src/page.html` (`site/README.md`). The Swift app does not (below). The scripts are in `scripts/`. Tools come from `.fredrin/setup.sh`, which installs them under `~/.cache/varnick-tools` (`VARNICK_TOOLS` overrides). Evidence goes to `.scratch/verify-app/` (`EVIDENCE` overrides), which git ignores. The port is 8787 (`PORT` overrides).

## Doctor

`scripts/doctor.sh` is read-only. It checks node, curl, wrangler, Playwright, headless Chromium and its system libraries, that the port is free, and that `page.html` has its anchors and balanced `<script>` tags. Done when it exits 0; each `FAIL` line names the fix.

## Launch

`scripts/launch.sh` refuses a taken port or a launch that was never cleaned up. It clears `site/.wrangler` (local dev state), starts `wrangler dev` in its own process group and waits up to 90 s. Ready means HTTP 200 on `/` with `<h1 id="h-hero">`. Wrangler's output goes to `wrangler.log` in the evidence folder.

## Drive

`node scripts/drive.mjs` opens `/` at 390 px and 1280 px wide and runs one step for each feature in `features/`. Done when it exits 0. It exits 1 on a failed step, a status other than 200, or any console error or page error. The steps follow the feature files: when a change moves a selector, update both.

## Evidence

The evidence folder holds `evidence.json` (each width's HTTP status, every step with its result and detail, console errors), `page-<width>.png` (full page), `hero-<width>.png`, `index.html` (what launch fetched) and `wrangler.log`. Upload the screenshots to the ticket with `ticket upload` and quote the drive output in the finish checks.

## Cleanup

`scripts/cleanup.sh` kills only the process group recorded in `wrangler.pgid` and keeps the evidence. To confirm nothing is left, run `! pgrep -x workerd`. A plain `pgrep -f "wrangler dev"` also matches the shell that runs it.

## The macOS app is checked by hand on a Mac

The app in `Sources/` and `Packages/` builds only on macOS, through the `Makefile` (Swift for macOS, codesigning, the prebuilt `mlx.metallib`). Every `make check-*` target needs `swift` or macOS tools too. A Worker can verify none of it. Say so in the PR. The user checks it by hand after `make run` on a Mac, as `CLAUDE.md` (Working here) says.
