# Azin Proforma 4.4.0+9 / plugin 2.2.1 — Release candidate approval (V8)

Status: **candidate only — NOT published, tagged, deployed or approved.**
Production and v3.0.0 remain untouched. Adds a production-signed bootstrap
policy bundled with the app and makes the startup error path fail-closed in
release builds; mandatory-update delivery is still not complete.

Code commit: `e72843e`; docs evidence in a docs-only commit.

## Delivered

- `assets/update/bootstrap_manifest.json` signed by the production key
  (version 4.4.0/build 9, min_supported_build 8, optional, no download URL).
- Offline fallback order: valid cached signed server manifest → verified
  bundled signed policy → error. Invalid/tampered cache does **not** fall back
  to bootstrap. Bootstrap is re-verified with the pinned key on load.
- Release builds hide the startup-error "continue" action; debug/tests keep it.
- 23 manifest/gate/cache tests (11+6+6), including signed bootstrap asset
  verification and release-style error screen.

## Still open

Fresh install can only enforce the build-time policy until it first reaches
the server; no APK signing-certificate pre-check; no data backup/restore or
rollback; no mandatory/signed-manifest E2E or physical-device test; signing
secret not configured in GitHub Secrets; no WP-admin policy editing; rollout
ordering (plugin 2.2.1 + signed server manifest before app); AI/OCR/real-data
gaps from earlier rounds.

## Verification on `e72843e`

| Gate | Result |
|---|---|
| CI `52538703579` | **success** — Flutter analyze 0 errors (221 issues: 26 warnings/195 info), **721/721 tests**, backend lint, Android build |
| V4 Scan E2E `52538703485` | **success** — 15/15 assertion groups, 34/34 mock checks, plugin 2.2.1, PDF 588,167 bytes; artifact `18152401822` |
| Release dry-run `52538708534` | **success**, `DRY_RUN=true TAG=`, signer self-test 19/19; artifact `18152832376`; nothing published |

## Signed artifacts (verified locally)

| Artifact | Size (bytes) | SHA-256 | Cert SHA-256 |
|---|---:|---|---|
| `app-release.apk` | 76,256,240 | `fbce69238895df83e1e83fc112ad790ab867cf5054627e14efd38ecd4fc7d946` | `ee5ae5a9701ee68ebe74fd3fb6295ad7c3dc29504cb72bfd7ee633826d33f4f6` |
| `app-release.aab` | 60,420,413 | `8b4a1fdb9ff3deeefb204aa10456c4fa955e5c2788568463b0d9b41320f43449` | `ee5ae5a9701ee68ebe74fd3fb6295ad7c3dc29504cb72bfd7ee633826d33f4f6` |

`aapt2`: `ir.mohsenfathiai.azin_proforma`, versionName 4.4.0, versionCode 9,
arm64-v8a. Backend ZIP unchanged (2.2.1, SHA-256
`16c2293d6d4b0f686d00a001c3a2e1b7e596797877a40b4618e8c218b59ed425`).
No tag/release/site upload/deployment performed; owner approval required.
