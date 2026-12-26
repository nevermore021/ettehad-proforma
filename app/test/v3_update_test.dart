import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:azin_proforma/core/api/api_client.dart';
import 'package:azin_proforma/core/models/models.dart';
import 'package:azin_proforma/core/services/update_service.dart';
import 'package:azin_proforma/core/theme/app_scroll_behavior.dart';
import 'package:crypto/crypto.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:open_filex/open_filex.dart';
import 'package:path/path.dart' as p;

String sha(List<int> bytes) => sha256.convert(bytes).toString();

List<int> makeApk([int length = 40000]) {
  final bytes = List<int>.generate(length, (i) => (i * 17 + 3) % 256);
  bytes[0] = 0x50; // P
  bytes[1] = 0x4B; // K
  bytes[2] = 0x03;
  bytes[3] = 0x04;
  return bytes;
}

AzinApi apiReturning(Object body, {int status = 200}) => AzinApi(
  baseUrl: 'https://example.test/wp-json/azin/v1',
  client: MockClient(
    (_) async => http.Response.bytes(
      utf8.encode(jsonEncode(body)),
      status,
      headers: {'content-type': 'application/json; charset=utf-8'},
    ),
  ),
);

Map<String, dynamic> latestJson({
  int versionCode = 4,
  String version = '3.0.0',
  String? apkUrl = 'https://cdn.example.test/azin.apk',
  List<Map<String, dynamic>> parts = const [],
  String? sha256Hex,
  int? size,
  bool? downloadEnabled,
  String supportedPlatform = 'android',
  bool mandatory = false,
  int minSupported = 0,
  String updateType = 'optional',
  required List<int> apk,
}) => {
  'version': version,
  'version_code': versionCode,
  'version_code_alias': versionCode,
  'minimum_supported_version': '2.0.0',
  'release_notes': 'line one\nline two',
  'apk_download_url': apkUrl ?? '',
  'apk_url': apkUrl ?? '',
  'apk_parts': parts,
  'apk_size': size ?? apk.length,
  'size': size ?? apk.length,
  'sha256': sha256Hex ?? sha(apk),
  'release_date': '2026-12-27T00:00:00Z',
  'published_at': '2026-12-27T00:00:00Z',
  'changelog': const ['line one', 'line two'],
  'supported_platform': supportedPlatform,
  'download_enabled': downloadEnabled ?? true,
  'mandatory': mandatory,
  'min_supported_build': minSupported,
  'update_type': updateType,
};

class ChunkedClient extends http.BaseClient {
  ChunkedClient(this.length);
  final int length;
  final controller = StreamController<List<int>>();

  @override
  Future<http.StreamedResponse> send(http.BaseRequest request) async =>
      http.StreamedResponse(controller.stream, 200, contentLength: length);
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  late Directory tmp;
  late List<int> apk;

  setUp(() {
    tmp = Directory.systemTemp.createTempSync('azin_v3_update_test_');
    apk = makeApk();
  });

  tearDown(() {
    try {
      tmp.deleteSync(recursive: true);
    } catch (_) {}
  });

  UpdateService service({
    required http.Client httpClient,
    Object? apiBody,
    Future<OpenResult> Function(String path)? opener,
    int localBuild = 3,
  }) => UpdateService(
    api: apiReturning(
      apiBody ??
          {
            'update_available': true,
            'update_type': 'optional',
            'current_version_code': localBuild,
            'latest': latestJson(apk: apk),
          },
    ),
    httpClient: httpClient,
    versionProvider: () async =>
        AppVersionInfo(version: '2.0.0', buildNumber: localBuild),
    directoryProvider: () async =>
        Directory(p.join(tmp.path, 'updates'))..createSync(recursive: true),
    opener: opener ?? (path) async => OpenResult(type: ResultType.done),
  );

  UpdateInfo infoFrom(Map<String, dynamic> json) => UpdateInfo.fromJson(json);

  group('V3 update contract', () {
    test(
      'fromJson reads version_code, release notes, platform and download flag',
      () {
        final info = infoFrom(latestJson(apk: apk));
        expect(info.effectiveVersionCode, 4);
        expect(info.buildNumber, 4);
        expect(info.minimumSupportedVersion, '2.0.0');
        expect(info.releaseNotes, 'line one\nline two');
        expect(info.apkUrl, 'https://cdn.example.test/azin.apk');
        expect(info.size, apk.length);
        expect(info.hasValidSha256, isTrue);
        expect(info.downloadEnabled, isTrue);
        expect(info.supportsPlatform('android'), isTrue);
      },
    );

    test('platform check rejects a non-android manifest', () {
      final info = infoFrom(latestJson(apk: apk, supportedPlatform: 'ios'));
      expect(info.supportsPlatform('android'), isFalse);
      expect(UpdateLogic.canOffer(info, 3, 'android'), isFalse);
    });

    test(
      'canOffer requires newer build, HTTPS, valid SHA and enabled download',
      () {
        final good = infoFrom(latestJson(apk: apk));
        expect(UpdateLogic.canOffer(good, 3, 'android'), isTrue);
        expect(UpdateLogic.canOffer(good, 4, 'android'), isFalse);
        expect(UpdateLogic.canOffer(good, 5, 'android'), isFalse);
        final httpUrl = infoFrom(
          latestJson(apk: apk, apkUrl: 'http://cdn.example.test/azin.apk'),
        );
        expect(UpdateLogic.canOffer(httpUrl, 3, 'android'), isFalse);
        final badSha = infoFrom(latestJson(apk: apk, sha256Hex: 'xyz'));
        expect(UpdateLogic.canOffer(badSha, 3, 'android'), isFalse);
        final disabled = infoFrom(latestJson(apk: apk, downloadEnabled: false));
        expect(UpdateLogic.canOffer(disabled, 3, 'android'), isFalse);
        final noSize = infoFrom(latestJson(apk: apk, size: 0));
        expect(UpdateLogic.canOffer(noSize, 3, 'android'), isFalse);
      },
    );

    test(
      'check does not offer disabled / non-android / older downloads',
      () async {
        final disabled = service(
          httpClient: MockClient((_) async => http.Response('', 500)),
          apiBody: {
            'update_available': true,
            'latest': latestJson(apk: apk, downloadEnabled: false),
          },
        );
        expect((await disabled.check()).hasUpdate, isFalse);
        final ios = service(
          httpClient: MockClient((_) async => http.Response('', 500)),
          apiBody: {
            'update_available': true,
            'latest': latestJson(apk: apk, supportedPlatform: 'ios'),
          },
        );
        expect((await ios.check()).hasUpdate, isFalse);
        final older = service(
          httpClient: MockClient((_) async => http.Response('', 500)),
          apiBody: {
            'update_available': true,
            'latest': latestJson(apk: apk, versionCode: 3),
          },
        );
        expect((await older.check()).hasUpdate, isFalse);
      },
    );

    test(
      'check offers newer V3 manifest and marks forced update_type',
      () async {
        final forced = service(
          httpClient: MockClient((_) async => http.Response('', 500)),
          apiBody: {
            'update_available': true,
            'update_type': 'mandatory',
            'latest': latestJson(
              apk: apk,
              mandatory: true,
              updateType: 'mandatory',
            ),
          },
        );
        final status = await forced.check();
        expect(status.hasUpdate, isTrue);
        expect(status.forced, isTrue);
        expect(status.latest!.releaseNotes, contains('line one'));
        expect(status.currentBuild, 3);
      },
    );
  });

  group('V3 update download safety and resume', () {
    test('non-HTTPS URL is rejected before any HTTP request', () async {
      var requests = 0;
      final info = infoFrom(
        latestJson(apk: apk, apkUrl: 'http://cdn.example.test/azin.apk'),
      );
      final svc = service(
        httpClient: MockClient((_) async {
          requests++;
          return http.Response.bytes(apk, 200);
        }),
      );
      await expectLater(
        svc.downloadUpdate(info, onProgress: (_, _) {}),
        throwsA(
          isA<UpdateException>().having(
            (e) => e.message,
            'message',
            contains('HTTPS'),
          ),
        ),
      );
      expect(requests, 0);
    });

    test('download_enabled=false is rejected before HTTP', () async {
      var requests = 0;
      final info = infoFrom(latestJson(apk: apk, downloadEnabled: false));
      final svc = service(
        httpClient: MockClient((_) async {
          requests++;
          return http.Response.bytes(apk, 200);
        }),
      );
      await expectLater(
        svc.downloadUpdate(info, onProgress: (_, _) {}),
        throwsA(isA<UpdateException>()),
      );
      expect(requests, 0);
    });

    test(
      'resumes a partial .part file with an HTTP Range request (206)',
      () async {
        final half = apk.length ~/ 2;
        final dir = Directory(p.join(tmp.path, 'updates'))..createSync();
        final part = File(p.join(dir.path, 'azin-proforma-3.0.0+4.apk.part'))
          ..writeAsBytesSync(apk.sublist(0, half));
        expect(part.existsSync(), isTrue);
        String? range;
        final info = infoFrom(latestJson(apk: apk));
        final progress = <int>[];
        final svc = service(
          httpClient: MockClient((request) async {
            range = request.headers['range'] ?? request.headers['Range'];
            return http.Response.bytes(
              apk.sublist(half),
              206,
              headers: {
                'content-range': 'bytes $half-${apk.length - 1}/${apk.length}',
                'content-length': '${apk.length - half}',
              },
            );
          }),
        );
        final file = await svc.downloadUpdate(
          info,
          onProgress: (received, total) => progress.add(received),
        );
        expect(range, 'bytes=$half-');
        expect(file.readAsBytesSync(), apk);
        expect(progress.first, greaterThanOrEqualTo(half));
        expect(progress.last, apk.length);
        expect(part.existsSync(), isFalse);
      },
    );

    test('server ignoring Range (200) restarts the part cleanly', () async {
      final half = apk.length ~/ 2;
      final dir = Directory(p.join(tmp.path, 'updates'))..createSync();
      File(p.join(dir.path, 'azin-proforma-3.0.0+4.apk.part'))
          .writeAsBytesSync(List<int>.filled(half, 0x11));
      String? range;
      final info = infoFrom(latestJson(apk: apk));
      final svc = service(
        httpClient: MockClient((request) async {
          range = request.headers['range'] ?? request.headers['Range'];
          return http.Response.bytes(apk, 200);
        }),
      );
      final file = await svc.downloadUpdate(info, onProgress: (_, _) {});
      expect(range, 'bytes=$half-');
      expect(file.readAsBytesSync(), apk);
    });

    test('resumes multi-part download from the correct part offset', () async {
      final first = apk.sublist(0, 15000);
      final second = apk.sublist(15000);
      final dir = Directory(p.join(tmp.path, 'updates'))..createSync();
      final halfOfSecond = 5000;
      File(p.join(dir.path, 'azin-proforma-3.0.0+4.apk.part'))
          .writeAsBytesSync([...first, ...second.sublist(0, halfOfSecond)]);
      final seen = <String>[];
      final info = infoFrom(
        latestJson(
          apk: apk,
          apkUrl: null,
          size: apk.length,
          parts: [
            {'url': 'https://cdn.example.test/part1', 'size': first.length},
            {'url': 'https://cdn.example.test/part2', 'size': second.length},
          ],
        ),
      );
      final svc = service(
        httpClient: MockClient((request) async {
          seen.add(request.url.path.split('/').last);
          if (request.url.path.endsWith('part2')) {
            expect(request.headers['range'], 'bytes=$halfOfSecond-');
            return http.Response.bytes(
              second.sublist(halfOfSecond),
              206,
              headers: {
                'content-range':
                    'bytes $halfOfSecond-${second.length - 1}/${second.length}',
              },
            );
          }
          return http.Response('unexpected', 500);
        }),
      );
      final file = await svc.downloadUpdate(info, onProgress: (_, _) {});
      expect(seen, ['part2']);
      expect(file.readAsBytesSync(), apk);
    });

    test('cancel keeps the partial file so the next attempt resumes', () async {
      final half = apk.length ~/ 2;
      final info = infoFrom(latestJson(apk: apk));
      final client = ChunkedClient(apk.length);
      var cancelled = false;
      final svc = service(httpClient: client);
      final future = svc.downloadUpdate(
        info,
        onProgress: (received, total) {
          if (!cancelled && received >= half) {
            cancelled = true;
            svc.cancel();
          }
        },
      );
      await Future<void>.delayed(const Duration(milliseconds: 10));
      client.controller.add(apk.sublist(0, half));
      await Future<void>.delayed(const Duration(milliseconds: 30));
      client.controller.add(apk.sublist(half));
      await client.controller.close();
      await expectLater(
        future,
        throwsA(
          isA<UpdateException>().having(
            (e) => e.message,
            'message',
            contains('لغو'),
          ),
        ),
      );
      final part = File(
        p.join(tmp.path, 'updates', 'azin-proforma-3.0.0+4.apk.part'),
      );
      expect(part.existsSync(), isTrue);
      expect(part.lengthSync(), half);
    });

    test(
      'truncated response keeps .part and reports incomplete size',
      () async {
        final half = apk.length ~/ 2;
        final info = infoFrom(latestJson(apk: apk));
        final svc = service(
          httpClient: MockClient(
            (_) async => http.Response.bytes(apk.sublist(0, half), 200),
          ),
        );
        await expectLater(
          svc.downloadUpdate(info, onProgress: (_, _) {}),
          throwsA(
            isA<UpdateException>().having(
              (e) => e.message,
              'message',
              contains('حجم'),
            ),
          ),
        );
        final part = File(
          p.join(tmp.path, 'updates', 'azin-proforma-3.0.0+4.apk.part'),
        );
        expect(part.existsSync(), isTrue);
        expect(part.lengthSync(), half);
      },
    );

    test('wrong SHA deletes the .part file', () async {
      final info = infoFrom(
        latestJson(apk: apk, sha256Hex: sha(List<int>.filled(8, 9))),
      );
      final svc = service(
        httpClient: MockClient((_) async => http.Response.bytes(apk, 200)),
      );
      await expectLater(
        svc.downloadUpdate(info, onProgress: (_, _) {}),
        throwsA(isA<UpdateException>()),
      );
      final part = File(
        p.join(tmp.path, 'updates', 'azin-proforma-3.0.0+4.apk.part'),
      );
      final target = File(
        p.join(tmp.path, 'updates', 'azin-proforma-3.0.0+4.apk'),
      );
      expect(part.existsSync(), isFalse);
      expect(target.existsSync(), isFalse);
    });

    test('install rejects a file that is not an APK archive', () async {
      var opened = 0;
      final file = File(p.join(tmp.path, 'fake.apk'))
        ..writeAsBytesSync(utf8.encode('not an apk'));
      final svc = service(
        httpClient: MockClient((_) async => http.Response('', 500)),
        opener: (path) async {
          opened++;
          return OpenResult(type: ResultType.done);
        },
      );
      await expectLater(
        svc.installApk(file),
        throwsA(
          isA<UpdateException>().having(
            (e) => e.message,
            'message',
            contains('معتبر'),
          ),
        ),
      );
      expect(opened, 0);
    });
  });

  group('Scroll behaviour (RTL overscroll clipping)', () {
    testWidgets('uses glow indicator instead of stretching content', (
      tester,
    ) async {
      late BuildContext hostContext;
      await tester.pumpWidget(
        MaterialApp(
          scrollBehavior: const AzinScrollBehavior(),
          home: Builder(
            builder: (context) {
              hostContext = context;
              return ListView(
                children: const [
                  SizedBox(height: 200),
                  SizedBox(height: 200),
                  SizedBox(height: 400),
                ],
              );
            },
          ),
        ),
      );
      final indicator = const AzinScrollBehavior().buildOverscrollIndicator(
        hostContext,
        const SizedBox.shrink(),
        const ScrollableDetails(direction: AxisDirection.left),
      );
      expect(indicator, isA<GlowingOverscrollIndicator>());
      expect(find.byType(StretchingOverscrollIndicator), findsNothing);
    });
  });
}
