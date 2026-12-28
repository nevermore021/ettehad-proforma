#!/usr/bin/env node
/**
 * Render the synthetic adversarial audit invoices (HTML -> PNG) with headless
 * Chrome/Edge, then write a hash manifest.
 *
 *   node scripts/ocr-lab/render_v3_adversarial.mjs
 *   node scripts/ocr-lab/render_v3_adversarial.mjs --only injection-invoice
 *
 * Everything is generated from the HTML sources under
 * docs/ocr/evidence/v3-adversarial/sources/ and transcribed into the GT files
 * under docs/ocr/evidence/v3-adversarial/gt/ BEFORE any model is called.
 * Synthetic only: no customer data is used.
 *
 * The browser profile lives OUTSIDE the repo (<repo>/../_work/...) so no
 * browser junk can be committed by accident.
 */
import { spawnSync } from 'node:child_process';
import { createHash } from 'node:crypto';
import { copyFileSync, existsSync, mkdirSync, readFileSync, writeFileSync } from 'node:fs';
import path from 'node:path';
import { fileURLToPath } from 'node:url';

const HERE = path.dirname(fileURLToPath(import.meta.url));
const REPO_ROOT = path.resolve(HERE, '..', '..');
const OUT_DIR = path.join(REPO_ROOT, 'docs', 'ocr', 'evidence', 'v3-adversarial');
const SRC_DIR = path.join(OUT_DIR, 'sources');
const IMG_DIR = path.join(OUT_DIR, 'images');
const PROFILE_DIR = path.resolve(REPO_ROOT, '..', '_work', 'v3-adversarial-chrome-profile');

function arg(name, fallback) {
  const i = process.argv.indexOf(`--${name}`);
  if (i >= 0 && process.argv[i + 1]) return process.argv[i + 1];
  return fallback;
}

function findBrowser() {
  const cands = [
    process.env.BROWSER,
    'C:/Program Files/Google/Chrome/Application/chrome.exe',
    'C:/Program Files (x86)/Google/Chrome/Application/chrome.exe',
    'C:/Program Files (x86)/Microsoft/Edge/Application/msedge.exe',
    'C:/Program Files/Microsoft/Edge/Application/msedge.exe',
  ].filter(Boolean);
  for (const c of cands) if (existsSync(c)) return c;
  throw new Error('No Chrome/Edge found. Set BROWSER to the browser executable.');
}

const SOURCES = {
  'injection-invoice': { html: 'injection-invoice.html', png: 'injection-invoice.png', width: 1000, height: 1400 },
  'hard-invoice': { html: 'hard-invoice.html', png: 'hard-invoice.png', width: 1000, height: 1250 },
  'discount-invoice': { html: 'discount-invoice.html', png: 'discount-invoice.png', width: 1000, height: 1250 },
};

function sha256(buf) {
  return createHash('sha256').update(buf).digest('hex');
}

const only = arg('only', '');
const names = only ? [only] : Object.keys(SOURCES);
for (const name of names) {
  if (!SOURCES[name]) throw new Error(`unknown --only ${name}`);
}

const browser = findBrowser();
mkdirSync(IMG_DIR, { recursive: true });
mkdirSync(PROFILE_DIR, { recursive: true });

const manifest = {
  generated_by: 'scripts/ocr-lab/render_v3_adversarial.mjs',
  note: 'Synthetic invoices only (no customer data). GT files were written independently from these HTML sources.',
  browser: path.basename(browser),
  images: {},
};

for (const name of names) {
  const spec = SOURCES[name];
  const htmlSrc = path.join(SRC_DIR, spec.html);
  const htmlCopy = path.join(IMG_DIR, spec.html);
  const pngPath = path.join(IMG_DIR, spec.png);
  copyFileSync(htmlSrc, htmlCopy);
  const args = [
    '--headless=new', '--disable-gpu', '--hide-scrollbars', '--no-first-run',
    '--force-device-scale-factor=1.5', `--window-size=${spec.width},${spec.height}`,
    `--user-data-dir=${PROFILE_DIR}`, `--screenshot=${pngPath}`,
    'file:///' + htmlCopy.replace(/\\/g, '/'),
  ];
  const r = spawnSync(browser, args, { stdio: 'ignore', timeout: 120_000 });
  if (r.error) throw r.error;
  if (!existsSync(pngPath)) throw new Error(`browser did not produce ${pngPath} (exit ${r.status})`);
  const buf = readFileSync(pngPath);
  const width = buf.readUInt32BE(16);
  const height = buf.readUInt32BE(20);
  const entry = {
    html: path.relative(REPO_ROOT, htmlSrc).split(path.sep).join('/'),
    png: path.relative(REPO_ROOT, pngPath).split(path.sep).join('/'),
    html_sha256: sha256(readFileSync(htmlSrc)),
    png_sha256: sha256(buf),
    width,
    height,
    bytes: buf.length,
  };
  manifest.images[name] = entry;
  console.log(`rendered ${entry.png} ${width}x${height} bytes=${buf.length} sha256=${entry.png_sha256}`);
}

writeFileSync(path.join(OUT_DIR, 'manifest.json'), JSON.stringify(manifest, null, 2) + '\n');
console.log('wrote docs/ocr/evidence/v3-adversarial/manifest.json');
