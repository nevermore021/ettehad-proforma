import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/models/models.dart';
import '../../core/providers.dart';
import '../../core/theme/app_colors.dart';
import '../../core/utils/formatters.dart';
import '../../widgets/common.dart';
import '../home/home_screen.dart' show InvoiceListCard;
import '../reports/report_issue_sheet.dart';
import 'invoice_editor_screen.dart';
import 'invoice_preview_screen.dart';

class InvoicesScreen extends ConsumerStatefulWidget {
  const InvoicesScreen({super.key});

  @override
  ConsumerState<InvoicesScreen> createState() => _InvoicesScreenState();
}

class _InvoicesScreenState extends ConsumerState<InvoicesScreen> {
  final _searchController = TextEditingController();
  String _filter = 'all';
  String _query = '';

  @override
  void dispose() {
    _searchController.dispose();
    super.dispose();
  }

  Future<void> _refresh() async {
    try {
      final controller = ref.read(appControllerProvider.notifier);
      // Send documents queued offline first, then reload the list so the
      // freshly accepted ones appear.
      await controller.syncPendingInvoices();
      await controller.refreshInvoices();
    } catch (_) {
      if (mounted)
        showAppSnack(
          context,
          'دریافت فهرست پیش‌فاکتورها ممکن نشد.',
          error: true,
        );
    }
  }

  Future<void> _newInvoice() async {
    final state = ref.read(appControllerProvider);
    final brand = state.activeBrand;
    final catalog = state.activeCatalog;
    final draft = InvoiceDraft(
      brandId: brand?.slug ?? state.selectedBrand,
      brandName: brand?.name ?? '',
      priceListVersion: catalog?.version ?? '',
      validUntil: DateTime.now().add(const Duration(days: 15)),
    );
    await Navigator.of(context).push(
      MaterialPageRoute<void>(
        builder: (_) => InvoiceEditorScreen(initialDraft: draft),
      ),
    );
    if (!mounted) return;
    // A newly created invoice updates controller state; refresh quietly.
    _refresh();
  }

  void _open(Invoice invoice) {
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

  @override
  Widget build(BuildContext context) {
    final state = ref.watch(appControllerProvider);
    final query = normalizeSearch(_query);
    final invoices = state.invoices
        .where((invoice) {
          if (_filter == 'issued' && invoice.isDraft) return false;
          if (_filter == 'draft' && !invoice.isDraft) return false;
          if (query.isEmpty) return true;
          final haystack = normalizeSearch(
            '${invoice.number} ${invoice.customer.name} ${invoice.customer.phone} ${invoice.brandName}',
          );
          return haystack.contains(query);
        })
        .toList(growable: false);
    final draftCount = state.invoices.where((i) => i.isDraft).length;
    final issuedCount = state.invoices.where((i) => !i.isDraft).length;

    return Scaffold(
      backgroundColor: Colors.transparent,
      body: AppBackground(
        child: RefreshIndicator(
          color: AppColors.blue400,
          backgroundColor: AppColors.navy800,
          onRefresh: _refresh,
          child: ListView(
            physics: const AlwaysScrollableScrollPhysics(),
            padding: const EdgeInsets.only(bottom: 118),
            children: [
              Center(
                child: ConstrainedBox(
                  constraints: const BoxConstraints(maxWidth: 700),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      ScreenHeader(
                        title: 'پیش‌فاکتورها',
                        subtitle: 'تاریخچه، ویرایش و دریافت مجدد PDF پیش‌فاکتورهای شما',
                        trailing: Row(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            IconButton(
                              key: const Key('invoices-refresh'),
                              tooltip: 'همگام‌سازی',
                              onPressed: state.refreshing ? null : _refresh,
                              style: IconButton.styleFrom(
                                backgroundColor: AppColors.surface.withValues(
                                  alpha: 0.8,
                                ),
                                side: const BorderSide(color: AppColors.border),
                              ),
                              icon: state.refreshing
                                  ? const SizedBox(
                                      width: 18,
                                      height: 18,
                                      child: CircularProgressIndicator(
                                        strokeWidth: 2,
                                        color: AppColors.blue300,
                                      ),
                                    )
                                  : const Icon(
                                      Icons.sync_rounded,
                                      color: AppColors.blue300,
                                    ),
                            ),
                            const ReportIssueAction(page: '/invoices'),
                          ],
                        ),
                      ),
                      Padding(
                        padding: const EdgeInsets.symmetric(horizontal: 18),
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.stretch,
                          children: [
                            if (state.offline) ...[
                              OfflineBanner(onRetry: _refresh),
                              const SizedBox(height: 10),
                            ],
                            if (state.pendingInvoiceCount > 0) ...[
                              PendingInvoicesBanner(
                                count: state.pendingInvoiceCount,
                                syncing: state.syncingPending,
                                onRetry: state.offline ? null : _refresh,
                              ),
                              const SizedBox(height: 10),
                            ],
                            Row(
                              children: [
                                Expanded(
                                  child: _SummaryPill(
                                    icon: Icons.receipt_long_rounded,
                                    label: 'صادرشده',
                                    value: faDigits(issuedCount),
                                    color: AppColors.success,
                                  ),
                                ),
                                const SizedBox(width: 8),
                                Expanded(
                                  child: _SummaryPill(
                                    icon: Icons.edit_document,
                                    label: 'پیش‌نویس',
                                    value: faDigits(draftCount),
                                    color: AppColors.warning,
                                  ),
                                ),
                                const SizedBox(width: 8),
                                Expanded(
                                  child: _SummaryPill(
                                    icon: Icons.payments_outlined,
                                    label: 'جمع کل (تومان)',
                                    value: formatCompactToman(
                                      state.totalInvoiceValue,
                                    ),
                                    color: AppColors.gold,
                                  ),
                                ),
                              ],
                            ),
                            const SizedBox(height: 11),
                            Row(
                              children: [
                                Expanded(
                                  child: TextField(
                                    key: const Key('invoices-search'),
                                    controller: _searchController,
                                    onChanged: (value) =>
                                        setState(() => _query = value),
                                    decoration: InputDecoration(
                                      hintText: 'جست‌وجو بر اساس شماره، خریدار یا برند…',
                                      prefixIcon: const Icon(
                                        Icons.search_rounded,
                                        color: AppColors.textMid,
                                      ),
                                      suffixIcon: _query.isEmpty
                                          ? null
                                          : IconButton(
                                              tooltip: 'پاک کردن',
                                              onPressed: () {
                                                _searchController.clear();
                                                setState(() => _query = '');
                                              },
                                              icon: const Icon(
                                                Icons.close_rounded,
                                                color: AppColors.textMid,
                                              ),
                                            ),
                                    ),
                                  ),
                                ),
                              ],
                            ),
                            const SizedBox(height: 9),
                            Wrap(
                              spacing: 7,
                              runSpacing: 6,
                              crossAxisAlignment: WrapCrossAlignment.center,
                              children: [
                                AppChip(
                                  label:
                                      'همه (${faDigits(state.invoices.length)})',
                                  selected: _filter == 'all',
                                  dense: true,
                                  onTap: () => setState(() => _filter = 'all'),
                                ),
                                AppChip(
                                  label: 'صادرشده (${faDigits(issuedCount)})',
                                  selected: _filter == 'issued',
                                  dense: true,
                                  onTap: () =>
                                      setState(() => _filter = 'issued'),
                                ),
                                AppChip(
                                  label: 'پیش‌نویس (${faDigits(draftCount)})',
                                  selected: _filter == 'draft',
                                  dense: true,
                                  onTap: () =>
                                      setState(() => _filter = 'draft'),
                                ),
                                TextButton.icon(
                                  key: const Key('invoices-new'),
                                  onPressed: _newInvoice,
                                  icon: const Icon(Icons.add_rounded, size: 18),
                                  label: const Text(
                                    'جدید',
                                    style: TextStyle(
                                      fontSize: 11.4,
                                      fontWeight: FontWeight.w700,
                                    ),
                                  ),
                                  style: TextButton.styleFrom(
                                    foregroundColor: AppColors.goldText,
                                    minimumSize: const Size(48, 38),
                                    padding: const EdgeInsets.symmetric(
                                      horizontal: 7,
                                    ),
                                  ),
                                ),
                              ],
                            ),
                            const SizedBox(height: 8),
                            if (state.refreshing && state.invoices.isEmpty)
                              const Column(
                                children: [
                                  SkeletonBox(height: 86, radius: 18),
                                  SizedBox(height: 9),
                                  SkeletonBox(height: 86, radius: 18),
                                  SizedBox(height: 9),
                                  SkeletonBox(height: 86, radius: 18),
                                ],
                              )
                            else if (invoices.isEmpty)
                              GlassCard(
                                padding: const EdgeInsets.symmetric(
                                  vertical: 10,
                                ),
                                child: EmptyState(
                                  icon: query.isNotEmpty
                                      ? Icons.search_off_rounded
                                      : _filter == 'draft'
                                      ? Icons.edit_document
                                      : Icons.receipt_long_outlined,
                                  title: query.isNotEmpty
                                      ? 'پیش‌فاکتوری با این عبارت پیدا نشد'
                                      : _filter == 'draft'
                                      ? 'پیش‌نویس ذخیره‌شده‌ای ندارید'
                                      : _filter == 'issued'
                                      ? 'هنوز پیش‌فاکتوری صادر نکرده‌اید'
                                      : 'هنوز پیش‌فاکتوری نساخته‌اید',
                                  message: query.isNotEmpty
                                      ? 'عبارت دیگری را جست‌وجو کنید یا فیلتر «همه» را انتخاب کنید.'
                                      : 'از قیمت‌نامه یا اسکن سند شروع کنید؛ می‌توانید پیش‌نویس را ذخیره و بعداً تکمیل کنید.',
                                  actionLabel: 'ساخت پیش‌فاکتور جدید',
                                  onAction: _newInvoice,
                                  compact: true,
                                ),
                              )
                            else
                              ...invoices.map(
                                (invoice) => Padding(
                                  padding: const EdgeInsets.only(bottom: 9),
                                  child: InvoiceListCard(
                                    key: ValueKey(
                                      'invoice-${invoice.id}-${invoice.updatedAt?.millisecondsSinceEpoch ?? 0}',
                                    ),
                                    invoice: invoice,
                                    onTap: () => _open(invoice),
                                  ),
                                ),
                              ),
                            if (state.errorMessage != null &&
                                state.invoices.isNotEmpty) ...[
                              const SizedBox(height: 8),
                              InfoBanner(
                                message: state.errorMessage!,
                                icon: Icons.cloud_off_rounded,
                                color: AppColors.warning,
                                actionLabel: 'تلاش دوباره',
                                onAction: _refresh,
                              ),
                            ],
                            const SizedBox(height: 8),
                            InfoBanner(
                              message: 'تغییرات قیمت کاتالوگ روی پیش‌فاکتورهای قبلی اثر ندارد؛ برای قیمت‌های جدید، «کپی و صدور جدید» را از صفحه پیش‌نمایش انتخاب کنید.',
                              icon: Icons.lock_clock_outlined,
                              color: AppColors.info,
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
      ),
    );
  }
}

class _SummaryPill extends StatelessWidget {
  const _SummaryPill({
    required this.icon,
    required this.label,
    required this.value,
    required this.color,
  });
  final IconData icon;
  final String label;
  final String value;
  final Color color;

  @override
  Widget build(BuildContext context) {
    return GlassCard(
      padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 9),
      radius: 15,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Icon(icon, size: 14, color: color),
              const SizedBox(width: 4),
              Expanded(
                child: Text(
                  label,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: Theme.of(context).textTheme.labelSmall
                      ?.copyWith(fontSize: 9.2, color: AppColors.textMid),
                ),
              ),
            ],
          ),
          const SizedBox(height: 4),
          Text(
            value,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: Theme.of(context).textTheme.titleSmall?.copyWith(
              fontSize: 13,
              fontWeight: FontWeight.w800,
              color: color,
            ),
          ),
        ],
      ),
    );
  }
}
