<?php
/**
 * CI-ONLY WordPress mu-plugin for the Android emulator E2E workflow.
 *
 * It is copied into wp-content/mu-plugins ONLY inside the ephemeral E2E stack
 * (see .github/workflows/e2e-live.yml). It lets the emulator test read the
 * latest OTP code for its own test mobile so it can complete the real login.
 * It is NOT part of the plugin and must never be installed on a real site.
 */
add_action(
	'rest_api_init',
	function () {
		register_rest_route(
			'azin-e2e/v1',
			'/otp',
			array(
				'methods'             => 'GET',
				'permission_callback' => '__return_true',
				'callback'            => function ( $req ) {
					if ( 'e2e-ci-only-key' !== $req->get_header( 'x-e2e-key' ) ) {
						return new WP_Error( 'forbidden', 'no', array( 'status' => 403 ) );
					}
					global $wpdb;
					$mobile = preg_replace( '/\D+/', '', (string) $req->get_param( 'mobile' ) );
					$code   = $wpdb->get_var(
						$wpdb->prepare(
							"SELECT code FROM {$wpdb->prefix}azin_otp_requests WHERE mobile = %s ORDER BY id DESC LIMIT 1",
							$mobile
						)
					);
					return array( 'code' => $code ? (string) $code : '' );
				},
			)
		);
	}
);
