#!/usr/bin/env bash
# Live E2E: report image privacy on Apache and Nginx (WordPress + MySQL in Docker).
#
# Proves, against a real WordPress install served by Apache or Nginx:
#   1. A new report image is stored outside the web root (no URL can serve it).
#   2. Direct URLs to the report file / private uploads are rejected (403/404)
#      without login on BOTH Apache (.htaccess) and Nginx (location deny).
#   3. The authenticated REST image endpoint rejects anonymous and non-owner
#      access and returns the exact bytes to the owner.
#
# Env: BASE_URL (default http://127.0.0.1:8080), COMPOSE_FILE (compose yaml).
set -euo pipefail

BASE_URL="${BASE_URL:-http://127.0.0.1:8080}"
COMPOSE_FILE="${COMPOSE_FILE:-scripts/e2e/compose.apache.yml}"
export COMPOSE_FILE

PASS=0
FAIL=0
ok()   { PASS=$((PASS + 1)); echo "PASS $1"; }
bad()  { FAIL=$((FAIL + 1)); echo "FAIL $1 ${2:-}"; }
check() { if [ "$1" = "1" ]; then ok "$2"; else bad "$2" "${3:-}"; fi; }

wpcli() { docker compose -f "$COMPOSE_FILE" run --rm -T --no-deps --entrypoint wp cli "$@"; }
sql_scalar() {
  docker compose -f "$COMPOSE_FILE" run --rm -T --no-deps --entrypoint wp cli \
    eval 'global $wpdb; echo (string) $wpdb->get_var("'"$1"'");' | tr -d '
 '
}
compose() { docker compose -f "$COMPOSE_FILE" "$@"; }
json_get() { python3 -c "import sys,json; d=json.load(sys.stdin); print($1)"; }

compose up -d db wp
if grep -q "nginx" "$COMPOSE_FILE"; then
  compose up -d nginx
fi

# Wait for WordPress core files + install.
installed=0
for _ in $(seq 1 80); do
  if wpcli core is-installed >/dev/null 2>&1; then installed=1; break; fi
  if wpcli core version >/dev/null 2>&1; then
    if wpcli core install --url="$BASE_URL" --title="Azin E2E" \
        --admin_user=admin --admin_password="E2eAdminPass!2026" \
        --admin_email=admin@example.test --skip-email >/dev/null 2>&1; then
      installed=1; break
    fi
  fi
  sleep 3
done
check "$installed" "WordPress installed on $(basename "$COMPOSE_FILE")"
if [ "$installed" != "1" ]; then
  compose logs --tail=100 wp cli || true
  exit 1
fi

for _ in $(seq 1 20); do
  code=$(curl -sS -m 10 -o /dev/null -w '%{http_code}' "$BASE_URL/wp-json/" || true)
  [ "$code" = "200" ] && break
  sleep 2
done
check "$([ "$code" = "200" ] && echo 1 || echo 0)" "REST index reachable (HTTP $code)"

wpcli plugin activate azin-proforma-api >/dev/null 2>&1 || true
wpcli option update permalink_structure '/%postname%/' >/dev/null 2>&1 || true
wpcli rewrite flush --hard >/dev/null 2>&1 || true
active=$(wpcli plugin list --status=active --field=name 2>/dev/null | tr -d '\r')
case "$active" in *azin-proforma-api*) ok "plugin azin-proforma-api active" ;; *) bad "plugin azin-proforma-api active" "$active" ;; esac

wpcli user meta update admin azin_mobile 09120000009 >/dev/null 2>&1 || true

request_token() {
  local mobile="$1" name="$2" code resp rc
  rc=$(curl -sS -m 15 -X POST "$BASE_URL/wp-json/azin/v1/auth/request-code" \
    -H 'Content-Type: application/json' \
    -d "{\"mobile\":\"$mobile\",\"name\":\"$name\"}")
  if ! printf '%s' "$rc" | grep -q '"request_id"'; then
    echo "request-code did not return a request_id for $mobile: $(printf '%s' "$rc" | head -c 300)" >&2
    return 1
  fi
  code=$(sql_scalar "SELECT code FROM wp_azin_otp_requests WHERE mobile='$mobile' ORDER BY id DESC LIMIT 1")
  if [ -z "$code" ]; then
    echo "no OTP for $mobile; eval-out=$(docker compose -f "$COMPOSE_FILE" run --rm -T --no-deps --entrypoint wp cli eval 'global $wpdb; echo "rows=" . $wpdb->get_var("SELECT COUNT(*) FROM {$wpdb->prefix}azin_otp_requests");' 2>&1 | tr -d '\r\n')" >&2
    return 1
  fi
  resp=$(curl -fsS -X POST "$BASE_URL/wp-json/azin/v1/auth/verify-code" \
    -H 'Content-Type: application/json' \
    -d "{\"mobile\":\"$mobile\",\"code\":\"$code\"}")
  printf '%s' "$resp" | json_get "d['token']"
}

OWNER_TOKEN=$(request_token 09120000001 "مالک تست")
OTHER_TOKEN=$(request_token 09120000002 "کاربر دیگر")
check "$([ ${#OWNER_TOKEN} -eq 64 ] && echo 1 || echo 0)" "owner OTP login issues a 64-hex token"
check "$([ ${#OTHER_TOKEN} -eq 64 ] && echo 1 || echo 0)" "second OTP user login issues a 64-hex token"

# A valid 1x1 PNG (passes getimagesize / MIME checks).
python3 - <<'PY'
import base64
open('/tmp/azin-report.png', 'wb').write(base64.b64decode(
    'iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAQAAAC1HAwCAAAAC0lEQVR42mP8/x8AAwMCAO+JdS0AAAAASUVORK5CYII='))
PY
file /tmp/azin-report.png | grep -q "PNG image" || { echo "test PNG invalid"; exit 1; }

REPORT_JSON=$(curl -fsS -X POST "$BASE_URL/wp-json/azin/v1/reports" \
  -H "Authorization: Bearer $OWNER_TOKEN" \
  -F "error_type=ocr_wrong" \
  -F "description=E2E privacy test report $(date +%s)" \
  -F "consent_to_dataset=1" \
  -F "image=@/tmp/azin-report.png;type=image/png")
REPORT_ID=$(printf '%s' "$REPORT_JSON" | json_get "d['id']")
check "$([ "${REPORT_ID:-0}" -gt 0 ] && echo 1 || echo 0)" "report created with image (id=$REPORT_ID)" "$REPORT_JSON"

IMAGE_PATH=$(sql_scalar "SELECT image_path FROM wp_azin_user_reports WHERE id=$REPORT_ID")
case "$IMAGE_PATH" in
  private-reports/*) ok "new report image uses outside-webroot storage key ($IMAGE_PATH)" ;;
  *) bad "new report image uses outside-webroot storage key" "got [$IMAGE_PATH]" ;;
esac
IMAGE_NAME=$(basename "$IMAGE_PATH")
PRIV_DIR=$(wpcli eval 'echo Azin_Reports::private_reports_dir();' | tr -d '\r\n')
echo "private dir: $PRIV_DIR"
case "$PRIV_DIR" in
  /var/www/html*) bad "private dir is outside web root" "got $PRIV_DIR" ;;
  /*) ok "private dir is outside web root ($PRIV_DIR)" ;;
  *) bad "private dir is outside web root" "got [$PRIV_DIR]" ;;
esac
FOUND=$(wpcli eval "echo is_file(Azin_Reports::image_abs_path('$IMAGE_PATH')) ? 'yes' : 'no';" | tr -d '\r\n')
check "$([ "$FOUND" = "yes" ] && echo 1 || echo 0)" "stored file resolves through image_abs_path"

expect_denied() {
  local label="$1" url="$2" code
  code=$(curl -sS -m 15 -o /tmp/azin-resp.bin -w '%{http_code}' --path-as-is "$url" || true)
  case "$code" in
    401|403|404) ok "$label (HTTP $code)" ;;
    *) bad "$label" "got HTTP $code for $url" ;;
  esac
}

expect_denied "direct uploads URL for stored report image is rejected" \
  "$BASE_URL/wp-content/uploads/azin-proforma/private/reports/$IMAGE_NAME"
expect_denied "direct sibling azin-private URL is rejected" \
  "$BASE_URL/azin-private/reports/$IMAGE_NAME"
expect_denied "path traversal above web root is rejected" \
  "$BASE_URL/wp-content/plugins/azin-proforma-api/../../../../azin-private/reports/$IMAGE_NAME"
expect_denied "private uploads directory listing is rejected" \
  "$BASE_URL/wp-content/uploads/azin-proforma/private/reports/"

# Defence-in-depth canary in the uploads fallback directory: .htaccess on
# Apache, location deny on Nginx (our Nginx config includes the published rule).
compose exec -T wp bash -c 'echo canary > /var/www/html/wp-content/uploads/azin-proforma/private/reports/canary.txt' 2>/dev/null || true
expect_denied "canary in uploads fallback directory is denied" \
  "$BASE_URL/wp-content/uploads/azin-proforma/private/reports/canary.txt"
compose exec -T wp rm -f /var/www/html/wp-content/uploads/azin-proforma/private/reports/canary.txt 2>/dev/null || true

code=$(curl -sS -m 15 -o /dev/null -w '%{http_code}' "$BASE_URL/wp-json/azin/v1/reports/image/$REPORT_ID" || true)
case "$code" in 401|403) ok "report image endpoint rejects anonymous access (HTTP $code)" ;; *) bad "report image endpoint rejects anonymous access" "got $code" ;; esac

code=$(curl -sS -m 15 -o /dev/null -w '%{http_code}' -H "Authorization: Bearer $OTHER_TOKEN" \
  "$BASE_URL/wp-json/azin/v1/reports/image/$REPORT_ID" || true)
check "$([ "$code" = "404" ] && echo 1 || echo 0)" "report image endpoint hides image from other users (HTTP $code)"

code=$(curl -sS -m 15 -o /dev/null -w '%{http_code}' -H "Authorization: Bearer $OTHER_TOKEN" \
  "$BASE_URL/wp-json/azin/v1/reports/$REPORT_ID" || true)
check "$([ "$code" = "404" ] && echo 1 || echo 0)" "report JSON hidden from other users (HTTP $code)"

code=$(curl -sS -m 15 -o /tmp/azin-fetched.png -w '%{http_code}' -H "Authorization: Bearer $OWNER_TOKEN" \
  "$BASE_URL/wp-json/azin/v1/reports/image/$REPORT_ID" || true)
check "$([ "$code" = "200" ] && cmp -s /tmp/azin-report.png /tmp/azin-fetched.png && echo 1 || echo 0)" \
  "owner downloads exact image bytes via authenticated endpoint (HTTP $code)"

LIST_OTHER=$(curl -fsS -H "Authorization: Bearer $OTHER_TOKEN" "$BASE_URL/wp-json/azin/v1/reports" | json_get "len(d['items'])")
check "$([ "$LIST_OTHER" = "0" ] && echo 1 || echo 0)" "other user's report list does not include owner report"
LIST_OWNER=$(curl -fsS -H "Authorization: Bearer $OWNER_TOKEN" "$BASE_URL/wp-json/azin/v1/reports" | json_get "len(d['items'])")
check "$([ "$LIST_OWNER" -ge 1 ] && echo 1 || echo 0)" "owner's report list includes the report"

echo
echo "RESULT $(basename "$COMPOSE_FILE"): PASS=$PASS FAIL=$FAIL"
[ "$FAIL" -eq 0 ]
