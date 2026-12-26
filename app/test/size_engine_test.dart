// Pure-Dart tests for the size standardisation engine (SIZE-1..SIZE-6).
// No fonts, assets or widgets are required. Catalog fixtures are the real
// backend/wordpress-plugin/data/catalog.*.json files, not the app asset copies.
import 'dart:convert';
import 'dart:io';

import 'package:azin_proforma/core/models/models.dart';
import 'package:azin_proforma/core/services/size_engine.dart';
import 'package:flutter_test/flutter_test.dart';

late Map<String, Catalog> _catalogs;
late SizeStandardizer _standardizer;

const _catalogSlugs = ['azin', 'iran-ettehad', 'newpipe'];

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

void _loadCatalogs() {
  final dir = _locateDataDir();
  _catalogs = {
    for (final slug in _catalogSlugs)
      slug: Catalog.fromJson(
        jsonDecode(File('$dir/catalog.$slug.json').readAsStringSync())
            as Map<String, dynamic>,
      ),
  };
  _standardizer = SizeStandardizer.fromCatalogs(_catalogs.values.toList());
}

void main() {
  setUpAll(_loadCatalogs);

  // -----------------------------------------------------------------------
  // Parsing: digits, units, fractions, Persian words
  // -----------------------------------------------------------------------
  group('parse — digits, units, fractions and Persian words', () {
    test('preserves original input verbatim for every catalog raw size', () {
      expect(_standardizer.references, hasLength(987));
      for (final ref in _standardizer.references) {
        expect(
          ref.parsed.original,
          ref.rawSize,
          reason: 'original must stay verbatim for ${ref.variantId}',
        );
        expect(
          ref.parsed.tokens,
          isNotEmpty,
          reason: 'tokens must be populated for ${ref.rawSize}',
        );
        expect(
          ref.normalizedKey,
          isNotEmpty,
          reason: 'canonical key required for ${ref.rawSize}',
        );
      }
    });

    test(
      'Persian digits, Arabic-Indic digits and original-preserving parse',
      () {
        final persian = parseSize('۱ اینچ');
        expect(persian.original, '۱ اینچ');
        expect(persian.unit, SizeUnit.inch);
        expect(persian.value, 1);
        expect(persian.kind, SizeKind.nominalInch);
        expect(persian.normalizedKey, 'mm:25.4');

        final arabic = parseSize('٣/٤ اینچ');
        expect(arabic.original, '٣/٤ اینچ');
        expect(arabic.unit, SizeUnit.inch);
        expect(arabic.value, closeTo(0.75, 1e-9));
        expect(arabic.normalizedKey, 'mm:19.05');
      },
    );

    test('inch markers: quote, doubled apostrophe, inch, in, Persian inch', () {
      for (final input in ['1"', "1''", '1 inch', '1 in', '1اینچ', '1 INCH']) {
        final parsed = parseSize(input);
        expect(parsed.original, input);
        expect(parsed.unit, SizeUnit.inch, reason: input);
        expect(parsed.value, 1, reason: input);
        expect(parsed.normalizedKey, 'mm:25.4', reason: input);
        expect(parsed.kind, SizeKind.nominalInch, reason: input);
      }
    });

    test('decimal dot / Arabic decimal separator and cm/mm conversions', () {
      final cm = parseSize('2.5 cm');
      expect(cm.unit, SizeUnit.centimetre);
      expect(cm.value, 2.5);
      expect(cm.normalizedKey, 'mm:25'); // mathematical 2.5 × 10 mm
      expect(cm.kind, SizeKind.centimetre);

      final persianCm = parseSize('۲٫۵ سانت');
      expect(persianCm.original, '۲٫۵ سانت');
      expect(persianCm.unit, SizeUnit.centimetre);
      expect(persianCm.value, 2.5);
      expect(persianCm.normalizedKey, 'mm:25');

      final inchDecimal = parseSize('1.5"');
      expect(inchDecimal.unit, SizeUnit.inch);
      expect(inchDecimal.value, 1.5);
      expect(inchDecimal.normalizedKey, 'mm:38.1');

      final arabicDecimal = parseSize('1٫5 اینچ');
      expect(arabicDecimal.original, '1٫5 اینچ');
      expect(arabicDecimal.unit, SizeUnit.inch);
      expect(arabicDecimal.value, 1.5);
    });

    test('fractions and mixed numbers', () {
      final bare = parseSize('3/4');
      expect(bare.kind, SizeKind.fraction);
      expect(bare.unit, SizeUnit.inch);
      expect(bare.value, 0.75);
      expect(bare.normalizedKey, 'mm:19.05');

      final marked = parseSize('3/4"');
      expect(marked.kind, SizeKind.nominalInch);
      expect(marked.normalizedKey, 'mm:19.05');

      final mixed = parseSize('1 1/2"');
      expect(mixed.unit, SizeUnit.inch);
      expect(mixed.value, 1.5);
      expect(mixed.normalizedKey, 'mm:38.1');

      final bareMixed = parseSize('2 1/2');
      expect(bareMixed.kind, SizeKind.fraction);
      expect(bareMixed.value, 2.5);
      expect(bareMixed.normalizedKey, 'mm:63.5');
    });

    test('Persian number words: یک، نیم، یک و نیم، سه چهارم …', () {
      final cases = <String, String>{
        'یک اینچ': 'mm:25.4',
        'نیم اینچ': 'mm:12.7',
        'یک و نیم اینچ': 'mm:38.1',
        'سه چهارم اینچ': 'mm:19.05',
        'دو و نیم اینچ': 'mm:63.5',
        'دو اینچ': 'mm:50.8',
        'یک و سه چهارم اینچ': 'mm:44.45',
        'هفت و یک چهارم اینچ': 'mm:184.15',
        'بیست و پنج میلی‌متر': 'mm:25',
        'پنج میل': 'mm:5',
      };
      for (final entry in cases.entries) {
        final parsed = parseSize(entry.key);
        expect(parsed.original, entry.key);
        expect(parsed.normalizedKey, entry.value, reason: entry.key);
        expect(parsed.ambiguous, isFalse, reason: entry.key);
      }
      final bareFraction = parseSize('سه چهارم');
      expect(bareFraction.kind, SizeKind.fraction);
      expect(bareFraction.normalizedKey, 'mm:19.05');
    });

    test('mixed number with Persian conjunction and digits: ۷ و ۱/۴ اینچ', () {
      for (final input in ['۷ و ۱/۴ اینچ', '7 و 1/4 اینچ', '7.25 اینچ']) {
        final parsed = parseSize(input);
        expect(parsed.original, input);
        expect(parsed.unit, SizeUnit.inch, reason: input);
        expect(parsed.value, closeTo(7.25, 1e-9), reason: input);
        expect(parsed.normalizedKey, 'mm:184.15', reason: input);
      }
    });

    test('millimetre units: mm, میلی‌متر, میل', () {
      for (final input in ['25 mm', '۲۵ میلی‌متر', '25 میل', '25mm']) {
        final parsed = parseSize(input);
        expect(parsed.unit, SizeUnit.millimetre, reason: input);
        expect(parsed.value, 25, reason: input);
        expect(parsed.normalizedKey, 'mm:25', reason: input);
        expect(parsed.kind, SizeKind.millimetre, reason: input);
      }
    });

    test('cm equivalents: 2.54 cm == 1 inch, 50 cm == 500 mm', () {
      final twoPointFiveFour = parseSize('2.54 cm');
      expect(twoPointFiveFour.normalizedKey, 'mm:25.4');
      expect(twoPointFiveFour.unit, SizeUnit.centimetre);

      final fiftyCm = parseSize('50 cm');
      expect(fiftyCm.normalizedKey, 'mm:500');
    });

    test('500 mm is flagged as a length/dimension, not a pipe bore', () {
      final parsed = parseSize('500 mm');
      expect(parsed.kind, SizeKind.millimetre);
      expect(parsed.measurementType, SizeMeasurementType.lengthOrDimension);
      expect(parsed.flags, contains('length_dimension_suspected'));
      expect(parsed.normalizedKey, 'mm:500');
    });
  });

  // -----------------------------------------------------------------------
  // Parsing: combinations, ranges, ambiguity
  // -----------------------------------------------------------------------
  group('parse — combos, ranges and ambiguity', () {
    test('multipliers ×, x, * and در are equivalent', () {
      for (final input in [
        '20×1/2',
        '20x1/2',
        '20*1/2',
        '20 * 1/2',
        '20 در 1/2',
        '20×1/2"',
        '20*1/2"',
      ]) {
        final parsed = parseSize(input);
        expect(parsed.kind, SizeKind.combo, reason: input);
        expect(parsed.ambiguous, isFalse, reason: input);
        expect(parsed.normalizedKey, 'mm:20*mm:12.7', reason: input);
        expect(parsed.parts, hasLength(2), reason: input);
        expect(parsed.parts[0].unit, SizeUnit.millimetre, reason: input);
        expect(parsed.parts[1].unit, SizeUnit.inch, reason: input);
        expect(parsed.parts[0].value, 20, reason: input);
        expect(parsed.parts[1].value, 0.5, reason: input);
        expect(parsed.flags, contains('mixed_unit_combo'), reason: input);
      }
    });

    test('25 به 20 is an ordered 25 mm × 20 mm combo', () {
      for (final input in ['25 به 20', '25×20', '25*20', '25 در 20', '25x20']) {
        final parsed = parseSize(input);
        expect(parsed.kind, SizeKind.combo, reason: input);
        expect(parsed.ambiguous, isFalse, reason: input);
        expect(parsed.normalizedKey, 'mm:25*mm:20', reason: input);
        expect(parsed.parts.map((p) => p.unit).toSet(), {SizeUnit.millimetre});
      }
      expect(parseSize('20 به 25').normalizedKey, 'mm:20*mm:25');
    });

    test('1 inch to 3/4 inch (Persian words + digits)', () {
      final parsed = parseSize('۱ اینچ به ۳/۴');
      expect(parsed.original, '۱ اینچ به ۳/۴');
      expect(parsed.kind, SizeKind.combo);
      expect(parsed.ambiguous, isFalse);
      expect(parsed.normalizedKey, 'mm:25.4*mm:19.05');
      expect(parseSize('1"*3/4"').normalizedKey, parsed.normalizedKey);
    });

    test('mixed/compound catalog-style 1 1/2"*50 is inch × mm', () {
      final parsed = parseSize('1 1/2"*50');
      expect(parsed.kind, SizeKind.combo);
      expect(parsed.ambiguous, isFalse);
      expect(parsed.normalizedKey, 'mm:38.1*mm:50');
      expect(parsed.parts[0].unit, SizeUnit.inch);
      expect(parsed.parts[1].unit, SizeUnit.millimetre);
    });

    test('all-bare 8*2 defaults to inch; 10*4 stays ambiguous', () {
      final eightByTwo = parseSize('8*2');
      expect(eightByTwo.kind, SizeKind.combo);
      expect(eightByTwo.ambiguous, isFalse);
      expect(eightByTwo.normalizedKey, 'mm:203.2*mm:50.8');

      final tenByFour = parseSize('10*4');
      expect(tenByFour.ambiguous, isTrue);
      expect(tenByFour.candidates.map((c) => c.key).toSet(), {
        'mm:254*mm:101.6',
        'mm:10*mm:4',
      });
    });

    test('ranges: تا and hyphen; brand context resolves 9-12 to mm', () {
      final teeRange = parseSize('10"*4" تا 10"*8"');
      expect(teeRange.kind, SizeKind.range);
      expect(teeRange.ambiguous, isFalse);
      expect(teeRange.isRange, isTrue);
      expect(teeRange.parts, hasLength(2));
      expect(teeRange.rangeToParts, hasLength(2));
      expect(teeRange.normalizedKey, 'range[mm:254*mm:101.6..mm:254*mm:203.2]');
      expect(teeRange.measurementType, SizeMeasurementType.rangeEnvelope);

      final freeHyphen = parseSize('9-12');
      expect(freeHyphen.kind, SizeKind.ambiguous);
      expect(freeHyphen.isRange, isTrue);
      expect(freeHyphen.candidates, hasLength(2));

      final newpipeRange = parseSize('9-12', brandId: 'newpipe');
      expect(newpipeRange.kind, SizeKind.range);
      expect(newpipeRange.ambiguous, isFalse);
      expect(newpipeRange.unit, SizeUnit.millimetre);
      expect(newpipeRange.normalizedKey, 'range[mm:9..mm:12]');
    });

    test('bare 20 returns mm and inch candidates — never a single guess', () {
      final parsed = parseSize('20');
      expect(parsed.kind, SizeKind.ambiguous);
      expect(parsed.ambiguous, isTrue);
      expect(parsed.ambiguityNote, isNotNull);
      expect(parsed.candidates.length, greaterThan(1));
      expect(parsed.candidates.map((c) => c.key).toSet(), {'mm:20', 'mm:508'});
      final mm = parsed.candidates.firstWhere((c) => c.key == 'mm:20');
      final inch = parsed.candidates.firstWhere((c) => c.key == 'mm:508');
      expect(mm.unit, SizeUnit.millimetre);
      expect(mm.value, 20);
      expect(inch.unit, SizeUnit.inch);
      expect(inch.value, 20);
      expect(mm.reason, isNotEmpty);
      expect(inch.reason, isNotEmpty);
      expect(mm.confidence, isNot(inch.confidence));
    });

    test('2/5 is ambiguous without context: 2.5 inch vs literal 0.4 inch', () {
      final parsed = parseSize('2/5');
      expect(parsed.kind, SizeKind.ambiguous);
      expect(parsed.ambiguous, isTrue);
      expect(parsed.candidates.map((c) => c.key).toSet(), {
        'mm:63.5',
        'mm:10.16',
      });
      expect(parsed.flags, contains('decimal_slash_2_5'));
      final decimal = parsed.candidates.firstWhere((c) => c.key == 'mm:63.5');
      final literal = parsed.candidates.firstWhere((c) => c.key == 'mm:10.16');
      expect(decimal.value, 2.5);
      expect(literal.value, 0.4);
    });

    test('4*110 is ambiguous but prefers the inch×mm reading', () {
      final parsed = parseSize('4*110');
      expect(parsed.ambiguous, isTrue);
      expect(parsed.candidates.map((c) => c.key).toSet(), {
        'mm:101.6*mm:110',
        'mm:4*mm:110',
      });
      expect(parsed.normalizedKey, 'mm:101.6*mm:110');
      expect(parsed.flags, contains('ambiguous_unit'));
    });

    test(
      'brand context resolves bare 20, 16 and 2/5 (Azin/Newpipe vs Iran)',
      () {
        final azin20 = parseSize('20', brandId: 'azin');
        expect(azin20.ambiguous, isFalse);
        expect(azin20.normalizedKey, 'mm:20');
        expect(azin20.kind, SizeKind.millimetre);

        final iran20 = parseSize('20', brandId: 'iran-ettehad');
        expect(iran20.ambiguous, isFalse);
        expect(iran20.normalizedKey, 'mm:508');
        expect(iran20.kind, SizeKind.nominalInch);

        final newpipe16 = parseSize('16', brandId: 'newpipe');
        expect(newpipe16.ambiguous, isFalse);
        expect(newpipe16.normalizedKey, 'mm:16');

        final iranTwoFifth = parseSize('2/5', brandId: 'iran-ettehad');
        expect(iranTwoFifth.ambiguous, isFalse);
        expect(iranTwoFifth.normalizedKey, 'mm:63.5');
        expect(iranTwoFifth.value, 2.5);
        expect(iranTwoFifth.kind, SizeKind.nominalInch);
        expect(iranTwoFifth.flags, contains('decimal_slash_2_5'));

        final iranCombo = parseSize('2/5*2', brandId: 'iran-ettehad');
        expect(iranCombo.ambiguous, isFalse);
        expect(iranCombo.normalizedKey, 'mm:63.5*mm:50.8');
      },
    );

    test(
      'Azin 4*110 is flagged; PDF text layer confirms the missing inch mark',
      () {
        final parsed = parseSize('4*110', brandId: 'azin');
        expect(parsed.ambiguous, isTrue);
        expect(parsed.normalizedKey, 'mm:101.6*mm:110');
        expect(parsed.candidates.map((c) => c.key).toSet(), {
          'mm:101.6*mm:110',
          'mm:4*mm:110',
        });
        expect(parsed.flags, contains('raw_missing_inch_mark_pdf_confirms'));
        expect(parsed.preferred.confidence, lessThan(0.8));
      },
    );

    test('bare-number thresholds: small→inch, 10–24 ambiguous, ≥25→mm', () {
      expect(parseSize('9').normalizedKey, 'mm:228.6');
      expect(parseSize('9').kind, SizeKind.nominalInch);
      expect(parseSize('10').candidates.map((c) => c.key).toSet(), {
        'mm:254',
        'mm:10',
      });
      expect(parseSize('16').candidates.map((c) => c.key).toSet(), {
        'mm:16',
        'mm:406.4',
      });
      expect(parseSize('24').candidates.map((c) => c.key).toSet(), {
        'mm:24',
        'mm:609.6',
      });
      final twentyFive = parseSize('25');
      expect(twentyFive.ambiguous, isFalse);
      expect(twentyFive.normalizedKey, 'mm:25');
      expect(twentyFive.kind, SizeKind.millimetre);
      expect(parseSize('110').normalizedKey, 'mm:110');
    });
  });

  // -----------------------------------------------------------------------
  // Non-dimensional catalog values and tokens
  // -----------------------------------------------------------------------
  group('parse — non-dimensional catalog values and tokens', () {
    test('thread designators M10 and M10*1"', () {
      final m10 = parseSize('M10');
      expect(m10.kind, SizeKind.thread);
      expect(m10.normalizedKey, 'thread:m10');
      expect(m10.measurementType, SizeMeasurementType.threadSize);
      expect(m10.flags, contains('thread_designation'));

      final combo = parseSize('M10*1"');
      expect(combo.kind, SizeKind.combo);
      expect(combo.normalizedKey, 'thread:m10*mm:25.4');
      expect(combo.parts.first.isThread, isTrue);
      expect(combo.parts.first.threadDesignation, 'M10');
    });

    test('manifold branch counts 2b..10b are not diameters', () {
      for (final input in ['2b', '10b', '۱۲b']) {
        final parsed = parseSize(input);
        expect(parsed.kind, SizeKind.branchCount, reason: input);
        expect(
          parsed.measurementType,
          SizeMeasurementType.branchCount,
          reason: input,
        );
        expect(parsed.normalizedKey, startsWith('branch:'), reason: input);
        expect(
          parsed.flags,
          contains('branch_count_not_a_size'),
          reason: input,
        );
      }
      expect(parseSize('2b').normalizedKey, 'branch:2');
      expect(parseSize('10b').normalizedKey, 'branch:10');
    });

    test('model names, colours and accessory names are kept verbatim', () {
      final tf = parseSize('TF-6');
      expect(tf.kind, SizeKind.modelOrText);
      expect(tf.measurementType, SizeMeasurementType.modelOrNonDimensional);
      expect(tf.normalizedKey, 'model:tf-6');
      expect(tf.original, 'TF-6');

      final digital = parseSize('دیجیتال 1');
      expect(digital.kind, SizeKind.modelOrText);
      expect(digital.normalizedKey, startsWith('model:'));
      expect(digital.original, 'دیجیتال 1');

      final colour = parseSize('آبی');
      expect(colour.kind, SizeKind.modelOrText);
      expect(colour.normalizedKey, startsWith('text:'));
      expect(colour.original, 'آبی');

      final wrench = parseSize('آچار شیر تنظیم نیوکلکتور');
      expect(wrench.kind, SizeKind.modelOrText);
      expect(wrench.original, 'آچار شیر تنظیم نیوکلکتور');
    });

    test('tokens are structured and include numbers, separators and units', () {
      final combo = parseSize('20×1/2"');
      expect(combo.tokens.map((t) => t.type).toList(), [
        'integer',
        'multiplier',
        'fraction',
        'unit',
      ]);
      expect(combo.tokens[0].value, 20);
      expect(combo.tokens[2].value, 0.5);
      expect(combo.tokens[3].unit, SizeUnit.inch);

      final persian = parseSize('۱ اینچ');
      expect(persian.tokens.map((t) => t.type).toList(), ['integer', 'unit']);
      expect(persian.tokens.last.unit, SizeUnit.inch);

      final qualified = parseSize('1/2"*1" (10b)');
      expect(qualified.qualifiers, hasLength(1));
      expect(qualified.qualifiers.single.type, 'branchCount');
      expect(qualified.qualifiers.single.value, 10);
      expect(qualified.tokens.any((t) => t.type == 'qualifier'), isTrue);
    });
  });

  // -----------------------------------------------------------------------
  // Reference mapping: counts and coverage
  // -----------------------------------------------------------------------
  group('reference — counts and coverage', () {
    test('987 rows, 345 brand-distinct raw sizes, 306 globally distinct', () {
      expect(_standardizer.references, hasLength(987));
      final brandDistinct = <String>{};
      for (final slug in _catalogSlugs) {
        final refs = _standardizer.referencesFor(brand: slug);
        final raws = refs.map((r) => r.rawSize).toSet();
        brandDistinct.addAll(raws.map((r) => '$slug|$r'));
        expect(raws, isNotEmpty);
      }
      expect(brandDistinct, hasLength(345));
      final globalRaw = _standardizer.references.map((r) => r.rawSize).toSet();
      expect(globalRaw, hasLength(306));
    });

    test(
      'per-brand stats: 74/87/184 distinct raw sizes; 55/11/135 categories',
      () {
        final azin = _standardizer.statsFor('azin');
        final iran = _standardizer.statsFor('iran-ettehad');
        final newpipe = _standardizer.statsFor('newpipe');

        expect(azin.categories, 55);
        expect(azin.variants, 269);
        expect(azin.distinctRawSizes, 74);
        expect(azin.distinctCategorySizeGroups, 265);
        expect(azin.matchedVariants, 269);
        expect(azin.matchedRawSizes, 74);
        expect(azin.coveragePercent, 100.0);
        expect(azin.customSizes, 0);

        expect(iran.categories, 11);
        expect(iran.variants, 167);
        expect(iran.distinctRawSizes, 87);
        expect(iran.distinctCategorySizeGroups, 167);
        expect(iran.matchedVariants, 167);
        expect(iran.matchedRawSizes, 87);
        expect(iran.coveragePercent, 100.0);
        expect(iran.customSizes, 0);

        expect(newpipe.categories, 135);
        expect(newpipe.variants, 551);
        expect(newpipe.distinctRawSizes, 184);
        expect(newpipe.distinctCategorySizeGroups, 546);
        expect(newpipe.matchedVariants, 551);
        expect(newpipe.matchedRawSizes, 184);
        expect(newpipe.coveragePercent, 100.0);
        expect(newpipe.customSizes, 0);

        expect(azin.unmatchedVariants, 0);
        expect(iran.unmatchedVariants, 0);
        expect(newpipe.unmatchedVariants, 0);
      },
    );

    test('every brand-distinct raw size round-trips via top-level searchBySize', () {
      for (final slug in _catalogSlugs) {
        final catalog = _catalogs[slug]!;
        final seen = <String>{};
        for (final ref in _standardizer.referencesFor(brand: slug)) {
          if (!seen.add(ref.rawSize)) continue;
          final result = searchBySize(
            catalog,
            ref.rawSize,
            categoryId: ref.categoryId,
          );
          final found = result.matches.any(
            (m) =>
                m.reference.categoryId == ref.categoryId &&
                m.reference.variantId == ref.variantId,
          );
          expect(
            found,
            isTrue,
            reason:
                'searchBySize("${ref.rawSize}") missed ${ref.categoryId}/${ref.variantId}',
          );
        }
        expect(seen, hasLength(_standardizer.statsFor(slug).distinctRawSizes));
      }
    });

    test('every (category, raw size) group round-trips through match', () {
      var groupsChecked = 0;
      for (final slug in _catalogSlugs) {
        final groups = <String, List<SizeReference>>{};
        for (final ref in _standardizer.referencesFor(brand: slug)) {
          groups
              .putIfAbsent('${ref.categoryId}\u0000${ref.rawSize}', () => [])
              .add(ref);
        }
        for (final group in groups.values) {
          groupsChecked++;
          final result = _standardizer.match(
            group.first.rawSize,
            brand: slug,
            categoryId: group.first.categoryId,
          );
          final hitIds = result.matches
              .map((m) => '${m.reference.categoryId}::${m.reference.variantId}')
              .toSet();
          for (final ref in group) {
            expect(
              hitIds.contains('${ref.categoryId}::${ref.variantId}'),
              isTrue,
              reason:
                  'raw "${ref.rawSize}" missed ${ref.categoryId}/${ref.variantId}',
            );
          }
        }
      }
      expect(groupsChecked, 978);
    });

    test(
      'DN, NPS and OD are unknown for every row — no invented equivalents',
      () {
        for (final ref in _standardizer.references) {
          expect(ref.dn, 'unknown', reason: ref.variantId);
          expect(ref.nps, 'unknown', reason: ref.variantId);
          expect(ref.od, 'unknown', reason: ref.variantId);
          expect(ref.standardNeedsReview, isTrue);
          expect(ref.standardReference, contains('not stated'));
          expect(ref.sourceRef, contains('variant='));
        }
      },
    );

    test('cross-brand conflict is preserved: bare 20 is mm vs inch', () {
      final conflicts = _standardizer.conflicts;
      expect(conflicts, hasLength(1));
      final conflict = conflicts.single;
      expect(conflict.rawSize, '20');
      expect(conflict.keysByBrand['azin'], ['mm:20']);
      expect(conflict.keysByBrand['newpipe'], ['mm:20']);
      expect(conflict.keysByBrand['iran-ettehad'], ['mm:508']);
      expect(conflict.resolution, contains('Context-dependent'));
      expect(conflict.resolution, contains('20 inch'));
    });

    test('ambiguous raw sizes: only Azin 4*110', () {
      final azin = _standardizer.statsFor('azin');
      final iran = _standardizer.statsFor('iran-ettehad');
      final newpipe = _standardizer.statsFor('newpipe');
      expect(azin.ambiguousRawSizeList, ['4*110']);
      expect(azin.ambiguousVariants, 1);
      expect(iran.ambiguousRawSizeList, isEmpty);
      expect(newpipe.ambiguousRawSizeList, isEmpty);
      expect(azin.needsReviewRawSizeList, ['4*110', '500 mm']);
    });

    test('non-dimensional, range, length and thread sets are tracked', () {
      final azin = _standardizer.statsFor('azin');
      final iran = _standardizer.statsFor('iran-ettehad');
      final newpipe = _standardizer.statsFor('newpipe');

      expect(azin.nonDimensionalVariants, 0);
      expect(azin.rangeVariants, 0);
      expect(azin.lengthDimensionVariants, 1);

      expect(iran.nonDimensionalVariants, 0);
      expect(iran.rangeVariants, 4);
      expect(iran.lengthDimensionVariants, 0);

      expect(newpipe.nonDimensionalVariants, 66);
      expect(newpipe.nonDimensionalRawSizes, 19);
      expect(newpipe.branchCountVariants, 58);
      expect(newpipe.modelTextVariants, 8);
      expect(newpipe.rangeVariants, 8);
      expect(newpipe.lengthDimensionVariants, 0);

      final newpipeRefs = _standardizer.referencesFor(brand: 'newpipe');
      expect(
        newpipeRefs.where((r) => r.flags.contains('thread_designation')).length,
        4,
      );
      expect(newpipeRefs.where((r) => r.kind == SizeKind.thread).length, 1);
      final foam = _standardizer.referencesFor(
        brand: 'newpipe',
        categoryId: 'foam-anti-uv',
      );
      expect(foam, hasLength(8));
      expect(foam.every((r) => r.isRange), isTrue);
      expect(foam.every((r) => r.parsed.unit == SizeUnit.millimetre), isTrue);
    });

    test('Iran reducer-mm/tee-mm label conflict is flagged, not converted', () {
      final iran = _standardizer.statsFor('iran-ettehad');
      expect(iran.categoryLabelConflictCategories, ['reducer-mm', 'tee-mm']);
      final flagged = _standardizer
          .referencesFor(brand: 'iran-ettehad')
          .where(
            (r) => r.flags.any((f) => f.startsWith('category_label_conflict')),
          )
          .toList();
      expect(flagged, hasLength(57));
      expect(flagged.every((r) => r.needsReview), isTrue);

      // 2/5*2 is 2.5" × 2" even though the category slug says mm.
      final reducer = _standardizer.referenceForVariant(
        'iran-ettehad',
        'reducer-mm-2-5-2',
      );
      expect(reducer, isNotNull);
      expect(reducer!.rawSize, '2/5*2');
      expect(reducer.normalizedKey, 'mm:63.5*mm:50.8');
      expect(reducer.parts.every((p) => p.unit == SizeUnit.inch), isTrue);
      expect(reducer.categoryId, 'reducer-mm');
      expect(reducer.needsReview, isTrue);

      final tee = _standardizer.referenceForVariant(
        'iran-ettehad',
        'tee-mm-2-2',
      );
      expect(tee, isNotNull);
      expect(tee!.normalizedKey, 'mm:50.8*mm:50.8');
      expect(tee.parts.every((p) => p.unit == SizeUnit.inch), isTrue);
    });

    test('source provenance: catalog file, variant id and printed code', () {
      final ref = _standardizer.referenceForVariant(
        'azin',
        'bushing-single-855341145',
      );
      expect(ref, isNotNull);
      expect(ref!.rawSize, '4*110');
      expect(ref.variantCode, '855341145');
      expect(
        ref.catalogFile,
        'backend/wordpress-plugin/data/catalog.azin.json',
      );
      expect(ref.sourceRef, contains('bushing-single-855341145'));
      expect(ref.sourceRef, contains('catalog.azin.json'));

      final pipe = _standardizer.referenceForVariant(
        'azin',
        'pipe-3layer-819121020',
      );
      expect(pipe!.variantCode, '819121020');
      expect(pipe.rawSize, '20');
      expect(pipe.normalizedKey, 'mm:20');

      final iranCap = _standardizer.referenceForVariant(
        'iran-ettehad',
        'cap-2-5',
      );
      expect(iranCap!.rawSize, '2/5');
      expect(iranCap.normalizedKey, 'mm:63.5');
      expect(iranCap.variantCode, isEmpty);
      expect(
        iranCap.catalogFile,
        'backend/wordpress-plugin/data/catalog.iran-ettehad.json',
      );
    });

    test('Azin 4*110 row is ambiguous and flagged in the reference table', () {
      final ref = _standardizer.referenceForVariant(
        'azin',
        'bushing-single-855341145',
      )!;
      expect(ref.isAmbiguous, isTrue);
      expect(ref.status, 'ambiguous_size');
      expect(ref.flags, contains('ambiguous_unit'));
      expect(ref.flags, contains('raw_missing_inch_mark_pdf_confirms'));
      expect(ref.parsed.candidates.map((c) => c.key).toSet(), {
        'mm:101.6*mm:110',
        'mm:4*mm:110',
      });
      expect(ref.confidenceLabel, isNot('high'));
    });
  });

  // -----------------------------------------------------------------------
  // Matching: scope, units, no false matches
  // -----------------------------------------------------------------------
  group('matching — scope, units and no false matches', () {
    test('exact raw string wins first (score 1.0)', () {
      final result = _standardizer.match(
        '3/4"',
        brand: 'azin',
        categoryId: 'plug-tall',
      );
      expect(result.matches, hasLength(2));
      for (final match in result.matches) {
        expect(match.type, SizeMatchType.exactRaw);
        expect(match.score, 1.0);
        expect(match.needsConfirmation, isFalse);
        expect(match.reference.categoryId, 'plug-tall');
        expect(match.reference.rawSize, '3/4"');
      }
      expect(result.message, isNull);
      expect(result.isEmpty, isFalse);
    });

    test('bare fraction matches its own inch category after normalisation', () {
      final result = _standardizer.match(
        '3/4',
        brand: 'newpipe',
        categoryId: 'threaded-elbow-45',
      );
      expect(result.matches, hasLength(1));
      final match = result.matches.single;
      expect(match.reference.rawSize, '3/4"');
      expect(match.type, SizeMatchType.exactNormalized);
      expect(match.score, 0.97);
    });

    test(
      'never cross-category when a category is given (plug vs plug-short)',
      () {
        final tall = _standardizer.match(
          '3/4"',
          brand: 'azin',
          categoryId: 'plug-tall',
        );
        expect(tall.matches, isNotEmpty);
        expect(
          tall.matches.every((m) => m.reference.categoryId == 'plug-tall'),
          isTrue,
        );
        expect(
          tall.matches.any((m) => m.reference.categoryId == 'plug-short'),
          isFalse,
        );

        final short = _standardizer.match(
          '3/4"',
          brand: 'azin',
          categoryId: 'plug-short',
        );
        expect(short.matches, isNotEmpty);
        expect(
          short.matches.every((m) => m.reference.categoryId == 'plug-short'),
          isTrue,
        );
        expect(
          short.matches.any((m) => m.reference.categoryId == 'plug-tall'),
          isFalse,
        );

        // Both groups exist in the brand-wide search; they stay distinct rows.
        final all = _standardizer.match('3/4"', brand: 'azin');
        final categories = all.matches
            .map((m) => m.reference.categoryId)
            .toSet();
        expect(categories, containsAll(['plug-tall', 'plug-short']));
      },
    );

    test(
      'no numeric-similarity false match across groups or into mm pipes',
      () {
        // A 3/4 inch query must not fall into a millimetre pipe category.
        final pipe = _standardizer.match(
          '3/4"',
          brand: 'azin',
          categoryId: 'pipe-3layer',
        );
        expect(pipe.matches, isEmpty);
        expect(pipe.message, contains('No catalog size match'));

        // 20 mm must not fuzzy-match 3/4" (19.05 mm, Δ0.95 > 0.5 mm tolerance).
        final socket = _standardizer.match(
          '20 mm',
          brand: 'newpipe',
          categoryId: 'threaded-female-socket',
        );
        expect(socket.matches, isEmpty);
        expect(socket.approximateMatches, isEmpty);

        // A single 3/4" cannot match combo rows like 3/4"*20 (shape differs).
        final elbowFemale = _standardizer.match(
          '3/4"',
          brand: 'azin',
          categoryId: 'elbow-female',
        );
        expect(elbowFemale.matches, isEmpty);
      },
    );

    test('mathematical unit conversion: 25.4 mm and 2.54 cm → 1 inch rows', () {
      final mm = _standardizer.match('25.4 mm');
      expect(mm.matches, isNotEmpty);
      expect(
        mm.matches.every((m) => m.type == SizeMatchType.unitConversion),
        isTrue,
      );
      expect(mm.matches.every((m) => m.score == 0.93), isTrue);
      expect(mm.matches.every((m) => m.reference.rawSize == '1"'), isTrue);
      expect(mm.message, isNull);

      final cm = _standardizer.match('2.54 cm');
      expect(
        cm.matches
            .map((m) => '${m.brandId}/${m.categoryId}/${m.variant.id}')
            .toSet(),
        mm.matches
            .map((m) => '${m.brandId}/${m.categoryId}/${m.variant.id}')
            .toSet(),
      );
    });

    test('63.5 mm → Iran 2/5 (2.5 inch); 2.5 inch → raw 2/5', () {
      final mm = _standardizer.match(
        '63.5 mm',
        brand: 'iran-ettehad',
        categoryId: 'cap',
      );
      expect(mm.matches, hasLength(1));
      expect(mm.matches.single.reference.rawSize, '2/5');
      expect(mm.matches.single.type, SizeMatchType.unitConversion);

      final inch = _standardizer.match(
        '2.5 inch',
        brand: 'iran-ettehad',
        categoryId: 'cap',
      );
      expect(inch.matches, hasLength(1));
      expect(inch.matches.single.reference.rawSize, '2/5');
      expect(inch.matches.single.type, SizeMatchType.exactNormalized);
    });

    test(
      '25 mm → 1 inch via rounded-nominal fallback, flagged for confirmation',
      () {
        final result = _standardizer.match(
          '25 mm',
          brand: 'newpipe',
          categoryId: 'threaded-female-socket',
        );
        expect(result.matches, hasLength(1));
        final match = result.matches.single;
        expect(match.reference.rawSize, '1"');
        expect(match.type, SizeMatchType.nearNominal);
        expect(match.score, 0.78);
        expect(match.needsConfirmation, isTrue);
        expect(match.reason, contains('Rounded-nominal'));
        expect(
          match.reason,
          contains('NOT an official or commercial equivalence'),
        );
        expect(result.message, contains('rounded-nominal'));

        final azin = _standardizer.match(
          '25 mm',
          brand: 'azin',
          categoryId: 'plug-tall',
        );
        expect(azin.matches, isNotEmpty);
        expect(azin.matches.every((m) => m.reference.rawSize == '1"'), isTrue);
        expect(
          azin.matches.every((m) => m.type == SizeMatchType.nearNominal),
          isTrue,
        );
      },
    );

    test(
      '25 mm whole Newpipe: exact 25 mm hits first, 1 inch only as approximate',
      () {
        final result = _standardizer.match('25 mm', brand: 'newpipe');
        expect(result.matches, isNotEmpty);
        expect(
          result.matches.every((m) => m.reference.rawSize == '25'),
          isTrue,
        );
        expect(
          result.matches.every((m) => m.type == SizeMatchType.exactNormalized),
          isTrue,
        );
        expect(
          result.matches.any((m) => m.type == SizeMatchType.nearNominal),
          isFalse,
        );
        expect(result.approximateMatches, isNotEmpty);
        expect(
          result.approximateMatches.every(
            (m) =>
                m.type == SizeMatchType.nearNominal &&
                m.reference.rawSize == '1"',
          ),
          isTrue,
        );
        expect(result.message, contains('approximateMatches'));
      },
    );

    test('asymmetry: 1 inch never maps to a 25 mm pipe category', () {
      final pipe = _standardizer.match(
        '1 inch',
        brand: 'newpipe',
        categoryId: 'pipe-pex-al-pex',
      );
      expect(pipe.matches, isEmpty);
      expect(pipe.approximateMatches, isEmpty);

      final all = _standardizer.match('1 inch', brand: 'newpipe');
      expect(all.matches, isNotEmpty);
      expect(all.matches.every((m) => m.reference.rawSize == '1"'), isTrue);
      expect(all.matches.any((m) => m.reference.rawSize == '25'), isFalse);
      expect(
        all.matches.any((m) => m.type == SizeMatchType.nearNominal),
        isFalse,
      );
    });

    test(
      'brand isolation: 20 mm never matches Iran 20 inch; 20 inch never mm',
      () {
        final mm = _standardizer.match('20 mm');
        expect(mm.matches, isNotEmpty);
        expect(mm.matches.every((m) => m.brandId != 'iran-ettehad'), isTrue);
        expect(mm.matches.every((m) => m.reference.rawSize == '20'), isTrue);
        expect(
          mm.matches.every((m) => m.type == SizeMatchType.exactNormalized),
          isTrue,
        );

        final inch = _standardizer.match('20 inch');
        expect(inch.matches, isNotEmpty);
        expect(inch.matches.every((m) => m.brandId == 'iran-ettehad'), isTrue);
        expect(inch.matches.every((m) => m.reference.rawSize == '20'), isTrue);
        expect(
          inch.matches.every((m) => m.reference.categoryId == 'elbow-180'),
          isTrue,
        );
      },
    );

    test(
      'global bare 20 returns both readings and both brands, flagged ambiguous',
      () {
        final result = _standardizer.match('20');
        expect(result.parsed.ambiguous, isTrue);
        expect(result.ambiguous, isTrue);
        expect(result.message, contains('Ambiguous input'));
        expect(
          result.matchedInterpretationKeys.toSet(),
          containsAll(['mm:20', 'mm:508']),
        );
        final brands = result.matches.map((m) => m.brandId).toSet();
        expect(brands, containsAll(['azin', 'newpipe', 'iran-ettehad']));
        expect(
          result.matches.every((m) => m.reference.rawSize == '20'),
          isTrue,
        );
        expect(
          result.matches.any(
            (m) =>
                m.brandId == 'iran-ettehad' &&
                m.reference.categoryId == 'elbow-180',
          ),
          isTrue,
        );
        expect(
          result.matches.any(
            (m) =>
                m.brandId == 'azin' && m.reference.categoryId == 'pipe-3layer',
          ),
          isTrue,
        );
      },
    );

    test(
      'combo 20×1/2 matches only raw 20*1/2" groups, in Azin and Newpipe',
      () {
        final azin = _standardizer.match(
          '20×1/2',
          brand: 'azin',
          categoryId: 'elbow-bushing-double',
        );
        expect(azin.matches, hasLength(1));
        expect(azin.matches.single.reference.rawSize, '20*1/2"');
        expect(azin.matches.single.type, SizeMatchType.exactNormalized);

        final newpipe = _standardizer.match(
          '20×1/2',
          brand: 'newpipe',
          categoryId: 'press-elbow-45',
        );
        expect(newpipe.matches, hasLength(1));
        expect(newpipe.matches.single.reference.rawSize, '20*1/2"');

        final all = _standardizer.match('20×1/2');
        expect(all.matches, isNotEmpty);
        expect(
          all.matches.every((m) => m.reference.rawSize == '20*1/2"'),
          isTrue,
        );
        // Reversed order is a different direction and must not be substituted.
        final wrongOrder = _standardizer.match(
          '20×1/2',
          brand: 'azin',
          categoryId: 'socket-female',
        );
        expect(wrongOrder.matches, isEmpty);
      },
    );

    test('25 به 20 matches raw 25*20 only, not the reversed 20*25 row', () {
      final azin = _standardizer.match(
        '25 به 20',
        brand: 'azin',
        categoryId: 'elbow-90-reducer',
      );
      expect(azin.matches, hasLength(1));
      expect(azin.matches.single.reference.rawSize, '25*20');
      expect(azin.matches.single.type, SizeMatchType.exactNormalized);

      final newpipe = _standardizer.match(
        '20 به 25',
        brand: 'newpipe',
        categoryId: 'press-reducing-coupling',
      );
      expect(newpipe.matches, hasLength(1));
      expect(newpipe.matches.single.reference.rawSize, '20*25');

      final wrongOrder = _standardizer.match(
        '25 به 20',
        brand: 'newpipe',
        categoryId: 'press-reducing-coupling',
      );
      expect(wrongOrder.matches, isEmpty);
      expect(wrongOrder.message, contains('No catalog size match'));
    });

    test('4*110 matches 4"*110 and 101.6mm*110mm; reversed order does not', () {
      final raw = _standardizer.match(
        '4*110',
        brand: 'azin',
        categoryId: 'bushing-single',
      );
      expect(raw.matches, hasLength(1));
      expect(raw.matches.single.type, SizeMatchType.exactRaw);
      expect(raw.matches.single.reference.rawSize, '4*110');

      final inch = _standardizer.match(
        '4"*110',
        brand: 'azin',
        categoryId: 'bushing-single',
      );
      expect(inch.matches, hasLength(1));
      expect(inch.matches.single.type, SizeMatchType.exactNormalized);

      final mm = _standardizer.match(
        '101.6 mm * 110 mm',
        brand: 'azin',
        categoryId: 'bushing-single',
      );
      expect(mm.matches, hasLength(1));
      expect(mm.matches.single.type, SizeMatchType.unitConversion);

      final reversed = _standardizer.match(
        '110*4"',
        brand: 'azin',
        categoryId: 'bushing-single',
      );
      expect(reversed.matches, isEmpty);
    });

    test(
      '2/5 matching uses Iran context and never forces a fraction in Azin',
      () {
        final iran = _standardizer.match(
          '2/5',
          brand: 'iran-ettehad',
          categoryId: 'cap',
        );
        expect(iran.parsed.ambiguous, isFalse);
        expect(iran.parsed.value, 2.5);
        expect(iran.matches, hasLength(1));
        expect(iran.matches.single.type, SizeMatchType.exactRaw);

        final numeric = _standardizer.match(
          '2.5',
          brand: 'iran-ettehad',
          categoryId: 'cap',
        );
        expect(numeric.matches, hasLength(1));
        expect(numeric.matches.single.reference.rawSize, '2/5');
        expect(numeric.matches.single.type, SizeMatchType.exactNormalized);

        final azin = _standardizer.match(
          '2/5',
          brand: 'azin',
          categoryId: 'bushing-single',
        );
        expect(azin.matches, isEmpty);
        expect(azin.parsed.candidates, hasLength(2));
      },
    );

    test(
      '500 mm exact and 50 cm converted both land on the radiator plate',
      () {
        final exact = _standardizer.match(
          '500 mm',
          brand: 'azin',
          categoryId: 'radiator-mount-plate',
        );
        expect(exact.matches, hasLength(1));
        expect(exact.matches.single.reference.rawSize, '500 mm');
        expect(exact.matches.single.type, SizeMatchType.exactRaw);
        expect(
          exact.parsed.measurementType,
          SizeMeasurementType.lengthOrDimension,
        );

        final converted = _standardizer.match(
          '50 cm',
          brand: 'azin',
          categoryId: 'radiator-mount-plate',
        );
        expect(converted.matches, hasLength(1));
        expect(converted.matches.single.type, SizeMatchType.unitConversion);
      },
    );

    test('no match → empty candidates + explanatory message (no guess)', () {
      final result = searchBySize(
        _catalogs['azin']!,
        '7 inch',
        categoryId: 'plug-tall',
      );
      expect(result.isEmpty, isTrue);
      expect(result.matches, isEmpty);
      expect(result.message, isNotNull);
      expect(result.message, contains('No catalog size match'));
      expect(result.message, contains('no cross-category or cross-brand'));
      expect(result.message, contains('CustomSize'));
      expect(result.parsed.normalizedKey, 'mm:177.8');
    });

    test('unknown brand, unknown category and empty query messages', () {
      final badBrand = _standardizer.match('1 inch', brand: 'no-such-brand');
      expect(badBrand.isEmpty, isTrue);
      expect(badBrand.message, contains('Unknown brand'));

      final noCategory = _standardizer.match(
        '1 inch',
        brand: 'azin',
        categoryId: 'no-such-category',
      );
      expect(noCategory.isEmpty, isTrue);
      expect(noCategory.message, contains('was not found'));

      final empty = _standardizer.match('   ', brand: 'azin');
      expect(empty.isEmpty, isTrue);
      expect(empty.message, contains('Enter a size'));
    });
  });

  // -----------------------------------------------------------------------
  // Matching: ranges, qualifiers and non-dimensional values
  // -----------------------------------------------------------------------
  group('matching — ranges, qualifiers and non-dimensional values', () {
    test('Iran tee range covers 5"*3" (no exact row) and is flagged', () {
      final result = _standardizer.match(
        '5"*3"',
        brand: 'iran-ettehad',
        categoryId: 'tee-inch',
      );
      expect(result.matches, hasLength(1));
      final match = result.matches.single;
      expect(match.reference.rawSize, '5"*1" تا 5"*4"');
      expect(match.type, SizeMatchType.rangeCover);
      expect(match.score, 0.62);
      expect(match.needsConfirmation, isTrue);
      expect(result.message, contains('range'));
    });

    test('range endpoints current rows stay exact; outside range no match', () {
      final exact = _standardizer.match(
        '10"*5"',
        brand: 'iran-ettehad',
        categoryId: 'tee-inch',
      );
      expect(exact.matches, hasLength(1));
      expect(exact.matches.single.reference.rawSize, '10*5');
      expect(exact.matches.single.type, SizeMatchType.exactNormalized);
      expect(
        exact.matches.any((m) => m.type == SizeMatchType.rangeCover),
        isFalse,
      );

      final outside = _standardizer.match(
        '10"*9"',
        brand: 'iran-ettehad',
        categoryId: 'tee-inch',
      );
      expect(outside.matches, isEmpty);
    });

    test('branch qualifiers: 1/2"*1" returns all 9 branch variants', () {
      final result = _standardizer.match(
        '1/2"*1"',
        brand: 'newpipe',
        categoryId: 'new-manifold-threaded-valve',
      );
      expect(result.matches, hasLength(9));
      expect(
        result.matches.every((m) => m.type == SizeMatchType.exactNormalized),
        isTrue,
      );
      final exact = _standardizer.match(
        '1/2"*1" (10b)',
        brand: 'newpipe',
        categoryId: 'new-manifold-threaded-valve',
      );
      expect(exact.matches, hasLength(1));
      expect(exact.matches.single.reference.rawSize, '1/2"*1" (10b)');
    });

    test('hex length qualifier selects one of six variants', () {
      final all = _standardizer.match(
        '1/2"',
        brand: 'newpipe',
        categoryId: 'threaded-socket-male-female-hex',
      );
      expect(all.matches, hasLength(6));
      final one = _standardizer.match(
        '1/2" (طول توپیچ 25mm)',
        brand: 'newpipe',
        categoryId: 'threaded-socket-male-female-hex',
      );
      expect(one.matches, hasLength(1));
      expect(one.matches.single.reference.rawSize, '1/2" (طول توپیچ 25mm)');
      final colliding = _standardizer.match(
        '1/2" (طول توپیچ 25mm)',
        brand: 'newpipe',
        categoryId: 'threaded-female-socket',
      );
      expect(colliding.matches, isEmpty);
    });

    test(
      'orientation words preserve meaning (male/female, elbow/straight)',
      () {
        final mismatch = _standardizer.match(
          '1/2" روپیچ * 1" توپیچ',
          brand: 'newpipe',
          categoryId: 'threaded-reducer-male-female',
        );
        expect(mismatch.matches, isEmpty);

        final exact = _standardizer.match(
          '1/2" توپیچ * 1" روپیچ',
          brand: 'newpipe',
          categoryId: 'threaded-reducer-male-female',
        );
        expect(exact.matches, hasLength(1));
        expect(exact.matches.single.reference.rawSize, '1/2" توپیچ * 1" روپیچ');

        // Without orientation the numeric combo is still offered.
        final numeric = _standardizer.match(
          '1/2"*1"',
          brand: 'newpipe',
          categoryId: 'threaded-reducer-male-female',
        );
        expect(numeric.matches, hasLength(1));
        expect(numeric.matches.single.type, SizeMatchType.exactNormalized);

        final elbow = _standardizer.match(
          '1/2" زانویی',
          brand: 'newpipe',
          categoryId: 'valve-hose',
        );
        expect(elbow.matches, hasLength(1));
        expect(elbow.matches.single.reference.rawSize, '1/2" زانویی');
        final straight = _standardizer.match(
          '1/2" مستقیم',
          brand: 'newpipe',
          categoryId: 'valve-hose',
        );
        expect(straight.matches, hasLength(1));
        expect(straight.matches.single.reference.rawSize, '1/2" مستقیم');
      },
    );

    test('branch count query matches Nb raw rows and (Nb) qualifiers', () {
      final manifold = _standardizer.match(
        '2b',
        brand: 'newpipe',
        categoryId: 'manifold-12-1',
      );
      expect(manifold.matches, hasLength(1));
      expect(manifold.matches.single.type, SizeMatchType.exactRaw);
      expect(manifold.matches.single.reference.rawSize, '2b');
      expect(manifold.message, contains('not a pipe diameter'));

      final valve = _standardizer.match(
        '2b',
        brand: 'newpipe',
        categoryId: 'new-manifold-threaded-valve',
      );
      expect(valve.matches, hasLength(1));
      expect(valve.matches.single.type, SizeMatchType.branchQualifier);
      expect(valve.matches.single.reference.rawSize, '1/2"*1" (2b)');

      final none = _standardizer.match(
        '13b',
        brand: 'newpipe',
        categoryId: 'manifold-12-1',
      );
      expect(none.isEmpty, isTrue);
      expect(none.message, contains('No manifold branch count'));
    });

    test('text/model catalog values match only their exact rows', () {
      final colour = _standardizer.match(
        'آبی',
        brand: 'newpipe',
        categoryId: 'abs-manifold-adjustment-handle',
      );
      expect(colour.matches, hasLength(1));
      expect(colour.matches.single.reference.rawSize, 'آبی');
      expect(colour.matches.single.type, SizeMatchType.exactRaw);

      final red = _standardizer.match(
        'قرمز',
        brand: 'newpipe',
        categoryId: 'abs-manifold-adjustment-handle',
      );
      expect(red.matches, hasLength(1));
      expect(red.matches.single.reference.rawSize, 'قرمز');

      final tf = _standardizer.match(
        'TF-6',
        brand: 'newpipe',
        categoryId: 'thermostatic-actuator',
      );
      expect(tf.matches, hasLength(1));
      expect(tf.matches.single.reference.rawSize, 'TF-6');

      final wrongModel = _standardizer.match(
        'TF-7',
        brand: 'newpipe',
        categoryId: 'thermostatic-actuator',
      );
      expect(wrongModel.matches, isEmpty);
    });

    test('M10 thread rows: exact only, no mapping to a 10 mm pipe', () {
      final exact = _standardizer.match(
        'M10*1"',
        brand: 'newpipe',
        categoryId: 'manifold-cap-airvent',
      );
      expect(exact.matches, hasLength(1));
      expect(exact.matches.single.reference.rawSize, 'M10*1"');
      expect(exact.matches.single.type, SizeMatchType.exactRaw);

      final missing = _standardizer.match(
        'M10',
        brand: 'newpipe',
        categoryId: 'manifold-cap-airvent',
      );
      expect(missing.matches, isEmpty);

      final tenMm = _standardizer.match(
        '10 mm',
        brand: 'newpipe',
        categoryId: 'manifold-cap-airvent',
      );
      expect(tenMm.matches, isEmpty);
    });
  });

  // -----------------------------------------------------------------------
  // Custom size handling
  // -----------------------------------------------------------------------
  group('CustomSize', () {
    test('preserves input and equivalents; never an official product', () {
      final query = parseSize('7 1/4 inch');
      final custom = CustomSize.fromQuery(
        query,
        note: 'سایز درخواستی مشتری؛ در لیست نیست',
        spec: 'رزوه ۷ ۱/۴ اینچ',
        sourceReference: 'photo://order-123/size.jpg',
      );
      expect(custom.validate(), isEmpty);
      expect(custom.isValid, isTrue);
      expect(custom.originalInput, '7 1/4 inch');
      expect(custom.invoiceSizeText, '7 1/4 inch');
      expect(custom.parsedKind, SizeKind.nominalInch);
      expect(custom.value, closeTo(7.25, 1e-9));
      expect(custom.unit, 'inch');
      expect(custom.mmEquivalent, closeTo(184.15, 1e-9));
      expect(custom.inchEquivalent, closeTo(7.25, 1e-9));
      expect(custom.note, isNotEmpty);
      expect(custom.spec, 'رزوه ۷ ۱/۴ اینچ');
      expect(custom.sourceReference, 'photo://order-123/size.jpg');
      expect(custom.isOfficialCatalogProduct, isFalse);
      expect(custom.catalogVariantId, isNull);
      expect(custom.status, CustomSizeStatus.pendingReview);
      expect(custom.requiresAdminReview, isTrue);
    });

    test('Persian mixed input is preserved verbatim in the custom record', () {
      final query = parseSize('۷ و ۱/۴ اینچ');
      final custom = CustomSize.fromQuery(query, note: 'سایز سفارشی');
      expect(custom.originalInput, '۷ و ۱/۴ اینچ');
      expect(custom.value, closeTo(7.25, 1e-9));
      expect(custom.mmEquivalent, closeTo(184.15, 1e-9));
      expect(custom.validate(), isEmpty);
    });

    test('ambiguous input requires an explicit candidate selection', () {
      final query = parseSize('20');
      final noSelection = CustomSize.fromQuery(query, note: 'سایز مبهم');
      expect(noSelection.ambiguous, isTrue);
      expect(noSelection.selectedCandidateIndex, isNull);
      expect(noSelection.mmEquivalent, isNull);
      expect(noSelection.validate(), isNotEmpty);
      expect(
        noSelection.validate().any((e) => e.contains('ambiguous')),
        isTrue,
      );

      final mmChoice = CustomSize.fromQuery(
        query,
        selectedCandidateIndex: 0,
        note: 'انتخاب ۲۰ میلی‌متر',
      );
      expect(mmChoice.validate(), isEmpty);
      expect(mmChoice.normalizedKey, 'mm:20');
      expect(mmChoice.unit, 'mm');
      expect(mmChoice.mmEquivalent, 20);
      expect(mmChoice.selectedCandidate!.key, 'mm:20');

      final inchChoice = CustomSize.fromQuery(
        query,
        selectedCandidateIndex: 1,
        note: 'انتخاب ۲۰ اینچ',
      );
      expect(inchChoice.validate(), isEmpty);
      expect(inchChoice.normalizedKey, 'mm:508');
      expect(inchChoice.unit, 'inch');
      expect(inchChoice.value, 20);
      expect(inchChoice.mmEquivalent, closeTo(508, 1e-9));

      final badIndex = CustomSize.fromQuery(
        query,
        selectedCandidateIndex: 9,
        note: 'x',
      );
      expect(badIndex.validate(), isNotEmpty);
    });

    test('validation: input, note, reviewer and numeric sanity', () {
      const empty = CustomSize(originalInput: '', note: 'x');
      expect(empty.validate().any((e) => e.contains('originalInput')), isTrue);

      const noNote = CustomSize(originalInput: '7 inch');
      expect(
        noNote.validate().any((e) => e.contains('note is required')),
        isTrue,
      );

      const approvedNoReviewer = CustomSize(
        originalInput: '7 inch',
        note: 'x',
        status: CustomSizeStatus.approved,
      );
      expect(
        approvedNoReviewer.validate().any((e) => e.contains('reviewedBy')),
        isTrue,
      );

      const approved = CustomSize(
        originalInput: '7 inch',
        note: 'x',
        status: CustomSizeStatus.approved,
        reviewedBy: 'admin@example',
      );
      expect(approved.validate(), isEmpty);
      expect(approved.isOfficialCatalogProduct, isFalse);
      expect(approved.catalogVariantId, isNull);
      expect(approved.requiresAdminReview, isFalse);

      final negative = CustomSize.fromQuery(
        parseSize('7 inch'),
        note: 'x',
      ).copyWith(mmEquivalent: -1);
      expect(
        negative.validate().any((e) => e.contains('mmEquivalent')),
        isTrue,
      );
    });

    test(
      'JSON round-trip preserves input, note, selected candidate and status',
      () {
        final query = parseSize('20');
        final custom = CustomSize.fromQuery(
          query,
          selectedCandidateIndex: 0,
          note: 'سایز سفارشی ۲۰ میلی‌متر',
          spec: 'رزوه/اتصال خاص',
          sourceReference: 'docs/custom/20mm.jpg',
        );
        final json = custom.toJson();
        expect(json['original_input'], '20');
        expect(json['is_official_catalog_product'], isFalse);
        expect(json['catalog_variant_id'], isNull);
        expect(json['kind'], 'custom_size');

        final restored = CustomSize.fromJson(
          Map<String, dynamic>.from(jsonDecode(jsonEncode(json)) as Map),
        );
        expect(restored.originalInput, '20');
        expect(restored.note, custom.note);
        expect(restored.spec, custom.spec);
        expect(restored.sourceReference, custom.sourceReference);
        expect(restored.selectedCandidateIndex, 0);
        expect(restored.normalizedKey, 'mm:20');
        expect(restored.isOfficialCatalogProduct, isFalse);
        expect(restored.catalogVariantId, isNull);
        expect(restored.validate(), isEmpty);
      },
    );

    test(
      'creating a custom size never mutates catalogs or turns into a match',
      () {
        final before = _standardizer.references.length;
        final query = parseSize('7 1/4 inch');
        final custom = CustomSize.fromQuery(query, note: 'خارج از کاتالوگ');
        expect(custom.validate(), isEmpty);
        expect(custom.isOfficialCatalogProduct, isFalse);

        final stillMissing = _standardizer.match(
          '7 1/4 inch',
          brand: 'azin',
          categoryId: 'plug-tall',
        );
        expect(stillMissing.matches, isEmpty);
        expect(_standardizer.references.length, before);
      },
    );
  });
}
