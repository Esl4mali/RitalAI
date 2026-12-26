// Checks catalog/models.json offline integrity and (unless --offline) against live services.
// Exit 1 when validation fails or a listed model is broken.
import { readFile } from "node:fs/promises";

const HOSTS = {
  kilo: "https://ai-gateway.kilo.ai/api/v1",
};
const REQUIRED_PROVIDERS = [
  "gemini",
  "openai",
  "anthropic",
  "openrouter",
  "deepseek",
  "xai",
  "groq",
  "mistral",
];
const MODEL_ID_RE = /^[A-Za-z0-9~][A-Za-z0-9._:/~@-]{0,159}$/;
const REASONING_EFFORTS = new Set(["none", "minimal", "low", "medium", "high"]);

const catalogURL = new URL("../catalog/models.json", import.meta.url);
const embeddedURL = new URL("../Sources/RitalAICore/Models/ModelCatalogEmbedded.swift", import.meta.url);
const catalogRaw = await readFile(catalogURL, "utf8");
const embeddedRaw = await readFile(embeddedURL, "utf8");
const catalog = JSON.parse(catalogRaw);

const problems = [];
const notes = [];

function isValidModelId(id) {
  return typeof id === "string" && MODEL_ID_RE.test(id) && !id.includes("..");
}

function checkEmbeddedSync() {
  const match = embeddedRaw.match(/static let embeddedJSON = #"""\r?\n([\s\S]*?)\r?\n"""#/);
  if (!match) {
    problems.push("ModelCatalogEmbedded.swift: missing embeddedJSON literal");
    return;
  }
  const embeddedBody = match[1];
  let embeddedJson;
  try {
    embeddedJson = JSON.parse(embeddedBody);
  } catch (e) {
    problems.push(`ModelCatalogEmbedded.swift: invalid JSON (${e.message})`);
    return;
  }
  if (JSON.stringify(embeddedJson) !== JSON.stringify(catalog)) {
    problems.push("ModelCatalogEmbedded.swift: JSON differs from catalog/models.json");
  }
  if (embeddedBody.trim() !== catalogRaw.trim()) {
    problems.push("ModelCatalogEmbedded.swift: not byte-synced with catalog/models.json");
  }
}

function checkShape() {
  if (catalog.schema !== 1) problems.push(`schema is ${catalog.schema}, apps only read 1`);
  if (typeof catalog.updated !== "string" || !/^\d{4}-\d{2}-\d{2}$/.test(catalog.updated)) {
    problems.push(`updated date '${catalog.updated}' must be YYYY-MM-DD`);
  }
  if (!Array.isArray(catalog.auto) || !catalog.auto.length) {
    problems.push("auto list is empty");
  }
  for (const a of catalog.auto ?? []) {
    if (!HOSTS[a.source]) problems.push(`auto: unknown source ${a.source}`);
    if (!isValidModelId(a.model)) problems.push(`auto: invalid model id '${a.model}'`);
    if (a.reasoningEffort !== undefined && !REASONING_EFFORTS.has(a.reasoningEffort)) {
      problems.push(`auto: invalid reasoningEffort '${a.reasoningEffort}' for ${a.model}`);
    }
  }

  const providers = catalog.providers ?? {};
  for (const req of REQUIRED_PROVIDERS) {
    if (!providers[req] || typeof providers[req] !== "object") {
      problems.push(`providers: missing required provider '${req}'`);
    }
  }

  for (const [id, p] of Object.entries(providers)) {
    if (!isValidModelId(p.default)) problems.push(`${id}: invalid default model id '${p.default}'`);
    if (!Array.isArray(p.suggested)) {
      problems.push(`${id}: suggested must be an array`);
      continue;
    }
    if (!Array.isArray(p.retired)) {
      problems.push(`${id}: retired must be an array`);
      continue;
    }
    if (!p.suggested.includes(p.default)) problems.push(`${id}: default ${p.default} is not in suggested`);
    const retiredLower = new Set(p.retired.map((r) => String(r).toLowerCase()));
    for (const m of p.suggested) {
      if (!isValidModelId(m)) problems.push(`${id}: invalid suggested model id '${m}'`);
      if (retiredLower.has(String(m).toLowerCase())) problems.push(`${id}: ${m} is both suggested and retired`);
    }
    for (const m of p.retired) {
      if (!isValidModelId(m)) problems.push(`${id}: invalid retired model id '${m}'`);
    }
  }
}

async function get(url, init = {}) {
  return fetch(url, { ...init, signal: AbortSignal.timeout(15000) });
}

async function modelIds(base) {
  const res = await get(`${base}/models`);
  if (!res.ok) throw new Error(`HTTP ${res.status}`);
  return new Set(((await res.json()).data ?? []).map((m) => m.id));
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
    if (!res.ok) {
      const line = `${source}: ${model} answered HTTP ${res.status}`;
      // Rate limits and outages are temporary; a 400/401/403/404 means the entry itself is broken.
      ([400, 401, 403, 404].includes(res.status) ? problems : notes).push(line);
      return;
    }
    const rawBody = await res.text();
    let parsed;
    try {
      parsed = JSON.parse(rawBody);
    } catch (e) {
      problems.push(`${source}: ${model} returned HTTP ${res.status} with invalid JSON (${e.message})`);
      return;
    }
    const msg = parsed?.choices?.[0]?.message;
    const text = [msg?.content, msg?.reasoning, msg?.reasoning_content]
      .filter((v) => typeof v === "string")
      .join("")
      .trim();
    if (!text) {
      problems.push(`${source}: ${model} returned HTTP ${res.status} with empty content/reasoning`);
    }
  } catch (e) {
    notes.push(`${source}: ${model} not reachable (${e.message})`);
  }
}

async function probeOptionalProviders() {
  const probes = [
    {
      provider: "gemini",
      env: "GEMINI_API_KEY",
      run: async (key) => {
        const model = catalog.providers.gemini.default;
        const url = `https://generativelanguage.googleapis.com/v1beta/models/${encodeURIComponent(model)}:generateContent?key=${encodeURIComponent(key)}`;
        const res = await get(url, {
          method: "POST",
          headers: { "Content-Type": "application/json" },
          body: JSON.stringify({ contents: [{ parts: [{ text: "Reply with OK." }] }] }),
        });
        if (!res.ok) throw new Error(`HTTP ${res.status}`);
        const data = await res.json();
        const text = (data?.candidates?.[0]?.content?.parts ?? []).map((p) => p.text ?? "").join("").trim();
        if (!text) throw new Error("empty response text");
      },
    },
    {
      provider: "openai",
      env: "OPENAI_API_KEY",
      url: "https://api.openai.com/v1/chat/completions",
    },
    {
      provider: "anthropic",
      env: "ANTHROPIC_API_KEY",
      run: async (key) => {
        const model = catalog.providers.anthropic.default;
        const res = await get("https://api.anthropic.com/v1/messages", {
          method: "POST",
          headers: {
            "Content-Type": "application/json",
            "x-api-key": key,
            "anthropic-version": "2023-06-01",
          },
          body: JSON.stringify({
            model,
            max_tokens: 32,
            messages: [{ role: "user", content: "Reply with OK." }],
          }),
        });
        if (!res.ok) throw new Error(`HTTP ${res.status}`);
        const data = await res.json();
        const text = (data?.content ?? []).map((c) => c.text ?? "").join("").trim();
        if (!text) throw new Error("empty response text");
      },
    },
    {
      provider: "openrouter",
      env: "OPENROUTER_API_KEY",
      url: "https://openrouter.ai/api/v1/chat/completions",
    },
    {
      provider: "deepseek",
      env: "DEEPSEEK_API_KEY",
      url: "https://api.deepseek.com/chat/completions",
    },
    {
      provider: "xai",
      env: "XAI_API_KEY",
      url: "https://api.x.ai/v1/chat/completions",
    },
    {
      provider: "groq",
      env: "GROQ_API_KEY",
      url: "https://api.groq.com/openai/v1/chat/completions",
    },
    {
      provider: "mistral",
      env: "MISTRAL_API_KEY",
      url: "https://api.mistral.ai/v1/chat/completions",
    },
  ];

  await Promise.all(
    probes.map(async (p) => {
      const key = process.env[p.env]?.trim();
      if (!key) return;
      try {
        if (p.run) {
          await p.run(key);
        } else {
          const model = catalog.providers[p.provider].default;
          const res = await get(p.url, {
            method: "POST",
            headers: {
              "Content-Type": "application/json",
              Authorization: `Bearer ${key}`,
            },
            body: JSON.stringify({
              model,
              max_tokens: 32,
              messages: [{ role: "user", content: "Reply with OK." }],
            }),
          });
          if (!res.ok) throw new Error(`HTTP ${res.status}`);
          const data = await res.json();
          const msg = data?.choices?.[0]?.message;
          const text = [msg?.content, msg?.reasoning, msg?.reasoning_content]
            .filter((v) => typeof v === "string")
            .join("")
            .trim();
          if (!text) throw new Error("empty response text");
        }
        notes.push(`${p.provider}: default model probe OK (${p.env})`);
      } catch (e) {
        problems.push(`${p.provider}: default model probe failed (${e.message})`);
      }
    }),
  );
}

checkEmbeddedSync();
checkShape();
if (!process.argv.includes("--offline")) {
  await Promise.all([
    checkList("kilo", HOSTS.kilo, catalog.auto.map((a) => a.model)),
    checkList("openrouter", "https://openrouter.ai/api/v1", catalog.providers.openrouter.suggested),
    ...catalog.auto.map(checkAnswer),
    probeOptionalProviders(),
  ]);
}
for (const n of notes) console.log(`note: ${n}`);
for (const p of problems) console.log(`PROBLEM: ${p}`);
if (!problems.length) console.log("catalogue OK");
process.exitCode = problems.length ? 1 : 0;
