// Renders the real widget tree with real bundled data/fonts to PNG files for
// visual evidence. These are Flutter widget-test renders (flutter_tester), NOT
// emulator screenshots; see docs/VISUAL_REGRESSION_REPORT.md.
//
// Run: flutter test --no-pub test/v2_screenshot_test.dart
import 'dart:io';
import 'dart:ui' as ui;

import 'package:azin_proforma/core/api/api_client.dart';
import 'package:azin_proforma/core/models/models.dart';
import 'package:azin_proforma/core/providers.dart';
import 'package:azin_proforma/core/state/app_controller.dart';
import 'package:azin_proforma/core/state/app_state.dart';
import 'package:azin_proforma/core/storage/token_store.dart';
import 'package:azin_proforma/core/theme/app_scroll_behavior.dart';
import 'package:azin_proforma/core/theme/app_theme.dart';
import 'package:azin_proforma/features/auth/auth_screen.dart';
import 'package:azin_proforma/features/shell/main_shell.dart';
import 'package:flutter/material.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'helpers.dart';

class _FakeController extends AppController {
  _FakeController(this._initial, SharedPreferences prefs)
    : super(
        api: AzinApi(
          client: MockClient(
            (_) async => http.Response('{"code":"not_found"}', 404),
          ),
        ),
        prefs: prefs,
        tokenStore: MemoryTokenStore('screenshot-token'),
      );

  AppState _initial;

  void setState(AppState next) => state = next;

  @override
  Future<void> init() async {
    state = _initial;
  }
}

Invoice _invoice({
  required int id,
  required String number,
  required String status,
  required String customer,
  required int subtotal,
  required int total,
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
    address: 'تهران',
  ),
  items: const [
    InvoiceItem(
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
    ),
  ],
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
);

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  setUpAll(() async {
    final loader = FontLoader('Vazirmatn')
      ..addFont(rootBundle.load('assets/fonts/Vazirmatn-Regular.ttf'))
      ..addFont(rootBundle.load('assets/fonts/Vazirmatn-Medium.ttf'))
      ..addFont(rootBundle.load('assets/fonts/Vazirmatn-SemiBold.ttf'))
      ..addFont(rootBundle.load('assets/fonts/Vazirmatn-Bold.ttf'))
      ..addFont(rootBundle.load('assets/fonts/Vazirmatn-ExtraBold.ttf'));
    await loader.load();
  });

  Future<void> capture(WidgetTester tester, String name) async {
    final boundary = tester.renderObject<RenderRepaintBoundary>(
      find.byKey(const Key('shot-boundary')),
    );
    await tester.runAsync(() async {
      final image = await boundary.toImage(pixelRatio: 1.5);
      final data = await image.toByteData(format: ui.ImageByteFormat.png);
      final dir = Directory('../docs/screenshots');
      if (!dir.existsSync()) dir.createSync(recursive: true);
      File('${dir.path}/$name.png')
          .writeAsBytesSync(data!.buffer.asUint8List());
    });
  }

  Future<_FakeController> pumpApp(
    WidgetTester tester,
    Size size, {
    required bool signedIn,
  }) async {
    tester.view.devicePixelRatio = 1.0;
    tester.view.physicalSize = size;
    addTearDown(tester.view.reset);
    SharedPreferences.setMockInitialValues({});
    final prefs = await SharedPreferences.getInstance();
    final brands = testBrands();
    final catalogs = testCatalogs();
    final state = AppState(
      booting: false,
      brands: brands,
      catalogs: catalogs,
      selectedBrand: 'iran-ettehad',
      user: signedIn
          ? const AppUser(
              id: 5,
              name: 'کاربر آزمایشی',
              mobile: '09121234567',
              role: 'azin_customer',
            )
          : null,
      invoices: signedIn
          ? [
              _invoice(
                id: 2,
                number: 'AZ-20261224-0002',
                status: 'issued',
                customer: 'شرکت تأسیسات مکانیکی پارس',
                subtotal: 2920000,
                total: 3182800,
              ),
              _invoice(
                id: 1,
                number: 'AZ-20261224-0001',
                status: 'draft',
                customer: 'فروشگاه سعادت',
                subtotal: 1460000,
                total: 1460000,
              ),
            ]
          : const [],
      lastSync: DateTime(2026, 12, 24, 10),
    );
    final controller = _FakeController(state, prefs);
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          sharedPreferencesProvider.overrideWithValue(prefs),
          apiClientProvider.overrideWithValue(
            AzinApi(
              client: MockClient(
                (_) async => http.Response('{"code":"not_found"}', 404),
              ),
            ),
          ),
          appControllerProvider.overrideWith((ref) => controller),
        ],
        child: RepaintBoundary(
          key: const Key('shot-boundary'),
          child: _Host(signedIn: signedIn),
        ),
      ),
    );
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 300));
    return controller;
  }

  const sizes = <String, Size>{
    '360x800': Size(360, 800),
    '393x873': Size(393, 873),
    '412x915': Size(412, 915),
    '480x960': Size(480, 960),
  };

  for (final entry in sizes.entries) {
    testWidgets('screenshots + overflow smoke at ${entry.key}', (tester) async {
      final errors = <String>[];
      void drain() {
        final e = tester.takeException();
        if (e != null) errors.add(e.toString().split('\n').first);
      }

      await pumpApp(tester, entry.value, signedIn: false);
      drain();
      await capture(tester, 'auth_${entry.key}');

      await pumpApp(tester, entry.value, signedIn: true);
      drain();
      await capture(tester, 'home_${entry.key}');

      await tester.tap(find.byKey(const Key('nav-catalog')));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 450));
      drain();
      await capture(tester, 'catalog_${entry.key}');

      await tester.tap(find.byKey(const Key('nav-invoices')));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 450));
      drain();
      await capture(tester, 'invoices_${entry.key}');

      await tester.tap(find.byKey(const Key('nav-more')));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 450));
      drain();
      await capture(tester, 'more_${entry.key}');

      if (errors.isNotEmpty) {
        fail('UI exceptions at ${entry.key}: ${errors.join(' || ')}');
      }
    });
  }
}

class _Host extends StatelessWidget {
  const _Host({required this.signedIn});
  final bool signedIn;

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      debugShowCheckedModeBanner: false,
      // Same scroll behaviour as `AzinApp`, so the screenshots show the
      // glow overscroll (no Android-12 stretch) the real app uses.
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
        data: MediaQuery.of(context).copyWith(
          textScaler: MediaQuery.of(context).textScaler
              .clamp(minScaleFactor: 0.85, maxScaleFactor: 1.25),
        ),
        child: Directionality(
          textDirection: TextDirection.rtl,
          child: child ?? const SizedBox.shrink(),
        ),
      ),
      home: signedIn ? const MainShell() : const AuthScreen(),
    );
  }
}
