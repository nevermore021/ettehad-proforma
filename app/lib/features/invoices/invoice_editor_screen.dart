import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/api/api_client.dart';
import '../../core/models/models.dart';
import '../../core/providers.dart';
import '../../core/state/app_controller.dart' show InvoiceQueuedOffline;
import '../../core/services/invoice_parser.dart';
import '../../core/theme/app_colors.dart';
import '../../core/utils/formatters.dart';
import '../../widgets/common.dart';
import '../reports/report_issue_sheet.dart';
import '../scan/scan_ui_utils.dart';
import 'catalog_picker.dart';
import 'invoice_preview_screen.dart';

class InvoiceEditorScreen extends ConsumerStatefulWidget {
  const InvoiceEditorScreen({
    super.key,
    this.initialDraft,
    this.extraction,
    this.historyEntryId,
  });

  final InvoiceDraft? initialDraft;
  final ExtractionResult? extraction;

  /// When this editor was opened from a scan attempt, every saved draft/issued
  /// invoice is appended as a user-edit snapshot on that history entry. The
  /// stored model output is never overwritten; only an edit snapshot is added.
  final String? historyEntryId;

  @override
  ConsumerState<InvoiceEditorScreen> createState() =>
      _InvoiceEditorScreenState();
}

class _InvoiceEditorScreenState extends ConsumerState<InvoiceEditorScreen> {
  final _formKey = GlobalKey<FormState>();
  late InvoiceDraft _draft;
  late final TextEditingController _numberCtrl;
  late final TextEditingController _nameCtrl;
  late final TextEditingController _phoneCtrl;
  late final TextEditingController _addressCtrl;
  late final TextEditingController _notesCtrl;
  late final TextEditingController _discountCtrl;
  late final TextEditingController _shippingCtrl;
  late final TextEditingController _taxCtrl;
  late String _discountType;
  DateTime? _validUntil;
  bool _savingDraft = false;
  bool _issuing = false;
  String? _validationMessage;

  bool get _busy => _savingDraft || _issuing;

  @override
  void initState() {
    super.initState();
    final initial =
        widget.initialDraft ??
        InvoiceDraft(
          status: 'issued',
          brandId: 'iran-ettehad',
          validUntil: DateTime.now().add(const Duration(days: 15)),
        );
    _draft = InvoiceDraft.fromInvoice(
      Invoice(
        id: initial.id ?? 0,
        number: initial.number,
        status: initial.status,
        brandId: initial.brandId,
        brandName: initial.brandName,
        priceListVersion: initial.priceListVersion,
        customer: initial.customer,
        items: initial.items,
        discountValue: initial.discountValue,
        discountType: initial.discountType,
        taxPercent: initial.taxPercent,
        shipping: initial.shipping,
        notes: initial.notes,
        validUntil: initial.validUntil,
        source: initial.source,
        meta: initial.meta,
      ),
    );
    // A new scan/blank document has no server id. The Invoice model requires
    // an int id, so the bridge above produces 0; never send that as an
    // existing id. saveInvoice() uses POST only when draft.id == null, while
    // an id of 0 became `PUT /invoices/0` (404) and no invoice was created.
    if ((_draft.id ?? 0) <= 0) {
      _draft.id = null;
    }
    final rawDiscount = initial.discountValue;
    _discountType = initial.discountType == 'percent' ? 'percent' : 'amount';
    _numberCtrl = TextEditingController(text: initial.number);
    _nameCtrl = TextEditingController(text: initial.customer.name);
    _phoneCtrl = TextEditingController(
      text: faDigits(normalizeDigits(initial.customer.phone)),
    );
    _addressCtrl = TextEditingController(text: initial.customer.address);
    _notesCtrl = TextEditingController(text: initial.notes);
    _discountCtrl = TextEditingController(
      text: rawDiscount == 0 ? '' : faDigits(rawDiscount.toString()),
    );
    _shippingCtrl = TextEditingController(
      text: initial.shipping == 0 ? '' : faDigits(initial.shipping.toString()),
    );
    _taxCtrl = TextEditingController(
      text: initial.taxPercent == 0
          ? ''
          : faDigits(
              initial.taxPercent == initial.taxPercent.roundToDouble()
                  ? initial.taxPercent.toInt().toString()
                  : initial.taxPercent.toString(),
            ),
    );
    _validUntil =
        initial.validUntil ?? DateTime.now().add(const Duration(days: 15));
  }

  @override
  void dispose() {
    _numberCtrl.dispose();
    _nameCtrl.dispose();
    _phoneCtrl.dispose();
    _addressCtrl.dispose();
    _notesCtrl.dispose();
    _discountCtrl.dispose();
    _shippingCtrl.dispose();
    _taxCtrl.dispose();
    super.dispose();
  }

  int _parseInt(String raw) {
    final digits = normalizeDigits(raw).replaceAll(RegExp(r'[^0-9۰-۹٠-٩]'), '');
    return int.tryParse(normalizeDigits(digits)) ?? 0;
  }

  double _parseDouble(String raw) {
    final value = normalizeDigits(raw).replaceAll('٫', '.').replaceAll(',', '');
    return double.tryParse(value) ?? 0;
  }

  InvoiceTotals _totals() => InvoiceTotals.calculate(
    items: _draft.items,
    discountValue: _parseInt(_discountCtrl.text),
    discountType: _discountType,
    taxPercent: _parseDouble(_taxCtrl.text),
    shipping: _parseInt(_shippingCtrl.text),
  );

  InvoiceDraft _currentDraft(String status) {
    final brand = _brandFor(_draft.brandId);
    final catalog = _catalogFor(_draft.brandId);
    return InvoiceDraft(
      id: _draft.id,
      number: _numberCtrl.text.trim(),
      status: status,
      brandId: _draft.brandId,
      brandName: brand?.name ?? _draft.brandName,
      priceListVersion: catalog?.version ?? _draft.priceListVersion,
      customer: CustomerInfo(
        name: _nameCtrl.text.trim(),
        phone: normalizeDigits(_phoneCtrl.text)
            .replaceAll(RegExp(r'[^0-9]'), ''),
        address: _addressCtrl.text.trim(),
      ),
      items: _draft.items,
      discountValue: _parseInt(_discountCtrl.text),
      discountType: _discountType,
      // Normalized to at most 2 decimals exactly like the server; the input
      // itself is validated to 0..100 in _validate().
      taxPercent: InvoiceTotals.normalizeTaxPercent(
        _parseDouble(_taxCtrl.text),
      ),
      shipping: _parseInt(_shippingCtrl.text),
      notes: _notesCtrl.text.trim(),
      validUntil: _validUntil,
      source: _draft.source,
      meta: _draft.meta,
    );
  }

  Brand? _brandFor(String slug) =>
      brandForSlug(ref.read(appControllerProvider).brands, slug);

  Catalog? _catalogFor(String slug) =>
      ref.read(appControllerProvider).catalogs[slug];

  bool _validate() {
    String? message;
    if (_draft.items.isEmpty) {
      message = 'حداقل یک قلم به پیش‌فاکتور اضافه کنید.';
    } else if (_nameCtrl.text.trim().isEmpty) {
      message = 'نام خریدار را وارد کنید.';
    } else if (!RegExp(r'^0\d{10}$').hasMatch(
      normalizeDigits(_phoneCtrl.text).replaceAll(RegExp(r'\D'), ''),
    )) {
      message = 'شماره تماس خریدار معتبر نیست؛ شماره موبایل ۱۱ رقمی (۰۹…) یا تلفن ثابت (۰۲۱…) وارد کنید.';
    } else if (_draft.items.any(
      (item) => item.description.trim().isEmpty || item.quantity < 1,
    )) {
      message = 'شرح و تعداد همه اقلام باید معتبر باشد.';
    } else if (!_parseDouble(_taxCtrl.text).isFinite ||
        _parseDouble(_taxCtrl.text) < 0 ||
        _parseDouble(_taxCtrl.text) > 100) {
      message = 'درصد مالیات باید عددی بین ۰ تا ۱۰۰ باشد.';
    }
    if (message != null) {
      setState(() => _validationMessage = message);
      showAppSnack(context, message, error: true);
      return false;
    }
    setState(() => _validationMessage = null);
    return true;
  }

  /// List of verifier-mismatch field labels, if the extraction carries a
  /// verification status that requires review.
  bool _verificationNeedsAttention() {
    final status = (widget.extraction?.verification?['status'] ?? '')
        .toString()
        .trim();
    return const {'disagreed', 'unavailable', 'agreed_empty'}.contains(status);
  }

  /// Explicit confirmation gate before final issuance.
  ///
  /// Saving a draft is always allowed so the user can come back later, but an
  /// issued invoice may only be created after the user explicitly confirms
  /// that unverified rows / verifier mismatches were reviewed. Cancelling the
  /// dialog ("بازگشت و اصلاح") leaves the editor untouched.
  Future<bool> _confirmUnverifiedIssuance() async {
    final reviewItems = _draft.items
        .where((item) => item.needsReview)
        .toList(growable: false);
    final verificationMismatch = _verificationNeedsAttention();
    if (reviewItems.isEmpty && !verificationMismatch) return true;
    final extraction = widget.extraction;
    final status = (extraction?.verification?['status'] ?? '')
        .toString()
        .trim();
    final mismatchFields = (extraction?.verificationMismatches ?? const [])
        .map((m) => scanMismatchFieldLabel((m['field'] ?? '').toString()))
        .where((label) => label.trim().isNotEmpty)
        .toSet()
        .toList(growable: false);
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        key: const Key('editor-issue-gate-dialog'),
        title: const Text('برخی اطلاعات هنوز تأیید نشده‌اند'),
        content: SingleChildScrollView(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            mainAxisSize: MainAxisSize.min,
            children: [
              if (reviewItems.isNotEmpty) ...[
                Text(
                  '${faDigits(reviewItems.length)} قلم هنوز علامت «نیازمند بازبینی» دارند و ممکن است شرح، تعداد یا قیمت آن‌ها نادرست باشد:',
                  style: Theme.of(dialogContext).textTheme.bodyMedium
                      ?.copyWith(height: 1.8),
                ),
                const SizedBox(height: 6),
                for (final item in reviewItems.take(5))
                  Padding(
                    padding: const EdgeInsets.only(bottom: 3),
                    child: Text(
                      '• ${item.description.trim().isEmpty ? 'کالای بدون شرح' : item.description.trim()}'
                      ' — ${faDigits(item.quantity)} ${item.unit} × ${formatNumber(item.unitPrice)} تومان',
                      style: Theme.of(dialogContext).textTheme.bodySmall
                          ?.copyWith(
                            color: AppColors.warning,
                            fontSize: 11,
                            height: 1.7,
                          ),
                    ),
                  ),
                if (reviewItems.length > 5)
                  Text(
                    'و ${faDigits(reviewItems.length - 5)} قلم دیگر…',
                    style: Theme.of(dialogContext).textTheme.labelSmall
                        ?.copyWith(color: AppColors.textMid, fontSize: 10.5),
                  ),
                const SizedBox(height: 8),
              ],
              if (verificationMismatch) ...[
                Text(
                  status == 'disagreed'
                      ? 'نتیجه با مدل بازبین اختلاف دارد (خروجی مدل اصلی حفظ شده و به‌صورت خودکار جایگزین نشده است).'
                      : status == 'unavailable'
                      ? 'مدل بازبین در دسترس نبود؛ خروجی مدل اصلی تأیید مستقل نشده است.'
                      : 'مدل بازبین روی خروجی خالی توافق کرده است؛ اطلاعات باید دستی بررسی شوند.',
                  style: Theme.of(dialogContext).textTheme.bodyMedium
                      ?.copyWith(height: 1.8),
                ),
                if (mismatchFields.isNotEmpty) ...[
                  const SizedBox(height: 4),
                  Text(
                    'فیلدهای اختلافی: ${mismatchFields.join('، ')}',
                    style: Theme.of(dialogContext).textTheme.bodySmall
                        ?.copyWith(
                          color: AppColors.warning,
                          fontSize: 11,
                          height: 1.7,
                        ),
                  ),
                ],
                const SizedBox(height: 8),
              ],
              Text(
                'صدور نهایی با اطلاعات تأییدنشده ممکن است پیش‌فاکتور نادرستی ایجاد کند. پیشنهاد می‌شود «بازگشت و اصلاح» را انتخاب کنید و اقلام را در ویرایشگر بررسی کنید. ادامه فقط با انتخاب صریح «تأیید و صدور» انجام می‌شود.',
                style: Theme.of(dialogContext).textTheme.bodySmall
                    ?.copyWith(height: 1.8),
              ),
            ],
          ),
        ),
        actionsPadding: const EdgeInsets.fromLTRB(16, 0, 16, 14),
        actions: [
          TextButton(
            key: const Key('editor-issue-gate-cancel'),
            onPressed: () => Navigator.of(dialogContext).pop(false),
            child: const Text(
              'بازگشت و اصلاح',
              style: TextStyle(color: AppColors.textMid),
            ),
          ),
          FilledButton(
            key: const Key('editor-issue-gate-confirm'),
            onPressed: () => Navigator.of(dialogContext).pop(true),
            style: FilledButton.styleFrom(
              minimumSize: const Size(92, 44),
              backgroundColor: AppColors.warning,
              foregroundColor: const Color(0xFF1A1305),
              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(12),
              ),
            ),
            child: const Text('تأیید و صدور'),
          ),
        ],
      ),
    );
    return confirmed == true;
  }

  /// Appends the saved draft as a user-edit snapshot on the originating scan
  /// history entry, when this editor was opened from a scan. Failures here
  /// never turn a successful invoice save into an error.
  Future<void> _recordUserEdit(InvoiceDraft draft, {int? invoiceId}) async {
    final entryId = widget.historyEntryId;
    if (entryId == null || entryId.trim().isEmpty) return;
    try {
      await ref
          .read(scanHistoryStoreProvider)
          .appendUserEdit(
            entryId,
            draft: draft.toPayload(),
            invoiceId: invoiceId,
          );
    } catch (_) {
      // History snapshots are best-effort; the invoice save already succeeded.
    }
  }

  Future<void> _save({required bool issue}) async {
    FocusScope.of(context).unfocus();
    if (_busy) return;
    if (!_validate()) return;
    if (issue) {
      final confirmed = await _confirmUnverifiedIssuance();
      if (!confirmed || !mounted) return;
    }
    final draft = _currentDraft(issue ? 'issued' : 'draft');
    setState(() {
      if (issue) {
        _issuing = true;
      } else {
        _savingDraft = true;
      }
    });
    final controller = ref.read(appControllerProvider.notifier);
    try {
      final saved = await controller.saveInvoice(draft);
      await _recordUserEdit(draft, invoiceId: saved.id);
      if (!mounted) return;
      setState(() {
        _draft = InvoiceDraft.fromInvoice(saved);
        _numberCtrl.text = saved.number;
        _savingDraft = false;
        _issuing = false;
      });
      if (!issue) {
        showAppSnack(context, 'پیش‌نویس با موفقیت ذخیره شد.', success: true);
        return;
      }

      // Build the PDF locally, then upload so it can be shared as a link.
      File? localPdf;
      var finalInvoice = saved;
      try {
        final pdfService = ref.read(invoicePdfServiceProvider);
        localPdf = await pdfService.save(
          saved,
          brand: _brandFor(saved.brandId),
          catalog: _catalogFor(saved.brandId),
        );
        final bytes = await localPdf.readAsBytes();
        try {
          finalInvoice = await controller.uploadInvoicePdf(saved.id, bytes);
        } on ApiException catch (error) {
          if (mounted) {
            showAppSnack(
              context,
              'پیش‌فاکتور صادر شد، اما بارگذاری PDF آنلاین انجام نشد: ${error.message}',
              error: true,
            );
          }
        } catch (_) {
          if (mounted) {
            showAppSnack(
              context,
              'پیش‌فاکتور صادر شد، اما بارگذاری PDF آنلاین انجام نشد. در صفحه پیش‌نمایش دوباره تلاش کنید.',
              error: true,
            );
          }
        }
      } catch (_) {
        if (mounted) {
          showAppSnack(
            context,
            'پیش‌فاکتور صادر شد، اما ساخت فایل PDF ممکن نشد. در صفحه پیش‌نمایش دوباره تلاش کنید.',
            error: true,
          );
        }
      }
      if (!mounted) return;
      Navigator.of(context).pushReplacement(
        MaterialPageRoute<void>(
          builder: (_) => InvoicePreviewScreen(
            invoice: finalInvoice,
            localPdfPath: localPdf?.path,
          ),
        ),
      );
    } on InvoiceQueuedOffline catch (queued) {
      // Saved on the device; it will be sent automatically on reconnect.
      if (!mounted) return;
      await _recordUserEdit(draft);
      if (!mounted) return;
      setState(() {
        _savingDraft = false;
        _issuing = false;
      });
      showAppSnack(context, queued.message, success: true);
    } on ApiException catch (error) {
      if (!mounted) return;
      setState(() {
        _savingDraft = false;
        _issuing = false;
      });
      showAppSnack(context, error.message, error: true);
    } catch (_) {
      if (!mounted) return;
      setState(() {
        _savingDraft = false;
        _issuing = false;
      });
      showAppSnack(
        context,
        'ذخیره پیش‌فاکتور ممکن نشد؛ اتصال اینترنت را بررسی و دوباره تلاش کنید.',
        error: true,
      );
    }
  }

  Future<void> _addFromCatalog() async {
    final brandId = _draft.brandId.isNotEmpty
        ? _draft.brandId
        : ref.read(appControllerProvider).selectedBrand;
    final item = await showCatalogPicker(
      context,
      ref,
      preferredBrandId: brandId,
    );
    if (item == null || !mounted) return;
    setState(() {
      _draft.items = [..._draft.items, item];
      _validationMessage = null;
    });
  }

  Future<void> _editItem({InvoiceItem? existing, int? index}) async {
    final result = await showAppSheet<InvoiceItem>(
      context,
      _ItemEditorSheet(initial: existing),
    );
    if (result == null || !mounted) return;
    setState(() {
      final items = List<InvoiceItem>.from(_draft.items);
      if (index != null && index >= 0 && index < items.length) {
        items[index] = result;
      } else {
        items.add(result);
      }
      _draft.items = items;
      _validationMessage = null;
    });
  }

  void _changeQty(int index, int delta) {
    final items = List<InvoiceItem>.from(_draft.items);
    final current = items[index];
    final nextQty = (current.quantity + delta).clamp(1, 100000);
    items[index] = current.copyWith(quantity: nextQty);
    setState(() => _draft.items = items);
  }

  void _removeItem(int index) {
    final items = List<InvoiceItem>.from(_draft.items)..removeAt(index);
    setState(() => _draft.items = items);
  }

  Future<void> _pickValidity() async {
    final now = DateTime.now();
    final today = DateTime(now.year, now.month, now.day);
    final lastDate = today.add(const Duration(days: 365));
    // A draft saved earlier can carry a validity date that is already in the
    // past (or unusually far in the future). showDatePicker asserts that
    // initialDate is inside [firstDate, lastDate]; clamp it instead of crashing
    // when the user opens the calendar on an expired draft.
    var initialDate = _validUntil == null
        ? today.add(const Duration(days: 15))
        : DateTime(_validUntil!.year, _validUntil!.month, _validUntil!.day);
    if (initialDate.isBefore(today)) initialDate = today;
    if (initialDate.isAfter(lastDate)) initialDate = lastDate;
    final picked = await showDatePicker(
      context: context,
      initialDate: initialDate,
      firstDate: today,
      lastDate: lastDate,
      locale: const Locale('fa', 'IR'),
    );
    if (picked != null && mounted) {
      setState(
        () => _validUntil = DateTime(picked.year, picked.month, picked.day),
      );
    }
  }

  void _setValidityDays(int? days) {
    setState(() {
      if (days == null) {
        _validUntil = null;
      } else {
        final now = DateTime.now();
        _validUntil = DateTime(
          now.year,
          now.month,
          now.day,
        ).add(Duration(days: days));
      }
    });
  }

  @override
  Widget build(BuildContext context) {
    final state = ref.watch(appControllerProvider);
    final brands = state.brands;
    final currentBrand = brands
        .where((b) => b.slug == _draft.brandId)
        .firstOrNull;
    final catalog = state.catalogs[_draft.brandId];
    final totals = _totals();
    final existing = _draft.id != null && _draft.id! > 0;
    final today = DateTime.now();
    final todayDate = DateTime(today.year, today.month, today.day);
    bool isDays(int days) =>
        _validUntil != null &&
        _validUntil!.difference(todayDate).inDays == days;
    final extraction = widget.extraction;

    String? brandValue = brands.any((b) => b.slug == _draft.brandId)
        ? _draft.brandId
        : null;
    if (brandValue == null && brands.isNotEmpty) {
      brandValue = brands.first.slug;
    }

    return Scaffold(
      backgroundColor: AppColors.navy900,
      appBar: AppBar(
        backgroundColor: AppColors.navy900,
        elevation: 0,
        scrolledUnderElevation: 0,
        leading: IconButton(
          tooltip: 'بازگشت',
          onPressed: _busy ? null : () => Navigator.of(context).maybePop(),
          icon: const Icon(
            Icons.arrow_forward_rounded,
            color: AppColors.silverBright,
          ),
        ),
        title: Text(
          existing ? 'ویرایش پیش‌فاکتور' : 'پیش‌فاکتور جدید',
          style: const TextStyle(
            fontFamily: 'Vazirmatn',
            fontSize: 16,
            fontWeight: FontWeight.w700,
          ),
        ),
        actions: [
          const ReportIssueAction(page: '/invoice-editor'),
          Padding(
            padding: const EdgeInsets.only(left: 12, right: 2),
            child: Center(
              child: StatusBadge(
                label: _draft.status == 'draft' ? 'پیش‌نویس' : 'صادرشده',
                tone: _draft.status == 'draft'
                    ? BadgeTone.warning
                    : BadgeTone.success,
              ),
            ),
          ),
        ],
      ),
      body: AppBackground(
        child: Form(
          key: _formKey,
          child: ListView(
            padding: const EdgeInsets.fromLTRB(16, 6, 16, 24),
            children: [
              if (extraction != null) ...[
                _ExtractionBanner(
                  extraction: extraction,
                  rawText: extraction.rawText,
                ),
                const SizedBox(height: 12),
              ],
              if (_validationMessage != null) ...[
                InlineError(message: _validationMessage!),
                const SizedBox(height: 12),
              ],
              _sectionCard(
                context,
                title: 'اطلاعات سند',
                icon: Icons.description_outlined,
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    TextFormField(
                      key: const Key('editor-number'),
                      controller: _numberCtrl,
                      textDirection: TextDirection.ltr,
                      textAlign: TextAlign.right,
                      decoration: const InputDecoration(
                        labelText: 'شماره پیش‌فاکتور (اختیاری)',
                        hintText: 'خالی بگذارید تا سرور شماره خودکار بسازد',
                        prefixIcon: Icon(
                          Icons.tag_rounded,
                          color: AppColors.textMid,
                        ),
                      ),
                    ),
                    const SizedBox(height: 10),
                    Row(
                      children: [
                        Expanded(
                          child: DropdownButtonFormField<String>(
                            key: const Key('editor-brand'),
                            value: brandValue,
                            isExpanded: true,
                            dropdownColor: AppColors.surfaceHigher,
                            icon: const Icon(Icons.expand_more_rounded),
                            decoration: const InputDecoration(
                              labelText: 'برند کالا / مبنای قیمت',
                              prefixIcon: Icon(
                                Icons.sell_outlined,
                                color: AppColors.textMid,
                              ),
                            ),
                            items: brands
                                .map(
                                  (brand) => DropdownMenuItem<String>(
                                    value: brand.slug,
                                    child: Text(
                                      brand.name,
                                      overflow: TextOverflow.ellipsis,
                                      style: const TextStyle(
                                        fontFamily: 'Vazirmatn',
                                        fontSize: 12.4,
                                      ),
                                    ),
                                  ),
                                )
                                .toList(growable: false),
                            onChanged: _busy
                                ? null
                                : (value) {
                                    if (value == null) return;
                                    final selected = brands
                                        .where((b) => b.slug == value)
                                        .firstOrNull;
                                    final list = state.catalogs[value];
                                    setState(() {
                                      _draft = _draft.copyWith(
                                        brandId: value,
                                        brandName: selected?.name ?? '',
                                        priceListVersion: list?.version ?? '',
                                      );
                                    });
                                    if (list == null) {
                                      ref
                                          .read(appControllerProvider.notifier)
                                          .ensureCatalog(value);
                                    }
                                  },
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 9),
                    Row(
                      children: [
                        Expanded(
                          child: Text(
                            catalog == null || catalog.isEmpty
                                ? (currentBrand != null &&
                                          !currentBrand.hasPriceList
                                      ? 'برای این برند لیست قیمت رسمی ثبت نشده است؛ اقلام دستی قابل ثبت است.'
                                      : 'دریافت لیست قیمت این برند در حال انجام است…')
                                : 'مبنا: لیست ${catalog.listNo} • ${faDigits(catalog.sourceDate)} • نسخه ${faDigits(catalog.version)}',
                            style: Theme.of(context).textTheme.labelSmall
                                ?.copyWith(
                                  color: AppColors.textLow,
                                  fontSize: 9.8,
                                  height: 1.6,
                                ),
                          ),
                        ),
                        if (catalog != null && !catalog.isEmpty)
                          StatusBadge(
                            label: '${faDigits(catalog.variantCount)} قلم',
                            tone: BadgeTone.info,
                          ),
                      ],
                    ),
                  ],
                ),
              ),
              const SizedBox(height: 12),
              _sectionCard(
                context,
                title: 'مشخصات خریدار',
                icon: Icons.person_outline_rounded,
                child: Column(
                  children: [
                    TextFormField(
                      key: const Key('editor-customer-name'),
                      controller: _nameCtrl,
                      textInputAction: TextInputAction.next,
                      decoration: const InputDecoration(
                        labelText: 'نام خریدار / شرکت',
                        hintText: 'مثلاً شرکت تأسیسات مکانیکی پارس',
                        prefixIcon: Icon(
                          Icons.business_outlined,
                          color: AppColors.textMid,
                        ),
                      ),
                      onChanged: (_) =>
                          setState(() => _validationMessage = null),
                    ),
                    const SizedBox(height: 10),
                    TextFormField(
                      key: const Key('editor-customer-phone'),
                      controller: _phoneCtrl,
                      keyboardType: TextInputType.phone,
                      textDirection: TextDirection.ltr,
                      textAlign: TextAlign.right,
                      inputFormatters: [
                        FilteringTextInputFormatter.allow(
                          RegExp(r'[0-9۰-۹٠-٩+\-\s]'),
                        ),
                      ],
                      decoration: const InputDecoration(
                        labelText: 'شماره تماس خریدار',
                        hintText: '۰۹۱۲۱۲۳۴۵۶۷ یا ۰۲۱۸۸۷۷۶۶۵۵',
                        prefixIcon: Icon(
                          Icons.phone_outlined,
                          color: AppColors.textMid,
                        ),
                      ),
                      onChanged: (_) =>
                          setState(() => _validationMessage = null),
                    ),
                    const SizedBox(height: 10),
                    TextFormField(
                      key: const Key('editor-customer-address'),
                      controller: _addressCtrl,
                      maxLines: 2,
                      textInputAction: TextInputAction.newline,
                      decoration: const InputDecoration(
                        labelText: 'نشانی خریدار (اختیاری)',
                        hintText: 'استان، شهر، خیابان، پلاک…',
                        prefixIcon: Padding(
                          padding: EdgeInsets.only(bottom: 22),
                          child: Icon(
                            Icons.location_on_outlined,
                            color: AppColors.textMid,
                          ),
                        ),
                      ),
                    ),
                  ],
                ),
              ),
              const SizedBox(height: 12),
              _sectionCard(
                context,
                title: 'اقلام پیش‌فاکتور',
                icon: Icons.inventory_2_outlined,
                trailing: StatusBadge(
                  label: '${faDigits(_draft.items.length)} قلم',
                  tone: _draft.items.isEmpty
                      ? BadgeTone.neutral
                      : BadgeTone.info,
                ),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    InfoBanner(
                      message: 'قیمت‌های ثبت‌شده در زمان صدور قفل می‌شوند (Snapshot)؛ تغییرات بعدی لیست قیمت روی این پیش‌فاکتور اثر ندارد.',
                      icon: Icons.lock_outline_rounded,
                      color: AppColors.info,
                    ),
                    const SizedBox(height: 10),
                    if (_draft.items.isEmpty)
                      Padding(
                        padding: const EdgeInsets.symmetric(vertical: 18),
                        child: Column(
                          children: [
                            const Icon(
                              Icons.playlist_add_rounded,
                              size: 42,
                              color: AppColors.textLow,
                            ),
                            const SizedBox(height: 8),
                            Text(
                              'هنوز قلمی اضافه نشده است',
                              style: Theme.of(context).textTheme.titleSmall
                                  ?.copyWith(fontSize: 13),
                            ),
                            const SizedBox(height: 4),
                            Text(
                              'از قیمت‌نامه کالا انتخاب کنید یا کالای دستی با قیمت خودتان اضافه کنید.',
                              textAlign: TextAlign.center,
                              style: Theme.of(context).textTheme.bodySmall
                                  ?.copyWith(fontSize: 10.6, height: 1.7),
                            ),
                          ],
                        ),
                      )
                    else
                      ...List.generate(_draft.items.length, (index) {
                        final item = _draft.items[index];
                        return Padding(
                          padding: const EdgeInsets.only(bottom: 8),
                          child: _ItemCard(
                            index: index,
                            item: item,
                            onEdit: () =>
                                _editItem(existing: item, index: index),
                            onDelete: () => _removeItem(index),
                            onIncrease: () => _changeQty(index, 1),
                            onDecrease: item.quantity > 1
                                ? () => _changeQty(index, -1)
                                : null,
                          ),
                        );
                      }),
                    const SizedBox(height: 4),
                    Row(
                      children: [
                        Expanded(
                          child: GradientButton(
                            key: const Key('editor-add-from-catalog'),
                            label: 'افزودن از قیمت‌نامه',
                            icon: Icons.menu_book_rounded,
                            height: 46,
                            radius: 13,
                            onPressed: _busy ? null : _addFromCatalog,
                          ),
                        ),
                        const SizedBox(width: 8),
                        Expanded(
                          child: SoftButton(
                            key: const Key('editor-add-manual'),
                            label: 'کالای دستی',
                            icon: Icons.add_rounded,
                            height: 46,
                            onPressed: _busy ? null : () => _editItem(),
                          ),
                        ),
                      ],
                    ),
                  ],
                ),
              ),
              const SizedBox(height: 12),
              _sectionCard(
                context,
                title: 'تخفیف، حمل و مالیات',
                icon: Icons.percent_rounded,
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    Row(
                      children: [
                        Expanded(
                          child: Text(
                            'تخفیف',
                            style: Theme.of(context).textTheme.titleSmall
                                ?.copyWith(fontSize: 12),
                          ),
                        ),
                        AppChip(
                          label: 'مبلغ ثابت (تومان)',
                          dense: true,
                          selected: _discountType == 'amount',
                          onTap: () => setState(() => _discountType = 'amount'),
                        ),
                        const SizedBox(width: 6),
                        AppChip(
                          label: 'درصدی',
                          dense: true,
                          selected: _discountType == 'percent',
                          onTap: () =>
                              setState(() => _discountType = 'percent'),
                        ),
                      ],
                    ),
                    const SizedBox(height: 9),
                    Row(
                      children: [
                        Expanded(
                          child: TextField(
                            key: const Key('editor-discount'),
                            controller: _discountCtrl,
                            keyboardType: TextInputType.number,
                            textDirection: TextDirection.ltr,
                            textAlign: TextAlign.right,
                            inputFormatters: [
                              FilteringTextInputFormatter.allow(
                                RegExp(r'[0-9۰-۹٠-٩]'),
                              ),
                            ],
                            decoration: InputDecoration(
                              labelText: 'مقدار تخفیف',
                              hintText: _discountType == 'percent'
                                  ? 'مثلاً ۵'
                                  : 'مثلاً ۵۰۰۰۰۰',
                              prefixIcon: Icon(
                                _discountType == 'percent'
                                    ? Icons.percent_rounded
                                    : Icons.payments_outlined,
                                color: AppColors.textMid,
                              ),
                              suffixText: _discountType == 'percent'
                                  ? 'درصد'
                                  : 'تومان',
                            ),
                            onChanged: (_) => setState(() {}),
                          ),
                        ),
                        const SizedBox(width: 9),
                        Expanded(
                          child: TextField(
                            key: const Key('editor-shipping'),
                            controller: _shippingCtrl,
                            keyboardType: TextInputType.number,
                            textDirection: TextDirection.ltr,
                            textAlign: TextAlign.right,
                            inputFormatters: [
                              FilteringTextInputFormatter.allow(
                                RegExp(r'[0-9۰-۹٠-٩]'),
                              ),
                            ],
                            decoration: const InputDecoration(
                              labelText: 'هزینه حمل (تومان)',
                              hintText: '۰',
                              prefixIcon: Icon(
                                Icons.local_shipping_outlined,
                                color: AppColors.textMid,
                              ),
                            ),
                            onChanged: (_) => setState(() {}),
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 9),
                    TextField(
                      key: const Key('editor-tax'),
                      controller: _taxCtrl,
                      keyboardType: const TextInputType.numberWithOptions(
                        decimal: true,
                      ),
                      textDirection: TextDirection.ltr,
                      textAlign: TextAlign.right,
                      inputFormatters: [
                        FilteringTextInputFormatter.allow(
                          RegExp(r'[0-9۰-۹٠-٩.,٫]'),
                        ),
                      ],
                      decoration: const InputDecoration(
                        labelText: 'مالیات بر ارزش افزوده (درصد)',
                        hintText: 'مثلاً ۱۰؛ در صورت معافیت خالی بگذارید',
                        prefixIcon: Icon(
                          Icons.account_balance_outlined,
                          color: AppColors.textMid,
                        ),
                        suffixText: 'درصد',
                      ),
                      onChanged: (_) => setState(() {}),
                    ),
                    const SizedBox(height: 15),
                    _TotalsSummary(
                      totals: totals,
                      itemCount: _draft.items.length,
                    ),
                  ],
                ),
              ),
              const SizedBox(height: 12),
              _sectionCard(
                context,
                title: 'اعتبار و توضیحات',
                icon: Icons.event_available_outlined,
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    Row(
                      children: [
                        Expanded(
                          child: Text(
                            'اعتبار پیش‌فاکتور',
                            style: Theme.of(context).textTheme.labelMedium
                                ?.copyWith(fontSize: 11.8),
                          ),
                        ),
                        IconButton(
                          tooltip: 'انتخاب تاریخ',
                          onPressed: _busy ? null : _pickValidity,
                          icon: const Icon(
                            Icons.calendar_month_outlined,
                            size: 20,
                            color: AppColors.blue300,
                          ),
                        ),
                      ],
                    ),
                    Wrap(
                      spacing: 7,
                      runSpacing: 6,
                      children: [
                        AppChip(
                          label: '۷ روز',
                          dense: true,
                          selected: isDays(7),
                          onTap: () => _setValidityDays(7),
                        ),
                        AppChip(
                          label: '۱۵ روز',
                          dense: true,
                          selected: isDays(15),
                          onTap: () => _setValidityDays(15),
                        ),
                        AppChip(
                          label: '۳۰ روز',
                          dense: true,
                          selected: isDays(30),
                          onTap: () => _setValidityDays(30),
                        ),
                        AppChip(
                          label: 'بدون تاریخ',
                          dense: true,
                          selected: _validUntil == null,
                          onTap: () => _setValidityDays(null),
                        ),
                      ],
                    ),
                    const SizedBox(height: 7),
                    Text(
                      _validUntil == null
                          ? 'اعتبار: بدون تاریخ انقضا'
                          : 'اعتبار تا: ${formatJalali(_validUntil)} (${faDigits(_validUntil!.difference(todayDate).inDays)} روز از امروز)',
                      style: Theme.of(context).textTheme.labelSmall
                          ?.copyWith(color: AppColors.goldText, fontSize: 10.4),
                    ),
                    const SizedBox(height: 10),
                    TextField(
                      key: const Key('editor-notes'),
                      controller: _notesCtrl,
                      maxLines: 3,
                      decoration: const InputDecoration(
                        labelText: 'توضیحات (اختیاری)',
                        hintText: 'شرایط پرداخت، زمان تحویل، توضیحات سفارش…',
                        alignLabelWithHint: true,
                      ),
                    ),
                  ],
                ),
              ),
              const SizedBox(height: 12),
              Text(
                'این سند یک پیش‌فاکتور است و سند مالیاتی محسوب نمی‌شود. با صدور، اطلاعات به‌عنوان Snapshot در سرور ذخیره می‌شود.',
                style: Theme.of(context).textTheme.labelSmall?.copyWith(
                  color: AppColors.textLow,
                  fontSize: 9.8,
                  height: 1.7,
                ),
              ),
            ],
          ),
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
          child: Row(
            children: [
              Expanded(
                child: SoftButton(
                  key: const Key('editor-save-draft'),
                  label: 'ذخیره پیش‌نویس',
                  icon: Icons.save_outlined,
                  height: 48,
                  onPressed: _busy ? null : () => _save(issue: false),
                ),
              ),
              const SizedBox(width: 9),
              Expanded(
                flex: 2,
                child: GradientButton(
                  key: const Key('editor-issue-pdf'),
                  label: existing ? 'ذخیره و دریافت PDF' : 'صدور و دریافت PDF',
                  icon: Icons.picture_as_pdf_outlined,
                  height: 48,
                  radius: 15,
                  loading: _issuing || _savingDraft,
                  onPressed: _busy ? null : () => _save(issue: true),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _sectionCard(
    BuildContext context, {
    required String title,
    required IconData icon,
    required Widget child,
    Widget? trailing,
  }) {
    return GlassCard(
      padding: const EdgeInsets.fromLTRB(14, 12, 14, 14),
      radius: 22,
      color: AppColors.surface.withValues(alpha: 0.86),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              Icon(icon, size: 18, color: AppColors.blue300),
              const SizedBox(width: 7),
              Expanded(
                child: Text(
                  title,
                  style: Theme.of(context).textTheme.titleSmall
                      ?.copyWith(fontSize: 13.2, fontWeight: FontWeight.w700),
                ),
              ),
              if (trailing != null) trailing,
            ],
          ),
          const SizedBox(height: 11),
          child,
        ],
      ),
    );
  }
}

class _ItemCard extends StatelessWidget {
  const _ItemCard({
    required this.index,
    required this.item,
    required this.onEdit,
    required this.onDelete,
    required this.onIncrease,
    required this.onDecrease,
  });
  final int index;
  final InvoiceItem item;
  final VoidCallback onEdit;
  final VoidCallback onDelete;
  final VoidCallback onIncrease;
  final VoidCallback? onDecrease;

  @override
  Widget build(BuildContext context) {
    final detail = <String>[
      if (item.productCode.trim().isNotEmpty) 'کد ${item.productCode.trim()}',
      if (item.size.trim().isNotEmpty) 'سایز ${item.size.trim()}',
      if (item.spec.trim().isNotEmpty) item.spec.trim(),
    ].join(' • ');
    return Container(
      padding: const EdgeInsets.fromLTRB(10, 9, 10, 9),
      decoration: BoxDecoration(
        color: AppColors.navy900.withValues(alpha: 0.55),
        borderRadius: BorderRadius.circular(15),
        border: Border.all(
          color: item.needsReview
              ? AppColors.warning.withValues(alpha: 0.42)
              : AppColors.border,
          width: 0.8,
        ),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Container(
                width: 25,
                height: 25,
                alignment: Alignment.center,
                decoration: BoxDecoration(
                  color: AppColors.blue500.withValues(alpha: 0.12),
                  borderRadius: BorderRadius.circular(8),
                ),
                child: Text(
                  faDigits(index + 1),
                  style: const TextStyle(
                    fontFamily: 'Vazirmatn',
                    fontSize: 11,
                    fontWeight: FontWeight.w800,
                    color: AppColors.blue200,
                  ),
                ),
              ),
              const SizedBox(width: 8),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      children: [
                        Expanded(
                          child: Text(
                            item.description.trim().isEmpty
                                ? 'کالای بدون شرح'
                                : item.description.trim(),
                            style: Theme.of(context).textTheme.titleSmall
                                ?.copyWith(fontSize: 12.4, height: 1.5),
                          ),
                        ),
                        if (item.needsReview)
                          const Padding(
                            padding: EdgeInsets.only(right: 5),
                            child: Icon(
                              Icons.warning_amber_rounded,
                              size: 16,
                              color: AppColors.warning,
                            ),
                          ),
                      ],
                    ),
                    if (detail.isNotEmpty)
                      Padding(
                        padding: const EdgeInsets.only(top: 3),
                        child: Text(
                          detail,
                          style: Theme.of(context).textTheme.labelSmall
                              ?.copyWith(
                                color: AppColors.textMid,
                                fontSize: 9.9,
                                height: 1.55,
                              ),
                        ),
                      ),
                    if (item.note.trim().isNotEmpty)
                      Padding(
                        padding: const EdgeInsets.only(top: 2),
                        child: Text(
                          item.note.trim(),
                          maxLines: 2,
                          overflow: TextOverflow.ellipsis,
                          style: Theme.of(context).textTheme.labelSmall
                              ?.copyWith(
                                color: AppColors.textLow,
                                fontSize: 9.2,
                                height: 1.5,
                              ),
                        ),
                      ),
                    if (item.needsReview)
                      Padding(
                        padding: const EdgeInsets.only(top: 4),
                        child: Text(
                          'قیمت/مشخصات این قلم نیازمند بازبینی دستی است؛ پیش از صدور نهایی بررسی کنید.',
                          style: Theme.of(context).textTheme.labelSmall
                              ?.copyWith(
                                color: AppColors.warning,
                                fontSize: 9.1,
                                height: 1.5,
                              ),
                        ),
                      ),
                  ],
                ),
              ),
              PopupMenuButton<String>(
                tooltip: 'اقدامات قلم',
                padding: EdgeInsets.zero,
                icon: const Icon(
                  Icons.more_vert_rounded,
                  size: 19,
                  color: AppColors.textMid,
                ),
                color: AppColors.surfaceHigher,
                shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(14),
                ),
                onSelected: (value) {
                  if (value == 'edit') {
                    onEdit();
                  } else if (value == 'delete') {
                    onDelete();
                  }
                },
                itemBuilder: (context) => const [
                  PopupMenuItem(
                    value: 'edit',
                    child: Row(
                      children: [
                        Icon(Icons.edit_outlined, size: 18),
                        SizedBox(width: 7),
                        Text('ویرایش قلم'),
                      ],
                    ),
                  ),
                  PopupMenuItem(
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
                          'حذف قلم',
                          style: TextStyle(color: AppColors.danger),
                        ),
                      ],
                    ),
                  ),
                ],
              ),
            ],
          ),
          const SizedBox(height: 7),
          Row(
            children: [
              _QtyButton(
                icon: Icons.remove_rounded,
                onTap: onDecrease,
                tooltip: 'کاهش تعداد',
              ),
              Container(
                width: 34,
                alignment: Alignment.center,
                child: Text(
                  faDigits(item.quantity),
                  style: Theme.of(context).textTheme.titleSmall
                      ?.copyWith(fontSize: 13, fontWeight: FontWeight.w800),
                ),
              ),
              _QtyButton(
                icon: Icons.add_rounded,
                onTap: onIncrease,
                tooltip: 'افزایش تعداد',
              ),
              const SizedBox(width: 7),
              Text(
                item.unit.isEmpty ? 'عدد' : item.unit,
                style: Theme.of(context).textTheme.labelSmall
                    ?.copyWith(color: AppColors.textLow, fontSize: 9.4),
              ),
              const Spacer(),
              Column(
                crossAxisAlignment: CrossAxisAlignment.end,
                children: [
                  Text(
                    '${formatNumber(item.unitPrice)} × ${faDigits(item.quantity)}',
                    style: Theme.of(context).textTheme.labelSmall
                        ?.copyWith(color: AppColors.textMid, fontSize: 9.2),
                  ),
                  const SizedBox(height: 1),
                  Text(
                    '${formatNumber(item.total)} تومان',
                    style: Theme.of(context).textTheme.titleSmall?.copyWith(
                      color: AppColors.goldText,
                      fontSize: 12.2,
                      fontWeight: FontWeight.w800,
                    ),
                  ),
                ],
              ),
            ],
          ),
        ],
      ),
    );
  }
}

class _QtyButton extends StatelessWidget {
  const _QtyButton({
    required this.icon,
    required this.onTap,
    required this.tooltip,
  });
  final IconData icon;
  final VoidCallback? onTap;
  final String tooltip;

  @override
  Widget build(BuildContext context) {
    return Tooltip(
      message: tooltip,
      child: Material(
        color: AppColors.navy800,
        borderRadius: BorderRadius.circular(9),
        child: InkWell(
          onTap: onTap,
          borderRadius: BorderRadius.circular(9),
          child: Container(
            width: 32,
            height: 32,
            alignment: Alignment.center,
            decoration: BoxDecoration(
              borderRadius: BorderRadius.circular(9),
              border: Border.all(color: AppColors.border),
            ),
            child: Icon(
              icon,
              size: 17,
              color: onTap == null ? AppColors.textLow : AppColors.silverBright,
            ),
          ),
        ),
      ),
    );
  }
}

class _TotalsSummary extends StatelessWidget {
  const _TotalsSummary({required this.totals, required this.itemCount});
  final InvoiceTotals totals;
  final int itemCount;

  @override
  Widget build(BuildContext context) {
    Widget row(String label, String value, {bool total = false}) => Padding(
      padding: EdgeInsets.symmetric(vertical: total ? 7 : 3.5),
      child: Row(
        children: [
          Expanded(
            child: Text(
              label,
              style: Theme.of(context).textTheme.bodySmall?.copyWith(
                color: total ? AppColors.white : AppColors.textMid,
                fontSize: total ? 12.4 : 11.2,
                fontWeight: total ? FontWeight.w700 : FontWeight.w500,
              ),
            ),
          ),
          Text(
            value,
            style: Theme.of(context).textTheme.titleSmall?.copyWith(
              color: total ? AppColors.goldText : AppColors.silverBright,
              fontSize: total ? 15 : 11.6,
              fontWeight: total ? FontWeight.w800 : FontWeight.w600,
            ),
          ),
        ],
      ),
    );

    return Container(
      padding: const EdgeInsets.fromLTRB(12, 9, 12, 9),
      decoration: BoxDecoration(
        color: AppColors.navy900.withValues(alpha: 0.62),
        borderRadius: BorderRadius.circular(15),
        border: Border.all(color: AppColors.border),
      ),
      child: Column(
        children: [
          row(
            'جمع اقلام (${faDigits(itemCount)} قلم)',
            '${formatNumber(totals.subtotal)} تومان',
          ),
          if (totals.discountAmount > 0)
            row('تخفیف', '− ${formatNumber(totals.discountAmount)} تومان'),
          if (totals.shipping > 0)
            row('هزینه حمل', '${formatNumber(totals.shipping)} تومان'),
          if (totals.taxAmount > 0)
            row(
              'مالیات بر ارزش افزوده',
              '${formatNumber(totals.taxAmount)} تومان',
            ),
          Divider(height: 14, color: Colors.white.withValues(alpha: 0.08)),
          row(
            'مبلغ قابل پرداخت',
            '${formatNumber(totals.total)} تومان',
            total: true,
          ),
        ],
      ),
    );
  }
}

class _ItemEditorSheet extends StatefulWidget {
  const _ItemEditorSheet({this.initial});
  final InvoiceItem? initial;

  @override
  State<_ItemEditorSheet> createState() => _ItemEditorSheetState();
}

class _ItemEditorSheetState extends State<_ItemEditorSheet> {
  late final TextEditingController _descCtrl;
  late final TextEditingController _codeCtrl;
  late final TextEditingController _sizeCtrl;
  late final TextEditingController _specCtrl;
  late final TextEditingController _qtyCtrl;
  late final TextEditingController _unitCtrl;
  late final TextEditingController _priceCtrl;
  late final TextEditingController _noteCtrl;
  String? _error;
  String _initialDescTrimmed = '';

  @override
  void initState() {
    super.initState();
    final item = widget.initial;
    _descCtrl = TextEditingController(text: item?.description ?? '');
    _initialDescTrimmed = (item?.description ?? '').trim();
    _codeCtrl = TextEditingController(text: item?.productCode ?? '');
    _sizeCtrl = TextEditingController(text: item?.size ?? '');
    _specCtrl = TextEditingController(text: item?.spec ?? '');
    _qtyCtrl = TextEditingController(
      text: faDigits((item?.quantity ?? 1).toString()),
    );
    _unitCtrl = TextEditingController(text: item?.unit ?? 'عدد');
    _priceCtrl = TextEditingController(
      text: (item?.unitPrice ?? 0) == 0
          ? ''
          : faDigits((item?.unitPrice ?? 0).toString()),
    );
    _noteCtrl = TextEditingController(text: item?.note ?? '');
  }

  @override
  void dispose() {
    _descCtrl.dispose();
    _codeCtrl.dispose();
    _sizeCtrl.dispose();
    _specCtrl.dispose();
    _qtyCtrl.dispose();
    _unitCtrl.dispose();
    _priceCtrl.dispose();
    _noteCtrl.dispose();
    super.dispose();
  }

  int _parseInt(String raw) =>
      int.tryParse(normalizeDigits(raw).replaceAll(RegExp(r'[^0-9]'), '')) ?? 0;

  void _submit() {
    final description = _descCtrl.text.trim();
    final qty = _parseInt(_qtyCtrl.text);
    final price = _parseInt(_priceCtrl.text);
    if (description.isEmpty) {
      setState(() => _error = 'شرح کالا را وارد کنید.');
      return;
    }
    if (qty < 1) {
      setState(() => _error = 'تعداد باید حداقل ۱ باشد.');
      return;
    }
    if (price < 0) {
      setState(() => _error = 'قیمت واحد نمی‌تواند منفی باشد.');
      return;
    }
    final initial = widget.initial;
    // Preserve every existing field of the item (rawName, confidence, page,
    // row, bbox, row-level discount/tax, catalog/brand identity, …) through
    // copyWith. Manually constructing an InvoiceItem here used to silently
    // drop fields that the editor did not know about.
    final base =
        initial ??
        const InvoiceItem(description: '', unitPrice: 0, unit: 'عدد');
    // The review flag is cleared only by an explicit correction of the
    // description or unit price (the fields the warning is about). Editing
    // size/spec/note/code/unit alone keeps the original flag; an unpriced row
    // always stays flagged for review.
    final correctedDescription =
        initial != null && description != _initialDescTrimmed;
    final correctedPrice = initial != null && price != initial.unitPrice;
    final review =
        price <= 0 ||
        ((initial?.needsReview ?? false) &&
            !correctedDescription &&
            !correctedPrice);
    Navigator.of(context).pop(
      base.copyWith(
        description: description,
        productCode: _codeCtrl.text.trim(),
        size: _sizeCtrl.text.trim(),
        spec: _specCtrl.text.trim(),
        quantity: qty,
        unit: _unitCtrl.text.trim().isEmpty ? 'عدد' : _unitCtrl.text.trim(),
        unitPrice: price,
        note: _noteCtrl.text.trim(),
        needsReview: review,
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    return SafeArea(
      top: false,
      child: SingleChildScrollView(
        padding: const EdgeInsets.fromLTRB(18, 4, 18, 18),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Row(
              children: [
                IconBadge(
                  icon: widget.initial == null
                      ? Icons.add_box_outlined
                      : Icons.edit_outlined,
                  color: AppColors.blue300,
                  size: 40,
                ),
                const SizedBox(width: 10),
                Expanded(
                  child: Text(
                    widget.initial == null ? 'افزودن کالای دستی' : 'ویرایش قلم',
                    style: Theme.of(context).textTheme.titleMedium
                        ?.copyWith(fontSize: 15),
                  ),
                ),
                IconButton(
                  tooltip: 'بستن',
                  onPressed: () => Navigator.pop(context),
                  icon: const Icon(Icons.close_rounded),
                ),
              ],
            ),
            const SizedBox(height: 11),
            if (widget.initial?.catalogId.isNotEmpty == true)
              Padding(
                padding: const EdgeInsets.only(bottom: 10),
                child: InfoBanner(
                  message: 'این قلم از کاتالوگ انتخاب شده است؛ با تغییر دستی قیمت، مقدار جدید به‌صورت Snapshot ثبت می‌شود و علامت بازبینی مطابق تغییر شما تنظیم می‌گردد.',
                  icon: Icons.info_outline_rounded,
                  color: AppColors.info,
                ),
              ),
            if ((widget.initial?.rawName ?? '').trim().isNotEmpty)
              Padding(
                padding: const EdgeInsets.only(bottom: 10),
                child: InfoBanner(
                  key: const Key('item-raw-name'),
                  message:
                      'متن خام مدل: ${widget.initial!.rawName.trim()} — برای مقایسه نمایش داده می‌شود؛ با ذخیره، شرح انتخابی شما ثبت می‌شود.',
                  icon: Icons.text_snippet_outlined,
                  color: AppColors.info,
                ),
              ),
            TextField(
              key: const Key('item-description'),
              controller: _descCtrl,
              decoration: const InputDecoration(
                labelText: 'شرح کالا *',
                hintText: 'مثلاً زانویی ۹۰ درجه',
              ),
              onChanged: (_) => setState(() => _error = null),
            ),
            const SizedBox(height: 9),
            TextField(
              key: const Key('item-code'),
              controller: _codeCtrl,
              textDirection: TextDirection.ltr,
              textAlign: TextAlign.right,
              decoration: const InputDecoration(
                labelText: 'کد کالا',
                hintText: 'NZ-EL-906',
                prefixIcon: Icon(
                  Icons.qr_code_2_rounded,
                  color: AppColors.textMid,
                ),
              ),
            ),
            const SizedBox(height: 9),
            Row(
              children: [
                Expanded(
                  child: TextField(
                    key: const Key('item-size'),
                    controller: _sizeCtrl,
                    decoration: const InputDecoration(
                      labelText: 'سایز',
                      hintText: 'مثلاً ۶ اینچ',
                    ),
                  ),
                ),
                const SizedBox(width: 9),
                Expanded(
                  child: TextField(
                    controller: _specCtrl,
                    decoration: const InputDecoration(
                      labelText: 'نوع / مشخصات',
                      hintText: 'درزدار سنگین…',
                    ),
                  ),
                ),
              ],
            ),
            const SizedBox(height: 9),
            Row(
              children: [
                Expanded(
                  child: TextField(
                    key: const Key('item-qty'),
                    controller: _qtyCtrl,
                    keyboardType: TextInputType.number,
                    textDirection: TextDirection.ltr,
                    textAlign: TextAlign.right,
                    inputFormatters: [
                      FilteringTextInputFormatter.allow(RegExp(r'[0-9۰-۹٠-٩]')),
                    ],
                    decoration: const InputDecoration(labelText: 'تعداد *'),
                  ),
                ),
                const SizedBox(width: 9),
                Expanded(
                  child: TextField(
                    controller: _unitCtrl,
                    decoration: const InputDecoration(
                      labelText: 'واحد',
                      hintText: 'عدد',
                    ),
                  ),
                ),
              ],
            ),
            const SizedBox(height: 9),
            TextField(
              key: const Key('item-price'),
              controller: _priceCtrl,
              keyboardType: TextInputType.number,
              textDirection: TextDirection.ltr,
              textAlign: TextAlign.right,
              inputFormatters: [
                FilteringTextInputFormatter.allow(RegExp(r'[0-9۰-۹٠-٩]')),
              ],
              decoration: const InputDecoration(
                labelText: 'قیمت واحد (تومان) *',
                hintText: 'قیمت نهایی هر واحد',
                prefixIcon: Icon(
                  Icons.payments_outlined,
                  color: AppColors.textMid,
                ),
              ),
              onChanged: (_) => setState(() => _error = null),
            ),
            const SizedBox(height: 9),
            TextField(
              controller: _noteCtrl,
              maxLines: 2,
              decoration: const InputDecoration(
                labelText: 'یادداشت قلم (اختیاری)',
                hintText: 'توضیح فنی، شرایط یا نکته سفارش…',
              ),
            ),
            if (_error != null) ...[
              const SizedBox(height: 9),
              InlineError(message: _error!),
            ],
            const SizedBox(height: 13),
            GradientButton(
              key: const Key('item-save'),
              label: widget.initial == null
                  ? 'افزودن به پیش‌فاکتور'
                  : 'ذخیره تغییرات قلم',
              icon: Icons.check_rounded,
              height: 48,
              onPressed: _submit,
            ),
            const SizedBox(height: 6),
            Text(
              'قیمت خالی یا صفر به معنی «نیازمند استعلام» است و با علامت بازبینی ثبت می‌شود؛ چنین قلمی را پیش از صدور نهایی بررسی کنید.',
              textAlign: TextAlign.center,
              style: Theme.of(context).textTheme.labelSmall?.copyWith(
                fontSize: 9.4,
                color: AppColors.textLow,
                height: 1.6,
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _ExtractionBanner extends StatelessWidget {
  const _ExtractionBanner({required this.extraction, required this.rawText});
  final ExtractionResult extraction;
  final String rawText;

  String _engineLabel(String engine) {
    if (engine == 'tesseract') return 'OCR داخلی (Tesseract)';
    if (engine == 'pdf-text') return 'متن مستقیم PDF';
    if (engine == 'pdf-ocr') return 'OCR داخلی روی PDF';
    if (engine.startsWith('remote')) return 'هوش مصنوعی آنلاین';
    if (engine.startsWith('local')) return 'مدل هوش مصنوعی محلی';
    return engine.isEmpty ? 'تحلیل خودکار' : engine;
  }

  @override
  Widget build(BuildContext context) {
    final percent = (extraction.confidence.clamp(0, 1) * 100).round();
    final review = extraction.items.where((item) => item.needsReview).length;
    final tone = extraction.needsAi || percent < 55
        ? AppColors.warning
        : percent < 75
        ? AppColors.info
        : AppColors.success;
    return GlassCard(
      padding: const EdgeInsets.all(13),
      borderColor: tone.withValues(alpha: 0.35),
      gradient: LinearGradient(
        colors: [
          tone.withValues(alpha: 0.09),
          AppColors.surface.withValues(alpha: 0.9),
        ],
        begin: Alignment.topRight,
        end: Alignment.bottomLeft,
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              IconBadge(
                icon: Icons.auto_awesome_rounded,
                color: tone,
                size: 38,
              ),
              const SizedBox(width: 9),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      'نتیجه تحلیل هوشمند سند',
                      style: Theme.of(context).textTheme.titleSmall
                          ?.copyWith(fontSize: 12.6),
                    ),
                    const SizedBox(height: 2),
                    Text(
                      'موتور: ${_engineLabel(extraction.engine)} • اطمینان: ${faDigits(percent)}٪',
                      style: Theme.of(context).textTheme.labelSmall
                          ?.copyWith(color: tone, fontSize: 9.9),
                    ),
                  ],
                ),
              ),
              TextButton(
                onPressed: () => showAppSheet(
                  context,
                  SafeArea(
                    top: false,
                    child: Padding(
                      padding: const EdgeInsets.fromLTRB(18, 2, 18, 18),
                      child: Column(
                        mainAxisSize: MainAxisSize.min,
                        crossAxisAlignment: CrossAxisAlignment.stretch,
                        children: [
                          Row(
                            children: [
                              Expanded(
                                child: Text(
                                  'جزئیات استخراج سند',
                                  style: Theme.of(context)
                                      .textTheme
                                      .titleMedium,
                                ),
                              ),
                              IconButton(
                                onPressed: () => Navigator.pop(context),
                                icon: const Icon(Icons.close_rounded),
                              ),
                            ],
                          ),
                          Text(
                            'متن خام OCR (ممکن است خطا داشته باشد)',
                            style: Theme.of(context).textTheme.labelSmall
                                ?.copyWith(color: AppColors.textMid),
                          ),
                          const SizedBox(height: 6),
                          Container(
                            constraints: const BoxConstraints(maxHeight: 270),
                            padding: const EdgeInsets.all(11),
                            decoration: BoxDecoration(
                              color: AppColors.navy900,
                              borderRadius: BorderRadius.circular(13),
                              border: Border.all(color: AppColors.border),
                            ),
                            child: SingleChildScrollView(
                              child: SelectableText(
                                rawText.trim().isEmpty
                                    ? 'متنی برای نمایش نیست.'
                                    : rawText.trim(),
                                textDirection: TextDirection.rtl,
                                style: const TextStyle(
                                  fontFamily: 'Vazirmatn',
                                  fontSize: 11,
                                  height: 1.8,
                                  color: AppColors.silver,
                                ),
                              ),
                            ),
                          ),
                          if (extraction.warnings.isNotEmpty) ...[
                            const SizedBox(height: 12),
                            Text(
                              'هشدارها و محدودیت‌ها',
                              style: Theme.of(context).textTheme.titleSmall
                                  ?.copyWith(fontSize: 12),
                            ),
                            const SizedBox(height: 6),
                            ...extraction.warnings.map(
                              (warning) => Padding(
                                padding: const EdgeInsets.only(bottom: 5),
                                child: Row(
                                  crossAxisAlignment: CrossAxisAlignment.start,
                                  children: [
                                    const Padding(
                                      padding: EdgeInsets.only(top: 5),
                                      child: Icon(
                                        Icons.circle,
                                        size: 4,
                                        color: AppColors.warning,
                                      ),
                                    ),
                                    const SizedBox(width: 7),
                                    Expanded(
                                      child: Text(
                                        warning,
                                        style: Theme.of(context)
                                            .textTheme
                                            .bodySmall
                                            ?.copyWith(
                                              fontSize: 10.8,
                                              height: 1.65,
                                            ),
                                      ),
                                    ),
                                  ],
                                ),
                              ),
                            ),
                          ],
                        ],
                      ),
                    ),
                  ),
                ),
                child: const Text(
                  'جزئیات',
                  style: TextStyle(fontSize: 11, fontWeight: FontWeight.w700),
                ),
              ),
            ],
          ),
          if (extraction.warnings.isNotEmpty) ...[
            const SizedBox(height: 8),
            ...extraction.warnings
                .take(2)
                .map(
                  (warning) => Padding(
                    padding: const EdgeInsets.only(bottom: 4),
                    child: Row(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Padding(
                          padding: const EdgeInsets.only(top: 2),
                          child: Icon(
                            extraction.needsAi
                                ? Icons.warning_amber_rounded
                                : Icons.info_outline_rounded,
                            size: 14,
                            color: tone,
                          ),
                        ),
                        const SizedBox(width: 6),
                        Expanded(
                          child: Text(
                            warning,
                            style: Theme.of(context).textTheme.bodySmall
                                ?.copyWith(fontSize: 10.3, height: 1.65),
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
          ],
          if (review > 0 || extraction.extractedTotal != null) ...[
            const SizedBox(height: 4),
            Wrap(
              spacing: 6,
              runSpacing: 5,
              children: [
                if (review > 0)
                  StatusBadge(
                    label: '${faDigits(review)} قلم نیازمند بازبینی',
                    tone: BadgeTone.warning,
                    icon: Icons.flag_outlined,
                  ),
                if (extraction.extractedTotal != null)
                  StatusBadge(
                    label:
                        'جمع استخراج‌شده: ${formatNumber(extraction.extractedTotal)} تومان',
                    tone: BadgeTone.info,
                  ),
              ],
            ),
          ],
          const SizedBox(height: 5),
          Text(
            'قیمت‌ها و اقلام را پیش از صدور بررسی کنید. قیمت‌های نامطمئن با «نیازمند بازبینی» علامت خورده‌اند؛ اپ هیچ قیمتی را حدس نمی‌زند.',
            style: Theme.of(context).textTheme.labelSmall?.copyWith(
              color: AppColors.textLow,
              fontSize: 9.4,
              height: 1.6,
            ),
          ),
        ],
      ),
    );
  }
}
