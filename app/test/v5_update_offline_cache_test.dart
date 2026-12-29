import 'dart:convert';
import 'dart:io';

import 'package:azin_proforma/core/api/api_client.dart';
import 'package:azin_proforma/core/services/update_manifest_store.dart';
import 'package:azin_proforma/core/services/update_service.dart';
import 'package:azin_proforma/core/services/update_manifest_verifier.dart';
import 'package:cryptography/cryptography.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  late Directory tmp;
  late Ed25519 algorithm;
  late SimpleKeyPair keyPair;
  late String publicKeyBase64;
  late SharedPreferences prefs;

  setUp(() async {
    tmp = Directory.systemTemp.createTempSync('azin_v5_cache_');
    algorithm = Ed25519();
    keyPair = await algorithm.newKeyPair();
    publicKeyBase64 = base64Encode((await keyPair.extractPublicKey()).bytes);
    SharedPreferences.setMockInitialValues({});
    prefs = await SharedPreferences.getInstance();
  });

  tearDown(() {
    try {
      tmp.deleteSync(recursive: true);
    } catch (_) {}
  });

  Map<String, dynamic> manifest({bool mandatory = false}) => {
    'version': '4.3.0',
    'version_code': 8,
    'build_number': 8,
    'minimum_supported_version': '1.0.0',
    'min_supported_build': mandatory ? 8 : 0,
    'mandatory': mandatory,
    'update_type': mandatory ? 'mandatory' : 'optional',
    'release_notes': 'cache test',
    'release_date': '2026-12-29T00:00:00Z',
    'published_at': '2026-12-29T00:00:00Z',
    'changelog': ['cache'],
    'size': 24500000,
    'apk_size': 24500000,
    'sha256': 'd' * 64,
    'apk_url': 'https://cdn.example.test/app.apk',
    'apk_download_url': 'https://cdn.example.test/app.apk',
    'apk_parts': <Map<String, dynamic>>[],
    'supported_platform': 'android',
    'download_enabled': true,
  };

  Future<Map<String, dynamic>> signed(Map<String, dynamic> raw) async {
    final payload = jsonEncode(raw);
    final sig = await algorithm.sign(utf8.encode(payload), keyPair: keyPair);
    return {
      ...raw,
      'signature': base64Encode(sig.bytes),
      'signature_algorithm': 'ed25519',
      'signed_payload': payload,
    };
  }

  AzinApi apiWithLatest(Map<String, dynamic> latest) => AzinApi(
    baseUrl: 'https://example.test/wp-json/azin/v1',
    client: MockClient(
      (_) async => http.Response.bytes(
        utf8.encode(jsonEncode({'update_available': true, 'latest': latest})),
        200,
        headers: {'content-type': 'application/json; charset=utf-8'},
      ),
    ),
  );

  AzinApi apiNetworkError() => AzinApi(
    baseUrl: 'https://example.test/wp-json/azin/v1',
    client: MockClient((_) async => http.Response('unavailable', 503)),
  );

  UpdateService service({
    required AzinApi api,
    bool allowUnsigned = false,
    Future<Map<String, dynamic>?> Function()? bootstrap,
  }) => UpdateService(
    api: api,
    httpClient: MockClient((_) async => http.Response('', 500)),
    versionProvider: () async =>
        const AppVersionInfo(version: '4.2.0', buildNumber: 4),
    directoryProvider: () async =>
        Directory('${tmp.path}/updates')..createSync(recursive: true),
    manifestVerifier: UpdateManifestVerifier(publicKeyBase64: publicKeyBase64),
    allowUnsignedManifest: allowUnsigned,
    manifestStore: SharedPreferencesUpdateManifestStore(prefs),
    bootstrapManifestLoader: bootstrap,
  );

  test(
    'verified signed mandatory manifest is persisted and enforced offline',
    () async {
      final online = service(
        api: apiWithLatest(await signed(manifest(mandatory: true))),
      );
      final first = await online.check();
      expect(first.forced, isTrue);
      expect(first.fromCache, isFalse);
      expect(
        prefs.getString(SharedPreferencesUpdateManifestStore.storageKey),
        isNotNull,
      );

      final offline = service(api: apiNetworkError());
      final cached = await offline.check();
      expect(cached.fromCache, isTrue);
      expect(cached.forced, isTrue);
      expect(cached.hasUpdate, isTrue);
      expect(cached.latest!.effectiveVersionCode, 8);
    },
  );

  test(
    'tampered cached manifest is rejected and network error surfaces',
    () async {
      final online = service(
        api: apiWithLatest(await signed(manifest(mandatory: true))),
      );
      await online.check();
      final raw = prefs.getString(
        SharedPreferencesUpdateManifestStore.storageKey,
      )!;
      final map = Map<String, dynamic>.from(jsonDecode(raw) as Map);
      map['signed_payload'] = (map['signed_payload'] as String).replaceFirst(
        '"mandatory":true',
        '"mandatory":false',
      );
      final tampered = jsonEncode(map);
      await prefs.setString(
        SharedPreferencesUpdateManifestStore.storageKey,
        tampered,
      );
      final offline = service(api: apiNetworkError());
      await expectLater(offline.check(), throwsA(isA<ApiException>()));
    },
  );

  test('reachable unsigned debug manifest clears stale signed cache', () async {
    final online = service(
      api: apiWithLatest(await signed(manifest(mandatory: true))),
    );
    await online.check();
    expect(
      prefs.getString(SharedPreferencesUpdateManifestStore.storageKey),
      isNotNull,
    );

    final debug = service(
      api: apiWithLatest(manifest(mandatory: false)),
      allowUnsigned: true,
    );
    final status = await debug.check();
    expect(status.forced, isFalse);
    expect(
      prefs.getString(SharedPreferencesUpdateManifestStore.storageKey),
      isNull,
    );

    final offline = service(api: apiNetworkError());
    await expectLater(offline.check(), throwsA(isA<ApiException>()));
  });

  test(
    'offline optional cached manifest is reported as cached and optional',
    () async {
      final online = service(api: apiWithLatest(await signed(manifest())));
      await online.check();
      final offline = service(api: apiNetworkError());
      final cached = await offline.check();
      expect(cached.fromCache, isTrue);
      expect(cached.hasUpdate, isTrue);
      expect(cached.forced, isFalse);
    },
  );

  test(
    'fresh install offline uses the verified bundled bootstrap policy',
    () async {
      final bundled = await signed(manifest(mandatory: true));
      final offline = service(
        api: apiNetworkError(),
        bootstrap: () async => bundled,
      );
      final status = await offline.check();
      expect(status.fromBootstrap, isTrue);
      expect(status.forced, isTrue);
      expect(status.hasUpdate, isTrue);
    },
  );

  test(
    'invalid bundled bootstrap policy is rejected and network error surfaces',
    () async {
      final bundled = await signed(manifest(mandatory: true));
      bundled['signed_payload'] = (bundled['signed_payload'] as String)
          .replaceFirst('"mandatory":true', '"mandatory":false');
      final offline = service(
        api: apiNetworkError(),
        bootstrap: () async => bundled,
      );
      await expectLater(offline.check(), throwsA(isA<ApiException>()));
    },
  );
}
