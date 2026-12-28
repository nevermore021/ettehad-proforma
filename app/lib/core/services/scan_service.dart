import 'dart:io';

import '../models/models.dart';
import 'ai_service.dart';
import 'invoice_parser.dart';
import 'model_manager.dart';
import 'ocr_service.dart';
import 'pdf_import_service.dart';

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

  bool get needsManualReview =>
      result.needsAi ||
      result.reviewCount > 0 ||
      !usedAi && result.items.isEmpty;
}

class ScanProgress {
  const ScanProgress(this.message, this.step, {this.totalSteps = 5});
  final String message;
  final int step;
  final int totalSteps;
  double get fraction =>
      totalSteps <= 0 ? 0 : (step / totalSteps).clamp(0.0, 1.0);
}

typedef ScanProgressCallback = void Function(ScanProgress progress);

/// End-to-end extraction orchestrator:
/// OCR/PDF text → deterministic parser/catalog matcher → optional AI fallback
/// (remote gateway first when enabled, then the on-device model) → merge and
/// return a reviewable [ExtractionResult].
class ScanService {
  ScanService({
    required OcrService ocr,
    required PdfImportService pdf,
    required RemoteAiService remoteAi,
    required LocalAiService localAi,
    required ModelManager models,
    InvoiceTextParser? parser,
  }) : _ocr = ocr,
       _pdf = pdf,
       _remoteAi = remoteAi,
       _localAi = localAi,
       _models = models,
       _parserOverride = parser;

  final OcrService _ocr;
  final PdfImportService _pdf;
  final RemoteAiService _remoteAi;
  final LocalAiService _localAi;
  final ModelManager _models;
  final InvoiceTextParser? _parserOverride;

  static const int maxAiImages = 3;

  InvoiceTextParser _parser(
    List<Brand> brands,
    Map<String, Catalog> catalogs,
  ) => _parserOverride ?? InvoiceTextParser(brands: brands, catalogs: catalogs);

  Future<ScanOutcome> processImages({
    required List<String> imagePaths,
    required List<Brand> brands,
    required Map<String, Catalog> catalogs,
    required String selectedBrandId,
    String source = 'camera',
    bool remoteAiEnabled = false,
    ScanProgressCallback? onProgress,
  }) async {
    if (imagePaths.isEmpty) {
      throw OcrException('تصویری برای پردازش انتخاب نشده است.');
    }
    if (!_ocr.isReady && !remoteAiEnabled) {
      throw OcrException(
        'مدل OCR فارسی هنوز روی گوشی نصب نشده است. از بخش «مدلها» آن را دانلود کنید.',
        code: 'ocr_model_missing',
      );
    }
    final watch = Stopwatch()..start();
    final texts = <String>[];
    final aiImages = <String>[];
    final warnings = <String>[];
    var ocrDuration = 0;
    var totalLetters = 0;
    var totalPrices = 0;
    var totalKeywords = 0;
    var totalLines = 0;
    var qualitySum = 0.0;
    var processed = 0;

    for (var i = 0; i < imagePaths.length; i++) {
      if (!_ocr.isReady) {
        // The remote vision model can read the image directly; no local
        // Tesseract data is required when the server-side provider is enabled.
        onProgress?.call(
          const ScanProgress('ارسال تصویر به سرویس هوش مصنوعی آنلاین', 2),
        );
        try {
          final prepared = await _ocr.prepareForAi(imagePaths[i]);
          aiImages.add(prepared.aiPath);
          processed++;
          continue;
        } catch (_) {
          warnings.add(
            'تصویر ${fa(i + 1)} برای ارسال به سرویس آنلاین آماده نشد؛ لطفاً تصویر واضح‌تری انتخاب کنید.',
          );
          if (imagePaths.length == 1) {
            throw OcrException(
              'خواندن تصویر ممکن نشد. لطفاً تصویر JPG یا PNG واضح‌تری انتخاب کنید.',
              code: 'decode_failed',
            );
          }
          continue;
        }
      }
      onProgress?.call(
        ScanProgress(
          imagePaths.length > 1
              ? 'خواندن متن تصویر ${fa(i + 1)} از ${fa(imagePaths.length)}'
              : 'خواندن متن تصویر با موتور OCR داخلی',
          1,
        ),
      );
      try {
        final reading = await _ocr.recognizeImage(
          imagePaths[i],
          tag: 'img_${i + 1}',
        );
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
        warnings.add('تصویر ${fa(i + 1)}: ${error.message}');
        if (imagePaths.length == 1) rethrow;
      } catch (_) {
        warnings.add(
          'خواندن تصویر ${fa(i + 1)} ممکن نشد؛ از تصاویر دیگر استفاده می‌شود.',
        );
        if (imagePaths.length == 1) {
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
    if (texts.isEmpty && aiImages.isNotEmpty) {
      warnings.add(
        'مدل OCR محلی نصب نیست؛ تصویر مستقیماً برای تحلیل به هوش مصنوعی آنلاین ارسال شد.',
      );
    }
    return _finish(
      rawText: rawText,
      source: source,
      ocrEngine: texts.isEmpty ? 'remote-vision' : 'tesseract',
      quality: combinedQuality,
      aiImages: aiImages,
      brands: brands,
      catalogs: catalogs,
      selectedBrandId: selectedBrandId,
      remoteAiEnabled: remoteAiEnabled,
      warnings: warnings,
      ocrDurationMs: ocrDuration,
      totalDuration: watch,
      onProgress: onProgress,
    );
  }

  Future<ScanOutcome> processPdf({
    required String pdfPath,
    required List<Brand> brands,
    required Map<String, Catalog> catalogs,
    required String selectedBrandId,
    bool remoteAiEnabled = false,
    ScanProgressCallback? onProgress,
  }) async {
    final watch = Stopwatch()..start();
    onProgress?.call(const ScanProgress('استخراج متن از فایل PDF', 1));
    final pdfResult = await _pdf.extract(pdfPath);
    final warnings = [...pdfResult.warnings];
    final rawText = pdfResult.text.trim();
    if (rawText.replaceAll(RegExp(r'\s+'), '').length < 5) {
      throw PdfImportException(
        'متنی از PDF استخراج نشد. اگر فایل اسکن‌شده است، مدل OCR را نصب و دوباره تلاش کنید.',
      );
    }
    onProgress?.call(ScanProgress('تحلیل متن و تطبیق با کاتالوگ', 2));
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
          'برای تحلیل هوشمند فقط ${fa(maxAiImages)} صفحه اول بررسی می‌شود.',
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
      remoteAiEnabled: remoteAiEnabled,
      warnings: warnings,
      ocrDurationMs: pdfResult.durationMs,
      totalDuration: watch,
      onProgress: onProgress,
    );
  }

  Future<ScanOutcome> _finish({
    required String rawText,
    required String source,
    required String ocrEngine,
    required OcrQuality quality,
    required List<String> aiImages,
    required List<Brand> brands,
    required Map<String, Catalog> catalogs,
    required String selectedBrandId,
    required bool remoteAiEnabled,
    required List<String> warnings,
    required int ocrDurationMs,
    required Stopwatch totalDuration,
    ScanProgressCallback? onProgress,
  }) async {
    final parser = _parser(brands, catalogs);
    onProgress?.call(ScanProgress('تطبیق اقلام با بانک محصولات', 2));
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

    final remoteAllowed = remoteAiEnabled;
    final imageAvailable = aiImages.isNotEmpty;
    final mustAnalyze =
        result.needsAi ||
        (remoteAllowed && (imageAvailable || rawText.trim().isEmpty));
    if (mustAnalyze) {
      aiAttempted = true;
      final localAllowed = _localAi.isAvailable && _models.autoFallbackEnabled;
      if (remoteAllowed &&
          (imageAvailable || result.needsAi || rawText.trim().isEmpty)) {
        onProgress?.call(
          const ScanProgress('تحلیل هوشمند سند با مدل آنلاین', 3),
        );
        final remote = await _tryRemote(
          aiImages: aiImages,
          rawText: rawText,
          parser: parser,
          selectedBrandId: selectedBrandId,
          warnings: warnings,
        );
        if (remote != null) {
          result = remote;
          usedAi = true;
          aiEngine = result.engine;
        } else {
          warnings.add(
            'سرویس هوش مصنوعی آنلاین در دسترس نبود؛ مدل محلی بررسی می‌شود.',
          );
        }
      } else {
        aiUnavailableReason ??= 'هوش مصنوعی آنلاین روی سایت فعال نیست.';
      }

      if (!usedAi && result.needsAi && localAllowed) {
        onProgress?.call(
          const ScanProgress(
            'تحلیل هوشمند سند با مدل محلی (ممکن است چند دقیقه طول بکشد)',
            4,
          ),
        );
        final local = await _tryLocal(
          aiImages: aiImages,
          rawText: rawText,
          parser: parser,
          selectedBrandId: selectedBrandId,
          warnings: warnings,
        );
        if (local != null) {
          result = local;
          usedAi = true;
          aiEngine = result.engine;
        } else {
          warnings.add(
            'تحلیل مدل محلی نتیجه قابل‌اتکایی نداد؛ اطلاعات OCR برای بازبینی نمایش داده می‌شود.',
          );
        }
      } else if (!usedAi && result.needsAi && !localAllowed) {
        if (!_localAi.isAvailable) {
          aiUnavailableReason = 'مدل هوش مصنوعی محلی روی گوشی نصب نیست؛ از بخش «مدلها» دانلود کنید.';
        } else if (!_models.autoFallbackEnabled) {
          aiUnavailableReason = 'تحلیل خودکار هوش مصنوعی در تنظیمات خاموش است.';
        }
        warnings.add(
          'OCR نتوانست سند را با اطمینان کامل بخواند. برای تحلیل هوشمند، مدل محلی را دانلود کنید یا هوش مصنوعی آنلاین را در پنل سایت فعال کنید.',
        );
      }
    }

    totalDuration.stop();
    onProgress?.call(const ScanProgress('آماده‌سازی نتیجه برای بازبینی', 5));
    final resultWarnings = <String>[
      ...warnings,
      ...result.warnings,
    ].toSet().toList(growable: false);
    return ScanOutcome(
      result: ExtractionResult(
        customer: result.customer,
        items: result.items,
        invoiceNumber: result.invoiceNumber,
        documentDate: result.documentDate,
        validUntil: result.validUntil,
        discountValue: result.discountValue,
        discountType: result.discountType,
        taxPercent: result.taxPercent,
        shipping: result.shipping,
        extractedTotal: result.extractedTotal,
        notes: result.notes,
        confidence: result.confidence,
        needsAi: result.needsAi,
        engine: result.engine,
        rawText: result.rawText,
        warnings: resultWarnings,
        brandId: result.brandId,
        brandName: result.brandName,
      ),
      rawText: rawText,
      ocrEngine: ocrEngine,
      usedAi: usedAi,
      aiEngine: aiEngine,
      aiAttempted: aiAttempted,
      aiUnavailableReason: aiUnavailableReason,
      durationMs: totalDuration.elapsedMilliseconds,
      source: source,
      warnings: resultWarnings,
    );
  }

  Future<ExtractionResult?> _tryRemote({
    required List<String> aiImages,
    required String rawText,
    required InvoiceTextParser parser,
    required String selectedBrandId,
    required List<String> warnings,
  }) async {
    final parts = <Map<String, dynamic>>[];
    try {
      if (aiImages.isEmpty) {
        final json = await _remoteAi.extract(ocrText: rawText);
        parts.add(json);
      } else {
        for (final image in aiImages.take(maxAiImages)) {
          final json = await _remoteAi.extract(
            imagePath: image,
            ocrText: rawText,
          );
          parts.add(json);
        }
      }
    } on AiException catch (error) {
      warnings.add(error.message);
      return null;
    } catch (_) {
      return null;
    }
    return _resultFromAiParts(
      parts,
      parser,
      'remote-ai',
      rawText,
      selectedBrandId,
      warnings,
    );
  }

  Future<ExtractionResult?> _tryLocal({
    required List<String> aiImages,
    required String rawText,
    required InvoiceTextParser parser,
    required String selectedBrandId,
    required List<String> warnings,
  }) async {
    final parts = <Map<String, dynamic>>[];
    try {
      if (aiImages.isEmpty) {
        final json = await _localAi.extract(ocrText: rawText);
        parts.add(json);
      } else {
        for (final image in aiImages.take(maxAiImages)) {
          final json = await _localAi.extract(
            imagePath: image,
            ocrText: rawText,
          );
          parts.add(json);
        }
      }
    } on AiException catch (error) {
      warnings.add(error.message);
      return null;
    } catch (_) {
      return null;
    }
    return _resultFromAiParts(
      parts,
      parser,
      LocalAiService.engineName,
      rawText,
      selectedBrandId,
      warnings,
    );
  }

  ExtractionResult? _resultFromAiParts(
    List<Map<String, dynamic>> parts,
    InvoiceTextParser parser,
    String engine,
    String rawText,
    String selectedBrandId,
    List<String> warnings,
  ) {
    if (parts.isEmpty) return null;
    if (parts.length == 1) {
      final result = parser.fromAiJson(
        parts.first,
        engine: engine,
        preferredBrandId: selectedBrandId,
        rawText: rawText,
      );
      if (result.items.isEmpty) {
        // Keep the parser/server warnings (e.g. "no reliable item") so the
        // caller can show why AI output was discarded instead of silently
        // falling back.
        warnings.addAll(result.warnings);
        return null;
      }
      return result;
    }
    // Multiple pages/images: merge item lists; do not sum per-page discounts
    // or totals because each page might repeat the invoice footer.
    final mergedItems = <dynamic>[];
    for (final part in parts) {
      final items = part['items'];
      if (items is List) mergedItems.addAll(items);
    }
    final first = parts.first;
    final merged = <String, dynamic>{
      'customer_name': _firstNonEmpty(parts, 'customer_name'),
      'customer_phone': _firstNonEmpty(parts, 'customer_phone'),
      'customer_address': _firstNonEmpty(parts, 'customer_address'),
      'invoice_number': _firstNonEmpty(parts, 'invoice_number'),
      'date': _firstNonEmpty(parts, 'date'),
      'currency': _firstNonEmpty(parts, 'currency'),
      'valid_until': _firstNonEmpty(parts, 'valid_until'),
      'items': mergedItems,
      'discount': null,
      'shipping': null,
      'tax_percent': null,
      'total': null,
      'notes': first['notes'],
      // Per-page warnings (including the server's grounding/IRR warnings)
      // must survive the merge; otherwise a multi-image run could drop the
      // only notice that a page needed review.
      'warnings': [
        for (final part in parts)
          if (part['warnings'] is List)
            ...(part['warnings'] as List)
                .map((value) => value.toString().trim())
                .where((value) => value.isNotEmpty),
      ],
      'confidence':
          parts
              .map((part) => part['confidence'])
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

  static String? _firstNonEmpty(List<Map<String, dynamic>> parts, String key) {
    for (final part in parts) {
      final value = part[key];
      if (value != null && value.toString().trim().isNotEmpty)
        return value.toString();
    }
    return null;
  }

  static String fa(int value) {
    const digits = ['۰', '۱', '۲', '۳', '۴', '۵', '۶', '۷', '۸', '۹'];
    return value.toString().split('').map((c) {
      final code = c.codeUnitAt(0) - 48;
      return code >= 0 && code <= 9 ? digits[code] : c;
    }).join();
  }
}
