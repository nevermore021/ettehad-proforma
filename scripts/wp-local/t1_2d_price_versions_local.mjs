#!/usr/bin/env node
/**
 * T1.2d real-execution test: import PL1405-08 into an ISOLATED local WordPress
 * (127.0.0.1:8099, SQLite) through the real REST API, as a real admin app
 * token obtained through the real OTP flow. Never talks to the live site,
 * never reads any secret.
 *
 * Usage: node t1_2d_price_versions_local.mjs
 * Env:   AZIN_BASE_URL (default http://127.0.0.1:8099), AZIN_CSV (default
 *        PL1405-08-import.csv next to this script), PHP (php binary used to
 *        read the OTP code / reset tables through localadmin.php), WPLOCAL dir
 *        (the isolated WordPress root that holds wp-load.php), AZIN_JSON
 *        (extracted catalog JSON used for the per-cell comparison).
 *
 * Prerequisites: see README.md in this directory (schema.php, bootstrap.php,
 * `php -S 127.0.0.1:8099 -t <WPLOCAL>`).
 */
import fs from 'node:fs';
import path from 'node:path';
import crypto from 'node:crypto';
import { execFileSync } from 'node:child_process';
import { fileURLToPath } from 'node:url';

const HERE = path.dirname(fileURLToPath(import.meta.url));
const BASE = (process.env.AZIN_BASE_URL || 'http://127.0.0.1:8099').replace(/\/+$/, '');
if (!/^http:\/\/127\.0\.0\.1:\d+$/.test(BASE)) throw new Error('Refusing to run against a non-local base URL');
const API = `${BASE}/wp-json/azin/v1`;
const PHP = process.env.PHP || 'C:\\dev\\php\\bin\\php.exe';
const WPLOCAL = process.env.WPLOCAL || path.resolve(HERE, '..', '..', '..', '_work', 'wplocal');
const CSV = process.env.AZIN_CSV || path.join(HERE, 'PL1405-08-import.csv');
const JSON_CATALOG = process.env.AZIN_JSON || path.resolve(HERE, '..', '..', 'backend', 'wordpress-plugin', 'data', 'catalog.iran-ettehad.PL1405-08.json');
const ADMIN_MOBILE = '09120000001';
const CSV_SHA = crypto.createHash('sha256').update(fs.readFileSync(CSV)).digest('hex');

const results = [];
function check(name, ok, detail = '') {
  results.push({ name, ok: Boolean(ok), skipped: false, detail: String(detail) });
  console.log(`${ok ? 'PASS' : 'FAIL'} ${name}${detail ? ` — ${detail}` : ''}`);
  return Boolean(ok);
}
function section(t) { console.log(`\n== ${t} ==`); }

async function call(method, p, { token, body, headers: extra } = {}) {
  const headers = { Accept: 'application/json', ...(extra || {}) };
  if (token) headers.Authorization = `Bearer ${token}`;
  let payload;
  if (body !== undefined) { headers['Content-Type'] = 'application/json'; payload = JSON.stringify(body); }
  const res = await fetch(API + p, { method, headers, body: payload, signal: AbortSignal.timeout(120000) });
  const text = await res.text();
  let data; try { data = JSON.parse(text); } catch { data = text; }
  return { status: res.status, data, text };
}
function local(cmd, ...args) {
  return execFileSync(PHP, [path.join(WPLOCAL, 'localadmin.php'), cmd, ...args], { encoding: 'utf8', cwd: WPLOCAL }).trim();
}
function localOut(cmd, ...args) {
  const raw = local(cmd, ...args);
  const i = raw.indexOf('{') >= 0 ? raw.indexOf('{') : raw.indexOf('[');
  return JSON.parse(i >= 0 ? raw.slice(i) : raw);
}

/* ------------------------- admin token via real OTP ------------------------- */
section('Admin token through the real OTP flow');
// Start from a clean local state: empty azin_* tables + cleared azin rate-limit transients.
const resetOut = localOut('reset');
check('local reset: price_versions table empty', resetOut?.wp_azin_price_versions === 0, JSON.stringify(resetOut));
local('mobile', ADMIN_MOBILE, '1');
const rc = await call('POST', '/auth/request-code', { body: { mobile: ADMIN_MOBILE, name: 'Local Admin' } });
check('request-code 200', rc.status === 200, `status=${rc.status} code=${rc.data?.code ?? ''}`);
const otpRow = localOut('otp', ADMIN_MOBILE);
check('OTP row persisted', typeof otpRow?.code === 'string' && otpRow.code.length === 6, `id=${otpRow?.id} status=${otpRow?.status}`);
const vc = await call('POST', '/auth/verify-code', { body: { mobile: ADMIN_MOBILE, code: otpRow?.code ?? '', request_id: rc.data?.request_id } });
const adminToken = vc.data?.token;
check('verify-code 200 + token', vc.status === 200 && typeof adminToken === 'string' && adminToken.length === 64, `status=${vc.status} token_len=${adminToken?.length ?? 0}`);
const me = await call('GET', '/auth/me', { token: adminToken });
check('auth/me is administrator', me.status === 200 && me.data?.user?.id === 1, `status=${me.status} id=${me.data?.user?.id ?? '?'} roles=${JSON.stringify(me.data?.user?.roles ?? me.data?.roles ?? null)}`);

/* ----------------------------- access control ----------------------------- */
section('Access control');
const anon = await call('GET', '/admin/price-versions?brand=iran-ettehad');
check('anonymous GET admin/price-versions → 401/403', anon.status === 401 || anon.status === 403, `status=${anon.status} code=${anon.data?.code ?? ''}`);
const custMobile = '09120000002';
await call('POST', '/auth/request-code', { body: { mobile: custMobile, name: 'Local Customer' } });
const custOtp = localOut('otp', custMobile);
const cvc = await call('POST', '/auth/verify-code', { body: { mobile: custMobile, code: custOtp?.code ?? '', request_id: custOtp?.id } });
const custToken = cvc.data?.token;
check('customer token obtained', cvc.status === 200 && typeof custToken === 'string', `status=${cvc.status}`);
const custList = await call('GET', '/admin/price-versions?brand=iran-ettehad', { token: custToken });
check('customer GET admin/price-versions → 403', custList.status === 403, `status=${custList.status} code=${custList.data?.code ?? ''}`);

/* ---------------------------- OTP rate limit (real) ---------------------------- */
section('OTP rate limit: 3 requests / 10 min per mobile');
// Customer mobile has already used 1 request. Two more are allowed, the 4th must be 429.
const rl2 = await call('POST', '/auth/request-code', { body: { mobile: custMobile, name: 'Local Customer' } });
const rl3 = await call('POST', '/auth/request-code', { body: { mobile: custMobile, name: 'Local Customer' } });
const rl4 = await call('POST', '/auth/request-code', { body: { mobile: custMobile, name: 'Local Customer' } });
check('requests 2 and 3 accepted (200)', rl2.status === 200 && rl3.status === 200, `status2=${rl2.status} status3=${rl3.status}`);
check('4th request within window → 429 azin_rate_limited', rl4.status === 429 && rl4.data?.code === 'azin_rate_limited', `status=${rl4.status} code=${rl4.data?.code ?? ''} data=${JSON.stringify(rl4.data?.data ?? null)}`);
check('Retry-After > 0 supplied', Number(rl4.data?.data?.retry_after) > 0, `retry_after=${rl4.data?.data?.retry_after}`);

/* ------------------------------ list (empty) ------------------------------ */
section('Initial state');
const list0 = await call('GET', '/admin/price-versions?brand=iran-ettehad', { token: adminToken });
check('admin list 200, empty, no active DB version', list0.status === 200 && Array.isArray(list0.data?.items) && list0.data.items.length === 0 && list0.data.active === null, `status=${list0.status} total=${list0.data?.total} active=${JSON.stringify(list0.data?.active)}`);
// /catalog and /brands are app-token routes (require_auth), not public.
const cat0 = await call('GET', '/catalog?brand=iran-ettehad', { token: adminToken });
const cat0Vars = (cat0.data?.categories ?? []).reduce((n, c) => n + (c.variants?.length ?? 0), 0);
check('public /catalog serves bundled catalog (167 variants)', cat0.status === 200 && cat0Vars === 167, `status=${cat0.status} variants=${cat0Vars} version=${cat0.data?.list_no ?? cat0.data?.version ?? ''}`);
// server_time changes every second; compare everything else.
const stripTime = (d) => { const { server_time, ...rest } = d ?? {}; return JSON.stringify(rest); };
const cat0Body = stripTime(cat0.data);

/* -------------------------------- preview --------------------------------- */
section('Preview (dry-run) of PL1405-08');
const pv = await call('POST', '/admin/price-versions/preview', { token: adminToken, body: { brand: 'iran-ettehad', version: 'PL1405-08', source_name: 'iran-ettehad-1405.09.18.csv', text_payload: fs.readFileSync(CSV, 'utf8') } });
check('preview 200', pv.status === 200, `status=${pv.status} code=${pv.data?.code ?? ''} msg=${(pv.data?.message ?? '').slice(0, 120)}`);
check('preview ok=true, zero errors', pv.data?.ok === true && (pv.data?.errors?.length ?? 1) === 0, `errors=${JSON.stringify(pv.data?.errors ?? null).slice(0, 400)}`);
check('preview detected format=csv', pv.data?.detected?.format === 'csv', `detected=${JSON.stringify(pv.data?.detected ?? null).slice(0, 300)}`);
const ps = pv.data?.summary ?? {};
// Long format: one row per (variant, price column) => 402 rows, 167 variants, 11 categories.
check('preview summary: 402 rows / 11 categories / 167 variants / 0 added / 0 removed', ps.rows === 402 && ps.categories === 11 && ps.variants === 167 && ps.added === 0 && ps.removed === 0, `summary=${JSON.stringify(ps)}`);
// preview_response() does not echo the hash (dry-run); it reports byte size + record count, which we verify here.
const csvBytes = fs.statSync(CSV).size;
check('preview parsed the exact CSV (bytes + records)', pv.data?.detected?.bytes === csvBytes && pv.data?.detected?.records === 403, `bytes=${pv.data?.detected?.bytes} expected=${csvBytes} records=${pv.data?.detected?.records}`);

/* --------------------------- invalid input rejected ------------------------ */
section('Invalid input rejected');
const bad = await call('POST', '/admin/price-versions/preview', { token: adminToken, body: { brand: 'iran-ettehad', version: 'PL1405-08-bad', source_name: 'bad.csv', text_payload: 'category_id,variant_id,price\npipe,zz,not-a-number\n' } });
check('preview with non-numeric price → ok=false or 4xx', bad.status >= 400 || bad.data?.ok === false, `status=${bad.status} ok=${bad.data?.ok} errors=${(bad.data?.errors?.length ?? 0)}`);
const pdf = await call('POST', '/admin/price-versions/preview', { token: adminToken, body: { brand: 'iran-ettehad', version: 'PL1405-08-pdf', source_name: 'x.pdf', text_payload: '%PDF-1.7\n%âãÏÓ\n1 0 obj\n' } });
check('preview rejects PDF payload', pdf.status >= 400 || pdf.data?.ok === false, `status=${pdf.status} code=${pdf.data?.code ?? ''} errors=${JSON.stringify(pdf.data?.errors ?? null).slice(0, 200)}`);
const nobrand = await call('POST', '/admin/price-versions/preview', { token: adminToken, body: { version: 'x', text_payload: 'a,b\n1,2\n' } });
check('preview without brand → 400', nobrand.status === 400, `status=${nobrand.status} code=${nobrand.data?.code ?? ''}`);

/* ------------------------------- create draft ----------------------------- */
section('Create draft');
const create = await call('POST', '/admin/price-versions', { token: adminToken, body: { brand: 'iran-ettehad', version: 'PL1405-08', list_no: 'PL1405-08', source_date: '1405/09/18', effective_from: '2026-12-18', source_name: 'iran-ettehad-1405.09.18.csv', text_payload: fs.readFileSync(CSV, 'utf8') } });
const vid = create.data?.version?.id;
check('create draft 201', create.status === 201 && create.data?.ok === true && Number.isInteger(vid), `status=${create.status} code=${create.data?.code ?? ''} version_id=${vid}`);
check('create published=false', create.data?.published === false, `published=${create.data?.published}`);
check('created version stores csv sha256 + list_no PL1405-08', create.data?.version?.source_sha256 === CSV_SHA && create.data?.version?.list_no === 'PL1405-08', `sha=${(create.data?.version?.source_sha256 ?? '').slice(0, 16)}… list_no=${create.data?.version?.list_no}`);
const dup = await call('POST', '/admin/price-versions', { token: adminToken, body: { brand: 'iran-ettehad', version: 'PL1405-08', source_name: 'dup.csv', text_payload: fs.readFileSync(CSV, 'utf8') } });
check('duplicate version → 409 azin_price_version_exists', dup.status === 409 && dup.data?.code === 'azin_price_version_exists', `status=${dup.status} code=${dup.data?.code ?? ''}`);
const catDraft = await call('GET', '/catalog?brand=iran-ettehad', { token: adminToken });
check('draft does NOT change /catalog', stripTime(catDraft.data) === cat0Body, `same=${stripTime(catDraft.data) === cat0Body}`);

/* -------------------------------- publish --------------------------------- */
section('Publish');
const pub = await call('POST', `/admin/price-versions/${vid}/publish`, { token: adminToken });
check('publish 200', pub.status === 200 && pub.data?.ok === true, `status=${pub.status} code=${pub.data?.code ?? ''} archived=${pub.data?.archived_version_id ?? 'null'}`);
const list1 = await call('GET', '/admin/price-versions?brand=iran-ettehad', { token: adminToken });
check('list shows 1 published + active', list1.data?.total === 1 && list1.data?.items?.[0]?.status === 'published' && list1.data?.active?.id === vid, `total=${list1.data?.total} status=${list1.data?.items?.[0]?.status} active_id=${list1.data?.active?.id}`);
const cat1 = await call('GET', '/catalog?brand=iran-ettehad', { token: adminToken });
const cat1Vars = (cat1.data?.categories ?? []).reduce((n, c) => n + (c.variants?.length ?? 0), 0);
check('public /catalog now serves PL1405-08 from DB (167 variants)', cat1.status === 200 && cat1Vars === 167 && (cat1.data?.list_no === 'PL1405-08' || JSON.stringify(cat1.data).includes('PL1405-08')), `variants=${cat1Vars} list_no=${cat1.data?.list_no ?? ''}`);
let sumServed = 0; let servedCells = 0; let servedStars = 0; const servedById = new Map();
for (const c of cat1.data?.categories ?? []) for (const v of c.variants ?? []) { servedById.set(v.id, v); for (const [, amt] of Object.entries(v.prices ?? {})) { if (amt === null) servedStars++; else { servedCells++; sumServed += Number(amt); } } }
check('served catalog: 343 numeric cells, 59 stars, sum 5,484,466,000', servedCells === 343 && servedStars === 59 && sumServed === 5484466000, `cells=${servedCells} stars=${servedStars} sum=${sumServed}`);
const brands = await call('GET', '/brands', { token: adminToken });
check('public /brands reports PL1405-08', brands.status === 200 && JSON.stringify(brands.data).includes('PL1405-08'), `status=${brands.status} has_PL1405-08=${JSON.stringify(brands.data).includes('PL1405-08')}`);

/* ------------------------ price spot checks vs JSON ----------------------- */
section('Served prices equal the extracted JSON (every cell)');
const jsonCatalog = JSON.parse(fs.readFileSync(JSON_CATALOG, 'utf8'));
let mismatches = 0; let compared = 0;
for (const c of jsonCatalog.categories) for (const v of c.variants) {
  const s = servedById.get(v.id);
  if (!s) { mismatches++; continue; }
  for (const [k, amt] of Object.entries(v.prices ?? {})) {
    const sv = s.prices?.[k];
    compared++;
    const same = amt === null ? sv === null || sv === undefined || sv === '*' : Number(sv) === Number(amt);
    if (!same) mismatches++;
  }
}
check('every served price == JSON price (167 variants)', compared === 402 && mismatches === 0, `compared=${compared} mismatches=${mismatches}`);

/* --------------------------------- delete --------------------------------- */
section('Delete rules');
const delPub = await call('DELETE', `/admin/price-versions/${vid}`, { token: adminToken });
check('delete published → 409 azin_price_version_active', delPub.status === 409 && delPub.data?.code === 'azin_price_version_active', `status=${delPub.status} code=${delPub.data?.code ?? ''}`);

/* -------------------------------- rollback -------------------------------- */
section('Rollback');
const rb = await call('POST', `/admin/price-versions/${vid}/rollback`, { token: adminToken });
check('rollback 200', rb.status === 200 && rb.data?.ok === true, `status=${rb.status} code=${rb.data?.code ?? ''} payload_keys=${Object.keys(rb.data ?? {}).join(',')}`);
const cat2 = await call('GET', '/catalog?brand=iran-ettehad', { token: adminToken });
check('after rollback /catalog serves bundled PL1405-02 again', stripTime(cat2.data) === cat0Body, `same_as_initial=${stripTime(cat2.data) === cat0Body}`);
const list2 = await call('GET', '/admin/price-versions?brand=iran-ettehad', { token: adminToken });
check('after rollback: no active DB version, 1 archived', list2.data?.active === null && list2.data?.items?.[0]?.status === 'archived', `active=${JSON.stringify(list2.data?.active)} status=${list2.data?.items?.[0]?.status}`);
const delArch = await call('DELETE', `/admin/price-versions/${vid}`, { token: adminToken });
check('delete archived → 200', delArch.status === 200 && delArch.data?.success === true, `status=${delArch.status}`);
const list3 = await call('GET', '/admin/price-versions?brand=iran-ettehad', { token: adminToken });
check('list empty after delete', list3.data?.total === 0, `total=${list3.data?.total}`);

/* -------------------------------- summary --------------------------------- */
const passed = results.filter((r) => r.ok).length;
const failed = results.filter((r) => !r.ok && !r.skipped);
console.log(`\n${passed}/${results.length} checks passed, ${failed.length} failed`);
const outPath = process.env.AZIN_RESULTS || path.resolve(HERE, '..', '..', '..', '_work', 'v2-audit', 't1_2d', 't1_2d_results.json');
// Results are evidence and live OUTSIDE the repo unless AZIN_RESULTS is set.
fs.writeFileSync(outPath, JSON.stringify({ base: BASE, csv: CSV, csv_sha256: CSV_SHA, ran_at: new Date().toISOString(), results }, null, 2));
console.log(`results → ${outPath}`);
process.exit(failed.length ? 1 : 0);
