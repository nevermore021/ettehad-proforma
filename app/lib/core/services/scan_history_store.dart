import 'dart:convert';
import 'dart:io';
import 'dart:math';

import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';

import 'invoice_parser.dart';
import 'scan_service.dart';

// ---------------------------------------------------------------------------
// Entry model
// ---------------------------------------------------------------------------

/// One persisted scan attempt (completed, partial, failed or cancelled).
///
/// Entries are stored as `<app support>/scan_history/u<userId>/<id>.json` and
/// never deleted automatically: only an explicit [ScanHistoryStore.delete]
/// removes an entry and its copied images. Images/PDFs are copied into
/// `<id>/` next to the JSON so history survives cache cleanup; rescanning a
/// history entry reuses [inputPaths] and leaves the old entry untouched.
///
/// [rawOutput] is capped at [ScanHistoryStore.defaultMaxRawOutputChars]
/// (32 KiB of UTF-16 code units) per entry; when the cap (or the server's own
/// truncation flag) was hit, [rawOutputTruncated] is true.
class ScanHistoryEntry {
  const ScanHistoryEntry({
    required this.id,
    required this.userId,
    required this.createdAt,
    required this.updatedAt,
    this.source = 'camera',
    this.status = 'completed',
    this.requestedModel,
    this.usedModel,
    this.provider,
    this.usedAi = false,
    this.aiEngine = '',
    this.ocrEngine = '',
    this.fallbackUsed = false,
    this.durationMs = 0,
    this.pageCount = 0,
    this.completedPages = 0,
    this.failedPages = const [],
    this.itemCount = 0,
    this.confidence = 0,
    this.needsReview = false,
    this.rawText = '',
    this.rawOutput = '',
    this.rawOutputTruncated = false,
    this.warnings = const [],
    this.error,
    this.errorCode,
    this.aiUnavailableReason,
    this.originalImagePaths = const [],
    this.processedImagePaths = const [],
    this.inputPaths = const [],
    this.resultJson = const {},
    this.gateway = const {},
    this.verification = const {},
    this.userEdits = const [],
    this.invoiceId,
  });

  final String id;
  final int userId;
  final DateTime createdAt;
  final DateTime updatedAt;

  /// camera | gallery | pdf
  final String source;

  /// completed | partial | failed | cancelled
  final String status;
  final String? requestedModel;
  final String? usedModel;
  final String? provider;
  final bool usedAi;
  final String aiEngine;
  final String ocrEngine;
  final bool fallbackUsed;
  final int durationMs;
  final int pageCount;
  final int completedPages;
  final List<int> failedPages;
  final int itemCount;
  final double confidence;
  final bool needsReview;
  final String rawText;
  final String rawOutput;
  final bool rawOutputTruncated;
  final List<String> warnings;
  final String? error;
  final String? errorCode;
  final String? aiUnavailableReason;

  /// Copied images for display: picked originals for images; rendered pages
  /// for PDFs.
  final List<String> originalImagePaths;

  /// Copied prepared vision JPEGs actually sent to the model.
  final List<String> processedImagePaths;

  /// Copied inputs for rescanning: originals for images; `[copied PDF]` for
  /// PDFs. Empty when no copy could be made.
  final List<String> inputPaths;

  /// Normalized [ExtractionResult.toJson] (items, totals, verification, ...).
  final Map<String, dynamic> resultJson;
  final Map<String, dynamic> gateway;
  final Map<String, dynamic> verification;
  final List<Map<String, dynamic>> userEdits;

  /// Invoice created from this scan, when the editor saved it.
  final int? invoiceId;

  /// Parsed normalized result, or null for failed/cancelled entries or when
  /// the stored JSON is corrupt.
  ExtractionResult? get result {
    if (resultJson.isEmpty) return null;
    // A structurally corrupt normalized result (missing the items list or the
    // customer object that every stored result has) is treated as unavailable
    // instead of being shown as an empty, misleading extraction.
    if (resultJson['items'] is! List || resultJson['customer'] is! Map) {
      return null;
    }
    try {
      return ExtractionResult.fromJson(resultJson);
    } catch (_) {
      return null;
    }
  }

  List<String> get rescanInputPaths => inputPaths;

  bool get hasResult => resultJson.isNotEmpty;
  bool get isFailed => status == 'failed' || status == 'cancelled';
  bool get isPartial => status == 'partial';

  String get modelLabel {
    for (final value in [usedModel, requestedModel, aiEngine]) {
      if (value != null && value.trim().isNotEmpty) return value.trim();
    }
    return ocrEngine.trim().isEmpty ? '—' : ocrEngine.trim();
  }

  Map<String, dynamic> toJson() => {
    'schema': 1,
    'id': id,
    'user_id': userId,
    'created_at': createdAt.toUtc().toIso8601String(),
    'updated_at': updatedAt.toUtc().toIso8601String(),
    'source': source,
    'status': status,
    'requested_model': requestedModel,
    'used_model': usedModel,
    'provider': provider,
    'used_ai': usedAi,
    'ai_engine': aiEngine,
    'ocr_engine': ocrEngine,
    'fallback_used': fallbackUsed,
    'duration_ms': durationMs,
    'page_count': pageCount,
    'completed_pages': completedPages,
    'failed_pages': failedPages,
    'item_count': itemCount,
    'confidence': confidence,
    'needs_review': needsReview,
    'raw_text': rawText,
    'raw_output': rawOutput,
    'raw_output_truncated': rawOutputTruncated,
    'warnings': warnings,
    'error': error,
    'error_code': errorCode,
    'ai_unavailable_reason': aiUnavailableReason,
    'original_image_paths': originalImagePaths,
    'processed_image_paths': processedImagePaths,
    'input_paths': inputPaths,
    'result_json': resultJson,
    'gateway': gateway,
    'verification': verification,
    'user_edits': userEdits,
    'invoice_id': invoiceId,
  };

  factory ScanHistoryEntry.fromJson(Map<String, dynamic> json) {
    final created =
        DateTime.tryParse(_hStr(json['created_at']))?.toLocal() ??
        DateTime.fromMillisecondsSinceEpoch(0);
    final updated =
        DateTime.tryParse(_hStr(json['updated_at']))?.toLocal() ?? created;
    return ScanHistoryEntry(
      id: _hStr(json['id']),
      userId: _hInt(json['user_id']),
      createdAt: created,
      updatedAt: updated,
      source: _hStr(json['source'], 'camera'),
      status: _hStr(json['status'], 'completed'),
      requestedModel: _hStrOrNull(json['requested_model']),
      usedModel: _hStrOrNull(json['used_model']),
      provider: _hStrOrNull(json['provider']),
      usedAi: json['used_ai'] == true,
      aiEngine: _hStr(json['ai_engine']),
      ocrEngine: _hStr(json['ocr_engine']),
      fallbackUsed: json['fallback_used'] == true,
      durationMs: _hInt(json['duration_ms']),
      pageCount: _hInt(json['page_count']),
      completedPages: _hInt(json['completed_pages']),
      failedPages: _hIntList(json['failed_pages']),
      itemCount: _hInt(json['item_count']),
      confidence: _hDouble(json['confidence']),
      needsReview: json['needs_review'] == true,
      rawText: _hStr(json['raw_text']),
      rawOutput: _hStr(json['raw_output']),
      rawOutputTruncated: json['raw_output_truncated'] == true,
      warnings: _hStrList(json['warnings']),
      error: _hStrOrNull(json['error']),
      errorCode: _hStrOrNull(json['error_code']),
      aiUnavailableReason: _hStrOrNull(json['ai_unavailable_reason']),
      originalImagePaths: _hStrList(json['original_image_paths']),
      processedImagePaths: _hStrList(json['processed_image_paths']),
      inputPaths: _hStrList(json['input_paths']),
      resultJson: _hMap(json['result_json']),
      gateway: _hMap(json['gateway']),
      verification: _hMap(json['verification']),
      userEdits: _hMapList(json['user_edits']),
      invoiceId: _hIntOrNull(json['invoice_id']),
    );
  }

  ScanHistoryEntry copyWith({
    String? id,
    int? userId,
    DateTime? createdAt,
    DateTime? updatedAt,
    String? source,
    String? status,
    String? requestedModel,
    String? usedModel,
    String? provider,
    bool? usedAi,
    String? aiEngine,
    String? ocrEngine,
    bool? fallbackUsed,
    int? durationMs,
    int? pageCount,
    int? completedPages,
    List<int>? failedPages,
    int? itemCount,
    double? confidence,
    bool? needsReview,
    String? rawText,
    String? rawOutput,
    bool? rawOutputTruncated,
    List<String>? warnings,
    String? error,
    String? errorCode,
    String? aiUnavailableReason,
    List<String>? originalImagePaths,
    List<String>? processedImagePaths,
    List<String>? inputPaths,
    Map<String, dynamic>? resultJson,
    Map<String, dynamic>? gateway,
    Map<String, dynamic>? verification,
    List<Map<String, dynamic>>? userEdits,
    int? invoiceId,
  }) => ScanHistoryEntry(
    id: id ?? this.id,
    userId: userId ?? this.userId,
    createdAt: createdAt ?? this.createdAt,
    updatedAt: updatedAt ?? this.updatedAt,
    source: source ?? this.source,
    status: status ?? this.status,
    requestedModel: requestedModel ?? this.requestedModel,
    usedModel: usedModel ?? this.usedModel,
    provider: provider ?? this.provider,
    usedAi: usedAi ?? this.usedAi,
    aiEngine: aiEngine ?? this.aiEngine,
    ocrEngine: ocrEngine ?? this.ocrEngine,
    fallbackUsed: fallbackUsed ?? this.fallbackUsed,
    durationMs: durationMs ?? this.durationMs,
    pageCount: pageCount ?? this.pageCount,
    completedPages: completedPages ?? this.completedPages,
    failedPages: failedPages ?? this.failedPages,
    itemCount: itemCount ?? this.itemCount,
    confidence: confidence ?? this.confidence,
    needsReview: needsReview ?? this.needsReview,
    rawText: rawText ?? this.rawText,
    rawOutput: rawOutput ?? this.rawOutput,
    rawOutputTruncated: rawOutputTruncated ?? this.rawOutputTruncated,
    warnings: warnings ?? this.warnings,
    error: error ?? this.error,
    errorCode: errorCode ?? this.errorCode,
    aiUnavailableReason: aiUnavailableReason ?? this.aiUnavailableReason,
    originalImagePaths: originalImagePaths ?? this.originalImagePaths,
    processedImagePaths: processedImagePaths ?? this.processedImagePaths,
    inputPaths: inputPaths ?? this.inputPaths,
    resultJson: resultJson ?? this.resultJson,
    gateway: gateway ?? this.gateway,
    verification: verification ?? this.verification,
    userEdits: userEdits ?? this.userEdits,
    invoiceId: invoiceId ?? this.invoiceId,
  );
}

// ---------------------------------------------------------------------------
// JSON helpers (tolerant; corrupt values fall back to safe defaults)
// ---------------------------------------------------------------------------

Map<String, dynamic> _hMap(dynamic value) =>
    value is Map ? Map<String, dynamic>.from(value) : <String, dynamic>{};

List<Map<String, dynamic>> _hMapList(dynamic value) {
  if (value is! List) return const [];
  return value
      .whereType<Map>()
      .map((entry) => Map<String, dynamic>.from(entry))
      .toList(growable: false);
}

List<String> _hStrList(dynamic value) {
  if (value is! List) return const [];
  return value
      .map((entry) => entry == null ? '' : entry.toString())
      .where((entry) => entry.isNotEmpty)
      .toList(growable: false);
}

List<int> _hIntList(dynamic value) {
  if (value is! List) return const [];
  final result = <int>[];
  for (final entry in value) {
    final parsed = _hIntOrNull(entry);
    if (parsed != null) result.add(parsed);
  }
  return result;
}

String _hStr(dynamic value, [String fallback = '']) =>
    value == null ? fallback : value.toString();

String? _hStrOrNull(dynamic value) {
  if (value == null) return null;
  final text = value.toString().trim();
  return text.isEmpty ? null : text;
}

int _hInt(dynamic value, [int fallback = 0]) {
  if (value is int) return value;
  if (value is num) return value.isFinite ? value.round() : fallback;
  if (value is String) return int.tryParse(value.trim()) ?? fallback;
  return fallback;
}

int? _hIntOrNull(dynamic value) {
  if (value == null) return null;
  if (value is int) return value;
  if (value is num) return value.isFinite ? value.round() : null;
  if (value is String) return int.tryParse(value.trim());
  return null;
}

double _hDouble(dynamic value, [double fallback = 0]) {
  if (value is num) return value.isFinite ? value.toDouble() : fallback;
  if (value is String) {
    final parsed = double.tryParse(value.trim());
    return parsed != null && parsed.isFinite ? parsed : fallback;
  }
  return fallback;
}

Map<String, dynamic> _deepCopyMap(Map<String, dynamic> value) {
  try {
    final decoded = jsonDecode(jsonEncode(value));
    if (decoded is Map) return Map<String, dynamic>.from(decoded);
  } catch (_) {
    // Fall through to a shallow copy.
  }
  return Map<String, dynamic>.from(value);
}

// ---------------------------------------------------------------------------
// Store
// ---------------------------------------------------------------------------

/// Persistent per-user scan history under the app support directory.
///
/// * One JSON file per scan: `<support>/scan_history/u<userId>/<id>.json`.
/// * Images/PDFs are copied into `<support>/scan_history/u<userId>/<id>/`.
/// * [userId] parameters are optional: when omitted the store uses
///   [userIdProvider] (wired to the signed-in user in providers.dart) or 0.
/// * Corrupt/invalid files are skipped by [list]/[get] and named in
///   [lastLoadWarnings]; they never crash the history screen.
/// * Entries are kept until explicit [delete]; rescanning never deletes.
class ScanHistoryStore {
  ScanHistoryStore({
    Future<Directory> Function()? supportDirProvider,
    int Function()? userIdProvider,
    this.maxRawOutputChars = defaultMaxRawOutputChars,
  }) : _supportDirProvider =
           supportDirProvider ?? getApplicationSupportDirectory,
       _userIdProvider = userIdProvider;

  final Future<Directory> Function() _supportDirProvider;
  final int Function()? _userIdProvider;

  /// Per-entry cap for [ScanHistoryEntry.rawOutput] (32 KiB of characters).
  final int maxRawOutputChars;

  static const int defaultMaxRawOutputChars = 32768;

  final List<String> _lastLoadWarnings = [];
  final Random _random = Random();

  /// Warnings collected by the most recent [list]/[get] call (skipped corrupt
  /// files, foreign-user files, ...).
  List<String> get lastLoadWarnings =>
      List<String>.unmodifiable(_lastLoadWarnings);

  int _effectiveUserId(int? userId) => userId ?? _userIdProvider?.call() ?? 0;

  Future<Directory> _userDir(int userId) async {
    final base = await _supportDirProvider();
    return Directory(p.join(base.path, 'scan_history', 'u$userId'));
  }

  bool _validId(String id) => RegExp(r'^[A-Za-z0-9_\-]+$').hasMatch(id);

  String _newId(DateTime now) {
    final suffix = _random
        .nextInt(0xFFFFFF)
        .toRadixString(16)
        .padLeft(6, '0');
    return '${now.toUtc().microsecondsSinceEpoch}_$suffix';
  }

  String _capRawOutput(String raw) {
    if (raw.length <= maxRawOutputChars) return raw;
    return raw.substring(0, maxRawOutputChars);
  }

  Future<String?> _copyInto(
    Directory filesDir,
    String source,
    String baseName,
  ) async {
    try {
      final file = File(source);
      if (!await file.exists()) return null;
      if (!await filesDir.exists()) await filesDir.create(recursive: true);
      var ext = p.extension(source);
      if (ext.isEmpty || ext.length > 10) ext = '.img';
      final target = File(p.join(filesDir.path, '$baseName$ext'));
      await file.copy(target.path);
      return target.path;
    } catch (_) {
      return null;
    }
  }

  Future<List<String>> _copyAll(
    Directory filesDir,
    List<String> sources,
    String prefix, {
    required List<String> misses,
  }) async {
    final copied = <String>[];
    var index = 0;
    for (final source in sources) {
      final sourcePath = source.trim();
      if (sourcePath.isEmpty) continue;
      final target = await _copyInto(
        filesDir,
        sourcePath,
        '${prefix}_$index',
      );
      if (target == null) {
        misses.add(sourcePath);
      } else {
        copied.add(target);
      }
      index++;
    }
    return copied;
  }

  Future<void> _writeEntry(Directory userDir, ScanHistoryEntry entry) async {
    if (!await userDir.exists()) await userDir.create(recursive: true);
    final target = File(p.join(userDir.path, '${entry.id}.json'));
    final temp = File('${target.path}.tmp');
    await temp.writeAsString(jsonEncode(entry.toJson()), flush: true);
    try {
      if (await target.exists()) await target.delete();
      await temp.rename(target.path);
    } catch (_) {
      // Fall back to a direct flush if rename is not permitted.
      await target.writeAsString(jsonEncode(entry.toJson()), flush: true);
      try {
        if (await temp.exists()) await temp.delete();
      } catch (_) {}
    }
  }

  Future<ScanHistoryEntry?> _readEntry(
    File file, {
    required int userId,
  }) async {
    try {
      final raw = await file.readAsString();
      final decoded = jsonDecode(raw);
      if (decoded is! Map) {
        _lastLoadWarnings.add(
          'فایل تاریخچه «${p.basename(file.path)}» نامعتبر بود و نادیده گرفته شد.',
        );
        return null;
      }
      final entry = ScanHistoryEntry.fromJson(
        Map<String, dynamic>.from(decoded),
      );
      if (entry.id.isEmpty) {
        _lastLoadWarnings.add(
          'فایل تاریخچه «${p.basename(file.path)}» شناسه نداشت و نادیده گرفته شد.',
        );
        return null;
      }
      if (entry.userId != userId) {
        _lastLoadWarnings.add(
          'فایل تاریخچه «${p.basename(file.path)}» متعلق به کاربر دیگری بود و نادیده گرفته شد.',
        );
        return null;
      }
      return entry;
    } catch (_) {
      _lastLoadWarnings.add(
        'فایل تاریخچه «${p.basename(file.path)}» خراب بود و نادیده گرفته شد.',
      );
      return null;
    }
  }

  /// Lists the user's entries, newest first. Corrupt files are skipped.
  Future<List<ScanHistoryEntry>> list({int? userId}) async {
    final uid = _effectiveUserId(userId);
    _lastLoadWarnings.clear();
    final dir = await _userDir(uid);
    if (!await dir.exists()) return const [];
    final entries = <ScanHistoryEntry>[];
    await for (final entity in dir.list(followLinks: false)) {
      if (entity is! File) continue;
      final name = p.basename(entity.path);
      if (!name.endsWith('.json')) continue;
      final entry = await _readEntry(entity, userId: uid);
      if (entry != null) entries.add(entry);
    }
    entries.sort((a, b) {
      final byTime = b.createdAt.compareTo(a.createdAt);
      if (byTime != 0) return byTime;
      return b.id.compareTo(a.id);
    });
    return entries;
  }

  Future<int> count({int? userId}) async => (await list(userId: userId)).length;

  Future<ScanHistoryEntry?> get(String id, {int? userId}) async {
    final uid = _effectiveUserId(userId);
    _lastLoadWarnings.clear();
    if (!_validId(id)) return null;
    final dir = await _userDir(uid);
    final file = File(p.join(dir.path, '$id.json'));
    if (!await file.exists()) return null;
    return _readEntry(file, userId: uid);
  }

  /// Updates an existing entry's metadata; [ScanHistoryEntry.updatedAt] is set
  /// to now. Returns null when the entry does not exist for its user.
  Future<ScanHistoryEntry?> update(ScanHistoryEntry entry) async {
    if (!_validId(entry.id)) return null;
    final dir = await _userDir(entry.userId);
    final file = File(p.join(dir.path, '${entry.id}.json'));
    if (!await file.exists()) return null;
    final next = entry.copyWith(updatedAt: DateTime.now().toUtc());
    await _writeEntry(dir, next);
    return next;
  }

  /// Deletes one entry (JSON + copied images). Never called automatically.
  Future<bool> delete(String id, {int? userId}) async {
    final uid = _effectiveUserId(userId);
    if (!_validId(id)) return false;
    final dir = await _userDir(uid);
    final file = File(p.join(dir.path, '$id.json'));
    if (!await file.exists()) return false;
    final existing = await _readEntry(file, userId: uid);
    if (existing == null) {
      // A corrupt file in the user's own directory can still be deleted.
      if (_lastLoadWarnings.isNotEmpty &&
          _lastLoadWarnings.last.contains('متعلق به کاربر دیگری')) {
        return false;
      }
    }
    try {
      await file.delete();
    } catch (_) {
      return false;
    }
    final filesDir = Directory(p.join(dir.path, id));
    try {
      if (await filesDir.exists()) await filesDir.delete(recursive: true);
    } catch (_) {}
    return true;
  }

  /// Persists a successful/partial [ScanOutcome]. Copies original images (and
  /// the source PDF for PDF scans) plus prepared vision JPEGs into the
  /// history directory so the entry survives cache cleanup. [inputPaths]
  /// overrides the image sources used for display/rescan (defaults to
  /// `outcome.originalImagePaths`).
  Future<ScanHistoryEntry> createFromOutcome(
    ScanOutcome outcome, {
    int? userId,
    List<String> inputPaths = const [],
    String status = 'completed',
    String? error,
    String? errorCode,
  }) async {
    final uid = _effectiveUserId(userId);
    final now = DateTime.now().toUtc();
    final dir = await _userDir(uid);
    final id = _newId(now);
    final filesDir = Directory(p.join(dir.path, id));
    final misses = <String>[];
    final isPdf = outcome.source == 'pdf' || outcome.sourcePdfPath != null;

    final List<String> copiedOriginals;
    final List<String> copiedInputs;
    if (isPdf) {
      copiedOriginals = await _copyAll(
        filesDir,
        outcome.originalImagePaths,
        'original',
        misses: misses,
      );
      final pdfSource = outcome.sourcePdfPath ??
          (inputPaths.isNotEmpty ? inputPaths.first : null);
      if (pdfSource != null && pdfSource.trim().isNotEmpty) {
        final copiedPdf = await _copyInto(filesDir, pdfSource, 'source');
        if (copiedPdf == null) {
          misses.add(pdfSource);
          copiedInputs = const [];
        } else {
          copiedInputs = [copiedPdf];
        }
      } else {
        copiedInputs = const [];
      }
    } else {
      final sources = inputPaths.isNotEmpty
          ? inputPaths
          : outcome.originalImagePaths;
      copiedInputs = await _copyAll(
        filesDir,
        sources,
        'original',
        misses: misses,
      );
      copiedOriginals = copiedInputs;
    }
    final copiedProcessed = await _copyAll(
      filesDir,
      outcome.processedImagePaths,
      'processed',
      misses: misses,
    );

    final warnings = <String>[...outcome.warnings];
    if (misses.isNotEmpty) {
      warnings.add(
        'برخی تصاویر این اسکن در تاریخچه ذخیره نشدند (فایل مبدأ در دسترس نبود).',
      );
    }
    final truncated =
        outcome.rawOutputTruncated ||
        (outcome.rawOutput ?? '').length > maxRawOutputChars;
    final rawOutputCap = _capRawOutput(outcome.rawOutput ?? '');
    final failedPages = outcome.failedPages;
    final isPartial =
        outcome.partial ||
        failedPages.isNotEmpty ||
        (outcome.pageCount > 0 &&
            outcome.completedPages > 0 &&
            outcome.completedPages < outcome.pageCount);
    final effectiveStatus = status == 'completed' && isPartial
        ? 'partial'
        : status;
    final entry = ScanHistoryEntry(
      id: id,
      userId: uid,
      createdAt: now,
      updatedAt: now,
      source: outcome.source,
      status: effectiveStatus,
      requestedModel: outcome.requestedModel,
      usedModel: outcome.usedModel,
      provider: outcome.provider,
      usedAi: outcome.usedAi,
      aiEngine: outcome.aiEngine ?? '',
      ocrEngine: outcome.ocrEngine,
      fallbackUsed: outcome.fallbackUsed,
      durationMs: outcome.durationMs,
      pageCount: outcome.pageCount,
      completedPages: outcome.completedPages,
      failedPages: failedPages,
      itemCount: outcome.result.items.length,
      confidence: outcome.result.confidence,
      needsReview:
          outcome.result.needsReview ||
          outcome.result.reviewCount > 0 ||
          failedPages.isNotEmpty,
      rawText: outcome.rawText,
      rawOutput: rawOutputCap,
      rawOutputTruncated: truncated,
      warnings: warnings,
      error: error,
      errorCode: errorCode,
      aiUnavailableReason: outcome.aiUnavailableReason,
      originalImagePaths: copiedOriginals,
      processedImagePaths: copiedProcessed,
      inputPaths: copiedInputs,
      resultJson: outcome.result.toJson(),
      gateway: outcome.gateway ?? const {},
      verification: outcome.verification ?? const {},
      userEdits: const [],
      invoiceId: null,
    );
    await _writeEntry(dir, entry);
    return entry;
  }

  /// Persists a failed or cancelled scan (input copies, error/warnings,
  /// requested/used model, duration) so attempts are never lost from history
  /// and never overwrite a previous entry. Returns the new entry.
  Future<ScanHistoryEntry> recordFailure({
    int? userId,
    required String source,
    required String error,
    String? errorCode,
    String? selectedModel,
    String? requestedModel,
    String? usedModel,
    String? provider,
    bool fallbackUsed = false,
    List<String> inputPaths = const [],
    String? pdfPath,
    List<String> originalImagePaths = const [],
    List<String> processedImagePaths = const [],
    String? status = 'failed',
    int durationMs = 0,
    int pageCount = 0,
    List<String> warnings = const [],
    Map<String, dynamic>? gateway,
    Map<String, dynamic>? verification,
  }) async {
    final uid = _effectiveUserId(userId);
    final now = DateTime.now().toUtc();
    final dir = await _userDir(uid);
    final id = _newId(now);
    final filesDir = Directory(p.join(dir.path, id));
    final misses = <String>[];
    final isPdf = pdfPath != null && pdfPath.trim().isNotEmpty;

    List<String> copiedInputs;
    List<String> copiedOriginals;
    if (isPdf) {
      copiedOriginals = await _copyAll(
        filesDir,
        originalImagePaths.isNotEmpty ? originalImagePaths : inputPaths,
        'original',
        misses: misses,
      );
      final copiedPdf = await _copyInto(filesDir, pdfPath, 'source');
      if (copiedPdf == null) {
        misses.add(pdfPath);
        copiedInputs = const [];
      } else {
        copiedInputs = [copiedPdf];
      }
    } else {
      final sources = inputPaths.isNotEmpty ? inputPaths : originalImagePaths;
      copiedInputs = await _copyAll(
        filesDir,
        sources,
        'original',
        misses: misses,
      );
      copiedOriginals = copiedInputs;
    }
    final copiedProcessed = await _copyAll(
      filesDir,
      processedImagePaths,
      'processed',
      misses: misses,
    );

    final allWarnings = <String>[...warnings];
    if (misses.isNotEmpty) {
      allWarnings.add(
        'برخی تصاویر این اسکن در تاریخچه ذخیره نشدند (فایل مبدأ در دسترس نبود).',
      );
    }
    final normalizedStatus =
        status == 'cancelled' || status == 'cancelled_by_user'
        ? 'cancelled'
        : (status == 'partial' ? 'partial' : 'failed');
    final entry = ScanHistoryEntry(
      id: id,
      userId: uid,
      createdAt: now,
      updatedAt: now,
      source: source,
      status: normalizedStatus,
      requestedModel: requestedModel ?? selectedModel,
      usedModel: usedModel,
      provider: provider,
      usedAi: false,
      aiEngine: '',
      ocrEngine: '',
      fallbackUsed: fallbackUsed,
      durationMs: durationMs,
      pageCount: pageCount,
      completedPages: 0,
      failedPages: const [],
      itemCount: 0,
      confidence: 0,
      needsReview: true,
      rawText: '',
      rawOutput: '',
      rawOutputTruncated: false,
      warnings: allWarnings,
      error: error.trim().isEmpty ? 'پردازش سند ناموفق بود.' : error.trim(),
      errorCode: errorCode,
      aiUnavailableReason: null,
      originalImagePaths: copiedOriginals,
      processedImagePaths: copiedProcessed,
      inputPaths: copiedInputs,
      resultJson: const {},
      gateway: gateway ?? const {},
      verification: verification ?? const {},
      userEdits: const [],
      invoiceId: null,
    );
    await _writeEntry(dir, entry);
    return entry;
  }

  /// Appends a user-edited draft snapshot to the entry without touching prior
  /// snapshots or any other entry. Used by the editor save hook.
  Future<ScanHistoryEntry?> appendUserEdit(
    String id, {
    required Map<String, dynamic> draft,
    int? invoiceId,
    int? userId,
    String? note,
    DateTime? savedAt,
  }) async {
    final uid = _effectiveUserId(userId);
    final existing = await get(id, userId: uid);
    if (existing == null) return null;
    final snapshot = <String, dynamic>{
      'saved_at': (savedAt ?? DateTime.now()).toUtc().toIso8601String(),
      if (invoiceId != null) 'invoice_id': invoiceId,
      if (note != null && note.trim().isNotEmpty) 'note': note.trim(),
      'draft': _deepCopyMap(draft),
    };
    final next = existing.copyWith(
      userEdits: [...existing.userEdits, snapshot],
      invoiceId: invoiceId ?? existing.invoiceId,
    );
    return update(next);
  }
}
