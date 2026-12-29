# V5 Update Manifest — signing and mandatory-policy contract

Status: implementation contract for the mandatory-update + AI-connectivity
iteration on `feature/v4-scan-reconstruction` (app version will move to
4.1.0+6 or 5.0.0+6 when finalised; plugin stays 2.1.0 unless bumped).
Production/release remain untouched until owner approval.

## 1. Goals

- Every startup compares the installed build with a server manifest; checks
  also run periodically/resume.
- The manifest is cryptographically signed (Ed25519) and verified in the app
  before trusting version/download URL/SHA-256/notes.
- Mandatory policy can be changed server-side without republishing the app.
- Mandatory clients cannot enter the main app until their installed build
  satisfies the policy; download/validation/install errors keep them on the
  update gate with retry/recovery.
- Server unreachable or invalid signature never executes a file; the gate
  shows the connection/verification problem clearly.

## 2. Manifest signing (release tooling)

Production public key (raw Ed25519, 32 bytes, base64):
`o05fSw4lUa1/xwO3fIu3eVlSM7XXCYux4KiFTGg8kOc=`

Private key: **external**, `D:\myproject\_helpers\manifest-signing-key.pem`
(PKCS#8 PEM, never in git/repo/ZIP/APK). Test builds may override the pinned
public key with `--dart-define=AZIN_MANIFEST_PUBLIC_KEY=<base64 raw 32 bytes>`.

Release tooling (`scripts/update-manifest-sign.mjs`, used by
`scripts/publish-release.mjs`):
1. Build the flat manifest object (all published fields: version/version_code,
   latest_version, minimum_supported_version, min_supported_build, mandatory,
   release_date, published_at, release_notes, changelog, download_url /
   apk_download_url / apk_url, file_size / size / apk_size, sha256,
   apk_parts, platform/supported_platform, update_channel, update_type,
   download_enabled, release_url, …).
2. `signed_payload` = canonical JSON of that object:
   recursively sort object keys lexicographically, preserve array order,
   `JSON.stringify` with no whitespace, UTF-8. Exclude `signature`,
   `signature_algorithm`, `signed_payload` from the object being signed.
3. `signature` = base64(Ed25519 signature over UTF-8 bytes of signed_payload).
   Set `signature_algorithm = "ed25519"` and `signed_payload`.
4. The manifest written to `update.json` contains the signed fields plus
   `signature`, `signature_algorithm`, `signed_payload`.
5. If the signing key env/path is missing, publishing must fail loudly (never
   write an unsigned manifest as if signed). Dry-run/build-only modes must
   not require the key and must not write a release manifest.

## 3. Backend (`class-azin-update.php`) response

- New manifest fields are normalized into `latest` and passed through
  unchanged where needed for verification: `signature`,
  `signature_algorithm`, `signed_payload`; aliases `latest_version`,
  `download_url`, `file_size`, `platform`, `update_channel` are derived if
  absent. `update_channel` defaults to `stable`.
- `/app/update` accepts optional `channel=stable|beta` (default `stable`).
  An offer is made only when the client channel matches the manifest channel;
  stable clients never receive beta. (No channel ⇒ manifest channel must be
  stable or request treated as stable.)
- **Server-side policy without republishing the app:** new admin settings:
  - `update_force_mandatory` (bool, default false): force the currently
    offered signed update to be mandatory for all clients below latest.
  - `update_min_supported_build` (int, default 0; 0=use manifest): builds below
    this are forced to update even if the signed manifest says optional.
  - `update_channel` (`stable|beta`, default `stable`): channel the server
    advertises/filters on (optional; if manifest has a channel it wins unless
    admin explicitly sets? Keep simple: manifest channel default stable; API
    request channel must match manifest; admin channel controls default when
    manifest omits it).
  `/app/update` returns top-level `policy`:
  `{ "force_mandatory": bool, "min_supported_build": int, "min_supported_version": string (formatted x.y.z if >0) }`.
  Effective top-level `update_type` / `update_available` reflect policy; the
  signed `latest` fields themselves remain exactly the signed manifest values
  so signature verification is unaffected. The app computes:
  `forced = manifest.mandatory || build < manifest.min_supported_build || policy.force_mandatory || (policy.min_supported_build>0 && build < policy.min_supported_build)`.
  (A malicious server can only force a legitimately signed update; it cannot
  change its URL/hash/signature.)
- Also add a **manifest verification helper** on the server for diagnostics
  (`Azin_Update::verify_manifest_signature($manifest, $publicKey)`) using
  Ed25519; admin panel shows whether update.json signature is valid with the
  pinned public key. Server verification is diagnostic; the app independently
  verifies.
- Admin update section: show signed-status/signature algorithm, channel,
  policy settings, current manifest summary, last check data; add fields with
  sanitization and persistence. No secret material in admin/public output.
- Keep backward compatibility for fields/API v3 consumers. Manifest signature
  fields are additive. Old `update.json` without signature must be reported
  as unsigned in admin; the new app refuses to trust it.

## 4. App (`UpdateService` / update gate)

- Pin `AZIN_MANIFEST_PUBLIC_KEY` default = production key above
  (`String.fromEnvironment`), test override allowed.
- Parse `latest` signature fields; compute canonical JSON from the signed
  payload? The app should **verify `signature` over the exact UTF-8
  `signed_payload` string** and then parse `signed_payload` and compare the
  security-critical fields (version, version_code, sha256, size, URLs/parts,
  mandatory, min build, channel, notes) to `latest`; reject any mismatch,
  missing signature/algorithm/public key, invalid base64 or invalid signature.
  Always use the verified parsed values for offers/downloads.
  (The exact byte string is signed; no JSON re-serialization in app.)
- Anti-rollback: persist the highest verified `version_code` previously seen
  for the channel (secure/local prefs); reject an offer whose version_code is
  lower than that. Signed manifest with equal/lower than installed is not an
  offer.
- `check()` sends `channel=stable` (current app channel; beta optional
  build-time/config later) and reads top-level `policy`. Merge policy into
  forced logic as in §3. Expose signature verification failure as a safe
  `UpdateException`; never silently fall back to an unsigned manifest.
- Startup gate: before showing MainShell, check on **every cold start** (and
  when returning to foreground; periodic timer while running) even before/
  independent of login. If the server is unreachable or the manifest is
  invalid/unsigned, show a full-screen gate with clear Persian status and
  Retry; do not execute any file. If the cached last verified state was
  mandatory (build below latest/min), remain blocked while offline/invalid.
  MainShell is only shown when no mandatory update applies.
- Mandatory full-screen gate (not a dismissible bottom sheet): no close/back/
  swipe dismissal, no navigation to main; shows current/latest version, date,
  changelog/release notes, size; Download/Install progress with percent,
  transferred bytes/total, **speed**, verify/install status; cancel/retry;
  error messages; Retry check on connection errors. After the user installs
  the new APK, Android restarts the new version; its startup check passes
  because the installed build is now current. The old process cannot observe
  installation success; do not fake it — it stays blocked/retry until the new
  version starts. Optional updates may be dismissed and used as before.
- Download speed: maintain a moving/observed B/s in `UpdateUiState`
  (`bytesPerSecond` or equivalent), displayed as KB/s or MB/s; progress uses
  actual bytes. Continue verifying size/SHA-256, magic bytes, HTTPS-only,
  Range resume, cancel epochs and readyPath invalidation from the audit.
- APK digital signature: verify the downloaded APK signer certificate before
  install (expected production cert SHA-256 pinned constant for release
  builds; test override for test builds). Add a native/Android verifier
  (MethodChannel using PackageManager.getPackageArchiveInfo with
  GET_SIGNING_CERTIFICATES, or embedded verified logic) that runs before
  opening the installer; refuse mismatching/debug-signed files. If Android
  API/implementation cannot reliably read the archive cert, use a safe
  platform check and document it; never claim it passed without a test.
  The existing installer signature-compatibility check remains a second
  layer.
- Data safety / rollback:
  - Update installation is atomic at the OS level: old app remains until the
    new APK is validated by Android; a failed download/install never replaces
    the healthy old version. Keep partially downloaded `.part` for resume and
    the verified APK for retry.
  - Before handing an APK to the installer, create an app-data backup snapshot
    of SharedPreferences (non-secret caches/settings) and the scan-history
    directory (images + JSON) in app-private storage with a version marker.
    On first successful start after an upgrade, verify/restore if the data
    snapshot indicates missing data (never overwrite newer data blindly) and
    record update success/failure telemetry locally (and optionally send a
    non-sensitive update event to server if endpoint exists; otherwise local).
  - Whole-app binary downgrade to a lower versionCode is not supported by
    standard Android Package Installer; do not claim automatic binary
    rollback. Provide an honest rollback path: (a) old app unaffected on
    failed/incomplete update; (b) data backup/restore; (c) keep the previous
    healthy APK and documented owner-side rollback build with a higher
    versionCode; (d) if an update installs but is unusable, recovery steps in
    docs. (If a safe supported rollback mechanism exists on target Android,
    implement and test it; otherwise mark as BLOCKED with evidence.)
- Update result telemetry: record last check time/status, last download/
  install attempt/result, verified version in local storage; show on update
  screen/admin diagnostics.

## 5. E2E / tests required

- Backend unit tests (standalone `scripts/php-unit/update_v5_run.php`):
  signed manifest normalization/passthrough, policy override forcing mandatory
  without changing signed fields, channel filtering, min build override,
  malformed/missing signature handling, admin sanitization, no secrets in
  responses, existing contract tests still pass via `run.php`.
- App tests: signature verify (valid/tampered/wrong key/missing payload/
  field mismatch), anti-rollback, policy forced, startup gate mandatory blocks
  MainShell, optional dismiss works, offline mandatory remains blocked,
  invalid signature blocks with clear status, progress/speed, cancel/resume,
  apk signature verifier (mock/native), data backup restore, repeated check
  timer/resume.
- Emulator E2E: update server + signed manifest + test public key; install
  build N (test build), serve mandatory build N+1 (test-signed), verify app
  blocks main, downloads, SHA/signature validates, installer flow (if
  automatable) and data persistence; negative tests bad hash/bad signature/
  optional path. Use ephemeral local WP, no production, no real secrets.
- Zero-regression: existing 695 Flutter + 447 PHP tests must still pass
  (counts will grow); all failed tests documented honestly.

## 6. AI connectivity / extraction (parallel, same iteration)

- Backend adds admin connection/discovery/health endpoints and duplicate-
  request cache; Flutter adds payment_terms/TIFF/etc. See
  `docs/AI_CONNECTIVITY_V5.md` for the detailed report/spec (backend) and
  `OCR_ENGINE_EVALUATION_V5.md` (research).
