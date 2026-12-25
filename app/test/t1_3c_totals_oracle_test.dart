// T1.3c — invoice arithmetic (discount / shipping / tax) checked against an
// INDEPENDENT oracle written in Python with exact rational arithmetic
// (_work/v2-audit/t1_3/totals_oracle.py -> test/fixtures/t1_3c_totals.json).
// 31 scenarios use real PL1405-08 prices plus edge cases (clamping, half-up
// rounding, 2-decimal tax normalisation, values beyond 2^53). This test only
// asserts that InvoiceTotals.calculate() agrees with the oracle.
import 'dart:convert';
import 'dart:io';

import 'package:azin_proforma/core/models/models.dart';
import 'package:flutter_test/flutter_test.dart';

Map<String, dynamic> _readJson(String path) =>
    Map<String, dynamic>.from(jsonDecode(File(path).readAsStringSync()) as Map);

void main() {
  final oracle = _readJson('test/fixtures/t1_3c_totals.json');
  final scenarios = (oracle['scenarios'] as List).cast<Map<String, dynamic>>();

  group('T1.3c invoice totals vs independent oracle (31 scenarios)', () {
    test('oracle has 31 scenarios from the real catalog', () {
      expect(oracle['source'], 'catalog.iran-ettehad.PL1405-08.json');
      expect(scenarios.length, 31);
      expect(
        (oracle['prices_used'] as Map).values.every((p) => (p as int) > 0),
        isTrue,
      );
    });

    test('every scenario matches the oracle field by field', () {
      final failures = <String>[];
      for (final s in scenarios) {
        final items = (s['items'] as List)
            .map(
              (e) => InvoiceItem(
                description: 'item',
                quantity: (e['qty'] as int),
                unitPrice: (e['price'] as int),
              ),
            )
            .toList();
        final t = InvoiceTotals.calculate(
          items: items,
          discountValue: s['discountValue'] as int,
          discountType: s['discountType'] as String,
          taxPercent: (s['taxPercent'] as num).toDouble(),
          shipping: s['shipping'] as int,
        );
        final e = Map<String, dynamic>.from(s['expected'] as Map);
        final got = {
          'subtotal': t.subtotal,
          'discountAmount': t.discountAmount,
          'taxable': t.taxable,
          'shipping': t.shipping,
          'taxAmount': t.taxAmount,
          'total': t.total,
        };
        final diffs = <String>[];
        for (final k in e.keys) {
          if (e[k] != got[k]) diffs.add('$k: expected ${e[k]} got ${got[k]}');
        }
        if (diffs.isNotEmpty)
          failures.add('${s['name']} -> ${diffs.join('; ')}');
      }
      expect(failures, isEmpty, reason: failures.join('\n'));
    });

    test('invariants: total == subtotal - discount + shipping + tax for every scenario', () {
      for (final s in scenarios) {
        final e = Map<String, dynamic>.from(s['expected'] as Map);
        expect(
          e['total'],
          (e['subtotal'] as int) -
              (e['discountAmount'] as int) +
              (e['shipping'] as int) +
              (e['taxAmount'] as int),
          reason: s['name'] as String,
        );
        expect(
          e['taxable'],
          (e['subtotal'] as int) -
              (e['discountAmount'] as int) +
              (e['shipping'] as int),
          reason: 'taxable ${s['name']}',
        );
      }
    });

    test('tax percent is normalised to 2 decimals before applying (9.555 -> 956 bps)', () {
      expect(InvoiceTotals.taxBasisPoints(9.555), 956);
      expect(InvoiceTotals.taxBasisPoints(33.333), 3333);
      expect(InvoiceTotals.taxBasisPoints(0.01), 1);
      expect(InvoiceTotals.taxBasisPoints(150), 10000);
      expect(InvoiceTotals.taxBasisPoints(-5), 0);
      expect(InvoiceTotals.taxBasisPoints(double.nan), 0);
      expect(InvoiceTotals.taxBasisPoints(double.infinity), 0);
    });

    test('the documented example: 10% of 1,790,000 is exactly 179,000', () {
      final t = InvoiceTotals.calculate(
        items: [
          const InvoiceItem(description: 'x', quantity: 1, unitPrice: 1790000),
        ],
        discountValue: 10,
        discountType: 'percent',
        taxPercent: 0,
        shipping: 0,
      );
      expect(t.discountAmount, 179000);
      expect(t.total, 1611000);
    });

    test('values beyond 2^53 stay exact (BigInt internally)', () {
      final s = scenarios.firstWhere(
        (e) => (e['name'] as String).contains('2^53'),
      );
      final e = Map<String, dynamic>.from(s['expected'] as Map);
      expect(e['subtotal'], 152000000000);
      expect(e['total'], 165528000000);
    });
  });
}
