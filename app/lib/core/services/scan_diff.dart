import '../models/models.dart';
import 'invoice_parser.dart';
import 'scan_service.dart';

/// One changed document-level or row-level field between two scan attempts.
class ScanFieldDiff {
  const ScanFieldDiff({
    required this.field,
    required this.label,
    required this.previous,
    required this.current,
  });

  final String field;
  final String label;
  final String previous;
  final String current;

  bool get changed => previous.trim() != current.trim();

  Map<String, dynamic> toJson() => {
    'field': field,
    'label': label,
    'previous': previous,
    'current': current,
  };
}

/// Difference for one aligned item row. A row present only on one side is
/// reported as added/removed instead of being silently paired.
class ScanRowDiff {
  const ScanRowDiff({
    required this.index,
    required this.label,
    required this.changes,
    this.previousItem,
    this.currentItem,
  });

  final int index;
  final String label;
  final List<ScanFieldDiff> changes;
  final Map<String, dynamic>? previousItem;
  final Map<String, dynamic>? currentItem;

  bool get added => previousItem == null && currentItem != null;
  bool get removed => previousItem != null && currentItem == null;
  bool get changed =>
      added ||
      removed ||
      changes.any((change) => change.changed);

  Map<String, dynamic> toJson() => {
    'index': index,
    'label': label,
    'added': added,
    'removed': removed,
    'changed': changed,
    'changes': changes.map((change) => change.toJson()).toList(),
    'previous': previousItem,
    'current': currentItem,
  };
}

/// Human-readable, deterministic comparison between two extraction attempts
/// (for the review screen's "compare with previous" and history detail).
class ScanDiff {
  const ScanDiff({
    required this.documentChanges,
    required this.rows,
    required this.previousItemCount,
    required this.currentItemCount,
    required this.previousTotal,
    required this.currentTotal,
    required this.previousConfidence,
    required this.currentConfidence,
    this.previousLabel = '',
    this.currentLabel = '',
  });

  final List<ScanFieldDiff> documentChanges;
  final List<ScanRowDiff> rows;
  final int previousItemCount;
  final int currentItemCount;
  final int previousTotal;
  final int currentTotal;
  final double previousConfidence;
  final double currentConfidence;

  /// Optional model labels (used when comparing [ScanOutcome]s).
  final String previousLabel;
  final String currentLabel;

  bool get hasChanges =>
      documentChanges.any((change) => change.changed) ||
      rows.any((row) => row.changed) ||
      previousItemCount != currentItemCount;

  List<ScanFieldDiff> get changedDocumentFields =>
      documentChanges.where((change) => change.changed).toList();

  int get changedRowCount => rows.where((row) => row.changed).length;

  /// Short Persian summary suitable for a compare banner.
  String get summary {
    if (!hasChanges) return 'نتیجه این تلاش با تلاش قبلی یکسان است.';
    final parts = <String>[];
    if (previousItemCount != currentItemCount) {
      parts.add(
        'تعداد اقلام از ${fa(previousItemCount)} به ${fa(currentItemCount)} تغییر کرد',
      );
    }
    final fields = changedDocumentFields;
    if (fields.isNotEmpty) {
      parts.add(
        'تغییر در ${fields.map((field) => field.label).join('، ')}',
      );
    }
    if (changedRowCount > 0) {
      parts.add('${fa(changedRowCount)} ردیف تغییر کرد');
    }
    return parts.join('؛ ');
  }

  Map<String, dynamic> toJson() => {
    'document_changes': documentChanges
        .where((change) => change.changed)
        .map((change) => change.toJson())
        .toList(),
    'rows': rows.map((row) => row.toJson()).toList(),
    'previous_item_count': previousItemCount,
    'current_item_count': currentItemCount,
    'previous_total': previousTotal,
    'current_total': currentTotal,
    'previous_confidence': previousConfidence,
    'current_confidence': currentConfidence,
    'previous_label': previousLabel,
    'current_label': currentLabel,
    'has_changes': hasChanges,
    'summary': summary,
  };

  static ScanDiff compareJson(
    Map<String, dynamic> previous,
    Map<String, dynamic> current, {
    String previousLabel = '',
    String currentLabel = '',
  }) => compare(
    ExtractionResult.fromJson(previous),
    ExtractionResult.fromJson(current),
    previousLabel: previousLabel,
    currentLabel: currentLabel,
  );

  static ScanDiff compareOutcomes(
    ScanOutcome previous,
    ScanOutcome current,
  ) {
    final base = compare(
      previous.result,
      current.result,
      previousLabel: _modelLabel(previous),
      currentLabel: _modelLabel(current),
    );
    final changes = <ScanFieldDiff>[
      ScanFieldDiff(
        field: 'used_model',
        label: 'مدل استفاده‌شده',
        previous: previous.usedModel ?? '',
        current: current.usedModel ?? '',
      ),
      ScanFieldDiff(
        field: 'requested_model',
        label: 'مدل درخواستی',
        previous: previous.requestedModel ?? '',
        current: current.requestedModel ?? '',
      ),
      if ((previous.verificationStatus) != (current.verificationStatus))
        ScanFieldDiff(
          field: 'verification_status',
          label: 'وضعیت تأیید',
          previous: previous.verificationStatus,
          current: current.verificationStatus,
        ),
    ];
    return ScanDiff(
      documentChanges: [...changes, ...base.documentChanges],
      rows: base.rows,
      previousItemCount: base.previousItemCount,
      currentItemCount: base.currentItemCount,
      previousTotal: base.previousTotal,
      currentTotal: base.currentTotal,
      previousConfidence: base.previousConfidence,
      currentConfidence: base.currentConfidence,
      previousLabel: base.previousLabel,
      currentLabel: base.currentLabel,
    );
  }

  static String _modelLabel(ScanOutcome outcome) =>
      outcome.usedModel ??
      outcome.requestedModel ??
      outcome.aiEngine ??
      outcome.ocrEngine;

  static ScanDiff compare(
    ExtractionResult previous,
    ExtractionResult current, {
    String previousLabel = '',
    String currentLabel = '',
  }) {
    final documentChanges = <ScanFieldDiff>[
      ScanFieldDiff(
        field: 'invoice_number',
        label: 'شماره فاکتور',
        previous: previous.invoiceNumber,
        current: current.invoiceNumber,
      ),
      ScanFieldDiff(
        field: 'date',
        label: 'تاریخ',
        previous: previous.documentDate ?? '',
        current: current.documentDate ?? '',
      ),
      ScanFieldDiff(
        field: 'seller_name',
        label: 'نام فروشنده',
        previous: previous.sellerName,
        current: current.sellerName,
      ),
      ScanFieldDiff(
        field: 'customer_name',
        label: 'نام خریدار',
        previous: previous.customer.name,
        current: current.customer.name,
      ),
      ScanFieldDiff(
        field: 'customer_phone',
        label: 'تلفن خریدار',
        previous: previous.customer.phone,
        current: current.customer.phone,
      ),
      ScanFieldDiff(
        field: 'customer_address',
        label: 'آدرس خریدار',
        previous: previous.customer.address,
        current: current.customer.address,
      ),
      ScanFieldDiff(
        field: 'currency',
        label: 'واحد پول',
        previous: previous.currency,
        current: current.currency,
      ),
      ScanFieldDiff(
        field: 'subtotal',
        label: 'جمع اقلام',
        previous: previous.items
            .fold<int>(0, (sum, item) => sum + item.quantity * item.unitPrice)
            .toString(),
        current: current.items
            .fold<int>(0, (sum, item) => sum + item.quantity * item.unitPrice)
            .toString(),
      ),
      ScanFieldDiff(
        field: 'discount',
        label: 'تخفیف',
        previous: previous.discountType == 'percent'
            ? '${previous.discountValue}٪'
            : previous.discountValue.toString(),
        current: current.discountType == 'percent'
            ? '${current.discountValue}٪'
            : current.discountValue.toString(),
      ),
      ScanFieldDiff(
        field: 'tax_percent',
        label: 'درصد مالیات',
        previous: _num(previous.taxPercent),
        current: _num(current.taxPercent),
      ),
      ScanFieldDiff(
        field: 'shipping',
        label: 'هزینه حمل',
        previous: previous.shipping.toString(),
        current: current.shipping.toString(),
      ),
      ScanFieldDiff(
        field: 'total',
        label: 'جمع نهایی',
        previous: _computedTotal(previous).toString(),
        current: _computedTotal(current).toString(),
      ),
      ScanFieldDiff(
        field: 'confidence',
        label: 'درصد اطمینان',
        previous: _percent(previous.confidence),
        current: _percent(current.confidence),
      ),
      ScanFieldDiff(
        field: 'needs_review',
        label: 'نیاز به بازبینی',
        previous: previous.needsReview ? 'بله' : 'خیر',
        current: current.needsReview ? 'بله' : 'خیر',
      ),
    ];

    final maxRows = previous.items.length > current.items.length
        ? previous.items.length
        : current.items.length;
    final rows = <ScanRowDiff>[];
    for (var i = 0; i < maxRows; i++) {
      final oldItem = i < previous.items.length ? previous.items[i] : null;
      final newItem = i < current.items.length ? current.items[i] : null;
      final label = 'ردیف ${fa(i + 1)}';
      if (oldItem == null) {
        rows.add(
          ScanRowDiff(
            index: i,
            label: label,
            changes: const [],
            currentItem: newItem?.toJson(),
          ),
        );
        continue;
      }
      if (newItem == null) {
        rows.add(
          ScanRowDiff(
            index: i,
            label: label,
            changes: const [],
            previousItem: oldItem.toJson(),
          ),
        );
        continue;
      }
      rows.add(
        ScanRowDiff(
          index: i,
          label: label,
          previousItem: oldItem.toJson(),
          currentItem: newItem.toJson(),
          changes: [
            ScanFieldDiff(
              field: 'description',
              label: 'نام کالا',
              previous: oldItem.description,
              current: newItem.description,
            ),
            ScanFieldDiff(
              field: 'product_code',
              label: 'کد کالا',
              previous: oldItem.productCode,
              current: newItem.productCode,
            ),
            ScanFieldDiff(
              field: 'size',
              label: 'سایز',
              previous: oldItem.size,
              current: newItem.size,
            ),
            ScanFieldDiff(
              field: 'spec',
              label: 'مشخصه',
              previous: oldItem.spec,
              current: newItem.spec,
            ),
            ScanFieldDiff(
              field: 'quantity',
              label: 'تعداد',
              previous: oldItem.quantity.toString(),
              current: newItem.quantity.toString(),
            ),
            ScanFieldDiff(
              field: 'unit',
              label: 'واحد',
              previous: oldItem.unit,
              current: newItem.unit,
            ),
            ScanFieldDiff(
              field: 'unit_price',
              label: 'قیمت واحد',
              previous: oldItem.unitPrice.toString(),
              current: newItem.unitPrice.toString(),
            ),
            ScanFieldDiff(
              field: 'total',
              label: 'جمع ردیف',
              previous: oldItem.total.toString(),
              current: newItem.total.toString(),
            ),
            ScanFieldDiff(
              field: 'page',
              label: 'صفحه',
              previous: oldItem.page?.toString() ?? '',
              current: newItem.page?.toString() ?? '',
            ),
            ScanFieldDiff(
              field: 'row',
              label: 'شماره ردیف',
              previous: oldItem.row?.toString() ?? '',
              current: newItem.row?.toString() ?? '',
            ),
            ScanFieldDiff(
              field: 'needs_review',
              label: 'نیاز به بازبینی',
              previous: oldItem.needsReview ? 'بله' : 'خیر',
              current: newItem.needsReview ? 'بله' : 'خیر',
            ),
          ],
        ),
      );
    }

    return ScanDiff(
      documentChanges: documentChanges,
      rows: rows,
      previousItemCount: previous.items.length,
      currentItemCount: current.items.length,
      previousTotal: _computedTotal(previous),
      currentTotal: _computedTotal(current),
      previousConfidence: previous.confidence,
      currentConfidence: current.confidence,
      previousLabel: previousLabel.isEmpty ? previous.engine : previousLabel,
      currentLabel: currentLabel.isEmpty ? current.engine : currentLabel,
    );
  }

  static int _computedTotal(ExtractionResult result) => InvoiceTotals.calculate(
    items: result.items,
    discountValue: result.discountValue,
    discountType: result.discountType,
    taxPercent: result.taxPercent,
    shipping: result.shipping,
  ).total;

  static String _num(double value) =>
      value == value.roundToDouble() ? value.round().toString() : value.toString();

  static String _percent(double value) => value <= 0
      ? 'نامشخص'
      : '${(value * 100).round()}٪';
}

String fa(int value) {
  const digits = ['۰', '۱', '۲', '۳', '۴', '۵', '۶', '۷', '۸', '۹'];
  return value.toString().split('').map((c) {
    final code = c.codeUnitAt(0) - 48;
    return code >= 0 && code <= 9 ? digits[code] : c;
  }).join();
}

/// Alias kept for callers/readers that expect the result type name.
typedef ScanDiffResult = ScanDiff;
