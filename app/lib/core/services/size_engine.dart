/// Azin Proforma V2 — size standardisation engine (SIZE-1..SIZE-6).
///
/// Standalone, pure-Dart engine (no Flutter imports). It builds the reference
/// mapping at runtime from the *actual* three brand catalogs, parses free-form
/// Persian/Latin size input, and matches only inside a brand + category group.
///
/// Important semantics:
///  * `inch` / `mm` / `cm` equivalents are **mathematical conversions**
///    (1 in = 25.4 mm, 1 cm = 10 mm), never commercial pipe-standard equivalents.
///  * DN, NPS and OD are **not asserted**: the extracted catalogs do not contain
///    an official DN/NPS/OD table. Every reference row keeps them `unknown`
///    (`needs_review`).
///  * No fuzzy matching. Similar numbers never imply technical equivalence.
///  * A query is never force-matched across categories or brands.
library;

import 'dart:math' as math;

import '../models/models.dart';
import '../utils/formatters.dart';

const double kMmPerInch = 25.4;
const double kMmPerCentimetre = 10.0;
const double kDefaultNearNominalToleranceMm = 0.5;

const String kUnknownStandardValue = 'unknown';
const String kStandardReferenceNote =
    'not stated in the extracted catalog; DN/NPS/OD need source-PDF confirmation';

/// Normalises a number for keys and display: at most [decimals] decimal
/// places, trailing zeros removed. Keys are stable across runs.
String formatSizeNumber(double value, {int decimals = 4}) {
  if (!value.isFinite) return value.toString();
  var text = value.toStringAsFixed(decimals);
  if (text.contains('.')) {
    text = text.replaceFirst(RegExp(r'0+$'), '');
    text = text.replaceFirst(RegExp(r'\.$'), '');
  }
  if (text == '-0') text = '0';
  return text;
}

// ---------------------------------------------------------------------------
// Enums
// ---------------------------------------------------------------------------

enum SizeUnit { inch, millimetre, centimetre, unknown }

extension SizeUnitX on SizeUnit {
  String get code => switch (this) {
        SizeUnit.inch => 'inch',
        SizeUnit.millimetre => 'mm',
        SizeUnit.centimetre => 'cm',
        SizeUnit.unknown => 'unknown',
      };

  String get labelFa => switch (this) {
        SizeUnit.inch => 'اینچ',
        SizeUnit.millimetre => 'میلی‌متر',
        SizeUnit.centimetre => 'سانتی‌متر',
        SizeUnit.unknown => 'نامشخص',
      };

  double? get millimetresPerUnit => switch (this) {
        SizeUnit.inch => kMmPerInch,
        SizeUnit.millimetre => 1.0,
        SizeUnit.centimetre => kMmPerCentimetre,
        SizeUnit.unknown => null,
      };
}

SizeUnit sizeUnitFromCode(String? code) => switch (code) {
      'inch' => SizeUnit.inch,
      'mm' => SizeUnit.millimetre,
      'cm' => SizeUnit.centimetre,
      _ => SizeUnit.unknown,
    };

/// Structural kind of a parsed size. `nominalInch`, `millimetre`, `fraction`,
/// `combo`, `range`, `custom` and `ambiguous` cover SIZE-3; `thread`,
/// `branchCount` and `modelOrText` are extra buckets for values that appear in
/// the catalog `size` field but are not pipe diameters (M10, 2b, TF-6, آبی…).
enum SizeKind {
  nominalInch,
  millimetre,
  centimetre,
  fraction,
  combo,
  range,
  thread,
  branchCount,
  modelOrText,
  custom,
  ambiguous,
  unknown,
}

extension SizeKindX on SizeKind {
  String get code => switch (this) {
        SizeKind.nominalInch => 'nominal_inch',
        SizeKind.millimetre => 'millimetre',
        SizeKind.centimetre => 'centimetre',
        SizeKind.fraction => 'fraction',
        SizeKind.combo => 'combo',
        SizeKind.range => 'range',
        SizeKind.thread => 'thread',
        SizeKind.branchCount => 'branch_count',
        SizeKind.modelOrText => 'model_or_text',
        SizeKind.custom => 'custom',
        SizeKind.ambiguous => 'ambiguous',
        SizeKind.unknown => 'unknown',
      };
}

enum SizeMeasurementType {
  nominalSizeAsPrinted,
  lengthOrDimension,
  threadSize,
  branchCount,
  modelOrNonDimensional,
  rangeEnvelope,
  unknown,
}

extension SizeMeasurementTypeX on SizeMeasurementType {
  String get code => switch (this) {
        SizeMeasurementType.nominalSizeAsPrinted => 'nominal_size_as_printed',
        SizeMeasurementType.lengthOrDimension => 'length_or_dimension',
        SizeMeasurementType.threadSize => 'thread_size',
        SizeMeasurementType.branchCount => 'branch_count',
        SizeMeasurementType.modelOrNonDimensional => 'model_or_non_dimensional',
        SizeMeasurementType.rangeEnvelope => 'range_envelope',
        SizeMeasurementType.unknown => 'unknown',
      };
}

enum SizeMatchType {
  exactRaw,
  exactNormalized,
  unitConversion,
  rangeCover,
  nearNominal,
  branchQualifier,
}

extension SizeMatchTypeX on SizeMatchType {
  String get code => switch (this) {
        SizeMatchType.exactRaw => 'exact_raw',
        SizeMatchType.exactNormalized => 'exact_normalized',
        SizeMatchType.unitConversion => 'unit_conversion',
        SizeMatchType.rangeCover => 'range_cover',
        SizeMatchType.nearNominal => 'near_nominal',
        SizeMatchType.branchQualifier => 'branch_qualifier',
      };
}

// ---------------------------------------------------------------------------
// Parsed structures
// ---------------------------------------------------------------------------

/// One token of the input. `type` is a small open vocabulary: `integer`,
/// `decimal`, `fraction`, `mixedNumber`, `unit`, `multiplier`, `range`,
/// `orientation`, `thread`, `branchCount`, `qualifier`, `word`, `modelOrText`.
class SizeToken {
  const SizeToken({
    required this.text,
    required this.type,
    this.value,
    this.unit = SizeUnit.unknown,
    this.label,
  });

  final String text;
  final String type;
  final double? value;
  final SizeUnit unit;
  final String? label;

  Map<String, dynamic> toJson() => {
        'text': text,
        'type': type,
        if (value != null) 'value': value,
        if (unit != SizeUnit.unknown) 'unit': unit.code,
        if (label != null) 'label': label,
      };
}

/// A non-dimensional note attached to a size: branch count `(10b)`, length
/// `(طول توپیچ 10mm)`, series `(طرح B)` or a free-form parenthetical.
class SizeQualifier {
  const SizeQualifier({
    required this.type,
    required this.raw,
    this.value,
    this.unit = SizeUnit.unknown,
    this.label,
  });

  final String type; // branchCount | length | series | text
  final String raw;
  final double? value;
  final SizeUnit unit;
  final String? label;

  String get key {
    if (type == 'branchCount') return 'branch:${value?.toInt()}';
    if (type == 'length') {
      final mm = value == null ? null : value! * (unit.millimetresPerUnit ?? 1);
      return 'length:mm:${mm == null ? '?' : formatSizeNumber(mm)}';
    }
    if (type == 'series') return 'series:${(label ?? raw).toLowerCase()}';
    return 'text:$raw';
  }

  Map<String, dynamic> toJson() => {
        'type': type,
        'raw': raw,
        if (value != null) 'value': value,
        if (unit != SizeUnit.unknown) 'unit': unit.code,
        if (label != null) 'label': label,
      };
}

/// One primary dimension. For `inch` values the original inch value is kept
/// (`value`), `valueMm` is only the mathematical `× 25.4` conversion.
class SizePart {
  const SizePart({
    required this.text,
    this.value,
    this.unit = SizeUnit.unknown,
    this.valueMm,
    this.explicitUnit = false,
    this.isThread = false,
    this.threadDesignation,
    this.orientation,
    this.sourceKind = 'integer',
    this.kindHint,
  });

  final String text;
  final double? value;
  final SizeUnit unit;
  final double? valueMm;
  final bool explicitUnit;
  final bool isThread;
  final String? threadDesignation;

  /// Optional orientation/shape attached to this part: `male_thread`,
  /// `female_thread`, `elbow`, `straight`.
  final String? orientation;
  final String sourceKind; // integer | decimal | fraction | mixedNumber | thread
  final SizeKind? kindHint;

  String get key {
    if (isThread) {
      return 'thread:${(threadDesignation ?? 'M${formatSizeNumber(value ?? 0)}').toLowerCase()}';
    }
    if (valueMm == null) return 'unknown';
    return 'mm:${formatSizeNumber(valueMm!)}';
  }

  Map<String, dynamic> toJson() => {
        'text': text,
        if (value != null) 'value': value,
        'unit': unit.code,
        if (valueMm != null) 'value_mm': valueMm,
        'explicit_unit': explicitUnit,
        if (isThread) 'is_thread': true,
        if (threadDesignation != null) 'thread': threadDesignation,
        if (orientation != null) 'orientation': orientation,
        'source_kind': sourceKind,
        if (kindHint != null) 'kind_hint': kindHint!.code,
      };
}

/// A complete, self-consistent interpretation of the input. `key` is the
/// canonical key and is always millimetre-canonical for dimensions
/// (`mm:25.4` for 1 in, `mm:25` for 25 mm, `mm:25` for 2.5 cm).
class SizeCandidate {
  const SizeCandidate({
    required this.value,
    required this.unit,
    required this.valueMm,
    required this.key,
    required this.reason,
    required this.confidence,
    required this.parts,
    this.rangeToParts = const [],
    required this.kind,
  });

  final double? value;
  final SizeUnit unit;
  final double? valueMm;
  final String key;
  final String reason;
  final double confidence;
  final List<SizePart> parts;
  final List<SizePart> rangeToParts;
  final SizeKind kind;

  bool get isRange => rangeToParts.isNotEmpty;

  String get displayText => parts.map((p) => p.text).join(' × ');

  Map<String, dynamic> toJson() => {
        'value': value,
        'unit': unit.code,
        'value_mm': valueMm,
        'key': key,
        'reason': reason,
        'confidence': double.parse(confidence.toStringAsFixed(3)),
        'kind': kind.code,
        'parts': parts.map((p) => p.toJson()).toList(),
        if (rangeToParts.isNotEmpty)
          'range_to_parts': rangeToParts.map((p) => p.toJson()).toList(),
      };
}

class SizeQuery {
  const SizeQuery({
    required this.original,
    required this.normalized,
    required this.tokens,
    required this.parts,
    this.rangeToParts = const [],
    required this.qualifiers,
    required this.candidates,
    required this.normalizedKey,
    required this.ambiguous,
    this.ambiguityNote,
    required this.kind,
    required this.unit,
    this.value,
    required this.measurementType,
    required this.flags,
    this.brandContext,
    this.categoryContext,
  });

  /// Verbatim input, never rewritten. This is what must survive into an
  /// invoice / PDF / Excel row for a custom size.
  final String original;
  final String normalized;
  final List<SizeToken> tokens;
  final List<SizePart> parts;
  final List<SizePart> rangeToParts;
  final List<SizeQualifier> qualifiers;
  final List<SizeCandidate> candidates;
  final String normalizedKey;
  final bool ambiguous;
  final String? ambiguityNote;
  final SizeKind kind;
  final SizeUnit unit;
  final double? value;
  final SizeMeasurementType measurementType;
  final List<String> flags;
  final String? brandContext;
  final String? categoryContext;

  SizeCandidate get preferred => candidates.first;
  bool get isRange => rangeToParts.isNotEmpty;
  bool get isDimensional => parts.isNotEmpty;
  bool get isEmpty => original.trim().isEmpty;

  Map<String, dynamic> toJson() => {
        'original': original,
        'normalized': normalized,
        'tokens': tokens.map((t) => t.toJson()).toList(),
        'parts': parts.map((p) => p.toJson()).toList(),
        if (rangeToParts.isNotEmpty)
          'range_to_parts': rangeToParts.map((p) => p.toJson()).toList(),
        'qualifiers': qualifiers.map((q) => q.toJson()).toList(),
        'candidates': candidates.map((c) => c.toJson()).toList(),
        'normalized_key': normalizedKey,
        'ambiguous': ambiguous,
        if (ambiguityNote != null) 'ambiguity_note': ambiguityNote,
        'kind': kind.code,
        'unit': unit.code,
        'value': value,
        'measurement_type': measurementType.code,
        'flags': flags,
        if (brandContext != null) 'brand_context': brandContext,
        if (categoryContext != null) 'category_context': categoryContext,
      };
}

// ---------------------------------------------------------------------------
// Reference table / results
// ---------------------------------------------------------------------------

/// One central-reference row: one catalog variant. Built from the real
/// `backend/wordpress-plugin/data/catalog.*.json` files at runtime.
class SizeReference {
  const SizeReference({
    required this.brandId,
    required this.brandName,
    required this.catalogFile,
    required this.categoryId,
    required this.categoryTitle,
    required this.categoryGroup,
    required this.variantId,
    required this.variantCode,
    required this.rawSize,
    required this.parsed,
    required this.normalizedKey,
    required this.kind,
    required this.measurementType,
    required this.parts,
    this.rangeToParts = const [],
    required this.flags,
    required this.status,
    required this.confidence,
    required this.confidenceLabel,
    required this.dn,
    required this.nps,
    required this.od,
    required this.standardReference,
    required this.category,
    required this.variant,
  });

  final String brandId;
  final String brandName;
  final String catalogFile;
  final String categoryId;
  final String categoryTitle;
  final String categoryGroup;
  final String variantId;
  final String variantCode;

  /// The catalog `size` string exactly as it appears in the JSON. Never edited.
  final String rawSize;
  final SizeQuery parsed;
  final String normalizedKey;
  final SizeKind kind;
  final SizeMeasurementType measurementType;
  final List<SizePart> parts;
  final List<SizePart> rangeToParts;
  final List<String> flags;

  /// `parsed_from_catalog` or one of the review statuses
  /// (`ambiguous_size`, `needs_review`, `range_envelope_review`,
  /// `non_dimensional_value`). *Standard* equivalence is unverified for every
  /// row regardless (see [dn]/[nps]/[od]).
  final String status;
  final double confidence;
  final String confidenceLabel;

  /// Always `unknown` in this version: no official DN/NPS/OD table exists in
  /// the extracted catalogs. Do not replace with guessed values.
  final String dn;
  final String nps;
  final String od;
  final String standardReference;

  /// The loaded model objects (not serialised) so a result can be handed to the
  /// invoice/catalog UI without a second lookup.
  final CatalogCategory category;
  final CatalogVariant variant;

  bool get isAmbiguous => parsed.ambiguous;
  bool get isRange => parsed.isRange;
  bool get isNonDimensional =>
      kind == SizeKind.branchCount || kind == SizeKind.modelOrText;
  bool get needsReview => status != 'parsed_from_catalog';
  bool get standardNeedsReview => true;
  String get sourceRef => '$catalogFile#variant=$variantId';

  /// Mathematical inch / mm equivalent of a single-part size; null for combos,
  /// ranges and non-dimensional values (use [parts] for those).
  double? get mmEquivalent =>
      parts.length == 1 && !parts.first.isThread ? parts.first.valueMm : null;
  double? get inchEquivalent =>
      mmEquivalent == null ? null : mmEquivalent! / kMmPerInch;

  Map<String, dynamic> toJson() => {
        'brand_id': brandId,
        'brand_name': brandName,
        'catalog_file': catalogFile,
        'category_id': categoryId,
        'category_title': categoryTitle,
        'category_group': categoryGroup,
        'variant_id': variantId,
        'variant_code': variantCode,
        'raw_size': rawSize,
        'normalized_key': normalizedKey,
        'kind': kind.code,
        'measurement_type': measurementType.code,
        'parts': parts.map((p) => p.toJson()).toList(),
        if (rangeToParts.isNotEmpty)
          'range_to_parts': rangeToParts.map((p) => p.toJson()).toList(),
        'flags': flags,
        'status': status,
        'confidence': double.parse(confidence.toStringAsFixed(3)),
        'confidence_label': confidenceLabel,
        'dn': dn,
        'nps': nps,
        'od': od,
        'standard_reference': standardReference,
        'parsed': parsed.toJson(),
      };
}

class SizeMatch {
  const SizeMatch({
    required this.reference,
    required this.type,
    required this.score,
    required this.reason,
    required this.needsConfirmation,
    required this.interpretationKey,
  });

  final SizeReference reference;
  final SizeMatchType type;
  final double score;
  final String reason;
  final bool needsConfirmation;
  final String interpretationKey;

  String get brandId => reference.brandId;
  String get categoryId => reference.categoryId;
  CatalogVariant get variant => reference.variant;
  CatalogCategory get category => reference.category;

  Map<String, dynamic> toJson() => {
        'brand_id': reference.brandId,
        'category_id': reference.categoryId,
        'category_title': reference.categoryTitle,
        'variant_id': reference.variantId,
        'variant_code': reference.variantCode,
        'raw_size': reference.rawSize,
        'match_type': type.code,
        'score': double.parse(score.toStringAsFixed(3)),
        'reason': reason,
        'needs_confirmation': needsConfirmation,
        'interpretation_key': interpretationKey,
      };
}

class SizeSearchResult {
  const SizeSearchResult({
    required this.query,
    required this.parsed,
    required this.matches,
    this.message,
    this.brandId,
    this.categoryId,
    this.matchedInterpretationKeys = const [],
  });

  final String query;
  final SizeQuery parsed;
  final List<SizeMatch> matches;
  final String? message;
  final String? brandId;
  final String? categoryId;
  final List<String> matchedInterpretationKeys;

  bool get isEmpty => matches.isEmpty;
  bool get hasMatches => matches.isNotEmpty;
  bool get ambiguous => parsed.ambiguous;
  SizeMatch? get best => matches.isEmpty ? null : matches.first;
  Iterable<CatalogVariant> get variants =>
      matches.map((match) => match.reference.variant);
  Iterable<CatalogCategory> get categories =>
      matches.map((match) => match.reference.category);

  Map<String, dynamic> toJson() => {
        'query': query,
        'brand_id': brandId,
        'category_id': categoryId,
        'message': message,
        'ambiguous': parsed.ambiguous,
        'parsed': parsed.toJson(),
        'matches': matches.map((m) => m.toJson()).toList(),
        'matched_interpretation_keys': matchedInterpretationKeys,
      };
}

/// A cross-brand raw-string conflict. Example: bare `20` means 20 mm in
/// Azin/Newpipe but 20 nominal inch in Iran Ettehad (elbow-180).
class SizeConflict {
  const SizeConflict({
    required this.rawSize,
    required this.keysByBrand,
    required this.resolution,
  });

  final String rawSize;
  final Map<String, List<String>> keysByBrand;
  final String resolution;

  Map<String, dynamic> toJson() => {
        'raw_size': rawSize,
        'keys_by_brand': keysByBrand,
        'resolution': resolution,
      };
}

class BrandSizeStats {
  const BrandSizeStats({
    required this.brandId,
    required this.brandName,
    required this.catalogFile,
    required this.categories,
    required this.variants,
    required this.distinctRawSizes,
    required this.distinctCategorySizeGroups,
    required this.matchedVariants,
    required this.matchedRawSizes,
    required this.coveragePercent,
    required this.ambiguousVariants,
    required this.ambiguousRawSizes,
    required this.needsReviewVariants,
    required this.needsReviewRawSizes,
    required this.nonDimensionalVariants,
    required this.nonDimensionalRawSizes,
    required this.rangeVariants,
    required this.lengthDimensionVariants,
    required this.branchCountVariants,
    required this.modelTextVariants,
    required this.customSizes,
    required this.crossBrandConflictRawSizes,
    required this.categoryLabelConflictCategories,
    required this.decimalSlashVariants,
    required this.missingInchMarkVariants,
    required this.ambiguousRawSizeList,
    required this.needsReviewRawSizeList,
  });

  final String brandId;
  final String brandName;
  final String catalogFile;
  final int categories;
  final int variants;
  final int distinctRawSizes;
  final int distinctCategorySizeGroups;
  final int matchedVariants;
  final int matchedRawSizes;
  final double coveragePercent;
  final int ambiguousVariants;
  final int ambiguousRawSizes;
  final int needsReviewVariants;
  final int needsReviewRawSizes;
  final int nonDimensionalVariants;
  final int nonDimensionalRawSizes;
  final int rangeVariants;
  final int lengthDimensionVariants;
  final int branchCountVariants;
  final int modelTextVariants;

  /// Catalog rows are official source rows; a catalog row is never a custom
  /// size. `customSizes` is therefore 0 for the extracted catalog scope.
  final int customSizes;
  final List<String> crossBrandConflictRawSizes;
  final List<String> categoryLabelConflictCategories;
  final int decimalSlashVariants;
  final int missingInchMarkVariants;
  final List<String> ambiguousRawSizeList;
  final List<String> needsReviewRawSizeList;

  int get unmatchedVariants => variants - matchedVariants;

  Map<String, dynamic> toJson() => {
        'brand_id': brandId,
        'brand_name': brandName,
        'catalog_file': catalogFile,
        'categories': categories,
        'variants': variants,
        'distinct_raw_sizes': distinctRawSizes,
        'distinct_category_size_groups': distinctCategorySizeGroups,
        'matched_variants': matchedVariants,
        'matched_raw_sizes': matchedRawSizes,
        'coverage_percent': coveragePercent,
        'unmatched_variants': unmatchedVariants,
        'ambiguous_variants': ambiguousVariants,
        'ambiguous_raw_sizes': ambiguousRawSizes,
        'needs_review_variants': needsReviewVariants,
        'needs_review_raw_sizes': needsReviewRawSizes,
        'non_dimensional_variants': nonDimensionalVariants,
        'non_dimensional_raw_sizes': nonDimensionalRawSizes,
        'range_variants': rangeVariants,
        'length_dimension_variants': lengthDimensionVariants,
        'branch_count_variants': branchCountVariants,
        'model_text_variants': modelTextVariants,
        'custom_sizes': customSizes,
        'cross_brand_conflict_raw_sizes': crossBrandConflictRawSizes,
        'category_label_conflict_categories': categoryLabelConflictCategories,
        'decimal_slash_variants': decimalSlashVariants,
        'missing_inch_mark_variants': missingInchMarkVariants,
        'ambiguous_raw_size_list': ambiguousRawSizeList,
        'needs_review_raw_size_list': needsReviewRawSizeList,
  };
}

// ---------------------------------------------------------------------------
// Parsing internals
// ---------------------------------------------------------------------------

const Map<String, String> _brandAliases = {
  'azin': 'azin',
  'آذین': 'azin',
  'آذین لوله': 'azin',
  'azin-pipe': 'azin',
  'iran-ettehad': 'iran-ettehad',
  'iran_ettehad': 'iran-ettehad',
  'iran-etihad': 'iran-ettehad',
  'iran ettehad': 'iran-ettehad',
  'ایران اتصال': 'iran-ettehad',
  'ایران‌اتصال': 'iran-ettehad',
  'newpipe': 'newpipe',
  'نیوپایپ': 'newpipe',
  'نیو پایپ': 'newpipe',
  'نیوپایپ': 'newpipe',
};

String? canonicalBrandId(String? input) {
  if (input == null) return null;
  final key = input.trim().toLowerCase().replaceAll('_', '-');
  if (key.isEmpty) return null;
  return _brandAliases[key] ??
      _brandAliases[input.trim()] ??
      (key == 'iran-ettehad' || key == 'azin' || key == 'newpipe'
          ? key
          : null);
}

const Map<String, String> _canonicalBrandNames = {
  'azin': 'آذین لوله',
  'iran-ettehad': 'ایران اتصال',
  'newpipe': 'نیوپایپ',
};

const Map<String, String> _unitWords = {
  'in': 'inch',
  'inch': 'inch',
  'اینچ': 'inch',
  'mm': 'mm',
  'میلیمتر': 'mm',
  'میل': 'mm',
  'cm': 'cm',
  'سانتیمتر': 'cm',
  'سانت': 'cm',
  'سانتی': 'cm',
};

const Map<String, String> _orientationWords = {
  'male': 'male_thread',
  'توپیچ': 'male_thread',
  'female': 'female_thread',
  'روپیچ': 'female_thread',
  'elbow': 'elbow',
  'زانویی': 'elbow',
  'straight': 'straight',
  'مستقیم': 'straight',
};

/// Lower-cases, digit-normalises and unifies punctuation. The original input
/// is always kept verbatim on the [SizeQuery]; this is only for parsing.
String normaliseSizeText(String input) => _normaliseSizeText(input);

String _normaliseSizeText(String input) {
  var s = normalizeDigits(input);
  s = s
      .replaceAll('ي', 'ی')
      .replaceAll('ى', 'ی')
      .replaceAll('ك', 'ک')
      .replaceAll('ۀ', 'ه')
      .replaceAll('ة', 'ه')
      .replaceAll('أ', 'ا')
      .replaceAll('إ', 'ا')
      .replaceAll('آ', 'ا')
      .replaceAll('ؤ', 'و')
      .replaceAll('ئ', 'ی');
  s = s
      .replaceAll('\u200c', ' ')
      .replaceAll('\u200d', ' ')
      .replaceAll('\u200e', '')
      .replaceAll('\u200f', '')
      .replaceAll('\u200b', '')
      .replaceAll('\u00a0', ' ');
  s = s.replaceAll(RegExp(r'[\u064B-\u065F\u0670]'), '');
  s = s.replaceAll('٫', '.').replaceAll('،', ' ');
  s = s
      .replaceAll('″', '"')
      .replaceAll('”', '"')
      .replaceAll('“', '"')
      .replaceAll('′′', '"')
      .replaceAll("''", '"')
      .replaceAll('’', '')
      .replaceAll('‘', '');
  s = s
      .replaceAll('×', '*')
      .replaceAll('✕', '*')
      .replaceAll('✖', '*')
      .replaceAll('⨯', '*')
      .replaceAll('∗', '*');
  s = s.replaceAll('–', '-').replaceAll('—', '-').replaceAll('−', '-');
  s = s.toLowerCase();
  // Thousands separators inside numbers: 1,000 -> 1000.
  s = s.replaceAllMapped(
    RegExp(r'(\d),(\d{3})(?!\d)'),
    (m) => '${m[1]}${m[2]}',
  );
  s = s.replaceAll(RegExp(r'\s+'), ' ').trim();
  return s;
}

const Map<String, int> _cardinalWords = {
  'یک': 1,
  'یکم': 1,
  'دو': 2,
  'سه': 3,
  'چهار': 4,
  'پنج': 5,
  'شش': 6,
  'هفت': 7,
  'هشت': 8,
  'نه': 9,
  'ده': 10,
  'یازده': 11,
  'دوازده': 12,
  'سیزده': 13,
  'چهارده': 14,
  'پانزده': 15,
  'شانزده': 16,
  'هفده': 17,
  'هجده': 18,
  'نوزده': 19,
  'بیست': 20,
  'سی': 30,
  'چهل': 40,
  'پنجاه': 50,
  'شصت': 60,
  'هفتاد': 70,
  'هشتاد': 80,
  'نود': 90,
  'صد': 100,
  'یکصد': 100,
  'دویست': 200,
  'سیصد': 300,
  'چهارصد': 400,
  'پانصد': 500,
  'ششصد': 600,
  'هفتصد': 700,
  'هشتصد': 800,
  'نهصد': 900,
};

const Map<String, double> _fractionWords = {
  'نیم': 0.5,
  'ربع': 0.25,
  'دوم': 0.5,
  'سوم': 0.3333333333333333,
  'چهارم': 0.25,
  'پنجم': 0.2,
  'ششم': 0.16666666666666666,
  'هفتم': 0.14285714285714285,
  'هشتم': 0.125,
  'نهم': 0.1111111111111111,
  'دهم': 0.1,
};

bool _isNumberWord(String token) =>
    _cardinalWords.containsKey(token) || _fractionWords.containsKey(token);

bool _isOnesWord(String token) {
  final value = _cardinalWords[token];
  return value != null && value >= 1 && value <= 9;
}

class _NumberPhrase {
  const _NumberPhrase(this.value, this.next);
  final double value;
  final int next;
}

/// Greedy Persian number-word reader: یک، دو، نیم، یک و نیم، سه چهارم،
/// بیست و پنج، صد و بیست و پنج، یک و سه چهارم، سه هشتم …
_NumberPhrase? _consumeNumberPhrase(List<String> tokens, int start) {
  if (start >= tokens.length || !_isNumberWord(tokens[start])) return null;
  final first = tokens[start];

  // "نیم" / "ربع"
  if (_fractionWords.containsKey(first) && !_cardinalWords.containsKey(first)) {
    return _NumberPhrase(_fractionWords[first]!, start + 1);
  }

  // "سه چهارم", "یک دوم", "سه هشتم": numerator × ordinal fraction.
  if (_isOnesWord(first) &&
      start + 1 < tokens.length &&
      _fractionWords.containsKey(tokens[start + 1])) {
    return _NumberPhrase(
      _cardinalWords[first]!.toDouble() * _fractionWords[tokens[start + 1]]!,
      start + 2,
    );
  }

  if (!_cardinalWords.containsKey(first)) return null;

  var total = _cardinalWords[first]!.toDouble();
  var i = start + 1;
  var fraction = 0.0;
  var hasFraction = false;

  while (i < tokens.length) {
    final token = tokens[i];
    if (token == 'و') {
      if (i + 1 >= tokens.length) break;
      final next = tokens[i + 1];
      // "... و نیم" / "... و ربع"
      if (_fractionWords.containsKey(next) &&
          !_cardinalWords.containsKey(next)) {
        fraction = _fractionWords[next]!;
        hasFraction = true;
        i += 2;
        break;
      }
      // "... و سه چهارم"
      if (_isOnesWord(next) &&
          i + 2 < tokens.length &&
          _fractionWords.containsKey(tokens[i + 2])) {
        fraction =
            _cardinalWords[next]!.toDouble() * _fractionWords[tokens[i + 2]]!;
        hasFraction = true;
        i += 3;
        break;
      }
      if (_cardinalWords.containsKey(next)) {
        total += _cardinalWords[next]!.toDouble();
        i += 2;
        continue;
      }
      break;
    }
    // "دو نیم" (without و) → 2 + 0.5. "سه چهارم" was handled above.
    if (_fractionWords.containsKey(token)) {
      fraction = _fractionWords[token]!;
      hasFraction = true;
      i += 1;
      break;
    }
    break;
  }

  return _NumberPhrase(total + (hasFraction ? fraction : 0), i);
}

String _replaceNumberWords(String input) {
  final tokens = input.split(' ').where((t) => t.isNotEmpty).toList();
  final out = <String>[];
  var i = 0;
  while (i < tokens.length) {
    final phrase = _consumeNumberPhrase(tokens, i);
    if (phrase != null && phrase.next > i) {
      out.add(formatSizeNumber(phrase.value));
      i = phrase.next;
    } else {
      out.add(tokens[i]);
      i++;
    }
  }
  return out.join(' ');
}

/// Converts Persian/Latin separators and unit words to canonical scan tokens.
String _preprocessSizeText(String input) {
  // Pad so standalone Persian words can be replaced safely.
  var s = ' ${input.trim()} ';
  s = s.replaceAll(' میلی متر ', ' mm ').replaceAll(' سانتی متر ', ' cm ');
  s = s.replaceAll(' در ', ' * ').replaceAll(' به ', ' * ');
  s = s.replaceAll(' تا ', ' .. ').replaceAll(' الی ', ' .. ');
  // 20x1/2, 20 X 1/2, 3/4x1/2 → multiplier.
  s = s.replaceAllMapped(
    RegExp(r'([0-9/."])\s*x\s*(?=[0-9".])'),
    (m) => '${m[1]} * ',
  );
  // Numeric range with a hyphen: 9-12 → 9 .. 12. TF-6 is untouched.
  s = s.replaceAllMapped(
    RegExp(r'([0-9]+(?:\.[0-9]+)?)\s*-\s*([0-9]+(?:\.[0-9]+)?)'),
    (m) => '${m[1]} .. ${m[2]}',
  );
  // Manifold branch counts: 2b, 10b, 1/2"*1" 10b.
  s = s.replaceAllMapped(
    RegExp(r'\b(\d+)\s*b\b'),
    (m) => ' branch${m[1]} ',
  );
  // Metric thread designators: M10, M10*1".
  s = s.replaceAllMapped(
    RegExp(r'\bm(\d+)\b'),
    (m) => ' threadm${m[1]} ',
  );
  return s.replaceAll(RegExp(r'\s+'), ' ').trim();
}

SizeUnit _unitFromQualifierText(String text) {
  final t = text.trim().toLowerCase();
  if (t == 'mm' || t == 'میلی‌متر' || t == 'میلیمتر' || t == 'میل') {
    return SizeUnit.millimetre;
  }
  if (t == 'cm' || t == 'سانتی‌متر' || t == 'سانتیمتر' || t == 'سانت') {
    return SizeUnit.centimetre;
  }
  if (t == 'in' || t == 'inch' || t == '"' || t == 'اینچ') {
    return SizeUnit.inch;
  }
  return SizeUnit.unknown;
}

List<SizeQualifier> _extractParentheticals(
  String normalised,
  List<SizeToken> tokens,
) {
  final qualifiers = <SizeQualifier>[];
  final pattern = RegExp(r'\(([^()]*)\)');
  for (final match in pattern.allMatches(normalised)) {
    final content = match.group(1)!.trim();
    if (content.isEmpty) continue;

    final branch = RegExp(r'^(\d+)\s*b$').firstMatch(content);
    if (branch != null) {
      final value = double.parse(branch.group(1)!);
      qualifiers.add(SizeQualifier(
        type: 'branchCount',
        raw: content,
        value: value,
      ));
      tokens.add(SizeToken(
        text: '($content)',
        type: 'qualifier',
        value: value,
        label: 'branchCount',
      ));
      continue;
    }

    if (content.contains('طول')) {
      final number = RegExp(r'(\d+(?:\.\d+)?)\s*(mm|cm|in|inch|"|اینچ|میلی\s*متر|سانتی\s*متر|سانت|میل)')
          .firstMatch(content);
      if (number != null) {
        final value = double.parse(number.group(1)!);
        final unit = _unitFromQualifierText(number.group(2)!);
        qualifiers.add(SizeQualifier(
          type: 'length',
          raw: content,
          value: value,
          unit: unit,
          label: 'طول توپیچ',
        ));
        tokens.add(SizeToken(
          text: '($content)',
          type: 'qualifier',
          value: value,
          unit: unit,
          label: 'length',
        ));
      } else {
        qualifiers.add(SizeQualifier(type: 'length', raw: content));
        tokens.add(SizeToken(
          text: '($content)',
          type: 'qualifier',
          label: 'length',
        ));
      }
      continue;
    }

    if (content.startsWith('طرح')) {
      final label = content.replaceFirst(RegExp(r'^طرح\s*'), '').trim().toUpperCase();
      qualifiers.add(SizeQualifier(
        type: 'series',
        raw: content,
        label: label,
      ));
      tokens.add(SizeToken(
        text: '($content)',
        type: 'qualifier',
        label: 'series:$label',
      ));
      continue;
    }

    qualifiers.add(SizeQualifier(type: 'text', raw: content));
    tokens.add(SizeToken(
      text: '($content)',
      type: 'qualifier',
      label: 'text',
    ));
  }
  return qualifiers;
}

enum _ScanKind {
  number,
  unit,
  multiplier,
  rangeMark,
  orientation,
  thread,
  branch,
  word,
}

class _ScanTok {
  const _ScanTok({
    required this.kind,
    required this.text,
    this.value,
    this.rawNumber = '',
    this.fractionLike = false,
    this.sourceKind = '',
    this.unit = SizeUnit.unknown,
    this.orientation,
    this.threadSpec,
    this.branch,
  });

  final _ScanKind kind;
  final String text;
  final double? value;
  final String rawNumber;
  final bool fractionLike;
  final String sourceKind;
  final SizeUnit unit;
  final String? orientation;
  final String? threadSpec;
  final double? branch;
}

class _PartDraft {
  _PartDraft({
    required this.text,
    required this.value,
    required this.rangeIndex,
    required this.segmentIndex,
    required this.sourceKind,
    required this.rawNumber,
    required this.fractionLike,
    this.explicitUnit = SizeUnit.unknown,
    this.orientation,
    this.isThread = false,
    this.threadSpec,
  });

  final String text;
  final double value;
  final int rangeIndex;
  final int segmentIndex;
  final String sourceKind;
  final String rawNumber;
  final bool fractionLike;
  SizeUnit explicitUnit;
  String? orientation;
  final bool isThread;
  final String? threadSpec;
}

class _UnitOption {
  const _UnitOption({
    required this.value,
    required this.unit,
    required this.confidence,
    required this.reason,
    this.kindHint,
    this.decimalSlash25 = false,
  });

  final double value;
  final SizeUnit unit;
  final double confidence;
  final String reason;
  final SizeKind? kindHint;
  final bool decimalSlash25;

  double? get valueMm {
    final factor = unit.millimetresPerUnit;
    return factor == null ? null : value * factor;
  }
}

class _OrientItem {
  const _OrientItem(this.rangeIndex, this.segmentIndex, this.value);
  final int rangeIndex;
  final int segmentIndex;
  final String value;
}

class _ScanResult {
  _ScanResult({
    required this.scan,
    required this.drafts,
    required this.orientations,
    required this.branchQualifiers,
  });
  final List<_ScanTok> scan;
  final List<_PartDraft> drafts;
  final List<_OrientItem> orientations;
  final List<double> branchQualifiers;
}

List<_ScanTok> _scanTokens(String working) {
  final out = <_ScanTok>[];
  final re = RegExp(
    r'(\d+\s+\d+\s*/\s*\d+|\d+\s*/\s*\d+|\d+\.\d+|\.\d+|\d+)|(\*|\.\.)|(")|([a-z]+[a-z0-9]*)|([^\s]+)',
    unicode: true,
  );
  for (final match in re.allMatches(working)) {
    final numberText = match.group(1);
    if (numberText != null) {
      final compact = numberText.replaceAll(RegExp(r'\s+'), ' ').trim();
      late double value;
      late String sourceKind;
      late bool fractionLike;
      late String rawNumber;
      if (compact.contains(' ')) {
        final mixed = RegExp(r'^(\d+)\s+(\d+)\s*/\s*(\d+)$').firstMatch(compact);
        if (mixed == null) continue;
        value = int.parse(mixed.group(1)!) +
            int.parse(mixed.group(2)!) / int.parse(mixed.group(3)!);
        sourceKind = 'mixedNumber';
        fractionLike = true;
        rawNumber = compact.replaceAll(' ', '');
      } else if (compact.contains('/')) {
        final frac = RegExp(r'^(\d+)\s*/\s*(\d+)$').firstMatch(compact);
        if (frac == null) continue;
        final denominator = int.parse(frac.group(2)!);
        if (denominator == 0) continue;
        value = int.parse(frac.group(1)!) / denominator;
        sourceKind = 'fraction';
        fractionLike = true;
        rawNumber = '${frac.group(1)}/${frac.group(2)}';
      } else if (compact.contains('.')) {
        final parsed = double.tryParse(compact);
        if (parsed == null) continue;
        value = parsed;
        sourceKind = 'decimal';
        fractionLike = true;
        rawNumber = compact;
      } else {
        final parsed = double.tryParse(compact);
        if (parsed == null) continue;
        value = parsed;
        sourceKind = 'integer';
        fractionLike = false;
        rawNumber = compact;
      }
      out.add(_ScanTok(
        kind: _ScanKind.number,
        text: compact,
        value: value,
        rawNumber: rawNumber,
        fractionLike: fractionLike,
        sourceKind: sourceKind,
      ));
      continue;
    }
    final separator = match.group(2);
    if (separator == '*') {
      out.add(const _ScanTok(kind: _ScanKind.multiplier, text: '*'));
      continue;
    }
    if (separator == '..') {
      out.add(const _ScanTok(kind: _ScanKind.rangeMark, text: '..'));
      continue;
    }
    if (match.group(3) != null) {
      out.add(const _ScanTok(
        kind: _ScanKind.unit,
        text: '"',
        unit: SizeUnit.inch,
      ));
      continue;
    }
    final word = (match.group(4) ?? match.group(5) ?? '').trim();
    if (word.isEmpty) continue;
    final unitCode = _unitWords[word];
    if (unitCode != null) {
      out.add(_ScanTok(
        kind: _ScanKind.unit,
        text: word,
        unit: sizeUnitFromCode(unitCode),
      ));
      continue;
    }
    final orientation = _orientationWords[word];
    if (orientation != null) {
      out.add(_ScanTok(
        kind: _ScanKind.orientation,
        text: word,
        orientation: orientation,
      ));
      continue;
    }
    if (word.startsWith('threadm')) {
      final digits = word.substring('threadm'.length);
      final value = double.tryParse(digits);
      if (value != null) {
        out.add(_ScanTok(
          kind: _ScanKind.thread,
          text: word,
          value: value,
          sourceKind: 'thread',
          threadSpec: 'M$digits',
        ));
        continue;
      }
    }
    if (word.startsWith('branch')) {
      final digits = word.substring('branch'.length);
      final value = double.tryParse(digits);
      if (value != null) {
        out.add(_ScanTok(
          kind: _ScanKind.branch,
          text: word,
          value: value,
          branch: value,
        ));
        continue;
      }
    }
    out.add(_ScanTok(kind: _ScanKind.word, text: word));
  }
  return out;
}

bool _isTwoFifth(_PartDraft draft) =>
    draft.sourceKind == 'fraction' && draft.rawNumber == '2/5';

List<_UnitOption> _midIntegerOptions(double value) {
  if (value == 10 || value == 12 || value == 15) {
    return [
      _UnitOption(
        value: value,
        unit: SizeUnit.inch,
        confidence: 0.50,
        reason: '$value read as nominal inch (short bare value; Iran Ettehad list uses bare inch sizes)',
      ),
      _UnitOption(
        value: value,
        unit: SizeUnit.millimetre,
        confidence: 0.45,
        reason: '$value read as millimetres (alternative bare-number reading)',
      ),
    ];
  }
  if (value == 16 || value == 20) {
    return [
      _UnitOption(
        value: value,
        unit: SizeUnit.millimetre,
        confidence: 0.55,
        reason: '$value read as millimetres (Azin/Newpipe polymer size)',
      ),
      _UnitOption(
        value: value,
        unit: SizeUnit.inch,
        confidence: 0.50,
        reason: '$value read as nominal inch (Iran Ettehad bare-inch alternative)',
      ),
    ];
  }
  return [
    _UnitOption(
      value: value,
      unit: SizeUnit.millimetre,
      confidence: 0.50,
      reason: '$value read as millimetres (alternative bare-number reading)',
    ),
    _UnitOption(
      value: value,
      unit: SizeUnit.inch,
      confidence: 0.48,
      reason: '$value read as nominal inch (alternative bare-number reading)',
    ),
  ];
}

/// Infers the unit of every dimension. Brand context is decisive:
///  * Iran Ettehad: every numeric size in the catalog is nominal inch (its
///    `reducer-mm`/`tee-mm` slugs contradict the values; flagged separately).
///  * Azin / Newpipe: bare integers are millimetres; bare fractions/decimals use
///    the inch convention; `2/5` is decimal-slash for Iran only.
List<List<_UnitOption>> _inferUnitOptions(
  List<_PartDraft> drafts,
  String? brand,
  Set<String> flags,
) {
  final options = <List<_UnitOption>>[];
  final normal = drafts.where((d) => !d.isThread).toList();
  final ints = normal
      .where((d) => !d.fractionLike)
      .map((d) => d.value)
      .toList(growable: false);
  final anyExplicitInch =
      normal.any((d) => d.explicitUnit == SizeUnit.inch);
  final anyExplicitMm =
      normal.any((d) => d.explicitUnit == SizeUnit.millimetre);
  final anyExplicitCm =
      normal.any((d) => d.explicitUnit == SizeUnit.centimetre);
  final anyExplicitMetric = anyExplicitMm || anyExplicitCm;
  final allBare = normal.every((d) => d.explicitUnit == SizeUnit.unknown);
  final anyBig = ints.any((v) => v >= 25);
  final anyMid = ints.any((v) => v >= 10 && v < 25);
  final anySmall = ints.any((v) => v <= 9);
  final anyFractionLike = normal.any((d) => d.fractionLike);
  final smallLargePattern = allBare &&
      ints.length >= 2 &&
      ints.any((v) => v >= 16) &&
      ints.any((v) => v <= 9);

  for (final draft in drafts) {
    if (draft.isThread) {
      options.add([
        _UnitOption(
          value: draft.value,
          unit: SizeUnit.unknown,
          confidence: 0.99,
          reason:
              '${draft.threadSpec ?? 'M${formatSizeNumber(draft.value)}'} is a metric thread designation, not a pipe bore',
          kindHint: SizeKind.thread,
        ),
      ]);
      continue;
    }

    if (draft.explicitUnit != SizeUnit.unknown) {
      final unit = draft.explicitUnit;
      options.add([
        _UnitOption(
          value: draft.value,
          unit: unit,
          confidence: 0.99,
          reason:
              '${draft.text} has an explicit ${unit.code} marker',
        ),
      ]);
      continue;
    }

    if (_isTwoFifth(draft)) {
      flags.add('decimal_slash_2_5');
      if (brand == 'iran-ettehad') {
        options.add([
          const _UnitOption(
            value: 2.5,
            unit: SizeUnit.inch,
            confidence: 0.92,
            reason:
                '2/5 is the decimal-slash form of 2.5 in the Iran Ettehad price list (sequence 2, 2/5, 3 … 10 with 5"/6"/8" rows)',
            kindHint: SizeKind.nominalInch,
            decimalSlash25: true,
          ),
        ]);
      } else {
        flags.add('two_fifth_ambiguous');
        options.add([
          const _UnitOption(
            value: 2.5,
            unit: SizeUnit.inch,
            confidence: 0.55,
            reason:
                '2/5 read as 2.5 inch (decimal-slash convention used by Iran Ettehad lists)',
            kindHint: SizeKind.nominalInch,
            decimalSlash25: true,
          ),
          const _UnitOption(
            value: 0.4,
            unit: SizeUnit.inch,
            confidence: 0.30,
            reason: '2/5 read literally as the fraction two-fifths = 0.4 inch',
            kindHint: SizeKind.fraction,
          ),
        ]);
      }
      continue;
    }

    // ---- Brand context -----------------------------------------------------
    if (brand == 'iran-ettehad') {
      options.add([
        _UnitOption(
          value: draft.value,
          unit: SizeUnit.inch,
          confidence: 0.93,
          reason:
              '${draft.text} read as nominal inch: every numeric Iran Ettehad fitting size in the extracted list is inch-based',
        ),
      ]);
      continue;
    }

    if (brand == 'azin' || brand == 'newpipe') {
      if (draft.fractionLike) {
        options.add([
          _UnitOption(
            value: draft.value,
            unit: SizeUnit.inch,
            confidence: 0.88,
            reason:
                '${draft.text} is fractional/decimal and has no unit: inch convention',
          ),
        ]);
        continue;
      }
      if (smallLargePattern && draft.value <= 9) {
        flags.add('raw_missing_inch_mark_pdf_confirms');
        options.add([
          _UnitOption(
            value: draft.value,
            unit: SizeUnit.inch,
            confidence: 0.55,
            reason:
                'small bare value in an inch×mm combo → inch (Azin bushing 4"×110 pattern; the PDF text layer prints "4*110 while the JSON raw size drops the mark)',
          ),
          _UnitOption(
            value: draft.value,
            unit: SizeUnit.millimetre,
            confidence: 0.32,
            reason:
                'alternative literal all-millimetre reading of the small bare value',
          ),
        ]);
        continue;
      }
      if (anyExplicitInch && draft.value >= 10) {
        options.add([
          _UnitOption(
            value: draft.value,
            unit: SizeUnit.millimetre,
            confidence: 0.86,
            reason:
                '${draft.text} is a bare millimetre companion to an inch-marked part',
          ),
        ]);
        continue;
      }
      options.add([
        _UnitOption(
          value: draft.value,
          unit: SizeUnit.millimetre,
          confidence: 0.90,
          reason:
              '${draft.text} read as millimetres: bare integer in the Azin/Newpipe pipe-and-fittings context',
        ),
      ]);
      continue;
    }

    // ---- No brand context: explicitly ambiguous bare numbers --------------
    if (draft.fractionLike) {
      options.add([
        _UnitOption(
          value: draft.value,
          unit: SizeUnit.inch,
          confidence: 0.82,
          reason:
              '${draft.text} is fractional/decimal with no unit: fractional-inch convention (e.g. 3/4, 1 1/2)',
          kindHint: draft.sourceKind == 'fraction' ||
                  draft.sourceKind == 'mixedNumber' ||
                  draft.sourceKind == 'decimal'
              ? null
              : null,
        ),
      ]);
      continue;
    }

    if (anyExplicitInch) {
      if (draft.value >= 10) {
        options.add([
          _UnitOption(
            value: draft.value,
            unit: SizeUnit.millimetre,
            confidence: 0.86,
            reason:
                '${draft.text} is a bare millimetre companion to an inch-marked part',
          ),
        ]);
      } else {
        options.add([
          _UnitOption(
            value: draft.value,
            unit: SizeUnit.inch,
            confidence: 0.80,
            reason:
                '${draft.text} is a small bare companion to an inch-marked part: inch',
          ),
        ]);
      }
      continue;
    }

    if (anyExplicitMetric) {
      if (draft.value >= 10) {
        options.add([
          _UnitOption(
            value: draft.value,
            unit: SizeUnit.millimetre,
            confidence: 0.86,
            reason:
                '${draft.text} is a bare millimetre companion to a metric part',
          ),
        ]);
      } else {
        options.add([
          _UnitOption(
            value: draft.value,
            unit: SizeUnit.inch,
            confidence: 0.74,
            reason:
                '${draft.text} is a small bare integer beside a metric size: inch convention',
          ),
        ]);
      }
      continue;
    }

    if (anyFractionLike) {
      if (draft.value >= 10) {
        options.add([
          _UnitOption(
            value: draft.value,
            unit: SizeUnit.millimetre,
            confidence: 0.82,
            reason:
                '${draft.text} is a bare integer ≥10 beside a fractional-inch part → millimetres (e.g. 20×1/2 = 20 mm × 1/2 in)',
          ),
        ]);
      } else {
        options.add([
          _UnitOption(
            value: draft.value,
            unit: SizeUnit.inch,
            confidence: 0.80,
            reason:
                '${draft.text} is a small bare integer beside a fractional-inch part → inch',
          ),
        ]);
      }
      continue;
    }

    // All parts are bare integers, no brand, no explicit unit.
    if (smallLargePattern) {
      if (draft.value <= 9) {
        options.add([
          _UnitOption(
            value: draft.value,
            unit: SizeUnit.inch,
            confidence: 0.55,
            reason:
                '${draft.text} is the small side of a small×large combo → inch by the inch×mm transition pattern',
          ),
          _UnitOption(
            value: draft.value,
            unit: SizeUnit.millimetre,
            confidence: 0.32,
            reason:
                '${draft.text} alternative literal all-millimetre reading',
          ),
        ]);
      } else {
        options.add([
          _UnitOption(
            value: draft.value,
            unit: SizeUnit.millimetre,
            confidence: 0.90,
            reason:
                '${draft.text} is the large side of a small×large combo → millimetres',
          ),
        ]);
      }
      continue;
    }

    if (anyBig && !anyMid && !anySmall) {
      options.add([
        _UnitOption(
          value: draft.value,
          unit: SizeUnit.millimetre,
          confidence: 0.90,
          reason:
              '${draft.text} ≥25 bare integer → millimetres (polymer pipe/fitting sizes)',
        ),
      ]);
      continue;
    }
    if (anyBig) {
      // e.g. 25 به 20: large anchor wins; the 20 is millimetres too.
      options.add([
        _UnitOption(
          value: draft.value,
          unit: SizeUnit.millimetre,
          confidence: 0.88,
          reason:
              '${draft.text} bare integer beside a ≥25 mm anchor → millimetres',
        ),
      ]);
      continue;
    }
    if (anyMid) {
      if (draft.value >= 10) {
        options.add(_midIntegerOptions(draft.value));
      } else {
        options.add([
          _UnitOption(
            value: draft.value,
            unit: SizeUnit.inch,
            confidence: 0.50,
            reason:
                '${draft.text} small bare integer beside a 10–24 ambiguous integer → inch reading',
          ),
          _UnitOption(
            value: draft.value,
            unit: SizeUnit.millimetre,
            confidence: 0.45,
            reason:
                '${draft.text} small bare integer beside a 10–24 ambiguous integer → mm reading',
          ),
        ]);
      }
      continue;
    }
    // All small integers → inch.
    options.add([
      _UnitOption(
        value: draft.value,
        unit: SizeUnit.inch,
        confidence: 0.82,
        reason:
            '${draft.text} is a small bare integer (≤9) → nominal inch convention',
      ),
    ]);
  }
  return options;
}

String _partsKey(List<SizePart> parts) => parts.map((p) => p.key).join('*');

SizePart _buildPart(_PartDraft draft, _UnitOption option) {
  if (draft.isThread) {
    return SizePart(
      text: draft.threadSpec ?? 'M${formatSizeNumber(draft.value)}',
      value: draft.value,
      unit: SizeUnit.unknown,
      valueMm: null,
      isThread: true,
      threadDesignation: draft.threadSpec,
      orientation: draft.orientation,
      sourceKind: 'thread',
      kindHint: SizeKind.thread,
    );
  }
  var text = draft.text;
  if (draft.explicitUnit == SizeUnit.inch) {
    text = '$text"';
  } else if (draft.explicitUnit == SizeUnit.millimetre) {
    text = '$text mm';
  } else if (draft.explicitUnit == SizeUnit.centimetre) {
    text = '$text cm';
  }
  return SizePart(
    text: text,
    value: option.value,
    unit: option.unit,
    valueMm: option.valueMm,
    explicitUnit: draft.explicitUnit != SizeUnit.unknown,
    orientation: draft.orientation,
    sourceKind: draft.sourceKind,
    kindHint: option.kindHint,
  );
}

SizeKind _kindForParts({
  required bool isRange,
  required List<SizePart> parts,
}) {
  if (isRange) return SizeKind.range;
  if (parts.length > 1) return SizeKind.combo;
  final part = parts.single;
  if (part.isThread) return SizeKind.thread;
  if (part.kindHint != null && !part.explicitUnit) {
    return part.kindHint!;
  }
  return switch (part.unit) {
    SizeUnit.inch => part.explicitUnit
        ? SizeKind.nominalInch
        : (part.sourceKind == 'integer' ? SizeKind.nominalInch : SizeKind.fraction),
    SizeUnit.millimetre => SizeKind.millimetre,
    SizeUnit.centimetre => SizeKind.centimetre,
    SizeUnit.unknown => SizeKind.unknown,
  };
}

SizeSearchResult _emptySearchResult(String query, SizeQuery parsed, String message) {
  return SizeSearchResult(
    query: query,
    parsed: parsed,
    matches: const [],
    message: message,
  );
}

String _scopeLabel(String? brand, String? categoryId) {
  if (brand != null && categoryId != null) {
    return 'brand "$brand" / category "$categoryId"';
  }
  if (brand != null) return 'brand "$brand"';
  if (categoryId != null) return 'category "$categoryId" across brands';
  return 'all brands and categories';
}

/// Parses free-form size input into a structured [SizeQuery].
///
/// [brandId] (optional) is the decisive context for bare numbers:
/// Azin/Newpipe bare integers are millimetres, Iran Ettehad bare values are
/// nominal inch. Without a brand, genuinely ambiguous bare integers
/// (10–24) produce **multiple candidates** and `ambiguous = true`.
SizeQuery parseSize(
  String input, {
  String? brandId,
  String? categoryId,
  String? categoryTitle,
}) {
  final original = input;
  final brand = canonicalBrandId(brandId);
  final normalised = _normaliseSizeText(input);

  if (normalised.isEmpty) {
    return _simpleQuery(
      original: original,
      normalised: '',
      tokens: const [],
      qualifiers: const [],
      kind: SizeKind.unknown,
      key: 'unknown:',
      value: null,
      unit: SizeUnit.unknown,
      reason: 'empty size input',
      flags: const ['empty_input'],
      measurement: SizeMeasurementType.unknown,
      confidence: 0,
    );
  }

  final tokens = <SizeToken>[];
  final qualifiers = <SizeQualifier>[];
  qualifiers.addAll(_extractParentheticals(normalised, tokens));

  var working = normalised.replaceAll(RegExp(r'\([^()]*\)'), ' ');
  working = _replaceNumberWords(working);
  working = _preprocessSizeText(working);

  // ---- Whole-string non-dimensional values --------------------------------
  final branchOnly = RegExp(r'^branch(\d+)$').firstMatch(working);
  if (branchOnly != null) {
    final count = double.parse(branchOnly.group(1)!);
    tokens.add(SizeToken(
      text: normalised,
      type: 'branchCount',
      value: count,
      label: 'manifold branch count',
    ));
    return _simpleQuery(
      original: original,
      normalised: normalised,
      tokens: tokens,
      qualifiers: qualifiers,
      kind: SizeKind.branchCount,
      key: 'branch:${count.toInt()}',
      value: count,
      unit: SizeUnit.unknown,
      reason:
          'Branch count ${count.toInt()}b (manifold branches), not a pipe diameter',
      flags: const ['branch_count_not_a_size'],
      measurement: SizeMeasurementType.branchCount,
    );
  }

  final modelOnly =
      RegExp(r'^(tf-\d+|دیجیتال\s+\d+)$').firstMatch(working);
  if (modelOnly != null) {
    tokens.add(SizeToken(text: normalised, type: 'modelOrText'));
    return _simpleQuery(
      original: original,
      normalised: normalised,
      tokens: tokens,
      qualifiers: qualifiers,
      kind: SizeKind.modelOrText,
      key: 'model:${_keyText(working)}',
      value: null,
      unit: SizeUnit.unknown,
      reason:
          'Catalog "size" field holds a model/type name, not a pipe dimension',
      flags: const ['non_dimensional_value'],
      measurement: SizeMeasurementType.modelOrNonDimensional,
    );
  }

  final hasNumericProbe = RegExp(r'\d|threadm|branch').hasMatch(working);
  if (!hasNumericProbe) {
    tokens.add(SizeToken(text: normalised, type: 'modelOrText'));
    return _simpleQuery(
      original: original,
      normalised: normalised,
      tokens: tokens,
      qualifiers: qualifiers,
      kind: SizeKind.modelOrText,
      key: 'text:${_keyText(working)}',
      value: null,
      unit: SizeUnit.unknown,
      reason:
          'Catalog "size" field holds a colour/accessory name, not a pipe dimension',
      flags: const ['non_dimensional_value'],
      measurement: SizeMeasurementType.modelOrNonDimensional,
    );
  }

  // ---- Tokenise and build drafts -------------------------------------------
  final scan = _scanTokens(working);
  final drafts = <_PartDraft>[];
  final orientations = <_OrientItem>[];
  final branchQualifiers = <double>[];
  var segmentIndex = 0;
  var rangeIndex = 0;
  int? lastDraft;

  for (final token in scan) {
    switch (token.kind) {
      case _ScanKind.number:
        drafts.add(_PartDraft(
          text: token.text,
          value: token.value!,
          rangeIndex: rangeIndex,
          segmentIndex: segmentIndex,
          sourceKind: token.sourceKind,
          rawNumber: token.rawNumber,
          fractionLike: token.fractionLike,
        ));
        lastDraft = drafts.length - 1;
        tokens.add(SizeToken(
          text: token.text,
          type: token.sourceKind,
          value: token.value,
          label: token.rawNumber == '2/5' ? 'two-fifths-or-2.5' : null,
        ));
        break;
      case _ScanKind.thread:
        drafts.add(_PartDraft(
          text: token.threadSpec ?? token.text,
          value: token.value!,
          rangeIndex: rangeIndex,
          segmentIndex: segmentIndex,
          sourceKind: 'thread',
          rawNumber: '',
          fractionLike: false,
          isThread: true,
          threadSpec: token.threadSpec,
        ));
        lastDraft = drafts.length - 1;
        tokens.add(SizeToken(
          text: token.threadSpec ?? token.text,
          type: 'thread',
          value: token.value,
          label: token.threadSpec,
        ));
        break;
      case _ScanKind.unit:
        if (lastDraft != null &&
            drafts[lastDraft].explicitUnit == SizeUnit.unknown) {
          drafts[lastDraft].explicitUnit = token.unit;
        }
        tokens.add(SizeToken(
          text: token.text,
          type: 'unit',
          unit: token.unit,
        ));
        break;
      case _ScanKind.multiplier:
        segmentIndex++;
        lastDraft = null;
        tokens.add(const SizeToken(text: '*', type: 'multiplier'));
        break;
      case _ScanKind.rangeMark:
        rangeIndex++;
        segmentIndex = 0;
        lastDraft = null;
        tokens.add(const SizeToken(text: '..', type: 'range'));
        break;
      case _ScanKind.orientation:
        orientations.add(
          _OrientItem(rangeIndex, segmentIndex, token.orientation!),
        );
        tokens.add(SizeToken(
          text: token.text,
          type: 'orientation',
          label: token.orientation,
        ));
        break;
      case _ScanKind.branch:
        branchQualifiers.add(token.branch!);
        qualifiers.add(SizeQualifier(
          type: 'branchCount',
          raw: token.text,
          value: token.branch,
        ));
        tokens.add(SizeToken(
          text: token.text,
          type: 'branchCount',
          value: token.branch,
        ));
        break;
      case _ScanKind.word:
        tokens.add(SizeToken(text: token.text, type: 'word'));
        break;
    }
  }

  if (drafts.isEmpty) {
    tokens.add(SizeToken(text: normalised, type: 'modelOrText'));
    return _simpleQuery(
      original: original,
      normalised: normalised,
      tokens: tokens,
      qualifiers: qualifiers,
      kind: SizeKind.modelOrText,
      key: 'text:${_keyText(working)}',
      value: null,
      unit: SizeUnit.unknown,
      reason: 'No dimensional number could be read from the input',
      flags: const ['non_dimensional_value'],
      measurement: SizeMeasurementType.modelOrNonDimensional,
    );
  }

  // Attach orientation words to the dimension in the same segment.
  for (final orient in orientations) {
    final idx = drafts.indexWhere((d) =>
        d.rangeIndex == orient.rangeIndex &&
        d.segmentIndex == orient.segmentIndex &&
        d.orientation == null);
    if (idx >= 0) drafts[idx].orientation = orient.value;
  }

  final rangeIndexSet = drafts.map((d) => d.rangeIndex).toSet();
  final isRange = rangeIndexSet.contains(0) &&
      rangeIndexSet.contains(1) &&
      drafts.any((d) => d.rangeIndex == 0) &&
      drafts.any((d) => d.rangeIndex == 1);
  final useDrafts = isRange
      ? drafts.where((d) => d.rangeIndex == 0 || d.rangeIndex == 1).toList()
      : drafts;

  final flags = <String>{};
  final options = _inferUnitOptions(useDrafts, brand, flags);

  // Cartesian product of unit options (usually one option per part).
  var combinations = <List<_UnitOption>>[< _UnitOption >[]];
  for (final partOptions in options) {
    final next = <List<_UnitOption>>[];
    for (final comboList in combinations) {
      for (final option in partOptions) {
        next.add([...comboList, option]);
      }
    }
    combinations = next;
  }
  if (combinations.isEmpty) combinations = <List<_UnitOption>>[< _UnitOption >[]];

  final normalDrafts = useDrafts.where((d) => !d.isThread).toList();
  final allBareIntegers = normalDrafts.isNotEmpty &&
      normalDrafts.every(
        (d) => !d.fractionLike && d.explicitUnit == SizeUnit.unknown,
      );
  final anyFractionLike = normalDrafts.any((d) => d.fractionLike);
  final ints = normalDrafts
      .where((d) => !d.fractionLike)
      .map((d) => d.value)
      .toList(growable: false);
  final smallLargePattern = allBareIntegers &&
      ints.length >= 2 &&
      ints.any((v) => v >= 16) &&
      ints.any((v) => v <= 9);
  final filterSameUnit = brand == null &&
      allBareIntegers &&
      !anyFractionLike &&
      !smallLargePattern &&
      ints.any((v) => v >= 10);

  final candidateByKey = <String, SizeCandidate>{};
  var order = 0;
  final orderByKey = <String, int>{};

  for (final combo in combinations) {
    if (combo.length != useDrafts.length) continue;
    final allParts = <SizePart>[];
    for (var i = 0; i < useDrafts.length; i++) {
      allParts.add(_buildPart(useDrafts[i], combo[i]));
    }
    final parts = isRange
        ? [
            for (var i = 0; i < allParts.length; i++)
              if (useDrafts[i].rangeIndex == 0) allParts[i],
          ]
        : allParts;
    final rangeToParts = isRange
        ? [
            for (var i = 0; i < allParts.length; i++)
              if (useDrafts[i].rangeIndex == 1) allParts[i],
          ]
        : const <SizePart>[];
    if (parts.isEmpty || (isRange && rangeToParts.isEmpty)) continue;

    if (filterSameUnit) {
      final firstUnit = parts.first.unit;
      final allSame = parts.every((p) => p.unit == firstUnit) &&
          rangeToParts.every((p) => p.unit == firstUnit);
      if (!allSame) continue;
    }

    final key = isRange
        ? 'range[${_partsKey(parts)}..${_partsKey(rangeToParts)}]'
        : _partsKey(parts);
    final primary = parts.firstWhere(
      (p) => !p.isThread,
      orElse: () => parts.first,
    );
    final kind = _kindForParts(isRange: isRange, parts: parts);
    final confidence = combo.isEmpty
        ? 0.0
        : combo.map((o) => o.confidence).reduce((a, b) => a + b) /
            combo.length;
    final reasonText = combo.map((o) => o.reason).toSet().join('; ');
    final candidate = SizeCandidate(
      value: primary.value,
      unit: primary.unit,
      valueMm: primary.valueMm,
      key: key,
      reason: reasonText,
      confidence: confidence,
      parts: parts,
      rangeToParts: rangeToParts,
      kind: kind,
    );
    if (!candidateByKey.containsKey(key)) {
      candidateByKey[key] = candidate;
      orderByKey[key] = order++;
    } else if (candidate.confidence > candidateByKey[key]!.confidence) {
      candidateByKey[key] = candidate;
    }
  }

  if (candidateByKey.isEmpty) {
    return _simpleQuery(
      original: original,
      normalised: normalised,
      tokens: tokens,
      qualifiers: qualifiers,
      kind: SizeKind.unknown,
      key: 'unknown:${_keyText(working)}',
      value: null,
      unit: SizeUnit.unknown,
      reason: 'Could not infer a dimension from the input',
      flags: const ['unparsed_size'],
      measurement: SizeMeasurementType.unknown,
      confidence: 0,
    );
  }

  final candidates = candidateByKey.values.toList();
  candidates.sort((a, b) {
    final byConfidence = b.confidence.compareTo(a.confidence);
    if (byConfidence != 0) return byConfidence;
    final byOrder = (orderByKey[a.key] ?? 0).compareTo(orderByKey[b.key] ?? 0);
    if (byOrder != 0) return byOrder;
    return a.key.compareTo(b.key);
  });

  final distinctKeys = candidates.map((c) => c.key).toSet();
  final ambiguous = distinctKeys.length > 1;
  final preferred = candidates.first;

  if (ambiguous) flags.add('ambiguous_unit');
  if (isRange) flags.add('range_envelope');
  if (useDrafts.any((d) => d.isThread)) flags.add('thread_designation');
  if (preferred.kind == SizeKind.thread) flags.add('thread_designation');

  final preferredKind = preferred.kind;
  SizeMeasurementType measurement;
  if (preferredKind == SizeKind.thread) {
    measurement = SizeMeasurementType.threadSize;
  } else if (isRange) {
    measurement = SizeMeasurementType.rangeEnvelope;
  } else if (preferredKind == SizeKind.millimetre &&
      preferred.parts.length == 1 &&
      preferred.parts.first.explicitUnit &&
      (preferred.parts.first.value ?? 0) >= 200) {
    measurement = SizeMeasurementType.lengthOrDimension;
    flags.add('length_dimension_suspected');
  } else {
    measurement = SizeMeasurementType.nominalSizeAsPrinted;
  }

  final kind = ambiguous ? SizeKind.ambiguous : preferredKind;
  final ambiguityNote = ambiguous
      ? 'Ambiguous size "$original": ${candidates.map((c) => c.key).join(" vs ")}. '
          'No single reading is assumed; choose a candidate (brand/category context or user confirmation).'
      : null;

  return SizeQuery(
    original: original,
    normalized: normalised,
    tokens: tokens,
    parts: preferred.parts,
    rangeToParts: preferred.rangeToParts,
    qualifiers: qualifiers,
    candidates: candidates,
    normalizedKey: preferred.key,
    ambiguous: ambiguous,
    ambiguityNote: ambiguityNote,
    kind: kind,
    unit: preferred.unit,
    value: preferred.value,
    measurementType: measurement,
    flags: flags.toList()..sort(),
    brandContext: brand,
    categoryContext: categoryId,
  );
}

String _keyText(String input) =>
    input.trim().replaceAll(RegExp(r'\s+'), '_');

SizeQuery _simpleQuery({
  required String original,
  required String normalised,
  required List<SizeToken> tokens,
  required List<SizeQualifier> qualifiers,
  required SizeKind kind,
  required String key,
  required double? value,
  required SizeUnit unit,
  required String reason,
  required List<String> flags,
  required SizeMeasurementType measurement,
  double confidence = 0.99,
  bool ambiguous = false,
  String? ambiguityNote,
}) {
  final factor = unit.millimetresPerUnit;
  final candidate = SizeCandidate(
    value: value,
    unit: unit,
    valueMm: factor == null || value == null ? null : value * factor,
    key: key,
    reason: reason,
    confidence: confidence,
    parts: const [],
    rangeToParts: const [],
    kind: kind,
  );
  return SizeQuery(
    original: original,
    normalized: normalised,
    tokens: tokens,
    parts: const [],
    rangeToParts: const [],
    qualifiers: qualifiers,
    candidates: [candidate],
    normalizedKey: key,
    ambiguous: ambiguous,
    ambiguityNote: ambiguityNote,
    kind: kind,
    unit: unit,
    value: value,
    measurementType: measurement,
    flags: flags,
  );
}
