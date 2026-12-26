import '../models/models.dart';
import '../services/size_engine.dart';
import 'formatters.dart';

/// One search hit plus *why* it matched (requirement 7.3: show the score and
/// the match reason). Money/size equivalence is never implied: `unitConversion`
/// and `nearNominal` are explicitly labelled as needing confirmation.
class CatalogSmartHit {
  const CatalogSmartHit({
    required this.hit,
    required this.score,
    required this.reason,
    this.matchType,
    this.needsConfirmation = false,
  });

  final CatalogHit hit;
  final int score;
  final String reason;
  final SizeMatchType? matchType;
  final bool needsConfirmation;

  String get key => hit.key;
}

/// Result of [smartSearchCatalog].
class CatalogSmartSearch {
  const CatalogSmartSearch({
    required this.hits,
    this.parsedSize,
    this.sizeResult,
    this.sizeNote,
  });

  final List<CatalogSmartHit> hits;
  final SizeQuery? parsedSize;
  final SizeSearchResult? sizeResult;

  /// Human-readable note about how the query was interpreted as a size, or
  /// why a size is ambiguous / off-catalog. Null when the query is not a size.
  final String? sizeNote;
}

String _sizeMatchLabel(SizeMatch match) {
  final base = switch (match.type) {
    SizeMatchType.exactRaw => 'تطبیق سایز دقیق (متن لیست)',
    SizeMatchType.exactNormalized => 'تطبیق سایز دقیق',
    SizeMatchType.unitConversion =>
      'تبدیل ریاضی واحد — معادل تجاری نیست؛ تأیید کنید',
    SizeMatchType.rangeCover =>
      'در بازهٔ سایز لیست — سرِ شاخه/انتهایی را تأیید کنید',
    SizeMatchType.nearNominal => 'نزدیک نامی — سایز رسمی نیست؛ تأیید کنید',
    SizeMatchType.branchQualifier => 'تطبیق تعداد شاخه/مدل',
  };
  return match.needsConfirmation && match.type == SizeMatchType.exactRaw
      ? '$base — نیازمند تأیید'
      : base;
}

/// Size-aware catalog search used by the catalog screen and the invoice item
/// picker. The base ranking from [searchCatalog] (exact code, exact name,
/// normalized Persian/English text, fuzzy subsequence) is kept, then exact
/// size-engine matches (`searchBySize`) are merged in. The size engine never
/// turns a near-nominal or unit-converted row into an unconfirmed equivalent.
CatalogSmartSearch smartSearchCatalog(
  Catalog catalog,
  String query, {
  String? categoryId,
  String sort = 'relevance',
}) {
  final trimmed = query.trim();
  final base = searchCatalog(
    catalog,
    query,
    categoryId: categoryId,
    sort: sort,
  );
  final normalizedQuery = normalizeSearch(trimmed);
  final orderedKeys = <String>[];
  final byKey = <String, CatalogSmartHit>{};

  for (final hit in base) {
    final reasons = <String>[];
    final variant = hit.variant;
    final category = hit.category;
    if (trimmed.isEmpty) {
      reasons.add('همه کالاها');
    } else {
      final codeText = normalizeSearch(variant.code);
      if (codeText.isNotEmpty &&
          (codeText == normalizedQuery || codeText.contains(normalizedQuery))) {
        reasons.add('کد کالا');
      }
      final titleText = normalizeSearch(
        '${category.title} ${category.titleEn} ${category.group}',
      );
      final tokens = normalizedQuery
          .split(' ')
          .where((token) => token.isNotEmpty);
      if (tokens.isNotEmpty &&
          tokens.every(
            (token) =>
                titleText.contains(token) ||
                category.description.contains(token),
          )) {
        reasons.add('دسته‌بندی');
      }
      final variantText = normalizeSearch(
        '${variant.size} ${variant.rangeFrom ?? ''} ${variant.rangeTo ?? ''} '
        '${variant.sourceSize ?? ''} ${variant.id.replaceAll('-', ' ')}',
      );
      final compactVariant = variantText.replaceAll(' ', '');
      if (tokens.isNotEmpty &&
          tokens.every(
            (token) =>
                variantText.contains(token) ||
                compactVariant.contains(token.replaceAll(' ', '')),
          )) {
        reasons.add('سایز/نام کالا');
      }
    }
    final reasonText = reasons.isEmpty
        ? 'جست‌وجوی نرمال (تطبیق تقریبی)'
        : reasons.toSet().join(' • ');
    byKey[hit.key] = CatalogSmartHit(
      hit: hit,
      score: reasons.length,
      reason: reasonText,
    );
    orderedKeys.add(hit.key);
  }

  SizeQuery? parsed;
  SizeSearchResult? sizeResult;
  String? sizeNote;

  if (trimmed.isNotEmpty) {
    try {
      sizeResult = searchBySize(
        catalog,
        trimmed,
        categoryId: (categoryId == null || categoryId == 'all')
            ? null
            : categoryId,
      );
      parsed = sizeResult.parsed;
    } catch (_) {
      sizeResult = null;
      parsed = null;
    }
    if (parsed != null && sizeResult != null) {
      final hasSizeMeaning =
          parsed.kind != SizeKind.unknown &&
          parsed.kind != SizeKind.modelOrText;
      if (parsed.ambiguous && parsed.candidates.length > 1) {
        final readings = parsed.candidates
            .take(3)
            .map((candidate) => candidate.reason)
            .where((reason) => reason.trim().isNotEmpty)
            .join(' | ');
        sizeNote =
            'سایز «$trimmed» چند خوانش ممکن دارد${readings.isEmpty ? '' : ': $readings'}؛ '
            'خوانش درست را انتخاب یا عبارت دقیق‌تری وارد کنید.';
      } else if (sizeResult.matches.isNotEmpty) {
        final allExact = sizeResult.matches.every(
          (match) =>
              match.type == SizeMatchType.exactRaw ||
              match.type == SizeMatchType.exactNormalized ||
              match.type == SizeMatchType.branchQualifier,
        );
        final count = sizeResult.matches.length;
        sizeNote = allExact
            ? 'سایز «$trimmed» با ${faDigits(count)} کالا تطبیق دقیق داشت.'
            : 'سایز «$trimmed» با ${faDigits(count)} کالا تطبیق دارد؛ '
                  'همه موارد نیازمند تأیید دستی هستند.';
      } else if (hasSizeMeaning) {
        sizeNote =
            'سایز «$trimmed» در این دسته/لیست یافت نشد. '
            'خارج از لیست را می‌توان به‌عنوان «سایز سفارشی» ثبت کرد که فقط پس از تأیید مدیر بررسی می‌شود.';
      }

      for (final match in sizeResult.matches) {
        final reference = match.reference;
        final key = '${reference.category.id}:${reference.variant.id}';
        final label = _sizeMatchLabel(match);
        final existing = byKey[key];
        if (existing != null) {
          byKey[key] = CatalogSmartHit(
            hit: existing.hit,
            score: existing.score + 2,
            reason: '${existing.reason} • $label',
            matchType: match.type,
            needsConfirmation: match.needsConfirmation,
          );
        } else {
          byKey[key] = CatalogSmartHit(
            hit: CatalogHit(
              category: reference.category,
              variant: reference.variant,
            ),
            score: 2,
            reason: label,
            matchType: match.type,
            needsConfirmation: match.needsConfirmation,
          );
          orderedKeys.add(key);
          // Size-engine hits are appended after the direct text hits, so the
        }
      }
    }
  }

  var hits = [for (final key in orderedKeys) byKey[key]!];
  if (sort == 'price_asc' || sort == 'price_desc') {
    hits.sort((a, b) {
      final pa = a.hit.variant.minPrice ?? (1 << 62);
      final pb = b.hit.variant.minPrice ?? (1 << 62);
      return sort == 'price_asc' ? pa.compareTo(pb) : pb.compareTo(pa);
    });
  }
  return CatalogSmartSearch(
    hits: hits,
    parsedSize: parsed,
    sizeResult: sizeResult,
    sizeNote: sizeNote,
  );
}

/// Result of the catalog size filter (T2.3d): a dedicated size-engine filter
/// that is independent from the free-text search.
class CatalogSizeFilterResult {
  const CatalogSizeFilterResult({
    this.active = false,
    this.keys,
    this.note,
    this.parsed,
    this.needsReviewCount = 0,
    this.unmatched = false,
  });

  final bool active;

  /// Null means the size filter did not resolve to a key set (ambiguous or no
  /// match) and the result list must stay empty instead of showing all rows.
  final Set<String>? keys;
  final String? note;
  final SizeQuery? parsed;
  final int needsReviewCount;
  final bool unmatched;
}

/// Filters the catalog by a size expression using the same size engine as
/// search and comparison. Ambiguous input is never auto-resolved. Unit
/// conversions and near-nominal matches are included but counted as needing
/// manual confirmation (never shown as commercial equivalents).
CatalogSizeFilterResult filterCatalogBySize(
  Catalog catalog,
  String input, {
  String? categoryId,
}) {
  final trimmed = input.trim();
  if (trimmed.isEmpty) return const CatalogSizeFilterResult();
  SizeSearchResult result;
  try {
    result = searchBySize(
      catalog,
      trimmed,
      categoryId: (categoryId == null || categoryId == 'all')
          ? null
          : categoryId,
    );
  } catch (_) {
    return CatalogSizeFilterResult(
      active: true,
      keys: const {},
      unmatched: true,
      note: 'عبارت «$trimmed» به عنوان سایز قابل تفسیر نبود؛ فیلتر اعمال نشد.',
    );
  }
  final parsed = result.parsed;
  if (parsed.ambiguous && parsed.candidates.length > 1) {
    final readings = parsed.candidates
        .take(3)
        .map((candidate) => candidate.reason)
        .where((reason) => reason.trim().isNotEmpty)
        .join(' | ');
    return CatalogSizeFilterResult(
      active: true,
      keys: const {},
      parsed: parsed,
      unmatched: true,
      note:
          'سایز «$trimmed» چند خوانش ممکن دارد${readings.isEmpty ? '' : ': $readings'}؛ خوانش درست را انتخاب یا عبارت دقیق‌تری وارد کنید.',
    );
  }
  if (result.matches.isEmpty) {
    return CatalogSizeFilterResult(
      active: true,
      keys: const {},
      parsed: parsed,
      unmatched: true,
      note:
          'سایز «$trimmed» در این دسته/لیست یافت نشد. در صورت نیاز می‌توانید آن را به‌عنوان سایز سفارشی برای بررسی مدیر ثبت کنید.',
    );
  }
  final keys = <String>{
    for (final match in result.matches)
      '${match.reference.category.id}:${match.reference.variant.id}',
  };
  final review = result.matches.where((m) => m.needsConfirmation).length;
  final count = faDigits(result.matches.length);
  final note = review == 0
      ? 'فیلتر سایز «$trimmed»: $count کالا با تطبیق دقیق.'
      : 'فیلتر سایز «$trimmed»: $count کالا؛ ${faDigits(review)} مورد نیازمند تأیید دستی است. تبدیل ریاضی واحد یا نزدیک نامی، معادل تجاری نیست.';
  return CatalogSizeFilterResult(
    active: true,
    keys: keys,
    parsed: parsed,
    note: note,
    needsReviewCount: review,
  );
}
