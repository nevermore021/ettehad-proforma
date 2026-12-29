// Reusable widgets for the V4 scan review and history screens.
//
// Everything here is presentation-only and receives plain data (models /
// normalized values), so the widgets are easy to test and never call network
// or mutate persistence. Missing data (bbox, verification, images) is always
// shown honestly as "not returned/unavailable" — no fake highlights or fake
// progress.
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../../core/models/models.dart';
import '../../core/theme/app_colors.dart';
import '../../core/utils/formatters.dart';
import '../../widgets/common.dart';
import 'scan_ui_utils.dart';

// ---------------------------------------------------------------------------
// Images: original + processed
// ---------------------------------------------------------------------------

/// One framed image with a label overlay and a graceful fallback when the
/// local file is missing or cannot be decoded (e.g. after cache cleanup).
class ScanImageTile extends StatelessWidget {
  const ScanImageTile({
    super.key,
    required this.path,
    required this.label,
    this.imageKey,
    this.height = 190,
    this.icon = Icons.image_outlined,
  });

  final String path;
  final String label;
  final Key? imageKey;
  final double height;
  final IconData icon;

  @override
  Widget build(BuildContext context) {
    return Container(
      height: height,
      decoration: BoxDecoration(
        color: AppColors.navy900,
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: AppColors.border),
      ),
      clipBehavior: Clip.antiAlias,
      child: Stack(
        fit: StackFit.expand,
        children: [
          Image.file(
            File(path),
            key: imageKey,
            fit: BoxFit.contain,
            errorBuilder: (_, _, _) => Container(
              key: const Key('scan-image-fallback'),
              color: AppColors.navy900,
              padding: const EdgeInsets.all(12),
              child: Column(
                mainAxisAlignment: MainAxisAlignment.center,
                children: [
                  const Icon(
                    Icons.broken_image_outlined,
                    color: AppColors.textLow,
                    size: 28,
                  ),
                  const SizedBox(height: 6),
                  Text(
                    'پیش‌نمایش تصویر در دسترس نیست',
                    textAlign: TextAlign.center,
                    style: Theme.of(context).textTheme.labelSmall?.copyWith(
                      color: AppColors.textMid,
                      fontSize: 10.5,
                      height: 1.6,
                    ),
                  ),
                ],
              ),
            ),
          ),
          Positioned(
            top: 7,
            right: 7,
            child: Container(
              padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
              decoration: BoxDecoration(
                color: const Color(0xCC0A172B),
                borderRadius: BorderRadius.circular(8),
                border: Border.all(color: Colors.white.withValues(alpha: 0.12)),
              ),
              child: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Icon(icon, size: 12, color: AppColors.blue200),
                  const SizedBox(width: 4),
                  Text(
                    label,
                    style: Theme.of(context).textTheme.labelSmall?.copyWith(
                      color: AppColors.silverBright,
                      fontSize: 10.5,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                ],
              ),
            ),
          ),
        ],
      ),
    );
  }
}

/// Shows the original and vision-processed images of a scan.
///
/// Wide layouts (>= 560 px) show both images side by side for every page.
/// Narrow layouts use an explicit toggle plus page chips, so nothing is hidden
/// behind a single ambiguous thumbnail. When only one side exists, that side
/// is shown without a dead toggle.
class ScanImagesCard extends StatefulWidget {
  const ScanImagesCard({
    super.key,
    required this.originalPaths,
    required this.processedPaths,
    this.source = '',
    this.pageCount = 0,
  });

  final List<String> originalPaths;
  final List<String> processedPaths;
  final String source;
  final int pageCount;

  @override
  State<ScanImagesCard> createState() => _ScanImagesCardState();
}

class _ScanImagesCardState extends State<ScanImagesCard> {
  bool _showProcessed = false;
  int _page = 0;

  List<String> get _originals => widget.originalPaths;
  List<String> get _processed => widget.processedPaths;
  int get _pageTotal {
    final max = _originals.length > _processed.length
        ? _originals.length
        : _processed.length;
    return max;
  }

  @override
  void didUpdateWidget(covariant ScanImagesCard oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.originalPaths != widget.originalPaths ||
        oldWidget.processedPaths != widget.processedPaths) {
      _page = 0;
      _showProcessed = _originals.isEmpty && _processed.isNotEmpty;
    }
  }

  @override
  Widget build(BuildContext context) {
    final originals = _originals;
    final processed = _processed;
    if (originals.isEmpty && processed.isEmpty) {
      return GlassCard(
        key: const Key('scan-images-empty'),
        padding: const EdgeInsets.all(13),
        radius: 16,
        child: Row(
          children: [
            const Icon(
              Icons.image_not_supported_outlined,
              size: 18,
              color: AppColors.textLow,
            ),
            const SizedBox(width: 8),
            Expanded(
              child: Text(
                'تصویر اصلی یا پردازش‌شده‌ای برای این سند ثبت نشده است؛ محدوده اقلام روی تصویر قابل نمایش نیست.',
                style: Theme.of(context).textTheme.bodySmall?.copyWith(
                  fontSize: 10.8,
                  height: 1.65,
                  color: AppColors.textMid,
                ),
              ),
            ),
          ],
        ),
      );
    }
    final pageTotal = _pageTotal;
    final page = _page.clamp(0, pageTotal - 1);
    return LayoutBuilder(
      builder: (context, constraints) {
        final wide = constraints.maxWidth >= 560 && pageTotal <= 2;
        if (wide) {
          return Column(
            key: const Key('scan-images-wide'),
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              for (var i = 0; i < pageTotal; i++) ...[
                if (i > 0) const SizedBox(height: 8),
                if (pageTotal > 1)
                  Padding(
                    padding: const EdgeInsets.only(bottom: 5),
                    child: Text(
                      'صفحه ${faDigits(i + 1)}',
                      style: Theme.of(context).textTheme.labelSmall?.copyWith(
                        color: AppColors.textMid,
                        fontSize: 10.5,
                      ),
                    ),
                  ),
                Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Expanded(
                      child: i < originals.length
                          ? ScanImageTile(
                              path: originals[i],
                              label: 'تصویر اصلی',
                              imageKey: Key('scan-original-image-$i'),
                              icon: Icons.photo_outlined,
                              height: 210,
                            )
                          : _missingImageTile('تصویر اصلی ثبت نشده'),
                    ),
                    const SizedBox(width: 8),
                    Expanded(
                      child: i < processed.length
                          ? ScanImageTile(
                              path: processed[i],
                              label: 'پردازش‌شده برای مدل',
                              imageKey: Key('scan-processed-image-$i'),
                              icon: Icons.auto_awesome_rounded,
                              height: 210,
                            )
                          : _missingImageTile('تصویر پردازش‌شده ثبت نشده'),
                    ),
                  ],
                ),
              ],
            ],
          );
        }
        final showProcessed = processed.isNotEmpty &&
            (originals.isEmpty || _showProcessed);
        final canToggle = originals.isNotEmpty && processed.isNotEmpty;
        final currentPath = showProcessed
            ? (page < processed.length ? processed[page] : null)
            : (page < originals.length ? originals[page] : null);
        return Column(
          key: const Key('scan-images-narrow'),
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            if (canToggle) ...[
              Row(
                children: [
                  Expanded(
                    child: _ToggleTab(
                      key: const Key('scan-image-toggle-original'),
                      label: 'تصویر اصلی',
                      icon: Icons.photo_outlined,
                      selected: !_showProcessed,
                      onTap: () => setState(() => _showProcessed = false),
                    ),
                  ),
                  const SizedBox(width: 7),
                  Expanded(
                    child: _ToggleTab(
                      key: const Key('scan-image-toggle-processed'),
                      label: 'پردازش‌شده برای مدل',
                      icon: Icons.auto_awesome_rounded,
                      selected: _showProcessed,
                      onTap: () => setState(() => _showProcessed = true),
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 8),
            ] else if (originals.isEmpty) ...[
              Align(
                alignment: AlignmentDirectional.centerStart,
                child: StatusBadge(
                  label: 'فقط تصویر پردازش‌شده در دسترس است',
                  tone: BadgeTone.neutral,
                  icon: Icons.auto_awesome_rounded,
                ),
              ),
              const SizedBox(height: 6),
            ],
            if (pageTotal > 1) ...[
              Wrap(
                spacing: 6,
                runSpacing: 6,
                children: [
                  for (var i = 0; i < pageTotal; i++)
                    AppChip(
                      key: Key('scan-image-page-$i'),
                      label: 'صفحه ${faDigits(i + 1)}',
                      dense: true,
                      selected: page == i,
                      onTap: () => setState(() => _page = i),
                    ),
                ],
              ),
              const SizedBox(height: 7),
            ],
            if (currentPath != null)
              ScanImageTile(
                path: currentPath,
                label: showProcessed ? 'پردازش‌شده برای مدل' : 'تصویر اصلی',
                imageKey: showProcessed
                    ? Key('scan-processed-image-$page')
                    : Key('scan-original-image-$page'),
                icon: showProcessed
                    ? Icons.auto_awesome_rounded
                    : Icons.photo_outlined,
                height: 210,
              )
            else
              _missingImageTile(
                showProcessed
                    ? 'تصویر پردازش‌شده این صفحه ثبت نشده است'
                    : 'تصویر اصلی این صفحه ثبت نشده است',
              ),
          ],
        );
      },
    );
  }

  Widget _missingImageTile(String label) {
    return Container(
      height: 190,
      alignment: Alignment.center,
      decoration: BoxDecoration(
        color: AppColors.navy900,
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: AppColors.border),
      ),
      child: Padding(
        padding: const EdgeInsets.all(10),
        child: Text(
          label,
          textAlign: TextAlign.center,
          style: Theme.of(context).textTheme.labelSmall?.copyWith(
            color: AppColors.textLow,
            fontSize: 10.5,
            height: 1.6,
          ),
        ),
      ),
    );
  }
}

class _ToggleTab extends StatelessWidget {
  const _ToggleTab({
    super.key,
    required this.label,
    required this.icon,
    required this.selected,
    required this.onTap,
  });

  final String label;
  final IconData icon;
  final bool selected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return Semantics(
      button: true,
      selected: selected,
      child: InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(12),
        child: Container(
          constraints: const BoxConstraints(minHeight: 44),
          padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 8),
          decoration: BoxDecoration(
            color: selected
                ? AppColors.blue500.withValues(alpha: 0.18)
                : AppColors.surface.withValues(alpha: 0.7),
            borderRadius: BorderRadius.circular(12),
            border: Border.all(
              color: selected
                  ? AppColors.blue300.withValues(alpha: 0.55)
                  : AppColors.border,
            ),
          ),
          child: Row(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              Icon(
                icon,
                size: 15,
                color: selected ? AppColors.blue200 : AppColors.textMid,
              ),
              const SizedBox(width: 5),
              Flexible(
                child: Text(
                  label,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: Theme.of(context).textTheme.labelSmall?.copyWith(
                    fontSize: 10.8,
                    fontWeight: FontWeight.w700,
                    color: selected ? AppColors.white : AppColors.textMid,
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

// ---------------------------------------------------------------------------
// Row detail: enlarged original + real bbox overlay (or honest "no region")
// ---------------------------------------------------------------------------

/// Original image with a bbox overlay drawn ONLY when a valid, model-returned
/// normalized box exists. The displayed box matches the image aspect ratio.
class ScanBboxImageView extends StatefulWidget {
  const ScanBboxImageView({super.key, required this.path, this.bbox});

  final String path;
  final ItemBBox? bbox;

  @override
  State<ScanBboxImageView> createState() => _ScanBboxImageViewState();
}

class _ScanBboxImageViewState extends State<ScanBboxImageView> {
  double? _aspect;
  bool _failed = false;
  ImageStream? _stream;
  ImageStreamListener? _listener;

  @override
  void initState() {
    super.initState();
    _resolve();
  }

  @override
  void didUpdateWidget(covariant ScanBboxImageView oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.path != widget.path) {
      _release();
      _aspect = null;
      _failed = false;
      _resolve();
    }
  }

  void _resolve() {
    final stream = FileImage(File(widget.path)).resolve(
      const ImageConfiguration(),
    );
    late final ImageStreamListener listener;
    listener = ImageStreamListener(
      (info, _) {
        if (!mounted) return;
        setState(() {
          _aspect = info.image.height <= 0
              ? null
              : info.image.width / info.image.height;
        });
        _release();
      },
      onError: (_, _) {
        if (!mounted) return;
        setState(() => _failed = true);
        _release();
      },
    );
    _stream = stream;
    _listener = listener;
    stream.addListener(listener);
  }

  void _release() {
    final stream = _stream;
    final listener = _listener;
    if (stream != null && listener != null) {
      stream.removeListener(listener);
    }
    _stream = null;
    _listener = null;
  }

  @override
  void dispose() {
    _release();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    if (_failed) {
      return Container(
        height: 190,
        alignment: Alignment.center,
        decoration: BoxDecoration(
          color: AppColors.navy900,
          borderRadius: BorderRadius.circular(14),
          border: Border.all(color: AppColors.border),
        ),
        child: Padding(
          padding: const EdgeInsets.all(12),
          child: Text(
            'تصویر اصلی در دسترس نیست یا قابل نمایش نیست.',
            textAlign: TextAlign.center,
            style: Theme.of(context).textTheme.labelSmall?.copyWith(
              color: AppColors.textMid,
              fontSize: 10.8,
              height: 1.6,
            ),
          ),
        ),
      );
    }
    final aspect = (_aspect != null && _aspect!.isFinite && _aspect! > 0)
        ? _aspect!
        : 0.75;
    final bbox = widget.bbox;
    final hasBox = bbox != null && bbox.isValid;
    return Center(
      child: AspectRatio(
        aspectRatio: aspect,
        child: LayoutBuilder(
          builder: (context, constraints) {
            final width = constraints.maxWidth;
            final height = constraints.maxHeight;
            return DecoratedBox(
              decoration: BoxDecoration(
                borderRadius: BorderRadius.circular(12),
                border: Border.all(color: AppColors.border),
              ),
              child: ClipRRect(
                borderRadius: BorderRadius.circular(12),
                child: Stack(
                  fit: StackFit.expand,
                  children: [
                    Image.file(
                      File(widget.path),
                      key: const Key('scan-bbox-image'),
                      fit: BoxFit.fill,
                      errorBuilder: (_, _, _) => Container(
                        color: AppColors.navy900,
                        alignment: Alignment.center,
                        child: Text(
                          'تصویر اصلی قابل نمایش نیست',
                          style: Theme.of(context).textTheme.labelSmall
                              ?.copyWith(
                                color: AppColors.textMid,
                                fontSize: 10.5,
                              ),
                        ),
                      ),
                    ),
                    // The box is drawn from the real normalized bbox as soon as
                    // the tile is built; the aspect ratio refines once the
                    // image stream reports its dimensions. If the file cannot
                    // be decoded at all, [_failed] above removes the overlay
                    // instead of highlighting a placeholder.
                    if (hasBox)
                      Positioned(
                        left: (bbox.x.clamp(0.0, 1.0)) * width,
                        top: (bbox.y.clamp(0.0, 1.0)) * height,
                        width: (bbox.w.clamp(0.0, 1.0)) * width,
                        height: (bbox.h.clamp(0.0, 1.0)) * height,
                        child: Container(
                          key: const Key('scan-bbox-overlay'),
                          decoration: BoxDecoration(
                            color: AppColors.gold.withValues(alpha: 0.14),
                            border: Border.all(
                              color: AppColors.gold,
                              width: 2.2,
                            ),
                            borderRadius: BorderRadius.circular(6),
                            boxShadow: [
                              BoxShadow(
                                color: AppColors.gold.withValues(alpha: 0.35),
                                blurRadius: 10,
                              ),
                            ],
                          ),
                        ),
                      ),
                  ],
                ),
              ),
            );
          },
        ),
      ),
    );
  }
}

/// Opens the enlarged original for one row, overlaying the model bbox only
/// when it is real and valid. If no region (or no image) was returned, the
/// sheet says so explicitly instead of drawing a misleading box.
Future<void> showScanItemDetailSheet(
  BuildContext context, {
  required int index,
  required InvoiceItem item,
  required List<String> originalPaths,
  required List<String> processedPaths,
}) {
  final imagePath = scanBboxImagePath(
    originalPaths: originalPaths,
    processedPaths: processedPaths,
    page: item.page,
  );
  final bbox = item.bbox;
  final hasBox = bbox != null && bbox.isValid;
  return showAppSheet<void>(
    context,
    SafeArea(
      key: const Key('scan-bbox-sheet'),
      top: false,
      child: SingleChildScrollView(
        padding: const EdgeInsets.fromLTRB(16, 2, 16, 18),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Row(
              children: [
                IconBadge(
                  icon: hasBox ? Icons.crop_free_rounded : Icons.image_search,
                  color: hasBox ? AppColors.gold : AppColors.blue300,
                  size: 40,
                ),
                const SizedBox(width: 10),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        'بررسی قلم ${faDigits(index + 1)} روی تصویر اصلی',
                        style: Theme.of(
                          context,
                        ).textTheme.titleMedium?.copyWith(fontSize: 14.5),
                      ),
                      const SizedBox(height: 2),
                      Text(
                        item.description.trim().isEmpty
                            ? 'کالای بدون شرح'
                            : item.description.trim(),
                        maxLines: 2,
                        overflow: TextOverflow.ellipsis,
                        style: Theme.of(context).textTheme.bodySmall?.copyWith(
                          color: AppColors.textMid,
                          fontSize: 11,
                          height: 1.6,
                        ),
                      ),
                    ],
                  ),
                ),
                IconButton(
                  key: const Key('scan-bbox-close'),
                  tooltip: 'بستن',
                  onPressed: () => Navigator.of(context).pop(),
                  icon: const Icon(Icons.close_rounded),
                ),
              ],
            ),
            const SizedBox(height: 10),
            if (imagePath == null)
              Container(
                key: const Key('scan-bbox-no-image'),
                padding: const EdgeInsets.all(13),
                decoration: BoxDecoration(
                  color: AppColors.navy900,
                  borderRadius: BorderRadius.circular(14),
                  border: Border.all(color: AppColors.border),
                ),
                child: Text(
                  hasBox
                      ? 'مدل محدوده این قلم را برگرداند، اما تصویر اصلی برای نمایش در دسترس نیست؛ بنابراین کادری رسم نمی‌شود.'
                      : 'تصویر اصلی برای نمایش در دسترس نیست و مدل هم محدوده‌ای (bbox) برای این قلم برنگردانده است.',
                  style: Theme.of(context).textTheme.bodySmall?.copyWith(
                    color: AppColors.textMid,
                    fontSize: 11,
                    height: 1.7,
                  ),
                ),
              )
            else ...[
              ScanBboxImageView(
                path: imagePath,
                bbox: hasBox ? bbox : null,
              ),
              const SizedBox(height: 10),
              if (hasBox) ...[
                Container(
                  key: const Key('scan-bbox-caption'),
                  padding: const EdgeInsets.symmetric(
                    horizontal: 11,
                    vertical: 9,
                  ),
                  decoration: BoxDecoration(
                    color: AppColors.gold.withValues(alpha: 0.08),
                    borderRadius: BorderRadius.circular(12),
                    border: Border.all(
                      color: AppColors.gold.withValues(alpha: 0.3),
                    ),
                  ),
                  child: Row(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      const Icon(
                        Icons.crop_free_rounded,
                        size: 16,
                        color: AppColors.gold,
                      ),
                      const SizedBox(width: 7),
                      Expanded(
                        child: Text(
                          'محدوده برگشتی مدل روی تصویر اصلی مشخص شده است '
                          '(x=${faDigits(bbox.x.toStringAsFixed(2))}، '
                          'y=${faDigits(bbox.y.toStringAsFixed(2))}، '
                          'w=${faDigits(bbox.w.toStringAsFixed(2))}، '
                          'h=${faDigits(bbox.h.toStringAsFixed(2))}). این محدوده فقط برای کمک به بازبینی است و ممکن است دقیق نباشد.',
                          style: Theme.of(context).textTheme.labelSmall
                              ?.copyWith(
                                color: AppColors.goldText,
                                fontSize: 10.6,
                                height: 1.7,
                              ),
                        ),
                      ),
                    ],
                  ),
                ),
              ] else ...[
                Container(
                  key: const Key('scan-bbox-missing'),
                  padding: const EdgeInsets.symmetric(
                    horizontal: 11,
                    vertical: 9,
                  ),
                  decoration: BoxDecoration(
                    color: AppColors.info.withValues(alpha: 0.08),
                    borderRadius: BorderRadius.circular(12),
                    border: Border.all(
                      color: AppColors.info.withValues(alpha: 0.28),
                    ),
                  ),
                  child: Row(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      const Icon(
                        Icons.info_outline_rounded,
                        size: 16,
                        color: AppColors.info,
                      ),
                      const SizedBox(width: 7),
                      Expanded(
                        child: Text(
                          'مدل محدوده (bbox) این قلم را برنگرداند؛ بنابراین هیچ کادر یا هایلایتی روی تصویر نمایش داده نمی‌شود. محدوده‌ها اختیاری‌اند و هرگز حدس زده نمی‌شوند.',
                          style: Theme.of(context).textTheme.labelSmall
                              ?.copyWith(
                                color: AppColors.blue200,
                                fontSize: 10.6,
                                height: 1.7,
                              ),
                        ),
                      ),
                    ],
                  ),
                ),
              ],
            ],
            const SizedBox(height: 12),
            Wrap(
              spacing: 6,
              runSpacing: 6,
              children: [
                StatusBadge(
                  label: item.needsReview
                      ? 'نیازمند بازبینی دستی'
                      : 'بازبینی‌شده',
                  tone: item.needsReview
                      ? BadgeTone.warning
                      : BadgeTone.success,
                  icon: item.needsReview
                      ? Icons.flag_outlined
                      : Icons.check_circle_outline_rounded,
                ),
                if (item.confidence != null)
                  StatusBadge(
                    label:
                        'اطمینان مدل: ${faDigits((item.confidence!.clamp(0.0, 1.0) * 100).round())}٪',
                    tone: BadgeTone.neutral,
                  ),
                if (item.page != null)
                  StatusBadge(
                    label: 'صفحه ${faDigits(item.page!)}',
                    tone: BadgeTone.neutral,
                  ),
                if (item.row != null)
                  StatusBadge(
                    label: 'ردیف ${faDigits(item.row!)}',
                    tone: BadgeTone.neutral,
                  ),
                if (item.rawName.trim().isNotEmpty &&
                    item.rawName.trim() != item.description.trim())
                  StatusBadge(
                    label: 'متن خام مدل: ${item.rawName.trim()}',
                    tone: BadgeTone.neutral,
                    icon: Icons.text_snippet_outlined,
                  ),
              ],
            ),
            const SizedBox(height: 10),
            SoftButton(
              label: 'بستن',
              icon: Icons.close_rounded,
              height: 44,
              onPressed: () => Navigator.of(context).pop(),
            ),
          ],
        ),
      ),
    ),
  );
}

// ---------------------------------------------------------------------------
// Inline row edit sheet
// ---------------------------------------------------------------------------

Future<InvoiceItem?> showScanItemEditSheet(
  BuildContext context, {
  required int index,
  required InvoiceItem item,
}) {
  return showAppSheet<InvoiceItem>(
    context,
    _ScanItemEditSheet(index: index, item: item),
  );
}

int _parseIntField(String raw) =>
    int.tryParse(normalizeDigits(raw).replaceAll(RegExp(r'[^0-9]'), '')) ?? 0;

class _ScanItemEditSheet extends StatefulWidget {
  const _ScanItemEditSheet({required this.index, required this.item});
  final int index;
  final InvoiceItem item;

  @override
  State<_ScanItemEditSheet> createState() => _ScanItemEditSheetState();
}

class _ScanItemEditSheetState extends State<_ScanItemEditSheet> {
  late final TextEditingController _descCtrl;
  late final TextEditingController _codeCtrl;
  late final TextEditingController _sizeCtrl;
  late final TextEditingController _specCtrl;
  late final TextEditingController _qtyCtrl;
  late final TextEditingController _unitCtrl;
  late final TextEditingController _priceCtrl;
  bool _confirmed = false;
  String? _error;

  @override
  void initState() {
    super.initState();
    final item = widget.item;
    _descCtrl = TextEditingController(text: item.description);
    _codeCtrl = TextEditingController(text: item.productCode);
    _sizeCtrl = TextEditingController(text: item.size);
    _specCtrl = TextEditingController(text: item.spec);
    _qtyCtrl = TextEditingController(text: faDigits(item.quantity.toString()));
    _unitCtrl = TextEditingController(
      text: item.unit.trim().isEmpty ? 'عدد' : item.unit,
    );
    _priceCtrl = TextEditingController(
      text: item.unitPrice == 0 ? '' : faDigits(item.unitPrice.toString()),
    );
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
    super.dispose();
  }

  void _submit() {
    final item = widget.item;
    final description = _descCtrl.text.trim();
    final qty = _parseIntField(_qtyCtrl.text);
    final price = _parseIntField(_priceCtrl.text);
    String? error;
    if (description.isEmpty) {
      error = 'شرح کالا را وارد کنید.';
    } else if (qty < 1) {
      error = 'تعداد باید عددی حداقل ۱ باشد.';
    } else if (price <= 0 && _priceCtrl.text.trim().isNotEmpty) {
      error = 'قیمت واحد را به‌صورت عددی مثبت وارد کنید.';
    } else if (price < 0) {
      error = 'قیمت واحد نمی‌تواند منفی باشد.';
    }
    if (error != null) {
      setState(() => _error = error);
      return;
    }
    // Original review flag is preserved unless the user explicitly confirms
    // this row; editing unrelated fields never silently clears the flag. An
    // unpriced row (price 0) always stays flagged for review.
    final needsReview = price <= 0 ? true : (_confirmed ? false : item.needsReview);
    final updated = item.copyWith(
      description: description,
      productCode: _codeCtrl.text.trim(),
      size: _sizeCtrl.text.trim(),
      spec: _specCtrl.text.trim(),
      quantity: qty,
      unit: _unitCtrl.text.trim().isEmpty ? 'عدد' : _unitCtrl.text.trim(),
      unitPrice: price,
      needsReview: needsReview,
    );
    Navigator.of(context).pop(updated);
  }

  @override
  Widget build(BuildContext context) {
    final item = widget.item;
    final rawName = item.rawName.trim();
    return SafeArea(
      key: const Key('scan-edit-sheet'),
      top: false,
      child: SingleChildScrollView(
        padding: const EdgeInsets.fromLTRB(18, 4, 18, 18),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Row(
              children: [
                IconBadge(
                  icon: Icons.edit_note_rounded,
                  color: AppColors.blue300,
                  size: 40,
                ),
                const SizedBox(width: 10),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        'ویرایش قلم ${faDigits(widget.index + 1)}',
                        style: Theme.of(
                          context,
                        ).textTheme.titleMedium?.copyWith(fontSize: 15),
                      ),
                      const SizedBox(height: 2),
                      Text(
                        'تغییرات فقط روی نتیجه همین بازبینی اعمال می‌شود؛ خروجی اصلی مدل در تاریخچه دست‌نخورده می‌ماند.',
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
                  key: const Key('scan-edit-cancel'),
                  tooltip: 'بستن',
                  onPressed: () => Navigator.of(context).pop(),
                  icon: const Icon(Icons.close_rounded),
                ),
              ],
            ),
            const SizedBox(height: 10),
            if (rawName.isNotEmpty)
              Container(
                key: const Key('scan-edit-raw-name'),
                margin: const EdgeInsets.only(bottom: 9),
                padding: const EdgeInsets.symmetric(
                  horizontal: 11,
                  vertical: 8,
                ),
                decoration: BoxDecoration(
                  color: AppColors.navy900.withValues(alpha: 0.6),
                  borderRadius: BorderRadius.circular(12),
                  border: Border.all(color: AppColors.border),
                ),
                child: Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    const Icon(
                      Icons.text_snippet_outlined,
                      size: 15,
                      color: AppColors.textMid,
                    ),
                    const SizedBox(width: 7),
                    Expanded(
                      child: Text(
                        'متن خام مدل: $rawName',
                        style: Theme.of(context).textTheme.labelSmall?.copyWith(
                          color: AppColors.textMid,
                          fontSize: 10.6,
                          height: 1.6,
                        ),
                      ),
                    ),
                  ],
                ),
              ),
            Row(
              children: [
                Expanded(
                  child: TextField(
                    key: const Key('scan-edit-code'),
                    controller: _codeCtrl,
                    textDirection: TextDirection.ltr,
                    textAlign: TextAlign.right,
                    decoration: const InputDecoration(
                      labelText: 'کد کالا',
                      hintText: 'NZ-EL-906',
                    ),
                  ),
                ),
                const SizedBox(width: 9),
                Expanded(
                  child: TextField(
                    key: const Key('scan-edit-size'),
                    controller: _sizeCtrl,
                    decoration: const InputDecoration(
                      labelText: 'سایز',
                      hintText: '۶ اینچ',
                    ),
                  ),
                ),
              ],
            ),
            const SizedBox(height: 9),
            TextField(
              key: const Key('scan-edit-description'),
              controller: _descCtrl,
              decoration: const InputDecoration(
                labelText: 'شرح کالا *',
                hintText: 'مثلاً زانویی ۹۰ درجه',
              ),
              onChanged: (_) {
                if (_error != null) setState(() => _error = null);
              },
            ),
            const SizedBox(height: 9),
            TextField(
              key: const Key('scan-edit-spec'),
              controller: _specCtrl,
              decoration: const InputDecoration(
                labelText: 'نوع / مشخصات',
                hintText: 'درزدار سنگین…',
              ),
            ),
            const SizedBox(height: 9),
            Row(
              children: [
                Expanded(
                  child: TextField(
                    key: const Key('scan-edit-quantity'),
                    controller: _qtyCtrl,
                    keyboardType: TextInputType.number,
                    textDirection: TextDirection.ltr,
                    textAlign: TextAlign.right,
                    inputFormatters: [
                      FilteringTextInputFormatter.allow(RegExp(r'[0-9۰-۹٠-٩]')),
                    ],
                    decoration: const InputDecoration(
                      labelText: 'تعداد *',
                    ),
                    onChanged: (_) => setState(() => _error = null),
                  ),
                ),
                const SizedBox(width: 9),
                Expanded(
                  child: TextField(
                    key: const Key('scan-edit-unit'),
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
              key: const Key('scan-edit-price'),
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
            const SizedBox(height: 10),
            // Material (not a decorated Container) so the SwitchListTile's ink
            // and highlight stay visible instead of being hidden behind an
            // intermediate DecoratedBox.
            Material(
              color: AppColors.navy900.withValues(alpha: 0.5),
              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(13),
                side: const BorderSide(color: AppColors.border),
              ),
              clipBehavior: Clip.antiAlias,
              child: SwitchListTile(
                key: const Key('scan-edit-confirm'),
                value: _confirmed,
                onChanged: (value) => setState(() => _confirmed = value),
                activeThumbColor: AppColors.blue300,
                contentPadding: const EdgeInsets.symmetric(
                  horizontal: 11,
                  vertical: 2,
                ),
                title: Text(
                  'این قلم را بازبینی و تأیید کردم',
                  style: Theme.of(
                    context,
                  ).textTheme.titleSmall?.copyWith(fontSize: 11.8),
                ),
                subtitle: Text(
                  item.needsReview
                      ? 'تا وقتی این گزینه روشن نشود، علامت «نیازمند بازبینی» حفظ می‌شود؛ تغییر شرح یا قیمت هم به‌تنهایی این علامت را برنمی‌دارد.'
                      : 'این قلم در حال حاضر علامت نیازمند بازبینی ندارد؛ با تغییر قیمت به صفر، علامت بازمی‌گردد.',
                  style: Theme.of(context).textTheme.labelSmall?.copyWith(
                    color: AppColors.textMid,
                    fontSize: 10.5,
                    height: 1.6,
                  ),
                ),
              ),
            ),
            if (item.hasRowLevelAdjustments) ...[
              const SizedBox(height: 8),
              InfoBanner(
                message:
                    'این ردیف از مدل تخفیف/مالیات ردیفی دارد (تخفیف: ${item.discount == null ? '—' : formatNumber(item.discount)} تومان، مالیات: ${item.tax == null ? '—' : formatNumber(item.tax)} تومان). این مقادیر در جمع پیش‌فاکتور اعمال نمی‌شوند و برای اطلاع نمایش داده شده‌اند.',
                icon: Icons.info_outline_rounded,
                color: AppColors.info,
              ),
            ],
            if (_error != null) ...[
              const SizedBox(height: 9),
              InlineError(key: const Key('scan-edit-error'), message: _error!),
            ],
            const SizedBox(height: 12),
            Row(
              children: [
                Expanded(
                  child: SoftButton(
                    label: 'انصراف',
                    height: 48,
                    onPressed: () => Navigator.of(context).pop(),
                  ),
                ),
                const SizedBox(width: 9),
                Expanded(
                  flex: 2,
                  child: GradientButton(
                    key: const Key('scan-edit-save'),
                    label: 'ذخیره تغییرات قلم',
                    icon: Icons.check_rounded,
                    height: 48,
                    radius: 14,
                    onPressed: _submit,
                  ),
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }
}

// ---------------------------------------------------------------------------
// Item row card
// ---------------------------------------------------------------------------

class ScanItemTile extends StatelessWidget {
  const ScanItemTile({
    super.key,
    required this.index,
    required this.item,
    this.cardKey,
    this.edited = false,
    this.onTap,
    this.onEdit,
  });

  final int index;
  final InvoiceItem item;
  final Key? cardKey;
  final bool edited;
  final VoidCallback? onTap;
  final VoidCallback? onEdit;

  @override
  Widget build(BuildContext context) {
    final bboxValid = item.bbox?.isValid == true;
    return GlassCard(
      key: cardKey,
      onTap: onTap,
      padding: const EdgeInsets.all(11),
      radius: 16,
      borderColor: item.needsReview
          ? AppColors.warning.withValues(alpha: 0.4)
          : AppColors.border,
      child: Row(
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
                fontSize: 10.8,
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
                Text(
                  item.description.trim().isEmpty
                      ? 'کالای بدون شرح'
                      : item.description.trim(),
                  style: Theme.of(
                    context,
                  ).textTheme.titleSmall?.copyWith(fontSize: 12.4, height: 1.5),
                ),
                if (item.rawName.trim().isNotEmpty &&
                    item.rawName.trim() != item.description.trim()) ...[
                  const SizedBox(height: 2),
                  Text(
                    'متن خام مدل: ${item.rawName.trim()}',
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                    style: Theme.of(context).textTheme.labelSmall?.copyWith(
                      color: AppColors.textLow,
                      fontSize: 10.5,
                      height: 1.5,
                    ),
                  ),
                ],
                const SizedBox(height: 3),
                Text(
                  [
                    if (item.productCode.trim().isNotEmpty)
                      'کد ${item.productCode.trim()}',
                    if (item.size.trim().isNotEmpty)
                      'سایز ${item.size.trim()}',
                    if (item.spec.trim().isNotEmpty) item.spec.trim(),
                    'تعداد ${faDigits(item.quantity)} ${item.unit}',
                    'قیمت واحد ${formatNumber(item.unitPrice)} تومان',
                  ].join(' • '),
                  style: Theme.of(context).textTheme.labelSmall?.copyWith(
                    color: AppColors.textMid,
                    fontSize: 10.5,
                    height: 1.65,
                  ),
                ),
                const SizedBox(height: 5),
                Wrap(
                  spacing: 5,
                  runSpacing: 5,
                  children: [
                    if (item.needsReview)
                      const StatusBadge(
                        label: 'نیازمند بازبینی دستی',
                        tone: BadgeTone.warning,
                        icon: Icons.flag_outlined,
                      )
                    else
                      const StatusBadge(
                        label: 'بدون علامت بازبینی',
                        tone: BadgeTone.success,
                        icon: Icons.check_circle_outline_rounded,
                      ),
                    if (edited)
                      const StatusBadge(
                        label: 'ویرایش محلی',
                        tone: BadgeTone.info,
                        icon: Icons.edit_outlined,
                      ),
                    if (item.confidence != null)
                      StatusBadge(
                        label:
                            'اطمینان ${faDigits((item.confidence!.clamp(0.0, 1.0) * 100).round())}٪',
                        tone: item.confidence! < 0.85
                            ? BadgeTone.warning
                            : BadgeTone.neutral,
                      ),
                    if (item.page != null)
                      StatusBadge(
                        label: 'صفحه ${faDigits(item.page!)}',
                        tone: BadgeTone.neutral,
                      ),
                    if (bboxValid)
                      const StatusBadge(
                        label: 'محدوده مدل',
                        tone: BadgeTone.info,
                        icon: Icons.crop_free_rounded,
                      ),
                    if (item.hasRowLevelAdjustments)
                      const StatusBadge(
                        label: 'تعدیل ردیفی (اعمال‌نشده)',
                        tone: BadgeTone.warning,
                      ),
                  ],
                ),
              ],
            ),
          ),
          const SizedBox(width: 6),
          Column(
            crossAxisAlignment: CrossAxisAlignment.end,
            children: [
              Text(
                '${formatNumber(item.total)} تومان',
                style: Theme.of(context).textTheme.labelMedium?.copyWith(
                  fontSize: 10.8,
                  color: AppColors.goldText,
                  fontWeight: FontWeight.w800,
                ),
              ),
              if (onEdit != null)
                IconButton(
                  key: Key('scan-item-edit-$index'),
                  tooltip: 'ویرایش قلم',
                  visualDensity: VisualDensity.compact,
                  constraints: const BoxConstraints(minWidth: 44, minHeight: 44),
                  onPressed: onEdit,
                  icon: const Icon(
                    Icons.edit_outlined,
                    size: 18,
                    color: AppColors.blue300,
                  ),
                ),
            ],
          ),
        ],
      ),
    );
  }
}

// ---------------------------------------------------------------------------
// Verification, warnings, gateway attempts and compare cards
// ---------------------------------------------------------------------------

class ScanVerificationCard extends StatelessWidget {
  const ScanVerificationCard({
    super.key,
    this.status,
    this.model,
    this.mismatches = const [],
  });

  final String? status;
  final String? model;
  final List<Map<String, dynamic>> mismatches;

  @override
  Widget build(BuildContext context) {
    final normalized = (status ?? '').trim();
    final attention = scanVerificationNeedsAttention(normalized);
    final tone = !attention
        ? AppColors.success
        : normalized == 'disagreed'
        ? AppColors.danger
        : AppColors.warning;
    final badgeTone = !attention
        ? BadgeTone.success
        : normalized == 'disagreed'
        ? BadgeTone.danger
        : BadgeTone.warning;
    return GlassCard(
      padding: const EdgeInsets.all(13),
      radius: 18,
      borderColor: tone.withValues(alpha: 0.3),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              Icon(Icons.fact_check_outlined, size: 17, color: tone),
              const SizedBox(width: 6),
              Expanded(
                child: Text(
                  'بررسی و تأیید مدل بازبین',
                  style: Theme.of(
                    context,
                  ).textTheme.titleSmall?.copyWith(fontSize: 12),
                ),
              ),
            ],
          ),
          const SizedBox(height: 7),
          Align(
            alignment: AlignmentDirectional.centerStart,
            child: StatusBadge(
              key: const Key('scan-verification-badge'),
              label: scanVerificationStatusLabel(normalized),
              tone: badgeTone,
              icon: Icons.verified_outlined,
            ),
          ),
          if (model != null && model!.trim().isNotEmpty) ...[
            const SizedBox(height: 6),
            Text(
              'مدل بازبین: ${model!.trim()}',
              style: Theme.of(context).textTheme.labelSmall?.copyWith(
                color: AppColors.textMid,
                fontSize: 10.5,
              ),
            ),
          ],
          if (mismatches.isNotEmpty) ...[
            const SizedBox(height: 8),
            Text(
              'اختلاف‌های گزارش‌شده (خروجی مدل اصلی حفظ شده و به‌صورت خودکار جایگزین نشده است):',
              style: Theme.of(context).textTheme.labelSmall?.copyWith(
                color: AppColors.warning,
                fontSize: 10.5,
                height: 1.6,
              ),
            ),
            const SizedBox(height: 4),
            for (var i = 0; i < mismatches.length; i++)
              Padding(
                padding: const EdgeInsets.only(bottom: 4),
                child: Row(
                  key: Key('scan-mismatch-$i'),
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
                        _mismatchLine(mismatches[i]),
                        style: Theme.of(context).textTheme.bodySmall?.copyWith(
                          fontSize: 10.5,
                          height: 1.6,
                        ),
                      ),
                    ),
                  ],
                ),
              ),
          ],
          if (normalized.isEmpty) ...[
            const SizedBox(height: 6),
            Text(
              'وضعیت بررسی مجدد از سرور دریافت نشد؛ خروجی مدل اصلی نمایش داده می‌شود و باید به‌صورت دستی بازبینی شود.',
              style: Theme.of(context).textTheme.labelSmall?.copyWith(
                color: AppColors.textMid,
                fontSize: 10.5,
                height: 1.6,
              ),
            ),
          ],
        ],
      ),
    );
  }

  String _mismatchLine(Map<String, dynamic> mismatch) {
    final field = (mismatch['field'] ?? '').toString();
    final primary = (mismatch['primary'] ?? '—').toString();
    final verifier = (mismatch['verifier'] ?? '—').toString();
    return '${scanMismatchFieldLabel(field)} — مدل اصلی: «$primary» / بازبین: «$verifier»';
  }
}

class ScanWarningsCard extends StatelessWidget {
  const ScanWarningsCard({super.key, required this.warnings});

  final List<String> warnings;

  @override
  Widget build(BuildContext context) {
    final items = warnings
        .map((warning) => warning.trim())
        .where((warning) => warning.isNotEmpty)
        .toSet()
        .toList(growable: false);
    return GlassCard(
      key: const Key('scan-warnings'),
      padding: const EdgeInsets.all(13),
      radius: 18,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              const Icon(
                Icons.warning_amber_rounded,
                size: 17,
                color: AppColors.warning,
              ),
              const SizedBox(width: 6),
              Text(
                'هشدارها و نکات مهم',
                style: Theme.of(
                  context,
                ).textTheme.titleSmall?.copyWith(fontSize: 12),
              ),
            ],
          ),
          const SizedBox(height: 7),
          for (var i = 0; i < items.length; i++)
            Padding(
              key: Key('scan-warning-$i'),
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
                      items[i],
                      style: Theme.of(context).textTheme.bodySmall?.copyWith(
                        fontSize: 10.5,
                        height: 1.7,
                      ),
                    ),
                  ),
                ],
              ),
            ),
        ],
      ),
    );
  }
}

String _attemptStatusLabel(String status) {
  return switch (status.trim()) {
    'ok' => 'موفق',
    'http_error' => 'خطای HTTP',
    'timeout' => 'مهلت تمام شد',
    'network' => 'خطای شبکه',
    'invalid_json' => 'JSON نامعتبر',
    'empty' => 'پاسخ خالی',
    'truncated' => 'پاسخ ناقص',
    '' => 'نامشخص',
    _ => status,
  };
}

class ScanGatewayAttemptsCard extends StatelessWidget {
  const ScanGatewayAttemptsCard({super.key, required this.attempts});

  final List<Map<String, dynamic>> attempts;

  @override
  Widget build(BuildContext context) {
    if (attempts.isEmpty) return const SizedBox.shrink();
    return GlassCard(
      padding: EdgeInsets.zero,
      radius: 18,
      child: Theme(
        data: Theme.of(context).copyWith(dividerColor: Colors.transparent),
        child: ExpansionTile(
          key: const Key('scan-attempts-toggle'),
          tilePadding: const EdgeInsets.symmetric(horizontal: 13),
          childrenPadding: const EdgeInsets.fromLTRB(13, 0, 13, 12),
          iconColor: AppColors.blue300,
          collapsedIconColor: AppColors.textMid,
          leading: const Icon(
            Icons.route_outlined,
            size: 18,
            color: AppColors.textMid,
          ),
          title: Text(
            'تلاش‌های دروازه هوش مصنوعی',
            style: Theme.of(context).textTheme.titleSmall?.copyWith(fontSize: 12),
          ),
          subtitle: Text(
            '${faDigits(attempts.length)} تلاش ثبت شده است؛ برای دیدن جزئیات باز کنید',
            style: Theme.of(context).textTheme.labelSmall?.copyWith(
              color: AppColors.textLow,
              fontSize: 10.5,
            ),
          ),
          children: [
            for (var i = 0; i < attempts.length; i++)
              Container(
                key: Key('scan-attempt-$i'),
                margin: const EdgeInsets.only(bottom: 6),
                padding: const EdgeInsets.symmetric(
                  horizontal: 10,
                  vertical: 8,
                ),
                decoration: BoxDecoration(
                  color: AppColors.navy900.withValues(alpha: 0.55),
                  borderRadius: BorderRadius.circular(11),
                  border: Border.all(color: AppColors.border),
                ),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      children: [
                        Expanded(
                          child: Text(
                            (attempts[i]['model'] ?? '—').toString(),
                            textDirection: TextDirection.ltr,
                            textAlign: TextAlign.right,
                            style: Theme.of(context).textTheme.labelSmall
                                ?.copyWith(
                                  color: AppColors.silverBright,
                                  fontSize: 10.8,
                                  fontWeight: FontWeight.w700,
                                ),
                          ),
                        ),
                        const SizedBox(width: 6),
                        StatusBadge(
                          label: _attemptStatusLabel(
                            (attempts[i]['status'] ?? '').toString(),
                          ),
                          tone:
                              (attempts[i]['status'] ?? '').toString() == 'ok'
                              ? BadgeTone.success
                              : BadgeTone.warning,
                        ),
                      ],
                    ),
                    const SizedBox(height: 4),
                    Text(
                      [
                        if (attempts[i]['http_status'] != null)
                          'HTTP ${attempts[i]['http_status']}',
                        if (attempts[i]['latency_ms'] != null)
                          '${faDigits(attempts[i]['latency_ms'])} میلی‌ثانیه',
                        if ((attempts[i]['error'] ?? '').toString().isNotEmpty)
                          'کد خطا: ${attempts[i]['error']}',
                        if (attempts[i]['length_retry'] == true)
                          'تلاش مجدد با بودجه بیشتر',
                      ].join(' • '),
                      style: Theme.of(context).textTheme.labelSmall?.copyWith(
                        color: AppColors.textMid,
                        fontSize: 10.5,
                        height: 1.6,
                      ),
                    ),
                  ],
                ),
              ),
          ],
        ),
      ),
    );
  }
}

class ScanCompareCard extends StatelessWidget {
  const ScanCompareCard({
    super.key,
    required this.diff,
    this.title = 'مقایسه با تلاش قبلی',
    this.subtitle =
        'نتیجه تلاش قبلی با نتیجه فعلی مقایسه شده است؛ نتیجه قبلی در تاریخچه حفظ می‌شود و چیزی به‌صورت خودکار جایگزین یا ذخیره نمی‌شود.',
    this.beforeLabel = 'قبلی',
    this.afterLabel = 'جدید',
    this.cardKey,
  });

  final ScanDiffSummary diff;
  final String title;
  final String subtitle;
  final String beforeLabel;
  final String afterLabel;
  final Key? cardKey;

  @override
  Widget build(BuildContext context) {
    final fields = diff.fields;
    final shown = fields.take(8).toList(growable: false);
    return GlassCard(
      key: cardKey,
      padding: const EdgeInsets.all(13),
      radius: 18,
      borderColor: AppColors.cyan.withValues(alpha: 0.32),
      gradient: LinearGradient(
        begin: Alignment.topRight,
        end: Alignment.bottomLeft,
        colors: [
          AppColors.cyan.withValues(alpha: 0.08),
          AppColors.surface.withValues(alpha: 0.9),
        ],
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              const Icon(
                Icons.compare_arrows_rounded,
                size: 18,
                color: AppColors.cyan,
              ),
              const SizedBox(width: 6),
              Expanded(
                child: Text(
                  title,
                  style: Theme.of(
                    context,
                  ).textTheme.titleSmall?.copyWith(fontSize: 12.5),
                ),
              ),
            ],
          ),
          const SizedBox(height: 4),
          Text(
            subtitle,
            style: Theme.of(context).textTheme.labelSmall?.copyWith(
              color: AppColors.textMid,
              fontSize: 10.5,
              height: 1.65,
            ),
          ),
          if ((diff.beforeModel ?? '').trim().isNotEmpty ||
              (diff.afterModel ?? '').trim().isNotEmpty) ...[
            const SizedBox(height: 6),
            Text(
              '$beforeLabel: ${(diff.beforeModel ?? '—').trim()}  •  $afterLabel: ${(diff.afterModel ?? '—').trim()}',
              textDirection: TextDirection.rtl,
              style: Theme.of(context).textTheme.labelSmall?.copyWith(
                color: AppColors.blue200,
                fontSize: 10.5,
                height: 1.6,
              ),
            ),
          ],
          const SizedBox(height: 8),
          Wrap(
            spacing: 6,
            runSpacing: 6,
            children: [
              StatusBadge(
                key: const Key('scan-compare-items'),
                label:
                    'اقلام: ${faDigits(diff.beforeItemCount)} ← ${faDigits(diff.afterItemCount)}',
                tone: diff.itemCountChanged ? BadgeTone.info : BadgeTone.neutral,
              ),
              StatusBadge(
                key: const Key('scan-compare-total'),
                label:
                    'جمع سند: ${diff.beforeTotal == null ? 'ثبت نشده' : '${formatNumber(diff.beforeTotal)} تومان'} ← ${diff.afterTotal == null ? 'ثبت نشده' : '${formatNumber(diff.afterTotal)} تومان'}',
                tone: diff.totalChanged ? BadgeTone.warning : BadgeTone.neutral,
              ),
              StatusBadge(
                key: const Key('scan-compare-confidence'),
                label:
                    'اطمینان: ${faDigits((diff.beforeConfidence.clamp(0.0, 1.0) * 100).round())}٪ ← ${faDigits((diff.afterConfidence.clamp(0.0, 1.0) * 100).round())}٪',
                tone: diff.confidenceChanged
                    ? (diff.afterConfidence >= diff.beforeConfidence
                          ? BadgeTone.success
                          : BadgeTone.warning)
                    : BadgeTone.neutral,
              ),
              StatusBadge(
                key: const Key('scan-compare-review'),
                label:
                    'بازبینی: ${faDigits(diff.beforeReviewCount)} ← ${faDigits(diff.afterReviewCount)}',
                tone: BadgeTone.neutral,
              ),
            ],
          ),
          const SizedBox(height: 8),
          if (shown.isEmpty)
            Text(
              diff.hasAnyChange
                  ? 'تفاوتی در شرح، تعداد، قیمت یا جمع ردیف‌های هم‌ردیف پیدا نشد؛ تفاوت‌ها فقط در خلاصه بالا است.'
                  : 'تفاوت معناداری بین دو تلاش پیدا نشد.',
              key: const Key('scan-compare-no-diff'),
              style: Theme.of(
                context,
              ).textTheme.bodySmall?.copyWith(fontSize: 10.8, height: 1.65),
            )
          else
            for (var i = 0; i < shown.length; i++)
              Padding(
                key: Key('scan-compare-diff-$i'),
                padding: const EdgeInsets.only(bottom: 5),
                child: Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    const Padding(
                      padding: EdgeInsets.only(top: 5),
                      child: Icon(
                        Icons.circle,
                        size: 4,
                        color: AppColors.cyan,
                      ),
                    ),
                    const SizedBox(width: 7),
                    Expanded(
                      child: Text(
                        '${shown[i].rowLabel} • ${shown[i].label}: $beforeLabel «${shown[i].before}» ← $afterLabel «${shown[i].after}»',
                        style: Theme.of(context).textTheme.bodySmall?.copyWith(
                          fontSize: 10.6,
                          height: 1.65,
                        ),
                      ),
                    ),
                  ],
                ),
              ),
          if (fields.length > shown.length) ...[
            const SizedBox(height: 2),
            Text(
              'و ${faDigits(fields.length - shown.length)} تفاوت دیگر در اقلام.',
              style: Theme.of(context).textTheme.labelSmall?.copyWith(
                color: AppColors.textMid,
                fontSize: 10.5,
              ),
            ),
          ],
        ],
      ),
    );
  }
}
