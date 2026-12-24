// Checks catalog/models.json against live services. Exit 1 when a listed model is gone.
// Needs no secrets: uses public model lists plus one tiny request to each free source.
import { readFile } from "node:fs/promises";

const HOSTS = {
  kilo: "https://ai-gateway.kilo.ai/api/v1",
};
const catalog = JSON.parse(await readFile(new URL("../catalog/models.json", import.meta.url), "utf8"));
const problems = [];
const notes = [];

async function get(url, init = {}) {
  return fetch(url, { ...init, signal: AbortSignal.timeout(15000) });
}
async function modelIds(base) {
  const res = await get(`${base}/models`);
  if (!res.ok) throw new Error(`HTTP ${res.status}`);
  return new Set(((await res.json()).data ?? []).map((m) => m.id));
}

function checkShape() {
  if (catalog.schema !== 1) problems.push(`schema is ${catalog.schema}, apps only read 1`);
  if (!catalog.auto?.length) problems.push("auto list is empty");
  for (const a of catalog.auto ?? []) if (!HOSTS[a.source]) problems.push(`auto: unknown source ${a.source}`);
  for (const [id, p] of Object.entries(catalog.providers)) {
    if (!p.suggested.includes(p.default)) problems.push(`${id}: default ${p.default} is not in suggested`);
    for (const m of p.suggested) if (p.retired.includes(m)) problems.push(`${id}: ${m} is both suggested and retired`);
  }
}

async function checkList(label, base, wanted) {
  try {
    const live = await modelIds(base);
    for (const id of wanted) if (!live.has(id)) problems.push(`${label}: ${id} is not in the live list`);
  } catch (e) {
    notes.push(`${label}: list not reachable (${e.message}), not checked`);
  }
}

async function checkAnswer({ source, model, reasoningEffort }) {
  try {
    const res = await get(`${HOSTS[source]}/chat/completions`, {
      method: "POST",
      headers: { "Content-Type": "application/json" },
      body: JSON.stringify({
        model,
        max_tokens: 200,
        messages: [{ role: "user", content: "Reply with OK." }],
        ...(reasoningEffort ? { reasoning_effort: reasoningEffort } : {}),
      }),
    });
    if (res.ok) return;
    const line = `${source}: ${model} answered HTTP ${res.status}`;
    // Rate limits and outages are temporary; a 400/401/403/404 means the entry itself is broken.
    ([400, 401, 403, 404].includes(res.status) ? problems : notes).push(line);
  } catch (e) {
    notes.push(`${source}: ${model} not reachable (${e.message})`);
  }
}

checkShape();
if (!process.argv.includes("--offline")) {
  await Promise.all([
    checkList("kilo", HOSTS.kilo, catalog.auto.map((a) => a.model)),
    checkList("openrouter", "https://openrouter.ai/api/v1", catalog.providers.openrouter.suggested),
    ...catalog.auto.map(checkAnswer),
  ]);
}
for (const n of notes) console.log(`note: ${n}`);
for (const p of problems) console.log(`PROBLEM: ${p}`);
if (!problems.length) console.log("catalogue OK");
process.exitCode = problems.length ? 1 : 0;
