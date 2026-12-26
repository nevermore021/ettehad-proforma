// V3 update UI: forced updates must not be dismissible, optional updates must
// stay closable, errors must offer a real retry that resumes the download, and
// the forced sheet must be locked against back/barrier dismissal.
import 'package:azin_proforma/core/api/api_client.dart';
import 'package:azin_proforma/core/models/models.dart';
import 'package:azin_proforma/core/services/update_service.dart';
import 'package:azin_proforma/features/update/update_sheet.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';

import 'v2_ui_helpers.dart';

UpdateInfo _latest({bool mandatory = false}) => UpdateInfo(
  version: '3.0.0',
  buildNumber: 4,
  apkUrl: 'https://cdn.example.test/azin-3.0.0.apk',
  sha256: 'a' * 64,
  size: 1000,
  mandatory: mandatory,
);

UpdateUiState _state({
  bool forced = false,
  bool downloadEnabled = true,
  String? error,
}) => UpdateUiState(
  status: UpdateStatus(
    currentVersion: '2.0.0',
    currentBuild: 3,
    available: downloadEnabled,
    forced: forced,
    latest: downloadEnabled ? _latest(mandatory: forced) : null,
  ),
  error: error,
);

class _RecordingUpdateController extends UpdateController {
  _RecordingUpdateController(UpdateUiState initial)
    : super(UpdateService(api: fakeApi())) {
    state = initial;
  }

  int downloadCalls = 0;
  int checkCalls = 0;

  @override
  Future<void> check({bool silent = false}) async {
    checkCalls++;
  }

  @override
  Future<void> downloadAndInstall() async {
    downloadCalls++;
  }

  @override
  void cancelDownload() {}
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  testWidgets('forced update cannot be dismissed or bypassed', (tester) async {
    final controller = _RecordingUpdateController(_state(forced: true));
    await pumpScreen(
      tester,
      size: const Size(360, 800),
      home: SheetHost(
        opener: (context, ref) => showUpdateSheet(context, ref, lock: true),
      ),
      updateController: controller,
    );
    expect(find.text('به‌روزرسانی اپلیکیشن'), findsOneWidget);
    expect(find.text('الزامی'), findsOneWidget);
    expect(find.byTooltip('بستن'), findsNothing);
    expect(find.text('فعلاً ادامه می‌دهم'), findsNothing);
    final popScopes = tester.widgetList<PopScope>(
      find.byWidgetPredicate((w) => w is PopScope),
    );
    expect(popScopes.any((scope) => !scope.canPop), isTrue);
    expect(find.byKey(const Key('update-download-button')), findsOneWidget);
  });

  testWidgets('optional update keeps the close button and closes', (
    tester,
  ) async {
    final controller = _RecordingUpdateController(_state());
    await pumpScreen(
      tester,
      size: const Size(360, 800),
      home: SheetHost(opener: (context, ref) => showUpdateSheet(context, ref)),
      updateController: controller,
    );
    expect(find.text('اختیاری'), findsOneWidget);
    expect(find.byTooltip('بستن'), findsOneWidget);
    final popScopes = tester.widgetList<PopScope>(
      find.byWidgetPredicate((w) => w is PopScope),
    );
    expect(popScopes.every((scope) => scope.canPop), isTrue);
    await tester.tap(find.byTooltip('بستن'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 400));
    expect(find.text('به‌روزرسانی اپلیکیشن'), findsNothing);
  });

  testWidgets('error retry continues the download (not just a version check)', (
    tester,
  ) async {
    final controller = _RecordingUpdateController(
      _state(forced: true, error: 'دانلود قطع شد'),
    );
    await pumpScreen(
      tester,
      size: const Size(360, 800),
      home: SheetHost(
        opener: (context, ref) => showUpdateSheet(context, ref, lock: true),
      ),
      updateController: controller,
    );
    expect(find.textContaining('دانلود قطع شد'), findsWidgets);
    await tester.tap(find.text('تلاش دوباره'));
    await tester.pump();
    expect(controller.downloadCalls, 1);
    expect(controller.checkCalls, 0);
  });

  testWidgets('sheet check discovers a forced update from the manifest', (
    tester,
  ) async {
    final manifest = {
      'update_available': true,
      'update_type': 'mandatory',
      'current_version_code': 3,
      'latest': {
        'version': '3.0.0',
        'version_code': 4,
        'minimum_supported_version': '2.0.0',
        'release_notes': 'rerun',
        'apk_download_url': 'https://cdn.example.test/azin.apk',
        'apk_size': 1000,
        'sha256': 'b' * 64,
        'release_date': '2026-12-27T00:00:00Z',
        'changelog': ['rerun'],
        'mandatory': true,
        'min_supported_build': 3,
        'supported_platform': 'android',
        'download_enabled': true,
      },
    };
    final service = UpdateService(
      api: AzinApi(
        baseUrl: 'https://example.test/wp-json/azin/v1',
        client: MockClient(
          (_) async => http.Response(
            '{"update_available":true,"update_type":"mandatory","latest":${_json(manifest['latest'])}}',
            200,
            headers: {'content-type': 'application/json; charset=utf-8'},
          ),
        ),
      ),
      httpClient: MockClient((_) async => http.Response('', 500)),
      versionProvider: () async =>
          const AppVersionInfo(version: '2.0.0', buildNumber: 3),
      directoryProvider: () async => throw StateError('no download expected'),
    );
    final controller = UpdateController(service);
    await pumpScreen(
      tester,
      size: const Size(412, 915),
      home: SheetHost(
        opener: (context, ref) => showUpdateSheet(context, ref, lock: true),
      ),
      updateController: controller,
    );
    for (var i = 0; i < 6; i++) {
      await tester.pump(const Duration(milliseconds: 150));
    }
    expect(find.text('الزامی'), findsOneWidget);
    expect(find.byTooltip('بستن'), findsNothing);
  });
}

String _json(Object? value) {
  if (value is String) return '"${value.replaceAll('"', '\\"')}"';
  if (value is num || value is bool) return '$value';
  if (value is List) return '[${value.map(_json).join(',')}]';
  if (value is Map) {
    return '{${value.entries.map((e) => '${_json(e.key.toString())}:${_json(e.value)}').join(',')}}';
  }
  return 'null';
}
