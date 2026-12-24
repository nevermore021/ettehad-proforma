#!/usr/bin/env node
/**
 * Batch Tesseract.js runner (one worker per lang+model, reused across images).
 * Used for the GNHK handwriting page/word evaluation where many small crops
 * would otherwise pay worker-init cost per image.
 *
 * Usage: node scripts/ocr-lab/run_tesseract_batch.mjs --jobs jobs.json --out <dir>
 * jobs.json: [{ tag, image, lang, modelDir, psm }]
 * Writes <out>/<tag>.txt, <out>/<tag>.meta.json and <out>/_batch.json.
 */
import fs from 'node:fs';
import path from 'node:path';
import { createRequire } from 'node:module';
import { fileURLToPath } from 'node:url';

const HERE = path.dirname(fileURLToPath(import.meta.url));
const REPO = path.resolve(HERE, '..', '..');
const WORK = path.join(REPO, '_work', 'ocr-lab');
const arg = (n, d) => {
  const i = process.argv.indexOf(`--${n}`);
  return i >= 0 && process.argv[i + 1] ? process.argv[i + 1] : d;
};
const jobsFile = path.resolve(arg('jobs', ''));
const outDir = path.resolve(arg('out', path.join(WORK, 'out', 'handwriting')));
if (!jobsFile || !fs.existsSync(jobsFile)) throw new Error('--jobs file required');
fs.mkdirSync(outDir, { recursive: true });
const jobs = JSON.parse(fs.readFileSync(jobsFile, 'utf8'));
const require = createRequire(path.join(WORK, 'package.json'));
const { createWorker } = require('tesseract.js');

let peakRss = process.memoryUsage().rss;
const sampler = setInterval(() => {
  const m = process.memoryUsage();
  if (m.rss > peakRss) peakRss = m.rss;
}, 40);

const workers = new Map();
const results = [];
for (const job of jobs) {
  const modelDir = path.resolve(job.modelDir || path.join(WORK, 'models', 'best'));
  const key = `${job.lang}|${modelDir}`;
  let entry = workers.get(key);
  let initMs = 0;
  if (!entry) {
    const t = process.hrtime.bigint();
    const worker = await createWorker(job.lang, 1, { langPath: modelDir, gzip: false, cacheMethod: 'none', logger: () => {} });
    initMs = Number(process.hrtime.bigint() - t) / 1e6;
    entry = { worker, initMs };
    workers.set(key, entry);
  }
  await entry.worker.setParameters({
    tessedit_pageseg_mode: String(job.psm ?? 3),
    preserve_interword_spaces: '1',
    user_defined_dpi: '300',
  });
  const t = process.hrtime.bigint();
  const { data } = await entry.worker.recognize(job.image, {}, { text: true });
  const recMs = Number(process.hrtime.bigint() - t) / 1e6;
  const txt = path.join(outDir, `${job.tag}.txt`);
  fs.writeFileSync(txt, data.text, 'utf8');
  const meta = {
    tag: job.tag, engine: 'tesseract.js (Tesseract WASM, OEM 1 LSTM)', lang: job.lang,
    psm: job.psm ?? 3, modelDir: path.basename(modelDir), image: path.relative(REPO, job.image).replaceAll('\\', '/'),
    recognizeMs: Math.round(recMs), workerInitMs: Math.round(initMs), confidence: data.confidence, text: data.text,
  };
  fs.writeFileSync(path.join(outDir, `${job.tag}.meta.json`), JSON.stringify(meta, null, 2), 'utf8');
  results.push(meta);
  console.log(`${job.tag}: ${meta.recognizeMs}ms conf=${Number(data.confidence).toFixed(0)} chars=${data.text.length}`);
}
for (const { worker } of workers.values()) await worker.terminate();
clearInterval(sampler);
fs.writeFileSync(path.join(outDir, '_batch.json'), JSON.stringify({ peakRssMB: Math.round((peakRss / 1048576) * 10) / 10, jobs: results }, null, 2), 'utf8');
console.log(`done ${results.length} jobs, peak rss ${Math.round((peakRss / 1048576) * 10) / 10} MB`);
