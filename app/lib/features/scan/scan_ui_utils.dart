// Pure presentation helpers for the V4 scan/review/history UI.
//
// This file deliberately contains no Flutter imports so the label mapping and
// the comparison diff can be reasoned about (and tested) without a widget
// tree. It never invents data: a missing bbox, verification status or model is
// rendered as "not provided", never as a fake positive state.
import '../../core/models/models.dart';
import '../../core/services/invoice_parser.dart';
import '../../core/services/scan_service.dart';
import '../../core/utils/formatters.dart';

/// Human label for the server-assigned role of a model.
String scanModelRoleLabel(String role) {
  return switch (role) {
    'primary' => 'مدل اصلی',
    'fallback' => 'جایگزین',
    'verifier' => 'بازبین',
    'optional' => 'اختیاری',
    _ => 'اختیاری',
  };
}

/// Short label used inside compact badges.
String scanModelRoleBadge(String role) {
  return switch (role) {
    'primary' => 'اصلی',
    'fallback' => 'جایگزین',
    'verifier' => 'بازبین',
    'optional' => 'اختیاری',
    _ => 'اختیاری',
  };
}

String scanSourceLabel(String source) {
  return switch (source) {
    'camera' => 'دوربین',
    'gallery' => 'گالری',
    'pdf' => 'PDF',
    _ => source.trim().isEmpty ? 'نامشخص' : source,
  };
}

String scanStatusLabel(String status) {
  return switch (status) {
    'completed' => 'موفق',
    'partial' => 'ناقص / با هشدار',
    'failed' => 'ناموفق',
    'cancelled' => 'لغو شده',
    _ => status.trim().isEmpty ? 'نامشخص' : status,
  };
}

/// Gateway verification status as a short Persian label. Unknown/empty
/// statuses are shown as "not recorded" rather than being treated as agreed.
String scanVerificationStatusLabel(String? status) {
  return switch ((status ?? '').trim()) {
    'agreed' => 'تأییدشده توسط مدل بازبین',
    'agreed_empty' => 'توافق روی خروجی خالی — نیازمند بازبینی',
    'disagreed' => 'اختلاف با مدل بازبین',
    'unavailable' => 'مدل بازبین در دسترس نبود',
    'not_needed' => 'بررسی مجدد لازم نبود',
    'disabled' => 'بررسی مجدد غیرفعال است',
    'skipped_same_model' => 'مدل بازبین هم‌مدل بود؛ بررسی انجام نشد',
    '' => 'وضعیت بررسی ثبت نشده است',
    _ => 'وضعیت بررسی: $status',
  };
}

/// True when a verification status must keep the "needs review" tone.
bool scanVerificationNeedsAttention(String? status) {
  return switch ((status ?? '').trim()) {
    'agreed' || 'not_needed' => false,
    _ => true,
  };
}

String scanEngineLabel(String engine) {
  final value = engine.trim();
  return switch (value) {
    'tesseract' => 'OCR داخلی Tesseract',
    'pdf-text' => 'متن مستقیم PDF',
    'pdf-ocr' => 'OCR داخلی PDF',
    'remote-ai' => 'هوش مصنوعی آنلاین',
    'remote-vision' => 'تحلیل تصویر با هوش مصنوعی آنلاین',
    '' => 'تحلیل خودکار',
    _ => value.startsWith('local') ? 'مدل محلی Gemma' : value,
  };
}

/// Name of a critical field reported by the verifier mismatch list.
String scanMismatchFieldLabel(String field) {
  final value = field.trim().toLowerCase();
  if (value.startsWith('item') && value.contains('.')) {
    final parts = value.split('.');
    final row = parts.length > 1 ? parts[1] : '';
    final fieldName = parts.length > 2 ? parts.sublist(2).join('.') : '';
    final rowLabel = _faNumber(int.tryParse(row) ?? 0);
    final label = switch (fieldName) {
      'product_code' || 'code' => 'کد کالا',
      'description' || 'name' => 'شرح',
      'quantity' || 'qty' => 'تعداد',
      'unit_price' => 'قیمت واحد',
      'total' => 'جمع ردیف',
      _ => fieldName.isEmpty ? 'قلم' : fieldName,
    };
    return 'قلم $rowLabel — $label';
  }
  return switch (value) {
    'currency' => 'واحد پول',
    'invoice_number' || 'number' => 'شماره فاکتور',
    'date' || 'document_date' => 'تاریخ',
    'total' => 'جمع کل',
    'payable' => 'مبلغ قابل پرداخت',
    'subtotal' => 'جمع اقلام',
    'item_count' || 'items_count' => 'تعداد اقلام',
    'items' => 'اقلام',
    _ => field,
  };
}

String _faNumber(int value) {
  const digits = ['۰', '۱', '۲', '۳', '۴', '۵', '۶', '۷', '۸', '۹'];
  return value
      .toString()
      .split('')
      .map((c) {
        final code = c.codeUnitAt(0) - 48;
        return code >= 0 && code <= 9 ? digits[code] : c;
      })
      .join();
}

/// Formats an ISO-ish timestamp safely; returns '' when it cannot be parsed.
String scanFormatTime(DateTime? time, {bool withTime = true}) {
  if (time == null) return '';
  return formatJalali(time, withTime: withTime);
}

/// Picks the image files that can actually be previewed. For a PDF, the core
/// fills `originalImagePaths` with the rasterized pages, so those are used
/// first; otherwise the processed JPEGs are shown instead of a blank box.
List<String> scanOriginalDisplayPaths(ScanOutcome outcome) {
  final originals = outcome.originalImagePaths
      .where((path) => _isImagePath(path))
      .toList(growable: false);
  if (originals.isNotEmpty) return originals;
  return outcome.processedImagePaths
      .where((path) => _isImagePath(path))
      .toList(growable: false);
}

List<String> scanProcessedDisplayPaths(ScanOutcome outcome) {
  return outcome.processedImagePaths
      .where((path) => _isImagePath(path))
      .toList(growable: false);
}

bool _isImagePath(String path) {
  final lower = path.trim().toLowerCase();
  return lower.endsWith('.jpg') ||
      lower.endsWith('.jpeg') ||
      lower.endsWith('.png') ||
      lower.endsWith('.webp');
}

/// Image to use when enlarging the original to show a row's bbox. Prefers the
/// page reported by the model when the page index maps to an available image.
String? scanBboxImagePath({
  required List<String> originalPaths,
  required List<String> processedPaths,
  int? page,
}) {
  final candidates = originalPaths.isNotEmpty ? originalPaths : processedPaths;
  if (candidates.isEmpty) return null;
  if (page != null && page >= 1 && page <= candidates.length) {
    return candidates[page - 1];
  }
  return candidates.first;
}

/// Total financial summary for an extraction, evaluated with the shared
/// integer-Toman engine so the review screen never invents a different total.
InvoiceTotals scanResultTotals(ExtractionResult result) =>
    InvoiceTotals.calculate(
      items: result.items,
      discountValue: result.discountValue,
      discountType: result.discountType,
      taxPercent: result.taxPercent,
      shipping: result.shipping,
    );

/// One changed field between two attempts (same row index).
class ScanFieldDiff {
  const ScanFieldDiff({
    required this.rowIndex,
    required this.label,
    required this.before,
    required this.after,
  });

  /// 0-based row index in the newer result.
  final int rowIndex;
  final String label;
  final String before;
  final String after;

  String get rowLabel => 'قلم ${_faNumber(rowIndex + 1)}';
}

/// Result of comparing two scan attempts (or two history entries).
class ScanDiffSummary {
  const ScanDiffSummary({
    required this.beforeItemCount,
    required this.afterItemCount,
    required this.beforeTotal,
    required this.afterTotal,
    required this.beforeConfidence,
    required this.afterConfidence,
    required this.beforeReviewCount,
    required this.afterReviewCount,
    required this.fields,
    this.beforeModel,
    this.afterModel,
  });

  final int beforeItemCount;
  final int afterItemCount;
  final int? beforeTotal;
  final int? afterTotal;
  final double beforeConfidence;
  final double afterConfidence;
  final int beforeReviewCount;
  final int afterReviewCount;
  final List<ScanFieldDiff> fields;
  final String? beforeModel;
  final String? afterModel;

  bool get itemCountChanged => beforeItemCount != afterItemCount;
  bool get totalChanged => beforeTotal != afterTotal;
  bool get confidenceChanged =>
      (beforeConfidence - afterConfidence).abs() >= 0.0005;
  bool get reviewCountChanged => beforeReviewCount != afterReviewCount;
  bool get hasFieldChanges => fields.isNotEmpty;
  bool get hasAnyChange =>
      itemCountChanged ||
      totalChanged ||
      confidenceChanged ||
      reviewCountChanged ||
      hasFieldChanges;
}

String _trimmed(String value) => value.trim();

/// Compares two normalized results field by field for a readable diff.
///
/// Rows are aligned by index (the server assigns row order); a change in the
/// number of items is reported separately. Values are never auto-applied.
ScanDiffSummary buildScanDiff({
  required ExtractionResult before,
  required ExtractionResult after,
  String? beforeModel,
  String? afterModel,
}) {
  final fields = <ScanFieldDiff>[];
  final shared = before.items.length < after.items.length
      ? before.items.length
      : after.items.length;
  for (var i = 0; i < shared; i++) {
    final old = before.items[i];
    final now = after.items[i];
    void add(String label, String oldValue, String newValue) {
      if (oldValue == newValue) return;
      fields.add(
        ScanFieldDiff(
          rowIndex: i,
          label: label,
          before: oldValue.isEmpty ? '—' : oldValue,
          after: newValue.isEmpty ? '—' : newValue,
        ),
      );
    }

    add('شرح', _trimmed(old.description), _trimmed(now.description));
    add('کد کالا', _trimmed(old.productCode), _trimmed(now.productCode));
    add('سایز', _trimmed(old.size), _trimmed(now.size));
    if (old.quantity != now.quantity) {
      add('تعداد', _faNumber(old.quantity), _faNumber(now.quantity));
    }
    if (_trimmed(old.unit) != _trimmed(now.unit)) {
      add('واحد', _trimmed(old.unit), _trimmed(now.unit));
    }
    if (old.unitPrice != now.unitPrice) {
      add(
        'قیمت واحد',
        '${formatNumber(old.unitPrice)} تومان',
        '${formatNumber(now.unitPrice)} تومان',
      );
    }
    if (old.total != now.total) {
      add(
        'جمع ردیف',
        '${formatNumber(old.total)} تومان',
        '${formatNumber(now.total)} تومان',
      );
    }
  }
  return ScanDiffSummary(
    beforeItemCount: before.items.length,
    afterItemCount: after.items.length,
    beforeTotal: before.extractedTotal,
    afterTotal: after.extractedTotal,
    beforeConfidence: before.confidence,
    afterConfidence: after.confidence,
    beforeReviewCount: before.reviewCount,
    afterReviewCount: after.reviewCount,
    fields: List<ScanFieldDiff>.unmodifiable(fields),
    beforeModel: beforeModel,
    afterModel: afterModel,
  );
}

/// Extracts the list of gateway attempts from an outcome/entry map.
List<Map<String, dynamic>> scanGatewayAttempts(Map<String, dynamic>? gateway) {
  if (gateway == null) return const [];
  final raw = gateway['attempts'];
  if (raw is! List) return const [];
  return raw
      .whereType<Map>()
      .map((entry) => Map<String, dynamic>.from(entry))
      .toList(growable: false);
}
