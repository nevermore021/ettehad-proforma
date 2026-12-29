import 'dart:io';
import 'dart:typed_data';

import 'package:image/image.dart' as img;
import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';
import 'package:printing/printing.dart';
import 'package:syncfusion_flutter_pdf/pdf.dart' as sf;

import '../utils/formatters.dart';
import 'ocr_service.dart';

class PdfImportException implements Exception {
  PdfImportException(this.message, {this.code = 'pdf_failed'});
  final String message;
  final String code;
  @override
  String toString() => message;
}

class PdfExtractResult {
  const PdfExtractResult({
    required this.text,
    required this.pageCount,
    required this.processedPages,
    required this.ocrPages,
    required this.images,
    required this.durationMs,
    this.warnings = const [],
  });

  final String text;
  final int pageCount;
  final int processedPages;
  final int ocrPages;
  final List<String> images;
  final int durationMs;
  final List<String> warnings;

  bool get usedOcr => ocrPages > 0;
}

/// One rasterized PDF page for the vision-first path.
class PdfVisionPage {
  const PdfVisionPage({
    required this.pageNumber,
    required this.imagePath,
    required this.text,
    this.renderError,
  });

  /// 1-based page number in the original document.
  final int pageNumber;

  /// Rendered page image (JPEG); empty when rendering this page failed.
  final String imagePath;

  /// Optional typed text layer of the page (may be empty for scans).
  final String text;

  /// Non-null when this page could not be rendered (the page is never
  /// silently dropped: the warning list names it).
  final String? renderError;

  bool get hasImage => imagePath.trim().isNotEmpty;
}

/// Result of [PdfImportService.extractForVision]: every page up to the limit
/// is rasterized without touching Tesseract or a local OCR model.
class PdfVisionResult {
  const PdfVisionResult({
    required this.pageCount,
    required this.processedPages,
    required this.pages,
    required this.warnings,
    required this.durationMs,
  });

  /// Total pages in the document before applying the limit.
  final int pageCount;

  /// Pages considered (<= maxPages).
  final int processedPages;
  final List<PdfVisionPage> pages;
  final List<String> warnings;
  final int durationMs;

  bool get truncated => pageCount > processedPages;

  List<PdfVisionPage> get renderedPages =>
      pages.where((page) => page.hasImage).toList(growable: false);

  List<String> get imagePaths =>
      renderedPages.map((page) => page.imagePath).toList(growable: false);

  bool get hasImages => renderedPages.isNotEmpty;

  bool get hasTypedText => pages.any(
    (page) => page.text.trim().replaceAll(RegExp(r'\s+'), '').isNotEmpty,
  );

  /// Typed text layer with page markers, for optional OCR hints and for the
  /// deterministic fallback when remote vision fails on a typed PDF.
  String get textLayer {
    final buffer = StringBuffer();
    for (final page in pages) {
      final text = page.text.trim();
      if (text.isEmpty) continue;
      if (buffer.isNotEmpty) buffer.write('\n\n');
      buffer
        ..write('--- صفحه ${faDigits(page.pageNumber)} ---\n')
        ..write(text);
    }
    return buffer.toString();
  }
}

/// Injects the page rasterizer for tests; production uses `Printing.raster`.
typedef PdfPageRenderer = Future<String> Function(
  Uint8List pdfBytes,
  int pageIndex,
  Directory outDir,
  int stamp,
  double dpi,
);

class _OpenedPdf {
  _OpenedPdf(this.bytes, this.document);
  final Uint8List bytes;
  final sf.PdfDocument document;
}

/// Imports a multi-page PDF.
///
/// Two paths:
/// * [extractForVision] — V4 vision-first: validates the PDF, extracts any
///   typed text layer as an optional hint and rasterizes **every** page (up to
///   [maxPages], default 15) at [renderDpi]. It never touches Tesseract and
///   never throws because a page has no text layer. Pages that fail to render
///   are reported in [PdfVisionResult.warnings] instead of being dropped.
/// * [extract] — legacy local path: typed pages use their text layer, pages
///   without usable text are rasterized and OCR'd with the on-device model.
///   Kept for offline/no-AI mode and existing behaviour/tests.
class PdfImportService {
  PdfImportService({
    required OcrService ocr,
    this.maxPages = 15,
    this.maxOcrPages = 7,
    this.renderDpi = 200,
    Future<Directory> Function()? tempDirProvider,
    PdfPageRenderer? pageRenderer,
  }) : _ocr = ocr,
       _tempDirProvider = tempDirProvider ?? getTemporaryDirectory,
       _pageRenderer = pageRenderer;

  final OcrService _ocr;
  final int maxPages;
  final int maxOcrPages;
  final double renderDpi;
  final Future<Directory> Function() _tempDirProvider;
  final PdfPageRenderer? _pageRenderer;

  Future<_OpenedPdf> _openPdf(String pdfPath) async {
    final file = File(pdfPath);
    if (!await file.exists()) {
      throw PdfImportException(
        'فایل PDF پیدا نشد. لطفاً دوباره انتخاب کنید.',
        code: 'pdf_not_found',
      );
    }
    final bytes = await file.readAsBytes();
    if (bytes.length < 5 || String.fromCharCodes(bytes.take(5)) != '%PDF-') {
      throw PdfImportException(
        'این فایل یک PDF معتبر نیست. لطفاً فایل PDF اصلی را انتخاب کنید.',
        code: 'pdf_invalid',
      );
    }
    sf.PdfDocument document;
    try {
      document = sf.PdfDocument(inputBytes: bytes);
    } catch (error) {
      final text = error.toString().toLowerCase();
      if (text.contains('password') || text.contains('encrypt')) {
        throw PdfImportException(
          'این PDF رمزگذاری شده است؛ ابتدا رمز آن را بردارید و دوباره انتخاب کنید.',
          code: 'pdf_encrypted',
        );
      }
      throw PdfImportException(
        'خواندن فایل PDF ممکن نشد. ممکن است فایل خراب یا رمزگذاری‌شده باشد.',
        code: 'pdf_corrupt',
      );
    }
    return _OpenedPdf(bytes, document);
  }

  /// Vision-first extraction: rasterizes all pages (up to [maxPages]) and
  /// returns the optional typed text layer. No OCR model is required and an
  /// empty text layer is never an error.
  Future<PdfVisionResult> extractForVision(
    String pdfPath, {
    int? maxPages,
    bool Function()? isCancelled,
  }) async {
    final watch = Stopwatch()..start();
    void checkCancelled() {
      if (isCancelled != null && isCancelled()) {
        throw PdfImportException('پردازش سند لغو شد.', code: 'cancelled');
      }
    }

    final limit = (maxPages ?? this.maxPages).clamp(1, 500);
    final opened = await _openPdf(pdfPath);
    final warnings = <String>[];
    final pages = <PdfVisionPage>[];
    var totalPages = 0;
    try {
      final total = opened.document.pages.count;
      totalPages = total;
      if (total == 0) {
        throw PdfImportException(
          'این PDF هیچ صفحه‌ای ندارد.',
          code: 'pdf_empty',
        );
      }
      if (total > limit) {
        warnings.add(
          'فقط ${faDigits(limit)} صفحه اول این PDF پردازش شد تا زمان پردازش کنترل شود.',
        );
      }
      final count = total > limit ? limit : total;
      final extractor = sf.PdfTextExtractor(opened.document);
      final temp = await _tempDirProvider();
      final outDir = Directory(p.join(temp.path, 'azin_pdf'));
      if (!await outDir.exists()) await outDir.create(recursive: true);
      final stamp = DateTime.now().microsecondsSinceEpoch;

      for (var i = 0; i < count; i++) {
        checkCancelled();
        // Optional typed text layer; never a hard requirement.
        String pageText = '';
        try {
          pageText = extractor
              .extractText(startPageIndex: i, endPageIndex: i)
              .trim();
        } catch (_) {
          pageText = '';
        }
        String imagePath = '';
        String? renderError;
        try {
          imagePath = await _rasterizePage(
            opened.bytes,
            pageIndex: i,
            outDir: outDir,
            stamp: stamp,
          );
        } catch (_) {
          renderError = 'render_failed';
          warnings.add(
            'رندر صفحه ${faDigits(i + 1)} PDF ممکن نشد؛ این صفحه برای تحلیل تصویری در دسترس نیست.',
          );
        }
        pages.add(
          PdfVisionPage(
            pageNumber: i + 1,
            imagePath: imagePath,
            text: pageText,
            renderError: renderError,
          ),
        );
      }
    } finally {
      opened.document.dispose();
    }
    watch.stop();
    return PdfVisionResult(
      pageCount: totalPages,
      processedPages: pages.length,
      pages: pages,
      warnings: warnings,
      durationMs: watch.elapsedMilliseconds,
    );
  }

  /// Legacy local OCR path. Requires the on-device OCR model for pages that
  /// have no usable text layer; throws `OcrException(ocr_model_missing)` when
  /// it is absent. When remote AI is enabled, [extractForVision] is used
  /// instead and this method is only an optional fallback.
  Future<PdfExtractResult> extract(String pdfPath) async {
    final watch = Stopwatch()..start();
    final opened = await _openPdf(pdfPath);
    final bytes = opened.bytes;
    final document = opened.document;
    final warnings = <String>[];
    final texts = <String>[];
    final images = <String>[];
    var processed = 0;
    var ocrPages = 0;
    try {
      final total = document.pages.count;
      if (total == 0) {
        throw PdfImportException('این PDF هیچ صفحه‌ای ندارد.');
      }
      if (total > maxPages) {
        warnings.add(
          'فقط ${faDigits(maxPages)} صفحه اول این PDF پردازش شد تا زمان پردازش کنترل شود.',
        );
      }
      final limit = total > maxPages ? maxPages : total;
      final pageTexts = <String>[];
      final extractor = sf.PdfTextExtractor(document);
      for (var i = 0; i < limit; i++) {
        processed++;
        String pageText = '';
        try {
          pageText = extractor
              .extractText(startPageIndex: i, endPageIndex: i)
              .trim();
        } catch (_) {
          pageText = '';
        }
        pageTexts.add(pageText);
      }

      final temp = await _tempDirProvider();
      final outDir = Directory(p.join(temp.path, 'azin_pdf'));
      if (!await outDir.exists()) await outDir.create(recursive: true);
      final stamp = DateTime.now().microsecondsSinceEpoch;

      for (var i = 0; i < limit; i++) {
        final pageText = pageTexts[i];
        final compactLetters = pageText.replaceAll(RegExp(r'\s+'), '');
        if (compactLetters.length >= 35) {
          texts.add('--- صفحه ${faDigits(i + 1)} ---\n$pageText');
          continue;
        }
        // Scanned / image-only page: rasterize and OCR on-device.
        if (ocrPages >= maxOcrPages) {
          warnings.add(
            'صفحات تصویری بیش از حد مجاز بودند؛ فقط ${faDigits(maxOcrPages)} صفحه با OCR پردازش شد.',
          );
          break;
        }
        if (!_ocr.isReady) {
          throw OcrException(
            'برخی صفحات این PDF تصویری هستند و متن قابل استخراج ندارند. برای پردازش آن‌ها ابتدا مدل OCR فارسی را در بخش «مدل‌ها» دانلود کنید.',
            code: 'ocr_model_missing',
          );
        }
        try {
          final rendered = await _rasterizePage(
            bytes,
            pageIndex: i,
            outDir: outDir,
            stamp: stamp,
          );
          images.add(rendered);
          ocrPages++;
          final reading = await _ocr.recognizeImage(
            rendered,
            tag: 'pdf_${i + 1}',
          );
          texts.add('--- صفحه ${faDigits(i + 1)} ---\n${reading.text}');
          warnings.addAll(
            reading.warnings.map((warn) => 'صفحه ${faDigits(i + 1)}: $warn'),
          );
        } catch (error) {
          if (error is OcrException) rethrow;
          warnings.add('رندر و OCR صفحه ${faDigits(i + 1)} انجام نشد.');
        }
      }
    } finally {
      document.dispose();
    }

    watch.stop();
    return PdfExtractResult(
      text: texts.join('\n\n'),
      pageCount: processed,
      processedPages: processed,
      ocrPages: ocrPages,
      images: images,
      durationMs: watch.elapsedMilliseconds,
      warnings: warnings,
    );
  }

  Future<String> _rasterizePage(
    Uint8List pdfBytes, {
    required int pageIndex,
    required Directory outDir,
    required int stamp,
  }) async {
    final renderer = _pageRenderer;
    if (renderer != null) {
      return renderer(pdfBytes, pageIndex, outDir, stamp, renderDpi);
    }
    final stream = Printing.raster(
      pdfBytes,
      pages: [pageIndex],
      dpi: renderDpi,
    );
    await for (final raster in stream) {
      final pixels = raster.pixels;
      final image = img.Image.fromBytes(
        width: raster.width,
        height: raster.height,
        bytes: pixels.buffer,
        bytesOffset: pixels.offsetInBytes,
        numChannels: 4,
        order: img.ChannelOrder.rgba,
      );
      // JPEG keeps 200-dpi A4 pages (~1654x2339) around a few hundred KB and
      // well below the gateway's 8 MB limit; the vision preprocessor preserves
      // them at up to 2048 px on the long side.
      final output = File(
        p.join(outDir.path, 'page_${pageIndex + 1}_$stamp.jpg'),
      );
      await output.writeAsBytes(img.encodeJpg(image, quality: 88), flush: true);
      return output.path;
    }
    throw PdfImportException('رندر صفحه ${pageIndex + 1} PDF ممکن نشد.');
  }
}
