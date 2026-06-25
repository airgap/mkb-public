#!/usr/bin/env bash
# Native (no-Docker) self-contained MKB: surreal + caddy on loopback. Linux/macOS.
# Fallback for machines without Docker — the Docker Compose path (../setup.sh) is
# the primary one. Surrealist isn't bundled here; use the desktop app.
set -euo pipefail
cd "$(dirname "$0")/.."                 # selfhost/
REPO="$(cd .. && pwd)"
STATE="${MKB_STATE:-$HOME/.mkb-local}"
HUB_PORT="${HUB_PORT:-8080}"; SURREAL_PORT="${SURREAL_PORT:-8000}"
mkdir -p "$STATE"

# ── secrets (generated once) ──
if [ ! -f "$STATE/env" ]; then
  gen() { openssl rand -hex 16 2>/dev/null || head -c16 /dev/urandom | od -An -tx1 | tr -d ' \n'; }
  printf 'SURREAL_PASS=%s\nVIEWER_PASS=%s\n' "$(gen)" "$(gen)" > "$STATE/env"
fi
set -a; . "$STATE/env"; set +a
export MKB_VIEWER_B64="$(printf 'viewer:%s' "$VIEWER_PASS" | base64 | tr -d '\n')"

# ── binaries ──
command -v surreal >/dev/null || { echo "surreal not found — install: curl -fsSL https://install.surrealdb.com | sh"; exit 1; }
command -v caddy   >/dev/null || { echo "caddy not found — install the single binary from https://caddyserver.com/download and re-run"; exit 1; }

END="http://127.0.0.1:$SURREAL_PORT"

# ── surreal (background) ──
if ! curl -fsS "$END/health" >/dev/null 2>&1; then
  nohup surreal start --user root --pass "$SURREAL_PASS" --bind "127.0.0.1:$SURREAL_PORT" \
    "surrealkv:$STATE/mkb.db" >"$STATE/surreal.log" 2>&1 &
  echo $! > "$STATE/surreal.pid"
  for _ in $(seq 1 40); do curl -fsS "$END/health" >/dev/null 2>&1 && break; sleep 0.5; done
fi

# ── schema + seed-once + viewer ──
for f in 00_namespace 01_core 02_topology 03_vector; do
  surreal import --endpoint "$END" -u root -p "$SURREAL_PASS" --ns mkb --db mkb "$REPO/schema/$f.surql"
done
COUNT=$(printf 'SELECT count() FROM host GROUP ALL;' | surreal sql --endpoint "$END" -u root -p "$SURREAL_PASS" --ns mkb --db mkb 2>/dev/null | grep -oE 'count: [0-9]+' | grep -oE '[0-9]+' | head -1 || true)
[ "${COUNT:-0}" -gt 0 ] 2>/dev/null || surreal import --endpoint "$END" -u root -p "$SURREAL_PASS" --ns mkb --db mkb "$REPO/seed/homelab.surql"
printf "DEFINE USER viewer ON ROOT PASSWORD '%s' ROLES VIEWER;\n" "$VIEWER_PASS" | surreal sql --endpoint "$END" -u root -p "$SURREAL_PASS" >/dev/null

# ── caddy (serves the hub, injects viewer auth for /sql) ──
cat > "$STATE/Caddyfile" <<EOF
{
	admin off
	auto_https off
}
:$HUB_PORT {
	encode gzip
	handle /sql* {
		reverse_proxy 127.0.0.1:$SURREAL_PORT {
			header_up Authorization "Basic {\$MKB_VIEWER_B64}"
			header_up surreal-ns mkb
			header_up surreal-db mkb
		}
	}
	handle /rpc* {
		reverse_proxy 127.0.0.1:$SURREAL_PORT
	}
	handle {
		root * $REPO/web/hub
		try_files {path} {path}/ /index.html
		file_server
	}
}
EOF
caddy stop >/dev/null 2>&1 || true
caddy start --config "$STATE/Caddyfile" --adapter caddyfile

cat <<EOF

MKB (native) is up:
  Hub: http://localhost:$HUB_PORT/
  DB:  ws://localhost:$SURREAL_PORT/rpc   (root password in $STATE/env)
  Surrealist: desktop app https://surrealist.app -> ws://localhost:$SURREAL_PORT/rpc, ns mkb, db mkb
  Stop: ./native/down.sh
EOF
