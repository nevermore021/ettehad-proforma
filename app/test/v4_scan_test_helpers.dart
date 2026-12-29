// Shared fixtures, fakes and the widget-test host for the V4 scan UI tests.
//
// No network and no real history I/O: ScanService and ScanHistoryStore are
// replaced by in-memory fakes so widget tests stay deterministic. Only the
// test images live in a temporary directory (and are cleaned up by the tests).
import 'dart:io';
import 'dart:ui' as ui;

import 'package:azin_proforma/core/models/models.dart';
import 'package:azin_proforma/core/providers.dart';
import 'package:azin_proforma/core/services/ai_service.dart';
import 'package:azin_proforma/core/services/invoice_parser.dart';
import 'package:azin_proforma/core/services/model_manager.dart';
import 'package:azin_proforma/core/services/ocr_service.dart';
import 'package:azin_proforma/core/services/pdf_import_service.dart';
import 'package:azin_proforma/core/services/scan_history_store.dart';
import 'package:azin_proforma/core/services/scan_service.dart';
import 'package:azin_proforma/core/state/app_state.dart';
import 'package:azin_proforma/core/theme/app_scroll_behavior.dart';
import 'package:azin_proforma/core/theme/app_theme.dart';
import 'package:flutter/material.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'v2_ui_helpers.dart';

const kPrimaryModel = 'deepseek-v4.1-flash';
const kFallbackModel = 'gemini-4-argon';
const kVerifierModel = 'glm-5.4';
const kOptionalModel = 'qwen3.8-max';

const kScanModels = <RemoteAiModelInfo>[
  RemoteAiModelInfo(
    id: kPrimaryModel,
    label: 'DeepSeek V4.1 Flash',
    role: 'primary',
    provider: 'opencode_go',
  ),
  RemoteAiModelInfo(
    id: kFallbackModel,
    label: 'Gemini 4 Argon',
    role: 'fallback',
    provider: 'opencode_go',
  ),
  RemoteAiModelInfo(
    id: kVerifierModel,
    label: 'GLM 5.4',
    role: 'verifier',
    provider: 'opencode_go',
  ),
  RemoteAiModelInfo(
    id: kOptionalModel,
    label: 'Qwen 3.8 Max',
    role: 'optional',
    provider: 'opencode_go',
  ),
];

RemoteAiInfo scanRemoteAi({
  bool enabled = true,
  String model = kPrimaryModel,
  List<RemoteAiModelInfo> models = kScanModels,
}) => RemoteAiInfo(
  enabled: enabled,
  provider: 'opencode_go',
  model: model,
  models: models,
  fallbackModels: const [kFallbackModel],
  verifierModel: kVerifierModel,
  verifyThreshold: 0.85,
  maxAttempts: 4,
  maxAiPages: 15,
);

AppState scanState({RemoteAiInfo? remoteAi}) {
  final base = buildSignedInState();
  return base.copyWith(
    config: AppConfig(
      models: ModelsConfig(remoteAi: remoteAi ?? scanRemoteAi()),
    ),
  );
}

InvoiceItem scanItem({
  int index = 0,
  bool withBbox = true,
  bool needsReview = true,
  String? description,
  int? unitPrice,
  int quantity = 2,
  int? discount,
  int? tax,
}) {
  final isFirst = index == 0;
  return InvoiceItem(
    description:
        description ?? (isFirst ? 'زانویی ۹۰ درجه درزدار سنگین' : 'سه‌راهی ۹۰ درجه'),
    rawName: isFirst ? 'زانو ۹۰ درجه' : 'سه راهی',
    productCode: isFirst ? 'NZ-EL-906' : 'NZ-TE-090',
    size: isFirst ? '۶ اینچ' : '۴ اینچ',
    spec: isFirst ? 'درزدار سنگین' : '',
    quantity: quantity,
    unit: 'عدد',
    unitPrice: unitPrice ?? (isFirst ? 1460000 : 890000),
    confidence: isFirst ? 0.93 : 0.71,
    page: 1,
    row: index + 1,
    bbox: withBbox
        ? ItemBBox(x: 0.10, y: 0.20 + index * 0.12, w: 0.78, h: 0.08)
        : null,
    needsReview: needsReview,
    discount: discount,
    tax: tax,
  );
}

ExtractionResult scanResult({
  List<InvoiceItem>? items,
  String verificationStatus = 'agreed',
  String verificationModel = kVerifierModel,
  double confidence = 0.86,
  bool needsReview = true,
  int? extractedTotal = 6600000,
  String invoiceNumber = 'INV-1405-0231',
  List<String> warnings = const ['هشدار آزمایشی: یک قلم قیمت نامطمئن دارد.'],
  Map<String, dynamic>? verification,
  String currency = 'IRT',
  String engine = 'remote-ai',
}) {
  final mismatches = verificationStatus == 'disagreed'
      ? [
          {'field': 'total', 'primary': '6600000', 'verifier': '6900000'},
          {
            'field': 'items.2.unit_price',
            'primary': '890000',
            'verifier': '900000',
          },
        ]
      : const <Map<String, dynamic>>[];
  return ExtractionResult(
    customer: const CustomerInfo(
      name: 'فروشگاه سعادت',
      phone: '09121234567',
      address: 'تهران، خیابان ولیعصر',
    ),
    items: items ?? [scanItem(index: 0), scanItem(index: 1, withBbox: false)],
    invoiceNumber: invoiceNumber,
    confidence: confidence,
    engine: engine,
    extractedTotal: extractedTotal,
    needsReview: needsReview,
    totalPages: 1,
    currency: currency,
    warnings: warnings,
    verification:
        verification ??
        {
          'status': verificationStatus,
          'model': verificationModel,
          'latency_ms': 850,
          'mismatches': mismatches,
        },
  );
}

ScanOutcome scanOutcome({
  ExtractionResult? result,
  List<String> originalPaths = const [],
  List<String> processedPaths = const [],
  String? requestedModel = kPrimaryModel,
  String? usedModel = kVerifierModel,
  bool fallbackUsed = true,
  Map<String, dynamic>? verification,
  List<String> warnings = const [
    'هشدار آزمایشی: یک قلم قیمت نامطمئن دارد.',
    'خروجی مدل ممکن است کامل نباشد.',
  ],
  String rawText = 'متن خام استخراج‌شده سند آزمایشی',
  String? rawOutput =
      '{"items":[{"description":"زانویی ۹۰ درجه","unit_price":1460000}]}',
  String source = 'gallery',
  int durationMs = 4200,
  String ocrEngine = 'remote-vision',
  bool usedAi = true,
  String? aiEngine = 'remote-ai',
  List<Map<String, dynamic>>? attempts,
  int pageCount = 1,
  int completedPages = 1,
  List<int> failedPages = const [],
  String? sourcePdfPath,
}) {
  final verificationMap =
      verification ??
      {
        'status': 'agreed',
        'model': kVerifierModel,
        'latency_ms': 900,
        'mismatches': const <Map<String, dynamic>>[],
      };
  final resultObj = result ?? scanResult(verification: verificationMap);
  final attemptList =
      attempts ??
      [
        {
          'model': requestedModel,
          'status': 'http_error',
          'http_status': 500,
          'latency_ms': 1200,
          'error': 'upstream_error',
          'length_retry': false,
        },
        {
          'model': usedModel,
          'status': 'ok',
          'http_status': 200,
          'latency_ms': 3050,
          'error': null,
          'length_retry': false,
        },
      ];
  return ScanOutcome(
    result: resultObj,
    rawText: rawText,
    ocrEngine: ocrEngine,
    usedAi: usedAi,
    aiEngine: aiEngine,
    aiAttempted: true,
    aiUnavailableReason: null,
    durationMs: durationMs,
    source: source,
    warnings: warnings,
    requestedModel: requestedModel,
    usedModel: usedModel,
    provider: 'opencode_go',
    fallbackUsed: fallbackUsed,
    gateway: {
      'requested_model': requestedModel,
      'used_model': usedModel,
      'fallback_used': fallbackUsed,
      'attempts': attemptList,
      'verification': verificationMap,
    },
    verification: verificationMap,
    rawOutput: rawOutput,
    rawOutputTruncated: false,
    originalImagePaths: originalPaths,
    processedImagePaths: processedPaths,
    inputPaths: originalPaths,
    sourcePdfPath: sourcePdfPath,
    pageCount: pageCount,
    completedPages: completedPages,
    failedPages: failedPages,
  );
}

// ---------------------------------------------------------------------------
// Temporary image files
// ---------------------------------------------------------------------------

Future<File> writeTestImage(
  WidgetTester tester,
  Directory dir, {
  String name = 'page.png',
  int width = 60,
  int height = 40,
}) async {
  final file = File('${dir.path}${Platform.pathSeparator}$name');
  await tester.runAsync(() async {
    final recorder = ui.PictureRecorder();
    final canvas = ui.Canvas(recorder);
    canvas.drawRect(
      ui.Rect.fromLTWH(0, 0, width.toDouble(), height.toDouble()),
      ui.Paint()..color = const ui.Color(0xFF2D6CDF),
    );
    final image = await recorder.endRecording().toImage(width, height);
    final data = await image.toByteData(format: ui.ImageByteFormat.png);
    file.writeAsBytesSync(data!.buffer.asUint8List());
  });
  return file;
}

Future<void> cleanupDir(Directory dir) async {
  try {
    if (dir.existsSync()) dir.deleteSync(recursive: true);
  } catch (_) {
    // Best-effort cleanup of a throw-away test directory.
  }
}

/// Scrolls [key] into view inside [scrollable] when the lazily-built list has
/// not mounted it yet, then ensures it is fully visible. A negative [delta]
/// scrolls back toward the top.
Future<void> scrollToKey(
  WidgetTester tester,
  Key key, {
  required Finder scrollable,
  double delta = 220,
}) async {
  final target = find.byKey(key);
  if (target.evaluate().isEmpty) {
    await tester.scrollUntilVisible(
      target,
      delta,
      scrollable: scrollable,
      maxScrolls: 120,
    );
  }
  await tester.ensureVisible(target);
  await tester.pump();
  await tester.pump(const Duration(milliseconds: 80));
}

/// The vertical scrollable of a keyed ListView on the current screen.
Finder scrollableOfKey(Key listKey) => find
    .descendant(of: find.byKey(listKey), matching: find.byType(Scrollable))
    .first;

/// A real bundled-catalogue [ModelManager] pointed at [dir]. Used by the scan
/// sheet tests so the sheet renders the real OCR availability state.
Future<ModelManager> buildTempModelManager(
  WidgetTester tester,
  Directory dir,
) async {
  final manager = await tester.runAsync(() async {
    SharedPreferences.setMockInitialValues({});
    final prefs = await SharedPreferences.getInstance();
    return buildTestModelManager(prefs, dir);
  });
  return manager!;
}

// ---------------------------------------------------------------------------
// Fake scan service
// ---------------------------------------------------------------------------

class ScanCall {
  ScanCall({
    required this.paths,
    required this.source,
    required this.model,
    required this.verify,
    required this.remoteAiEnabled,
    required this.maxAiPages,
    required this.cancelToken,
    required this.onProgress,
  });

  final List<String> paths;
  final String source;
  final String? model;
  final bool? verify;
  final bool remoteAiEnabled;
  final int? maxAiPages;
  final ScanCancelToken? cancelToken;
  final ScanProgressCallback? onProgress;

  bool get cancelled => cancelToken?.isCancelled ?? false;
}

/// In-memory [ScanService]: records every call and lets each test script the
/// result (progress, cancellation, errors, another model's outcome).
class FakeScanService extends ScanService {
  FakeScanService()
    : super(
        ocr: OcrService(models: ModelManager()),
        pdf: PdfImportService(ocr: OcrService(models: ModelManager())),
        remoteAi: RemoteAiService(
          api: fakeApi(),
          tokenProvider: () => null,
        ),
        localAi: LocalAiService(models: ModelManager()),
        models: ModelManager(),
      );

  final List<ScanCall> calls = <ScanCall>[];
  Future<ScanOutcome> Function(ScanCall call)? handler;

  Future<ScanOutcome> _handle(ScanCall call) async {
    calls.add(call);
    final custom = handler;
    if (custom != null) return custom(call);
    call.onProgress?.call(
      const ScanProgress(
        'آماده‌سازی و تحلیل تصویر برای مدل بینایی آنلاین',
        1,
        totalSteps: 5,
        page: 0,
        totalPages: 1,
      ),
    );
    return scanOutcome(
      originalPaths: call.paths,
      processedPaths: const [],
      source: call.source,
      requestedModel: call.model ?? kPrimaryModel,
      usedModel: call.model ?? kPrimaryModel,
      fallbackUsed: false,
      verification: const {
        'status': 'agreed',
        'model': kVerifierModel,
        'latency_ms': 900,
        'mismatches': <Map<String, dynamic>>[],
      },
    );
  }

  @override
  Future<ScanOutcome> processImages({
    required List<String> imagePaths,
    required List<Brand> brands,
    required Map<String, Catalog> catalogs,
    required String selectedBrandId,
    String source = 'camera',
    bool remoteAiEnabled = false,
    String? model,
    bool? verify,
    ScanCancelToken? cancelToken,
    ScanProgressCallback? onProgress,
  }) {
    return _handle(
      ScanCall(
        paths: List<String>.unmodifiable(imagePaths),
        source: source,
        model: model,
        verify: verify,
        remoteAiEnabled: remoteAiEnabled,
        maxAiPages: null,
        cancelToken: cancelToken,
        onProgress: onProgress,
      ),
    );
  }

  @override
  Future<ScanOutcome> processPdf({
    required String pdfPath,
    required List<Brand> brands,
    required Map<String, Catalog> catalogs,
    required String selectedBrandId,
    bool remoteAiEnabled = false,
    String? model,
    bool? verify,
    int? maxAiPages,
    ScanCancelToken? cancelToken,
    ScanProgressCallback? onProgress,
  }) {
    return _handle(
      ScanCall(
        paths: List<String>.unmodifiable([pdfPath]),
        source: 'pdf',
        model: model,
        verify: verify,
        remoteAiEnabled: remoteAiEnabled,
        maxAiPages: maxAiPages,
        cancelToken: cancelToken,
        onProgress: onProgress,
      ),
    );
  }
}

// ---------------------------------------------------------------------------
// In-memory history store
// ---------------------------------------------------------------------------

/// In-memory [ScanHistoryStore] used instead of the disk-backed store so the
/// widget tests never touch the filesystem for history writes. Behaviour
/// mirrors the real store: newest first, never erases prior entries, copies
/// nothing (paths are kept as given), user-edit snapshots are appended.
class FakeScanHistoryStore extends ScanHistoryStore {
  FakeScanHistoryStore({this.ownerId = 5})
    : super(userIdProvider: () => ownerId);

  final int ownerId;
  final List<ScanHistoryEntry> entries = <ScanHistoryEntry>[];
  int _sequence = 0;

  DateTime _timestamp() =>
      DateTime.utc(2026, 12, 28, 10, 0).add(Duration(minutes: _sequence));

  String _nextId() {
    _sequence += 1;
    return 'scan-${_sequence.toString().padLeft(3, '0')}';
  }

  @override
  Future<ScanHistoryEntry> createFromOutcome(
    ScanOutcome outcome, {
    int? userId,
    List<String> inputPaths = const [],
    String status = 'completed',
    String? error,
    String? errorCode,
  }) async {
    final id = _nextId();
    final now = _timestamp();
    final isPdf = outcome.source == 'pdf' || outcome.sourcePdfPath != null;
    final resolvedInputs = isPdf
        ? [
            if (outcome.sourcePdfPath != null)
              outcome.sourcePdfPath!
            else
              ...inputPaths,
          ]
        : (inputPaths.isNotEmpty ? inputPaths : outcome.originalImagePaths);
    final effectiveStatus =
        status == 'completed' &&
            (outcome.partial ||
                outcome.failedPages.isNotEmpty ||
                (outcome.pageCount > 0 &&
                    outcome.completedPages > 0 &&
                    outcome.completedPages < outcome.pageCount))
        ? 'partial'
        : status;
    final entry = ScanHistoryEntry(
      id: id,
      userId: userId ?? ownerId,
      createdAt: now,
      updatedAt: now,
      source: outcome.source,
      status: effectiveStatus,
      requestedModel: outcome.requestedModel,
      usedModel: outcome.usedModel,
      provider: outcome.provider,
      usedAi: outcome.usedAi,
      aiEngine: outcome.aiEngine ?? '',
      ocrEngine: outcome.ocrEngine,
      fallbackUsed: outcome.fallbackUsed,
      durationMs: outcome.durationMs,
      pageCount: outcome.pageCount,
      completedPages: outcome.completedPages,
      failedPages: outcome.failedPages,
      itemCount: outcome.result.items.length,
      confidence: outcome.result.confidence,
      needsReview:
          outcome.result.needsReview ||
          outcome.result.reviewCount > 0 ||
          outcome.failedPages.isNotEmpty,
      rawText: outcome.rawText,
      rawOutput: outcome.rawOutput ?? '',
      rawOutputTruncated: outcome.rawOutputTruncated,
      warnings: outcome.warnings,
      error: error,
      errorCode: errorCode,
      aiUnavailableReason: outcome.aiUnavailableReason,
      originalImagePaths: outcome.originalImagePaths,
      processedImagePaths: outcome.processedImagePaths,
      inputPaths: resolvedInputs,
      resultJson: outcome.result.toJson(),
      gateway: outcome.gateway ?? const {},
      verification: outcome.verification ?? const {},
      userEdits: const [],
      invoiceId: null,
    );
    entries.add(entry);
    return entry;
  }

  @override
  Future<ScanHistoryEntry> recordFailure({
    int? userId,
    required String source,
    required String error,
    String? errorCode,
    String? selectedModel,
    String? requestedModel,
    String? usedModel,
    String? provider,
    bool fallbackUsed = false,
    List<String> inputPaths = const [],
    String? pdfPath,
    List<String> originalImagePaths = const [],
    List<String> processedImagePaths = const [],
    String? status = 'failed',
    int durationMs = 0,
    int pageCount = 0,
    List<String> warnings = const [],
    Map<String, dynamic>? gateway,
    Map<String, dynamic>? verification,
  }) async {
    final id = _nextId();
    final now = _timestamp();
    final isPdf = pdfPath != null && pdfPath.trim().isNotEmpty;
    final entry = ScanHistoryEntry(
      id: id,
      userId: userId ?? ownerId,
      createdAt: now,
      updatedAt: now,
      source: source,
      status: status ?? 'failed',
      requestedModel: requestedModel ?? selectedModel,
      usedModel: usedModel,
      provider: provider,
      fallbackUsed: fallbackUsed,
      durationMs: durationMs,
      pageCount: pageCount,
      rawText: '',
      rawOutput: '',
      warnings: warnings,
      error: error,
      errorCode: errorCode,
      originalImagePaths: isPdf
          ? originalImagePaths
          : (originalImagePaths.isNotEmpty
                ? originalImagePaths
                : inputPaths),
      processedImagePaths: processedImagePaths,
      inputPaths: isPdf ? [pdfPath] : inputPaths,
      resultJson: const {},
      gateway: gateway ?? const {},
      verification: verification ?? const {},
      userEdits: const [],
      invoiceId: null,
    );
    entries.add(entry);
    return entry;
  }

  @override
  Future<List<ScanHistoryEntry>> list({int? userId}) async {
    final wanted = userId ?? ownerId;
    final result = entries.where((entry) => entry.userId == wanted).toList()
      ..sort((a, b) => b.createdAt.compareTo(a.createdAt));
    return result;
  }

  @override
  Future<int> count({int? userId}) async => (await list(userId: userId)).length;

  @override
  Future<ScanHistoryEntry?> get(String id, {int? userId}) async {
    final wanted = userId ?? ownerId;
    for (final entry in entries) {
      if (entry.id == id && entry.userId == wanted) return entry;
    }
    return null;
  }

  @override
  Future<bool> delete(String id, {int? userId}) async {
    final wanted = userId ?? ownerId;
    final before = entries.length;
    entries.removeWhere(
      (entry) => entry.id == id && entry.userId == wanted,
    );
    return entries.length != before;
  }

  @override
  Future<ScanHistoryEntry?> update(ScanHistoryEntry entry) async {
    final index = entries.indexWhere(
      (existing) => existing.id == entry.id && existing.userId == entry.userId,
    );
    if (index < 0) return null;
    entries[index] = entry;
    return entry;
  }

  @override
  Future<ScanHistoryEntry?> appendUserEdit(
    String id, {
    required Map<String, dynamic> draft,
    int? invoiceId,
    int? userId,
    String? note,
    DateTime? savedAt,
  }) async {
    final existing = await get(id, userId: userId);
    if (existing == null) return null;
    final snapshot = <String, dynamic>{
      'saved_at': (savedAt ?? DateTime.utc(2026, 12, 28, 12)).toIso8601String(),
      if (invoiceId != null) 'invoice_id': invoiceId,
      if (note != null && note.trim().isNotEmpty) 'note': note.trim(),
      'draft': draft,
    };
    final next = existing.copyWith(
      userEdits: [...existing.userEdits, snapshot],
      invoiceId: invoiceId ?? existing.invoiceId,
      updatedAt: _timestamp(),
    );
    await update(next);
    return next;
  }
}

// ---------------------------------------------------------------------------
// Recording app controller (successful invoice save + telemetry capture)
// ---------------------------------------------------------------------------

class RecordingAppController extends FakeAppController {
  RecordingAppController(super.state, super.prefs);

  final List<InvoiceDraft> savedDrafts = <InvoiceDraft>[];
  final List<Map<String, Object?>> telemetry = <Map<String, Object?>>[];
  Invoice? lastSavedInvoice;
  int nextInvoiceId = 77;
  Object? saveInvoiceError;

  @override
  Future<void> logOcrJob({
    required String sourceType,
    required String engine,
    required String status,
    required double confidence,
    required int durationMs,
    int? itemsCount,
    String? textExcerpt,
    String? error,
  }) async {
    telemetry.add(<String, Object?>{
      'source': sourceType,
      'engine': engine,
      'status': status,
      'items': itemsCount,
      'error': error,
    });
  }

  @override
  Future<Invoice> saveInvoice(InvoiceDraft draft) async {
    if (saveInvoiceError != null) throw saveInvoiceError!;
    savedDrafts.add(draft);
    final totals = draft.totals;
    final now = DateTime(2026, 12, 28, 12);
    final invoice = Invoice(
      id: draft.id != null && draft.id! > 0 ? draft.id! : nextInvoiceId,
      number: draft.number.trim().isEmpty
          ? 'AZ-1405-0077'
          : draft.number.trim(),
      userId: 5,
      status: draft.status,
      brandId: draft.brandId,
      brandName: draft.brandName,
      priceListVersion: draft.priceListVersion,
      customer: draft.customer,
      items: draft.items,
      subtotal: totals.subtotal,
      discountValue: draft.discountValue,
      discountType: draft.discountType,
      discountAmount: totals.discountAmount,
      taxPercent: draft.taxPercent,
      taxAmount: totals.taxAmount,
      shipping: draft.shipping,
      total: totals.total,
      notes: draft.notes,
      validUntil: draft.validUntil,
      source: draft.source,
      meta: draft.meta,
      createdAt: now,
      updatedAt: now,
    );
    lastSavedInvoice = invoice;
    return invoice;
  }

  @override
  Future<Invoice> uploadInvoicePdf(int id, List<int> bytes) async {
    final saved = lastSavedInvoice;
    if (saved == null) {
      throw StateError('uploadInvoicePdf called before saveInvoice');
    }
    final updated = saved.copyWith(id: id, pdfUrl: 'https://example.test/invoice.pdf');
    lastSavedInvoice = updated;
    return updated;
  }
}

// ---------------------------------------------------------------------------
// Pump helper
// ---------------------------------------------------------------------------

/// Pumps [home] inside the same dark/RTL fa_IR MaterialApp host as the app,
/// with a [RecordingAppController] and injectable provider overrides.
Future<RecordingAppController> pumpV4(
  WidgetTester tester, {
  required Widget home,
  AppState? state,
  Size size = const Size(393, 873),
  List<Override> overrides = const [],
  double textScale = 1.0,
}) async {
  tester.view.devicePixelRatio = 1.0;
  tester.view.physicalSize = size;
  addTearDown(tester.view.reset);
  SharedPreferences.setMockInitialValues({});
  final prefs = await SharedPreferences.getInstance();
  final effectiveState = state ?? scanState();
  final controller = RecordingAppController(effectiveState, prefs);
  await tester.pumpWidget(
    ProviderScope(
      overrides: [
        sharedPreferencesProvider.overrideWithValue(prefs),
        appControllerProvider.overrideWith((ref) => controller),
        ...overrides,
      ],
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
          data: MediaQuery.of(
            context,
          ).copyWith(textScaler: TextScaler.linear(textScale)),
          child: Directionality(
            textDirection: TextDirection.rtl,
            child: child ?? const SizedBox.shrink(),
          ),
        ),
        home: home,
      ),
    ),
  );
  await settle(tester);
  return controller;
}
