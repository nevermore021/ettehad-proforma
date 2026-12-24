import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:crypto/crypto.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:http/http.dart' as http;
import 'package:open_filex/open_filex.dart';
import 'package:package_info_plus/package_info_plus.dart';
import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';

import '../api/api_client.dart';
import '../models/models.dart';

class UpdateException implements Exception {
  UpdateException(this.message);
  final String message;
  @override
  String toString() => message;
}

class AppVersionInfo {
  const AppVersionInfo({required this.version, required this.buildNumber});
  final String version;
  final int buildNumber;
}

class UpdateLogic {
  const UpdateLogic._();

  static bool isNewer(int remote, int local) => remote > local;
  static bool isForced(UpdateInfo info, int localBuild) =>
      info.mandatory ||
      (info.minSupportedBuild > 0 && localBuild < info.minSupportedBuild);
}

/// Checks the manifest hosted on the WordPress site, downloads the APK (direct
/// file or ordered parts for shared-host upload limits), verifies SHA-256 and
/// hands the artifact to Android's package installer.
class UpdateService {
  UpdateService({
    required AzinApi api,
    http.Client? httpClient,
    Future<AppVersionInfo> Function()? versionProvider,
    Future<Directory> Function()? directoryProvider,
    Future<OpenResult> Function(String path)? opener,
  }) : _api = api,
       _http = httpClient ?? http.Client(),
       _versionProvider = versionProvider ?? _readPackageVersion,
       _directoryProvider = directoryProvider ?? _defaultDirectory,
       _opener = opener ?? ((path) => OpenFilex.open(path));

  final AzinApi _api;
  final http.Client _http;
  final Future<AppVersionInfo> Function() _versionProvider;
  final Future<Directory> Function() _directoryProvider;
  final Future<OpenResult> Function(String path) _opener;

  bool _cancelled = false;

  static Future<AppVersionInfo> _readPackageVersion() async {
    final info = await PackageInfo.fromPlatform();
    return AppVersionInfo(
      version: info.version,
      buildNumber: int.tryParse(info.buildNumber) ?? 0,
    );
  }

  static Future<Directory> _defaultDirectory() async {
    final support = await getApplicationSupportDirectory();
    final dir = Directory(p.join(support.path, 'updates'));
    if (!await dir.exists()) await dir.create(recursive: true);
    return dir;
  }

  Future<AppVersionInfo> currentVersion() => _versionProvider();

  Future<UpdateStatus> check() async {
    final current = await _versionProvider();
    final json = await _api.get(
      'app/update',
      query: {
        'platform': 'android',
        'version_code': '${current.buildNumber}',
        'abi': 'arm64-v8a',
      },
    );
    final latestRaw = json['latest'];
    final UpdateInfo? latest = latestRaw is Map
        ? UpdateInfo.fromJson(Map<String, dynamic>.from(latestRaw))
        : null;
    final serverAvailable = json['update_available'] == true;
    final available =
        latest != null &&
        (serverAvailable ||
            UpdateLogic.isNewer(latest.buildNumber, current.buildNumber)) &&
        UpdateLogic.isNewer(latest.buildNumber, current.buildNumber);
    final forced =
        available && UpdateLogic.isForced(latest, current.buildNumber);
    return UpdateStatus(
      currentVersion: current.version,
      currentBuild: current.buildNumber,
      latest: latest,
      available: available,
      forced: forced,
    );
  }

  void cancel() => _cancelled = true;

  /// Downloads and verifies the APK. Returns the verified local file.
  Future<File> downloadUpdate(
    UpdateInfo info, {
    required void Function(int received, int total) onProgress,
  }) async {
    _cancelled = false;
    if (info.sha256.trim().isEmpty) {
      throw UpdateException(
        'فایل به‌روزرسانی چکسام معتبر ندارد؛ برای امنیت نصب متوقف شد.',
      );
    }
    final directory = await _directoryProvider();
    if (!await directory.exists()) await directory.create(recursive: true);
    final safeVersion = info.version.replaceAll(
      RegExp(r'[^0-9A-Za-z._+-]'),
      '_',
    );
    final target = File(
      p.join(
        directory.path,
        'azin-proforma-$safeVersion+${info.buildNumber}.apk',
      ),
    );
    final temp = File('${target.path}.part');

    final sources = info.apkParts.isNotEmpty
        ? info.apkParts.map((part) => part.url).toList(growable: false)
        : [info.apkUrl];
    if (sources.isEmpty || sources.any((url) => url.trim().isEmpty)) {
      throw UpdateException('نشانی دانلود فایل به‌روزرسانی در دسترس نیست.');
    }
    final declaredTotal = info.size > 0
        ? info.size
        : info.apkParts.fold<int>(0, (sum, part) => sum + part.size);

    if (await temp.exists()) await temp.delete();
    final sink = temp.openWrite();
    var received = 0;
    try {
      for (final source in sources) {
        if (_cancelled) throw UpdateException('دانلود به‌روزرسانی لغو شد.');
        final request = http.Request('GET', Uri.parse(source))
          ..headers['User-Agent'] = 'AzinProformaUpdater/1.0';
        final response = await _http.send(request);
        if (response.statusCode != 200) {
          throw UpdateException(
            'دانلود فایل با خطای ${response.statusCode} متوقف شد.',
          );
        }
        await for (final chunk in response.stream) {
          if (_cancelled) throw UpdateException('دانلود به‌روزرسانی لغو شد.');
          sink.add(chunk);
          received += chunk.length;
          onProgress(received, declaredTotal > 0 ? declaredTotal : received);
        }
      }
      await sink.flush();
      await sink.close();
    } catch (error) {
      try {
        await sink.close();
      } catch (_) {}
      if (await temp.exists()) await temp.delete();
      if (error is UpdateException) rethrow;
      throw UpdateException(
        'دانلود به‌روزرسانی قطع شد؛ اتصال را بررسی و دوباره تلاش کنید.',
      );
    }

    if (declaredTotal > 0 && received != declaredTotal) {
      if (await temp.exists()) await temp.delete();
      throw UpdateException(
        'حجم فایل دانلودشده کامل نیست؛ لطفاً دوباره تلاش کنید.',
      );
    }

    final digest = await _sha256OfFile(temp);
    if (digest.toLowerCase() != info.sha256.trim().toLowerCase()) {
      if (await temp.exists()) await temp.delete();
      throw UpdateException(
        'چکسام فایل دانلودشده با نسخه منتشرشده مطابقت ندارد؛ نصب برای حفظ امنیت متوقف شد.',
      );
    }
    if (await target.exists()) await target.delete();
    await temp.rename(target.path);
    return target;
  }

  Future<void> installApk(File file) async {
    if (!await file.exists()) {
      throw UpdateException(
        'فایل به‌روزرسانی پیدا نشد؛ لطفاً دوباره دانلود کنید.',
      );
    }
    final result = await _opener(file.path);
    if (result.type != ResultType.done) {
      throw UpdateException(
        'نصب‌کننده اندروید باز نشد. اجازه «نصب برنامه‌های ناشناس» را برای پیش‌فاکتور فعال کنید و دوباره تلاش کنید.',
      );
    }
  }

  static Future<String> _sha256OfFile(File file) async {
    final output = _DigestSink();
    final input = sha256.startChunkedConversion(output);
    await for (final chunk in file.openRead()) {
      input.add(chunk);
    }
    input.close();
    return output.value.toString();
  }
}

class _DigestSink implements Sink<Digest> {
  Digest? value;
  @override
  void add(Digest data) => value = data;
  @override
  void close() {}
}

class UpdateUiState {
  const UpdateUiState({
    this.checking = false,
    this.status,
    this.downloading = false,
    this.verifying = false,
    this.installing = false,
    this.received = 0,
    this.total = 0,
    this.readyPath,
    this.error,
    this.dismissed = false,
  });

  final bool checking;
  final UpdateStatus? status;
  final bool downloading;
  final bool verifying;
  final bool installing;
  final int received;
  final int total;
  final String? readyPath;
  final String? error;
  final bool dismissed;

  bool get hasUpdate => status?.hasUpdate ?? false;
  bool get forced => status?.forced ?? false;
  double? get progress {
    if (!downloading || total <= 0) return null;
    return (received / total).clamp(0, 1).toDouble();
  }

  bool get busy => checking || downloading || verifying || installing;

  UpdateUiState copyWith({
    bool? checking,
    UpdateStatus? status,
    bool? downloading,
    bool? verifying,
    bool? installing,
    int? received,
    int? total,
    String? readyPath,
    bool clearReadyPath = false,
    String? error,
    bool clearError = false,
    bool? dismissed,
  }) => UpdateUiState(
    checking: checking ?? this.checking,
    status: status ?? this.status,
    downloading: downloading ?? this.downloading,
    verifying: verifying ?? this.verifying,
    installing: installing ?? this.installing,
    received: received ?? this.received,
    total: total ?? this.total,
    readyPath: clearReadyPath ? null : (readyPath ?? this.readyPath),
    error: clearError ? null : (error ?? this.error),
    dismissed: dismissed ?? this.dismissed,
  );
}

class UpdateController extends StateNotifier<UpdateUiState> {
  UpdateController(this.service) : super(const UpdateUiState());
  final UpdateService service;

  Future<void> check({bool silent = false}) async {
    if (state.busy) return;
    state = state.copyWith(checking: true, clearError: true);
    try {
      final status = await service.check();
      state = state.copyWith(
        checking: false,
        status: status,
        clearError: true,
        dismissed: status.hasUpdate ? false : state.dismissed,
      );
    } on ApiException catch (error) {
      state = state.copyWith(
        checking: false,
        error: silent ? null : error.message,
      );
    } on UpdateException catch (error) {
      state = state.copyWith(
        checking: false,
        error: silent ? null : error.message,
      );
    } catch (_) {
      state = state.copyWith(
        checking: false,
        error: silent
            ? null
            : 'بررسی به‌روزرسانی انجام نشد؛ اتصال اینترنت را بررسی کنید.',
      );
    }
  }

  Future<void> downloadAndInstall() async {
    final info = state.status?.latest;
    if (info == null ||
        !state.hasUpdate ||
        state.downloading ||
        state.verifying)
      return;
    if (state.readyPath != null) {
      await _install();
      return;
    }
    state = state.copyWith(
      downloading: true,
      verifying: false,
      received: 0,
      total: info.size,
      clearError: true,
      clearReadyPath: true,
    );
    try {
      final file = await service.downloadUpdate(
        info,
        onProgress: (received, total) {
          if (!mounted) return;
          state = state.copyWith(received: received, total: total);
        },
      );
      if (!mounted) return;
      state = state.copyWith(
        downloading: false,
        verifying: false,
        readyPath: file.path,
        received: file.lengthSync(),
        total: info.size > 0 ? info.size : file.lengthSync(),
      );
      await _install();
    } on UpdateException catch (error) {
      state = state.copyWith(
        downloading: false,
        verifying: false,
        error: error.message,
      );
    } on ApiException catch (error) {
      state = state.copyWith(
        downloading: false,
        verifying: false,
        error: error.message,
      );
    } catch (_) {
      state = state.copyWith(
        downloading: false,
        verifying: false,
        error: 'دانلود به‌روزرسانی انجام نشد؛ لطفاً دوباره تلاش کنید.',
      );
    }
  }

  Future<void> _install() async {
    final path = state.readyPath;
    if (path == null) return;
    state = state.copyWith(installing: true, clearError: true);
    try {
      await service.installApk(File(path));
      state = state.copyWith(installing: false);
    } on UpdateException catch (error) {
      state = state.copyWith(installing: false, error: error.message);
    } catch (_) {
      state = state.copyWith(
        installing: false,
        error: 'نصب‌کننده اندروید باز نشد؛ اجازه نصب از این منبع را فعال کنید.',
      );
    }
  }

  void cancelDownload() {
    service.cancel();
    state = state.copyWith(
      downloading: false,
      error: 'دانلود به‌روزرسانی لغو شد.',
    );
  }

  void dismiss() => state = state.copyWith(dismissed: true);
  void clearError() => state = state.copyWith(clearError: true);
}
