#!/usr/bin/env node
/**
 * Publish a signed Android release:
 *  1. Upload the arm64 APK to WordPress (directly, or split into <64 MB parts).
 *  2. Write wp-content/uploads/azin-proforma/update.json for the in-app updater.
 *  3. Write a static, Persian download page under uploads/azin-proforma/download/.
 *  4. Optionally create/update the GitHub Release and upload APK/AAB/checksums.
 *  5. Verify the live update endpoint and the uploaded artifacts by downloading
 *     them and comparing size + SHA-256.
 *
 * Credentials are read from env (WPCC_KEY, GITHUB_TOKEN) or from the external
 * secrets file (`AZIN_SECRETS_FILE`, default ../.secrets/secrets.json relative
 * to the repo). They are never written to the repo or printed.
 *
 * Usage:
 *   node scripts/publish-release.mjs --apk app/build/.../app-release.apk \
 *     --aab app/build/.../app-release.aab --version 1.0.0 --build 2 --tag v1.0.0 \
 *     --notes docs/CHANGELOG.md --github [--target <commit-sha>]
 */
import fs from 'node:fs';
import path from 'node:path';
import crypto from 'node:crypto';
import { fileURLToPath } from 'node:url';
import { reconcileGitHubReleaseAssets } from './lib/github_release_assets.mjs';
import { verifyReleaseSignature } from './verify_release_signature.mjs';
import {
  MANIFEST_PUBLIC_KEY,
  derivePublicKeyBase64,
  loadSigningKey,
  signManifest,
} from './update-manifest-sign.mjs';

const ROOT = path.resolve(path.dirname(fileURLToPath(import.meta.url)), '..');
const SITE = (process.env.AZIN_BASE_URL || 'https://mohsenfathiai.ir').replace(/\/+$/, '');
const WP_API = `${SITE}/wp-json`;
const MAX_UPLOAD = 60 * 1024 * 1024; // stay below the host's 64 MB limit
const PART_SIZE = 55 * 1024 * 1024;

function args() {
  const out = {};
  const argv = process.argv.slice(2);
  for (let i = 0; i < argv.length; i++) {
    const a = argv[i];
    if (!a.startsWith('--')) continue;
    const key = a.slice(2);
    if (key === 'github' || key === 'skip-site') {
      out[key] = true;
    } else {
      out[key] = argv[++i];
    }
  }
  return out;
}
const opts = args();
const VERSION = opts.version || '1.0.0';
const BUILD = Number(opts.build || 2);
const TAG = opts.tag || `v${VERSION}`;
const REPO = opts.repo || process.env.GH_REPO || 'nevermore021/ettehad-proforma';
const APK = path.resolve(opts.apk || 'app/build/app/outputs/flutter-apk/app-release.apk');
const AAB = opts.aab ? path.resolve(opts.aab) : '';
const NOTES = opts.notes ? path.resolve(opts.notes) : path.join(ROOT, 'docs', 'CHANGELOG.md');
const SKIP_SITE = !!opts['skip-site'];
const DO_GITHUB = !!opts.github || process.env.PUBLISH_GITHUB === '1';
// Server-side mandatory-update policy. These values are put INSIDE the signed
// manifest, so they can only be changed by someone holding the release signing
// key; the app derives force/mandatory from the verified payload.
const UPDATE_TYPE = String(
  opts['update-type'] || process.env.UPDATE_TYPE || 'optional',
).toLowerCase();
if (!['optional', 'mandatory'].includes(UPDATE_TYPE)) {
  fail(`UPDATE_TYPE must be "optional" or "mandatory"; got "${UPDATE_TYPE}"`);
}
const UPDATE_MANDATORY =
  UPDATE_TYPE === 'mandatory' ||
  ['1', 'true', 'yes'].includes(
    String(process.env.UPDATE_MANDATORY || '').toLowerCase(),
  );
const MIN_SUPPORTED_BUILD = Number(
  opts['min-supported-build'] || process.env.MINIMUM_SUPPORTED_BUILD || 2,
);
const MIN_SUPPORTED_VERSION =
  opts['minimum-supported-version'] ||
  process.env.MINIMUM_SUPPORTED_VERSION ||
  '1.0.0';
if (!Number.isInteger(MIN_SUPPORTED_BUILD) || MIN_SUPPORTED_BUILD < 0) {
  fail(`MINIMUM_SUPPORTED_BUILD must be a non-negative integer; got "${MIN_SUPPORTED_BUILD}"`);
}
if (!/^\d+\.\d+\.\d+([-.+][0-9A-Za-z.-]+)?$/.test(MIN_SUPPORTED_VERSION)) {
  fail(`MINIMUM_SUPPORTED_VERSION must look like a semantic version; got "${MIN_SUPPORTED_VERSION}"`);
}

function fail(message) {
  console.error(`ERROR: ${message}`);
  process.exit(1);
}
function sha256(data) {
  return crypto.createHash('sha256').update(data).digest('hex');
}
function loadSecrets() {
  if (process.env.WPCC_KEY && process.env.GITHUB_TOKEN) {
    return { wpcc_key: process.env.WPCC_KEY, github_token: process.env.GITHUB_TOKEN };
  }
  const file =
    process.env.AZIN_SECRETS_FILE || path.resolve(ROOT, '..', '.secrets', 'secrets.json');
  let disk = {};
  try {
    disk = JSON.parse(fs.readFileSync(file, 'utf8'));
  } catch (_) {
    // Env-only CI is fine.
  }
  return {
    wpcc_key: process.env.WPCC_KEY || disk.wpcc_key || '',
    github_token: process.env.GITHUB_TOKEN || disk.github_token || '',
  };
}
const secrets = loadSecrets();
if (!SKIP_SITE && !secrets.wpcc_key) fail('WPCC_KEY is required (env or secrets file).');
if (DO_GITHUB && !secrets.github_token) fail('GITHUB_TOKEN is required for --github.');
// Refuse to upload anything before validating that the Ed25519 signing key
// exists and matches the public key pinned in the app. The private key is
// external (env/secret or local external path) and never enters the repo.
if (!SKIP_SITE) {
  try {
    const key = loadSigningKey({ env: process.env });
    const derived = derivePublicKeyBase64(key);
    if (derived !== MANIFEST_PUBLIC_KEY) {
      fail('manifest signing key does not match the public key pinned in the app');
    }
  } catch (error) {
    fail(
      `signed update manifest requires AZIN_MANIFEST_SIGNING_KEY: ${error.message}`,
    );
  }
}
if (!fs.existsSync(APK)) fail(`APK not found: ${APK}`);
if (AAB && !fs.existsSync(AAB)) fail(`AAB not found: ${AAB}`);

const apkBytes = fs.readFileSync(APK);
if (apkBytes.length < 4 || apkBytes.readUInt32LE(0) !== 0x04034b50) fail('APK is not a valid ZIP.');
const apkSha = sha256(apkBytes);
const aabBytes = AAB ? fs.readFileSync(AAB) : null;
const aabSha = aabBytes ? sha256(aabBytes) : '';
console.log(`APK: ${path.relative(ROOT, APK)} — ${apkBytes.length} bytes — sha256 ${apkSha}`);
if (aabBytes) console.log(`AAB: ${path.relative(ROOT, AAB)} — ${aabBytes.length} bytes — sha256 ${aabSha}`);

// Authenticity guard: never publish debug-signed or foreign-signed artifacts,
// even when this script is run outside .github/workflows/release.yml.
try {
  const signature = verifyReleaseSignature({ apk: APK, aab: AAB });
  console.log(
    `signature OK: APK${AAB ? '/AAB' : ''} signed by production certificate ${signature.apkSha256}`,
  );
} catch (error) {
  fail(error.message);
}

const wpHeaders = { Authorization: `Bearer ${secrets.wpcc_key}`, Accept: 'application/json' };
async function wp(pathname, { method = 'GET', json, form } = {}) {
  const headers = { ...wpHeaders };
  let body;
  if (json !== undefined) {
    headers['Content-Type'] = 'application/json';
    body = JSON.stringify(json);
  } else if (form) {
    body = form;
  }
  const res = await fetch(`${WP_API}${pathname}`, { method, headers, body });
  const text = await res.text();
  let data = null;
  try {
    data = JSON.parse(text);
  } catch (_) {
    data = text;
  }
  return { status: res.status, data, text };
}
async function ensureDir(parent, name) {
  const res = await wp('/wpcc/v1/files/mkdir', { method: 'POST', json: { path: parent, name } });
  if (res.status !== 200) {
    const msg = typeof res.data === 'object' ? (res.data.message || JSON.stringify(res.data)) : String(res.data);
    // Existing directories are harmless.
    if (!/exist|موجود|وجود دارد/i.test(msg)) console.warn(`mkdir ${parent}/${name}: HTTP ${res.status} ${msg.slice(0, 200)}`);
  }
}
async function uploadFile(destDir, name, data, type = 'application/octet-stream') {
  const form = new FormData();
  form.append('path', destDir);
  form.append('file', new Blob([data], { type }), name);
  const res = await wp('/wpcc/v1/files/upload', { method: 'POST', form });
  if (res.status !== 200 || !res.data || !res.data.path) {
    fail(`Upload ${name} failed: HTTP ${res.status} ${res.text.slice(0, 300)}`);
  }
  if (res.data.bytes !== undefined && Number(res.data.bytes) !== data.length) {
    fail(`Upload ${name}: server stored ${res.data.bytes} bytes, expected ${data.length}.`);
  }
  const rel = String(res.data.path);
  const url = `${SITE}/${rel.split('/').map(encodeURIComponent).join('/')}`;
  console.log(`uploaded ${name}: ${data.length} bytes -> ${url}`);
  return { rel, url, bytes: data.length };
}
async function saveFile(relPath, content) {
  const res = await wp('/wpcc/v1/file/save', { method: 'POST', json: { path: relPath, content } });
  if (res.status !== 200 && res.status !== 201) {
    fail(`file/save ${relPath} failed: HTTP ${res.status} ${res.text.slice(0, 400)}`);
  }
  console.log(`saved ${relPath} (${Buffer.byteLength(content, 'utf8')} bytes)`);
}
/// Overwrite text files deterministically. WPCC `file/save` edits an existing
/// file in place; when the file does not exist yet we create it via upload.
async function writeTextFile(destDir, name, content, type = 'text/plain') {
  const rel = `${destDir}/${name}`;
  const res = await wp('/wpcc/v1/file/save', { method: 'POST', json: { path: rel, content } });
  if (res.status === 200 || res.status === 201) {
    console.log(`saved ${rel} (${Buffer.byteLength(content, 'utf8')} bytes)`);
    return { rel, url: `${SITE}/${rel.split('/').map(encodeURIComponent).join('/')}`, bytes: Buffer.byteLength(content, 'utf8') };
  }
  // New file: create through upload. WPCC deduplicates names by appending -1,
  // which would be wrong for update.json, so fail loudly if that happens.
  const up = await uploadFile(destDir, name, Buffer.from(content), type);
  if (up.rel !== rel) fail(`Upload created ${up.rel} instead of ${rel}; refusing to publish an unreachable manifest.`);
  return up;
}
async function downloadAndHash(url, expectedSize, expectedSha, attempts = 5) {
  let lastError = '';
  for (let i = 1; i <= attempts; i++) {
    try {
      const res = await fetch(url, { cache: 'no-store' });
      if (!res.ok) throw new Error(`HTTP ${res.status}`);
      const buf = Buffer.from(await res.arrayBuffer());
      const hash = sha256(buf);
      if (expectedSize && buf.length !== expectedSize) throw new Error(`size ${buf.length} != ${expectedSize}`);
      if (expectedSha && hash !== expectedSha) throw new Error(`sha ${hash} != ${expectedSha}`);
      return { bytes: buf.length, sha256: hash };
    } catch (error) {
      lastError = error.message;
      await new Promise((r) => setTimeout(r, 2000));
    }
  }
  throw new Error(`download verification failed for ${url}: ${lastError}`);
}

// Release notes: bullets from a markdown file (first 14 bullets), else generic.
function readChangelog() {
  try {
    const text = fs.readFileSync(NOTES, 'utf8');
    const lines = text
      .split(/\r?\n/)
      .map((l) => l.trim())
      .filter((l) => /^[-*]\s+/.test(l))
      .map((l) => l.replace(/^[-*]\s+/, '').replace(/\*\*/g, '').slice(0, 220));
    if (lines.length) return lines.slice(0, 16);
  } catch (_) {}
  return [
    'ورود امن با شماره موبایل و کد یک‌بارمصرف با واسطه مدیر',
    'سه قیمت‌نامه رسمی: ایران اتصال، آذین لوله و نیوپایپ',
    'ساخت پیش‌فاکتور با Snapshot قیمت، تخفیف، حمل، مالیات و PDF فارسی',
    'اسکن دوربین/گالری/PDF با OCR داخلی و fallback هوش مصنوعی',
    'اعلان‌ها، درخواست دریافت لیست قیمت و به‌روزرسانی درون‌برنامه‌ای امن',
  ];
}
function releaseNotesMarkdown(manifest) {
  const bullets = manifest.changelog.map((b) => `- ${b}`).join('\n');
  return [
    `# پیش‌فاکتور ${VERSION} (build ${BUILD})`,
    '',
    'نسخه اندروید arm64 (Android 11 / API 30+).',
    '',
    '## تغییرات',
    bullets,
    '',
    '## فایل‌ها',
    `- APK امضاشده: \`azin-proforma-${VERSION}-arm64.apk\` (${apkBytes.length} بایت)`,
    aabBytes ? `- AAB فروشگاه: \`azin-proforma-${VERSION}-arm64.aab\` (${aabBytes.length} بایت)` : null,
    '',
    '## بررسی صحت',
    '```',
    `${apkSha}  azin-proforma-${VERSION}-arm64.apk`,
    aabSha ? `${aabSha}  azin-proforma-${VERSION}-arm64.aab` : '',
    '```',
    '',
    '## یادداشت‌های صداقت',
    '- OCR فارسی برای نام کالا مناسب است اما مبالغ با ارقام فارسی را با خطای بالا می‌خواند؛ همه اقلام نیازمند بازبینی هستند و قیمت ساختگی حدس زده نمی‌شود.',
    '- سرویس AI آنلاین و پیامک/واتساپ/بله در این نسخه پیکربندی نشده‌اند؛ مدل محلی Gemma نیاز به دانلود جدا دارد و اجرای آن روی دستگاه هنوز تأیید نشده است.',
    '- اجرای روی دستگاه واقعی انجام نشده؛ گزارش کامل در مخزن: docs/TEST_REPORT.md.',
    '',
    `وب‌سایت: ${SITE}/`,
  ]
    .filter((x) => x !== null)
    .join('\n');
}

async function main() {
  // Flat manifest on disk: class-azin-update.php normalizes these fields and
  // wraps them in `{update_available, current_version_code, latest}` itself.
  const publishedAt = new Date().toISOString();
  const changelog = readChangelog();
  const manifest = {
    version: VERSION,
    // V3 versioned manifest contract (class-azin-update.php also keeps the
    // legacy v1 aliases below for older clients).
    version_code: BUILD,
    build_number: BUILD,
    minimum_supported_version: MIN_SUPPORTED_VERSION,
    min_supported_build: MIN_SUPPORTED_BUILD,
    release_notes: changelog.join('\n'),
    release_date: publishedAt.slice(0, 10),
    update_type: UPDATE_MANDATORY ? 'mandatory' : UPDATE_TYPE,
    supported_platform: 'android',
    download_enabled: true,
    published_at: publishedAt,
    changelog,
    mandatory: UPDATE_MANDATORY,
    size: apkBytes.length,
    apk_size: apkBytes.length,
    sha256: apkSha,
    apk_url: '',
    apk_download_url: '',
    apk_parts: [],
    release_url: `https://github.com/${REPO}/releases/tag/${TAG}`,
    // Additive contract aliases (also covered by the signature).
    latest_version: VERSION,
    file_size: apkBytes.length,
    platform: 'android',
    update_channel: 'stable',
    minimum_supported_version_code: MIN_SUPPORTED_BUILD,
  };
  let downloadPageUrl = '';
  let sitePartUrls = [];

  if (!SKIP_SITE) {
    const base = `wp-content/uploads/azin-proforma/releases/${VERSION}`;
    await ensureDir('wp-content/uploads/azin-proforma', 'releases');
    await ensureDir('wp-content/uploads/azin-proforma/releases', VERSION);

    if (apkBytes.length <= MAX_UPLOAD) {
      const up = await uploadFile(base, `azin-proforma-${VERSION}-arm64.apk`, apkBytes, 'application/vnd.android.package-archive');
      manifest.apk_url = up.url;
    } else {
      const partCount = Math.ceil(apkBytes.length / PART_SIZE);
      console.log(`APK exceeds ${MAX_UPLOAD} bytes (host limit 64 MB): splitting into ${partCount} site parts.`);
      for (let i = 0; i < partCount; i++) {
        const chunk = apkBytes.subarray(i * PART_SIZE, Math.min((i + 1) * PART_SIZE, apkBytes.length));
        // Hash-prefixed names make each artifact self-describing and avoid
        // mixing parts from different builds in the shared uploads folder.
        const name = `azin-proforma-${VERSION}-arm64-${apkSha.slice(0, 10)}-part${String(i + 1).padStart(2, '0')}.bin`;
        const up = await uploadFile(base, name, chunk);
        manifest.apk_parts.push({ url: up.url, size: chunk.length });
        sitePartUrls.push(up.url);
      }
      manifest.apk_url = '';
    }

    // Sign only after every URL/size/part is final. The app trusts only the
    // signed payload; if this step is skipped the publish must fail (never
    // upload an unsigned production manifest).
    const signedManifest = signManifest(manifest, { env: process.env });
    Object.assign(manifest, signedManifest);
    if (
      signedManifest.signature_algorithm !== 'ed25519' ||
      !signedManifest.signed_payload ||
      !signedManifest.signature
    ) {
      fail('signing the update manifest did not produce a complete envelope');
    }

    // WPCC's file/save only edits existing files; upload works for new files.
    const updateUpload = await writeTextFile(
      'wp-content/uploads/azin-proforma',
      'update.json',
      `${JSON.stringify(manifest, null, 2)}\n`,
      'application/json',
    );
    const updateRel = updateUpload.rel;
    const updateUrl = `${SITE}/${updateRel}`;
    const oldQuery = `${WP_API}/azin/v1/app/update?platform=android&version_code=${Math.max(1, BUILD - 1)}&abi=arm64-v8a`;
    const curQuery = `${WP_API}/azin/v1/app/update?platform=android&version_code=${BUILD}&abi=arm64-v8a`;
    const [oldRes, curRes] = await Promise.all([fetch(oldQuery), fetch(curQuery)]);
    const oldJson = await oldRes.json();
    const curJson = await curRes.json();
    if (oldJson?.latest?.build_number !== BUILD || oldJson.update_available !== true) {
      fail(`Live update endpoint did not offer build ${BUILD}: ${JSON.stringify(oldJson).slice(0, 300)}`);
    }
    if (
      oldJson?.latest?.signature_algorithm !== 'ed25519' ||
      !oldJson?.latest?.signed_payload ||
      !oldJson?.latest?.signature
    ) {
      fail('Live update endpoint did not expose the signed manifest envelope');
    }
    if (curJson?.update_available === true) {
      fail(`Current build ${BUILD} is unexpectedly offered an update: ${JSON.stringify(curJson).slice(0, 300)}`);
    }
    console.log(`live update endpoint OK: build<${BUILD} offered ${oldJson.latest.version} (${oldJson.latest.build_number}); build ${BUILD} up-to-date.`);

    // Download/verify what the app will actually receive.
    let totalBytes = 0;
    if (manifest.apk_parts.length) {
      const buffers = [];
      for (const part of manifest.apk_parts) {
        const res = await fetch(part.url);
        if (!res.ok) fail(`part download failed ${part.url}: HTTP ${res.status}`);
        const buf = Buffer.from(await res.arrayBuffer());
        if (buf.length !== part.size) fail(`part size mismatch ${part.url}: ${buf.length} != ${part.size}`);
        buffers.push(buf);
        totalBytes += buf.length;
      }
      const all = Buffer.concat(buffers);
      if (all.length !== apkBytes.length || sha256(all) !== apkSha) {
        fail('Downloaded parts do not reconstruct the original APK byte-for-byte.');
      }
      console.log(`verified ${buffers.length} site parts: reconstructed APK ${all.length} bytes, sha256 ${apkSha}`);
    } else {
      const result = await downloadAndHash(manifest.apk_url, apkBytes.length, apkSha);
      totalBytes = result.bytes;
      console.log(`verified site APK download: ${result.bytes} bytes, sha256 OK`);
    }

    // Static download/landing page on the site.
    const dlDir = 'wp-content/uploads/azin-proforma/download';
    await ensureDir('wp-content/uploads/azin-proforma', 'download');
    const githubApkUrl = `https://github.com/${REPO}/releases/download/${TAG}/azin-proforma-${VERSION}-arm64.apk`;
    const githubAabUrl = AAB ? `https://github.com/${REPO}/releases/download/${TAG}/azin-proforma-${VERSION}-arm64.aab` : '';
    const githubReleaseUrl = `https://github.com/${REPO}/releases/tag/${TAG}`;
    const page = `<!DOCTYPE html>
<html lang="fa" dir="rtl"><head><meta charset="utf-8"><meta name="viewport" content="width=device-width,initial-scale=1">
<title>دانلود پیش‌فاکتور ${VERSION}</title>
<style>
body{margin:0;background:#06142E;color:#E8EEF8;font-family:Tahoma,Vazirmatn,sans-serif;line-height:1.9}
main{max-width:640px;margin:0 auto;padding:32px 20px}
.card{background:#0B1D3D;border:1px solid #24406b;border-radius:20px;padding:22px;margin-bottom:16px}
h1{font-size:24px;margin:0 0 6px;color:#fff}.sub{color:#A9B8D0;font-size:13px;margin-bottom:18px}
.btn{display:block;text-align:center;padding:14px 16px;border-radius:14px;text-decoration:none;font-weight:bold;margin:10px 0}
.primary{background:#2D8CFF;color:#fff}.gold{background:#E3B25A;color:#1a1305}.ghost{border:1px solid #3b5a88;color:#C9D6E8}
.meta{font-size:12px;color:#A9B8D0;word-break:break-all}.warn{background:#2a2314;border-color:#5b4920;color:#ffe2a6;font-size:12px}
code{font-family:Consolas,monospace;background:#06142E;padding:2px 6px;border-radius:6px;font-size:11px;direction:ltr;display:inline-block}
ul{padding-right:20px;margin:8px 0}li{margin:4px 0;font-size:13px}
</style></head><body><main>
<h1>پیش‌فاکتور — نسخه ${VERSION} (build ${BUILD})</h1>
<div class="sub">اندروید ۱۱ و بالاتر • arm64-v8a • آذین نیو پایپ ایران</div>
<div class="card">
<a class="btn primary" href="${githubApkUrl}">دانلود APK امضاشده (${(apkBytes.length / 1048576).toFixed(1)} مگابایت)</a>
${githubAabUrl ? `<a class="btn ghost" href="${githubAabUrl}">دانلود AAB برای Google Play</a>` : ''}
<div class="meta">APK روی GitHub Release (عمومی) نگهداری می‌شود؛ صفحه انتشار: <a style="color:#8AC6FF" href="${githubReleaseUrl}">${githubReleaseUrl}</a></div>
</div>
<div class="card">
<b>به‌روزرسانی درون‌برنامه‌ای</b>
<ul>
<li>دراپ از منوی «بیشتر → به‌روزرسانی اپلیکیشن» یا بنر صفحه اصلی.</li>
<li>فایل از سایت به‌صورت ${manifest.apk_parts.length ? 'تکه‌های امن ' + manifest.apk_parts.length : 'مستقیم'} دریافت می‌شود؛ اندازه و SHA-256 پیش از نصب بررسی می‌شود.</li>
<li>اگر APK را دستی نصب می‌کنید، اجازه «نصب برنامه‌های ناشناس» را برای فایل‌منیجر/مرورگر فعال کنید.</li>
</ul>
<div class="meta">SHA-256 APK: <code>${apkSha}</code></div>
${manifest.apk_parts.length ? `<div class="meta">تکه‌های سایت برای آپدیت درون‌برنامه‌ای: ${manifest.apk_parts.map((p, i) => `<a style="color:#8AC6FF" href="${p.url}">بخش ${i + 1}</a>`).join(' • ')}</div>` : ''}
</div>
<div class="card warn">
نکته صادقانه: اجرای این نسخه روی گوشی واقعی و دانلود/استنتاج مدل محلی هوش مصنوعی هنوز تأیید نشده است. OCR فارسی برای مبالغ با ارقام فارسی خطای زیادی دارد؛ همه اقلام را پیش از صدور بازبینی کنید. برای اسکن، مدل OCR فارسی (حدود ۳ مگابایت) را از بخش «مدل‌ها» نصب کنید.
</div>
<div class="card"><div class="meta">گزارش تست و مستندات: در مخزن GitHub (<a style="color:#8AC6FF" href="https://github.com/${REPO}">${REPO}</a>) و پنل مدیریت سایت. سرویس‌های AI آنلاین و پیامک/واتساپ/بله در این نسخه پیکربندی نشده‌اند.</div></div>
</main></body></html>
`;
    await writeTextFile(dlDir, 'index.html', page, 'text/html');
    downloadPageUrl = `${SITE}/${dlDir}/index.html`;
    console.log(`download page: ${downloadPageUrl}`);
    fs.writeFileSync(
      path.join(ROOT, '.release-manifest.json'),
      `${JSON.stringify({ ...manifest, download_page: downloadPageUrl, release_url: githubReleaseUrl }, null, 2)}\n`,
    );
  }

  if (DO_GITHUB) {
    const ghHeaders = {
      Authorization: `Bearer ${secrets.github_token}`,
      Accept: 'application/vnd.github+json',
      'X-GitHub-Api-Version': '2022-11-28',
      'User-Agent': 'AzinProformaPublisher/1.0',
    };
    const api = `https://api.github.com/repos/${REPO}`;
    const notes = releaseNotesMarkdown(manifest);
    let release = null;
    let res = await fetch(`${api}/releases/tags/${encodeURIComponent(TAG)}`, { headers: ghHeaders });
    if (res.status === 200) {
      release = await res.json();
      console.log(`GitHub release ${TAG} exists (#${release.id}); updating.`);
      const upd = await fetch(`${api}/releases/${release.id}`, {
        method: 'PATCH',
        headers: { ...ghHeaders, 'Content-Type': 'application/json' },
        body: JSON.stringify({ name: `پیش‌فاکتور ${VERSION}`, body: notes, draft: false, prerelease: false }),
      });
      if (!upd.ok) fail(`GitHub release update failed: ${upd.status} ${(await upd.text()).slice(0, 300)}`);
      release = await upd.json();
    } else {
      const create = await fetch(`${api}/releases`, {
        method: 'POST',
        headers: { ...ghHeaders, 'Content-Type': 'application/json' },
        body: JSON.stringify({
          tag_name: TAG,
          target_commitish: opts['target'] || 'main',
          name: `پیش‌فاکتور ${VERSION}`,
          body: notes,
          draft: false,
          prerelease: false,
        }),
      });
      if (!create.ok) fail(`GitHub release create failed: ${create.status} ${(await create.text()).slice(0, 500)}`);
      release = await create.json();
      console.log(`GitHub release created: ${release.html_url}`);
    }
    const assets = [
      { name: `azin-proforma-${VERSION}-arm64.apk`, data: apkBytes, type: 'application/vnd.android.package-archive' },
      ...(aabBytes ? [{ name: `azin-proforma-${VERSION}-arm64.aab`, data: aabBytes, type: 'application/octet-stream' }] : []),
      {
        name: `SHA256SUMS-${VERSION}.txt`,
        data: Buffer.from(`${apkSha}  azin-proforma-${VERSION}-arm64.apk\n${aabSha ? `${aabSha}  azin-proforma-${VERSION}-arm64.aab\n` : ''}`),
        type: 'text/plain',
      },
      { name: 'update.json', data: Buffer.from(`${JSON.stringify(manifest, null, 2)}\n`), type: 'application/json' },
    ];
    // Verify every existing asset by size + SHA-256: stale same-name assets
    // from an earlier build are deleted and re-uploaded, then the final release
    // is re-read and checked before the publish is declared successful.
    try {
      await reconcileGitHubReleaseAssets({
        release,
        repo: REPO,
        assets,
        headers: ghHeaders,
        log: (message) => console.log(message),
      });
    } catch (error) {
      fail(error.message);
    }
  }

  console.log('\n=== PUBLISHED ===');
  console.log(JSON.stringify({
    version: VERSION,
    build: BUILD,
    tag: TAG,
    sha256: apkSha,
    size: apkBytes.length,
    update_manifest: SKIP_SITE ? null : `${SITE}/wp-content/uploads/azin-proforma/update.json`,
    download_page: downloadPageUrl || null,
    release_page: `https://github.com/${REPO}/releases/tag/${TAG}`,
    github_apk: `https://github.com/${REPO}/releases/download/${TAG}/azin-proforma-${VERSION}-arm64.apk`,
    site_apk_direct: manifest.apk_url || null,
    site_parts: manifest.apk_parts.length,
    changelog: manifest.changelog.length,
  }, null, 2));
}

main().catch((error) => fail(error?.stack || String(error)));
