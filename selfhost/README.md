# Self-contained MKB

A standalone MKB instance — SurrealDB + schema/seed + the hub UI + Surrealist — on one
machine with its own local data, independent of the tailnet host. Two ways to run it;
**the no-Docker path needs nothing pre-installed and uses no Docker at all** — DB, hub,
Surrealist, *and* MCP.

Clone the repo first (the scripts read `../schema`, `../seed`, `../web/hub`).

## No Docker (fully self-contained)

Downloads pinned `surreal` + `caddy` (and the Surrealist web build) into `~/.mkb-local`
(a local prefix — no sudo, nothing system-wide), runs them on loopback, applies schema/seed.
Linux/macOS; needs only `curl` + a shell.

```bash
cd selfhost
./native/up.sh       # installs surreal+caddy+Surrealist locally, starts everything
./native/down.sh     # stop
```

| | URL |
| --- | --- |
| **Hub** (stats, topology map, data explorer) | http://localhost:8080/ |
| **Surrealist** (full GUI, in-browser) | http://localhost:8443/ |
| **DB / MCP** | ws://localhost:8000/rpc |

Re-runnable (skips install/schema if already done). `rm -rf ~/.mkb-local` wipes binaries +
data. Override `MKB_STATE` / `HUB_PORT` / `SURREALIST_PORT` / `SURREAL_PORT` / `SURREAL_VER` /
`CADDY_VER` via env; `MKB_NO_SURREALIST=1` skips the Surrealist download.

Surrealist is the official MIT-licensed web build, decompressed from its Docker image and
served as plain static files (no Docker) — fetched once from this repo's releases
(~33 MB). In Surrealist, add a connection: `ws://localhost:8000/rpc`, user `root` (password in
`~/.mkb-local/env`), ns `mkb`, db `mkb`.

## Docker

Same result using containers instead of local binaries (Surrealist comes from its official
image rather than the decompressed web build):

```bash
cd selfhost
./setup.sh           # generates .env, brings up surreal + Surrealist + hub, applies schema+seed
```

| | URL |
| --- | --- |
| Hub | http://localhost:8080/ |
| Surrealist | http://localhost:8443/ |
| DB | ws://localhost:8000/rpc |

`./teardown.sh` stops it (`-v` also wipes the data volume). Idempotent; ports bind `127.0.0.1`
only; passwords in `selfhost/.env`.

## MCP (Claude Code) — no Docker

`mcp.json` wires the local DB to Claude Code via **`scripts/mkb-mcp.mjs`**, a zero-dependency
Node stdio MCP server (needs Node 18+ or Bun — **no Docker, no npm install**). Copy `mcp.json`
into the repo root as `.mkb.json` (or merge), set `SURREALDB_PASS` to your root password
(`selfhost/.env` for Docker, `~/.mkb-local/env` for native), then restart Claude Code. It
exposes a `query` tool that runs SurrealQL.

> Prefer the official `surrealmcp` and have Docker? Use `../mcp/config.json` +
> `scripts/surrealmcp-wrapper.sh` instead.
