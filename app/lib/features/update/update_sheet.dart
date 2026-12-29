import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/providers.dart';
import '../../core/theme/app_colors.dart';
import '../../core/utils/formatters.dart';
import '../../widgets/common.dart';

Future<void> showUpdateSheet(
  BuildContext context,
  WidgetRef ref, {
  bool lock = false,
}) {
  return showModalBottomSheet<void>(
    context: context,
    isScrollControlled: true,
    isDismissible: !lock,
    enableDrag: !lock,
    backgroundColor: AppColors.surface,
    barrierColor: Colors.black.withValues(alpha: 0.66),
    shape: const RoundedRectangleBorder(
      borderRadius: BorderRadius.vertical(top: Radius.circular(28)),
    ),
    builder: (_) => Padding(
      padding: EdgeInsets.only(
        bottom: MediaQuery.of(context).viewInsets.bottom,
      ),
      child: const _UpdateSheet(),
    ),
  );
}

class _UpdateSheet extends ConsumerStatefulWidget {
  const _UpdateSheet();

  @override
  ConsumerState<_UpdateSheet> createState() => _UpdateSheetState();
}

class _UpdateSheetState extends ConsumerState<_UpdateSheet> {
  bool _requested = false;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (_requested) return;
      _requested = true;
      final controller = ref.read(updateControllerProvider.notifier);
      final ui = ref.read(updateControllerProvider);
      if (ui.status == null && !ui.checking) {
        controller.check();
      }
    });
  }

  @override
  Widget build(BuildContext context) {
    final ui = ref.watch(updateControllerProvider);
    final controller = ref.read(updateControllerProvider.notifier);
    final latest = ui.status?.latest;
    final current = ui.status?.currentVersion ?? '';
    final currentBuild = ui.status?.currentBuild ?? 0;
    final hasUpdate = ui.hasUpdate && latest != null;
    final progress = ui.progress;

    final locked = ui.forced && hasUpdate;
    return PopScope(
      canPop: !locked,
      child: SafeArea(
        top: false,
        child: SingleChildScrollView(
          padding: const EdgeInsets.fromLTRB(18, 2, 18, 20),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Row(
                children: [
                  IconBadge(
                    icon: hasUpdate
                        ? Icons.system_update_alt_rounded
                        : Icons.verified_rounded,
                    color: hasUpdate ? AppColors.gold : AppColors.success,
                    size: 44,
                  ),
                  const SizedBox(width: 10),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          'به‌روزرسانی اپلیکیشن',
                          style: Theme.of(context).textTheme.titleLarge
                              ?.copyWith(fontSize: 16),
                        ),
                        const SizedBox(height: 2),
                        Text(
                          current.isEmpty
                              ? 'بررسی نسخه نصب‌شده…'
                              : 'نسخه فعلی: ${faDigits(current)} (ساخت ${faDigits(currentBuild)})',
                          style: Theme.of(context).textTheme.labelSmall
                              ?.copyWith(
                                color: AppColors.textMid,
                                fontSize: 10.5,
                              ),
                        ),
                      ],
                    ),
                  ),
                  if (!ui.forced)
                    IconButton(
                      tooltip: 'بستن',
                      onPressed: () {
                        controller.dismiss();
                        Navigator.of(context).pop();
                      },
                      icon: const Icon(Icons.close_rounded),
                    ),
                ],
              ),
              const SizedBox(height: 14),
              if (ui.checking && ui.status == null)
                const Padding(
                  padding: EdgeInsets.symmetric(vertical: 28),
                  child: Column(
                    children: [
                      CircularProgressIndicator(color: AppColors.blue300),
                      SizedBox(height: 12),
                      Text(
                        'در حال بررسی نسخه جدید از سرور…',
                        style: TextStyle(
                          fontFamily: 'Vazirmatn',
                          fontSize: 12,
                          color: AppColors.textMid,
                        ),
                      ),
                    ],
                  ),
                )
              else if (hasUpdate) ...[
                GlassCard(
                  padding: const EdgeInsets.all(14),
                  radius: 20,
                  borderColor: ui.forced
                      ? AppColors.danger.withValues(alpha: 0.4)
                      : AppColors.gold.withValues(alpha: 0.32),
                  gradient: LinearGradient(
                    begin: Alignment.topRight,
                    end: Alignment.bottomLeft,
                    colors: [
                      (ui.forced ? AppColors.danger : AppColors.gold)
                          .withValues(alpha: 0.1),
                      AppColors.surface.withValues(alpha: 0.92),
                    ],
                  ),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      Row(
                        children: [
                          Expanded(
                            child: Text(
                              'نسخه ${faDigits(latest.version)} آماده نصب است',
                              style: Theme.of(context).textTheme.titleMedium
                                  ?.copyWith(fontSize: 14.5),
                            ),
                          ),
                          if (ui.forced)
                            const StatusBadge(
                              label: 'الزامی',
                              tone: BadgeTone.danger,
                              icon: Icons.priority_high_rounded,
                            )
                          else
                            const StatusBadge(
                              label: 'اختیاری',
                              tone: BadgeTone.gold,
                              icon: Icons.system_update_alt_rounded,
                            ),
                        ],
                      ),
                      const SizedBox(height: 8),
                      Wrap(
                        spacing: 7,
                        runSpacing: 6,
                        children: [
                          StatusBadge(
                            label: 'حجم: ${formatBytes(latest.size)}',
                            tone: BadgeTone.neutral,
                            icon: Icons.sd_storage_outlined,
                          ),
                          StatusBadge(
                            label: 'ساخت ${faDigits(latest.buildNumber)}',
                            tone: BadgeTone.neutral,
                            icon: Icons.build_outlined,
                          ),
                          if (latest.publishedAt != null)
                            StatusBadge(
                              label: formatJalali(latest.publishedAt),
                              tone: BadgeTone.neutral,
                              icon: Icons.event_outlined,
                            ),
                          StatusBadge(
                            label: latest.hasParts
                                ? 'دانلود تکه‌ای'
                                : 'دانلود مستقیم',
                            tone: BadgeTone.info,
                            icon: Icons.segment_rounded,
                          ),
                        ],
                      ),
                      const SizedBox(height: 10),
                      Text(
                        ui.forced
                            ? 'این نسخه به‌دلیل تغییرات مهم یا ناسازگاری امنیتی الزامی است. برای ادامه استفاده از اپ، لطفاً آن را نصب کنید.'
                            : 'برای دریافت امکانات و اصلاحات جدید، نسخه جدید را دانلود و نصب کنید. اطلاعات و پیش‌نویس‌های شما حفظ می‌شود.',
                        style: Theme.of(context).textTheme.bodySmall
                            ?.copyWith(fontSize: 10.7, height: 1.75),
                      ),
                    ],
                  ),
                ),
                if (latest.changelog.isNotEmpty) ...[
                  const SizedBox(height: 11),
                  GlassCard(
                    padding: const EdgeInsets.all(13),
                    radius: 18,
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        Text(
                          'تغییرات این نسخه',
                          style: Theme.of(context).textTheme.titleSmall
                              ?.copyWith(fontSize: 12.3),
                        ),
                        const SizedBox(height: 7),
                        ...latest.changelog.map(
                          (line) => Padding(
                            padding: const EdgeInsets.only(bottom: 5),
                            child: Row(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                const Padding(
                                  padding: EdgeInsets.only(top: 5),
                                  child: Icon(
                                    Icons.circle,
                                    size: 4,
                                    color: AppColors.gold,
                                  ),
                                ),
                                const SizedBox(width: 7),
                                Expanded(
                                  child: Text(
                                    line,
                                    style: Theme.of(context).textTheme.bodySmall
                                        ?.copyWith(fontSize: 10.8, height: 1.7),
                                  ),
                                ),
                              ],
                            ),
                          ),
                        ),
                      ],
                    ),
                  ),
                ],
                if (ui.downloading || ui.verifying) ...[
                  const SizedBox(height: 12),
                  GlassCard(
                    padding: const EdgeInsets.all(13),
                    radius: 18,
                    borderColor: AppColors.blue400.withValues(alpha: 0.35),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        Row(
                          children: [
                            Expanded(
                              child: Text(
                                ui.verifying
                                    ? 'بررسی SHA-256 و صحت فایل…'
                                    : 'در حال دانلود به‌روزرسانی…',
                                style: Theme.of(context).textTheme.titleSmall
                                    ?.copyWith(fontSize: 11.8),
                              ),
                            ),
                            if (progress != null)
                              Text(
                                formatPercent(progress * 100),
                                style: Theme.of(context).textTheme.titleSmall
                                    ?.copyWith(
                                      fontSize: 12.5,
                                      color: AppColors.blue200,
                                      fontWeight: FontWeight.w800,
                                    ),
                              ),
                          ],
                        ),
                        const SizedBox(height: 8),
                        ClipRRect(
                          borderRadius: BorderRadius.circular(6),
                          child: LinearProgressIndicator(
                            value: progress,
                            minHeight: 7,
                            backgroundColor: AppColors.navy700,
                            color: AppColors.blue400,
                          ),
                        ),
                        const SizedBox(height: 7),
                        Row(
                          children: [
                            Expanded(
                              child: Text(
                                ui.total > 0
                                    ? '${formatBytes(ui.received)} از ${formatBytes(ui.total)} • ${faDigits((ui.received / (1024 * 1024)).toStringAsFixed(1))} مگابایت دریافت شد'
                                          '${ui.bytesPerSecond > 0 ? ' • ${formatSpeed(ui.bytesPerSecond)}' : ''}'
                                    : 'در حال اتصال به سرور دانلود…',
                                style: Theme.of(context).textTheme.labelSmall
                                    ?.copyWith(
                                      fontSize: 10.5,
                                      color: AppColors.textMid,
                                      height: 1.6,
                                    ),
                              ),
                            ),
                            if (ui.downloading)
                              TextButton(
                                onPressed: controller.cancelDownload,
                                child: const Text(
                                  'لغو دانلود',
                                  style: TextStyle(
                                    fontSize: 10.5,
                                    fontWeight: FontWeight.w700,
                                    color: AppColors.warning,
                                  ),
                                ),
                              ),
                          ],
                        ),
                        const SizedBox(height: 4),
                        Text(
                          'دانلود در پس‌زمینه ادامه دارد؛ فایل نیمه‌کاره در صورت قطع اتصال حفظ می‌شود و دفعه بعد از همان‌جا ادامه می‌یابد.',
                          style: Theme.of(context).textTheme.labelSmall
                              ?.copyWith(
                                fontSize: 10.5,
                                color: AppColors.textLow,
                                height: 1.6,
                              ),
                        ),
                      ],
                    ),
                  ),
                ],
                if (ui.readyPath != null &&
                    !ui.downloading &&
                    !ui.verifying) ...[
                  const SizedBox(height: 10),
                  const InfoBanner(
                    message: 'فایل به‌روزرسانی دانلود و با SHA-256 تأیید شد. برای نصب، دکمه زیر را بزنید؛ ممکن است اندروید اجازه «نصب برنامه‌های ناشناس» را بخواهد.',
                    icon: Icons.verified_user_outlined,
                    color: AppColors.success,
                  ),
                ],
                if (ui.error != null) ...[
                  const SizedBox(height: 10),
                  InlineError(
                    message: ui.error!,
                    onRetry: ui.hasUpdate && !ui.installing
                        ? controller.downloadAndInstall
                        : controller.check,
                  ),
                ],
                const SizedBox(height: 12),
                if (ui.installing)
                  const InfoBanner(
                    message: 'نصب‌کننده اندروید باز شد. در صورت نمایش پیام هشدار، نصب را تأیید کنید. پس از نصب، اپلیکیشن به‌روزرسانی می‌شود.',
                    icon: Icons.install_mobile_outlined,
                    color: AppColors.info,
                  )
                else
                  GradientButton(
                    key: const Key('update-download-button'),
                    label: ui.readyPath != null
                        ? 'نصب به‌روزرسانی'
                        : ui.downloading
                        ? 'در حال دانلود…'
                        : ui.verifying
                        ? 'در حال بررسی فایل…'
                        : 'دانلود و نصب به‌روزرسانی (${formatBytes(latest.size)})',
                    icon: ui.readyPath != null
                        ? Icons.install_mobile_outlined
                        : Icons.download_rounded,
                    loading: ui.downloading || ui.verifying || ui.installing,
                    onPressed: ui.busy ? null : controller.downloadAndInstall,
                    gradient: const LinearGradient(
                      colors: [Color(0xFFFFC45C), Color(0xFFD08F2D)],
                    ),
                    foreground: const Color(0xFF1A1305),
                  ),
                const SizedBox(height: 7),
                Text(
                  'صحت فایل با SHA-256 بررسی می‌شود و اندروید امضای APK را هنگام نصب با نسخه نصب‌شده تطبیق می‌دهد. در صورت بروز مشکل، داده‌های شما حذف نمی‌شود.',
                  textAlign: TextAlign.center,
                  style: Theme.of(context).textTheme.labelSmall?.copyWith(
                    fontSize: 10.5,
                    color: AppColors.textLow,
                    height: 1.6,
                  ),
                ),
              ] else ...[
                GlassCard(
                  padding: const EdgeInsets.symmetric(vertical: 8),
                  radius: 20,
                  child: EmptyState(
                    icon: ui.status != null
                        ? Icons.verified_rounded
                        : Icons.cloud_off_rounded,
                    title: ui.status != null
                        ? 'شما از آخرین نسخه استفاده می‌کنید'
                        : 'بررسی به‌روزرسانی انجام نشد',
                    message:
                        ui.error ??
                        (ui.status != null
                            ? 'در حال حاضر نسخه جدیدتری روی سایت منتشر نشده است. به‌روزرسانی‌ها از مانیفست رسمی سرور خوانده می‌شوند.'
                            : 'اتصال به سرور برای بررسی به‌روزرسانی برقرار نشد. اتصال اینترنت را بررسی و دوباره تلاش کنید.'),
                    actionLabel: ui.checking ? null : 'بررسی دوباره',
                    onAction: ui.checking ? null : () => controller.check(),
                    compact: true,
                  ),
                ),
                if (ui.error != null) ...[
                  const SizedBox(height: 10),
                  InlineError(message: ui.error!),
                ],
              ],
            ],
          ),
        ),
      ),
    );
  }
}
