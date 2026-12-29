import 'dart:convert';
import 'dart:io';

import 'package:azin_proforma/core/api/api_client.dart';
import 'package:azin_proforma/core/services/ai_service.dart';
import 'package:azin_proforma/core/services/invoice_parser.dart';
import 'package:azin_proforma/core/services/model_manager.dart';
import 'package:azin_proforma/core/services/ocr_service.dart';
import 'package:azin_proforma/core/services/pdf_import_service.dart';
import 'package:azin_proforma/core/services/scan_service.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';

import 'helpers.dart';

Map<String, dynamic> _aiPayload() => {
  'seller_name': 'بازرگانی آذین',
  'customer_name': 'شرکت تست',
  'invoice_number': '0231-1405',
  'date': '1405/02/22',
  'currency': 'IRT',
  'brand': 'آذین',
  'page': 1,
  'total_pages': 1,
  'items': [
    {
      'description': 'زانویی ۹۰ درجه ۶ اینچ',
      'raw_name': 'زانویی ۹۰ درجه ۶ اینچ',
      'product_code': 'NZ-EL-906',
      'brand': 'آذین',
      'size': '۶ اینچ',
      'quantity': 2,
      'unit': 'عدد',
      'unit_price': 2650000,
      'total': 5300000,
      'needs_review': true,
      'confidence': 0.9,
      'page': 1,
      'row': 1,
    },
  ],
  'subtotal': 5300000,
  'total': 5300000,
  'payable': 5300000,
  'warnings': ['هشدار آزمایشی از سرور'],
  'confidence': 0.82,
};

class _FakeOcr extends OcrService {
  _FakeOcr(ModelManager models, {required this.ready}) : super(models: models);
  final bool ready;
  int recognizeCalls = 0;
  int prepareCalls = 0;

  @override
  bool get isReady => ready;

  @override
  Future<PreparedImage> prepareForAi(String sourcePath) async {
    prepareCalls++;
    return PreparedImage(ocrPath: sourcePath, aiPath: sourcePath);
  }

  @override
  Future<OcrReading> recognizeImage(
    String sourcePath, {
    String tag = 'invoice',
  }) async {
    recognizeCalls++;
    return OcrReading(
      text: 'زانویی ۹۰ درجه ۶ اینچ تعداد ۲ عدد قیمت واحد ۲۶۵۰۰۰۰',
      quality: OcrQuality.evaluate('زانویی ۹۰ درجه ۶ اینچ تعداد ۲ عدد'),
      durationMs: 5,
      engine: 'tesseract',
      aiImagePath: '$sourcePath.ai.jpg',
      ocrImagePath: '$sourcePath.ocr.jpg',
    );
  }
}

class _FakeRemoteAi extends RemoteAiService {
  _FakeRemoteAi()
    : super(
        api: AzinApi(baseUrl: 'https://example.test/wp-json/azin/v1'),
        tokenProvider: () => 'test-token',
      );

  int calls = 0;
  String? lastImage;
  String lastOcr = '';
  String? lastModel;
  int? lastPage;
  int? lastTotalPages;
  bool? lastVerify;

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
    calls++;
    lastImage = imagePath;
    lastOcr = ocrText;
    lastModel = model;
    lastPage = page;
    lastTotalPages = totalPages;
    lastVerify = verify;
    // Emulate the V4 gateway envelope (metadata keys are what the service
    // maps into ScanOutcome/history; the raw payload stays clean).
    return {
      ..._aiPayload(),
      '_model': 'glm-5.4',
      '_requested_model': model ?? 'deepseek-v4.1-flash',
      '_provider': 'opencode_go',
      '_latency_ms': 1234,
      '_raw_output': '{"items":[]}',
      '_gateway': {
        'requested_model': model ?? 'deepseek-v4.1-flash',
        'used_model': 'glm-5.4',
        'fallback_used': false,
        'attempts': [
          {
            'model': model ?? 'deepseek-v4.1-flash',
            'status': 'ok',
            'http_status': 200,
            'latency_ms': 1234,
            'error': null,
            'length_retry': false,
          },
        ],
        'verification': {
          'status': 'not_needed',
          'model': null,
          'latency_ms': 0,
          'mismatches': [],
        },
      },
      '_verification': {
        'status': 'not_needed',
        'model': null,
        'latency_ms': 0,
        'mismatches': [],
      },
    };
  }
}

void main() {
  group('RemoteAiService', () {
    late Directory tempDir;
    late File image;

    setUp(() async {
      tempDir = await Directory.systemTemp.createTemp('azin_ai_test_');
      image = File('${tempDir.path}/scan.jpg');
      await image.writeAsBytes([0xFF, 0xD8, 0xFF, 0xD9]);
    });

    tearDown(() async {
      if (await tempDir.exists()) await tempDir.delete(recursive: true);
    });

    test(
      'uploads the image bytes with OCR text and maps server metadata',
      () async {
        late Map<String, dynamic> sent;
        late Map<String, String> headers;
        final api = AzinApi(
          baseUrl: 'https://example.test/wp-json/azin/v1',
          client: MockClient((request) async {
            sent = jsonDecode(request.body) as Map<String, dynamic>;
            headers = request.headers;
            return http.Response(
              jsonEncode({
                'engine': 'remote',
                'provider': 'opencode_go',
                'model': 'glm-5.4',
                'latency_ms': 1234,
                'result': _aiPayload(),
              }),
              200,
              headers: {'content-type': 'application/json; charset=utf-8'},
            );
          }),
        );
        final service = RemoteAiService(
          api: api,
          tokenProvider: () => 'secret-app-token',
        );
        final result = await service.extract(
          imagePath: image.path,
          ocrText: 'متن OCR',
          hint: 'پیش‌فاکتور',
        );
        expect(sent['image_base64'], base64Encode([0xFF, 0xD8, 0xFF, 0xD9]));
        expect(sent['mime'], 'image/jpeg');
        expect(sent['ocr_text'], 'متن OCR');
        expect(sent['hint'], 'پیش‌فاکتور');
        expect(headers['Authorization'], 'Bearer secret-app-token');
        expect(result['_model'], 'glm-5.4');
        expect(result['_provider'], 'opencode_go');
        expect(result['items'], isA<List>());
        expect(result['items'][0]['product_code'], 'NZ-EL-906');
      },
    );

    test('maps a 503 not-configured answer to unavailable', () async {
      final api = AzinApi(
        baseUrl: 'https://example.test/wp-json/azin/v1',
        client: MockClient(
          (_) async => http.Response(
            jsonEncode({
              'code': 'azin_ai_not_configured',
              'message': 'not configured',
            }),
            503,
            headers: {'content-type': 'application/json'},
          ),
        ),
      );
      final service = RemoteAiService(api: api, tokenProvider: () => 'token');
      await expectLater(
        service.extract(imagePath: image.path),
        throwsA(
          isA<AiException>()
              .having((e) => e.code, 'code', 'ai_not_configured')
              .having((e) => e.unavailable, 'unavailable', true),
        ),
      );
    });
  });

  group('AI JSON mapping', () {
    test('preserves product code, warnings, payable and review flags', () {
      final parser = InvoiceTextParser(
        brands: testBrands(),
        catalogs: testCatalogs(),
      );
      final parsed = _aiPayload()
        ..remove('total')
        ..['confidence'] = 0.82;
      final result = parser.fromAiJson(
        parsed,
        engine: 'remote-ai',
        preferredBrandId: 'azin',
      );
      expect(result.items, hasLength(1));
      expect(result.items.first.productCode, 'NZ-EL-906');
      expect(result.items.first.needsReview, isTrue);
      expect(result.warnings, contains('هشدار آزمایشی از سرور'));
      expect(result.extractedTotal, 5300000);
    });
  });

  group('ScanService remote vision path', () {
    late ModelManager models;
    late _FakeRemoteAi remote;

    setUp(() {
      models = ModelManager();
      remote = _FakeRemoteAi();
    });

    test(
      'uses the server API for image input when remote AI is enabled',
      () async {
        final ocr = _FakeOcr(models, ready: false);
        final scan = ScanService(
          ocr: ocr,
          pdf: PdfImportService(ocr: ocr),
          remoteAi: remote,
          localAi: LocalAiService(models: models),
          models: models,
        );
        final outcome = await scan.processImages(
          imagePaths: ['/tmp/photo.jpg'],
          brands: testBrands(),
          catalogs: testCatalogs(),
          selectedBrandId: 'azin',
          remoteAiEnabled: true,
        );
        expect(ocr.recognizeCalls, 0);
        expect(ocr.prepareCalls, 1);
        expect(remote.calls, 1);
        expect(remote.lastImage, '/tmp/photo.jpg');
        expect(outcome.usedAi, isTrue);
        expect(outcome.aiEngine, 'remote-ai');
        expect(outcome.result.items, hasLength(1));
        expect(outcome.result.items.first.productCode, 'NZ-EL-906');
        expect(outcome.warnings, contains('هشدار آزمایشی از سرور'));
      },
    );

    test(
      'skips local OCR entirely when remote vision is enabled, even if the OCR model is installed',
      () async {
        final ocr = _FakeOcr(models, ready: true);
        final scan = ScanService(
          ocr: ocr,
          pdf: PdfImportService(ocr: ocr),
          remoteAi: remote,
          localAi: LocalAiService(models: models),
          models: models,
        );
        final outcome = await scan.processImages(
          imagePaths: ['/tmp/photo.jpg'],
          brands: testBrands(),
          catalogs: testCatalogs(),
          selectedBrandId: 'azin',
          remoteAiEnabled: true,
        );
        // V4 contract: remote vision is the primary path; Tesseract must not
        // run first (or at all) while the gateway is enabled.
        expect(ocr.recognizeCalls, 0);
        expect(ocr.prepareCalls, 1);
        expect(remote.calls, 1);
        expect(remote.lastOcr, isEmpty);
        expect(remote.lastPage, 1);
        expect(remote.lastTotalPages, 1);
        expect(outcome.usedAi, isTrue);
        expect(outcome.aiEngine, 'remote-ai');
        expect(outcome.result.items, hasLength(1));
        expect(outcome.requestedModel, 'deepseek-v4.1-flash');
        expect(outcome.usedModel, 'glm-5.4');
      },
    );

    test(
      'fails clearly when neither local OCR nor remote AI is available',
      () async {
        final ocr = _FakeOcr(models, ready: false);
        final scan = ScanService(
          ocr: ocr,
          pdf: PdfImportService(ocr: ocr),
          remoteAi: remote,
          localAi: LocalAiService(models: models),
          models: models,
        );
        await expectLater(
          scan.processImages(
            imagePaths: ['/tmp/photo.jpg'],
            brands: testBrands(),
            catalogs: testCatalogs(),
            selectedBrandId: 'azin',
            remoteAiEnabled: false,
          ),
          throwsA(
            isA<OcrException>().having(
              (e) => e.code,
              'code',
              'ocr_model_missing',
            ),
          ),
        );
        expect(remote.calls, 0);
      },
    );
  });
}
