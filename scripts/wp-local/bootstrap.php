<?php
/**
 * Local-only bootstrap for the isolated Azin Proforma test site
 * (C:\important_mohsen\_work\wplocal, port 8099, SQLite).  Never touches the
 * live site.  Usage: php bootstrap.php
 *
 * Phase 1 (schema.php): creates the core tables directly through the
 * SQLite drop-in (the drop-in answers DESCRIBE on a missing table with a
 * non-empty result, so is_blog_installed() in a scratch install dies before
 * wp_install() can run).
 * Phase 2: full WP load, wp_install(), admin user, plugin activation.
 */
// Phase 1 must run in its own process first:  php schema.php
if ( ! defined( 'WP_INSTALLING' ) ) {
	define( 'WP_INSTALLING', true );
}
require_once __DIR__ . '/wordpress/wp-load.php';
require_once ABSPATH . 'wp-admin/includes/upgrade.php';
require_once ABSPATH . 'wp-admin/includes/plugin.php';
require_once ABSPATH . 'wp-admin/includes/user.php';

$out = array();
$fresh = ! get_option( 'blogname' ) || ! get_role( 'administrator' );
if ( $fresh ) {
	// The seed in schema.php only satisfies is_blog_installed(); the real
	// options/roles still have to be populated once.
	wp_check_mysql_version();
	make_db_current_silent();
	populate_options();
	populate_roles();
	update_option( 'blogname', 'Azin Proforma Local Test' );
	update_option( 'admin_email', 'admin@azin.local' );
	update_option( 'siteurl', 'http://127.0.0.1:8099' );
	update_option( 'home', 'http://127.0.0.1:8099' );
	$out[] = 'populated options + roles';
} else {
	$out[] = 'already installed';
}
update_option( 'permalink_structure', '/%postname%/' );
update_option( 'timezone_string', 'Asia/Tehran' );
update_option( 'blogdescription', 'Isolated local test site (never the live site)' );
$user = get_user_by( 'login', 'admin' );
$admin_pass = (string) ( getenv( 'AZIN_LOCAL_ADMIN_PASS' ) ?: '' );
if ( ! $user ) {
	if ( '' === $admin_pass ) {
		$admin_pass = wp_generate_password( 24, true, true );
		$out[]     = 'generated admin password (set AZIN_LOCAL_ADMIN_PASS to choose one): ' . $admin_pass;
	}
	$uid = wp_create_user( 'admin', $admin_pass, 'admin@azin.local' );
	if ( ! is_wp_error( $uid ) ) {
		$u = new WP_User( $uid );
		$u->set_role( 'administrator' );
		$out[] = 'created admin ' . $uid;
	}
} else {
	$u = new WP_User( $user->ID );
	if ( ! in_array( 'administrator', (array) $u->roles, true ) ) {
		$u->set_role( 'administrator' );
	}
	$out[] = 'admin exists: ' . $user->ID;
}
$plugin = 'azin-proforma-api/azin-proforma-api.php';
if ( ! is_plugin_active( $plugin ) ) {
	$activate = activate_plugin( $plugin );
	$out[] = is_wp_error( $activate ) ? 'activate error: ' . $activate->get_error_message() : 'activated azin-proforma-api';
} else {
	$out[] = 'azin-proforma-api already active';
}
flush_rewrite_rules( false );
global $wpdb;
$tables = $wpdb->get_col( 'SHOW TABLES' );
$out[] = 'tables: ' . implode( ',', array_filter( $tables, function ( $t ) { return false !== strpos( $t, 'azin' ); } ) );
echo wp_json_encode( array( 'steps' => $out, 'home' => home_url() ), JSON_UNESCAPED_UNICODE | JSON_PRETTY_PRINT ) . "\n";
