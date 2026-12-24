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
		$brand = self::find_raw_brand( $slug );
		if ( null === $brand ) {
			self::$catalog_cache[ $slug ] = null;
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
		self::$catalog_cache[ $slug ] = $data;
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
