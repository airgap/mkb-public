#!/usr/bin/env bash
# Stop the native self-contained instance.
set -euo pipefail
STATE="${MKB_STATE:-$HOME/.mkb-local}"
caddy stop >/dev/null 2>&1 || true
if [ -f "$STATE/surreal.pid" ]; then
  kill "$(cat "$STATE/surreal.pid")" 2>/dev/null || true
  rm -f "$STATE/surreal.pid"
fi
echo "stopped. (data kept at $STATE — 'rm -rf $STATE' to wipe)"
