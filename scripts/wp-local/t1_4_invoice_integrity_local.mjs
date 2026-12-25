#!/usr/bin/env node
/**
 * T1.4b/c/d real-execution test: invoice snapshot, immutability, numbering and
 * idempotency on an ISOLATED local WordPress (127.0.0.1:8099, SQLite) through
 * the real REST API with a real app token from the real OTP flow. Never talks
 * to the live site, never reads any secret.
 *
 *   T1.4b  Snapshot: the price list changes AFTER issuance -> the stored
 *          document (items_json / meta_json / totals, compared by SHA-256 of
 *          the raw DB columns) does not change.
 *   T1.4c  Immutability: PATCH/PUT/DELETE on an issued document -> 409; a
 *          correction creates a new revision; the old row is byte-identical.
 *   T1.4d  Uniqueness: server-owned number AZ-YYYYMMDD-NNNN, never reused;
 *          replaying the same Idempotency-Key returns the SAME document
 *          (one document, not two); a different body with the same key -> 409.
 *
 * Usage: node t1_4_invoice_integrity_local.mjs
 * Env:   AZIN_BASE_URL (default http://127.0.0.1:8099), PHP, WPLOCAL (see README.md).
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
const CSV = process.env.AZIN_CSV || path.join(HERE, 'PL1405-08-import.csv');
const BUNDLED08 = process.env.AZIN_BUNDLED08 || path.resolve(HERE, '..', '..', 'backend', 'wordpress-plugin', 'data', 'catalog.iran-ettehad.PL1405-08.json');
const BUNDLED02 = process.env.AZIN_BUNDLED02 || path.resolve(HERE, '..', '..', 'backend', 'wordpress-plugin', 'data', 'catalog.iran-ettehad.json');
const readFileSync = fs.readFileSync;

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
  // The helper prints a JSON object OR a JSON array; start at whichever
  // bracket comes first (leading non-JSON noise such as PHP warnings is skipped).
  const text = local(cmd, ...args);
  const i = Math.min(...['{', '['].map((ch) => { const p = text.indexOf(ch); return p < 0 ? Infinity : p; }));
  return JSON.parse(Number.isFinite(i) ? text.slice(i) : text);
}
const raw = (id) => localOut('invoice', String(id));

/* ------------------------- admin token via real OTP ------------------------- */
section('Admin token through the real OTP flow');
const resetOut = localOut('reset');
check('local reset: every azin_* table emptied (reset reports deleted row counts)', Object.values(resetOut ?? {}).every((n) => Number.isInteger(n)), JSON.stringify(resetOut));
const emptyBefore = localOut('invoices');
check('no invoice row before the test starts', Array.isArray(emptyBefore) && emptyBefore.length === 0, `rows=${emptyBefore?.length}`);
local('mobile', ADMIN_MOBILE, '1');
const rc = await call('POST', '/auth/request-code', { body: { mobile: ADMIN_MOBILE, name: 'Local Admin' } });
const otpRow = localOut('otp', ADMIN_MOBILE);
const vc = await call('POST', '/auth/verify-code', { body: { mobile: ADMIN_MOBILE, code: otpRow?.code ?? '', request_id: rc.data?.request_id } });
const adminToken = vc.data?.token;
check('admin token obtained (verify-code 200)', vc.status === 200 && typeof adminToken === 'string', `status=${vc.status}`);

/* ------------------------------ fixtures ---------------------------------- */
// A 10-line document from the three brands, prices taken from the bundled lists.
const items = [
  { description: 'زانویی ۹۰ درجه درزدار سنگین', size: '6"', spec: 'درزدار سنگین', quantity: 2, unit: 'عدد', unit_price: 1460000, brand_id: 'iran-ettehad', brand_name: 'ایران اتصال' },
  { description: 'تبی ۱ اینچ مساوی', size: '1"', spec: 'مساوی', quantity: 5, unit: 'عدد', unit_price: 980000, brand_id: 'iran-ettehad', brand_name: 'ایران اتصال' },
  { description: 'شیرآلات صنعتی', size: 'DN50', spec: 'بدنه برنجی', quantity: 1, unit: 'عدد', unit_price: 12500000, brand_id: 'azin', brand_name: 'آذین' },
  { description: 'کوپلینگ پیچی', size: 'DN25', spec: 'گالوانیزه', quantity: 3, unit: 'عدد', unit_price: 2400000, brand_id: 'newpipe', brand_name: 'نیو پایپ' },
  { description: 'فلنج صفحه‌ای', size: 'DN80', spec: 'PN16', quantity: 2, unit: 'عدد', unit_price: 3100000, brand_id: 'newpipe', brand_name: 'نیو پایپ' },
  { description: 'سانترال ولاو', size: 'DN100', spec: 'بدنه چدنی', quantity: 1, unit: 'عدد', unit_price: 8600000, brand_id: 'newpipe', brand_name: 'نیو پایپ' },
  { description: 'مهره و واشر', size: 'M16', spec: 'استیل ۳۰۴', quantity: 40, unit: 'عدد', unit_price: 35000, brand_id: 'azin', brand_name: 'آذین' },
  { description: 'لوله مانیسمان', size: 'DN50', spec: 'SEAMLESS', quantity: 6, unit: 'متر', unit_price: 4200000, brand_id: 'azin', brand_name: 'آذین' },
  { description: 'کاهش پیچی', size: '2"x1"', spec: 'درزدار', quantity: 4, unit: 'عدد', unit_price: 520000, brand_id: 'iran-ettehad', brand_name: 'ایران اتصال' },
  { description: 'درب پلاک', size: 'DN150', spec: 'کربن استیل', quantity: 1, unit: 'عدد', unit_price: 19500000, brand_id: 'newpipe', brand_name: 'نیو پایپ' },
];
const payload = (over = {}) => ({
  status: 'issued',
  brand_id: 'iran-ettehad',
  brand_name: 'ایران اتصال',
  price_list_version: 'PL1405-08',
  customer: { name: 'شرکت آزمون توانبخش', phone: '09120000003', address: 'تهران، آزمایشگاه ۷' },
  items,
  discount: 10,
  discount_type: 'percent',
  tax_percent: 9.5,
  shipping: 1500000,
  notes: 'پیش‌فاکتور آزمون T1.4',
  valid_until: '2027-01-05',
  source: 'manual',
  meta: {},
  ...over,
});

/* ------------------------------- T1.4d: idempotency ------------------------ */
section('T1.4d Idempotency: a retried create (double tap) = ONE document');
const idem = 't1-4-' + Date.now();
const c1 = await call('POST', '/invoices', { token: adminToken, body: payload(), headers: { 'Idempotency-Key': idem } });
const id1 = c1.data?.id;
check('first POST /invoices -> 201 with id', c1.status === 201 && Number.isInteger(id1), `status=${c1.status} code=${c1.data?.code ?? ''} id=${id1}`);
const c2 = await call('POST', '/invoices', { token: adminToken, body: payload(), headers: { 'Idempotency-Key': idem } });
check('replayed POST (same key, same body) -> SAME id', c2.status === 201 && c2.data?.id === id1, `status=${c2.status} id=${c2.data?.id}`);
check('replay is flagged (Idempotency-Replayed: true)', String(c2.headers.get('idempotency-replayed')) === 'true', `header=${c2.headers.get('idempotency-replayed')}`);
const all = localOut('invoices');
check('exactly ONE invoice row exists after the replay', Array.isArray(all) && all.length === 1, `rows=${all?.length}`);
const c3 = await call('POST', '/invoices', { token: adminToken, body: payload({ notes: 'محتوای متفاوت' }), headers: { 'Idempotency-Key': idem } });
check('same key + DIFFERENT body -> 409 azin_idempotency_conflict, no new row', c3.status === 409 && c3.data?.code === 'azin_idempotency_conflict' && localOut('invoices').length === 1, `status=${c3.status} code=${c3.data?.code ?? ''}`);
const cBad = await call('POST', '/invoices', { token: adminToken, body: payload(), headers: { 'Idempotency-Key': 'bad key with spaces!' } });
check('malformed Idempotency-Key -> 400', cBad.status === 400, `status=${cBad.status} code=${cBad.data?.code ?? ''}`);

/* ------------------------------- T1.4d: numbering -------------------------- */
section('T1.4d Server-owned unique number');
const n1 = c1.data?.number ?? '';
const numRe = /^AZ-(\d{8})-(\d{4})$/;
check('number matches AZ-YYYYMMDD-NNNN', numRe.test(n1), `number=${n1}`);
const forced = await call('POST', '/invoices', { token: adminToken, body: payload({ number: 'MY-OWN-NUMBER-1' }) });
check('client-supplied number is IGNORED (server owns the number)', forced.status === 201 && numRe.test(forced.data?.number ?? '') && forced.data?.number !== 'MY-OWN-NUMBER-1', `number=${forced.data?.number}`);
const id2 = forced.data?.id;
const n2 = forced.data?.number ?? '';
check('two documents never share a number', n1 && n2 && n1 !== n2, `${n1} vs ${n2}`);
check('NNNN tail equals the row id, zero-padded', n1.endsWith('-' + String(id1).padStart(4, '0')) && n2.endsWith('-' + String(id2).padStart(4, '0')), `${n1} (id ${id1}), ${n2} (id ${id2})`);
const byNum = await call('GET', `/invoices/${id1}`, { token: adminToken });
check('GET /invoices/{id} returns the same number', byNum.status === 200 && byNum.data?.number === n1, `status=${byNum.status}`);

/* ------------------------------- T1.4c: immutability ----------------------- */
section('T1.4c Issued document is immutable');
const before = raw(id1);
check('stored row captured (has lock timestamp)', before?.locked_at && before?.issued_at, `locked_at=${before?.locked_at}`);
const p1 = await call('PATCH', `/invoices/${id1}`, { token: adminToken, body: { notes: 'ویرایش غیرمجاز' } });
check('PATCH issued document -> 409 azin_invoice_locked', p1.status === 409 && p1.data?.code === 'azin_invoice_locked', `status=${p1.status} code=${p1.data?.code ?? ''}`);
const p2 = await call('PUT', `/invoices/${id1}`, { token: adminToken, body: payload() });
check('PUT issued document -> 409 azin_invoice_locked', p2.status === 409 && p2.data?.code === 'azin_invoice_locked', `status=${p2.status} code=${p2.data?.code ?? ''}`);
const d1 = await call('DELETE', `/invoices/${id1}`, { token: adminToken });
check('DELETE issued document -> 409 azin_invoice_locked', d1.status === 409 && d1.data?.code === 'azin_invoice_locked', `status=${d1.status} code=${d1.data?.code ?? ''}`);
const p3 = await call('PATCH', `/invoices/${id1}`, { token: adminToken, body: { status: 'draft' } });
check('cannot unlock by PATCHing status=draft', p3.status === 409 && raw(id1)?.status === 'issued', `status=${p3.status}`);
const tryNum = await call('PATCH', `/invoices/${id1}`, { token: adminToken, body: { number: 'HACK-0001' } });
check('cannot change the number on an issued document', tryNum.status === 409 && raw(id1)?.number === n1, `status=${tryNum.status}`);
const a = raw(id1), b = before;
const same = (k) => a?.[k] === b?.[k];
check('row is byte-identical after 5 rejected writes (items/meta/totals/lock)',
  ['items_json_sha256', 'meta_json_sha256', 'subtotal', 'discount_amount', 'tax_amount', 'total', 'notes', 'status', 'number', 'locked_at', 'updated_at', 'revision'].every(same),
  `items_sha=${a?.items_json_sha256?.slice(0, 12)} updated_at=${a?.updated_at}`);

/* ------------------------------- T1.4c: revision --------------------------- */
section('T1.4c Correction = new revision; the original stays intact');
const rv = await call('POST', `/invoices/${id1}/revise`, { token: adminToken, body: { notes: 'اصلاح: شرح ردیف اول', items: items.map((it, i) => i === 0 ? { ...it, quantity: 3 } : it) } });
const idR = rv.data?.id;
check('POST /revise -> 201 new document', rv.status === 201 && Number.isInteger(idR) && idR !== id1, `status=${rv.status} code=${rv.data?.code ?? ''} id=${idR}`);
check('new revision: revision=2, supersedes_id=original, same root', rv.data?.revision === 2 && rv.data?.supersedes_id === id1 && rv.data?.root_invoice_id === id1, `revision=${rv.data?.revision} supersedes=${rv.data?.supersedes_id} root=${rv.data?.root_invoice_id}`);
check('new revision number = original + -R2', rv.data?.number === `${n1}-R2`, `number=${rv.data?.number}`);
const orig = raw(id1);
check('ORIGINAL row unchanged after revise (items/meta/totals/lock byte-identical)',
  ['items_json_sha256', 'meta_json_sha256', 'subtotal', 'total', 'locked_at', 'issued_at', 'status', 'number', 'revision', 'created_at'].every((k) => orig?.[k] === b?.[k]) && orig?.items_json_sha256 === b.items_json_sha256,
  `orig_items_sha=${orig?.items_json_sha256?.slice(0, 12)} vs ${b.items_json_sha256?.slice(0, 12)}`);
check('original is marked superseded (is_current=0), new one current', orig?.is_current === 0 && raw(idR)?.is_current === 1, `orig_is_current=${orig?.is_current} new_is_current=${raw(idR)?.is_current}`);
const list = await call('GET', '/invoices', { token: adminToken });
check('default list shows only the current revision', list.status === 200 && Array.isArray(list.data?.items) && !list.data.items.some((i) => i.id === id1) && list.data.items.some((i) => i.id === idR), `ids=${JSON.stringify(list.data?.items?.map((i) => i.id))}`);
const hist = await call('GET', `/invoices/${id1}/history`, { token: adminToken });
const histIds = (hist.data?.items ?? hist.data?.history ?? hist.data ?? []).map?.((x) => x.id) ?? [];
check('history lists both revisions in order', hist.status === 200 && JSON.stringify(histIds) === JSON.stringify([id1, idR]), `status=${hist.status} ids=${JSON.stringify(histIds)}`);
const pOld = await call('PATCH', `/invoices/${id1}`, { token: adminToken, body: { notes: 'x' } });
check('PATCH on the superseded original -> 409 (not editable)', pOld.status === 409, `status=${pOld.status} code=${pOld.data?.code ?? ''}`);
const rvAgain = await call('POST', `/invoices/${id1}/revise`, { token: adminToken, body: { notes: 'دوباره از نسخهٔ قدیمی' } });
check('revise from a SUPERSEDED document -> 409 azin_invoice_superseded', rvAgain.status === 409 && rvAgain.data?.code === 'azin_invoice_superseded', `status=${rvAgain.status} code=${rvAgain.data?.code ?? ''}`);
const rv3 = await call('POST', `/invoices/${idR}/revise`, { token: adminToken, body: { status: 'draft', notes: 'نسخهٔ سوم به‌عنوان پیش‌نویس' } });
check('third revision = -R3 draft (not locked yet)', rv3.status === 201 && rv3.data?.number === `${n1}-R3` && rv3.data?.status === 'draft' && rv3.data?.locked_at == null, `status=${rv3.status} number=${rv3.data?.number} state=${rv3.data?.status}`);
const idR3 = rv3.data?.id;
const draftPatch = await call('PATCH', `/invoices/${idR3}`, { token: adminToken, body: { notes: 'پیش‌نویس قابل ویرایش است' } });
check('a DRAFT revision CAN be edited (locked only when issued)', draftPatch.status === 200 && draftPatch.data?.notes === 'پیش‌نویس قابل ویرایش است', `status=${draftPatch.status} code=${draftPatch.data?.code ?? ''}`);
const spoof = await call('PATCH', `/invoices/${idR3}`, { token: adminToken, body: { revision: 9, is_current: 1, locked_at: null, number: 'SPOOF' } });
const spoofRaw = raw(idR3);
check('client cannot spoof revision/number via PATCH', spoof.status === 200 && spoofRaw.revision === 3 && spoofRaw.number === `${n1}-R3`, `revision=${spoofRaw.revision} number=${spoofRaw.number}`);
const issue = await call('PATCH', `/invoices/${idR3}`, { token: adminToken, body: { status: 'issued' } });
check('issuing the draft locks it (locked_at set)', issue.status === 200 && issue.data?.status === 'issued' && issue.data?.locked_at != null, `status=${issue.status} locked_at=${issue.data?.locked_at}`);
const anon = await call('GET', `/invoices/${idR}`, {});
check('anonymous GET invoice -> 401', anon.status === 401, `status=${anon.status}`);
const listAnon = await call('POST', '/invoices', { body: payload() });
check('anonymous POST /invoices -> 401', listAnon.status === 401, `status=${listAnon.status}`);

/* ------------------------------- T1.4b: snapshot --------------------------- */
section('T1.4b Snapshot: a later price-list change does not touch the issued document');
const snapRow = raw(idR);
const snapGet = await call('GET', `/invoices/${idR}`, { token: adminToken });
const meta = snapGet.data?.meta ?? {};
check('issued document carries a price-list snapshot in meta', typeof meta.price_list_no === 'string' && meta.price_list_no.length > 0, `meta=${JSON.stringify({ price_list_no: meta.price_list_no, price_list_version: meta.price_list_version, price_list_date: meta.price_list_date, source_sha256: (meta.source_sha256 ?? '').slice(0, 12), active_source: meta.active_source })}`);
check('snapshot price_list_no == PL1405-08 as requested by the client', meta.price_list_no === 'PL1405-08', `price_list_no=${meta.price_list_no}`);
const { createHash } = await import('node:crypto');
// `source.sha256` inside a bundled catalog is the checksum of the OFFICIAL PDF
// the list was extracted from - the reference the PDF footer prints.
const bundled08 = JSON.parse(readFileSync(BUNDLED08, 'utf8'));
const bundled02 = JSON.parse(readFileSync(BUNDLED02, 'utf8'));
check('snapshot pins the official source PDF sha256 of PL1405-08 (not the older PL1405-02)', meta.source_sha256 === bundled08.source?.sha256 && meta.source_sha256 !== bundled02.source?.sha256 && meta.active_source === 'bundled', `meta_sha=${(meta.source_sha256 ?? '').slice(0, 16)} pdf08=${(bundled08.source?.sha256 ?? '').slice(0, 16)} pdf02=${(bundled02.source?.sha256 ?? '').slice(0, 16)} source=${meta.active_source}`);
check('snapshot date equals the PL1405-08 list date (official list, 2 pages)', meta.price_list_date === bundled08.source_date && Number(bundled08.source?.pages) === 2, `date=${meta.price_list_date} pages=${JSON.stringify(bundled08.source?.pages)}`);
check('snapshot version/date from the PL1405-08 file', meta.price_list_version === '1405.09.18' && meta.price_list_date === '1405/09/18', `version=${meta.price_list_version} date=${meta.price_list_date}`);
const storedUnitPrices = (snapGet.data?.items ?? []).map((i) => i.unit_price);
check('item prices stored verbatim (10 lines)', storedUnitPrices.length === 10 && storedUnitPrices.every((p, i) => p === items[i].unit_price), JSON.stringify(storedUnitPrices));

// Publish a NEW price list (list_no changed, one price raised) after issuance.
const csv = readFileSync(CSV, 'utf8');
// Minimal RFC-4180 parser/serialiser: 95 fixture lines carry quoted cells.
const parseCsv = (text) => {
  const rows = []; let row = []; let cell = ''; let q = false;
  for (let i = 0; i < text.length; i++) {
    const ch = text[i];
    if (q) { if (ch === '"') { if (text[i + 1] === '"') { cell += '"'; i++; } else q = false; } else cell += ch; }
    else if (ch === '"') q = true;
    else if (ch === ',') { row.push(cell); cell = ''; }
    else if (ch === '\n' || ch === '\r') { if (ch === '\r' && text[i + 1] === '\n') i++; row.push(cell); rows.push(row); row = []; cell = ''; }
    else cell += ch;
  }
  if (cell.length || row.length) { row.push(cell); rows.push(row); }
  return rows.filter((r) => r.some((c) => c !== ''));
};
const quote = (v) => (/[",\r\n]/.test(v) ? `"${v.replace(/"/g, '""')}"` : v);
const rows = parseCsv(csv);
const head = rows[0];
// Exact header match: `price_key` also matches /price/i and must not be touched.
const colPrice = head.findIndex((h) => h.trim().toLowerCase() === 'price');
// The fixture CSV is the long format (one row per variant × price column); the
// list number is passed to the API as `list_no`, not carried inside the CSV.
check('fixture CSV has a price column', colPrice >= 0, `head=${head.join(',')}`);
let raised = 0;
const newLines = rows.map((cells, i) => {
  if (i === 0) return cells.map(quote).join(',');
  if (colPrice >= 0 && cells[colPrice] !== '' && cells[colPrice] !== '*') { cells[colPrice] = String(Math.round(Number(cells[colPrice]) * 1.25)); raised++; }
  return cells.map(quote).join(',');
});
check('new list fixture: every priced row raised ×1.25 (parse round-trip)', raised === rows.length - 1 - rows.slice(1).filter((c) => c[colPrice] === '*').length, `rows=${rows.length - 1} raised=${raised}`);
// Same source shape as the T1.2d import (only the price values differ).
const pvNew = await call('POST', '/admin/price-versions', { token: adminToken, body: { brand: 'iran-ettehad', version: 'PL1405-09', list_no: 'PL1405-09', source_date: '1405/10/01', effective_from: '2026-12-26', source_name: 'iran-ettehad-1405.10.01.csv', text_payload: newLines.join('\n') + '\n' } });
const vidNew = pvNew.data?.version?.id;
check('new price list PL1405-09 created as draft (201)', pvNew.status === 201 && Number.isInteger(vidNew), `status=${pvNew.status} code=${pvNew.data?.code ?? ''} msg=${(pvNew.data?.message ?? '').slice(0, 100)}`);
if (Number.isInteger(vidNew)) {
  const pubNew = await call('POST', `/admin/price-versions/${vidNew}/publish`, { token: adminToken });
  check('PL1405-09 published (200)', pubNew.status === 200 && pubNew.data?.ok === true, `status=${pubNew.status} code=${pubNew.data?.code ?? ''}`);
  const catNow = await call('GET', '/catalog?brand=iran-ettehad', { token: adminToken });
  check('/catalog now serves the NEW list', catNow.data?.list_no === 'PL1405-09' || catNow.data?.version === 'PL1405-09', `list_no=${catNow.data?.list_no} version=${catNow.data?.version}`);
}
const after = raw(idR);
check('issued document unchanged after the price list changed (items/meta/totals SHA-256 identical)',
  ['items_json_sha256', 'meta_json_sha256', 'subtotal', 'total', 'price_list_version', 'updated_at', 'locked_at'].every((k) => after?.[k] === snapRow?.[k]),
  `items_sha ${snapRow?.items_json_sha256?.slice(0, 12)} -> ${after?.items_json_sha256?.slice(0, 12)}; meta_sha ${snapRow?.meta_json_sha256?.slice(0, 12)} -> ${after?.meta_json_sha256?.slice(0, 12)}`);
const afterGet = await call('GET', `/invoices/${idR}`, { token: adminToken });
check('API still returns the ORIGINAL prices + snapshot (not the new list)', JSON.stringify(afterGet.data?.items?.map((i) => i.unit_price)) === JSON.stringify(storedUnitPrices) && afterGet.data?.meta?.price_list_no === 'PL1405-08', `first_price=${afterGet.data?.items?.[0]?.unit_price} expected=${items[0].unit_price} list=${afterGet.data?.meta?.price_list_no}`);
// A NEW document issued under the new list must cite the new list.
const fresh = await call('POST', '/invoices', { token: adminToken, body: payload({ price_list_version: 'PL1405-09' }) });
check('a NEW document cites the NEW list in its snapshot', fresh.status === 201 && fresh.data?.meta?.price_list_no === 'PL1405-09', `status=${fresh.status} list=${fresh.data?.meta?.price_list_no}`);
// A DRAFT issued later freezes the list active at issue time (not at draft time).
const draftDoc = await call('POST', '/invoices', { token: adminToken, body: payload({ status: 'draft', price_list_version: '' }) });
const idD = draftDoc.data?.id;
check('draft has no snapshot yet', draftDoc.status === 201 && !draftDoc.data?.meta?.price_list_no, `status=${draftDoc.status} meta=${JSON.stringify(draftDoc.data?.meta ?? {})}`);
const issueD = await call('PATCH', `/invoices/${idD}`, { token: adminToken, body: { status: 'issued' } });
check('issuing the draft freezes the CURRENT list into meta', issueD.status === 200 && issueD.data?.meta?.price_list_no === 'PL1405-09', `status=${issueD.status} list=${issueD.data?.meta?.price_list_no}`);
// A document issued BEFORE the new list was published still names PL1405-08 afterwards.
const stillOld = raw(idR);
check('document issued before the change still stores PL1405-08 after the change', stillOld?.price_list_version !== '' && afterGet.data?.meta?.price_list_no === 'PL1405-08', `row_version=${stillOld?.price_list_version} meta_list=${afterGet.data?.meta?.price_list_no}`);
// Path traversal / unknown labels must never be resolved to a file, and must not 5xx.
const trav = await call('POST', '/invoices', { token: adminToken, body: payload({ price_list_version: '../../../wp-config' }) });
check('path-traversal version label is rejected (400) or harmlessly ignored (no 5xx)', trav.status === 400 || trav.status === 201, `status=${trav.status} code=${trav.data?.code ?? ''}`);
const trav2 = await call('POST', '/invoices', { token: adminToken, body: payload({ price_list_version: '..\\..\\wp-config.php' }) });
check('backslash traversal label is rejected/ignored (no 5xx)', trav2.status === 400 || trav2.status === 201, `status=${trav2.status}`);
const unknown = await call('POST', '/invoices', { token: adminToken, body: payload({ price_list_version: 'PL9999-XX' }) });
check('unknown list label -> falls back to the ACTIVE list (PL1405-09), never the old default', unknown.status === 201 && unknown.data?.meta?.price_list_no === 'PL1405-09', `status=${unknown.status} list=${unknown.data?.meta?.price_list_no}`);

/* -------------------------------- summary ---------------------------------- */
const pass = results.filter((r) => r.ok).length;
console.log(`\n${pass}/${results.length} checks passed`);
process.exitCode = pass === results.length ? 0 : 1;
