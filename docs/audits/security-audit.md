# Security, Secret & Dependency Audit — Azin Proforma (`ettehad-proforma`)

- **Audit date:** 2026-12-24 (Asia/Tehran), ~18:00–18:45 IRST (14:30–15:15 UTC).
- **Public snapshot:** `nevermore021/ettehad-proforma`, `main` = `df1424fed8fb3c6d1b9c626e14dd3c2b242d107e`; tag `v1.0.0` → `b663007d42bfbd134c655536638e0642502f8e4e`. Repository is **public**, default branch `main`.
- **Scope:** entire public git history (all commits/refs/objects), tracked and ignored working-tree files; GitHub repo settings, releases/assets, Actions runs/logs/artifacts; dependency/version/license inventory; APK signing and in-app update chain; unauthenticated read-only live-site probes.
- **Constraints honoured:** no product code changed, no deployment, no messages sent, no exploit attempts. Only this file was written. Every secret/key value is redacted; only key **names** appear.
- **Dynamic snapshot note:** the repository advanced during the audit (`e97ea86` → `bba4e74` → `df1424f`). All scans below were re-run at `df1424f`. At hand-off the working tree had **uncommitted** edits by other agents in `app/lib/core/models/models.dart`, `app/lib/core/services/invoice_parser.dart`, `app/lib/core/state/app_controller.dart`, `app/lib/features/invoices/invoice_editor_screen.dart`; those are **not** in the public snapshot and were not audited as public code.
- **Scope/hand-off:** the live site reported plugin **1.2.0** (`/wp-json/azin/v1/health`), matching the `df1424f` plugin, not the older 1.1.0 statements in README/RELEASE_VERIFICATION.

---

## 1. Executive summary

**Findings: 15 total — Critical 0 · High 2 · Medium 8 · Low 5. Status: 14 open, 1 fixed (F-05).**

| ID | Sev | Status | Area | One-line |
|---|---|---|---|---|
| F-01 | **High** | Open | Update chain | Update manifest is unauthenticated: TLS + SHA-256 from the same channel, no signature, no cert pinning, no package/signer pre-check. |
| F-02 | **High** | Open | CI / signing | Release-signing material, `WPCC_KEY` and a `contents: write` token are exposed to build code and unpinned third-party actions; PR CI can decode the keystore; debug-signed artifacts are named "release". |
| F-03 | Medium | Open | Update chain | No replay/freshness protection; `min_supported_build`/`mandatory` unauthenticated; part URLs unrestricted, no per-part hash or size cap. |
| F-04 | Medium | Open | Secret leak | Exact `.secrets.telegram_chat_id` value is committed in `class-azin-admin.php` (placeholder at line 190), introduced `bba4e74`, present at HEAD; also inside tracked plugin ZIP. Not a credential. |
| F-05 | Medium | **Fixed** | Privacy | A real mobile number was printed in the public `OTP Telegram Relay` Actions log (run `51605338769`). Workflow/script removed at `df1424f`; run and log now return 404. |
| F-06 | Medium | Open | Detection | Dependabot alerts/security updates disabled; dependency-review job fails on every PR (dependency graph off); no code scanning. |
| F-07 | Medium | Open | Governance | `main`/`develop` and tags unprotected; no rulesets, no environments; only one owner/admin collaborator. |
| F-08 | Medium | Open | Release | v1.0.0 assets were published locally with the owner PAT; the only Release workflow run failed and post-fix Release was never run; no attestation; publisher never verifies signer; `workflow_dispatch` tag input is shell-interpolated. |
| F-09 | Medium | Open | Licensing | Syncfusion commercial/Community License unresolved; no in-app OSS/licence attribution screen. |
| F-10 | Medium | Open | Local hygiene | `_work/store-secrets.cjs` contains plaintext `wpcc_key`, `github_token`, `wp_user`; docs disclose `.secrets` absolute paths; `_work` is the shared audit/output folder. |
| F-11 | Low | Open | Privacy | Invoice PDFs are stored in public uploads and shared as unauthenticated static URLs (32-bit random suffix; directory listing is 403). |
| F-12 | Low | Open | Supply chain | All 133 hosted pub packages resolve through `pub.flutter-io.cn`; local Flutter SDK came from `mirror.sjtu.edu.cn`; dev tools unpinned; 8 outdated packages incl. 2 direct majors. |
| F-13 | Low | Open | Live hardening | No HSTS/CSP/X-Frame-Options/Referrer-Policy/Permissions-Policy; no CDN/WAF seen; `wpcc/v1` file+SQL namespace and plugin version are publicly discoverable. |
| F-14 | Low | Open | Info leak | Internal Windows paths in docs and tracked Gradle report; build path embedded in release `libapp.so` / AAB symbols. |
| F-15 | Low | Open | Docs/licences | `flutter_tesseract_ocr` documented MIT but is BSD-3; docs still say 1.1.0; unused `material_ui`; `docs/SECURITY.md` "no secrets" claim is now stale. |

**Bottom line**

1. **No credential (GitHub PAT, WPCC key, Telegram bot token, keystore, signing password) was found in the public git history, tracked files, Actions logs, gitleaks artifacts or the scanned APK/AAB.** The earlier "no secrets committed" claim is confirmed for credentials — with **one exception**: the numeric `.secrets.telegram_chat_id` was committed at `bba4e74` (F-04).
2. **The update integrity anchor is not authenticated.** TLS + SHA-256 from the same public manifest is not a signature. Android's package-signer continuity stops same-package takeover without the release key, but the app itself verifies neither package nor signer, and a different-package APK would be installed as a new app. Move to a signed manifest + pinned signer certificate (F-01/F-03).
3. **CI is the weakest credential boundary:** the release keystore is decoded in normal CI runs, `WPCC_KEY` + a write-scoped `GITHUB_TOKEN` sit at job scope in `release.yml`, and every action is on a mutable major tag (F-02).
4. **Operational monitoring is effectively off:** Dependabot alerts are disabled and the dependency-review job is broken; today's "Security success" is only gitleaks.
5. **No live directory listing, DB backup, invoice file or customer data was found exposed.** `update.json`, parts, models and the download page are public by design; `/wp-json/wp/v2/users` is 403. Site hardening headers are missing and the high-privilege WPCC namespace is advertised.

**Independent secret result (details in §3):**
- 201 blobs / 9 commits / 2 branches / 1 annotated tag scanned from the full object database (including the one dangling tag object). **0** matches for `github_token`, `wpcc_key`, `telegram_bot_token`, `android_keystore_password`, `wp_user`, keystore bytes/base64, `ghp_`, `github_pat_`, `wpcc_*`, Telegram-bot-token format, AWS/Google/OpenAI keys, PEM private keys, JWT or high-entropy 40+ char secrets.
- **1** `.secrets` exact match in public HEAD: `telegram_chat_id` (F-04).
- **38** current Actions runs + the deleted OTP-relay run (scanned before deletion); all available logs scanned (one cancelled run's logs unavailable) → **0** `.secrets` values, **0** token patterns. All **16** gitleaks SARIF artifacts → 0 results. The 6 large CI APK/AAB artifacts were not byte-scanned; the public release APK/AAB (hash-identical to local builds) were scanned.

---

## 2. Method / commands (reproducible)

Working directory: `C:\important_mohsen\ettehad-proforma`; tools: git `C:\dev\tools\mingit\cmd\git.exe`, gh `C:\dev\tools\gh\bin\gh.exe` (GH_TOKEN read from `.secrets/secrets.json` in-memory, never echoed), Node 22, Python 3.12. No value was printed while scanning.

**Git/object coverage**
```text
git rev-parse HEAD; git status --short --branch; git status --ignored --short
git for-each-ref; git show-ref; git ls-remote origin
git rev-list --all --count                      # 9 commits
git cat-file --batch-all-objects --batch-check='%(objectname) %(objecttype) %(objectsize)'
                                                # 201 blobs, 112 trees, 9 commits, 2 tags
git ls-tree -r -z <commit>                      # path↔blob↔commit map, 222 distinct paths
git cat-file blob <sha>                         # every blob, raw bytes, binary-safe
git fsck --full --unreachable --no-progress     # only 1 dangling tag object (e4c173e → d7ccd93); no orphan blobs/commits
```
- Regexes: `gh[pousr]_…`, `github_pat_…`, `sk-…`, `AIza…`, `AKIA/ASIA…`, `xox…`, `eyJ…` JWT, `\d{8,10}:[A-Za-z0-9_-]{35}` Telegram token, `-----BEGIN … PRIVATE KEY-----`, `wpcc_…`, `AAFS`, `storePassword=`/`keyPassword=`, `key.properties`, `.jks`, `secrets.json`, internal paths (`C:\Users\…`, `/home/…`, `/var/www`, `important_mohsen`, `Desktop`), e-mail/phone regexes, SQL/backup filenames, base64 high-entropy tokens (≥40 chars, entropy >4.2), 64-hex strings (classified as hashes).
- **In-memory `.secrets` comparison** for all 6 values: raw UTF-8, base64, base64url, hex, plus base64/hex prefixes of `.secrets/azin-release.jks` and raw keystore bytes. Only key names + blob/path/commit were reported.
- Working-tree scan: **14,909 files** (including ignored, excluding `.git`; 5 files >160 MB skipped) with the same exact-value set. `_work` sibling tree: 9,696 files.

**GitHub**
```text
gh api repos/nevermore021/ettehad-proforma     # visibility, security_and_analysis, permissions
gh api repos/.../{branches,tags,releases,actions/runs,actions/artifacts,actions/workflows}
gh api repos/.../actions/{permissions,permissions/workflow,secrets,environments}
gh api repos/.../{rulesets,rules/branches/main,branches/main/protection,keys,hooks,collaborators}
gh api repos/.../{dependabot/alerts,secret-scanning/alerts,code-scanning/alerts,automated-security-fixes}
gh api repos/.../actions/runs/<id>/logs         # every completed run, zip scanned in memory
gh api repos/.../actions/artifacts/<id>/zip     # all 16 gitleaks SARIF artifacts
gh api /advisories?ecosystem=pub                # GitHub Advisory DB fallback (14 entries)
```
- Also read the owner-supplied local release log (`_work/publish-release.log`, scanned for values, redacted) and `docs/RELEASE_VERIFICATION.md`.

**Dependencies/tooling**
- Parsed `app/pubspec.yaml` + `app/pubspec.lock` (138 entries); `dart pub outdated --json`; local pub cache `LICENSE`/README for 12 notable packages; `app/build/app/outputs/sdk-dependencies/release/sdkDependencies.txt` (107 Maven libs); APK native libs; `settings.gradle.kts`, `build.gradle.kts`, wrapper props.
- OSV API (`api.osv.dev`) returned **HTTP 403** (Google front-end block from this network) → GitHub Advisory Database for `pub` used as fallback. No lockfile was modified.
- **APK:** `apksigner verify --verbose --print-certs` (build-tools 36.0.0, JDK 17), `aapt2 dump badging`, `aapt2 dump xmltree … AndroidManifest.xml`, `keytool -list -v` on `.secrets/azin-release.jks` (password supplied from local `key.properties`, not printed); APK/AAB zip entries scanned for values/patterns/paths.

**Live site** — read-only unauthenticated GET/HEAD only: 15 primary probes + 2 follow-ups (`/health`, readme body). No authenticated request, no fuzz/exploit, no invoice or private URL access. Details in §6.

---

## 3. Secret & history scan — detailed results

### 3.1 What was in the repo/history

- History is short: 9 commits, 1 day old, `main` = `develop` (develop at `e08092e`), tag `v1.0.0` annotated → `b663007`, one dangling annotated tag pointing to reachable `d7ccd93`. **No orphan blobs/commits**; no prior history to hide older secrets.
- **No** `.sql/.sqlite/.db/.bak/.jks/.keystore/.pem/.key/.apk/.aab/.log` files in any tree; **no** `key.properties`, no DB dump, no customer list, no invoice fixture, no OTP code file. Only media/build assets + one small plugin ZIP (`backend/dist/azin-proforma-api.zip`, 20 entries, byte-identical to `HEAD:backend/wordpress-plugin` at `df1424f`) and a tracked Gradle report (F-14).
- **Phone numbers:** only test placeholders — `0912…` in `app/test/parser_test.dart`, `app/test/widget_test.dart`, `app/test/auth_layout_test.dart`, `docs/API_CONTRACT.md` and `scripts/backend-test.mjs`; one other synthetic number in `backend-test.mjs`. No real customer numbers/names/leads/invoices/OTP codes.
- **E-mails:** font author (`AUTHORS.txt`), `ali@example.com`, `admin@example.com`, `sales@example.com`, `no-reply@mohsenfathiai.ir` placeholders. PNG "e-mails" were regex false positives.
- **Internal paths (F-14):** `C:\Users\HP\…` in `docs/MODELS.md:298` and `docs/PRICE_SOURCES.md:307`; `C:\important_mohsen\…` in `docs/MODELS.md`, `docs/PRICE_SOURCES.md`, `docs/API_CONTRACT.md:283`, `assets/models/README.md:36`, `scripts/models/ocr-sanity/README.md`, `scripts/pricing/*.py`, `app/android/build/reports/problems/problems-report.html`; `C:\dev\flutter` / `C:\dev\tools` in docs. Release APK `lib/arm64-v8a/libapp.so` and AAB debug-symbol entry contain `file:///C:/important_mohsen/ettehad-proforma/app/.dart_tool/flutter_build/dart_plugin_registrant…`.
- **Keystores/private keys:** zero. `AAFS` zero. `-----BEGIN … PRIVATE KEY-----` zero.
- **Token patterns:** zero real hits. The only `storePassword=`/`keyPassword=` hits are literal script text in `.github/workflows/{ci,release}.yml`, `app/android/app/build.gradle.kts`, `docs/INSTALL.md` — no values. (`ghp_`, `github_pat_`, `wpcc_*`, Telegram token, JWT, AWS/Google keys: zero.)
- **`.release-manifest.json`** is public release metadata (hashes/URLs), not sensitive.

### 3.2 Exact `.secrets` value hits

| `.secrets` key | In git history? | In tracked HEAD? | In Actions logs? | In gitleaks SARIF? | In scanned APK/AAB? | In `_work`? |
|---|---|---|---|---|---|---|
| `github_token` | No | No | No | No | No | **Yes — `store-secrets.cjs`** |
| `wpcc_key` | No | No | No | No | No | **Yes — `store-secrets.cjs`** |
| `telegram_bot_token` | No | No | No | No | No | No |
| `android_keystore_password` | No | No | No | No | No | No (`key.properties` local only) |
| `wp_user` | No | No | No | No | No | **Yes — `store-secrets.cjs`** |
| `telegram_chat_id` | **Yes — bba4e74, df1424f** | **Yes — `class-azin-admin.php:190`** | No | No | No (server-side PHP only) | No |
| `azin-release.jks` bytes / base64 | No | No | No | No | No | No |

- **F-04 detail:** `backend/wordpress-plugin/includes/class-azin-admin.php` line 190 sets the HTML `placeholder` of the "Telegram chat IDs" settings field to the **actual** `telegram_chat_id` string (exact match checked in memory; value redacted here). Introduced in `bba4e74` (2026-12-24T14:52:38Z); still present in `df1424f`. Blob `6cabedea16387dfbc8054265bf1f846308d4a086`; also contained (compressed) in tracked `backend/dist/azin-proforma-api.zip` entry `azin-proforma-api/includes/class-azin-admin.php`. Earlier commits (through `e97ea86`) do **not** contain it.
  - **Why Medium, not High:** it is an identifier, not a bot token or password; possessing a chat id alone does not let anyone read OTPs or send messages. It still leaks a private identifier and is the only `.secrets` value in public git. No evidence of the bot token leaking.
  - **Fix:** change the placeholder to an obviously synthetic value (e.g. `123456789` or `-100…` dummy), stop copying live values into markup. Note the value is already public in `bba4e74`/`df1424f` and the ZIP blob; history rewrite is only worthwhile before clones/forks spread (0 forks currently). If privacy matters, move notifications to a new chat and update the secret. A phone/ID can't be "rotated".
- **F-10 detail:** `C:\important_mohsen\_work\store-secrets.cjs` (446 bytes) writes `.secrets/secrets.json` and contains literal `wpcc_key`, `github_token`, `wp_user`; values verified equals `.secrets` (not printed). It is **not** in git or GitHub, but `_work` is the shared work/deliverable directory (this audit is under `_work/audit`), is **outside** the repo so repo `.gitignore` does not protect it, and could be zipped/sent. Treat `github_token` and `wpcc_key` as exposed; delete/scrub the script. `docs/SECURITY.md:52` already says delivered keys should be rotated.
- **Local-only non-public secret file:** `app/android/key.properties` (ignored, untracked) has `storePassword`/`keyPassword` (identical) = `.secrets.android_keystore_password`; `storeFile` = absolute path to `.secrets/azin-release.jks`. Not tracked, not in logs. `.secrets/` is a sibling of the repo (not in `.gitignore` history). `.gitignore` covers `key.properties`, `*.jks`, `secrets.json`, `_work/`.

### 3.3 Working-tree / ignored files

- `git status --ignored`: `_work/` **inside the repo** exists (`.gitignore:14`) and contains only `_work/ocr-data/{raw/mr3z4_data_train.csv (0 bytes), scripts/_*.py}` — no secrets/PII; ignored, not tracked.
- Other ignored: `app/.dart_tool/`, `app/.flutter-plugins-dependencies`, `app/.idea/`, `app/android/.gradle/`, `.kotlin/`, generated `src/main/java/`, `gradle-wrapper.jar`, `gradlew*`, `key.properties`, `local.properties`, `app/build/` (contains local APK/AAB + Gradle logs), `app/*.iml`, `assets/tools/__pycache__/`. None tracked. The local `app/build` APK/AAB were scanned (see §5) and match the published assets.
- `app/android/build/reports/problems/problems-report.html` **is tracked** (generated Gradle diagnostic; 153,600 bytes) — see F-14.

### 3.4 Actions logs / artifacts

- **38 runs** at final check: push/pull_request/workflow_dispatch/dynamic, 9 CI, 16 Security, 1 Release, 1 Notify Telegram, 1 OTP Relay, 3 Dependabot Updates, 7 Dependabot PR CI/Security.
- **Logs:** every completed run's log zip fetched & scanned. One cancelled run `51608823511` (CI on `bba4e74`) returned a results-receiver error for logs; 3 other cancelled runs' logs were available and scanned. Result: **0** exact `.secrets` values, **0** `ghp_`/`wpcc_`/private-key/bot-token patterns, **0** OTP-code lines. The only hits were expected masked-script lines `storePassword=`/`keyPassword=`/`keystore.jks` in CI build logs (values are GitHub-masked; exact-value scan is 0). No phone numbers in any log except the deleted OTP relay run (below).
- **Artifacts (22 total at snapshot):** 16 × `gitleaks-results.sarif` (6,796 bytes each) all fetched → `runs[0].results = []`; 6 × `azin-proforma-android-release` (~94 MB zips of APK+AAB+SHA256SUMS). All 16 gitleaks artifacts contain 0 findings. **The 6 large build artifacts were inventoried but not downloaded/scanned** (download attempts were too slow; see limitations). Equivalent published APK/AAB (hash-identical to local files) were scanned and contain no secret values.
- **F-05 (fixed):** at `e97ea86` the workflow `.github/workflows/otp-relay.yml` + `scripts/otp-relay.mjs` ran as run `51605338769` (workflow_dispatch; 2026-12-24T14:31:50Z). Log line (from the downloaded zip; phone masked here): `OTP for 09********* sent to Telegram chat (message_id=4453); expires in 350s.` It also appears in the step log copy. The OTP code is **not** logged. The run was dispatched with the customer mobile as workflow input, so it was also in dispatch metadata (as noted in the removal commit). `df1424f` deletes workflow+script; at 15:05Z `GET /actions/runs/51605338769` → **404** and its logs → 404; run no longer listed. The `otp-relay` files remain in git history at `e97ea86`/`bba4e74` (logging code only, no number). Cannot verify external caches/copies of the deleted log.
- **Old OTP workflow no longer listed** in `/actions/workflows`; `Notify Telegram`, `Release`, `Security`, `CI`, dynamic `Dependabot Updates` remain.

### 3.5 "No secrets committed" claim — verdict

- **True for credentials/keys/passwords/keystore**, verified independently over the full object DB (201 blobs) + all available logs + all gitleaks SARIF + scanned APK/AAB: no token, key, password, private key, keystore, backup or customer record.
- **False as an absolute statement since `bba4e74`:** the real `.secrets.telegram_chat_id` value is in tracked PHP (`:190`) and the tracked plugin ZIP (F-04). `docs/SECURITY.md:48`, `README.md:102` and the earlier claim pre-date `bba4e74` and should be updated after remediation.
- **Also outside git:** plaintext PAT/WPCC key in `_work/store-secrets.cjs` (F-10); and the OTP mobile in an Actions log (F-05, since deleted).

---

## 4. GitHub repository, Actions & workflow security

### 4.1 Repo state (as observed)

- `private:false`, `visibility:public`, `fork:false`, created 2026-12-24, `permissions` for token = admin, 1 collaborator (`nevermore021`, admin), 0 forks, 0 stars, open issues 0. No deploy keys, no webhooks, no environments (`total_count:0`), no rulesets, no branch protection.
- `security_and_analysis`: secret scanning **enabled**, secret-scanning **push protection enabled**, Dependabot security updates **disabled**, non-provider patterns **disabled**, validity checks **disabled**.
- Alerts: secret-scanning alerts `[]` (0); dependabot alerts 403 "disabled"; code-scanning 404 "no analysis found"; `/automated-security-fixes` `enabled:false`; `/vulnerability-alerts` 404.
- Actions: `enabled:true`, `allowed_actions:"all"`, `sha_pinning_required:false`; default workflow permissions **read**; `can_approve_pull_request_reviews:false`.
- Workflows at HEAD: `ci.yml`, `security.yml`, `release.yml`, `notify.yml`; dynamic `Dependabot Updates` still exists (Dependabot config file was deleted at `c4fd508`; PRs 1–7 all **closed** unmerged; 7 PRs exist: actions/checkout 4→7, setup-java 4→6, setup-node 4→7, dependency-review 4→5, setup-android 3→4, cupertino_icons 1.0.9→2.0.0, flutter_riverpod 2.6.1→3.5.0).
- Tags: only `v1.0.0`; branches: `main` = `df1424f`, `develop` = `e08092e`; both `protected:false`.
- Secrets (names only, 8): `ANDROID_KEYSTORE_BASE64`, `ANDROID_KEYSTORE_PASSWORD`, `ANDROID_KEY_ALIAS`, `ANDROID_KEY_PASSWORD`, `TELEGRAM_BOT_TOKEN`, `TELEGRAM_CHAT_ID`, `WPCC_KEY`, `WP_BASE_URL`. No environment protection/required reviewers.

### 4.2 Workflow review

| Workflow | Trigger | Permissions / secrets | Assessment |
|---|---|---|---|
| `ci.yml` | push (main/develop/feature/release/hotfix), pull_request (main/develop), dispatch | `contents: read`; Android job reads `ANDROID_KEYSTORE_*` and decodes keystore when present | **F-02:** release keystore + passwords are written to disk in push/PR runs that also execute branch-controlled Gradle/Flutter code. Fork PRs do not receive secrets (GitHub default), but any same-repo branch writer can read them. Without secrets it warns and builds **debug-signed**, then uploads as `azin-proforma-android-release` (a Dependabot PR produced such an artifact). Cleanup `if: always()` runs at job end, not immediately after signing. |
| `release.yml` | push tags `v*`; `workflow_dispatch` with `tag` input | workflow `contents: write`; **job-level env** `WPCC_KEY`, `GITHUB_TOKEN`, `GH_REPO`, `WP_BASE_URL`; keystore decode step | **F-02/F-08:** write-scoped token + WPCC key are in env for *every* step (checkout, setup-java, flutter-action, pub get, tests, build, publish). Keystore secrets are available to decode step and keystore is on disk before tests/build. Actions are tag-pinned only. Publisher does not verify signer/versionCode. `workflow_dispatch` tag is interpolated directly into a shell `echo` (line 55: `…${{ github.event.inputs.tag }}…` into `$GITHUB_OUTPUT`) → shell/output injection for a user with write access (write access already implies code push; still fix). Uploads `release-artifacts` (`if: always()`, 30-day retention). |
| `security.yml` | push main/develop, pull_request, weekly cron, dispatch | `contents: read`; `gitleaks-action@v2` gets `GITHUB_TOKEN`; `dependency-review-action@v4` on PR only | gitleaks runs and passes (0 findings on all 16 artifacts), but only detects provider patterns; dependency-review **always fails** on PRs: "Dependency review is not supported on this repository. Please ensure that Dependency graph is enabled." On push it is skipped. No CodeQL/code scanning. **F-06** |
| `notify.yml` | workflow_dispatch only | `contents: read`; `TELEGRAM_BOT_TOKEN`, `TELEGRAM_CHAT_ID` in step env; runs `scripts/notify-telegram.mjs docs/TELEGRAM_REPORT.md` | No untrusted input; script reads a fixed tracked doc. Fine. |
| `otp-relay.yml` | was workflow_dispatch (deleted `df1424f`) | — | Removed; old run deleted. See F-05. |

- **Positive:** no `pull_request_target` anywhere; no PR-controlled `${{ … }}` expression in scripts (the only interpolation is `workflow_dispatch` tag in release); fork PRs get no secrets; default workflow token read; secret scanning push protection on.
- **Supply chain (F-02):** every `uses:` is a mutable major tag (`actions/checkout@v4`, `actions/setup-java@v4`, `actions/setup-node@v4`, `actions/setup-python@v5`, `actions/upload-artifact@v4`, `subosito/flutter-action@v2`, `shivammathur/setup-php@v2`, `gitleaks/gitleaks-action@v2`, `actions/dependency-review-action@v4`, `android-actions/setup-android@v3` was removed). `sha_pinning_required=false`. A hijacked action/tag in release would get the signing keystore, WPCC key and write token. No protected environment.
- **Run evidence:** 38 runs total. Latest: Security `51609097498` (df1424f, success), CI `51609097620` (df1424f, success), CI `51608823511` (bba4e74, cancelled), Security `51608823443` (bba4e74, success), CI `51605338121` (e97ea86, success), Security `51605338106` (e97ea86, success). Release has only **one** run ever: `51578878413` on b663007 → **failure** at `android-actions/setup-android@v3` ("Failed to find package 'tools'"); never re-run after the workflow fix. PR Security runs (`51579250994`, `51579243802`, etc.) all fail at dependency-review; PR CI runs fail either at setup-android (pre-fix) or analyze/test (Dependabot bumps).
- **Release assets (v1.0.0):** 4 assets from GitHub API:
  - `azin-proforma-1.0.0-arm64.apk` — 75,336,195 B — digest `sha256:d1348b43…140d1b` — download_count 3
  - `azin-proforma-1.0.0-arm64.aab` — 59,663,563 B — digest `sha256:b71c2b93…4103d5`
  - `SHA256SUMS-1.0.0.txt` — 192 B — digest `sha256:7a728c1d…ed437`; content = the two hashes above (fetched via GitHub release URL)
  - `update.json` — 3,790 B — digest `sha256:f6a5aea0…ac1d0f`; byte-identical to live site `update.json`
  - Local `app/build/.../app-release.apk` and `.aab` hashes **match** the release digests exactly; `SHA256SUMS` matches. Release `target_commitish:"main"`; tag commit `b663007`; `app/`+`backend/` unchanged from `v1.0.0` through `e08092e` → asset source is consistent with the tag's app/backend, but no CI provenance.
- **Where the release actually came from (F-08):** `docs/RELEASE_VERIFICATION.md:79` explicitly states the Release workflow was not run after the fix and the real publication used `scripts/publish-release.mjs` from the local environment. Local log shows `GitHub release v1.0.0 exists (#496065996); updating…` and asset uploads; assets created 12:15–12:17Z while the Release run failed 11:49–11:50Z. No artifact attestation/Sigstore. `SHA256SUMS` is unauthenticated (same release). Current release is therefore owner-published, not CI-attested; the post-fix release workflow remains unproven.

### 4.3 Findings mapping in this area
F-02 (secret exposure / unpinned actions / debug fallback), F-06 (monitoring), F-07 (protection), F-08 (provenance/publisher/tag-injection), F-05 (OTP log, fixed), F-04 (chat-id leak).

---

## 5. APK signing & update-chain assessment

### 5.1 App build / manifest controls

- `applicationId = ir.mohsenfathiai.azin_proforma`; versionName `1.0.0`, versionCode `2` (from `pubspec.yaml` 1.0.0+2); `minSdk=30`, `compileSdk/targetSdk=36`, arm64-v8a only; Flutter 3.50.2 / Dart 3.14.2; AGP 9.3.1, Kotlin 2.4.20, Gradle 9.5.0.
- `app/android/app/build.gradle.kts:41-62`: release signing config is read from `key.properties`; **if the file is absent the release build silently uses the debug signing config** (it does not fail). `isMinifyEnabled=false`, `isShrinkResources=false`; `lint { checkReleaseBuilds=false; abortOnError=false }`; release lint also disabled globally in `app/android/build.gradle.kts` for all modules. `ci.yml` warns and continues when keystore secret is absent → debug-signed artifacts named "release" (F-02). `release.yml` does hard-fail if `ANDROID_KEYSTORE_BASE64` is missing (good, but only for that workflow).
- Source `AndroidManifest.xml`: `android:usesCleartextTraffic="false"`, `android:allowBackup="false"`, `android:fullBackupContent="false"`, `android:exported="true"` only on launcher `MainActivity`, all plugin providers (`image_picker`, `open_file`, `printing`, `share_plus`) `exported=false`. Permissions in source: `INTERNET`, `ACCESS_NETWORK_STATE`, `REQUEST_INSTALL_PACKAGES`.
- **Merged manifest of the published APK** adds (from libraries) `READ_EXTERNAL_STORAGE` (maxSdk 32), `READ_MEDIA_IMAGES`, `READ_MEDIA_VIDEO`, `READ_MEDIA_AUDIO`, and a signature-level `DYNAMIC_RECEIVER_NOT_EXPORTED_PERMISSION`. No contacts/microphone. `docs/SECURITY.md:35` lists only the three source permissions, so its "only" statement is inaccurate vs the shipped manifest (minor; F-15 category).
- Token storage: `flutter_secure_storage` (`SecureTokenStore`, key `azin_auth_token_v1`) — appropriate; `allowBackup=false` supports it. API base is compile-time `https://mohsenfathiai.ir/wp-json/azin/v1`; plain `http.Client`, **no certificate pinning**; cleartext blocked.
- Model downloads: `ModelManager` verifies size + SHA-256 before install; OCR URLs from bundled/server `models_json`; optional user-set AI mirror URL only changes URL (hash from config). Post-install check for OCR is length-only (`_isInstalled` returns true on size match; hash not re-computed), and AI uses a marker file for 2.4 GB files (marker is app-private). This is acceptable for a local-data threat but weaker than the APK path; no model signature either.

### 5.2 Cryptographic/signing facts verified

- `apksigner verify --verbose --print-certs` on the published-and-rebuilt APK (local SHA-256 matches release): **Verifies**; **v2 scheme true**, v1 false, v3 false, v3.1 false, v4 false; one signer.
  - DN: `CN=Azin Proforma, OU=Azin New Pipe Iran, O=Azin New Pipe Iran, L=Tehran, ST=Tehran, C=IR`; RSA 2048; SHA256withRSA; validity 2026-12-24 → 2054-05-11.
  - Signer cert SHA-256: `ee5ae5a9701ee68ebe74fd3fb6295ad7c3dc29504cb72bfd7ee633826d33f4f6`.
- `.secrets/azin-release.jks` is a PKCS#12-format keystore (starts `30 82 0a e2`, not JKS `FEEDFEED`), alias `azin-proforma`, `PrivateKeyEntry`; `keytool -list -v` SHA-256 = `EE:5A:E5:…:F4:F6` — **matches the APK signer**. `storePassword == keyPassword == .secrets.android_keystore_password` (same value reused; no separate key password).
- KEK assumptions: the keystore was not found in git/objects/logs/artifacts; only in `.secrets` (outside repo). Not tested offline backup of the keystore.
- `SHA-256` / release consistency: release asset digest = local SHA-256 = manifest `sha256` (`d1348b43…`) = `.release-manifest.json`; site `update.json` SHA-256 (`f6a5aea0…`) = GitHub `update.json` asset digest; site manifest field-for-field equals repo `.release-manifest.json`; parts: 57,671,680 + 17,664,515 = 75,336,195 bytes (matches `size`), HEADs report those lengths; download page 200; `/app/update` build 1 → available, build 2 → not available.

### 5.3 Trust weaknesses (what an attacker can do)

| Attacker capability | Outcome | Assessment |
|---|---|---|
| Read public repo/releases/site | Learns URLs, hashes, version, cert; no secrets (except chat id); can download APK/AAB. | Expected for a public sideload app. |
| Write `update.json` or APK parts (WPCC key/WP admin compromise, or TLS MITM with trusted CA/rooted device — no pinning) | Manifest is unsigned and SHA-256 is from the same manifest. Can force `build_number` high, set `mandatory`, point to attacker URLs; app downloads, "verifies" attacker hash, opens installer. **Without release keystore:** a same-package APK with a different key is refused by Android (signer continuity), so no silent takeover of the installed app. A **different-package** APK installs as a new app after user confirmation (app has install-packages permission and the update flow conditions the user to allow installs). Can also cause unbounded download/DoS (no size cap) or freeze updates (replay old manifest). | **F-01/F-03 High.** TLS + SHA-256 is integrity against corruption, not authenticity. Missing: manifest signature (PKCS#7/Ed25519), pinning of host/cert, client check of APK package name + signer cert SHA-256/versionCode. |
| Replay an older genuine manifest | App only offers updates when `latest.build_number > current`; older manifest cannot downgrade (Android also blocks same-package versionCode downgrade), but can keep users on an older build / suppress a newer update; `published_at` is not checked and there is no persisted "highest seen build". `min_supported_build`/`mandatory` are server-controlled and unauthenticated; replaying an old manifest can lower them. | **F-03.** |
| Tamper with individual parts | Only concatenated final SHA-256 (`update_service.dart:189-195`) + declared total (`size` or sum of part sizes, 144-146) is checked; no per-part hash; order is manifest order; URLs can be arbitrary hosts/schemes; no max total/parts; `.part` temp is deleted at each download. | **F-03.** |
| Release keystore theft | Full malicious signed update (same package) → full app compromise. Keystore is protected only by `.secrets` file + GitHub secrets + CI scoping (see F-02). | Critical impact if it happens; not observed leaked. Rotating to a new key would break updates for installed users — protect + offline backup instead. |
| GitHub release/repo write | `v*` tag push or `workflow_dispatch` triggers release; unprotected tags/branch + job-level secrets + unpinned actions. A writer can create a tag and publish. | **F-02/F-07/F-08.** |
| MITM on API (not update) | No cert pinning; system CA trust. Bearer token over HTTPS only; cleartext disabled. | Low residual; no pinning is a deliberate tradeoff. |

**Verdict:** current artifacts are internally consistent and the APK is correctly release-signed (v2, RSA-2048; signer matches keystore). **The update manifest is not authenticated, however; TLS + SHA-256 from the same unauthenticated manifest is not a signature and does not protect against a site/WPCC/CA compromise.** Missing: PKCS#7/detached signature, cert pinning, signer/package verification before install, freshness/monotonic build protection. No replay/downgrade per se of the installed app (Android versionCode + build_number comparison), but manifest replay/freeze and untrusted forced-update flags are possible.

### 5.4 Publisher & release checks

- `scripts/publish-release.mjs`: hashes APK/AAB; writes public `update.json` + download page to uploads via WPCC (`file/save` then upload fallback); updates/creates GitHub release; uploads APK/AAB/SHA256SUMS/update.json; logs SHA-256, sizes, URLs. **Does not verify the APK is release-signed or that signer == expected cert, does not compare APK versionCode with `--build`, does not reject debug-signed inputs.** It does require non-empty APK ZIP magic only (`:88`). On rerun it **skips existing asset names** (`:421-424`), so a rebuilt asset with same name is silently left stale. The `--github` flag uses owner PAT from env/`.secrets`.
- GitHub release upload uses `uploads.github.com` (correct), `GITHUB_TOKEN` env in CI; no GitHub artifact attestation.
- `docs/RELEASE_VERIFICATION.md:70-80` honestly records: only CI success at c4fd508; Release workflow not re-run; real release published locally; "no device test". Good transparency, but means **release provenance is not CI-verifiable**. To satisfy REL-1, publish v2 via a protected Release workflow, verify signatures + versionCode inside the workflow, and record artifact attestation.

---

## 6. Live site exposure (unauthenticated read-only GET/HEAD; 17 requests)

Target: `https://mohsenfathiai.ir`. nginx origin; no CDN/WAF response header. `X-Content-Type-Options: nosniff` only on `/wp-json` responses.

| # | Probe | HTTP | Result |
|---|---|---|---|
| 1 | `/` | 200 | nginx; **no** HSTS, CSP, X-Frame-Options, Referrer-Policy, Permissions-Policy, nosniff; server header only. |
| 2 | `/wp-json/` | 200 | 809,536 B; namespaces include `azin/v1`, **`wpcc/v1`**, `bavar/v1`, `mohsenai/v1`, `wp/v2`, `wp-abilities/v1`; application-passwords endpoint advertised; `X-Robots-Tag: noindex`. |
| 3 | `/wp-json/wp/v2/users` | **403** | nginx HTML 403 (user enumeration blocked). |
| 4 | `/wp-json/azin/v1/app/update?…version_code=1…` | 200 | `update_available:true`, latest `1.0.0` build 2, sha `d1348b…`, 2 parts; matches repo/live manifest. |
| 5 | same, `version_code=2` | 200 | `update_available:false` (correct). |
| 6 | `/wp-content/uploads/azin-proforma/` | **403** | directory listing disabled. |
| 7 | `…/azin-proforma/pdfs/` | **403** | directory listing disabled (invoice PDFs not enumerable). |
| 8 | `…/azin-proforma/models/` | **403** | listing disabled; individual model files public. |
| 9 | `…/azin-proforma/releases/1.0.0/` | **403** | listing disabled. |
| 10 | `…/azin-proforma/update.json` | 200 | 3,790 B; sha `f6a5aea0…` = GitHub asset digest; fields equal repo `.release-manifest.json`. |
| 11 | `…/azin-proforma/download/index.html` | 200 | 4,072 B; links to GitHub APK/AAB/release + site parts. |
| 12 | part01 HEAD | 200 | `content-length: 57671680`, `application/octet-stream`, accept-ranges. |
| 13 | part02 HEAD | 200 | `content-length: 17664515`, same. |
| 14 | `/readme.html` | 200 | generic WordPress readme; no version number extracted. |
| 15 | `…/models/fas.traineddata` HEAD | 200 | 3,325,955 B (matches manifest); model files are public by design. |
| 16 | `/wp-json/azin/v1/health` | 200 | `{"ok":true,"plugin_version":"1.2.0","api_version":1,…}` — **plugin version exposed**, live 1.2.0. |
| 17 | `/readme.html` (body re-read) | 200 | no explicit WP version; generic license text. |

**Conclusions**
- **No private invoice/backup exposure found via safe probes.** Directory listing is off for uploads/plugin/PDF/release/model dirs (403). No DB dump or backup file is in the repo; no backup URL was discoverable (I did not fuzz/guess backup names). `/wp-json/wp/v2/users` is 403. No invoice PDF was accessed (unknown random URL; not attempted).
- **Intentionally public:** `update.json`, parts, download page, OCR models; they are public for the updater/download. Model URL `fas.traineddata` served 200 with size matching manifest.
- **Hardening gaps (F-13):** missing HSTS/CSP/X-Frame-Options/Referrer-Policy/Permissions-Policy; no nosniff on HTML; origin nginx exposed with no CDN/WAF; `wpcc/v1` (file read/write/save/upload + DB query) and other plugin namespaces are publicly listed; plugin version 1.2.0 exposed via `/health`; `readme.html` accessible. These are low/medium recon + hardening issues, not direct data access.
- **Design risk (F-11):** invoice PDFs live under `wp-content/uploads/azin-proforma/pdfs/` and API returns a public `pdf_url`; app's share text includes it. Listing is 403 (good), but anyone with the URL can fetch it without auth; filename has 32 random bits + sequential invoice id. Backups of uploads/DB contain invoice/customer data and (per docs) server-stored AI/SMTP/Telegram secrets → protect/encrypt backups.

---

## 7. Dependencies, versions & licences

### 7.1 Inventory

| Ecosystem | Count / facts |
|---|---|
| Flutter/Dart (`app/pubspec.lock`) | **138** lock entries = **25 direct runtime** (23 hosted + flutter + flutter_localizations) + **2 dev** (flutter_lints, flutter_test) + **111 transitive** (109 hosted + flutter_web_plugins, sky_engine) + flutter_test counts as dev above. 133 hosted packages, **all 133 `url: https://pub.flutter-io.cn`**. |
| Notable direct versions | `syncfusion_flutter_pdf 36.1.30`, `litertlm_dart 0.21.0`, `flutter_tesseract_ocr 0.4.32`, `flutter_secure_storage 11.2.0`, `file_picker 13.6.3`, `image_picker 1.2.4`, `pdf 3.14.0`, `printing 6.0.0`, `flutter_riverpod 2.6.1`, `http 1.7.0`, `crypto 3.0.8`, `open_filex 5.0.0`, `share_plus 13.3.1`, `material_ui 1.14.0`. |
| Android Maven | 107 libraries / 53 groups from `sdkDependencies.txt`; AGP **9.3.1**, Kotlin **2.4.20**, Gradle **9.5.0** (wrapper `distributionUrl` services.gradle.org, **no `distributionSha256Sum`**); androidx, datastore, lifecycle, Tink 1.23.0, Gson 2.13.2, Okio; **no Firebase/Play Services/ML Kit**. |
| Native libs in APK | 10 arm64 libs: `libLiteRtLm.so` 25,624,592 B; `libtesseract.so` 4,968,192; `libleptonica.so` 2,878,240; `libapp.so` 11,928,536; `libflutter.so` 11,346,352; `libjpeg/libpngx/libdartjni/...`. `flutter_tesseract_ocr` embeds prebuilt `tesseract4android-release.aar` (flatDir, not in Maven metadata). |
| Backend PHP | **No composer.json / composer.lock / package.json anywhere.** Pure WordPress plugin using WP APIs; 14 PHP files in plugin + data JSON; PHP 8.1 lint passed in CI. WordPress core/other live plugins (WPCC, bavar, mohsenai) are external, unpinned/unverified. |
| Node scripts | No package.json/lock. Runtime scripts use Node built-ins (`node:fs`, `fetch`, `FormData`, `zlib`, `crypto`). **Dev-only** `scripts/models/ocr-sanity/run-ocr.mjs` requires `tesseract.js` (unpinned); Python pricing scripts import `pymupdf` (unpinned; no requirements.txt); rest stdlib. |
| Bundled models | `fas.traineddata` 3,325,955 B; `eng.traineddata` 15,400,601 B (tessdata_best, Apache-2.0 per manifest); `gemma-4-E2B-it.litertlm` 2,481,831,936 B not downloaded/verified; sha values in `models_default.json`; model files not in git/APK. |

### 7.2 Vulnerability check

- **OSV.dev API blocked (HTTP 403 from this network)** — could not query `api.osv.dev/v1/query`. No `osv-scanner` installed.
- **GitHub Advisory Database (pub ecosystem, 2026-12-24): 14 advisories**, affecting: `dio_http2_adapter`, `jose`, `shared_preferences_android` (= 2.3.3 only; lock has 2.5.5), `agent_dart`, `serverpod_*`, `pubnub`, `archive` (≤ 3.3.7; lock has 4.8.0), `dio`, `personnummer`, `http` (< 0.13.3; lock has 1.7.0). **None affects the locked versions.** (GitHub's Pub advisory coverage may be incomplete; this is not an exhaustive OSV/NVD check.)
- `dart pub outdated --json`: **8 outdated** of 138, all `isCurrentAffectedByAdvisory=false`; `resolvable/upgradable` null (could not resolve upgrades with mirror/current constraints):
  - direct: `cupertino_icons` 1.0.9 → 2.0.0; `flutter_riverpod` 2.6.1 → 3.5.0 (major; Dependabot PR failed/closed).
  - transitive: `bidi` 2.0.13→3.0.1, `cross_file` 0.3.5+5→0.4.1, `material_color_utilities` 0.13.0→0.13.1, `qr` 3.0.3→4.0.1, `riverpod` 2.6.1→3.5.0, `test_api` 0.7.14→0.7.16.
- **Monitoring is off** (F-06): Dependabot alerts disabled, security updates disabled, dependency-review PR job fails, no CodeQL; repo has 0 Dependabot alerts because feature disabled, not because verified clean. All Dependabot PRs closed unmerged.
- Native/Maven libs not checked for CVEs (no SCA for `libLiteRtLm.so`, tesseract/leptonica, `tesseract4android` AAR, AGP/Kotlin/androidx). WordPress core/plugin CVEs not checked.

### 7.3 Licences (verified from local package LICENSE / README; not legal advice)

| Component | Version | Licence found | Notes |
|---|---|---|---|
| `syncfusion_flutter_pdf` + `syncfusion_flutter_core` | 36.1.30 | **Syncfusion commercial / Community Licence** (not OSS). Community requires <$1M annual gross revenue AND <5 developers and agreement to Syncfusion terms; package README calls itself commercial and says a licence is required. | **F-09:** project README only warns; no evidence of registration/licence. Used in `pdf_import_service.dart`. Confirm eligibility/obtain licence or replace. |
| `litertlm_dart` | 0.21.0 | **MIT** (Copyright 2024 Sasha Denisov); package ships `NOTICES` (~2.7 MB) and native `libLiteRtLm.so` | Verify third-party notices are surfaced; licence of bundled LiteRT-LM native binary not independently verified. |
| `flutter_tesseract_ocr` | 0.4.32 | **BSD-3-Clause** (Copyright 2019 Ahmet tok) | `docs/MODELS.md:399` wrongly says MIT. Bundles `tesseract4android-release.aar`; docs claim tesseract4android Apache-2.0 (not independently verified). |
| `printing` 6.0.0 / `pdf` 3.14.0 | | **Apache-2.0** | |
| `flutter_secure_storage` 11.2.0, `share_plus` 13.3.1, `open_filex` 5.0.0, `image_picker` 1.2.4 | | **BSD-3-Clause** | |
| `file_picker` 13.6.3 | | **MIT** | |
| `material_ui` 1.14.0 | | BSD-3-Clause (Flutter Authors) | **Declared direct but never imported** in `app/lib`/`app/test` → remove. |
| `flutter_lints` 6.0.0 etc. | | BSD-3 (not individually checked for all 133) | Inventory-only; not every transitive licence was read. |
| Vazirmatn fonts | bundled | **SIL OFL 1.1**; `assets/fonts/OFL.txt`, `AUTHORS.txt` present | Good. |
| OCR models `fas`/`eng` | tessdata_best | **Apache-2.0** per `models_default.json`/docs | Source URLs documented. |
| `gemma-4-E2B-it` model | Hugging Face `litert-community` | **Apache-2.0 per repo docs / model card claim** | **Not independently verified**; model not downloaded. If actual terms differ, commercial restrictions may apply. |
| WordPress plugin code | | GPL-compatible WP plugin (project code); no explicit LICENSE file in repo? | No top-level LICENSE file found in tracked files; project README claims code prepared for Azin New Pipe Iran. Clarify licensing for deliverables. |

- **No in-app licence/attribution screen:** no `showLicensePage`, `LicensePage`, `showAboutDialog` or `licenses` references in `app/lib` (though `docs/MODELS.md:404` requires retaining attributions in an OSS/licences screen). Font OFL text is bundled as an asset but not shown.
- **F-15:** correct `flutter_tesseract_ocr` licence; stale 1.1.0 statements (`README.md:40,59`, `docs/RELEASE_VERIFICATION.md:27` vs live/HEAD 1.2.0); `docs/SECURITY.md:48` stale; stale `docs/SECURITY.md:36` claim ("manifest SHA is enough").

---

## 8. Key rotation list (names only; no values)

| Key / secret name | Where it exists | Leak evidence | Required action |
|---|---|---|---|
| `github_token` (owner GitHub PAT `ghp_…`) | `.secrets/secrets.json`; **plaintext in `_work/store-secrets.cjs`**; was supplied in chat per docs | No public git/GitHub leak; local scratch + chat delivery | **Rotate now** (high privilege: repo admin). Replace with fine-grained token; do not keep in scratch scripts. |
| `wpcc_key` (`WPCC_KEY` in Actions) | `.secrets`, GitHub secret `WPCC_KEY`, `_work/store-secrets.cjs`, delivered chat; grants file write + raw DB query on live WP | No public leak; local scratch + chat | **Rotate now**; scope/IP-bind or replace with dedicated minimal CI key. High-impact if leaked. |
| `telegram_bot_token` (`TELEGRAM_BOT_TOKEN`) | `.secrets`, GitHub secret, live plugin settings (`otp_telegram_bot_token`), delivered chat | No public leak found; stored plaintext in DB options → included in DB backups | **Rotate after OTP-delivery cut-over**; protect/encrypt backups. |
| `android_keystore_password` (`ANDROID_KEYSTORE_PASSWORD`, `ANDROID_KEY_PASSWORD`; same value for both) | `.secrets`, `app/android/key.properties` (ignored local), GitHub secrets, delivered chat | No public leak; local file only (outside git) | **Rotate password only if `.secrets`/local exposure is suspected** (change via keytool + update `.secrets`/key.properties/GitHub secrets); use separate store/key passwords. **Do NOT regenerate the signing key** — it would break update continuity for installed users. |
| `telegram_chat_id` (`TELEGRAM_CHAT_ID`) | `.secrets`, GitHub secret, live plugin settings, **public repo `class-azin-admin.php:190` + plugin ZIP**, delivered chat | **Public exact-value leak (F-04)**, introduced `bba4e74`, present at `df1424f` | **Cannot be rotated**; remove placeholder from code; treat as public. If privacy matters, move to a new chat/group and update the secret. |
| `wp_user` | `.secrets`, `_work/store-secrets.cjs`, delivered chat | No public leak; not a credential by itself | If the WP account password was shared/reused, **change it**; otherwise no key rotation. |
| `ANDROID_KEYSTORE_BASE64` / keystore file `.secrets/azin-release.jks` | `.secrets`; GitHub secret; never in git | No leak found | **Protect + offline backup**; if ever compromised, treat as full signing compromise (new key means breaking updates). |
| `ANDROID_KEY_ALIAS`, `WP_BASE_URL`, `TELEGRAM_CHAT_ID` | GitHub Actions secrets | Not credentials | No rotation; names only. |
| `GITHUB_TOKEN` (Actions) | ephemeral per run | Exposed job-wide in `release.yml` (F-02) | Not rotatable; fix workflow scoping/permissions and pin actions. |
| AI/SMTP secrets (future/current server settings) | `azin_settings` in WP DB (not present in this delivery; docs) | None found in this repo | If configured later: rotate on delivery; encrypt backups; never put in app/repo. |

**Must rotate now:** `github_token`, `wpcc_key`. **Rotate at cut-over:** `telegram_bot_token`. **Exposed/not rotatable:** `telegram_chat_id` (remove from code). **Conditional:** keystore passwords (do not rotate signing key), `wp_user` password. **Protect:** release keystore (`.secrets/azin-release.jks` + GitHub secret) with offline backup.

---

## 9. What could not be verified / limitations

- **OSV API blocked** (HTTP 403); GitHub Advisory DB (Pub, 14 entries) + `dart pub outdated` used instead → vulnerability coverage is not exhaustive. No Maven/native/WordPress CVE scanning; no SBOM generation.
- **Large CI artifacts not byte-scanned:** 6 × ~94 MB `azin-proforma-android-release` zips were listed but not downloaded (network slow). All 16 gitleaks SARIF artifacts and all available logs were scanned; the public release APK/AAB (matching hashes/digests, scanned locally with apksigner + secret scan) were covered. One cancelled CI run (`51608823511`) logs were unavailable.
- **GitHub artifact accessibility** to unauthenticated users was not tested; artifact retention 30 days means old CI builds disappear, but before then they are downloadable by repo readers (assumed).
- **Live site:** 17 unauthenticated requests only. No authenticated/admin testing, no fuzzing, no common-backup path guessing, no invoice PDF fetch (unknown URL), no WPCC auth testing, no testing of other plugin namespaces (`bavar/v1`, `mohsenai/v1`), no WP core version confirmed (readme generic). PHP/JS vulnerability review of WPCC/bavar/mohsenai not done.
- **APK update flow was not run on a device/emulator.** Android's signer-continuity/versionCode behavior is described from platform behaviour + manifest inspection, not empirically tested. No first-run/device test.
- **Model licence (Gemma 4 E2B) not re-verified** (not downloaded; docs say Apache-2.0 per HF cardData). `litertlm_dart` native notices not reviewed line-by-line.
- **`_work` local scan** covers 9,696 files (some huge binaries skipped); report includes only names/paths. `.secrets` is assumed correct; no attempt to enumerate other credential stores (browser, OS keychain).
- **Deleted OTP log:** verified GitHub API 404, but external caches, forks/clones made during the ~22-minute exposure window, and search-engine caches cannot be ruled out. Phone leak was one number (customer/owner); no code was exposed.
- **Concurrent work:** uncommitted `app/` edits at hand-off were not audited; the repo may advance after this snapshot; re-run the secret scan before any publication.
- Timestamps/remote state were changing during the audit; snapshot recorded as `main = df1424f`, tag `v1.0.0 → b663007`.

---

## 10. Positive controls verified (avoid regressions)

- No token/private key/password/keystore/DB dump/customer list in 201 git blobs, tracked files, ignored working tree (except local key.properties), 38 Actions logs (all available), 16 gitleaks SARIF artifacts, or scanned APK/AAB. Secret scanning + push protection enabled; secret-scanning alerts 0; gitleaks clean each run.
- Tag `v1.0.0` points to a real commit; both branches in sync except expected develop lag; no orphan commits/blobs; one expected dangling tag only.
- APK is release-signed with v2 scheme, RSA-2048, signer cert matches `.secrets` keystore (`azin-proforma`, SHA-256 `ee5ae5…`); published APK/AAB digests match manifest and SHA256SUMS; parts reconstruct correct size/hash; `/app/update` behaves correctly for build 1 vs 2.
- `allowBackup=false`, `usesCleartextTraffic=false`, only `exported=true` launcher activity, plugin providers non-exported; token in `flutter_secure_storage`; cleartext blocked; API over HTTPS.
- Release workflow hard-fails if no keystore; cleaned up signing files in CI at end; `gitleaks` runs on every push/PR/weekly; default workflow permissions read; no `pull_request_target`; fork PRs get no secrets.
- Live site: directory listings for azin-proforma/pdfs/models/releases are 403; `/wp-json/wp/v2/users` 403; `update.json` matches repo/GitHub; no DB dump found; models public as designed.
- Docs are candid about device tests not done, local release publication, and Syncfusion licence check.

---

## 11. Recommended remediation order

1. **Now (credential hygiene):** delete `_work/store-secrets.cjs`; rotate `github_token` + `wpcc_key`; remove the real `telegram_chat_id` placeholder (F-04, F-10); consider rewriting history only if done before clones/forks spread (0 forks now) and deleting/rotating the exposed identifier (not a credential).
2. **Update chain:** add signed manifest (Ed25519/PKCS#7 with offline key) + verify in app; pin release cert SHA-256 (`ee5ae5…`) and package name inside app before `installApk`; pin/allowlist part origins, cap size/parts, per-part hashes; persist highest seen build; verify APK `versionCode`; sign release checksums/attest.
3. **CI:** remove keystore from PR/push CI (sign only in protected tag/job with environment reviewers); scope WPCC_KEY/GITHUB_TOKEN to the publish step; default `contents: read` job-level; pin all actions to commit SHA + `sha_pinning_required`; protect `main`/tags; fail/no "release" name on debug builds; verify signer before upload (F-02/F-07/F-08).
4. **Detection:** enable dependency graph + Dependabot alerts/security updates; fix dependency-review action; add CodeQL/OSV-Scanner; schedule audits; don't close all dependency PRs with dependency graph off (F-06).
5. **Release:** actually run the fixed Release workflow from a tag in a non-public/dry-run mode, publish future versions only from CI, add artifact attestations; align tag/build (F-08).
6. **Privacy:** move invoice PDF serving behind authenticated/short-lived signed URL or at least high-entropy names + noindex; protect/encrypt DB/uploads backups; remove phone from any future logs; delete old PII logs at source (F-05/F-11).
7. **Site:** HSTS, CSP, X-Frame-Options/frame-ancestors, Referrer-Policy, Permissions-Policy, nosniff on HTML; WAF/CDN; restrict/hide WPCC routes, block readme.html; review other plugin namespaces (F-13).
8. **Housekeeping:** remove tracked Gradle report, scrub docs local paths, fix `flutter_tesseract_ocr` licence + version matrix docs, add OSS licences screen, remove unused `material_ui`; regenerate lock from official pub.dev or document mirror; update outdated majors with tests (F-12/F-14/F-15).

---

## 12. Appendix — evidence index

- **Commits:** `ffdcd14` initial → `d7ccd93` (tag pre-cursor) → `b663007` = tag `v1.0.0` → `c4fd508` → `a279a2d` → `e08092e` (= develop) → `e97ea86` (OTP relay, leaked phone in run) → `bba4e74` (plugin 1.2.0; introduced chat-id placeholder) → **`df1424f`** (removes otp-relay; HEAD).
- **Tags:** annotated `v1.0.0` object `7259a459…` → `b663007`; dangling annotated tag object `e4c173e6…` → `d7ccd93` (no extra commit content).
- **Workflows:** `.github/workflows/{ci,release,security,notify}.yml`; removed `otp-relay.yml` at `df1424f`.
- **Runs:** Release `51578878413` failed at setup-android (only Release run); CI successes include `51583549855`, `51585058722`, `51585064032`, `51605338121`, `51609097620`; Security push successes include `51578878225`, `51583544751`, `51583549839`, `51584014631`, `51585058503`, `51585064034`, `51605338106`, `51608823443`, `51609097498`; PR Security failures sample `51579250994` (dependency review unsupported); OTP relay `51605338769` (deleted → 404); cancelled CI `51608823511` logs unavailable.
- **Artifacts:** 22 total — 16 gitleaks SARIF (0 findings each); 6 `azin-proforma-android-release` (latest `17777493409`, df1424f; `17775559330` e97ea86; `17768691059` e08092e; `17767960519` c4fd508; `17766375015` dependabot PR 92b3356; etc.).
- **Release assets:** digest values as in §4.2; local `app/build/.../app-release.apk` SHA-256 `d1348b43…`; AAB `b71c2b93…`; `SHA256SUMS-1.0.0.txt` content matched; `update.json` SHA-256 `f6a5aea0…` (site + GH asset).
- **Live probes:** 15 + 2 recorded in §6; all unauthenticated; target `https://mohsenfathiai.ir`.
- **Local-only evidence:** `_work/build_release_apk.log` (Flutter assets from `mirror.sjtu.edu.cn/flutter`), `_work/publish-release.log` (local publication), `_work/store-secrets.cjs` (F-10; do not distribute), `app/android/key.properties` (ignored; keystore password), `.secrets/` (do not distribute).
- **Key files:** `app/lib/core/services/update_service.dart`; `scripts/publish-release.mjs`; `app/android/app/build.gradle.kts`; `app/android/app/src/main/AndroidManifest.xml`; `backend/wordpress-plugin/includes/class-azin-update.php`; `class-azin-admin.php:190`; `class-azin-invoices.php:956-989`; `docs/RELEASE_VERIFICATION.md:70-80`; `docs/SECURITY.md`; `docs/MODELS.md:394-406`; `app/pubspec.lock`; `_work/audit/` peers.
