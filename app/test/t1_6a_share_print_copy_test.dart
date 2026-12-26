// T1.6a — independent verification of the share / print / copy actions on the
// invoice preview screen.
//
// These tests drive the REAL `InvoicePreviewScreen` and assert on the real
// plugin boundaries (SharePlatform, PrintingPlatform, Clipboard channel). The
// native share sheet, printer dialog and WhatsApp hand-off themselves are NOT
// exercised here: they need a device (B-004) and are recorded as NOT TESTED.
//
// What IS verified: the screen reaches the correct platform call with the
// correct payload, and every failure/fallback branch produces the documented
// user-visible result.
import 'dart:io';

import 'package:azin_proforma/core/api/api_client.dart';
import 'package:azin_proforma/core/models/models.dart';
import 'package:azin_proforma/core/providers.dart';
import 'package:azin_proforma/core/services/invoice_pdf_service.dart';
import 'package:azin_proforma/core/utils/formatters.dart';
import 'package:azin_proforma/features/invoices/invoice_preview_screen.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:pdf/pdf.dart';
import 'package:printing/printing.dart';
import 'package:printing/src/interface.dart';
import 'package:printing/src/method_channel.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:share_plus_platform_interface/share_plus_platform_interface.dart';

import 'pdf_fixtures.dart';
import 'helpers.dart';
import 'v2_ui_helpers.dart';

// ---------------------------------------------------------------------------
// Fakes at the plugin boundaries
// ---------------------------------------------------------------------------

/// Records what the screen handed to the OS share sheet.
class FakeSharePlatform extends SharePlatform {
  final List<ShareParams> calls = <ShareParams>[];
  int attempts = 0;
  Object? throwOnShare;

  @override
  Future<ShareResult> share(ShareParams params) async {
    attempts += 1;
    if (throwOnShare != null) throw throwOnShare!;
    calls.add(params);
    return const ShareResult(
      'com.example.share.target',
      ShareResultStatus.success,
    );
  }
}

/// Counts `layoutPdf` and captures the bytes the screen would print.
class FakePrintPlatform extends FakePrintingPlatform {
  int layoutCalls = 0;
  String? layoutName;
  Uint8List? printedBytes;

  @override
  Future<bool> layoutPdf(
    Printer? printer,
    LayoutCallback onLayout,
    String name,
    PdfPageFormat format,
    bool dynamicLayout,
    bool usePrinterSettings,
    OutputType outputType,
    bool forceCustomPrintPaper,
    bool windowsModernDialog,
    PrinterPaper? paper,
  ) async {
    layoutCalls += 1;
    layoutName = name;
    printedBytes = await onLayout(format);
    return true;
  }
}

/// Never produces a PDF; used for the "PDF not ready" branch.
class BrokenPdfService extends InvoicePdfService {
  BrokenPdfService()
    : super(tempDirProvider: () async => throw StateError('no dir'));

  @override
  Future<File> save(
    Invoice invoice, {
    Brand? brand,
    Catalog? catalog,
    Uint8List? logoBytes,
  }) => throw StateError('pdf build failed');
}

/// Real controller fake plus the two network-backed methods the preview calls.
class RecordingAppController extends FakeAppController {
  RecordingAppController(super.initial, super.prefs);

  int uploads = 0;
  int historyFetches = 0;
  List<Invoice> history = const <Invoice>[];
  Object? historyError;

  @override
  Future<Invoice> uploadInvoicePdf(int id, List<int> bytes) async {
    uploads += 1;
    return state.invoices.firstWhere((item) => item.id == id);
  }

  @override
  Future<List<Invoice>> fetchInvoiceHistory(int id) async {
    historyFetches += 1;
    if (historyError != null) throw historyError!;
    return history;
  }
}

// ---------------------------------------------------------------------------
// Clipboard recorder (system channel)
// ---------------------------------------------------------------------------

class ClipboardRecorder {
  final List<String> writes = <String>[];

  Future<Object?> onCall(MethodCall call) async {
    if (call.method == 'Clipboard.setData') {
      writes.add((call.arguments as Map)['text'] as String);
    }
    if (call.method == 'Clipboard.getData') {
      return <String, Object?>{'text': writes.isEmpty ? '' : writes.last};
    }
    return null;
  }
}

// ---------------------------------------------------------------------------
// Test fixture
// ---------------------------------------------------------------------------

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  final testBinding = TestDefaultBinaryMessengerBinding.instance;
  late Directory tempRoot;
  late FakeSharePlatform share;
  late FakePrintPlatform print;
  late ClipboardRecorder clipboard;
  late RecordingAppController controller;

  const size = Size(412, 915);

  // `SharePlus.instance` is a `static final` that captures `SharePlatform.instance`
  // on FIRST access. The fake must therefore be installed once, before any test
  // touches the share path, and reused; re-assigning `SharePlatform.instance`
  // per test has no effect on the already-captured singleton.
  setUpAll(() async {
    await loadVazirmatnFont();
    share = FakeSharePlatform();
    SharePlatform.instance = share;
  });

  setUp(() async {
    // Must precede any `SharedPreferences.getInstance()`: the real plugin
    // channel never answers under flutter_tester.
    SharedPreferences.setMockInitialValues({});
    tempRoot = await Directory.systemTemp.createTemp('t1_6a_');
    share
      ..calls.clear()
      ..attempts = 0
      ..throwOnShare = null;
    print = FakePrintPlatform();
    PrintingPlatform.instance = print;
    clipboard = ClipboardRecorder();
  });

  tearDown(() async {
    PrintingPlatform.instance = MethodChannelPrinting();
    testBinding.defaultBinaryMessenger.setMockMethodCallHandler(
      SystemChannels.platform,
      null,
    );
    // PdfPreview can still hold an open handle on the generated PDF for a
    // moment after the frame ends (Windows errno 32); deletion of the
    // throwaway temp dir is retried, then best-effort.
    if (tempRoot.existsSync()) {
      for (var attempt = 0; attempt < 3; attempt += 1) {
        try {
          await tempRoot.delete(recursive: true);
          break;
        } on FileSystemException catch (_) {
          await Future<void>.delayed(const Duration(milliseconds: 150));
          if (attempt == 2) {
            try {
              tempRoot.deleteSync(recursive: true);
            } on FileSystemException {
              // Left for the OS to clean up in %TEMP%; not a test failure.
            }
          }
        }
      }
    }
  });

  /// Issued invoice with a non-empty `pdfUrl` so the screen does not try to
  /// upload the PDF in its post-frame hook (`_uploadPdf` requires id>0 and an
  /// empty pdf_url).
  Invoice issuedInvoice() => normalInvoice().copyWith(
    pdfUrl: 'https://example.test/invoices/AZ-20261224-0012.pdf',
  );

  Future<RecordingAppController> pumpPreview(
    WidgetTester tester, {
    required Invoice invoice,
    String? localPdfPath,
    InvoicePdfService? pdfService,
  }) async {
    final prefs = await SharedPreferences.getInstance();
    controller = RecordingAppController(buildSignedInState(), prefs);
    await pumpScreen(
      tester,
      size: size,
      home: InvoicePreviewScreen(invoice: invoice, localPdfPath: localPdfPath),
      // Never let the screen fall through to path_provider's platform channel
      // (which never answers under flutter_tester).
      pdfService:
          pdfService ??
          InvoicePdfService(tempDirProvider: () async => tempRoot),
      overrides: [appControllerProvider.overrideWith((ref) => controller)],
    );
    return controller;
  }

  /// Lets the post-frame `_preparePdf` + fake raster stream settle.
  Future<void> settlePdf(WidgetTester tester) async {
    await tester.pump();
    await tester.runAsync(
      () => Future<void>.delayed(const Duration(milliseconds: 300)),
    );
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 400));
  }

  /// Bounded settle: a few frames plus a real-time slice for the awaited
  /// plugin futures and the snackbar/route transitions. Never uses
  /// `pumpAndSettle`, which never settles on the PdfPreview loading spinner.
  Future<void> settleFrames(WidgetTester tester) async {
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 400));
    await tester.runAsync(
      () => Future<void>.delayed(const Duration(milliseconds: 150)),
    );
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 100));
  }

  /// Opens the "more actions" popup and taps [entry].
  Future<void> chooseFromMoreMenu(WidgetTester tester, String entry) async {
    await tester.tap(find.byTooltip('اقدامات بیشتر'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 400));
    await tester.tap(find.text(entry).last);
    await settleFrames(tester);
  }

  String expectedShareText(
    Invoice invoice, {
    String brand = 'آذین نیو پایپ ایران',
  }) {
    return <String>[
      'پیش‌فاکتور ${invoice.number}',
      'خریدار: ${invoice.customer.name.trim()}',
      'مبلغ قابل پرداخت: ${formatNumber(invoice.total)} تومان',
      'اعتبار تا: ${formatJalali(invoice.validUntil)}',
      'دریافت PDF: ${invoice.pdfUrl.trim()}',
      '— $brand',
    ].join('\n');
  }

  // -------------------------------------------------------------------------
  // 1. Menu → "copy summary text" writes the full share text to the clipboard
  // -------------------------------------------------------------------------
  testWidgets('more-menu "copy summary text" writes the share text', (
    tester,
  ) async {
    testBinding.defaultBinaryMessenger.setMockMethodCallHandler(
      SystemChannels.platform,
      clipboard.onCall,
    );
    final invoice = issuedInvoice();
    await pumpPreview(tester, invoice: invoice);
    await settlePdf(tester);
    await chooseFromMoreMenu(tester, 'کپی متن خلاصه');

    expect(clipboard.writes, hasLength(1));
    expect(clipboard.writes.single, expectedShareText(invoice));
    expect(find.text('متن پیش‌فاکتور کپی شد.'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  // -------------------------------------------------------------------------
  // 2. Bottom share button with NO file → clipboard fallback + success snack
  // -------------------------------------------------------------------------
  testWidgets('share without a PDF file falls back to the clipboard', (
    tester,
  ) async {
    testBinding.defaultBinaryMessenger.setMockMethodCallHandler(
      SystemChannels.platform,
      clipboard.onCall,
    );
    final invoice = issuedInvoice();
    await pumpPreview(tester, invoice: invoice, pdfService: BrokenPdfService());
    await settlePdf(tester);
    expect(
      find.text('ساخت فایل PDF ممکن نشد. لطفاً دوباره تلاش کنید.'),
      findsOneWidget,
    );

    await tester.tap(find.byKey(const Key('preview-share')));
    await settleFrames(tester);

    expect(
      share.calls,
      isEmpty,
      reason: 'no file → must not open the share sheet',
    );
    expect(clipboard.writes, hasLength(1));
    expect(clipboard.writes.single, expectedShareText(invoice));
    expect(find.text('متن پیش‌فاکتور کپی شد.'), findsOneWidget);
  });

  // -------------------------------------------------------------------------
  // 3. Bottom share button WITH a real file → share sheet with the PDF + text
  // -------------------------------------------------------------------------
  testWidgets('share with a PDF file opens the share sheet with the file', (
    tester,
  ) async {
    testBinding.defaultBinaryMessenger.setMockMethodCallHandler(
      SystemChannels.platform,
      clipboard.onCall,
    );
    final invoice = issuedInvoice();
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

    await pumpPreview(
      tester,
      invoice: invoice,
      localPdfPath: file.path,
      pdfService: svc,
    );
    await settlePdf(tester);

    await tester.tap(find.byKey(const Key('preview-share')));
    await settleFrames(tester);

    expect(share.calls, hasLength(1));
    final params = share.calls.single;
    expect(params.files, hasLength(1));
    expect(params.files!.single.path, file.path);
    expect(params.files!.single.mimeType, 'application/pdf');
    expect(params.subject, 'پیش‌فاکتور ${invoice.number}');
    expect(params.text, expectedShareText(invoice));
    expect(
      clipboard.writes,
      isEmpty,
      reason: 'share sheet succeeded → no fallback copy',
    );
    expect(find.text('متن پیش‌فاکتور کپی شد.'), findsNothing);
  });

  // -------------------------------------------------------------------------
  // 4. Share sheet throws → clipboard fallback + error snack
  // -------------------------------------------------------------------------
  testWidgets('share sheet failure falls back to the clipboard', (
    tester,
  ) async {
    testBinding.defaultBinaryMessenger.setMockMethodCallHandler(
      SystemChannels.platform,
      clipboard.onCall,
    );
    final invoice = issuedInvoice();
    final svc = InvoicePdfService(tempDirProvider: () async => tempRoot);
    final file = await tester.runAsync(
      () => svc.save(
        invoice,
        brand: testBrands().first,
        catalog: testCatalogs()['iran-ettehad'],
      ),
    );
    expect(file, isNotNull);

    share.throwOnShare = PlatformException(code: 'share_failed');
    await pumpPreview(
      tester,
      invoice: invoice,
      localPdfPath: file!.path,
      pdfService: svc,
    );
    await settlePdf(tester);

    await tester.tap(find.byKey(const Key('preview-share')));
    await settleFrames(tester);

    expect(
      share.calls,
      isEmpty,
      reason: 'the throwing call must not be recorded',
    );
    expect(share.attempts, 1, reason: 'the share sheet was tried exactly once');
    expect(clipboard.writes, hasLength(1));
    expect(clipboard.writes.single, expectedShareText(invoice));
    // B-019 (fixed, decision D-020): after a share-sheet failure the user must
    // see the error notice that says the text was copied — the plain success
    // snack must NOT replace it (showAppSnack hides the current snack).
    expect(
      find.text('اشتراک‌گذاری فایل ممکن نشد؛ متن پیش‌فاکتور کپی شد.'),
      findsOneWidget,
      reason: 'B-019: the share-failure notice must stay visible',
    );
    expect(
      find.text('متن پیش‌فاکتور کپی شد.'),
      findsNothing,
      reason: 'B-019: the success snack must not replace the error snack',
    );
  });

  // -------------------------------------------------------------------------
  // 5. Print WITH a file → layoutPdf called with the file's bytes and name
  // -------------------------------------------------------------------------
  testWidgets('print with a PDF file sends the real bytes to layoutPdf', (
    tester,
  ) async {
    final invoice = issuedInvoice();
    final svc = InvoicePdfService(tempDirProvider: () async => tempRoot);
    final file = await tester.runAsync(
      () => svc.save(
        invoice,
        brand: testBrands().first,
        catalog: testCatalogs()['iran-ettehad'],
      ),
    );
    expect(file, isNotNull);
    final bytes = File(file!.path).readAsBytesSync();
    expect(
      bytes.sublist(0, 5),
      '%PDF-'.codeUnits,
      reason: 'must be a real PDF',
    );

    await pumpPreview(
      tester,
      invoice: invoice,
      localPdfPath: file.path,
      pdfService: svc,
    );
    await settlePdf(tester);

    await tester.tap(find.text('چاپ'));
    await settleFrames(tester);

    expect(print.layoutCalls, 1);
    expect(print.layoutName, 'pishfactor-${invoice.number}.pdf');
    expect(print.printedBytes, hasLength(bytes.length));
    expect(print.printedBytes, equals(bytes));
    expect(find.text('فایل PDF آماده نیست.'), findsNothing);
  });

  // -------------------------------------------------------------------------
  // 6. Print when the PDF service cannot produce a file → "PDF not ready"
  // -------------------------------------------------------------------------
  testWidgets('print without a PDF file shows "PDF not ready"', (tester) async {
    final invoice = issuedInvoice();
    await pumpPreview(tester, invoice: invoice, pdfService: BrokenPdfService());
    await settlePdf(tester);
    expect(
      find.text('ساخت فایل PDF ممکن نشد. لطفاً دوباره تلاش کنید.'),
      findsOneWidget,
    );

    // The error card pushes the action tiles down; scroll the tile into view.
    await tester.ensureVisible(find.text('چاپ'));
    await tester.pump();
    await tester.tap(find.text('چاپ'));
    await settleFrames(tester);

    expect(print.layoutCalls, 0);
    expect(find.text('فایل PDF آماده نیست.'), findsOneWidget);
    expect(share.calls, isEmpty);
  });

  // -------------------------------------------------------------------------
  // T1.6b — 7. "Version history" fetches the chain and lists it newest-first
  // -------------------------------------------------------------------------
  testWidgets('history menu opens the revision sheet newest-first', (
    tester,
  ) async {
    final invoice = issuedInvoice();
    await pumpPreview(tester, invoice: invoice);
    await settlePdf(tester);
    final older = assembleInvoice(
      id: 12,
      number: 'AZ-20261224-0012',
      revision: 1,
      isCurrent: false,
      items: normalItems().sublist(0, 2),
    );
    final current = assembleInvoice(
      id: 15,
      number: 'AZ-20261224-0012-R2',
      revision: 2,
      isCurrent: true,
      items: normalItems(),
      discountValue: 500000,
      shipping: 250000,
      taxPercent: 9,
    );
    controller.history = <Invoice>[older, current];

    await chooseFromMoreMenu(tester, 'تاریخچه نسخه‌ها');

    expect(controller.historyFetches, 1);
    expect(find.text('تاریخچه نسخه‌های سند'), findsOneWidget);
    // Scope to the sheet: the preview header also shows the document number.
    final inSheet = find.byType(BottomSheet);
    // Newest first: R2 (current) above R1.
    final r2 = tester
        .getTopLeft(
          find.descendant(
            of: inSheet,
            matching: find.text('AZ-20261224-0012-R2'),
          ),
        )
        .dy;
    final r1 = tester
        .getTopLeft(
          find.descendant(of: inSheet, matching: find.text('AZ-20261224-0012')),
        )
        .dy;
    expect(r2, lessThan(r1));
    expect(
      find.textContaining(
        'نسخه ۲ • صادرشده • ${formatNumber(current.total)} تومان • نسخه جاری',
      ),
      findsOneWidget,
    );
    expect(
      find.textContaining(
        'نسخه ۱ • صادرشده • ${formatNumber(older.total)} تومان',
      ),
      findsOneWidget,
    );
    expect(tester.takeException(), isNull);
  });

  // -------------------------------------------------------------------------
  // T1.6b — 8. History API failure → error snack, no sheet
  // -------------------------------------------------------------------------
  testWidgets('history API failure shows the error snack and no sheet', (
    tester,
  ) async {
    final invoice = issuedInvoice();
    await pumpPreview(tester, invoice: invoice);
    await settlePdf(tester);
    controller.historyError = ApiException(
      'server_error',
      'سرویس در دسترس نیست',
      statusCode: 500,
    );

    await chooseFromMoreMenu(tester, 'تاریخچه نسخه‌ها');

    expect(controller.historyFetches, 1);
    expect(find.text('تاریخچه نسخه‌های سند'), findsNothing);
    expect(find.text('سرویس در دسترس نیست'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  // -------------------------------------------------------------------------
  // T1.6b — 9. Tap an older revision → read-only preview (D-021)
  // -------------------------------------------------------------------------
  testWidgets('tapping an older revision opens it read-only', (tester) async {
    final invoice = issuedInvoice();
    await pumpPreview(tester, invoice: invoice);
    await settlePdf(tester);
    final older = assembleInvoice(
      id: 11,
      number: 'AZ-20261223-0011',
      revision: 1,
      isCurrent: false,
      items: normalItems().sublist(0, 2),
    );
    final current = assembleInvoice(
      id: 15,
      number: 'AZ-20261224-0012-R2',
      revision: 2,
      isCurrent: true,
      items: normalItems(),
    );
    controller.history = <Invoice>[older, current];

    await chooseFromMoreMenu(tester, 'تاریخچه نسخه‌ها');
    expect(find.text('تاریخچه نسخه‌های سند'), findsOneWidget);

    await tester.tap(find.byKey(const Key('history-item-11')));
    await settleFrames(tester);

    // Sheet closed, the historical revision is on screen with its own number.
    expect(find.text('تاریخچه نسخه‌های سند'), findsNothing);
    expect(
      find.text('AZ-20261223-0011'),
      findsWidgets,
      reason: 'the tapped revision must be the one shown',
    );
    // The read-only banner sits at the very bottom of the body ListView (below
    // the 480 px PDF box), so at the test surface it is not built yet. Bring it
    // into view first — a lazy ListView builds items on demand while scrolling.
    await tester.dragUntilVisible(
      find.byKey(const Key('history-readonly-banner')),
      find.byType(ListView),
      const Offset(0, -220),
    );
    await settleFrames(tester);
    expect(
      find.byKey(const Key('history-readonly-banner')),
      findsOneWidget,
      reason: 'history revisions open in view-only mode',
    );
    // No edit / revise / copy / delete / more actions on a historical revision.
    expect(find.byKey(const Key('preview-edit')), findsNothing);
    expect(find.text('ایجاد نسخه اصلاحی'), findsNothing);
    expect(find.text('کپی و صدور جدید'), findsNothing);
    expect(find.byTooltip('اقدامات بیشتر'), findsNothing);
    expect(tester.takeException(), isNull);
  });

  // -------------------------------------------------------------------------
  // T1.6b — 10. Tap the current revision → sheet closes, no navigation
  // -------------------------------------------------------------------------
  testWidgets('tapping the current revision only closes the sheet', (
    tester,
  ) async {
    final current = assembleInvoice(
      id: 15,
      number: 'AZ-20261224-0012-R2',
      revision: 2,
      isCurrent: true,
      items: normalItems(),
      discountValue: 500000,
      shipping: 250000,
      taxPercent: 9,
    ).copyWith(pdfUrl: 'https://example.test/invoices/AZ-20261224-0012-R2.pdf');
    await pumpPreview(tester, invoice: current);
    await settlePdf(tester);
    final older = assembleInvoice(
      id: 11,
      number: 'AZ-20261223-0011',
      revision: 1,
      isCurrent: false,
      items: normalItems().sublist(0, 2),
    );
    controller.history = <Invoice>[older, current];

    await chooseFromMoreMenu(tester, 'تاریخچه نسخه‌ها');
    await tester.tap(find.byKey(const Key('history-item-15')));
    await settleFrames(tester);

    expect(find.text('تاریخچه نسخه‌های سند'), findsNothing);
    // The original editable preview stays on screen (its appbar "more" menu is
    // hidden in read-only mode), before we scroll anywhere.
    expect(find.byTooltip('اقدامات بیشتر'), findsOneWidget);
    expect(find.text('AZ-20261224-0012-R2'), findsWidgets);
    // The edit/revise buttons sit below the fold of the body ListView; scroll
    // there first so the assertion proves the editable screen is really shown
    // (in read-only mode this branch is never built at all). Scrolling removes
    // the top-of-list header text from the lazy list, so the number/text
    // assertions above must happen BEFORE this drag.
    await tester.dragUntilVisible(
      find.byKey(const Key('preview-edit')),
      find.byType(ListView),
      const Offset(0, -220),
    );
    await settleFrames(tester);
    expect(
      find.byKey(const Key('preview-edit')),
      findsOneWidget,
      reason: 'tapping the current revision must not open a read-only copy',
    );
    expect(find.byKey(const Key('history-readonly-banner')), findsNothing);
    expect(tester.takeException(), isNull);
  });
}
