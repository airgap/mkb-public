#!/usr/bin/env bash
# Fully-local, self-contained MKB — NO Docker. Installs pinned surreal + caddy into
# a local prefix ($STATE/bin), runs them on loopback, applies schema/seed. Linux/macOS.
# Nothing is installed system-wide; remove $STATE to wipe everything. Also downloads the
# Surrealist web build and serves it in-browser at :8443 — no Docker anywhere.
set -euo pipefail
cd "$(dirname "$0")/.."                 # selfhost/
REPO="$(cd .. && pwd)"
STATE="${MKB_STATE:-$HOME/.mkb-local}"
BIN="$STATE/bin"
HUB_PORT="${HUB_PORT:-8800}"; SURREAL_PORT="${SURREAL_PORT:-8802}"; SURREALIST_PORT="${SURREALIST_PORT:-8443}"
SURREAL_VER="${SURREAL_VER:-v2.3.10}"; CADDY_VER="${CADDY_VER:-2.8.4}"
SURREALIST_URL="${SURREALIST_URL:-https://github.com/airgap/mkb-public/releases/download/surrealist-web-3.9.3/surrealist-3.9.3-web.tar.gz}"
mkdir -p "$BIN"
export PATH="$BIN:$PATH"

# ── detect platform ──
case "$(uname -s)" in
  Linux)  SOS=linux;  COS=linux ;;
  Darwin) SOS=darwin; COS=mac ;;
  *) echo "unsupported OS: $(uname -s) (Linux/macOS only)"; exit 1 ;;
esac
case "$(uname -m)" in
  x86_64|amd64) ARCH=amd64 ;;
  aarch64|arm64) ARCH=arm64 ;;
  *) echo "unsupported arch: $(uname -m)"; exit 1 ;;
esac

# ── install pinned binaries into $BIN (skip if already there) ──
if [ ! -x "$BIN/surreal" ]; then
  echo "installing surreal $SURREAL_VER -> $BIN"
  curl -fsSL "https://download.surrealdb.com/$SURREAL_VER/surreal-$SURREAL_VER.$SOS-$ARCH.tgz" \
    | tar -xz -C "$BIN" surreal
  chmod +x "$BIN/surreal"
fi
if [ ! -x "$BIN/caddy" ]; then
  echo "installing caddy $CADDY_VER -> $BIN"
  curl -fsSL "https://github.com/caddyserver/caddy/releases/download/v$CADDY_VER/caddy_${CADDY_VER}_${COS}_${ARCH}.tar.gz" \
    | tar -xz -C "$BIN" caddy
  chmod +x "$BIN/caddy"
fi

# ── Surrealist web build, served in-browser (optional, best-effort; MKB_NO_SURREALIST=1 to skip) ──
if [ "${MKB_NO_SURREALIST:-0}" != "1" ] && [ ! -f "$STATE/surrealist/index.html" ]; then
  echo "installing Surrealist web build -> $STATE/surrealist"
  mkdir -p "$STATE/surrealist"
  curl -fsSL "$SURREALIST_URL" | tar -xz -C "$STATE/surrealist" \
    || { echo "  (Surrealist download failed — the hub still works; set MKB_NO_SURREALIST=1 to skip)"; rm -rf "$STATE/surrealist"; }
fi

# ── secrets (generated once) ──
if [ ! -f "$STATE/env" ]; then
  gen() { openssl rand -hex 16 2>/dev/null || head -c16 /dev/urandom | od -An -tx1 | tr -d ' \n'; }
  printf 'SURREAL_PASS=%s\nVIEWER_PASS=%s\n' "$(gen)" "$(gen)" > "$STATE/env"
fi
set -a; . "$STATE/env"; set +a
export MKB_VIEWER_B64="$(printf 'viewer:%s' "$VIEWER_PASS" | base64 | tr -d '\n')"

END="http://127.0.0.1:$SURREAL_PORT"

# ── surreal (background) ──
if ! curl -fsS "$END/health" >/dev/null 2>&1; then
  nohup surreal start --user root --pass "$SURREAL_PASS" --bind "127.0.0.1:$SURREAL_PORT" \
    "surrealkv:$STATE/mkb.db" >"$STATE/surreal.log" 2>&1 &
  echo $! > "$STATE/surreal.pid"
  for _ in $(seq 1 40); do curl -fsS "$END/health" >/dev/null 2>&1 && break; sleep 0.5; done
  curl -fsS "$END/health" >/dev/null 2>&1 \
    || { echo "ERROR: surreal didn't start on port $SURREAL_PORT — is the port in use? See $STATE/surreal.log. Re-run with a free port, e.g. SURREAL_PORT=18802 ./native/up.sh"; exit 1; }
fi

# ── schema + seed (only on a fresh DB) + viewer (always, idempotent) ──
if printf 'INFO FOR DB;' | surreal sql --endpoint "$END" -u root -p "$SURREAL_PASS" --ns mkb --db mkb 2>/dev/null | grep -q 'DEFINE TABLE host'; then
  echo "schema already present — skipping schema + seed"
else
  for f in 00_namespace 01_core 02_topology 03_vector; do
    surreal import --endpoint "$END" -u root -p "$SURREAL_PASS" --ns mkb --db mkb "$REPO/schema/$f.surql"
  done
  surreal import --endpoint "$END" -u root -p "$SURREAL_PASS" --ns mkb --db mkb "$REPO/seed/homelab.surql"
  echo "schema + seed applied"
fi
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
# Surrealist on its own port (own origin — its assets use absolute paths)
if [ -f "$STATE/surrealist/index.html" ]; then
  cat >> "$STATE/Caddyfile" <<EOF
:$SURREALIST_PORT {
	encode gzip
	root * $STATE/surrealist
	try_files {path} /index.html
	file_server
}
EOF
fi
# restart caddy via explicit pid control (no admin API needed)
[ -f "$STATE/caddy.pid" ] && kill "$(cat "$STATE/caddy.pid")" 2>/dev/null || true
nohup caddy run --config "$STATE/Caddyfile" --adapter caddyfile >"$STATE/caddy.log" 2>&1 &
echo $! > "$STATE/caddy.pid"
for _ in $(seq 1 20); do curl -fsS "http://127.0.0.1:$HUB_PORT/" >/dev/null 2>&1 && break; sleep 0.3; done
curl -fsS "http://127.0.0.1:$HUB_PORT/" >/dev/null 2>&1 \
  || { echo "ERROR: the web server didn't start — a port may be in use (HUB_PORT=$HUB_PORT, SURREALIST_PORT=$SURREALIST_PORT). See $STATE/caddy.log; override the busy port and re-run, e.g. HUB_PORT=18800 ./native/up.sh"; exit 1; }

if [ -f "$STATE/surrealist/index.html" ]; then
  SLINE="http://localhost:$SURREALIST_PORT/  (connect ws://localhost:$SURREAL_PORT/rpc, ns mkb, db mkb, user root)"
else
  SLINE="not installed — desktop app https://surrealist.app -> ws://localhost:$SURREAL_PORT/rpc"
fi

cat <<EOF

MKB (fully local, no Docker) is up:
  Hub:        http://localhost:$HUB_PORT/
  Surrealist: $SLINE
  DB:         ws://localhost:$SURREAL_PORT/rpc   (root password in $STATE/env)
  Binaries:   $BIN  (surreal $SURREAL_VER, caddy $CADDY_VER — nothing installed system-wide)
  MCP (Claude Code, no Docker): scripts/mkb-mcp.mjs via node — see selfhost/mcp.json
  Stop: ./native/down.sh
EOF
