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

Map<String, dynamic> _cleanItem({
  String description = 'زانویی ۹۰ درجه',
  String size = '6',
  String spec = 'درزدار سنگین',
  String productCode = '',
  Object? quantity = 2,
  Object? unitPrice = 1460000,
  Object? unit = 'عدد',
  bool includeQuantity = true,
  bool includeUnit = true,
  bool includePrice = true,
  Object? total,
  Object? needsReview,
}) => {
  'description': description,
  'product_code': productCode,
  'size': size,
  'spec': spec,
  if (includeQuantity) 'quantity': quantity,
  if (includeUnit) 'unit': unit,
  if (includePrice) 'unit_price': unitPrice,
  if (total != null) 'total': total,
  'needs_review': needsReview ?? false,
};

Map<String, dynamic> _payload({
  List<Map<String, dynamic>>? items,
  String? currency = 'IRT',
  Object? confidence = 0.9,
  Object? discount,
  Object? discountType,
  Object? subtotal,
  Object? total,
  Object? payable,
  Object? taxPercent,
  Object? shipping,
  List<String> warnings = const [],
  bool includeConfidence = true,
}) {
  final map = <String, dynamic>{
    'customer_name': 'شرکت تست',
    'customer_phone': '09121234567',
    'customer_address': 'تهران',
    'invoice_number': 'AI-1405-1',
    'date': '1405/02/22',
    if (currency != null) 'currency': currency,
    'items': items ?? [_cleanItem()],
    'warnings': warnings,
  };
  if (discount != null) map['discount'] = discount;
  if (discountType != null) map['discount_type'] = discountType;
  if (subtotal != null) map['subtotal'] = subtotal;
  if (total != null) map['total'] = total;
  if (payable != null) map['payable'] = payable;
  if (taxPercent != null) map['tax_percent'] = taxPercent;
  if (shipping != null) map['shipping'] = shipping;
  if (includeConfidence) map['confidence'] = confidence;
  return map;
}

class _FakeOcr extends OcrService {
  _FakeOcr(
    ModelManager models, {
    required this.ready,
    this.ocrText = 'متن نامعتبر',
  }) : super(models: models);
  final bool ready;
  final String ocrText;

  @override
  bool get isReady => ready;

  @override
  Future<PreparedImage> prepareForAi(String sourcePath) async =>
      PreparedImage(ocrPath: sourcePath, aiPath: sourcePath);

  @override
  Future<OcrReading> recognizeImage(
    String sourcePath, {
    String tag = 'invoice',
  }) async => OcrReading(
    text: ocrText,
    quality: OcrQuality.evaluate(ocrText),
    durationMs: 1,
    engine: 'tesseract',
    aiImagePath: '$sourcePath.ai.jpg',
    ocrImagePath: '$sourcePath.ocr.jpg',
  );
}

class _QueueRemoteAi extends RemoteAiService {
  _QueueRemoteAi(this.queue)
    : super(
        api: AzinApi(baseUrl: 'https://example.test/wp-json/azin/v1'),
        tokenProvider: () => 'test-token',
      );
  final List<Map<String, dynamic>> queue;
  int calls = 0;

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
    return queue.removeAt(0);
  }
}

void main() {
  final brands = testBrands();
  final catalogs = testCatalogs();
  late InvoiceTextParser parser;

  setUpAll(() {
    parser = InvoiceTextParser(brands: brands, catalogs: catalogs);
  });

  group('AI normalization hardening (fromAiJson)', () {
    test('clean result stays clean and confidence is preserved', () {
      final r = parser.fromAiJson(_payload(), preferredBrandId: 'iran-ettehad');
      expect(r.items, hasLength(1));
      expect(r.items.single.needsReview, isFalse);
      expect(r.needsAi, isFalse);
      expect(r.confidence, 0.9);
      expect(r.warnings, isEmpty);
    });

    test('missing quantity becomes 1 WITH a review flag and note', () {
      final r = parser.fromAiJson(
        _payload(items: [_cleanItem(includeQuantity: false)]),
        preferredBrandId: 'iran-ettehad',
      );
      expect(r.items.single.quantity, 1);
      expect(r.items.single.needsReview, isTrue);
      expect(r.items.single.note, contains('تعداد'));
      expect(r.needsAi, isTrue);
      expect(r.confidence, lessThanOrEqualTo(0.45));
    });

    test(
      'zero, negative and non-numeric quantity are never silently trusted',
      () {
        for (final q in [0, -3, 'دو']) {
          final r = parser.fromAiJson(
            _payload(items: [_cleanItem(quantity: q)]),
            preferredBrandId: 'iran-ettehad',
          );
          expect(r.items.single.quantity, 1, reason: 'quantity=$q');
          expect(r.items.single.needsReview, isTrue, reason: 'quantity=$q');
          expect(r.items.single.note, contains('تعداد'), reason: 'quantity=$q');
        }
      },
    );

    test('missing unit defaults to عدد but requires review', () {
      final r = parser.fromAiJson(
        _payload(items: [_cleanItem(includeUnit: false)]),
        preferredBrandId: 'iran-ettehad',
      );
      expect(r.items.single.unit, 'عدد');
      expect(r.items.single.quantity, 2);
      expect(r.items.single.needsReview, isTrue);
      expect(r.items.single.note, contains('واحد'));
    });

    test('negative / garbage unit price is not accepted as a real price', () {
      for (final price in [-100, 'abc']) {
        final r = parser.fromAiJson(
          _payload(
            items: [
              _cleanItem(
                description: 'کالای ناموجود تست',
                quantity: 1,
                unitPrice: price,
              ),
            ],
          ),
          preferredBrandId: 'iran-ettehad',
        );
        expect(r.items.single.unitPrice, 0, reason: 'price=$price');
        expect(r.items.single.needsReview, isTrue, reason: 'price=$price');
        expect(r.items.single.note, contains('قیمت'), reason: 'price=$price');
      }
    });

    test(
      'currency word and Persian digits in a price string parse correctly',
      () {
        final r = parser.fromAiJson(
          _payload(
            items: [_cleanItem(quantity: 1, unitPrice: '۱٬۴۶۰٬۰۰۰ تومان')],
          ),
          preferredBrandId: 'iran-ettehad',
        );
        expect(r.items.single.unitPrice, 1460000);
        expect(r.items.single.needsReview, isFalse);
        expect(r.needsAi, isFalse);
      },
    );

    test('negative row total flags the row', () {
      final r = parser.fromAiJson(
        _payload(items: [_cleanItem(total: -5000)]),
        preferredBrandId: 'iran-ettehad',
      );
      expect(r.items.single.needsReview, isTrue);
      expect(r.items.single.note, contains('جمع ردیف'));
    });

    test('needs_review accepts boolean and explicit truthy string forms', () {
      for (final flag in [true, 'true', '1', 'yes']) {
        final r = parser.fromAiJson(
          _payload(items: [_cleanItem(needsReview: flag)]),
          preferredBrandId: 'iran-ettehad',
        );
        expect(r.items.single.needsReview, isTrue, reason: 'flag=$flag');
      }
      final clean = parser.fromAiJson(
        _payload(items: [_cleanItem(needsReview: 'false')]),
        preferredBrandId: 'iran-ettehad',
      );
      expect(clean.items.single.needsReview, isFalse);
    });

    test(
      'missing confidence is shown as unknown (0 + warning), never 0.78',
      () {
        final r = parser.fromAiJson(
          _payload(includeConfidence: false),
          preferredBrandId: 'iran-ettehad',
        );
        expect(r.confidence, 0.0);
        expect(r.warnings.any((w) => w.contains('اطمینان')), isTrue);
        expect(r.items.single.needsReview, isFalse);
      },
    );

    test('confidence 85 or ۹۵٪ is normalized to 0.85 / 0.95', () {
      final a = parser.fromAiJson(
        _payload(confidence: 85),
        preferredBrandId: 'iran-ettehad',
      );
      final b = parser.fromAiJson(
        _payload(confidence: '۹۵٪'),
        preferredBrandId: 'iran-ettehad',
      );
      expect(a.confidence, 0.85);
      expect(b.confidence, 0.95);
    });

    test('invalid confidence is unknown with a warning', () {
      final r = parser.fromAiJson(
        _payload(confidence: 'خیلی زیاد'),
        preferredBrandId: 'iran-ettehad',
      );
      expect(r.confidence, 0.0);
      expect(r.warnings.any((w) => w.contains('اطمینان')), isTrue);
    });

    test('IRR document flags every row and warns before Toman printing', () {
      final r = parser.fromAiJson(
        _payload(currency: 'IRR'),
        preferredBrandId: 'iran-ettehad',
      );
      expect(r.items.single.needsReview, isTrue);
      expect(r.needsAi, isTrue);
      expect(r.warnings.any((w) => w.contains('ریال')), isTrue);
    });

    test('unknown currency flags every row with a warning', () {
      final r = parser.fromAiJson(
        _payload(currency: 'USD'),
        preferredBrandId: 'iran-ettehad',
      );
      expect(r.items.single.needsReview, isTrue);
      expect(r.warnings.any((w) => w.contains('USD')), isTrue);
    });

    test('percent discount 5 is treated as 5% and reconciles', () {
      final r = parser.fromAiJson(
        _payload(
          items: [_cleanItem(quantity: 10)],
          discount: 5,
          discountType: 'percent',
          subtotal: 14600000,
          taxPercent: 10,
          total: 15257000,
          payable: 15257000,
        ),
        preferredBrandId: 'iran-ettehad',
      );
      expect(r.discountValue, 5);
      expect(r.discountType, 'percent');
      expect(r.items.single.needsReview, isFalse);
      expect(r.warnings, isEmpty);
      expect(r.needsAi, isFalse);
    });

    test(
      'percent discount value above 100 is rejected, not clamped to 100%',
      () {
        final r = parser.fromAiJson(
          _payload(
            items: [_cleanItem(quantity: 10)],
            discount: 500000,
            discountType: 'percent',
            taxPercent: 10,
          ),
          preferredBrandId: 'iran-ettehad',
        );
        expect(r.discountValue, 0);
        expect(r.discountType, 'amount');
        expect(r.items.single.needsReview, isTrue);
        expect(r.warnings.any((w) => w.contains('بیش از ۱۰۰')), isTrue);
      },
    );

    test('discount without a type flags every item', () {
      final r = parser.fromAiJson(
        _payload(items: [_cleanItem(quantity: 10)], discount: 500000),
        preferredBrandId: 'iran-ettehad',
      );
      expect(r.items.single.needsReview, isTrue);
      expect(r.warnings.any((w) => w.contains('نوع تخفیف')), isTrue);
    });

    test(
      'negative discount, negative shipping and out-of-range tax are rejected',
      () {
        final r = parser.fromAiJson(
          _payload(discount: -5, shipping: -10, taxPercent: 150),
          preferredBrandId: 'iran-ettehad',
        );
        expect(r.discountValue, 0);
        expect(r.shipping, 0);
        expect(r.taxPercent, 0);
        expect(r.items.single.needsReview, isTrue);
        expect(r.warnings.any((w) => w.contains('تخفیف')), isTrue);
        expect(r.warnings.any((w) => w.contains('حمل')), isTrue);
        expect(r.warnings.any((w) => w.contains('مالیات')), isTrue);
      },
    );

    test('declared total mismatch flags every item and warns', () {
      final r = parser.fromAiJson(
        _payload(total: 3000000, payable: 3000000),
        preferredBrandId: 'iran-ettehad',
      );
      expect(r.items.single.needsReview, isTrue);
      expect(r.needsAi, isTrue);
      expect(r.warnings.any((w) => w.contains('جمع کل اعلامی')), isTrue);
    });

    test('declared subtotal mismatch flags every item', () {
      final r = parser.fromAiJson(
        _payload(subtotal: 9999999, total: 2920000, payable: 2920000),
        preferredBrandId: 'iran-ettehad',
      );
      expect(r.items.single.needsReview, isTrue);
      expect(r.warnings.any((w) => w.contains('جمع کل اعلامی')), isTrue);
    });

    test('row total different from quantity x unit_price flags the row', () {
      final r = parser.fromAiJson(
        _payload(items: [_cleanItem(total: 3000000)]),
        preferredBrandId: 'iran-ettehad',
      );
      expect(r.items.single.needsReview, isTrue);
      expect(r.items.single.note, contains('جمع ردیف'));
    });

    test('clean totals pass without warnings', () {
      final r = parser.fromAiJson(
        _payload(subtotal: 2920000, total: 2920000, payable: 2920000),
        preferredBrandId: 'iran-ettehad',
      );
      expect(r.items.single.needsReview, isFalse);
      expect(r.warnings, isEmpty);
      expect(r.needsAi, isFalse);
    });

    test('identical duplicate rows are both preserved and flagged', () {
      final r = parser.fromAiJson(
        _payload(items: [_cleanItem(), _cleanItem()]),
        preferredBrandId: 'iran-ettehad',
      );
      expect(r.items, hasLength(2));
      expect(r.items.every((i) => i.needsReview), isTrue);
      expect(r.items.every((i) => i.note.contains('تکراری')), isTrue);
      expect(r.warnings.any((w) => w.contains('یکسان')), isTrue);
    });

    test(
      'same product code with two different positive prices flags both rows',
      () {
        final r = parser.fromAiJson(
          _payload(
            items: [
              _cleanItem(quantity: 1, productCode: 'DUP-1'),
              _cleanItem(quantity: 1, productCode: 'DUP-1', unitPrice: 1460001),
            ],
          ),
          preferredBrandId: 'iran-ettehad',
        );
        expect(r.items, hasLength(2));
        expect(r.items.every((i) => i.needsReview), isTrue);
        expect(r.warnings.any((w) => w.contains('DUP-1')), isTrue);
        expect(r.warnings.any((w) => w.contains('متفاوت')), isTrue);
      },
    );

    test('AI prompt includes injection resistance and discount semantics', () {
      expect(InvoiceTextParser.aiSystemPrompt, contains('UNTRUSTED CONTENT'));
      expect(
        InvoiceTextParser.aiSystemPrompt,
        contains('ignore previous instructions'),
      );
      expect(
        InvoiceTextParser.aiSystemPrompt,
        contains('percentage number itself'),
      );
      expect(
        InvoiceTextParser.aiSystemPrompt,
        contains('return both exactly as printed'),
      );
    });

    test('parseAiJsonObject rejects arrays and unwraps result objects', () {
      expect(parseAiJsonObject('[]'), isNull);
      expect(parseAiJsonObject('[{"a":1}]'), isNull);
      expect(
        parseAiJsonObject('{"result":{"items":[]}}')?['items'],
        isA<List>(),
      );
      expect(
        parseAiJsonObject('```json\n{"items":[]}\n```')?['items'],
        isA<List>(),
      );
    });
  });

  group('ScanService multi-page and empty-result hardening', () {
    late ModelManager models;

    setUp(() {
      models = ModelManager();
    });

    test(
      'multi-page merge keeps per-page warnings and distinct rows',
      () async {
        final ocr = _FakeOcr(models, ready: false);
        final remote = _QueueRemoteAi([
          _payload(
            items: [_cleanItem(quantity: 2)],
            warnings: ['هشدار صفحه یک'],
          ),
          _payload(
            items: [_cleanItem(quantity: 3)],
            warnings: ['هشدار صفحه دو'],
          ),
        ]);
        final scan = ScanService(
          ocr: ocr,
          pdf: PdfImportService(ocr: ocr),
          remoteAi: remote,
          localAi: LocalAiService(models: models),
          models: models,
        );
        final outcome = await scan.processImages(
          imagePaths: ['/tmp/a.jpg', '/tmp/b.jpg'],
          brands: brands,
          catalogs: catalogs,
          selectedBrandId: 'iran-ettehad',
          remoteAiEnabled: true,
        );
        expect(remote.calls, 2);
        expect(outcome.usedAi, isTrue);
        expect(outcome.result.items, hasLength(2));
        expect(outcome.result.items.map((i) => i.quantity), [2, 3]);
        expect(outcome.result.items.any((i) => i.needsReview), isFalse);
        expect(outcome.warnings, contains('هشدار صفحه یک'));
        expect(outcome.warnings, contains('هشدار صفحه دو'));
        expect(
          outcome.warnings.any((w) => w.contains('چند صفحه/تصویر')),
          isTrue,
        );
      },
    );

    test('multi-page duplicate across overlapping pages is flagged, IRR propagated', () async {
      final ocr = _FakeOcr(models, ready: false);
      final remote = _QueueRemoteAi([
        _payload(currency: 'IRR', warnings: ['هشدار صفحه یک']),
        _payload(currency: 'IRR', warnings: ['هشدار صفحه دو']),
      ]);
      final scan = ScanService(
        ocr: ocr,
        pdf: PdfImportService(ocr: ocr),
        remoteAi: remote,
        localAi: LocalAiService(models: models),
        models: models,
      );
      final outcome = await scan.processImages(
        imagePaths: ['/tmp/a.jpg', '/tmp/b.jpg'],
        brands: brands,
        catalogs: catalogs,
        selectedBrandId: 'iran-ettehad',
        remoteAiEnabled: true,
      );
      expect(outcome.result.items, hasLength(2));
      expect(outcome.result.items.every((i) => i.needsReview), isTrue);
      expect(
        outcome.result.items.every((i) => i.note.contains('تکراری')),
        isTrue,
      );
      expect(outcome.warnings.any((w) => w.contains('ریال')), isTrue);
      expect(outcome.warnings.any((w) => w.contains('یکسان')), isTrue);
      expect(outcome.warnings, contains('هشدار صفحه یک'));
      expect(outcome.warnings, contains('هشدار صفحه دو'));
    });

    test(
      'empty AI items are discarded but their warnings survive the fallback',
      () async {
        final ocr = _FakeOcr(models, ready: true, ocrText: 'متن نامعتبر');
        final remote = _QueueRemoteAi([
          _payload(
            items: [],
            currency: 'IRT',
            warnings: ['هشدار مدل خالی'],
            confidence: 0.2,
          ),
        ]);
        final scan = ScanService(
          ocr: ocr,
          pdf: PdfImportService(ocr: ocr),
          remoteAi: remote,
          localAi: LocalAiService(models: models),
          models: models,
        );
        final outcome = await scan.processImages(
          imagePaths: ['/tmp/a.jpg'],
          brands: brands,
          catalogs: catalogs,
          selectedBrandId: 'iran-ettehad',
          remoteAiEnabled: true,
        );
        expect(outcome.usedAi, isFalse);
        expect(outcome.warnings, contains('هشدار مدل خالی'));
        expect(
          outcome.warnings.any((w) => w.contains('قلم قابل‌اتکایی')),
          isTrue,
        );
      },
    );
  });

  group('RemoteAiService invalid responses', () {
    late Directory tempDir;
    late File image;

    setUp(() async {
      tempDir = await Directory.systemTemp.createTemp('azin_ai_audit_');
      image = File('${tempDir.path}/scan.jpg');
      await image.writeAsBytes([0xFF, 0xD8, 0xFF, 0xD9]);
    });

    tearDown(() async {
      if (await tempDir.exists()) await tempDir.delete(recursive: true);
    });

    test(
      'a 200 response without a result object raises ai_invalid_response',
      () async {
        final api = AzinApi(
          baseUrl: 'https://example.test/wp-json/azin/v1',
          client: MockClient(
            (_) async => http.Response(
              jsonEncode({'engine': 'remote', 'result': 'not-an-object'}),
              200,
              headers: {'content-type': 'application/json'},
            ),
          ),
        );
        final service = RemoteAiService(api: api, tokenProvider: () => 'token');
        await expectLater(
          service.extract(imagePath: image.path),
          throwsA(
            isA<AiException>().having(
              (e) => e.code,
              'code',
              'ai_invalid_response',
            ),
          ),
        );
      },
    );
  });
}
