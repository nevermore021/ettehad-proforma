# گزارش تست بصری — نسخه ۲

## اجراشده (Widget-level، با فونت واقعی)
| Test ID | صفحه | اندازه‌ها | شرایط | نتیجه | مدرک |
|---|---|---|---|---|---|
| VIS-AUTH-01..05 | ورود گام موبایل | ۳۶۰×۸۰۰، ۳۹۳×۸۷۳، ۴۱۲×۹۱۵، ۴۸۰×۹۶۰، ۳۲۰×۵۶۸ | padding بالا ۴۴/پایین ۳۴ | PASS | `_work/auth_layout_test.log` |
| VIS-AUTH-06 | ورود با کیبورد | ۳۶۰×۶۴۰ + viewInsets ۲۸۰ | اسکرول به دکمه | PASS | همان |
| VIS-AUTH-07..08 | گام کد | ۳۶۰×۸۰۰، ۴۱۲×۹۱۵ | request واقعی (MockClient) | PASS | همان |
| VIS-AUTH-09 | خطای اعتبارسنجی | ۳۶۰×۶۴۰ | ورودی نامعتبر | PASS | همان |
| VIS-AUTH-10 | TextScale ۱٫۲۵ | ۳۶۰×۶۴۰ | بدون Overflow | PASS | همان |
| VIS-GOLD tokens | محاسبه WCAG | — | goldText ۱۱٫۹:۱، textLow ۵٫۳۱:۱ | PASS | در UI_UX_AUDIT |

**نکته:** این‌ها تست‌های widget هستند، نه اسکرین‌شات امولاتور. اسکرین‌شات واقعی دستگاه هنوز گرفته نشده (BLOCKER-004).

## اجرانشده (صادقانه)
- اسکرین‌شات واقعی امولاتور در ۴ اندازه از همهٔ صفحات (T-002).
- تست صفحه‌های خانه/قیمت‌نامه/ویرایشگر/پیش‌نمایش/اسکن روی دستگاه.
- چرخش صفحه/تبلت/سخت‌افزار ضعیف/اینترنت ضعیف/قطع.
- بررسی چشمی clipping، فونت، جدول‌ها روی دستگاه.

## تصاویر رندرشده با Flutter widget test (جانشین موقت امولاتور)

در نبود شتاب سخت‌افزاری امولاتور (BLOCKER-004)، برنامهٔ واقعی با دادهٔ نمونهٔ تستی (فاکتورها از قیمت واقعی کالای «زانویی ۹۰ درجه ۶ اینچ درزدار سنگین» کاتالوگ؛ کاربر/اعلان نمونه) و فونت Vazirmatn در \`flutter_tester\` رندر و به PNG ذخیره شد. این‌ها **اسکرین‌شات امولاتور نیستند** و باید صریحاً همین‌طور معرفی شوند.

- تست: \`app/test/v2_screenshot_test.dart\` — ۴ تست (هر اندازه یک تست) همه PASS؛ هیچ RenderFlex/Overflow exception ثبت نشد. خروجی: \`docs/screenshots/\` (۲۰ فایل، ۱٫۵× = ۵۴۰×۱۲۰۰ تا ۷۲۰×۱۴۴۰).
- اندازه‌ها: ۳۶۰×۸۰۰، ۳۹۳×۸۷۳، ۴۱۲×۹۱۵، ۴۸۰×۹۶۰؛ صفحات: \`auth\`، \`home\`، \`catalog\`، \`invoices\`، \`more\`.
- پوشش صفحه‌های دیگر (ویرایشگر، پیش‌نمایش، اسکن، مدل‌ها، لید، اعلان‌ها، شیت‌ها) در این رندر نیست — نیازمند امولاتور/تست بیشتر.

### تلاش‌های امولاتور (مدرک Blocked)
- \`emulator 37.4.5\` استخراج و AVD \`azin30\` (API 30 default x86_64) ساخته شد؛ package.xml دستی اضافه شد چون \`sdkmanager\` با JDK 17 خطای \`UnknownFormatConversionException\` می‌دهد.
- اجرای \`-accel off\` → «Software CPU emulation not supported… (set ANDROID_I_WANT_MY_TCG=yes)».
- اجرای با \`ANDROID_I_WANT_MY_TCG=yes\` و \`-gpu off\`/swiftshader → qemu در \`x86_64 emulation may not work without hardware acceleration!\` بلافاصله خارج شد (minidump ثبت شد؛ لاگ: \`_work/emu/emulator*.log\`).
- \`emulator -accel-check\`: «Android Emulator hypervisor driver is not installed on this machine»؛ نصب درایور/Hyper-V نیاز به دسترسی Administrator دارد و نشست بدون elevation است.
- نتیجه: **BLOCKER-004** ثبت شد. برای ادامه: نصب AEHD/WHPX با دسترسی مدیر، یا اتصال گوشی Android 11+ از طریق ADB.
