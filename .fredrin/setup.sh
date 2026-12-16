#!/usr/bin/env bash
# Sets up a Linux Fredrin Worker for the parts of Varnick that run on Linux: varnick.com in site/ (wrangler) and a headless
# Chromium to drive it (.claude/skills/verify-app). Idempotent: a second run changes nothing. It never builds the Swift app
# (macOS only, through the Makefile) and never touches deploy/ (its secrets are the maintainers').
set -euo pipefail

TOOLS="${VARNICK_TOOLS:-$HOME/.cache/varnick-tools}"
WRANGLER_VERSION="4"
PLAYWRIGHT_VERSION="1.57.0"

command -v node >/dev/null || { echo "setup: node is missing; this Worker image should carry Node 20 or later" >&2; exit 1; }
command -v npm >/dev/null || { echo "setup: npm is missing" >&2; exit 1; }

mkdir -p "$TOOLS"
if [ ! -f "$TOOLS/package.json" ]; then
  printf '{ "name": "varnick-tools", "private": true }\n' > "$TOOLS/package.json"
fi

# The tools live outside the repository, so site/ stays without a package.json and nothing here is committed.
if [ ! -x "$TOOLS/node_modules/.bin/wrangler" ] || [ ! -x "$TOOLS/node_modules/.bin/playwright" ] \
  || [ "$(node -p "require('$TOOLS/node_modules/playwright/package.json').version" 2>/dev/null)" != "$PLAYWRIGHT_VERSION" ]; then
  npm install --prefix "$TOOLS" --no-audit --no-fund --loglevel=error "wrangler@$WRANGLER_VERSION" "playwright@$PLAYWRIGHT_VERSION"
fi

# Headless Chromium for the drive script. `playwright install` skips a browser it already has.
"$TOOLS/node_modules/.bin/playwright" install chromium --only-shell

# The shared libraries Chromium needs that a slim image lacks. With root they are installed as usual; without it (a
# Fredrin Worker runs as an ordinary user) their Debian packages are downloaded and unpacked into $TOOLS/syslibs, which
# the drive script puts on LD_LIBRARY_PATH. Nothing is fetched when every library is already found.
shell=$(ls -d "$HOME"/.cache/ms-playwright/chromium_headless_shell-*/chrome-headless-shell-linux64/chrome-headless-shell | tail -1)
libdir="$TOOLS/syslibs/usr/lib/x86_64-linux-gnu"
missing() { LD_LIBRARY_PATH="$libdir${LD_LIBRARY_PATH:+:$LD_LIBRARY_PATH}" ldd "$shell" | grep 'not found' || true; }
if [ -n "$(missing)" ]; then
  if [ "$(id -u)" = 0 ]; then
    "$TOOLS/node_modules/.bin/playwright" install-deps chromium
  else
    debs="$TOOLS/debs"; mkdir -p "$debs"
    (cd "$debs" && apt-get download libnspr4 libnss3 libatk1.0-0 libatk-bridge2.0-0 libatspi2.0-0 libxcomposite1 libxdamage1)
    for d in "$debs"/*.deb; do dpkg-deb -x "$d" "$TOOLS/syslibs"; done
  fi
  if [ -n "$(missing)" ]; then echo "setup: Chromium still lacks:" >&2; missing >&2; exit 1; fi
fi

echo "setup: wrangler $("$TOOLS/node_modules/.bin/wrangler" --version 2>/dev/null | tail -1), playwright $PLAYWRIGHT_VERSION in $TOOLS"
