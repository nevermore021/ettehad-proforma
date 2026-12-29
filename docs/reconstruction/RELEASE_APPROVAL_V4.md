# Azin Proforma V4.0.0 — release approval package (Release Candidate)

**Prepared:** 2026-12-29 (Asia/Tehran) · **Branch:** `feature/v4-scan-reconstruction`
**App:** 4.0.0+5 (versionCode 5) · **Plugin:** 2.1.0 · **API:** 2 · **DB:** 2.3.0 (no migration)
**Production/release touched:** **No.** `mohsenfathiai.ir` remains on plugin
2.0.0/API 2/DB 2.3.0 and the published `v3.0.0` release/assets are unchanged.

## 1. Decision requested

Owner approval is requested for the next step(s):
1. Review this package and the branch; approve installation of **plugin 2.1.0**
   on a **staging** WordPress/MySQL copy and configure the OpenCode Go model
   settings (see `INSTALL_V4.md`).
2. If staging verification succeeds, explicitly approve production deployment,
   release tag/publication and site update manifest for the next version.
3. Provide ≥1000 lawful, consented real handwritten invoice samples with
   independent ground truth to close the real-handwriting acceptance gate (or
   authorize acquisition/annotation). Until then, see §5.

No deploy/publish/tag was performed by this branch. The signed APK/AAB and
plugin ZIP are approval artifacts only.

## 2. Verdict

**CONDITIONAL PASS as a technical Release Candidate — NOT approved for
production release yet.**

Why conditional:
- Code build, automated suites, static analysis, real model probes, benchmark,
  signed APK/AAB, emulator scan E2E and PDF generation are evidenced on this
  branch (see §3–§4).
- The user's primary real-world acceptance gate — correct extraction on real
  handwritten invoices, including a ≥1000-sample benchmark — is **BLOCKED**:
  zero owner samples were provided/found and no lawful suitable grounded
  public dataset was available (`HANDWRITTEN_1000_REPORT.md`). Synthetic
  results must not be presented as real handwriting accuracy.
- Production has not been updated to plugin 2.1.0 or tested end-to-end on a
  staging deployment; the v4 app's full gateway features require the new
  plugin. The current production backend is version 2.0.0.
- Several pre-existing audit risks remain open (unsigned update manifest,
  public invoice PDFs, F-08/F-09, etc. — §5).

The honest statement is: **the reconstruction materially improves and verifies
the scan pipeline on the tested synthetic/degraded documents, but real
handwritten-invoice reliability remains unproven and the release is not yet
approved for production.**

## 3. Deliverables

### Code / docs (branch `feature/v4-scan-reconstruction`)
- Flutter app 4.0.0+5: vision-first image/PDF pipeline, multi-model client,
  model selection, rescan/compare, review/history UI, inline row edits,
  bbox overlay, issue confirmation gate, history persistence, PDF fixes.
- WordPress plugin 2.1.0 source and rebuilt
  [`backend/dist/azin-proforma-api.zip`](../../backend/dist/azin-proforma-api.zip):
  multi-model gateway, failover, verifier/consensus flags, new schema,
  model-aware payloads, admin/config/REST changes, 62 new PHP assertions.
- Documentation: `ARCHITECTURE_V4.md`, `GATEWAY_IMPLEMENTATION.md`,
  `LIVE_PROBE_REPORT.md`, `PDF_50_SCENARIOS.md`, `EMULATOR_SCAN_E2E.md`,
  `DATASET_AND_SAMPLES_AUDIT.md`, `HANDWRITTEN_1000_REPORT.md`,
  `REMAINING_ERRORS_AND_BLOCKERS.md`, `INSTALL_V4.md`, `API_CONTRACT.md` v4
  section, updated `TEST_REPORT.md`, `SECURITY.md`, `MODELS.md`,
  `RELEASE_VERIFICATION.md`, `CHANGELOG.md`, `RELEASE_NOTES_4.0.0.md`, audit
  index, model benchmark/report and evidence.

### Signed artifacts

From the successful Release **dry-run** run
[`52492373176`](https://github.com/nevermore021/ettehad-proforma/actions/runs/52492373176)
on commit `bbf1be6` (artifact `release-artifacts`, id `18133566817`).
**No tag/release/upload to the site was performed** (dry-run only).

| Artifact | SHA-256 | Size | Signing certificate |
|---|---|---:|---|
| `app-release.apk` | `471d355b6198cc17b3d2ba1e0fb6c94355eec496068c309d6c3477040f5da28a` | 76.1 MB (workflow log) | production cert `ee5ae5a9701ee68ebe74fd3fb6295ad7c3dc29504cb72bfd7ee633826d33f4f6` |
| `app-release.aab` | `02f07d707754a1932a603b9cb6811130637e16438067edb52e775018311c45f8` | 60.3 MB (workflow log) | production cert `ee5ae5a9701ee68ebe74fd3fb6295ad7c3dc29504cb72bfd7ee633826d33f4f6` |

Verification evidence in the release job log (`_helpers/run-52492373176-job-162393478661.log`):
`signature OK: APK signed by production certificate …` and the same for AAB,
followed by `sha256sum` output matching the table and `DRY_RUN=true TAG=`.
The APK/AAB were not published. The `release-artifacts` archive download
failed with a network reset in this environment; hashes above are from the
signed workflow log. Re-download before distributing:
`node _helpers/gh-artifact.mjs 18133566817 <out.zip>`.

## 4. Verification evidence

| Gate | Result | Evidence |
|---|---|---|
| PHP suite (incl. 62 new V4 assertions) | **447 PASS / 0 FAIL** | local final run; `evidence/local_php_unit_run.log`; CI `Backend lint` and release/PHP checks |
| Flutter full suite | **695/695 PASS**, analyze 0 errors | CI run `52480482742` (commit `034a3f0`); `flutter test` log `+695: All tests passed!`; `flutter analyze` 215 info/warnings, 0 error |
| Local scan core/import/history tests | **93/93 PASS** | `evidence/local_v4_core_tests.log` |
| Local scan/review/history UI tests | **38/38 PASS** | `evidence/local_v4_ui_tests.log` |
| PDF generation suite | **64/64 PASS** (53 scenarios + 11 other) | `evidence/local_v4_pdf_tests.log`, `PDF_50_SCENARIOS.md` |
| Model benchmark (synthetic, benchmark prompt) | 10 vision models attempted; 7 scored; 3 provider failures | `docs/ocr/evidence/v4-benchmark/REPORT.md`, `docs/ocr/V4_MODEL_COMPARISON.md` |
| Real production-prompt gateway probe | 5 runs, 9 upstream attempts, 7×200 / 2×400 (before fix); DeepSeek 4/4 rows in both docs; Gemini 42/42 on clean; verifier caught header misreads | `LIVE_PROBE_REPORT.md`, `docs/ocr/evidence/v4-live-gateway/` |
| CI (push on `bbf1be6`) | **success** | run [`52492307364`](https://github.com/nevermore021/ettehad-proforma/actions/runs/52492307364): backend lint, Flutter analyze+tests (695/695), Android build |
| Signed release dry-run (4.0.0+5) | **success, no publish** | run [`52492373176`](https://github.com/nevermore021/ettehad-proforma/actions/runs/52492373176); artifact `release-artifacts` id `18133566817`; APK/AAB hashes above |
| V4 scan emulator E2E (local WP/mock upstream) | **success, 15/15 groups, 34/34 mock checks** | run [`52492307307`](https://github.com/nevermore021/ettehad-proforma/actions/runs/52492307307); artifact `v4-scan-e2e-evidence` id `18131114902`; extracted at `_helpers/v4-e2e-final` (85 files, 38.5 MB); plugin 2.1.0; see `EMULATOR_SCAN_E2E.md` §8 |
| Security/secret check of evidence | key/session absent (0 hits) | byte check before commit; `SECURITY.md` V4 section |

Historical audit evidence (V3): `docs/final-audit/` and workstream reports.

## 5. Known blockers, limitations and open risks

Full register: [`REMAINING_ERRORS_AND_BLOCKERS.md`](REMAINING_ERRORS_AND_BLOCKERS.md)
and [`docs/SECURITY.md`](../SECURITY.md).

1. **BLOCKED — 1000 real handwritten invoices + real GT not available.**
   No owner ZIP/samples found; old 135 "real" references are notes/digits;
   no suitable grounded public invoice corpus. 0/1000 tested. Do not publish
   handwritten accuracy claims until this is resolved.
2. **Real-data coverage missing:** no 200 real lighting/quality photos and no
   100 real multi-page/mixed PDF inputs. Tests use synthetic and adversarially
   degraded documents.
3. **Not deployed/staging-tested:** v4 backend 2.1.0 not installed anywhere
   live; production remains 2.0.0. Full gateway/verifier/model-picker features
   are inactive until backend deployment.
4. **Real device arm64 + new independent penetration test** not performed
   (emulator x86_64 debug E2E + CI; no physical arm64 device).
5. **No local CV page-boundary/perspective/table-line/deskew/shadow stages.**
   App does EXIF orientation, bounded resize (vision JPEG 2048px/Q88) and
   keeps the original; those geometric decisions are delegated to the model.
6. **No server-side resumable queue/pause-resume:** cancel is cooperative
   between pages; history is local; in-flight HTTP pause/resume is not claimed.
   Duplicate AI request idempotency/caching is not implemented (rate limit
   and bounded attempts exist; invoice offline double-save was fixed).
7. **Per-row discount/tax** is extracted and forces review but is not applied
   to finance totals; IRR end-to-end issuance is still not supported (PDF
   labels an IRR snapshot correctly; backend issuance forces IRT).
8. **Bidi limitation:** ordinary mixed Latin/Persian product phrases render
   correctly (visually verified), but math-like mixed-direction expressions
   (e.g. `< 40°C`, percent/parenthesis order) follow Unicode bidi and can
   change visual order; content is retained and documented in
   `PDF_50_SCENARIOS.md`.
9. **Open audit risks:** unsigned update manifest (High), invoice PDFs in
   public uploads, auth-screen report cannot submit (F-08), rejected offline
   queue rows have no retry/discard UI (F-09), silent notification refresh,
   plain SharedPreferences caches.
10. **Model cost/latency/data governance:** Gemini verifier adds 32 s and
    roughly $0.08 list per flagged document; GLM fallback is weaker; verifier
    can be wrong (observed one wrong phone in degraded probe) and only flags
    review. OpenCode Go terms/data governance/allowance are the owner's
    responsibility.
11. **UI scope:** scan/review/history/issue-gate surfaces were rebuilt; other
    screens remain the audited V3 UI. No claim of full app redesign.

## 6. Owner approval checklist

- [ ] Provide/authorize real handwritten invoice data + independent GT
      (≥1000 documents; see dataset audit §6–§7) and re-run the real benchmark.
- [ ] Review and approve signed artifacts (§3) and their hashes/certificate.
- [ ] Approve staging deployment of plugin 2.1.0 + staging scan/issue/PDF E2E
      with real OpenCode models; verify cost/allowance.
- [ ] Decide on open High/Medium audit risks before public release (manifest
      signing, private PDF storage, F-08/F-09).
- [ ] Explicitly approve production deployment, tag/release and site manifest
      update (none done yet).

## 7. Rollback / safety

- No production or release assets were modified by this branch; no rollback
  is currently required. Approved future deployments should take a DB/file
  backup first, although V4 adds no DB migration (DB stays 2.3.0).
- The existing v3.0.0 release and assets remain intact; do not overwrite them.
  The v4 build uses the same signing key for upgrade compatibility.
- If a staging deployment is approved, keep the prior plugin ZIP for rollback;
  v4 settings keys are inert to v3 code.
