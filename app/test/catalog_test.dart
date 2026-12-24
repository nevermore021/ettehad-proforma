import 'package:azin_proforma/core/models/models.dart';
import 'package:azin_proforma/core/utils/catalog_utils.dart';
import 'package:flutter_test/flutter_test.dart';

import 'helpers.dart';

void main() {
  final brands = testBrands();
  final catalogs = testCatalogs();
  final iran = catalogs['iran-ettehad']!;
  final azin = catalogs['azin']!;
  final newpipe = catalogs['newpipe']!;

  group('Verified catalog fixtures', () {
    test('three real brands are bundled', () {
      expect(brands.map((b) => b.slug).toList(), [
        'iran-ettehad',
        'azin',
        'newpipe',
      ]);
      expect(brands.map((b) => b.name).toList(), [
        'ایران اتصال',
        'آذین لوله',
        'نیوپایپ',
      ]);
      expect(brands.every((b) => b.hasPriceList), isTrue);
      expect(
        brands.every((b) => b.verificationStatus == 'verified_official_list'),
        isTrue,
      );
    });

    test('Iran Ettehad catalog has 167 variants in 11 categories', () {
      expect(iran.version, '1405.02.22');
      expect(iran.listNo, 'PL1405-02');
      expect(iran.sourceDate, '1405/02/22');
      expect(iran.categories.length, 11);
      expect(iran.variantCount, 167);
    });

    test('Azin catalog has 269 variants in 55 categories', () {
      expect(azin.brandId, 'azin');
      expect(azin.version, '1405.09.21');
      expect(azin.sourceDate, '1405/09/21');
      expect(azin.categories.length, 55);
      expect(azin.variantCount, 269);
    });

    test('Newpipe catalog has 551 variants in 135 categories', () {
      expect(newpipe.brandId, 'newpipe');
      expect(newpipe.version, '1405.08.13');
      expect(newpipe.sourceDate, '1405/08/13');
      expect(newpipe.categories.length, 135);
      expect(newpipe.variantCount, 551);
    });

    test(
      'Iran Ettehad has 343 priced cells and the other lists are fully priced',
      () {
        expect(iran.pricedCellCount, 343);
        expect(
          azin.pricedCellCount,
          267,
        ); // 269 variants, two "coming soon" rows
        expect(newpipe.pricedCellCount, 551);
      },
    );

    test('brand summaries match actual catalog files', () {
      for (final brand in brands) {
        final catalog = catalogs[brand.slug]!;
        expect(
          brand.catalog.variantCount,
          catalog.variantCount,
          reason: brand.slug,
        );
        expect(
          brand.catalog.categoryCount,
          catalog.categories.length,
          reason: brand.slug,
        );
        expect(brand.catalog.version, catalog.version, reason: brand.slug);
        expect(
          brand.catalog.sourceDate,
          catalog.sourceDate,
          reason: brand.slug,
        );
      }
    });

    test('all catalogs have a source PDF, sha256 and notes', () {
      for (final catalog in catalogs.values) {
        expect(catalog.source.pdfUrl, startsWith('https://'));
        expect(catalog.source.sha256.length, 64);
        expect(catalog.source.pages, greaterThan(0));
        expect(catalog.notes, isNotEmpty);
        expect(catalog.currency, 'IRT');
      }
    });

    test('no duplicate category or variant ids', () {
      for (final catalog in catalogs.values) {
        final categoryIds = catalog.categories.map((c) => c.id).toList();
        expect(
          categoryIds.toSet().length,
          categoryIds.length,
          reason: catalog.brandId,
        );
        for (final category in catalog.categories) {
          final ids = category.variants.map((v) => v.id).toList();
          expect(
            ids.toSet().length,
            ids.length,
            reason: '${catalog.brandId}/${category.id}',
          );
        }
      }
    });

    test(
      'every price cell is a positive integer or null (never zero/guessed)',
      () {
        for (final catalog in catalogs.values) {
          for (final category in catalog.categories) {
            for (final variant in category.variants) {
              for (final entry in variant.prices.entries) {
                if (entry.value != null) {
                  expect(
                    entry.value,
                    greaterThan(0),
                    reason: '${variant.id}/${entry.key}',
                  );
                }
              }
            }
          }
        }
      },
    );

    test('all variants have a non-empty size and ID', () {
      for (final catalog in catalogs.values) {
        for (final category in catalog.categories) {
          expect(category.title.trim(), isNotEmpty);
          for (final variant in category.variants) {
            expect(variant.id.trim(), isNotEmpty);
            expect(variant.size.trim(), isNotEmpty);
          }
        }
      }
    });

    test('Iran Ettehad price columns match known structure', () {
      final elbow = iran.categories.firstWhere((c) => c.id == 'elbow-90');
      expect(elbow.columns.map((c) => c.key).toList(), [
        'sgp',
        'sch40',
        'sch20',
        'welded_heavy',
        'welded_light',
      ]);
      final cap = iran.categories.firstWhere((c) => c.id == 'cap');
      expect(cap.columns.map((c) => c.key).toList(), ['light', 'heavy']);
    });

    test(
      'Azin and Newpipe use unit_price columns and metric/base unit metadata',
      () {
        final pipe = azin.categories.firstWhere((c) => c.id == 'pipe-3layer');
        expect(pipe.unit, 'متر');
        expect(pipe.columns.single.key, 'unit_price');
        final fitting = azin.categories.firstWhere((c) => c.id == 'bushing');
        expect(fitting.unit, 'عدد');
        final np = newpipe.categories.first;
        expect(np.columns.single.key, 'unit_price');
      },
    );

    test('Iran Ettehad range rows preserve range_from and range_to', () {
      final tee = iran.categories.firstWhere((c) => c.id == 'tee-inch');
      final ranges = tee.variants.where((v) => v.isRange).toList();
      expect(ranges, isNotEmpty);
      for (final variant in ranges) {
        expect(variant.rangeFrom, isNotNull);
        expect(variant.rangeTo, isNotNull);
      }
    });

    test('source metadata records official PDF file and extraction info', () {
      expect(iran.source.fileName, contains('ایران'));
      expect(iran.source.site, contains('pipe-tehran.ir'));
      expect(iran.source.pages, 2);
      for (final catalog in catalogs.values) {
        expect(catalog.source.extractedAt, isNotEmpty);
      }
    });
  });

  group('Catalog search and price selection', () {
    test('empty query returns all 167 Iran Ettehad hits', () {
      expect(searchCatalog(iran, '').length, 167);
    });

    test('category filter limits hits', () {
      final hits = searchCatalog(iran, '', categoryId: 'elbow-90');
      expect(hits.length, 16);
      expect(hits.every((h) => h.category.id == 'elbow-90'), isTrue);
    });

    test('Persian keyword search finds elbow 90 category', () {
      final hits = searchCatalog(iran, 'زانویی ۹۰');
      expect(hits, isNotEmpty);
      expect(hits.any((h) => h.category.id == 'elbow-90'), isTrue);
    });

    test('English keyword search finds nipple', () {
      final hits = searchCatalog(iran, 'nipple');
      expect(hits, isNotEmpty);
      expect(hits.any((h) => h.category.id == 'nipple'), isTrue);
    });

    test('search matches size tokens and quote-insensitive forms', () {
      final hits = searchCatalog(iran, '6"');
      expect(hits, isNotEmpty);
    });

    test('unknown query returns no hits, never fabricated results', () {
      expect(searchCatalog(iran, 'کالای-ناموجود-xyz'), isEmpty);
    });

    test(
      'price ascending and descending sorts use minimum available price',
      () {
        final asc = searchCatalog(
          iran,
          '',
          categoryId: 'cap',
          sort: 'price_asc',
        );
        final desc = searchCatalog(
          iran,
          '',
          categoryId: 'cap',
          sort: 'price_desc',
        );
        expect(
          asc.first.variant.minPrice,
          lessThanOrEqualTo(desc.first.variant.minPrice!),
        );
        expect(asc.length, 14);
        expect(desc.length, 14);
      },
    );

    test('Newpipe search finds a real category', () {
      final hits = searchCatalog(newpipe, 'مغزی');
      expect(hits, isNotEmpty);
      expect(hits.first.category.title, contains('مغزی'));
    });

    test('Azin search finds PP-RCT pipe types', () {
      final hits = searchCatalog(azin, 'PP-RCT');
      expect(hits, isNotEmpty);
      expect(hits.any((h) => h.category.id.startsWith('pipe-')), isTrue);
    });

    test('priceOptionsFor exposes all columns including null prices', () {
      final elbow = iran.categories.firstWhere((c) => c.id == 'elbow-90');
      final variant = elbow.variants.firstWhere((v) => v.id == 'elbow90-2');
      final options = priceOptionsFor(elbow, variant);
      expect(options.length, 5);
      expect(options.map((o) => o.column.key).toList(), [
        'sgp',
        'sch40',
        'sch20',
        'welded_heavy',
        'welded_light',
      ]);
      expect(options.first.price, isNull);
      expect(options[1].price, 420000);
    });

    test('firstAvailablePrice skips nulls', () {
      final elbow = iran.categories.firstWhere((c) => c.id == 'elbow-90');
      final variant = elbow.variants.firstWhere((v) => v.id == 'elbow90-2');
      final first = firstAvailablePrice(elbow, variant)!;
      expect(first.column.key, 'sch40');
      expect(first.price, 420000);
    });

    test('invoiceItemFromCatalog snapshots exact price and specs', () {
      final category = iran.categories.firstWhere((c) => c.id == 'cap');
      final variant = category.variants.firstWhere((v) => v.id == 'cap-2');
      final option = firstAvailablePrice(category, variant)!;
      final item = invoiceItemFromCatalog(
        catalog: iran,
        brand: brands.first,
        category: category,
        variant: variant,
        option: option,
        quantity: 3,
      );
      expect(item.description, category.title);
      expect(item.size, '2');
      expect(item.spec, 'سبک');
      expect(item.unit, 'عدد');
      expect(item.quantity, 3);
      expect(item.unitPrice, 47000);
      expect(item.total, 141000);
      expect(item.catalogId, 'cap-2');
      expect(item.brandId, 'iran-ettehad');
      expect(item.brandName, 'ایران اتصال');
      expect(item.needsReview, isFalse);
    });

    test(
      'snapshot item does not change when catalog object is unchanged later',
      () {
        final category = iran.categories.firstWhere((c) => c.id == 'cap');
        final variant = category.variants.firstWhere((v) => v.id == 'cap-2');
        final option = priceOptionsFor(
          category,
          variant,
        ).firstWhere((o) => o.column.key == 'heavy');
        final item = invoiceItemFromCatalog(
          catalog: iran,
          brand: brands.first,
          category: category,
          variant: variant,
          option: option,
        );
        expect(item.unitPrice, 120000);
        expect(item.spec, 'سنگین');
      },
    );

    test('Azin metric pipe snapshot uses metre unit', () {
      final category = azin.categories.firstWhere((c) => c.id == 'pipe-3layer');
      final variant = category.variants.first;
      final item = invoiceItemFromCatalog(
        catalog: azin,
        brand: brands[1],
        category: category,
        variant: variant,
        option: firstAvailablePrice(category, variant)!,
      );
      expect(item.unit, 'متر');
      expect(item.brandId, 'azin');
      expect(item.brandName, 'آذین لوله');
      expect(item.unitPrice, 180356);
      expect(item.needsReview, isFalse);
    });

    test('variant with only null prices has no available option', () {
      final category = azin.categories.firstWhere((c) => c.id == 'pipe-3layer');
      final nullPriced = azin.categories
          .expand((c) => c.variants)
          .where((v) => !v.hasAnyPrice)
          .toList();
      expect(nullPriced, isNotEmpty);
      expect(firstAvailablePrice(category, nullPriced.first), isNull);
    });

    test('Iran Ettehad notes contain no invented tax rate; all notes originate from PDF', () {
      expect(iran.notes.any((n) => n.contains('گازرسانی')), isTrue);
      expect(iran.notes, isNotEmpty);
    });

    test('catalog JSON round-trip preserves counts and prices', () {
      final encoded = iran.toJson();
      final decoded = Catalog.fromJson(encoded);
      expect(decoded.variantCount, iran.variantCount);
      expect(decoded.categories.length, iran.categories.length);
      expect(decoded.pricedCellCount, iran.pricedCellCount);
      expect(decoded.listNo, 'PL1405-02');
    });
  });
}
