import 'dart:convert';

import 'package:azin_proforma/core/api/api_client.dart';
import 'package:azin_proforma/core/providers.dart';
import 'package:azin_proforma/core/theme/app_theme.dart';
import 'package:azin_proforma/features/auth/auth_screen.dart';
import 'package:flutter/material.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:shared_preferences/shared_preferences.dart';

const _fa = Locale('fa', 'IR');

Widget _host({
  required Size size,
  required EdgeInsets padding,
  EdgeInsets viewInsets = EdgeInsets.zero,
  double textScale = 1.0,
  required http.Client client,
  required SharedPreferences prefs,
}) {
  return ProviderScope(
    overrides: [
      sharedPreferencesProvider.overrideWithValue(prefs),
      apiClientProvider.overrideWithValue(AzinApi(client: client)),
    ],
    child: MaterialApp(
      debugShowCheckedModeBanner: false,
      theme: AppTheme.dark(),
      locale: _fa,
      supportedLocales: const [_fa, Locale('en', 'US')],
      localizationsDelegates: const [
        GlobalMaterialLocalizations.delegate,
        GlobalWidgetsLocalizations.delegate,
        GlobalCupertinoLocalizations.delegate,
      ],
      builder: (context, child) => MediaQuery(
        data: MediaQueryData(
          size: size,
          padding: padding,
          viewPadding: padding,
          viewInsets: viewInsets,
          devicePixelRatio: 1.0,
          textScaler: TextScaler.linear(textScale),
        ),
        child: Directionality(
          textDirection: TextDirection.rtl,
          child: child ?? const SizedBox.shrink(),
        ),
      ),
      home: const AuthScreen(),
    ),
  );
}

MockClient _apiMock() => MockClient((request) async {
  if (request.url.path.endsWith('/auth/request-code')) {
    return http.Response(
      jsonEncode({
        'request_id': 123,
        'expires_in': 600,
        'delivery': {
          'email': 'sent',
          'telegram': 'sent',
          'admin_panel': 'available',
        },
        'message': 'کد تأیید ارسال شد. لطفاً ایمیل مدیر و تلگرام را بررسی کنید و کد ۶ رقمی را وارد نمایید.',
      }),
      200,
      headers: {'content-type': 'application/json; charset=utf-8'},
    );
  }
  return http.Response('{}', 404);
});

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  late SharedPreferences prefs;

  setUp(() async {
    SharedPreferences.setMockInitialValues({});
    prefs = await SharedPreferences.getInstance();
  });

  setUpAll(() async {
    // Widget tests otherwise use the Ahem test font (square glyphs, no real
    // Persian metrics). Load the bundled Vazirmatn faces so layout assertions
    // measure the same widths as a real device.
    final loader = FontLoader('Vazirmatn')
      ..addFont(rootBundle.load('assets/fonts/Vazirmatn-Regular.ttf'))
      ..addFont(rootBundle.load('assets/fonts/Vazirmatn-Medium.ttf'))
      ..addFont(rootBundle.load('assets/fonts/Vazirmatn-SemiBold.ttf'))
      ..addFont(rootBundle.load('assets/fonts/Vazirmatn-Bold.ttf'))
      ..addFont(rootBundle.load('assets/fonts/Vazirmatn-ExtraBold.ttf'));
    await loader.load();
  });

  Future<void> setView(WidgetTester tester, Size size) async {
    tester.view.devicePixelRatio = 1.0;
    tester.view.physicalSize = size;
    addTearDown(tester.view.reset);
  }

  void expectInside(Rect rect, Size size, {double top = 0, double bottom = 0}) {
    expect(
      rect.left,
      greaterThanOrEqualTo(-0.01),
      reason: 'left edge $rect is outside $size',
    );
    expect(
      rect.right,
      lessThanOrEqualTo(size.width + 0.01),
      reason: 'right edge $rect is outside $size',
    );
    expect(
      rect.top,
      greaterThanOrEqualTo(top - 0.01),
      reason: 'top edge $rect is under the top inset ($top)',
    );
    expect(
      rect.bottom,
      lessThanOrEqualTo(size.height - bottom + 0.01),
      reason: 'bottom edge $rect is under the bottom inset ($bottom)',
    );
  }

  for (final size in const [
    Size(360, 800),
    Size(393, 873),
    Size(412, 915),
    Size(480, 960),
    Size(320, 568), // compact phone
  ]) {
    testWidgets(
      'auth mobile step fits and scrolls safely at ${size.width}x${size.height}',
      (tester) async {
        await setView(tester, size);
        const padding = EdgeInsets.only(top: 44, bottom: 34);
        await tester.pumpWidget(
          _host(size: size, padding: padding, client: _apiMock(), prefs: prefs),
        );
        await tester.pumpAndSettle();
        expect(find.byKey(const Key('auth-mobile-field')), findsOneWidget);
        expect(tester.takeException(), isNull);

        // The primary controls must be inside the horizontal safe area.
        final field = tester.getRect(
          find.byKey(const Key('auth-mobile-field')),
        );
        final button = tester.getRect(
          find.byKey(const Key('auth-request-button')),
        );
        expectInside(field, size, top: padding.top, bottom: padding.bottom);
        expectInside(button, size, top: padding.top, bottom: padding.bottom);

        // Scroll to the end and verify the last content stays above the bottom
        // safe area (not under the gesture/navigation bar).
        final scrollable = find.byKey(const Key('auth-scroll'));
        await tester.drag(scrollable, Offset(0, -size.height));
        await tester.pumpAndSettle();
        expect(tester.takeException(), isNull);
        final last = find.textContaining('کد ۶ رقمی یک‌بارمصرف');
        expect(last, findsOneWidget);
        await tester.ensureVisible(last);
        await tester.pumpAndSettle();
        final lastRect = tester.getRect(last);
        expect(
          lastRect.bottom,
          lessThanOrEqualTo(size.height - padding.bottom + 0.01),
        );
      },
    );
  }

  testWidgets('auth handles keyboard inset on compact phone without overflow', (
    tester,
  ) async {
    const size = Size(360, 640);
    const keyboard = 280.0;
    const padding = EdgeInsets.only(top: 44, bottom: 34);
    await setView(tester, size);
    await tester.pumpWidget(
      _host(
        size: size,
        padding: padding,
        viewInsets: const EdgeInsets.only(bottom: keyboard),
        client: _apiMock(),
        prefs: prefs,
      ),
    );
    await tester.pumpAndSettle();
    expect(tester.takeException(), isNull);

    final button = find.byKey(const Key('auth-request-button'));
    await tester.ensureVisible(button);
    await tester.pumpAndSettle();
    final rect = tester.getRect(button);
    // Scaffold resized for the keyboard: button must be above it and inside
    // the horizontal bounds.
    expect(rect.bottom, lessThanOrEqualTo(size.height - keyboard + 0.01));
    expect(rect.left, greaterThanOrEqualTo(0));
    expect(rect.right, lessThanOrEqualTo(size.width));
    expect(tester.takeException(), isNull);
  });

  for (final size in const [Size(360, 800), Size(412, 915)]) {
    testWidgets(
      'auth code step fits after real request at ${size.width}x${size.height}',
      (tester) async {
        await setView(tester, size);
        const padding = EdgeInsets.only(top: 44, bottom: 34);
        await tester.pumpWidget(
          _host(size: size, padding: padding, client: _apiMock(), prefs: prefs),
        );
        await tester.pumpAndSettle();
        await tester.enterText(
          find.byKey(const Key('auth-mobile-field')),
          '09121234567',
        );
        await tester.tap(find.byKey(const Key('auth-request-button')));
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 500));
        await tester.pumpAndSettle();
        expect(find.byKey(const Key('auth-code-field')), findsOneWidget);
        expect(tester.takeException(), isNull);

        final field = tester.getRect(find.byKey(const Key('auth-code-field')));
        expectInside(field, size, top: padding.top, bottom: padding.bottom);

        final verify = find.byKey(const Key('auth-verify-button'));
        await tester.ensureVisible(verify);
        await tester.pumpAndSettle();
        final verifyRect = tester.getRect(verify);
        expectInside(
          verifyRect,
          size,
          top: padding.top,
          bottom: padding.bottom,
        );
      },
    );
  }

  testWidgets('auth error message does not overflow or leave the safe area', (
    tester,
  ) async {
    const size = Size(360, 640);
    const padding = EdgeInsets.only(top: 32, bottom: 28);
    await setView(tester, size);
    await tester.pumpWidget(
      _host(size: size, padding: padding, client: _apiMock(), prefs: prefs),
    );
    await tester.pumpAndSettle();
    await tester.enterText(find.byKey(const Key('auth-mobile-field')), '12345');
    await tester.tap(find.byKey(const Key('auth-request-button')));
    await tester.pumpAndSettle();
    expect(
      find.textContaining('شماره موبایل را درست وارد کنید'),
      findsOneWidget,
    );
    expect(tester.takeException(), isNull);
    final errorRect = tester.getRect(
      find.textContaining('شماره موبایل را درست وارد کنید'),
    );
    expect(errorRect.left, greaterThanOrEqualTo(0));
    expect(errorRect.right, lessThanOrEqualTo(size.width));
  });

  testWidgets(
    'auth works with 1.25 text scale on a small screen without overflow',
    (tester) async {
      const size = Size(360, 640);
      const padding = EdgeInsets.only(top: 32, bottom: 28);
      await setView(tester, size);
      await tester.pumpWidget(
        _host(
          size: size,
          padding: padding,
          textScale: 1.25,
          client: _apiMock(),
          prefs: prefs,
        ),
      );
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull);
      await tester.ensureVisible(find.byKey(const Key('auth-request-button')));
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull);
    },
  );
}
