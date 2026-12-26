import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/models/models.dart';
import '../../core/services/size_engine.dart';
import '../../core/providers.dart';
import '../../core/theme/app_colors.dart';
import '../../core/utils/formatters.dart';
import '../../widgets/common.dart';
import '../reports/report_issue_sheet.dart';

class CompareScreen extends ConsumerStatefulWidget {
  const CompareScreen({super.key});

  @override
  ConsumerState<CompareScreen> createState() => _CompareScreenState();
}

class _CompareScreenState extends ConsumerState<CompareScreen> {
  String? _categoryId;
  bool _requested = false;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) async {
      if (_requested) return;
      _requested = true;
      await ref
          .read(appControllerProvider.notifier)
          .loadCatalogsForComparison();
    });
  }

  @override
  Widget build(BuildContext context) {
    final state = ref.watch(appControllerProvider);
    final withData = state.brands
        .where((brand) {
          final catalog = state.catalogs[brand.slug];
          return catalog != null && !catalog.isEmpty;
        })
        .toList(growable: false);
    final catalogs = withData
        .map((brand) => state.catalogs[brand.slug]!)
        .toList(growable: false);
    final categoryIds = <String>[];
    for (final catalog in catalogs) {
      for (final category in catalog.categories) {
        if (category.variants.isNotEmpty &&
            !categoryIds.contains(category.id)) {
          categoryIds.add(category.id);
        }
      }
    }
    final selectedCategory =
        _categoryId == null || !categoryIds.contains(_categoryId)
        ? (categoryIds.isEmpty ? null : categoryIds.first)
        : _categoryId;
    final categoryTitle = selectedCategory == null
        ? ''
        : catalogs
              .expand((c) => c.categories)
              .firstWhere(
                (c) => c.id == selectedCategory,
                orElse: () => catalogs.first.categories.first,
              )
              .title;
    final rows = <_CompareRow>[];
    if (selectedCategory != null) {
      // Group variants by the size engine's normalised key (not by the raw
      // printed text) so mathematically equivalent spellings/units are
      // compared together. The raw size of the first variant in each group is
      // kept as the display label; conversion/near-nominal groups are never
      // merged silently because their normalised keys differ.
      final groups = <String, List<String>>{};
      for (final catalog in catalogs) {
        for (final category in catalog.categories.where(
          (c) => c.id == selectedCategory,
        )) {
          for (final variant in category.variants) {
            final key = parseSize(variant.size).normalizedKey;
            final groupKey = key.isEmpty ? variant.size : key;
            groups.putIfAbsent(groupKey, () => <String>[]).add(variant.size);
          }
        }
      }
      for (final entry in groups.entries) {
        final groupKey = entry.key;
        final representative = entry.value.first;
        final prices = <String, _ComparePrice>{};
        for (final brand in withData) {
          final catalog = state.catalogs[brand.slug]!;
          final category = catalog.categories
              .where((c) => c.id == selectedCategory)
              .firstOrNull;
          final variant = category?.variants
              .where((v) {
                final k = parseSize(v.size).normalizedKey;
                return (k.isEmpty ? v.size : k) == groupKey;
              })
              .firstOrNull;
          if (variant != null && variant.minPrice != null) {
            prices[brand.slug] = _ComparePrice(
              price: variant.minPrice!,
              variant: variant,
              category: category!,
            );
          }
        }
        if (prices.isNotEmpty)
          rows.add(_CompareRow(size: representative, prices: prices));
      }
      rows.sort((a, b) {
        final pa = a.prices.values
            .map((p) => p.price)
            .reduce((x, y) => x < y ? x : y);
        final pb = b.prices.values
            .map((p) => p.price)
            .reduce((x, y) => x < y ? x : y);
        return pa.compareTo(pb);
      });
    }

    return Scaffold(
      body: AppBackground(
        child: Column(
          children: [
            ScreenHeader(
              title: 'مقایسه قیمت برندها',
              subtitle: 'مقایسه ارزان‌ترین قیمت ثبت‌شده هر سایز در برندهای دارای لیست تأییدشده',
              trailing: const ReportIssueAction(page: '/compare'),
              leading: IconButton(
                tooltip: 'بازگشت',
                onPressed: () => Navigator.of(context).pop(),
                style: IconButton.styleFrom(
                  backgroundColor: AppColors.surface.withValues(alpha: 0.8),
                  side: const BorderSide(color: AppColors.border),
                ),
                icon: const Icon(
                  Icons.arrow_forward_rounded,
                  color: AppColors.silverBright,
                ),
              ),
            ),
            Expanded(
              child: RefreshIndicator(
                color: AppColors.blue400,
                backgroundColor: AppColors.navy800,
                onRefresh: () => ref
                    .read(appControllerProvider.notifier)
                    .loadCatalogsForComparison(),
                child: ListView(
                  physics: const AlwaysScrollableScrollPhysics(),
                  padding: const EdgeInsets.fromLTRB(18, 4, 18, 36),
                  children: [
                    if (state.refreshing && catalogs.isEmpty)
                      const Column(
                        children: [
                          SkeletonBox(height: 56, radius: 16),
                          SizedBox(height: 10),
                          SkeletonBox(height: 140, radius: 20),
                        ],
                      )
                    else if (catalogs.isEmpty)
                      EmptyState(
                        icon: Icons.compare_arrows_rounded,
                        title: 'هنوز لیست تأییدشده‌ای برای مقایسه نیست',
                        message: 'مقایسه فقط بین برندهایی انجام می‌شود که لیست قیمت رسمی و تأییدشده دارند. با انتشار لیست‌های جدید، این بخش به‌طور خودکار فعال می‌شود.',
                      )
                    else ...[
                      InfoBanner(
                        message: withData.length == 1
                            ? 'در حال حاضر فقط «${withData.first.name}» لیست قیمت تأییدشده دارد؛ بنابراین مقایسه بین برندی امکان‌پذیر نیست و لیست تک‌برند نمایش داده می‌شود. هیچ قیمتی برای برندهای دیگر حدس زده نمی‌شود.'
                            : '${faDigits(withData.length)} برند دارای لیست تأییدشده در مقایسه شرکت کرده‌اند. ارزان‌ترین قیمت هر سایز در هر برند از میان ستون‌های قیمت محاسبه شده است.',
                        icon: Icons.info_outline_rounded,
                        color: AppColors.info,
                      ),
                      const SizedBox(height: 12),
                      GlassCard(
                        padding: const EdgeInsets.fromLTRB(12, 8, 12, 8),
                        radius: 16,
                        child: DropdownButtonHideUnderline(
                          child: DropdownButton<String>(
                            value: selectedCategory,
                            isExpanded: true,
                            dropdownColor: AppColors.surfaceHigher,
                            icon: const Icon(
                              Icons.expand_more_rounded,
                              color: AppColors.textMid,
                            ),
                            items: categoryIds
                                .map(
                                  (id) => DropdownMenuItem(
                                    value: id,
                                    child: Text(
                                      catalogs
                                          .expand((c) => c.categories)
                                          .firstWhere((c) => c.id == id)
                                          .title,
                                      overflow: TextOverflow.ellipsis,
                                      style: const TextStyle(
                                        fontFamily: 'Vazirmatn',
                                        fontSize: 12.5,
                                      ),
                                    ),
                                  ),
                                )
                                .toList(growable: false),
                            onChanged: (value) =>
                                setState(() => _categoryId = value),
                          ),
                        ),
                      ),
                      const SizedBox(height: 10),
                      Wrap(
                        spacing: 7,
                        runSpacing: 6,
                        children: withData
                            .map(
                              (brand) => AppChip(
                                label: brand.name,
                                icon: Icons.verified_rounded,
                                color: colorFromHex(brand.colorHex),
                                dense: true,
                                selected: true,
                              ),
                            )
                            .toList(growable: false),
                      ),
                      const SizedBox(height: 12),
                      if (rows.isEmpty)
                        EmptyState(
                          icon: Icons.inventory_2_outlined,
                          title: 'قیمتی برای مقایسه در «$categoryTitle» نیست',
                          message: 'در این دسته‌بندی هنوز قیمت ثبت‌شده‌ای در لیست‌های تأییدشده وجود ندارد.',
                        )
                      else
                        ...rows.map((row) {
                          final cheapest = row.prices.values
                              .map((p) => p.price)
                              .reduce((a, b) => a < b ? a : b);
                          return Padding(
                            padding: const EdgeInsets.only(bottom: 9),
                            child: GlassCard(
                              padding: const EdgeInsets.all(12),
                              radius: 17,
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.stretch,
                                children: [
                                  Row(
                                    children: [
                                      Container(
                                        padding: const EdgeInsets.symmetric(
                                          horizontal: 9,
                                          vertical: 4,
                                        ),
                                        decoration: BoxDecoration(
                                          color: AppColors.blue500.withValues(
                                            alpha: 0.12,
                                          ),
                                          borderRadius: BorderRadius.circular(
                                            9,
                                          ),
                                        ),
                                        child: Text(
                                          'سایز ${row.size}',
                                          textDirection: TextDirection.ltr,
                                          style: const TextStyle(
                                            fontFamily: 'Vazirmatn',
                                            fontSize: 11.6,
                                            fontWeight: FontWeight.w800,
                                            color: AppColors.blue200,
                                          ),
                                        ),
                                      ),
                                      const SizedBox(width: 8),
                                      if (row.prices.values.any(
                                        (p) => p.variant.isRange,
                                      ))
                                        const StatusBadge(
                                          label: 'بازه سایز',
                                          tone: BadgeTone.warning,
                                        ),
                                    ],
                                  ),
                                  const SizedBox(height: 8),
                                  ...withData.map((brand) {
                                    final entry = row.prices[brand.slug];
                                    if (entry == null) {
                                      return Padding(
                                        padding: const EdgeInsets.symmetric(
                                          vertical: 4,
                                        ),
                                        child: Row(
                                          children: [
                                            BrandAvatar(
                                              name: brand.name,
                                              colorHex: brand.colorHex,
                                              size: 25,
                                            ),
                                            const SizedBox(width: 7),
                                            Expanded(
                                              child: Text(
                                                brand.name,
                                                style: Theme.of(context)
                                                    .textTheme
                                                    .bodySmall
                                                    ?.copyWith(fontSize: 11),
                                              ),
                                            ),
                                            Text(
                                              'قیمت ثبت نشده',
                                              style: Theme.of(context)
                                                  .textTheme
                                                  .labelSmall
                                                  ?.copyWith(
                                                    color: AppColors.textLow,
                                                  ),
                                            ),
                                          ],
                                        ),
                                      );
                                    }
                                    final isCheapest = cheapest == entry.price;
                                    return Container(
                                      margin: const EdgeInsets.only(top: 5),
                                      padding: const EdgeInsets.symmetric(
                                        horizontal: 8,
                                        vertical: 7,
                                      ),
                                      decoration: BoxDecoration(
                                        color: isCheapest
                                            ? AppColors.success.withValues(
                                                alpha: 0.08,
                                              )
                                            : Colors.white.withValues(
                                                alpha: 0.025,
                                              ),
                                        borderRadius: BorderRadius.circular(11),
                                        border: Border.all(
                                          color: isCheapest
                                              ? AppColors.success.withValues(
                                                  alpha: 0.28,
                                                )
                                              : AppColors.border,
                                          width: 0.7,
                                        ),
                                      ),
                                      child: Row(
                                        children: [
                                          BrandAvatar(
                                            name: brand.name,
                                            colorHex: brand.colorHex,
                                            size: 25,
                                          ),
                                          const SizedBox(width: 7),
                                          Expanded(
                                            child: Column(
                                              crossAxisAlignment:
                                                  CrossAxisAlignment.start,
                                              children: [
                                                Text(
                                                  brand.name,
                                                  maxLines: 1,
                                                  overflow:
                                                      TextOverflow.ellipsis,
                                                  style: Theme.of(context)
                                                      .textTheme
                                                      .labelSmall
                                                      ?.copyWith(
                                                        color: AppColors
                                                            .silverBright,
                                                        fontSize: 10.6,
                                                        fontWeight:
                                                            FontWeight.w600,
                                                      ),
                                                ),
                                                if (entry
                                                        .variant
                                                        .note
                                                        .isNotEmpty ||
                                                    entry.variant.isRange)
                                                  Text(
                                                    entry.variant.isRange
                                                        ? 'بازه: ${entry.variant.rangeFrom} تا ${entry.variant.rangeTo}'
                                                        : entry.variant.note,
                                                    maxLines: 1,
                                                    overflow:
                                                        TextOverflow.ellipsis,
                                                    style: Theme.of(context)
                                                        .textTheme
                                                        .labelSmall
                                                        ?.copyWith(
                                                          color:
                                                              AppColors.textLow,
                                                          fontSize: 10.5,
                                                        ),
                                                  ),
                                              ],
                                            ),
                                          ),
                                          const SizedBox(width: 6),
                                          Column(
                                            crossAxisAlignment:
                                                CrossAxisAlignment.end,
                                            children: [
                                              Text(
                                                '${formatNumber(entry.price)} تومان',
                                                style: Theme.of(context)
                                                    .textTheme
                                                    .labelMedium
                                                    ?.copyWith(
                                                      color: isCheapest
                                                          ? AppColors.success
                                                          : AppColors.goldText,
                                                      fontWeight:
                                                          FontWeight.w800,
                                                      fontSize: 11.4,
                                                    ),
                                              ),
                                              if (isCheapest &&
                                                  row.prices.length > 1)
                                                Text(
                                                  'کم‌ترین قیمت',
                                                  style: Theme.of(context)
                                                      .textTheme
                                                      .labelSmall
                                                      ?.copyWith(
                                                        color:
                                                            AppColors.success,
                                                        fontSize: 10.5,
                                                      ),
                                                ),
                                            ],
                                          ),
                                        ],
                                      ),
                                    );
                                  }),
                                ],
                              ),
                            ),
                          );
                        }),
                      const SizedBox(height: 8),
                      Text(
                        'مقایسه بر اساس کم‌ترین قیمت ثبت‌شده در ستون‌های هر سایز است؛ نوع (درزدار/مانیسمان) را در صفحه کالا ببینید. قیمت‌ها بدون احتساب مالیات و حمل است.',
                        style: Theme.of(context).textTheme.labelSmall?.copyWith(
                          color: AppColors.textLow,
                          fontSize: 10.5,
                          height: 1.7,
                        ),
                      ),
                    ],
                  ],
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _ComparePrice {
  const _ComparePrice({
    required this.price,
    required this.variant,
    required this.category,
  });
  final int price;
  final CatalogVariant variant;
  final CatalogCategory category;
}

class _CompareRow {
  const _CompareRow({required this.size, required this.prices});
  final String size;
  final Map<String, _ComparePrice> prices;
}
