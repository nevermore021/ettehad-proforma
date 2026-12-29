import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:image_picker/image_picker.dart';

import '../../core/models/models.dart';
import '../../core/providers.dart';
import '../../core/theme/app_colors.dart';
import '../../core/utils/formatters.dart';
import '../../widgets/common.dart';
import '../models/models_screen.dart';
import 'scan_history_screen.dart';
import 'scan_processing_screen.dart';
import 'scan_ui_utils.dart';

Future<void> showScanSheet(BuildContext context, WidgetRef ref) async {
  await showAppSheet(
    context,
    const _ScanOptionsSheet(key: Key('scan-options-sheet')),
  );
}

class _ScanOptionsSheet extends ConsumerStatefulWidget {
  const _ScanOptionsSheet({super.key});

  @override
  ConsumerState<_ScanOptionsSheet> createState() => _ScanOptionsSheetState();
}

class _ScanOptionsSheetState extends ConsumerState<_ScanOptionsSheet> {
  String? _selectedModelId;

  /// Server-allowlisted models only. Never invents a model the server did not
  /// advertise, and never offers a model that is not in the allowlist.
  List<RemoteAiModelInfo> _advertised(RemoteAiInfo remote) => remote.models
      .where((model) => model.id.trim().isNotEmpty)
      .toList(growable: false);

  String? _effectiveModel(RemoteAiInfo remote, List<RemoteAiModelInfo> models) {
    final ids = models.map((model) => model.id).toList(growable: false);
    if (_selectedModelId != null && ids.contains(_selectedModelId)) {
      return _selectedModelId;
    }
    final fallback = remote.defaultModelId;
    if (fallback != null && (ids.isEmpty || ids.contains(fallback))) {
      return fallback;
    }
    return models.isEmpty ? null : models.first.id;
  }

  @override
  Widget build(BuildContext context) {
    final models = ref.watch(modelManagerProvider);
    final state = ref.watch(appControllerProvider);
    final remote = state.config.models.remoteAi;
    final remoteEnabled = remote.enabled;
    final advertised = _advertised(remote);
    final selectedModel = _effectiveModel(remote, advertised);
    final maxPages = remote.maxAiPages > 0 ? remote.maxAiPages : 15;
    final pdfSubtitle = remoteEnabled
        ? 'صفحه‌های PDF (تا ${faDigits(maxPages)} صفحه) رندر و مستقیماً با مدل بینایی آنلاین تحلیل می‌شوند؛ نیازی به دانلود مدل OCR نیست.'
        : 'متن PDF مستقیم استخراج می‌شود؛ PDF اسکن‌شده با OCR داخلی پردازش می‌شود.';
    final gallerySubtitle = remoteEnabled
        ? 'تا ۱۰ تصویر را هم‌زمان انتخاب کنید؛ هر تصویر مستقیماً با مدل بینایی آنلاین تحلیل می‌شود.'
        : 'تا ۱۰ تصویر را هم‌زمان انتخاب کنید؛ مناسب اسناد چندصفحه‌ای. پردازش با OCR داخلی انجام می‌شود.';
    final cameraSubtitle = remoteEnabled
        ? 'از پیش‌فاکتور دستی، لیست قیمت یا برگه خریدار عکس واضح بگیرید؛ تصویر مستقیماً با مدل بینایی آنلاین تحلیل می‌شود.'
        : 'از پیش‌فاکتور دستی، لیست قیمت یا برگه خریدار عکس واضح بگیرید.';
    return SafeArea(
      top: false,
      child: SingleChildScrollView(
        padding: const EdgeInsets.fromLTRB(18, 0, 18, 20),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Row(
              children: [
                const IconBadge(
                  icon: Icons.document_scanner_outlined,
                  color: AppColors.blue300,
                  size: 44,
                ),
                const SizedBox(width: 11),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        'ثبت هوشمند پیش‌فاکتور',
                        style: Theme.of(context).textTheme.titleLarge,
                      ),
                      const SizedBox(height: 2),
                      Text(
                        'منبع سند را انتخاب کنید. تحلیل با مدل بینایی هوش مصنوعی آنلاین انجام می‌شود و نتیجه برای بازبینی نمایش داده می‌شود؛ OCR داخلی فقط جایگزین اختیاری است.',
                        style: Theme.of(context).textTheme.bodySmall
                            ?.copyWith(color: AppColors.textMid),
                      ),
                    ],
                  ),
                ),
                IconButton(
                  tooltip: 'بستن',
                  onPressed: () => Navigator.of(context).pop(),
                  icon: const Icon(Icons.close_rounded),
                ),
              ],
            ),
            const SizedBox(height: 14),
            if (remoteEnabled) ...[
              _buildModelSection(
                context,
                remote: remote,
                models: advertised,
                selectedModel: selectedModel,
              ),
              const SizedBox(height: 12),
            ],
            if (!models.loading && !models.ocrReady && remoteEnabled)
              InfoBanner(
                key: const Key('scan-ocr-optional-banner'),
                message: 'مدل OCR محلی نصب نیست؛ برای حالت آنلاین نیازی به آن نیست: تصویر یا صفحه‌های سند مستقیماً با مدل بینایی آنلاین سرور سایت تحلیل می‌شوند.',
                icon: Icons.cloud_outlined,
                color: AppColors.info,
              )
            else if (!models.loading && !models.ocrReady && !remoteEnabled)
              Padding(
                padding: const EdgeInsets.only(bottom: 12),
                child: InfoBanner(
                  message: 'هوش مصنوعی آنلاین روی سایت فعال نیست و مدل OCR فارسی هنوز نصب نشده است. برای خواندن عکس‌ها، ابتدا از بخش «مدل‌ها» آن را دانلود کنید (حدود ۳ مگابایت).',
                  icon: Icons.download_for_offline_outlined,
                  color: AppColors.warning,
                  actionLabel: 'مدل‌ها',
                  onAction: () {
                    Navigator.of(context).pop();
                    Navigator.of(context).push(
                      MaterialPageRoute<void>(
                        builder: (_) => const ModelsScreen(),
                      ),
                    );
                  },
                ),
              ),
            if (!models.loading && !models.ocrReady && remoteEnabled)
              const SizedBox(height: 12),
            _ScanOption(
              key: const Key('scan-camera'),
              icon: Icons.photo_camera_outlined,
              title: 'گرفتن عکس با دوربین',
              subtitle: cameraSubtitle,
              tint: AppColors.blue400,
              onTap: () => _pick(
                context,
                source: 'camera',
                model: remoteEnabled ? selectedModel : null,
              ),
            ),
            const SizedBox(height: 10),
            _ScanOption(
              key: const Key('scan-gallery'),
              icon: Icons.photo_library_outlined,
              title: 'انتخاب از گالری',
              subtitle: gallerySubtitle,
              tint: AppColors.cyan,
              onTap: () => _pick(
                context,
                source: 'gallery',
                model: remoteEnabled ? selectedModel : null,
              ),
            ),
            const SizedBox(height: 10),
            _ScanOption(
              key: const Key('scan-image-file'),
              icon: Icons.image_outlined,
              title: 'انتخاب فایل تصویر (JPG/PNG/WEBP/TIFF)',
              subtitle: 'برای فایل‌های ذخیره‌شده یا اسناد TIFF؛ تصویر روی دستگاه بررسی و در صورت نیاز به JPEG تبدیل می‌شود.',
              tint: AppColors.blue300,
              onTap: () => _pick(
                context,
                source: 'file',
                model: remoteEnabled ? selectedModel : null,
              ),
            ),
            const SizedBox(height: 10),
            _ScanOption(
              key: const Key('scan-pdf'),
              icon: Icons.picture_as_pdf_outlined,
              title: 'بارگذاری فایل PDF',
              subtitle: pdfSubtitle,
              tint: AppColors.gold,
              onTap: () => _pick(
                context,
                source: 'pdf',
                model: remoteEnabled ? selectedModel : null,
              ),
            ),
            const SizedBox(height: 12),
            SoftButton(
              key: const Key('scan-history-open'),
              label: 'تاریخچه اسکن‌ها',
              icon: Icons.history_rounded,
              height: 46,
              onPressed: () => _openHistory(context),
            ),
            const SizedBox(height: 12),
            Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                const Padding(
                  padding: EdgeInsets.only(top: 2),
                  child: Icon(
                    Icons.lock_outline_rounded,
                    size: 14,
                    color: AppColors.textLow,
                  ),
                ),
                const SizedBox(width: 6),
                Expanded(
                  child: Text(
                    remoteEnabled
                        ? 'در حالت آنلاین، تصویر یا صفحه‌های سند برای تحلیل به سرور سایت ارسال می‌شود و کلید سرویس فقط روی سرور نگهداری می‌شود. اگر مدل اصلی پاسخ معتبر ندهد، سرور فقط از مدل‌های مجاز جایگزین استفاده می‌کند. اگر سرویس آنلاین غیرفعال باشد، پردازش روی گوشی با OCR اختیاری انجام می‌شود.'
                        : 'هوش مصنوعی آنلاین روی سایت فعال نیست؛ پردازش روی گوشی با OCR داخلی انجام می‌شود و تصویر به سرور ارسال نمی‌شود.',
                    style: Theme.of(context).textTheme.labelSmall?.copyWith(
                      color: AppColors.textLow,
                      height: 1.6,
                      fontSize: 10.5,
                    ),
                  ),
                ),
              ],
            ),
            if (remoteEnabled && advertised.length > 1) ...[
              const SizedBox(height: 8),
              Text(
                'مدل انتخابی برای این اسکن استفاده می‌شود؛ در صورت خطا، سرور می‌تواند به مدل‌های جایگزین مجاز منتقل شود و نتیجه به‌همین دلیل با برچسب «جایگزین» مشخص می‌شود.',
                style: Theme.of(context).textTheme.labelSmall?.copyWith(
                  color: AppColors.textLow,
                  height: 1.6,
                  fontSize: 10.5,
                ),
              ),
            ],
          ],
        ),
      ),
    );
  }

  Widget _buildModelSection(
    BuildContext context, {
    required RemoteAiInfo remote,
    required List<RemoteAiModelInfo> models,
    required String? selectedModel,
  }) {
    if (models.isEmpty) {
      // The server may enable remote AI without advertising the model list
      // (older backend or admin misconfiguration). Be honest about it: the
      // scan still uses the server default, but no picker is fabricated.
      return InfoBanner(
        key: const Key('scan-model-unavailable'),
        message:
            'فهرست مدل‌های مجاز از سرور دریافت نشد؛ تحلیل با مدل پیش‌فرض سرور انجام می‌شود'
            '${remote.model.trim().isEmpty ? '' : ' (${remote.model.trim()})'}.',
        icon: Icons.info_outline_rounded,
        color: AppColors.info,
      );
    }
    final single = models.length == 1;
    final current = models.firstWhere(
      (model) => model.id == selectedModel,
      orElse: () => models.first,
    );
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Row(
          children: [
            const Icon(
              Icons.auto_awesome_rounded,
              size: 16,
              color: AppColors.blue300,
            ),
            const SizedBox(width: 6),
            Expanded(
              child: Text(
                'مدل تحلیل سند',
                style: Theme.of(context).textTheme.titleSmall
                    ?.copyWith(fontSize: 12.5),
              ),
            ),
            if (!single)
              Text(
                'فقط مدل‌های مجاز سرور',
                style: Theme.of(context).textTheme.labelSmall
                    ?.copyWith(color: AppColors.textLow),
              ),
          ],
        ),
        const SizedBox(height: 4),
        Text(
          single
              ? 'فقط یک مدل برای انتخاب در دسترس است؛ همان مدل استفاده می‌شود.'
              : 'مدل اصلی به‌صورت پیش‌فرض انتخاب شده است؛ برای امتحان مدل دیگر، یکی از گزینه‌های مجاز را انتخاب کنید.',
          style: Theme.of(context).textTheme.labelSmall
              ?.copyWith(color: AppColors.textMid, height: 1.6),
        ),
        const SizedBox(height: 8),
        if (single)
          Container(
            key: const Key('scan-model-readonly'),
            padding: const EdgeInsets.symmetric(horizontal: 11, vertical: 10),
            decoration: BoxDecoration(
              color: AppColors.surface.withValues(alpha: 0.86),
              borderRadius: BorderRadius.circular(14),
              border: Border.all(color: AppColors.border),
            ),
            child: Row(
              children: [
                const Icon(
                  Icons.check_circle_rounded,
                  size: 17,
                  color: AppColors.blue300,
                ),
                const SizedBox(width: 8),
                Expanded(
                  child: Text(
                    current.displayLabel,
                    style: Theme.of(context).textTheme.titleSmall
                        ?.copyWith(fontSize: 12),
                  ),
                ),
                _RoleBadge(role: current.role),
              ],
            ),
          )
        else
          Container(
            key: const Key('scan-model-picker'),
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
                  _ModelOption(
                    key: Key('scan-model-${models[i].id}'),
                    model: models[i],
                    selected: models[i].id == current.id,
                    onTap: () => setState(() {
                      _selectedModelId = models[i].id;
                    }),
                  ),
                ],
              ],
            ),
          ),
      ],
    );
  }

  Future<void> _openHistory(BuildContext context) async {
    final navigator = Navigator.of(context);
    navigator.pop();
    await navigator.push(
      MaterialPageRoute<void>(builder: (_) => const ScanHistoryScreen()),
    );
  }

  Future<void> _pick(
    BuildContext context, {
    required String source,
    String? model,
  }) async {
    final navigator = Navigator.of(context);
    navigator.pop();
    final messenger = ScaffoldMessenger.maybeOf(context);
    List<String> paths = const [];
    try {
      if (source == 'pdf') {
        final result = await FilePicker.pickFile(
          type: FileType.custom,
          allowedExtensions: const ['pdf'],
        );
        final path = result?.path;
        if (path == null) return;
        paths = [path];
      } else if (source == 'file') {
        final result = await FilePicker.pickFile(
          type: FileType.custom,
          allowedExtensions: const [
            'jpg',
            'jpeg',
            'png',
            'webp',
            'tif',
            'tiff',
          ],
        );
        final path = result?.path;
        if (path == null) return;
        paths = [path];
      } else if (source == 'camera') {
        final picker = ImagePicker();
        final image = await picker.pickImage(
          source: ImageSource.camera,
          imageQuality: 93,
          maxWidth: 2800,
          maxHeight: 3500,
        );
        if (image == null) return;
        paths = [image.path];
      } else {
        final picker = ImagePicker();
        final images = await picker.pickMultiImage(
          imageQuality: 93,
          maxWidth: 2800,
          maxHeight: 3500,
        );
        if (images.isEmpty) return;
        // Up to 10 images per scan; the vision gateway processes each page.
        paths = images
            .take(10)
            .map((image) => image.path)
            .toList(growable: false);
      }
    } catch (error) {
      messenger?.showSnackBar(
        const SnackBar(
          content: Text(
            'انتخاب فایل ممکن نشد. دسترسی لازم را بررسی و دوباره تلاش کنید.',
          ),
        ),
      );
      return;
    }
    if (paths.isEmpty) return;
    navigator.push(
      MaterialPageRoute<void>(
        builder: (_) =>
            ScanProcessingScreen(paths: paths, source: source, model: model),
      ),
    );
  }
}

class _RoleBadge extends StatelessWidget {
  const _RoleBadge({required this.role});
  final String role;

  @override
  Widget build(BuildContext context) {
    final tone = switch (role) {
      'primary' => BadgeTone.gold,
      'fallback' => BadgeTone.info,
      'verifier' => BadgeTone.warning,
      _ => BadgeTone.neutral,
    };
    return StatusBadge(label: scanModelRoleBadge(role), tone: tone);
  }
}

class _ModelOption extends StatelessWidget {
  const _ModelOption({
    super.key,
    required this.model,
    required this.selected,
    required this.onTap,
  });

  final RemoteAiModelInfo model;
  final bool selected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return Semantics(
      button: true,
      selected: selected,
      label: '${model.displayLabel} — ${scanModelRoleLabel(model.role)}',
      child: InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(12),
        child: ConstrainedBox(
          constraints: const BoxConstraints(minHeight: 48),
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 7),
            child: Row(
              children: [
                Icon(
                  selected
                      ? Icons.radio_button_checked_rounded
                      : Icons.radio_button_unchecked_rounded,
                  size: 19,
                  color: selected ? AppColors.blue300 : AppColors.textLow,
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
                        style: Theme.of(context).textTheme.titleSmall?.copyWith(
                          fontSize: 12.2,
                          color: selected ? AppColors.white : AppColors.silver,
                        ),
                      ),
                      if (model.id.trim().isNotEmpty &&
                          model.id.trim() != model.displayLabel.trim())
                        Text(
                          model.id.trim(),
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          textDirection: TextDirection.ltr,
                          textAlign: TextAlign.right,
                          style: Theme.of(context).textTheme.labelSmall
                              ?.copyWith(
                                color: AppColors.textLow,
                                fontSize: 10.5,
                              ),
                        ),
                    ],
                  ),
                ),
                const SizedBox(width: 6),
                _RoleBadge(role: model.role),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

class _ScanOption extends StatelessWidget {
  const _ScanOption({
    super.key,
    required this.icon,
    required this.title,
    required this.subtitle,
    required this.tint,
    required this.onTap,
  });

  final IconData icon;
  final String title;
  final String subtitle;
  final Color tint;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return GlassCard(
      onTap: onTap,
      padding: const EdgeInsets.all(13),
      radius: 18,
      borderColor: tint.withValues(alpha: 0.22),
      color: AppColors.surface.withValues(alpha: 0.86),
      child: Row(
        children: [
          IconBadge(icon: icon, color: tint, size: 46),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  title,
                  style: Theme.of(context).textTheme.titleMedium
                      ?.copyWith(fontSize: 14.5),
                ),
                const SizedBox(height: 3),
                Text(
                  subtitle,
                  style: Theme.of(context).textTheme.bodySmall
                      ?.copyWith(fontSize: 11.3, height: 1.55),
                ),
              ],
            ),
          ),
          const SizedBox(width: 8),
          Icon(
            Icons.arrow_back_rounded,
            color: tint.withValues(alpha: 0.9),
            size: 20,
          ),
        ],
      ),
    );
  }
}
