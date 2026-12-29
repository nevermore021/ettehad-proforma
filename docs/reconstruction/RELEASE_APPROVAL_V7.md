# Azin Proforma 4.3.0+8 / plugin 2.2.1 — Release candidate approval (V7)

Status: **candidate only — NOT published, tagged, deployed or approved.**
Production and v3.0.0 remain untouched. Adds persisted/re-verified signed
manifest policy for offline mandatory enforcement; still not complete
mandatory-update delivery.

Code commit: `4db90aa` on `feature/v4-scan-reconstruction`; docs evidence
follows in a docs-only commit.

## Delivered

- `SharedPreferencesUpdateManifestStore` persists the last verified signed
  envelope; `UpdateService.check()` falls back to it **only** on network/HTTP
  (`ApiException`), re-verifying with the pinned key. A cached mandatory
  policy returns `fromCache=true, forced=true`, keeping `UpdateGate` locked
  offline; gate shows the offline cached-policy notice.
- Tampered cached payload is rejected (original network error surfaces).
  Reachable unsigned debug manifest or `latest=null` clears the signed cache.
- 4 new cache tests (`v5_update_offline_cache_test.dart`); 19 total
  manifest/gate/cache tests; 717/717 full Flutter suite.

## Still open

Fresh install that never fetched a signed manifest online has no cache and
still sees the startup-error "continue" path; APK signing-certificate
pre-check; data backup/restore and rollback; mandatory/signed-manifest E2E or
physical device; signing secret in GitHub Secrets; WP-admin policy editing;
rollout ordering (plugin 2.2.1 + signed manifest before 4.3.0 app); AI/OCR/
real-data gaps from earlier rounds.

## Verification on `4db90aa`

| Gate | Result |
|---|---|
| CI `52532578484` | **success** — backend lint, Flutter analyze 0 errors (220 issues: 26 warnings/194 info), **717/717 tests**, Android build |
| V4 Scan E2E `52532578617` | **success** — 15/15 assertion groups, 34/34 mock checks, plugin 2.2.1, PDF 588,100 bytes; artifact `18150516025` |
| Release dry-run `52532583878` | **success**, `DRY_RUN=true TAG=`, signer self-test 19/19; nothing published; artifact `18150696326` |
| PHP | `run.php` 447/447, `ai_v5_run.php` 24/24, `update_v5_run.php` 10/10 (unchanged from V6) |

## Signed artifacts (verified locally)

| Artifact | Size (bytes) | SHA-256 | Cert SHA-256 |
|---|---:|---|---|
| `app-release.apk` | 76,255,323 | `7d4ac49b45b8eb6cfa1b04cc4d88333da80f234d13e55fb411889e2086ab229c` | `ee5ae5a9701ee68ebe74fd3fb6295ad7c3dc29504cb72bfd7ee633826d33f4f6` |
| `app-release.aab` | 60,417,604 | `956e2d639ae29f9761e5f0b44257f3e829c6e952301389dc37c63fdec4f36984` | `ee5ae5a9701ee68ebe74fd3fb6295ad7c3dc29504cb72bfd7ee633826d33f4f6` |

`aapt2`: `ir.mohsenfathiai.azin_proforma`, versionName 4.3.0, versionCode 8,
arm64-v8a. Backend ZIP unchanged from V6 (2.2.1, SHA-256
`16c2293d6d4b0f686d00a001c3a2e1b7e596797877a40b4618e8c218b59ed425`).
No tag/release/site upload/deployment performed; owner approval required.
