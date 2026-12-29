// Independent Flutter audit (branch audit/v3.0.0-final) — regression tests.
//
// Every test in this file corresponds to a finding in
// docs/final-audit/workstreams/flutter.md. They exercise the REAL
// AppController / screens; only the HTTP boundary is mocked (MockClient).
// The tests that originally failed are marked "(regression)".
import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:azin_proforma/app.dart';
import 'package:azin_proforma/core/api/api_client.dart';
import 'package:azin_proforma/core/models/models.dart';
import 'package:azin_proforma/core/providers.dart';
import 'package:azin_proforma/core/services/update_service.dart';
import 'package:azin_proforma/core/state/app_controller.dart';
import 'package:azin_proforma/core/state/app_state.dart';
import 'package:azin_proforma/core/storage/token_store.dart';
import 'package:azin_proforma/core/utils/app_version.dart';
import 'package:azin_proforma/core/utils/formatters.dart';
import 'package:azin_proforma/core/theme/app_theme.dart';
import 'package:azin_proforma/features/invoices/invoice_editor_screen.dart';
import 'package:azin_proforma/features/leads/lead_screen.dart';
import 'package:azin_proforma/features/more/about_screen.dart';
import 'package:azin_proforma/features/more/more_screen.dart';
import 'package:flutter/material.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'v2_ui_helpers.dart';

// ---------------------------------------------------------------------------
// Mock server used by the controller-level tests.
// ---------------------------------------------------------------------------

Map<String, dynamic> _userJson(int id) => {
  'user': {
    'id': id,
    'name': 'شرکت تست $id',
    'mobile': '0912123456$id',
    'role': 'azin_customer',
  },
};

Map<String, dynamic> _invoiceJson({
  int id = 77,
  int revision = 3,
  int rootId = 70,
  int supersedes = 72,
  bool current = false,
}) => {
  'id': id,
  'number': 'AZ-20261228-0077',
  'user_id': 5,
  'status': 'issued',
  'currency': 'IRT',
  'brand_id': 'iran-ettehad',
  'brand_name': 'ایران اتصال',
  'price_list_version': '1',
  'customer': {'name': 'مشتری', 'phone': '09120000000', 'address': ''},
  'items': [
    {
      'description': 'زانویی ۹۰ درجه',
      'size': '6',
      'spec': 'درزدار سنگین',
      'quantity': 1,
      'unit': 'عدد',
      'unit_price': 1460000,
      'total': 1460000,
    },
  ],
  'subtotal': 1460000,
  'discount': 0,
  'discount_type': 'amount',
  'discount_amount': 0,
  'shipping': 0,
  'tax_percent': 0,
  'tax_amount': 0,
  'total': 1460000,
  'notes': '',
  'valid_until': null,
  'source': 'manual',
  'pdf_url': '',
  'meta': {},
  'revision': revision,
  'root_invoice_id': rootId,
  'supersedes_id': supersedes,
  'is_current': current,
  'issued_at': '2026-12-24T12:00:00+00:00',
  'locked_at': '2026-12-24T12:00:00+00:00',
  'created_at': '2026-12-24T12:00:00+00:00',
  'updated_at': '2026-12-28T12:00:00+00:00',
};

class _AuditServer {
  _AuditServer({this.userId = 5, this.invoices = const []});

  final int userId;
  final List<Map<String, dynamic>> invoices;
  bool online = true;

  /// When true every authenticated route answers 401, like an expired token.
  bool unauthorized = false;
  final List<Map<String, String>> postHeaders = [];
  final List<Map<String, dynamic>> postBodies = [];
  int nextId = 500;

  http.Response _ok(Object data, [int status = 200]) => http.Response(
    jsonEncode(data),
    status,
    headers: {'content-type': 'application/json; charset=utf-8'},
  );

  MockClient get client => MockClient((request) async {
    if (!online) throw http.ClientException('simulated offline');
    final path = request.url.path;
    Map<String, dynamic> body = {};
    try {
      body = request.body.isEmpty
          ? {}
          : Map<String, dynamic>.from(jsonDecode(request.body) as Map);
    } catch (_) {}
    // Record invoice creation attempts even when they are rejected (401), so
    // tests can prove what was actually sent to the server.
    final isCreate = request.method == 'POST' && path.endsWith('/invoices');
    if (isCreate) {
      postHeaders.add(Map<String, String>.from(request.headers));
      postBodies.add(body);
    }
    if (unauthorized) {
      return _ok({
        'code': 'azin_unauthorized',
        'message': 'نشست شما معتبر نیست؛ دوباره وارد شوید.',
      }, 401);
    }
    if (path.endsWith('/auth/me')) return _ok(_userJson(userId));
    if (path.endsWith('/app/config')) {
      return _ok({
        'catalog': {},
        'models': {},
        'remote_ai': {'enabled': false},
      });
    }
    if (path.endsWith('/brands')) return _ok({'items': []});
    if (path.endsWith('/notifications')) return _ok({'items': []});
    if (path.endsWith('/invoices')) {
      if (request.method == 'GET') {
        return _ok({
          'items': invoices,
          'total': invoices.length,
          'page': 1,
          'per_page': 100,
        });
      }
      if (request.method == 'POST') {
        return _ok(_invoiceJson(id: nextId++, current: true), 201);
      }
    }
    return _ok({'code': 'not_found', 'message': 'x'}, 404);
  });

  String? keyAt(int index) =>
      postHeaders[index]['Idempotency-Key'] ??
      postHeaders[index]['idempotency-key'];
}

InvoiceDraft _draft(String name) => InvoiceDraft(
  status: 'issued',
  brandId: 'iran-ettehad',
  brandName: 'ایران اتصال',
  customer: CustomerInfo(name: name, phone: '09120000000'),
  items: const [
    InvoiceItem(
      description: 'زانویی ۹۰ درجه',
      size: '6',
      spec: 'درزدار سنگین',
      quantity: 1,
      unitPrice: 1460000,
    ),
  ],
);

Future<AppController> _boot(
  _AuditServer server, {
  String token = 'audit-token',
  MemoryTokenStore? store,
}) async {
  final controller = AppController(
    api: AzinApi(client: server.client),
    prefs: await SharedPreferences.getInstance(),
    tokenStore: store ?? MemoryTokenStore(token),
  );
  addTearDown(controller.dispose);
  await controller.init();
  return controller;
}

Future<SharedPreferences> _freshPrefs() async {
  SharedPreferences.setMockInitialValues({});
  return SharedPreferences.getInstance();
}

// ---------------------------------------------------------------------------
// Minimal RTL MaterialApp host for the pieces that need a custom controller.
// ---------------------------------------------------------------------------

Future<void> _pumpHost(
  WidgetTester tester,
  AppController controller,
  Widget home, {
  Size size = const Size(393, 873),
  List<Override> extraOverrides = const [],
}) async {
  tester.view.devicePixelRatio = 1.0;
  tester.view.physicalSize = size;
  addTearDown(tester.view.reset);
  final prefs = await SharedPreferences.getInstance();
  await tester.pumpWidget(
    ProviderScope(
      overrides: [
        sharedPreferencesProvider.overrideWithValue(prefs),
        appControllerProvider.overrideWith((ref) => controller),
        ...extraOverrides,
      ],
      child: MaterialApp(
        debugShowCheckedModeBanner: false,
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
        builder: (context, child) => Directionality(
          textDirection: TextDirection.rtl,
          child: child ?? const SizedBox.shrink(),
        ),
        home: home,
      ),
    ),
  );
  await tester.pump();
  await tester.pump(const Duration(milliseconds: 100));
}

/// Lead form controller whose server call stays pending so a second tap lands
/// while the first request is still in flight.
class _SlowLeadController extends FakeAppController {
  _SlowLeadController(super.initial, super.prefs);

  final Completer<LeadResult> completer = Completer<LeadResult>();
  int calls = 0;

  @override
  Future<LeadResult> submitLead(LeadDraft draft) {
    calls += 1;
    return completer.future;
  }
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  // Widget tests use the real bundled Vazirmatn font, like the app. Without
  // it the wide fallback test font overflows unrelated rows (false positives).
  setUpAll(loadVazirmatnFont);

  group('F-CACHE-01 — invoice cache keeps revision/lock metadata', () {
    test('cached invoice keeps revision, chain ids, is_current, issued/locked dates', () async {
      final prefs = await _freshPrefs();
      final server = _AuditServer(
        invoices: [
          _invoiceJson(
            id: 77,
            revision: 3,
            rootId: 70,
            supersedes: 72,
            current: false,
          ),
        ],
      );
      final controller = await _boot(server);
      expect(controller.state.invoices, hasLength(1));
      final live = controller.state.invoices.single;
      expect(live.revision, 3);
      expect(live.rootInvoiceId, 70);
      expect(live.supersedesId, 72);
      expect(live.isCurrent, isFalse);
      expect(live.issuedAt, isNotNull);
      expect(live.lockedAt, isNotNull);

      // The raw persisted row must contain what the parser needs on restart.
      final raw = prefs.getString('azin.cache.invoices.v1.5');
      expect(raw, isNotNull);
      final cached = (jsonDecode(raw!) as List).single as Map<String, dynamic>;
      expect(cached['revision'], 3, reason: 'cache dropped revision');
      expect(
        cached['root_invoice_id'],
        70,
        reason: 'cache dropped root_invoice_id',
      );
      expect(
        cached['supersedes_id'],
        72,
        reason: 'cache dropped supersedes_id',
      );
      expect(cached['is_current'], isFalse, reason: 'cache dropped is_current');
      expect(cached['issued_at'], isNotNull, reason: 'cache dropped issued_at');
      expect(cached['locked_at'], isNotNull, reason: 'cache dropped locked_at');

      // Restart offline: the cached row must still be the same revision.
      server.online = false;
      final restarted = await _boot(server);
      final cachedInvoice = restarted.state.invoices.single;
      expect(cachedInvoice.id, 77);
      expect(cachedInvoice.revision, 3);
      expect(cachedInvoice.rootInvoiceId, 70);
      expect(cachedInvoice.supersedesId, 72);
      expect(cachedInvoice.isCurrent, isFalse);
      expect(cachedInvoice.issuedAt, isNotNull);
      expect(cachedInvoice.lockedAt, isNotNull);
    });
  });

  group('F-INV-01 — offline double-save must not duplicate a document', () {
    test('two identical offline saves produce ONE queued row and ONE posted key', () async {
      await _freshPrefs();
      final server = _AuditServer();
      final controller = await _boot(server);
      expect(controller.state.user?.id, 5);

      server.online = false;
      final draft = _draft('آفلاین تکراری');
      Object? first;
      Object? second;
      try {
        await controller.saveInvoice(draft);
      } catch (e) {
        first = e;
      }
      try {
        await controller.saveInvoice(draft);
      } catch (e) {
        second = e;
      }
      expect(first, isA<InvoiceQueuedOffline>());
      expect(second, isA<InvoiceQueuedOffline>());
      expect(
        controller.state.pendingInvoiceCount,
        1,
        reason:
            'a repeated save of the same payload must not enqueue a duplicate',
      );
      final firstQueued = (first as InvoiceQueuedOffline).pending;
      final secondQueued = (second as InvoiceQueuedOffline).pending;
      expect(
        secondQueued.key,
        firstQueued.key,
        reason: 'the queued row keeps its stable Idempotency-Key',
      );

      server.online = true;
      final accepted = await controller.syncPendingInvoices();
      expect(accepted, 1);
      expect(server.postHeaders, hasLength(1));
      expect(server.keyAt(0), firstQueued.key);
      expect(controller.state.invoices, hasLength(1));
      expect(controller.state.pendingInvoiceCount, 0);

      // After the queued row reached the server, a NEW identical document is a
      // new document and gets a fresh key (the old key was retired).
      server.online = false;
      Object? third;
      try {
        await controller.saveInvoice(draft);
      } catch (e) {
        third = e;
      }
      expect(third, isA<InvoiceQueuedOffline>());
      expect(
        (third as InvoiceQueuedOffline).pending.key,
        isNot(firstQueued.key),
        reason: 'retired idempotency key must not be reused for a new document',
      );
      server.online = true;
      expect(await controller.syncPendingInvoices(), 1);
      expect(server.postHeaders, hasLength(2));
      expect(controller.state.invoices, hasLength(2));
    });

    test('discarding a queued row retires its key', () async {
      await _freshPrefs();
      final server = _AuditServer();
      final controller = await _boot(server);
      server.online = false;
      final draft = _draft('حذف صف');
      Object? caught;
      try {
        await controller.saveInvoice(draft);
      } catch (e) {
        caught = e;
      }
      final queued = (caught as InvoiceQueuedOffline).pending;
      await controller.discardPendingInvoice(queued.key);
      expect(controller.state.pendingInvoiceCount, 0);

      Object? again;
      try {
        await controller.saveInvoice(draft);
      } catch (e) {
        again = e;
      }
      expect(again, isA<InvoiceQueuedOffline>());
      expect((again as InvoiceQueuedOffline).pending.key, isNot(queued.key));
    });
  });

  group('F-AUTH-01 — 401 clears the expired session', () {
    test(
      'refreshInvoices 401 ends the session and clears the stored token',
      () async {
        final prefs = await _freshPrefs();
        final server = _AuditServer();
        final store = MemoryTokenStore('audit-token');
        final controller = await _boot(server, store: store);
        expect(controller.isAuthenticated, isTrue);

        server.unauthorized = true;
        await expectLater(
          controller.refreshInvoices(),
          throwsA(
            isA<ApiException>().having((e) => e.statusCode, 'statusCode', 401),
          ),
        );
        expect(
          controller.state.user,
          isNull,
          reason: 'expired session must return the user to the login screen',
        );
        expect(controller.isAuthenticated, isFalse);
        expect(await store.read(), isNull);
        expect(prefs.getString('azin.cache.user.v1'), isNull);
      },
    );

    test(
      'saveInvoice 401 ends the session and does not queue the draft',
      () async {
        await _freshPrefs();
        final server = _AuditServer();
        final controller = await _boot(server);
        server.unauthorized = true;
        await expectLater(
          controller.saveInvoice(_draft('منقضی')),
          throwsA(
            isA<ApiException>().having((e) => e.statusCode, 'statusCode', 401),
          ),
        );
        expect(controller.state.user, isNull);
        expect(controller.isAuthenticated, isFalse);
        expect(controller.pendingInvoices, isEmpty);
        expect(controller.state.pendingInvoiceCount, 0);
      },
    );

    test(
      'syncPendingInvoices 401 ends the session but keeps the queued row',
      () async {
        await _freshPrefs();
        final server = _AuditServer();
        final controller = await _boot(server);
        server.online = false;
        await expectLater(
          controller.saveInvoice(_draft('صف منقضی')),
          throwsA(isA<InvoiceQueuedOffline>()),
        );
        expect(controller.state.pendingInvoiceCount, 1);
        server.online = true;
        server.unauthorized = true;
        final accepted = await controller.syncPendingInvoices();
        expect(accepted, 0);
        expect(controller.state.user, isNull);
        expect(controller.isAuthenticated, isFalse);
        expect(
          controller.pendingInvoices,
          hasLength(1),
          reason: 'the queued document stays on the device for its owner',
        );
        expect(controller.state.pendingInvoiceCount, 0);
        expect(controller.state.syncingPending, isFalse);
        expect(server.postHeaders, hasLength(1));
        // No server message was written as if the document were invalid.
        expect(controller.pendingInvoices.single.needsReview, isFalse);
      },
    );
  });

  group('F-UI-01 — version shown in More/About', () {
    test('kAppVersion/kAppBuild stay in sync with pubspec.yaml', () {
      final pubspec = File('pubspec.yaml').readAsStringSync();
      final match = RegExp(
        r'^version:\s*(\d+\.\d+\.\d+)\+(\d+)\s*$',
        multiLine: true,
      ).firstMatch(pubspec);
      expect(
        match,
        isNotNull,
        reason: 'pubspec.yaml must declare version:x.y.z+n',
      );
      expect(kAppVersion, match!.group(1));
      expect(kAppBuild, int.parse(match.group(2)!));
    });

    testWidgets(
      'MoreScreen shows the real app version when update check has no status',
      (tester) async {
        await pumpScreen(
          tester,
          size: const Size(393, 873),
          home: const MoreScreen(),
        );
        expect(
          find.textContaining('نسخه فعلی ${faDigits(kAppVersion)}'),
          findsOneWidget,
        );
        expect(find.textContaining('نسخه فعلی ۲.۰.۰'), findsNothing);
        expect(find.textContaining('نسخه ۲.۰.۰'), findsNothing);
      },
    );

    testWidgets('AboutScreen shows the real app version, not 2.0.0', (
      tester,
    ) async {
      await pumpScreen(
        tester,
        size: const Size(393, 873),
        home: const AboutScreen(),
      );
      await tester.scrollUntilVisible(
        find.textContaining('نسخه '),
        300,
        scrollable: find.byType(Scrollable).first,
      );
      expect(
        find.textContaining('نسخه ${faDigits(kAppVersion)}'),
        findsOneWidget,
      );
      expect(find.textContaining('۲٫۰٫۰'), findsNothing);
      expect(find.textContaining('۲.۰.۰'), findsNothing);
    });
  });

  group('F-UI-02 — expired draft validity date picker', () {
    testWidgets(
      'opening the calendar for a draft whose validity date has passed does not throw',
      (tester) async {
        final expired = sampleDraft()
          ..validUntil = DateTime.now().subtract(const Duration(days: 5));
        await pumpScreen(
          tester,
          size: const Size(393, 873),
          home: InvoiceEditorScreen(initialDraft: expired),
        );
        await tester.scrollUntilVisible(
          find.byTooltip('انتخاب تاریخ'),
          300,
          scrollable: find.byType(Scrollable).first,
        );
        await tester.pump();
        await tester.tap(find.byTooltip('انتخاب تاریخ'));
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 350));
        final error = tester.takeException();
        expect(
          error,
          isNull,
          reason:
              'showDatePicker must not assert on an expired initialDate: $error',
        );
        expect(find.byType(DatePickerDialog), findsOneWidget);
      },
    );
  });

  group('F-UI-03 — lead form double submit', () {
    testWidgets('two taps while the request is in flight send one request', (
      tester,
    ) async {
      final prefs = await _freshPrefs();
      final controller = _SlowLeadController(buildSignedInState(), prefs);
      await _pumpHost(tester, controller, const LeadScreen());
      await tester.enterText(
        find.byKey(const Key('lead-mobile')),
        '09121234567',
      );
      await tester.pump();
      await tester.scrollUntilVisible(
        find.byKey(const Key('lead-submit')),
        300,
        scrollable: find.byType(Scrollable).first,
      );
      await tester.pump();

      await tester.tap(find.byKey(const Key('lead-submit')));
      await tester.tap(find.byKey(const Key('lead-submit')));
      await tester.pump();
      expect(
        controller.calls,
        1,
        reason: 'a second tap before the first response must be ignored',
      );
      controller.completer.complete(
        const LeadResult(id: 7, status: 'pending', message: 'ثبت شد'),
      );
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 100));
      expect(controller.calls, 1);
    });
  });

  group('F-UI-04 — session end closes pushed screens', () {
    testWidgets(
      'when the signed-in user is cleared, a pushed route is popped and auth shows',
      (tester) async {
        final prefs = await _freshPrefs();
        final controller = FakeAppController(buildSignedInState(), prefs);
        final tempDir = Directory.systemTemp.createTempSync(
          'azin_audit_model_',
        );
        addTearDown(() => tempDir.deleteSync(recursive: true));
        // Asset loading needs real async I/O; inside the fake-async test zone it
        // would hang, so build the real (bundle-backed) manager in runAsync.
        final manager = (await tester.runAsync(
          () => buildTestModelManager(prefs, tempDir),
        ))!;
        tester.view.devicePixelRatio = 1.0;
        tester.view.physicalSize = const Size(393, 873);
        addTearDown(tester.view.reset);
        await tester.pumpWidget(
          ProviderScope(
            overrides: [
              sharedPreferencesProvider.overrideWithValue(prefs),
              appControllerProvider.overrideWith((ref) => controller),
              modelManagerProvider.overrideWith((ref) => manager),
              updateControllerProvider.overrideWith(
                (ref) => buildUpdateController(),
              ),
            ],
            child: MaterialApp(
              theme: AppTheme.dark(),
              locale: const Locale('fa', 'IR'),
              supportedLocales: const [Locale('fa', 'IR'), Locale('en', 'US')],
              localizationsDelegates: const [
                GlobalMaterialLocalizations.delegate,
                GlobalWidgetsLocalizations.delegate,
                GlobalCupertinoLocalizations.delegate,
              ],
              builder: (context, child) => Directionality(
                textDirection: TextDirection.rtl,
                child: child ?? const SizedBox.shrink(),
              ),
              home: const RootGate(),
            ),
          ),
        );
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 500));
        expect(find.byKey(const Key('main-pages')), findsOneWidget);

        final navigator = tester.state<NavigatorState>(
          find.byType(Navigator).first,
        );
        navigator.push(
          MaterialPageRoute<void>(
            builder: (_) => const Scaffold(body: Center(child: Text('pushed'))),
          ),
        );
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 500));
        expect(find.text('pushed'), findsOneWidget);

        // Simulate an expired session: the controller clears the user (as
        // AppController does on a 401). RootGate returns to auth and must not
        // leave the pushed screen on top of the login screen.
        controller.setState(
          controller.state.copyWith(
            clearUser: true,
            errorMessage: 'نشست شما منقضی شده است.',
          ),
        );
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 600));
        // The pop started in the post-frame callback; give the route exit
        // transition its frames to complete and unmount the popped screen.
        await tester.pump(const Duration(milliseconds: 400));
        await tester.pump(const Duration(milliseconds: 400));
        expect(find.byKey(const Key('auth-screen')), findsOneWidget);
        expect(find.text('pushed'), findsNothing);
      },
    );
  });
}
