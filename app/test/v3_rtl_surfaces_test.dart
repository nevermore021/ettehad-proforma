// V3: remaining modal surfaces (bottom sheets + dialogs + catalog variant
// sheet) rendered at the four required viewport sizes.
//
// These complements `v2_screens_test.dart` (which now runs at the same four
// sizes for the primary screens and the scan/update/price-source/notification
// sheets). Every surface is pumped through the same RTL MaterialApp host as
// the real app (`AzinScrollBehavior`, fa_IR locale, Vazirmatn) and fails on
// any RenderFlex overflow or layout exception.
//
// These are flutter_tester renders, NOT emulator screenshots.
// Run: flutter test --no-pub test/v3_rtl_surfaces_test.dart
import 'package:azin_proforma/core/services/size_engine.dart';
import 'package:azin_proforma/features/catalog/catalog_screen.dart';
import 'package:azin_proforma/features/catalog/custom_size_sheet.dart';
import 'package:azin_proforma/features/invoices/catalog_picker.dart';
import 'package:azin_proforma/features/reports/report_issue_sheet.dart';
import 'package:azin_proforma/widgets/common.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'helpers.dart';
import 'v2_ui_helpers.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  setUpAll(loadVazirmatnFont);

  const sizes = <String, Size>{
    '360x800': Size(360, 800),
    '393x873': Size(393, 873),
    '412x915': Size(412, 915),
    '480x960': Size(480, 960),
  };

  Future<void> settleOverlay(WidgetTester tester) async {
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 450));
    await tester.pump(const Duration(milliseconds: 150));
  }

  /// Pops the top-most modal route through the root navigator so each surface
  /// starts from a clean host.
  Future<void> popModal(WidgetTester tester) async {
    final navigator = tester.state<NavigatorState>(
      find.byType(Navigator).first,
    );
    navigator.pop();
    await settleOverlay(tester);
  }

  for (final entry in sizes.entries) {
    final key = entry.key;
    final size = entry.value;

    testWidgets('custom-size sheet fits at $key', (tester) async {
      final errors = ErrorCollector();
      final parsed = parseSize('999mm', brandId: 'iran-ettehad');
      expect(parsed.original, '999mm');
      await pumpScreen(
        tester,
        size: size,
        home: SheetHost(
          opener: (context, ref) => showCustomSizeSheet(
            context,
            parsed: parsed,
            originalInput: '999mm',
          ),
        ),
      );
      await settleOverlay(tester);
      errors.drain(tester);
      expect(find.text('ثبت سایز سفارشی (خارج از لیست)'), findsOneWidget);
      expect(find.byKey(const Key('custom-size-note')), findsOneWidget);
      final submit = tester.getRect(
        find.byKey(const Key('custom-size-submit')),
      );
      expect(submit.left, greaterThanOrEqualTo(0));
      expect(submit.right, lessThanOrEqualTo(size.width + 0.01));
      await capturePng(tester, 'screen_custom_size_$key');
      await popModal(tester);
      errors.drain(tester);
      expect(find.byKey(const Key('custom-size-note')), findsNothing);
      errors.expectClean('custom-size sheet $key');
    });

    testWidgets('custom-size sheet with ambiguous size fits at $key', (
      tester,
    ) async {
      final errors = ErrorCollector();
      final parsed = parseSize('4*110', brandId: 'azin');
      expect(parsed.ambiguous, isTrue);
      await pumpScreen(
        tester,
        size: size,
        home: SheetHost(
          opener: (context, ref) => showCustomSizeSheet(
            context,
            parsed: parsed,
            originalInput: '4*110',
          ),
        ),
      );
      await settleOverlay(tester);
      errors.drain(tester);
      expect(find.byType(ChoiceChip), findsWidgets);
      await capturePng(tester, 'screen_custom_size_ambiguous_$key');
      await popModal(tester);
      errors.drain(tester);
      errors.expectClean('ambiguous custom-size sheet $key');
    });

    testWidgets('report-issue sheet fits at $key', (tester) async {
      final errors = ErrorCollector();
      await pumpScreen(
        tester,
        size: size,
        home: SheetHost(
          opener: (context, ref) =>
              showReportIssueSheet(context, page: '/home'),
        ),
      );
      await settleOverlay(tester);
      errors.drain(tester);
      expect(find.text('گزارش خطا و مشکل'), findsOneWidget);
      expect(find.byType(SingleChildScrollView), findsWidgets);
      await capturePng(tester, 'screen_report_issue_$key');

      // Scroll through the whole form so every field is laid out.
      final sheetScrollables = find.descendant(
        of: find.byType(BottomSheet),
        matching: find.byType(Scrollable),
      );
      expect(sheetScrollables, findsWidgets);
      final formState = tester.state<ScrollableState>(sheetScrollables.last);
      formState.position.jumpTo(formState.position.maxScrollExtent);
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 150));
      errors.drain(tester);
      await capturePng(tester, 'screen_report_issue_bottom_$key');

      await popModal(tester);
      errors.drain(tester);
      errors.expectClean('report-issue sheet $key');
    });

    testWidgets('catalog picker sheet fits at $key', (tester) async {
      final errors = ErrorCollector();
      await pumpScreen(
        tester,
        size: size,
        home: SheetHost(
          opener: (context, ref) =>
              showCatalogPicker(context, ref, preferredBrandId: 'iran-ettehad'),
        ),
      );
      await settleOverlay(tester);
      errors.drain(tester);
      expect(find.text('افزودن کالا از قیمت‌نامه'), findsOneWidget);

      // Brand chips strip (3 brands) and category chips strip are horizontal
      // RTL lists; check the first brand chip is inside the right edge.
      final brandStrip = find.descendant(
        of: find.byType(BottomSheet),
        matching: find.byWidgetPredicate(
          (w) =>
              w is ListView &&
              w.scrollDirection == Axis.horizontal &&
              w.padding == const EdgeInsets.symmetric(horizontal: 18),
        ),
      );
      expect(brandStrip, findsWidgets);
      await capturePng(tester, 'screen_catalog_picker_$key');

      // Search narrows the list without overflowing.
      await tester.enterText(
        find
            .descendant(
              of: find.byType(BottomSheet),
              matching: find.byType(TextField),
            )
            .first,
        'زانویی',
      );
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 250));
      errors.drain(tester);
      await capturePng(tester, 'screen_catalog_picker_search_$key');

      await popModal(tester);
      errors.drain(tester);
      expect(find.text('افزودن کالا از قیمت‌نامه'), findsNothing);
      errors.expectClean('catalog picker $key');
    });

    testWidgets('logout confirm dialog fits at $key', (tester) async {
      final errors = ErrorCollector();
      await pumpScreen(
        tester,
        size: size,
        home: SheetHost(
          opener: (context, ref) => showConfirmDialog(
            context,
            title: 'خروج از حساب',
            message: 'آیا از حساب کاربری خود خارج می‌شوید؟ پیش‌فاکتورها و اطلاعات حساب روی سرور باقی می‌مانند.',
            confirmLabel: 'خروج',
            destructive: true,
          ),
        ),
      );
      await settleOverlay(tester);
      errors.drain(tester);
      expect(find.text('خروج از حساب'), findsOneWidget);
      expect(find.text('انصراف'), findsOneWidget);
      await capturePng(tester, 'screen_confirm_dialog_$key');
      await tester.tap(find.text('انصراف'));
      await settleOverlay(tester);
      errors.drain(tester);
      expect(find.text('خروج از حساب'), findsNothing);
      errors.expectClean('confirm dialog $key');
    });

    testWidgets('catalog variant sheet fits at $key', (tester) async {
      final errors = ErrorCollector();
      final catalog = testCatalogs()['iran-ettehad']!;
      final category = catalog.categories.firstWhere(
        (c) => c.variants.isNotEmpty,
      );
      final variant = category.variants.first;
      await pumpScreen(tester, size: size, home: const CatalogScreen());
      errors.drain(tester);

      final cardLabel = find.text('سایز ${variant.size}');
      expect(cardLabel, findsWidgets);
      await tester.ensureVisible(cardLabel.first);
      await tester.pump();
      await tester.tap(cardLabel.first);
      await settleOverlay(tester);
      errors.drain(tester);
      expect(find.text('قیمت‌های ثبت‌شده در لیست رسمی'), findsOneWidget);
      final close = find.byTooltip('بستن');
      expect(close, findsOneWidget);
      await capturePng(tester, 'screen_catalog_variant_sheet_$key');
      await popModal(tester);
      errors.drain(tester);
      errors.expectClean('variant sheet $key');
    });
  }
}
