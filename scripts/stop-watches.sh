#!/bin/sh
# make stop-watches: ends every zmx session of a Varnick watch (named varnick-watch-<id>), the first step of going back to a build older than
# watches (ADR 0054, "Going back"). An older Varnick doesn't know these sessions and never ends them, so a revert without this leaves each
# watch's command running for good, writing to files nobody reads. Run it before the old build starts, with the watches' Varnick still
# running or already quit: it needs only zmx. Their folders (watches/<id>/) stay; the old build ignores them.
# Usage: scripts/stop-watches.sh [path to zmx]. Without one: ZMX_BIN, then the copy next to the release build, then the installed app's, then PATH's.
# The sessions' folder is VARNICK_ZMX_DIR when set (a check's throwaway folder), else /tmp/zmx-<uid>, the one Varnick uses.
cd "$(dirname "$0")/.." || exit 1
zmx=${1:-${ZMX_BIN:-}}
if [ -z "$zmx" ]; then
    for candidate in .build/release/zmx /Applications/Varnick.app/Contents/MacOS/zmx; do
        [ -x "$candidate" ] && { zmx=$candidate; break; }
    done
fi
[ -n "$zmx" ] || zmx=$(command -v zmx) || { echo "error: stop-watches: no zmx found (give its path)" >&2; exit 1; }
[ -x "$zmx" ] || { echo "error: stop-watches: $zmx is not executable" >&2; exit 1; }
ZMX_DIR=${VARNICK_ZMX_DIR:-/tmp/zmx-$(id -u)}
export ZMX_DIR
listing=$("$zmx" ls --short) || { echo "error: stop-watches: zmx did not list its sessions" >&2; exit 1; }
count=0
for name in $(printf '%s\n' "$listing" | grep '^varnick-watch-'); do
    "$zmx" kill "$name" >/dev/null 2>&1 && count=$((count + 1))
done
echo "stop-watches: ended $count watch session(s)"
