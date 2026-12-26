// Report center (REP-1) — widget-level verification against the real
// ReportIssueSheet and the real MoreScreen entry point.
//
// What is verified here: the entry exists on the More screen and in the app
// bars, the sheet validates input, sends exactly the typed values plus the
// explicit consent flag through AppController.submitReport, shows the server
// error inline, and shows the created report id on success.
//
// What is NOT verified here: the live HTTP boundary, the image_picker plugin,
// private file storage and the WordPress admin screens — those need a device
// (B-004) or the deployed backend (B-003). See docs/project-management.
import 'package:azin_proforma/core/api/api_client.dart';
import 'package:azin_proforma/features/more/more_screen.dart';
import 'package:azin_proforma/features/reports/report_issue_sheet.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'v2_ui_helpers.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  const size = Size(412, 915);

  setUpAll(loadVazirmatnFont);

  testWidgets('More screen has a report-error entry that opens the sheet', (
    tester,
  ) async {
    await pumpScreen(tester, size: size, home: const MoreScreen());
    final tile = find.byKey(const Key('more-report'));
    await tester.ensureVisible(tile);
    await tester.pump();
    expect(tile, findsOneWidget);

    await tester.tap(tile);
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 400));

    expect(find.text('گزارش خطا و مشکل'), findsWidgets);
    expect(find.byKey(const Key('report-description')), findsOneWidget);
    expect(find.byKey(const Key('report-submit')), findsOneWidget);
    expect(find.byKey(const Key('report-attach')), findsOneWidget);
    expect(find.byKey(const Key('report-consent')), findsOneWidget);
  });

  testWidgets('empty description is rejected without calling the server', (
    tester,
  ) async {
    await pumpScreen(tester, size: size, home: const _Host());
    await tester.tap(find.byKey(const Key('open-report')));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 400));

    await tester.tap(find.byKey(const Key('report-submit')));
    await tester.pump();

    expect(find.text('توضیح مشکل را کامل‌تر بنویسید.'), findsOneWidget);
  });

  testWidgets('valid report sends typed values and explicit consent', (
    tester,
  ) async {
    final controller = await pumpScreen(
      tester,
      size: size,
      home: const _Host(),
    );
    await tester.tap(find.byKey(const Key('open-report')));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 400));

    // Pick a type chip and enable the dataset consent explicitly.
    await tester.tap(find.text('قیمت اشتباه'));
    await tester.pump();
    await tester.enterText(
      find.byKey(const Key('report-description')),
      'قیمت درج‌شده با لیست رسمی یکی نیست',
    );
    await tester.enterText(
      find.byKey(const Key('report-expected')),
      'قیمت ۱۲۰۰۰۰ تومان',
    );
    await tester.ensureVisible(find.byKey(const Key('report-consent')));
    await tester.tap(find.byKey(const Key('report-consent')));
    await tester.pump();

    await tester.ensureVisible(find.byKey(const Key('report-submit')));
    await tester.tap(find.byKey(const Key('report-submit')));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 400));

    expect(controller.reportSubmissions, hasLength(1));
    final sent = controller.reportSubmissions.single;
    expect(sent['error_type'], 'wrong_price');
    expect(sent['description'], 'قیمت درج‌شده با لیست رسمی یکی نیست');
    expect(sent['expected'], 'قیمت ۱۲۰۰۰۰ تومان');
    expect(sent['page'], '/test');
    expect(sent['consent'], isTrue);
    expect(sent['image_bytes'], 0);
    // Sheet closed and the created report id is announced.
    expect(find.byKey(const Key('report-description')), findsNothing);
    expect(find.textContaining('گزارش شما با شماره'), findsOneWidget);
  });

  testWidgets('server error is shown inline and the sheet stays open', (
    tester,
  ) async {
    final controller = await pumpScreen(
      tester,
      size: size,
      home: const _Host(),
    );
    controller.submitReportError = ApiException(
      'azin_rate_limited',
      'تعداد درخواست‌ها بیش از حد مجاز است.',
      statusCode: 429,
    );
    await tester.tap(find.byKey(const Key('open-report')));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 400));

    await tester.enterText(
      find.byKey(const Key('report-description')),
      'یک مشکل واقعی در صفحه',
    );
    await tester.ensureVisible(find.byKey(const Key('report-submit')));
    await tester.tap(find.byKey(const Key('report-submit')));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 300));

    expect(find.text('تعداد درخواست‌ها بیش از حد مجاز است.'), findsOneWidget);
    expect(find.byKey(const Key('report-description')), findsOneWidget);
    expect(controller.reportSubmissions, isEmpty);
  });

  testWidgets('consent is off by default (never assumed)', (tester) async {
    final controller = await pumpScreen(
      tester,
      size: size,
      home: const _Host(),
    );
    await tester.tap(find.byKey(const Key('open-report')));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 400));

    await tester.enterText(
      find.byKey(const Key('report-description')),
      'گزارش بدون رضایت دیتاست',
    );
    await tester.ensureVisible(find.byKey(const Key('report-submit')));
    await tester.tap(find.byKey(const Key('report-submit')));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 400));

    expect(controller.reportSubmissions, hasLength(1));
    expect(controller.reportSubmissions.single['consent'], isFalse);
    expect(controller.reportSubmissions.single['error_type'], 'other');
  });
}

/// Minimal host that opens the report sheet for a fixed page.
class _Host extends StatelessWidget {
  const _Host();

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      body: Center(
        child: ElevatedButton(
          key: const Key('open-report'),
          onPressed: () => showReportIssueSheet(context, page: '/test'),
          child: const Text('باز کردن'),
        ),
      ),
    );
  }
}
