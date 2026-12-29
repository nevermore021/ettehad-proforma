#!/usr/bin/env node
/**
 * V5 OCR engine research — PyPI / npm package snapshot (public, read-only).
 *
 *   node scripts/ocr-lab/v5_ocr_research_pypi.mjs
 * Writes scripts/ocr-lab/v5_ocr_research_pypi.json.
 *
 * This records install-time dependency metadata, NOT an installation or a
 * benchmark. Wheel sizes are the published file sizes of the latest release;
 * they exclude transitive dependencies and downloaded model weights.
 */
import { writeFile } from 'node:fs/promises';
import { fileURLToPath } from 'node:url';
import path from 'node:path';

const OUT = process.argv[2]
  ? path.resolve(process.argv[2])
  : path.join(path.dirname(fileURLToPath(import.meta.url)), 'v5_ocr_research_pypi.json');

const PYPI = [
  'paddleocr',
  'paddlepaddle',
  'paddlex',
  'docling',
  'mineru',
  'magic-pdf',
  'surya-ocr',
  'easyocr',
  'pytesseract',
  'rapidocr',
  'rapidocr-onnxruntime',
  'torch',
  'transformers',
  'onnxruntime',
  'vllm',
];
const NPM = ['tesseract.js'];
const PYPI_HIGHLIGHT_DEP = [
  'paddlepaddle', 'paddlepaddle-gpu', 'torch', 'torchvision', 'transformers',
  'onnxruntime', 'onnxruntime-gpu', 'opencv-python', 'opencv-python-headless',
  'paddlex', 'docling-ibm-models', 'docling-parse', 'huggingface-hub', 'vllm',
  'easyocr', 'surya-ocr', 'rapidocr', 'mineru', 'pytesseract', 'tesseract',
];

const retrievedAt = new Date().toISOString();

function uploadDate(info) {
  const v = info.info.version;
  const urls = info.urls || [];
  const times = urls.map((u) => u.upload_time_iso_8601).filter(Boolean).sort();
  if (times.length) return times[times.length - 1];
  const rel = info.releases?.[v] || [];
  const rtimes = rel.map((u) => u.upload_time_iso_8601).filter(Boolean).sort();
  return rtimes.length ? rtimes[rtimes.length - 1] : null;
}

function wheelBytes(info) {
  const urls = info.urls || [];
  const wheels = urls.filter((u) => /\.whl$/.test(u.filename));
  return {
    wheels: wheels.length,
    total_wheel_bytes: wheels.reduce((a, u) => a + (u.size || 0), 0),
    largest_wheel: wheels.sort((a, b) => (b.size || 0) - (a.size || 0))[0]
      ? (() => {
          const w = wheels[0];
          return { filename: w.filename, size: w.size, requires_python: w.requires_python || null };
        })()
      : null,
    sdists: urls.filter((u) => !/\.whl$/.test(u.filename)).length,
  };
}

const out = {
  schema: 'azin-ocr-research/package-snapshot/v1',
  note:
    'Latest published package metadata at retrieval time. Dependency names and sizes are ' +
    'install-footprint indicators only; no package was installed for this snapshot and no ' +
    'runtime/accuracy is claimed. Model weights are downloaded separately by most engines.',
  retrieved_at_utc: retrievedAt,
  pypi: {},
  npm: {},
};

for (const pkg of PYPI) {
  try {
    const res = await fetch(`https://pypi.org/pypi/${encodeURIComponent(pkg)}/json`, {
      headers: { 'User-Agent': 'azin-proforma-ocr-research' },
    });
    if (!res.ok) {
      out.pypi[pkg] = { error: `HTTP ${res.status}` };
      console.log(`pypi ${pkg.padEnd(24)} HTTP ${res.status}`);
      continue;
    }
    const j = await res.json();
    const info = j.info;
    const reqs = info.requires_dist || [];
    const names = reqs
      .map((r) => r.split(';')[0].trim().replace(/\[.*\]/, '').replace(/[<>=!~ ].*$/, '').toLowerCase())
      .filter(Boolean);
    const depNames = [...new Set(names)];
    out.pypi[pkg] = {
      version: info.version,
      uploaded_at: uploadDate(j),
      requires_python: info.requires_python,
      license: info.license_expression || (info.license ? String(info.license).split('\n')[0].slice(0, 120) : null),
      summary: info.summary,
      project_urls: info.project_urls || {},
      homepage: info.home_page || info.project_url,
      dependencies: {
        count: depNames.length,
        extra_groups: [...new Set(reqs.map((r) => (r.match(/;\s*extra\s*==\s*['"]([^'"]+)['"]/) || [])[1]).filter(Boolean))],
        highlight: depNames.filter((d) => PYPI_HIGHLIGHT_DEP.includes(d)),
        all: depNames,
      },
      latest_files: wheelBytes(j),
    };
    console.log(
      `pypi ${pkg.padEnd(24)} v${info.version} uploaded=${out.pypi[pkg].uploaded_at} ` +
        `deps=${depNames.length} wheelMB=${(out.pypi[pkg].latest_files.total_wheel_bytes / 1048576).toFixed(1)} ` +
        `py=${info.requires_python}`
    );
  } catch (err) {
    out.pypi[pkg] = { error: String(err?.message || err) };
    console.log(`pypi ${pkg.padEnd(24)} ERROR ${err?.message || err}`);
  }
}

for (const pkg of NPM) {
  try {
    const res = await fetch(`https://registry.npmjs.org/${encodeURIComponent(pkg)}/latest`, {
      headers: { 'User-Agent': 'azin-proforma-ocr-research' },
    });
    if (!res.ok) {
      out.npm[pkg] = { error: `HTTP ${res.status}` };
      continue;
    }
    const j = await res.json();
    out.npm[pkg] = {
      version: j.version,
      license: j.license || null,
      dependencies: Object.keys(j.dependencies || {}),
      dist_unpacked_size: j.dist?.unpackedSize || null,
      dist_tarball_size: j.dist?.fileCount != null ? j.dist?.unpackedSize : null,
      repository: j.repository?.url || null,
    };
    console.log(`npm  ${pkg.padEnd(24)} v${j.version} deps=${Object.keys(j.dependencies || {}).join(',')}`);
  } catch (err) {
    out.npm[pkg] = { error: String(err?.message || err) };
    console.log(`npm  ${pkg.padEnd(24)} ERROR ${err?.message || err}`);
  }
}

out.finished_at_utc = new Date().toISOString();
await writeFile(OUT, JSON.stringify(out, null, 2) + '\n', 'utf8');
console.log(`\nWrote ${OUT}`);
