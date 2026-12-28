#!/usr/bin/env bash
# Audit-only performance/stability probe for a fresh V3 install on the Android
# emulator. Runs against the ephemeral local WordPress stack via adb reverse.
set -uo pipefail

APP_ID="ir.mohsenfathiai.azin_proforma"
APK="${AZIN_AUDIT_APK:-}"
ART="${AZIN_AUDIT_ARTIFACTS:-$PWD/evidence/audit-performance}"
LOGS="$ART/logs"
SHOTS="$ART/screenshots"
mkdir -p "$LOGS" "$SHOTS"
: > "$LOGS/launches.tsv"

fail() { echo "FAIL: $*" | tee -a "$LOGS/summary.txt"; exit 1; }
[ -f "$APK" ] || fail "APK not found: $APK"

adb wait-for-device
adb reverse tcp:8080 tcp:8080
echo "device: $(adb shell getprop ro.build.version.sdk) $(adb shell getprop ro.product.cpu.abi)" | tee "$LOGS/summary.txt"
echo "apk_bytes: $(stat -c%s "$APK")" | tee -a "$LOGS/summary.txt"

adb uninstall "$APP_ID" >/dev/null 2>&1 || true
adb install "$APK" > "$LOGS/install.txt" 2>&1 || fail "install failed"
echo "install: $(tail -1 "$LOGS/install.txt")" | tee -a "$LOGS/summary.txt"
adb shell appops set "$APP_ID" REQUEST_INSTALL_PACKAGES allow >/dev/null 2>&1 || true

PKG_INFO="$(adb shell dumpsys package "$APP_ID" | grep -E 'versionCode=|versionName=' | head -2 | tr '\n' ' ')"
echo "package: $PKG_INFO" | tee -a "$LOGS/summary.txt"

wait_auth() {
  for _ in $(seq 1 30); do
    if adb shell uiautomator dump /sdcard/audit_ui.xml >/dev/null 2>&1 && \
       adb shell cat /sdcard/audit_ui.xml 2>/dev/null | grep -q 'auth-mobile-field\|دریافت کد'; then
      return 0
    fi
    sleep 1
  done
  return 1
}

start_once() {
  local label="$1"
  adb shell am force-stop "$APP_ID" >/dev/null 2>&1 || true
  sleep 1
  adb logcat -c
  local t0 t1 out
  t0=$(date +%s%3N)
  out=$(adb shell am start -W -n "$APP_ID/.MainActivity" 2>&1)
  t1=$(date +%s%3N)
  echo "$out" > "$LOGS/${label}_am_start.txt"
  local total wait
  total=$(printf '%s\n' "$out" | awk -F': ' '/TotalTime:/{print $2}' | tr -d '\r' | head -1)
  wait=$(printf '%s\n' "$out" | awk -F': ' '/WaitTime:/{print $2}' | tr -d '\r' | head -1)
  printf '%s\t%s\t%s\t%s\n' "$label" "$total" "$wait" "$((t1-t0))" >> "$LOGS/launches.tsv"
  echo "$label total_ms=${total:-?} wait_ms=${wait:-?} wall_ms=$((t1-t0))"
}

read_mem() {
  adb shell dumpsys meminfo "$APP_ID" 2>/dev/null | grep -E 'TOTAL PSS:|TOTAL RSS:|Native Heap:|Dalvik Heap:|Graphics:' | head -6 | tr -s ' ' | tee "$LOGS/mem_$1.txt"
}

# ---- API baseline latency from host (public local endpoints) ----
for ep in health app/config 'app/update?platform=android&version_code=2&abi=arm64-v8a'; do
  name=$(printf '%s' "$ep" | tr '/?=&' '____')
  curl -sS -o /dev/null -w "${name} http=%{http_code} time=%{time_total}\n" \
    "http://127.0.0.1:8080/wp-json/azin/v1/$ep" >> "$LOGS/api_latency.txt" || true
done

# ---- fresh cold start ----
start_once cold-1
COLD_RC=0
if wait_auth; then COLD_RC=0; else COLD_RC=1; echo "WARN auth screen not detected after cold start"; fi
adb exec-out screencap -p > "$SHOTS/cold-1.png"
read_mem after-cold-1
adb logcat -d > "$LOGS/logcat_cold-1.txt" 2>&1 || true

# ---- warm (home -> recents) ----
adb shell input keyevent KEYCODE_HOME >/dev/null 2>&1 || true
sleep 2
adb shell am start -W -n "$APP_ID/.MainActivity" > "$LOGS/warm_am_start.txt" 2>&1 || true
echo "warm total_ms=$(awk -F': ' '/TotalTime:/{print $2}' "$LOGS/warm_am_start.txt" | tr -d '\r' | head -1)" | tee -a "$LOGS/summary.txt"
adb exec-out screencap -p > "$SHOTS/warm.png"

# ---- repeated cold launches (stability) ----
FAIL_LAUNCHES=0
for i in $(seq 1 20); do
  start_once "loop-$i"
  if ! adb shell pidof "$APP_ID" >/dev/null 2>&1; then FAIL_LAUNCHES=$((FAIL_LAUNCHES+1)); fi
  sleep 1
done
read_mem after-loops
adb logcat -d > "$LOGS/logcat_loops.txt" 2>&1 || true

# ---- foreground/background cycles ----
for i in $(seq 1 10); do
  adb shell input keyevent KEYCODE_HOME >/dev/null 2>&1 || true
  sleep 1
  adb shell am start -W -n "$APP_ID/.MainActivity" >/dev/null 2>&1 || true
  sleep 1
done
read_mem after-fg-bg
adb exec-out screencap -p > "$SHOTS/after-fg-bg.png"
adb logcat -d > "$LOGS/logcat_final.txt" 2>&1 || true

FATAL=$(grep -c -E 'FATAL EXCEPTION|ANR in ir\.mohsenfathiai|Process: ir\.mohsenfathiai.*has died' "$LOGS/logcat_final.txt" 2>/dev/null || true)
echo "fatal_or_anr_count: ${FATAL:-0}" | tee -a "$LOGS/summary.txt"
echo "failed_launch_pids: $FAIL_LAUNCHES" | tee -a "$LOGS/summary.txt"
echo "auth_screen_detected: $((COLD_RC==0))" | tee -a "$LOGS/summary.txt"
awk -F'\t' 'NR==1{min=$2;max=$2;sum=0;n=0} {if($2+0<min)min=$2+0;if($2+0>max)max=$2+0;sum+=$2;n++} END{if(n>0)printf "cold_launch_n=%d total_ms_min=%.0f total_ms_max=%.0f total_ms_avg=%.0f\n",n,min,max,sum/n}' "$LOGS/launches.tsv" | tee -a "$LOGS/summary.txt"
echo "=== DONE ===" | tee -a "$LOGS/summary.txt"
