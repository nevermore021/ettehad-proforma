#!/usr/bin/env node
/**
 * fetch_models.mjs — download, verify and publish the on-device model files
 * for the Azin Proforma app.
 *
 * The manifest is assets/models/models.json. No secrets are stored here:
 * uploading reads the WPCC key from the environment variable WPCC_KEY.
 *
 * Usage (run from anywhere; paths are relative to this file):
 *   node scripts/models/fetch_models.mjs download
 *   node scripts/models/fetch_models.mjs verify
 *   node scripts/models/fetch_models.mjs upload
 *   node scripts/models/fetch_models.mjs verify-remote
 *   node scripts/models/fetch_models.mjs all            # download + verify + upload + verify-remote
 *   node scripts/models/fetch_models.mjs hf-check       # compare local_ai entry with Hugging Face API
 *   node scripts/models/fetch_models.mjs download-ai    # OPTIONAL 2.48 GB, never commit
 *
 * Environment:
 *   WPCC_KEY         required for `upload` (never pass on the command line)
 *   WPCC_BASE_URL    default https://mohsenfathiai.ir/wp-json/wpcc/v1
 *   MODELS_DIR       default <repo>/../_work/models (outside the repo)
 *   WPCC_UPLOAD_PATH default wp-content/uploads/azin-proforma/models
 *
 * Options:
 *   --only=fas,eng   limit to these manifest ids
 *
 * Node >= 18 (developed on Node 22.11.0). Requires no npm packages.
 */
import { createHash } from 'node:crypto';
import { createReadStream, createWriteStream, existsSync, mkdirSync, readFileSync, renameSync, rmSync, statSync } from 'node:fs';
import { readFile } from 'node:fs/promises';
import path from 'node:path';
import { Readable } from 'node:stream';
import { pipeline } from 'node:stream/promises';
import { fileURLToPath } from 'node:url';

const HERE = path.dirname(fileURLToPath(import.meta.url));
const REPO_ROOT = path.resolve(HERE, '..', '..');
const MANIFEST_PATH = path.join(REPO_ROOT, 'assets', 'models', 'models.json');
const manifest = JSON.parse(readFileSync(MANIFEST_PATH, 'utf8'));

const MODELS_DIR = path.resolve(process.env.MODELS_DIR || path.join(REPO_ROOT, '..', '_work', 'models'));
const WPCC_BASE = (process.env.WPCC_BASE_URL
  || (process.env.SITE_URL ? `${process.env.SITE_URL.replace(/\/+$/, '')}/wp-json/wpcc/v1` : '')
  || 'https://mohsenfathiai.ir/wp-json/wpcc/v1').replace(/\/+$/, '');
const WPCC_UPLOAD_PATH = (process.env.WPCC_UPLOAD_PATH || 'wp-content/uploads/azin-proforma/models').replace(/^\/+|\/+$/g, '');
const USER_AGENT = 'ettehad-proforma-models/1.0 (+https://mohsenfathiai.ir)';
const PUBLIC_BASE = 'https://mohsenfathiai.ir/wp-content/uploads/azin-proforma/models';

const argv = process.argv.slice(2);
let only = null;
const commands = [];
for (const arg of argv) {
  if (arg.startsWith('--only=')) only = arg.slice('--only='.length).split(',').map((s) => s.trim()).filter(Boolean);
  else if (arg === '--help' || arg === '-h') commands.push('help');
  else commands.push(arg);
}
if (commands.length === 0) commands.push('help');

const ocrEntries = () => manifest.ocr.filter((m) => !only || only.includes(m.id));

function human(n) {
  if (n >= 1024 ** 3) return `${(n / 1024 ** 3).toFixed(2)} GiB`;
  if (n >= 1024 ** 2) return `${(n / 1024 ** 2).toFixed(2)} MiB`;
  return `${n} B`;
}

function log(...args) { console.log(...args); }
function fail(msg) { console.error(`ERROR: ${msg}`); process.exitCode = 1; throw new Error(msg); }

async function sha256File(file) {
  const hash = createHash('sha256');
  for await (const chunk of createReadStream(file)) hash.update(chunk);
  return hash.digest('hex');
}

function tempPathFor(file) { return `${file}.part`; }

async function downloadFile(url, dest, expectedSize) {
  mkdirSync(path.dirname(dest), { recursive: true });
  const tmp = tempPathFor(dest);
  rmSync(tmp, { force: true });
  log(`GET ${url}`);
  log(` -> ${dest}`);
  const res = await fetch(url, { redirect: 'follow', headers: { 'User-Agent': USER_AGENT, Accept: '*/*' } });
  if (!res.ok) fail(`download failed: HTTP ${res.status} ${res.statusText} for ${url}`);
  const lenHeader = res.headers.get('content-length');
  if (lenHeader && Number(lenHeader) !== expectedSize) {
    log(`   note: content-length=${lenHeader} (manifest size ${expectedSize})`);
  }
  await pipeline(Readable.fromWeb(res.body), createWriteStream(tmp));
  const size = statSync(tmp).size;
  if (size !== expectedSize) {
    rmSync(tmp, { force: true });
    fail(`size mismatch for ${path.basename(dest)}: got ${size}, expected ${expectedSize}`);
  }
  renameSync(tmp, dest);
  return dest;
}

/* ------------------------------------------------------------------ */
/* download                                                            */
/* ------------------------------------------------------------------ */
async function cmdDownload() {
  mkdirSync(MODELS_DIR, { recursive: true });
  for (const m of ocrEntries()) {
    const dest = path.join(MODELS_DIR, m.file);
    if (existsSync(dest) && statSync(dest).size === m.size && (await sha256File(dest)) === m.sha256) {
      log(`= ${m.file} already present and verified (${m.size} bytes)`);
      continue;
    }
    await downloadFile(m.source_url, dest, m.size);
    const got = await sha256File(dest);
    if (got !== m.sha256) {
      rmSync(dest, { force: true });
      fail(`sha256 mismatch after download for ${m.file}: got ${got}, expected ${m.sha256}`);
    }
    log(`OK ${m.file}  ${m.size} bytes  sha256=${got}`);
  }
  log(`Models directory: ${MODELS_DIR}`);
}

/* ------------------------------------------------------------------ */
/* verify (local)                                                      */
/* ------------------------------------------------------------------ */
async function verifyLocal(throwOnError = true) {
  let ok = true;
  for (const m of ocrEntries()) {
    const dest = path.join(MODELS_DIR, m.file);
    if (!existsSync(dest)) { log(`MISSING ${dest}`); ok = false; continue; }
    const size = statSync(dest).size;
    const sha = await sha256File(dest);
    const good = size === m.size && sha === m.sha256;
    log(`${good ? 'OK  ' : 'FAIL'} ${m.file}  size=${size} (expected ${m.size})  sha256=${sha}`);
    if (!good) { log(`     expected sha256=${m.sha256}`); ok = false; }
  }
  if (!ok && throwOnError) fail('local model verification failed');
  return ok;
}
async function cmdVerify() { if (!(await verifyLocal(false))) process.exitCode = 1; }

/* ------------------------------------------------------------------ */
/* WPCC helpers (key from env only)                                    */
/* ------------------------------------------------------------------ */
function wpccKey() {
  const key = process.env.WPCC_KEY;
  if (!key) fail('WPCC_KEY is not set. Set it in the environment (e.g. $env:WPCC_KEY = ...) — never commit it.');
  return key;
}

async function wpcc(route, { method = 'GET', json, form } = {}) {
  const headers = { Authorization: `Bearer ${wpccKey()}`, 'User-Agent': USER_AGENT, Accept: 'application/json' };
  let body;
  if (json !== undefined) { headers['Content-Type'] = 'application/json'; body = JSON.stringify(json); }
  else if (form) body = form;
  let res;
  try {
    res = await fetch(`${WPCC_BASE}${route}`, { method, headers, body, redirect: 'follow' });
  } catch (err) {
    fail(`WPCC request failed (${method} ${route}): ${err.message}`);
  }
  const text = await res.text();
  let parsed = null;
  try { parsed = JSON.parse(text); } catch { /* not JSON */ }
  return { status: res.status, text, json: parsed, contentType: res.headers.get('content-type') || '' };
}

function bodySnippet(r, n = 500) { return (r.text || '').replace(/\s+/g, ' ').slice(0, n); }
function looksLikeExists(r) {
  if (!r) return false;
  const s = `${r.json?.code || ''} ${r.text || ''}`.toLowerCase();
  return /exist|already|duplicate|موجود/.test(s);
}

async function dirExists(remoteDir) {
  const r = await wpcc(`/files?path=${encodeURIComponent(remoteDir)}`);
  return r.status === 200;
}

async function ensureRemoteDir(remoteDir) {
  if (await dirExists(remoteDir)) { log(`= remote dir exists: ${remoteDir}`); return; }
  const parent = path.posix.dirname(remoteDir);
  const name = path.posix.basename(remoteDir);
  if (parent && parent !== '.' && parent !== remoteDir && !(await dirExists(parent))) {
    await ensureRemoteDir(parent);
  }
  log(`POST /files/mkdir ${parent} / ${name}`);
  const r = await wpcc('/files/mkdir', { method: 'POST', json: { path: parent, name } });
  log(` -> HTTP ${r.status} ${bodySnippet(r, 240)}`);
  if (!(r.status === 200 || r.status === 201) && !looksLikeExists(r)) fail(`mkdir failed for ${remoteDir}: HTTP ${r.status}`);
  if (!(await dirExists(remoteDir))) fail(`remote dir still missing after mkdir: ${remoteDir}`);
}

/* ------------------------------------------------------------------ */
/* upload + verify-remote                                              */
/* ------------------------------------------------------------------ */
async function cmdUpload() {
  wpccKey();
  log(`WPCC base: ${WPCC_BASE}`);
  log(`Upload path: ${WPCC_UPLOAD_PATH}`);
  if (!(await verifyLocal(false))) fail('refusing to upload: local files missing or corrupt (run download first)');
  await ensureRemoteDir(WPCC_UPLOAD_PATH);

  for (const m of ocrEntries()) {
    const local = path.join(MODELS_DIR, m.file);
    const bytes = await readFile(local);
    const form = new FormData();
    form.append('path', WPCC_UPLOAD_PATH);
    form.append('file', new Blob([bytes], { type: 'application/octet-stream' }), m.file);
    log(`UPLOAD ${m.file} (${bytes.length} bytes) -> ${WPCC_UPLOAD_PATH}/${m.file}`);
    const r = await wpcc('/files/upload', { method: 'POST', form });
    log(` -> HTTP ${r.status} ${bodySnippet(r, 600)}`);
    if (!(r.status === 200 || r.status === 201)) {
      if (looksLikeExists(r)) log('   note: remote file already exists; will rely on verify-remote to confirm content.');
      else fail(`upload failed for ${m.file}: HTTP ${r.status}`);
    }
  }
  log('Upload step finished. Run `verify-remote` to confirm sizes/hashes over HTTP.');
}

async function cmdVerifyRemote() {
  let ok = true;
  for (const m of ocrEntries()) {
    const url = m.url;
    log(`GET ${url}`);
    let res;
    try {
      res = await fetch(url, { redirect: 'follow', headers: { 'User-Agent': USER_AGENT, Accept: '*/*' } });
    } catch (err) { log(`  FAIL network error: ${err.message}`); ok = false; continue; }
    const ct = res.headers.get('content-type') || '';
    const cl = res.headers.get('content-length');
    const ce = res.headers.get('content-encoding');
    const buf = Buffer.from(await res.arrayBuffer());
    const sha = createHash('sha256').update(buf).digest('hex');
    const isHtml = /text\/html/i.test(ct) || (buf.length > 0 && buf[0] === 0x3c /* '<' */);
    const good = res.status === 200 && buf.length === m.size && sha === m.sha256 && !isHtml && (ce || !cl || Number(cl) === m.size);
    log(`  HTTP ${res.status}  content-type=${ct || '(none)'}  content-length=${cl ?? '(none)'}  bytes=${buf.length}  sha256=${sha}`);
    if (isHtml) log('  FAIL: server returned HTML instead of the model file');
    if (buf.length !== m.size) log(`  FAIL: size ${buf.length} != expected ${m.size}`);
    if (sha !== m.sha256) log(`  FAIL: sha256 != expected ${m.sha256}`);
    log(good ? `  OK ${m.file} matches manifest` : `  FAIL ${m.file}`);
    if (!good) ok = false;
    if (!url.startsWith(PUBLIC_BASE)) log(`  note: URL is not under ${PUBLIC_BASE}`);
  }
  if (!ok) process.exitCode = 1;
  return ok;
}

/* ------------------------------------------------------------------ */
/* Hugging Face metadata check for the optional local AI model         */
/* ------------------------------------------------------------------ */
async function cmdHfCheck() {
  let ok = true;
  for (const m of manifest.local_ai) {
    const api = `https://huggingface.co/api/models/${m.repo}?blobs=true`;
    log(`GET ${api}`);
    const res = await fetch(api, { headers: { 'User-Agent': USER_AGENT, Accept: 'application/json' } });
    if (!res.ok) { log(`  FAIL HTTP ${res.status}`); ok = false; continue; }
    const j = await res.json();
    const sib = (j.siblings || []).find((s) => s.rfilename === m.file);
    if (!sib) { log(`  FAIL ${m.file} not found in HF repo`); ok = false; continue; }
    const lfsSha = sib.lfs?.sha256 || sib.lfs?.oid;
    log(`  repo=${j.id}  revision=${j.sha}  license=${j.cardData?.license}`);
    log(`  file=${sib.rfilename}  size=${sib.size}  lfs_sha256=${lfsSha}`);
    if (sib.size !== m.size) { log(`  FAIL size differs from manifest (${m.size})`); ok = false; }
    if (lfsSha && lfsSha !== m.sha256) { log(`  FAIL sha256 differs from manifest (${m.sha256})`); ok = false; }
    if (!lfsSha) log('  note: no LFS oid returned; cannot compare sha256');
    if ((j.cardData?.license || '').toLowerCase() !== String(m.license).toLowerCase()) { log(`  FAIL license differs from manifest (${m.license})`); ok = false; }
    if (ok) log('  OK metadata matches manifest');
  }
  if (!ok) process.exitCode = 1;
}

/* ------------------------------------------------------------------ */
/* OPTIONAL: download the 2.48 GB local AI model                       */
/* ------------------------------------------------------------------ */
async function cmdDownloadAi() {
  for (const m of manifest.local_ai) {
    const dest = path.join(MODELS_DIR, m.file);
    log(`Local AI model (${human(m.size)}). This is optional and is never committed to git.`);
    if (existsSync(dest) && statSync(dest).size === m.size) {
      const sha = await sha256File(dest);
      log(`${sha === m.sha256 ? '=' : '!'} ${dest} already exists; sha256=${sha} (expected ${m.sha256})`);
      if (sha !== m.sha256) fail('existing local AI file has the wrong sha256');
      continue;
    }
    await downloadFile(m.url, dest, m.size);
    const sha = await sha256File(dest);
    if (sha !== m.sha256) { rmSync(dest, { force: true }); fail(`sha256 mismatch for ${m.file}: ${sha}`); }
    log(`OK ${m.file}  ${m.size} bytes  sha256=${sha}`);
  }
}

/* ------------------------------------------------------------------ */
function usage() {
  log(`Azin Proforma model tool

  node scripts/models/fetch_models.mjs <command> [--only=fas,eng]

  Commands:
    download        download OCR traineddata from the official source_url into MODELS_DIR
    verify          verify local OCR files vs assets/models/models.json (size + sha256)
    upload          POST the OCR files to WPCC (needs WPCC_KEY in env)
    verify-remote   GET the public WordPress URLs and verify size + sha256 + content-type
    all             download, verify, upload, verify-remote
    hf-check        compare the local_ai entry with the live Hugging Face API
    download-ai     OPTIONAL: download gemma-4-E2B-it.litertlm (2.48 GB)

  MODELS_DIR=${MODELS_DIR}
  manifest=${MANIFEST_PATH}
  WPCC_BASE=${WPCC_BASE}  (override with WPCC_BASE_URL)
  WPCC upload path=${WPCC_UPLOAD_PATH}  (override with WPCC_UPLOAD_PATH)

  WPCC_KEY is read only from the environment and is never printed or stored.`);
}

async function main() {
  for (const cmd of commands) {
    switch (cmd) {
      case 'download': await cmdDownload(); break;
      case 'verify': await cmdVerify(); break;
      case 'upload': await cmdUpload(); break;
      case 'verify-remote': await cmdVerifyRemote(); break;
      case 'all': await cmdDownload(); await verifyLocal(); await cmdUpload(); await cmdVerifyRemote(); break;
      case 'hf-check': await cmdHfCheck(); break;
      case 'download-ai': await cmdDownloadAi(); break;
      case 'help': usage(); break;
      default: fail(`unknown command: ${cmd} (try --help)`);
    }
  }
}

main().catch((err) => {
  if (!process.exitCode) process.exitCode = 1;
  if (!/^ERROR:/.test(err?.message || '')) console.error(`ERROR: ${err?.stack || err}`);
});
