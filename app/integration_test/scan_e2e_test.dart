// V4 scan E2E on an Android emulator against a REAL local WordPress stack.
//
// What is real:
//   * the Flutter app (real AppController, RemoteAiService, ScanService,
//     InvoiceTextParser, ScanHistoryStore, review/history/editor/preview UI);
//   * WordPress + MySQL + the azin-proforma-api v4 plugin gateway (candidate
//     order, failover, validation/normalization, verifier trigger policy,
//     comparison, rate limit, invoice/PDF persistence);
//   * the HTTP path from the emulator to the local stack (`adb reverse`).
//
// What is mocked (only this):
//   * the remote OpenAI-compatible upstream. A deterministic loopback PHP mock
//     (scripts/e2e/azin-e2e-mock-ai.php) answers chat/completions requests
//     instead of OpenCode Go, so fallback/verifier/clean paths are scripted
//     and no allowance is spent. Real OpenCode Go probes/benchmarks are
//     separate and are NOT replaced by this test.
//
// The bundled image is a project-generated SYNTHETIC invoice
// (scripts/e2e/v4-scan-e2e-invoice.html); no real customer data is used.
//
// The OS image picker cannot be driven reliably from an integration test, so
// the test navigates directly to ScanProcessingScreen(paths: [file],
// source: 'gallery', model: <primary>) after writing the bundled PNG to the
// app temp directory. Everything after that entry point is the real flow.
//
// Scripted request sequence asserted on the host by android_scan_e2e.sh:
//   1 deepseek-v4.1-flash -> HTTP 500 (scripted outage)
//   2 glm-5.4            -> degraded invoice JSON (fallback)
//   3 gemini-4-argon     -> verifier mirrors (agreed)
//   4 deepseek-v4.1-flash -> clean invoice JSON (no verifier)
//   5 glm-5.3-flash      -> clean invoice JSON (explicit "try another model")
//   6 gemini-4-argon     -> verifier mirrors clean (agreed)
//
// Run (inside the emulator-runner):
//   flutter test integration_test/scan_e2e_test.dart -d emulator-5554 \
//     --dart-define=AZIN_API_BASE=http://127.0.0.1:8080/wp-json/azin/v1 \
//     --dart-define=AZIN_E2E_BASE=http://127.0.0.1:8080
import 'dart:convert';
import 'dart:io';

import 'package:azin_proforma/core/utils/formatters.dart';
import 'package:azin_proforma/features/scan/scan_history_screen.dart';
import 'package:azin_proforma/features/scan/scan_processing_screen.dart';
import 'package:azin_proforma/main.dart' as app;
import 'package:crypto/crypto.dart' as crypto;
import 'package:flutter/material.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:integration_test/integration_test.dart';
import 'package:path_provider/path_provider.dart';

import 'scan_e2e_fixture.dart';

const String _apiBase = String.fromEnvironment(
  'AZIN_API_BASE',
  defaultValue: 'http://127.0.0.1:8080/wp-json/azin/v1',
);
const String _e2eBase = String.fromEnvironment(
  'AZIN_E2E_BASE',
  defaultValue: 'http://127.0.0.1:8080',
);
const String _mobile = String.fromEnvironment(
  'AZIN_E2E_MOBILE',
  defaultValue: '09125550001',
);
const String _otpKey = String.fromEnvironment(
  'AZIN_E2E_OTP_KEY',
  defaultValue: 'e2e-ci-only-key',
);
const String _alternateModel = String.fromEnvironment(
  'AZIN_E2E_ALT_MODEL',
  defaultValue: 'glm-5.3-flash',
);
const String _alternateEnabledRaw = String.fromEnvironment(
  'AZIN_E2E_ALT_MODEL_ENABLED',
  defaultValue: 'true',
);

bool get _runAlternateModel =>
    _alternateEnabledRaw.trim().toLowerCase() != 'false';

void _note(String message) {
  debugPrint('E2E_V4_SCAN: $message');
}

// ---------------------------------------------------------------------------
// Pumping / scrolling helpers
// ---------------------------------------------------------------------------

Future<void> _pumpUntil(
  WidgetTester tester,
  bool Function() condition, {
  required String label,
  Duration timeout = const Duration(seconds: 60),
}) async {
  final deadline = DateTime.now().add(timeout);
  while (DateTime.now().isBefore(deadline)) {
    await tester.pump(const Duration(milliseconds: 200));
    if (condition()) return;
  }
  throw TestFailure(
    'Timed out after ${timeout.inSeconds}s waiting for: $label',
  );
}

Future<void> _waitFor(
  WidgetTester tester,
  Finder finder, {
  Duration timeout = const Duration(seconds: 45),
  String? label,
}) async {
  await _pumpUntil(
    tester,
    () => finder.evaluate().isNotEmpty,
    label: label ?? '$finder',
    timeout: timeout,
  );
}

Future<void> _waitForGone(
  WidgetTester tester,
  Finder finder, {
  Duration timeout = const Duration(seconds: 20),
}) async {
  await _pumpUntil(
    tester,
    () => finder.evaluate().isEmpty,
    label: '$finder to disappear',
    timeout: timeout,
  );
}

Finder _listScrollable(Finder list) =>
    find.descendant(of: list, matching: find.byType(Scrollable)).first;

/// Scrolls [list] until [target] is built and visible. Positive [delta]
/// scrolls down the list, negative scrolls back up.
Future<void> _reveal(
  WidgetTester tester,
  Finder list,
  Finder target, {
  double delta = 320,
  int maxScrolls = 60,
}) async {
  final scrollable = _listScrollable(list);
  if (target.evaluate().isEmpty) {
    await tester.scrollUntilVisible(
      target,
      delta,
      scrollable: scrollable,
      maxScrolls: maxScrolls,
    );
  }
  await tester.ensureVisible(target.first);
  await tester.pump(const Duration(milliseconds: 350));
}

Future<void> _tapKey(
  WidgetTester tester,
  String key, {
  Finder? list,
  double delta = 320,
}) async {
  final target = find.byKey(Key(key));
  if (list != null) {
    await _reveal(tester, list, target, delta: delta);
  } else {
    if (target.evaluate().isEmpty) {
      throw TestFailure('Key not found for tap: $key');
    }
    await tester.ensureVisible(target);
    await tester.pump(const Duration(milliseconds: 200));
  }
  await tester.tap(target);
  await tester.pump(const Duration(milliseconds: 400));
}

String _textOfKey(WidgetTester tester, String key) {
  final finder = find.byKey(Key(key));
  if (finder.evaluate().isEmpty) return '';
  final widget = tester.widget(finder.first);
  if (widget is Text)
    return widget.data ?? widget.textSpan?.toPlainText() ?? '';
  if (widget is RichText) return widget.text.toPlainText();
  return '';
}

String _fieldText(WidgetTester tester, String key) {
  final finder = find.byKey(Key(key));
  if (finder.evaluate().isEmpty) return '';
  final widget = tester.widget(finder.first);
  if (widget is TextFormField) return widget.controller?.text ?? '';
  if (widget is TextField) return widget.controller?.text ?? '';
  return '';
}

// ---------------------------------------------------------------------------
// HTTP helpers (real local WordPress)
// ---------------------------------------------------------------------------

Map<String, String> _authHeaders(String token) => <String, String>{
  'Authorization': 'Bearer $token',
  'Accept': 'application/json',
};

Future<String> _fetchOtp(String mobile) async {
  for (var i = 0; i < 40; i++) {
    final res = await http
        .get(
          Uri.parse('$_e2eBase/wp-json/azin-e2e/v1/otp?mobile=$mobile'),
          headers: const {'X-E2E-Key': _otpKey},
        )
        .timeout(const Duration(seconds: 10));
    if (res.statusCode == 200) {
      final decoded = jsonDecode(res.body);
      if (decoded is Map) {
        final code = (decoded['code'] ?? '').toString();
        if (code.length == 6) return code;
      }
    }
    await Future<void>.delayed(const Duration(seconds: 1));
  }
  throw TestFailure('Could not read the OTP from the CI helper endpoint');
}

/// Reads the real session token written by the app's login flow. If secure
/// storage is unavailable to the test isolate, performs an independent OTP
/// login over HTTP (same real backend) to get a token for verification calls.
Future<String> _apiToken() async {
  try {
    final stored = await const FlutterSecureStorage().read(
      key: 'azin_auth_token_v1',
    );
    if (stored != null && stored.trim().isNotEmpty) {
      _note('token source: app secure storage (azin_auth_token_v1)');
      return stored.trim();
    }
  } catch (_) {
    // fall through to the HTTP login below
  }
  _note('secure storage token unavailable; logging in over HTTP for checks');
  final req = await http
      .post(
        Uri.parse('$_apiBase/auth/request-code'),
        headers: const {
          'Content-Type': 'application/json',
          'Accept': 'application/json',
        },
        body: jsonEncode(<String, dynamic>{'mobile': _mobile}),
      )
      .timeout(const Duration(seconds: 20));
  if (req.statusCode != 200) {
    throw TestFailure(
      'Fallback OTP request-code failed: ${req.statusCode} ${req.body}',
    );
  }
  final code = await _fetchOtp(_mobile);
  final ver = await http
      .post(
        Uri.parse('$_apiBase/auth/verify-code'),
        headers: const {
          'Content-Type': 'application/json',
          'Accept': 'application/json',
        },
        body: jsonEncode(<String, dynamic>{
          'mobile': _mobile,
          'code': code,
          'device': 'azin-e2e-scan-test',
        }),
      )
      .timeout(const Duration(seconds: 20));
  if (ver.statusCode != 200) {
    throw TestFailure(
      'Fallback OTP verify-code failed: ${ver.statusCode} ${ver.body}',
    );
  }
  final decoded = Map<String, dynamic>.from(jsonDecode(ver.body) as Map);
  final token = (decoded['token'] ?? '').toString().trim();
  if (token.isEmpty) {
    throw TestFailure('Fallback HTTP login returned no token');
  }
  return token;
}

Future<Map<String, dynamic>> _getJson(
  String url, {
  Map<String, String>? headers,
}) async {
  final res = await http
      .get(Uri.parse(url), headers: headers)
      .timeout(const Duration(seconds: 25));
  if (res.statusCode != 200) {
    throw TestFailure('GET $url failed: HTTP ${res.statusCode} ${res.body}');
  }
  return Map<String, dynamic>.from(jsonDecode(res.body) as Map);
}

/// Asserts the invoice was persisted by the REAL backend, that the PDF was
/// generated in the app and uploaded, and that the uploaded PDF is reachable.
Future<void> _verifyPersistedInvoice(String token) async {
  final list = await _getJson(
    '$_apiBase/invoices?per_page=100',
    headers: _authHeaders(token),
  );
  final rawItems = list['items'];
  final invoices = rawItems is List
      ? rawItems
            .whereType<Map>()
            .map((e) => Map<String, dynamic>.from(e))
            .toList()
      : <Map<String, dynamic>>[];
  final matches = invoices
      .where(
        (inv) =>
            ((inv['customer'] as Map?)?['name'] ?? '').toString() ==
            kScanE2eCustomerName,
      )
      .toList();
  expect(
    matches,
    hasLength(1),
    reason:
        'Expected exactly one persisted invoice for the synthetic customer '
        '${kScanE2eCustomerName}; list=${invoices.map((e) => '${e['id']}:${e['customer']}').toList()}',
  );
  final invoice = matches.first;
  final id = invoice['id'];
  _note(
    'API GET /invoices: id=$id number=${invoice['number']} '
    'status=${invoice['status']} source=${invoice['source']}',
  );
  expect(invoice['status'], 'issued');
  expect((invoice['number'] ?? '').toString(), isNotEmpty);

  final customer = Map<String, dynamic>.from(invoice['customer'] as Map);
  expect(customer['name'], kScanE2eCustomerName);
  expect(customer['phone'], kScanE2eCustomerPhone);

  final itemsRaw = invoice['items'];
  final items = itemsRaw is List
      ? itemsRaw.whereType<Map>().toList()
      : const <Map>[];
  expect(items.length, kScanE2eItemDescriptions.length);
  for (var i = 0; i < kScanE2eItemDescriptions.length; i++) {
    final item = Map<String, dynamic>.from(items[i]);
    expect(
      item['description'],
      kScanE2eItemDescriptions[i],
      reason: 'persisted description of item $i',
    );
    expect(item['quantity'], kScanE2eItemQuantities[i], reason: 'qty $i');
    expect(item['unit_price'], kScanE2eItemUnitPrices[i], reason: 'price $i');
    expect(item['total'], kScanE2eItemTotals[i], reason: 'row total $i');
  }
  expect(invoice['subtotal'], kScanE2eSubtotal);
  expect(invoice['discount'], kScanE2eDiscount);
  expect(invoice['total'], kScanE2eTotal);

  final detail = await _getJson(
    '$_apiBase/invoices/$id',
    headers: _authHeaders(token),
  );
  final pdfUrl = (detail['pdf_url'] ?? '').toString().trim();
  _note('API GET /invoices/$id: pdf_url=$pdfUrl');
  expect(
    pdfUrl,
    isNotEmpty,
    reason:
        'Invoice was issued but pdf_url is empty; the app-side PDF upload '
        'to POST /invoices/$id/pdf did not complete.',
  );
  final pdf = await http
      .get(Uri.parse(pdfUrl))
      .timeout(const Duration(seconds: 30));
  expect(pdf.statusCode, 200, reason: 'Downloading $pdfUrl failed');
  expect(pdf.bodyBytes.length, greaterThan(5000));
  expect(
    String.fromCharCodes(pdf.bodyBytes.take(5)),
    '%PDF-',
    reason: 'Uploaded file is not a PDF',
  );
  _note(
    'API: uploaded PDF downloaded OK (bytes=${pdf.bodyBytes.length}, '
    'magic=%PDF-)',
  );
}

// ---------------------------------------------------------------------------
// Test
// ---------------------------------------------------------------------------

void main() {
  IntegrationTestWidgetsFlutterBinding.ensureInitialized();

  testWidgets('V4 scan E2E: real UI + local WP gateway + deterministic mock', (
    tester,
  ) async {
    final checks = <String>[];
    void pass(String what) {
      checks.add(what);
      _note('PASS $what');
    }

    // -----------------------------------------------------------------------
    // 0) Preconditions: local WP stack + remote_ai config served to the app.
    // -----------------------------------------------------------------------
    final config = await _getJson('$_e2eBase/wp-json/azin/v1/app/config');
    final models = Map<String, dynamic>.from(
      (config['models'] ?? const <String, dynamic>{}) as Map,
    );
    final remoteAi = Map<String, dynamic>.from(
      (models['remote_ai'] ?? const <String, dynamic>{}) as Map,
    );
    expect(
      remoteAi['enabled'],
      isTrue,
      reason:
          'remote_ai is not enabled on the local WordPress stack; the workflow '
          'must configure azin_settings before this test runs.',
    );
    final advertised = (remoteAi['models'] as List? ?? const [])
        .whereType<Map>()
        .map((e) => (e['id'] ?? '').toString())
        .toList();
    expect(advertised, contains(kScanE2ePrimaryModel));
    expect(advertised, contains(kScanE2eFallbackModel));
    expect(advertised, contains(kScanE2eVerifierModel));
    _note(
      'app/config remote_ai: enabled=${remoteAi['enabled']} '
      'provider=${remoteAi['provider']} primary=${remoteAi['model']} '
      'fallback=${remoteAi['fallback_models']} '
      'verifier=${remoteAi['verifier_model']} models=$advertised',
    );
    pass(
      'local WP /app/config advertises remote_ai with the allowlisted models',
    );

    // -----------------------------------------------------------------------
    // 1) Real login through the app UI (OTP read from the CI-only mu-plugin).
    // -----------------------------------------------------------------------
    app.main();
    await _waitFor(
      tester,
      find.byKey(const Key('auth-mobile-field')),
      timeout: const Duration(seconds: 60),
      label: 'login screen',
    );
    await tester.enterText(find.byKey(const Key('auth-mobile-field')), _mobile);
    await tester.pump(const Duration(milliseconds: 300));
    await tester.ensureVisible(find.byKey(const Key('auth-request-button')));
    await tester.tap(find.byKey(const Key('auth-request-button')));
    await tester.pump(const Duration(milliseconds: 400));
    await _waitFor(
      tester,
      find.byKey(const Key('auth-code-field')),
      timeout: const Duration(seconds: 45),
      label: 'OTP code field',
    );
    final otp = await _fetchOtp(_mobile);
    await tester.enterText(find.byKey(const Key('auth-code-field')), otp);
    await tester.pump(const Duration(milliseconds: 300));
    await tester.ensureVisible(find.byKey(const Key('auth-verify-button')));
    await tester.tap(find.byKey(const Key('auth-verify-button')));
    await _waitFor(
      tester,
      find.byKey(const Key('nav-catalog')),
      timeout: const Duration(seconds: 60),
      label: 'signed-in shell',
    );
    pass('real OTP login via /auth/request-code + /auth/verify-code');

    final token = await _apiToken();
    expect(token, isNotEmpty);

    // -----------------------------------------------------------------------
    // 2) Bundled synthetic invoice -> app temp dir; verify fixture integrity.
    // -----------------------------------------------------------------------
    final dir = await getTemporaryDirectory();
    final imageFile = File('${dir.path}/azin_e2e_synthetic_invoice.png');
    final imageBytes = base64Decode(kScanE2eInvoicePngBase64);
    await imageFile.writeAsBytes(imageBytes, flush: true);
    final sha = crypto.sha256.convert(imageBytes).toString();
    expect(
      sha,
      kScanE2eInvoicePngSha256,
      reason: 'bundled fixture does not match its recorded SHA-256',
    );
    _note(
      'fixture: synthetic invoice written to ${imageFile.path} '
      '(${imageBytes.length} bytes, sha256=$sha)',
    );
    pass('bundled synthetic invoice fixture decoded and verified');

    final navigator = tester.state<NavigatorState>(
      find.byType(Navigator).first,
    );

    // -----------------------------------------------------------------------
    // 3) First scan: primary fails (scripted 500) -> fallback glm-5.4 ->
    //    gateway auto-verifies with gemini-4-argon -> agreed.
    // -----------------------------------------------------------------------
    navigator.push(
      MaterialPageRoute<void>(
        builder: (_) => ScanProcessingScreen(
          paths: <String>[imageFile.path],
          source: 'gallery',
          model: kScanE2ePrimaryModel,
        ),
      ),
    );
    await tester.pump(const Duration(milliseconds: 300));
    await _waitFor(
      tester,
      find.byKey(const Key('scan-review')),
      timeout: const Duration(seconds: 150),
      label: 'review after first scan',
    );

    final fallbackBadge = find.byKey(const Key('scan-fallback-badge'));
    expect(fallbackBadge, findsOneWidget);
    expect(find.text('استفاده از مدل جایگزین'), findsWidgets);
    final requestedA = _textOfKey(tester, 'scan-model-requested');
    final usedA = _textOfKey(tester, 'scan-model-used');
    expect(requestedA, contains(kScanE2ePrimaryModel));
    expect(usedA, contains(kScanE2eFallbackModel));
    expect(find.textContaining('تأییدشده توسط مدل بازبین'), findsWidgets);
    _note(
      'review A: requested="$requestedA" used="$usedA" fallback badge shown',
    );
    pass('review A shows fallback to glm-5.4 and verification agreed');

    final reviewList = find.byKey(const Key('scan-review'));

    // Verification card + warnings recorded from the real gateway result.
    await _reveal(
      tester,
      reviewList,
      find.byKey(const Key('scan-verification-badge')),
    );
    expect(
      find.descendant(
        of: find.byKey(const Key('scan-verification-badge')),
        matching: find.textContaining('تأییدشده توسط مدل بازبین'),
      ),
      findsOneWidget,
    );
    await _reveal(tester, reviewList, find.byKey(const Key('scan-warnings')));
    expect(find.byKey(const Key('scan-warnings')), findsOneWidget);
    expect(
      find.textContaining('از مدل جایگزین glm-5.4 استفاده شد'),
      findsWidgets,
      reason: 'gateway fallback warning should be part of the review warnings',
    );
    pass('review A shows verification card and gateway fallback warning');

    // Review item rows + inline bbox (row 1) / missing bbox (row 2).
    await _reveal(tester, reviewList, find.byKey(const Key('scan-item-0')));
    expect(find.byKey(const Key('scan-item-0')), findsOneWidget);
    expect(find.textContaining('زانویی ۹۰ درجه ۴ اینچ مانیسمان'), findsWidgets);
    expect(
      find.textContaining('۱٬۷۵۰٬۰۰۰'),
      findsWidgets,
      reason: 'item unit price should render in Persian digits',
    );
    await tester.tap(find.byKey(const Key('scan-item-0')));
    await _waitFor(
      tester,
      find.byKey(const Key('scan-bbox-sheet')),
      timeout: const Duration(seconds: 10),
      label: 'bbox sheet (row 1 has a bbox)',
    );
    expect(find.byKey(const Key('scan-bbox-overlay')), findsOneWidget);
    await _tapKey(tester, 'scan-bbox-close');
    await _waitForGone(tester, find.byKey(const Key('scan-bbox-sheet')));

    await _reveal(tester, reviewList, find.byKey(const Key('scan-item-1')));
    expect(find.byKey(const Key('scan-item-1')), findsOneWidget);
    await tester.tap(find.byKey(const Key('scan-item-1')));
    await _waitFor(
      tester,
      find.byKey(const Key('scan-bbox-sheet')),
      timeout: const Duration(seconds: 10),
      label: 'bbox sheet (row 2 has no bbox)',
    );
    expect(find.byKey(const Key('scan-bbox-overlay')), findsNothing);
    expect(find.byKey(const Key('scan-bbox-missing')), findsOneWidget);
    await _tapKey(tester, 'scan-bbox-close');
    await _waitForGone(tester, find.byKey(const Key('scan-bbox-sheet')));
    pass('review A item rows, bbox overlay and missing-region state render');

    // -----------------------------------------------------------------------
    // 4) History A: the first entry is persisted locally with its gateway
    //    metadata (fallback + verification agreed) and raw output.
    // -----------------------------------------------------------------------
    await tester.tap(find.byKey(const Key('scan-history-open')));
    await _waitFor(
      tester,
      find.byKey(const Key('scan-history-list')),
      timeout: const Duration(seconds: 20),
      label: 'history list (1 entry)',
    );
    Finder historyTiles() => find.byWidgetPredicate(
      (w) =>
          w.key is ValueKey<String> &&
          (w.key! as ValueKey<String>).value.startsWith('history-entry-'),
    );
    expect(historyTiles(), findsOneWidget);
    await tester.tap(historyTiles().first);
    await _waitFor(
      tester,
      find.byKey(const Key('scan-history-detail')),
      timeout: const Duration(seconds: 20),
      label: 'history detail A',
    );
    final detailList = find.byKey(const Key('history-detail-list'));
    await _reveal(
      tester,
      detailList,
      find.byKey(const Key('history-detail-hero')),
      delta: -300,
    );
    expect(
      find.textContaining('مدل استفاده‌شده: glm-5.4'),
      findsWidgets,
      reason: 'history A must record the used fallback model',
    );
    expect(
      find.textContaining('استفاده از مدل جایگزین'),
      findsWidgets,
      reason: 'history A must record that a fallback model was used',
    );
    await _reveal(
      tester,
      detailList,
      find.byKey(const Key('scan-verification-badge')),
    );
    expect(
      find.descendant(
        of: find.byKey(const Key('scan-verification-badge')),
        matching: find.textContaining('تأییدشده توسط مدل بازبین'),
      ),
      findsOneWidget,
    );
    await _reveal(
      tester,
      detailList,
      find.byKey(const Key('history-raw-output-toggle')),
    );
    expect(find.byKey(const Key('history-raw-output-toggle')), findsOneWidget);
    pass(
      'history records fallback + verification agreed + raw output for scan A',
    );

    navigator.pop(); // detail -> list
    await tester.pump(const Duration(milliseconds: 450));
    await _waitFor(
      tester,
      find.byKey(const Key('scan-history-list')),
      timeout: const Duration(seconds: 15),
      label: 'history list after detail A',
    );
    navigator.pop(); // list -> review A
    await tester.pump(const Duration(milliseconds: 450));
    await _waitFor(
      tester,
      find.byKey(const Key('scan-review')),
      timeout: const Duration(seconds: 15),
      label: 'review A after history',
    );

    // -----------------------------------------------------------------------
    // 5) Rescan with the primary model: now deepseek returns a CLEAN result,
    //    so the gateway must NOT call the verifier (asserted on the host log
    //    too). The previous attempt stays in history and is compared.
    // -----------------------------------------------------------------------
    await _tapKey(tester, 'scan-rescan', list: reviewList, delta: -340);
    await _pumpUntil(
      tester,
      () {
        if (find.byKey(const Key('scan-review')).evaluate().isEmpty)
          return false;
        if (find.byKey(const Key('scan-compare-card')).evaluate().isEmpty) {
          return false;
        }
        if (find
            .byKey(const Key('scan-fallback-badge'))
            .evaluate()
            .isNotEmpty) {
          return false;
        }
        final f = find.byKey(const Key('scan-model-used'));
        if (f.evaluate().isEmpty) return false;
        final widget = tester.widget(f.first);
        final text = widget is Text ? (widget.data ?? '') : '';
        return text.contains(kScanE2ePrimaryModel);
      },
      label: 'clean review B with comparison card',
      timeout: const Duration(seconds: 120),
    );
    final usedB = _textOfKey(tester, 'scan-model-used');
    var lastUsed = usedB;
    expect(usedB, contains(kScanE2ePrimaryModel));
    expect(find.byKey(const Key('scan-fallback-badge')), findsNothing);
    expect(find.textContaining('بررسی مجدد لازم نبود'), findsWidgets);
    expect(find.textContaining('تأییدشده توسط مدل بازبین'), findsNothing);
    expect(find.byKey(const Key('scan-compare-card')), findsOneWidget);
    _note('review B: used="$usedB" verification="not_needed" compare shown');
    pass(
      'rescan B is clean: no fallback, verifier not needed, compare card shown',
    );

    await _reveal(tester, reviewList, find.byKey(const Key('scan-item-0')));
    await tester.ensureVisible(find.byKey(const Key('scan-item-0')));
    await tester.pump(const Duration(milliseconds: 300));
    expect(
      find.descendant(
        of: find.byKey(const Key('scan-item-0')),
        matching: find.textContaining('بدون علامت بازبینی'),
      ),
      findsOneWidget,
      reason: 'clean scan items should not carry a review flag',
    );
    expect(find.byKey(const Key('scan-warnings')), findsNothing);
    pass('clean scan B rows are unflagged and no warnings card is shown');

    // -----------------------------------------------------------------------
    // 6) "Try another model": glm-5.3-flash returns clean JSON; because the
    //    used model is not the configured primary, the gateway auto-verifies
    //    with gemini-4-argon -> agreed.
    // -----------------------------------------------------------------------
    var expectedHistoryEntries = 2;
    if (_runAlternateModel) {
      expectedHistoryEntries = 3;
      await _tapKey(
        tester,
        'scan-try-another-model',
        list: reviewList,
        delta: -340,
      );
      await _waitFor(
        tester,
        find.byKey(const Key('scan-try-model-sheet')),
        timeout: const Duration(seconds: 15),
        label: 'try-another-model sheet',
      );
      final option = find.byKey(Key('scan-try-model-$_alternateModel'));
      await _waitFor(
        tester,
        option,
        timeout: const Duration(seconds: 10),
        label: 'alternate model option $_alternateModel',
      );
      await tester.ensureVisible(option);
      await tester.pump(const Duration(milliseconds: 250));
      await tester.tap(option);
      await _pumpUntil(
        tester,
        () {
          if (find.byKey(const Key('scan-review')).evaluate().isEmpty) {
            return false;
          }
          if (find.byKey(const Key('scan-compare-card')).evaluate().isEmpty) {
            return false;
          }
          final f = find.byKey(const Key('scan-model-used'));
          if (f.evaluate().isEmpty) return false;
          final widget = tester.widget(f.first);
          final text = widget is Text ? (widget.data ?? '') : '';
          return text.contains(_alternateModel) &&
              find.byKey(const Key('scan-fallback-badge')).evaluate().isEmpty;
        },
        label: 'review C with $_alternateModel',
        timeout: const Duration(seconds: 120),
      );
      final usedC = _textOfKey(tester, 'scan-model-used');
      lastUsed = usedC;
      expect(usedC, contains(_alternateModel));
      expect(find.byKey(const Key('scan-fallback-badge')), findsNothing);
      expect(find.textContaining('تأییدشده توسط مدل بازبین'), findsWidgets);
      expect(find.byKey(const Key('scan-compare-card')), findsOneWidget);
      _note('review C: used="$usedC" verification="agreed" (non-primary)');
      pass('"try another model" $_alternateModel runs and is verified agreed');
    }

    // -----------------------------------------------------------------------
    // 7) Open the real invoice editor from the (clean) review and issue the
    //    invoice: save -> PDF -> upload -> preview.
    // -----------------------------------------------------------------------
    // Use the value captured on the settled review rather than re-reading a
    // lazily built ListView child (it may be out of the viewport/cache after
    // the alternate-model rerun scrolled the review).
    expect(
      lastUsed,
      contains(_runAlternateModel ? _alternateModel : kScanE2ePrimaryModel),
    );
    await tester.tap(find.byKey(const Key('scan-open-editor')));
    await _waitFor(
      tester,
      find.byKey(const Key('editor-customer-name')),
      timeout: const Duration(seconds: 30),
      label: 'invoice editor',
    );
    // The field exists while the MaterialPageRoute push transition is still
    // running; ModalRoute ignores pointer events until the transition settles,
    // so wait before tapping the issue button.
    await tester.pump(const Duration(milliseconds: 700));
    expect(
      _fieldText(tester, 'editor-customer-name'),
      kScanE2eCustomerName,
      reason: 'scan customer name should be prefilled in the editor',
    );
    // The editor displays the phone with Persian digits (faDigits); normalize
    // before comparing with the canonical Latin E.164-style fixture value.
    expect(
      normalizeDigits(_fieldText(tester, 'editor-customer-phone')),
      kScanE2eCustomerPhone,
    );
    expect(
      _fieldText(tester, 'editor-number'),
      kScanE2eInvoiceNumber,
      reason: 'extracted invoice number should be prefilled in the editor',
    );
    _note('editor prefilled from scan: customer/phone/number verified');
    pass('editor opens from review with extracted customer, phone and number');

    final issueButton = find.byKey(const Key('editor-issue-pdf'));
    await tester.ensureVisible(issueButton);
    await tester.pump(const Duration(milliseconds: 200));
    await tester.tap(issueButton);
    await tester.pump(const Duration(milliseconds: 500));

    // Clean results should issue directly; if the app still asks for explicit
    // confirmation (review flag), confirm it so the rest of the path is driven,
    // and record the fact in the evidence (not silently ignored).
    var sawGate = false;
    final gate = find.byKey(const Key('editor-issue-gate-dialog'));
    final previewShare = find.byKey(const Key('preview-share'));
    await _pumpUntil(
      tester,
      () => gate.evaluate().isNotEmpty || previewShare.evaluate().isNotEmpty,
      label: 'issue gate dialog or invoice preview',
      timeout: const Duration(seconds: 90),
    );
    if (gate.evaluate().isNotEmpty) {
      sawGate = true;
      _note(
        'NOTE: issue confirmation gate appeared for a scan the mock marked '
        'clean; confirming explicitly to continue.',
      );
      await tester.tap(find.byKey(const Key('editor-issue-gate-confirm')));
      await _waitFor(
        tester,
        previewShare,
        timeout: const Duration(seconds: 120),
        label: 'invoice preview after gate confirm',
      );
    }
    await _waitFor(
      tester,
      previewShare,
      timeout: const Duration(seconds: 120),
      label: 'invoice preview',
    );
    _note(
      'preview reached (pdf generated & upload attempted by the editor); '
      'confirmation gate shown=$sawGate',
    );
    pass('editor issued the invoice and reached the preview screen');

    // -----------------------------------------------------------------------
    // 8) Verify persistence through the REAL API: issued invoice, items,
    //    totals, customer and uploaded PDF (pdf_url + %PDF- download).
    // -----------------------------------------------------------------------
    await _verifyPersistedInvoice(token);
    pass('real backend persisted issued invoice + uploaded PDF');

    // -----------------------------------------------------------------------
    // 9) History: 3 entries (or 2 without the alternate model); newest carries
    //    the user-edit snapshot from the issued invoice; oldest still carries
    //    the fallback/verification metadata.
    // -----------------------------------------------------------------------
    navigator.push(
      MaterialPageRoute<void>(builder: (_) => const ScanHistoryScreen()),
    );
    await tester.pump(const Duration(milliseconds: 400));
    await _waitFor(
      tester,
      find.byKey(const Key('scan-history-list')),
      timeout: const Duration(seconds: 20),
      label: 'history list after issue',
    );
    final historyList = find.byKey(const Key('scan-history-list'));
    expect(
      find.textContaining(
        '${faDigits(expectedHistoryEntries)} مورد ثبت شده است',
      ),
      findsWidgets,
      reason: 'history should contain $expectedHistoryEntries entries',
    );
    expect(historyTiles(), findsNWidgets(expectedHistoryEntries));
    pass(
      'history contains $expectedHistoryEntries entries (no rescan erased earlier ones)',
    );

    // Newest entry: issued invoice's user-edit snapshot + verification state.
    // With the alternate model it is "agreed" (verifier ran); without it the
    // newest scan is the clean primary B with "not_needed".
    await _reveal(tester, historyList, historyTiles().first);
    await tester.tap(historyTiles().first);
    await _waitFor(
      tester,
      find.byKey(const Key('scan-history-detail')),
      timeout: const Duration(seconds: 20),
      label: 'history detail (newest)',
    );
    final newestDetail = find.byKey(const Key('history-detail-list'));
    await _reveal(
      tester,
      newestDetail,
      find.byKey(const Key('history-detail-hero')),
    );
    expect(
      find.textContaining(
        _runAlternateModel ? _alternateModel : kScanE2ePrimaryModel,
      ),
      findsWidgets,
      reason: 'newest history entry should record the model used for it',
    );
    await _reveal(
      tester,
      newestDetail,
      find.byKey(const Key('scan-verification-badge')),
    );
    expect(
      find.descendant(
        of: find.byKey(const Key('scan-verification-badge')),
        matching: find.textContaining(
          _runAlternateModel
              ? 'تأییدشده توسط مدل بازبین'
              : 'بررسی مجدد لازم نبود',
        ),
      ),
      findsOneWidget,
    );
    await _reveal(
      tester,
      newestDetail,
      find.byKey(const Key('history-user-edit-0')),
    );
    expect(
      find.byKey(const Key('history-user-edit-0')),
      findsOneWidget,
      reason: 'issuing from the editor should append a user-edit snapshot',
    );
    pass(
      'newest history entry records issued-invoice user edit + verification',
    );

    navigator.pop(); // detail -> list
    await tester.pump(const Duration(milliseconds: 450));
    await _waitFor(
      tester,
      find.byKey(const Key('scan-history-list')),
      timeout: const Duration(seconds: 15),
      label: 'history list after newest detail',
    );

    // Oldest entry: still the fallback + agreed verification from scan A.
    await _reveal(tester, historyList, historyTiles().last);
    await tester.tap(historyTiles().last);
    await _waitFor(
      tester,
      find.byKey(const Key('scan-history-detail')),
      timeout: const Duration(seconds: 20),
      label: 'history detail (oldest/scan A)',
    );
    final oldestDetail = find.byKey(const Key('history-detail-list'));
    await _reveal(
      tester,
      oldestDetail,
      find.byKey(const Key('history-detail-hero')),
    );
    expect(find.textContaining('استفاده از مدل جایگزین'), findsWidgets);
    expect(find.textContaining('glm-5.4'), findsWidgets);
    await _reveal(
      tester,
      oldestDetail,
      find.byKey(const Key('scan-verification-badge')),
    );
    expect(
      find.descendant(
        of: find.byKey(const Key('scan-verification-badge')),
        matching: find.textContaining('تأییدشده توسط مدل بازبین'),
      ),
      findsOneWidget,
    );
    pass(
      'oldest history entry preserves fallback + verification agreed metadata',
    );

    _note(
      'RESULT: PASS — ${checks.length} assertion groups, '
      '${_runAlternateModel ? '3' : '2'} history entries, '
      'mock request order verified separately on the host',
    );
    for (var i = 0; i < checks.length; i++) {
      _note('  [${i + 1}] ${checks[i]}');
    }
  });
}
