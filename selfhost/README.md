# Self-contained MKB

A standalone MKB instance — SurrealDB + schema/seed + the hub UI + Surrealist — running
entirely on one machine with its own local data. Independent of the tailnet `mkb` droplet.

Clone the repo first (the scripts read `../schema`, `../seed`, `../web/hub`).

## Docker (recommended)

```bash
cd selfhost
./setup.sh            # generates .env (random secrets), brings everything up, applies schema+seed
```

Then open:

| | URL |
| --- | --- |
| **Hub** (stats, topology map, data explorer) | http://localhost:8080/ |
| **Surrealist** | http://localhost:8443/ |
| **DB / MCP** | ws://localhost:8000/rpc |

In Surrealist, add a connection: `ws://localhost:8000/rpc`, user `root` (password in
`selfhost/.env`), namespace `mkb`, database `mkb`.

- Re-run `./setup.sh` any time (idempotent — schema re-applies, seed runs only if empty).
- `./teardown.sh` stops it (data volume kept); `./teardown.sh -v` also wipes the data.
- Change ports / passwords in `.env`. All ports bind to `127.0.0.1` only.

What runs: `surreal` (v2.3.10, SurrealKV in a named volume) + `surrealist` + `caddy`
(serves the hub, injects a read-only `viewer` user for `/sql` so the UI carries no creds).

## Native (no Docker) — fully self-contained

For machines without Docker (Linux/macOS). **Nothing needs to be pre-installed** — the
script downloads pinned `surreal` + `caddy` binaries into `~/.mkb-local/bin` (a local
prefix, no sudo, nothing system-wide), then runs them on loopback and applies schema/seed.

```bash
cd selfhost
./native/up.sh       # installs surreal+caddy locally, starts DB + hub; data in ~/.mkb-local
./native/down.sh     # stop
```

Open `http://localhost:8080/`. Re-runnable (skips install + schema if already done).
`rm -rf ~/.mkb-local` wipes everything — binaries and data. Surrealist isn't bundled here
(it needs Docker); use the desktop app from https://surrealist.app pointed at
`ws://localhost:8000/rpc`. Override `MKB_STATE`, `HUB_PORT`, `SURREAL_PORT`,
`SURREAL_VER`, `CADDY_VER` via env.

## MCP (Claude Code)

`mcp.json` is a ready connection for the local instance. Copy it into your project as
`.mkb.json` (or merge), set `SURREALDB_PASS` to `SURREAL_PASS` from `.env`, ensure the
`surrealmcp` wrapper is on PATH (`scripts/surrealmcp-wrapper.sh`) and the image is pulled
(`docker pull surrealdb/surrealmcp`), then restart Claude Code.
