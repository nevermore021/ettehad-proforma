import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:image_picker/image_picker.dart';

import '../../core/api/api_client.dart';
import '../../core/providers.dart';
import '../../core/theme/app_colors.dart';
import '../../core/utils/formatters.dart';
import '../../widgets/common.dart';

/// Report error types — must match `Azin_Reports::ERROR_TYPES` on the server.
const List<List<String>> reportErrorTypes = <List<String>>[
  <String>['ocr_wrong', 'OCR یا استخراج اشتباه'],
  <String>['wrong_price', 'قیمت اشتباه'],
  <String>['wrong_product', 'کالا/محصول اشتباه'],
  <String>['ui_bug', 'مشکل نمایش یا دکمه'],
  <String>['app_crash', 'بسته شدن یا خطای برنامه'],
  <String>['other', 'موضوع دیگر'],
];

/// Maximum screenshot size accepted by the server (`Azin_Reports::MAX_IMAGE_BYTES`).
const int reportMaxImageBytes = 10 * 1024 * 1024;

/// Opens the «گزارش خطا» sheet. Returns the created report id on success.
Future<int?> showReportIssueSheet(
  BuildContext context, {
  String page = '',
  String initialErrorType = 'other',
  Object? ocrOutput,
}) async {
  final id = await showAppSheet<int>(
    context,
    ReportIssueSheet(
      page: page,
      initialErrorType: initialErrorType,
      ocrOutput: ocrOutput,
    ),
  );
  if (id != null && context.mounted) {
    showAppSnack(
      context,
      'گزارش شما با شماره ${faDigits(id)} ثبت شد. نتیجهٔ بررسی در پنل پشتیبانی پیگیری می‌شود.',
      success: true,
    );
  }
  return id;
}

/// AppBar action that opens [showReportIssueSheet] from any screen.
class ReportIssueAction extends ConsumerWidget {
  const ReportIssueAction({super.key, this.page = '', this.ocrOutput});

  final String page;
  final Object? ocrOutput;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    return IconButton(
      key: Key('report-issue-$page'),
      tooltip: 'گزارش خطا',
      onPressed: () => showReportIssueSheet(
        context,
        page: page,
        initialErrorType: ocrOutput == null ? 'other' : 'ocr_wrong',
        ocrOutput: ocrOutput,
      ),
      icon: const Icon(
        Icons.bug_report_outlined,
        color: AppColors.silverBright,
      ),
    );
  }
}

class ReportIssueSheet extends ConsumerStatefulWidget {
  const ReportIssueSheet({
    super.key,
    this.page = '',
    this.initialErrorType = 'other',
    this.ocrOutput,
  });

  final String page;
  final String initialErrorType;
  final Object? ocrOutput;

  @override
  ConsumerState<ReportIssueSheet> createState() => _ReportIssueSheetState();
}

class _ReportIssueSheetState extends ConsumerState<ReportIssueSheet> {
  final TextEditingController _description = TextEditingController();
  final TextEditingController _expected = TextEditingController();
  late String _errorType;
  bool _consent = false;
  bool _busy = false;
  String? _error;
  List<int>? _imageBytes;
  String? _imageName;
  String? _imageMime;

  @override
  void initState() {
    super.initState();
    final known = reportErrorTypes.any(
      (e) => e.first == widget.initialErrorType,
    );
    _errorType = known ? widget.initialErrorType : 'other';
  }

  @override
  void dispose() {
    _description.dispose();
    _expected.dispose();
    super.dispose();
  }

  Future<void> _pickImage() async {
    try {
      final picker = ImagePicker();
      final file = await picker.pickImage(
        source: ImageSource.gallery,
        maxWidth: 1800,
        imageQuality: 85,
      );
      if (file == null) return;
      final bytes = await file.readAsBytes();
      if (!mounted) return;
      if (bytes.isEmpty) {
        setState(() => _error = 'فایل انتخاب‌شده خالی است.');
        return;
      }
      if (bytes.length > reportMaxImageBytes) {
        setState(
          () => _error =
              'حجم تصویر بیش از ۱۰ مگابایت است؛ تصویر کوچک‌تری انتخاب کنید.',
        );
        return;
      }
      final name = file.name.isEmpty ? 'report.jpg' : file.name;
      final lower = name.toLowerCase();
      final mime = lower.endsWith('.png')
          ? 'image/png'
          : lower.endsWith('.webp')
          ? 'image/webp'
          : 'image/jpeg';
      setState(() {
        _imageBytes = bytes;
        _imageName = name;
        _imageMime = mime;
        _error = null;
      });
    } catch (_) {
      if (mounted) {
        setState(
          () => _error = 'انتخاب تصویر ممکن نشد. دسترسی گالری یا سرویس انتخاب تصویر را بررسی کنید.',
        );
      }
    }
  }

  void _removeImage() {
    setState(() {
      _imageBytes = null;
      _imageName = null;
      _imageMime = null;
    });
  }

  Future<void> _submit() async {
    if (_busy) return;
    final desc = _description.text.trim();
    if (desc.length < 3) {
      setState(() => _error = 'توضیح مشکل را کامل‌تر بنویسید.');
      return;
    }
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      final id = await ref
          .read(appControllerProvider.notifier)
          .submitReport(
            errorType: _errorType,
            description: desc,
            page: widget.page.isEmpty ? 'app' : widget.page,
            expected: _expected.text,
            technical: {
              'source': 'app',
              'page': widget.page.isEmpty ? 'app' : widget.page,
            },
            ocrOutput: widget.ocrOutput,
            imageBytes: _imageBytes,
            imageFilename: _imageName,
            imageMime: _imageMime,
            consentToDataset: _consent,
          );
      if (!mounted) return;
      Navigator.of(context).pop(id);
    } on ApiException catch (error) {
      if (mounted) {
        setState(() {
          _busy = false;
          _error = error.message;
        });
      }
    } catch (_) {
      if (mounted) {
        setState(() {
          _busy = false;
          _error = 'ثبت گزارش ممکن نشد؛ اتصال اینترنت را بررسی کنید و دوباره تلاش کنید.';
        });
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    return SafeArea(
      top: false,
      child: SingleChildScrollView(
        padding: const EdgeInsets.fromLTRB(18, 18, 18, 18),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Row(
              children: [
                const IconBadge(
                  icon: Icons.bug_report_outlined,
                  color: AppColors.blue300,
                  size: 40,
                ),
                const SizedBox(width: 10),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        'گزارش خطا و مشکل',
                        style: Theme.of(context).textTheme.titleMedium
                            ?.copyWith(fontSize: 15),
                      ),
                      const SizedBox(height: 2),
                      Text(
                        'مشکل را برای بررسی به پشتیبانی بفرستید. می‌توانید تصویر صفحه را هم پیوست کنید.',
                        style: Theme.of(context).textTheme.labelSmall?.copyWith(
                          color: AppColors.textMid,
                          fontSize: 10.5,
                          height: 1.6,
                        ),
                      ),
                    ],
                  ),
                ),
                IconButton(
                  tooltip: 'بستن',
                  onPressed: _busy ? null : () => Navigator.of(context).pop(),
                  icon: const Icon(
                    Icons.close_rounded,
                    color: AppColors.silverBright,
                  ),
                ),
              ],
            ),
            const SizedBox(height: 14),
            Text(
              'نوع خطا',
              style: Theme.of(context).textTheme.titleSmall
                  ?.copyWith(fontSize: 12),
            ),
            const SizedBox(height: 6),
            Wrap(
              spacing: 6,
              runSpacing: 6,
              children: [
                for (final entry in reportErrorTypes)
                  AppChip(
                    label: entry[1],
                    selected: _errorType == entry.first,
                    onTap: () => setState(() => _errorType = entry.first),
                  ),
              ],
            ),
            const SizedBox(height: 12),
            TextField(
              key: const Key('report-description'),
              controller: _description,
              enabled: !_busy,
              maxLines: 3,
              maxLength: 5000,
              textInputAction: TextInputAction.newline,
              decoration: const InputDecoration(
                labelText: 'توضیح مشکل (الزامی)',
                hintText:
                    'مثلاً در صفحهٔ پیش‌فاکتور مبلغ اشتباه نمایش داده می‌شود…',
              ),
            ),
            const SizedBox(height: 6),
            TextField(
              key: const Key('report-expected'),
              controller: _expected,
              enabled: !_busy,
              maxLines: 2,
              maxLength: 5000,
              decoration: const InputDecoration(
                labelText: 'نتیجهٔ درست یا انتظار شما (اختیاری)',
              ),
            ),
            const SizedBox(height: 4),
            Wrap(
              spacing: 8,
              runSpacing: 6,
              crossAxisAlignment: WrapCrossAlignment.center,
              children: [
                OutlinedButton.icon(
                  key: const Key('report-attach'),
                  onPressed: _busy ? null : _pickImage,
                  icon: const Icon(
                    Icons.add_photo_alternate_outlined,
                    size: 18,
                  ),
                  label: Text(
                    _imageName == null
                        ? 'پیوست تصویر (اختیاری)'
                        : 'تغییر تصویر پیوست',
                  ),
                ),
                if (_imageName != null)
                  Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      const Icon(
                        Icons.image_outlined,
                        size: 16,
                        color: AppColors.blue200,
                      ),
                      const SizedBox(width: 4),
                      ConstrainedBox(
                        constraints: const BoxConstraints(maxWidth: 170),
                        child: Text(
                          _imageName!,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: Theme.of(context).textTheme.labelSmall
                              ?.copyWith(color: AppColors.textMid),
                        ),
                      ),
                      IconButton(
                        key: const Key('report-remove-image'),
                        tooltip: 'حذف تصویر',
                        onPressed: _busy ? null : _removeImage,
                        icon: const Icon(
                          Icons.close_rounded,
                          size: 16,
                          color: AppColors.textLow,
                        ),
                      ),
                    ],
                  ),
              ],
            ),
            const SizedBox(height: 6),
            CheckboxListTile(
              key: const Key('report-consent'),
              value: _consent,
              onChanged: _busy
                  ? null
                  : (value) => setState(() => _consent = value ?? false),
              contentPadding: EdgeInsets.zero,
              controlAffinity: ListTileControlAffinity.leading,
              title: Text(
                'رضایت می‌دهم این گزارش، تصویر و خروجی سیستم برای ارزیابی و بهبود OCR/هوش مصنوعی بررسی شود.',
                style: Theme.of(context).textTheme.labelSmall?.copyWith(
                  color: AppColors.textMid,
                  fontSize: 10.5,
                  height: 1.6,
                ),
              ),
            ),
            Text(
              'بدون این رضایت، گزارش فقط برای پشتیبانی بررسی می‌شود و وارد آزمایشگاه ارزیابی نمی‌شود.',
              style: Theme.of(context).textTheme.labelSmall?.copyWith(
                color: AppColors.textLow,
                fontSize: 10.5,
                height: 1.6,
              ),
            ),
            if (_error != null) ...[
              const SizedBox(height: 10),
              InlineError(message: _error!),
            ],
            const SizedBox(height: 14),
            FilledButton.icon(
              key: const Key('report-submit'),
              onPressed: _busy ? null : _submit,
              icon: _busy
                  ? const SizedBox(
                      width: 16,
                      height: 16,
                      child: CircularProgressIndicator(strokeWidth: 2),
                    )
                  : const Icon(Icons.send_rounded, size: 18),
              label: Text(_busy ? 'در حال ارسال…' : 'ارسال گزارش'),
            ),
          ],
        ),
      ),
    );
  }
}
