# Azin Proforma 4.2.0+7 / plugin 2.2.1 — Release candidate approval (V6)

Status: **candidate only — NOT published, tagged, deployed or approved.**
Production `mohsenfathiai.ir` and the published `v3.0.0` release remain
untouched. This iteration makes substantial progress on mandatory updates but
**still does not complete the mandatory-update mission**. Remaining gaps are
listed in §2 and `docs/update/MANDATORY_UPDATE_V6_STATUS.md`.

Code/backend/tests commit: `7b5662d` on `feature/v4-scan-reconstruction`;
documentation evidence updates follow in a docs-only commit.

## 1. Scope delivered in this candidate

- App 4.2.0+7:
  - Ed25519 signed-manifest verification with the pinned production public
    key; release builds reject unsigned manifests by default; only the signed
    payload supplies offer/download/policy fields; partial/tampered/wrong-key/
    unsupported-algorithm envelopes are rejected.
  - Startup `UpdateGate` before MainShell: non-dismissible full-screen
    mandatory update screen, startup check, 30-minute periodic + resume
    checks, progress/percent/speed/error display, startup error screen with
    retry/continue, and a mandatory lock when the signed artifact is invalid.
  - Download speed display in the update sheet and gate.
  - 10 manifest/verifier tests (including a fixture signed by the production
    private key) and 5 gate widget tests.
- Backend 2.2.1: passes the signature envelope through `/app/update` unchanged;
  keeps mandatory/min_supported_build policy for old clients; rejects partial
  or unsupported envelopes; 10 standalone V5 update tests.
- Release tooling: `publish-release.mjs` signs the manifest only after final
  URLs/parts/size, checks the signing key matches the pinned public key, and
  fails closed without it. Release workflow exposes `update_type`,
  `minimum_supported_build`, `minimum_supported_version` inputs and runs the
  signer self-test. Dry-run remains key-free and publishes nothing.

## 2. Not delivered / not met

- No persisted signed manifest/policy on device: forced state is in-memory;
  cold start fully offline can use the startup-error "continue" path.
- No on-device APK signing-certificate pre-check, no data backup/restore and
  no rollback. (Android installer still enforces signature compatibility.)
- No separate APK encryption layer; security is HTTPS + signed manifest +
  SHA-256 + APK signature.
- No mandatory/signed-manifest emulator E2E or physical-device test. Existing
  E2E is debug-mode with a mocked unsigned test manifest.
- `AZIN_MANIFEST_SIGNING_KEY` is not configured in GitHub Secrets; a real site
  publish is intentionally fail-closed.
- No WP-admin UI to edit mandatory policy; changing policy requires re-signing
  and republishing the manifest with the release key.
- Rollout ordering: until plugin 2.2.1 + a signed manifest are live, a release
  4.2.0 app will reject the current unsigned production manifest and show the
  startup error/continue screen. Do not deploy the app ahead of the signed
  server manifest.
- AI/OCR/real-data gaps from 4.1.0 remain (cache/idempotency, direct-provider
  tests, OCR engine benchmarks, 1000 handwritten/200 photos/100 PDFs).

## 3. Verification evidence on `7b5662d`

| Gate | Result | Evidence |
|---|---|---|
| CI run `52525758773` | **success** — backend lint, Flutter analyze + **713/713 tests**, Android release build | job logs `_helpers/run-52525758773-job-*.log` |
| Flutter analyze | **0 errors**, 219 issues (26 warnings, 193 info) | CI log; local `_helpers/v5_analyze_update2.log` |
| PHP `run.php` / `ai_v5_run.php` / `update_v5_run.php` | **447/447**, **24/24**, **10/10** | local runs on the candidate; backend lint in CI |
| Signer self-test / key check | **19/19 PASS**; external key matches pinned public key | local and Release job log (`self-test: 19 passed, 0 failed`) |
| V4 scan E2E run `52525758826` | **success** — 15/15 assertion groups, 34/34 mock checks, plugin **2.2.1**, 2 history entries, PDF **588,135 bytes** | artifact `v4-scan-e2e-evidence` id `18147855245`, extracted `_helpers/v6-e2e` |
| Release dry-run run `52525757893` | **success**, `DRY_RUN=true TAG=`; signer self-test passed; missing signing secret produced the expected warning only (nothing published) | artifact `release-artifacts` id `18148285464`, extracted `_helpers/v6-release` |

## 4. Signed candidate artifacts (verified locally)

| Artifact | Size (bytes) | SHA-256 | Signing certificate SHA-256 |
|---|---:|---|---|
| `app-release.apk` | 76,255,323 | `69e9b5f5a33ff70693422a764858c61b1e4a55ce46b518007abb22ad6c6325da` | `ee5ae5a9701ee68ebe74fd3fb6295ad7c3dc29504cb72bfd7ee633826d33f4f6` |
| `app-release.aab` | 60,412,807 | `5c329da3b9da6571cdcca421af30937ea40c9676f850751f08f24163604d8bc4` | `ee5ae5a9701ee68ebe74fd3fb6295ad7c3dc29504cb72bfd7ee633826d33f4f6` |

- Local hashes match `SHA256SUMS.txt` and the workflow log.
- `apksigner` APK cert and `keytool` AAB cert both match the production
  certificate; `aapt2`: `ir.mohsenfathiai.azin_proforma`, `versionName=4.2.0`,
  `versionCode=7`, minSdk 30, target/compileSdk 36, `arm64-v8a`; permissions
  INTERNET, ACCESS_NETWORK_STATE, REQUEST_INSTALL_PACKAGES, READ_MEDIA_IMAGES.
- Backend ZIP: 300,364 bytes, 29 files, SHA-256
  `16c2293d6d4b0f686d00a001c3a2e1b7e596797877a40b4618e8c218b59ed425`,
  plugin 2.2.1.
- E2E artifact: 27,737,345 bytes, id `18147855245`.

## 5. Approval checklist

- [x] CI, E2E and Release dry-run succeeded on the exact candidate commit.
- [x] Download/extract `release-artifacts`; verify sizes, SHA-256 and signing
      certificate from the actual files.
- [ ] Decide whether this partial mandatory-update candidate is acceptable.
- [ ] Add `AZIN_MANIFEST_SIGNING_KEY` (Ed25519 PKCS#8 PEM) to GitHub Secrets
      and deploy plugin 2.2.1 + a signed manifest before any 4.2.0 release app.
- [ ] Explicit owner approval before any tag, GitHub release, site upload or
      production deployment.
- [ ] Complete offline policy persistence, APK cert pre-check, backup/rollback
      and mandatory E2E before claiming mandatory-update completion.
