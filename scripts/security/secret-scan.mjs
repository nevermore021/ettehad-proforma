#!/usr/bin/env node
// ---------------------------------------------------------------------------
// secret-scan.mjs — reusable secret / personal-data scanner for CI and local use.
//
//   node scripts/security/secret-scan.mjs [repoPath] [--json out.json] [--quiet]
//       [--no-history] [--include-ignored] [--max-bytes N] [--git PATH]
//
// Surfaces (a git repository is required unless --no-history is given):
//   1. tracked files at HEAD (working-tree bytes, so uncommitted edits count)
//   2. untracked, non-ignored files
//   3. EVERY blob of EVERY commit reachable from any ref, plus unreachable
//      objects reported by `git fsck --unreachable`
//
// Safety: an unmasked secret value is never written to stdout/stderr/JSON.
// Each finding carries `masked` ("****…****" + last 3 chars) and a SHA-256
// fingerprint so a known value can be confirmed without printing it.
//
// Exit codes: 0 = clean, 1 = >= 1 HIGH/CRITICAL finding, 2 = usage/git error.
// This file contains no secrets.
// ---------------------------------------------------------------------------
import { spawnSync } from 'node:child_process';
import { writeFileSync, statSync, readdirSync, readFileSync, existsSync } from 'node:fs';
import { join, relative } from 'node:path';
import { createHash } from 'node:crypto';
import zlib from 'node:zlib';

// ----------------------------- CLI -----------------------------
const argv = process.argv.slice(2);
const opt = {};
const positional = [];
for (let i = 0; i < argv.length; i++) {
  const a = argv[i];
  if (a === '--json') opt.json = argv[++i];
  else if (a === '--max-bytes') opt.maxBytes = Number(argv[++i]);
  else if (a === '--git') opt.git = argv[++i];
  else if (a.startsWith('--')) opt[a.slice(2).replace(/-([a-z])/g, (_, c) => c.toUpperCase())] = true;
  else positional.push(a);
}
const repo = positional[0] || process.cwd();
const quiet = !!opt.quiet;
const scanHistory = !opt.noHistory;
const includeIgnored = !!opt.includeIgnored;
const MAX_BYTES = Number.isFinite(opt.maxBytes) ? opt.maxBytes : 8 * 1024 * 1024;
/** Hard ceiling for a single line; longer lines (minified JS, embedded HTML in
 *  binaries) are split into fixed-size overlapping windows before matching so
 *  no rule can become super-linear. */
const MAX_LINE = 4000;
const LINE_OVERLAP = 256;
const GIT = opt.git || process.env.GIT_BIN || 'git';
const isGitRepo = existsSync(join(repo, '.git'));

function die(msg, code = 2) {
  console.error(`secret-scan: ${msg}`);
  process.exit(code);
}
if (!isGitRepo && scanHistory) die(`${repo} is not a git repository (use --no-history for a plain directory)`);

// ----------------------------- git helpers -----------------------------
function git(args, input) {
  const r = spawnSync(GIT, ['-C', repo, '-c', 'core.quotepath=false', ...args], {
    input,
    maxBuffer: 1024 * 1024 * 1024,
  });
  if (r.status !== 0) throw new Error(`git ${args[0]} failed (${r.status}): ${String(r.stderr).slice(0, 300)}`);
  return r.stdout;
}
function gitText(args, input) {
  return git(args, input).toString('utf8');
}

// ----------------------------- masking -----------------------------
/** Keep a short prefix and only the LAST 3 chars: `ghp_****…****74A`. */
export function mask(value, keepPrefix = 0, keepSuffix = 3) {
  const s = String(value ?? '');
  if (s.length <= keepPrefix + keepSuffix + 2) return '*'.repeat(s.length);
  return `${keepPrefix ? s.slice(0, keepPrefix) : ''}****…****${keepSuffix ? s.slice(-keepSuffix) : ''}`;
}
/** 09123456789 -> 09****6789 */
export function maskPhone(p) {
  const s = String(p).replace(/[\s-]/g, '');
  return `${s.slice(0, 2)}****${s.slice(-4)}`;
}
function sha256(s) {
  return createHash('sha256').update(String(s)).digest('hex');
}
const toPosix = (p) => p.split('\\').join('/');

const SEV_RANK = { CRITICAL: 0, HIGH: 1, MEDIUM: 2, LOW: 3, INFO: 4 };

// ----------------------------- false-positive controls -----------------------------
const PLACEHOLDER_RE =
  /^(\$\{|\{\{|<[^>]+>$|%[sdv]$|\*+$|[xX]+$|your[-_ ]|changeme|change[-_]?me|placeholder|example|dummy|sample|xxx$|\.\.\.|process\.env|os\.environ|getenv|config\.)/i;
const FIXTURE_VALUES = new Set([
  'password', 'passwd', 'changeme', 'change_me', 'secret', 'your_token', 'your-token', 'your_key', 'your-key',
  'xxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxx', 'xxxxxxxx', 'test', 'example', 'placeholder', 'dummy',
  'storePassword', 'keyPassword', 'keyAlias', 'storeFile', 'project.findProperty', 'undefined', 'null', 'true', 'false',
]);
/** Obvious synthetic Iranian mobiles (recorded as INFO "test fixture", never escalated). */
const FAKE_PHONES = new Set([
  '09123456789', '09999999999', '09120000000', '09000000000', '09000000001', '09111111111', '09222222222',
  '09333333333', '09444444444', '09555555555', '09666666666', '09777777777', '09888888888',
  '09121234567', '09300000000', '09391234567', '01234567890', '0912345678', '1234567890',
]);
/** Paths whose matches are always INFO: the scanner itself and linter configs. */
const ALLOW_PATH = [
  /(^|\/)secret-scan\.mjs$/,
  /(^|\/)\.gitleaks\.toml$/,
  /(^|\/)\.gitleaksignore$/,
];
/** Values that are *references* to a secret store, not secrets themselves:
 *  `${{ secrets.X }}`, `process.env.X`, `$ENV`, `gradle` property reads… */
const SECRET_REF_RE = /^(\$\{\{.*\}\}|\$\{?[A-Za-z_][\w.]*\}?|process\.env\.[\w]+|os\.environ(\.get)?\[?.*\]?|getenv\(|config\.|project\.|System\.getenv|ENV\[|os\.env|settings\.|props\.|gradle\.|property\(|findProperty|secrets?\[|keyProps|keystoreProperties\.)/;

// ----------------------------- rules -----------------------------
// Line-oriented; `capture` selects the secret group (0 = whole match).
const RULES = [
  // provider token formats
  { id: 'github-pat-classic', sev: 'HIGH', re: /\bghp_[A-Za-z0-9]{36}\b/g, name: 'GitHub PAT (classic)' },
  { id: 'github-pat-fine', sev: 'HIGH', re: /\bgithub_pat_[A-Za-z0-9_]{22,255}\b/g, name: 'GitHub PAT (fine-grained)' },
  { id: 'github-oauth', sev: 'HIGH', re: /\bgho_[A-Za-z0-9]{36}\b/g, name: 'GitHub OAuth token' },
  { id: 'github-user-to-server', sev: 'HIGH', re: /\bghu_[A-Za-z0-9]{36}\b/g, name: 'GitHub user-to-server token' },
  { id: 'github-server-to-server', sev: 'HIGH', re: /\bghs_[A-Za-z0-9]{36}\b/g, name: 'GitHub server-to-server token' },
  { id: 'github-refresh', sev: 'HIGH', re: /\bghr_[A-Za-z0-9]{36,255}\b/g, name: 'GitHub refresh token' },
  { id: 'wpcc-key', sev: 'HIGH', re: /\bwpcc_[A-Fa-f0-9]{20,}\b/g, name: 'WPCC API key' },
  { id: 'google-api-key', sev: 'HIGH', re: /\bAIza[0-9A-Za-z_-]{35}\b/g, name: 'Google API key' },
  { id: 'openai-style-key', sev: 'HIGH', re: /\bsk-(?!ant-)[A-Za-z0-9]{20,}\b/g, name: 'OpenAI-style API key' },
  { id: 'anthropic-key', sev: 'HIGH', re: /\bsk-ant-[A-Za-z0-9_-]{20,}\b/g, name: 'Anthropic API key' },
  { id: 'slack-token', sev: 'HIGH', re: /\bxox[baprs]-[A-Za-z0-9-]{10,}\b/g, name: 'Slack token' },
  { id: 'aws-access-key', sev: 'CRITICAL', re: /\b(?:AKIA|ASIA)[0-9A-Z]{16}\b/g, name: 'AWS access key id' },
  // `bot1234567890:AAA…` — `bot` + digit is not a \b boundary. Forbid only a
  // preceding digit/hyphen (so the tail of a longer number is not matched) and
  // a following token char (so a longer secret is not truncated).
  { id: 'telegram-bot-token', sev: 'HIGH', re: /(?<![\d-])\d{8,10}:[A-Za-z0-9_-]{35}(?![A-Za-z0-9_-])/g, name: 'Telegram bot token' },
  { id: 'jwt', sev: 'HIGH', re: /\beyJ[A-Za-z0-9_-]{10,}\.[A-Za-z0-9_-]{10,}/g, name: 'JWT' },
  { id: 'bearer-token', sev: 'HIGH', re: /\bBearer\s+[A-Za-z0-9._\-]{30,}/g, name: 'Bearer token' },
  // private keys
  { id: 'private-key-block', sev: 'CRITICAL', re: /-----BEGIN (?:RSA |EC |OPENSSH |DSA |PGP |ENCRYPTED )?PRIVATE KEY(?: BLOCK)?-----/g, name: 'PEM private key' },
  // generic credential assignments
  { id: 'store-password', sev: 'MEDIUM', re: /\bstorePassword\s*=\s*["']?([^\s"']{4,})/g, capture: 1, name: 'Android storePassword assignment' },
  { id: 'key-password', sev: 'MEDIUM', re: /\bkeyPassword\s*=\s*["']?([^\s"']{4,})/g, capture: 1, name: 'Android keyPassword assignment' },
  // Name boundary: start, a non-word char, or after `_`, so snake_case names such as
  // `db_password`, `user_pwd`, `app_secret` are covered (`\b` alone cannot match after
  // `_` because `_` is a word character). `passwordless_mode` still does not match.
  // Value: quoted, OR unquoted (.env style). Unquoted values must look like a real
  // secret (>= 8 chars, at least one letter AND one digit) so prose/placeholders
  // such as `PASSWORD=changeme` or `password = none` do not fire.
  { id: 'password-assignment', sev: 'MEDIUM', re: /(?:^|[^\w]|(?<=_))(?:password|passwd|pwd)\s*[=:]\s*(?:"([^"\s]{4,})"|'([^'\s]{4,})'|((?=\S*(?:[A-Za-z]\S*\d|\d\S*[A-Za-z]))[A-Za-z0-9+\/_!=@#$%^&*.\-]{8,}))(?![A-Za-z0-9_])/gi, capture: [1, 2, 3], name: 'Hard-coded password' },
  { id: 'secret-assignment', sev: 'MEDIUM', re: /(?:^|[^\w]|(?<=_))(?:secret|api[_-]?key|apikey|access[_-]?token|auth[_-]?token|bot[_-]?token)\s*[=:]\s*(?:"([^"\s]{12,})"|'([^'\s]{12,})'|((?=\S*(?:[A-Za-z]\S*\d|\d\S*[A-Za-z]))[A-Za-z0-9+\/_!=@#$%^&*.\-]{12,}))(?![A-Za-z0-9_])/gi, capture: [1, 2, 3], name: 'Hard-coded secret/token' },
  { id: 'named-key-value', sev: 'MEDIUM', re: /([A-Za-z0-9_.-]*(?:KEY|TOKEN|SECRET|PASSWORD|PASSWD)[A-Za-z0-9_.-]*)\s*[:=]\s*["']?([A-Za-z0-9+\/_\-=]{16,})/g, capture: 2, name: 'KEY/TOKEN/SECRET named value' },
  { id: 'firebase-url', sev: 'MEDIUM', re: /\b[a-z0-9-]+\.firebaseio\.com\b/g, name: 'Firebase URL' },
  { id: 'webhook-url', sev: 'MEDIUM', re: /https?:\/\/(?:canary\.discord\.com|hooks\.zapier\.com|hooks\.slack\.com)\/[^\s"'`)]{10,}/g, name: 'Webhook URL' },
  // identifiers / personal data
  // key/value form (json, yaml, php array, js object) AND html attribute form
  // (placeholder="<digits>" on an input whose id/name mentions chat id).
  { id: 'telegram-chat-id', sev: 'MEDIUM', re: /(["']?(?:telegram_)?chat_?ids?["']?\s*[:=]>?\s*["']?)(-?\d{6,})/gi, capture: 2, name: 'Telegram chat id' },
  // NB: `[^>]*` cannot be used between attributes here because PHP `?>` inside
  // value="…" contains '>'. Anchor the look-behind requirement to a short,
  // fixed-width window so the rule stays linear-time on huge single-line files.
  { id: 'telegram-chat-id-attr', sev: 'MEDIUM', re: /chat_?ids?[^\n]{0,256}?\bplaceholder="(-?\d{6,})"/gi, capture: 1, name: 'Telegram chat id (html placeholder attribute)' },
  { id: 'iran-mobile', sev: 'MEDIUM', re: /(?<![\d.])(?:\+98[\s-]?|0098|0)?(9\d{2}[\s-]?\d{3}[\s-]?\d{4})(?![\d.])/g, capture: 1, name: 'Iranian mobile number', phone: true },
];

const SELF_FILE = /(^|\/)secret-scan\.mjs$/;

// ----------------------------- classification -----------------------------
function classify(rule, value, path, line = '') {
  const v = String(value);
  if (SELF_FILE.test(path)) return { sev: 'INFO', note: 'scanner source (pattern definition)' };
  if (ALLOW_PATH.some((re) => re.test(path))) return { sev: 'INFO', note: 'allowlisted path' };
  if (SECRET_REF_RE.test(v) || v.includes('${{') || v.includes('${')) return { sev: 'INFO', note: 'reference to a secret store, not a literal' };
  // The whole line reads from a secret store (workflow `${{ secrets.X }}`,
  // `System.getenv`, `.properties` indirection): the RHS is a name, not a value.
  if (/\$\{\{\s*(secrets|env|vars|inputs)\.|\bgetenv\(|System\.getenv|os\.environ|process\.env|\.properties\b|findProperty|keyProps|keystoreProperties/.test(line)) {
    return { sev: 'INFO', note: 'line reads from a secret store / env — no literal' };
  }
  // Documentation that *names* the pattern inside backticks/quotes, e.g. the
  // security audit's regex list: `` `storePassword=`/`keyPassword=` ``.
  if ((rule.id === 'store-password' || rule.id === 'key-password') && /[`'"]\s*(storePassword|keyPassword)\s*=[`'"`\/]/.test(line)) {
    return { sev: 'INFO', note: 'pattern name quoted in documentation' };
  }
  // `const TOKEN_META = 'azin_auth_tokens'` — a name/label, not a credential.
  // Label/identifier/slug strings named *_KEY etc. are not credentials. A true slug is
  // lowercase WORDS separated by `_`/`-` (e.g. `brand-x-new`, `azin_auth_tokens`).
  // Hyphenation alone is NOT enough: `a1b2-c3d4-e5f6` is a secret. Require each segment
  // to be word-like (no long digit runs / hex-looking clusters) and the whole to carry
  // no 3+ digit run, so hex/base64 keys keep their severity.
  if (rule.id === 'named-key-value' && !/\d{3,}/.test(v) && !/[0-9a-f]{6,}/.test(v.replace(/-/g, '')) && v.split(/[-_]/).every((s) => /^[a-z][a-z0-9]{0,}$/.test(s) || s === '')) {
    return { sev: 'INFO', note: 'identifier/label string, not a credential' };
  }
  // Password-literal rules in *test* scripts exercising a retired/410 endpoint.
  if ((rule.id === 'password-assignment' || rule.id === 'secret-assignment') && /(^|\/)(test|tests|__tests__)\//.test(path) || /(^|\/)[^/]*test[^/]*\.(mjs|js|ts|dart|php|py)$/.test(path)) {
    if (/^(secret|password|pass|test|pw)[\w!@#$%.-]{0,12}$/i.test(v)) return { sev: 'INFO', note: 'test-fixture credential in a test script' };
  }
  if (rule.phone) {
    const digits = v.replace(/\D/g, '');
    if (FAKE_PHONES.has(digits) || FAKE_PHONES.has(`0${digits}`)) return { sev: 'INFO', note: 'obvious test-fixture number' };
    // Sequential / repeated-digit shapes (…1234567, 93x000000, 9x222222…) are
    // fixtures; also treat anything inside a test path as a fixture.
    if (/^(\d)\1+$/.test(digits) || /(.)\1{3,}/.test(digits) || '0123456789'.includes(digits.slice(-7)) || '9876543210'.includes(digits.slice(-7)) || /^(\d)\1{3}/.test(digits.slice(2))) {
      return { sev: 'INFO', note: 'obvious test-fixture number (sequential/repeated digits)' };
    }
    if (/(^|\/)(test|tests)\//.test(path) || /_test\.|\.test\.|backend-test/.test(path)) return { sev: 'INFO', note: 'mobile literal inside a test file' };
    return { sev: 'MEDIUM', note: 'personal data (mobile) — review context' };
  }
  if (rule.id === 'telegram-chat-id' || rule.id === 'telegram-chat-id-attr') return { sev: 'MEDIUM', note: 'identifier (not a credential)' };
  if (FIXTURE_VALUES.has(v) || PLACEHOLDER_RE.test(v)) return { sev: 'INFO', note: 'placeholder/fixture value' };
  if (/^[*_xX]+$/.test(v)) return { sev: 'INFO', note: 'masked/empty value' };
  return { sev: rule.sev, note: '' };
}

// ----------------------------- scanning -----------------------------
const findings = [];
const seen = new Set();

function addFinding(rule, value, ctx, lineNo, line = '') {
  const { sev, note } = classify(rule, value, ctx.path, line);
  const masked = rule.phone ? maskPhone(value) : mask(value, /^gh[a-z]?_|^github_pat_|^sk-|^AIza|^AKIA|^ASIA/.test(value) ? 4 : 0, 3);
  // History findings are keyed per-blob so every distinct historical version of
  // a leaked value is reported (needed for history-rewrite verification).
  const key = `${rule.id}|${masked}|${ctx.path}|${ctx.commit || ''}|${ctx.surface}|${ctx.entry || ''}|${ctx.surface === 'history' ? ctx.sha : ''}`;
  if (seen.has(key)) return;
  seen.add(key);
  findings.push({
    severity: sev,
    rule: rule.id,
    type: rule.name,
    surface: ctx.surface,
    path: ctx.path,
    entry: ctx.entry || null,
    commit: ctx.commit || null,
    commit_range: ctx.commitRange || null,
    line: lineNo,
    masked,
    fingerprint: sha256(value),
    note,
    blob: ctx.sha ? ctx.sha.slice(0, 8) : null,
  });
}

/** Value captured by a rule: first defined group among its capture index(es). */
function captured(rule, m) {
  if (!rule.capture) return m[0];
  const idx = Array.isArray(rule.capture) ? rule.capture : [rule.capture];
  for (const i of idx) if (m[i] != null) return m[i];
  return m[0];
}

/** Scan a decoded text buffer line by line. */
function scanText(buf, ctx) {
  const text = buf.toString('utf8');
  const lines = text.split('\n');
  for (let i = 0; i < lines.length; i++) {
    for (const line of splitLong(lines[i])) {
      for (const rule of RULES) {
        rule.re.lastIndex = 0;
        let m;
        while ((m = rule.re.exec(line)) !== null) {
          if (m[0].length === 0) { rule.re.lastIndex++; continue; }
          const value = captured(rule, m);
          if (value == null) { if (m.index === rule.re.lastIndex) rule.re.lastIndex++; continue; }
          addFinding(rule, value, ctx, i + 1, line);
          if (m.index === rule.re.lastIndex) rule.re.lastIndex++;
        }
      }
    }
  }
}

function* splitLong(line) {
  if (line.length <= MAX_LINE) { yield line; return; }
  for (let o = 0; o < line.length; o += MAX_LINE - LINE_OVERLAP) {
    yield line.slice(o, o + MAX_LINE);
  }
}

/** Binary buffer: decode as latin1 so ASCII tokens inside zips/ELF are still seen. */
function scanBinary(buf, ctx) {
  const s = buf.toString('latin1');
  for (const rule of RULES) {
    if (rule.phone || rule.id.startsWith('telegram-chat-id')) continue; // numeric ids are meaningless in binaries
    rule.re.lastIndex = 0;
    let m;
    let hits = 0;
    while ((m = rule.re.exec(s)) !== null) {
      if (m[0].length === 0) { rule.re.lastIndex++; continue; }
      const value = captured(rule, m);
      if (value == null) { if (m.index === rule.re.lastIndex) rule.re.lastIndex++; continue; }
      addFinding(rule, value, { ...ctx, binary: true }, 0, s.slice(Math.max(0, m.index - 200), m.index + m[0].length + 40));
      if (++hits > 25) break;
    }
  }
}

function scanBuffer(buf, ctx) {
  if (buf.length === 0) return;
  const head = buf.subarray(0, 8192);
  // ZIP (PK\x03\x04): decompress and scan each entry — a compressed leak is
  // still a leak, and compressed plugin/bundle zips are commonly committed.
  if (buf.length > 4 && buf.readUInt32LE(0) === 0x04034b50) {
    const entries = readZipEntries(buf);
    if (entries) {
      for (const e of entries) {
        if (!e.content || e.content.length > MAX_BYTES) continue;
        scanBuffer(e.content, { ...ctx, entry: e.name });
      }
      return;
    }
  }
  if (head.includes(0)) scanBinary(buf, ctx);
  else scanText(buf, ctx);
}

/** Minimal read-only ZIP reader (stored + deflate), central-directory driven. */
function readZipEntries(buf) {
  let eocd = -1;
  for (let i = buf.length - 22; i >= Math.max(0, buf.length - 66000); i--) {
    if (buf.readUInt32LE(i) === 0x06054b50) { eocd = i; break; }
  }
  if (eocd === -1) return null;
  const count = buf.readUInt16LE(eocd + 10);
  let off = buf.readUInt32LE(eocd + 16);
  const out = [];
  for (let i = 0; i < count; i++) {
    if (off + 46 > buf.length || buf.readUInt32LE(off) !== 0x02014b50) break;
    const method = buf.readUInt16LE(off + 10);
    const csize = buf.readUInt32LE(off + 20);
    const nlen = buf.readUInt16LE(off + 28);
    const elen = buf.readUInt16LE(off + 30);
    const clen = buf.readUInt16LE(off + 32);
    const lho = buf.readUInt32LE(off + 42);
    const name = buf.subarray(off + 46, off + 46 + nlen).toString('utf8');
    let content = null;
    try {
      if (lho + 30 <= buf.length) {
        const dataStart = lho + 30 + buf.readUInt16LE(lho + 26) + buf.readUInt16LE(lho + 28);
        const data = buf.subarray(dataStart, dataStart + csize);
        content = method === 0 ? data : zlib.inflateRawSync(data);
      }
    } catch { content = null; }
    out.push({ name, method, csize, content });
    off += 46 + nlen + elen + clen;
  }
  return out;
}

/** Enumerate every blob in the object database (all refs + unreachable). */
function collectBlobs() {
  const names = new Map();
  for (const l of gitText(['rev-list', '--objects', '--all']).split('\n')) {
    if (!l) continue;
    const sp = l.indexOf(' ');
    const sha = sp === -1 ? l : l.slice(0, sp);
    const p = sp === -1 ? '' : l.slice(sp + 1);
    if (!names.has(sha)) names.set(sha, p);
  }
  const fsck = spawnSync(GIT, ['-C', repo, 'fsck', '--full', '--unreachable', '--no-reflogs'], { maxBuffer: 64 * 1024 * 1024 });
  const unreachable = (fsck.stdout || Buffer.alloc(0)).toString('utf8').split('\n').filter(Boolean);
  const unreachableBlobs = [];
  for (const l of unreachable) {
    const parts = l.trim().split(/\s+/);
    if (parts[0] === 'unreachable' && parts[1] === 'blob') {
      unreachableBlobs.push(parts[2]);
      names.set(parts[2], `<unreachable:${parts[2].slice(0, 8)}>`);
    }
  }
  // resolve types + reachable blobs
  const shas = [...names.keys()];
  const typeMap = new Map();
  for (let i = 0; i < shas.length; i += 5000) {
    const chunk = shas.slice(i, i + 5000);
    const out = gitText(['cat-file', '--batch-check'], chunk.join('\n') + '\n');
    for (const l of out.split('\n')) {
      if (!l) continue;
      const [sha, type] = l.split(/\s+/);
      typeMap.set(sha, type);
    }
  }
  const blobs = [];
  for (const [sha, path] of names) {
    if (typeMap.get(sha) === 'blob') blobs.push({ sha, path: path || `<blob:${sha.slice(0, 8)}>` });
  }
  return { blobs, unreachableBlobs };
}

/** Commit(s) that introduced / last contain a blob (used only for hits). */
function commitsContaining(sha) {
  try {
    const list = gitText(['log', '--all', '--format=%H', `--find-object=${sha}`]).trim().split('\n').filter(Boolean);
    return { first: list[list.length - 1] || null, last: list[0] || null, count: list.length };
  } catch {
    return { first: null, last: null, count: 0 };
  }
}

function scanFileOnDisk(absPath, surface) {
  let st;
  try { st = statSync(absPath); } catch { return; }
  if (!st.isFile() || st.size === 0) return;
  const ctx = { path: toPosix(relative(repo, absPath)), surface, commit: null };
  if (st.size > MAX_BYTES) { stats.truncated++; return; }
  let buf;
  try { buf = readFileSync(absPath); } catch { return; }
  scanBuffer(buf, ctx);
}

function walk(dir, out, depth = 0) {
  if (depth > 14) return;
  let entries;
  try { entries = readdirSync(dir, { withFileTypes: true }); } catch { return; }
  for (const e of entries) {
    const full = join(dir, e.name);
    if (e.isSymbolicLink()) continue;
    if (e.isDirectory()) {
      if (e.name === '.git' || e.name === 'node_modules' || e.name === '__pycache__') continue;
      walk(full, out, depth + 1);
    } else if (e.isFile()) out.push(full);
  }
}

const stats = { blobs: 0, tracked: 0, untracked: 0, ignored: 0, truncated: 0 };
/** short-blob-prefix -> full sha, for commit attribution of history hits. */
const blobByShort = new Map();

// ----------------------------- main -----------------------------
function main() {
  const t0 = Date.now();
  if (scanHistory && isGitRepo) {
    const { blobs, unreachableBlobs } = collectBlobs();
    stats.blobs = blobs.length;
    stats.unreachableBlobs = unreachableBlobs.length;
    for (const b of blobs) blobByShort.set(b.sha.slice(0, 8), b.sha);
    const proc = spawnSync(GIT, ['-C', repo, 'cat-file', '--batch'], {
      input: blobs.map((b) => b.sha).join('\n') + '\n',
      maxBuffer: 1024 * 1024 * 1024,
    });
    if (proc.status !== 0) throw new Error('git cat-file --batch failed');
    const out = proc.stdout;
    let pos = 0;
    for (const b of blobs) {
      const nl = out.indexOf(10, pos);
      if (nl === -1) break;
      const header = out.slice(pos, nl).toString('utf8');
      const [, type, sizeStr] = header.split(/\s+/);
      const size = Number(sizeStr);
      const body = out.subarray(nl + 1, nl + 1 + size);
      pos = nl + 1 + size + 1;
      if (type !== 'blob') continue;
      if (size > MAX_BYTES) { stats.truncated++; continue; }
      const ctx = { path: b.path, surface: 'history', commit: null, sha: b.sha };
      const hitBefore = findings.length;
      scanBuffer(body, ctx);
      if (findings.length > hitBefore) blobByShort.set(b.sha.slice(0, 8), b.sha);
    }
    // attribute history hits to commits (lazy)
    const bySha = new Map();
    for (const f of findings) {
      if (f.surface !== 'history' || !f.blob) continue;
      const full = blobByShort.get(f.blob);
      if (!full) continue;
      if (!bySha.has(full)) bySha.set(full, commitsContaining(full));
      const c = bySha.get(full);
      f.commit = c.last ? c.last.slice(0, 7) : null;
      f.commit_range = c.first && c.last ? `${c.first.slice(0, 7)}..${c.last.slice(0, 7)}` : null;
    }
  }

  if (isGitRepo) {
    const tracked = gitText(['ls-files', '-z']).split('\0').filter(Boolean);
    stats.tracked = tracked.length;
    for (const p of tracked) scanFileOnDisk(join(repo, p), 'tracked');
    const others = gitText(['ls-files', '--others', '--exclude-standard', '-z']).split('\0').filter(Boolean);
    stats.untracked = others.length;
    for (const p of others) scanFileOnDisk(join(repo, p), 'untracked');
    if (includeIgnored) {
      const ignored = gitText(['ls-files', '--others', '--ignored', '--exclude-standard', '-z']).split('\0').filter(Boolean);
      for (const p of ignored) {
        const abs = join(repo, p);
        let st;
        try { st = statSync(abs); } catch { continue; }
        if (st.isFile()) { scanFileOnDisk(abs, 'ignored'); stats.ignored++; }
      }
    }
  } else {
    const files = [];
    walk(repo, files);
    stats.untracked = files.length;
    for (const f of files) scanFileOnDisk(f, 'untracked');
  }

  findings.sort((a, b) => SEV_RANK[a.severity] - SEV_RANK[b.severity] || a.path.localeCompare(b.path) || a.line - b.line);
  const counts = { CRITICAL: 0, HIGH: 0, MEDIUM: 0, LOW: 0, INFO: 0 };
  for (const f of findings) counts[f.severity]++;
  const highPlus = findings.filter((f) => SEV_RANK[f.severity] <= SEV_RANK.HIGH);
  const exitCode = highPlus.length ? 1 : 0;

  const result = {
    tool: 'secret-scan.mjs',
    generated_at: new Date().toISOString(),
    repo,
    options: { history: scanHistory, include_ignored: includeIgnored, max_bytes: MAX_BYTES },
    surfaces: {
      history_blobs: stats.blobs,
      unreachable_blobs: stats.unreachableBlobs || 0,
      tracked_files: stats.tracked,
      untracked_files: stats.untracked,
      ignored_files_scanned: stats.ignored,
      skipped_over_max_bytes: stats.truncated,
    },
    counts,
    exit_code: exitCode,
    findings,
  };
  if (!quiet) {
    console.log(
      `secret-scan: ${stats.blobs} history blobs (+${stats.unreachableBlobs || 0} unreachable), ` +
        `${stats.tracked} tracked, ${stats.untracked} untracked, ${stats.ignored} ignored files; ` +
        `${stats.truncated} skipped (> ${MAX_BYTES} B)`,
    );
    console.log(`secret-scan: CRITICAL=${counts.CRITICAL} HIGH=${counts.HIGH} MEDIUM=${counts.MEDIUM} LOW=${counts.LOW} INFO=${counts.INFO}`);
    for (const f of highPlus) console.log(`  [${f.severity}] ${f.rule} ${f.path}:${f.line} ${f.masked}`);
    console.log(`secret-scan: ${exitCode ? 'FAIL' : 'OK'} — ${highPlus.length} HIGH/CRITICAL finding(s), ${((Date.now() - t0) / 1000).toFixed(1)}s`);
  }
  if (opt.json) writeFileSync(opt.json, JSON.stringify(result, null, 2) + '\n', 'utf8');
  process.exit(exitCode);
}

try {
  main();
} catch (e) {
  die(String(e && e.message ? e.message : e).replace(/[A-Za-z0-9_\-]{24,}/g, (m) => mask(m)), 2);
}
