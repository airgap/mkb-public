#!/usr/bin/env bun
// Optional: backfill note embeddings via local Ollama (nomic-embed-text, 768-dim).
// Pulls notes where embedding IS NONE, embeds `title + body`, writes the vector back.
// Run on demand. Don't block writes on this — the core store works without it.
//
//   bun run scripts/embed.ts          (bun is installed here; node 18+ also works)
//
// Requires: schema/03_vector.surql applied, and `ollama pull nomic-embed-text`.
//
// Env (see .env.example):
//   SURREAL_ENDPOINT  http://localhost:8000   (HTTP /sql endpoint)
//   SURREALDB_NS / SURREALDB_DB / SURREAL_USER / SURREAL_PASS
//   OLLAMA_URL  http://localhost:11434
//   EMBED_MODEL nomic-embed-text

const E = process.env;
const ENDPOINT = E.SURREAL_ENDPOINT ?? "http://localhost:8000";
const NS = E.SURREALDB_NS ?? "mkb";
const DB = E.SURREALDB_DB ?? "mkb";
const USER = E.SURREAL_USER ?? "root";
const PASS = E.SURREAL_PASS ?? "root";
const OLLAMA = E.OLLAMA_URL ?? "http://localhost:11434";
const MODEL = E.EMBED_MODEL ?? "nomic-embed-text";

const auth = "Basic " + Buffer.from(`${USER}:${PASS}`).toString("base64");

async function sql(query: string): Promise<any[]> {
  const res = await fetch(`${ENDPOINT}/sql`, {
    method: "POST",
    headers: {
      "Authorization": auth,
      "Accept": "application/json",
      "surreal-ns": NS,
      "surreal-db": DB,
      "Content-Type": "text/plain",
    },
    body: query,
  });
  if (!res.ok) throw new Error(`surreal /sql ${res.status}: ${await res.text()}`);
  return await res.json();
}

async function embed(text: string): Promise<number[]> {
  const res = await fetch(`${OLLAMA}/api/embeddings`, {
    method: "POST",
    headers: { "Content-Type": "application/json" },
    body: JSON.stringify({ model: MODEL, prompt: text }),
  });
  if (!res.ok) throw new Error(`ollama ${res.status}: ${await res.text()}`);
  const json = await res.json();
  return json.embedding;
}

const out = await sql("SELECT id, title, body FROM note WHERE embedding IS NONE;");
const notes = out.at(-1)?.result ?? [];
console.log(`${notes.length} note(s) need embedding`);

for (const n of notes) {
  const vec = await embed(`${n.title}\n\n${n.body}`);
  // record id comes back as a string like "note:abc"; splice it into the UPDATE.
  await sql(`UPDATE ${n.id} SET embedding = ${JSON.stringify(vec)};`);
  console.log(`  embedded ${n.id} (${vec.length} dims)`);
}

console.log("done.");
