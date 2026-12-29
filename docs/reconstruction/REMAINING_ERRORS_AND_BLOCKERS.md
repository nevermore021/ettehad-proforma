# Azin Proforma v4/v5/v6 — remaining errors, gaps and blockers

Status: working register for the reconstruction branch. Final acceptance and
exact evidence links are in `RELEASE_APPROVAL_V4.md`. Nothing in this file is
waived silently; a blocker is not a pass.

## 0. V6 iteration (4.2.0+7 / plugin 2.2.1) — mandatory update progress, still open

Implemented and unit/widget-tested on the candidate branch:

- App verifies Ed25519-signed update manifests with the pinned production key;
  release builds reject unsigned manifests by default, and only the signed
  payload supplies version/URL/hash/policy. 10 Dart tests pass, including a
  fixture signed by the real production private key and verified with the
  pinned public key (`docs/update/MANDATORY_UPDATE_V6_STATUS.md`).
- Startup `UpdateGate` before MainShell: non-dismissible full-screen mandatory
  gate, startup check, 30-minute periodic + resume checks, speed display,
  startup error screen, and mandatory invalid-artifact lock. 5 widget tests
  pass; existing updater/RootGate tests remain green.
- Backend 2.2.1 passes the signature envelope through unchanged and keeps
  mandatory/min_supported_build policy; 10 PHP V5 update tests + 447 legacy
  + 24 AI tests pass.
- `publish-release.mjs` signs the manifest only after URL/parts/size are final,
  verifies the signing key matches the pinned public key, and fails closed
  without a key. Release workflow exposes `update_type`,
  `minimum_supported_build`, `minimum_supported_version` inputs and runs the
  signer self-test. Dry-run does not require the key.

Still open (do not claim mandatory-update completion):

1. Forced state is only in memory. Cold start offline can use the startup-error
   "continue" path because no cached signed manifest is persisted; closing
   this requires persisting the last verified manifest/policy and defining a
   fail-closed offline policy.
2. No on-device APK signing-certificate pre-check (Android installer still
   enforces signature compatibility), no data backup/restore and no rollback.
3. No separate APK encryption layer (security is HTTPS + signed manifest +
   SHA-256 + APK signature).
4. No mandatory/signed-manifest E2E on an emulator or physical device; the
   existing E2E is debug-mode with a mocked, unsigned test manifest. Tests for
   release signature enforcement are unit/widget tests, not a release APK run.
5. `AZIN_MANIFEST_SIGNING_KEY` is not configured in GitHub Secrets; a real site
   publish is intentionally fail-closed. Changing policy from the WP admin
   panel is not implemented; policy changes require re-signing/re-publishing
   the manifest with the release key.
6. Rollout ordering matters: until plugin 2.2.1 and a signed manifest are live,
   a release 4.2.0 app will reject the currently unsigned production manifest
   and show the startup error/continue screen. Do not deploy the app ahead of
   the signed server manifest.
7. CI/E2E/release dry-run on commit `7b5662d` all succeeded (CI
   `52525758773`: 713/713; E2E `52525758826`: 15/15 + 34/34, plugin 2.2.1;
   Release dry-run `52525757893`: signed APK/AAB, no publish). Evidence:
   `RELEASE_APPROVAL_V6.md`. Open items 1–6 above are unchanged.

### V7 (4.3.0+8) — offline cache progress

The last verified signed manifest is now persisted and re-verified with the
pinned key on every load; a cached mandatory policy keeps the gate locked when
the server is unreachable, and tampered caches are rejected. 4 cache tests pass.
Still open: a fresh install that has never fetched a signed manifest online has
no cache (startup error "continue" remains), plus APK cert pre-check,
backup/rollback, mandatory E2E, signing secret, WP-admin policy editing, and
the AI/OCR/real-data gaps.

V7 (4.3.0+8, commit `4db90aa`) CI `52532578484` (717/717), E2E `52532578617`
(15/15, 34/34) and Release dry-run `52532583878` all succeeded. Offline cache
for previously seen signed manifests is now implemented; the fresh-install
offline case and the other open items remain. Evidence:
`RELEASE_APPROVAL_V7.md`.

V8 (4.4.0+9) adds a production-signed bootstrap policy bundled with the app
for fresh-install offline startup and hides the startup-error "continue"
action in release builds; cache/manifest/gate tests total 23. A fresh install
can only enforce the build-time policy until it first reaches the server, and
APK cert pre-check, backup/rollback, mandatory E2E, signing secret and WP-admin
policy editing remain open. Evidence will be recorded in `RELEASE_APPROVAL_V8.md`.

V8 (4.4.0+9, commit `e72843e`) CI `52538703579` (721/721), E2E `52538703485`
(15/15, 34/34) and Release dry-run `52538708534` all succeeded. Bundled signed
bootstrap policy and release fail-closed error screen are implemented; all
other open items remain. Evidence: `RELEASE_APPROVAL_V8.md`.

## 0.1 V5 iteration (4.1.0+6 / plugin 2.2.0) — historical, superseded by V6

This iteration adds `payment_terms`, client-side TIFF file input, live
model-discovery evidence, and admin-only connectivity test/model discovery +
aggregate health code in the plugin. It does **not** complete the mandatory-update
mission:

- Signed update manifest is implemented only as a standalone signer/contract
  (`scripts/update-manifest-sign.mjs`, 19/19 self-test) and is **not wired**
  into publish/CI or verified by the app.
- No startup-before-MainShell mandatory gate, server-side force policy,
  periodic/resume check, speed/time display, APK cert pre-check, data
  backup/restore or rollback. The attempted prototype broke 13 existing
  updater tests and was removed from the branch (archived externally under
  `_helpers/v5-update-wip`). `docs/update/MANDATORY_UPDATE_V5_STATUS.md`.
- AI: OpenCode `/models` live discovery passed (HTTP 200, 42 models, 1.1 s;
  2026-12-29T12:17Z); no direct-provider keys/Ollama were available, so
  direct OpenAI/Anthropic/Gemini/Qwen/DeepSeek/GLM connectivity was not
  tested. No request cache/idempotency, no native Anthropic adapter, and the
  new admin connect/health UI is unit-tested but not deployed/E2E-tested.
  Only the plugin settings admin can enter the key; per-user keys are not
  implemented. `docs/AI_CONNECTIVITY_V5.md`.
- OCR engines: PaddleOCR/Docling/MinerU/Surya/EasyOCR were evaluated from
  GitHub/PyPI metadata only (snapshot 2026-12-29T10:08Z); none installed or
  benchmarked. They are not compatible with the shared PHP host or bundled
  in the Android app. Tesseract remains optional. Real engine accuracy and
  speed on Persian invoices are unmeasured. `docs/OCR_ENGINE_EVALUATION_V5.md`.
- 4.1.0+6 is now built and verified on commit `3c9b411`: CI `52519460156`
  (698/698), E2E `52519460142` (15/15, 34/34) and Release dry-run
  `52519484610` (signed APK/AAB, no publish) all succeeded. These remain
  approval artifacts only; production/release stay untouched and explicit
  owner approval is required before any install/tag/publication.

## 1. Hard blockers (cannot be completed from this environment)

### B-1 — ≥1000 real handwritten invoice samples with independent ground truth: BLOCKED

Owner-provided handwritten invoices/archives found: **0**. Old benchmark images
found locally: **0/171**; the 135 old "real handwritten" references are public
handwritten notes/sentences/isolated digits, not invoices. No lawful public
corpus of 1000 real handwritten Persian invoices with field-level ground truth
was found. No samples were fabricated or downloaded into the benchmark.
Details, search paths, licences and the required intake/annotation protocol:
`docs/reconstruction/DATASET_AND_SAMPLES_AUDIT.md` and
`docs/ocr/evidence/v4-handwriting/README.md`.

Consequences:
- No real-handwriting accuracy number is claimed; the model benchmark is on
  synthetic clean images and only supports relative model selection.
- The target "≥99% extraction on readable fields" is **not demonstrated** on
  real handwriting. It is not reported as passed.
- To close B-1 the owner must provide ≥1000 real docs (plus held-out
  double-annotated ground truth), or authorize a lawful dataset acquisition and
  annotation budget.

### B-2 — Production deployment/release approval: NOT REQUESTED / NOT DONE

Production `mohsenfathiai.ir`, its plugin 2.0.0 settings/DB, the v3.0.0 release
and its assets were not modified. A new backend ZIP, APK and AAB are built on
the branch for approval; installing/deploying or publishing is an explicit
  owner decision. Until the new plugin (2.1.0 for the V4 artifacts / 2.2.0 for
  the V5 iteration) is installed, the v4 app can only
fall back to v3-compatible single-model extraction; it must not be described
as having the multi-model gateway in production.

## 2. Real-data verification limits

| Requirement | Actual state | Risk / next step |
|---|---|---|
| 1000 handwritten samples | **BLOCKED** (0 acquired) | B-1; obtain owner dataset or lawful corpus + independent GT |
| 200 lighting/quality photos | Not available; not run. Only synthetic/degraded adversarial images (rotation/blur/shadow/discount/injection) were tested | Build a consented real-photo set; measure per-condition accuracy; current claims only cover tested fixtures |
| 100 multipage/mixed PDF inputs | Not available. Generated/scanned PDF fixtures and generation scenarios are tested; sample-count requirement is not met | Collect real multipage/scanned PDFs, re-run the same harness |
| Real handwriting accuracy per field | Not measured | Do not quote synthetic scores as handwriting accuracy |
| Model benchmark prompt parity | V4 benchmark used the V3 benchmark prompt/schema on synthetic images, not the production Azin prompt. Live gateway probes with the production prompt are reported separately | Re-run the benchmark with the v4 production prompt on the acquired real set before publication |
| Multi-image request (original + processed in one model call) | App preserves both original and prepared images for review/history; the gateway sends one prepared image per request. Sending both images to one model call was not tested and is not claimed | Test models' multi-image handling; only then enable |

## 3. Functional gaps in the reconstruction

### G-1 — Advanced document-image preprocessing is partial
The app performs EXIF orientation, bounded resizing and JPEG preparation, and
keeps the untouched original. Fully automatic document-boundary detection,
perspective correction, table line/row detection, and dedicated denoise/shadow
removal are **not** implemented as local CV stages; those decisions are
delegated to the vision model. Any conservative luminance/resolution
adjustment is described in the scan-core report. Do not claim a 17-stage CV
pipeline.

### G-2 — Pause/resume and server-side queue
Cancel is cooperative between pages (no new pages after cancel; an in-flight
HTTP request may finish and is discarded, not shown as a complete document).
Pause/resume of an in-flight HTTP request is not supported. Processing history
is persisted on-device (with original/processed images, raw/normalized output,
model, attempts, errors, timing, user edits) so a new scan can be started from
the same inputs; a server-side job queue/recovery worker is not implemented.
There is no background resumable server job.

### G-3 — Duplicate AI request handling
The gateway has a per-user 20-request/hour limit and bounded attempt/verifier
calls, but no idempotency key/cache for two identical extraction requests; a
double tap/retry may consume two model calls. Invoice creation offline
double-save was fixed separately in the audit. If duplicate AI billing must be
prevented, add `Idempotency-Key` caching with an explicit rescan `force` flag.

### G-4 — Per-row discount/tax
Row-level `discount`/`tax` from the model are preserved in the normalized
result/history and always force review, but the finance engine applies only
document-level discount/tax/shipping. They are not silently added or dropped.
If row-level discounts/taxes become common, extend the draft/finance/PDF model
with invariants and tests.

### G-5 — Row bounding boxes
`bbox` is requested as optional normalized coordinates and validated by the
server; the UI highlights it only when present and explicitly says when no
region was returned. Bbox accuracy has not been benchmarked (models may omit
or approximate). No fake highlight is drawn. Region-only rescan/crop is not
implemented unless reported as implemented in the UI report.

### G-6 — Earlier audit findings still open
- Manifest cryptographic signing (High, updater audit): the update manifest is
  still authenticated only via HTTPS + SHA-256 + APK signature; no Ed25519/
  minisign pinned-key/anti-rollback scheme yet. Do not describe update delivery
  as cryptographically signed at the manifest layer.
- Invoice PDFs are still stored under public uploads (backend audit residual);
  a private-download/served route is needed.
- Auth-screen "report a problem" cannot submit because reports require auth
  while the client refuses without a token (flutter audit F-08).
- Rejected offline queue rows have no retry/discard UI (F-09).
- Notification refresh errors may be swallowed (F-10); `launchUrl` exceptions
  and plain-SharedPreferences caches after logout are documented risks.
- OTP fan-out is synchronous (backend audit residual).
These are not regressions introduced by v4; they remain release risks and are
listed in `docs/SECURITY.md` / audit workstreams.

### G-7 — Tesseract / local AI
Tesseract remains an optional offline fallback when remote AI is disabled or
fails; it is no longer the primary engine when remote vision is enabled and is
not required to scan images or image-only PDF pages in that mode. Local Gemma
AI remains optional. Their accuracy on real handwriting was not demonstrated.

### G-8 — UI scope
The reconstruction rebuilds the scan/review/history/model-selection surfaces
and adds the issue-review confirmation gate in the editor. It does not redesign
every non-scan screen (dashboard, catalog, settings, account, reports); those
remain the audited v3 screens. Screenshot/visual evidence is from flutter_tester
or emulator runs as recorded, not a claim about every device.

### G-9 — Handwriting-focused preprocessing/defaults
No handwriting-specific model or fine-tuning was performed. Model choice is
based on measured synthetic performance; real handwriting remains unmeasured.

## 4. Known limitations of the selected models (synthetic evidence only)

- DeepSeek V4.1 Flash: best value; 94.67% two-image synthetic mean, 6.1 s mean,
  grounding-safe on the invoice; one price-list unit-price error on synthetic
  price list. Kept as primary.
- Gemini 4 Argon: 100% on the single synthetic invoice, 0 ungrounded, but 32.4 s
  and high list/allowance cost; used as fallback/verifier (flagged documents
  only) and selectable by the user.
- GLM 5.4: fast fallback (9.6 s) but 83.09% mean and imperfect money fields;
  rejected as verifier, used only as fallback and verified by Gemini.
- Qwen3.8 Max, MiniMax M3, Kimi K3.2 Flash, GLM5.3 Flash: selectable but with
  measured latency/hallucination issues; not defaults. Qwen timeouts (180 s)
  and MiniMax truncation are real observed failure modes to respect.
- GPT-6 Luna / Grok 4.7 / Claude Haiku 5.5 were unavailable from this environment
  (403 region / 503 endpoint); their vision quality is unmeasured.
- Provider pricing/token/cost numbers are provider-reported, not invoices; usage
  limits and data governance for OpenCode Go remain the owner's responsibility.

## 5. Verification still to close before declaring production-ready
1. Obtain lawful real handwritten invoices with independent ground truth and
   run B-1; publish field/document accuracy and error analysis.
2. Install the new backend on a staging WordPress/MySQL instance; run the full
   API/panel/updater/security E2E and real model calls through that deployed
   endpoint (the live probe in this branch uses the real code/API with a local
   WordPress harness or direct gateway invocation, not a deployed production
   server).
3. Act on release approval: manifest signing, private PDF storage, auth-report
   flow, offline-queue UI and other security residuals; verify on a real arm64
   device in addition to the emulator.
4. Re-run the 15-20+ minute quiet full suites and record final counts from the
   exact release commit (not from a dirty/contended tree).
