import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/models/models.dart';
import '../../core/providers.dart';
import '../../core/theme/app_colors.dart';
import '../../core/utils/formatters.dart';
import '../../widgets/common.dart';
import '../reports/report_issue_sheet.dart';

class NotificationsScreen extends ConsumerStatefulWidget {
  const NotificationsScreen({super.key});

  @override
  ConsumerState<NotificationsScreen> createState() =>
      _NotificationsScreenState();
}

class _NotificationsScreenState extends ConsumerState<NotificationsScreen> {
  bool _markingAll = false;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      ref.read(appControllerProvider.notifier).refreshNotifications();
    });
  }

  Future<void> _refresh() async {
    try {
      await ref.read(appControllerProvider.notifier).refreshNotifications();
    } catch (_) {
      if (mounted)
        showAppSnack(context, 'دریافت اعلان‌ها ممکن نشد.', error: true);
    }
  }

  Future<void> _markAll(List<AppNotification> unread) async {
    if (_markingAll || unread.isEmpty) return;
    setState(() => _markingAll = true);
    final controller = ref.read(appControllerProvider.notifier);
    for (final item in unread) {
      await controller.markNotificationRead(item.id);
    }
    if (mounted) {
      setState(() => _markingAll = false);
      showAppSnack(context, 'همه اعلان‌ها خوانده شدند.', success: true);
    }
  }

  @override
  Widget build(BuildContext context) {
    final state = ref.watch(appControllerProvider);
    final items = [...state.notifications]
      ..sort((a, b) {
        final da = a.createdAt ?? DateTime.fromMillisecondsSinceEpoch(0);
        final db = b.createdAt ?? DateTime.fromMillisecondsSinceEpoch(0);
        return db.compareTo(da);
      });
    final unread = items.where((item) => !item.isRead).toList(growable: false);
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
          'اعلان‌ها',
          style: TextStyle(
            fontFamily: 'Vazirmatn',
            fontSize: 16,
            fontWeight: FontWeight.w700,
          ),
        ),
        actions: [
          if (unread.isNotEmpty)
            TextButton(
              onPressed: _markingAll ? null : () => _markAll(unread),
              child: Text(
                _markingAll ? 'در حال ثبت…' : 'خواندن همه',
                style: const TextStyle(
                  fontSize: 11.3,
                  fontWeight: FontWeight.w700,
                ),
              ),
            ),
          IconButton(
            tooltip: 'به‌روزرسانی',
            onPressed: _refresh,
            icon: const Icon(Icons.refresh_rounded, color: AppColors.blue300),
          ),
          const ReportIssueAction(page: '/notifications'),
        ],
      ),
      body: AppBackground(
        child: RefreshIndicator(
          color: AppColors.blue400,
          backgroundColor: AppColors.navy800,
          onRefresh: _refresh,
          child: ListView(
            physics: const AlwaysScrollableScrollPhysics(),
            padding: const EdgeInsets.fromLTRB(16, 4, 16, 28),
            children: [
              if (state.offline) ...[
                OfflineBanner(onRetry: _refresh),
                const SizedBox(height: 10),
              ],
              if (items.isEmpty)
                GlassCard(
                  padding: const EdgeInsets.symmetric(vertical: 14),
                  child: EmptyState(
                    icon: Icons.notifications_none_rounded,
                    title: 'اعلانی ندارید',
                    message: 'اطلاعیه‌های قیمت، پیش‌فاکتور و به‌روزرسانی‌ها از طرف مدیریت در این بخش نمایش داده می‌شود.',
                    actionLabel: 'به‌روزرسانی',
                    onAction: _refresh,
                  ),
                )
              else ...[
                Row(
                  children: [
                    Text(
                      unread.isEmpty
                          ? 'همه اعلان‌ها خوانده شده‌اند'
                          : '${faDigits(unread.length)} اعلان خوانده‌نشده از ${faDigits(items.length)} اعلان',
                      style: Theme.of(context).textTheme.labelSmall
                          ?.copyWith(color: AppColors.textMid, fontSize: 10.5),
                    ),
                  ],
                ),
                const SizedBox(height: 8),
                ...items.map(
                  (item) => Padding(
                    padding: const EdgeInsets.only(bottom: 8),
                    child: _NotificationCard(
                      key: Key('notification-${item.id}'),
                      item: item,
                      onTap: () => _open(item),
                    ),
                  ),
                ),
              ],
              const SizedBox(height: 8),
              InfoBanner(
                message: 'اعلان‌ها از پنل مدیریت سایت ارسال می‌شوند. وضعیت خوانده‌شدن ابتدا روی گوشی و سپس روی سرور ثبت می‌شود؛ در حالت آفلاین، فقط روی گوشی به‌روز می‌شود.',
                icon: Icons.notifications_active_outlined,
                color: AppColors.info,
              ),
            ],
          ),
        ),
      ),
    );
  }

  Future<void> _open(AppNotification item) async {
    final controller = ref.read(appControllerProvider.notifier);
    if (!item.isRead) {
      await controller.markNotificationRead(item.id);
    }
    if (!mounted) return;
    final latest =
        ref
            .read(appControllerProvider)
            .notifications
            .where((n) => n.id == item.id)
            .firstOrNull ??
        item;
    await showAppSheet(
      context,
      SafeArea(
        top: false,
        child: Padding(
          padding: const EdgeInsets.fromLTRB(18, 2, 18, 20),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Row(
                children: [
                  IconBadge(
                    icon: _iconFor(latest.type),
                    color: _colorFor(latest.type),
                    size: 40,
                  ),
                  const SizedBox(width: 10),
                  Expanded(
                    child: Text(
                      latest.title,
                      style: Theme.of(context).textTheme.titleMedium
                          ?.copyWith(fontSize: 14.5, height: 1.5),
                    ),
                  ),
                  IconButton(
                    tooltip: 'بستن',
                    onPressed: () => Navigator.pop(context),
                    icon: const Icon(Icons.close_rounded),
                  ),
                ],
              ),
              const SizedBox(height: 8),
              Text(
                latest.createdAt == null
                    ? ''
                    : '${formatJalali(latest.createdAt, withTime: true)} • ${relativeTime(latest.createdAt)}',
                style: Theme.of(context).textTheme.labelSmall
                    ?.copyWith(color: AppColors.textLow, fontSize: 10.5),
              ),
              const SizedBox(height: 12),
              Container(
                padding: const EdgeInsets.all(12),
                decoration: BoxDecoration(
                  color: AppColors.navy900.withValues(alpha: 0.55),
                  borderRadius: BorderRadius.circular(14),
                  border: Border.all(color: AppColors.border),
                ),
                child: Text(
                  latest.body.trim().isEmpty ? '—' : latest.body.trim(),
                  style: Theme.of(context).textTheme.bodySmall
                      ?.copyWith(fontSize: 11.8, height: 1.9),
                ),
              ),
              const SizedBox(height: 12),
              GradientButton(
                label: 'بستن',
                height: 48,
                onPressed: () => Navigator.pop(context),
              ),
            ],
          ),
        ),
      ),
    );
  }

  static IconData _iconFor(String type) {
    switch (type) {
      case 'price':
      case 'price_list':
        return Icons.price_change_outlined;
      case 'invoice':
        return Icons.receipt_long_outlined;
      case 'update':
        return Icons.system_update_alt_rounded;
      case 'warning':
        return Icons.warning_amber_rounded;
      case 'success':
        return Icons.check_circle_outline_rounded;
      default:
        return Icons.campaign_outlined;
    }
  }

  static Color _colorFor(String type) {
    switch (type) {
      case 'price':
      case 'price_list':
        return AppColors.gold;
      case 'invoice':
        return AppColors.blue300;
      case 'update':
        return AppColors.cyan;
      case 'warning':
        return AppColors.warning;
      case 'success':
        return AppColors.success;
      default:
        return AppColors.blue300;
    }
  }
}

class _NotificationCard extends StatelessWidget {
  const _NotificationCard({super.key, required this.item, required this.onTap});
  final AppNotification item;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final color = _NotificationsScreenState._colorFor(item.type);
    return GlassCard(
      onTap: onTap,
      padding: const EdgeInsets.all(12),
      radius: 18,
      borderColor: item.isRead
          ? AppColors.border
          : color.withValues(alpha: 0.36),
      color: item.isRead
          ? AppColors.surface.withValues(alpha: 0.72)
          : color.withValues(alpha: 0.07),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Stack(
            clipBehavior: Clip.none,
            children: [
              IconBadge(
                icon: _NotificationsScreenState._iconFor(item.type),
                color: color,
                size: 40,
              ),
              if (!item.isRead)
                Positioned(
                  top: -2,
                  right: -2,
                  child: Container(
                    width: 10,
                    height: 10,
                    decoration: BoxDecoration(
                      color: AppColors.gold,
                      shape: BoxShape.circle,
                      border: Border.all(color: AppColors.navy900, width: 1.5),
                    ),
                  ),
                ),
            ],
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
                        item.title.trim().isEmpty ? 'اعلان' : item.title.trim(),
                        style: Theme.of(context).textTheme.titleSmall?.copyWith(
                          fontSize: 12.3,
                          height: 1.55,
                          fontWeight: item.isRead
                              ? FontWeight.w600
                              : FontWeight.w800,
                          color: item.isRead
                              ? AppColors.silver
                              : AppColors.white,
                        ),
                      ),
                    ),
                    const SizedBox(width: 6),
                    Text(
                      relativeTime(item.createdAt),
                      style: Theme.of(context).textTheme.labelSmall
                          ?.copyWith(fontSize: 10.5, color: AppColors.textLow),
                    ),
                  ],
                ),
                const SizedBox(height: 4),
                Text(
                  item.body.trim(),
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                  style: Theme.of(context).textTheme.bodySmall?.copyWith(
                    fontSize: 10.5,
                    height: 1.65,
                    color: AppColors.textMid,
                  ),
                ),
                if (!item.isRead)
                  Padding(
                    padding: const EdgeInsets.only(top: 5),
                    child: Text(
                      'خوانده نشده • برای مشاهده کامل و ثبت خوانده‌شدن لمس کنید',
                      style: Theme.of(context).textTheme.labelSmall
                          ?.copyWith(fontSize: 10.5, color: color),
                    ),
                  ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}
