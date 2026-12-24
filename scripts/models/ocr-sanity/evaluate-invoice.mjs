#!/usr/bin/env node
/**
 * Evaluate OCR output for the synthetic Persian invoice (RTL, Tahoma).
 * Field-level sanity checklist — NOT a general WER/accuracy benchmark.
 *
 * Usage: node scripts/models/ocr-sanity/evaluate-invoice.mjs [tag ...]
 * Default tags: invoice-fas-psm3 invoice-fas-psm4 invoice-faseng-psm3 invoice-latin-faseng-psm3
 * Reads/writes <OCR_TEST_DIR>/out (default <repo>/../_work/ocr-test/out).
 */
import fs from 'node:fs';
import path from 'node:path';
import { fileURLToPath } from 'node:url';

const HERE = path.dirname(fileURLToPath(import.meta.url));
const REPO_ROOT = path.resolve(HERE, '..', '..', '..');
const TEST_DIR = path.resolve(process.env.OCR_TEST_DIR || path.join(REPO_ROOT, '..', '_work', 'ocr-test'));
const OUT = path.join(TEST_DIR, 'out');

const normalize = (s) => s
  .replace(/[\u200c\u200e\u200f\u202a-\u202e\u00ad\u200b]/g, '')
  .replace(/[يىئ]/g, 'ی').replace(/ك/g, 'ک').replace(/ة/g, 'ه').replace(/[أإآ]/g, 'ا')
  .replace(/[۰-۹]/g, (d) => String('۰۱۲۳۴۵۶۷۸۹'.indexOf(d)))
  .replace(/[٠-٩]/g, (d) => String('٠١٢٣٤٥٦٧٨٩'.indexOf(d)))
  .replace(/[ًٌٍَُِّْـ]/g, '')
  .replace(/[,\u060c،\u066c\u066b]/g, '')
  .toLowerCase();
const compact = (s) => normalize(s).replace(/\s+/g, '');
const compactDigits = (s) => normalize(s).replace(/[^0-9a-z/.-]/g, '');

const AMOUNTS = ['2650000', '10600000', '3900000', '7800000', '480000', '2880000', '1950000', '5850000', '27130000', '1130000', '2600000', '28600000'];
const CHECKLIST = [
  { field: 'brand', test: (c) => c.includes(compact('بازرگانی آذرین نیو پایپ ایران')) },
  { field: 'title', test: (c) => c.includes(compact('صورتحساب فروش')) },
  // In the rendered RTL header the hyphenated number is displayed visually as 0231-1405
  // (bidi reverses the two groups); that is the ground truth OCR must match here.
  { field: 'invoice_no', test: (c) => c.includes('0231-1405') },
  { field: 'date', test: (c) => c.includes('1405/02/22') },
  { field: 'economic_code', test: (c) => c.includes('4112345678') },
  { field: 'phone', test: (c) => c.includes('02188776655') },
  { field: 'buyer', test: (c) => c.includes(compact('شرکت تأسیسات مکانیکی پارس')) },
  { field: 'item_elbow', test: (c) => c.includes(compact('زانویی ۹۰ درجه ۶ اینچ درزدار')) },
  { field: 'item_tee', test: (c) => c.includes(compact('سه راهی ۶ اینچ مانیسمان')) },
  { field: 'item_cap', test: (c) => c.includes(compact('سردنده ۴ اینچ')) },
  { field: 'item_reducer', test: (c) => c.includes(compact('تبدیل ۶ اینچ به ۴ اینچ')) },
  { field: 'total_row1', test: (c) => c.includes(compact('جمع کل')) },
  { field: 'discount_label', test: (c) => c.includes(compact('تخفیف')) },
  { field: 'vat_label', test: (c) => c.includes(compact('مالیات بر ارزش افزوده')) },
  { field: 'payable_label', test: (c) => c.includes(compact('مبلغ قابل پرداخت')) },
  { field: 'footer_cash', test: (c) => c.includes(compact('فروش به صورت نقدی میباشد')) },
  { field: 'footer_system', test: (c) => c.includes(compact('این فاکتور به صورت سیستمی صادر شدهاست')) },
];

const runs = process.argv.slice(2).length ? process.argv.slice(2) : [
  'invoice-fas-psm3', 'invoice-fas-psm4', 'invoice-faseng-psm3', 'invoice-latin-faseng-psm3'];

const report = [];
for (const tag of runs) {
  const text = fs.readFileSync(path.join(OUT, `${tag}.txt`), 'utf8');
  const c = compact(text);
  const d = compactDigits(text);
  const checks = CHECKLIST.map((x) => ({ field: x.field, pass: x.test(c) }));
  const amounts = AMOUNTS.map((a) => ({ amount: a, found: d.includes(a) }));
  const metaFile = path.join(OUT, `${tag}.meta.json`);
  const meta = fs.existsSync(metaFile) ? JSON.parse(fs.readFileSync(metaFile, 'utf8')) : {};
  const row = {
    tag, langs: meta.langs, psm: meta.psm, confidence: meta.confidence, chars: meta.textLength ?? text.length,
    checklistPassed: checks.filter((x) => x.pass).length, checklistTotal: checks.length,
    amountsFound: amounts.filter((x) => x.found).length, amountsTotal: amounts.length,
    failedFields: checks.filter((x) => !x.pass).map((x) => x.field),
    missingAmounts: amounts.filter((x) => !x.found).map((x) => x.amount),
    checks, amounts,
  };
  report.push(row);
  console.log(`${tag}: fields ${row.checklistPassed}/${row.checklistTotal}, amounts ${row.amountsFound}/${row.amountsTotal}, conf=${row.confidence}, chars=${row.chars}`);
  console.log(`  failed: ${row.failedFields.join(', ') || '-'}`);
  console.log(`  missing amounts: ${row.missingAmounts.join(', ') || '-'}`);
}
fs.writeFileSync(path.join(OUT, 'invoice-evaluation.json'), JSON.stringify(report, null, 2), 'utf8');
console.log('wrote invoice-evaluation.json');
