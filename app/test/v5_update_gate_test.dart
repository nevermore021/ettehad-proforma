import 'package:azin_proforma/core/api/api_client.dart';
import 'package:azin_proforma/core/models/models.dart';
import 'package:azin_proforma/core/providers.dart';
import 'package:azin_proforma/core/services/update_service.dart';
import 'package:azin_proforma/features/update/update_gate.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';

class _ScriptedUpdateController extends UpdateController {
  _ScriptedUpdateController(this._onCheck)
    : super(
        UpdateService(
          api: AzinApi(
            baseUrl: 'https://example.test/wp-json/azin/v1',
            client: MockClient(
              (_) async => http.Response(
                '{"update_available":false,"latest":null}',
                200,
              ),
            ),
          ),
        ),
      );

  final Future<void> Function(_ScriptedUpdateController) _onCheck;
  int checkCalls = 0;
  int downloadCalls = 0;
  int cancelCalls = 0;

  void setState(UpdateUiState next) => state = next;

  @override
  Future<void> check({bool silent = false}) async {
    checkCalls++;
    await _onCheck(this);
  }

  @override
  Future<void> downloadAndInstall() async {
    downloadCalls++;
  }

  @override
  void cancelDownload() {
    cancelCalls++;
  }
}

UpdateInfo _mandatoryInfo({bool mandatory = true}) => UpdateInfo(
  version: '4.2.0',
  buildNumber: 7,
  versionCode: 7,
  apkUrl: 'https://cdn.example.test/azin.apk',
  sha256: 'b' * 64,
  size: 24500000,
  mandatory: mandatory,
  changelog: const ['تغییر امنیتی'],
  downloadEnabled: true,
);

UpdateUiState _forcedState({int currentBuild = 6, bool available = true}) =>
    UpdateUiState(
      status: UpdateStatus(
        currentVersion: '4.1.0',
        currentBuild: currentBuild,
        latest: _mandatoryInfo(),
        available: available,
        forced: true,
      ),
    );

Widget _app(
  _ScriptedUpdateController controller, {
  Duration periodic = Duration.zero,
  bool allowContinue = true,
}) => ProviderScope(
  overrides: [updateControllerProvider.overrideWith((ref) => controller)],
  child: MaterialApp(
    home: UpdateGate(
      periodicCheckInterval: periodic,
      allowOfflineContinue: allowContinue,
      child: const Scaffold(
        key: Key('main-content'),
        body: Center(child: Text('MAIN')),
      ),
    ),
  ),
);

void main() {
  testWidgets(
    'startup check shows loading, then the app for optional/no update',
    (tester) async {
      final controller = _ScriptedUpdateController((c) async {
        await Future<void>.delayed(const Duration(milliseconds: 20));
        c.setState(
          const UpdateUiState(
            status: UpdateStatus(
              currentVersion: '4.1.0',
              currentBuild: 6,
              available: false,
            ),
          ),
        );
      });
      await tester.pumpWidget(_app(controller));
      expect(find.byKey(const Key('update-startup-check')), findsOneWidget);
      await tester.pump(const Duration(milliseconds: 30));
      await tester.pump();
      expect(find.byKey(const Key('main-content')), findsOneWidget);
      expect(find.byKey(const Key('update-mandatory-gate')), findsNothing);
      await tester.pumpWidget(const SizedBox());
    },
  );

  testWidgets(
    'mandatory update blocks the shell and offers install/retry only',
    (tester) async {
      final controller = _ScriptedUpdateController((c) async {
        await Future<void>.delayed(const Duration(milliseconds: 20));
        c.setState(_forcedState());
      });
      await tester.pumpWidget(_app(controller));
      expect(find.byKey(const Key('update-startup-check')), findsOneWidget);
      await tester.pump(const Duration(milliseconds: 30));
      await tester.pump();
      expect(find.byKey(const Key('update-mandatory-gate')), findsOneWidget);
      expect(find.byKey(const Key('main-content')), findsNothing);
      expect(find.text('به‌روزرسانی اجباری'), findsOneWidget);
      expect(find.byKey(const Key('update-gate-install')), findsOneWidget);
      await tester.tap(find.byKey(const Key('update-gate-install')));
      await tester.pump();
      expect(controller.downloadCalls, 1);
      await tester.pumpWidget(const SizedBox());
    },
  );

  testWidgets(
    'mandatory gate with invalid artifact stays locked and explains why',
    (tester) async {
      final controller = _ScriptedUpdateController((c) async {
        c.setState(_forcedState(available: false));
      });
      await tester.pumpWidget(_app(controller));
      await tester.pump();
      await tester.pump();
      expect(find.byKey(const Key('update-mandatory-gate')), findsOneWidget);
      expect(find.byKey(const Key('main-content')), findsNothing);
      expect(find.byKey(const Key('update-gate-install')), findsNothing);
      expect(
        find.textContaining('فایل به‌روزرسانی اجباری در سرور'),
        findsOneWidget,
      );
      await tester.pumpWidget(const SizedBox());
    },
  );

  testWidgets('startup check error is visible; continue allows the shell', (
    tester,
  ) async {
    final controller = _ScriptedUpdateController((c) async {
      c.setState(const UpdateUiState(error: 'اتصال به سرور برقرار نشد'));
    });
    await tester.pumpWidget(_app(controller));
    await tester.pump();
    await tester.pump();
    expect(find.byKey(const Key('update-startup-error')), findsOneWidget);
    expect(find.text('اتصال به سرور برقرار نشد'), findsOneWidget);
    expect(find.byKey(const Key('main-content')), findsNothing);
    await tester.tap(find.byKey(const Key('update-gate-continue')));
    await tester.pump();
    expect(find.byKey(const Key('main-content')), findsOneWidget);
    await tester.pumpWidget(const SizedBox());
  });

  testWidgets('release-style error screen hides the continue escape hatch', (
    tester,
  ) async {
    final controller = _ScriptedUpdateController((c) async {
      c.setState(const UpdateUiState(error: 'اتصال به سرور برقرار نشد'));
    });
    await tester.pumpWidget(_app(controller, allowContinue: false));
    await tester.pump();
    await tester.pump();
    expect(find.byKey(const Key('update-startup-error')), findsOneWidget);
    expect(find.byKey(const Key('update-gate-retry')), findsOneWidget);
    expect(find.byKey(const Key('update-gate-continue')), findsNothing);
    expect(find.byKey(const Key('main-content')), findsNothing);
    await tester.pumpWidget(const SizedBox());
  });

  testWidgets('periodic and resume checks run after the initial check', (
    tester,
  ) async {
    final controller = _ScriptedUpdateController((c) async {
      c.setState(
        const UpdateUiState(
          status: UpdateStatus(
            currentVersion: '4.1.0',
            currentBuild: 6,
            available: false,
          ),
        ),
      );
    });
    await tester.pumpWidget(
      _app(controller, periodic: const Duration(milliseconds: 200)),
    );
    await tester.pump();
    final afterStartup = controller.checkCalls;
    expect(afterStartup, greaterThanOrEqualTo(1));
    await tester.pump(const Duration(milliseconds: 450));
    expect(controller.checkCalls, greaterThan(afterStartup));
    final beforeResume = controller.checkCalls;
    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
    await tester.pump();
    expect(controller.checkCalls, greaterThan(beforeResume));
    await tester.pumpWidget(const SizedBox());
    await tester.pump(const Duration(milliseconds: 300));
  });
}
