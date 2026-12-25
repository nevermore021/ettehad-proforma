# ممیزی مخفی‌ها و دادهٔ شخصی — اسکن تخصصی (Snapshot ۲۰۲۶-۱۲-۲۵)

> **قانون این سند:** هیچ مقدار مخفی یا شمارهٔ واقعی در آن نیامده است. همهٔ مقادیر ماسک شده‌اند
> (`ghp_****…****XXX` = سه کاراکتر آخر؛ موبایل `09****XXXX`؛ chat id `****…****XXX`).
> شواهد خام (JSON) در `_work/v2-audit/secrets/` بیرون از مخزن نگهداری می‌شود.

## ۰. حکم کلی

| محور | نتیجه |
|---|---|
| **CRITICAL** | **۰** — هیچ کلید خصوصی، گواهی یا keystore در هیچ سطحی افشا نشده |
| **HIGH** | **۲** — فقط **محلی** (بیرون مخزن): `_work/store-secrets.cjs` با متن‌نوشتهٔ `github_token` و `wpcc_key` (F-10، هنوز پابرجا) |
| **MEDIUM** | **۲** — (۱) `TELEGRAM_CHAT_ID` در تاریخچهٔ عمومی (F-04): **از `HEAD` و از ZIP توزیع حذف شد در `864f870`**؛ ۶ blob تاریخچه (`bba4e74..bbb3c52`) هنوز آن را دارند و فقط با بازنویسی تاریخچه پاک می‌شوند (نیاز به تأیید مالک)؛ (۲) مدیریت رمز keystore در `key.properties` محلی + Secret های CI |
| **LOW** | چند مورد — مسیرهای داخلی، ایمیل کاری، شمارهٔ تست، شمارهٔ عمومی تأمین‌کنندگان |
| **افشای عمومیِ زنده** | **هیچ توکن، کلید، رمز یا شمارهٔ موبایل مشتری** در مخزن عمومی، Release، لاگ‌ها یا باینری‌ها نیست. `TELEGRAM_CHAT_ID` از `HEAD`/ZIP حذف شد (`864f870`) اما در تاریخچهٔ عمومی باقی است تا بازنویسی/جایگزینی. |

**وضعیت Remediation نسبت به ممیزی قبلی (به‌روزشده ۲۰۲۶-۱۲-۲۵ ۱۴:۱۰):** F-04 (chat id) **در HEAD/ZIP بسته شد (`864f870`)، در تاریخچه باز** · F-05 (run حذف‌شده) **تأیید** (404) · F-10 (`store-secrets.cjs`) **باز و رفع نشده**. جزئیات: بخش ۱۰.

---

## ۱. دامنه و روش

### ۱.۱ سطوح بررسی

| سطح | روش | حجم |
|---|---|---|
| تاریخچهٔ Git (همهٔ Ref ها) | `git rev-list --objects --all` + `git cat-file --batch` | **۳۳۰ blob**، ۱۸ commit، شاخه‌های `main`/`develop`، تگ `v1.0.0` |
| اشیای بی‌مرجع | `git fsck --unreachable --no-reflogs` | ۱ تگ annotated (`e4c173e6` → `d7ccd93`) |
| داخل آرشیوها | هر ZIP تا عمق ۴ با inflate باز شده (۵ نسخهٔ `backend/dist/azin-proforma-api.zip`) | ۵ ZIP |
| Working tree | `git ls-files` (tracked) + `--others --exclude-standard` (untracked) + `--others --ignored` (ignored) | ۱۰٬۶۶۲ فایل / ۹۲۰ MB (+ ۱۲ فایل بزرگ ۲.۵ GB در پیگیری) |
| GitHub عمومی | REST API (repo, releases, assets, workflows, runs, logs, artifacts, webhooks, deploy_keys, secret_scanning) | ۵۶ run، ۱۲۸ job، ۳۱ artifact |
| باینری‌های Release | APK/AAB محلی که SHA-256 آن‌ها با digest منتشرشدهٔ `v1.0.0` **دقیقاً برابر** است، بازگشایی کامل | APK 512 ورودی، AAB 527 ورودی |

### ۱.۲ تطبیق دقیق با مقادیر واقعی

فهرست نام کلیدهای `.secrets/secrets.json` (بدون مقدار): `wpcc_key`, `github_token`, `telegram_bot_token`, `telegram_chat_id`, `android_keystore_password`, `wp_user`.
هر blob، ورودی ZIP، لاگ، artifact و باینری با **مقدار واقعی** به‌صورت `raw / base64 / base64url / hex / json-escaped` و همچنین ۴۸ بایت اول و کل `azin-release.jks` به‌صورت base64 مقایسه شد (فقط در حافظه).

### ۱.۳ الگوها (مستقل از مقادیر)

`gh[pousr]_` (GitHub PAT، ۳۶) · `wpcc_` · `-----BEGIN … PRIVATE KEY-----` · JWT `eyJ…` · توکن بات تلگرام (سه شکل: URL، بدون پیشوند، `ENV`) · `chat_id…=…` · `placeholder="-?\d{6,}"` · موبایل ایران (`+98`/`0098`/`0` + `9xx`) · `storePassword=`/`keyPassword=` · انتساب `password`.

### ۱.۴ اسکنر قابل تکرار — `scripts/security/secret-scan.mjs`

```bash
node scripts/security/secret-scan.mjs [repoPath] --git <git.exe> --json <out.json> [--no-history] [--include-ignored] [--max-bytes N] [--quiet]
```

- خروجی: exit **0** = بدون HIGH/CRITICAL؛ exit **1** = HIGH/CRITICAL؛ exit **2** = خطا.
- الگوریتم خطی (`MAX_LINE=4000`)، حساس به اندازهٔ فایل نیست؛ ورودی‌های ZIP را باز می‌کند.
- **Positive control ها (همه پاس شد):** `ghp_`(36) → HIGH · `wpcc_` → HIGH · PEM → CRITICAL · توکن جعلی **داخل ZIP ساختگی** → HIGH · توکن تلگرام در سه شکل → HIGH. Negative sample ها نادیده گرفته شدند. مخزن تمیز → exit 0.

> **نکتهٔ روش‌شناختی:** جست‌وجوی بایت خام روی آرشیو، جواب **غلط منفی** می‌دهد؛ ورودی `class-azin-admin.php` در ZIP با DEFLATE (method 8) ذخیره شده و متن تا زمان inflate نامرئی است. اسکنر به همین دلیل آرشیوها را باز می‌کند. (این مورد در حین ممیزی به‌صورت تجربی تأیید شد.)

---

## ۲. تاریخچهٔ Git

### ۲.۱ تطبیق دقیق — تنها یک مقدار پیدا شد

| کلید | در تاریخچه | در ZIP ها |
|---|---|---|
| `telegram_chat_id` | **بله** (F-04؛ فقط در ۶ blob تاریخی `bba4e74..bbb3c52`، **نه در HEAD از `864f870`**) | **بله** (۴ نسخهٔ تاریخی؛ ZIP فعلی `38d9e7e8…` تمیز) |
| `wpcc_key` · `github_token` · `telegram_bot_token` · `android_keystore_password` · `wp_user` · بایت‌های keystore | **خیر** | **خیر** |

### ۲.۲ مسیرهای حساس هرگز کامیت نشده‌اند

`*.log` · `_work/` · `key.properties` · `*.jks` · `.env*` · `secrets.json` → **۰** مسیر حساس در کل تاریخچه، **۰** commit افزودن. `_work/` و `*.log` از کامیت اول (`ffdcd14`) در `.gitignore` بوده‌اند.

### ۲.۳ F-04 — `TELEGRAM_CHAT_ID` در تاریخچه (HEAD/ZIP بسته شد در `864f870`؛ تاریخچه باز)

| مورد | جزئیات |
|---|---|
| فایل | `backend/wordpress-plugin/includes/class-azin-admin.php` |
| محل | input `id="azin_otp_telegram_chat_ids"` → صفت `placeholder="…"`؛ عدد ۹ رقمی مثبت، **بایت‌به‌بایت برابر** `.secrets.telegram_chat_id` (`****…****299`) |
| commit معرفی | **`bba4e74`** (خط ۱۹۰، blob `6cabedea`) |
| وضعیت فعلی | placeholder از `807a039` به بعد **`123456789`** (نمونهٔ عمومی؛ تأیید شد ≠ chat id زنده، `secrets.json` مقایسه شد فقط از نظر برابری). مقدار قدیمی در blob `d6dccaff` (`358f55a..807a039`) باقی است |
| **روی گیت‌هاب عمومی** | **بله، در تاریخچه.** `refs/heads/main` ریموت = `80ab7ea` = HEAD محلی؛ tip تمیز، اما commit های `bba4e74..807a039` به‌راحتی قابل checkout هستند |
| درون ZIP | blob های تاریخی `7bd87cee`(`bba4e74`) · `2b700829`(`ac4d785`) · `b2fffc8e`(`40422b3`) · `c2942ae8`(`bbb3c52`) — همگی در `azin-proforma-api/includes/class-azin-admin.php`. **ZIP فعلی (`864f870`) sha256 `38d9e7e8ee3fcf0c055c45e6f6fd293f8b713d2f30c9fa68aaf4766ce27e0952`: ۰ hit در هر ۲۴ entry** |
| تگ `v1.0.0` | **تمیز** — admin blob `a93a6afc`، zip `c40990d6`، ۰ hit |

> ریسک واقعی: شناسهٔ chat به‌تنهایی توکن نیست، اما مهاجم با داشتن bot token (بدون این id) نمی‌توانست پیام بفرستد؛ اکنون **نیمهٔ لازمِ ارسالِ اسپم/فیشینگ به چَت ادمین** عمومی است و در صورت لو رفتن توکن، هدف مشخص است. مقدار باید **سوخته** تلقی شود.

### ۲.۴ بقیهٔ hits = fixture / ارجاع (INFO)

- `storePassword=/keyPassword=` در workflow ها → ارجاع به `${{ secrets.* }}` (نه مقدار)
- `const TOKEN_META = 'azin_auth_tokens'` — نام meta key
- موبایل‌های تست ترتیبی `0912345678…` (×۴۵) در `app/test/*`، `scripts/backend-test*.mjs`، `scripts/php-unit/run.php:375`، `docs/API_CONTRACT.md:107`
- رمز جعلی `secret` + ۳ رقم در تست endpoint بازنشسته (`scripts/backend-test.mjs:362`)؛ موبایل جعلی مشتری `93****0000` (`backend-test.mjs:606`)
- هویت tagger: `Azin Proforma <dev@mohsenfathiai.ir>` (ایمیل کاری، LOW)

---

## ۳. Working tree / محلی (بیرون مخزن)

### ۳.۱ HIGH — F-10 هنوز موجود است: `_work/store-secrets.cjs`

مسیر: `C:\important_mohsen\_work\store-secrets.cjs` (۴۴۶ بایت، بیرون مخزن، هرگز کامیت نشده).
حاوی **متن‌نوشتهٔ دقیق** `github_token` (`****…****74A`)، `wpcc_key` (`****…****4b7`) و `wp_user`.
**عمل:** فوراً حذف شود. این فایل دلیل اصلی چرخش هر دو کلید است.

### ۳.۲ مورد انتظار (LOW)

`app/android/key.properties` حاوی `android_keystore_password` دقیق است — ignored و فقط محلی؛ `storePassword == keyPassword` (۲۴ کاراکتر). این محل طبیعی این رمز است، اما تکرار یک رمز برای store و key، سطح دسترسی را یکسان می‌کند.

### ۳.۳ لاگ‌ها و اسکریپت‌های `_work`

- `_work\*.log` (۵ فایل) و لاگ‌های `_work` والدي (`deploy_otp_channels`, `notify`, `publish-release`, `gh_dryrun_success`): **۰** hit (توکن/موبایل/chat).
- `_work\otp\{cleanup,test-delivery,email-e2e}.mjs`: موبایل‌های تست ترتیبی (`91****2233/44/55`) که **API زنده** را صدا می‌زنند؛ `cleanup.mjs` همچنین Gmail اپراتور را دارد. → fixture تست (LOW)، هرگز کامیت نشده.
- ۱۲ فایل بزرگ (۲.۵ GB: دیتاست‌های عمومی OCR، وزن مدل‌ها، ایمج امولاتور) که اسکن اولیه رد کرده بود، جداگانه با chunk + overlap اسکن شدند: **۰** hit.
- شماره‌های شبیه موبایل در `_work\research\*.html` و `_work\pricing\sites\*.txt` = `tel:` عمومی تأمین‌کنندگان (LOW، نه PII مشتری).

### ۳.۴ حکم

**هیچ شمارهٔ موبایل واقعی مشتری در working tree نیست.** تنها افشای موبایلِ شخص واقعی، همان run حذف‌شدهٔ Actions است (F-05) که دیگر در دسترس نیست.

---

## ۴. گیت‌هاب عمومی (API، ۲۰۲۶-۱۲-۲۵)

| مورد | نتیجه |
|---|---|
| مخزن | public، ۰ fork، ۰ star، پیش‌فرض `main` |
| Release | **۱** (`v1.0.0`، ۲۰۲۶-۱۲-۲۴T12:09:52Z)؛ ۴ asset |
| Workflow | ۵ (ci, notify, release, security, dependabot)؛ `otp-relay.yml` حذف شده |
| Secret های Actions | ۸: `ANDROID_KEYSTORE_BASE64`, `ANDROID_KEYSTORE_PASSWORD`, `ANDROID_KEY_ALIAS`, `ANDROID_KEY_PASSWORD`, `TELEGRAM_BOT_TOKEN`, `TELEGRAM_CHAT_ID`, `WPCC_KEY`, `WP_BASE_URL` |
| Run | ۵۶ |
| Job log | **۱۰۵/۱۲۸** دانلود و اسکن شد (۶.۰۴ MB) → **۰** hit. ۲۳×404 همگی job های `skipped` هستند |
| Gitleaks SARIF | ۲۴ artifact، همگی `results=0` |
| Webhooks / Deploy keys | ۰ / ۰ |
| `secret_scanning/alerts` | **404** (قابلیت فعال نیست یا scope توکن کافی نیست — ممیزی قبلی `[]` گزارش کرده بود که دقیق نبود) |

### ۴.۱ Assets منتشرشدهٔ `v1.0.0`

| Asset | حجم | بررسی |
|---|---|---|
| `azin-proforma-1.0.0-arm64.aab` | ۵۹.۷ MB | digest `sha256:b71c2b93…` — **بایت‌به‌بایت با فایل محلی برابر** → اسکن کامل، ۵۲۷ ورودی، ۰ hit |
| `azin-proforma-1.0.0-arm64.apk` | ۷۵.۳ MB (dl=5) | digest `sha256:d1348b43…` — **بایت‌به‌بایت برابر** → اسکن کامل، ۵۱۲ ورودی، ۰ hit |
| `SHA256SUMS-1.0.0.txt` | ۱۹۲ B | دانلود شد؛ فقط hash |
| `update.json` | ۳۷۹۰ B | دانلود شد؛ فقط changelog / hash / URL عمومی |

اسکن باینری شامل `libapp.so`، `classes*.dex`، همهٔ `.so` و `flutter_assets` بود (۰ ورودی ناخوانا). APK متادیتای build دارد: `androidGradlePluginVersion=9.3.1` و `version-control-info: NO_SUPPORTED_VCS_FOUND` (یعنی commit hash لو نمی‌رود). APK debug (۱۷۹ MB) هم تمیز است.

### ۴.۲ Artifact های Actions

- **`release-artifacts` `17788706133`** (۸۹.۶ MB، از Release run #3 `51634834372`، `workflow_dispatch@75cc9cf`، موفق — حالت dry_run): دانلود و **بازگشایی کامل** (۱٬۰۴۲ ورودی شامل `app-release.apk`، dex، `libapp.so`) → **۰** hit.
- **۶ artifact `azin-proforma-android-release`** (~۹۰ MB هرکدام): byte-scan **نشد**. دلیل: همان pipeline ساخت است و باینری‌های Release با digest یکسان از همین pipeline به‌طور کامل اسکن و تمیز یافت شد؛ یک نمونه از همین نوع artifact هم کامل اسکن شد. → **ریسک باقی‌مانده** (بخش ۷).

### ۴.۳ F-05 — run حذف‌شده `51605338769`

`GET /actions/runs/51605338769` → **HTTP 404** تأیید شد. لاگ‌های آن دیگر در دسترس نیست (نه از API، نه عمومی). run قبلیِ «لگ‌های در دسترس نیست» (`51608823511`) بسته شد: ۳ job، ۲۰۰، تمیز.

---

## ۵. فهرست چرخش کلیدها (Key-Rotation List)

| کلید | اولویت | دلیل | وضعیت افشا |
|---|---|---|---|
| **`wpcc_key`** | **HIGH — فوری** | متن‌نوشته در `store-secrets.cjs`؛ در Secret های CI؛ در فراخوانی‌های API زندهٔ `_work/otp/*` | **آفشا در محلی**؛ در Git/عمومی: نه |
| **`github_token`** | **HIGH — فوری** | متن‌نوشته در همان فایل؛ scope `contents:write` | **آفشا در محلی**؛ در Git/عمومی: نه |
| `TELEGRAM_CHAT_ID` | **MED — فوری (جایگزینی)** | در تاریخچهٔ `main` عمومی کامیت شده (tip/ZIP تمیز از `864f870`) | **عمومی (تاریخی)** — chat id قابل rotation نیست؛ فقط جایگزینی گروه/بات |
| `android_keystore_password` + `ANDROID_KEY_PASSWORD` | MED — برنامه‌ریزی‌شده | Secret های CI + `key.properties` محلی؛ store==key | افشا نشده (احتیاطی) |
| `telegram_bot_token` | MED — برنامه‌ریزی‌شده | Secret های CI؛ سرور؛ توکن سرور (F-05 را ببینید) | در Git/لاگ‌ها: نه |
| `WP_BASE_URL` | LOW | فقط hostname عمومی است | عمومی (بدون ریسک) |

**اقدامات الزامی (به ترتیب):**

1. **حذف** `_work\store-secrets.cjs` — همین امروز.
2. **چرخش** `github_token` (PAT جدید، scope حداقلی) و `wpcc_key` (کلید جدید در وردپرس).
3. **chat id:** ~~مقدار فعلی را از placeholder حذف کنید~~ **انجام شد (`864f870`، placeholder `123456789`)**. باقی: ساخت گروه/بات جدید برای OTP، انتقال `TELEGRAM_CHAT_ID` در Secret های Actions و تنظیمات پلاگین، و id فعلی را سوخته تلقی کنید (تا بازنویسی تاریخچه، مقدار در commit های عمومی قابل مشاهده است).
4. **بازنویسی تاریخچه** `bba4e74..HEAD` با `git filter-repo` برای حذف chat id از admin PHP و **بازسازی ZIP** (`backend/dist/azin-proforma-api.zip` در ۴ blob آن مقدار را دارد)، سپس force-push و درخواست پاک‌سازی cache گیت‌هاب (GitHub Support)؛ یا پذیرش ریسک و صرفاً جایگزینی chat (گزینهٔ دوم سریع‌تر و کافی است، زیرا id جایگزین شده است).
5. `storePassword ≠ keyPassword` در keystore.
6. اجرای `secret-scan.mjs` در `security.yml` به‌عنوان gate (امروز فقط gitleaks هست که rule ی برای chat id عددی ندارد).

---

## ۶. افشای دادهٔ شخصی — مکان‌های دقیق

| مورد | مکان | شدت |
|---|---|---|
| Telegram chat id ادمین (با بات، قابل ارسال پیام) | فقط تاریخچه: `class-azin-admin.php:190/195` در `bba4e74..807a039` + ۴ blob ZIP تاریخی. **HEAD (`864f870`+) و ZIP فعلی: تمیز** | **MEDIUM (تاریخی)** |
| مسیرهای داخلی `C:\Users\HP\…` و `C:\important_mohsen\…` | `docs/MODELS.md:298`، `docs/PRICE_SOURCES.md:307`، `docs/API_CONTRACT.md:283`، `README.md:99`، `docs/INSTALL.md:73` | LOW |
| مسیر فایل مخفی | در ۸ فایل tracked (README، INSTALL، API_CONTRACT، security-audit، ۴ اسکریپت) به‌عنوان **مسیر** (نه مقدار) | INFO |
| ایمیل کاری `no-reply@mohsenfathiai.ir` | `class-azin-admin.php`، `docs/audits/security-audit.md` | INFO |
| ایمیل اپراتور (Gmail) | فقط `_work\otp\cleanup.mjs` (بیرون مخزن) | LOW |
| ایمیل نویسندهٔ فونت (عمومی، copyright) | `assets/fonts/AUTHORS.txt:9` | INFO — بدون اقدام |
| tagger `Azin Proforma <dev@mohsenfathiai.ir>` | تگ‌ها | INFO |
| شمارهٔ عمومی تأمین‌کنندگان (`tel:`) | `_work\research\*.html`، `_work\pricing\sites\*.txt` | INFO |
| موبایل مشتری (شخص واقعی) | **فقط** run حذف‌شدهٔ Actions (F-05، 404) | بسته شد |

---

## ۷. ریسک‌های باقی‌مانده و محدودیت‌ها

1. **۶ artifact بزرگ `azin-proforma-android-release`** byte-scan نشد (~۵۴۰ MB). همان pipeline؛ Release با digest یکسان اسکن و تمیز است؛ chat id فقط در PHP سرور است و به اپ Flutter راه نمی‌یابد. قابل اجرا: `node gh-artifact-scan.mjs <id…>`.
2. **`secret_scanning/alerts` → 404**: نمی‌توان تأیید کرد که GitHub خودش هشداری ندارد؛ قابلیت باید فعال یا توکن با scope کافی داده شود.
3. **gitleaks در `security.yml`** chat id عددی را نمی‌گیرد (rule ندارد) — یافتهٔ F-04 از همین‌جا عبور کرده است.
4. **تگ `v1.0.0` تمیز است** اما تاریخچهٔ `bba4e74..HEAD` سالم نیست؛ تا بازنویسی/جایگزینی، مقدار عمومی باقی می‌ماند.
5. **AAB/APK با کلید `azin-release.jks`** امضا شده‌اند. رمز این keystore افشا نشده، اما در صورت چرخش باید همان کلید برای به‌روزرسانی اپ باقی بماند (امضای متفاوت = نصب‌نشدن آپدیت). اکنون نیازی به چرخش keystore نیست.
6. **دسترسی محلی به دیسک** = دسترسی به همه‌چیز. تا وقتی `key.properties` و `store-secrets.cjs` متن‌نوشته‌اند، مرز دفاعی فقط ACL دیسک است.
7. بازهٔ اسکن: مخزن + `_work` والد. `.secrets\` (شامل `gh_user.json`، `repos.json`، `owner-provided-2026-12-25.json`) فقط از نظر **نام** دیده شد، نه محتوا.

---

## ۸. تأیید ادعاهای ممیزی قبلی (`security-audit.md`)

| ادعا | وضعیت |
|---|---|
| F-04: chat id کامیت شده | **درست در زمان ممیزی — HEAD/ZIP بسته شد در `864f870`**؛ تاریخچه (`bba4e74..807a039`) هنوز باز |
| F-05: run `51605338769` حذف شده | **درست — 404** |
| F-10: `store-secrets.cjs` با مقادیر متن‌نوشته | **درست — رفع نشده، فایل هنوز موجود است** |
| «۲۰۱ blob / ۹ commit» | کهنه — اکنون **۳۳۰ blob / ۱۸ commit** |
| «هیچ credential ای در تاریخچه نیست» | **تأیید** (با ۹ انکودینگ و داخل ZIP) |
| `_work/` و `*.log` هرگز کامیت نشده‌اند | **تأیید** (از کامیت اول در `.gitignore`) |
| `secret_scanning/alerts` → `[]` | **نادقیق** — پاسخ 404 است، نه آرایهٔ خالی |
| لاگ‌های run لغوشده در دسترس نیست | **بسته شد** — ۳ job، ۲۰۰، تمیز |
| BLOCKER-002 / چرخش کلیدها | **پابرجا** |
| «بازنویسی تاریخچه» | **هنوز انجام نشده** |

---

## ۱۰. Remediation انجام‌شده — F-04 (۲۰۲۶-۱۲-۲۵، commit `864f870`)

همهٔ موارد زیر با **اجرا واقعی** انجام و لاگ آن‌ها بیرون از مخزن نگهداری شده است.

| گام | چه شد | مدرک |
|---|---|---|
| ۱ | `placeholder` فیلد «شناسه‌های چت تلگرام» از chat id زنده به نمونهٔ عمومی `123456789` تغییر کرد (`class-azin-admin.php:195`). `php -l` پاس. | diff در `864f870` |
| ۲ | **برابری‌سنجی:** placeholder جدید ≠ `secrets.json.telegram_chat_id` (۹ رقم، پایان `…299`) — فقط نتیجهٔ بولی چاپ شد، مقدار هرگز چاپ نشد. | خروجی `False` |
| ۳ | **بازسازی ZIP توزیع** نه از working tree (که تغییرات تست‌نشدهٔ `catalog`/`invoices`/`reports.php` دارد) بلکه از **درخت commit‌شده (`git show HEAD:…`)** + همین یک تغییر؛ فرمت ZIP عیناً از `scripts/deploy-backend.mjs` (`deflateRaw level 9`، mode `0644`، flag UTF-8). ۲۴ entry = دقیقاً درخت HEAD؛ تنها تفاوت `admin.php`. `testzip` OK. | `build_dist_from_head.mjs`، `verify_zip.py` → `entries differing from HEAD: ['includes/class-azin-admin.php']`، `chat-id hits anywhere in zip: []` |
| ۴ | **تست رگرسیون** در `scripts/php-unit/run.php` («Distribution hygiene»): placeholder == `123456789`؛ و وقتی `AZIN_TELEGRAM_CHAT_ID` ست شده باشد placeholder ≠ آن. **۱۲۲/۱۲۲ ×۲** (با/بدون env). **کنترل منفی:** همان تست روی درخت `807a039` → `FAIL … got [<chat id زنده، ماسک‌شده ****…****299>]`. | `php-unit-run1-with-live-id.txt`، `php-unit-run2-ci-mode.txt`، `php-unit-negative-control.txt` |
| ۵ | **نصب واقعی ZIP** روی سایت WP محلی با `Plugin_Upgrader::install()` (همان مسیر wp-admin → Upload Plugin، `clear_destination`): `install_result: true`، ۲۴ فایل روی دیسک، placeholder روی دیسک `123456789`، **۰ hit** مقدار قدیمی در کل پلاگین نصب‌شده، پلاگین active. | `zip-install-local.txt` |
| ۶ | **رگرسیون عملکردی** روی پلاگینِ نصب‌شده از ZIP: T1.1c **۱۸/۱۸**، T1.2d **۳۸/۳۸**. | `_work/v2-audit/t1_1c/`, `t1_2d/` |
| ۷ | `secret-scan.mjs` بعد از remediation: CRITICAL 0 · HIGH 0 · MEDIUM 8 = **۲ tracked** (placeholder عمومی `…789`؛ rule به هر placeholder عددی حساس است، نه مخفی) + **۶ history** (blob های تاریخی؛ بدون تغییر، مورد انتظار). | `secret-scan-after-fix.json`، `secret-scan-precommit.json` |
| ۸ | commit + push `864f870` → `origin/main`. Security workflow **success**. CI workflow failure داشت که ربطی به این تغییر نداشت (format دو فایل تست T1.3) و در `80ab7ea` رفع شد. | run `51771442649` (Security ✓)، `51771442446` (CI ✗ format) |

**آنچه انجام نشد (عمداً، نیاز به تأیید مالک):**

- **بازنویسی تاریخچه** `bba4e74..807a039` با `git filter-repo` + force-push + درخواست پاک‌سازی cache گیت‌هاب. دلیل: عمل destructive روی شاخهٔ عمومی (D-۰۰۲ آن را خودمختار نمی‌داند). تا آن زمان مقدار در commit های عمومی قابل مشاهده است → **جایگزینی chat (گروه/بات جدید) توصیه می‌شود.**
- **placeholder عددی:** گزارش قبلی «نمونهٔ غیرعددی» پیشنهاد داده بود؛ `123456789` انتخاب شد چون (الف) `input` از نوع text با `dir=ltr` است و placeholder عددی راهنمای قالب است، (ب) با chat id زنده برابر نیست. اگر مالک بخواهد باشد، به رشتهٔ غیرعددی تغییر می‌کند (یک خط).
- **نشت تکراری در پیام commit `864f870` (عمومی):** پیام commit برای مستندسازی کنترل منفی، خروجی `got [...]` را عیناً آورده و مقدار زنده را یک بار دیگر تکرار کرده است. مقدار از قبل در همان تاریخچهٔ عمومی (`bba4e74..807a039`) موجود بود، پس **افشای جدیدی ایجاد نشد**، اما این تکرار نیز فقط با بازنویسی تاریخچه پاک می‌شود. اقدام اصلاحی: از این پس هر commit message قبل از commit با `secret-scan` سنجه می‌شود؛ فایل تست (`run.php`) و این گزارش **۰ hit** دارند (بررسی شد).
- حذف `_work\store-secrets.cjs` و چرخش `wpcc_key`/`github_token` (F-10) — خارج از دامنهٔ F-04، هنوز باز.

---

## ۹. شواهد

همه در `C:\important_mohsen\_work\v2-audit\secrets\` (بیرون مخزن؛ حاوی مقدار مخفی نیستند، فقط ماسک):

| فایل | محتوا |
|---|---|
| `scan_raw.json` | خروجی اسکنر (CRITICAL 0 · HIGH 0 · MEDIUM 8 · LOW 0 · INFO 92) |
| `../t0_3/secret-scan-2026-12-25.json` → `secret-scan-precommit.json` | اسکنر رسمی قبل/بعد remediation: tracked MEDIUM ۲ → ۲ (هر ۲ = placeholder عمومی `…789`)، history MEDIUM ۶ (بدون تغییر، مورد انتظار) · `zip-install-local.txt` نصب واقعی ZIP با `Plugin_Upgrader` روی سایت محلی · `php-unit-run{1,2}*.txt` ۱۲۲/۱۲۲ ×۲ · `php-unit-negative-control.txt` تست روی HEAD قدیمی FAIL با `got [<chat id زنده، ماسک‌شده ****…****299>]` |
| `deep_scan.json` | تطبیق دقیق ۳۳۰ blob + ۵ ZIP |
| `github_audit.json` | متادیتای API با کد وضعیت هر درخواست (۲۴۶) |
| `github_logs_recheck.json` | ۱۲۸ job log (۱۰۵×۲۰۰، ۲۳×۴۰۴) |
| `github_artifacts_scan.json` | inventory مربوط به `release-artifacts 17788706133` |
| `release_bin_scan.json` | APK/AAB/debug با SHA-256 و inventory کامل |
| `local_scan.json` + `skipped_large_scan.json` | ۱۰٬۶۶۲ فایل + ۱۲ فایل بزرگ |
| `update.json`، `SHA256SUMS-1.0.0.txt` | asset های متنی Release |

اسکریپت‌های کمکی (قابل اجرا مجدد): `deep-scan.mjs`، `gh-audit.mjs`، `gh-logs-recheck.mjs`، `gh-artifact-scan.mjs`، `local-scan.mjs`، `release-bin-scan.mjs`، `skipped-large.mjs`، `chat-id-occurrences.mjs`، `zip-chatid-verify.mjs`، `apk-meta.mjs`، `summarize-evidence.mjs`.

**دستورات پایه:**

```bash
git rev-list --objects --all                         # همهٔ blob های قابل دسترس
git cat-file --batch                                 # محتوای blob بدون checkout
git fsck --unreachable --no-reflogs                  # اشیای بی‌مرجع
git ls-files --others --exclude-standard             # untracked
git ls-files --others --ignored --exclude-standard   # ignored
git ls-remote https://github.com/<owner>/<repo>.git refs/heads/main   # مقایسهٔ ریموت با HEAD محلی
```

---

*تاریخ: ۲۰۲۶-۱۲-۲۵ (به‌روزشده ۱۴:۱۰) · HEAD: `80ab7ea`
