// V4 scan history: per-user list + detail of persisted scan attempts.
//
// The store owns persistence (JSON + copied images under the app support
// directory, scoped by user). This screen only reads it, shows the recorded
// data honestly (including errors/raw model output/user edits) and offers
// explicit delete + rescan of stored inputs. Rescanning never deletes or
// mutates the previous entry.
import 'dart:convert';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/providers.dart';
import '../../core/services/invoice_parser.dart';
import '../../core/services/scan_history_store.dart';
import '../../core/theme/app_colors.dart';
import '../../core/utils/formatters.dart';
import '../../widgets/common.dart';
import 'scan_processing_screen.dart';
import 'scan_review_widgets.dart';
import 'scan_ui_utils.dart';

class ScanHistoryScreen extends ConsumerStatefulWidget {
  const ScanHistoryScreen({super.key});

  @override
  ConsumerState<ScanHistoryScreen> createState() => _ScanHistoryScreenState();
}

class _ScanHistoryScreenState extends ConsumerState<ScanHistoryScreen> {
  List<ScanHistoryEntry>? _entries;
  List<String> _loadWarnings = const [];
  String? _error;
  bool _loading = true;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) => _load());
  }

  Future<void> _load() async {
    if (!mounted) return;
    setState(() {
      _loading = true;
      _error = null;
    });
    try {
      final store = ref.read(scanHistoryStoreProvider);
      final entries = await store.list();
      final sorted = [...entries]
        ..sort((a, b) => b.createdAt.compareTo(a.createdAt));
      if (!mounted) return;
      setState(() {
        _entries = sorted;
        _loadWarnings = store.lastLoadWarnings;
        _loading = false;
      });
    } catch (_) {
      if (!mounted) return;
      setState(() {
        _loading = false;
        _error =
            'خواندن تاریخچه اسکن ممکن نشد. ممکن است حافظه دستگاه در دسترس نباشد؛ دوباره تلاش کنید.';
      });
    }
  }

  Future<void> _openDetail(
    List<ScanHistoryEntry> entries,
    int index,
  ) async {
    final entry = entries[index];
    ScanHistoryEntry? previous;
    if (index + 1 < entries.length &&
        entries[index + 1].source == entry.source) {
      previous = entries[index + 1];
    }
    await Navigator.of(context).push<bool>(
      MaterialPageRoute<bool>(
        builder: (_) =>
            ScanHistoryDetailScreen(entry: entry, previousEntry: previous),
      ),
    );
    if (mounted) await _load();
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      key: const Key('scan-history-screen'),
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
        title: const Text(
          'تاریخچه اسکن',
          style: TextStyle(
            fontFamily: 'Vazirmatn',
            fontSize: 16,
            fontWeight: FontWeight.w700,
          ),
        ),
        actions: [
          IconButton(
            key: const Key('history-refresh'),
            tooltip: 'به‌روزرسانی تاریخچه',
            onPressed: _loading ? null : _load,
            icon: const Icon(
              Icons.refresh_rounded,
              color: AppColors.silverBright,
            ),
          ),
        ],
      ),
      body: AppBackground(child: _buildBody(context)),
    );
  }

  Widget _buildBody(BuildContext context) {
    if (_loading) {
      return const Center(
        child: CircularProgressIndicator(color: AppColors.blue300),
      );
    }
    if (_error != null) {
      return ListView(
        padding: const EdgeInsets.all(20),
        children: [
          const SizedBox(height: 30),
          InlineError(
            key: const Key('history-error'),
            message: _error!,
            onRetry: _load,
          ),
          const SizedBox(height: 12),
          SoftButton(
            key: const Key('history-retry'),
            label: 'تلاش دوباره',
            icon: Icons.refresh_rounded,
            onPressed: _load,
          ),
        ],
      );
    }
    final entries = _entries ?? const <ScanHistoryEntry>[];
    if (entries.isEmpty) {
      return ListView(
        padding: const EdgeInsets.all(20),
        children: [
          const SizedBox(height: 30),
          GlassCard(
            key: const Key('scan-history-empty'),
            padding: const EdgeInsets.symmetric(vertical: 10),
            child: EmptyState(
              icon: Icons.history_rounded,
              title: 'هنوز تاریخی ثبت نشده است',
              message:
                  'هر بار که سندی را اسکن کنید، نتیجه، تصاویر، مدل استفاده‌شده و هشدارها در اینجا نگه داشته می‌شود تا بعداً مقایسه یا دوباره اسکن کنید.',
              actionLabel: 'بازگشت',
              onAction: () => Navigator.of(context).maybePop(),
              compact: true,
            ),
          ),
        ],
      );
    }
    return ListView(
      key: const Key('scan-history-list'),
      padding: const EdgeInsets.fromLTRB(16, 6, 16, 22),
      children: [
        SectionTitle(
          title: 'اسکن‌های شما',
          subtitle:
              '${faDigits(entries.length)} مورد ثبت شده است؛ جدیدترین مورد در بالا. حذف فقط با تأیید شما انجام می‌شود و اسکن دوباره مورد قبلی را پاک نمی‌کند.',
        ),
        if (_loadWarnings.isNotEmpty) ...[
          InfoBanner(
            message:
                'برخی فایل‌های تاریخچه قابل خواندن نبودند و نادیده گرفته شدند؛ سایر موارد سالم نمایش داده می‌شوند.',
            icon: Icons.warning_amber_rounded,
            color: AppColors.warning,
          ),
          const SizedBox(height: 10),
        ],
        for (final entry in entries)
          Padding(
            padding: const EdgeInsets.only(bottom: 8),
            child: _HistoryCard(
              entry: entry,
              onTap: () => _openDetail(entries, entries.indexOf(entry)),
            ),
          ),
      ],
    );
  }
}

(Color, BadgeTone, IconData) _statusVisual(String status) {
  return switch (status) {
    'completed' => (
      AppColors.success,
      BadgeTone.success,
      Icons.check_circle_outline_rounded,
    ),
    'partial' => (
      AppColors.warning,
      BadgeTone.warning,
      Icons.warning_amber_rounded,
    ),
    'failed' => (
      AppColors.danger,
      BadgeTone.danger,
      Icons.error_outline_rounded,
    ),
    'cancelled' => (
      AppColors.textMid,
      BadgeTone.neutral,
      Icons.cancel_outlined,
    ),
    _ => (AppColors.textMid, BadgeTone.neutral, Icons.help_outline_rounded),
  };
}

class _HistoryCard extends StatelessWidget {
  const _HistoryCard({required this.entry, required this.onTap});

  final ScanHistoryEntry entry;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final (color, tone, icon) = _statusVisual(entry.status);
    final model = (entry.usedModel ?? entry.requestedModel ?? '').trim();
    final fallback =
        entry.fallbackUsed ||
        ((entry.requestedModel ?? '').trim().isNotEmpty &&
            (entry.usedModel ?? '').trim().isNotEmpty &&
            entry.requestedModel != entry.usedModel);
    final warnings = entry.warnings
        .map((w) => w.trim())
        .where((w) => w.isNotEmpty)
        .toList(growable: false);
    final error = (entry.error ?? '').trim();
    return GlassCard(
      key: Key('history-entry-${entry.id}'),
      onTap: onTap,
      padding: const EdgeInsets.all(12),
      radius: 17,
      borderColor: color.withValues(alpha: 0.28),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Container(
            width: 40,
            height: 40,
            decoration: BoxDecoration(
              shape: BoxShape.circle,
              color: color.withValues(alpha: 0.1),
              border: Border.all(color: color.withValues(alpha: 0.32)),
            ),
            child: Icon(icon, size: 20, color: color),
          ),
          const SizedBox(width: 9),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    Expanded(
                      child: Text(
                        'اسکن ${scanSourceLabel(entry.source)}',
                        style: Theme.of(context).textTheme.titleSmall?.copyWith(
                          fontSize: 12.6,
                        ),
                      ),
                    ),
                    StatusBadge(
                      label: scanStatusLabel(entry.status),
                      tone: tone,
                      icon: icon,
                    ),
                  ],
                ),
                const SizedBox(height: 3),
                Text(
                  [
                    scanFormatTime(entry.createdAt),
                    if (model.isNotEmpty) 'مدل: $model',
                    if (fallback) 'جایگزین',
                  ].join(' • '),
                  style: Theme.of(context).textTheme.labelSmall?.copyWith(
                    color: AppColors.textMid,
                    fontSize: 10.5,
                    height: 1.6,
                  ),
                ),
                const SizedBox(height: 4),
                Wrap(
                  spacing: 5,
                  runSpacing: 5,
                  children: [
                    StatusBadge(
                      label: '${faDigits(entry.itemCount)} قلم',
                      tone: BadgeTone.neutral,
                      icon: Icons.format_list_numbered_rounded,
                    ),
                    StatusBadge(
                      label:
                          'اطمینان ${faDigits((entry.confidence.clamp(0.0, 1.0) * 100).round())}٪',
                      tone: BadgeTone.neutral,
                    ),
                    if (entry.needsReview)
                      const StatusBadge(
                        label: 'نیازمند بازبینی',
                        tone: BadgeTone.warning,
                        icon: Icons.flag_outlined,
                      ),
                    if (warnings.isNotEmpty)
                      StatusBadge(
                        label: '${faDigits(warnings.length)} هشدار',
                        tone: BadgeTone.warning,
                        icon: Icons.warning_amber_rounded,
                      ),
                    if (entry.userEdits.isNotEmpty)
                      StatusBadge(
                        label:
                            '${faDigits(entry.userEdits.length)} ویرایش کاربر',
                        tone: BadgeTone.info,
                        icon: Icons.edit_outlined,
                      ),
                  ],
                ),
                if (error.isNotEmpty) ...[
                  const SizedBox(height: 5),
                  Text(
                    'خطا: $error',
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                    style: Theme.of(context).textTheme.labelSmall?.copyWith(
                      color: AppColors.danger,
                      fontSize: 10.5,
                      height: 1.6,
                    ),
                  ),
                ] else if (warnings.isNotEmpty) ...[
                  const SizedBox(height: 5),
                  Text(
                    warnings.first,
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                    style: Theme.of(context).textTheme.labelSmall?.copyWith(
                      color: AppColors.textMid,
                      fontSize: 10.5,
                      height: 1.6,
                    ),
                  ),
                ],
              ],
            ),
          ),
          const SizedBox(width: 4),
          const Padding(
            padding: EdgeInsets.only(top: 8),
            child: Icon(
              Icons.arrow_back_rounded,
              size: 18,
              color: AppColors.textLow,
            ),
          ),
        ],
      ),
    );
  }
}

// ---------------------------------------------------------------------------
// Detail
// ---------------------------------------------------------------------------

class ScanHistoryDetailScreen extends ConsumerStatefulWidget {
  const ScanHistoryDetailScreen({
    super.key,
    required this.entry,
    this.previousEntry,
  });

  final ScanHistoryEntry entry;
  final ScanHistoryEntry? previousEntry;

  @override
  ConsumerState<ScanHistoryDetailScreen> createState() =>
      _ScanHistoryDetailScreenState();
}

class _ScanHistoryDetailScreenState
    extends ConsumerState<ScanHistoryDetailScreen> {
  late ScanHistoryEntry _entry;
  bool _deleting = false;
  bool _rescanning = false;

  @override
  void initState() {
    super.initState();
    _entry = widget.entry;
  }

  ExtractionResult? _resultOf(ScanHistoryEntry entry) {
    try {
      return entry.result;
    } catch (_) {
      return null;
    }
  }

  List<String> _availableRescanInputs() {
    return _entry.rescanInputPaths
        .where((path) => path.trim().isNotEmpty && File(path).existsSync())
        .toList(growable: false);
  }

  Future<void> _delete() async {
    if (_deleting) return;
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        key: const Key('history-delete-dialog'),
        title: const Text('حذف این مورد از تاریخچه؟'),
        content: Text(
          'این مورد و تصاویر کپی‌شده آن برای همیشه حذف می‌شود و قابل بازگشت نیست. فایل‌های اصلی گالری یا دوربین شما حذف نمی‌شوند. پیش‌فاکتورهای ذخیره‌شده نیز دست‌نخورده می‌مانند.',
          style: Theme.of(context).textTheme.bodyMedium?.copyWith(height: 1.8),
        ),
        actionsPadding: const EdgeInsets.fromLTRB(16, 0, 16, 14),
        actions: [
          TextButton(
            key: const Key('history-delete-cancel'),
            onPressed: () => Navigator.of(context).pop(false),
            child: const Text(
              'انصراف',
              style: TextStyle(color: AppColors.textMid),
            ),
          ),
          FilledButton(
            key: const Key('history-delete-confirm'),
            onPressed: () => Navigator.of(context).pop(true),
            style: FilledButton.styleFrom(
              minimumSize: const Size(92, 44),
              backgroundColor: AppColors.danger,
              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(12),
              ),
            ),
            child: const Text('حذف'),
          ),
        ],
      ),
    );
    if (confirmed != true || !mounted) return;
    setState(() => _deleting = true);
    try {
      final deleted = await ref
          .read(scanHistoryStoreProvider)
          .delete(_entry.id);
      if (!mounted) return;
      if (deleted) {
        Navigator.of(context).pop(true);
        return;
      }
      setState(() => _deleting = false);
      showAppSnack(
        context,
        'این مورد پیدا نشد یا قبلاً حذف شده است.',
        error: true,
      );
    } catch (_) {
      if (!mounted) return;
      setState(() => _deleting = false);
      showAppSnack(
        context,
        'حذف از تاریخچه ممکن نشد؛ دوباره تلاش کنید.',
        error: true,
      );
    }
  }

  Future<void> _rescan() async {
    if (_rescanning) return;
    final inputs = _availableRescanInputs();
    if (inputs.isEmpty) {
      showAppSnack(
        context,
        'فایل ورودی این اسکن در دسترس نیست؛ نمی‌توان آن را دوباره اسکن کرد.',
        error: true,
      );
      return;
    }
    setState(() => _rescanning = true);
    await Navigator.of(context).push<void>(
      MaterialPageRoute<void>(
        builder: (_) => ScanProcessingScreen(
          paths: inputs,
          source: _entry.source,
          model: _entry.requestedModel ?? _entry.usedModel,
        ),
      ),
    );
    if (!mounted) return;
    // Reload the entry from the store: a rescan never deletes or mutates the
    // previous attempt, but it may have added a newer entry to the history.
    try {
      final reloaded = await ref
          .read(scanHistoryStoreProvider)
          .get(_entry.id);
      if (mounted) {
        setState(() {
          _rescanning = false;
          if (reloaded != null) _entry = reloaded;
        });
      }
    } catch (_) {
      if (mounted) setState(() => _rescanning = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final entry = _entry;
    final result = _resultOf(entry);
    final inputs = _availableRescanInputs();
    return Scaffold(
      key: const Key('scan-history-detail'),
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
        title: const Text(
          'جزئیات اسکن',
          style: TextStyle(
            fontFamily: 'Vazirmatn',
            fontSize: 16,
            fontWeight: FontWeight.w700,
          ),
        ),
        actions: [
          IconButton(
            key: const Key('history-detail-delete'),
            tooltip: 'حذف از تاریخچه',
            onPressed: _deleting ? null : _delete,
            icon: const Icon(
              Icons.delete_outline_rounded,
              color: AppColors.silverBright,
            ),
          ),
        ],
      ),
      body: AppBackground(
        child: ListView(
          key: const Key('history-detail-list'),
          padding: const EdgeInsets.fromLTRB(16, 6, 16, 22),
          children: [
            _DetailHero(entry: entry),
            if ((entry.error ?? '').trim().isNotEmpty) ...[
              const SizedBox(height: 10),
              GlassCard(
                key: const Key('history-error'),
                padding: const EdgeInsets.all(13),
                radius: 18,
                borderColor: AppColors.danger.withValues(alpha: 0.35),
                color: AppColors.danger.withValues(alpha: 0.06),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    Row(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        const Icon(
                          Icons.error_outline_rounded,
                          size: 18,
                          color: AppColors.danger,
                        ),
                        const SizedBox(width: 7),
                        Expanded(
                          child: Text(
                            'خطای این اسکن',
                            style: Theme.of(context).textTheme.titleSmall
                                ?.copyWith(fontSize: 12),
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 5),
                    Text(
                      entry.error!.trim(),
                      style: Theme.of(context).textTheme.bodySmall?.copyWith(
                        fontSize: 10.8,
                        height: 1.7,
                      ),
                    ),
                    if ((entry.errorCode ?? '').trim().isNotEmpty) ...[
                      const SizedBox(height: 4),
                      Text(
                        'کد خطا: ${entry.errorCode}',
                        textDirection: TextDirection.ltr,
                        textAlign: TextAlign.right,
                        style: Theme.of(context).textTheme.labelSmall?.copyWith(
                          color: AppColors.textLow,
                          fontSize: 10.5,
                        ),
                      ),
                    ],
                  ],
                ),
              ),
            ],
            if (entry.warnings.any((warning) => warning.trim().isNotEmpty)) ...[
              const SizedBox(height: 10),
              ScanWarningsCard(warnings: entry.warnings),
            ],
            if (_buildCompareCard(entry, result) case final compare?) ...[
              const SizedBox(height: 10),
              compare,
            ],
            const SizedBox(height: 12),
            SectionTitle(
              title: 'تصاویر سند',
              subtitle:
                  'تصویر اصلی و نسخه پردازش‌شده برای مدل؛ در صورت نبود فایل، به‌جای تصویر پیام نمایش داده می‌شود.',
            ),
            ScanImagesCard(
              key: const Key('history-images'),
              originalPaths: entry.originalImagePaths,
              processedPaths: entry.processedImagePaths,
              source: entry.source,
              pageCount: entry.pageCount,
            ),
            const SizedBox(height: 12),
            ScanVerificationCard(
              status:
                  (entry.verification['status'] ?? result?.verificationStatus)
                      ?.toString(),
              model:
                  (entry.verification['model'] ?? result?.verificationModel)
                      ?.toString(),
              mismatches: _verificationMismatches(entry, result),
            ),
            const SizedBox(height: 10),
            ScanGatewayAttemptsCard(
              attempts: scanGatewayAttempts(entry.gateway),
            ),
            const SizedBox(height: 12),
            SectionTitle(
              title: 'اقلام و جمع‌های نرمال‌شده',
              subtitle: result == null
                  ? 'نتیجه نرمال‌شده برای این مورد قابل خواندن نیست.'
                  : 'این مقادیر همان خروجی ماندگارشده پس از تطبیق با کاتالوگ است؛ ویرایش‌های بعدی کاربر جداگانه در پایین ثبت می‌شوند.',
            ),
            if (result == null)
              GlassCard(
                key: const Key('history-result-unavailable'),
                padding: const EdgeInsets.all(13),
                radius: 16,
                child: Text(
                  'نتیجه نرمال‌شده این اسکن قابل خواندن نیست؛ خروجی خام مدل و تصاویر همچنان برای بررسی در دسترس‌اند.',
                  style: Theme.of(context).textTheme.bodySmall?.copyWith(
                    fontSize: 10.8,
                    height: 1.7,
                  ),
                ),
              )
            else ...[
              if (_documentInfoRows(result).isNotEmpty) ...[
                _DocumentInfoCard(rows: _documentInfoRows(result)),
                const SizedBox(height: 8),
              ],
              if (result.items.isEmpty)
                GlassCard(
                  key: const Key('history-no-items'),
                  padding: const EdgeInsets.all(13),
                  radius: 16,
                  child: Text(
                    'قلمی در این اسکن استخراج نشده است؛ متن خام و خروجی مدل را بررسی کنید.',
                    style: Theme.of(context).textTheme.bodySmall?.copyWith(
                      fontSize: 10.8,
                      height: 1.7,
                    ),
                  ),
                )
              else
                for (var i = 0; i < result.items.length; i++)
                  Padding(
                    padding: const EdgeInsets.only(bottom: 8),
                    child: ScanItemTile(
                      cardKey: Key('history-item-$i'),
                      index: i,
                      item: result.items[i],
                      onTap: () => showScanItemDetailSheet(
                        context,
                        index: i,
                        item: result.items[i],
                        originalPaths: entry.originalImagePaths,
                        processedPaths: entry.processedImagePaths,
                      ),
                    ),
                  ),
              const SizedBox(height: 2),
              _HistoryTotals(result: result),
            ],
            const SizedBox(height: 12),
            SectionTitle(
              title: 'ویرایش‌های کاربر',
              subtitle:
                  'هر بار که پیش‌نویس یا پیش‌فاکتور ساخته‌شده از این اسکن ذخیره شود، یک نسخه از ویرایش کاربر در اینجا ثبت می‌شود؛ نتیجه اصلی مدل تغییر نمی‌کند.',
            ),
            if (entry.userEdits.isEmpty)
              GlassCard(
                key: const Key('history-user-edits-empty'),
                padding: const EdgeInsets.all(13),
                radius: 16,
                child: Text(
                  'هنوز ویرایش کاربری برای این مورد ثبت نشده است.',
                  style: Theme.of(context).textTheme.bodySmall?.copyWith(
                    fontSize: 10.8,
                    height: 1.7,
                  ),
                ),
              )
            else
              for (var i = 0; i < entry.userEdits.length; i++)
                Padding(
                  padding: const EdgeInsets.only(bottom: 7),
                  child: _UserEditCard(
                    key: Key('history-user-edit-$i'),
                    index: i,
                    edit: entry.userEdits[i],
                  ),
                ),
            const SizedBox(height: 12),
            _RawOutputCard(
              title: 'خروجی خام مدل (JSON)',
              subtitle: 'برای بررسی و عیب‌یابی؛ متن ساده است و به‌صورت HTML تفسیر نمی‌شود.',
              value: entry.rawOutput,
              truncated: entry.rawOutputTruncated,
              emptyMessage: 'خروجی خامی از مدل برای این مورد ثبت نشده است.',
              toggleKey: const Key('history-raw-output-toggle'),
              valueKey: const Key('history-raw-output'),
            ),
            const SizedBox(height: 9),
            _RawOutputCard(
              title: 'متن خام استخراج‌شده (OCR / PDF)',
              subtitle: 'متن خامی که پیش از تحلیل مدل استخراج شده است؛ ممکن است خطا داشته باشد.',
              value: entry.rawText,
              truncated: false,
              emptyMessage: 'متن خامی برای این مورد ثبت نشده است.',
              toggleKey: const Key('history-raw-text-toggle'),
              valueKey: const Key('history-raw-text'),
            ),
            if (!entry.rawOutputTruncated && entry.rawOutput.length >= 32000) ...[
              const SizedBox(height: 6),
              Text(
                'نکته: خروجی خام برای هر مورد حداکثر تا ۳۲ کیلوبایت نگه داشته می‌شود.',
                style: Theme.of(context).textTheme.labelSmall?.copyWith(
                  color: AppColors.textLow,
                  fontSize: 10.5,
                  height: 1.6,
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
          child: inputs.isEmpty
              ? Row(
                  children: [
                    Expanded(
                      child: SoftButton(
                        label: 'بازگشت',
                        icon: Icons.arrow_forward_rounded,
                        height: 46,
                        onPressed: () => Navigator.of(context).maybePop(),
                      ),
                    ),
                    const SizedBox(width: 9),
                    Expanded(
                      flex: 2,
                      child: InfoBanner(
                        key: const Key('history-rescan-unavailable'),
                        message:
                            'فایل ورودی برای اسکن دوباره در دسترس نیست.',
                        icon: Icons.info_outline_rounded,
                        color: AppColors.info,
                      ),
                    ),
                  ],
                )
              : Row(
                  children: [
                    Expanded(
                      child: SoftButton(
                        label: 'بازگشت',
                        icon: Icons.arrow_forward_rounded,
                        height: 46,
                        onPressed: () => Navigator.of(context).maybePop(),
                      ),
                    ),
                    const SizedBox(width: 9),
                    Expanded(
                      flex: 2,
                      child: GradientButton(
                        key: const Key('history-rescan'),
                        label: _rescanning
                            ? 'در حال آماده‌سازی اسکن دوباره…'
                            : 'اسکن دوباره با همین ورودی',
                        icon: Icons.refresh_rounded,
                        height: 46,
                        loading: _rescanning,
                        onPressed: _rescanning ? null : _rescan,
                      ),
                    ),
                  ],
                ),
        ),
      ),
    );
  }

  Widget? _buildCompareCard(
    ScanHistoryEntry entry,
    ExtractionResult? result,
  ) {
    final previous = widget.previousEntry;
    if (previous == null || result == null) return null;
    final previousResult = _resultOf(previous);
    if (previousResult == null) return null;
    final diff = buildScanDiff(
      before: previousResult,
      after: result,
      beforeModel: previous.usedModel ?? previous.requestedModel,
      afterModel: entry.usedModel ?? entry.requestedModel,
    );
    return ScanCompareCard(
      cardKey: const Key('history-compare-card'),
      diff: diff,
      title: 'مقایسه با مورد قبلی (${scanSourceLabel(entry.source)})',
      subtitle:
          'این مورد با اسکن قبلیِ هم‌منبع مقایسه شده است؛ هر دو مورد در تاریخچه حفظ می‌شوند.',
      beforeLabel: 'قبلی',
      afterLabel: 'این مورد',
    );
  }

  List<Map<String, dynamic>> _verificationMismatches(
    ScanHistoryEntry entry,
    ExtractionResult? result,
  ) {
    final raw = entry.verification['mismatches'];
    if (raw is List) {
      final parsed = raw
          .whereType<Map>()
          .map((item) => Map<String, dynamic>.from(item))
          .toList(growable: false);
      if (parsed.isNotEmpty) return parsed;
    }
    return result?.verificationMismatches ?? const [];
  }

  List<(String, String)> _documentInfoRows(ExtractionResult result) {
    final rows = <(String, String)>[];
    if (result.sellerName.trim().isNotEmpty) {
      rows.add(('فروشنده', result.sellerName.trim()));
    }
    if (result.customer.name.trim().isNotEmpty) {
      rows.add(('خریدار', result.customer.name.trim()));
    }
    if (result.invoiceNumber.trim().isNotEmpty) {
      rows.add(('شماره سند', result.invoiceNumber.trim()));
    }
    if ((result.documentDate ?? '').trim().isNotEmpty) {
      rows.add(('تاریخ سند', result.documentDate!.trim()));
    }
    if (result.currency.trim().isNotEmpty) {
      rows.add(('واحد پول', result.currency.trim()));
    }
    if (result.totalPages > 0) {
      rows.add(('تعداد صفحات', faDigits(result.totalPages)));
    }
    return rows;
  }
}

class _DetailHero extends StatelessWidget {
  const _DetailHero({required this.entry});
  final ScanHistoryEntry entry;

  @override
  Widget build(BuildContext context) {
    final (color, tone, icon) = _statusVisual(entry.status);
    final requested = (entry.requestedModel ?? '').trim();
    final used = (entry.usedModel ?? '').trim();
    final fallback =
        entry.fallbackUsed ||
        (requested.isNotEmpty && used.isNotEmpty && requested != used);
    final percent = (entry.confidence.clamp(0.0, 1.0) * 100).round();
    return GlassCard(
      key: const Key('history-detail-hero'),
      padding: const EdgeInsets.all(15),
      radius: 20,
      borderColor: color.withValues(alpha: 0.34),
      gradient: LinearGradient(
        begin: Alignment.topRight,
        end: Alignment.bottomLeft,
        colors: [
          color.withValues(alpha: 0.12),
          AppColors.surface.withValues(alpha: 0.9),
        ],
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              Container(
                width: 46,
                height: 46,
                decoration: BoxDecoration(
                  shape: BoxShape.circle,
                  color: color.withValues(alpha: 0.12),
                  border: Border.all(color: color.withValues(alpha: 0.35)),
                ),
                child: Icon(icon, color: color, size: 23),
              ),
              const SizedBox(width: 10),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      'اسکن ${scanSourceLabel(entry.source)}',
                      style: Theme.of(context).textTheme.titleMedium
                          ?.copyWith(fontSize: 14.5),
                    ),
                    const SizedBox(height: 3),
                    Text(
                      scanFormatTime(entry.createdAt),
                      style: Theme.of(context).textTheme.bodySmall?.copyWith(
                        fontSize: 10.8,
                        color: AppColors.textMid,
                      ),
                    ),
                  ],
                ),
              ),
              StatusBadge(
                label: scanStatusLabel(entry.status),
                tone: tone,
                icon: icon,
              ),
            ],
          ),
          const SizedBox(height: 11),
          Wrap(
            spacing: 6,
            runSpacing: 6,
            children: [
              StatusBadge(
                label: '${faDigits(entry.itemCount)} قلم',
                tone: BadgeTone.neutral,
                icon: Icons.format_list_numbered_rounded,
              ),
              StatusBadge(
                label: 'اطمینان ${faDigits(percent)}٪',
                tone: BadgeTone.neutral,
              ),
              if (entry.needsReview)
                const StatusBadge(
                  label: 'نیازمند بازبینی',
                  tone: BadgeTone.warning,
                  icon: Icons.flag_outlined,
                ),
              if (entry.pageCount > 0)
                StatusBadge(
                  label: '${faDigits(entry.pageCount)} صفحه',
                  tone: BadgeTone.neutral,
                  icon: Icons.layers_outlined,
                ),
              StatusBadge(
                label:
                    'زمان پردازش ${faDigits((entry.durationMs / 1000).toStringAsFixed(entry.durationMs < 10000 ? 1 : 0))} ثانیه',
                tone: BadgeTone.neutral,
                icon: Icons.timer_outlined,
              ),
              if (entry.invoiceId != null)
                StatusBadge(
                  label: 'پیش‌فاکتور #${faDigits(entry.invoiceId)}',
                  tone: BadgeTone.info,
                  icon: Icons.receipt_long_outlined,
                ),
            ],
          ),
          const SizedBox(height: 9),
          Text(
            [
              'مدل درخواستی: ${requested.isEmpty ? '—' : requested}',
              'مدل استفاده‌شده: ${used.isEmpty ? '—' : used}',
              if (fallback) 'استفاده از مدل جایگزین',
              if ((entry.provider ?? '').trim().isNotEmpty)
                'ارائه‌دهنده: ${entry.provider!.trim()}',
            ].join(' • '),
            textDirection: TextDirection.rtl,
            style: Theme.of(context).textTheme.labelSmall?.copyWith(
              color: fallback ? AppColors.goldText : AppColors.textMid,
              fontSize: 10.6,
              height: 1.7,
            ),
          ),
          if ((entry.aiUnavailableReason ?? '').trim().isNotEmpty) ...[
            const SizedBox(height: 5),
            Text(
              entry.aiUnavailableReason!.trim(),
              style: Theme.of(context).textTheme.labelSmall?.copyWith(
                color: AppColors.textMid,
                fontSize: 10.6,
                height: 1.7,
              ),
            ),
          ],
        ],
      ),
    );
  }
}

class _DocumentInfoCard extends StatelessWidget {
  const _DocumentInfoCard({required this.rows});
  final List<(String, String)> rows;

  @override
  Widget build(BuildContext context) {
    return GlassCard(
      padding: const EdgeInsets.all(12),
      radius: 16,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          for (var i = 0; i < rows.length; i++)
            Padding(
              padding: EdgeInsets.only(bottom: i == rows.length - 1 ? 0 : 5),
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  SizedBox(
                    width: 86,
                    child: Text(
                      rows[i].$1,
                      style: Theme.of(context).textTheme.labelSmall?.copyWith(
                        color: AppColors.textLow,
                        fontSize: 10.5,
                      ),
                    ),
                  ),
                  const SizedBox(width: 6),
                  Expanded(
                    child: Text(
                      rows[i].$2,
                      style: Theme.of(context).textTheme.bodySmall?.copyWith(
                        fontSize: 10.8,
                        height: 1.6,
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

class _HistoryTotals extends StatelessWidget {
  const _HistoryTotals({required this.result});
  final ExtractionResult result;

  @override
  Widget build(BuildContext context) {
    final totals = scanResultTotals(result);
    Widget row(String label, String value, {bool bold = false}) => Padding(
      padding: const EdgeInsets.symmetric(vertical: 2.5),
      child: Row(
        children: [
          Expanded(
            child: Text(
              label,
              style: Theme.of(context).textTheme.bodySmall?.copyWith(
                fontSize: 11,
                color: bold ? AppColors.silverBright : AppColors.textMid,
                fontWeight: bold ? FontWeight.w700 : FontWeight.w500,
              ),
            ),
          ),
          const SizedBox(width: 8),
          Flexible(
            child: Text(
              value,
              textAlign: TextAlign.left,
              style: Theme.of(context).textTheme.bodySmall?.copyWith(
                fontSize: bold ? 12 : 11,
                color: bold ? AppColors.goldText : AppColors.silver,
                fontWeight: bold ? FontWeight.w800 : FontWeight.w600,
              ),
            ),
          ),
        ],
      ),
    );
    return GlassCard(
      key: const Key('history-totals'),
      padding: const EdgeInsets.all(13),
      radius: 16,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Text(
            'جمع‌های محاسبه‌شده با موتور مالی اپ',
            style: Theme.of(
              context,
            ).textTheme.titleSmall?.copyWith(fontSize: 11.8),
          ),
          const SizedBox(height: 5),
          row('جمع اقلام', '${formatNumber(totals.subtotal)} تومان'),
          if (totals.discountAmount > 0)
            row('تخفیف', '${formatNumber(totals.discountAmount)} تومان'),
          if (totals.shipping > 0)
            row('حمل', '${formatNumber(totals.shipping)} تومان'),
          if (totals.taxAmount > 0)
            row(
              'مالیات (${faDigits(result.taxPercent)}٪)',
              '${formatNumber(totals.taxAmount)} تومان',
            ),
          Divider(height: 12, color: AppColors.border.withValues(alpha: 0.7)),
          row('جمع کل', '${formatNumber(totals.total)} تومان', bold: true),
          if (result.extractedTotal != null) ...[
            const SizedBox(height: 5),
            Text(
              'جمع استخراج‌شده از سند: ${formatNumber(result.extractedTotal)} تومان'
              '${result.extractedTotal != totals.total ? ' — با جمع محاسبه‌شده متفاوت است؛ بازبینی کنید.' : ''}',
              style: Theme.of(context).textTheme.labelSmall?.copyWith(
                color: result.extractedTotal != totals.total
                    ? AppColors.warning
                    : AppColors.textMid,
                fontSize: 10.5,
                height: 1.6,
              ),
            ),
          ],
          if (result.items.any((item) => item.hasRowLevelAdjustments)) ...[
            const SizedBox(height: 5),
            Text(
              'برخی ردیف‌ها تخفیف/مالیات ردیفی دارند که در این جمع اعمال نشده و فقط برای اطلاع ثبت شده است.',
              style: Theme.of(context).textTheme.labelSmall?.copyWith(
                color: AppColors.warning,
                fontSize: 10.5,
                height: 1.6,
              ),
            ),
          ],
        ],
      ),
    );
  }
}

class _UserEditCard extends StatelessWidget {
  const _UserEditCard({super.key, required this.index, required this.edit});
  final int index;
  final Map<String, dynamic> edit;

  @override
  Widget build(BuildContext context) {
    final savedAt = DateTime.tryParse((edit['saved_at'] ?? '').toString());
    final invoiceId = edit['invoice_id'];
    final draft = edit['draft'] is Map
        ? Map<String, dynamic>.from(edit['draft'] as Map)
        : const <String, dynamic>{};
    final items = draft['items'] is List ? draft['items'] as List : const [];
    var sum = 0;
    for (final raw in items) {
      if (raw is! Map) continue;
      final total = raw['total'];
      if (total is num) {
        sum += total.round();
      } else {
        final qty = raw['quantity'];
        final price = raw['unit_price'];
        if (qty is num && price is num) sum += (qty * price).round();
      }
    }
    final status = (draft['status'] ?? '').toString();
    final number = (draft['number'] ?? '').toString().trim();
    return GlassCard(
      padding: const EdgeInsets.all(11),
      radius: 15,
      borderColor: AppColors.info.withValues(alpha: 0.25),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              const Icon(
                Icons.edit_outlined,
                size: 15,
                color: AppColors.info,
              ),
              const SizedBox(width: 6),
              Expanded(
                child: Text(
                  'ویرایش ${faDigits(index + 1)}',
                  style: Theme.of(
                    context,
                  ).textTheme.titleSmall?.copyWith(fontSize: 11.6),
                ),
              ),
              if (savedAt != null)
                Text(
                  scanFormatTime(savedAt),
                  style: Theme.of(context).textTheme.labelSmall?.copyWith(
                    color: AppColors.textMid,
                    fontSize: 10.5,
                  ),
                ),
            ],
          ),
          const SizedBox(height: 4),
          Text(
            [
              '${faDigits(items.length)} قلم',
              'جمع اقلام ${formatNumber(sum)} تومان',
              if (status.isNotEmpty)
                status == 'draft' ? 'پیش‌نویس' : 'صادرشده',
              if (number.isNotEmpty) 'شماره $number',
              if (invoiceId != null) 'پیش‌فاکتور #${faDigits(invoiceId)}',
            ].join(' • '),
            style: Theme.of(context).textTheme.labelSmall?.copyWith(
              color: AppColors.textMid,
              fontSize: 10.5,
              height: 1.6,
            ),
          ),
          if ((edit['note'] ?? '').toString().trim().isNotEmpty) ...[
            const SizedBox(height: 3),
            Text(
              edit['note'].toString().trim(),
              style: Theme.of(context).textTheme.labelSmall?.copyWith(
                color: AppColors.textLow,
                fontSize: 10.5,
                height: 1.6,
              ),
            ),
          ],
        ],
      ),
    );
  }
}

class _RawOutputCard extends StatelessWidget {
  const _RawOutputCard({
    required this.title,
    required this.subtitle,
    required this.value,
    required this.truncated,
    required this.emptyMessage,
    required this.toggleKey,
    required this.valueKey,
  });

  final String title;
  final String subtitle;
  final String value;
  final bool truncated;
  final String emptyMessage;
  final Key toggleKey;
  final Key valueKey;

  @override
  Widget build(BuildContext context) {
    final text = value.trim();
    return GlassCard(
      padding: EdgeInsets.zero,
      radius: 17,
      child: Theme(
        data: Theme.of(context).copyWith(dividerColor: Colors.transparent),
        child: ExpansionTile(
          key: toggleKey,
          tilePadding: const EdgeInsets.symmetric(horizontal: 13),
          childrenPadding: const EdgeInsets.fromLTRB(13, 0, 13, 12),
          iconColor: AppColors.blue300,
          collapsedIconColor: AppColors.textMid,
          leading: const Icon(
            Icons.text_snippet_outlined,
            size: 19,
            color: AppColors.textMid,
          ),
          title: Text(
            title,
            style: Theme.of(
              context,
            ).textTheme.titleSmall?.copyWith(fontSize: 11.8),
          ),
          subtitle: Text(
            truncated
                ? 'خروجی به ۳۲ کیلوبایت محدود شده است؛ متن ناقص است. $subtitle'
                : subtitle,
            style: Theme.of(context).textTheme.labelSmall?.copyWith(
              fontSize: 10.5,
              color: AppColors.textLow,
              height: 1.5,
            ),
          ),
          children: [
            Container(
              width: double.infinity,
              padding: const EdgeInsets.all(10),
              decoration: BoxDecoration(
                color: AppColors.navy900,
                borderRadius: BorderRadius.circular(12),
                border: Border.all(color: AppColors.border),
              ),
              child: SelectableText(
                text.isEmpty ? emptyMessage : text,
                key: valueKey,
                textDirection: TextDirection.rtl,
                style: const TextStyle(
                  fontFamily: 'Vazirmatn',
                  fontSize: 10.5,
                  height: 1.85,
                  color: AppColors.silver,
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

// Keeps `dart:convert` available for callers that want to show a formatted
// raw payload without re-implementing JSON encoding. Never used to render HTML.
String scanPrettyJson(Object? value) {
  try {
    return const JsonEncoder.withIndent('  ').convert(value);
  } catch (_) {
    return value?.toString() ?? '';
  }
}
