#!/usr/bin/env node
/**
 * Build the Azin Proforma API plugin ZIP and deploy it with WPCC.
 *
 * Usage: node scripts/deploy-backend.mjs
 *
 * Credentials are read from env WPCC_KEY or, when absent, from
 * ../.secrets/secrets.json relative to the repository root (never printed).
 * Optional env: AZIN_BASE_URL (default https://mohsenfathiai.ir),
 * AZIN_SECRETS_FILE.
 */
import fs from 'node:fs';
import path from 'node:path';
import zlib from 'node:zlib';
import crypto from 'node:crypto';
import { fileURLToPath } from 'node:url';

const ROOT = path.resolve(path.dirname(fileURLToPath(import.meta.url)), '..');
const PLUGIN_DIR = path.join(ROOT, 'backend', 'wordpress-plugin');
const SLUG = 'azin-proforma-api';
const MAIN_FILE = `${SLUG}.php`;
const DIST_DIR = path.join(ROOT, 'backend', 'dist');
const ZIP_PATH = path.join(DIST_DIR, `${SLUG}.zip`);
const BASE = (process.env.AZIN_BASE_URL || 'https://mohsenfathiai.ir').replace(/\/+$/, '');

function loadSecrets() {
  if (process.env.WPCC_KEY) return { wpcc_key: process.env.WPCC_KEY };
  const file = process.env.AZIN_SECRETS_FILE || path.resolve(ROOT, '..', '.secrets', 'secrets.json');
  return JSON.parse(fs.readFileSync(file, 'utf8'));
}

/* ----------------------------- ZIP writer ----------------------------- */

const CRC_TABLE = (() => {
  const table = new Uint32Array(256);
  for (let n = 0; n < 256; n++) {
    let c = n;
    for (let k = 0; k < 8; k++) c = c & 1 ? 0xedb88320 ^ (c >>> 1) : c >>> 1;
    table[n] = c >>> 0;
  }
  return table;
})();

function crc32(buf) {
  let c = 0xffffffff;
  for (let i = 0; i < buf.length; i++) c = CRC_TABLE[(c ^ buf[i]) & 0xff] ^ (c >>> 8);
  return (c ^ 0xffffffff) >>> 0;
}

function dosDateTime(date) {
  const year = Math.max(1980, date.getFullYear());
  return {
    time: ((date.getHours() & 0x1f) << 11) | ((date.getMinutes() & 0x3f) << 5) | ((Math.floor(date.getSeconds() / 2)) & 0x1f),
    date: (((year - 1980) & 0x7f) << 9) | (((date.getMonth() + 1) & 0x0f) << 5) | (date.getDate() & 0x1f),
  };
}

function buildZip(entries) {
  const chunks = [];
  const central = [];
  let offset = 0;
  const { time, date } = dosDateTime(new Date());
  for (const entry of entries) {
    const nameBuf = Buffer.from(entry.name, 'utf8');
    const raw = entry.data;
    const crc = crc32(raw);
    const data = zlib.deflateRawSync(raw, { level: 9 });
    const local = Buffer.alloc(30);
    local.writeUInt32LE(0x04034b50, 0);
    local.writeUInt16LE(20, 4);
    local.writeUInt16LE(0x0800, 6); // UTF-8 file names
    local.writeUInt16LE(8, 8); // deflate
    local.writeUInt16LE(time, 10);
    local.writeUInt16LE(date, 12);
    local.writeUInt32LE(crc, 14);
    local.writeUInt32LE(data.length, 18);
    local.writeUInt32LE(raw.length, 22);
    local.writeUInt16LE(nameBuf.length, 26);
    local.writeUInt16LE(0, 28);
    chunks.push(local, nameBuf, data);

    const cd = Buffer.alloc(46);
    cd.writeUInt32LE(0x02014b50, 0);
    cd.writeUInt16LE(0x031e, 4); // made by: UNIX, 3.0
    cd.writeUInt16LE(20, 6);
    cd.writeUInt16LE(0x0800, 8);
    cd.writeUInt16LE(8, 10);
    cd.writeUInt16LE(time, 12);
    cd.writeUInt16LE(date, 14);
    cd.writeUInt32LE(crc, 16);
    cd.writeUInt32LE(data.length, 20);
    cd.writeUInt32LE(raw.length, 24);
    cd.writeUInt16LE(nameBuf.length, 28);
    cd.writeUInt16LE(0, 30); // extra
    cd.writeUInt16LE(0, 32); // comment
    cd.writeUInt16LE(0, 34); // disk
    cd.writeUInt16LE(0, 36); // internal attrs
    cd.writeUInt32LE((0o100644 << 16) >>> 0, 38); // external attrs: regular file 0644
    cd.writeUInt32LE(offset, 42);
    central.push(cd, nameBuf);
    offset += local.length + nameBuf.length + data.length;
  }
  const centralBuf = Buffer.concat(central);
  const eocd = Buffer.alloc(22);
  eocd.writeUInt32LE(0x06054b50, 0);
  eocd.writeUInt16LE(0, 4);
  eocd.writeUInt16LE(0, 6);
  eocd.writeUInt16LE(entries.length, 8);
  eocd.writeUInt16LE(entries.length, 10);
  eocd.writeUInt32LE(centralBuf.length, 12);
  eocd.writeUInt32LE(offset, 16);
  eocd.writeUInt16LE(0, 20);
  return Buffer.concat([...chunks, centralBuf, eocd]);
}

function collectFiles(dir, base = dir) {
  const out = [];
  for (const name of fs.readdirSync(dir).sort()) {
    if (name.startsWith('.')) continue;
    const full = path.join(dir, name);
    const stat = fs.statSync(full);
    if (stat.isDirectory()) out.push(...collectFiles(full, base));
    else if (stat.isFile()) out.push({ name: `${SLUG}/${path.relative(base, full).split(path.sep).join('/')}`, data: fs.readFileSync(full) });
  }
  return out;
}

function buildZipFile() {
  const mainPath = path.join(PLUGIN_DIR, MAIN_FILE);
  const header = fs.readFileSync(mainPath, 'utf8');
  const configPhp = fs.readFileSync(path.join(PLUGIN_DIR, 'includes', 'config.php'), 'utf8');
  const headerVersion = header.match(/^\s*\*\s*Version:\s*([0-9]+\.[0-9]+\.[0-9]+)\s*$/m);
  const configVersion = configPhp.match(/define\(\s*'AZIN_PROFORMA_VERSION'\s*,\s*'([^']+)'\s*\)/);
  if (
    !/^\s*<\?php/.test(header) ||
    !headerVersion ||
    !configVersion ||
    headerVersion[1] !== configVersion[1]
  ) {
    throw new Error(`Unexpected plugin header in ${MAIN_FILE}`);
  }
  const files = collectFiles(PLUGIN_DIR);
  if (!files.some((f) => f.name === `${SLUG}/${MAIN_FILE}`)) throw new Error('Main plugin file missing from ZIP');
  const zip = buildZip(files);
  fs.mkdirSync(DIST_DIR, { recursive: true });
  fs.writeFileSync(ZIP_PATH, zip);
  return { count: files.length, size: zip.length, sha256: crypto.createHash('sha256').update(zip).digest('hex') };
}

/* ------------------------------- WPCC ------------------------------- */

async function wpcc(secrets, apiPath, { method = 'GET', json, form } = {}) {
  const headers = { Authorization: `Bearer ${secrets.wpcc_key}`, Accept: 'application/json' };
  let body;
  if (json !== undefined) {
    headers['Content-Type'] = 'application/json';
    body = JSON.stringify(json);
  } else if (form) {
    body = form;
  }
  const res = await fetch(`${BASE}/wp-json${apiPath}`, { method, headers, body });
  const text = await res.text();
  let data;
  try { data = JSON.parse(text); } catch { data = text.slice(0, 2000); }
  return { status: res.status, data };
}

function summarizeInstall(data) {
  if (!data || typeof data !== 'object') return String(data).slice(0, 500);
  const pick = {};
  for (const key of ['success', 'message', 'plugin', 'file', 'slug', 'version', 'status', 'active', 'error', 'code']) {
    if (key in data) pick[key] = data[key];
  }
  if (Array.isArray(data.errors)) pick.errors = data.errors;
  return JSON.stringify(Object.keys(pick).length ? pick : data).slice(0, 1200);
}

async function main() {
  const buildOnly = process.argv.includes('--build-only');
  const secrets = buildOnly ? {} : loadSecrets();
  if (!buildOnly && !secrets.wpcc_key) throw new Error('Missing WPCC key');

  const built = buildZipFile();
  console.log(`Built ${path.relative(ROOT, ZIP_PATH)} (${built.count} files, ${built.size} bytes, sha256=${built.sha256})`);
  if (buildOnly) return;

  const form = new FormData();
  form.append('file', new Blob([fs.readFileSync(ZIP_PATH)], { type: 'application/zip' }), `${SLUG}.zip`);
  const install = await wpcc(secrets, '/wpcc/v1/plugins/install', { method: 'POST', form });
  console.log(`install -> HTTP ${install.status} ${summarizeInstall(install.data)}`);
  // Continue to activation even if install reports "already exists"/reinstall nuance;
  // the following verification determines real success.
  if (install.status >= 500) process.exitCode = 1;

  const activate = await wpcc(secrets, '/wpcc/v1/plugins/action', {
    method: 'POST',
    json: { file: `${SLUG}/${MAIN_FILE}`, action: 'activate' },
    headers: {},
  });
  console.log(`activate -> HTTP ${activate.status} ${summarizeInstall(activate.data)}`);
  if (activate.status >= 400) process.exitCode = 1;

  const plugins = await wpcc(secrets, '/wpcc/v1/plugins');
  let active = false;
  if (plugins.status === 200 && Array.isArray(plugins.data?.items)) {
    const info = plugins.data.items.find((p) => p.file === `${SLUG}/${MAIN_FILE}`);
    active = Boolean(info && info.active);
    console.log(`plugins -> HTTP ${plugins.status} ${info ? JSON.stringify({ file: info.file, version: info.version, active: info.active }) : 'NOT FOUND'}`);
  } else {
    console.log(`plugins -> HTTP ${plugins.status} (unexpected response shape)`);
  }

  const healthRes = await fetch(`${BASE}/wp-json/azin/v1/health`);
  const healthText = await healthRes.text();
  console.log(`health -> HTTP ${healthRes.status} ${healthText.slice(0, 400)}`);
  if (!active || healthRes.status !== 200) process.exitCode = 1;
  console.log(process.exitCode ? 'DEPLOY FAILED' : 'DEPLOY OK');
}

main().catch((err) => {
  console.error('deploy error:', err && err.message ? err.message : err);
  process.exit(1);
});
