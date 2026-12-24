#!/usr/bin/env node
/**
 * Render the synthetic Persian invoice HTML with headless Chrome/Edge into
 *   <OCR_TEST_DIR>/synthetic-invoice.png          (Persian digits, U+066C separators)
 *   <OCR_TEST_DIR>/synthetic-invoice-latin.png    (ASCII digits, "," separators)
 * plus the matching .html files.
 *
 * OCR_TEST_DIR defaults to <repo>/../_work/ocr-test (outside the repo).
 * Set BROWSER to an explicit chrome/msedge executable if auto-detection fails.
 */
import { spawnSync } from 'node:child_process';
import { copyFileSync, existsSync, mkdirSync, readFileSync, writeFileSync } from 'node:fs';
import path from 'node:path';
import { fileURLToPath } from 'node:url';

const HERE = path.dirname(fileURLToPath(import.meta.url));
const REPO_ROOT = path.resolve(HERE, '..', '..', '..');
const TEST_DIR = path.resolve(process.env.OCR_TEST_DIR || path.join(REPO_ROOT, '..', '_work', 'ocr-test'));
const SRC_HTML = path.join(HERE, 'synthetic-invoice.html');
mkdirSync(TEST_DIR, { recursive: true });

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

function render(browser, htmlPath, pngPath) {
  const profile = path.join(TEST_DIR, 'chrome-profile');
  const args = [
    '--headless=new', '--disable-gpu', '--hide-scrollbars', '--no-first-run',
    '--force-device-scale-factor=1.5', '--window-size=1000,1200',
    `--user-data-dir=${profile}`, `--screenshot=${pngPath}`,
    'file:///' + htmlPath.replace(/\\/g, '/'),
  ];
  const r = spawnSync(browser, args, { stdio: 'ignore', timeout: 90_000 });
  if (r.error) throw r.error;
  if (!existsSync(pngPath)) throw new Error(`browser did not produce ${pngPath} (exit ${r.status})`);
}

const browser = findBrowser();
const faHtml = path.join(TEST_DIR, 'synthetic-invoice.html');
const faPng = path.join(TEST_DIR, 'synthetic-invoice.png');
copyFileSync(SRC_HTML, faHtml);
render(browser, faHtml, faPng);
console.log(`rendered ${faPng}`);

let latin = readFileSync(faHtml, 'utf8');
const faDigits = '۰۱۲۳۴۵۶۷۸۹';
for (let i = 0; i < 10; i++) latin = latin.split(faDigits[i]).join(String(i));
latin = latin.split('٬').join(',');
const latinHtml = path.join(TEST_DIR, 'synthetic-invoice-latin.html');
const latinPng = path.join(TEST_DIR, 'synthetic-invoice-latin.png');
writeFileSync(latinHtml, latin, 'utf8');
render(browser, latinHtml, latinPng);
console.log(`rendered ${latinPng}`);

const digitsHtml = path.join(TEST_DIR, 'digits-test.html');
const digitsPng = path.join(TEST_DIR, 'digits-test.png');
copyFileSync(path.join(HERE, 'digits-test.html'), digitsHtml);
render(browser, digitsHtml, digitsPng);
console.log(`rendered ${digitsPng}`);
console.log(`test dir: ${TEST_DIR}`);
