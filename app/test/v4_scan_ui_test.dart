// V4 scan UI widget tests: model picker (server allowlist), vision-first copy,
// processing progress/cancel/error/retry, review images/warnings/verification,
// real-bbox-only overlay, inline row editing, rescan / try-another-model with
// compare, history hand-off, small RTL viewports.
//
// Fakes only: ScanService and ScanHistoryStore are in-memory overrides; the
// image picker platform is faked; no network is used. Image files live in a
// per-test temporary directory.
//
// Run: flutter test --no-pub test/v4_scan_ui_test.dart
import 'dart:async';
import 'dart:io';

import 'package:azin_proforma/core/models/models.dart';
import 'package:azin_proforma/core/providers.dart';
import 'package:azin_proforma/core/services/ocr_service.dart';
import 'package:azin_proforma/core/services/scan_service.dart';
import 'package:azin_proforma/features/invoices/invoice_editor_screen.dart';
import 'package:azin_proforma/features/scan/scan_history_screen.dart';
import 'package:azin_proforma/features/scan/scan_processing_screen.dart';
import 'package:azin_proforma/features/scan/scan_sheet.dart';
import 'package:azin_proforma/features/scan/scan_ui_utils.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
// The picker plugin's platform interface is only used to fake the gallery in
// widget tests; it is a transitive dependency of image_picker.
// ignore: depend_on_referenced_packages
import 'package:image_picker_platform_interface/image_picker_platform_interface.dart';

import 'v2_ui_helpers.dart';
import 'v4_scan_test_helpers.dart';

class _FakeImagePickerPlatform extends ImagePickerPlatform {
  _FakeImagePickerPlatform(this.paths);
  final List<String> paths;

  @override
  Future<List<XFile>> getMultiImageWithOptions({
    MultiImagePickerOptions options = const MultiImagePickerOptions(),
  }) async => paths.map(XFile.new).toList(growable: false);

  @override
  Future<XFile?> getImageFromSource({
    required ImageSource source,
    ImagePickerOptions options = const ImagePickerOptions(),
  }) async => paths.isEmpty ? null : XFile(paths.first);
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  late Directory tempDir;

  setUpAll(loadVazirmatnFont);
  setUp(() async {
    tempDir = await Directory.systemTemp.createTemp('azin_v4_scan_ui_');
  });
  tearDown(() async {
    await cleanupDir(tempDir);
  });

  Future<RecordingAppController> pumpProcessing(
    WidgetTester tester, {
    required FakeScanService fake,
    required FakeScanHistoryStore store,
    required List<String> paths,
    String source = 'gallery',
    String? model = kPrimaryModel,
    RemoteAiInfo? remoteAi,
    Size size = const Size(393, 873),
    double textScale = 1.0,
  }) {
    return pumpV4(
      tester,
      home: ScanProcessingScreen(paths: paths, source: source, model: model),
      state: scanState(remoteAi: remoteAi),
      size: size,
      textScale: textScale,
      overrides: [
        scanServiceProvider.overrideWithValue(fake),
        scanHistoryStoreProvider.overrideWithValue(store),
      ],
    );
  }

  Future<FakeScanService> pumpSheet(
    WidgetTester tester, {
    required FakeScanHistoryStore store,
    RemoteAiInfo? remoteAi,
    Size size = const Size(393, 873),
    double textScale = 1.0,
  }) async {
    final manager = await buildTempModelManager(tester, tempDir);
    final fake = FakeScanService();
    await pumpScreen(
      tester,
      size: size,
      state: scanState(remoteAi: remoteAi),
      home: SheetHost(opener: (context, ref) => showScanSheet(context, ref)),
      modelManager: manager,
      textScale: textScale,
      overrides: [
        scanServiceProvider.overrideWithValue(fake),
        scanHistoryStoreProvider.overrideWithValue(store),
      ],
    );
    return fake;
  }

  Future<void> settleSheet(WidgetTester tester) async {
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 420));
    await tester.pump(const Duration(milliseconds: 160));
  }

  // -------------------------------------------------------------------------
  // Scan sheet
  // -------------------------------------------------------------------------

  group('scan sheet', () {
    testWidgets(
      'offers only server-allowlisted models with role badges and defaults to the configured primary',
      (tester) async {
        final errors = ErrorCollector();
        await pumpSheet(tester, store: FakeScanHistoryStore());
        errors.drain(tester);

        expect(find.byKey(const Key('scan-model-picker')), findsOneWidget);
        for (final model in kScanModels) {
          expect(
            find.byKey(Key('scan-model-${model.id}')),
            findsOneWidget,
            reason: '${model.id} should be offered',
          );
        }
        // Role badges (primary / fallback / verifier / optional).
        expect(find.text('اصلی'), findsOneWidget);
        expect(find.text('جایگزین'), findsOneWidget);
        expect(find.text('بازبین'), findsOneWidget);
        expect(find.text('اختیاری'), findsOneWidget);

        // Configured primary is selected by default.
        expect(
          find.descendant(
            of: find.byKey(const Key('scan-model-$kPrimaryModel')),
            matching: find.byIcon(Icons.radio_button_checked_rounded),
          ),
          findsOneWidget,
        );
        expect(
          find.descendant(
            of: find.byKey(const Key('scan-model-$kOptionalModel')),
            matching: find.byIcon(Icons.radio_button_unchecked_rounded),
          ),
          findsOneWidget,
        );

        // Tapping another allowlisted model moves the selection.
        await tester.tap(find.byKey(const Key('scan-model-$kOptionalModel')));
        await tester.pump();
        expect(
          find.descendant(
            of: find.byKey(const Key('scan-model-$kOptionalModel')),
            matching: find.byIcon(Icons.radio_button_checked_rounded),
          ),
          findsOneWidget,
        );
        expect(
          find.descendant(
            of: find.byKey(const Key('scan-model-$kPrimaryModel')),
            matching: find.byIcon(Icons.radio_button_unchecked_rounded),
          ),
          findsOneWidget,
        );
        errors.expectClean('scan sheet model picker');
      },
    );

    testWidgets('does not offer models the server did not advertise', (
      tester,
    ) async {
      // Verifier model is intentionally absent from the allowlist here.
      await pumpSheet(
        tester,
        store: FakeScanHistoryStore(),
        remoteAi: scanRemoteAi(
          models: const [
            RemoteAiModelInfo(id: kPrimaryModel, role: 'primary'),
            RemoteAiModelInfo(id: kOptionalModel, role: 'optional'),
          ],
        ),
      );
      expect(
        find.byKey(const Key('scan-model-$kPrimaryModel')),
        findsOneWidget,
      );
      expect(
        find.byKey(const Key('scan-model-$kOptionalModel')),
        findsOneWidget,
      );
      expect(find.byKey(const Key('scan-model-$kVerifierModel')), findsNothing);
      expect(find.byKey(const Key('scan-model-$kFallbackModel')), findsNothing);
    });

    testWidgets(
      'honestly reports unavailable / single-model lists instead of faking a picker',
      (tester) async {
        await pumpSheet(
          tester,
          store: FakeScanHistoryStore(),
          remoteAi: scanRemoteAi(models: const []),
        );
        expect(find.byKey(const Key('scan-model-unavailable')), findsOneWidget);
        expect(find.byKey(const Key('scan-model-picker')), findsNothing);
        expect(
          find.textContaining('فهرست مدل‌های مجاز از سرور دریافت نشد'),
          findsOneWidget,
        );

        // Single advertised model: read-only row, no selectable picker.
        await tester.pumpWidget(const SizedBox.shrink());
        await pumpSheet(
          tester,
          store: FakeScanHistoryStore(),
          remoteAi: scanRemoteAi(
            models: const [
              RemoteAiModelInfo(id: kPrimaryModel, role: 'primary'),
            ],
          ),
        );
        expect(find.byKey(const Key('scan-model-readonly')), findsOneWidget);
        expect(find.byKey(const Key('scan-model-picker')), findsNothing);
        expect(find.textContaining('فقط یک مدل'), findsWidgets);
      },
    );

    testWidgets(
      'describes vision-first flow honestly: optional OCR, up to 10 images and 15 PDF pages',
      (tester) async {
        await pumpSheet(tester, store: FakeScanHistoryStore());
        expect(
          find.textContaining('مدل بینایی هوش مصنوعی آنلاین'),
          findsWidgets,
        );
        expect(
          find.textContaining('OCR داخلی فقط جایگزین اختیاری است'),
          findsOneWidget,
        );
        expect(find.textContaining('تا ۱۰ تصویر'), findsOneWidget);
        expect(find.textContaining('۱۵ صفحه'), findsOneWidget);
        expect(
          find.textContaining('نیازی به دانلود مدل OCR نیست'),
          findsOneWidget,
        );
        // OCR not installed + remote enabled -> optional, not an error.
        expect(
          find.byKey(const Key('scan-ocr-optional-banner')),
          findsOneWidget,
        );
        expect(find.textContaining('نیازی به آن نیست'), findsOneWidget);
        // Existing option keys are preserved.
        expect(find.byKey(const Key('scan-camera')), findsOneWidget);
        expect(find.byKey(const Key('scan-gallery')), findsOneWidget);
        expect(find.byKey(const Key('scan-pdf')), findsOneWidget);
        expect(find.byKey(const Key('scan-history-open')), findsOneWidget);
      },
    );

    testWidgets(
      'without remote AI the sheet explains the optional local OCR fallback',
      (tester) async {
        await pumpSheet(
          tester,
          store: FakeScanHistoryStore(),
          remoteAi: scanRemoteAi(enabled: false),
        );
        expect(find.byKey(const Key('scan-model-picker')), findsNothing);
        expect(
          find.textContaining('هوش مصنوعی آنلاین روی سایت فعال نیست'),
          findsWidgets,
        );
        expect(find.textContaining('OCR داخلی'), findsWidgets);
        expect(find.text('مدل‌ها'), findsOneWidget);
      },
    );

    testWidgets(
      'selected model and picked gallery paths are passed to the processing screen and ScanService',
      (tester) async {
        final image = await writeTestImage(
          tester,
          tempDir,
          name: 'sheet_pick.png',
        );
        final previousPicker = ImagePickerPlatform.instance;
        ImagePickerPlatform.instance = _FakeImagePickerPlatform([image.path]);
        addTearDown(() => ImagePickerPlatform.instance = previousPicker);

        final store = FakeScanHistoryStore();
        final fake = await pumpSheet(tester, store: store);

        await tester.tap(find.byKey(const Key('scan-model-$kOptionalModel')));
        await tester.pump();
        await tester.tap(find.byKey(const Key('scan-gallery')));
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 500));
        await tester.pump(const Duration(milliseconds: 300));
        await settle(tester);

        final screen = tester.widget<ScanProcessingScreen>(
          find.byType(ScanProcessingScreen),
        );
        expect(screen.model, kOptionalModel);
        expect(screen.source, 'gallery');
        expect(screen.paths, [image.path]);
        expect(fake.calls, hasLength(1));
        expect(fake.calls.single.model, kOptionalModel);
        expect(fake.calls.single.source, 'gallery');
        expect(fake.calls.single.paths, [image.path]);
        expect(find.byKey(const Key('scan-review')), findsOneWidget);
        expect(
          tester.widget<Text>(find.byKey(const Key('scan-model-used'))).data,
          'مدل استفاده‌شده: $kOptionalModel',
        );
        expect(store.entries, hasLength(1));
        expect(store.entries.single.usedModel, kOptionalModel);
      },
    );

    testWidgets(
      'the default primary model is sent when the user does not change the picker',
      (tester) async {
        final image = await writeTestImage(
          tester,
          tempDir,
          name: 'sheet_default.png',
        );
        final previousPicker = ImagePickerPlatform.instance;
        ImagePickerPlatform.instance = _FakeImagePickerPlatform([image.path]);
        addTearDown(() => ImagePickerPlatform.instance = previousPicker);

        final fake = await pumpSheet(tester, store: FakeScanHistoryStore());
        await tester.tap(find.byKey(const Key('scan-gallery')));
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 500));
        await tester.pump(const Duration(milliseconds: 300));
        await settle(tester);

        expect(fake.calls, hasLength(1));
        expect(fake.calls.single.model, kPrimaryModel);
      },
    );

    testWidgets('sheet history button opens the history screen', (
      tester,
    ) async {
      final store = FakeScanHistoryStore();
      await pumpSheet(tester, store: store);
      await tester.ensureVisible(find.byKey(const Key('scan-history-open')));
      await tester.pump();
      await tester.tap(find.byKey(const Key('scan-history-open')));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 500));
      await settle(tester);

      expect(find.byType(ScanHistoryScreen), findsOneWidget);
      expect(find.text('تاریخچه اسکن'), findsOneWidget);
      expect(find.byKey(const Key('scan-history-empty')), findsOneWidget);
    });
  });

  // -------------------------------------------------------------------------
  // Processing: progress, cancel, errors, retry
  // -------------------------------------------------------------------------

  group('processing screen', () {
    testWidgets(
      'shows real stage/page progress and selected model, and cancellation shows a cancelled state',
      (tester) async {
        final image = await writeTestImage(tester, tempDir, name: 'cancel.png');
        final store = FakeScanHistoryStore();
        final fake = FakeScanService();
        final blocker = Completer<void>();
        fake.handler = (call) async {
          call.onProgress?.call(
            const ScanProgress(
              'تحلیل صفحه ۱ از ۲ با هوش مصنوعی آنلاین',
              2,
              totalSteps: 5,
              page: 1,
              totalPages: 2,
            ),
          );
          await blocker.future;
          if (call.cancelled) throw ScanCancelledException();
          return scanOutcome(originalPaths: call.paths);
        };

        final controller = await pumpProcessing(
          tester,
          fake: fake,
          store: store,
          paths: [image.path, image.path],
        );

        expect(find.byKey(const Key('scan-processing')), findsOneWidget);
        expect(
          find.descendant(
            of: find.byKey(const Key('scan-processing-model')),
            matching: find.textContaining(kPrimaryModel),
          ),
          findsOneWidget,
        );
        expect(find.byKey(const Key('scan-processing-stage')), findsOneWidget);
        expect(
          tester
              .widget<Text>(find.byKey(const Key('scan-processing-stage')))
              .data,
          'تحلیل صفحه ۱ از ۲ با هوش مصنوعی آنلاین',
        );
        expect(
          tester
              .widget<Text>(find.byKey(const Key('scan-processing-page')))
              .data,
          'صفحه ۱ از ۲',
        );
        final progress = tester.widget<LinearProgressIndicator>(
          find.byKey(const Key('scan-processing-progress')),
        );
        expect(progress.value, closeTo(2 / 5, 0.0001));
        expect(find.byKey(const Key('scan-processing-cancel')), findsOneWidget);
        expect(find.byKey(const Key('scan-review')), findsNothing);

        // Cooperative cancel: token is cancelled, UI enters a cancelling state
        // and no further page is started.
        await tester.tap(find.byKey(const Key('scan-processing-cancel')));
        await tester.pump();
        expect(fake.calls.single.cancelled, isTrue);
        expect(find.text('در حال لغو پردازش…'), findsWidgets);

        // In-flight request finishes: its result is discarded, the screen shows
        // the explicit cancelled state, and the cancelled attempt is recorded.
        blocker.complete();
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 120));
        await settle(tester);

        expect(fake.calls, hasLength(1));
        expect(find.byKey(const Key('scan-cancelled')), findsOneWidget);
        expect(find.text('پردازش لغو شد'), findsOneWidget);
        expect(find.byKey(const Key('scan-review')), findsNothing);
        expect(store.entries, hasLength(1));
        expect(store.entries.single.status, 'cancelled');
        expect(store.entries.single.errorCode, 'scan_cancelled');
        expect(store.entries.single.result, isNull);
        // Cancelled attempts are persisted in history; they are not treated
        // as a "failed" OCR telemetry job because no extraction ran.
        expect(controller.telemetry, isEmpty);

        // Retrying after cancel starts a fresh run and never erases the
        // cancelled history entry.
        fake.handler = (call) async {
          call.onProgress?.call(
            const ScanProgress('آماده‌سازی نتیجه برای بازبینی', 5),
          );
          return scanOutcome(
            originalPaths: call.paths,
            requestedModel: kPrimaryModel,
            usedModel: kPrimaryModel,
            fallbackUsed: false,
          );
        };
        await tester.tap(find.byKey(const Key('scan-cancelled-retry')));
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 300));
        await settle(tester);
        expect(find.byKey(const Key('scan-review')), findsOneWidget);
        expect(fake.calls, hasLength(2));
        expect(store.entries, hasLength(2));
        expect(store.entries.first.status, 'cancelled');
        expect(store.entries.last.status, 'completed');
      },
    );

    testWidgets(
      'remote failure shows an actionable Persian error with retry and records the failed attempt without erasing history',
      (tester) async {
        final image = await writeTestImage(tester, tempDir, name: 'error.png');
        final store = FakeScanHistoryStore();
        var attempts = 0;
        final fake = FakeScanService();
        fake.handler = (call) async {
          attempts += 1;
          if (attempts == 1) {
            throw ScanException(
              'سرویس هوش مصنوعی موقتاً در دسترس نیست؛ لطفاً دوباره تلاش کنید یا مدل دیگری انتخاب کنید.',
              code: 'remote_ai_failed',
              attempts: [
                {
                  'model': kPrimaryModel,
                  'status': 'timeout',
                  'latency_ms': 30000,
                  'error': 'timeout',
                },
              ],
            );
          }
          return scanOutcome(
            originalPaths: call.paths,
            requestedModel: kPrimaryModel,
            usedModel: kPrimaryModel,
            fallbackUsed: false,
          );
        };

        final controller = await pumpProcessing(
          tester,
          fake: fake,
          store: store,
          paths: [image.path],
        );

        expect(find.byKey(const Key('scan-error')), findsOneWidget);
        expect(find.text('پردازش سند کامل نشد'), findsOneWidget);
        expect(
          tester.widget<Text>(find.byKey(const Key('scan-error-message'))).data,
          contains('سرویس هوش مصنوعی موقتاً در دسترس نیست'),
        );
        expect(find.textContaining('remote_ai_failed'), findsOneWidget);
        expect(find.byKey(const Key('scan-retry')), findsOneWidget);
        expect(store.entries, hasLength(1));
        expect(store.entries.single.status, 'failed');
        expect(store.entries.single.errorCode, 'remote_ai_failed');
        expect(store.entries.single.error, contains('سرویس هوش مصنوعی'));
        expect(store.entries.single.requestedModel, kPrimaryModel);
        expect(controller.savedDrafts, isEmpty);

        // Retry: success appears, failed attempt stays in history.
        await tester.tap(find.byKey(const Key('scan-retry')));
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 300));
        await settle(tester);
        expect(find.byKey(const Key('scan-review')), findsOneWidget);
        expect(fake.calls, hasLength(2));
        expect(store.entries, hasLength(2));
        expect(store.entries.first.status, 'failed');
        expect(store.entries.last.status, 'completed');
        expect(store.entries.first.result, isNull);
        expect(store.entries.last.result, isNotNull);
      },
    );

    testWidgets(
      'missing OCR with remote disabled still explains what to install',
      (tester) async {
        final image = await writeTestImage(
          tester,
          tempDir,
          name: 'ocr_missing.png',
        );
        final store = FakeScanHistoryStore();
        final fake = FakeScanService();
        fake.handler = (call) async {
          throw OcrException(
            'مدل OCR فارسی هنوز روی گوشی نصب نشده است. از بخش «مدل‌ها» آن را دانلود کنید.',
            code: 'ocr_model_missing',
          );
        };
        await pumpProcessing(
          tester,
          fake: fake,
          store: store,
          paths: [image.path],
          remoteAi: scanRemoteAi(enabled: false),
        );
        expect(find.text('مدل OCR فارسی نصب نیست'), findsOneWidget);
        expect(find.byKey(const Key('scan-download-model')), findsOneWidget);
        expect(find.byKey(const Key('scan-retry')), findsOneWidget);
      },
    );

    testWidgets(
      'a failed rerun keeps the previous result visible and retry compares the next success',
      (tester) async {
        final image = await writeTestImage(tester, tempDir, name: 'rerun.png');
        final store = FakeScanHistoryStore();
        final fake = FakeScanService();
        final outcomeA = scanOutcome(
          originalPaths: [image.path],
          requestedModel: kPrimaryModel,
          usedModel: kPrimaryModel,
          fallbackUsed: false,
          result: scanResult(
            items: [scanItem(index: 0), scanItem(index: 1, withBbox: false)],
            extractedTotal: 6600000,
          ),
        );
        fake.handler = (call) async => outcomeA;

        await pumpProcessing(
          tester,
          fake: fake,
          store: store,
          paths: [image.path],
        );
        expect(find.byKey(const Key('scan-review')), findsOneWidget);
        expect(find.byKey(const Key('scan-compare-card')), findsNothing);

        fake.handler = (call) async {
          throw ScanException(
            'سرویس هوش مصنوعی در دسترس نیست.',
            code: 'remote_ai_failed',
          );
        };
        await tester.tap(find.byKey(const Key('scan-rescan')));
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 300));
        await settle(tester);

        // Previous result remains visible with an explicit rerun error banner.
        expect(find.byKey(const Key('scan-review')), findsOneWidget);
        expect(find.byKey(const Key('scan-rerun-error')), findsOneWidget);
        expect(find.byKey(const Key('scan-error')), findsNothing);
        expect(
          find.textContaining('نتیجه قبلی همچنان نمایش داده می‌شود'),
          findsOneWidget,
        );
        expect(find.byKey(const Key('scan-rerun-retry')), findsOneWidget);
        expect(store.entries, hasLength(2));
        expect(store.entries.first.status, 'completed');
        expect(store.entries.last.status, 'failed');
        expect(store.entries.first.result!.items, hasLength(2));

        // Retrying the rerun succeeds and a compare card appears against the
        // previously displayed result.
        final outcomeB = scanOutcome(
          originalPaths: [image.path],
          requestedModel: kPrimaryModel,
          usedModel: kFallbackModel,
          fallbackUsed: true,
          result: scanResult(
            items: [
              scanItem(index: 0, quantity: 3, unitPrice: 1500000),
              scanItem(index: 1, withBbox: false, needsReview: false),
            ],
            extractedTotal: 6900000,
            confidence: 0.91,
          ),
        );
        fake.handler = (call) async => outcomeB;
        await tester.tap(find.byKey(const Key('scan-rerun-retry')));
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 300));
        await settle(tester);

        expect(find.byKey(const Key('scan-rerun-error')), findsNothing);
        final reviewScroll = scrollableOfKey(const Key('scan-review'));
        await scrollToKey(
          tester,
          const Key('scan-compare-card'),
          scrollable: reviewScroll,
        );
        expect(find.byKey(const Key('scan-compare-card')), findsOneWidget);
        expect(find.byKey(const Key('scan-compare-diff-0')), findsOneWidget);
        expect(store.entries, hasLength(3));
        expect(store.entries[1].status, 'failed');
      },
    );
  });

  // -------------------------------------------------------------------------
  // Review
  // -------------------------------------------------------------------------

  group('review screen', () {
    testWidgets(
      'renders original/processed images, model + fallback + verification summary, warnings, raw output and gateway attempts',
      (tester) async {
        final original = await writeTestImage(
          tester,
          tempDir,
          name: 'original.png',
        );
        final processed = await writeTestImage(
          tester,
          tempDir,
          name: 'processed.png',
        );
        final store = FakeScanHistoryStore();
        final fake = FakeScanService();
        final outcome = scanOutcome(
          originalPaths: [original.path],
          processedPaths: [processed.path],
          result: scanResult(
            items: [scanItem(index: 0), scanItem(index: 1, withBbox: false)],
            confidence: 0.86,
            extractedTotal: 6600000,
            warnings: const [],
          ),
          warnings: const [
            'هشدار آزمایشی: یک قلم قیمت نامطمئن دارد.',
            'خروجی مدل ممکن است کامل نباشد.',
          ],
        );
        fake.handler = (call) async => outcome;

        final controller = await pumpProcessing(
          tester,
          fake: fake,
          store: store,
          paths: [original.path],
        );

        expect(find.byKey(const Key('scan-review')), findsOneWidget);
        expect(find.text('تحلیل هوشمند انجام شد'), findsOneWidget);
        expect(
          find.text('۲ قلم شناسایی شد • ۲ قلم نیازمند بازبینی'),
          findsOneWidget,
        );
        expect(find.text('۸۶٪'), findsOneWidget);
        expect(find.text('۴.۲ ثانیه'), findsOneWidget);

        // Model requested / used + fallback indicator.
        expect(
          tester
              .widget<Text>(find.byKey(const Key('scan-model-requested')))
              .data,
          'مدل درخواستی: $kPrimaryModel',
        );
        expect(
          tester.widget<Text>(find.byKey(const Key('scan-model-used'))).data,
          'مدل استفاده‌شده: $kVerifierModel',
        );
        expect(find.byKey(const Key('scan-fallback-badge')), findsOneWidget);
        expect(find.text('استفاده از مدل جایگزین'), findsOneWidget);

        // Verification summary badge in the hero.
        expect(
          find.descendant(
            of: find.byKey(const Key('scan-verification-summary')),
            matching: find.text('تأییدشده توسط مدل بازبین'),
          ),
          findsOneWidget,
        );

        // Narrow layout: toggle between original and processed. The Image.file
        // widgets are present for both sides (fallback is built-in for missing
        // files); the processed image is only mounted after tapping.
        expect(find.byKey(const Key('scan-images-narrow')), findsOneWidget);
        expect(find.byKey(const Key('scan-original-image-0')), findsOneWidget);
        expect(find.byKey(const Key('scan-processed-image-0')), findsNothing);
        await tester.tap(find.byKey(const Key('scan-image-toggle-processed')));
        await tester.pump();
        expect(find.byKey(const Key('scan-processed-image-0')), findsOneWidget);
        expect(find.byKey(const Key('scan-original-image-0')), findsNothing);
        await tester.tap(find.byKey(const Key('scan-image-toggle-original')));
        await tester.pump();
        expect(find.byKey(const Key('scan-original-image-0')), findsOneWidget);

        final reviewScroll = scrollableOfKey(const Key('scan-review'));

        // Verification card.
        await scrollToKey(
          tester,
          const Key('scan-verification-badge'),
          scrollable: reviewScroll,
        );
        expect(
          find.byKey(const Key('scan-verification-badge')),
          findsOneWidget,
        );
        expect(
          find.descendant(
            of: find.byKey(const Key('scan-verification-badge')),
            matching: find.text('تأییدشده توسط مدل بازبین'),
          ),
          findsOneWidget,
        );
        expect(
          find.textContaining('مدل بازبین: $kVerifierModel'),
          findsOneWidget,
        );

        // Warnings card with both distinct warnings.
        await scrollToKey(
          tester,
          const Key('scan-warnings'),
          scrollable: reviewScroll,
        );
        expect(find.byKey(const Key('scan-warnings')), findsOneWidget);
        expect(
          find.descendant(
            of: find.byKey(const Key('scan-warning-0')),
            matching: find.textContaining('هشدار آزمایشی'),
          ),
          findsOneWidget,
        );
        expect(
          find.descendant(
            of: find.byKey(const Key('scan-warning-1')),
            matching: find.textContaining('خروجی مدل ممکن است کامل نباشد'),
          ),
          findsOneWidget,
        );

        // Gateway attempts collapse by default and expand on tap.
        await scrollToKey(
          tester,
          const Key('scan-attempts-toggle'),
          scrollable: reviewScroll,
        );
        expect(find.byKey(const Key('scan-attempts-toggle')), findsOneWidget);
        expect(find.byKey(const Key('scan-attempt-0')), findsNothing);
        await tester.tap(find.byKey(const Key('scan-attempts-toggle')));
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 350));
        await scrollToKey(
          tester,
          const Key('scan-attempt-0'),
          scrollable: reviewScroll,
        );
        expect(find.byKey(const Key('scan-attempt-0')), findsOneWidget);
        expect(find.text('خطای HTTP'), findsOneWidget);
        expect(find.text('موفق'), findsOneWidget);
        expect(find.textContaining('کد خطا: upstream_error'), findsOneWidget);

        // Items with new fields.
        await scrollToKey(
          tester,
          const Key('scan-item-0'),
          scrollable: reviewScroll,
        );
        expect(find.byKey(const Key('scan-item-0')), findsOneWidget);
        expect(find.byKey(const Key('scan-item-1')), findsOneWidget);
        expect(find.text('زانویی ۹۰ درجه درزدار سنگین'), findsOneWidget);
        expect(find.textContaining('کد NZ-EL-906'), findsOneWidget);
        expect(
          find.textContaining('قیمت واحد ۱٬۴۶۰٬۰۰۰ تومان'),
          findsOneWidget,
        );
        expect(
          find.descendant(
            of: find.byKey(const Key('scan-item-0')),
            matching: find.text('نیازمند بازبینی دستی'),
          ),
          findsOneWidget,
        );
        expect(find.text('ویرایش محلی'), findsNothing);
        expect(find.byKey(const Key('scan-open-editor')), findsOneWidget);

        // Raw model output is collapsible + selectable text (never HTML).
        await scrollToKey(
          tester,
          const Key('scan-raw-output-toggle'),
          scrollable: reviewScroll,
        );
        await tester.tap(find.byKey(const Key('scan-raw-output-toggle')));
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 350));
        await scrollToKey(
          tester,
          const Key('scan-raw-output'),
          scrollable: reviewScroll,
        );
        final raw = tester.widget<SelectableText>(
          find.byKey(const Key('scan-raw-output')),
        );
        expect(raw.data, contains('زانویی ۹۰ درجه'));

        // No editor was opened/saved automatically.
        expect(controller.savedDrafts, isEmpty);
        expect(store.entries, hasLength(1));
      },
    );

    testWidgets(
      'wide layout shows original and processed images side by side',
      (tester) async {
        final original = await writeTestImage(
          tester,
          tempDir,
          name: 'w_original.png',
        );
        final processed = await writeTestImage(
          tester,
          tempDir,
          name: 'w_processed.png',
        );
        final store = FakeScanHistoryStore();
        final fake = FakeScanService();
        fake.handler = (call) async => scanOutcome(
          originalPaths: [original.path],
          processedPaths: [processed.path],
        );
        await pumpProcessing(
          tester,
          fake: fake,
          store: store,
          paths: [original.path],
          size: const Size(800, 900),
        );
        expect(find.byKey(const Key('scan-images-wide')), findsOneWidget);
        expect(find.byKey(const Key('scan-images-narrow')), findsNothing);
        expect(find.byKey(const Key('scan-original-image-0')), findsOneWidget);
        expect(find.byKey(const Key('scan-processed-image-0')), findsOneWidget);
      },
    );

    testWidgets(
      'verifier disagreement lists mismatch fields and never auto-replaces the primary output',
      (tester) async {
        final image = await writeTestImage(
          tester,
          tempDir,
          name: 'disagree.png',
        );
        final store = FakeScanHistoryStore();
        final fake = FakeScanService();
        final disagreed = <String, dynamic>{
          'status': 'disagreed',
          'model': kVerifierModel,
          'latency_ms': 950,
          'mismatches': [
            {'field': 'total', 'primary': '6600000', 'verifier': '6900000'},
            {
              'field': 'items.2.unit_price',
              'primary': '890000',
              'verifier': '900000',
            },
          ],
        };
        final result = scanResult(
          items: [
            scanItem(index: 0),
            scanItem(index: 1, withBbox: false, needsReview: false),
          ],
          verificationStatus: 'disagreed',
          verification: disagreed,
          confidence: 0.72,
          needsReview: true,
        );
        fake.handler = (call) async => scanOutcome(
          originalPaths: [image.path],
          verification: disagreed,
          result: result,
        );
        await pumpProcessing(
          tester,
          fake: fake,
          store: store,
          paths: [image.path],
        );

        expect(
          find.descendant(
            of: find.byKey(const Key('scan-verification-summary')),
            matching: find.text('اختلاف با مدل بازبین'),
          ),
          findsOneWidget,
        );
        final reviewScroll = scrollableOfKey(const Key('scan-review'));
        await scrollToKey(
          tester,
          const Key('scan-verification-badge'),
          scrollable: reviewScroll,
        );
        expect(
          find.byKey(const Key('scan-verification-badge')),
          findsOneWidget,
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
          scrollable: reviewScroll,
        );
        expect(find.byKey(const Key('scan-mismatch-0')), findsOneWidget);
        expect(find.byKey(const Key('scan-mismatch-1')), findsOneWidget);
        expect(
          tester
              .widget<Text>(
                find.descendant(
                  of: find.byKey(const Key('scan-mismatch-0')),
                  matching: find.byType(Text),
                ),
              )
              .data,
          contains('جمع کل'),
        );
        expect(
          tester
              .widget<Text>(
                find.descendant(
                  of: find.byKey(const Key('scan-mismatch-1')),
                  matching: find.byType(Text),
                ),
              )
              .data,
          contains('قلم ۲ — قیمت واحد'),
        );
        // The primary output is still what is displayed/edited.
        await scrollToKey(
          tester,
          const Key('scan-item-0'),
          scrollable: reviewScroll,
        );
        expect(
          find.textContaining('قیمت واحد ۱٬۴۶۰٬۰۰۰ تومان'),
          findsOneWidget,
        );
        expect(find.textContaining('قیمت واحد ۱٬۵۰۰٬۰۰۰ تومان'), findsNothing);
      },
    );

    testWidgets(
      'unavailable verifier and skipped same-model verification are labelled honestly',
      (tester) async {
        final image = await writeTestImage(
          tester,
          tempDir,
          name: 'unavailable.png',
        );
        final store = FakeScanHistoryStore();
        final fake = FakeScanService();

        fake.handler = (call) async => scanOutcome(
          originalPaths: [image.path],
          verification: const {
            'status': 'unavailable',
            'model': kVerifierModel,
            'mismatches': <Map<String, dynamic>>[],
          },
          result: scanResult(
            items: [scanItem(index: 0)],
            verificationStatus: 'unavailable',
            verification: const {
              'status': 'unavailable',
              'model': kVerifierModel,
              'mismatches': <Map<String, dynamic>>[],
            },
          ),
        );
        await pumpProcessing(
          tester,
          fake: fake,
          store: store,
          paths: [image.path],
        );
        expect(
          find.descendant(
            of: find.byKey(const Key('scan-verification-summary')),
            matching: find.text('مدل بازبین در دسترس نبود'),
          ),
          findsOneWidget,
        );
        var reviewScroll = scrollableOfKey(const Key('scan-review'));
        await scrollToKey(
          tester,
          const Key('scan-verification-badge'),
          scrollable: reviewScroll,
        );
        expect(
          find.descendant(
            of: find.byKey(const Key('scan-verification-badge')),
            matching: find.text('مدل بازبین در دسترس نبود'),
          ),
          findsOneWidget,
        );
        expect(find.byKey(const Key('scan-mismatch-0')), findsNothing);

        await tester.pumpWidget(const SizedBox.shrink());
        final store2 = FakeScanHistoryStore();
        fake.handler = (call) async => scanOutcome(
          originalPaths: [image.path],
          verification: const {
            'status': 'skipped_same_model',
            'model': '',
            'mismatches': <Map<String, dynamic>>[],
          },
          result: scanResult(
            items: [scanItem(index: 0)],
            verificationStatus: 'skipped_same_model',
            verification: const {
              'status': 'skipped_same_model',
              'model': '',
              'mismatches': <Map<String, dynamic>>[],
            },
          ),
        );
        await pumpProcessing(
          tester,
          fake: fake,
          store: store2,
          paths: [image.path],
        );
        expect(
          find.descendant(
            of: find.byKey(const Key('scan-verification-summary')),
            matching: find.text('مدل بازبین هم‌مدل بود؛ بررسی انجام نشد'),
          ),
          findsOneWidget,
        );
        reviewScroll = scrollableOfKey(const Key('scan-review'));
        await scrollToKey(
          tester,
          const Key('scan-verification-badge'),
          scrollable: reviewScroll,
        );
        expect(
          find.descendant(
            of: find.byKey(const Key('scan-verification-badge')),
            matching: find.text('مدل بازبین هم‌مدل بود؛ بررسی انجام نشد'),
          ),
          findsOneWidget,
        );
      },
    );

    testWidgets(
      'row tap shows a real bbox overlay only when the model returned a bbox; missing regions are stated honestly',
      (tester) async {
        final image = await writeTestImage(tester, tempDir, name: 'bbox.png');
        final store = FakeScanHistoryStore();
        final fake = FakeScanService();
        fake.handler = (call) async => scanOutcome(
          originalPaths: [image.path],
          processedPaths: const [],
          result: scanResult(
            items: [
              scanItem(index: 0, withBbox: true),
              scanItem(index: 1, withBbox: false, needsReview: false),
            ],
            warnings: const [],
          ),
        );
        await pumpProcessing(
          tester,
          fake: fake,
          store: store,
          paths: [image.path],
        );
        final reviewScroll = scrollableOfKey(const Key('scan-review'));

        // Row 0 has a valid model bbox.
        await scrollToKey(
          tester,
          const Key('scan-item-0'),
          scrollable: reviewScroll,
        );
        await tester.tap(find.byKey(const Key('scan-item-0')));
        await settleSheet(tester);
        expect(find.byKey(const Key('scan-bbox-sheet')), findsOneWidget);
        expect(find.byKey(const Key('scan-bbox-image')), findsOneWidget);
        expect(find.byKey(const Key('scan-bbox-overlay')), findsOneWidget);
        expect(find.byKey(const Key('scan-bbox-caption')), findsOneWidget);
        expect(find.byKey(const Key('scan-bbox-missing')), findsNothing);
        expect(
          find.textContaining('محدوده برگشتی مدل روی تصویر اصلی مشخص شده است'),
          findsOneWidget,
        );
        expect(find.textContaining('x=۰.۱۰'), findsOneWidget);
        await tester.tap(find.byKey(const Key('scan-bbox-close')));
        await settleSheet(tester);
        expect(find.byKey(const Key('scan-bbox-sheet')), findsNothing);

        // Row 1 has no bbox -> no overlay, explicit "region not returned" note.
        await scrollToKey(
          tester,
          const Key('scan-item-1'),
          scrollable: reviewScroll,
        );
        await tester.tap(find.byKey(const Key('scan-item-1')));
        await settleSheet(tester);
        expect(find.byKey(const Key('scan-bbox-sheet')), findsOneWidget);
        expect(find.byKey(const Key('scan-bbox-overlay')), findsNothing);
        expect(find.byKey(const Key('scan-bbox-caption')), findsNothing);
        expect(find.byKey(const Key('scan-bbox-missing')), findsOneWidget);
        expect(
          find.textContaining(
            'هیچ کادر یا هایلایتی روی تصویر نمایش داده نمی‌شود',
          ),
          findsOneWidget,
        );
      },
    );

    testWidgets(
      'inline edit validates, updates the row, preserves model fields, and clears needsReview only after explicit confirmation',
      (tester) async {
        final image = await writeTestImage(tester, tempDir, name: 'edit.png');
        final store = FakeScanHistoryStore();
        final fake = FakeScanService();
        final sourceItems = [
          scanItem(index: 0, discount: 10000, tax: 9000),
          scanItem(index: 1, withBbox: false, needsReview: false),
        ];
        final extraction = scanResult(
          items: sourceItems,
          confidence: 0.86,
          needsReview: true,
          warnings: const [],
        );
        fake.handler = (call) async => scanOutcome(
          originalPaths: [image.path],
          requestedModel: kPrimaryModel,
          usedModel: kPrimaryModel,
          fallbackUsed: false,
          result: extraction,
          warnings: const [],
        );
        final controller = await pumpProcessing(
          tester,
          fake: fake,
          store: store,
          paths: [image.path],
        );

        expect(
          find.text('۲ قلم شناسایی شد • ۱ قلم نیازمند بازبینی'),
          findsOneWidget,
        );
        final reviewScroll = scrollableOfKey(const Key('scan-review'));
        await scrollToKey(
          tester,
          const Key('scan-item-0'),
          scrollable: reviewScroll,
        );
        expect(
          find.descendant(
            of: find.byKey(const Key('scan-item-0')),
            matching: find.text('نیازمند بازبینی دستی'),
          ),
          findsOneWidget,
        );

        // ---- Open inline editor and verify prefilled values ----
        await tester.tap(find.byKey(const Key('scan-item-edit-0')));
        await settleSheet(tester);
        expect(find.byKey(const Key('scan-edit-sheet')), findsOneWidget);
        expect(
          find.descendant(
            of: find.byKey(const Key('scan-edit-raw-name')),
            matching: find.textContaining('زانو ۹۰ درجه'),
          ),
          findsOneWidget,
        );
        expect(
          tester
              .widget<TextField>(find.byKey(const Key('scan-edit-description')))
              .controller!
              .text,
          'زانویی ۹۰ درجه درزدار سنگین',
        );
        expect(
          tester
              .widget<TextField>(find.byKey(const Key('scan-edit-code')))
              .controller!
              .text,
          'NZ-EL-906',
        );

        // ---- Validation: empty description blocks save ----
        await tester.enterText(
          find.byKey(const Key('scan-edit-description')),
          '   ',
        );
        await tester.ensureVisible(find.byKey(const Key('scan-edit-save')));
        await tester.pump();
        await tester.tap(find.byKey(const Key('scan-edit-save')));
        await tester.pump();
        expect(find.byKey(const Key('scan-edit-error')), findsOneWidget);
        expect(find.text('شرح کالا را وارد کنید.'), findsOneWidget);
        expect(find.byKey(const Key('scan-edit-sheet')), findsOneWidget);

        // ---- Edit description/qty/price/code/size WITHOUT confirming ----
        await tester.enterText(
          find.byKey(const Key('scan-edit-description')),
          'زانویی ۹۰ درجه اصلاح‌شده',
        );
        await tester.enterText(
          find.byKey(const Key('scan-edit-quantity')),
          '3',
        );
        await tester.enterText(
          find.byKey(const Key('scan-edit-price')),
          '1500000',
        );
        await tester.enterText(
          find.byKey(const Key('scan-edit-code')),
          'NZ-EL-907',
        );
        await tester.enterText(
          find.byKey(const Key('scan-edit-size')),
          '۶ اینچ ویژه',
        );
        await tester.ensureVisible(find.byKey(const Key('scan-edit-save')));
        await tester.pump();
        await tester.tap(find.byKey(const Key('scan-edit-save')));
        await tester.pump();
        await settleSheet(tester);

        expect(find.byKey(const Key('scan-edit-sheet')), findsNothing);
        expect(find.text('زانویی ۹۰ درجه اصلاح‌شده'), findsOneWidget);
        expect(find.textContaining('کد NZ-EL-907'), findsOneWidget);
        expect(find.textContaining('سایز ۶ اینچ ویژه'), findsOneWidget);
        expect(find.textContaining('تعداد ۳ عدد'), findsOneWidget);
        expect(
          find.textContaining('قیمت واحد ۱٬۵۰۰٬۰۰۰ تومان'),
          findsOneWidget,
        );
        expect(find.text('متن خام مدل: زانو ۹۰ درجه'), findsOneWidget);
        expect(
          find.descendant(
            of: find.byKey(const Key('scan-item-0')),
            matching: find.text('ویرایش محلی'),
          ),
          findsOneWidget,
        );
        // Without explicit confirmation the review flag stays.
        expect(
          find.descendant(
            of: find.byKey(const Key('scan-item-0')),
            matching: find.text('نیازمند بازبینی دستی'),
          ),
          findsOneWidget,
        );
        // The stored extraction is NOT silently mutated by local edits.
        expect(store.entries, hasLength(1));
        final stored = store.entries.single.result!;
        expect(stored.items.first.description, 'زانویی ۹۰ درجه درزدار سنگین');
        expect(stored.items.first.unitPrice, 1460000);
        expect(stored.items.first.needsReview, isTrue);

        // ---- Reopen, explicitly confirm, save ----
        await tester.tap(find.byKey(const Key('scan-item-edit-0')));
        await settleSheet(tester);
        await tester.ensureVisible(find.byKey(const Key('scan-edit-confirm')));
        await tester.pump();
        await tester.tap(find.byKey(const Key('scan-edit-confirm')));
        await tester.pump();
        final confirmSwitch = tester.widget<Switch>(
          find.descendant(
            of: find.byKey(const Key('scan-edit-confirm')),
            matching: find.byType(Switch),
          ),
        );
        expect(confirmSwitch.value, isTrue);
        await tester.ensureVisible(find.byKey(const Key('scan-edit-save')));
        await tester.pump();
        await tester.tap(find.byKey(const Key('scan-edit-save')));
        await tester.pump();
        await settleSheet(tester);

        expect(find.byKey(const Key('scan-edit-sheet')), findsNothing);
        expect(
          find.descendant(
            of: find.byKey(const Key('scan-item-0')),
            matching: find.text('نیازمند بازبینی دستی'),
          ),
          findsNothing,
        );
        expect(
          find.descendant(
            of: find.byKey(const Key('scan-item-0')),
            matching: find.text('بدون علامت بازبینی'),
          ),
          findsOneWidget,
        );
        await scrollToKey(
          tester,
          const Key('scan-local-edits-note'),
          scrollable: reviewScroll,
        );
        expect(find.byKey(const Key('scan-local-edits-note')), findsOneWidget);

        // ---- Open editor: nothing saved yet; edited result + history id passed ----
        await tester.tap(find.byKey(const Key('scan-open-editor')));
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 400));
        await settle(tester);
        expect(controller.savedDrafts, isEmpty);
        final editor = tester.widget<InvoiceEditorScreen>(
          find.byType(InvoiceEditorScreen),
        );
        expect(editor.historyEntryId, store.entries.single.id);
        expect(editor.initialDraft, isNotNull);
        final edited = editor.initialDraft!.items.first;
        expect(edited.description, 'زانویی ۹۰ درجه اصلاح‌شده');
        expect(edited.quantity, 3);
        expect(edited.unitPrice, 1500000);
        expect(edited.total, 4500000);
        expect(edited.productCode, 'NZ-EL-907');
        expect(edited.size, '۶ اینچ ویژه');
        expect(edited.needsReview, isFalse);
        // Model fields survive the local edit and reach the editor draft.
        expect(edited.rawName, 'زانو ۹۰ درجه');
        expect(edited.confidence, 0.93);
        expect(edited.page, 1);
        expect(edited.row, 1);
        expect(edited.bbox, isNotNull);
        expect(edited.bbox!.isValid, isTrue);
        expect(edited.discount, 10000);
        expect(edited.tax, 9000);
        expect(
          editor.extraction!.items.first.description,
          'زانویی ۹۰ درجه اصلاح‌شده',
        );
      },
    );

    testWidgets(
      'rescan keeps the previous attempt and shows a readable diff; try another model reruns with the chosen model and keeps history',
      (tester) async {
        final image = await writeTestImage(
          tester,
          tempDir,
          name: 'compare.png',
        );
        final store = FakeScanHistoryStore();
        final fake = FakeScanService();
        final outcomeA = scanOutcome(
          originalPaths: [image.path],
          requestedModel: kPrimaryModel,
          usedModel: kPrimaryModel,
          fallbackUsed: false,
          result: scanResult(
            items: [scanItem(index: 0), scanItem(index: 1, withBbox: false)],
            extractedTotal: 6600000,
            confidence: 0.86,
            warnings: const [],
          ),
          warnings: const [],
        );
        final outcomeB = scanOutcome(
          originalPaths: [image.path],
          requestedModel: kPrimaryModel,
          usedModel: kFallbackModel,
          fallbackUsed: true,
          result: scanResult(
            items: [
              scanItem(index: 0, quantity: 3, unitPrice: 1500000),
              scanItem(index: 1, withBbox: false, needsReview: false),
            ],
            extractedTotal: 6900000,
            confidence: 0.91,
            warnings: const [],
          ),
          warnings: const [],
        );
        final outcomeC = scanOutcome(
          originalPaths: [image.path],
          requestedModel: kOptionalModel,
          usedModel: kOptionalModel,
          fallbackUsed: false,
          verification: const {
            'status': 'agreed',
            'model': kVerifierModel,
            'mismatches': <Map<String, dynamic>>[],
          },
          result: scanResult(
            items: [scanItem(index: 0, quantity: 2, unitPrice: 1400000)],
            extractedTotal: 5000000,
            confidence: 0.7,
            warnings: const [],
          ),
          warnings: const [],
        );
        fake.handler = (call) async {
          final n = fake.calls.length;
          if (n == 1) return outcomeA;
          if (n == 2) return outcomeB;
          return outcomeC;
        };

        await pumpProcessing(
          tester,
          fake: fake,
          store: store,
          paths: [image.path],
        );
        expect(find.byKey(const Key('scan-review')), findsOneWidget);
        expect(find.byKey(const Key('scan-compare-card')), findsNothing);
        expect(find.byKey(const Key('scan-try-another-model')), findsOneWidget);
        expect(store.entries, hasLength(1));
        final reviewScroll = scrollableOfKey(const Key('scan-review'));

        // ---- Rescan with the same requested model ----
        await scrollToKey(
          tester,
          const Key('scan-rescan'),
          scrollable: reviewScroll,
        );
        await tester.tap(find.byKey(const Key('scan-rescan')));
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 300));
        await settle(tester);

        expect(fake.calls, hasLength(2));
        expect(fake.calls[1].model, kPrimaryModel);
        expect(find.byKey(const Key('scan-review')), findsOneWidget);
        expect(
          tester.widget<Text>(find.byKey(const Key('scan-model-used'))).data,
          'مدل استفاده‌شده: $kFallbackModel',
        );
        expect(find.byKey(const Key('scan-fallback-badge')), findsOneWidget);
        await scrollToKey(
          tester,
          const Key('scan-compare-card'),
          scrollable: reviewScroll,
        );
        expect(find.byKey(const Key('scan-compare-card')), findsOneWidget);
        expect(find.byKey(const Key('scan-compare-diff-0')), findsOneWidget);
        expect(
          tester
              .widget<Text>(
                find.descendant(
                  of: find.byKey(const Key('scan-compare-total')),
                  matching: find.textContaining('←'),
                ),
              )
              .data,
          allOf(contains('۶٬۶۰۰٬۰۰۰'), contains('۶٬۹۰۰٬۰۰۰')),
        );
        final diffTexts = tester
            .widgetList<Text>(
              find.descendant(
                of: find.byKey(const Key('scan-compare-card')),
                matching: find.byType(Text),
              ),
            )
            .map((t) => t.data ?? '')
            .toList(growable: false);
        expect(
          diffTexts.any(
            (text) =>
                text.contains('قلم ۱') &&
                text.contains('قیمت واحد') &&
                text.contains('قبلی') &&
                text.contains('فعلی'),
          ),
          isTrue,
          reason: 'compare diff should show per-row old/new values',
        );
        // Both attempts are preserved in history; the earlier one is unchanged.
        expect(store.entries, hasLength(2));
        expect(store.entries[0].id, 'scan-001');
        expect(store.entries[0].usedModel, kPrimaryModel);
        expect(store.entries[0].itemCount, 2);
        expect(store.entries[1].usedModel, kFallbackModel);
        expect(store.entries[1].fallbackUsed, isTrue);

        // ---- Try another model: only allowlisted models offered, chosen id sent ----
        await scrollToKey(
          tester,
          const Key('scan-try-another-model'),
          scrollable: reviewScroll,
        );
        await tester.tap(find.byKey(const Key('scan-try-another-model')));
        await settleSheet(tester);
        expect(find.byKey(const Key('scan-try-model-sheet')), findsOneWidget);
        for (final model in kScanModels) {
          expect(find.byKey(Key('scan-try-model-${model.id}')), findsOneWidget);
        }
        await tester.tap(
          find.byKey(const Key('scan-try-model-$kOptionalModel')),
        );
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 300));
        await settle(tester);

        expect(fake.calls, hasLength(3));
        expect(fake.calls[2].model, kOptionalModel);
        await scrollToKey(
          tester,
          const Key('scan-model-used'),
          scrollable: reviewScroll,
          delta: -260,
        );
        expect(
          tester.widget<Text>(find.byKey(const Key('scan-model-used'))).data,
          'مدل استفاده‌شده: $kOptionalModel',
        );
        await scrollToKey(
          tester,
          const Key('scan-compare-card'),
          scrollable: reviewScroll,
        );
        expect(find.byKey(const Key('scan-compare-card')), findsOneWidget);
        expect(find.textContaining('اقلام: ۲ ← ۱'), findsOneWidget);
        await scrollToKey(
          tester,
          const Key('scan-item-0'),
          scrollable: reviewScroll,
        );
        expect(find.byKey(const Key('scan-item-1')), findsNothing);
        expect(store.entries, hasLength(3));
        expect(store.entries[1].id, 'scan-002');
        expect(store.entries[1].usedModel, kFallbackModel);
        expect(store.entries[2].usedModel, kOptionalModel);
        expect(store.entries[0].result!.items, hasLength(2));
      },
    );

    testWidgets(
      'the app bar history button opens the current user\'s history and nothing is auto-saved',
      (tester) async {
        final image = await writeTestImage(
          tester,
          tempDir,
          name: 'history_btn.png',
        );
        final store = FakeScanHistoryStore();
        final fake = FakeScanService();
        fake.handler = (call) async => scanOutcome(
          originalPaths: [image.path],
          requestedModel: kPrimaryModel,
          usedModel: kPrimaryModel,
          fallbackUsed: false,
        );
        final controller = await pumpProcessing(
          tester,
          fake: fake,
          store: store,
          paths: [image.path],
        );
        expect(store.entries, hasLength(1));
        final entryId = store.entries.single.id;
        expect(controller.savedDrafts, isEmpty);

        await tester.tap(find.byKey(const Key('scan-history-open')));
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 450));
        await settle(tester);
        expect(find.byType(ScanHistoryScreen), findsOneWidget);
        expect(find.byKey(Key('history-entry-$entryId')), findsOneWidget);
        expect(find.byKey(const Key('scan-review')), findsNothing);
        expect(controller.savedDrafts, isEmpty);

        await tester.tap(find.byTooltip('بازگشت'));
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 450));
        await settle(tester);
        expect(find.byKey(const Key('scan-review')), findsOneWidget);
        expect(controller.savedDrafts, isEmpty);
      },
    );

    testWidgets(
      'review, bbox sheet and inline edit sheet render without overflow at 360x800 and 393x873 in RTL',
      (tester) async {
        const sizes = <String, Size>{
          '360x800': Size(360, 800),
          '393x873': Size(393, 873),
        };
        for (final entry in sizes.entries) {
          final errors = ErrorCollector();
          final image = await writeTestImage(
            tester,
            tempDir,
            name: 'rtl_${entry.key}.png',
          );
          final store = FakeScanHistoryStore();
          final fake = FakeScanService();
          final longDescription =
              'زانویی ۹۰ درجه درزدار سنگین با شرح بسیار طولانی برای آزمون چیدمان در صفحه‌های کوچک و راست‌به‌چپ';
          final disagreed = <String, dynamic>{
            'status': 'disagreed',
            'model': kVerifierModel,
            'mismatches': [
              {
                'field': 'items.2.unit_price',
                'primary': '890000',
                'verifier': '900000',
              },
            ],
          };
          fake.handler = (call) async => scanOutcome(
            originalPaths: [image.path],
            processedPaths: [image.path],
            verification: disagreed,
            result: scanResult(
              items: [
                scanItem(
                  index: 0,
                  description: longDescription,
                  discount: 10000,
                  tax: 9000,
                ),
                scanItem(index: 1, withBbox: false, needsReview: false),
              ],
              verificationStatus: 'disagreed',
              verification: disagreed,
              confidence: 0.42,
              warnings: const [
                'هشدار طولانی آزمایشی برای بررسی چیدمان متن‌های فارسی در کارت‌های باریک صفحه‌های کوچک.',
              ],
            ),
            warnings: const [
              'هشدار طولانی آزمایشی برای بررسی چیدمان متن‌های فارسی در کارت‌های باریک صفحه‌های کوچک.',
            ],
          );
          await pumpProcessing(
            tester,
            fake: fake,
            store: store,
            paths: [image.path],
            size: entry.value,
          );
          errors.drain(tester);
          expect(
            find.byKey(const Key('scan-review')),
            findsOneWidget,
            reason: 'review should render at ${entry.key}',
          );
          final reviewScroll = scrollableOfKey(const Key('scan-review'));

          // Enlarged original + bbox.
          await scrollToKey(
            tester,
            const Key('scan-item-0'),
            scrollable: reviewScroll,
          );
          await tester.tap(find.byKey(const Key('scan-item-0')));
          await settleSheet(tester);
          errors.drain(tester);
          expect(find.byKey(const Key('scan-bbox-sheet')), findsOneWidget);
          await tester.tap(find.byKey(const Key('scan-bbox-close')));
          await settleSheet(tester);

          // Inline edit sheet.
          await scrollToKey(
            tester,
            const Key('scan-item-edit-0'),
            scrollable: reviewScroll,
          );
          await tester.tap(find.byKey(const Key('scan-item-edit-0')));
          await settleSheet(tester);
          errors.drain(tester);
          expect(find.byKey(const Key('scan-edit-sheet')), findsOneWidget);
          await tester.tap(find.byKey(const Key('scan-edit-cancel')));
          await settleSheet(tester);

          errors.expectClean('review RTL ${entry.key}');
          await tester.pumpWidget(const SizedBox.shrink());
        }
      },
    );

    testWidgets(
      'processing, cancelled and error states fit at 360x800 with enlarged text',
      (tester) async {
        final errors = ErrorCollector();
        final image = await writeTestImage(
          tester,
          tempDir,
          name: 'small_processing.png',
        );
        final store = FakeScanHistoryStore();
        final fake = FakeScanService();
        final blocker = Completer<void>();
        fake.handler = (call) async {
          call.onProgress?.call(
            const ScanProgress(
              'تحلیل صفحه ۱ از ۲ با هوش مصنوعی آنلاین',
              2,
              totalSteps: 5,
              page: 1,
              totalPages: 2,
            ),
          );
          await blocker.future;
          throw ScanException(
            'سرویس هوش مصنوعی موقتاً در دسترس نیست؛ لطفاً دوباره تلاش کنید.',
            code: 'remote_ai_failed',
          );
        };
        await pumpProcessing(
          tester,
          fake: fake,
          store: store,
          paths: [image.path, image.path],
          size: const Size(360, 800),
          textScale: 1.3,
        );
        errors.drain(tester);
        expect(find.byKey(const Key('scan-processing')), findsOneWidget);
        expect(find.byKey(const Key('scan-processing-cancel')), findsOneWidget);

        blocker.complete();
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 150));
        await settle(tester);
        errors.drain(tester);
        expect(find.byKey(const Key('scan-error')), findsOneWidget);
        expect(find.byKey(const Key('scan-retry')), findsOneWidget);
        errors.expectClean('processing/error 360x800 textScale 1.3');
      },
    );

    testWidgets(
      'processing a PDF passes maxAiPages and source to ScanService',
      (tester) async {
        final pdf = File('${tempDir.path}${Platform.pathSeparator}doc.pdf');
        pdf.writeAsBytesSync('%PDF-1.4 fake'.codeUnits);
        final fake = FakeScanService();
        final store = FakeScanHistoryStore();
        fake.handler = (call) async => scanOutcome(
          originalPaths: const [],
          processedPaths: const [],
          source: 'pdf',
          sourcePdfPath: pdf.path,
          rawText: 'متن تایپ‌شده PDF',
        );
        await pumpV4(
          tester,
          home: ScanProcessingScreen(
            paths: [pdf.path],
            source: 'pdf',
            model: kPrimaryModel,
          ),
          state: scanState(),
          overrides: [
            scanServiceProvider.overrideWithValue(fake),
            scanHistoryStoreProvider.overrideWithValue(store),
          ],
        );
        expect(fake.calls, hasLength(1));
        expect(fake.calls.single.source, 'pdf');
        expect(fake.calls.single.paths, [pdf.path]);
        expect(fake.calls.single.model, kPrimaryModel);
        expect(fake.calls.single.maxAiPages, 15);
        expect(find.byKey(const Key('scan-review')), findsOneWidget);
        expect(store.entries.single.source, 'pdf');
        expect(store.entries.single.inputPaths, [pdf.path]);
      },
    );
  });

  // -------------------------------------------------------------------------
  // Pure diff helper
  // -------------------------------------------------------------------------

  group('scan diff helper', () {
    test('reports count/total/confidence/review changes and per-row field differences', () {
      final before = scanResult(
        items: [scanItem(index: 0), scanItem(index: 1, withBbox: false)],
        extractedTotal: 6600000,
        confidence: 0.86,
      );
      final after = scanResult(
        items: [
          scanItem(
            index: 0,
            quantity: 3,
            unitPrice: 1500000,
            needsReview: false,
          ),
          scanItem(index: 1, withBbox: false, needsReview: false),
        ],
        extractedTotal: 6900000,
        confidence: 0.91,
      );
      final diff = buildScanDiff(
        before: before,
        after: after,
        beforeModel: kPrimaryModel,
        afterModel: kFallbackModel,
      );
      expect(diff.itemCountChanged, isFalse);
      expect(diff.totalChanged, isTrue);
      expect(diff.confidenceChanged, isTrue);
      expect(diff.reviewCountChanged, isTrue);
      expect(diff.beforeReviewCount, 2);
      expect(diff.afterReviewCount, 0);
      expect(diff.hasFieldChanges, isTrue);
      final labels = diff.fields
          .map((f) => '${f.rowLabel}:${f.label}')
          .toList();
      expect(labels, contains('قلم ۱:تعداد'));
      expect(labels, contains('قلم ۱:قیمت واحد'));
      expect(labels, contains('قلم ۱:جمع ردیف'));
      final price = diff.fields.firstWhere((f) => f.label == 'قیمت واحد');
      expect(price.before, '۱٬۴۶۰٬۰۰۰ تومان');
      expect(price.after, '۱٬۵۰۰٬۰۰۰ تومان');
    });

    test('identical results produce no field changes', () {
      final result = scanResult();
      final diff = buildScanDiff(before: result, after: result);
      expect(diff.fields, isEmpty);
      expect(diff.hasAnyChange, isFalse);
    });
  });
}
