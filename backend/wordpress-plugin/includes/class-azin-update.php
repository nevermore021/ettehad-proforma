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
	 * Whether a download URL is an absolute HTTPS URL.
	 *
	 * @param mixed $url Candidate URL.
	 * @return bool
	 */
	public static function is_https_url( $url ) {
		if ( ! is_string( $url ) ) {
			return false;
		}
		$url = trim( $url );
		if ( '' === $url ) {
			return false;
		}
		$parts = wp_parse_url( $url );
		if ( ! is_array( $parts ) ) {
			return false;
		}
		$scheme = isset( $parts['scheme'] ) ? strtolower( (string) $parts['scheme'] ) : '';
		$host   = isset( $parts['host'] ) ? (string) $parts['host'] : '';
		return 'https' === $scheme && '' !== $host;
	}

	/**
	 * Normalize the manifest to the public `latest` object.
	 *
	 * Only contract fields are exposed (unknown manifest keys are ignored).
	 * Download URLs that are not HTTPS are dropped so an app can never be
	 * pointed at an insecure or malformed artifact. `download_enabled` is false
	 * when the artifact is missing, not HTTPS, has no valid SHA-256 or has no
	 * positive size.
	 *
	 * @param array<string, mixed> $manifest Raw manifest.
	 * @return array<string, mixed>
	 */
	protected static function normalize_manifest( $manifest ) {
		$build_number = isset( $manifest['version_code'] ) && is_numeric( $manifest['version_code'] )
			? (int) $manifest['version_code']
			: ( isset( $manifest['build_number'] ) ? (int) $manifest['build_number'] : 0 );
		if ( $build_number < 0 ) {
			$build_number = 0;
		}

		$published_at = isset( $manifest['release_date'] ) && is_scalar( $manifest['release_date'] )
			? (string) $manifest['release_date']
			: ( isset( $manifest['published_at'] ) && is_scalar( $manifest['published_at'] ) ? (string) $manifest['published_at'] : '' );

		$apk_url = isset( $manifest['apk_download_url'] ) && is_scalar( $manifest['apk_download_url'] )
			? (string) $manifest['apk_download_url']
			: ( isset( $manifest['apk_url'] ) && is_scalar( $manifest['apk_url'] ) ? (string) $manifest['apk_url'] : '' );
		if ( ! self::is_https_url( $apk_url ) ) {
			$apk_url = '';
		}

		$sha256 = isset( $manifest['sha256'] ) && is_scalar( $manifest['sha256'] )
			? strtolower( trim( (string) $manifest['sha256'] ) )
			: '';
		$sha_ok = (bool) preg_match( '/^[0-9a-f]{64}$/', $sha256 );

		$size = isset( $manifest['apk_size'] ) && is_numeric( $manifest['apk_size'] )
			? (int) $manifest['apk_size']
			: ( isset( $manifest['size'] ) ? (int) $manifest['size'] : 0 );

		$min_supported = isset( $manifest['min_supported_build'] ) ? (int) $manifest['min_supported_build'] : 0;
		if ( $min_supported < 0 ) {
			$min_supported = 0;
		}
		$min_supported_version = isset( $manifest['minimum_supported_version'] ) && is_scalar( $manifest['minimum_supported_version'] )
			? (string) $manifest['minimum_supported_version']
			: '';

		$platform = isset( $manifest['supported_platform'] ) && is_scalar( $manifest['supported_platform'] )
			? strtolower( trim( (string) $manifest['supported_platform'] ) )
			: 'android';
		if ( '' === $platform ) {
			$platform = 'android';
		}

		$changelog = array();
		if ( isset( $manifest['changelog'] ) ) {
			if ( is_array( $manifest['changelog'] ) ) {
				foreach ( $manifest['changelog'] as $line ) {
					if ( is_scalar( $line ) ) {
						$changelog[] = (string) $line;
					}
				}
			} elseif ( is_scalar( $manifest['changelog'] ) && '' !== (string) $manifest['changelog'] ) {
				$changelog[] = (string) $manifest['changelog'];
			}
		}
		$release_notes = isset( $manifest['release_notes'] ) && is_scalar( $manifest['release_notes'] )
			? (string) $manifest['release_notes']
			: implode( "\n", $changelog );

		$apk_parts   = array();
		$parts_bad   = false;
		if ( '' === $apk_url && isset( $manifest['apk_parts'] ) && is_array( $manifest['apk_parts'] ) ) {
			foreach ( $manifest['apk_parts'] as $part ) {
				if ( ! is_array( $part ) ) {
					$parts_bad = true;
					continue;
				}
				$url = isset( $part['url'] ) && is_scalar( $part['url'] ) ? (string) $part['url'] : '';
				if ( ! self::is_https_url( $url ) ) {
					$parts_bad = true;
					continue;
				}
				$apk_parts[] = array(
					'url'  => $url,
					'size' => isset( $part['size'] ) ? (int) $part['size'] : 0,
				);
			}
			// A partial part list would concatenate to a corrupt APK: drop all
			// parts when any part is missing or not HTTPS.
			if ( $parts_bad ) {
				$apk_parts = array();
			}
		}

		$parts_total = 0;
		$parts_valid = true;
		foreach ( $apk_parts as $part ) {
			if ( $part['size'] <= 0 ) {
				$parts_valid = false;
				break;
			}
			$parts_total += $part['size'];
		}
		// A zero-sized/malformed part cannot be resumed or concatenated safely.
		// When both a declared total and parts are present they must agree;
		// otherwise drop the parts source and fail closed (download disabled).
		if ( ! $parts_valid || ( $size > 0 && ! empty( $apk_parts ) && $parts_total !== $size ) ) {
			$apk_parts  = array();
			$parts_total = 0;
		}
		$has_source     = '' !== $apk_url || ! empty( $apk_parts );
		$effective_size = $size > 0 ? $size : ( ! empty( $apk_parts ) ? $parts_total : 0 );
		$computed_enabled = $has_source && $sha_ok && $effective_size > 0;

		$download_enabled = isset( $manifest['download_enabled'] )
			? ( Azin_Util::to_bool( $manifest['download_enabled'] ) && $computed_enabled )
			: $computed_enabled;

		$mandatory = isset( $manifest['mandatory'] ) ? Azin_Util::to_bool( $manifest['mandatory'] ) : false;

		// V5 signed manifest envelope: pass through byte-for-byte. The app
		// verifies the Ed25519 signature over `signed_payload` and trusts only
		// the values inside that payload; the normalized fields above remain
		// for older clients. Never re-encode or trim a signed payload.
		$signature_fields = array();
		if (
			isset( $manifest['signature'], $manifest['signature_algorithm'], $manifest['signed_payload'] ) &&
			is_string( $manifest['signature'] ) && '' !== trim( $manifest['signature'] ) &&
			is_string( $manifest['signature_algorithm'] ) && 'ed25519' === strtolower( trim( $manifest['signature_algorithm'] ) ) &&
			is_string( $manifest['signed_payload'] ) && '' !== trim( $manifest['signed_payload'] )
		) {
			$signature_fields = array(
				'signature'           => $manifest['signature'],
				'signature_algorithm' => 'ed25519',
				'signed_payload'      => $manifest['signed_payload'],
			);
		}

		return array(
			// v1 contract fields (kept for backward compatibility).
			'version'             => isset( $manifest['version'] ) && is_scalar( $manifest['version'] ) ? (string) $manifest['version'] : '',
			'build_number'        => $build_number,
			'published_at'        => $published_at,
			'changelog'           => $changelog,
			'mandatory'           => $mandatory,
			'min_supported_build' => $min_supported,
			'size'                => $effective_size,
			'sha256'              => $sha_ok ? $sha256 : '',
			'apk_url'             => $apk_url,
			'apk_parts'           => $apk_parts,
			'release_url'         => isset( $manifest['release_url'] ) && is_scalar( $manifest['release_url'] ) ? (string) $manifest['release_url'] : '',
			// V3 versioned contract fields.
			'version_code'                    => $build_number,
			'minimum_supported_version'       => $min_supported_version,
			'minimum_supported_version_code'  => $min_supported,
			'release_notes'                   => $release_notes,
			'apk_download_url'                => $apk_url,
			'apk_size'                        => $effective_size,
			'release_date'                    => $published_at,
			'supported_platform'              => $platform,
			'download_enabled'                => (bool) $download_enabled,
		) + $signature_fields;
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
					'update_type'          => 'none',
					'current_version_code' => $version_code,
					'latest'               => null,
				),
				200
			);
		}

		$latest = self::normalize_manifest( $manifest );

		// Match platform tokens exactly: `not-android` or `android-x` must not
		// be offered to Android clients. A comma/space separated list such as
		// `android, ios` is accepted.
		$platform_tokens    = preg_split( '/[\s,\|\/]+/', strtolower( (string) $latest['supported_platform'] ), -1, PREG_SPLIT_NO_EMPTY );
		$platform_supported = ( 'android' === $platform ) && is_array( $platform_tokens ) && in_array( 'android', $platform_tokens, true );
		$download_ready     = ! empty( $latest['download_enabled'] );
		$newer              = (int) $latest['version_code'] > $version_code;
		$update_available   = $platform_supported && $download_ready && $newer;

		$forced = $update_available && (
			! empty( $latest['mandatory'] ) ||
			( (int) $latest['min_supported_build'] > 0 && $version_code < (int) $latest['min_supported_build'] )
		);
		$update_type = ! $update_available ? 'none' : ( $forced ? 'mandatory' : 'optional' );

		$latest['update_type'] = $update_type;

		return new WP_REST_Response(
			array(
				'update_available'     => $update_available,
				'update_type'          => $update_type,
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
			'version'          => $latest['version'],
			'build_number'     => $latest['build_number'],
			'version_code'     => $latest['version_code'],
			'published_at'     => $latest['published_at'],
			'size'             => $latest['size'],
			'mandatory'        => $latest['mandatory'],
			'has_apk'          => '' !== $latest['apk_url'],
			'parts_count'      => count( $latest['apk_parts'] ),
			'download_enabled' => $latest['download_enabled'],
		);
	}
}
