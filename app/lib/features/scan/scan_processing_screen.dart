import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/api/api_client.dart';
import '../../core/providers.dart';
import '../../core/services/ocr_service.dart';
import '../../core/services/pdf_import_service.dart';
import '../../core/services/scan_service.dart';
import '../../core/theme/app_colors.dart';
import '../../core/utils/formatters.dart';
import '../../widgets/common.dart';
import '../invoices/invoice_editor_screen.dart';
import '../models/models_screen.dart';
import '../reports/report_issue_sheet.dart';

class ScanProcessingScreen extends ConsumerStatefulWidget {
  const ScanProcessingScreen({
    super.key,
    required this.paths,
    required this.source,
  });

  final List<String> paths;
  final String source; // camera | gallery | pdf

  @override
  ConsumerState<ScanProcessingScreen> createState() =>
      _ScanProcessingScreenState();
}

class _ScanProcessingScreenState extends ConsumerState<ScanProcessingScreen> {
  ScanOutcome? _outcome;
  String? _error;
  bool _ocrMissing = false;
  bool _running = true;
  bool _cancelled = false;
  String _stageMessage = 'آماده‌سازی سند…';
  int _step = 0;
  int _totalSteps = 5;
  bool _telemetryLogged = false;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) => _run());
  }

  @override
  void dispose() {
    _cancelled = true;
    super.dispose();
  }

  Future<void> _run() async {
    if (!mounted) return;
    setState(() {
      _running = true;
      _error = null;
      _ocrMissing = false;
      _outcome = null;
      _stageMessage = 'آماده‌سازی سند…';
      _step = 0;
      _telemetryLogged = false;
    });
    final state = ref.read(appControllerProvider);
    final scan = ref.read(scanServiceProvider);
    final brands = state.brands;
    final catalogs = state.catalogs;
    final selectedBrand = state.selectedBrand;
    final remoteEnabled = state.config.models.remoteAi.enabled;
    void onProgress(ScanProgress progress) {
      if (!mounted || _cancelled) return;
      setState(() {
        _stageMessage = progress.message;
        _step = progress.step;
        _totalSteps = progress.totalSteps;
      });
    }

    try {
      final ScanOutcome outcome;
      if (widget.source == 'pdf') {
        outcome = await scan.processPdf(
          pdfPath: widget.paths.first,
          brands: brands,
          catalogs: catalogs,
          selectedBrandId: selectedBrand,
          remoteAiEnabled: remoteEnabled,
          onProgress: onProgress,
        );
      } else {
        outcome = await scan.processImages(
          imagePaths: widget.paths,
          brands: brands,
          catalogs: catalogs,
          selectedBrandId: selectedBrand,
          source: widget.source,
          remoteAiEnabled: remoteEnabled,
          onProgress: onProgress,
        );
      }
      if (!mounted || _cancelled) return;
      setState(() {
        _outcome = outcome;
        _running = false;
      });
      _logTelemetry(outcome);
    } on OcrException catch (error) {
      if (!mounted || _cancelled) return;
      setState(() {
        _running = false;
        _error = error.message;
        _ocrMissing = error.code == 'ocr_model_missing';
      });
      if (error.code != 'ocr_model_missing') _logFailure(error.message);
    } on PdfImportException catch (error) {
      if (!mounted || _cancelled) return;
      setState(() {
        _running = false;
        _error = error.message;
      });
      _logFailure(error.message);
    } on ApiException catch (error) {
      if (!mounted || _cancelled) return;
      setState(() {
        _running = false;
        _error = error.message;
      });
      _logFailure(error.message);
    } catch (_) {
      if (!mounted || _cancelled) return;
      setState(() {
        _running = false;
        _error = 'پردازش سند ممکن نشد. لطفاً تصویر واضح‌تری انتخاب کنید یا دوباره تلاش کنید.';
      });
      _logFailure('unknown processing error');
    }
  }

  Future<void> _logTelemetry(ScanOutcome outcome) async {
    if (_telemetryLogged) return;
    _telemetryLogged = true;
    final engine = outcome.usedAi
        ? (outcome.aiEngine ?? outcome.ocrEngine)
        : outcome.ocrEngine;
    await ref
        .read(appControllerProvider.notifier)
        .logOcrJob(
          sourceType: widget.source,
          engine: engine.length > 58 ? engine.substring(0, 58) : engine,
          status: outcome.usedAi
              ? 'fallback'
              : outcome.result.items.isEmpty
              ? 'failed'
              : 'success',
          confidence: outcome.result.confidence.clamp(0.0, 1.0),
          durationMs: outcome.durationMs,
          itemsCount: outcome.result.items.length,
          textExcerpt: outcome.rawText,
        );
  }

  void _logFailure(String message) {
    ref
        .read(appControllerProvider.notifier)
        .logOcrJob(
          sourceType: widget.source,
          engine: 'tesseract',
          status: 'failed',
          confidence: 0,
          durationMs: 0,
          error: message,
        );
  }

  Future<void> _openEditor() async {
    final outcome = _outcome;
    if (outcome == null) return;
    final state = ref.read(appControllerProvider);
    final brand =
        brandForSlug(
          state.brands,
          outcome.result.brandId ?? state.selectedBrand,
        ) ??
        state.activeBrand;
    final catalog =
        state.catalogs[brand?.slug ?? state.selectedBrand] ??
        state.activeCatalog;
    final draft = outcome.result.toDraft(
      fallbackBrand: brand,
      priceListVersion: catalog?.version ?? '',
      source: outcome.source,
    );
    await Navigator.of(context).pushReplacement(
      MaterialPageRoute<void>(
        builder: (_) => InvoiceEditorScreen(
          initialDraft: draft,
          extraction: outcome.result,
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final outcome = _outcome;
    final reportData = <String, dynamic>{
      'stage': _running
          ? 'processing'
          : _error != null
          ? 'error'
          : 'review',
      'source': widget.source,
      'error': _error,
      'ocr_engine': outcome?.ocrEngine,
      'ai_engine': outcome?.aiEngine,
      'used_ai': outcome?.usedAi ?? false,
      'raw_text': outcome?.rawText ?? '',
      'warnings': outcome?.warnings ?? const <String>[],
      'items':
          outcome?.result.items.map((item) => item.toJson()).toList() ??
          const <Map<String, dynamic>>[],
      'confidence': outcome?.result.confidence,
      'extracted_total': outcome?.result.extractedTotal,
      'recorded_at': DateTime.now().toIso8601String(),
    };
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
          _running ? 'پردازش هوشمند سند' : 'نتیجه تحلیل سند',
          style: const TextStyle(
            fontFamily: 'Vazirmatn',
            fontSize: 16,
            fontWeight: FontWeight.w700,
          ),
        ),
        actions: [ReportIssueAction(page: '/scan', ocrOutput: reportData)],
      ),
      body: AppBackground(
        child: _running
            ? _buildProcessing(context)
            : _error != null
            ? _buildError(context)
            : outcome != null
            ? _buildReview(context, outcome)
            : const SizedBox.shrink(),
      ),
      bottomNavigationBar: (!_running && outcome != null)
          ? SafeArea(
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
                        key: const Key('scan-open-editor'),
                        label: outcome.result.items.isEmpty
                            ? 'ثبت دستی پیش‌فاکتور'
                            : 'بازبینی و ویرایش اقلام',
                        icon: Icons.edit_note_rounded,
                        height: 46,
                        onPressed: _openEditor,
                      ),
                    ),
                  ],
                ),
              ),
            )
          : null,
    );
  }

  Widget _buildProcessing(BuildContext context) {
    final fraction = _totalSteps <= 0
        ? 0.0
        : (_step / _totalSteps).clamp(0.0, 1.0);
    return Center(
      child: SingleChildScrollView(
        padding: const EdgeInsets.all(22),
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 460),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              SizedBox(
                width: 150,
                height: 150,
                child: Stack(
                  alignment: Alignment.center,
                  children: [
                    const SizedBox(
                      width: 150,
                      height: 150,
                      child: CircularProgressIndicator(
                        strokeWidth: 2.2,
                        color: AppColors.blue400,
                        backgroundColor: AppColors.navy700,
                      ),
                    ),
                    Container(
                      width: 112,
                      height: 112,
                      decoration: BoxDecoration(
                        shape: BoxShape.circle,
                        gradient: const RadialGradient(
                          colors: [Color(0xFF1E4D96), Color(0xFF0D2850)],
                        ),
                        border: Border.all(
                          color: AppColors.blue400.withValues(alpha: 0.32),
                        ),
                        boxShadow: [
                          BoxShadow(
                            color: AppColors.blue500.withValues(alpha: 0.25),
                            blurRadius: 28,
                            spreadRadius: 2,
                          ),
                        ],
                      ),
                      child: Icon(
                        widget.source == 'pdf'
                            ? Icons.picture_as_pdf_outlined
                            : Icons.document_scanner_outlined,
                        size: 48,
                        color: AppColors.blue200,
                      ),
                    ),
                  ],
                ),
              ),
              const SizedBox(height: 20),
              Text(
                widget.source == 'pdf'
                    ? 'در حال خواندن و تحلیل PDF'
                    : 'در حال خواندن و تحلیل تصویر',
                style: Theme.of(context).textTheme.titleLarge
                    ?.copyWith(fontSize: 18, color: Colors.white),
              ),
              const SizedBox(height: 7),
              Text(
                _stageMessage,
                textAlign: TextAlign.center,
                style: Theme.of(context).textTheme.bodySmall?.copyWith(
                  color: AppColors.blue200,
                  fontSize: 12,
                  height: 1.7,
                ),
              ),
              const SizedBox(height: 20),
              ClipRRect(
                borderRadius: BorderRadius.circular(6),
                child: LinearProgressIndicator(
                  value: fraction == 0 ? null : fraction,
                  minHeight: 5,
                  backgroundColor: AppColors.navy700,
                  color: AppColors.blue400,
                ),
              ),
              const SizedBox(height: 16),
              _ProcessStep(
                icon: Icons.image_search_rounded,
                label: 'استخراج متن با OCR داخلی',
                active: _step <= 1,
                done: _step > 1,
              ),
              _ProcessStep(
                icon: Icons.fact_check_outlined,
                label: 'تطبیق اقلام و قیمت با کاتالوگ',
                active: _step == 2,
                done: _step > 2,
              ),
              _ProcessStep(
                icon: Icons.auto_awesome_rounded,
                label: 'تحلیل هوش مصنوعی در صورت نیاز',
                active: _step == 3 || _step == 4,
                done: _step > 4,
              ),
              _ProcessStep(
                icon: Icons.rule_rounded,
                label: 'آماده‌سازی برای بازبینی شما',
                active: _step >= 5,
                done: false,
              ),
              const SizedBox(height: 16),
              InfoBanner(
                message: widget.source == 'pdf'
                    ? 'اگر PDF متن قابل استخراج داشته باشد، سریع پردازش می‌شود. صفحات تصویری با OCR داخلی روی گوشی خوانده می‌شوند.'
                    : 'OCR کاملاً روی گوشی انجام می‌شود و تصویر به سرور ارسال نمی‌شود؛ فقط در صورت نیاز به تحلیل هوشمند آنلاین و فعال بودن سرویس، تصویر به سرور سایت ارسال می‌شود.',
                icon: Icons.privacy_tip_outlined,
                color: AppColors.info,
              ),
              const SizedBox(height: 12),
              Text(
                'پردازش ممکن است چند لحظه تا چند دقیقه طول بکشد؛ لطفاً صفحه را نبندید.',
                textAlign: TextAlign.center,
                style: Theme.of(context).textTheme.labelSmall?.copyWith(
                  color: AppColors.textLow,
                  fontSize: 10,
                  height: 1.6,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _buildError(BuildContext context) {
    return ListView(
      padding: const EdgeInsets.all(20),
      children: [
        const SizedBox(height: 30),
        Center(
          child: Container(
            width: 86,
            height: 86,
            decoration: BoxDecoration(
              shape: BoxShape.circle,
              color: AppColors.warning.withValues(alpha: 0.1),
              border: Border.all(
                color: AppColors.warning.withValues(alpha: 0.35),
              ),
            ),
            child: Icon(
              _ocrMissing
                  ? Icons.download_for_offline_outlined
                  : Icons.error_outline_rounded,
              color: AppColors.warning,
              size: 40,
            ),
          ),
        ),
        const SizedBox(height: 18),
        Text(
          _ocrMissing ? 'مدل OCR فارسی نصب نیست' : 'پردازش سند کامل نشد',
          textAlign: TextAlign.center,
          style: Theme.of(context).textTheme.titleLarge?.copyWith(fontSize: 18),
        ),
        const SizedBox(height: 8),
        Text(
          _error ?? '',
          textAlign: TextAlign.center,
          style: Theme.of(context).textTheme.bodySmall
              ?.copyWith(height: 1.8, fontSize: 11.6),
        ),
        const SizedBox(height: 18),
        if (_ocrMissing) ...[
          GradientButton(
            key: const Key('scan-download-model'),
            label: 'دانلود مدل OCR فارسی (حدود ۳ مگابایت)',
            icon: Icons.download_rounded,
            onPressed: () async {
              await Navigator.of(context).push(
                MaterialPageRoute<void>(builder: (_) => const ModelsScreen()),
              );
              if (mounted) _run();
            },
          ),
          const SizedBox(height: 9),
        ],
        SoftButton(
          label: 'تلاش دوباره',
          icon: Icons.refresh_rounded,
          onPressed: _run,
        ),
        const SizedBox(height: 9),
        TextButton(
          onPressed: () => Navigator.of(context).maybePop(),
          child: const Text('بازگشت'),
        ),
        const SizedBox(height: 8),
        InfoBanner(
          message: 'نکته: برای دقت بیشتر، تصویر را با نور کافی و بدون لرزش بگیرید؛ کل برگه در کادر باشد و متن‌ها واضح دیده شوند. PDF متنی معمولاً دقیق‌تر از عکس خوانده می‌شود.',
          icon: Icons.lightbulb_outline_rounded,
          color: AppColors.info,
        ),
      ],
    );
  }

  String _engineLabel(String engine) {
    if (engine == 'tesseract') return 'OCR داخلی Tesseract';
    if (engine == 'pdf-text') return 'متن مستقیم PDF';
    if (engine == 'pdf-ocr') return 'OCR داخلی PDF';
    if (engine == 'remote-ai') return 'هوش مصنوعی آنلاین';
    if (engine == 'remote-vision') return 'تحلیل تصویر با هوش مصنوعی آنلاین';
    if (engine.startsWith('local')) return 'مدل محلی Gemma';
    return engine.isEmpty ? 'تحلیل خودکار' : engine;
  }

  Widget _buildReview(BuildContext context, ScanOutcome outcome) {
    final result = outcome.result;
    final percent = (result.confidence.clamp(0.0, 1.0) * 100).round();
    final reviewCount = result.items.where((item) => item.needsReview).length;
    final warningList = outcome.warnings
        .where((w) => w.trim().isNotEmpty)
        .toSet()
        .toList(growable: false);
    final tone = result.items.isEmpty
        ? AppColors.danger
        : result.needsAi || reviewCount > 0 || percent < 60
        ? AppColors.warning
        : AppColors.success;
    final aiUnavailable = result.needsAi && !outcome.usedAi;
    return ListView(
      padding: const EdgeInsets.fromLTRB(16, 6, 16, 22),
      children: [
        // ---- Result hero ----
        GlassCard(
          padding: const EdgeInsets.all(15),
          borderColor: tone.withValues(alpha: 0.34),
          gradient: LinearGradient(
            begin: Alignment.topRight,
            end: Alignment.bottomLeft,
            colors: [
              tone.withValues(alpha: 0.14),
              AppColors.surface.withValues(alpha: 0.9),
            ],
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Row(
                children: [
                  Container(
                    width: 52,
                    height: 52,
                    decoration: BoxDecoration(
                      shape: BoxShape.circle,
                      color: tone.withValues(alpha: 0.12),
                      border: Border.all(color: tone.withValues(alpha: 0.35)),
                    ),
                    child: Icon(
                      result.items.isEmpty
                          ? Icons.search_off_rounded
                          : outcome.usedAi
                          ? Icons.auto_awesome_rounded
                          : reviewCount > 0
                          ? Icons.rule_rounded
                          : Icons.check_rounded,
                      color: tone,
                      size: 26,
                    ),
                  ),
                  const SizedBox(width: 11),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          result.items.isEmpty
                              ? 'قلم مشخصی شناسایی نشد'
                              : outcome.usedAi
                              ? 'تحلیل هوشمند انجام شد'
                              : 'متن سند استخراج شد',
                          style: Theme.of(context).textTheme.titleMedium
                              ?.copyWith(fontSize: 15.5),
                        ),
                        const SizedBox(height: 3),
                        Text(
                          '${faDigits(result.items.length)} قلم شناسایی شد${reviewCount > 0 ? ' • ${faDigits(reviewCount)} قلم نیازمند بازبینی' : ''}',
                          style: Theme.of(context).textTheme.bodySmall
                              ?.copyWith(
                                fontSize: 10.8,
                                color: AppColors.textMid,
                                height: 1.6,
                              ),
                        ),
                      ],
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 13),
              Row(
                children: [
                  Expanded(
                    child: _ResultMetric(
                      value: '${faDigits(percent)}٪',
                      label: 'اطمینان',
                      color: tone,
                    ),
                  ),
                  const SizedBox(width: 7),
                  Expanded(
                    child: _ResultMetric(
                      value: faDigits(result.items.length),
                      label: 'اقلام',
                      color: AppColors.blue300,
                    ),
                  ),
                  const SizedBox(width: 7),
                  Expanded(
                    child: _ResultMetric(
                      value:
                          '${faDigits((outcome.durationMs / 1000).toStringAsFixed(outcome.durationMs < 10000 ? 1 : 0))} ثانیه',
                      label: 'زمان پردازش',
                      color: AppColors.cyan,
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 10),
              Wrap(
                spacing: 6,
                runSpacing: 6,
                children: [
                  StatusBadge(
                    label:
                        'موتور: ${_engineLabel(outcome.usedAi ? (outcome.aiEngine ?? outcome.ocrEngine) : outcome.ocrEngine)}',
                    tone: outcome.usedAi ? BadgeTone.gold : BadgeTone.info,
                    icon: outcome.usedAi
                        ? Icons.auto_awesome_rounded
                        : Icons.memory_rounded,
                  ),
                  StatusBadge(
                    label: widget.source == 'pdf'
                        ? 'ورودی: PDF'
                        : widget.source == 'camera'
                        ? 'ورودی: دوربین'
                        : 'ورودی: گالری',
                    tone: BadgeTone.neutral,
                    icon: widget.source == 'pdf'
                        ? Icons.picture_as_pdf_outlined
                        : Icons.image_outlined,
                  ),
                  if (outcome.aiAttempted && outcome.usedAi)
                    const StatusBadge(
                      label: 'AI Fallback',
                      tone: BadgeTone.gold,
                      icon: Icons.auto_fix_high_rounded,
                    ),
                ],
              ),
            ],
          ),
        ),
        if (aiUnavailable) ...[
          const SizedBox(height: 10),
          GlassCard(
            padding: const EdgeInsets.all(13),
            borderColor: AppColors.gold.withValues(alpha: 0.35),
            color: AppColors.gold.withValues(alpha: 0.06),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    const Icon(
                      Icons.auto_awesome_rounded,
                      color: AppColors.gold,
                      size: 19,
                    ),
                    const SizedBox(width: 8),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            'تحلیل هوشمند انجام نشد',
                            style: Theme.of(context).textTheme.titleSmall
                                ?.copyWith(
                                  fontSize: 12.3,
                                  color: AppColors.goldText,
                                ),
                          ),
                          const SizedBox(height: 3),
                          Text(
                            outcome.aiUnavailableReason ?? 'برای تحلیل هوشمند، مدل محلی را دانلود کنید تا OCR ضعیف با هوش مصنوعی جبران شود.',
                            style: Theme.of(context).textTheme.bodySmall
                                ?.copyWith(fontSize: 10.5, height: 1.7),
                          ),
                        ],
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 9),
                GradientButton(
                  label: 'مدیریت و دانلود مدل‌ها',
                  icon: Icons.download_for_offline_outlined,
                  height: 42,
                  radius: 13,
                  gradient: const LinearGradient(
                    colors: [Color(0xFFFFC45C), Color(0xFFD08F2D)],
                  ),
                  foreground: const Color(0xFF1A1305),
                  onPressed: () async {
                    await Navigator.of(context).push(
                      MaterialPageRoute<void>(
                        builder: (_) => const ModelsScreen(),
                      ),
                    );
                    if (mounted) _run();
                  },
                ),
              ],
            ),
          ),
        ],
        if (warningList.isNotEmpty) ...[
          const SizedBox(height: 10),
          GlassCard(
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
                      style: Theme.of(context).textTheme.titleSmall
                          ?.copyWith(fontSize: 12),
                    ),
                  ],
                ),
                const SizedBox(height: 7),
                ...warningList.map(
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
                            style: Theme.of(context).textTheme.bodySmall
                                ?.copyWith(fontSize: 10.5, height: 1.7),
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
              ],
            ),
          ),
        ],
        const SizedBox(height: 12),
        SectionTitle(
          title: 'اقلام استخراج‌شده',
          subtitle: result.items.isEmpty
              ? 'متن سند برای اقلام کافی نبود؛ می‌توانید دستی ثبت کنید یا تصویر واضح‌تری بفرستید.'
              : 'این اقلام پیش از صدور در ویرایشگر قابل تغییر و بازبینی هستند.',
        ),
        if (result.items.isEmpty)
          GlassCard(
            padding: const EdgeInsets.symmetric(vertical: 6),
            child: EmptyState(
              icon: Icons.playlist_remove_rounded,
              title: 'قلمی استخراج نشد',
              message: 'ممکن است تصویر تار باشد، سند شامل جدول قیمت باشد یا مدل هوش مصنوعی نصب نباشد. متن خام OCR را بررسی کنید یا سند را دستی وارد کنید.',
              actionLabel: 'ثبت دستی',
              onAction: _openEditor,
              compact: true,
            ),
          )
        else
          ...result.items.asMap().entries.map((entry) {
            final index = entry.key;
            final item = entry.value;
            return Padding(
              padding: const EdgeInsets.only(bottom: 8),
              child: GlassCard(
                padding: const EdgeInsets.all(11),
                radius: 16,
                borderColor: item.needsReview
                    ? AppColors.warning.withValues(alpha: 0.4)
                    : AppColors.border,
                child: Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Container(
                      width: 24,
                      height: 24,
                      alignment: Alignment.center,
                      decoration: BoxDecoration(
                        color: AppColors.blue500.withValues(alpha: 0.12),
                        borderRadius: BorderRadius.circular(8),
                      ),
                      child: Text(
                        faDigits(index + 1),
                        style: const TextStyle(
                          fontFamily: 'Vazirmatn',
                          fontSize: 10.4,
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
                            style: Theme.of(context).textTheme.titleSmall
                                ?.copyWith(fontSize: 12.2, height: 1.5),
                          ),
                          const SizedBox(height: 2),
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
                            style: Theme.of(context).textTheme.labelSmall
                                ?.copyWith(
                                  color: AppColors.textMid,
                                  fontSize: 9.5,
                                  height: 1.65,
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
                                      fontSize: 9.1,
                                      height: 1.5,
                                    ),
                              ),
                            ),
                          if (item.needsReview)
                            Padding(
                              padding: const EdgeInsets.only(top: 4),
                              child: StatusBadge(
                                label: 'نیازمند بازبینی دستی',
                                tone: BadgeTone.warning,
                                icon: Icons.flag_outlined,
                              ),
                            ),
                        ],
                      ),
                    ),
                    const SizedBox(width: 6),
                    Text(
                      '${formatNumber(item.total)} تومان',
                      style: Theme.of(context).textTheme.labelMedium?.copyWith(
                        fontSize: 10.6,
                        color: AppColors.goldText,
                        fontWeight: FontWeight.w800,
                      ),
                    ),
                  ],
                ),
              ),
            );
          }),
        if (result.extractedTotal != null) ...[
          const SizedBox(height: 4),
          GlassCard(
            padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 11),
            radius: 16,
            child: Row(
              children: [
                const Icon(
                  Icons.summarize_outlined,
                  size: 17,
                  color: AppColors.blue300,
                ),
                const SizedBox(width: 7),
                Expanded(
                  child: Text(
                    'جمع کل استخراج‌شده از سند',
                    style: Theme.of(context).textTheme.bodySmall
                        ?.copyWith(fontSize: 11),
                  ),
                ),
                Text(
                  '${formatNumber(result.extractedTotal)} تومان',
                  style: Theme.of(context).textTheme.titleSmall
                      ?.copyWith(fontSize: 12.5, color: AppColors.goldText),
                ),
              ],
            ),
          ),
        ],
        const SizedBox(height: 12),
        GlassCard(
          padding: EdgeInsets.zero,
          radius: 17,
          child: Theme(
            data: Theme.of(context).copyWith(dividerColor: Colors.transparent),
            child: ExpansionTile(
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
                'متن خام استخراج‌شده (OCR)',
                style: Theme.of(context).textTheme.titleSmall
                    ?.copyWith(fontSize: 11.8),
              ),
              subtitle: Text(
                'برای بررسی و عیب‌یابی؛ ممکن است خطا داشته باشد',
                style: Theme.of(context).textTheme.labelSmall
                    ?.copyWith(fontSize: 9.2, color: AppColors.textLow),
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
                    outcome.rawText.trim().isEmpty
                        ? 'متنی استخراج نشد.'
                        : outcome.rawText.trim(),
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
        ),
        const SizedBox(height: 10),
        InfoBanner(
          message: 'این نتیجه یک استخراج خودکار است و ممکن است کامل یا دقیق نباشد. پیش از صدور، همه اقلام، تعداد و قیمت‌ها را در ویرایشگر بررسی کنید. اپ هیچ قیمتی را حدس نمی‌زند.',
          icon: Icons.fact_check_outlined,
          color: tone == AppColors.success ? AppColors.info : AppColors.warning,
        ),
      ],
    );
  }
}

class _ProcessStep extends StatelessWidget {
  const _ProcessStep({
    required this.icon,
    required this.label,
    required this.active,
    required this.done,
  });
  final IconData icon;
  final String label;
  final bool active;
  final bool done;

  @override
  Widget build(BuildContext context) {
    final color = done
        ? AppColors.success
        : active
        ? AppColors.blue300
        : AppColors.textLow;
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 5),
      child: Row(
        children: [
          Container(
            width: 28,
            height: 28,
            alignment: Alignment.center,
            decoration: BoxDecoration(
              color: color.withValues(alpha: 0.11),
              shape: BoxShape.circle,
              border: Border.all(color: color.withValues(alpha: 0.32)),
            ),
            child: Icon(
              done ? Icons.check_rounded : icon,
              size: 14,
              color: color,
            ),
          ),
          const SizedBox(width: 9),
          Expanded(
            child: Text(
              label,
              style: Theme.of(context).textTheme.bodySmall?.copyWith(
                fontSize: 11.2,
                color: done
                    ? AppColors.textMid
                    : active
                    ? AppColors.white
                    : AppColors.textLow,
                fontWeight: active ? FontWeight.w700 : FontWeight.w500,
              ),
            ),
          ),
          if (active && !done)
            const SizedBox(
              width: 12,
              height: 12,
              child: CircularProgressIndicator(
                strokeWidth: 1.8,
                color: AppColors.blue300,
              ),
            ),
        ],
      ),
    );
  }
}

class _ResultMetric extends StatelessWidget {
  const _ResultMetric({
    required this.value,
    required this.label,
    required this.color,
  });
  final String value;
  final String label;
  final Color color;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(vertical: 8, horizontal: 6),
      decoration: BoxDecoration(
        color: Colors.white.withValues(alpha: 0.04),
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: AppColors.border, width: 0.7),
      ),
      child: Column(
        children: [
          Text(
            value,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: Theme.of(context).textTheme.titleSmall?.copyWith(
              color: color,
              fontSize: 13.5,
              fontWeight: FontWeight.w800,
            ),
          ),
          const SizedBox(height: 1),
          Text(
            label,
            style: Theme.of(context).textTheme.labelSmall
                ?.copyWith(fontSize: 9.2, color: AppColors.textLow),
          ),
        ],
      ),
    );
  }
}
