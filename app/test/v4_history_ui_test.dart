// V4 scan history + editor-hook widget tests.
//
// Covers: history list ordering/metadata/empty/error states, detail metadata,
// original/processed images, verification & gateway attempts, normalized
// items/totals, user-edit snapshots, raw output (selectable plain text),
// delete confirmation, rescan from stored inputs (old entry preserved),
// adjacent same-source compare, RTL at 360x800 / 393x873, the editor's
// user-edit snapshot hook, preservation of new item fields, and the explicit
// issue-confirmation gate for needsReview items / verifier mismatches.
//
// Fakes only: in-memory ScanHistoryStore + ScanService, fake printing platform,
// RecordingAppController. No network. Temp files live in a per-test directory.
//
// Run: flutter test --no-pub test/v4_history_ui_test.dart
import 'dart:io';
import 'dart:typed_data';

import 'package:azin_proforma/core/models/models.dart';
import 'package:azin_proforma/core/providers.dart';
import 'package:azin_proforma/core/services/invoice_parser.dart';
import 'package:azin_proforma/core/services/invoice_pdf_service.dart';
import 'package:azin_proforma/features/invoices/invoice_editor_screen.dart';
import 'package:azin_proforma/features/invoices/invoice_preview_screen.dart';
import 'package:azin_proforma/features/scan/scan_history_screen.dart';
import 'package:azin_proforma/features/scan/scan_processing_screen.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

import 'helpers.dart';
import 'v2_ui_helpers.dart';
import 'v4_scan_test_helpers.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  late Directory tempDir;

  setUpAll(() async {
    await loadVazirmatnFont();
    installFakePrinting();
  });

  setUp(() async {
    tempDir = await Directory.systemTemp.createTemp('azin_v4_history_ui_');
  });
  tearDown(() async {
    await cleanupDir(tempDir);
  });

  Future<RecordingAppController> pumpHistory(
    WidgetTester tester, {
    required FakeScanHistoryStore store,
    FakeScanService? fake,
    Size size = const Size(393, 873),
    double textScale = 1.0,
    List<Override> extraOverrides = const [],
  }) {
    return pumpV4(
      tester,
      home: const ScanHistoryScreen(),
      state: scanState(),
      size: size,
      textScale: textScale,
      overrides: [
        scanHistoryStoreProvider.overrideWithValue(store),
        if (fake != null) scanServiceProvider.overrideWithValue(fake),
        ...extraOverrides,
      ],
    );
  }

  Future<void> pumpDetailFromList(WidgetTester tester, String entryId) async {
    await tester.tap(find.byKey(Key('history-entry-$entryId')));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 450));
    await settle(tester);
  }

  Future<void> goBack(WidgetTester tester) async {
    await tester.tap(find.byTooltip('بازگشت'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 450));
    await settle(tester);
  }

  Map<String, dynamic> disagreedVerification() => <String, dynamic>{
    'status': 'disagreed',
    'model': kVerifierModel,
    'latency_ms': 950,
    'mismatches': [
      {'field': 'total', 'primary': '6600000', 'verifier': '6900000'},
    ],
  };

  // -------------------------------------------------------------------------
  // History list
  // -------------------------------------------------------------------------

  group('history list', () {
    testWidgets(
      'lists the current user entries newest first with status, source, time, model, items, confidence, warnings and errors',
      (tester) async {
        final image = await writeTestImage(tester, tempDir, name: 'list.png');
        final store = FakeScanHistoryStore();
        final oldest = await store.createFromOutcome(
          scanOutcome(
            originalPaths: [image.path],
            requestedModel: kPrimaryModel,
            usedModel: kPrimaryModel,
            fallbackUsed: false,
            result: scanResult(
              items: [
                scanItem(index: 0),
                scanItem(index: 1, withBbox: false, needsReview: false),
              ],
              extractedTotal: 6600000,
              confidence: 0.86,
              warnings: const [],
            ),
            warnings: const ['هشدار اول برای فهرست'],
          ),
        );
        final failed = await store.recordFailure(
          source: 'camera',
          error: 'سرویس هوش مصنوعی در دسترس نبود؛ دوباره تلاش کنید.',
          errorCode: 'remote_ai_failed',
          selectedModel: kPrimaryModel,
          inputPaths: [image.path],
          originalImagePaths: [image.path],
          durationMs: 2000,
        );
        final newest = await store.createFromOutcome(
          scanOutcome(
            originalPaths: [image.path],
            requestedModel: kPrimaryModel,
            usedModel: kVerifierModel,
            fallbackUsed: true,
            verification: disagreedVerification(),
            result: scanResult(
              items: [scanItem(index: 0, quantity: 3, unitPrice: 1500000)],
              verificationStatus: 'disagreed',
              verification: disagreedVerification(),
              extractedTotal: 4500000,
              confidence: 0.72,
              warnings: const [],
            ),
            warnings: const [],
          ),
        );

        await pumpHistory(tester, store: store);
        expect(find.text('تاریخچه اسکن'), findsOneWidget);
        expect(find.byKey(const Key('scan-history-list')), findsOneWidget);
        expect(find.textContaining('۳ مورد ثبت شده است'), findsOneWidget);

        double y(String id) =>
            tester.getTopLeft(find.byKey(Key('history-entry-$id'))).dy;
        expect(y(newest.id), lessThan(y(failed.id)));
        expect(y(failed.id), lessThan(y(oldest.id)));

        final newestCard = find.byKey(Key('history-entry-${newest.id}'));
        expect(
          find.descendant(of: newestCard, matching: find.text('اسکن گالری')),
          findsOneWidget,
        );
        expect(
          find.descendant(of: newestCard, matching: find.text('موفق')),
          findsOneWidget,
        );
        expect(
          find.descendant(
            of: newestCard,
            matching: find.textContaining(kVerifierModel),
          ),
          findsOneWidget,
        );
        expect(
          find.descendant(
            of: newestCard,
            matching: find.textContaining('جایگزین'),
          ),
          findsOneWidget,
        );
        expect(
          find.descendant(of: newestCard, matching: find.text('۱ قلم')),
          findsOneWidget,
        );
        expect(
          find.descendant(
            of: newestCard,
            matching: find.textContaining('اطمینان ۷۲٪'),
          ),
          findsOneWidget,
        );
        expect(
          find.descendant(
            of: newestCard,
            matching: find.text('نیازمند بازبینی'),
          ),
          findsOneWidget,
        );
        // The timestamp is rendered (Jalali digits, not a raw ISO string).
        expect(
          find.descendant(
            of: newestCard,
            matching: find.textContaining('۱۴۰۵/'),
          ),
          findsOneWidget,
        );

        final failedCard = find.byKey(Key('history-entry-${failed.id}'));
        expect(
          find.descendant(of: failedCard, matching: find.text('اسکن دوربین')),
          findsOneWidget,
        );
        expect(
          find.descendant(of: failedCard, matching: find.text('ناموفق')),
          findsOneWidget,
        );
        expect(
          find.descendant(
            of: failedCard,
            matching: find.textContaining('خطا: سرویس هوش مصنوعی'),
          ),
          findsOneWidget,
        );
        expect(
          find.descendant(
            of: failedCard,
            matching: find.textContaining('۰ قلم'),
          ),
          findsOneWidget,
        );

        final oldestCard = find.byKey(Key('history-entry-${oldest.id}'));
        expect(
          find.descendant(of: oldestCard, matching: find.text('اسکن گالری')),
          findsOneWidget,
        );
        expect(
          find.descendant(of: oldestCard, matching: find.text('۲ قلم')),
          findsOneWidget,
        );
        expect(
          find.descendant(of: oldestCard, matching: find.text('۱ هشدار')),
          findsOneWidget,
        );
        expect(
          find.descendant(
            of: oldestCard,
            matching: find.textContaining('هشدار اول برای فهرست'),
          ),
          findsOneWidget,
        );
        expect(
          find.descendant(
            of: oldestCard,
            matching: find.textContaining('اطمینان ۸۶٪'),
          ),
          findsOneWidget,
        );
      },
    );

    testWidgets('shows an honest empty state', (tester) async {
      await pumpHistory(tester, store: FakeScanHistoryStore());
      expect(find.byKey(const Key('scan-history-empty')), findsOneWidget);
      expect(find.text('هنوز تاریخی ثبت نشده است'), findsOneWidget);
      expect(find.byKey(const Key('scan-history-list')), findsNothing);
    });
  });

  // -------------------------------------------------------------------------
  // History detail
  // -------------------------------------------------------------------------

  group('history detail', () {
    testWidgets(
      'shows metadata, images, warnings, verification, gateway attempts, normalized items/totals, user edits and selectable raw output',
      (tester) async {
        final original = await writeTestImage(
          tester,
          tempDir,
          name: 'orig.png',
        );
        final processed = await writeTestImage(
          tester,
          tempDir,
          name: 'proc.png',
        );
        final store = FakeScanHistoryStore();
        final entry = await store.createFromOutcome(
          scanOutcome(
            originalPaths: [original.path],
            processedPaths: [processed.path],
            requestedModel: kPrimaryModel,
            usedModel: kVerifierModel,
            fallbackUsed: true,
            rawOutput: '{"items":[{"description":"زانویی ۹۰ درجه"}]}',
            rawText: 'متن خام OCR سند آزمایشی',
            warnings: const ['هشدار آزمایشی برای جزئیات'],
            result: scanResult(
              items: [
                scanItem(index: 0),
                scanItem(index: 1, withBbox: false, needsReview: false),
              ],
              extractedTotal: 6600000,
              confidence: 0.86,
              warnings: const [],
            ),
          ),
          inputPaths: [original.path],
        );
        await store.appendUserEdit(
          entry.id,
          draft: {
            'number': 'AZ-1405-0077',
            'status': 'draft',
            'items': [
              {
                'description': 'قلم ویرایش‌شده',
                'quantity': 1,
                'unit_price': 1000000,
                'total': 1000000,
              },
            ],
          },
          invoiceId: 77,
        );

        await pumpHistory(tester, store: store);
        await pumpDetailFromList(tester, entry.id);

        expect(find.byKey(const Key('scan-history-detail')), findsOneWidget);
        expect(find.text('جزئیات اسکن'), findsOneWidget);
        final hero = find.byKey(const Key('history-detail-hero'));
        expect(hero, findsOneWidget);
        expect(
          find.descendant(
            of: hero,
            matching: find.textContaining('مدل درخواستی: $kPrimaryModel'),
          ),
          findsOneWidget,
        );
        expect(
          find.descendant(
            of: hero,
            matching: find.textContaining('مدل استفاده‌شده: $kVerifierModel'),
          ),
          findsOneWidget,
        );
        expect(
          find.descendant(
            of: hero,
            matching: find.textContaining('استفاده از مدل جایگزین'),
          ),
          findsOneWidget,
        );
        expect(
          find.descendant(
            of: hero,
            matching: find.textContaining('اطمینان ۸۶٪'),
          ),
          findsOneWidget,
        );
        expect(
          find.descendant(of: hero, matching: find.text('۲ قلم')),
          findsOneWidget,
        );
        expect(
          find.descendant(of: hero, matching: find.text('موفق')),
          findsOneWidget,
        );
        expect(
          find.descendant(of: hero, matching: find.text('پیش‌فاکتور #۷۷')),
          findsOneWidget,
        );
        expect(
          find.descendant(of: hero, matching: find.text('اسکن گالری')),
          findsOneWidget,
        );

        final detailScroll = scrollableOfKey(const Key('history-detail-list'));

        // Warnings card comes before images in layout order.
        await scrollToKey(
          tester,
          const Key('scan-warnings'),
          scrollable: detailScroll,
        );
        expect(find.byKey(const Key('scan-warnings')), findsOneWidget);
        expect(
          find.descendant(
            of: find.byKey(const Key('scan-warning-0')),
            matching: find.text('هشدار آزمایشی برای جزئیات'),
          ),
          findsOneWidget,
        );

        // Images: original + processed toggle.
        await scrollToKey(
          tester,
          const Key('history-images'),
          scrollable: detailScroll,
        );
        expect(find.byKey(const Key('scan-original-image-0')), findsOneWidget);
        await tester.tap(find.byKey(const Key('scan-image-toggle-processed')));
        await tester.pump();
        expect(find.byKey(const Key('scan-processed-image-0')), findsOneWidget);

        // Verification card.
        await scrollToKey(
          tester,
          const Key('scan-verification-badge'),
          scrollable: detailScroll,
        );
        expect(
          find.descendant(
            of: find.byKey(const Key('scan-verification-badge')),
            matching: find.text('تأییدشده توسط مدل بازبین'),
          ),
          findsOneWidget,
        );

        // Gateway attempts expandable.
        await scrollToKey(
          tester,
          const Key('scan-attempts-toggle'),
          scrollable: detailScroll,
        );
        await tester.tap(find.byKey(const Key('scan-attempts-toggle')));
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 350));
        await scrollToKey(
          tester,
          const Key('scan-attempt-0'),
          scrollable: detailScroll,
        );
        expect(find.byKey(const Key('scan-attempt-0')), findsOneWidget);
        expect(find.text('خطای HTTP'), findsOneWidget);
        expect(find.text('موفق'), findsOneWidget);

        // Normalized items & totals (computed with the shared finance engine).
        await scrollToKey(
          tester,
          const Key('history-item-0'),
          scrollable: detailScroll,
        );
        expect(find.byKey(const Key('history-item-0')), findsOneWidget);
        expect(find.byKey(const Key('history-item-1')), findsOneWidget);
        expect(find.text('زانویی ۹۰ درجه درزدار سنگین'), findsOneWidget);
        await scrollToKey(
          tester,
          const Key('history-totals'),
          scrollable: detailScroll,
        );
        expect(find.text('جمع کل'), findsOneWidget);
        // tax is 0, so subtotal and total are both 4,700,000 Toman.
        expect(find.text('۴٬۷۰۰٬۰۰۰ تومان'), findsNWidgets(2));
        expect(
          find.textContaining('جمع استخراج‌شده از سند: ۶٬۶۰۰٬۰۰۰ تومان'),
          findsOneWidget,
        );
        expect(
          find.textContaining('با جمع محاسبه‌شده متفاوت است'),
          findsOneWidget,
        );

        // User-edit snapshot recorded by the editor hook.
        await scrollToKey(
          tester,
          const Key('history-user-edit-0'),
          scrollable: detailScroll,
        );
        final editCard = find.byKey(const Key('history-user-edit-0'));
        expect(editCard, findsOneWidget);
        expect(
          find.descendant(of: editCard, matching: find.text('ویرایش ۱')),
          findsOneWidget,
        );
        expect(
          find.descendant(
            of: editCard,
            matching: find.textContaining('پیش‌فاکتور #۷۷'),
          ),
          findsOneWidget,
        );
        expect(
          find.descendant(
            of: editCard,
            matching: find.textContaining('پیش‌نویس'),
          ),
          findsOneWidget,
        );
        expect(
          find.descendant(
            of: editCard,
            matching: find.textContaining('۱٬۰۰۰٬۰۰۰ تومان'),
          ),
          findsOneWidget,
        );

        // Raw model output is collapsible + selectable plain text.
        await scrollToKey(
          tester,
          const Key('history-raw-output-toggle'),
          scrollable: detailScroll,
        );
        await tester.tap(find.byKey(const Key('history-raw-output-toggle')));
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 350));
        await scrollToKey(
          tester,
          const Key('history-raw-output'),
          scrollable: detailScroll,
        );
        final raw = tester.widget<SelectableText>(
          find.byKey(const Key('history-raw-output')),
        );
        expect(raw.data, contains('زانویی ۹۰ درجه'));
        expect(raw.data, isNot(contains('<script')));

        // Raw OCR/PDF text too.
        await scrollToKey(
          tester,
          const Key('history-raw-text-toggle'),
          scrollable: detailScroll,
        );
        await tester.tap(find.byKey(const Key('history-raw-text-toggle')));
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 350));
        await scrollToKey(
          tester,
          const Key('history-raw-text'),
          scrollable: detailScroll,
        );
        final rawText = tester.widget<SelectableText>(
          find.byKey(const Key('history-raw-text')),
        );
        expect(rawText.data, contains('متن خام OCR سند آزمایشی'));
      },
    );

    testWidgets(
      'verifier disagreement mismatches are shown and the primary values stay unchanged',
      (tester) async {
        final image = await writeTestImage(
          tester,
          tempDir,
          name: 'mismatch.png',
        );
        final store = FakeScanHistoryStore();
        final entry = await store.createFromOutcome(
          scanOutcome(
            originalPaths: [image.path],
            verification: disagreedVerification(),
            result: scanResult(
              items: [scanItem(index: 0)],
              verificationStatus: 'disagreed',
              verification: disagreedVerification(),
              extractedTotal: 1460000,
              confidence: 0.7,
            ),
          ),
        );
        await pumpHistory(tester, store: store);
        await pumpDetailFromList(tester, entry.id);
        final detailScroll = scrollableOfKey(const Key('history-detail-list'));
        await scrollToKey(
          tester,
          const Key('scan-verification-badge'),
          scrollable: detailScroll,
        );
        expect(
          find.descendant(
            of: find.byKey(const Key('scan-verification-badge')),
            matching: find.text('اختلاف با مدل بازبین'),
          ),
          findsOneWidget,
        );
        await scrollToKey(
          tester,
          const Key('scan-mismatch-0'),
          scrollable: detailScroll,
        );
        expect(
          find.descendant(
            of: find.byKey(const Key('scan-mismatch-0')),
            matching: find.textContaining('جمع کل'),
          ),
          findsOneWidget,
        );
        expect(
          find.descendant(
            of: find.byKey(const Key('scan-mismatch-0')),
            matching: find.textContaining('6600000'),
          ),
          findsOneWidget,
        );
      },
    );

    testWidgets(
      'failed entries show the error, no fabricated result, and keep raw/attempts accessible',
      (tester) async {
        final image = await writeTestImage(tester, tempDir, name: 'failed.png');
        final store = FakeScanHistoryStore();
        final entry = await store.recordFailure(
          source: 'gallery',
          error: 'سرویس هوش مصنوعی در دسترس نبود؛ لطفاً دوباره تلاش کنید.',
          errorCode: 'remote_ai_failed',
          selectedModel: kPrimaryModel,
          inputPaths: [image.path],
          originalImagePaths: [image.path],
          durationMs: 1800,
          gateway: {
            'attempts': [
              {
                'model': kPrimaryModel,
                'status': 'timeout',
                'latency_ms': 30000,
                'error': 'timeout',
              },
            ],
          },
        );
        await pumpHistory(tester, store: store);
        await pumpDetailFromList(tester, entry.id);

        expect(find.byKey(const Key('history-error')), findsOneWidget);
        expect(
          find.descendant(
            of: find.byKey(const Key('history-error')),
            matching: find.textContaining('سرویس هوش مصنوعی در دسترس نبود'),
          ),
          findsOneWidget,
        );
        expect(find.textContaining('remote_ai_failed'), findsOneWidget);

        final detailScroll = scrollableOfKey(const Key('history-detail-list'));
        await scrollToKey(
          tester,
          const Key('history-result-unavailable'),
          scrollable: detailScroll,
        );
        expect(
          find.byKey(const Key('history-result-unavailable')),
          findsOneWidget,
        );
        expect(find.byKey(const Key('history-no-items')), findsNothing);
        await scrollToKey(
          tester,
          const Key('scan-attempts-toggle'),
          scrollable: detailScroll,
        );
        await tester.tap(find.byKey(const Key('scan-attempts-toggle')));
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 350));
        await scrollToKey(
          tester,
          const Key('scan-attempt-0'),
          scrollable: detailScroll,
        );
        expect(find.text('مهلت تمام شد'), findsOneWidget);
        await scrollToKey(
          tester,
          const Key('history-user-edits-empty'),
          scrollable: detailScroll,
        );
        expect(
          find.byKey(const Key('history-user-edits-empty')),
          findsOneWidget,
        );
      },
    );

    testWidgets('compares with the adjacent older same-source entry only', (
      tester,
    ) async {
      final pdf = File('${tempDir.path}${Platform.pathSeparator}old.pdf');
      pdf.writeAsBytesSync('%PDF-1.4 fake'.codeUnits);
      final image = await writeTestImage(tester, tempDir, name: 'compare.png');
      final store = FakeScanHistoryStore();
      // Oldest: PDF. Middle: gallery A. Newest: gallery B.
      final pdfEntry = await store.createFromOutcome(
        scanOutcome(
          source: 'pdf',
          sourcePdfPath: pdf.path,
          originalPaths: const [],
          processedPaths: const [],
          requestedModel: kPrimaryModel,
          usedModel: kPrimaryModel,
          fallbackUsed: false,
          result: scanResult(
            items: [scanItem(index: 0)],
            extractedTotal: 2000000,
            confidence: 0.8,
          ),
        ),
        inputPaths: [pdf.path],
      );
      final galleryA = await store.createFromOutcome(
        scanOutcome(
          originalPaths: [image.path],
          requestedModel: kPrimaryModel,
          usedModel: kPrimaryModel,
          fallbackUsed: false,
          result: scanResult(
            items: [scanItem(index: 0), scanItem(index: 1, withBbox: false)],
            extractedTotal: 6600000,
            confidence: 0.86,
          ),
        ),
      );
      final galleryB = await store.createFromOutcome(
        scanOutcome(
          originalPaths: [image.path],
          requestedModel: kPrimaryModel,
          usedModel: kVerifierModel,
          fallbackUsed: true,
          result: scanResult(
            items: [
              scanItem(index: 0, quantity: 3, unitPrice: 1500000),
              scanItem(index: 1, withBbox: false, needsReview: false),
            ],
            extractedTotal: 6900000,
            confidence: 0.91,
          ),
        ),
      );

      await pumpHistory(tester, store: store);
      await pumpDetailFromList(tester, galleryB.id);
      final detailScroll = scrollableOfKey(const Key('history-detail-list'));
      await scrollToKey(
        tester,
        const Key('history-compare-card'),
        scrollable: detailScroll,
      );
      expect(find.byKey(const Key('history-compare-card')), findsOneWidget);
      expect(
        find.textContaining('مقایسه با مورد قبلی (گالری)'),
        findsOneWidget,
      );
      expect(find.byKey(const Key('scan-compare-diff-0')), findsOneWidget);
      expect(find.textContaining('اقلام: ۲ ← ۲'), findsOneWidget);
      expect(
        find.textContaining('۶٬۶۰۰٬۰۰۰ تومان ← ۶٬۹۰۰٬۰۰۰ تومان'),
        findsOneWidget,
      );
      final diffTexts = tester
          .widgetList<Text>(
            find.descendant(
              of: find.byKey(const Key('history-compare-card')),
              matching: find.byType(Text),
            ),
          )
          .map((t) => t.data ?? '')
          .toList(growable: false);
      expect(
        diffTexts.any(
          (text) =>
              text.contains('قلم ۱') &&
              text.contains('تعداد') &&
              text.contains('قبلی') &&
              text.contains('این مورد'),
        ),
        isTrue,
      );

      // Back to the list, open the middle gallery entry: its adjacent older
      // entry is a PDF, so no compare card is shown.
      await goBack(tester);
      await pumpDetailFromList(tester, galleryA.id);
      expect(find.byKey(const Key('scan-history-detail')), findsOneWidget);
      expect(find.byKey(const Key('history-compare-card')), findsNothing);
      // The PDF entry is still in the store untouched.
      expect(store.entries, hasLength(3));
      expect(store.entries.first.id, pdfEntry.id);
    });

    testWidgets(
      'delete requires confirmation, cancel keeps the entry, confirm removes only that entry',
      (tester) async {
        final image = await writeTestImage(tester, tempDir, name: 'delete.png');
        final store = FakeScanHistoryStore();
        final keep = await store.createFromOutcome(
          scanOutcome(
            originalPaths: [image.path],
            requestedModel: kPrimaryModel,
            usedModel: kPrimaryModel,
            fallbackUsed: false,
          ),
        );
        final remove = await store.createFromOutcome(
          scanOutcome(
            originalPaths: [image.path],
            requestedModel: kPrimaryModel,
            usedModel: kPrimaryModel,
            fallbackUsed: false,
            result: scanResult(
              items: [scanItem(index: 0)],
              extractedTotal: 1460000,
            ),
          ),
        );

        await pumpHistory(tester, store: store);
        await pumpDetailFromList(tester, remove.id);
        expect(find.byKey(const Key('scan-history-detail')), findsOneWidget);

        await tester.tap(find.byKey(const Key('history-detail-delete')));
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 350));
        expect(find.byKey(const Key('history-delete-dialog')), findsOneWidget);
        await tester.tap(find.byKey(const Key('history-delete-cancel')));
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 350));
        expect(find.byKey(const Key('history-delete-dialog')), findsNothing);
        expect(store.entries, hasLength(2));
        expect(find.byKey(const Key('scan-history-detail')), findsOneWidget);

        await tester.tap(find.byKey(const Key('history-detail-delete')));
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 350));
        await tester.tap(find.byKey(const Key('history-delete-confirm')));
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 450));
        await settle(tester);

        expect(find.byKey(const Key('scan-history-detail')), findsNothing);
        expect(store.entries, hasLength(1));
        expect(store.entries.single.id, keep.id);
        expect(find.byKey(Key('history-entry-${keep.id}')), findsOneWidget);
        expect(find.byKey(Key('history-entry-${remove.id}')), findsNothing);
      },
    );

    testWidgets(
      'rescan reuses stored input paths, keeps the old entry, and adds a new one; missing inputs are reported honestly',
      (tester) async {
        final image = await writeTestImage(tester, tempDir, name: 'rescan.png');
        final store = FakeScanHistoryStore();
        final original = await store.createFromOutcome(
          scanOutcome(
            originalPaths: [image.path],
            requestedModel: kOptionalModel,
            usedModel: kOptionalModel,
            fallbackUsed: false,
            result: scanResult(
              items: [scanItem(index: 0)],
              extractedTotal: 1460000,
            ),
          ),
          inputPaths: [image.path],
        );
        final noInputs = await store.recordFailure(
          source: 'gallery',
          error: 'خواندن تصویر ممکن نشد.',
          errorCode: 'decode_failed',
          selectedModel: kPrimaryModel,
          inputPaths: const ['/nonexistent/azin-v4/missing.jpg'],
          originalImagePaths: const ['/nonexistent/azin-v4/missing.jpg'],
        );
        final fake = FakeScanService();

        await pumpHistory(tester, store: store, fake: fake);

        // Missing input files: rescan is unavailable and explained.
        await pumpDetailFromList(tester, noInputs.id);
        expect(
          find.byKey(const Key('history-rescan-unavailable')),
          findsOneWidget,
        );
        expect(find.byKey(const Key('history-rescan')), findsNothing);
        await goBack(tester);

        // Entry with a stored input copy: rescan pushes the processing screen
        // with the stored path + originally requested model.
        await pumpDetailFromList(tester, original.id);
        await scrollToKey(
          tester,
          const Key('history-rescan'),
          scrollable: scrollableOfKey(const Key('history-detail-list')),
        );
        expect(find.byKey(const Key('history-rescan')), findsOneWidget);
        await tester.tap(find.byKey(const Key('history-rescan')));
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 500));
        await tester.pump(const Duration(milliseconds: 300));
        await settle(tester);

        expect(find.byType(ScanProcessingScreen), findsOneWidget);
        expect(fake.calls, hasLength(1));
        expect(fake.calls.single.paths, [image.path]);
        expect(fake.calls.single.source, 'gallery');
        expect(fake.calls.single.model, kOptionalModel);
        expect(find.byKey(const Key('scan-review')), findsOneWidget);
        expect(store.entries, hasLength(3));
        // The original entry was not replaced or mutated.
        final reloadedOriginal = await store.get(original.id);
        expect(reloadedOriginal, isNotNull);
        expect(reloadedOriginal!.result!.items, hasLength(1));
        expect(reloadedOriginal.requestedModel, kOptionalModel);

        // Back to the detail (reloaded), still present; then to the list with
        // both the old and the new entry.
        await goBack(tester);
        expect(find.byKey(const Key('scan-history-detail')), findsOneWidget);
        expect(find.byType(ScanProcessingScreen), findsNothing);
        await goBack(tester);
        expect(find.byKey(const Key('scan-history-list')), findsOneWidget);
        await scrollToKey(
          tester,
          Key('history-entry-${original.id}'),
          scrollable: scrollableOfKey(const Key('scan-history-list')),
        );
        expect(find.byKey(Key('history-entry-${original.id}')), findsOneWidget);
      },
    );

    testWidgets(
      'history list and detail render without overflow at 360x800 and 393x873 in RTL',
      (tester) async {
        const sizes = <String, Size>{
          '360x800': Size(360, 800),
          '393x873': Size(393, 873),
        };
        for (final sizeEntry in sizes.entries) {
          final errors = ErrorCollector();
          final image = await writeTestImage(
            tester,
            tempDir,
            name: 'rtl_history_${sizeEntry.key}.png',
          );
          final store = FakeScanHistoryStore();
          final longWarning =
              'هشدار بسیار طولانی برای آزمون چیدمان راست‌به‌چپ در صفحه‌های کوچک؛ لطفاً همه اقلام و قیمت‌ها را پیش از صدور بررسی کنید.';
          final entry = await store.createFromOutcome(
            scanOutcome(
              originalPaths: [image.path],
              processedPaths: [image.path],
              requestedModel: kPrimaryModel,
              usedModel: kVerifierModel,
              fallbackUsed: true,
              verification: disagreedVerification(),
              warnings: [longWarning, longWarning],
              rawOutput: '{"items":[{"description":"زانویی ۹۰ درجه درزدار سنگین با شرح طولانی"}]}',
              rawText: 'متن خام طولانی آزمایشی برای صفحه‌های کوچک',
              result: scanResult(
                items: [
                  scanItem(
                    index: 0,
                    description: 'زانویی ۹۰ درجه درزدار سنگین با شرح بسیار طولانی برای صفحه‌های کوچک',
                    discount: 10000,
                    tax: 9000,
                  ),
                  scanItem(index: 1, withBbox: false, needsReview: false),
                ],
                verificationStatus: 'disagreed',
                verification: disagreedVerification(),
                confidence: 0.42,
              ),
            ),
            inputPaths: [image.path],
          );
          await store.appendUserEdit(
            entry.id,
            draft: {
              'status': 'draft',
              'items': [
                {
                  'description': 'قلم',
                  'quantity': 2,
                  'unit_price': 1460000,
                  'total': 2920000,
                },
              ],
            },
            invoiceId: 77,
          );
          await store.recordFailure(
            source: 'camera',
            error:
                'خطای طولانی آزمایشی برای بررسی چیدمان در کارت فهرست تاریخچه.',
            errorCode: 'remote_ai_failed',
            inputPaths: [image.path],
          );

          await pumpHistory(tester, store: store, size: sizeEntry.value);
          errors.drain(tester);
          expect(find.byKey(const Key('scan-history-list')), findsOneWidget);
          await pumpDetailFromList(tester, entry.id);
          errors.drain(tester);
          expect(find.byKey(const Key('scan-history-detail')), findsOneWidget);

          final scroll = scrollableOfKey(const Key('history-detail-list'));
          await scrollToKey(
            tester,
            const Key('scan-verification-badge'),
            scrollable: scroll,
          );
          errors.drain(tester);
          await scrollToKey(
            tester,
            const Key('history-item-0'),
            scrollable: scroll,
          );
          errors.drain(tester);
          await scrollToKey(
            tester,
            const Key('history-user-edit-0'),
            scrollable: scroll,
          );
          errors.drain(tester);
          await scrollToKey(
            tester,
            const Key('history-raw-output-toggle'),
            scrollable: scroll,
          );
          errors.drain(tester);

          await tester.tap(find.byKey(const Key('history-detail-delete')));
          await tester.pump();
          await tester.pump(const Duration(milliseconds: 350));
          errors.drain(tester);
          expect(
            find.byKey(const Key('history-delete-dialog')),
            findsOneWidget,
          );
          await tester.tap(find.byKey(const Key('history-delete-cancel')));
          await tester.pump();
          await tester.pump(const Duration(milliseconds: 350));

          errors.expectClean('history RTL ${sizeEntry.key}');
          await tester.pumpWidget(const SizedBox.shrink());
        }
      },
    );
  });

  // -------------------------------------------------------------------------
  // Editor hook + issuance gate
  // -------------------------------------------------------------------------

  group('invoice editor with scan history', () {
    ExtractionResult editableExtraction({
      bool needsReview = true,
      Map<String, dynamic>? verification,
      String verificationStatus = 'agreed',
    }) {
      return scanResult(
        items: [
          scanItem(
            index: 0,
            discount: 10000,
            tax: 9000,
            needsReview: needsReview,
          ),
          scanItem(index: 1, withBbox: false, needsReview: false),
        ],
        confidence: 0.86,
        needsReview: needsReview,
        extractedTotal: 6600000,
        warnings: const [],
        verification:
            verification ??
            {
              'status': verificationStatus,
              'model': kVerifierModel,
              'mismatches': const <Map<String, dynamic>>[],
            },
      );
    }

    InvoiceDraft draftFrom(ExtractionResult extraction) => extraction.toDraft(
      fallbackBrand: testBrands().first,
      priceListVersion: '1',
      source: 'gallery',
    );

    Future<FakeScanHistoryStore> seedHistory(
      ExtractionResult extraction,
    ) async {
      final store = FakeScanHistoryStore();
      await store.createFromOutcome(
        scanOutcome(
          originalPaths: const [],
          requestedModel: kPrimaryModel,
          usedModel: kVerifierModel,
          result: extraction,
        ),
      );
      return store;
    }

    testWidgets(
      'saving a draft appends a user-edit snapshot with all new item fields and leaves the stored model output untouched',
      (tester) async {
        final extraction = editableExtraction();
        final store = await seedHistory(extraction);
        final entryId = store.entries.single.id;
        final draft = draftFrom(extraction);

        final controller = await pumpV4(
          tester,
          home: InvoiceEditorScreen(
            initialDraft: draft,
            extraction: extraction,
            historyEntryId: entryId,
          ),
          state: scanState(),
          overrides: [scanHistoryStoreProvider.overrideWithValue(store)],
        );

        // Draft saving is never gated, even with needsReview items.
        await tester.tap(find.byKey(const Key('editor-save-draft')));
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 350));
        await settle(tester);

        expect(find.byKey(const Key('editor-issue-gate-dialog')), findsNothing);
        expect(controller.savedDrafts, hasLength(1));
        expect(
          controller.savedDrafts.single.id,
          isNull,
          reason: 'a scanned/new draft must be created with POST /invoices, never PUT /invoices/0',
        );
        expect(controller.savedDrafts.single.status, 'draft');
        expect(controller.savedDrafts.single.items.first.needsReview, isTrue);

        final updated = (await store.get(entryId))!;
        expect(updated.userEdits, hasLength(1));
        expect(updated.invoiceId, 77);
        final snapshot = updated.userEdits.single;
        expect(snapshot['invoice_id'], 77);
        final snapshotDraft = Map<String, dynamic>.from(
          snapshot['draft'] as Map,
        );
        expect(snapshotDraft['status'], 'draft');
        final snapshotItems = snapshotDraft['items'] as List;
        final first = Map<String, dynamic>.from(snapshotItems.first as Map);
        expect(first['description'], 'زانویی ۹۰ درجه درزدار سنگین');
        expect(first['raw_name'], 'زانو ۹۰ درجه');
        expect(first['product_code'], 'NZ-EL-906');
        expect(first['confidence'], 0.93);
        expect(first['page'], 1);
        expect(first['row'], 1);
        expect(first['bbox'], isNotNull);
        expect(first['discount'], 10000);
        expect(first['tax'], 9000);
        expect(first['needs_review'], isTrue);
        // Stored normalized model output is preserved as-is.
        expect(updated.result, isNotNull);
        expect(
          updated.result!.items.first.description,
          'زانویی ۹۰ درجه درزدار سنگین',
        );
        expect(updated.result!.items.first.needsReview, isTrue);
        expect(updated.itemCount, 2);
      },
    );

    testWidgets(
      'editing a row preserves scan fields, adds product code editing, shows the raw model name, and keeps needsReview unless description/price is corrected',
      (tester) async {
        final extraction = editableExtraction();
        final store = await seedHistory(extraction);
        final entryId = store.entries.single.id;
        final controller = await pumpV4(
          tester,
          home: InvoiceEditorScreen(
            initialDraft: draftFrom(extraction),
            extraction: extraction,
            historyEntryId: entryId,
          ),
          state: scanState(),
          overrides: [scanHistoryStoreProvider.overrideWithValue(store)],
        );

        Future<void> openItemEditor() async {
          final scroller = find.byType(Scrollable).first;
          final menu = find.byTooltip('اقدامات قلم').first;
          await tester.scrollUntilVisible(menu, 300, scrollable: scroller);
          // scrollUntilVisible stops once the widget is built (it may still be
          // partly under the bottom save bar); ensure it is fully on-screen
          // before tapping the popup trigger.
          await tester.ensureVisible(menu);
          await tester.pump(const Duration(milliseconds: 150));
          await tester.tap(menu);
          await tester.pump();
          await tester.pump(const Duration(milliseconds: 350));
          await tester.tap(find.text('ویرایش قلم'));
          await tester.pump();
          await settleSheetFor(tester);
          expect(find.byKey(const Key('item-description')), findsOneWidget);
        }

        // ---- First edit: only unrelated fields (code + size) ----
        await openItemEditor();
        expect(find.byKey(const Key('item-raw-name')), findsOneWidget);
        expect(
          find.descendant(
            of: find.byKey(const Key('item-raw-name')),
            matching: find.textContaining('زانو ۹۰ درجه'),
          ),
          findsOneWidget,
        );
        expect(
          tester
              .widget<TextField>(find.byKey(const Key('item-code')))
              .controller!
              .text,
          'NZ-EL-906',
        );
        await tester.enterText(find.byKey(const Key('item-code')), 'NZ-EL-999');
        await tester.enterText(
          find.byKey(const Key('item-size')),
          '۶ اینچ ویژه',
        );
        await tester.ensureVisible(find.byKey(const Key('item-save')));
        await tester.pump();
        await tester.tap(find.byKey(const Key('item-save')));
        await tester.pump();
        await settleSheetFor(tester);
        expect(find.byKey(const Key('item-description')), findsNothing);

        await tester.tap(find.byKey(const Key('editor-save-draft')));
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 350));
        await settle(tester);
        expect(controller.savedDrafts, hasLength(1));
        var item = controller.savedDrafts.last.items.first;
        expect(item.productCode, 'NZ-EL-999');
        expect(item.size, '۶ اینچ ویژه');
        // Unrelated edits do NOT clear the review flag.
        expect(item.needsReview, isTrue);
        // All scan fields survive the editor's item edit.
        expect(item.rawName, 'زانو ۹۰ درجه');
        expect(item.confidence, 0.93);
        expect(item.page, 1);
        expect(item.row, 1);
        expect(item.bbox, isNotNull);
        expect(item.bbox!.isValid, isTrue);
        expect(item.discount, 10000);
        expect(item.tax, 9000);

        // ---- Second edit: explicit description correction clears needsReview ----
        await openItemEditor();
        await tester.enterText(
          find.byKey(const Key('item-description')),
          'زانویی ۹۰ درجه اصلاح‌شده',
        );
        await tester.ensureVisible(find.byKey(const Key('item-save')));
        await tester.pump();
        await tester.tap(find.byKey(const Key('item-save')));
        await tester.pump();
        await settleSheetFor(tester);

        await tester.tap(find.byKey(const Key('editor-save-draft')));
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 350));
        await settle(tester);
        expect(controller.savedDrafts, hasLength(2));
        item = controller.savedDrafts.last.items.first;
        expect(item.description, 'زانویی ۹۰ درجه اصلاح‌شده');
        expect(item.needsReview, isFalse);
        expect(item.productCode, 'NZ-EL-999');
        expect(item.rawName, 'زانو ۹۰ درجه');
        expect(item.bbox, isNotNull);
        expect(item.discount, 10000);

        // Two snapshots were appended to the history entry.
        final updated = (await store.get(entryId))!;
        expect(updated.userEdits, hasLength(2));
        expect(updated.userEdits.first['draft']['items'], isNotEmpty);
      },
    );

    testWidgets(
      'issuing with needsReview items and verifier mismatch requires explicit confirmation; cancel does not save, confirm saves and records the snapshot',
      (tester) async {
        final verification = disagreedVerification();
        final extraction = editableExtraction(
          needsReview: true,
          verification: verification,
          verificationStatus: 'disagreed',
        );
        final store = await seedHistory(extraction);
        final entryId = store.entries.single.id;
        final controller = await pumpV4(
          tester,
          home: InvoiceEditorScreen(
            initialDraft: draftFrom(extraction),
            extraction: extraction,
            historyEntryId: entryId,
          ),
          state: scanState(),
          overrides: [
            scanHistoryStoreProvider.overrideWithValue(store),
            // The PDF step is covered by the PDF scenario suite; here a
            // failing PDF service lets the test deterministically exercise the
            // save + snapshot + navigation flow without raster timers.
            invoicePdfServiceProvider.overrideWithValue(_FailingPdfService()),
          ],
        );

        // First attempt: dialog explains the unverified items and mismatch
        // fields; nothing is saved before an explicit choice.
        await tester.tap(find.byKey(const Key('editor-issue-pdf')));
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 350));
        expect(
          find.byKey(const Key('editor-issue-gate-dialog')),
          findsOneWidget,
        );
        expect(
          find.textContaining('۱ قلم هنوز علامت «نیازمند بازبینی» دارند'),
          findsOneWidget,
        );
        expect(
          find.textContaining('نتیجه با مدل بازبین اختلاف دارد'),
          findsOneWidget,
        );
        expect(find.textContaining('فیلدهای اختلافی: جمع کل'), findsOneWidget);
        expect(
          find.descendant(
            of: find.byKey(const Key('editor-issue-gate-dialog')),
            matching: find.textContaining('زانویی ۹۰ درجه درزدار سنگین'),
          ),
          findsWidgets,
        );
        expect(controller.savedDrafts, isEmpty);
        expect(store.entries.single.userEdits, isEmpty);

        // Cancel: go back and fix; nothing saved, editor still open.
        await tester.tap(find.byKey(const Key('editor-issue-gate-cancel')));
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 350));
        expect(find.byKey(const Key('editor-issue-gate-dialog')), findsNothing);
        expect(find.byType(InvoiceEditorScreen), findsOneWidget);
        expect(controller.savedDrafts, isEmpty);
        expect(store.entries.single.userEdits, isEmpty);

        // Second attempt: explicit confirm proceeds with issuance.
        await tester.tap(find.byKey(const Key('editor-issue-pdf')));
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 350));
        await tester.tap(find.byKey(const Key('editor-issue-gate-confirm')));
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 450));
        await settle(tester);

        expect(controller.savedDrafts, hasLength(1));
        expect(
          controller.savedDrafts.single.id,
          isNull,
          reason: 'issuing a new scan document must create it with POST /invoices, never PUT /invoices/0',
        );
        expect(controller.savedDrafts.single.status, 'issued');
        expect(controller.savedDrafts.single.items.first.needsReview, isTrue);
        final updated = (await store.get(entryId))!;
        expect(updated.userEdits, hasLength(1));
        expect(updated.invoiceId, 77);
        expect(updated.userEdits.single['draft']['status'], 'issued');
        expect(find.byType(InvoicePreviewScreen), findsOneWidget);
      },
    );

    testWidgets(
      'a verifier mismatch alone (no flagged items) also gates issuance',
      (tester) async {
        final verification = disagreedVerification();
        final extraction = editableExtraction(
          needsReview: false,
          verification: verification,
          verificationStatus: 'disagreed',
        );
        final store = await seedHistory(extraction);
        final entryId = store.entries.single.id;
        final controller = await pumpV4(
          tester,
          home: InvoiceEditorScreen(
            initialDraft: draftFrom(extraction),
            extraction: extraction,
            historyEntryId: entryId,
          ),
          state: scanState(),
          overrides: [scanHistoryStoreProvider.overrideWithValue(store)],
        );
        expect(extraction.items.any((item) => item.needsReview), isFalse);

        await tester.tap(find.byKey(const Key('editor-issue-pdf')));
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 350));
        expect(
          find.byKey(const Key('editor-issue-gate-dialog')),
          findsOneWidget,
        );
        expect(
          find.textContaining('نتیجه با مدل بازبین اختلاف دارد'),
          findsOneWidget,
        );
        expect(find.textContaining('فیلدهای اختلافی: جمع کل'), findsOneWidget);
        await tester.tap(find.byKey(const Key('editor-issue-gate-cancel')));
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 350));
        expect(controller.savedDrafts, isEmpty);
      },
    );
  });
}

/// Settles a modal sheet/dialog opened from the editor or a detail screen.
Future<void> settleSheetFor(WidgetTester tester) async {
  await tester.pump();
  await tester.pump(const Duration(milliseconds: 420));
  await tester.pump(const Duration(milliseconds: 160));
}

/// PDF generation is out of scope for the editor widget tests.
class _FailingPdfService extends InvoicePdfService {
  @override
  Future<File> save(
    Invoice invoice, {
    Brand? brand,
    Catalog? catalog,
    Uint8List? logoBytes,
  }) async {
    throw Exception('PDF generation is not part of this widget test');
  }
}
