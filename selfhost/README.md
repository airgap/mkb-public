# Self-contained MKB

A standalone MKB instance — SurrealDB + schema/seed + the hub UI + Surrealist — running
entirely on one machine with its own local data. Independent of the tailnet `mkb` host.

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

## Native (no Docker)

Fallback for machines without Docker (Linux/macOS). Needs the `surreal` and `caddy`
binaries on PATH (the script tells you how to get them). Surrealist isn't bundled — use
the desktop app from https://surrealist.app pointed at `ws://localhost:8000/rpc`.

```bash
cd selfhost
./native/up.sh       # surreal + caddy on loopback; data in ~/.mkb-local
./native/down.sh     # stop
```

## MCP (Claude Code)

`mcp.json` is a ready connection for the local instance. Copy it into your project as
`.mkb.json` (or merge), set `SURREALDB_PASS` to `SURREAL_PASS` from `.env`, ensure the
`surrealmcp` wrapper is on PATH (`scripts/surrealmcp-wrapper.sh`) and the image is pulled
(`docker pull surrealdb/surrealmcp`), then restart Claude Code.
