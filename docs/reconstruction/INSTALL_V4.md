# V4 install / upgrade notes (branch only — not yet deployed)

This page covers the next-version branch (`feature/v4-scan-reconstruction`,
app **4.0.0+5**, plugin **2.1.0**, DB **2.3.0**, API v2). Existing v3 install
instructions remain in [`docs/INSTALL.md`](../INSTALL.md). **Production was not
modified** by this work; installing/publishing requires the owner's approval.

## 1. Compatibility

- App package stays `ir.mohsenfathiai.azin_proforma`; same release signing
  certificate (SHA-256 `ee5ae5a9…f4f6`) so v3/v1 users can upgrade in place.
- Android: minSdk 30, targetSdk 36, arm64-v8a release ABI; no new permissions
  (the v4 build also drops the unused `READ_MEDIA_VIDEO`, `READ_MEDIA_AUDIO`
  and legacy `READ_EXTERNAL_STORAGE` permissions that open_filex had merged).
- Backend: plugin 2.1.0 adds **no DB migration**; DB stays 2.3.0. New settings
  have safe defaults. API version remains 2; existing endpoints are retained.
- Old v3 backends keep working with the v4 app for basic remote extraction,
  but model selection, gateway/verifier metadata and the multi-model routing
  require the 2.1.0 backend. The v4 app does not display fake v4 metadata when
  the backend does not return it.
- Old v3 apps can continue calling `/ai/extract` (old fields remain) and
  `/app/config` (old `enabled/provider/model` remain).

## 2. Backend (WordPress plugin 2.1.0)

Build the installable ZIP from committed plugin source (never deploy the
working tree directly):

```powershell
cd D:\myproject\ettehad-proforma
node scripts/deploy-backend.mjs --build-only
# -> backend/dist/azin-proforma-api.zip (plugin 2.1.0)
```

Install that ZIP on a **staging** WordPress 6.5+/PHP 8.1+ site and activate
`azin-proforma-api`. For production, follow the owner-approved release process
in `docs/INSTALL.md`; take a DB backup first even though no migration is
required. Do not run `deploy-backend.mjs` without `--build-only` unless you
intend to deploy.

### Recommended OpenCode Go settings (admin → هوش مصنوعی / AI)

| Setting | Value |
|---|---|
| Base URL | `https://opencode.ai/zen/go/v1` |
| API key | existing server-side OpenCode Go key (never in Flutter/logs) |
| Session header | existing stable value (`azin-proforma-v3` fallback) |
| Primary model | `deepseek-v4.1-flash` |
| Fallback models (CSV) | `glm-5.4,gemini-4-argon` |
| Verifier model | `gemini-4-argon` |
| Available models (CSV) | `deepseek-v4.1-flash,gemini-4-argon,glm-5.4,glm-5.3-flash,kimi-k3.2-flash,qwen3.8-max,minimax-m3` |
| Verify threshold | `0.85` |
| Max attempts | `4` |
| Max tokens | `12000` (default; Gemini/Kimi omit temperature, GLM/DeepSeek get `thinking: disabled`) |

When the base URL is an OpenCode host, empty stored fallback/verifier/allowlist
settings resolve to the defaults above; explicitly saving an empty list
disables that role. Custom OpenAI-compatible providers receive no OpenCode
model ids unless the admin enters them, and must be HTTPS (loopback HTTP is
allowed only for local development).

Model roles:
- **DeepSeek V4.1 Flash** — primary; fastest/best value in the synthetic
  benchmark.
- **GLM 5.4** — fast fallback; lower standalone accuracy, so it is verified by
  Gemini when verification is required.
- **Gemini 4 Argon** — strongest synthetic-invoice result, fallback and
  independent verifier; slow and relatively expensive, so used only for
  flagged/forced/fallback cases and user selection.
- **Others** — selectable for manual experiments; see `docs/ocr/V4_MODEL_COMPARISON.md`.

Cost/side effects: automatic verification can add one extra model call on
documents with review flags/warnings/IRR/fallback. Per-user rate limit is 20
extraction requests/hour; one request can involve up to `max_attempts` model
attempts plus one verifier call (bounded by the ~120 s budget). Monitor the
OpenCode allowance.

## 3. Flutter app (4.0.0+5)

```powershell
cd app
flutter pub get
flutter test --no-pub
flutter build apk --release --target-platform android-arm64
flutter build appbundle --release --target-platform android-arm64
```

Release signing requires the existing owner keystore/secrets; CI's Release
workflow refuses to build a debug-signed release. Local arm64 builds without
the keystore are **not** release artifacts. The branch build is produced via
the Release workflow with `workflow_dispatch` and an **empty tag input** (the
documented dry-run mode): it runs checks/tests, builds and signs APK/AAB,
verifies the certificate, and uploads artifacts **without** creating a tag,
GitHub Release or site manifest.

On the device, the scan sheet offers a model picker when the backend returns
an allowlist. The default is the server primary. Remote vision is the primary
path; a local OCR model is optional. Review shows original/processed images,
model/verification/warnings, editable rows, rescan/try-another-model,
history/compare and explicit issue confirmation for flagged rows.

## 4. Verification checklist before publishing

1. Full PHP suite: `php scripts/php-unit/run.php` → 447 PASS / 0 FAIL expected.
2. Full Flutter suite + analyze on the exact release commit (see `TEST_REPORT.md`
   for current counts).
3. Local WordPress API/panel E2E and the `V4 Scan E2E` emulator workflow
   (local WP + deterministic mock upstream; real app UI + real gateway). The
   mock upstream is used only for deterministic plumbing tests; real OpenCode
   calls are covered by `docs/reconstruction/LIVE_PROBE_REPORT.md`.
4. Run the production-prompt live probe on the final commit (bounded calls).
5. Install the new plugin on **staging**, configure the models, and run an
   end-to-end scan/issue/PDF test against staging. Production deployment and
   release publication remain explicit owner decisions.
6. Do not claim real-handwriting accuracy until the 1000-sample benchmark
   blocker is resolved (`DATASET_AND_SAMPLES_AUDIT.md`).

## 5. Rollback

- App: v3/v4 share the signing key; publishing an update is required for users
  to move between versions. Do not overwrite a published GitHub asset; use the
  guarded release workflow.
- Backend: restore the previous plugin ZIP from the owner's backup; settings
  keys added by v4 are harmless to v3 code. DB schema is unchanged, so no DB
  rollback is expected.
- No production changes were made by this branch; rollback applies only after
  a separately approved deployment.
