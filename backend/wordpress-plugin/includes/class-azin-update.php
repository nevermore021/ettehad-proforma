<?php
/**
 * Public update manifest endpoint (`GET /app/update`).
 *
 * Reads `wp-content/uploads/azin-proforma/update.json` (written by CI).
 * A missing or invalid manifest means "no update available"; the endpoint
 * never creates or modifies the manifest.
 *
 * @package Azin_Proforma
 */

defined( 'ABSPATH' ) || exit;

/**
 * App update service.
 */
class Azin_Update {

	/**
	 * Register update routes.
	 *
	 * @return void
	 */
	public static function register_routes() {
		register_rest_route(
			AZIN_PROFORMA_REST_NS,
			'/app/update',
			array(
				'methods'             => 'GET',
				'callback'            => array( __CLASS__, 'rest_update' ),
				'permission_callback' => '__return_true',
			)
		);
	}

	/**
	 * Absolute path of the CI-written update manifest.
	 *
	 * @return string
	 */
	public static function manifest_path() {
		return trailingslashit( WP_CONTENT_DIR ) . 'uploads/azin-proforma/update.json';
	}

	/**
	 * Read the manifest (null when absent or invalid).
	 *
	 * @return array<string, mixed>|null
	 */
	public static function read_manifest() {
		$path = self::manifest_path();
		if ( ! is_readable( $path ) ) {
			return null;
		}
		$raw = @file_get_contents( $path ); // phpcs:ignore WordPress.PHP.NoSilencedErrors.Discouraged
		if ( ! is_string( $raw ) || '' === trim( $raw ) ) {
			return null;
		}
		$data = json_decode( $raw, true );
		return is_array( $data ) ? $data : null;
	}

	/**
	 * Normalize the manifest to the public `latest` object.
	 *
	 * Only contract fields are exposed (unknown manifest keys are ignored).
	 *
	 * @param array<string, mixed> $manifest Raw manifest.
	 * @return array<string, mixed>
	 */
	protected static function normalize_manifest( $manifest ) {
		$normalized = array(
			'version'             => isset( $manifest['version'] ) && is_scalar( $manifest['version'] ) ? (string) $manifest['version'] : '',
			'build_number'        => isset( $manifest['build_number'] ) ? (int) $manifest['build_number'] : 0,
			'published_at'        => isset( $manifest['published_at'] ) && is_scalar( $manifest['published_at'] ) ? (string) $manifest['published_at'] : '',
			'changelog'           => array(),
			'mandatory'           => isset( $manifest['mandatory'] ) ? Azin_Util::to_bool( $manifest['mandatory'] ) : false,
			'min_supported_build' => isset( $manifest['min_supported_build'] ) ? (int) $manifest['min_supported_build'] : 0,
			'size'                => isset( $manifest['size'] ) ? (int) $manifest['size'] : 0,
			'sha256'              => isset( $manifest['sha256'] ) && is_scalar( $manifest['sha256'] ) ? (string) $manifest['sha256'] : '',
			'apk_url'             => isset( $manifest['apk_url'] ) && is_scalar( $manifest['apk_url'] ) ? (string) $manifest['apk_url'] : '',
			'apk_parts'           => array(),
			'release_url'         => isset( $manifest['release_url'] ) && is_scalar( $manifest['release_url'] ) ? (string) $manifest['release_url'] : '',
		);

		if ( isset( $manifest['changelog'] ) ) {
			if ( is_array( $manifest['changelog'] ) ) {
				foreach ( $manifest['changelog'] as $line ) {
					if ( is_scalar( $line ) ) {
						$normalized['changelog'][] = (string) $line;
					}
				}
			} elseif ( is_scalar( $manifest['changelog'] ) && '' !== (string) $manifest['changelog'] ) {
				$normalized['changelog'][] = (string) $manifest['changelog'];
			}
		}

		if ( isset( $manifest['apk_parts'] ) && is_array( $manifest['apk_parts'] ) ) {
			foreach ( $manifest['apk_parts'] as $part ) {
				if ( ! is_array( $part ) ) {
					continue;
				}
				$normalized['apk_parts'][] = array(
					'url'  => isset( $part['url'] ) && is_scalar( $part['url'] ) ? (string) $part['url'] : '',
					'size' => isset( $part['size'] ) ? (int) $part['size'] : 0,
				);
			}
		}

		return $normalized;
	}

	/**
	 * GET /app/update.
	 *
	 * @param WP_REST_Request $request Request.
	 * @return WP_REST_Response
	 */
	public static function rest_update( $request ) {
		$platform_raw = $request->get_param( 'platform' );
		$platform     = is_scalar( $platform_raw ) ? strtolower( trim( (string) $platform_raw ) ) : '';

		$version_raw  = $request->get_param( 'version_code' );
		$version_code = is_scalar( $version_raw ) ? (int) $version_raw : 0;
		if ( $version_code < 0 ) {
			$version_code = 0;
		}

		$manifest = self::read_manifest();
		if ( null === $manifest ) {
			return new WP_REST_Response(
				array(
					'update_available'     => false,
					'current_version_code' => $version_code,
					'latest'               => null,
				),
				200
			);
		}

		$latest           = self::normalize_manifest( $manifest );
		$update_available = ( 'android' === $platform ) && ( (int) $latest['build_number'] > $version_code );

		return new WP_REST_Response(
			array(
				'update_available'     => $update_available,
				'current_version_code' => $version_code,
				'latest'               => $latest,
			),
			200
		);
	}

	/**
	 * Compact manifest info for the admin status panel.
	 *
	 * @return array<string, mixed>|null
	 */
	public static function manifest_summary() {
		$manifest = self::read_manifest();
		if ( null === $manifest ) {
			return null;
		}
		$latest = self::normalize_manifest( $manifest );
		return array(
			'version'      => $latest['version'],
			'build_number' => $latest['build_number'],
			'published_at' => $latest['published_at'],
			'size'         => $latest['size'],
			'mandatory'    => $latest['mandatory'],
			'has_apk'      => '' !== $latest['apk_url'],
			'parts_count'  => count( $latest['apk_parts'] ),
		);
	}
}
