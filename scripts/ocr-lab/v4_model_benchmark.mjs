#!/usr/bin/env node
/**
 * V4 vision-model benchmark — OpenCode Go (synthetic invoice + price list).
 *
 *   node scripts/ocr-lab/v4_model_benchmark.mjs \
 *     --models gpt-6-luna,claude-haiku-5-5,gemini-4-argon,kimi-k3.2-flash,qwen3.8-max,minimax-m3,grok-4.7 \
 *     --images synthetic-invoice --raw-dir D:\myproject\_work\v4-vision-raw
 *
 *   node scripts/ocr-lab/v4_model_benchmark.mjs \
 *     --models <top-3-new-models> --images price-list-codes \
 *     --raw-dir D:\myproject\_work\v4-vision-raw
 *
 *   node scripts/ocr-lab/v4_model_benchmark.mjs --from-results \
 *     docs/ocr/evidence/v4-benchmark/results.json
 *
 * What it does
 * ------------
 * - Uses the same two synthetic images and deterministic v3 scoring as the V3
 *   benchmark (scripts/ocr-lab/v3_vision_scoring.mjs, unmodified).
 * - Reuses the three V3 baseline models' saved results (deepseek-v4.1-flash,
 *   glm-5.4, glm-5.3-flash) from docs/ocr/evidence/v3-benchmark/results.json
 *   instead of re-calling them, rescoring their raw JSON with the current GT
 *   and asserting the stored score matches.
 * - Runs the remaining vision-capable models live on the SAME synthetic-invoice
 *   image, then (optionally) on price-list-codes, merging into one results.json.
 * - The prompt is byte-identical to the V3 prompt (checked against the saved V3
 *   run). Prompt, image, max_tokens and the model's supported temperature match
 *   the V3 baseline; the provider-specific `thinking: {type:disabled}` flag is
 *   sent only to GLM/DeepSeek families (where V3 proved it works). /models
 *   metadata for Claude / Gemini / Kimi K3.2 declares temperature unsupported,
 *   so it is omitted for those models. Exact per-attempt params are recorded.
 *
 * Secrets: key/session are read at runtime from OPENCODE_GO_KEY /
 * OPENCODE_GO_SESSION or the external ../_helpers/opencode-config.json. They
 * are never logged, written or stored; evidence is asserted clean before write.
 * Raw provider response bodies go to an external --raw-dir (default
 * <repo>/../_work/v4-vision-raw/...); only sanitized JSON is saved in evidence.
 *
 * Calls are bounded by the caller: this script only calls the model/image
 * combinations named on the command line that are not already present in
 * --out (or cached in the previously written --out). A --dry-run prints the
 * plan and makes no chat-completions calls.
 */
import { spawnSync } from 'node:child_process';
import { existsSync, mkdirSync, readFileSync, writeFileSync } from 'node:fs';
import path from 'node:path';
import { fileURLToPath } from 'node:url';
import {
  SCORING_VERSION,
  WEIGHTS,
  parseModelJson,
  scoreExtraction,
  sha256Hex,
  summarizeScores,
} from './v3_vision_scoring.mjs';

const RUNNER_VERSION = '1.0.0';
const RESULTS_SCHEMA = 'v4-model-benchmark-results/1';
const SNAPSHOT_SCHEMA = 'v4-benchmark-models-snapshot/1';
const HERE = path.dirname(fileURLToPath(import.meta.url));
const REPO_ROOT = path.resolve(HERE, '..', '..');

/** Baseline models whose V3 results are reused (not re-called). */
const PRIOR_MODELS = ['deepseek-v4.1-flash', 'glm-5.4', 'glm-5.3-flash'];
/** New models called live by default on the primary image. */
const DEFAULT_NEW_MODELS = [
  'gpt-6-luna',
  'claude-haiku-5-5',
  'gemini-4-argon',
  'kimi-k3.2-flash',
  'qwen3.8-max',
  'minimax-m3',
  'grok-4.7',
];
const ALL_KNOWN_IMAGES = ['synthetic-invoice', 'price-list-codes'];
const DEFAULT_IMAGES = ['synthetic-invoice'];
const DEFAULT_OUT_REL = 'docs/ocr/evidence/v4-benchmark/results.json';
const DEFAULT_V3_REL = 'docs/ocr/evidence/v3-benchmark/results.json';
const DEFAULT_SNAPSHOT_REL = 'docs/ocr/evidence/v4-benchmark/models-snapshot.json';
const DEFAULT_CONFIG_FILE = path.join(REPO_ROOT, '..', '_helpers', 'opencode-config.json');
const RAW_ROOT = path.join(REPO_ROOT, '..', '_work', 'v4-vision-raw');
const USER_AGENT = 'azin-proforma/4.0-benchmark';
const THINKING_DISABLED = Object.freeze({ type: 'disabled' });
const DEFAULT_TEMPERATURE = 0.1;

/**
 * Byte-identical copy of the V3 benchmark prompt. At runtime it is compared
 * with results.json[run.prompt] from the saved V3 run; a mismatch aborts before
 * any call so reused and live scores are always apples-to-apples.
 */
const PROMPT = `You are a precise document-extraction engine for Persian (Farsi) commercial documents.

The image is either a proforma invoice (صورتحساب فروش / پیش‌فاکتور) or a product price list (لیست قیمت). Extract the visible content into exactly one JSON object with this schema:

{
  "brand": string | null,                // seller/business name printed in the header
  "invoice_number": string | null,       // شماره فاکتور; null if not printed
  "date": string | null,                 // printed date, Jalali YYYY/MM/DD
  "economic_code": string | null,        // کد اقتصادی; null if not printed
  "customer_name": string | null,        // خریدار; null if not printed
  "customer_address": string | null,     // نشانی; null if not printed
  "customer_phone": string | null,       // تلفن; null if not printed
  "currency": "IRR" | "IRT" | null,      // IRR = ریال, IRT = تومان; take it from the printed document
  "items": [
    {
      "row": integer | null,             // ردیف: the printed row number
      "code": string | null,             // کد کالا; null if the document has no product-code column
      "description": string | null,      // شرح کالا, copied verbatim
      "size": string | null,             // سایز: nominal product size only (e.g. ۶ اینچ or ۶×۴ اینچ), from a size column or stated in the description; exclude angles (درجه), pressure classes and row numbers
      "quantity": integer | null,        // تعداد: null if the document has no quantity column
      "unit": string | null,             // واحد (e.g. عدد, شاخه)
      "unit_price": integer | null,      // قیمت واحد: printed amount
      "total": integer | null            // مبلغ کل: printed row total; null if the document has no row-total column
    }
  ],
  "subtotal": integer | null,            // جمع کل
  "discount": integer | null,            // تخفیف
  "tax": integer | null,                 // مالیات بر ارزش افزوده: printed tax AMOUNT only
  "payable": integer | null,             // مبلغ قابل پرداخت
  "notes": string | null                 // visible footer notes (verbatim or close transcription); null if none
}

Rules:
1. Return ONLY the JSON object. No markdown fences, no explanation.
2. Copy all text exactly as printed, preserving Persian spelling. Do not translate.
3. Convert Persian/Arabic digits to Latin digits. Output every amount, quantity, row and price as a JSON integer with no thousands separators and no currency words (for example "۲٬۶۵۰٬۰۰۰" becomes 2650000). Do not convert between ریال and تومان; report the printed amounts as-is.
4. If a field or column is not printed on the document, its value MUST be null. Never infer, calculate, or guess: do not compute row totals, subtotal, tax, discount, payable, quantities, codes, customer details, invoice number, or economic code. Do not invent product codes. A VAT rate or a note saying prices exclude VAT is NOT a tax amount.
5. On a price list with no quantity/total columns: quantity and total MUST be null, and invoice-specific fields (invoice_number, economic_code, customer_name, customer_address, customer_phone, subtotal, discount, tax, payable) MUST be null.
6. For currency use "IRR" when the document prints ریال and "IRT" when it prints تومان.
7. For a field that is printed but genuinely unreadable, use null rather than guessing.`;

/* ------------------------------------------------------------------ */
/* Small utilities                                                     */
/* ------------------------------------------------------------------ */

class UsageError extends Error {}

const round = (n, digits = 4) => {
  const f = 10 ** digits;
  return Math.round((Number(n) + Number.EPSILON) * f) / f;
};
const mean = (values) => (values.length ? values.reduce((a, b) => a + b, 0) / values.length : null);
const sum = (values) => values.reduce((a, b) => a + b, 0);
const splitList = (value) => String(value ?? '').split(',').map((s) => s.trim()).filter(Boolean);
const sleep = (ms) => new Promise((resolve) => setTimeout(resolve, ms));

function displayPath(abs) {
  const rel = path.relative(REPO_ROOT, abs);
  if (rel && !rel.startsWith('..') && !path.isAbsolute(rel)) return rel.split(path.sep).join('/');
  return abs;
}
const safeName = (s) => String(s).replace(/[^A-Za-z0-9._-]+/g, '_');
const truncate = (s, max = 300) => (typeof s === 'string' && s.length > max ? `${s.slice(0, max - 1)}…` : s);
const md = (value) => String(value ?? '').replace(/\|/g, '\\|').replace(/\r?\n/g, ' ');
const pct = (v) => (v === null || v === undefined || !Number.isFinite(Number(v)) ? '—' : `${Number(v).toFixed(1)}%`);
const pct2 = (v) => (v === null || v === undefined || !Number.isFinite(Number(v)) ? '—' : `${Number(v).toFixed(2)}%`);
/** Component accuracies are fractions 0..1; render them as percentages. */
const fracPct = (v) => (v === null || v === undefined || !Number.isFinite(Number(v)) ? '—' : `${(Number(v) * 100).toFixed(1)}%`);
const sec = (ms) => (ms === null || ms === undefined || !Number.isFinite(Number(ms)) ? '—' : `${(Number(ms) / 1000).toFixed(2)} s`);
const usd = (v) => (v === null || v === undefined || !Number.isFinite(Number(v)) ? '—' : `$${Number(v) < 0.01 ? Number(v).toFixed(6) : Number(v).toFixed(4)}`);
const intFmt = (v) => (v === null || v === undefined || !Number.isFinite(Number(v)) ? '—' : Number(v).toLocaleString('en-US'));
const yesNo = (b) => (b === true ? '✓' : b === false ? '✗' : '—');
const jsonLabel = (r) => (!r.json_valid ? 'invalid' : (r.clean_json ? 'clean' : (r.parse_mode || 'valid')));

function providerOf(model) {
  if (/^deepseek/i.test(model)) return 'DeepSeek';
  if (/^glm/i.test(model)) return 'Zhipu';
  if (/^gpt/i.test(model)) return 'OpenAI';
  if (/^claude/i.test(model)) return 'Anthropic';
  if (/^gemini/i.test(model)) return 'Google';
  if (/^kimi/i.test(model)) return 'Moonshot';
  if (/^qwen/i.test(model)) return 'Alibaba';
  if (/^minimax/i.test(model)) return 'MiniMax';
  if (/^grok/i.test(model)) return 'xAI';
  return 'other';
}

/* ------------------------------------------------------------------ */
/* CLI                                                                 */
/* ------------------------------------------------------------------ */

const VALUE_OPTIONS = new Set([
  'models', 'images', 'out', 'report', 'raw-dir', 'config', 'models-snapshot', 'v3-results',
  'timeout-ms', 'retries', 'max-tokens', 'truncation-retry-max-tokens', 'temperature', 'from-results',
]);
const FLAG_OPTIONS = new Set(['dry-run', 'no-reuse-v3', 'fresh', 'retry-failed', 'refresh-models', 'help']);

function printHelp() {
  const lines = [
    'V4 vision benchmark runner (OpenCode Go)',
    '',
    'Usage:',
    '  node scripts/ocr-lab/v4_model_benchmark.mjs [options]',
    '',
    'Options:',
    '  --models <ids>                 New models to call live (default: 7 new vision models)',
    '  --images <ids>                 Images to call live on (default: synthetic-invoice)',
    '  --out <path>                   results.json (default: docs/ocr/evidence/v4-benchmark/results.json)',
    '  --report <path|none|->         Markdown report (default: REPORT.md beside --out; "-" = stdout)',
    '  --raw-dir <dir>                Raw provider responses (default: ../_work/v4-vision-raw/<stamp>)',
    '  --config <path>                External config JSON (default: ../_helpers/opencode-config.json)',
    '  --models-snapshot <path>       Sanitized /models snapshot',
    '  --v3-results <path>            V3 results used to reuse the 3 baseline models',
    '  --timeout-ms <n>               Per-call timeout (default 180000)',
    '  --retries <n>                  Extra attempts for transient/truncation (default 1)',
    '  --max-tokens <n>               Request max_tokens (default 12000, same as V3)',
    '  --truncation-retry-max-tokens <n>  Budget for finish_reason=length retry (default max(24000, 2x))',
    '  --temperature <n>              Temperature sent where supported (default 0.1, same as V3)',
    '  --no-reuse-v3                  Do not reuse the 3 V3 baseline cases',
    '  --fresh                        Ignore any previously written live cases in --out',
    '  --retry-failed                 Re-call model/image combos that previously failed',
    '  --refresh-models               GET /models, refresh models-snapshot.json, then continue',
    '  --dry-run                      Validate config/datasets and print the plan; no chat calls',
    '  --from-results <path>          Regenerate the report from results.json (no calls, no config)',
    '  -h, --help                     Show this help',
    '',
    'Environment: OPENCODE_GO_KEY, OPENCODE_GO_SESSION, OPENCODE_GO_BASE, OPENCODE_GO_CONFIG',
    'Secrets are read at runtime only and are never printed or written.',
  ];
  console.log(lines.join('\n'));
}

function parseCli(argv) {
  const cli = {};
  for (let i = 0; i < argv.length; i++) {
    const arg = argv[i];
    if (arg === '-h') { cli.help = true; continue; }
    if (!arg.startsWith('--')) throw new UsageError(`Unexpected argument: ${arg}`);
    const body = arg.slice(2);
    const eq = body.indexOf('=');
    const key = eq >= 0 ? body.slice(0, eq) : body;
    if (FLAG_OPTIONS.has(key)) {
      if (eq >= 0) throw new UsageError(`Option --${key} is a flag and takes no value`);
      cli[key] = true;
      continue;
    }
    if (!VALUE_OPTIONS.has(key)) throw new UsageError(`Unknown option --${key}`);
    let value;
    if (eq >= 0) value = body.slice(eq + 1);
    else {
      if (i + 1 >= argv.length) throw new UsageError(`Option --${key} requires a value`);
      value = argv[++i];
    }
    cli[key] = value;
  }
  return cli;
}

function positiveInt(value, name, { min = 1, max = 10_000_000 } = {}) {
  if (value === undefined || value === null || value === '') return undefined;
  const n = Number(value);
  if (!Number.isInteger(n) || n < min || n > max) throw new UsageError(`--${name} must be an integer between ${min} and ${max}`);
  return n;
}

function resolveOpts(cli) {
  const stamp = new Date().toISOString().replace(/[-:]/g, '').replace(/\.\d+Z$/, 'Z');
  const outAbs = cli.out ? path.resolve(process.cwd(), cli.out) : path.resolve(REPO_ROOT, DEFAULT_OUT_REL);
  let reportAbs;
  if (cli.report === 'none') reportAbs = null;
  else if (cli.report === '-') reportAbs = '-';
  else if (cli.report) reportAbs = path.resolve(process.cwd(), cli.report);
  else reportAbs = path.join(path.dirname(outAbs), 'REPORT.md');
  const maxTokens = positiveInt(cli['max-tokens'], 'max-tokens', { min: 256, max: 384_000 }) ?? 12_000;
  const truncationRetryMaxTokens = positiveInt(cli['truncation-retry-max-tokens'], 'truncation-retry-max-tokens', { min: 256, max: 384_000 })
    ?? Math.max(24_000, maxTokens * 2);
  const temperature = cli.temperature !== undefined ? Number(cli.temperature) : DEFAULT_TEMPERATURE;
  if (!Number.isFinite(temperature) || temperature < 0 || temperature > 2) throw new UsageError('--temperature must be a number between 0 and 2');
  const models = splitList(cli.models ?? DEFAULT_NEW_MODELS.join(','));
  if (!models.length) throw new UsageError('--models must name at least one model (or pass --from-results)');
  if (new Set(models).size !== models.length) throw new UsageError('--models contains duplicates');
  const images = splitList(cli.images ?? DEFAULT_IMAGES.join(','));
  if (!images.length) throw new UsageError('--images must name at least one image');
  if (new Set(images).size !== images.length) throw new UsageError('--images contains duplicates');
  const rawDir = cli['raw-dir']
    ? path.resolve(process.cwd(), cli['raw-dir'])
    : path.join(RAW_ROOT, `benchmark-${stamp}`);
  return {
    models,
    images,
    out: outAbs,
    report: reportAbs,
    rawDir,
    configPath: cli.config
      ? path.resolve(process.cwd(), cli.config)
      : (process.env.OPENCODE_GO_CONFIG ? path.resolve(process.cwd(), process.env.OPENCODE_GO_CONFIG) : DEFAULT_CONFIG_FILE),
    modelsFile: cli['models-snapshot']
      ? path.resolve(process.cwd(), cli['models-snapshot'])
      : path.resolve(REPO_ROOT, DEFAULT_SNAPSHOT_REL),
    v3ResultsPath: cli['v3-results']
      ? path.resolve(process.cwd(), cli['v3-results'])
      : path.resolve(REPO_ROOT, DEFAULT_V3_REL),
    timeoutMs: positiveInt(cli['timeout-ms'], 'timeout-ms', { min: 1000, max: 900_000 }) ?? 180_000,
    retries: positiveInt(cli.retries, 'retries', { min: 0, max: 3 }) ?? 1,
    maxTokens,
    truncationRetryMaxTokens,
    temperature,
    dryRun: Boolean(cli['dry-run']),
    noReuseV3: Boolean(cli['no-reuse-v3']),
    fresh: Boolean(cli.fresh),
    retryFailed: Boolean(cli['retry-failed']),
    refreshModels: Boolean(cli['refresh-models']),
    fromResults: cli['from-results'] ? path.resolve(process.cwd(), cli['from-results']) : null,
    stamp,
  };
}

/* ------------------------------------------------------------------ */
/* Secrets and sanitisation                                            */
/* ------------------------------------------------------------------ */

function buildSanitizer(secrets) {
  const exact = [...new Set(secrets.filter((s) => typeof s === 'string' && s.length >= 6))].sort((a, b) => b.length - a.length);
  return function sanitize(value) {
    if (value === undefined || value === null) return value;
    let s = typeof value === 'string' ? value : JSON.stringify(value);
    for (const secret of exact) s = s.split(secret).join('[REDACTED]');
    s = s.replace(/(?<![A-Za-z0-9])oc_sk_[A-Za-z0-9_-]{10,}/g, '[REDACTED]');
    s = s.replace(/(?<![A-Za-z0-9])ses_[A-Za-z0-9_-]{10,}/g, '[REDACTED]');
    s = s.replace(/Bearer\s+[A-Za-z0-9._~+/=-]{8,}/gi, 'Bearer [REDACTED]');
    return s;
  };
}

function redactGeneric(text) {
  return String(text ?? '')
    .replace(/(?<![A-Za-z0-9])oc_sk_[A-Za-z0-9_-]{10,}/g, '[REDACTED]')
    .replace(/(?<![A-Za-z0-9])ses_[A-Za-z0-9_-]{10,}/g, '[REDACTED]')
    .replace(/Bearer\s+[A-Za-z0-9._~+/=-]{8,}/gi, 'Bearer [REDACTED]');
}

/** Refuse to write any evidence that still contains a live secret. */
function assertNoSecrets(label, text, secrets) {
  for (const secret of secrets) {
    if (typeof secret === 'string' && secret.length >= 6 && text.includes(secret)) {
      throw new Error(`Refusing to write ${label}: a live credential/session value was still present after sanitisation`);
    }
  }
  if (/oc_sk_[A-Za-z0-9_-]{10,}/.test(text) || /ses_[A-Za-z0-9_-]{10,}/.test(text)) {
    throw new Error(`Refusing to write ${label}: a secret-like token pattern was still present after sanitisation`);
  }
}

function loadRuntimeConfig(configPath) {
  const env = process.env;
  let file = null;
  let fileStatus = 'missing';
  if (existsSync(configPath)) {
    try {
      file = JSON.parse(readFileSync(configPath, 'utf8'));
      fileStatus = 'loaded';
    } catch {
      fileStatus = 'unreadable';
    }
  }
  const pick = (envName, fileKey) => {
    const e = env[envName];
    if (typeof e === 'string' && e) return { value: e, source: `env:${envName}` };
    const f = file?.[fileKey];
    if (typeof f === 'string' && f) return { value: f, source: `file:${fileKey}` };
    return { value: null, source: 'missing' };
  };
  const key = pick('OPENCODE_GO_KEY', 'pspf_ai_key');
  const session = pick('OPENCODE_GO_SESSION', 'pspf_ai_session');
  const base = pick('OPENCODE_GO_BASE', 'pspf_ai_base');
  if (!key.value) throw new Error('OpenCode Go key is missing: set OPENCODE_GO_KEY or provide pspf_ai_key in the external config file');
  if (!session.value) throw new Error('OpenCode Go session is missing: set OPENCODE_GO_SESSION or provide pspf_ai_session in the external config file');
  if (!base.value) throw new Error('OpenCode Go base URL is missing: set OPENCODE_GO_BASE or provide pspf_ai_base in the external config file');
  const secretList = [key.value, session.value];
  return {
    base: base.value.replace(/\/+$/, ''),
    key: key.value,
    session: session.value,
    sources: { key: key.source, session: session.source, base: base.source },
    configFile: displayPath(configPath),
    configFileStatus: fileStatus,
    secrets: secretList,
  };
}

/* ------------------------------------------------------------------ */
/* Models snapshot (/models)                                           */
/* ------------------------------------------------------------------ */

function sanitizeSnapshotModels(models, sanitizer) {
  return models.map((m) => ({
    id: m.id,
    object: m.object ?? 'model',
    owned_by: m.owned_by ?? null,
    name: m.name ?? m.id,
    canonical_id: m.canonical_id ?? null,
    family: m.family ?? null,
    description: m.description ?? null,
    release_date: m.release_date ?? null,
    last_updated: m.last_updated ?? null,
    modalities: m.modalities ?? null,
    capabilities: m.capabilities ?? null,
    limit: m.limit ?? null,
    cost: m.cost ?? null,
    api: m.api ?? null,
    recommended_api: m.recommended_api ?? null,
    go: m.go ?? null,
    _snapshot_sanitized: Boolean(sanitizer),
  }));
}

async function refreshModelsSnapshot({ config, snapshotPath, sanitizer, secrets }) {
  const startedAt = new Date().toISOString();
  const t0 = performance.now();
  const res = await fetch(`${config.base}/models`, {
    headers: {
      Authorization: `Bearer ${config.key}`,
      Accept: 'application/json',
      'x-opencode-session': config.session,
      'User-Agent': USER_AGENT,
    },
    signal: AbortSignal.timeout(60_000),
  });
  const raw = await res.text();
  const latency = Math.round(performance.now() - t0);
  if (!res.ok) throw new Error(`GET /models failed with HTTP ${res.status} after ${latency} ms: ${sanitizer(raw).slice(0, 400)}`);
  const json = JSON.parse(raw);
  const models = Array.isArray(json.data) ? json.data : [];
  const snapshot = {
    schema: SNAPSHOT_SCHEMA,
    fetched_at: startedAt,
    endpoint: `${config.base}/models`,
    http_status: res.status,
    latency_ms: latency,
    count: models.length,
    sha256: sha256Hex(raw),
    note: 'Sanitized GET /models response saved for the V4 benchmark. Model metadata only; no credentials or session are stored.',
    data: sanitizeSnapshotModels(models, sanitizer),
  };
  const text = sanitizer(JSON.stringify(snapshot, null, 2)) + '\n';
  assertNoSecrets('models-snapshot.json', text, secrets);
  mkdirSync(path.dirname(snapshotPath), { recursive: true });
  writeFileSync(snapshotPath, text, 'utf8');
  console.log(`[models] GET /models -> HTTP ${res.status} in ${latency} ms; ${models.length} models; snapshot ${displayPath(snapshotPath)}`);
  return snapshot;
}

function loadModelsSnapshot(snapshotPath) {
  if (!existsSync(snapshotPath)) return { available: false, path: displayPath(snapshotPath), count: 0, byId: new Map(), ids: [], visionIds: [], textOnlyIds: [], rawSha256: null, fetchedAt: null };
  const raw = readFileSync(snapshotPath, 'utf8');
  const json = JSON.parse(raw);
  const data = Array.isArray(json.data) ? json.data : [];
  const byId = new Map();
  for (const m of data) if (m && typeof m.id === 'string') byId.set(m.id, m);
  const ids = data.map((m) => m.id);
  const isVision = (m) => Array.isArray(m.modalities?.input) && m.modalities.input.some((x) => /^image\//i.test(x));
  const visionIds = data.filter(isVision).map((m) => m.id);
  const textOnlyIds = data.filter((m) => !isVision(m)).map((m) => m.id);
  return {
    available: true,
    path: displayPath(snapshotPath),
    fetchedAt: json.fetched_at ?? null,
    endpoint: json.endpoint ?? null,
    count: data.length,
    sha256: json.sha256 ?? sha256Hex(raw),
    byId,
    ids,
    visionIds,
    textOnlyIds,
  };
}

function modelMetaSummary(snapshot, id) {
  const m = snapshot.byId.get(id);
  if (!m) {
    return {
      id, found: false, name: id, family: null, provider: providerOf(id),
      canonical_id: null, input_modalities: null, output_modalities: null,
      image_input: null, context_limit: null, max_output: null,
      pricing_usd_per_mtok: null, temperature_supported: null, reasoning: null,
    };
  }
  const input = Array.isArray(m.modalities?.input) ? [...m.modalities.input] : null;
  const output = Array.isArray(m.modalities?.output) ? [...m.modalities.output] : null;
  const imageInput = input ? input.some((x) => /^image\//i.test(x)) : null;
  const inputPrice = m.cost?.text?.input?.price ?? m.cost?.input ?? null;
  const outputPrice = m.cost?.text?.output?.price ?? m.cost?.output ?? null;
  const temp = m.capabilities?.temperature;
  return {
    id,
    found: true,
    name: m.name ?? id,
    family: m.family ?? null,
    provider: providerOf(id),
    canonical_id: m.canonical_id ?? null,
    input_modalities: input,
    output_modalities: output,
    image_input: imageInput,
    context_limit: m.limit?.context ?? null,
    max_output: m.limit?.output ?? null,
    pricing_usd_per_mtok: (inputPrice !== null || outputPrice !== null) ? { input: inputPrice, output: outputPrice } : null,
    temperature_supported: temp === true ? true : (temp === false ? false : null),
    reasoning: m.capabilities?.reasoning ?? null,
  };
}

/* ------------------------------------------------------------------ */
/* Images and ground truth                                             */
/* ------------------------------------------------------------------ */

function computePngInfo(buf) {
  const sig = Buffer.from([0x89, 0x50, 0x4e, 0x47, 0x0d, 0x0a, 0x1a, 0x0a]);
  if (buf.length < 24 || !buf.subarray(0, 8).equals(sig)) throw new Error('image is not a PNG file');
  return { width: buf.readUInt32BE(16), height: buf.readUInt32BE(20) };
}

function resolveGtPath(imageArg) {
  if (/\.json$/i.test(imageArg)) return path.isAbsolute(imageArg) ? imageArg : path.resolve(process.cwd(), imageArg);
  const id = imageArg.replace(/\.(png|jpg|jpeg)$/i, '');
  return path.join(REPO_ROOT, 'scripts', 'ocr-lab', 'gt', 'v3', `${id}.gt.json`);
}

function loadDatasets(imageArgs) {
  const requested = [...new Set(imageArgs)];
  const map = new Map();
  for (const arg of requested) {
    const gtPath = resolveGtPath(arg);
    if (!existsSync(gtPath)) throw new Error(`Ground-truth file not found for "${arg}": ${displayPath(gtPath)}`);
    const gtRaw = readFileSync(gtPath, 'utf8');
    const gt = JSON.parse(gtRaw);
    if (gt.schema !== 'v3-vision-benchmark-gt/1') throw new Error(`Unsupported GT schema in ${displayPath(gtPath)}: ${gt.schema}`);
    const id = gt.id || path.basename(gtPath, '.gt.json');
    if (map.has(id)) continue;
    if (!gt.image || typeof gt.image.path !== 'string') throw new Error(`GT ${id} has no image.path`);
    const imagePath = path.isAbsolute(gt.image.path) ? gt.image.path : path.resolve(REPO_ROOT, gt.image.path);
    if (!existsSync(imagePath)) throw new Error(`Image not found for GT ${id}: ${displayPath(imagePath)}`);
    const imageBuf = readFileSync(imagePath);
    const imageSha = sha256Hex(imageBuf);
    const dims = computePngInfo(imageBuf);
    if (gt.image.sha256 && gt.image.sha256 !== imageSha) throw new Error(`Image SHA-256 mismatch for ${id}: GT ${gt.image.sha256}, file ${imageSha}`);
    if (gt.image.bytes !== undefined && gt.image.bytes !== imageBuf.length) throw new Error(`Image byte-size mismatch for ${id}: GT ${gt.image.bytes}, file ${imageBuf.length}`);
    if (gt.image.width !== undefined && gt.image.width !== dims.width) throw new Error(`Image width mismatch for ${id}: GT ${gt.image.width}, file ${dims.width}`);
    if (gt.image.height !== undefined && gt.image.height !== dims.height) throw new Error(`Image height mismatch for ${id}: GT ${gt.image.height}, file ${dims.height}`);
    let htmlVerified = null;
    if (gt.source && typeof gt.source.html === 'string' && typeof gt.source.html_sha256 === 'string') {
      const htmlPath = path.resolve(REPO_ROOT, gt.source.html);
      if (!existsSync(htmlPath)) throw new Error(`GT source HTML not found for ${id}: ${gt.source.html}`);
      const htmlSha = sha256Hex(readFileSync(htmlPath, 'utf8'));
      if (htmlSha !== gt.source.html_sha256) throw new Error(`Source HTML SHA-256 mismatch for ${id}: ${gt.source.html_sha256}, file ${htmlSha}`);
      htmlVerified = true;
    }
    map.set(id, {
      id,
      documentType: gt.document_type ?? null,
      gt,
      gtPath,
      gtSha256: sha256Hex(gtRaw),
      imagePath,
      imageSha256: imageSha,
      imageBytes: imageBuf.length,
      width: dims.width,
      height: dims.height,
      imageBase64: imageBuf.toString('base64'),
      sourceHtmlVerified: htmlVerified,
      datasetKind: gt.source?.kind ?? null,
      license: gt.license ?? null,
    });
  }
  return map;
}

/* ------------------------------------------------------------------ */
/* API calls                                                           */
/* ------------------------------------------------------------------ */

function requestProfileFor(model, meta, opts) {
  const familyAllowsThinking = /^(glm|deepseek)-/i.test(model);
  const temperatureSupported = meta?.temperature_supported !== false;
  return {
    family: meta?.family ?? null,
    provider: meta?.provider ?? providerOf(model),
    temperature_supported_by_models: meta?.temperature_supported ?? null,
    temperature: temperatureSupported ? opts.temperature : null,
    thinking: familyAllowsThinking ? { ...THINKING_DISABLED } : null,
    policy: familyAllowsThinking
      ? 'V3 baseline shape: temperature=0.1 (where supported) and thinking={type:disabled}'
      : (temperatureSupported
        ? 'thinking omitted (provider-specific; V3 evidence only covers GLM/DeepSeek); temperature=0.1'
        : 'thinking omitted and temperature omitted (/models declares temperature unsupported for this model)'),
  };
}

function buildRequestBody({ model, prompt, imageBase64, maxTokens, temperature, thinking }) {
  const body = {
    model,
    messages: [{
      role: 'user',
      content: [
        { type: 'text', text: prompt },
        { type: 'image_url', image_url: { url: `data:image/png;base64,${imageBase64}` } },
      ],
    }],
    max_tokens: maxTokens,
  };
  if (temperature !== null && temperature !== undefined) body.temperature = temperature;
  if (thinking) body.thinking = { ...thinking };
  return body;
}

function contentToText(content) {
  if (typeof content === 'string') return content;
  if (Array.isArray(content)) {
    const parts = content.map((p) => {
      if (typeof p === 'string') return p;
      if (p && typeof p.text === 'string') return p.text;
      if (p && typeof p.content === 'string') return p.content;
      return '';
    });
    return parts.join('');
  }
  if (content && typeof content === 'object' && typeof content.text === 'string') return content.text;
  return null;
}

function extractHttpError(json, rawBody, status) {
  const err = json?.error;
  if (err) {
    if (typeof err === 'string') return err;
    const bits = [err.message, err.type, err.code].filter((v) => typeof v === 'string' && v);
    if (bits.length) return bits.join(' | ');
  }
  if (typeof json?.message === 'string' && json.message) return json.message;
  return rawBody ? rawBody.slice(0, 600) : `HTTP ${status}`;
}

function isTransientStatus(status) {
  return status === 408 || status === 409 || status === 425 || status === 429 || status >= 500;
}

async function callOnce({ config, model, prompt, imageBase64, maxTokens, temperature, thinking, timeoutMs, sanitizer }) {
  const url = `${config.base}/chat/completions`;
  const startedAt = new Date().toISOString();
  const t0 = performance.now();
  let res;
  try {
    res = await fetch(url, {
      method: 'POST',
      headers: {
        Authorization: `Bearer ${config.key}`,
        'Content-Type': 'application/json',
        'x-opencode-session': config.session,
        'User-Agent': USER_AGENT,
      },
      body: JSON.stringify(buildRequestBody({ model, prompt, imageBase64, maxTokens, temperature, thinking })),
      signal: AbortSignal.timeout(timeoutMs),
    });
  } catch (err) {
    const latency = Math.round(performance.now() - t0);
    const timeout = err?.name === 'TimeoutError' || err?.name === 'AbortError' || /aborted|timeout/i.test(String(err?.message));
    const message = timeout
      ? `request timed out after ${timeoutMs} ms`
      : `network error: ${err?.message || err}${err?.cause?.code ? ` (${err.cause.code})` : ''}`;
    return {
      started_at: startedAt, latency_ms: latency, http_status: null, ok: false, transient: true,
      headers: { content_type: null, retry_after: null }, json: null, raw_body: null, body_json_parse_error: null,
      content: null, reasoning_chars: 0, reasoning_text: null, finish_reason: null, response_id: null, response_model: null,
      error: { type: timeout ? 'timeout' : 'network', message: sanitizer(message), transient: true },
    };
  }
  const headers = {
    content_type: res.headers.get('content-type') ?? null,
    retry_after: res.headers.get('retry-after') ?? null,
  };
  let rawBody;
  try {
    rawBody = await res.text();
  } catch (err) {
    const latency = Math.round(performance.now() - t0);
    const timeout = err?.name === 'TimeoutError' || err?.name === 'AbortError' || /aborted|timeout/i.test(String(err?.message));
    return {
      started_at: startedAt, latency_ms: latency, http_status: res.status, ok: false, transient: true, headers,
      json: null, raw_body: null, body_json_parse_error: null, content: null, reasoning_chars: 0, reasoning_text: null,
      finish_reason: null, response_id: null, response_model: null,
      error: { type: timeout ? 'timeout' : 'network', message: sanitizer(timeout ? `response body read timed out after ${timeoutMs} ms` : `network error while reading response: ${err?.message || err}`), transient: true },
    };
  }
  const latency = Math.round(performance.now() - t0);
  let json = null;
  let bodyParseError = null;
  try {
    json = JSON.parse(rawBody);
  } catch (e) {
    bodyParseError = e.message;
  }
  const choice = Array.isArray(json?.choices) ? json.choices[0] : null;
  const message = choice?.message ?? null;
  const content = contentToText(message?.content);
  const reasoningRaw = message?.reasoning_content ?? message?.reasoning ?? null;
  const reasoningText = contentToText(reasoningRaw);
  const finishReason = choice?.finish_reason ?? null;
  const error = res.ok
    ? null
    : {
      type: 'http',
      http_status: res.status,
      message: sanitizer(truncate(extractHttpError(json, rawBody, res.status), 2000)),
      transient: isTransientStatus(res.status),
    };
  return {
    started_at: startedAt, latency_ms: latency, http_status: res.status, ok: res.ok, transient: res.ok ? false : isTransientStatus(res.status),
    headers, json, raw_body: rawBody, body_json_parse_error: bodyParseError, content,
    reasoning_chars: typeof reasoningText === 'string' ? reasoningText.length : 0,
    reasoning_text: reasoningText, finish_reason: finishReason,
    response_id: typeof json?.id === 'string' ? json.id : null,
    response_model: typeof json?.model === 'string' ? json.model : null,
    error,
  };
}

function costFromUsage(usage) {
  const oc = usage && typeof usage === 'object' ? usage.opencode : null;
  return {
    billing_source: typeof oc?.billing_source === 'string' ? oc.billing_source : null,
    list_cost_usd: typeof oc?.list_cost === 'number' ? oc.list_cost : null,
    allowance_usd: typeof oc?.allowance === 'number' ? oc.allowance : null,
    usage_cost_reported: typeof usage?.cost === 'number' ? usage.cost : null,
  };
}

function usageSummary(usage) {
  if (!usage || typeof usage !== 'object') return null;
  const reasoning = usage.completion_tokens_details?.reasoning_tokens;
  const cached = usage.prompt_tokens_details?.cached_tokens;
  return {
    prompt_tokens: usage.prompt_tokens ?? null,
    completion_tokens: usage.completion_tokens ?? null,
    total_tokens: usage.total_tokens ?? null,
    reasoning_tokens: reasoning ?? null,
    cached_tokens: cached ?? null,
    cost: costFromUsage(usage),
    raw: usage,
  };
}

function retryDelayMs(res, attempt) {
  const ra = Number(res.headers?.retry_after);
  if (Number.isFinite(ra) && ra > 0) return Math.min(ra * 1000, 30_000);
  return 1500 * attempt;
}

function saveRawAttempt(rawDir, sanitizer, rawManifest, info) {
  const { kind, model, image, attempt, maxTokens, res } = info;
  if (typeof res.raw_body !== 'string') return null;
  const isJson = res.body_json_parse_error === null && res.json !== null;
  const filename = `${kind}-${safeName(model)}__${safeName(image)}__attempt${attempt}.${isJson ? 'json' : 'txt'}`;
  const body = sanitizer(res.raw_body) + (isJson ? '\n' : '');
  writeFileSync(path.join(rawDir, filename), body, 'utf8');
  rawManifest.files = rawManifest.files.filter((f) => f.file !== filename);
  rawManifest.files.push({
    file: filename, kind, model, image, attempt, max_tokens: maxTokens,
    http_status: res.http_status, finish_reason: res.finish_reason,
    content_type: res.headers?.content_type ?? null, bytes: Buffer.byteLength(body, 'utf8'),
  });
  return filename;
}

function failureKind(res, parse, hasContent) {
  if (!res.ok) return res.error?.type === 'timeout' ? 'timeout' : res.error?.type === 'network' ? 'network_error' : 'http_error';
  if (res.json === null) return 'invalid_response';
  if (!hasContent) return 'empty_content';
  if (!parse.parsed) return res.finish_reason === 'length' ? 'truncated' : 'invalid_json';
  return null;
}

async function runLiveCase({ model, ds, config, opts, meta, sanitizer, rawDir, rawManifest }) {
  const profile = requestProfileFor(model, meta, opts);
  const attempts = [];
  let maxTokens = opts.maxTokens;
  const maxAttempts = opts.retries + 1;
  let final = null;

  for (let n = 1; n <= maxAttempts; n++) {
    const res = await callOnce({
      config, model, prompt: PROMPT, imageBase64: ds.imageBase64, maxTokens,
      temperature: profile.temperature, thinking: profile.thinking,
      timeoutMs: opts.timeoutMs, sanitizer,
    });
    const content = res.content;
    const hasContent = typeof content === 'string' && content.trim().length > 0;
    const parse = parseModelJson(content);
    const rawFile = saveRawAttempt(rawDir, sanitizer, rawManifest, { kind: 'case', model, image: ds.id, attempt: n, maxTokens, res });
    const usage = res.json?.usage ?? null;
    const fail = failureKind(res, parse, hasContent);

    let retryReason = null;
    let nextMaxTokens = null;
    if (fail === 'http_error') {
      if (res.error?.transient && n < maxAttempts) retryReason = `http_${res.http_status}_transient`;
    } else if (fail === 'timeout' || fail === 'network_error') {
      if (n < maxAttempts) retryReason = fail;
    } else if (res.finish_reason === 'length') {
      if (n < maxAttempts) {
        retryReason = 'finish_reason_length';
        nextMaxTokens = Math.max(opts.truncationRetryMaxTokens, maxTokens * 2);
      }
    } else if (fail === 'empty_content' || fail === 'invalid_response') {
      if (n < maxAttempts) retryReason = fail;
    }

    attempts.push({
      attempt: n,
      max_tokens: maxTokens,
      started_at: res.started_at,
      latency_ms: res.latency_ms,
      http_status: res.http_status,
      ok: res.ok,
      finish_reason: res.finish_reason,
      error: res.error ? { type: res.error.type, http_status: res.error.http_status ?? null, message: truncate(res.error.message, 1200) } : null,
      usage: usageSummary(usage),
      cost: costFromUsage(usage),
      content_chars: typeof content === 'string' ? content.length : 0,
      reasoning_chars: res.reasoning_chars,
      body_json_parse_error: res.body_json_parse_error,
      json_valid: parse.json_valid,
      clean_json: parse.clean_json,
      raw_file: rawFile,
      request_params_sent: { max_tokens: maxTokens, temperature: profile.temperature, thinking: profile.thinking },
      retry_reason: retryReason,
      next_max_tokens: nextMaxTokens,
    });
    final = { res, parse, content, hasContent, fail, usage };
    console.log(`    attempt ${n}: HTTP ${res.http_status ?? '-'} · finish=${res.finish_reason ?? '-'} · ${res.latency_ms} ms · ${parse.json_valid ? 'JSON ok' : `JSON invalid (${fail})`}${retryReason ? ` · retry: ${retryReason}` : ''}`);
    if (!retryReason) break;
    if (nextMaxTokens) maxTokens = nextMaxTokens;
    if ((fail === 'http_error' || fail === 'timeout' || fail === 'network_error') && res.error?.transient) await sleep(retryDelayMs(res, n));
  }

  const { res, parse, content, fail } = final;
  const sanitizedContent = typeof content === 'string' ? sanitizer(content) : null;
  if (sanitizedContent) assertNoSecrets(`raw response for ${model}/${ds.id}`, sanitizedContent, config.secrets);
  const score = scoreExtraction(ds.gt, parse.parsed);
  score._clean_json = Boolean(parse.json_valid && parse.clean_json);
  const usage = final.usage;
  const cost = costFromUsage(usage);
  const costAll = {
    billing_source: attempts.map((a) => a.cost.billing_source).find(Boolean) ?? null,
    list_cost_usd: round(sum(attempts.map((a) => a.cost.list_cost_usd ?? 0)), 8),
    allowance_usd: round(sum(attempts.map((a) => a.cost.allowance_usd ?? 0)), 8),
    usage_cost_reported: round(sum(attempts.map((a) => a.cost.usage_cost_reported ?? 0)), 8),
  };
  const failure = fail
    ? {
      kind: fail,
      message: fail === 'invalid_json' || fail === 'truncated' || fail === 'empty_content' || fail === 'invalid_response'
        ? (parse.error ?? (res.body_json_parse_error ? `response body JSON: ${res.body_json_parse_error}` : 'empty assistant content'))
        : (res.error?.message ?? `HTTP ${res.http_status}`),
    }
    : null;
  return {
    id: `${model}::${ds.id}`,
    model,
    image: ds.id,
    document_type: ds.documentType,
    provenance: {
      source: 'v4-live',
      run_started_at: new Date().toISOString(),
      raw_dir: displayPath(rawDir),
      note: 'Called live in the V4 benchmark with the V3 prompt and deterministic V3 scoring.',
    },
    status: failure ? 'failed' : 'ok',
    failure,
    http_status: res.http_status,
    finish_reason: res.finish_reason,
    latency_ms: res.latency_ms,
    total_latency_ms: sum(attempts.map((a) => a.latency_ms)),
    attempts,
    response_id: res.response_id,
    response_model: res.response_model,
    request_profile: profile,
    request_params: {
      max_tokens: attempts[0].max_tokens,
      truncation_retry_max_tokens: opts.truncationRetryMaxTokens,
      temperature: profile.temperature,
      thinking: profile.thinking,
      prompt_sha256: sha256Hex(PROMPT),
      image_sha256: ds.imageSha256,
    },
    usage: usageSummary(usage),
    cost,
    cost_all_attempts: costAll,
    raw_content: sanitizedContent,
    raw_content_chars: typeof content === 'string' ? content.length : 0,
    raw_content_sha256: sha256Hex(content ?? ''),
    reasoning_chars: res.reasoning_chars,
    parse: {
      json_valid: parse.json_valid,
      clean_json: parse.clean_json,
      parse_mode: parse.parse_mode,
      error: parse.error,
      content_chars: parse.content_chars,
      replacement_chars: parse.replacement_chars,
    },
    score,
  };
}

/* ------------------------------------------------------------------ */
/* Reuse V3 baseline + previous live cases                             */
/* ------------------------------------------------------------------ */

function rescoreCase(c, ds) {
  const parse = parseModelJson(c.raw_content);
  const score = scoreExtraction(ds.gt, parse.parsed);
  score._clean_json = Boolean(parse.json_valid && parse.clean_json);
  const matches = Boolean(c.score) && score.composite_pct === c.score.composite_pct && Boolean(parse.json_valid) === Boolean(c.parse?.json_valid);
  return { parse, score, matches };
}

function loadV3Baseline(v3Path, datasets) {
  if (!existsSync(v3Path)) return { available: false, reason: `not found: ${displayPath(v3Path)}`, cases: [] };
  const raw = readFileSync(v3Path, 'utf8');
  const v3 = JSON.parse(raw);
  const promptIdentical = v3.run?.prompt === PROMPT;
  const cases = [];
  let rescoreMismatches = 0;
  for (const c of v3.cases ?? []) {
    if (!PRIOR_MODELS.includes(c.model)) continue;
    const ds = datasets.get(c.image);
    if (!ds) continue;
    const { parse, score, matches } = rescoreCase(c, ds);
    if (!matches) rescoreMismatches++;
    const copy = JSON.parse(JSON.stringify(c));
    copy.score = score;
    copy.parse = {
      json_valid: parse.json_valid,
      clean_json: parse.clean_json,
      parse_mode: parse.parse_mode,
      error: parse.error,
      content_chars: parse.content_chars,
      replacement_chars: parse.replacement_chars,
    };
    copy.source_image_sha256 = ds.imageSha256;
    copy.provenance = {
      source: 'v3-reused',
      note: 'Reused from docs/ocr/evidence/v3-benchmark/results.json (no V4 API call); raw_content rescored from scratch with the current GT and v3_vision_scoring.mjs.',
      v3_results_generated_at: v3.generated_at ?? null,
      v3_run_started_at: v3.run?.started_at ?? null,
      v3_run_finished_at: v3.run?.finished_at ?? null,
      original_attempts: Array.isArray(c.attempts) ? c.attempts.length : 0,
      rescored_matches_v3: matches,
    };
    copy.request_params = {
      max_tokens: v3.run?.request?.max_tokens ?? null,
      temperature: v3.run?.request?.temperature ?? null,
      thinking: v3.run?.request?.thinking ?? null,
      prompt_sha256: sha256Hex(PROMPT),
      image_sha256: ds.imageSha256,
      note: 'Parameters of the V3 run, as recorded in docs/ocr/evidence/v3-benchmark/results.json[run.request]; not re-sent in V4.',
    };
    cases.push(copy);
  }
  return {
    available: true,
    path: displayPath(v3Path),
    sha256: sha256Hex(raw),
    generated_at: v3.generated_at ?? null,
    models: PRIOR_MODELS,
    prompt_identical: promptIdentical,
    rescore_mismatches: rescoreMismatches,
    raw_responses_dir: v3.run?.raw_responses_dir ?? null,
    reused_cases: cases.length,
    cases,
  };
}

function loadPreviousLive(outPath, datasets) {
  if (!existsSync(outPath)) return { cases: [], invocations: [], run: null };
  let prev;
  try {
    prev = JSON.parse(readFileSync(outPath, 'utf8'));
  } catch {
    return { cases: [], invocations: [], run: null };
  }
  if (prev?.schema !== RESULTS_SCHEMA) return { cases: [], invocations: [], run: null };
  const promptOk = prev.run?.prompt_sha256 === sha256Hex(PROMPT) && prev.run?.prompt === PROMPT;
  if (!promptOk) return { cases: [], invocations: [], run: null, ignored_reason: 'previous results were produced with a different prompt' };
  const cases = [];
  for (const c of prev.cases ?? []) {
    if (c?.provenance?.source !== 'v4-live') continue;
    const ds = datasets.get(c.image);
    if (!ds) continue;
    const { parse, score, matches } = rescoreCase(c, ds);
    c.score = score;
    c.parse = {
      json_valid: parse.json_valid, clean_json: parse.clean_json, parse_mode: parse.parse_mode,
      error: parse.error, content_chars: parse.content_chars, replacement_chars: parse.replacement_chars,
    };
    c.provenance.rescored_on_reload = true;
    c.provenance.rescored_matches_previous = matches;
    cases.push(c);
  }
  return {
    cases,
    invocations: Array.isArray(prev.run?.invocations) ? prev.run.invocations : [],
    run: prev.run,
    previous_generated_at: prev.generated_at ?? null,
    previous_raw_dirs: [...new Set((prev.cases ?? []).map((c) => c?.provenance?.raw_dir).filter(Boolean))],
  };
}

/* ------------------------------------------------------------------ */
/* Aggregation                                                         */
/* ------------------------------------------------------------------ */

function imageMetrics(c) {
  const s = c.score;
  const u = c.usage || {};
  const cost = c.cost_all_attempts ?? c.cost ?? {};
  return {
    score_pct: s.composite_pct,
    status: c.status,
    provenance: c.provenance?.source ?? 'unknown',
    json_valid: Boolean(c.parse?.json_valid),
    clean_json: Boolean(c.parse?.clean_json),
    parse_mode: c.parse?.parse_mode ?? null,
    rows_exact: `${s.items.rows_all_correct_count}/${s.items.gt_count}`,
    rows_exact_count: s.items.rows_all_correct_count,
    rows_gt: s.items.gt_count,
    rows_extracted: s.items.extracted_item_count,
    row_recall: s.items.row_recall,
    row_precision: s.items.row_precision,
    components: s.components,
    ungrounded_numeric_fields: s.grounding.ungrounded_numeric_fields,
    ungrounded_money_fields: s.grounding.ungrounded_money_fields,
    ungrounded_quantity_fields: s.grounding.ungrounded_quantity_fields,
    ungrounded_codes: s.grounding.ungrounded_codes,
    invented_rows: s.grounding.invented_rows,
    spurious_scalar_fields: s.grounding.spurious_scalar_fields.length,
    spurious_item_fields: s.grounding.spurious_item_fields.length,
    ungrounded_numeric_details: s.grounding.ungrounded_numeric_details,
    ungrounded_code_details: s.grounding.ungrounded_code_details,
    spurious_scalar_details: s.grounding.spurious_scalar_fields,
    spurious_item_details: s.grounding.spurious_item_fields,
    character_similarity_pct: round((1 - s.text_quality.error_rate) * 100, 2),
    text_char_error_rate: s.text_quality.error_rate,
    latency_ms: c.latency_ms,
    total_latency_ms: c.total_latency_ms,
    attempts: c.attempts?.length ?? 0,
    http_status: c.http_status,
    finish_reason: c.finish_reason,
    failure: c.failure,
    prompt_tokens: u.prompt_tokens ?? null,
    completion_tokens: u.completion_tokens ?? null,
    total_tokens: u.total_tokens ?? null,
    reasoning_tokens: u.reasoning_tokens ?? null,
    list_cost_usd: cost.list_cost_usd ?? null,
    allowance_usd: cost.allowance_usd ?? null,
    billing_source: cost.billing_source ?? null,
  };
}

function sumAttemptUsage(attempts) {
  const out = {
    attempts_with_usage: 0,
    prompt_tokens: 0,
    completion_tokens: 0,
    total_tokens: 0,
    reasoning_tokens: 0,
    cached_tokens: 0,
    list_cost_usd: 0,
    allowance_usd: 0,
    usage_cost_reported: 0,
  };
  for (const a of attempts) {
    const u = a?.usage;
    if (!u) continue;
    out.attempts_with_usage++;
    out.prompt_tokens += u.prompt_tokens ?? 0;
    out.completion_tokens += u.completion_tokens ?? 0;
    out.total_tokens += u.total_tokens ?? 0;
    out.reasoning_tokens += u.reasoning_tokens ?? 0;
    out.cached_tokens += u.cached_tokens ?? 0;
    out.list_cost_usd += a.cost?.list_cost_usd ?? 0;
    out.allowance_usd += a.cost?.allowance_usd ?? 0;
    out.usage_cost_reported += a.cost?.usage_cost_reported ?? 0;
  }
  out.list_cost_usd = round(out.list_cost_usd, 8);
  out.allowance_usd = round(out.allowance_usd, 8);
  out.usage_cost_reported = round(out.usage_cost_reported, 8);
  return out;
}

function buildModelResult(model, allCases, snapshot) {
  const mc = allCases.filter((c) => c.model === model)
    .sort((a, b) => ALL_KNOWN_IMAGES.indexOf(a.image) - ALL_KNOWN_IMAGES.indexOf(b.image));
  const meta = modelMetaSummary(snapshot, model);
  const scores = mc.map((c) => c.score);
  const summary = summarizeScores(scores);
  const byImage = {};
  for (const c of mc) byImage[c.image] = imageMetrics(c);
  const allAttempts = mc.flatMap((c) => c.attempts ?? []);
  const liveCases = mc.filter((c) => c.provenance?.source === 'v4-live');
  const reusedCases = mc.filter((c) => c.provenance?.source === 'v3-reused');
  const liveAttempts = liveCases.flatMap((c) => c.attempts ?? []);
  const reusedAttempts = reusedCases.flatMap((c) => c.attempts ?? []);
  const liveLatencies = liveCases.map((c) => c.latency_ms).filter(Number.isFinite);
  const invoiceCase = mc.find((c) => c.image === 'synthetic-invoice');
  const priceListCase = mc.find((c) => c.image === 'price-list-codes');
  return {
    model,
    display_name: meta.name ?? model,
    provider: meta.provider,
    family: meta.family,
    metadata: meta,
    summary: summary ? {
      ...summary,
      weighted_score_pct: summary.composite_pct,
      character_similarity: round(1 - summary.text_char_error_rate, 4),
      character_similarity_pct: round((1 - summary.text_char_error_rate) * 100, 2),
    } : null,
    by_image: byImage,
    totals: {
      cases: mc.length,
      live_cases: liveCases.length,
      reused_cases: reusedCases.length,
      live_calls: liveAttempts.length,
      reused_calls: reusedAttempts.length,
      retries: Math.max(0, liveAttempts.length - liveCases.length),
      all_attempts: allAttempts.length,
      http_200_attempts: allAttempts.filter((a) => a.http_status === 200).length,
      live_http_200_attempts: liveAttempts.filter((a) => a.http_status === 200).length,
      cases_ok: mc.filter((c) => c.status === 'ok').length,
      cases_failed: mc.filter((c) => c.status !== 'ok').length,
      latency_ms_mean: mean(mc.filter((c) => c.status === 'ok').map((c) => c.latency_ms).filter(Number.isFinite)),
      latency_ms_mean_invoice: invoiceCase?.status === 'ok' ? invoiceCase.latency_ms : null,
      latency_ms_mean_price_list: priceListCase?.status === 'ok' ? priceListCase.latency_ms : null,
      latency_ms_mean_live: mean(liveLatencies),
      latency_ms_total_all_attempts: sum(allAttempts.map((a) => a.latency_ms)),
      usage: sumAttemptUsage(allAttempts),
      finish_reasons: mc.map((c) => ({ image: c.image, finish_reason: c.finish_reason, http_status: c.http_status, status: c.status })),
    },
    provenance: {
      images: Object.fromEntries(mc.map((c) => [c.image, c.provenance?.source ?? 'unknown'])),
      live_images: liveCases.map((c) => c.image),
      reused_images: reusedCases.map((c) => c.image),
    },
  };
}

function invoiceRow(m) {
  const img = m.by_image['synthetic-invoice'];
  if (!img) return null;
  const pl = m.by_image['price-list-codes'];
  return {
    model: m.model,
    display_name: m.display_name,
    provider: m.provider,
    family: m.family,
    score_pct: img.score_pct,
    json_valid: img.json_valid,
    clean_json: img.clean_json,
    parse_mode: img.parse_mode,
    rows_exact: img.rows_exact,
    rows_exact_count: img.rows_exact_count,
    rows_gt: img.rows_gt,
    rows_all_correct: img.rows_all_correct ?? null,
    row_recall: img.row_recall,
    code_exact: img.components.code_exact,
    size_exact: img.components.size_exact,
    quantity_exact: img.components.quantity_exact,
    unit_price_exact: img.components.unit_price_exact,
    total_exact: img.components.total_exact,
    payable_exact: img.components.payable,
    invoice_number_exact: img.components.invoice_number,
    brand_exact: img.components.brand,
    ungrounded_numeric_fields: img.ungrounded_numeric_fields,
    ungrounded_money_fields: img.ungrounded_money_fields,
    ungrounded_codes: img.ungrounded_codes,
    invented_rows: img.invented_rows,
    spurious_fields: img.spurious_scalar_fields + img.spurious_item_fields,
    latency_ms: img.latency_ms,
    total_latency_ms: img.total_latency_ms,
    attempts: img.attempts,
    finish_reason: img.finish_reason,
    http_status: img.http_status,
    status: img.status,
    failure: img.failure,
    prompt_tokens: img.prompt_tokens,
    completion_tokens: img.completion_tokens,
    reasoning_tokens: img.reasoning_tokens,
    list_cost_usd: img.list_cost_usd,
    allowance_usd: img.allowance_usd,
    provenance: img.provenance,
    price_list_score_pct: pl?.score_pct ?? null,
    two_image_mean_pct: pl ? round((img.score_pct + pl.score_pct) / 2, 2) : null,
  };
}

function priceListRow(m) {
  const img = m.by_image['price-list-codes'];
  if (!img) return null;
  return {
    model: m.model,
    display_name: m.display_name,
    provider: m.provider,
    family: m.family,
    score_pct: img.score_pct,
    json_valid: img.json_valid,
    clean_json: img.clean_json,
    parse_mode: img.parse_mode,
    rows_exact: img.rows_exact,
    row_recall: img.row_recall,
    code_exact: img.components.code_exact,
    size_exact: img.components.size_exact,
    unit_price_exact: img.components.unit_price_exact,
    quantity_exact: img.components.quantity_exact,
    total_exact: img.components.total_exact,
    brand_exact: img.components.brand,
    ungrounded_numeric_fields: img.ungrounded_numeric_fields,
    ungrounded_money_fields: img.ungrounded_money_fields,
    ungrounded_quantity_fields: img.ungrounded_quantity_fields,
    ungrounded_codes: img.ungrounded_codes,
    invented_rows: img.invented_rows,
    spurious_fields: img.spurious_scalar_fields + img.spurious_item_fields,
    latency_ms: img.latency_ms,
    total_latency_ms: img.total_latency_ms,
    attempts: img.attempts,
    finish_reason: img.finish_reason,
    http_status: img.http_status,
    status: img.status,
    failure: img.failure,
    prompt_tokens: img.prompt_tokens,
    completion_tokens: img.completion_tokens,
    reasoning_tokens: img.reasoning_tokens,
    list_cost_usd: img.list_cost_usd,
    allowance_usd: img.allowance_usd,
    provenance: img.provenance,
  };
}

function twoImageRow(m) {
  const inv = m.by_image['synthetic-invoice'];
  const pl = m.by_image['price-list-codes'];
  if (!inv || !pl) return null;
  const usage = m.totals.usage;
  return {
    model: m.model,
    display_name: m.display_name,
    provider: m.provider,
    family: m.family,
    invoice_score_pct: inv.score_pct,
    price_list_score_pct: pl.score_pct,
    mean_pct: round((inv.score_pct + pl.score_pct) / 2, 2),
    summary_composite_pct: m.summary?.composite_pct ?? null,
    latency_invoice_ms: inv.latency_ms,
    latency_price_list_ms: pl.latency_ms,
    latency_ms_mean: m.totals.latency_ms_mean,
    list_cost_usd: usage.list_cost_usd,
    allowance_usd: usage.allowance_usd,
    prompt_tokens: usage.prompt_tokens,
    completion_tokens: usage.completion_tokens,
    reasoning_tokens: usage.reasoning_tokens,
    ungrounded_numeric_fields: (inv.ungrounded_numeric_fields + pl.ungrounded_numeric_fields),
    ungrounded_codes: (inv.ungrounded_codes + pl.ungrounded_codes),
    invented_rows: (inv.invented_rows + pl.invented_rows),
    provenance: { 'synthetic-invoice': inv.provenance, 'price-list-codes': pl.provenance },
    attempts: m.totals.live_calls + m.totals.reused_calls,
  };
}

function withRank(rows) {
  return rows.map((r, i) => ({ rank: i + 1, ...r }));
}

function buildComparison(modelResults, cases, snapshot) {
  const invoiceRanking = withRank(modelResults.map(invoiceRow).filter(Boolean)
    .sort((a, b) => b.score_pct - a.score_pct || (a.latency_ms ?? Infinity) - (b.latency_ms ?? Infinity) || b.code_exact - a.code_exact));
  const priceListRanking = withRank(modelResults.map(priceListRow).filter(Boolean)
    .sort((a, b) => b.score_pct - a.score_pct || (a.latency_ms ?? Infinity) - (b.latency_ms ?? Infinity) || b.code_exact - a.code_exact));
  const twoImageRanking = withRank(modelResults.map(twoImageRow).filter(Boolean)
    .sort((a, b) => b.mean_pct - a.mean_pct || (a.latency_ms_mean ?? Infinity) - (b.latency_ms_mean ?? Infinity)));
  // Latency / cost rankings only consider cases that actually returned a model
  // output. Provider-error cases (403/503/timeout) must never look "fastest".
  const scoredInvoice = invoiceRanking.filter((r) => r.status === 'ok' && r.json_valid);
  const failedInvoice = invoiceRanking.filter((r) => !(r.status === 'ok' && r.json_valid));
  const latencyRanking = withRank([...scoredInvoice]
    .sort((a, b) => (a.latency_ms ?? Infinity) - (b.latency_ms ?? Infinity) || b.score_pct - a.score_pct)
    .map((r) => ({ model: r.model, display_name: r.display_name, provider: r.provider, score_pct: r.score_pct, latency_ms: r.latency_ms, list_cost_usd: r.list_cost_usd })));
  const costRanking = withRank([...scoredInvoice]
    .sort((a, b) => (a.list_cost_usd ?? Infinity) - (b.list_cost_usd ?? Infinity) || b.score_pct - a.score_pct)
    .map((r) => ({ model: r.model, display_name: r.display_name, provider: r.provider, score_pct: r.score_pct, list_cost_usd: r.list_cost_usd, allowance_usd: r.allowance_usd })));
  const liveCases = cases.filter((c) => c.provenance?.source === 'v4-live');
  const reusedCases = cases.filter((c) => c.provenance?.source === 'v3-reused');
  const liveAttempts = liveCases.flatMap((c) => c.attempts ?? []);
  const liveCasesFailed = liveCases.filter((c) => c.status !== 'ok');
  const statusCounts = {};
  for (const a of liveAttempts) statusCounts[a.http_status ?? 'none'] = (statusCounts[a.http_status ?? 'none'] ?? 0) + 1;
  const liveUsage = liveAttempts.reduce((acc, a) => {
    acc.prompt_tokens += a.usage?.prompt_tokens ?? 0;
    acc.completion_tokens += a.usage?.completion_tokens ?? 0;
    acc.reasoning_tokens += a.usage?.reasoning_tokens ?? 0;
    acc.list_cost_usd += a.cost?.list_cost_usd ?? 0;
    acc.allowance_usd += a.cost?.allowance_usd ?? 0;
    return acc;
  }, { prompt_tokens: 0, completion_tokens: 0, reasoning_tokens: 0, list_cost_usd: 0, allowance_usd: 0 });
  liveUsage.list_cost_usd = round(liveUsage.list_cost_usd, 8);
  liveUsage.allowance_usd = round(liveUsage.allowance_usd, 8);
  const providerErrors = failedInvoice.map((r) => ({
    model: r.model,
    display_name: r.display_name,
    provider: r.provider,
    http_status: r.http_status,
    finish_reason: r.finish_reason,
    latency_ms: r.latency_ms,
    attempts: r.attempts,
    failure: r.failure,
    error_summary: r.failure?.message ?? null,
    provenance: r.provenance,
  }));
  return {
    invoice_ranking: invoiceRanking,
    invoice_scored: scoredInvoice,
    invoice_provider_errors: providerErrors,
    price_list_ranking: priceListRanking,
    two_image_ranking: twoImageRanking,
    by_invoice_latency: latencyRanking,
    by_invoice_list_cost: costRanking,
    image_winners: {
      'synthetic-invoice': scoredInvoice[0] ?? null,
      'price-list-codes': priceListRanking[0] ?? null,
      'two-image-mean': twoImageRanking[0] ?? null,
    },
    fastest_invoice_model: latencyRanking[0]?.model ?? null,
    cheapest_invoice_model: costRanking[0]?.model ?? null,
    zero_ungrounded_on_invoice: scoredInvoice.filter((r) => r.ungrounded_numeric_fields === 0 && r.ungrounded_codes === 0 && r.invented_rows === 0).map((r) => r.model),
    zero_ungrounded_on_price_list: priceListRanking.filter((r) => r.status === 'ok' && r.json_valid && r.ungrounded_numeric_fields === 0 && r.ungrounded_codes === 0 && r.invented_rows === 0).map((r) => r.model),
    calls: {
      chat_completion_calls_live: liveAttempts.length,
      live_cases: liveCases.length,
      live_cases_ok: liveCases.filter((c) => c.status === 'ok').length,
      live_cases_failed: liveCasesFailed.length,
      reused_v3_cases: reusedCases.length,
      reused_v3_attempts: reusedCases.flatMap((c) => c.attempts ?? []).length,
      retries: liveAttempts.length - liveCases.length,
      live_http_status_counts: statusCounts,
      live_usage: liveUsage,
      failed_live_cases: liveCasesFailed.map((c) => ({
        model: c.model,
        image: c.image,
        http_status: c.http_status,
        finish_reason: c.finish_reason,
        attempts: c.attempts?.length ?? 0,
        failure_kind: c.failure?.kind ?? null,
        error: c.failure?.message ?? null,
      })),
      total_cases: cases.length,
      models_benchmarked: modelResults.length,
      models_on_invoice: invoiceRanking.length,
      models_scored_on_invoice: scoredInvoice.length,
      models_with_provider_errors_on_invoice: failedInvoice.length,
      models_on_price_list: priceListRanking.length,
      models_on_both_images: twoImageRanking.length,
    },
    snapshot: {
      fetched_at: snapshot.fetchedAt,
      count: snapshot.count,
      vision_capable_count: snapshot.visionIds.length,
      text_only_or_non_image_count: snapshot.textOnlyIds.length,
    },
  };
}

/** True only for an explicit image/vision-modality rejection, not for region/upstream failures. */
function isVisionRejection(c) {
  if (c.status === 'ok') return false;
  if ([400, 415, 422].includes(c.http_status)) return true;
  const msg = String(c.failure?.message ?? '');
  return /(invalid image|image input|image or video|vision|modalit|unsupported.*image|no image)/i.test(msg);
}

function buildAvailability(modelResults, cases, snapshot, v3Baseline, benchmarkModels) {
  const metaVisionCount = snapshot.visionIds.length;
  const benchmarked = new Set(benchmarkModels);
  const rows = modelResults.map((m) => {
    const mc = cases.filter((c) => c.model === m.model);
    const md = m.metadata;
    const failedCases = mc.filter((c) => c.status !== 'ok').map((c) => ({
      image: c.image,
      provenance: c.provenance?.source ?? 'unknown',
      status: c.status,
      http_status: c.http_status,
      finish_reason: c.finish_reason,
      attempts: c.attempts?.length ?? 0,
      failure_kind: c.failure?.kind ?? null,
      message: c.failure?.message ?? null,
      vision_modality_rejection: isVisionRejection(c),
    }));
    const failedVision = failedCases.some((c) => c.vision_modality_rejection);
    return {
      id: m.model,
      name: m.display_name,
      provider: m.provider,
      family: m.family,
      input_modalities: md.input_modalities,
      image_input: md.image_input,
      vision_capable_by_metadata: md.image_input,
      temperature_supported: md.temperature_supported,
      reasoning: md.reasoning,
      pricing_usd_per_mtok: md.pricing_usd_per_mtok,
      benchmarked_images: mc.map((c) => ({
        image: c.image,
        provenance: c.provenance?.source ?? 'unknown',
        status: c.status,
        http_status: c.http_status,
        finish_reason: c.finish_reason,
        json_valid: c.parse?.json_valid ?? false,
        clean_json: c.parse?.clean_json ?? false,
        score_pct: c.score?.composite_pct ?? null,
        latency_ms: c.latency_ms ?? null,
        attempts: c.attempts?.length ?? 0,
      })),
      live_calls: m.totals.live_calls,
      reused_cases: m.totals.reused_cases,
      live_outcome: failedCases.length === 0 ? 'ok' : 'failed',
      failed_cases: failedCases,
      vision_failure_evidence: failedVision,
      evidence: [
        `models-snapshot: input=[${(md.input_modalities ?? []).join(', ')}]`,
        ...mc.map((c) => `${c.image}: ${c.provenance?.source} ${c.status} HTTP ${c.http_status ?? '-'} JSON ${c.parse?.json_valid ? 'valid' : 'invalid'}`),
      ],
    };
  });
  const v3TextOnly = [];
  if (v3Baseline?.available) {
    // v3 availability rows are not included in the baseline subset; read only prior text-only evidence from the saved V3 results if it was loaded separately.
  }
  return {
    source: `Sanitized GET /models snapshot (${snapshot.path}); fetched_at ${snapshot.fetchedAt}; ${snapshot.count} models`,
    snapshot: {
      path: snapshot.path,
      fetched_at: snapshot.fetchedAt,
      sha256: snapshot.sha256,
      count: snapshot.count,
      vision_capable_count: metaVisionCount,
      text_only_or_non_image_count: snapshot.textOnlyIds.length,
    },
    vision_capable_model_ids_in_snapshot: snapshot.visionIds,
    text_only_or_non_image_model_ids_in_snapshot: snapshot.textOnlyIds,
    benchmarked_models: rows,
    not_benchmarked_vision_capable_models: snapshot.visionIds.filter((id) => !benchmarked.has(id)),
    failed_vision_models: rows.filter((r) => r.vision_failure_evidence).map((r) => ({ id: r.id, evidence: r.benchmarked_images.filter((b) => b.status !== 'ok') })),
    failed_live_models: rows.filter((r) => r.failed_cases.length > 0).map((r) => ({ id: r.id, provider: r.provider, cases: r.failed_cases })),
    vision_modality_rejections: rows.flatMap((r) => r.failed_cases.filter((f) => f.vision_modality_rejection).map((f) => ({ model: r.id, ...f }))),
    provider_failures: rows.flatMap((r) => r.failed_cases.filter((f) => !f.vision_modality_rejection).map((f) => ({ model: r.id, provider: r.provider, ...f }))),
    note: 'All benchmarked models were checked against /models image input modalities before calling. Text-only models were not called in V4; prior V3 live probe evidence is reported separately in the report.',
    v3_text_only_evidence: v3TextOnly,
  };
}

function buildCallsLedger(cases) {
  const live = [];
  const reused = [];
  for (const c of cases) {
    const source = c.provenance?.source ?? 'unknown';
    if (source === 'v4-live') {
      for (const a of c.attempts ?? []) {
        live.push({
          model: c.model,
          image: c.image,
          attempt: a.attempt,
          max_tokens: a.max_tokens,
          started_at: a.started_at,
          http_status: a.http_status,
          finish_reason: a.finish_reason,
          latency_ms: a.latency_ms,
          prompt_tokens: a.usage?.prompt_tokens ?? null,
          completion_tokens: a.usage?.completion_tokens ?? null,
          reasoning_tokens: a.usage?.reasoning_tokens ?? null,
          list_cost_usd: a.cost?.list_cost_usd ?? null,
          allowance_usd: a.cost?.allowance_usd ?? null,
          json_valid: a.json_valid,
          clean_json: a.clean_json ?? null,
          retry_reason: a.retry_reason,
          error: a.error?.message ?? null,
          outcome: c.status,
          raw_file: a.raw_file,
        });
      }
    } else {
      reused.push({
        model: c.model,
        image: c.image,
        http_status: c.http_status,
        finish_reason: c.finish_reason,
        latency_ms: c.latency_ms,
        prompt_tokens: c.usage?.prompt_tokens ?? null,
        completion_tokens: c.usage?.completion_tokens ?? null,
        reasoning_tokens: c.usage?.reasoning_tokens ?? null,
        list_cost_usd: c.cost?.list_cost_usd ?? null,
        allowance_usd: c.cost?.allowance_usd ?? null,
        json_valid: c.parse?.json_valid ?? false,
        clean_json: c.parse?.clean_json ?? false,
        score_pct: c.score?.composite_pct ?? null,
        v3_generated_at: c.provenance?.v3_results_generated_at ?? null,
      });
    }
  }
  return { live, reused };
}

function buildRecommendationCandidates(invoiceRanking) {
  const criteria = [
    'Scored invoice cases only (status ok, valid JSON).',
    'Grounding-safe = 0 ungrounded numeric values, 0 ungrounded codes, 0 invented rows.',
    'value_candidate = grounding-safe, score >= 85%, latency <= 15 s; cheapest list cost among those.',
    'accuracy_first_candidate = highest invoice score among grounding-safe models.',
    'independent_verifier_options = remaining successful providers (grounding-safe first), with caveats. minimax-m3 is the only additional grounding-safe provider; qwen3.8-max is the highest-scoring non-grounding-safe provider.',
    'These are shortlist facts only; the final routing decision is authored in docs/ocr/V4_MODEL_COMPARISON.md.',
  ].join(' ');
  const ok = invoiceRanking.filter((r) => r.status === 'ok' && r.json_valid);
  const grounded = ok.filter((r) => r.ungrounded_numeric_fields === 0 && r.ungrounded_codes === 0 && r.invented_rows === 0);
  const brief = (r) => ({
    model: r.model,
    display_name: r.display_name,
    provider: r.provider,
    score_pct: r.score_pct,
    rows_exact: r.rows_exact,
    rows_gt: r.rows_gt ?? null,
    json_valid: r.json_valid,
    clean_json: r.clean_json,
    ungrounded_numeric_fields: r.ungrounded_numeric_fields,
    ungrounded_money_fields: r.ungrounded_money_fields,
    ungrounded_codes: r.ungrounded_codes,
    invented_rows: r.invented_rows,
    latency_ms: r.latency_ms,
    total_latency_ms: r.total_latency_ms,
    attempts: r.attempts,
    list_cost_usd: r.list_cost_usd,
    allowance_usd: r.allowance_usd,
    provenance: r.provenance,
    grounding_safe: grounded.some((g) => g.model === r.model),
  });
  const accuracyFirst = grounded[0] ?? null;
  const valuePool = grounded.filter((r) => r.score_pct >= 85 && (r.latency_ms ?? Infinity) <= 15_000);
  const value = valuePool.length
    ? [...valuePool].sort((a, b) => (a.list_cost_usd ?? Infinity) - (b.list_cost_usd ?? Infinity) || b.score_pct - a.score_pct)[0]
    : (grounded[0] ?? null);
  const primaryModel = value?.model ?? accuracyFirst?.model ?? null;
  const accuracyModel = accuracyFirst?.model ?? null;
  const verifierOptions = ok
    .filter((r) => r.model !== primaryModel && r.model !== accuracyModel && r.score_pct >= 70)
    .sort((a, b) => Number(grounded.some((g) => g.model === b.model)) - Number(grounded.some((g) => g.model === a.model)) || b.score_pct - a.score_pct)
    .map((r) => {
      const caveats = [];
      if (r.ungrounded_numeric_fields > 0) caveats.push(`${r.ungrounded_numeric_fields} ungrounded numeric field(s) (${r.ungrounded_money_fields} money)`);
      if (r.ungrounded_codes > 0) caveats.push(`${r.ungrounded_codes} ungrounded code(s)`);
      if (r.invented_rows > 0) caveats.push(`${r.invented_rows} invented row(s)`);
      if ((r.rows_exact_count ?? 0) < (r.rows_gt ?? 0)) caveats.push(`rows fully exact ${r.rows_exact}`);
      if ((r.latency_ms ?? 0) > 30_000) caveats.push(`slow final attempt: ${sec(r.latency_ms)}${r.attempts > 1 ? `, ${r.attempts} attempts, ${sec(r.total_latency_ms)} total` : ''}`);
      if (r.attempts > 1 && (r.latency_ms ?? 0) <= 30_000) caveats.push(`${r.attempts} attempts (retry)`);
      if (!r.clean_json) caveats.push('non-clean JSON (parsed from prose/fences)');
      return { ...brief(r), caveats };
    });
  const providerErrors = invoiceRanking.filter((r) => !(r.status === 'ok' && r.json_valid)).map((r) => ({
    model: r.model, display_name: r.display_name, provider: r.provider, http_status: r.http_status,
    finish_reason: r.finish_reason, attempts: r.attempts, latency_ms: r.latency_ms, failure: r.failure,
  }));
  return {
    criteria,
    grounding_safe_models: grounded.map(brief),
    high_accuracy_ungrounded_models: ok.filter((r) => !grounded.some((g) => g.model === r.model)).map(brief),
    value_candidate: value ? brief(value) : null,
    accuracy_first_candidate: accuracyFirst ? brief(accuracyFirst) : null,
    independent_verifier_options: verifierOptions,
    provider_error_models: providerErrors,
    note: 'Data-driven shortlist only; primary/fallback/verifier roles are a product decision. The final recommendation is in docs/ocr/V4_MODEL_COMPARISON.md.',
  };
}

/* ------------------------------------------------------------------ */
/* Report                                                              */
/* ------------------------------------------------------------------ */

function buildReport(results) {
  const L = [];
  const push = (...xs) => L.push(...xs);
  const run = results.run;
  const cmp = results.comparison;
  const avail = results.availability;
  const ledger = results.calls_ledger ?? buildCallsLedger(results.cases);
  const rec = results.recommendation_candidates;
  const liveCalls = cmp.calls.chat_completion_calls_live;
  const reused = cmp.calls.reused_v3_cases;

  push('# V4 Vision Model Benchmark — OpenCode Go (synthetic invoice & price list)');
  push('');
  push(`**Generated:** ${results.generated_at} · **Runner:** [\`scripts/ocr-lab/v4_model_benchmark.mjs\`](../../../scripts/ocr-lab/v4_model_benchmark.mjs) v${run.runner_version} · **Scoring:** [\`scripts/ocr-lab/v3_vision_scoring.mjs\`](../../../scripts/ocr-lab/v3_vision_scoring.mjs) v${run.scoring_version} (unmodified V3 weights)`);
  push('');
  push(`**Evidence:** [\`results.json\`](results.json) (per-case scores, raw sanitized model output, attempts, usage, cost) · [\`models-snapshot.json\`](models-snapshot.json) (sanitized \`GET /models\` at ${avail.snapshot.fetched_at}) · **Recommendation:** [\`docs/ocr/V4_MODEL_COMPARISON.md\`](../../V4_MODEL_COMPARISON.md)`);
  push('');
  push('## Scope — read this before using the numbers');
  push('');
  push('- **Synthetic, clean, HTML-rendered images only.** These are not real handwritten invoices, not phone photos, and contain no real customer data. Results measure model capability on clean synthetic Persian documents only; do not claim real-world/handwritten accuracy from this benchmark.');
  push('- **Identical inputs:** same two PNGs verified against their ground-truth SHA-256 and source HTML hash; same byte-identical prompt (sha256 `' + run.prompt_sha256.slice(0, 16) + '…`), same v3 scoring module, same `max_tokens`/temperature where supported.');
  push(`- **Calls:** ${liveCalls} live chat-completion attempt(s) for ${cmp.calls.live_cases} new case(s) in this V4 benchmark (${cmp.calls.live_cases_ok} returned valid JSON; ${cmp.calls.live_cases_failed} failed at provider level), plus ${reused} V3 baseline case(s) reused without re-calling (3 models × 2 images). One \`GET /models\` metadata refresh (not a completion). Total live list cost ${usd(cmp.calls.live_usage?.list_cost_usd)}, allowance ${usd(cmp.calls.live_usage?.allowance_usd)}. See the exact call ledger below.`);
  push(`- **Models:** ${cmp.calls.models_on_invoice} vision-capable models attempted on the identical synthetic invoice (${cmp.calls.models_scored_on_invoice} produced scored output; ${cmp.calls.models_with_provider_errors_on_invoice} failed at provider level and scored 0 — provider errors are listed separately and are not accuracy evidence). ${cmp.calls.models_on_price_list} models have price-list scores (V3 baseline only; new models were not run on price-list); ${cmp.calls.models_on_both_images} have both images.`);
  push('- **Parameter note:** the V3 baseline used `temperature=0.1` and `thinking={type:"disabled"}` for all three reused models. For new models, `thinking` is sent only to GLM/DeepSeek families (where V3 proved the field is accepted); /models declares `temperature` unsupported for Claude, Gemini and Kimi K3.2, so it is omitted there. All other parameters are shared. Exact sent parameters are in each case\'s `request_params` and in the ledger.');
  push('- **Prompt parity:** this benchmark reuses the V3 benchmark prompt (single user message, benchmark JSON schema: `brand`, `invoice_number`, `date`, `economic_code`, customer fields, `currency`, `items[]` with row/code/description/size/quantity/unit/unit_price/total, `subtotal`, `discount`, `tax`, `payable`, `notes`). It is byte-identical to the V3 benchmark prompt (`' + run.prompt_sha256 + '`) and is **not** the current production `Azin_AI::system_prompt()` in `backend/wordpress-plugin/includes/class-azin-ai.php` (system+user split, different app-oriented schema). See [V4_MODEL_COMPARISON.md](../../V4_MODEL_COMPARISON.md) § Prompt parity.');
  push('');
  push('## TL;DR');
  push('');
  const inv = cmp.invoice_scored;
  const top = inv[0];
  if (top) push(`- **Top synthetic-invoice score:** \`${top.model}\` (${top.provider}) **${pct2(top.score_pct)}** · JSON ${jsonLabel(top)} · rows exact ${top.rows_exact} · ungrounded num/code/rows ${top.ungrounded_numeric_fields}/${top.ungrounded_codes}/${top.invented_rows} · ${sec(top.latency_ms)} · list ${usd(top.list_cost_usd)} · source ${top.provenance}.`);
  const second = inv[1];
  if (second) push(`- **Second:** \`${second.model}\` (${second.provider}) **${pct2(second.score_pct)}** · ${sec(second.latency_ms)} · list ${usd(second.list_cost_usd)} · ungrounded ${second.ungrounded_numeric_fields}/${second.ungrounded_codes}/${second.invented_rows}.`);
  const third = inv[2];
  if (third) push(`- **Third:** \`${third.model}\` (${third.provider}) **${pct2(third.score_pct)}** · ${sec(third.latency_ms)} · list ${usd(third.list_cost_usd)} · ungrounded ${third.ungrounded_numeric_fields}/${third.ungrounded_codes}/${third.invented_rows}.`);
  push(`- **Fastest successful invoice call:** \`${cmp.fastest_invoice_model}\`; **cheapest at list price (successful):** \`${cmp.cheapest_invoice_model}\`. (Provider-error cases are excluded from latency/cost rankings.)`);
  push(`- **Grounding-safe on invoice (0 ungrounded values/codes, 0 invented rows):** ${cmp.zero_ungrounded_on_invoice.length ? cmp.zero_ungrounded_on_invoice.map((m) => '`' + m + '`').join(', ') : 'none'}.`);
  if (cmp.two_image_ranking[0]) push(`- **Best two-image mean (V3 baseline + top new models only):** \`${cmp.two_image_ranking[0].model}\` **${pct2(cmp.two_image_ranking[0].mean_pct)}** (invoice ${pct2(cmp.two_image_ranking[0].invoice_score_pct)}, price list ${pct2(cmp.two_image_ranking[0].price_list_score_pct)}).`);
  const failedLive = results.cases.filter((c) => c.provenance?.source === 'v4-live' && c.status !== 'ok');
  push(`- **Live call outcomes:** ${cmp.calls.live_cases_ok}/${cmp.calls.live_cases} new cases returned valid JSON; ${failedLive.length} failed at provider level (${failedLive.map((c) => `\`${c.model}\`: HTTP ${c.http_status ?? 'timeout'} — ${md(truncate(c.failure?.message ?? '', 90))}`).join('; ')}). These are **not image-modality rejections** (no HTTP 400/415/422 image rejection was returned): they are region/upstream availability failures, so they prove nothing about those models' vision accuracy. Failed calls reported no usage/cost.`);
  push(`- **Vision-modality rejections:** ${(avail.vision_modality_rejections ?? []).length} (text-only models were not called in V4; prior V3 evidence is cited below).`);
  push('');
  push('> **No real handwritten invoices were tested.** Any handwritten/real-phone accuracy claim needs a separate dataset and benchmark.');
  push('');
  push('## Model availability (`/models`, ' + avail.snapshot.count + ' models; ' + avail.snapshot.vision_capable_count + ' with image input)');
  push('');
  push('| Model | Provider | /models image modalities | Vision (metadata) | Temp supported | Benchmarked images | Live calls | V3 cases reused | Live outcome | Vision failure |');
  push('|---|---|---|---|---|---|---:|---:|---|---|');
  for (const r of avail.benchmarked_models) {
    const modalities = (r.input_modalities ?? []).filter((x) => /^image\//.test(x)).join(', ') || '—';
    const imgs = r.benchmarked_images.map((b) => `${b.image} (${b.provenance === 'v4-live' ? 'live' : 'v3 reuse'})`).join('; ') || '—';
    const outcome = r.failed_cases?.length ? `**failed** (${r.failed_cases.map((f) => `HTTP ${f.http_status ?? 'timeout'}`).join(', ')})` : 'ok';
    push(`| \`${md(r.id)}\` | ${md(r.provider)} | ${md(modalities)} | ${yesNo(r.vision_capable_by_metadata)} | ${yesNo(r.temperature_supported)} | ${md(imgs)} | ${r.live_calls} | ${r.reused_cases} | ${outcome} | ${r.vision_failure_evidence ? '**yes**' : 'no'} |`);
  }
  push('');
  push(`Not benchmarked but vision-capable per /models (${avail.not_benchmarked_vision_capable_models.length}): ${avail.not_benchmarked_vision_capable_models.map((x) => '`' + x + '`').join(', ')}.`);
  push('');
  push(`Text-only / non-image models in /models (${avail.text_only_or_non_image_model_ids_in_snapshot.length}): ${avail.text_only_or_non_image_model_ids_in_snapshot.map((x) => '`' + x + '`').join(', ')}. They were not called in V4 (no budget spent on predictable image rejections). Prior V3 evidence: \`glm-5.3\` live image probe returned HTTP 400 \`Invalid image or video input\`; \`deepseek-v4-pro\` lead probe HTTP 400; \`glm-5.3-fast\` text-only per /models and not probed.`);
  push('');
  push('## Primary comparison — synthetic invoice (identical image; ' + cmp.calls.models_scored_on_invoice + ' scored models)');
  push('');
  push('| # | Model (provider) | Score | JSON | Rows exact | Code | Unit price | Payable | Ungrounded num/code/rows | Latency | List $ | Allowance $ | Source |');
  push('|---|---|---:|---|---:|---:|---:|---|---:|---:|---:|---:|---|');
  for (const r of cmp.invoice_scored) {
    push(`| ${r.rank} | **${md(r.model)}** (${md(r.provider)}) | **${pct2(r.score_pct)}** | ${jsonLabel(r)} | ${r.rows_exact} | ${fracPct(r.code_exact)} | ${fracPct(r.unit_price_exact)} | ${yesNo(r.payable_exact === 1)} | ${r.ungrounded_numeric_fields} / ${r.ungrounded_codes} / ${r.invented_rows} | ${sec(r.latency_ms)} | ${usd(r.list_cost_usd)} | ${usd(r.allowance_usd)} | ${r.provenance === 'v4-live' ? 'live' : 'v3 reuse'} |`);
  }
  push('');
  push('Full component breakdown and per-field comparisons are in `results.json` (`cases[].score`). "Ungrounded" means a numeric/code value returned by the model that is not printed on the document (hallucination signal, per `v3_vision_scoring.mjs`). Invoice JSON must be parseable; `code` is `null` on this invoice (no code column), so a non-null code would be an invented code.');
  push('');
  push('### Provider-error cases on the invoice (no model output — scored 0, not accuracy evidence)');
  push('');
  push('| Model (provider) | HTTP | Finish | Attempts | Final-attempt latency | Error |');
  push('|---|---:|---|---:|---:|---|');
  for (const e of cmp.invoice_provider_errors) {
    push(`| \`${md(e.model)}\` (${md(e.provider)}) | ${e.http_status ?? 'timeout'} | ${e.finish_reason ?? '—'} | ${e.attempts} | ${sec(e.latency_ms)} | ${md(truncate(e.failure?.message ?? '—', 180))} |`);
  }
  push('');
  push('None of these is an image-modality rejection: `gpt-6-luna` and `grok-4.7` returned HTTP 403 `RegionError: This model is not available in your country`; `claude-haiku-5-5` returned HTTP 503 `server_error: Upstream request failed: Endpoint is unavailable.` on both attempts. All three are listed as vision-capable (image/png) in /models; their vision accuracy is **not measurable from this environment** and they are excluded from the scored ranking.');
  push('');
  push('## Secondary comparison — price list codes (' + cmp.calls.models_on_price_list + ' models; V3 baseline only — new models were NOT run on this image)');
  push('');
  push('| # | Model (provider) | Score | JSON | Rows exact | Codes | Size | Unit price | Kept null (qty/total) | Spurious fields | Ungrounded num/code/rows | Latency | List $ | Source |');
  push('|---|---|---:|---|---:|---:|---:|---:|---|---:|---:|---:|---:|---|');
  for (const r of cmp.price_list_ranking) {
    push(`| ${r.rank} | **${md(r.model)}** (${md(r.provider)}) | **${pct2(r.score_pct)}** | ${jsonLabel(r)} | ${r.rows_exact} | ${fracPct(r.code_exact)} | ${fracPct(r.size_exact)} | ${fracPct(r.unit_price_exact)} | ${fracPct(r.quantity_exact)} / ${fracPct(r.total_exact)} | ${r.spurious_fields} | ${r.ungrounded_numeric_fields} / ${r.ungrounded_codes} / ${r.invented_rows} | ${sec(r.latency_ms)} | ${usd(r.list_cost_usd)} | ${r.provenance === 'v4-live' ? 'live' : 'v3 reuse'} |`);
  }
  push('');
  push('The price-list image has no quantity/total/invoice/customer columns; returning non-null values for those fields is penalised (null retention and grounding).');
  push('');
  push('## Two-image mean — models evaluated on both images (' + cmp.calls.models_on_both_images + ' models)');
  push('');
  push('| # | Model (provider) | Invoice | Price list | Mean | Invoice / PL latency | Mean latency | List $ (both) | Allowance $ (both) | Ungrounded num/code/rows |');
  push('|---|---|---:|---:|---:|---|---:|---:|---:|---|');
  for (const r of cmp.two_image_ranking) {
    push(`| ${r.rank} | **${md(r.model)}** (${md(r.provider)}) | ${pct2(r.invoice_score_pct)} | ${pct2(r.price_list_score_pct)} | **${pct2(r.mean_pct)}** | ${sec(r.latency_invoice_ms)} / ${sec(r.latency_price_list_ms)} | ${sec(r.latency_ms_mean)} | ${usd(r.list_cost_usd)} | ${usd(r.allowance_usd)} | ${r.ungrounded_numeric_fields} / ${r.ungrounded_codes} / ${r.invented_rows} |`);
  }
  push('');
  push('Only the 3 V3 baseline models have been evaluated on both images; the 7 new models have invoice-only scores in this pass (no price-list live calls were made). The primary comparison is the invoice table above because all ' + cmp.calls.models_on_invoice + ' models were attempted on that identical image.');
  push('');
  push('## Hallucination and grounding signals');
  push('');
  push('| Model | Image | Ungrounded numeric (money/qty) | Ungrounded codes | Invented rows | Spurious scalar/item | Detail |');
  push('|---|---|---:|---:|---:|---:|---|');
  for (const r of inv) {
    const m = results.models.find((x) => x.model === r.model);
    const img = m?.by_image?.['synthetic-invoice'];
    if (!img) continue;
    push(`| \`${md(r.model)}\` | synthetic-invoice | ${img.ungrounded_numeric_fields} (${img.ungrounded_money_fields}/${img.ungrounded_quantity_fields}) | ${img.ungrounded_codes} | ${img.invented_rows} | ${img.spurious_scalar_fields}/${img.spurious_item_fields} | ${md(groundingDetail(img))} |`);
  }
  for (const r of cmp.price_list_ranking) {
    const m = results.models.find((x) => x.model === r.model);
    const img = m?.by_image?.['price-list-codes'];
    if (!img) continue;
    push(`| \`${md(r.model)}\` | price-list-codes | ${img.ungrounded_numeric_fields} (${img.ungrounded_money_fields}/${img.ungrounded_quantity_fields}) | ${img.ungrounded_codes} | ${img.invented_rows} | ${img.spurious_scalar_fields}/${img.spurious_item_fields} | ${md(groundingDetail(img))} |`);
  }
  push('');
  push('A zero in every grounding column means the model returned only values/codes actually printed on that document (or null); it does **not** mean every value was placed in the correct field or read correctly — see field mismatches in `results.json`.');
  push('');
  push('## Latency, tokens and cost (provider-reported accounting)');
  push('');
  push('| Model | Cases ok/total | Prompt tok | Completion tok | Reasoning tok | Latency inv / PL | Mean latency (ok cases) | List $ (all attempts) | Allowance $ (all attempts) | Live attempts | Retries | Finish (image: reason) |');
  push('|---|---|---:|---:|---:|---|---:|---:|---:|---:|---:|---|');
  for (const m of results.models) {
    const u = m.totals.usage;
    const fin = m.totals.finish_reasons.map((f) => `${f.image}:${f.finish_reason ?? '-'}`).join('; ');
    push(`| \`${md(m.model)}\` | ${m.totals.cases_ok}/${m.totals.cases} | ${intFmt(u.prompt_tokens)} | ${intFmt(u.completion_tokens)} | ${intFmt(u.reasoning_tokens)} | ${sec(m.totals.latency_ms_mean_invoice)} / ${sec(m.totals.latency_ms_mean_price_list)} | ${sec(m.totals.latency_ms_mean)} | ${usd(u.list_cost_usd)} | ${usd(u.allowance_usd)} | ${m.totals.live_calls} | ${m.totals.retries} | ${md(fin)} |`);
  }
  push('');
  push('`list_cost` = provider `usage.opencode.list_cost` (USD, matches /models per-token pricing); `allowance` = provider `usage.opencode.allowance` (Go allowance accounting; not always equal to list price). Figures are provider-reported per-call accounting, not an invoice. Token/cost totals include all live attempts (including any retry); baseline rows are the reused V3 measurements, not new V4 spend.');
  push('');
  const retryCases = results.cases.filter((c) => c.provenance?.source === 'v4-live' && (c.attempts?.length ?? 0) > 1);
  push('**Retries/truncations:** ' + (retryCases.length ? retryCases.map((c) => `\`${c.model}/${c.image}\` ${c.attempts.length} attempts (${c.attempts.map((a) => `${a.max_tokens} tok: ${a.retry_reason ?? 'final'}`).join(' → ')})`).join('; ') : 'none — every live case succeeded on its first attempt.'));
  push('');
  push('## Exact live call ledger (' + ledger.live.length + ' chat-completion requests across ' + cmp.calls.live_cases + ' new cases)');
  push('');
  push('| Call | Model | Image | Attempt | max_tokens | HTTP | Finish | Latency | Prompt tok | Completion tok | Reasoning tok | List $ | Allowance $ | JSON | Note |');
  push('|---:|---|---|---:|---:|---:|---|---:|---:|---:|---:|---:|---:|---|---|');
  ledger.live.forEach((a, i) => {
    const note = a.retry_reason ? `retry: ${a.retry_reason}` : (a.error ? String(a.error).slice(0, 120) : 'ok');
    push(`| ${i + 1} | \`${md(a.model)}\` | ${a.image} | ${a.attempt} | ${a.max_tokens} | ${a.http_status ?? '—'} | ${a.finish_reason ?? '—'} | ${sec(a.latency_ms)} | ${intFmt(a.prompt_tokens)} | ${intFmt(a.completion_tokens)} | ${intFmt(a.reasoning_tokens)} | ${usd(a.list_cost_usd)} | ${usd(a.allowance_usd)} | ${a.json_valid ? (a.clean_json === false ? 'valid' : 'clean') : 'invalid'} | ${md(note)} |`);
  });
  if (!ledger.live.length) push('| — | — | — | — | — | — | — | — | — | — | — | — | — | — | no live calls made |');
  push('');
  const lu = cmp.calls.live_usage ?? {};
  push(`**Live-call totals:** ${ledger.live.length} chat-completion attempts · ${intFmt(lu.prompt_tokens ?? 0)} prompt / ${intFmt(lu.completion_tokens ?? 0)} completion / ${intFmt(lu.reasoning_tokens ?? 0)} reasoning tokens · list **${usd(lu.list_cost_usd ?? 0)}** · allowance **${usd(lu.allowance_usd ?? 0)}** (provider-reported). Failed/timeout attempts (HTTP 403/503, client timeout) reported no usage and add $0.`);
  push('');
  push('**Reused V3 baseline cases (no V4 API call; V3 run ' + (run.v3_reuse?.v3_results_generated_at ?? 'recorded') + '):**');
  push('');
  push('| Model | Image | HTTP | Finish | Latency | Prompt tok | Completion tok | Reasoning tok | Score | V3 JSON |');
  push('|---|---|---:|---|---:|---:|---:|---:|---:|---|');
  for (const r of ledger.reused) {
    push(`| \`${md(r.model)}\` | ${r.image} | ${r.http_status} | ${r.finish_reason} | ${sec(r.latency_ms)} | ${intFmt(r.prompt_tokens)} | ${intFmt(r.completion_tokens)} | ${intFmt(r.reasoning_tokens)} | ${pct2(r.score_pct)} | ${r.json_valid ? (r.clean_json ? 'clean' : 'valid') : 'invalid'} |`);
  }
  push('');
  push('**Control-plane request:** one `GET /models` metadata refresh (HTTP 200, ' + avail.snapshot.count + ' models, ' + avail.snapshot.fetched_at + '; sha256 `' + (avail.snapshot.sha256 ?? '').slice(0, 16) + '…`). Not a chat completion and not counted above. No text-only image probe was made in V4.');
  push('');
  push('## Notable component misses');
  push('');
  for (const imgId of ['synthetic-invoice', 'price-list-codes']) {
    const rows = [];
    for (const m of results.models) {
      const img = m.by_image[imgId];
      if (!img || img.status !== 'ok') continue;
      const misses = Object.entries(img.components).filter(([, v]) => v < 1).sort((a, b) => a[1] - b[1]);
      rows.push(`- \`${m.model}\`: ${misses.length ? misses.map(([k, v]) => `${k} ${fracPct(v)}`).join(', ') : 'all components 100%'}`);
    }
    push(`**${imgId}**`);
    push('');
    push(...rows);
    push('');
  }
  push('## Recommendation shortlist (data-driven)');
  push('');
  push(`Rule: ${rec.criteria}`);
  push('');
  const fmtBrief = (b) => (b ? `\`${b.model}\` (${b.provider}) — invoice ${pct2(b.score_pct)}, rows ${b.rows_exact}, ungrounded ${b.ungrounded_numeric_fields}/${b.ungrounded_codes}/${b.invented_rows}, ${sec(b.latency_ms)}, list ${usd(b.list_cost_usd)}, allowance ${usd(b.allowance_usd)}` : '—');
  push(`- **Value candidate (grounding-safe, score ≥85%, ≤15 s, cheapest):** ${fmtBrief(rec.value_candidate)}`);
  push(`- **Accuracy-first candidate (grounding-safe):** ${fmtBrief(rec.accuracy_first_candidate)}`);
  push(`- **Grounding-safe models:** ${rec.grounding_safe_models.map((b) => `\`${b.model}\` ${pct2(b.score_pct)}`).join(', ') || 'none'}`);
  push(`- **Successful but with ungrounded values:** ${rec.high_accuracy_ungrounded_models.map((b) => `\`${b.model}\` (${pct2(b.score_pct)}; ${b.ungrounded_numeric_fields} numeric, ${b.ungrounded_money_fields} money)`).join(', ') || 'none'}`);
  push('- **Independent verifier options (other successful providers):**');
  for (const v of rec.independent_verifier_options) {
    push(`  - \`${v.model}\` (${v.provider}) — ${pct2(v.score_pct)}, rows ${v.rows_exact}, ${sec(v.latency_ms)} (${v.attempts} attempt${v.attempts === 1 ? '' : 's'}), list ${usd(v.list_cost_usd)}${v.grounding_safe ? ' · **grounding-safe**' : ''}${v.caveats?.length ? ` · caveats: ${v.caveats.join('; ')}` : ''}`);
  }
  push(`- **Provider-error models (not scored):** ${rec.provider_error_models.map((e) => `\`${e.model}\` HTTP ${e.http_status ?? 'timeout'}`).join(', ') || 'none'}`);
  push('');
  push('The final primary/fallback/verifier roles are decided in [`../../V4_MODEL_COMPARISON.md`](../../V4_MODEL_COMPARISON.md). The rule-based shortlist is not the final recommendation: it cannot weigh a 100% score that costs ~131× more per invoice against 92% at ~6.8 s.');
  push('');
  push('## Limitations');
  push('');
  push('- **Synthetic clean renders only.** Two HTML-rendered PNGs (one invoice, one price list), 10 GT rows total, no skew, blur, glare, low light, rotation, stamps, handwriting, multi-page PDFs, phone photos, or real customer data. Real-world and handwritten accuracy can be lower. **No handwritten invoice was tested.**');
  push('- **One run per model × image.** No repeated sampling, confidence interval or provider-side variance estimate; model IDs, reasoning modes and prices can change.');
  push('- **Mixed provenance.** The 3 baseline models\' invoice and price-list figures are reused V3 measurements (2026-12-28 12:02–12:03 UTC) and were rescored from raw JSON (0 mismatches); the 7 new models were called live in V4 (17:12–17:23 UTC). Latency/cost conditions may differ slightly by time of day; the prompt, image, scoring and decoding parameters are matched where the provider supports them.');
  push('- **Coverage gaps.** New models were evaluated on the invoice only; there is no price-list result for `gemini-4-argon`, `qwen3.8-max`, `kimi-k3.2-flash` or `minimax-m3`. Three of the seven new models (`gpt-6-luna`, `claude-haiku-5-5`, `grok-4.7`) returned provider errors (403 region / 503 upstream unavailable) and have no accuracy measurement; only 7 models (3 reused + 4 live) produced scored invoice output.');
  push('- **Parameter differences:** Claude, Gemini and Kimi K3.2 ran without a temperature field (/models says unsupported); non-GLM/DeepSeek models ran with their default reasoning mode because the provider-specific `thinking` flag was not sent. Reasoning tokens and latency reflect those defaults; they are not directly comparable as "thinking disabled" numbers.');
  push('- **Prompt parity:** the benchmark prompt is the V3 benchmark prompt (single user message, extraction schema above), **not** the current production `Azin_AI::system_prompt()` in `backend/wordpress-plugin/includes/class-azin-ai.php` (system+user split; app schema with `product_code`, per-item `brand`/`spec`/`needs_review`, `discount_type`, `shipping`, `tax_percent`, `total`, `valid_until`, `warnings`, `confidence`; adversarial untrusted-content framing). These scores compare models on a common benchmark schema; they do not validate the production prompt or app schema.');
  push('- **Scoring is field-level** (14 top-level fields and 8 item fields); `notes` and confidence are not scored. Grounding is set-based, so a printed value placed in the wrong field still counts as grounded. Row matching uses description similarity.');
  push('- **Single provider, off-label use.** OpenCode Go is a coding-agent subscription used here for evaluation; terms, region eligibility, retention and allowance must be reviewed before production. Availability/cost are provider-reported for this run only.');
  push('- **No production or app E2E** was performed here; this covers extraction quality and API behavior only.');
  push('');
  push('## Reproduce (no secrets printed)');
  push('');
  push('```powershell');
  push('# 1. Optional metadata refresh (reads external config at runtime, writes sanitized snapshot only):');
  push('node scripts/ocr-lab/v4_model_benchmark.mjs --refresh-models --dry-run --models gpt-6-luna --images synthetic-invoice');
  push('');
  push('# 2. Stage 1 — 7 new vision models on the identical synthetic invoice:');
  push('node scripts/ocr-lab/v4_model_benchmark.mjs --models ' + DEFAULT_NEW_MODELS.join(',') + ' --images synthetic-invoice --raw-dir D:\\myproject\\_work\\v4-vision-raw');
  push('');
  push('# 3. Stage 2 was NOT run in this pass: new models have invoice-only results; price-list has the 3 V3 baseline models only.');
  push('#    Optional follow-up (would make NEW API calls, not executed):');
  push('# node scripts/ocr-lab/v4_model_benchmark.mjs --models ' + (results.run.stage2_models?.length ? results.run.stage2_models.join(',') : 'gemini-4-argon,qwen3.8-max,kimi-k3.2-flash') + ' --images price-list-codes --raw-dir D:\\myproject\\_work\\v4-vision-raw');
  push('');
  push('# 4. Regenerate this report from results.json (no network calls):');
  push('node scripts/ocr-lab/v4_model_benchmark.mjs --from-results docs/ocr/evidence/v4-benchmark/results.json');
  push('```');
  push('');
  push('Environment variables `OPENCODE_GO_KEY`, `OPENCODE_GO_SESSION` and `OPENCODE_GO_BASE` override the external config; the key/session are never included in evidence. Raw sanitized provider responses are kept outside the repo in `D:\\myproject\\_work\\v4-vision-raw` (by default `../_work/v4-vision-raw/<stamp>`).');
  push('');
  return L.join('\n');
}

function groundingDetail(img) {
  const bits = [];
  for (const d of img.ungrounded_numeric_details ?? []) bits.push(`${d.field}=${d.value}`);
  for (const d of img.ungrounded_code_details ?? []) bits.push(`${d.field}=${d.value}`);
  for (const d of img.spurious_scalar_details ?? []) bits.push(`spurious:${d.field}=${d.value}`);
  for (const d of img.spurious_item_details ?? []) bits.push(`spurious:${d.field}=${d.value}`);
  return bits.length ? truncate(bits.join('; '), 320) : '—';
}

/* ------------------------------------------------------------------ */
/* Main                                                                */
/* ------------------------------------------------------------------ */

function writeJsonAtomic(filePath, value, sanitizer, secrets, label) {
  const text = sanitizer(JSON.stringify(value, null, 2)) + '\n';
  assertNoSecrets(label, text, secrets);
  mkdirSync(path.dirname(filePath), { recursive: true });
  writeFileSync(filePath, text, 'utf8');
}

function writeReport(filePath, text, sanitizer, secrets) {
  if (!filePath) return;
  const clean = sanitizer(text);
  assertNoSecrets('REPORT.md', clean, secrets);
  if (filePath === '-') {
    process.stdout.write(clean + '\n');
    return;
  }
  mkdirSync(path.dirname(filePath), { recursive: true });
  writeFileSync(filePath, clean + '\n', 'utf8');
}

function modelOrder(modelIds, snapshot) {
  const preferred = [...PRIOR_MODELS, ...DEFAULT_NEW_MODELS];
  const rest = [...modelIds].filter((id) => !preferred.includes(id));
  const snapshotOrder = rest.sort((a, b) => snapshot.ids.indexOf(a) - snapshot.ids.indexOf(b));
  return [...preferred.filter((id) => modelIds.includes(id)), ...snapshotOrder];
}

async function main() {
  const cli = parseCli(process.argv.slice(2));
  if (cli.help) {
    printHelp();
    return;
  }
  const opts = resolveOpts(cli);

  if (opts.fromResults) {
    const results = JSON.parse(readFileSync(opts.fromResults, 'utf8'));
    const reportTarget = cli.report === undefined ? path.join(path.dirname(opts.fromResults), 'REPORT.md') : opts.report;
    const text = redactGeneric(buildReport(results));
    writeReport(reportTarget === 'none' ? null : reportTarget, text, (v) => v, []);
    if (reportTarget !== 'none' && reportTarget !== '-') console.log(`Report regenerated: ${displayPath(path.resolve(process.cwd(), reportTarget))}`);
    return;
  }

  // Refuse to put raw model output inside the repo outside ignored scratch dirs.
  const rawRel = path.relative(REPO_ROOT, opts.rawDir);
  if (!rawRel.startsWith('..') && !path.isAbsolute(rawRel)) {
    const first = rawRel.split(path.sep)[0];
    if (!['_work', '.dsh'].includes(first)) throw new Error(`Refusing to write raw responses inside the repository outside _work/: ${displayPath(opts.rawDir)}`);
  }

  // Datasets: both known V3 images are loaded and hash-verified so reused and live cases share the same ground truth.
  const imageArgs = [...new Set([...ALL_KNOWN_IMAGES, ...opts.images])];
  const datasets = loadDatasets(imageArgs);
  for (const id of opts.images) {
    if (!datasets.has(id)) throw new UsageError(`Unknown image "${id}" (known ids: ${ALL_KNOWN_IMAGES.join(', ')})`);
  }

  // Models snapshot (optionally refreshed with one GET /models, no chat call).
  let snapshot = loadModelsSnapshot(opts.modelsFile);
  let sanitizer = (v) => v;
  let secrets = [];
  let config = null;
  const needConfig = opts.refreshModels || (!opts.dryRun);
  if (needConfig) {
    config = loadRuntimeConfig(opts.configPath);
    sanitizer = buildSanitizer(config.secrets);
    secrets = config.secrets;
  } else {
    // dry-run without refresh: still validate that config is readable if present, without requiring it
    try {
      const c = loadRuntimeConfig(opts.configPath);
      sanitizer = buildSanitizer(c.secrets);
      secrets = c.secrets;
    } catch { /* dry-run can proceed without credentials */ }
  }
  if (opts.refreshModels) {
    if (!config) throw new Error('--refresh-models requires runtime credentials');
    await refreshModelsSnapshot({ config, snapshotPath: opts.modelsFile, sanitizer, secrets });
    snapshot = loadModelsSnapshot(opts.modelsFile);
  }

  if (!snapshot.available) throw new Error(`Models snapshot not found: ${displayPath(opts.modelsFile)}. Run with --refresh-models (requires credentials) or provide --models-snapshot.`);

  // Validate requested live models strictly against /models before spending any call.
  const missingModels = [];
  const nonVisionModels = [];
  for (const id of opts.models) {
    const meta = modelMetaSummary(snapshot, id);
    if (!meta.found) missingModels.push(id);
    else if (meta.image_input !== true) nonVisionModels.push(id);
  }
  if (missingModels.length) throw new Error(`Requested model(s) not present in /models snapshot: ${missingModels.join(', ')}`);
  if (nonVisionModels.length) throw new Error(`Requested model(s) are not vision-capable per /models: ${nonVisionModels.join(', ')}. Text-only models are not called in this vision benchmark.`);

  // Baseline reuse, previous live cache, and plan.
  const baseline = opts.noReuseV3 ? { available: false, reason: '--no-reuse-v3', cases: [] } : loadV3Baseline(opts.v3ResultsPath, datasets);
  if (baseline.available && !baseline.prompt_identical) {
    throw new Error('V3 prompt in the saved results differs from the V4 prompt; refusing to mix reused and live scores.');
  }
  const previous = opts.fresh ? { cases: [], invocations: [] } : loadPreviousLive(opts.out, datasets);
  const priorLiveByKey = new Map(previous.cases.map((c) => [`${c.model}::${c.image}`, c]));
  const needed = [];
  const cached = [];
  for (const model of opts.models) {
    for (const image of opts.images) {
      const key = `${model}::${image}`;
      const prev = priorLiveByKey.get(key);
      if (prev && prev.status === 'ok') { cached.push(prev); continue; }
      if (prev && prev.status !== 'ok' && !opts.retryFailed) { cached.push(prev); continue; }
      needed.push({ model, image });
    }
  }
  const reusedKeys = new Set(baseline.cases.map((c) => `${c.model}::${c.image}`));
  if (needed.some((n) => reusedKeys.has(`${n.model}::${n.image}`))) {
    console.log('[warn] a requested live model/image also exists in the V3 baseline; the live result will take precedence in results.json');
  }

  console.log(`V4 vision benchmark (runner v${RUNNER_VERSION})`);
  console.log(`  endpoint: ${config ? config.base : '(dry-run, from snapshot)'}/chat/completions`);
  if (config) console.log(`  credentials: key<${config.sources.key}> session<${config.sources.session}> base<${config.sources.base}> (values hidden)`);
  console.log(`  models to call live: ${opts.models.join(', ')}`);
  console.log(`  images to call live: ${opts.images.join(', ')}`);
  console.log(`  params: max_tokens=${opts.maxTokens}, temperature=${opts.temperature} where supported, thinking=disabled only for GLM/DeepSeek, timeout=${opts.timeoutMs}ms, retries=${opts.retries}`);
  console.log(`  models snapshot: ${snapshot.count} models (${snapshot.visionIds.length} vision-capable), fetched ${snapshot.fetchedAt}`);
  console.log(`  v3 baseline: ${baseline.available ? `${baseline.cases.length} case(s) reused from ${baseline.path}` : `not reused (${baseline.reason ?? 'unavailable'})`}`);
  console.log(`  cached live cases from previous --out: ${previous.cases.length}; to call now: ${needed.length}; cached (ok): ${cached.filter((c) => c.status === 'ok').length}`);
  console.log(`  raw dir: ${displayPath(opts.rawDir)}`);
  if (opts.dryRun) {
    console.log(`  DRY RUN: would call ${needed.length} case(s): ${needed.map((n) => `${n.model}×${n.image}`).join(', ') || 'none'}; no network calls made.`);
    return;
  }

  // Scoring self-test (same suite as V3).
  const testPath = path.join(HERE, 'v3_vision_scoring.test.mjs');
  if (existsSync(testPath)) {
    const r = spawnSync(process.execPath, [testPath], { encoding: 'utf8', timeout: 60_000 });
    const out = `${r.stdout || ''}${r.stderr || ''}`.trim();
    console.log(`  scoring self-test: ${r.status === 0 ? 'passed' : 'FAILED'} · ${out.split(/\r?\n/).slice(-1)[0]}`);
    if (r.status !== 0) throw new Error('Scoring self-test failed; refusing to benchmark.');
  }

  const startedAt = new Date().toISOString();
  mkdirSync(opts.rawDir, { recursive: true });
  const rawManifestPath = path.join(opts.rawDir, 'manifest.json');
  let existingManifest = null;
  if (existsSync(rawManifestPath)) {
    try { existingManifest = JSON.parse(readFileSync(rawManifestPath, 'utf8')); } catch { existingManifest = null; }
  }
  const rawManifest = {
    schema: 'v4-vision-raw-manifest/1',
    generated_at: existingManifest?.generated_at ?? startedAt,
    updated_at: startedAt,
    base_url: config.base,
    note: 'Sanitised raw provider response bodies. No Authorization header, API key or session value is stored.',
    files: Array.isArray(existingManifest?.files) ? existingManifest.files.filter((f) => existsSync(path.join(opts.rawDir, f.file))) : [],
  };

  const newLive = [];
  for (const item of needed) {
    const ds = datasets.get(item.image);
    const meta = modelMetaSummary(snapshot, item.model);
    console.log(`[live] ${item.model} × ${item.image}`);
    try {
      const c = await runLiveCase({ model: item.model, ds, config, opts, meta, sanitizer, rawDir: opts.rawDir, rawManifest });
      newLive.push(c);
      console.log(`    → ${c.status} · weighted ${c.score.composite_pct}% · ${sec(c.latency_ms)} · list ${usd(c.cost_all_attempts.list_cost_usd)} · JSON ${c.parse.json_valid ? 'valid' : 'invalid'}`);
    } catch (err) {
      // Unexpected error: record a failed case rather than losing the run.
      const parse = parseModelJson(null);
      const score = scoreExtraction(ds.gt, null);
      console.log(`    → harness error: ${truncate(String(err?.message || err), 300)}`);
      newLive.push({
        id: `${item.model}::${item.image}`, model: item.model, image: item.image, document_type: ds.documentType,
        provenance: { source: 'v4-live', run_started_at: new Date().toISOString(), raw_dir: displayPath(opts.rawDir), note: 'Harness-level error before/while recording the response.' },
        status: 'failed', failure: { kind: 'harness_error', message: truncate(String(err?.message || err), 500) },
        http_status: null, finish_reason: null, latency_ms: null, total_latency_ms: 0, attempts: [],
        response_id: null, response_model: null,
        request_profile: requestProfileFor(item.model, meta, opts),
        request_params: { max_tokens: opts.maxTokens, temperature: requestProfileFor(item.model, meta, opts).temperature, thinking: requestProfileFor(item.model, meta, opts).thinking, prompt_sha256: sha256Hex(PROMPT), image_sha256: ds.imageSha256 },
        usage: null, cost: null, cost_all_attempts: { billing_source: null, list_cost_usd: 0, allowance_usd: 0, usage_cost_reported: 0 },
        raw_content: null, raw_content_chars: 0, raw_content_sha256: null, reasoning_chars: 0, parse, score,
      });
    }
    // Incremental save: build current merged results and write so an interruption does not lose paid calls.
    if (newLive.length >= 1) {
      try {
        writeJsonAtomic(opts.out, assembleResults({
          opts, datasets, snapshot, baseline, previous, cachedLive: cached, newLive, rawDir: opts.rawDir,
          config, startedAt, finishedAt: new Date().toISOString(), invocationModels: opts.models, invocationImages: opts.images,
          retryFailed: opts.retryFailed, refreshModels: opts.refreshModels, v3Path: opts.v3ResultsPath, snapshotPath: opts.modelsFile,
        }), sanitizer, secrets, 'results.json');
      } catch (err) {
        console.log(`[warn] incremental results write failed: ${truncate(String(err?.message || err), 180)}`);
      }
    }
  }

  const finishedAt = new Date().toISOString();
  const results = assembleResults({
    opts, datasets, snapshot, baseline, previous, cachedLive: cached, newLive, rawDir: opts.rawDir,
    config, startedAt, finishedAt, invocationModels: opts.models, invocationImages: opts.images,
    retryFailed: opts.retryFailed, refreshModels: opts.refreshModels, v3Path: opts.v3ResultsPath, snapshotPath: opts.modelsFile,
  });
  const resultsText = sanitizer(JSON.stringify(results, null, 2)) + '\n';
  assertNoSecrets('results.json', resultsText, secrets);
  mkdirSync(path.dirname(opts.out), { recursive: true });
  writeFileSync(opts.out, resultsText, 'utf8');

  if (opts.report) {
    const reportText = sanitizer(buildReport(results));
    assertNoSecrets('REPORT.md', reportText, secrets);
    if (opts.report === '-') process.stdout.write(reportText + '\n');
    else {
      mkdirSync(path.dirname(opts.report), { recursive: true });
      writeFileSync(opts.report, reportText + '\n', 'utf8');
    }
  }

  // Raw manifest (outside the repo).
  rawManifest.finished_at = new Date().toISOString();
  rawManifest.models = [...new Set([...(existingManifest?.models ?? []), ...opts.models])];
  rawManifest.images = [...new Set([...(existingManifest?.images ?? []), ...opts.images])];
  rawManifest.invocations = [...(existingManifest?.invocations ?? []), { at: startedAt, models: opts.models, images: opts.images, requested: needed.length, completed: newLive.length }];
  const manifestText = sanitizer(JSON.stringify(rawManifest, null, 2)) + '\n';
  assertNoSecrets('raw manifest', manifestText, secrets);
  writeFileSync(rawManifestPath, manifestText, 'utf8');

  const cmp = results.comparison;
  console.log('');
  console.log(`Done: ${cmp.calls.live_cases_ok}/${cmp.calls.live_cases} live cases valid JSON (${cmp.calls.chat_completion_calls_live} live chat call(s)), ${cmp.calls.reused_v3_cases} V3 case(s) reused.`);
  console.log(`Invoice ranking: ${cmp.invoice_ranking.map((r) => `${r.model} ${r.score_pct.toFixed(1)}% (${sec(r.latency_ms)}, list ${usd(r.list_cost_usd)})`).join(' | ')}`);
  if (cmp.price_list_ranking.length) console.log(`Price-list ranking: ${cmp.price_list_ranking.map((r) => `${r.model} ${r.score_pct.toFixed(1)}%`).join(' | ')}`);
  console.log(`Results: ${displayPath(opts.out)}`);
  if (opts.report && opts.report !== '-') console.log(`Report:  ${displayPath(opts.report)}`);
  console.log(`Raw dir: ${displayPath(opts.rawDir)}`);
}

/**
 * Build the final results object from reused V3 cases, cached live cases and
 * the live cases collected in this invocation. Live entries win on duplicate
 * model::image keys.
 */
function assembleResults({ opts, datasets, snapshot, baseline, previous, cachedLive, newLive, rawDir, config, startedAt, finishedAt, invocationModels, invocationImages, retryFailed, refreshModels, v3Path, snapshotPath }) {
  const byKey = new Map();
  for (const c of baseline.cases ?? []) byKey.set(`${c.model}::${c.image}`, c);
  for (const c of previous.cases ?? []) byKey.set(`${c.model}::${c.image}`, c);
  for (const c of cachedLive ?? []) byKey.set(`${c.model}::${c.image}`, c);
  for (const c of newLive ?? []) byKey.set(`${c.model}::${c.image}`, c);
  const cases = [...byKey.values()];
  const modelIds = modelOrder([...new Set(cases.map((c) => c.model))], snapshot);
  const modelResults = modelIds.map((model) => buildModelResult(model, cases, snapshot));
  const comparison = buildComparison(modelResults, cases, snapshot);
  const availability = buildAvailability(modelResults, cases, snapshot, baseline, modelIds);
  const priorInvocations = Array.isArray(previous.invocations) ? previous.invocations : [];
  const invocation = {
    at: startedAt,
    finished_at: finishedAt,
    models: invocationModels,
    images: invocationImages,
    live_cases_requested: (newLive ?? []).length,
    live_calls_attempted: (newLive ?? []).reduce((a, c) => a + (c.attempts?.length ?? 0), 0),
    cached_live_cases: (cachedLive ?? []).length,
    raw_dir: displayPath(rawDir),
    retry_failed: Boolean(retryFailed),
    refresh_models: Boolean(refreshModels),
  };
  // A re-assembly run with no new live calls (for example after editing the
  // report generator) must not fabricate another invocation entry.
  const invocations = ((newLive ?? []).length === 0 && priorInvocations.length > 0)
    ? priorInvocations
    : [...priorInvocations, invocation];
  const rawDirs = [...new Set([
    ...(baseline.raw_responses_dir ? [baseline.raw_responses_dir] : []),
    ...cases.filter((c) => c.provenance?.source === 'v4-live' && c.provenance?.raw_dir).map((c) => c.provenance.raw_dir),
  ])];
  const stage2Models = [...new Set(
    invocations.filter((i) => (i.images ?? []).includes('price-list-codes')).flatMap((i) => i.models ?? []),
  )];
  const results = {
    schema: RESULTS_SCHEMA,
    generated_at: finishedAt,
    run: {
      runner_version: RUNNER_VERSION,
      node_version: process.version,
      scoring_version: SCORING_VERSION,
      endpoints: {
        chat_completions: `${config?.base ?? 'https://opencode.ai/zen/go/v1'}/chat/completions`,
        models: `${config?.base ?? 'https://opencode.ai/zen/go/v1'}/models`,
      },
      base_url: config?.base ?? null,
      user_agent: USER_AGENT,
      config_sources: config?.sources ?? null,
      config_file: config?.configFile ?? null,
      config_file_status: config?.configFileStatus ?? null,
      generated_at_utc: finishedAt,
      retries_allowed: opts.retries,
      prompt: PROMPT,
      prompt_sha256: sha256Hex(PROMPT),
      prompt_identical_to_v3: baseline.available ? Boolean(baseline.prompt_identical) : null,
      request: {
        method: 'POST',
        headers: ['Authorization: Bearer <redacted>', 'Content-Type: application/json', 'x-opencode-session: <redacted>', `User-Agent: ${USER_AGENT}`],
        max_tokens: opts.maxTokens,
        truncation_retry_max_tokens: opts.truncationRetryMaxTokens,
        temperature: opts.temperature,
        temperature_policy: '0.1 sent where /models capabilities.temperature is not false; omitted for Claude Haiku 5.5, Gemini 4 Argon and Kimi K3.2 Flash',
        thinking: { type: 'disabled' },
        thinking_policy: 'thinking={type:"disabled"} sent only to GLM/DeepSeek families (V3 baseline behavior). Omitted for other models; /models does not advertise the field and project notes record OpenAI/Anthropic rejecting it.',
        timeout_ms: opts.timeoutMs,
        image_format: 'data:image/png;base64,<png>',
        message_layout: [{ role: 'user', content: [{ type: 'text', text: '<PROMPT>' }, { type: 'image_url', image_url: { url: 'data:image/png;base64,<png>' } }] }],
        fixed_for_every_model: ['prompt (byte-identical)', 'image (byte-identical PNG)', 'max_tokens=12000 (unless finish_reason=length retry)', 'temperature=0.1 where supported'],
        provider_specific: ['temperature omitted where /models declares unsupported', 'thinking disabled only for GLM/DeepSeek'],
      },
      scoring: {
        module: 'scripts/ocr-lab/v3_vision_scoring.mjs',
        version: SCORING_VERSION,
        weights: WEIGHTS,
        notes: 'Deterministic; unmodified V3 scorer. GT from HTML. Row matching by description similarity >= 0.5; absent fields must be null; ungrounded = not printed in GT grounding sets.',
      },
      images: [...datasets.values()].map((d) => ({
        id: d.id,
        document_type: d.documentType,
        dataset_kind: d.datasetKind,
        image: displayPath(d.imagePath),
        image_sha256: d.imageSha256,
        width: d.width,
        height: d.height,
        bytes: d.imageBytes,
        gt: displayPath(d.gtPath),
        gt_sha256: d.gtSha256,
        source_html_verified: d.sourceHtmlVerified,
        gt_rows: d.gt.expected.items.length,
        synthetic: true,
      })),
      models_requested_this_invocation: invocationModels,
      images_requested_this_invocation: invocationImages,
      models_snapshot: {
        path: displayPath(snapshotPath),
        fetched_at: snapshot.fetchedAt,
        sha256: snapshot.sha256,
        count: snapshot.count,
        vision_capable_count: snapshot.visionIds.length,
        text_only_or_non_image_count: snapshot.textOnlyIds.length,
      },
      v3_reuse: {
        path: baseline.path ?? displayPath(v3Path),
        sha256: baseline.sha256 ?? null,
        v3_results_generated_at: baseline.generated_at ?? null,
        prompt_identical: baseline.prompt_identical ?? null,
        rescore_mismatches: baseline.rescore_mismatches ?? null,
        reused_cases: baseline.cases?.length ?? 0,
        reused_calls_not_made: baseline.cases?.length ?? 0,
        raw_responses_dir_v3: baseline.raw_responses_dir ?? null,
        note: 'Reused from the V3 benchmark without re-calling; raw_content was rescored from scratch with the current GT and deterministic v3 scorer and asserted equal to the stored V3 score.',
      },
      invocations,
      stage2_models: stage2Models,
      live_calls_total: comparison.calls.chat_completion_calls_live,
      live_cases_total: comparison.calls.live_cases,
      reused_v3_cases_total: comparison.calls.reused_v3_cases,
      raw_responses_dirs: rawDirs,
      raw_responses_note: 'Sanitized raw provider bodies are written outside the repository only. Evidence contains sanitized raw_content for auditability; credentials are never included.',
      notes: [
        'V3 baseline models (deepseek-v4.1-flash, glm-5.4, glm-5.3-flash) were not re-called in V4; their 6 cases are reused V3 results, rescored.',
        'Synthetic clean HTML-rendered images only; not real handwritten invoices.',
        'One run per model × image; no variance estimate.',
      ],
    },
    availability,
    calls_ledger: buildCallsLedger(cases),
    recommendation_candidates: buildRecommendationCandidates(comparison.invoice_ranking),
    cases,
    models: modelResults,
    comparison,
  };
  return results;
}

main().catch((err) => {
  // Never print a key/session or a stack that might embed request data.
  console.error(`benchmark failed: ${redactGeneric(truncate(err?.message || String(err), 2000))}`);
  process.exitCode = 1;
});
