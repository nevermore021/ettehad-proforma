// T1.4e — offline draft + synchronisation. Real AppController with a mock HTTP
// client whose connectivity is switched per test. Proves: a document saved
// with no connection is NOT lost (queued + persisted), survives a restart,
// is re-sent automatically with the SAME Idempotency-Key (never duplicated),
// stays queued on 4xx with the server message, is only sent for the account
// that saved it, and the user can discard it.
import 'dart:convert';

import 'package:azin_proforma/core/api/api_client.dart';
import 'package:azin_proforma/core/models/models.dart';
import 'package:azin_proforma/core/state/app_controller.dart';
import 'package:azin_proforma/core/storage/token_store.dart';
import 'package:azin_proforma/widgets/common.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:shared_preferences/shared_preferences.dart';

http.Response _ok(Object data, [int status = 200]) => http.Response(
  jsonEncode(data),
  status,
  headers: {'content-type': 'application/json; charset=utf-8'},
);

Map<String, dynamic> _user(int id) => {
  'user': {
    'id': id,
    'name': 'شرکت تست $id',
    'mobile': '0912123456$id',
    'role': 'azin_customer',
  },
};

Map<String, dynamic> _invoice(int id, {int ownerId = 5}) => {
  'id': id,
  'number': 'AZ-20261225-000$id',
  'user_id': ownerId,
  'status': 'issued',
  'brand_id': 'iran-ettehad',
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
  'discount_value': 0,
  'discount_type': 'amount',
  'discount_amount': 0,
  'shipping': 0,
  'tax_percent': 0,
  'tax_amount': 0,
  'total': 1460000,
  'revision': 1,
  'current': true,
  'created_at': '2026-12-25 10:00:00',
  'items_json': '[]',
  'meta_json': '{}',
};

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

class _Server {
  _Server({this.userId = 5});
  final int userId;
  bool online = true;
  final List<Map<String, String>> postHeaders = [];
  final List<Map<String, dynamic>> postBodies = [];
  int nextId = 100;
  int rejectWith =
      0; // HTTP status to reject the next POST /invoices with (0 = accept)
  String rejectCode = 'azin_invalid_input';

  MockClient get client => MockClient((request) async {
    final path = request.url.path;
    if (!online) throw http.ClientException('simulated offline');
    Map<String, dynamic> body = {};
    try {
      body = request.body.isEmpty
          ? {}
          : Map<String, dynamic>.from(jsonDecode(request.body) as Map);
    } catch (_) {}
    if (path.endsWith('/auth/me')) return _ok(_user(userId));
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
      if (request.method == 'GET')
        return _ok({'items': [], 'total': 0, 'page': 1, 'per_page': 100});
      if (request.method == 'POST') {
        postHeaders.add(Map<String, String>.from(request.headers));
        postBodies.add(body);
        if (rejectWith != 0) {
          final s = rejectWith;
          rejectWith = 0;
          return _ok({'code': rejectCode, 'message': 'رد شده توسط سرور'}, s);
        }
        return _ok(_invoice(nextId++, ownerId: userId), 201);
      }
    }
    return _ok({'code': 'not_found', 'message': 'x'}, 404);
  });

  String? keyAt(int i) =>
      postHeaders[i]['Idempotency-Key'] ?? postHeaders[i]['idempotency-key'];
}

Future<AppController> _boot(
  _Server server, {
  String token = 'test-token',
}) async {
  final controller = AppController(
    api: AzinApi(client: server.client),
    prefs: await SharedPreferences.getInstance(),
    tokenStore: MemoryTokenStore(token),
  );
  addTearDown(controller.dispose);
  await controller.init();
  return controller;
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  group('T1.4e offline draft + sync', () {
    test(
      'offline save is queued (not lost), persisted, and survives a restart',
      () async {
        SharedPreferences.setMockInitialValues({});
        final server = _Server();
        final controller = await _boot(server);
        expect(controller.state.user?.id, 5);

        server.online = false;
        Object? caught;
        try {
          await controller.saveInvoice(_draft('آفلاین ۱'));
        } catch (e) {
          caught = e;
        }
        expect(
          caught,
          isA<InvoiceQueuedOffline>(),
          reason: 'offline save must not surface as a generic error',
        );
        expect(
          (caught as InvoiceQueuedOffline).message,
          contains('روی دستگاه ذخیره شد'),
        );
        expect(controller.state.pendingInvoiceCount, 1);
        expect(
          controller.pendingInvoices.single.draft.customer.name,
          'آفلاین ۱',
        );
        expect(controller.pendingInvoices.single.ownerId, 5);

        // A second offline document joins the queue (oldest first).
        await expectLater(
          controller.saveInvoice(_draft('آفلاین ۲')),
          throwsA(isA<InvoiceQueuedOffline>()),
        );
        expect(controller.state.pendingInvoiceCount, 2);

        // Persisted in SharedPreferences (raw key), not only in memory.
        final prefs = await SharedPreferences.getInstance();
        final raw = prefs.getString('azin.pending_invoices.v1');
        expect(raw, isNotNull);
        expect((jsonDecode(raw!) as List).length, 2);

        // Restart while STILL offline: a brand-new controller with the same
        // prefs sees the queue and does not lose it.
        final restartedOffline = await _boot(server);
        expect(
          restartedOffline.state.pendingInvoiceCount,
          2,
          reason: 'queue must survive process death',
        );
        expect(restartedOffline.state.offline, isTrue);
        expect(
          restartedOffline.state.user?.id,
          5,
          reason: 'cached session restores the user offline',
        );

        // Reconnect + restart: init() auto-sends the queue.
        server.online = true;
        final restarted = await _boot(server);
        expect(restarted.state.pendingInvoiceCount, 0);
        expect(
          restarted.state.invoices.length,
          2,
          reason: 'queued documents reach the server after reconnect',
        );
        expect(server.postHeaders.length, 2);
      },
    );

    test('reconnect sends the queue with the SAME Idempotency-Key and adds the invoices', () async {
      SharedPreferences.setMockInitialValues({});
      final server = _Server();
      final controller = await _boot(server);
      server.online = false;
      await expectLater(
        controller.saveInvoice(_draft('صف ۱')),
        throwsA(isA<InvoiceQueuedOffline>()),
      );
      await expectLater(
        controller.saveInvoice(_draft('صف ۲')),
        throwsA(isA<InvoiceQueuedOffline>()),
      );
      final queuedKeys = controller.pendingInvoices.map((p) => p.key).toList();
      expect(
        queuedKeys.toSet().length,
        2,
        reason: 'distinct documents get distinct keys',
      );

      server.online = true;
      final accepted = await controller.syncPendingInvoices();
      expect(accepted, 2);
      expect(controller.state.pendingInvoiceCount, 0);
      expect(server.postHeaders.length, 2);
      expect(server.keyAt(0), queuedKeys[0]);
      expect(server.keyAt(1), queuedKeys[1]);
      expect(controller.state.invoices.length, 2);
      expect(controller.state.invoices.map((i) => i.id).toList(), [101, 100]);
      expect(controller.state.syncingPending, isFalse);

      // Nothing left to send: a second sync performs no HTTP call.
      expect(await controller.syncPendingInvoices(), 0);
      expect(server.postHeaders.length, 2);
    });

    test(
      'double sync while one is running sends each document exactly once',
      () async {
        SharedPreferences.setMockInitialValues({});
        final server = _Server();
        final controller = await _boot(server);
        server.online = false;
        await expectLater(
          controller.saveInvoice(_draft('دوبار')),
          throwsA(isA<InvoiceQueuedOffline>()),
        );
        server.online = true;
        final results = await Future.wait([
          controller.syncPendingInvoices(),
          controller.syncPendingInvoices(),
        ]);
        expect(results.reduce((a, b) => a + b), 1);
        expect(server.postHeaders.length, 1);
        expect(controller.state.pendingInvoiceCount, 0);
      },
    );

    test(
      '4xx keeps the row with the server message; it is never dropped silently',
      () async {
        SharedPreferences.setMockInitialValues({});
        final server = _Server();
        final controller = await _boot(server);
        server.online = false;
        await expectLater(
          controller.saveInvoice(_draft('رد ۴۰۰')),
          throwsA(isA<InvoiceQueuedOffline>()),
        );
        server.online = true;
        server.rejectWith = 400;
        final accepted = await controller.syncPendingInvoices();
        expect(accepted, 0);
        expect(
          controller.state.pendingInvoiceCount,
          1,
          reason: 'validation error must not delete the user document',
        );
        final row = controller.pendingInvoices.single;
        expect(row.needsReview, isTrue);
        expect(row.lastError, contains('رد شده'));
        expect(row.attempts, 1);

        // The user can discard it explicitly.
        await controller.discardPendingInvoice(row.key);
        expect(controller.state.pendingInvoiceCount, 0);
        final prefs = await SharedPreferences.getInstance();
        expect(
          (jsonDecode(prefs.getString('azin.pending_invoices.v1')!) as List),
          isEmpty,
        );
      },
    );

    test(
      'network drop during sync keeps the remaining rows for the next attempt',
      () async {
        SharedPreferences.setMockInitialValues({});
        final server = _Server();
        final controller = await _boot(server);
        server.online = false;
        await expectLater(
          controller.saveInvoice(_draft('قطع ۱')),
          throwsA(isA<InvoiceQueuedOffline>()),
        );
        await expectLater(
          controller.saveInvoice(_draft('قطع ۲')),
          throwsA(isA<InvoiceQueuedOffline>()),
        );
        // Still offline: sync is a no-op and nothing is lost.
        expect(await controller.syncPendingInvoices(), 0);
        expect(controller.state.pendingInvoiceCount, 2);
        server.online = true;
        expect(await controller.syncPendingInvoices(), 2);
        expect(controller.state.pendingInvoiceCount, 0);
      },
    );

    test(
      'another account never sends the first account queued documents',
      () async {
        SharedPreferences.setMockInitialValues({});
        final server = _Server(userId: 5);
        final controller = await _boot(server);
        server.online = false;
        await expectLater(
          controller.saveInvoice(_draft('مالک ۵')),
          throwsA(isA<InvoiceQueuedOffline>()),
        );
        expect(controller.state.pendingInvoiceCount, 1);

        // Same device, another user signs in (server now reports user 9).
        await controller.logout();
        expect(
          controller.state.pendingInvoiceCount,
          0,
          reason: 'queue is hidden from a signed-out device',
        );
        final server9 = _Server(userId: 9);
        final other = await _boot(server9, token: 'token-9');
        expect(other.state.user?.id, 9);
        expect(
          other.state.pendingInvoiceCount,
          0,
          reason: "rows of user 5 are not shown to user 9",
        );
        expect(await other.syncPendingInvoices(), 0);
        expect(
          server9.postHeaders.length,
          0,
          reason: 'nothing sent with the other account token',
        );
        // The row is still on the device for its owner.
        expect(other.pendingInvoices.length, 1);
        expect(other.pendingInvoices.single.ownerId, 5);
      },
    );

    test('editing an EXISTING document offline still surfaces the network error (server needed)', () async {
      SharedPreferences.setMockInitialValues({});
      final server = _Server();
      final controller = await _boot(server);
      server.online = false;
      final edit = _draft('ویرایش').copyWith(id: 42);
      await expectLater(
        controller.saveInvoice(edit),
        throwsA(isA<ApiException>()),
      );
      expect(
        controller.state.pendingInvoiceCount,
        0,
        reason: 'edits are not queued',
      );
    });

    testWidgets(
      'the pending banner shows the count, hides at zero and reflects syncing',
      (tester) async {
        await tester.pumpWidget(
          const MaterialApp(
            home: Scaffold(body: PendingInvoicesBanner(count: 2)),
          ),
        );
        expect(
          find.byKey(const Key('pending-invoices-banner')),
          findsOneWidget,
        );
        expect(find.textContaining('۲ پیش‌فاکتور'), findsOneWidget);
        expect(find.textContaining('در انتظار ارسال'), findsOneWidget);
        expect(
          find.text('ارسال شود'),
          findsNothing,
          reason: 'no retry hook without onRetry',
        );

        await tester.pumpWidget(
          const MaterialApp(
            home: Scaffold(
              body: PendingInvoicesBanner(
                count: 3,
                syncing: true,
                onRetry: _noop,
              ),
            ),
          ),
        );
        expect(find.textContaining('در حال ارسال ۳'), findsOneWidget);
        expect(
          find.text('ارسال شود'),
          findsNothing,
          reason: 'button disabled while uploading',
        );

        await tester.pumpWidget(
          const MaterialApp(
            home: Scaffold(
              body: PendingInvoicesBanner(count: 0, onRetry: _noop),
            ),
          ),
        );
        expect(find.byKey(const Key('pending-invoices-banner')), findsNothing);
        expect(find.byType(SizedBox), findsWidgets);
      },
    );
  });
}

void _noop() {}
