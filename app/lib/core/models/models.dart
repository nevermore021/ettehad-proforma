import 'dart:convert';

import 'package:characters/characters.dart';

import '../utils/formatters.dart';

Map<String, dynamic> _map(dynamic value) =>
    value is Map ? Map<String, dynamic>.from(value) : <String, dynamic>{};

List<dynamic> _list(dynamic value) => value is List ? value : const [];

String _str(dynamic value, [String fallback = '']) =>
    value == null ? fallback : value.toString();

String? _strOrNull(dynamic value) {
  if (value == null) return null;
  final text = value.toString().trim();
  return text.isEmpty ? null : text;
}

int _int(dynamic value, [int fallback = 0]) {
  if (value is int) return value;
  if (value is num) return value.round();
  if (value is String) {
    final normalized = normalizeDigits(value)
        .replaceAll(RegExp(r'[^0-9\-]'), '');
    return int.tryParse(normalized) ?? fallback;
  }
  return fallback;
}

int? _intOrNull(dynamic value) {
  if (value == null) return null;
  if (value is num) return value.round();
  if (value is String) {
    final normalized = normalizeDigits(value)
        .replaceAll(RegExp(r'[^0-9\-]'), '');
    if (normalized.isEmpty) return null;
    return int.tryParse(normalized);
  }
  return null;
}

double _double(dynamic value, [double fallback = 0]) {
  if (value is num) return value.toDouble();
  if (value is String) {
    final normalized = normalizeDigits(value)
        .replaceAll('٬', '')
        .replaceAll(',', '')
        .replaceAll('٫', '.')
        .trim();
    return double.tryParse(normalized) ?? fallback;
  }
  return fallback;
}

DateTime? _date(dynamic value) {
  final text = _strOrNull(value);
  if (text == null) return null;
  return DateTime.tryParse(text)?.toLocal();
}

String _dateOnly(DateTime? value) {
  if (value == null) return '';
  return '${value.year.toString().padLeft(4, '0')}-${value.month.toString().padLeft(2, '0')}-${value.day.toString().padLeft(2, '0')}';
}

// ---------------------------------------------------------------------------
// Bootstrap / config
// ---------------------------------------------------------------------------

class OcrModelInfo {
  const OcrModelInfo({
    required this.id,
    required this.label,
    required this.file,
    required this.url,
    required this.size,
    required this.sha256,
    this.required = false,
    this.language = '',
    this.note = '',
  });

  final String id;
  final String label;
  final String file;
  final String url;
  final int size;
  final String sha256;
  final bool required;
  final String language;
  final String note;

  factory OcrModelInfo.fromJson(Map<String, dynamic> json) => OcrModelInfo(
    id: _str(json['id'], _str(json['language'])),
    label: _str(json['label'], 'مدل OCR'),
    file: _str(json['file'], '${_str(json['id'])}.traineddata'),
    url: _str(json['url']),
    size: _int(json['size']),
    sha256: _str(json['sha256']).toLowerCase(),
    required: json['required'] == true,
    language: _str(json['language'], _str(json['id'])),
    note: _str(json['note']),
  );

  Map<String, dynamic> toJson() => {
    'id': id,
    'label': label,
    'file': file,
    'url': url,
    'size': size,
    'sha256': sha256,
    'required': required,
    'language': language,
    'note': note,
  };
}

class LocalAiModelInfo {
  const LocalAiModelInfo({
    required this.id,
    required this.label,
    required this.url,
    required this.size,
    required this.sha256,
    this.minAndroidApi = 30,
    this.abi = 'arm64-v8a',
    this.license = 'Apache-2.0',
    this.note = '',
    this.file = 'model.litertlm',
    this.repo = '',
  });

  final String id;
  final String label;
  final String url;
  final int size;
  final String sha256;
  final int minAndroidApi;
  final String abi;
  final String license;
  final String note;
  final String file;
  final String repo;

  factory LocalAiModelInfo.fromJson(Map<String, dynamic> json) =>
      LocalAiModelInfo(
        id: _str(json['id'], 'gemma-4-e2b'),
        label: _str(json['label'], 'Gemma 4 E2B (محلی)'),
        url: _str(json['url']),
        size: _int(json['size']),
        sha256: _str(json['sha256']).toLowerCase(),
        minAndroidApi: _int(json['min_android_api'], 30),
        abi: _str(json['abi'], 'arm64-v8a'),
        license: _str(json['license'], 'Apache-2.0'),
        note: _str(json['note']),
        file: _str(json['file'], 'gemma-4-E2B-it.litertlm'),
        repo: _str(json['repo']),
      );

  Map<String, dynamic> toJson() => {
    'id': id,
    'label': label,
    'url': url,
    'size': size,
    'sha256': sha256,
    'min_android_api': minAndroidApi,
    'abi': abi,
    'license': license,
    'note': note,
    'file': file,
    'repo': repo,
  };
}

/// One model advertised by the server AI gateway.
///
/// [role] is one of `primary`, `fallback`, `verifier` or `optional`. Unknown
/// or missing roles are normalized to `optional` so the picker can still show
/// the model without pretending it has a special role.
class RemoteAiModelInfo {
  const RemoteAiModelInfo({
    required this.id,
    this.label = '',
    this.role = 'optional',
    this.provider = '',
    this.note = '',
  });

  final String id;
  final String label;
  final String role;
  final String provider;
  final String note;

  static const Set<String> roles = {
    'primary',
    'fallback',
    'verifier',
    'optional',
  };

  static String normalizeRole(dynamic value) {
    final role = _str(value).trim().toLowerCase();
    return roles.contains(role) ? role : 'optional';
  }

  bool get isPrimary => role == 'primary';
  bool get isFallback => role == 'fallback';
  bool get isVerifier => role == 'verifier';
  bool get isOptional => role == 'optional';

  String get displayLabel => label.trim().isEmpty ? id : label.trim();

  factory RemoteAiModelInfo.fromJson(Map<String, dynamic> json) {
    final id = _str(json['id'], _str(json['model'])).trim();
    final label = _str(json['label'], id).trim();
    return RemoteAiModelInfo(
      id: id,
      label: label.isEmpty ? id : label,
      role: normalizeRole(json['role']),
      provider: _str(json['provider']).trim(),
      note: _str(json['note']).trim(),
    );
  }

  Map<String, dynamic> toJson() => {
    'id': id,
    'label': label,
    'role': role,
    'provider': provider,
    if (note.isNotEmpty) 'note': note,
  };

  RemoteAiModelInfo copyWith({
    String? id,
    String? label,
    String? role,
    String? provider,
    String? note,
  }) => RemoteAiModelInfo(
    id: id ?? this.id,
    label: label ?? this.label,
    role: role == null ? this.role : normalizeRole(role),
    provider: provider ?? this.provider,
    note: note ?? this.note,
  );
}

/// Parses a CSV string or a JSON list of strings (model ids or any labels).
List<String> _stringList(dynamic value) {
  final result = <String>[];
  void add(dynamic item) {
    final text = _str(item).trim();
    if (text.isNotEmpty && !result.contains(text)) result.add(text);
  }

  if (value is List) {
    for (final item in value) {
      add(item);
    }
  } else if (value is String) {
    for (final part in value.split(',')) {
      add(part);
    }
  }
  return List<String>.unmodifiable(result);
}

double _doubleOrDefault(dynamic value, double fallback) {
  if (value is num) {
    final result = value.toDouble();
    return result.isFinite ? result : fallback;
  }
  if (value is String) {
    final parsed = double.tryParse(normalizeDigits(value).trim());
    if (parsed != null && parsed.isFinite) return parsed;
  }
  return fallback;
}

class RemoteAiInfo {
  const RemoteAiInfo({
    this.enabled = false,
    this.provider = '',
    this.model = '',
    this.models = const [],
    this.fallbackModels = const [],
    this.verifierModel = '',
    this.verifyThreshold = 0.85,
    this.maxAttempts = 4,
    this.maxAiPages = 15,
  });

  final bool enabled;
  final String provider;
  final String model;

  /// Server-allowlisted vision models (id/label/role). Empty for v3 servers.
  final List<RemoteAiModelInfo> models;
  final List<String> fallbackModels;
  final String verifierModel;
  final double verifyThreshold;
  final int maxAttempts;

  /// Maximum pages sent to remote vision per run. Default 15 per V4 contract.
  final int maxAiPages;

  /// Ids that may be sent to the gateway, in server order.
  List<String> get availableModelIds =>
      models.map((model) => model.id).where((id) => id.isNotEmpty).toList();

  RemoteAiModelInfo? modelById(String? id) {
    final wanted = (id ?? '').trim();
    if (wanted.isEmpty) return null;
    for (final item in models) {
      if (item.id == wanted) return item;
    }
    return null;
  }

  /// The model the picker should select by default: the configured primary if
  /// it is allowlisted, otherwise the first advertised model.
  String? get defaultModelId {
    final primary = model.trim();
    if (primary.isNotEmpty) {
      if (models.isEmpty || models.any((item) => item.id == primary)) {
        return primary;
      }
    }
    if (models.isNotEmpty) return models.first.id;
    return primary.isEmpty ? null : primary;
  }

  factory RemoteAiInfo.fromJson(Map<String, dynamic> json) {
    final enabled = json['enabled'] == true;
    final models = _list(json['models'])
        .map((entry) => RemoteAiModelInfo.fromJson(_map(entry)))
        .where((entry) => entry.id.isNotEmpty)
        .toList(growable: false);
    final threshold = _doubleOrDefault(
      json['verify_threshold'],
      0.85,
    ).clamp(0.0, 1.0).toDouble();
    final attempts = _int(json['max_attempts'], 4).clamp(1, 6);
    final maxAiPages = _int(json['max_ai_pages'], 15).clamp(1, 100);
    return RemoteAiInfo(
      enabled: enabled,
      provider: _str(json['provider']).trim(),
      model: _str(json['model']).trim(),
      models: List<RemoteAiModelInfo>.unmodifiable(models),
      fallbackModels: _stringList(json['fallback_models']),
      verifierModel: _str(json['verifier_model']).trim(),
      verifyThreshold: threshold,
      maxAttempts: attempts,
      maxAiPages: maxAiPages,
    );
  }

  Map<String, dynamic> toJson() => {
    'enabled': enabled,
    'provider': provider,
    'model': model,
    'models': models.map((entry) => entry.toJson()).toList(),
    'fallback_models': fallbackModels,
    'verifier_model': verifierModel,
    'verify_threshold': verifyThreshold,
    'max_attempts': maxAttempts,
    'max_ai_pages': maxAiPages,
  };

  RemoteAiInfo copyWith({
    bool? enabled,
    String? provider,
    String? model,
    List<RemoteAiModelInfo>? models,
    List<String>? fallbackModels,
    String? verifierModel,
    double? verifyThreshold,
    int? maxAttempts,
    int? maxAiPages,
  }) => RemoteAiInfo(
    enabled: enabled ?? this.enabled,
    provider: provider ?? this.provider,
    model: model ?? this.model,
    models: models ?? this.models,
    fallbackModels: fallbackModels ?? this.fallbackModels,
    verifierModel: verifierModel ?? this.verifierModel,
    verifyThreshold: verifyThreshold ?? this.verifyThreshold,
    maxAttempts: maxAttempts ?? this.maxAttempts,
    maxAiPages: maxAiPages ?? this.maxAiPages,
  );
}

class ModelsConfig {
  const ModelsConfig({
    this.ocr = const [],
    this.localAi = const [],
    this.remoteAi = const RemoteAiInfo(),
  });

  final List<OcrModelInfo> ocr;
  final List<LocalAiModelInfo> localAi;
  final RemoteAiInfo remoteAi;

  factory ModelsConfig.fromJson(Map<String, dynamic> json) => ModelsConfig(
    ocr: _list(json['ocr'])
        .map((e) => OcrModelInfo.fromJson(_map(e)))
        .toList(growable: false),
    localAi: _list(json['local_ai'])
        .map((e) => LocalAiModelInfo.fromJson(_map(e)))
        .toList(growable: false),
    remoteAi: RemoteAiInfo.fromJson(_map(json['remote_ai'])),
  );

  ModelsConfig copyWith({
    List<OcrModelInfo>? ocr,
    List<LocalAiModelInfo>? localAi,
    RemoteAiInfo? remoteAi,
  }) => ModelsConfig(
    ocr: ocr ?? this.ocr,
    localAi: localAi ?? this.localAi,
    remoteAi: remoteAi ?? this.remoteAi,
  );
}

class CatalogSummary {
  const CatalogSummary({
    this.version = '',
    this.listNo = '',
    this.sourceDate = '',
    this.currency = 'IRT',
    this.variantCount = 0,
    this.categoryCount = 0,
    this.status = '',
    this.title = '',
  });

  final String version;
  final String listNo;
  final String sourceDate;
  final String currency;
  final int variantCount;
  final int categoryCount;
  final String status;
  final String title;

  bool get hasPriceList => variantCount > 0;

  factory CatalogSummary.fromJson(Map<String, dynamic> json) => CatalogSummary(
    version: _str(json['version']),
    listNo: _str(json['list_no']),
    sourceDate: _str(json['source_date']),
    currency: _str(json['currency'], 'IRT'),
    variantCount: _int(json['variant_count']),
    categoryCount: _int(json['category_count']),
    status: _str(json['status'], _str(json['verification_status'])),
    title: _str(json['title']),
  );

  Map<String, dynamic> toJson() => {
    'version': version,
    'list_no': listNo,
    'source_date': sourceDate,
    'currency': currency,
    'variant_count': variantCount,
    'category_count': categoryCount,
    'status': status,
    'title': title,
  };
}

class AppConfig {
  const AppConfig({
    this.appName = 'پیش‌فاکتور',
    this.brandName = 'آذین نیو پایپ ایران',
    this.minAndroidApi = 24,
    this.defaultCatalog = const CatalogSummary(),
    this.models = const ModelsConfig(),
    this.endpoints = const {},
  });

  final String appName;
  final String brandName;
  final int minAndroidApi;
  final CatalogSummary defaultCatalog;
  final ModelsConfig models;
  final Map<String, String> endpoints;

  factory AppConfig.fromJson(Map<String, dynamic> json) {
    final app = _map(json['app']);
    final models = _map(json['models']);
    final endpoints = _map(json['endpoints'])
        .map((key, value) => MapEntry(key, _str(value)));
    final remote = _map(models['remote_ai']);
    return AppConfig(
      appName: _str(app['name'], 'پیش‌فاکتور'),
      brandName: _str(app['brand'], 'آذین نیو پایپ ایران'),
      minAndroidApi: _int(app['min_android_api'], 24),
      defaultCatalog: CatalogSummary.fromJson(_map(json['catalog'])),
      models: ModelsConfig.fromJson(models),
      endpoints: endpoints,
    );
  }

  Map<String, dynamic> toJson() => {
    'app': {
      'name': appName,
      'brand': brandName,
      'min_android_api': minAndroidApi,
    },
    'catalog': defaultCatalog.toJson(),
    'models': {
      'ocr': models.ocr.map((e) => e.toJson()).toList(),
      'local_ai': models.localAi.map((e) => e.toJson()).toList(),
      'remote_ai': models.remoteAi.toJson(),
    },
    'endpoints': endpoints,
  };
}

// ---------------------------------------------------------------------------
// Brands & catalog
// ---------------------------------------------------------------------------

class Brand {
  const Brand({
    required this.id,
    required this.slug,
    required this.name,
    this.nameEn = '',
    this.tagline = '',
    this.description = '',
    this.website = '',
    this.colorHex = '#2D8CFF',
    this.verificationStatus = '',
    this.catalog = const CatalogSummary(),
    this.logoUrl = '',
  });

  final String id;
  final String slug;
  final String name;
  final String nameEn;
  final String tagline;
  final String description;
  final String website;
  final String colorHex;
  final String verificationStatus;
  final CatalogSummary catalog;
  final String logoUrl;

  bool get hasPriceList => catalog.variantCount > 0;

  factory Brand.fromJson(Map<String, dynamic> json) {
    final summary = CatalogSummary.fromJson(_map(json['catalog']));
    return Brand(
      id: _str(json['id'], _str(json['slug'])),
      slug: _str(json['slug'], _str(json['id'])),
      name: _str(json['name'], 'برند'),
      nameEn: _str(json['name_en']),
      tagline: _str(json['tagline']),
      description: _str(json['description']),
      website: _str(json['website']),
      colorHex: _str(json['color'], '#2D8CFF'),
      verificationStatus: _str(json['verification_status'], summary.status),
      catalog: summary,
      logoUrl: _str(json['logo_url']),
    );
  }

  Map<String, dynamic> toJson() => {
    'id': id,
    'slug': slug,
    'name': name,
    'name_en': nameEn,
    'tagline': tagline,
    'description': description,
    'website': website,
    'color': colorHex,
    'verification_status': verificationStatus,
    'catalog': catalog.toJson(),
    'logo_url': logoUrl,
  };
}

class PriceColumn {
  const PriceColumn({required this.key, required this.label});
  final String key;
  final String label;

  factory PriceColumn.fromJson(Map<String, dynamic> json) => PriceColumn(
    key: _str(json['key']),
    label: _str(json['label'], _str(json['key'])),
  );

  Map<String, dynamic> toJson() => {'key': key, 'label': label};
}

class CatalogVariant {
  const CatalogVariant({
    required this.id,
    required this.size,
    this.code = '',
    this.bagCount,
    this.rangeFrom,
    this.rangeTo,
    this.prices = const {},
    this.sourceSize,
    this.length,
    this.note = '',
  });

  final String id;
  final String size;

  /// Printed product code (Azin / Newpipe). Empty for Iran Ettehad, whose
  /// price list does not print per-row codes. Purely additive; old JSON
  /// without a `code` key still parses.
  final String code;
  final int? bagCount;
  final String? rangeFrom;
  final String? rangeTo;
  final Map<String, int?> prices;
  final String? sourceSize;
  final String? length;
  final String note;

  bool get isRange => rangeFrom != null && rangeTo != null;

  bool get hasAnyPrice => prices.values.any((value) => value != null);

  int? get minPrice {
    final values = prices.values.whereType<int>();
    if (values.isEmpty) return null;
    return values.reduce((a, b) => a < b ? a : b);
  }

  int? get maxPrice {
    final values = prices.values.whereType<int>();
    if (values.isEmpty) return null;
    return values.reduce((a, b) => a > b ? a : b);
  }

  factory CatalogVariant.fromJson(Map<String, dynamic> json) {
    final rawPrices = _map(json['prices']);
    return CatalogVariant(
      id: _str(json['id']),
      size: _str(json['size'], _str(json['range_from'])),
      code: _str(json['code']),
      bagCount: _intOrNull(json['bag_count']),
      rangeFrom: _strOrNull(json['range_from']),
      rangeTo: _strOrNull(json['range_to']),
      prices: rawPrices.map((key, value) => MapEntry(key, _intOrNull(value))),
      sourceSize: _strOrNull(json['source_size']),
      length: _strOrNull(json['length']),
      note: _str(json['note']),
    );
  }

  Map<String, dynamic> toJson() => {
    'id': id,
    'size': size,
    if (code.isNotEmpty) 'code': code,
    if (bagCount != null) 'bag_count': bagCount,
    if (rangeFrom != null) 'range_from': rangeFrom,
    if (rangeTo != null) 'range_to': rangeTo,
    'prices': prices,
    if (sourceSize != null) 'source_size': sourceSize,
    if (length != null) 'length': length,
    if (note.isNotEmpty) 'note': note,
  };
}

class CatalogCategory {
  const CatalogCategory({
    required this.id,
    required this.title,
    this.titleEn = '',
    this.group = '',
    this.description = '',
    this.unit = 'عدد',
    this.columns = const [],
    this.variants = const [],
  });

  final String id;
  final String title;
  final String titleEn;
  final String group;
  final String description;
  final String unit;
  final List<PriceColumn> columns;
  final List<CatalogVariant> variants;

  bool get hasAnyPrice => variants.any((variant) => variant.hasAnyPrice);

  factory CatalogCategory.fromJson(Map<String, dynamic> json) =>
      CatalogCategory(
        id: _str(json['id']),
        title: _str(json['title'], _str(json['id'])),
        titleEn: _str(json['title_en']),
        group: _str(json['group']),
        description: _str(json['description']),
        unit: _str(json['unit'], 'عدد'),
        columns: _list(json['columns'])
            .map((e) => PriceColumn.fromJson(_map(e)))
            .toList(growable: false),
        variants: _list(json['variants'])
            .map((e) => CatalogVariant.fromJson(_map(e)))
            .toList(growable: false),
      );

  Map<String, dynamic> toJson() => {
    'id': id,
    'title': title,
    'title_en': titleEn,
    'group': group,
    'description': description,
    'unit': unit,
    'columns': columns.map((e) => e.toJson()).toList(),
    'variants': variants.map((e) => e.toJson()).toList(),
  };
}

class CatalogSource {
  const CatalogSource({
    this.site = '',
    this.pdfUrl = '',
    this.fileName = '',
    this.sha256 = '',
    this.pages = 0,
    this.extractedAt = '',
  });

  final String site;
  final String pdfUrl;
  final String fileName;
  final String sha256;
  final int pages;
  final String extractedAt;

  factory CatalogSource.fromJson(Map<String, dynamic> json) => CatalogSource(
    site: _str(json['site']),
    pdfUrl: _str(json['pdf_url']),
    fileName: _str(json['file_name']),
    sha256: _str(json['sha256']),
    pages: _int(json['pages']),
    extractedAt: _str(json['extracted_at']),
  );

  Map<String, dynamic> toJson() => {
    'site': site,
    'pdf_url': pdfUrl,
    'file_name': fileName,
    'sha256': sha256,
    'pages': pages,
    'extracted_at': extractedAt,
  };
}

class Catalog {
  const Catalog({
    this.schemaVersion = 1,
    this.brandId = 'iran-ettehad',
    this.version = '',
    this.title = '',
    this.brand = '',
    this.supplier = '',
    this.listNo = '',
    this.sourceDate = '',
    this.sourceDateGregorian = '',
    this.currency = 'IRT',
    this.currencyLabel = 'تومان',
    this.priceBasis = '',
    this.notes = const [],
    this.source = const CatalogSource(),
    this.categories = const [],
    this.verificationStatus = '',
  });

  final int schemaVersion;
  final String brandId;
  final String version;
  final String title;
  final String brand;
  final String supplier;
  final String listNo;
  final String sourceDate;
  final String sourceDateGregorian;
  final String currency;
  final String currencyLabel;
  final String priceBasis;
  final List<String> notes;
  final CatalogSource source;
  final List<CatalogCategory> categories;
  final String verificationStatus;

  bool get isEmpty => categories.every((category) => category.variants.isEmpty);

  bool get hasPrices =>
      categories.any((category) => category.variants.any((v) => v.hasAnyPrice));

  int get variantCount =>
      categories.fold(0, (sum, category) => sum + category.variants.length);

  int get pricedCellCount => categories.fold(
    0,
    (sum, category) =>
        sum +
        category.variants.fold(
          0,
          (inner, variant) =>
              inner +
              variant.prices.values.where((price) => price != null).length,
        ),
  );

  CatalogSummary get summary => CatalogSummary(
    version: version,
    listNo: listNo,
    sourceDate: sourceDate,
    currency: currency,
    variantCount: variantCount,
    categoryCount: categories.length,
    status: verificationStatus,
    title: title,
  );

  factory Catalog.fromJson(Map<String, dynamic> json) => Catalog(
    schemaVersion: _int(json['schema_version'], 1),
    brandId: _str(json['brand_id'], _str(json['brand_slug'], 'iran-ettehad')),
    version: _str(json['version']),
    title: _str(json['title']),
    brand: _str(json['brand']),
    supplier: _str(json['supplier']),
    listNo: _str(json['list_no']),
    sourceDate: _str(json['source_date']),
    sourceDateGregorian: _str(json['source_date_gregorian']),
    currency: _str(json['currency'], 'IRT'),
    currencyLabel: _str(json['currency_label'], 'تومان'),
    priceBasis: _str(json['price_basis']),
    notes: _list(json['notes']).map((e) => _str(e)).toList(growable: false),
    source: CatalogSource.fromJson(_map(json['source'])),
    categories: _list(json['categories'])
        .map((e) => CatalogCategory.fromJson(_map(e)))
        .toList(growable: false),
    verificationStatus: _str(json['verification_status']),
  );

  Map<String, dynamic> toJson() => {
    'schema_version': schemaVersion,
    'brand_id': brandId,
    'version': version,
    'title': title,
    'brand': brand,
    'supplier': supplier,
    'list_no': listNo,
    'source_date': sourceDate,
    'source_date_gregorian': sourceDateGregorian,
    'currency': currency,
    'currency_label': currencyLabel,
    'price_basis': priceBasis,
    'notes': notes,
    'source': source.toJson(),
    'categories': categories.map((e) => e.toJson()).toList(),
    'verification_status': verificationStatus,
  };
}

class CatalogHit {
  const CatalogHit({required this.category, required this.variant});
  final CatalogCategory category;
  final CatalogVariant variant;

  String get key => '${category.id}:${variant.id}';
}

/// Tolerant Persian/English search across category titles, garment sizes and
/// price column labels. Results are cheap to compute for the 167-variant bank.
List<CatalogHit> searchCatalog(
  Catalog catalog,
  String query, {
  String? categoryId,
  String sort = 'relevance',
}) {
  final normalizedQuery = normalizeSearch(query);
  final tokens = normalizedQuery
      .split(' ')
      .where((token) => token.isNotEmpty)
      .toList(growable: false);
  final hits = <CatalogHit>[];
  for (final category in catalog.categories) {
    if (categoryId != null &&
        categoryId != 'all' &&
        category.id != categoryId) {
      continue;
    }
    final categoryText = normalizeSearch(
      '${category.title} ${category.titleEn} ${category.group} ${category.description}',
    );
    for (final variant in category.variants) {
      final priceLabels = category.columns.map((c) => c.label).join(' ');
      final haystack = normalizeSearch(
        '${category.title} ${category.titleEn} ${category.group} '
        '${variant.code} '
        '${variant.size} ${variant.rangeFrom ?? ''} ${variant.rangeTo ?? ''} '
        '${variant.id.replaceAll('-', ' ')} $priceLabels',
      );
      final haystackCompact = haystack.replaceAll(' ', '');
      var score = 0;
      if (tokens.isEmpty) {
        score = 1;
      } else {
        var allMatch = true;
        for (final token in tokens) {
          final tokenCompact = token.replaceAll(' ', '');
          var tokenScore = 0;
          if (haystack.contains(token) ||
              haystackCompact.contains(tokenCompact)) {
            tokenScore = 3;
          } else if (categoryText.contains(token) ||
              categoryText.replaceAll(' ', '').contains(tokenCompact)) {
            tokenScore = 2;
          } else if (token.length > 2 &&
              _isSubsequence(token, haystack.replaceAll(' ', ''))) {
            tokenScore = 1;
          }
          if (tokenScore == 0) {
            allMatch = false;
            break;
          }
          score += tokenScore;
        }
        if (!allMatch) continue;
      }
      if (normalizedQuery.isNotEmpty &&
          variant.code.trim().isNotEmpty &&
          normalizeSearch(variant.code) == normalizedQuery) {
        // Requirement 7.3: an exact printed product code always ranks first.
        score += 5;
      }
      if (variant.hasAnyPrice) score += 1;
      hits.add(CatalogHit(category: category, variant: variant));
      // Store score in a side lookup keyed by object position; sorting below.
      _scores[_identityKey(category, variant)] = score;
    }
  }
  if (sort == 'price_asc' || sort == 'price_desc') {
    hits.sort((a, b) {
      final pa = a.variant.minPrice ?? 1 << 62;
      final pb = b.variant.minPrice ?? 1 << 62;
      return sort == 'price_asc' ? pa.compareTo(pb) : pb.compareTo(pa);
    });
  } else if (sort == 'relevance' && normalizedQuery.isNotEmpty) {
    hits.sort(
      (a, b) => (_scores[_identityKey(b.category, b.variant)] ?? 0).compareTo(
        _scores[_identityKey(a.category, a.variant)] ?? 0,
      ),
    );
  }
  return hits;
}

final Map<String, int> _scores = <String, int>{};

String _identityKey(CatalogCategory category, CatalogVariant variant) =>
    '${category.id}::${variant.id}';

bool _isSubsequence(String needle, String haystack) {
  var index = 0;
  for (var i = 0; i < haystack.length && index < needle.length; i++) {
    if (haystack.codeUnitAt(i) == needle.codeUnitAt(index)) index++;
  }
  return index == needle.length;
}

// ---------------------------------------------------------------------------
// User & invoice
// ---------------------------------------------------------------------------

class AppUser {
  const AppUser({
    required this.id,
    required this.name,
    required this.mobile,
    this.company = '',
    this.role = 'azin_customer',
    this.createdAt,
  });

  final int id;
  final String name;
  final String mobile;
  final String company;
  final String role;
  final DateTime? createdAt;

  String get initials {
    final clean = name.trim();
    if (clean.isEmpty) return 'ک';
    final parts = clean.split(RegExp(r'\s+'));
    if (parts.length >= 2) {
      return '${parts.first.characters.first}${parts[1].characters.first}';
    }
    return clean.characters.take(2).toString();
  }

  factory AppUser.fromJson(Map<String, dynamic> json) => AppUser(
    id: _int(json['id']),
    name: _str(json['name'], _str(json['display_name'], 'کاربر')),
    mobile: normalizeMobile(_str(json['mobile'])),
    company: _str(json['company']),
    role: _str(json['role'], 'azin_customer'),
    createdAt: _date(json['created_at'] ?? json['registered']),
  );

  Map<String, dynamic> toJson() => {
    'id': id,
    'name': name,
    'mobile': mobile,
    'company': company,
    'role': role,
    if (createdAt != null) 'created_at': createdAt!.toIso8601String(),
  };
}

class CustomerInfo {
  const CustomerInfo({this.name = '', this.phone = '', this.address = ''});
  final String name;
  final String phone;
  final String address;

  bool get isNotEmpty =>
      name.trim().isNotEmpty ||
      phone.trim().isNotEmpty ||
      address.trim().isNotEmpty;

  factory CustomerInfo.fromJson(Map<String, dynamic> json) => CustomerInfo(
    name: _str(json['name']),
    phone: _str(json['phone']),
    address: _str(json['address']),
  );

  Map<String, dynamic> toJson() => {
    'name': name.trim(),
    'phone': normalizeMobile(phone),
    'address': address.trim(),
  };

  CustomerInfo copyWith({String? name, String? phone, String? address}) =>
      CustomerInfo(
        name: name ?? this.name,
        phone: phone ?? this.phone,
        address: address ?? this.address,
      );
}

/// Normalized page region returned by the vision model: `[x, y, w, h]` in the
/// 0..1 range relative to the page image. Invalid boxes are never fabricated;
/// callers must treat a missing/invalid box as "no region returned".
class ItemBBox {
  const ItemBBox({
    required this.x,
    required this.y,
    required this.w,
    required this.h,
  });

  final double x;
  final double y;
  final double w;
  final double h;

  static const double _epsilon = 0.0001;

  /// True when every edge is finite, inside 0..1 and the box has an area.
  bool get isValid {
    if (!x.isFinite || !y.isFinite || !w.isFinite || !h.isFinite) return false;
    if (x < -_epsilon || y < -_epsilon) return false;
    if (w <= 0 || h <= 0) return false;
    if (x > 1 + _epsilon || y > 1 + _epsilon) return false;
    if (x + w > 1 + _epsilon || y + h > 1 + _epsilon) return false;
    return true;
  }

  double get left => x;
  double get top => y;
  double get right => x + w;
  double get bottom => y + h;

  factory ItemBBox.fromJson(Map<String, dynamic> json) => ItemBBox(
    x: _double(json['x']),
    y: _double(json['y']),
    w: _double(json['w']),
    h: _double(json['h']),
  );

  /// Accepts `{x,y,w,h}` or `[x,y,w,h]`; returns null when the shape is not a
  /// usable normalized box. Never guesses or clamps a broken box into range.
  static ItemBBox? tryParse(dynamic raw) {
    if (raw is Map) {
      final map = _map(raw);
      if (!map.containsKey('x') && !map.containsKey('w')) {
        // A length-4 list encoded as a map with numeric keys is not expected.
        return null;
      }
      final box = ItemBBox(
        x: _doubleOrNull(map['x']) ?? double.nan,
        y: _doubleOrNull(map['y']) ?? double.nan,
        w: _doubleOrNull(map['w']) ?? double.nan,
        h: _doubleOrNull(map['h']) ?? double.nan,
      );
      return box.isValid ? box : null;
    }
    if (raw is List && raw.length == 4) {
      final box = ItemBBox(
        x: _doubleOrNull(raw[0]) ?? double.nan,
        y: _doubleOrNull(raw[1]) ?? double.nan,
        w: _doubleOrNull(raw[2]) ?? double.nan,
        h: _doubleOrNull(raw[3]) ?? double.nan,
      );
      return box.isValid ? box : null;
    }
    return null;
  }

  Map<String, dynamic> toJson() => {'x': x, 'y': y, 'w': w, 'h': h};
}

double? _doubleOrNull(dynamic value) {
  if (value is num) {
    final result = value.toDouble();
    return result.isFinite ? result : null;
  }
  if (value is String) {
    final normalized = normalizeDigits(value)
        .replaceAll('٬', '')
        .replaceAll(',', '')
        .replaceAll('٫', '.')
        .trim();
    if (normalized.isEmpty) return null;
    final parsed = double.tryParse(normalized);
    return parsed != null && parsed.isFinite ? parsed : null;
  }
  return null;
}

class InvoiceItem {
  const InvoiceItem({
    required this.description,
    this.rawName = '',
    this.productCode = '',
    this.size = '',
    this.spec = '',
    this.quantity = 1,
    this.unit = 'عدد',
    required this.unitPrice,
    int? total,
    this.catalogId = '',
    this.note = '',
    this.brandId = '',
    this.brandName = '',
    this.needsReview = false,
    this.confidence,
    this.page,
    this.row,
    this.bbox,
    this.discount,
    this.tax,
  }) : total = total ?? quantity * unitPrice;

  final String description;

  /// Raw item name as printed/returned by the model, preserved separately from
  /// the (possibly catalog-annotated) [description]. Falls back to
  /// [description] when the source did not provide `raw_name`.
  final String rawName;
  final String productCode;
  final String size;
  final String spec;
  final int quantity;
  final String unit;
  final int unitPrice;
  final int total;
  final String catalogId;
  final String note;
  final String brandId;
  final String brandName;
  final bool needsReview;

  /// Model-reported per-row confidence (0..1), null when not provided.
  final double? confidence;

  /// 1-based page/row context assigned by the gateway (or the merged scan).
  final int? page;
  final int? row;

  /// Optional normalized region; null when the model returned none/invalid.
  final ItemBBox? bbox;

  /// Row-level Toman discount/tax as returned by the model. They are preserved
  /// for audit but NOT applied by [InvoiceTotals]; their presence forces
  /// review. Document-level discount/tax live on [InvoiceDraft].
  final int? discount;
  final int? tax;

  bool get hasRowLevelAdjustments => discount != null || tax != null;

  factory InvoiceItem.fromJson(Map<String, dynamic> json) {
    final quantity = _int(json['quantity'], 1);
    final unitPrice = _int(json['unit_price']);
    final total = _intOrNull(json['total']) ?? quantity * unitPrice;
    final rawName = _str(json['raw_name']);
    final description = _str(json['description']);
    final page = _intOrNull(json['page']);
    final row = _intOrNull(json['row']);
    final confidence = _doubleOrNull(json['confidence']);
    return InvoiceItem(
      description: description.isEmpty && rawName.isNotEmpty
          ? rawName
          : description,
      rawName: rawName.isEmpty ? description : rawName,
      productCode: _str(json['product_code']),
      size: _str(json['size']),
      spec: _str(json['spec']),
      quantity: quantity,
      unit: _str(json['unit'], 'عدد'),
      unitPrice: unitPrice,
      total: total,
      catalogId: _str(json['catalog_id']),
      note: _str(json['note']),
      brandId: _str(json['brand_id']),
      brandName: _str(json['brand_name']),
      needsReview: json['needs_review'] == true,
      confidence: confidence != null && confidence >= 0 && confidence <= 1
          ? confidence
          : null,
      page: page != null && page > 0 ? page : null,
      row: row != null && row > 0 ? row : null,
      bbox: ItemBBox.tryParse(json['bbox']),
      discount: _intOrNull(json['discount']),
      tax: _intOrNull(json['tax']),
    );
  }

  Map<String, dynamic> toJson() => {
    'description': description.trim(),
    if (rawName.trim().isNotEmpty) 'raw_name': rawName.trim(),
    'product_code': productCode.trim(),
    'size': size.trim(),
    'spec': spec.trim(),
    'quantity': quantity,
    'unit': unit.trim().isEmpty ? 'عدد' : unit.trim(),
    'unit_price': unitPrice,
    'total': total,
    'catalog_id': catalogId,
    'note': note.trim(),
    'brand_id': brandId,
    'brand_name': brandName,
    if (needsReview) 'needs_review': true,
    if (confidence != null) 'confidence': confidence,
    if (page != null) 'page': page,
    if (row != null) 'row': row,
    if (bbox != null && bbox!.isValid) 'bbox': bbox!.toJson(),
    if (discount != null) 'discount': discount,
    if (tax != null) 'tax': tax,
  };

  InvoiceItem copyWith({
    String? description,
    String? rawName,
    String? productCode,
    String? size,
    String? spec,
    int? quantity,
    String? unit,
    int? unitPrice,
    int? total,
    String? catalogId,
    String? note,
    String? brandId,
    String? brandName,
    bool? needsReview,
    double? confidence,
    int? page,
    int? row,
    ItemBBox? bbox,
    int? discount,
    int? tax,
  }) {
    final q = quantity ?? this.quantity;
    final p = unitPrice ?? this.unitPrice;
    return InvoiceItem(
      description: description ?? this.description,
      rawName: rawName ?? this.rawName,
      productCode: productCode ?? this.productCode,
      size: size ?? this.size,
      spec: spec ?? this.spec,
      quantity: q,
      unit: unit ?? this.unit,
      unitPrice: p,
      total: total ?? q * p,
      catalogId: catalogId ?? this.catalogId,
      note: note ?? this.note,
      brandId: brandId ?? this.brandId,
      brandName: brandName ?? this.brandName,
      needsReview: needsReview ?? this.needsReview,
      confidence: confidence ?? this.confidence,
      page: page ?? this.page,
      row: row ?? this.row,
      bbox: bbox ?? this.bbox,
      discount: discount ?? this.discount,
      tax: tax ?? this.tax,
    );
  }
}

class InvoiceTotals {
  const InvoiceTotals({
    required this.subtotal,
    required this.discountAmount,
    required this.taxable,
    required this.shipping,
    required this.taxAmount,
    required this.total,
  });

  final int subtotal;
  final int discountAmount;
  final int taxable;
  final int shipping;
  final int taxAmount;
  final int total;

  /// Single source of truth for invoice arithmetic. Mirrored by the backend.
  ///
  /// Money is integer Toman (never floating point). The only fractional input
  /// is the tax percentage, which is normalized to two decimal places
  /// (basis points, 0..10000) exactly like the server, then applied with
  /// integer half-up rounding. Percentage discounts use integer half-up too.
  factory InvoiceTotals.calculate({
    required List<InvoiceItem> items,
    required int discountValue,
    required String discountType,
    required double taxPercent,
    required int shipping,
  }) {
    var subtotal = BigInt.zero;
    for (final item in items) {
      final qty = item.quantity < 0 ? 0 : item.quantity;
      final price = item.unitPrice < 0 ? 0 : item.unitPrice;
      subtotal += BigInt.from(qty) * BigInt.from(price);
    }
    final subtotalInt = subtotal.toInt();
    final safeDiscount = discountValue < 0 ? 0 : discountValue;
    int discountAmount;
    if (discountType == 'percent') {
      final percent = safeDiscount > 100 ? 100 : safeDiscount;
      discountAmount = _roundHalfUp(subtotal * BigInt.from(percent), 100);
    } else {
      discountAmount = safeDiscount > subtotalInt ? subtotalInt : safeDiscount;
    }
    final safeShipping = shipping < 0 ? 0 : shipping;
    final taxable = subtotalInt - discountAmount + safeShipping;
    final bps = taxBasisPoints(taxPercent);
    final taxAmount = _roundHalfUp(
      BigInt.from(taxable) * BigInt.from(bps),
      10000,
    );
    return InvoiceTotals(
      subtotal: subtotalInt,
      discountAmount: discountAmount,
      taxable: taxable,
      shipping: safeShipping,
      taxAmount: taxAmount,
      total: taxable + taxAmount,
    );
  }

  /// Tax percent → basis points, rounded half-up to 2 decimal places, clamped
  /// to 0..100%. NaN/infinite/negative values become 0. Mirrors the server's
  /// `round($tax_percent, 2)` normalization.
  static int taxBasisPoints(double taxPercent) {
    if (!taxPercent.isFinite) return 0;
    final safe = taxPercent.clamp(0, 100).toDouble();
    return (safe * 100 + 1e-9).round().clamp(0, 10000);
  }

  /// Normalized tax percent with at most 2 decimal places.
  static double normalizeTaxPercent(double taxPercent) =>
      taxBasisPoints(taxPercent) / 100;

  static int _roundHalfUp(BigInt numerator, int denominator) {
    final d = BigInt.from(denominator);
    return ((numerator + d ~/ BigInt.two) ~/ d).toInt();
  }
}

class Invoice {
  const Invoice({
    required this.id,
    required this.number,
    this.userId = 0,
    this.status = 'issued',
    this.currency = 'IRT',
    this.brandId = '',
    this.brandName = '',
    this.priceListVersion = '',
    this.customer = const CustomerInfo(),
    this.items = const [],
    this.subtotal = 0,
    this.discountValue = 0,
    this.discountType = 'amount',
    this.discountAmount = 0,
    this.taxPercent = 0,
    this.taxAmount = 0,
    this.shipping = 0,
    this.total = 0,
    this.notes = '',
    this.validUntil,
    this.source = 'manual',
    this.pdfUrl = '',
    this.meta = const {},
    this.revision = 1,
    this.rootInvoiceId = 0,
    this.supersedesId = 0,
    this.isCurrent = true,
    this.issuedAt,
    this.lockedAt,
    this.createdAt,
    this.updatedAt,
  });

  final int id;
  final String number;
  final int userId;
  final String status;
  final String currency;
  final String brandId;
  final String brandName;
  final String priceListVersion;
  final CustomerInfo customer;
  final List<InvoiceItem> items;
  final int subtotal;
  final int discountValue;
  final String discountType;
  final int discountAmount;
  final double taxPercent;
  final int taxAmount;
  final int shipping;
  final int total;
  final String notes;
  final DateTime? validUntil;
  final String source;
  final String pdfUrl;
  final Map<String, dynamic> meta;
  final int revision;
  final int rootInvoiceId;
  final int supersedesId;
  final bool isCurrent;
  final DateTime? issuedAt;
  final DateTime? lockedAt;
  final DateTime? createdAt;
  final DateTime? updatedAt;

  bool get isDraft => status == 'draft';
  bool get isLocked => status == 'issued' || lockedAt != null;
  bool get hasPdf => pdfUrl.trim().isNotEmpty;

  InvoiceTotals get totals => InvoiceTotals(
    subtotal: subtotal,
    discountAmount: discountAmount,
    taxable: subtotal - discountAmount + shipping,
    shipping: shipping,
    taxAmount: taxAmount,
    total: total,
  );

  factory Invoice.fromJson(Map<String, dynamic> json) => Invoice(
    id: _int(json['id']),
    number: _str(json['number']),
    userId: _int(json['user_id']),
    status: _str(json['status'], 'issued'),
    currency: _str(json['currency'], 'IRT'),
    brandId: _str(json['brand_id']),
    brandName: _str(json['brand_name']),
    priceListVersion: _str(json['price_list_version']),
    customer: CustomerInfo.fromJson(_map(json['customer'])),
    items: _list(json['items'])
        .map((e) => InvoiceItem.fromJson(_map(e)))
        .toList(growable: false),
    subtotal: _int(json['subtotal']),
    discountValue: _int(json['discount_value'] ?? json['discount']),
    discountType: _str(json['discount_type'], 'amount'),
    discountAmount: _int(json['discount_amount']),
    taxPercent: _double(json['tax_percent']),
    taxAmount: _int(json['tax_amount']),
    shipping: _int(json['shipping']),
    total: _int(json['total']),
    notes: _str(json['notes']),
    validUntil: _date(json['valid_until']),
    source: _str(json['source'], 'manual'),
    pdfUrl: _str(json['pdf_url']),
    meta: _map(json['meta']),
    revision: _int(json['revision'], 1),
    rootInvoiceId: _int(json['root_invoice_id']),
    supersedesId: _int(json['supersedes_id']),
    isCurrent: json['is_current'] is bool ? json['is_current'] as bool : true,
    issuedAt: _date(json['issued_at']),
    lockedAt: _date(json['locked_at']),
    createdAt: _date(json['created_at']),
    updatedAt: _date(json['updated_at']),
  );

  Invoice copyWith({
    int? id,
    String? number,
    String? status,
    String? pdfUrl,
    DateTime? updatedAt,
    int? total,
    int? subtotal,
    int? discountAmount,
    int? taxAmount,
  }) => Invoice(
    id: id ?? this.id,
    number: number ?? this.number,
    userId: userId,
    status: status ?? this.status,
    currency: currency,
    brandId: brandId,
    brandName: brandName,
    priceListVersion: priceListVersion,
    customer: customer,
    items: items,
    subtotal: subtotal ?? this.subtotal,
    discountValue: discountValue,
    discountType: discountType,
    discountAmount: discountAmount ?? this.discountAmount,
    taxPercent: taxPercent,
    taxAmount: taxAmount ?? this.taxAmount,
    shipping: shipping,
    total: total ?? this.total,
    notes: notes,
    validUntil: validUntil,
    source: source,
    pdfUrl: pdfUrl ?? this.pdfUrl,
    meta: meta,
    revision: revision,
    rootInvoiceId: rootInvoiceId,
    supersedesId: supersedesId,
    isCurrent: isCurrent,
    issuedAt: issuedAt,
    lockedAt: lockedAt,
    createdAt: createdAt,
    updatedAt: updatedAt ?? this.updatedAt,
  );
}

/// Editable invoice form state; [toPayload] is the exact request body.
class InvoiceDraft {
  InvoiceDraft({
    this.id,
    this.number = '',
    this.status = 'issued',
    this.brandId = '',
    this.brandName = '',
    this.priceListVersion = '',
    CustomerInfo customer = const CustomerInfo(),
    List<InvoiceItem> items = const [],
    this.discountValue = 0,
    this.discountType = 'amount',
    this.taxPercent = 0,
    this.shipping = 0,
    this.notes = '',
    this.validUntil,
    this.source = 'manual',
    Map<String, dynamic>? meta,
  }) : customer = customer,
       items = List<InvoiceItem>.from(items),
       meta = Map<String, dynamic>.from(meta ?? const {});

  int? id;
  String number;
  String status;
  String brandId;
  String brandName;
  String priceListVersion;
  CustomerInfo customer;
  List<InvoiceItem> items;
  int discountValue;
  String discountType;
  double taxPercent;
  int shipping;
  String notes;
  DateTime? validUntil;
  String source;
  Map<String, dynamic> meta;

  InvoiceTotals get totals => InvoiceTotals.calculate(
    items: items,
    discountValue: discountValue,
    discountType: discountType,
    taxPercent: taxPercent,
    shipping: shipping,
  );

  factory InvoiceDraft.fromInvoice(Invoice invoice) => InvoiceDraft(
    id: invoice.id,
    number: invoice.number,
    status: invoice.status,
    brandId: invoice.brandId,
    brandName: invoice.brandName,
    priceListVersion: invoice.priceListVersion,
    customer: invoice.customer,
    items: invoice.items,
    discountValue: invoice.discountValue,
    discountType: invoice.discountType,
    taxPercent: invoice.taxPercent,
    shipping: invoice.shipping,
    notes: invoice.notes,
    validUntil: invoice.validUntil,
    source: invoice.source,
    meta: invoice.meta,
  );

  factory InvoiceDraft.fromJson(Map<String, dynamic> json) => InvoiceDraft(
    id: _intOrNull(json['id']),
    number: _str(json['number']),
    status: _str(json['status'], 'issued'),
    brandId: _str(json['brand_id']),
    brandName: _str(json['brand_name']),
    priceListVersion: _str(json['price_list_version']),
    customer: CustomerInfo.fromJson(_map(json['customer'])),
    items: _list(json['items'])
        .map((e) => InvoiceItem.fromJson(_map(e)))
        .toList(),
    discountValue: _int(json['discount_value'] ?? json['discount']),
    discountType: _str(json['discount_type'], 'amount'),
    taxPercent: _double(json['tax_percent']),
    shipping: _int(json['shipping']),
    notes: _str(json['notes']),
    validUntil: _date(json['valid_until']),
    source: _str(json['source'], 'manual'),
    meta: _map(json['meta']),
  );

  Map<String, dynamic> toPayload() => {
    'number': number.trim(),
    'status': status == 'draft' ? 'draft' : 'issued',
    'brand_id': brandId,
    'brand_name': brandName,
    'price_list_version': priceListVersion,
    'customer': customer.toJson(),
    'items': items.map((item) => item.toJson()).toList(),
    'discount': discountValue < 0 ? 0 : discountValue,
    'discount_type': discountType == 'percent' ? 'percent' : 'amount',
    'tax_percent': taxPercent.isFinite ? taxPercent.clamp(0, 100) : 0,
    'shipping': shipping < 0 ? 0 : shipping,
    'notes': notes.trim(),
    'valid_until': validUntil == null ? null : _dateOnly(validUntil),
    'source': source,
    'meta': meta,
  };

  Map<String, dynamic> toJson() => {...toPayload(), if (id != null) 'id': id};

  InvoiceDraft copyWith({
    int? id,
    String? number,
    String? status,
    String? brandId,
    String? brandName,
    String? priceListVersion,
    CustomerInfo? customer,
    List<InvoiceItem>? items,
    int? discountValue,
    String? discountType,
    double? taxPercent,
    int? shipping,
    String? notes,
    DateTime? validUntil,
    bool clearValidUntil = false,
    String? source,
    Map<String, dynamic>? meta,
  }) => InvoiceDraft(
    id: id ?? this.id,
    number: number ?? this.number,
    status: status ?? this.status,
    brandId: brandId ?? this.brandId,
    brandName: brandName ?? this.brandName,
    priceListVersion: priceListVersion ?? this.priceListVersion,
    customer: customer ?? this.customer,
    items: items ?? this.items,
    discountValue: discountValue ?? this.discountValue,
    discountType: discountType ?? this.discountType,
    taxPercent: taxPercent ?? this.taxPercent,
    shipping: shipping ?? this.shipping,
    notes: notes ?? this.notes,
    validUntil: clearValidUntil ? null : (validUntil ?? this.validUntil),
    source: source ?? this.source,
    meta: meta ?? this.meta,
  );
}

// ---------------------------------------------------------------------------
// Leads, notifications, updates
// ---------------------------------------------------------------------------

enum LeadChannel {
  sms('sms', 'پیامک', 'پیامک به شماره ثبت‌شده'),
  whatsapp('whatsapp', 'واتساپ', 'ارسال فایل از طریق واتساپ'),
  bale('bale', 'ربات بله', 'ارسال از طریق ربات بله');

  const LeadChannel(this.value, this.label, this.hint);
  final String value;
  final String label;
  final String hint;
}

class LeadDraft {
  const LeadDraft({
    required this.mobile,
    this.name = '',
    this.brandId = '',
    this.brandName = '',
    this.channel = LeadChannel.sms,
    this.note = '',
    this.consent = false,
  });

  final String mobile;
  final String name;
  final String brandId;
  final String brandName;
  final LeadChannel channel;
  final String note;
  final bool consent;

  Map<String, dynamic> toJson() => {
    'mobile': normalizeMobile(mobile),
    'name': name.trim(),
    'brand': brandId,
    'brand_name': brandName,
    'channel': channel.value,
    'note': note.trim(),
    'consent': consent,
  };
}

class AppNotification {
  const AppNotification({
    required this.id,
    required this.title,
    required this.body,
    this.type = 'info',
    this.readAt,
    this.createdAt,
  });

  final int id;
  final String title;
  final String body;
  final String type;
  final DateTime? readAt;
  final DateTime? createdAt;

  bool get isRead => readAt != null;

  factory AppNotification.fromJson(Map<String, dynamic> json) =>
      AppNotification(
        id: _int(json['id']),
        title: _str(json['title']),
        body: _str(json['body']),
        type: _str(json['type'], 'info'),
        readAt: _date(json['read_at']),
        createdAt: _date(json['created_at']),
      );
}

class ApkPart {
  const ApkPart({required this.url, this.size = 0});
  final String url;
  final int size;

  factory ApkPart.fromJson(Map<String, dynamic> json) =>
      ApkPart(url: _str(json['url']), size: _int(json['size']));
}

class UpdateInfo {
  const UpdateInfo({
    required this.version,
    required this.buildNumber,
    required this.apkUrl,
    required this.sha256,
    required this.size,
    this.apkParts = const [],
    this.changelog = const [],
    this.mandatory = false,
    this.minSupportedBuild = 0,
    this.publishedAt,
    this.releaseUrl = '',
    this.versionCode = 0,
    this.minimumSupportedVersion = '',
    this.releaseNotes = '',
    this.updateType = '',
    this.supportedPlatform = 'android',
    this.downloadEnabled = true,
  });

  final String version;
  final int buildNumber;
  final String apkUrl;
  final List<ApkPart> apkParts;
  final String sha256;
  final int size;
  final List<String> changelog;
  final bool mandatory;
  final int minSupportedBuild;
  final DateTime? publishedAt;
  final String releaseUrl;

  /// V3 contract fields (`version_code`, `minimum_supported_version`,
  /// `release_notes`, `update_type`, `supported_platform`, `download_enabled`).
  final int versionCode;
  final String minimumSupportedVersion;
  final String releaseNotes;
  final String updateType;
  final String supportedPlatform;
  final bool downloadEnabled;

  int get effectiveVersionCode => versionCode > 0 ? versionCode : buildNumber;

  bool get hasParts => apkParts.isNotEmpty && apkUrl.trim().isEmpty;

  bool supportsPlatform(String platform) =>
      supportedPlatform.trim().isEmpty ||
      supportedPlatform.toLowerCase().contains(platform.toLowerCase());

  List<String> get downloadSources => apkUrl.trim().isNotEmpty
      ? [apkUrl.trim()]
      : apkParts
            .map((part) => part.url.trim())
            .where((url) => url.isNotEmpty)
            .toList(growable: false);

  static bool isHttpsUrl(String url) {
    final uri = Uri.tryParse(url.trim());
    return uri != null && uri.scheme == 'https' && uri.host.isNotEmpty;
  }

  bool get hasValidSha256 =>
      RegExp(r'^[0-9a-f]{64}$').hasMatch(sha256.trim().toLowerCase());

  bool get hasHttpsDownload {
    final sources = downloadSources;
    return downloadEnabled && sources.isNotEmpty && sources.every(isHttpsUrl);
  }

  /// True only when every safety precondition for an installable artifact is
  /// present: enabled download, HTTPS source(s), valid SHA-256 and a known size.
  bool get isInstallable => hasHttpsDownload && hasValidSha256 && size > 0;

  factory UpdateInfo.fromJson(Map<String, dynamic> json) {
    final build = _int(json['version_code'], _int(json['build_number']));
    final type = _str(json['update_type']);
    return UpdateInfo(
      version: _str(json['version']),
      buildNumber: build,
      versionCode: build,
      apkUrl: _str(json['apk_url'], _str(json['apk_download_url'])),
      apkParts: _list(json['apk_parts'])
          .map((e) => ApkPart.fromJson(_map(e)))
          .toList(growable: false),
      sha256: _str(json['sha256']).toLowerCase(),
      size: _int(json['size'], _int(json['apk_size'])),
      changelog: _list(json['changelog'])
          .map((e) => _str(e))
          .toList(growable: false),
      mandatory: json['mandatory'] == true || type == 'mandatory',
      minSupportedBuild: _int(
        json['min_supported_build'],
        _int(json['minimum_supported_version_code']),
      ),
      publishedAt: _date(json['published_at'] ?? json['release_date']),
      releaseUrl: _str(json['release_url']),
      minimumSupportedVersion: _str(json['minimum_supported_version']),
      releaseNotes: _str(json['release_notes']),
      updateType: type,
      supportedPlatform: _str(json['supported_platform'], 'android'),
      downloadEnabled: json['download_enabled'] is bool
          ? json['download_enabled'] as bool
          : true,
    );
  }
}

class UpdateStatus {
  const UpdateStatus({
    required this.currentVersion,
    required this.currentBuild,
    this.latest,
    this.available = false,
    this.forced = false,
    this.error,
    this.fromCache = false,
    this.fromBootstrap = false,
  });

  final String currentVersion;
  final int currentBuild;
  final UpdateInfo? latest;
  final bool available;
  final bool forced;
  final String? error;

  /// True when this status came from the last verified signed manifest because
  /// the server could not be reached.
  final bool fromCache;

  /// True when this status came from the signed policy bundled with the app.
  final bool fromBootstrap;

  bool get hasUpdate => available && latest != null;

  Map<String, dynamic> toJson() => {
    'current_version': currentVersion,
    'current_build': currentBuild,
    'available': available,
    'forced': forced,
    'from_cache': fromCache,
    'from_bootstrap': fromBootstrap,
    'latest': latest == null ? null : _updateToJson(latest!),
  };

  factory UpdateStatus.fromJson(Map<String, dynamic> json) => UpdateStatus(
    currentVersion: _str(json['current_version']),
    currentBuild: _int(json['current_build']),
    available: json['available'] == true,
    forced: json['forced'] == true,
    fromCache: json['from_cache'] == true,
    fromBootstrap: json['from_bootstrap'] == true,
    latest: json['latest'] is Map
        ? UpdateInfo.fromJson(_map(json['latest']))
        : null,
  );
}

Map<String, dynamic> _updateToJson(UpdateInfo u) => {
  'version': u.version,
  'build_number': u.buildNumber,
  'apk_url': u.apkUrl,
  'apk_parts': u.apkParts.map((e) => {'url': e.url, 'size': e.size}).toList(),
  'sha256': u.sha256,
  'size': u.size,
  'changelog': u.changelog,
  'mandatory': u.mandatory,
  'min_supported_build': u.minSupportedBuild,
  'published_at': u.publishedAt?.toIso8601String(),
  'release_url': u.releaseUrl,
  'version_code': u.effectiveVersionCode,
  'minimum_supported_version': u.minimumSupportedVersion,
  'release_notes': u.releaseNotes,
  'update_type': u.updateType,
  'supported_platform': u.supportedPlatform,
  'download_enabled': u.downloadEnabled,
};

String prettyJson(Object? value) =>
    const JsonEncoder.withIndent('  ').convert(value);
