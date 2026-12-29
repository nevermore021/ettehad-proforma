// V4 scan flow: processing → review → (local edits / rescan / model retry) →
// editor. The same screen owns the whole flow so the selected model, real
// progress, cooperative cancellation, history recording and the previous
// attempt used for comparison stay in one place.
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/api/api_client.dart';
import '../../core/models/models.dart';
import '../../core/providers.dart';
import '../../core/services/invoice_parser.dart';
import '../../core/services/ocr_service.dart';
import '../../core/services/pdf_import_service.dart';
import '../../core/services/scan_service.dart';
import '../../core/theme/app_colors.dart';
import '../../core/utils/formatters.dart';
import '../../widgets/common.dart';
import '../invoices/invoice_editor_screen.dart';
import '../models/models_screen.dart';
import '../reports/report_issue_sheet.dart';
import 'scan_history_screen.dart';
import 'scan_review_widgets.dart';
import 'scan_ui_utils.dart';

class ScanProcessingScreen extends ConsumerStatefulWidget {
  const ScanProcessingScreen({
    super.key,
    required this.paths,
    required this.source,
    this.model,
    this.verify,
  });

  final List<String> paths;

  /// camera | gallery | pdf
  final String source;

  /// Server-allowlisted model chosen in the scan sheet / review picker.
  /// Null means "let the server use its configured primary".
  final String? model;

  /// Optional override for gateway verification (null = server auto policy).
  final bool? verify;

  @override
  ConsumerState<ScanProcessingScreen> createState() =>
      _ScanProcessingScreenState();
}

class _ScanProcessingScreenState extends ConsumerState<ScanProcessingScreen> {
  ScanOutcome? _outcome;
  ExtractionResult? _result;
  ScanOutcome? _pendingPrevious;
  ExtractionResult? _previousResult;
  String? _previousLabel;
  final Set<int> _editedIndices = <int>{};
  String? _historyId;
  String? _historyNotice;
  String? _model;

  String? _error;
  String? _errorCode;
  bool _ocrMissing = false;
  bool _running = false;
  bool _cancelled = false;
  bool _cancelling = false;
  bool _disposed = false;
  bool _telemetryLogged = false;

  String _stageMessage = 'آماده‌سازی سند…';
  int _step = 0;
  int _totalSteps = 5;
  int? _progressPage;
  int? _progressTotalPages;
  Stopwatch? _runWatch;
  ScanCancelToken? _cancelToken;

  @override
  void initState() {
    super.initState();
    _model = widget.model;
    WidgetsBinding.instance.addPostFrameCallback((_) => _run());
  }

  @override
  void dispose() {
    _disposed = true;
    // Cooperative cancellation: stop starting further pages/requests when the
    // screen is left. The in-flight HTTP/raster call may still finish.
    _cancelToken?.cancel();
    super.dispose();
  }

  bool get _alive => mounted && !_disposed;

  String? _currentRequestedModel() {
    final value = _model?.trim();
    return value == null || value.isEmpty ? null : value;
  }

  Future<void> _run() async {
    if (!_alive || _running) return;
    final token = ScanCancelToken();
    final requested = _currentRequestedModel();
    final state = ref.read(appControllerProvider);
    final scan = ref.read(scanServiceProvider);
    final remote = state.config.models.remoteAi;
    final remoteEnabled = remote.enabled;
    final brands = state.brands;
    final catalogs = state.catalogs;
    final selectedBrand = state.selectedBrand;

    setState(() {
      _pendingPrevious = _outcome;
      _running = true;
      _cancelled = false;
      _cancelling = false;
      _error = null;
      _errorCode = null;
      _ocrMissing = false;
      _telemetryLogged = false;
      _historyNotice = null;
      _historyId = null;
      _editedIndices.clear();
      _stageMessage = 'آماده‌سازی سند…';
      _step = 0;
      _totalSteps = 5;
      _progressPage = null;
      _progressTotalPages = null;
      _cancelToken = token;
      _runWatch = Stopwatch()..start();
    });

    void onProgress(ScanProgress progress) {
      if (!_alive || !identical(token, _cancelToken)) return;
      if (token.isCancelled) return;
      setState(() {
        _stageMessage = progress.message;
        _step = progress.step;
        _totalSteps = progress.totalSteps > 0 ? progress.totalSteps : 5;
        _progressPage = progress.page;
        _progressTotalPages = progress.totalPages;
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
          model: remoteEnabled ? requested : null,
          verify: widget.verify,
          maxAiPages: remote.maxAiPages > 0 ? remote.maxAiPages : null,
          cancelToken: token,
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
          model: remoteEnabled ? requested : null,
          verify: widget.verify,
          cancelToken: token,
          onProgress: onProgress,
        );
      }
      if (!_alive || !identical(token, _cancelToken)) return;
      if (token.isCancelled) {
        await _handleCancelled('پردازش سند به‌درخواست شما لغو شد.');
        return;
      }
      final persisted = await _persistSuccess(outcome);
      if (!_alive || !identical(token, _cancelToken)) return;
      _runWatch?.stop();
      final previous = _pendingPrevious;
      setState(() {
        _outcome = persisted;
        _result = persisted.result;
        _historyId = persisted.historyId;
        _pendingPrevious = null;
        if (previous != null) {
          _previousResult = previous.result;
          _previousLabel = _modelLabelFor(previous);
        }
        _editedIndices.clear();
        _running = false;
        _cancelling = false;
        _cancelled = false;
        _error = null;
        _errorCode = null;
        _step = _totalSteps;
      });
      _logTelemetry(persisted);
    } on ScanCancelledException catch (error) {
      if (!_alive || !identical(token, _cancelToken)) return;
      await _handleCancelled(error.message);
    } on OcrException catch (error) {
      if (!_alive || !identical(token, _cancelToken)) return;
      await _handleFailure(
        error.message,
        code: error.code,
        ocrMissing: error.code == 'ocr_model_missing',
        remoteEnabled: remoteEnabled,
      );
    } on PdfImportException catch (error) {
      if (!_alive || !identical(token, _cancelToken)) return;
      await _handleFailure(
        error.message,
        code: error.code,
        remoteEnabled: remoteEnabled,
      );
    } on ApiException catch (error) {
      if (!_alive || !identical(token, _cancelToken)) return;
      await _handleFailure(
        error.message,
        code: error.code,
        remoteEnabled: remoteEnabled,
      );
    } on ScanException catch (error) {
      if (!_alive || !identical(token, _cancelToken)) return;
      await _handleFailure(
        error.message,
        code: error.code,
        remoteEnabled: remoteEnabled,
        attempts: error.attempts,
      );
    } catch (_) {
      if (!_alive || !identical(token, _cancelToken)) return;
      await _handleFailure(
        'پردازش سند ممکن نشد. لطفاً تصویر واضح‌تری انتخاب کنید یا دوباره تلاش کنید.',
        code: 'scan_failed',
        remoteEnabled: remoteEnabled,
      );
    }
  }

  String _modelLabelFor(ScanOutcome outcome) {
    for (final value in [outcome.usedModel, outcome.requestedModel, _model]) {
      if (value != null && value.trim().isNotEmpty) return value.trim();
    }
    return 'پیش‌فرض سرور';
  }

  Future<ScanOutcome> _persistSuccess(ScanOutcome outcome) async {
    try {
      final state = ref.read(appControllerProvider);
      final store = ref.read(scanHistoryStoreProvider);
      final entry = await store.createFromOutcome(
        outcome,
        userId: state.user?.id,
        inputPaths: widget.paths,
      );
      return outcome.withHistoryId(entry.id);
    } catch (_) {
      if (_alive) {
        setState(() {
          _historyNotice = 'ثبت این اسکن در تاریخچه ممکن نشد (مثلاً حافظه دستگاه در دسترس نیست)؛ نتیجه فعلی همچنان قابل بازبینی و استفاده است.';
        });
      }
      return outcome;
    }
  }

  Future<void> _handleFailure(
    String message, {
    required String? code,
    bool ocrMissing = false,
    required bool remoteEnabled,
    List<Map<String, dynamic>>? attempts,
  }) async {
    if (!_alive) return;
    _runWatch?.stop();
    setState(() {
      _running = false;
      _cancelling = false;
      _cancelled = false;
      _ocrMissing = ocrMissing;
      _error = message;
      _errorCode = code;
    });
    _logFailure(remoteEnabled ? (_model ?? 'remote-ai') : 'tesseract', message);
    await _recordFailure(
      message: message,
      errorCode: code,
      status: 'failed',
      attempts: attempts,
    );
  }

  Future<void> _handleCancelled(String message) async {
    if (!_alive) return;
    _runWatch?.stop();
    setState(() {
      _running = false;
      _cancelled = true;
      _cancelling = false;
      _error = null;
      _errorCode = 'scan_cancelled';
      _stageMessage = message.trim().isEmpty ? 'پردازش سند لغو شد.' : message;
    });
    await _recordFailure(
      message: _stageMessage,
      errorCode: 'scan_cancelled',
      status: 'cancelled',
    );
  }

  Future<void> _recordFailure({
    required String message,
    String? errorCode,
    String status = 'failed',
    List<Map<String, dynamic>>? attempts,
  }) async {
    try {
      final state = ref.read(appControllerProvider);
      final store = ref.read(scanHistoryStoreProvider);
      final isPdf = widget.source == 'pdf';
      await store.recordFailure(
        userId: state.user?.id,
        source: widget.source,
        error: message,
        errorCode: errorCode,
        selectedModel: _model,
        requestedModel: _model,
        inputPaths: isPdf ? const [] : widget.paths,
        pdfPath: isPdf && widget.paths.isNotEmpty ? widget.paths.first : null,
        originalImagePaths: isPdf ? const [] : widget.paths,
        status: status,
        durationMs: _runWatch?.elapsedMilliseconds ?? 0,
        pageCount: _progressTotalPages ?? 0,
        gateway: attempts == null || attempts.isEmpty
            ? null
            : {'attempts': attempts},
      );
    } catch (_) {
      // History is best-effort; the error/cancel state remains visible even if
      // the store cannot be written.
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

  void _logFailure(String engine, String message) {
    ref
        .read(appControllerProvider.notifier)
        .logOcrJob(
          sourceType: widget.source,
          engine: engine.length > 58 ? engine.substring(0, 58) : engine,
          status: 'failed',
          confidence: 0,
          durationMs: _runWatch?.elapsedMilliseconds ?? 0,
          error: message,
        );
  }

  void _cancelScan() {
    final token = _cancelToken;
    if (token == null || token.isCancelled || !_running) return;
    token.cancel();
    setState(() {
      _cancelling = true;
      _stageMessage = 'در حال لغو پردازش…';
    });
  }

  Future<void> _openTryAnotherModel() async {
    final remote = ref.read(appControllerProvider).config.models.remoteAi;
    final advertised = remote.models
        .where((model) => model.id.trim().isNotEmpty)
        .toList(growable: false);
    if (!remote.enabled || advertised.length <= 1) return;
    final outcome = _outcome;
    final picked = await showAppSheet<String>(
      context,
      _TryModelSheet(
        models: advertised,
        currentModel: (outcome?.usedModel ?? outcome?.requestedModel ?? _model)
            ?.trim(),
      ),
    );
    if (picked == null || !_alive || _running) return;
    final id = picked.trim();
    if (id.isEmpty) return;
    setState(() => _model = id);
    await _run();
  }

  Future<void> _editItem(int index) async {
    final result = _result;
    if (result == null || index < 0 || index >= result.items.length) return;
    final updated = await showScanItemEditSheet(
      context,
      index: index,
      item: result.items[index],
    );
    if (updated == null || !_alive) return;
    setState(() {
      final items = List<InvoiceItem>.from(result.items);
      items[index] = updated;
      _result = result.copyWith(items: items);
      _editedIndices.add(index);
    });
  }

  Future<void> _openEditor() async {
    final outcome = _outcome;
    final result = _result ?? outcome?.result;
    if (outcome == null || result == null) return;
    final state = ref.read(appControllerProvider);
    final brand =
        brandForSlug(state.brands, result.brandId ?? state.selectedBrand) ??
        state.activeBrand;
    final catalog =
        state.catalogs[brand?.slug ?? state.selectedBrand] ??
        state.activeCatalog;
    final draft = result.toDraft(
      fallbackBrand: brand,
      priceListVersion: catalog?.version ?? '',
      source: outcome.source,
    );
    await Navigator.of(context).pushReplacement(
      MaterialPageRoute<void>(
        builder: (_) => InvoiceEditorScreen(
          initialDraft: draft,
          extraction: result,
          historyEntryId: _historyId,
        ),
      ),
    );
  }

  Future<void> _openHistory() async {
    await Navigator.of(context).push<void>(
      MaterialPageRoute<void>(builder: (_) => const ScanHistoryScreen()),
    );
  }

  // -------------------------------------------------------------------------
  // Build
  // -------------------------------------------------------------------------

  @override
  Widget build(BuildContext context) {
    final outcome = _outcome;
    final result = _result ?? outcome?.result;
    final remote = ref.watch(
      appControllerProvider.select((state) => state.config.models.remoteAi),
    );
    final reportData = <String, dynamic>{
      'stage': _running
          ? 'processing'
          : _error != null
          ? 'error'
          : _cancelled
          ? 'cancelled'
          : 'review',
      'source': widget.source,
      'error': _error,
      'error_code': _errorCode,
      'ocr_engine': outcome?.ocrEngine,
      'ai_engine': outcome?.aiEngine,
      'used_ai': outcome?.usedAi ?? false,
      'model_requested': outcome?.requestedModel ?? _model,
      'model_used': outcome?.usedModel,
      'provider': outcome?.provider,
      'fallback_used': outcome?.fallbackUsed ?? false,
      'verification_status': outcome?.verificationStatus,
      'gateway_attempts': outcome?.gatewayAttempts ?? const [],
      'page_count': outcome?.pageCount ?? 0,
      'failed_pages': outcome?.failedPages ?? const <int>[],
      'history_id': _historyId,
      'raw_text': outcome?.rawText ?? '',
      'raw_output': outcome?.rawOutput,
      'warnings': (result?.warnings ?? outcome?.warnings ?? const <String>[])
          .toSet()
          .toList(growable: false),
      'items':
          result?.items.map((item) => item.toJson()).toList() ??
          const <Map<String, dynamic>>[],
      'confidence': result?.confidence,
      'extracted_total': result?.extractedTotal,
      'recorded_at': DateTime.now().toIso8601String(),
    };
    return Scaffold(
      key: const Key('scan-processing-screen'),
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
        actions: [
          IconButton(
            key: const Key('scan-history-open'),
            tooltip: 'تاریخچه اسکن',
            onPressed: _openHistory,
            icon: const Icon(
              Icons.history_rounded,
              color: AppColors.silverBright,
            ),
          ),
          ReportIssueAction(page: '/scan', ocrOutput: reportData),
        ],
      ),
      body: AppBackground(
        child: _running
            ? _buildProcessing(context, remote)
            : outcome == null && _error != null
            ? _buildError(context)
            : outcome == null && _cancelled
            ? _buildCancelled(context)
            : outcome != null && result != null
            ? _buildReview(context, outcome, result, remote)
            : const SizedBox.shrink(),
      ),
      bottomNavigationBar: (!_running && outcome != null && result != null)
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
                        label: result.items.isEmpty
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

  // -------------------------------------------------------------------------
  // Processing
  // -------------------------------------------------------------------------

  List<(String, IconData)> _phaseLabels(bool remote) => remote
      ? const [
          ('آماده‌سازی و رندر صفحات', Icons.layers_outlined),
          ('تحلیل صفحات با مدل بینایی آنلاین', Icons.auto_awesome_rounded),
          ('تطبیق اقلام با کاتالوگ', Icons.fact_check_outlined),
          ('آماده‌سازی نتیجه برای بازبینی', Icons.rule_rounded),
        ]
      : const [
          ('آماده‌سازی سند', Icons.description_outlined),
          ('استخراج و تطبیق اقلام', Icons.image_search_rounded),
          ('تحلیل کمکی جایگزین (در صورت نیاز)', Icons.auto_fix_high_rounded),
          ('آماده‌سازی نتیجه برای بازبینی', Icons.rule_rounded),
        ];

  int _phaseIndex(bool remote, int step, int totalSteps) {
    if (step <= 0) return 0;
    if (remote) {
      if (step <= 1) return 0;
      if (step >= totalSteps) return 3;
      if (step >= totalSteps - 1) return 2;
      return 1;
    }
    if (step <= 1) return 0;
    if (step == 2) return 1;
    if (step >= totalSteps) return 3;
    return 2;
  }

  Widget _buildProcessing(BuildContext context, RemoteAiInfo remote) {
    final remoteEnabled = remote.enabled;
    final totalSteps = _totalSteps <= 0 ? 5 : _totalSteps;
    final fraction = _step <= 0
        ? null
        : (_step / totalSteps).clamp(0.0, 1.0).toDouble();
    final phases = _phaseLabels(remoteEnabled);
    final activePhase = _phaseIndex(remoteEnabled, _step, totalSteps);
    final modelLabel =
        _currentRequestedModel() ??
        (remote.model.trim().isNotEmpty ? remote.model.trim() : null) ??
        'پیش‌فرض سرور';
    final pageText =
        (_progressPage != null &&
            _progressPage! >= 1 &&
            _progressTotalPages != null &&
            _progressTotalPages! >= 1)
        ? 'صفحه ${faDigits(_progressPage)} از ${faDigits(_progressTotalPages)}'
        : null;
    return ListView(
      key: const Key('scan-processing'),
      padding: const EdgeInsets.fromLTRB(20, 18, 20, 24),
      children: [
        Center(
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 460),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Center(
                  child: SizedBox(
                    width: 130,
                    height: 130,
                    child: Stack(
                      alignment: Alignment.center,
                      children: [
                        const SizedBox(
                          width: 130,
                          height: 130,
                          child: CircularProgressIndicator(
                            strokeWidth: 2.2,
                            color: AppColors.blue400,
                            backgroundColor: AppColors.navy700,
                          ),
                        ),
                        Container(
                          width: 96,
                          height: 96,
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
                                color: AppColors.blue500.withValues(
                                  alpha: 0.25,
                                ),
                                blurRadius: 28,
                                spreadRadius: 2,
                              ),
                            ],
                          ),
                          child: Icon(
                            widget.source == 'pdf'
                                ? Icons.picture_as_pdf_outlined
                                : Icons.document_scanner_outlined,
                            size: 42,
                            color: AppColors.blue200,
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
                const SizedBox(height: 18),
                Text(
                  widget.source == 'pdf'
                      ? 'در حال تحلیل صفحات PDF'
                      : 'در حال تحلیل تصویر${widget.paths.length > 1 ? 'ها' : ''}',
                  textAlign: TextAlign.center,
                  style: Theme.of(context).textTheme.titleLarge
                      ?.copyWith(fontSize: 18, color: Colors.white),
                ),
                const SizedBox(height: 8),
                Center(
                  child: StatusBadge(
                    key: const Key('scan-processing-model'),
                    label: remoteEnabled
                        ? 'مدل: $modelLabel'
                        : 'حالت آفلاین: OCR داخلی',
                    tone: remoteEnabled ? BadgeTone.gold : BadgeTone.info,
                    icon: remoteEnabled
                        ? Icons.auto_awesome_rounded
                        : Icons.memory_rounded,
                  ),
                ),
                const SizedBox(height: 12),
                Text(
                  _stageMessage,
                  key: const Key('scan-processing-stage'),
                  textAlign: TextAlign.center,
                  style: Theme.of(context).textTheme.bodySmall?.copyWith(
                    color: AppColors.blue200,
                    fontSize: 12,
                    height: 1.7,
                  ),
                ),
                if (pageText != null) ...[
                  const SizedBox(height: 4),
                  Text(
                    pageText,
                    key: const Key('scan-processing-page'),
                    textAlign: TextAlign.center,
                    style: Theme.of(context).textTheme.labelSmall
                        ?.copyWith(color: AppColors.textMid, fontSize: 10.5),
                  ),
                ],
                const SizedBox(height: 14),
                ClipRRect(
                  borderRadius: BorderRadius.circular(6),
                  child: LinearProgressIndicator(
                    key: const Key('scan-processing-progress'),
                    value: fraction,
                    minHeight: 5,
                    backgroundColor: AppColors.navy700,
                    color: AppColors.blue400,
                  ),
                ),
                const SizedBox(height: 6),
                Text(
                  _totalSteps > 0
                      ? 'مرحله ${faDigits(_step)} از ${faDigits(totalSteps)}'
                      : '',
                  textAlign: TextAlign.center,
                  style: Theme.of(context).textTheme.labelSmall
                      ?.copyWith(color: AppColors.textLow, fontSize: 10.5),
                ),
                const SizedBox(height: 12),
                for (var i = 0; i < phases.length; i++)
                  _ProcessStep(
                    icon: phases[i].$2,
                    label: phases[i].$1,
                    active: i == activePhase,
                    done: i < activePhase,
                  ),
                const SizedBox(height: 14),
                InfoBanner(
                  message: remoteEnabled
                      ? 'تصویر یا صفحه‌های سند مستقیماً با مدل بینایی آنلاین سرور تحلیل می‌شوند و OCR داخلی در این حالت استفاده نمی‌شود. اگر مدل اصلی پاسخ معتبر ندهد، سرور فقط از مدل‌های جایگزین مجاز استفاده می‌کند.'
                      : 'هوش مصنوعی آنلاین فعال نیست؛ پردازش روی گوشی با OCR داخلی انجام می‌شود و تصویر به سرور ارسال نمی‌شود.',
                  icon: Icons.privacy_tip_outlined,
                  color: AppColors.info,
                ),
                const SizedBox(height: 12),
                SoftButton(
                  key: const Key('scan-processing-cancel'),
                  label: _cancelling ? 'در حال لغو پردازش…' : 'لغو پردازش',
                  icon: Icons.stop_circle_outlined,
                  color: AppColors.danger,
                  height: 46,
                  onPressed: _cancelling ? null : _cancelScan,
                ),
                const SizedBox(height: 8),
                Text(
                  'لغو به‌صورت هماهنگ بین صفحه‌ها و درخواست‌ها اعمال می‌شود؛ درخواست در حال اجرا ممکن است چند لحظه ادامه یابد و نتیجه‌اش کنار گذاشته می‌شود. توقف و ادامهٔ وسط یک درخواست پشتیبانی نمی‌شود.',
                  textAlign: TextAlign.center,
                  style: Theme.of(context).textTheme.labelSmall?.copyWith(
                    color: AppColors.textLow,
                    fontSize: 10.5,
                    height: 1.6,
                  ),
                ),
                const SizedBox(height: 8),
                Text(
                  'پردازش ممکن است چند لحظه تا چند دقیقه طول بکشد؛ لطفاً صفحه را نبندید.',
                  textAlign: TextAlign.center,
                  style: Theme.of(context).textTheme.labelSmall?.copyWith(
                    color: AppColors.textLow,
                    fontSize: 10.5,
                    height: 1.6,
                  ),
                ),
              ],
            ),
          ),
        ),
      ],
    );
  }

  // -------------------------------------------------------------------------
  // Error / cancelled states (no previous result in session)
  // -------------------------------------------------------------------------

  Widget _buildError(BuildContext context) {
    return ListView(
      key: const Key('scan-error'),
      padding: const EdgeInsets.all(20),
      children: [
        const SizedBox(height: 24),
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
          key: const Key('scan-error-message'),
          textAlign: TextAlign.center,
          style: Theme.of(context).textTheme.bodySmall
              ?.copyWith(height: 1.8, fontSize: 11.6),
        ),
        if ((_errorCode ?? '').trim().isNotEmpty) ...[
          const SizedBox(height: 6),
          Text(
            'کد خطا: $_errorCode',
            textAlign: TextAlign.center,
            textDirection: TextDirection.ltr,
            style: Theme.of(context).textTheme.labelSmall
                ?.copyWith(color: AppColors.textLow, fontSize: 10.5),
          ),
        ],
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
              if (mounted && !_running) _run();
            },
          ),
          const SizedBox(height: 9),
        ],
        GradientButton(
          key: const Key('scan-retry'),
          label: 'تلاش دوباره',
          icon: Icons.refresh_rounded,
          onPressed: _running ? null : _run,
        ),
        const SizedBox(height: 9),
        SoftButton(
          label: 'بازگشت',
          icon: Icons.arrow_forward_rounded,
          onPressed: () => Navigator.of(context).maybePop(),
        ),
        const SizedBox(height: 9),
        SoftButton(
          key: const Key('scan-error-history'),
          label: 'مشاهده تاریخچه اسکن‌ها',
          icon: Icons.history_rounded,
          onPressed: _openHistory,
        ),
        const SizedBox(height: 12),
        InfoBanner(
          message: 'این تلاش ناموفق در تاریخچه ثبت می‌شود تا سابقه و پیام خطا از بین نرود. برای دقت بیشتر، تصویر را با نور کافی و بدون لرزش بگیرید؛ کل برگه در کادر باشد و متن‌ها واضح دیده شوند. PDF متنی معمولاً دقیق‌تر از عکس خوانده می‌شود.',
          icon: Icons.lightbulb_outline_rounded,
          color: AppColors.info,
        ),
      ],
    );
  }

  Widget _buildCancelled(BuildContext context) {
    return ListView(
      key: const Key('scan-cancelled'),
      padding: const EdgeInsets.all(20),
      children: [
        const SizedBox(height: 24),
        Center(
          child: Container(
            width: 86,
            height: 86,
            decoration: BoxDecoration(
              shape: BoxShape.circle,
              color: AppColors.textMid.withValues(alpha: 0.12),
              border: Border.all(color: AppColors.border),
            ),
            child: const Icon(
              Icons.cancel_outlined,
              color: AppColors.textMid,
              size: 40,
            ),
          ),
        ),
        const SizedBox(height: 18),
        Text(
          'پردازش لغو شد',
          textAlign: TextAlign.center,
          style: Theme.of(context).textTheme.titleLarge?.copyWith(fontSize: 18),
        ),
        const SizedBox(height: 8),
        Text(
          'پردازش به‌درخواست شما متوقف شد. هیچ نتیجه ناقصی به‌عنوان سند کامل نمایش داده نمی‌شود و این تلاش لغوشده در تاریخچه ثبت می‌گردد. می‌توانید دوباره تلاش کنید.',
          textAlign: TextAlign.center,
          style: Theme.of(context).textTheme.bodySmall
              ?.copyWith(height: 1.8, fontSize: 11.6),
        ),
        const SizedBox(height: 18),
        GradientButton(
          key: const Key('scan-cancelled-retry'),
          label: 'تلاش دوباره',
          icon: Icons.refresh_rounded,
          onPressed: _running ? null : _run,
        ),
        const SizedBox(height: 9),
        SoftButton(
          key: const Key('scan-cancelled-back'),
          label: 'بازگشت',
          icon: Icons.arrow_forward_rounded,
          onPressed: () => Navigator.of(context).maybePop(),
        ),
        const SizedBox(height: 9),
        SoftButton(
          key: const Key('scan-cancelled-history'),
          label: 'مشاهده تاریخچه اسکن‌ها',
          icon: Icons.history_rounded,
          onPressed: _openHistory,
        ),
      ],
    );
  }

  // -------------------------------------------------------------------------
  // Review
  // -------------------------------------------------------------------------

  List<String> _warningsFor(ScanOutcome outcome, ExtractionResult result) {
    final seen = <String>{};
    final all = <String>[...result.warnings, ...outcome.warnings];
    for (final warning in all) {
      final text = warning.trim();
      if (text.isNotEmpty) seen.add(text);
    }
    return seen.toList(growable: false);
  }

  List<Map<String, dynamic>> _mismatchesFor(
    ScanOutcome outcome,
    ExtractionResult result,
  ) {
    final raw =
        outcome.verification?['mismatches'] ??
        result.verification?['mismatches'];
    if (raw is List) {
      final parsed = raw
          .whereType<Map>()
          .map((item) => Map<String, dynamic>.from(item))
          .toList(growable: false);
      if (parsed.isNotEmpty) return parsed;
    }
    return result.verificationMismatches;
  }

  Widget _buildReview(
    BuildContext context,
    ScanOutcome outcome,
    ExtractionResult result,
    RemoteAiInfo remote,
  ) {
    final remoteEnabled = remote.enabled;
    final advertised = remote.models
        .where((model) => model.id.trim().isNotEmpty)
        .toList(growable: false);
    final canTryAnother = remoteEnabled && advertised.length > 1;
    final warnings = _warningsFor(outcome, result);
    final reviewCount = result.items.where((item) => item.needsReview).length;
    final percent = (result.confidence.clamp(0.0, 1.0) * 100).round();
    final requested = (outcome.requestedModel ?? _model ?? '').trim();
    final used = (outcome.usedModel ?? '').trim();
    final fallback =
        outcome.fallbackUsed ||
        (requested.isNotEmpty && used.isNotEmpty && requested != used);
    final verification = outcome.verification ?? result.verification;
    final verificationStatus =
        (verification?['status'] ?? result.verificationStatus).toString();
    final verificationModel =
        (verification?['model'] ?? result.verificationModel).toString();
    final mismatches = _mismatchesFor(outcome, result);
    final verificationIssue = const {
      'disagreed',
      'unavailable',
      'agreed_empty',
    }.contains(verificationStatus);
    final tone = result.items.isEmpty
        ? AppColors.danger
        : result.needsAi ||
              result.needsReview ||
              reviewCount > 0 ||
              verificationIssue ||
              percent < 60 ||
              outcome.partial
        ? AppColors.warning
        : AppColors.success;
    final compare = _previousResult == null
        ? null
        : buildScanDiff(
            before: _previousResult!,
            after: result,
            beforeModel: _previousLabel,
            afterModel: used.isNotEmpty
                ? used
                : (requested.isNotEmpty ? requested : _model),
          );
    final originalPaths = outcome.originalImagePaths;
    final processedPaths = outcome.processedImagePaths;

    return ListView(
      key: const Key('scan-review'),
      padding: const EdgeInsets.fromLTRB(16, 6, 16, 22),
      children: [
        if (_error != null && !_cancelled) ...[
          _RerunNotice(
            key: const Key('scan-rerun-error'),
            message:
                'تلاش دوباره کامل نشد: ${_error!}\nنتیجه قبلی همچنان نمایش داده می‌شود و در تاریخچه حفظ شده است.',
            tone: AppColors.danger,
            icon: Icons.error_outline_rounded,
            onRetry: _running ? null : _run,
          ),
          const SizedBox(height: 8),
        ],
        if (_cancelled) ...[
          _RerunNotice(
            key: const Key('scan-rerun-cancelled'),
            message: 'تلاش دوباره لغو شد؛ هیچ نتیجه ناقصی نمایش داده نمی‌شود. نتیجه قبلی همچنان نمایش داده می‌شود و در تاریخچه حفظ شده است.',
            tone: AppColors.warning,
            icon: Icons.cancel_outlined,
            onRetry: _running ? null : _run,
          ),
          const SizedBox(height: 8),
        ],
        if (_historyNotice != null) ...[
          InfoBanner(
            key: const Key('scan-history-notice'),
            message: _historyNotice!,
            icon: Icons.sd_card_alert_outlined,
            color: AppColors.warning,
          ),
          const SizedBox(height: 8),
        ],
        // ---- Result hero ----
        GlassCard(
          key: const Key('scan-review-summary'),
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
                      value: faDigits(reviewCount),
                      label: 'نیازمند بازبینی',
                      color: reviewCount > 0
                          ? AppColors.warning
                          : AppColors.success,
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
              const SizedBox(height: 9),
              Wrap(
                spacing: 6,
                runSpacing: 6,
                children: [
                  StatusBadge(
                    label:
                        'موتور: ${scanEngineLabel(outcome.usedAi ? (outcome.aiEngine ?? outcome.ocrEngine) : outcome.ocrEngine)}',
                    tone: outcome.usedAi ? BadgeTone.gold : BadgeTone.info,
                    icon: outcome.usedAi
                        ? Icons.auto_awesome_rounded
                        : Icons.memory_rounded,
                  ),
                  StatusBadge(
                    label: 'ورودی: ${scanSourceLabel(widget.source)}',
                    tone: BadgeTone.neutral,
                    icon: widget.source == 'pdf'
                        ? Icons.picture_as_pdf_outlined
                        : Icons.image_outlined,
                  ),
                  if (outcome.pageCount > 0)
                    StatusBadge(
                      label: '${faDigits(outcome.pageCount)} صفحه',
                      tone: BadgeTone.neutral,
                      icon: Icons.layers_outlined,
                    ),
                  if (outcome.partial)
                    StatusBadge(
                      label:
                          'ناتمام: ${faDigits(outcome.failedPages.length)} صفحه ناموفق',
                      tone: BadgeTone.warning,
                      icon: Icons.warning_amber_rounded,
                    ),
                  StatusBadge(
                    key: const Key('scan-verification-summary'),
                    label: scanVerificationStatusLabel(verificationStatus),
                    tone: !scanVerificationNeedsAttention(verificationStatus)
                        ? BadgeTone.success
                        : verificationStatus == 'disagreed'
                        ? BadgeTone.danger
                        : BadgeTone.warning,
                    icon: Icons.verified_outlined,
                  ),
                ],
              ),
              const SizedBox(height: 9),
              Container(
                key: const Key('scan-model-summary'),
                padding: const EdgeInsets.symmetric(
                  horizontal: 10,
                  vertical: 8,
                ),
                decoration: BoxDecoration(
                  color: Colors.white.withValues(alpha: 0.035),
                  borderRadius: BorderRadius.circular(12),
                  border: Border.all(color: AppColors.border, width: 0.7),
                ),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    Text(
                      'مدل درخواستی: ${requested.isEmpty ? 'پیش‌فرض سرور' : requested}',
                      key: const Key('scan-model-requested'),
                      textDirection: TextDirection.rtl,
                      style: Theme.of(context).textTheme.labelSmall?.copyWith(
                        color: AppColors.silver,
                        fontSize: 10.6,
                        height: 1.6,
                      ),
                    ),
                    const SizedBox(height: 2),
                    Text(
                      'مدل استفاده‌شده: ${used.isEmpty ? (outcome.usedAi ? 'نامشخص' : 'بدون مدل آنلاین') : used}',
                      key: const Key('scan-model-used'),
                      textDirection: TextDirection.rtl,
                      style: Theme.of(context).textTheme.labelSmall?.copyWith(
                        color: AppColors.silver,
                        fontSize: 10.6,
                        height: 1.6,
                      ),
                    ),
                    if (fallback) ...[
                      const SizedBox(height: 5),
                      Align(
                        alignment: AlignmentDirectional.centerStart,
                        child: StatusBadge(
                          key: const Key('scan-fallback-badge'),
                          label: 'استفاده از مدل جایگزین',
                          tone: BadgeTone.gold,
                          icon: Icons.swap_horiz_rounded,
                        ),
                      ),
                    ],
                  ],
                ),
              ),
            ],
          ),
        ),
        if (compare != null) ...[
          const SizedBox(height: 10),
          ScanCompareCard(
            cardKey: const Key('scan-compare-card'),
            diff: compare,
            beforeLabel: 'قبلی',
            afterLabel: 'فعلی',
          ),
        ],
        const SizedBox(height: 10),
        Row(
          children: [
            Expanded(
              child: SoftButton(
                key: const Key('scan-rescan'),
                label: 'اسکن دوباره',
                icon: Icons.refresh_rounded,
                height: 44,
                onPressed: _running ? null : _run,
              ),
            ),
            if (canTryAnother) ...[
              const SizedBox(width: 8),
              Expanded(
                child: SoftButton(
                  key: const Key('scan-try-another-model'),
                  label: 'امتحان مدل دیگر',
                  icon: Icons.swap_horiz_rounded,
                  height: 44,
                  onPressed: _running ? null : _openTryAnotherModel,
                ),
              ),
            ],
          ],
        ),
        if (remoteEnabled && advertised.length <= 1) ...[
          const SizedBox(height: 6),
          Text(
            advertised.isEmpty
                ? 'فهرست مدل‌های مجاز از سرور دریافت نشد؛ تحلیل با مدل پیش‌فرض سرور انجام می‌شود و انتخاب مدل دیگری در دسترس نیست.'
                : 'فقط یک مدل مجاز از سرور اعلام شده است؛ انتخاب مدل دیگری در دسترس نیست.',
            key: const Key('scan-try-another-note'),
            style: Theme.of(context).textTheme.labelSmall?.copyWith(
              color: AppColors.textLow,
              fontSize: 10.5,
              height: 1.6,
            ),
          ),
        ],
        if (!remoteEnabled) ...[
          const SizedBox(height: 6),
          Text(
            'هوش مصنوعی آنلاین روی سایت فعال نیست؛ این نتیجه با OCR داخلی به‌دست آمده است و انتخاب مدل آنلاین در دسترس نیست.',
            style: Theme.of(context).textTheme.labelSmall?.copyWith(
              color: AppColors.textLow,
              fontSize: 10.5,
              height: 1.6,
            ),
          ),
        ],
        const SizedBox(height: 12),
        SectionTitle(
          title: 'تصاویر سند',
          subtitle: 'تصویر اصلی و نسخه پردازش‌شده برای مدل؛ روی هر قلم بزنید تا محدوده آن روی تصویر اصلی بررسی شود.',
        ),
        ScanImagesCard(
          key: const Key('scan-images'),
          originalPaths: originalPaths,
          processedPaths: processedPaths,
          source: widget.source,
          pageCount: outcome.pageCount,
        ),
        const SizedBox(height: 12),
        ScanVerificationCard(
          status: verificationStatus,
          model: verificationModel,
          mismatches: mismatches,
        ),
        if (warnings.isNotEmpty) ...[
          const SizedBox(height: 10),
          ScanWarningsCard(warnings: warnings),
        ],
        if (outcome.gatewayAttempts.isNotEmpty) ...[
          const SizedBox(height: 10),
          ScanGatewayAttemptsCard(attempts: outcome.gatewayAttempts),
        ],
        const SizedBox(height: 12),
        SectionTitle(
          title: 'اقلام استخراج‌شده',
          subtitle: result.items.isEmpty
              ? 'متن سند برای اقلام کافی نبود؛ می‌توانید دستی ثبت کنید، مدل دیگری را امتحان کنید یا تصویر واضح‌تری بفرستید.'
              : 'روی هر قلم بزنید تا محدوده آن روی تصویر اصلی نمایش داده شود؛ برای اصلاح شرح، تعداد، کد یا قیمت، دکمه ویرایش را بزنید.',
        ),
        if (result.items.isEmpty)
          GlassCard(
            padding: const EdgeInsets.symmetric(vertical: 6),
            child: EmptyState(
              icon: Icons.playlist_remove_rounded,
              title: 'قلمی استخراج نشد',
              message: 'ممکن است تصویر تار باشد، سند شامل جدول قیمت باشد یا مدل نتوانسته باشد اقلام را بخواند. متن خام و خروجی مدل را بررسی کنید یا سند را دستی وارد کنید.',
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
              child: ScanItemTile(
                cardKey: Key('scan-item-$index'),
                index: index,
                item: item,
                edited: _editedIndices.contains(index),
                onTap: () => showScanItemDetailSheet(
                  context,
                  index: index,
                  item: item,
                  originalPaths: originalPaths,
                  processedPaths: processedPaths,
                ),
                onEdit: _running ? null : () => _editItem(index),
              ),
            );
          }),
        if (_editedIndices.isNotEmpty) ...[
          const SizedBox(height: 2),
          InfoBanner(
            key: const Key('scan-local-edits-note'),
            message:
                '${faDigits(_editedIndices.length)} قلم به‌صورت محلی ویرایش شده است. خروجی اصلی مدل در تاریخچه دست‌نخورده می‌ماند؛ با ذخیره پیش‌نویس یا صدور پیش‌فاکتور در ویرایشگر، ویرایش شما به‌عنوان «ویرایش کاربر» ثبت می‌شود.',
            icon: Icons.edit_outlined,
            color: AppColors.info,
          ),
          const SizedBox(height: 8),
        ],
        if (result.extractedTotal != null) ...[
          const SizedBox(height: 2),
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
        if (result.paymentTerms.trim().isNotEmpty) ...[
          const SizedBox(height: 2),
          GlassCard(
            padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 11),
            radius: 16,
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                const Icon(
                  Icons.payments_outlined,
                  size: 17,
                  color: AppColors.cyan,
                ),
                const SizedBox(width: 7),
                Expanded(
                  child: Text(
                    'شرایط پرداخت: ${result.paymentTerms}',
                    style: Theme.of(context).textTheme.bodySmall
                        ?.copyWith(fontSize: 11, height: 1.7),
                  ),
                ),
              ],
            ),
          ),
        ],
        const SizedBox(height: 12),
        if ((outcome.rawOutput ?? '').trim().isNotEmpty) ...[
          _RawExpandable(
            toggleKey: const Key('scan-raw-output-toggle'),
            valueKey: const Key('scan-raw-output'),
            title: 'خروجی خام مدل',
            subtitle: outcome.rawOutputTruncated
                ? 'خروجی به ۳۲ کیلوبایت محدود شده است؛ متن ناقص است. برای بررسی و عیب‌یابی.'
                : 'پاسخ خام مدل پیش از نرمال‌سازی؛ ممکن است خطا داشته باشد.',
            value: outcome.rawOutput!,
            emptyMessage: 'خروجی خامی از مدل ثبت نشده است.',
          ),
          const SizedBox(height: 9),
        ],
        _RawExpandable(
          toggleKey: const Key('scan-raw-text-toggle'),
          valueKey: const Key('scan-raw-text'),
          title: 'متن خام استخراج‌شده (OCR / PDF)',
          subtitle: 'برای بررسی و عیب‌یابی؛ ممکن است خطا داشته باشد',
          value: outcome.rawText,
          emptyMessage: 'متنی استخراج نشد.',
        ),
        const SizedBox(height: 10),
        InfoBanner(
          message: 'این نتیجه یک استخراج خودکار است و ممکن است کامل یا دقیق نباشد. پیش از صدور، همه اقلام، تعداد و قیمت‌ها را در ویرایشگر بررسی کنید. اپ هیچ قیمتی را حدس نمی‌زند و اختلاف مدل بازبین هرگز به‌صورت خودکار جایگزین خروجی اصلی نمی‌شود.',
          icon: Icons.fact_check_outlined,
          color: tone == AppColors.success ? AppColors.info : AppColors.warning,
        ),
      ],
    );
  }
}

class _RerunNotice extends StatelessWidget {
  const _RerunNotice({
    super.key,
    required this.message,
    required this.tone,
    required this.icon,
    this.onRetry,
  });

  final String message;
  final Color tone;
  final IconData icon;
  final VoidCallback? onRetry;

  @override
  Widget build(BuildContext context) {
    return GlassCard(
      padding: const EdgeInsets.all(12),
      radius: 16,
      borderColor: tone.withValues(alpha: 0.35),
      color: tone.withValues(alpha: 0.07),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Icon(icon, size: 18, color: tone),
          const SizedBox(width: 8),
          Expanded(
            child: Text(
              message,
              style: Theme.of(context).textTheme.bodySmall
                  ?.copyWith(fontSize: 10.8, height: 1.7),
            ),
          ),
          const SizedBox(width: 6),
          TextButton(
            key: const Key('scan-rerun-retry'),
            onPressed: onRetry,
            style: TextButton.styleFrom(
              minimumSize: const Size(48, 40),
              padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
            ),
            child: const Text(
              'تلاش دوباره',
              style: TextStyle(fontSize: 11, fontWeight: FontWeight.w700),
            ),
          ),
        ],
      ),
    );
  }
}

class _RawExpandable extends StatelessWidget {
  const _RawExpandable({
    required this.toggleKey,
    required this.valueKey,
    required this.title,
    required this.subtitle,
    required this.value,
    required this.emptyMessage,
  });

  final Key toggleKey;
  final Key valueKey;
  final String title;
  final String subtitle;
  final String value;
  final String emptyMessage;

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
            style: Theme.of(context).textTheme.titleSmall
                ?.copyWith(fontSize: 11.8),
          ),
          subtitle: Text(
            subtitle,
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

class _TryModelSheet extends StatelessWidget {
  const _TryModelSheet({required this.models, required this.currentModel});
  final List<RemoteAiModelInfo> models;
  final String? currentModel;

  @override
  Widget build(BuildContext context) {
    final current = (currentModel ?? '').trim();
    return SafeArea(
      key: const Key('scan-try-model-sheet'),
      top: false,
      child: SingleChildScrollView(
        padding: const EdgeInsets.fromLTRB(18, 4, 18, 18),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Row(
              children: [
                const IconBadge(
                  icon: Icons.swap_horiz_rounded,
                  color: AppColors.blue300,
                  size: 40,
                ),
                const SizedBox(width: 10),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        'امتحان مدل دیگر روی همین سند',
                        style: Theme.of(context).textTheme.titleMedium
                            ?.copyWith(fontSize: 14.5),
                      ),
                      const SizedBox(height: 2),
                      Text(
                        'همان تصاویر یا صفحه‌ها با مدل انتخاب‌شده دوباره تحلیل می‌شوند. نتیجه قبلی در تاریخچه و برای مقایسه حفظ می‌شود و چیزی خودکار ذخیره نمی‌شود.',
                        style: Theme.of(context).textTheme.labelSmall?.copyWith(
                          color: AppColors.textMid,
                          fontSize: 10.5,
                          height: 1.65,
                        ),
                      ),
                    ],
                  ),
                ),
                IconButton(
                  key: const Key('scan-try-model-cancel'),
                  tooltip: 'بستن',
                  onPressed: () => Navigator.of(context).pop(),
                  icon: const Icon(Icons.close_rounded),
                ),
              ],
            ),
            const SizedBox(height: 10),
            Container(
              padding: const EdgeInsets.all(6),
              decoration: BoxDecoration(
                color: AppColors.navy900.withValues(alpha: 0.5),
                borderRadius: BorderRadius.circular(16),
                border: Border.all(color: AppColors.border),
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  for (var i = 0; i < models.length; i++) ...[
                    if (i > 0)
                      Divider(
                        height: 1,
                        thickness: 0.6,
                        color: AppColors.border.withValues(alpha: 0.6),
                      ),
                    _TryModelOption(
                      key: Key('scan-try-model-${models[i].id}'),
                      model: models[i],
                      current: models[i].id == current,
                      onTap: () => Navigator.of(context).pop(models[i].id),
                    ),
                  ],
                ],
              ),
            ),
            const SizedBox(height: 8),
            Text(
              'فقط مدل‌هایی نمایش داده می‌شوند که سرور به‌عنوان مدل مجاز بینایی اعلام کرده است.',
              style: Theme.of(context).textTheme.labelSmall?.copyWith(
                color: AppColors.textLow,
                fontSize: 10.5,
                height: 1.6,
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _TryModelOption extends StatelessWidget {
  const _TryModelOption({
    super.key,
    required this.model,
    required this.current,
    required this.onTap,
  });

  final RemoteAiModelInfo model;
  final bool current;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return InkWell(
      onTap: onTap,
      borderRadius: BorderRadius.circular(12),
      child: ConstrainedBox(
        constraints: const BoxConstraints(minHeight: 48),
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 7),
          child: Row(
            children: [
              Icon(
                current
                    ? Icons.radio_button_checked_rounded
                    : Icons.radio_button_unchecked_rounded,
                size: 19,
                color: current ? AppColors.blue300 : AppColors.textLow,
              ),
              const SizedBox(width: 8),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  mainAxisAlignment: MainAxisAlignment.center,
                  children: [
                    Text(
                      model.displayLabel,
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                      style: Theme.of(context).textTheme.titleSmall
                          ?.copyWith(fontSize: 12.2),
                    ),
                    if (model.id.trim().isNotEmpty &&
                        model.id.trim() != model.displayLabel.trim())
                      Text(
                        model.id.trim(),
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        textDirection: TextDirection.ltr,
                        textAlign: TextAlign.right,
                        style: Theme.of(context).textTheme.labelSmall?.copyWith(
                          color: AppColors.textLow,
                          fontSize: 10.5,
                        ),
                      ),
                  ],
                ),
              ),
              const SizedBox(width: 6),
              if (current)
                const StatusBadge(label: 'مدل فعلی', tone: BadgeTone.info)
              else
                StatusBadge(
                  label: scanModelRoleBadge(model.role),
                  tone: switch (model.role) {
                    'primary' => BadgeTone.gold,
                    'fallback' => BadgeTone.info,
                    'verifier' => BadgeTone.warning,
                    _ => BadgeTone.neutral,
                  },
                ),
            ],
          ),
        ),
      ),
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
      padding: const EdgeInsets.symmetric(vertical: 8, horizontal: 5),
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
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            textAlign: TextAlign.center,
            style: Theme.of(context).textTheme.labelSmall
                ?.copyWith(fontSize: 10.5, color: AppColors.textLow),
          ),
        ],
      ),
    );
  }
}
