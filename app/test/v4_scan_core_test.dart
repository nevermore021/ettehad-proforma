import 'dart:convert';
import 'dart:io';

import 'package:azin_proforma/core/api/api_client.dart';
import 'package:azin_proforma/core/models/models.dart';
import 'package:azin_proforma/core/services/ai_service.dart';
import 'package:azin_proforma/core/services/invoice_parser.dart';
import 'package:azin_proforma/core/services/model_manager.dart';
import 'package:azin_proforma/core/services/ocr_service.dart';
import 'package:azin_proforma/core/services/pdf_import_service.dart';
import 'package:azin_proforma/core/services/scan_diff.dart';
import 'package:azin_proforma/core/services/scan_service.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:image/image.dart' as img;

import 'helpers.dart';

// ---------------------------------------------------------------------------
// Fixtures / fakes
// ---------------------------------------------------------------------------

Map<String, dynamic> _item({
  String description = 'زانویی ۹۰ درجه',
  String size = '6',
  String spec = 'درزدار سنگین',
  String productCode = '',
  Object? quantity = 2,
  Object? unitPrice = 1460000,
  Object? unit = 'عدد',
  bool needsReview = false,
  Object? total,
  Object? confidence = 0.9,
  Object? page,
  Object? row,
  Object? bbox,
  Object? discount,
  Object? tax,
}) => {
  'description': description,
  'product_code': productCode,
  'size': size,
  'spec': spec,
  'quantity': quantity,
  'unit': unit,
  'unit_price': unitPrice,
  if (total != null) 'total': total,
  'needs_review': needsReview,
  if (confidence != null) 'confidence': confidence,
  if (page != null) 'page': page,
  if (row != null) 'row': row,
  if (bbox != null) 'bbox': bbox,
  if (discount != null) 'discount': discount,
  if (tax != null) 'tax': tax,
};

Map<String, dynamic> _result({
  List<Map<String, dynamic>>? items,
  String? sellerName = 'بازرگانی آذین',
  String? customerName = 'شرکت تست',
  String? currency = 'IRT',
  String? invoiceNumber = 'AI-1405-1',
  String? date = '1405/02/22',
  Object? confidence = 0.9,
  List<String> warnings = const [],
  Object? verification,
  int? page,
  int? totalPages,
  bool? needsReview,
}) => {
  'seller_name': sellerName,
  'seller_phone': '02155555555',
  'seller_address': 'تهران',
  'customer_name': customerName,
  'customer_phone': '09121234567',
  'customer_address': 'تهران',
  'invoice_number': invoiceNumber,
  'date': date,
  'currency': currency,
  'items': items ?? [_item()],
  'warnings': warnings,
  'confidence': confidence,
  if (verification != null) 'verification': verification,
  if (page != null) 'page': page,
  if (totalPages != null) 'total_pages': totalPages,
  if (needsReview != null) 'needs_review': needsReview,
};

/// Emulates what [RemoteAiService.extract] returns: the normalized result plus
/// `_`-prefixed metadata (mirrors the V4 gateway envelope).
Map<String, dynamic> _remotePayload({
  Map<String, dynamic>? result,
  String model = 'deepseek-v4.1-flash',
  String requested = 'deepseek-v4.1-flash',
  String? provider = 'opencode_go',
  bool fallbackUsed = false,
  String rawOutput = '{"items":[]}',
  bool rawOutputTruncated = false,
  String verificationStatus = 'not_needed',
  List<Map<String, dynamic>> mismatches = const [],
  List<Map<String, dynamic>>? attempts,
  int page = 1,
  int totalPages = 1,
  List<String> extraWarnings = const [],
}) {
  final verification = {
    'status': verificationStatus,
    'model': verificationStatus == 'not_needed' ? null : 'glm-5.4',
    'latency_ms': 300,
    'mismatches': mismatches,
  };
  final gateway = {
    'requested_model': requested,
    'used_model': model,
    'fallback_used': fallbackUsed,
    'attempts':
        attempts ??
        [
          {
            'model': requested,
            'status': fallbackUsed ? 'http_error' : 'ok',
            'http_status': fallbackUsed ? 500 : 200,
            'latency_ms': 120,
            'error': fallbackUsed ? 'http_500' : null,
            'length_retry': false,
          },
          if (fallbackUsed)
            {
              'model': model,
              'status': 'ok',
              'http_status': 200,
              'latency_ms': 250,
              'error': null,
              'length_retry': false,
            },
        ],
    'verification': verification,
  };
  final payload = Map<String, dynamic>.from(
    result ??
        _result(page: page, totalPages: totalPages, warnings: extraWarnings),
  );
  payload['page'] = page;
  payload['total_pages'] = totalPages;
  payload['_model'] = model;
  payload['_requested_model'] = requested;
  if (provider != null) payload['_provider'] = provider;
  payload['_latency_ms'] = 150;
  payload['_gateway'] = gateway;
  payload['_verification'] = verification;
  payload['verification'] = verification;
  payload['_raw_output'] = rawOutput;
  payload['_raw_output_truncated'] = rawOutputTruncated;
  return payload;
}

Map<String, dynamic> _envelope({
  String model = 'deepseek-v4.1-flash',
  String? requestedModel,
  String provider = 'opencode_go',
  int latencyMs = 1234,
  String rawOutput = '{"items":[]}',
  bool rawOutputTruncated = false,
  Map<String, dynamic>? result,
  Map<String, dynamic>? verification,
  bool fallbackUsed = false,
}) {
  final verificationMap =
      verification ??
      {
        'status': 'not_needed',
        'model': null,
        'latency_ms': 0,
        'mismatches': <dynamic>[],
      };
  return {
    'engine': 'remote',
    'provider': provider,
    'model': model,
    'requested_model': requestedModel ?? model,
    'latency_ms': latencyMs,
    'usage': {
      'prompt_tokens': 100,
      'completion_tokens': 50,
      'total_tokens': 150,
    },
    'raw_output': rawOutput,
    'raw_output_truncated': rawOutputTruncated,
    'gateway': {
      'requested_model': requestedModel ?? model,
      'used_model': model,
      'fallback_used': fallbackUsed,
      'attempts': [
        {
          'model': requestedModel ?? model,
          'status': fallbackUsed ? 'http_error' : 'ok',
          'http_status': fallbackUsed ? 500 : 200,
          'latency_ms': 300,
          'error': fallbackUsed ? 'http_500' : null,
          'length_retry': false,
        },
        if (fallbackUsed)
          {
            'model': model,
            'status': 'ok',
            'http_status': 200,
            'latency_ms': 600,
            'error': null,
            'length_retry': false,
          },
      ],
      'verification': verificationMap,
    },
    'result': {
      ...(result ??
          _result(verification: verificationMap, page: 1, totalPages: 1)),
      'verification': verificationMap,
    },
  };
}

class _RemoteCall {
  _RemoteCall(
    this.imagePath,
    this.ocrText,
    this.hint,
    this.model,
    this.page,
    this.totalPages,
    this.verify,
  );
  final String? imagePath;
  final String ocrText;
  final String hint;
  final String? model;
  final int? page;
  final int? totalPages;
  final bool? verify;
}

/// Scripted fake gateway. Each script entry is either a payload map or an
/// [AiException] to throw; an optional [onCall] hook can cancel tokens etc.
class _FakeRemoteAi extends RemoteAiService {
  _FakeRemoteAi(this.script)
    : super(
        api: AzinApi(baseUrl: 'https://example.test/wp-json/azin/v1'),
        tokenProvider: () => 'test-token',
      );

  final List<Object> script;
  final List<_RemoteCall> calls = [];
  Future<void> Function(int index, _RemoteCall call)? onCall;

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
    final call = _RemoteCall(
      imagePath,
      ocrText,
      hint,
      model,
      page,
      totalPages,
      verify,
    );
    calls.add(call);
    final index = calls.length - 1;
    if (onCall != null) await onCall!(index, call);
    final entry = index < script.length ? script[index] : script.last;
    if (entry is AiException) throw entry;
    return Map<String, dynamic>.from(entry as Map);
  }
}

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
    this.text = 'زانویی ۹۰ درجه تعداد ۲ عدد قیمت واحد ۱۴۶۰۰۰۰',
    required ImagePreprocessor preprocessor,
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

  @override
  Future<OcrReading> recognizeImage(
    String sourcePath, {
    String tag = 'invoice',
  }) async {
    recognizeCalls++;
    final quality = OcrQuality.evaluate(text);
    return OcrReading(
      text: text,
      quality: quality,
      durationMs: 5,
      engine: 'tesseract',
      aiImagePath: '$sourcePath.ai.jpg',
      ocrImagePath: '$sourcePath.ocr.jpg',
      warnings: const [],
    );
  }
}

class _FakeLocalAi extends LocalAiService {
  _FakeLocalAi(ModelManager models, {required this.available, this.payload})
    : super(models: models);

  final bool available;
  final Map<String, dynamic>? payload;
  int calls = 0;

  @override
  bool get isAvailable => available;

  @override
  Future<Map<String, dynamic>> extract({
    String? imagePath,
    String ocrText = '',
    String hint = '',
  }) async {
    calls++;
    return Map<String, dynamic>.from(
      payload ?? {..._result(page: 1, totalPages: 1), '_model': 'gemma-4-e2b'},
    );
  }
}

/// Writes a tiny valid JPEG for image/PDF fixtures.
Future<String> _writeImage(
  Directory dir,
  String name, {
  int width = 64,
  int height = 48,
}) async {
  final image = img.Image(width: width, height: height);
  for (var y = 0; y < height; y++) {
    for (var x = 0; x < width; x++) {
      image.setPixelRgb(
        x,
        y,
        x < width ~/ 2 ? 220 : 30,
        60,
        x < width ~/ 2 ? 40 : 200,
      );
    }
  }
  final file = File('${dir.path}/$name');
  await file.writeAsBytes(img.encodeJpg(image, quality: 80), flush: true);
  return file.path;
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  group('RemoteAiService V4 gateway client', () {
    late Directory tempDir;
    late File image;

    setUp(() async {
      tempDir = await Directory.systemTemp.createTemp('azin_ai_v4_');
      image = File('${tempDir.path}/scan.jpg');
      await image.writeAsBytes([0xFF, 0xD8, 0xFF, 0xD9]);
    });

    tearDown(() async {
      if (await tempDir.exists()) await tempDir.delete(recursive: true);
    });

    test(
      'sends model/page/total_pages/verify and maps all V4 metadata',
      () async {
        late Map<String, dynamic> sent;
        late Map<String, String> headers;
        final api = AzinApi(
          baseUrl: 'https://example.test/wp-json/azin/v1',
          client: MockClient((request) async {
            sent = jsonDecode(request.body) as Map<String, dynamic>;
            headers = request.headers;
            return http.Response(
              jsonEncode(
                _envelope(
                  model: 'gemini-4-argon',
                  requestedModel: 'deepseek-v4.1-flash',
                  latencyMs: 4321,
                  rawOutput: '{"raw":"output"}',
                  fallbackUsed: true,
                  verification: {
                    'status': 'agreed',
                    'model': 'glm-5.4',
                    'latency_ms': 800,
                    'mismatches': <dynamic>[],
                  },
                ),
              ),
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
          ocrText: 'متن',
          hint: 'پیش‌فاکتور',
          model: 'deepseek-v4.1-flash',
          page: 2,
          totalPages: 3,
          verify: true,
        );
        expect(sent['image_base64'], base64Encode([0xFF, 0xD8, 0xFF, 0xD9]));
        expect(sent['mime'], 'image/jpeg');
        expect(sent['ocr_text'], 'متن');
        expect(sent['hint'], 'پیش‌فاکتور');
        expect(sent['model'], 'deepseek-v4.1-flash');
        expect(sent['page'], 2);
        expect(sent['total_pages'], 3);
        expect(sent['verify'], isTrue);
        expect(headers['Authorization'], 'Bearer secret-app-token');
        // The server key is never part of the request body or app metadata.
        expect(jsonEncode(sent).contains('secret'), isFalse);

        expect(result['_model'], 'gemini-4-argon');
        expect(result['_requested_model'], 'deepseek-v4.1-flash');
        expect(result['_provider'], 'opencode_go');
        expect(result['_latency_ms'], 4321);
        expect(result['_raw_output'], '{"raw":"output"}');
        expect(result['_raw_output_truncated'], isFalse);
        final gateway = result['_gateway'] as Map<String, dynamic>;
        expect(gateway['fallback_used'], isTrue);
        expect((gateway['attempts'] as List), hasLength(2));
        expect((gateway['attempts'] as List).first['error'], 'http_500');
        expect(result['_verification']['status'], 'agreed');
        expect(result['verification']['status'], 'agreed');
        expect(result['items'], isA<List>());
        expect(result['items'][0]['description'], 'زانویی ۹۰ درجه');
      },
    );

    test('omits optional request fields when not provided and sends verify=false explicitly', () async {
      final bodies = <Map<String, dynamic>>[];
      final api = AzinApi(
        baseUrl: 'https://example.test/wp-json/azin/v1',
        client: MockClient((request) async {
          bodies.add(jsonDecode(request.body) as Map<String, dynamic>);
          return http.Response(
            jsonEncode(_envelope()),
            200,
            headers: {'content-type': 'application/json'},
          );
        }),
      );
      final service = RemoteAiService(api: api, tokenProvider: () => 'token');

      await service.extract(ocrText: 'فقط متن');
      expect(bodies.last.keys, isNot(contains('model')));
      expect(bodies.last.keys, isNot(contains('page')));
      expect(bodies.last.keys, isNot(contains('total_pages')));
      expect(bodies.last.keys, isNot(contains('verify')));
      expect(bodies.last.keys, isNot(contains('image_base64')));
      expect(bodies.last['ocr_text'], 'فقط متن');

      await service.extract(
        imagePath: image.path,
        page: 1,
        totalPages: 1,
        verify: false,
      );
      expect(bodies.last['verify'], isFalse);
      expect(bodies.last['page'], 1);
      expect(bodies.last['total_pages'], 1);
      expect(bodies.last['image_base64'], isNotNull);
      // Falls back to the server's used/requested model when none was passed.
      expect(bodies.last.keys, isNot(contains('model')));
    });

    test('maps 502 with gateway.attempts to a safe AiException (no secrets/upstream bodies)', () async {
      final api = AzinApi(
        baseUrl: 'https://example.test/wp-json/azin/v1',
        client: MockClient(
          (_) async => http.Response(
            jsonEncode({
              'code': 'azin_ai_upstream_error',
              'message': 'سرویس هوش مصنوعی آنلاین با خطا مواجه شد. لطفاً دوباره تلاش کنید.',
              'data': {
                'status': 502,
                'gateway': {
                  'requested_model': 'deepseek-v4.1-flash',
                  'used_model': null,
                  'fallback_used': false,
                  'attempts': [
                    {
                      'model': 'deepseek-v4.1-flash',
                      'status': 'http_error',
                      'http_status': 500,
                      'latency_ms': 800,
                      'error': 'http_500',
                      'length_retry': true,
                      'upstream_body': 'SECRET_UPSTREAM_BODY',
                      'authorization': 'Bearer sk-secret',
                    },
                    {
                      'model': 'gemini-4-argon',
                      'status': 'timeout',
                      'http_status': 0,
                      'latency_ms': 12000,
                      'error': null,
                      'length_retry': false,
                      'raw_error': 'sk-should-not-leak',
                    },
                  ],
                  'verification': {
                    'status': 'unavailable',
                    'model': 'glm-5.4',
                    'latency_ms': 0,
                    'mismatches': <dynamic>[],
                  },
                },
              },
            }),
            502,
            headers: {'content-type': 'application/json'},
          ),
        ),
      );
      final service = RemoteAiService(api: api, tokenProvider: () => 'token');
      AiException? caught;
      try {
        await service.extract(imagePath: image.path);
      } on AiException catch (error) {
        caught = error;
      }
      expect(caught, isNotNull);
      expect(caught!.code, 'remote_ai_upstream_error');
      expect(caught.unavailable, isTrue);
      expect(caught.statusCode, 502);
      expect(caught.attempts, hasLength(2));
      expect(caught.attempts.first.keys.toSet(), {
        'model',
        'status',
        'http_status',
        'latency_ms',
        'error',
        'length_retry',
      });
      expect(caught.attempts[1]['status'], 'timeout');
      expect(caught.details, contains('deepseek-v4.1-flash'));
      expect(caught.details, contains('http_500'));
      expect(caught.details, contains('gemini-4-argon'));
      expect(caught.verification?['status'], 'unavailable');
      final serialized =
          '${caught.message} ${caught.details} ${jsonEncode(caught.attempts)} '
          '${jsonEncode(caught.verification)}';
      expect(serialized.contains('SECRET_UPSTREAM_BODY'), isFalse);
      expect(serialized.contains('sk-secret'), isFalse);
      expect(serialized.contains('sk-should-not-leak'), isFalse);
    });

    test('reads gateway attempts from extra.gateway as well', () async {
      final api = AzinApi(
        baseUrl: 'https://example.test/wp-json/azin/v1',
        client: MockClient(
          (_) async => http.Response(
            jsonEncode({
              'code': 'azin_ai_upstream_error',
              'message': 'خطا',
              'data': {
                'status': 502,
                'extra': {
                  'gateway': {
                    'attempts': [
                      {'model': 'glm-5.4', 'status': 'empty', 'error': null},
                    ],
                  },
                },
              },
            }),
            502,
            headers: {'content-type': 'application/json'},
          ),
        ),
      );
      final service = RemoteAiService(api: api, tokenProvider: () => 'token');
      await expectLater(
        service.extract(ocrText: 'متن'),
        throwsA(
          isA<AiException>()
              .having((e) => e.attempts, 'attempts', hasLength(1))
              .having((e) => e.attempts.first['status'], 'status', 'empty'),
        ),
      );
    });

    test('maps 429 to a rate-limit message with retry minutes', () async {
      final api = AzinApi(
        baseUrl: 'https://example.test/wp-json/azin/v1',
        client: MockClient(
          (_) async => http.Response(
            jsonEncode({
              'code': 'azin_rate_limited',
              'message': 'تعداد درخواست‌ها بیش از حد مجاز است.',
              'data': {'status': 429, 'retry_after': 125},
            }),
            429,
            headers: {'content-type': 'application/json'},
          ),
        ),
      );
      final service = RemoteAiService(api: api, tokenProvider: () => 'token');
      await expectLater(
        service.extract(ocrText: 'متن'),
        throwsA(
          isA<AiException>()
              .having((e) => e.code, 'code', 'remote_ai_rate_limited')
              .having((e) => e.unavailable, 'unavailable', false)
              .having((e) => e.message, 'message', contains('سهمیه'))
              .having((e) => e.message, 'retry', contains('دقیقه'))
              .having((e) => e.statusCode, 'statusCode', 429),
        ),
      );
    });

    test('maps azin_ai_model_not_allowed to ai_model_not_allowed', () async {
      final api = AzinApi(
        baseUrl: 'https://example.test/wp-json/azin/v1',
        client: MockClient(
          (_) async => http.Response(
            jsonEncode({
              'code': 'azin_ai_model_not_allowed',
              'message': 'model not allowed',
              'data': {'status': 400},
            }),
            400,
            headers: {'content-type': 'application/json'},
          ),
        ),
      );
      final service = RemoteAiService(api: api, tokenProvider: () => 'token');
      await expectLater(
        service.extract(ocrText: 'متن', model: 'text-only-model'),
        throwsA(
          isA<AiException>()
              .having((e) => e.code, 'code', 'ai_model_not_allowed')
              .having((e) => e.unavailable, 'unavailable', false)
              .having((e) => e.message, 'message', contains('مدل انتخاب‌شده')),
        ),
      );
    });

    test(
      'maps 503 not-configured and network failures to unavailable',
      () async {
        final notConfigured = RemoteAiService(
          api: AzinApi(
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
          ),
          tokenProvider: () => 'token',
        );
        await expectLater(
          notConfigured.extract(imagePath: image.path),
          throwsA(
            isA<AiException>()
                .having((e) => e.code, 'code', 'ai_not_configured')
                .having((e) => e.unavailable, 'unavailable', true),
          ),
        );

        final offline = RemoteAiService(
          api: AzinApi(
            baseUrl: 'https://example.test/wp-json/azin/v1',
            client: MockClient((_) async => throw http.ClientException('down')),
          ),
          tokenProvider: () => 'token',
        );
        await expectLater(
          offline.extract(imagePath: image.path),
          throwsA(
            isA<AiException>()
                .having((e) => e.code, 'code', 'remote_ai_error')
                .having((e) => e.unavailable, 'unavailable', true),
          ),
        );
      },
    );

    test(
      'requires a session token and never calls the network without one',
      () async {
        var requests = 0;
        final service = RemoteAiService(
          api: AzinApi(
            baseUrl: 'https://example.test/wp-json/azin/v1',
            client: MockClient((_) async {
              requests++;
              return http.Response('{}', 200);
            }),
          ),
          tokenProvider: () => null,
        );
        await expectLater(
          service.extract(imagePath: image.path),
          throwsA(
            isA<AiException>().having((e) => e.code, 'code', 'auth_required'),
          ),
        );
        expect(requests, 0);
      },
    );

    test(
      'oversized image is reported instead of being silently dropped',
      () async {
        final big = File('${tempDir.path}/big.jpg');
        await big.writeAsBytes(List<int>.filled(7 * 1024 * 1024 + 1, 0xAB));
        var requests = 0;
        final api = AzinApi(
          baseUrl: 'https://example.test/wp-json/azin/v1',
          client: MockClient((request) async {
            requests++;
            final body = jsonDecode(request.body) as Map<String, dynamic>;
            expect(body.containsKey('image_base64'), isFalse);
            expect(body['ocr_text'], 'متن');
            return http.Response(
              jsonEncode(_envelope()),
              200,
              headers: {'content-type': 'application/json'},
            );
          }),
        );
        final service = RemoteAiService(api: api, tokenProvider: () => 'token');
        await expectLater(
          service.extract(imagePath: big.path),
          throwsA(
            isA<AiException>().having(
              (e) => e.code,
              'code',
              'ai_image_too_large',
            ),
          ),
        );
        expect(requests, 0);
        // With a text hint present the request can still proceed without image.
        final result = await service.extract(
          imagePath: big.path,
          ocrText: 'متن',
        );
        expect(result['items'], isA<List>());
        expect(requests, 1);
      },
    );
  });

  group('ScanService V4 remote vision path (images)', () {
    late Directory tempDir;
    late ModelManager models;
    late ImagePreprocessor preprocessor;

    setUp(() async {
      tempDir = await Directory.systemTemp.createTemp('azin_scan_v4_');
      models = ModelManager();
      preprocessor = ImagePreprocessor(tempDirProvider: () async => tempDir);
    });

    tearDown(() async {
      if (await tempDir.exists()) await tempDir.delete(recursive: true);
    });

    ScanService buildScan({
      required _FakeRemoteAi remote,
      required _FakeOcr ocr,
      _FakeLocalAi? localAi,
      int maxAiPages = 15,
    }) => ScanService(
      ocr: ocr,
      pdf: PdfImportService(ocr: ocr, tempDirProvider: () async => tempDir),
      remoteAi: remote,
      localAi: localAi ?? _FakeLocalAi(models, available: false),
      models: models,
      maxAiPages: maxAiPages,
    );

    test('sends every image (no 3-page limit) with page/totalPages/model/verify and skips OCR', () async {
      final paths = <String>[];
      for (var i = 0; i < 5; i++) {
        paths.add(await _writeImage(tempDir, 'img_$i.jpg'));
      }
      final script = <Object>[
        for (var i = 0; i < 5; i++)
          _remotePayload(
            result: _result(
              items: [_item(quantity: i + 1)],
              page: i + 1,
              totalPages: 5,
            ),
            page: i + 1,
            totalPages: 5,
            rawOutput: '{"page":${i + 1}}',
          ),
      ];
      final remote = _FakeRemoteAi(script);
      final ocr = _FakeOcr(models, ready: false, preprocessor: preprocessor);
      final scan = buildScan(remote: remote, ocr: ocr);
      final progress = <ScanProgress>[];
      final outcome = await scan.processImages(
        imagePaths: paths,
        brands: testBrands(),
        catalogs: testCatalogs(),
        selectedBrandId: 'iran-ettehad',
        remoteAiEnabled: true,
        model: 'deepseek-v4.1-flash',
        verify: true,
        onProgress: progress.add,
      );

      expect(remote.calls, hasLength(5));
      for (var i = 0; i < 5; i++) {
        final call = remote.calls[i];
        expect(call.page, i + 1);
        expect(call.totalPages, 5);
        expect(call.model, 'deepseek-v4.1-flash');
        expect(call.verify, isTrue);
        expect(call.ocrText, isEmpty);
        expect(call.imagePath, isNotNull);
        // Resized JPEG for vision, not the untouched original.
        expect(call.imagePath, isNot(paths[i]));
        expect(File(call.imagePath!).existsSync(), isTrue);
      }
      // No Tesseract / OCR model involved at all.
      expect(ocr.recognizeCalls, 0);
      expect(ocr.isReady, isFalse);

      expect(outcome.usedAi, isTrue);
      expect(outcome.aiEngine, 'remote-ai');
      expect(outcome.aiAttempted, isTrue);
      expect(outcome.usedModel, 'deepseek-v4.1-flash');
      expect(outcome.requestedModel, 'deepseek-v4.1-flash');
      expect(outcome.provider, 'opencode_go');
      expect(outcome.fallbackUsed, isFalse);
      expect(outcome.result.items, hasLength(5));
      expect(outcome.result.items.map((item) => item.page), [1, 2, 3, 4, 5]);
      expect(outcome.result.items.map((item) => item.row), [1, 1, 1, 1, 1]);
      expect(outcome.result.items.map((item) => item.quantity), [
        1,
        2,
        3,
        4,
        5,
      ]);
      expect(outcome.result.totalPages, 5);
      expect(outcome.result.page, 0); // merged multi-page result
      expect(outcome.pageCount, 5);
      expect(outcome.completedPages, 5);
      expect(outcome.pagesProcessed, 5);
      expect(outcome.failedPages, isEmpty);
      expect(outcome.partial, isFalse);
      expect(outcome.originalImagePaths, paths);
      expect(outcome.inputPaths, paths);
      expect(outcome.processedImagePaths, hasLength(5));
      expect(
        outcome.processedImagePaths.any((p) => paths.contains(p)),
        isFalse,
      );
      expect(outcome.gatewayAttempts, hasLength(5));
      expect(outcome.gateway?['pages'], hasLength(5));
      expect(outcome.rawOutput, contains('--- صفحه ۱ ---'));
      expect(outcome.rawOutput, contains('--- صفحه ۵ ---'));
      expect(outcome.rawOutputTruncated, isFalse);
      expect(outcome.verificationStatus, 'not_needed');
      expect(outcome.warnings.any((w) => w.contains('چند صفحه/تصویر')), isTrue);
      // Real page progress is reported with page context.
      expect(progress.any((p) => p.page == 3 && p.totalPages == 5), isTrue);
      expect(
        progress.where((p) => p.message.contains('تحلیل تصویر')).length,
        5,
      );
      expect(
        progress.any((p) => p.message.contains('آماده‌سازی نتیجه')),
        isTrue,
      );
    });

    test(
      'selected model is requested and gateway fallback metadata is surfaced',
      () async {
        final path = await _writeImage(tempDir, 'one.jpg');
        final remote = _FakeRemoteAi([
          _remotePayload(
            result: _result(page: 1, totalPages: 1),
            model: 'gemini-4-argon',
            requested: 'deepseek-v4.1-flash',
            fallbackUsed: true,
            verificationStatus: 'agreed',
          ),
        ]);
        final ocr = _FakeOcr(models, ready: false, preprocessor: preprocessor);
        final scan = buildScan(remote: remote, ocr: ocr);
        final outcome = await scan.processImages(
          imagePaths: [path],
          brands: testBrands(),
          catalogs: testCatalogs(),
          selectedBrandId: 'iran-ettehad',
          remoteAiEnabled: true,
          model: 'deepseek-v4.1-flash',
        );
        expect(remote.calls.single.model, 'deepseek-v4.1-flash');
        expect(outcome.requestedModel, 'deepseek-v4.1-flash');
        expect(outcome.usedModel, 'gemini-4-argon');
        expect(outcome.fallbackUsed, isTrue);
        expect(outcome.gatewayAttempts, hasLength(2));
        expect(outcome.gatewayAttempts.map((a) => a['model']), [
          'deepseek-v4.1-flash',
          'gemini-4-argon',
        ]);
        expect(outcome.gateway?['fallback_used'], isTrue);
        expect(outcome.verificationStatus, 'agreed');
        expect(outcome.result.page, 1);
        expect(outcome.result.totalPages, 1);
        expect(outcome.result.items.single.page, 1);
      },
    );

    test('a failed page marks the whole result partial and flags every row', () async {
      final paths = [
        await _writeImage(tempDir, 'p1.jpg'),
        await _writeImage(tempDir, 'p2.jpg'),
        await _writeImage(tempDir, 'p3.jpg'),
      ];
      final remote = _FakeRemoteAi([
        _remotePayload(
          result: _result(items: [_item(quantity: 1)], page: 1, totalPages: 3),
          page: 1,
          totalPages: 3,
        ),
        AiException(
          'سرویس هوش مصنوعی آنلاین نتوانست صفحه را تحلیل کند.',
          code: 'remote_ai_upstream_error',
          unavailable: true,
          statusCode: 502,
          details: 'deepseek-v4.1-flash / http_error / http_500',
          attempts: const [
            {
              'model': 'deepseek-v4.1-flash',
              'status': 'http_error',
              'http_status': 500,
              'latency_ms': 700,
              'error': 'http_500',
              'length_retry': false,
            },
          ],
        ),
        _remotePayload(
          result: _result(items: [_item(quantity: 3)], page: 3, totalPages: 3),
          page: 3,
          totalPages: 3,
        ),
      ]);
      final ocr = _FakeOcr(models, ready: false, preprocessor: preprocessor);
      final scan = buildScan(remote: remote, ocr: ocr);
      final outcome = await scan.processImages(
        imagePaths: paths,
        brands: testBrands(),
        catalogs: testCatalogs(),
        selectedBrandId: 'iran-ettehad',
        remoteAiEnabled: true,
        model: 'deepseek-v4.1-flash',
      );
      expect(remote.calls, hasLength(3));
      expect(ocr.recognizeCalls, 0);
      expect(outcome.usedAi, isTrue);
      expect(outcome.partial, isTrue);
      expect(outcome.failedPages, [2]);
      expect(outcome.completedPages, 2);
      expect(outcome.pageCount, 3);
      expect(outcome.result.items, hasLength(2));
      expect(outcome.result.items.every((item) => item.needsReview), isTrue);
      expect(outcome.result.needsReview, isTrue);
      expect(outcome.needsManualReview, isTrue);
      expect(outcome.warnings.any((w) => w.contains('تصویر ۲')), isTrue);
      expect(outcome.warnings.any((w) => w.contains('ناقص')), isTrue);
      expect(
        outcome.warnings.any((w) => w.contains('همه اقلام باید بازبینی')),
        isTrue,
      );
      // Failure attempts are attached to history metadata with the page number.
      expect(outcome.gatewayAttempts.any((a) => a['page'] == 2), isTrue);
    });

    test('all pages failing with no local fallback throws ScanException (never ocr_model_missing)', () async {
      final path = await _writeImage(tempDir, 'only.jpg');
      final remote = _FakeRemoteAi([
        AiException(
          'ارتباط با سرویس هوش مصنوعی آنلاین برقرار نشد؛ اتصال اینترنت را بررسی کنید.',
          code: 'remote_ai_error',
          unavailable: true,
          details: 'deepseek-v4.1-flash / timeout / HTTP 0',
          attempts: const [
            {
              'model': 'deepseek-v4.1-flash',
              'status': 'timeout',
              'http_status': 0,
              'latency_ms': 120000,
              'error': null,
              'length_retry': false,
            },
          ],
        ),
      ]);
      final ocr = _FakeOcr(models, ready: false, preprocessor: preprocessor);
      final scan = buildScan(remote: remote, ocr: ocr);
      ScanException? caught;
      try {
        await scan.processImages(
          imagePaths: [path],
          brands: testBrands(),
          catalogs: testCatalogs(),
          selectedBrandId: 'iran-ettehad',
          remoteAiEnabled: true,
          model: 'deepseek-v4.1-flash',
        );
      } on ScanException catch (error) {
        caught = error;
      } on OcrException catch (error) {
        fail(
          'expected ScanException, got OcrException(${error.code}): ${error.message}',
        );
      }
      expect(caught, isNotNull);
      expect(caught!.code, 'remote_ai_error');
      expect(caught.message, contains('ارتباط با سرویس'));
      expect(caught.message, contains('مدل OCR'));
      expect(caught.attempts, hasLength(1));
      expect(caught.details, contains('timeout'));
      expect(ocr.recognizeCalls, 0);
    });

    test('all pages failing with OCR available falls back to local OCR with explicit warning', () async {
      final path = await _writeImage(tempDir, 'fallback.jpg');
      final remote = _FakeRemoteAi([
        AiException(
          'سرویس هوش مصنوعی آنلاین در دسترس نیست.',
          code: 'remote_ai_upstream_error',
          unavailable: true,
          attempts: const [
            {
              'model': 'deepseek-v4.1-flash',
              'status': 'timeout',
              'http_status': 0,
              'latency_ms': 119000,
              'error': null,
              'length_retry': false,
            },
          ],
        ),
      ]);
      final ocr = _FakeOcr(models, ready: true, preprocessor: preprocessor);
      final scan = buildScan(remote: remote, ocr: ocr);
      final outcome = await scan.processImages(
        imagePaths: [path],
        brands: testBrands(),
        catalogs: testCatalogs(),
        selectedBrandId: 'iran-ettehad',
        remoteAiEnabled: true,
        model: 'deepseek-v4.1-flash',
      );
      expect(remote.calls, hasLength(1));
      expect(ocr.recognizeCalls, 1);
      expect(outcome.usedAi, isFalse);
      expect(outcome.aiAttempted, isTrue);
      expect(outcome.fallbackUsed, isTrue);
      expect(outcome.requestedModel, 'deepseek-v4.1-flash');
      expect(outcome.gatewayAttempts, hasLength(1));
      expect(outcome.gatewayAttempts.single['status'], 'timeout');
      expect(
        outcome.warnings.any(
          (w) => w.contains('سرویس هوش مصنوعی آنلاین در دسترس نیست'),
        ),
        isTrue,
      );
      expect(
        outcome.warnings.any((w) => w.contains('موتور OCR داخلی')),
        isTrue,
      );
      expect(outcome.result.needsReview, isTrue);
      expect(outcome.inputPaths, [path]);
    });

    test('all pages failing with the local AI model available falls back to it with explicit warning', () async {
      final path = await _writeImage(tempDir, 'localai.jpg');
      final remote = _FakeRemoteAi([
        AiException(
          'تحلیل آنلاین ناموفق بود.',
          code: 'remote_ai_error',
          unavailable: true,
        ),
      ]);
      final localAi = _FakeLocalAi(
        models,
        available: true,
        payload: {
          ..._result(items: [_item(quantity: 2)], page: 1, totalPages: 1),
          '_model': 'gemma-4-e2b',
        },
      );
      final ocr = _FakeOcr(models, ready: true, preprocessor: preprocessor);
      final scan = buildScan(remote: remote, ocr: ocr, localAi: localAi);
      final outcome = await scan.processImages(
        imagePaths: [path],
        brands: testBrands(),
        catalogs: testCatalogs(),
        selectedBrandId: 'iran-ettehad',
        remoteAiEnabled: true,
        model: 'deepseek-v4.1-flash',
      );
      expect(localAi.calls, 1);
      expect(ocr.recognizeCalls, 0);
      expect(outcome.usedAi, isTrue);
      expect(outcome.aiEngine, LocalAiService.engineName);
      expect(outcome.usedModel, 'gemma-4-e2b');
      expect(outcome.provider, 'local');
      expect(outcome.fallbackUsed, isTrue);
      expect(outcome.requestedModel, 'deepseek-v4.1-flash');
      expect(outcome.gatewayAttempts, isNotNull);
      expect(
        outcome.warnings.any(
          (w) => w.contains('مدل هوش مصنوعی محلی استفاده شد'),
        ),
        isTrue,
      );
      expect(
        outcome.warnings.any((w) => w.contains('تحلیل آنلاین ناموفق بود.')),
        isTrue,
      );
      expect(outcome.result.items.single.quantity, 2);
      expect(outcome.result.needsReview, isTrue);
    });

    test('cancellation before the run and during the page loop throws ScanCancelledException and discards results', () async {
      final paths = [
        await _writeImage(tempDir, 'c1.jpg'),
        await _writeImage(tempDir, 'c2.jpg'),
        await _writeImage(tempDir, 'c3.jpg'),
      ];
      final remote = _FakeRemoteAi([
        _remotePayload(
          result: _result(items: [_item(quantity: 1)], page: 1, totalPages: 3),
          page: 1,
          totalPages: 3,
        ),
        _remotePayload(
          result: _result(items: [_item(quantity: 2)], page: 2, totalPages: 3),
          page: 2,
          totalPages: 3,
        ),
        _remotePayload(
          result: _result(items: [_item(quantity: 3)], page: 3, totalPages: 3),
          page: 3,
          totalPages: 3,
        ),
      ]);
      final ocr = _FakeOcr(models, ready: false, preprocessor: preprocessor);
      final scan = buildScan(remote: remote, ocr: ocr);

      // Already cancelled before any work.
      final preCancelled = ScanCancelToken()..cancel();
      await expectLater(
        scan.processImages(
          imagePaths: paths,
          brands: testBrands(),
          catalogs: testCatalogs(),
          selectedBrandId: 'iran-ettehad',
          remoteAiEnabled: true,
          cancelToken: preCancelled,
        ),
        throwsA(isA<ScanCancelledException>()),
      );
      expect(remote.calls, isEmpty);

      // Cancelled while page 1 is in flight: its result is discarded and page 2
      // is never requested.
      final token = ScanCancelToken();
      remote.onCall = (index, call) async {
        if (index == 0) token.cancel();
      };
      await expectLater(
        scan.processImages(
          imagePaths: paths,
          brands: testBrands(),
          catalogs: testCatalogs(),
          selectedBrandId: 'iran-ettehad',
          remoteAiEnabled: true,
          cancelToken: token,
        ),
        throwsA(isA<ScanCancelledException>()),
      );
      expect(remote.calls, hasLength(1));
    });

    test('multi-page merge carries headers, per-page context and merged verification', () async {
      final paths = [
        await _writeImage(tempDir, 'm1.jpg'),
        await _writeImage(tempDir, 'm2.jpg'),
      ];
      final remote = _FakeRemoteAi([
        _remotePayload(
          result: _result(
            items: [_item(quantity: 2)],
            sellerName: 'فروشنده اصلی',
            customerName: 'خریدار اصلی',
            page: 1,
            totalPages: 2,
          ),
          page: 1,
          totalPages: 2,
          verificationStatus: 'agreed',
          rawOutput: '{"page":1}',
        ),
        _remotePayload(
          result: _result(
            items: [_item(quantity: 3)],
            sellerName: null,
            customerName: 'خریدار دوم',
            page: 2,
            totalPages: 2,
          ),
          page: 2,
          totalPages: 2,
          verificationStatus: 'disagreed',
          mismatches: [
            {'field': 'total', 'primary': 4380000, 'verifier': 4300000},
          ],
          rawOutput: '{"page":2}',
        ),
      ]);
      final ocr = _FakeOcr(models, ready: false, preprocessor: preprocessor);
      final scan = buildScan(remote: remote, ocr: ocr);
      final outcome = await scan.processImages(
        imagePaths: paths,
        brands: testBrands(),
        catalogs: testCatalogs(),
        selectedBrandId: 'iran-ettehad',
        remoteAiEnabled: true,
      );
      final result = outcome.result;
      expect(result.sellerName, 'فروشنده اصلی');
      expect(result.customer.name, 'خریدار اصلی');
      expect(result.totalPages, 2);
      expect(result.page, 0);
      expect(result.items.map((item) => item.page), [1, 2]);
      expect(result.items.every((item) => item.needsReview), isTrue);
      expect(result.needsReview, isTrue);
      expect(result.verificationStatus, 'disagreed');
      expect(result.verificationMismatches, hasLength(1));
      expect(result.verificationMismatches.single['page'], 2);
      expect(result.verificationMismatches.single['field'], 'total');
      expect(result.warnings.any((w) => w.contains('اختلاف')), isTrue);
      expect(result.warnings.any((w) => w.contains('جمع کل')), isTrue);
      expect(result.warnings.any((w) => w.contains('چند صفحه/تصویر')), isTrue);
      expect(outcome.verificationStatus, 'disagreed');
      expect(outcome.gateway?['verification']?['status'], 'disagreed');
      expect(outcome.gateway?['pages'], hasLength(2));
      expect(outcome.rawOutput, contains('{"page":1}'));
      expect(outcome.rawOutput, contains('{"page":2}'));
      // First non-empty headers win; per-page attribution survives.
      expect(outcome.rawText, isEmpty);
      expect(outcome.usedAi, isTrue);
    });

    test('local-only mode with remote disabled keeps OCR-driven behavior and no gateway metadata', () async {
      final path = await _writeImage(tempDir, 'local.jpg');
      final remote = _FakeRemoteAi(const []);
      final ocr = _FakeOcr(models, ready: true, preprocessor: preprocessor);
      final scan = buildScan(remote: remote, ocr: ocr);
      final outcome = await scan.processImages(
        imagePaths: [path],
        brands: testBrands(),
        catalogs: testCatalogs(),
        selectedBrandId: 'iran-ettehad',
        remoteAiEnabled: false,
      );
      expect(remote.calls, isEmpty);
      expect(ocr.recognizeCalls, 1);
      expect(outcome.usedAi, isFalse);
      expect(outcome.gateway, isNull);
      expect(outcome.rawOutput, isNull);
      expect(outcome.ocrEngine, 'tesseract');
      expect(outcome.inputPaths, [path]);
      expect(outcome.originalImagePaths, [path]);
      expect(outcome.pageCount, 1);
    });
  });

  group('Image preprocessing V4', () {
    late Directory tempDir;

    setUp(() async {
      tempDir = await Directory.systemTemp.createTemp('azin_prep_v4_');
    });

    tearDown(() async {
      if (await tempDir.exists()) await tempDir.delete(recursive: true);
    });

    ImagePreprocessor makePreprocessor() =>
        ImagePreprocessor(tempDirProvider: () async => tempDir);

    test('vision JPEG keeps color and high resolution (2048 px long side, JPEG q88), original untouched', () async {
      final source = File('${tempDir.path}/large.png');
      final big = img.Image(width: 3000, height: 2000);
      for (var y = 0; y < 2000; y += 4) {
        for (var x = 0; x < 3000; x += 4) {
          final left = x < 1500;
          for (var dy = 0; dy < 4; dy++) {
            for (var dx = 0; dx < 4; dx++) {
              big.setPixelRgb(
                (x + dx).clamp(0, 2999),
                (y + dy).clamp(0, 1999),
                left ? 220 : 20,
                left ? 40 : 60,
                left ? 30 : 210,
              );
            }
          }
        }
      }
      final rawBytes = img.encodePng(big);
      await source.writeAsBytes(rawBytes, flush: true);
      final originalLength = await source.length();

      final prepared = await makePreprocessor().prepare(source.path, tag: 'v4');
      final aiBytes = await File(prepared.aiPath).readAsBytes();
      final ai = img.decodeJpg(aiBytes)!;
      expect(ai.width > ai.height, isTrue);
      expect(ai.width, ImagePreprocessor.visionMaxLongSide);
      expect(ai.height, (2000 * 2048 / 3000).round());
      // Color is preserved: left is reddish, right is bluish (not grayscale).
      final left = ai.getPixel(20, ai.height ~/ 2);
      final right = ai.getPixel(ai.width - 20, ai.height ~/ 2);
      expect(left.r > left.g + 60, isTrue);
      expect(left.r > left.b + 60, isTrue);
      expect(right.b > right.r + 60, isTrue);
      // Payload bound: the prepared JPEG stays far below the 8 MB gateway cap.
      expect(aiBytes.length, lessThan(8 * 1024 * 1024));

      // OCR image path is unchanged: grayscale, 2200 px cap.
      final ocr = img.decodeJpg(await File(prepared.ocrPath).readAsBytes())!;
      expect(ocr.width, 2200);
      final ocrPixel = ocr.getPixel(100, ocr.height ~/ 2);
      expect(ocrPixel.r, ocrPixel.g);
      expect(ocrPixel.g, ocrPixel.b);

      // The untouched original is never overwritten.
      expect(await source.length(), originalLength);
      expect(await source.readAsBytes(), rawBytes);
    });

    test('small images are not upscaled for vision; OCR path upscales for Tesseract', () async {
      final path = await _writeImage(
        tempDir,
        'small.jpg',
        width: 400,
        height: 300,
      );
      final prepared = await makePreprocessor().prepare(path, tag: 'small');
      final ai = img.decodeJpg(await File(prepared.aiPath).readAsBytes())!;
      expect(ai.width, 400);
      expect(ai.height, 300);
      final ocr = img.decodeJpg(await File(prepared.ocrPath).readAsBytes())!;
      expect(ocr.width, 1500);
    });

    test('EXIF orientation is baked before resizing', () async {
      final sourceImage = img.Image(width: 40, height: 20);
      for (var y = 0; y < 20; y++) {
        for (var x = 0; x < 40; x++) {
          sourceImage.setPixelRgb(
            x,
            y,
            x < 20 ? 230 : 20,
            40,
            x < 20 ? 30 : 220,
          );
        }
      }
      sourceImage.exif.imageIfd.orientation = 6; // rotate 90° CW
      final path = '${tempDir.path}/oriented.jpg';
      await File(path).writeAsBytes(img.encodeJpg(sourceImage), flush: true);
      // The image package's JPEG decoder applies EXIF orientation while
      // decoding and strips the tag, so the decoded fixture is already rotated.
      final decoded = img.decodeJpg(await File(path).readAsBytes());
      expect(decoded, isNotNull);
      expect(decoded!.width, 20);
      expect(decoded.height, 40);
      final prepared = await makePreprocessor().prepare(path, tag: 'exif');
      final ai = img.decodeJpg(await File(prepared.aiPath).readAsBytes())!;
      expect(ai.width, 20);
      expect(ai.height, 40);
    });

    test('prepareForAi works with no OCR model installed and does not touch Tesseract', () async {
      final path = await _writeImage(
        tempDir,
        'noocr.jpg',
        width: 3000,
        height: 100,
      );
      final models = ModelManager();
      final ocr = OcrService(
        models: models,
        engine: _NoopOcrEngine(),
        preprocessor: makePreprocessor(),
      );
      expect(ocr.isReady, isFalse);
      final prepared = await ocr.prepareForAi(path);
      expect(File(prepared.aiPath).existsSync(), isTrue);
      final ai = img.decodeJpg(await File(prepared.aiPath).readAsBytes())!;
      expect(ai.width, 2048);
      expect(ai.height, (100 * 2048 / 3000).round());
    });
  });

  group('ScanDiff', () {
    test('identical results report no changes', () {
      final a =
          InvoiceTextParser(
            brands: testBrands(),
            catalogs: testCatalogs(),
          ).fromAiJson(
            _result(page: 1, totalPages: 1),
            preferredBrandId: 'iran-ettehad',
          );
      final diff = ScanDiff.compare(a, a.copyWith());
      expect(diff.hasChanges, isFalse);
      expect(diff.changedRowCount, 0);
      expect(diff.summary, contains('یکسان'));
    });

    test('reports document changes, row edits and added/removed rows', () {
      final parser = InvoiceTextParser(
        brands: testBrands(),
        catalogs: testCatalogs(),
      );
      final previous = parser.fromAiJson(
        _result(
          items: [
            _item(quantity: 2),
            _item(
              description: 'سه راهی ۶ اینچ',
              size: '6',
              quantity: 1,
              unitPrice: 2000000,
            ),
          ],
          page: 1,
          totalPages: 1,
        ),
        preferredBrandId: 'iran-ettehad',
      );
      final current = parser.fromAiJson(
        _result(
          items: [
            _item(quantity: 3),
            _item(
              description: 'کپ ۶ اینچ',
              size: '6',
              quantity: 1,
              unitPrice: 300000,
            ),
          ],
          page: 1,
          totalPages: 1,
        ),
        preferredBrandId: 'iran-ettehad',
      );
      final diff = ScanDiff.compare(previous, current);
      expect(diff.hasChanges, isTrue);
      expect(diff.previousItemCount, 2);
      expect(diff.currentItemCount, 2);
      expect(diff.previousTotal, isNot(diff.currentTotal));
      expect(diff.changedDocumentFields.any((c) => c.field == 'total'), isTrue);
      expect(diff.rows, hasLength(2));
      expect(
        diff.rows[0].changes.any(
          (c) => c.field == 'quantity' && c.previous == '2' && c.current == '3',
        ),
        isTrue,
      );
      expect(diff.rows[0].changes.any((c) => c.field == 'total'), isTrue);
      expect(diff.rows[1].changes.any((c) => c.field == 'description'), isTrue);
      expect(diff.summary, contains('ردیف'));
      expect(diff.toJson()['has_changes'], isTrue);

      final added = ScanDiff.compare(
        parser.fromAiJson(
          _result(items: [_item()]),
          preferredBrandId: 'iran-ettehad',
        ),
        parser.fromAiJson(
          _result(
            items: [
              _item(),
              _item(
                description: 'سه راهی ۶ اینچ',
                size: '6',
                quantity: 1,
                unitPrice: 2000000,
              ),
            ],
          ),
          preferredBrandId: 'iran-ettehad',
        ),
      );
      expect(added.previousItemCount, 1);
      expect(added.currentItemCount, 2);
      expect(added.rows.last.added, isTrue);
      expect(added.summary, contains('تعداد اقلام'));
    });

    test(
      'compareOutcomes includes model and verification metadata changes',
      () {
        final parser = InvoiceTextParser(
          brands: testBrands(),
          catalogs: testCatalogs(),
        );
        final result = parser.fromAiJson(
          _result(page: 1, totalPages: 1),
          preferredBrandId: 'iran-ettehad',
        );
        ScanOutcome outcome({
          required String model,
          required String verification,
        }) => ScanOutcome(
          result: result.copyWith(
            verification: {
              'status': verification,
              'model': 'glm-5.4',
              'mismatches': const [],
            },
          ),
          rawText: '',
          ocrEngine: 'remote-vision',
          usedAi: true,
          aiEngine: 'remote-ai',
          aiAttempted: true,
          aiUnavailableReason: null,
          durationMs: 100,
          source: 'camera',
          requestedModel: 'deepseek-v4.1-flash',
          usedModel: model,
          verification: {
            'status': verification,
            'model': 'glm-5.4',
            'mismatches': const [],
          },
        );
        final diff = ScanDiff.compareOutcomes(
          outcome(model: 'deepseek-v4.1-flash', verification: 'agreed'),
          outcome(model: 'gemini-4-argon', verification: 'not_needed'),
        );
        expect(
          diff.documentChanges.any((c) => c.field == 'used_model' && c.changed),
          isTrue,
        );
        expect(
          diff.documentChanges.any(
            (c) => c.field == 'verification_status' && c.changed,
          ),
          isTrue,
        );
        expect(diff.previousLabel, 'deepseek-v4.1-flash');
        expect(diff.currentLabel, 'gemini-4-argon');
      },
    );

    test('compareJson round-trips serialized results', () {
      final parser = InvoiceTextParser(
        brands: testBrands(),
        catalogs: testCatalogs(),
      );
      final a = parser.fromAiJson(
        _result(page: 1, totalPages: 1),
        preferredBrandId: 'iran-ettehad',
      );
      final b = a.copyWith(discountValue: 10000);
      final diff = ScanDiff.compareJson(a.toJson(), b.toJson());
      expect(diff.hasChanges, isTrue);
      expect(
        diff.changedDocumentFields.any((c) => c.field == 'discount'),
        isTrue,
      );
    });
  });
}
