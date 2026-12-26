// T2.3d: catalog size filter uses the shared size engine (no auto-resolution
// of ambiguous sizes, no commercial equivalence claims) and links unmatched
// sizes to the custom-size review flow.
import 'package:azin_proforma/core/services/size_engine.dart';
import 'package:azin_proforma/core/utils/catalog_search.dart';
import 'package:azin_proforma/features/catalog/catalog_screen.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'helpers.dart';
import 'v2_ui_helpers.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  setUpAll(loadVazirmatnFont);

  group('filterCatalogBySize', () {
    test('empty input is inactive', () {
      final catalog = testCatalogs()['iran-ettehad']!;
      expect(filterCatalogBySize(catalog, '   ').active, isFalse);
    });

    test('an exact catalog raw size matches its own variant', () {
      final catalog = testCatalogs()['iran-ettehad']!;
      final category = catalog.categories.firstWhere(
        (c) => c.variants.isNotEmpty,
      );
      final variant = category.variants.first;
      final result = filterCatalogBySize(catalog, variant.size);
      expect(result.active, isTrue);
      expect(result.unmatched, isFalse);
      expect(result.keys, isNotNull);
      expect(result.keys, contains('${category.id}:${variant.id}'));
      expect(result.note, isNotNull);
      expect(result.note, contains('فیلتر سایز'));
    });

    test('ambiguous size is not auto-resolved (Azin 4*110)', () {
      final catalog = testCatalogs()['azin']!;
      final result = filterCatalogBySize(catalog, '4*110');
      expect(result.active, isTrue);
      expect(result.unmatched, isTrue);
      expect(result.keys, isEmpty);
      expect(result.parsed?.ambiguous, isTrue);
      expect(result.note, contains('خوانش'));
    });

    test('unknown size yields an empty filter with a custom-size note', () {
      final catalog = testCatalogs()['iran-ettehad']!;
      final result = filterCatalogBySize(catalog, '999mm');
      expect(result.active, isTrue);
      expect(result.unmatched, isTrue);
      expect(result.keys, isEmpty);
      expect(result.parsed, isNotNull);
      expect(result.note, contains('یافت نشد'));
      expect(result.note, contains('سایز سفارشی'));
    });

    test('unit conversion is flagged as needing manual confirmation', () {
      final catalog = testCatalogs()['iran-ettehad']!;
      final result = filterCatalogBySize(catalog, '25.4mm');
      expect(result.active, isTrue);
      if ((result.keys ?? const <String>{}).isNotEmpty) {
        expect(result.needsReviewCount, result.keys!.length);
        expect(result.note, contains('تأیید دستی'));
      } else {
        expect(result.unmatched, isTrue);
      }
    });

    test('category scope keeps matches inside the selected category', () {
      final catalog = testCatalogs()['iran-ettehad']!;
      final category = catalog.categories.firstWhere(
        (c) => c.variants.length >= 2,
      );
      final variant = category.variants.first;
      final result = filterCatalogBySize(
        catalog,
        variant.size,
        categoryId: category.id,
      );
      expect(result.keys, isNotNull);
      for (final key in result.keys!) {
        expect(key.startsWith('${category.id}:'), isTrue);
      }
    });
  });

  group('CatalogScreen size filter UI', () {
    testWidgets('shows engine note and custom-size action for unmatched size', (
      tester,
    ) async {
      final errors = ErrorCollector();
      await pumpScreen(
        tester,
        size: const Size(360, 800),
        home: const CatalogScreen(),
      );
      errors.drain(tester);
      final field = find.byKey(const Key('catalog-size-filter'));
      expect(field, findsOneWidget);
      await tester.enterText(field, '999mm');
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 250));
      errors.drain(tester);
      expect(find.byKey(const Key('catalog-size-filter-note')), findsOneWidget);
      expect(find.textContaining('یافت نشد'), findsWidgets);
      expect(
        find.byKey(const Key('catalog-size-filter-custom')),
        findsOneWidget,
      );
      expect(find.text('کالایی پیدا نشد'), findsOneWidget);

      // Clearing the size filter restores the unfiltered catalog.
      await tester.tap(find.byTooltip('پاک کردن فیلتر سایز'));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 250));
      errors.drain(tester);
      expect(find.byKey(const Key('catalog-size-filter-note')), findsNothing);
      expect(find.text('کالایی پیدا نشد'), findsNothing);
      errors.expectClean('catalog size filter');
    });

    testWidgets('filtering by an exact catalog size keeps matches only', (
      tester,
    ) async {
      final errors = ErrorCollector();
      await pumpScreen(
        tester,
        size: const Size(412, 915),
        home: const CatalogScreen(),
      );
      errors.drain(tester);
      final catalog = testCatalogs()['iran-ettehad']!;
      final category = catalog.categories.firstWhere(
        (c) => c.variants.isNotEmpty,
      );
      final variant = category.variants.first;
      await tester.enterText(
        find.byKey(const Key('catalog-size-filter')),
        variant.size,
      );
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 250));
      errors.drain(tester);
      expect(find.byKey(const Key('catalog-size-filter-note')), findsOneWidget);
      expect(find.textContaining('تطبیق دقیق'), findsWidgets);
      final parsed = parseSize(variant.size, brandId: 'iran-ettehad');
      expect(parsed.original, variant.size);
      errors.expectClean('catalog size filter exact');
    });
  });
}
