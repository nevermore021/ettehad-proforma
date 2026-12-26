import 'package:flutter/material.dart';
import 'package:url_launcher/url_launcher.dart';

import '../../core/models/models.dart';
import '../../core/theme/app_colors.dart';
import '../../core/utils/formatters.dart';
import '../../widgets/common.dart';

Future<void> showPriceSourceSheet(BuildContext context, Catalog catalog) {
  return showAppSheet(
    context,
    SafeArea(
      top: false,
      child: Padding(
        padding: const EdgeInsets.fromLTRB(18, 4, 18, 20),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Row(
              children: [
                const IconBadge(
                  icon: Icons.fact_check_outlined,
                  color: AppColors.gold,
                ),
                const SizedBox(width: 10),
                Expanded(
                  child: Text(
                    'منبع و اعتبار لیست قیمت',
                    style: Theme.of(context).textTheme.titleLarge
                        ?.copyWith(fontSize: 15.5),
                  ),
                ),
                IconButton(
                  tooltip: 'بستن',
                  onPressed: () => Navigator.pop(context),
                  icon: const Icon(Icons.close_rounded),
                ),
              ],
            ),
            const SizedBox(height: 10),
            _row(
              context,
              'عنوان لیست',
              catalog.title.trim().isEmpty ? '—' : catalog.title.trim(),
            ),
            _row(
              context,
              'شماره لیست',
              catalog.listNo.trim().isEmpty ? '—' : catalog.listNo.trim(),
            ),
            _row(
              context,
              'تاریخ لیست',
              catalog.sourceDate.trim().isEmpty
                  ? '—'
                  : faDigits(catalog.sourceDate.trim()),
            ),
            _row(
              context,
              'برند',
              catalog.brand.trim().isEmpty ? '—' : catalog.brand.trim(),
            ),
            _row(
              context,
              'منبع',
              catalog.source.site.trim().isEmpty
                  ? '—'
                  : catalog.source.site.trim(),
            ),
            _row(
              context,
              'فایل منبع',
              catalog.source.fileName.trim().isEmpty
                  ? '—'
                  : catalog.source.fileName.trim(),
            ),
            if (catalog.source.pages > 0)
              _row(context, 'تعداد صفحات', faDigits(catalog.source.pages)),
            _row(
              context,
              'تعداد اقلام',
              '${faDigits(catalog.variantCount)} قلم در ${faDigits(catalog.categories.length)} دسته',
            ),
            if (catalog.source.sha256.trim().isNotEmpty)
              _row(context, 'SHA-256', catalog.source.sha256.trim(), ltr: true),
            if (catalog.notes.isNotEmpty) ...[
              const SizedBox(height: 6),
              Text(
                'یادداشت‌های رسمی لیست',
                style: Theme.of(context).textTheme.titleSmall
                    ?.copyWith(fontSize: 12),
              ),
              const SizedBox(height: 5),
              ...catalog.notes.map(
                (note) => Padding(
                  padding: const EdgeInsets.only(bottom: 5),
                  child: Row(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      const Padding(
                        padding: EdgeInsets.only(top: 5),
                        child: Icon(
                          Icons.circle,
                          size: 4,
                          color: AppColors.gold,
                        ),
                      ),
                      const SizedBox(width: 7),
                      Expanded(
                        child: Text(
                          note,
                          style: Theme.of(context).textTheme.bodySmall
                              ?.copyWith(fontSize: 10.5, height: 1.7),
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            ],
            if (catalog.source.pdfUrl.trim().isNotEmpty) ...[
              const SizedBox(height: 8),
              SoftButton(
                label: 'مشاهده فایل PDF اصلی منبع',
                icon: Icons.open_in_new_rounded,
                height: 48,
                onPressed: () async {
                  final uri = Uri.tryParse(catalog.source.pdfUrl.trim());
                  if (uri == null) return;
                  final ok = await launchUrl(
                    uri,
                    mode: LaunchMode.externalApplication,
                  );
                  if (!ok && context.mounted)
                    showAppSnack(
                      context,
                      'باز کردن لینک منبع ممکن نشد.',
                      error: true,
                    );
                },
              ),
            ],
            const SizedBox(height: 8),
            Text(
              'قیمت‌های این لیست از فایل رسمی بالا استخراج و بررسی شده‌اند. قیمت هر پیش‌فاکتور در زمان صدور ثبت (Snapshot) می‌شود و تغییرات بعدی لیست روی اسناد قبلی اثر ندارد.',
              style: Theme.of(context).textTheme.labelSmall?.copyWith(
                color: AppColors.textLow,
                fontSize: 10.5,
                height: 1.65,
              ),
            ),
          ],
        ),
      ),
    ),
  );
}

Widget _row(
  BuildContext context,
  String label,
  String value, {
  bool ltr = false,
}) {
  return Padding(
    padding: const EdgeInsets.symmetric(vertical: 3.5),
    child: Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        SizedBox(
          width: 90,
          child: Text(
            label,
            style: Theme.of(context).textTheme.labelSmall
                ?.copyWith(color: AppColors.textMid, fontSize: 10.5),
          ),
        ),
        Expanded(
          child: Text(
            value,
            textDirection: ltr ? TextDirection.ltr : TextDirection.rtl,
            textAlign: ltr ? TextAlign.left : TextAlign.right,
            style: Theme.of(context).textTheme.bodySmall?.copyWith(
              fontSize: 10.8,
              height: 1.55,
              color: AppColors.silverBright,
            ),
          ),
        ),
      ],
    ),
  );
}
