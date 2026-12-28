import 'package:flutter/material.dart';
import 'package:url_launcher/url_launcher.dart';

import '../../core/theme/app_colors.dart';
import '../../core/utils/app_version.dart';
import '../../core/utils/formatters.dart';
import '../../widgets/common.dart';
import '../reports/report_issue_sheet.dart';

class AboutScreen extends StatelessWidget {
  const AboutScreen({super.key});

  Future<void> _open(BuildContext context, String url) async {
    final uri = Uri.tryParse(url);
    if (uri == null) return;
    final ok = await launchUrl(uri, mode: LaunchMode.externalApplication);
    if (!ok && context.mounted)
      showAppSnack(context, 'باز کردن لینک ممکن نشد.', error: true);
  }

  @override
  Widget build(BuildContext context) {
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
        title: const Text(
          'درباره، منابع و راهنما',
          style: TextStyle(
            fontFamily: 'Vazirmatn',
            fontSize: 16,
            fontWeight: FontWeight.w700,
          ),
        ),
        actions: const [ReportIssueAction(page: '/about')],
      ),
      body: AppBackground(
        child: ListView(
          padding: const EdgeInsets.fromLTRB(16, 8, 16, 30),
          children: [
            const Center(child: AppLogo(size: 84, glow: true)),
            const SizedBox(height: 12),
            Text(
              'پیش‌فاکتور',
              textAlign: TextAlign.center,
              style: Theme.of(context).textTheme.titleLarge?.copyWith(
                fontSize: 20,
                fontWeight: FontWeight.w800,
                color: Colors.white,
              ),
            ),
            const SizedBox(height: 3),
            Text(
              'سامانه هوشمند قیمت و صدور پیش‌فاکتور\nآذین نیو پایپ ایران',
              textAlign: TextAlign.center,
              style: Theme.of(context).textTheme.bodySmall?.copyWith(
                fontSize: 10.8,
                height: 1.7,
                color: AppColors.silver,
              ),
            ),
            const SizedBox(height: 18),
            _AboutSection(
              icon: Icons.fact_check_outlined,
              title: 'منبع قیمت‌ها و اعتبار داده‌ها',
              color: AppColors.gold,
              children: [
                'قیمت‌ها فقط از لیست‌های قیمت رسمی و تأییدشده برندها بارگذاری می‌شوند. هر لیست شامل شماره لیست، تاریخ، فایل منبع و SHA-256 فایل است و در بخش «قیمت‌نامه» قابل مشاهده است.',
                'هیچ قیمتی حدس زده نمی‌شود و برای کالاهای فاقد قیمت، به‌جای عدد ساختگی، «قیمت ثبت نشده» نمایش داده می‌شود و امکان ثبت درخواست استعلام وجود دارد.',
                'اگر برای برندی لیست رسمی در دسترس نباشد، آن برند بدون قیمت نمایش داده می‌شود تا منبع رسمی منتشر و تأیید شود.',
                'قیمت‌های هر پیش‌فاکتور در زمان صدور به‌صورت Snapshot ثبت می‌شوند؛ تغییر بعدی کاتالوگ روی اسناد قبلی اثری ندارد.',
              ],
            ),
            const SizedBox(height: 11),
            _AboutSection(
              icon: Icons.document_scanner_outlined,
              title: 'OCR، هوش مصنوعی و محدودیت‌های واقعی',
              color: AppColors.cyan,
              children: [
                'متن اسناد با موتور OCR داخلی (Tesseract) و مدل‌های فارسی/انگلیسی که جداگانه دانلود می‌شوند روی همان گوشی استخراج می‌شود. خروجی OCR ممکن است ناقص یا نادرست باشد و باید بازبینی شود.',
                'آزمایش‌های ما نشان می‌دهد OCR فارسی برای نام کالاها و متن‌ها نسبتاً مناسب است، اما در خواندن اعداد و مبالغ چاپی با ارقام فارسی خطای جدی دارد. به همین دلیل اقلام و مبالغ مشکوک با «نیازمند بازبینی» علامت می‌خورند و قیمت‌های کاتالوگ فقط به‌عنوان پیشنهاد همراه با هشدار استفاده می‌شوند.',
                'در صورت ضعیف بودن نتیجه OCR، در صورت فعال بودن سرویس هوش مصنوعی آنلاین یا نصب مدل محلی، تحلیل هوشمند برای استخراج ساختار سند اجرا می‌شود. خروجی هوش مصنوعی نیز قطعی نیست و باید بازبینی شود.',
                'مدل هوش مصنوعی محلی (Gemma 4 E2B) حدود ۲٫۴۸ گیگابایت است و جدا از APK دانلود می‌شود. کیفیت اجرای مدل محلی به حافظه و پردازنده گوشی وابسته است؛ اگر پاسخ مدل کافی نبود، اقلام را دستی وارد یا اصلاح کنید.',
                'کلیدهای API سرویس‌های هوش مصنوعی فقط روی سرور سایت ذخیره می‌شوند و هرگز داخل اپلیکیشن قرار نمی‌گیرند.',
              ],
            ),
            const SizedBox(height: 11),
            _AboutSection(
              icon: Icons.privacy_tip_outlined,
              title: 'حساب کاربری، حریم خصوصی و امنیت',
              color: AppColors.blue300,
              children: [
                'ورود و ثبت‌نام فقط با شماره موبایل و کد یک‌بارمصرف انجام می‌شود. اپ ایمیل یا رمز عبور برای مشتریان ذخیره نمی‌کند. کد تأیید برای مدیر سایت ارسال می‌شود و پس از دریافت از پشتیبانی وارد می‌کنید.',
                'کد تأیید کوتاه‌عمر، یک‌بارمصرف و محدود به تعداد تلاش مشخص است. نشست‌ها با توکن امن ذخیره‌شده در حافظه محافظت‌شده گوشی نگهداری می‌شوند و با خروج از حساب باطل می‌شوند.',
                'درخواست‌های «دریافت لیست قیمت و مشاوره» فقط در پنل مدیریت ثبت می‌شوند. ارسال خودکار پیامک/واتساپ/بله تنها پس از پیکربندی سرویس‌دهنده در پنل سایت فعال می‌شود و تا آن زمان ارسال‌نشده باقی می‌ماند.',
              ],
            ),
            const SizedBox(height: 11),
            _AboutSection(
              icon: Icons.help_outline_rounded,
              title: 'راهنمای سریع استفاده',
              color: AppColors.violet,
              children: [
                '۱) در بخش «مدل‌ها» مدل OCR فارسی را دانلود کنید؛ برای خواندن اعداد و متن‌های لاتین، مدل انگلیسی را هم نصب کنید.',
                '۲) از دکمه «اسکن» عکس، گالری یا PDF را انتخاب کنید. نتیجه را با دقت بازبینی کنید و اقلام دارای هشدار را اصلاح نمایید.',
                '۳) در ویرایشگر، خریدار، اقلام، تخفیف، هزینه حمل، مالیات و تاریخ اعتبار را بررسی و سپس پیش‌نویس ذخیره یا پیش‌فاکتور را صادر کنید.',
                '۴) PDF پیش‌فاکتور را با «اشتراک‌گذاری»، «واتساپ» یا «چاپ» به مشتری برسانید. با «کپی و صدور جدید» می‌توانید سند جدید با قیمت‌های روز بسازید.',
                '۵) برای کالاهای بدون قیمت یا دریافت لیست رسمی، از فرم «دریافت لیست قیمت و مشاوره» استفاده کنید.',
              ],
            ),
            const SizedBox(height: 11),
            _AboutSection(
              icon: Icons.gavel_rounded,
              title: 'سلب مسئولیت و مجوزها',
              color: AppColors.textMid,
              children: [
                'این سند یک پیش‌فاکتور است و سند مالیاتی رسمی محسوب نمی‌شود. اعتبار آن تا تاریخ درج‌شده در سند و بر اساس شرایط توافق طرفین است.',
                'فونت Vazirmatn با مجوز SIL Open Font License 1.1 و مدل‌های OCR از tessdata_best (Apache-2.0) استفاده شده‌اند. مدل Gemma 4 با مجوز Apache-2.0 از Hugging Face (litert-community) دریافت می‌شود؛ مجوزها و اطلاعات بیشتر در مستندات پروژه آمده است.',
                'خروجی‌های OCR، هوش مصنوعی و مدل محلی ممکن است خطا داشته باشند؛ مسئولیت بازبینی نهایی اقلام و قیمت‌ها با کاربر است.',
              ],
            ),
            const SizedBox(height: 14),
            GlassCard(
              padding: const EdgeInsets.all(13),
              radius: 18,
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Text(
                    'پیوندها و منابع',
                    style: Theme.of(context).textTheme.titleSmall
                        ?.copyWith(fontSize: 12.3),
                  ),
                  const SizedBox(height: 8),
                  SoftButton(
                    label: 'وب‌سایت رسمی سامانه',
                    icon: Icons.language_rounded,
                    height: 48,
                    onPressed: () =>
                        _open(context, 'https://mohsenfathiai.ir/'),
                  ),
                  const SizedBox(height: 7),
                  SoftButton(
                    label: 'مستندات و مخزن پروژه در گیت‌هاب',
                    icon: Icons.code_rounded,
                    height: 48,
                    onPressed: () => _open(
                      context,
                      'https://github.com/nevermore021/ettehad-proforma',
                    ),
                  ),
                  const SizedBox(height: 7),
                  SoftButton(
                    label: 'صفحه انتشار نسخه‌ها',
                    icon: Icons.new_releases_outlined,
                    height: 48,
                    onPressed: () => _open(
                      context,
                      'https://github.com/nevermore021/ettehad-proforma/releases',
                    ),
                  ),
                ],
              ),
            ),
            const SizedBox(height: 14),
            Center(
              child: Text(
                'پیش‌فاکتور • نسخه ${faDigits(kAppVersion)}\nآذین نیو پایپ ایران',
                textAlign: TextAlign.center,
                style: Theme.of(context).textTheme.labelSmall?.copyWith(
                  color: AppColors.textLow,
                  fontSize: 10.5,
                  height: 1.7,
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _AboutSection extends StatelessWidget {
  const _AboutSection({
    required this.icon,
    required this.title,
    required this.color,
    required this.children,
  });
  final IconData icon;
  final String title;
  final Color color;
  final List<String> children;

  @override
  Widget build(BuildContext context) {
    return GlassCard(
      padding: const EdgeInsets.all(14),
      radius: 20,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              IconBadge(icon: icon, color: color, size: 34),
              const SizedBox(width: 9),
              Expanded(
                child: Text(
                  title,
                  style: Theme.of(context).textTheme.titleSmall
                      ?.copyWith(fontSize: 12.8, fontWeight: FontWeight.w700),
                ),
              ),
            ],
          ),
          const SizedBox(height: 9),
          ...children.map(
            (paragraph) => Padding(
              padding: const EdgeInsets.only(bottom: 7),
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Padding(
                    padding: const EdgeInsets.only(top: 6),
                    child: Icon(
                      Icons.circle,
                      size: 3.5,
                      color: color.withValues(alpha: 0.8),
                    ),
                  ),
                  const SizedBox(width: 8),
                  Expanded(
                    child: Text(
                      paragraph,
                      textAlign: TextAlign.right,
                      style: Theme.of(context).textTheme.bodySmall?.copyWith(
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
        ],
      ),
    );
  }
}
