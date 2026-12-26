#!/usr/bin/env bash
# Live DB upgrade + backup/restore test: plugin 1.1.0 (tag v1.0.0) -> current 2.x (DB 2.1.0).
#
# Real WordPress + MySQL. Seeds a legacy customer + issued invoice with the
# OLD plugin code, takes a real DB dump + uploads archive, upgrades the
# plugin, verifies old rows are byte-for-byte intact and migration is
# idempotent, then mutates data, restores the backup and verifies recovery.
#
# Env: DB_NAME, DB_USER, DB_PASS, DB_HOST, SITE_URL (default http://127.0.0.1:8080).
set -euo pipefail

WP_DIR="${WP_DIR:-/tmp/azin-wp}"
SITE_URL="${SITE_URL:-http://127.0.0.1:8080}"
DB_NAME="${DB_NAME:-wordpress}"
DB_USER="${DB_USER:-wordpress}"
DB_PASS="${DB_PASS:-wordpress}"
DB_HOST="${DB_HOST:-127.0.0.1}"
PLUGIN_SLUG="azin-proforma-api"
PLUGIN_DIR="$WP_DIR/wp-content/plugins/$PLUGIN_SLUG"

PASS=0
FAIL=0
ok()  { PASS=$((PASS + 1)); echo "PASS $1"; }
bad() { FAIL=$((FAIL + 1)); echo "FAIL $1 ${2:-}"; }
check() { if [ "$1" = "1" ]; then ok "$2"; else bad "$2" "${3:-}"; fi; }

wpc() { wp --path="$WP_DIR" --allow-root "$@"; }

echo "== Install WordPress =="
mkdir -p "$WP_DIR"
if [ ! -f "$WP_DIR/wp-includes/version.php" ]; then
  wpc core download --quiet
fi
if [ ! -f "$WP_DIR/wp-config.php" ]; then
  wpc config create --dbname="$DB_NAME" --dbuser="$DB_USER" --dbpass="$DB_PASS" --dbhost="$DB_HOST" --skip-check --quiet
fi
if ! wpc core is-installed >/dev/null 2>&1; then
  wpc core install --url="$SITE_URL" --title="Azin Upgrade Test" --admin_user=admin \
    --admin_password="UpgradeAdminPass!2026" --admin_email=admin@example.test --skip-email --quiet
fi
wpc option update permalink_structure '/%postname%/' >/dev/null || true

echo "== Install legacy plugin 1.1.0 from tag v1.0.0 =="
OLD_DIR=/tmp/azin-old-v1
rm -rf "$OLD_DIR" "$PLUGIN_DIR"
mkdir -p "$OLD_DIR"
git archive v1.0.0 backend/wordpress-plugin | tar -x -C "$OLD_DIR"
cp -R "$OLD_DIR/backend/wordpress-plugin" "$PLUGIN_DIR"
wpc plugin activate "$PLUGIN_SLUG" >/dev/null
OLD_DB_VER=$(wpc option get azin_db_version 2>/dev/null | tr -d '\r\n ')
OLD_PLUGIN_VER=$(wpc eval 'echo defined("AZIN_PROFORMA_VERSION") ? AZIN_PROFORMA_VERSION : "";' | tr -d '\r\n')
check "$([ "$OLD_DB_VER" = "1.1.0" ] && echo 1 || echo 0)" "legacy plugin activated with azin_db_version=1.1.0 (got $OLD_DB_VER, plugin $OLD_PLUGIN_VER)"
OLD_TABLES=$(wpc db query "SHOW TABLES LIKE 'wp_azin_%'" --skip-column-names | wc -l | tr -d ' ')
check "$([ "$OLD_TABLES" -ge 6 ] && echo 1 || echo 0)" "legacy schema created $OLD_TABLES azin tables"

echo "== Seed legacy data (customer + issued invoice) =="
LEGACY_UID=$(wpc user create legacy_customer legacy@example.test --role=azin_customer --user_pass='LegacyPass!2026' --porcelain | tr -d '\r\n')
wpc user meta update "$LEGACY_UID" azin_mobile 09121110001 >/dev/null
wpc eval '
global $wpdb;
$u = get_user_by("login", "legacy_customer");
$now = current_time("mysql");
$ok = $wpdb->insert(Azin_DB::invoices_table(), array(
  "user_id" => (int) $u->ID,
  "number" => "AZ-20261001-0001",
  "status" => "issued",
  "currency" => "IRT",
  "brand_id" => "iran-ettehad",
  "brand_name" => "ایران اتصال",
  "price_list_version" => "1",
  "customer_name" => "مشتری قدیمی",
  "customer_phone" => "09121110001",
  "customer_address" => "تهران، خیابان قدیمی",
  "items_json" => wp_json_encode(array(array("name" => "زانو ۹۰ درجه ۲ اینچ", "size" => "2", "qty" => 3, "unit_price" => 100000, "total" => 300000))),
  "subtotal" => 300000,
  "discount_value" => 0,
  "discount_type" => "amount",
  "discount_amount" => 0,
  "shipping" => 0,
  "tax_percent" => 9,
  "tax_amount" => 27000,
  "total" => 327000,
  "notes" => "legacy issued invoice",
  "valid_until" => "2026-10-31",
  "source" => "manual",
  "pdf_url" => "",
  "meta_json" => wp_json_encode(array("legacy" => true)),
  "created_at" => $now,
  "updated_at" => $now,
));
echo $ok ? "seeded" : "seed_failed:" . $wpdb->last_error;
' | tee /tmp/seed.out
grep -q "seeded" /tmp/seed.out && ok "legacy invoice row inserted with v1.1.0 schema" || { echo "cannot seed legacy invoice"; exit 1; }

INV_HASH_QUERY="SELECT MD5(CONCAT_WS('|',id,user_id,number,status,customer_name,customer_phone,customer_address,subtotal,total,items_json,created_at)) FROM wp_azin_invoices WHERE number='AZ-20261001-0001'"
BEFORE_INV_HASH=$(wpc db query "$INV_HASH_QUERY" --skip-column-names | tr -d '\r\n ')
INV_META_QUERY="SELECT MD5(CONCAT_WS('|',discount_amount,shipping,tax_percent,tax_amount,notes,valid_until,meta_json)) FROM wp_azin_invoices WHERE number='AZ-20261001-0001'"
BEFORE_META_HASH=$(wpc db query "$INV_META_QUERY" --skip-column-names | tr -d '\r\n ')
BEFORE_USERS=$(wpc user list --format=count | tr -d '\r\n ')
BEFORE_INVOICES=$(wpc db query "SELECT COUNT(*) FROM wp_azin_invoices" --skip-column-names | tr -d '\r\n ')
echo "before: invoice_hash=$BEFORE_INV_HASH meta_hash=$BEFORE_META_HASH users=$BEFORE_USERS invoices=$BEFORE_INVOICES"

echo "== Backup DB + uploads =="
wpc db export /tmp/azin-backup.sql --quiet
tar -czf /tmp/azin-uploads-backup.tar.gz -C "$WP_DIR/wp-content" uploads
sha256sum /tmp/azin-backup.sql /tmp/azin-uploads-backup.tar.gz | tee /tmp/backup-sha256.txt
test -s /tmp/azin-backup.sql && ok "DB backup dump created ($(wc -c < /tmp/azin-backup.sql) bytes)" || bad "DB backup dump created"
test -s /tmp/azin-uploads-backup.tar.gz && ok "uploads backup archive created" || bad "uploads backup archive created"
SONG_MARKER="$WP_DIR/wp-content/uploads/azin-proforma/legacy-backup-marker.txt"
echo "keep-me" > "$SONG_MARKER"

echo "== Upgrade to current plugin (v1.1.0 -> 2.x, DB 2.1.0) =="
rm -rf "$PLUGIN_DIR"
cp -R backend/wordpress-plugin "$PLUGIN_DIR"
UPGRADED_DB_VER=$(wpc eval 'Azin_DB::maybe_upgrade(); echo get_option("azin_db_version");' | tr -d '\r\n')
check "$([ "$UPGRADED_DB_VER" = "2.1.0" ] && echo 1 || echo 0)" "maybe_upgrade brings DB to 2.1.0 (got $UPGRADED_DB_VER)"

TABLES=$(wpc db query "SHOW TABLES LIKE 'wp_azin_%'" --skip-column-names | tr -d '\r')
for t in user_reports lab_samples lab_runs price_versions orders order_status_history; do
  case "$TABLES" in *"wp_azin_$t"*) ok "new table wp_azin_$t exists" ;; *) bad "new table wp_azin_$t exists" ;; esac
done
COLS=$(wpc db query "SHOW COLUMNS FROM wp_azin_invoices" --skip-column-names | awk '{print $1}' | tr '\n' ' ')
case "$COLS" in *revision*) ok "invoice revision column added" ;; *) bad "invoice revision column added" ;; esac
case "$COLS" in *root_invoice_id*) ok "invoice root_invoice_id column added" ;; *) bad "invoice root_invoice_id column added" ;; esac

AFTER_INV_HASH=$(wpc db query "$INV_HASH_QUERY" --skip-column-names | tr -d '\r\n ')
AFTER_META_HASH=$(wpc db query "$INV_META_QUERY" --skip-column-names | tr -d '\r\n ')
AFTER_USERS=$(wpc user list --format=count | tr -d '\r\n ')
AFTER_INVOICES=$(wpc db query "SELECT COUNT(*) FROM wp_azin_invoices" --skip-column-names | tr -d '\r\n ')
check "$([ "$AFTER_INV_HASH" = "$BEFORE_INV_HASH" ] && echo 1 || echo 0)" "legacy invoice core fields unchanged after upgrade"
check "$([ "$AFTER_META_HASH" = "$BEFORE_META_HASH" ] && echo 1 || echo 0)" "legacy invoice money/notes/meta unchanged after upgrade"
check "$([ "$AFTER_USERS" = "$BEFORE_USERS" ] && echo 1 || echo 0)" "user count unchanged ($BEFORE_USERS -> $AFTER_USERS)"
check "$([ "$AFTER_INVOICES" = "$BEFORE_INVOICES" ] && echo 1 || echo 0)" "invoice count unchanged ($BEFORE_INVOICES -> $AFTER_INVOICES)"
check "$(wpc user get legacy_customer --field=user_login 2>/dev/null | grep -q legacy_customer && echo 1 || echo 0)" "legacy customer login still works"
MOBILE=$(wpc user meta get legacy_customer azin_mobile | tr -d '\r\n ')
check "$([ "$MOBILE" = "09121110001" ] && echo 1 || echo 0)" "legacy user meta intact"
ROW=$(wpc eval '$r=$wpdb->get_row("SELECT number,total,customer_name,revision,root_invoice_id,status FROM wp_azin_invoices WHERE number=\"AZ-20261001-0001\""); echo $r->number."|".$r->total."|".$r->customer_name."|rev=".$r->revision."|root=".$r->root_invoice_id."|".$r->status;' | tr -d '\r\n')
echo "migrated row: $ROW"
case "$ROW" in "AZ-20261001-0001|327000|مشتری قدیمی|"*) ok "migrated invoice readable with new columns" ;; *) bad "migrated invoice readable with new columns" "$ROW" ;; esac

echo "== Idempotency: second maybe_upgrade must not duplicate/change data =="
wpc eval 'Azin_DB::maybe_upgrade(); echo get_option("azin_db_version");' >/dev/null
SECOND_INV_HASH=$(wpc db query "$INV_HASH_QUERY" --skip-column-names | tr -d '\r\n ')
SECOND_INVOICES=$(wpc db query "SELECT COUNT(*) FROM wp_azin_invoices" --skip-column-names | tr -d '\r\n ')
check "$([ "$SECOND_INV_HASH" = "$BEFORE_INV_HASH" ] && echo 1 || echo 0)" "second maybe_upgrade leaves invoice unchanged"
check "$([ "$SECOND_INVOICES" = "$BEFORE_INVOICES" ] && echo 1 || echo 0)" "second maybe_upgrade does not duplicate rows"

echo "== Mutate data, then restore DB + uploads backup =="
wpc db query "UPDATE wp_azin_invoices SET total=1, customer_name='CORRUPTED' WHERE number='AZ-20261001-0001'"
wpc db query "DELETE FROM wp_azin_notifications"
rm -f "$SONG_MARKER"
MUTATED_TOTAL=$(wpc db query "SELECT total FROM wp_azin_invoices WHERE number='AZ-20261001-0001'" --skip-column-names | tr -d '\r\n ')
check "$([ "$MUTATED_TOTAL" = "1" ] && echo 1 || echo 0)" "mutation applied (total=$MUTATED_TOTAL)"

wpc db import /tmp/azin-backup.sql --quiet
tar -xzf /tmp/azin-uploads-backup.tar.gz -C "$WP_DIR/wp-content"
RESTORED_TOTAL=$(wpc db query "SELECT total FROM wp_azin_invoices WHERE number='AZ-20261001-0001'" --skip-column-names | tr -d '\r\n ')
RESTORED_NAME=$(wpc eval '$r=$wpdb->get_row("SELECT customer_name FROM wp_azin_invoices WHERE number=\"AZ-20261001-0001\""); echo $r ? $r->customer_name : "";' | tr -d '\r\n')
RESTORED_HASH=$(wpc db query "$INV_HASH_QUERY" --skip-column-names | tr -d '\r\n ')
check "$([ "$RESTORED_TOTAL" = "327000" ] && echo 1 || echo 0)" "restore recovers invoice total (got $RESTORED_TOTAL)"
check "$([ "$RESTORED_NAME" = "مشتری قدیمی" ] && echo 1 || echo 0)" "restore recovers invoice customer name"
check "$([ "$RESTORED_HASH" = "$BEFORE_INV_HASH" ] && echo 1 || echo 0)" "restore recovers exact invoice row hash"
test -f "$SONG_MARKER" && ok "restore recovers uploads file" || bad "restore recovers uploads file"

# The restored DB is the 1.1.0 backup; current plugin code auto-upgrades it.
RESTORED_DB_VER=$(wpc eval 'Azin_DB::maybe_upgrade(); echo get_option("azin_db_version");' | tr -d '\r\n')
check "$([ "$RESTORED_DB_VER" = "2.1.0" ] && echo 1 || echo 0)" "restored 1.1.0 DB upgrades cleanly to 2.1.0 again (got $RESTORED_DB_VER)"
FINAL_HASH=$(wpc db query "$INV_HASH_QUERY" --skip-column-names | tr -d '\r\n ')
check "$([ "$FINAL_HASH" = "$BEFORE_INV_HASH" ] && echo 1 || echo 0)" "restored+upgraded invoice hash still matches original"

echo
echo "RESULT db_upgrade_restore: PASS=$PASS FAIL=$FAIL"
[ "$FAIL" -eq 0 ]
