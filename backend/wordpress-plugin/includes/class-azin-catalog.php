<?php
/**
 * Multi-brand catalog discovery (`GET /brands`, `GET /catalog?brand=`).
 *
 * Canonical brand slugs: iran-ettehad, azin, newpipe. Data files live in
 * `data/`:
 *   brands.json, catalog.iran-ettehad.json (or catalog.json),
 *   catalog.azin.json, catalog.newpipe.json
 *
 * Files are read at request time, so the pricing team can drop verified
 * catalogs into `data/` without a code change. When a brand has no verified
 * file, an honest empty catalog is returned — no products or prices are
 * invented.
 *
 * @package Azin_Proforma
 */

defined( 'ABSPATH' ) || exit;

/**
 * Brand and catalog data access.
 */
class Azin_Catalog {

	const DEFAULT_BRAND = 'iran-ettehad';

	/**
	 * Per-request catalog cache keyed by slug.
	 *
	 * @var array<string, array<string, mixed>|null>
	 */
	protected static $catalog_cache = array();

	/**
	 * Drop the per-request catalog cache for one brand (or all brands).
	 *
	 * Called after a price version is published/rolled back so a later read in
	 * the same request cannot see the pre-publish snapshot.
	 *
	 * @param string $slug Brand slug; empty clears everything.
	 * @return void
	 */
	public static function flush_catalog_cache( $slug = '' ) {
		if ( '' === (string) $slug ) {
			self::$catalog_cache = array();
			return;
		}
		$slug = self::sanitize_slug( $slug );
		if ( '' !== $slug ) {
			unset( self::$catalog_cache[ $slug ] );
		}
	}

	/**
	 * Fallback brand metadata for the three canonical brands.
	 *
	 * @return array<int, array<string, mixed>>
	 */
	public static function default_brands() {
		return array(
			array(
				'id'                  => 'iran-ettehad',
				'slug'                => 'iran-ettehad',
				'name'                => 'ایران اتصال',
				'name_en'             => 'Iran Ettehad',
				'tagline'             => 'اتصالات جوشی فولادی ایران اتصال',
				'description'         => 'کاتالوگ رسمی ایران اتصال بر اساس لیست قیمت PL1405-02 به تاریخ ۱۴۰۵/۰۲/۲۲؛ ۱۶۷ واریانت در ۱۱ دسته.',
				'website'             => 'https://pipe-tehran.ir/',
				'color'               => '#1B3A5C',
				'logo_url'            => '',
				'verification_status' => 'verified',
			),
			array(
				'id'                  => 'azin',
				'slug'                => 'azin',
				'name'                => 'آذین لوله',
				'name_en'             => 'Azin Pipe',
				'tagline'             => 'کاتالوگ در انتظار لیست قیمت رسمی',
				'description'         => 'لیست قیمت رسمی و تأییدشده این برند هنوز دریافت نشده است؛ هیچ محصول یا قیمتی به‌صورت حدسی نمایش داده نمی‌شود.',
				'website'             => '',
				'color'               => '#C9A227',
				'logo_url'            => '',
				'verification_status' => 'pending_official_price_list',
			),
			array(
				'id'                  => 'newpipe',
				'slug'                => 'newpipe',
				'name'                => 'نیوپایپ',
				'name_en'             => 'Newpipe',
				'tagline'             => 'کاتالوگ در انتظار لیست قیمت رسمی',
				'description'         => 'لیست قیمت رسمی و تأییدشده این برند هنوز دریافت نشده است؛ هیچ محصول یا قیمتی به‌صورت حدسی نمایش داده نمی‌شود.',
				'website'             => '',
				'color'               => '#0F766E',
				'logo_url'            => '',
				'verification_status' => 'pending_official_price_list',
			),
		);
	}

	/**
	 * Sanitize a brand slug.
	 *
	 * @param mixed $value Raw slug.
	 * @return string
	 */
	public static function sanitize_slug( $value ) {
		if ( ! is_scalar( $value ) ) {
			return '';
		}
		$slug = strtolower( trim( (string) $value ) );
		$slug = preg_replace( '/[^a-z0-9\-_]/', '', $slug );
		return is_string( $slug ) ? substr( $slug, 0, 40 ) : '';
	}

	/**
	 * Default fallback brand entry for an unexpected slug in brands.json.
	 *
	 * @param string               $slug  Slug.
	 * @param array<string, mixed> $entry Raw entry.
	 * @return array<string, mixed>
	 */
	protected static function blank_brand( $slug, $entry = array() ) {
		$name = isset( $entry['name'] ) && is_scalar( $entry['name'] ) ? (string) $entry['name'] : $slug;
		return array(
			'id'                  => $slug,
			'slug'                => $slug,
			'name'                => $name,
			'name_en'             => isset( $entry['name_en'] ) && is_scalar( $entry['name_en'] ) ? (string) $entry['name_en'] : '',
			'tagline'             => '',
			'description'         => '',
			'website'             => '',
			'color'               => '#2D8CFF',
			'logo_url'            => '',
			'verification_status' => 'pending_official_price_list',
		);
	}

	/**
	 * Whether a verification status means the price list is verified/official.
	 *
	 * Accepts exact legacy values as well as statuses like
	 * `verified_official_list` (used by the verified multi-brand files), while
	 * never treating `pending_official_price_list` as verified.
	 *
	 * @param string $status Status value.
	 * @return bool
	 */
	public static function is_verified_status( $status ) {
		$status = strtolower( trim( (string) $status ) );
		if ( '' === $status ) {
			return false;
		}
		if ( in_array( $status, array( 'verified', 'official', 'confirmed' ), true ) ) {
			return true;
		}
		return 0 === strpos( $status, 'verified' );
	}

	/**
	 * Raw brand metadata (brands.json merged over fallback metadata).
	 *
	 * @return array<int, array<string, mixed>>
	 */
	protected static function raw_brands() {
		$defaults = self::default_brands();
		$file     = AZIN_PROFORMA_DIR . 'data/brands.json';
		$data     = Azin_Config::read_json_file( $file );
		$list     = array();
		if ( is_array( $data ) ) {
			if ( isset( $data['brands'] ) && is_array( $data['brands'] ) ) {
				$list = array_values( $data['brands'] );
			} elseif ( array_is_list( $data ) ) {
				$list = $data;
			} else {
				// Tolerate a map keyed by brand slug.
				foreach ( $data as $key => $entry ) {
					if ( is_array( $entry ) ) {
						if ( empty( $entry['slug'] ) && empty( $entry['id'] ) && is_string( $key ) ) {
							$entry['slug'] = $key;
						}
						$list[] = $entry;
					}
				}
			}
		}

		$fallback = array();
		foreach ( $defaults as $brand ) {
			$fallback[ $brand['slug'] ] = $brand;
		}

		$merged = array();
		foreach ( $list as $entry ) {
			if ( ! is_array( $entry ) ) {
				continue;
			}
			$slug = '';
			if ( isset( $entry['slug'] ) ) {
				$slug = self::sanitize_slug( $entry['slug'] );
			}
			if ( '' === $slug && isset( $entry['id'] ) ) {
				$slug = self::sanitize_slug( $entry['id'] );
			}
			if ( '' === $slug ) {
				continue;
			}
			$base = isset( $fallback[ $slug ] ) ? $fallback[ $slug ] : self::blank_brand( $slug, $entry );
			$item = array_merge( $base, $entry );
			$item['slug'] = $slug;
			if ( empty( $item['id'] ) ) {
				$item['id'] = $slug;
			}
			// Do not let a data file replace the computed catalog summary.
			unset( $item['catalog'] );
			$merged[ $slug ] = $item;
			unset( $fallback[ $slug ] );
		}
		foreach ( $fallback as $slug => $brand ) {
			if ( ! isset( $merged[ $slug ] ) ) {
				$merged[ $slug ] = $brand;
			}
		}
		return array_values( $merged );
	}

	/**
	 * Path of a brand catalog file.
	 *
	 * @param string $slug Brand slug.
	 * @return string
	 */
	public static function catalog_file( $slug ) {
		$slug = self::sanitize_slug( $slug );
		if ( 'iran-ettehad' === $slug ) {
			$preferred = AZIN_PROFORMA_DIR . 'data/catalog.iran-ettehad.json';
			if ( is_readable( $preferred ) ) {
				return $preferred;
			}
			return AZIN_PROFORMA_DIR . 'data/catalog.json';
		}
		return AZIN_PROFORMA_DIR . 'data/catalog.' . $slug . '.json';
	}

	/**
	 * Build an honest empty catalog for a brand with no verified price list.
	 *
	 * @param string               $slug  Brand slug.
	 * @param array<string, mixed> $brand Brand metadata.
	 * @return array<string, mixed>
	 */
	protected static function empty_catalog( $slug, $brand ) {
		$verification = isset( $brand['verification_status'] ) && is_scalar( $brand['verification_status'] ) && '' !== (string) $brand['verification_status']
			? (string) $brand['verification_status']
			: 'pending_official_price_list';
		return array(
			'schema_version'       => 1,
			'brand_id'             => $slug,
			'version'              => '',
			'title'                => isset( $brand['name'] ) ? (string) $brand['name'] : $slug,
			'brand'                => isset( $brand['name'] ) ? (string) $brand['name'] : '',
			'supplier'             => '',
			'list_no'              => '',
			'source_date'          => '',
			'source_date_gregorian' => '',
			'currency'             => 'IRT',
			'currency_label'       => 'تومان',
			'price_basis'          => '',
			'notes'                => array(
				'لیست قیمت رسمی و تأییدشده این برند هنوز منتشر نشده است؛ هیچ قیمت یا محصولی به‌صورت حدسی نمایش داده نمی‌شود.',
			),
			'source'               => array(),
			'categories'           => array(),
			'verification_status'  => $verification,
		);
	}

	/**
	 * Catalog payload for a brand (files are read at request time).
	 *
	 * @param string $slug Brand slug.
	 * @return array<string, mixed>|null Null when the brand is unknown.
	 */
	public static function catalog_for_slug( $slug ) {
		$slug = self::sanitize_slug( $slug );
		if ( '' === $slug ) {
			return null;
		}
		if ( array_key_exists( $slug, self::$catalog_cache ) ) {
			return self::$catalog_cache[ $slug ];
		}
		// V2: a published database price version takes precedence over the
		// bundled JSON. Rollback/archiving removes it, so the bundled file is
		// served again. Bundled files are never written by the plugin.
		if ( class_exists( 'Azin_Price_Versions' ) ) {
			$active = Azin_Price_Versions::active_catalog( $slug );
			if ( is_array( $active ) ) {
				self::$catalog_cache[ $slug ] = $active;
				return $active;
			}
		}
		$data = self::bundled_catalog_for_slug( $slug );
		self::$catalog_cache[ $slug ] = $data;
		return $data;
	}

	/**
	 * Bundled (`data/*.json`) catalog for a known brand, ignoring published DB
	 * versions. Returns null for slugs not present in brands.json/defaults.
	 *
	 * Used by invoice snapshots to pin the exact bundled list a client used even
	 * when a newer database version is active or the client's version is older.
	 *
	 * @param string $slug Brand slug.
	 * @return array<string, mixed>|null
	 */
	public static function bundled_catalog_for_slug( $slug ) {
		$slug = self::sanitize_slug( $slug );
		if ( '' === $slug ) {
			return null;
		}
		$brand = self::find_raw_brand( $slug );
		if ( null === $brand ) {
			return null;
		}
		$data = Azin_Config::read_json_file( self::catalog_file( $slug ) );
		if ( ! is_array( $data ) ) {
			$data = self::empty_catalog( $slug, $brand );
		}
		if ( empty( $data['verification_status'] ) ) {
			$data['verification_status'] = isset( $brand['verification_status'] ) ? (string) $brand['verification_status'] : 'pending_official_price_list';
		}
		if ( ! isset( $data['categories'] ) || ! is_array( $data['categories'] ) ) {
			$data['categories'] = array();
		}
		$data['brand_id'] = $slug;
		if ( empty( $data['currency'] ) ) {
			$data['currency'] = 'IRT';
		}
		// Additive source fields so clients can tell DB vs bundled apart.
		$data['price_version_id']  = null;
		$data['active_source']     = 'bundled';
		$data['effective_from']    = null;
		$data['price_valid_until'] = null;
		$data['published_at']      = null;
		return $data;
	}

	/**
	 * Build the price-list snapshot stored in invoice `meta` at issuance/revise.
	 *
	 * Resolution order (the list the client says it used):
	 *   1. a DB price version (any status: published/archived/draft) matching
	 *      `$client_version` against `version` or `list_no` for the brand;
	 *   2. the bundled catalog when its `version`/`list_no` matches;
	 *   3. the currently active catalog (published DB version, else bundled).
	 * Unknown brands return null (no snapshot is fabricated).
	 *
	 * Only non-empty optional fields are returned; `active_source` is always
	 * present. The caller merges these keys over invoice meta, replacing any
	 * previous snapshot keys.
	 *
	 * @param string $brand_id       Invoice brand slug.
	 * @param string $client_version Invoice `price_list_version` sent by the client.
	 * @param string $fallback_brand_name Optional brand name fallback (unused for seller).
	 * @return array<string,string>|null
	 */
	public static function invoice_snapshot_meta( $brand_id, $client_version = '', $fallback_brand_name = '' ) {
		$brand = self::sanitize_slug( $brand_id );
		if ( '' === $brand ) {
			return null;
		}
		$client_version = trim( (string) $client_version );
		$chosen         = null; // { catalog, source_sha256, price_version_id }.

		// 1) A specific DB version the client says it used (it may be archived
		//    by now, e.g. a cached catalog on the device).
		if ( '' !== $client_version && class_exists( 'Azin_Price_Versions' ) && method_exists( 'Azin_Price_Versions', 'version_by_label' ) ) {
			$row = Azin_Price_Versions::version_by_label( $brand, $client_version );
			if ( $row ) {
				$payload = json_decode( (string) $row->payload, true );
				$cat     = is_array( $payload ) && isset( $payload['catalog'] ) && is_array( $payload['catalog'] ) ? $payload['catalog'] : null;
				if ( is_array( $cat ) ) {
					$cat['brand_id']    = $brand;
					$cat['version']     = (string) $row->version;
					$cat['list_no']     = (string) $row->list_no;
					$cat['source_date'] = (string) $row->source_date;
					$cat['active_source'] = 'db';
					if ( ! empty( $row->effective_from ) && '0000-00-00' !== substr( (string) $row->effective_from, 0, 10 ) ) {
						$cat['effective_from'] = (string) $row->effective_from;
					}
					if ( ! empty( $row->price_valid_until ) && '0000-00-00' !== substr( (string) $row->price_valid_until, 0, 10 ) ) {
						$cat['price_valid_until'] = (string) $row->price_valid_until;
					}
					$chosen = array(
						'catalog'          => $cat,
						'source_sha256'    => (string) $row->source_sha256,
						'price_version_id' => (int) $row->id,
					);
				}
			}
		}

		// 2) The bundled list when the client used an older bundled version.
		if ( null === $chosen && '' !== $client_version ) {
			$bundled = self::bundled_catalog_for_slug( $brand );
			if ( is_array( $bundled ) ) {
				$b_version = isset( $bundled['version'] ) ? (string) $bundled['version'] : '';
				$b_list    = isset( $bundled['list_no'] ) ? (string) $bundled['list_no'] : '';
				if ( $client_version === $b_version || ( '' !== $b_list && $client_version === $b_list ) ) {
					$chosen = array(
						'catalog'       => $bundled,
						'source_sha256' => isset( $bundled['source']['sha256'] ) ? (string) $bundled['source']['sha256'] : '',
					);
				}
			}
		}
		// 2b) A version-specific bundled file shipped with the plugin
		//     (`data/catalog.<slug>.<version>.json`) when the client's list is not
		//     the default bundled one. Without this, a document issued from a
		//     bundled-but-not-published list would be stamped with the OLDER
		//     default list - a false price reference on the PDF.
		if ( null === $chosen && '' !== $client_version ) {
			$versioned = self::versioned_bundled_catalog( $brand, $client_version );
			if ( is_array( $versioned ) ) {
				$chosen = array(
					'catalog'       => $versioned,
					'source_sha256' => isset( $versioned['source']['sha256'] ) ? (string) $versioned['source']['sha256'] : '',
				);
			}
		}

		// 3) Fall back to whatever is active now (published DB version or bundled).
		if ( null === $chosen ) {
			$active = self::catalog_for_slug( $brand );
			if ( is_array( $active ) ) {
				$sha = '';
				if ( 'db' === ( isset( $active['active_source'] ) ? (string) $active['active_source'] : '' ) && class_exists( 'Azin_Price_Versions' ) && ! empty( $active['price_version_id'] ) ) {
					$active_row = Azin_Price_Versions::find_row( (int) $active['price_version_id'] );
					if ( $active_row ) {
						$sha = (string) $active_row->source_sha256;
					}
				} elseif ( isset( $active['source']['sha256'] ) ) {
					$sha = (string) $active['source']['sha256'];
				}
				$chosen = array(
					'catalog'          => $active,
					'source_sha256'    => $sha,
					'price_version_id' => ! empty( $active['price_version_id'] ) ? (int) $active['price_version_id'] : 0,
				);
			}
		}
		if ( null === $chosen ) {
			return null;
		}

		$cat = $chosen['catalog'];
		// Price-list date: Jalali source date if present, else Gregorian source
		// date, else the effective date / published date (ISO) as a last resort.
		$date = isset( $cat['source_date'] ) ? trim( (string) $cat['source_date'] ) : '';
		if ( '' === $date && ! empty( $cat['source_date_gregorian'] ) ) {
			$date = trim( (string) $cat['source_date_gregorian'] );
		}
		if ( '' === $date && ! empty( $cat['effective_from'] ) ) {
			$date = trim( (string) $cat['effective_from'] );
		}
		if ( '' === $date && ! empty( $cat['published_at'] ) ) {
			$date = substr( (string) $cat['published_at'], 0, 10 );
		}

		$out = array(
			'active_source' => 'db' === ( isset( $cat['active_source'] ) ? (string) $cat['active_source'] : '' ) ? 'db' : 'bundled',
		);
		if ( '' !== ( isset( $cat['list_no'] ) ? trim( (string) $cat['list_no'] ) : '' ) ) {
			$out['price_list_no'] = trim( (string) $cat['list_no'] );
		}
		if ( '' !== $date ) {
			$out['price_list_date'] = $date;
		}
		if ( '' !== ( isset( $cat['version'] ) ? trim( (string) $cat['version'] ) : '' ) ) {
			$out['price_list_version'] = trim( (string) $cat['version'] );
		}
		// Seller is the issuing company, not the price-list brand. Filterable in
		// Azin_Config::seller_name(); fall back to the brand name only if empty.
		$seller = class_exists( 'Azin_Config' ) ? Azin_Config::seller_name() : '';
		if ( '' === $seller ) {
			$seller = isset( $cat['brand'] ) ? trim( (string) $cat['brand'] ) : '';
		}
		if ( '' === $seller ) {
			$seller = trim( (string) $fallback_brand_name );
		}
		if ( '' !== $seller ) {
			$out['seller_name'] = $seller;
		}
		if ( '' !== (string) $chosen['source_sha256'] ) {
			$out['source_sha256'] = (string) $chosen['source_sha256'];
		}
		if ( ! empty( $cat['price_valid_until'] ) ) {
			$out['price_valid_until'] = (string) $cat['price_valid_until'];
		}
		if ( ! empty( $chosen['price_version_id'] ) ) {
			$out['price_version_id'] = (int) $chosen['price_version_id'];
		}
		return $out;
	}

	/**
	 * Read a version-specific bundled catalog (`data/catalog.<slug>.<version>.json`).
	 *
	 * The version label is restricted to the same character set as version
	 * labels accepted by the price-versions API (letters, digits, `.` `_` `-`),
	 * so it can never escape the data directory. The file's own `list_no` /
	 * `version` must match the requested label; otherwise null is returned
	 * (no snapshot is fabricated from a mismatched file).
	 *
	 * @param string $brand   Brand slug.
	 * @param string $version Version or list number the client says it used.
	 * @return array<string,mixed>|null
	 */
	protected static function versioned_bundled_catalog( $brand, $version ) {
		$brand   = self::sanitize_slug( $brand );
		$version = trim( (string) $version );
		if ( '' === $brand || '' === $version || ! preg_match( '/^[A-Za-z0-9._-]{1,64}$/', $version ) ) {
			return null;
		}
		$file = AZIN_PROFORMA_DIR . 'data/catalog.' . $brand . '.' . $version . '.json';
		if ( ! is_readable( $file ) ) {
			return null;
		}
		$data = Azin_Config::read_json_file( $file );
		if ( ! is_array( $data ) ) {
			return null;
		}
		$f_version = isset( $data['version'] ) ? trim( (string) $data['version'] ) : '';
		$f_list    = isset( $data['list_no'] ) ? trim( (string) $data['list_no'] ) : '';
		if ( $version !== $f_version && ( '' === $f_list || $version !== $f_list ) ) {
			return null;
		}
		$data['brand_id']         = $brand;
		$data['price_version_id'] = null;
		$data['active_source']    = 'bundled';
		$data['effective_from']    = null;
		$data['price_valid_until'] = null;
		$data['published_at']      = null;
		if ( empty( $data['currency'] ) ) {
			$data['currency'] = 'IRT';
		}
		return $data;
	}

	/**
	 * Find a raw brand entry by slug.
	 *
	 * @param string $slug Slug.
	 * @return array<string, mixed>|null
	 */
	protected static function find_raw_brand( $slug ) {
		foreach ( self::raw_brands() as $brand ) {
			if ( isset( $brand['slug'] ) && $brand['slug'] === $slug ) {
				return $brand;
			}
		}
		return null;
	}

	/**
	 * Public brand objects with computed catalog summaries.
	 *
	 * @return array<int, array<string, mixed>>
	 */
	public static function brand_objects() {
		$objects = array();
		foreach ( self::raw_brands() as $brand ) {
			$slug    = (string) $brand['slug'];
			$catalog = self::catalog_for_slug( $slug );
			if ( null === $catalog ) {
				continue;
			}
			$summary = self::summary_from_catalog( $catalog );
			$verification = isset( $brand['verification_status'] ) ? (string) $brand['verification_status'] : '';
			$summary_status = isset( $summary['status'] ) ? (string) $summary['status'] : '';
			if ( '' === $verification || ( ! self::is_verified_status( $verification ) && self::is_verified_status( $summary_status ) ) ) {
				$verification = $summary_status;
			}
			$objects[] = array(
				'id'                  => isset( $brand['id'] ) ? (string) $brand['id'] : $slug,
				'slug'                => $slug,
				'name'                => isset( $brand['name'] ) ? (string) $brand['name'] : $slug,
				'name_en'             => isset( $brand['name_en'] ) ? (string) $brand['name_en'] : '',
				'tagline'             => isset( $brand['tagline'] ) ? (string) $brand['tagline'] : '',
				'description'         => isset( $brand['description'] ) ? (string) $brand['description'] : '',
				'website'             => isset( $brand['website'] ) ? (string) $brand['website'] : '',
				'color'               => isset( $brand['color'] ) ? (string) $brand['color'] : '',
				'verification_status' => $verification,
				'logo_url'            => isset( $brand['logo_url'] ) ? (string) $brand['logo_url'] : '',
				'catalog'             => $summary,
			);
		}
		// Brands that exist only because an admin published a database price
		// version for them (e.g. the `zz-test` import test brand) are appended
		// after the bundled brands. `/catalog?brand=<slug>` serves them too.
		if ( class_exists( 'Azin_Price_Versions' ) ) {
			$known = array();
			foreach ( $objects as $object ) {
				$known[ (string) $object['slug'] ] = true;
			}
			foreach ( Azin_Price_Versions::published_brand_slugs() as $slug ) {
				if ( isset( $known[ $slug ] ) ) {
					continue;
				}
				$catalog = self::catalog_for_slug( $slug );
				if ( null === $catalog ) {
					continue;
				}
				$summary = self::summary_from_catalog( $catalog );
				$name    = '';
				foreach ( array( 'brand', 'title' ) as $name_key ) {
					if ( ! empty( $catalog[ $name_key ] ) && is_scalar( $catalog[ $name_key ] ) ) {
						$name = (string) $catalog[ $name_key ];
						break;
					}
				}
				if ( '' === $name ) {
					$name = $slug;
				}
				$objects[] = array(
					'id'                  => $slug,
					'slug'                => $slug,
					'name'                => $name,
					'name_en'             => '',
					'tagline'             => '',
					'description'         => '',
					'website'             => '',
					'color'               => '#2D8CFF',
					'verification_status' => isset( $summary['status'] ) && '' !== (string) $summary['status'] ? (string) $summary['status'] : 'verified_published_list',
					'logo_url'            => '',
					'catalog'             => $summary,
				);
				$known[ $slug ] = true;
			}
		}
		return $objects;
	}

	/**
	 * Catalog summary for one brand.
	 *
	 * @param string $slug Brand slug.
	 * @return array<string, mixed>|null
	 */
	public static function brand_summary( $slug ) {
		$slug = self::sanitize_slug( $slug );
		$catalog = self::catalog_for_slug( $slug );
		if ( null === $catalog ) {
			return null;
		}
		return self::summary_from_catalog( $catalog );
	}

	/**
	 * Build the summary shape used by `/brands` and `/app/config`.
	 *
	 * @param array<string, mixed> $catalog Catalog data.
	 * @return array<string, mixed>
	 */
	public static function summary_from_catalog( $catalog ) {
		$categories = isset( $catalog['categories'] ) && is_array( $catalog['categories'] ) ? $catalog['categories'] : array();
		$variant_count = 0;
		foreach ( $categories as $category ) {
			if ( is_array( $category ) && isset( $category['variants'] ) && is_array( $category['variants'] ) ) {
				$variant_count += count( $category['variants'] );
			}
		}
		return array(
			'version'       => isset( $catalog['version'] ) ? (string) $catalog['version'] : '',
			'list_no'       => isset( $catalog['list_no'] ) ? (string) $catalog['list_no'] : '',
			'source_date'   => isset( $catalog['source_date'] ) ? (string) $catalog['source_date'] : '',
			'currency'      => isset( $catalog['currency'] ) && '' !== (string) $catalog['currency'] ? (string) $catalog['currency'] : 'IRT',
			'variant_count' => $variant_count,
			'category_count' => count( $categories ),
			'status'        => isset( $catalog['verification_status'] ) ? (string) $catalog['verification_status'] : '',
			'title'         => isset( $catalog['title'] ) ? (string) $catalog['title'] : '',
			// Additive V2 source fields (db = published price version, bundled = data/*.json).
			'price_version_id'  => isset( $catalog['price_version_id'] ) ? (int) $catalog['price_version_id'] : null,
			'active_source'     => isset( $catalog['active_source'] ) ? (string) $catalog['active_source'] : 'bundled',
			'effective_from'    => isset( $catalog['effective_from'] ) ? $catalog['effective_from'] : null,
			'price_valid_until' => isset( $catalog['price_valid_until'] ) ? $catalog['price_valid_until'] : null,
			'published_at'      => isset( $catalog['published_at'] ) ? $catalog['published_at'] : null,
		);
	}

	/**
	 * Count variants without any usable price for a brand's catalog.
	 *
	 * Used only by the admin brand/catalog summary; never exposed as a
	 * fabricated price. A variant counts as missing-price when its `prices`
	 * map has no non-null numeric value.
	 *
	 * @param string $slug Brand slug.
	 * @return int
	 */
	public static function missing_price_count( $slug ) {
		$catalog = self::catalog_for_slug( $slug );
		if ( null === $catalog || empty( $catalog['categories'] ) || ! is_array( $catalog['categories'] ) ) {
			return 0;
		}
		$missing = 0;
		foreach ( $catalog['categories'] as $category ) {
			if ( ! is_array( $category ) || empty( $category['variants'] ) || ! is_array( $category['variants'] ) ) {
				continue;
			}
			foreach ( $category['variants'] as $variant ) {
				if ( ! is_array( $variant ) ) {
					continue;
				}
				$has_price = false;
				if ( isset( $variant['prices'] ) && is_array( $variant['prices'] ) ) {
					foreach ( $variant['prices'] as $price ) {
						if ( is_numeric( $price ) ) {
							$has_price = true;
							break;
						}
					}
				}
				if ( ! $has_price ) {
					++$missing;
				}
			}
		}
		return $missing;
	}

	/**
	 * Brand display name for a slug (for lead brand_name auto-fill).
	 *
	 * @param string $slug Brand slug.
	 * @return string
	 */
	public static function brand_name_by_slug( $slug ) {
		$brand = self::find_raw_brand( self::sanitize_slug( $slug ) );
		return ( $brand && isset( $brand['name'] ) ) ? (string) $brand['name'] : '';
	}

	/**
	 * `GET /brands` REST handler (auth required via route permission).
	 *
	 * @return WP_REST_Response
	 */
	public static function rest_brands() {
		return new WP_REST_Response( array( 'items' => self::brand_objects() ), 200 );
	}
}
