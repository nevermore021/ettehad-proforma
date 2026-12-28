import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:image_picker/image_picker.dart';

import '../../core/providers.dart';
import '../../core/theme/app_colors.dart';
import '../../widgets/common.dart';
import '../models/models_screen.dart';
import 'scan_processing_screen.dart';

Future<void> showScanSheet(BuildContext context, WidgetRef ref) async {
  await showAppSheet(context, const _ScanOptionsSheet());
}

class _ScanOptionsSheet extends ConsumerWidget {
  const _ScanOptionsSheet();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final models = ref.watch(modelManagerProvider);
    final remoteEnabled = ref
        .watch(appControllerProvider)
        .config
        .models
        .remoteAi
        .enabled;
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
                        'منبع سند را انتخاب کنید؛ متن با OCR داخلی یا هوش مصنوعی آنلاین استخراج و با کاتالوگ تطبیق داده می‌شود.',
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
            if (!models.loading && !models.ocrReady && remoteEnabled)
              const Padding(
                padding: EdgeInsets.only(bottom: 12),
                child: InfoBanner(
                  message: 'مدل OCR محلی نصب نیست؛ تصویر شما مستقیماً به سرویس هوش مصنوعی آنلاین سایت ارسال و نتیجه برای بازبینی نمایش داده می‌شود.',
                  icon: Icons.cloud_outlined,
                  color: AppColors.info,
                ),
              ),
            if (!models.loading && !models.ocrReady && !remoteEnabled)
              Padding(
                padding: const EdgeInsets.only(bottom: 12),
                child: InfoBanner(
                  message: 'مدل OCR فارسی هنوز نصب نشده است. برای خواندن عکس‌ها، ابتدا از بخش «مدل‌ها» آن را دانلود کنید (حدود ۳ مگابایت).',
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
            _ScanOption(
              key: const Key('scan-camera'),
              icon: Icons.photo_camera_outlined,
              title: 'گرفتن عکس با دوربین',
              subtitle: 'از پیش‌فاکتور دستی، لیست قیمت یا برگه خریدار عکس واضح بگیرید.',
              tint: AppColors.blue400,
              onTap: () => _pick(context, source: 'camera'),
            ),
            const SizedBox(height: 10),
            _ScanOption(
              key: const Key('scan-gallery'),
              icon: Icons.photo_library_outlined,
              title: 'انتخاب از گالری',
              subtitle: 'تا ۵ تصویر را هم‌زمان انتخاب کنید؛ برای اسناد چندصفحه‌ای مناسب است.',
              tint: AppColors.cyan,
              onTap: () => _pick(context, source: 'gallery'),
            ),
            const SizedBox(height: 10),
            _ScanOption(
              key: const Key('scan-pdf'),
              icon: Icons.picture_as_pdf_outlined,
              title: 'بارگذاری فایل PDF',
              subtitle: 'متن PDF مستقیم استخراج می‌شود؛ PDF اسکن‌شده با OCR داخلی پردازش می‌شود.',
              tint: AppColors.gold,
              onTap: () => _pick(context, source: 'pdf'),
            ),
            const SizedBox(height: 12),
            Row(
              children: [
                const Icon(
                  Icons.lock_outline_rounded,
                  size: 14,
                  color: AppColors.textLow,
                ),
                const SizedBox(width: 6),
                Expanded(
                  child: Text(
                    'اگر سرویس هوش مصنوعی آنلاین فعال باشد، تصویر برای تحلیل به سرور سایت ارسال می‌شود؛ کلید سرویس فقط روی سرور نگهداری می‌شود. در غیر این صورت پردازش روی گوشی انجام می‌شود.',
                    style: Theme.of(context).textTheme.labelSmall?.copyWith(
                      color: AppColors.textLow,
                      height: 1.6,
                      fontSize: 10.5,
                    ),
                  ),
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }

  Future<void> _pick(BuildContext context, {required String source}) async {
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
        paths = images
            .take(5)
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
        builder: (_) => ScanProcessingScreen(paths: paths, source: source),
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
