import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/api/api_client.dart';
import '../../core/models/models.dart';
import '../../core/providers.dart';
import '../../core/services/update_service.dart';
import '../../core/state/app_state.dart';
import '../../core/theme/app_colors.dart';
import '../../core/utils/formatters.dart';
import '../../widgets/common.dart';
import '../invoices/invoice_editor_screen.dart';
import '../invoices/invoice_preview_screen.dart';
import '../leads/lead_screen.dart';
import '../models/models_screen.dart';
import '../notifications/notifications_screen.dart';
import '../reports/report_issue_sheet.dart';
import '../scan/scan_sheet.dart';
import '../update/update_sheet.dart';
import 'price_source_sheet.dart';

class HomeScreen extends ConsumerWidget {
  const HomeScreen({
    super.key,
    required this.onOpenCatalog,
    required this.onOpenInvoices,
    required this.onOpenMore,
  });

  final VoidCallback onOpenCatalog;
  final VoidCallback onOpenInvoices;
  final VoidCallback onOpenMore;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final state = ref.watch(appControllerProvider);
    final controller = ref.read(appControllerProvider.notifier);
    final update = ref.watch(updateControllerProvider);
    final models = ref.watch(modelManagerProvider);
    final remoteAiEnabled = state.config.models.remoteAi.enabled;
    final user = state.user;
    final activeBrand = state.activeBrand;
    final activeCatalog = state.activeCatalog;
    final hour = DateTime.now().hour;
    final greeting = hour < 12
        ? 'صبح بخیر'
        : hour < 17
        ? 'وقت بخیر'
        : 'شب بخیر';
    final name = (user?.name ?? '').trim();
    final showUpdate = update.hasUpdate && (!update.dismissed || update.forced);
    final recent = state.invoices.take(3).toList(growable: false);

    Future<void> refresh() async {
      try {
        await controller.refreshAll();
      } on ApiException catch (error) {
        if (context.mounted) showAppSnack(context, error.message, error: true);
      } catch (_) {
        if (context.mounted) {
          showAppSnack(
            context,
            'همگام‌سازی ممکن نشد؛ اتصال اینترنت را بررسی کنید.',
            error: true,
          );
        }
      }
    }

    return Scaffold(
      backgroundColor: Colors.transparent,
      body: AppBackground(
        child: RefreshIndicator(
          color: AppColors.blue400,
          backgroundColor: AppColors.navy800,
          onRefresh: refresh,
          child: ListView(
            physics: const AlwaysScrollableScrollPhysics(),
            padding: const EdgeInsets.only(bottom: 118),
            children: [
              Center(
                child: ConstrainedBox(
                  constraints: const BoxConstraints(maxWidth: 700),
                  child: Padding(
                    padding: const EdgeInsets.symmetric(horizontal: 18),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        const SizedBox(height: 8),
                        // ---------- Header ----------
                        Row(
                          children: [
                            const AppLogo(size: 44),
                            const SizedBox(width: 10),
                            Expanded(
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  Text(
                                    name.isEmpty
                                        ? '$greeting 👋'
                                        : '$greeting، $name',
                                    maxLines: 1,
                                    overflow: TextOverflow.ellipsis,
                                    style: Theme.of(context)
                                        .textTheme
                                        .titleLarge
                                        ?.copyWith(fontSize: 15.5),
                                  ),
                                  const SizedBox(height: 2),
                                  Text(
                                    '${formatJalali(DateTime.now())} • ${faDigits(normalizeDigits(user?.mobile ?? ''))}',
                                    textDirection: TextDirection.rtl,
                                    style: Theme.of(context)
                                        .textTheme
                                        .labelSmall
                                        ?.copyWith(
                                          color: AppColors.textMid,
                                          fontSize: 10.5,
                                        ),
                                  ),
                                ],
                              ),
                            ),
                            ReportIssueAction(page: '/home'),
                            Stack(
                              clipBehavior: Clip.none,
                              children: [
                                IconButton(
                                  key: const Key('home-notifications'),
                                  tooltip: 'اعلان‌ها',
                                  onPressed: () => Navigator.of(context).push(
                                    MaterialPageRoute<void>(
                                      builder: (_) =>
                                          const NotificationsScreen(),
                                    ),
                                  ),
                                  style: IconButton.styleFrom(
                                    backgroundColor: AppColors.surface
                                        .withValues(alpha: 0.8),
                                    side: const BorderSide(
                                      color: AppColors.border,
                                    ),
                                  ),
                                  icon: const Icon(
                                    Icons.notifications_none_rounded,
                                    color: AppColors.silverBright,
                                  ),
                                ),
                                if (state.unreadNotifications > 0)
                                  Positioned(
                                    top: -3,
                                    right: -3,
                                    child: Container(
                                      constraints: const BoxConstraints(
                                        minWidth: 19,
                                        minHeight: 19,
                                      ),
                                      padding: const EdgeInsets.symmetric(
                                        horizontal: 4,
                                      ),
                                      alignment: Alignment.center,
                                      decoration: BoxDecoration(
                                        color: AppColors.gold,
                                        shape: BoxShape.circle,
                                        border: Border.all(
                                          color: AppColors.navy900,
                                          width: 2,
                                        ),
                                      ),
                                      child: Text(
                                        faDigits(state.unreadNotifications),
                                        style: const TextStyle(
                                          fontSize: 9,
                                          color: AppColors.navy900,
                                          fontWeight: FontWeight.w800,
                                          fontFamily: 'Vazirmatn',
                                        ),
                                      ),
                                    ),
                                  ),
                              ],
                            ),
                          ],
                        ),
                        if (state.offline) ...[
                          const SizedBox(height: 10),
                          OfflineBanner(onRetry: refresh),
                        ],
                        if (state.errorMessage != null && !state.offline) ...[
                          const SizedBox(height: 10),
                          InlineError(
                            message: state.errorMessage!,
                            onRetry: refresh,
                          ),
                        ],
                        if (showUpdate) ...[
                          const SizedBox(height: 12),
                          _UpdateBanner(update: update, forced: update.forced),
                        ],
                        if (!models.loading &&
                            !models.ocrReady &&
                            remoteAiEnabled) ...[
                          const SizedBox(height: 10),
                          const InfoBanner(
                            message: 'مدل OCR محلی نصب نیست؛ اسکن تصویر مستقیماً با هوش مصنوعی آنلاین پردازش می‌شود و نتیجه برای بازبینی نمایش داده می‌شود.',
                            icon: Icons.cloud_outlined,
                            color: AppColors.info,
                          ),
                        ],
                        if (!models.loading &&
                            !models.ocrReady &&
                            !remoteAiEnabled) ...[
                          const SizedBox(height: 10),
                          InfoBanner(
                            message: 'برای اسکن عکس و PDF تصویری، مدل OCR فارسی را نصب کنید؛ حجم مدل حدود ۳ مگابایت است.',
                            icon: Icons.download_for_offline_outlined,
                            color: AppColors.gold,
                            actionLabel: 'نصب مدل',
                            onAction: () => Navigator.of(context).push(
                              MaterialPageRoute<void>(
                                builder: (_) => const ModelsScreen(),
                              ),
                            ),
                          ),
                        ],
                        const SizedBox(height: 16),
                        // ---------- Hero ----------
                        _HeroCard(
                          brandName: activeBrand?.name ?? 'آذین نیو پایپ ایران',
                          onScan: () => showScanSheet(context, ref),
                          onManual: () => _openNewInvoice(context, ref),
                          onCatalog: onOpenCatalog,
                        ),
                        const SizedBox(height: 18),
                        // ---------- Brands ----------
                        SectionTitle(
                          title: 'برندها و لیست‌های قیمت',
                          subtitle: 'برای مشاهده قیمت‌نامه، برند موردنظر را انتخاب کنید.',
                          actionLabel: 'همه',
                          action: onOpenCatalog,
                        ),
                        if (state.brands.isEmpty)
                          const SkeletonBox(height: 96, radius: 20)
                        else
                          SizedBox(
                            height: 103,
                            child: ListView.separated(
                              key: const Key('home-brand-strip'),
                              scrollDirection: Axis.horizontal,
                              itemCount: state.brands.length,
                              separatorBuilder: (_, __) =>
                                  const SizedBox(width: 9),
                              itemBuilder: (context, index) {
                                final brand = state.brands[index];
                                return _BrandStripCard(
                                  key: Key('home-brand-${brand.slug}'),
                                  brand: brand,
                                  selected: brand.slug == state.selectedBrand,
                                  onTap: () async {
                                    try {
                                      await controller.selectBrand(brand.slug);
                                    } catch (_) {
                                      if (context.mounted) {
                                        showAppSnack(
                                          context,
                                          'دریافت اطلاعات این برند ممکن نشد.',
                                          error: true,
                                        );
                                      }
                                    }
                                  },
                                );
                              },
                            ),
                          ),
                        const SizedBox(height: 18),
                        // ---------- Quick actions ----------
                        SectionTitle(
                          title: 'دسترسی سریع',
                          subtitle: 'ابزارهای اصلی برای ساخت پیش‌فاکتور',
                        ),
                        Row(
                          children: [
                            Expanded(
                              child: _QuickAction(
                                icon: Icons.document_scanner_outlined,
                                label: 'اسکن سند',
                                tint: AppColors.blue400,
                                onTap: () => showScanSheet(context, ref),
                              ),
                            ),
                            const SizedBox(width: 9),
                            Expanded(
                              child: _QuickAction(
                                icon: Icons.edit_note_rounded,
                                label: 'ثبت دستی',
                                tint: AppColors.cyan,
                                onTap: () => _openNewInvoice(context, ref),
                              ),
                            ),
                            const SizedBox(width: 9),
                            Expanded(
                              child: _QuickAction(
                                icon: Icons.support_agent_rounded,
                                label: 'دریافت لیست',
                                tint: AppColors.gold,
                                onTap: () => Navigator.of(context).push(
                                  MaterialPageRoute<void>(
                                    builder: (_) => const LeadScreen(),
                                  ),
                                ),
                              ),
                            ),
                            const SizedBox(width: 9),
                            Expanded(
                              child: _QuickAction(
                                icon: Icons.memory_rounded,
                                label: 'مدل‌ها',
                                tint: AppColors.violet,
                                onTap: () => Navigator.of(context).push(
                                  MaterialPageRoute<void>(
                                    builder: (_) => const ModelsScreen(),
                                  ),
                                ),
                              ),
                            ),
                          ],
                        ),
                        const SizedBox(height: 18),
                        // ---------- Stats ----------
                        Row(
                          children: [
                            Expanded(
                              child: StatTile(
                                icon: Icons.receipt_long_outlined,
                                label: 'پیش‌فاکتور صادرشده',
                                value: faDigits(state.issuedInvoiceCount),
                                color: AppColors.blue400,
                                onTap: onOpenInvoices,
                              ),
                            ),
                            const SizedBox(width: 9),
                            Expanded(
                              child: StatTile(
                                icon: Icons.payments_outlined,
                                label: 'جمع مبالغ (تومان)',
                                value: formatCompactToman(
                                  state.totalInvoiceValue,
                                ),
                                color: AppColors.gold,
                                onTap: onOpenInvoices,
                              ),
                            ),
                            const SizedBox(width: 9),
                            Expanded(
                              child: StatTile(
                                icon: Icons.inventory_2_outlined,
                                label: 'اقلام کاتالوگ',
                                value:
                                    activeCatalog == null ||
                                        activeCatalog.isEmpty
                                    ? '—'
                                    : faDigits(activeCatalog.variantCount),
                                color: AppColors.cyan,
                                onTap: onOpenCatalog,
                              ),
                            ),
                          ],
                        ),
                        const SizedBox(height: 18),
                        // ---------- Price list ----------
                        SectionTitle(
                          title: 'لیست قیمت فعال',
                          subtitle: 'مبنای قیمت‌گذاری پیش‌فاکتورهای این برند',
                        ),
                        _PriceListCard(
                          brand: activeBrand,
                          catalog: activeCatalog,
                          onOpenCatalog: onOpenCatalog,
                          onRequestLead: () => Navigator.of(context).push(
                            MaterialPageRoute<void>(
                              builder: (_) =>
                                  LeadScreen(initialBrand: activeBrand),
                            ),
                          ),
                        ),
                        const SizedBox(height: 18),
                        // ---------- Recent invoices ----------
                        SectionTitle(
                          title: 'آخرین پیش‌فاکتورها',
                          actionLabel: 'مشاهده همه',
                          action: onOpenInvoices,
                        ),
                        if (state.refreshing && state.invoices.isEmpty)
                          const Column(
                            children: [
                              SkeletonBox(height: 76, radius: 18),
                              SizedBox(height: 9),
                              SkeletonBox(height: 76, radius: 18),
                            ],
                          )
                        else if (recent.isEmpty)
                          GlassCard(
                            padding: const EdgeInsets.symmetric(vertical: 8),
                            child: EmptyState(
                              icon: Icons.receipt_long_outlined,
                              title: 'هنوز پیش‌فاکتوری نساخته‌اید',
                              message: 'از کاتالوگ یا اسکن سند شروع کنید؛ اقلام و مبالغ به‌صورت خودکار محاسبه می‌شوند.',
                              actionLabel: 'ساخت پیش‌فاکتور جدید',
                              onAction: () => _openNewInvoice(context, ref),
                              compact: true,
                            ),
                          )
                        else
                          ...recent.map(
                            (invoice) => Padding(
                              padding: const EdgeInsets.only(bottom: 9),
                              child: InvoiceListCard(
                                invoice: invoice,
                                onTap: () => _openInvoice(context, invoice),
                              ),
                            ),
                          ),
                        const SizedBox(height: 8),
                        _LeadCta(
                          onTap: () => Navigator.of(context).push(
                            MaterialPageRoute<void>(
                              builder: (_) => const LeadScreen(),
                            ),
                          ),
                        ),
                        const SizedBox(height: 16),
                        Center(
                          child: Text(
                            state.lastSync == null
                                ? 'آمادهٔ کار در حالت آفلاین'
                                : 'آخرین همگام‌سازی: ${relativeTime(state.lastSync)}',
                            style: Theme.of(context).textTheme.labelSmall
                                ?.copyWith(
                                  color: AppColors.textLow,
                                  fontSize: 10,
                                ),
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  void _openNewInvoice(BuildContext context, WidgetRef ref) {
    final state = ref.read(appControllerProvider);
    final brand = state.activeBrand;
    final catalog = state.activeCatalog;
    final draft = InvoiceDraft(
      brandId: (brand?.slug.isNotEmpty ?? false)
          ? brand!.slug
          : state.selectedBrand,
      brandName: brand?.name ?? '',
      priceListVersion: catalog?.version ?? '',
      validUntil: DateTime.now().add(const Duration(days: 15)),
    );
    Navigator.of(context).push(
      MaterialPageRoute<void>(
        builder: (_) => InvoiceEditorScreen(initialDraft: draft),
      ),
    );
  }

  void _openInvoice(BuildContext context, Invoice invoice) {
    if (invoice.isDraft || invoice.id <= 0) {
      Navigator.of(context).push(
        MaterialPageRoute<void>(
          builder: (_) => InvoiceEditorScreen(
            initialDraft: InvoiceDraft.fromInvoice(invoice),
          ),
        ),
      );
    } else {
      Navigator.of(context).push(
        MaterialPageRoute<void>(
          builder: (_) => InvoicePreviewScreen(invoice: invoice),
        ),
      );
    }
  }
}

class _UpdateBanner extends ConsumerWidget {
  const _UpdateBanner({required this.update, required this.forced});
  final UpdateUiState update;
  final bool forced;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final latest = update.status?.latest;
    if (latest == null) return const SizedBox.shrink();
    return GlassCard(
      borderColor: AppColors.gold.withValues(alpha: 0.38),
      gradient: const LinearGradient(
        colors: [Color(0xFF2A2314), Color(0xFF151B2B)],
        begin: Alignment.topRight,
        end: Alignment.bottomLeft,
      ),
      padding: const EdgeInsets.all(13),
      onTap: () => showUpdateSheet(context, ref),
      child: Row(
        children: [
          const IconBadge(
            icon: Icons.system_update_alt_rounded,
            color: AppColors.gold,
            size: 42,
          ),
          const SizedBox(width: 11),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  forced
                      ? 'به‌روزرسانی الزامی است'
                      : 'نسخه جدید ${faDigits(latest.version)} آماده است',
                  style: Theme.of(context).textTheme.titleSmall?.copyWith(
                    color: AppColors.goldText,
                    fontWeight: FontWeight.w700,
                    fontSize: 12.8,
                  ),
                ),
                const SizedBox(height: 2),
                Text(
                  forced ? 'برای ادامه استفاده، لطفاً نسخه جدید را نصب کنید.' : 'تغییرات نسخه جدید را ببینید و اپلیکیشن را به‌روزرسانی کنید.',
                  style: Theme.of(context).textTheme.bodySmall
                      ?.copyWith(fontSize: 10.8, color: AppColors.silver),
                ),
              ],
            ),
          ),
          const SizedBox(width: 6),
          const Icon(Icons.arrow_back_rounded, color: AppColors.gold, size: 20),
        ],
      ),
    );
  }
}

class _HeroCard extends StatelessWidget {
  const _HeroCard({
    required this.brandName,
    required this.onScan,
    required this.onManual,
    required this.onCatalog,
  });
  final String brandName;
  final VoidCallback onScan;
  final VoidCallback onManual;
  final VoidCallback onCatalog;

  @override
  Widget build(BuildContext context) {
    return Container(
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(26),
        gradient: const LinearGradient(
          begin: Alignment.topRight,
          end: Alignment.bottomLeft,
          colors: [Color(0xFF123D84), Color(0xFF0D2B5C), Color(0xFF0A1A36)],
        ),
        border: Border.all(color: const Color(0x3D72B6FF)),
        boxShadow: [
          BoxShadow(
            color: AppColors.blue600.withValues(alpha: 0.26),
            blurRadius: 26,
            offset: const Offset(0, 12),
          ),
        ],
      ),
      child: ClipRRect(
        borderRadius: BorderRadius.circular(26),
        child: Stack(
          children: [
            Positioned(
              left: -40,
              bottom: -70,
              child: Container(
                width: 190,
                height: 190,
                decoration: BoxDecoration(
                  shape: BoxShape.circle,
                  gradient: RadialGradient(
                    colors: [
                      AppColors.gold.withValues(alpha: 0.22),
                      Colors.transparent,
                    ],
                  ),
                ),
              ),
            ),
            Positioned(
              left: 16,
              top: 14,
              child: Icon(
                Icons.receipt_long_rounded,
                size: 124,
                color: Colors.white.withValues(alpha: 0.045),
              ),
            ),
            Padding(
              padding: const EdgeInsets.fromLTRB(18, 18, 18, 17),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    children: [
                      Container(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 9,
                          vertical: 4,
                        ),
                        decoration: BoxDecoration(
                          color: Colors.white.withValues(alpha: 0.1),
                          borderRadius: BorderRadius.circular(8),
                          border: Border.all(
                            color: Colors.white.withValues(alpha: 0.14),
                            width: 0.7,
                          ),
                        ),
                        child: Row(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            const Icon(
                              Icons.auto_awesome_rounded,
                              color: AppColors.goldText,
                              size: 12,
                            ),
                            const SizedBox(width: 4),
                            Text(
                              'هوشمند • سریع • دقیق',
                              style: Theme.of(context).textTheme.labelSmall
                                  ?.copyWith(
                                    color: AppColors.goldText,
                                    fontSize: 9.8,
                                    fontWeight: FontWeight.w600,
                                  ),
                            ),
                          ],
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 12),
                  Text(
                    'پیش‌فاکتور بعدی را\nهوشمندانه بسازید',
                    style: Theme.of(context).textTheme.headlineMedium?.copyWith(
                      fontSize: 23,
                      height: 1.45,
                      fontWeight: FontWeight.w800,
                      color: Colors.white,
                    ),
                  ),
                  const SizedBox(height: 6),
                  Text(
                    'از عکس، گالری یا PDF؛ متن با OCR داخلی استخراج و با لیست قیمت $brandName تطبیق داده می‌شود.',
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                    style: Theme.of(context).textTheme.bodySmall?.copyWith(
                      color: const Color(0xFFD3E3FA),
                      fontSize: 11.2,
                      height: 1.65,
                    ),
                  ),
                  const SizedBox(height: 15),
                  GradientButton(
                    key: const Key('home-scan-cta'),
                    label: 'اسکن و ساخت پیش‌فاکتور',
                    icon: Icons.document_scanner_outlined,
                    onPressed: onScan,
                    gradient: const LinearGradient(
                      colors: [Color(0xFFFFC45C), Color(0xFFD08F2D)],
                    ),
                    foreground: const Color(0xFF1A1305),
                    height: 50,
                    radius: 15,
                  ),
                  const SizedBox(height: 10),
                  Row(
                    children: [
                      Expanded(
                        child: _HeroMiniAction(
                          icon: Icons.edit_note_rounded,
                          label: 'ثبت دستی',
                          onTap: onManual,
                        ),
                      ),
                      const SizedBox(width: 9),
                      Expanded(
                        child: _HeroMiniAction(
                          icon: Icons.menu_book_outlined,
                          label: 'مشاهده قیمت‌نامه',
                          onTap: onCatalog,
                        ),
                      ),
                    ],
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _HeroMiniAction extends StatelessWidget {
  const _HeroMiniAction({
    required this.icon,
    required this.label,
    required this.onTap,
  });
  final IconData icon;
  final String label;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return Material(
      color: Colors.white.withValues(alpha: 0.08),
      borderRadius: BorderRadius.circular(13),
      child: InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(13),
        child: Container(
          height: 42,
          padding: const EdgeInsets.symmetric(horizontal: 9),
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(13),
            border: Border.all(
              color: Colors.white.withValues(alpha: 0.12),
              width: 0.7,
            ),
          ),
          child: Row(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              Icon(icon, size: 17, color: const Color(0xFFE3EEFF)),
              const SizedBox(width: 6),
              Flexible(
                child: Text(
                  label,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(
                    fontFamily: 'Vazirmatn',
                    color: Colors.white,
                    fontSize: 11.6,
                    fontWeight: FontWeight.w600,
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _BrandStripCard extends StatelessWidget {
  const _BrandStripCard({
    super.key,
    required this.brand,
    required this.selected,
    required this.onTap,
  });
  final Brand brand;
  final bool selected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final tint = colorFromHex(brand.colorHex);
    return SizedBox(
      width: 208,
      child: GlassCard(
        onTap: onTap,
        padding: const EdgeInsets.all(11),
        radius: 19,
        borderColor: selected ? tint.withValues(alpha: 0.75) : AppColors.border,
        gradient: selected
            ? LinearGradient(
                colors: [
                  tint.withValues(alpha: 0.2),
                  AppColors.surface.withValues(alpha: 0.94),
                ],
                begin: Alignment.topRight,
                end: Alignment.bottomLeft,
              )
            : null,
        child: Row(
          children: [
            BrandAvatar(name: brand.name, colorHex: brand.colorHex, size: 42),
            const SizedBox(width: 9),
            Expanded(
              child: Column(
                mainAxisAlignment: MainAxisAlignment.center,
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    brand.name,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: Theme.of(context).textTheme.titleSmall
                        ?.copyWith(fontSize: 12.2, fontWeight: FontWeight.w700),
                  ),
                  const SizedBox(height: 3),
                  Row(
                    children: [
                      Icon(
                        brand.hasPriceList
                            ? Icons.verified_rounded
                            : Icons.hourglass_empty_rounded,
                        size: 12,
                        color: brand.hasPriceList
                            ? AppColors.success
                            : AppColors.warning,
                      ),
                      const SizedBox(width: 3),
                      Expanded(
                        child: Text(
                          brand.hasPriceList
                              ? '${faDigits(brand.catalog.variantCount)} قلم • ${faDigits(brand.catalog.version)}'
                              : 'لیست رسمی در دسترس نیست',
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: Theme.of(context).textTheme.labelSmall
                              ?.copyWith(
                                color: brand.hasPriceList
                                    ? AppColors.textMid
                                    : AppColors.warning,
                                fontSize: 9.8,
                              ),
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 3),
                  Text(
                    brand.tagline.isEmpty ? brand.nameEn : brand.tagline,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: Theme.of(context).textTheme.labelSmall
                        ?.copyWith(color: AppColors.textLow, fontSize: 8.8),
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _QuickAction extends StatelessWidget {
  const _QuickAction({
    required this.icon,
    required this.label,
    required this.tint,
    required this.onTap,
  });
  final IconData icon;
  final String label;
  final Color tint;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return GlassCard(
      onTap: onTap,
      padding: const EdgeInsets.symmetric(vertical: 12, horizontal: 3),
      radius: 17,
      child: Column(
        children: [
          Container(
            width: 40,
            height: 40,
            decoration: BoxDecoration(
              color: tint.withValues(alpha: 0.12),
              borderRadius: BorderRadius.circular(13),
              border: Border.all(
                color: tint.withValues(alpha: 0.22),
                width: 0.8,
              ),
            ),
            child: Icon(icon, size: 20, color: tint),
          ),
          const SizedBox(height: 7),
          Text(
            label,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            textAlign: TextAlign.center,
            style: Theme.of(context).textTheme.labelSmall?.copyWith(
              fontSize: 10.1,
              color: AppColors.silverBright,
              fontWeight: FontWeight.w600,
            ),
          ),
        ],
      ),
    );
  }
}

class _PriceListCard extends StatelessWidget {
  const _PriceListCard({
    required this.brand,
    required this.catalog,
    required this.onOpenCatalog,
    required this.onRequestLead,
  });
  final Brand? brand;
  final Catalog? catalog;
  final VoidCallback onOpenCatalog;
  final VoidCallback onRequestLead;

  @override
  Widget build(BuildContext context) {
    final hasData = catalog != null && !catalog!.isEmpty;
    if (!hasData) {
      return GlassCard(
        padding: const EdgeInsets.all(15),
        borderColor: AppColors.warning.withValues(alpha: 0.28),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Row(
              children: [
                const IconBadge(
                  icon: Icons.hourglass_empty_rounded,
                  color: AppColors.warning,
                  size: 40,
                ),
                const SizedBox(width: 10),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        brand?.name ?? 'لیست قیمت رسمی',
                        style: Theme.of(context).textTheme.titleSmall
                            ?.copyWith(fontSize: 13),
                      ),
                      const SizedBox(height: 2),
                      Text(
                        'برای این برند هنوز لیست قیمت رسمی تأییدشده‌ای در سامانه منتشر نشده است.',
                        style: Theme.of(context).textTheme.bodySmall
                            ?.copyWith(fontSize: 10.8, height: 1.55),
                      ),
                    ],
                  ),
                ),
              ],
            ),
            const SizedBox(height: 11),
            SoftButton(
              label: 'دریافت لیست قیمت و مشاوره',
              icon: Icons.support_agent_rounded,
              color: AppColors.gold,
              onPressed: onRequestLead,
              height: 44,
            ),
          ],
        ),
      );
    }
    final c = catalog!;
    return GlassCard(
      padding: const EdgeInsets.all(15),
      borderColor: AppColors.blue500.withValues(alpha: 0.28),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              IconBadge(
                icon: Icons.verified_rounded,
                color: colorFromHex(brand?.colorHex ?? '#2D8CFF'),
                size: 40,
              ),
              const SizedBox(width: 10),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      c.title.isEmpty ? (brand?.name ?? 'لیست قیمت') : c.title,
                      style: Theme.of(context).textTheme.titleSmall
                          ?.copyWith(fontSize: 13),
                    ),
                    const SizedBox(height: 3),
                    Text(
                      '${c.listNo.trim().isEmpty ? 'بدون شماره لیست' : 'لیست ${c.listNo}'} • تاریخ ${faDigits(c.sourceDate)} • ${faDigits(c.variantCount)} قلم',
                      style: Theme.of(context).textTheme.labelSmall?.copyWith(
                        color: AppColors.textMid,
                        fontSize: 10.2,
                        height: 1.5,
                      ),
                    ),
                  ],
                ),
              ),
              StatusBadge(
                label: 'تأییدشده',
                tone: BadgeTone.success,
                icon: Icons.check_rounded,
              ),
            ],
          ),
          const SizedBox(height: 10),
          Row(
            children: [
              Expanded(
                child: _MiniMetric(
                  value: faDigits(c.categories.length),
                  label: 'دسته‌بندی',
                  color: AppColors.blue300,
                ),
              ),
              const SizedBox(width: 8),
              Expanded(
                child: _MiniMetric(
                  value: faDigits(c.pricedCellCount),
                  label: 'قیمت ثبت‌شده',
                  color: AppColors.cyan,
                ),
              ),
              const SizedBox(width: 8),
              Expanded(
                child: _MiniMetric(
                  value: c.currencyLabel.isEmpty ? 'تومان' : c.currencyLabel,
                  label: 'واحد پول',
                  color: AppColors.gold,
                ),
              ),
            ],
          ),
          const SizedBox(height: 12),
          Row(
            children: [
              Expanded(
                child: GradientButton(
                  label: 'مشاهده قیمت‌نامه',
                  icon: Icons.menu_book_rounded,
                  height: 44,
                  radius: 13,
                  onPressed: onOpenCatalog,
                ),
              ),
              const SizedBox(width: 8),
              SoftButton(
                label: 'منبع',
                icon: Icons.link_rounded,
                expand: false,
                height: 44,
                onPressed: () => showPriceSourceSheet(context, c),
              ),
            ],
          ),
        ],
      ),
    );
  }
}

class _MiniMetric extends StatelessWidget {
  const _MiniMetric({
    required this.value,
    required this.label,
    required this.color,
  });
  final String value;
  final String label;
  final Color color;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(vertical: 8, horizontal: 6),
      decoration: BoxDecoration(
        color: Colors.white.withValues(alpha: 0.035),
        borderRadius: BorderRadius.circular(11),
        border: Border.all(color: AppColors.border, width: 0.7),
      ),
      child: Column(
        children: [
          Text(
            value,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: Theme.of(context).textTheme.titleSmall?.copyWith(
              color: color,
              fontWeight: FontWeight.w800,
              fontSize: 13,
            ),
          ),
          const SizedBox(height: 1),
          Text(
            label,
            style: Theme.of(context).textTheme.labelSmall
                ?.copyWith(fontSize: 9.1, color: AppColors.textLow),
          ),
        ],
      ),
    );
  }
}

class _LeadCta extends StatelessWidget {
  const _LeadCta({required this.onTap});
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return GlassCard(
      onTap: onTap,
      borderColor: AppColors.gold.withValues(alpha: 0.22),
      padding: const EdgeInsets.all(14),
      child: Row(
        children: [
          const IconBadge(
            icon: Icons.support_agent_rounded,
            color: AppColors.gold,
            size: 44,
          ),
          const SizedBox(width: 11),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  'دریافت لیست قیمت و مشاوره',
                  style: Theme.of(context).textTheme.titleSmall
                      ?.copyWith(fontSize: 13),
                ),
                const SizedBox(height: 3),
                Text(
                  'شماره خود را ثبت کنید؛ کارشناسان فروش برای ارسال لیست رسمی با شما تماس می‌گیرند.',
                  style: Theme.of(context).textTheme.bodySmall
                      ?.copyWith(fontSize: 10.5, height: 1.6),
                ),
              ],
            ),
          ),
          const SizedBox(width: 8),
          const Icon(Icons.arrow_back_rounded, color: AppColors.gold, size: 20),
        ],
      ),
    );
  }
}

class InvoiceListCard extends StatelessWidget {
  const InvoiceListCard({
    super.key,
    required this.invoice,
    required this.onTap,
    this.onPdf,
    this.onDelete,
  });
  final Invoice invoice;
  final VoidCallback onTap;
  final VoidCallback? onPdf;
  final VoidCallback? onDelete;

  @override
  Widget build(BuildContext context) {
    final tone = invoice.isDraft ? BadgeTone.warning : BadgeTone.success;
    final label = invoice.isDraft ? 'پیش‌نویس' : 'صادرشده';
    return GlassCard(
      onTap: onTap,
      padding: const EdgeInsets.all(13),
      radius: 18,
      child: Row(
        children: [
          Container(
            width: 44,
            height: 48,
            decoration: BoxDecoration(
              gradient: LinearGradient(
                begin: Alignment.topRight,
                end: Alignment.bottomLeft,
                colors: invoice.isDraft
                    ? [const Color(0xFF4A3C1F), const Color(0xFF2A2418)]
                    : [const Color(0xFF173B70), const Color(0xFF102746)],
              ),
              borderRadius: BorderRadius.circular(13),
              border: Border.all(
                color: Colors.white.withValues(alpha: 0.12),
                width: 0.7,
              ),
            ),
            child: Icon(
              invoice.isDraft
                  ? Icons.edit_document
                  : Icons.receipt_long_rounded,
              color: invoice.isDraft ? AppColors.goldText : AppColors.blue300,
              size: 22,
            ),
          ),
          const SizedBox(width: 11),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    Flexible(
                      child: Text(
                        invoice.number.trim().isEmpty
                            ? 'پیش‌فاکتور ${faDigits(invoice.id > 0 ? invoice.id : 0)}'
                            : invoice.number,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        textDirection: TextDirection.ltr,
                        style: Theme.of(context).textTheme.titleSmall
                            ?.copyWith(fontSize: 12.6, letterSpacing: 0.3),
                      ),
                    ),
                    const SizedBox(width: 7),
                    StatusBadge(label: label, tone: tone),
                  ],
                ),
                const SizedBox(height: 4),
                Text(
                  invoice.customer.name.trim().isEmpty
                      ? 'خریدار: بدون نام'
                      : 'خریدار: ${invoice.customer.name.trim()}',
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: Theme.of(context).textTheme.bodySmall
                      ?.copyWith(fontSize: 10.8),
                ),
                const SizedBox(height: 3),
                Row(
                  children: [
                    Text(
                      '${faDigits(invoice.items.length)} قلم',
                      style: Theme.of(context).textTheme.labelSmall
                          ?.copyWith(color: AppColors.textLow, fontSize: 9.7),
                    ),
                    const SizedBox(width: 8),
                    Container(
                      width: 3,
                      height: 3,
                      decoration: const BoxDecoration(
                        color: AppColors.textLow,
                        shape: BoxShape.circle,
                      ),
                    ),
                    const SizedBox(width: 8),
                    Flexible(
                      child: Text(
                        invoice.createdAt == null
                            ? 'بدون تاریخ'
                            : formatJalali(invoice.createdAt),
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: Theme.of(context).textTheme.labelSmall
                            ?.copyWith(color: AppColors.textLow, fontSize: 9.7),
                      ),
                    ),
                  ],
                ),
              ],
            ),
          ),
          const SizedBox(width: 8),
          Column(
            crossAxisAlignment: CrossAxisAlignment.end,
            children: [
              Text(
                formatNumber(invoice.total),
                style: Theme.of(context).textTheme.titleSmall?.copyWith(
                  color: AppColors.goldText,
                  fontWeight: FontWeight.w800,
                  fontSize: 12.8,
                ),
              ),
              const SizedBox(height: 1),
              Text(
                'تومان',
                style: Theme.of(context).textTheme.labelSmall
                    ?.copyWith(color: AppColors.textLow, fontSize: 9.2),
              ),
            ],
          ),
        ],
      ),
    );
  }
}
