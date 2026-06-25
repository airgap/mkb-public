# MKB — a Local Knowledge Base

Local, single-user, multi-model knowledge base over **SurrealDB**. Two jobs:

1. Model network topologies as a real graph (homelab, Tailscale mesh, per-project deploys).
2. Hold a cross-project knowledge base that **Claude Code can query and write to over MCP**.

Not production data, not durability-critical. `~/.mkb` is a working store, not a vault —
anything you care about long-term goes to git / M-DISC. See [`docs/DESIGN.md`](docs/DESIGN.md)
for the full rationale.

## Architecture

```
Claude Code ──MCP──► SurrealMCP ──ws/rpc──┐
                                          ├─► surreal server on tailnet host `mkb`
Surrealist  ──────────ws/rpc──────────────┘   (mkb:8000) ──► ~/.mkb/mkb.db
```

The `surreal` server runs on the **tailnet host `mkb`** (MagicDNS; tailnet IP ~`100.64.0.2`, port 8000);
every other machine is a client reaching it over Tailscale. NS/DB = `mkb`/`mkb`,
backend SurrealKV. Creds live in `.env` (gitignored) — never committed.

## Quickstart

```bash
cp .env.example .env            # fill in SURREAL_PASS / SURREALDB_PASS

# Server: runs on the `mkb` host — ./scripts/start-db.sh there with SURREAL_BIND=<mkb-tailnet-ip>:8000

# Client (this machine): apply schema + seed against mkb (sources .env for endpoint+creds)
./scripts/apply-schema.sh

# prove traversal works (reads endpoint/creds from .env)
set -a; source .env; set +a
surreal sql --endpoint "$SURREAL_ENDPOINT" \
  --username "$SURREAL_USER" --password "$SURREAL_PASS" \
  --namespace mkb --database mkb --pretty <<'SQL'
SELECT ->connects_to->host.name AS peers FROM host:workstation;
SELECT <-connects_to<-host.name AS peers FROM host:phone;
SQL
```

## Layout

```
schema/   00_namespace · 01_core · 02_topology · 03_vector (optional)
seed/     homelab.surql        — the actual homelab topology
scripts/  start-db.sh · apply-schema.sh · embed.ts (optional, Ollama)
mcp/      config.json          — SurrealMCP wiring for Claude Code
docs/     DESIGN.md            — full design doc
```

## MCP (Claude Code)

SurrealMCP is **not** published to crates.io or as a GitHub release binary — only as a
Docker image (`surrealdb/surrealmcp`, v0.4.0). So "installing" it is a thin `surrealmcp`
wrapper on PATH that runs the image as a stdio MCP server:

```bash
docker pull surrealdb/surrealmcp:latest
install -m755 scripts/surrealmcp-wrapper.sh ~/.local/bin/surrealmcp   # must be named `surrealmcp`
```

`SURREAL_MCP_AUTH_DISABLED=true` turns off the image's SurrealDB-Cloud OAuth (unwanted for
local stdio). The wrapper also handles a Docker gotcha: Docker swaps the container's DNS even
under `--network host`, so the tailnet name `mkb` won't resolve inside it — the wrapper
resolves `mkb` on the host via `tailscale ip` and injects `--add-host` (re-resolved each
launch). See `scripts/surrealmcp-wrapper.sh` and `docs/DESIGN.md` §8.

- **`.mcp.json`** (repo root) is the live, project-scoped config Claude Code auto-loads.
  **Restart Claude Code** for it to pick the server up — MCP servers load at startup.
- **`mcp/config.json`** is the same content as a copyable reference (Claude Desktop etc.).

Once wired, Claude Code runs SurrealQL directly via the `query` tool (plus `select`/`create`/
`update`/`relate`/…) — "add a note about X under a project and tag it", "show the topology
two hops from workstation".

## Embeddings (optional)

`scripts/embed.ts` backfills `note.embedding` via local Ollama (`nomic-embed-text`, 768-dim),
enabling semantic recall. Requires `schema/03_vector.surql` applied. Skip it and the core
store still works — just drop the vector index and the `<|k|>` query.

## Web interfaces (tailnet)

Hosted on `mkb`, reachable from any tailnet device:

| URL | What |
| --- | --- |
| **`https://mkb.your-tailnet.ts.net/`** | Hub: live stats, interactive **topology map**, **data explorer**. |
| **`https://mkb.your-tailnet.ts.net:8443/`** | **Surrealist** — official GUI (query / schema / record graph). |

`tailscale serve` (HTTPS) → Caddy (static + DB reverse-proxy) → surreal. The custom pages
(`web/hub/`) query `/sql` with **no embedded credentials** — Caddy injects a read-only `viewer`
user, so they can only read. `scripts/deploy-web.sh` pushes UI updates; one-time infra is in
`infra/` and `docs/DESIGN.md` §11.

## Self-contained instance

Run the whole stack (DB + schema/seed + hub + Surrealist) standalone on one machine,
independent of the tailnet host:

```bash
cd selfhost && ./setup.sh      # Docker Compose: http://localhost:8080/ (hub), :8443 (Surrealist)
# or, no Docker:  ./native/up.sh
```

See [`selfhost/README.md`](selfhost/README.md). Idempotent; `./teardown.sh` to stop.
