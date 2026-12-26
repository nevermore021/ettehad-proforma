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

String sha(List<int> bytes) => sha256.convert(bytes).toString();

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  late Directory tmp;
  late List<int> apk;

  setUp(() {
    tmp = Directory.systemTemp.createTempSync('azin_update_test_');
    apk = List<int>.generate(30000, (i) => (i * 13 + 7) % 256);
    // A real APK starts with the ZIP local file header magic `PK\x03\x04`.
    apk[0] = 0x50;
    apk[1] = 0x4B;
    apk[2] = 0x03;
    apk[3] = 0x04;
  });

  tearDown(() {
    try {
      tmp.deleteSync(recursive: true);
    } catch (_) {}
  });

  Map<String, dynamic> manifest({
    int build = 2,
    String version = '1.1.0',
    bool mandatory = false,
    int minSupported = 0,
    String? apkUrl,
    List<Map<String, dynamic>> parts = const [],
    String? sha256Hex,
    int? size,
    bool updateAvailable = true,
  }) => {
    'update_available': updateAvailable,
    'current_version_code': 1,
    'latest': {
      'version': version,
      'build_number': build,
      'published_at': '2026-12-24T10:00:00Z',
      'changelog': ['اصلاح OCR', 'بهبود پایداری'],
      'mandatory': mandatory,
      'min_supported_build': minSupported,
      'size': size ?? apk.length,
      'sha256': sha256Hex ?? sha(apk),
      'apk_url': apkUrl ?? 'https://cdn.example.test/app/azin.apk',
      'apk_parts': parts,
      'release_url': 'https://github.com/nevermore021/ettehad-proforma/releases/tag/v1.1.0',
    },
  };

  UpdateInfo infoFrom(Map<String, dynamic> m) =>
      UpdateInfo.fromJson(Map<String, dynamic>.from(m['latest'] as Map));

  AzinApi apiReturning(
    Object body, {
    int status = 200,
    void Function(http.Request)? onRequest,
  }) {
    return AzinApi(
      baseUrl: 'https://example.test/wp-json/azin/v1',
      client: MockClient((request) async {
        onRequest?.call(request);
        return http.Response.bytes(
          utf8.encode(jsonEncode(body)),
          status,
          headers: {'content-type': 'application/json; charset=utf-8'},
        );
      }),
    );
  }

  UpdateService service({
    required AzinApi api,
    required http.Client httpClient,
    int localBuild = 1,
    Future<OpenResult> Function(String path)? opener,
  }) => UpdateService(
    api: api,
    httpClient: httpClient,
    versionProvider: () async =>
        AppVersionInfo(version: '1.0.0', buildNumber: localBuild),
    directoryProvider: () async =>
        Directory(p.join(tmp.path, 'updates'))..createSync(recursive: true),
    opener: opener ?? (path) async => OpenResult(type: ResultType.done),
  );

  http.Client binaryClient(
    List<int> body, {
    int status = 200,
    void Function(http.Request)? onRequest,
  }) {
    return MockClient((request) async {
      onRequest?.call(request);
      return http.Response.bytes(
        body,
        status,
        headers: {'content-length': '${body.length}'},
      );
    });
  }

  group('UpdateLogic', () {
    test('isNewer only for strictly greater remote build', () {
      expect(UpdateLogic.isNewer(2, 1), isTrue);
      expect(UpdateLogic.isNewer(1, 1), isFalse);
      expect(UpdateLogic.isNewer(0, 1), isFalse);
      expect(UpdateLogic.isNewer(5, 0), isTrue);
    });

    test('forced when mandatory flag is set', () {
      final info = infoFrom(manifest(mandatory: true));
      expect(UpdateLogic.isForced(info, 1), isTrue);
    });

    test('forced when local build is below min_supported_build', () {
      final info = infoFrom(manifest(minSupported: 3));
      expect(UpdateLogic.isForced(info, 2), isTrue);
      expect(UpdateLogic.isForced(info, 3), isFalse);
    });

    test('optional update when not mandatory and above min supported', () {
      final info = infoFrom(manifest());
      expect(UpdateLogic.isForced(info, 1), isFalse);
    });
  });

  group('UpdateService.check', () {
    test(
      'newer manifest build is offered and sends platform/version/abi query',
      () async {
        Uri? seen;
        final api = apiReturning(manifest(), onRequest: (r) => seen = r.url);
        final svc = service(api: api, httpClient: binaryClient(apk));
        final status = await svc.check();
        expect(status.available, isTrue);
        expect(status.hasUpdate, isTrue);
        expect(status.forced, isFalse);
        expect(status.currentBuild, 1);
        expect(status.currentVersion, '1.0.0');
        expect(status.latest!.version, '1.1.0');
        expect(status.latest!.buildNumber, 2);
        expect(status.latest!.changelog, ['اصلاح OCR', 'بهبود پایداری']);
        expect(seen!.path, endsWith('/app/update'));
        expect(seen!.queryParameters['platform'], 'android');
        expect(seen!.queryParameters['version_code'], '1');
        expect(seen!.queryParameters['abi'], 'arm64-v8a');
      },
    );

    test(
      'same build is not offered even if server says update_available',
      () async {
        final api = apiReturning(manifest(build: 1));
        final status = await service(
          api: api,
          httpClient: binaryClient(apk),
        ).check();
        expect(status.available, isFalse);
        expect(status.hasUpdate, isFalse);
      },
    );

    test('older remote build is not offered', () async {
      final api = apiReturning(manifest(build: 0));
      final status = await service(
        api: api,
        httpClient: binaryClient(apk),
      ).check();
      expect(status.available, isFalse);
    });

    test('null latest yields up-to-date state', () async {
      final api = apiReturning({
        'update_available': false,
        'current_version_code': 1,
        'latest': null,
      });
      final status = await service(
        api: api,
        httpClient: binaryClient(apk),
      ).check();
      expect(status.latest, isNull);
      expect(status.available, isFalse);
    });

    test(
      'mandatory manifest yields forced update and min supported rule works',
      () async {
        final api = apiReturning(manifest(mandatory: true));
        final status = await service(
          api: api,
          httpClient: binaryClient(apk),
        ).check();
        expect(status.available, isTrue);
        expect(status.forced, isTrue);
      },
    );

    test('min_supported_build above local build forces update', () async {
      final api = apiReturning(manifest(build: 2, minSupported: 2));
      final status = await service(
        api: api,
        httpClient: binaryClient(apk),
      ).check();
      expect(status.forced, isTrue);
    });
  });

  group('UpdateService.downloadUpdate', () {
    test('direct download verifies SHA-256 and reports progress', () async {
      final info = infoFrom(manifest());
      final progress = <int>[];
      final svc = service(
        api: apiReturning(manifest()),
        httpClient: binaryClient(apk),
      );
      final file = await svc.downloadUpdate(
        info,
        onProgress: (r, t) => progress.add(r),
      );
      expect(file.existsSync(), isTrue);
      expect(file.readAsBytesSync(), apk);
      expect(file.path, endsWith('azin-proforma-1.1.0+2.apk'));
      expect(progress.last, apk.length);
      expect(progress.every((r) => r <= apk.length), isTrue);
    });

    test('multi-part download concatenates parts in order and reports cumulative progress', () async {
      final first = apk.sublist(0, 10000);
      final second = apk.sublist(10000);
      final parts = [
        ApkPart(url: 'https://cdn.example.test/part1', size: first.length),
        ApkPart(url: 'https://cdn.example.test/part2', size: second.length),
      ];
      final info = UpdateInfo(
        version: '1.1.0',
        buildNumber: 2,
        apkUrl: '',
        sha256: sha(apk),
        size: apk.length,
        apkParts: parts,
      );
      final hosts = MockClient((request) async {
        if (request.url.path.endsWith('part1'))
          return http.Response.bytes(first, 200);
        if (request.url.path.endsWith('part2'))
          return http.Response.bytes(second, 200);
        return http.Response('not found', 404);
      });
      final svc = service(api: apiReturning(manifest()), httpClient: hosts);
      final progress = <int>[];
      final file = await svc.downloadUpdate(
        info,
        onProgress: (r, t) => progress.add(r),
      );
      expect(file.readAsBytesSync(), apk);
      expect(progress.first, first.length);
      expect(progress.last, apk.length);
    });

    test('missing SHA-256 is rejected before any HTTP request', () async {
      final info = UpdateInfo(
        version: '1.1.0',
        buildNumber: 2,
        apkUrl: 'https://cdn.example.test/app.apk',
        sha256: '',
        size: apk.length,
      );
      var requests = 0;
      final svc = service(
        api: apiReturning(manifest()),
        httpClient: binaryClient(apk, onRequest: (_) => requests++),
      );
      await expectLater(
        svc.downloadUpdate(info, onProgress: (_, __) {}),
        throwsA(
          isA<UpdateException>().having(
            (e) => e.message,
            'message',
            contains('چکسام'),
          ),
        ),
      );
      expect(requests, 0);
    });

    test('missing download URL is rejected', () async {
      final info = UpdateInfo(
        version: '1.1.0',
        buildNumber: 2,
        apkUrl: '',
        sha256: sha(apk),
        size: apk.length,
      );
      final svc = service(
        api: apiReturning(manifest()),
        httpClient: binaryClient(apk),
      );
      await expectLater(
        svc.downloadUpdate(info, onProgress: (_, __) {}),
        throwsA(
          isA<UpdateException>().having(
            (e) => e.message,
            'message',
            contains('نشانی دانلود'),
          ),
        ),
      );
    });

    test('HTTP 500 aborts the download and removes partial file', () async {
      final info = infoFrom(manifest());
      final svc = service(
        api: apiReturning(manifest()),
        httpClient: binaryClient(apk, status: 500),
      );
      await expectLater(
        svc.downloadUpdate(info, onProgress: (_, __) {}),
        throwsA(
          isA<UpdateException>().having(
            (e) => e.message,
            'message',
            contains('500'),
          ),
        ),
      );
      final dir = Directory(p.join(tmp.path, 'updates'));
      final leftovers = dir.existsSync()
          ? dir
                .listSync()
                .whereType<File>()
                .where((f) => f.path.endsWith('.part'))
                .toList()
          : <File>[];
      expect(leftovers, isEmpty);
    });

    test('size mismatch aborts download', () async {
      final info = UpdateInfo(
        version: '1.1.0',
        buildNumber: 2,
        apkUrl: 'https://cdn.example.test/app.apk',
        sha256: sha(apk),
        size: apk.length + 99,
      );
      final svc = service(
        api: apiReturning(manifest()),
        httpClient: binaryClient(apk),
      );
      await expectLater(
        svc.downloadUpdate(info, onProgress: (_, __) {}),
        throwsA(
          isA<UpdateException>().having(
            (e) => e.message,
            'message',
            contains('حجم'),
          ),
        ),
      );
    });

    test(
      'SHA-256 mismatch aborts and deletes the downloaded artifact',
      () async {
        final info = UpdateInfo(
          version: '1.1.0',
          buildNumber: 2,
          apkUrl: 'https://cdn.example.test/app.apk',
          sha256: sha(List<int>.filled(4, 1)),
          size: apk.length,
        );
        final svc = service(
          api: apiReturning(manifest()),
          httpClient: binaryClient(apk),
        );
        await expectLater(
          svc.downloadUpdate(info, onProgress: (_, __) {}),
          throwsA(
            isA<UpdateException>().having(
              (e) => e.message,
              'message',
              contains('چکسام'),
            ),
          ),
        );
        final dir = Directory(p.join(tmp.path, 'updates'));
        expect(
          dir.existsSync() &&
              dir.listSync().whereType<File>().any(
                (f) => f.path.endsWith('.apk'),
              ),
          isFalse,
        );
      },
    );

    test('installApk rejects missing file without invoking opener', () async {
      var opened = 0;
      final svc = service(
        api: apiReturning(manifest()),
        httpClient: binaryClient(apk),
        opener: (path) async {
          opened++;
          return OpenResult(type: ResultType.done);
        },
      );
      await expectLater(
        svc.installApk(File(p.join(tmp.path, 'missing.apk'))),
        throwsA(
          isA<UpdateException>().having(
            (e) => e.message,
            'message',
            contains('پیدا نشد'),
          ),
        ),
      );
      expect(opened, 0);
    });

    test(
      'installApk opens existing APK through the package installer',
      () async {
        var openedPath = '';
        final file = File(p.join(tmp.path, 'app.apk'))..writeAsBytesSync(apk);
        final svc = service(
          api: apiReturning(manifest()),
          httpClient: binaryClient(apk),
          opener: (path) async {
            openedPath = path;
            return OpenResult(type: ResultType.done);
          },
        );
        await svc.installApk(file);
        expect(openedPath, file.path);
      },
    );

    test('installApk surfaces installer permission error in Persian', () async {
      final file = File(p.join(tmp.path, 'app.apk'))..writeAsBytesSync(apk);
      final svc = service(
        api: apiReturning(manifest()),
        httpClient: binaryClient(apk),
        opener: (path) async => OpenResult(type: ResultType.permissionDenied),
      );
      await expectLater(
        svc.installApk(file),
        throwsA(
          isA<UpdateException>().having(
            (e) => e.message,
            'message',
            contains('اجازه'),
          ),
        ),
      );
    });
  });

  group('UpdateController state', () {
    test('successful check stores status and clearError', () async {
      final svc = service(
        api: apiReturning(manifest()),
        httpClient: binaryClient(apk),
      );
      final controller = UpdateController(svc);
      await controller.check();
      expect(controller.state.checking, isFalse);
      expect(controller.state.hasUpdate, isTrue);
      expect(controller.state.error, isNull);
      expect(controller.state.forced, isFalse);
      controller.dispose();
    });

    test('failed check exposes error unless silent', () async {
      final api = azinApiReturningError();
      final svc = service(api: api, httpClient: binaryClient(apk));
      final controller = UpdateController(svc);
      await controller.check();
      expect(controller.state.error, isNotNull);
      expect(controller.state.hasUpdate, isFalse);
      await controller.check(silent: true);
      expect(controller.state.error, isNull);
      controller.dispose();
    });

    test('dismiss hides optional update, downloadAndInstall reaches verified ready state', () async {
      var opened = '';
      final svc = service(
        api: apiReturning(manifest()),
        httpClient: binaryClient(apk),
        opener: (path) async {
          opened = path;
          return OpenResult(type: ResultType.done);
        },
      );
      final controller = UpdateController(svc);
      await controller.check();
      controller.dismiss();
      expect(controller.state.dismissed, isTrue);
      await controller.downloadAndInstall();
      expect(controller.state.error, isNull);
      expect(controller.state.downloading, isFalse);
      expect(controller.state.verifying, isFalse);
      expect(controller.state.readyPath, isNotNull);
      expect(File(controller.state.readyPath!).existsSync(), isTrue);
      expect(opened, controller.state.readyPath);
      controller.dispose();
    });
  });
}

AzinApi azinApiReturningError() => AzinApi(
  baseUrl: 'https://example.test/wp-json/azin/v1',
  client: MockClient((request) async => http.Response('server down', 500)),
);
