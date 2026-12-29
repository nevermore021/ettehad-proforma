# Azin Proforma 3.0.0 (build 4) — independent audit index

This index collects the independent audit work performed before the V4
reconstruction. The audit fixes are checkpointed on
`audit/v3.0.0-final` (commit `9e081cc`) and carried into
`feature/v4-scan-reconstruction`; they are **not** in the published v3.0.0
APK/AAB. Production was never modified.

## Verdict at audit close (v3.0.0 artifacts)

**CONDITIONAL PASS for the delivered v3.0.0 release, with one High open
release-integrity risk** — the update manifest is not cryptographically signed
(HTTPS + SHA-256 + APK signature only), plus several Medium open items (public
invoice-PDF uploads, auth-screen report impossible, rejected offline-queue rows
not manageable in UI). The delivered v3.0.0 APK/AAB do not contain the audit
fixes; they would need a new approved release.

The V4 reconstruction addresses the scan/AI/PDF/UI scope and adds fixes on a
new branch; its current status is in
[`../reconstruction/RELEASE_APPROVAL_V4.md`](../reconstruction/RELEASE_APPROVAL_V4.md).

## Workstream reports

| Workstream | Report | Key result |
|---|---|---|
| Backend/API/DB/security | [`workstreams/backend.md`](workstreams/backend.md) | PHP suite 385 PASS/0 FAIL at audit; fixes BE-01..BE-05 (invoice TOCTOU, revision cleanup, lab invariants, custom-size validation, manifest-part matching). Residual High: public PDF uploads, unsigned manifest, sync OTP fan-out. |
| AI/OCR/prompt injection | [`workstreams/ai_ocr.md`](workstreams/ai_ocr.md) | **7/7 prompt-injection calls blocked** (real OpenCode calls; values preserved, forbidden values never used); hardened prompt/framing, MIME sniffing, arithmetic/grounding/duplicate/currency checks. 52/52 standalone PHP audit assertions, 29 Flutter audit tests. |
| Flutter app | [`workstreams/flutter.md`](workstreams/flutter.md) | 7 fixed defects with failing→passing regression tests (F-01 offline duplicate save High; 401 session; cache metadata; date picker; version display; lead double-submit; test timeout/fixture). 12/12 new regression tests; baseline 453/453. Open F-08/F-09. |
| Updater/Android/release pipeline | [`workstreams/updater_android.md`](workstreams/updater_android.md) | Delivered APK/AAB hashes/signature/metadata verified; U-1..U-3 cancel/recovery fixes; over-permissions confirmed and removed on branch (delivered APK still has READ_MEDIA_VIDEO/AUDIO/legacy storage); release tag/asset/signing guards; S-1 manifest-signing High open. |

## Evidence

- `evidence/release_artifact_verification.txt` — delivered APK/AAB hashes,
  package/version/SDK/ABI/signature/certificate checks.
- `evidence/production_readonly_probe.json`, `production_db_inventory.json`,
  `production_api_latency.json`, `invalid_token_probe.json`,
  `production_headers_tls.txt` — read-only production probes.
- `evidence/baseline_git_and_release.txt` — branches/tags/commits/assets.

## Test/reproduction notes

- Baseline Flutter 453/453 passed on a quiet host; post-fix runs were affected
  by host contention (zero functional assertion failures; two timeout-prone
  files passed 58/58 when rerun cleanly). The final V4 full CI suite passes
  695/695 (run `52480482742`).
- The 75.7 MB update test fixture now matches the delivered v3 APK
  (75,730,155 / part2 18,058,475) and uses an 8-minute timeout; it does not
  weaken assertions.
- No customer data, secrets, real OTP requests, or Production writes were used
  by the audit. Live AI calls used the external OpenCode config at runtime;
  no secret was written to evidence.

## Open items carried into V4/release approval

1. **High:** manifest cryptographic signing (Ed25519/minisign + pinned pubkey +
   anti-rollback) not implemented.
2. **High/Medium:** invoice PDFs stored in public uploads; private authenticated
   delivery needed.
3. **Medium:** auth-screen report cannot submit (F-08); rejected offline-queue
   rows lack retry/discard UI (F-09); notification refresh swallows failures;
   plain SharedPreferences caches after logout; `launchUrl` exceptions.
4. **Medium:** real arm64 device verification and independent penetration test
   not performed.
5. **Process:** audit fixes and V4 backend 2.1.0 are uncommitted to
   production; owner approval is required before deployment/publication.
