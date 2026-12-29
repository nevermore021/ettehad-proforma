#!/usr/bin/env bash
# V4 scan E2E on the Android emulator against a REAL local WordPress stack.
#
# Called from .github/workflows/v4-scan-e2e.yml inside
# reactivecircus/android-emulator-runner. The workflow has already:
#   * started WordPress + MySQL (scripts/e2e/compose.apache.yml),
#   * installed + activated the REAL azin-proforma-api plugin,
#   * installed the CI-only OTP helper mu-plugin,
#   * installed and started the deterministic loopback mock OpenAI upstream
#     (scripts/e2e/azin-e2e-mock-ai.php) inside the wp container on
#     127.0.0.1:9999 and configured azin_settings to use it.
#
# This script only drives the emulator + real app and collects evidence.
# It never talks to production or to OpenCode Go.
set -uo pipefail

ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/../.." && pwd)"
COMPOSE_FILE="${COMPOSE_FILE:-scripts/e2e/compose.apache.yml}"
AZIN_E2E_API_BASE="${AZIN_E2E_API_BASE:-http://127.0.0.1:8080/wp-json/azin/v1}"
AZIN_E2E_BASE="${AZIN_E2E_BASE:-http://127.0.0.1:8080}"
AZIN_E2E_MOBILE="${AZIN_E2E_MOBILE:-09125550001}"
AZIN_E2E_OTP_KEY="${AZIN_E2E_OTP_KEY:-e2e-ci-only-key}"
AZIN_E2E_ALT_MODEL="${AZIN_E2E_ALT_MODEL:-glm-5.3-flash}"
AZIN_E2E_ALT_MODEL_ENABLED="${AZIN_E2E_ALT_MODEL_ENABLED:-true}"
AZIN_E2E_ARTIFACTS="${AZIN_E2E_ARTIFACTS:-$ROOT/evidence/v4-scan-e2e}"

APP_ID="ir.mohsenfathiai.azin_proforma"
EVIDENCE="$AZIN_E2E_ARTIFACTS"
LOGS="$EVIDENCE/logs"
SHOTS="$EVIDENCE/screenshots"
FLUTTER_LOG="$LOGS/flutter-scan-e2e.log"
STOP_FILE="$EVIDENCE/.stop-screenshots"
SHOT_PID=""

mkdir -p "$LOGS" "$SHOTS"
rm -f "$STOP_FILE"

compose() {
  docker compose -f "$ROOT/$COMPOSE_FILE" "$@"
}

stop_screenshots() {
  touch "$STOP_FILE" 2>/dev/null || true
  if [ -n "$SHOT_PID" ]; then
    kill "$SHOT_PID" 2>/dev/null || true
    wait "$SHOT_PID" 2>/dev/null || true
    SHOT_PID=""
  fi
}
trap stop_screenshots EXIT

collect_emulator() {
  echo "== collecting emulator diagnostics =="
  adb exec-out screencap -p > "$LOGS/final-screen.png" 2>/dev/null || true
  adb logcat -d -t 8000 > "$LOGS/logcat-tail.txt" 2>/dev/null || true
  adb logcat -d -t 8000 2>/dev/null \
    | grep -a -E 'flutter|AndroidRuntime|FATAL|azin_proforma|ActivityTaskManager' \
    | tail -300 > "$LOGS/logcat-filtered.txt" || true
  adb shell dumpsys package "$APP_ID" > "$LOGS/package-dumpsys.txt" 2>/dev/null || true
  adb shell dumpsys activity activities 2>/dev/null | grep -a -E 'ResumedActivity|azin' | head -20 \
    > "$LOGS/activity.txt" || true
}

collect_mock_logs() {
  echo "== collecting mock upstream log from the wp container =="
  compose exec -T wp sh -c 'cat /tmp/azin-e2e-mock-requests.log 2>/dev/null || true' \
    > "$LOGS/mock-ai-requests.jsonl" 2>/dev/null || true
  compose exec -T wp sh -c 'cat /tmp/azin-e2e-mock-state.json 2>/dev/null || true' \
    > "$LOGS/mock-ai-state.json" 2>/dev/null || true
  compose exec -T wp sh -c 'cat /tmp/azin-e2e-mock-server.log 2>/dev/null || true' \
    > "$LOGS/mock-ai-server.log" 2>/dev/null || true
  echo "mock request lines: $(wc -l < "$LOGS/mock-ai-requests.jsonl" 2>/dev/null || echo 0)"
}

# ---------------------------------------------------------------------------
# 0) Preflight: emulator, adb reverse, local WordPress reachability
# ---------------------------------------------------------------------------
echo "== V4 scan E2E: preflight =="
adb wait-for-device
booted=""
for _ in $(seq 1 60); do
  booted="$(adb shell getprop sys.boot_completed 2>/dev/null | tr -d '\r\n ' || true)"
  [ "$booted" = "1" ] && break
  sleep 2
done
echo "emulator sys.boot_completed=$booted"
adb shell input keyevent KEYCODE_WAKEUP >/dev/null 2>&1 || true
adb shell wm dismiss-keyguard >/dev/null 2>&1 || true

adb reverse tcp:8080 tcp:8080 || true
adb reverse --list | tee "$LOGS/adb-reverse.txt" || true
if ! grep -q 'tcp:8080 tcp:8080' "$LOGS/adb-reverse.txt"; then
  echo "::error::adb reverse tcp:8080 tcp:8080 is not active; emulator cannot reach the local WordPress stack."
  exit 1
fi

health_code="$(curl -sS -m 10 -o "$LOGS/wp-health.json" -w '%{http_code}' "$AZIN_E2E_BASE/wp-json/azin/v1/health" || true)"
echo "local WordPress /health HTTP $health_code"
if [ "$health_code" != "200" ]; then
  echo "::error::local WordPress stack is not healthy at $AZIN_E2E_BASE"
  cat "$LOGS/wp-health.json" 2>/dev/null || true
  exit 1
fi
curl -sS -m 15 "$AZIN_E2E_BASE/wp-json/azin/v1/app/config" > "$LOGS/wp-app-config.json" 2>/dev/null || true
python3 - "$LOGS/wp-app-config.json" > "$LOGS/wp-remote-ai-config.txt" <<'PY' || true
import json
import sys
try:
    config = json.load(open(sys.argv[1], encoding="utf-8"))
except Exception as exc:  # noqa: BLE001
    print(f"could not parse app/config: {exc}")
    raise SystemExit(0)
remote = ((config.get("models") or {}).get("remote_ai") or {})
safe = {k: remote.get(k) for k in ("enabled", "provider", "model", "fallback_models", "verifier_model", "verify_threshold", "max_attempts")}
safe["models"] = [m.get("id") for m in (remote.get("models") or []) if isinstance(m, dict)]
print(json.dumps(safe, ensure_ascii=False, indent=2))
PY
cat "$LOGS/wp-remote-ai-config.txt"

# ---------------------------------------------------------------------------
# 1) Background screenshots for evidence (adb screencap loop)
# ---------------------------------------------------------------------------
(
  i=0
  while [ ! -f "$STOP_FILE" ]; do
    i=$((i + 1))
    out="$SHOTS/scan_$(printf '%03d' "$i").png"
    if adb exec-out screencap -p > "$out" 2>/dev/null; then
      size="$(wc -c < "$out" 2>/dev/null | tr -d ' ' || echo 0)"
      if [ "${size:-0}" -lt 5000 ]; then rm -f "$out"; fi
    else
      rm -f "$out"
    fi
    sleep 5
  done
) &
SHOT_PID=$!

# ---------------------------------------------------------------------------
# 2) Run the real Flutter integration test on the emulator
# ---------------------------------------------------------------------------
cd "$ROOT/app"
echo "== flutter pub get =="
flutter pub get > "$LOGS/flutter-pub-get.log" 2>&1
PUB_STATUS=$?
if [ "$PUB_STATUS" -ne 0 ]; then
  echo "::error::flutter pub get failed (status $PUB_STATUS)"
  tail -40 "$LOGS/flutter-pub-get.log" || true
  stop_screenshots
  collect_mock_logs || true
  exit "$PUB_STATUS"
fi

echo "== flutter test integration_test/scan_e2e_test.dart (device emulator-5554) =="
set +e
timeout --signal=TERM --kill-after=30s 900 \
  flutter test integration_test/scan_e2e_test.dart -d emulator-5554 \
    --dart-define=AZIN_API_BASE="$AZIN_E2E_API_BASE" \
    --dart-define=AZIN_E2E_BASE="$AZIN_E2E_BASE" \
    --dart-define=AZIN_E2E_MOBILE="$AZIN_E2E_MOBILE" \
    --dart-define=AZIN_E2E_OTP_KEY="$AZIN_E2E_OTP_KEY" \
    --dart-define=AZIN_E2E_ALT_MODEL="$AZIN_E2E_ALT_MODEL" \
    --dart-define=AZIN_E2E_ALT_MODEL_ENABLED="$AZIN_E2E_ALT_MODEL_ENABLED" \
    2>&1 | tee "$FLUTTER_LOG"
TEST_STATUS=${PIPESTATUS[0]}
set -e
stop_screenshots

echo "flutter test exit status: $TEST_STATUS"
collect_emulator
collect_mock_logs

if [ "$TEST_STATUS" -ne 0 ]; then
  echo "== flutter test failed (status $TEST_STATUS); last 90 log lines =="
  tail -90 "$FLUTTER_LOG" || true
  echo "== filtered logcat (tail) =="
  tail -60 "$LOGS/logcat-filtered.txt" 2>/dev/null || true
  exit "$TEST_STATUS"
fi

if ! grep -q 'E2E_V4_SCAN: RESULT: PASS' "$FLUTTER_LOG"; then
  echo "::error::flutter test exited 0 but no E2E_V4_SCAN RESULT: PASS marker was found in the log."
  exit 1
fi

# ---------------------------------------------------------------------------
# 3) Assert the real gateway -> mock upstream request sequence
# ---------------------------------------------------------------------------
echo "== checking mock upstream sequence =="
ALT_FLAG="--alternate"
ALT_ARG="$AZIN_E2E_ALT_MODEL"
if [ "$AZIN_E2E_ALT_MODEL_ENABLED" = "false" ]; then
  ALT_FLAG="--no-alternate"
fi

set +e
python3 "$ROOT/scripts/e2e/v4-check-mock-sequence.py" \
  "$LOGS/mock-ai-requests.jsonl" "$ALT_FLAG" \
  --alternate-model "$ALT_ARG" \
  --report "$LOGS/mock-sequence-check.txt"
CHECK_STATUS=$?
set -e
if [ "$CHECK_STATUS" -ne 0 ]; then
  echo "::error::mock upstream request sequence did not match the expected gateway behavior (status $CHECK_STATUS)."
  exit "$CHECK_STATUS"
fi

echo "== V4 scan E2E passed =="
echo "artifacts: $EVIDENCE"
exit 0
