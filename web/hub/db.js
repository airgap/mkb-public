// Shared DB layer for the MKB hub.
// Queries POST to /sql on the same origin; Caddy injects read-only `viewer`
// credentials + the mkb/mkb namespace headers, so NO secrets live here.

export async function sql(query) {
  const res = await fetch("/sql", {
    method: "POST",
    headers: { Accept: "application/json", "Content-Type": "text/plain" },
    body: query,
  });
  if (!res.ok) throw new Error(`/sql ${res.status}: ${await res.text()}`);
  return res.json(); // [{ result, status, time }, ...]
}

// Run a query, return the result array of the LAST statement (throws on ERR).
export async function q(query) {
  const out = await sql(query);
  const last = out[out.length - 1];
  if (!last || last.status !== "OK") throw new Error(last?.result ?? "query failed");
  return last.result;
}

// Run several statements, return their results in order.
export async function qAll(query) {
  const out = await sql(query);
  return out.map((s) => (s.status === "OK" ? s.result : []));
}

// Surrealist runs on its own origin at :8443 (same scheme/host as the hub).
// Override with window.MKB_SURREALIST_URL if a deployment differs.
export const SURREALIST_URL =
  (typeof window !== "undefined" && window.MKB_SURREALIST_URL) ||
  `${location.protocol}//${location.hostname}:8443/`;

export function el(tag, attrs = {}, ...kids) {
  const n = document.createElement(tag);
  for (const [k, v] of Object.entries(attrs)) {
    if (k === "class") n.className = v;
    else if (k === "html") n.innerHTML = v;
    else if (k.startsWith("on") && typeof v === "function") n.addEventListener(k.slice(2), v);
    else if (v != null) n.setAttribute(k, v);
  }
  for (const kid of kids.flat()) n.append(kid?.nodeType ? kid : document.createTextNode(kid ?? ""));
  return n;
}

// Sticky top nav, shared across pages. `active` = page key.
export function renderNav(active) {
  const links = [
    ["", "Home", "index.html"],
    ["topology", "Topology", "topology.html"],
    ["data", "Data", "data.html"],
    ["surrealist", "Surrealist ↗", SURREALIST_URL],
  ];
  const nav = el("nav", { class: "nav" },
    el("div", { class: "brand" },
      el("span", { class: "logo", html: "<b>M</b>KB" }),
      el("span", { class: "tag" }, "mkb knowledge base")),
    el("div", { class: "links" },
      ...links.map(([key, label, href]) =>
        el("a", { href, class: key === active ? "active" : "", ...(key === "surrealist" ? { target: "_blank" } : {}) }, label))),
    el("span", { class: "dot", id: "livedot", title: "DB connection" }));
  document.body.prepend(nav);
  // liveness ping
  q("RETURN 1").then(() => document.getElementById("livedot").classList.add("live")).catch(() => {});
}
