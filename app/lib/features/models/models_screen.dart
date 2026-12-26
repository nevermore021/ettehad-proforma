import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/providers.dart';
import '../../core/services/model_manager.dart';
import '../../core/theme/app_colors.dart';
import '../../core/utils/formatters.dart';
import '../../widgets/common.dart';
import '../reports/report_issue_sheet.dart';

class ModelsScreen extends ConsumerWidget {
  const ModelsScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final manager = ref.watch(modelManagerProvider.notifier);
    final models = ref.watch(modelManagerProvider);
    final app = ref.watch(appControllerProvider);
    final remote = app.config.models.remoteAi;
    final ocrEntries = models.ocrEntries;
    final aiEntries = models.aiEntries;
    final loaded =
        !models.loading || ocrEntries.isNotEmpty || aiEntries.isNotEmpty;

    Future<void> showMirrorDialog() async {
      final controller = TextEditingController(
        text: manager.localAiMirror ?? '',
      );
      final saved = await showDialog<bool>(
        context: context,
        builder: (context) => AlertDialog(
          title: const Text('آدرس جایگزین دانلود مدل محلی'),
          content: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Text(
                'اگر دانلود از آدرس پیش‌فرض کند یا قطع شد، می‌توانید آدرس مستقیم فایل مدل (۲٫۴۸ گیگابایت) را وارد کنید. خالی گذاشتن = آدرس پیش‌فرض. صحت فایل پس از دانلود با SHA-256 بررسی می‌شود.',
                style: Theme.of(context).textTheme.bodySmall
                    ?.copyWith(height: 1.75),
              ),
              const SizedBox(height: 10),
              TextField(
                controller: controller,
                textDirection: TextDirection.ltr,
                maxLines: 3,
                decoration: const InputDecoration(
                  hintText: 'https://…/gemma-4-E2B-it.litertlm',
                  labelText: 'URL مستقیم فایل مدل',
                ),
              ),
            ],
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(context, false),
              child: const Text('انصراف'),
            ),
            FilledButton(
              onPressed: () => Navigator.pop(context, true),
              child: const Text('ذخیره'),
            ),
          ],
        ),
      );
      if (saved == true) {
        await manager.setLocalAiMirror(
          controller.text.trim().isEmpty ? null : controller.text.trim(),
        );
        if (context.mounted)
          showAppSnack(context, 'آدرس دانلود مدل ذخیره شد.', success: true);
      }
      controller.dispose();
    }

    return Scaffold(
      backgroundColor: AppColors.navy900,
      appBar: AppBar(
        backgroundColor: AppColors.navy900,
        elevation: 0,
        scrolledUnderElevation: 0,
        leading: IconButton(
          tooltip: 'بازگشت',
          onPressed: () => Navigator.of(context).maybePop(),
          icon: const Icon(
            Icons.arrow_forward_rounded,
            color: AppColors.silverBright,
          ),
        ),
        title: const Text(
          'مدل‌های OCR و هوش مصنوعی',
          style: TextStyle(
            fontFamily: 'Vazirmatn',
            fontSize: 16,
            fontWeight: FontWeight.w700,
          ),
        ),
        actions: const [ReportIssueAction(page: '/models')],
      ),
      body: AppBackground(
        child: ListView(
          padding: const EdgeInsets.fromLTRB(16, 4, 16, 30),
          children: [
            InfoBanner(
              message: 'مدل‌ها جدا از APK دانلود می‌شوند تا حجم نصب سبک بماند. فایل‌ها قبل از فعال‌شدن با SHA-256 و اندازه بررسی می‌شوند و دانلود قطع‌شده از همان‌جا ادامه می‌یابد.',
              icon: Icons.info_outline_rounded,
              color: AppColors.info,
            ),
            const SizedBox(height: 14),
            SectionTitle(
              title: 'مدل‌های OCR داخلی',
              subtitle: 'برای خواندن تصویر و PDF تصویری روی گوشی؛ پردازش آفلاین و بدون ارسال تصویر',
            ),
            if (!loaded)
              const Column(
                children: [
                  SkeletonBox(height: 104, radius: 18),
                  SizedBox(height: 9),
                  SkeletonBox(height: 104, radius: 18),
                ],
              )
            else ...[
              ...ocrEntries.map(
                (entry) => Padding(
                  padding: const EdgeInsets.only(bottom: 9),
                  child: _ModelCard(
                    entry: entry,
                    icon: Icons.translate_rounded,
                    tint: AppColors.cyan,
                    onDownload: () => _download(context, ref, manager, entry),
                    onCancel: () => manager.cancel(entry.id),
                    onDelete: () => _delete(context, manager, entry),
                  ),
                ),
              ),
              if (ocrEntries.isEmpty)
                const GlassCard(
                  child: Text(
                    'اطلاعات مدل OCR از سرور دریافت نشد؛ اتصال اینترنت را بررسی و دوباره تلاش کنید.',
                    style: TextStyle(
                      fontFamily: 'Vazirmatn',
                      fontSize: 11.5,
                      color: AppColors.textMid,
                      height: 1.7,
                    ),
                  ),
                ),
              const SizedBox(height: 7),
              Text(
                'مدل فارسی (fas) اجباری است. مدل انگلیسی (eng) اختیاری است و در صورت نصب، اعداد و متن‌های لاتین بهتر خوانده می‌شوند. OCR فارسی روی اعداد تومانی ممکن است خطا داشته باشد؛ به همین دلیل تحلیل هوش مصنوعی و بازبینی دستی پیش‌بینی شده است.',
                style: Theme.of(context).textTheme.labelSmall?.copyWith(
                  color: AppColors.textLow,
                  fontSize: 10.5,
                  height: 1.75,
                ),
              ),
            ],
            const SizedBox(height: 20),
            SectionTitle(
              title: 'مدل هوش مصنوعی محلی',
              subtitle: 'برای جبران خطای OCR و درک ساختار جدول/دست‌خط، کاملاً روی گوشی',
            ),
            if (!loaded)
              const SkeletonBox(height: 150, radius: 18)
            else ...[
              ...aiEntries.map(
                (entry) => Padding(
                  padding: const EdgeInsets.only(bottom: 9),
                  child: _ModelCard(
                    entry: entry,
                    icon: Icons.auto_awesome_rounded,
                    tint: AppColors.gold,
                    onDownload: () => _download(context, ref, manager, entry),
                    onCancel: () => manager.cancel(entry.id),
                    onDelete: () => _delete(context, manager, entry),
                  ),
                ),
              ),
              if (aiEntries.isEmpty)
                GlassCard(
                  padding: const EdgeInsets.all(14),
                  child: Text(
                    'مدل هوش مصنوعی محلی در تنظیمات سرور تعریف نشده است. مدیر سایت می‌تواند مدل محلی را از پنل مدیریت فعال کند.',
                    style: Theme.of(context).textTheme.bodySmall
                        ?.copyWith(height: 1.7),
                  ),
                ),
              const SizedBox(height: 7),
              InfoBanner(
                message: 'مدل محلی حدود ۲٫۴۸ گیگابایت حجم دارد و حداقل Android 11 (API 30) با پردازنده arm64 می‌خواهد. پیش از دانلود، اتصال Wi-Fi و حداقل ۳ گیگابایت فضای آزاد را بررسی کنید. کیفیت پاسخ به حافظه و پردازنده گوشی وابسته است و خروجی آن باید بازبینی شود.',
                icon: Icons.memory_rounded,
                color: AppColors.warning,
              ),
              const SizedBox(height: 9),
              GlassCard(
                padding: const EdgeInsets.all(12),
                radius: 17,
                child: Row(
                  children: [
                    const Icon(
                      Icons.swap_horiz_rounded,
                      size: 19,
                      color: AppColors.blue300,
                    ),
                    const SizedBox(width: 8),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            'جایگزینی خودکار با هوش مصنوعی',
                            style: Theme.of(context).textTheme.titleSmall
                                ?.copyWith(fontSize: 12),
                          ),
                          const SizedBox(height: 2),
                          Text(
                            'اگر OCR ضعیف باشد یا قیمت‌ها نامطمئن باشند، ابتدا سرویس آنلاین (در صورت فعال بودن) و سپس مدل محلی نصب‌شده اجرا می‌شود.',
                            style: Theme.of(context).textTheme.labelSmall
                                ?.copyWith(
                                  color: AppColors.textMid,
                                  fontSize: 10.5,
                                  height: 1.65,
                                ),
                          ),
                        ],
                      ),
                    ),
                    Switch(
                      value: manager.autoFallbackEnabled,
                      activeColor: AppColors.blue300,
                      onChanged: (value) async {
                        await manager.setAutoFallbackEnabled(value);
                        if (context.mounted) {
                          showAppSnack(
                            context,
                            value
                                ? 'تحلیل خودکار هوش مصنوعی فعال شد.'
                                : 'تحلیل خودکار هوش مصنوعی خاموش شد.',
                          );
                        }
                      },
                    ),
                  ],
                ),
              ),
              const SizedBox(height: 8),
              SoftButton(
                label: manager.localAiMirror == null
                    ? 'تنظیم آدرس جایگزین دانلود مدل محلی'
                    : 'آدرس جایگزین دانلود: ${manager.localAiMirror}',
                icon: Icons.link_rounded,
                height: 48,
                onPressed: showMirrorDialog,
              ),
            ],
            const SizedBox(height: 20),
            SectionTitle(
              title: 'هوش مصنوعی آنلاین (AI Gateway)',
              subtitle: 'کلیدهای DeepSeek / GLM / Vision فقط در سرور سایت نگهداری می‌شوند',
            ),
            GlassCard(
              padding: const EdgeInsets.all(14),
              borderColor:
                  (remote.enabled ? AppColors.success : AppColors.warning)
                      .withValues(alpha: 0.28),
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  IconBadge(
                    icon: remote.enabled
                        ? Icons.cloud_done_outlined
                        : Icons.cloud_off_outlined,
                    color: remote.enabled
                        ? AppColors.success
                        : AppColors.warning,
                    size: 40,
                  ),
                  const SizedBox(width: 10),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          remote.enabled
                              ? 'سرویس آنلاین فعال است'
                              : 'سرویس آنلاین فعال نیست',
                          style: Theme.of(context).textTheme.titleSmall
                              ?.copyWith(fontSize: 12.6),
                        ),
                        const SizedBox(height: 3),
                        Text(
                          remote.enabled
                              ? 'در صورت نیاز، تصویر آماده‌شده و متن OCR به سرور سایت ارسال و با مدل ${remote.model.isEmpty ? remote.provider : remote.model} تحلیل می‌شود. کلید API در اپلیکیشن ذخیره نمی‌شود.'
                              : 'هیچ کلید API هوش مصنوعی روی اپ نصب نیست. مدیر سایت می‌تواند در پنل «پیش‌فاکتور آذین» (بخش هوش مصنوعی) آدرس سرویس و مدل DeepSeek/GLM/Vision را تنظیم کند؛ تا آن زمان مدل محلی یا بازبینی دستی استفاده می‌شود.',
                          style: Theme.of(context).textTheme.bodySmall
                              ?.copyWith(fontSize: 10.5, height: 1.7),
                        ),
                      ],
                    ),
                  ),
                ],
              ),
            ),
            const SizedBox(height: 14),
            InfoBanner(
              message: 'هیچ‌یک از مدل‌ها یا کلیدهای API داخل فایل APK قرار ندارند. دانلود مدل‌ها نیازمند اینترنت است و در صورت قطع شدن، فایل نیمه‌کاره حفظ و دانلود ادامه می‌یابد.',
              icon: Icons.verified_user_outlined,
              color: AppColors.info,
            ),
          ],
        ),
      ),
    );
  }

  Future<void> _download(
    BuildContext context,
    WidgetRef ref,
    ModelManager manager,
    ModelEntry entry,
  ) async {
    final current = () => ref.read(modelManagerProvider).entry(entry.id);
    if (!entry.isLocalAi) {
      // Small OCR models download without a confirmation dialog.
      await manager.download(entry.id);
      if (context.mounted && current()?.error != null) {
        showAppSnack(context, current()!.error!, error: true);
      }
      return;
    }
    final ok = await showConfirmDialog(
      context,
      title: 'دانلود مدل هوش مصنوعی محلی',
      message:
          'حجم این مدل حدود ${formatBytes(entry.size)} است و دانلود آن بسته به سرعت اینترنت ممکن است طولانی شود. اتصال Wi-Fi و حداقل ۳ گیگابایت فضای آزاد را بررسی کنید. دانلود قطع‌شده قابل ادامه است و صحت فایل با SHA-256 بررسی می‌شود. ادامه می‌دهید؟',
      confirmLabel: 'شروع دانلود',
      cancelLabel: 'بعداً',
    );
    if (!ok || !context.mounted) return;
    unawaited(
      manager.download(entry.id).then((_) {
        if (context.mounted && current()?.error != null) {
          showAppSnack(context, current()!.error!, error: true);
        } else if (context.mounted && current()?.installed == true) {
          showAppSnack(
            context,
            'مدل محلی دانلود و با موفقیت تأیید شد.',
            success: true,
          );
        }
      }),
    );
  }

  Future<void> _delete(
    BuildContext context,
    ModelManager manager,
    ModelEntry entry,
  ) async {
    final ok = await showConfirmDialog(
      context,
      title: 'حذف مدل',
      message: entry.kind == 'ocr' && entry.required
          ? 'با حذف مدل OCR فارسی، اسکن تصویر و PDF تصویری غیرفعال می‌شود. ادامه می‌دهید؟'
          : 'مدل «${entry.label}» از حافظه گوشی حذف می‌شود. برای استفاده مجدد باید دوباره دانلود شود. ادامه می‌دهید؟',
      confirmLabel: 'حذف',
      destructive: true,
    );
    if (!ok || !context.mounted) return;
    try {
      await manager.delete(entry.id);
      if (context.mounted) showAppSnack(context, 'مدل حذف شد.', success: true);
    } catch (_) {
      if (context.mounted)
        showAppSnack(context, 'حذف مدل ممکن نشد.', error: true);
    }
  }
}

class _ModelCard extends StatelessWidget {
  const _ModelCard({
    required this.entry,
    required this.icon,
    required this.tint,
    required this.onDownload,
    required this.onCancel,
    required this.onDelete,
  });
  final ModelEntry entry;
  final IconData icon;
  final Color tint;
  final Future<void> Function() onDownload;
  final VoidCallback onCancel;
  final Future<void> Function() onDelete;

  @override
  Widget build(BuildContext context) {
    final busy = entry.downloading || entry.verifying;
    final fraction = entry.downloading && entry.size > 0
        ? (entry.received / entry.size).clamp(0.0, 1.0)
        : entry.verifying
        ? 1.0
        : null;
    return GlassCard(
      padding: const EdgeInsets.all(13),
      radius: 19,
      borderColor: entry.installed
          ? AppColors.success.withValues(alpha: 0.34)
          : AppColors.border,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              IconBadge(
                icon: icon,
                color: entry.installed ? AppColors.success : tint,
                size: 42,
              ),
              const SizedBox(width: 10),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      children: [
                        Expanded(
                          child: Text(
                            entry.label,
                            style: Theme.of(context).textTheme.titleSmall
                                ?.copyWith(fontSize: 12.8, height: 1.5),
                          ),
                        ),
                        const SizedBox(width: 6),
                        if (entry.installed)
                          const StatusBadge(
                            label: 'نصب و تأییدشده',
                            tone: BadgeTone.success,
                            icon: Icons.verified_rounded,
                          )
                        else if (entry.verifying)
                          const StatusBadge(
                            label: 'بررسی SHA-256',
                            tone: BadgeTone.info,
                            icon: Icons.fingerprint_rounded,
                          )
                        else if (entry.downloading)
                          const StatusBadge(
                            label: 'در حال دانلود',
                            tone: BadgeTone.info,
                            icon: Icons.downloading_rounded,
                          )
                        else if (entry.required && entry.kind == 'ocr')
                          const StatusBadge(
                            label: 'پیشنهادی/لازم',
                            tone: BadgeTone.gold,
                            icon: Icons.star_outline_rounded,
                          ),
                      ],
                    ),
                    const SizedBox(height: 3),
                    Text(
                      entry.note.trim().isEmpty
                          ? (entry.kind == 'ocr'
                                ? 'مدل زبان Tesseract (tessdata_best)'
                                : 'مدل چندوجهی محلی')
                          : entry.note.trim(),
                      style: Theme.of(context).textTheme.labelSmall?.copyWith(
                        color: AppColors.textMid,
                        fontSize: 10.5,
                        height: 1.65,
                      ),
                    ),
                    const SizedBox(height: 5),
                    Wrap(
                      spacing: 6,
                      runSpacing: 4,
                      children: [
                        StatusBadge(
                          label: formatBytes(entry.size),
                          tone: BadgeTone.neutral,
                          icon: Icons.sd_storage_outlined,
                        ),
                        StatusBadge(
                          label: entry.kind == 'ocr'
                              ? 'OCR • ${entry.id}'
                              : 'Local AI',
                          tone: BadgeTone.neutral,
                          icon: entry.kind == 'ocr'
                              ? Icons.translate_rounded
                              : Icons.auto_awesome_rounded,
                        ),
                        if (entry.installed && entry.verifiedAt != null)
                          StatusBadge(
                            label:
                                'تأیید ${formatJalali(entry.verifiedAt, withTime: true)}',
                            tone: BadgeTone.success,
                            icon: Icons.check_circle_outline_rounded,
                          ),
                      ],
                    ),
                  ],
                ),
              ),
            ],
          ),
          if (entry.downloading || entry.verifying) ...[
            const SizedBox(height: 10),
            ClipRRect(
              borderRadius: BorderRadius.circular(5),
              child: LinearProgressIndicator(
                value: fraction,
                minHeight: 6,
                backgroundColor: AppColors.navy700,
                color: AppColors.blue400,
              ),
            ),
            const SizedBox(height: 6),
            Row(
              children: [
                Expanded(
                  child: Text(
                    entry.verifying
                        ? 'بررسی صحت فایل با SHA-256…'
                        : '${formatBytes(entry.received)} از ${formatBytes(entry.size)}${fraction == null ? '' : ' • ${formatPercent(fraction * 100)}'}',
                    style: Theme.of(context).textTheme.labelSmall
                        ?.copyWith(fontSize: 10.5, color: AppColors.textMid),
                  ),
                ),
                TextButton(
                  onPressed: entry.verifying ? null : onCancel,
                  style: TextButton.styleFrom(
                    minimumSize: const Size(48, 48),
                    padding: const EdgeInsets.symmetric(horizontal: 8),
                    foregroundColor: AppColors.warning,
                  ),
                  child: const Text(
                    'لغو',
                    style: TextStyle(
                      fontSize: 10.5,
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                ),
              ],
            ),
          ],
          if (entry.error != null &&
              entry.error!.trim().isNotEmpty &&
              !busy) ...[
            const SizedBox(height: 8),
            InlineError(message: entry.error!),
          ],
          const SizedBox(height: 10),
          Row(
            children: [
              if (entry.installed) ...[
                Expanded(
                  child: InfoBanner(
                    message: entry.isLocalAi
                        ? 'آماده استفاده برای تحلیل سند؛ مدل به‌صورت کامل روی گوشی اجرا می‌شود.'
                        : 'آماده استفاده برای خواندن متن فارسی${entry.id == 'eng' ? ' و انگلیسی' : ''} روی گوشی.',
                    icon: Icons.check_circle_outline_rounded,
                    color: AppColors.success,
                  ),
                ),
                const SizedBox(width: 8),
                SoftButton(
                  key: Key('model-delete-${entry.id}'),
                  label: 'حذف',
                  icon: Icons.delete_outline_rounded,
                  color: AppColors.danger,
                  expand: false,
                  height: 48,
                  onPressed: () => onDelete(),
                ),
              ] else if (!busy) ...[
                Expanded(
                  child: GradientButton(
                    key: Key('model-download-${entry.id}'),
                    label: entry.received > 0 ? 'ادامه دانلود' : 'دانلود و نصب',
                    icon: Icons.download_rounded,
                    height: 48,
                    radius: 13,
                    gradient: entry.isLocalAi
                        ? const LinearGradient(
                            colors: [Color(0xFFFFC45C), Color(0xFFD08F2D)],
                          )
                        : null,
                    foreground: entry.isLocalAi
                        ? const Color(0xFF1A1305)
                        : Colors.white,
                    onPressed: () => onDownload(),
                  ),
                ),
              ],
            ],
          ),
          if (entry.kind == 'ai' &&
              entry.license.isNotEmpty &&
              !entry.installed) ...[
            const SizedBox(height: 7),
            Text(
              'مجوز: ${entry.license} • دانلود مستقیم از منبع رسمی/آینه؛ صحت فایل با SHA-256 بررسی می‌شود.${entry.sha256.isNotEmpty ? '\nSHA-256: ${entry.sha256}' : ''}',
              textDirection: TextDirection.rtl,
              style: Theme.of(context).textTheme.labelSmall?.copyWith(
                color: AppColors.textLow,
                fontSize: 10.5,
                height: 1.6,
              ),
            ),
          ],
        ],
      ),
    );
  }
}
