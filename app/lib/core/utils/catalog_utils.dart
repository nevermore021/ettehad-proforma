import '../models/models.dart';

class CatalogPriceOption {
  const CatalogPriceOption({required this.column, this.price});
  final PriceColumn column;
  final int? price;
}

List<CatalogPriceOption> priceOptionsFor(
  CatalogCategory category,
  CatalogVariant variant,
) {
  return category.columns
      .map(
        (column) => CatalogPriceOption(
          column: column,
          price: variant.prices[column.key],
        ),
      )
      .toList(growable: false);
}

CatalogPriceOption? firstAvailablePrice(
  CatalogCategory category,
  CatalogVariant variant,
) {
  for (final option in priceOptionsFor(category, variant)) {
    if (option.price != null && option.price! > 0) return option;
  }
  return null;
}

/// Builds a snapshot item at the exact catalog price. The caller must pass an
/// option with a verified non-null price; unpriced items are never invented.
InvoiceItem invoiceItemFromCatalog({
  required Catalog catalog,
  required Brand? brand,
  required CatalogCategory category,
  required CatalogVariant variant,
  required CatalogPriceOption option,
  int quantity = 1,
}) {
  final price = option.price ?? 0;
  // `bag_count` means different things per brand/document: cartons for the
  // Iran Ettehad list, packs for Azin, boxes for Newpipe fittings and metres
  // per roll/pack for pipes. Prefer the document's own packaging note.
  final brandSlug = brand?.slug.isNotEmpty == true
      ? brand!.slug
      : catalog.brandId;
  final hasPrintedPackaging =
      variant.note.contains('بسته‌بندی') || variant.note.contains('بسته بندی');
  String? packLabel;
  if (variant.bagCount != null && !hasPrintedPackaging) {
    if (category.unit.trim() == 'متر') {
      packLabel = 'متراژ در بسته: ${variant.bagCount} متر';
    } else if (brandSlug == 'newpipe') {
      packLabel = 'تعداد در جعبه: ${variant.bagCount}';
    } else if (brandSlug == 'azin') {
      packLabel = 'تعداد در بسته: ${variant.bagCount}';
    } else {
      packLabel = 'تعداد در کارتن: ${variant.bagCount}';
    }
  }
  final notes = <String>[
    if (variant.note.trim().isNotEmpty) variant.note.trim(),
    if (variant.isRange &&
        (variant.rangeFrom ?? '').isNotEmpty &&
        (variant.rangeTo ?? '').isNotEmpty)
      'بازه سایز: ${variant.rangeFrom} تا ${variant.rangeTo}',
    if (packLabel != null) packLabel,
  ];
  return InvoiceItem(
    description: category.title,
    size: variant.size,
    spec: option.column.label,
    quantity: quantity < 1 ? 1 : quantity,
    unit: category.unit.trim().isEmpty ? 'عدد' : category.unit.trim(),
    unitPrice: price,
    catalogId: variant.id,
    note: notes.join(' • '),
    brandId: brand?.slug.isNotEmpty == true ? brand!.slug : catalog.brandId,
    brandName: brand?.name.isNotEmpty == true ? brand!.name : catalog.brand,
    needsReview: price <= 0,
  );
}

String categorySearchText(CatalogCategory category) =>
    '${category.title} ${category.titleEn} ${category.description}';
