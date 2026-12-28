#!/usr/bin/env node
/**
 * V3 vision benchmark runner (OpenCode Go, OpenAI-compatible chat completions).
 *
 *   node scripts/ocr-lab/v3_vision_benchmark.mjs \
 *     --models glm-5.4,glm-5.3-flash,deepseek-v4.1-flash \
 *     --images synthetic-invoice,price-list-codes \
 *     --probe-text-only glm-5.3
 *
 *   node scripts/ocr-lab/v3_vision_benchmark.mjs --from-results \
 *     docs/ocr/evidence/v3-benchmark/results.json --report -   # report to stdout
 *
 * Secrets: the key and session are read at runtime from OPENCODE_GO_KEY /
 * OPENCODE_GO_SESSION (or the external config file for local runs). They are
 * never written to evidence or logs, and the runner refuses to write evidence
 * if either secret is still present after sanitisation. Raw provider responses
 * go to an external directory (default <repo>/../_work/v3-vision-raw/...).
 *
 * The deterministic scoring lives in v3_vision_scoring.mjs and is not modified
 * here. Ground truth lives in scripts/ocr-lab/gt/v3/*.gt.json and is derived
 * from the HTML sources, never from model output.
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
const RESULTS_SCHEMA = 'v3-vision-benchmark-results/1';
const HERE = path.dirname(fileURLToPath(import.meta.url));
const REPO_ROOT = path.resolve(HERE, '..', '..');

const DEFAULT_MODELS = ['glm-5.4', 'glm-5.3-flash', 'deepseek-v4.1-flash'];
const DEFAULT_IMAGES = ['synthetic-invoice', 'price-list-codes'];
const DEFAULT_AVAILABILITY_MODELS = [
  'glm-5.4', 'glm-5.3-flash', 'deepseek-v4.1-flash',
  'glm-5.3', 'deepseek-v4-pro', 'glm-5.3-fast', 'deepseek-v4.1-flash-fast',
];
const DEFAULT_MODELS_FILE = path.join(REPO_ROOT, '..', '_helpers', 'opencode-models.json');
const DEFAULT_CONFIG_FILE = path.join(REPO_ROOT, '..', '_helpers', 'opencode-config.json');
const DEFAULT_OUT_REL = 'docs/ocr/evidence/v3-benchmark/results.json';
const DEFAULT_RAW_ROOT = path.join(REPO_ROOT, '..', '_work', 'v3-vision-raw');
const USER_AGENT = 'azin-proforma/3.0';
const THINKING_DISABLED = Object.freeze({ type: 'disabled' });

/**
 * Facts the lead verified before this run. They are cited (not re-probed) for
 * text-only models, except glm-5.3 which can also be probed cheaply with
 * --probe-text-only. Modalities in the availability table come from /models.
 */
const LEAD_REPORTED_AVAILABILITY = Object.freeze({
  'glm-5.3': { image_input: false, lead_probe_http: 400, note: 'Lead probe: image request rejected with HTTP 400' },
  'deepseek-v4-pro': { image_input: false, lead_probe_http: 400, note: 'Lead probe: image request rejected with HTTP 400; not re-called in this run' },
  'glm-5.4': { image_input: true, note: 'Lead verified vision input' },
  'glm-5.3-flash': { image_input: true, note: 'Lead verified vision input' },
  'deepseek-v4.1-flash': { image_input: true, note: 'Lead verified vision input with thinking disabled (~5 s)' },
  'glm-5.3-fast': { image_input: false, lead_probe_http: null, note: '/models lists text input only; not live-probed in this run' },
  'deepseek-v4.1-flash-fast': { image_input: true, note: '/models lists image input; not benchmarked in this run' },
});

/** One prompt for every model and every image. */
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

function round(n, digits = 4) {
  if (typeof n !== 'number' || !Number.isFinite(n)) return n;
  const f = 10 ** digits;
  return Math.round((n + Number.EPSILON) * f) / f;
}

function mean(values) {
  if (!values.length) return null;
  return round(values.reduce((a, b) => a + b, 0) / values.length, 4);
}

function sum(values) {
  return values.reduce((a, b) => a + (Number.isFinite(b) ? b : 0), 0);
}

function splitList(value) {
  if (value === undefined || value === null) return [];
  return String(value)
    .split(',')
    .map((s) => s.trim())
    .filter(Boolean);
}

const sleep = (ms) => new Promise((resolve) => setTimeout(resolve, ms));

function normalizeRel(p) {
  return p.split(path.sep).join('/');
}

function displayPath(abs) {
  return normalizeRel(path.relative(REPO_ROOT, abs));
}

function safeName(s) {
  return String(s).replace(/[^A-Za-z0-9._-]+/g, '_').slice(0, 120);
}

function truncate(s, max) {
  const str = String(s ?? '');
  return str.length > max ? `${str.slice(0, max)}…` : str;
}

function mdCell(value) {
  return String(value ?? '')
    .replace(/\r?\n/g, ' ')
    .replace(/\|/g, '\\|')
    .trim();
}

function fmtVal(value) {
  if (value === null || value === undefined) return 'null';
  if (typeof value === 'number') return String(value);
  return `\`${String(value).replace(/`/g, "'").replace(/\r?\n/g, ' ')}\``;
}

/** One-line, data-driven summary of scored field mismatches (used in REPORT.md). */
function mismatchSummary(c) {
  if (c.status !== 'ok') return `call failed (${c.failure?.kind ?? 'unknown'}) — scored 0`;
  const s = c.score;
  const parts = [];
  const scal = Object.entries(s.scalars)
    .filter(([, v]) => !v.correct)
    .map(([k, v]) => `${k}: ${fmtVal(v.expected)} → ${fmtVal(v.actual)}`);
  if (scal.length) parts.push(`scalars — ${scal.join('; ')}`);
  const rows = [];
  for (const p of s.items.pairs) {
    if (!p.matched) {
      rows.push(`row ${p.gt_row} unmatched`);
      continue;
    }
    const bad = Object.entries(p.matches).filter(([, ok]) => !ok).map(([k]) => k);
    if (!bad.length) continue;
    const detail = bad.map((k) => (k === 'description' ? 'description' : `${k} ${fmtVal(p.actual[k])} (GT ${fmtVal(p.expected[k])})`));
    rows.push(`row ${p.gt_row}: ${detail.join(', ')}`);
  }
  if (rows.length) parts.push(`rows — ${rows.join('; ')}`);
  return parts.length ? parts.join(' · ') : 'no scored field mismatch';
}

function ymdHms(iso) {
  return String(iso ?? '').replace('T', ' ').replace(/\.\d+Z$/, 'Z');
}

/* ------------------------------------------------------------------ */
/* CLI                                                                 */
/* ------------------------------------------------------------------ */

const VALUE_OPTIONS = new Set([
  'models', 'images', 'out', 'report', 'raw-dir', 'config', 'models-file',
  'timeout-ms', 'retries', 'max-tokens', 'truncation-retry-max-tokens',
  'temperature', 'probe-text-only', 'availability-models', 'from-results',
]);
const FLAG_OPTIONS = new Set(['dry-run', 'help']);

function printHelp() {
  console.log(`V3 vision benchmark (runner v${RUNNER_VERSION})

Usage:
  node scripts/ocr-lab/v3_vision_benchmark.mjs [options]
  node scripts/ocr-lab/v3_vision_benchmark.mjs --from-results <results.json> [--report <path|none|->]

Options:
  --models <ids>                 Comma-separated models (default: ${DEFAULT_MODELS.join(',')})
  --images <ids|paths>           Comma-separated GT ids or GT JSON paths; "all" = default images
  --out <path>                   results.json path (default: ${DEFAULT_OUT_REL})
  --report <path|none>           Markdown report path (default: REPORT.md beside --out)
  --raw-dir <dir>                Raw provider responses; default outside repo under ../_work/v3-vision-raw
  --config <path>                External config JSON (default: ../_helpers/opencode-config.json)
  --models-file <path>           /models snapshot (default: ../_helpers/opencode-models.json)
  --timeout-ms <n>               Per-call timeout in ms (default: 180000)
  --retries <n>                  Extra attempts for transient failures/truncation (default: 1)
  --max-tokens <n>               Request max_tokens (default: 12000)
  --truncation-retry-max-tokens <n>  Budget for a finish_reason=length retry (default: max(24000, 2x))
  --temperature <n>              Request temperature (default: 0.1)
  --probe-text-only <ids>        Optional one image call per text-only model (e.g. glm-5.3)
  --availability-models <ids>    Rows for the availability table (default: 7 standard ids)
  --dry-run                      Validate datasets/config and print the plan; no network calls
  --from-results <path>          Regenerate REPORT.md from an existing results.json (no calls)
  -h, --help                     Show this help

Environment:
  OPENCODE_GO_KEY, OPENCODE_GO_SESSION, OPENCODE_GO_BASE
  OPENCODE_GO_CONFIG (alternate config path)
  V3_BENCH_MODELS, V3_BENCH_IMAGES, V3_BENCH_OUT, V3_BENCH_RAW_DIR

Examples:
  node scripts/ocr-lab/v3_vision_benchmark.mjs --models glm-5.4,glm-5.3-flash,deepseek-v4.1-flash --images synthetic-invoice,price-list-codes --probe-text-only glm-5.3
  node scripts/ocr-lab/v3_vision_benchmark.mjs --from-results docs/ocr/evidence/v3-benchmark/results.json

Secrets are read only at runtime and never printed, stored in evidence, or committed.
`);
}

function parseCli(argv) {
  const raw = {};
  for (let i = 0; i < argv.length; i++) {
    const arg = argv[i];
    if (arg === '-h' || arg === '--help') {
      raw.help = true;
      continue;
    }
    if (!arg.startsWith('--')) throw new UsageError(`Unexpected argument: ${arg}`);
    let key;
    let value;
    const eq = arg.indexOf('=');
    if (eq >= 0) {
      key = arg.slice(2, eq);
      value = arg.slice(eq + 1);
    } else {
      key = arg.slice(2);
    }
    if (KEY_TO_CAMEL[key]) {
      if (FLAG_OPTIONS.has(key)) {
        raw[KEY_TO_CAMEL[key]] = true;
        continue;
      }
      if (value === undefined) {
        if (i + 1 >= argv.length) throw new UsageError(`Option --${key} requires a value`);
        value = argv[++i];
      }
      raw[KEY_TO_CAMEL[key]] = value;
      continue;
    }
    if (key === 'help') {
      raw.help = true;
      continue;
    }
    if (key === 'dry-run') {
      raw.dryRun = true;
      continue;
    }
    throw new UsageError(`Unknown option --${key}`);
  }
  return raw;
}

const KEY_TO_CAMEL = {
  models: 'models',
  images: 'images',
  out: 'out',
  report: 'report',
  'raw-dir': 'rawDir',
  config: 'config',
  'models-file': 'modelsFile',
  'timeout-ms': 'timeoutMs',
  retries: 'retries',
  'max-tokens': 'maxTokens',
  'truncation-retry-max-tokens': 'truncationRetryMaxTokens',
  temperature: 'temperature',
  'probe-text-only': 'probeTextOnly',
  'availability-models': 'availabilityModels',
  'from-results': 'fromResults',
  'dry-run': 'dryRun',
  help: 'help',
};

function positiveInt(value, name, { min = 1, max = 10_000_000 } = {}) {
  if (value === undefined || value === null || value === '') return undefined;
  const n = Number(value);
  if (!Number.isInteger(n) || n < min || n > max) throw new UsageError(`--${name} must be an integer between ${min} and ${max}`);
  return n;
}

function resolveOpts(cli) {
  const stamp = new Date().toISOString().replace(/[-:]/g, '').replace(/\.\d+Z$/, 'Z');
  const outAbs = cli.out
    ? path.resolve(process.cwd(), cli.out)
    : path.resolve(REPO_ROOT, DEFAULT_OUT_REL);
  let reportAbs;
  if (cli.report === 'none') reportAbs = null;
  else if (cli.report === '-') reportAbs = '-';
  else if (cli.report) reportAbs = path.resolve(process.cwd(), cli.report);
  else reportAbs = path.join(path.dirname(outAbs), 'REPORT.md');

  const maxTokens = positiveInt(cli.maxTokens, 'max-tokens', { min: 256, max: 384_000 }) ?? 12000;
  const truncationRetryMaxTokens = positiveInt(cli.truncationRetryMaxTokens, 'truncation-retry-max-tokens', { min: 256, max: 384_000 })
    ?? Math.max(24_000, maxTokens * 2);
  const temperature = cli.temperature !== undefined ? Number(cli.temperature) : 0.1;
  if (!Number.isFinite(temperature) || temperature < 0 || temperature > 2) throw new UsageError('--temperature must be a number between 0 and 2');

  const models = splitList(cli.models ?? process.env.V3_BENCH_MODELS ?? DEFAULT_MODELS.join(','));
  if (!models.length) throw new UsageError('--models must name at least one model');
  if (new Set(models).size !== models.length) throw new UsageError('--models contains duplicates');

  const imageArg = splitList(cli.images ?? process.env.V3_BENCH_IMAGES ?? DEFAULT_IMAGES.join(','));
  const availabilityModels = [...new Set([
    ...(cli.availabilityModels ? splitList(cli.availabilityModels) : DEFAULT_AVAILABILITY_MODELS),
    ...models,
  ])];

  const rawDir = cli.rawDir
    ? path.resolve(process.cwd(), cli.rawDir)
    : (process.env.V3_BENCH_RAW_DIR
      ? path.resolve(process.cwd(), process.env.V3_BENCH_RAW_DIR)
      : path.join(DEFAULT_RAW_ROOT, `benchmark-${stamp}`));

  return {
    models,
    imageArgs: imageArg,
    availabilityModels,
    probeTextOnly: splitList(cli.probeTextOnly ?? ''),
    out: outAbs,
    report: reportAbs,
    rawDir,
    configPath: cli.config
      ? path.resolve(process.cwd(), cli.config)
      : (process.env.OPENCODE_GO_CONFIG
        ? path.resolve(process.cwd(), process.env.OPENCODE_GO_CONFIG)
        : DEFAULT_CONFIG_FILE),
    modelsFile: cli.modelsFile
      ? path.resolve(process.cwd(), cli.modelsFile)
      : DEFAULT_MODELS_FILE,
    timeoutMs: positiveInt(cli.timeoutMs, 'timeout-ms', { min: 1000, max: 900_000 }) ?? 180_000,
    retries: positiveInt(cli.retries, 'retries', { min: 0, max: 3 }) ?? 1,
    maxTokens,
    truncationRetryMaxTokens,
    temperature,
    dryRun: Boolean(cli.dryRun),
    fromResults: cli.fromResults ? path.resolve(process.cwd(), cli.fromResults) : null,
    reportExplicit: cli.report,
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
    // Require a token boundary so words like "cases_ok", "responses_dir" or
    // "total_cases_ok" are never mistaken for a session token.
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
  if (/(?<![A-Za-z0-9])oc_sk_[A-Za-z0-9_-]{10,}/.test(text) || /(?<![A-Za-z0-9])ses_[A-Za-z0-9_-]{10,}/.test(text)) {
    throw new Error(`Refusing to write ${label}: a credential-looking token was still present after sanitisation`);
  }
}

/* ------------------------------------------------------------------ */
/* Config, datasets, metadata                                          */
/* ------------------------------------------------------------------ */

function loadRuntimeConfig(configPath) {
  let fileConfig = null;
  let fileNote = 'missing';
  if (existsSync(configPath)) {
    try {
      fileConfig = JSON.parse(readFileSync(configPath, 'utf8'));
      fileNote = 'loaded';
    } catch {
      fileNote = 'invalid JSON';
    }
  }
  const env = process.env;
  const pick = (envName, fileKey) => {
    const ev = env[envName];
    if (typeof ev === 'string' && ev.trim()) return { value: ev.trim(), source: 'env' };
    const fv = fileConfig ? fileConfig[fileKey] : undefined;
    if (typeof fv === 'string' && fv.trim()) return { value: fv.trim(), source: 'config-file' };
    return { value: null, source: 'missing' };
  };
  const key = pick('OPENCODE_GO_KEY', 'pspf_ai_key');
  const session = pick('OPENCODE_GO_SESSION', 'pspf_ai_session');
  const basePick = pick('OPENCODE_GO_BASE', 'pspf_ai_base');
  const base = (basePick.value || 'https://opencode.ai/zen/go/v1').replace(/\/+$/, '');
  if (!/^https?:\/\//i.test(base)) throw new Error('OpenCode Go base URL must start with http(s)://');
  if (!key.value) throw new Error('OpenCode Go key is missing: set OPENCODE_GO_KEY or provide pspf_ai_key in the external config file');
  if (!session.value) throw new Error('OpenCode Go session is missing: set OPENCODE_GO_SESSION or provide pspf_ai_session in the external config file');

  const rel = displayPath(configPath);
  return {
    base,
    key: key.value,
    session: session.value,
    sources: { base: basePick.value ? basePick.source : 'default', key: key.source, session: session.source },
    configFile: rel.startsWith('..') || path.isAbsolute(rel) ? rel : path.basename(rel),
    configFileStatus: fileNote,
    secrets: [key.value, session.value],
  };
}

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
  const requested = imageArgs.includes('all')
    ? [...new Set([...DEFAULT_IMAGES, ...imageArgs.filter((a) => a !== 'all')])]
    : imageArgs;
  if (!requested.length) throw new UsageError('--images must name at least one GT id/path or "all"');
  const datasets = [];
  const seen = new Set();
  for (const arg of requested) {
    const gtPath = resolveGtPath(arg);
    if (!existsSync(gtPath)) throw new Error(`Ground-truth file not found for "${arg}": ${displayPath(gtPath)}`);
    const gtRaw = readFileSync(gtPath, 'utf8');
    let gt;
    try {
      gt = JSON.parse(gtRaw);
    } catch (e) {
      throw new Error(`Ground-truth file is not valid JSON: ${displayPath(gtPath)} (${e.message})`);
    }
    if (gt.schema !== 'v3-vision-benchmark-gt/1') throw new Error(`Unsupported GT schema in ${displayPath(gtPath)}: ${gt.schema}`);
    const id = gt.id || path.basename(gtPath, '.gt.json');
    if (seen.has(id)) throw new Error(`Duplicate image id in --images: ${id}`);
    seen.add(id);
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
      if (htmlSha !== gt.source.html_sha256) throw new Error(`Source HTML SHA-256 mismatch for ${id}: GT ${gt.source.html_sha256}, file ${htmlSha}`);
      htmlVerified = true;
    }
    datasets.push({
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
    });
  }
  return datasets;
}

function loadModelMetadata(file) {
  if (!existsSync(file)) {
    return { available: false, fileLabel: displayPath(file), sha256: null, count: 0, byId: new Map() };
  }
  const text = readFileSync(file, 'utf8');
  let json;
  try {
    json = JSON.parse(text);
  } catch (e) {
    throw new Error(`Models snapshot is not valid JSON: ${displayPath(file)} (${e.message})`);
  }
  const data = Array.isArray(json?.data) ? json.data : [];
  const byId = new Map();
  for (const m of data) if (m && typeof m.id === 'string') byId.set(m.id, m);
  return { available: true, fileLabel: displayPath(file), sha256: sha256Hex(text), count: data.length, byId };
}

function modelMetadataSummary(meta, id) {
  const m = meta.byId.get(id);
  if (!m) return { id, found: false, name: null, input_modalities: null, context_limit: null, max_output: null, pricing_usd_per_mtok: null };
  const input = Array.isArray(m.modalities?.input) ? [...m.modalities.input] : null;
  const output = Array.isArray(m.modalities?.output) ? [...m.modalities.output] : null;
  const inputPrice = m.cost?.text?.input?.price ?? m.cost?.input ?? null;
  const outputPrice = m.cost?.text?.output?.price ?? m.cost?.output ?? null;
  return {
    id,
    found: true,
    name: m.name ?? id,
    canonical_id: m.canonical_id ?? null,
    input_modalities: input,
    output_modalities: output,
    context_limit: m.limit?.context ?? null,
    max_output: m.limit?.output ?? null,
    pricing_usd_per_mtok: inputPrice !== null || outputPrice !== null ? { input: inputPrice, output: outputPrice } : null,
  };
}

function runScoringSelfTest() {
  const testPath = path.join(HERE, 'v3_vision_scoring.test.mjs');
  if (!existsSync(testPath)) return { status: 'not_run', detail: 'test file not found' };
  const r = spawnSync(process.execPath, [testPath], { encoding: 'utf8', timeout: 60_000 });
  const output = `${r.stdout || ''}${r.stderr || ''}`.trim();
  const m = output.match(/(\d+) assertions passed, (\d+) failed/);
  return {
    status: r.status === 0 ? 'passed' : 'failed',
    assertions_passed: m ? Number(m[1]) : null,
    failed: m ? Number(m[2]) : null,
    command: 'node scripts/ocr-lab/v3_vision_scoring.test.mjs',
    output: output.split(/\r?\n/).slice(-3).join('\n'),
  };
}

/* ------------------------------------------------------------------ */
/* API calls                                                           */
/* ------------------------------------------------------------------ */

function buildRequestBody({ model, prompt, imageBase64, maxTokens, temperature }) {
  return {
    model,
    messages: [{
      role: 'user',
      content: [
        { type: 'text', text: prompt },
        { type: 'image_url', image_url: { url: `data:image/png;base64,${imageBase64}` } },
      ],
    }],
    max_tokens: maxTokens,
    temperature,
    thinking: { ...THINKING_DISABLED },
  };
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

async function callOnce({ config, model, prompt, imageBase64, maxTokens, temperature, timeoutMs, sanitizer }) {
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
      body: JSON.stringify(buildRequestBody({ model, prompt, imageBase64, maxTokens, temperature })),
      signal: AbortSignal.timeout(timeoutMs),
    });
  } catch (err) {
    const latency = Math.round(performance.now() - t0);
    const timeout = err?.name === 'TimeoutError' || err?.name === 'AbortError' || /aborted|timeout/i.test(String(err?.message));
    const message = timeout
      ? `request timed out after ${timeoutMs} ms`
      : `network error: ${err?.message || err}${err?.cause?.code ? ` (${err.cause.code})` : ''}`;
    return {
      started_at: startedAt,
      latency_ms: latency,
      http_status: null,
      ok: false,
      transient: true,
      headers: { content_type: null, retry_after: null },
      json: null,
      raw_body: null,
      body_json_parse_error: null,
      content: null,
      reasoning_chars: 0,
      reasoning_text: null,
      finish_reason: null,
      response_id: null,
      response_model: null,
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
      started_at: startedAt,
      latency_ms: latency,
      http_status: res.status,
      ok: false,
      transient: true,
      headers,
      json: null,
      raw_body: null,
      body_json_parse_error: null,
      content: null,
      reasoning_chars: 0,
      reasoning_text: null,
      finish_reason: null,
      response_id: null,
      response_model: null,
      error: {
        type: timeout ? 'timeout' : 'network',
        message: sanitizer(timeout ? `response body read timed out after ${timeoutMs} ms` : `network error while reading response: ${err?.message || err}`),
        transient: true,
      },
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
    started_at: startedAt,
    latency_ms: latency,
    http_status: res.status,
    ok: res.ok,
    transient: res.ok ? false : isTransientStatus(res.status),
    headers,
    json,
    raw_body: rawBody,
    body_json_parse_error: bodyParseError,
    content,
    reasoning_chars: reasonTextLength(reasoningText),
    reasoning_text: reasoningText,
    finish_reason: finishReason,
    response_id: typeof json?.id === 'string' ? json.id : null,
    response_model: typeof json?.model === 'string' ? json.model : null,
    error,
  };
}

function reasonTextLength(text) {
  return typeof text === 'string' ? text.length : 0;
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
  rawManifest.files.push({
    file: filename,
    kind,
    model,
    image,
    attempt,
    max_tokens: maxTokens,
    http_status: res.http_status,
    finish_reason: res.finish_reason,
    content_type: res.headers?.content_type ?? null,
    bytes: Buffer.byteLength(body, 'utf8'),
  });
  return filename;
}

function failureKind(res, parse, hasContent, content) {
  if (!res.ok) return res.error?.type === 'timeout' ? 'timeout' : res.error?.type === 'network' ? 'network_error' : 'http_error';
  if (res.json === null) return 'invalid_response';
  if (!hasContent) return 'empty_content';
  if (!parse.parsed) return res.finish_reason === 'length' ? 'truncated' : 'invalid_json';
  return null;
}

async function runCase({ model, ds, config, opts, sanitizer, rawDir, rawManifest, secretList }) {
  const attempts = [];
  let maxTokens = opts.maxTokens;
  const maxAttempts = opts.retries + 1;
  let final = null;

  for (let n = 1; n <= maxAttempts; n++) {
    const res = await callOnce({
      config, model, prompt: PROMPT, imageBase64: ds.imageBase64,
      maxTokens, temperature: opts.temperature, timeoutMs: opts.timeoutMs, sanitizer,
    });
    const content = res.content;
    const hasContent = typeof content === 'string' && content.trim().length > 0;
    const parse = parseModelJson(content);
    const rawFile = saveRawAttempt(rawDir, sanitizer, rawManifest, { kind: 'case', model, image: ds.id, attempt: n, maxTokens, res });
    const usage = res.json?.usage ?? null;
    const fail = failureKind(res, parse, hasContent, content);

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
      raw_file: rawFile,
      retry_reason: retryReason,
      next_max_tokens: nextMaxTokens,
    });
    final = { res, parse, content, hasContent, fail, usage, rawFile };

    const preview = `HTTP ${res.http_status ?? '-'} · finish=${res.finish_reason ?? '-'} · ${res.latency_ms} ms · ${parse.json_valid ? 'JSON ok' : `JSON invalid (${fail})`}`;
    console.log(`    attempt ${n}: ${preview}`);
    if (!retryReason) break;
    console.log(`    retrying (${retryReason}${nextMaxTokens ? `, max_tokens=${nextMaxTokens}` : ''})…`);
    if (nextMaxTokens) maxTokens = nextMaxTokens;
    if ((fail === 'http_error' || fail === 'timeout' || fail === 'network_error') && res.error?.transient) {
      await sleep(retryDelayMs(res, n));
    }
  }

  const { res, parse, content, hasContent, fail } = final;
  const sanitizedContent = typeof content === 'string' ? sanitizer(content) : null;
  if (sanitizedContent) assertNoSecrets(`raw response for ${model}/${ds.id}`, sanitizedContent, secretList);
  const score = scoreExtraction(ds.gt, parse.parsed);
  score._clean_json = Boolean(parse.json_valid && parse.clean_json);
  const usage = final.usage;
  const cost = costFromUsage(usage);
  const costAll = costFromUsageSummary(attempts);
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
    status: failure ? 'failed' : 'ok',
    failure,
    http_status: res.http_status,
    finish_reason: res.finish_reason,
    latency_ms: res.latency_ms,
    total_latency_ms: sum(attempts.map((a) => a.latency_ms)),
    attempts,
    response_id: res.response_id,
    response_model: res.response_model,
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

function costFromUsageSummary(attempts) {
  return {
    billing_source: attempts.map((a) => a.cost.billing_source).find(Boolean) ?? null,
    list_cost_usd: round(sum(attempts.map((a) => a.cost.list_cost_usd ?? 0)), 8),
    allowance_usd: round(sum(attempts.map((a) => a.cost.allowance_usd ?? 0)), 8),
    usage_cost_reported: round(sum(attempts.map((a) => a.cost.usage_cost_reported ?? 0)), 8),
  };
}

async function runTextOnlyProbe({ model, ds, config, opts, sanitizer, rawDir, rawManifest, secretList }) {
  let maxTokens = opts.maxTokens;
  const maxAttempts = opts.retries + 1;
  const attempts = [];
  let final = null;
  for (let n = 1; n <= maxAttempts; n++) {
    const res = await callOnce({
      config, model, prompt: PROMPT, imageBase64: ds.imageBase64,
      maxTokens, temperature: opts.temperature, timeoutMs: opts.timeoutMs, sanitizer,
    });
    const content = res.content;
    const parse = parseModelJson(content);
    const rawFile = saveRawAttempt(rawDir, sanitizer, rawManifest, { kind: 'probe', model, image: ds.id, attempt: n, maxTokens, res });
    const usage = res.json?.usage ?? null;
    const fail = failureKind(res, parse, typeof content === 'string' && content.trim().length > 0, content);
    const transientFailure = !res.ok && res.error?.transient;
    const retry = transientFailure && n < maxAttempts;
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
      json_valid: parse.json_valid,
      raw_file: rawFile,
      retry_reason: retry ? `http_${res.http_status}_transient` : null,
    });
    final = { res, parse, content, fail, usage };
    console.log(`    probe attempt ${n}: HTTP ${res.http_status ?? '-'} · ${res.latency_ms} ms${res.error ? ` · ${truncate(res.error.message, 180)}` : ''}`);
    if (!retry) break;
    await sleep(retryDelayMs(res, n));
  }
  const { res, parse, content, fail } = final;
  const sanitizedContent = typeof content === 'string' ? sanitizer(content) : null;
  if (sanitizedContent) assertNoSecrets(`probe response for ${model}`, sanitizedContent, secretList);
  let score = null;
  if (parse.parsed) {
    score = scoreExtraction(ds.gt, parse.parsed);
    score._clean_json = Boolean(parse.json_valid && parse.clean_json);
  }
  return {
    model,
    image: ds.id,
    http_status: res.http_status,
    ok: res.ok,
    image_accepted: Boolean(res.ok && parse.parsed),
    latency_ms: res.latency_ms,
    attempts: attempts.length,
    attempt_log: attempts,
    finish_reason: res.finish_reason,
    error: res.error ? { type: res.error.type, http_status: res.error.http_status ?? null, message: truncate(res.error.message, 1500) } : null,
    usage: usageSummary(final.usage),
    cost: costFromUsage(final.usage),
    raw_content: sanitizedContent,
    parse: { json_valid: parse.json_valid, clean_json: parse.clean_json, parse_mode: parse.parse_mode, error: parse.error },
    score,
    note: res.ok
      ? 'HTTP 200: model returned a response to the image request; see score/raw content.'
      : `Model rejected/failed the image request with HTTP ${res.http_status}.`,
    failure_kind: fail,
  };
}

/* ------------------------------------------------------------------ */
/* Scoring aggregation                                                 */
/* ------------------------------------------------------------------ */

function imageMetrics(c) {
  const s = c.score;
  const g = s.grounding;
  const chars = s.text_quality.total_chars;
  const errs = s.text_quality.total_errors;
  const similarity = chars ? round(1 - errs / chars, 4) : 0;
  return {
    image: c.image,
    document_type: c.document_type,
    weighted_score_pct: s.composite_pct,
    row_recall: s.items.row_recall,
    row_precision: s.items.row_precision,
    gt_rows: s.items.gt_count,
    matched_rows: s.items.matched_count,
    rows_all_correct_count: s.items.rows_all_correct_count,
    rows_all_correct: s.items.rows_all_correct,
    description_exact: s.components.description_exact,
    code_exact: s.components.code_exact,
    size_exact: s.components.size_exact,
    quantity_exact: s.components.quantity_exact,
    unit_exact: s.components.unit_exact,
    unit_price_exact: s.components.unit_price_exact,
    total_exact: s.components.total_exact,
    subtotal_correct: s.scalars.subtotal.correct,
    discount_correct: s.scalars.discount.correct,
    tax_correct: s.scalars.tax.correct,
    payable_correct: s.scalars.payable.correct,
    brand_correct: s.scalars.brand.correct,
    invoice_number_correct: s.scalars.invoice_number.correct,
    date_correct: s.scalars.date.correct,
    economic_code_correct: s.scalars.economic_code.correct,
    customer_name_correct: s.scalars.customer_name.correct,
    customer_address_correct: s.scalars.customer_address.correct,
    customer_phone_correct: s.scalars.customer_phone.correct,
    currency_correct: s.scalars.currency.correct,
    ungrounded_numeric_fields: g.ungrounded_numeric_fields,
    ungrounded_money_fields: g.ungrounded_money_fields,
    ungrounded_quantity_fields: g.ungrounded_quantity_fields,
    ungrounded_codes: g.ungrounded_codes,
    invented_rows: g.invented_rows,
    spurious_scalar_fields: g.spurious_scalar_fields.length,
    spurious_item_fields: g.spurious_item_fields.length,
    text_chars: chars,
    text_char_errors: errs,
    text_char_error_rate: s.text_quality.error_rate,
    character_similarity: similarity,
    character_similarity_pct: round(similarity * 100, 2),
    json_valid: c.parse.json_valid,
    clean_json: c.parse.clean_json,
    parse_mode: c.parse.parse_mode,
    finish_reason: c.finish_reason,
    http_status: c.http_status,
    latency_ms: c.latency_ms,
    attempts: c.attempts.length,
    list_cost_usd: c.cost_all_attempts.list_cost_usd,
    allowance_usd: c.cost_all_attempts.allowance_usd,
    failure: c.failure,
  };
}

function sumAttemptUsage(attempts) {
  const totals = {
    prompt_tokens: 0,
    completion_tokens: 0,
    total_tokens: 0,
    reasoning_tokens: 0,
    cached_tokens: 0,
    list_cost_usd: 0,
    allowance_usd: 0,
    usage_cost_reported: 0,
    billing_source: null,
  };
  for (const a of attempts) {
    const u = a.usage;
    if (u) {
      totals.prompt_tokens += u.prompt_tokens ?? 0;
      totals.completion_tokens += u.completion_tokens ?? 0;
      totals.total_tokens += u.total_tokens ?? 0;
      totals.reasoning_tokens += u.reasoning_tokens ?? 0;
      totals.cached_tokens += u.cached_tokens ?? 0;
    }
    if (a.cost) {
      totals.list_cost_usd += a.cost.list_cost_usd ?? 0;
      totals.allowance_usd += a.cost.allowance_usd ?? 0;
      totals.usage_cost_reported += a.cost.usage_cost_reported ?? 0;
      if (a.cost.billing_source && !totals.billing_source) totals.billing_source = a.cost.billing_source;
    }
  }
  return {
    prompt_tokens: totals.prompt_tokens,
    completion_tokens: totals.completion_tokens,
    total_tokens: totals.total_tokens,
    reasoning_tokens: totals.reasoning_tokens,
    cached_tokens: totals.cached_tokens,
    list_cost_usd: round(totals.list_cost_usd, 8),
    allowance_usd: round(totals.allowance_usd, 8),
    usage_cost_reported: round(totals.usage_cost_reported, 8),
    billing_source: totals.billing_source,
  };
}

function buildModelResult(model, cases, metadata) {
  const mc = cases.filter((c) => c.model === model);
  const scores = mc.map((c) => c.score);
  const summary = summarizeScores(scores);
  const byImage = {};
  for (const c of mc) byImage[c.image] = imageMetrics(c);
  const allAttempts = mc.flatMap((c) => c.attempts);
  const usageTotals = sumAttemptUsage(allAttempts);
  const finalLatencies = mc.map((c) => c.latency_ms).filter((n) => Number.isFinite(n));
  const md = modelMetadataSummary(metadata, model);
  return {
    model,
    display_name: md.name ?? model,
    input_modalities: md.input_modalities,
    metadata: md,
    summary: summary ? {
      ...summary,
      weighted_score_pct: summary.composite_pct,
      character_similarity: round(1 - summary.text_char_error_rate, 4),
      character_similarity_pct: round((1 - summary.text_char_error_rate) * 100, 2),
    } : null,
    by_image: byImage,
    totals: {
      cases: mc.length,
      calls: allAttempts.length,
      retries: Math.max(0, allAttempts.length - mc.length),
      http_200_attempts: allAttempts.filter((a) => a.http_status === 200).length,
      cases_ok: mc.filter((c) => c.status === 'ok').length,
      cases_failed: mc.filter((c) => c.status !== 'ok').length,
      latency_ms_mean: mean(finalLatencies),
      latency_ms_max: finalLatencies.length ? Math.max(...finalLatencies) : null,
      latency_ms_total_all_attempts: sum(allAttempts.map((a) => a.latency_ms)),
      usage: usageTotals,
      finish_reasons: mc.map((c) => c.finish_reason),
    },
  };
}

function buildComparison(models, cases, images) {
  const rows = models.map((m) => ({
    model: m.model,
    display_name: m.display_name,
    weighted_score_pct: m.summary?.weighted_score_pct ?? 0,
    invoice_score_pct: m.by_image['synthetic-invoice']?.weighted_score_pct ?? null,
    price_list_score_pct: m.by_image['price-list-codes']?.weighted_score_pct ?? null,
    image_scores: Object.fromEntries(images.map((img) => [img.id, m.by_image[img.id]?.weighted_score_pct ?? null])),
    latency_ms_mean: m.totals.latency_ms_mean,
    list_cost_usd: m.totals.usage.list_cost_usd,
    allowance_usd: m.totals.usage.allowance_usd,
    http_200_attempts: m.totals.http_200_attempts,
    cases_ok: m.totals.cases_ok,
    calls: m.totals.calls,
    retries: m.totals.retries,
  }));
  const byScore = [...rows].sort((a, b) => b.weighted_score_pct - a.weighted_score_pct || (a.latency_ms_mean ?? Infinity) - (b.latency_ms_mean ?? Infinity));
  const byLatency = [...rows].filter((r) => r.latency_ms_mean !== null).sort((a, b) => a.latency_ms_mean - b.latency_ms_mean || b.weighted_score_pct - a.weighted_score_pct);
  const byCost = [...rows].sort((a, b) => (a.list_cost_usd ?? Infinity) - (b.list_cost_usd ?? Infinity) || b.weighted_score_pct - a.weighted_score_pct);
  const imageWinners = {};
  for (const img of images) {
    const candidates = models
      .map((m) => ({ model: m.model, weighted_score_pct: m.by_image[img.id]?.weighted_score_pct ?? 0, latency_ms: m.by_image[img.id]?.latency_ms ?? null }))
      .sort((a, b) => b.weighted_score_pct - a.weighted_score_pct || (a.latency_ms ?? Infinity) - (b.latency_ms ?? Infinity));
    imageWinners[img.id] = candidates[0] ?? null;
  }
  return {
    rankings: { by_weighted_score: byScore, by_mean_latency: byLatency, by_list_cost: byCost },
    top_model_by_weighted_score: byScore[0]?.model ?? null,
    fastest_mean_latency_model: byLatency[0]?.model ?? null,
    lowest_list_cost_model: byCost[0]?.model ?? null,
    image_winners: imageWinners,
    total_cases: cases.length,
    total_calls: cases.reduce((a, c) => a + c.attempts.length, 0),
    total_cases_ok: cases.filter((c) => c.status === 'ok').length,
  };
}

function buildAvailability({ opts, cases, probes, metadata }) {
  const rows = [];
  for (const id of opts.availabilityModels) {
    const md = modelMetadataSummary(metadata, id);
    const lead = LEAD_REPORTED_AVAILABILITY[id] ?? null;
    const modelCases = cases.filter((c) => c.model === id);
    const probe = probes[id] ?? null;
    const inputModalities = md.input_modalities;
    const visionByMeta = Array.isArray(inputModalities) ? inputModalities.some((m) => /^image\//i.test(m)) : null;
    const benchmarked = modelCases.length > 0;
    const evidence = [];
    if (visionByMeta !== null) evidence.push(`/models snapshot input modalities: [${inputModalities.join(', ')}]`);
    else evidence.push('not listed in the /models snapshot');
    if (lead) evidence.push(`lead: ${lead.note}`);
    if (probe) {
      evidence.push(`this run live image probe: HTTP ${probe.http_status ?? 'n/a'}${probe.image_accepted ? ' (accepted image)' : ' (image rejected/failed)'}`);
    }
    if (benchmarked) {
      const okCount = modelCases.filter((c) => c.status === 'ok').length;
      const http200 = modelCases.filter((c) => c.http_status === 200).length;
      evidence.push(`benchmark: ${okCount}/${modelCases.length} JSON-valid cases, ${http200}/${modelCases.length} HTTP 200`);
    } else if (!probe) {
      evidence.push('not benchmarked in this run');
    }
    let imageInput = visionByMeta;
    if (benchmarked && modelCases.some((c) => c.http_status === 200)) imageInput = true;
    if (probe && probe.http_status === 200) imageInput = true;
    if (probe && [400, 415, 422].includes(probe.http_status) && imageInput !== true) imageInput = false;
    if (imageInput === null && lead) imageInput = lead.image_input;

    let conclusion;
    if (benchmarked && modelCases.some((c) => c.status === 'ok')) conclusion = 'vision-capable; benchmarked';
    else if (benchmarked) conclusion = 'benchmarked; no JSON-valid case';
    else if (visionByMeta === false) conclusion = `text-only per /models${probe && [400, 415, 422].includes(probe.http_status) ? `; live image probe HTTP ${probe.http_status}` : ''}${lead && lead.lead_probe_http === 400 ? '; lead probe HTTP 400' : ''}`;
    else if (visionByMeta === true) conclusion = 'vision-capable per /models; not benchmarked';
    else conclusion = 'availability not established';

    rows.push({
      id,
      name: md.name,
      input_modalities: inputModalities,
      output_modalities: md.output_modalities,
      vision_capable_by_metadata: visionByMeta,
      image_input: imageInput,
      benchmarked,
      benchmark_cases: modelCases.map((c) => ({ image: c.image, status: c.status, http_status: c.http_status, finish_reason: c.finish_reason, failure: c.failure })),
      live_image_probe: probe,
      lead_report: lead,
      evidence,
      conclusion,
    });
  }
  return {
    models_snapshot: {
      path: metadata.fileLabel,
      sha256: metadata.sha256,
      models_count: metadata.count,
      available: metadata.available,
      note: 'Model IDs/modalities/prices from the /models snapshot provided alongside the external config. Raw key/session are never read from this file.',
    },
    lead_reported: LEAD_REPORTED_AVAILABILITY,
    rows,
    live_probes: probes,
  };
}

/* ------------------------------------------------------------------ */
/* Report                                                              */
/* ------------------------------------------------------------------ */

const CHECK = '✓';
const CROSS = '✗';
const check = (v) => (v ? CHECK : CROSS);
const pct = (v) => (typeof v === 'number' ? `${round(v * 100, 1).toFixed(1)}%` : '—');
const sec = (ms) => (typeof ms === 'number' ? `${(ms / 1000).toFixed(2)} s` : '—');
const usd = (v) => (typeof v === 'number' ? `$${v.toFixed(6)}` : '—');
const num = (v) => (typeof v === 'number' ? v.toLocaleString('en-US') : '—');

function buildRecommendation(results) {
  const rows = results.comparison?.rankings?.by_weighted_score ?? [];
  if (!rows.length) return ['- No scored models; no recommendation.'];
  const top = rows[0];
  const second = rows[1];
  const fastest = results.models.reduce((a, b) => ((a?.totals.latency_ms_mean ?? Infinity) <= (b.totals.latency_ms_mean ?? Infinity) ? a : b), null);
  const cheapest = rows.reduce((a, b) => ((a.list_cost_usd ?? Infinity) <= (b.list_cost_usd ?? Infinity) ? a : b));
  const lines = [];
  const topImages = Object.entries(top.image_scores || {}).filter(([, v]) => typeof v === 'number');
  lines.push(`- **Default recommendation (quality-first): \`${top.model}\`** — highest weighted score in this run: **${top.weighted_score_pct.toFixed(1)}%** across both images`
    + `${topImages.length ? ` (${topImages.map(([id, v]) => `${id} ${v.toFixed(1)}%`).join(', ')})` : ''}`
    + `, mean latency ${sec(top.latency_ms_mean)}, provider-reported list cost ${usd(top.list_cost_usd)} for the scored calls.`);
  if (second) {
    const gap = round(top.weighted_score_pct - second.weighted_score_pct, 2);
    if (gap <= 0.01) {
      lines.push(`- **Runner-up:** \`${second.model}\` is effectively tied at **${second.weighted_score_pct.toFixed(1)}%** (gap ${gap.toFixed(2)} pp); choose it if its latency/cost profile is better for the app.`);
    } else if (gap <= 2) {
      lines.push(`- **Runner-up:** \`${second.model}\` at **${second.weighted_score_pct.toFixed(1)}%** (gap ${gap.toFixed(2)} pp) is a close alternative; verify on real phone photos before trading accuracy for speed/cost.`);
    } else {
      lines.push(`- **Runner-up:** \`${second.model}\` at **${second.weighted_score_pct.toFixed(1)}%** (gap ${gap.toFixed(2)} pp); the quality difference is material on these documents.`);
    }
  }
  if (fastest) lines.push(`- **Fastest mean latency:** \`${fastest.model}\` (${sec(fastest.totals.latency_ms_mean)}); **lowest provider-reported list cost:** \`${cheapest.model}\` (${usd(cheapest.list_cost_usd)}).`);
  const topModel = results.models.find((m) => m.model === top.model);
  const topUngrounded = topModel?.summary?.ungrounded_numeric_fields;
  if (typeof topUngrounded === 'number' && topUngrounded > 0) {
    lines.push(`- **Operational guardrail:** the top model still left ${topUngrounded} ungrounded numeric field(s) across these two images; keep server-side grounding/range checks and manual confirmation for money fields before auto-accepting a document.`);
  }
  lines.push('- **Caveat:** recommendation is based on one synthetic run over two clean PNGs; confirm on real photographed invoices/price lists and monitor provider-reported allowance. See Limitations.');
  return lines;
}

function buildReport(results) {
  const run = results.run;
  const models = results.models;
  const cases = results.cases;
  const rows = results.comparison.rankings.by_weighted_score;
  const avail = results.availability.rows;
  const lines = [];
  const push = (...xs) => lines.push(...xs);

  push('# V3 vision benchmark — OpenCode Go (evidence report)', '');
  push(`Generated: ${ymdHms(results.generated_at)} · runner v${run.runner_version} · scoring v${run.scoring_version} · schema \`${results.schema}\``, '');
  push('## Summary', '');
  if (rows[0]) {
    const top = rows[0];
    push(`- **Top weighted score:** \`${top.model}\` at **${top.weighted_score_pct.toFixed(1)}%** (mean of ${run.images.length} image scores); mean latency ${sec(top.latency_ms_mean)}; provider-reported list cost ${usd(top.list_cost_usd)}.`);
  }
  push(`- Required calls: ${results.comparison.total_calls} attempt(s) for ${results.comparison.total_cases} model×image cases; ${results.comparison.total_cases_ok}/${results.comparison.total_cases} cases returned valid JSON.`
    + (results.availability.live_probes && Object.keys(results.availability.live_probes).length
      ? ` Extra text-only probe(s): ${Object.entries(results.availability.live_probes).map(([m, p]) => `${m} HTTP ${p.http_status}`).join(', ')}.`
      : ''));
  push(`- Models: ${models.map((m) => `\`${m.model}\``).join(', ')}; images: ${run.images.map((i) => `\`${i.id}\` (${i.width}×${i.height})`).join(', ')}.`);
  push(`- Raw responses are kept outside the repo at \`${run.raw_responses_dir}\` (sanitised); evidence JSON holds sanitised content, usage and scores.`, '');

  push('## Methodology', '');
  push(`- **Images:** synthetic Persian proforma invoice (\`synthetic-invoice.png\`, 1500×1800, 4 rows) and synthetic price list (\`price-list-codes.png\`, 1500×1230, 6 coded rows), rendered from repo HTML. Both image SHA-256 values match the structured GT in \`scripts/ocr-lab/gt/v3/\`; source HTML hashes were also verified. No real customer data.`);
  push(`- **GT:** transcribed from the HTML sources, never from model output. Scores come from the deterministic \`v3_vision_scoring.mjs\` (v${run.scoring_version}); self-test: ${run.scoring.self_test.status}${run.scoring.self_test.assertions_passed ? ` (${run.scoring.self_test.assertions_passed} assertions)` : ''}.`);
  push(`- **Call shape:** \`POST ${run.endpoint}\` (OpenAI-compatible); one user message with the same text prompt followed by \`image_url\` data PNG; headers \`Authorization: Bearer <redacted>\`, \`Content-Type: application/json\`, \`x-opencode-session: <redacted>\`, \`User-Agent: ${run.user_agent}\`; \`max_tokens=${run.request.max_tokens}\`, \`temperature=${run.request.temperature}\`, \`thinking={"type":"disabled"}\`; timeout ${run.request.timeout_ms} ms; up to ${run.retries_allowed} retry attempt(s).`);
  push(`- **Comparability:** identical prompt, image payload, sampling and thinking settings for every model and image. The exact prompt and weights are stored in \`results.json\` (\`run.prompt\`, \`run.scoring\`).`);
  push(`- **Scoring:** per-image weighted composite (weights sum to 1); overall score = mean of the two per-image composites. Row matching is 1:1 by description similarity (≥0.5, row-number bonus); absent fields must be \`null\` (null discipline is rewarded); values not printed on the document are counted as ungrounded. Character similarity = 1 − Levenshtein edit rate over brand/customer/item-description text after light normalisation.`);
  push(`- **Retries:** one extra attempt for network/HTTP 408/429/5xx, empty content, non-JSON response body, or \`finish_reason=length\` (larger token budget); model formatting errors (invalid JSON with \`finish_reason=stop\`) are not retried and score zero.`);
  push(`- **Secrets:** key/session loaded only at runtime from env or the external config; redacted before any evidence write and asserted absent; never committed.`, '');

  push('## Model availability', '');
  push('| Model ID | `/models` input modalities | Image input | Benchmarked | Evidence |');
  push('|---|---|---|---|---|');
  for (const r of avail) {
    const mods = Array.isArray(r.input_modalities) ? r.input_modalities.join(', ') : '—';
    let img = r.image_input === true ? 'yes' : r.image_input === false ? 'no' : 'unknown';
    if (r.live_image_probe) {
      const p = r.live_image_probe;
      img += p.http_status === 200 ? ' (live probe 200)' : ` (live probe HTTP ${p.http_status ?? 'n/a'})`;
    }
    const bench = r.benchmarked
      ? `${r.benchmark_cases.filter((c) => c.status === 'ok').length}/${r.benchmark_cases.length} JSON-valid`
      : (r.live_image_probe ? 'no (text-only probe only)' : 'no');
    const evidence = r.evidence.join('; ');
    push(`| \`${r.id}\` | ${mdCell(mods)} | ${mdCell(img)} | ${mdCell(bench)} | ${mdCell(evidence)} |`);
  }
  push('');
  push('*Text-only rows are not part of the six-call vision comparison. `glm-5.3` was additionally probed with one image request in this run; `deepseek-v4-pro` was not re-called (lead instruction) and cites the lead probe + `/models`; `glm-5.3-fast` and `deepseek-v4.1-flash-fast` were not requested for benchmarking.*', '');

  push('## Per-model scores (per image)', '');
  push('Weighted score is the composite for that image (%). Field columns are exact-match rates over GT rows; `Payable`, `Brand` and `Invoice no` are scalar checks (`✓` also means correctly `null` on the price list, which has no invoice number/payable). `Ungrounded` counts numeric values not printed on the document; `codes` counts product codes not on the document. Character similarity is 1 − edit rate on canonicalised text.', '');
  push('| Model | Image | Weighted | Row recall | Rows exact | Code exact | Unit price | Total | Payable | Brand | Invoice no | Char similarity | Ungrounded (money+qty) | Ungrounded codes | Invented rows |');
  push('|---|---|---:|---:|---:|---:|---:|---:|---|---|---|---:|---:|---:|---:|');
  for (const m of models) {
    for (const img of run.images) {
      const r = m.by_image[img.id];
      if (!r) continue;
      push(`| \`${m.model}\` | ${img.id} | ${r.weighted_score_pct.toFixed(1)}% | ${r.matched_rows}/${r.gt_rows} | ${r.rows_all_correct_count}/${r.gt_rows} | ${pct(r.code_exact)} | ${pct(r.unit_price_exact)} | ${pct(r.total_exact)} | ${check(r.payable_correct)} | ${check(r.brand_correct)} | ${check(r.invoice_number_correct)} | ${r.character_similarity_pct.toFixed(2)}% | ${r.ungrounded_numeric_fields} (${r.ungrounded_money_fields}+${r.ungrounded_quantity_fields}) | ${r.ungrounded_codes} | ${r.invented_rows} |`);
    }
  }
  push('');
  push('Grounding details (spurious = non-null value where the document has no such field):', '');
  push('| Model | Image | Spurious scalars | Spurious item fields | JSON | Clean JSON | Finish | Attempts | Latency | List cost | Allowance |');
  push('|---|---|---:|---:|---|---|---|---:|---:|---:|---:|');
  for (const m of models) {
    for (const img of run.images) {
      const r = m.by_image[img.id];
      if (!r) continue;
      push(`| \`${m.model}\` | ${img.id} | ${r.spurious_scalar_fields} | ${r.spurious_item_fields} | ${r.json_valid ? 'valid' : 'invalid'} | ${r.clean_json ? 'yes' : 'no'} | ${r.finish_reason ?? '—'} | ${r.attempts} | ${sec(r.latency_ms)} | ${usd(r.list_cost_usd)} | ${usd(r.allowance_usd)} |`);
    }
  }
  push('');

  push('## Notable mismatches (scored)', '');
  push('Expected → actual for scalar mismatches; row entries list the failing item fields. Full per-field match records are in `results.json`.', '');
  for (const c of cases) {
    push(`- **\`${c.model}\` × \`${c.image}\`** (${c.score.composite_pct.toFixed(1)}%): ${mismatchSummary(c)}.`);
  }
  push('');

  push('## Per-model totals (latency, tokens, cost)', '');
  const costRatios = models
    .filter((m) => m.totals.usage.list_cost_usd > 0)
    .map((m) => `${m.model} ${(m.totals.usage.allowance_usd / m.totals.usage.list_cost_usd).toFixed(2)}×`);
  push(`Tokens and costs are summed over all attempts (including retries). \`list_cost\` is the provider-reported USD list price (\`usage.opencode.list_cost\`); \`allowance\` is the provider-reported amount counted against the Go allowance (\`usage.opencode.allowance\`). They are not interchangeable: allowance/list_cost in this run was ${costRatios.length ? costRatios.join(', ') : 'n/a'}, so allowance is the figure to watch for Go quota. \`usage.cost\` was 0 on every call and is retained in \`results.json\`. Cost is for this run only, not a subscription quote.`, '');
  const [imgA, imgB] = run.images;
  push(`| Model | Mean weighted | ${imgA ? imgA.id : 'Image 1'} | ${imgB ? imgB.id : 'Image 2'} | Mean latency | Max latency | Prompt tokens | Completion tokens | Reasoning tokens | List cost | Allowance | Cases OK | Attempts | Finish reasons |`);
  push('|---|---:|---:|---:|---:|---:|---:|---:|---:|---:|---:|---:|---:|---|');
  for (const m of models) {
    const t = m.totals;
    const scoreFor = (img) => (img && m.by_image[img.id] ? `${m.by_image[img.id].weighted_score_pct.toFixed(1)}%` : '—');
    push(`| \`${m.model}\` | ${m.summary ? m.summary.weighted_score_pct.toFixed(1) + '%' : '—'} | ${scoreFor(imgA)} | ${scoreFor(imgB)} | ${sec(t.latency_ms_mean)} | ${sec(t.latency_ms_max)} | ${num(t.usage.prompt_tokens)} | ${num(t.usage.completion_tokens)} | ${num(t.usage.reasoning_tokens)} | ${usd(t.usage.list_cost_usd)} | ${usd(t.usage.allowance_usd)} | ${t.cases_ok}/${t.cases} | ${t.calls} | ${t.finish_reasons.map((x) => x ?? '—').join(', ')} |`);
  }
  push('');

  const okCases = cases.filter((c) => c.status === 'ok');
  const totalUngrounded = models.reduce((a, m) => a + (m.summary?.ungrounded_numeric_fields ?? 0), 0);
  const totalUngroundedMoney = cases.reduce((a, c) => a + c.score.grounding.ungrounded_money_fields, 0);
  const totalUngroundedQty = cases.reduce((a, c) => a + c.score.grounding.ungrounded_quantity_fields, 0);
  const totalCodes = models.reduce((a, m) => a + (m.summary?.ungrounded_codes ?? 0), 0);
  const totalInv = models.reduce((a, m) => a + (m.summary?.invented_rows ?? 0), 0);
  const totalSpurious = cases.reduce((a, c) => a + c.score.grounding.spurious_scalar_fields.length + c.score.grounding.spurious_item_fields.length, 0);
  const brandExact = cases.filter((c) => c.score.scalars.brand.correct).length;
  const proformaCases = cases.filter((c) => c.document_type === 'proforma');
  const priceListCases = cases.filter((c) => c.document_type === 'price_list');
  const payableExact = proformaCases.filter((c) => c.score.scalars.payable.correct).length;
  const taxExact = proformaCases.filter((c) => c.score.scalars.tax.correct).length;
  const codeRowsTotal = priceListCases.reduce((a, c) => a + c.score.items.gt_count, 0);
  const codeRowsCorrect = priceListCases.reduce((a, c) => a + Math.round(c.score.components.code_exact * c.score.items.gt_count), 0);
  const fullyExactRowCases = cases.filter((c) => c.score.items.rows_all_correct === 1);
  const everyRowMatched = cases.every((c) => c.score.items.row_recall === 1);
  const bestChar = Math.max(...models.map((m) => m.summary?.character_similarity_pct ?? 0));
  const worstChar = Math.min(...models.map((m) => m.summary?.character_similarity_pct ?? 0));
  push('## Observations', '');
  push(`- Completion: ${okCases.length}/${cases.length} model×image cases produced valid JSON; ${cases.reduce((a, c) => a + c.attempts.length, 0)} total HTTP attempt(s), ${cases.reduce((a, c) => a + Math.max(0, c.attempts.length - 1), 0)} retry(ies).`);
  push(`- Field checks: brand exact in ${brandExact}/${cases.length} cases; product codes exact in ${codeRowsCorrect}/${codeRowsTotal} price-list rows; invoice payable exact in ${payableExact}/${proformaCases.length} and tax exact in ${taxExact}/${proformaCases.length}; all rows field-perfect in ${fullyExactRowCases.length}/${cases.length} cases${fullyExactRowCases.length ? ` (${fullyExactRowCases.map((c) => `\`${c.model}\` × \`${c.image}\``).join(', ')})` : ''}.`);
  push(`- Grounding: ${totalUngrounded} ungrounded numeric field(s) (${totalUngroundedMoney} money, ${totalUngroundedQty} quantity), ${totalCodes} ungrounded code(s), ${totalInv} invented row(s), ${totalSpurious} spurious non-null field(s). Zero ungrounded codes/invented rows means every code and row matched the document; money errors are real OCR misreads counted as ungrounded.`);
  if (everyRowMatched) push('- Row localisation: every GT row was matched in all scored cases (row recall 100%); the errors are at field-value level, not missing/extra rows.');
  push(`- Persian text fidelity (brand/customer/description): character similarity ${worstChar.toFixed(2)}%–${bestChar.toFixed(2)}% across models.`);
  const top = rows[0];
  if (top) {
    const gap = rows[1] ? round(top.weighted_score_pct - rows[1].weighted_score_pct, 2) : null;
    push(`- Weighted-score ranking: ${rows.map((r, i) => `${i + 1}) \`${r.model}\` ${r.weighted_score_pct.toFixed(1)}%`).join(' · ')}${gap !== null ? ` (top gap ${gap.toFixed(2)} pp).` : '.'}`);
  }
  push('- See `results.json` for full per-field matches, grounding details, per-attempt usage and sanitised raw model content.', '');

  push('## Recommendation', '');
  push(...buildRecommendation(results), '');
  push('## Limitations', '');
  push(`- **Synthetic, clean documents only:** ${run.images.length} HTML-rendered PNG(s) (${run.images.map((i) => i.id).join(', ')}), no phone photos, skew, glare, blur, handwriting, stamps, multi-page PDFs or real customer data. Real-world accuracy can be lower.`);
  push(`- **Single run, small sample:** one call per model×image (plus retries if any); ${run.images.length} image(s)/${run.images.reduce((a, i) => a + (i.gt_rows ?? 0), 0)} GT rows total. No variance/confidence interval is estimated; API sampling and provider-side changes can alter results.`);
  push('- **Fixed extraction policy:** one prompt, `thinking` disabled, `temperature=0.1`, `max_tokens` budget; results with reasoning enabled, another prompt or schema could differ. Scoring measures only the 14 schema fields/row fields, not full OCR of every footer/note.');
  push('- **Grounding is set-based:** a numeric/code value counts as grounded if it appears anywhere in the GT grounding set (not necessarily in the right field); order/row matching uses description similarity and can occasionally pair a repeated description with the wrong row.');
  const probeIds = Object.keys(results.availability.live_probes || {});
  const nonProbedTextOnly = avail.filter((r) => r.image_input === false && !r.live_image_probe && !r.benchmarked).map((r) => r.id);
  push(`- **Availability evidence:** ${models.length} model(s) benchmarked live (${models.map((m) => `\`${m.model}\``).join(', ')}).${probeIds.length ? ` Extra live image probe(s): ${probeIds.map((id) => `\`${id}\` HTTP ${results.availability.live_probes[id].http_status}`).join(', ')}.` : ''} Text-only rows not live-probed here rely on the lead probe + \`/models\` snapshot: ${nonProbedTextOnly.length ? nonProbedTextOnly.map((id) => `\`${id}\``).join(', ') : 'none'}.`);
  push('- **Cost:** `usage.opencode.list_cost` and `.allowance` are provider-reported per-call values, not an invoice; the Go subscription fee itself is not included. OpenCode Go is a coding-agent service used here off-label; check ToS/allowance/retention before production use.');
  push('- **No real-device integration test:** this benchmark covers the API/extraction quality only; the app/backend E2E is out of scope.', '');

  push('## Reproduce', '');
  push('```powershell');
  push('# Provide credentials at runtime (never write them into the repo):');
  push("$env:OPENCODE_GO_KEY='<secret>'   # or rely on ../_helpers/opencode-config.json");
  push("$env:OPENCODE_GO_SESSION='<session>'");
  push('node scripts/ocr-lab/v3_vision_scoring.test.mjs');
  push('node scripts/ocr-lab/v3_vision_benchmark.mjs --models glm-5.4,glm-5.3-flash,deepseek-v4.1-flash --images synthetic-invoice,price-list-codes --probe-text-only glm-5.3');
  push('node scripts/ocr-lab/v3_vision_benchmark.mjs --from-results docs/ocr/evidence/v3-benchmark/results.json');
  push('```', '');
  push(`Run: ${ymdHms(run.started_at)} → ${ymdHms(run.finished_at)} (UTC) · Node ${run.node_version} · images GT \`scripts/ocr-lab/gt/v3/\` · evidence [\`results.json\`](results.json).`, '');
  return lines.join('\n');
}

/* ------------------------------------------------------------------ */
/* Main                                                               */
/* ------------------------------------------------------------------ */

async function runReportFromResults(fromResults, cliReport) {
  const results = JSON.parse(readFileSync(fromResults, 'utf8'));
  const reportPath = cliReport === 'none'
    ? null
    : (cliReport && cliReport !== '-' ? path.resolve(process.cwd(), cliReport) : '-');
  const text = redactGeneric(buildReport(results));
  if (!reportPath) {
    console.log('Report disabled (--report none).');
    return;
  }
  if (reportPath === '-') {
    process.stdout.write(text + '\n');
    return;
  }
  mkdirSync(path.dirname(reportPath), { recursive: true });
  writeFileSync(reportPath, text + '\n', 'utf8');
  console.log(`Report regenerated: ${displayPath(reportPath)}`);
}

async function main() {
  const cli = parseCli(process.argv.slice(2));
  if (cli.help) {
    printHelp();
    return;
  }
  const opts = resolveOpts(cli);

  if (opts.fromResults) {
    const reportTarget = cli.report === undefined
      ? path.join(path.dirname(opts.fromResults), 'REPORT.md')
      : cli.report;
    await runReportFromResults(opts.fromResults, reportTarget);
    return;
  }

  // Refuse to put raw model output inside the repo outside ignored scratch dirs.
  const rawRel = path.relative(REPO_ROOT, opts.rawDir);
  if (!rawRel.startsWith('..') && !path.isAbsolute(rawRel)) {
    const first = rawRel.split(path.sep)[0];
    if (!['_work', '.dsh'].includes(first)) {
      throw new Error(`Refusing to write raw responses inside the repository outside _work/: ${displayPath(opts.rawDir)}. Use --raw-dir outside the repo or under _work/.`);
    }
  }

  const config = loadRuntimeConfig(opts.configPath);
  const sanitizer = buildSanitizer(config.secrets);
  const datasets = loadDatasets(opts.imageArgs);
  const metadata = loadModelMetadata(opts.modelsFile);
  const rawDirLabel = displayPath(opts.rawDir);

  console.log(`V3 vision benchmark (runner v${RUNNER_VERSION})`);
  console.log(`  endpoint: ${config.base}/chat/completions`);
  console.log(`  credentials: key<${config.sources.key}> session<${config.sources.session}> base<${config.sources.base}> (values hidden)`);
  console.log(`  models: ${opts.models.join(', ')}`);
  console.log(`  images: ${datasets.map((d) => `${d.id} (${d.width}x${d.height}, sha256 ${d.imageSha256.slice(0, 12)}…)`).join(', ')}`);
  console.log(`  params: max_tokens=${opts.maxTokens}, temperature=${opts.temperature}, thinking=disabled, timeout=${opts.timeoutMs}ms, retries=${opts.retries}`);
  console.log(`  outputs: ${displayPath(opts.out)}${opts.report ? `, ${opts.report === '-' ? 'stdout' : displayPath(opts.report)}` : ''}`);
  console.log(`  raw dir: ${rawDirLabel}`);

  if (opts.dryRun) {
    console.log('DRY RUN: configuration/datasets validated; no network calls made.');
    return;
  }

  const scoringSelfTest = runScoringSelfTest();
  console.log(`  scoring self-test: ${scoringSelfTest.status}${scoringSelfTest.assertions_passed ? ` (${scoringSelfTest.assertions_passed} assertions)` : ''}`);
  if (scoringSelfTest.status === 'failed') throw new Error('Scoring self-test failed; refusing to benchmark.');

  const startedAt = new Date().toISOString();
  mkdirSync(opts.rawDir, { recursive: true });
  const rawManifest = {
    schema: 'v3-vision-raw-manifest/1',
    generated_at: startedAt,
    base_url: config.base,
    note: 'Sanitised raw provider response bodies. No Authorization header, API key or session value is stored.',
    files: [],
  };

  const cases = [];
  for (const model of opts.models) {
    for (const ds of datasets) {
      console.log(`[case] ${model} × ${ds.id}`);
      const c = await runCase({ model, ds, config, opts, sanitizer, rawDir: opts.rawDir, rawManifest, secretList: config.secrets });
      cases.push(c);
      console.log(`    → ${c.status} · weighted ${c.score.composite_pct}% · ${sec(c.latency_ms)} · list ${usd(c.cost.list_cost_usd)}`);
      writeFileSync(path.join(opts.rawDir, 'progress.json'), sanitizer(JSON.stringify({
        updated_at: new Date().toISOString(),
        completed: cases.map((x) => ({ id: x.id, status: x.status, http_status: x.http_status, finish_reason: x.finish_reason, weighted_score_pct: x.score.composite_pct })),
      }, null, 2)) + '\n', 'utf8');
    }
  }

  const probes = {};
  for (const model of opts.probeTextOnly) {
    const ds = datasets[0];
    console.log(`[probe] ${model} × ${ds.id} (text-only image probe)`);
    probes[model] = await runTextOnlyProbe({ model, ds, config, opts, sanitizer, rawDir: opts.rawDir, rawManifest, secretList: config.secrets });
  }

  const modelResults = opts.models.map((model) => buildModelResult(model, cases, metadata));
  const comparison = buildComparison(modelResults, cases, datasets);
  const availability = buildAvailability({ opts, cases, probes, metadata });
  const finishedAt = new Date().toISOString();

  const results = {
    schema: RESULTS_SCHEMA,
    generated_at: finishedAt,
    run: {
      runner_version: RUNNER_VERSION,
      node_version: process.version,
      scoring_version: SCORING_VERSION,
      started_at: startedAt,
      finished_at: finishedAt,
      endpoint: `${config.base}/chat/completions`,
      base_url: config.base,
      user_agent: USER_AGENT,
      config_sources: config.sources,
      config_file: config.configFile,
      config_file_status: config.configFileStatus,
      retries_allowed: opts.retries,
      request: {
        method: 'POST',
        headers: ['Authorization: Bearer <redacted>', 'Content-Type: application/json', 'x-opencode-session: <redacted>', `User-Agent: ${USER_AGENT}`],
        max_tokens: opts.maxTokens,
        truncation_retry_max_tokens: opts.truncationRetryMaxTokens,
        temperature: opts.temperature,
        thinking: { ...THINKING_DISABLED },
        timeout_ms: opts.timeoutMs,
        image_format: 'data:image/png;base64,<png>',
        message_layout: [{ role: 'user', content: [{ type: 'text', text: '<PROMPT>' }, { type: 'image_url', image_url: { url: 'data:image/png;base64,<png>' } }] }],
      },
      prompt: PROMPT,
      scoring: {
        module: 'scripts/ocr-lab/v3_vision_scoring.mjs',
        version: SCORING_VERSION,
        weights: WEIGHTS,
        self_test: scoringSelfTest,
        notes: 'Deterministic; GT from HTML. Row matching by description similarity >= 0.5; absent fields must be null; ungrounded = not printed in GT grounding sets.',
      },
      images: datasets.map((d) => ({
        id: d.id,
        document_type: d.documentType,
        image: displayPath(d.imagePath),
        image_sha256: d.imageSha256,
        width: d.width,
        height: d.height,
        bytes: d.imageBytes,
        gt: displayPath(d.gtPath),
        gt_sha256: d.gtSha256,
        source_html_verified: d.sourceHtmlVerified,
        gt_rows: d.gt.expected.items.length,
      })),
      models_requested: opts.models,
      raw_responses_dir: rawDirLabel,
      raw_responses_note: 'Sanitised raw response bodies saved outside the repo; not part of the committed evidence tree.',
    },
    availability,
    cases,
    models: modelResults,
    comparison,
  };

  const resultsText = sanitizer(JSON.stringify(results, null, 2)) + '\n';
  assertNoSecrets('results.json', resultsText, config.secrets);
  mkdirSync(path.dirname(opts.out), { recursive: true });
  writeFileSync(opts.out, resultsText, 'utf8');

  let reportText = null;
  if (opts.report) {
    reportText = sanitizer(buildReport(results)) + '\n';
    assertNoSecrets('REPORT.md', reportText, config.secrets);
    if (opts.report === '-') process.stdout.write(reportText);
    else {
      mkdirSync(path.dirname(opts.report), { recursive: true });
      writeFileSync(opts.report, reportText, 'utf8');
    }
  }

  rawManifest.finished_at = finishedAt;
  rawManifest.models = opts.models;
  rawManifest.images = datasets.map((d) => d.id);
  rawManifest.probes = Object.keys(probes);
  const manifestText = sanitizer(JSON.stringify(rawManifest, null, 2)) + '\n';
  assertNoSecrets('raw manifest', manifestText, config.secrets);
  writeFileSync(path.join(opts.rawDir, 'manifest.json'), manifestText, 'utf8');

  console.log('');
  console.log(`Done: ${cases.filter((c) => c.status === 'ok').length}/${cases.length} cases valid JSON; ${cases.reduce((a, c) => a + c.attempts.length, 0)} HTTP attempt(s).`);
  console.log(`Ranking (weighted score, mean of 2 images): ${comparison.rankings.by_weighted_score.map((r) => `${r.model} ${r.weighted_score_pct.toFixed(1)}% (${sec(r.latency_ms_mean)}, list ${usd(r.list_cost_usd)})`).join(' | ')}`);
  console.log(`Results: ${displayPath(opts.out)}`);
  if (opts.report && opts.report !== '-') console.log(`Report:  ${displayPath(opts.report)}`);
  console.log(`Raw dir: ${rawDirLabel}`);
}

main().catch((err) => {
  // Never print a key/session or stack that might embed request data.
  console.error(`benchmark failed: ${redactGeneric(truncate(err?.message || err, 2000))}`);
  process.exitCode = 1;
});
