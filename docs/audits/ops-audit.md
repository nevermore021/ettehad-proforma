# Ops, CI/release, testing-evidence, backup and documentation audit

**Project:** `nevermore021/ettehad-proforma` (public GitHub repo) — Azin Proforma / پیش‌فاکتور
**Version under audit:** v1.0.0, build 2 (tag `v1.0.0` → commit `b663007d42bfbd134c655536638e0642502f8e4e`)
**Audit window:** 2026-12-24 17:59–18:25 Asia/Tehran (14:29–14:55 UTC). Snapshot values below are from 14:46–14:49 UTC unless stated otherwise.
**Mode:** read-only. No product/workflow/secret file changed. No workflow, deploy, release or test was triggered. The only file written is this report.

**Method:** local `.git` inspection with the portable Git at `C:\dev\tools\mingit\cmd\git.exe` (`git` was not on PATH); GitHub REST API read-only using `github_token` from `C:\important_mohsen\.secrets\secrets.json` (never printed); public HTTPS GETs of the live site and release URLs; local APK/AAB inspection with `apksigner`, `aapt2`, `keytool`, `jarsigner`; review of local logs under `C:\important_mohsen\_work`. `gh` CLI was not installed. **I did not re-run the tests** (they hit live data); test results below are the recorded logs, not independently re-executed by me.

**Important snapshot caveat (live moving target):** while this audit ran, another workstream was changing the repo and production.
- `main` HEAD was `e97ea86` (18:01:45 IRST); `origin/develop` was `e08092e`; the worktree was **dirty** (11–12 modified/untracked files) with uncommitted v2 WIP: backend `AZIN_PROFORMA_VERSION`/`AZIN_PROFORMA_DB_VERSION` changed to **1.2.0**, new `class-azin-otp-delivery.php`, app auth/state files edited.
- Live `GET /wp-json/azin/v1/health` returned **`plugin_version:"1.2.0"`** at 14:43:50Z and 14:46:22Z, while the public update manifest still advertises app **1.0.0 / build 2** and repo docs still say plugin 1.1.0.
- Therefore: v1 findings below are stated against the immutable tag/main baseline; the dirty-v2 state is reported separately as a release-readiness risk. Re-run the version matrix after the WIP is committed.

**Bottom line:** v1's **file-level integrity is internally consistent** (local APK/AAB hashes = GitHub Release asset digests = `SHA256SUMS`; site manifest = GitHub `update.json`; live `/app/update` offers build 2 to build 1 and says build 2 is current). But v1 **did not pass a release gate**: the Release workflow never succeeded, the tag commit's CI failed, the release was made public before any green CI on main/develop, and the published binaries were local builds that predate the first commit and differ from both CI-built artifacts. For v2, the release pipeline, backup/restore drill, migrations/reversibility, load/concurrency, logging/error trace IDs, API docs, licensing notices and evidence traceability all need work before a public v2 tag.

---

## 1. Release timeline (UTC; IRST in parentheses)

| UTC | IRST | Event / evidence |
|---|---|---|
| 11:46:45 / 11:47:04 | 15:16:45 / 15:17:04 | Local signed APK/AAB written (`app/build/.../app-release.apk` 75,336,195 B = `d1348b43…`; AAB 59,663,563 B = `b71c2b93…`). Logs: `_work/build_release_apk.log`, `_work/build_release_aab.log`. |
| 11:48:23 | 15:18:23 | First commit `ffdcd14` created — **98 s after the APK was built**; `d7ccd93` 1 s later. |
| 11:49:43 | 15:19:43 | Commit `b663007` ("ci: add GitHub Actions…") and annotated tag `v1.0.0` (`7259a45` → `b663007`). Tag pushed 11:49:58. |
| 11:49:58–11:52:12 | 15:19:58–15:22:12 | CI #1 `51578878165` on `main`/`b663007`: **failure** — Android job fails at `android-actions/setup-android@v3` ("Wrong version in preinstalled sdkmanager" → "Failed to find package 'tools'"). Backend lint + Flutter tests succeed. |
| 11:49:58–11:50:23 | 15:19:58–15:20:23 | Release #1 `51578878413` on tag `v1.0.0`/`b663007`: **failure** at the same setup-android@v3 step; all build/publish steps skipped. |
| 12:09:52 | 15:39:52 | GitHub Release `v1.0.0` **published** (`published_at`). |
| 12:15:35–12:17:23 | 15:45:35–15:47:23 | Release assets uploaded: APK, AAB, `SHA256SUMS-1.0.0.txt`, `update.json` (the release went public before assets were attached). Publish log mtime 12:17:23. |
| 12:19:05–12:26:35 | 15:49:05–15:56:35 | `c4fd508` (workflow fix + docs + manifest) committed; CI #10 `51583549855` on `develop` is the **first green CI on main/develop**, ~17 minutes **after** publication. |
| 12:28:27–12:35:42 | 15:58:27–16:05:42 | `e08092e` (verification docs); CI #12 `51585058722` on `main` success; CI #13 `51585064032` on `develop` success. |
| 14:31:45–14:40:28 | 18:01:45–18:10:28 | `e97ea86` (OTP Telegram relay) committed; CI #14 `51605338121` on `main` success; OTP relay run `51605338769` success 14:32:04. |
| after 11:50 | — | **No further Release run.** No `workflow_dispatch` dry-run exists or was executed. Release workflow after the fix has never been exercised (docs `RELEASE_VERIFICATION.md:79` admit this). |

**Timeline conclusion:** the tag points at `b663007` (failed CI); the successful CI runs are on later commits (`c4fd508`, `e08092e`, `e97ea86`). The tag is an ancestor of current `main` but is **not** `main`; `main` is four commits ahead. The release was published before any successful CI run on a main/develop commit. A Dependabot-branch CI run (#5) succeeded at 11:59, but it is an unrelated commit/PR and not release evidence.

---

## 2. Findings (severity / status / evidence / action)

Severity: **P0** blocks v2 release/acceptance or is an active production privacy issue; **P1** must be closed before public v2 publication; **P2** should be fixed / documentation debt. Status: FAIL = evidence does not meet requirement; PARTIAL = some controls/evidence exist; OPEN = release-blocking state to resolve.

| ID | Sev | Status | Finding and evidence | Required action / acceptance |
|---|---|---|---|---|
| R-01 | P0 | FAIL | **Release workflow has never passed; the tag's workflow is the broken one; no dry-run.** Only Release run `51578878413` failed at `android-actions/setup-android@v3` (11:50:23Z). The `v1.0.0` tag tree still contains that step (`git show v1.0.0:.github/workflows/release.yml` lines 36–40); the `sdkmanager` fix exists only in `c4fd508` (post-tag). No Release run after the fix, no `workflow_dispatch`, no dry-run input; docs admit it (`docs/RELEASE_VERIFICATION.md:79`). | Add a real dry-run mode; dispatch it; run it until green on the intended tag; do not publish from a never-exercised workflow. |
| R-02 | P0 | FAIL | **Release published before green CI; tagged commit's CI failed; tested commits ≠ tag commit.** Tag `b663007` CI #1 failed 11:52:12Z. Release was published 12:09:52Z. First green CI on main/develop was #10 at 12:26:35Z on `c4fd508` (develop); #12 at 12:35:42Z on `e08092e` (main). Tag is `b663007`; `main` is `e97ea86` (4 commits ahead). `docs/RELEASE_VERIFICATION.md:70-79` records #10 while the tag's CI failed. | Gate publish on a successful CI (and Security) run for the **exact** commit, and only on a protected main/tag; fail closed if absent. |
| R-03 | P0 | FAIL | **Published artifacts were not CI-built and cannot be tied to a commit.** Local APK/AAB built 11:46:45/11:47:04Z, before the first commit (11:48:23Z); build logs and file mtimes; `_work/publish-release.log`; no clean-tree check in `scripts/publish-release.mjs`. CI builds from c4fd508/e08092e yielded different hashes: CI #10 APK `acada55d…`, AAB `334f4d8d…`; CI #12 APK `e8ed9c44…`, AAB `334f4d8d…`; published APK `d1348b43…`, AAB `b71c2b93…`. APK/AAB file hash = GitHub asset digest (so the published file is the local file), but **not** the tested CI artifact. Shared app subtree across tag/CI commits is only circumstantial. | Build once in CI from the tag SHA, publish that exact artifact, record run ID + SHA-256 + signer cert; investigate APK non-reproducibility; forbid local-build publication. |
| R-04 | P0 | FAIL | **No real backup/restore drill, no RPO/RTO.** `docs/BACKUP_RESTORE.md` is instructions only; "تمرین بازیابی" is a future recommendation (line 74); no restore log, backup artifact, measured time, or RPO/RTO anywhere. `docs/TEST_REPORT.md:76-82` lists backup/restore among untested. Live restore is not safe; plan in §8. | Do the staging/local restore drill in §8; record RPO/RTO; make backups scheduled, offsite and encrypted; attach evidence. |
| R-05 | P0 | FAIL (live) | **OTP relay leaks a real mobile number in a public Actions log.** `e97ea86` added `.github/workflows/otp-relay.yml` + `scripts/otp-relay.mjs`. Run `51605338769` (success; public run page returned HTTP 200) shows `MOBILE: 09…` in the job log and `OTP for 09… sent to Telegram chat (message_id=4453)`; the `workflow_dispatch` input itself is public. OTP code was **not** printed. Repo is public. | Treat as privacy incident: remove/restrict the public run log; stop putting mobile in dispatch input/logs; move relay to server-side admin or protected environment; log only a hash/last-4; restrict Actions log visibility. |
| R-06 | P0 | OPEN (v2 WIP) | **Current state is version-incoherent and uncommitted.** At 18:19 IRST worktree: plugin/DB `1.2.0`, new OTP delivery class, app auth/state edits (12 dirty entries); live `/health` = 1.2.0; app still `1.0.0+2`; docs still 1.1.0; update manifest still 1.0.0/build 2; `scripts/backend-test.mjs:292` still expects plugin 1.1.0. `backend-audit.md` §8 reports the OTP response `delivery` field changed string→object (breaking for old tests). | Treat as unreleased WIP. Before any v2 tag: commit, add tests, align app/docs/tests/manifest (§12), resolve API compatibility. Do not cut a release from this state. |
| R-07 | P1 | FAIL | **No tag/commit/clean-tree/provenance validation; workflow_dispatch `tag` input is ignored; hardcoded defaults.** `release.yml:26-28` checks out the selected ref, not `inputs.tag`; line 55 sets tag from `GITHUB_REF_NAME` first (manual dispatch from main yields `main`); no check that tag = `v{version}`, that HEAD = tag commit, that tree is clean, or that the commit is on main/tested. `publish-release.mjs:47-49` defaults version 1.0.0/build 2; `target_commitish: opts.target || 'main'` (line 396). | Fix checkout ref, use `inputs.tag`; validate tag = v{version}, HEAD = tag commit, commit = expected, clean tree, main ancestry, green CI/Security; make version/build/tag required arguments; remove defaults. |
| R-08 | P1 | FAIL | **Publish is non-atomic and unsafe to re-run; no GitHub download verification; publish race.** `publish-release.mjs` writes site parts/manifest/download page (lines 249–367) before GitHub uploads (369–434); on failure the site can advertise an incomplete release. Existing GitHub assets are **silently skipped** by name (417–424), so a rebuild with different bytes leaves stale binaries. No GitHub asset re-download/hash check. No lock/concurrency. `--skip-site` still uploads a `update.json` with empty URLs. No staging. `published_at` is client clock. V1 assets were attached after publication (12:15–12:17Z vs 12:09:52Z). | Make publish staged: GitHub draft → upload → re-download/hash → site parts/manifest last → publish; fail on conflicting existing assets (never skip silently); lock; staging/dry-run; re-verify final URLs; remove unsafe skip-site path or fail early. |
| R-09 | P1 | FAIL | **Signing/secret hygiene and no signing assertion.** Release job sets `WPCC_KEY` and `GITHUB_TOKEN` at job env (lines 20–24) for build/test steps; `contents: write` at workflow level; default `checkout` persists credentials; build scripts can read `.git/config` token and env. `ci.yml` decodes the production keystore on feature/release pushes and same-repo PRs (lines 101–120), where PR/modified Gradle/pub hooks run. No `apksigner verify --print-certs`, no signer-fingerprint baseline compare, no `aapt2` version assertion. Cleanup is `rm -f` only (`if: always()`). Actions are pinned to floating major tags. | Separate trusted build/sign job from publish job; restrict release keystore/WPCC to protected refs/environments with reviewers; `persist-credentials:false`; least permissions; pin actions by SHA; verify signer cert = `EE5AE5…` and versionCode/Name = pubspec; verify failed-signature/cleanup behavior. |
| R-10 | P1 | FAIL | **No release protection / hardening.** GitHub API: environments `total_count: 0`; `branches/main/protection` → 404 "Branch not protected"; rulesets `[]`. Release has no `concurrency`, no `timeout-minutes`, no `environment`/reviewers. CI concurrency cancels main runs (#9 and #11 cancelled). Dependabot config was removed; its PR runs failed. No tag protection. | Add protected `production` environment + required reviewer; tag ruleset blocking update/delete of `v*`; branch protection for main; release concurrency (no cancel), timeouts, least privilege; reintroduce Dependabot/renovate and keep PR checks green. |
| R-11 | P1 | FAIL | **CI coverage gaps.** CI runs PHP `-l`, Node/Python syntax, JSON parse, `flutter format/analyze/test`, Android build. It does **not** run the 96 live backend checks, 16 admin checks, migration tests, load/concurrency, device/instrumentation, OCR benchmark, license/audit. `ci.yml:46-48` runs `verify_catalogs.py --help … || true`, masking failure. No version-consistency check, no signing/version assertions, no release dry-run. Backend test is production-targeting and hardcodes `1.1.0` (`scripts/backend-test.mjs:292`); WIP 1.2.0 is untested. | Add hermetic/staging CI suites (contract, migration, admin, fixture-based UI-to-DB), fail-closed data checks, version/signing assertions; record test IDs; keep load/OCR/device as documented release gates with evidence. |
| R-12 | P1 | FAIL | **DB migrations are not versioned or reversible.** `Azin_DB::maybe_upgrade()` (`class-azin-db.php:64-68`) calls `activate()` → `dbDelta` of all tables whenever the single `azin_db_version` option differs from `AZIN_PROFORMA_DB_VERSION` (same string as plugin version). No migration files, no per-version up/down, no data backfill/transaction, no rollback. WIP adds `delivery_status TEXT NULL` (v1.2.0) relying on this. | Introduce `Azin_Migrations` with explicit version→up (and documented down/restore), store `db_version` separately, add v1→v2 migration + fresh-install tests, idempotence, rollback test; never silently run `activate()` on any version change. |
| R-13 | P1 | FAIL | **Updater security/failure-handling gaps.** Manifest is unsigned JSON over HTTPS; no host/scheme allowlist or signer-cert check before install; delete-and-restart on network cut; no disk-space preflight/ENOSPC-specific message; no resume for in-app APK (models resume via Range); per-part size coverage depends on total; `installApk` relies on Android installer. Unit tests cover direct/multi-part, SHA/size mismatch, HTTP 500, missing URL/SHA, installer errors — **not** mid-stream cut, disk full, redirects/host, manifest signature, or real install/upgrade. | Signed manifest (detached signature, pinned key), allowlist origin, disk preflight, retry/resume, explicit error messages, signer/package/version check, tests for each failure; keep SHA-256 mandatory. |
| R-14 | P1 | FAIL | **Docs are stale or missing.** `API_CONTRACT.md` still documents retired password `/auth/register`/`/auth/login` (lines 104–120) and has **no** `/auth/request-code` or `/auth/verify-code`; health says `plugin_version:"1.0.0"` (line 35); header says `Version: 1.0.0` (line 239); update example says 1.0.1 and "CI writes manifest" (lines 74–99); min Android API 24 (line 44). No architecture/trust-boundary doc (README `معماری` is a tree), no logging/trace-ID doc, no release runbook, no consolidated rollback runbook, no evidence template/requirements matrix, no RPO/RTO. README/CHANGELOG limitations exist and are candid. | Rewrite API contract for OTP + current responses; add ARCHITECTURE, LOGGING/OBSERVABILITY, RELEASE_RUNBOOK (dry-run→publish→verify→rollback), TEST_EVIDENCE_TEMPLATE/REQUIREMENTS_MATRIX; sync all version/CI claims. |
| R-15 | P1 | FAIL | **Licensing/third-party notices incomplete.** No repo-level `LICENSE`, `NOTICE`, `THIRD_PARTY_NOTICES` (GitHub API license `null`). Vazirmatn has `OFL.txt` + `AUTHORS.txt`; docs mention tessdata/Tesseract Apache-2.0 and Gemma Apache-2.0; **Syncfusion commercial license unresolved** (README/CHANGELOG explicitly say check); no bundled license texts/notice screen for Flutter/Dart deps, `tesseract4android`, `litertlm_dart`; no SBOM or license/vulnerability scan. Model metadata is triplicated and already drifted (`app/assets/data/models_default.json` vs `assets/models/models.json` vs `config.php` mirror); Gemma URL uses `resolve/main` while `hf_revision` is pinned. | Resolve Syncfusion license or replace; add LICENSE/THIRD_PARTY_NOTICES/SBOM; generate model metadata from one source; pin HF URL to `hf_revision`; add license/audit check to CI; in-app notices screen. |
| R-16 | P1 | FAIL | **Evidence is not traceable or independently reproducible.** Logs exist only for 96/96 API, 16/16 admin, 129/129 Flutter, OCR and publish, but lack Test IDs/Requirement IDs, commit SHA, environment header and per-test input/expected/actual/artifact; admin UI script (`_work/backend/admin-ui-test.mjs`) and all raw logs are outside the repo (`_work` is gitignored). `docs/TEST_REPORT.md` claims are narrative; no screenshots/device/UI-to-DB E2E; no independent reviewer run. See §7. | Adopt the evidence record in §7.1; commit evidence index/logs (redacted) or CI artifacts; move admin test into repo; add requirement matrix and reviewer sign-off; make an independent reviewer able to repeat from the tag. |
| R-17 | P2 | PARTIAL | **Tag vs docs drift and stale claims.** `v1.0.0` tag tree has no `docs/RELEASE_VERIFICATION.md`, no `.release-manifest.json`, and the pre-fix workflows; those exist only on main. `TEST_REPORT.md:81` still says CI hadn't run; `RELEASE_VERIFICATION.md:78` says #11 was building (it was cancelled at 12:28:50Z; #12/#13 later succeeded). Local object DB contains an unreachable tag object pointing at `d7ccd93` (current tag points at `b663007`), suggesting the tag was moved; no remote audit record/protection. | Stop moving tags; protect tags; record final CI facts in docs; make the verification doc + manifest either part of the tag or clearly post-release artifacts; never claim an untagged commit's workflow is what the tag contains. |
| R-18 | P2 | PARTIAL | **Deploy script/ops.** `deploy-backend.mjs` at v1 hardcoded `Version: 1.1.0` (`buildZipFile`); WIP now derives header/config (good) but still builds a timestamped ZIP, writes tracked `backend/dist/*.zip`, installs straight to live, has no pre-deploy backup/preflight/dry-run/rollback, and only checks active + health 200 (does not assert version or run smoke tests). `otp-relay.mjs` hardcodes `wp_` table prefix although the prefix is configurable (`BACKUP_RESTORE.md:5`; `backend-test.mjs` has `AZIN_TABLE_PREFIX`). | Make deploy staged/with backup; pass table prefix; assert returned plugin version and smoke endpoints; keep built ZIP deterministic/out of source or clearly artifact-only; add rollback command. |

---

## 3. Version consistency matrix

Rows: v1 baseline = `v1.0.0` tag `b663007` and current `main` `e97ea86` are identical for all version values (the only app/plugin/DB changes after the tag were workflow/docs/scripts/OTP relay; app subtree is untouched through `e97ea86`). WIP = dirty worktree/live at 18:19–14:46Z, **not committed**.

| Component / place | v1 tag & main | WIP at audit snapshot | Assessment / action |
|---|---|---|---|
| `app/pubspec.yaml` | `version: 1.0.0+2` | unchanged (app edits only) | v1 consistent; bump for v2. |
| Android `versionName` / `versionCode` | `app/android/app/build.gradle.kts:31-32` derives `flutter.versionName` / `flutter.versionCode` (no duplicate hardcode). Built APK `aapt2 dump badging`: `versionCode='2' versionName='1.0.0'`, `native-code: arm64-v8a`, targetSdk 36, minSdk 30. Generated `app/android/local.properties` also = 1.0.0/2 (untracked). | unchanged | Good single-source design; add CI assertion (`aapt2`/`bundletool`) + signer fingerprint check. |
| Backend plugin header (`azin-proforma-api.php:6`) | `Version: 1.1.0` | **1.2.0** (uncommitted) | Bump header and config together; CI/deploy should compare both. |
| Backend constant (`includes/config.php:16`) | `AZIN_PROFORMA_VERSION = '1.1.0'` | **1.2.0** | WIP; docs/tests not yet aligned. |
| REST API version / namespace | `AZIN_PROFORMA_API_VERSION = 1`; `AZIN_PROFORMA_REST_NS = 'azin/v1'`; docs "Contract v1" | API 1, namespace unchanged; OTP `delivery` shape changed per `backend-audit.md` | Keep API 1 only if backward compatible; otherwise bump API version/contract and app. Do not silently change v1 shape. |
| DB schema version (`config.php:22`) / option | `AZIN_PROFORMA_DB_VERSION = '1.1.0'`, option `azin_db_version` | **1.2.0** (WIP; adds `delivery_status`) | Separate schema version/migration map; test fresh + v1→v2 + rollback (§8). |
| Update manifest (`.release-manifest.json`, main) | version `1.0.0`, build `2`, size 75,336,195, sha `d1348b…`, 14 changelog items, 2 parts (57,671,680 + 17,664,515 = 75,336,195), `published_at 2026-12-24T12:10:31.153Z` | unchanged; live & GitHub `update.json` still 1.0.0/build 2 | Manifest matches artifacts and live endpoint; but manifest commit is **after** the tag (not in v1 tag tree) and `published_at` is not the release publish time (12:09:52Z). Regenerate for v2 only after artifact build. |
| Live `/app/update` | `version 1.0.0`, `build_number 2`, `update_available`: true for version_code 0/1, false for 2/3; parts 2, same sha/size | unchanged at 14:43Z | Verified OK for v1. |
| GitHub Release `v1.0.0` | tag `v1.0.0`; assets APK 75,336,195 (`sha256:d1348b…`), AAB 59,663,563 (`sha256:b71c2b93…`), `SHA256SUMS-1.0.0.txt` 192 B, `update.json` 3,790 B; `published_at 12:09:52Z`; target `main` | same | File hashes match local files; release-tag commit mismatch remains. |
| Model manifests | `app/assets/data/models_default.json`, `assets/models/models.json`, `includes/config.php::default_models()` all `schema_version 1`, `updated_at 2026-12-24`; fas 3,325,955 / `99e420…`, eng 15,400,601 / `8280ae…`, Gemma 2,481,831,936 / `3bbd6a…`; no app version/build field | unchanged | Three copies; app copy's Gemma `license_url` = HF README while `models.json`/backend use Apache URL + `model_card_url`; backend comment says "keep in sync". Deduplicate + add validation. Keep model schema version independent of app build (bump only if format/models change). |
| Docs | README plugin 1.1.0, app build 2, tag v1.0.0; CHANGELOG 1.0.0; INSTALL 1.0.0+2 / DB 1.1.0; API contract examples 1.0.0/1.0.1; RELEASE_NOTES_1.0.0; TEST_REPORT/RELEASE_VERIFICATION build 2 | still v1 numbers; live plugin 1.2.0 → docs stale | Update every version-bearing doc at v2; replace hardcodes or add a consistency test. |
| Release/tag metadata | annotated tag `7259a45` → `b663007` (tagger 11:49:43Z); tag ref pushed 11:49:58Z; orphan tag object `e4c173` → `d7ccd93` in local object DB; tag tree has pre-fix workflows, no manifest/verification doc | main e97ea86 | Tag was apparently moved after the "ci:" commit; tag does not point at a CI-green commit; do not repeat; protect `v*`. |

### 3.1 Hardcoded / duplicated version values found (v1 baseline)

| Location | Value / pattern | Note |
|---|---|---|
| `scripts/publish-release.mjs:47-49` | defaults `1.0.0`, build `2`, `v${VERSION}` | Dangerous if args omitted; make required and cross-check pubspec/tag. |
| `scripts/deploy-backend.mjs:131` (v1) | `/Version:\s*1\.1\.0/` header guard | WIP replaces with header-vs-config comparison (good); still no DB-version check. |
| `scripts/backend-test.mjs:292` | `plugin_version === '1.1.0'` | Will fail against live 1.2.0; not updated in WIP; not in CI. |
| `backend/wordpress-plugin/azin-proforma-api.php:6` vs `includes/config.php:16` | `1.1.0` both | Manual duplicate; keep and compare in CI. |
| `docs/API_CONTRACT.md:35,44,84,239` | 1.0.0 / 1.0.1 / min API 24 / Version 1.0.0 | Stale vs actual 1.1.0 / build 2 / minSdk 30. |
| `docs/MODELS.md:112` & `README.md:48` | min API 24 (README acknowledges actual APK 30+) | `AZIN_PROFORMA_MIN_ANDROID_API` = 24 vs app `minSdk=30`. |
| `app/lib/...` test fixtures (`update_service_test.dart` etc.) | version `1.1.0`, build 2 fixtures | Test data only; fine, don't treat as release version. |
| `.release-manifest.json` / `update.json` / docs / README links | 1.0.0/build 2 / `v1.0.0` | Must be regenerated together at v2; manifest is a release artifact. |
| `scripts/otp-relay.mjs` | `wp_azin_otp_requests` prefix hardcoded | Prefix is configurable; pass env/option. |
| `scripts/publish-release.mjs:396` | `target_commitish: opts.target || 'main'` | Should be the tag commit; never default to main. |

### 3.2 Specific mismatches

1. **API docs vs runtime:** `docs/API_CONTRACT.md` documents the retired password flow (`/auth/register`, `/auth/login` → HTTP 410 in `class-azin-auth.php`) and omits the live OTP endpoints (`/auth/request-code`, `/auth/verify-code`). The contract is not a valid v1 OTP contract.
2. **Plugin version docs:** `API_CONTRACT.md` health/header examples say 1.0.0; actual plugin 1.1.0 (v1) and live 1.2.0 (WIP); README says 1.1.0.
3. **Android minimum:** server config advertises `min_android_api: 24` (`config.php:31`, API_CONTRACT:44, MODELS:112); actual APK is `minSdk=30` (README acknowledges). Must be 30 or documented as separate server-side minimum.
4. **Model metadata drift:** app copy vs assets/backend copy differ (Gemma license URL/model_card_url); 3 sources; HF URL `resolve/main` despite pinned `hf_revision c6a120…`.
5. **WIP live:** `/health` 1.2.0 vs docs 1.1.0 / app 1.0.0+2 / manifest build 2 / backend-test expecting 1.1.0.
6. **Tag/doc mismatch:** `RELEASE_VERIFICATION.md` and `.release-manifest.json` are not in tag `v1.0.0`; the tagged release workflow is the pre-fix version; the tag's CI is red.

---

## 4. GitHub Actions status (read-only; runs as of 14:46Z)

| Run | Workflow / event | Commit | Result | Key evidence |
|---|---|---|---|---|
| `51578878165` | CI #1 / push `main` | `b663007` | **failure** | Android job failed at setup-android@v3; backend lint & Flutter tests passed. |
| `51578878413` | Release #1 / push tag `v1.0.0` | `b663007` | **failure** | failed at step 5 setup-android@v3; build/publish skipped. |
| `51583544755` | CI #9 / push `main` | `c4fd508` | cancelled | superseded by later main push. |
| `51583549855` | CI #10 / push `develop` | `c4fd508` | **success** | 3/3 jobs; artifact `azin-proforma-android-release` digest `d3c9c965…`; logged APK `acada55d…`, AAB `334f4d8d…`. |
| `51584014597` | CI #11 / push `main` | `a279a2d` | cancelled | Android job cancelled (in-progress when next push came). |
| `51584020071` | Notify Telegram #1 / dispatch | `a279a2d` | success | 1 message, message_id 4452 (`_work/notify.log`). |
| `51585058722` | CI #12 / push `main` | `e08092e` | **success** | artifact `135aa784…`; logged APK `e8ed9c44…`, AAB `334f4d8d…`. |
| `51585064032` | CI #13 / push `develop` | `e08092e` | **success** | artifact `34238497…`. |
| `51605338121` | CI #14 / push `main` | `e97ea86` | **success** | finished 14:40:28Z. |
| `51605338769` | OTP Telegram Relay #1 / dispatch | `e97ea86` | success | 14:32:04Z; public log exposes mobile (R-05). |
| Security pushes | #1, #10, #12, #14 | b663007 / c4fd508 / e08092e / e97ea86 | success | gitleaks; dependency-review skipped on push. |
| Dependabot PR runs | CI #2–#8, Security #2–#8 | dependabot branches | mostly failure | before `/dependabot.yml` was removed; not green PR gates; Dependabot currently absent. |
| Release after fix | — | — | **never run** | no dispatch, no dry-run, no re-run. |

**Artifact checksum comparison (from job logs, not downloaded by me):**

| Build | APK SHA-256 | AAB SHA-256 |
|---|---|---|
| CI #10 `c4fd508` (develop) | `acada55d6a52ba052f7d847891677f4bb38babb8304bf03edde6225550b06f58` | `334f4d8d95a95038afe4f10ff2bf6b6e28fd6529ba7b2ec38f8db8c7a7555849` |
| CI #12 `e08092e` (main) | `e8ed9c442a9cfbbdb66e69bf4f48193e9ae486b9cc5c0113c500be51982149ac` | `334f4d8d95a95038afe4f10ff2bf6b6e28fd6529ba7b2ec38f8db8c7a7555849` |
| **Published `v1.0.0`** | **`d1348b43f1aff863039049755d8dfdf6fcd7bd4ca95a4cc71fe5b18e4e140d1b`** | **`b71c2b930c695b072a55ec467d1f13ef445aa0d9298f58a5cc31a1d62b4103d5`** |

The two CI builds signed with the release key (logs: "Using release signing key from GitHub Secrets") reproduce the **AAB** but not the **APK**; neither equals the published pair. This proves only that CI is not the build of record; the APK is not byte-reproducible even for identical app source.

### 4.1 Workflow issues that matter for v2

- **No dry-run:** `release.yml` has only a `tag` input; there is no `dry_run`/`mode`, no `--dry-run` in `publish-release.mjs`, no staging target. The dispatch path was never executed.
- **Dispatch bug:** `tag` input is not used for checkout; `GITHUB_REF_NAME` wins at line 55; manual dispatch from `main` produces TAG=`main`. A tag push checks out the tag, but there is still no equality/ancestry check.
- **Tag push auto-publishes** without waiting for CI; tag `v*` can be created/moved/deleted by anyone with write access (no protection).
- **Publish race:** no `concurrency`, no lock, site and GitHub written sequentially, existing assets skipped.
- **Secrets in build env:** job-level `WPCC_KEY`, `GITHUB_TOKEN` (contents:write); signing keystore decoded in CI for every feature/release push and same-repo PR; checkout persists credentials; action pins are mutable tags. See R-09.
- **Not fail-closed:** if `WPCC_KEY` is missing the workflow only warns and uses `--skip-site`, still uploading an unusable `update.json` to GitHub; if gh upload partially fails, site already changed.
- **No post-publish verification** of GitHub assets (only site parts are re-downloaded by the script; v1 docs' GitHub HEAD checks were manual).
- **No signing/version assertions:** no `apksigner verify --print-certs`, no cert fingerprint compare, no `aapt2`/`bundletool` versionName/Code match, no artifact provenance/attestation.
- **Coverage:** backend live/admin tests are not in CI; CI only tests Flutter + syntax; `verify_catalogs.py --help || true`; no migration, load, device, license, or consistency checks.
- **Tag target:** `published_at` 12:09:52Z < first green main/develop CI 12:26:35Z; tag commit CI failed; current main is 4 commits ahead. The release cannot be called "built from tested commit".
- **Dependabot/PR gates:** Dependabot runs failed and Dependabot was removed; there is no automated dependency-update/security-audit loop. Security workflow is gitleaks (full history) + dependency-review on PR only; no `npm audit`/`pip-audit`/`pub outdated`/SBOM/license scan.

---

## 5. P0 recommendation: release-workflow dry-run and gated publish

Do this before any v2 tag/publish. Exact implementation is the lead's call; the acceptance behaviour should be:

1. **Inputs / mode.** `workflow_dispatch` inputs: `tag` (required), `expected_commit` (required 40-char SHA), `mode` (`dry-run` default, `publish`), optionally `run_publish_environment`. Tag-push triggers should at most run `dry-run`/verification; publish should require `mode=publish` plus the protected environment. **Do not** let `GITHUB_REF_NAME` override `inputs.tag`.
2. **Checkout.** `actions/checkout` with `ref: refs/tags/${{ inputs.tag }}` (or `ref: ${{ inputs.tag }}`), `fetch-depth: 0`, `persist-credentials: false`; set `TAG` from `inputs.tag` on dispatch and from `github.ref_name` only on tag push.
3. **Preflight assertions (fail closed):**
   - `git rev-parse HEAD` == `git rev-parse "$TAG^{commit}"` == `inputs.expected_commit`;
   - `TAG` matches `vX.Y.Z` and equals `v` + version parsed from `app/pubspec.yaml`; build number is an integer > previous published build (3);
   - `git status --porcelain` empty;
   - `git merge-base --is-ancestor HEAD origin/main` (or an explicit allowed release commit); tag object exists on remote; tag is not moved/reused;
   - query the GitHub API: CI workflow and Security run for this exact SHA exist with `conclusion=success`; for dry-run, allow "CI green on candidate, publish blocked until green" (make the gate explicit).
4. **Build once, verify, and keep that artifact.** Single build job: `flutter pub get`, format, analyze, tests; build signed APK+arm64 AAB; `apksigner verify --print-certs`; assert signer cert SHA-256 equals the v1 baseline **`EE5AE5A9701EE68EBE74FD3FB6295AD7C3DC29504CB72BFD7EE633826D33F4F6`**; `aapt2 dump badging`/`bundletool` asserts `versionName=2.0.0`, `versionCode=3`, package `ir.mohsenfathiai.azin_proforma`; compute SHA-256; write manifest in memory; upload artifact.
5. **Dry-run = everything except external writes.** Add `--dry-run` to `scripts/publish-release.mjs`; it must validate args/tag/version/build/artifact hash, run the same manifest builder, print the exact planned URLs/assets/update manifest, and **not** call WPCC, not create/update GitHub release, not write `.release-manifest.json` or site files. Exercise it until green with `mode=dry-run`; accept only a run whose logs show "no writes" and whose artifact digest equals the later publish artifact. Optionally run against a **staging** site/`AZIN_BASE_URL` with a separate key, never production.
6. **Publish job (after dry-run + reviewer approval).** Separate job, `environment: production` with required reviewers, `permissions: contents: write` only here; secrets (WPCC, GitHub token) only on the publish step; download the **exact** artifact from the green dry-run run (or reuse the run's artifact by ID/SHA); re-verify SHA-256 before upload. Create a **draft** GitHub release first; upload assets; re-download all assets (or HEAD/GET + hash) and verify; upload site parts; verify site parts by reconstruction/hash; write `update.json` last; check `/app/update` build-1/2 offers and current-build no-update; then publish the release; verify live download page + assets; write/upload evidence. Never re-build in the publish job.
7. **Asset handling.** If a release asset with the same name exists: compare size/hash; if identical skip, if different **fail** (or delete and re-upload deliberately). Do not skip blindly. On any failure before the final step, leave the public manifest pointing at the previous good build.
8. **Concurrency/hardening.** `concurrency: { group: release-${{ inputs.tag || github.ref_name }}, cancel-in-progress: false }`; `timeout-minutes`; action pins by SHA; protected tag ruleset (`v*` immutable), branch protection; required reviewer; no production secrets in PR/feature builds; `persist-credentials: false`.
9. **Acceptance evidence.** At least: dry-run run ID(s) green with no-side-effect proof; publish run ID green; tag/commit equality; CI+Security run IDs for same SHA; signer fingerprint; APK/AAB SHA-256; asset and site re-download hashes; live `/app/update` results; reviewer sign-off. v1 had none of these for its release.

This replaces the current v1 path where a tag push auto-published from a locally built binary before CI, with a tag whose workflow was broken.

---

## 6. Testing / evidence inventory

### 6.1 What exists (verified against logs; not re-executed)

| Evidence | Path / size / time | What it supports | Limitations |
|---|---|---|---|
| Live API test, final run | `_work/backend/test-final.log` 20,308 B (14:47:13); earlier `test-run1/2.log`, `test-v11-run*.log` | 96/96 PASS; PASS lines describe each scenario + actual values; cleanup verified `users=0,…`; final line `SUMMARY: 96/96 passed`. | No Test IDs/Requirement IDs; no commit/env header; script targets live site and mutates/cleans production DB; no fresh-install/migration; outside repo/gitignored; not in CI. |
| Admin UI test | `_work/backend/admin-ui-test-final.log` 3,456 B (14:47:30); script `_work/backend/admin-ui-test.mjs` 16,067 B | 16/16 PASS; HTML sections, nonce actions, MySQL/DB assertions, cleanup; real throwaway admin; version text 1.1.0. | Script is **only** in `_work` (not repo), so not reproducible from the tag; no IDs; not CI; no screenshots; live site. |
| Flutter unit suite | `_work/flutter_test.log` 40,794 B (15:05:11); `_work/analyze_app.txt` 19,141 B | 129/129 `All tests passed!` on Windows host; test names listed (finance 26, catalog 31, parser 33, model_manager 15, update 23, widget 1). | No device/instrumentation; per sibling `app-audit.md`: 0 `testWidgets`/`pumpWidget`, no widget/integration tests (the single "widget_test" is a formatter smoke); no commit/env header; no screenshots. |
| OCR benchmark | `_work/ocr-test/out` (24 files; `invoice-evaluation.json`, per-run txt/meta, page1/2 summaries); synthetic images/scripts in `_work/ocr-test`; kit copy in `scripts/models/ocr-sanity` | 4 synthetic invoice runs + 2 catalog-page runs; Persian digits amounts 0/12 vs Latin 12/12; confidence/fields; candidly documented in `docs/MODELS.md`. | Not Android native Tesseract; only synthetic + 2 pages, **not ≥100 docs**; raw output outside repo; Gemma full download/inference not done (`_work/ai-test`: ~390 MB partial file / 410 MB parts of 2.48 GB); no device screenshots. |
| Local build logs | `_work/build_release_apk.log` 1,206 B (15:16:50); `build_release_aab.log` 1,214 B (15:17:06); APK/AAB files | Built local signed artifacts; sizes 75.3 MB / 56.9 MB; timestamps. | No commit/toolchain/command/exit evidence; built **before first commit**; mirror download message; no signer check. |
| Publish verification | `_work/publish-release.log` 5,156 B UTF-16LE (15:47:23) | APK/AAB hashes, 2 parts, `update.json` bytes, live endpoint OK, parts downloaded+reconstructed hash OK, GitHub assets uploaded (log says release existed/updated); final JSON. | No commit/tag SHA; no GitHub asset re-download check; release published before assets; log only; site parts check was in-script. |
| Actions failure logs | `_work/gh_fail_51578878413.log` 221,073 B; `_work/gh_fail_51578878165.log` 217,624 B | Exact setup-android@v3 error lines; step conclusions. | Outside repo; only failure runs; no successful Release log (none exists). |
| Notify log | `_work/notify.log` 16,171 B | Notify run `51584020071` success; message_id 4452; secrets masked. | Not a product test; no delivery content check. |
| Docs evidence | `docs/TEST_REPORT.md` (14,026 B), `docs/RELEASE_VERIFICATION.md` (7,130 B), `docs/MODELS.md` (25,777 B), `docs/PRICE_SOURCES.md` | Narrative counts, hashes, untested list, OCR table, provenance. | Narrative only; claims not linked to IDs/commit/command; contains stale/contradictory CI statements; no raw logs in repo. |

No app/device screenshots, no UI-to-DB E2E run, no permission/install/upgrade evidence, no load/concurrency run, no backup/restore run, no dry-run evidence, no independent reviewer run were found. `docs/TEST_REPORT.md:14-16, 76-82` itself lists device/instrumentation, full Gemma, real SMS/AI, load, and backup-like gaps. The sibling `app-audit.md` additionally records 0 widget/integration tests and no invoice-PDF/OCR/controller tests.

### 6.2 Acceptance mapping (what v2 still needs)

| v2 acceptance area | Current state | Needed evidence / action |
|---|---|---|
| Fresh install vs upgrade separately | **not tested**; docs explicitly say so (`RELEASE_VERIFICATION.md:67-68`, `TEST_REPORT.md:76`) | Two separate runs on real device/emulator: clean install build 3; upgrade build 2→3 preserving token/invoices/settings/PDFs; record package/version/signer, before/after DB, screenshots/logcat; test same-key signature mismatch/downgrade refusal. |
| APK/AAB signing matches v1 | Local v1 APK v2-scheme verified; AAB `jarsigner -verify` exit 0; cert DN `CN=Azin Proforma…`, SHA-256 `EE5AE5…` for both; validity 2026-12-24→2054-05-11. **No repo/CI check; v1 docs don't record fingerprint.** | Record baseline fingerprint in release docs; automate `apksigner verify --print-certs` + keytool/jarsigner on AAB; compare to baseline; fail on mismatch; keep keystore offline/backups. |
| Update manifest/parts validity | PASS at file level for v1: site manifest == GitHub `update.json`, size/part sum/hash match; live endpoint version_code 1→true, 2→false; parts rebuilt hash per publish log; GitHub asset digests match local. | Add automated post-publish re-download/hash; sign manifest; allowlist; schema validation; test corrupted manifest/parts and wrong build/size; keep build numbers monotonic. |
| Incomplete / corrupt / network-cut / insufficient-storage | Unit tests cover HTTP 500, size mismatch, SHA mismatch, missing URL/SHA, installer errors; **no** disk-full/ENOSPC, mid-stream network cut, redirect/host, manifest signature, real install; app update restarts from zero on failure. | Add tests + device runs for each; disk preflight; retry/resume policy; Persian error messages; verify no `.part` orphan; evidence per scenario. |
| Safe rollback/recovery documented | Only `BACKUP_RESTORE.md` and brief `INSTALL.md:125`; no rollback runbook; suggests lowering manifest build (clients above don't downgrade; manual install only); no DB rollback steps; no real test. | Write `RELEASE_RUNBOOK` + rollback decision tree; do a staging rollback drill (app build 3→2 manual, manifest pull, plugin 1.2→1.1 + DB restore); record times/owner/comms. |
| Release built from tested commit | **FAIL** (R-02/R-03). | Gated CI dry-run/publish per §5; artifact from tested SHA. |
| SHA-256 final matches published | PASS for v1 (API asset digest + local file hash + SHA256SUMS + manifest). No CI assertion/provenance. | Automate and log in release; independent reviewer script that downloads and verifies. |
| Release workflow dry-run until green | **FAIL** — no dry-run; only run failed; never re-run. | §5 dry-run; green logs; publish run. |
| Workflows robust | **FAIL** (R-07–R-10). | Hardened workflows, protections, concurrency, pinning, secrets isolation. |
| CI coverage | PARTIAL (Flutter + syntax only) | Staging backend/admin/migration/contract suites; version/signing/license checks; no prod live tests in CI. |
| Docs current | FAIL (API contract, min API, CI claims, WIP versions) | Rewrite/sync per R-14; docs owner/review. |
| Logging/error trace IDs | **FAIL** — no logging calls in plugin (grep `error_log|trigger_error|…` = none); no request/trace IDs; `WP_Error` code/message only (`class-azin-rest.php`); app shows message; no correlation. | Request-ID middleware + `X-Request-ID`/`error.data.request_id`; structured logs with redaction; client display; retention/rotation; docs + tests. |
| DB migrations versioned/reversible | **FAIL** (R-12). | Migration map, fresh/upgrade/rollback tests, evidence. |
| Backup/restore docs + real test | Docs PARTIAL, **real test missing**; no RPO/RTO. | §8 drill; RPO/RTO; evidence. |
| Load/concurrency tests | **NOT DONE** (`TEST_REPORT.md:80`; no load scripts found) | Staging k6/autocannon: OTP rate limits, invoice create/PDF, catalog, update, 50–100 VUs, p95/error thresholds; record env/data/commit. |
| RPO/RTO | **MISSING** | Define with owner (proposal §8.2); measure in drill. |
| Dependencies/licensing | PARTIAL/FAIL (R-15; Syncfusion unresolved, no notices/SBOM). | Resolve, publish notices, scan. |
| No broad refactor without regression tests | WIP changes ~500+ lines across backend auth/OTP + app auth/state, uncommitted; no new tests in snapshot; old 96-check test still expects 1.1.0. | Split into reviewable commits with regression tests and a staging contract run before release. |
| Evidence per test (IDs/commit/env/command/expected/actual/log) | **FAIL** (R-16) | §6.3 template, tracked/CI evidence. |
| Independent reviewer reproducibility | **FAIL** — logs outside repo, admin script absent, release workflow broken/undocumented, no dry-run; reviewer can't repeat from tag. | Publish evidence index, move test scripts into repo, add `verify-release` script + runbook; independent reviewer executes. |
| OCR ≥100 docs | **NOT DONE** — synthetic invoice + 2 catalog pages only. | Build a 100+ doc Persian real/synthetic corpus with ground truth; measure field/amount accuracy by document type; record device vs WASM; gate on review flags. |

### 6.3 Required per-test evidence record (template)

```yaml
test_id: API-OTP-003                 # stable, referenced from requirements matrix
requirement_id: REQ-AUTH-02
commit: <40-char SHA>                # exact tested SHA, equal to tag for release evidence
tag: v2.0.0
env: {runner: staging|device, os: ..., php: ..., wordpress: ..., plugin: ..., api: ..., flutter: ..., android_sdk: ..., device: ...}
command: "node scripts/backend-test.mjs --suite otp"
input_fixture: path/hash             # synthetic data/seed hash, never real PII
expected: "one sentence, measurable"
actual: "one sentence + numeric result"
result: PASS|FAIL
artifacts: {log: path/CI artifact, screenshot: path, db_dump: path, sha256: ...}
executed_at: <ISO-8601>              # start/end
executor: <name> ; reviewer: <independent name>
notes/limitations: ...
```

Recommended evidence layout: `docs/evidence/v2/<test-id>/` (redacted logs, screenshots, SQL dumps of synthetic data, hashes) and CI upload with 30+ day retention; release-evidence bundle attached to the GitHub Release. Do not put real mobile numbers/OTP codes/tokens/keystore in evidence (the OTP relay log is a warning). Requirement matrix: `REQ-… | acceptance | test IDs | commit | evidence | status | owner`; no such matrix was found in docs.

---

## 7. Backup / restore, migrations and operations

### 7.1 Current state

- `docs/BACKUP_RESTORE.md` correctly identifies the assets: `wp_azin_otp_requests`, `wp_azin_invoices`, `wp_azin_contact_requests`, `wp_azin_notifications`, `wp_azin_ocr_jobs`; WP users/usermeta (role `azin_customer`); options `azin_settings` and `azin_db_version`; `wp-content/uploads/azin-proforma/` (PDFs, models, update.json, release parts); plugin zip/source; signing key offsite. It gives manual `wp db export`, `tar`, restore commands and a monthly drill recommendation.
- **No evidence any backup was taken or any restore was performed.** No backup file/timestamp/SHA/row-count, no restore time, no RPO/RTO, no evidence of offsite/encryption, no tested restore path. The actual host workflow is WPCC-based (`deploy-backend.mjs`, `publish-release.mjs`); docs' `wp db export`/`mysql`/SSH commands may not match available access. `docs/TEST_REPORT.md` lists no backup/restore test.
- **Schema/migration:** 5 plugin tables created by `dbDelta` in `Azin_DB::create_tables()`; `activate()` also seeds role/settings/uploads and sets `azin_db_version`; `maybe_upgrade()` (`class-azin-db.php:64-68`) runs `activate()` whenever the option differs. WIP adds `delivery_status` column and bumps DB to 1.2.0; no migration file/down/data backfill/transaction test.
- **Deploy:** `deploy-backend.mjs` installs/activates via WPCC and checks health 200, but does not take a backup, record current plugin version/zip hash, run a dry-run, or verify health version equals expected; no rollback script.
- **Table prefix:** site/table prefix can differ (`BACKUP_RESTORE.md:5`); `scripts/backend-test.mjs` accepts `AZIN_TABLE_PREFIX`, but `scripts/otp-relay.mjs` hardcodes `wp_`. Backup/restore/runbook must use the real prefix.
- **PII:** live tables may contain phone numbers, OTP codes, customer names/addresses, invoice data; `docs/BACKUP_RESTORE.md:32` notes SQL is confidential. Do not copy live dumps to shared/unencrypted paths; prefer synthetic staging fixtures for the drill.

### 7.2 Available tooling (checked read-only; nothing executed against live)

- `php` 8.1: `C:\dev\php\bin\php.exe`.
- Local WordPress with **SQLite** integration: `C:\dev\sda-wp\wordpress` (`DB_ENGINE=sqlite`, `sqlite-database-integration` plugin, DB file under `data/`). It is another project's site — copy to scratch, do not mutate it.
- `sqlite3.exe`: `C:\dev\android\platform-tools\sqlite3.exe`.
- Portable Git: `C:\dev\tools\mingit\cmd\git.exe`; Node available via DSH (`v24.22.3`) / `C:\dev\tools\node`; Flutter/JDK/Android tools under `C:\dev`.
- **No** MySQL/MariaDB server/client, Docker, or WP-CLI found; no running DB service. A SQLite restore proves logic only, not MySQL SQL parity; for final acceptance provision a disposable **MariaDB/MySQL** staging copy (or host staging) so `dbDelta`/ENGINE/charset/collation match production.
- **Read-only WPCC DB access is proven**: `scripts/backend-test.mjs` and `_work/backend/dbq.mjs` call `POST /wp-json/wpcc/v1/db/query` with the WPCC key and use it to read OTP codes and cleanup state. That is the feasible read-only export channel if export from live is approved. I did not query the DB during this audit.

### 7.3 Feasible, non-destructive restore drill (recommended; do not run on live)

1. **Environment:** fresh disposable WordPress + MariaDB/MySQL (or cloned staging) at a known commit; install plugin 1.1.0 and one copy of the v1 DB fixture. Copy `C:\dev\sda-wp\wordpress` only into a new scratch dir if using SQLite as an early smoke; final run on MySQL/MariaDB.
2. **Seed synthetic data** (no live PII): 2–3 users (role `azin_customer`), ≥10 invoices with PDFs (known SHA), pending/expired/used OTP rows, leads with/without consent, global+user notifications, OCR jobs, non-default `azin_settings` (without real AI keys), non-empty uploads (`pdfs/`, models/ stub files, `update.json`, release parts). Record fixture hash and expected counts.
3. **Baseline v1 fresh + upgrade:** run fresh install checks (tables/columns/indexes, role caps, options, uploads); then restore v1 snapshot and install 1.2.0 (WIP migration), run `maybe_upgrade` twice; verify `delivery_status` added, existing rows/options preserved, counts/hashes unchanged, no errors; test v1 plugin against v2 schema? (document forward/backward compatibility). Fresh and upgrade must be **separate** evidence runs.
4. **Backup:** export plugin tables + `wp_options` rows (`azin_settings`,`azin_db_version`) + user/usermeta relevant to plugin; tar uploads; record row counts, schema hash, dump SHA-256, time; encrypt at rest. For production, use read-only WPCC `db/query` `SELECT` per table/option (or a package with `wp db export` if SSH becomes available), never a live destructive test.
5. **Simulated failure:** in the disposable copy, drop/rename plugin tables + delete options or restore into a new empty DB; restore DB + uploads + plugin zip; reactivate; time the steps. (Do not touch production.)
6. **Verify:** `health`, `app/config`, brands/catalog counts 167/269/551, invoice GET + PDF download hash, OTP expiry/attempt behavior, notifications, lead CSV, `app/update` build behavior, admin page, row counts/hashes versus backup; check no orphan files; record restore duration, data loss window, and issues.
7. **Rollback drill:** from v2 state, restore the v1 backup + plugin 1.1.0 zip; verify health `1.1.0`, DB option `1.1.0`, old invoice reads; also document app rollback (build 3→2 manual install with same key; manifest tweak does not downgrade clients). Measure time. Repeat for update-manifest rollback: keep previous `update.json` copy; never lower `build_number` silently.
8. **Automate/document:** save scripts (`scripts/restore-drill.mjs`/runbook), evidence under `docs/evidence/`, define RPO/RTO, backup schedule/retention/offsite/encryption and an owner. At least a monthly drill, but run one **before v2 release** and record the measured result.

**Proposed RPO/RTO (owner must confirm):** RPO ≤ 24 h for daily DB+uploads backup (if OTP/invoice activity justifies, 1 h via more frequent DB dump); RTO ≤ 2 h for staging/full restore including verification. Record when backups run, where stored (encrypted/offsite), retention (≥7 daily + pre-release), and who can restore. Current measured baseline: **unknown / never measured**.

---

## 8. Logging / error trace IDs (missing)

- No `error_log`, `trigger_error`, `wp_debug_log`, `syslog`, or structured logger calls in `backend/wordpress-plugin/**/*.php` (grep = 0). Errors are `WP_Error(code,message,data)` with Persian messages and `status`; app `ApiException` shows `message`. `display_errors` is suppressed for `azin/v1` (`azin-proforma-api.php:79-86`); PHP/WP fatal logging is whatever the host does — no request correlation, no retention/format documented.
- No request ID generation/echo (`X-Request-ID`) or `error.data.request_id`; no client-generated correlation; no logs tying app error → API request → WP/PHP error → OCR/AI call. OTP/admin logs are dashboard data, not operational logs.
- README/SECURITY mention "logs must not print full OTP/tokens" but there is no logging implementation or doc; the current public OTP relay log shows mobile PII, so logging hygiene is not enforced.
- **Recommendation:** accept/propagate `X-Request-ID` (or generate UUID) in a `rest_pre_dispatch`/response filter; include `request_id` in `WP_Error` data and a structured JSON log line (timestamp UTC, level, request_id, route, method, status, duration_ms, user_id hash, error_code; never OTP/token/mobile/full AI key); log OCR/AI upstream failures with request id; expose request id in app error UI ("کد پیگیری") for support; define rotation/retention/access; add tests asserting header/error payload; document in `docs/LOGGING_OBSERVABILITY.md`. High-severity errors (AI 5xx, DB errors, OTP delivery failures) should alert.
- **Note:** the backend v1.2.0 WIP OTP delivery may log redacted error strings per `backend-audit.md`; re-check after commit.

---

## 9. Documentation and architecture gaps

**Current docs (exist, partial value):** README (features, honesty limitations, directory-tree architecture, links), API_CONTRACT, ADMIN_GUIDE, USER_GUIDE, INSTALL, SECURITY, BACKUP_RESTORE, PRICE_SOURCES (provenance/conversion/rounding; good), MODELS (OCR/model evidence; good), CHANGELOG, TEST_REPORT, RELEASE_VERIFICATION, RELEASE_NOTES_1.0.0, TELEGRAM_REPORT.

**Stale / wrong (must fix for v2):**
- `docs/API_CONTRACT.md`: still documents retired password auth and omits OTP endpoints; health/header examples at 1.0.0 vs actual 1.1.0; update example 1.0.1, "CI writes manifest"; min Android 24 vs 30. It claims "Contract v1" but isn't the contract implemented.
- `docs/TEST_REPORT.md`: §7 says CI hadn't been run while §5 describes CI success; `docs/RELEASE_VERIFICATION.md` says #11 was in progress (it was cancelled; #12/#13 later succeeded; #14 later green). `docs/MODELS.md:112` says min API 24; `MODELS.md:113-114` says `assets/models/models.json` isn't read automatically (app actually reads `app/assets/data/models_default.json`; backend mirrors `assets/models/models.json`). `INSTALL.md:83` describes a dependency/secret-pattern scan that `security.yml` doesn't do (only gitleaks + PR dependency-review).
- `README.md`: plugin 1.1.0 vs live 1.2.0; min Android 24 acknowledged as known inconsistency instead of fixed; release links remain v1.0.0 (fine for v1, update for v2).
- `v1.0.0` tag tree lacks `RELEASE_VERIFICATION.md`, `.release-manifest.json` and the workflow fix; docs on main describe a state not reproducible from the tag.

**Missing / should add:**
- `docs/ARCHITECTURE.md`: component/trust-boundary/data-flow diagrams (Flutter app, WordPress plugin, MySQL, uploads, WPCC management, GitHub Release, update manifest/parts, AI proxy, model hosting), deployment topology, auth/rate-limit/ownership boundaries, failure modes, decisions/ADR links. README's `معماری` is only a directory listing.
- `docs/RELEASE_RUNBOOK.md`: pre-flight (versions, backup, staging, evidence), dry-run, publish, verification, rollback decision tree, hotfix flow, Play Store/AAB path, tag protection, comms; current INSTALL release instructions are brief and unsafe ("lower build_number").
- `docs/ROLLBACK.md` or section: app update rollback semantics (no in-app downgrade; same signing key manual install; old assets retained), backend plugin rollback, DB restore, manifest rollback, kill-switch; tested timings.
- `docs/LOGGING_OBSERVABILITY.md` / support runbook (trace IDs, logs, alerts, retention, privacy).
- `docs/TEST_EVIDENCE_TEMPLATE.md` + `docs/REQUIREMENTS_MATRIX.md` (REQ→test→evidence→owner→status).
- Import formats/policy: Excel/CSV/PDF import formats are roadmap-only; no formal spec. Pricing policy: PRICE_SOURCES covers provenance/conversion/rounding; put tax/discount/rounding policy and test vectors in a single `docs/PRICING_POLICY.md`.
- Limitations/debt register with owners/exit criteria (README/CHANGELOG have candid lists but no owners/acceptance); consolidated roadmap beyond CHANGELOG Unreleased (e.g., PL1405-08, light version, device support).
- RPO/RTO/backup schedule doc; operations checklist (post-deploy smoke, monitoring, certificate/key rotation, WPCC key rotation).
- Model manifest single source + change procedure (HF revision pin, SHA verification, site mirror) and license/notice docs.

---

## 10. Dependencies and licensing

**Present/positive:** Vazirmatn OFL text + AUTHORS are bundled (`assets/fonts/OFL.txt`, `AUTHORS.txt`, `SOURCES.md`; duplicate under `app/assets/fonts/`); MODELS.md attributes `tessdata_best`/Tesseract/tesseract4android and Gemma 4 E2B (Apache-2.0 per HF cardData, `litert-community`); README lists PDF libs and explicitly flags Syncfusion commercial terms; model files are not bundled in APK and have size/SHA256; docs mention retaining attribution in an open-source/license screen.

**Gaps:**
- **Syncfusion:** `syncfusion_flutter_pdf: ^36.1.30` is a commercial-license dependency (used by `pdf_import_service.dart` and PDF path). No license file, entitlement, or written confirmation in repo; README/CHANGELOG/SECURITY all say "review before commercial use" — this is unresolved, not a licensing clearance. Decide: obtain license or replace (the PDF/report part uses `pdf`/`printing`; Syncfusion is used for import parsing per pubspec/docs).
- **No repo-level LICENSE / NOTICE / THIRD_PARTY_NOTICES / SBOM.** GitHub API license = null. No source license text for Tesseract/tessdata, `tesseract4android`, `flutter_tesseract_ocr` (MIT per MODELS), `litertlm_dart` (license not recorded), Dart/Flutter dependencies, Google Play/Android SDK, fonts. No in-app notices screen found (only a `license` field on model entries; no license UI).
- **Gemma:** Apache-2.0 claim comes from HF metadata; confirm model card/terms and include a copy of applicable terms; if upstream changes, verify; the manifest URL uses `resolve/main`, not the pinned `hf_revision`; `sha256_source` says not verified by full download; partial 390 MB evidence exists (`_work/ai-test`), runtime unverified.
- **No automated license/vulnerability audit:** Security workflow = gitleaks + dependency-review on PR only; no `npm audit`, `pip-audit`, OSV, `flutter pub outdated`, SBOM, or license allowlist. Dependabot removed. Third-party action versions are not pinned to SHAs (supply-chain exposure).
- **Model metadata drift:** 3 copies; app copy's Gemma `license_url` differs (HF README vs Apache URL + `model_card_url`); backend comment says keep in sync. Fix with a generated single source and a CI equality check; update `updated_at` for v2 if metadata changes.

---

## 11. v2 version bump plan (recommended)

**Choose one target now. Primary recommendation (given the release is called v2): app `2.0.0+3`, tag `v2.0.0`; backend plugin `1.2.0`; DB `1.2.0`; API `1` only if the OTP response stays backward compatible — otherwise backend/API `2.0.0`/`v2` and update the app/contract.**
If the team decides this is a minor release, use app `1.1.0+3` / tag `v1.1.0` and keep the same rules. Do not mix `v2` naming with a `1.1.0` tag. Build must be **3** (next after public build 2) regardless.

| Component / artifact | v2 target | Required sync |
|---|---|---|
| `app/pubspec.yaml` | `2.0.0+3` (or `1.1.0+3`) | `versionName`/`versionCode` derived; assert via `aapt2`/`bundletool` |
| Android `build.gradle.kts` | no hardcode; derives | verify toolchain (Flutter 3.50.2, JDK 17, build-tools 36.0.0, NDK 28.2.13676358) |
| Plugin header + config | `1.2.0` both | deploy/CI compare; header currently 1.2.0 WIP |
| DB version | `1.2.0`, separate migration map | `delivery_status` migration; fresh/upgrade/rollback tests |
| API version / contract | `1` + compatibility, or `2` + breaking change | Fix `delivery` shape; rewrite OTP docs; min API 30 |
| Docs | app 2.0.0/build 3, plugin 1.2.0, DB 1.2.0, tag v2.0.0 | README, CHANGELOG, RELEASE_NOTES_2.0.0, TEST_REPORT, RELEASE_VERIFICATION, INSTALL, API_CONTRACT, MODELS; add runbook/architecture/evidence docs |
| Update manifest | version `2.0.0`, build_number `3`, size/sha/parts from the CI artifact, tag `v2.0.0` | Generate only from built artifact; live & GitHub identical; `published_at` real |
| Model manifests | `schema_version:1` (unchanged unless models change), `updated_at` consistent; dedupe 3 copies; Gemma URL → `resolve/<hf_revision>/…` | One generated source; CI check |
| Release tag / assets | annotated `v2.0.0` on the exact green commit; assets names `azin-proforma-2.0.0-arm64.{apk,aab}`, checksums, `update.json` | No tag moves; protected tag; publish only via gated workflow |
| `.release-manifest.json` | generated, committed/post-release as agreed | Decide artifact vs source; v1 inconsistency (in main, not in tag) must not repeat |
| Tests / evidence | all versions updated; backend-test expects 1.2.0; new test IDs | 129+ updated suites; new OTP/auth tests; staging CI; evidence bundle |

**Step sequence:**
1. Freeze and review the WIP delta; split backend 1.2.0 and app changes into commits with tests (regression coverage); fix/decide `delivery` compatibility and API version. Update `scripts/backend-test.mjs` (1.2.0, new response shape) and any admin checks.
2. Bump app to `2.0.0+3` (or `1.1.0+3`) and backend/DB docs; remove version defaults from `publish-release.mjs`; ensure deploy compares header/config/DB; fix all hardcoded docs/examples; regenerate/dedupe model manifests; pin Gemma URL to `hf_revision`; update `min_android_api` to 30.
3. Replace DB upgrade path with versioned migration + rollback; write fresh-install and v1→v2 upgrade tests on a staging MySQL/MariaDB; run backup/restore/rollback drill (§7.3); define RPO/RTO.
4. Add missing docs (ARCHITECTURE, LOGGING, RELEASE_RUNBOOK, ROLLBACK, evidence template/requirements matrix); rewrite API_CONTRACT for OTP.
5. Commit -> **CI + Security must be green on that exact SHA**; run staging suites; record evidence with IDs/commit/env/command/expected/actual/logs; independent reviewer repeats.
6. Create annotated tag `v2.0.0` on that commit; protect `v*`; do not move it. Fix release workflow dispatch/tag bug and add dry-run; run dry-run (mode=dry-run) until green; verify no external writes; signer fingerprint = `EE5AE5…`; versionCode 3/versionName 2.0.0; artifact SHA recorded.
7. Publish via gated workflow (environment reviewer, publish job only, artifacts reused from dry-run, GitHub draft→verify→site→verify→publish); verify live manifest/parts/assets and `/app/update` for build 2→3 and 3→no update. Record run IDs/evidence.
8. Post-release: update README links/verification docs via a separate commit; do not rewrite the tag. Keep v1 assets and a rollback plan; if v2 update is bad, do not silently lower the manifest — publish a fixed higher build (4) or pull the offer and document manual rollback; same signing key required.

**Rollback plan for v2 must include:** previous `update.json` snapshot, previous APK/AAB retained, old plugin zip + DB backup retained, a documented manifest "pull/kill-switch" procedure, DB restore steps, same-signing-key manual reinstall instructions, Play Store rollback constraints, and measured RTO from the drill. The current "lower `latest.build_number`" advice in `BACKUP_RESTORE.md:60` does not downgrade clients already on a higher build; state that explicitly. Never move/delete `v2.0.0`; use a new tag/build for a fix.

---

## 12. What I verified, and what I did not

**Verified read-only:** local Git refs/trees/commit timestamps and tag object; tag-vs-main diffs; workflow/script/doc contents; GitHub runs/jobs/artifacts (IDs, conclusions, job logs for CI #10/#12); release metadata/assets/digests; tag ref/object; repo protection/environments/secret names (not values); live health, `update.json`, `/app/update` for version codes 0–3, `SHA256SUMS`, site-vs-GitHub manifest equality; local APK/AAB SHA-256, APK `aapt2` version/ABI/sdk metadata, `apksigner`/`keytool`/`jarsigner` signing checks; presence/format of logs and test outputs.

**Not done / limitations:** did not re-execute any tests; did not install APK or run emulator/device/upgrade; did not perform backup/restore or load tests (avoiding live data); did not trigger any workflow/release/deploy; did not download the 94 MB CI artifact zips (I used the SHA-256 lines printed in the CI job logs, which are authoritative for the built files); did not read secret values; did not access the WordPress DB directly. The worktree and live plugin version changed during the audit; values are a snapshot and should be rechecked after v2 commits. `test-final.log`/admin logs are outside version control and are accepted as recorded evidence, not independently reproduced.

---

### Key links
- Repo: https://github.com/nevermore021/ettehad-proforma — tag https://github.com/nevermore021/ettehad-proforma/tree/b663007d42bfbd134c655536638e0642502f8e4e — main `e97ea86`
- Release: https://github.com/nevermore021/ettehad-proforma/releases/tag/v1.0.0
- CI #10: https://github.com/nevermore021/ettehad-proforma/actions/runs/51583549855 ; CI #12: .../51585058722 ; Release #1: .../51578878413 ; CI #1: .../51578878165 ; CI #14: .../51605338121 ; OTP relay: .../51605338769
- Live manifest: https://mohsenfathiai.ir/wp-content/uploads/azin-proforma/update.json ; health: https://mohsenfathiai.ir/wp-json/azin/v1/health ; download page: https://mohsenfathiai.ir/wp-content/uploads/azin-proforma/download/index.html
