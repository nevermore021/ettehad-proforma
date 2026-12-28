import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:open_filex/open_filex.dart';
import 'package:printing/printing.dart';
import 'package:share_plus/share_plus.dart';
import 'package:url_launcher/url_launcher.dart';

import '../../core/api/api_client.dart';
import '../../core/models/models.dart';
import '../../core/providers.dart';
import '../../core/theme/app_colors.dart';
import '../../core/utils/formatters.dart';
import '../../widgets/common.dart';
import '../reports/report_issue_sheet.dart';
import 'invoice_editor_screen.dart';

class InvoicePreviewScreen extends ConsumerStatefulWidget {
  const InvoicePreviewScreen({
    super.key,
    required this.invoice,
    this.localPdfPath,
    this.readOnly = false,
  });

  final Invoice invoice;
  final String? localPdfPath;

  /// T1.6b / D-021: an older revision opened from the history sheet is shown
  /// strictly for viewing. No edit / revise / copy / delete / upload actions
  /// are offered, regardless of the document's own status.
  final bool readOnly;

  @override
  ConsumerState<InvoicePreviewScreen> createState() =>
      _InvoicePreviewScreenState();
}

class _InvoicePreviewScreenState extends ConsumerState<InvoicePreviewScreen> {
  late Invoice _invoice;
  String? _pdfPath;
  bool _building = false;
  bool _uploading = false;
  String? _pdfError;
  String? _uploadError;

  @override
  void initState() {
    super.initState();
    _invoice = widget.invoice;
    _pdfPath = widget.localPdfPath;
    WidgetsBinding.instance.addPostFrameCallback((_) => _preparePdf());
  }

  Future<void> _preparePdf({bool forceBuild = false}) async {
    if (_building) return;
    final existing = _pdfPath;
    final fileOk = existing != null && File(existing).existsSync();
    if (!fileOk || forceBuild) {
      setState(() {
        _building = true;
        _pdfError = null;
      });
      try {
        final state = ref.read(appControllerProvider);
        final brand = brandForSlug(state.brands, _invoice.brandId);
        final catalog = state.catalogs[_invoice.brandId];
        final file = await ref
            .read(invoicePdfServiceProvider)
            .save(_invoice, brand: brand, catalog: catalog);
        if (!mounted) return;
        setState(() {
          _pdfPath = file.path;
          _building = false;
        });
      } catch (_) {
        if (!mounted) return;
        setState(() {
          _building = false;
          _pdfError = 'ساخت فایل PDF ممکن نشد. لطفاً دوباره تلاش کنید.';
        });
        return;
      }
    }
    if (_invoice.pdfUrl.trim().isEmpty &&
        !_uploading &&
        _invoice.id > 0 &&
        !widget.readOnly) {
      await _uploadPdf();
    }
  }

  Future<void> _uploadPdf() async {
    if (_uploading) return;
    final path = _pdfPath;
    if (path == null || !File(path).existsSync()) {
      await _preparePdf(forceBuild: true);
      if (_pdfPath == null) return;
    }
    setState(() {
      _uploading = true;
      _uploadError = null;
    });
    try {
      final bytes = await File(_pdfPath!).readAsBytes();
      final updated = await ref
          .read(appControllerProvider.notifier)
          .uploadInvoicePdf(_invoice.id, bytes);
      if (!mounted) return;
      setState(() {
        _invoice = updated;
        _uploading = false;
      });
    } on ApiException catch (error) {
      if (!mounted) return;
      setState(() {
        _uploading = false;
        _uploadError = error.message;
      });
    } catch (_) {
      if (!mounted) return;
      setState(() {
        _uploading = false;
        _uploadError = 'بارگذاری فایل PDF روی سرور ممکن نشد.';
      });
    }
  }

  String get _shareText {
    final lines = <String>[
      'پیش‌فاکتور ${_invoice.number}',
      if (_invoice.customer.name.trim().isNotEmpty)
        'خریدار: ${_invoice.customer.name.trim()}',
      'مبلغ قابل پرداخت: ${formatNumber(_invoice.total)} تومان',
      if (_invoice.validUntil != null)
        'اعتبار تا: ${formatJalali(_invoice.validUntil)}',
      if (_invoice.pdfUrl.trim().isNotEmpty)
        'دریافت PDF: ${_invoice.pdfUrl.trim()}',
      '— ${ref.read(appControllerProvider).config.brandName}',
    ];
    return lines.join('\n');
  }

  Future<void> _share() async {
    final path = _pdfPath;
    if (path != null && File(path).existsSync()) {
      try {
        await SharePlus.instance.share(
          ShareParams(
            files: [XFile(path, mimeType: 'application/pdf')],
            text: _shareText,
            subject: 'پیش‌فاکتور ${_invoice.number}',
          ),
        );
        return;
      } catch (_) {
        // B-019: share sheet failed → copy as fallback and tell the user the
        // truth exactly once. Returning here stops the success snack from
        // replacing this error snack (showAppSnack hides the current one).
        await Clipboard.setData(ClipboardData(text: _shareText));
        if (mounted) {
          showAppSnack(
            context,
            'اشتراک‌گذاری فایل ممکن نشد؛ متن پیش‌فاکتور کپی شد.',
            error: true,
          );
        }
        return;
      }
    }
    await Clipboard.setData(ClipboardData(text: _shareText));
    if (mounted) showAppSnack(context, 'متن پیش‌فاکتور کپی شد.', success: true);
  }

  Future<void> _shareWhatsApp() async {
    final url = Uri.parse(
      'https://wa.me/?text=${Uri.encodeComponent(_shareText)}',
    );
    try {
      final opened = await launchUrl(url, mode: LaunchMode.externalApplication);
      if (!opened && mounted) {
        await _share();
      }
    } catch (_) {
      if (mounted) await _share();
    }
  }

  Future<void> _print() async {
    final path = _pdfPath;
    if (path == null) {
      await _preparePdf(forceBuild: true);
    }
    final current = _pdfPath;
    if (current == null || !File(current).existsSync()) {
      if (mounted) showAppSnack(context, 'فایل PDF آماده نیست.', error: true);
      return;
    }
    try {
      await Printing.layoutPdf(
        name: 'pishfactor-${_invoice.number}.pdf',
        onLayout: (_) async => File(current).readAsBytesSync(),
      );
    } catch (_) {
      if (mounted)
        showAppSnack(context, 'ارسال به چاپگر ممکن نشد.', error: true);
    }
  }

  Future<void> _openFile() async {
    final path = _pdfPath;
    if (path == null || !File(path).existsSync()) {
      await _preparePdf(forceBuild: true);
    }
    final current = _pdfPath;
    if (current == null) return;
    final result = await OpenFilex.open(current);
    if (!mounted) return;
    if (result.type != ResultType.done) {
      showAppSnack(
        context,
        'باز کردن فایل PDF ممکن نشد: ${result.message}',
        error: true,
      );
    }
  }

  Future<void> _edit() async {
    if (_invoice.isLocked) {
      await _revise();
      return;
    }
    await Navigator.of(context).pushReplacement(
      MaterialPageRoute<void>(
        builder: (_) => InvoiceEditorScreen(
          initialDraft: InvoiceDraft.fromInvoice(_invoice),
        ),
      ),
    );
  }

  /// Issued documents are immutable; correcting one creates a new revision
  /// (a draft linked to the same document chain) that can be edited and issued.
  /// The original stays in history.
  Future<void> _revise() async {
    final ok = await showConfirmDialog(
      context,
      title: 'ایجاد نسخه اصلاحی',
      message:
          'پیش‌فاکتور ${_invoice.number} صادر شده و دیگر قابل ویرایش مستقیم نیست. '
          'با ادامه، نسخهٔ اصلاحی جدیدی به‌صورت پیش‌نویس با همان اقلام ساخته می‌شود؛ '
          'نسخهٔ فعلی در تاریخچهٔ سند دست‌نخورده باقی می‌ماند و پس از صدور نسخهٔ جدید، '
          'نسخهٔ جدید مرجع جاری خواهد بود.',
      confirmLabel: 'ایجاد نسخه اصلاحی',
    );
    if (!ok || !mounted) return;
    try {
      final revised = await ref
          .read(appControllerProvider.notifier)
          .reviseInvoice(_invoice.id, status: 'draft');
      if (!mounted) return;
      showAppSnack(
        context,
        'نسخه اصلاحی (${revised.number}) ساخته شد؛ پس از ویرایش، آن را صادر کنید.',
        success: true,
      );
      await Navigator.of(context).pushReplacement(
        MaterialPageRoute<void>(
          builder: (_) => InvoiceEditorScreen(
            initialDraft: InvoiceDraft.fromInvoice(revised),
          ),
        ),
      );
    } on ApiException catch (error) {
      if (mounted) showAppSnack(context, error.message, error: true);
    } catch (_) {
      if (mounted) {
        showAppSnack(
          context,
          'ساخت نسخه اصلاحی ممکن نشد؛ اتصال اینترنت را بررسی کنید.',
          error: true,
        );
      }
    }
  }

  Future<void> _showHistory() async {
    try {
      final history = await ref
          .read(appControllerProvider.notifier)
          .fetchInvoiceHistory(_invoice.id);
      if (!mounted) return;
      Invoice? selected;
      await showAppSheet<void>(
        context,
        Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            const Padding(
              padding: EdgeInsets.only(bottom: 12),
              child: Text(
                'تاریخچه نسخه‌های سند',
                style: TextStyle(
                  fontFamily: 'Vazirmatn',
                  fontSize: 16,
                  fontWeight: FontWeight.w700,
                ),
              ),
            ),
            for (final item in history.reversed)
              Padding(
                padding: const EdgeInsets.only(bottom: 8),
                child: GlassCard(
                  key: Key('history-item-${item.id}'),
                  padding: const EdgeInsets.all(12),
                  // T1.6b / D-021: tapping a revision opens it read-only.
                  // The document already on screen needs no navigation.
                  onTap: () {
                    if (item.id != _invoice.id) selected = item;
                    Navigator.of(context).pop();
                  },
                  child: Row(
                    children: [
                      Icon(
                        item.isCurrent
                            ? Icons.verified_rounded
                            : Icons.history_rounded,
                        color: item.isCurrent
                            ? AppColors.success
                            : AppColors.textLow,
                        size: 20,
                      ),
                      const SizedBox(width: 10),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              item.number,
                              style: const TextStyle(
                                fontFamily: 'Vazirmatn',
                                fontWeight: FontWeight.w700,
                                fontSize: 13,
                              ),
                            ),
                            Text(
                              'نسخه ${faDigits(item.revision)} • '
                              '${item.isDraft ? 'پیش‌نویس' : 'صادرشده'} • '
                              '${formatNumber(item.total)} تومان'
                              '${item.isCurrent ? ' • نسخه جاری' : ''}',
                              style: Theme.of(context).textTheme.labelSmall
                                  ?.copyWith(
                                    color: AppColors.textMid,
                                    fontSize: 11,
                                  ),
                            ),
                          ],
                        ),
                      ),
                      const Icon(
                        Icons.chevron_left_rounded,
                        color: AppColors.textLow,
                        size: 20,
                      ),
                    ],
                  ),
                ),
              ),
            Text(
              'برای مشاهده، روی هر نسخه بزنید (نمایش فقط‌خواندنی). '
              'نسخه‌های قبلی صادرشده تغییرناپذیرند و در تاریخچه باقی می‌مانند؛ '
              'اصلاح سند با ساخت نسخهٔ جدید انجام می‌شود.',
              style: Theme.of(context).textTheme.labelSmall?.copyWith(
                color: AppColors.textLow,
                fontSize: 10.5,
                height: 1.6,
              ),
            ),
          ],
        ),
      );
      if (selected == null || !mounted) return;
      await Navigator.of(context).push(
        MaterialPageRoute<void>(
          builder: (_) =>
              InvoicePreviewScreen(invoice: selected!, readOnly: true),
        ),
      );
    } on ApiException catch (error) {
      if (mounted) showAppSnack(context, error.message, error: true);
    } catch (_) {
      if (mounted) {
        showAppSnack(context, 'دریافت تاریخچه ممکن نشد.', error: true);
      }
    }
  }

  Future<void> _copyAsNew() async {
    final draft = InvoiceDraft(
      number: '',
      status: 'issued',
      brandId: _invoice.brandId,
      brandName: _invoice.brandName,
      priceListVersion: _invoice.priceListVersion,
      customer: _invoice.customer,
      items: _invoice.items,
      discountValue: _invoice.discountValue,
      discountType: _invoice.discountType,
      taxPercent: _invoice.taxPercent,
      shipping: _invoice.shipping,
      notes: _invoice.notes,
      validUntil: DateTime.now().add(const Duration(days: 15)),
      source: 'manual',
      meta: {'copied_from': _invoice.id, 'copied_from_number': _invoice.number},
    );
    await Navigator.of(context).push(
      MaterialPageRoute<void>(
        builder: (_) => InvoiceEditorScreen(initialDraft: draft),
      ),
    );
  }

  Future<void> _delete() async {
    final ok = await showConfirmDialog(
      context,
      title: 'حذف پیش‌فاکتور',
      message:
          'آیا از حذف پیش‌فاکتور ${_invoice.number} مطمئن هستید؟ این عملیات قابل بازگشت نیست و فایل PDF آن نیز حذف می‌شود.',
      confirmLabel: 'حذف کن',
      destructive: true,
    );
    if (!ok || !mounted) return;
    try {
      await ref.read(appControllerProvider.notifier).deleteInvoice(_invoice.id);
      if (mounted) {
        Navigator.of(context).popUntil((route) => route.isFirst);
        showAppSnack(context, 'پیش‌فاکتور حذف شد.', success: true);
      }
    } on ApiException catch (error) {
      if (mounted) showAppSnack(context, error.message, error: true);
    } catch (_) {
      if (mounted)
        showAppSnack(context, 'حذف پیش‌فاکتور ممکن نشد.', error: true);
    }
  }

  @override
  Widget build(BuildContext context) {
    final invoice = _invoice;
    final isDraft = invoice.status == 'draft';
    final appearedFromPending = invoice.pdfUrl.trim().isNotEmpty;
    final readOnly = widget.readOnly;
    return Scaffold(
      backgroundColor: AppColors.navy900,
      appBar: AppBar(
        backgroundColor: AppColors.navy900,
        elevation: 0,
        scrolledUnderElevation: 0,
        leading: IconButton(
          tooltip: 'بازگشت',
          onPressed: () => Navigator.of(context).maybePop(),
          icon: const Icon(
            Icons.arrow_forward_rounded,
            color: AppColors.silverBright,
          ),
        ),
        title: Text(
          'پیش‌نمایش پیش‌فاکتور',
          style: const TextStyle(
            fontFamily: 'Vazirmatn',
            fontSize: 16,
            fontWeight: FontWeight.w700,
          ),
        ),
        actions: [
          ReportIssueAction(page: '/invoice-preview/${invoice.id}'),
          // T1.6b / D-021: an older revision is opened read-only — no copy,
          // no new revision, no delete, no share of a historical version.
          if (!readOnly)
            PopupMenuButton<String>(
              tooltip: 'اقدامات بیشتر',
              color: AppColors.surfaceHigher,
              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(14),
              ),
              icon: const Icon(
                Icons.more_vert_rounded,
                color: AppColors.silverBright,
              ),
              onSelected: (value) {
                if (value == 'copy') _copyAsNew();
                if (value == 'history') _showHistory();
                if (value == 'delete') _delete();
                if (value == 'text') {
                  Clipboard.setData(ClipboardData(text: _shareText));
                  showAppSnack(
                    context,
                    'متن پیش‌فاکتور کپی شد.',
                    success: true,
                  );
                }
              },
              itemBuilder: (context) => [
                PopupMenuItem(
                  value: 'copy',
                  child: Row(
                    children: [
                      Icon(Icons.content_copy_rounded, size: 18),
                      SizedBox(width: 7),
                      Text('کپی و صدور پیش‌فاکتور جدید'),
                    ],
                  ),
                ),
                PopupMenuItem(
                  value: 'text',
                  child: Row(
                    children: [
                      Icon(Icons.copy_all_rounded, size: 18),
                      SizedBox(width: 7),
                      Text('کپی متن خلاصه'),
                    ],
                  ),
                ),
                const PopupMenuItem(
                  value: 'history',
                  child: Row(
                    children: [
                      Icon(Icons.history_rounded, size: 18),
                      SizedBox(width: 7),
                      Text('تاریخچه نسخه‌ها'),
                    ],
                  ),
                ),
                // Only unsent drafts may be deleted; issued documents stay in
                // the audit trail and are corrected via a new revision.
                if (!_invoice.isLocked)
                  const PopupMenuItem(
                    value: 'delete',
                    child: Row(
                      children: [
                        Icon(
                          Icons.delete_outline_rounded,
                          size: 18,
                          color: AppColors.danger,
                        ),
                        SizedBox(width: 7),
                        Text(
                          'حذف پیش‌فاکتور',
                          style: TextStyle(color: AppColors.danger),
                        ),
                      ],
                    ),
                  ),
              ],
            ),
        ],
      ),
      body: AppBackground(
        child: ListView(
          padding: const EdgeInsets.fromLTRB(16, 4, 16, 28),
          children: [
            // ---- Header card ----
            GlassCard(
              padding: const EdgeInsets.all(15),
              radius: 22,
              gradient: const LinearGradient(
                begin: Alignment.topRight,
                end: Alignment.bottomLeft,
                colors: [Color(0xFF103166), Color(0xFF0C2142)],
              ),
              borderColor: AppColors.blue500.withValues(alpha: 0.32),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Row(
                    children: [
                      const AppLogo(size: 42),
                      const SizedBox(width: 10),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              'پیش‌فاکتور فروش',
                              style: Theme.of(context).textTheme.titleMedium
                                  ?.copyWith(fontSize: 14, color: Colors.white),
                            ),
                            const SizedBox(height: 2),
                            Text(
                              invoice.number.trim().isEmpty
                                  ? 'در حال شماره‌گذاری…'
                                  : invoice.number,
                              textDirection: TextDirection.ltr,
                              textAlign: TextAlign.right,
                              style: Theme.of(context).textTheme.labelSmall
                                  ?.copyWith(
                                    color: AppColors.blue200,
                                    fontSize: 11,
                                    letterSpacing: 0.6,
                                  ),
                            ),
                          ],
                        ),
                      ),
                      StatusBadge(
                        label: isDraft ? 'پیش‌نویس' : 'صادرشده',
                        tone: isDraft ? BadgeTone.warning : BadgeTone.success,
                        icon: isDraft
                            ? Icons.edit_outlined
                            : Icons.check_circle_outline_rounded,
                      ),
                    ],
                  ),
                  const SizedBox(height: 12),
                  Divider(
                    height: 1,
                    color: Colors.white.withValues(alpha: 0.1),
                  ),
                  const SizedBox(height: 10),
                  Row(
                    children: [
                      Expanded(
                        child: _Meta(
                          label: 'تاریخ صدور',
                          value: invoice.createdAt == null
                              ? formatJalali(DateTime.now())
                              : formatJalali(invoice.createdAt),
                        ),
                      ),
                      Expanded(
                        child: _Meta(
                          label: 'اعتبار تا',
                          value: invoice.validUntil == null
                              ? 'بدون تاریخ'
                              : formatJalali(invoice.validUntil),
                        ),
                      ),
                      Expanded(
                        child: _Meta(
                          label: 'برند',
                          value: invoice.brandName.trim().isEmpty
                              ? '—'
                              : invoice.brandName.trim(),
                        ),
                      ),
                    ],
                  ),
                ],
              ),
            ),
            const SizedBox(height: 11),
            // ---- Buyer + items summary ----
            GlassCard(
              padding: const EdgeInsets.all(14),
              radius: 20,
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Row(
                    children: [
                      const Icon(
                        Icons.person_outline_rounded,
                        size: 17,
                        color: AppColors.blue300,
                      ),
                      const SizedBox(width: 6),
                      Text(
                        'خریدار',
                        style: Theme.of(context).textTheme.titleSmall
                            ?.copyWith(fontSize: 12.3),
                      ),
                    ],
                  ),
                  const SizedBox(height: 7),
                  Text(
                    invoice.customer.name.trim().isEmpty
                        ? 'نام خریدار ثبت نشده'
                        : invoice.customer.name.trim(),
                    style: Theme.of(context).textTheme.titleMedium
                        ?.copyWith(fontSize: 14),
                  ),
                  const SizedBox(height: 4),
                  Text(
                    [
                      if (invoice.customer.phone.trim().isNotEmpty)
                        faDigits(invoice.customer.phone.trim()),
                      if (invoice.customer.address.trim().isNotEmpty)
                        invoice.customer.address.trim(),
                    ].join('  •  '),
                    style: Theme.of(context).textTheme.bodySmall
                        ?.copyWith(fontSize: 11, height: 1.65),
                  ),
                  const SizedBox(height: 11),
                  Divider(
                    height: 1,
                    color: Colors.white.withValues(alpha: 0.07),
                  ),
                  const SizedBox(height: 9),
                  ...invoice.items.asMap().entries.map((entry) {
                    final item = entry.value;
                    final details = [
                      if (item.productCode.trim().isNotEmpty)
                        'کد ${item.productCode.trim()}',
                      if (item.size.trim().isNotEmpty)
                        'سایز ${item.size.trim()}',
                      if (item.spec.trim().isNotEmpty) item.spec.trim(),
                    ].join(' • ');
                    return Padding(
                      padding: const EdgeInsets.only(bottom: 7),
                      child: Row(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Container(
                            width: 22,
                            height: 22,
                            alignment: Alignment.center,
                            decoration: BoxDecoration(
                              color: AppColors.blue500.withValues(alpha: 0.1),
                              borderRadius: BorderRadius.circular(7),
                            ),
                            child: Text(
                              faDigits(entry.key + 1),
                              style: const TextStyle(
                                fontFamily: 'Vazirmatn',
                                fontSize: 9.6,
                                color: AppColors.blue200,
                                fontWeight: FontWeight.w700,
                              ),
                            ),
                          ),
                          const SizedBox(width: 8),
                          Expanded(
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Text(
                                  item.description.trim().isEmpty
                                      ? 'کالای بدون شرح'
                                      : item.description.trim(),
                                  style: Theme.of(context).textTheme.titleSmall
                                      ?.copyWith(fontSize: 11.8, height: 1.5),
                                ),
                                if (details.isNotEmpty)
                                  Text(
                                    '$details • ${faDigits(item.quantity)} ${item.unit}',
                                    style: Theme.of(context)
                                        .textTheme
                                        .labelSmall
                                        ?.copyWith(
                                          color: AppColors.textLow,
                                          fontSize: 9.5,
                                          height: 1.6,
                                        ),
                                  ),
                                if (item.needsReview)
                                  Text(
                                    'نیازمند بازبینی دستی',
                                    style: Theme.of(context)
                                        .textTheme
                                        .labelSmall
                                        ?.copyWith(
                                          color: AppColors.warning,
                                          fontSize: 9.2,
                                        ),
                                  ),
                              ],
                            ),
                          ),
                          const SizedBox(width: 8),
                          Text(
                            '${formatNumber(item.total)} تومان',
                            style: Theme.of(context).textTheme.labelMedium
                                ?.copyWith(
                                  fontSize: 10.8,
                                  color: AppColors.goldText,
                                  fontWeight: FontWeight.w700,
                                ),
                          ),
                        ],
                      ),
                    );
                  }),
                  Divider(
                    height: 14,
                    color: Colors.white.withValues(alpha: 0.07),
                  ),
                  _PreviewTotals(invoice: invoice),
                ],
              ),
            ),
            if (invoice.notes.trim().isNotEmpty) ...[
              const SizedBox(height: 10),
              GlassCard(
                padding: const EdgeInsets.all(13),
                radius: 17,
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      children: [
                        const Icon(
                          Icons.notes_rounded,
                          size: 16,
                          color: AppColors.gold,
                        ),
                        const SizedBox(width: 6),
                        Text(
                          'توضیحات',
                          style: Theme.of(context).textTheme.titleSmall
                              ?.copyWith(fontSize: 11.8),
                        ),
                      ],
                    ),
                    const SizedBox(height: 5),
                    Text(
                      invoice.notes.trim(),
                      style: Theme.of(context).textTheme.bodySmall
                          ?.copyWith(height: 1.8, fontSize: 11.2),
                    ),
                  ],
                ),
              ),
            ],
            const SizedBox(height: 11),
            // ---- PDF action grid ----
            GlassCard(
              padding: const EdgeInsets.all(13),
              radius: 20,
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Row(
                    children: [
                      const Icon(
                        Icons.picture_as_pdf_outlined,
                        size: 18,
                        color: AppColors.blue300,
                      ),
                      const SizedBox(width: 6),
                      Expanded(
                        child: Text(
                          'فایل PDF پیش‌فاکتور',
                          style: Theme.of(context).textTheme.titleSmall
                              ?.copyWith(fontSize: 12.5),
                        ),
                      ),
                      if (_building || _uploading)
                        const SizedBox(
                          width: 15,
                          height: 15,
                          child: CircularProgressIndicator(
                            strokeWidth: 2,
                            color: AppColors.blue300,
                          ),
                        )
                      else if (appearedFromPending ||
                          invoice.pdfUrl.trim().isNotEmpty)
                        const StatusBadge(
                          label: 'آنلاین',
                          tone: BadgeTone.success,
                          icon: Icons.cloud_done_outlined,
                        )
                      else
                        StatusBadge(
                          label: 'محلی',
                          tone: BadgeTone.neutral,
                          icon: Icons.phone_android_rounded,
                        ),
                    ],
                  ),
                  if (_pdfError != null) ...[
                    const SizedBox(height: 8),
                    InlineError(
                      message: _pdfError!,
                      onRetry: () => _preparePdf(forceBuild: true),
                    ),
                  ],
                  if (_uploadError != null) ...[
                    const SizedBox(height: 8),
                    InlineError(
                      message:
                          'PDF محلی ساخته شد، اما بارگذاری آنلاین انجام نشد: $_uploadError',
                      onRetry: _uploadPdf,
                    ),
                  ],
                  if (invoice.pdfUrl.trim().isEmpty && !_uploading) ...[
                    const SizedBox(height: 7),
                    Row(
                      children: [
                        Expanded(
                          child: Text(
                            'برای ارسال لینک در واتساپ یا پیامک، PDF باید روی سرور بارگذاری شود.',
                            style: Theme.of(context).textTheme.labelSmall
                                ?.copyWith(
                                  color: AppColors.textLow,
                                  fontSize: 9.6,
                                  height: 1.6,
                                ),
                          ),
                        ),
                        TextButton(
                          onPressed: _uploadPdf,
                          child: const Text(
                            'بارگذاری آنلاین',
                            style: TextStyle(
                              fontSize: 10.8,
                              fontWeight: FontWeight.w700,
                            ),
                          ),
                        ),
                      ],
                    ),
                  ],
                  const SizedBox(height: 8),
                  Row(
                    children: [
                      Expanded(
                        child: _ActionTile(
                          icon: Icons.share_rounded,
                          label: 'اشتراک‌گذاری',
                          onTap: _share,
                          color: AppColors.blue300,
                        ),
                      ),
                      const SizedBox(width: 7),
                      Expanded(
                        child: _ActionTile(
                          icon: Icons.chat_rounded,
                          label: 'واتساپ',
                          onTap: _shareWhatsApp,
                          color: AppColors.success,
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 7),
                  Row(
                    children: [
                      Expanded(
                        child: _ActionTile(
                          icon: Icons.print_rounded,
                          label: 'چاپ',
                          onTap: _print,
                          color: AppColors.gold,
                        ),
                      ),
                      const SizedBox(width: 7),
                      Expanded(
                        child: _ActionTile(
                          icon: Icons.open_in_new_rounded,
                          label: 'باز کردن فایل',
                          onTap: _openFile,
                          color: AppColors.cyan,
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 11),
                  ClipRRect(
                    borderRadius: BorderRadius.circular(15),
                    child: Container(
                      height: 480,
                      decoration: BoxDecoration(
                        color: AppColors.navy900,
                        border: Border.all(color: AppColors.border),
                        borderRadius: BorderRadius.circular(15),
                      ),
                      child: _building
                          ? const Center(
                              child: Column(
                                mainAxisSize: MainAxisSize.min,
                                children: [
                                  CircularProgressIndicator(
                                    color: AppColors.blue300,
                                  ),
                                  SizedBox(height: 12),
                                  Text(
                                    'در حال ساخت PDF…',
                                    style: TextStyle(
                                      fontFamily: 'Vazirmatn',
                                      fontSize: 11.5,
                                      color: AppColors.textMid,
                                    ),
                                  ),
                                ],
                              ),
                            )
                          : _pdfPath != null && File(_pdfPath!).existsSync()
                          ? PdfPreview(
                              build: (_) async =>
                                  File(_pdfPath!).readAsBytesSync(),
                              pdfFileName: 'pishfactor-${_invoice.number}.pdf',
                              allowPrinting: false,
                              allowSharing: false,
                              canChangePageFormat: false,
                              canChangeOrientation: false,
                              canDebug: false,
                              useActions: false,
                              dynamicLayout: false,
                              dpi: 150,
                              padding: const EdgeInsets.all(8),
                              scrollViewDecoration: const BoxDecoration(
                                color: AppColors.navy800,
                              ),
                              loadingWidget: const Center(
                                child: CircularProgressIndicator(
                                  color: AppColors.blue300,
                                ),
                              ),
                            )
                          : const Center(
                              child: Icon(
                                Icons.picture_as_pdf_outlined,
                                size: 44,
                                color: AppColors.textLow,
                              ),
                            ),
                    ),
                  ),
                ],
              ),
            ),
            const SizedBox(height: 12),
            if (readOnly)
              // T1.6b / D-021: historical revision is view-only. Nothing here
              // can edit, revise, copy, delete or upload it.
              Container(
                key: const Key('history-readonly-banner'),
                padding: const EdgeInsets.symmetric(
                  horizontal: 12,
                  vertical: 10,
                ),
                decoration: BoxDecoration(
                  color: AppColors.blue400.withValues(alpha: 0.10),
                  borderRadius: BorderRadius.circular(16),
                  border: Border.all(
                    color: AppColors.blue400.withValues(alpha: 0.35),
                  ),
                ),
                child: Row(
                  children: [
                    const Icon(
                      Icons.lock_outline_rounded,
                      size: 18,
                      color: AppColors.silverBright,
                    ),
                    const SizedBox(width: 8),
                    Expanded(
                      child: Text(
                        'نمایش فقط‌خواندنی نسخهٔ تاریخی — این نسخه قابل ویرایش نیست؛ '
                        'برای تغییر، از پیش‌نمایش نسخهٔ جاری «ایجاد نسخه اصلاحی» را بزنید.',
                        style: Theme.of(context).textTheme.labelSmall?.copyWith(
                          color: AppColors.silverBright,
                          fontSize: 11,
                          height: 1.6,
                        ),
                      ),
                    ),
                  ],
                ),
              )
            else ...[
              Row(
                children: [
                  Expanded(
                    child: SoftButton(
                      key: const Key('preview-edit'),
                      label: _invoice.status == 'draft'
                          ? 'تکمیل و صدور'
                          : 'ایجاد نسخه اصلاحی',
                      icon: _invoice.status == 'draft'
                          ? Icons.edit_outlined
                          : Icons.difference_outlined,
                      onPressed: _edit,
                      height: 46,
                    ),
                  ),
                  const SizedBox(width: 8),
                  Expanded(
                    child: SoftButton(
                      label: 'کپی و صدور جدید',
                      icon: Icons.content_copy_rounded,
                      onPressed: _copyAsNew,
                      height: 46,
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 10),
              Center(
                child: Text(
                  'این سند پیش‌فاکتور است و سند مالیاتی محسوب نمی‌شود • قیمت‌ها Snapshot زمان صدور هستند',
                  textAlign: TextAlign.center,
                  style: Theme.of(context).textTheme.labelSmall?.copyWith(
                    color: AppColors.textLow,
                    fontSize: 9.2,
                    height: 1.6,
                  ),
                ),
              ),
            ],
          ],
        ),
      ),
      bottomNavigationBar: SafeArea(
        top: false,
        child: Container(
          padding: const EdgeInsets.fromLTRB(14, 9, 14, 10),
          decoration: BoxDecoration(
            color: const Color(0xF20A172B),
            border: Border(
              top: BorderSide(
                color: Colors.white.withValues(alpha: 0.08),
                width: 0.8,
              ),
            ),
          ),
          child: GradientButton(
            key: const Key('preview-share'),
            label: 'اشتراک‌گذاری PDF پیش‌فاکتور',
            icon: Icons.share_rounded,
            height: 48,
            onPressed: _building ? null : _share,
          ),
        ),
      ),
    );
  }
}

class _Meta extends StatelessWidget {
  const _Meta({required this.label, required this.value});
  final String label;
  final String value;

  @override
  Widget build(BuildContext context) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          label,
          style: Theme.of(context).textTheme.labelSmall
              ?.copyWith(color: const Color(0xFFA9C1E4), fontSize: 9.2),
        ),
        const SizedBox(height: 2),
        Text(
          value,
          maxLines: 2,
          overflow: TextOverflow.ellipsis,
          style: Theme.of(context).textTheme.labelMedium?.copyWith(
            color: Colors.white,
            fontSize: 10.8,
            fontWeight: FontWeight.w600,
            height: 1.5,
          ),
        ),
      ],
    );
  }
}

class _PreviewTotals extends StatelessWidget {
  const _PreviewTotals({required this.invoice});
  final Invoice invoice;

  @override
  Widget build(BuildContext context) {
    Widget row(String label, String value, {bool strong = false}) => Padding(
      padding: const EdgeInsets.symmetric(vertical: 3),
      child: Row(
        children: [
          Expanded(
            child: Text(
              label,
              style: Theme.of(context).textTheme.bodySmall?.copyWith(
                color: strong ? AppColors.white : AppColors.textMid,
                fontSize: strong ? 12.5 : 11,
                fontWeight: strong ? FontWeight.w700 : FontWeight.w500,
              ),
            ),
          ),
          Text(
            value,
            style: Theme.of(context).textTheme.titleSmall?.copyWith(
              color: strong ? AppColors.goldText : AppColors.silverBright,
              fontSize: strong ? 15 : 11.3,
              fontWeight: strong ? FontWeight.w800 : FontWeight.w600,
            ),
          ),
        ],
      ),
    );
    return Column(
      children: [
        row('جمع اقلام', '${formatNumber(invoice.subtotal)} تومان'),
        if (invoice.discountAmount > 0)
          row(
            invoice.discountType == 'percent'
                ? 'تخفیف (${formatPercent(invoice.discountValue.toDouble())})'
                : 'تخفیف',
            '− ${formatNumber(invoice.discountAmount)} تومان',
          ),
        if (invoice.shipping > 0)
          row('هزینه حمل', '${formatNumber(invoice.shipping)} تومان'),
        if (invoice.taxAmount > 0)
          row(
            'مالیات بر ارزش افزوده (${formatPercent(invoice.taxPercent)})',
            '${formatNumber(invoice.taxAmount)} تومان',
          ),
        Divider(height: 12, color: Colors.white.withValues(alpha: 0.08)),
        row(
          'مبلغ قابل پرداخت',
          '${formatNumber(invoice.total)} تومان',
          strong: true,
        ),
      ],
    );
  }
}

class _ActionTile extends StatelessWidget {
  const _ActionTile({
    required this.icon,
    required this.label,
    required this.onTap,
    required this.color,
  });
  final IconData icon;
  final String label;
  final VoidCallback onTap;
  final Color color;

  @override
  Widget build(BuildContext context) {
    return Material(
      color: color.withValues(alpha: 0.08),
      borderRadius: BorderRadius.circular(13),
      child: InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(13),
        child: Container(
          height: 44,
          padding: const EdgeInsets.symmetric(horizontal: 8),
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(13),
            border: Border.all(
              color: color.withValues(alpha: 0.22),
              width: 0.7,
            ),
          ),
          child: Row(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              Icon(icon, size: 18, color: color),
              const SizedBox(width: 6),
              Flexible(
                child: Text(
                  label,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(
                    fontFamily: 'Vazirmatn',
                    fontSize: 11,
                    color: AppColors.silverBright,
                    fontWeight: FontWeight.w600,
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
