import 'dart:convert';

import 'package:azin_proforma/core/models/models.dart';
import 'package:azin_proforma/core/services/invoice_parser.dart';
import 'package:flutter_test/flutter_test.dart';

import 'helpers.dart';

Map<String, dynamic> _item({
  String description = 'زانویی ۹۰ درجه',
  String? rawName,
  String size = '6',
  String spec = 'درزدار سنگین',
  String productCode = '',
  Object? quantity = 2,
  Object? unitPrice = 1460000,
  Object? unit = 'عدد',
  Object? total,
  Object? needsReview = false,
  Object? confidence = 0.9,
  Object? page,
  Object? row,
  Object? bbox,
  Object? discount,
  Object? tax,
  bool includeConfidence = true,
  bool includeBboxKey = false,
}) => {
  'description': description,
  if (rawName != null) 'raw_name': rawName,
  'product_code': productCode,
  'size': size,
  'spec': spec,
  'quantity': quantity,
  'unit': unit,
  'unit_price': unitPrice,
  if (total != null) 'total': total,
  'needs_review': needsReview,
  if (includeConfidence) 'confidence': confidence,
  if (page != null) 'page': page,
  if (row != null) 'row': row,
  if (includeBboxKey || bbox != null) 'bbox': bbox,
  if (discount != null) 'discount': discount,
  if (tax != null) 'tax': tax,
};

Map<String, dynamic> _payload({
  List<Map<String, dynamic>>? items,
  String? currency = 'IRT',
  Object? confidence = 0.9,
  Object? subtotal,
  Object? total,
  Object? payable,
  Object? taxPercent,
  Object? discount,
  String? discountType,
  List<String> warnings = const [],
  Object? needsReview,
  Object? page,
  Object? totalPages,
  String? sellerName,
  String? sellerPhone,
  String? sellerAddress,
  String? paymentTerms,
  Object? verification,
  bool includeConfidence = true,
}) {
  final map = <String, dynamic>{
    'seller_name': sellerName ?? 'بازرگانی آذین',
    'seller_phone': sellerPhone ?? '02155555555',
    'seller_address': sellerAddress ?? 'تهران، خیابان آزادی',
    'customer_name': 'شرکت تست',
    'customer_phone': '09121234567',
    'customer_address': 'تهران',
    'invoice_number': 'AI-1405-1',
    'date': '1405/02/22',
    'items': items ?? [_item()],
    'warnings': warnings,
    if (currency != null) 'currency': currency,
    if (subtotal != null) 'subtotal': subtotal,
    if (total != null) 'total': total,
    if (payable != null) 'payable': payable,
    if (taxPercent != null) 'tax_percent': taxPercent,
    if (discount != null) 'discount': discount,
    if (discountType != null) 'discount_type': discountType,
    if (needsReview != null) 'needs_review': needsReview,
    if (page != null) 'page': page,
    if (totalPages != null) 'total_pages': totalPages,
    if (verification != null) 'verification': verification,
    if (paymentTerms != null) 'payment_terms': paymentTerms,
    if (includeConfidence) 'confidence': confidence,
  };
  return map;
}

void main() {
  final brands = testBrands();
  final catalogs = testCatalogs();
  late InvoiceTextParser parser;

  setUpAll(() {
    parser = InvoiceTextParser(brands: brands, catalogs: catalogs);
  });

  group('ExtractionResult V4 fields', () {
    test('seller, currency, page/total pages and top-level needs_review map through', () {
      final r = parser.fromAiJson(
        _payload(page: 2, totalPages: 3, needsReview: false, confidence: 0.93),
        preferredBrandId: 'iran-ettehad',
      );
      expect(r.sellerName, 'بازرگانی آذین');
      expect(r.sellerPhone, '02155555555');
      expect(r.sellerAddress, 'تهران، خیابان آزادی');
      expect(r.currency, 'IRT');
      expect(r.page, 2);
      expect(r.totalPages, 3);
      expect(r.needsReview, isFalse);
      expect(r.items.single.needsReview, isFalse);
      expect(r.confidence, 0.93);
    });

    test('missing seller/page metadata keeps safe defaults', () {
      final payload = _payload()
        ..remove('seller_name')
        ..remove('seller_phone')
        ..remove('seller_address')
        ..remove('page')
        ..remove('total_pages');
      final r = parser.fromAiJson(payload, preferredBrandId: 'iran-ettehad');
      expect(r.sellerName, '');
      expect(r.sellerPhone, '');
      expect(r.sellerAddress, '');
      expect(r.page, 0);
      expect(r.totalPages, 0);
      expect(r.needsReview, isFalse);
    });

    test(
      'payment_terms is extracted, serialized and preserved in draft meta',
      () {
        final r = parser.fromAiJson(
          _payload(paymentTerms: 'نقدی — ۳۰ روزه'),
          preferredBrandId: 'iran-ettehad',
        );
        expect(r.paymentTerms, 'نقدی — ۳۰ روزه');
        final round = ExtractionResult.fromJson(
          jsonDecode(jsonEncode(r.toJson())) as Map<String, dynamic>,
        );
        expect(round.paymentTerms, 'نقدی — ۳۰ روزه');
        final draft = r.toDraft(fallbackBrand: brands.first);
        expect(draft.meta['payment_terms'], 'نقدی — ۳۰ روزه');
        final missing = parser.fromAiJson(
          _payload(),
          preferredBrandId: 'iran-ettehad',
        );
        expect(missing.paymentTerms, isEmpty);
      },
    );

    test('explicit truthy top-level needs_review is preserved', () {
      for (final raw in [true, 'true', '1', 'yes']) {
        final r = parser.fromAiJson(
          _payload(needsReview: raw),
          preferredBrandId: 'iran-ettehad',
        );
        expect(r.needsReview, isTrue, reason: 'needs_review=$raw');
        // Top-level flag alone does not silently flip every row.
        expect(r.items.single.needsReview, isFalse);
      }
    });

    test('currency is preserved: IRT, IRR (flagged), omitted, unsupported', () {
      final irt = parser.fromAiJson(
        _payload(currency: 'IRT'),
        preferredBrandId: 'iran-ettehad',
      );
      expect(irt.currency, 'IRT');
      expect(irt.needsReview, isFalse);

      final rial = parser.fromAiJson(
        _payload(currency: 'IRR'),
        preferredBrandId: 'iran-ettehad',
      );
      expect(rial.currency, 'IRR');
      expect(rial.items.single.needsReview, isTrue);
      expect(rial.warnings.any((w) => w.contains('ریال')), isTrue);

      final omitted = parser.fromAiJson(
        _payload(currency: null),
        preferredBrandId: 'iran-ettehad',
      );
      expect(omitted.currency, '');
      expect(omitted.needsReview, isFalse);

      final unknown = parser.fromAiJson(
        _payload(currency: 'USD'),
        preferredBrandId: 'iran-ettehad',
      );
      expect(unknown.currency, 'USD');
      expect(unknown.items.single.needsReview, isTrue);
    });

    test(
      'page/row context falls back to the part page and 1-based row order',
      () {
        final r = parser.fromAiJson(
          _payload(
            page: 2,
            totalPages: 4,
            items: [
              _item(row: 7),
              _item(description: 'سه راهی ۶ اینچ', size: '6'),
            ],
          ),
          preferredBrandId: 'iran-ettehad',
        );
        expect(r.items, hasLength(2));
        expect(r.items[0].page, 2);
        expect(r.items[0].row, 7);
        expect(r.items[1].page, 2);
        expect(r.items[1].row, 2);
        expect(r.page, 2);
        expect(r.totalPages, 4);
      },
    );

    test('single-page payload without total_pages infers total_pages=1 when page is known', () {
      final r = parser.fromAiJson(
        _payload(page: 1),
        preferredBrandId: 'iran-ettehad',
      );
      expect(r.page, 1);
      expect(r.totalPages, 1);
    });
  });

  group('InvoiceItem V4 fields', () {
    test('raw_name, confidence, page, row and valid bbox are preserved', () {
      final r = parser.fromAiJson(
        _payload(
          page: 1,
          totalPages: 1,
          items: [
            _item(
              rawName: 'زانویی ۹۰ درجه اصلی',
              confidence: 0.86,
              page: 1,
              row: 3,
              bbox: {'x': 0.1, 'y': 0.2, 'w': 0.5, 'h': 0.1},
            ),
          ],
        ),
        preferredBrandId: 'iran-ettehad',
      );
      final item = r.items.single;
      expect(item.description, 'زانویی ۹۰ درجه');
      expect(item.rawName, 'زانویی ۹۰ درجه اصلی');
      expect(item.confidence, 0.86);
      expect(item.page, 1);
      expect(item.row, 3);
      expect(item.bbox, isNotNull);
      expect(item.bbox!.x, 0.1);
      expect(item.bbox!.y, 0.2);
      expect(item.bbox!.w, 0.5);
      expect(item.bbox!.h, 0.1);
      expect(item.bbox!.isValid, isTrue);
      expect(item.needsReview, isFalse);
      expect(r.warnings, isEmpty);
    });

    test('raw_name fallback keeps the row and forces review', () {
      final r = parser.fromAiJson(
        _payload(
          items: [_item(description: '', rawName: 'زانو ۹۰ درجه ۶ اینچ')],
        ),
        preferredBrandId: 'iran-ettehad',
      );
      final item = r.items.single;
      expect(item.description, 'زانو ۹۰ درجه ۶ اینچ');
      expect(item.rawName, 'زانو ۹۰ درجه ۶ اینچ');
      expect(item.needsReview, isTrue);
      expect(item.note, contains('raw_name'));
      expect(r.needsReview, isTrue);
    });

    test('rawName defaults to description when raw_name is absent', () {
      final r = parser.fromAiJson(
        _payload(items: [_item(rawName: null)]),
        preferredBrandId: 'iran-ettehad',
      );
      expect(r.items.single.rawName, 'زانویی ۹۰ درجه');
    });

    test('bbox accepts a 4-element list and rejects invalid boxes without fabricating one', () {
      final listBox = parser.fromAiJson(
        _payload(
          items: [
            _item(bbox: [0.05, 0.1, 0.4, 0.2]),
          ],
        ),
        preferredBrandId: 'iran-ettehad',
      );
      expect(listBox.items.single.bbox, isNotNull);
      expect(listBox.items.single.bbox!.h, 0.2);
      expect(listBox.items.single.needsReview, isFalse);

      for (final bad in [
        {'x': 0.8, 'y': 0.2, 'w': 0.5, 'h': 0.1}, // x+w > 1
        {'x': -0.1, 'y': 0.2, 'w': 0.2, 'h': 0.1}, // negative
        {'x': 0.1, 'y': 0.2, 'w': 0, 'h': 0.1}, // zero width
        'not-a-box',
        [0.1, 0.2, 0.5],
      ]) {
        final r = parser.fromAiJson(
          _payload(items: [_item(bbox: bad, includeBboxKey: true)]),
          preferredBrandId: 'iran-ettehad',
        );
        expect(r.items.single.bbox, isNull, reason: 'bbox=$bad');
        expect(r.items.single.needsReview, isTrue, reason: 'bbox=$bad');
        expect(r.items.single.note, contains('bbox'), reason: 'bbox=$bad');
      }
    });

    test('missing bbox is simply null and does not flag the row', () {
      final r = parser.fromAiJson(
        _payload(items: [_item()]),
        preferredBrandId: 'iran-ettehad',
      );
      expect(r.items.single.bbox, isNull);
      expect(r.items.single.needsReview, isFalse);
    });

    test('row discount/tax are preserved for audit, force review, and never change totals', () {
      final r = parser.fromAiJson(
        _payload(
          items: [
            _item(
              quantity: 2,
              unitPrice: 1460000,
              discount: 50000,
              tax: 9000,
              total: 2920000,
            ),
          ],
          subtotal: 2920000,
          total: 2920000,
          payable: 2920000,
        ),
        preferredBrandId: 'iran-ettehad',
      );
      final item = r.items.single;
      expect(item.discount, 50000);
      expect(item.tax, 9000);
      expect(item.total, 2920000); // row total unchanged, discount not applied
      expect(item.needsReview, isTrue);
      expect(item.note, contains('تخفیف'));
      expect(r.needsReview, isTrue);
      expect(r.warnings.any((w) => w.contains('تخفیف/مالیات ردیفی')), isTrue);
    });

    test('invalid row discount/tax do not crash and flag the row', () {
      final r = parser.fromAiJson(
        _payload(items: [_item(discount: 'abc', tax: -5)]),
        preferredBrandId: 'iran-ettehad',
      );
      final item = r.items.single;
      expect(item.discount, isNull);
      expect(item.tax, isNull);
      expect(item.needsReview, isTrue);
    });

    test('item-level confidence accepts 0..1 and percentage forms; invalid becomes null', () {
      final ok = parser.fromAiJson(
        _payload(items: [_item(confidence: 0.75)]),
        preferredBrandId: 'iran-ettehad',
      );
      expect(ok.items.single.confidence, 0.75);

      final pct = parser.fromAiJson(
        _payload(items: [_item(confidence: 82)]),
        preferredBrandId: 'iran-ettehad',
      );
      expect(pct.items.single.confidence, 0.82);

      final bad = parser.fromAiJson(
        _payload(items: [_item(confidence: 150)]),
        preferredBrandId: 'iran-ettehad',
      );
      expect(bad.items.single.confidence, isNull);
      // Missing/invalid row confidence stays null; the server remains the
      // authority for flagging it.
      expect(bad.items.single.needsReview, isFalse);
    });
  });

  group('Gateway verification handling in the app parser', () {
    test('disagreed verification flags all rows, names differing fields and keeps primary values', () {
      final payload = _payload(
        items: [
          _item(quantity: 2, unitPrice: 1460000, total: 2920000),
          _item(description: 'سه راهی ۶ اینچ', size: '6', quantity: 1),
        ],
        subtotal: 4380000,
        taxPercent: 10,
        total: 4818000,
        payable: 4818000,
        warnings: ['اختلاف بازبین در فیلدهای: total'],
        verification: {
          'status': 'disagreed',
          'model': 'glm-5.4',
          'latency_ms': 900,
          'mismatches': [
            {'field': 'total', 'primary': 4818000, 'verifier': 4800000},
          ],
        },
      );
      final r = parser.fromAiJson(payload, preferredBrandId: 'iran-ettehad');
      expect(r.verificationStatus, 'disagreed');
      expect(r.verificationModel, 'glm-5.4');
      expect(r.verificationDisagreed, isTrue);
      expect(r.verificationMismatches, hasLength(1));
      expect(r.verificationMismatches.single['field'], 'total');
      expect(r.items.every((item) => item.needsReview), isTrue);
      expect(r.needsReview, isTrue);
      // Primary values are retained (never replaced by the verifier).
      expect(r.extractedTotal, 4818000);
      expect(r.items.first.unitPrice, 1460000);
      // The server warning is kept and no duplicate warning is invented.
      expect(r.warnings, contains('اختلاف بازبین در فیلدهای: total'));
      expect(r.warnings.where((w) => w.contains('اختلاف')).length, 1);
    });

    test('disagreed verification without a server warning gets a Persian warning naming fields', () {
      final r = parser.fromAiJson(
        _payload(
          verification: {
            'status': 'disagreed',
            'model': 'glm-5.4',
            'latency_ms': 800,
            'mismatches': [
              {'field': 'total', 'primary': 2920000, 'verifier': 2900000},
              {'field': 'invoice_number', 'primary': 'A1', 'verifier': 'A2'},
              {'field': 'product_code', 'primary': 'X', 'verifier': 'Y'},
            ],
          },
        ),
        preferredBrandId: 'iran-ettehad',
      );
      expect(r.verificationDisagreed, isTrue);
      expect(r.items.single.needsReview, isTrue);
      expect(r.needsReview, isTrue);
      final warning = r.warnings.firstWhere((w) => w.contains('اختلاف'));
      expect(warning, contains('جمع کل'));
      expect(warning, contains('شماره فاکتور'));
      expect(warning, contains('کد کالا'));
      expect(warning, contains('مدل اصلی'));
    });

    test('mismatches without a status still force review (status normalized to disagreed)', () {
      final r = parser.fromAiJson(
        _payload(
          verification: {
            'status': 'agreed',
            'model': 'glm-5.4',
            'mismatches': [
              {'field': 'quantity', 'primary': 2, 'verifier': 3},
            ],
          },
        ),
        preferredBrandId: 'iran-ettehad',
      );
      expect(r.verificationStatus, 'disagreed');
      expect(r.items.single.needsReview, isTrue);
      expect(r.needsReview, isTrue);
    });

    test('unavailable verifier sets top-level review + warning but keeps output and row flags', () {
      final r = parser.fromAiJson(
        _payload(
          verification: {
            'status': 'unavailable',
            'model': 'glm-5.4',
            'latency_ms': 0,
            'mismatches': [],
          },
        ),
        preferredBrandId: 'iran-ettehad',
      );
      expect(r.items.single.needsReview, isFalse);
      expect(r.needsReview, isTrue);
      expect(r.needsAi, isFalse);
      expect(r.confidence, 0.9);
      expect(r.warnings.any((w) => w.contains('بازبین')), isTrue);
      expect(r.extractedTotal, isNull);
    });

    test('agreed verification does not add review flags or warnings', () {
      final r = parser.fromAiJson(
        _payload(
          verification: {
            'status': 'agreed',
            'model': 'glm-5.4',
            'latency_ms': 700,
            'mismatches': [],
          },
        ),
        preferredBrandId: 'iran-ettehad',
      );
      expect(r.needsReview, isFalse);
      expect(r.items.single.needsReview, isFalse);
      expect(r.warnings, isEmpty);
      expect(r.verificationStatus, 'agreed');
    });

    test('agreed_empty marks an empty result for review', () {
      final r = parser.fromAiJson(
        _payload(
          items: [],
          confidence: 0.2,
          verification: {
            'status': 'agreed_empty',
            'model': 'glm-5.4',
            'mismatches': [],
          },
        ),
        preferredBrandId: 'iran-ettehad',
      );
      expect(r.items, isEmpty);
      expect(r.needsReview, isTrue);
      expect(r.needsAi, isTrue);
      expect(r.warnings.any((w) => w.contains('قابل‌اتکا')), isTrue);
    });

    test(
      'verification is also read from the _verification metadata envelope',
      () {
        final payload = _payload()
          ..['_verification'] = {
            'status': 'disagreed',
            'model': 'glm-5.4',
            'mismatches': [
              {
                'field': 'date',
                'primary': '1405/01/01',
                'verifier': '1405/01/02',
              },
            ],
          };
        final r = parser.fromAiJson(payload, preferredBrandId: 'iran-ettehad');
        expect(r.verificationDisagreed, isTrue);
        expect(r.items.single.needsReview, isTrue);
        expect(r.warnings.any((w) => w.contains('تاریخ')), isTrue);
      },
    );
  });

  group('ExtractionResult serialization', () {
    test('toJson/fromJson round-trips every field (history contract)', () {
      final original = parser
          .fromAiJson(
            _payload(
              page: 2,
              totalPages: 3,
              needsReview: true,
              items: [
                _item(
                  rawName: 'زنو ۹۰',
                  confidence: 0.71,
                  page: 2,
                  row: 1,
                  bbox: {'x': 0.1, 'y': 0.2, 'w': 0.5, 'h': 0.1},
                  discount: 1000,
                  tax: 500,
                  total: 2920000,
                ),
              ],
              subtotal: 2920000,
              taxPercent: 10,
              total: 3212000,
              payable: 3212000,
              verification: {
                'status': 'agreed',
                'model': 'glm-5.4',
                'latency_ms': 800,
                'mismatches': [],
              },
            ),
            preferredBrandId: 'iran-ettehad',
          )
          .copyWith(
            sellerName: 'فروشنده تست',
            sellerPhone: '02111111111',
            sellerAddress: 'آدرس فروشنده',
            currency: 'IRT',
            documentDate: '1405/02/22',
            validUntil: DateTime.utc(2026, 5, 1),
            extractedTotal: 3212000,
            notes: 'یادداشت',
            warnings: const ['هشدار'],
            brandId: 'azin',
            brandName: 'آذین',
          );

      final json =
          jsonDecode(jsonEncode(original.toJson())) as Map<String, dynamic>;
      final restored = ExtractionResult.fromJson(json);
      expect(restored.sellerName, 'فروشنده تست');
      expect(restored.sellerPhone, '02111111111');
      expect(restored.sellerAddress, 'آدرس فروشنده');
      expect(restored.currency, 'IRT');
      expect(restored.page, 2);
      expect(restored.totalPages, 3);
      expect(restored.needsReview, isTrue);
      expect(restored.documentDate, '1405/02/22');
      expect(restored.validUntil, DateTime.utc(2026, 5, 1));
      expect(restored.extractedTotal, 3212000);
      expect(restored.notes, 'یادداشت');
      expect(restored.warnings, contains('هشدار'));
      expect(restored.verificationStatus, 'agreed');
      expect(restored.verificationModel, 'glm-5.4');
      expect(restored.brandId, 'azin');
      expect(restored.brandName, 'آذین');
      final item = restored.items.single;
      expect(item.rawName, 'زنو ۹۰');
      expect(item.confidence, 0.71);
      expect(item.page, 2);
      expect(item.row, 1);
      expect(item.bbox, isNotNull);
      expect(item.bbox!.x, 0.1);
      expect(item.discount, 1000);
      expect(item.tax, 500);
      expect(item.needsReview, isTrue);
      // Second round-trip is stable.
      expect(restored.toJson(), original.toJson());
    });

    test('copyWith preserves all fields it does not override', () {
      final base = parser
          .fromAiJson(
            _payload(
              page: 1,
              totalPages: 2,
              items: [
                _item(bbox: {'x': 0.1, 'y': 0.2, 'w': 0.5, 'h': 0.1}),
              ],
              verification: {
                'status': 'agreed',
                'model': 'glm-5.4',
                'mismatches': [],
              },
            ),
            preferredBrandId: 'iran-ettehad',
          )
          .copyWith(
            sellerName: 'فروشنده',
            currency: 'IRT',
            documentDate: '1405/02/22',
          );
      final copy = base.copyWith(needsReview: true);
      expect(copy.sellerName, 'فروشنده');
      expect(copy.currency, 'IRT');
      expect(copy.documentDate, '1405/02/22');
      expect(copy.page, 1);
      expect(copy.totalPages, 2);
      expect(copy.verificationStatus, 'agreed');
      expect(copy.items.single.bbox, isNotNull);
      expect(copy.needsReview, isTrue);
    });

    test('legacy ExtractionResult JSON (v3 fields only) still parses', () {
      final legacy = <String, dynamic>{
        'customer': {'name': 'خریدار', 'phone': '09120000000', 'address': ''},
        'items': [
          {
            'description': 'زانویی ۹۰ درجه',
            'quantity': 1,
            'unit': 'عدد',
            'unit_price': 1000,
          },
        ],
        'invoice_number': 'OLD-1',
        'confidence': 0.5,
        'warnings': <String>[],
        'engine': 'ocr',
        'raw_text': 'متن',
      };
      final result = ExtractionResult.fromJson(legacy);
      expect(result.customer.name, 'خریدار');
      expect(result.items.single.total, 1000);
      expect(result.items.single.rawName, 'زانویی ۹۰ درجه');
      expect(result.items.single.confidence, isNull);
      expect(result.items.single.bbox, isNull);
      expect(result.sellerName, '');
      expect(result.page, 0);
      expect(result.totalPages, 0);
      expect(result.needsReview, isFalse);
      expect(result.verification, isNull);
    });
  });

  group('Remote AI config models', () {
    test('RemoteAiInfo parses the V4 /app/config shape', () {
      final info = RemoteAiInfo.fromJson({
        'enabled': true,
        'provider': 'opencode_go',
        'model': 'deepseek-v4.1-flash',
        'fallback_models': 'gemini-4-argon, glm-5.4',
        'verifier_model': 'glm-5.4',
        'verify_threshold': 0.9,
        'max_attempts': 5,
        'max_ai_pages': 20,
        'models': [
          {
            'id': 'deepseek-v4.1-flash',
            'label': 'DeepSeek V4.1 Flash',
            'role': 'primary',
            'provider': 'opencode_go',
          },
          {
            'id': 'gemini-4-argon',
            'label': 'Gemini 4 Argon',
            'role': 'fallback',
          },
          {'id': 'glm-5.4', 'label': 'GLM 5.4', 'role': 'verifier'},
          {'id': 'kimi-k3.2-flash', 'label': 'Kimi', 'role': 'something-else'},
        ],
      });
      expect(info.enabled, isTrue);
      expect(info.provider, 'opencode_go');
      expect(info.model, 'deepseek-v4.1-flash');
      expect(info.fallbackModels, ['gemini-4-argon', 'glm-5.4']);
      expect(info.verifierModel, 'glm-5.4');
      expect(info.verifyThreshold, 0.9);
      expect(info.maxAttempts, 5);
      expect(info.maxAiPages, 20);
      expect(info.models, hasLength(4));
      expect(info.models[0].role, 'primary');
      expect(info.models[0].isPrimary, isTrue);
      expect(info.models[1].role, 'fallback');
      expect(info.models[2].role, 'verifier');
      expect(info.models[3].role, 'optional'); // unknown normalized
      expect(info.availableModelIds, [
        'deepseek-v4.1-flash',
        'gemini-4-argon',
        'glm-5.4',
        'kimi-k3.2-flash',
      ]);
      expect(info.defaultModelId, 'deepseek-v4.1-flash');
      expect(info.modelById('glm-5.4')?.label, 'GLM 5.4');
    });

    test('v3 remote_ai shape keeps V4 defaults', () {
      final info = RemoteAiInfo.fromJson({
        'enabled': true,
        'provider': 'openai_compatible',
        'model': 'custom-vision',
      });
      expect(info.models, isEmpty);
      expect(info.fallbackModels, isEmpty);
      expect(info.verifierModel, '');
      expect(info.verifyThreshold, 0.85);
      expect(info.maxAttempts, 4);
      expect(info.maxAiPages, 15);
      expect(info.defaultModelId, 'custom-vision');
    });

    test('malformed config values are clamped and disabled config is safe', () {
      final info = RemoteAiInfo.fromJson({
        'enabled': false,
        'verify_threshold': 'not-a-number',
        'max_attempts': 99,
        'max_ai_pages': -3,
        'fallback_models': ['a', 'a', ' ', 'b'],
      });
      expect(info.enabled, isFalse);
      expect(info.verifyThreshold, 0.85);
      expect(info.maxAttempts, 6);
      expect(info.maxAiPages, 1);
      expect(info.fallbackModels, ['a', 'b']);
      expect(info.defaultModelId, isNull);
    });

    test('AppConfig model config round-trips through toJson/fromJson', () {
      final config = AppConfig.fromJson({
        'app': {'name': 'اپ تست', 'brand': 'برند تست', 'min_android_api': 26},
        'catalog': {'version': 'v1', 'variant_count': 10},
        'models': {
          'ocr': <Map<String, dynamic>>[],
          'local_ai': <Map<String, dynamic>>[],
          'remote_ai': {
            'enabled': true,
            'provider': 'opencode_go',
            'model': 'deepseek-v4.1-flash',
            'models': [
              {'id': 'deepseek-v4.1-flash', 'label': 'DS', 'role': 'primary'},
              {'id': 'glm-5.4', 'label': 'GLM', 'role': 'verifier'},
            ],
            'fallback_models': ['gemini-4-argon'],
            'verifier_model': 'glm-5.4',
            'verify_threshold': 0.8,
            'max_attempts': 3,
            'max_ai_pages': 12,
          },
        },
        'endpoints': {'ai_extract': '/ai/extract'},
      });
      final json =
          jsonDecode(jsonEncode(config.toJson())) as Map<String, dynamic>;
      final restored = AppConfig.fromJson(json);
      expect(restored.appName, 'اپ تست');
      expect(restored.brandName, 'برند تست');
      expect(restored.minAndroidApi, 26);
      expect(restored.models.remoteAi.enabled, isTrue);
      expect(restored.models.remoteAi.models, hasLength(2));
      expect(restored.models.remoteAi.models[1].role, 'verifier');
      expect(restored.models.remoteAi.fallbackModels, ['gemini-4-argon']);
      expect(restored.models.remoteAi.verifierModel, 'glm-5.4');
      expect(restored.models.remoteAi.verifyThreshold, 0.8);
      expect(restored.models.remoteAi.maxAttempts, 3);
      expect(restored.models.remoteAi.maxAiPages, 12);
      expect(restored.endpoints['ai_extract'], '/ai/extract');
    });
  });

  group('ItemBBox', () {
    test('validity requires finite 0..1 edges with positive area', () {
      expect(const ItemBBox(x: 0, y: 0, w: 1, h: 1).isValid, isTrue);
      expect(const ItemBBox(x: 0.1, y: 0.2, w: 0.5, h: 0.3).isValid, isTrue);
      expect(const ItemBBox(x: 0.8, y: 0.2, w: 0.5, h: 0.3).isValid, isFalse);
      expect(const ItemBBox(x: -0.01, y: 0.2, w: 0.5, h: 0.3).isValid, isFalse);
      expect(const ItemBBox(x: 0.1, y: 0.2, w: 0, h: 0.3).isValid, isFalse);
      expect(
        const ItemBBox(x: 0.1, y: 0.2, w: double.nan, h: 0.3).isValid,
        isFalse,
      );
    });

    test('tryParse accepts map and list, rejects junk', () {
      final fromMap = ItemBBox.tryParse({
        'x': 0.1,
        'y': 0.2,
        'w': 0.3,
        'h': 0.4,
      });
      expect(fromMap, isNotNull);
      expect(fromMap!.toJson(), {'x': 0.1, 'y': 0.2, 'w': 0.3, 'h': 0.4});
      final fromList = ItemBBox.tryParse([0.1, 0.2, 0.3, 0.4]);
      expect(fromList, isNotNull);
      expect(fromList!.w, 0.3);
      expect(ItemBBox.tryParse(null), isNull);
      expect(ItemBBox.tryParse('{"x":1}'), isNull);
      expect(ItemBBox.tryParse([0.1, 0.2, 0.3]), isNull);
      expect(ItemBBox.tryParse({'x': 2, 'y': 0, 'w': 0.1, 'h': 0.1}), isNull);
    });
  });
}
