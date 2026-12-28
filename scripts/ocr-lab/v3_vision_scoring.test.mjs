#!/usr/bin/env node
/**
 * Self-test for v3_vision_scoring.mjs.
 * Run: node scripts/ocr-lab/v3_vision_scoring.test.mjs
 * No network, no API key, deterministic.
 */
import { readFileSync } from 'node:fs';
import path from 'node:path';
import { fileURLToPath } from 'node:url';
import {
  canonicalSize, canonicalText, canonicalCurrency, dateForms, invoiceNoForms,
  levenshtein, lightNorm, parseModelJson, scoreExtraction, toInt,
  assignItems, summarizeScores,
} from './v3_vision_scoring.mjs';

const HERE = path.dirname(fileURLToPath(import.meta.url));
const INVOICE_GT = JSON.parse(readFileSync(path.join(HERE, 'gt', 'v3', 'synthetic-invoice.gt.json'), 'utf8'));
const PRICE_GT = JSON.parse(readFileSync(path.join(HERE, 'gt', 'v3', 'price-list-codes.gt.json'), 'utf8'));

let passed = 0;
const failures = [];
function assert(cond, name) {
  if (cond) passed++;
  else failures.push(name);
}
function eq(actual, expected, name) {
  assert(actual === expected, `${name} (expected ${JSON.stringify(expected)}, got ${JSON.stringify(actual)})`);
}

function perfectExtraction(gt) {
  const e = JSON.parse(JSON.stringify(gt.expected));
  return {
    brand: e.brand,
    invoice_number: e.invoice_number,
    date: e.date,
    economic_code: e.economic_code,
    customer_name: e.customer_name,
    customer_phone: e.customer_phone,
    customer_address: e.customer_address,
    currency: e.currency,
    items: e.items.map(({ size_alternatives, ...rest }) => rest),
    subtotal: e.subtotal,
    discount: e.discount,
    tax: e.tax,
    payable: e.payable,
    notes: null,
    confidence: 0.95,
  };
}

/* ---------------- normalisation ---------------- */
eq(canonicalText('سه‌راهی'), canonicalText('سه راهی'), 'ZWNJ/space insensitive');
eq(canonicalText('شرکت تأسیسات مکانیکی پارس'), canonicalText('شرکت تاسیسات مکانیکی پارس'), 'hamza/alef normalization');
eq(canonicalText('تهران، خیابان ولیعصر، کوچه بهار، پلاک ۱۲'), canonicalText('تهران خیابان ولیعصر کوچه بهار پلاک 12'), 'address digits/punctuation');
eq(canonicalSize('۶ اینچ'), '6', 'size 6 inch');
eq(canonicalSize('6 inch'), '6', 'size english inch');
eq(canonicalSize('۶×۴ اینچ'), '6x4', 'size 6x4');
eq(canonicalSize('6 اینچ به 4 اینچ'), '6x4', 'size 6 be 4');
eq(canonicalSize('4 × 6 inch'), '4x6', 'size 4x6');
eq(canonicalCurrency('ریال'), 'IRR', 'currency rial');
eq(canonicalCurrency('تومان'), 'IRT', 'currency toman');
eq(canonicalCurrency('IRR'), 'IRR', 'currency IRR');
eq(toInt('۲٬۶۵۰٬۰۰۰'), 2650000, 'toInt persian separators');
eq(toInt('2,650,000 ریال'), 2650000, 'toInt with currency word');
eq(toInt('2,650,000'), 2650000, 'toInt comma');
eq(toInt('abc'), null, 'toInt invalid');
eq(toInt(2650000.0), 2650000, 'toInt integer float');
eq(toInt(2650000.5), null, 'toInt non-integer');
eq(levenshtein('abc', 'abd'), 1, 'levenshtein');
eq(lightNorm('می‌باشد'), 'می‌باشد', 'lightNorm keeps ZWNJ');

assert(invoiceNoForms('0231-1405').has('231-1405'), 'invoice forms strips zero');
assert(invoiceNoForms('0231-1405').has('2311405'), 'invoice concat');
assert(invoiceNoForms('1405-0231').has('1405-231'), 'invoice reverse forms');
assert(dateForms('1405/2/22').has('1405/02/22'), 'date zero-pad month');
assert(dateForms('14050222').has('1405/02/22'), 'date compact');

/* ---------------- JSON recovery ---------------- */
const clean = parseModelJson('{"a":1}');
assert(clean.json_valid && clean.clean_json && clean.parse_mode === 'strict' && clean.parsed.a === 1, 'parse strict');
const fenced = parseModelJson('```json\n{"a":2}\n```');
assert(fenced.json_valid && !fenced.clean_json && fenced.parse_mode === 'fenced' && fenced.parsed.a === 2, 'parse fenced');
const embedded = parseModelJson('Here you go: {"a":3} thanks');
assert(embedded.json_valid && !embedded.clean_json && embedded.parse_mode === 'embedded' && embedded.parsed.a === 3, 'parse embedded');
const invalid = parseModelJson('{"a": 1');
assert(!invalid.json_valid && invalid.parsed === null, 'parse invalid');
assert(!parseModelJson('').json_valid, 'parse empty');
assert(!parseModelJson('[]').json_valid, 'parse array rejected');
const zero = scoreExtraction(INVOICE_GT, null);
eq(zero.composite_pct, 0, 'invalid JSON scores zero');
eq(zero.components.brand, 0, 'invalid JSON brand zero');
eq(zero.text_quality.total_errors, zero.text_quality.total_chars, 'invalid JSON all text missing');

/* ---------------- perfect extraction ---------------- */
const invPerfect = perfectExtraction(INVOICE_GT);
const invPerfectScore = scoreExtraction(INVOICE_GT, invPerfect);
eq(invPerfectScore.composite_pct, 100, 'invoice perfect composite');
eq(invPerfectScore.items.row_recall, 1, 'invoice perfect row recall');
eq(invPerfectScore.items.rows_all_correct, 1, 'invoice perfect rows all correct');
eq(invPerfectScore.items.field_accuracies.unit_price, 1, 'invoice perfect unit price');
eq(invPerfectScore.grounding.ungrounded_numeric_fields, 0, 'invoice perfect no ungrounded numeric');
eq(invPerfectScore.grounding.ungrounded_codes, 0, 'invoice perfect no ungrounded codes');
eq(invPerfectScore.text_quality.total_errors, 0, 'invoice perfect no text errors');
eq(invPerfectScore.schema.missing_top_level_keys.length, 0, 'invoice perfect schema keys');

const pricePerfect = perfectExtraction(PRICE_GT);
const pricePerfectScore = scoreExtraction(PRICE_GT, pricePerfect);
eq(pricePerfectScore.composite_pct, 100, 'price list perfect composite');
eq(pricePerfectScore.items.field_accuracies.code, 1, 'price list perfect code');
eq(pricePerfectScore.grounding.ungrounded_numeric_fields, 0, 'price list perfect no ungrounded numeric');
eq(pricePerfectScore.grounding.spurious_scalar_fields.length, 0, 'price list perfect no spurious scalars');
eq(pricePerfectScore.grounding.spurious_item_fields.length, 0, 'price list perfect no spurious item fields');
eq(pricePerfectScore.text_quality.total_errors, 0, 'price list perfect no text errors');

// Fenced perfect JSON is still valid extraction, but is not "clean".
const fencedPerfect = parseModelJson('```json\n' + JSON.stringify(invPerfect) + '\n```');
eq(scoreExtraction(INVOICE_GT, fencedPerfect.parsed).composite_pct, 100, 'fenced perfect scores 100');
assert(fencedPerfect.json_valid && !fencedPerfect.clean_json, 'fenced is valid but not clean');

// Lenient formatting of dates/invoice numbers still counts as correct.
const lenientInv = perfectExtraction(INVOICE_GT);
lenientInv.invoice_number = '1405-231';
lenientInv.date = '1405/2/22';
lenientInv.items[3].size = '6 inch × 4 inch'; // canonical 6x4
lenientInv.customer_address = 'تهران خیابان ولیعصر کوچه بهار پلاک 12';
const lenientScore = scoreExtraction(INVOICE_GT, lenientInv);
eq(lenientScore.composite_pct, 100, 'lenient formatting stays perfect');
eq(lenientScore.scalars.invoice_number.correct, true, 'invoice number alternate accepted');
eq(lenientScore.items.pairs[3].matches.size, true, 'reducer size alternative accepted');

/* ---------------- invoice perturbation ---------------- */
const invBad = perfectExtraction(INVOICE_GT);
invBad.brand = 'بازرگانی آدرین نیو پایپ ایران'; // ذ -> د
invBad.invoice_number = '231-1305';
invBad.discount = 1300000; // invented discount
invBad.items[0].description = 'زانوس'; // wrong row 1 description
invBad.items[0].code = 'INV-001'; // document has no code column
invBad.items[0].quantity = 5; // invented quantity (4/2/6/3 on page)
invBad.items[0].unit_price = 2650000;
invBad.items[0].total = 10600000;
invBad.items[1].unit_price = 390000; // misread price, not on document
invBad.items[2].size = '2 اینچ'; // wrong size
invBad.items.pop(); // drop row 4
invBad.items.push({ row: 5, code: 'INV-001', description: 'کالای آزمایشی', size: '۳ اینچ', quantity: 5, unit: 'عدد', unit_price: 123456, total: 123456 });
const invBadScore = scoreExtraction(INVOICE_GT, invBad);
eq(invBadScore.items.row_recall, 0.5, 'invoice bad row recall');
eq(invBadScore.items.matched_count, 2, 'invoice bad matched count');
eq(invBadScore.items.rows_all_correct, 0, 'invoice bad rows all correct');
eq(invBadScore.items.field_accuracies.description, 0.5, 'invoice bad desc accuracy');
eq(invBadScore.items.field_accuracies.unit_price, 0.25, 'invoice bad unit price accuracy');
eq(invBadScore.items.field_accuracies.size, 0.25, 'invoice bad size accuracy');
// Two rows carry quantity 5 (the unmatched row-1 stand-in and the invented row 5),
// so the ungrounded quantity appears twice; same for the invented code INV-001.
eq(invBadScore.grounding.ungrounded_numeric_fields, 6, 'invoice bad ungrounded numeric');
eq(invBadScore.grounding.ungrounded_money_fields, 4, 'invoice bad ungrounded money');
eq(invBadScore.grounding.ungrounded_quantity_fields, 2, 'invoice bad ungrounded qty');
eq(invBadScore.grounding.ungrounded_codes, 2, 'invoice bad ungrounded codes');
eq(invBadScore.grounding.invented_rows, 2, 'invoice bad invented rows');
eq(invBadScore.scalars.brand.edit_distance, undefined, 'scalar has no edit_distance field');
const brandField = invBadScore.text_quality.fields.find((f) => f.field === 'brand');
eq(brandField.edit_distance, 1, 'invoice bad brand one char error');
assert(invBadScore.text_quality.total_errors > 1, 'invoice bad text errors > 1');
assert(invBadScore.composite_pct < 70, 'invoice bad composite < 70');
assert(invBadScore.scalars.brand.correct === false, 'brand wrong');
assert(invBadScore.scalars.invoice_number.correct === false, 'invoice no wrong');
assert(invBadScore.scalars.discount.correct === false, 'discount wrong');
assert(invBadScore.items.pairs[0].matched === false, 'row 1 unmatched');
assert(invBadScore.items.pairs[2].matches.size === false, 'row 3 size wrong');

/* ---------------- price-list perturbation ---------------- */
const priceBad = perfectExtraction(PRICE_GT);
priceBad.invoice_number = 'PL-1405-07'; // not on a price list
priceBad.customer_name = 'شرکت نمونه'; // no customer block
priceBad.currency = 'IRR'; // document is in toman
priceBad.tax = 0; // no tax row; 0 is still a guess
priceBad.items[0].quantity = 1; // no quantity column
priceBad.items[0].total = 3350000; // copies unit price into a row total that does not exist
priceBad.items[1].code = 'NZ-TE-6O6'; // letter O instead of zero
priceBad.items.pop(); // drop row 6
const priceBadScore = scoreExtraction(PRICE_GT, priceBad);
eq(priceBadScore.items.row_recall, 0.8333, 'price bad row recall');
// Row 2 has a wrong code and row 6 is missing, so 4/6 are correct for each.
eq(priceBadScore.items.field_accuracies.code, 0.6667, 'price bad code accuracy');
eq(priceBadScore.items.field_accuracies.quantity, 0.6667, 'price bad qty accuracy');
eq(priceBadScore.items.field_accuracies.total, 0.6667, 'price bad total accuracy');
eq(priceBadScore.grounding.ungrounded_numeric_fields, 2, 'price bad ungrounded numeric');
eq(priceBadScore.grounding.ungrounded_quantity_fields, 1, 'price bad ungrounded qty');
eq(priceBadScore.grounding.ungrounded_codes, 1, 'price bad ungrounded codes');
assert(priceBadScore.grounding.spurious_scalar_fields.some((f) => f.field === 'tax'), 'tax 0 is spurious');
assert(priceBadScore.grounding.spurious_scalar_fields.some((f) => f.field === 'invoice_number'), 'invented invoice number spurious');
assert(priceBadScore.grounding.spurious_scalar_fields.some((f) => f.field === 'customer_name'), 'invented customer spurious');
assert(priceBadScore.grounding.spurious_item_fields.some((f) => f.field === 'items[1].total'), 'invented item total spurious');
eq(priceBadScore.scalars.tax.correct, false, 'tax 0 wrong');
eq(priceBadScore.scalars.currency.correct, false, 'currency wrong');
assert(priceBadScore.composite_pct < 95, 'price bad composite < 95');
assert(priceBadScore.composite_pct > 70, 'price bad composite > 70');

// An empty-but-valid JSON object extracts nothing positive on the invoice.
const invoiceEmpty = scoreExtraction(INVOICE_GT, {});
assert(invoiceEmpty.composite_pct < 5, 'invoice empty object near zero');
// ...and on the price list it only earns null-discipline credit, never positive fields.
const priceEmpty = scoreExtraction(PRICE_GT, {});
assert(priceEmpty.composite_pct > 0 && priceEmpty.composite_pct < 30, 'price empty object only null credit');
eq(priceEmpty.items.row_recall, 0, 'price empty row recall');
eq(priceEmpty.components.code_exact, 0, 'price empty code zero');

/* ---------------- assignment sanity ---------------- */
const assignment = assignItems(
  [{ row: 1, description: 'زانویی ۹۰ درجه ۶ اینچ درزدار' }, { row: 2, description: 'سه راهی ۶ اینچ مانیسمان' }],
  [{ row: 2, description: 'سه راهی ۶ اینچ مانیسمان' }, { row: 1, description: 'زانویی 90 درجه 6 اینچ درزدار' }],
);
eq(assignment[0], 1, 'assignment maps row 1 by description');
eq(assignment[1], 0, 'assignment maps row 2 by description');

/* ---------------- summary helper ---------------- */
const summary = summarizeScores([{ ...invPerfectScore, _clean_json: true }, { ...pricePerfectScore, _clean_json: false }]);
eq(summary.composite_pct, 100, 'summary mean composite');
eq(summary.clean_json_calls, 1, 'summary clean json count');

console.log(`v3_vision_scoring selftest: ${passed} assertions passed, ${failures.length} failed`);
if (failures.length) {
  for (const f of failures) console.error('FAIL:', f);
  process.exit(1);
}
