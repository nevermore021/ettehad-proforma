import 'package:azin_proforma/core/models/models.dart';
import 'package:flutter_test/flutter_test.dart';

InvoiceItem item({
  int price = 100000,
  int qty = 1,
  String description = 'کالا',
}) => InvoiceItem(
  description: description,
  quantity: qty,
  unitPrice: price,
  unit: 'عدد',
);

void main() {
  group('InvoiceTotals — snapshot arithmetic', () {
    test('single line without adjustments', () {
      final t = InvoiceTotals.calculate(
        items: [item(price: 100000, qty: 2)],
        discountValue: 0,
        discountType: 'amount',
        taxPercent: 0,
        shipping: 0,
      );
      expect(t.subtotal, 200000);
      expect(t.discountAmount, 0);
      expect(t.taxable, 200000);
      expect(t.taxAmount, 0);
      expect(t.total, 200000);
    });

    test('multiple lines sum independenty', () {
      final t = InvoiceTotals.calculate(
        items: [
          item(price: 120000, qty: 3),
          item(price: 45000, qty: 2),
          item(price: 999, qty: 7),
        ],
        discountValue: 0,
        discountType: 'amount',
        taxPercent: 0,
        shipping: 0,
      );
      expect(t.subtotal, 3 * 120000 + 2 * 45000 + 7 * 999);
      expect(t.total, t.subtotal);
    });

    test('fixed amount discount is subtracted from subtotal', () {
      final t = InvoiceTotals.calculate(
        items: [item(price: 900000, qty: 2)],
        discountValue: 300000,
        discountType: 'amount',
        taxPercent: 0,
        shipping: 0,
      );
      expect(t.discountAmount, 300000);
      expect(t.total, 1500000);
    });

    test('fixed discount larger than subtotal is clamped', () {
      final t = InvoiceTotals.calculate(
        items: [item(price: 100000, qty: 1)],
        discountValue: 999999,
        discountType: 'amount',
        taxPercent: 0,
        shipping: 0,
      );
      expect(t.discountAmount, 100000);
      expect(t.total, 0);
    });

    test('negative fixed discount is ignored', () {
      final t = InvoiceTotals.calculate(
        items: [item(price: 500000)],
        discountValue: -500,
        discountType: 'amount',
        taxPercent: 0,
        shipping: 0,
      );
      expect(t.discountAmount, 0);
      expect(t.total, 500000);
    });

    test('10% discount on 1,790,000 equals 179,000', () {
      final t = InvoiceTotals.calculate(
        items: [item(price: 1790000)],
        discountValue: 10,
        discountType: 'percent',
        taxPercent: 0,
        shipping: 0,
      );
      expect(t.discountAmount, 179000);
      expect(t.total, 1611000);
    });

    test('percentage discount rounds half away from zero', () {
      final t = InvoiceTotals.calculate(
        items: [item(price: 105)],
        discountValue: 10,
        discountType: 'percent',
        taxPercent: 0,
        shipping: 0,
      );
      expect(t.subtotal, 105);
      expect(t.discountAmount, 11); // 10.5 rounds to 11
      expect(t.total, 94);
    });

    test('percentage discount above 100 is clamped to 100', () {
      final t = InvoiceTotals.calculate(
        items: [item(price: 800000)],
        discountValue: 250,
        discountType: 'percent',
        taxPercent: 0,
        shipping: 0,
      );
      expect(t.discountAmount, 800000);
      expect(t.total, 0);
    });

    test('negative percentage discount is clamped to zero', () {
      final t = InvoiceTotals.calculate(
        items: [item(price: 800000)],
        discountValue: -20,
        discountType: 'percent',
        taxPercent: 0,
        shipping: 0,
      );
      expect(t.discountAmount, 0);
      expect(t.total, 800000);
    });

    test('unknown discount type behaves as fixed amount', () {
      final t = InvoiceTotals.calculate(
        items: [item(price: 500000)],
        discountValue: 50000,
        discountType: 'weird',
        taxPercent: 0,
        shipping: 0,
      );
      expect(t.discountAmount, 50000);
      expect(t.total, 450000);
    });

    test('tax is computed on subtotal - discount + shipping', () {
      final t = InvoiceTotals.calculate(
        items: [item(price: 2000000)],
        discountValue: 200000,
        discountType: 'amount',
        taxPercent: 9,
        shipping: 50000,
      );
      expect(t.discountAmount, 200000);
      expect(t.taxable, 1850000);
      expect(t.taxAmount, 166500);
      expect(t.total, 2016500);
    });

    test('shipping is added even without tax', () {
      final t = InvoiceTotals.calculate(
        items: [item(price: 300000)],
        discountValue: 0,
        discountType: 'amount',
        taxPercent: 0,
        shipping: 45000,
      );
      expect(t.subtotal, 300000);
      expect(t.taxable, 345000);
      expect(t.total, 345000);
    });

    test('negative shipping is treated as zero', () {
      final t = InvoiceTotals.calculate(
        items: [item(price: 300000)],
        discountValue: 0,
        discountType: 'amount',
        taxPercent: 0,
        shipping: -9000,
      );
      expect(t.shipping, 0);
      expect(t.total, 300000);
    });

    test('fractional tax percent (9.5%) is supported and rounded', () {
      final t = InvoiceTotals.calculate(
        items: [item(price: 1000000)],
        discountValue: 0,
        discountType: 'amount',
        taxPercent: 9.5,
        shipping: 0,
      );
      expect(t.taxAmount, 95000);
      expect(t.total, 1095000);
    });

    test('tax percent above 100 is clamped', () {
      final t = InvoiceTotals.calculate(
        items: [item(price: 100000)],
        discountValue: 0,
        discountType: 'amount',
        taxPercent: 150,
        shipping: 0,
      );
      expect(t.taxAmount, 100000);
      expect(t.total, 200000);
    });

    test('negative tax percent is clamped to zero', () {
      final t = InvoiceTotals.calculate(
        items: [item(price: 100000)],
        discountValue: 0,
        discountType: 'amount',
        taxPercent: -5,
        shipping: 0,
      );
      expect(t.taxAmount, 0);
      expect(t.total, 100000);
    });

    test('tax half-cent rounds up like server round()', () {
      final t = InvoiceTotals.calculate(
        items: [item(price: 105)],
        discountValue: 0,
        discountType: 'amount',
        taxPercent: 10,
        shipping: 0,
      );
      expect(t.taxAmount, 11);
      expect(t.total, 116);
    });

    test('non-finite tax percent falls back to zero', () {
      final t = InvoiceTotals.calculate(
        items: [item(price: 100000)],
        discountValue: 0,
        discountType: 'amount',
        taxPercent: double.nan,
        shipping: 0,
      );
      expect(t.taxAmount, 0);
      expect(t.total, 100000);
    });

    test('negative line quantity is ignored in subtotal', () {
      final t = InvoiceTotals.calculate(
        items: [item(price: 100000, qty: -3)],
        discountValue: 0,
        discountType: 'amount',
        taxPercent: 0,
        shipping: 0,
      );
      expect(t.subtotal, 0);
      expect(t.total, 0);
    });

    test('negative unit price is ignored in subtotal', () {
      final t = InvoiceTotals.calculate(
        items: [item(price: -50000, qty: 2), item(price: 70000, qty: 1)],
        discountValue: 0,
        discountType: 'amount',
        taxPercent: 0,
        shipping: 0,
      );
      expect(t.subtotal, 70000);
    });

    test('empty item list produces zero totals', () {
      final t = InvoiceTotals.calculate(
        items: const [],
        discountValue: 50000,
        discountType: 'amount',
        taxPercent: 10,
        shipping: 25000,
      );
      expect(t.subtotal, 0);
      expect(t.discountAmount, 0);
      expect(t.taxable, 25000);
      expect(t.taxAmount, 2500);
      expect(t.total, 27500);
    });

    test('discount equal to subtotal leaves shipping and tax on shipping', () {
      final t = InvoiceTotals.calculate(
        items: [item(price: 400000)],
        discountValue: 400000,
        discountType: 'amount',
        taxPercent: 10,
        shipping: 30000,
      );
      expect(t.taxable, 30000);
      expect(t.taxAmount, 3000);
      expect(t.total, 33000);
    });

    test('large amounts stay exact without overflow', () {
      final t = InvoiceTotals.calculate(
        items: [item(price: 123456789012, qty: 100)],
        discountValue: 10,
        discountType: 'percent',
        taxPercent: 10,
        shipping: 5000000,
      );
      final subtotal = 12345678901200;
      final discount = (subtotal * 10 / 100).round();
      final taxable = subtotal - discount + 5000000;
      expect(t.subtotal, subtotal);
      expect(t.discountAmount, discount);
      expect(t.taxable, taxable);
      expect(t.taxAmount, (taxable * 10 / 100).round());
    });

    test('order of items does not affect totals', () {
      final a = InvoiceTotals.calculate(
        items: [item(price: 12345, qty: 3), item(price: 67890, qty: 2)],
        discountValue: 7,
        discountType: 'percent',
        taxPercent: 9,
        shipping: 15000,
      );
      final b = InvoiceTotals.calculate(
        items: [item(price: 67890, qty: 2), item(price: 12345, qty: 3)],
        discountValue: 7,
        discountType: 'percent',
        taxPercent: 9,
        shipping: 15000,
      );
      expect(a.total, b.total);
      expect(a.taxAmount, b.taxAmount);
    });

    test('shipping is not discounted when percent discount is applied', () {
      final t = InvoiceTotals.calculate(
        items: [item(price: 1000000)],
        discountValue: 20,
        discountType: 'percent',
        taxPercent: 0,
        shipping: 100000,
      );
      expect(t.discountAmount, 200000);
      expect(t.taxable, 900000);
      expect(t.total, 900000);
    });

    test('invoice totals expose server values without recomputation', () {
      const invoice = Invoice(
        id: 5,
        number: 'PF-5',
        subtotal: 1000,
        discountAmount: 100,
        shipping: 50,
        taxAmount: 85,
        total: 1035,
      );
      expect(invoice.totals.total, 1035);
      expect(invoice.totals.taxable, 950);
    });
  });
}
