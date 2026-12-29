#!/usr/bin/env node
/**
 * V5 AI connectivity probe (read-only, no model completions, no billing).
 *
 * Tests the configured OpenAI-compatible aggregator's /models endpoint with
 * credentials loaded at runtime from an external config, proves auth and
 * reports which benchmarked models are currently advertised. Never prints or
 * writes the key/session. Direct OpenAI/Anthropic/Gemini/Qwen/DeepSeek/GLM
 * keys and a local Ollama server were not available in this environment; the
 * report records that honestly.
 *
 * Usage: node scripts/ocr-lab/v5_ai_connectivity_probe.mjs
 * Config: AZIN_OPENCODE_CONFIG (default D:/myproject/_helpers/opencode-config.json)
 */
import fs from 'node:fs';
import path from 'node:path';
import { fileURLToPath } from 'node:url';

const ROOT = path.resolve(path.dirname(fileURLToPath(import.meta.url)), '..', '..');
const configPath =
  process.env.AZIN_OPENCODE_CONFIG || 'D:/myproject/_helpers/opencode-config.json';
const outDir = path.join(ROOT, 'docs', 'ocr', 'evidence', 'v5-connectivity');
fs.mkdirSync(outDir, { recursive: true });

const config = JSON.parse(fs.readFileSync(configPath, 'utf8'));
const base = String(config.pspf_ai_base || '').replace(/\/+$/, '');
const key = String(config.pspf_ai_key || '');
const session = String(config.pspf_ai_session || '');
if (!base || !key) {
  console.error('External config is missing base/key; set AZIN_OPENCODE_CONFIG.');
  process.exit(2);
}
const preferred = {
  primary: 'deepseek-v4.1-flash',
  fallbacks: ['glm-5.4', 'gemini-4-argon'],
  verifier: 'gemini-4-argon',
  optional: [
    'glm-5.3-flash',
    'kimi-k3.2-flash',
    'qwen3.8-max',
    'minimax-m3',
  ],
};

const headers = {
  Authorization: `Bearer ${key}`,
  Accept: 'application/json',
  'User-Agent': 'azin-proforma/4.1-connectivity-probe',
};
if (session) headers['x-opencode-session'] = session;

const started = performance.now();
let status = 0;
let errorCode = null;
let ids = [];
let modelMeta = {};
try {
  const res = await fetch(`${base}/models`, {
    headers,
    signal: AbortSignal.timeout(30000),
  });
  status = res.status;
  const text = await res.text();
  if (res.ok) {
    const json = JSON.parse(text);
    const list = Array.isArray(json.data) ? json.data : [];
    ids = list.map((m) => String(m.id || '')).filter(Boolean).sort();
    for (const m of list) {
      modelMeta[String(m.id)] = {
        input_modalities: m.architecture?.input_modalities || m.input_modalities || null,
        provider: m.owned_by || m.provider || null,
      };
    }
  } else {
    errorCode = `http_${res.status}`;
  }
} catch (error) {
  errorCode = error?.name === 'TimeoutError' ? 'timeout' : 'network';
}
const latencyMs = Math.round(performance.now() - started);

const roleModels = [
  ['primary', preferred.primary],
  ...preferred.fallbacks.map((id) => [id, id]),
  ['verifier', preferred.verifier],
  ...preferred.optional.map((id) => [id, id]),
];
const present = Object.fromEntries(
  roleModels.map(([role, modelId]) => [role, ids.includes(modelId)]),
);
const result = {
  schema: 'azin-ai-connectivity-probe/1',
  generated_at: new Date().toISOString(),
  provider: {
    kind: 'openai_compatible',
    host: (() => {
      try {
        return new URL(base).host;
      } catch {
        return 'invalid';
      }
    })(),
    auth: status === 200 ? 'accepted' : status === 401 || status === 403 ? 'rejected' : 'unknown',
    endpoint: '/models',
    key_written: false,
  },
  http_status: status,
  error_code: errorCode,
  latency_ms: latencyMs,
  models_count: ids.length,
  models: ids,
  preferred: {
    ...preferred,
    present,
  },
  selected_model_metadata: Object.fromEntries(
    ['deepseek-v4.1-flash', 'gemini-4-argon', 'glm-5.4', 'glm-5.3-flash', 'kimi-k3.2-flash', 'qwen3.8-max', 'minimax-m3']
      .filter((id) => modelMeta[id])
      .map((id) => [id, modelMeta[id]]),
  ),
  direct_providers: {
    note: 'No direct provider keys were available in this environment. The aggregator was tested; direct OpenAI/Anthropic/Gemini/Qwen/DeepSeek/GLM and a local Ollama server remain unverified and are documented as experimental/unavailable.',
    openai: 'not tested (no direct key)',
    anthropic: 'not tested (no direct key; native Messages API adapter not implemented)',
    gemini_direct: 'not tested (no direct key; OpenAI-compatible endpoint supported by configurable base URL)',
    qwen_direct: 'not tested (no direct key; OpenAI-compatible base URL supported if account offers it)',
    deepseek_direct: 'not tested (no direct key)',
    glm_direct: 'not tested (no direct key)',
    ollama: 'not tested (no local Ollama server running)',
  },
};

const file = path.join(outDir, 'models-discovery.json');
fs.writeFileSync(file, `${JSON.stringify(result, null, 2)}\n`);
// Also keep a timestamped copy so reruns are auditable.
const stamped = path.join(outDir, `models-discovery-${new Date().toISOString().replace(/[:.]/g, '-')}.json`);
fs.writeFileSync(stamped, `${JSON.stringify(result, null, 2)}\n`);
console.log(
  JSON.stringify(
    {
      http_status: status,
      auth: result.provider.auth,
      latency_ms: latencyMs,
      models_count: ids.length,
      preferred_present: present,
      evidence: path.relative(ROOT, file),
    },
    null,
    2,
  ),
);
process.exitCode = status === 200 ? 0 : 1;
