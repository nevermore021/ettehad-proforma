// T1.3a — 20 golden search queries over the REAL PL1405-08 catalog.
//
// The expected variant-id sets were produced by an INDEPENDENT Python
// implementation of the documented search rules
// (_work/v2-audit/t1_3/golden_search_oracle.py -> test/fixtures/
// t1_3a_golden_search.json). This test only asserts that searchCatalog()
// agrees with that oracle, plus a few structural invariants that must hold
// for every query regardless of the oracle.
import 'dart:convert';
import 'dart:io';

import 'package:flutter/foundation.dart' show listEquals;
import 'package:azin_proforma/core/models/models.dart';
import 'package:azin_proforma/core/utils/formatters.dart';
import 'package:flutter_test/flutter_test.dart';

import 'helpers.dart';

Map<String, dynamic> _readJson(String path) =>
    Map<String, dynamic>.from(jsonDecode(File(path).readAsStringSync()) as Map);

void main() {
  // The catalog under test is the PL1405-08 JSON in the backend plugin data
  // directory (the version imported by T1.2d), not the bundled PL1405-02 asset.
  final catalog = Catalog.fromJson(
    _readJson(
      '../backend/wordpress-plugin/data/catalog.iran-ettehad.PL1405-08.json',
    ),
  );
  final golden = _readJson('test/fixtures/t1_3a_golden_search.json');
  final queries = (golden['queries'] as List).cast<Map<String, dynamic>>();

  group('T1.3a golden search (PL1405-08, independent oracle)', () {
    test('oracle describes the same catalog file', () {
      expect(golden['source'], 'catalog.iran-ettehad.PL1405-08.json');
      expect(catalog.listNo, 'PL1405-08');
      expect(golden['total_variants'], catalog.variantCount);
      expect(queries.length, 20);
    });

    test('every golden query returns exactly the oracle set', () {
      final failures = <String>[];
      for (final q in queries) {
        final query = q['query'] as String;
        final categoryId = q['categoryId'] as String?;
        final expected = (q['expected'] as List).cast<String>().toList()
          ..sort();
        final hits = searchCatalog(catalog, query, categoryId: categoryId);
        final actual = hits.map((h) => h.variant.id).toList()..sort();
        if (listEquals(actual, expected)) continue;
        final missing = expected.where((id) => !actual.contains(id)).toList();
        final extra = actual.where((id) => !expected.contains(id)).toList();
        const zwnj = '\u200c';
        final shownQuery = query.replaceAll(zwnj, '{ZWNJ}');
        failures.add(
          '$shownQuery cat=${categoryId ?? '-'}: '
          'expected ${expected.length} got ${actual.length}; '
          'missing=${missing.take(5)} extra=${extra.take(5)}',
        );
      }
      expect(failures, isEmpty, reason: failures.join('\n'));
    });

    test('results never contain variants from a filtered-out category', () {
      for (final q in queries) {
        final categoryId = q['categoryId'] as String?;
        if (categoryId == null || categoryId == 'all') continue;
        final hits = searchCatalog(
          catalog,
          q['query'] as String,
          categoryId: categoryId,
        );
        for (final h in hits) {
          expect(
            h.category.id,
            categoryId,
            reason: '${q['query']} leaked ${h.key}',
          );
        }
      }
    });

    test(
      'empty query with no filter returns all 167 variants, one hit each',
      () {
        final hits = searchCatalog(catalog, '');
        expect(hits.length, catalog.variantCount);
        expect(hits.map((h) => h.key).toSet().length, hits.length);
      },
    );

    test('unknown query returns an empty list, never fabricated hits', () {
      expect(searchCatalog(catalog, 'qqqq'), isEmpty);
      expect(searchCatalog(catalog, 'zzzz-not-a-product'), isEmpty);
    });

    test('Persian and Latin digits are interchangeable', () {
      final fa = searchCatalog(catalog, '۱۲').map((h) => h.variant.id).toSet();
      final la = searchCatalog(catalog, '12').map((h) => h.variant.id).toSet();
      expect(fa, la);
      expect(fa, isNotEmpty);
    });

    test('case and ZWNJ do not change the result', () {
      expect(
        searchCatalog(catalog, 'TEE').map((h) => h.variant.id).toSet(),
        searchCatalog(catalog, 'tee').map((h) => h.variant.id).toSet(),
      );
      expect(
        searchCatalog(catalog, 'سه‌راهی').map((h) => h.variant.id).toSet(),
        searchCatalog(catalog, 'سه راهی').map((h) => h.variant.id).toSet(),
      );
    });

    test('multi-token queries are AND-ed across tokens', () {
      final both = searchCatalog(
        catalog,
        'elbow 90',
      ).map((h) => h.variant.id).toSet();
      final a = searchCatalog(
        catalog,
        'elbow',
      ).map((h) => h.variant.id).toSet();
      final b = searchCatalog(catalog, '90').map((h) => h.variant.id).toSet();
      expect(both, a.intersection(b));
    });

    test(
      'normalizeSearch is applied to the query (half-spaces, Arabic forms)',
      () {
        expect(normalizeSearch('سه‌راهی'), 'سه راهی');
        expect(normalizeSearch('كپ'), 'کپ');
        expect(normalizeSearch('۱۲'), '12');
      },
    );
  });
}
