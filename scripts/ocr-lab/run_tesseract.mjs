#!/usr/bin/env node
/**
 * Tesseract.js runner for the OCR lab benchmark.
 *
 * Uses the project-external tesseract.js installation staged in
 * `_work/ocr-lab/node_modules` (copied from `_work/ocr-test/node_modules`;
 * tesseract.js 6.0.1, Tesseract WASM, OEM 1 = LSTM only).
 *
 * Usage:
 *   node scripts/ocr-lab/run_tesseract.mjs \
 *     --image _work/ocr-lab/images/synthetic-invoice.png \
 *     --lang fas --model-dir _work/ocr-lab/models/best --psm 3 \
 *     --tag best-fas-psm3 --out _work/ocr-lab/out/tess
 *
 * Writes <out>/<tag>.txt and <out>/<tag>.meta.json (timing, peak RSS,
 * confidence, model SHA-256, engine versions).
 */
import fs from 'node:fs';
import crypto from 'node:crypto';
import path from 'node:path';
import { createRequire } from 'node:module';
import { fileURLToPath } from 'node:url';

const HERE = path.dirname(fileURLToPath(import.meta.url));
const REPO = path.resolve(HERE, '..', '..');
const WORK = path.join(REPO, '_work', 'ocr-lab');

function arg(name, def) {
  const i = process.argv.indexOf(`--${name}`);
  return i >= 0 && process.argv[i + 1] ? process.argv[i + 1] : def;
}
const image = path.resolve(arg('image', path.join(WORK, 'images', 'synthetic-invoice.png')));
const lang = arg('lang', 'fas');
const modelDir = path.resolve(arg('model-dir', path.join(WORK, 'models', 'best')));
const psm = arg('psm', '3');
const tag = arg('tag', `tess-${lang.replace('+', '_')}-psm${psm}`);
const outDir = path.resolve(arg('out', path.join(WORK, 'out', 'tess')));
const dpi = arg('dpi', '300');
const extra = arg('extra', '');
fs.mkdirSync(outDir, { recursive: true });

const require = createRequire(path.join(WORK, 'package.json'));
const { createWorker } = require('tesseract.js');
const tessjsVersion = JSON.parse(
  fs.readFileSync(path.join(WORK, 'node_modules', 'tesseract.js', 'package.json'), 'utf8')
).version;
const corePkg = JSON.parse(
  fs.readFileSync(path.join(WORK, 'node_modules', 'tesseract.js-core', 'package.json'), 'utf8')
);

const langFiles = lang.split('+').map((l) => ({
  lang: l,
  file: path.join(modelDir, `${l}.traineddata`),
}));
for (const lf of langFiles) {
  if (!fs.existsSync(lf.file)) throw new Error(`missing model ${lf.file}`);
  lf.size = fs.statSync(lf.file).size;
  lf.sha256 = crypto.createHash('sha256').update(fs.readFileSync(lf.file)).digest('hex');
}
const imageSha256 = crypto.createHash('sha256').update(fs.readFileSync(image)).digest('hex');

let peakRss = process.memoryUsage().rss;
let peakHeap = process.memoryUsage().heapUsed;
const sampler = setInterval(() => {
  const m = process.memoryUsage();
  if (m.rss > peakRss) peakRss = m.rss;
  if (m.heapUsed > peakHeap) peakHeap = m.heapUsed;
}, 40);

const t0 = process.hrtime.bigint();
const worker = await createWorker(lang, 1, {
  langPath: modelDir,
  gzip: false,
  cacheMethod: 'none',
  logger: () => {},
});
const tInit = process.hrtime.bigint();
await worker.setParameters({
  tessedit_pageseg_mode: String(psm),
  preserve_interword_spaces: '1',
  user_defined_dpi: String(dpi),
  ...(extra ? { tessedit_char_whitelist: extra } : {}),
});
const { data } = await worker.recognize(image, {}, { text: true, blocks: true });
const t1 = process.hrtime.bigint();
await worker.terminate();
const t2 = process.hrtime.bigint();
clearInterval(sampler);

const ms = (a, b) => Number(b - a) / 1e6;
const textFile = path.join(outDir, `${tag}.txt`);
fs.writeFileSync(textFile, data.text, 'utf8');
const meta = {
  tag,
  engine: 'tesseract.js (Tesseract WASM, OEM 1 LSTM)',
  engineVersion: tessjsVersion,
  tesseractCoreVersion: corePkg.version,
  nodeVersion: process.version,
  image: path.relative(REPO, image).replaceAll('\\', '/'),
  imageSha256,
  lang,
  psm: Number(psm),
  modelVariant: path.basename(modelDir),
  models: langFiles.map(({ lang: l, file, size, sha256 }) => ({
    lang: l,
    file: path.basename(file),
    sizeBytes: size,
    sha256,
  })),
  params: { preserve_interword_spaces: '1', user_defined_dpi: Number(dpi), whitelist: extra || null },
  ms: {
    total: Math.round(ms(t0, t1)),
    init: Math.round(ms(t0, tInit)),
    recognize: Math.round(ms(tInit, t1)),
    terminate: Math.round(ms(t1, t2)),
  },
  peakRssMB: Math.round((peakRss / 1048576) * 10) / 10,
  peakHeapMB: Math.round((peakHeap / 1048576) * 10) / 10,
  confidence: data.confidence,
  textLength: data.text.length,
  wordCount: (data.text.match(/\S+/g) || []).length,
  textFile: path.relative(REPO, textFile).replaceAll('\\', '/'),
};
fs.writeFileSync(path.join(outDir, `${tag}.meta.json`), JSON.stringify(meta, null, 2), 'utf8');
console.log(
  `${tag}: ${meta.ms.total} ms (init ${meta.ms.init}, rec ${meta.ms.recognize}) ` +
    `rss ${meta.peakRssMB} MB conf ${Number(data.confidence).toFixed(1)} chars ${data.text.length}`
);
