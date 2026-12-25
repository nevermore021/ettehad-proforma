#!/usr/bin/env node
/**
 * T1.4a layer 3 — cross-engine parity through the REAL REST API on an
 * ISOLATED local WordPress (127.0.0.1:8099, SQLite) with a real app token from
 * the real OTP flow. Never talks to the live site, never reads any secret.
 *
 * Replays a deterministic subset of the committed oracle fixture
 * (app/test/fixtures/t1_4a_cross_totals.json, independent Python oracle) as
 * real POST /invoices calls and compares the server-computed totals with the
 * oracle. Only inputs the server accepts by contract are sent (quantity > 0,
 * tax 0..100, non-negative prices); the server's own rejections are asserted
 * separately for the inputs the contract forbids.
 *
 * Usage: node t1_4a_cross_totals_rest_local.mjs
 * Env:   AZIN_BASE_URL (default http://127.0.0.1:8099), PHP, WPLOCAL, AZIN_FIXTURE.
 */
import fs from 'node:fs';
import path from 'node:path';
import { execFileSync } from 'node:child_process';
import { fileURLToPath } from 'node:url';

const HERE = path.dirname(fileURLToPath(import.meta.url));
const BASE = (process.env.AZIN_BASE_URL || 'http://127.0.0.1:8099').replace(/\/+$/, '');
if (!/^http:\/\/127\.0\.0\.1:\d+$/.test(BASE)) throw new Error('Refusing to run against a non-local base URL');
const API = `${BASE}/wp-json/azin/v1`;
const PHP = process.env.PHP || 'C:\\dev\\php\\bin\\php.exe';
const WPLOCAL = process.env.WPLOCAL || path.resolve(HERE, '..', '..', '..', '_work', 'wplocal');
const ADMIN_MOBILE = '09120000001';
const FIXTURE = process.env.AZIN_FIXTURE || path.resolve(HERE, '..', '..', 'app', 'test', 'fixtures', 't1_4a_cross_totals.json');

const results = [];
function check(name, ok, detail = '') {
  results.push({ name, ok: Boolean(ok), detail: String(detail) });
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
  return { status: res.status, data, headers: res.headers, text };
}
function local(cmd, ...args) {
  return execFileSync(PHP, [path.join(WPLOCAL, 'localadmin.php'), cmd, ...args], { encoding: 'utf8', cwd: WPLOCAL }).trim();
}
function localOut(cmd, ...args) {
  const text = local(cmd, ...args);
  const i = Math.min(...['{', '['].map((ch) => { const p = text.indexOf(ch); return p < 0 ? Infinity : p; }));
  return JSON.parse(Number.isFinite(i) ? text.slice(i) : text);
}

/* ------------------------- admin token via real OTP ------------------------- */
section('Admin token through the real OTP flow');
const resetOut = localOut('reset');
check('local reset: every azin_* table emptied', Object.values(resetOut ?? {}).every((n) => Number.isInteger(n)), JSON.stringify(resetOut));
local('mobile', ADMIN_MOBILE, '1');
const rc = await call('POST', '/auth/request-code', { body: { mobile: ADMIN_MOBILE, name: 'Local Admin' } });
const otpRow = localOut('otp', ADMIN_MOBILE);
const vc = await call('POST', '/auth/verify-code', { body: { mobile: ADMIN_MOBILE, code: otpRow?.code ?? '', request_id: rc.data?.request_id } });
const adminToken = vc.data?.token;
check('admin token obtained (verify-code 200)', vc.status === 200 && typeof adminToken === 'string', `status=${vc.status}`);

/* ------------------------------ fixture ------------------------------------ */
const fixture = JSON.parse(fs.readFileSync(FIXTURE, 'utf8'));
const allCases = fixture.cases;
const byContract = (c) => {
  const { items, tax, shipping, discount, dtype } = c.in;
  for (const it of items) {
    if (!(it.q > 0) || it.q > 1000000 || it.p < 0) return false;
    if (it.q * it.p > 9000000000000000) return false;
  }
  if (!(tax >= 0 && tax <= 100)) return false;
  if (shipping < 0) return false;
  if (dtype === 'amount' && discount < 0) return false;
  return true;
};
const accepted = allCases.map((c, i) => ({ c, i })).filter(({ c }) => byContract(c));
// Deterministic subset: 50 evenly spaced random cases + every edge case that
// the contract accepts (edge = index < edge_cases).
const edgeCount = fixture._meta.edge_cases;
const edgeAcc = accepted.filter(({ i }) => i < edgeCount);
const rndAcc = accepted.filter(({ i }) => i >= edgeCount);
const stride = Math.max(1, Math.floor(rndAcc.length / 50));
const rndSub = rndAcc.filter((_, k) => k % stride === 0).slice(0, 50);
const subset = [...edgeAcc, ...rndSub];
const rejected = allCases.map((c, i) => ({ c, i })).filter(({ c }) => !byContract(c));

section(`Replay ${subset.length} oracle cases through POST /invoices (real REST)`);
check(`fixture loaded: ${allCases.length} cases, ${accepted.length} accepted by contract, ${rejected.length} rejected by contract`, allCases.length === 1065, `edge=${edgeCount}`);

let mismatch = 0; let created = 0; const samples = [];
for (const { c, i } of subset) {
  const { items, tax, shipping, discount, dtype } = c.in;
  const body = {
    status: 'issued',
    brand_id: 't14a',
    brand_name: 'T1.4a',
    customer: { name: 'T1.4a مشتری', phone: '09120000004', address: 'آزمایشگاه' },
    items: items.map((it) => ({ description: `case ${i}`, quantity: it.q, unit_price: it.p })),
    discount,
    discount_type: dtype,
    tax_percent: tax,
    shipping,
    notes: 'T1.4a cross-engine',
    source: 'manual',
    meta: {},
  };
  const r = await call('POST', '/invoices', { token: adminToken, body, headers: { 'Idempotency-Key': `t14a-${i}-${Date.now()}` } });
  if (r.status !== 201) {
    mismatch++; samples.push(`#${i} status=${r.status} code=${r.data?.code ?? ''}`); continue;
  }
  created++;
  const got = {
    subtotal: r.data.subtotal, discount_amount: r.data.discount_amount, shipping: r.data.shipping,
    tax_amount: r.data.tax_amount, total: r.data.total,
  };
  const exp = c.expect;
  const diffs = Object.keys(got).filter((k) => got[k] !== exp[k]).map((k) => `${k}: exp ${exp[k]} got ${got[k]}`);
  // taxable is derived by the server as subtotal - discount + shipping; verify it too.
  const taxableGot = got.subtotal - got.discount_amount + got.shipping;
  if (taxableGot !== exp.taxable) diffs.push(`taxable: exp ${exp.taxable} got ${taxableGot}`);
  if (diffs.length) { mismatch++; samples.push(`#${i} ${diffs.join('; ')}`); }
}
check(`all ${subset.length} REST creates returned 201`, created === subset.length, `created=${created}`);
check('server totals == independent oracle on every REST case (0 divergence)', mismatch === 0, samples.slice(0, 8).join(' | '));
check(`rows stored == cases sent`, localOut('invoices').length === subset.length, `rows=${localOut('invoices').length}`);

section('Inputs the contract forbids are rejected with 400 (not silently computed)');
const baseItems = [{ description: 'x', quantity: 1, unit_price: 1000 }];
const mkBody = (over) => ({ status: 'draft', brand_id: 't14a', customer: { name: 'T1.4a', phone: '09120000004', address: 'a' }, items: baseItems, discount: 0, discount_type: 'amount', tax_percent: 0, shipping: 0, source: 'manual', meta: {}, ...over });
const r0 = await call('POST', '/invoices', { token: adminToken, body: mkBody({ items: [{ description: 'x', quantity: 0, unit_price: 1000 }] }) });
check('quantity 0 -> 400 (app cannot produce this; server refuses)', r0.status === 400, `status=${r0.status} code=${r0.data?.code ?? ''}`);
const rNeg = await call('POST', '/invoices', { token: adminToken, body: mkBody({ tax_percent: -1 }) });
check('tax_percent -1 -> 400 (app clamps to 0; server refuses)', rNeg.status === 400, `status=${rNeg.status} code=${rNeg.data?.code ?? ''}`);
const rBig = await call('POST', '/invoices', { token: adminToken, body: mkBody({ tax_percent: 150 }) });
check('tax_percent 150 -> 400 (app clamps to 100; server refuses)', rBig.status === 400, `status=${rBig.status} code=${rBig.data?.code ?? ''}`);
const rNegShip = await call('POST', '/invoices', { token: adminToken, body: mkBody({ shipping: -5 }) });
check('shipping -5 -> 400 (app clamps to 0; server refuses)', rNegShip.status === 400, `status=${rNegShip.status} code=${rNegShip.data?.code ?? ''}`);
const rFrac = await call('POST', '/invoices', { token: adminToken, body: mkBody({ items: [{ description: 'x', quantity: 1.5, unit_price: 1000 }] }) });
check('FINDING: fractional quantity 1.5 -> server ' + (rFrac.status === 201 ? `ACCEPTS it (line total ${rFrac.data?.items?.[0]?.total}) while the app only has int quantity` : `rejects (${rFrac.status})`), true, `status=${rFrac.status} total=${rFrac.data?.items?.[0]?.total ?? ''}`);

/* --------------------------------- summary --------------------------------- */
const pass = results.filter((r) => r.ok).length;
console.log(`\n==== T1.4a REST parity: ${pass}/${results.length} PASS, ${results.length - pass} FAIL ====`);
if (process.env.AZIN_OUT) fs.writeFileSync(process.env.AZIN_OUT, JSON.stringify({ pass, total: results.length, results, subset: subset.length, mismatch }, null, 1));
process.exit(pass === results.length ? 0 : 1);
