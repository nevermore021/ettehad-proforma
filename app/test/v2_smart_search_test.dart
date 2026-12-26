// Wiring tests for the size-aware catalog search (T2.3d / requirement 8.4).
// The size engine must actively shape search in the catalog screen and the
// invoice picker; these tests exercise the real Iran Ettehad PL1405-08 catalog.
import 'dart:convert';
import 'dart:io';

import 'package:azin_proforma/core/models/models.dart';
import 'package:azin_proforma/core/services/size_engine.dart';
import 'package:azin_proforma/core/utils/catalog_search.dart';
import 'package:flutter_test/flutter_test.dart';

late Catalog _catalog;
late Catalog _azinCatalog;

String _locateDataDir() {
  final candidates = [
    '../backend/wordpress-plugin/data',
    'backend/wordpress-plugin/data',
    r'C:\important_mohsen\ettehad-proforma\backend\wordpress-plugin\data',
  ];
  for (final candidate in candidates) {
    if (Directory(candidate).existsSync()) return candidate;
  }
  throw StateError(
    'Catalog data directory not found. Run `flutter test` from app/.',
  );
}

void main() {
  setUpAll(() {
    final dir = _locateDataDir();
    _catalog = Catalog.fromJson(
      jsonDecode(
        File('$dir/catalog.iran-ettehad.PL1405-08.json').readAsStringSync(),
      ) as Map<String, dynamic>,
    );
    _azinCatalog = Catalog.fromJson(
      jsonDecode(File('$dir/catalog.azin.json').readAsStringSync())
          as Map<String, dynamic>,
    );
  });

  test('empty query keeps all variants and labels the reason', () {
    final smart = smartSearchCatalog(_catalog, '');
    expect(smart.hits, hasLength(_catalog.variantCount));
    expect(smart.hits.every((h) => h.reason == 'همه کالاها'), isTrue);
    expect(smart.sizeNote, isNull);
  });

  test('exact product code ranks first and carries the code reason', () {
    final variant = _azinCatalog.categories
        .expand((c) => c.variants)
        .firstWhere((v) => v.code.trim().isNotEmpty);
    final smart = smartSearchCatalog(_azinCatalog, variant.code);
    expect(smart.hits, isNotEmpty);
    final first = smart.hits.first;
    expect(first.hit.variant.code, variant.code);
    expect(first.reason, contains('کد کالا'));
    expect(first.score, greaterThanOrEqualTo(1));
  });

  test('size query merges size-engine hits with an explicit match reason', () {
    final base = searchCatalog(_catalog, '2/5');
    final smart = smartSearchCatalog(_catalog, '2/5');
    expect(smart.parsedSize, isNotNull);
    expect(smart.hits.length, greaterThanOrEqualTo(base.length));
    final sizeHits = smart.hits
        .where((h) => h.matchType != null)
        .toList(growable: false);
    expect(sizeHits, isNotEmpty);
    expect(sizeHits.any((h) => h.reason.contains('تطبیق سایز دقیق')), isTrue);
    expect(smart.sizeNote, isNotNull);
    expect(smart.sizeNote, contains('تطبیق'));
  });

  test(
    'near-nominal or unit-converted matches are flagged for confirmation',
    () {
      final smart = smartSearchCatalog(_catalog, '20 mm');
      final flagged = smart.hits
          .where(
            (h) =>
                h.matchType == SizeMatchType.nearNominal ||
                h.matchType == SizeMatchType.unitConversion,
          )
          .toList(growable: false);
      for (final hit in flagged) {
        expect(
          hit.needsConfirmation,
          isTrue,
          reason: '${hit.hit.variant.id} must stay unconfirmed',
        );
        expect(hit.reason, contains('تأیید'));
      }
      // Whatever the catalog yields, the note must never claim an exact match
      // for a non-exact size match.
      if (smart.hits.any((h) => h.needsConfirmation)) {
        expect(smart.sizeNote, contains('تأیید'));
      }
    },
  );

  test('off-catalog size is reported as a custom-size candidate', () {
    final smart = smartSearchCatalog(_catalog, '99 اینچ');
    expect(smart.parsedSize, isNotNull);
    expect(smart.hits, isEmpty);
    expect(smart.sizeNote, contains('سایز سفارشی'));
    expect(smart.sizeNote, contains('تأیید مدیر'));
  });

  test('price sort is applied to the merged result', () {
    final smart = smartSearchCatalog(_catalog, '2/5', sort: 'price_asc');
    final prices = smart.hits
        .map((h) => h.hit.variant.minPrice ?? (1 << 62))
        .toList(growable: false);
    for (var i = 1; i < prices.length; i++) {
      expect(prices[i], greaterThanOrEqualTo(prices[i - 1]));
    }
  });
}
