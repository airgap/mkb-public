#!/usr/bin/env node
// Docker-free MCP server for MKB. A zero-dependency stdio MCP server (Node 18+ or Bun)
// that exposes a `query` tool running SurrealQL against SurrealDB's HTTP /sql endpoint.
// Use this instead of the `surrealmcp` Docker image where Docker isn't available.
//
// Configure via env (same names the surrealmcp config uses):
//   SURREALDB_URL    ws://localhost:8000/rpc   (HTTP endpoint is derived from it)
//   SURREAL_ENDPOINT http://localhost:8000     (or set this directly)
//   SURREALDB_NS / SURREALDB_DB / SURREALDB_USER / SURREALDB_PASS
//
// Wire into Claude Code (.mcp.json):
//   { "mcpServers": { "mkb": { "command": "node", "args": ["scripts/mkb-mcp.mjs"],
//       "env": { "SURREALDB_URL": "ws://localhost:8000/rpc", "SURREALDB_NS": "mkb",
//                "SURREALDB_DB": "mkb", "SURREALDB_USER": "root", "SURREALDB_PASS": "..." } } } }

import { createInterface } from "node:readline";

const E = process.env;
let endpoint = E.SURREAL_ENDPOINT;
if (!endpoint && E.SURREALDB_URL) endpoint = E.SURREALDB_URL.replace(/^ws/, "http").replace(/\/rpc\/?$/, "");
endpoint = endpoint || "http://localhost:8000";
const NS = E.SURREALDB_NS || "mkb";
const DB = E.SURREALDB_DB || "mkb";
const USER = E.SURREALDB_USER || "root";
const PASS = E.SURREALDB_PASS || "root";
const auth = "Basic " + Buffer.from(`${USER}:${PASS}`).toString("base64");

async function runSQL(query) {
  const res = await fetch(`${endpoint}/sql`, {
    method: "POST",
    headers: {
      Authorization: auth,
      Accept: "application/json",
      "Content-Type": "text/plain",
      "surreal-ns": NS,
      "surreal-db": DB,
    },
    body: query,
  });
  const text = await res.text();
  if (!res.ok) throw new Error(`SurrealDB ${res.status}: ${text}`);
  return text;
}

function send(msg) { process.stdout.write(JSON.stringify(msg) + "\n"); }
function reply(id, result) { send({ jsonrpc: "2.0", id, result }); }
function fail(id, code, message) { send({ jsonrpc: "2.0", id, error: { code, message } }); }

const TOOLS = [{
  name: "query",
  description:
    "Run a SurrealQL query against the MKB database and return the JSON result. " +
    "SurrealQL is NOT ANSI SQL — use graph traversal (->edge->table), record links, " +
    "and SurrealQL syntax. Schema: project, note, concept, host, service + edges " +
    "connects_to/runs/depends_on/references/relates_to.",
  inputSchema: {
    type: "object",
    properties: { query: { type: "string", description: "SurrealQL to execute" } },
    required: ["query"],
  },
}];

async function handle(msg) {
  const { id, method, params } = msg;
  if (method === "initialize") {
    reply(id, {
      protocolVersion: params?.protocolVersion || "2024-11-05",
      capabilities: { tools: {} },
      serverInfo: { name: "mkb-mcp", version: "0.1.0" },
    });
  } else if (typeof method === "string" && method.startsWith("notifications/")) {
    // notifications get no response
  } else if (method === "tools/list") {
    reply(id, { tools: TOOLS });
  } else if (method === "tools/call") {
    if (params?.name !== "query") return fail(id, -32602, `unknown tool: ${params?.name}`);
    try {
      const text = await runSQL(params.arguments?.query ?? "");
      reply(id, { content: [{ type: "text", text }], isError: false });
    } catch (e) {
      reply(id, { content: [{ type: "text", text: String(e?.message || e) }], isError: true });
    }
  } else if (id != null) {
    fail(id, -32601, `method not found: ${method}`);
  }
}

const rl = createInterface({ input: process.stdin });
rl.on("line", (line) => {
  line = line.trim();
  if (!line) return;
  let msg;
  try { msg = JSON.parse(line); } catch { return; }
  handle(msg).catch((e) => { if (msg?.id != null) fail(msg.id, -32603, String(e?.message || e)); });
});
