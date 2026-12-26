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

  /// Only a strictly higher versionCode is a new version. Equal or lower
  /// builds are never offered.
  static bool isNewer(int remote, int local) => remote > local;

  static bool isForced(UpdateInfo info, int localBuild) =>
      info.mandatory ||
      (info.minSupportedBuild > 0 && localBuild < info.minSupportedBuild);

  /// An update can be offered only when the platform is supported, downloads
  /// are enabled and every artifact safety precondition is present.
  static bool canOffer(UpdateInfo info, int localBuild, String platform) =>
      isNewer(info.effectiveVersionCode, localBuild) &&
      info.supportsPlatform(platform) &&
      info.isInstallable;
}

/// Checks the versioned manifest on the WordPress site, downloads the APK
/// (direct file or ordered parts for shared-host upload limits) with HTTP
/// Range resume, verifies size + SHA-256 and hands the artifact to Android's
/// package installer. The installer enforces signature compatibility with the
/// installed app; a mismatching signature is rejected by Android itself.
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
    final offer =
        latest != null &&
        UpdateLogic.canOffer(latest, current.buildNumber, 'android');
    final available =
        offer &&
        (json['update_available'] == true ||
            UpdateLogic.isNewer(
              latest.effectiveVersionCode,
              current.buildNumber,
            ));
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
  ///
  /// A partial `.part` file is kept when the connection drops or the user
  /// cancels; the next call resumes from the current offset with an HTTP
  /// `Range` request. A response that ignores the range (HTTP 200) restarts
  /// the affected part cleanly. A file with a wrong size or SHA-256 is deleted
  /// and never offered for installation.
  Future<File> downloadUpdate(
    UpdateInfo info, {
    required void Function(int received, int total) onProgress,
    void Function()? onVerifying,
  }) async {
    _cancelled = false;
    if (!info.downloadEnabled) {
      throw UpdateException('دانلود به‌روزرسانی از سوی سرور غیرفعال است.');
    }
    if (!info.supportsPlatform('android')) {
      throw UpdateException('این نسخه برای دستگاه‌های اندروید منتشر نشده است.');
    }
    if (info.sha256.trim().isEmpty) {
      throw UpdateException(
        'فایل به‌روزرسانی چکسام معتبر ندارد؛ برای امنیت نصب متوقف شد.',
      );
    }
    if (!info.hasValidSha256) {
      throw UpdateException(
        'چکسام فایل به‌روزرسانی معتبر نیست؛ برای امنیت نصب متوقف شد.',
      );
    }
    final sources = info.downloadSources;
    if (sources.isEmpty) {
      throw UpdateException('نشانی دانلود فایل به‌روزرسانی در دسترس نیست.');
    }
    if (sources.any((url) => !UpdateInfo.isHttpsUrl(url))) {
      throw UpdateException(
        'نشانی دانلود فایل به‌روزرسانی معتبر و امن (HTTPS) نیست؛ دانلود متوقف شد.',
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
        'azin-proforma-$safeVersion+${info.effectiveVersionCode}.apk',
      ),
    );
    final temp = File('${target.path}.part');

    final partSizes = info.apkUrl.trim().isNotEmpty
        ? <int>[info.size]
        : info.apkParts.map((part) => part.size).toList(growable: false);
    final partsTotal = partSizes.fold<int>(0, (sum, size) => sum + size);
    final declaredTotal = info.size > 0
        ? info.size
        : (partSizes.every((size) => size > 0) ? partsTotal : 0);

    var existing = await temp.exists() ? await temp.length() : 0;
    if (declaredTotal > 0 && existing > declaredTotal) {
      await temp.delete();
      existing = 0;
    }
    if (declaredTotal > 0 && existing == declaredTotal) {
      onProgress(existing, declaredTotal);
      return _verifyAndFinalize(temp, target, info, onVerifying);
    }

    var startPart = 0;
    var startOffset = existing;
    if (existing > 0 && sources.length > 1) {
      startOffset = 0;
      var cumulative = 0;
      var located = false;
      for (var i = 0; i < sources.length; i++) {
        final size = partSizes[i];
        if (size <= 0) break;
        if (existing < cumulative + size) {
          startPart = i;
          startOffset = existing - cumulative;
          located = true;
          break;
        }
        cumulative += size;
      }
      if (!located) {
        await temp.delete();
        existing = 0;
        startPart = 0;
      }
    }

    var received = existing > 0 ? existing : 0;
    IOSink? sink;
    try {
      for (var i = startPart; i < sources.length; i++) {
        if (_cancelled) throw UpdateException('دانلود به‌روزرسانی لغو شد.');
        var partStart = 0;
        if (sources.length > 1) {
          for (var j = 0; j < i; j++) {
            partStart += partSizes[j];
          }
        }
        final offset = i == startPart ? startOffset : 0;
        final request = http.Request('GET', Uri.parse(sources[i]))
          ..headers['User-Agent'] = 'AzinProformaUpdater/3.0';
        if (offset > 0) {
          request.headers['Range'] = 'bytes=$offset-';
        }
        final response = await _http.send(request);
        final status = response.statusCode;

        if (offset > 0 && status == 200) {
          // Server ignored the Range header: restart this part from its start.
          await sink?.close();
          sink = null;
          final raf = await temp.open(mode: FileMode.append);
          await raf.truncate(partStart);
          await raf.close();
          received = partStart;
        } else if (status == 206 && offset > 0) {
          final contentRange = response.headers['content-range'] ?? '';
          if (contentRange.isNotEmpty &&
              !contentRange.startsWith('bytes $offset-')) {
            await response.stream.drain<void>();
            throw UpdateException(
              'پاسخ ادامهٔ دانلود با موقعیت فایل هم‌خوان نیست؛ دوباره تلاش کنید.',
            );
          }
        } else if (status != 200 && status != 206) {
          await response.stream.drain<void>();
          throw UpdateException('دانلود فایل با خطای $status متوقف شد.');
        }

        final append = received > 0;
        sink = temp.openWrite(mode: append ? FileMode.append : FileMode.write);
        await for (final chunk in response.stream) {
          if (_cancelled) throw UpdateException('دانلود به‌روزرسانی لغو شد.');
          sink.add(chunk);
          received += chunk.length;
          onProgress(received, declaredTotal > 0 ? declaredTotal : received);
        }
        await sink.flush();
        await sink.close();
        sink = null;
      }
    } catch (error) {
      try {
        await sink?.close();
      } catch (_) {}
      if (error is UpdateException) rethrow;
      throw UpdateException(
        'دانلود به‌روزرسانی قطع شد؛ اتصال را بررسی و دوباره تلاش کنید. بخش دانلودشده حفظ می‌شود و از همان‌جا ادامه می‌یابد.',
      );
    }

    if (declaredTotal > 0 && received != declaredTotal) {
      if (received > declaredTotal) {
        if (await temp.exists()) await temp.delete();
        throw UpdateException(
          'حجم فایل دانلودشده با نسخه منتشرشده مطابقت ندارد؛ فایل نامعتبر حذف شد.',
        );
      }
      throw UpdateException(
        'حجم فایل دانلودشده کامل نیست؛ اتصال را بررسی و دوباره تلاش کنید (دانلود از همان‌جا ادامه می‌یابد).',
      );
    }

    return _verifyAndFinalize(temp, target, info, onVerifying);
  }

  Future<File> _verifyAndFinalize(
    File temp,
    File target,
    UpdateInfo info,
    void Function()? onVerifying,
  ) async {
    onVerifying?.call();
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
    if (!await _looksLikeApk(file)) {
      throw UpdateException(
        'فایل به‌روزرسانی معتبر نیست؛ نصب متوقف شد. لطفاً دوباره دانلود کنید.',
      );
    }
    final result = await _opener(file.path);
    if (result.type != ResultType.done) {
      throw UpdateException(
        'نصب‌کننده اندروید باز نشد. اجازه «نصب برنامه‌های ناشناس» را برای پیش‌فاکتور فعال کنید و دوباره تلاش کنید.',
      );
    }
  }

  /// A real APK is a ZIP archive (`PK\x03\x04`) with an AndroidManifest.xml.
  static Future<bool> _looksLikeApk(File file) async {
    final length = await file.length();
    if (length < 4) return false;
    final raf = await file.open();
    try {
      final head = await raf.read(4);
      return head.length == 4 &&
          head[0] == 0x50 &&
          head[1] == 0x4B &&
          head[2] == 0x03 &&
          head[3] == 0x04;
    } finally {
      await raf.close();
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
        state.verifying ||
        state.installing)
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
          state = state.copyWith(
            downloading: true,
            verifying: false,
            received: received,
            total: total,
          );
        },
        onVerifying: () {
          if (!mounted) return;
          state = state.copyWith(downloading: false, verifying: true);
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
      verifying: false,
      error:
          'دانلود به‌روزرسانی لغو شد؛ بخش دانلودشده برای ادامه نگه داشته شد.',
    );
  }

  void dismiss() => state = state.copyWith(dismissed: true);
  void clearError() => state = state.copyWith(clearError: true);
}
