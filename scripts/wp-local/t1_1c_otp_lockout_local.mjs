#!/usr/bin/env node
/**
 * T1.1c (backend half): OTP lock-out, attempt counter, code expiry, request
 * rate limit and session validity, exercised through the real REST API of an
 * ISOLATED local WordPress (127.0.0.1:8099, SQLite). Never talks to the live
 * site, never reads any secret. Constants are taken from
 * class-azin-auth.php (OTP_TTL 600, OTP_MAX_ATTEMPTS 5, OTP_MOBILE_LIMIT 3 /
 * 600 s, OTP_IP_LIMIT 10 / 3600 s, verify 10/600 s per mobile).
 *
 * Usage: node t1_1c_otp_lockout_local.mjs
 * Env:   AZIN_BASE_URL, PHP, WPLOCAL, AZIN_RESULTS (see t1_2d script).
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

const results = [];
function check(name, ok, detail = '') {
  results.push({ name, ok: Boolean(ok), skipped: false, detail: String(detail) });
  console.log(`${ok ? 'PASS' : 'FAIL'} ${name}${detail ? ` — ${detail}` : ''}`);
  return Boolean(ok);
}
function section(t) { console.log(`\n== ${t} ==`); }

async function call(method, p, { token, body } = {}) {
  const headers = { Accept: 'application/json' };
  if (token) headers.Authorization = `Bearer ${token}`;
  let payload;
  if (body !== undefined) { headers['Content-Type'] = 'application/json'; payload = JSON.stringify(body); }
  const res = await fetch(API + p, { method, headers, body: payload, signal: AbortSignal.timeout(60000) });
  const text = await res.text();
  let data; try { data = JSON.parse(text); } catch { data = text; }
  return { status: res.status, data, headers: res.headers, text };
}
function local(cmd, ...args) {
  return execFileSync(PHP, [path.join(WPLOCAL, 'localadmin.php'), cmd, ...args], { encoding: 'utf8', cwd: WPLOCAL }).trim();
}
function localOut(cmd, ...args) {
  const raw = local(cmd, ...args);
  const i = raw.indexOf('{') >= 0 ? raw.indexOf('{') : raw.indexOf('[');
  return JSON.parse(i >= 0 ? raw.slice(i) : raw);
}
const requestCode = (mobile) => call('POST', '/auth/request-code', { body: { mobile, name: 'Local Test' } });
const verify = (mobile, code, requestId) => call('POST', '/auth/verify-code', { body: { mobile, code, ...(requestId ? { request_id: requestId } : {}) } });
const pending = (mobile) => localOut('otp', mobile);

/* ------------------------------ clean state ------------------------------ */
section('Reset + baseline login');
const resetOut = localOut('reset');
check('local reset performed', typeof resetOut?.wp_azin_otp_requests === 'number', JSON.stringify(resetOut));
const M_ADMIN = '09120000001', M_LOCK = '09120000013', M_TTL = '09120000014', M_RL = '09120000015';

const rc0 = await requestCode(M_ADMIN);
const o0 = pending(M_ADMIN);
const vc0 = await verify(M_ADMIN, o0?.code ?? '', rc0.data?.request_id);
check('baseline: correct code → 200 + 64-hex token', vc0.status === 200 && /^[0-9a-f]{64}$/.test(vc0.data?.token ?? ''), `status=${vc0.status} token_len=${(vc0.data?.token ?? '').length}`);
const adminToken = vc0.data?.token;

/* ------------------------------ code reuse ------------------------------- */
section('One-time use: a verified code must not work twice');
const vc1 = await verify(M_ADMIN, o0?.code ?? '', rc0.data?.request_id);
check('second verify with same code → 401 azin_invalid_code', vc1.status === 401 && vc1.data?.code === 'azin_invalid_code', `status=${vc1.status} code=${vc1.data?.code ?? ''}`);
const vc2 = await verify(M_ADMIN, '000000', rc0.data?.request_id);
check('wrong code after use → 401 (no token leak)', vc2.status === 401 && !vc2.data?.token, `status=${vc2.status}`);

/* ------------------------------ lock-out --------------------------------- */
section('Brute force: 5 wrong codes lock the row');
const rcL = await requestCode(M_LOCK);
const oL = pending(M_LOCK);
check('lock test: code issued', rcL.status === 200 && /^\d{6}$/.test(oL?.code ?? ''), `status=${rcL.status}`);
let remainingSeq = [];
for (let i = 1; i <= 5; i++) {
  const wrong = (String(oL.code).slice(0, 5) + (oL.code.endsWith('0') ? '1' : '0')).slice(-6); // guaranteed != real code
  const w = await verify(M_LOCK, wrong, rcL.data?.request_id);
  remainingSeq.push(`${w.status}:${w.data?.code ?? ''}:${w.data?.data?.attempts_remaining ?? '-'}`);
}
const seqStr = remainingSeq.join(' | ');
check('wrong attempts 1..4 → 401 azin_invalid_code with attempts_remaining 4,3,2,1',
  remainingSeq.slice(0, 4).every((s, i) => s.startsWith('401:azin_invalid_code:') && s.endsWith(`:${4 - i}`)), seqStr);
check('5th wrong attempt → 410 azin_code_expired (row locked)', remainingSeq[4].startsWith('410:azin_code_expired'), remainingSeq[4]);
const oL2 = pending(M_LOCK);
check('DB row status flipped to expired', oL2?.status === 'expired', `status=${oL2?.status}`);
const vcL = await verify(M_LOCK, oL?.code ?? '', rcL.data?.request_id);
check('correct code AFTER lock → still 410 (no token)', vcL.status === 410 && !vcL.data?.token, `status=${vcL.status} code=${vcL.data?.code ?? ''}`);

/* ------------------------------ TTL expiry ------------------------------- */
section('Expiry: an expired row is rejected even with the right code');
const rcT = await requestCode(M_TTL);
const oT = pending(M_TTL);
const exp = localOut('expire', M_TTL);
const vcT = await verify(M_TTL, oT?.code ?? '', rcT.data?.request_id);
check('expired row (status=expired) + correct code → 410 azin_code_expired', exp?.expired_rows === 1 && vcT.status === 410 && vcT.data?.code === 'azin_code_expired', `expired_rows=${exp?.expired_rows} status=${vcT.status} code=${vcT.data?.code ?? ''}`);

/* ------------------------------ request rate limit ----------------------- */
section('Request rate limit: 3 per mobile / 10 min');
const r1 = await requestCode(M_RL); const r2 = await requestCode(M_RL); const r3 = await requestCode(M_RL); const r4 = await requestCode(M_RL);
check('requests 1..3 → 200', r1.status === 200 && r2.status === 200 && r3.status === 200, `${r1.status},${r2.status},${r3.status}`);
check('4th request → 429 azin_rate_limited', r4.status === 429 && r4.data?.code === 'azin_rate_limited', `status=${r4.status} code=${r4.data?.code ?? ''}`);
const ra = Number(r4.data?.data?.retry_after);
const rah = Number(r4.headers?.get?.('retry-after'));
check('retry_after 1..600 in body and Retry-After header equal', ra >= 1 && ra <= 600 && rah === ra, `body=${ra} header=${rah}`);
const r5 = await requestCode(M_RL);
check('5th request still blocked (window not reset)', r5.status === 429, `status=${r5.status}`);

/* ------------------------------ session ---------------------------------- */
section('Session validity');
const me1 = await call('GET', '/auth/me', { token: adminToken });
check('/auth/me with token → 200 + mobile', me1.status === 200 && JSON.stringify(me1.data).includes(M_ADMIN), `status=${me1.status}`);
const me0 = await call('GET', '/auth/me');
check('/auth/me without token → 401', me0.status === 401, `status=${me0.status}`);
const meBad = await call('GET', '/auth/me', { token: 'f'.repeat(64) });
check('/auth/me with forged token → 401', meBad.status === 401, `status=${meBad.status}`);
const lo = await call('POST', '/auth/logout', { token: adminToken });
const me2 = await call('GET', '/auth/me', { token: adminToken });
check('logout → /auth/me with old token → 401', (lo.status === 200 || lo.status === 204) && me2.status === 401, `logout=${lo.status} me_after=${me2.status}`);

/* ------------------------------ summary ---------------------------------- */
const passed = results.filter(r => r.ok).length;
console.log(`\n${passed}/${results.length} checks passed, ${results.length - passed} failed`);
const outPath = process.env.AZIN_RESULTS || path.resolve(HERE, '..', '..', '..', '_work', 'v2-audit', 't1_1c', 't1_1c_results.json');
fs.mkdirSync(path.dirname(outPath), { recursive: true });
fs.writeFileSync(outPath, JSON.stringify({ base: BASE, ran_at: new Date().toISOString(), results }, null, 2));
console.log(`results → ${outPath}`);
process.exit(passed === results.length ? 0 : 1);
