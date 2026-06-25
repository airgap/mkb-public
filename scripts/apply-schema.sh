#!/usr/bin/env bash
# Apply schema/*.surql in order, then load the homelab seed.
# Assumes the server from start-db.sh is already running.
set -euo pipefail

here="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
cd "$here/.."

if [[ -f .env ]]; then set -a; source .env; set +a; fi

ENDPOINT="${SURREAL_ENDPOINT:-http://localhost:8000}"
USER="${SURREAL_USER:-root}"
PASS="${SURREAL_PASS:-root}"
NS="${SURREALDB_NS:-mkb}"
DB="${SURREALDB_DB:-mkb}"

imp() {
  echo ">> importing $1"
  surreal import \
    --endpoint   "$ENDPOINT" \
    --username   "$USER" \
    --password   "$PASS" \
    --namespace  "$NS" \
    --database   "$DB" \
    "$1"
}

imp schema/00_namespace.surql
imp schema/01_core.surql
imp schema/02_topology.surql
imp schema/03_vector.surql
imp seed/homelab.surql

echo "done."
