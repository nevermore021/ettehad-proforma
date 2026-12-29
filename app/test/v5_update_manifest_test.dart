import 'dart:convert';
import 'dart:io';

import 'package:azin_proforma/core/api/api_client.dart';
import 'package:azin_proforma/core/services/update_service.dart';
import 'package:azin_proforma/core/services/update_manifest_verifier.dart';
import 'package:cryptography/cryptography.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  late Directory tmp;
  late Ed25519 algorithm;
  late SimpleKeyPair keyPair;
  late String publicKeyBase64;

  setUp(() async {
    tmp = Directory.systemTemp.createTempSync('azin_v5_manifest_');
    algorithm = Ed25519();
    keyPair = await algorithm.newKeyPair();
    final publicKey = await keyPair.extractPublicKey();
    publicKeyBase64 = base64Encode(publicKey.bytes);
  });

  tearDown(() {
    try {
      tmp.deleteSync(recursive: true);
    } catch (_) {}
  });

  Map<String, dynamic> baseManifest({
    bool mandatory = false,
    int minSupported = 0,
    int versionCode = 5,
    String version = '4.2.0',
  }) => {
    'version': version,
    'version_code': versionCode,
    'build_number': versionCode,
    'minimum_supported_version': '1.0.0',
    'min_supported_build': minSupported,
    'mandatory': mandatory,
    'update_type': mandatory ? 'mandatory' : 'optional',
    'release_notes': 'test release',
    'release_date': '2026-12-29T00:00:00Z',
    'published_at': '2026-12-29T00:00:00Z',
    'changelog': ['line one'],
    'size': 24500000,
    'apk_size': 24500000,
    'sha256': 'a' * 64,
    'apk_url': 'https://cdn.example.test/app.apk',
    'apk_download_url': 'https://cdn.example.test/app.apk',
    'apk_parts': <Map<String, dynamic>>[],
    'supported_platform': 'android',
    'download_enabled': true,
  };

  Future<Map<String, dynamic>> signedLatest(
    Map<String, dynamic> manifest, {
    SimpleKeyPair? signer,
    String? publicKeyOverride,
  }) async {
    final payload = jsonEncode(manifest);
    final signature = await algorithm.sign(
      utf8.encode(payload),
      keyPair: signer ?? keyPair,
    );
    final envelope = <String, dynamic>{
      ...manifest,
      'signature': base64Encode(signature.bytes),
      'signature_algorithm': 'ed25519',
      'signed_payload': payload,
      if (publicKeyOverride != null)
        'signature_algorithm_expected': publicKeyOverride,
    };
    return envelope;
  }

  AzinApi apiWithLatest(Map<String, dynamic>? latest, {int localBuild = 4}) {
    final body = <String, dynamic>{
      'update_available': latest != null,
      'current_version_code': localBuild,
      'latest': latest,
    };
    return AzinApi(
      baseUrl: 'https://example.test/wp-json/azin/v1',
      client: MockClient(
        (_) async => http.Response.bytes(
          utf8.encode(jsonEncode(body)),
          200,
          headers: {'content-type': 'application/json; charset=utf-8'},
        ),
      ),
    );
  }

  UpdateService service({
    required Map<String, dynamic>? latest,
    int localBuild = 4,
    bool allowUnsigned = false,
    String? publicKey,
  }) => UpdateService(
    api: apiWithLatest(latest, localBuild: localBuild),
    httpClient: MockClient((_) async => http.Response('', 500)),
    versionProvider: () async =>
        AppVersionInfo(version: '4.1.0', buildNumber: localBuild),
    directoryProvider: () async =>
        Directory('${tmp.path}/updates')..createSync(recursive: true),
    manifestVerifier: UpdateManifestVerifier(
      publicKeyBase64: publicKey ?? publicKeyBase64,
    ),
    allowUnsignedManifest: allowUnsigned,
  );

  test(
    'valid signed manifest is accepted and signed values are authoritative',
    () async {
      final manifest = baseManifest();
      final signed = await signedLatest(manifest);
      // Outer/normalized fields are not trusted; signed payload says build 5.
      signed['version_code'] = 999;
      signed['build_number'] = 999;
      signed['version'] = '99.0.0';
      signed['sha256'] = '0' * 64;
      final status = await service(latest: signed).check();
      expect(status.hasUpdate, isTrue);
      expect(status.latest!.effectiveVersionCode, 5);
      expect(status.latest!.version, '4.2.0');
      expect(status.latest!.sha256, 'a' * 64);
      expect(status.forced, isFalse);
    },
  );

  test('release-mode policy rejects an unsigned manifest', () async {
    final status = service(latest: baseManifest(), allowUnsigned: false);
    await expectLater(
      status.check(),
      throwsA(
        isA<UpdateException>().having(
          (e) => e.message,
          'message',
          contains('امضا'),
        ),
      ),
    );
  });

  test('debug/test policy still accepts legacy unsigned manifests', () async {
    final status = await service(
      latest: baseManifest(),
      allowUnsigned: true,
    ).check();
    expect(status.hasUpdate, isTrue);
    expect(status.latest!.effectiveVersionCode, 5);
  });

  test('tampered signed payload is rejected', () async {
    final manifest = baseManifest();
    final signed = await signedLatest(manifest);
    signed['signed_payload'] = (signed['signed_payload'] as String)
        .replaceFirst('"mandatory":false', '"mandatory":true');
    await expectLater(
      service(latest: signed).check(),
      throwsA(
        isA<UpdateException>().having(
          (e) => e.message,
          'message',
          contains('امضای دیجیتال'),
        ),
      ),
    );
  });

  test('signature from a different key is rejected', () async {
    final other = await Ed25519().newKeyPair();
    final signed = await signedLatest(baseManifest(), signer: other);
    await expectLater(
      service(latest: signed).check(),
      throwsA(isA<UpdateException>()),
    );
  });

  test('partial signature envelope is rejected even in debug', () async {
    final manifest = baseManifest();
    final signed = await signedLatest(manifest);
    signed.remove('signed_payload');
    await expectLater(
      service(latest: signed, allowUnsigned: true).check(),
      throwsA(
        isA<UpdateException>().having(
          (e) => e.message,
          'message',
          contains('ناقص'),
        ),
      ),
    );
  });

  test('unsupported signature algorithm is rejected', () async {
    final manifest = baseManifest();
    final signed = await signedLatest(manifest);
    signed['signature_algorithm'] = 'rsa-sha256';
    await expectLater(
      service(latest: signed).check(),
      throwsA(
        isA<UpdateException>().having(
          (e) => e.message,
          'message',
          contains('الگوریتم'),
        ),
      ),
    );
  });

  test('signed mandatory policy is enforced for older builds', () async {
    final signed = await signedLatest(baseManifest(mandatory: true));
    final status = await service(latest: signed, localBuild: 4).check();
    expect(status.hasUpdate, isTrue);
    expect(status.forced, isTrue);
  });

  test(
    'signed min_supported_build forces a build below the threshold',
    () async {
      final signed = await signedLatest(baseManifest(minSupported: 6));
      final status = await service(latest: signed, localBuild: 4).check();
      expect(status.forced, isTrue);
      final atThreshold = await service(latest: signed, localBuild: 6).check();
      expect(atThreshold.hasUpdate, isFalse);
    },
  );

  test(
    'fixture signed by the production key verifies with the pinned key',
    () async {
      final raw = await File(
        'test/fixtures/update_manifest_v5_signed_production.json',
      ).readAsString();
      final map = Map<String, dynamic>.from(jsonDecode(raw) as Map);
      final info = await UpdateManifestVerifier().verifyLatest(
        map,
        allowUnsigned: false,
      );
      expect(info.version, '4.2.0');
      expect(info.effectiveVersionCode, 7);
      expect(info.mandatory, isFalse);
      expect(info.sha256, 'c' * 64);
    },
  );

  test('bundled bootstrap policy is production-signed and valid', () async {
    final raw = await File('assets/update/bootstrap_manifest.json')
        .readAsString();
    final map = Map<String, dynamic>.from(jsonDecode(raw) as Map);
    final info = await UpdateManifestVerifier().verifyLatest(
      map,
      allowUnsigned: false,
    );
    expect(info.version, '4.4.0');
    expect(info.effectiveVersionCode, 9);
    expect(info.minSupportedBuild, 8);
    expect(info.mandatory, isFalse);
  });
}
