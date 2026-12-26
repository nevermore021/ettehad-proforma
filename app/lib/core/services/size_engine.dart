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
  final String
  sourceKind; // integer | decimal | fraction | mixedNumber | thread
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
    this.approximateMatches = const [],
    this.message,
    this.brandId,
    this.categoryId,
    this.matchedInterpretationKeys = const [],
  });

  final String query;
  final SizeQuery parsed;
  final List<SizeMatch> matches;

  /// Rounded-nominal near matches that were NOT promoted into [matches]
  /// because exact / converted / listed-range hits existed in scope. They are
  /// always search hints (mm/cm query → inch row, within tolerance), never
  /// commercial equivalents. When [matches] itself is the near fallback, this
  /// list is the same set.
  final List<SizeMatch> approximateMatches;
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
    'approximate_matches': approximateMatches.map((m) => m.toJson()).toList(),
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
};

String? canonicalBrandId(String? input) {
  if (input == null) return null;
  final key = input.trim().toLowerCase().replaceAll('_', '-');
  if (key.isEmpty) return null;
  return _brandAliases[key] ??
      _brandAliases[input.trim()] ??
      (key == 'iran-ettehad' || key == 'azin' || key == 'newpipe' ? key : null);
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
  // Mixed number with the Persian conjunction: "7 و 1/4" → 7.25.
  s = s.replaceAllMapped(RegExp(r'(\d+)\s+و\s+(\d+)\s*/\s*(\d+)'), (m) {
    final mixed = int.parse(m[1]!) + int.parse(m[2]!) / int.parse(m[3]!);
    return ' ${formatSizeNumber(mixed)} ';
  });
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
  s = s.replaceAllMapped(RegExp(r'\b(\d+)\s*b\b'), (m) => ' branch${m[1]} ');
  // Metric thread designators: M10, M10*1".
  s = s.replaceAllMapped(RegExp(r'\bm(\d+)\b'), (m) => ' threadm${m[1]} ');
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
      qualifiers.add(
        SizeQualifier(type: 'branchCount', raw: content, value: value),
      );
      tokens.add(
        SizeToken(
          text: '($content)',
          type: 'qualifier',
          value: value,
          label: 'branchCount',
        ),
      );
      continue;
    }

    if (content.contains('طول')) {
      final number = RegExp(
        r'(\d+(?:\.\d+)?)\s*(mm|cm|in|inch|"|اینچ|میلی\s*متر|سانتی\s*متر|سانت|میل)',
      ).firstMatch(content);
      if (number != null) {
        final value = double.parse(number.group(1)!);
        final unit = _unitFromQualifierText(number.group(2)!);
        qualifiers.add(
          SizeQualifier(
            type: 'length',
            raw: content,
            value: value,
            unit: unit,
            label: 'طول توپیچ',
          ),
        );
        tokens.add(
          SizeToken(
            text: '($content)',
            type: 'qualifier',
            value: value,
            unit: unit,
            label: 'length',
          ),
        );
      } else {
        qualifiers.add(SizeQualifier(type: 'length', raw: content));
        tokens.add(
          SizeToken(text: '($content)', type: 'qualifier', label: 'length'),
        );
      }
      continue;
    }

    if (content.startsWith('طرح')) {
      final label = content
          .replaceFirst(RegExp(r'^طرح\s*'), '')
          .trim()
          .toUpperCase();
      qualifiers.add(SizeQualifier(type: 'series', raw: content, label: label));
      tokens.add(
        SizeToken(
          text: '($content)',
          type: 'qualifier',
          label: 'series:$label',
        ),
      );
      continue;
    }

    qualifiers.add(SizeQualifier(type: 'text', raw: content));
    tokens.add(SizeToken(text: '($content)', type: 'qualifier', label: 'text'));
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
  SizeUnit explicitUnit = SizeUnit.unknown;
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
        final mixed = RegExp(r'^(\d+)\s+(\d+)\s*/\s*(\d+)$')
            .firstMatch(compact);
        if (mixed == null) continue;
        value =
            int.parse(mixed.group(1)!) +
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
      out.add(
        _ScanTok(
          kind: _ScanKind.number,
          text: compact,
          value: value,
          rawNumber: rawNumber,
          fractionLike: fractionLike,
          sourceKind: sourceKind,
        ),
      );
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
      out.add(
        const _ScanTok(kind: _ScanKind.unit, text: '"', unit: SizeUnit.inch),
      );
      continue;
    }
    final word = (match.group(4) ?? match.group(5) ?? '').trim();
    if (word.isEmpty) continue;
    final unitCode = _unitWords[word];
    if (unitCode != null) {
      out.add(
        _ScanTok(
          kind: _ScanKind.unit,
          text: word,
          unit: sizeUnitFromCode(unitCode),
        ),
      );
      continue;
    }
    final orientation = _orientationWords[word];
    if (orientation != null) {
      out.add(
        _ScanTok(
          kind: _ScanKind.orientation,
          text: word,
          orientation: orientation,
        ),
      );
      continue;
    }
    if (word.startsWith('threadm')) {
      final digits = word.substring('threadm'.length);
      final value = double.tryParse(digits);
      if (value != null) {
        out.add(
          _ScanTok(
            kind: _ScanKind.thread,
            text: word,
            value: value,
            sourceKind: 'thread',
            threadSpec: 'M$digits',
          ),
        );
        continue;
      }
    }
    if (word.startsWith('branch')) {
      final digits = word.substring('branch'.length);
      final value = double.tryParse(digits);
      if (value != null) {
        out.add(
          _ScanTok(
            kind: _ScanKind.branch,
            text: word,
            value: value,
            branch: value,
          ),
        );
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
        reason:
            '$value read as nominal inch (short bare value; Iran Ettehad list uses bare inch sizes)',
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
        reason:
            '$value read as nominal inch (Iran Ettehad bare-inch alternative)',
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
  final anyExplicitInch = normal.any((d) => d.explicitUnit == SizeUnit.inch);
  final anyExplicitMm = normal.any(
    (d) => d.explicitUnit == SizeUnit.millimetre,
  );
  final anyExplicitCm = normal.any(
    (d) => d.explicitUnit == SizeUnit.centimetre,
  );
  final anyExplicitMetric = anyExplicitMm || anyExplicitCm;
  final allBare = normal.every((d) => d.explicitUnit == SizeUnit.unknown);
  final anyBig = ints.any((v) => v >= 25);
  final anyMid = ints.any((v) => v >= 10 && v < 25);
  final anySmall = ints.any((v) => v <= 9);
  final anyFractionLike = normal.any((d) => d.fractionLike);
  final hasRange = drafts.any((d) => d.rangeIndex == 1);
  final smallLargePattern =
      allBare &&
      !hasRange &&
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
          reason: '${draft.text} has an explicit ${unit.code} marker',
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
            reason: '2/5 is the decimal-slash form of 2.5 in the Iran Ettehad price list (sequence 2, 2/5, 3 … 10 with 5"/6"/8" rows)',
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
            reason: '2/5 read as 2.5 inch (decimal-slash convention used by Iran Ettehad lists)',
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
            reason: 'small bare value in an inch×mm combo → inch (Azin bushing 4"×110 pattern; the PDF text layer prints "4*110 while the JSON raw size drops the mark)',
          ),
          _UnitOption(
            value: draft.value,
            unit: SizeUnit.millimetre,
            confidence: 0.32,
            reason: 'alternative literal all-millimetre reading of the small bare value',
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
          kindHint:
              draft.sourceKind == 'fraction' ||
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
            reason: '${draft.text} alternative literal all-millimetre reading',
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

SizeKind _kindForParts({required bool isRange, required List<SizePart> parts}) {
  if (isRange) return SizeKind.range;
  if (parts.length > 1) return SizeKind.combo;
  final part = parts.single;
  if (part.isThread) return SizeKind.thread;
  if (part.kindHint != null && !part.explicitUnit) {
    return part.kindHint!;
  }
  return switch (part.unit) {
    SizeUnit.inch =>
      part.explicitUnit
          ? SizeKind.nominalInch
          : (part.sourceKind == 'integer'
                ? SizeKind.nominalInch
                : SizeKind.fraction),
    SizeUnit.millimetre => SizeKind.millimetre,
    SizeUnit.centimetre => SizeKind.centimetre,
    SizeUnit.unknown => SizeKind.unknown,
  };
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
    tokens.add(
      SizeToken(
        text: normalised,
        type: 'branchCount',
        value: count,
        label: 'manifold branch count',
      ),
    );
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

  final modelOnly = RegExp(r'^(tf-\d+|دیجیتال\s+\d+)$').firstMatch(working);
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
      reason: 'Catalog "size" field holds a colour/accessory name, not a pipe dimension',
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
        drafts.add(
          _PartDraft(
            text: token.text,
            value: token.value!,
            rangeIndex: rangeIndex,
            segmentIndex: segmentIndex,
            sourceKind: token.sourceKind,
            rawNumber: token.rawNumber,
            fractionLike: token.fractionLike,
          ),
        );
        lastDraft = drafts.length - 1;
        tokens.add(
          SizeToken(
            text: token.text,
            type: token.sourceKind,
            value: token.value,
            label: token.rawNumber == '2/5' ? 'two-fifths-or-2.5' : null,
          ),
        );
        break;
      case _ScanKind.thread:
        drafts.add(
          _PartDraft(
            text: token.threadSpec ?? token.text,
            value: token.value!,
            rangeIndex: rangeIndex,
            segmentIndex: segmentIndex,
            sourceKind: 'thread',
            rawNumber: '',
            fractionLike: false,
            isThread: true,
            threadSpec: token.threadSpec,
          ),
        );
        lastDraft = drafts.length - 1;
        tokens.add(
          SizeToken(
            text: token.threadSpec ?? token.text,
            type: 'thread',
            value: token.value,
            label: token.threadSpec,
          ),
        );
        break;
      case _ScanKind.unit:
        if (lastDraft != null &&
            drafts[lastDraft].explicitUnit == SizeUnit.unknown) {
          drafts[lastDraft].explicitUnit = token.unit;
        }
        tokens.add(SizeToken(text: token.text, type: 'unit', unit: token.unit));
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
        tokens.add(
          SizeToken(
            text: token.text,
            type: 'orientation',
            label: token.orientation,
          ),
        );
        break;
      case _ScanKind.branch:
        branchQualifiers.add(token.branch!);
        qualifiers.add(
          SizeQualifier(
            type: 'branchCount',
            raw: token.text,
            value: token.branch,
          ),
        );
        tokens.add(
          SizeToken(text: token.text, type: 'branchCount', value: token.branch),
        );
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
    final idx = drafts.indexWhere(
      (d) =>
          d.rangeIndex == orient.rangeIndex &&
          d.segmentIndex == orient.segmentIndex &&
          d.orientation == null,
    );
    if (idx >= 0) drafts[idx].orientation = orient.value;
  }

  final rangeIndexSet = drafts.map((d) => d.rangeIndex).toSet();
  final isRange =
      rangeIndexSet.contains(0) &&
      rangeIndexSet.contains(1) &&
      drafts.any((d) => d.rangeIndex == 0) &&
      drafts.any((d) => d.rangeIndex == 1);
  final useDrafts = isRange
      ? drafts.where((d) => d.rangeIndex == 0 || d.rangeIndex == 1).toList()
      : drafts;

  final flags = <String>{};
  final options = _inferUnitOptions(useDrafts, brand, flags);

  // Cartesian product of unit options (usually one option per part).
  var combinations = <List<_UnitOption>>[<_UnitOption>[]];
  for (final partOptions in options) {
    final next = <List<_UnitOption>>[];
    for (final comboList in combinations) {
      for (final option in partOptions) {
        next.add([...comboList, option]);
      }
    }
    combinations = next;
  }
  if (combinations.isEmpty) combinations = <List<_UnitOption>>[<_UnitOption>[]];

  final normalDrafts = useDrafts.where((d) => !d.isThread).toList();
  final allBareIntegers =
      normalDrafts.isNotEmpty &&
      normalDrafts.every(
        (d) => !d.fractionLike && d.explicitUnit == SizeUnit.unknown,
      );
  final anyFractionLike = normalDrafts.any((d) => d.fractionLike);
  final ints = normalDrafts
      .where((d) => !d.fractionLike)
      .map((d) => d.value)
      .toList(growable: false);
  final hasRange = useDrafts.any((d) => d.rangeIndex == 1);
  final smallLargePattern =
      allBareIntegers &&
      !hasRange &&
      ints.length >= 2 &&
      ints.any((v) => v >= 16) &&
      ints.any((v) => v <= 9);
  final filterSameUnit =
      brand == null &&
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
      final allSame =
          parts.every((p) => p.unit == firstUnit) &&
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
        : combo.map((o) => o.confidence).reduce((a, b) => a + b) / combo.length;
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
  final preferredUnits = <SizeUnit>{
    for (final part in preferred.parts)
      if (!part.isThread && part.unit != SizeUnit.unknown) part.unit,
    for (final part in preferred.rangeToParts)
      if (!part.isThread && part.unit != SizeUnit.unknown) part.unit,
  };
  if (preferredUnits.length > 1) flags.add('mixed_unit_combo');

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

String _keyText(String input) => input.trim().replaceAll(RegExp(r'\s+'), '_');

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

// ---------------------------------------------------------------------------
// Matching internals
// ---------------------------------------------------------------------------

class _TierResult {
  const _TierResult({
    required this.type,
    required this.score,
    required this.reason,
    required this.needsConfirmation,
    required this.interpretationKey,
  });
  final SizeMatchType type;
  final double score;
  final String reason;
  final bool needsConfirmation;
  final String interpretationKey;
}

class _RefEval {
  const _RefEval({this.exactOrNear, this.range});
  final _TierResult? exactOrNear;
  final _TierResult? range;
}

bool _orientationsCompatible(List<SizePart> query, List<SizePart> reference) {
  if (query.length != reference.length) return false;
  for (var i = 0; i < query.length; i++) {
    final q = query[i].orientation;
    if (q != null && q != reference[i].orientation) return false;
  }
  return true;
}

bool _qualifiersCompatible(
  List<SizeQualifier> query,
  List<SizeQualifier> reference,
) {
  for (final q in query) {
    if (q.type != 'branchCount' && q.type != 'length' && q.type != 'series') {
      continue;
    }
    var found = false;
    for (final r in reference) {
      if (r.type != q.type) continue;
      if (q.type == 'branchCount') {
        found = q.value?.toInt() == r.value?.toInt();
      } else if (q.type == 'length') {
        final qm = q.value == null
            ? null
            : q.value! * (q.unit.millimetresPerUnit ?? 1.0);
        final rm = r.value == null
            ? null
            : r.value! * (r.unit.millimetresPerUnit ?? 1.0);
        found = qm != null && rm != null && (qm - rm).abs() < 1e-6;
      } else {
        found =
            (q.label ?? q.raw).toLowerCase() ==
            (r.label ?? r.raw).toLowerCase();
      }
      if (found) break;
    }
    if (!found) return false;
  }
  return true;
}

bool _sameUnits(List<SizePart> a, List<SizePart> b) {
  if (a.length != b.length) return false;
  for (var i = 0; i < a.length; i++) {
    if (a[i].isThread != b[i].isThread) return false;
    if (a[i].isThread) continue;
    if (a[i].unit != b[i].unit) return false;
  }
  return true;
}

String _candidateText(SizeCandidate candidate) {
  final base = candidate.parts.map((p) => p.text).join(' × ');
  if (!candidate.isRange) return base;
  return '$base تا ${candidate.rangeToParts.map((p) => p.text).join(' × ')}';
}

/// Compares two *interpretations* in the same brand+category group.
///
/// Tiers, in order:
///  1. exact key (same mathematical mm) → exactNormalized / unitConversion
///  2. near-nominal fallback: mm/cm query → inch catalog row within tolerance,
///     only if every part is within tolerance and at least one part differs.
///     This is a search hint, never a declared equivalence.
_TierResult? _tierPair(
  SizeCandidate query,
  SizeCandidate reference,
  double tolerance,
) {
  if (query.isRange != reference.isRange) return null;

  if (query.isRange && reference.isRange) {
    if (query.key != reference.key) return null;
    final sameUnits =
        _sameUnits(query.parts, reference.parts) &&
        _sameUnits(query.rangeToParts, reference.rangeToParts);
    if (sameUnits) {
      return _TierResult(
        type: SizeMatchType.exactNormalized,
        score: 0.97,
        reason:
            'Exact range match after normalisation: ${_candidateText(query)} ≡ ${_candidateText(reference)} (${query.key}).',
        needsConfirmation: false,
        interpretationKey: query.key,
      );
    }
    return _TierResult(
      type: SizeMatchType.unitConversion,
      score: 0.93,
      reason:
          'Mathematical unit conversion of the range: ${_candidateText(query)} ≡ ${_candidateText(reference)} (1 in = 25.4 mm, 1 cm = 10 mm). Conversion only, not a commercial standard equivalence.',
      needsConfirmation: false,
      interpretationKey: query.key,
    );
  }

  if (query.parts.length != reference.parts.length) return null;
  if (!_orientationsCompatible(query.parts, reference.parts)) return null;
  for (var i = 0; i < query.parts.length; i++) {
    final qp = query.parts[i];
    final rp = reference.parts[i];
    if (qp.isThread != rp.isThread) return null;
    if (qp.isThread &&
        (qp.threadDesignation ?? '').toLowerCase() !=
            (rp.threadDesignation ?? '').toLowerCase()) {
      return null;
    }
  }

  if (query.key == reference.key) {
    if (_sameUnits(query.parts, reference.parts)) {
      return _TierResult(
        type: SizeMatchType.exactNormalized,
        score: 0.97,
        reason:
            'Exact size match after normalisation: ${_candidateText(query)} ≡ ${_candidateText(reference)} (same canonical key ${query.key}).',
        needsConfirmation: false,
        interpretationKey: query.key,
      );
    }
    return _TierResult(
      type: SizeMatchType.unitConversion,
      score: 0.93,
      reason:
          'Mathematical unit conversion: ${_candidateText(query)} ≡ ${_candidateText(reference)} (1 in = 25.4 mm, 1 cm = 10 mm). Conversion only, not a commercial/standard equivalence.',
      needsConfirmation: false,
      interpretationKey: query.key,
    );
  }

  // Rounded-nominal fallback. Deliberately asymmetric: a mm/cm query may
  // hint at an inch catalog row (e.g. 25 mm → 1"), but an inch query never
  // silently maps to a millimetre pipe size (e.g. 1" ↛ 25 mm pipe).
  var anyDiff = false;
  var anyNear = false;
  var maxDiff = 0.0;
  for (var i = 0; i < query.parts.length; i++) {
    final qp = query.parts[i];
    final rp = reference.parts[i];
    if (qp.isThread) continue;
    final qmm = qp.valueMm;
    final rmm = rp.valueMm;
    if (qmm == null || rmm == null) return null;
    final diff = (qmm - rmm).abs();
    if (diff <= 1e-6 && qp.unit == rp.unit) continue;
    anyDiff = true;
    if (diff > maxDiff) maxDiff = diff;
    final queryIsMetric =
        qp.unit == SizeUnit.millimetre || qp.unit == SizeUnit.centimetre;
    if (!(queryIsMetric && rp.unit == SizeUnit.inch)) return null;
    if (diff > tolerance + 1e-9) return null;
    anyNear = true;
  }
  if (!anyDiff || !anyNear) return null;
  return _TierResult(
    type: SizeMatchType.nearNominal,
    score: 0.78,
    reason:
        'Rounded-nominal proximity: ${_candidateText(query)} ≈ ${_candidateText(reference)} '
        '(largest difference ${formatSizeNumber(maxDiff)} mm, tolerance ${formatSizeNumber(tolerance)} mm). '
        'mm/cm query → inch catalog row fallback only; search hint, NOT an official or commercial equivalence. Confirm with the customer.',
    needsConfirmation: true,
    interpretationKey: query.key,
  );
}

/// A point inside an explicitly listed range row. Range rows in the catalogs
/// are printed as "from تا to" (e.g. 10"*4" تا 10"*8") and are kept verbatim;
/// coverage is only a hint and always needs confirmation.
_TierResult? _rangeCoverage(SizeCandidate query, SizeCandidate reference) {
  if (query.isRange == reference.isRange) return null;
  final range = query.isRange ? query : reference;
  final point = query.isRange ? reference : query;
  if (point.parts.length != range.parts.length ||
      range.parts.length != range.rangeToParts.length) {
    return null;
  }
  if (point.parts.any((p) => p.isThread) ||
      range.parts.any((p) => p.isThread) ||
      range.rangeToParts.any((p) => p.isThread)) {
    return null;
  }
  for (var i = 0; i < point.parts.length; i++) {
    final pm = point.parts[i].valueMm;
    final a = range.parts[i].valueMm;
    final b = range.rangeToParts[i].valueMm;
    if (pm == null || a == null || b == null) return null;
    final low = math.min(a, b) - 1e-6;
    final high = math.max(a, b) + 1e-6;
    if (pm < low || pm > high) return null;
  }
  final rangeKey = range.key;
  final pointKey = point.key;
  return _TierResult(
    type: SizeMatchType.rangeCover,
    score: 0.62,
    reason:
        'Listed size range covers the requested size: $pointKey is inside $rangeKey. '
        'The catalog range row is kept verbatim; confirm the exact branch/end size before ordering.',
    needsConfirmation: true,
    interpretationKey: query.key,
  );
}

int? _branchCountOf(SizeQuery parsed) {
  if (parsed.kind == SizeKind.branchCount) return parsed.value?.toInt();
  for (final qualifier in parsed.qualifiers) {
    if (qualifier.type == 'branchCount') return qualifier.value?.toInt();
  }
  return null;
}

String _referenceKey(SizeReference ref) =>
    '${ref.brandId}::${ref.categoryId}::${ref.variantId}';

int _brandRank(String brandId) {
  const order = ['azin', 'iran-ettehad', 'newpipe'];
  final index = order.indexOf(brandId);
  return index < 0 ? 99 : index;
}

int _compareMatches(SizeMatch a, SizeMatch b) {
  final byScore = b.score.compareTo(a.score);
  if (byScore != 0) return byScore;
  final byBrand = _brandRank(a.brandId).compareTo(_brandRank(b.brandId));
  if (byBrand != 0) return byBrand;
  final byCategory = a.categoryId.compareTo(b.categoryId);
  if (byCategory != 0) return byCategory;
  return a.reference.variantId.compareTo(b.reference.variantId);
}

List<String> _interpretationKeys(List<SizeMatch> matches) {
  final keys = <String>[];
  for (final match in matches) {
    if (!keys.contains(match.interpretationKey)) {
      keys.add(match.interpretationKey);
    }
  }
  return keys;
}

String _matchInterpretationKey(SizeQuery query, SizeReference ref) {
  for (final candidate in query.candidates) {
    if (candidate.key == ref.normalizedKey) return candidate.key;
  }
  for (final referenceCandidate in ref.parsed.candidates) {
    for (final candidate in query.candidates) {
      if (candidate.key == referenceCandidate.key) return candidate.key;
    }
  }
  return query.normalizedKey;
}

_RefEval _evaluateReference(
  SizeReference ref,
  SizeQuery query,
  String normalisedQuery,
  double tolerance,
) {
  // 1) Exact raw string first (after light digit/quote/space normalisation).
  if (_normaliseSizeText(ref.rawSize) == normalisedQuery) {
    return _RefEval(
      exactOrNear: _TierResult(
        type: SizeMatchType.exactRaw,
        score: 1.0,
        reason:
            'Exact catalog size string "${ref.rawSize}" in ${ref.categoryId} (normalised comparison); original input preserved.',
        needsConfirmation: false,
        interpretationKey: _matchInterpretationKey(query, ref),
      ),
    );
  }

  // Qualifiers that the query explicitly states must exist on the row
  // (branch count, hex-socket length, طرح B); missing query qualifiers are
  // wildcards. This is how "1/2\"" returns all six hex lengths while
  // "1/2" (طول توپیچ 25mm)" selects one.
  if (!_qualifiersCompatible(query.qualifiers, ref.parsed.qualifiers)) {
    return const _RefEval();
  }

  _TierResult? bestExactOrNear;
  _TierResult? bestRange;
  for (final queryCandidate in query.candidates) {
    for (final referenceCandidate in ref.parsed.candidates) {
      final tier = _tierPair(queryCandidate, referenceCandidate, tolerance);
      if (tier != null) {
        if (bestExactOrNear == null || tier.score > bestExactOrNear.score) {
          bestExactOrNear = tier;
        }
      }
      final range = _rangeCoverage(queryCandidate, referenceCandidate);
      if (range != null) {
        if (bestRange == null || range.score > bestRange.score) {
          bestRange = range;
        }
      }
    }
  }
  return _RefEval(exactOrNear: bestExactOrNear, range: bestRange);
}

// ---------------------------------------------------------------------------
// SizeStandardizer
// ---------------------------------------------------------------------------

/// Runtime-built size standardisation index.
///
/// Build it from the real catalogs:
/// ```dart
/// final standardizer = SizeStandardizer.fromCatalogs([azin, iranEttehad, newpipe]);
/// final result = standardizer.match('25 mm', brand: 'newpipe', categoryId: 'threaded-female-socket');
/// ```
/// Matching is always scoped to the requested brand+category group; omitting
/// the category searches every group independently (never across groups).
class SizeStandardizer {
  SizeStandardizer._({
    required this.catalogs,
    required this.references,
    required this.brandNames,
    required this.sourceFiles,
    required this.nearNominalToleranceMm,
    required this._byBrand,
    required this._byBrandCategory,
    required this._byVariantKey,
  });

  factory SizeStandardizer.fromCatalogs(
    List<Catalog> catalogs, {
    double nearNominalToleranceMm = kDefaultNearNominalToleranceMm,
    Map<String, String> sourceFiles = const {},
  }) {
    final references = <SizeReference>[];
    final brandNames = <String, String>{};
    final resolvedSourceFiles = <String, String>{};
    final byBrand = <String, List<SizeReference>>{};
    final byBrandCategory = <String, Map<String, List<SizeReference>>>{};
    final byVariantKey = <String, SizeReference>{};

    for (final catalog in catalogs) {
      final brandId = catalog.brandId;
      final brandName = _canonicalBrandNames[brandId] ?? catalog.brand;
      final catalogFile =
          sourceFiles[brandId] ??
          'backend/wordpress-plugin/data/catalog.$brandId.json';
      brandNames[brandId] = brandName;
      resolvedSourceFiles[brandId] = catalogFile;
      byBrand.putIfAbsent(brandId, () => []);
      byBrandCategory.putIfAbsent(brandId, () => {});

      for (final category in catalog.categories) {
        final list = byBrandCategory[brandId]!.putIfAbsent(
          category.id,
          () => [],
        );
        for (final variant in category.variants) {
          final parsed = parseSize(
            variant.size,
            brandId: brandId,
            categoryId: category.id,
            categoryTitle: category.title,
          );
          final flags = <String>{...parsed.flags};
          if (brandId == 'iran-ettehad' &&
              (category.id == 'reducer-mm' || category.id == 'tee-mm')) {
            flags.add(
              'category_label_conflict_category_says_mm_but_values_are_nominal_inch',
            );
          }
          final reviewFlags = const {
            'ambiguous_unit',
            'raw_missing_inch_mark_pdf_confirms',
            'length_dimension_suspected',
            'thread_designation',
            'unparsed_size',
            'category_label_conflict_category_says_mm_but_values_are_nominal_inch',
          };
          String status;
          if (parsed.ambiguous) {
            status = 'ambiguous_size';
          } else if (parsed.kind == SizeKind.branchCount ||
              parsed.kind == SizeKind.modelOrText) {
            status = 'non_dimensional_value';
          } else if (parsed.isRange) {
            status = 'range_envelope_review';
          } else if (parsed.measurementType ==
                  SizeMeasurementType.lengthOrDimension ||
              flags.any(reviewFlags.contains)) {
            status = 'needs_review';
          } else {
            status = 'parsed_from_catalog';
          }
          final confidence = parsed.preferred.confidence;
          final confidenceLabel = confidence >= 0.8
              ? 'high'
              : (confidence >= 0.6 ? 'medium' : 'low');
          final reference = SizeReference(
            brandId: brandId,
            brandName: brandName,
            catalogFile: catalogFile,
            categoryId: category.id,
            categoryTitle: category.title,
            categoryGroup: category.group,
            variantId: variant.id,
            variantCode: variant.code,
            rawSize: variant.size,
            parsed: parsed,
            normalizedKey: parsed.normalizedKey,
            kind: parsed.kind,
            measurementType: parsed.measurementType,
            parts: parsed.parts,
            rangeToParts: parsed.rangeToParts,
            flags: flags.toList()..sort(),
            status: status,
            confidence: confidence,
            confidenceLabel: confidenceLabel,
            dn: kUnknownStandardValue,
            nps: kUnknownStandardValue,
            od: kUnknownStandardValue,
            standardReference: kStandardReferenceNote,
            category: category,
            variant: variant,
          );
          references.add(reference);
          byBrand[brandId]!.add(reference);
          list.add(reference);
          byVariantKey['$brandId::${category.id}::${variant.id}'] = reference;
        }
      }
    }

    return SizeStandardizer._(
      catalogs: List.unmodifiable(catalogs),
      references: List.unmodifiable(references),
      brandNames: Map.unmodifiable(brandNames),
      sourceFiles: Map.unmodifiable(resolvedSourceFiles),
      nearNominalToleranceMm: nearNominalToleranceMm,
      byBrand: byBrand,
      byBrandCategory: byBrandCategory,
      byVariantKey: byVariantKey,
    );
  }

  final List<Catalog> catalogs;
  final List<SizeReference> references;
  final Map<String, String> brandNames;
  final Map<String, String> sourceFiles;
  final double nearNominalToleranceMm;
  final Map<String, List<SizeReference>> _byBrand;
  final Map<String, Map<String, List<SizeReference>>> _byBrandCategory;
  final Map<String, SizeReference> _byVariantKey;

  List<BrandSizeStats>? _statsCache;
  List<SizeConflict>? _conflictsCache;

  List<String> get brandIds => _byBrand.keys.toList(growable: false);

  Map<String, List<String>> get categoryIdsByBrand => {
    for (final entry in _byBrandCategory.entries)
      entry.key: entry.value.keys.toList(growable: false),
  };

  List<SizeReference> referencesFor({String? brand, String? categoryId}) {
    final brandId = canonicalBrandId(brand);
    final category = categoryId == null || categoryId == 'all'
        ? null
        : categoryId;
    if (brandId != null && category != null) {
      return List.unmodifiable(
        _byBrandCategory[brandId]?[category] ?? const [],
      );
    }
    if (brandId != null) {
      return List.unmodifiable(_byBrand[brandId] ?? const []);
    }
    if (category != null) {
      return List.unmodifiable([
        for (final refs in _byBrand.values)
          ...refs.where((ref) => ref.categoryId == category),
      ]);
    }
    return references;
  }

  SizeReference? referenceForVariant(String brandId, String variantId) {
    final canonical = canonicalBrandId(brandId) ?? brandId;
    for (final entry in _byVariantKey.entries) {
      if (entry.key.startsWith('$canonical::') &&
          entry.value.variantId == variantId) {
        return entry.value;
      }
    }
    return null;
  }

  /// Matches [query] inside the requested brand / category scope.
  ///
  ///  * exact catalog string → score 1.00
  ///  * exact normalised size → 0.97
  ///  * mathematical unit conversion → 0.93
  ///  * explicit range coverage → 0.62 (needsConfirmation)
  ///  * rounded-nominal fallback → 0.78 (needsConfirmation; only when no
  ///    exact/converted/range hit exists in the scope)
  SizeSearchResult match(String query, {String? brand, String? categoryId}) {
    final rawBrand = brand?.trim();
    String? brandId;
    if (rawBrand != null &&
        rawBrand.isNotEmpty &&
        rawBrand.toLowerCase() != 'all') {
      brandId = canonicalBrandId(rawBrand);
      if (brandId == null || !_byBrand.containsKey(brandId)) {
        final parsed = parseSize(query, categoryId: categoryId);
        return SizeSearchResult(
          query: query,
          parsed: parsed,
          matches: const [],
          message:
              'Unknown brand "$brand". Known brands: ${_byBrand.keys.join(", ")}.',
          categoryId: categoryId,
        );
      }
    }

    var category = categoryId?.trim(); // ignore: prefer_final_locals
    if (category != null &&
        (category.isEmpty || category.toLowerCase() == 'all')) {
      category = null;
    }

    // If the category occurs in exactly one loaded brand, use that brand as
    // parser context (e.g. categoryId: 'cap' → Iran Ettehad bare-inch sizes).
    String? parseBrand = brandId;
    if (parseBrand == null && category != null) {
      final withCategory = <String>[];
      for (final entry in _byBrandCategory.entries) {
        if (entry.value.containsKey(category)) withCategory.add(entry.key);
      }
      if (withCategory.length == 1) parseBrand = withCategory.single;
    }

    final parsed = parseSize(query, brandId: parseBrand, categoryId: category);

    List<SizeReference> scope;
    if (brandId != null && category != null) {
      scope = _byBrandCategory[brandId]?[category] ?? const [];
    } else if (brandId != null) {
      scope = _byBrand[brandId] ?? const [];
    } else if (category != null) {
      scope = [
        for (final refs in _byBrand.values)
          ...refs.where((ref) => ref.categoryId == category),
      ];
    } else {
      scope = references;
    }

    if (parsed.isEmpty) {
      return SizeSearchResult(
        query: query,
        parsed: parsed,
        matches: const [],
        message: 'Enter a size (inch, mm, cm, fraction, Persian words, or a combination such as 20×1/2).',
        brandId: brandId,
        categoryId: category,
      );
    }

    if (scope.isEmpty) {
      final String message;
      if (brandId != null && category != null) {
        message =
            'Category "$category" was not found under brand "$brandId" (or it has no variants).';
      } else if (category != null) {
        message = 'Category "$category" was not found in any loaded catalog.';
      } else {
        message =
            'No catalog rows are loaded for ${_scopeLabel(brandId, category)}.';
      }
      return SizeSearchResult(
        query: query,
        parsed: parsed,
        matches: const [],
        message: message,
        brandId: brandId,
        categoryId: category,
      );
    }

    final normalisedQuery = _normaliseSizeText(query);

    // ---- Branch counts are not diameters: match "Nb" exactly / as qualifier
    if (parsed.kind == SizeKind.branchCount) {
      final branchValue = parsed.value?.toInt();
      final byVariant = <String, SizeMatch>{};
      for (final ref in scope) {
        SizeMatch? match;
        if (_normaliseSizeText(ref.rawSize) == normalisedQuery) {
          match = SizeMatch(
            reference: ref,
            type: SizeMatchType.exactRaw,
            score: 1.0,
            reason:
                'Exact catalog size string "${ref.rawSize}" (a manifold branch count, not a pipe diameter).',
            needsConfirmation: false,
            interpretationKey: _matchInterpretationKey(parsed, ref),
          );
        } else if (branchValue != null &&
            _branchCountOf(ref.parsed) == branchValue) {
          match = SizeMatch(
            reference: ref,
            type: SizeMatchType.branchQualifier,
            score: 0.80,
            reason:
                'Branch-count match: "${ref.rawSize}" carries (${branchValue}b) as a manifold branch count, not a pipe diameter.',
            needsConfirmation: false,
            interpretationKey: parsed.normalizedKey,
          );
        }
        if (match != null) byVariant[_referenceKey(ref)] = match;
      }
      final matches = byVariant.values.toList()..sort(_compareMatches);
      final String? message;
      if (matches.isEmpty) {
        message =
            'No manifold branch count "${branchValue}b" found in ${_scopeLabel(brandId, category)}. Branch counts are not pipe diameters; use a different size or record a custom item.';
      } else {
        message =
            'Branch count ${branchValue}b is a manifold branch count, not a pipe diameter; results include exact "Nb" rows and rows whose parenthetical is (${branchValue}b).';
      }
      return SizeSearchResult(
        query: query,
        parsed: parsed,
        matches: List.unmodifiable(matches),
        message: message,
        brandId: brandId,
        categoryId: category,
        matchedInterpretationKeys: _interpretationKeys(matches),
      );
    }

    final exactByVariant = <String, SizeMatch>{};
    final rangeByVariant = <String, SizeMatch>{};
    final nearByVariant = <String, SizeMatch>{};
    for (final ref in scope) {
      final evaluation = _evaluateReference(
        ref,
        parsed,
        normalisedQuery,
        nearNominalToleranceMm,
      );
      final tier = evaluation.exactOrNear;
      if (tier != null) {
        final match = SizeMatch(
          reference: ref,
          type: tier.type,
          score: tier.score,
          reason: tier.reason,
          needsConfirmation: tier.needsConfirmation,
          interpretationKey: tier.interpretationKey,
        );
        if (tier.type == SizeMatchType.nearNominal) {
          nearByVariant[_referenceKey(ref)] = match;
        } else {
          exactByVariant[_referenceKey(ref)] = match;
        }
      }
      final rangeTier = evaluation.range;
      if (rangeTier != null) {
        rangeByVariant[_referenceKey(ref)] = SizeMatch(
          reference: ref,
          type: rangeTier.type,
          score: rangeTier.score,
          reason: rangeTier.reason,
          needsConfirmation: rangeTier.needsConfirmation,
          interpretationKey: rangeTier.interpretationKey,
        );
      }
    }

    final chosen = <SizeMatch>[];
    if (exactByVariant.isNotEmpty) {
      chosen.addAll(exactByVariant.values);
    } else if (rangeByVariant.isNotEmpty) {
      chosen.addAll(rangeByVariant.values);
    } else {
      chosen.addAll(nearByVariant.values);
    }
    final nearHints = nearByVariant.values.toList()..sort(_compareMatches);
    // De-duplicate by variant, keeping the strongest tier.
    final merged = <String, SizeMatch>{};
    for (final match in chosen) {
      final key = _referenceKey(match.reference);
      final existing = merged[key];
      if (existing == null || match.score > existing.score) {
        merged[key] = match;
      }
    }
    final matches = merged.values.toList()..sort(_compareMatches);

    final onlyNear =
        matches.isNotEmpty &&
        matches.every((m) => m.type == SizeMatchType.nearNominal);
    final onlyRange =
        matches.isNotEmpty &&
        matches.every((m) => m.type == SizeMatchType.rangeCover);

    String? message;
    if (matches.isEmpty) {
      final parsedKeys = parsed.candidates
          .map((c) => c.key)
          .toSet()
          .join(' / ');
      message =
          'No catalog size match in ${_scopeLabel(brandId, category)} for "$query". '
          'Parsed as $parsedKeys; no cross-category or cross-brand numeric substitution was made. '
          'Keep the original input and record it as a CustomSize (or choose another brand/category).';
    } else if (parsed.ambiguous) {
      final keysText = parsed.candidates.map((c) => c.key).join(' / ');
      final interpretationKeys = _interpretationKeys(matches);
      message =
          'Ambiguous input: ${parsed.candidates.length} plausible readings ($keysText). '
          '${matches.length} candidate variant(s) across ${interpretationKeys.length} interpretation(s); '
          'review brand/category and interpretation before selecting. No single reading was assumed.';
    } else if (onlyNear) {
      message =
          'No exact or mathematically converted match in ${_scopeLabel(brandId, category)}; '
          'showing ${matches.length} rounded-nominal search hint(s) '
          '(mm/cm query → inch catalog row within ${formatSizeNumber(nearNominalToleranceMm)} mm per part). '
          'These are NOT official or commercial equivalents; confirm before selecting.';
    } else if (onlyRange) {
      message =
          'No exact variant in ${_scopeLabel(brandId, category)}; matched ${matches.length} listed size range row(s). '
          'Confirm the exact branch/end size before ordering.';
    } else if (nearHints.isNotEmpty) {
      message =
          'Exact match(es) found in ${_scopeLabel(brandId, category)}; '
          '${nearHints.length} rounded-nominal search hint(s) are available separately in approximateMatches. '
          'These are NOT official or commercial equivalents; confirm before selecting.';
    }

    return SizeSearchResult(
      query: query,
      parsed: parsed,
      matches: List.unmodifiable(matches),
      approximateMatches: List.unmodifiable(nearHints),
      message: message,
      brandId: brandId,
      categoryId: category,
      matchedInterpretationKeys: _interpretationKeys(matches),
    );
  }

  /// Cross-brand raw-string conflicts (same printed string, different canonical
  /// meaning). Catalog rows are never collapsed into one global meaning.
  List<SizeConflict> get conflicts => _conflictsCache ??= _computeConflicts();

  List<SizeConflict> _computeConflicts() {
    final byRaw = <String, Map<String, Set<String>>>{};
    for (final ref in references) {
      byRaw
          .putIfAbsent(ref.rawSize, () => <String, Set<String>>{})
          .putIfAbsent(ref.brandId, () => <String>{})
          .add(ref.normalizedKey);
    }
    final conflicts = <SizeConflict>[];
    for (final entry in byRaw.entries) {
      if (entry.value.length < 2) continue;
      final allKeys = <String>{for (final keys in entry.value.values) ...keys};
      if (allKeys.length < 2) continue;
      final keysByBrand = <String, List<String>>{
        for (final brand in entry.value.keys)
          brand: entry.value[brand]!.toList()..sort(),
      };
      conflicts.add(
        SizeConflict(
          rawSize: entry.key,
          keysByBrand: keysByBrand,
          resolution: _resolutionForConflict(entry.key),
        ),
      );
    }
    conflicts.sort((a, b) => a.rawSize.compareTo(b.rawSize));
    return List.unmodifiable(conflicts);
  }

  String _resolutionForConflict(String rawSize) {
    if (rawSize == '20') {
      return 'Context-dependent: bare 20 is 20 mm in Azin/Newpipe (polymer pipe/fitting sizes) '
          'but 20 inch nominal in Iran Ettehad (elbow-180). Brand+category context decides; '
          'no global unit is assumed and a bare "20" is never matched across brands.';
    }
    return 'The same raw string has different canonical meanings across brands. '
        'Resolve only by brand+category context; never match a bare value across brands.';
  }

  List<BrandSizeStats> get stats => _statsCache ??= _computeStats();

  BrandSizeStats statsFor(String brandId) {
    final canonical = canonicalBrandId(brandId) ?? brandId;
    for (final entry in stats) {
      if (entry.brandId == canonical) return entry;
    }
    throw ArgumentError.value(brandId, 'brandId', 'Unknown brand id');
  }

  List<BrandSizeStats> _computeStats() {
    final conflictRaws = conflicts.map((c) => c.rawSize).toSet();
    final result = <BrandSizeStats>[];
    for (final entry in _byBrand.entries) {
      final brandId = entry.key;
      final refs = entry.value;
      final categoryRawGroups = <String, List<SizeReference>>{};
      for (final ref in refs) {
        categoryRawGroups
            .putIfAbsent('${ref.categoryId}\u0000${ref.rawSize}', () => [])
            .add(ref);
      }

      // Round-trip every (category, raw size) group through the public match.
      final matchedVariantKeys = <String>{};
      for (final group in categoryRawGroups.values) {
        final categoryId = group.first.categoryId;
        final rawSize = group.first.rawSize;
        final search = match(rawSize, brand: brandId, categoryId: categoryId);
        for (final ref in group) {
          final found = search.matches.any(
            (m) =>
                m.reference.categoryId == ref.categoryId &&
                m.reference.variantId == ref.variantId,
          );
          if (found) matchedVariantKeys.add(_referenceKey(ref));
        }
      }

      final rawTotals = <String, int>{};
      final rawMatched = <String, int>{};
      for (final ref in refs) {
        rawTotals[ref.rawSize] = (rawTotals[ref.rawSize] ?? 0) + 1;
        if (matchedVariantKeys.contains(_referenceKey(ref))) {
          rawMatched[ref.rawSize] = (rawMatched[ref.rawSize] ?? 0) + 1;
        }
      }
      final matchedRawSizes = rawTotals.keys
          .where((raw) => rawMatched[raw] == rawTotals[raw])
          .length;

      final ambiguousRefs = refs.where((r) => r.parsed.ambiguous).toList();
      final reviewRefs = refs.where((r) => r.needsReview).toList();
      final nonDimensionalRefs = refs
          .where(
            (r) =>
                r.kind == SizeKind.branchCount ||
                r.kind == SizeKind.modelOrText,
          )
          .toList();
      final ambiguousRawList =
          ambiguousRefs.map((r) => r.rawSize).toSet().toList()..sort();
      final reviewRawList = reviewRefs.map((r) => r.rawSize).toSet().toList()
        ..sort();
      final categoryConflicts =
          refs
              .where(
                (r) => r.flags.any(
                  (f) => f == 'category_label_conflict_category_says_mm_but_values_are_nominal_inch',
                ),
              )
              .map((r) => r.categoryId)
              .toSet()
              .toList()
            ..sort();

      final matchedVariants = matchedVariantKeys.length;
      result.add(
        BrandSizeStats(
          brandId: brandId,
          brandName: brandNames[brandId] ?? brandId,
          catalogFile: sourceFiles[brandId] ?? '',
          categories: refs.map((r) => r.categoryId).toSet().length,
          variants: refs.length,
          distinctRawSizes: rawTotals.length,
          distinctCategorySizeGroups: categoryRawGroups.length,
          matchedVariants: matchedVariants,
          matchedRawSizes: matchedRawSizes,
          coveragePercent: refs.isEmpty
              ? 0
              : matchedVariants * 100.0 / refs.length,
          ambiguousVariants: ambiguousRefs.length,
          ambiguousRawSizes: ambiguousRawList.length,
          needsReviewVariants: reviewRefs.length,
          needsReviewRawSizes: reviewRawList.length,
          nonDimensionalVariants: nonDimensionalRefs.length,
          nonDimensionalRawSizes: nonDimensionalRefs
              .map((r) => r.rawSize)
              .toSet()
              .length,
          rangeVariants: refs.where((r) => r.parsed.isRange).length,
          lengthDimensionVariants: refs
              .where(
                (r) =>
                    r.measurementType == SizeMeasurementType.lengthOrDimension,
              )
              .length,
          branchCountVariants: refs
              .where((r) => r.kind == SizeKind.branchCount)
              .length,
          modelTextVariants: refs
              .where((r) => r.kind == SizeKind.modelOrText)
              .length,
          customSizes: 0,
          crossBrandConflictRawSizes:
              conflictRaws.where((raw) => rawTotals.containsKey(raw)).toList()
                ..sort(),
          categoryLabelConflictCategories: categoryConflicts,
          decimalSlashVariants: refs
              .where((r) => r.flags.contains('decimal_slash_2_5'))
              .length,
          missingInchMarkVariants: refs
              .where(
                (r) => r.flags.contains('raw_missing_inch_mark_pdf_confirms'),
              )
              .length,
          ambiguousRawSizeList: ambiguousRawList,
          needsReviewRawSizeList: reviewRawList,
        ),
      );
    }
    result.sort(
      (a, b) => _brandRank(a.brandId).compareTo(_brandRank(b.brandId)),
    );
    return List.unmodifiable(result);
  }

  /// Summary JSON for admin/API diagnostics (derived, never a source of truth).
  Map<String, dynamic> toSummaryJson() => {
    'generated_from': sourceFiles,
    'near_nominal_tolerance_mm': nearNominalToleranceMm,
    'brands': stats.map((s) => s.toJson()).toList(),
    'conflicts': conflicts.map((c) => c.toJson()).toList(),
  };
}

/// Convenience API required by SIZE-4: search a single [catalog] by size.
///
/// The standardizer is cached per [Catalog] identity and tolerance, so repeated
/// UI searches do not rebuild the reference index.
SizeSearchResult searchBySize(
  Catalog catalog,
  String query, {
  String? categoryId,
  double nearNominalToleranceMm = kDefaultNearNominalToleranceMm,
}) {
  final standardizer = _cachedStandardizerForCatalog(
    catalog,
    nearNominalToleranceMm,
  );
  return standardizer.match(
    query,
    brand: catalog.brandId,
    categoryId: categoryId,
  );
}

final Expando<Map<double, SizeStandardizer>> _catalogStandardizerCache =
    Expando<Map<double, SizeStandardizer>>('size-standardizer-cache');

SizeStandardizer _cachedStandardizerForCatalog(
  Catalog catalog,
  double tolerance,
) {
  final byTolerance =
      _catalogStandardizerCache[catalog] ??
      (_catalogStandardizerCache[catalog] = <double, SizeStandardizer>{});
  return byTolerance.putIfAbsent(
    tolerance,
    () => SizeStandardizer.fromCatalogs([
      catalog,
    ], nearNominalToleranceMm: tolerance),
  );
}

// ---------------------------------------------------------------------------
// CustomSize (SIZE-5)
// ---------------------------------------------------------------------------

enum CustomSizeStatus { pendingReview, approved, rejected }

extension CustomSizeStatusX on CustomSizeStatus {
  String get code => switch (this) {
    CustomSizeStatus.pendingReview => 'pending_review',
    CustomSizeStatus.approved => 'approved',
    CustomSizeStatus.rejected => 'rejected',
  };
}

CustomSizeStatus _customStatusFromCode(String? code) => switch (code) {
  'approved' => CustomSizeStatus.approved,
  'rejected' => CustomSizeStatus.rejected,
  _ => CustomSizeStatus.pendingReview,
};

/// A customer/off-catalog size. It preserves the input verbatim and optional
/// mathematical equivalents, but is **never** an official catalog product:
/// [isOfficialCatalogProduct] is always false and [catalogVariantId] is always
/// null. Only an admin review (`status = approved`, `reviewedBy` non-empty) can
/// consider adding it to a reference table; the engine never auto-promotes it.
class CustomSize {
  const CustomSize({
    required this.originalInput,
    this.normalizedKey = '',
    this.parsedKind = SizeKind.custom,
    this.candidates = const [],
    this.selectedCandidateIndex,
    this.ambiguous = false,
    this.unit = '',
    this.value,
    this.mmEquivalent,
    this.inchEquivalent,
    this.note = '',
    this.spec = '',
    this.sourceReference = '',
    this.status = CustomSizeStatus.pendingReview,
    this.reviewedBy = '',
    this.reviewNote = '',
  });

  /// Builds a custom size from a parsed query. If the query is ambiguous and no
  /// candidate is selected, the record is intentionally left invalid
  /// (`validate()` reports it) — the engine never picks a reading on its own.
  factory CustomSize.fromQuery(
    SizeQuery query, {
    int? selectedCandidateIndex,
    String note = '',
    String spec = '',
    String sourceReference = '',
    String unit = '',
    String reviewedBy = '',
    String reviewNote = '',
    CustomSizeStatus status = CustomSizeStatus.pendingReview,
  }) {
    final selected =
        selectedCandidateIndex != null &&
            selectedCandidateIndex >= 0 &&
            selectedCandidateIndex < query.candidates.length
        ? query.candidates[selectedCandidateIndex]
        : null;
    final resolvedIndex =
        selectedCandidateIndex ?? (query.ambiguous ? null : 0);
    final resolvedSelected =
        selected ??
        (resolvedIndex != null &&
                resolvedIndex >= 0 &&
                resolvedIndex < query.candidates.length
            ? query.candidates[resolvedIndex]
            : null);
    final selectedUnit = resolvedSelected?.unit ?? SizeUnit.unknown;
    final mm = resolvedSelected?.valueMm;
    return CustomSize(
      originalInput: query.original,
      normalizedKey: resolvedSelected?.key ?? '',
      parsedKind: resolvedSelected?.kind ?? query.kind,
      candidates: query.candidates,
      selectedCandidateIndex: resolvedIndex,
      ambiguous: query.ambiguous,
      unit: unit.trim().isNotEmpty
          ? unit.trim()
          : (selectedUnit == SizeUnit.unknown ? '' : selectedUnit.code),
      value: resolvedSelected?.value,
      mmEquivalent: mm,
      inchEquivalent: mm == null ? null : mm / kMmPerInch,
      note: note,
      spec: spec,
      sourceReference: sourceReference,
      status: status,
      reviewedBy: reviewedBy,
      reviewNote: reviewNote,
    );
  }

  /// Verbatim customer input — the invoice/PDF must print this, not a rewrite.
  final String originalInput;
  final String normalizedKey;
  final SizeKind parsedKind;
  final List<SizeCandidate> candidates;
  final int? selectedCandidateIndex;
  final bool ambiguous;
  final String unit;
  final double? value;

  /// Mathematical equivalents only (mm = inch × 25.4). They are not an
  /// official/commercial equivalent and never make the item an official product.
  final double? mmEquivalent;
  final double? inchEquivalent;
  final String note;
  final String spec;
  final String sourceReference; // file path / photo reference / URL / doc ref
  final CustomSizeStatus status;
  final String reviewedBy;
  final String reviewNote;

  bool get isOfficialCatalogProduct => false;
  String? get catalogVariantId => null;
  bool get requiresAdminReview => status == CustomSizeStatus.pendingReview;
  String get invoiceSizeText => originalInput;

  SizeCandidate? get selectedCandidate {
    final index = selectedCandidateIndex;
    if (index == null || index < 0 || index >= candidates.length) return null;
    return candidates[index];
  }

  List<String> validate() {
    final errors = <String>[];
    if (originalInput.trim().isEmpty) {
      errors.add(
        'originalInput is required: preserve the exact customer size text',
      );
    }
    if (note.trim().isEmpty) {
      errors.add(
        'note is required: describe the custom size and why it is not a catalog size',
      );
    }
    if (note.length > 2000) errors.add('note is longer than 2000 characters');
    if (spec.length > 500) errors.add('spec is longer than 500 characters');
    if (sourceReference.length > 500) {
      errors.add('sourceReference is longer than 500 characters');
    }
    if (unit.length > 32) errors.add('unit is longer than 32 characters');
    if (selectedCandidateIndex != null &&
        (selectedCandidateIndex! < 0 ||
            (candidates.isNotEmpty &&
                selectedCandidateIndex! >= candidates.length))) {
      errors.add('selectedCandidateIndex is out of range');
    }
    if (ambiguous && selectedCandidateIndex == null) {
      errors.add(
        'ambiguous input: select one candidate (selectedCandidateIndex) before saving; never auto-pick',
      );
    }
    if (value != null && (!value!.isFinite || value! <= 0)) {
      errors.add('value must be a positive finite number');
    }
    if (mmEquivalent != null &&
        (!mmEquivalent!.isFinite || mmEquivalent! <= 0)) {
      errors.add('mmEquivalent must be a positive finite number');
    }
    if (inchEquivalent != null &&
        (!inchEquivalent!.isFinite || inchEquivalent! <= 0)) {
      errors.add('inchEquivalent must be a positive finite number');
    }
    if (status == CustomSizeStatus.approved && reviewedBy.trim().isEmpty) {
      errors.add('approved status requires reviewedBy (admin reviewer)');
    }
    return errors;
  }

  bool get isValid => validate().isEmpty;

  CustomSize copyWith({
    String? originalInput,
    String? normalizedKey,
    SizeKind? parsedKind,
    List<SizeCandidate>? candidates,
    int? selectedCandidateIndex,
    bool clearSelectedCandidate = false,
    bool? ambiguous,
    String? unit,
    double? value,
    double? mmEquivalent,
    double? inchEquivalent,
    String? note,
    String? spec,
    String? sourceReference,
    CustomSizeStatus? status,
    String? reviewedBy,
    String? reviewNote,
  }) {
    return CustomSize(
      originalInput: originalInput ?? this.originalInput,
      normalizedKey: normalizedKey ?? this.normalizedKey,
      parsedKind: parsedKind ?? this.parsedKind,
      candidates: candidates ?? this.candidates,
      selectedCandidateIndex: clearSelectedCandidate
          ? null
          : (selectedCandidateIndex ?? this.selectedCandidateIndex),
      ambiguous: ambiguous ?? this.ambiguous,
      unit: unit ?? this.unit,
      value: value ?? this.value,
      mmEquivalent: mmEquivalent ?? this.mmEquivalent,
      inchEquivalent: inchEquivalent ?? this.inchEquivalent,
      note: note ?? this.note,
      spec: spec ?? this.spec,
      sourceReference: sourceReference ?? this.sourceReference,
      status: status ?? this.status,
      reviewedBy: reviewedBy ?? this.reviewedBy,
      reviewNote: reviewNote ?? this.reviewNote,
    );
  }

  Map<String, dynamic> toJson() => {
    'kind': 'custom_size',
    'original_input': originalInput,
    'normalized_key': normalizedKey,
    'parsed_kind': parsedKind.code,
    'candidates': candidates.map((c) => c.toJson()).toList(),
    'selected_candidate_index': selectedCandidateIndex,
    'ambiguous': ambiguous,
    'unit': unit,
    'value': value,
    'mm_equivalent': mmEquivalent,
    'inch_equivalent': inchEquivalent,
    'note': note,
    'spec': spec,
    'source_reference': sourceReference,
    'status': status.code,
    'reviewed_by': reviewedBy,
    'review_note': reviewNote,
    'requires_admin_review': requiresAdminReview,
    'is_official_catalog_product': false,
    'catalog_variant_id': null,
  };

  factory CustomSize.fromJson(Map<String, dynamic> json) {
    final rawCandidates = json['candidates'];
    final candidates = <SizeCandidate>[];
    if (rawCandidates is List) {
      for (final item in rawCandidates) {
        if (item is Map) {
          candidates.add(
            _sizeCandidateFromJson(Map<String, dynamic>.from(item)),
          );
        }
      }
    }
    double? asDouble(dynamic value) =>
        value is num ? value.toDouble() : double.tryParse('$value');
    return CustomSize(
      originalInput: json['original_input']?.toString() ?? '',
      normalizedKey: json['normalized_key']?.toString() ?? '',
      parsedKind: _sizeKindFromCode(json['parsed_kind']?.toString()),
      candidates: candidates,
      selectedCandidateIndex: json['selected_candidate_index'] is int
          ? json['selected_candidate_index'] as int
          : int.tryParse('${json['selected_candidate_index']}'),
      ambiguous: json['ambiguous'] == true,
      unit: json['unit']?.toString() ?? '',
      value: asDouble(json['value']),
      mmEquivalent: asDouble(json['mm_equivalent']),
      inchEquivalent: asDouble(json['inch_equivalent']),
      note: json['note']?.toString() ?? '',
      spec: json['spec']?.toString() ?? '',
      sourceReference: json['source_reference']?.toString() ?? '',
      status: _customStatusFromCode(json['status']?.toString()),
      reviewedBy: json['reviewed_by']?.toString() ?? '',
      reviewNote: json['review_note']?.toString() ?? '',
    );
  }
}

SizeKind _sizeKindFromCode(String? code) {
  for (final kind in SizeKind.values) {
    if (kind.code == code) return kind;
  }
  return SizeKind.custom;
}

SizePart _sizePartFromJson(Map<String, dynamic> json) {
  final unit = sizeUnitFromCode(json['unit']?.toString());
  double? asDouble(dynamic value) =>
      value is num ? value.toDouble() : double.tryParse('$value');
  return SizePart(
    text: json['text']?.toString() ?? '',
    value: asDouble(json['value']),
    unit: unit,
    valueMm: asDouble(json['value_mm']),
    explicitUnit: json['explicit_unit'] == true,
    isThread: json['is_thread'] == true,
    threadDesignation: json['thread']?.toString(),
    orientation: json['orientation']?.toString(),
    sourceKind: json['source_kind']?.toString() ?? 'integer',
    kindHint: json['kind_hint'] == null
        ? null
        : _sizeKindFromCode(json['kind_hint']?.toString()),
  );
}

SizeCandidate _sizeCandidateFromJson(Map<String, dynamic> json) {
  double? asDouble(dynamic value) =>
      value is num ? value.toDouble() : double.tryParse('$value');
  final rawParts = json['parts'];
  final parts = <SizePart>[
    if (rawParts is List)
      for (final item in rawParts)
        if (item is Map) _sizePartFromJson(Map<String, dynamic>.from(item)),
  ];
  final rawTo = json['range_to_parts'];
  final toParts = <SizePart>[
    if (rawTo is List)
      for (final item in rawTo)
        if (item is Map) _sizePartFromJson(Map<String, dynamic>.from(item)),
  ];
  final value = asDouble(json['value']);
  return SizeCandidate(
    value: value,
    unit: sizeUnitFromCode(json['unit']?.toString()),
    valueMm: asDouble(json['value_mm']),
    key: json['key']?.toString() ?? 'unknown:',
    reason: json['reason']?.toString() ?? '',
    confidence: asDouble(json['confidence']) ?? 0,
    parts: parts,
    rangeToParts: toParts,
    kind: _sizeKindFromCode(json['kind']?.toString()),
  );
}
