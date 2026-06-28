#!/usr/bin/env bash
# Quick setup for a self-contained MKB instance (Docker Compose).
# Idempotent: safe to re-run. Brings up surreal + Surrealist + hub, applies
# schema, seeds once, creates the read-only `viewer` user.
set -euo pipefail
cd "$(dirname "$0")"

command -v docker >/dev/null || { echo "docker not found — install Docker, or use ./native/up.sh"; exit 1; }
DC() { docker compose "$@"; }

# ── 1. .env with generated secrets on first run ──
if [ ! -f .env ]; then
  cp .env.example .env
  gen() { openssl rand -hex 16 2>/dev/null || head -c16 /dev/urandom | od -An -tx1 | tr -d ' \n'; }
  sed -i.bak "s/^SURREAL_PASS=.*/SURREAL_PASS=$(gen)/; s/^VIEWER_PASS=.*/VIEWER_PASS=$(gen)/" .env && rm -f .env.bak
  echo "generated .env with random secrets"
fi
set -a; . ./.env; set +a

# base64("viewer:<pass>") for Caddy's /sql auth injection
B64=$(printf 'viewer:%s' "$VIEWER_PASS" | base64 | tr -d '\n')
if grep -q '^MKB_VIEWER_B64=' .env; then
  sed -i.bak "s|^MKB_VIEWER_B64=.*|MKB_VIEWER_B64=$B64|" .env && rm -f .env.bak
else
  echo "MKB_VIEWER_B64=$B64" >> .env
fi
export MKB_VIEWER_B64="$B64"

# ── 2. bring up services ──
DC up -d || { echo "ERROR: 'docker compose up' failed — a host port may be in use (HUB_PORT=$HUB_PORT, SURREALIST_PORT=$SURREALIST_PORT, SURREAL_PORT=$SURREAL_PORT). Edit selfhost/.env to free ports and re-run."; exit 1; }

# ── 3. wait for surreal ──
printf "waiting for surreal"
for _ in $(seq 1 40); do
  [ "$(DC ps surreal --format '{{.Health}}' 2>/dev/null)" = "healthy" ] && break
  printf "."; sleep 1
done; echo

imp() { DC exec -T surreal /surreal import --endpoint http://localhost:8000 \
  --username root --password "$SURREAL_PASS" --namespace mkb --database mkb "$1" >/dev/null; }
runsql() { DC exec -T surreal /surreal sql --endpoint http://localhost:8000 \
  --username root --password "$SURREAL_PASS" --ns mkb --db mkb 2>/dev/null; }

# ── 4. schema + seed (only on a fresh DB) ──
if printf 'INFO FOR DB;' | runsql | grep -q 'DEFINE TABLE host'; then
  echo "schema already present — skipping schema + seed"
else
  for f in 00_namespace 01_core 02_topology 03_vector; do imp "/bootstrap/schema/$f.surql"; done
  imp /bootstrap/seed/homelab.surql
  echo "schema + seed applied"
fi

# ── 6. read-only viewer user for the hub ──
printf "DEFINE USER viewer ON ROOT PASSWORD '%s' ROLES VIEWER;\n" "$VIEWER_PASS" | runsql >/dev/null
echo "viewer user ready"

cat <<EOF

MKB is up (self-contained):
  Hub:        http://localhost:${HUB_PORT:-8800}/
  Surrealist: http://localhost:${SURREALIST_PORT:-8443}/
              (add connection: ws://localhost:${SURREAL_PORT:-8802}/rpc, user root, ns mkb, db mkb)
  DB / MCP:   ws://localhost:${SURREAL_PORT:-8802}/rpc

Stop with ./teardown.sh   (add -v to also delete the data volume)
MCP for Claude Code: see ./mcp.json
EOF
