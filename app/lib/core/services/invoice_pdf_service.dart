import 'dart:io';
import 'dart:typed_data';

import 'package:flutter/services.dart' show rootBundle;
import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';
import 'package:pdf/pdf.dart';
import 'package:pdf/widgets.dart' as pw;
import 'package:qr/qr.dart';

import '../models/models.dart';
import '../utils/formatters.dart';
import '../utils/size_labels.dart';

/// Builds the Persian proforma PDF **only from the immutable invoice snapshot**
/// returned by the server. It never recalculates prices or totals and never
/// reads live price-list data.
///
/// Snapshot contract (all read from the [Invoice], never from the live
/// `brand` / `catalog` arguments):
/// * `invoice.number`, `invoice.revision`, `invoice.isCurrent`, `invoice.id`
/// * `invoice.brandName` (goods brand) and `invoice.priceListVersion`
/// * `invoice.meta['price_list_no']`, `['price_list_date']`, `['active_source']`
/// * `invoice.meta['seller_name']` / `['seller']` (falls back to the service's
///   configured seller label, which is not live catalog data)
/// * `invoice.meta['verify_url']` / `['verify_token']` for the QR payload
///
/// The `brand` and `catalog` parameters of [build]/[save] are kept only for
/// backwards compatibility with existing callers and are intentionally
/// ignored. Updating a catalog can therefore never change a regenerated PDF.
class InvoicePdfService {
  InvoicePdfService({
    Future<Directory> Function()? tempDirProvider,
    this.sellerName = 'آذین نیو پایپ ایران',
  }) : _tempDirProvider = tempDirProvider ?? getTemporaryDirectory;

  final Future<Directory> Function() _tempDirProvider;

  /// Seller label used when the invoice snapshot has no `meta['seller_name']`.
  /// Not live catalog/brand data; the snapshot value always wins.
  final String sellerName;

  // ---------------------------------------------------------------------------
  // Layout + snapshot constants
  // ---------------------------------------------------------------------------

  static const PdfPageFormat pageFormat = PdfPageFormat.a4;
  static const pw.EdgeInsets pageMargin = pw.EdgeInsets.fromLTRB(
    28,
    26,
    28,
    28,
  );

  /// Backend permits up to 500 items. Even a worst-case page holds ~10 rows,
  /// so 300 pages leaves a wide safety margin (the pdf package defaults to 20
  /// and throws `PdfTooBigPageException` above it).
  static const int maxPages = 300;

  /// Base public verification endpoint. The backend computes the token as
  /// HMAC-SHA256(`<id>|<number>`) and returns it in `meta.verify_url`; this
  /// base is used only to rebuild the URL when only `verify_token` is present.
  static const String verifyEndpoint =
      'https://mohsenfathiai.ir/wp-json/azin/v1/verify/invoice';

  /// Per-cell text ceilings. They guarantee that a single table row can never
  /// be taller than one A4 content area (Table rows are atomic and cannot be
  /// split by the pdf package). The full text stays in the invoice record.
  static const int maxDescriptionChars = 800;
  static const int maxSpecChars = 400;
  static const int maxNoteChars = 320;
  static const int maxShortFieldChars = 120;
  static const int maxUnitChars = 50;

  /// Display-only ceilings for buyer fields. The invoice snapshot keeps the
  /// complete values (the API accepts a 2000-char multi-line address); the PDF
  /// shows a flattened, bounded subject so the buyer/document row can never
  /// grow past one page.
  static const int maxCustomerNameChars = 190;
  static const int maxCustomerPhoneChars = 60;
  static const int maxCustomerAddressChars = 400;

  static const _navy = PdfColor.fromInt(0xFF06142E);
  static const _navySoft = PdfColor.fromInt(0xFF0D2850);
  static const _gold = PdfColor.fromInt(0xFFC7953E);
  static const _blueSoft = PdfColor.fromInt(0xFFEAF3FF);
  static const _text = PdfColor.fromInt(0xFF12243F);
  static const _muted = PdfColor.fromInt(0xFF5C6B80);
  static const _line = PdfColor.fromInt(0xFFD7E1EE);
  static const _rowAlt = PdfColor.fromInt(0xFFF7FAFE);
  static const _archive = PdfColor.fromInt(0xFFB42318);
  static const _archiveSoft = PdfColor.fromInt(0xFFFDECEA);
  static const _white = PdfColors.white;

  // ---------------------------------------------------------------------------
  // Snapshot accessors (pure, testable, no live catalog access)
  // ---------------------------------------------------------------------------

  static String _metaText(Invoice invoice, List<String> keys) {
    for (final key in keys) {
      final value = invoice.meta[key];
      if (value is String) {
        final text = value.trim();
        if (text.isNotEmpty) return text;
      } else if (value is num) {
        return value.toString();
      }
    }
    return '';
  }

  static String _firstNonEmpty(Iterable<String> values) {
    for (final value in values) {
      final text = value.trim();
      if (text.isNotEmpty) return text;
    }
    return '';
  }

  /// Price-list number snapshotted on the invoice. Falls back to the
  /// server-owned `priceListVersion`, never to the live catalog.
  static String snapshotListNo(Invoice invoice) => _firstNonEmpty([
    _metaText(invoice, const ['price_list_no', 'list_no', 'price_list_number']),
    invoice.priceListVersion,
  ]);

  /// Price-list version snapshotted on the invoice.
  static String snapshotListVersion(Invoice invoice) => _firstNonEmpty([
    _metaText(invoice, const ['price_list_version', 'list_version']),
    invoice.priceListVersion,
  ]);

  /// Raw price-list date as stored on the invoice snapshot (may be ISO,
  /// Jalali, or empty for legacy documents).
  static String snapshotListDateRaw(Invoice invoice) =>
      _metaText(invoice, const ['price_list_date', 'list_date', 'source_date']);

  /// Price-list date rendered for the document: ISO dates become Jalali with
  /// Persian digits; already-Jalali text is only digit-normalised.
  static String snapshotListDate(Invoice invoice) {
    final raw = snapshotListDateRaw(invoice);
    if (raw.isEmpty) return '';
    final iso = DateTime.tryParse(raw);
    if (iso != null) return formatJalali(iso);
    return faDigits(raw);
  }

  /// Human-readable snapshot source (`active_source`): `db`, `bundled`, ...
  static String snapshotActiveSource(Invoice invoice) {
    final raw = _metaText(invoice, const ['active_source', 'price_source']);
    switch (raw) {
      case 'db':
        return 'پایگاه داده (db)';
      case 'bundled':
        return 'لیست همراه اپ (bundled)';
      case 'uploaded':
        return 'بارگذاری‌شده (uploaded)';
      default:
        return raw;
    }
  }

  /// Seller rendered on the document. A value snapshotted in the invoice meta
  /// always wins; otherwise the service-level configured label is used.
  static String snapshotSeller(Invoice invoice, String fallback) {
    final fromMeta = _metaText(invoice, const ['seller_name', 'seller']);
    if (fromMeta.isNotEmpty) return fromMeta;
    final trimmed = fallback.trim();
    return trimmed.isEmpty ? 'آذین نیو پایپ ایران' : trimmed;
  }

  /// Optional source fingerprint captured at issuance.
  static String snapshotSourceHash(Invoice invoice) => _metaText(
    invoice,
    const ['source_sha256', 'source_hash', 'price_source_sha256'],
  );

  /// Server-owned document number (or a clear draft label).
  static String snapshotNumber(Invoice invoice) {
    final number = invoice.number.trim();
    return number.isEmpty ? 'پیش‌نویس' : number;
  }

  /// Revision label, e.g. «نسخه ۲».
  static String snapshotRevisionLabel(Invoice invoice) =>
      'نسخه ${faDigits(invoice.revision)}';

  /// The date shown as the issue date. Snapshot dates only (no `DateTime.now`
  /// so the same invoice always renders the same document).
  static DateTime? snapshotIssuedAt(Invoice invoice) =>
      invoice.issuedAt ?? invoice.createdAt;

  /// Value encoded in the verification QR (deterministic for a given invoice):
  ///
  /// 1. `meta['verify_url']` — backend-computed per-revision URL with HMAC token.
  /// 2. `meta['verify_token']` — rebuild the same public verify URL.
  /// 3. Self-contained fallback: `AZIN|<number>|R<revision>|<total>|<YYYY-MM-DD>`
  ///    (the date is omitted when the invoice has no snapshot date).
  static String verificationPayload(Invoice invoice) {
    final verifyUrl = _metaText(invoice, const ['verify_url']);
    if (verifyUrl.isNotEmpty) return verifyUrl;
    final token = _metaText(invoice, const ['verify_token']);
    if (token.isNotEmpty && invoice.id > 0) {
      return '$verifyEndpoint/${invoice.id}?token=$token';
    }
    final number = invoice.number.trim();
    final identifier = number.isEmpty ? 'DRAFT-${invoice.id}' : number;
    final date = _isoDate(snapshotIssuedAt(invoice));
    return 'AZIN|$identifier|R${invoice.revision}|${invoice.total}|${date ?? ''}';
  }

  /// QR matrix for [verificationPayload] (error correction level M).
  /// Exposed so tests can validate determinism and so the PDF painter and the
  /// payload stay in lockstep. Pure Dart, no native dependency.
  static List<List<bool>> verificationQrMatrix(Invoice invoice) {
    final code = QrCode.fromData(
      data: verificationPayload(invoice),
      errorCorrectLevel: QrErrorCorrectLevel.M,
    );
    final image = QrImage(code);
    return List<List<bool>>.generate(
      image.moduleCount,
      (row) => List<bool>.generate(
        image.moduleCount,
        (col) => image.isDark(row, col),
        growable: false,
      ),
      growable: false,
    );
  }

  static String? _isoDate(DateTime? date) {
    if (date == null) return null;
    final local = date.toLocal();
    String two(int v) => v.toString().padLeft(2, '0');
    return '${local.year.toString().padLeft(4, '0')}-${two(local.month)}-${two(local.day)}';
  }

  static String latinAmount(int value) {
    final digits = value.abs().toString();
    final buffer = StringBuffer();
    for (var i = 0; i < digits.length; i++) {
      if (i > 0 && (digits.length - i) % 3 == 0) buffer.write(',');
      buffer.write(digits[i]);
    }
    return '${value < 0 ? '-' : ''}$buffer';
  }

  /// Collapses every whitespace run (including newlines and tabs) to one space
  /// and enforces a character ceiling.
  ///
  /// Table rows are atomic in the pdf package: a cell with embedded line
  /// breaks could otherwise grow a single row past a page and make the whole
  /// document hit the max-pages guard (a 319-char note with 160 lines did
  /// exactly that). All table cells and bounded buyer fields use this helper,
  /// so source line breaks can never grow one of those widgets unbounded.
  static String _clip(String value, int max) {
    final text = value.replaceAll(RegExp(r'\s+'), ' ').trim();
    if (text.length <= max) return text;
    var end = max;
    // Never split a UTF-16 surrogate pair at the ceiling.
    if (end > 0 && end < text.length) {
      final unit = text.codeUnitAt(end - 1);
      if (unit >= 0xD800 && unit <= 0xDBFF) end -= 1;
    }
    return '${text.substring(0, end).trimRight()}…';
  }

  /// Whether the document prints Rial or Toman labels. Backend issuance
  /// currently forces `IRT`, but the PDF must never relabel an `IRR` snapshot
  /// as Tomans (the value is not converted; only the unit word is chosen).
  /// Unknown/empty currencies keep the historical Toman labels.
  static ({String word, String code}) currencyLabels(String currency) {
    final raw = currency.trim();
    final upper = raw.toUpperCase();
    if (upper == 'IRR' ||
        upper == 'RIAL' ||
        raw.contains('ریال') ||
        raw.contains('ريال')) {
      return (word: 'ریال', code: 'IRR');
    }
    return (word: 'تومان', code: 'IRT');
  }

  /// Tax percentage label consistent with [InvoiceTotals]' two-decimal
  /// basis-point arithmetic. `formatPercent` rounds to one decimal, which
  /// would print «۸٫۳٪» while the amount was calculated at 8.25%.
  static String taxPercentLabel(double taxPercent) {
    final normalized = InvoiceTotals.normalizeTaxPercent(taxPercent);
    final isWhole = normalized == normalized.roundToDouble();
    final text = isWhole
        ? normalized.toInt().toString()
        : normalized
              .toStringAsFixed(2)
              .replaceFirst(RegExp(r'0+$'), '')
              .replaceFirst(RegExp(r'\.$'), '');
    return '${faDigits(text)}٪';
  }

  // ---------------------------------------------------------------------------
  // Build
  // ---------------------------------------------------------------------------

  Future<Uint8List> build(
    Invoice invoice, {
    Brand? brand,
    Catalog? catalog,
    Uint8List? logoBytes,
  }) async {
    // `brand` and `catalog` are deliberately unused: snapshot-only rendering.
    final regular = pw.Font.ttf(
      await rootBundle.load('assets/fonts/Vazirmatn-Regular.ttf'),
    );
    final medium = pw.Font.ttf(
      await rootBundle.load('assets/fonts/Vazirmatn-Medium.ttf'),
    );
    final bold = pw.Font.ttf(
      await rootBundle.load('assets/fonts/Vazirmatn-Bold.ttf'),
    );
    final extraBold = pw.Font.ttf(
      await rootBundle.load('assets/fonts/Vazirmatn-ExtraBold.ttf'),
    );

    Uint8List? logo = logoBytes;
    if (logo == null) {
      try {
        final data = await rootBundle.load('assets/brand/logo-512.png');
        logo = data.buffer.asUint8List(data.offsetInBytes, data.lengthInBytes);
      } catch (_) {
        logo = null;
      }
    }

    // ---- Snapshot values (the ONLY source of document metadata) -----------
    final seller = snapshotSeller(invoice, sellerName);
    final brandLabel = invoice.brandName.trim();
    final number = snapshotNumber(invoice);
    final revisionLabel = snapshotRevisionLabel(invoice);
    final listNo = snapshotListNo(invoice);
    final listVersion = snapshotListVersion(invoice);
    final listDate = snapshotListDate(invoice);
    final sourceLabel = snapshotActiveSource(invoice);
    final sourceHash = snapshotSourceHash(invoice);
    final issuedAt = snapshotIssuedAt(invoice);
    final currency = currencyLabels(invoice.currency);
    final currencyWord = currency.word;
    final currencyCode = currency.code;
    final buyerName = _clip(invoice.customer.name, maxCustomerNameChars);
    final buyerPhone = _clip(invoice.customer.phone, maxCustomerPhoneChars);
    final buyerAddress = _clip(
      invoice.customer.address,
      maxCustomerAddressChars,
    );
    final archived = !invoice.isCurrent;
    final statusLabel = archived
        ? 'بایگانی‌شده'
        : (invoice.isDraft ? 'پیش‌نویس' : 'صادرشده');
    final hasListSnapshot =
        listNo.isNotEmpty ||
        listDate.isNotEmpty ||
        listVersion.isNotEmpty ||
        sourceLabel.isNotEmpty;

    final doc = pw.Document(
      title: 'پیش‌فاکتور $number — $revisionLabel',
      author: seller,
      subject: 'پیش‌فاکتور فروش',
      creator: 'پیش‌فاکتور — سامانه هوشمند',
      keywords: 'پیش‌فاکتور, $number, $revisionLabel',
    );
    final theme = pw.ThemeData.withFont(
      base: regular,
      bold: bold,
      italic: regular,
      boldItalic: bold,
    );

    pw.TextStyle style({
      pw.Font? font,
      double size = 9.0,
      PdfColor color = _text,
      double lineHeight = 1.5,
    }) => pw.TextStyle(
      font: font ?? regular,
      fontSize: size,
      color: color,
      height: lineHeight,
    );

    pw.Widget rtlText(
      String text, {
      pw.Font? font,
      double size = 9.0,
      PdfColor color = _text,
      pw.TextAlign align = pw.TextAlign.right,
      double lineHeight = 1.5,
      int? maxLines,
    }) => pw.Text(
      text,
      style: style(
        font: font,
        size: size,
        color: color,
        lineHeight: lineHeight,
      ),
      textAlign: align,
      textDirection: pw.TextDirection.rtl,
      maxLines: maxLines,
    );

    pw.Widget ltrText(
      String text, {
      pw.Font? font,
      double size = 9.0,
      PdfColor color = _text,
      pw.TextAlign align = pw.TextAlign.left,
      double lineHeight = 1.4,
    }) => pw.Text(
      text,
      style: style(
        font: font,
        size: size,
        color: color,
        lineHeight: lineHeight,
      ),
      textAlign: align,
      textDirection: pw.TextDirection.ltr,
    );

    pw.Widget labelValue(
      String label,
      String value, {
      bool ltr = false,
      PdfColor? valueColor,
    }) => pw.Padding(
      padding: const pw.EdgeInsets.only(bottom: 2),
      child: pw.Row(
        crossAxisAlignment: pw.CrossAxisAlignment.start,
        children: [
          pw.SizedBox(
            width: 60,
            child: rtlText(label, size: 7.8, color: _muted, lineHeight: 1.35),
          ),
          pw.Expanded(
            child: ltr
                ? ltrText(
                    value,
                    font: medium,
                    size: 8.6,
                    color: valueColor ?? _text,
                    lineHeight: 1.35,
                  )
                : rtlText(
                    value,
                    font: medium,
                    size: 8.6,
                    color: valueColor ?? _text,
                    lineHeight: 1.35,
                  ),
          ),
        ],
      ),
    );

    // ---- Verification QR (pure Dart `qr` + pdf CustomPaint) ---------------
    pw.Widget qrWidget() {
      final matrix = verificationQrMatrix(invoice);
      final modules = matrix.length;
      final total = modules + 8; // 4-module quiet zone on every side
      const double side = 60;
      return pw.Container(
        color: _white,
        padding: const pw.EdgeInsets.all(2.5),
        child: pw.CustomPaint(
          size: const PdfPoint(side, side),
          painter: (PdfGraphics canvas, PdfPoint size) {
            final cell = size.x / total;
            canvas
              ..setFillColor(_white)
              ..drawRect(0, 0, size.x, size.y)
              ..fillPath()
              ..setFillColor(_navy);
            for (var row = 0; row < modules; row++) {
              var col = 0;
              while (col < modules) {
                if (!matrix[row][col]) {
                  col++;
                  continue;
                }
                final start = col;
                while (col < modules && matrix[row][col]) {
                  col++;
                }
                // PDF origin is bottom-left; QR row 0 is drawn at the top.
                canvas.drawRect(
                  (4 + start) * cell,
                  size.y - (4 + row + 1) * cell,
                  (col - start) * cell,
                  cell,
                );
              }
            }
            canvas.fillPath();
          },
        ),
      );
    }

    // ---- Repeating page header (short document header on EVERY page) ------
    pw.Widget pageHeader(pw.Context context) {
      return pw.Container(
        margin: const pw.EdgeInsets.only(bottom: 5),
        padding: const pw.EdgeInsets.only(bottom: 4),
        decoration: const pw.BoxDecoration(
          border: pw.Border(bottom: pw.BorderSide(color: _line, width: 0.7)),
        ),
        child: pw.Row(
          crossAxisAlignment: pw.CrossAxisAlignment.center,
          children: [
            rtlText(
              brandLabel.isEmpty
                  ? 'پیش‌فاکتور فروش'
                  : 'پیش‌فاکتور فروش • $brandLabel',
              font: bold,
              size: 8.0,
              color: _navy,
              lineHeight: 1.3,
            ),
            pw.Spacer(),
            if (archived) ...[
              pw.Container(
                padding: const pw.EdgeInsets.symmetric(
                  horizontal: 5,
                  vertical: 1.5,
                ),
                decoration: pw.BoxDecoration(
                  color: _archiveSoft,
                  borderRadius: pw.BorderRadius.circular(3),
                ),
                child: rtlText(
                  'نسخه بایگانی‌شده',
                  font: bold,
                  size: 6.8,
                  color: _archive,
                  lineHeight: 1.25,
                ),
              ),
              pw.SizedBox(width: 6),
            ],
            ltrText(number, font: medium, size: 7.6, color: _muted),
            pw.SizedBox(width: 6),
            rtlText(revisionLabel, size: 7.6, color: _muted, lineHeight: 1.3),
          ],
        ),
      );
    }

    // ---- Repeating footer (`صفحه X از Y` + number + revision + archive) ----
    pw.Widget pageFooter(pw.Context context) {
      final pageText =
          'صفحه ${faDigits(context.pageNumber)} از ${faDigits(context.pagesCount)}';
      return pw.Container(
        margin: const pw.EdgeInsets.only(top: 5),
        padding: const pw.EdgeInsets.only(top: 4),
        decoration: const pw.BoxDecoration(
          border: pw.Border(top: pw.BorderSide(color: _line, width: 0.7)),
        ),
        child: pw.Row(
          crossAxisAlignment: pw.CrossAxisAlignment.center,
          children: [
            rtlText(
              archived
                  ? 'نسخه بایگانی‌شده • $number'
                  : 'شماره $number • $revisionLabel',
              size: 6.9,
              color: _muted,
              lineHeight: 1.3,
            ),
            pw.Spacer(),
            rtlText(
              pageText,
              font: medium,
              size: 7.6,
              color: _navy,
              lineHeight: 1.3,
            ),
            pw.Spacer(),
            ltrText('AZIN NEW PIPE IRAN', font: bold, size: 6.6, color: _navy),
          ],
        ),
      );
    }

    // ---- Archive watermark (background on every page, archived only) ------
    pw.Widget archiveWatermark() => pw.FullPage(
      ignoreMargins: true,
      child: pw.Center(
        child: pw.Transform.rotate(
          angle: -0.32,
          child: pw.Opacity(
            opacity: 0.08,
            child: pw.Text(
              'نسخه بایگانی‌شده',
              textDirection: pw.TextDirection.rtl,
              style: pw.TextStyle(
                font: extraBold,
                fontSize: 58,
                color: _archive,
              ),
            ),
          ),
        ),
      ),
    );

    // ---- 1. Hero ------------------------------------------------------------
    final hero = pw.Container(
      padding: const pw.EdgeInsets.fromLTRB(13, 9, 13, 9),
      decoration: pw.BoxDecoration(
        color: _navy,
        borderRadius: pw.BorderRadius.circular(10),
      ),
      child: pw.Row(
        crossAxisAlignment: pw.CrossAxisAlignment.center,
        children: [
          pw.Expanded(
            child: pw.Column(
              crossAxisAlignment: pw.CrossAxisAlignment.start,
              children: [
                ltrText(
                  'PRE-QUOTATION',
                  font: bold,
                  size: 7.4,
                  color: const PdfColor.fromInt(0xFFE1B65F),
                ),
                pw.SizedBox(height: 1),
                rtlText(
                  'پیش‌فاکتور فروش',
                  font: extraBold,
                  size: 20,
                  color: _white,
                  lineHeight: 1.25,
                ),
                pw.SizedBox(height: 1),
                rtlText(
                  'فروشنده: $seller',
                  font: medium,
                  size: 8.4,
                  color: const PdfColor.fromInt(0xFFC9D8EF),
                  lineHeight: 1.3,
                ),
                pw.SizedBox(height: 1),
                rtlText(
                  'شماره $number  •  $revisionLabel',
                  font: medium,
                  size: 8.0,
                  color: const PdfColor.fromInt(0xFFFFD887),
                  lineHeight: 1.3,
                ),
              ],
            ),
          ),
          if (logo != null) ...[
            pw.SizedBox(width: 8),
            pw.ClipRRect(
              horizontalRadius: 7,
              verticalRadius: 7,
              child: pw.Image(pw.MemoryImage(logo), width: 44, height: 44),
            ),
          ],
          pw.SizedBox(width: 8),
          pw.Column(
            mainAxisSize: pw.MainAxisSize.min,
            children: [
              pw.Container(
                decoration: pw.BoxDecoration(
                  color: _white,
                  borderRadius: pw.BorderRadius.circular(4),
                ),
                child: qrWidget(),
              ),
              pw.SizedBox(height: 2),
              rtlText(
                'اسکن برای استعلام',
                size: 6.2,
                color: const PdfColor.fromInt(0xFFC9D8EF),
                lineHeight: 1.25,
              ),
            ],
          ),
        ],
      ),
    );

    // ---- 2. Buyer + document metadata --------------------------------------
    final buyerBox = pw.Container(
      padding: const pw.EdgeInsets.all(8),
      decoration: pw.BoxDecoration(
        color: _blueSoft,
        borderRadius: pw.BorderRadius.circular(8),
        border: pw.Border.all(
          color: const PdfColor.fromInt(0xFFCFE2FA),
          width: 0.6,
        ),
      ),
      child: pw.Column(
        crossAxisAlignment: pw.CrossAxisAlignment.stretch,
        children: [
          rtlText('مشخصات خریدار', font: bold, size: 9.6, color: _navy),
          pw.SizedBox(height: 3),
          labelValue(
            'خریدار',
            buyerName.isEmpty ? '—' : buyerName,
          ),
          labelValue(
            'تلفن',
            buyerPhone.isEmpty ? '—' : buyerPhone,
            ltr: true,
          ),
          labelValue(
            'نشانی',
            buyerAddress.isEmpty ? '—' : buyerAddress,
          ),
        ],
      ),
    );

    final docBox = pw.Container(
      padding: const pw.EdgeInsets.all(8),
      decoration: pw.BoxDecoration(
        color: const PdfColor.fromInt(0xFFFBFCFE),
        borderRadius: pw.BorderRadius.circular(8),
        border: pw.Border.all(color: _line, width: 0.6),
      ),
      child: pw.Column(
        crossAxisAlignment: pw.CrossAxisAlignment.stretch,
        children: [
          rtlText('مشخصات سند', font: bold, size: 9.6, color: _navy),
          pw.SizedBox(height: 3),
          labelValue('شماره سند', number, ltr: true),
          labelValue('نسخه', revisionLabel),
          labelValue(
            'تاریخ صدور',
            issuedAt == null ? '—' : formatJalali(issuedAt),
          ),
          labelValue(
            'اعتبار تا',
            invoice.validUntil == null ? '—' : formatJalali(invoice.validUntil),
          ),
          labelValue(
            'وضعیت',
            statusLabel,
            valueColor: archived ? _archive : null,
          ),
          if (brandLabel.isNotEmpty) labelValue('برند کالا', brandLabel),
        ],
      ),
    );

    // ---- 3. Price-list snapshot strip --------------------------------------
    pw.Widget stripDivider() => pw.Container(
      width: 0.6,
      height: 25,
      margin: const pw.EdgeInsets.symmetric(horizontal: 6),
      color: _line,
    );

    pw.Widget snapshotCell(
      String label,
      String value, {
      bool ltr = false,
      int flex = 1,
    }) => pw.Expanded(
      flex: flex,
      child: pw.Column(
        crossAxisAlignment: pw.CrossAxisAlignment.start,
        children: [
          rtlText(label, size: 6.6, color: _muted, lineHeight: 1.3),
          pw.SizedBox(height: 1.5),
          ltr
              ? ltrText(
                  value,
                  font: medium,
                  size: 8.0,
                  color: _text,
                  lineHeight: 1.35,
                )
              : rtlText(
                  value,
                  font: medium,
                  size: 8.0,
                  color: _text,
                  lineHeight: 1.35,
                ),
        ],
      ),
    );

    final snapshotStrip = pw.Container(
      padding: const pw.EdgeInsets.symmetric(horizontal: 10, vertical: 5.5),
      decoration: pw.BoxDecoration(
        color: _rowAlt,
        borderRadius: pw.BorderRadius.circular(8),
        border: pw.Border.all(color: _line, width: 0.6),
      ),
      child: pw.Row(
        crossAxisAlignment: pw.CrossAxisAlignment.start,
        children: [
          snapshotCell(
            'شماره لیست قیمت',
            listNo.isEmpty ? '—' : listNo,
            ltr: true,
            flex: 17,
          ),
          stripDivider(),
          snapshotCell(
            'تاریخ لیست',
            listDate.isEmpty ? '—' : listDate,
            flex: 15,
          ),
          stripDivider(),
          snapshotCell(
            'نسخه لیست قیمت',
            listVersion.isEmpty ? '—' : listVersion,
            ltr: true,
            flex: 18,
          ),
          stripDivider(),
          snapshotCell(
            'منبع قیمت',
            sourceLabel.isEmpty ? '—' : sourceLabel,
            flex: 22,
          ),
          stripDivider(),
          snapshotCell('فروشنده', seller, flex: 28),
        ],
      ),
    );

    // ---- 4. Items table (direct MultiPage child so it spans pages) ---------
    final itemRows = <pw.TableRow>[];

    pw.Widget headerCell(String label) => pw.Padding(
      padding: const pw.EdgeInsets.symmetric(horizontal: 3, vertical: 5.5),
      child: pw.Text(
        label,
        textAlign: pw.TextAlign.center,
        textDirection: pw.TextDirection.rtl,
        style: pw.TextStyle(
          font: bold,
          fontSize: 7.6,
          color: _white,
          height: 1.25,
        ),
      ),
    );

    // The header row is `repeat: true`: the pdf Table re-emits it on every
    // page fragment, and its layout algorithm breaks only between rows, so a
    // product row is never split across pages.
    itemRows.add(
      pw.TableRow(
        repeat: true,
        decoration: pw.BoxDecoration(color: _navySoft),
        children: [
          headerCell('مبلغ ($currencyWord)'),
          headerCell('قیمت واحد'),
          headerCell('واحد'),
          headerCell('تعداد'),
          headerCell('شرح کالا و مشخصات'),
          headerCell('ردیف'),
        ],
      ),
    );

    for (var i = 0; i < invoice.items.length; i++) {
      final item = invoice.items[i];
      final background = i.isEven ? _white : _rowAlt;
      final rawTitle = item.description.trim();
      final title = rawTitle.isEmpty
          ? 'کالای بدون شرح'
          : _clip(rawTitle, maxDescriptionChars);
      final sizeLabel = buildInvoiceSizeLabel(
        size: item.size,
        catalogId: item.catalogId,
        brandId: item.brandId.isEmpty ? null : item.brandId,
      );
      final sizeText = _clip(sizeLabel.text, maxShortFieldChars * 2);
      final specText = _clip(item.spec, maxSpecChars);
      final catalogText = _clip(item.catalogId, maxShortFieldChars);
      final noteText = _clip(item.note, maxNoteChars);
      final unitText = _clip(item.unit, maxUnitChars);

      final details = <String>[
        if (item.productCode.trim().isNotEmpty)
          'کد کالا: ${_clip(item.productCode, maxShortFieldChars)}',
        if (sizeText.isNotEmpty) sizeText,
        if (specText.isNotEmpty) specText,
        if (catalogText.isNotEmpty) 'کد کاتالوگ: $catalogText',
      ];

      itemRows.add(
        pw.TableRow(
          decoration: pw.BoxDecoration(color: background),
          children: [
            pw.Container(
              padding: const pw.EdgeInsets.symmetric(
                horizontal: 5,
                vertical: 4,
              ),
              child: ltrText(
                formatNumber(item.total),
                font: medium,
                size: 8.8,
                lineHeight: 1.35,
              ),
            ),
            pw.Container(
              padding: const pw.EdgeInsets.symmetric(
                horizontal: 5,
                vertical: 4,
              ),
              child: ltrText(
                formatNumber(item.unitPrice),
                font: medium,
                size: 8.8,
                lineHeight: 1.35,
              ),
            ),
            pw.Container(
              padding: const pw.EdgeInsets.symmetric(
                horizontal: 3,
                vertical: 4,
              ),
              child: rtlText(
                unitText.isEmpty ? 'عدد' : unitText,
                size: 8.2,
                align: pw.TextAlign.center,
                lineHeight: 1.35,
              ),
            ),
            pw.Container(
              padding: const pw.EdgeInsets.symmetric(
                horizontal: 3,
                vertical: 4,
              ),
              child: ltrText(
                formatNumber(item.quantity),
                font: medium,
                size: 8.8,
                align: pw.TextAlign.center,
                lineHeight: 1.35,
              ),
            ),
            pw.Padding(
              padding: const pw.EdgeInsets.symmetric(
                horizontal: 7,
                vertical: 4,
              ),
              child: pw.Column(
                crossAxisAlignment: pw.CrossAxisAlignment.end,
                children: [
                  rtlText(title, font: medium, size: 8.9, lineHeight: 1.45),
                  if (details.isNotEmpty) ...[
                    pw.SizedBox(height: 2),
                    rtlText(
                      details.join(' • '),
                      size: 7.3,
                      color: _muted,
                      lineHeight: 1.45,
                    ),
                  ],
                  if (noteText.isNotEmpty) ...[
                    pw.SizedBox(height: 2),
                    rtlText(
                      noteText,
                      size: 7.0,
                      color: item.needsReview
                          ? const PdfColor.fromInt(0xFFA26212)
                          : _muted,
                      lineHeight: 1.4,
                    ),
                  ],
                ],
              ),
            ),
            pw.Container(
              padding: const pw.EdgeInsets.symmetric(
                horizontal: 2,
                vertical: 4,
              ),
              child: ltrText(
                formatNumber(i + 1),
                font: medium,
                size: 8.6,
                align: pw.TextAlign.center,
                lineHeight: 1.35,
              ),
            ),
          ],
        ),
      );
    }

    final tableBorder = pw.TableBorder(
      top: const pw.BorderSide(color: _line, width: 0.6),
      bottom: const pw.BorderSide(color: _line, width: 0.6),
      left: const pw.BorderSide(color: _line, width: 0.6),
      right: const pw.BorderSide(color: _line, width: 0.6),
      horizontalInside: const pw.BorderSide(color: _line, width: 0.5),
      verticalInside: const pw.BorderSide(color: _line, width: 0.5),
    );

    final itemsTable = pw.Table(
      border: tableBorder,
      columnWidths: const <int, pw.TableColumnWidth>{
        0: pw.FlexColumnWidth(10),
        1: pw.FlexColumnWidth(10),
        2: pw.FixedColumnWidth(30),
        3: pw.FixedColumnWidth(32),
        4: pw.FlexColumnWidth(28),
        5: pw.FixedColumnWidth(24),
      },
      children: itemRows,
    );

    final emptyState = pw.Container(
      width: double.infinity,
      padding: const pw.EdgeInsets.all(16),
      decoration: const pw.BoxDecoration(
        border: pw.Border(
          left: pw.BorderSide(color: _line, width: 0.6),
          right: pw.BorderSide(color: _line, width: 0.6),
          bottom: pw.BorderSide(color: _line, width: 0.6),
        ),
      ),
      child: rtlText(
        'هیچ قلمی در این پیش‌فاکتور ثبت نشده است.',
        color: _muted,
        size: 9.0,
        align: pw.TextAlign.center,
      ),
    );

    // ---- 5. Summary + signature boxes --------------------------------------
    pw.Widget summaryRow(
      String label,
      String value, {
      bool total = false,
      bool accent = false,
      String? hint,
      String? latinHint,
    }) => pw.Container(
      padding: pw.EdgeInsets.symmetric(
        horizontal: total ? 9 : 8,
        vertical: total ? 5 : 3.5,
      ),
      color: total ? _navy : null,
      child: pw.Row(
        crossAxisAlignment: pw.CrossAxisAlignment.center,
        children: [
          pw.Expanded(
            flex: 4,
            child: pw.Column(
              crossAxisAlignment: pw.CrossAxisAlignment.start,
              children: [
                rtlText(
                  label,
                  font: total ? bold : regular,
                  size: total ? 9.2 : 8.1,
                  color: total ? _white : _text,
                  lineHeight: 1.35,
                ),
                if (hint != null)
                  rtlText(
                    hint,
                    size: 6.5,
                    color: total ? const PdfColor.fromInt(0xFFB9CBE4) : _muted,
                    lineHeight: 1.35,
                  ),
                if (latinHint != null)
                  ltrText(
                    latinHint,
                    font: medium,
                    size: 6.7,
                    color: total ? const PdfColor.fromInt(0xFFFFD887) : _muted,
                    lineHeight: 1.35,
                  ),
              ],
            ),
          ),
          pw.SizedBox(width: 6),
          pw.Flexible(
            flex: 5,
            // RTL text so «۵۳٬۸۰۰٬۰۰۰ تومان» extracts and renders as a unit
            // (the currency word stays attached to the Persian amount).
            child: rtlText(
              value,
              font: total ? extraBold : medium,
              size: total ? 10.6 : 8.6,
              color: total
                  ? const PdfColor.fromInt(0xFFFFD887)
                  : (accent ? _gold : _text),
              lineHeight: 1.35,
            ),
          ),
        ],
      ),
    );

    final summary = <pw.Widget>[
      summaryRow('جمع اقلام', '${formatNumber(invoice.subtotal)} $currencyWord'),
      if (invoice.discountAmount > 0)
        summaryRow(
          invoice.discountType == 'percent'
              ? 'تخفیف (${formatPercent(invoice.discountValue.toDouble())})'
              : 'تخفیف',
          '− ${formatNumber(invoice.discountAmount)} $currencyWord',
          accent: true,
        ),
      if (invoice.shipping > 0)
        summaryRow('هزینه حمل', '${formatNumber(invoice.shipping)} $currencyWord'),
      if (invoice.taxAmount > 0)
        summaryRow(
          'مالیات بر ارزش افزوده (${taxPercentLabel(invoice.taxPercent)})',
          '${formatNumber(invoice.taxAmount)} $currencyWord',
        ),
      pw.SizedBox(height: 4),
      summaryRow(
        'مبلغ قابل پرداخت',
        '${formatNumber(invoice.total)} $currencyWord',
        total: true,
        hint: 'قیمت‌ها به $currencyWord است',
        latinHint: 'Total: ${latinAmount(invoice.total)} $currencyCode',
      ),
    ];

    pw.Widget signatureBox(String label) => pw.Container(
      height: 40,
      alignment: pw.Alignment.center,
      padding: const pw.EdgeInsets.symmetric(horizontal: 4),
      decoration: pw.BoxDecoration(
        border: pw.Border.all(color: _line, width: 0.6),
        borderRadius: pw.BorderRadius.circular(5),
      ),
      child: rtlText(
        label,
        size: 7.4,
        color: _muted,
        align: pw.TextAlign.center,
        lineHeight: 1.3,
      ),
    );

    final summaryCard = pw.Container(
      decoration: pw.BoxDecoration(
        color: _white,
        borderRadius: pw.BorderRadius.circular(8),
        border: pw.Border.all(color: _line, width: 0.6),
      ),
      child: pw.ClipRRect(
        horizontalRadius: 8,
        verticalRadius: 8,
        child: pw.Column(children: summary),
      ),
    );

    final signatureBlock = pw.Column(
      crossAxisAlignment: pw.CrossAxisAlignment.stretch,
      children: [
        rtlText('امضا و تأیید', font: bold, size: 9.6, color: _navy),
        pw.SizedBox(height: 4),
        pw.Row(
          children: [
            pw.Expanded(child: signatureBox('مهر و امضای فروشنده')),
            pw.SizedBox(width: 8),
            pw.Expanded(child: signatureBox('مهر و امضای خریدار')),
          ],
        ),
        pw.SizedBox(height: 4),
        rtlText(
          'این سند تصویر مهر یا امضای ساختگی ندارد؛ جایگاه‌ها برای درج مهر و امضای واقعی خالی است. '
          'اصالت سند و نسخه از طریق QR استعلام می‌شود.',
          size: 6.7,
          color: _muted,
          lineHeight: 1.45,
        ),
      ],
    );

    // ---- 6. Notes, disclaimer, source fingerprint --------------------------
    final notesText = invoice.notes.trim().isEmpty
        ? 'شرایط این پیش‌فاکتور بر اساس توافق طرفین و اعتبار تاریخ درج‌شده است.'
        : invoice.notes.trim();

    final basisParts = <String>[
      if (listNo.isNotEmpty) 'شماره لیست: $listNo',
      if (listDate.isNotEmpty) 'تاریخ لیست: $listDate',
      if (listVersion.isNotEmpty) 'نسخه لیست: $listVersion',
      if (sourceLabel.isNotEmpty) 'منبع: $sourceLabel',
    ];

    final disclaimer = pw.Container(
      padding: const pw.EdgeInsets.all(6),
      decoration: pw.BoxDecoration(
        color: const PdfColor.fromInt(0xFFF8FAFD),
        borderRadius: pw.BorderRadius.circular(6),
        border: pw.Border.all(color: _line, width: 0.5),
      ),
      child: pw.Column(
        crossAxisAlignment: pw.CrossAxisAlignment.stretch,
        children: [
          rtlText(
            'این سند یک پیش‌فاکتور است و سند مالیاتی محسوب نمی‌شود. '
            'قیمت‌ها در زمان صدور در snapshot سند ثبت شده‌اند و تغییرات بعدی لیست قیمت بر آن اثر ندارد.',
            size: 7.0,
            color: _muted,
            lineHeight: 1.5,
          ),
          if (basisParts.isNotEmpty) ...[
            pw.SizedBox(height: 2),
            rtlText(
              'مبنای قیمت (snapshot سند): ${basisParts.join(' • ')}',
              size: 7.0,
              color: _muted,
              lineHeight: 1.5,
            ),
          ] else ...[
            pw.SizedBox(height: 2),
            rtlText(
              'اطلاعات لیست قیمت در snapshot این سند ثبت نشده است؛ برای این سند از کاتالوگ زنده استفاده نمی‌شود.',
              size: 7.0,
              color: _muted,
              lineHeight: 1.5,
            ),
          ],
          if (sourceHash.isNotEmpty) ...[
            pw.SizedBox(height: 2),
            rtlText(
              'شناسه منبع قیمت (SHA-256): $sourceHash',
              size: 6.8,
              color: _muted,
              lineHeight: 1.45,
            ),
          ],
        ],
      ),
    );

    // ---- Assemble MultiPage children (table + notes text must be DIRECT) ---
    List<pw.Widget> buildContent(pw.Context context) {
      return <pw.Widget>[
        // 1) Hero branding (first page only; compact header repeats on all).
        hero,
        pw.SizedBox(height: 8),
        // 2) Buyer + document metadata.
        pw.Row(
          crossAxisAlignment: pw.CrossAxisAlignment.start,
          children: [
            pw.Expanded(flex: 12, child: buyerBox),
            pw.SizedBox(width: 10),
            pw.Expanded(flex: 10, child: docBox),
          ],
        ),
        pw.SizedBox(height: 6),
        // 3) Immutable price-list snapshot (invoice meta only).
        snapshotStrip,
        if (!hasListSnapshot) ...[
          pw.SizedBox(height: 3),
          rtlText(
            'اطلاعات snapshot لیست قیمت در این سند ثبت نشده است؛ از کاتالوگ زنده استفاده نمی‌شود.',
            size: 6.8,
            color: _muted,
            lineHeight: 1.4,
          ),
        ],
        pw.SizedBox(height: 8),
        // 4) Items table: a direct MultiPage child, so the pdf Table can span
        //    pages, repeat its header row, and break only between whole rows.
        itemsTable,
        if (invoice.items.isEmpty) emptyState,
        pw.SizedBox(height: 8),
        // 5) Totals + signature boxes.
        pw.Row(
          crossAxisAlignment: pw.CrossAxisAlignment.start,
          children: [
            pw.Expanded(flex: 10, child: summaryCard),
            pw.SizedBox(width: 10),
            pw.Expanded(flex: 10, child: signatureBlock),
          ],
        ),
        pw.SizedBox(height: 8),
        // 6) Notes: a spanning Text (direct MultiPage child) so even a very
        //    long note can flow onto the next page without clipping.
        rtlText('توضیحات و شرایط', font: bold, size: 9.4, color: _navy),
        pw.SizedBox(height: 2),
        pw.Text(
          notesText,
          style: style(size: 8.0, lineHeight: 1.5),
          textAlign: pw.TextAlign.right,
          textDirection: pw.TextDirection.rtl,
          overflow: pw.TextOverflow.span,
        ),
        pw.SizedBox(height: 7),
        disclaimer,
      ];
    }

    doc.addPage(
      pw.MultiPage(
        // `pageTheme` must be the only source of pageFormat/margin/theme:
        // the pdf package asserts that they are not also passed directly.
        pageTheme: pw.PageTheme(
          pageFormat: pageFormat,
          margin: pageMargin,
          theme: theme,
          buildBackground: archived ? (context) => archiveWatermark() : null,
        ),
        maxPages: maxPages,
        header: pageHeader,
        footer: pageFooter,
        build: buildContent,
      ),
    );
    return doc.save();
  }

  Future<File> save(
    Invoice invoice, {
    Brand? brand,
    Catalog? catalog,
    Uint8List? logoBytes,
  }) async {
    final bytes = await build(
      invoice,
      brand: brand,
      catalog: catalog,
      logoBytes: logoBytes,
    );
    final base = await _tempDirProvider();
    final dir = Directory(p.join(base.path, 'azin_pdf'));
    if (!await dir.exists()) await dir.create(recursive: true);
    final safeNumber = invoice.number.replaceAll(
      RegExp(r'[^0-9A-Za-z_-]'),
      '_',
    );
    final file = File(
      p.join(
        dir.path,
        'pishfactor-${safeNumber.isEmpty ? invoice.id.toString() : safeNumber}.pdf',
      ),
    );
    await file.writeAsBytes(bytes, flush: true);
    return file;
  }
}
