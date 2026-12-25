<?php
/**
 * Phase 1 of the local bootstrap: create the WordPress core tables through the
 * SQLite drop-in, without a full WP load.
 *
 * The sqlite-database-integration drop-in answers "DESCRIBE <missing table>"
 * with a non-empty/error result, so is_blog_installed() treats a scratch
 * install as "tables exist but are broken" and dead_db()s before wp_install()
 * can create anything.  Creating the schema up front sidesteps that path.
 *
 * The drop-in translates MySQL CREATE TABLE statements itself, so the raw
 * wp_get_db_schema() output is passed through unchanged.
 */
define( 'WP_INSTALLING', true );
define( 'SHORTINIT', true );
require_once __DIR__ . '/wordpress/wp-load.php';

require_once ABSPATH . 'wp-admin/includes/schema.php';

global $wpdb;
$existing = (array) $wpdb->get_col( 'SHOW TABLES' );
$queries  = wp_get_db_schema();
$statements = array_filter( array_map( 'trim', preg_split( '/;\s*(?:\n|$)/', $queries ) ) );
$created = 0;
$failed = 0;
foreach ( $statements as $sql ) {
	if ( ! preg_match( '/^CREATE TABLE (?:IF NOT EXISTS )?`?([a-zA-Z0-9_]+)`?/i', $sql, $m ) ) {
		continue;
	}
	$table = $m[1];
	if ( in_array( $table, $existing, true ) ) {
		continue;
	}
	$result = $wpdb->query( $sql );
	if ( false === $result ) {
		$failed++;
		fwrite( STDERR, "CREATE failed for {$table}: " . $wpdb->last_error . "\n" );
	} else {
		$created++;
	}
}
echo wp_json_encode(
	array(
		'existing' => count( $existing ),
		'created'  => $created,
		'failed'   => $failed,
		'tables'   => count( (array) $wpdb->get_col( 'SHOW TABLES' ) ),
	),
	JSON_PRETTY_PRINT
) . "\n";

/*
 * Seed the one row is_blog_installed() looks for.  is_blog_installed() runs
 * before wp_installing() short-circuits in wp_not_installed(); with empty
 * options it walks every core table with DESCRIBE and, since the tables now
 * exist, dies with "tables unavailable".  A seeded siteurl makes it return
 * true immediately; wp_install() overwrites the value with wp_guess_url().
 */
$seeded = (int) $wpdb->get_var( "SELECT COUNT(*) FROM {$wpdb->options} WHERE option_name = 'siteurl'" );
if ( 0 === $seeded ) {
	$ok = $wpdb->insert(
		$wpdb->options,
		array(
			'option_name'  => 'siteurl',
			'option_value' => 'http://127.0.0.1:8099',
			'autoload'     => 'yes',
		)
	);
	echo wp_json_encode( array( 'siteurl_seeded' => false !== $ok ) ) . "\n";
}
