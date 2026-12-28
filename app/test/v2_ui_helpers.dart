// Shared harness for `v2_screens_test.dart`: fake controller / update
// controller, a real bundle-backed model manager, a RepaintBoundary PNG
// capture helper and the MaterialApp host used by every screen test.
//
// These are flutter_tester renders, NOT emulator screenshots. See
// docs/UI_SCREEN_COVERAGE_V2.md and docs/VISUAL_REGRESSION_REPORT.md.
import 'dart:async';
import 'dart:io';
import 'dart:ui' as ui;

import 'package:azin_proforma/core/api/api_client.dart';
import 'package:azin_proforma/core/models/models.dart';
import 'package:azin_proforma/core/providers.dart';
import 'package:azin_proforma/core/services/invoice_pdf_service.dart';
import 'package:azin_proforma/core/services/model_manager.dart';
import 'package:azin_proforma/core/services/update_service.dart';
import 'package:azin_proforma/core/services/size_engine.dart';
import 'package:azin_proforma/core/state/app_controller.dart';
import 'package:azin_proforma/core/state/app_state.dart';
import 'package:azin_proforma/core/storage/token_store.dart';
import 'package:azin_proforma/core/theme/app_scroll_behavior.dart';
import 'package:azin_proforma/core/theme/app_theme.dart';
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:printing/printing.dart' show PdfRaster, PrintingInfo;
// flutter_tester has no native printing plugin; these two internal imports let
// the test install a stand-in `PrintingPlatform.instance` (see below).
// ignore: implementation_imports
import 'package:printing/src/interface.dart' show PrintingPlatform;
// ignore: implementation_imports
import 'package:printing/src/method_channel.dart' show MethodChannelPrinting;
import 'package:shared_preferences/shared_preferences.dart';

import 'helpers.dart';

/// The four required viewport sizes for the screen coverage pass (VIS-1).
/// `v2_screens_test.dart` iterates this map, so every primary screen, sheet
/// and dialog it covers is rendered at all four sizes.
const screenSizes = <String, Size>{
  '360x800': Size(360, 800),
  '393x873': Size(393, 873),
  '412x915': Size(412, 915),
  '480x960': Size(480, 960),
};

AzinApi fakeApi() => AzinApi(
  client: MockClient(
    (_) async =>
        http.Response('{"code":"not_found","message":"not_found"}', 404),
  ),
);

/// Loads the real bundled Vazirmatn font into the test engine. Mirrors the
/// loader used by the lead-owned `v2_screenshot_test.dart`.
Future<void> loadVazirmatnFont() async {
  final loader = FontLoader('Vazirmatn')
    ..addFont(rootBundle.load('assets/fonts/Vazirmatn-Regular.ttf'))
    ..addFont(rootBundle.load('assets/fonts/Vazirmatn-Medium.ttf'))
    ..addFont(rootBundle.load('assets/fonts/Vazirmatn-SemiBold.ttf'))
    ..addFont(rootBundle.load('assets/fonts/Vazirmatn-Bold.ttf'))
    ..addFont(rootBundle.load('assets/fonts/Vazirmatn-ExtraBold.ttf'));
  await loader.load();
}

/// Real [ModelManager] pointed at a throw-away directory so the bundled model
/// catalogue renders without touching the developer's real app documents.
Future<ModelManager> buildTestModelManager(
  SharedPreferences prefs,
  Directory tempDir,
) async {
  final manager = ModelManager(
    documentsDirProvider: () async => tempDir,
    supportDirProvider: () async => tempDir,
    prefs: prefs,
  );
  await manager.loadDefaults();
  return manager;
}

/// Signed-in state with the real bundled brands/catalogs plus representative
/// invoices and notifications so every screen has content to lay out.
AppState buildSignedInState({List<AppNotification>? notifications}) {
  final brands = testBrands();
  final catalogs = testCatalogs();
  final invoices = [
    sampleInvoice(
      id: 2,
      number: 'AZ-20261224-0002',
      status: 'issued',
      customer: 'شرکت تأسیسات مکانیکی پارس',
      subtotal: 2920000,
      total: 3182800,
      pdfUrl: 'https://example.test/invoices/AZ-20261224-0002.pdf',
    ),
    sampleInvoice(
      id: 1,
      number: 'AZ-20261224-0001',
      status: 'draft',
      customer: 'فروشگاه سعادت',
      subtotal: 1460000,
      total: 1460000,
    ),
  ];
  return AppState(
    booting: false,
    brands: brands,
    catalogs: catalogs,
    selectedBrand: 'iran-ettehad',
    user: const AppUser(
      id: 5,
      name: 'کاربر آزمایشی',
      mobile: '09121234567',
      role: 'azin_customer',
    ),
    invoices: invoices,
    notifications: notifications ?? sampleNotifications(),
    lastSync: DateTime(2026, 12, 24, 10),
  );
}

List<AppNotification> sampleNotifications() => [
  AppNotification(
    id: 3,
    title: 'لیست قیمت جدید ایران اتصال منتشر شد',
    body: 'لیست PL1405-02 با قیمت‌های تأییدشده در بخش قیمت‌نامه در دسترس است. قیمت‌های پیش‌فاکتورهای قبلی بدون تغییر باقی می‌مانند.',
    type: 'price_list',
    createdAt: DateTime(2026, 12, 24, 9, 30),
  ),
  AppNotification(
    id: 2,
    title: 'پیش‌فاکتور شما صادر شد',
    body: 'پیش‌فاکتور AZ-20261224-0002 با موفقیت صادر و فایل PDF آن آماده شد.',
    type: 'invoice',
    createdAt: DateTime(2026, 12, 23, 18, 5),
    readAt: DateTime(2026, 12, 23, 18, 10),
  ),
  AppNotification(
    id: 1,
    title: 'به‌روزرسانی اپلیکیشن در دسترس است',
    body: 'نسخه جدید با بهبود تشخیص ارقام و پایداری بیشتر منتشر شد.',
    type: 'update',
    createdAt: DateTime(2026, 12, 22, 12),
    readAt: DateTime(2026, 12, 22, 13),
  ),
];

/// One invoice item taken from the real bundled Iran Ettehad catalog.
const sampleItem = InvoiceItem(
  description: 'زانویی ۹۰ درجه درزدار سنگین',
  size: '6',
  spec: 'درزدار سنگین',
  quantity: 2,
  unit: 'عدد',
  unitPrice: 1460000,
  total: 2920000,
  catalogId: 'elbow90:elbow90-6',
  brandId: 'iran-ettehad',
  brandName: 'ایران اتصال',
);

Invoice sampleInvoice({
  required int id,
  required String number,
  required String status,
  required String customer,
  required int subtotal,
  required int total,
  String? pdfUrl,
}) => Invoice(
  id: id,
  number: number,
  userId: 5,
  status: status,
  brandId: 'iran-ettehad',
  brandName: 'ایران اتصال',
  priceListVersion: '1',
  customer: CustomerInfo(
    name: customer,
    phone: '09121234567',
    address: 'تهران، خیابان ولیعصر، پلاک ۱۲',
  ),
  items: const [sampleItem],
  subtotal: subtotal,
  discountValue: 0,
  discountType: 'amount',
  discountAmount: 0,
  taxPercent: 9,
  taxAmount: status == 'draft' ? 0 : (total - subtotal),
  shipping: 0,
  total: total,
  validUntil: DateTime(2027, 1, 5),
  createdAt: DateTime(2026, 12, 24, 10),
  updatedAt: DateTime(2026, 12, 24, 10),
  revision: 1,
  rootInvoiceId: id,
  isCurrent: true,
  pdfUrl: pdfUrl ?? '',
);

/// An initial editor draft: a saved draft with one catalog item and a full
/// buyer block so the layout is exercised with realistic content.
InvoiceDraft sampleDraft() => InvoiceDraft(
  id: 1,
  number: 'AZ-20261224-0001',
  status: 'draft',
  brandId: 'iran-ettehad',
  brandName: 'ایران اتصال',
  priceListVersion: '1',
  customer: const CustomerInfo(
    name: 'فروشگاه سعادت',
    phone: '09121234567',
    address: 'تهران، خیابان ولیعصر، پلاک ۱۲',
  ),
  items: const [sampleItem],
  taxPercent: 9,
  validUntil: DateTime(2027, 1, 5),
  notes: 'تحویل درب کارگاه؛ اعتبار قیمت تا تاریخ درج‌شده است.',
);

/// [AppController] fake used by every screen test. Network-backed methods are
/// overridden so the real widget tree never waits on an HTTP call.
class FakeAppController extends AppController {
  FakeAppController(this._initial, SharedPreferences prefs)
    : super(
        api: fakeApi(),
        prefs: prefs,
        tokenStore: MemoryTokenStore('screenshot-token'),
      ) {
    // Screens pumped directly (not via RootGate) never call init(), so the
    // initial state must be in place from construction.
    state = _initial;
  }

  final AppState _initial;
  int leadSubmissions = 0;
  final List<Map<String, Object?>> reportSubmissions = <Map<String, Object?>>[];
  final List<CustomSize> customSizeSubmissions = <CustomSize>[];
  Object? submitReportError;

  void setState(AppState next) => state = next;

  @override
  Future<void> init() async {
    state = _initial;
  }

  @override
  Future<Catalog?> ensureCatalog(String slug, {bool force = false}) async =>
      state.catalogs[slug];

  @override
  Future<void> loadCatalogsForComparison() async {}

  @override
  Future<void> refreshNotifications() async {}

  @override
  Future<void> refreshInvoices() async {}

  @override
  Future<void> markNotificationRead(int id) async {
    final index = state.notifications.indexWhere((item) => item.id == id);
    if (index < 0 || state.notifications[index].isRead) return;
    final updated = [...state.notifications];
    final current = updated[index];
    updated[index] = AppNotification(
      id: current.id,
      title: current.title,
      body: current.body,
      type: current.type,
      readAt: DateTime(2026, 12, 24, 10, 30),
      createdAt: current.createdAt,
    );
    state = state.copyWith(notifications: updated);
  }

  @override
  Future<LeadResult> submitLead(LeadDraft draft) async {
    leadSubmissions += 1;
    return const LeadResult(
      id: 7,
      status: 'pending',
      message: 'درخواست شما ثبت شد؛ همکاران ما پس از بررسی ارتباط می‌گیرند.',
    );
  }

  @override
  Future<int> submitReport({
    required String errorType,
    required String description,
    String page = '',
    String expected = '',
    Map<String, dynamic>? technical,
    Object? ocrOutput,
    List<int>? imageBytes,
    String? imageFilename,
    String? imageMime,
    bool consentToDataset = false,
  }) async {
    if (submitReportError != null) throw submitReportError!;
    reportSubmissions.add(<String, Object?>{
      'error_type': errorType,
      'description': description,
      'page': page,
      'expected': expected,
      'technical': technical,
      'ocr_output': ocrOutput,
      'image_bytes': imageBytes?.length ?? 0,
      'image_name': imageFilename,
      'image_mime': imageMime,
      'consent': consentToDataset,
    });
    return 42;
  }

  @override
  Future<int> submitCustomSize(CustomSize customSize) async {
    customSizeSubmissions.add(customSize);
    return 99;
  }
}

/// Deterministic update state so the update sheet renders the "new version
/// available" layout without a server manifest. No download is triggered.
FakeUpdateController buildUpdateController() => FakeUpdateController(
  UpdateUiState(
    status: UpdateStatus(
      currentVersion: '1.0.0',
      currentBuild: 2,
      available: true,
      latest: UpdateInfo(
        version: '1.1.0',
        buildNumber: 3,
        apkUrl: 'https://example.test/azin-1.1.0.apk',
        sha256: 'a' * 64,
        size: 24500000,
        changelog: const [
          'بهبود تشخیص ارقام و مبالغ در OCR فارسی',
          'پایدارتر شدن دانلود فایل‌های بزرگ',
          'اصلاح چند مورد چیدمان در صفحه‌های کوچک',
        ],
        publishedAt: DateTime(2026, 12, 20),
      ),
    ),
  ),
);

class FakeUpdateController extends UpdateController {
  FakeUpdateController(UpdateUiState initial)
    : super(UpdateService(api: fakeApi())) {
    state = initial;
  }

  @override
  Future<void> check({bool silent = false}) async {}

  @override
  Future<void> downloadAndInstall() async {}

  @override
  void cancelDownload() {}

  @override
  void dismiss() => state = state.copyWith(dismissed: true);
}

/// Pumps [home] inside the same MaterialApp configuration as the real app
/// (dark theme, fa_IR locale, clamped text scale, RTL) under a root
/// [RepaintBoundary] keyed `shot-boundary` so overlays/sheets are captured too.
Future<FakeAppController> pumpScreen(
  WidgetTester tester, {
  required Size size,
  required Widget home,
  AppState? state,
  double textScale = 1.0,
  ModelManager? modelManager,
  UpdateController? updateController,
  InvoicePdfService? pdfService,
  List<Override> overrides = const [],
}) async {
  tester.view.devicePixelRatio = 1.0;
  tester.view.physicalSize = size;
  addTearDown(tester.view.reset);
  SharedPreferences.setMockInitialValues({});
  final prefs = await SharedPreferences.getInstance();
  final controller = FakeAppController(state ?? buildSignedInState(), prefs);
  await tester.pumpWidget(
    ProviderScope(
      overrides: [
        sharedPreferencesProvider.overrideWithValue(prefs),
        apiClientProvider.overrideWithValue(fakeApi()),
        appControllerProvider.overrideWith((ref) => controller),
        if (modelManager != null)
          modelManagerProvider.overrideWith((ref) => modelManager),
        if (updateController != null)
          updateControllerProvider.overrideWith((ref) => updateController),
        if (pdfService != null)
          invoicePdfServiceProvider.overrideWithValue(pdfService),
        ...overrides,
      ],
      child: RepaintBoundary(
        key: const Key('shot-boundary'),
        child: MaterialApp(
          debugShowCheckedModeBanner: false,
          scrollBehavior: const AzinScrollBehavior(),
          theme: AppTheme.dark(),
          darkTheme: AppTheme.dark(),
          themeMode: ThemeMode.dark,
          locale: const Locale('fa', 'IR'),
          supportedLocales: const [Locale('fa', 'IR'), Locale('en', 'US')],
          localizationsDelegates: const [
            GlobalMaterialLocalizations.delegate,
            GlobalWidgetsLocalizations.delegate,
            GlobalCupertinoLocalizations.delegate,
          ],
          builder: (context, child) => MediaQuery(
            data: MediaQuery.of(context)
                .copyWith(textScaler: TextScaler.linear(textScale)),
            child: Directionality(
              textDirection: TextDirection.rtl,
              child: child ?? const SizedBox.shrink(),
            ),
          ),
          home: home,
        ),
      ),
    ),
  );
  await settle(tester);
  return controller;
}

/// A few frames plus a short real-time slice, enough for post-frame callbacks,
/// route/sheet transitions and image decoding without waiting on the infinite
/// shimmer animation of [SkeletonBox].
Future<void> settle(WidgetTester tester) async {
  await tester.pump();
  await tester.pump(const Duration(milliseconds: 350));
  await tester.pump(const Duration(milliseconds: 100));
}

/// Writes the root RepaintBoundary to `../docs/screenshots/<name>.png` at the
/// same 1.5x pixel ratio as the lead-owned screenshot set.
Future<void> capturePng(WidgetTester tester, String name) async {
  final boundary = tester.renderObject<RenderRepaintBoundary>(
    find.byKey(const Key('shot-boundary')),
  );
  await tester.runAsync(() async {
    final image = await boundary.toImage(pixelRatio: 1.5);
    final data = await image.toByteData(format: ui.ImageByteFormat.png);
    final dir = Directory('../docs/screenshots');
    if (!dir.existsSync()) dir.createSync(recursive: true);
    File('${dir.path}/$name.png').writeAsBytesSync(data!.buffer.asUint8List());
  });
}

/// A minimal host page that opens a modal sheet after its first frame. Used
/// for `showScanSheet` and `showUpdateSheet`, which need a [WidgetRef].
class SheetHost extends ConsumerStatefulWidget {
  const SheetHost({super.key, required this.opener});

  final void Function(BuildContext context, WidgetRef ref) opener;

  @override
  ConsumerState<SheetHost> createState() => _SheetHostState();
}

class _SheetHostState extends ConsumerState<SheetHost> {
  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) widget.opener(context, ref);
    });
  }

  @override
  Widget build(BuildContext context) {
    return const Scaffold(
      backgroundColor: Color(0xFF06142E),
      body: SizedBox.expand(),
    );
  }
}

/// Collects pending Flutter errors (RenderFlex overflow, etc.) as short
/// single-line strings. `tester.takeException()` only retains the first error
/// per pump, so tests drain after every interaction and fail with the list.
class ErrorCollector {
  final List<String> errors = [];

  void drain(WidgetTester tester) {
    final error = tester.takeException();
    if (error != null) {
      errors.add(error.toString().split('\n').first.trim());
    }
  }

  void expectClean(String label) {
    if (errors.isNotEmpty) {
      fail('UI exceptions [$label]: ${errors.join(' || ')}');
    }
  }
}

// ---------------------------------------------------------------------------
// Fake printing platform for the PdfPreview area of InvoicePreviewScreen.
//
// `printing`'s PdfPreview calls the platform channel for `printingInfo` and
// rasterizes pages through `Printing.raster`. Neither exists in
// flutter_tester, so this fake answers with one blank A4 raster. It lets the
// preview screen's own chrome, totals and actions render for visual review;
// it does NOT verify PDF rasterization (see docs/UI_SCREEN_COVERAGE_V2.md).
// ---------------------------------------------------------------------------

/// One blank white A4 page (595x842 RGBA) used as a stand-in for the native
/// PDF rasterizer in widget tests only.
PdfRaster blankA4Raster() {
  const width = 595;
  const height = 842;
  final pixels = Uint8List(width * height * 4)
    ..fillRange(0, width * height * 4, 0xFF);
  return PdfRaster(width, height, pixels);
}

/// Stand-in printing platform: reports raster support and yields a single
/// blank page. Counts raster requests so tests can assert the plugin area was
/// really exercised instead of silently skipped.
class FakePrintingPlatform extends MethodChannelPrinting {
  int rasterCalls = 0;
  int infoCalls = 0;

  @override
  Future<PrintingInfo> info() async {
    infoCalls += 1;
    return const PrintingInfo(canRaster: true);
  }

  @override
  Stream<PdfRaster> raster(Uint8List document, List<int>? pages, double dpi) {
    rasterCalls += 1;
    return Stream<PdfRaster>.value(blankA4Raster());
  }
}

/// Installs [FakePrintingPlatform] as the printing plugin for this test file
/// and returns it. Call from `setUpAll`; each test file runs in its own
/// isolate, so this never affects other suites.
FakePrintingPlatform installFakePrinting() {
  final fake = FakePrintingPlatform();
  PrintingPlatform.instance = fake;
  return fake;
}
