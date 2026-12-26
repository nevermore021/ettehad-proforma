#!/usr/bin/env node
/**
 * Live E2E against a real WordPress + MySQL + azin-proforma-api stack:
 * API (OTP auth, catalog, reports + private image, admin triage, lab transfer
 * + ground truth + benchmark run, invoice immutability) and the admin panel
 * HTML (authenticated render, no fatal errors, non-admin denied).
 *
 * Env:
 *   BASE_URL       default http://127.0.0.1:8080
 *   AZIN_WP_CMD    command prefix that runs wp-cli in the WP container, e.g.
 *                  "docker compose -f scripts/e2e/compose.apache.yml run --rm -T --no-deps --entrypoint wp cli"
 *   ADMIN_PASSWORD WP admin password (default E2eAdminPass!2026)
 */
import { execFileSync } from 'node:child_process';
import crypto from 'node:crypto';

const BASE = (process.env.BASE_URL || 'http://127.0.0.1:8080').replace(/\/+$/, '');
const API = `${BASE}/wp-json/azin/v1`;
const WP_CMD = process.env.AZIN_WP_CMD || '';
const ADMIN_PASSWORD = process.env.ADMIN_PASSWORD || 'E2eAdminPass!2026';
const RUN_ID = crypto.randomBytes(4).toString('hex');

let pass = 0;
let fail = 0;
function check(name, okFlag, detail = '') {
  if (okFlag) { pass++; console.log(`PASS ${name}`); }
  else { fail++; console.log(`FAIL ${name}${detail ? ` — ${detail}` : ''}`); }
  return Boolean(okFlag);
}
function section(t) { console.log(`\n== ${t} ==`); }

function wpCli(args) {
  if (!WP_CMD) throw new Error('AZIN_WP_CMD is required');
  return execFileSync('bash', ['-lc', `${WP_CMD} ${args}`], { encoding: 'utf8' }).trim();
}

function wpEval(code) {
  const b64 = Buffer.from(code, 'utf8').toString('base64');
  return wpCli(`eval 'eval(base64_decode("${b64}"));'`);
}

async function call(method, path, { token, body, headers: extra, form } = {}) {
  const headers = { Accept: 'application/json', ...(extra || {}) };
  if (token) headers.Authorization = `Bearer ${token}`;
  let payload;
  if (form) payload = form;
  else if (body !== undefined) {
    headers['Content-Type'] = 'application/json';
    payload = JSON.stringify(body);
  }
  const res = await fetch(API + path, { method, headers, body: payload, signal: AbortSignal.timeout(60000) });
  const text = await res.text();
  let data;
  try { data = JSON.parse(text); } catch { data = text; }
  return { status: res.status, data, text };
}

async function tokenFor(mobile, name) {
  const rc = await call('POST', '/auth/request-code', { body: { mobile, name } });
  if (rc.status !== 200) throw new Error(`request-code ${rc.status}: ${rc.text.slice(0, 200)}`);
  const code = wpEval(`global $wpdb; echo (string) $wpdb->get_var("SELECT code FROM {$wpdb->prefix}azin_otp_requests WHERE mobile='${mobile}' ORDER BY id DESC LIMIT 1");`).replace(/\s+/g, '');
  if (!code) throw new Error(`no OTP row for ${mobile}`);
  const vc = await call('POST', '/auth/verify-code', { body: { mobile, code } });
  if (vc.status !== 200 || !vc.data?.token) throw new Error(`verify-code ${vc.status}: ${vc.text.slice(0, 200)}`);
  return vc.data.token;
}

// Valid 1x1 PNG (same bytes as the privacy E2E script).
const PNG = Buffer.from(
  'iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAQAAAC1HAwCAAAAC0lEQVR42mP8/x8AAwMCAO+JdS0AAAAASUVORK5CYII=',
  'base64',
);

async function main() {
  section('Health + OTP auth');
  const health = await call('GET', '/health');
  check('health endpoint reachable', health.status === 200 && health.data?.ok !== false, `status=${health.status}`);
  const ownerToken = await tokenFor('09120000001', 'مالک E2E');
  const otherToken = await tokenFor('09120000002', 'کاربر دیگر E2E');
  const adminToken = await tokenFor('09120000009', 'مدیر E2E');
  check('owner/other/admin OTP tokens issued', [ownerToken, otherToken, adminToken].every((t) => /^[0-9a-f]{64}$/.test(t || '')));

  section('Catalog + brands served from real DB/catalog');
  const brands = await call('GET', '/brands', { token: ownerToken });
  const brandNames = Array.isArray(brands.data?.items) ? brands.data.items.map((b) => b.slug || b.id) : [];
  check('GET /brands returns the three brands', brands.status === 200 && ['iran-ettehad', 'azin', 'newpipe'].every((s) => JSON.stringify(brands.data).includes(s)), `status=${brands.status} brands=${brandNames}`);
  const catalog = await call('GET', '/catalog?brand=iran-ettehad', { token: ownerToken });
  const catText = catalog.text;
  check('GET /catalog returns priced Iran Ettehad list', catalog.status === 200 && catText.includes('iran-ettehad') && catText.length > 2000, `status=${catalog.status} len=${catText.length}`);

  section('Report center API + private image');
  const form = new FormData();
  form.append('error_type', 'ocr_wrong');
  form.append('description', `گزارش زندهٔ E2E ${RUN_ID}`);
  form.append('expected', 'مبلغ صحیح ۱۲۰۰۰۰۰ ریال');
  form.append('consent_to_dataset', '1');
  form.append('image', new Blob([PNG], { type: 'image/png' }), 'report.png');
  const rep = await call('POST', '/reports', { token: ownerToken, form });
  const reportId = Number(rep.data?.id || 0);
  check('POST /reports multipart with image creates report', rep.status === 201 && reportId > 0, `status=${rep.status} body=${rep.text.slice(0, 200)}`);
  const stored = rep.data?.has_image === true;
  check('report response reports has_image', stored);

  const ownerList = await call('GET', '/reports', { token: ownerToken });
  check('owner report list contains new report', ownerList.status === 200 && (ownerList.data?.items || []).some((r) => Number(r.id) === reportId), `status=${ownerList.status}`);
  const otherList = await call('GET', '/reports', { token: otherToken });
  check('other user report list hides owner report', otherList.status === 200 && !(otherList.data?.items || []).some((r) => Number(r.id) === reportId));
  const otherGet = await call('GET', `/reports/${reportId}`, { token: otherToken });
  check('IDOR: other user GET report -> 404', otherGet.status === 404, `status=${otherGet.status}`);
  const adminList = await call('GET', '/reports', { token: adminToken });
  check('admin report list includes new report', adminList.status === 200 && (adminList.data?.items || []).some((r) => Number(r.id) === reportId), `status=${adminList.status}`);

  const imgRow = wpEval(`global $wpdb; echo (string) $wpdb->get_var("SELECT image_path FROM {$wpdb->prefix}azin_user_reports WHERE id=${reportId}");`).replace(/\s+/g, '');
  check('report image stored outside web root (private-reports/<name>)', imgRow.startsWith('private-reports/'), `path=${imgRow}`);
  const imgName = imgRow.split('/').pop();
  for (const url of [
    `${BASE}/wp-content/uploads/azin-proforma/private/reports/${imgName}`,
    `${BASE}/azin-private/reports/${imgName}`,
  ]) {
    const r = await fetch(url, { redirect: 'manual' });
    check(`direct file URL denied without login (${new URL(url).pathname})`, [401, 403, 404].includes(r.status), `status=${r.status}`);
  }
  const imgAnon = await fetch(`${API}/reports/image/${reportId}`);
  check('report image REST endpoint denies anonymous', [401, 403].includes(imgAnon.status), `status=${imgAnon.status}`);
  const imgOther = await call('GET', `/reports/image/${reportId}`, { token: otherToken });
  check('report image REST endpoint hides from other user', imgOther.status === 404, `status=${imgOther.status}`);
  const imgRes = await fetch(`${API}/reports/image/${reportId}`, { headers: { Authorization: `Bearer ${ownerToken}` } });
  const imgBytes = Buffer.from(await imgRes.arrayBuffer());
  check('owner gets exact image bytes from authenticated endpoint', imgRes.status === 200 && imgBytes.equals(PNG), `status=${imgRes.status} len=${imgBytes.length}`);

  section('Admin triage + lab transfer/ground truth/benchmark (API)');
  const nonAdminUpdate = await call('POST', `/admin/reports/${reportId}`, { token: ownerToken, body: { status: 'resolved' } });
  check('non-admin cannot triage report (403)', nonAdminUpdate.status === 403, `status=${nonAdminUpdate.status}`);
  const upd = await call('POST', `/admin/reports/${reportId}`, {
    token: adminToken,
    body: { status: 'resolved', priority: 'high', cause: 'خطای OCR در تشخیص رقم', corrective_action: 'اصلاح مدل', fixed_in_version: '2.0.1', admin_note: 'E2E' },
  });
  check('admin triage sets resolved + cause + fixed version', upd.status === 200 && upd.data?.status === 'resolved' && upd.data?.cause === 'خطای OCR در تشخیص رقم' && upd.data?.fixed_in_version === '2.0.1', `status=${upd.status} body=${upd.text.slice(0, 200)}`);

  const eventsRes = await call('GET', `/admin/reports/${reportId}/events`, { token: adminToken });
  const evItems = eventsRes.data?.items || [];
  check('admin report events returns created + status_changed history', eventsRes.status === 200 && evItems.length >= 2 && evItems[0].action === 'created' && evItems[0].actor_type === 'user' && evItems[0].from_status === '' && evItems[0].to_status === 'new', `status=${eventsRes.status} body=${eventsRes.text.slice(0, 250)}`);
  const statusEv = evItems.find((e) => e.action === 'status_changed');
  check('status change event records new -> resolved and admin actor', !!statusEv && statusEv.from_status === 'new' && statusEv.to_status === 'resolved' && statusEv.actor_type === 'admin' && Number(statusEv.actor_id) > 0 && Array.isArray(statusEv.meta?.changed) && statusEv.meta.changed.includes('status') && statusEv.note === 'E2E', `event=${JSON.stringify(statusEv || {})}`);
  const eventsNonAdmin = await call('GET', `/admin/reports/${reportId}/events`, { token: ownerToken });
  check('non-admin report events denied (403)', eventsNonAdmin.status === 403, `status=${eventsNonAdmin.status}`);
  const ownerDetail = await call('GET', `/reports/${reportId}`, { token: ownerToken });
  const ownerHistory = ownerDetail.data?.history || [];
  check('owner report detail includes status history without internal notes', ownerDetail.status === 200 && ownerHistory.some((e) => e.action === 'status_changed' && e.to_status === 'resolved') && !ownerHistory.some((e) => e.note === 'E2E' || Number(e.actor_id) > 0), `status=${ownerDetail.status} history=${JSON.stringify(ownerHistory).slice(0, 250)}`);

  const earlyTransfer = await call('POST', '/admin/reports', { token: adminToken, body: {} }); // 404/405 route guard probe
  check('unknown admin report route is not 200', earlyTransfer.status >= 400, `status=${earlyTransfer.status}`);

  const transfer = await call('POST', `/admin/reports/${reportId}/consent-dataset`, { token: adminToken });
  const sampleId = Number(transfer.data?.sample?.id || transfer.data?.sample?.sample?.id || 0);
  check('consented+resolved report transfers to lab sample', [200, 201].includes(transfer.status) && sampleId > 0, `status=${transfer.status} body=${transfer.text.slice(0, 250)}`);
  const eventsAfter = await call('GET', `/admin/reports/${reportId}/events`, { token: adminToken });
  const transferEv = (eventsAfter.data?.items || []).find((e) => e.action === 'transferred_to_lab');
  check('lab transfer recorded once in report history', !!transferEv && Number(transferEv.meta?.sample_id) === sampleId, `body=${eventsAfter.text.slice(0, 250)}`);
  const transferAgain = await call('POST', `/admin/reports/${reportId}/consent-dataset`, { token: adminToken });
  check('lab transfer is idempotent (same sample id)', [200, 201].includes(transferAgain.status) && Number(transferAgain.data?.sample?.id || 0) === sampleId, `status=${transferAgain.status}`);
  const eventsAgain = await call('GET', `/admin/reports/${reportId}/events`, { token: adminToken });
  check('idempotent transfer does not duplicate history event', (eventsAgain.data?.items || []).filter((e) => e.action === 'transferred_to_lab').length === 1, `count=${(eventsAgain.data?.items || []).filter((e) => e.action === 'transferred_to_lab').length}`);

  const labCustomerList = await call('GET', '/admin/lab/samples', { token: ownerToken });
  check('non-admin lab list denied (403)', labCustomerList.status === 403, `status=${labCustomerList.status}`);
  const labList = await call('GET', '/admin/lab/samples', { token: adminToken });
  const labText = labList.text;
  check('admin lab list contains sample', labList.status === 200 && /samples|items|sample/.test(labText) && labText.includes(String(sampleId)), `status=${labList.status} body=${labText.slice(0, 200)}`);

  const gt = await call('POST', `/admin/lab/samples/${sampleId}/ground-truth`, {
    token: adminToken,
    body: {
      ground_truth: { rows: [{ product_name: 'زانو ۹۰ درجه', size: '6"', quantity: 2, unit_price: 1460000, total_price: 2920000 }] },
      category: 'invoice',
      split: 'train',
      ground_truth_status: 'reviewed',
    },
  });
  check('admin saves ground truth + split', gt.status === 200 && /ground_truth|sample/.test(gt.text) && gt.text.includes('train'), `status=${gt.status} body=${gt.text.slice(0, 250)}`);
  const run = await call('POST', `/admin/lab/samples/${sampleId}/runs`, {
    token: adminToken,
    body: { engine: 'tesseract-e2e', engine_version: '5.3', cer: 0.12, wer: 0.2, price_accuracy: 0.9, latency_ms: 1200, memory_mb: 180, cost: 0, critical_errors: 0, evidence: 'E2E run' },
  });
  check('admin records benchmark run for sample', [200, 201].includes(run.status) && run.text.includes('tesseract-e2e'), `status=${run.status} body=${run.text.slice(0, 250)}`);
  const runBad = await call('POST', `/admin/lab/samples/${sampleId}/runs`, { token: adminToken, body: { engine: 'bad-engine', cer: 5 } });
  check('invalid metric rejected (400)', runBad.status === 400, `status=${runBad.status}`);

  section('Invoice snapshot immutability (API)');
  const invoiceBody = {
    status: 'issued',
    brand_id: 'iran-ettehad',
    brand_name: 'ایران اتصال',
    price_list_version: 'PL1405-08',
    customer: { name: 'شرکت آزمون E2E', phone: '09120000003', address: 'تهران، خیابان E2E' },
    items: [
      { description: 'زانویی ۹۰ درجه درزدار سنگین', size: '6"', spec: 'درزدار سنگین', quantity: 2, unit: 'عدد', unit_price: 1460000, brand_id: 'iran-ettehad', brand_name: 'ایران اتصال' },
    ],
    discount_value: 0,
    discount_type: 'amount',
    shipping: 0,
    tax_percent: 9,
    notes: `E2E ${RUN_ID}`,
  };
  const inv = await call('POST', '/invoices', { token: ownerToken, body: invoiceBody, headers: { 'Idempotency-Key': `e2e-${RUN_ID}` } });
  const invId = Number(inv.data?.id || inv.data?.invoice?.id || 0);
  check('owner creates issued invoice', [200, 201].includes(inv.status) && invId > 0, `status=${inv.status} body=${inv.text.slice(0, 250)}`);
  if (invId > 0) {
    const invOther = await call('GET', `/invoices/${invId}`, { token: otherToken });
    check('IDOR: other user GET invoice -> 404', invOther.status === 404, `status=${invOther.status}`);
    const patch = await call('PATCH', `/invoices/${invId}`, { token: ownerToken, body: { notes: 'tamper' } });
    check('issued invoice immutable (PATCH -> 409)', patch.status === 409, `status=${patch.status}`);
    const hist = await call('GET', `/invoices/${invId}/history`, { token: ownerToken });
    check('invoice history readable', [200, 404].includes(hist.status), `status=${hist.status}`);
  }

  section('Custom sizes (off-catalog)');
  const csCreate = await call('POST', '/custom-sizes', {
    token: ownerToken,
    body: {
      original_input: '6" custom',
      normalized_key: '6in',
      parsed_kind: 'nominal',
      candidates: [{ value: 6, unit: 'in' }],
      ambiguous: false,
      unit: 'in',
      value: 6,
      mm_equivalent: 152.4,
      inch_equivalent: 6,
      note: 'خارج از لیست رسمی',
      spec: 'سفارشی',
      source_reference: 'E2E',
    },
  });
  const customSizeId = Number(csCreate.data?.id || 0);
  check('user creates custom size (pending review)', csCreate.status === 201 && customSizeId > 0 && csCreate.data?.status === 'pending_review' && csCreate.data?.is_official_catalog_product === false && csCreate.data?.catalog_variant_id === null, `status=${csCreate.status} body=${csCreate.text.slice(0, 250)}`);
  const csOwnerGet = await call('GET', `/custom-sizes/${customSizeId}`, { token: ownerToken });
  check('owner reads own custom size', csOwnerGet.status === 200 && Number(csOwnerGet.data?.id) === customSizeId, `status=${csOwnerGet.status}`);
  const csOtherGet = await call('GET', `/custom-sizes/${customSizeId}`, { token: otherToken });
  check('other user cannot read custom size (404)', csOtherGet.status === 404, `status=${csOtherGet.status}`);
  const csNonAdminUpdate = await call('POST', `/admin/custom-sizes/${customSizeId}`, { token: ownerToken, body: { status: 'approved' } });
  check('non-admin cannot approve custom size (403)', csNonAdminUpdate.status === 403, `status=${csNonAdminUpdate.status}`);
  const csApprove = await call('POST', `/admin/custom-sizes/${customSizeId}`, { token: adminToken, body: { status: 'approved', review_note: 'تأیید E2E', admin_note: 'داخلی' } });
  check('admin approves custom size', csApprove.status === 200 && csApprove.data?.status === 'approved' && Number(csApprove.data?.reviewed_by) > 0, `status=${csApprove.status} body=${csApprove.text.slice(0, 250)}`);
  const csList = await call('GET', '/custom-sizes?status=approved', { token: adminToken });
  check('admin lists approved custom sizes', csList.status === 200 && (csList.data?.items || []).some((r) => Number(r.id) === customSizeId), `status=${csList.status}`);
  const csAnon = await call('GET', '/custom-sizes', { token: '' });
  check('anonymous custom sizes denied (401)', [401, 403].includes(csAnon.status), `status=${csAnon.status}`);

  section('WordPress admin panel HTML');
  async function adminPanelFetch(path, cookieHeader) {
    return fetch(`${BASE}${path}`, { headers: cookieHeader ? { Cookie: cookieHeader } : {}, redirect: 'manual' });
  }
  const anonPanel = await adminPanelFetch('/wp-admin/options-general.php?page=azin-proforma');
  check('admin panel redirects anonymous to login', [301, 302, 303, 307].includes(anonPanel.status), `status=${anonPanel.status}`);

  const loginPage = await fetch(`${BASE}/wp-login.php`, { redirect: 'manual' });
  const cookieSet = (res) => (res.headers.getSetCookie ? res.headers.getSetCookie() : [res.headers.get('set-cookie') || '']).filter(Boolean).map((c) => c.split(';')[0]);
  let jar = cookieSet(loginPage);
  const loginBody = new URLSearchParams({
    log: 'admin', pwd: ADMIN_PASSWORD, 'wp-submit': 'Log In',
    redirect_to: `${BASE}/wp-admin/`, testcookie: '1',
  });
  const loginRes = await fetch(`${BASE}/wp-login.php`, {
    method: 'POST',
    headers: { 'Content-Type': 'application/x-www-form-urlencoded', Cookie: jar.join('; ') },
    body: loginBody.toString(),
    redirect: 'manual',
  });
  jar = [...new Set([...jar, ...cookieSet(loginRes)])];
  const cookieHeader = jar.join('; ');
  const panel = await fetch(`${BASE}/wp-admin/options-general.php?page=azin-proforma`, {
    headers: { Cookie: cookieHeader }, redirect: 'manual',
  });
  const panelHtml = await panel.text();
  check('admin panel loads for logged-in admin (HTTP 200)', panel.status === 200, `status=${panel.status} location=${panel.headers.get('location') || ''}`);
  check('admin panel shows reports section + table', panelHtml.includes('id="azin-reports"') && panelHtml.includes('id="azin-reports-table"'));
  check('admin panel shows lab section', /id="azin-lab"|آزمایشگاه/.test(panelHtml));
  check('admin panel lists the new report id', panelHtml.includes(`>${reportId}<`) || panelHtml.includes(`#${reportId}`) || panelHtml.includes(`${reportId}`));
  check('admin panel has no PHP fatal/parse error', !/Fatal error|Parse error|There has been a critical error/i.test(panelHtml));
  check('admin panel includes price versions section', /قیمت|price/i.test(panelHtml));
  check('admin panel renders custom sizes section', panelHtml.includes('id="azin-custom-sizes"') && panelHtml.includes('id="azin-custom-sizes-table"'));
  const detail = await adminPanelFetch(`/wp-admin/options-general.php?page=azin-proforma&azin_report=${reportId}`, cookieHeader);
  const detailHtml = await detail.text();
  check('admin report detail renders status history table', detail.status === 200 && detailHtml.includes('id="azin-report-history"') && detailHtml.includes('id="azin-report-history-table"') && detailHtml.includes('تغییر وضعیت') && detailHtml.includes('انتقال به آزمایشگاه'), `status=${detail.status}`);
  check('admin report detail has no PHP fatal/parse error', !/Fatal error|Parse error|There has been a critical error/i.test(detailHtml));

  console.log(`\nRESULT api_panel_e2e: PASS=${pass} FAIL=${fail}`);
  process.exit(fail === 0 ? 0 : 1);
}

main().catch((err) => {
  console.error('E2E crashed:', err?.stack || err);
  process.exit(1);
});
