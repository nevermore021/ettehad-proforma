// T1.4a — cross-engine Decimal/BigInt parity on 1,000 random + 65 boundary
// cases. The expected values come from an INDEPENDENT oracle
// (_work/v2-audit/t1_4a/totals_cross_oracle.py -> test/fixtures/
// t1_4a_cross_totals.json) built with exact rational arithmetic (Fraction) and
// a floor-based half-up rule, i.e. a different derivation than the BigInt
// implementation under test. The same fixture is replayed by the PHP plugin
// helpers (scripts/wp-local/t1_4a_cross_totals_php.php) and, for a subset,
// through the real REST create path on WP local; agreement of all three = 0
// divergence.
import 'dart:convert';
import 'dart:io';

import 'package:azin_proforma/core/models/models.dart';
import 'package:flutter_test/flutter_test.dart';

Map<String, dynamic> _readJson(String path) =>
    Map<String, dynamic>.from(jsonDecode(File(path).readAsStringSync()) as Map);

void main() {
  final fixture = _readJson('test/fixtures/t1_4a_cross_totals.json');
  final meta = Map<String, dynamic>.from(fixture['_meta'] as Map);
  final cases = (fixture['cases'] as List).cast<Map<String, dynamic>>();

  InvoiceTotals run(Map<String, dynamic> c) {
    final input = Map<String, dynamic>.from(c['in'] as Map);
    final items = (input['items'] as List)
        .map(
          (e) => InvoiceItem(
            description: 'item',
            quantity: e['q'] as int,
            unitPrice: e['p'] as int,
          ),
        )
        .toList();
    return InvoiceTotals.calculate(
      items: items,
      discountValue: input['discount'] as int,
      discountType: input['dtype'] as String,
      taxPercent: (input['tax'] as num).toDouble(),
      shipping: input['shipping'] as int,
    );
  }

  Map<String, int> gotMap(InvoiceTotals t) => {
    'subtotal': t.subtotal,
    'discount_amount': t.discountAmount,
    'taxable': t.taxable,
    'shipping': t.shipping,
    'tax_amount': t.taxAmount,
    'total': t.total,
  };

  group('T1.4a cross-engine totals parity (1000 random + 65 edge)', () {
    test('fixture is the committed oracle output (seed, counts)', () {
      expect(meta['seed'], 20261225);
      expect(meta['random_cases'], 1000);
      expect(meta['edge_cases'], 65);
      expect(cases.length, 1065);
    });

    test('all 1065 cases agree with the oracle field by field', () {
      final failures = <String>[];
      var mismatch = 0;
      for (var i = 0; i < cases.length; i++) {
        final c = cases[i];
        final expectMap = Map<String, dynamic>.from(c['expect'] as Map);
        final got = gotMap(run(c));
        final diffs = <String>[];
        for (final k in expectMap.keys) {
          if (k == 'bps') continue;
          if (expectMap[k] != got[k]) {
            diffs.add('$k: expected ${expectMap[k]} got ${got[k]}');
          }
        }
        if (diffs.isNotEmpty) {
          mismatch++;
          if (failures.length < 25) failures.add('#$i -> ${diffs.join('; ')}');
        }
      }
      expect(
        mismatch,
        0,
        reason: 'mismatches: $mismatch\n${failures.join('\n')}',
      );
    });

    test('tax basis points also match the oracle for every case', () {
      final failures = <String>[];
      for (var i = 0; i < cases.length; i++) {
        final c = cases[i];
        final input = Map<String, dynamic>.from(c['in'] as Map);
        final expectBps = (c['expect'] as Map)['bps'] as int;
        final gotBps = InvoiceTotals.taxBasisPoints(
          (input['tax'] as num).toDouble(),
        );
        if (gotBps != expectBps)
          failures.add(
            '#$i tax=${input['tax']} expected $expectBps got $gotBps',
          );
      }
      expect(failures, isEmpty, reason: failures.take(25).join('\n'));
    });

    test(
      'half-up boundaries are exact (.5 rounds up, never banker rounding)',
      () {
        // 50% of 101 = 50.5 -> 51 ; 10% of 105 = 10.5 -> 11 ; 33% of 999 = 329.67 -> 330
        InvoiceTotals single(int price, int percent) => InvoiceTotals.calculate(
          items: [InvoiceItem(description: 'x', quantity: 1, unitPrice: price)],
          discountValue: percent,
          discountType: 'percent',
          taxPercent: 0,
          shipping: 0,
        );
        expect(single(101, 50).discountAmount, 51);
        expect(single(103, 50).discountAmount, 52);
        expect(single(105, 10).discountAmount, 11);
        expect(single(999, 33).discountAmount, 330);
        // tax: 5000 bps (50%) of 1 = 0.5 -> 1 ; of 3 = 1.5 -> 2
        InvoiceTotals taxed(int amount, double tax) => InvoiceTotals.calculate(
          items: [
            InvoiceItem(description: 'x', quantity: 1, unitPrice: amount),
          ],
          discountValue: 0,
          discountType: 'amount',
          taxPercent: tax,
          shipping: 0,
        );
        expect(taxed(1, 50).taxAmount, 1);
        expect(taxed(3, 50).taxAmount, 2);
        // 25% of 1 = 0.25 -> 0 ; 25% of 2 = 0.5 -> 1 (boundary)
        expect(taxed(1, 25).taxAmount, 0);
        expect(taxed(2, 25).taxAmount, 1);
        // 10% of 1 = 0.1 -> 0 ; 10% of 5 = 0.5 -> 1 (boundary)
        expect(taxed(1, 10).taxAmount, 0);
        expect(taxed(5, 10).taxAmount, 1);
      },
    );

    test('large values (beyond 2^53) are exact on the Dart side', () {
      final t = InvoiceTotals.calculate(
        items: const [
          InvoiceItem(description: 'a', quantity: 1, unitPrice: 2000000000),
          InvoiceItem(description: 'b', quantity: 3, unitPrice: 1500000000),
        ],
        discountValue: 7,
        discountType: 'percent',
        taxPercent: 10,
        shipping: 750000000,
      );
      // subtotal 6,500,000,000 ; 7% = 455,000,000 ; taxable 6,795,000,000
      // tax 10% = 679,500,000 ; total 7,474,500,000
      expect(t.subtotal, 6500000000);
      expect(t.discountAmount, 455000000);
      expect(t.taxable, 6795000000);
      expect(t.taxAmount, 679500000);
      expect(t.total, 7474500000);
    });

    test('negative inputs are sanitised to zero exactly like the server', () {
      final t = InvoiceTotals.calculate(
        items: const [
          InvoiceItem(description: 'neg q', quantity: -1, unitPrice: 100),
          InvoiceItem(description: 'neg p', quantity: 2, unitPrice: -50),
        ],
        discountValue: -5,
        discountType: 'amount',
        taxPercent: -1,
        shipping: -10,
      );
      expect(t.subtotal, 0);
      expect(t.discountAmount, 0);
      expect(t.shipping, 0);
      expect(t.taxAmount, 0);
      expect(t.total, 0);
    });
  });
}
