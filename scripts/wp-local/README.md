# Isolated local WordPress harness (`scripts/wp-local/`)

Runs the real `azin-proforma-api` plugin + drop-in on a throw-away local
WordPress (SQLite, `127.0.0.1:8099`) so REST/import/OTP behaviour can be
tested with real execution - never against the live site.

## Requirements

- PHP >= 8.2 with `pdo_sqlite`, `sqlite3` (**SQLite >= 3.37**; the bundled
  `php81` has 3.36 and does **not** work with the drop-in), `curl`, `mbstring`,
  `dom`, `xmlwriter`.
- WordPress core + `sqlite-database-integration` drop-in (already present in
  the local `_work/wplocal` tree; not shipped in this repo).
- Node >= 18 (test script uses global `fetch`).

## Layout

| File | Purpose |
| --- | --- |
| `schema.php` | Phase 1: `SHORTINIT` -> creates the 12 core tables + `siteurl` seed. Run once. |
| `bootstrap.php` | Phase 2: populate options/roles, admin `id=1` + customers, activate plugin -> 9 `wp_azin_*` tables. Idempotent. |
| `localadmin.php` | `mobile <num> [uid]` / `otp <num>` / `expire <num>` / `reset` helper (reads/writes the local DB only); `invoice <id>` / `invoices` print the RAW stored columns + SHA-256 of `items_json`/`meta_json` so a test can prove byte-for-byte immutability. |
| `t1_2d_price_versions_local.mjs` | T1.2d: real REST import of PL1405-08 via real admin OTP token (38 checks). Refuses non-`127.0.0.1` base URLs. |
| `t1_1c_otp_lockout_local.mjs` | T1.1c: OTP one-time use, attempt counter, lock-out, expiry, rate limit, session (18 checks). |
| `t1_3c_totals_parity_local.php` | T1.3c: feeds the 31 oracle scenarios to the real plugin rounding helpers (`php t1_3c_totals_parity_local.php app/test/fixtures/t1_3c_totals.json`). |
| `t1_4_invoice_integrity_local.mjs` | T1.4b/c/d: snapshot, immutability (PATCH/PUT/DELETE 409), revision chain, server-owned numbering, Idempotency-Key replay/conflict, path-traversal labels (56 checks). Needs the bundled `catalog.iran-ettehad*.json` next to the plugin (`AZIN_BUNDLED08`/`AZIN_BUNDLED02` override). |
| `t1_4a_cross_totals_php.php` | T1.4a layer 1+2: replays the 1,065-case independent oracle fixture (`app/test/fixtures/t1_4a_cross_totals.json`, seed 20261225) through the real rounding helpers **and** the real `prepare_invoice()` (draft mode via a test subclass). No server needed: `php scripts\wp-local\t1_4a_cross_totals_php.php` → 2,072 PASS / 0 FAIL, 58 inputs rejected by contract. |
| `t1_4a_cross_totals_rest_local.mjs` | T1.4a layer 3: 110 accepted oracle cases (60 edge + 50 random) as real `POST /invoices` on WP local, server totals vs oracle → 0 divergence; plus the contract rejections (qty 0, tax <0 / >100, shipping <0 → 400) and the fractional-quantity finding (F-11). Needs the running server. |

## Bootstrap sequence

The three PHP files use `__DIR__` to locate `wordpress/wp-load.php`, so copy
them into the harness root (the directory that contains `wordpress/`) first.
Then, from the repo root:

```powershell
$env:PHP = 'C:\dev\php\bin\php.exe'   # 8.3, SQLite 3.54
$env:WPLOCAL = 'C:\important_mohsen\_work\wplocal'
Copy-Item scripts\wp-local\*.php $env:WPLOCAL -Force
& $env:PHP "$env:WPLOCAL\schema.php"
& $env:PHP "$env:WPLOCAL\schema.php"   # second run must report "already installed"
& $env:PHP "$env:WPLOCAL\bootstrap.php"
# start server (keep running):
& $env:PHP -S 127.0.0.1:8099 -t "$env:WPLOCAL\wordpress"
# in another shell:
node scripts\wp-local\t1_2d_price_versions_local.mjs
```

After editing plugin code in the repo (`backend/wordpress-plugin/`), copy the
changed file(s) into the harness plugin dir
(`_work/wplocal/wordpress/wp-content/plugins/azin-proforma-api/`) and re-run
the script. The script itself calls `reset` first, so it is self-contained.

## Admin credentials in the harness

`bootstrap.php` reads the admin password from `AZIN_LOCAL_ADMIN_PASS` env, or
generates a random one and prints it once. The test script never uses it (it
goes through the real OTP flow). No secret is stored in this directory.
