#!/usr/bin/env bash
# Stop the fully-local instance (caddy + surreal started by native/up.sh).
set -euo pipefail
STATE="${MKB_STATE:-$HOME/.mkb-local}"
for svc in caddy surreal; do
  if [ -f "$STATE/$svc.pid" ]; then
    kill "$(cat "$STATE/$svc.pid")" 2>/dev/null || true
    rm -f "$STATE/$svc.pid"
  fi
done
echo "stopped. (data + local binaries kept at $STATE — 'rm -rf $STATE' to wipe)"
