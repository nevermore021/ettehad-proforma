import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/models/models.dart';
import '../../core/providers.dart';
import '../../core/theme/app_colors.dart';
import '../../core/utils/catalog_search.dart';
import '../../core/utils/catalog_utils.dart';
import '../../core/utils/formatters.dart';
import '../../widgets/common.dart';

Future<InvoiceItem?> showCatalogPicker(
  BuildContext context,
  WidgetRef ref, {
  String? preferredBrandId,
}) {
  return showModalBottomSheet<InvoiceItem>(
    context: context,
    isScrollControlled: true,
    backgroundColor: AppColors.surface,
    barrierColor: Colors.black.withValues(alpha: 0.62),
    shape: const RoundedRectangleBorder(
      borderRadius: BorderRadius.vertical(top: Radius.circular(28)),
    ),
    builder: (_) => _CatalogPickerSheet(preferredBrandId: preferredBrandId),
  );
}

class _CatalogPickerSheet extends ConsumerStatefulWidget {
  const _CatalogPickerSheet({this.preferredBrandId});
  final String? preferredBrandId;

  @override
  ConsumerState<_CatalogPickerSheet> createState() =>
      _CatalogPickerSheetState();
}

class _CatalogPickerSheetState extends ConsumerState<_CatalogPickerSheet> {
  final _searchController = TextEditingController();
  late String _brandSlug;
  String _query = '';
  String _categoryId = 'all';
  String? _expandedVariantKey;

  @override
  void initState() {
    super.initState();
    final state = ref.read(appControllerProvider);
    _brandSlug = widget.preferredBrandId ?? state.selectedBrand;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted)
        ref.read(appControllerProvider.notifier).ensureCatalog(_brandSlug);
    });
  }

  @override
  void dispose() {
    _searchController.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final state = ref.watch(appControllerProvider);
    final brand = state.brands.where((b) => b.slug == _brandSlug).firstOrNull;
    final catalog = state.catalogs[_brandSlug];
    final catalogBrands = state.brands
        .where((b) => b.hasPriceList)
        .toList(growable: false);
    final smart = catalog == null
        ? null
        : smartSearchCatalog(catalog, _query, categoryId: _categoryId);
    final hits = (smart?.hits ?? const <CatalogSmartHit>[])
        .where((entry) => entry.hit.variant.hasAnyPrice)
        .toList(growable: false);
    return SafeArea(
      top: false,
      child: SizedBox(
        height: MediaQuery.sizeOf(context).height * 0.86,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(18, 2, 12, 4),
              child: Row(
                children: [
                  const IconBadge(
                    icon: Icons.add_shopping_cart_rounded,
                    color: AppColors.blue300,
                    size: 40,
                  ),
                  const SizedBox(width: 10),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          'افزودن کالا از قیمت‌نامه',
                          style: Theme.of(context).textTheme.titleMedium
                              ?.copyWith(fontSize: 15),
                        ),
                        const SizedBox(height: 2),
                        Text(
                          'قیمت انتخابی به‌صورت Snapshot در پیش‌فاکتور ثبت می‌شود.',
                          style: Theme.of(context).textTheme.labelSmall
                              ?.copyWith(
                                color: AppColors.textMid,
                                fontSize: 10.5,
                              ),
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
            ),
            if (catalogBrands.length > 1)
              SizedBox(
                height: 38,
                child: ListView(
                  padding: const EdgeInsets.symmetric(horizontal: 18),
                  scrollDirection: Axis.horizontal,
                  children: catalogBrands
                      .map(
                        (item) => Padding(
                          // Gap on the trailing side of each chip, so it stays
                          // between chips in RTL (and after them in LTR).
                          padding: const EdgeInsetsDirectional.only(end: 7),
                          child: AppChip(
                            label: item.name,
                            selected: item.slug == _brandSlug,
                            color: colorFromHex(item.colorHex),
                            dense: true,
                            onTap: () async {
                              setState(() {
                                _brandSlug = item.slug;
                                _categoryId = 'all';
                                _query = '';
                                _expandedVariantKey = null;
                                _searchController.clear();
                              });
                              await ref
                                  .read(appControllerProvider.notifier)
                                  .ensureCatalog(item.slug);
                            },
                          ),
                        ),
                      )
                      .toList(growable: false),
                ),
              ),
            Padding(
              padding: const EdgeInsets.fromLTRB(18, 10, 18, 6),
              child: TextField(
                controller: _searchController,
                onChanged: (value) => setState(() {
                  _query = value;
                  _expandedVariantKey = null;
                }),
                decoration: InputDecoration(
                  hintText: 'جست‌وجو در قیمت‌نامه ${brand?.name ?? ''}…',
                  prefixIcon: const Icon(
                    Icons.search_rounded,
                    color: AppColors.textMid,
                  ),
                  suffixIcon: _query.isEmpty
                      ? null
                      : IconButton(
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
            if (smart?.sizeNote != null)
              Padding(
                padding: const EdgeInsets.fromLTRB(18, 0, 18, 6),
                child: Row(
                  key: const Key('picker-size-note'),
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    const Icon(
                      Icons.straighten_rounded,
                      size: 15,
                      color: AppColors.blue200,
                    ),
                    const SizedBox(width: 6),
                    Expanded(
                      child: Text(
                        smart!.sizeNote!,
                        style: Theme.of(context).textTheme.labelSmall?.copyWith(
                          color: AppColors.blue200,
                          fontSize: 10.5,
                          height: 1.55,
                        ),
                      ),
                    ),
                  ],
                ),
              ),
            if (catalog == null)
              const Expanded(
                child: Center(
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      SkeletonBox(height: 52, width: 230, radius: 14),
                      SizedBox(height: 10),
                      SkeletonBox(height: 52, width: 190, radius: 14),
                    ],
                  ),
                ),
              )
            else if (catalog.isEmpty)
              Expanded(
                child: EmptyState(
                  icon: Icons.hourglass_empty_rounded,
                  title: 'لیست قیمت این برند در دسترس نیست',
                  message: 'برای این برند لیست رسمی تأییدشده‌ای ثبت نشده است؛ کالای دیگری را از برندهای دارای قیمت انتخاب کنید یا درخواست دریافت لیست ثبت کنید.',
                  actionLabel: catalogBrands.isEmpty
                      ? null
                      : 'نمایش ${catalogBrands.first.name}',
                  onAction: catalogBrands.isEmpty
                      ? null
                      : () async {
                          setState(() => _brandSlug = catalogBrands.first.slug);
                          await ref
                              .read(appControllerProvider.notifier)
                              .ensureCatalog(catalogBrands.first.slug);
                        },
                  compact: true,
                ),
              )
            else ...[
              SizedBox(
                height: 36,
                child: ListView(
                  padding: const EdgeInsets.symmetric(horizontal: 18),
                  scrollDirection: Axis.horizontal,
                  children: [
                    Padding(
                      padding: const EdgeInsetsDirectional.only(end: 7),
                      child: AppChip(
                        label: 'همه',
                        selected: _categoryId == 'all',
                        dense: true,
                        onTap: () => setState(() => _categoryId = 'all'),
                      ),
                    ),
                    ...catalog.categories.map(
                      (category) => Padding(
                        padding: const EdgeInsetsDirectional.only(end: 7),
                        child: AppChip(
                          label: category.title.split('(').first.trim(),
                          selected: _categoryId == category.id,
                          dense: true,
                          onTap: () => setState(() {
                            _categoryId = category.id;
                            _expandedVariantKey = null;
                          }),
                        ),
                      ),
                    ),
                  ],
                ),
              ),
              const SizedBox(height: 5),
              Expanded(
                child: hits.isEmpty
                    ? EmptyState(
                        icon: Icons.search_off_rounded,
                        title: 'کالای دارای قیمت پیدا نشد',
                        message: 'عبارت یا دسته‌بندی دیگری را امتحان کنید. کالاهای بدون قیمت قابل افزودن نیستند.',
                        compact: true,
                      )
                    : ListView.builder(
                        padding: const EdgeInsets.fromLTRB(18, 4, 18, 16),
                        itemCount: hits.length,
                        itemBuilder: (context, index) {
                          final smartHit = hits[index];
                          final hit = smartHit.hit;
                          final key = '${hit.category.id}:${hit.variant.id}';
                          final expanded = _expandedVariantKey == key;
                          final options =
                              priceOptionsFor(hit.category, hit.variant)
                                  .where(
                                    (option) =>
                                        option.price != null &&
                                        option.price! > 0,
                                  )
                                  .toList(growable: false);
                          return Padding(
                            padding: const EdgeInsets.only(bottom: 8),
                            child: GlassCard(
                              padding: EdgeInsets.zero,
                              radius: 16,
                              borderColor: expanded
                                  ? AppColors.blue400.withValues(alpha: 0.55)
                                  : AppColors.border,
                              child: Column(
                                children: [
                                  InkWell(
                                    borderRadius: BorderRadius.circular(16),
                                    onTap: () => setState(
                                      () => _expandedVariantKey = expanded
                                          ? null
                                          : key,
                                    ),
                                    child: Padding(
                                      padding: const EdgeInsets.symmetric(
                                        horizontal: 12,
                                        vertical: 10,
                                      ),
                                      child: Row(
                                        children: [
                                          Expanded(
                                            child: Column(
                                              crossAxisAlignment:
                                                  CrossAxisAlignment.start,
                                              children: [
                                                Text(
                                                  '${hit.category.title.split('(').first.trim()} • سایز ${hit.variant.size}',
                                                  style: Theme.of(context)
                                                      .textTheme
                                                      .titleSmall
                                                      ?.copyWith(
                                                        fontSize: 12.2,
                                                      ),
                                                ),
                                                if (_query.trim().isNotEmpty)
                                                  Padding(
                                                    padding:
                                                        const EdgeInsets.only(
                                                          top: 2,
                                                        ),
                                                    child: Text(
                                                      'دلیل تطبیق: ${smartHit.reason}',
                                                      style: Theme.of(context)
                                                          .textTheme
                                                          .labelSmall
                                                          ?.copyWith(
                                                            fontSize: 10.5,
                                                            height: 1.5,
                                                            color:
                                                                smartHit
                                                                    .needsConfirmation
                                                                ? AppColors
                                                                      .warning
                                                                : AppColors
                                                                      .textLow,
                                                          ),
                                                    ),
                                                  ),
                                                const SizedBox(height: 3),
                                                Text(
                                                  options
                                                      .map(
                                                        (o) =>
                                                            '${o.column.label}: ${formatNumber(o.price)}',
                                                      )
                                                      .join('  |  '),
                                                  maxLines: expanded ? 3 : 1,
                                                  overflow:
                                                      TextOverflow.ellipsis,
                                                  style: Theme.of(context)
                                                      .textTheme
                                                      .labelSmall
                                                      ?.copyWith(
                                                        color:
                                                            AppColors.goldText,
                                                        fontSize: 9.7,
                                                        height: 1.6,
                                                      ),
                                                ),
                                              ],
                                            ),
                                          ),
                                          const SizedBox(width: 6),
                                          Icon(
                                            expanded
                                                ? Icons.expand_less_rounded
                                                : Icons.expand_more_rounded,
                                            color: AppColors.textMid,
                                          ),
                                        ],
                                      ),
                                    ),
                                  ),
                                  if (expanded)
                                    Padding(
                                      padding: const EdgeInsets.fromLTRB(
                                        10,
                                        0,
                                        10,
                                        10,
                                      ),
                                      child: Column(
                                        children: options
                                            .map((option) {
                                              return Padding(
                                                padding: const EdgeInsets.only(
                                                  top: 6,
                                                ),
                                                child: Material(
                                                  color: AppColors.blue500
                                                      .withValues(alpha: 0.1),
                                                  borderRadius:
                                                      BorderRadius.circular(11),
                                                  child: InkWell(
                                                    borderRadius:
                                                        BorderRadius.circular(
                                                          11,
                                                        ),
                                                    onTap: () {
                                                      final item =
                                                          invoiceItemFromCatalog(
                                                            catalog: catalog,
                                                            brand: brand,
                                                            category:
                                                                hit.category,
                                                            variant:
                                                                hit.variant,
                                                            option: option,
                                                          );
                                                      Navigator.pop(
                                                        context,
                                                        item,
                                                      );
                                                    },
                                                    child: Padding(
                                                      padding:
                                                          const EdgeInsets.symmetric(
                                                            horizontal: 10,
                                                            vertical: 9,
                                                          ),
                                                      child: Row(
                                                        children: [
                                                          Expanded(
                                                            child: Text(
                                                              option
                                                                  .column
                                                                  .label,
                                                              style:
                                                                  Theme.of(
                                                                        context,
                                                                      )
                                                                      .textTheme
                                                                      .labelMedium
                                                                      ?.copyWith(
                                                                        fontSize:
                                                                            11.1,
                                                                        color: AppColors
                                                                            .silverBright,
                                                                      ),
                                                            ),
                                                          ),
                                                          Text(
                                                            '${formatNumber(option.price)} تومان',
                                                            style:
                                                                Theme.of(
                                                                      context,
                                                                    )
                                                                    .textTheme
                                                                    .labelMedium
                                                                    ?.copyWith(
                                                                      fontSize:
                                                                          11.4,
                                                                      color: AppColors
                                                                          .goldSoft,
                                                                      fontWeight:
                                                                          FontWeight
                                                                              .w800,
                                                                    ),
                                                          ),
                                                          const SizedBox(
                                                            width: 6,
                                                          ),
                                                          const Icon(
                                                            Icons
                                                                .add_circle_rounded,
                                                            color: AppColors
                                                                .blue300,
                                                            size: 19,
                                                          ),
                                                        ],
                                                      ),
                                                    ),
                                                  ),
                                                ),
                                              );
                                            })
                                            .toList(growable: false),
                                      ),
                                    ),
                                ],
                              ),
                            ),
                          );
                        },
                      ),
              ),
            ],
          ],
        ),
      ),
    );
  }
}
