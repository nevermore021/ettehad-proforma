#!/usr/bin/env node
/**
 * Render the V3 vision-benchmark HTML sources with headless Chrome/Edge.
 *
 *   node scripts/ocr-lab/render_v3_images.mjs                 # price list only (default)
 *   node scripts/ocr-lab/render_v3_images.mjs --what all      # price list + invoice
 *   node scripts/ocr-lab/render_v3_images.mjs --what invoice --out-dir <dir>
 *
 * The screenshot profile lives OUTSIDE the repository by default
 * (<repo>/../_work/v3-vision-raw/chrome-profile) so no browser junk can be
 * committed by accident. Pass --profile-dir to override.
 *
 * The synthetic invoice (existing image) is normally NOT overwritten: the
 * benchmark GT pins its SHA-256. Rendering it is only a reproducibility check.
 */
import { spawnSync } from 'node:child_process';
import { copyFileSync, existsSync, mkdirSync, readFileSync } from 'node:fs';
import { createHash } from 'node:crypto';
import path from 'node:path';
import { fileURLToPath } from 'node:url';

const HERE = path.dirname(fileURLToPath(import.meta.url));
const REPO_ROOT = path.resolve(HERE, '..', '..');

function arg(name, fallback) {
  const i = process.argv.indexOf(`--${name}`);
  if (i >= 0 && process.argv[i + 1]) return process.argv[i + 1];
  return fallback;
}
const what = arg('what', 'price-list');
const outDir = path.resolve(REPO_ROOT, arg('out-dir', 'docs/ocr/evidence/v3-benchmark/images'));
const profileDir = path.resolve(arg('profile-dir', path.join(REPO_ROOT, '..', '_work', 'v3-vision-raw', 'chrome-profile')));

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
  'price-list': {
    html: path.join(HERE, 'v3-price-list.html'),
    png: 'price-list-codes.png',
    width: 1000,
    height: 820,
  },
  invoice: {
    html: path.join(REPO_ROOT, 'scripts', 'models', 'ocr-sanity', 'synthetic-invoice.html'),
    png: 'synthetic-invoice.png',
    width: 1000,
    height: 1200,
  },
};

function render(browser, spec, targetDir) {
  mkdirSync(targetDir, { recursive: true });
  const htmlCopy = path.join(targetDir, spec.png.replace(/\.png$/, '.html'));
  const pngPath = path.join(targetDir, spec.png);
  copyFileSync(spec.html, htmlCopy);
  const args = [
    '--headless=new', '--disable-gpu', '--hide-scrollbars', '--no-first-run',
    '--force-device-scale-factor=1.5', `--window-size=${spec.width},${spec.height}`,
    `--user-data-dir=${profileDir}`, `--screenshot=${pngPath}`,
    'file:///' + htmlCopy.replace(/\\/g, '/'),
  ];
  const r = spawnSync(browser, args, { stdio: 'ignore', timeout: 90_000 });
  if (r.error) throw r.error;
  if (!existsSync(pngPath)) throw new Error(`browser did not produce ${pngPath} (exit ${r.status})`);
  const buf = readFileSync(pngPath);
  const sha = createHash('sha256').update(buf).digest('hex');
  const width = buf.readUInt32BE(16);
  const height = buf.readUInt32BE(20);
  console.log(`rendered ${pngPath}`);
  console.log(`  html=${htmlCopy}`);
  console.log(`  sha256=${sha} size=${width}x${height} bytes=${buf.length}`);
  return { pngPath, sha, width, height, bytes: buf.length };
}

if (!['price-list', 'invoice', 'all'].includes(what)) throw new Error(`unknown --what ${what}`);
const browser = findBrowser();
mkdirSync(profileDir, { recursive: true });
console.log(`browser=${browser}`);
console.log(`profile=${profileDir}`);
const results = {};
for (const key of what === 'all' ? ['price-list', 'invoice'] : [what]) {
  results[key] = render(browser, SOURCES[key], outDir);
}
console.log(JSON.stringify(results, null, 2));
