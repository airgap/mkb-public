# Self-contained MKB

A standalone MKB instance — SurrealDB + schema/seed + the hub UI — on one machine with its
own local data, independent of the tailnet host. Two ways to run it; **the no-Docker path
needs nothing pre-installed and uses no Docker at all** (DB, hub, *and* MCP).

Clone the repo first (the scripts read `../schema`, `../seed`, `../web/hub`).

## No Docker (fully self-contained)

Downloads pinned `surreal` + `caddy` into `~/.mkb-local/bin` (a local prefix — no sudo,
nothing system-wide), runs them on loopback, applies schema/seed. Linux/macOS; needs only
`curl` + a shell.

```bash
cd selfhost
./native/up.sh       # installs surreal+caddy locally, starts DB + hub; data in ~/.mkb-local
./native/down.sh     # stop
```

Open **http://localhost:8080/** — the hub (stats, topology map, data explorer). Re-runnable
(skips install/schema if already done). `rm -rf ~/.mkb-local` wipes binaries + data. Override
`MKB_STATE` / `HUB_PORT` / `SURREAL_PORT` / `SURREAL_VER` / `CADDY_VER` via env.

Surrealist (the full GUI) isn't bundled here — it ships only as a Docker image. Use the
**desktop app** from https://surrealist.app pointed at `ws://localhost:8000/rpc` (ns `mkb`,
db `mkb`, user `root` — password in `~/.mkb-local/env`). The hub covers topology + data
browsing in-browser without it.

## Docker

If you *do* have Docker, this adds **Surrealist in-browser** and uses containers instead of
local binaries:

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
