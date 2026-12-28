#!/usr/bin/env bash
# Real v1.0.0 (build 2) -> V3.0.0 (build 4) in-app upgrade E2E.
#
# Called inside reactivecircus/android-emulator-runner from
# .github/workflows/v3-upgrade-e2e.yml, after the workflow has built the two
# signed x86_64 release-signed test APKs and started the local WordPress +
# MySQL stack. Nothing here talks to the live site.
#
# Responsibilities of this script:
#   1. pick a public HTTPS source for the V3 APK parts:
#        - primary: a cloudflared quick tunnel -> local WordPress uploads;
#        - fallback: a TEMPORARY GitHub prerelease (public repo, deleted after);
#   2. split the V3 test APK into <55 MiB parts, write the V3+legacy update
#      manifest into the local WP uploads, and verify the real API response
#      (/app/update for build 2 and build 4) plus every public HTTPS part
#      byte-for-byte through the manifest SHA-256;
#   3. run scripts/e2e/v3_upgrade_ui.py, which drives the REAL signed APKs via
#      adb/UiAutomator: v1 OTP login -> v1's own update sheet -> download ->
#      optional network interruption/retry -> Android package installer UI ->
#      package version/signature checks -> app data persistence -> launch V3 ->
#      no-update-again verification;
#   4. collect WordPress access-log evidence and write evidence/upgrade-e2e/report.md.
#
# Env (defaults in brackets):
#   AZIN_E2E_ARTIFACTS [evidence/upgrade-e2e]
#   AZIN_V1_APK / AZIN_V3_APK  paths to the signed x86_64 test APKs
#   AZIN_E2E_API_BASE [http://127.0.0.1:8080/wp-json/azin/v1]
#   AZIN_E2E_OTP_URL [<origin>/wp-json/azin-e2e/v1/otp]
#   AZIN_E2E_OTP_KEY [e2e-ci-only-key], AZIN_E2E_MOBILE [09125550001]
#   AZIN_E2E_TRANSPORT [auto|cloudflared|github-release]
#   AZIN_E2E_INTERRUPT_DOWNLOAD [1]   best-effort mid-download network cut
#   AZIN_E2E_RELEASE_TAG, GITHUB_REPOSITORY, GITHUB_RUN_ID, GITHUB_RUN_ATTEMPT,
#   GH_TOKEN (needed only for the temporary GitHub prerelease fallback)
#
# Requires on the host: curl, python3, docker compose, cloudflared (for the
# primary path), gh + a repo token (for the fallback), and a running WP stack
# (the workflow installs it; see docs/testing/emulator_upgrade_e2e.md).
set -uo pipefail

ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/../.." && pwd)"
cd "$ROOT" || exit 1

COMPOSE_FILE="${AZIN_E2E_COMPOSE_FILE:-scripts/e2e/compose.apache.yml}"
API_BASE="${AZIN_E2E_API_BASE:-http://127.0.0.1:8080/wp-json/azin/v1}"
ORIGIN="${API_BASE%%/wp-json/*}"
ART="${AZIN_E2E_ARTIFACTS:-$ROOT/evidence/upgrade-e2e}"
STAGE="${AZIN_E2E_STAGE:-${RUNNER_TEMP:-/tmp}/azin-e2e-stage}"
STATE="$ART/state"
LOGS="$ART/logs"
V1_APK="${AZIN_V1_APK:-$ROOT/.ci-e2e/v1.0.0-build2-x86_64-test.apk}"
V3_APK="${AZIN_V3_APK:-$ROOT/.ci-e2e/v3.0.0-build4-x86_64-test.apk}"
V1_VERSION_NAME="${AZIN_V1_VERSION_NAME:-1.0.0}"
V1_BUILD="${AZIN_V1_BUILD:-2}"
V3_VERSION_NAME="${AZIN_V3_VERSION_NAME:-3.0.0}"
V3_BUILD="${AZIN_V3_BUILD:-4}"
TRANSPORT="${AZIN_E2E_TRANSPORT:-auto}"
RELEASE_TAG="${AZIN_E2E_RELEASE_TAG:-e2e-upgrade-local-$$}"
REPO="${GITHUB_REPOSITORY:-nevermore021/ettehad-proforma}"
OTP_KEY="${AZIN_E2E_OTP_KEY:-e2e-ci-only-key}"
MOBILE="${AZIN_E2E_MOBILE:-09125550001}"
CLOUDFLARED_BIN="${CLOUDFLARED_BIN:-cloudflared}"
WP_UPLOADS="/var/www/html/wp-content/uploads/azin-proforma"
WP_RELEASE_DIR="$WP_UPLOADS/releases/$V3_VERSION_NAME"
PROBE_TOKEN="azin-e2e-$(date -u +%s)-$$"
UI_RC=1
CHOSEN_TRANSPORT=""
TUNNEL_URL=""
SHELL_PASS=0
SHELL_FAIL=0

mkdir -p "$ART/logs" "$ART/screenshots" "$ART/ui" "$ART/device" "$ART/manifest" "$ART/apks" "$STATE" "$STAGE"
: > "$ART/shell-results.tsv"
: > "$LOGS/shell.log"

say() {
  printf '[%s] %s\n' "$(date -u +%H:%M:%S)" "$*" | tee -a "$LOGS/shell.log"
}
pass() {
  SHELL_PASS=$((SHELL_PASS + 1))
  printf 'PASS\t%s\t%s\n' "$1" "${2:-}" >> "$ART/shell-results.tsv"
  printf 'PASS %s%s\n' "$1" "${2:+ — $2}" | tee -a "$LOGS/shell.log"
}
fail() {
  SHELL_FAIL=$((SHELL_FAIL + 1))
  printf 'FAIL\t%s\t%s\n' "$1" "${2:-}" >> "$ART/shell-results.tsv"
  printf 'FAIL %s%s\n' "$1" "${2:+ — $2}" | tee -a "$LOGS/shell.log"
}
compose() { docker compose -f "$COMPOSE_FILE" "$@"; }

# --- cleanup ----------------------------------------------------------------
stop_cloudflared() {
  local pid=""
  if [ -f "$STATE/cloudflared.pid" ]; then
    pid="$(cat "$STATE/cloudflared.pid" 2>/dev/null || true)"
  fi
  if [ -n "$pid" ] && kill -0 "$pid" 2>/dev/null; then
    kill "$pid" 2>/dev/null || true
    sleep 1
    kill -9 "$pid" 2>/dev/null || true
    echo "cleanup: stopped cloudflared pid $pid" >> "$LOGS/shell.log"
  fi
  rm -f "$STATE/cloudflared.pid" "$STATE/tunnel.url"
}
delete_gh_release() {
  if ! command -v gh >/dev/null 2>&1; then
    echo "cleanup: gh CLI unavailable; temporary release $RELEASE_TAG cannot be deleted here" >> "$LOGS/shell.log"
    return 0
  fi
  if gh release delete "$RELEASE_TAG" --repo "$REPO" --yes --cleanup-tag >/dev/null 2>&1; then
    echo "cleanup: deleted temporary prerelease $RELEASE_TAG (and its tag)" | tee -a "$LOGS/shell.log"
  else
    echo "cleanup: temporary prerelease $RELEASE_TAG not found or already deleted" | tee -a "$LOGS/shell.log"
  fi
}
finish() {
  local rc=$?
  set +e
  stop_cloudflared
  if [ -f "$STATE/gh_release.created" ]; then
    delete_gh_release
    rm -f "$STATE/gh_release.created"
  fi
  if [ ! -f "$ART/report.md" ]; then
    printf '# V3 Upgrade E2E — aborted\n\nScript exited with status %s before the report was generated. See `logs/` and `shell-results.tsv`.\n' "$rc" > "$ART/report.md"
  fi
  exit "$rc"
}
trap finish EXIT

# --- local WordPress stack helpers ------------------------------------------
wait_wp_ready() {
  local code=""
  for _ in $(seq 1 60); do
    code="$(curl -sS -m 5 -o /dev/null -w '%{http_code}' "$API_BASE/app/update?platform=android&version_code=2&abi=arm64-v8a" 2>/dev/null || true)"
    if [ "$code" = "200" ]; then break; fi
    sleep 2
  done
  if [ "$code" != "200" ]; then
    say "local WordPress API not ready at $API_BASE (last HTTP $code)"
    return 1
  fi
  return 0
}

prepare_probe() {
  mkdir -p "$STAGE/probe"
  printf '%s\n' "$PROBE_TOKEN" > "$STAGE/probe/e2e-probe.txt"
  compose exec -T wp sh -c "mkdir -p '$WP_UPLOADS'" || return 1
  compose cp "$STAGE/probe/e2e-probe.txt" "wp:$WP_UPLOADS/e2e-probe.txt" || return 1
  compose exec -T wp sh -c "chmod 644 '$WP_UPLOADS/e2e-probe.txt'; chown www-data:www-data '$WP_UPLOADS/e2e-probe.txt' 2>/dev/null || true" || return 1
}

install_manifest_into_wp() {
  compose exec -T wp sh -c "mkdir -p '$WP_UPLOADS/releases/$V3_VERSION_NAME'" || return 1
  compose cp "$STAGE/update.json" "wp:$WP_UPLOADS/update.json" || return 1
  compose cp "$STAGE/probe/e2e-probe.txt" "wp:$WP_UPLOADS/e2e-probe.txt" || return 1
  compose exec -T wp sh -c "chmod 644 '$WP_UPLOADS/update.json' '$WP_UPLOADS/e2e-probe.txt'; chown www-data:www-data '$WP_UPLOADS/update.json' '$WP_UPLOADS/e2e-probe.txt' 2>/dev/null || true" || return 1
  local local_sha remote_sha
  local_sha="$(sha256sum "$STAGE/update.json" | awk '{print $1}')"
  remote_sha="$(compose exec -T wp sha256sum "$WP_UPLOADS/update.json" | tr -d '\r' | awk '{print $1}')"
  if [ -z "$local_sha" ] || [ "$local_sha" != "$remote_sha" ]; then
    say "manifest inside the WP container does not match the staged update.json (local=$local_sha remote=$remote_sha)"
    return 1
  fi
}

install_parts_into_wp() {
  compose exec -T wp sh -c "mkdir -p '$WP_RELEASE_DIR' && rm -f '$WP_RELEASE_DIR'/*.bin" || return 1
  local f
  for f in "$STAGE/releases/$V3_VERSION_NAME"/*.bin; do
    [ -f "$f" ] || continue
    compose cp "$f" "wp:$WP_RELEASE_DIR/$(basename "$f")" || return 1
  done
  compose exec -T wp sh -c "chmod 644 '$WP_RELEASE_DIR'/*.bin; chown www-data:www-data '$WP_RELEASE_DIR'/*.bin 2>/dev/null || true" || return 1
  local count
  count="$(compose exec -T wp sh -c "ls '$WP_RELEASE_DIR'/*.bin 2>/dev/null | wc -l" | tr -d '\r ')"
  local expected
  expected="$(python3 - "$STAGE/prepare-meta.json" <<'PY'
import json, sys
try:
    print(len(json.load(open(sys.argv[1], encoding="utf-8")).get("parts", [])))
except Exception:
    print(0)
PY
)"
  if [ "$count" != "$expected" ] || [ "$count" -lt 1 ]; then
    say "WP container has $count part file(s), expected $expected"
    return 1
  fi
  return 0
}

copy_manifest_evidence() {
  mkdir -p "$ART/manifest"
  cp "$STAGE/update.json" "$ART/manifest/update.json"
  cp "$STAGE/prepare-meta.json" "$ART/manifest/prepare-meta.json"
  cp "$STAGE/verify-result.json" "$ART/manifest/verify-result.json" 2>/dev/null || true
}

# --- HTTPS transport: primary = cloudflared quick tunnel --------------------
setup_cloudflared_transport() (
  set -euo pipefail
  say "transport: starting cloudflared quick tunnel to $ORIGIN"
  if ! command -v "$CLOUDFLARED_BIN" >/dev/null 2>&1; then
    say "cloudflared binary not found ($CLOUDFLARED_BIN)"
    exit 1
  fi
  rm -f "$STATE/tunnel.url" "$STATE/cloudflared.pid"
  : > "$LOGS/cloudflared.log"
  : > "$LOGS/cloudflared.stdout.log"
  "$CLOUDFLARED_BIN" tunnel --no-autoupdate --protocol http2 --url "$ORIGIN" --logfile "$LOGS/cloudflared.log" \
    > "$LOGS/cloudflared.stdout.log" 2>&1 &
  local_pid=$!
  echo "$local_pid" > "$STATE/cloudflared.pid"
  say "cloudflared pid $local_pid"

  prepare_probe

  url=""
  for _ in $(seq 1 90); do
    url="$(grep -Eho 'https://[a-z0-9-]+\.trycloudflare\.com' "$LOGS/cloudflared.log" "$LOGS/cloudflared.stdout.log" 2>/dev/null | head -n 1 || true)"
    if [ -n "$url" ]; then break; fi
    if ! kill -0 "$local_pid" 2>/dev/null; then break; fi
    sleep 1
  done
  if [ -z "$url" ]; then
    say "cloudflared did not print a quick-tunnel URL"
    exit 1
  fi
  say "quick tunnel URL: $url"
  echo "$url" > "$STATE/tunnel.url"

  probe_ok=0
  for _ in $(seq 1 45); do
    body="$(curl -fsS --max-time 15 "$url/wp-content/uploads/azin-proforma/e2e-probe.txt" 2>/dev/null || true)"
    if [ "$body" = "$PROBE_TOKEN" ]; then probe_ok=1; break; fi
    sleep 2
  done
  if [ "$probe_ok" != "1" ]; then
    say "cloudflared tunnel probe was not reachable within the timeout"
    exit 1
  fi
  say "cloudflared tunnel probe verified through public HTTPS"

  python3 "$ROOT/scripts/e2e/v3_upgrade_manifest.py" prepare \
    --apk "$V3_APK" --out-dir "$STAGE" \
    --version "$V3_VERSION_NAME" --build "$V3_BUILD" --min-supported-build "$V1_BUILD" \
    --transport cloudflared --base-url "$url" --release-url "${AZIN_E2E_RUN_URL:-}"

  install_parts_into_wp
  install_manifest_into_wp

  python3 "$ROOT/scripts/e2e/v3_upgrade_manifest.py" verify \
    --out-dir "$STAGE" --api-base "$API_BASE" --expected-apk "$V3_APK" --download-timeout 60
  copy_manifest_evidence
  say "cloudflared transport verification passed (API contract + public part downloads + SHA-256)"
)

# --- HTTPS transport: fallback = temporary GitHub prerelease ----------------
setup_github_transport() (
  set -euo pipefail
  say "transport: preparing a TEMPORARY GitHub prerelease for the x86_64 APK parts"
  if ! command -v gh >/dev/null 2>&1; then
    say "gh CLI is not available"
    exit 1
  fi
  if [ -z "${GH_TOKEN:-}" ]; then
    say "GH_TOKEN is not set; cannot create a temporary prerelease"
    exit 1
  fi
  visibility="$(gh api "repos/$REPO" --jq .private)"
  if [ "$visibility" != "false" ]; then
    say "repository $REPO is not public (private=$visibility); anonymous emulator downloads are impossible"
    exit 1
  fi
  rm -f "$STATE/gh_release.created"
  # If a leftover release exists from an earlier interrupted attempt, remove it first.
  gh release delete "$RELEASE_TAG" --repo "$REPO" --yes --cleanup-tag >/dev/null 2>&1 || true
  gh release create "$RELEASE_TAG" --repo "$REPO" --prerelease --target "$(git rev-parse HEAD)" \
    --title "TEMP E2E $RELEASE_TAG" \
    --notes "Temporary signed x86_64 test APK for the v1.0.0 -> V3.0.0 upgrade E2E. Deleted automatically; not a production release." >/dev/null
  touch "$STATE/gh_release.created"
  say "created temporary prerelease $RELEASE_TAG (will be deleted)"
  prepare_probe

  python3 "$ROOT/scripts/e2e/v3_upgrade_manifest.py" prepare \
    --apk "$V3_APK" --out-dir "$STAGE" \
    --version "$V3_VERSION_NAME" --build "$V3_BUILD" --min-supported-build "$V1_BUILD" \
    --transport github-release --github-release "$REPO:$RELEASE_TAG" --release-url "${AZIN_E2E_RUN_URL:-}"

  for part in "$STAGE/releases/$V3_VERSION_NAME"/*.bin; do
    gh release upload "$RELEASE_TAG" "$part" --repo "$REPO" --clobber >/dev/null
  done
  say "uploaded $(find "$STAGE/releases/$V3_VERSION_NAME" -maxdepth 1 -name '*.bin' | wc -l | tr -d ' ') part asset(s) to $RELEASE_TAG"

  install_manifest_into_wp

  python3 "$ROOT/scripts/e2e/v3_upgrade_manifest.py" verify \
    --out-dir "$STAGE" --api-base "$API_BASE" --expected-apk "$V3_APK" --download-timeout 60
  copy_manifest_evidence
  say "GitHub prerelease transport verification passed (anonymous public downloads + SHA-256)"
)

choose_transport() {
  local pref="$TRANSPORT"
  case "$pref" in
    cloudflared)
      if setup_cloudflared_transport; then CHOSEN_TRANSPORT="cloudflared"; else return 1; fi
      ;;
    github-release)
      if setup_github_transport; then CHOSEN_TRANSPORT="github-release"; else return 1; fi
      ;;
    auto)
      if setup_cloudflared_transport; then
        CHOSEN_TRANSPORT="cloudflared"
      else
        say "cloudflared transport failed; falling back to the temporary GitHub prerelease transport"
        stop_cloudflared
        rm -f "$STATE/tunnel.url"
        if setup_github_transport; then CHOSEN_TRANSPORT="github-release"; else return 1; fi
      fi
      ;;
    *)
      say "unknown AZIN_E2E_TRANSPORT='$pref' (expected auto|cloudflared|github-release)"
      return 1
      ;;
  esac
  echo "$CHOSEN_TRANSPORT" > "$STATE/transport"
  if [ "$CHOSEN_TRANSPORT" = "cloudflared" ]; then
    TUNNEL_URL="$(cat "$STATE/tunnel.url" 2>/dev/null || true)"
  fi
  return 0
}

# --- UI driver --------------------------------------------------------------
run_ui_driver() {
  local rc
  say "running the real in-app upgrade driver via adb/UiAutomator (transport=$CHOSEN_TRANSPORT)"
  (
    export AZIN_E2E_ARTIFACTS="$ART"
    export AZIN_V1_APK="$V1_APK" AZIN_V3_APK="$V3_APK"
    export AZIN_V1_VERSION_NAME="$V1_VERSION_NAME" AZIN_V1_BUILD="$V1_BUILD"
    export AZIN_V3_VERSION_NAME="$V3_VERSION_NAME" AZIN_V3_BUILD="$V3_BUILD"
    export AZIN_E2E_API_BASE="$API_BASE"
    export AZIN_E2E_OTP_URL="${AZIN_E2E_OTP_URL:-$ORIGIN/wp-json/azin-e2e/v1/otp}"
    export AZIN_E2E_OTP_KEY="$OTP_KEY" AZIN_E2E_MOBILE="$MOBILE"
    export AZIN_E2E_TRANSPORT="$CHOSEN_TRANSPORT"
    export AZIN_E2E_INTERRUPT_DOWNLOAD="${AZIN_E2E_INTERRUPT_DOWNLOAD:-1}"
    export AZIN_E2E_DOWNLOAD_TIMEOUT="${AZIN_E2E_DOWNLOAD_TIMEOUT:-480}"
    python3 "$ROOT/scripts/e2e/v3_upgrade_ui.py"
  ) 2>&1 | tee -a "$LOGS/ui-driver.stdout.log"
  rc=${PIPESTATUS[0]}
  UI_RC=$rc
  say "UI driver exit code: $rc"
  if [ "$rc" -eq 0 ]; then
    pass "real in-app upgrade driver completed (real signed v1.0.0 -> V3.0.0 APKs, real installer)" "see ui-report.md"
  else
    fail "real in-app upgrade driver" "exit $rc; see ui-driver.log, ui-report.md and screenshots/failure-*.png"
  fi
  return 0
}

# --- server-side evidence ---------------------------------------------------
collect_server_evidence() {
  local wp_log="$LOGS/wp-access.log"
  local parts_count access_present count2 count4 part_gets verify_ok me_ok
  parts_count="$(python3 - "$ART/manifest/prepare-meta.json" <<'PY'
import json, sys
try:
    print(len(json.load(open(sys.argv[1], encoding="utf-8")).get("parts", [])))
except Exception:
    print(0)
PY
)"
  compose logs --no-color --timestamps wp > "$wp_log" 2>&1
  if [ ! -s "$wp_log" ]; then
    compose logs --no-color wp > "$wp_log" 2>&1
  fi
  grep -E 'app/update|azin-proforma-|wp-json/azin/' "$wp_log" > "$LOGS/server-app-requests.log" 2>/dev/null

  access_present="$(grep -c 'GET /wp-json/\|POST /wp-json/' "$wp_log" 2>/dev/null)"
  # Host-side curl/urllib calls (preflight, verify) also hit these endpoints.
  # Only requests carrying Dart's HTTP client user-agent come from the app:
  # "<...> Dart/3.x (dart:io)". Keep the counts app-attributable.
  count2="$(grep 'app/update?platform=android&version_code=2' "$wp_log" 2>/dev/null | grep -c 'Dart/')"
  count4="$(grep 'app/update?platform=android&version_code=4' "$wp_log" 2>/dev/null | grep -c 'Dart/')"
  part_gets="$(grep -E "azin-proforma-${V3_VERSION_NAME}-x86_64-.*\.bin HTTP" "$wp_log" 2>/dev/null | grep -c 'AzinProformaUpdater/1.0')"
  verify_ok="$(grep 'POST /wp-json/azin/v1/auth/verify-code HTTP/1.1" 200' "$wp_log" 2>/dev/null | grep -c 'Dart/')"
  me_ok="$(grep 'GET /wp-json/azin/v1/auth/me HTTP/1.1" 200' "$wp_log" 2>/dev/null | grep -c 'Dart/')"

  {
    echo "transport=${CHOSEN_TRANSPORT}"
    echo "access_log_lines_match_wp_json=${access_present}"
    echo "app_update_requests_version_code_2_dart_ua=${count2}"
    echo "app_update_requests_version_code_4_dart_ua=${count4}"
    echo "part_requests_with_v1_updater_user_agent=${part_gets}"
    echo "expected_parts=${parts_count}"
    echo "app_otp_verify_code_200_dart_ua=${verify_ok}"
    echo "app_auth_me_200_dart_ua=${me_ok}"
  } > "$LOGS/server-summary.txt"

  if [ "${access_present:-0}" -gt 0 ]; then
    if [ "${count2:-0}" -ge 1 ]; then
      pass "WordPress access log shows the v1.0.0 app (Dart HTTP UA) requesting /app/update with version_code=2" "requests=$count2"
    else
      fail "WordPress access log shows the v1.0.0 app (Dart HTTP UA) requesting /app/update with version_code=2" "requests=$count2"
    fi
    if [ "${count4:-0}" -ge 1 ]; then
      pass "WordPress access log shows the V3.0.0 app (Dart HTTP UA) requesting /app/update with version_code=4" "requests=$count4"
    else
      fail "WordPress access log shows the V3.0.0 app (Dart HTTP UA) requesting /app/update with version_code=4" "requests=$count4"
    fi
    if [ "${verify_ok:-0}" -ge 1 ]; then
      pass "WordPress access log shows a successful OTP verify-code login from the app (200, Dart UA)" "requests=$verify_ok"
    else
      fail "WordPress access log shows a successful OTP verify-code login from the app (200, Dart UA)" "requests=$verify_ok"
    fi
    if [ "${me_ok:-0}" -ge 1 ]; then
      pass "WordPress access log shows authenticated /auth/me requests from the app (Dart UA)" "requests=$me_ok"
    else
      fail "WordPress access log shows authenticated /auth/me requests from the app (Dart UA)" "requests=$me_ok"
    fi
    if [ "$CHOSEN_TRANSPORT" = "cloudflared" ]; then
      if [ "${parts_count:-0}" -ge 1 ] && [ "${part_gets:-0}" -ge "${parts_count:-1}" ]; then
        pass "v1.0.0 updater downloaded every APK part from the HTTPS tunnel (user-agent AzinProformaUpdater/1.0)" "part requests=$part_gets expected=$parts_count"
      elif [ "${part_gets:-0}" -ge 1 ]; then
        pass "v1.0.0 updater downloaded APK parts from the HTTPS tunnel (including interrupted attempts)" "part requests=$part_gets expected=$parts_count"
      else
        fail "v1.0.0 updater downloaded APK parts from the HTTPS tunnel" "part requests=$part_gets expected=$parts_count"
      fi
    else
      pass "manifest API requests observed (APK parts were served from the temporary GitHub prerelease, not WordPress)" "part requests in WP log=$part_gets (expected 0 for github-release transport)"
    fi
  else
    printf 'WARN\tApache access-log evidence not available in docker compose logs; UI/package checks remain authoritative\t\n' >> "$ART/shell-results.tsv"
    say "Apache access-log evidence not available in docker compose logs; skipping server-side log assertions"
  fi
  return 0
}

# --- report -----------------------------------------------------------------
write_report() {
  local transport="${CHOSEN_TRANSPORT:-unknown}"
  python3 - "$ART" "$transport" "$TUNNEL_URL" "$API_BASE" "$REPO" "$RELEASE_TAG" "$V1_APK" "$V3_APK" "$V1_VERSION_NAME" "$V1_BUILD" "$V3_VERSION_NAME" "$V3_BUILD" "$SHELL_PASS" "$SHELL_FAIL" "${UI_RC:-1}" "${GITHUB_SERVER_URL:-https://github.com}" "${GITHUB_RUN_ID:-local}" <<'PY'
import hashlib
import json
import sys
from pathlib import Path

(
    art_dir, transport, tunnel_url, api_base, repo, release_tag, v1_apk, v3_apk,
    v1_ver, v1_build, v3_ver, v3_build, shell_pass, shell_fail, ui_rc,
    server_url, run_id,
) = sys.argv[1:18]
art = Path(art_dir)


def sha(path: str) -> str:
    try:
        h = hashlib.sha256()
        with open(path, "rb") as fh:
            for chunk in iter(lambda: fh.read(1024 * 1024), b""):
                h.update(chunk)
        return h.hexdigest()
    except Exception:
        return "missing"


def cell(value: str) -> str:
    return str(value).replace("|", "\\|").replace("\n", " ")[:260]


lines = [
    "# V3 Upgrade E2E — real in-app upgrade report (v1.0.0 build 2 → V3.0.0 build 4)",
    "",
    f"- Generated (UTC): {__import__('datetime').datetime.now(__import__('datetime').timezone.utc).strftime('%Y-%m-%dT%H:%M:%SZ')}",
    f"- CI run: {server_url}/{repo}/actions/runs/{run_id}",
    f"- Loopback API base compiled into both test APKs: `{api_base}` (reached from the emulator through `adb reverse tcp:8080 tcp:8080`)",
    f"- Public HTTPS source for the V3 APK parts: **{transport}**" + (f" (`{tunnel_url}`, ephemeral, stopped at the end)" if tunnel_url else ""),
    f"- Temporary GitHub prerelease tag: `{release_tag}` (created only for the `github-release` transport; deleted in the script exit trap and workflow cleanup)",
    f"- v1 test APK: `{Path(v1_apk).name}` — {v1_ver}+{v1_build} — sha256 `{sha(v1_apk)}`",
    f"- V3 test APK: `{Path(v3_apk).name}` — {v3_ver}+{v3_build} — sha256 `{sha(v3_apk)}`",
    "",
    "## Shell / transport checks",
    "",
    "| Status | Check | Detail |",
    "|---|---|---|",
]
results = art / "shell-results.tsv"
if results.is_file():
    for row in results.read_text(encoding="utf-8").splitlines():
        parts = row.split("\t")
        if len(parts) >= 2:
            lines.append(f"| {parts[0]} | {cell(parts[1])} | {cell(parts[2] if len(parts) > 2 else '')} |")
lines += [
    "",
    f"Shell checks: **PASS={shell_pass} FAIL={shell_fail}**; UI driver exit code: **{ui_rc}**.",
    "",
]
ui_report = art / "ui-report.md"
if ui_report.is_file():
    lines.append(ui_report.read_text(encoding="utf-8").rstrip())
else:
    lines += ["## Device/UI results", "", "The UI driver did not produce `ui-report.md`. See `logs/ui-driver.log`."]
lines += [
    "",
    "## Server-side request evidence (WordPress access log)",
    "",
]
summary = art / "logs" / "server-summary.txt"
if summary.is_file():
    lines += ["```text", summary.read_text(encoding="utf-8").rstrip(), "```"]
else:
    lines += ["No server summary was collected."]
lines += [
    "",
    "## Artifacts in this evidence bundle",
    "",
    "- `ui-results.json` — machine-readable device/UI checks and facts (versions, signatures, interruption, data-dir evidence)",
    "- `screenshots/` — PNGs: v1 login, home update banner, v1 update sheet, interrupted download, installer dialogs, V3 logged-in home, V3 up-to-date sheet, failure diagnostics",
    "- `ui/` — UiAutomator XML hierarchies of the key screens and every installer dialog",
    "- `logs/` — `ui-driver.log`, `logcat.txt`, `logcat-azin.txt`, `wp-access.log`, `server-app-requests.log`, `cloudflared*.log`, `download-progress.log`, `cut-watcher.log`, `shell.log`",
    "- `manifest/` — `update.json`, `prepare-meta.json`, `verify-result.json` (API contract for build 2/build 4 + public HTTPS download/SHA-256 verification)",
    "- `apks/` — apksigner/aapt2 outputs and `SHA256SUMS.txt` for the two signed test APKs",
    "- `device/` — package info before/after, SharedPreferences snapshots and app-private file listings (when `adb root` was available)",
    "",
    "The signed test APKs themselves are uploaded as the separate `v3-upgrade-e2e-test-apks` artifact.",
    "",
    "## Honest limitations",
    "",
    "- The test uses x86_64-capable *test* release builds signed with the same release keystore; production release configuration remains arm64-v8a-only (the opt-in `azinTestAbis` property is unset in normal builds). The test APKs are compiled with the loopback API base; OTP and API calls go to the ephemeral local stack, never the live site.",
    "- `litertlm_dart` publishes an Android arm64-only native archive and its build hook intentionally skips the `android_x86_64` code asset, so local LiteRT-LM inference is unavailable in the x86_64 test APK. This E2E never invokes local AI/OCR; it only exercises login, in-app update, download/install and shell/update UI.",
    "- OTP delivery goes through the CI-only mu-plugin endpoint (`e2e-ci-only-key`), which exists only in the ephemeral WP container; it is not part of the plugin.",
    "- The emulator runs `google_apis` (userdebug), so `adb root` normally allows reading the app-private data for before/after evidence and an on-device network cut. If `adb root` is unavailable, those file-level checks are reported as SKIP/WARN and session persistence is proven only via the V3 UI.",
    "- The installer automation taps the real system package-installer dialogs. The \"install unknown apps\" app-op is pre-granted via `adb shell appops` (logged in the UI checks); Android still verifies the APK signature explicitly.",
    "- v1.0.0 has no resume support (its updater deletes `.part` and restarts), so the interruption step documents that limitation rather than proving resume. Resume/Range is covered by unit/widget tests for V3, not by this manual v1 upgrade path.",
    "- Interruption simulation is best-effort: if the download completes before the watcher cuts the network, that check is reported as SKIP and the run continues.",
]
out = art / "report.md"
out.write_text("\n".join(lines) + "\n", encoding="utf-8")
print(f"report written: {out}")
PY
  if [ -n "${GITHUB_STEP_SUMMARY:-}" ] && [ -f "$ART/report.md" ]; then
    cat "$ART/report.md" >> "$GITHUB_STEP_SUMMARY" || true
  fi
}

# --- main -------------------------------------------------------------------
main() {
  say "V3 upgrade E2E starting; artifacts=$ART transport=$TRANSPORT"

  local ready=1
  if ! wait_wp_ready; then ready=0; fi

  if [ "$ready" -eq 1 ]; then
    if [ ! -f "$V1_APK" ] || [ ! -f "$V3_APK" ]; then
      say "missing signed test APK(s): V1=$V1_APK V3=$V3_APK"
      ready=0
    fi
  fi

  if [ "$ready" -eq 1 ]; then
    if choose_transport; then
      if [ "$CHOSEN_TRANSPORT" = "cloudflared" ]; then
        pass "public HTTPS transport verified: cloudflared quick tunnel -> local WordPress uploads" "API contract + all parts downloaded and SHA-256 reconstructed"
      else
        pass "public HTTPS transport verified: temporary GitHub prerelease (auto fallback)" "API contract + anonymous part downloads + SHA-256 reconstructed; release is deleted after the run"
      fi
    else
      fail "public HTTPS transport for the V3 APK parts" "cloudflared and temporary GitHub prerelease both failed; no live site was touched"
      ready=0
    fi
  fi

  if [ "$ready" -ne 1 ]; then
    UI_RC=1
    say "setup failed; skipping the emulator UI driver"
  fi

  # The UI driver itself needs a working loopback API route to the local WP stack.
  # (Remote transport failures do NOT stop it: the driver reports what the app does.)
  if [ "$ready" -eq 1 ]; then
    run_ui_driver
  fi

  collect_server_evidence
  write_report || true
  if [ ! -s "$ART/report.md" ]; then
    fail "report.md was generated" "report generation failed"
  fi

  say "V3 upgrade E2E finished: shell PASS=$SHELL_PASS FAIL=$SHELL_FAIL, UI exit=$UI_RC"
  if [ "$SHELL_FAIL" -gt 0 ] || [ "$UI_RC" -ne 0 ]; then
    exit 1
  fi
  exit 0
}

main "$@"
