import 'dart:async';

import 'package:flutter/foundation.dart' show kReleaseMode;
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/providers.dart';
import '../../core/services/update_service.dart';
import '../../core/theme/app_colors.dart';
import '../../core/utils/app_version.dart';
import '../../core/utils/formatters.dart';

/// Runs the update check before the signed-in app shell is built.
///
/// A mandatory update (signed mandatory flag or installed build below the
/// manifest minimum) replaces the shell with a non-dismissible full-screen
/// gate. Optional updates leave the normal in-app sheet available. Checks also
/// run when the app returns to the foreground and periodically while running.
///
/// Signature policy is enforced by [UpdateService] (release builds require a
/// signed manifest). If the startup check fails and no update was previously
/// known, the gate shows the error with retry/continue; once a mandatory
/// update has been discovered, its state remains in the controller and the
/// gate stays locked even if later checks cannot reach the server.
class UpdateGate extends ConsumerStatefulWidget {
  const UpdateGate({
    super.key,
    required this.child,
    this.periodicCheckInterval = const Duration(minutes: 30),
    this.allowOfflineContinue = !kReleaseMode,
  });

  final Widget child;
  final Duration periodicCheckInterval;

  /// Release builds fail closed when no signed policy is available at all.
  /// Debug/test builds keep a "continue" escape hatch for development.
  final bool allowOfflineContinue;

  @override
  ConsumerState<UpdateGate> createState() => _UpdateGateState();
}

class _UpdateGateState extends ConsumerState<UpdateGate>
    with WidgetsBindingObserver {
  bool _startupCheckPending = true;
  bool _bypassStartupError = false;
  Timer? _periodicTimer;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    WidgetsBinding.instance.addPostFrameCallback((_) => _runCheck());
    if (widget.periodicCheckInterval > Duration.zero) {
      _periodicTimer = Timer.periodic(
        widget.periodicCheckInterval,
        (_) => _runCheck(silent: true),
      );
    }
  }

  @override
  void dispose() {
    _periodicTimer?.cancel();
    WidgetsBinding.instance.removeObserver(this);
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed) {
      _runCheck(silent: true);
    }
  }

  Future<void> _runCheck({bool silent = false}) async {
    if (!mounted) return;
    final controller = ref.read(updateControllerProvider.notifier);
    await controller.check(silent: silent);
    if (!mounted) return;
    if (_startupCheckPending) {
      setState(() => _startupCheckPending = false);
    } else {
      setState(() {});
    }
  }

  @override
  Widget build(BuildContext context) {
    final ui = ref.watch(updateControllerProvider);
    final latest = ui.status?.latest;
    final currentBuild = ui.status?.currentBuild ?? kAppBuild;
    final mandatory =
        latest != null && UpdateLogic.isForced(latest, currentBuild);
    if (mandatory) {
      return _MandatoryUpdateScreen(
        key: const Key('update-mandatory-gate'),
        ui: ui,
        onRetry: () => _runCheck(),
      );
    }
    if (_startupCheckPending && ui.status == null) {
      return const _StartupCheckScreen(key: Key('update-startup-check'));
    }
    if (!_bypassStartupError && ui.status == null && ui.error != null) {
      return _StartupCheckFailedScreen(
        key: const Key('update-startup-error'),
        message: ui.error!,
        onRetry: () => _runCheck(),
        allowContinue: widget.allowOfflineContinue,
        onContinue: () {
          setState(() {
            _bypassStartupError = true;
            _startupCheckPending = false;
          });
        },
      );
    }
    return widget.child;
  }
}

class _StartupCheckScreen extends StatelessWidget {
  const _StartupCheckScreen({super.key});

  @override
  Widget build(BuildContext context) {
    return const Scaffold(
      body: Center(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            CircularProgressIndicator(color: AppColors.blue300),
            SizedBox(height: 16),
            Text('بررسی به‌روزرسانی و امنیت نسخه…'),
          ],
        ),
      ),
    );
  }
}

class _StartupCheckFailedScreen extends StatelessWidget {
  const _StartupCheckFailedScreen({
    super.key,
    required this.message,
    required this.onRetry,
    required this.onContinue,
    required this.allowContinue,
  });

  final String message;
  final VoidCallback onRetry;
  final VoidCallback onContinue;
  final bool allowContinue;

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      key: const Key('update-startup-error-screen'),
      body: SafeArea(
        child: Center(
          child: Padding(
            padding: const EdgeInsets.all(24),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                const Icon(
                  Icons.wifi_off_rounded,
                  size: 48,
                  color: AppColors.warning,
                ),
                const SizedBox(height: 14),
                Text(
                  'بررسی به‌روزرسانی انجام نشد',
                  style: Theme.of(context).textTheme.titleMedium,
                  textAlign: TextAlign.center,
                ),
                const SizedBox(height: 8),
                Text(
                  message,
                  textAlign: TextAlign.center,
                  style: Theme.of(context).textTheme.bodySmall,
                ),
                const SizedBox(height: 18),
                Wrap(
                  spacing: 10,
                  runSpacing: 10,
                  alignment: WrapAlignment.center,
                  children: [
                    FilledButton(
                      key: const Key('update-gate-retry'),
                      onPressed: onRetry,
                      child: const Text('تلاش مجدد'),
                    ),
                    if (allowContinue)
                      TextButton(
                        key: const Key('update-gate-continue'),
                        onPressed: onContinue,
                        child: const Text('ادامه بدون بررسی به‌روزرسانی'),
                      ),
                  ],
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

class _MandatoryUpdateScreen extends ConsumerWidget {
  const _MandatoryUpdateScreen({
    super.key,
    required this.ui,
    required this.onRetry,
  });

  final UpdateUiState ui;
  final VoidCallback onRetry;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final latest = ui.status!.latest!;
    final controller = ref.read(updateControllerProvider.notifier);
    final canInstall = ui.status!.available && latest.isInstallable;
    final percent = ui.progress == null
        ? null
        : formatPercent(ui.progress! * 100);
    final busy = ui.busy;
    return PopScope(
      canPop: false,
      child: Scaffold(
        body: SafeArea(
          child: ListView(
            padding: const EdgeInsets.fromLTRB(20, 24, 20, 28),
            children: [
              const Icon(
                Icons.system_update_alt_rounded,
                size: 52,
                color: AppColors.gold,
              ),
              const SizedBox(height: 12),
              Text(
                'به‌روزرسانی اجباری',
                textAlign: TextAlign.center,
                style: Theme.of(context).textTheme.headlineSmall
                    ?.copyWith(fontWeight: FontWeight.w800),
              ),
              const SizedBox(height: 8),
              Text(
                'برای ادامهٔ استفاده از پیش‌فاکتور، ابتدا نسخهٔ '
                '${faDigits(latest.version)} (build ${faDigits(latest.effectiveVersionCode)}) '
                'را نصب کنید. نسخهٔ فعلی شما build ${faDigits(ui.status!.currentBuild)} است.',
                textAlign: TextAlign.center,
                style: Theme.of(context).textTheme.bodySmall,
              ),
              if (latest.minSupportedBuild > 0) ...[
                const SizedBox(height: 6),
                Text(
                  'حداقل نسخهٔ پشتیبانی‌شده: build ${faDigits(latest.minSupportedBuild)}',
                  textAlign: TextAlign.center,
                  style: Theme.of(context).textTheme.labelSmall
                      ?.copyWith(color: AppColors.warning),
                ),
              ],
              if (ui.status!.fromCache) ...[
                const SizedBox(height: 6),
                Text(
                  'سرور در دسترس نیست؛ آخرین مانیفست امضاشدهٔ ذخیره‌شده روی '
                  'دستگاه اعمال می‌شود.',
                  textAlign: TextAlign.center,
                  style: Theme.of(context).textTheme.labelSmall
                      ?.copyWith(color: AppColors.info),
                ),
              ],
              if (ui.status!.fromBootstrap) ...[
                const SizedBox(height: 6),
                Text(
                  'سرور در دسترس نیست؛ مانیفست امضاشدهٔ همراه برنامه اعمال '
                  'می‌شود.',
                  textAlign: TextAlign.center,
                  style: Theme.of(context).textTheme.labelSmall
                      ?.copyWith(color: AppColors.info),
                ),
              ],
              const SizedBox(height: 18),
              if (!canInstall)
                Container(
                  padding: const EdgeInsets.all(12),
                  decoration: BoxDecoration(
                    color: AppColors.danger.withValues(alpha: 0.12),
                    borderRadius: BorderRadius.circular(14),
                    border: Border.all(
                      color: AppColors.danger.withValues(alpha: 0.45),
                    ),
                  ),
                  child: const Text(
                    'فایل به‌روزرسانی اجباری در سرور کامل یا معتبر نیست '
                    '(لینک HTTPS، حجم یا SHA-256 نامعتبر). تا اصلاح سرور '
                    'امکان ورود به برنامه وجود ندارد؛ دوباره بررسی کنید.',
                    textAlign: TextAlign.center,
                  ),
                ),
              if (canInstall) ...[
                if (ui.downloading || ui.verifying) ...[
                  LinearProgressIndicator(
                    value: ui.progress,
                    minHeight: 7,
                    backgroundColor: AppColors.navy700,
                    color: AppColors.blue400,
                  ),
                  const SizedBox(height: 8),
                  Text(
                    ui.verifying
                        ? 'بررسی SHA-256 و صحت فایل…'
                        : '${formatBytes(ui.received)} از ${formatBytes(ui.total)}'
                              '${percent == null ? '' : ' • $percent'}'
                              '${ui.bytesPerSecond > 0 ? ' • ${formatSpeed(ui.bytesPerSecond)}' : ''}',
                    textAlign: TextAlign.center,
                    style: Theme.of(context).textTheme.labelSmall,
                  ),
                  const SizedBox(height: 8),
                ],
                FilledButton(
                  key: const Key('update-gate-install'),
                  onPressed: busy ? null : controller.downloadAndInstall,
                  child: Text(
                    ui.downloading
                        ? 'در حال دانلود…'
                        : ui.verifying
                        ? 'در حال بررسی فایل…'
                        : ui.readyPath != null
                        ? 'بازکردن نصب‌کننده'
                        : 'دانلود و نصب به‌روزرسانی (${formatBytes(latest.size)})',
                  ),
                ),
                if (ui.downloading)
                  TextButton(
                    key: const Key('update-gate-cancel'),
                    onPressed: controller.cancelDownload,
                    child: const Text('لغو دانلود'),
                  ),
              ],
              if (ui.error != null) ...[
                const SizedBox(height: 10),
                Text(
                  ui.error!,
                  textAlign: TextAlign.center,
                  style: Theme.of(context).textTheme.bodySmall
                      ?.copyWith(color: AppColors.danger),
                ),
              ],
              const SizedBox(height: 12),
              TextButton(
                key: const Key('update-gate-recheck'),
                onPressed: busy ? null : onRetry,
                child: const Text('بررسی مجدد مانیفست'),
              ),
              if (latest.changelog.isNotEmpty) ...[
                const SizedBox(height: 14),
                Text(
                  'تغییرات این نسخه',
                  style: Theme.of(context).textTheme.titleSmall,
                ),
                const SizedBox(height: 6),
                ...latest.changelog.map(
                  (line) => Padding(
                    padding: const EdgeInsets.only(bottom: 6),
                    child: Text('• $line'),
                  ),
                ),
              ],
              const SizedBox(height: 10),
              Text(
                'این صفحه قابل بستن یا رد کردن نیست. پس از نصب نسخهٔ جدید، '
                'برنامه دوباره بررسی می‌کند و در صورت رفع الزام، وارد برنامه می‌شوید.',
                textAlign: TextAlign.center,
                style: Theme.of(context).textTheme.labelSmall
                    ?.copyWith(color: AppColors.textLow, height: 1.7),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
