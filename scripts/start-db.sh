#!/usr/bin/env bash
# Start the SurrealDB server backing MKB. Run this ON the `mkb` tailnet host.
# Set SURREAL_BIND to mkb's own tailnet IP (e.g. 100.64.0.x:8000) so peers can
# reach it — don't leave it on loopback, and don't bind 0.0.0.0.
set -euo pipefail

here="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"

# Load .env (gitignored) if present.
if [[ -f "$here/../.env" ]]; then
  set -a; source "$here/../.env"; set +a
fi

mkdir -p "$HOME/.mkb"

# surreal 2.3.x: surrealkv:<path> storage scheme, path is a trailing positional.
exec surreal start \
  --user "${SURREAL_USER:-root}" \
  --pass "${SURREAL_PASS:-root}" \
  --bind "${SURREAL_BIND:-127.0.0.1:8000}" \
  "surrealkv:$HOME/.mkb/mkb.db"
