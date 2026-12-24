# دارایی‌های برند، آیکون‌ها و فونت‌ها

منبع اصلی: تصویر لوگوی ارائه‌شده توسط کاربر («آذین نیو پایپ ایران / پیش‌فاکتور») — بدون تغییر در متن یا طرح لوگو، فقط برش/تغییر اندازه/تولید آیکون و پس‌زمینه.

## فایل‌ها

| مسیر | توضیح |
|---|---|
| `brand/logo-source.jpg` | تصویر اصلی ورودی (کاربر) برای آرشیو |
| `brand/logo-{256,512,768,1024}.png` | لوگوی مربعی با کیفیت برای پروفایل/اسپلش/درباره |
| `brand/mark.png` | نشان/نشانواره برای کاربردهای کوچک |
| `android/app-icon-1024.png` | آیکون ۱۰۲۴×۱۰۲۴ برای فروشگاه‌ها |
| `android/play-store-icon.png` | آیکون ۵۱۲×۵۱۲ فروشگاه |
| `android/mipmap-*/ic_launcher*.png` و `ic_launcher_foreground/background.png` | آیکون‌های اندروید در چگالی‌های mdpi تا xxxhdpi + آیکون تطبیقی (foreground/background) |
| `android/mipmap-anydpi-v26/*.xml` و `android/values/ic_launcher_background.xml` | آیکون تطبیقی Adaptive Icon (API 26+) با پس‌زمینه سرمه‌ای `#06142E` |
| `splash/splash-logo.png` | نشان ۷۶۸×۷۶۸ RGBA برای اسپلش |
| `splash/splash-background.png` | پس‌زمینه اسپلش ۱۰۸۰×۱۹۲۰ (سرمه‌ای با هاله آبی/طلایی) |
| `splash/splash-android-12.png` / `-preview.png` | آیکون/پیش‌نمایش اسپلش Android 12+ |
| `splash/splash-android-12.md` | یادداشت فنی اسپلش |
| `fonts/Vazirmatn-*.ttf` | Vazirmatn Regular/Medium/SemiBold/Bold/ExtraBold + `OFL.txt`/`AUTHORS` |
| `models/` | متادیتای مدل‌های OCR/هوش مصنوعی (بدون فایل مدل؛ در `assets/models/models.json` و `docs/MODELS.md`) |

کپی‌های استفاده‌شده در اپ: `app/assets/brand/logo-512.png`، `app/android/app/src/main/res/mipmap-*`، `drawable/splash_logo.png` (برای اسپلش Android 12+) و `values/ic_launcher_background.xml` + `values-v31/styles.xml`.

## رنگ‌های برند

- سرمه‌ای اصلی: `#06142E` (پس‌زمینه اسپلش/آیکون)
- آبی صنعتی: `#2D8CFF` / `#2780DC`
- طلایی محدود: `#E3B25A` / `#E8BC68`
- نقره‌ای/متن: `#C9D6E8`, `#F6F9FF`, `#A9B8D0`

## فونت

Vazirmatn از مخزن رسمی (SIL Open Font License 1.1)؛ فایل مجوز در `assets/fonts/OFL.txt` است. در PDF هم از همین فونت‌ها (Regular/Medium/Bold/ExtraBold) استفاده می‌شود.

## نکته‌ها

- رنگ/پس‌زمینه آیکون تطبیقی با safe zone استاندارد (۶۶٪) تولید شده؛ لوگو در `ic_launcher_foreground` قرار دارد.
- متن/نشان لوگو تغییر نکرده؛ فقط resize و padding/پس‌زمینه اعمال شده است.
- لوگوی مستقل رسمی برای برندهای ایران اتصال/آذین لوله/نیوپایپ در مخزن نیست؛ در اپ از نشان کلی «آذین نیو پایپ ایران» و رنگ اختصاصی هر برند استفاده می‌شود و لینک سایت رسمی هر برند در `brands.json` ثبت است.
