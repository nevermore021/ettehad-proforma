#!/usr/bin/env node
/**
 * Live black-box test for Azin Proforma API v2 (plugin 2.0.0).
 *
 * READY TO RUN AFTER DEPLOY, BUT NOT RUN BY THE AUTHOR. Run only with the
 * lead's explicit approval against the deployed staging/production site:
 *
 *   node scripts/backend-test-v2.mjs
 *
 * Credentials: env WPCC_KEY or ../.secrets/secrets.json (never printed).
 * Env: AZIN_BASE_URL (default https://mohsenfathiai.ir), AZIN_TABLE_PREFIX (wp_).
 *
 * What it covers
 *   - immutable issued invoices / revise / history 409s
 *   - Idempotency-Key replay + conflict
 *   - OTP verify rate limit (per mobile), delivery object incl. sms=disabled
 *   - price versions: preview (valid/invalid/PDF rejection), create draft,
 *     duplicate 409, publish, one-active-per-brand, create+publish, rollback,
 *     published-delete 409, cleanup, /catalog + /brands DB serving
 *   - orders: create (owner), idempotent replay, transitions, history,
 *     admin-only status changes, ownership isolation
 *   - public verify: minimal fields, bad/missing token 404, old revision
 *     still verifies with is_current=false
 *   - access control: user B cannot read/revise/order user A's documents;
 *     admin-only routes reject customers/anonymous (403)
 *
 * Cleanup / safety
 *   The test uses one throwaway brand `zz-test-<runId>`, two throwaway OTP
 *   users, and never touches real brands/catalogs/settings.
 *   Issued invoices and orders cannot be deleted through the API (by design).
 *   The script probes whether WPCC `db/query` accepts a harmless no-op DELETE
 *   (`... WHERE id = 0`). If it does, cleanup removes only the tracked test
 *   users' rows via SQL and verifies zero leftovers. If WPCC is read-only, the
 *   issued-invoice group is SKIPPED (exit code 2) so no unremovable data is
 *   created. Set AZIN_V2_ALLOW_ISSUED_LEFTOVERS=1 to run that group anyway
 *   (cleanup then reports the remaining rows and the script fails cleanup
 *   verification unless DB writes become available).
 *
 * This script does NOT deploy anything, does not change settings and does not
 * print credentials.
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
const ALLOW_LEFTOVERS = process.env.AZIN_V2_ALLOW_ISSUED_LEFTOVERS === '1';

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
  results.push({ name, ok: Boolean(ok), skipped: false });
  console.log(`${ok ? 'PASS' : 'FAIL'} ${name}${detail ? ` — ${detail}` : ''}`);
  return Boolean(ok);
}
function skip(name, reason) {
  results.push({ name, ok: false, skipped: true });
  console.log(`SKIP ${name}${reason ? ` — ${reason}` : ''}`);
}
function section(title) {
  console.log(`\n== ${title} ==`);
}
const isObj = (v) => v !== null && typeof v === 'object' && !Array.isArray(v);
const num = (v) => Number(v);
const sleep = (ms) => new Promise((resolve) => setTimeout(resolve, ms));
const isoRe = /^\d{4}-\d{2}-\d{2}T\d{2}:\d{2}:\d{2}\+00:00$/;
const NONCE = () => crypto.randomBytes(8).toString('hex');

/* ------------------------------- clients ------------------------------- */

async function azin(method, apiPath, { token, body, form, headers: extra } = {}) {
  const headers = { Accept: 'application/json', ...(extra || {}) };
  if (token) headers.Authorization = `Bearer ${token}`;
  let payload;
  if (form) payload = form;
  else if (body !== undefined) {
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

// Calls an admin-only Azin REST helper authenticated with the WPCC key.
async function azinAsAdmin(method, apiPath, { body, form, headers: extra } = {}) {
  const headers = { Authorization: `Bearer ${secrets.wpcc_key}`, Accept: 'application/json', ...(extra || {}) };
  let payload;
  if (form) payload = form;
  else if (body !== undefined) {
    headers['Content-Type'] = 'application/json';
    payload = JSON.stringify(body);
  }
  const res = await fetch(API + apiPath, { method, headers, body: payload, signal: AbortSignal.timeout(60000) });
  const text = await res.text();
  let data;
  try { data = JSON.parse(text); } catch { data = text; }
  return { status: res.status, data, text, headers: res.headers };
}

// Read-only WPCC query (used for OTP codes and cleanup verification).
async function dbQuery(sql) {
  const r = await wpcc('POST', '/db/query', { json: { sql } });
  if (r.status !== 200) throw new Error(`WPCC db/query failed: HTTP ${r.status}`);
  return Array.isArray(r.data?.rows) ? r.data.rows : [];
}

// Try a write through WPCC db/query. Returns { ok, status }. Used only for
// harmless probes and for deleting the throwaway test rows of this run.
async function dbWrite(sql) {
  try {
    const r = await wpcc('POST', '/db/query', { json: { sql } });
    return { ok: r.status === 200 && r.data?.error === undefined, status: r.status, data: r.data };
  } catch (err) {
    return { ok: false, status: 0, data: err.message };
  }
}

async function wpccDeleteUser(id) {
  return wpcc('DELETE', `/users/${Number(id)}?reassign=1`, { headers: { 'Idempotency-Key': `azin-v2-del-${id}-${NONCE()}` } });
}

const SQL_IN = (values) => (values.length ? values.map((v) => Number(v)).join(',') : '0');

/* ------------------------------- state --------------------------------- */

const RUN = crypto.randomBytes(4).toString('hex');
const TEST_BRAND = `zz-test-${RUN}`;
const V1 = `PL-ZZ-${RUN}-A`;
const V2 = `PL-ZZ-${RUN}-B`;
const state = {
  mobiles: [],
  tokens: new Map(), // token -> userId
  userIds: new Set(),
  invoices: [], // {id, token, status}
  orders: new Set(),
  versionIds: new Set(),
  brands: new Set([TEST_BRAND]),
  dbWrite: false,
  issuedGroupRan: false,
  issuedGroupSkipped: false,
  priceGroupRan: false,
};
// Filled from GET /catalog?brand=iran-ettehad just before issuing test invoices
// so snapshot-meta assertions compare against the list the client actually saw.
const invoiceCtx = { brand: 'iran-ettehad', brandName: 'ایران اتصال', priceListVersion: '' };

/* --------------------------- payload helpers --------------------------- */

function invoiceBody({ status = 'issued', brand = invoiceCtx.brand, brandName = invoiceCtx.brandName, priceListVersion = invoiceCtx.priceListVersion, quantity = 1, notes = '' }) {
  return {
    status,
    brand_id: brand,
    brand_name: brandName,
    price_list_version: priceListVersion,
    customer: { name: 'AZIN V2 TEST', phone: '09120000000', address: 'TEST ADDRESS' },
    items: [
      {
        description: 'AZIN V2 TEST ITEM',
        size: '2/5',
        spec: 'SCH40',
        quantity,
        unit: 'عدد',
        unit_price: 100000,
        catalog_id: 'zz-test:item',
      },
    ],
    discount: 0,
    discount_type: 'amount',
    tax_percent: 0,
    notes,
    source: 'manual',
  };
}

function priceCsv({ light = '۴۷٬۰۰۰', heavy = '120000', bad = false } = {}) {
  const lines = [
    'category_id,category_title,variant_id,title,size,spec,description,unit,bag_count,price_light,price_heavy',
    `pipe,لوله تست,zz-1,کالای تست ۱,2/5,SCH40,توضیح تست,عدد,10,"${light}","${heavy}"`,
    `pipe,لوله تست,zz-2,کالای تست ۲,3,SCH40,,عدد,,"۷۲٬۰۰۰",160000`,
  ];
  if (bad) lines.push('pipe,لوله تست,zz-3,کالای تست ۳,4,SCH40,,عدد,,-5,200000');
  return lines.join('\n');
}

function priceMeta() {
  return {
    brand: TEST_BRAND,
    brand_name: 'ZZ Test Brand',
    title: 'ZZ Test Brand',
    list_no: 'PL-ZZ-TEST',
    source_date: '1405/08/10',
    effective_from: '2026-12-24',
    price_valid_until: '2027-01-24',
  };
}

const PDF_BYTES = Buffer.from(
  '%PDF-1.4\n1 0 obj<</Type/Catalog/Pages 2 0 R>>endobj\n2 0 obj<</Type/Pages/Kids[]/Count 0>>endobj\ntrailer<</Root 1 0 R>>\n%%EOF\n',
  'latin1'
);

/* --------------------------- OTP login helper --------------------------- */

async function loginUser(mobile, name) {
  const req = await azin('POST', '/auth/request-code', { body: { mobile, name } });
  const d = req.data?.delivery;
  const deliveryOk = isObj(d) && ['email', 'telegram', 'sms'].every((k) => ['sent', 'failed', 'disabled'].includes(d[k])) && d.admin_panel === 'available';
  check(`request-code ${mobile.slice(-4)} -> 200 delivery {email,telegram,sms,admin_panel}`, req.status === 200 && Number.isInteger(req.data?.request_id) && req.data?.expires_in === 600 && deliveryOk && !('code' in (req.data || {})), `HTTP ${req.status} keys=${Object.keys(req.data || {}).join(',')}`);
  check(`request-code ${mobile.slice(-4)}: sms disabled in default deployment`, d?.sms === 'disabled', `sms=${d?.sms} (expected disabled; enable the flag + provider yourself only deliberately)`);
  const row = (await dbQuery(`SELECT id, code, status, delivery_status FROM ${PREFIX}azin_otp_requests WHERE id = ${num(req.data?.request_id)}`))[0];
  check(`OTP row ${num(req.data?.request_id)} persisted pending and delivery_status includes sms`, Boolean(row) && row.status === 'pending' && String(row.delivery_status || '').includes('"sms"'), row ? `status=${row.status}` : 'missing');
  if (!row?.code) throw new Error('OTP code row not readable; cannot continue login');
  const code = String(row.code);
  const ver = await azin('POST', '/auth/verify-code', { body: { mobile, code, name, device: 'backend-test-v2' } });
  const token = String(ver.data?.token || '');
  const uid = num(ver.data?.user?.id);
  check(`verify-code ${mobile.slice(-4)} -> 200 token + azin_customer`, ver.status === 200 && /^[a-f0-9]{64}$/.test(token) && uid > 2 && ver.data?.user?.role === 'azin_customer', `HTTP ${ver.status}, user=${uid}`);
  state.tokens.set(token, uid);
  state.userIds.add(uid);
  return { token, uid, requestId: num(req.data?.request_id), delivery: d };
}

/* ------------------------------- main ---------------------------------- */

let userA = { token: '', uid: 0 };
let userB = { token: '', uid: 0 };
let draftA = null;
let issuedA = null;
let issuedA2 = null;
let issuedB = null;
let orderA1 = null;
let orderA2 = null;
let orderB = null;
let verifyTokenA1 = '';
let verifyTokenA2 = '';
let healthOk = false;
let issuedGroupBlocked = false;

async function run() {
  console.log(`test brand: ${TEST_BRAND}; run id: ${RUN}`);
  section('health & schema');
  const health = await azin('GET', '/health');
  healthOk = health.status === 200 && health.data?.ok === true && health.data?.plugin_version === '2.0.0' && health.data?.api_version === 2 && isoRe.test(String(health.data?.time || ''));
  check('GET /health -> 200, plugin 2.0.0, api_version 2', healthOk, `HTTP ${health.status} version=${health.data?.plugin_version}`);

  for (const [table, cols] of Object.entries({
    azin_price_versions: ['id', 'brand_slug', 'version', 'list_no', 'source_date', 'effective_from', 'price_valid_until', 'status', 'payload', 'source_name', 'source_sha256', 'parent_version', 'created_by', 'created_at', 'published_at'],
    azin_orders: ['id', 'order_no', 'invoice_id', 'user_id', 'status', 'total', 'currency', 'created_at', 'updated_at'],
    azin_order_status_history: ['id', 'order_id', 'from_status', 'to_status', 'actor_type', 'actor_id', 'note', 'created_at'],
  })) {
    let names = [];
    try { names = (await dbQuery(`SHOW COLUMNS FROM ${PREFIX}${table}`)).map((c) => c.Field); } catch { /* reported below */ }
    check(`table ${table} exists with V2 columns`, cols.every((c) => names.includes(c)), `${names.length} columns`);
  }

  // Cleanup-capability probe: a no-op DELETE on an existing table. WPCC
  // db/query is documented as read-only; if it is, this touches zero rows.
  await dbQuery(`SELECT id FROM ${PREFIX}azin_idempotency LIMIT 1`).catch(() => []);
  const probe = await dbWrite(`DELETE FROM ${PREFIX}azin_idempotency WHERE id = 0`);
  state.dbWrite = probe.ok;
  console.log(`WPCC db/query write probe (no-op DELETE): ${probe.ok ? 'accepted' : 'rejected'} (HTTP ${probe.status})`);

  section('public config & auth guards');
  const cfg = await azin('GET', '/app/config');
  const c = cfg.data || {};
  check('GET /app/config -> 200 with V2 additive catalog source fields', cfg.status === 200 && isObj(c) && ['db', 'bundled'].includes(c.catalog?.active_source) && 'price_version_id' in (c.catalog || {}) && 'effective_from' in (c.catalog || {}) && 'price_valid_until' in (c.catalog || {}) && 'published_at' in (c.catalog || {}), `active_source=${c.catalog?.active_source}`);
  check('app/config advertises orders + verify_invoice endpoints, no key leak', c.endpoints?.orders === '/orders' && c.endpoints?.verify_invoice === '/verify/invoice/{id}' && !cfg.text.includes(secrets.wpcc_key) && !cfg.text.includes('otp_sms_api_key'), `orders=${c.endpoints?.orders}`);
  const noTok = await azin('GET', '/catalog');
  check('GET /catalog without token -> 401 azin_unauthorized', noTok.status === 401 && noTok.data?.code === 'azin_unauthorized', `HTTP ${noTok.status}`);
  const noTokOrders = await azin('GET', '/orders');
  check('GET /orders without token -> 401 azin_unauthorized', noTokOrders.status === 401 && noTokOrders.data?.code === 'azin_unauthorized', `HTTP ${noTokOrders.status}`);
  const noTokAdmin = await azin('GET', '/admin/price-versions');
  check('GET /admin/price-versions anonymous -> 403 azin_forbidden', noTokAdmin.status === 403 && noTokAdmin.data?.code === 'azin_forbidden', `HTTP ${noTokAdmin.status} ${noTokAdmin.data?.code}`);

  section('OTP login (throwaway users) + verify rate limit');
  const m1 = '0912999' + String(1000 + crypto.randomInt(0, 9000));
  let m2 = '0912999' + String(1000 + crypto.randomInt(0, 9000));
  while (m2 === m1) m2 = '0912999' + String(1000 + crypto.randomInt(0, 9000));
  state.mobiles.push(m1, m2);
  userA = await loginUser(m1, 'کاربر تست الف');
  userB = await loginUser(m2, 'کاربر تست ب');
  const tokenA = userA.token;
  const tokenB = userB.token;

  // Per-mobile verify limit is 10 hits / 10 min. userA already used one hit
  // for the successful verify above, so 9 more wrong attempts are accepted
  // and the 10th is rate-limited (429 + Retry-After).
  let wrongAccepted = 0;
  let limited = null;
  for (let i = 0; i < 10; i++) {
    const r = await azin('POST', '/auth/verify-code', { body: { mobile: m1, code: '000000' } });
    if (r.status === 429) { limited = r; break; }
    if (r.status === 401 || r.status === 410) wrongAccepted++;
  }
  check('verify-code rate limit: 10th hit -> 429 azin_rate_limited', limited?.status === 429 && limited?.data?.code === 'azin_rate_limited' && Number(limited?.data?.data?.retry_after) >= 1 && Number(limited?.headers?.get('retry-after')) >= 1, `accepted_wrong=${wrongAccepted}, limited=${limited?.status}, retry=${limited?.data?.data?.retry_after}`);
  check('verify-code rate limit kicks in after 10 accepted hits', wrongAccepted === 9, `accepted wrong attempts=${wrongAccepted}`);

  section('admin access control (customer vs WPCC admin)');
  const adminList0 = await azinAsAdmin('GET', '/admin/price-versions');
  check('WPCC admin GET /admin/price-versions -> 200', adminList0.status === 200 && Array.isArray(adminList0.data?.items), `HTTP ${adminList0.status}`);
  const custList = await azin('GET', '/admin/price-versions', { token: tokenA });
  check('customer GET /admin/price-versions -> 403', custList.status === 403 && custList.data?.code === 'azin_forbidden', `HTTP ${custList.status}`);
  const custPreview = await azin('POST', '/admin/price-versions/preview', { token: tokenA, body: { brand: TEST_BRAND, text_payload: priceCsv() } });
  check('customer POST /admin/price-versions/preview -> 403', custPreview.status === 403, `HTTP ${custPreview.status}`);

  /* ------------------------- price versions ------------------------- */
  section('price versions: preview (dry-run)');
  state.priceGroupRan = true;
  const meta = priceMeta();
  const prev = await azinAsAdmin('POST', '/admin/price-versions/preview', { body: { ...meta, version: V1, text_payload: priceCsv() } });
  check('preview valid CSV -> 200 ok=true, 2 rows/2 added, detected csv', prev.status === 200 && prev.data?.ok === true && prev.data?.errors?.length === 0 && prev.data?.summary?.rows === 2 && prev.data?.summary?.categories === 1 && prev.data?.summary?.added === 2 && prev.data?.detected?.format === 'csv', `HTTP ${prev.status} ${JSON.stringify(prev.data?.summary || {})}`);
  check('preview normalizes Persian digits/thousands separator and maps price keys', prev.data?.first_rows?.[0]?.variant_id === 'zz-1' && prev.data?.first_rows?.[0]?.prices?.light === 47000 && prev.data?.first_rows?.[0]?.prices?.heavy === 120000 && prev.data?.first_rows?.[0]?.unit === 'عدد', JSON.stringify(prev.data?.first_rows?.[0]?.prices || {}));
  const afterPreview = await azinAsAdmin('GET', `/admin/price-versions?brand=${encodeURIComponent(TEST_BRAND)}`);
  check('preview is dry-run: no version row created', afterPreview.status === 200 && afterPreview.data?.items?.length === 0, `items=${afterPreview.data?.items?.length}`);

  const prevBad = await azinAsAdmin('POST', '/admin/price-versions/preview', { body: { ...meta, version: V1, text_payload: priceCsv({ bad: true }) } });
  check('preview negative price -> 200 ok=false with invalid_price error', prevBad.status === 200 && prevBad.data?.ok === false && (prevBad.data?.errors || []).some((e) => e.code === 'invalid_price'), `HTTP ${prevBad.status} codes=${(prevBad.data?.errors || []).map((e) => e.code).join(',')}`);
  check('preview invalid response still reports summary/detected/warnings', isObj(prevBad.data?.summary) && Array.isArray(prevBad.data?.warnings) && isObj(prevBad.data?.detected));

  const pdfForm = new FormData();
  pdfForm.append('brand', TEST_BRAND);
  pdfForm.append('file', new Blob([PDF_BYTES], { type: 'application/pdf' }), 'zz-test.pdf');
  const prevPdf = await azinAsAdmin('POST', '/admin/price-versions/preview', { form: pdfForm });
  check('preview raw PDF binary -> 400 azin_pdf_import_unsupported', prevPdf.status === 400 && prevPdf.data?.code === 'azin_pdf_import_unsupported', `HTTP ${prevPdf.status} ${prevPdf.data?.code}`);

  const badCreate = await azinAsAdmin('POST', '/admin/price-versions', { body: { ...meta, version: `${V1}-BAD`, text_payload: priceCsv({ bad: true }) } });
  check('create with invalid CSV -> 400 azin_price_version_invalid (+errors)', badCreate.status === 400 && badCreate.data?.code === 'azin_price_version_invalid' && Array.isArray(badCreate.data?.data?.errors) && badCreate.data.data.errors.length > 0, `HTTP ${badCreate.status} ${badCreate.data?.code}`);

  section('price versions: draft -> publish -> DB catalog -> rollback');
  const created1 = await azinAsAdmin('POST', '/admin/price-versions', { body: { ...meta, version: V1, text_payload: priceCsv() } });
  const ver1 = created1.data?.version;
  if (ver1?.id) state.versionIds.add(num(ver1.id));
  check('create draft -> 201, status draft, published=false', created1.status === 201 && created1.data?.published === false && ver1?.status === 'draft' && num(ver1?.id) > 0 && ver1?.brand_slug === TEST_BRAND && ver1?.version === V1, `HTTP ${created1.status} id=${ver1?.id}`);
  const dup1 = await azinAsAdmin('POST', '/admin/price-versions', { body: { ...meta, version: V1, text_payload: priceCsv() } });
  check('duplicate brand+version -> 409 azin_price_version_exists', dup1.status === 409 && dup1.data?.code === 'azin_price_version_exists', `HTTP ${dup1.status} ${dup1.data?.code}`);

  let pub1 = { status: 0, data: null };
  if (ver1?.id) pub1 = await azinAsAdmin('POST', `/admin/price-versions/${num(ver1.id)}/publish`, { body: {} });
  check('publish draft -> 200 published, no previous published', pub1.status === 200 && pub1.data?.version?.status === 'published' && pub1.data?.archived_version_id === null, `HTTP ${pub1.status} archived=${pub1.data?.archived_version_id}`);

  const cat1 = await azin('GET', `/catalog?brand=${encodeURIComponent(TEST_BRAND)}`, { token: tokenA });
  const cat1v = cat1.data?.categories?.[0]?.variants || [];
  check('/catalog serves published DB catalog (active_source=db, price_version_id, variants)', cat1.status === 200 && cat1.data?.active_source === 'db' && num(cat1.data?.price_version_id) === num(ver1?.id) && cat1.data?.variant_count === 2 && cat1v.length === 2 && cat1v.find((v) => v.id === 'zz-1')?.prices?.light === 47000 && cat1v.find((v) => v.id === 'zz-2')?.prices?.light === 72000, `HTTP ${cat1.status} source=${cat1.data?.active_source}`);
  check('/catalog DB catalog carries version/validity/published_at metadata', cat1.data?.version === V1 && cat1.data?.list_no === 'PL-ZZ-TEST' && cat1.data?.effective_from === '2026-12-24' && cat1.data?.price_valid_until === '2027-01-24' && isoRe.test(String(cat1.data?.published_at || '')), `version=${cat1.data?.version} effective=${cat1.data?.effective_from}`);
  const brands1 = await azin('GET', '/brands', { token: tokenA });
  const tb1 = (brands1.data?.items || []).find((b) => b.slug === TEST_BRAND);
  check('/brands includes test brand with DB source summary', brands1.status === 200 && Boolean(tb1) && tb1?.catalog?.active_source === 'db' && num(tb1?.catalog?.price_version_id) === num(ver1?.id) && tb1?.catalog?.variant_count === 2, `found=${Boolean(tb1)}`);
  const unknownCat = await azin('GET', `/catalog?brand=zz-none-${RUN}`, { token: tokenA });
  check('unknown brand still 404 azin_brand_not_found', unknownCat.status === 404 && unknownCat.data?.code === 'azin_brand_not_found', `HTTP ${unknownCat.status}`);

  const delActive = await azinAsAdmin('DELETE', `/admin/price-versions/${num(ver1?.id)}`);
  check('DELETE published version -> 409 azin_price_version_active', delActive.status === 409 && delActive.data?.code === 'azin_price_version_active', `HTTP ${delActive.status} ${delActive.data?.code}`);

  const changedCsv = priceCsv({ light: '48000' });
  const created2 = await azinAsAdmin('POST', '/admin/price-versions', { body: { ...meta, version: V2, text_payload: changedCsv, publish: true } });
  const ver2 = created2.data?.version;
  if (ver2?.id) state.versionIds.add(num(ver2.id));
  check('create with publish=true -> 201 published, previous version archived', created2.status === 201 && created2.data?.published === true && ver2?.status === 'published' && num(created2.data?.archived_version_id) === num(ver1?.id), `HTTP ${created2.status} archived=${created2.data?.archived_version_id}`);
  const cat2 = await azin('GET', `/catalog?brand=${encodeURIComponent(TEST_BRAND)}`, { token: tokenA });
  const zz1 = (cat2.data?.categories?.[0]?.variants || []).find((v) => v.id === 'zz-1');
  check('publishing second version activates its prices and version id', cat2.status === 200 && num(cat2.data?.price_version_id) === num(ver2?.id) && zz1?.prices?.light === 48000, `price=${zz1?.prices?.light} id=${cat2.data?.price_version_id}`);
  const listBrand = await azinAsAdmin('GET', `/admin/price-versions?brand=${encodeURIComponent(TEST_BRAND)}`);
  const statuses = Object.fromEntries((listBrand.data?.items || []).map((v) => [num(v.id), v.status]));
  check('one published per brand: v1 archived, v2 published, active=v2', statuses[num(ver1?.id)] === 'archived' && statuses[num(ver2?.id)] === 'published' && num(listBrand.data?.active?.id) === num(ver2?.id), JSON.stringify(statuses));

  let rb2 = { status: 0, data: null };
  if (ver2?.id) rb2 = await azinAsAdmin('POST', `/admin/price-versions/${num(ver2.id)}/rollback`, { body: {} });
  check('rollback -> 200, version archived, published_version=null, active_source=bundled', rb2.status === 200 && rb2.data?.version?.status === 'archived' && rb2.data?.published_version === null && rb2.data?.active_source === 'bundled', `HTTP ${rb2.status}`);
  const catAfterRb = await azin('GET', `/catalog?brand=${encodeURIComponent(TEST_BRAND)}`, { token: tokenA });
  check('after rollback unknown test brand falls back to bundled => 404 (no DB version)', catAfterRb.status === 404 && catAfterRb.data?.code === 'azin_brand_not_found', `HTTP ${catAfterRb.status}`);
  const brandsAfterRb = await azin('GET', '/brands', { token: tokenA });
  check('after rollback test brand disappears from /brands', !(brandsAfterRb.data?.items || []).some((b) => b.slug === TEST_BRAND));
  const rb2again = await azinAsAdmin('POST', `/admin/price-versions/${num(ver2?.id)}/rollback`, { body: {} });
  check('rollback non-published version -> 409 azin_price_version_not_published', rb2again.status === 409 && rb2again.data?.code === 'azin_price_version_not_published', `HTTP ${rb2again.status} ${rb2again.data?.code}`);

  const del2 = await azinAsAdmin('DELETE', `/admin/price-versions/${num(ver2?.id)}`);
  const del1 = await azinAsAdmin('DELETE', `/admin/price-versions/${num(ver1?.id)}`);
  check('DELETE archived versions -> 200', del2.status === 200 && del1.status === 200, `v2=${del2.status} v1=${del1.status}`);
  state.versionIds.delete(num(ver2?.id));
  state.versionIds.delete(num(ver1?.id));
  const listEmpty = await azinAsAdmin('GET', `/admin/price-versions?brand=${encodeURIComponent(TEST_BRAND)}`);
  check('cleanup: no test price versions remain', listEmpty.status === 200 && listEmpty.data?.items?.length === 0 && listEmpty.data?.active === null, `items=${listEmpty.data?.items?.length}`);

  /* ---------------------- invoices / orders / verify ---------------------- */
  section('issued invoices: immutability, revisions, idempotency');
  const canCleanIssued = state.dbWrite || ALLOW_LEFTOVERS;
  if (!canCleanIssued) {
    issuedGroupBlocked = true;
    state.issuedGroupSkipped = true;
    const reason = 'WPCC db/query is read-only; issued invoices/orders cannot be deleted via API. Re-run with AZIN_V2_ALLOW_ISSUED_LEFTOVERS=1 (accept leftovers) or provide a DB cleanup channel.';
    skip('immutability / revise / history / idempotency-on-issued (needs cleanable issued invoice)', reason);
    skip('orders create/transitions/history', reason);
    skip('public verify token auth + minimal fields', reason);
    skip('IDOR on issued invoices/orders', reason);
    return;
  }
  state.issuedGroupRan = true;

  // Snapshot base: the client (this script) uses the catalog it reads right now.
  // Issued invoices must freeze exactly this list into meta; PDFs never re-read it.
  const liveCatRes = await azin('GET', '/catalog?brand=iran-ettehad', { token: tokenA });
  const liveCat = isObj(liveCatRes.data) ? liveCatRes.data : {};
  invoiceCtx.priceListVersion = String(liveCat.version || '');
  check('catalog iran-ettehad available for snapshot test (version + active_source)', liveCatRes.status === 200 && typeof liveCat.version === 'string' && liveCat.version !== '' && ['db', 'bundled'].includes(liveCat.active_source), `HTTP ${liveCatRes.status} source=${liveCat.active_source} version=${liveCat.version}`);
  const liveDate = liveCat.source_date || liveCat.source_date_gregorian || liveCat.effective_from || '';
  const snapshotMatches = (meta) => {
    const m = isObj(meta) ? meta : {};
    return m.active_source === liveCat.active_source &&
      m.price_list_version === liveCat.version &&
      (liveDate ? m.price_list_date === liveDate : Boolean(m.price_list_date)) &&
      typeof m.seller_name === 'string' && m.seller_name.length > 0 &&
      (!liveCat.list_no || m.price_list_no === liveCat.list_no) &&
      (!liveCat.price_valid_until || m.price_valid_until === liveCat.price_valid_until) &&
      (liveCat.active_source !== 'db' || num(m.price_version_id) === num(liveCat.price_version_id));
  };

  // Draft: idempotency replay/conflict, verify fields never computed/stored, ordering refused.
  const draftBody = invoiceBody({ status: 'draft' });
  const draftKey = `v2-${RUN}-draft`;
  const d1 = await azin('POST', '/invoices', { token: tokenA, headers: { 'Idempotency-Key': draftKey }, body: draftBody });
  if (d1.data?.id) { draftA = d1.data; state.invoices.push({ id: num(d1.data.id), token: tokenA, status: 'draft' }); }
  check('POST /invoices draft with Idempotency-Key -> 201 (no verify fields, no snapshot yet)', d1.status === 201 && d1.data?.status === 'draft' && !d1.data?.meta?.verify_token && !('verify_url' in (d1.data?.meta || {})) && !('active_source' in (d1.data?.meta || {})) && !('price_list_no' in (d1.data?.meta || {})) && d1.data?.price_list_version === invoiceCtx.priceListVersion && num(d1.data?.user_id) === userA.uid, `HTTP ${d1.status} id=${d1.data?.id} meta=${JSON.stringify(d1.data?.meta)}`);
  const d1replay = await azin('POST', '/invoices', { token: tokenA, headers: { 'Idempotency-Key': draftKey }, body: draftBody });
  check('Idempotency-Key replay -> same invoice, 201 + Idempotency-Replayed header', d1replay.status === 201 && num(d1replay.data?.id) === num(d1.data?.id) && d1replay.headers.get('idempotency-replayed') === 'true', `HTTP ${d1replay.status} id=${d1replay.data?.id} replay=${d1replay.headers.get('idempotency-replayed')}`);
  const d1conflict = await azin('POST', '/invoices', { token: tokenA, headers: { 'Idempotency-Key': draftKey }, body: invoiceBody({ status: 'draft', quantity: 2 }) });
  check('Idempotency-Key with different body -> 409 azin_idempotency_conflict', d1conflict.status === 409 && d1conflict.data?.code === 'azin_idempotency_conflict', `HTTP ${d1conflict.status} ${d1conflict.data?.code}`);

  const dMeta = await azin('PATCH', `/invoices/${num(draftA?.id)}`, { token: tokenA, body: { meta: { proof: 'v2', verify_token: 'forged-token', verify_url: 'https://evil.example/x' } } });
  const dGet = await azin('GET', `/invoices/${num(draftA?.id)}`, { token: tokenA });
  const dMetaRow = (await dbQuery(`SELECT meta_json FROM ${PREFIX}azin_invoices WHERE id = ${num(draftA?.id)}`))[0];
  let dStored = {};
  try { dStored = JSON.parse(String(dMetaRow?.meta_json || '{}')); } catch { /* ignore */ }
  check('draft PATCH meta: client-supplied verify_* stripped from response + DB', dMeta.status === 200 && dGet.status === 200 && dGet.data?.meta?.proof === 'v2' && !('verify_token' in (dGet.data?.meta || {})) && !('verify_url' in (dGet.data?.meta || {})) && !('verify_token' in dStored) && !('verify_url' in dStored), `stored keys=${Object.keys(dStored || {}).join(',')}`);
  const orderDraft = await azin('POST', `/invoices/${num(draftA?.id)}/order`, { token: tokenA, body: {} });
  check('POST order on draft invoice -> 409 azin_order_invoice_not_issued', orderDraft.status === 409 && orderDraft.data?.code === 'azin_order_invoice_not_issued', `HTTP ${orderDraft.status} ${orderDraft.data?.code}`);

  // Issued invoice A (used for order before revising).
  const issuedKey = `v2-${RUN}-issued-A`;
  const ia = await azin('POST', '/invoices', { token: tokenA, headers: { 'Idempotency-Key': issuedKey }, body: invoiceBody({ status: 'issued', notes: 'V2 TEST ISSUED A' }) });
  if (ia.data?.id) { issuedA = ia.data; state.invoices.push({ id: num(ia.data.id), token: tokenA, status: 'issued' }); }
  verifyTokenA1 = String(issuedA?.meta?.verify_token || '');
  check('issued invoice read includes computed meta.verify_token + meta.verify_url', ia.status === 201 && /^[a-f0-9]{64}$/.test(verifyTokenA1) && String(issuedA?.meta?.verify_url || '').includes(`/verify/invoice/${num(issuedA?.id)}`) && String(issuedA?.meta?.verify_url || '').includes(`token=${verifyTokenA1}`), `HTTP ${ia.status}`);
  check('issued invoice has server-owned number, user_id, total, locked_at', /^AZ-\d{8}-\d{4,}$/.test(String(issuedA?.number || '')) && num(issuedA?.user_id) === userA.uid && num(issuedA?.total) === 100000 && isoRe.test(String(issuedA?.locked_at || '')) && issuedA?.is_current === true && num(issuedA?.revision) === 1, `number=${issuedA?.number}`);
  const iaMetaRow = (await dbQuery(`SELECT meta_json FROM ${PREFIX}azin_invoices WHERE id = ${num(issuedA?.id)}`))[0];
  check('verify_token / verify_url are NOT stored in meta_json', !String(iaMetaRow?.meta_json || '').includes('verify_token') && !String(iaMetaRow?.meta_json || '').includes('verify_url'), `meta_json=${String(iaMetaRow?.meta_json || '').slice(0, 60)}`);
  const patchIssued = await azin('PATCH', `/invoices/${num(issuedA?.id)}`, { token: tokenA, body: { notes: 'hacked' } });
  const putIssued = await azin('PUT', `/invoices/${num(issuedA?.id)}`, { token: tokenA, body: invoiceBody({ status: 'issued', quantity: 9 }) });
  const delIssued = await azin('DELETE', `/invoices/${num(issuedA?.id)}`, { token: tokenA });
  check('issued invoice PATCH/PUT/DELETE -> 409 azin_invoice_locked', patchIssued.status === 409 && putIssued.status === 409 && delIssued.status === 409 && [patchIssued, putIssued, delIssued].every((r) => r.data?.code === 'azin_invoice_locked'), `PATCH=${patchIssued.status}, PUT=${putIssued.status}, DELETE=${delIssued.status}`);

  // Order on the current issued revision (must happen before revise).
  const oa1 = await azin('POST', `/invoices/${num(issuedA?.id)}/order`, { token: tokenA, body: { note: 'سفارش تست' } });
  if (oa1.data?.order?.id) { orderA1 = oa1.data.order; state.orders.add(num(orderA1.id)); }
  check('POST /invoices/{id}/order -> 201 {created:true, order pending}', oa1.status === 201 && oa1.data?.created === true && oa1.data?.order?.status === 'pending' && num(oa1.data?.order?.invoice_id) === num(issuedA?.id) && /^ORD-\d{8}-\d{4,}$/.test(String(oa1.data?.order?.order_no || '')) && oa1.data?.order?.history?.length === 1 && oa1.data.order.history[0].from === '' && oa1.data.order.history[0].to === 'pending' && oa1.data.order.history[0].actor_type === 'user' && num(oa1.data.order.history[0].actor_id) === userA.uid, `HTTP ${oa1.status} order=${oa1.data?.order?.id}`);
  const oa1again = await azin('POST', `/invoices/${num(issuedA?.id)}/order`, { token: tokenA, body: {} });
  check('repeat order POST -> 200 {created:false}, same order, history unchanged', oa1again.status === 200 && oa1again.data?.created === false && num(oa1again.data?.order?.id) === num(orderA1?.id) && oa1again.data?.order?.history?.length === 1, `HTTP ${oa1again.status}`);

  // Revise → new immutable revision; old one stays readable with is_current=false.
  const rev = await azin('POST', `/invoices/${num(issuedA?.id)}/revise`, { token: tokenA, body: { notes: 'V2 TEST REVISED', items: [{ description: 'AZIN V2 TEST ITEM', size: '2/5', spec: 'SCH40', quantity: 2, unit: 'عدد', unit_price: 100000 }] } });
  if (rev.data?.id) { issuedA2 = rev.data; state.invoices.push({ id: num(rev.data.id), token: tokenA, status: 'issued' }); }
  verifyTokenA2 = String(issuedA2?.meta?.verify_token || '');
  check('POST /invoices/{id}/revise -> 201 revision 2, server number -R2, new totals', rev.status === 201 && num(issuedA2?.revision) === 2 && num(issuedA2?.supersedes_id) === num(issuedA?.id) && String(issuedA2?.number || '').endsWith('-R2') && num(issuedA2?.total) === 200000 && issuedA2?.is_current === true && /^[a-f0-9]{64}$/.test(verifyTokenA2) && verifyTokenA2 !== verifyTokenA1, `HTTP ${rev.status} rev=${issuedA2?.revision} number=${issuedA2?.number}`);
  const oldGet = await azin('GET', `/invoices/${num(issuedA?.id)}`, { token: tokenA });
  check('old revision remains readable, is_current=false, no verify fields on its read', oldGet.status === 200 && oldGet.data?.is_current === false && oldGet.data?.notes === 'V2 TEST ISSUED A' && !oldGet.data?.meta?.verify_token, `HTTP ${oldGet.status}`);
  const hist = await azin('GET', `/invoices/${num(issuedA?.id)}/history`, { token: tokenA });
  check('GET history -> 2 revisions oldest first, current=revision 2', hist.status === 200 && hist.data?.items?.length === 2 && num(hist.data?.current_id) === num(issuedA2?.id) && hist.data.items[0].revision === 1 && hist.data.items[1].revision === 2, `items=${hist.data?.items?.length}`);
  const revOld = await azin('POST', `/invoices/${num(issuedA?.id)}/revise`, { token: tokenA, body: { notes: 'should fail' } });
  check('revise superseded revision -> 409 azin_invoice_superseded', revOld.status === 409 && revOld.data?.code === 'azin_invoice_superseded', `HTTP ${revOld.status} ${revOld.data?.code}`);
  const oaOld = await azin('POST', `/invoices/${num(issuedA?.id)}/order`, { token: tokenA, body: {} });
  check('repeat order on already-ordered old revision still returns existing order (created:false)', oaOld.status === 200 && oaOld.data?.created === false && num(oaOld.data?.order?.id) === num(orderA1?.id), `HTTP ${oaOld.status}`);
  const oa2 = await azin('POST', `/invoices/${num(issuedA2?.id)}/order`, { token: tokenA, body: {} });
  if (oa2.data?.order?.id) { orderA2 = oa2.data.order; state.orders.add(num(orderA2.id)); }
  check('order on new current revision -> 201 created:true, distinct order', oa2.status === 201 && oa2.data?.created === true && num(oa2.data?.order?.id) !== num(orderA1?.id) && num(oa2.data?.order?.invoice_id) === num(issuedA2?.id), `HTTP ${oa2.status} order=${oa2.data?.order?.id}`);
  const oa2again = await azin('POST', `/invoices/${num(issuedA2?.id)}/order`, { token: tokenA, body: {} });
  check('repeat order on new revision -> 200 created:false', oa2again.status === 200 && oa2again.data?.created === false && num(oa2again.data?.order?.id) === num(orderA2?.id), `HTTP ${oa2again.status}`);

  section('orders: list/read, transitions, history, admin-only');
  const ownOrders = await azin('GET', '/orders?per_page=100', { token: tokenA });
  const ownIds = (ownOrders.data?.items || []).map((o) => num(o.id));
  check('GET /orders (owner) lists own orders, newest first', ownOrders.status === 200 && ownIds.includes(num(orderA1?.id)) && ownIds.includes(num(orderA2?.id)) && num(ownOrders.data?.total) >= 2, `HTTP ${ownOrders.status} total=${ownOrders.data?.total}`);
  const orderRead = await azin('GET', `/orders/${num(orderA1?.id)}`, { token: tokenA });
  check('GET /orders/{id} (owner) -> 200 with history', orderRead.status === 200 && orderRead.data?.status === 'pending' && Array.isArray(orderRead.data?.history) && orderRead.data.history.length === 1, `HTTP ${orderRead.status}`);
  const sameStatus = await azin('POST', `/admin/orders/${num(orderA1?.id)}/status`, { token: tokenA, body: { status: 'confirmed' } });
  check('customer POST /admin/orders/{id}/status -> 403', sameStatus.status === 403 && sameStatus.data?.code === 'azin_forbidden', `HTTP ${sameStatus.status}`);
  const badTransition = await azinAsAdmin('POST', `/admin/orders/${num(orderA1?.id)}/status`, { body: { status: 'shipped' } });
  check('pending -> shipped invalid -> 409 azin_order_invalid_transition (+allowed)', badTransition.status === 409 && badTransition.data?.code === 'azin_order_invalid_transition' && Array.isArray(badTransition.data?.data?.allowed) && badTransition.data.data.allowed.includes('confirmed'), `HTTP ${badTransition.status}`);
  const badStatus = await azinAsAdmin('POST', `/admin/orders/${num(orderA1?.id)}/status`, { body: { status: 'bogus' } });
  check('unknown order status -> 400 azin_invalid_input', badStatus.status === 400 && badStatus.data?.code === 'azin_invalid_input', `HTTP ${badStatus.status}`);
  const c1 = await azinAsAdmin('POST', `/admin/orders/${num(orderA1?.id)}/status`, { body: { status: 'confirmed', note: 'تأیید تست' } });
  check('pending -> confirmed: 200, history row from/to/actor/note appended', c1.status === 200 && c1.data?.status === 'confirmed' && c1.data?.history?.length === 2 && c1.data.history[1].from === 'pending' && c1.data.history[1].to === 'confirmed' && c1.data.history[1].actor_type === 'admin' && num(c1.data.history[1].actor_id) > 0 && c1.data.history[1].note === 'تأیید تست', `HTTP ${c1.status} history=${c1.data?.history?.length}`);
  const c2 = await azinAsAdmin('POST', `/admin/orders/${num(orderA1?.id)}/status`, { body: { status: 'processing' } });
  const c3 = await azinAsAdmin('POST', `/admin/orders/${num(orderA1?.id)}/status`, { body: { status: 'cancelled', note: 'لغو تست' } });
  check('confirmed -> processing -> cancelled allowed, history grows to 4', c2.status === 200 && c3.status === 200 && c3.data?.status === 'cancelled' && c3.data?.history?.length === 4 && c3.data.history[3].from === 'processing' && c3.data.history[3].to === 'cancelled', `c2=${c2.status} c3=${c3.status} hist=${c3.data?.history?.length}`);
  const afterCancel = await azinAsAdmin('POST', `/admin/orders/${num(orderA1?.id)}/status`, { body: { status: 'confirmed' } });
  check('cancelled -> confirmed invalid -> 409', afterCancel.status === 409 && afterCancel.data?.code === 'azin_order_invalid_transition', `HTTP ${afterCancel.status}`);
  const orderA2Read = await azin('GET', `/orders/${num(orderA2?.id)}`, { token: tokenA });
  check('second order remains pending (independent history)', orderA2Read.status === 200 && orderA2Read.data?.status === 'pending' && orderA2Read.data?.history?.length === 1, `HTTP ${orderA2Read.status}`);

  section('public verify: token auth, minimal fields, old revision');
  const vOk = await azin('GET', `/verify/invoice/${num(issuedA?.id)}?token=${verifyTokenA1}`);
  const verifyKeys = Object.keys(vOk.data || {});
  check('GET /verify/invoice/{id}?token= (old revision) -> 200 with is_current=false', vOk.status === 200 && vOk.data?.number === issuedA?.number && num(vOk.data?.revision) === 1 && vOk.data?.is_current === false && num(vOk.data?.total) === 100000 && vOk.data?.currency === 'IRT' && vOk.data?.status === 'issued' && vOk.data?.order_status === 'cancelled' && isoRe.test(String(vOk.data?.issued_at || '')), `HTTP ${vOk.status} keys=${verifyKeys.join(',')}`);
  check('verify response is minimal: no customer/phone/address/items/notes/user_id', !verifyKeys.includes('customer') && !verifyKeys.includes('items') && !verifyKeys.includes('customer_phone') && !verifyKeys.includes('customer_address') && !verifyKeys.includes('notes') && !verifyKeys.includes('user_id') && !vOk.text.includes('AZIN V2 TEST') && !vOk.text.includes('TEST ADDRESS') && !vOk.text.includes('TEST ITEM'), `keys=${verifyKeys.join(',')}`);
  const vNew = await azin('GET', `/verify/invoice/${num(issuedA2?.id)}?token=${verifyTokenA2}`);
  check('current revision verify -> is_current=true, order_status=pending, new total/number', vNew.status === 200 && vNew.data?.is_current === true && num(vNew.data?.revision) === 2 && num(vNew.data?.total) === 200000 && vNew.data?.number === issuedA2?.number && vNew.data?.order_status === 'pending', `HTTP ${vNew.status} order=${vNew.data?.order_status}`);
  const flipped = verifyTokenA1.slice(0, -1) + (verifyTokenA1.endsWith('0') ? '1' : '0');
  const vBad = await azin('GET', `/verify/invoice/${num(issuedA?.id)}?token=${flipped}`);
  check('bad token -> 404 azin_verify_not_found', vBad.status === 404 && vBad.data?.code === 'azin_verify_not_found', `HTTP ${vBad.status}`);
  const vMissing = await azin('GET', `/verify/invoice/${num(issuedA?.id)}`);
  check('missing token -> 404 azin_verify_not_found', vMissing.status === 404 && vMissing.data?.code === 'azin_verify_not_found', `HTTP ${vMissing.status}`);
  const vDraft = await azin('GET', `/verify/invoice/${num(draftA?.id)}?token=${verifyTokenA1}`);
  check('draft invoice + arbitrary token -> 404 (same code, no existence leak)', vDraft.status === 404 && vDraft.data?.code === 'azin_verify_not_found', `HTTP ${vDraft.status}`);
  const vWrongId = await azin('GET', `/verify/invoice/${num(issuedA2?.id)}?token=${verifyTokenA1}`);
  check('token for invoice A1 on invoice A2 -> 404', vWrongId.status === 404 && vWrongId.data?.code === 'azin_verify_not_found', `HTTP ${vWrongId.status}`);

  section('user B invoice + IDOR (user B cannot read/revise/order A; and vice versa)');
  const ib = await azin('POST', '/invoices', { token: tokenB, headers: { 'Idempotency-Key': `v2-${RUN}-issued-B` }, body: invoiceBody({ status: 'issued', notes: 'V2 TEST ISSUED B' }) });
  if (ib.data?.id) { issuedB = ib.data; state.invoices.push({ id: num(ib.data.id), token: tokenB, status: 'issued' }); }
  check('user B issued invoice -> 201', ib.status === 201 && num(issuedB?.user_id) === userB.uid, `HTTP ${ib.status}`);
  const bOrder = await azin('POST', `/invoices/${num(issuedB?.id)}/order`, { token: tokenB, body: {} });
  if (bOrder.data?.order?.id) { orderB = bOrder.data.order; state.orders.add(num(orderB.id)); }
  check('user B order -> 201', bOrder.status === 201 && bOrder.data?.created === true, `HTTP ${bOrder.status}`);
  const aReadsB = await azin('GET', `/invoices/${num(issuedB?.id)}`, { token: tokenA });
  const aPatchB = await azin('PATCH', `/invoices/${num(issuedB?.id)}`, { token: tokenA, body: { notes: 'idor' } });
  const aRevisesB = await azin('POST', `/invoices/${num(issuedB?.id)}/revise`, { token: tokenA, body: { notes: 'idor' } });
  const aOrdersB = await azin('POST', `/invoices/${num(issuedB?.id)}/order`, { token: tokenA, body: {} });
  check('user A GET/PATCH/revise/order user B invoice -> 404 (no existence leak)', [aReadsB, aPatchB, aRevisesB, aOrdersB].every((r) => r.status === 404 && r.data?.code === 'azin_invoice_not_found'), `GET=${aReadsB.status}, PATCH=${aPatchB.status}, revise=${aRevisesB.status}, order=${aOrdersB.status}`);
  const bReadsA = await azin('GET', `/invoices/${num(issuedA2?.id)}`, { token: tokenB });
  check('user B GET user A invoice -> 404', bReadsA.status === 404, `HTTP ${bReadsA.status}`);
  const aOrderBRead = await azin('GET', `/orders/${num(orderB?.id)}`, { token: tokenA });
  check('user A GET user B order -> 404 azin_order_not_found', aOrderBRead.status === 404 && aOrderBRead.data?.code === 'azin_order_not_found', `HTTP ${aOrderBRead.status} ${aOrderBRead.data?.code}`);
  const aOrdersList = await azin('GET', '/orders?per_page=100', { token: tokenA });
  const aOrderIds = (aOrdersList.data?.items || []).map((o) => num(o.id));
  const bOrdersList = await azin('GET', '/orders?per_page=100', { token: tokenB });
  const bOrderIds = (bOrdersList.data?.items || []).map((o) => num(o.id));
  check('GET /orders is scoped: A never sees B order and B never sees A orders', !aOrderIds.includes(num(orderB?.id)) && bOrderIds.includes(num(orderB?.id)) && !bOrderIds.includes(num(orderA1?.id)) && !bOrderIds.includes(num(orderA2?.id)), `A=${aOrderIds.join(',')} B=${bOrderIds.join(',')}`);
  const adminStatusB = await azinAsAdmin('POST', `/admin/orders/${num(orderB?.id)}/status`, { body: { status: 'confirmed', note: 'admin ok' } });
  check('WPCC admin can change any order status; history actor admin', adminStatusB.status === 200 && adminStatusB.data?.status === 'confirmed' && adminStatusB.data?.history?.length === 2 && adminStatusB.data.history[1].actor_type === 'admin', `HTTP ${adminStatusB.status}`);
  const adminOrders = await azinAsAdmin('GET', '/orders?per_page=100');
  check('admin GET /orders sees all users (A, B and B order)', adminOrders.status === 200 && (adminOrders.data?.items || []).some((o) => num(o.id) === num(orderA1?.id)) && (adminOrders.data?.items || []).some((o) => num(o.id) === num(orderB?.id)), `HTTP ${adminOrders.status} total=${adminOrders.data?.total}`);
  const adminOrderRead = await azinAsAdmin('GET', `/orders/${num(orderA1?.id)}`);
  check('admin GET /orders/{id} -> 200 with full history', adminOrderRead.status === 200 && adminOrderRead.data?.history?.length === 4, `HTTP ${adminOrderRead.status}`);
}

/* ------------------------------ cleanup -------------------------------- */

async function cleanupPriceVersions() {
  section('cleanup: price versions');
  for (const brand of state.brands) {
    try {
      const list = await azinAsAdmin('GET', `/admin/price-versions?brand=${encodeURIComponent(brand)}`);
      const items = Array.isArray(list.data?.items) ? list.data.items : [];
      for (const v of items) {
        if (!state.versionIds.has(num(v.id))) state.versionIds.add(num(v.id));
        if (v.status === 'published') {
          const rb = await azinAsAdmin('POST', `/admin/price-versions/${num(v.id)}/rollback`, { body: {} });
          console.log(`cleanup rollback version ${num(v.id)} -> HTTP ${rb.status}`);
        }
      }
      for (const v of items) {
        const del = await azinAsAdmin('DELETE', `/admin/price-versions/${num(v.id)}`);
        console.log(`cleanup delete version ${num(v.id)} -> HTTP ${del.status}`);
        if (del.status === 200) state.versionIds.delete(num(v.id));
      }
    } catch (err) {
      console.log(`cleanup price versions error: ${err.message}`);
    }
  }
}

async function cleanup() {
  await cleanupPriceVersions();

  // Invoices/orders: only removable via SQL (issued rows are immutable by API).
  const uids = [...state.userIds];
  const invIds = state.invoices.map((i) => num(i.id));
  if (state.dbWrite) {
    section('cleanup: test invoices/orders via WPCC db writes');
    let orderIds = [...state.orders];
    try {
      if (uids.length) {
        const rows = await dbQuery(`SELECT id FROM ${PREFIX}azin_orders WHERE user_id IN (${SQL_IN(uids)})`);
        for (const row of rows) orderIds.push(num(row.id));
      }
      orderIds = [...new Set(orderIds)];
      const stmts = [];
      if (orderIds.length) {
        stmts.push(`DELETE FROM ${PREFIX}azin_order_status_history WHERE order_id IN (${SQL_IN(orderIds)})`);
        stmts.push(`DELETE FROM ${PREFIX}azin_orders WHERE id IN (${SQL_IN(orderIds)})`);
      }
      if (invIds.length) stmts.push(`DELETE FROM ${PREFIX}azin_invoices WHERE id IN (${SQL_IN(invIds)})`);
      if (uids.length) {
        stmts.push(`DELETE FROM ${PREFIX}azin_invoices WHERE user_id IN (${SQL_IN(uids)})`);
        stmts.push(`DELETE FROM ${PREFIX}azin_orders WHERE user_id IN (${SQL_IN(uids)})`);
        stmts.push(`DELETE FROM ${PREFIX}azin_otp_requests WHERE user_id IN (${SQL_IN(uids)})`);
      }
      for (const sql of stmts) {
        const r = await dbWrite(sql);
        console.log(`cleanup SQL -> ${r.ok ? 'ok' : 'FAILED'} (${sql.slice(0, 90)}…)`);
      }
    } catch (err) {
      console.log(`cleanup SQL error: ${err.message}`);
    }
  } else {
    // No DB writes: remove drafts via owner token (issued group only runs when
    // ALLOW_LEFTOVERS is explicit, in which case leftovers are reported below).
    section('cleanup: drafts via API (WPCC db/query read-only)');
    for (const inv of state.invoices) {
      if (inv.status !== 'draft') continue;
      try {
        const r = await azin('DELETE', `/invoices/${inv.id}`, { token: inv.token });
        console.log(`cleanup draft invoice ${inv.id} -> HTTP ${r.status}`);
      } catch (err) {
        console.log(`cleanup draft invoice ${inv.id} error: ${err.message}`);
      }
    }
  }

  // Users (also removes their OTP rows via delete_user hook).
  section('cleanup: users');
  let ids = [...state.userIds];
  if (state.mobiles.length) {
    try {
      const inList = state.mobiles.map((m) => `'${m.replace(/[^0-9]/g, '')}'`).join(',');
      const rows = await dbQuery(`SELECT ID FROM ${PREFIX}users WHERE user_login IN (${inList})`);
      for (const row of rows) ids.push(num(row.ID));
    } catch { /* ignore */ }
    if (state.dbWrite) {
      try {
        const mp = state.mobiles.map((m) => `'${m.replace(/[^0-9]/g, '')}'`).join(',');
        await dbWrite(`DELETE FROM ${PREFIX}azin_otp_requests WHERE mobile IN (${mp})`);
      } catch { /* ignore */ }
    }
  }
  ids = [...new Set(ids.filter((id) => id > 2))];
  for (const id of ids) {
    try {
      const r = await wpccDeleteUser(id);
      console.log(`cleanup user ${id} -> HTTP ${r.status}`);
    } catch (err) {
      console.log(`cleanup user ${id} error: ${err.message}`);
    }
  }

  section('cleanup verification');
  try {
    const uidList = ids.length ? ids.join(',') : '0';
    const brandList = [...state.brands].map((b) => `'${b.replace(/[^a-z0-9_-]/g, '')}'`).join(',') || "''";
    const rows = await dbQuery(
      `SELECT` +
      ` (SELECT COUNT(*) FROM ${PREFIX}users WHERE ID IN (${uidList})) AS users_left,` +
      ` (SELECT COUNT(*) FROM ${PREFIX}azin_otp_requests WHERE user_id IN (${uidList})) AS otp_left,` +
      ` (SELECT COUNT(*) FROM ${PREFIX}azin_invoices WHERE user_id IN (${uidList})) AS invoices_left,` +
      ` (SELECT COUNT(*) FROM ${PREFIX}azin_orders WHERE user_id IN (${uidList})) AS orders_left,` +
      ` (SELECT COUNT(*) FROM ${PREFIX}azin_price_versions WHERE brand_slug IN (${brandList})) AS pv_left`
    );
    const row = rows[0] || {};
    const clean = num(row.users_left) === 0 && num(row.otp_left) === 0 && num(row.invoices_left) === 0 && num(row.orders_left) === 0 && num(row.pv_left) === 0;
    check('cleanup: no test users/OTP/invoices/orders/price-versions left', clean, `users=${num(row.users_left) || 0}, otp=${num(row.otp_left) || 0}, invoices=${num(row.invoices_left) || 0}, orders=${num(row.orders_left) || 0}, price_versions=${num(row.pv_left) || 0}`);
    if (!clean && state.issuedGroupRan && !state.dbWrite) {
      console.log(`LEFTOVER issued test data (WPCC read-only): user_ids=[${uidList}], invoice_ids=[${invIds.join(',')}]`);
      console.log('Clean these rows manually via DB/SQL or run on a disposable staging DB.');
    }
    if (state.dbWrite) {
      // Also check all invoices/orders ever tracked (covers test users deleted
      // before user_id lookup and any untracked row for the test brand).
      const invLeft = invIds.length ? await dbQuery(`SELECT COUNT(*) AS n FROM ${PREFIX}azin_invoices WHERE id IN (${SQL_IN(invIds)})`) : [{ n: 0 }];
      check('cleanup: tracked test invoice ids removed', num(invLeft[0]?.n) === 0, `remaining=${num(invLeft[0]?.n) || 0}`);
    }
    const pvLeft = await dbQuery(`SELECT COUNT(*) AS n FROM ${PREFIX}azin_price_versions WHERE brand_slug IN (${brandList})`);
    check('cleanup: no test price versions remain (test brands untouched elsewhere)', num(pvLeft[0]?.n) === 0, `remaining=${num(pvLeft[0]?.n) || 0}`);
  } catch (err) {
    check('cleanup verification query executed', false, err.message);
  }
}

/* ------------------------------- runner -------------------------------- */

let fatal = null;
try {
  await run();
} catch (err) {
  fatal = err;
  check('test run completed without unexpected exception', false, err?.message || String(err));
}
try {
  await cleanup();
} catch (err) {
  check('cleanup completed without unexpected exception', false, err?.message || String(err));
}

const passed = results.filter((r) => r.ok).length;
const failed = results.filter((r) => !r.ok && !r.skipped).length;
const skipped = results.filter((r) => r.skipped).length;
console.log(`\n== Summary ==\nPASS: ${passed}  FAIL: ${failed}  SKIP: ${skipped}`);
if (issuedGroupBlocked) {
  console.log('BLOCKED: issued-invoice/order/verify group was skipped because WPCC db/query refused writes; see header for AZIN_V2_ALLOW_ISSUED_LEFTOVERS=1.');
}
if (fatal) console.log(`FATAL: ${fatal.message}`);
process.exitCode = failed > 0 ? 1 : (issuedGroupBlocked ? 2 : 0);
