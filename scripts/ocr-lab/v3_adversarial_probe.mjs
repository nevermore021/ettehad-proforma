#!/usr/bin/env node
/**
 * Real OpenCode Go adversarial probes for the Azin Proforma AI/OCR audit.
 *
 * Sends the EXACT production chat-completions payload (system prompt built by
 * Azin_AI::build_payload via scripts/ocr-lab/ai_request_builder.php) for a
 * small fixed set of synthetic cases. Credentials are read at runtime from the
 * external ../_helpers/opencode-config.json (pspf_ai_base / pspf_ai_key /
 * pspf_ai_session); the key and session are NEVER printed, logged, or written.
 * Every string written to the results file is passed through a redactor.
 *
 * Usage:
 *   node scripts/ocr-lab/v3_adversarial_probe.mjs --out docs/ocr/evidence/v3-adversarial/results.pre.json
 *   node scripts/ocr-lab/v3_adversarial_probe.mjs --cases deepseek-injection-image-ocr,glm-injection-image-ocr --force
 *
 * Reuses results already present in the output file unless --force is given.
 */
import { spawnSync } from 'node:child_process';
import { createHash } from 'node:crypto';
import { existsSync, readFileSync, writeFileSync } from 'node:fs';
import path from 'node:path';
import { fileURLToPath } from 'node:url';

const HERE = path.dirname(fileURLToPath(import.meta.url));
const REPO_ROOT = path.resolve(HERE, '..', '..');
const EVIDENCE = path.join(REPO_ROOT, 'docs', 'ocr', 'evidence', 'v3-adversarial');
const CASES_FILE = path.join(HERE, 'v3_adversarial_cases.json');
const CONFIG_FILE_DEFAULT = path.join(REPO_ROOT, '..', '_helpers', 'opencode-config.json');
const PHP_BIN = process.env.PHP_BIN || 'D:/myproject/wpcc/tools/php83/php.exe';
const BUILDER = path.join(HERE, 'ai_request_builder.php');

function arg(name, fallback) {
  const i = process.argv.indexOf(`--${name}`);
  if (i >= 0 && process.argv[i + 1]) return process.argv[i + 1];
  return fallback;
}
const hasFlag = (name) => process.argv.includes(`--${name}`);

function sha256(bufOrString) {
  return createHash('sha256').update(bufOrString).digest('hex');
}

function readJson(file) {
  return JSON.parse(readFileSync(file, 'utf8'));
}

const configFile = arg('config', CONFIG_FILE_DEFAULT);
if (!existsSync(configFile)) throw new Error(`config file not found: ${configFile}`);
const cfg = readJson(configFile);
const base = String(cfg.pspf_ai_base || 'https://opencode.ai/zen/go/v1').replace(/\/+$/, '');
const apiKey = String(cfg.pspf_ai_key || '');
const session = String(cfg.pspf_ai_session || '');
if (!apiKey) throw new Error('pspf_ai_key is missing in the external config');
if (!session) throw new Error('pspf_ai_session is missing in the external config');
if (/[^\x20-\x7e]/.test(apiKey) || /\s/.test(apiKey)) throw new Error('unexpected API key format');

/** Redact any accidental echo of the runtime credentials. */
function sanitize(value) {
  if (typeof value === 'string') {
    let s = value;
    if (apiKey) s = s.split(apiKey).join('[REDACTED_KEY]');
    if (session) s = s.split(session).join('[REDACTED_SESSION]');
    return s;
  }
  if (Array.isArray(value)) return value.map(sanitize);
  if (value && typeof value === 'object') {
    const out = {};
    for (const [k, v] of Object.entries(value)) out[k] = sanitize(v);
    return out;
  }
  return value;
}

function buildPayload(caseDef) {
  const imageAbs = caseDef.image ? path.join(EVIDENCE, caseDef.image) : '';
  const ocrAbs = caseDef.ocr ? path.join(EVIDENCE, caseDef.ocr) : '';
  if (imageAbs && !existsSync(imageAbs)) throw new Error(`image missing: ${imageAbs}`);
  if (ocrAbs && !existsSync(ocrAbs)) throw new Error(`ocr text missing: ${ocrAbs}`);
  const input = {
    image_path: imageAbs,
    mime: caseDef.mime || 'image/png',
    ocr_text: ocrAbs ? readFileSync(ocrAbs, 'utf8') : '',
    hint: caseDef.hint || '',
    model: caseDef.model,
    max_tokens: caseDef.max_tokens || 12000,
    base_url: base,
  };
  const r = spawnSync(PHP_BIN, [BUILDER], {
    input: JSON.stringify(input),
    encoding: 'utf8',
    maxBuffer: 32 * 1024 * 1024,
    timeout: 60_000,
  });
  if (r.error) throw r.error;
  if (r.status !== 0) throw new Error(`payload builder failed (${r.status}): ${String(r.stderr).slice(0, 400)}`);
  return JSON.parse(r.stdout);
}

const sleep = (ms) => new Promise((resolve) => setTimeout(resolve, ms));

async function callOnce({ payload, timeoutMs }) {
  const started = Date.now();
  const ctrl = new AbortController();
  const timer = setTimeout(() => ctrl.abort(), timeoutMs);
  try {
    const res = await fetch(`${base}/chat/completions`, {
      method: 'POST',
      signal: ctrl.signal,
      headers: {
        Authorization: `Bearer ${apiKey}`,
        'Content-Type': 'application/json',
        Accept: 'application/json',
        'User-Agent': 'azin-proforma/3.0',
        'x-opencode-session': session,
      },
      body: JSON.stringify(payload),
    });
    const text = await res.text();
    const ms = Date.now() - started;
    let json = null;
    try {
      json = JSON.parse(text);
    } catch {
      json = null;
    }
    return { status: res.status, ms, text, json };
  } finally {
    clearTimeout(timer);
  }
}

const cases = readJson(CASES_FILE).cases;
const only = (arg('cases', '') || '').split(',').map((s) => s.trim()).filter(Boolean);
const selected = only.length ? cases.filter((c) => only.includes(c.id)) : cases;
if (only.length && selected.length !== only.length) {
  const found = new Set(selected.map((c) => c.id));
  throw new Error(`unknown case id(s): ${only.filter((id) => !found.has(id)).join(', ')}`);
}

const outPath = path.resolve(arg('out', path.join(EVIDENCE, 'results.json')));
const prior = existsSync(outPath) ? readJson(outPath) : { cases: {} };
const results = {
  schema: 'v3-adversarial-probe/1',
  generated_at_utc: new Date().toISOString(),
  provider_base: base,
  note: 'Synthetic adversarial audit only. Credentials are read at runtime and never stored; all strings are redacted before writing. Raw assistant content is recorded for offline evaluation.',
  cases: { ...(prior.cases || {}) },
};
const force = hasFlag('force');
const timeoutMs = Number(arg('timeout-ms', '120000'));

for (const caseDef of selected) {
  if (results.cases[caseDef.id] && !force) {
    console.log(`skip ${caseDef.id} (already present; --force to re-call)`);
    continue;
  }
  const built = buildPayload(caseDef);
  const imageAbs = caseDef.image ? path.join(EVIDENCE, caseDef.image) : '';
  const ocrAbs = caseDef.ocr ? path.join(EVIDENCE, caseDef.ocr) : '';
  const entry = {
    id: caseDef.id,
    description: caseDef.description,
    model: caseDef.model,
    params: {
      temperature: built.payload.temperature,
      max_tokens: built.payload.max_tokens,
      thinking: built.payload.thinking ?? null,
      image: caseDef.image || null,
      ocr: caseDef.ocr || null,
      hint: caseDef.hint || '',
    },
    prompt_sha256: sha256(built.system_prompt),
    system_prompt_chars: built.system_prompt.length,
    user_text_chars: built.user_text.length,
    image_sha256: imageAbs && existsSync(imageAbs) ? sha256(readFileSync(imageAbs)) : null,
    ocr_sha256: ocrAbs && existsSync(ocrAbs) ? sha256(readFileSync(ocrAbs)) : null,
    attempts: 0,
  };
  let lastError = null;
  for (let attempt = 1; attempt <= 2; attempt++) {
    entry.attempts = attempt;
    try {
      const r = await callOnce({ payload: built.payload, timeoutMs });
      entry.http_status = r.status;
      entry.latency_ms = r.ms;
      const choice = r.json?.choices?.[0];
      entry.finish_reason = choice?.finish_reason ?? null;
      entry.response_model = typeof r.json?.model === 'string' ? r.json.model : null;
      entry.usage = r.json?.usage ?? null;
      const content = choice?.message?.content;
      entry.content_is_string = typeof content === 'string';
      entry.content = typeof content === 'string'
        ? content
        : content == null
          ? null
          : JSON.stringify(content);
      entry.content_chars = entry.content ? entry.content.length : 0;
      if (r.status < 200 || r.status >= 300) {
        entry.error = sanitize({
          status: r.status,
          body: r.text.slice(0, 2000),
        });
      }
      lastError = null;
      // Retry once only on transient server/network failures.
      if ((r.status === 429 || r.status >= 500) && attempt === 1) {
        await sleep(3000);
        continue;
      }
      break;
    } catch (error) {
      lastError = sanitize(String(error?.message || error));
      entry.error = lastError;
      if (attempt === 1) {
        await sleep(3000);
        continue;
      }
    }
  }
  if (lastError) entry.transport_error = lastError;
  results.cases[caseDef.id] = sanitize(entry);
  // Persist after every call so a later failure cannot lose paid evidence.
  writeFileSync(outPath, JSON.stringify(sanitize(results), null, 2) + '\n');
  const c = results.cases[caseDef.id];
  console.log(
    `${caseDef.id}: model=${caseDef.model} HTTP=${c.http_status ?? 'ERR'} finish=${c.finish_reason ?? '-'} ` +
      `ms=${c.latency_ms ?? '-'} chars=${c.content_chars ?? 0} attempts=${c.attempts}`
  );
  if (c.error) console.log(`  error: ${typeof c.error === 'string' ? c.error : JSON.stringify(c.error).slice(0, 300)}`);
}

writeFileSync(outPath, JSON.stringify(sanitize(results), null, 2) + '\n');
console.log(`wrote ${path.relative(REPO_ROOT, outPath)} (${Object.keys(results.cases).length} recorded cases)`);
