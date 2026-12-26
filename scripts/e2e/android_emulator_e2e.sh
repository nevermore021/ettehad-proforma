#!/usr/bin/env bash
# Runs the real-app integration test on the Android emulator with diagnostics.
# Called from e2e-live.yml inside reactivecircus/android-emulator-runner.
set -uo pipefail

APP_ID="ir.mohsenfathiai.azin_proforma"
LOG=/tmp/flutter_e2e.log
cd "$(dirname "$0")/../../app"

adb reverse tcp:8080 tcp:8080
flutter pub get
flutter test integration_test/live_e2e_test.dart -d emulator-5554 \
  --dart-define=AZIN_API_BASE=http://127.0.0.1:8080/wp-json/azin/v1 \
  --dart-define=AZIN_E2E_BASE=http://127.0.0.1:8080 >"$LOG" 2>&1 &
PID=$!

DEADLINE=$((SECONDS + 600))
while kill -0 "$PID" 2>/dev/null; do
  if [ "$SECONDS" -ge "$DEADLINE" ]; then break; fi
  sleep 5
done

if kill -0 "$PID" 2>/dev/null; then
  echo "== flutter test still running after 600s; collecting diagnostics =="
  tail -80 "$LOG"
  echo "== app pid =="
  adb shell pidof "$APP_ID" || true
  echo "== resumed activity =="
  adb shell dumpsys activity activities 2>/dev/null | grep -a -E "ResumedActivity|azin" | head -15 || true
  echo "== logcat (filtered) =="
  adb logcat -d -t 1500 2>/dev/null | grep -a -E "flutter|AndroidRuntime|FATAL|azin_proforma|ActivityTaskManager|ActivityManager" | tail -200 || true
  kill "$PID" 2>/dev/null || true
  wait "$PID" 2>/dev/null || true
  exit 1
fi

wait "$PID"
STATUS=$?
tail -120 "$LOG"
if [ "$STATUS" -ne 0 ]; then
  echo "== flutter test failed (status $STATUS); filtered logcat =="
  adb logcat -d -t 1500 2>/dev/null | grep -a -E "flutter|AndroidRuntime|FATAL|azin_proforma" | tail -150 || true
fi
exit "$STATUS"
