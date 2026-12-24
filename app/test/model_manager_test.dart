import 'dart:convert';
import 'dart:io';

import 'package:azin_proforma/core/models/models.dart';
import 'package:azin_proforma/core/services/model_manager.dart';
import 'package:crypto/crypto.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:path/path.dart' as p;
import 'package:shared_preferences/shared_preferences.dart';

String sha(List<int> bytes) => sha256.convert(bytes).toString();

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  late Directory tmp;
  late Directory docs;
  late Directory support;
  late List<int> content;
  late List<int> aiContent;
  late SharedPreferences prefs;

  setUp(() async {
    SharedPreferences.setMockInitialValues({});
    prefs = await SharedPreferences.getInstance();
    tmp = Directory.systemTemp.createTempSync('azin_model_test_');
    docs = Directory(p.join(tmp.path, 'documents'))
      ..createSync(recursive: true);
    support = Directory(p.join(tmp.path, 'support'))
      ..createSync(recursive: true);
    content = List<int>.generate(24000, (i) => (i * 7 + 3) % 256);
    aiContent = List<int>.generate(1200, (i) => (i * 11) % 256);
  });

  tearDown(() {
    try {
      tmp.deleteSync(recursive: true);
    } catch (_) {}
  });

  ModelsConfig config({
    String? ocrSha,
    int? ocrSize,
    String? aiSha,
    String? aiUrl,
    bool required = true,
  }) => ModelsConfig(
    ocr: [
      OcrModelInfo(
        id: 'fas',
        label: 'فارسی',
        file: 'fas.traineddata',
        url: 'https://example.test/models/fas.traineddata',
        size: ocrSize ?? content.length,
        sha256: ocrSha ?? sha(content),
        required: required,
        language: 'fas',
        note: 'OCR فارسی',
      ),
    ],
    localAi: [
      LocalAiModelInfo(
        id: 'gemma-test',
        label: 'Gemma test',
        url: aiUrl ?? 'https://example.test/models/gemma.litertlm',
        size: aiContent.length,
        sha256: aiSha ?? sha(aiContent),
        file: 'gemma.litertlm',
        license: 'Apache-2.0',
        note: 'مدل تست',
      ),
    ],
  );

  ModelManager makeManager(http.Client client) => ModelManager(
    client: client,
    documentsDirProvider: () async => docs,
    supportDirProvider: () async => support,
    prefs: prefs,
  );

  MockClient binaryClient(
    List<int> body, {
    int status = 200,
    void Function(http.Request request)? onRequest,
    List<int>? rangeBody,
    int? rangeStart,
  }) {
    return MockClient((request) async {
      onRequest?.call(request);
      final range = request.headers['Range'] ?? request.headers['range'];
      if (range != null && range.startsWith('bytes=') && rangeBody != null) {
        return http.Response.bytes(
          rangeBody,
          206,
          headers: {
            'content-length': '${rangeBody.length}',
            'content-range':
                'bytes ${rangeStart ?? 0}-/${(rangeStart ?? 0) + rangeBody.length}',
          },
        );
      }
      return http.Response.bytes(
        body,
        status,
        headers: {'content-length': '${body.length}'},
      );
    });
  }

  test(
    'metadata sync resolves optional AI + required OCR and exposes readiness',
    () async {
      final manager = makeManager(binaryClient(content));
      await manager.syncModels(config());
      expect(manager.state.loading, isFalse);
      expect(manager.state.entries.length, 2);
      expect(manager.state.ocrReady, isFalse);
      expect(manager.state.localAiReady, isFalse);
      expect(
        manager.state.entry('fas')!.path,
        endsWith(p.join('tessdata', 'fas.traineddata')),
      );
      expect(
        manager.state.entry('gemma-test')!.path,
        endsWith(p.join('models', 'gemma.litertlm')),
      );
    },
  );

  test('optional OCR model alone still counts as ready when no required model exists', () async {
    final manager = makeManager(binaryClient(content));
    await manager.syncModels(config(required: false));
    expect(manager.state.ocrReady, isFalse);
    await manager.download('fas');
    expect(manager.state.entry('fas')!.installed, isTrue);
    expect(manager.state.ocrReady, isTrue);
  });

  test(
    'downloads OCR model, verifies SHA-256 and marks it installed',
    () async {
      var requests = 0;
      final manager = makeManager(
        binaryClient(content, onRequest: (_) => requests++),
      );
      await manager.syncModels(config());
      await manager.download('fas');
      final entry = manager.state.entry('fas')!;
      expect(entry.installed, isTrue);
      expect(entry.error, isNull);
      expect(entry.downloading, isFalse);
      expect(entry.verifying, isFalse);
      expect(entry.received, content.length);
      expect(entry.verifiedAt, isNotNull);
      final file = File(entry.path);
      expect(file.existsSync(), isTrue);
      expect(file.readAsBytesSync(), content);
      expect(manager.state.ocrReady, isTrue);
      expect(requests, 1);
      // Re-download of an installed model is a no-op.
      await manager.download('fas');
      expect(requests, 1);
    },
  );

  test(
    'download resumes from .part with HTTP Range and completes verification',
    () async {
      final manager = makeManager(
        MockClient((request) async => http.Response('', 500)),
      );
      await manager.syncModels(config());
      final entry = manager.state.entry('fas')!;
      final part = File('${entry.path}.part');
      part.parent.createSync(recursive: true);
      final partial = content.sublist(0, 9000);
      part.writeAsBytesSync(partial);

      await manager.syncModels(config());
      expect(manager.state.entry('fas')!.received, 9000);

      String? seenRange;
      final resumed = makeManager(
        binaryClient(
          content,
          rangeBody: content.sublist(9000),
          rangeStart: 9000,
          onRequest: (request) =>
              seenRange = request.headers['Range'] ?? request.headers['range'],
        ),
      );
      await resumed.syncModels(config());
      await resumed.download('fas');
      expect(seenRange, 'bytes=9000-');
      final after = resumed.state.entry('fas')!;
      expect(after.installed, isTrue);
      expect(after.error, isNull);
      expect(File(after.path).readAsBytesSync(), content);
      expect(File('${after.path}.part').existsSync(), isFalse);
    },
  );

  test(
    'oversized partial beyond declared size is discarded and restarted',
    () async {
      final manager = makeManager(binaryClient(content));
      await manager.syncModels(config());
      final entry = manager.state.entry('fas')!;
      final part = File('${entry.path}.part');
      part.parent.createSync(recursive: true);
      part.writeAsBytesSync(List<int>.filled(content.length + 500, 1));
      await manager.syncModels(config());
      expect(manager.state.entry('fas')!.received, 0);
      await manager.download('fas');
      expect(manager.state.entry('fas')!.installed, isTrue);
      expect(File(manager.state.entry('fas')!.path).readAsBytesSync(), content);
    },
  );

  test(
    'SHA-256 mismatch rejects file, removes it and records Persian error',
    () async {
      final manager = makeManager(binaryClient(content));
      await manager.syncModels(config(ocrSha: sha(List<int>.filled(5, 9))));
      await manager.download('fas');
      final entry = manager.state.entry('fas')!;
      expect(entry.installed, isFalse);
      expect(entry.error, contains('چکسام'));
      expect(File(entry.path).existsSync(), isFalse);
      expect(File('${entry.path}.part').existsSync(), isFalse);
      expect(manager.state.ocrReady, isFalse);
    },
  );

  test(
    'declared size mismatch keeps partial and reports incomplete download',
    () async {
      final manager = makeManager(binaryClient(content));
      await manager.syncModels(config(ocrSize: content.length + 77));
      await manager.download('fas');
      final entry = manager.state.entry('fas')!;
      expect(entry.installed, isFalse);
      expect(entry.error, contains('کامل نشد'));
      expect(File('${entry.path}.part').existsSync(), isTrue);
      expect(File(entry.path).existsSync(), isFalse);
    },
  );

  test('HTTP 404 records an error without installing', () async {
    final manager = makeManager(binaryClient(const [], status: 404));
    await manager.syncModels(config());
    await manager.download('fas');
    final entry = manager.state.entry('fas')!;
    expect(entry.installed, isFalse);
    expect(entry.error, isNotNull);
    expect(entry.error, contains('404'));
  });

  test('local AI download writes verification marker and is detected by a new manager', () async {
    final manager = makeManager(binaryClient(aiContent));
    await manager.syncModels(config());
    await manager.download('gemma-test');
    final entry = manager.state.entry('gemma-test')!;
    expect(entry.installed, isTrue);
    expect(manager.state.localAiReady, isTrue);
    expect(File('${entry.path}.meta.json').existsSync(), isTrue);
    final marker =
        jsonDecode(File('${entry.path}.meta.json').readAsStringSync()) as Map;
    expect(marker['sha256'], sha(aiContent));
    expect(marker['size'], aiContent.length);

    final second = makeManager(binaryClient(aiContent));
    await second.syncModels(config());
    expect(second.state.entry('gemma-test')!.installed, isTrue);
    expect(second.state.localAiReady, isTrue);
  });

  test(
    'AI file present without verification marker is not treated as installed',
    () async {
      final manager = makeManager(binaryClient(aiContent));
      await manager.syncModels(config());
      final path = manager.state.entry('gemma-test')!.path;
      File(path).parent.createSync(recursive: true);
      File(path).writeAsBytesSync(aiContent);
      await manager.syncModels(config());
      expect(manager.state.entry('gemma-test')!.installed, isFalse);
      expect(manager.state.localAiReady, isFalse);
    },
  );

  test('delete removes model, marker and partial file', () async {
    final manager = makeManager(binaryClient(aiContent));
    await manager.syncModels(config());
    await manager.download('gemma-test');
    final entry = manager.state.entry('gemma-test')!;
    File('${entry.path}.part').writeAsBytesSync([1, 2, 3]);
    await manager.delete('gemma-test');
    final after = manager.state.entry('gemma-test')!;
    expect(after.installed, isFalse);
    expect(after.received, 0);
    expect(File(entry.path).existsSync(), isFalse);
    expect(File('${entry.path}.meta.json').existsSync(), isFalse);
    expect(File('${entry.path}.part').existsSync(), isFalse);
  });

  test(
    'changing the AI mirror URL is persisted and used by the next sync',
    () async {
      final manager = makeManager(binaryClient(aiContent));
      await manager.syncModels(config());
      expect(
        manager.state.entry('gemma-test')!.url,
        'https://example.test/models/gemma.litertlm',
      );
      await manager.setLocalAiMirror('https://mirror.example/gemma.litertlm');
      expect(manager.localAiMirror, 'https://mirror.example/gemma.litertlm');
      await manager.syncModels(config());
      expect(
        manager.state.entry('gemma-test')!.url,
        'https://mirror.example/gemma.litertlm',
      );
      await manager.setLocalAiMirror(null);
      expect(manager.localAiMirror, isNull);
      await manager.syncModels(config());
      expect(
        manager.state.entry('gemma-test')!.url,
        'https://example.test/models/gemma.litertlm',
      );
    },
  );

  test(
    'auto AI fallback setting defaults to true and can be toggled',
    () async {
      final manager = makeManager(binaryClient(content));
      expect(manager.autoFallbackEnabled, isTrue);
      await manager.setAutoFallbackEnabled(false);
      expect(manager.autoFallbackEnabled, isFalse);
      await manager.setAutoFallbackEnabled(true);
      expect(manager.autoFallbackEnabled, isTrue);
    },
  );

  test('empty models config does not overwrite existing entries', () async {
    final manager = makeManager(binaryClient(content));
    await manager.syncModels(config());
    final before = manager.state.entries.length;
    await manager.syncModels(const ModelsConfig());
    expect(manager.state.entries.length, before);
  });

  test('two OCR models install independently and both are listed', () async {
    final manager = makeManager(binaryClient(content));
    await manager.syncModels(
      ModelsConfig(
        ocr: [
          OcrModelInfo(
            id: 'fas',
            label: 'فارسی',
            file: 'fas.traineddata',
            url: 'https://example.test/fas',
            size: content.length,
            sha256: sha(content),
            required: true,
          ),
          OcrModelInfo(
            id: 'eng',
            label: 'English',
            file: 'eng.traineddata',
            url: 'https://example.test/eng',
            size: content.length,
            sha256: sha(content),
          ),
        ],
      ),
    );
    expect(manager.state.ocrEntries.length, 2);
    await manager.download('fas');
    expect(manager.state.ocrReady, isTrue);
    expect(manager.state.entry('eng')!.installed, isFalse);
    await manager.download('eng');
    expect(manager.state.entry('eng')!.installed, isTrue);
  });
}
