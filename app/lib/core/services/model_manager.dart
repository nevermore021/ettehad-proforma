import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:crypto/crypto.dart';
import 'package:flutter/services.dart' show rootBundle;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:http/http.dart' as http;
import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../models/models.dart';

class ModelEntry {
  const ModelEntry({
    required this.id,
    required this.label,
    required this.kind,
    required this.url,
    required this.file,
    required this.path,
    required this.size,
    required this.sha256,
    required this.required,
    this.note = '',
    this.license = '',
    this.installed = false,
    this.downloading = false,
    this.verifying = false,
    this.received = 0,
    this.error,
    this.verifiedAt,
  });

  final String id;
  final String label;
  final String kind; // 'ocr' | 'ai'
  final String url;
  final String file;
  final String path;
  final int size;
  final String sha256;
  final bool required;
  final String note;
  final String license;
  final bool installed;
  final bool downloading;
  final bool verifying;
  final int received;
  final String? error;
  final DateTime? verifiedAt;

  bool get isLocalAi => kind == 'ai';
  double? get progress {
    if (!downloading || size <= 0) return null;
    return (received / size).clamp(0, 1).toDouble();
  }

  ModelEntry copyWith({
    String? label,
    String? kind,
    String? url,
    String? file,
    String? path,
    int? size,
    String? sha256,
    bool? required,
    String? note,
    String? license,
    bool? installed,
    bool? downloading,
    bool? verifying,
    int? received,
    String? error,
    bool clearError = false,
    DateTime? verifiedAt,
    bool clearVerifiedAt = false,
  }) => ModelEntry(
    id: id,
    label: label ?? this.label,
    kind: kind ?? this.kind,
    url: url ?? this.url,
    file: file ?? this.file,
    path: path ?? this.path,
    size: size ?? this.size,
    sha256: sha256 ?? this.sha256,
    required: required ?? this.required,
    note: note ?? this.note,
    license: license ?? this.license,
    installed: installed ?? this.installed,
    downloading: downloading ?? this.downloading,
    verifying: verifying ?? this.verifying,
    received: received ?? this.received,
    error: clearError ? null : (error ?? this.error),
    verifiedAt: clearVerifiedAt ? null : (verifiedAt ?? this.verifiedAt),
  );
}

class ModelManagerState {
  const ModelManagerState({this.entries = const {}, this.loading = true});
  final Map<String, ModelEntry> entries;
  final bool loading;

  List<ModelEntry> get ocrEntries => entries.values
      .where((entry) => entry.kind == 'ocr')
      .toList(growable: false);
  List<ModelEntry> get aiEntries => entries.values
      .where((entry) => entry.kind == 'ai')
      .toList(growable: false);

  ModelEntry? entry(String id) => entries[id];

  bool get ocrReady {
    final requiredOcr = ocrEntries
        .where((entry) => entry.required)
        .toList(growable: false);
    if (requiredOcr.isEmpty) return ocrEntries.any((entry) => entry.installed);
    return requiredOcr.every((entry) => entry.installed);
  }

  List<String> get ocrLanguages => ocrEntries
      .where((entry) => entry.installed)
      .map((entry) => entry.id)
      .toList();

  bool get localAiReady => aiEntries.any((entry) => entry.installed);

  ModelManagerState copyWith({
    Map<String, ModelEntry>? entries,
    bool? loading,
  }) => ModelManagerState(
    entries: entries ?? this.entries,
    loading: loading ?? this.loading,
  );
}

/// Downloads and verifies large on-device models separately from the APK.
///
/// - OCR `.traineddata` files land in `<app documents>/tessdata/` where the
///   Tesseract plugin expects them.
/// - The optional local VLM lands in `<app support>/models/`.
/// - Interrupted downloads resume with HTTP Range and keep their `.part` file.
/// - Every completed file is size-checked and SHA-256 verified before use.
class ModelManager extends StateNotifier<ModelManagerState> {
  ModelManager({
    http.Client? client,
    Future<Directory> Function()? documentsDirProvider,
    Future<Directory> Function()? supportDirProvider,
    SharedPreferences? prefs,
  }) : _client = client ?? http.Client(),
       _documentsDirProvider =
           documentsDirProvider ??
           (() async => getApplicationDocumentsDirectory()),
       _supportDirProvider =
           supportDirProvider ?? (() async => getApplicationSupportDirectory()),
       _prefs = prefs,
       super(const ModelManagerState());

  final http.Client _client;
  final Future<Directory> Function() _documentsDirProvider;
  final Future<Directory> Function() _supportDirProvider;
  final SharedPreferences? _prefs;

  Directory? _ocrDir;
  Directory? _aiDir;
  final Set<String> _cancelled = <String>{};
  bool _defaultsLoaded = false;
  bool _disposed = false;
  final Map<String, ModelsConfig> _pendingConfigs = <String, ModelsConfig>{};

  static const _kAiMirror = 'azin.model.ai_custom_url.v1';
  static const _kAiAutoFallback = 'azin.ai.auto_fallback.v1';

  bool get autoFallbackEnabled => _prefs?.getBool(_kAiAutoFallback) ?? true;

  Future<void> setAutoFallbackEnabled(bool enabled) async {
    await _prefs?.setBool(_kAiAutoFallback, enabled);
    _notify();
  }

  Future<void> loadDefaults() async {
    if (_defaultsLoaded) return;
    _defaultsLoaded = true;
    try {
      final raw = await rootBundle.loadString(
        'assets/data/models_default.json',
      );
      final map = jsonDecode(raw) as Map<String, dynamic>;
      await syncModels(ModelsConfig.fromJson(map));
    } catch (_) {
      if (!_disposed) state = state.copyWith(loading: false);
    }
  }

  Future<void> syncModels(ModelsConfig config) async {
    final models = config;
    if (models.ocr.isEmpty && models.localAi.isEmpty) return;
    final ocrDir = _ocrDir ??= await _ensureDir(
      p.join((await _documentsDirProvider()).path, 'tessdata'),
    );
    final aiDir = _aiDir ??= await _ensureDir(
      p.join((await _supportDirProvider()).path, 'models'),
    );
    if (_disposed) return;
    final next = <String, ModelEntry>{...state.entries};
    for (final model in models.ocr) {
      final path = p.join(ocrDir.path, model.file);
      final existing = next[model.id];
      final entry = await _buildEntry(
        id: model.id,
        label: model.label,
        kind: 'ocr',
        url: model.url,
        file: model.file,
        path: path,
        size: model.size,
        sha256: model.sha256,
        required: model.required,
        note: model.note,
        license: 'Apache-2.0',
        existing: existing,
      );
      next[model.id] = entry;
    }
    for (final model in models.localAi) {
      final customUrl = _prefs?.getString(_kAiMirror);
      final url = (customUrl != null && customUrl.trim().isNotEmpty)
          ? customUrl.trim()
          : model.url;
      final path = p.join(aiDir.path, model.file);
      final existing = next[model.id];
      final entry = await _buildEntry(
        id: model.id,
        label: model.label,
        kind: 'ai',
        url: url,
        file: model.file,
        path: path,
        size: model.size,
        sha256: model.sha256,
        required: false,
        note: model.note,
        license: model.license,
        existing: existing,
      );
      next[model.id] = entry;
    }
    if (_disposed) return;
    state = ModelManagerState(entries: next, loading: false);
    // Apply any sync request that arrived while directories were resolving.
    if (_pendingConfigs.isNotEmpty) {
      final queued = _pendingConfigs.remove(_pendingConfigs.keys.last);
      if (queued != null) await syncModels(queued);
    }
  }

  Future<ModelEntry> _buildEntry({
    required String id,
    required String label,
    required String kind,
    required String url,
    required String file,
    required String path,
    required int size,
    required String sha256,
    required bool required,
    required String note,
    required String license,
    ModelEntry? existing,
  }) async {
    // Preserve an in-flight download if the metadata did not change.
    if (existing != null && existing.downloading && existing.url == url) {
      return existing;
    }
    final installed = await _isInstalled(path, size, sha256, kind: kind);
    final part = File('$path.part');
    var received = 0;
    if (!installed && await part.exists()) {
      received = await part.length();
      if (size > 0 && received > size) {
        await part.delete();
        received = 0;
      }
    }
    return ModelEntry(
      id: id,
      label: label,
      kind: kind,
      url: url,
      file: file,
      path: path,
      size: size,
      sha256: sha256,
      required: required,
      note: note,
      license: license,
      installed: installed,
      received: installed ? size : received,
      verifiedAt: installed ? existing?.verifiedAt : null,
    );
  }

  Future<bool> _isInstalled(
    String path,
    int size,
    String sha256, {
    required String kind,
  }) async {
    final file = File(path);
    if (!await file.exists()) return false;
    final length = await file.length();
    if (size > 0 && length != size) return false;
    if (kind == 'ai') {
      // Hashing 2.5 GB at every launch is wasteful; a successful download
      // writes a marker only after full SHA-256 verification.
      final marker = await _readMarker(path);
      return marker != null &&
          marker['sha256'] == sha256 &&
          marker['size'] == length;
    }
    return true;
  }

  Future<Map<String, dynamic>?> _readMarker(String path) async {
    try {
      final file = File('$path.meta.json');
      if (!await file.exists()) return null;
      final raw = await file.readAsString();
      final decoded = jsonDecode(raw);
      return decoded is Map ? Map<String, dynamic>.from(decoded) : null;
    } catch (_) {
      return null;
    }
  }

  Future<Directory> _ensureDir(String path) async {
    final dir = Directory(path);
    if (!await dir.exists()) await dir.create(recursive: true);
    return dir;
  }

  Future<void> setLocalAiMirror(String? url) async {
    if (url == null || url.trim().isEmpty) {
      await _prefs?.remove(_kAiMirror);
    } else {
      await _prefs?.setString(_kAiMirror, url.trim());
    }
    final entry = state.aiEntries.firstOrNull;
    if (entry != null) {
      _notifyEntry(
        entry.copyWith(
          url: (url == null || url.trim().isEmpty) ? '' : url.trim(),
        ),
      );
    }
  }

  String? get localAiMirror => _prefs?.getString(_kAiMirror);

  Future<void> download(String id) async {
    final entry = state.entries[id];
    if (entry == null || entry.downloading) return;
    if (entry.installed) return;
    _cancelled.remove(id);
    _notifyEntry(
      entry.copyWith(
        downloading: true,
        verifying: false,
        clearError: true,
        received: await _partLength(entry) ?? entry.received,
      ),
    );
    final part = File('${entry.path}.part');
    try {
      final current = state.entries[id]!;
      var existing = await _partLength(current) ?? 0;
      if (current.size > 0 && existing > current.size) {
        await part.writeAsBytes(const []);
        existing = 0;
      }
      final request = http.Request('GET', Uri.parse(current.url))
        ..headers['User-Agent'] = 'AzinProformaModelManager/1.0'
        ..headers['Accept-Encoding'] = 'identity';
      if (existing > 0) request.headers['Range'] = 'bytes=$existing-';
      final response = await _client
          .send(request)
          .timeout(const Duration(seconds: 40));
      if (response.statusCode != 200 && response.statusCode != 206) {
        throw ModelDownloadException(
          'دانلود مدل با خطای ${response.statusCode} متوقف شد. لطفاً نشانی را بررسی کنید.',
        );
      }
      final append = response.statusCode == 206 && existing > 0;
      final sink = part.openWrite(
        mode: append ? FileMode.append : FileMode.write,
      );
      var received = append ? existing : 0;
      final total = current.size > 0
          ? current.size
          : (append ? existing : 0) +
                (int.tryParse(response.headers['content-length'] ?? '') ?? 0);
      var lastNotified = 0;
      try {
        await for (final chunk in response.stream) {
          if (_cancelled.contains(id)) break;
          sink.add(chunk);
          received += chunk.length;
          final now = DateTime.now().millisecondsSinceEpoch;
          if (now - lastNotified > 250 || received >= total) {
            lastNotified = now;
            _notifyEntry(state.entries[id]!.copyWith(received: received));
          }
        }
        await sink.flush();
        await sink.close();
      } catch (error) {
        try {
          await sink.close();
        } catch (_) {}
        rethrow;
      }
      if (_cancelled.contains(id)) {
        _notifyEntry(
          state.entries[id]!.copyWith(downloading: false, received: received),
        );
        return;
      }
      if (total > 0 && received != total) {
        throw ModelDownloadException(
          'دانلود کامل نشد. بخش دانلودشده حفظ شد؛ دوباره تلاش کنید تا ادامه یابد.',
        );
      }
      _notifyEntry(
        state.entries[id]!.copyWith(
          downloading: false,
          verifying: true,
          received: received,
        ),
      );
      final digest = await _sha256File(part);
      if (digest.toLowerCase() != current.sha256.toLowerCase()) {
        await part.delete();
        throw ModelDownloadException(
          'فایل مدل با چکسام معتبر مطابقت ندارد؛ برای امنیت حذف شد. لطفاً دوباره دریافت کنید.',
        );
      }
      if (await File(current.path).exists()) await File(current.path).delete();
      await part.rename(current.path);
      await File('${current.path}.meta.json').writeAsString(
        jsonEncode({
          'id': current.id,
          'sha256': digest,
          'size': received,
          'verified_at': DateTime.now().toUtc().toIso8601String(),
          'source': current.url,
        }),
      );
      _notifyEntry(
        state.entries[id]!.copyWith(
          installed: true,
          downloading: false,
          verifying: false,
          received: received,
          verifiedAt: DateTime.now(),
          clearError: true,
        ),
      );
    } on ModelDownloadException catch (error) {
      _notifyEntry(
        state.entries[id]!.copyWith(
          downloading: false,
          verifying: false,
          error: error.message,
        ),
      );
    } on TimeoutException {
      _notifyEntry(
        state.entries[id]!.copyWith(
          downloading: false,
          verifying: false,
          error: 'ارتباط با سرور مدل طول کشید؛ بخش دانلودشده حفظ شد. دوباره تلاش کنید.',
        ),
      );
    } catch (_) {
      _notifyEntry(
        state.entries[id]!.copyWith(
          downloading: false,
          verifying: false,
          error: 'دانلود مدل قطع شد؛ بخش دانلودشده حفظ شد. با اتصال پایدار دوباره تلاش کنید.',
        ),
      );
    }
  }

  void cancel(String id) {
    _cancelled.add(id);
  }

  Future<void> delete(String id) async {
    final entry = state.entries[id];
    if (entry == null || entry.downloading) return;
    _cancelled.add(id);
    for (final path in [
      entry.path,
      '${entry.path}.part',
      '${entry.path}.meta.json',
    ]) {
      final file = File(path);
      try {
        if (await file.exists()) await file.delete();
      } catch (_) {}
    }
    _notifyEntry(
      entry.copyWith(
        installed: false,
        downloading: false,
        verifying: false,
        received: 0,
        clearError: true,
        clearVerifiedAt: true,
      ),
    );
  }

  Future<int?> _partLength(ModelEntry entry) async {
    final part = File('${entry.path}.part');
    try {
      return await part.exists() ? await part.length() : 0;
    } catch (_) {
      return 0;
    }
  }

  void _notifyEntry(ModelEntry updated) {
    if (_disposed) return;
    state = state.copyWith(entries: {...state.entries, updated.id: updated});
  }

  void _notify() {
    if (!_disposed) state = state.copyWith();
  }

  static Future<String> _sha256File(File file) async {
    final output = _DigestSink();
    final input = sha256.startChunkedConversion(output);
    await for (final chunk in file.openRead()) {
      input.add(chunk);
    }
    input.close();
    return output.value.toString();
  }

  @override
  void dispose() {
    _disposed = true;
    for (final entry in state.entries.values) {
      if (entry.downloading) _cancelled.add(entry.id);
    }
    super.dispose();
  }
}

class ModelDownloadException implements Exception {
  ModelDownloadException(this.message);
  final String message;
  @override
  String toString() => message;
}

class _DigestSink implements Sink<Digest> {
  Digest? value;
  @override
  void add(Digest data) => value = data;
  @override
  void close() {}
}
