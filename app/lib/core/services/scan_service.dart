import '../models/models.dart';
import 'ai_service.dart';
import 'invoice_parser.dart';
import 'model_manager.dart';
import 'ocr_service.dart';
import 'pdf_import_service.dart';

/// Thrown when the user cancels a scan between pages/requests. The in-flight
/// HTTP or raster call may still finish; its result is discarded and no partial
/// document is returned as a complete result.
class ScanCancelledException implements Exception {
  ScanCancelledException([this.message = 'پردازش سند لغو شد.']);
  final String message;
  String get code => 'scan_cancelled';
  @override
  String toString() => message;
}

/// Cooperative cancellation token shared between the processing UI and
/// [ScanService]. Cancellation is checked between pages/requests; pause/resume
/// of an in-flight HTTP request is not supported.
class ScanCancelToken {
  bool _cancelled = false;
  bool get isCancelled => _cancelled;
  void cancel() => _cancelled = true;

  void throwIfCancelled() {
    if (_cancelled) throw ScanCancelledException();
  }
}

/// Thrown when the remote vision gateway failed and no local fallback (local
/// AI, typed PDF text or Tesseract) was available, or when the document could
/// not be processed at all. Carries only safe, user-presentable details.
class ScanException implements Exception {
  ScanException(
    this.message, {
    this.code = 'scan_failed',
    this.details = '',
    this.attempts = const [],
  });
  final String message;
  final String code;
  final String details;
  final List<Map<String, dynamic>> attempts;
  @override
  String toString() => message;
}

class ScanOutcome {
  const ScanOutcome({
    required this.result,
    required this.rawText,
    required this.ocrEngine,
    required this.usedAi,
    required this.aiEngine,
    required this.aiAttempted,
    required this.aiUnavailableReason,
    required this.durationMs,
    required this.source,
    this.warnings = const [],
    this.requestedModel,
    this.usedModel,
    this.provider,
    this.fallbackUsed = false,
    this.gateway,
    this.verification,
    this.rawOutput,
    this.rawOutputTruncated = false,
    this.originalImagePaths = const [],
    this.processedImagePaths = const [],
    this.inputPaths = const [],
    this.sourcePdfPath,
    this.pageCount = 0,
    this.completedPages = 0,
    this.failedPages = const [],
    this.historyId,
  });

  final ExtractionResult result;
  final String rawText;
  final String ocrEngine;
  final bool usedAi;
  final String? aiEngine;
  final bool aiAttempted;
  final String? aiUnavailableReason;
  final int durationMs;
  final String source;
  final List<String> warnings;

  /// Model requested by the user (or the server-configured primary when the
  /// user did not pick one). See [usedModel] for the model that actually ran.
  final String? requestedModel;
  final String? usedModel;
  final String? provider;

  /// True when a fallback model was used by the gateway, or when the remote
  /// request failed and a local fallback (local AI / OCR / typed PDF text) ran.
  final bool fallbackUsed;

  /// Raw gateway metadata (`requested_model`, `used_model`, `fallback_used`,
  /// `attempts`, `verification`, and per-page details for multi-page runs).
  final Map<String, dynamic>? gateway;

  /// Verification metadata: `{status, model, latency_ms, mismatches}`.
  final Map<String, dynamic>? verification;

  /// Model assistant JSON text returned by the gateway (bounded/truncated by
  /// the server). Null when no model output exists (e.g. OCR-only).
  final String? rawOutput;
  final bool rawOutputTruncated;

  /// Untouched source images for review/history. For images these are the
  /// picked files; for PDFs these are the rendered page images.
  final List<String> originalImagePaths;

  /// Prepared vision JPEGs actually sent to the model (bounded/compressed).
  final List<String> processedImagePaths;

  /// Inputs needed to rescan: picked images, or `[pdfPath]` for a PDF.
  final List<String> inputPaths;
  final String? sourcePdfPath;

  /// Pages in scope (after applying the page limit) and how many completed.
  final int pageCount;
  final int completedPages;

  /// 1-based pages that failed (remote failure, render/prepare failure).
  final List<int> failedPages;

  /// Set after the scan is persisted to history.
  final String? historyId;

  int get pagesProcessed => completedPages;

  bool get partial =>
      failedPages.isNotEmpty ||
      (pageCount > 0 && completedPages > 0 && completedPages < pageCount);

  bool get needsManualReview =>
      result.needsAi ||
      result.needsReview ||
      result.reviewCount > 0 ||
      (!usedAi && result.items.isEmpty) ||
      failedPages.isNotEmpty;

  List<Map<String, dynamic>> get gatewayAttempts {
    final raw = gateway == null ? null : gateway!['attempts'];
    if (raw is! List) return const [];
    return raw
        .whereType<Map>()
        .map((entry) => Map<String, dynamic>.from(entry))
        .toList(growable: false);
  }

  String get verificationStatus {
    final direct = verification == null ? null : verification!['status'];
    return direct?.toString() ?? '';
  }

  ScanOutcome withHistoryId(String id) => copyWith(historyId: id);

  ScanOutcome copyWith({
    ExtractionResult? result,
    String? rawText,
    String? ocrEngine,
    bool? usedAi,
    String? aiEngine,
    bool? aiAttempted,
    String? aiUnavailableReason,
    int? durationMs,
    String? source,
    List<String>? warnings,
    String? requestedModel,
    String? usedModel,
    String? provider,
    bool? fallbackUsed,
    Map<String, dynamic>? gateway,
    Map<String, dynamic>? verification,
    String? rawOutput,
    bool? rawOutputTruncated,
    List<String>? originalImagePaths,
    List<String>? processedImagePaths,
    List<String>? inputPaths,
    String? sourcePdfPath,
    int? pageCount,
    int? completedPages,
    List<int>? failedPages,
    String? historyId,
  }) => ScanOutcome(
    result: result ?? this.result,
    rawText: rawText ?? this.rawText,
    ocrEngine: ocrEngine ?? this.ocrEngine,
    usedAi: usedAi ?? this.usedAi,
    aiEngine: aiEngine ?? this.aiEngine,
    aiAttempted: aiAttempted ?? this.aiAttempted,
    aiUnavailableReason: aiUnavailableReason ?? this.aiUnavailableReason,
    durationMs: durationMs ?? this.durationMs,
    source: source ?? this.source,
    warnings: warnings ?? this.warnings,
    requestedModel: requestedModel ?? this.requestedModel,
    usedModel: usedModel ?? this.usedModel,
    provider: provider ?? this.provider,
    fallbackUsed: fallbackUsed ?? this.fallbackUsed,
    gateway: gateway ?? this.gateway,
    verification: verification ?? this.verification,
    rawOutput: rawOutput ?? this.rawOutput,
    rawOutputTruncated: rawOutputTruncated ?? this.rawOutputTruncated,
    originalImagePaths: originalImagePaths ?? this.originalImagePaths,
    processedImagePaths: processedImagePaths ?? this.processedImagePaths,
    inputPaths: inputPaths ?? this.inputPaths,
    sourcePdfPath: sourcePdfPath ?? this.sourcePdfPath,
    pageCount: pageCount ?? this.pageCount,
    completedPages: completedPages ?? this.completedPages,
    failedPages: failedPages ?? this.failedPages,
    historyId: historyId ?? this.historyId,
  );
}

class ScanProgress {
  const ScanProgress(
    this.message,
    this.step, {
    this.totalSteps = 5,
    this.page,
    this.totalPages,
  });
  final String message;
  final int step;
  final int totalSteps;

  /// 1-based page currently being processed, when the stage is page-specific.
  final int? page;
  final int? totalPages;

  double get fraction =>
      totalSteps <= 0 ? 0 : (step / totalSteps).clamp(0.0, 1.0);
}

typedef ScanProgressCallback = void Function(ScanProgress progress);

class _PageInput {
  const _PageInput({
    required this.originalPath,
    required this.aiPath,
    required this.text,
    required this.pageNumber,
  });
  final String originalPath;
  final String aiPath;

  /// Optional OCR/typed text hint for this page (empty for camera images).
  final String text;
  final int pageNumber;
}

class _AiPart {
  _AiPart({
    required this.payload,
    required this.page,
    required this.usedModel,
    required this.requestedModel,
    required this.provider,
    required this.latencyMs,
    required this.gateway,
    required this.verification,
    required this.rawOutput,
    required this.rawOutputTruncated,
  });

  final Map<String, dynamic> payload;
  final int page;
  final String usedModel;
  final String requestedModel;
  final String provider;
  final int? latencyMs;
  final Map<String, dynamic>? gateway;
  final Map<String, dynamic>? verification;
  final String rawOutput;
  final bool rawOutputTruncated;

  List<Map<String, dynamic>> get attempts {
    final raw = gateway == null ? null : gateway!['attempts'];
    if (raw is! List) return const [];
    return raw
        .whereType<Map>()
        .map((entry) => Map<String, dynamic>.from(entry))
        .toList(growable: false);
  }
}

class _AggregateMeta {
  _AggregateMeta({
    required this.requestedModel,
    required this.usedModel,
    required this.provider,
    required this.fallbackUsed,
    required this.gateway,
    required this.verification,
    required this.rawOutput,
    required this.rawOutputTruncated,
  });
  final String? requestedModel;
  final String? usedModel;
  final String? provider;
  final bool fallbackUsed;
  final Map<String, dynamic>? gateway;
  final Map<String, dynamic>? verification;
  final String rawOutput;
  final bool rawOutputTruncated;
}

class _RemoteAggregate {
  _RemoteAggregate({
    required this.parts,
    required this.failedPages,
    required this.errors,
    required this.totalPages,
  });
  final List<_AiPart> parts;
  final List<int> failedPages;
  final List<AiException> errors;
  final int totalPages;
}

class _LocalAiOutcome {
  _LocalAiOutcome({
    required this.result,
    required this.usedModel,
    required this.skippedPages,
  });
  final ExtractionResult result;
  final String usedModel;
  final List<int> skippedPages;
}

/// End-to-end extraction orchestrator.
///
/// V4 primary path: when remote AI is enabled, the selected server-allowlisted
/// model reads the prepared images (camera/gallery or rasterized PDF pages)
/// directly. Tesseract is **not** invoked, no local OCR model is required and
/// an empty PDF text layer is not an error. Only after a remote failure does
/// the service fall back to the on-device AI model and/or local OCR / typed PDF
/// text, always returning an explicit warning. Local-only mode preserves the
/// previous OCR-then-local-AI behaviour.
class ScanService {
  ScanService({
    required OcrService ocr,
    required PdfImportService pdf,
    required RemoteAiService remoteAi,
    required LocalAiService localAi,
    required ModelManager models,
    InvoiceTextParser? parser,
    int maxAiPages = defaultMaxAiPages,
  }) : _ocr = ocr,
       _pdf = pdf,
       _remoteAi = remoteAi,
       _localAi = localAi,
       _models = models,
       _parserOverride = parser,
       _maxAiPages = maxAiPages < 1 ? defaultMaxAiPages : maxAiPages;

  final OcrService _ocr;
  final PdfImportService _pdf;
  final RemoteAiService _remoteAi;
  final LocalAiService _localAi;
  final ModelManager _models;
  final InvoiceTextParser? _parserOverride;
  final int _maxAiPages;

  /// Local AI fallback is capped per run to stay usable on mobile devices.
  static const int maxAiImages = 3;

  /// V4 remote vision page limit (previously 3 AI pages).
  static const int defaultMaxAiPages = 15;

  int get maxAiPages => _maxAiPages;

  InvoiceTextParser _parser(
    List<Brand> brands,
    Map<String, Catalog> catalogs,
  ) => _parserOverride ?? InvoiceTextParser(brands: brands, catalogs: catalogs);

  // -------------------------------------------------------------------------
  // Images
  // -------------------------------------------------------------------------

  Future<ScanOutcome> processImages({
    required List<String> imagePaths,
    required List<Brand> brands,
    required Map<String, Catalog> catalogs,
    required String selectedBrandId,
    String source = 'camera',
    bool remoteAiEnabled = false,
    String? model,
    bool? verify,
    ScanCancelToken? cancelToken,
    ScanProgressCallback? onProgress,
  }) async {
    if (imagePaths.isEmpty) {
      throw OcrException('تصویری برای پردازش انتخاب نشده است.');
    }
    cancelToken?.throwIfCancelled();
    if (!remoteAiEnabled && !_ocr.isReady) {
      throw OcrException(
        'مدل OCR فارسی هنوز روی گوشی نصب نشده است. از بخش «مدل‌ها» آن را دانلود کنید.',
        code: 'ocr_model_missing',
      );
    }
    if (remoteAiEnabled) {
      return _processImagesRemote(
        imagePaths: imagePaths,
        brands: brands,
        catalogs: catalogs,
        selectedBrandId: selectedBrandId,
        source: source,
        model: model,
        verify: verify,
        cancelToken: cancelToken,
        onProgress: onProgress,
      );
    }
    return _processImagesLocal(
      imagePaths: imagePaths,
      brands: brands,
      catalogs: catalogs,
      selectedBrandId: selectedBrandId,
      source: source,
      cancelToken: cancelToken,
      onProgress: onProgress,
    );
  }

  Future<ScanOutcome> _processImagesRemote({
    required List<String> imagePaths,
    required List<Brand> brands,
    required Map<String, Catalog> catalogs,
    required String selectedBrandId,
    required String source,
    String? model,
    bool? verify,
    ScanCancelToken? cancelToken,
    ScanProgressCallback? onProgress,
  }) async {
    final watch = Stopwatch()..start();
    final warnings = <String>[];
    final n = imagePaths.length;
    final totalSteps = n + 3;
    onProgress?.call(
      ScanProgress(
        'آماده‌سازی تصاویر برای تحلیل آنلاین',
        1,
        totalSteps: totalSteps,
        page: 0,
        totalPages: n,
      ),
    );
    final pages = <_PageInput>[];
    final processedImages = <String>[];
    final prepareFailed = <int>{};
    for (var i = 0; i < n; i++) {
      cancelToken?.throwIfCancelled();
      try {
        final prepared = await _ocr.prepareForAi(imagePaths[i]);
        pages.add(
          _PageInput(
            originalPath: imagePaths[i],
            aiPath: prepared.aiPath,
            text: '',
            pageNumber: i + 1,
          ),
        );
        processedImages.add(prepared.aiPath);
      } catch (_) {
        prepareFailed.add(i + 1);
        warnings.add(
          'تصویر ${fa(i + 1)} برای ارسال به سرویس آنلاین آماده نشد؛ لطفاً تصویر واضح‌تری انتخاب کنید.',
        );
        if (n == 1) {
          throw OcrException(
            'خواندن تصویر ممکن نشد. لطفاً تصویر JPG یا PNG واضح‌تری انتخاب کنید.',
            code: 'decode_failed',
          );
        }
      }
    }
    if (pages.isEmpty) {
      throw OcrException(
        'هیچ تصویری قابل خواندن نبود. لطفاً تصاویر واضح‌تری انتخاب کنید.',
        code: 'decode_failed',
      );
    }
    final aggregate = await _runRemotePages(
      pages: pages,
      warnings: warnings,
      pageLabel: 'تصویر',
      totalSteps: totalSteps,
      totalPages: n,
      model: model,
      verify: verify,
      cancelToken: cancelToken,
      onProgress: onProgress,
    );
    final outcome = _buildRemoteOutcome(
      aggregate: aggregate,
      source: source,
      ocrEngine: 'remote-vision',
      rawText: '',
      originalImagePaths: imagePaths,
      inputPaths: imagePaths,
      sourcePdfPath: null,
      processedImagePaths: processedImages,
      pageCount: n,
      warnings: warnings,
      watch: watch,
      model: model,
      brands: brands,
      catalogs: catalogs,
      selectedBrandId: selectedBrandId,
      totalSteps: totalSteps,
      onProgress: onProgress,
      extraFailedPages: prepareFailed.toList(),
    );
    if (outcome != null) return outcome;
    return _fallbackImages(
      aggregate: aggregate,
      pages: pages,
      warnings: warnings,
      imagePaths: imagePaths,
      processedImages: processedImages,
      totalImages: n,
      prepareFailed: prepareFailed.toList(),
      source: source,
      model: model,
      brands: brands,
      catalogs: catalogs,
      selectedBrandId: selectedBrandId,
      watch: watch,
      cancelToken: cancelToken,
      onProgress: onProgress,
    );
  }

  Future<ScanOutcome> _processImagesLocal({
    required List<String> imagePaths,
    required List<Brand> brands,
    required Map<String, Catalog> catalogs,
    required String selectedBrandId,
    required String source,
    ScanCancelToken? cancelToken,
    ScanProgressCallback? onProgress,
  }) async {
    final watch = Stopwatch()..start();
    final texts = <String>[];
    final aiImages = <String>[];
    final warnings = <String>[];
    final failedPages = <int>[];
    var ocrDuration = 0;
    var totalLetters = 0;
    var totalPrices = 0;
    var totalKeywords = 0;
    var totalLines = 0;
    var qualitySum = 0.0;
    var processed = 0;
    final n = imagePaths.length;

    for (var i = 0; i < n; i++) {
      cancelToken?.throwIfCancelled();
      onProgress?.call(
        ScanProgress(
          n > 1
              ? 'خواندن متن تصویر ${fa(i + 1)} از ${fa(n)}'
              : 'خواندن متن تصویر با موتور OCR داخلی',
          1,
          page: i + 1,
          totalPages: n,
        ),
      );
      try {
        final reading = await _ocr.recognizeImage(
          imagePaths[i],
          tag: 'img_${i + 1}',
        );
        cancelToken?.throwIfCancelled();
        texts.add(reading.text);
        aiImages.add(reading.aiImagePath);
        warnings.addAll(reading.warnings);
        ocrDuration += reading.durationMs;
        totalLetters += reading.quality.letters;
        totalPrices += reading.quality.priceTokens;
        totalKeywords += reading.quality.keywordHits;
        totalLines += reading.quality.lines;
        qualitySum += reading.quality.score;
        processed++;
      } on OcrException catch (error) {
        if (error.code == 'ocr_model_missing') rethrow;
        warnings.add('تصویر ${fa(i + 1)}: ${error.message}');
        failedPages.add(i + 1);
        if (n == 1) rethrow;
      } catch (_) {
        warnings.add(
          'خواندن تصویر ${fa(i + 1)} ممکن نشد؛ از تصاویر دیگر استفاده می‌شود.',
        );
        failedPages.add(i + 1);
        if (n == 1) {
          throw OcrException(
            'خواندن تصویر ممکن نشد. لطفاً تصویر واضح‌تری انتخاب کنید.',
          );
        }
      }
    }
    if (processed == 0) {
      throw OcrException(
        'هیچ تصویری قابل خواندن نبود. لطفاً تصاویر واضح‌تری انتخاب کنید.',
      );
    }
    final combinedQuality = OcrQuality(
      score: qualitySum / processed,
      letters: totalLetters,
      priceTokens: totalPrices,
      keywordHits: totalKeywords,
      lines: totalLines,
    );
    final rawText = texts.join('\n\n--- بخش بعدی ---\n\n');
    return _finish(
      rawText: rawText,
      source: source,
      ocrEngine: 'tesseract',
      quality: combinedQuality,
      aiImages: aiImages,
      brands: brands,
      catalogs: catalogs,
      selectedBrandId: selectedBrandId,
      warnings: warnings,
      ocrDurationMs: ocrDuration,
      totalDuration: watch,
      onProgress: onProgress,
      originalImagePaths: imagePaths,
      inputPaths: imagePaths,
      pageCount: n,
      completedPages: processed,
      failedPages: failedPages,
      cancelToken: cancelToken,
    );
  }

  // -------------------------------------------------------------------------
  // PDF
  // -------------------------------------------------------------------------

  Future<ScanOutcome> processPdf({
    required String pdfPath,
    required List<Brand> brands,
    required Map<String, Catalog> catalogs,
    required String selectedBrandId,
    bool remoteAiEnabled = false,
    String? model,
    bool? verify,
    int? maxAiPages,
    ScanCancelToken? cancelToken,
    ScanProgressCallback? onProgress,
  }) async {
    cancelToken?.throwIfCancelled();
    if (remoteAiEnabled) {
      return _processPdfRemote(
        pdfPath: pdfPath,
        brands: brands,
        catalogs: catalogs,
        selectedBrandId: selectedBrandId,
        model: model,
        verify: verify,
        pageLimit: maxAiPages ?? _maxAiPages,
        cancelToken: cancelToken,
        onProgress: onProgress,
      );
    }
    return _processPdfLocal(
      pdfPath: pdfPath,
      brands: brands,
      catalogs: catalogs,
      selectedBrandId: selectedBrandId,
      cancelToken: cancelToken,
      onProgress: onProgress,
    );
  }

  Future<ScanOutcome> _processPdfRemote({
    required String pdfPath,
    required List<Brand> brands,
    required Map<String, Catalog> catalogs,
    required String selectedBrandId,
    String? model,
    bool? verify,
    required int pageLimit,
    ScanCancelToken? cancelToken,
    ScanProgressCallback? onProgress,
  }) async {
    final watch = Stopwatch()..start();
    final warnings = <String>[];
    onProgress?.call(
      const ScanProgress(
        'خواندن PDF و رندر صفحات برای تحلیل آنلاین',
        1,
        totalSteps: 5,
      ),
    );
    PdfVisionResult vision;
    try {
      vision = await _pdf.extractForVision(
        pdfPath,
        maxPages: pageLimit,
        isCancelled: () => cancelToken?.isCancelled ?? false,
      );
    } on PdfImportException catch (error) {
      if (error.code == 'cancelled' || cancelToken?.isCancelled == true) {
        throw ScanCancelledException();
      }
      rethrow;
    }
    cancelToken?.throwIfCancelled();
    warnings.addAll(vision.warnings);
    final rendered = vision.renderedPages;
    final renderFailedPages = vision.pages
        .where((page) => !page.hasImage)
        .map((page) => page.pageNumber)
        .toList();
    final rawText = vision.textLayer;

    // Every page failed to render. A typed text layer can still be processed
    // deterministically; a scanned PDF with nothing to render is an error.
    if (rendered.isEmpty) {
      if (rawText.replaceAll(RegExp(r'\s+'), '').length >= 5) {
        warnings.add(
          'رندر صفحات این PDF ممکن نشد؛ متن تایپ‌شده آن به‌صورت محلی پردازش شد.',
        );
        return _processPdfTypedOnly(
          typedText: rawText,
          sourcePdfPath: pdfPath,
          pageCount: vision.processedPages,
          warnings: warnings,
          brands: brands,
          catalogs: catalogs,
          selectedBrandId: selectedBrandId,
          model: model,
          watch: watch,
          onProgress: onProgress,
          totalSteps: 5,
        );
      }
      throw PdfImportException(
        'رندر صفحات این PDF ممکن نشد؛ ممکن است فایل خراب باشد. لطفاً آن را با یک برنامه PDF دیگر ذخیره کرده و دوباره تلاش کنید.',
        code: 'pdf_render_failed',
      );
    }

    final totalSteps = rendered.length + 3;
    final pages = <_PageInput>[];
    final processedImages = <String>[];
    final prepareFailed = <int>[];
    for (final page in rendered) {
      cancelToken?.throwIfCancelled();
      try {
        final prepared = await _ocr.prepareForAi(page.imagePath);
        pages.add(
          _PageInput(
            originalPath: page.imagePath,
            aiPath: prepared.aiPath,
            text: page.text,
            pageNumber: page.pageNumber,
          ),
        );
        processedImages.add(prepared.aiPath);
      } catch (_) {
        prepareFailed.add(page.pageNumber);
        warnings.add(
          'صفحه ${fa(page.pageNumber)} برای ارسال به سرویس آنلاین آماده نشد؛ این صفحه نادیده گرفته شد.',
        );
      }
    }
    if (pages.isEmpty) {
      throw PdfImportException(
        'آماده‌سازی صفحات این PDF برای تحلیل ممکن نشد. لطفاً فایل دیگری انتخاب کنید.',
        code: 'pdf_render_failed',
      );
    }
    final aggregate = await _runRemotePages(
      pages: pages,
      warnings: warnings,
      pageLabel: 'صفحه',
      totalSteps: totalSteps,
      totalPages: vision.processedPages,
      model: model,
      verify: verify,
      cancelToken: cancelToken,
      onProgress: onProgress,
    );
    final originalImagePaths = rendered
        .map((page) => page.imagePath)
        .toList(growable: false);
    final extraFailed = <int>{...renderFailedPages, ...prepareFailed}.toList()
      ..sort();
    final outcome = _buildRemoteOutcome(
      aggregate: aggregate,
      source: 'pdf',
      ocrEngine: 'remote-vision',
      rawText: rawText,
      originalImagePaths: originalImagePaths,
      inputPaths: [pdfPath],
      sourcePdfPath: pdfPath,
      processedImagePaths: processedImages,
      pageCount: vision.processedPages,
      warnings: warnings,
      watch: watch,
      model: model,
      brands: brands,
      catalogs: catalogs,
      selectedBrandId: selectedBrandId,
      totalSteps: totalSteps,
      onProgress: onProgress,
      extraFailedPages: extraFailed,
    );
    if (outcome != null) return outcome;
    return _fallbackPdf(
      aggregate: aggregate,
      pages: pages,
      pdfPath: pdfPath,
      typedText: rawText,
      renderedImagePaths: originalImagePaths,
      processedImages: processedImages,
      pageCount: vision.processedPages,
      extraFailedPages: extraFailed,
      warnings: warnings,
      model: model,
      brands: brands,
      catalogs: catalogs,
      selectedBrandId: selectedBrandId,
      watch: watch,
      cancelToken: cancelToken,
      onProgress: onProgress,
    );
  }

  Future<ScanOutcome> _processPdfLocal({
    required String pdfPath,
    required List<Brand> brands,
    required Map<String, Catalog> catalogs,
    required String selectedBrandId,
    ScanCancelToken? cancelToken,
    ScanProgressCallback? onProgress,
  }) async {
    final watch = Stopwatch()..start();
    cancelToken?.throwIfCancelled();
    onProgress?.call(const ScanProgress('استخراج متن از فایل PDF', 1));
    final pdfResult = await _pdf.extract(pdfPath);
    cancelToken?.throwIfCancelled();
    final warnings = [...pdfResult.warnings];
    final rawText = pdfResult.text.trim();
    if (rawText.replaceAll(RegExp(r'\s+'), '').length < 5) {
      throw PdfImportException(
        'متنی از PDF استخراج نشد. اگر فایل اسکن‌شده است، مدل OCR را نصب و دوباره تلاش کنید.',
      );
    }
    onProgress?.call(const ScanProgress('تحلیل متن و تطبیق با کاتالوگ', 2));
    final quality = OcrQuality.evaluate(rawText);
    final aiImages = <String>[];
    if (pdfResult.images.isNotEmpty) {
      onProgress?.call(
        const ScanProgress('آماده‌سازی صفحات برای تحلیل هوشمند', 3),
      );
      for (final rendered in pdfResult.images.take(maxAiImages)) {
        try {
          final prepared = await _ocr.prepareForAi(rendered);
          aiImages.add(prepared.aiPath);
        } catch (_) {
          // The text/OCR path remains available even if preprocessing fails.
        }
      }
      if (pdfResult.images.length > maxAiImages) {
        warnings.add(
          'برای تحلیل هوش مصنوعی محلی فقط ${fa(maxAiImages)} صفحه اول بررسی می‌شود.',
        );
      }
    }
    return _finish(
      rawText: rawText,
      source: 'pdf',
      ocrEngine: pdfResult.usedOcr ? 'pdf-ocr' : 'pdf-text',
      quality: quality,
      aiImages: aiImages,
      brands: brands,
      catalogs: catalogs,
      selectedBrandId: selectedBrandId,
      warnings: warnings,
      ocrDurationMs: pdfResult.durationMs,
      totalDuration: watch,
      onProgress: onProgress,
      originalImagePaths: pdfResult.images,
      inputPaths: [pdfPath],
      sourcePdfPath: pdfPath,
      pageCount: pdfResult.processedPages,
      completedPages: pdfResult.processedPages,
      cancelToken: cancelToken,
    );
  }

  /// Deterministic typed-PDF fallback used when pages could not be rendered
  /// for vision. Never calls OCR or AI.
  Future<ScanOutcome> _processPdfTypedOnly({
    required String typedText,
    required String sourcePdfPath,
    required int pageCount,
    required List<String> warnings,
    required List<Brand> brands,
    required Map<String, Catalog> catalogs,
    required String selectedBrandId,
    String? model,
    required Stopwatch watch,
    required int totalSteps,
    ScanProgressCallback? onProgress,
  }) async {
    final parser = _parser(brands, catalogs);
    onProgress?.call(
      ScanProgress(
        'تطبیق متن تایپ‌شده با بانک محصولات',
        totalSteps > 1 ? totalSteps - 1 : 1,
        totalSteps: totalSteps,
      ),
    );
    final quality = OcrQuality.evaluate(typedText);
    final parsed = parser.parse(
      typedText,
      preferredBrandId: selectedBrandId,
      engine: 'pdf-text',
      ocrQuality: quality.score,
    );
    final resultWarnings = <String>[...warnings, ...parsed.warnings]
        .toSet()
        .toList(growable: false);
    final result = parsed.copyWith(
      warnings: resultWarnings,
      needsReview: true,
    );
    onProgress?.call(
      ScanProgress(
        'آماده‌سازی نتیجه برای بازبینی',
        totalSteps,
        totalSteps: totalSteps,
      ),
    );
    return ScanOutcome(
      result: result,
      rawText: typedText,
      ocrEngine: 'pdf-text',
      usedAi: false,
      aiEngine: null,
      aiAttempted: false,
      aiUnavailableReason: 'رندر صفحات PDF برای تحلیل تصویری ممکن نشد؛ متن تایپ‌شده پردازش شد.',
      durationMs: watch.elapsedMilliseconds,
      source: 'pdf',
      warnings: resultWarnings,
      requestedModel: model,
      usedModel: null,
      provider: null,
      fallbackUsed: false,
      gateway: null,
      verification: result.verification,
      rawOutput: null,
      rawOutputTruncated: false,
      originalImagePaths: const [],
      processedImagePaths: const [],
      inputPaths: [sourcePdfPath],
      sourcePdfPath: sourcePdfPath,
      pageCount: pageCount,
      completedPages: pageCount,
      failedPages: const [],
    );
  }

  // -------------------------------------------------------------------------
  // Local-only finish (OCR text → deterministic parser → optional local AI)
  // -------------------------------------------------------------------------

  Future<ScanOutcome> _finish({
    required String rawText,
    required String source,
    required String ocrEngine,
    required OcrQuality quality,
    required List<String> aiImages,
    required List<Brand> brands,
    required Map<String, Catalog> catalogs,
    required String selectedBrandId,
    required List<String> warnings,
    required int ocrDurationMs,
    required Stopwatch totalDuration,
    ScanProgressCallback? onProgress,
    List<String> originalImagePaths = const [],
    List<String> inputPaths = const [],
    String? sourcePdfPath,
    int pageCount = 0,
    int completedPages = 0,
    List<int> failedPages = const [],
    ScanCancelToken? cancelToken,
  }) async {
    final parser = _parser(brands, catalogs);
    onProgress?.call(const ScanProgress('تطبیق اقلام با بانک محصولات', 2));
    var result = parser.parse(
      rawText,
      preferredBrandId: selectedBrandId,
      engine: ocrEngine,
      ocrQuality: quality.score,
    );
    var aiAttempted = false;
    var usedAi = false;
    String? aiEngine;
    String? aiUnavailableReason;
    String? usedModel;
    var effectiveFailedPages = [...failedPages];

    if (result.needsAi) {
      aiAttempted = true;
      final localAllowed =
          _localAi.isAvailable && _models.autoFallbackEnabled && aiImages.isNotEmpty;
      if (localAllowed) {
        cancelToken?.throwIfCancelled();
        onProgress?.call(
          const ScanProgress(
            'تحلیل هوشمند سند با مدل محلی (ممکن است چند دقیقه طول بکشد)',
            4,
          ),
        );
        final pages = <_PageInput>[
          for (var i = 0; i < aiImages.length; i++)
            _PageInput(
              originalPath: aiImages[i],
              aiPath: aiImages[i],
              text: rawText,
              pageNumber: i + 1,
            ),
        ];
        final local = await _tryLocalAi(
          pages: pages,
          parser: parser,
          rawText: rawText,
          selectedBrandId: selectedBrandId,
          warnings: warnings,
          cancelToken: cancelToken,
        );
        if (local != null) {
          result = local.result;
          usedAi = true;
          aiEngine = LocalAiService.engineName;
          usedModel = local.usedModel;
          if (local.skippedPages.isNotEmpty) {
            effectiveFailedPages = [
              ...effectiveFailedPages,
              ...local.skippedPages,
            ]..sort();
          }
        } else {
          warnings.add(
            'تحلیل مدل محلی نتیجه قابل‌اتکایی نداد؛ اطلاعات OCR برای بازبینی نمایش داده می‌شود.',
          );
        }
      } else {
        if (!_localAi.isAvailable) {
          aiUnavailableReason =
              'مدل هوش مصنوعی محلی روی گوشی نصب نیست؛ از بخش «مدل‌ها» دانلود کنید.';
        } else if (!_models.autoFallbackEnabled) {
          aiUnavailableReason = 'تحلیل خودکار هوش مصنوعی در تنظیمات خاموش است.';
        } else {
          aiUnavailableReason =
              'تصویری برای تحلیل هوشمند محلی در دسترس نبود.';
        }
        warnings.add(
          'OCR نتوانست سند را با اطمینان کامل بخواند. برای تحلیل هوشمند، مدل محلی را دانلود کنید یا هوش مصنوعی آنلاین را در پنل سایت فعال کنید.',
        );
      }
    }

    totalDuration.stop();
    onProgress?.call(const ScanProgress('آماده‌سازی نتیجه برای بازبینی', 5));
    final resultWarnings = <String>[...warnings, ...result.warnings]
        .toSet()
        .toList(growable: false);
    final finalResult = result.copyWith(
      warnings: resultWarnings,
      needsReview:
          result.needsReview ||
          resultWarnings.isNotEmpty ||
          effectiveFailedPages.isNotEmpty,
    );
    return ScanOutcome(
      result: finalResult,
      rawText: rawText,
      ocrEngine: ocrEngine,
      usedAi: usedAi,
      aiEngine: aiEngine,
      aiAttempted: aiAttempted,
      aiUnavailableReason: aiUnavailableReason,
      durationMs: totalDuration.elapsedMilliseconds,
      source: source,
      warnings: resultWarnings,
      requestedModel: null,
      usedModel: usedModel,
      provider: usedAi ? 'local' : null,
      fallbackUsed: false,
      gateway: null,
      verification: finalResult.verification,
      rawOutput: null,
      rawOutputTruncated: false,
      originalImagePaths: originalImagePaths,
      processedImagePaths: aiImages,
      inputPaths: inputPaths,
      sourcePdfPath: sourcePdfPath,
      pageCount: pageCount,
      completedPages: completedPages,
      failedPages: effectiveFailedPages,
    );
  }

  // -------------------------------------------------------------------------
  // Remote page loop + aggregation
  // -------------------------------------------------------------------------

  Future<_RemoteAggregate> _runRemotePages({
    required List<_PageInput> pages,
    required List<String> warnings,
    required String pageLabel,
    required int totalSteps,
    required int totalPages,
    String? model,
    bool? verify,
    ScanCancelToken? cancelToken,
    ScanProgressCallback? onProgress,
  }) async {
    final parts = <_AiPart>[];
    final failedPages = <int>[];
    final errors = <AiException>[];
    const fatalCodes = {
      'auth_required',
      'ai_model_not_allowed',
      'remote_ai_rate_limited',
      'ai_not_configured',
    };
    for (var i = 0; i < pages.length; i++) {
      cancelToken?.throwIfCancelled();
      final page = pages[i];
      onProgress?.call(
        ScanProgress(
          'تحلیل $pageLabel ${fa(i + 1)} از ${fa(pages.length)} با هوش مصنوعی آنلاین',
          i + 2,
          totalSteps: totalSteps,
          page: page.pageNumber,
          totalPages: totalPages,
        ),
      );
      try {
        final payload = await _remoteAi.extract(
          imagePath: page.aiPath.trim().isEmpty ? null : page.aiPath,
          ocrText: page.text,
          page: page.pageNumber,
          totalPages: totalPages,
          model: model,
          verify: verify,
        );
        // The current HTTP request may finish after cancel; its result is
        // discarded so partial pages are never presented as complete.
        cancelToken?.throwIfCancelled();
        parts.add(_partOf(payload, page.pageNumber));
      } on AiException catch (error) {
        cancelToken?.throwIfCancelled();
        failedPages.add(page.pageNumber);
        errors.add(error);
        warnings.add('$pageLabel ${fa(page.pageNumber)}: ${error.message}');
        if (fatalCodes.contains(error.code)) {
          // No point hammering the gateway for the remaining pages.
          for (var j = i + 1; j < pages.length; j++) {
            failedPages.add(pages[j].pageNumber);
          }
          break;
        }
      } catch (_) {
        cancelToken?.throwIfCancelled();
        final error = AiException(
          'تحلیل آنلاین $pageLabel ${fa(page.pageNumber)} انجام نشد.',
          code: 'remote_ai_error',
          unavailable: true,
        );
        failedPages.add(page.pageNumber);
        errors.add(error);
        warnings.add('$pageLabel ${fa(page.pageNumber)}: ${error.message}');
      }
    }
    return _RemoteAggregate(
      parts: parts,
      failedPages: failedPages,
      errors: errors,
      totalPages: totalPages,
    );
  }

  _AiPart _partOf(Map<String, dynamic> payload, int page) {
    final rawGateway = payload['_gateway'];
    final gateway = rawGateway is Map
        ? Map<String, dynamic>.from(rawGateway)
        : null;
    final used = payload['_model']?.toString().trim() ?? '';
    final gatewayUsed = gateway == null ? null : gateway['used_model'];
    final requested = payload['_requested_model']?.toString().trim() ?? '';
    final gatewayRequested = gateway == null
        ? null
        : gateway['requested_model'];
    final verification = payload['_verification'] is Map
        ? Map<String, dynamic>.from(payload['_verification'] as Map)
        : (payload['verification'] is Map
              ? Map<String, dynamic>.from(payload['verification'] as Map)
              : (gateway != null && gateway['verification'] is Map
                    ? Map<String, dynamic>.from(
                        gateway['verification'] as Map,
                      )
                    : null));
    return _AiPart(
      payload: payload,
      page: page,
      usedModel: used.isNotEmpty
          ? used
          : (gatewayUsed == null ? '' : gatewayUsed.toString().trim()),
      requestedModel: requested.isNotEmpty
          ? requested
          : (gatewayRequested == null
                ? ''
                : gatewayRequested.toString().trim()),
      provider: payload['_provider']?.toString().trim() ?? '',
      latencyMs: payload['_latency_ms'] is num
          ? (payload['_latency_ms'] as num).round()
          : null,
      gateway: gateway,
      verification: verification,
      rawOutput: payload['_raw_output']?.toString() ?? '',
      rawOutputTruncated: payload['_raw_output_truncated'] == true,
    );
  }

  static String _firstNonEmpty(List<_AiPart> parts, String key) {
    for (final part in parts) {
      final value = part.payload[key];
      if (value != null && value.toString().trim().isNotEmpty) {
        return value.toString();
      }
    }
    return '';
  }

  static Map<String, dynamic>? _mergeVerification(
    List<Map<String, dynamic>> entries,
  ) {
    if (entries.isEmpty) return null;
    if (entries.length == 1) return Map<String, dynamic>.from(entries.first);
    const priority = <String, int>{
      'disagreed': 5,
      'unavailable': 4,
      'agreed_empty': 3,
      'agreed': 2,
      'skipped_same_model': 1,
      'not_needed': 0,
      'disabled': 0,
    };
    var status = '';
    var best = -1;
    final mismatches = <Map<String, dynamic>>[];
    final models = <String>[];
    var latency = 0;
    for (final entry in entries) {
      final entryStatus = (entry['status'] ?? '').toString();
      final score = priority[entryStatus] ?? 0;
      if (score > best) {
        best = score;
        if (entryStatus.isNotEmpty) status = entryStatus;
      }
      final rawMismatches = entry['mismatches'];
      if (rawMismatches is List) {
        for (final raw in rawMismatches) {
          if (raw is Map) mismatches.add(Map<String, dynamic>.from(raw));
        }
      }
      final model = entry['model']?.toString().trim() ?? '';
      if (model.isNotEmpty && !models.contains(model)) models.add(model);
      final entryLatency = entry['latency_ms'];
      if (entryLatency is num) latency += entryLatency.round();
    }
    if (mismatches.isNotEmpty) status = 'disagreed';
    return {
      'status': status,
      'model': models.join(', '),
      if (latency > 0) 'latency_ms': latency,
      'mismatches': mismatches,
    };
  }

  _AggregateMeta _aggregateMeta(List<_AiPart> parts, {String? selectedModel}) {
    String firstNonEmpty(Iterable<String> values) {
      for (final value in values) {
        if (value.trim().isNotEmpty) return value.trim();
      }
      return '';
    }

    final requested = firstNonEmpty(parts.map((part) => part.requestedModel));
    final used = firstNonEmpty(parts.map((part) => part.usedModel));
    final provider = firstNonEmpty(parts.map((part) => part.provider));
    bool gatewayFallback(_AiPart part) =>
        part.gateway != null && part.gateway!['fallback_used'] == true;
    final fallbackUsed =
        parts.any(gatewayFallback) ||
        (used.isNotEmpty && requested.isNotEmpty && used != requested);

    Map<String, dynamic>? verification;
    if (parts.length == 1) {
      verification = parts.first.verification;
    } else {
      final entries = <Map<String, dynamic>>[];
      for (final part in parts) {
        final raw = part.verification;
        if (raw == null) continue;
        final copy = Map<String, dynamic>.from(raw);
        final rawMismatches = copy['mismatches'];
        if (rawMismatches is List) {
          copy['mismatches'] = [
            for (final rawMismatch in rawMismatches)
              if (rawMismatch is Map)
                {
                  ...Map<String, dynamic>.from(rawMismatch),
                  if (!rawMismatch.containsKey('page')) 'page': part.page,
                }
              else
                rawMismatch,
          ];
        }
        entries.add(copy);
      }
      verification = _mergeVerification(entries);
    }

    final attempts = <Map<String, dynamic>>[];
    for (final part in parts) {
      for (final attempt in part.attempts) {
        attempts.add({
          ...attempt,
          if (!attempt.containsKey('page')) 'page': part.page,
        });
      }
    }

    final rawParts = <String>[];
    for (final part in parts) {
      final output = part.rawOutput.trim();
      if (output.isEmpty) continue;
      rawParts.add(
        parts.length > 1
            ? '--- صفحه ${fa(part.page)} ---\n$output'
            : part.rawOutput,
      );
    }
    final rawOutput = rawParts.join('\n\n');
    final truncated = parts.any((part) => part.rawOutputTruncated);

    Map<String, dynamic>? gateway;
    if (parts.length == 1) {
      gateway = parts.first.gateway;
    } else if (parts.isNotEmpty) {
      gateway = {
        'requested_model': requested,
        'used_model': used,
        'fallback_used': fallbackUsed,
        'attempts': attempts,
        'verification': verification,
        'pages': [
          for (final part in parts)
            {
              'page': part.page,
              'requested_model': part.requestedModel,
              'used_model': part.usedModel,
              if (part.latencyMs != null) 'latency_ms': part.latencyMs,
              'fallback_used': gatewayFallback(part),
              'attempts': part.attempts,
              'verification': part.verification,
              'raw_output_truncated': part.rawOutputTruncated,
            },
        ],
      };
    }
    final picked = selectedModel?.trim() ?? '';
    final resolvedRequested = requested.isNotEmpty
        ? requested
        : (picked.isNotEmpty
              ? picked
              : (used.isNotEmpty ? used : null));
    return _AggregateMeta(
      requestedModel: resolvedRequested,
      usedModel: used.isEmpty ? null : used,
      provider: provider.isEmpty ? null : provider,
      fallbackUsed: fallbackUsed,
      gateway: gateway,
      verification: verification,
      rawOutput: rawOutput,
      rawOutputTruncated: truncated,
    );
  }

  /// Parses one (or merged multi-page) AI payload(s) with the deterministic
  /// invoice parser. Returns null when no reliable item was produced (the
  /// parser warnings are appended to [warnings]).
  ExtractionResult? _parseAiParts(
    List<_AiPart> parts,
    InvoiceTextParser parser,
    String engine,
    String rawText,
    String selectedBrandId,
    List<String> warnings, {
    required int totalPages,
  }) {
    if (parts.isEmpty) return null;
    if (parts.length == 1) {
      final part = parts.first;
      final payload = Map<String, dynamic>.from(part.payload);
      if (payload['page'] == null) payload['page'] = part.page;
      payload['total_pages'] ??= totalPages;
      final result = parser.fromAiJson(
        payload,
        engine: engine,
        preferredBrandId: selectedBrandId,
        rawText: rawText,
      );
      if (result.items.isEmpty) {
        warnings.addAll(result.warnings);
        return null;
      }
      return result;
    }

    // Multiple pages/images: merge item lists; do not sum per-page discounts
    // or totals because each page might repeat the invoice footer.
    final mergedItems = <dynamic>[];
    for (var index = 0; index < parts.length; index++) {
      final part = parts[index];
      final items = part.payload['items'];
      if (items is! List) continue;
      var row = 0;
      for (final raw in items) {
        if (raw is! Map) continue;
        row++;
        final map = Map<String, dynamic>.from(raw);
        final page = part.page > 0 ? part.page : index + 1;
        final itemPage = map['page'];
        if (itemPage == null ||
            (itemPage is num && itemPage <= 0) ||
            (itemPage is String && itemPage.trim().isEmpty)) {
          map['page'] = page;
        }
        final itemRow = map['row'];
        if (itemRow == null ||
            (itemRow is num && itemRow <= 0) ||
            (itemRow is String && itemRow.trim().isEmpty)) {
          map['row'] = row;
        }
        mergedItems.add(map);
      }
    }
    final entries = <Map<String, dynamic>>[];
    for (final part in parts) {
      final raw = part.verification;
      if (raw == null) continue;
      final copy = Map<String, dynamic>.from(raw);
      final rawMismatches = copy['mismatches'];
      if (rawMismatches is List) {
        copy['mismatches'] = [
          for (final rawMismatch in rawMismatches)
            if (rawMismatch is Map)
              {
                ...Map<String, dynamic>.from(rawMismatch),
                if (!rawMismatch.containsKey('page')) 'page': part.page,
              }
            else
              rawMismatch,
        ];
      }
      entries.add(copy);
    }
    final mergedVerification = _mergeVerification(entries);
    final first = parts.first;
    final merged = <String, dynamic>{
      'seller_name': _firstNonEmpty(parts, 'seller_name'),
      'seller_phone': _firstNonEmpty(parts, 'seller_phone'),
      'seller_address': _firstNonEmpty(parts, 'seller_address'),
      'customer_name': _firstNonEmpty(parts, 'customer_name'),
      'customer_phone': _firstNonEmpty(parts, 'customer_phone'),
      'customer_address': _firstNonEmpty(parts, 'customer_address'),
      'brand': _firstNonEmpty(parts, 'brand'),
      'invoice_number': _firstNonEmpty(parts, 'invoice_number'),
      'date': _firstNonEmpty(parts, 'date'),
      'currency': _firstNonEmpty(parts, 'currency'),
      'valid_until': _firstNonEmpty(parts, 'valid_until'),
      'items': mergedItems,
      'discount': null,
      'shipping': null,
      'tax_percent': null,
      'total': null,
      'notes': first.payload['notes'],
      'page': null,
      'total_pages': totalPages,
      'needs_review': parts.any(
        (part) => part.payload['needs_review'] == true,
      ),
      if (mergedVerification != null) 'verification': mergedVerification,
      // Per-page warnings (including the server's grounding/IRR warnings)
      // must survive the merge; otherwise a multi-image run could drop the
      // only notice that a page needed review.
      'warnings': [
        for (final part in parts)
          if (part.payload['warnings'] is List)
            ...(part.payload['warnings'] as List)
                .map((value) => value.toString().trim())
                .where((value) => value.isNotEmpty),
      ],
      'confidence':
          parts
              .map((part) => part.payload['confidence'])
              .whereType<num>()
              .fold<double>(0, (sum, value) => sum + value.toDouble()) /
          parts.length,
    };
    final result = parser.fromAiJson(
      merged,
      engine: engine,
      preferredBrandId: selectedBrandId,
      rawText: rawText,
    );
    if (result.items.isEmpty) {
      warnings.addAll(result.warnings);
      return null;
    }
    warnings.add(
      'چند صفحه/تصویر با هوش مصنوعی تحلیل شد؛ جمع و تخفیف را بازبینی کنید.',
    );
    return result;
  }

  ScanOutcome? _buildRemoteOutcome({
    required _RemoteAggregate aggregate,
    required String source,
    required String ocrEngine,
    required String rawText,
    required List<String> originalImagePaths,
    required List<String> inputPaths,
    required String? sourcePdfPath,
    required List<String> processedImagePaths,
    required int pageCount,
    required List<String> warnings,
    required Stopwatch watch,
    required String? model,
    required List<Brand> brands,
    required Map<String, Catalog> catalogs,
    required String selectedBrandId,
    required int totalSteps,
    ScanProgressCallback? onProgress,
    List<int> extraFailedPages = const [],
  }) {
    final parser = _parser(brands, catalogs);
    onProgress?.call(
      ScanProgress(
        'تطبیق اقلام با بانک محصولات',
        totalSteps > 1 ? totalSteps - 1 : 1,
        totalSteps: totalSteps,
      ),
    );
    final parts = aggregate.parts;
    final meta = _aggregateMeta(parts, selectedModel: model);
    ExtractionResult? result;
    if (parts.isNotEmpty) {
      result = _parseAiParts(
        parts,
        parser,
        'remote-ai',
        rawText,
        selectedBrandId,
        warnings,
        totalPages: aggregate.totalPages,
      );
    }
    if (result == null) return null;

    final failedPages = <int>{
      ...aggregate.failedPages,
      ...extraFailedPages,
    }.toList()..sort();
    var finalResult = result;
    if (failedPages.isNotEmpty) {
      warnings.add(
        'تحلیل آنلاین صفحه(های) ${failedPages.map(fa).join('، ')} ناموفق بود؛ نتیجه ناقص است و همه اقلام باید بازبینی شوند.',
      );
      finalResult = result.copyWith(
        needsReview: true,
        items: result.items
            .map((item) => item.copyWith(needsReview: true))
            .toList(growable: false),
      );
    }
    final resultWarnings = <String>[
      ...warnings,
      ...finalResult.warnings,
    ].toSet().toList(growable: false);
    final verification = finalResult.verification ?? meta.verification;
    // Keep failed-page attempts in the gateway metadata too, so history shows
    // the full attempt sequence for a partial multi-page run.
    Map<String, dynamic>? gateway = meta.gateway;
    if (aggregate.errors.isNotEmpty) {
      final failureAttempts = <Map<String, dynamic>>[];
      for (var i = 0; i < aggregate.errors.length; i++) {
        final page = i < aggregate.failedPages.length
            ? aggregate.failedPages[i]
            : null;
        for (final attempt in aggregate.errors[i].attempts) {
          failureAttempts.add({
            ...attempt,
            if (page != null) 'page': page,
          });
        }
      }
      if (failureAttempts.isNotEmpty) {
        final existing = <dynamic>[];
        if (gateway != null && gateway['attempts'] is List) {
          existing.addAll(gateway['attempts'] as List);
        }
        gateway = {
          ...?gateway,
          'attempts': [...existing, ...failureAttempts],
        };
      }
    }
    onProgress?.call(
      ScanProgress(
        'آماده‌سازی نتیجه برای بازبینی',
        totalSteps,
        totalSteps: totalSteps,
      ),
    );
    final requestedModel =
        meta.requestedModel ??
        (model != null && model.trim().isNotEmpty ? model.trim() : null);
    return ScanOutcome(
      result: finalResult.copyWith(
        warnings: resultWarnings,
        needsReview: finalResult.needsReview || resultWarnings.isNotEmpty,
      ),
      rawText: rawText,
      ocrEngine: ocrEngine,
      usedAi: true,
      aiEngine: 'remote-ai',
      aiAttempted: true,
      aiUnavailableReason: null,
      durationMs: watch.elapsedMilliseconds,
      source: source,
      warnings: resultWarnings,
      requestedModel: requestedModel,
      usedModel: meta.usedModel,
      provider: meta.provider ?? 'remote',
      fallbackUsed: meta.fallbackUsed,
      gateway: gateway,
      verification: verification,
      rawOutput: meta.rawOutput.trim().isEmpty ? null : meta.rawOutput,
      rawOutputTruncated: meta.rawOutputTruncated,
      originalImagePaths: List<String>.unmodifiable(originalImagePaths),
      processedImagePaths: List<String>.unmodifiable(processedImagePaths),
      inputPaths: List<String>.unmodifiable(inputPaths),
      sourcePdfPath: sourcePdfPath,
      pageCount: pageCount,
      completedPages: parts.length,
      failedPages: failedPages,
    );
  }

  // -------------------------------------------------------------------------
  // Fallbacks after remote failure
  // -------------------------------------------------------------------------

  Map<String, dynamic> _failureGateway(
    _RemoteAggregate aggregate, {
    String? model,
  }) {
    final attempts = <Map<String, dynamic>>[];
    Map<String, dynamic>? verification;
    for (var i = 0; i < aggregate.errors.length; i++) {
      final error = aggregate.errors[i];
      final page = i < aggregate.failedPages.length
          ? aggregate.failedPages[i]
          : null;
      for (final attempt in error.attempts) {
        attempts.add({...attempt, if (page != null) 'page': page});
      }
      verification ??= error.verification;
    }
    return {
      'requested_model': model ?? '',
      'used_model': null,
      'fallback_used': false,
      'attempts': attempts,
      if (verification != null) 'verification': verification,
    };
  }

  ScanException _remoteFailureException(
    _RemoteAggregate aggregate, {
    required String hint,
  }) {
    final first = aggregate.errors.isNotEmpty ? aggregate.errors.first : null;
    final reason = first == null ? '' : first.message.trim();
    final prefix = reason.isEmpty ? 'تحلیل آنلاین سند ناموفق بود.' : reason;
    final attempts = <Map<String, dynamic>>[];
    final details = <String>[];
    for (final error in aggregate.errors) {
      for (final attempt in error.attempts) {
        attempts.add(Map<String, dynamic>.from(attempt));
      }
      if (error.details.trim().isNotEmpty && !details.contains(error.details)) {
        details.add(error.details.trim());
      }
    }
    return ScanException(
      '$prefix $hint',
      code: first?.code ?? 'remote_ai_failed',
      details: details.join('؛ '),
      attempts: attempts,
    );
  }

  ScanOutcome _applyRemoteFailure(
    ScanOutcome local, {
    required String? model,
    required _RemoteAggregate aggregate,
    required List<String> extraWarnings,
    int? durationMs,
  }) {
    final failureGateway = _failureGateway(aggregate, model: model);
    final firstError = aggregate.errors.isNotEmpty
        ? aggregate.errors.first
        : null;
    final combined = <String>[...extraWarnings, ...local.warnings]
        .toSet()
        .toList(growable: false);
    final failedPages = <int>{
      ...local.failedPages,
      ...aggregate.failedPages,
    }.toList()..sort();
    final result = local.result.copyWith(
      warnings: combined,
      needsReview: true,
      items: failedPages.isEmpty
          ? local.result.items
          : local.result.items
                .map((item) => item.copyWith(needsReview: true))
                .toList(growable: false),
    );
    final gatewayRequested =
        (failureGateway['requested_model'] as String?)?.trim() ?? '';
    final requested =
        (model != null && model.trim().isNotEmpty)
        ? model.trim()
        : (gatewayRequested.isNotEmpty
              ? gatewayRequested
              : local.requestedModel);
    return local.copyWith(
      result: result,
      warnings: combined,
      requestedModel: requested,
      fallbackUsed: true,
      gateway: failureGateway,
      verification: local.verification ?? firstError?.verification,
      aiAttempted: true,
      aiUnavailableReason:
          local.aiUnavailableReason ??
          'سرویس هوش مصنوعی آنلاین در دسترس نبود؛ پردازش محلی انجام شد.',
      durationMs: durationMs ?? local.durationMs,
      failedPages: failedPages,
    );
  }

  ScanOutcome _localAiFallbackOutcome({
    required _LocalAiOutcome local,
    required _RemoteAggregate aggregate,
    required int totalImages,
    required String source,
    required List<String> warnings,
    required List<String> inputPaths,
    required List<String> originalImagePaths,
    required List<String> processedImages,
    required String? sourcePdfPath,
    required String rawText,
    required String ocrEngine,
    required String? model,
    required int pageCount,
    required int completedPages,
    required List<int> extraFailedPages,
    required Stopwatch watch,
  }) {
    final failureGateway = _failureGateway(aggregate, model: model);
    final failedPages = <int>{
      ...aggregate.failedPages,
      ...extraFailedPages,
      ...local.skippedPages,
    }.toList()..sort();
    final note = 'تحلیل آنلاین ناموفق بود؛ مدل هوش مصنوعی محلی استفاده شد.';
    final allWarnings = <String>[
      ...warnings,
      ...local.result.warnings,
      note,
    ].toSet().toList(growable: false);
    final result = local.result.copyWith(
      warnings: allWarnings,
      needsReview: true,
      items: failedPages.isEmpty
          ? local.result.items
          : local.result.items
                .map((item) => item.copyWith(needsReview: true))
                .toList(growable: false),
    );
    return ScanOutcome(
      result: result,
      rawText: rawText,
      ocrEngine: ocrEngine,
      usedAi: true,
      aiEngine: LocalAiService.engineName,
      aiAttempted: true,
      aiUnavailableReason: null,
      durationMs: watch.elapsedMilliseconds,
      source: source,
      warnings: allWarnings,
      requestedModel:
          (model != null && model.trim().isNotEmpty)
          ? model.trim()
          : (local.usedModel.isNotEmpty ? local.usedModel : null),
      usedModel: local.usedModel.isEmpty ? null : local.usedModel,
      provider: 'local',
      fallbackUsed: true,
      gateway: failureGateway,
      verification: local.result.verification,
      rawOutput: null,
      rawOutputTruncated: false,
      originalImagePaths: originalImagePaths,
      processedImagePaths: processedImages,
      inputPaths: inputPaths,
      sourcePdfPath: sourcePdfPath,
      pageCount: pageCount,
      completedPages: completedPages,
      failedPages: failedPages,
    );
  }

  Future<ScanOutcome> _fallbackImages({
    required _RemoteAggregate aggregate,
    required List<_PageInput> pages,
    required List<String> warnings,
    required List<String> imagePaths,
    required List<String> processedImages,
    required int totalImages,
    required List<int> prepareFailed,
    required String source,
    required String? model,
    required List<Brand> brands,
    required Map<String, Catalog> catalogs,
    required String selectedBrandId,
    required Stopwatch watch,
    ScanCancelToken? cancelToken,
    ScanProgressCallback? onProgress,
  }) async {
    final localAllowed = _localAi.isAvailable && _models.autoFallbackEnabled;
    if (localAllowed && pages.isNotEmpty) {
      cancelToken?.throwIfCancelled();
      onProgress?.call(
        const ScanProgress(
          'تحلیل سند با مدل محلی پس از ناموفق بودن سرویس آنلاین (ممکن است چند دقیقه طول بکشد)',
          3,
        ),
      );
      final parser = _parser(brands, catalogs);
      final local = await _tryLocalAi(
        pages: pages,
        parser: parser,
        rawText: '',
        selectedBrandId: selectedBrandId,
        warnings: warnings,
        cancelToken: cancelToken,
      );
      if (local != null) {
        final skipped = local.skippedPages;
        return _localAiFallbackOutcome(
          local: local,
          aggregate: aggregate,
          totalImages: totalImages,
          source: source,
          warnings: warnings,
          inputPaths: imagePaths,
          originalImagePaths: imagePaths,
          processedImages: processedImages,
          sourcePdfPath: null,
          rawText: '',
          ocrEngine: 'local-ai',
          model: model,
          pageCount: totalImages,
          completedPages: pages.length > maxAiImages
              ? maxAiImages
              : pages.length,
          extraFailedPages: [...prepareFailed, ...skipped],
          watch: watch,
        );
      }
    }
    if (_ocr.isReady) {
      cancelToken?.throwIfCancelled();
      warnings.add('تحلیل آنلاین ناموفق بود؛ از موتور OCR داخلی استفاده می‌شود.');
      final local = await _processImagesLocal(
        imagePaths: imagePaths,
        brands: brands,
        catalogs: catalogs,
        selectedBrandId: selectedBrandId,
        source: source,
        cancelToken: cancelToken,
        onProgress: onProgress,
      );
      return _applyRemoteFailure(
        local,
        model: model,
        aggregate: aggregate,
        extraWarnings: warnings,
        durationMs: watch.elapsedMilliseconds,
      );
    }
    throw _remoteFailureException(
      aggregate,
      hint:
          'مدل هوش مصنوعی محلی و مدل OCR داخلی هم روی گوشی در دسترس نیستند. برای ادامه، مدل OCR را از بخش «مدل‌ها» نصب کنید یا اتصال اینترنت را بررسی کرده و دوباره تلاش کنید.',
    );
  }

  Future<ScanOutcome> _fallbackPdf({
    required _RemoteAggregate aggregate,
    required List<_PageInput> pages,
    required String pdfPath,
    required String typedText,
    required List<String> renderedImagePaths,
    required List<String> processedImages,
    required int pageCount,
    required List<int> extraFailedPages,
    required List<String> warnings,
    required String? model,
    required List<Brand> brands,
    required Map<String, Catalog> catalogs,
    required String selectedBrandId,
    required Stopwatch watch,
    ScanCancelToken? cancelToken,
    ScanProgressCallback? onProgress,
  }) async {
    final localAllowed = _localAi.isAvailable && _models.autoFallbackEnabled;
    if (localAllowed && pages.isNotEmpty) {
      cancelToken?.throwIfCancelled();
      onProgress?.call(
        const ScanProgress(
          'تحلیل سند با مدل محلی پس از ناموفق بودن سرویس آنلاین (ممکن است چند دقیقه طول بکشد)',
          3,
        ),
      );
      final parser = _parser(brands, catalogs);
      final local = await _tryLocalAi(
        pages: pages,
        parser: parser,
        rawText: typedText,
        selectedBrandId: selectedBrandId,
        warnings: warnings,
        cancelToken: cancelToken,
      );
      if (local != null) {
        return _localAiFallbackOutcome(
          local: local,
          aggregate: aggregate,
          totalImages: renderedImagePaths.length,
          source: 'pdf',
          warnings: warnings,
          inputPaths: [pdfPath],
          originalImagePaths: renderedImagePaths,
          processedImages: processedImages,
          sourcePdfPath: pdfPath,
          rawText: typedText,
          ocrEngine: 'local-ai',
          model: model,
          pageCount: pageCount,
          completedPages: pages.length > maxAiImages
              ? maxAiImages
              : pages.length,
          extraFailedPages: extraFailedPages,
          watch: watch,
        );
      }
    }
    final hasTypedText = typedText.replaceAll(RegExp(r'\s+'), '').length >= 5;
    if (_ocr.isReady || hasTypedText) {
      cancelToken?.throwIfCancelled();
      warnings.add(
        'تحلیل آنلاین ناموفق بود؛ از پردازش محلی PDF (متن تایپ‌شده/OCR داخلی) استفاده می‌شود.',
      );
      try {
        final local = await _processPdfLocal(
          pdfPath: pdfPath,
          brands: brands,
          catalogs: catalogs,
          selectedBrandId: selectedBrandId,
          cancelToken: cancelToken,
          onProgress: onProgress,
        );
        return _applyRemoteFailure(
          local,
          model: model,
          aggregate: aggregate,
          extraWarnings: warnings,
          durationMs: watch.elapsedMilliseconds,
        );
      } on OcrException catch (error) {
        if (error.code == 'ocr_model_missing') {
          throw _remoteFailureException(
            aggregate,
            hint:
                'برای پردازش محلی این PDF اسکن‌شده، مدل OCR فارسی را از بخش «مدل‌ها» نصب کنید یا اتصال اینترنت را بررسی کرده و دوباره تلاش کنید.',
          );
        }
        rethrow;
      } on PdfImportException catch (error) {
        if (error.code == 'cancelled') throw ScanCancelledException();
        throw _remoteFailureException(
          aggregate,
          hint:
              'پردازش محلی PDF هم ممکن نشد (${error.message}). لطفاً فایل را بررسی کرده و دوباره تلاش کنید.',
        );
      }
    }
    throw _remoteFailureException(
      aggregate,
      hint:
          'این PDF صفحه تصویری دارد و برای پردازش محلی هم مدل OCR فارسی نصب نیست. لطفاً مدل OCR را از بخش «مدل‌ها» نصب کنید یا اتصال اینترنت را بررسی کرده و دوباره تلاش کنید.',
    );
  }

  // -------------------------------------------------------------------------
  // Local AI helper
  // -------------------------------------------------------------------------

  Future<_LocalAiOutcome?> _tryLocalAi({
    required List<_PageInput> pages,
    required InvoiceTextParser parser,
    required String rawText,
    required String selectedBrandId,
    required List<String> warnings,
    ScanCancelToken? cancelToken,
  }) async {
    final limit = pages.length > maxAiImages ? maxAiImages : pages.length;
    final parts = <_AiPart>[];
    try {
      for (var i = 0; i < limit; i++) {
        cancelToken?.throwIfCancelled();
        final page = pages[i];
        final hint = page.text.trim().isNotEmpty ? page.text : rawText;
        final json = await _localAi.extract(
          imagePath: page.aiPath.trim().isEmpty ? null : page.aiPath,
          ocrText: hint,
        );
        cancelToken?.throwIfCancelled();
        parts.add(_partOf(json, page.pageNumber));
      }
    } on AiException catch (error) {
      warnings.add(error.message);
      return null;
    } catch (_) {
      return null;
    }
    if (parts.isEmpty) return null;
    final totalPages = pages.length;
    final result = _parseAiParts(
      parts,
      parser,
      LocalAiService.engineName,
      rawText,
      selectedBrandId,
      warnings,
      totalPages: totalPages,
    );
    if (result == null) return null;
    final skipped = pages.skip(limit).map((page) => page.pageNumber).toList();
    if (skipped.isNotEmpty) {
      warnings.add(
        'تحلیل هوش مصنوعی محلی فقط روی ${fa(limit)} صفحه اول انجام شد؛ صفحات ${skipped.map(fa).join('، ')} بررسی نشدند.',
      );
    }
    final usedModel = parts
        .map((part) => part.usedModel)
        .firstWhere((value) => value.isNotEmpty, orElse: () => '');
    return _LocalAiOutcome(
      result: result,
      usedModel: usedModel,
      skippedPages: skipped,
    );
  }

  static String fa(int value) {
    const digits = ['۰', '۱', '۲', '۳', '۴', '۵', '۶', '۷', '۸', '۹'];
    return value.toString().split('').map((c) {
      final code = c.codeUnitAt(0) - 48;
      return code >= 0 && code <= 9 ? digits[code] : c;
    }).join();
  }
}
