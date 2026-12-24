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

		dbDelta( $invoices_sql );
		dbDelta( $otp_sql );
		dbDelta( $leads_sql );
		dbDelta( $notifications_sql );
		dbDelta( $ocr_sql );
		dbDelta( $idem_sql );
		dbDelta( $price_versions_sql );
		dbDelta( $orders_sql );
		dbDelta( $order_history_sql );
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
		return $pdfs && $mods;
	}
}
