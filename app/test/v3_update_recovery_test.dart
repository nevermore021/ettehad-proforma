// Regression tests for update recovery paths found in the V3.0.0 audit:
//  * U-1: cancelling when the final chunk arrives must not verify/install.
//  * U-2: an immediate retry after cancel must not overlap the cancelled
//         download on the same `.part` file.
//  * U-3: a verified file that disappeared is downloaded again, and a stale
//         ready path is discarded when a different artifact is offered.
import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:azin_proforma/core/api/api_client.dart';
import 'package:azin_proforma/core/models/models.dart';
import 'package:azin_proforma/core/services/update_service.dart';
import 'package:crypto/crypto.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:open_filex/open_filex.dart';
import 'package:path/path.dart' as p;

String _sha(List<int> bytes) => sha256.convert(bytes).toString();

List<int> _makeApk({int length = 24000, int seed = 0}) {
  final bytes = List<int>.generate(
    length,
    (i) => (i * 19 + seed * 7 + 5) % 256,
  );
  bytes[0] = 0x50;
  bytes[1] = 0x4B;
  bytes[2] = 0x03;
  bytes[3] = 0x04;
  return bytes;
}

Map<String, dynamic> _latestFor(
  List<int> apk, {
  int versionCode = 4,
  String version = '3.0.0',
}) => {
  'version': version,
  'version_code': versionCode,
  'build_number': versionCode,
  'sha256': _sha(apk),
  'size': apk.length,
  'apk_size': apk.length,
  'apk_url': 'https://cdn.example.test/azin-$versionCode.apk',
  'apk_download_url': '',
  'apk_parts': const [],
  'supported_platform': 'android',
  'download_enabled': true,
  'mandatory': false,
  'min_supported_build': 0,
  'changelog': const ['recovery test'],
  'release_notes': 'recovery test',
  'release_date': '2026-12-28',
};

AzinApi _api(Map<String, dynamic> Function() latest) => AzinApi(
  baseUrl: 'https://example.test/wp-json/azin/v1',
  client: MockClient(
    (_) async => http.Response.bytes(
      utf8.encode(
        jsonEncode({
          'update_available': true,
          'update_type': 'optional',
          'latest': latest(),
        }),
      ),
      200,
      headers: {'content-type': 'application/json; charset=utf-8'},
    ),
  ),
);

UpdateService _service({
  required AzinApi api,
  required http.Client httpClient,
  required Directory updates,
  required Future<OpenResult> Function(String path) opener,
}) => UpdateService(
  api: api,
  httpClient: httpClient,
  versionProvider: () async =>
      const AppVersionInfo(version: '2.0.0', buildNumber: 3),
  directoryProvider: () async => updates,
  opener: opener,
);

class _ControlledClient extends http.BaseClient {
  _ControlledClient(this.fullBody);

  final List<int> fullBody;
  final StreamController<List<int>> first = StreamController<List<int>>();
  int requests = 0;

  @override
  Future<http.StreamedResponse> send(http.BaseRequest request) async {
    requests++;
    if (requests == 1) {
      return http.StreamedResponse(
        first.stream,
        200,
        contentLength: fullBody.length,
      );
    }
    return http.StreamedResponse(
      Stream<List<int>>.value(fullBody),
      200,
      contentLength: fullBody.length,
    );
  }
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  late Directory tmp;
  late Directory updates;

  setUp(() {
    tmp = Directory.systemTemp.createTempSync('azin_v3_update_recovery_');
    updates = Directory(p.join(tmp.path, 'updates'))
      ..createSync(recursive: true);
  });

  tearDown(() {
    try {
      tmp.deleteSync(recursive: true);
    } catch (_) {}
  });

  test('U-1 cancel during the final chunk keeps .part and never installs', () async {
    final apk = _makeApk();
    final info = UpdateInfo.fromJson(_latestFor(apk));
    var requests = 0;
    final service = _service(
      api: _api(() => _latestFor(apk)),
      updates: updates,
      opener: (_) async => OpenResult(type: ResultType.done),
      httpClient: MockClient((_) async {
        requests++;
        return http.Response.bytes(
          apk,
          200,
          headers: {'content-length': '${apk.length}'},
        );
      }),
    );

    await expectLater(
      service.downloadUpdate(
        info,
        onProgress: (received, total) {
          if (received >= total) service.cancel();
        },
      ),
      throwsA(
        isA<UpdateException>().having(
          (e) => e.message,
          'message',
          contains('لغو'),
        ),
      ),
    );

    final target = File(p.join(updates.path, 'azin-proforma-3.0.0+4.apk'));
    final part = File('${target.path}.part');
    expect(target.existsSync(), isFalse);
    expect(part.existsSync(), isTrue);
    expect(part.lengthSync(), apk.length);

    // A complete `.part` is reused on the next attempt without re-downloading.
    final file = await service.downloadUpdate(info, onProgress: (_, _) {});
    expect(requests, 1);
    expect(file.readAsBytesSync(), apk);
    expect(part.existsSync(), isFalse);
  });

  test('U-2 retry after cancel waits for the cancelled attempt to finish', () async {
    final apk = _makeApk();
    final client = _ControlledClient(apk);
    var opened = 0;
    final controller = UpdateController(
      _service(
        api: _api(() => _latestFor(apk)),
        httpClient: client,
        updates: updates,
        opener: (_) async {
          opened++;
          return OpenResult(type: ResultType.done);
        },
      ),
    );
    addTearDown(controller.dispose);
    await controller.check();

    final firstRun = controller.downloadAndInstall();
    for (var i = 0; i < 200 && client.requests == 0; i++) {
      await Future<void>.delayed(const Duration(milliseconds: 5));
    }
    expect(client.requests, 1);

    controller.cancelDownload();
    final retry = controller.downloadAndInstall();
    await Future<void>.delayed(const Duration(milliseconds: 80));
    // The retry must not open a second stream into the same `.part` file while
    // the cancelled attempt is still winding down.
    expect(client.requests, 1);

    await client.first.close();
    await Future.wait([firstRun, retry]);

    expect(client.requests, 2);
    expect(controller.state.error, isNull);
    expect(controller.state.readyPath, isNotNull);
    expect(File(controller.state.readyPath!).readAsBytesSync(), apk);
    expect(opened, 1);
  });

  test(
    'U-3 missing verified APK is downloaded again instead of dead-ending',
    () async {
      final apk = _makeApk();
      var downloads = 0;
      var opened = 0;
      final controller = UpdateController(
        _service(
          api: _api(() => _latestFor(apk)),
          updates: updates,
          opener: (_) async {
            opened++;
            return OpenResult(type: ResultType.done);
          },
          httpClient: MockClient((_) async {
            downloads++;
            return http.Response.bytes(apk, 200);
          }),
        ),
      );
      addTearDown(controller.dispose);
      await controller.check();
      await controller.downloadAndInstall();
      expect(downloads, 1);
      expect(opened, 1);
      final firstPath = controller.state.readyPath;
      expect(firstPath, isNotNull);
      File(firstPath!).deleteSync();

      await controller.downloadAndInstall();

      expect(downloads, 2);
      expect(opened, 2);
      expect(controller.state.error, isNull);
      expect(controller.state.readyPath, firstPath);
      expect(File(firstPath).readAsBytesSync(), apk);
    },
  );

  test(
    'U-3 stale ready file is cleared when the offered build changes',
    () async {
      final apk4 = _makeApk(seed: 1);
      final apk5 = _makeApk(seed: 2);
      var latest = _latestFor(apk4);
      var body = apk4;
      final opened = <String>[];
      final controller = UpdateController(
        _service(
          api: _api(() => latest),
          updates: updates,
          opener: (path) async {
            opened.add(path);
            return OpenResult(
              type: opened.length == 1
                  ? ResultType.permissionDenied
                  : ResultType.done,
            );
          },
          httpClient: MockClient((_) async => http.Response.bytes(body, 200)),
        ),
      );
      addTearDown(controller.dispose);
      await controller.check();
      await controller.downloadAndInstall();
      expect(controller.state.error, isNotNull); // permission denied, file kept
      final ready4 = controller.state.readyPath;
      expect(ready4, isNotNull);
      expect(ready4, endsWith('3.0.0+4.apk'));

      // Same manifest: the verified file stays reusable without re-downloading.
      await controller.check();
      expect(controller.state.readyPath, ready4);
      expect(opened.length, 1);

      // A newer build is offered: the old verified artifact must not be installed.
      body = apk5;
      latest = _latestFor(apk5, versionCode: 5, version: '3.0.1');
      await controller.check();
      expect(controller.state.status!.latest!.effectiveVersionCode, 5);
      expect(controller.state.readyPath, isNull);

      await controller.downloadAndInstall();
      expect(controller.state.error, isNull);
      expect(opened.length, 2);
      expect(opened.last, endsWith('3.0.1+5.apk'));
      expect(controller.state.readyPath, endsWith('3.0.1+5.apk'));
      expect(File(controller.state.readyPath!).readAsBytesSync(), apk5);
    },
  );
}
