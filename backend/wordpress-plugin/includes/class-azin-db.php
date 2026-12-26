<?php
/**
 * Database schema, roles and activation routines.
 *
 * @package Azin_Proforma
 */

defined( 'ABSPATH' ) || exit;

/**
 * Database helpers.
 */
class Azin_DB {

	const DB_OPTION = 'azin_db_version';

	/**
	 * Full table name for a plugin table.
	 *
	 * @param string $name Short name, e.g. `invoices`.
	 * @return string
	 */
	public static function table( $name ) {
		global $wpdb;
		return $wpdb->prefix . 'azin_' . (string) $name;
	}

	/**
	 * Invoices table name.
	 *
	 * @return string
	 */
	public static function invoices_table() {
		return self::table( 'invoices' );
	}

	/**
	 * OTP requests table name.
	 *
	 * @return string
	 */
	public static function otp_table() {
		return self::table( 'otp_requests' );
	}

	/**
	 * Idempotency ledger for invoice creation (V2).
	 *
	 * @return string
	 */
	public static function idempotency_table() {
		return self::table( 'idempotency' );
	}

	/**
	 * Versioned price lists table name (V2).
	 *
	 * @return string
	 */
	public static function price_versions_table() {
		return self::table( 'price_versions' );
	}

	/**
	 * Orders table name (V2).
	 *
	 * @return string
	 */
	public static function orders_table() {
		return self::table( 'orders' );
	}

	/**
	 * Append-only order status history table name (V2).
	 *
	 * @return string
	 */
	public static function order_history_table() {
		return self::table( 'order_status_history' );
	}

	/**
	 * User reports table name (V2 report center).
	 *
	 * @return string
	 */
	public static function reports_table() {
		return self::table( 'user_reports' );
	}

	/**
	 * AI lab samples table name (V2).
	 *
	 * @return string
	 */
	public static function lab_samples_table() {
		return self::table( 'lab_samples' );
	}

	/**
	 * AI lab benchmark runs table name (V2).
	 *
	 * @return string
	 */
	public static function lab_runs_table() {
		return self::table( 'lab_runs' );
	}

	/**
	 * Report status/audit events table name (V2 report history).
	 *
	 * @return string
	 */
	public static function report_events_table() {
		return self::table( 'report_events' );
	}

	/**
	 * Custom sizes table name (off-catalog customer sizes).
	 *
	 * @return string
	 */
	public static function custom_sizes_table() {
		return self::table( 'custom_sizes' );
	}

	/**
	 * Activation routine. Safe to run on reactivation.
	 *
	 * @return void
	 */
	public static function activate() {
		self::create_tables();
		self::ensure_role();
		self::seed_settings();
		self::ensure_upload_dirs();
		update_option( self::DB_OPTION, AZIN_PROFORMA_DB_VERSION );
	}

	/**
	 * Run activation when the stored schema version is missing or outdated.
	 *
	 * @return void
	 */
	public static function maybe_upgrade() {
		if ( get_option( self::DB_OPTION ) !== AZIN_PROFORMA_DB_VERSION ) {
			self::activate();
		}
	}

	/**
	 * Create/update plugin tables with dbDelta.
	 *
	 * @return void
	 */
	public static function create_tables() {
		global $wpdb;
		require_once ABSPATH . 'wp-admin/includes/upgrade.php';

		$charset_collate = $wpdb->get_charset_collate();
		$invoices        = self::invoices_table();
		$otp             = self::otp_table();
		$leads           = self::table( 'contact_requests' );
		$notifications   = self::table( 'notifications' );
		$ocr             = self::table( 'ocr_jobs' );
		$idem            = self::idempotency_table();
		$price_versions  = self::price_versions_table();
		$orders          = self::orders_table();
		$order_history   = self::order_history_table();
		$reports         = self::reports_table();
		$lab_samples     = self::lab_samples_table();
		$lab_runs        = self::lab_runs_table();
		$report_events   = self::report_events_table();
		$custom_sizes    = self::custom_sizes_table();

		$invoices_sql = "CREATE TABLE {$invoices} (
  id BIGINT UNSIGNED NOT NULL AUTO_INCREMENT,
  user_id BIGINT UNSIGNED NOT NULL,
  number VARCHAR(64) NOT NULL DEFAULT '',
  status VARCHAR(20) NOT NULL DEFAULT 'issued',
  currency VARCHAR(8) NOT NULL DEFAULT 'IRT',
  brand_id VARCHAR(64) NOT NULL DEFAULT '',
  brand_name VARCHAR(190) NOT NULL DEFAULT '',
  price_list_version VARCHAR(64) NOT NULL DEFAULT '',
  customer_name VARCHAR(190) NOT NULL,
  customer_phone VARCHAR(40) NOT NULL DEFAULT '',
  customer_address TEXT NULL,
  items_json LONGTEXT NOT NULL,
  subtotal BIGINT NOT NULL DEFAULT 0,
  discount_value BIGINT NOT NULL DEFAULT 0,
  discount_type VARCHAR(10) NOT NULL DEFAULT 'amount',
  discount_amount BIGINT NOT NULL DEFAULT 0,
  shipping BIGINT NOT NULL DEFAULT 0,
  tax_percent DECIMAL(5,2) NOT NULL DEFAULT 0,
  tax_amount BIGINT NOT NULL DEFAULT 0,
  total BIGINT NOT NULL DEFAULT 0,
  notes TEXT NULL,
  valid_until DATE NULL,
  source VARCHAR(20) NOT NULL DEFAULT 'manual',
  pdf_url VARCHAR(500) NOT NULL DEFAULT '',
  meta_json LONGTEXT NULL,
  revision INT UNSIGNED NOT NULL DEFAULT 1,
  root_invoice_id BIGINT UNSIGNED NOT NULL DEFAULT 0,
  supersedes_id BIGINT UNSIGNED NOT NULL DEFAULT 0,
  is_current TINYINT(1) NOT NULL DEFAULT 1,
  issued_at DATETIME NULL,
  locked_at DATETIME NULL,
  created_at DATETIME NOT NULL,
  updated_at DATETIME NOT NULL,
  PRIMARY KEY  (id),
  KEY user_id (user_id),
  KEY created_at (created_at),
  KEY status (status),
  KEY root_invoice_id (root_invoice_id),
  KEY is_current (is_current)
) ENGINE=InnoDB {$charset_collate};";

		$otp_sql = "CREATE TABLE {$otp} (
  id BIGINT UNSIGNED NOT NULL AUTO_INCREMENT,
  mobile VARCHAR(20) NOT NULL,
  name VARCHAR(190) NOT NULL DEFAULT '',
  code VARCHAR(10) NOT NULL,
  status VARCHAR(20) NOT NULL DEFAULT 'pending',
  attempts TINYINT UNSIGNED NOT NULL DEFAULT 0,
  user_id BIGINT UNSIGNED NOT NULL DEFAULT 0,
  ip_hash VARCHAR(64) NOT NULL DEFAULT '',
  created_at DATETIME NOT NULL,
  expires_at DATETIME NOT NULL,
  verified_at DATETIME NULL,
  delivery_status TEXT NULL,
  PRIMARY KEY  (id),
  KEY mobile (mobile),
  KEY status (status),
  KEY expires_at (expires_at),
  KEY created_at (created_at)
) ENGINE=InnoDB {$charset_collate};";

		$idem_sql = "CREATE TABLE {$idem} (
  id BIGINT UNSIGNED NOT NULL AUTO_INCREMENT,
  user_id BIGINT UNSIGNED NOT NULL,
  scope VARCHAR(40) NOT NULL,
  idem_key VARCHAR(190) NOT NULL,
  request_hash CHAR(64) NOT NULL,
  resource_id BIGINT UNSIGNED NOT NULL DEFAULT 0,
  created_at DATETIME NOT NULL,
  PRIMARY KEY  (id),
  UNIQUE KEY uniq_user_scope_key (user_id, scope, idem_key),
  KEY resource_id (resource_id)
) ENGINE=InnoDB {$charset_collate};";

		$leads_sql = "CREATE TABLE {$leads} (
  id BIGINT UNSIGNED NOT NULL AUTO_INCREMENT,
  user_id BIGINT UNSIGNED NULL,
  mobile VARCHAR(20) NOT NULL,
  name VARCHAR(190) NOT NULL DEFAULT '',
  brand VARCHAR(40) NOT NULL DEFAULT '',
  brand_name VARCHAR(190) NOT NULL DEFAULT '',
  channel VARCHAR(20) NOT NULL,
  note TEXT NULL,
  consent TINYINT(1) NOT NULL DEFAULT 0,
  status VARCHAR(20) NOT NULL DEFAULT 'pending',
  ip_hash VARCHAR(64) NOT NULL DEFAULT '',
  created_at DATETIME NOT NULL,
  updated_at DATETIME NOT NULL,
  PRIMARY KEY  (id),
  KEY mobile (mobile),
  KEY status (status),
  KEY created_at (created_at),
  KEY brand (brand),
  KEY channel (channel)
) ENGINE=InnoDB {$charset_collate};";

		$notifications_sql = "CREATE TABLE {$notifications} (
  id BIGINT UNSIGNED NOT NULL AUTO_INCREMENT,
  user_id BIGINT UNSIGNED NOT NULL DEFAULT 0,
  title VARCHAR(190) NOT NULL,
  body TEXT NOT NULL,
  type VARCHAR(20) NOT NULL DEFAULT 'info',
  read_at DATETIME NULL,
  created_at DATETIME NOT NULL,
  PRIMARY KEY  (id),
  KEY user_id (user_id),
  KEY created_at (created_at)
) ENGINE=InnoDB {$charset_collate};";

		$ocr_sql = "CREATE TABLE {$ocr} (
  id BIGINT UNSIGNED NOT NULL AUTO_INCREMENT,
  user_id BIGINT UNSIGNED NOT NULL,
  source_type VARCHAR(20) NOT NULL,
  engine VARCHAR(60) NOT NULL,
  status VARCHAR(20) NOT NULL,
  confidence DECIMAL(5,2) NOT NULL DEFAULT 0,
  duration_ms INT UNSIGNED NOT NULL DEFAULT 0,
  items_count INT UNSIGNED NOT NULL DEFAULT 0,
  text_excerpt TEXT NULL,
  error TEXT NULL,
  created_at DATETIME NOT NULL,
  PRIMARY KEY  (id),
  KEY user_id (user_id),
  KEY created_at (created_at)
) ENGINE=InnoDB {$charset_collate};";

		// Price lists are immutable content once created: a new upload creates a
		// new row/version. `payload` holds normalized rows + the built catalog.
		$price_versions_sql = "CREATE TABLE {$price_versions} (
  id BIGINT UNSIGNED NOT NULL AUTO_INCREMENT,
  brand_slug VARCHAR(40) NOT NULL,
  version VARCHAR(64) NOT NULL,
  list_no VARCHAR(64) NOT NULL DEFAULT '',
  source_date VARCHAR(32) NOT NULL DEFAULT '',
  effective_from DATE NULL,
  price_valid_until DATE NULL,
  status VARCHAR(20) NOT NULL DEFAULT 'draft',
  payload LONGTEXT NOT NULL,
  source_name VARCHAR(190) NOT NULL DEFAULT '',
  source_sha256 CHAR(64) NOT NULL DEFAULT '',
  parent_version VARCHAR(64) NOT NULL DEFAULT '',
  created_by BIGINT UNSIGNED NOT NULL DEFAULT 0,
  created_at DATETIME NOT NULL,
  published_at DATETIME NULL,
  PRIMARY KEY  (id),
  UNIQUE KEY uniq_brand_version (brand_slug, version),
  KEY brand_status (brand_slug, status),
  KEY created_at (created_at)
) ENGINE=InnoDB {$charset_collate};";

		// One order per invoice revision (UNIQUE invoice_id) makes
		// POST /invoices/{id}/order idempotent at the database level.
		$orders_sql = "CREATE TABLE {$orders} (
  id BIGINT UNSIGNED NOT NULL AUTO_INCREMENT,
  order_no VARCHAR(64) NULL DEFAULT NULL,
  invoice_id BIGINT UNSIGNED NOT NULL,
  invoice_number VARCHAR(64) NOT NULL DEFAULT '',
  invoice_revision INT UNSIGNED NOT NULL DEFAULT 1,
  root_invoice_id BIGINT UNSIGNED NOT NULL DEFAULT 0,
  user_id BIGINT UNSIGNED NOT NULL,
  brand_id VARCHAR(64) NOT NULL DEFAULT '',
  brand_name VARCHAR(190) NOT NULL DEFAULT '',
  status VARCHAR(20) NOT NULL DEFAULT 'pending',
  total BIGINT NOT NULL DEFAULT 0,
  currency VARCHAR(8) NOT NULL DEFAULT 'IRT',
  order_note TEXT NULL,
  created_by BIGINT UNSIGNED NOT NULL DEFAULT 0,
  created_at DATETIME NOT NULL,
  updated_at DATETIME NOT NULL,
  PRIMARY KEY  (id),
  UNIQUE KEY uniq_order_no (order_no),
  UNIQUE KEY uniq_invoice (invoice_id),
  KEY user_id (user_id),
  KEY status (status),
  KEY created_at (created_at)
) ENGINE=InnoDB {$charset_collate};";

		$order_history_sql = "CREATE TABLE {$order_history} (
  id BIGINT UNSIGNED NOT NULL AUTO_INCREMENT,
  order_id BIGINT UNSIGNED NOT NULL,
  from_status VARCHAR(20) NOT NULL DEFAULT '',
  to_status VARCHAR(20) NOT NULL,
  actor_type VARCHAR(20) NOT NULL DEFAULT 'system',
  actor_id BIGINT UNSIGNED NOT NULL DEFAULT 0,
  note TEXT NULL,
  created_at DATETIME NOT NULL,
  PRIMARY KEY  (id),
  KEY order_id (order_id),
  KEY created_at (created_at)
) ENGINE=InnoDB {$charset_collate};";

		$reports_sql = "CREATE TABLE {$reports} (
  id BIGINT UNSIGNED NOT NULL AUTO_INCREMENT,
  user_id BIGINT UNSIGNED NOT NULL,
  mobile VARCHAR(20) NOT NULL DEFAULT '',
  page VARCHAR(190) NOT NULL DEFAULT '',
  error_type VARCHAR(30) NOT NULL DEFAULT 'other',
  description TEXT NULL,
  expected TEXT NULL,
  technical_json LONGTEXT NULL,
  device_json LONGTEXT NULL,
  image_path VARCHAR(255) NOT NULL DEFAULT '',
  image_mime VARCHAR(40) NOT NULL DEFAULT '',
  image_size BIGINT UNSIGNED NOT NULL DEFAULT 0,
  image_sha256 CHAR(64) NOT NULL DEFAULT '',
  ocr_output_json LONGTEXT NULL,
  module VARCHAR(60) NOT NULL DEFAULT '',
  status VARCHAR(20) NOT NULL DEFAULT 'new',
  assignee_id BIGINT UNSIGNED NOT NULL DEFAULT 0,
  priority VARCHAR(20) NOT NULL DEFAULT 'normal',
  cause TEXT NULL,
  corrective_action TEXT NULL,
  fixed_in_version VARCHAR(64) NOT NULL DEFAULT '',
  admin_note TEXT NULL,
  consent_to_dataset TINYINT(1) NOT NULL DEFAULT 0,
  created_at DATETIME NOT NULL,
  updated_at DATETIME NOT NULL,
  resolved_at DATETIME NULL,
  PRIMARY KEY  (id),
  KEY user_id (user_id),
  KEY status (status),
  KEY error_type (error_type),
  KEY created_at (created_at)
) ENGINE=InnoDB {$charset_collate};";

		$lab_samples_sql = "CREATE TABLE {$lab_samples} (
  id BIGINT UNSIGNED NOT NULL AUTO_INCREMENT,
  report_id BIGINT UNSIGNED NOT NULL DEFAULT 0,
  user_id BIGINT UNSIGNED NOT NULL DEFAULT 0,
  image_path VARCHAR(255) NOT NULL DEFAULT '',
  image_mime VARCHAR(40) NOT NULL DEFAULT '',
  image_sha256 CHAR(64) NOT NULL DEFAULT '',
  source_group VARCHAR(80) NOT NULL DEFAULT '',
  category VARCHAR(30) NOT NULL DEFAULT 'other',
  split VARCHAR(20) NOT NULL DEFAULT 'unassigned',
  ocr_output_json LONGTEXT NULL,
  ground_truth_json LONGTEXT NULL,
  ground_truth_status VARCHAR(20) NOT NULL DEFAULT 'pending',
  error_cause VARCHAR(190) NOT NULL DEFAULT '',
  model_version VARCHAR(100) NOT NULL DEFAULT '',
  license VARCHAR(190) NOT NULL DEFAULT '',
  consent_to_dataset TINYINT(1) NOT NULL DEFAULT 0,
  notes TEXT NULL,
  created_by BIGINT UNSIGNED NOT NULL DEFAULT 0,
  created_at DATETIME NOT NULL,
  updated_at DATETIME NOT NULL,
  PRIMARY KEY  (id),
  UNIQUE KEY report_id (report_id),
  KEY source_group (source_group),
  KEY split (split),
  KEY category (category),
  KEY ground_truth_status (ground_truth_status)
) ENGINE=InnoDB {$charset_collate};";

		$lab_runs_sql = "CREATE TABLE {$lab_runs} (
  id BIGINT UNSIGNED NOT NULL AUTO_INCREMENT,
  sample_id BIGINT UNSIGNED NOT NULL,
  engine VARCHAR(60) NOT NULL DEFAULT '',
  engine_version VARCHAR(60) NOT NULL DEFAULT '',
  metrics_json LONGTEXT NULL,
  latency_ms INT NULL,
  memory_mb INT NULL,
  cost DECIMAL(12,6) NULL,
  critical_errors INT NULL,
  evidence TEXT NULL,
  created_by BIGINT UNSIGNED NOT NULL DEFAULT 0,
  created_at DATETIME NOT NULL,
  PRIMARY KEY  (id),
  KEY sample_id (sample_id),
  KEY engine (engine),
  KEY created_at (created_at)
) ENGINE=InnoDB {$charset_collate};";

		$report_events_sql = "CREATE TABLE {$report_events} (
  id BIGINT UNSIGNED NOT NULL AUTO_INCREMENT,
  report_id BIGINT UNSIGNED NOT NULL,
  actor_id BIGINT UNSIGNED NOT NULL DEFAULT 0,
  actor_type VARCHAR(20) NOT NULL DEFAULT 'system',
  action VARCHAR(30) NOT NULL DEFAULT 'updated',
  from_status VARCHAR(20) NOT NULL DEFAULT '',
  to_status VARCHAR(20) NOT NULL DEFAULT '',
  note TEXT NULL,
  meta_json LONGTEXT NULL,
  created_at DATETIME NOT NULL,
  PRIMARY KEY  (id),
  KEY report_id (report_id),
  KEY action (action),
  KEY created_at (created_at)
) ENGINE=InnoDB {$charset_collate};";

		dbDelta( $invoices_sql );
		dbDelta( $otp_sql );
		dbDelta( $leads_sql );
		dbDelta( $notifications_sql );
		dbDelta( $ocr_sql );
		dbDelta( $idem_sql );
		dbDelta( $price_versions_sql );
		dbDelta( $orders_sql );
		dbDelta( $order_history_sql );
		dbDelta( $reports_sql );
		dbDelta( $lab_samples_sql );
		dbDelta( $lab_runs_sql );
		$custom_sizes_sql = "CREATE TABLE {$custom_sizes} (
  id BIGINT UNSIGNED NOT NULL AUTO_INCREMENT,
  user_id BIGINT UNSIGNED NOT NULL,
  original_input TEXT NOT NULL,
  normalized_key VARCHAR(191) NOT NULL DEFAULT '',
  parsed_kind VARCHAR(40) NOT NULL DEFAULT '',
  candidates_json LONGTEXT NULL,
  selected_candidate_index INT NULL,
  ambiguous TINYINT(1) NOT NULL DEFAULT 0,
  unit VARCHAR(32) NOT NULL DEFAULT '',
  value DOUBLE NULL,
  mm_equivalent DOUBLE NULL,
  inch_equivalent DOUBLE NULL,
  note TEXT NOT NULL,
  spec VARCHAR(500) NOT NULL DEFAULT '',
  source_reference VARCHAR(500) NOT NULL DEFAULT '',
  status VARCHAR(20) NOT NULL DEFAULT 'pending_review',
  reviewed_by BIGINT UNSIGNED NOT NULL DEFAULT 0,
  review_note TEXT NULL,
  admin_note TEXT NULL,
  created_at DATETIME NOT NULL,
  updated_at DATETIME NOT NULL,
  reviewed_at DATETIME NULL,
  PRIMARY KEY  (id),
  KEY user_id (user_id),
  KEY status (status),
  KEY created_at (created_at)
) ENGINE=InnoDB {$charset_collate};";

		dbDelta( $report_events_sql );
		dbDelta( $custom_sizes_sql );
	}

	/**
	 * Ensure the read-only app customer role exists.
	 *
	 * @return void
	 */
	public static function ensure_role() {
		$capabilities = array( 'read' => true );
		$role         = get_role( 'azin_customer' );
		if ( ! $role ) {
			add_role( 'azin_customer', 'مشتری آذین', $capabilities );
			return;
		}
		foreach ( array_keys( (array) $role->capabilities ) as $capability ) {
			if ( 'read' !== $capability ) {
				$role->remove_cap( $capability );
			}
		}
		$role->add_cap( 'read', true );
	}

	/**
	 * Seed default settings without overwriting an existing configuration.
	 *
	 * @return void
	 */
	public static function seed_settings() {
		$existing = get_option( 'azin_settings', null );
		$defaults = Azin_Config::default_settings();
		if ( ! is_array( $existing ) ) {
			update_option( 'azin_settings', $defaults );
			return;
		}
		$merged = array_merge( $defaults, $existing );
		if ( $merged !== $existing ) {
			update_option( 'azin_settings', $merged );
		}
	}

	/**
	 * Create the uploads directories used by the plugin.
	 *
	 * @return bool
	 */
	public static function ensure_upload_dirs() {
		$uploads = wp_upload_dir();
		if ( ! empty( $uploads['error'] ) || empty( $uploads['basedir'] ) ) {
			return false;
		}
		$base = trailingslashit( $uploads['basedir'] ) . 'azin-proforma';
		$pdfs = wp_mkdir_p( $base . '/pdfs' );
		$mods = wp_mkdir_p( $base . '/models' );
		$private = wp_mkdir_p( $base . '/private/reports' );
		if ( $private ) {
			self::write_private_deny_rules( $base . '/private' );
			self::write_private_deny_rules( $base . '/private/reports' );
		}
		return $pdfs && $mods && $private;
	}

	/**
	 * Write directory-level deny rules for private uploads. The REST endpoints
	 * stream these files after an authenticated owner/admin check; a direct
	 * HTTP request must never succeed (Apache .htaccess + empty index.php).
	 *
	 * @param string $dir Absolute directory.
	 * @return void
	 */
	public static function write_private_deny_rules( $dir ) {
		if ( ! is_dir( $dir ) ) {
			return;
		}
		$htaccess = $dir . '/.htaccess';
		if ( ! file_exists( $htaccess ) ) {
			@file_put_contents( $htaccess, "Require all denied\n<IfModule mod_authz_core.c>\n  Require all denied\n</IfModule>\n<IfModule !mod_authz_core.c>\n  Order deny,allow\n  Deny from all\n</IfModule>\n" ); // phpcs:ignore WordPress.PHP.NoSilencedErrors.Discouraged
		}
		$index = $dir . '/index.php';
		if ( ! file_exists( $index ) ) {
			@file_put_contents( $index, "<?php\n// Silence is golden.\n" ); // phpcs:ignore WordPress.PHP.NoSilencedErrors.Discouraged
		}
	}
}
