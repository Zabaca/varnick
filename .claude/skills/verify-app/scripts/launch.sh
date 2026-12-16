#!/usr/bin/env bash
# Starts `wrangler dev` for site/ from a clean state and waits until / answers 200 with the page's <h1>.
# Writes the process group it started to $EVIDENCE/wrangler.pgid, so cleanup.sh stops that and nothing else.
set -euo pipefail
root=$(git -C "$(dirname "$0")" rev-parse --show-toplevel)
TOOLS="${VARNICK_TOOLS:-$HOME/.cache/varnick-tools}"
PORT="${PORT:-8787}"
EVIDENCE="${EVIDENCE:-$root/.scratch/verify-app}"
wrangler="$TOOLS/node_modules/.bin/wrangler"
[ -x "$wrangler" ] || { echo "launch: no wrangler in $TOOLS; run .fredrin/setup.sh" >&2; exit 1; }
if [ -f "$EVIDENCE/wrangler.pgid" ]; then echo "launch: $EVIDENCE/wrangler.pgid exists; run cleanup.sh first" >&2; exit 1; fi
if curl -s -o /dev/null --max-time 2 "http://127.0.0.1:$PORT/"; then echo "launch: port $PORT is taken; set PORT" >&2; exit 1; fi

mkdir -p "$EVIDENCE"
rm -rf "$root/site/.wrangler"   # wrangler's local dev state only (git-ignored)
cd "$root/site"
setsid "$wrangler" dev --ip 127.0.0.1 --port "$PORT" --log-level info > "$EVIDENCE/wrangler.log" 2>&1 < /dev/null &
echo $! > "$EVIDENCE/wrangler.pgid"   # setsid makes the child its own group leader, so its pid is the group id

for _ in $(seq 90); do
  code=$(curl -s -o "$EVIDENCE/index.html" -w '%{http_code}' --max-time 2 "http://127.0.0.1:$PORT/" || true)
  if [ "$code" = 200 ] && grep -q '<h1 id="h-hero"' "$EVIDENCE/index.html"; then
    echo "launch: ready on http://127.0.0.1:$PORT/ (HTTP 200, <h1 id=\"h-hero\">)"
    exit 0
  fi
  sleep 1
done
echo "launch: not ready after 90 s (last HTTP $code); see $EVIDENCE/wrangler.log" >&2
exit 1
