# MKB — a Local Knowledge Base — Design

> Local, single-user, multi-model knowledge base over SurrealDB.
> Repo: `github.com/airgap/mkb-public`
> Two jobs: (1) model network topologies as a real graph, (2) hold a cross-project
> knowledge base that Claude Code can query and write to over MCP.

---

## 1. Scope & non-goals

**In scope**

- Graph store for network topologies (homelab, Tailscale mesh, per-project deployment graphs).
- Document store for project notes / findings / snippets, linked to projects and reusable concepts.
- Optional local vector search over notes (semantic recall for Claude Code context).
- MCP access so Claude Code reads/writes MKB directly as tool calls.

**Non-goals**

- Not production data. Not durability-critical.
- No cloud, no auth complexity beyond a local root user bound to loopback.
- Not archival-grade. Anything you care about long-term goes to git / M-DISC as usual.
  SurrealKV here is a working store, not a vault.

---

## 2. Architecture decision

**Run as a local server, not embedded.** SurrealMCP connects over a socket
(`ws://localhost:8000/rpc`), so we need a listening instance. Embed mode is
in-process only and would lock the DB to a single host process — no MCP, no
second client (e.g. Surrealist for browsing).

```
┌─────────────┐   ws/rpc    ┌──────────────────┐   surrealkv file   ┌──────────┐
│ Claude Code │ ──MCP────►  │   SurrealMCP     │ ─────────────────► │ surreal  │
└─────────────┘             │  (surrealmcp)    │                    │  server  │
┌─────────────┐             └──────────────────┘                    │ :8000    │
│ Surrealist  │ ──ws/rpc──────────────────────────────────────────►│          │
└─────────────┘                                                     └────┬─────┘
                                                                         ▼
                                                                  ~/.mkb/mkb.db
```

- **Backend:** SurrealKV (`surrealkv:`). RocksDB is the more battle-tested alt; either
  is fine locally. SurrealKV keeps it dependency-light and is the native path.
- **Bind:** the server runs on the tailnet host **`mkb`** (reach via MagicDNS; tailnet IP
  ~`100.64.0.2`, can change) and binds its tailnet IP on `:8000` so peers reach it
  over Tailscale — *not* loopback (that's the trap below), and not
  `0.0.0.0`. Clients connect to `http://mkb:8000` / `ws://mkb:8000/rpc` via MagicDNS.
- **NS / DB:** `mkb` / `mkb`.
- **Auth:** single root user. Real creds live in `.env` and `.mcp.json` (both gitignored);
  committed `mcp/config.json` / `.env.example` carry placeholders only.

> **Deployment note.** The "on the tailnet" branch hosts the DB on a peer (call it `mkb`),
> reachable across the mesh. Exposure is the tailnet, not loopback — acceptable because
> Tailscale is the trust boundary. The SurrealMCP wrapper's `--network host` lets the
> container resolve the peer via MagicDNS. (For a single-machine setup, use `selfhost/`.)

> ⚠️ Verify exact CLI storage-path syntax against the installed SurrealDB version
> before scripting — the storage scheme string has shifted across 2.x releases.
> The shape is `surreal start --user root --pass root surrealkv:<path>`.
>
> **Verified on SurrealDB 2.3.10:** `surrealkv:$HOME/.mkb/mkb.db` boots clean (normalizes
> internally to `surrealkv://`, store is a directory). `--user` / `--pass` / `--bind` are
> valid (aliases of `--username` / `--password`).

---

## 3. Data model

Two halves that share one graph: **knowledge** (projects/notes/concepts) and
**topology** (hosts/services). They connect through a generic `references` edge so a
note can point at a host, a concept can tag a service, etc.

### Entities (node tables)

| Table     | Purpose                                              | Link style |
| --------- | ---------------------------------------------------- | ---------- |
| `project` | Top-level project (one per thing you work on)        | hub        |
| `note`    | A knowledge entry — markdown body, the main payload  | document   |
| `concept` | Reusable idea/tech/protocol spanning projects        | tag target |
| `host`    | Topology node — workstation, laptop, phone, vps, ctr | graph node |
| `service` | Software running on a host                           | graph node |

### Edges (relation tables)

| Edge          | From → To         | Carries                            |
| ------------- | ----------------- | ---------------------------------- |
| `connects_to` | host → host       | `via`, `protocol`, `port`, `iface` |
| `runs`        | host → service    | —                                  |
| `depends_on`  | service → service | optional `note`                    |
| `references`  | note → any        | optional `note` (why)              |
| `relates_to`  | note → note       | optional `kind`                    |

**Why graph edges for topology, record links for ownership.** Connections are M:N
with their own metadata (protocol, transport) and you want bidirectional traversal —
that's exactly what `RELATE` edges are for. A note belonging to a project is a simple
1:N ownership pointer, so that's a record-link field, not an edge. Tags
(`note.concepts`) are an array of record links — cheaper than an edge table and you
rarely traverse *from* a concept en masse (and when you do, the reverse query still works).

---

## 4. Schema (`.surql`)

Split across files so Claude Code can apply them in order. SCHEMAFULL on the spine
for integrity; flexible fields stay `option<>`. See `schema/` for the authoritative
copies — the snippets below mirror them.

### `schema/00_namespace.surql`

```surql
DEFINE NAMESPACE IF NOT EXISTS mkb;
USE NS mkb;
DEFINE DATABASE IF NOT EXISTS mkb;
```

### `schema/01_core.surql`

```surql
USE NS mkb DB mkb;

-- ── project ───────────────────────────────────────────────
DEFINE TABLE project SCHEMAFULL;
DEFINE FIELD name    ON project TYPE string;
DEFINE FIELD slug    ON project TYPE string;
DEFINE FIELD status  ON project TYPE string
  ASSERT $value IN ['active','paused','archived','idea'] DEFAULT 'active';
DEFINE FIELD summary ON project TYPE option<string>;
DEFINE FIELD tech    ON project TYPE option<array<string>>;
DEFINE FIELD created ON project TYPE datetime DEFAULT time::now();
DEFINE FIELD updated ON project TYPE datetime VALUE time::now();
DEFINE INDEX project_slug ON project FIELDS slug UNIQUE;

-- ── concept (reusable tech / pattern / protocol / idea) ────
DEFINE TABLE concept SCHEMAFULL;
DEFINE FIELD name        ON concept TYPE string;
DEFINE FIELD kind        ON concept TYPE string
  ASSERT $value IN ['tech','pattern','protocol','idea','tool'] DEFAULT 'tech';
DEFINE FIELD description ON concept TYPE option<string>;
DEFINE INDEX concept_name ON concept FIELDS name UNIQUE;

-- ── note (the main payload) ────────────────────────────────
DEFINE TABLE note SCHEMAFULL;
DEFINE FIELD title    ON note TYPE string;
DEFINE FIELD body     ON note TYPE string;                      -- markdown
DEFINE FIELD project  ON note TYPE option<record<project>>;
DEFINE FIELD concepts ON note TYPE option<array<record<concept>>> DEFAULT [];
DEFINE FIELD tags     ON note TYPE option<array<string>> DEFAULT [];
DEFINE FIELD source   ON note TYPE option<string>;             -- url / file / chat ref
DEFINE FIELD embedding ON note TYPE option<array<float>>;      -- filled by embed step
DEFINE FIELD created  ON note TYPE datetime DEFAULT time::now();
DEFINE FIELD updated  ON note TYPE datetime VALUE time::now();
DEFINE INDEX note_title ON note FIELDS title;
```

### `schema/02_topology.surql`

```surql
USE NS mkb DB mkb;

-- ── host (topology node) ───────────────────────────────────
DEFINE TABLE host SCHEMAFULL;
DEFINE FIELD name      ON host TYPE string;
DEFINE FIELD kind      ON host TYPE string
  ASSERT $value IN ['workstation','laptop','handheld','phone','router','vps','container','nas'];
DEFINE FIELD addresses ON host TYPE option<array<string>> DEFAULT []; -- LAN/tailnet IPs
DEFINE FIELD os        ON host TYPE option<string>;
DEFINE FIELD project   ON host TYPE option<record<project>>;        -- if topology is project-scoped
DEFINE FIELD notes     ON host TYPE option<string>;
DEFINE INDEX host_name ON host FIELDS name UNIQUE;

-- ── service ────────────────────────────────────────────────
DEFINE TABLE service SCHEMAFULL;
DEFINE FIELD name     ON service TYPE string;
DEFINE FIELD port     ON service TYPE option<int>;
DEFINE FIELD protocol ON service TYPE option<string>;

-- ── edges ──────────────────────────────────────────────────
DEFINE TABLE connects_to TYPE RELATION FROM host TO host SCHEMAFULL;
DEFINE FIELD via      ON connects_to TYPE option<string>;  -- tailscale | lan | wireguard | usb
DEFINE FIELD protocol ON connects_to TYPE option<string>;
DEFINE FIELD port     ON connects_to TYPE option<int>;
DEFINE FIELD iface    ON connects_to TYPE option<string>;

DEFINE TABLE runs       TYPE RELATION FROM host TO service SCHEMAFULL;
DEFINE TABLE depends_on TYPE RELATION FROM service TO service SCHEMAFULL;
DEFINE FIELD note ON depends_on TYPE option<string>;

DEFINE TABLE references  TYPE RELATION SCHEMAFULL;  -- note -> any
DEFINE FIELD note ON references TYPE option<string>;
DEFINE TABLE relates_to  TYPE RELATION FROM note TO note SCHEMAFULL;
DEFINE FIELD kind ON relates_to TYPE option<string>;
```

### `schema/03_vector.surql` (optional, enable when embedding)

```surql
USE NS mkb DB mkb;
-- Dimension must match your embedding model. nomic-embed-text (Ollama) = 768.
DEFINE INDEX note_vec ON note FIELDS embedding HNSW DIMENSION 768 DIST COSINE;
```

---

## 5. Seed data — an example topology (`seed/homelab.surql`)

Replace with your own. Tailscale tailnet IPs are in `100.64.0.0/10` (CGNAT).

```surql
USE NS mkb DB mkb;

CREATE host:desktop SET name='desktop', kind='workstation', os='Linux',
  addresses=['100.64.0.10'], notes='main workstation';
CREATE host:laptop  SET name='laptop',  kind='laptop', os='Linux',   addresses=['100.64.0.11'];
CREATE host:phone   SET name='phone',   kind='phone',  os='Android', addresses=['100.64.0.12'];
CREATE host:db      SET name='db',      kind='vps',    os='Linux',   addresses=['100.64.0.2'],
  notes='cloud host running the knowledge base';

-- Tailscale mesh: model the hub-and-spoke you care about
RELATE host:desktop->connects_to->host:laptop SET via='tailscale', protocol='wireguard';
RELATE host:desktop->connects_to->host:phone  SET via='tailscale', protocol='wireguard';
RELATE host:desktop->connects_to->host:db     SET via='tailscale', protocol='wireguard';

-- The DB host runs SurrealDB
CREATE service:surrealdb SET name='surrealdb', port=8000, protocol='ws';
RELATE host:db->runs->service:surrealdb;

CREATE project:example SET name='Example Project', slug='example', status='active',
  summary='A sample project — replace with your own.', tech=['rust','sqlite'];
```

---

## 6. Query cookbook (the stuff you'll actually run)

```surql
-- Everything the workstation connects to, with transport
SELECT ->connects_to.via AS via, ->connects_to->host.name AS peer FROM host:desktop;

-- Reverse: who connects TO a given host
SELECT <-connects_to<-host.name AS peers FROM host:phone;

-- Services running on a host
SELECT ->runs->service.* FROM host:desktop;

-- All notes for a project, newest first, with their concepts expanded
SELECT title, created, concepts.name FROM note
  WHERE project = project:example ORDER BY created DESC;

-- Reverse traversal: which projects touch a concept (via notes tagged with it)
SELECT DISTINCT project.name FROM note WHERE concepts CONTAINS concept:tailscale;

-- Multi-hop topology: 2 hops out from workstation
SELECT ->connects_to->host->connects_to->host.name AS two_hops FROM host:desktop;

-- Full-text-ish: notes mentioning a term
SELECT title, project.name FROM note WHERE body CONTAINS 'wireguard';

-- Semantic recall (once embeddings exist) — top-5 nearest notes to a query vector
SELECT title, vector::similarity::cosine(embedding, $q) AS score
  FROM note WHERE embedding <|5|> $q ORDER BY score DESC;
```

---

## 7. Embeddings (optional, local via Ollama)

Pipeline: on note create/update, embed `title + body` with `nomic-embed-text`
(768-dim) through a local Ollama instance, write the vector
back to `note.embedding`. Keep it a separate script so the core store works without it.

- `scripts/embed.ts` — pull notes where `embedding = NONE`, POST to
  `http://localhost:11434/api/embeddings`, `UPDATE` the record.
- Run on demand or via a file-watcher. Don't block writes on it.
- If you skip embeddings entirely, drop `03_vector.surql` and the `<|k|>` query.

---

## 8. MCP integration

Run the official SurrealMCP against the local instance so Claude Code gets MKB as tools.

`mcp/config.json` (Claude Code / Claude Desktop form):

```json
{
  "mcpServers": {
    "mkb": {
      "command": "surrealmcp",
      "args": ["start"],
      "env": {
        "SURREALDB_URL": "ws://localhost:8000/rpc",
        "SURREALDB_NS": "mkb",
        "SURREALDB_DB": "mkb",
        "SURREALDB_USER": "root",
        "SURREALDB_PASS": "root"
      }
    }
  }
}
```

Docker alternative if you don't want the binary on PATH: `surrealdb/surrealmcp:latest`
with `--network host` so it can reach `localhost:8000`.

**No-Docker option.** Because SurrealMCP ships *only* as a Docker image, environments
without Docker (e.g. locked-down work machines) use `scripts/mkb-mcp.mjs` instead — a
zero-dependency Node (or Bun) stdio MCP server that wraps SurrealDB's HTTP `/sql` and
exposes a `query` tool. No Docker, no `npm install`. Config in `selfhost/mcp.json`
(`command: node, args: [scripts/mkb-mcp.mjs]`). This is the MCP path for the fully-local
`selfhost/native` setup.

> **Install reality (surrealmcp v0.4.0).** SurrealMCP is *only*
> distributed as the Docker image — not on crates.io, no GitHub release binary, and
> `install.surrealdb.com/mcp` just fetches the generic `surreal` binary. So the actual
> install is a thin wrapper at `~/.local/bin/surrealmcp`:
>
> ```bash
> #!/usr/bin/env bash
> exec docker run --rm -i --network host \
>   -e SURREALDB_URL -e SURREALDB_NS -e SURREALDB_DB \
>   -e SURREALDB_USER -e SURREALDB_PASS -e SURREAL_MCP_AUTH_DISABLED \
>   surrealdb/surrealmcp:latest "$@"
> ```
>
> Two extra env knobs the original config omitted but the image needs for local use:
> - `SURREAL_MCP_AUTH_DISABLED=true` — the image defaults to SurrealDB-Cloud OAuth
>   (`--server-url https://mcp.surrealdb.com`); disable it for local stdio.
> - `--network host` in the wrapper — so `ws://localhost:8000/rpc` resolves to the host.
>
> The live config Claude Code loads is **`.mcp.json` at the repo root** (project scope);
> `mcp/config.json` is the same content kept as a portable reference. Restart Claude Code
> after wiring — MCP servers are loaded at startup. The server exposes `query` (raw
> SurrealQL) plus `select`/`create`/`update`/`upsert`/`insert`/`delete`/`relate` and
> `use_namespace`/`use_database`.
>
> **Docker DNS vs MagicDNS gotcha.** Docker replaces the container's resolver *even under
> `--network host`*, so the tailnet name `mkb` does **not** resolve inside the container
> (`failed to lookup address information`). The wrapper (`scripts/surrealmcp-wrapper.sh`,
> installed as `~/.local/bin/surrealmcp`) works around it: it parses the host out of
> `$SURREALDB_URL`, resolves it on the *host* via `tailscale ip -4 <name>`, and injects
> `--add-host <name>:<ip>`. Re-resolved every launch, so a changed tailnet IP just works.

### 8.1 Server provisioning on `mkb`

The `surreal` server runs on a small Linux host on your tailnet (a VPS or homelab box;
referred to here as `mkb`) as a systemd service:

- **Binary:** pinned `surreal` v2.3.10 (linux-amd64) in `/usr/local/bin` — matches clients.
- **Creds:** `/etc/mkb/surreal.env` (mode `600`) holds `SURREAL_USER`/`SURREAL_PASS` so the
  password is injected via env, never visible in `ps` or the unit file.
- **Bind:** wrapper `/usr/local/bin/start-mkb-surreal` resolves the host's own tailnet IP
  at start (`tailscale ip -4`) and binds `<tailnet-ip>:8000`. **Never `0.0.0.0`** — if the
  host has a public IP, `0.0.0.0:8000` + root creds would expose the DB to the internet.
  A host firewall blocking the port is belt-and-suspenders on top of the tailnet-only bind.
- **Unit:** `surreal.service`, `EnvironmentFile=/etc/mkb/surreal.env`,
  `After=tailscaled.service`, `Restart=always` (retries until the tailnet IP exists),
  enabled at boot. Data at `/root/.mkb/mkb.db`.

Once wired, Claude Code can run SurrealQL directly — "add a note about X under project Y
and tag it Z", "show me the topology two hops from the workstation" — no hand-feeding.

---

## 9. Repo layout

```
mkb/
├── README.md
├── .env.example            # SURREAL_* vars; real .env gitignored
├── .gitignore              # .env, ~/.mkb is outside repo anyway
├── schema/
│   ├── 00_namespace.surql
│   ├── 01_core.surql
│   ├── 02_topology.surql
│   └── 03_vector.surql
├── seed/
│   └── homelab.surql
├── scripts/
│   ├── start-db.sh         # surreal start ... surrealkv:~/.mkb/mkb.db
│   ├── apply-schema.sh     # imports schema/*.surql in order, then seed
│   └── embed.ts            # optional Ollama embedding pass
├── mcp/
│   └── config.json
└── docs/
    └── DESIGN.md           # this file
```

`scripts/start-db.sh` (verified against 2.3.10):

```bash
#!/usr/bin/env bash
set -euo pipefail
mkdir -p "$HOME/.mkb"
exec surreal start \
  --user "${SURREAL_USER:-root}" --pass "${SURREAL_PASS:-root}" \
  --bind 127.0.0.1:8000 \
  "surrealkv:$HOME/.mkb/mkb.db"
```

`scripts/apply-schema.sh`:

```bash
#!/usr/bin/env bash
set -euo pipefail
ENDPOINT="http://localhost:8000"
for f in schema/00_namespace.surql schema/01_core.surql schema/02_topology.surql schema/03_vector.surql; do
  surreal import --endpoint "$ENDPOINT" --username root --password root --namespace mkb --database mkb "$f"
done
surreal import --endpoint "$ENDPOINT" --username root --password root --namespace mkb --database mkb seed/homelab.surql
```

---

## 10. Handoff notes for Claude Code

Build order:

1. Scaffold the repo tree above; write `.gitignore` and `.env.example` first.
2. Author the four `schema/*.surql` files exactly as in §4.
3. Write `start-db.sh` and `apply-schema.sh`; **confirm the `surreal start` storage
   path syntax against the installed version** before committing (it has changed across 2.x).
4. Bring the server up, apply schema, load `seed/homelab.surql`, run two queries from
   §6 to prove traversal works both directions.
5. Wire `mcp/config.json`, restart Claude Code, confirm it can `SELECT` from `note`.
6. Only then, optionally, add `scripts/embed.ts` + `03_vector.surql`.

Decisions left open for you:

- SurrealKV vs RocksDB backend (default to SurrealKV unless you hit a rough edge).
- Whether topology is global or project-scoped — schema supports both via `host.project`.
- Embedding model/dimension if you change off `nomic-embed-text` (update the index dim).

Things to NOT do:

- Don't bind to `0.0.0.0`. Loopback only unless you deliberately put it on the tailnet.
- Don't treat `~/.mkb` as a backup. Export important notes to git.
- Don't over-schema early — keep `note` flexible; the value is in the links, not rigid columns.

---

## 11. Web interfaces (tailnet)

Three browser UIs hosted on `mkb`, reachable from any tailnet device:

| URL | What |
| --- | --- |
| `https://mkb.your-tailnet.ts.net/` | **Hub** — landing + live stats, custom **topology map** (Cytoscape), **data explorer** (projects/notes/concepts/hosts/services). |
| `https://mkb.your-tailnet.ts.net:8443/` | **Surrealist** — official SurrealDB GUI (query, schema, record graph). |

### Stack

```
browser ──HTTPS──► tailscale serve ──► Caddy (:8080 hub, :8081 surrealist) ─┬─ static files (/opt/mkb-web)
   (tailnet)         (TLS, 443/8443)      (static + reverse proxy)          └─ /rpc,/sql ─► surreal :8000
```

- **`tailscale serve`** terminates HTTPS (auto LE cert for the `.ts.net` name, tailnet-only)
  and proxies `:443→:8080`, `:8443→:8081`. Persisted via `--bg`; survives reboot.
- **Caddy** (systemd, pinned v2.8.4) serves the static assets and reverse-proxies the DB:
  - `/rpc` → surreal WebSocket (Surrealist authenticates itself).
  - `/sql` → surreal HTTP, with Caddy injecting a **read-only `viewer`** user's Basic auth +
    `surreal-ns/surreal-db` headers. So the custom pages carry **no credentials** and can only
    read — a tailnet user POSTing writes to `/sql` gets a no-op.
- **`viewer`** is a ROOT-level user with the `VIEWER` role (DB-level users couldn't auth over
  HTTP Basic in 2.3.10 — `DURATION FOR SESSION NONE`). Its password lives only in the on-host
  Caddyfile.
- Surrealist is served at its **own origin** (`:8443`) because its build uses absolute asset
  paths (`/assets/...`) and breaks under a subpath.
- Surrealist's web build is **gzip-static** — ~112 assets ship *only* as pre-compressed
  `.gz` (the image relies on nginx `gzip_static`). A plain static server returns 404 for the
  uncompressed names, so the no-Docker path (and any non-nginx server) must **decompress** the
  build (`gunzip` every `.gz`) and let Caddy compress on the fly. The `mkb` deploy serves the
  raw gzip-static build via Caddy without this, so its Surrealist is half-broken until
  redeployed decompressed (the hub is unaffected).

### Gotchas hit

- surreal `/sql` requires `Accept: application/json` (a concrete type); `*/*` → `415`.
- DB-level `viewer` failed HTTP Basic auth → use a ROOT-level `VIEWER` user instead.
- `VIEWER` blocks writes by returning `OK []` (no-op), not an error.

### Source

- `web/hub/` — the custom UI (`index.html`, `topology.html`, `data.html`, `db.js`, `app.css`,
  vendored `vendor/cytoscape.min.js`). Credential-free; queries `/sql`.
- `infra/` — reference `Caddyfile`, `caddy.service`, `surreal.service`, `start-mkb-surreal`.
- `scripts/deploy-web.sh` — push `web/hub` to `mkb` and reload Caddy. Surrealist is extracted
  from the `surrealdb/surrealist` Docker image (mkb has no Docker; extracted on a host that does).

---

## 12. Self-contained instance (`selfhost/`)

The same stack, standalone on one machine with its own local data — for a laptop/work
machine, independent of the tailnet host. Two paths (`selfhost/README.md`):

- **Docker Compose** (`./setup.sh`) — `surreal` (SurrealKV named volume) + `surrealist` +
  `caddy`, all loopback-bound. `setup.sh` generates `.env` (random secrets), brings it up,
  applies schema, seeds once, and creates the read-only `viewer`. Idempotent.
- **Native** (`./native/up.sh`) — **fully no-Docker**: downloads pinned surreal + caddy into
  `~/.mkb-local/bin` and the decompressed Surrealist web build (a release asset) into
  `~/.mkb-local/surrealist`, runs them on loopback. DB, hub, Surrealist (`:8443`), and MCP
  (`scripts/mkb-mcp.mjs`) all run without Docker.

Reuses the *same* `schema/`, `seed/`, and `web/hub/` as the tailnet deploy — the hub's
Surrealist link became origin-relative (`${protocol}//${host}:8443/`) so the one UI works for
both. Gotchas hit: the `surrealdb` image is distroless (uid 65532) so a `volperms` one-shot
chowns the volume; bootstrap runs via `docker compose exec` (no shell in the image).
