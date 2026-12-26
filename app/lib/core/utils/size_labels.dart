import '../services/size_engine.dart';
import 'formatters.dart';

/// Presentation label for an invoice item size in PDF and exports.
///
/// Official catalog items keep the plain `سایز: x` label. Manually entered
/// (non-catalog) sizes are shown verbatim, are never presented as an official
/// catalog size, and carry a review marker. A mathematical unit equivalent is
/// labelled as such and never described as a commercial equivalent.
class InvoiceSizeLabel {
  const InvoiceSizeLabel({
    required this.text,
    required this.needsReview,
    required this.custom,
  });

  final String text;
  final bool needsReview;
  final bool custom;
}

const _dimensionalKinds = <SizeKind>{
  SizeKind.nominalInch,
  SizeKind.millimetre,
  SizeKind.centimetre,
  SizeKind.fraction,
  SizeKind.combo,
};

String _trimNumber(double value) {
  if (value == value.roundToDouble()) return value.toStringAsFixed(0);
  return value
      .toStringAsFixed(2)
      .replaceFirst(RegExp(r'0+$'), '')
      .replaceFirst(RegExp(r'\.$'), '');
}

InvoiceSizeLabel buildInvoiceSizeLabel({
  required String size,
  required String catalogId,
  String? brandId,
}) {
  final trimmed = size.trim();
  if (trimmed.isEmpty) {
    return const InvoiceSizeLabel(text: '', needsReview: false, custom: false);
  }
  if (catalogId.trim().isNotEmpty) {
    return InvoiceSizeLabel(
      text: 'سایز: $trimmed',
      needsReview: false,
      custom: false,
    );
  }
  final parsed = parseSize(trimmed, brandId: brandId);
  if (parsed.ambiguous || parsed.kind == SizeKind.ambiguous) {
    return InvoiceSizeLabel(
      text: 'سایز: $trimmed (سایز مبهم — تأیید لازم)',
      needsReview: true,
      custom: true,
    );
  }
  if (_dimensionalKinds.contains(parsed.kind)) {
    final mm = parsed.preferred.valueMm;
    final equivalent = mm == null
        ? ''
        : '؛ معادل ریاضی ${faDigits(_trimNumber(mm))} میلی‌متر (معادل تجاری نیست)';
    return InvoiceSizeLabel(
      text: 'سایز: $trimmed (سایز سفارشی — تأیید لازم$equivalent)',
      needsReview: true,
      custom: true,
    );
  }
  return InvoiceSizeLabel(
    text: 'سایز: $trimmed (سایز سفارشی/غیرکاتالوگی — تأیید لازم)',
    needsReview: true,
    custom: true,
  );
}
