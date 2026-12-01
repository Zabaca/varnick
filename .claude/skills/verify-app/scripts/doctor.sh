#!/usr/bin/env bash
# Read-only health check: tools present, port free, page parses. Changes nothing; exits 1 if anything is wrong.
set -u
root=$(git -C "$(dirname "$0")" rev-parse --show-toplevel)
TOOLS="${VARNICK_TOOLS:-$HOME/.cache/varnick-tools}"
PORT="${PORT:-8787}"
bad=0
ok() { echo "ok    $1"; }
no() { echo "FAIL  $1"; bad=1; }

command -v node >/dev/null && ok "node $(node -v)" || no "node missing"
command -v curl >/dev/null && ok "curl" || no "curl missing"
[ -x "$TOOLS/node_modules/.bin/wrangler" ] && ok "wrangler $("$TOOLS/node_modules/.bin/wrangler" --version 2>/dev/null | tail -1)" || no "wrangler missing in $TOOLS (run .fredrin/setup.sh)"
[ -x "$TOOLS/node_modules/.bin/playwright" ] && ok "playwright" || no "playwright missing in $TOOLS (run .fredrin/setup.sh)"
shell=$(ls -d "$HOME"/.cache/ms-playwright/chromium_headless_shell-*/chrome-headless-shell-linux64/chrome-headless-shell 2>/dev/null | tail -1)
if [ -z "$shell" ]; then no "headless chromium missing (run .fredrin/setup.sh)"
elif LD_LIBRARY_PATH="$TOOLS/syslibs/usr/lib/x86_64-linux-gnu" ldd "$shell" | grep -q 'not found'; then no "headless chromium lacks system libraries (run .fredrin/setup.sh)"
else ok "headless chromium and its libraries"; fi
if curl -s -o /dev/null --max-time 2 "http://127.0.0.1:$PORT/"; then no "port $PORT is taken (a wrangler left running? see cleanup.sh)"; else ok "port $PORT free"; fi
page="$root/site/src/page.html"
if node -e '
  const s = require("fs").readFileSync(process.argv[1], "utf8");
  const need = ["<!doctype html", "<h1 id=\"h-hero\"", "id=\"download\"", "id=\"hero-anim\"", "data-theme-set=", "<details", "id=\"privacy\"", "</html>"];
  const miss = need.filter((n) => !s.toLowerCase().includes(n.toLowerCase()));
  const opens = (s.match(/<script\b/g) || []).length, closes = (s.match(/<\/script>/g) || []).length;
  if (miss.length || opens !== closes) { console.error("missing: " + miss.join(", ") + (opens !== closes ? " unbalanced <script>" : "")); process.exit(1); }
' "$page"; then ok "page.html parses and has its anchors"; else no "page.html"; fi
exit $bad
