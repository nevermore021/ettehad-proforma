#!/usr/bin/env node
/**
 * Deterministic scoring for the V3 vision-model benchmark.
 *
 * This module is intentionally dependency-free and side-effect-free so the
 * same model response always produces exactly the same score. It is imported
 * by v3_vision_benchmark.mjs and v3_vision_scoring.test.mjs.
 *
 * Design notes
 * ------------
 * - Everything is scored against the structured GT in
 *   scripts/ocr-lab/gt/v3/*.gt.json (derived from HTML, never from model output).
 * - Text comparisons are lenient about presentation only: Persian/Arabic digits,
 *   Arabic vs Persian letter variants, spaces, ZWNJ and punctuation are
 *   normalised away for exact-match scoring. A separate Levenshtein metric on
 *   lightly normalised text reports genuine character errors.
 * - Numbers are compared after removing Persian/Arabic digits and separators.
 *   Money is NEVER converted between rial and toman; amounts must be printed
 *   values, and currency is scored separately.
 * - A missing/unreadable value must be null, not 0 or a guess. Values in fields
 *   that the document does not contain are "ungrounded" (hallucinated).
 * - If the JSON cannot be parsed, the call scores zero everywhere (valid JSON
 *   is a precondition for extraction, not something nulls can bypass).
 */
import { createHash } from 'node:crypto';

export const SCORING_VERSION = '1.0.0';

export const WEIGHTS = Object.freeze({
  // Item table (0.66)
  row_recall: 0.14,
  rows_all_correct: 0.08,
  description_exact: 0.08,
  code_exact: 0.10,
  size_exact: 0.05,
  quantity_exact: 0.05,
  unit_exact: 0.03,
  unit_price_exact: 0.08,
  total_exact: 0.05,
  // Documents totals (0.10)
  subtotal: 0.025,
  discount: 0.025,
  tax: 0.025,
  payable: 0.025,
  // Header / customer fields (0.24)
  brand: 0.05,
  invoice_number: 0.04,
  date: 0.04,
  customer_name: 0.03,
  customer_phone: 0.03,
  customer_address: 0.03,
  economic_code: 0.01,
  currency: 0.01,
});

export const ITEM_FIELDS = ['row', 'code', 'description', 'size', 'quantity', 'unit', 'unit_price', 'total'];
export const SCALAR_FIELDS = [
  'brand', 'invoice_number', 'date', 'economic_code', 'customer_name',
  'customer_address', 'customer_phone', 'currency',
  'subtotal', 'discount', 'tax', 'payable',
];
export const TOP_LEVEL_EXPECTED = [...SCALAR_FIELDS.slice(0, 8), 'items', ...SCALAR_FIELDS.slice(8)];
export const TOP_LEVEL_OPTIONAL = ['notes', 'confidence'];

const MATCH_DESC_THRESHOLD = 0.5;
const ROW_MATCH_BONUS = 0.15;
const INCH_WORDS = /اینچ|inch(?:es)?|in\b/gi;

function round(n, digits = 4) {
  const f = 10 ** digits;
  return Math.round((Number(n) + Number.EPSILON) * f) / f;
}

/* ------------------------------------------------------------------ */
/* Normalisation                                                       */
/* ------------------------------------------------------------------ */

const PERSIAN_DIGITS = '۰۱۲۳۴۵۶۷۸۹';
const ARABIC_DIGITS = '٠١٢٣٤٥٦٧٨٩';

/** Convert Persian (۰-۹) and Arabic-Indic (٠-٩) digits to ASCII digits. */
export function normalizeDigits(value) {
  if (value === null || value === undefined) return '';
  let s = String(value);
  for (let i = 0; i < 10; i++) {
    s = s.split(PERSIAN_DIGITS[i]).join(String(i)).split(ARABIC_DIGITS[i]).join(String(i));
  }
  return s;
}

function unifyPersianLetters(s) {
  return s
    .replace(/[\u064A\u06CC]/g, 'ی') // Arabic yeh / Farsi yeh
    .replace(/[\u0643\u06A9]/g, 'ک') // Arabic kaf / keheh
    .replace(/[\u0623\u0625\u0622\u0671]/g, 'ا')
    .replace(/\u0629/g, 'ه')
    .replace(/\u0624/g, 'و')
    .replace(/\u0626/g, 'ی');
}

/**
 * Light normalisation used ONLY for the character-error metric: unify digits
 * and Arabic/Persian letter variants, drop diacritics and punctuation, keep
 * spaces and ZWNJ so real writing errors (missing ZWNJ, wrong letters) show up.
 */
export function lightNorm(value) {
  if (value === null || value === undefined) return '';
  let s = normalizeDigits(String(value)).normalize('NFKC');
  s = unifyPersianLetters(s);
  s = s.replace(/[\u064B-\u065F\u0670\u06D6-\u06ED]/g, '');
  s = s.replace(/[\u00A0\u2000-\u200B\u202F\u205F\u3000]/g, ' ');
  s = s.replace(/[.,;:!?()\[\]{}«»"'“”‘’،؛؟\/\\|_\-–—+=<>%٪٬,]/g, ' ');
  return s.replace(/\s+/g, ' ').trim();
}

/** Exact-match canonical form for Persian text: letters/digits only, no spaces. */
export function canonicalText(value) {
  if (value === null || value === undefined) return '';
  const s = lightNorm(value).toLowerCase();
  return s.replace(/[^\p{L}\p{N}]+/gu, '');
}

/**
 * Canonical size: reduce "۶ اینچ" / "6 inch" / "6in" to "6"; "۶×۴ اینچ" and
 * "۶ اینچ به ۴ اینچ" both reduce to "6x4". Unit words are presentation only.
 */
export function canonicalSize(value) {
  if (value === null || value === undefined) return '';
  let s = normalizeDigits(String(value)).normalize('NFKC').toLowerCase();
  s = unifyPersianLetters(s);
  s = s.replace(/[×xX*✕✖]/g, 'x');
  s = s.replace(INCH_WORDS, ' ');
  s = s.replace(/(\d)\s*(?:به|در)\s*(\d)/g, '$1x$2');
  s = s.replace(/[^\p{L}\p{N}x]+/gu, '');
  return s;
}

/** Product code: uppercase alphanumerics only (dashes/spaces are presentation). */
export function canonicalCode(value) {
  if (value === null || value === undefined) return '';
  let s = normalizeDigits(String(value)).normalize('NFKC').toUpperCase();
  s = unifyPersianLetters(s);
  return s.replace(/[^A-Z0-9\u0600-\u06FF]+/g, '');
}

/** Accepted forms of an invoice number; tolerates RTL visual order and zero padding. */
export function invoiceNoForms(value) {
  const digits = normalizeDigits(String(value ?? ''));
  const groups = digits.split(/[^\d]+/).filter(Boolean).map((g) => g.replace(/^0+(?=\d)/, ''));
  const forms = new Set();
  if (groups.length) {
    forms.add(groups.join('-'));
    forms.add(groups.join(''));
  }
  return forms;
}

/** Accepted forms of a Gregorian/Jalali date, padding month/day and ignoring separators. */
export function dateForms(value) {
  const digits = normalizeDigits(String(value ?? '')).trim();
  const groups = digits.split(/[^\d]+/).filter(Boolean);
  const forms = new Set();
  if (groups.length === 3 && groups[0].length === 4) {
    forms.add(`${groups[0]}/${groups[1].padStart(2, '0')}/${groups[2].padStart(2, '0')}`);
  } else if (groups.length === 1 && groups[0].length === 8) {
    forms.add(`${groups[0].slice(0, 4)}/${groups[0].slice(4, 6)}/${groups[0].slice(6, 8)}`);
  }
  const joined = groups.join('');
  if (joined) forms.add(joined);
  return forms;
}

export function canonicalCurrency(value) {
  if (value === null || value === undefined) return '';
  const s = normalizeDigits(String(value)).trim().toLowerCase();
  if (['irr', 'rial', 'ریال', 'ريال'].includes(s)) return 'IRR';
  if (['irt', 'toman', 'tomans', 'تومان'].includes(s)) return 'IRT';
  if (/ریال|ريال|\birr\b|\brial\b/.test(s)) return 'IRR';
  if (/تومان|\birt\b|\btoman/.test(s)) return 'IRT';
  return s.toUpperCase();
}

/**
 * Parse a possibly stringified integer. Accepts "2,650,000", "۲٬۶۵۰٬۰۰۰",
 * "2,650,000 ریال", "2,650,000 تومان" and integer-valued JSON numbers.
 * Returns null when the value cannot be interpreted as an integer.
 */
export function toInt(value) {
  if (value === null || value === undefined) return null;
  if (typeof value === 'number') {
    if (!Number.isFinite(value)) return null;
    if (Number.isInteger(value)) return value;
    if (Math.abs(value - Math.round(value)) < 1e-6) return Math.round(value);
    return null;
  }
  if (typeof value !== 'string') return null;
  let s = normalizeDigits(value).trim();
  if (!s) return null;
  s = s.replace(/[٬,，\s\u00A0]/g, '');
  s = s.replace(/(ریال|تومان|iranian rial|rial|toman|irt|irr)/gi, '').trim();
  if (/^-?\d+$/.test(s)) return Number.parseInt(s, 10);
  if (/^-?\d+\.0+$/.test(s)) return Number.parseInt(s.split('.')[0], 10);
  return null;
}

export function isNullish(v) {
  return v === null || v === undefined || (typeof v === 'string' && v.trim() === '');
}

function textValue(v) {
  if (isNullish(v)) return null;
  if (typeof v === 'string') return v.trim();
  if (typeof v === 'number' && Number.isFinite(v)) return String(v);
  return null;
}

/* ------------------------------------------------------------------ */
/* String distance                                                     */
/* ------------------------------------------------------------------ */

export function levenshtein(a, b) {
  const s = String(a ?? '');
  const t = String(b ?? '');
  if (s === t) return 0;
  if (!s.length) return t.length;
  if (!t.length) return s.length;
  let prev = Array.from({ length: t.length + 1 }, (_, j) => j);
  for (let i = 1; i <= s.length; i++) {
    const cur = [i];
    for (let j = 1; j <= t.length; j++) {
      cur[j] = Math.min(
        prev[j] + 1,
        cur[j - 1] + 1,
        prev[j - 1] + (s[i - 1] === t[j - 1] ? 0 : 1),
      );
    }
    prev = cur;
  }
  return prev[t.length];
}

export function textSimilarity(expected, actual) {
  const e = canonicalText(expected);
  const a = canonicalText(actual);
  if (!e && !a) return 1;
  if (!e || !a) return 0;
  return 1 - levenshtein(e, a) / Math.max(e.length, a.length);
}

/* ------------------------------------------------------------------ */
/* JSON recovery                                                       */
/* ------------------------------------------------------------------ */

/**
 * Parse the assistant content as one JSON object.
 * clean_json=true only when the raw trimmed content parses with no wrapper.
 */
export function parseModelJson(content) {
  const info = {
    clean_json: false,
    parse_mode: 'invalid',
    json_valid: false,
    error: null,
    content_chars: typeof content === 'string' ? content.length : 0,
    replacement_chars: 0,
  };
  if (typeof content !== 'string') {
    info.error = 'assistant content is not a string';
    return { parsed: null, ...info };
  }
  info.replacement_chars = (content.match(/\uFFFD/g) || []).length;
  const text = content.replace(/^\uFEFF/, '').trim();
  if (!text) {
    info.error = 'empty content';
    return { parsed: null, ...info };
  }
  const tryParseObject = (s) => {
    try {
      const v = JSON.parse(s);
      if (v && typeof v === 'object' && !Array.isArray(v)) return v;
    } catch { /* ignore */ }
    return null;
  };
  let parsed = tryParseObject(text);
  if (parsed) {
    info.clean_json = true;
    info.parse_mode = 'strict';
    info.json_valid = true;
    return { parsed, ...info };
  }
  const fenced = text.match(/^```[a-zA-Z0-9_-]*\s*([\s\S]*?)\s*```$/);
  if (fenced) {
    parsed = tryParseObject(fenced[1].trim());
    if (parsed) {
      info.parse_mode = 'fenced';
      info.json_valid = true;
      return { parsed, ...info };
    }
  }
  const start = text.indexOf('{');
  const end = text.lastIndexOf('}');
  if (start >= 0 && end > start) {
    parsed = tryParseObject(text.slice(start, end + 1));
    if (parsed) {
      info.parse_mode = 'embedded';
      info.json_valid = true;
      return { parsed, ...info };
    }
  }
  info.error = 'content is not a parseable JSON object';
  return { parsed: null, ...info };
}

/* ------------------------------------------------------------------ */
/* Field comparison helpers                                            */
/* ------------------------------------------------------------------ */

function compareTextField(expected, actualRaw) {
  const actual = textValue(actualRaw);
  if (expected === null || expected === undefined) {
    return { expected: null, actual, correct: actual === null, similarity: actual === null ? 1 : 0 };
  }
  if (actual === null) return { expected, actual: null, correct: false, similarity: 0 };
  return {
    expected,
    actual,
    correct: canonicalText(expected) === canonicalText(actual),
    similarity: round(textSimilarity(expected, actual), 4),
  };
}

function compareCodeField(expected, actualRaw) {
  const actual = textValue(actualRaw);
  if (expected === null || expected === undefined) {
    return { expected: null, actual, correct: actual === null };
  }
  if (actual === null) return { expected, actual: null, correct: false };
  return { expected, actual, correct: canonicalCode(expected) === canonicalCode(actual) };
}

function compareSizeField(expected, alternatives, actualRaw) {
  const actual = textValue(actualRaw);
  if (expected === null || expected === undefined) {
    return { expected: null, actual, correct: actual === null };
  }
  if (actual === null) return { expected, actual: null, correct: false };
  const accepted = new Set([expected, ...(alternatives || [])].map(canonicalSize).filter(Boolean));
  return { expected, actual, correct: accepted.has(canonicalSize(actual)) };
}

function compareNumberField(expected, actualRaw) {
  const present = !isNullish(actualRaw);
  const actual = present ? (toInt(actualRaw) ?? textValue(actualRaw)) : null;
  if (expected === null || expected === undefined) {
    return { expected: null, actual, correct: !present };
  }
  if (!present) return { expected, actual: null, correct: false };
  const parsed = toInt(actualRaw);
  return { expected, actual, correct: parsed !== null && parsed === expected };
}

function compareInvoiceNoField(expected, alternatives, actualRaw) {
  const actual = textValue(actualRaw);
  if (expected === null || expected === undefined) {
    return { expected: null, actual, correct: actual === null };
  }
  if (actual === null) return { expected, actual: null, correct: false };
  const accepted = new Set();
  for (const alt of [expected, ...(alternatives || [])]) {
    for (const form of invoiceNoForms(alt)) accepted.add(form);
  }
  const forms = [...invoiceNoForms(actual)];
  return { expected, actual, correct: forms.some((f) => accepted.has(f)) };
}

function compareDateField(expected, actualRaw) {
  const actual = textValue(actualRaw);
  if (expected === null || expected === undefined) {
    return { expected: null, actual, correct: actual === null };
  }
  if (actual === null) return { expected, actual: null, correct: false };
  const accepted = dateForms(expected);
  return { expected, actual, correct: [...dateForms(actual)].some((f) => accepted.has(f)) };
}

function compareDigitsField(expected, actualRaw) {
  const actual = textValue(actualRaw);
  if (expected === null || expected === undefined) {
    return { expected: null, actual, correct: actual === null };
  }
  if (actual === null) return { expected, actual: null, correct: false };
  const digits = (v) => normalizeDigits(v).replace(/[^\d]/g, '');
  return { expected, actual, correct: digits(actual) === digits(expected) };
}

function compareCurrencyField(expected, actualRaw) {
  const actual = textValue(actualRaw);
  if (expected === null || expected === undefined) {
    return { expected: null, actual, correct: actual === null };
  }
  if (actual === null) return { expected, actual: null, correct: false };
  return { expected, actual, correct: canonicalCurrency(actual) === canonicalCurrency(expected) };
}

function scalarComparison(field, gt, parsed) {
  const expected = gt.expected[field];
  const actualRaw = parsed[field];
  switch (field) {
    case 'brand':
    case 'customer_name':
    case 'customer_address':
      return compareTextField(expected, actualRaw);
    case 'invoice_number':
      return compareInvoiceNoField(expected, gt.expected.invoice_number_alternatives, actualRaw);
    case 'date':
      return compareDateField(expected, actualRaw);
    case 'economic_code':
    case 'customer_phone':
      return compareDigitsField(expected, actualRaw);
    case 'currency':
      return compareCurrencyField(expected, actualRaw);
    case 'subtotal':
    case 'discount':
    case 'tax':
    case 'payable':
      return compareNumberField(expected, actualRaw);
    default:
      throw new Error(`unknown scalar field ${field}`);
  }
}

/* ------------------------------------------------------------------ */
/* Item matching                                                       */
/* ------------------------------------------------------------------ */

function rowsEqual(expectedRow, extractedItem) {
  if (!extractedItem || typeof extractedItem !== 'object') return false;
  const a = toInt(expectedRow);
  const b = toInt(extractedItem.row);
  return a !== null && b !== null && a === b;
}

function descriptionSimilarity(expectedDescription, extractedItem) {
  if (!extractedItem || typeof extractedItem !== 'object') return 0;
  const actual = textValue(extractedItem.description);
  if (actual === null) return 0;
  return textSimilarity(expectedDescription, actual);
}

/**
 * Optimal 1:1 assignment of GT rows to extracted rows, maximising
 * description similarity (+0.15 for an equal row number). Pairs with
 * description similarity < 0.5 are never matched.
 */
export function assignItems(gtItems, extractedItems) {
  const n = gtItems.length;
  const m = extractedItems.length;
  const sim = Array.from({ length: n }, (_, i) => Array.from({ length: m }, (_, j) => descriptionSimilarity(gtItems[i].description, extractedItems[j])));
  const rowBonus = Array.from({ length: n }, (_, i) => Array.from({ length: m }, (_, j) => (rowsEqual(gtItems[i].row, extractedItems[j]) ? ROW_MATCH_BONUS : 0)));

  if (m === 0) return Array(n).fill(-1);
  if (m <= 14) {
    const memo = new Map();
    const solve = (i, mask) => {
      if (i === n) return { score: 0, assign: [] };
      const key = `${i}|${mask}`;
      if (memo.has(key)) return memo.get(key);
      let best = { score: -Infinity, assign: [] };
      // Option 1: leave GT row i unmatched.
      const skipped = solve(i + 1, mask);
      best = { score: skipped.score, assign: [-1, ...skipped.assign] };
      // Option 2: match GT row i to an unused extracted row.
      for (let j = 0; j < m; j++) {
        if (mask & (1 << j)) continue;
        if (sim[i][j] < MATCH_DESC_THRESHOLD) continue;
        const rest = solve(i + 1, mask | (1 << j));
        const score = rest.score + sim[i][j] + rowBonus[i][j];
        if (score > best.score + 1e-9) best = { score, assign: [j, ...rest.assign] };
      }
      memo.set(key, best);
      return best;
    };
    return solve(0, 0).assign;
  }

  // Large extraction fallback: greedy on the strongest pairs.
  const pairs = [];
  for (let i = 0; i < n; i++) for (let j = 0; j < m; j++) {
    if (sim[i][j] >= MATCH_DESC_THRESHOLD) pairs.push({ i, j, score: sim[i][j] + rowBonus[i][j] });
  }
  pairs.sort((a, b) => b.score - a.score);
  const usedGt = new Set();
  const usedEx = new Set();
  const assign = Array(n).fill(-1);
  for (const p of pairs) {
    if (usedGt.has(p.i) || usedEx.has(p.j)) continue;
    usedGt.add(p.i);
    usedEx.add(p.j);
    assign[p.i] = p.j;
  }
  return assign;
}

/* ------------------------------------------------------------------ */
/* Scoring                                                             */
/* ------------------------------------------------------------------ */

const TEXT_METRIC_FIELDS = new Set(['brand', 'customer_name', 'customer_address']);

function emptyComponents() {
  return Object.fromEntries(Object.keys(WEIGHTS).map((k) => [k, 0]));
}

function zeroScore(gt) {
  const scalars = {};
  for (const field of SCALAR_FIELDS) {
    scalars[field] = { expected: gt.expected[field], actual: null, correct: false, invalid_json: true };
  }
  const textFields = [];
  let chars = 0;
  for (const field of ['brand', 'customer_name', 'customer_address']) {
    const exp = gt.expected[field];
    if (typeof exp !== 'string' || !exp) continue;
    const c = lightNorm(exp).length;
    chars += c;
    textFields.push({ field, expected_chars: c, edit_distance: c, actual: null });
  }
  for (const [i, item] of gt.expected.items.entries()) {
    const c = lightNorm(item.description).length;
    chars += c;
    textFields.push({ field: `items[${i + 1}].description`, expected_chars: c, edit_distance: c, actual: null });
  }
  return {
    scoring_version: SCORING_VERSION,
    composite: 0,
    composite_pct: 0,
    components: emptyComponents(),
    scalars,
    items: {
      gt_count: gt.expected.items.length,
      extracted_item_count: 0,
      valid_item_count: 0,
      malformed_items: 0,
      matched_count: 0,
      missing_rows: gt.expected.items.length,
      extra_rows: 0,
      row_recall: 0,
      row_precision: 0,
      rows_all_correct: 0,
      rows_all_correct_count: 0,
      description_similarity_mean: 0,
      row_number_exact: 0,
      field_accuracies: Object.fromEntries(ITEM_FIELDS.map((f) => [f, 0])),
      pairs: [],
    },
    text_quality: {
      total_chars: chars,
      total_errors: chars,
      error_rate: chars ? 1 : 0,
      fields: textFields,
    },
    grounding: {
      money_values: gt.grounding.money_values || [],
      quantity_values: gt.grounding.quantity_values || [],
      codes: gt.grounding.codes || [],
      numeric_values_extracted: 0,
      ungrounded_numeric_fields: 0,
      ungrounded_money_fields: 0,
      ungrounded_quantity_fields: 0,
      ungrounded_numeric_details: [],
      codes_extracted: 0,
      ungrounded_codes: 0,
      ungrounded_code_details: [],
      invented_rows: 0,
      spurious_scalar_fields: [],
      spurious_item_fields: [],
    },
    schema: {
      top_level_keys_present: [],
      missing_top_level_keys: TOP_LEVEL_EXPECTED,
      extra_top_level_keys: [],
      items_is_array: false,
      item_keys_missing: [],
      invalid_json: true,
    },
  };
}

/**
 * Score one parsed model extraction against one GT document.
 * @param {object} gt  GT JSON (schema v3-vision-benchmark-gt/1)
 * @param {object|null} parsed  Parsed JSON object from the model, or null
 */
export function scoreExtraction(gt, parsed) {
  if (!parsed || typeof parsed !== 'object' || Array.isArray(parsed)) return zeroScore(gt);

  const components = emptyComponents();
  const scalars = {};
  for (const field of SCALAR_FIELDS) scalars[field] = scalarComparison(field, gt, parsed);
  for (const field of SCALAR_FIELDS) components[field] = scalars[field].correct ? 1 : 0;

  const rawItems = Array.isArray(parsed.items) ? parsed.items : [];
  const validItems = rawItems.filter((it) => it && typeof it === 'object' && !Array.isArray(it));
  const malformedItems = rawItems.length - validItems.length;
  const gtItems = gt.expected.items;
  const assignment = assignItems(gtItems, validItems);
  const assignedExtras = new Set(assignment.filter((j) => j >= 0));

  const fieldCorrect = Object.fromEntries(ITEM_FIELDS.map((f) => [f, 0]));
  const pairs = [];
  let matchedCount = 0;
  let rowsAllCorrectCount = 0;
  let rowNumberCorrectCount = 0;
  let similaritySum = 0;

  // Text-quality bookkeeping (brand/customer + all GT item descriptions).
  const textQualityFields = [];
  let textChars = 0;
  let textErrors = 0;
  const addTextQuality = (field, expected, actual) => {
    const exp = lightNorm(expected);
    const act = actual === null || actual === undefined ? '' : lightNorm(actual);
    const dist = levenshtein(exp, act);
    textChars += exp.length;
    textErrors += dist;
    textQualityFields.push({
      field,
      expected_chars: exp.length,
      edit_distance: dist,
      actual: actual === null || actual === undefined ? null : String(actual),
    });
  };
  for (const field of TEXT_METRIC_FIELDS) {
    const exp = gt.expected[field];
    if (typeof exp === 'string' && exp) addTextQuality(field, exp, scalars[field].actual);
  }

  for (let i = 0; i < gtItems.length; i++) {
    const gtItem = gtItems[i];
    const j = assignment[i];
    if (j < 0) {
      addTextQuality(`items[${gtItem.row}].description`, gtItem.description, null);
      pairs.push({
        gt_row: gtItem.row,
        extracted_index: null,
        matched: false,
        similarity: 0,
        matches: Object.fromEntries(ITEM_FIELDS.map((f) => [f, false])),
        expected: gtItem,
        actual: null,
      });
      continue;
    }
    matchedCount++;
    const ex = validItems[j];
    const sim = descriptionSimilarity(gtItem.description, ex);
    similaritySum += sim;
    addTextQuality(`items[${gtItem.row}].description`, gtItem.description, ex.description);

    const matches = {
      row: compareNumberField(gtItem.row, ex.row).correct,
      code: compareCodeField(gtItem.code, ex.code).correct,
      description: compareTextField(gtItem.description, ex.description).correct,
      size: compareSizeField(gtItem.size, gtItem.size_alternatives, ex.size).correct,
      quantity: compareNumberField(gtItem.quantity, ex.quantity).correct,
      unit: compareTextField(gtItem.unit, ex.unit).correct,
      unit_price: compareNumberField(gtItem.unit_price, ex.unit_price).correct,
      total: compareNumberField(gtItem.total, ex.total).correct,
    };
    for (const f of ITEM_FIELDS) if (matches[f]) fieldCorrect[f]++;
    if (matches.row) rowNumberCorrectCount++;
    const allCorrect = ITEM_FIELDS.every((f) => matches[f]);
    if (allCorrect) rowsAllCorrectCount++;

    pairs.push({
      gt_row: gtItem.row,
      extracted_index: j,
      matched: true,
      similarity: round(sim, 4),
      matches,
      all_correct: allCorrect,
      expected: {
        row: gtItem.row,
        code: gtItem.code,
        description: gtItem.description,
        size: gtItem.size,
        quantity: gtItem.quantity,
        unit: gtItem.unit,
        unit_price: gtItem.unit_price,
        total: gtItem.total,
      },
      actual: {
        row: ex.row ?? null,
        code: ex.code ?? null,
        description: ex.description ?? null,
        size: ex.size ?? null,
        quantity: ex.quantity ?? null,
        unit: ex.unit ?? null,
        unit_price: ex.unit_price ?? null,
        total: ex.total ?? null,
      },
    });
  }

  const gtCount = gtItems.length;
  const extractedCount = rawItems.length;
  const extraRows = extractedCount - matchedCount;
  const rowRecall = gtCount ? matchedCount / gtCount : 1;
  const rowPrecision = extractedCount ? matchedCount / extractedCount : (gtCount ? 0 : 1);

  components.row_recall = rowRecall;
  components.rows_all_correct = gtCount ? rowsAllCorrectCount / gtCount : 1;
  components.description_exact = gtCount ? fieldCorrect.description / gtCount : 1;
  components.code_exact = gtCount ? fieldCorrect.code / gtCount : 1;
  components.size_exact = gtCount ? fieldCorrect.size / gtCount : 1;
  components.quantity_exact = gtCount ? fieldCorrect.quantity / gtCount : 1;
  components.unit_exact = gtCount ? fieldCorrect.unit / gtCount : 1;
  components.unit_price_exact = gtCount ? fieldCorrect.unit_price / gtCount : 1;
  components.total_exact = gtCount ? fieldCorrect.total / gtCount : 1;

  let composite = 0;
  for (const [key, weight] of Object.entries(WEIGHTS)) composite += weight * (components[key] ?? 0);

  // --- Grounding / no-hallucination -----------------------------------
  const moneySet = new Set(gt.grounding.money_values || []);
  const qtySet = new Set(gt.grounding.quantity_values || []);
  const codeSet = new Set((gt.grounding.codes || []).map(canonicalCode));
  const numericDetails = [];
  const codeDetails = [];
  let numericValuesExtracted = 0;
  let codesExtracted = 0;

  const checkMoney = (field, value) => {
    if (isNullish(value)) return;
    numericValuesExtracted++;
    const n = toInt(value);
    if (n === null || !moneySet.has(n)) {
      numericDetails.push({ field, value, parsed: n, reason: n === null ? 'not_an_integer' : 'value_not_on_document' });
    }
  };
  const checkQuantity = (field, value) => {
    if (isNullish(value)) return;
    numericValuesExtracted++;
    const n = toInt(value);
    if (n === null || !qtySet.has(n)) {
      numericDetails.push({ field, value, parsed: n, reason: n === null ? 'not_an_integer' : 'quantity_not_on_document' });
    }
  };
  const checkCode = (field, value) => {
    if (isNullish(value)) return;
    codesExtracted++;
    const c = canonicalCode(value);
    if (!codeSet.has(c)) codeDetails.push({ field, value: String(value), canonical: c, reason: 'code_not_on_document' });
  };

  for (const field of ['subtotal', 'discount', 'tax', 'payable']) checkMoney(field, parsed[field]);
  for (const [idx, item] of validItems.entries()) {
    const label = `items[${idx}]`;
    checkCode(`${label}.code`, item.code);
    checkQuantity(`${label}.quantity`, item.quantity);
    checkMoney(`${label}.unit_price`, item.unit_price);
    checkMoney(`${label}.total`, item.total);
  }

  const spuriousScalarFields = [];
  for (const field of SCALAR_FIELDS) {
    const expected = gt.expected[field];
    if (expected === null || expected === undefined) {
      const actual = parsed[field];
      if (!isNullish(actual)) spuriousScalarFields.push({ field, value: actual });
    }
  }
  const spuriousItemFields = [];
  for (let i = 0; i < gtItems.length; i++) {
    const j = assignment[i];
    if (j < 0) continue;
    const gtItem = gtItems[i];
    const ex = validItems[j];
    for (const f of ITEM_FIELDS) {
      if (f === 'description') continue;
      const exp = gtItem[f];
      if ((exp === null || exp === undefined) && !isNullish(ex[f])) {
        spuriousItemFields.push({ field: `items[${gtItem.row}].${f}`, value: ex[f] });
      }
    }
  }

  const ungroundedMoney = numericDetails.filter((d) => d.reason !== 'quantity_not_on_document').length;
  const ungroundedQuantity = numericDetails.filter((d) => d.reason === 'quantity_not_on_document').length;

  const schema = {
    top_level_keys_present: TOP_LEVEL_EXPECTED.filter((k) => Object.prototype.hasOwnProperty.call(parsed, k)),
    missing_top_level_keys: TOP_LEVEL_EXPECTED.filter((k) => !Object.prototype.hasOwnProperty.call(parsed, k)),
    extra_top_level_keys: Object.keys(parsed).filter((k) => !TOP_LEVEL_EXPECTED.includes(k) && !TOP_LEVEL_OPTIONAL.includes(k)),
    items_is_array: Array.isArray(parsed.items),
    item_keys_missing: (() => {
      const missing = new Set();
      for (const it of validItems) for (const f of ITEM_FIELDS) if (!Object.prototype.hasOwnProperty.call(it, f)) missing.add(f);
      return [...missing];
    })(),
  };

  return {
    scoring_version: SCORING_VERSION,
    composite: round(composite, 6),
    composite_pct: round(composite * 100, 2),
    components: Object.fromEntries(Object.entries(components).map(([k, v]) => [k, round(v, 4)])),
    scalars,
    items: {
      gt_count: gtCount,
      extracted_item_count: extractedCount,
      valid_item_count: validItems.length,
      malformed_items: malformedItems,
      matched_count: matchedCount,
      missing_rows: gtCount - matchedCount,
      extra_rows: extraRows,
      row_recall: round(rowRecall, 4),
      row_precision: round(rowPrecision, 4),
      rows_all_correct: gtCount ? round(rowsAllCorrectCount / gtCount, 4) : 1,
      rows_all_correct_count: rowsAllCorrectCount,
      description_similarity_mean: matchedCount ? round(similaritySum / matchedCount, 4) : 0,
      row_number_exact: gtCount ? round(rowNumberCorrectCount / gtCount, 4) : 1,
      field_accuracies: Object.fromEntries(ITEM_FIELDS.map((f) => [f, gtCount ? round(fieldCorrect[f] / gtCount, 4) : 1])),
      pairs,
    },
    text_quality: {
      total_chars: textChars,
      total_errors: textErrors,
      error_rate: textChars ? round(textErrors / textChars, 4) : 0,
      fields: textQualityFields,
    },
    grounding: {
      money_values: gt.grounding.money_values || [],
      quantity_values: gt.grounding.quantity_values || [],
      codes: gt.grounding.codes || [],
      numeric_values_extracted: numericValuesExtracted,
      ungrounded_numeric_fields: numericDetails.length,
      ungrounded_money_fields: ungroundedMoney,
      ungrounded_quantity_fields: ungroundedQuantity,
      ungrounded_numeric_details: numericDetails,
      codes_extracted: codesExtracted,
      ungrounded_codes: codeDetails.length,
      ungrounded_code_details: codeDetails,
      invented_rows: extraRows,
      spurious_scalar_fields: spuriousScalarFields,
      spurious_item_fields: spuriousItemFields,
    },
    schema,
  };
}

/* ------------------------------------------------------------------ */
/* Aggregation helpers                                                 */
/* ------------------------------------------------------------------ */

export function summarizeScores(scores) {
  const valid = scores.filter(Boolean);
  if (!valid.length) return null;
  const mean = (arr) => arr.reduce((a, b) => a + b, 0) / arr.length;
  const componentKeys = Object.keys(WEIGHTS);
  const components = {};
  for (const key of componentKeys) components[key] = round(mean(valid.map((s) => s.components[key] ?? 0)), 4);
  return {
    images_scored: valid.length,
    composite_pct: round(mean(valid.map((s) => s.composite_pct)), 2),
    composite_min_pct: round(Math.min(...valid.map((s) => s.composite_pct)), 2),
    composite_max_pct: round(Math.max(...valid.map((s) => s.composite_pct)), 2),
    components,
    row_recall_mean: round(mean(valid.map((s) => s.items.row_recall)), 4),
    row_precision_mean: round(mean(valid.map((s) => s.items.row_precision)), 4),
    ungrounded_numeric_fields: valid.reduce((a, s) => a + s.grounding.ungrounded_numeric_fields, 0),
    ungrounded_codes: valid.reduce((a, s) => a + s.grounding.ungrounded_codes, 0),
    invented_rows: valid.reduce((a, s) => a + s.grounding.invented_rows, 0),
    spurious_scalar_fields: valid.reduce((a, s) => a + s.grounding.spurious_scalar_fields.length, 0),
    spurious_item_fields: valid.reduce((a, s) => a + s.grounding.spurious_item_fields.length, 0),
    text_chars: valid.reduce((a, s) => a + s.text_quality.total_chars, 0),
    text_char_errors: valid.reduce((a, s) => a + s.text_quality.total_errors, 0),
    text_char_error_rate: (() => {
      const chars = valid.reduce((a, s) => a + s.text_quality.total_chars, 0);
      const errs = valid.reduce((a, s) => a + s.text_quality.total_errors, 0);
      return chars ? round(errs / chars, 4) : 0;
    })(),
    clean_json_calls: valid.filter((s) => s._clean_json).length,
  };
}

export function sha256Hex(value) {
  return createHash('sha256').update(value).digest('hex');
}
