import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:url_launcher/url_launcher.dart';

import '../../core/models/models.dart';
import '../../core/providers.dart';
import '../../core/services/size_engine.dart';
import '../../core/theme/app_colors.dart';
import '../../core/utils/catalog_search.dart';
import '../../core/utils/catalog_utils.dart';
import '../../core/utils/formatters.dart';
import '../../widgets/common.dart';
import '../invoices/invoice_editor_screen.dart';
import '../leads/lead_screen.dart';
import '../reports/report_issue_sheet.dart';
import 'compare_screen.dart';
import 'custom_size_sheet.dart';

class CatalogScreen extends ConsumerStatefulWidget {
  const CatalogScreen({super.key});

  @override
  ConsumerState<CatalogScreen> createState() => _CatalogScreenState();
}

class _CatalogScreenState extends ConsumerState<CatalogScreen> {
  final _searchController = TextEditingController();
  final _sizeController = TextEditingController();
  String _query = '';
  String _categoryId = 'all';
  String _sizeFilter = '';
  String _sort = 'relevance';

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      final state = ref.read(appControllerProvider);
      if (state.selectedBrand.isNotEmpty) {
        ref
            .read(appControllerProvider.notifier)
            .ensureCatalog(state.selectedBrand);
      }
    });
  }

  @override
  void dispose() {
    _searchController.dispose();
    _sizeController.dispose();
    super.dispose();
  }

  Future<void> _refresh() async {
    final state = ref.read(appControllerProvider);
    try {
      await ref
          .read(appControllerProvider.notifier)
          .ensureCatalog(state.selectedBrand, force: true);
    } catch (_) {
      if (mounted)
        showAppSnack(
          context,
          'دریافت لیست قیمت ممکن نشد؛ اتصال اینترنت را بررسی کنید.',
          error: true,
        );
    }
  }

  @override
  Widget build(BuildContext context) {
    final state = ref.watch(appControllerProvider);
    final controller = ref.read(appControllerProvider.notifier);
    final brands = state.brands;
    final brand = state.activeBrand;
    final catalog = state.activeCatalog;
    final loading = state.refreshing && catalog == null;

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
                        title: 'قیمت‌نامه',
                        subtitle: 'قیمت‌های رسمی و تأییدشده برندها؛ بدون حدس یا قیمت ساختگی',
                        trailing: Row(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            IconButton(
                              key: const Key('catalog-compare'),
                              tooltip: 'مقایسه برندها',
                              onPressed: () => Navigator.of(context).push(
                                MaterialPageRoute<void>(
                                  builder: (_) => const CompareScreen(),
                                ),
                              ),
                              style: IconButton.styleFrom(
                                backgroundColor: AppColors.surface.withValues(
                                  alpha: 0.8,
                                ),
                                side: const BorderSide(color: AppColors.border),
                              ),
                              icon: const Icon(
                                Icons.compare_arrows_rounded,
                                color: AppColors.blue300,
                              ),
                            ),
                            const ReportIssueAction(page: '/catalog'),
                          ],
                        ),
                      ),
                      Padding(
                        padding: const EdgeInsets.symmetric(horizontal: 18),
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.stretch,
                          children: [
                            _BrandSelector(
                              brands: brands,
                              selected: state.selectedBrand,
                              onSelected: (slug) async {
                                try {
                                  await controller.selectBrand(slug);
                                  if (ref
                                          .read(appControllerProvider)
                                          .catalogs[slug] ==
                                      null) {
                                    await controller.ensureCatalog(slug);
                                  }
                                  setState(() {
                                    _categoryId = 'all';
                                    _query = '';
                                    _sizeFilter = '';
                                    _searchController.clear();
                                    _sizeController.clear();
                                  });
                                } catch (_) {
                                  if (mounted) {
                                    showAppSnack(
                                      context,
                                      'تغییر برند ممکن نشد؛ دوباره تلاش کنید.',
                                      error: true,
                                    );
                                  }
                                }
                              },
                            ),
                            if (state.offline) ...[
                              const SizedBox(height: 10),
                              const OfflineBanner(),
                            ],
                            const SizedBox(height: 12),
                            if (loading || (brand == null && state.refreshing))
                              const Column(
                                children: [
                                  SkeletonBox(height: 52, radius: 16),
                                  SizedBox(height: 10),
                                  SkeletonBox(height: 112, radius: 20),
                                  SizedBox(height: 10),
                                  SkeletonBox(height: 180, radius: 20),
                                ],
                              )
                            else if (brand != null &&
                                !brand.hasPriceList &&
                                (catalog == null || catalog.isEmpty))
                              _MissingPriceList(brand: brand)
                            else if (catalog == null)
                              EmptyState(
                                icon: Icons.cloud_off_rounded,
                                title: 'لیست قیمت در دسترس نیست',
                                message: 'دریافت اطلاعات این برند ممکن نشد. اتصال اینترنت را بررسی و دوباره تلاش کنید.',
                                actionLabel: 'تلاش دوباره',
                                onAction: _refresh,
                              )
                            else
                              _CatalogBody(
                                catalog: catalog,
                                brand: brand,
                                searchController: _searchController,
                                sizeController: _sizeController,
                                query: _query,
                                sizeFilter: _sizeFilter,
                                categoryId: _categoryId,
                                sort: _sort,
                                onQueryChanged: (value) =>
                                    setState(() => _query = value),
                                onSizeFilterChanged: (value) =>
                                    setState(() => _sizeFilter = value),
                                onCategoryChanged: (value) =>
                                    setState(() => _categoryId = value),
                                onSortChanged: (value) =>
                                    setState(() => _sort = value),
                                onVariantTap: (category, variant) =>
                                    _showVariantSheet(
                                      context,
                                      ref,
                                      brand,
                                      catalog,
                                      category,
                                      variant,
                                    ),
                                onSourceTap: () =>
                                    _showSource(context, catalog),
                                onLeadTap: () => Navigator.of(context).push(
                                  MaterialPageRoute<void>(
                                    builder: (_) =>
                                        LeadScreen(initialBrand: brand),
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
      ),
    );
  }

  void _showVariantSheet(
    BuildContext context,
    WidgetRef ref,
    Brand? brand,
    Catalog catalog,
    CatalogCategory category,
    CatalogVariant variant,
  ) {
    showAppSheet(
      context,
      _VariantSheet(
        brand: brand,
        catalog: catalog,
        category: category,
        variant: variant,
      ),
    );
  }

  void _showSource(BuildContext context, Catalog catalog) {
    showAppSheet(
      context,
      SafeArea(
        top: false,
        child: Padding(
          padding: const EdgeInsets.fromLTRB(18, 4, 18, 20),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Row(
                children: [
                  const IconBadge(
                    icon: Icons.fact_check_outlined,
                    color: AppColors.gold,
                  ),
                  const SizedBox(width: 10),
                  Expanded(
                    child: Text(
                      'منبع و اعتبار لیست قیمت',
                      style: Theme.of(context).textTheme.titleLarge,
                    ),
                  ),
                  IconButton(
                    onPressed: () => Navigator.pop(context),
                    icon: const Icon(Icons.close_rounded),
                  ),
                ],
              ),
              const SizedBox(height: 12),
              _SourceRow(label: 'عنوان', value: catalog.title),
              _SourceRow(
                label: 'شماره لیست',
                value: catalog.listNo.isEmpty ? '—' : catalog.listNo,
              ),
              _SourceRow(
                label: 'تاریخ لیست',
                value: catalog.sourceDate.isEmpty
                    ? '—'
                    : faDigits(catalog.sourceDate),
              ),
              _SourceRow(
                label: 'منبع',
                value: catalog.source.site.isEmpty ? '—' : catalog.source.site,
              ),
              _SourceRow(
                label: 'فایل',
                value: catalog.source.fileName.isEmpty
                    ? '—'
                    : catalog.source.fileName,
              ),
              _SourceRow(
                label: 'صفحات',
                value: catalog.source.pages > 0
                    ? faDigits(catalog.source.pages)
                    : '—',
              ),
              if (catalog.source.sha256.isNotEmpty)
                _SourceRow(
                  label: 'SHA-256',
                  value: catalog.source.sha256,
                  ltr: true,
                ),
              if (catalog.notes.isNotEmpty) ...[
                const SizedBox(height: 8),
                Text(
                  'یادداشت‌های رسمی لیست',
                  style: Theme.of(context).textTheme.titleSmall,
                ),
                const SizedBox(height: 6),
                ...catalog.notes.map(
                  (note) => Padding(
                    padding: const EdgeInsets.only(bottom: 6),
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
                            note,
                            style: Theme.of(context).textTheme.bodySmall
                                ?.copyWith(height: 1.65),
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
              ],
              if (catalog.source.pdfUrl.isNotEmpty) ...[
                const SizedBox(height: 8),
                SoftButton(
                  label: 'مشاهده PDF اصلی منبع',
                  icon: Icons.open_in_new_rounded,
                  onPressed: () async {
                    final uri = Uri.tryParse(catalog.source.pdfUrl);
                    if (uri == null) return;
                    if (!await launchUrl(
                      uri,
                      mode: LaunchMode.externalApplication,
                    )) {
                      if (context.mounted)
                        showAppSnack(
                          context,
                          'باز کردن لینک منبع ممکن نشد.',
                          error: true,
                        );
                    }
                  },
                ),
              ],
              const SizedBox(height: 8),
              Text(
                'قیمت‌های ثبت‌شده در پیش‌فاکتورها ثابت (Snapshot) هستند و تغییرات بعدی لیست روی آن‌ها اثر ندارد.',
                style: Theme.of(context).textTheme.labelSmall
                    ?.copyWith(color: AppColors.textLow, height: 1.6),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _SourceRow extends StatelessWidget {
  const _SourceRow({
    required this.label,
    required this.value,
    this.ltr = false,
  });
  final String label;
  final String value;
  final bool ltr;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 4),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          SizedBox(
            width: 82,
            child: Text(
              label,
              style: Theme.of(context).textTheme.labelSmall
                  ?.copyWith(color: AppColors.textMid),
            ),
          ),
          Expanded(
            child: Text(
              value,
              textDirection: ltr ? TextDirection.ltr : TextDirection.rtl,
              textAlign: ltr ? TextAlign.left : TextAlign.right,
              style: Theme.of(context).textTheme.bodySmall
                  ?.copyWith(fontSize: 11.3, height: 1.5),
            ),
          ),
        ],
      ),
    );
  }
}

class _BrandSelector extends StatelessWidget {
  const _BrandSelector({
    required this.brands,
    required this.selected,
    required this.onSelected,
  });
  final List<Brand> brands;
  final String selected;
  final ValueChanged<String> onSelected;

  @override
  Widget build(BuildContext context) {
    if (brands.isEmpty) return const SkeletonBox(height: 48, radius: 14);
    return SizedBox(
      // 48 dp touch target for the brand chips (was 42).
      height: 48,
      child: ListView.separated(
        scrollDirection: Axis.horizontal,
        itemCount: brands.length,
        separatorBuilder: (_, __) => const SizedBox(width: 8),
        itemBuilder: (context, index) {
          final brand = brands[index];
          final isSelected = brand.slug == selected;
          final tint = colorFromHex(brand.colorHex);
          return AppChip(
            key: Key('brand-chip-${brand.slug}'),
            label: brand.name,
            icon: brand.hasPriceList
                ? Icons.verified_rounded
                : Icons.hourglass_empty_rounded,
            selected: isSelected,
            color: tint,
            minHeight: 48,
            onTap: () => onSelected(brand.slug),
          );
        },
      ),
    );
  }
}

class _MissingPriceList extends StatelessWidget {
  const _MissingPriceList({required this.brand});
  final Brand brand;

  @override
  Widget build(BuildContext context) {
    return GlassCard(
      padding: const EdgeInsets.symmetric(vertical: 14),
      borderColor: AppColors.warning.withValues(alpha: 0.25),
      child: Column(
        children: [
          const SizedBox(height: 8),
          BrandAvatar(name: brand.name, colorHex: brand.colorHex, size: 64),
          const SizedBox(height: 12),
          Text(
            'لیست قیمت رسمی ${brand.name} در دسترس نیست',
            textAlign: TextAlign.center,
            style: Theme.of(context).textTheme.titleMedium
                ?.copyWith(fontSize: 15),
          ),
          const SizedBox(height: 8),
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 20),
            child: Text(
              'تا زمان انتشار عمومی و تأیید منبع رسمی، هیچ قیمتی برای این برند نمایش داده نمی‌شود و هیچ قیمتی حدس زده نمی‌شود. برای دریافت لیست و مشاوره، شماره خود را ثبت کنید تا کارشناسان با شما تماس بگیرند.',
              textAlign: TextAlign.center,
              style: Theme.of(context).textTheme.bodySmall
                  ?.copyWith(height: 1.8),
            ),
          ),
          const SizedBox(height: 16),
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 18),
            child: GradientButton(
              key: const Key('catalog-request-lead'),
              label: 'ثبت درخواست دریافت لیست قیمت',
              icon: Icons.support_agent_rounded,
              gradient: const LinearGradient(
                colors: [Color(0xFFFFC45C), Color(0xFFD08F2D)],
              ),
              foreground: const Color(0xFF1A1305),
              onPressed: () => Navigator.of(context).push(
                MaterialPageRoute<void>(
                  builder: (_) => LeadScreen(initialBrand: brand),
                ),
              ),
            ),
          ),
          const SizedBox(height: 8),
        ],
      ),
    );
  }
}

class _CatalogBody extends StatelessWidget {
  const _CatalogBody({
    required this.catalog,
    required this.brand,
    required this.searchController,
    required this.sizeController,
    required this.query,
    required this.sizeFilter,
    required this.categoryId,
    required this.sort,
    required this.onQueryChanged,
    required this.onSizeFilterChanged,
    required this.onCategoryChanged,
    required this.onSortChanged,
    required this.onVariantTap,
    required this.onSourceTap,
    required this.onLeadTap,
  });

  final Catalog catalog;
  final Brand? brand;
  final TextEditingController searchController;
  final TextEditingController sizeController;
  final String query;
  final String sizeFilter;
  final String categoryId;
  final String sort;
  final ValueChanged<String> onQueryChanged;
  final ValueChanged<String> onSizeFilterChanged;
  final ValueChanged<String> onCategoryChanged;
  final ValueChanged<String> onSortChanged;
  final void Function(CatalogCategory, CatalogVariant) onVariantTap;
  final VoidCallback onSourceTap;
  final VoidCallback onLeadTap;

  @override
  Widget build(BuildContext context) {
    final smart = smartSearchCatalog(
      catalog,
      query,
      categoryId: categoryId,
      sort: sort,
    );
    final smartByKey = <String, CatalogSmartHit>{
      for (final entry in smart.hits) entry.key: entry,
    };
    final sizeResult = filterCatalogBySize(
      catalog,
      sizeFilter,
      categoryId: categoryId,
    );
    var hits = [for (final entry in smart.hits) entry.hit];
    if (sizeResult.active) {
      final keys = sizeResult.keys;
      hits = keys == null
          ? <CatalogHit>[]
          : hits
                .where(
                  (hit) =>
                      keys.contains('${hit.category.id}:${hit.variant.id}'),
                )
                .toList();
    }
    final grouped = <String, List<CatalogHit>>{};
    for (final hit in hits) {
      grouped.putIfAbsent(hit.category.id, () => []).add(hit);
    }
    final orderedCategories = categoryId == 'all'
        ? catalog.categories.where((c) => grouped.containsKey(c.id)).toList()
        : catalog.categories
              .where((c) => c.id == categoryId && grouped.containsKey(c.id))
              .toList();
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        // Search box
        TextField(
          key: const Key('catalog-search'),
          controller: searchController,
          onChanged: onQueryChanged,
          textInputAction: TextInputAction.search,
          decoration: InputDecoration(
            hintText: 'جست‌وجوی کالا، سایز یا دسته‌بندی…',
            prefixIcon: const Icon(
              Icons.search_rounded,
              color: AppColors.textMid,
            ),
            suffixIcon: query.isNotEmpty
                ? IconButton(
                    tooltip: 'پاک کردن',
                    onPressed: () {
                      searchController.clear();
                      onQueryChanged('');
                    },
                    icon: const Icon(
                      Icons.close_rounded,
                      color: AppColors.textMid,
                    ),
                  )
                : null,
          ),
        ),
        const SizedBox(height: 8),
        TextField(
          key: const Key('catalog-size-filter'),
          controller: sizeController,
          onChanged: onSizeFilterChanged,
          textInputAction: TextInputAction.search,
          decoration: InputDecoration(
            hintText: 'فیلتر بر اساس سایز (مثلاً 2"، 25mm، 3/4، یک اینچ)…',
            prefixIcon: const Icon(
              Icons.straighten_rounded,
              color: AppColors.textMid,
            ),
            suffixIcon: sizeFilter.isNotEmpty
                ? IconButton(
                    tooltip: 'پاک کردن فیلتر سایز',
                    onPressed: () {
                      sizeController.clear();
                      onSizeFilterChanged('');
                    },
                    icon: const Icon(
                      Icons.close_rounded,
                      color: AppColors.textMid,
                    ),
                  )
                : null,
          ),
        ),
        if (sizeResult.active && sizeResult.note != null) ...[
          const SizedBox(height: 8),
          GlassCard(
            key: const Key('catalog-size-filter-note'),
            padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
            radius: 14,
            color:
                (sizeResult.unmatched ? AppColors.warning : AppColors.blue500)
                    .withValues(alpha: 0.08),
            borderColor:
                (sizeResult.unmatched ? AppColors.warning : AppColors.blue500)
                    .withValues(alpha: 0.28),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Icon(
                      sizeResult.unmatched
                          ? Icons.info_outline_rounded
                          : Icons.straighten_rounded,
                      size: 16,
                      color: sizeResult.unmatched
                          ? AppColors.warning
                          : AppColors.blue200,
                    ),
                    const SizedBox(width: 7),
                    Expanded(
                      child: Text(
                        sizeResult.note!,
                        style: Theme.of(context).textTheme.labelSmall?.copyWith(
                          color: sizeResult.unmatched
                              ? AppColors.warning
                              : AppColors.blue200,
                          fontSize: 10.5,
                          height: 1.6,
                        ),
                      ),
                    ),
                  ],
                ),
                if (sizeResult.unmatched && sizeResult.parsed != null) ...[
                  const SizedBox(height: 8),
                  OutlinedButton.icon(
                    key: const Key('catalog-size-filter-custom'),
                    onPressed: () => showCustomSizeSheet(
                      context,
                      parsed: sizeResult.parsed!,
                      originalInput: sizeFilter.trim(),
                    ),
                    icon: const Icon(Icons.add_rounded),
                    label: const Text('ثبت به عنوان سایز سفارشی'),
                  ),
                ],
              ],
            ),
          ),
        ],
        if (smart.sizeNote != null) ...[
          const SizedBox(height: 8),
          GlassCard(
            key: const Key('catalog-size-note'),
            padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
            radius: 14,
            color: AppColors.blue500.withValues(alpha: 0.08),
            borderColor: AppColors.blue500.withValues(alpha: 0.28),
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                const Icon(
                  Icons.straighten_rounded,
                  size: 16,
                  color: AppColors.blue200,
                ),
                const SizedBox(width: 7),
                Expanded(
                  child: Text(
                    smart.sizeNote!,
                    style: Theme.of(context).textTheme.labelSmall?.copyWith(
                      color: AppColors.blue200,
                      fontSize: 10.5,
                      height: 1.6,
                    ),
                  ),
                ),
              ],
            ),
          ),
          if (smart.sizeNote != null &&
              smart.parsedSize != null &&
              (smart.sizeResult?.matches.isEmpty ?? false)) ...[
            const SizedBox(height: 8),
            OutlinedButton.icon(
              key: const Key('catalog-register-custom-size'),
              onPressed: () => showCustomSizeSheet(
                context,
                parsed: smart.parsedSize!,
                originalInput: query.trim(),
              ),
              icon: const Icon(Icons.add_rounded),
              label: const Text('ثبت به عنوان سایز سفارشی'),
            ),
          ],
        ],
        const SizedBox(height: 10),
        // Catalog info strip
        GlassCard(
          onTap: onSourceTap,
          // 18 px icon row + 2 x 15 px keeps this tappable strip at 48 dp.
          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 15),
          radius: 16,
          color: AppColors.surface.withValues(alpha: 0.65),
          child: Row(
            children: [
              const Icon(
                Icons.verified_rounded,
                color: AppColors.success,
                size: 18,
              ),
              const SizedBox(width: 7),
              Expanded(
                child: Text(
                  '${catalog.listNo.trim().isEmpty ? 'بدون شماره لیست' : 'لیست ${catalog.listNo}'} • ${faDigits(catalog.sourceDate)} • ${faDigits(catalog.variantCount)} قلم • ${faDigits(catalog.pricedCellCount)} قیمت',
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: Theme.of(context).textTheme.labelSmall?.copyWith(
                    color: AppColors.silver,
                    fontSize: 10.5,
                    height: 1.5,
                  ),
                ),
              ),
              const SizedBox(width: 6),
              const Icon(
                Icons.info_outline_rounded,
                size: 16,
                color: AppColors.textLow,
              ),
            ],
          ),
        ),
        const SizedBox(height: 10),
        // Category chips (48 dp tall touch targets; was a 38 dp strip).
        SizedBox(
          height: 48,
          child: ListView(
            scrollDirection: Axis.horizontal,
            children: [
              Padding(
                padding: const EdgeInsetsDirectional.only(start: 7),
                child: AppChip(
                  key: const Key('category-chip-all'),
                  label: 'همه (${faDigits(catalog.variantCount)})',
                  selected: categoryId == 'all',
                  dense: true,
                  minHeight: 48,
                  onTap: () => onCategoryChanged('all'),
                ),
              ),
              ...catalog.categories.map(
                (category) => Padding(
                  padding: const EdgeInsetsDirectional.only(start: 7),
                  child: AppChip(
                    key: Key('category-chip-${category.id}'),
                    label:
                        '${category.title.split('(').first.trim()} (${faDigits(category.variants.length)})',
                    selected: categoryId == category.id,
                    dense: true,
                    minHeight: 48,
                    onTap: () => onCategoryChanged(category.id),
                  ),
                ),
              ),
            ],
          ),
        ),
        const SizedBox(height: 9),
        Row(
          children: [
            Expanded(
              child: Text(
                '${faDigits(hits.length)} قلم یافت شد',
                style: Theme.of(context).textTheme.labelSmall
                    ?.copyWith(color: AppColors.textMid, fontSize: 10.5),
              ),
            ),
            _SortMenu(sort: sort, onChanged: onSortChanged),
          ],
        ),
        const SizedBox(height: 4),
        if (hits.isEmpty)
          EmptyState(
            icon: Icons.search_off_rounded,
            title: 'کالایی پیدا نشد',
            message: 'عبارت دیگری را جست‌وجو کنید یا دسته‌بندی «همه» را انتخاب کنید. اگر کالای موردنظر در لیست نیست، برای استعلام ثبت درخواست کنید.',
            actionLabel: 'درخواست استعلام کالا',
            onAction: onLeadTap,
            compact: true,
          )
        else
          ...orderedCategories.expand((category) {
            final categoryHits = grouped[category.id] ?? const [];
            return [
              Padding(
                padding: const EdgeInsets.only(top: 12, bottom: 7),
                child: Row(
                  children: [
                    Container(
                      width: 3.5,
                      height: 15,
                      decoration: BoxDecoration(
                        color: AppColors.gold,
                        borderRadius: BorderRadius.circular(2),
                      ),
                    ),
                    const SizedBox(width: 7),
                    Expanded(
                      child: Text(
                        '${category.title}${category.titleEn.isEmpty ? '' : ' • ${category.titleEn}'}',
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: Theme.of(context).textTheme.titleSmall?.copyWith(
                          fontSize: 12.3,
                          color: AppColors.silverBright,
                        ),
                      ),
                    ),
                    Text(
                      '${faDigits(categoryHits.length)} سایز',
                      style: Theme.of(context).textTheme.labelSmall
                          ?.copyWith(fontSize: 10.5, color: AppColors.textLow),
                    ),
                  ],
                ),
              ),
              ...categoryHits.map((hit) {
                final smartHit =
                    smartByKey['${hit.category.id}:${hit.variant.id}'];
                return Padding(
                  padding: const EdgeInsets.only(bottom: 8),
                  child: _VariantCard(
                    category: category,
                    variant: hit.variant,
                    matchReason: smartHit?.reason,
                    needsConfirmation: smartHit?.needsConfirmation ?? false,
                    onTap: () => onVariantTap(category, hit.variant),
                  ),
                );
              }),
            ];
          }),
        const SizedBox(height: 4),
        InfoBanner(
          message:
              'قیمت‌های درج‌شده دقیقاً مطابق لیست رسمی${catalog.listNo.trim().isEmpty ? '' : ' ${catalog.listNo}'} (${faDigits(catalog.sourceDate)}) است. برای کالاهای فاقد قیمت، ثبت درخواست استعلام کنید.',
          icon: Icons.fact_check_outlined,
          color: AppColors.info,
          actionLabel: 'درخواست',
          onAction: onLeadTap,
        ),
        const SizedBox(height: 8),
      ],
    );
  }
}

class _SortMenu extends StatelessWidget {
  const _SortMenu({required this.sort, required this.onChanged});
  final String sort;
  final ValueChanged<String> onChanged;

  @override
  Widget build(BuildContext context) {
    return Semantics(
      button: true,
      container: true,
      child: PopupMenuButton<String>(
        tooltip: 'ترتیب نمایش',
        initialValue: sort,
        onSelected: onChanged,
        color: AppColors.surfaceHigher,
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
        itemBuilder: (context) => const [
          PopupMenuItem(value: 'relevance', child: Text('مرتب‌سازی: پیش‌فرض')),
          PopupMenuItem(value: 'price_asc', child: Text('ارزان‌ترین قیمت')),
          PopupMenuItem(value: 'price_desc', child: Text('گران‌ترین قیمت')),
        ],
        child: Container(
          // Visual + hit height of the sort trigger is 48 dp (was ~28).
          constraints: const BoxConstraints(minHeight: 48),
          alignment: Alignment.center,
          padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 6),
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(10),
            border: Border.all(color: AppColors.border),
            color: AppColors.surface.withValues(alpha: 0.7),
          ),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              const Icon(
                Icons.swap_vert_rounded,
                size: 15,
                color: AppColors.textMid,
              ),
              const SizedBox(width: 4),
              Text(
                sort == 'price_asc'
                    ? 'ارزان‌ترین'
                    : sort == 'price_desc'
                    ? 'گران‌ترین'
                    : 'پیش‌فرض',
                style: Theme.of(context).textTheme.labelSmall
                    ?.copyWith(fontSize: 10.5, color: AppColors.silver),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _VariantCard extends StatelessWidget {
  const _VariantCard({
    required this.category,
    required this.variant,
    required this.onTap,
    this.matchReason,
    this.needsConfirmation = false,
  });
  final CatalogCategory category;
  final CatalogVariant variant;
  final VoidCallback onTap;
  final String? matchReason;
  final bool needsConfirmation;

  @override
  Widget build(BuildContext context) {
    final prices = priceOptionsFor(
      category,
      variant,
    ).where((option) => option.price != null).toList();
    final rangeSuffix = variant.isRange
        ? ' (بازه ${variant.rangeFrom} تا ${variant.rangeTo})'
        : '';
    return GlassCard(
      onTap: onTap,
      padding: const EdgeInsets.fromLTRB(13, 11, 13, 11),
      radius: 17,
      color: AppColors.surface.withValues(alpha: 0.78),
      child: Row(
        children: [
          Container(
            width: 46,
            height: 46,
            alignment: Alignment.center,
            decoration: BoxDecoration(
              color: AppColors.blue500.withValues(alpha: 0.1),
              borderRadius: BorderRadius.circular(13),
              border: Border.all(
                color: AppColors.blue500.withValues(alpha: 0.22),
                width: 0.7,
              ),
            ),
            child: Text(
              variant.size,
              textDirection: TextDirection.ltr,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: const TextStyle(
                fontFamily: 'Vazirmatn',
                fontWeight: FontWeight.w800,
                color: AppColors.blue200,
                fontSize: 11.5,
              ),
            ),
          ),
          const SizedBox(width: 10),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  variant.isRange
                      ? '${variant.size}${rangeSuffix.isEmpty ? '' : ''}'
                      : 'سایز ${variant.size}',
                  textDirection: TextDirection.rtl,
                  style: Theme.of(context).textTheme.titleSmall
                      ?.copyWith(fontSize: 12.5),
                ),
                if (variant.isRange)
                  Padding(
                    padding: const EdgeInsets.only(top: 2),
                    child: Text(
                      'از ${variant.rangeFrom} تا ${variant.rangeTo}',
                      style: Theme.of(context).textTheme.labelSmall
                          ?.copyWith(fontSize: 10.5, color: AppColors.textMid),
                    ),
                  ),
                if (variant.length != null && variant.length!.isNotEmpty)
                  Padding(
                    padding: const EdgeInsets.only(top: 2),
                    child: Text(
                      'طول: ${variant.length}',
                      style: Theme.of(context).textTheme.labelSmall
                          ?.copyWith(fontSize: 10.5, color: AppColors.textMid),
                    ),
                  ),
                if (matchReason != null && matchReason!.trim().isNotEmpty)
                  Padding(
                    padding: const EdgeInsets.only(top: 2),
                    child: Text(
                      'دلیل تطبیق: $matchReason',
                      style: Theme.of(context).textTheme.labelSmall?.copyWith(
                        fontSize: 10.5,
                        height: 1.55,
                        color: needsConfirmation
                            ? AppColors.warning
                            : AppColors.textLow,
                      ),
                    ),
                  ),
                const SizedBox(height: 6),
                if (prices.isEmpty)
                  Text(
                    'قیمت ثبت نشده • استعلام کنید',
                    style: Theme.of(context).textTheme.labelSmall
                        ?.copyWith(color: AppColors.warning, fontSize: 10.5),
                  )
                else
                  Wrap(
                    spacing: 6,
                    runSpacing: 5,
                    children: prices.take(3).map((option) {
                      return Container(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 7,
                          vertical: 3,
                        ),
                        decoration: BoxDecoration(
                          color: AppColors.navy900.withValues(alpha: 0.55),
                          borderRadius: BorderRadius.circular(7),
                          border: Border.all(
                            color: AppColors.border,
                            width: 0.6,
                          ),
                        ),
                        child: Text(
                          '${option.column.label}: ${formatNumber(option.price!)}',
                          style: Theme.of(context).textTheme.labelSmall
                              ?.copyWith(
                                fontSize: 10.5,
                                color: AppColors.goldText,
                                fontWeight: FontWeight.w600,
                              ),
                        ),
                      );
                    }).toList(),
                  ),
                if (prices.length > 3)
                  Padding(
                    padding: const EdgeInsets.only(top: 3),
                    child: Text(
                      '+ ${faDigits(prices.length - 3)} قیمت دیگر',
                      style: Theme.of(context).textTheme.labelSmall
                          ?.copyWith(fontSize: 10.5, color: AppColors.textLow),
                    ),
                  ),
              ],
            ),
          ),
          const SizedBox(width: 5),
          const Icon(
            Icons.chevron_left_rounded,
            color: AppColors.textLow,
            size: 21,
          ),
        ],
      ),
    );
  }
}

class _VariantSheet extends ConsumerWidget {
  const _VariantSheet({
    required this.brand,
    required this.catalog,
    required this.category,
    required this.variant,
  });
  final Brand? brand;
  final Catalog catalog;
  final CatalogCategory category;
  final CatalogVariant variant;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final options = priceOptionsFor(category, variant);
    return SafeArea(
      top: false,
      child: SingleChildScrollView(
        padding: const EdgeInsets.fromLTRB(18, 2, 18, 20),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                BrandAvatar(
                  name: brand?.name ?? catalog.brand,
                  colorHex: brand?.colorHex ?? '#2D8CFF',
                  size: 44,
                ),
                const SizedBox(width: 10),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        category.title,
                        style: Theme.of(context).textTheme.titleMedium
                            ?.copyWith(fontSize: 15),
                      ),
                      const SizedBox(height: 2),
                      Text(
                        'سایز ${variant.size}${variant.length == null || variant.length!.isEmpty ? '' : ' • طول ${variant.length}'}',
                        style: Theme.of(context).textTheme.bodySmall
                            ?.copyWith(color: AppColors.textMid, fontSize: 11),
                      ),
                    ],
                  ),
                ),
                IconButton(
                  tooltip: 'بستن',
                  onPressed: () => Navigator.pop(context),
                  icon: const Icon(Icons.close_rounded),
                ),
              ],
            ),
            if (variant.isRange) ...[
              const SizedBox(height: 8),
              InfoBanner(
                message:
                    'این ردیف در لیست رسمی به‌صورت بازه‌ای از سایزها ثبت شده است (${variant.rangeFrom} تا ${variant.rangeTo}). پیش از صدور نهایی، سایز دقیق را با مشتری تأیید کنید.',
                icon: Icons.info_outline_rounded,
                color: AppColors.warning,
              ),
            ],
            if (variant.note.trim().isNotEmpty) ...[
              const SizedBox(height: 8),
              InfoBanner(
                message: variant.note.trim(),
                icon: Icons.sticky_note_2_outlined,
                color: AppColors.info,
              ),
            ],
            const SizedBox(height: 14),
            Text(
              'قیمت‌های ثبت‌شده در لیست رسمی',
              style: Theme.of(context).textTheme.titleSmall
                  ?.copyWith(fontSize: 12.8),
            ),
            const SizedBox(height: 3),
            Text(
              '${catalog.listNo.trim().isEmpty ? 'بدون شماره لیست' : 'لیست ${catalog.listNo}'} • ${faDigits(catalog.sourceDate)} • واحد: ${category.unit}',
              style: Theme.of(context).textTheme.labelSmall
                  ?.copyWith(color: AppColors.textLow, fontSize: 10.5),
            ),
            const SizedBox(height: 9),
            if (options.every((option) => option.price == null))
              InfoBanner(
                message: 'برای این سایز در لیست رسمی قیمتی ثبت نشده است. برای استعلام قیمت، درخواست خود را ثبت کنید؛ هیچ قیمتی حدس زده نمی‌شود.',
                icon: Icons.support_agent_rounded,
                color: AppColors.warning,
                actionLabel: 'درخواست استعلام',
                onAction: () {
                  Navigator.pop(context);
                  Navigator.of(context).push(
                    MaterialPageRoute<void>(
                      builder: (_) => LeadScreen(initialBrand: brand),
                    ),
                  );
                },
              )
            else
              ...options.map((option) {
                final hasPrice = option.price != null && option.price! > 0;
                return Padding(
                  padding: const EdgeInsets.only(bottom: 8),
                  child: GlassCard(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 12,
                      vertical: 10,
                    ),
                    radius: 15,
                    borderColor: hasPrice
                        ? AppColors.blue500.withValues(alpha: 0.25)
                        : AppColors.border,
                    onTap: hasPrice
                        ? () {
                            final draft = InvoiceDraft(
                              brandId: brand?.slug ?? catalog.brandId,
                              brandName: brand?.name ?? catalog.brand,
                              priceListVersion: catalog.version,
                              validUntil: DateTime.now().add(
                                const Duration(days: 15),
                              ),
                              items: [
                                invoiceItemFromCatalog(
                                  catalog: catalog,
                                  brand: brand,
                                  category: category,
                                  variant: variant,
                                  option: option,
                                ),
                              ],
                            );
                            Navigator.pop(context);
                            Navigator.of(context).push(
                              MaterialPageRoute<void>(
                                builder: (_) =>
                                    InvoiceEditorScreen(initialDraft: draft),
                              ),
                            );
                          }
                        : null,
                    child: Row(
                      children: [
                        Expanded(
                          child: Text(
                            option.column.label,
                            style: Theme.of(context).textTheme.titleSmall
                                ?.copyWith(fontSize: 12.2),
                          ),
                        ),
                        if (hasPrice) ...[
                          Text(
                            '${formatNumber(option.price!)} تومان',
                            style: Theme.of(context).textTheme.titleSmall
                                ?.copyWith(
                                  fontSize: 12.3,
                                  color: AppColors.goldText,
                                  fontWeight: FontWeight.w800,
                                ),
                          ),
                          const SizedBox(width: 7),
                          const Icon(
                            Icons.add_circle_rounded,
                            color: AppColors.blue300,
                            size: 22,
                          ),
                        ] else
                          Text(
                            'بدون قیمت',
                            style: Theme.of(context).textTheme.labelSmall
                                ?.copyWith(color: AppColors.textLow),
                          ),
                      ],
                    ),
                  ),
                );
              }),
            const SizedBox(height: 6),
            Text(
              'با لمس هر قیمت، همان قیمت به‌صورت Snapshot در پیش‌فاکتور ثبت می‌شود و با تغییر لیست قیمت آینده تغییر نمی‌کند.',
              style: Theme.of(context).textTheme.labelSmall
                  ?.copyWith(color: AppColors.textLow, height: 1.65),
            ),
          ],
        ),
      ),
    );
  }
}
