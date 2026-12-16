#!/usr/bin/env bash
# Stops only the wrangler process group launch.sh started (from $EVIDENCE/wrangler.pgid). Keeps the evidence.
set -u
root=$(git -C "$(dirname "$0")" rev-parse --show-toplevel)
EVIDENCE="${EVIDENCE:-$root/.scratch/verify-app}"
f="$EVIDENCE/wrangler.pgid"
[ -f "$f" ] || { echo "cleanup: nothing started (no $f)"; exit 0; }
pgid=$(cat "$f")
kill -TERM -- "-$pgid" 2>/dev/null
for _ in $(seq 10); do kill -0 -- "-$pgid" 2>/dev/null || break; sleep 0.5; done
kill -KILL -- "-$pgid" 2>/dev/null
rm -f "$f"
echo "cleanup: stopped process group $pgid; evidence kept in $EVIDENCE"
