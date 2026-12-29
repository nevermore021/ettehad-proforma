import 'dart:io';
import 'dart:typed_data';

import 'package:azin_proforma/core/api/api_client.dart';
import 'package:azin_proforma/core/models/models.dart';
import 'package:azin_proforma/core/services/ai_service.dart';
import 'package:azin_proforma/core/services/model_manager.dart';
import 'package:azin_proforma/core/services/ocr_service.dart';
import 'package:azin_proforma/core/services/pdf_import_service.dart';
import 'package:azin_proforma/core/services/scan_service.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:image/image.dart' as img;
import 'package:path/path.dart' as p;
import 'package:pdf/pdf.dart';
import 'package:pdf/widgets.dart' as pw;
import 'package:syncfusion_flutter_pdf/pdf.dart' as sf;

import 'helpers.dart';

// ---------------------------------------------------------------------------
// Fakes / fixtures
// ---------------------------------------------------------------------------

class _NoopOcrEngine implements OcrEngine {
  @override
  Future<OcrEngineOutput> recognize(
    String imagePath, {
    required String language,
    String psm = '4',
  }) async => const OcrEngineOutput(text: '', engine: 'noop', durationMs: 0);
}

class _FakeOcr extends OcrService {
  _FakeOcr(
    ModelManager models, {
    required this.ready,
    required ImagePreprocessor preprocessor,
    this.text = 'زانویی ۹۰ درجه تعداد ۲ عدد قیمت واحد ۱۴۶۰۰۰۰',
  }) : super(
         models: models,
         engine: _NoopOcrEngine(),
         preprocessor: preprocessor,
       );

  final bool ready;
  final String text;
  int recognizeCalls = 0;

  @override
  bool get isReady => ready;

  /// The PDF vision tests only need a prepared-image path; the real
  /// ImagePreprocessor is exercised in v4_scan_core_test.dart. Returning the
  /// rendered page directly keeps these PDF suites fast on contended hosts.
  @override
  Future<PreparedImage> prepareForAi(String sourcePath) async =>
      PreparedImage(ocrPath: sourcePath, aiPath: sourcePath);

  @override
  Future<OcrReading> recognizeImage(
    String sourcePath, {
    String tag = 'invoice',
  }) async {
    recognizeCalls++;
    return OcrReading(
      text: text,
      quality: OcrQuality.evaluate(text),
      durationMs: 5,
      engine: 'tesseract',
      aiImagePath: '$sourcePath.ai.jpg',
      ocrImagePath: '$sourcePath.ocr.jpg',
      warnings: const [],
    );
  }
}

class _FakeLocalAi extends LocalAiService {
  _FakeLocalAi(ModelManager models) : super(models: models);
  @override
  bool get isAvailable => false;
}

class _RemoteCall {
  _RemoteCall(
    this.imagePath,
    this.ocrText,
    this.model,
    this.page,
    this.totalPages,
    this.verify,
  );
  final String? imagePath;
  final String ocrText;
  final String? model;
  final int? page;
  final int? totalPages;
  final bool? verify;
}

class _FakeRemoteAi extends RemoteAiService {
  _FakeRemoteAi(this.script)
    : super(
        api: AzinApi(baseUrl: 'https://example.test/wp-json/azin/v1'),
        tokenProvider: () => 'test-token',
      );
  final List<Object> script;
  final List<_RemoteCall> calls = [];

  @override
  Future<Map<String, dynamic>> extract({
    String? imagePath,
    String ocrText = '',
    String hint = '',
    String? model,
    int? page,
    int? totalPages,
    bool? verify,
  }) async {
    calls.add(_RemoteCall(imagePath, ocrText, model, page, totalPages, verify));
    final entry =
        script[calls.length - 1 < script.length
            ? calls.length - 1
            : script.length - 1];
    if (entry is AiException) throw entry;
    return Map<String, dynamic>.from(entry as Map);
  }
}

Map<String, dynamic> _item({
  String description = 'زانویی ۹۰ درجه',
  String size = '6',
  String spec = 'درزدار سنگین',
  Object? quantity = 2,
  Object? unitPrice = 1460000,
}) => {
  'description': description,
  'product_code': '',
  'size': size,
  'spec': spec,
  'quantity': quantity,
  'unit': 'عدد',
  'unit_price': unitPrice,
  'needs_review': false,
  'confidence': 0.9,
};

Map<String, dynamic> _result({
  List<Map<String, dynamic>>? items,
  int? page,
  int? totalPages,
}) => {
  'seller_name': 'بازرگانی آذین',
  'seller_phone': '02155555555',
  'seller_address': 'تهران',
  'customer_name': 'شرکت تست',
  'customer_phone': '09121234567',
  'customer_address': 'تهران',
  'invoice_number': 'AI-1405-1',
  'date': '1405/02/22',
  'currency': 'IRT',
  'items': items ?? [_item()],
  'warnings': <String>[],
  'confidence': 0.9,
  if (page != null) 'page': page,
  if (totalPages != null) 'total_pages': totalPages,
};

Map<String, dynamic> _remotePayload({
  List<Map<String, dynamic>>? items,
  int page = 1,
  int totalPages = 1,
  Object? quantity = 2,
  String model = 'deepseek-v4.1-flash',
}) {
  final verification = {
    'status': 'not_needed',
    'model': null,
    'latency_ms': 0,
    'mismatches': <dynamic>[],
  };
  final result = _result(
    items: items ?? [_item(quantity: quantity)],
    page: page,
    totalPages: totalPages,
  );
  result['verification'] = verification;
  return {
    ...result,
    '_model': model,
    '_requested_model': model,
    '_provider': 'opencode_go',
    '_latency_ms': 200,
    '_gateway': {
      'requested_model': model,
      'used_model': model,
      'fallback_used': false,
      'attempts': [
        {
          'model': model,
          'status': 'ok',
          'http_status': 200,
          'latency_ms': 200,
          'error': null,
          'length_retry': false,
        },
      ],
      'verification': verification,
    },
    '_verification': verification,
    '_raw_output': '{"page":$page}',
    '_raw_output_truncated': false,
  };
}

const _typedLine =
    'Invoice 0231-1405 item elbow 90 degree 6 inch quantity 2 unit price 1460000 total 2920000 customer test';

/// Syncfusion's text extractor returns one word per line (`\r\n` separated);
/// normalize whitespace before matching phrases.
String _squash(String value) => value.replaceAll(RegExp(r'\s+'), ' ').trim();

/// Builds a real PDF (typed text or blank/image-only pages).
Future<Uint8List> _buildPdf({int pages = 2, bool typed = true}) async {
  final doc = pw.Document();
  for (var i = 0; i < pages; i++) {
    doc.addPage(
      pw.Page(
        pageFormat: PdfPageFormat.a4,
        build: (context) => typed
            ? pw.Center(
                child: pw.Text(
                  '$_typedLine page ${i + 1}',
                  style: const pw.TextStyle(fontSize: 14),
                ),
              )
            : pw.SizedBox(),
      ),
    );
  }
  return doc.save();
}

/// Writes a tiny valid JPEG as the rasterized page; records calls.
PdfPageRenderer _renderer(
  List<int> renderedPages, {
  Set<int> failOn = const {},
  void Function(int pageIndex)? onRender,
  List<double>? dpiLog,
}) {
  return (pdfBytes, pageIndex, outDir, stamp, dpi) async {
    renderedPages.add(pageIndex + 1);
    dpiLog?.add(dpi);
    onRender?.call(pageIndex);
    if (failOn.contains(pageIndex)) {
      throw StateError('simulated render failure');
    }
    final image = img.Image(width: 96, height: 128);
    for (var y = 0; y < 128; y++) {
      for (var x = 0; x < 96; x++) {
        image.setPixelRgb(x, y, 230, 230, 230);
      }
    }
    final file = File(p.join(outDir.path, 'page_${pageIndex + 1}_$stamp.jpg'));
    await file.writeAsBytes(img.encodeJpg(image, quality: 80), flush: true);
    return file.path;
  };
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  late Directory tempDir;
  late ModelManager models;
  late ImagePreprocessor preprocessor;

  setUp(() async {
    tempDir = await Directory.systemTemp.createTemp('azin_pdf_v4_');
    models = ModelManager();
    preprocessor = ImagePreprocessor(tempDirProvider: () async => tempDir);
  });

  tearDown(() async {
    if (await tempDir.exists()) await tempDir.delete(recursive: true);
  });

  Future<String> writePdf(String name, Uint8List bytes) async {
    final dir = Directory(p.join(tempDir.path, 'docs'));
    if (!await dir.exists()) await dir.create(recursive: true);
    final file = File(p.join(dir.path, name));
    await file.writeAsBytes(bytes, flush: true);
    return file.path;
  }

  PdfImportService buildPdfService({
    required _FakeOcr ocr,
    required PdfPageRenderer renderer,
  }) => PdfImportService(
    ocr: ocr,
    tempDirProvider: () async => tempDir,
    pageRenderer: renderer,
  );

  ScanService buildScan({
    required _FakeOcr ocr,
    required PdfImportService pdf,
    required _FakeRemoteAi remote,
    int maxAiPages = 15,
  }) => ScanService(
    ocr: ocr,
    pdf: pdf,
    remoteAi: remote,
    localAi: _FakeLocalAi(models),
    models: models,
    maxAiPages: maxAiPages,
  );

  group('PdfImportService.extractForVision (vision-first)', () {
    test('typed multi-page PDF: every page rasterized, text layer kept as hint, no OCR required', () async {
      final pdfPath = await writePdf(
        'typed3.pdf',
        await _buildPdf(pages: 3, typed: true),
      );
      final ocr = _FakeOcr(models, ready: false, preprocessor: preprocessor);
      final rendered = <int>[];
      final dpis = <double>[];
      final service = buildPdfService(
        ocr: ocr,
        renderer: _renderer(rendered, dpiLog: dpis),
      );
      final result = await service.extractForVision(pdfPath);
      expect(result.pageCount, 3);
      expect(result.processedPages, 3);
      expect(result.truncated, isFalse);
      expect(result.pages, hasLength(3));
      expect(result.pages.map((page) => page.pageNumber), [1, 2, 3]);
      expect(result.imagePaths, hasLength(3));
      expect(rendered, [1, 2, 3]);
      expect(dpis, [200, 200, 200]);
      expect(result.warnings, isEmpty);
      expect(result.pages.every((page) => page.hasImage), isTrue);
      expect(
        result.pages.every(
          (page) => _squash(page.text).contains('Invoice 0231-1405'),
        ),
        isTrue,
      );
      expect(result.textLayer, contains('--- صفحه ۱ ---'));
      expect(result.textLayer, contains('--- صفحه ۳ ---'));
      expect(result.hasTypedText, isTrue);
      // No Tesseract/OCR model involved.
      expect(ocr.isReady, isFalse);
      expect(ocr.recognizeCalls, 0);
      for (final page in result.pages) {
        expect(File(page.imagePath).existsSync(), isTrue);
      }
    });

    test('scanned/image-only multi-page PDF: empty text layer is not an error and no OCR runs', () async {
      final pdfPath = await writePdf(
        'scan2.pdf',
        await _buildPdf(pages: 2, typed: false),
      );
      final ocr = _FakeOcr(models, ready: false, preprocessor: preprocessor);
      final rendered = <int>[];
      final service = buildPdfService(ocr: ocr, renderer: _renderer(rendered));
      final result = await service.extractForVision(pdfPath);
      expect(result.pageCount, 2);
      expect(result.processedPages, 2);
      expect(result.pages, hasLength(2));
      expect(result.imagePaths, hasLength(2));
      expect(result.renderedPages, hasLength(2));
      expect(result.hasTypedText, isFalse);
      expect(result.textLayer, isEmpty);
      expect(result.warnings, isEmpty);
      expect(rendered, [1, 2]);
      expect(ocr.recognizeCalls, 0);
      expect(ocr.isReady, isFalse);
    });

    test('limits pages to maxPages and warns once', () async {
      final pdfPath = await writePdf(
        'pages4.pdf',
        await _buildPdf(pages: 4, typed: true),
      );
      final ocr = _FakeOcr(models, ready: false, preprocessor: preprocessor);
      final rendered = <int>[];
      final service = buildPdfService(ocr: ocr, renderer: _renderer(rendered));
      final result = await service.extractForVision(pdfPath, maxPages: 2);
      expect(result.pageCount, 4);
      expect(result.processedPages, 2);
      expect(result.truncated, isTrue);
      expect(result.pages, hasLength(2));
      expect(rendered, [1, 2]);
      expect(
        result.warnings.where((w) => w.contains('فقط ۲ صفحه اول')),
        hasLength(1),
      );
      expect(result.textLayer, isNot(contains('--- صفحه ۳ ---')));
    });

    test(
      'a page render failure is reported as a warning, never silently dropped',
      () async {
        final pdfPath = await writePdf(
          'failpage.pdf',
          await _buildPdf(pages: 3, typed: true),
        );
        final ocr = _FakeOcr(models, ready: false, preprocessor: preprocessor);
        final rendered = <int>[];
        final service = buildPdfService(
          ocr: ocr,
          renderer: _renderer(rendered, failOn: {1}),
        );
        final result = await service.extractForVision(pdfPath);
        expect(result.processedPages, 3);
        expect(result.pages, hasLength(3));
        expect(result.pages[1].hasImage, isFalse);
        expect(result.pages[1].renderError, 'render_failed');
        expect(result.imagePaths, hasLength(2));
        expect(rendered, [1, 2, 3]);
        expect(result.warnings.any((w) => w.contains('رندر صفحه ۲')), isTrue);
        // Typed text for that page is still available as an optional hint.
        expect(_squash(result.pages[1].text), contains('Invoice 0231-1405'));
      },
    );

    test('cancellation callback stops before the next page', () async {
      final pdfPath = await writePdf(
        'cancel.pdf',
        await _buildPdf(pages: 3, typed: true),
      );
      final ocr = _FakeOcr(models, ready: false, preprocessor: preprocessor);
      final rendered = <int>[];
      var cancelled = false;
      final service = buildPdfService(
        ocr: ocr,
        renderer: _renderer(
          rendered,
          onRender: (pageIndex) {
            if (pageIndex == 0) cancelled = true;
          },
        ),
      );
      await expectLater(
        service.extractForVision(pdfPath, isCancelled: () => cancelled),
        throwsA(
          isA<PdfImportException>().having((e) => e.code, 'code', 'cancelled'),
        ),
      );
      expect(rendered, [1]);
    });

    test(
      'validates missing, non-PDF and corrupt files with plain Persian errors',
      () async {
        final ocr = _FakeOcr(models, ready: false, preprocessor: preprocessor);
        final service = buildPdfService(ocr: ocr, renderer: _renderer([]));

        await expectLater(
          service.extractForVision(p.join(tempDir.path, 'missing.pdf')),
          throwsA(
            isA<PdfImportException>().having(
              (e) => e.code,
              'code',
              'pdf_not_found',
            ),
          ),
        );

        final notPdf = await writePdf(
          'notes.pdf',
          Uint8List.fromList('hello world'.codeUnits),
        );
        await expectLater(
          service.extractForVision(notPdf),
          throwsA(
            isA<PdfImportException>()
                .having((e) => e.code, 'code', 'pdf_invalid')
                .having(
                  (e) => e.message,
                  'message',
                  contains('PDF معتبر نیست'),
                ),
          ),
        );

        final corrupt = await writePdf(
          'corrupt.pdf',
          Uint8List.fromList('%PDF-1.4\nthis is not a real pdf body'.codeUnits),
        );
        await expectLater(
          service.extractForVision(corrupt),
          throwsA(
            isA<PdfImportException>()
                .having((e) => e.code, 'code', 'pdf_corrupt')
                .having(
                  (e) => e.message,
                  'message',
                  contains('خراب یا رمزگذاری‌شده'),
                ),
          ),
        );
        expect(ocr.recognizeCalls, 0);
      },
    );

    test('encrypted PDF produces the plain-language password error', () async {
      final document = sf.PdfDocument();
      document.security.userPassword = 'secret';
      final page = document.pages.add();
      page.graphics.drawString(
        '$_typedLine secret',
        sf.PdfStandardFont(sf.PdfFontFamily.helvetica, 12),
      );
      final bytes = document.saveSync();
      document.dispose();
      final pdfPath = await writePdf('locked.pdf', Uint8List.fromList(bytes));
      final ocr = _FakeOcr(models, ready: false, preprocessor: preprocessor);
      final service = buildPdfService(ocr: ocr, renderer: _renderer([]));
      await expectLater(
        service.extractForVision(pdfPath),
        throwsA(
          isA<PdfImportException>()
              .having(
                (e) => (e.code == 'pdf_encrypted' || e.code == 'pdf_corrupt'),
                'code',
                isTrue,
              )
              .having((e) => e.message, 'message', contains('رمزگذاری')),
        ),
      );
    });
  });

  group('PdfImportService.extract (legacy local path stays intact)', () {
    test(
      'typed PDF is extracted without an OCR model and without rendering',
      () async {
        final pdfPath = await writePdf(
          'legacy_typed.pdf',
          await _buildPdf(pages: 2, typed: true),
        );
        final ocr = _FakeOcr(models, ready: false, preprocessor: preprocessor);
        final rendered = <int>[];
        final service = buildPdfService(
          ocr: ocr,
          renderer: _renderer(rendered),
        );
        final result = await service.extract(pdfPath);
        expect(_squash(result.text), contains('Invoice 0231-1405'));
        expect(result.pageCount, 2);
        expect(result.usedOcr, isFalse);
        expect(result.images, isEmpty);
        expect(rendered, isEmpty);
        expect(ocr.recognizeCalls, 0);
      },
    );

    test('scanned PDF without an OCR model still throws ocr_model_missing in local-only mode', () async {
      final pdfPath = await writePdf(
        'legacy_scan.pdf',
        await _buildPdf(pages: 2, typed: false),
      );
      final ocr = _FakeOcr(models, ready: false, preprocessor: preprocessor);
      final rendered = <int>[];
      final service = buildPdfService(ocr: ocr, renderer: _renderer(rendered));
      await expectLater(
        service.extract(pdfPath),
        throwsA(
          isA<OcrException>().having(
            (e) => e.code,
            'code',
            'ocr_model_missing',
          ),
        ),
      );
    });
  });

  group('ScanService.processPdf vision path', () {
    test('typed multi-page PDF: per-page vision calls carry page numbers and text hints, no OCR', () async {
      final pdfPath = await writePdf(
        'scan_typed.pdf',
        await _buildPdf(pages: 2, typed: true),
      );
      final ocr = _FakeOcr(models, ready: false, preprocessor: preprocessor);
      final pdf = buildPdfService(ocr: ocr, renderer: _renderer([]));
      final remote = _FakeRemoteAi([
        _remotePayload(page: 1, totalPages: 2, quantity: 2),
        _remotePayload(page: 2, totalPages: 2, quantity: 3),
      ]);
      final scan = buildScan(ocr: ocr, pdf: pdf, remote: remote);
      final progress = <ScanProgress>[];
      final outcome = await scan.processPdf(
        pdfPath: pdfPath,
        brands: testBrands(),
        catalogs: testCatalogs(),
        selectedBrandId: 'iran-ettehad',
        remoteAiEnabled: true,
        model: 'deepseek-v4.1-flash',
        onProgress: progress.add,
      );
      expect(remote.calls, hasLength(2));
      expect(remote.calls[0].page, 1);
      expect(remote.calls[0].totalPages, 2);
      expect(remote.calls[1].page, 2);
      expect(remote.calls[1].totalPages, 2);
      expect(remote.calls[0].model, 'deepseek-v4.1-flash');
      expect(_squash(remote.calls[0].ocrText), contains('Invoice 0231-1405'));
      expect(_squash(remote.calls[1].ocrText), contains('page 2'));
      expect(ocr.recognizeCalls, 0);
      expect(outcome.usedAi, isTrue);
      expect(outcome.aiEngine, 'remote-ai');
      expect(outcome.ocrEngine, 'remote-vision');
      expect(outcome.result.items, hasLength(2));
      expect(outcome.result.items.map((item) => item.page), [1, 2]);
      expect(outcome.result.items.map((item) => item.quantity), [2, 3]);
      expect(_squash(outcome.rawText), contains('Invoice 0231-1405'));
      expect(outcome.source, 'pdf');
      expect(outcome.pageCount, 2);
      expect(outcome.completedPages, 2);
      expect(outcome.failedPages, isEmpty);
      expect(outcome.originalImagePaths, hasLength(2));
      expect(outcome.processedImagePaths, hasLength(2));
      expect(outcome.inputPaths, [pdfPath]);
      expect(outcome.sourcePdfPath, pdfPath);
      expect(outcome.result.totalPages, 2);
      expect(outcome.usedModel, 'deepseek-v4.1-flash');
      expect(
        progress.any(
          (pr) => pr.message.contains('تحلیل صفحه ۲ از ۲') && pr.page == 2,
        ),
        isTrue,
      );
    });

    test('scanned multi-page PDF works through vision with no text layer and no OCR model', () async {
      final pdfPath = await writePdf(
        'scan_scanned.pdf',
        await _buildPdf(pages: 2, typed: false),
      );
      final ocr = _FakeOcr(models, ready: false, preprocessor: preprocessor);
      final pdf = buildPdfService(ocr: ocr, renderer: _renderer([]));
      final remote = _FakeRemoteAi([
        _remotePayload(page: 1, totalPages: 2, quantity: 2),
        _remotePayload(page: 2, totalPages: 2, quantity: 3),
      ]);
      final scan = buildScan(ocr: ocr, pdf: pdf, remote: remote);
      final outcome = await scan.processPdf(
        pdfPath: pdfPath,
        brands: testBrands(),
        catalogs: testCatalogs(),
        selectedBrandId: 'iran-ettehad',
        remoteAiEnabled: true,
      );
      expect(remote.calls, hasLength(2));
      expect(remote.calls[0].ocrText, isEmpty);
      expect(remote.calls[1].ocrText, isEmpty);
      expect(ocr.recognizeCalls, 0);
      expect(ocr.isReady, isFalse);
      expect(outcome.usedAi, isTrue);
      expect(outcome.rawText, isEmpty);
      expect(outcome.result.items, hasLength(2));
      expect(outcome.result.items.map((item) => item.page), [1, 2]);
      expect(outcome.pageCount, 2);
      expect(outcome.originalImagePaths, hasLength(2));
    });

    test('maxAiPages limits the pages sent (default 15, override respected) and warns', () async {
      final pdfPath = await writePdf(
        'scan_limit.pdf',
        await _buildPdf(pages: 3, typed: true),
      );
      final ocr = _FakeOcr(models, ready: false, preprocessor: preprocessor);
      final pdf = buildPdfService(ocr: ocr, renderer: _renderer([]));
      final remote = _FakeRemoteAi([
        _remotePayload(page: 1, totalPages: 2, quantity: 2),
        _remotePayload(page: 2, totalPages: 2, quantity: 3),
      ]);
      final scan = buildScan(ocr: ocr, pdf: pdf, remote: remote);
      expect(ScanService.defaultMaxAiPages, 15);
      expect(scan.maxAiPages, 15);
      final outcome = await scan.processPdf(
        pdfPath: pdfPath,
        brands: testBrands(),
        catalogs: testCatalogs(),
        selectedBrandId: 'iran-ettehad',
        remoteAiEnabled: true,
        maxAiPages: 2,
      );
      expect(remote.calls, hasLength(2));
      expect(outcome.pageCount, 2);
      expect(outcome.originalImagePaths, hasLength(2));
      expect(outcome.warnings.any((w) => w.contains('فقط ۲ صفحه اول')), isTrue);
    });

    test('remote failure on a typed PDF falls back to typed-text parsing without OCR', () async {
      final pdfPath = await writePdf(
        'scan_fail_typed.pdf',
        await _buildPdf(pages: 2, typed: true),
      );
      final ocr = _FakeOcr(models, ready: false, preprocessor: preprocessor);
      final pdf = buildPdfService(ocr: ocr, renderer: _renderer([]));
      final remote = _FakeRemoteAi([
        AiException(
          'سرویس هوش مصنوعی آنلاین در دسترس نیست.',
          code: 'remote_ai_upstream_error',
          unavailable: true,
          attempts: const [
            {
              'model': 'deepseek-v4.1-flash',
              'status': 'http_error',
              'http_status': 500,
              'latency_ms': 600,
              'error': 'http_500',
              'length_retry': false,
            },
          ],
        ),
        AiException(
          'سرویس هوش مصنوعی آنلاین در دسترس نیست.',
          code: 'remote_ai_upstream_error',
          unavailable: true,
        ),
      ]);
      final scan = buildScan(ocr: ocr, pdf: pdf, remote: remote);
      final outcome = await scan.processPdf(
        pdfPath: pdfPath,
        brands: testBrands(),
        catalogs: testCatalogs(),
        selectedBrandId: 'iran-ettehad',
        remoteAiEnabled: true,
        model: 'deepseek-v4.1-flash',
      );
      expect(remote.calls, hasLength(2));
      expect(ocr.recognizeCalls, 0);
      expect(outcome.usedAi, isFalse);
      expect(outcome.aiAttempted, isTrue);
      expect(outcome.fallbackUsed, isTrue);
      expect(outcome.requestedModel, 'deepseek-v4.1-flash');
      expect(outcome.ocrEngine, 'pdf-text');
      expect(
        outcome.warnings.any((w) => w.contains('از پردازش محلی PDF')),
        isTrue,
      );
      expect(
        outcome.warnings.any(
          (w) => w.contains('سرویس هوش مصنوعی آنلاین در دسترس نیست'),
        ),
        isTrue,
      );
      expect(outcome.gatewayAttempts, hasLength(1));
      expect(_squash(outcome.rawText), contains('Invoice 0231-1405'));
      expect(outcome.result.needsReview, isTrue);
    });

    test('remote failure on a scanned PDF with no OCR model throws ScanException with install guidance', () async {
      final pdfPath = await writePdf(
        'scan_fail_scanned.pdf',
        await _buildPdf(pages: 2, typed: false),
      );
      final ocr = _FakeOcr(models, ready: false, preprocessor: preprocessor);
      final pdf = buildPdfService(ocr: ocr, renderer: _renderer([]));
      final remote = _FakeRemoteAi([
        AiException(
          'سرویس هوش مصنوعی آنلاین در دسترس نیست.',
          code: 'remote_ai_upstream_error',
          unavailable: true,
        ),
      ]);
      final scan = buildScan(ocr: ocr, pdf: pdf, remote: remote);
      ScanException? caught;
      try {
        await scan.processPdf(
          pdfPath: pdfPath,
          brands: testBrands(),
          catalogs: testCatalogs(),
          selectedBrandId: 'iran-ettehad',
          remoteAiEnabled: true,
        );
      } on ScanException catch (error) {
        caught = error;
      } on OcrException catch (error) {
        fail('expected ScanException, got OcrException(${error.code})');
      }
      expect(caught, isNotNull);
      expect(caught!.message, contains('مدل OCR'));
      expect(caught.message, contains('مدل‌ها'));
      expect(caught.message, isNot(contains('ocr_model_missing')));
      // Both pages of the scanned PDF were attempted (the error is not fatal).
      expect(remote.calls, hasLength(2));
    });

    test('all pages failing to render: typed text still processed locally; scanned PDF errors clearly', () async {
      final typedPath = await writePdf(
        'norender_typed.pdf',
        await _buildPdf(pages: 2, typed: true),
      );
      final ocr = _FakeOcr(models, ready: false, preprocessor: preprocessor);
      final remote = _FakeRemoteAi(const []);
      final pdfTyped = buildPdfService(
        ocr: ocr,
        renderer: _renderer([], failOn: {0, 1}),
      );
      final scanTyped = buildScan(ocr: ocr, pdf: pdfTyped, remote: remote);
      final outcome = await scanTyped.processPdf(
        pdfPath: typedPath,
        brands: testBrands(),
        catalogs: testCatalogs(),
        selectedBrandId: 'iran-ettehad',
        remoteAiEnabled: true,
      );
      expect(remote.calls, isEmpty);
      expect(ocr.recognizeCalls, 0);
      expect(outcome.usedAi, isFalse);
      expect(outcome.ocrEngine, 'pdf-text');
      expect(_squash(outcome.rawText), contains('Invoice 0231-1405'));
      expect(outcome.warnings.any((w) => w.contains('رندر صفحه ۱')), isTrue);
      expect(outcome.warnings.any((w) => w.contains('متن تایپ‌شده')), isTrue);
      expect(outcome.result.needsReview, isTrue);
      expect(outcome.inputPaths, [typedPath]);

      final scannedPath = await writePdf(
        'norender_scan.pdf',
        await _buildPdf(pages: 2, typed: false),
      );
      final pdfScanned = buildPdfService(
        ocr: ocr,
        renderer: _renderer([], failOn: {0, 1}),
      );
      final scanScanned = buildScan(ocr: ocr, pdf: pdfScanned, remote: remote);
      await expectLater(
        scanScanned.processPdf(
          pdfPath: scannedPath,
          brands: testBrands(),
          catalogs: testCatalogs(),
          selectedBrandId: 'iran-ettehad',
          remoteAiEnabled: true,
        ),
        throwsA(
          isA<PdfImportException>().having(
            (e) => e.code,
            'code',
            'pdf_render_failed',
          ),
        ),
      );
    });

    test(
      'cancellation during PDF rendering stops before any gateway call',
      () async {
        final pdfPath = await writePdf(
          'scan_cancel.pdf',
          await _buildPdf(pages: 3, typed: true),
        );
        final ocr = _FakeOcr(models, ready: false, preprocessor: preprocessor);
        final token = ScanCancelToken();
        final remote = _FakeRemoteAi(const []);
        final pdf = buildPdfService(
          ocr: ocr,
          renderer: _renderer(
            [],
            onRender: (pageIndex) {
              if (pageIndex == 0) token.cancel();
            },
          ),
        );
        final scan = buildScan(ocr: ocr, pdf: pdf, remote: remote);
        await expectLater(
          scan.processPdf(
            pdfPath: pdfPath,
            brands: testBrands(),
            catalogs: testCatalogs(),
            selectedBrandId: 'iran-ettehad',
            remoteAiEnabled: true,
            cancelToken: token,
          ),
          throwsA(isA<ScanCancelledException>()),
        );
        expect(remote.calls, isEmpty);

        // Pre-cancelled token never opens/renders the PDF at all.
        final rendered = <int>[];
        final pdf2 = buildPdfService(ocr: ocr, renderer: _renderer(rendered));
        final scan2 = buildScan(ocr: ocr, pdf: pdf2, remote: remote);
        final preCancelled = ScanCancelToken()..cancel();
        await expectLater(
          scan2.processPdf(
            pdfPath: pdfPath,
            brands: testBrands(),
            catalogs: testCatalogs(),
            selectedBrandId: 'iran-ettehad',
            remoteAiEnabled: true,
            cancelToken: preCancelled,
          ),
          throwsA(isA<ScanCancelledException>()),
        );
        expect(rendered, isEmpty);
        expect(remote.calls, isEmpty);
      },
    );
  });
}
