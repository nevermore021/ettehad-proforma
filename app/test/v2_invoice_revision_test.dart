import 'dart:convert';

import 'package:azin_proforma/core/api/api_client.dart';
import 'package:azin_proforma/core/models/models.dart';
import 'package:azin_proforma/core/state/app_controller.dart';
import 'package:azin_proforma/core/storage/token_store.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:shared_preferences/shared_preferences.dart';

Map<String, dynamic> _invoiceJson({
  int id = 7,
  String number = 'AZ-20261224-0007',
  String status = 'issued',
  int revision = 1,
  int rootId = 7,
  int supersedes = 0,
  bool current = true,
}) => {
  'id': id,
  'number': number,
  'user_id': 5,
  'status': status,
  'currency': 'IRT',
  'brand_id': 'iran-ettehad',
  'brand_name': 'ایران اتصال',
  'price_list_version': '1',
  'customer': {'name': 'شرکت تست', 'phone': '09121234567', 'address': ''},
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
  'issued_at': status == 'issued' ? '2026-12-24T12:00:00+00:00' : null,
  'locked_at': status == 'issued' ? '2026-12-24T12:00:00+00:00' : null,
  'created_at': '2026-12-24T12:00:00+00:00',
  'updated_at': '2026-12-24T12:00:00+00:00',
};

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test('Invoice parses V2 revision/lock metadata and keeps defaults', () {
    final invoice = Invoice.fromJson(
      _invoiceJson(id: 9, revision: 2, supersedes: 7, current: false),
    );
    expect(invoice.revision, 2);
    expect(invoice.supersedesId, 7);
    expect(invoice.rootInvoiceId, 7);
    expect(invoice.isCurrent, isFalse);
    expect(invoice.isLocked, isTrue);
    expect(invoice.issuedAt, isNotNull);
    expect(invoice.lockedAt, isNotNull);

    // Old servers (v1) omit the new fields: defaults must stay safe.
    final legacyJson = _invoiceJson()..remove('revision');
    final old = Invoice.fromJson(legacyJson);
    expect(old.revision, 1);
    expect(old.isCurrent, isTrue);

    final draft = Invoice.fromJson(
      _invoiceJson(
        id: 10,
        number: 'AZ-20261224-0007-R2',
        status: 'draft',
        revision: 2,
        supersedes: 7,
        rootId: 7,
      ),
    );
    expect(draft.isDraft, isTrue);
    expect(draft.isLocked, isFalse);
    expect(draft.issuedAt, isNull);
  });

  test('create sends an Idempotency-Key; identical retry reuses it; revise moves to new revision', () async {
    SharedPreferences.setMockInitialValues({});
    final prefs = await SharedPreferences.getInstance();
    final postHeaders = <Map<String, String>>[];
    final requests = <http.Request>[];
    var createAttempts = 0;

    final client = MockClient((request) async {
      requests.add(request);
      final path = request.url.path;
      Map<String, dynamic> body = {};
      try {
        body = request.body.isEmpty
            ? {}
            : Map<String, dynamic>.from(jsonDecode(request.body) as Map);
      } catch (_) {}
      http.Response ok(Object data, [int status = 200]) => http.Response(
        jsonEncode(data),
        status,
        headers: {'content-type': 'application/json; charset=utf-8'},
      );
      if (path.endsWith('/auth/me')) {
        return ok({
          'user': {
            'id': 5,
            'name': 'شرکت تست',
            'mobile': '09121234567',
            'role': 'azin_customer',
          },
        });
      }
      if (path.endsWith('/app/config')) {
        return ok({
          'catalog': {},
          'models': {},
          'remote_ai': {'enabled': false},
        });
      }
      if (path.endsWith('/brands')) {
        return ok({'items': []});
      }
      if (path.endsWith('/notifications')) {
        return ok({'items': []});
      }
      if (path.endsWith('/invoices')) {
        if (request.method == 'GET') {
          return ok({'items': [], 'total': 0, 'page': 1, 'per_page': 100});
        }
        if (request.method == 'POST') {
          postHeaders.add(Map<String, String>.from(request.headers));
          createAttempts++;
          if (createAttempts == 1) {
            // Simulate the classic ambiguous timeout: the request reached
            // the server but the response was lost. A retry must reuse the
            // same Idempotency-Key so the server cannot create a duplicate.
            throw http.ClientException('simulated timeout');
          }
          return ok(_invoiceJson(), 201);
        }
      }
      if (path.endsWith('/invoices/7/revise') && request.method == 'POST') {
        expect(body['status'], 'draft');
        return ok(
          _invoiceJson(
            id: 8,
            number: 'AZ-20261224-0007-R2',
            status: 'draft',
            revision: 2,
            supersedes: 7,
            current: true,
          ),
          201,
        );
      }
      return ok({'code': 'not_found', 'message': 'x'}, 404);
    });

    final controller = AppController(
      api: AzinApi(client: client),
      prefs: prefs,
      tokenStore: MemoryTokenStore('test-token'),
    );
    addTearDown(controller.dispose);
    await controller.init();
    expect(controller.state.user?.id, 5);

    final draft = InvoiceDraft(
      status: 'issued',
      brandId: 'iran-ettehad',
      brandName: 'ایران اتصال',
      customer: const CustomerInfo(name: 'شرکت تست', phone: '09121234567'),
      items: const [
        InvoiceItem(
          description: 'زانویی ۹۰ درجه',
          size: '6',
          spec: 'درزدار سنگین',
          quantity: 1,
          unit: 'عدد',
          unitPrice: 1460000,
        ),
      ],
      validUntil: DateTime(2027, 1, 5),
    );

    // A lost response is a network error from the client's point of view.
    // Since T1.4e the document is not thrown away: it is queued on the device
    // (InvoiceQueuedOffline) with the SAME Idempotency-Key, so the automatic
    // re-send after reconnect still cannot create a duplicate.
    await expectLater(
      controller.saveInvoice(draft),
      throwsA(isA<InvoiceQueuedOffline>()),
    );
    expect(controller.state.pendingInvoiceCount, 1);
    final accepted = await controller.syncPendingInvoices();
    expect(accepted, 1);
    expect(controller.state.pendingInvoiceCount, 0);
    expect(controller.state.invoices.map((i) => i.id).toList(), [7]);
    final createCalls = requests
        .where((r) => r.method == 'POST' && r.url.path.endsWith('/invoices'))
        .toList();
    expect(createCalls.length, 2);
    final keys = postHeaders
        .map((h) => h['Idempotency-Key'] ?? h['idempotency-key'])
        .toList();
    expect(keys.length, 2);
    expect(keys[0], isNotNull);
    expect(keys[0], isNotEmpty);
    // Same payload => same key => server can deduplicate the retry.
    expect(keys[0], keys[1]);

    final revised = await controller.reviseInvoice(7, status: 'draft');
    expect(revised.id, 8);
    expect(revised.revision, 2);
    expect(revised.supersedesId, 7);
    expect(revised.rootInvoiceId, 7);
    expect(revised.isDraft, isTrue);
    // The superseded document is no longer in the current list.
    expect(controller.state.invoices.map((i) => i.id).toList(), [8]);
  });
}
