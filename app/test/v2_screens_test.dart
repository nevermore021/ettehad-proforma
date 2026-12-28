// Widget-level screen coverage for the V2 "more surfaces" pass.
//
// Renders the real widget tree with the real bundled catalogs, Persian
// Vazirmatn font and a fake AppController at the four sizes in
// `screenSizes` (360x800, 393x873, 412x915, 480x960), writes PNGs to
// docs/screenshots/screen_<name>_<size>.png and fails on any RenderFlex /
// overflow exception. The 320x568 @ textScale 1.25 stress group is separate
// and not part of the four-size matrix.
//
// These are flutter_tester renders, NOT emulator screenshots. See
// docs/UI_SCREEN_COVERAGE_V2.md for scope, gaps and the emulator blocker.
//
// Run: flutter test --no-pub test/v2_screens_test.dart
import 'dart:io';
import 'dart:ui' show Tristate;

import 'package:azin_proforma/core/services/invoice_pdf_service.dart';
import 'package:azin_proforma/core/services/model_manager.dart';
import 'package:azin_proforma/core/services/update_service.dart';
import 'package:azin_proforma/features/catalog/catalog_screen.dart';
import 'package:azin_proforma/features/catalog/compare_screen.dart';
import 'package:azin_proforma/features/invoices/invoice_editor_screen.dart';
import 'package:azin_proforma/features/invoices/invoice_preview_screen.dart';
import 'package:azin_proforma/features/leads/lead_screen.dart';
import 'package:azin_proforma/features/home/price_source_sheet.dart';
import 'package:azin_proforma/features/models/models_screen.dart';
import 'package:azin_proforma/features/more/about_screen.dart';
import 'package:azin_proforma/features/notifications/notifications_screen.dart';
import 'package:azin_proforma/features/scan/scan_sheet.dart';
import 'package:azin_proforma/features/update/update_sheet.dart';
import 'package:azin_proforma/widgets/common.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'helpers.dart';
import 'v2_ui_helpers.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  late FakePrintingPlatform printing;
  late Directory tempRoot;

  setUpAll(() async {
    await loadVazirmatnFont();
    printing = installFakePrinting();
    tempRoot = await Directory.systemTemp.createTemp('azin_ui_screens_');
  });

  tearDownAll(() async {
    if (tempRoot.existsSync()) {
      try {
        tempRoot.deleteSync(recursive: true);
      } catch (_) {
        // Best-effort cleanup of the throw-away test directory.
      }
    }
  });

  Future<ModelManager> modelManager(WidgetTester tester) async {
    final manager = await tester.runAsync(() async {
      SharedPreferences.setMockInitialValues({});
      final prefs = await SharedPreferences.getInstance();
      return buildTestModelManager(prefs, tempRoot);
    });
    return manager!;
  }

  for (final entry in screenSizes.entries) {
    final key = entry.key;
    final size = entry.value;

    // -----------------------------------------------------------------------
    // Catalog: default, search, category filter and sort interactions.
    // -----------------------------------------------------------------------
    testWidgets('CatalogScreen interactions $key', (tester) async {
      final errors = ErrorCollector();
      await pumpScreen(tester, size: size, home: const CatalogScreen());
      errors.drain(tester);
      await capturePng(tester, 'screen_catalog_$key');

      // --- Search -----------------------------------------------------------
      await tester.enterText(find.byKey(const Key('catalog-search')), 'زانویی');
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 250));
      errors.drain(tester);
      expect(
        find.textContaining('قلم یافت شد'),
        findsOneWidget,
        reason: 'search result count should be visible',
      );
      await capturePng(tester, 'screen_catalog_search_$key');

      // Clear search through the suffix clear button.
      await tester.tap(find.byTooltip('پاک کردن'));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 250));
      errors.drain(tester);
      final searchField = tester.widget<TextField>(
        find.byKey(const Key('catalog-search')),
      );
      expect(searchField.controller!.text, isEmpty);

      // --- Sort (cheapest first) -------------------------------------------
      await tester.tap(find.byTooltip('ترتیب نمایش'));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 350));
      errors.drain(tester);
      await tester.tap(find.text('ارزان‌ترین قیمت').last);
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 350));
      errors.drain(tester);
      expect(
        find.text('ارزان‌ترین'),
        findsOneWidget,
        reason: 'sort control should reflect price_asc',
      );
      await capturePng(tester, 'screen_catalog_sort_$key');

      // --- Category filter (the "کپ" category chip) -----------------------
      // Brand chips and category chips share AppChip, so target by label.
      final capChip = find.byWidgetPredicate(
        (widget) => widget is AppChip && widget.label.startsWith('کپ'),
      );
      expect(capChip, findsOneWidget);
      await tester.ensureVisible(capChip);
      await tester.pump();
      await tester.tap(capChip);
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 300));
      errors.drain(tester);
      final selectedLabels = tester
          .widgetList<AppChip>(find.byType(AppChip))
          .where((chip) => chip.selected)
          .map((chip) => chip.label)
          .toList();
      expect(
        selectedLabels.where((label) => label.startsWith('کپ')).isNotEmpty,
        isTrue,
        reason:
            'tapping a category chip must select it (selected=$selectedLabels)',
      );
      await capturePng(tester, 'screen_catalog_filter_$key');

      errors.expectClean('catalog $key');
    });

    // -----------------------------------------------------------------------
    // Compare: default single-brand view + a shared category (elbow-90).
    // -----------------------------------------------------------------------
    testWidgets('CompareScreen $key', (tester) async {
      final errors = ErrorCollector();
      await pumpScreen(tester, size: size, home: const CompareScreen());
      errors.drain(tester);
      expect(find.byType(DropdownButton<String>), findsOneWidget);
      await capturePng(tester, 'screen_compare_$key');

      // Open the category dropdown and pick elbow-90, which exists in both
      // Iran Ettehad and Azin (sizes do not overlap: F-29 evidence).
      await tester.tap(find.byType(DropdownButton<String>));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 400));
      errors.drain(tester);
      final shared = find.text('زانویی ۹۰ درجه (Elbow 90°)');
      expect(
        shared,
        findsWidgets,
        reason: 'elbow-90 should be offered in the compare category menu',
      );
      await tester.tap(shared.last);
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 450));
      errors.drain(tester);
      expect(find.textContaining('زانویی ۹۰ درجه'), findsWidgets);
      await capturePng(tester, 'screen_compare_shared_$key');

      errors.expectClean('compare $key');
    });

    // -----------------------------------------------------------------------
    // Models: real ModelManager seeded from assets/data/models_default.json.
    // -----------------------------------------------------------------------
    testWidgets('ModelsScreen $key', (tester) async {
      final errors = ErrorCollector();
      final manager = await modelManager(tester);
      await pumpScreen(
        tester,
        size: size,
        home: const ModelsScreen(),
        modelManager: manager,
      );
      errors.drain(tester);
      expect(find.text('مدل‌های OCR داخلی'), findsOneWidget);
      await capturePng(tester, 'screen_models_$key');

      await tester.scrollUntilVisible(
        find.text('هوش مصنوعی آنلاین (AI Gateway)'),
        350,
        scrollable: find.byType(Scrollable).first,
      );
      await settle(tester);
      errors.drain(tester);
      await capturePng(tester, 'screen_models_ai_$key');

      errors.expectClean('models $key');
    });

    // -----------------------------------------------------------------------
    // Lead form (prefilled from the signed-in user).
    // -----------------------------------------------------------------------
    testWidgets('LeadScreen $key', (tester) async {
      final errors = ErrorCollector();
      await pumpScreen(tester, size: size, home: const LeadScreen());
      errors.drain(tester);
      expect(find.byKey(const Key('lead-mobile')), findsOneWidget);
      await capturePng(tester, 'screen_lead_$key');
      errors.expectClean('lead $key');
    });

    // -----------------------------------------------------------------------
    // Notifications: list with unread + read items, then the detail sheet.
    // -----------------------------------------------------------------------
    testWidgets('NotificationsScreen + detail sheet $key', (tester) async {
      final errors = ErrorCollector();
      await pumpScreen(tester, size: size, home: const NotificationsScreen());
      errors.drain(tester);
      expect(find.byKey(const Key('notification-3')), findsOneWidget);
      await capturePng(tester, 'screen_notifications_$key');

      await tester.tap(find.byKey(const Key('notification-3')));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 450));
      await tester.pump(const Duration(milliseconds: 150));
      errors.drain(tester);
      await capturePng(tester, 'screen_notification_detail_$key');

      errors.expectClean('notifications $key');
    });

    // -----------------------------------------------------------------------
    // About: top + scrolled links/footer section.
    // -----------------------------------------------------------------------
    testWidgets('AboutScreen $key', (tester) async {
      final errors = ErrorCollector();
      await pumpScreen(tester, size: size, home: const AboutScreen());
      errors.drain(tester);
      await capturePng(tester, 'screen_about_$key');

      await tester.scrollUntilVisible(
        find.text('پیوندها و منابع'),
        400,
        scrollable: find.byType(Scrollable).first,
      );
      await settle(tester);
      errors.drain(tester);
      await capturePng(tester, 'screen_about_links_$key');

      errors.expectClean('about $key');
    });

    // -----------------------------------------------------------------------
    // Update sheet: available update card + changelog + CTA (no download).
    // -----------------------------------------------------------------------
    testWidgets('UpdateSheet $key', (tester) async {
      final errors = ErrorCollector();
      await pumpScreen(
        tester,
        size: size,
        home: SheetHost(
          opener: (context, ref) => showUpdateSheet(context, ref),
        ),
        updateController: buildUpdateController(),
      );
      errors.drain(tester);
      expect(find.text('به‌روزرسانی اپلیکیشن'), findsOneWidget);
      await capturePng(tester, 'screen_update_sheet_$key');
      errors.expectClean('update sheet $key');
    });

    // -----------------------------------------------------------------------
    // Scan sheet (showScanSheet): camera / gallery / PDF options.
    // -----------------------------------------------------------------------
    testWidgets('ScanSheet $key', (tester) async {
      final errors = ErrorCollector();
      final manager = await modelManager(tester);
      await pumpScreen(
        tester,
        size: size,
        home: SheetHost(opener: (context, ref) => showScanSheet(context, ref)),
        modelManager: manager,
      );
      errors.drain(tester);
      expect(find.byKey(const Key('scan-camera')), findsOneWidget);
      await capturePng(tester, 'screen_scan_sheet_$key');
      errors.expectClean('scan sheet $key');
    });

    // -----------------------------------------------------------------------
    // Home -> price source sheet (showPriceSourceSheet) for the real Iran
    // Ettehad catalog.
    // -----------------------------------------------------------------------
    testWidgets('PriceSourceSheet $key', (tester) async {
      final errors = ErrorCollector();
      final catalog = testCatalogs()['iran-ettehad']!;
      await pumpScreen(
        tester,
        size: size,
        home: SheetHost(
          opener: (context, ref) => showPriceSourceSheet(context, catalog),
        ),
      );
      errors.drain(tester);
      expect(find.text('منبع و اعتبار لیست قیمت'), findsOneWidget);
      await capturePng(tester, 'screen_price_source_$key');
      errors.expectClean('price source $key');
    });

    // -----------------------------------------------------------------------
    // InvoicePreviewScreen: real PDF is generated with InvoicePdfService, then
    // the PdfPreview area is drawn using FakePrintingPlatform (blank A4 page).
    // The native rasterizer itself is NOT verified here.
    // -----------------------------------------------------------------------
    testWidgets('InvoicePreviewScreen $key', (tester) async {
      final errors = ErrorCollector();
      final invoice = sampleInvoice(
        id: 2,
        number: 'AZ-20261224-0002',
        status: 'issued',
        customer: 'شرکت تأسیسات مکانیکی پارس',
        subtotal: 2920000,
        total: 3182800,
        pdfUrl: 'https://example.test/invoices/AZ-20261224-0002.pdf',
      );
      final svc = InvoicePdfService(tempDirProvider: () async => tempRoot);
      final file = await tester.runAsync(
        () => svc.save(
          invoice,
          brand: testBrands().first,
          catalog: testCatalogs()['iran-ettehad'],
        ),
      );
      expect(file, isNotNull);
      expect(file!.existsSync(), isTrue);

      final before = printing.rasterCalls;
      await pumpScreen(
        tester,
        size: size,
        home: InvoicePreviewScreen(invoice: invoice, localPdfPath: file.path),
        pdfService: svc,
      );
      // Let the fake raster stream + image decode complete.
      await tester.runAsync(() async {
        await Future<void>.delayed(const Duration(milliseconds: 500));
      });
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 200));
      errors.drain(tester);
      expect(
        printing.rasterCalls,
        greaterThan(before),
        reason: 'PdfPreview should request at least one raster from the fake platform',
      );
      await capturePng(tester, 'screen_preview_$key');
      errors.expectClean('preview $key');
    });

    // -----------------------------------------------------------------------
    // InvoiceEditorScreen with a saved draft and one catalog item.
    // -----------------------------------------------------------------------
    testWidgets('InvoiceEditorScreen $key', (tester) async {
      final errors = ErrorCollector();
      await pumpScreen(
        tester,
        size: size,
        home: InvoiceEditorScreen(initialDraft: sampleDraft()),
      );
      errors.drain(tester);
      await capturePng(tester, 'screen_editor_$key');

      await tester.scrollUntilVisible(
        find.text('اقلام پیش‌فاکتور'),
        300,
        scrollable: find.byType(Scrollable).first,
      );
      await settle(tester);
      errors.drain(tester);
      await capturePng(tester, 'screen_editor_items_$key');

      await tester.scrollUntilVisible(
        find.text('تخفیف، حمل و مالیات'),
        300,
        scrollable: find.byType(Scrollable).first,
      );
      await settle(tester);
      errors.drain(tester);
      await capturePng(tester, 'screen_editor_totals_$key');

      errors.expectClean('editor $key');
    });
  }

  // -------------------------------------------------------------------------
  // Compact stress pass: 320x568 at the app's maximum allowed text scale
  // (1.25). This mirrors the F-28 risk area (320 dp and/or 1.25 text scale)
  // and is NOT part of the four-size visual matrix. Renders are kept as
  // screen_<name>_320x568_ts125.png evidence.
  // -------------------------------------------------------------------------
  group('compact 320x568 @ textScale 1.25', () {
    const stressKey = '320x568_ts125';
    const stressSize = Size(320, 568);

    Future<void> pumpStress(
      WidgetTester tester,
      Widget home, {
      ModelManager? modelManager,
      UpdateController? updateController,
    }) => pumpScreen(
      tester,
      size: stressSize,
      home: home,
      textScale: 1.25,
      modelManager: modelManager,
      updateController: updateController,
    );

    testWidgets('CatalogScreen $stressKey', (tester) async {
      final errors = ErrorCollector();
      await pumpStress(tester, const CatalogScreen());
      errors.drain(tester);
      await capturePng(tester, 'screen_catalog_$stressKey');
      await tester.enterText(find.byKey(const Key('catalog-search')), 'زانویی');
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 250));
      errors.drain(tester);
      await capturePng(tester, 'screen_catalog_search_$stressKey');
      errors.expectClean('catalog $stressKey');
    });

    testWidgets('CompareScreen $stressKey', (tester) async {
      final errors = ErrorCollector();
      await pumpStress(tester, const CompareScreen());
      errors.drain(tester);
      await capturePng(tester, 'screen_compare_$stressKey');
      errors.expectClean('compare $stressKey');
    });

    testWidgets('ModelsScreen $stressKey', (tester) async {
      final errors = ErrorCollector();
      final manager = await modelManager(tester);
      await pumpStress(tester, const ModelsScreen(), modelManager: manager);
      errors.drain(tester);
      await capturePng(tester, 'screen_models_$stressKey');
      errors.expectClean('models $stressKey');
    });

    testWidgets('LeadScreen $stressKey', (tester) async {
      final errors = ErrorCollector();
      await pumpStress(tester, const LeadScreen());
      errors.drain(tester);
      await capturePng(tester, 'screen_lead_$stressKey');
      errors.expectClean('lead $stressKey');
    });

    testWidgets('NotificationsScreen $stressKey', (tester) async {
      final errors = ErrorCollector();
      await pumpStress(tester, const NotificationsScreen());
      errors.drain(tester);
      await capturePng(tester, 'screen_notifications_$stressKey');
      errors.expectClean('notifications $stressKey');
    });

    testWidgets('AboutScreen $stressKey', (tester) async {
      final errors = ErrorCollector();
      await pumpStress(tester, const AboutScreen());
      errors.drain(tester);
      await capturePng(tester, 'screen_about_$stressKey');
      errors.expectClean('about $stressKey');
    });

    testWidgets('UpdateSheet $stressKey', (tester) async {
      final errors = ErrorCollector();
      await pumpStress(
        tester,
        SheetHost(opener: (context, ref) => showUpdateSheet(context, ref)),
        updateController: buildUpdateController(),
      );
      errors.drain(tester);
      await capturePng(tester, 'screen_update_sheet_$stressKey');
      errors.expectClean('update sheet $stressKey');
    });

    testWidgets('ScanSheet $stressKey', (tester) async {
      final errors = ErrorCollector();
      final manager = await modelManager(tester);
      await pumpStress(
        tester,
        SheetHost(opener: (context, ref) => showScanSheet(context, ref)),
        modelManager: manager,
      );
      errors.drain(tester);
      await capturePng(tester, 'screen_scan_sheet_$stressKey');
      errors.expectClean('scan sheet $stressKey');
    });

    testWidgets('InvoiceEditorScreen $stressKey', (tester) async {
      final errors = ErrorCollector();
      await pumpStress(
        tester,
        InvoiceEditorScreen(initialDraft: sampleDraft()),
      );
      errors.drain(tester);
      await capturePng(tester, 'screen_editor_$stressKey');
      await tester.scrollUntilVisible(
        find.text('اقلام پیش‌فاکتور'),
        300,
        scrollable: find.byType(Scrollable).first,
      );
      await settle(tester);
      errors.drain(tester);
      await capturePng(tester, 'screen_editor_items_$stressKey');
      errors.expectClean('editor $stressKey');
    });
  });

  // -------------------------------------------------------------------------
  // Accessibility guards (static scan + runtime semantics / touch targets).
  // -------------------------------------------------------------------------
  group('accessibility guards', () {
    // Owned files that have visual evidence in this pass. Every font-size
    // literal here must be at least 10.5 px (the theme's labelSmall baseline).
    const coveredOwnedFiles = <String>[
      'lib/features/catalog/catalog_screen.dart',
      'lib/features/catalog/compare_screen.dart',
      'lib/features/models/models_screen.dart',
      'lib/features/leads/lead_screen.dart',
      'lib/features/notifications/notifications_screen.dart',
      'lib/features/more/about_screen.dart',
      'lib/features/more/more_screen.dart',
      'lib/features/update/update_sheet.dart',
      'lib/features/scan/scan_sheet.dart',
      'lib/features/home/price_source_sheet.dart',
      'lib/widgets/common.dart',
    ];

    // Owned files with NO screenshot in this pass (home + scan processing).
    // Tracked in docs/UI_SCREEN_COVERAGE_V2.md as remaining debt and left out
    // of the strict gate until they have their own visual tests.
    const uncoveredOwnedFiles = <String>[
      'lib/features/home/home_screen.dart',
      'lib/features/scan/scan_processing_screen.dart',
    ];

    test('no fontSize literal below 10.5 in visually covered owned files', () {
      final violations = <String>[];
      final pattern = RegExp(r'fontSize:\s*([0-9]+(?:\.[0-9]+)?)');
      for (final path in coveredOwnedFiles) {
        final lines = File(path).readAsLinesSync();
        for (var i = 0; i < lines.length; i++) {
          final match = pattern.firstMatch(lines[i]);
          if (match == null) continue;
          final value = double.parse(match.group(1)!);
          if (value < 10.5) {
            violations.add('$path:${i + 1} (fontSize: $value)');
          }
        }
      }
      expect(
        violations,
        isEmpty,
        reason:
            'Text below the 10.5 px baseline was found:\n${violations.join('\n')}',
      );
    });

    test(
      'goldSoft is never used as a foreground colour in owned lib files',
      () {
        final violations = <String>[];
        final pattern = RegExp(r'color:\s*AppColors\.goldSoft\b');
        for (final path in [...coveredOwnedFiles, ...uncoveredOwnedFiles]) {
          final lines = File(path).readAsLinesSync();
          for (var i = 0; i < lines.length; i++) {
            if (pattern.hasMatch(lines[i])) {
              violations.add('$path:${i + 1}');
            }
          }
        }
        expect(
          violations,
          isEmpty,
          reason: 'goldSoft (20% alpha) is a fill colour, never a foreground.',
        );
      },
    );

    testWidgets(
      'catalog chips carry button/selected semantics and 48 dp targets',
      (tester) async {
        final handle = tester.ensureSemantics();
        await pumpScreen(
          tester,
          size: const Size(360, 800),
          home: const CatalogScreen(),
        );
        final capChip = find.byWidgetPredicate(
          (w) => w is AppChip && w.label.startsWith('کپ'),
        );
        final allChip = find.byWidgetPredicate(
          (w) => w is AppChip && w.label.startsWith('همه'),
        );
        expect(tester.getSize(capChip).height, greaterThanOrEqualTo(48));
        expect(tester.getSize(allChip).height, greaterThanOrEqualTo(48));

        var node = tester.getSemantics(capChip);
        expect(node.flagsCollection.isButton, isTrue);
        expect(node.flagsCollection.isSelected, Tristate.isFalse);
        expect(node.label, contains('کپ'));

        await tester.tap(capChip);
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 250));
        node = tester.getSemantics(capChip);
        expect(node.flagsCollection.isSelected, Tristate.isTrue);

        // The tappable "source" info strip exposes button semantics + its text.
        final card = find
            .byWidgetPredicate((w) => w is GlassCard && w.onTap != null)
            .first;
        final cardNode = tester.getSemantics(card);
        expect(cardNode.flagsCollection.isButton, isTrue);
        expect(cardNode.label, isNotEmpty);

        // Sort trigger: 48 dp tall; PopupMenuButton supplies button semantics.
        final sort = find.byTooltip('ترتیب نمایش');
        expect(tester.getSize(sort).height, greaterThanOrEqualTo(48));
        node = tester.getSemantics(find.byType(PopupMenuButton<String>));
        expect(node.flagsCollection.isButton, isTrue);
        handle.dispose();
      },
    );

    testWidgets('lead channel rows expose radio-style selected semantics', (
      tester,
    ) async {
      final handle = tester.ensureSemantics();
      await pumpScreen(
        tester,
        size: const Size(360, 800),
        home: const LeadScreen(),
      );
      final smsRow = find.byKey(const Key('lead-channel-sms'));
      expect(smsRow, findsOneWidget);
      final node = tester.getSemantics(smsRow);
      expect(node.flagsCollection.isButton, isTrue);
      expect(node.flagsCollection.isSelected, Tristate.isTrue);
      expect(node.flagsCollection.isInMutuallyExclusiveGroup, isTrue);
      expect(node.label, isNotEmpty);
      handle.dispose();
    });
  });
}
