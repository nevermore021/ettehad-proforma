import 'package:azin_proforma/core/models/models.dart';
import 'package:azin_proforma/core/services/ai_service.dart';
import 'package:azin_proforma/core/services/invoice_parser.dart';
import 'package:flutter_test/flutter_test.dart';

import 'helpers.dart';

void main() {
  final brands = testBrands();
  final catalogs = testCatalogs();
  late InvoiceTextParser parser;
  late CatalogMatcher matcher;

  setUpAll(() {
    parser = InvoiceTextParser(brands: brands, catalogs: catalogs);
    matcher = CatalogMatcher(brands: brands, catalogs: catalogs);
  });

  Map<String, dynamic> aiResponse({
    List<Map<String, dynamic>>? items,
    String name = 'شرکت تأسیسات مکانیکی پارس',
    String phone = '09121234567',
    int? discount,
    int? shipping,
    num? taxPercent,
    int? total,
    num confidence = 0.9,
  }) => {
    'customer_name': name,
    'customer_phone': phone,
    'customer_address': 'تهران، خیابان ولیعصر',
    'invoice_number': 'AI-1405-001',
    'date': '1405/02/22',
    'items':
        items ??
        [
          {
            'description': 'زانویی ۹۰ درجه',
            'size': '6',
            'spec': 'درزدار سنگین',
            'quantity': 2,
            'unit': 'عدد',
            'unit_price': 1460000,
            'needs_review': false,
          },
        ],
    'discount': discount,
    'shipping': shipping,
    'tax_percent': taxPercent,
    'total': total,
    'notes': 'تحویل درب کارگاه',
    'confidence': confidence,
  };

  group('Catalog matcher', () {
    test('matches Persian elbow 90° size 6 to the real Iran Ettehad row', () {
      final match = matcher.match(
        'زانویی ۹۰ درجه ۶ اینچ درزدار سنگین',
        preferredBrandId: 'iran-ettehad',
      );
      expect(match, isNotNull);
      expect(match!.category.id, 'elbow-90');
      expect(match.variant.size.replaceAll('"', ''), '6');
      expect(match.price, 1460000);
      expect(match.specLabel, contains('درزدار'));
    });

    test('matches Persian nipple with mānismān spec', () {
      final match = matcher.match(
        'سردنده ۲ اینچ مانیسمان',
        preferredBrandId: 'iran-ettehad',
      );
      expect(match, isNotNull);
      expect(match!.category.id, 'nipple');
      expect(match.price, 290000);
    });

    test('matches cap with light/heavy distinction', () {
      final match = matcher.match(
        'کپ ۲ اینچ سنگین',
        preferredBrandId: 'iran-ettehad',
      );
      expect(match, isNotNull);
      expect(match!.category.id, 'cap');
      expect(match.variant.size, '2');
      expect(match.price, 120000);
    });

    test('returns null for nonsense product text', () {
      expect(
        matcher.match(
          'توضیحات متفرقه یک سند اداری',
          preferredBrandId: 'iran-ettehad',
        ),
        isNull,
      );
    });

    test('preferred brand never fabricates an overlapping category when its catalog lacks it', () {
      final match = matcher.match(
        'زانویی ۹۰ درجه ۶ اینچ',
        preferredBrandId: 'newpipe',
      );
      // Newpipe's catalog has no steel elbow category. A match may still come
      // from another verified catalog, but it must be a real category/variant
      // from that brand's own file — never an invented Newpipe price.
      if (match != null) {
        expect(match.brandId, isNot('newpipe'));
        expect(
          catalogs[match.brandId]!.categories.any(
            (c) => c.id == match.category.id,
          ),
          isTrue,
        );
        expect(
          match.category.variants.any((v) => v.id == match.variant.id),
          isTrue,
        );
      }
    });
  });

  group('Deterministic parser', () {
    test('empty text yields empty result requiring AI', () {
      final r = parser.parse('', engine: 'tesseract', ocrQuality: 0);
      expect(r.items, isEmpty);
      expect(r.needsAi, isTrue);
      expect(r.confidence, lessThan(0.2));
    });

    test('garbage Latin wall with no keywords/prices requires AI', () {
      final r = parser.parse(
        'lorem ipsum dolor sit amet consectetur adipiscing elit',
        engine: 'tesseract',
        ocrQuality: 0.4,
      );
      expect(r.items, isEmpty);
      expect(r.needsAi, isTrue);
    });

    test('detects Azin brand from header text', () {
      final r = parser.parse(
        'پیش‌فاکتور فروش\nآذین لوله\nلیست قیمت',
        engine: 'tesseract',
      );
      expect(r.brandId, 'azin');
      expect(r.brandName, contains('آذین'));
    });

    test('detects Newpipe brand from header text', () {
      final r = parser.parse(
        'پیش‌فاکتور فروش\nنیوپایپ\nلیست قیمت',
        engine: 'tesseract',
      );
      expect(r.brandId, 'newpipe');
    });

    test('falls back to selected brand when text has no brand', () {
      final r = parser.parse(
        '',
        engine: 'tesseract',
        preferredBrandId: 'newpipe',
      );
      expect(r.brandId, 'newpipe');
      expect(r.brandName, 'نیوپایپ');
    });

    test(
      'extracts customer, phone, invoice number and date from clean text',
      () {
        const raw = '''
پیش‌فاکتور فروش
شماره فاکتور: PF-1405-001
تاریخ: 1405/02/22
خریدار: شرکت تأسیسات مکانیکی پارس
نشانی: تهران، خیابان ولیعصر، پلاک ۱۲
تلفن: 09121234567
''';
        final r = parser.parse(
          raw,
          engine: 'tesseract',
          preferredBrandId: 'iran-ettehad',
        );
        expect(r.invoiceNumber, 'PF-1405-001');
        expect(r.documentDate, '1405/02/22');
        expect(r.customer.name, contains('پارس'));
        expect(r.customer.phone, '09121234567');
        expect(r.customer.address, contains('تهران'));
      },
    );

    test(
      'extracts a priced catalog item line and keeps numeric total consistent',
      () {
        const raw = '''
پیش‌فاکتور فروش
خریدار: شرکت پارس
تلفن: 09121234567
1 زانویی 90 درجه 6 اینچ درزدار سنگین 2 عدد 1,460,000 2,920,000
جمع کل: 2,920,000
''';
        final r = parser.parse(
          raw,
          engine: 'tesseract',
          preferredBrandId: 'iran-ettehad',
          ocrQuality: 0.85,
        );
        expect(r.items, isNotEmpty);
        final elbow = r.items.firstWhere(
          (i) => i.catalogId.contains('elbow90-6'),
          orElse: () => r.items.first,
        );
        expect(elbow.description, isNotEmpty);
        expect(elbow.quantity, greaterThan(0));
        expect(elbow.unitPrice, 1460000);
        expect(elbow.total, elbow.quantity * elbow.unitPrice);
        expect(r.extractedTotal, 2920000);
      },
    );

    test(
      'unmatched product with explicit price is kept but flagged for review',
      () {
        const raw = '''
خریدار: شرکت پارس
1 فلنج خاص ۱۰ اینچ 2 عدد 850,000 1,700,000
جمع کل: 1,700,000
''';
        final r = parser.parse(
          raw,
          engine: 'tesseract',
          preferredBrandId: 'iran-ettehad',
          ocrQuality: 0.7,
        );
        expect(r.items, isNotEmpty);
        final item = r.items.first;
        expect(item.catalogId, isEmpty);
        expect(item.needsReview, isTrue);
        expect(item.unitPrice, 850000);
        expect(r.brandId, 'iran-ettehad');
      },
    );

    test(
      'catalog item without any OCR price is priced from catalog and flagged',
      () {
        const raw = '''
خریدار: شرکت پارس
تلفن: 09121234567
زانویی ۹۰ درجه ۶ اینچ درزدار سنگین ۲ عدد
''';
        final r = parser.parse(
          raw,
          engine: 'tesseract',
          preferredBrandId: 'iran-ettehad',
          ocrQuality: 0.4,
        );
        expect(r.items, isNotEmpty);
        final item = r.items.first;
        expect(item.catalogId, contains('elbow'));
        expect(item.unitPrice, greaterThan(0));
        expect(item.needsReview, isTrue);
        expect(r.needsAi, isTrue);
      },
    );

    test('Persian-digit thousands separators are accepted by the parser', () {
      const raw = '''
خریدار: شرکت پارس
تلفن: ۰۹۱۲۱۲۳۴۵۶۷
۱ زانویی ۹۰ درجه ۶ اینچ درزدار سنگین ۲ عدد ۱٬۴۶۰٬۰۰۰ ۲٬۹۲۰٬۰۰۰
جمع کل: ۲٬۹۲۰٬۰۰۰
''';
      final r = parser.parse(
        raw,
        engine: 'tesseract',
        preferredBrandId: 'iran-ettehad',
        ocrQuality: 0.9,
      );
      expect(r.items, isNotEmpty);
      expect(r.items.first.unitPrice, 1460000);
      expect(r.extractedTotal, 2920000);
    });

    test(
      'Persian-digit-OCR invoice with unreadable amounts is flagged needsAi',
      () {
        const raw = '''
پیش‌فاکتور فروش
خریدار: شرکت تأسیسات مکانیکی پارس
نشانی: تهران، خیابان ولیعصر
تلفن: ۰۹۱۲۱۲۳۴۵۶۷
زانویی ۹۰ درجه ۶ اینچ درزدار ۴ عدد
سه راهی ۶ اینچ مانیسمان ۲ عدد
جمع ۳
''';
        final r = parser.parse(
          raw,
          engine: 'tesseract',
          preferredBrandId: 'iran-ettehad',
          ocrQuality: 0.3,
        );
        expect(r.needsAi, isTrue);
        expect(r.warnings, isNotEmpty);
      },
    );

    test(
      'discount, shipping and tax percent extraction from printed labels',
      () {
        const raw = '''
خریدار: شرکت پارس
تلفن: 09121234567
زانویی 90 درجه 6 اینچ درزدار سنگین 2 عدد 1,460,000 2,920,000
تخفیف 10%
هزینه حمل 50,000
مالیات بر ارزش افزوده 9%
جمع کل: 3,232,800
''';
        final r = parser.parse(
          raw,
          engine: 'tesseract',
          preferredBrandId: 'iran-ettehad',
        );
        expect(r.items, isNotEmpty);
        expect(r.discountType, 'percent');
        expect(r.discountValue, 10);
        expect(r.taxPercent, 9);
        expect(r.shipping, 50000);
        expect(r.extractedTotal, 3232800);
      },
    );

    test('unknown product without a price is not emitted', () {
      const raw = 'خریدار: شرکت پارس\nیک توضیح نامشخص بدون کالا';
      final r = parser.parse(
        raw,
        engine: 'tesseract',
        preferredBrandId: 'iran-ettehad',
      );
      expect(r.items, isEmpty);
      expect(r.needsAi, isTrue);
    });
  });

  group('AI JSON mapping', () {
    test(
      'parseAiJsonObject handles raw JSON, fenced JSON and result wrapper',
      () {
        expect(parseAiJsonObject('{"a":1}')?['a'], 1);
        expect(parseAiJsonObject('```json\n{"a":2}\n```')?['a'], 2);
        expect(parseAiJsonObject('prefix {"result":{"a":3}} suffix')?['a'], 3);
        expect(parseAiJsonObject('prefix {"invoice":{"a":4}} suffix')?['a'], 4);
        expect(parseAiJsonObject('not json at all'), isNull);
        expect(parseAiJsonObject(''), isNull);
      },
    );

    test('valid AI result maps all customer fields and computes totals', () {
      final r = parser.fromAiJson(
        aiResponse(taxPercent: 9, total: 3182800),
        engine: 'local-gemma-4-e2b',
        preferredBrandId: 'iran-ettehad',
        rawText: 'OCR',
      );
      expect(r.items.length, 1);
      expect(r.customer.name, 'شرکت تأسیسات مکانیکی پارس');
      expect(r.customer.phone, '09121234567');
      expect(r.invoiceNumber, 'AI-1405-001');
      expect(r.documentDate, '1405/02/22');
      expect(r.notes, 'تحویل درب کارگاه');
      expect(r.taxPercent, 9);
      expect(r.engine, 'local-gemma-4-e2b');
      expect(r.confidence, 0.9);
      final totals = InvoiceTotals.calculate(
        items: r.items,
        discountValue: r.discountValue,
        discountType: r.discountType,
        taxPercent: r.taxPercent,
        shipping: r.shipping,
      );
      expect(totals.subtotal, 2920000);
      expect(totals.taxAmount, 262800);
      expect(totals.total, 3182800);
      expect(r.needsAi, isFalse);
      expect(r.items.first.needsReview, isFalse);
    });

    test('AI item with missing price is completed from verified catalog and flagged', () {
      final raw = aiResponse(
        items: [
          {
            'description': 'زانویی ۹۰ درجه',
            'size': '6',
            'spec': 'درزدار سنگین',
            'quantity': 1,
            'unit': 'عدد',
          },
        ],
      );
      final r = parser.fromAiJson(
        raw,
        engine: 'remote-ai',
        preferredBrandId: 'iran-ettehad',
        rawText: '',
      );
      expect(r.items, isNotEmpty);
      expect(r.items.first.unitPrice, 1460000);
      expect(r.items.first.needsReview, isTrue);
      expect(r.items.first.note, contains('لیست'));
    });

    test(
      'AI item with missing price on unknown product gets 0 and review flag',
      () {
        final raw = aiResponse(
          items: [
            {
              'description': 'کالای ناموجود آزمایشی',
              'size': '99',
              'quantity': 2,
              'unit_price': null,
            },
          ],
        );
        final r = parser.fromAiJson(
          raw,
          engine: 'remote-ai',
          preferredBrandId: 'iran-ettehad',
          rawText: '',
        );
        expect(r.items.single.unitPrice, 0);
        expect(r.items.single.needsReview, isTrue);
        expect(r.needsAi, isTrue);
        expect(r.confidence, lessThanOrEqualTo(0.45));
      },
    );

    test(
      'AI price differing from catalog is kept but flagged with warning',
      () {
        final raw = aiResponse(
          items: [
            {
              'description': 'زانویی ۹۰ درجه',
              'size': '6',
              'spec': 'درزدار سنگین',
              'quantity': 1,
              'unit_price': 999999,
              'needs_review': false,
            },
          ],
        );
        final r = parser.fromAiJson(
          raw,
          engine: 'remote-ai',
          preferredBrandId: 'iran-ettehad',
          rawText: '',
        );
        expect(r.items.single.unitPrice, 999999);
        expect(r.items.single.needsReview, isTrue);
        expect(r.items.single.note, contains('اختلاف'));
      },
    );

    test('AI total mismatch generates a warning', () {
      final raw = aiResponse(total: 1000000);
      final r = parser.fromAiJson(
        raw,
        engine: 'remote-ai',
        preferredBrandId: 'iran-ettehad',
        rawText: '',
      );
      expect(r.warnings.any((w) => w.contains('جمع')), isTrue);
      expect(r.extractedTotal, 1000000);
    });

    test('AI discount, shipping and tax are applied', () {
      final raw = aiResponse(discount: 100000, shipping: 50000, taxPercent: 10);
      final r = parser.fromAiJson(
        raw,
        engine: 'remote-ai',
        preferredBrandId: 'iran-ettehad',
        rawText: '',
      );
      final totals = InvoiceTotals.calculate(
        items: r.items,
        discountValue: r.discountValue,
        discountType: r.discountType,
        taxPercent: r.taxPercent,
        shipping: r.shipping,
      );
      expect(totals.discountAmount, 100000);
      expect(totals.shipping, 50000);
      expect(
        totals.total,
        (2920000 - 100000 + 50000) +
            ((2920000 - 100000 + 50000) * 10 / 100).round(),
      );
    });

    test('invalid AI phone is dropped, empty description skipped, empty items force needsAi', () {
      final raw = aiResponse(
        items: [
          {'description': '', 'unit_price': 1000},
          {
            'description': 'کالای تست',
            'unit_price': 5000,
            'needs_review': true,
          },
        ],
        phone: '12345',
        name: '',
      );
      final r = parser.fromAiJson(
        raw,
        engine: 'remote-ai',
        preferredBrandId: 'iran-ettehad',
        rawText: '',
      );
      expect(r.customer.phone, isEmpty);
      expect(r.customer.name, isEmpty);
      expect(r.items.length, 1);
      expect(r.items.single.needsReview, isTrue);
    });

    test('needs_review true from AI always survives even with matching catalog price', () {
      final raw = aiResponse(
        items: [
          {
            'description': 'زانویی ۹۰ درجه',
            'size': '6',
            'spec': 'درزدار سنگین',
            'quantity': 1,
            'unit_price': 1460000,
            'needs_review': true,
          },
        ],
      );
      final r = parser.fromAiJson(
        raw,
        engine: 'remote-ai',
        preferredBrandId: 'iran-ettehad',
        rawText: '',
      );
      expect(r.items.single.needsReview, isTrue);
      expect(r.needsAi, isTrue);
    });

    test('AI output for all-review items lowers confidence', () {
      final raw = aiResponse(
        items: [
          {'description': 'کالای ناشناس', 'unit_price': null, 'quantity': 1},
        ],
        confidence: 0.95,
      );
      final r = parser.fromAiJson(
        raw,
        engine: 'remote-ai',
        preferredBrandId: 'iran-ettehad',
        rawText: '',
      );
      expect(r.confidence, lessThanOrEqualTo(0.45));
    });

    test('AI empty item list produces needsAi with warning', () {
      final raw = aiResponse(items: []);
      final r = parser.fromAiJson(
        raw,
        engine: 'remote-ai',
        preferredBrandId: 'iran-ettehad',
        rawText: '',
      );
      expect(r.items, isEmpty);
      expect(r.needsAi, isTrue);
      expect(r.warnings, isNotEmpty);
    });

    test('AI unit defaults to عدد and quantity is clamped to at least 1', () {
      final raw = aiResponse(
        items: [
          {'description': 'کالای تست', 'unit_price': 5000, 'quantity': 0},
        ],
      );
      final r = parser.fromAiJson(
        raw,
        engine: 'remote-ai',
        preferredBrandId: 'iran-ettehad',
        rawText: '',
      );
      expect(r.items.single.quantity, 1);
      expect(r.items.single.unit, 'عدد');
    });
  });

  group('Draft snapshot and AI prompt', () {
    test('toDraft preserves extracted items and sets source and metadata', () {
      final raw = aiResponse(taxPercent: 9);
      final result = parser.fromAiJson(
        raw,
        engine: 'remote-ai',
        preferredBrandId: 'iran-ettehad',
        rawText: 'OCR text',
      );
      final draft = result.toDraft(
        fallbackBrand: brands.first,
        priceListVersion: '1405.02.22',
        source: 'camera',
      );
      expect(draft.items.length, result.items.length);
      expect(draft.source, 'camera');
      expect(draft.brandId, 'iran-ettehad');
      expect(draft.brandName, 'ایران اتصال');
      expect(draft.priceListVersion, '1405.02.22');
      expect(draft.meta['ai_fallback'], result.needsAi);
      expect(draft.meta['extraction_engine'], 'remote-ai');
      expect(draft.customer.phone, '09121234567');
    });

    test('AI prompt forbids inventing prices and requires strict JSON', () {
      expect(
        InvoiceTextParser.aiSystemPrompt,
        contains('NEVER invent a price'),
      );
      expect(InvoiceTextParser.aiSystemPrompt, contains('needs_review'));
      expect(InvoiceTextParser.aiSystemPrompt, contains('unit_price'));
    });

    test('toDraft does not recompute or alter item snapshot prices', () {
      final result = parser.fromAiJson(
        aiResponse(),
        engine: 'remote-ai',
        preferredBrandId: 'iran-ettehad',
        rawText: '',
      );
      final draft = result.toDraft(
        fallbackBrand: brands.first,
        priceListVersion: 'v1',
        source: 'manual',
      );
      final item = draft.items.single;
      expect(item.unitPrice, 1460000);
      expect(item.total, item.quantity * item.unitPrice);
      expect(draft.totals.subtotal, item.total);
    });
  });
}
