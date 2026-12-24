import 'package:azin_proforma/core/models/models.dart';
import 'package:azin_proforma/core/services/invoice_parser.dart';
import 'package:flutter_test/flutter_test.dart';

import 'helpers.dart';

InvoiceItem _item({int price = 1000000, int qty = 1, bool review = false}) =>
    InvoiceItem(
      description: 'کالای آزمایشی',
      size: '',
      spec: '',
      quantity: qty,
      unit: 'عدد',
      unitPrice: price,
      total: price * qty,
      needsReview: review,
    );

void main() {
  group('V2 exact money / tax normalization', () {
    test('tax percent is normalized half-up to 2 decimals like server', () {
      final t = InvoiceTotals.calculate(
        items: [_item()],
        discountValue: 0,
        discountType: 'amount',
        taxPercent: 9.555,
        shipping: 0,
      );
      // 9.555 -> 9.56%; 1,000,000 * 9.56 / 100 = 95,600 (not 95,550).
      expect(InvoiceTotals.taxBasisPoints(9.555), 956);
      expect(t.taxAmount, 95600);
      expect(t.total, 1095600);
    });

    test('9.554 normalizes to 9.55 and gives 95,500', () {
      final t = InvoiceTotals.calculate(
        items: [_item()],
        discountValue: 0,
        discountType: 'amount',
        taxPercent: 9.554,
        shipping: 0,
      );
      expect(t.taxAmount, 95500);
      expect(t.total, 1095500);
    });

    test('large values use exact integer arithmetic (no double drift)', () {
      final t = InvoiceTotals.calculate(
        items: [_item(price: 123456789012, qty: 100)],
        discountValue: 10,
        discountType: 'percent',
        taxPercent: 10,
        shipping: 5000000,
      );
      const subtotal = 12345678901200;
      const discount = 1234567890120;
      const taxable = subtotal - discount + 5000000;
      expect(t.subtotal, subtotal);
      expect(t.discountAmount, discount);
      expect(t.taxable, taxable);
      expect(t.taxAmount, taxable ~/ 10);
      expect(t.total, taxable + taxable ~/ 10);
    });

    test('odd tax basis points round half-up in integer space', () {
      // 1,005 * 1.005% = 10.10025 -> 10; 1,050 * 1.005% = 10.5525 -> 11.
      final cases = <(int, double, int)>[
        (1005, 1.005, 10),
        (1050, 1.005, 11),
        (995, 1.5, 15),
        (1001, 50, 501),
      ];
      for (final (price, tax, expected) in cases) {
        final t = InvoiceTotals.calculate(
          items: [_item(price: price)],
          discountValue: 0,
          discountType: 'amount',
          taxPercent: tax,
          shipping: 0,
        );
        expect(t.taxAmount, expected, reason: '$price @ $tax%');
      }
    });

    test('non-finite and out-of-range tax is safely bounded', () {
      for (final value in [-5.0, double.nan, double.infinity, 150.0]) {
        final t = InvoiceTotals.calculate(
          items: [_item()],
          discountValue: 0,
          discountType: 'amount',
          taxPercent: value,
          shipping: 0,
        );
        expect(t.taxAmount, inInclusiveRange(0, 1000000));
        expect(t.total, t.taxable + t.taxAmount);
      }
    });
  });

  group('V2 AI mapping integrity', () {
    final parser = InvoiceTextParser(
      brands: testBrands(),
      catalogs: testCatalogs(),
    );
    Map<String, dynamic> ai({
      Object? discount,
      Object? discountType,
      List<Map<String, dynamic>>? items,
      String? validUntil,
    }) => {
      'customer_name': 'شرکت آزمایشی',
      'customer_phone': '09121234567',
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
              'total': 2920000,
              'needs_review': false,
            },
          ],
      'discount': discount,
      'discount_type': discountType,
      'shipping': 0,
      'tax_percent': 9,
      'total': null,
      'valid_until': validUntil,
      'confidence': 0.9,
    };

    test('explicit percent discount is kept as percent (not amount)', () {
      final r = parser.fromAiJson(
        ai(discount: 10, discountType: 'percent'),
        preferredBrandId: 'iran-ettehad',
      );
      expect(r.discountType, 'percent');
      expect(r.discountValue, 10);
      expect(r.items.first.needsReview, isFalse);
      final totals = InvoiceTotals.calculate(
        items: r.items,
        discountValue: r.discountValue,
        discountType: r.discountType,
        taxPercent: r.taxPercent,
        shipping: r.shipping,
      );
      // subtotal 2,920,000 - 10% = 2,628,000; tax 9% = 236,520.
      expect(totals.discountAmount, 292000);
      expect(totals.taxAmount, 236520);
      expect(r.warnings.where((w) => w.contains('نوع تخفیف')), isEmpty);
    });

    test(
      'missing discount type with non-zero discount is flagged for review',
      () {
        final r = parser.fromAiJson(
          ai(discount: 50000, discountType: null),
          preferredBrandId: 'iran-ettehad',
        );
        expect(r.discountType, 'amount');
        expect(r.items, isNotEmpty);
        expect(r.items.every((i) => i.needsReview), isTrue);
        expect(r.warnings.any((w) => w.contains('نوع تخفیف')), isTrue);
      },
    );

    test('per-line total inconsistent with qty × unit price flags the row', () {
      final r = parser.fromAiJson(
        ai(
          items: [
            {
              'description': 'زانویی ۹۰ درجه',
              'size': '6',
              'spec': 'درزدار سنگین',
              'quantity': 2,
              'unit': 'عدد',
              'unit_price': 1460000,
              'total': 2000000,
              'needs_review': false,
            },
          ],
        ),
        preferredBrandId: 'iran-ettehad',
      );
      expect(r.items.first.needsReview, isTrue);
      expect(r.items.first.note, contains('جمع ردیف'));
    });

    test('valid_until from AI is mapped to ExtractionResult.validUntil', () {
      final r = parser.fromAiJson(
        ai(validUntil: '2027-01-10'),
        preferredBrandId: 'iran-ettehad',
      );
      expect(r.validUntil, DateTime(2027, 1, 10));
    });
  });

  group('V2 bare six-digit prices', () {
    final parser = InvoiceTextParser(
      brands: testBrands(),
      catalogs: testCatalogs(),
    );

    test('parses a bare 290000 price and matches the real catalog row', () {
      const raw = '''
پیش‌فاکتور فروش
خریدار: شرکت پارس
تلفن: 09121234567
سردنده 2 اینچ مانیسمان 1 عدد 290000
جمع کل: 290000
''';
      final r = parser.parse(
        raw,
        engine: 'tesseract',
        preferredBrandId: 'iran-ettehad',
        ocrQuality: 0.85,
      );
      expect(r.items, isNotEmpty);
      expect(r.extractedTotal, 290000);
      expect(r.items.any((i) => i.unitPrice == 290000), isTrue);
    });

    test('does not treat invoice number / phone digits as prices', () {
      const raw = '''
پیش‌فاکتور فروش
شماره فاکتور: 123456
تلفن: 09121234567
خریدار: شرکت پارس
توضیحات: تحویل درب کارگاه
''';
      final r = parser.parse(
        raw,
        engine: 'tesseract',
        preferredBrandId: 'iran-ettehad',
      );
      expect(r.extractedTotal, isNull);
      expect(r.items, isEmpty);
    });
  });
}
