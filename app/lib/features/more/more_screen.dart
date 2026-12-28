import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:url_launcher/url_launcher.dart';

import '../../core/providers.dart';
import '../../core/theme/app_colors.dart';
import '../../core/utils/app_version.dart';
import '../../core/utils/formatters.dart';
import '../../widgets/common.dart';
import '../leads/lead_screen.dart';
import '../models/models_screen.dart';
import '../notifications/notifications_screen.dart';
import '../reports/report_issue_sheet.dart';
import '../update/update_sheet.dart';
import 'about_screen.dart';

class MoreScreen extends ConsumerWidget {
  const MoreScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final state = ref.watch(appControllerProvider);
    final models = ref.watch(modelManagerProvider);
    final update = ref.watch(updateControllerProvider);
    final user = state.user;
    final unread = state.unreadNotifications;
    final version = update.status?.currentVersion ?? kAppVersion;
    final ocrInstalled = models.ocrReady;
    final aiInstalled = models.localAiReady;

    Future<void> logout() async {
      final ok = await showConfirmDialog(
        context,
        title: 'خروج از حساب',
        message: 'آیا از حساب کاربری خود خارج می‌شوید؟ پیش‌فاکتورها و اطلاعات حساب روی سرور باقی می‌مانند و با ورود دوباره با همان شماره موبایل در دسترس خواهند بود.',
        confirmLabel: 'خروج',
        destructive: true,
      );
      if (!ok || !context.mounted) return;
      await ref.read(appControllerProvider.notifier).logout();
    }

    return Scaffold(
      backgroundColor: Colors.transparent,
      body: AppBackground(
        child: ListView(
          padding: const EdgeInsets.only(bottom: 118),
          children: [
            Center(
              child: ConstrainedBox(
                constraints: const BoxConstraints(maxWidth: 700),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    ScreenHeader(
                      title: 'بیشتر',
                      subtitle: 'حساب کاربری، ابزارها و تنظیمات پیش‌فاکتور',
                    ),
                    Padding(
                      padding: const EdgeInsets.symmetric(horizontal: 18),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.stretch,
                        children: [
                          // ---------- Profile card ----------
                          GlassCard(
                            padding: const EdgeInsets.all(15),
                            radius: 22,
                            gradient: const LinearGradient(
                              begin: Alignment.topRight,
                              end: Alignment.bottomLeft,
                              colors: [Color(0xFF153566), Color(0xFF0D1F3B)],
                            ),
                            borderColor: AppColors.blue500.withValues(
                              alpha: 0.3,
                            ),
                            child: Row(
                              children: [
                                Container(
                                  width: 56,
                                  height: 56,
                                  alignment: Alignment.center,
                                  decoration: BoxDecoration(
                                    gradient: const LinearGradient(
                                      colors: [
                                        Color(0xFF3C9BFF),
                                        Color(0xFF1552B8),
                                      ],
                                      begin: Alignment.topRight,
                                      end: Alignment.bottomLeft,
                                    ),
                                    borderRadius: BorderRadius.circular(18),
                                    border: Border.all(
                                      color: Colors.white.withValues(
                                        alpha: 0.24,
                                      ),
                                    ),
                                  ),
                                  child: Text(
                                    user?.initials ?? 'پ',
                                    style: const TextStyle(
                                      fontFamily: 'Vazirmatn',
                                      fontSize: 21,
                                      fontWeight: FontWeight.w800,
                                      color: Colors.white,
                                    ),
                                  ),
                                ),
                                const SizedBox(width: 12),
                                Expanded(
                                  child: Column(
                                    crossAxisAlignment:
                                        CrossAxisAlignment.start,
                                    children: [
                                      Text(
                                        (user?.name.trim().isEmpty ?? true)
                                            ? 'کاربر پیش‌فاکتور'
                                            : user!.name.trim(),
                                        maxLines: 1,
                                        overflow: TextOverflow.ellipsis,
                                        style: Theme.of(context)
                                            .textTheme
                                            .titleMedium
                                            ?.copyWith(
                                              fontSize: 15,
                                              color: Colors.white,
                                            ),
                                      ),
                                      const SizedBox(height: 3),
                                      Text(
                                        faDigits(
                                          normalizeDigits(user?.mobile ?? ''),
                                        ),
                                        textDirection: TextDirection.ltr,
                                        textAlign: TextAlign.right,
                                        style: Theme.of(context)
                                            .textTheme
                                            .labelSmall
                                            ?.copyWith(
                                              color: AppColors.blue200,
                                              fontSize: 11,
                                              letterSpacing: 0.8,
                                            ),
                                      ),
                                      const SizedBox(height: 4),
                                      const StatusBadge(
                                        label: 'مشتری آذین نیو پایپ ایران',
                                        tone: BadgeTone.gold,
                                        icon: Icons.verified_user_outlined,
                                      ),
                                    ],
                                  ),
                                ),
                              ],
                            ),
                          ),
                          const SizedBox(height: 14),
                          // ---------- Tools ----------
                          SectionTitle(title: 'ابزارها و ارتباط با ما'),
                          GlassCard(
                            padding: const EdgeInsets.symmetric(vertical: 3),
                            radius: 20,
                            child: Column(
                              children: [
                                _MenuTile(
                                  key: const Key('more-notifications'),
                                  icon: Icons.notifications_none_rounded,
                                  title: 'اعلان‌ها',
                                  subtitle: unread > 0
                                      ? '${faDigits(unread)} اعلان خوانده‌نشده'
                                      : 'اطلاعیه‌های قیمت و سامانه',
                                  tint: AppColors.blue300,
                                  trailing: unread > 0
                                      ? Container(
                                          constraints: const BoxConstraints(
                                            minWidth: 22,
                                            minHeight: 22,
                                          ),
                                          padding: const EdgeInsets.symmetric(
                                            horizontal: 6,
                                          ),
                                          alignment: Alignment.center,
                                          decoration: const BoxDecoration(
                                            color: AppColors.gold,
                                            shape: BoxShape.circle,
                                          ),
                                          child: Text(
                                            faDigits(unread),
                                            style: const TextStyle(
                                              fontFamily: 'Vazirmatn',
                                              fontSize: 10.5,
                                              fontWeight: FontWeight.w800,
                                              color: AppColors.navy900,
                                            ),
                                          ),
                                        )
                                      : null,
                                  onTap: () => Navigator.of(context).push(
                                    MaterialPageRoute<void>(
                                      builder: (_) =>
                                          const NotificationsScreen(),
                                    ),
                                  ),
                                ),
                                _divider(),
                                _MenuTile(
                                  key: const Key('more-lead'),
                                  icon: Icons.support_agent_rounded,
                                  title: 'دریافت لیست قیمت و مشاوره',
                                  subtitle:
                                      'ثبت شماره برای تماس کارشناسان فروش',
                                  tint: AppColors.gold,
                                  onTap: () => Navigator.of(context).push(
                                    MaterialPageRoute<void>(
                                      builder: (_) => const LeadScreen(),
                                    ),
                                  ),
                                ),
                                _divider(),
                                _MenuTile(
                                  key: const Key('more-models'),
                                  icon: Icons.memory_rounded,
                                  title: 'مدل‌های OCR و هوش مصنوعی',
                                  subtitle: ocrInstalled
                                      ? (aiInstalled
                                            ? 'OCR و مدل محلی نصب هستند'
                                            : 'OCR نصب است؛ مدل محلی دانلود نشده')
                                      : 'مدل OCR فارسی هنوز دانلود نشده است',
                                  tint: AppColors.cyan,
                                  trailing: StatusBadge(
                                    label: ocrInstalled
                                        ? 'آماده'
                                        : 'نیازمند دانلود',
                                    tone: ocrInstalled
                                        ? BadgeTone.success
                                        : BadgeTone.warning,
                                    icon: ocrInstalled
                                        ? Icons.check_rounded
                                        : Icons.download_rounded,
                                  ),
                                  onTap: () => Navigator.of(context).push(
                                    MaterialPageRoute<void>(
                                      builder: (_) => const ModelsScreen(),
                                    ),
                                  ),
                                ),
                                _divider(),
                                _MenuTile(
                                  key: const Key('more-update'),
                                  icon: Icons.system_update_alt_rounded,
                                  title: 'به‌روزرسانی اپلیکیشن',
                                  subtitle: update.hasUpdate
                                      ? 'نسخه ${faDigits(update.status?.latest?.version ?? '')} آماده نصب است'
                                      : 'نسخه فعلی ${faDigits(version)}',
                                  tint: AppColors.violet,
                                  trailing: update.hasUpdate
                                      ? const StatusBadge(
                                          label: 'جدید',
                                          tone: BadgeTone.gold,
                                          icon: Icons.fiber_new_rounded,
                                        )
                                      : null,
                                  onTap: () => showUpdateSheet(context, ref),
                                ),
                                _divider(),
                                _MenuTile(
                                  key: const Key('more-report'),
                                  icon: Icons.bug_report_outlined,
                                  title: 'گزارش خطا و مشکل',
                                  subtitle: 'ارسال مشکل با امکان پیوست تصویر به پشتیبانی',
                                  tint: AppColors.danger,
                                  onTap: () => showReportIssueSheet(
                                    context,
                                    page: '/more',
                                  ),
                                ),
                                _divider(),
                                _MenuTile(
                                  key: const Key('more-about'),
                                  icon: Icons.info_outline_rounded,
                                  title: 'درباره، منابع و راهنما',
                                  subtitle: 'منبع قیمت‌ها، محدودیت‌ها و اطلاعات حقوقی',
                                  tint: AppColors.silverBright,
                                  onTap: () => Navigator.of(context).push(
                                    MaterialPageRoute<void>(
                                      builder: (_) => const AboutScreen(),
                                    ),
                                  ),
                                ),
                              ],
                            ),
                          ),
                          const SizedBox(height: 14),
                          // ---------- Web panel ----------
                          SectionTitle(title: 'سامانه تحت وب'),
                          GlassCard(
                            onTap: () async {
                              final uri = Uri.parse(
                                'https://mohsenfathiai.ir/',
                              );
                              final ok = await launchUrl(
                                uri,
                                mode: LaunchMode.externalApplication,
                              );
                              if (!ok && context.mounted)
                                showAppSnack(
                                  context,
                                  'باز کردن سایت ممکن نشد.',
                                  error: true,
                                );
                            },
                            padding: const EdgeInsets.all(13),
                            radius: 18,
                            child: Row(
                              children: [
                                const IconBadge(
                                  icon: Icons.language_rounded,
                                  color: AppColors.blue300,
                                  size: 40,
                                ),
                                const SizedBox(width: 10),
                                Expanded(
                                  child: Column(
                                    crossAxisAlignment:
                                        CrossAxisAlignment.start,
                                    children: [
                                      Text(
                                        'وب‌سایت و پنل مدیریت',
                                        style: Theme.of(context)
                                            .textTheme
                                            .titleSmall
                                            ?.copyWith(fontSize: 12.4),
                                      ),
                                      const SizedBox(height: 2),
                                      Text(
                                        'مدیریت قیمت‌نامه‌ها، برندها، درخواست‌های مشاوره و گزارش‌ها از پنل تحت وب سایت انجام می‌شود.',
                                        style: Theme.of(context)
                                            .textTheme
                                            .labelSmall
                                            ?.copyWith(
                                              color: AppColors.textMid,
                                              fontSize: 10.5,
                                              height: 1.65,
                                            ),
                                      ),
                                    ],
                                  ),
                                ),
                                const Icon(
                                  Icons.open_in_new_rounded,
                                  size: 17,
                                  color: AppColors.textLow,
                                ),
                              ],
                            ),
                          ),
                          const SizedBox(height: 14),
                          // ---------- About app small strip ----------
                          GlassCard(
                            padding: const EdgeInsets.all(13),
                            radius: 18,
                            child: Row(
                              children: [
                                const AppLogo(size: 40),
                                const SizedBox(width: 10),
                                Expanded(
                                  child: Column(
                                    crossAxisAlignment:
                                        CrossAxisAlignment.start,
                                    children: [
                                      Text(
                                        'پیش‌فاکتور • نسخه ${faDigits(version)}',
                                        style: Theme.of(context)
                                            .textTheme
                                            .titleSmall
                                            ?.copyWith(fontSize: 11.8),
                                      ),
                                      const SizedBox(height: 2),
                                      Text(
                                        'سامانه هوشمند قیمت و صدور پیش‌فاکتور — آذین نیو پایپ ایران',
                                        style: Theme.of(context)
                                            .textTheme
                                            .labelSmall
                                            ?.copyWith(
                                              color: AppColors.textLow,
                                              fontSize: 10.5,
                                              height: 1.55,
                                            ),
                                      ),
                                    ],
                                  ),
                                ),
                              ],
                            ),
                          ),
                          const SizedBox(height: 14),
                          SoftButton(
                            key: const Key('more-logout'),
                            label: 'خروج از حساب کاربری',
                            icon: Icons.logout_rounded,
                            color: AppColors.danger,
                            height: 48,
                            onPressed: logout,
                          ),
                          const SizedBox(height: 12),
                          Center(
                            child: Text(
                              'ورود و احراز هویت فقط با شماره موبایل و کد یک‌بارمصرف انجام می‌شود؛ رمز عبور یا ایمیلی در اپ ذخیره نمی‌شود.',
                              textAlign: TextAlign.center,
                              style: Theme.of(context).textTheme.labelSmall
                                  ?.copyWith(
                                    color: AppColors.textLow,
                                    fontSize: 10.5,
                                    height: 1.65,
                                  ),
                            ),
                          ),
                        ],
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _divider() => Divider(
    height: 1,
    indent: 54,
    endIndent: 12,
    color: Colors.white.withValues(alpha: 0.055),
  );
}

class _MenuTile extends StatelessWidget {
  const _MenuTile({
    super.key,
    required this.icon,
    required this.title,
    required this.subtitle,
    required this.tint,
    required this.onTap,
    this.trailing,
  });
  final IconData icon;
  final String title;
  final String subtitle;
  final Color tint;
  final VoidCallback onTap;
  final Widget? trailing;

  @override
  Widget build(BuildContext context) {
    return InkWell(
      onTap: onTap,
      borderRadius: BorderRadius.circular(14),
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 11),
        child: Row(
          children: [
            IconBadge(icon: icon, color: tint, size: 38),
            const SizedBox(width: 10),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    title,
                    style: Theme.of(context).textTheme.titleSmall
                        ?.copyWith(fontSize: 12.3),
                  ),
                  const SizedBox(height: 2),
                  Text(
                    subtitle,
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                    style: Theme.of(context).textTheme.labelSmall?.copyWith(
                      color: AppColors.textMid,
                      fontSize: 10.5,
                      height: 1.55,
                    ),
                  ),
                ],
              ),
            ),
            if (trailing != null) ...[const SizedBox(width: 6), trailing!],
            const SizedBox(width: 5),
            const Icon(
              Icons.chevron_left_rounded,
              color: AppColors.textLow,
              size: 21,
            ),
          ],
        ),
      ),
    );
  }
}
