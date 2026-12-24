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
  PdfImportException(this.message);
  final String message;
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

/// Imports a multi-page PDF:
/// 1. Extracts any real text layer page-by-page with the pure-Dart PDF parser.
/// 2. For pages without a usable text layer, rasterizes the page via the
///    platform printing plugin and runs the on-device OCR engine.
///
/// The rendered pages are returned as image paths for the optional AI fallback.
class PdfImportService {
  PdfImportService({
    required OcrService ocr,
    this.maxPages = 15,
    this.maxOcrPages = 7,
    this.renderDpi = 200,
    Future<Directory> Function()? tempDirProvider,
  }) : _ocr = ocr,
       _tempDirProvider = tempDirProvider ?? getTemporaryDirectory;

  final OcrService _ocr;
  final int maxPages;
  final int maxOcrPages;
  final double renderDpi;
  final Future<Directory> Function() _tempDirProvider;

  Future<PdfExtractResult> extract(String pdfPath) async {
    final watch = Stopwatch()..start();
    final file = File(pdfPath);
    if (!await file.exists()) {
      throw PdfImportException('فایل PDF پیدا نشد. لطفاً دوباره انتخاب کنید.');
    }
    final bytes = await file.readAsBytes();
    if (bytes.length < 5 || String.fromCharCodes(bytes.take(5)) != '%PDF-') {
      throw PdfImportException(
        'این فایل یک PDF معتبر نیست. لطفاً فایل PDF اصلی را انتخاب کنید.',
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
        );
      }
      throw PdfImportException(
        'خواندن فایل PDF ممکن نشد. ممکن است فایل خراب یا رمزگذاری‌شده باشد.',
      );
    }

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
      final output = File(
        p.join(outDir.path, 'page_${pageIndex + 1}_$stamp.png'),
      );
      await output.writeAsBytes(img.encodePng(image), flush: true);
      return output.path;
    }
    throw PdfImportException('رندر صفحه ${pageIndex + 1} PDF ممکن نشد.');
  }
}
