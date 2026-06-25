#!/usr/bin/env bash
# Reference copy of the `surrealmcp` wrapper. Install it on each CLIENT machine as:
#   install -m755 scripts/surrealmcp-wrapper.sh ~/.local/bin/surrealmcp
# (must be named `surrealmcp` and on PATH so .mcp.json's "command": "surrealmcp" finds it.)
#
# Why a wrapper: SurrealMCP isn't on crates.io / GitHub releases — only the Docker
# image `surrealdb/surrealmcp`. This runs it as a stdio MCP server.
#
# Why --add-host: Docker replaces the container's DNS even under --network host, so a
# Tailscale MagicDNS name (e.g. `mkb`) does NOT resolve inside the container. We resolve
# the host out of $SURREALDB_URL on the host side via `tailscale ip` and inject it with
# --add-host. Re-resolved each launch, so a changed tailnet IP is picked up automatically.
# Falls back to plain DNS if the host isn't a tailnet name.
set -eo pipefail

addhost=()
host="$(printf '%s' "${SURREALDB_URL:-}" | sed -E 's#^[a-z]+://([^:/]+).*#\1#')"
if [ -n "$host" ] && command -v tailscale >/dev/null 2>&1; then
  ip="$(tailscale ip -4 "$host" 2>/dev/null | head -1 || true)"
  [ -n "$ip" ] && addhost=(--add-host "$host:$ip")
fi

exec docker run --rm -i --network host ${addhost[@]+"${addhost[@]}"} \
  -e SURREALDB_URL \
  -e SURREALDB_NS \
  -e SURREALDB_DB \
  -e SURREALDB_USER \
  -e SURREALDB_PASS \
  -e SURREAL_MCP_AUTH_DISABLED \
  surrealdb/surrealmcp:latest "$@"
