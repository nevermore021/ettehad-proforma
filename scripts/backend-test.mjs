#!/usr/bin/env node
/**
 * Live end-to-end test for the Azin Proforma API (OTP auth core).
 *
 * Usage: node scripts/backend-test.mjs
 *
 * NOTE (V2, 2026-12-24): this is the LEGACY v1 smoke script. Only the health
 * version and the OTP `delivery` object assertions were refreshed for v2.
 * Known stale expectations that intentionally were NOT rewritten here:
 *   - issued invoices are now immutable; PUT/PATCH/DELETE on issued rows return
 *     409 and `/invoices/{id}/revise` replaces in-place editing;
 *   - `number` is server-owned; client-supplied numbers are ignored;
 *   - OTP verify now has per-mobile/per-IP rate limits;
 *   - PDF upload/replace and delete tests assume pre-v2 behaviour.
 * Use `scripts/backend-test-v2.mjs` for v2 coverage. Do not run either script
 * against production without the lead's explicit approval.
 *
 * Reads WPCC credentials from env WPCC_KEY or ../.secrets/secrets.json
 * (relative to the repo root; never printed). Uses WPCC read-only db/query
 * to read issued OTP codes and verify cleanup. Creates two throwaway app
 * users, tests the whole endpoint matrix, then removes all test invoices,
 * users, OTP rows and uploaded PDFs. Exits non-zero on any failed check.
 */
import fs from 'node:fs';
import path from 'node:path';
import crypto from 'node:crypto';
import { fileURLToPath } from 'node:url';

const ROOT = path.resolve(path.dirname(fileURLToPath(import.meta.url)), '..');
const BASE = (process.env.AZIN_BASE_URL || 'https://mohsenfathiai.ir').replace(/\/+$/, '');
const API = `${BASE}/wp-json/azin/v1`;
const WPCC = `${BASE}/wp-json/wpcc/v1`;
const PREFIX = process.env.AZIN_TABLE_PREFIX || 'wp_';

function loadSecrets() {
  if (process.env.WPCC_KEY) return { wpcc_key: process.env.WPCC_KEY };
  const file = process.env.AZIN_SECRETS_FILE || path.resolve(ROOT, '..', '.secrets', 'secrets.json');
  return JSON.parse(fs.readFileSync(file, 'utf8'));
}
const secrets = loadSecrets();
if (!secrets.wpcc_key) throw new Error('Missing WPCC key');

/* ------------------------------ reporting ------------------------------ */

const results = [];
function check(name, ok, detail = '') {
  results.push({ name, ok: Boolean(ok), detail });
  console.log(`${ok ? 'PASS' : 'FAIL'} ${name}${detail ? ` — ${detail}` : ''}`);
  return Boolean(ok);
}
function section(title) {
  console.log(`\n== ${title} ==`);
}
const isObj = (v) => v !== null && typeof v === 'object' && !Array.isArray(v);
const isoRe = /^\d{4}-\d{2}-\d{2}T\d{2}:\d{2}:\d{2}\+00:00$/;
const num = (v) => Number(v);
const sleep = (ms) => new Promise((resolve) => setTimeout(resolve, ms));

/* ------------------------------- clients ------------------------------- */

async function azin(method, apiPath, { token, body, form, rawText } = {}) {
  const headers = { Accept: 'application/json' };
  if (token) headers.Authorization = `Bearer ${token}`;
  let payload;
  if (form) {
    payload = form;
  } else if (rawText !== undefined) {
    payload = rawText;
  } else if (body !== undefined) {
    headers['Content-Type'] = 'application/json';
    payload = JSON.stringify(body);
  }
  const res = await fetch(API + apiPath, { method, headers, body: payload, signal: AbortSignal.timeout(60000) });
  const text = await res.text();
  let data;
  try { data = JSON.parse(text); } catch { data = text; }
  return { status: res.status, data, text, headers: res.headers };
}

async function wpcc(method, wpccPath, { json, headers: extra } = {}) {
  const headers = { Authorization: `Bearer ${secrets.wpcc_key}`, Accept: 'application/json', ...(extra || {}) };
  let body;
  if (json !== undefined) {
    headers['Content-Type'] = 'application/json';
    body = JSON.stringify(json);
  }
  const res = await fetch(WPCC + wpccPath, { method, headers, body, signal: AbortSignal.timeout(60000) });
  const text = await res.text();
  let data;
  try { data = JSON.parse(text); } catch { data = text; }
  return { status: res.status, data, text, headers: res.headers };
}

async function dbQuery(sql) {
  const r = await wpcc('POST', '/db/query', { json: { sql } });
  if (r.status !== 200) throw new Error(`WPCC db/query failed: HTTP ${r.status}`);
  return Array.isArray(r.data?.rows) ? r.data.rows : [];
}

async function wpccDeleteUser(id) {
  return wpcc('DELETE', `/users/${Number(id)}?reassign=1`, { headers: { 'Idempotency-Key': `azin-test-del-${id}-${crypto.randomBytes(6).toString('hex')}` } });
}

// Calls an admin-only Azin REST helper authenticated with the WPCC key
// (WPCC sets the current user to the administrator; our require_admin accepts it).
async function azinAsAdmin(method, apiPath, body) {
  const headers = { Authorization: `Bearer ${secrets.wpcc_key}`, Accept: 'application/json' };
  if (body !== undefined) headers['Content-Type'] = 'application/json';
  const res = await fetch(API + apiPath, { method, headers, body: body !== undefined ? JSON.stringify(body) : undefined, signal: AbortSignal.timeout(60000) });
  const text = await res.text();
  let data;
  try { data = JSON.parse(text); } catch { data = text; }
  return { status: res.status, data, text };
}

/* ----------------------------- PDF fixture ----------------------------- */

const PDF_BYTES = Buffer.from(
  '%PDF-1.4\n1 0 obj<</Type/Catalog/Pages 2 0 R>>endobj\n2 0 obj<</Type/Pages/Kids[]/Count 0>>endobj\ntrailer<</Root 1 0 R>>\n%%EOF\n',
  'latin1'
);
function pdfForm(field = 'file', filename = 'azin-test.pdf') {
  const form = new FormData();
  form.append(field, new Blob([PDF_BYTES], { type: 'application/pdf' }), filename);
  return form;
}

/* ------------------------------- state --------------------------------- */

const state = {
  mobiles: [],
  leadMobiles: [],
  tokens: new Map(), // token -> userId
  userIds: new Set(),
  invoiceIds: [], // {id, token}
  pdfUrls: [],
  leadIds: [],
  ocrIds: [],
  notificationIds: [],
};

/* ------------------------------ cleanup -------------------------------- */

async function cleanup() {
  section('cleanup');
  // 1. Delete any invoices still present through the API (owner token).
  for (const inv of state.invoiceIds) {
    const token = state.tokens.get(inv.token);
    if (!token) continue;
    try {
      const r = await azin('DELETE', `/invoices/${inv.id}`, { token });
      console.log(`cleanup invoice ${inv.id} -> HTTP ${r.status}`);
    } catch (err) {
      console.log(`cleanup invoice ${inv.id} error: ${err.message}`);
    }
  }
  // 1b. Delete test leads, OCR jobs and notifications through admin-only Azin helpers.
  // Resolve all test user ids first (needed to find any untracked OCR jobs).
  let ids = [...state.userIds];
  // Fallback: find users by test mobile login in case a user was created but not tracked.
  if (state.mobiles.length) {
    const inList = state.mobiles.map((m) => `'${m.replace(/[^0-9]/g, '')}'`).join(',');
    try {
      const rows = await dbQuery(`SELECT ID FROM ${PREFIX}users WHERE user_login IN (${inList})`);
      for (const row of rows) ids.push(num(row.ID));
    } catch { /* ignore */ }
  }
  ids = [...new Set(ids.filter((id) => id > 2))];
  const idList = ids.length ? ids.join(',') : '0';

  let leadIds = [...new Set(state.leadIds)];
  if (state.leadMobiles.length) {
    try {
      const inList = state.leadMobiles.map((m) => `'${m.replace(/[^0-9]/g, '')}'`).join(',');
      const rows = await dbQuery(`SELECT id FROM ${PREFIX}azin_contact_requests WHERE mobile IN (${inList})`);
      for (const row of rows) leadIds.push(num(row.id));
    } catch { /* ignore */ }
  }
  leadIds = [...new Set(leadIds)];
  for (const leadId of leadIds) {
    try {
      const r = await azinAsAdmin('DELETE', `/admin/contact-requests/${leadId}`);
      console.log(`cleanup lead ${leadId} -> HTTP ${r.status}`);
    } catch (err) {
      console.log(`cleanup lead ${leadId} error: ${err.message}`);
    }
  }

  let jobIds = [...new Set(state.ocrIds)];
  try {
    const rows = await dbQuery(`SELECT id FROM ${PREFIX}azin_ocr_jobs WHERE user_id IN (${idList})`);
    for (const row of rows) jobIds.push(num(row.id));
  } catch { /* ignore */ }
  jobIds = [...new Set(jobIds)];
  for (const jobId of jobIds) {
    try {
      const r = await azinAsAdmin('DELETE', `/admin/ocr-jobs/${jobId}`);
      console.log(`cleanup ocr job ${jobId} -> HTTP ${r.status}`);
    } catch (err) {
      console.log(`cleanup ocr job ${jobId} error: ${err.message}`);
    }
  }

  const notifIds = [...new Set(state.notificationIds)];
  for (const notifId of notifIds) {
    try {
      const r = await azinAsAdmin('DELETE', `/admin/notifications/${notifId}`);
      console.log(`cleanup notification ${notifId} -> HTTP ${r.status}`);
    } catch (err) {
      console.log(`cleanup notification ${notifId} error: ${err.message}`);
    }
  }

  // 2. Delete test users through WPCC (this also exercises our delete_user OTP cleanup).
  for (const id of ids) {
    try {
      const r = await wpccDeleteUser(id);
      console.log(`cleanup user ${id} -> HTTP ${r.status}`);
    } catch (err) {
      console.log(`cleanup user ${id} error: ${err.message}`);
    }
  }
  // 3. Verify DB left no test data.
  if (state.mobiles.length) {
    const inList = state.mobiles.map((m) => `'${m.replace(/[^0-9]/g, '')}'`).join(',');
    const leadIdList = leadIds.length ? leadIds.join(',') : '0';
    const jobIdList = jobIds.length ? jobIds.join(',') : '0';
    const notifIdList = notifIds.length ? notifIds.join(',') : '0';
    const leadMobileList = state.leadMobiles.length ? state.leadMobiles.map((m) => `'${m.replace(/[^0-9]/g, '')}'`).join(',') : "''";
    let rows = [];
    try {
      rows = await dbQuery(
        `SELECT` +
        ` (SELECT COUNT(*) FROM ${PREFIX}users WHERE ID IN (${idList}) OR user_login IN (${inList})) AS users_left,` +
        ` (SELECT COUNT(*) FROM ${PREFIX}usermeta WHERE user_id IN (${idList}) AND meta_key IN ('azin_auth_tokens','azin_mobile','azin_registered_via')) AS usermeta_left,` +
        ` (SELECT COUNT(*) FROM ${PREFIX}azin_otp_requests WHERE mobile IN (${inList}) OR user_id IN (${idList})) AS otp_left,` +
        ` (SELECT COUNT(*) FROM ${PREFIX}azin_invoices WHERE user_id IN (${idList})) AS invoices_left,` +
        ` (SELECT COUNT(*) FROM ${PREFIX}azin_contact_requests WHERE id IN (${leadIdList}) OR mobile IN (${leadMobileList})) AS leads_left,` +
        ` (SELECT COUNT(*) FROM ${PREFIX}azin_ocr_jobs WHERE id IN (${jobIdList}) OR user_id IN (${idList})) AS ocr_left,` +
        ` (SELECT COUNT(*) FROM ${PREFIX}azin_notifications WHERE id IN (${notifIdList})) AS notifications_left`
      );
    } catch (err) {
      console.log(`cleanup verify error: ${err.message}`);
    }
    const row = rows[0] || {};
    const clean = num(row.users_left) === 0 && num(row.usermeta_left) === 0 && num(row.otp_left) === 0 && num(row.invoices_left) === 0 && num(row.leads_left) === 0 && num(row.ocr_left) === 0 && num(row.notifications_left) === 0;
    check(
      'cleanup: no test users / usermeta / OTP / invoices / leads / OCR jobs / notifications left',
      clean,
      `users=${num(row.users_left) || 0}, usermeta=${num(row.usermeta_left) || 0}, otp=${num(row.otp_left) || 0}, invoices=${num(row.invoices_left) || 0}, leads=${num(row.leads_left) || 0}, ocr=${num(row.ocr_left) || 0}, notifications=${num(row.notifications_left) || 0}`
    );
  }
  // 4. Verify uploaded PDFs were removed and no temp helper files exist in our uploads folder.
  try {
    const dirs = await wpcc('GET', '/files?path=wp-content/uploads/azin-proforma');
    let pdfLeft = null;
    let tmpFiles = [];
    if (dirs.status === 200 && Array.isArray(dirs.data?.items)) {
      const names = dirs.data.items.map((i) => i.name);
      tmpFiles = names.filter((n) => /tmp|cleanup/i.test(n));
      if (names.includes('pdfs')) {
        const pdfs = await wpcc('GET', '/files?path=wp-content/uploads/azin-proforma/pdfs');
        pdfLeft = (pdfs.data?.items || []).map((i) => i.name);
      }
    }
    check('cleanup: uploads/azin-proforma has no temp files', tmpFiles.length === 0, tmpFiles.length ? tmpFiles.join(',') : 'none');
    if (pdfLeft !== null) check('cleanup: uploads pdfs folder is empty', pdfLeft.length === 0, `${pdfLeft.length} file(s) left`);
    // Direct URL check after deletion (only meaningful when a PDF was uploaded and its invoice removed).
    for (const url of state.pdfUrls) {
      try {
        const res = await fetch(url, { signal: AbortSignal.timeout(30000) });
        check('cleanup: deleted invoice PDF is no longer served', res.status === 404, `HTTP ${res.status}`);
      } catch (err) {
        check('cleanup: deleted invoice PDF is no longer served', false, err.message);
      }
    }
  } catch (err) {
    check('cleanup: uploads folder check', false, err.message);
  }
}

/* -------------------------------- main --------------------------------- */

let m1 = '';
let m2 = '';
let token1 = '';
let token2 = '';
let token2b = '';
let user1Id = 0;
let user2Id = 0;
let invoiceA = null;
let invoiceB = null;

try {
  m1 = '0912999' + String(1000 + crypto.randomInt(0, 9000));
  do { m2 = '0912999' + String(1000 + crypto.randomInt(0, 9000)); } while (m2 === m1);
  state.mobiles.push(m1, m2);
  console.log(`throwaway test mobiles: ${m1}, ${m2}`);

  /* ------------------------------ health ------------------------------ */
  section('health & schema');
  const health = await azin('GET', '/health');
  check('GET /health -> 200 shape', health.status === 200 && health.data?.ok === true && health.data?.plugin_version === '2.0.0' && health.data?.api_version === 2 && isoRe.test(String(health.data?.time || '')), `HTTP ${health.status}`);

  const invCols = await dbQuery(`SHOW COLUMNS FROM ${PREFIX}azin_invoices`);
  const invColNames = invCols.map((c) => c.Field);
  const expectedInvCols = ['id', 'user_id', 'number', 'status', 'currency', 'customer_name', 'customer_phone', 'customer_address', 'items_json', 'subtotal', 'discount_value', 'discount_type', 'discount_amount', 'shipping', 'tax_percent', 'tax_amount', 'total', 'notes', 'valid_until', 'source', 'pdf_url', 'meta_json', 'created_at', 'updated_at'];
  check('table azin_invoices exists with contract columns (+shipping)', expectedInvCols.every((c) => invColNames.includes(c)), `${invColNames.length} columns`);

  const otpCols = await dbQuery(`SHOW COLUMNS FROM ${PREFIX}azin_otp_requests`);
  const otpColNames = otpCols.map((c) => c.Field);
  const expectedOtpCols = ['id', 'mobile', 'name', 'code', 'status', 'attempts', 'user_id', 'ip_hash', 'created_at', 'expires_at', 'verified_at'];
  check('table azin_otp_requests exists with required columns', expectedOtpCols.every((c) => otpColNames.includes(c)), `${otpColNames.length} columns`);

  const rolesRows = await dbQuery(`SELECT option_value FROM ${PREFIX}options WHERE option_name = 'wp_user_roles'`);
  const rolesRaw = String(rolesRows[0]?.option_value || '');
  const roleIdx = rolesRaw.indexOf('s:13:"azin_customer"');
  const roleSeg = roleIdx >= 0 ? rolesRaw.slice(roleIdx, roleIdx + 260) : '';
  check('role azin_customer exists with only read capability', roleIdx >= 0 && /"read";b:1/.test(roleSeg) && !/manage_options|edit_posts|upload_files/.test(roleSeg));

  const settingsRows = await dbQuery(`SELECT option_value FROM ${PREFIX}options WHERE option_name = 'azin_settings'`);
  const settingsRaw = String(settingsRows[0]?.option_value || '');
  check('azin_settings seeded (4 keys, remote AI unconfigured)', ['remote_ai_url', 'remote_ai_key', 'remote_ai_model', 'models_json'].every((k) => settingsRaw.includes(`"${k}"`)), `${settingsRaw.length} bytes`);

  /* --------------------------- public config --------------------------- */
  section('public endpoints');
  const cfg = await azin('GET', '/app/config');
  const c = cfg.data || {};
  check('GET /app/config -> 200', cfg.status === 200 && isObj(c), `HTTP ${cfg.status}`);
  check('app/config app metadata', c.app?.name === 'پیش‌فاکتور آذین' && c.app?.brand === 'آذین نیو پایپ ایران' && c.app?.min_android_api === 24 && isoRe.test(String(c.app?.server_time || '')));
  check('app/config catalog summary', c.catalog?.version === '1405.02.22' && c.catalog?.list_no === 'PL1405-02' && c.catalog?.source_date === '1405/02/22' && c.catalog?.currency === 'IRT' && c.catalog?.variant_count === 167 && c.catalog?.url === `${API}/catalog`, JSON.stringify(c.catalog));
  const ocr = Array.isArray(c.models?.ocr) ? c.models.ocr : [];
  const fas = ocr.find((m) => m.id === 'fas');
  const eng = ocr.find((m) => m.id === 'eng');
  check('app/config OCR models match hosted files (size + sha256)', fas?.file === 'fas.traineddata' && fas?.size === 3325955 && fas?.sha256 === '99e420969b5ddd2cb135b416316a7ed417c59c4faf9e0d28941348f6448114df' && fas?.required === true && eng?.size === 15400601 && eng?.sha256 === '8280aed0782fe27257a68ea10fe7ef324ca0f8d85bd2fd145d1c2b560bcb66ba' && eng?.required === false, `${ocr.length} OCR model(s)`);
  const localAi = Array.isArray(c.models?.local_ai) ? c.models.local_ai : [];
  const gemma = localAi.find((m) => m.id === 'gemma-4-e2b');
  check('app/config local AI model metadata', gemma?.size === 2481831936 && gemma?.min_android_api === 30 && gemma?.abi === 'arm64-v8a' && gemma?.sha256 === '3bbd6af6e175fec302cf1a0ebbbf13a0dd15a446215e20abec980042d9f27415', `${localAi.length} local model(s)`);
  check('app/config remote_ai.enabled false and no secret leak', c.models?.remote_ai?.enabled === false && Object.keys(c.models.remote_ai).length === 1 && !cfg.text.includes('remote_ai_key') && !cfg.text.includes(secrets.wpcc_key), 'remote_ai={"enabled":false}');
  const ep = c.endpoints || {};
  check('app/config endpoints include OTP + extension route keys', ep.request_code === '/auth/request-code' && ep.verify_code === '/auth/verify-code' && ep.me === '/auth/me' && ep.logout === '/auth/logout' && ep.catalog === '/catalog' && ep.brands === '/brands' && ep.invoices === '/invoices' && ep.contact_requests === '/contact-requests' && ep.notifications === '/notifications' && ep.ocr_jobs === '/ocr/jobs' && ep.ai_extract === '/ai/extract' && ep.update === '/app/update');

  const upd = await azin('GET', '/app/update?platform=android&version_code=1&abi=arm64-v8a');
  check('GET /app/update (no manifest) -> 200 no update', upd.status === 200 && upd.data?.update_available === false && upd.data?.current_version_code === 1 && upd.data?.latest === null, JSON.stringify(upd.data));
  const upd2 = await azin('GET', '/app/update?platform=ios&version_code=0');
  check('GET /app/update other platform -> 200 no update', upd2.status === 200 && upd2.data?.update_available === false && upd2.data?.latest === null);

  /* ------------------------- unauthorized access ----------------------- */
  section('auth guards');
  const noTok = await azin('GET', '/catalog');
  check('GET /catalog without token -> 401 azin_unauthorized', noTok.status === 401 && noTok.data?.code === 'azin_unauthorized', `HTTP ${noTok.status} ${noTok.data?.code}`);
  const badTok = await azin('GET', '/auth/me', { token: 'a'.repeat(64) });
  check('GET /auth/me bad token -> 401 azin_unauthorized (not WPCC error)', badTok.status === 401 && badTok.data?.code === 'azin_unauthorized' && badTok.data?.code !== 'wpcc_invalid_api_key', `HTTP ${badTok.status} ${badTok.data?.code}`);
  const noTokMe = await azin('GET', '/auth/me');
  check('GET /auth/me no token -> 401 azin_unauthorized', noTokMe.status === 401 && noTokMe.data?.code === 'azin_unauthorized');
  const noTokInv = await azin('GET', '/invoices');
  check('GET /invoices without token -> 401 azin_unauthorized', noTokInv.status === 401 && noTokInv.data?.code === 'azin_unauthorized');
  const noTokAi = await azin('POST', '/ai/extract', { body: { ocr_text: 'تست' } });
  check('POST /ai/extract without token -> 401 azin_unauthorized', noTokAi.status === 401 && noTokAi.data?.code === 'azin_unauthorized');

  /* --------------------------- retired passwords ----------------------- */
  const reg = await azin('POST', '/auth/register', { body: { name: 'x', mobile: m1, password: 'secret123' } });
  check('POST /auth/register retired -> 410 azin_auth_deprecated', reg.status === 410 && reg.data?.code === 'azin_auth_deprecated', `HTTP ${reg.status} ${reg.data?.code}`);
  const login = await azin('POST', '/auth/login', { body: { identifier: m1, password: 'secret123' } });
  check('POST /auth/login retired -> 410 azin_auth_deprecated', login.status === 410 && login.data?.code === 'azin_auth_deprecated', `HTTP ${login.status} ${login.data?.code}`);

  /* ------------------------------ OTP flow ----------------------------- */
  section('OTP request/verify');
  const badReq = await azin('POST', '/auth/request-code', { body: { mobile: '12345', name: 'x' } });
  check('request-code invalid mobile -> 400 azin_invalid_input', badReq.status === 400 && badReq.data?.code === 'azin_invalid_input', `HTTP ${badReq.status}`);

  // --- user 1: request -> one wrong attempt -> verify ---
  const req1 = await azin('POST', '/auth/request-code', { body: { mobile: m1, name: 'علی رضایی' } });
  const req1Delivery = req1.data?.delivery;
  const req1DeliveryOk =
    req1Delivery && typeof req1Delivery === 'object' && !Array.isArray(req1Delivery) &&
    ['email', 'telegram', 'sms'].every((k) => ['sent', 'failed', 'disabled'].includes(req1Delivery[k])) &&
    req1Delivery.admin_panel === 'available';
  check(
    'request-code m1 -> 200 delivery object shape, never returns code',
    req1.status === 200 && Number.isInteger(req1.data?.request_id) && req1.data?.expires_in === 600 && req1DeliveryOk &&
    !('code' in (req1.data || {})) && !(/\b\d{6}\b/.test(JSON.stringify(req1.data)) && JSON.stringify(req1.data).includes('code')),
    `HTTP ${req1.status} keys=${Object.keys(req1.data || {}).join(',')} delivery=${JSON.stringify(req1Delivery)}`
  );
  const row1 = (await dbQuery(`SELECT * FROM ${PREFIX}azin_otp_requests WHERE id = ${num(req1.data?.request_id)}`))[0];
  check('OTP row persisted pending with 10-min expiry & ip_hash', row1 && row1.mobile === m1 && row1.name === 'علی رضایی' && /^\d{6}$/.test(String(row1.code)) && row1.status === 'pending' && num(row1.attempts) === 0 && num(row1.user_id) === 0 && /^[a-f0-9]{64}$/.test(String(row1.ip_hash)) && num(row1.verified_at || 0) === 0 && (new Date(String(row1.expires_at).replace(' ', 'T') + 'Z') - new Date(String(row1.created_at).replace(' ', 'T') + 'Z')) === 600000, `id=${row1?.id}, status=${row1?.status}`);
  const code1 = String(row1?.code || '');
  const wrong1 = code1 === '000000' ? '111111' : '000000';

  const badVerify = await azin('POST', '/auth/verify-code', { body: { mobile: m1, code: wrong1 } });
  const row1b = (await dbQuery(`SELECT attempts,status FROM ${PREFIX}azin_otp_requests WHERE id = ${num(row1?.id)}`))[0];
  check('verify wrong code -> 401 azin_invalid_code, attempts=1', badVerify.status === 401 && badVerify.data?.code === 'azin_invalid_code' && num(row1b?.attempts) === 1 && badVerify.data?.data?.attempts_remaining === 4, `HTTP ${badVerify.status}, attempts=${row1b?.attempts}`);

  const ver1 = await azin('POST', '/auth/verify-code', { body: { mobile: m1, code: code1, name: 'علی رضایی', device: 'backend-test' } });
  token1 = String(ver1.data?.token || '');
  user1Id = num(ver1.data?.user?.id);
  check(
    'verify correct code -> 200 token + user (new azin_customer)',
    ver1.status === 200 && /^[a-f0-9]{64}$/.test(token1) && isoRe.test(String(ver1.data?.expires_at || '')) && user1Id > 2 && ver1.data?.user?.name === 'علی رضایی' && ver1.data?.user?.mobile === m1 && ver1.data?.user?.email === '' && ver1.data?.user?.company === '' && ver1.data?.user?.role === 'azin_customer' && isoRe.test(String(ver1.data?.user?.created_at || '')),
    `HTTP ${ver1.status}, user id=${user1Id}, role=${ver1.data?.user?.role}, email empty=${ver1.data?.user?.email === ''}`
  );
  state.userIds.add(user1Id);
  state.tokens.set(token1, user1Id);
  const user1Row = (await dbQuery(`SELECT ID,user_login,user_email,display_name,user_registered FROM ${PREFIX}users WHERE ID = ${user1Id}`))[0];
  check('WP user has user_login=mobile, empty email, display_name from name', user1Row && user1Row.user_login === m1 && user1Row.user_email === '' && user1Row.display_name === 'علی رضایی', `login=${user1Row?.user_login}, email='${user1Row?.user_email}'`);
  const caps1 = (await dbQuery(`SELECT meta_value FROM ${PREFIX}usermeta WHERE user_id = ${user1Id} AND meta_key = 'wp_capabilities'`))[0];
  check('new user has only azin_customer capability', String(caps1?.meta_value || '') === 'a:1:{s:13:"azin_customer";b:1;}', String(caps1?.meta_value || ''));
  const metaRows = await dbQuery(`SELECT meta_key, meta_value FROM ${PREFIX}usermeta WHERE user_id = ${user1Id} AND meta_key IN ('azin_mobile','azin_company','azin_registered_via','azin_auth_tokens')`);
  const usermeta = Object.fromEntries(metaRows.map((r) => [r.meta_key, r.meta_value]));
  const tokenHash1 = crypto.createHash('sha256').update(token1).digest('hex');
  check('usermeta azin_mobile / azin_registered_via=app stored', usermeta.azin_mobile === m1 && usermeta.azin_registered_via === 'app');
  check('app token stored hashed in usermeta (raw token absent, sha256 present)', Boolean(usermeta.azin_auth_tokens) && usermeta.azin_auth_tokens.includes(tokenHash1) && !usermeta.azin_auth_tokens.includes(token1), 'sha256 hash present, raw token absent');
  const otp1After = (await dbQuery(`SELECT status, attempts, user_id, verified_at FROM ${PREFIX}azin_otp_requests WHERE id = ${num(row1?.id)}`))[0];
  check('OTP row marked verified with user_id + verified_at', otp1After?.status === 'verified' && num(otp1After.user_id) === user1Id && Boolean(otp1After.verified_at), `status=${otp1After?.status}, user_id=${otp1After?.user_id}`);

  const reuse1 = await azin('POST', '/auth/verify-code', { body: { mobile: m1, code: code1 } });
  check('verify reused code -> 401/410 (single-use)', (reuse1.status === 401 || reuse1.status === 410) && ['azin_invalid_code', 'azin_code_expired'].includes(reuse1.data?.code), `HTTP ${reuse1.status} ${reuse1.data?.code}`);

  const me1 = await azin('GET', '/auth/me', { token: token1 });
  check('GET /auth/me with app token -> 200 own user', me1.status === 200 && me1.data?.user?.id === user1Id && me1.data?.user?.mobile === m1 && me1.data?.user?.role === 'azin_customer', `HTTP ${me1.status}`);

  // --- user 2: lockout after 5 wrong attempts, re-request, verify, returning login, rate limit ---
  const req2a = await azin('POST', '/auth/request-code', { body: { mobile: m2, name: 'مریم احمدی' } });
  const row2a = (await dbQuery(`SELECT * FROM ${PREFIX}azin_otp_requests WHERE id = ${num(req2a.data?.request_id)}`))[0];
  const code2a = String(row2a?.code || '');
  const wrong2 = code2a === '000000' ? '111111' : '000000';
  let attempts402 = false;
  let lastWrong = null;
  for (let i = 1; i <= 5; i++) {
    lastWrong = await azin('POST', '/auth/verify-code', { body: { mobile: m2, code: wrong2 } });
    if (i <= 4) {
      if (!(lastWrong.status === 401 && lastWrong.data?.code === 'azin_invalid_code' && lastWrong.data?.data?.attempts_remaining === 5 - i)) attempts402 = true;
    }
  }
  const row2aLocked = (await dbQuery(`SELECT status, attempts FROM ${PREFIX}azin_otp_requests WHERE id = ${num(row2a?.id)}`))[0];
  check('5 wrong attempts: 1-4 -> 401, 5th -> 410 azin_code_expired', !attempts402 && lastWrong?.status === 410 && lastWrong?.data?.code === 'azin_code_expired' && row2aLocked?.status === 'expired' && num(row2aLocked?.attempts) === 5, `5th HTTP ${lastWrong?.status} ${lastWrong?.data?.code}, attempts=${row2aLocked?.attempts}`);
  const oldCodeAttempt = await azin('POST', '/auth/verify-code', { body: { mobile: m2, code: code2a } });
  check('verify code after lockout -> 410 azin_code_expired', oldCodeAttempt.status === 410 && oldCodeAttempt.data?.code === 'azin_code_expired', `HTTP ${oldCodeAttempt.status} ${oldCodeAttempt.data?.code}`);

  const req2b = await azin('POST', '/auth/request-code', { body: { mobile: m2, name: 'مریم احمدی' } });
  const row2b = (await dbQuery(`SELECT * FROM ${PREFIX}azin_otp_requests WHERE id = ${num(req2b.data?.request_id)}`))[0];
  const code2b = String(row2b?.code || '');
  const ver2 = await azin('POST', '/auth/verify-code', { body: { mobile: m2, code: code2b, device: 'backend-test' } });
  token2 = String(ver2.data?.token || '');
  user2Id = num(ver2.data?.user?.id);
  check('verify fresh code after lockout -> 200 (new user2)', ver2.status === 200 && /^[a-f0-9]{64}$/.test(token2) && user2Id > 2 && user2Id !== user1Id && ver2.data?.user?.name === 'مریم احمدی' && ver2.data?.user?.email === '' && ver2.data?.user?.role === 'azin_customer', `HTTP ${ver2.status}, user id=${user2Id}`);
  state.userIds.add(user2Id);
  state.tokens.set(token2, user2Id);

  const req2c = await azin('POST', '/auth/request-code', { body: { mobile: m2, name: 'مریم احمدی' } });
  const row2c = (await dbQuery(`SELECT * FROM ${PREFIX}azin_otp_requests WHERE id = ${num(req2c.data?.request_id)}`))[0];
  const code2c = String(row2c?.code || '');
  const ver2b = await azin('POST', '/auth/verify-code', { body: { mobile: m2, code: code2c, device: 'second-session' } });
  token2b = String(ver2b.data?.token || '');
  state.tokens.set(token2b, user2Id);
  check('returning user (new code) -> 200 same user id, new token', ver2b.status === 200 && ver2b.data?.user?.id === user2Id && /^[a-f0-9]{64}$/.test(token2b) && token2b !== token2, `HTTP ${ver2b.status}, same user=${ver2b.data?.user?.id === user2Id}`);

  const req2d = await azin('POST', '/auth/request-code', { body: { mobile: m2, name: 'مریم احمدی' } });
  const retryAfter = Number(req2d.headers.get('retry-after') || 0);
  const rows2Count = (await dbQuery(`SELECT COUNT(*) AS c FROM ${PREFIX}azin_otp_requests WHERE mobile = '${m2}'`))[0];
  check('request-code 4th in 10 min -> 429 azin_rate_limited + Retry-After', req2d.status === 429 && req2d.data?.code === 'azin_rate_limited' && retryAfter > 0 && retryAfter <= 600 && num(rows2Count?.c) === 3, `HTTP ${req2d.status}, Retry-After=${retryAfter}s, rows=${rows2Count?.c}`);

  // --- token revocation: only the presented token is revoked ---
  const logout2 = await azin('POST', '/auth/logout', { token: token2 });
  check('POST /auth/logout token2 -> 200 {success:true}', logout2.status === 200 && logout2.data?.success === true, `HTTP ${logout2.status}`);
  const me2Revoked = await azin('GET', '/auth/me', { token: token2 });
  const me2Other = await azin('GET', '/auth/me', { token: token2b });
  check('logout revokes only current token (other session stays valid)', me2Revoked.status === 401 && me2Revoked.data?.code === 'azin_unauthorized' && me2Other.status === 200 && me2Other.data?.user?.id === user2Id, `revoked HTTP ${me2Revoked.status}, other HTTP ${me2Other.status}`);
  state.tokens.delete(token2);

  /* ------------------------------ catalog ------------------------------ */
  section('catalog');
  const catRes = await azin('GET', '/catalog', { token: token1 });
  const cat = catRes.data || {};
  const variantSum = Array.isArray(cat.categories) ? cat.categories.reduce((sum, c2) => sum + (Array.isArray(c2.variants) ? c2.variants.length : 0), 0) : -1;
  check('GET /catalog (auth) -> 200 canonical catalog + server_time', catRes.status === 200 && cat.version === '1405.02.22' && cat.list_no === 'PL1405-02' && cat.currency === 'IRT' && cat.categories?.length === 11 && cat.variant_count === 167 && variantSum === 167 && isoRe.test(String(cat.server_time || '')), `HTTP ${catRes.status}, categories=${cat.categories?.length}, variants=${variantSum}`);
  check('GET /catalog default brand_id=iran-ettehad', catRes.status === 200 && cat.brand_id === 'iran-ettehad');

  // Multi-brand: /brands + /catalog?brand=.
  // Independently compute expected brand/catalog counts from the local data files when present.
  let localBrandCounts = null;
  try {
    const dataDir = path.join(ROOT, 'backend', 'wordpress-plugin', 'data');
    if (fs.existsSync(path.join(dataDir, 'brands.json'))) {
      const localBrands = JSON.parse(fs.readFileSync(path.join(dataDir, 'brands.json'), 'utf8'));
      const arr = Array.isArray(localBrands) ? localBrands : (localBrands.brands || []);
      localBrandCounts = {};
      for (const b of arr) {
        const file = b.slug === 'iran-ettehad'
          ? (fs.existsSync(path.join(dataDir, 'catalog.iran-ettehad.json')) ? 'catalog.iran-ettehad.json' : 'catalog.json')
          : `catalog.${b.slug}.json`;
        let count = 0;
        let cats = 0;
        try {
          const c = JSON.parse(fs.readFileSync(path.join(dataDir, file), 'utf8'));
          cats = (c.categories || []).length;
          count = (c.categories || []).reduce((s, x) => s + ((x.variants || []).length), 0);
        } catch { /* missing catalog file => honest empty */ }
        localBrandCounts[b.slug] = { variants: count, categories: cats };
      }
    }
  } catch { /* local files unavailable: fall back to canonical expectations */ }

  const brandsNoAuth = await azin('GET', '/brands');
  check('GET /brands without token -> 401 azin_unauthorized', brandsNoAuth.status === 401 && brandsNoAuth.data?.code === 'azin_unauthorized', `HTTP ${brandsNoAuth.status}`);
  const brandsRes = await azin('GET', '/brands', { token: token1 });
  const brandItems = Array.isArray(brandsRes.data?.items) ? brandsRes.data.items : [];
  const bIran = brandItems.find((b) => b.slug === 'iran-ettehad');
  const bAzin = brandItems.find((b) => b.slug === 'azin');
  const bNew = brandItems.find((b) => b.slug === 'newpipe');
  const verifiedOk = (s) => typeof s === 'string' && (s === 'verified' || s === 'official' || s === 'confirmed' || s.startsWith('verified'));
  const brandCountsOk = brandItems.length >= 3 && bIran && bAzin && bNew
    && bIran.catalog?.variant_count === 167 && bIran.catalog?.category_count === 11
    && (localBrandCounts === null || brandItems.every((b) => localBrandCounts[b.slug] === undefined || (b.catalog?.variant_count === localBrandCounts[b.slug].variants && b.catalog?.category_count === localBrandCounts[b.slug].categories)));
  check(
    'GET /brands -> 200 three canonical brands with computed catalog summaries',
    brandsRes.status === 200 && brandCountsOk && bIran.catalog?.list_no === 'PL1405-02' && bIran.catalog?.source_date === '1405/02/22' && verifiedOk(bIran.catalog?.status) && verifiedOk(bIran.verification_status) && typeof bAzin.catalog?.variant_count === 'number' && typeof bNew.catalog?.variant_count === 'number',
    `HTTP ${brandsRes.status}, brands=${brandItems.length}, iran=${bIran?.catalog?.variant_count} variants, azin=${bAzin?.catalog?.variant_count}/${bAzin?.catalog?.category_count} cats, newpipe=${bNew?.catalog?.variant_count}/${bNew?.catalog?.category_count} cats`
  );
  const catDefault = await azin('GET', '/catalog', { token: token1 });
  const catIran = await azin('GET', '/catalog?brand=iran-ettehad', { token: token1 });
  const catAzin = await azin('GET', '/catalog?brand=azin', { token: token1 });
  const catNew = await azin('GET', '/catalog?brand=newpipe', { token: token1 });
  const catUnknown = await azin('GET', '/catalog?brand=no-such-brand', { token: token1 });
  check('GET /catalog default and ?brand=iran-ettehad match canonical catalog', catDefault.status === 200 && catIran.status === 200 && catDefault.data?.brand_id === 'iran-ettehad' && catIran.data?.brand_id === 'iran-ettehad' && catIran.data?.variant_count === 167 && catIran.data?.version === '1405.02.22', `default HTTP ${catDefault.status}, brand HTTP ${catIran.status}`);
  const expAzin = localBrandCounts?.azin;
  const expNew = localBrandCounts?.newpipe;
  check(
    'GET /catalog?brand=azin|newpipe -> 200, brand_id + counts computed from actual files (honest empty if absent)',
    catAzin.status === 200 && catNew.status === 200 && catAzin.data?.brand_id === 'azin' && catNew.data?.brand_id === 'newpipe' && Array.isArray(catAzin.data?.categories) && Array.isArray(catNew.data?.categories) && typeof catAzin.data?.variant_count === 'number' && typeof catNew.data?.variant_count === 'number'
      && (expAzin === undefined || (catAzin.data.variant_count === expAzin.variants && catAzin.data.categories.length === expAzin.categories))
      && (expNew === undefined || (catNew.data.variant_count === expNew.variants && catNew.data.categories.length === expNew.categories)),
    `azin variants=${catAzin.data?.variant_count} (expected ${expAzin?.variants ?? 'n/a'}), newpipe variants=${catNew.data?.variant_count} (expected ${expNew?.variants ?? 'n/a'})`
  );
  check('GET /catalog?brand=no-such-brand -> 404 azin_brand_not_found', catUnknown.status === 404 && catUnknown.data?.code === 'azin_brand_not_found', `HTTP ${catUnknown.status} ${catUnknown.data?.code}`);

  /* ------------------------------ invoices ----------------------------- */
  section('invoices');
  const invoiceABody = {
    number: '',
    status: 'issued',
    brand_id: 'iran-ettehad',
    brand_name: 'ایران اتصال',
    price_list_version: '1405.02.22',
    customer: { name: 'علی رضایی', phone: '09121234567', address: 'تهران، خیابان آزادی' },
    items: [
      { description: 'زانویی ۹۰ درجه', size: '2"', spec: 'مانیسمان رده ۸۰ (SCH40)', quantity: 2, unit: 'عدد', unit_price: 420000, catalog_id: 'elbow-90:2":sch40', brand_id: 'iran-ettehad', brand_name: 'ایران اتصال', needs_review: true, note: 'یادداشت ردیف', total: 1 },
      { description: 'تبدیل ۵ به ۲ اینچ', quantity: 1, unit: 'عدد', unit_price: 950000, total: 1 },
    ],
    discount: 10,
    discount_type: 'percent',
    shipping: 30000,
    tax_percent: 9,
    notes: 'تست محاسبات',
    valid_until: '2026-12-31',
    source: 'camera',
    meta: { client: 'backend-test', nested: { a: 1 } },
    subtotal: 1,
    total: 1,
    discount_amount: 1,
    tax_amount: 1,
    user_id: 999999,
    pdf_url: 'https://evil.example/x.pdf',
    currency: 'USD',
  };
  const invACreate = await azin('POST', '/invoices', { token: token1, body: invoiceABody });
  invoiceA = invACreate.data || null;
  if (invoiceA?.id) state.invoiceIds.push({ id: invoiceA.id, token: token1 });
  const numberA = String(invoiceA?.number || '');
  const itemA0 = invoiceA?.items?.[0] || {};
  const itemA1 = invoiceA?.items?.[1] || {};
  check(
    'POST /invoices A -> 201 auto number, server totals & brand/meta/snapshot fields',
    invACreate.status === 201 && invoiceA?.id > 0 && invoiceA?.user_id === user1Id && invoiceA?.status === 'issued' && invoiceA?.currency === 'IRT' && numberA === `AZ-${numberA.slice(3, 11)}-${String(invoiceA.id).padStart(4, '0')}` && /^AZ-\d{8}-\d{4,}$/.test(numberA) && invoiceA?.subtotal === 1790000 && invoiceA?.discount === 10 && invoiceA?.discount_type === 'percent' && invoiceA?.discount_amount === 179000 && invoiceA?.shipping === 30000 && invoiceA?.tax_percent === 9 && invoiceA?.tax_amount === 147690 && invoiceA?.total === 1788690 && invoiceA?.items?.length === 2 && itemA0.total === 840000 && itemA1.total === 950000 && invoiceA?.pdf_url === '' && invoiceA?.customer?.name === 'علی رضایی' && invoiceA?.source === 'camera' && invoiceA?.valid_until === '2026-12-31' && invoiceA?.brand_id === 'iran-ettehad' && invoiceA?.brand_name === 'ایران اتصال' && invoiceA?.price_list_version === '1405.02.22' && itemA0.catalog_id === 'elbow-90:2":sch40' && itemA0.brand_id === 'iran-ettehad' && itemA0.brand_name === 'ایران اتصال' && itemA0.needs_review === true && itemA0.note === 'یادداشت ردیف' && itemA1.brand_id === '' && itemA1.brand_name === '' && itemA1.needs_review === false && itemA1.note === '' && isObj(invoiceA?.meta) && invoiceA?.meta?.client === 'backend-test' && invoiceA?.meta?.nested?.a === 1 && /"meta":\s*\{/.test(invACreate.text) && isoRe.test(String(invoiceA?.created_at || '')) && isoRe.test(String(invoiceA?.updated_at || '')),
    `HTTP ${invACreate.status}, id=${invoiceA?.id}, number=${numberA}, subtotal=${invoiceA?.subtotal}, discount_amount=${invoiceA?.discount_amount}, tax_amount=${invoiceA?.tax_amount}, total=${invoiceA?.total}, brand=${invoiceA?.brand_id}/${invoiceA?.price_list_version}`
  );
  check('POST /invoices A math evidence: (1790000 - 179000 + 30000) * 1.09', invoiceA?.tax_amount === Math.round((invoiceA.subtotal - invoiceA.discount_amount + invoiceA.shipping) * invoiceA.tax_percent / 100) && invoiceA?.total === invoiceA.subtotal - invoiceA.discount_amount + invoiceA.shipping + invoiceA.tax_amount, `${invoiceA?.subtotal} - ${invoiceA?.discount_amount} + ${invoiceA?.shipping} + ${invoiceA?.tax_amount} = ${invoiceA?.total}`);

  // Validation matrix (all 400 azin_invalid_input).
  const baseValid = { customer: { name: 'نام' }, items: [{ description: 'کالا', quantity: 1, unit_price: 1000 }] };
  const invalidCases = [
    ['missing customer', { items: baseValid.items }],
    ['customer without name', { customer: { phone: '0912' }, items: baseValid.items }],
    ['empty items', { customer: baseValid.customer, items: [] }],
    ['quantity 0', { customer: baseValid.customer, items: [{ description: 'کالا', quantity: 0, unit_price: 1000 }] }],
    ['negative unit_price', { customer: baseValid.customer, items: [{ description: 'کالا', quantity: 1, unit_price: -1 }] }],
    ['invalid status', { ...baseValid, status: 'paid' }],
    ['invalid source', { ...baseValid, source: 'fax' }],
    ['invalid valid_until', { ...baseValid, valid_until: '2026/12/31' }],
    ['tax_percent 101', { ...baseValid, tax_percent: 101 }],
    ['discount_type bogus', { ...baseValid, discount_type: 'bogus' }],
    ['brand_id non-string', { ...baseValid, brand_id: { x: 1 } }],
  ];
  const invalidBad = [];
  for (const [label, body] of invalidCases) {
    const r = await azin('POST', '/invoices', { token: token1, body });
    if (!(r.status === 400 && r.data?.code === 'azin_invalid_input' && r.data?.data?.status === 400)) invalidBad.push(`${label}->${r.status}/${r.data?.code}`);
  }
  check('invoice validation matrix -> 400 azin_invalid_input (11 cases)', invalidBad.length === 0, invalidBad.length ? invalidBad.join('; ') : 'all 400');

  // Invoice B: amount discount, draft, no shipping/tax.
  const invBCreate = await azin('POST', '/invoices', {
    token: token1,
    body: {
      status: 'draft',
      customer: { name: 'مریم احمدی', phone: '09350000000' },
      items: [{ description: 'کالای آزمایشی', quantity: 1, unit_price: 500000 }],
      discount: 50000,
      discount_type: 'amount',
    },
  });
  invoiceB = invBCreate.data || null;
  if (invoiceB?.id) state.invoiceIds.push({ id: invoiceB.id, token: token1 });
  check(
    'POST /invoices B -> 201 amount discount, defaults (shipping 0, tax 0, meta {}, valid_until null)',
    invBCreate.status === 201 && invoiceB?.status === 'draft' && invoiceB?.subtotal === 500000 && invoiceB?.discount === 50000 && invoiceB?.discount_amount === 50000 && invoiceB?.shipping === 0 && invoiceB?.tax_percent === 0 && invoiceB?.tax_amount === 0 && invoiceB?.total === 450000 && invoiceB?.source === 'manual' && invoiceB?.valid_until === null && isObj(invoiceB?.meta) && Object.keys(invoiceB.meta).length === 0 && /^AZ-\d{8}-\d{4,}$/.test(String(invoiceB?.number || '')) && invoiceB?.number !== invoiceA?.number,
    `HTTP ${invBCreate.status}, id=${invoiceB?.id}, total=${invoiceB?.total}`
  );

  // List & filters.
  const list1 = await azin('GET', '/invoices?page=1&per_page=1', { token: token1 });
  const list2 = await azin('GET', '/invoices?page=2&per_page=1', { token: token1 });
  const listDraft = await azin('GET', '/invoices?status=draft', { token: token1 });
  const listIssued = await azin('GET', '/invoices?status=issued', { token: token1 });
  const listBad = await azin('GET', '/invoices?status=bogus', { token: token1 });
  check('GET /invoices pagination (newest first) & total', list1.status === 200 && list1.data?.total === 2 && list1.data?.page === 1 && list1.data?.per_page === 1 && list1.data?.items?.length === 1 && list1.data.items[0].id === invoiceB?.id && list2.data?.items?.[0]?.id === invoiceA?.id, `total=${list1.data?.total}, page1=${list1.data?.items?.[0]?.id}, page2=${list2.data?.items?.[0]?.id}`);
  check('GET /invoices?status=draft|issued filters', listDraft.data?.total === 1 && listDraft.data?.items?.[0]?.id === invoiceB?.id && listIssued.data?.total === 1 && listIssued.data?.items?.[0]?.id === invoiceA?.id, `draft=${listDraft.data?.total}, issued=${listIssued.data?.total}`);
  check('GET /invoices?status=bogus -> 400', listBad.status === 400 && listBad.data?.code === 'azin_invalid_input', `HTTP ${listBad.status}`);

  const getA = await azin('GET', `/invoices/${invoiceA.id}`, { token: token1 });
  const getMissing = await azin('GET', '/invoices/999999', { token: token1 });
  check('GET /invoices/{id} own invoice -> 200; unknown id -> 404', getA.status === 200 && getA.data?.id === invoiceA.id && getMissing.status === 404 && getMissing.data?.code === 'azin_invoice_not_found', `own HTTP ${getA.status}, unknown HTTP ${getMissing.status} ${getMissing.data?.code}`);

  // Ownership isolation using user 2.
  const listU2 = await azin('GET', '/invoices', { token: token2b });
  const getU2 = await azin('GET', `/invoices/${invoiceA.id}`, { token: token2b });
  const putU2 = await azin('PUT', `/invoices/${invoiceA.id}`, { token: token2b, body: baseValid });
  const delU2 = await azin('DELETE', `/invoices/${invoiceA.id}`, { token: token2b });
  const pdfU2 = await azin('POST', `/invoices/${invoiceA.id}/pdf`, { token: token2b, form: pdfForm() });
  const stillA = await azin('GET', `/invoices/${invoiceA.id}`, { token: token1 });
  check('ownership isolation: user2 list empty, get/put/delete/pdf -> 404 (no existence leak)', listU2.status === 200 && listU2.data?.total === 0 && [getU2, putU2, delU2, pdfU2].every((r) => r.status === 404 && r.data?.code === 'azin_invoice_not_found') && stillA.status === 200, `get=${getU2.status}, put=${putU2.status}, del=${delU2.status}, pdf=${pdfU2.status}`);

  // PATCH B: clamping, recompute, partial update.
  const patchB1 = await azin('PATCH', `/invoices/${invoiceB.id}`, { token: token1, body: { discount_type: 'percent', discount: 150, shipping: 10000, tax_percent: 10 } });
  const b1 = patchB1.data || {};
  check(
    'PATCH B percent clamped to 100 -> discount_amount=500000, taxable=10000, tax=1000, total=11000; other fields kept',
    patchB1.status === 200 && b1.id === invoiceB.id && b1.discount_type === 'percent' && b1.discount === 100 && b1.subtotal === 500000 && b1.discount_amount === 500000 && b1.shipping === 10000 && b1.tax_amount === 1000 && b1.total === 11000 && b1.status === 'draft' && b1.customer?.name === 'مریم احمدی' && b1.items?.length === 1 && b1.number === invoiceB.number,
    `HTTP ${patchB1.status}, discount=${b1.discount}, total=${b1.total}`
  );
  const patchB2 = await azin('PATCH', `/invoices/${invoiceB.id}`, { token: token1, body: { discount_type: 'amount', discount: 50000, shipping: 0, tax_percent: 0 } });
  check('PATCH B back to amount discount -> total=450000', patchB2.status === 200 && patchB2.data?.discount_amount === 50000 && patchB2.data?.total === 450000 && patchB2.data?.discount_type === 'amount', `HTTP ${patchB2.status}, total=${patchB2.data?.total}`);

  // PUT B: full replacement semantics; number omitted -> existing number kept.
  const putB = await azin('PUT', `/invoices/${invoiceB.id}`, {
    token: token1,
    body: {
      status: 'issued',
      customer: { name: 'مشتری جدید', phone: '02100000000', address: 'اصفهان' },
      items: [{ description: 'کالای جایگزین', quantity: 3, unit: 'عدد', unit_price: 100000 }],
      discount: 0,
      discount_type: 'amount',
      tax_percent: 5,
      notes: 'بازنویسی کامل',
      valid_until: '2026-12-31',
      source: 'manual',
      meta: { rewritten: true },
    },
  });
  const bPut = putB.data || {};
  check(
    'PUT B full body -> resets missing fields (brand/meta/items), keeps number, totals 300000+5%=315000, meta restored',
    putB.status === 200 && bPut.number === invoiceB.number && bPut.status === 'issued' && bPut.customer?.name === 'مشتری جدید' && bPut.items?.length === 1 && bPut.items?.[0]?.total === 300000 && bPut.items?.[0]?.needs_review === false && bPut.items?.[0]?.brand_id === '' && bPut.subtotal === 300000 && bPut.discount === 0 && bPut.discount_amount === 0 && bPut.shipping === 0 && bPut.tax_percent === 5 && bPut.tax_amount === 15000 && bPut.total === 315000 && bPut.notes === 'بازنویسی کامل' && bPut.valid_until === '2026-12-31' && bPut.meta?.rewritten === true && bPut.pdf_url === '' && bPut.brand_id === '' && bPut.brand_name === '' && bPut.price_list_version === '',
    `HTTP ${putB.status}, total=${bPut.total}, number kept=${bPut.number === invoiceB.number}`
  );
  const patchB3 = await azin('PATCH', `/invoices/${invoiceB.id}`, { token: token1, body: { notes: 'فقط یادداشت' } });
  check('PATCH B notes only -> recomputed state preserved', patchB3.status === 200 && patchB3.data?.notes === 'فقط یادداشت' && patchB3.data?.subtotal === 300000 && patchB3.data?.total === 315000 && patchB3.data?.customer?.name === 'مشتری جدید' && patchB3.data?.items?.[0]?.description === 'کالای جایگزین', `HTTP ${patchB3.status}, total=${patchB3.data?.total}`);

  // PDF upload.
  section('PDF upload');
  const pdfUp = await azin('POST', `/invoices/${invoiceA.id}/pdf`, { token: token1, form: pdfForm() });
  const pdfUrl = String(pdfUp.data?.pdf_url || '');
  if (pdfUrl) state.pdfUrls.push(pdfUrl);
  const pdfRe = new RegExp(`^${BASE.replace(/[.*+?^${}()|[\]\\]/g, '\\$&')}/wp-content/uploads/azin-proforma/pdfs/azin-invoice-${invoiceA.id}-[a-f0-9]{8}\\.pdf$`);
  check(
    'POST /invoices/{id}/pdf multipart -> 200 pdf_url + refreshed invoice',
    pdfUp.status === 200 && pdfRe.test(pdfUrl) && pdfUp.data?.invoice?.id === invoiceA.id && pdfUp.data?.invoice?.pdf_url === pdfUrl && pdfUp.data?.invoice?.total === 1788690,
    `HTTP ${pdfUp.status}, url pattern=${pdfRe.test(pdfUrl)}`
  );
  if (pdfUrl) {
    const served = await fetch(pdfUrl, { signal: AbortSignal.timeout(30000) });
    const body = Buffer.from(await served.arrayBuffer());
    check('uploaded PDF is stored & served (HTTP 200, application/pdf, %PDF bytes)', served.status === 200 && String(served.headers.get('content-type') || '').toLowerCase().includes('application/pdf') && body.subarray(0, 5).toString('latin1') === '%PDF-' && body.length === PDF_BYTES.length, `HTTP ${served.status}, ${body.length} bytes`);
  }
  const badPdfForm = new FormData();
  badPdfForm.append('file', new Blob([Buffer.from('this is not a pdf')], { type: 'application/pdf' }), 'fake.pdf');
  const badPdf = await azin('POST', `/invoices/${invoiceA.id}/pdf`, { token: token1, form: badPdfForm });
  check('POST PDF with fake bytes (application/pdf mime) -> 400 azin_invalid_input', badPdf.status === 400 && badPdf.data?.code === 'azin_invalid_input', `HTTP ${badPdf.status} ${badPdf.data?.code}`);
  const noFileForm = new FormData();
  noFileForm.append('note', 'no file');
  const noFile = await azin('POST', `/invoices/${invoiceA.id}/pdf`, { token: token1, form: noFileForm });
  check('POST PDF without file field -> 400 azin_invalid_input', noFile.status === 400 && noFile.data?.code === 'azin_invalid_input', `HTTP ${noFile.status} ${noFile.data?.code}`);

  // PATCH A additive brand/meta fields; existing totals/items/needs_review/pdf stay intact.
  const patchAFields = await azin('PATCH', `/invoices/${invoiceA.id}`, { token: token1, body: { brand_id: 'iran-ettehad', brand_name: 'ایران اتصال', price_list_version: '1405.02.22', meta: { reviewed: true } } });
  check(
    'PATCH A brand/meta snapshot -> echoed; totals, items, needs_review and PDF preserved',
    patchAFields.status === 200 && patchAFields.data?.brand_id === 'iran-ettehad' && patchAFields.data?.brand_name === 'ایران اتصال' && patchAFields.data?.price_list_version === '1405.02.22' && patchAFields.data?.meta?.reviewed === true && patchAFields.data?.total === 1788690 && patchAFields.data?.items?.[0]?.needs_review === true && patchAFields.data?.items?.[0]?.brand_id === 'iran-ettehad' && patchAFields.data?.items?.[0]?.note === 'یادداشت ردیف' && patchAFields.data?.pdf_url === pdfUrl,
    `HTTP ${patchAFields.status}, total=${patchAFields.data?.total}, brand=${patchAFields.data?.brand_id}`
  );

  // PUT A reset semantics with PDF preserved.
  const putA = await azin('PUT', `/invoices/${invoiceA.id}`, {
    token: token1,
    body: {
      customer: { name: 'مشتری بازنویسی‌شده' },
      items: [{ description: 'کالای تک', quantity: 1, unit_price: 1000000 }],
    },
  });
  const aPut = putA.data || {};
  check(
    'PUT A full body: missing fields reset to defaults (brand/meta/items), number & pdf_url preserved',
    putA.status === 200 && aPut.number === numberA && aPut.status === 'issued' && aPut.source === 'manual' && aPut.subtotal === 1000000 && aPut.discount === 0 && aPut.discount_type === 'amount' && aPut.discount_amount === 0 && aPut.shipping === 0 && aPut.tax_percent === 0 && aPut.tax_amount === 0 && aPut.total === 1000000 && aPut.notes === '' && aPut.valid_until === null && isObj(aPut.meta) && Object.keys(aPut.meta).length === 0 && aPut.pdf_url === pdfUrl && aPut.customer?.name === 'مشتری بازنویسی‌شده' && aPut.brand_id === '' && aPut.brand_name === '' && aPut.price_list_version === '' && aPut.items?.[0]?.needs_review === false && aPut.items?.[0]?.brand_id === '',
    `HTTP ${putA.status}, total=${aPut.total}, pdf kept=${aPut.pdf_url === pdfUrl}`
  );
  const patchA = await azin('PATCH', `/invoices/${invoiceA.id}`, { token: token1, body: { tax_percent: 10 } });
  check('PATCH A tax only -> 10% tax on 1,000,000, items/customer/pdf kept', patchA.status === 200 && patchA.data?.subtotal === 1000000 && patchA.data?.tax_percent === 10 && patchA.data?.tax_amount === 100000 && patchA.data?.total === 1100000 && patchA.data?.customer?.name === 'مشتری بازنویسی‌شده' && patchA.data?.items?.[0]?.description === 'کالای تک' && patchA.data?.pdf_url === pdfUrl, `HTTP ${patchA.status}, total=${patchA.data?.total}`);

  /* --------------------------- AI not configured ----------------------- */
  section('AI proxy (unconfigured)');
  const ai1 = await azin('POST', '/ai/extract', { token: token1, body: {} });
  check('POST /ai/extract unconfigured -> 503 azin_ai_not_configured + contract message', ai1.status === 503 && ai1.data?.code === 'azin_ai_not_configured' && ai1.data?.message === 'سرویس هوش مصنوعی آنلاین روی سایت فعال نیست.' && ai1.data?.data?.status === 503, `HTTP ${ai1.status} ${ai1.data?.code}`);
  const ai2 = await azin('POST', '/ai/extract', { token: token1, body: { ocr_text: 'متن نمونه' } });
  check('POST /ai/extract with ocr_text still 503 when unconfigured (no external AI call)', ai2.status === 503 && ai2.data?.code === 'azin_ai_not_configured');
  check('AI responses contain no remote key / provider secrets', !ai1.text.includes('remote_ai_key') && !ai1.text.includes(secrets.wpcc_key) && !ai2.text.includes('remote_ai_key'));

  /* ------------------------------ leads -------------------------------- */
  section('contact requests (leads)');
  const leadMobile = '0912999' + String(1000 + crypto.randomInt(0, 9000));
  state.leadMobiles.push(leadMobile);
  const leadInvalidBad = [];
  const leadInvalidCases = [
    ['missing consent', { mobile: leadMobile, channel: 'sms' }],
    ['non-boolean consent', { mobile: leadMobile, channel: 'sms', consent: 'yes' }],
    ['invalid channel', { mobile: leadMobile, channel: 'telegram', consent: true }],
    ['invalid mobile', { mobile: '12345', channel: 'sms', consent: true }],
  ];
  for (const [label, body] of leadInvalidCases) {
    const r = await azin('POST', '/contact-requests', { body });
    if (!(r.status === 400 && r.data?.code === 'azin_invalid_input')) leadInvalidBad.push(`${label}->${r.status}/${r.data?.code}`);
  }
  check('contact-requests validation (consent/channel/mobile) -> 400 azin_invalid_input', leadInvalidBad.length === 0, leadInvalidBad.length ? leadInvalidBad.join('; ') : `all ${leadInvalidCases.length} 400`);

  const guestLead = await azin('POST', '/contact-requests', { body: { mobile: leadMobile, name: 'سرنخ مهمان', brand: 'iran-ettehad', channel: 'sms', note: 'درخواست آزمایشی مهمان', consent: true } });
  if (guestLead.data?.id) state.leadIds.push(Number(guestLead.data.id));
  const guestLeadId = Number(guestLead.data?.id || 0);
  const guestLeadRow = guestLeadId ? (await dbQuery(`SELECT * FROM ${PREFIX}azin_contact_requests WHERE id = ${guestLeadId}`))[0] : null;
  check(
    'POST /contact-requests (guest) -> 201 pending + stored row, brand_name auto-filled, user_id NULL',
    guestLead.status === 201 && guestLeadId > 0 && guestLead.data?.status === 'pending' && guestLead.data?.message === 'درخواست شما ثبت شد؛ کارشناسان ما پس از بررسی با شما ارتباط می‌گیرند.' && guestLeadRow && guestLeadRow.user_id === null && guestLeadRow.mobile === leadMobile && guestLeadRow.name === 'سرنخ مهمان' && guestLeadRow.brand === 'iran-ettehad' && guestLeadRow.brand_name === 'ایران اتصال' && guestLeadRow.channel === 'sms' && guestLeadRow.note === 'درخواست آزمایشی مهمان' && num(guestLeadRow.consent) === 1 && guestLeadRow.status === 'pending' && /^[a-f0-9]{64}$/.test(String(guestLeadRow.ip_hash)) && num(guestLeadRow.created_at !== '') === 1,
    `HTTP ${guestLead.status}, id=${guestLeadId}, brand_name=${guestLeadRow?.brand_name}, user_id=${guestLeadRow?.user_id}`
  );

  const authLead = await azin('POST', '/contact-requests', { token: token1, body: { mobile: leadMobile, name: 'سرنخ کاربر', brand: 'azin', channel: 'whatsapp', consent: true } });
  if (authLead.data?.id) state.leadIds.push(Number(authLead.data.id));
  const authLeadId = Number(authLead.data?.id || 0);
  const authLeadRow = authLeadId ? (await dbQuery(`SELECT * FROM ${PREFIX}azin_contact_requests WHERE id = ${authLeadId}`))[0] : null;
  check(
    'POST /contact-requests (valid app token) -> 201 with user_id + brand_name auto-filled',
    authLead.status === 201 && authLeadId > 0 && authLeadRow && num(authLeadRow.user_id) === user1Id && authLeadRow.mobile === leadMobile && authLeadRow.channel === 'whatsapp' && authLeadRow.brand === 'azin' && authLeadRow.brand_name === 'آذین لوله' && guestLeadId !== authLeadId,
    `HTTP ${authLead.status}, user_id=${authLeadRow?.user_id}, brand_name=${authLeadRow?.brand_name}`
  );

  const consentFalseLead = await azin('POST', '/contact-requests', { token: token1, body: { mobile: leadMobile, channel: 'bale', consent: false } });
  if (consentFalseLead.data?.id) state.leadIds.push(Number(consentFalseLead.data.id));
  const consentFalseId = Number(consentFalseLead.data?.id || 0);
  const consentFalseRow = consentFalseId ? (await dbQuery(`SELECT consent, status, channel FROM ${PREFIX}azin_contact_requests WHERE id = ${consentFalseId}`))[0] : null;
  check('POST /contact-requests consent=false accepted as boolean, stored 0', consentFalseLead.status === 201 && consentFalseId > 0 && consentFalseRow && num(consentFalseRow.consent) === 0 && consentFalseRow.channel === 'bale' && consentFalseRow.status === 'pending', `HTTP ${consentFalseLead.status}, consent=${consentFalseRow?.consent}`);

  const leadRate = await azin('POST', '/contact-requests', { body: { mobile: leadMobile, channel: 'sms', consent: true } });
  const leadRetry = Number(leadRate.headers.get('retry-after') || 0);
  check('POST /contact-requests 4th in 10 min -> 429 azin_rate_limited + Retry-After', leadRate.status === 429 && leadRate.data?.code === 'azin_rate_limited' && leadRetry > 0 && leadRetry <= 600, `HTTP ${leadRate.status}, Retry-After=${leadRetry}s`);

  // Admin-only delete helper: customer token / anonymous must be forbidden, WPCC admin allowed.
  const leadDelAsCustomer = await azin('DELETE', `/admin/contact-requests/${guestLeadId}`, { token: token1 });
  const leadDelAnon = await azin('DELETE', `/admin/contact-requests/${guestLeadId}`);
  const leadDel1 = await azinAsAdmin('DELETE', `/admin/contact-requests/${guestLeadId}`);
  const leadDel2 = await azinAsAdmin('DELETE', `/admin/contact-requests/${authLeadId}`);
  const leadDel3 = await azinAsAdmin('DELETE', `/admin/contact-requests/${consentFalseId}`);
  const leadDelMissing = await azinAsAdmin('DELETE', '/admin/contact-requests/999999');
  const leadsLeft = (await dbQuery(`SELECT COUNT(*) AS c FROM ${PREFIX}azin_contact_requests WHERE mobile = '${leadMobile}'`))[0];
  if (leadDel1.status === 200 && leadDel2.status === 200 && leadDel3.status === 200) state.leadIds = [];
  check(
    'admin lead delete: customer/anon -> 403, WPCC admin -> 200, missing -> 404, DB rows removed',
    leadDelAsCustomer.status === 403 && leadDelAsCustomer.data?.code === 'azin_forbidden' && leadDelAnon.status === 403 && [leadDel1, leadDel2, leadDel3].every((r) => r.status === 200 && r.data?.success === true) && leadDelMissing.status === 404 && leadDelMissing.data?.code === 'azin_lead_not_found' && num(leadsLeft?.c) === 0,
    `customer=${leadDelAsCustomer.status}, anon=${leadDelAnon.status}, admin=${leadDel1.status}/${leadDel2.status}/${leadDel3.status}, left=${leadsLeft?.c}`
  );

  /* --------------------------- notifications --------------------------- */
  section('notifications');
  const notifNoAuth = await azin('GET', '/notifications');
  check('GET /notifications without token -> 401 azin_unauthorized', notifNoAuth.status === 401 && notifNoAuth.data?.code === 'azin_unauthorized', `HTTP ${notifNoAuth.status}`);
  const notifTitle = 'اعلان آزمایشی ' + m1.slice(-4);
  const notifBody = 'متن آزمایشی اعلان برای بررسی مسیر خواندن اعلان‌ها.';
  const notifCreateAsCustomer = await azin('POST', '/admin/notifications', { token: token1, body: { title: notifTitle, body: notifBody, type: 'info' } });
  check('POST /admin/notifications as customer -> 403 azin_forbidden', notifCreateAsCustomer.status === 403 && notifCreateAsCustomer.data?.code === 'azin_forbidden', `HTTP ${notifCreateAsCustomer.status}`);
  const notifCreate = await azinAsAdmin('POST', '/admin/notifications', { title: notifTitle, body: notifBody, type: 'info' });
  const notifId = Number(notifCreate.data?.id || 0);
  if (notifId) state.notificationIds.push(notifId);
  check('POST /admin/notifications (WPCC admin) -> 201 {id, success:true}', notifCreate.status === 201 && notifId > 0 && notifCreate.data?.success === true, `HTTP ${notifCreate.status}, id=${notifId}`);

  const notifList1 = await azin('GET', '/notifications', { token: token1 });
  const n1 = (notifList1.data?.items || []).find((n) => n.id === notifId);
  const unreadCalc1 = (notifList1.data?.items || []).filter((n) => n.read_at === null).length;
  check(
    'GET /notifications -> 200 latest visible, global notification unread for user1',
    notifList1.status === 200 && Array.isArray(notifList1.data?.items) && n1 && n1.title === notifTitle && n1.body === notifBody && n1.type === 'info' && n1.read_at === null && isoRe.test(String(n1.created_at || '')) && notifList1.data?.unread === unreadCalc1 && notifList1.data.unread >= 1 && notifList1.data?.items?.length <= 30,
    `HTTP ${notifList1.status}, item found=${Boolean(n1)}, unread=${notifList1.data?.unread}, items=${notifList1.data?.items?.length}`
  );
  const notifList2 = await azin('GET', '/notifications', { token: token2b });
  const n2 = (notifList2.data?.items || []).find((n) => n.id === notifId);
  check('GET /notifications user2 also sees global notification unread', notifList2.status === 200 && n2 && n2.read_at === null, `HTTP ${notifList2.status}, found=${Boolean(n2)}`);

  const notifRead1 = await azin('POST', `/notifications/${notifId}/read`, { token: token1, body: {} });
  const notifList1b = await azin('GET', '/notifications', { token: token1 });
  const n1b = (notifList1b.data?.items || []).find((n) => n.id === notifId);
  const unreadCalc1b = (notifList1b.data?.items || []).filter((n) => n.read_at === null).length;
  const notifList2b = await azin('GET', '/notifications', { token: token2b });
  const n2b = (notifList2b.data?.items || []).find((n) => n.id === notifId);
  const notifReadAgain = await azin('POST', `/notifications/${notifId}/read`, { token: token1, body: {} });
  check(
    'POST /notifications/{id}/read -> 200, read_at ISO for user1, unread decremented, user2 still unread (per-user state)',
    notifRead1.status === 200 && notifRead1.data?.success === true && n1b && isoRe.test(String(n1b.read_at || '')) && notifList1b.data?.unread === unreadCalc1b && notifList1b.data.unread === notifList1.data.unread - 1 && n2b && n2b.read_at === null && notifReadAgain.status === 200,
    `read HTTP ${notifRead1.status}, unread ${notifList1.data?.unread}->${notifList1b.data?.unread}, user2 read_at=${n2b?.read_at}`
  );
  const notifReadMissing = await azin('POST', '/notifications/999999/read', { token: token1, body: {} });
  check('POST /notifications/999999/read -> 404 azin_notification_not_found', notifReadMissing.status === 404 && notifReadMissing.data?.code === 'azin_notification_not_found', `HTTP ${notifReadMissing.status} ${notifReadMissing.data?.code}`);
  const notifReadAsAdmin = await azinAsAdmin('DELETE', `/admin/notifications/${notifId}`);
  const notifDelMissing = await azinAsAdmin('DELETE', '/admin/notifications/999999');
  const notifRowsLeft = (await dbQuery(`SELECT COUNT(*) AS c FROM ${PREFIX}azin_notifications WHERE id = ${notifId}`))[0];
  if (notifReadAsAdmin.status === 200) state.notificationIds = [];
  check('admin notification delete -> 200, missing -> 404, DB row removed', notifReadAsAdmin.status === 200 && notifReadAsAdmin.data?.success === true && notifDelMissing.status === 404 && notifDelMissing.data?.code === 'azin_notification_not_found' && num(notifRowsLeft?.c) === 0, `delete=${notifReadAsAdmin.status}, missing=${notifDelMissing.status}, left=${notifRowsLeft?.c}`);

  /* ------------------------------ OCR jobs ----------------------------- */
  section('OCR telemetry jobs');
  const ocrNoAuth = await azin('POST', '/ocr/jobs', { body: { source_type: 'camera', engine: 'tesseract', status: 'success' } });
  check('POST /ocr/jobs without token -> 401 azin_unauthorized', ocrNoAuth.status === 401 && ocrNoAuth.data?.code === 'azin_unauthorized', `HTTP ${ocrNoAuth.status}`);
  const ocrInvalidBad = [];
  const ocrInvalidCases = [
    ['bad source_type', { source_type: 'scanner', engine: 'tesseract', status: 'success' }],
    ['bad status', { source_type: 'camera', engine: 'tesseract', status: 'done' }],
    ['missing engine', { source_type: 'camera', status: 'success' }],
    ['confidence > 1', { source_type: 'camera', engine: 'tesseract', status: 'success', confidence: 1.5 }],
    ['negative duration', { source_type: 'camera', engine: 'tesseract', status: 'success', duration_ms: -5 }],
  ];
  for (const [label, body] of ocrInvalidCases) {
    const r = await azin('POST', '/ocr/jobs', { token: token1, body });
    if (!(r.status === 400 && r.data?.code === 'azin_invalid_input')) ocrInvalidBad.push(`${label}->${r.status}/${r.data?.code}`);
  }
  check('OCR job validation (source_type/status/engine/confidence/duration) -> 400 azin_invalid_input', ocrInvalidBad.length === 0, ocrInvalidBad.length ? ocrInvalidBad.join('; ') : `all ${ocrInvalidCases.length} 400`);

  const longExcerpt = 'متن آزمایشی '.repeat(80);
  const ocrJob1 = await azin('POST', '/ocr/jobs', { token: token1, body: { source_type: 'camera', engine: 'tesseract', status: 'success', confidence: 0.87, duration_ms: 1234, items_count: 5, text_excerpt: longExcerpt, error: '' } });
  const ocrId1 = Number(ocrJob1.data?.id || 0);
  if (ocrId1) state.ocrIds.push(ocrId1);
  const ocrRow1 = ocrId1 ? (await dbQuery(`SELECT * FROM ${PREFIX}azin_ocr_jobs WHERE id = ${ocrId1}`))[0] : null;
  check(
    'POST /ocr/jobs job1 -> 201 {id, success:true}, stored fields, excerpt truncated to 600 chars',
    ocrJob1.status === 201 && ocrId1 > 0 && ocrJob1.data?.success === true && ocrRow1 && num(ocrRow1.user_id) === user1Id && ocrRow1.source_type === 'camera' && ocrRow1.engine === 'tesseract' && ocrRow1.status === 'success' && Math.abs(num(ocrRow1.confidence) - 0.87) < 0.001 && num(ocrRow1.duration_ms) === 1234 && num(ocrRow1.items_count) === 5 && String(ocrRow1.text_excerpt).length === 600 && ocrRow1.error === null,
    `HTTP ${ocrJob1.status}, id=${ocrId1}, excerpt_len=${String(ocrRow1?.text_excerpt || '').length}`
  );
  const ocrJob2 = await azin('POST', '/ocr/jobs', { token: token1, body: { source_type: 'pdf', engine: 'local-gemma-4-e2b', status: 'fallback', error: 'مدل محلی در دسترس نبود' } });
  const ocrId2 = Number(ocrJob2.data?.id || 0);
  if (ocrId2) state.ocrIds.push(ocrId2);
  const ocrRow2 = ocrId2 ? (await dbQuery(`SELECT * FROM ${PREFIX}azin_ocr_jobs WHERE id = ${ocrId2}`))[0] : null;
  check('POST /ocr/jobs job2 (fallback, defaults) -> 201; confidence 0, excerpt NULL, error stored', ocrJob2.status === 201 && ocrId2 > 0 && ocrRow2 && ocrRow2.source_type === 'pdf' && ocrRow2.engine === 'local-gemma-4-e2b' && ocrRow2.status === 'fallback' && num(ocrRow2.confidence) === 0 && num(ocrRow2.duration_ms) === 0 && num(ocrRow2.items_count) === 0 && ocrRow2.text_excerpt === null && ocrRow2.error === 'مدل محلی در دسترس نبود', `HTTP ${ocrJob2.status}, id=${ocrId2}`);
  const ocrDelAsCustomer = await azin('DELETE', `/admin/ocr-jobs/${ocrId1}`, { token: token1 });
  const ocrDel1 = await azinAsAdmin('DELETE', `/admin/ocr-jobs/${ocrId1}`);
  const ocrDel2 = await azinAsAdmin('DELETE', `/admin/ocr-jobs/${ocrId2}`);
  const ocrDelMissing = await azinAsAdmin('DELETE', '/admin/ocr-jobs/999999');
  const ocrRowsLeft = (await dbQuery(`SELECT COUNT(*) AS c FROM ${PREFIX}azin_ocr_jobs WHERE id IN (${ocrId1}, ${ocrId2})`))[0];
  if (ocrDel1.status === 200 && ocrDel2.status === 200) state.ocrIds = [];
  check('admin OCR job delete: customer -> 403, WPCC admin -> 200, missing -> 404, DB rows removed', ocrDelAsCustomer.status === 403 && ocrDelAsCustomer.data?.code === 'azin_forbidden' && ocrDel1.status === 200 && ocrDel2.status === 200 && ocrDelMissing.status === 404 && ocrDelMissing.data?.code === 'azin_ocr_job_not_found' && num(ocrRowsLeft?.c) === 0, `customer=${ocrDelAsCustomer.status}, admin=${ocrDel1.status}/${ocrDel2.status}, missing=${ocrDelMissing.status}, left=${ocrRowsLeft?.c}`);

  /* ------------------------------- deletes ----------------------------- */
  section('invoice deletion');
  const delA = await azin('DELETE', `/invoices/${invoiceA.id}`, { token: token1 });
  const getADeleted = await azin('GET', `/invoices/${invoiceA.id}`, { token: token1 });
  const delA2 = await azin('DELETE', `/invoices/${invoiceA.id}`, { token: token1 });
  const delB = await azin('DELETE', `/invoices/${invoiceB.id}`, { token: token1 });
  const listEmpty = await azin('GET', '/invoices', { token: token1 });
  check('DELETE own invoices -> 200; then 404; list total 0', delA.status === 200 && delA.data?.success === true && getADeleted.status === 404 && delA2.status === 404 && delB.status === 200 && delB.data?.success === true && listEmpty.status === 200 && listEmpty.data?.total === 0 && listEmpty.data?.items?.length === 0, `delA=${delA.status}, getAfter=${getADeleted.status}, delAgain=${delA2.status}, delB=${delB.status}, total=${listEmpty.data?.total}`);
  state.invoiceIds = [];
  if (pdfUrl) {
    try {
      const afterDel = await fetch(pdfUrl, { signal: AbortSignal.timeout(30000) });
      check('deleting invoice removes its uploaded PDF file (URL 404)', afterDel.status === 404, `HTTP ${afterDel.status}`);
    } catch (err) {
      check('deleting invoice removes its uploaded PDF file (URL 404)', false, err.message);
    }
  }

  /* ------------------------------- logout ------------------------------ */
  section('logout');
  const lo1 = await azin('POST', '/auth/logout', { token: token1 });
  const me1After = await azin('GET', '/auth/me', { token: token1 });
  const lo2b = await azin('POST', '/auth/logout', { token: token2b });
  const me2bAfter = await azin('GET', '/auth/me', { token: token2b });
  check('logout token1 -> 200 then /auth/me -> 401; logout token2b -> 200 then 401', lo1.status === 200 && lo1.data?.success === true && me1After.status === 401 && me1After.data?.code === 'azin_unauthorized' && lo2b.status === 200 && me2bAfter.status === 401, `token1 after=${me1After.status}, token2b after=${me2bAfter.status}`);
  state.tokens.clear();
} catch (err) {
  check('unexpected test exception', false, err && err.stack ? err.stack.split('\n').slice(0, 3).join(' | ') : String(err));
} finally {
  try {
    await cleanup();
  } catch (err) {
    check('cleanup crashed', false, err && err.message ? err.message : String(err));
  }
}

/* ------------------------------- summary ------------------------------- */

const failed = results.filter((r) => !r.ok);
console.log(`\n===== SUMMARY: ${results.length - failed.length}/${results.length} passed =====`);
console.log(`test mobiles: ${m1}, ${m2}`);
if (failed.length) {
  for (const f of failed) console.log(`FAILED: ${f.name}${f.detail ? ` — ${f.detail}` : ''}`);
  process.exitCode = 1;
} else {
  console.log('ALL CHECKS PASSED');
}
