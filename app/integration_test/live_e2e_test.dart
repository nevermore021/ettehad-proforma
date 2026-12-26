// Live E2E on an Android emulator against a real WordPress + MySQL stack.
//
// The test drives the real app (real API client, real OTP flow) using the
// public UI keys. The OTP is read from the ephemeral CI-only mu-plugin
// endpoint `/wp-json/azin-e2e/v1/otp` (installed only by e2e-live.yml).
//
// Run:
//   flutter test integration_test/live_e2e_test.dart -d emulator-5554 \
//     --dart-define=AZIN_API_BASE=http://10.0.2.2:8080/wp-json/azin/v1 \
//     --dart-define=AZIN_E2E_BASE=http://10.0.2.2:8080
import 'dart:convert';

import 'package:azin_proforma/main.dart' as app;
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:integration_test/integration_test.dart';

const String _e2eBase = String.fromEnvironment(
  'AZIN_E2E_BASE',
  defaultValue: 'http://10.0.2.2:8080',
);

Future<void> _waitFor(
  WidgetTester tester,
  Finder finder, {
  Duration timeout = const Duration(seconds: 45),
}) async {
  final end = DateTime.now().add(timeout);
  while (DateTime.now().isBefore(end)) {
    await tester.pump(const Duration(milliseconds: 250));
    if (finder.evaluate().isNotEmpty) return;
  }
  throw TestFailure('Timed out waiting for $finder');
}

Future<String> _fetchOtp(String mobile) async {
  for (var i = 0; i < 30; i++) {
    final res = await http
        .get(
          Uri.parse('$_e2eBase/wp-json/azin-e2e/v1/otp?mobile=$mobile'),
          headers: const {'X-E2E-Key': 'e2e-ci-only-key'},
        )
        .timeout(const Duration(seconds: 10));
    if (res.statusCode == 200) {
      final data = jsonDecode(res.body) as Map<String, dynamic>;
      final code = (data['code'] ?? '').toString();
      if (code.length == 6) return code;
    }
    await Future<void>.delayed(const Duration(seconds: 1));
  }
  throw TestFailure('Could not read OTP from E2E helper endpoint');
}

void main() {
  IntegrationTestWidgetsFlutterBinding.ensureInitialized();

  testWidgets('live E2E: phone OTP login -> catalog -> size search', (
    tester,
  ) async {
    // Unique-enough mobile per run, accepted by the normal normalization.
    const mobile = '09125550001';

    app.main();
    await _waitFor(tester, find.byKey(const Key('auth-mobile-field')));

    await tester.enterText(find.byKey(const Key('auth-mobile-field')), mobile);
    await tester.pump(const Duration(milliseconds: 300));
    await tester.ensureVisible(find.byKey(const Key('auth-request-button')));
    await tester.tap(find.byKey(const Key('auth-request-button')));
    await tester.pump(const Duration(milliseconds: 400));
    await _waitFor(tester, find.byKey(const Key('auth-code-field')));

    final code = await _fetchOtp(mobile);
    await tester.enterText(find.byKey(const Key('auth-code-field')), code);
    await tester.pump(const Duration(milliseconds: 300));
    await tester.ensureVisible(find.byKey(const Key('auth-verify-button')));
    await tester.tap(find.byKey(const Key('auth-verify-button')));

    // Logged in through the real /auth/verify-code on WordPress.
    await _waitFor(tester, find.byKey(const Key('nav-catalog')));
    expect(find.byKey(const Key('auth-mobile-field')), findsNothing);

    await tester.tap(find.byKey(const Key('nav-catalog')));
    await tester.pump(const Duration(milliseconds: 500));
    await _waitFor(tester, find.byKey(const Key('catalog-search')));

    // Real catalog screen: search a real PL1405-08 size and expect the size
    // engine note + results from the catalog.
    await tester.enterText(find.byKey(const Key('catalog-search')), '2/5');
    await tester.pump(const Duration(milliseconds: 800));
    await _waitFor(tester, find.byKey(const Key('catalog-size-note')));
    expect(find.textContaining('قلم یافت شد'), findsWidgets);
  });
}
