import 'package:azin_proforma/core/services/invoice_parser.dart';
import 'package:azin_proforma/core/utils/size_labels.dart';
import 'package:flutter_test/flutter_test.dart';

import 'helpers.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  group('buildInvoiceSizeLabel (PDF / export)', () {
    test('empty size produces no label', () {
      final label = buildInvoiceSizeLabel(size: '  ', catalogId: 'cat:var');
      expect(label.text, isEmpty);
      expect(label.needsReview, isFalse);
      expect(label.custom, isFalse);
    });

    test('catalog item keeps the plain official label', () {
      final label = buildInvoiceSizeLabel(
        size: '6"',
        catalogId: 'elbow-90:v6',
        brandId: 'iran-ettehad',
      );
      expect(label.text, 'سایز: 6"');
      expect(label.needsReview, isFalse);
      expect(label.custom, isFalse);
    });

    test('manual inch size is marked custom with a math-only equivalent', () {
      final label = buildInvoiceSizeLabel(
        size: '6"',
        catalogId: '',
        brandId: 'iran-ettehad',
      );
      expect(label.custom, isTrue);
      expect(label.needsReview, isTrue);
      expect(label.text, contains('سایز: 6"'));
      expect(label.text, contains('سایز سفارشی — تأیید لازم'));
      expect(label.text, contains('معادل ریاضی'));
      expect(label.text, contains('میلی‌متر'));
      expect(label.text, contains('معادل تجاری نیست'));
      expect(label.text, isNot(contains('NPS')));
    });

    test('ambiguous manual size asks for confirmation and gives no mm', () {
      final label = buildInvoiceSizeLabel(
        size: '2/5',
        catalogId: '',
        brandId: 'newpipe',
      );
      expect(label.custom, isTrue);
      expect(label.needsReview, isTrue);
      expect(label.text, contains('سایز مبهم — تأیید لازم'));
      expect(label.text, isNot(contains('میلی‌متر')));
    });

    test('non-dimensional manual text stays verbatim and needs review', () {
      final label = buildInvoiceSizeLabel(
        size: 'DN65',
        catalogId: '',
        brandId: 'iran-ettehad',
      );
      expect(label.custom, isTrue);
      expect(label.needsReview, isTrue);
      expect(label.text, contains('سایز: DN65'));
      expect(label.text, contains('سایز سفارشی/غیرکاتالوگی — تأیید لازم'));
    });
  });

  group('OCR parser size wiring', () {
    final parser = InvoiceTextParser(
      brands: testBrands(),
      catalogs: testCatalogs(),
    );

    test('unmatched OCR line keeps the detected size verbatim for review', () {
      const raw = '''
پیش‌فاکتور فروش
خریدار: شرکت پارس
1 شیر فلکه برنجی 3/4 اینچ 2 عدد 500,000 1,000,000
جمع کل: 1,000,000
''';
      final result = parser.parse(
        raw,
        engine: 'tesseract',
        preferredBrandId: 'iran-ettehad',
      );
      final item = result.items.firstWhere(
        (i) => i.description.contains('شیر'),
      );
      expect(item.catalogId, isEmpty);
      expect(item.needsReview, isTrue);
      expect(item.size, contains('3/4'));
      expect(item.size, isNot(contains('شیر')));
      expect(item.note, contains('سایز از متن سند خوانده شد'));
    });

    test('AI JSON unmatched item keeps custom size and flags ambiguity', () {
      final result = parser.fromAiJson(
        {
          'items': [
            {
              'description': 'شیر فلکه برنجی',
              'size': '2/5',
              'quantity': 1,
              'unit': 'عدد',
              'unit_price': 100000,
              'total': 100000,
            },
          ],
        },
        engine: 'ai',
        rawText: '',
        preferredBrandId: 'newpipe',
      );
      final item = result.items.single;
      expect(item.size, '2/5');
      expect(item.catalogId, isEmpty);
      expect(item.needsReview, isTrue);
      expect(item.note, contains('سایز مبهم'));
    });

    test('AI JSON unmatched item flags a non-ambiguous custom size', () {
      final result = parser.fromAiJson(
        {
          'items': [
            {
              'description': 'شیر فلکه برنجی',
              'size': '6"',
              'quantity': 1,
              'unit': 'عدد',
              'unit_price': 100000,
              'total': 100000,
            },
          ],
        },
        engine: 'ai',
        rawText: '',
        preferredBrandId: 'iran-ettehad',
      );
      final item = result.items.single;
      expect(item.size, '6"');
      expect(item.catalogId, isEmpty);
      expect(item.needsReview, isTrue);
      expect(item.note, contains('سایز سفارشی'));
    });
  });
}
