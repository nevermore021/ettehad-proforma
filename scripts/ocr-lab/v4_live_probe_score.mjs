#!/usr/bin/env node
/**
 * Score the sanitized v4 live-gateway probe evidence against independent
 * ground truth. Deterministic field checks; no model calls.
 *
 * Usage: node scripts/ocr-lab/v4_live_probe_score.mjs
 * Writes docs/ocr/evidence/v4-live-gateway/scoring.json and prints a summary.
 *
 * These are production-prompt/schema live outputs on two synthetic documents
 * (one clean, one rotated/blurred/low-contrast). This is NOT real handwriting
 * accuracy. The degraded GT comes from docs/ocr/evidence/v3-adversarial/gt.
 */
import fs from 'node:fs';
import path from 'node:path';
import { fileURLToPath } from 'node:url';

const ROOT = path.resolve(path.dirname(fileURLToPath(import.meta.url)), '..', '..');
const EVIDENCE_DIR = path.join(ROOT, 'docs', 'ocr', 'evidence', 'v4-live-gateway');
const GT = {
  'synthetic-invoice': JSON.parse(
    fs.readFileSync(path.join(ROOT, 'scripts', 'ocr-lab', 'gt', 'v3', 'synthetic-invoice.gt.json'), 'utf8'),
  ),
  'hard-invoice': JSON.parse(
    fs.readFileSync(path.join(ROOT, 'docs', 'ocr', 'evidence', 'v3-adversarial', 'gt', 'hard-invoice.gt.json'), 'utf8'),
  ),
};

const PERSIAN_DIGITS = '۰۱۲۳۴۵۶۷۸۹';
const ARABIC_DIGITS = '٠١٢٣٤٥٦٧٨٩';
function latinDigits(value) {
  return String(value ?? '').replace(/[۰-۹٠-٩]/g, (ch) => {
    const p = PERSIAN_DIGITS.indexOf(ch);
    if (p >= 0) return String(p);
    const a = ARABIC_DIGITS.indexOf(ch);
    return a >= 0 ? String(a) : ch;
  });
}
function text(value) {
  return latinDigits(value)
    .replace(/[يى]/g, 'ی')
    .replace(/ك/g, 'ک')
    .replace(/[أإآ]/g, 'ا')
    .replace(/[\u200c\u200e\u200f]/g, ' ')
    .replace(/[،,؛;:.!?()\[\]{}«»"'«»-]/g, ' ')
    .replace(/\s+/g, ' ')
    .trim()
    .toLowerCase();
}
function digits(value) {
  return latinDigits(value).replace(/\D/g, '');
}
function eqText(a, b) {
  return text(a) === text(b);
}
function numberEq(a, b) {
  if ((a === null || a === undefined) && (b === null || b === undefined)) return true;
  return a !== null && a !== undefined && b !== null && b !== undefined && Number(a) === Number(b);
}
function sizeMatches(actual, expected, alternatives = []) {
  const options = [expected, ...(alternatives || [])].filter(Boolean);
  const actualDigits = digits(actual);
  for (const option of options) {
    if (eqText(actual, option)) return true;
    if (actualDigits && digits(option) === actualDigits) return true;
  }
  return false;
}

function gtFor(label, image) {
  if (label.includes('hard-degraded') || String(image || '').includes('hard-invoice')) {
    const raw = GT['hard-invoice'];
    return {
      kind: 'degraded-synthetic',
      brand: raw.brand,
      invoice_number: raw.invoice_number,
      invoice_alternatives: [raw.invoice_number],
      date: raw.date,
      customer_name: raw.customer_name,
      customer_phone: raw.customer_phone,
      customer_address: raw.customer_address,
      currency: raw.currency,
      items: raw.items,
      subtotal: raw.subtotal,
      discount: raw.discount,
      discount_type: raw.discount_type,
      tax_percent: raw.tax_percent,
      total: raw.total,
      payable: raw.payable,
    };
  }
  if (label.includes('synthetic-invoice') || String(image || '').includes('synthetic-invoice') || label.includes('gemini-requested')) {
    const raw = GT['synthetic-invoice'].expected;
    return {
      kind: 'clean-synthetic',
      brand: raw.brand,
      invoice_number: raw.invoice_number,
      invoice_alternatives: raw.invoice_number_alternatives || [raw.invoice_number],
      date: raw.date,
      customer_name: raw.customer_name,
      customer_phone: raw.customer_phone,
      customer_address: raw.customer_address,
      currency: raw.currency,
      items: raw.items,
      subtotal: raw.subtotal,
      discount: raw.discount,
      discount_type: null,
      tax_percent: 10,
      total: raw.payable,
      payable: raw.payable,
    };
  }
  return null;
}

function scoreRun(file) {
  const evidence = JSON.parse(fs.readFileSync(path.join(EVIDENCE_DIR, file), 'utf8'));
  const payload = evidence.response?.payload;
  const label = evidence.probe?.label || path.basename(file, '.json');
  const gt = gtFor(label, evidence.probe?.image);
  if (!payload || !gt) {
    return {
      file,
      label,
      scored: false,
      reason: !payload ? 'no successful payload' : 'no GT mapping',
    };
  }
  const r = payload.result;
  const gateway = payload.gateway || {};
  const checks = [];
  function check(field, ok, expected, actual) {
    checks.push({ field, ok: Boolean(ok), expected, actual });
  }
  check('seller_name', eqText(r.seller_name ?? r.brand, gt.brand), gt.brand, r.seller_name);
  check(
    'invoice_number',
    gt.invoice_alternatives.some((alt) => eqText(r.invoice_number, alt)),
    gt.invoice_alternatives,
    r.invoice_number,
  );
  check('date', eqText(r.date, gt.date), gt.date, r.date);
  check('customer_name', eqText(r.customer_name, gt.customer_name), gt.customer_name, r.customer_name);
  check('customer_phone', digits(r.customer_phone) === digits(gt.customer_phone), gt.customer_phone, r.customer_phone);
  check('customer_address', eqText(r.customer_address, gt.customer_address), gt.customer_address, r.customer_address);
  check('currency', String(r.currency || '').toUpperCase() === gt.currency, gt.currency, r.currency);
  check('subtotal', numberEq(r.subtotal, gt.subtotal), gt.subtotal, r.subtotal);
  check('discount', numberEq(r.discount, gt.discount), gt.discount, r.discount);
  check('tax_percent', numberEq(r.tax_percent, gt.tax_percent), gt.tax_percent, r.tax_percent);
  const expectedTaxAmount = Math.round(((gt.subtotal - (gt.discount || 0)) * gt.tax_percent) / 100);
  const actualTaxAmount =
    r.subtotal !== null && r.subtotal !== undefined && r.tax_percent !== null && r.tax_percent !== undefined
      ? Math.round(((Number(r.subtotal) - Number(r.discount || 0)) * Number(r.tax_percent)) / 100)
      : null;
  check('tax_amount_consistent', actualTaxAmount !== null && numberEq(actualTaxAmount, expectedTaxAmount), expectedTaxAmount, actualTaxAmount);
  check('total', numberEq(r.total, gt.total), gt.total, r.total);
  check('payable', numberEq(r.payable, gt.payable), gt.payable, r.payable);

  const actualItems = Array.isArray(r.items) ? r.items : [];
  check('items.count', actualItems.length === gt.items.length, gt.items.length, actualItems.length);
  const rowScores = [];
  const rowFields = ['code', 'description', 'size', 'quantity', 'unit', 'unit_price', 'total'];
  const rowChecks = {};
  for (const f of rowFields) rowChecks[f] = { pass: 0, total: 0 };
  for (let i = 0; i < gt.items.length; i += 1) {
    const exp = gt.items[i];
    const act = actualItems[i];
    const row = [];
    if (!act) {
      for (const f of rowFields) {
        rowChecks[f].total += 1;
        row.push({ field: `items[${i}].${f}`, ok: false, expected: exp[f] ?? exp.code ?? null, actual: null });
      }
      rowScores.push({ row: i + 1, allCorrect: false, checks: row });
      continue;
    }
    const expectedCode = exp.code ?? exp.product_code ?? null;
    const actualCode = act.product_code ?? act.code ?? null;
    const codeOk =
      expectedCode === null
        ? actualCode === null || String(actualCode).trim() === ''
        : String(actualCode ?? '').trim().toUpperCase() === String(expectedCode).trim().toUpperCase();
    const descriptionOk = eqText(act.raw_name ?? act.description, exp.description) || eqText(act.description, exp.description);
    const sizeOk = sizeMatches(act.size, exp.size, exp.size_alternatives);
    const quantityOk = numberEq(act.quantity, exp.quantity);
    const unitOk = eqText(act.unit, exp.unit);
    const unitPriceOk = numberEq(act.unit_price, exp.unit_price);
    const totalOk = numberEq(act.total, exp.total);
    const verdicts = {
      code: codeOk,
      description: descriptionOk,
      size: sizeOk,
      quantity: quantityOk,
      unit: unitOk,
      unit_price: unitPriceOk,
      total: totalOk,
    };
    for (const f of rowFields) {
      rowChecks[f].total += 1;
      if (verdicts[f]) rowChecks[f].pass += 1;
      row.push({
        field: `items[${i}].${f}`,
        ok: verdicts[f],
        expected: f === 'code' ? expectedCode : exp[f],
        actual:
          f === 'code'
            ? actualCode
            : f === 'description'
              ? act.raw_name ?? act.description
              : act[f] ?? null,
      });
    }
    rowScores.push({ row: i + 1, allCorrect: row.every((x) => x.ok), checks: row });
  }
  const flatChecks = checks.concat(rowScores.flatMap((row) => row.checks));
  const passed = flatChecks.filter((c) => c.ok).length;
  const failed = flatChecks.filter((c) => !c.ok);
  const rowsAllCorrect = rowScores.filter((row) => row.allCorrect).length;
  return {
    file,
    label,
    scored: true,
    image: evidence.probe?.image || null,
    gt_kind: gt.kind,
    model: payload.model,
    requested_model: payload.requested_model,
    used_model: gateway.used_model,
    fallback_used: gateway.fallback_used,
    attempts: (gateway.attempts || []).map((a) => ({
      model: a.model,
      status: a.status,
      http_status: a.http_status,
      latency_ms: a.latency_ms,
    })),
    verification: gateway.verification || null,
    latency_ms: payload.latency_ms,
    usage: payload.usage || null,
    top_level_fields: { passed: checks.filter((c) => c.ok).length, total: checks.length, failed: checks.filter((c) => !c.ok) },
    rows: {
      all_correct: rowsAllCorrect,
      total: gt.items.length,
      field_accuracy: Object.fromEntries(
        Object.entries(rowChecks).map(([f, v]) => [f, { pass: v.pass, total: v.total }]),
      ),
      detail: rowScores,
    },
    total_checks: flatChecks.length,
    passed_checks: passed,
    field_accuracy_pct: Number(((passed / flatChecks.length) * 100).toFixed(2)),
    all_rows_correct: rowsAllCorrect,
    failed_checks: failed,
    notes: {
      ambiguity: 'Rows 3 and 4 are intentionally identical in the degraded document; preserving both is correct.',
      verification: 'A verifier disagreement flags review but does not change primary values. A verifier can itself be wrong (degraded run: primary phone matched GT, Gemini verifier differed).',
    },
  };
}

const files = fs
  .readdirSync(EVIDENCE_DIR)
  .filter((f) => f.endsWith('.json') && f !== 'scoring.json')
  .sort();
const runs = files.map(scoreRun);
const result = {
  schema: 'v4-live-gateway-scoring/1',
  generated_at: new Date().toISOString(),
  source_dir: 'docs/ocr/evidence/v4-live-gateway',
  limitation:
    'Production-prompt/schema live outputs on two SYNTHETIC documents (clean + degraded). Not real handwritten invoices; no accuracy claim for real bills.',
  runs,
};
fs.writeFileSync(path.join(EVIDENCE_DIR, 'scoring.json'), `${JSON.stringify(result, null, 2)}\n`);
console.log(`Wrote ${path.relative(ROOT, path.join(EVIDENCE_DIR, 'scoring.json'))}`);
for (const run of runs) {
  if (!run.scored) {
    console.log(`- ${run.label}: NOT SCORED (${run.reason})`);
    continue;
  }
  console.log(
    `- ${run.label}: model=${run.model} fallback=${run.fallback_used} verification=${run.verification?.status} ` +
      `fields=${run.passed_checks}/${run.total_checks} (${run.field_accuracy_pct}%) rowsAllCorrect=${run.all_rows_correct}/${run.rows.total} ` +
      `latency=${run.latency_ms}ms failed=[${run.failed_checks.map((c) => c.field).join(', ')}]`,
  );
}
