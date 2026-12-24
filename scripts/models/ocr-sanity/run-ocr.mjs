#!/usr/bin/env node
/**
 * OCR sanity check with tesseract.js 6 (WASM) and the exact downloaded tessdata_best models.
 *
 * Prerequisites (outside the repo; nothing is added to package.json):
 *   mkdir C:\important_mohsen\_work\ocr-test && cd C:\important_mohsen\_work\ocr-test
 *   npm init -y && npm install tesseract.js@6
 *
 * Usage:
 *   node scripts/models/ocr-sanity/render-invoice.mjs
 *   node scripts/models/ocr-sanity/run-ocr.mjs [image] [langs] [psm] [tag]
 * Defaults: <OCR_TEST_DIR>/synthetic-invoice.png  fas  3  invoice-fas-psm3
 * Environment: OCR_TEST_DIR (default <repo>/../_work/ocr-test), MODELS_DIR (default <repo>/../_work/models)
 * Outputs: <OCR_TEST_DIR>/out/<tag>.txt, .meta.json, .summary.json (for page-1 images).
 */
import fs from 'node:fs';
import { createRequire } from 'node:module';
import path from 'node:path';
import { fileURLToPath } from 'node:url';

const HERE = path.dirname(fileURLToPath(import.meta.url));
const REPO_ROOT = path.resolve(HERE, '..', '..', '..');
const TEST_DIR = path.resolve(process.env.OCR_TEST_DIR || path.join(REPO_ROOT, '..', '_work', 'ocr-test'));
const MODELS_DIR = path.resolve(process.env.MODELS_DIR || path.join(REPO_ROOT, '..', '_work', 'models'));
const OUT = path.join(TEST_DIR, 'out');
fs.mkdirSync(OUT, { recursive: true });
fs.mkdirSync(path.join(OUT, 'cache'), { recursive: true });

// tesseract.js is installed in OCR_TEST_DIR (not in the repo).
const require = createRequire(path.join(TEST_DIR, 'package.json'));
const { createWorker } = require('tesseract.js');

const image = process.argv[2] || path.join(TEST_DIR, 'synthetic-invoice.png');
const langs = process.argv[3] || 'fas';
const psm = process.argv[4] || '3';
const tag = process.argv[5] || `${path.basename(image, '.png')}-${langs.replace('+', '_')}-psm${psm}`;

const t0 = Date.now();
let lastLog = 0;
const worker = await createWorker(langs, 1, {
  langPath: MODELS_DIR,
  gzip: false,
  cachePath: path.join(OUT, 'cache'),
  cacheMethod: 'none', // always read the exact model from MODELS_DIR, never a stale cache
  logger: (m) => {
    if (m.status === 'recognizing text' && Date.now() - lastLog > 3000) {
      lastLog = Date.now();
      console.log(`  progress ${Math.round(m.progress * 100)}%`);
    }
  },
});
await worker.setParameters({
  tessedit_pageseg_mode: psm,
  preserve_interword_spaces: '1',
  ...(process.env.TESS_WHITELIST ? { tessedit_char_whitelist: process.env.TESS_WHITELIST } : {}),
});
const { data } = await worker.recognize(image, {}, { text: true, blocks: true });
await worker.terminate();
const elapsed = ((Date.now() - t0) / 1000).toFixed(1);

const textFile = path.join(OUT, `${tag}.txt`);
fs.writeFileSync(textFile, data.text, 'utf8');
fs.writeFileSync(path.join(OUT, `${tag}.meta.json`), JSON.stringify({
  image, langs, psm, tag, elapsedSeconds: Number(elapsed), confidence: data.confidence,
  textLength: data.text.length, wordCount: (data.text.match(/\S+/g) || []).length,
  model: 'tessdata_best', provider: 'tesseract.js 6.x (Tesseract WASM, OEM 1 LSTM)',
  textFile,
}, null, 2));

// ---------- helpers for comparing against the PDF's embedded text ----------
const normalize = (s) => s
  .replace(/[\u200c\u200e\u200f\u202a-\u202e\u00ad]/g, '')
  .replace(/[يىئ]/g, 'ی').replace(/ك/g, 'ک').replace(/ة/g, 'ه').replace(/أ|إ|آ/g, 'ا')
  .replace(/[۰-۹]/g, (d) => String('۰۱۲۳۴۵۶۷۸۹'.indexOf(d)))
  .replace(/[٠-٩]/g, (d) => String('٠١٢٣٤٥٦٧٨٩'.indexOf(d)))
  .replace(/[ًٌٍَُِّْـ]/g, '')
  .replace(/[,\u060c،\u066c]/g, '')
  .toLowerCase();

function tokens(s) {
  return normalize(s).match(/[a-z0-9\u0600-\u06ff]+/g) || [];
}

console.log(`tag=${tag} langs=${langs} psm=${psm} elapsed=${elapsed}s chars=${data.text.length} confidence=${data.confidence}`);

// ---------- expected key phrases on page 1 (read manually from the price-list image) ----------
if (path.basename(image).startsWith('page-1')) {
  const compact = normalize(data.text).replace(/\s+/g, '');
  const phraseChecks = [
    'لیست قیمت اتصالات جوشی فولادی صنایع آسیا', 'ایران اتصال', 'شماره لیست', 'PL1405-02',
    '1405/02/22', 'تاریخ', 'سردنده', 'زانویی', 'درجه', 'درزدار', 'سنگین', 'سبک', 'مانیسمان',
    'تعداد در کیمسه', 'فروش به صورت نقدی', 'قیمت قابل مذاکره', 'درخواست زانو',
  ];
  const phraseResults = phraseChecks.map((p) => {
    const np = normalize(p).replace(/\s+/g, '');
    return { phrase: p, found: np.length > 0 && compact.includes(np) };
  });
  const found = phraseResults.filter((x) => x.found).length;

  // token recall against the PDF's embedded text layer (ground truth, order-insensitive)
  let ref = '';
  const spanFile = image.replace(/\.png$/i, '-spans.txt');
  if (fs.existsSync(spanFile)) {
    ref = fs.readFileSync(spanFile, 'utf8').split(/\r?\n/).map((l) => {
      const i = l.indexOf('| ');
      return i >= 0 ? l.slice(i + 2) : '';
    }).join(' ');
  }
  const refTokens = tokens(ref);
  const ocrTokens = tokens(data.text);
  const uniqRef = [...new Set(refTokens)].filter((t) => t.length > 0);
  const ocrSet = new Set(ocrTokens);
  const ocrCounts = new Map();
  for (const t of ocrTokens) ocrCounts.set(t, (ocrCounts.get(t) || 0) + 1);
  const refCounts = new Map();
  for (const t of refTokens) refCounts.set(t, (refCounts.get(t) || 0) + 1);
  let hitUnique = 0, hitMultiset = 0, totalRef = 0;
  for (const t of uniqRef) if (ocrSet.has(t)) hitUnique++;
  for (const [t, c] of refCounts) {
    totalRef += c;
    hitMultiset += Math.min(c, ocrCounts.get(t) || 0);
  }
  const perr = {
    unique: uniqRef.length, hitUnique,
    recallUniquePct: +(100 * hitUnique / Math.max(1, uniqRef.length)).toFixed(1),
    total: totalRef, hitMultiset,
    recallMultisetPct: +(100 * hitMultiset / Math.max(1, totalRef)).toFixed(1),
    missingExamples: uniqRef.filter((t) => !ocrSet.has(t)).slice(0, 30),
  };
  fs.writeFileSync(path.join(OUT, `${tag}.summary.json`), JSON.stringify({
    tag, image, langs, psm, elapsedSeconds: Number(elapsed), confidence: data.confidence,
    chars: data.text.length, words: ocrTokens.length, phraseChecks: phraseResults,
    phrasesFound: `${found}/${phraseResults.length}`, referenceTokenRecall: perr,
  }, null, 2), 'utf8');
  console.log(`phrases ${found}/${phraseResults.length}; reference token recall unique=${perr.recallUniquePct}% (${hitUnique}/${perr.unique}), multiset=${perr.recallMultisetPct}% (${hitMultiset}/${perr.total})`);
  for (const p of phraseResults) if (!p.found) console.log(`  phrase missing: ${JSON.stringify(p.phrase)}`);
}

console.log(`wrote ${textFile}`);
