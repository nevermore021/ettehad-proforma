# Pure-PHP unit harness (no WordPress)

Local-only tests for pure helpers added/used in Backend V2. They do **not**
boot WordPress, touch a database, or call the live site.

```powershell
C:\dev\tools\php81\php.exe scripts\php-unit\run.php
# expected: PASS: 110  FAIL: 0   (exit 0)
```

Files:

- `bootstrap.php` — minimal stubs (`WP_Error`, `apply_filters`, options,
  `rest_url`, `add_query_arg`, sanitizers, …) and requires the six plugin
  classes under test. It is **not** a WordPress bootstrap and must not be
  loaded in production.
- `run.php` — 110 assertions grouped by area:
  - invoice integer rounding helpers (`Azin_Invoices::round_percent_of_amount`,
    `round_bps_of_amount`) incl. half-up vectors, 2000 independent vectors and
    large-value overflow safety;
  - `Azin_Price_Versions::normalize_price` (Persian digits, grouped thousands
    separators, `.0`, Excel scientific notation, negative/fraction/decimal
    comma rejection) and size/unit validation;
  - header alias mapping (`map_headers`), price-column resolution
    (`resolve_price_columns`), duplicate header/price-key detection;
  - CSV parsing (quotes, BOM, delimiter detection) and XLSX parsing
    (ZipArchive + DOMDocument, shared/inline strings, numeric cells, sparse
    rows, corrupt ZIP / unsafe XML rejection);
  - `build_import_plan`: valid wide + long formats, generic `price`, Persian
    prices, diff counts/changed_prices, base metadata/variant preservation,
    invalid-row error codes, required columns, default warnings, PDF rejection
    (pasted and uploaded), duplicate variant/price errors;
  - SMS bridge (`Azin_SMS`): disabled default, enabled-without-provider,
    provider ok/WP_Error/exception/`ok:false`, key redaction/context,
    `Azin_OTP_Delivery::summary_for_api` + `public_message`;
  - verify tokens (`Azin_Orders`): HMAC-SHA256(`id|number`, secret), computed
    `meta.verify_token`/`verify_url` only for issued+current rows, no mutation
    of the input array, lazy secret generation (64 hex, stable, `autoload=no`).
  - price-list snapshot meta (`Azin_Catalog::invoice_snapshot_meta`): bundled
    iran-ettehad/azin fields, client-version match, unknown brand → null,
    fallback to active, archived DB version snapshot (sha/version id/validity),
    filterable `seller_name`.

What is **not** covered here: WordPress REST dispatch, `$wpdb`/dbDelta,
transactions/locks, admin page rendering, real XLSX files from Excel,
concurrency and any live HTTP. Those need a WordPress test environment or the
lead-run `scripts/backend-test-v2.mjs`.
