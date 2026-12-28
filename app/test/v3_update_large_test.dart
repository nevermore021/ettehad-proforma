import 'dart:convert';
import 'dart:io';
import 'dart:math' as math;
import 'dart:typed_data';

import 'package:azin_proforma/core/api/api_client.dart';
import 'package:azin_proforma/core/models/models.dart';
import 'package:azin_proforma/core/services/update_service.dart';
import 'package:crypto/crypto.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/io_client.dart';
import 'package:http/testing.dart';

/// Delivered V3.0.0 arm64 release APK size (SHA-256
/// f800e27ab4505f091fe233504a7b3b8f19dacb4b8ad57314805e940a0eea8a75) and the
/// part size used by scripts/publish-release.mjs for shared-host upload limits.
/// Part 2 is 18,058,475 bytes (75,730,155 - 57,671,680), matching the live
/// manifest's two parts. (An earlier draft release was 75,730,243 bytes; that
/// stale constant was fixed during the 3.0.0 final audit.)
const int kReleaseApkBytes = 75730155;
const int kReleasePart2Bytes = 18058475;
const int kHostPartBytes = 55 * 1024 * 1024; // 57,671,680

String? findOpenssl() {
  final candidates = <String>[
    'openssl',
    r'C:\msys64\ucrt64\bin\openssl.exe',
    r'C:\Program Files\Git\usr\bin\openssl.exe',
    '/usr/bin/openssl',
  ];
  for (final c in candidates) {
    try {
      final r = Process.runSync(c, ['version']);
      if (r.exitCode == 0) return c;
    } catch (_) {
      // try next candidate
    }
  }
  return null;
}

Uint8List buildPayload() {
  final override = Platform.environment['AZIN_UPDATE_TEST_APK'];
  if (override != null && override.isNotEmpty && File(override).existsSync()) {
    return File(override).readAsBytesSync();
  }
  final bytes = Uint8List(kReleaseApkBytes);
  for (var i = 0; i < bytes.length; i++) {
    bytes[i] = (i * 31 + 7) & 0xff;
  }
  // ZIP local file header magic, so the artifact looks like an APK.
  bytes[0] = 0x50;
  bytes[1] = 0x4B;
  bytes[2] = 0x03;
  bytes[3] = 0x04;
  return bytes;
}

void main() {
  // flutter_test may install a mock HttpClient; use real sockets for this
  // local HTTPS loopback test.
  HttpOverrides.global = null;

  test('downloads a 75.7 MB two-part update over HTTPS with Range resume and SHA-256', () async {
    final openssl = findOpenssl();
    if (openssl == null) {
      markTestSkipped('openssl is not available on this machine');
      return;
    }

    final work = await Directory.systemTemp.createTemp('azin_update_big_');
    final certFile = File('${work.path}/cert.pem');
    final keyFile = File('${work.path}/key.pem');
    final gen = await Process.run(openssl, [
      'req',
      '-x509',
      '-newkey',
      'rsa:2048',
      '-keyout',
      keyFile.path,
      '-out',
      certFile.path,
      '-days',
      '1',
      '-nodes',
      '-subj',
      '/CN=127.0.0.1',
    ]);
    expect(gen.exitCode, 0, reason: '${gen.stderr}');

    final payload = buildPayload();
    final total = payload.length;
    // Keep the fixture anchored to the delivered 3.0.0 artifact unless the
    // caller explicitly supplies another real APK via AZIN_UPDATE_TEST_APK.
    final apkOverride = Platform.environment['AZIN_UPDATE_TEST_APK'];
    if (apkOverride == null || apkOverride.isEmpty) {
      expect(total, kReleaseApkBytes);
      expect(kReleaseApkBytes - kHostPartBytes, kReleasePart2Bytes);
      expect(total - kHostPartBytes, kReleasePart2Bytes);
    }
    final part1 = Uint8List.sublistView(
      payload,
      0,
      math.min(kHostPartBytes, total),
    );
    final part2 = total > kHostPartBytes
        ? Uint8List.sublistView(payload, kHostPartBytes, total)
        : Uint8List(0);
    final parts = [part1, if (part2.isNotEmpty) part2];
    final digest = sha256.convert(payload).toString();

    final context = SecurityContext()
      ..useCertificateChain(certFile.path)
      ..usePrivateKey(keyFile.path);
    final server = await HttpServer.bindSecure(
      InternetAddress.loopbackIPv4,
      0,
      context,
    );
    final requests = <String>[];
    final sub = server.listen((req) async {
      final path = req.uri.path;
      final range = req.headers.value('range') ?? '';
      requests.add('$path|$range');
      final index = path == '/part1.bin'
          ? 0
          : (path == '/part2.bin' && parts.length > 1 ? 1 : -1);
      if (index < 0) {
        req.response.statusCode = 404;
        await req.response.close();
        return;
      }
      final part = parts[index];
      var start = 0;
      final m = RegExp(r'^bytes=(\d+)-').firstMatch(range);
      if (m != null) {
        start = int.parse(m.group(1)!);
        req.response.statusCode = 206;
        req.response.headers.set(
          'content-range',
          'bytes $start-${part.length - 1}/${part.length}',
        );
      } else {
        req.response.statusCode = 200;
      }
      req.response.headers.set('content-length', '${part.length - start}');
      const chunk = 1 << 20;
      try {
        for (var o = start; o < part.length; o += chunk) {
          final end = math.min(o + chunk, part.length);
          req.response.add(Uint8List.sublistView(part, o, end));
          await req.response.flush();
        }
        await req.response.close();
      } catch (_) {
        // The client cancelled the download mid-part; that is expected.
      }
    });

    try {
      final port = server.port;
      final base = 'https://127.0.0.1:$port';
      final manifest = <String, dynamic>{
        'version': '3.0.0',
        'version_code': 4,
        'build_number': 4,
        'minimum_supported_version': '1.0.0',
        'min_supported_build': 2,
        'release_notes': 'big update test',
        'changelog': ['big update test'],
        'apk_download_url': '',
        'apk_url': '',
        'apk_parts': [
          for (var i = 0; i < parts.length; i++)
            {'url': '$base/part${i + 1}.bin', 'size': parts[i].length},
        ],
        'apk_size': total,
        'size': total,
        'sha256': digest,
        'release_date': '2026-12-26',
        'published_at': '2026-12-26T00:00:00Z',
        'supported_platform': 'android',
        'download_enabled': true,
        'mandatory': false,
        'update_type': 'optional',
      };
      final info = UpdateInfo.fromJson(manifest);
      expect(info.isInstallable, isTrue);
      expect(info.downloadSources.length, parts.length);
      expect(parts.fold<int>(0, (s, p) => s + p.length), total);

      final httpClient = IOClient(
        HttpClient()..badCertificateCallback = (_, _, _) => true,
      );
      final api = AzinApi(
        baseUrl: '$base/wp-json/azin/v1',
        client: MockClient(
          (_) async => http.Response(
            jsonEncode({'update_available': false, 'latest': null}),
            200,
            headers: {'content-type': 'application/json; charset=utf-8'},
          ),
        ),
      );
      final updateDir = Directory('${work.path}/updates');
      final service = UpdateService(
        api: api,
        httpClient: httpClient,
        versionProvider: () async =>
            const AppVersionInfo(version: '1.0.0', buildNumber: 2),
        directoryProvider: () async => updateDir,
      );

      final cancelAt = total ~/ 2;
      var cancelTriggered = false;
      await expectLater(
        service.downloadUpdate(
          info,
          onProgress: (received, totalBytes) {
            if (!cancelTriggered && received >= cancelAt) {
              cancelTriggered = true;
              service.cancel();
            }
          },
        ),
        throwsA(isA<UpdateException>()),
      );
      expect(cancelTriggered, isTrue);
      final part = File('${updateDir.path}/azin-proforma-3.0.0+4.apk.part');
      expect(part.existsSync(), isTrue);
      final kept = part.lengthSync();
      expect(kept, greaterThanOrEqualTo(cancelAt));
      expect(kept, lessThan(total));
      expect(requests.first, '/part1.bin|');
      expect(requests.any((r) => r.startsWith('/part2.bin')), isFalse);

      var verifyingCalled = false;
      var finalReceived = 0;
      var finalTotal = 0;
      final file = await service.downloadUpdate(
        info,
        onProgress: (received, totalBytes) {
          finalReceived = received;
          finalTotal = totalBytes;
        },
        onVerifying: () => verifyingCalled = true,
      );
      expect(verifyingCalled, isTrue);
      expect(finalReceived, total);
      expect(finalTotal, total);
      expect(file.path.endsWith('azin-proforma-3.0.0+4.apk'), isTrue);
      expect(file.lengthSync(), total);
      expect(part.existsSync(), isFalse);

      final resumed = requests.where((r) => r == '/part1.bin|bytes=$kept-');
      expect(resumed.length, 1, reason: 'requests: $requests');
      expect(requests.contains('/part2.bin|'), isTrue);
      if (total > kHostPartBytes) {
        expect(requests.any((r) => r.startsWith('/part2.bin|')), isTrue);
      }

      final out = <int>[];
      final sink = sha256.startChunkedConversion(
        _CollectSink((d) => out.addAll(d.bytes)),
      );
      await for (final chunk in file.openRead()) {
        sink.add(chunk);
      }
      sink.close();
      expect(
        out.map((b) => b.toRadixString(16).padLeft(2, '0')).join(),
        digest,
      );
    } finally {
      await sub.cancel();
      await server.close(force: true);
      await work.delete(recursive: true);
    }
    // Generating a ~75.7 MB synthetic payload, SHA-256 hashing it and streaming
    // it twice over TLS is wall-clock heavy; under a loaded CI runner the old
    // 3-minute limit was exceeded (TimeoutException). Keep the full assertions
    // and give the test a realistic budget instead of a tight 180 seconds.
  }, timeout: const Timeout(Duration(minutes: 8)));
}

class _CollectSink implements Sink<Digest> {
  _CollectSink(this.onDigest);
  final void Function(Digest) onDigest;
  @override
  void add(Digest data) => onDigest(data);
  @override
  void close() {}
}
