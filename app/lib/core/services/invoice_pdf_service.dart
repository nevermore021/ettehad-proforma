import 'dart:io';
import 'dart:typed_data';

import 'package:flutter/services.dart' show rootBundle;
import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';
import 'package:pdf/pdf.dart';
import 'package:pdf/widgets.dart' as pw;

import '../models/models.dart';
import '../utils/formatters.dart';

/// Builds the official-looking Persian proforma PDF from the immutable invoice
/// snapshot returned by the server. Never recalculates prices or totals.
class InvoicePdfService {
  InvoicePdfService({
    Future<Directory> Function()? tempDirProvider,
    this.sellerName = 'آذین نیو پایپ ایران',
  }) : _tempDirProvider = tempDirProvider ?? getTemporaryDirectory;

  final Future<Directory> Function() _tempDirProvider;
  final String sellerName;

  static const _navy = PdfColor.fromInt(0xFF06142E);
  static const _navySoft = PdfColor.fromInt(0xFF0D2850);
  static const _gold = PdfColor.fromInt(0xFFC7953E);
  static const _goldSoft = PdfColor.fromInt(0xFFFFF4DA);
  static const _blue = PdfColor.fromInt(0xFF2D8CFF);
  static const _blueSoft = PdfColor.fromInt(0xFFEAF3FF);
  static const _text = PdfColor.fromInt(0xFF12243F);
  static const _muted = PdfColor.fromInt(0xFF5C6B80);
  static const _line = PdfColor.fromInt(0xFFD7E1EE);
  static const _rowAlt = PdfColor.fromInt(0xFFF7FAFE);
  static const _white = PdfColors.white;

  Future<Uint8List> build(
    Invoice invoice, {
    Brand? brand,
    Catalog? catalog,
    Uint8List? logoBytes,
  }) async {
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

    final doc = pw.Document(
      title: 'پیش‌فاکتور ${invoice.number}',
      author: sellerName,
      subject: 'پیش‌فاکتور فروش',
      creator: 'پیش‌فاکتور — سامانه هوشمند',
    );
    final theme = pw.ThemeData.withFont(
      base: regular,
      bold: bold,
      italic: regular,
      boldItalic: bold,
    );

    final brandLabel = invoice.brandName.trim().isNotEmpty
        ? invoice.brandName.trim()
        : (brand?.name ?? '');
    final issuedAt = invoice.createdAt ?? DateTime.now();
    final sourceDate = catalog?.sourceDate ?? '';
    final listNo = catalog?.listNo ?? '';

    pw.TextStyle style({
      pw.Font? font,
      double size = 9.2,
      PdfColor color = _text,
      double lineHeight = 1.55,
    }) => pw.TextStyle(
      font: font ?? regular,
      fontSize: size,
      color: color,
      height: lineHeight,
    );

    pw.Widget rtlText(
      String text, {
      pw.Font? font,
      double size = 9.2,
      PdfColor color = _text,
      pw.TextAlign align = pw.TextAlign.right,
      double lineHeight = 1.55,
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
      double size = 9.2,
      PdfColor color = _text,
      pw.TextAlign align = pw.TextAlign.left,
      double lineHeight = 1.5,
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

    pw.Widget cell(
      pw.Widget child, {
      PdfColor? color,
      pw.EdgeInsets padding = const pw.EdgeInsets.symmetric(
        horizontal: 6,
        vertical: 6,
      ),
      pw.Border? border,
    }) => pw.Container(
      color: color,
      padding: padding,
      decoration: border == null ? null : pw.BoxDecoration(border: border),
      child: child,
    );

    final itemRows = <pw.TableRow>[];
    for (var i = 0; i < invoice.items.length; i++) {
      final item = invoice.items[i];
      final background = i.isEven ? _white : _rowAlt;
      final title = item.description.trim().isEmpty
          ? 'کالای بدون شرح'
          : item.description.trim();
      final details = <String>[
        if (item.size.trim().isNotEmpty) 'سایز: ${item.size.trim()}',
        if (item.spec.trim().isNotEmpty) item.spec.trim(),
        if (item.catalogId.trim().isNotEmpty)
          'کد کاتالوگ: ${item.catalogId.trim()}',
      ];
      itemRows.add(
        pw.TableRow(
          decoration: pw.BoxDecoration(color: background),
          children: [
            // Visual LTR order mirrors a Persian RTL table (rightmost = ردیف).
            cell(
              ltrText(formatNumber(item.total), font: medium, size: 9.4),
              border: const pw.Border(
                left: pw.BorderSide(color: _line, width: 0.5),
              ),
            ),
            cell(
              ltrText(formatNumber(item.unitPrice), font: medium, size: 9.4),
              border: const pw.Border(
                left: pw.BorderSide(color: _line, width: 0.5),
              ),
            ),
            cell(
              rtlText(
                item.unit.trim().isEmpty ? 'عدد' : item.unit,
                size: 8.8,
                align: pw.TextAlign.center,
              ),
              border: const pw.Border(
                left: pw.BorderSide(color: _line, width: 0.5),
              ),
            ),
            cell(
              ltrText(
                formatNumber(item.quantity),
                font: medium,
                size: 9.4,
                align: pw.TextAlign.center,
              ),
              border: const pw.Border(
                left: pw.BorderSide(color: _line, width: 0.5),
              ),
            ),
            pw.Padding(
              padding: const pw.EdgeInsets.symmetric(
                horizontal: 7,
                vertical: 6,
              ),
              child: pw.Column(
                crossAxisAlignment: pw.CrossAxisAlignment.end,
                children: [
                  rtlText(title, font: medium, size: 9.2, lineHeight: 1.5),
                  if (details.isNotEmpty) ...[
                    pw.SizedBox(height: 2),
                    rtlText(
                      details.join(' • '),
                      size: 7.6,
                      color: _muted,
                      lineHeight: 1.45,
                    ),
                  ],
                  if (item.note.trim().isNotEmpty) ...[
                    pw.SizedBox(height: 2),
                    rtlText(
                      item.note.trim(),
                      size: 7.2,
                      color: item.needsReview
                          ? PdfColor.fromInt(0xFFA26212)
                          : _muted,
                      lineHeight: 1.4,
                    ),
                  ],
                ],
              ),
            ),
            cell(
              ltrText(
                formatNumber(i + 1),
                font: medium,
                size: 9,
                align: pw.TextAlign.center,
              ),
              border: const pw.Border(
                left: pw.BorderSide(color: _line, width: 0.5),
              ),
            ),
          ],
        ),
      );
    }

    pw.Widget summaryRow(
      String label,
      String value, {
      bool total = false,
      bool accent = false,
      String? hint,
    }) => pw.Container(
      padding: pw.EdgeInsets.symmetric(
        horizontal: total ? 10 : 8,
        vertical: total ? 8 : 4.5,
      ),
      color: total ? _navy : null,
      child: pw.Row(
        mainAxisAlignment: pw.MainAxisAlignment.spaceBetween,
        children: [
          pw.Column(
            crossAxisAlignment: pw.CrossAxisAlignment.start,
            children: [
              rtlText(
                label,
                font: total ? bold : regular,
                size: total ? 10.2 : 8.8,
                color: total ? _white : _text,
              ),
              if (hint != null)
                rtlText(
                  hint,
                  size: 6.8,
                  color: total ? PdfColor.fromInt(0xFFB9CBE4) : _muted,
                ),
            ],
          ),
          pw.SizedBox(width: 24),
          ltrText(
            value,
            font: total ? extraBold : medium,
            size: total ? 12 : 9.4,
            color: total
                ? PdfColor.fromInt(0xFFFFD887)
                : (accent ? _gold : _text),
          ),
        ],
      ),
    );

    final summary = <pw.Widget>[
      summaryRow('جمع اقلام', '${formatNumber(invoice.subtotal)} تومان'),
      if (invoice.discountAmount > 0)
        summaryRow(
          invoice.discountType == 'percent'
              ? 'تخفیف (${formatPercent(invoice.discountValue.toDouble())})'
              : 'تخفیف',
          '− ${formatNumber(invoice.discountAmount)} تومان',
          accent: true,
        ),
      if (invoice.shipping > 0)
        summaryRow('هزینه حمل', '${formatNumber(invoice.shipping)} تومان'),
      if (invoice.taxAmount > 0)
        summaryRow(
          'مالیات بر ارزش افزوده (${formatPercent(invoice.taxPercent)})',
          '${formatNumber(invoice.taxAmount)} تومان',
        ),
      pw.SizedBox(height: 4),
      summaryRow(
        'مبلغ قابل پرداخت',
        '${formatNumber(invoice.total)} تومان',
        total: true,
        hint: 'قیمت‌ها به تومان است',
      ),
    ];

    pw.Widget labelValue(String label, String value, {bool ltr = false}) =>
        pw.Padding(
          padding: const pw.EdgeInsets.only(bottom: 3),
          child: pw.Row(
            crossAxisAlignment: pw.CrossAxisAlignment.start,
            children: [
              pw.SizedBox(
                width: 66,
                child: rtlText(label, size: 8.3, color: _muted),
              ),
              pw.Expanded(
                child: ltr
                    ? ltrText(value, font: medium, size: 9.2)
                    : rtlText(value, font: medium, size: 9.2),
              ),
            ],
          ),
        );

    pw.Widget buildContent(pw.Context context) {
      return pw.Column(
        crossAxisAlignment: pw.CrossAxisAlignment.stretch,
        children: [
          // ---- Header branding ------------------------------------------
          pw.Container(
            padding: const pw.EdgeInsets.fromLTRB(16, 14, 16, 14),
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
                        size: 8,
                        color: const PdfColor.fromInt(0xFFE1B65F),
                      ),
                      pw.SizedBox(height: 2),
                      rtlText(
                        'پیش‌فاکتور فروش',
                        font: extraBold,
                        size: 23,
                        color: _white,
                        lineHeight: 1.25,
                      ),
                      pw.SizedBox(height: 3),
                      rtlText(
                        sellerName,
                        font: medium,
                        size: 9.5,
                        color: const PdfColor.fromInt(0xFFC9D8EF),
                      ),
                    ],
                  ),
                ),
                if (logo != null) ...[
                  pw.SizedBox(width: 12),
                  pw.ClipRRect(
                    horizontalRadius: 8,
                    verticalRadius: 8,
                    child: pw.Image(
                      pw.MemoryImage(logo),
                      width: 74,
                      height: 74,
                    ),
                  ),
                ],
              ],
            ),
          ),
          pw.SizedBox(height: 12),

          // ---- Meta + customer ------------------------------------------
          pw.Row(
            crossAxisAlignment: pw.CrossAxisAlignment.start,
            children: [
              pw.Expanded(
                flex: 12,
                child: pw.Container(
                  padding: const pw.EdgeInsets.all(11),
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
                      rtlText(
                        'مشخصات خریدار',
                        font: bold,
                        size: 10.5,
                        color: _navy,
                      ),
                      pw.SizedBox(height: 5),
                      labelValue(
                        'خریدار',
                        invoice.customer.name.trim().isEmpty
                            ? '—'
                            : invoice.customer.name.trim(),
                      ),
                      labelValue(
                        'تلفن',
                        invoice.customer.phone.trim().isEmpty
                            ? '—'
                            : faDigits(invoice.customer.phone.trim()),
                        ltr: true,
                      ),
                      labelValue(
                        'نشانی',
                        invoice.customer.address.trim().isEmpty
                            ? '—'
                            : invoice.customer.address.trim(),
                      ),
                    ],
                  ),
                ),
              ),
              pw.SizedBox(width: 10),
              pw.Expanded(
                flex: 9,
                child: pw.Container(
                  padding: const pw.EdgeInsets.all(11),
                  decoration: pw.BoxDecoration(
                    color: const PdfColor.fromInt(0xFFFBFCFE),
                    borderRadius: pw.BorderRadius.circular(8),
                    border: pw.Border.all(color: _line, width: 0.6),
                  ),
                  child: pw.Column(
                    crossAxisAlignment: pw.CrossAxisAlignment.stretch,
                    children: [
                      rtlText(
                        'مشخصات سند',
                        font: bold,
                        size: 10.5,
                        color: _navy,
                      ),
                      pw.SizedBox(height: 5),
                      labelValue(
                        'شماره',
                        invoice.number.trim().isEmpty
                            ? 'پیش‌نویس'
                            : invoice.number.trim(),
                        ltr: true,
                      ),
                      labelValue('تاریخ صدور', formatJalali(issuedAt)),
                      labelValue(
                        'اعتبار تا',
                        invoice.validUntil == null
                            ? '—'
                            : formatJalali(invoice.validUntil),
                      ),
                      if (brandLabel.isNotEmpty)
                        labelValue('برند کالا', brandLabel),
                    ],
                  ),
                ),
              ),
            ],
          ),
          pw.SizedBox(height: 10),

          // ---- Items table ---------------------------------------------
          pw.Container(
            decoration: pw.BoxDecoration(
              borderRadius: pw.BorderRadius.circular(8),
              border: pw.Border.all(color: _line, width: 0.6),
            ),
            child: pw.ClipRRect(
              horizontalRadius: 8,
              verticalRadius: 8,
              child: pw.Column(
                children: [
                  pw.Container(
                    color: _navySoft,
                    padding: const pw.EdgeInsets.symmetric(
                      horizontal: 6,
                      vertical: 8,
                    ),
                    child: pw.Row(
                      children: [
                        pw.Expanded(
                          flex: 11,
                          child: _headerText('مبلغ (تومان)', regular, bold),
                        ),
                        pw.Expanded(
                          flex: 10,
                          child: _headerText('قیمت واحد', regular, bold),
                        ),
                        pw.SizedBox(
                          width: 34,
                          child: _headerText('واحد', regular, bold),
                        ),
                        pw.SizedBox(
                          width: 34,
                          child: _headerText('تعداد', regular, bold),
                        ),
                        pw.Expanded(
                          flex: 26,
                          child: _headerText(
                            'شرح کالا و مشخصات',
                            regular,
                            bold,
                          ),
                        ),
                        pw.SizedBox(
                          width: 26,
                          child: _headerText('ردیف', regular, bold),
                        ),
                      ],
                    ),
                  ),
                  if (itemRows.isEmpty)
                    pw.Padding(
                      padding: const pw.EdgeInsets.all(18),
                      child: rtlText(
                        'هیچ قلمی در این پیش‌فاکتور ثبت نشده است.',
                        color: _muted,
                      ),
                    )
                  else
                    pw.Table(
                      columnWidths: const <int, pw.TableColumnWidth>{
                        0: pw.FlexColumnWidth(11),
                        1: pw.FlexColumnWidth(10),
                        2: pw.FixedColumnWidth(34),
                        3: pw.FixedColumnWidth(34),
                        4: pw.FlexColumnWidth(26),
                        5: pw.FixedColumnWidth(26),
                      },
                      children: itemRows,
                    ),
                ],
              ),
            ),
          ),
          pw.SizedBox(height: 10),

          // ---- Totals + notes ------------------------------------------
          pw.Row(
            crossAxisAlignment: pw.CrossAxisAlignment.start,
            children: [
              pw.Expanded(
                flex: 12,
                child: pw.Column(
                  crossAxisAlignment: pw.CrossAxisAlignment.stretch,
                  children: [
                    rtlText('توضیحات', font: bold, size: 9.6, color: _navy),
                    pw.SizedBox(height: 3),
                    rtlText(
                      invoice.notes.trim().isEmpty
                          ? 'شرایط این پیش‌فاکتور بر اساس توافق طرفین و اعتبار تاریخ درج‌شده است.'
                          : invoice.notes.trim(),
                      size: 8.4,
                      color: _text,
                      lineHeight: 1.6,
                    ),
                    pw.SizedBox(height: 7),
                    pw.Container(
                      padding: const pw.EdgeInsets.all(7),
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
                            'قیمت‌ها در زمان صدور ثبت شده‌اند و تغییرات بعدی لیست قیمت بر آن اثر ندارد.',
                            size: 7.3,
                            color: _muted,
                            lineHeight: 1.55,
                          ),
                          if (listNo.isNotEmpty) ...[
                            pw.SizedBox(height: 3),
                            rtlText(
                              'مبنای قیمت: ${listNo.isEmpty ? 'لیست رسمی' : 'لیست رسمی $listNo'}${sourceDate.isEmpty ? '' : ' مورخ $sourceDate'}',
                              size: 7.3,
                              color: _muted,
                              lineHeight: 1.55,
                            ),
                          ],
                        ],
                      ),
                    ),
                    pw.SizedBox(height: 10),
                    pw.Row(
                      children: [
                        pw.Expanded(
                          child: pw.Container(
                            height: 42,
                            alignment: pw.Alignment.center,
                            decoration: pw.BoxDecoration(
                              border: pw.Border.all(color: _line, width: 0.6),
                              borderRadius: pw.BorderRadius.circular(5),
                            ),
                            child: rtlText(
                              'مهر و امضای فروشنده',
                              size: 7.6,
                              color: _muted,
                            ),
                          ),
                        ),
                        pw.SizedBox(width: 8),
                        pw.Expanded(
                          child: pw.Container(
                            height: 42,
                            alignment: pw.Alignment.center,
                            decoration: pw.BoxDecoration(
                              border: pw.Border.all(color: _line, width: 0.6),
                              borderRadius: pw.BorderRadius.circular(5),
                            ),
                            child: rtlText(
                              'مهر و امضای خریدار',
                              size: 7.6,
                              color: _muted,
                            ),
                          ),
                        ),
                      ],
                    ),
                  ],
                ),
              ),
              pw.SizedBox(width: 12),
              pw.Expanded(
                flex: 8,
                child: pw.Container(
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
                ),
              ),
            ],
          ),
          pw.SizedBox(height: 12),
          pw.Container(height: 2.4, color: _gold),
          pw.SizedBox(height: 5),
          pw.Row(
            mainAxisAlignment: pw.MainAxisAlignment.spaceBetween,
            children: [
              rtlText(
                'پیش‌فاکتور • سامانه هوشمند مدیریت قیمت و صدور پیش‌فاکتور',
                size: 7.2,
                color: _muted,
              ),
              ltrText(
                'AZIN NEW PIPE IRAN',
                font: bold,
                size: 7.2,
                color: _navy,
              ),
            ],
          ),
        ],
      );
    }

    doc.addPage(
      pw.MultiPage(
        pageFormat: PdfPageFormat.a4,
        margin: const pw.EdgeInsets.fromLTRB(28, 26, 28, 28),
        theme: theme,
        maxPages: 30,
        footer: (context) => pw.Container(
          margin: const pw.EdgeInsets.only(top: 8),
          child: pw.Row(
            mainAxisAlignment: pw.MainAxisAlignment.spaceBetween,
            children: [
              rtlText(
                'شماره ${invoice.number.trim().isEmpty ? 'پیش‌نویس' : invoice.number.trim()}',
                size: 7,
                color: _muted,
              ),
              ltrText(
                '${context.pageNumber} / ${context.pagesCount}',
                size: 7,
                color: _muted,
              ),
            ],
          ),
        ),
        build: (context) => [buildContent(context)],
      ),
    );
    return doc.save();
  }

  pw.Widget _headerText(String text, pw.Font regular, pw.Font bold) => pw.Text(
    text,
    textAlign: pw.TextAlign.center,
    textDirection: pw.TextDirection.rtl,
    style: pw.TextStyle(
      font: bold,
      fontSize: 8.1,
      color: PdfColors.white,
      height: 1.3,
    ),
  );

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
