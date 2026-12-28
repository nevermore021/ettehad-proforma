<?php
/**
 * Versioned price lists: admin-only preview/import, publish and rollback.
 *
 * Accepted sources (never a PDF binary; PDF tables must be pasted as text):
 *   - CSV text (comma, semicolon, tab or pipe delimited; UTF-8/UTF-16 BOM)
 *   - XLSX first worksheet (ZipArchive + DOMDocument, no external libraries)
 *   - JSON `text_payload` containing the same CSV text (admin UI paste box)
 *
 * A row describes one variant of one category with one or more price columns.
 * Imports are dry-run first; creating a version stores an immutable snapshot
 * (normalized rows + built catalog JSON) in `azin_price_versions`. Publishing
 * never writes the bundled `data/*.json` files: `/catalog` prefers the
 * published database version and falls back to the bundled file.
 *
 * @package Azin_Proforma
 */

defined( 'ABSPATH' ) || exit;

if ( ! class_exists( 'Azin_Size' ) ) {
	require_once __DIR__ . '/class-azin-size.php';
}

/**
 * Price version service.
 */
class Azin_Price_Versions {

	const STATUS_DRAFT     = 'draft';
	const STATUS_PUBLISHED = 'published';
	const STATUS_ARCHIVED  = 'archived';

	const MAX_ROWS       = 5000;
	const MAX_COLUMNS    = 80;
	const MAX_CATEGORIES = 500;
	const MAX_BYTES      = 5242880; // 5 MB of CSV/XLSX/text payload.
	const MAX_XLSX_ENTRY = 20971520; // 20 MB uncompressed per XML part.
	const MAX_SHARED     = 100000;
	const MAX_CHANGED    = 500;

	/** Cap on size-review warnings added to the plan warnings list. */
	const MAX_SIZE_WARNINGS = 200;
	/** Cap on flagged size rows listed in `size_review.flagged`. */
	const MAX_SIZE_REVIEW_ROWS = 100;

	/**
	 * Register admin routes (all `manage_options` via Azin_Rest::require_admin).
	 *
	 * @return void
	 */
	public static function register_routes() {
		$ns = AZIN_PROFORMA_REST_NS;
		register_rest_route(
			$ns,
			'/admin/price-versions/preview',
			array(
				'methods'             => 'POST',
				'callback'            => array( __CLASS__, 'rest_preview' ),
				'permission_callback' => array( 'Azin_Rest', 'require_admin' ),
			)
		);
		register_rest_route(
			$ns,
			'/admin/price-versions',
			array(
				array(
					'methods'             => 'GET',
					'callback'            => array( __CLASS__, 'rest_list' ),
					'permission_callback' => array( 'Azin_Rest', 'require_admin' ),
				),
				array(
					'methods'             => 'POST',
					'callback'            => array( __CLASS__, 'rest_create' ),
					'permission_callback' => array( 'Azin_Rest', 'require_admin' ),
				),
			)
		);
		register_rest_route(
			$ns,
			'/admin/price-versions/(?P<id>\d+)/publish',
			array(
				'methods'             => 'POST',
				'callback'            => array( __CLASS__, 'rest_publish' ),
				'permission_callback' => array( 'Azin_Rest', 'require_admin' ),
			)
		);
		register_rest_route(
			$ns,
			'/admin/price-versions/(?P<id>\d+)/rollback',
			array(
				'methods'             => 'POST',
				'callback'            => array( __CLASS__, 'rest_rollback' ),
				'permission_callback' => array( 'Azin_Rest', 'require_admin' ),
			)
		);
		register_rest_route(
			$ns,
			'/admin/price-versions/(?P<id>\d+)',
			array(
				'methods'             => 'DELETE',
				'callback'            => array( __CLASS__, 'rest_delete' ),
				'permission_callback' => array( 'Azin_Rest', 'require_admin' ),
			)
		);
	}

	/* ---------------------------------------------------------------------
	 * Pure helpers (unit-tested without WordPress)
	 * ------------------------------------------------------------------ */

	/**
	 * Build a WP_Error carrying an HTTP status in `data.status`.
	 *
	 * @param string               $code    Error code.
	 * @param string               $message Message.
	 * @param int                  $status  HTTP status.
	 * @param array<string, mixed> $extra   Extra error data.
	 * @return WP_Error
	 */
	protected static function err( $code, $message, $status = 400, $extra = array() ) {
		return new WP_Error( (string) $code, (string) $message, array_merge( array( 'status' => (int) $status ), is_array( $extra ) ? $extra : array() ) );
	}

	/**
	 * Convert a value to a trimmed, control-character-free UTF-8 string.
	 *
	 * @param mixed $value Raw value.
	 * @return string
	 */
	public static function clean_text( $value ) {
		if ( ! is_scalar( $value ) ) {
			return '';
		}
		$value = (string) $value;
		$value = str_replace( array( "\xc2\xa0", "\xE2\x80\x8C", "\xEF\xBB\xBF" ), array( ' ', '', '' ), $value );
		$value = preg_replace( '/[\x00-\x08\x0B\x0C\x0E-\x1F\x7F]+/', ' ', $value );
		$value = is_string( $value ) ? $value : '';
		return trim( $value );
	}

	/**
	 * Normalize a header cell for alias matching.
	 *
	 * @param string $header Raw header.
	 * @return string
	 */
	public static function normalize_header( $header ) {
		$h = self::clean_text( $header );
		if ( function_exists( 'mb_strtolower' ) ) {
			$h = mb_strtolower( $h, 'UTF-8' );
		} else {
			$h = strtolower( $h );
		}
		$h = str_replace( array( 'ي', 'ك', 'ة', 'ۀ', 'أ', 'إ', 'ؤ', 'ى' ), array( 'ی', 'ک', 'ه', 'ه', 'ا', 'ا', 'و', 'ی' ), $h );
		$h = preg_replace( '/[\x{064B}-\x{065F}\x{0640}\x{200C}\x{200D}\x{FEFF}]+/u', ' ', $h );
		$h = preg_replace( '/[\s_\-\.\/\\\\:：,،;؛()\[\]{}（）«»"\'`]+/u', ' ', (string) $h );
		$h = preg_replace( '/\s+/u', ' ', (string) $h );
		return trim( (string) $h );
	}

	/**
	 * Alias table: canonical column => accepted header spellings.
	 *
	 * @return array<string, array<int, string>>
	 */
	public static function column_aliases() {
		return array(
			'category_id'    => array( 'category_id', 'category', 'cat_id', 'category_code', 'category_slug', 'دسته', 'کد دسته', 'کد دسته بندی', 'شناسه دسته', 'کد گروه', 'کد گروه محصول', 'گروه', 'دسته بندی', 'کد دسته‌بندی' ),
			'category_title' => array( 'category_title', 'category_name', 'cat_title', 'title_category', 'نام دسته', 'عنوان دسته', 'نام گروه', 'عنوان گروه', 'نام دسته بندی', 'عنوان دسته بندی', 'نام دسته‌بندی', 'عنوان دسته‌بندی' ),
			'variant_id'     => array( 'variant_id', 'variant', 'variant_code', 'product_id', 'product_code', 'sku', 'code', 'id', 'کد کالا', 'کد محصول', 'کد واریانت', 'کد', 'شناسه کالا', 'شناسه واریانت', 'کد فنی', 'کد محصول فنی' ),
			'title'          => array( 'title', 'variant_title', 'product_title', 'product_name', 'name', 'نام کالا', 'نام محصول', 'عنوان کالا', 'عنوان', 'نام واریانت', 'نام' ),
			'size'           => array( 'size', 'اندازه', 'سایز', 'سایز اصلی', 'اندازه اصلی', 'قطر', 'قطر اسمی', 'dimension', 'nominal_size' ),
			'spec'           => array( 'spec', 'specs', 'specification', 'specifications', 'مشخصات', 'مشخصات فنی', 'استاندارد', 'رده', 'نوع', 'شرح فنی' ),
			'description'    => array( 'description', 'desc', 'توضیحات', 'توضیح', 'شرح', 'شرح کالا', 'شرح محصول' ),
			'unit'           => array( 'unit', 'واحد', 'واحد فروش', 'واحد اندازه گیری', 'واحد اندازه‌گیری', 'واحد شمارش' ),
			'bag_count'      => array( 'bag_count', 'bagcount', 'bag', 'pack_count', 'تعداد در بسته', 'تعداد بسته', 'تعداد در کارتن', 'تعداد در هر بسته', 'تعداد بسته بندی', 'تعداد بسته‌بندی', 'تعداد' ),
			'price'          => array( 'price', 'unit_price', 'final_price', 'قیمت', 'قیمت واحد', 'قیمت فروش', 'قیمت تومان', 'مبلغ', 'قیمت هر واحد', 'قیمت فروش واحد' ),
			'price_key'      => array( 'price_key', 'pricekey', 'key', 'کلید قیمت', 'کد ستون قیمت', 'ستون قیمت', 'شناسه قیمت' ),
			'price_label'    => array( 'price_label', 'pricelabel', 'label', 'عنوان قیمت', 'نام ستون قیمت', 'برچسب قیمت', 'نام قیمت' ),
			// Export-only size metadata columns. They are recognised so a CSV
			// exported by this plugin can be re-imported without unknown_column
			// warnings; the importer always recomputes the metadata from `size`.
			'size_normalized_text'      => array( 'size_normalized_text', 'size_normalized', 'normalized_size_text' ),
			'size_key'                  => array( 'size_key', 'normalized_key', 'size_normalized_key' ),
			'size_kind'                 => array( 'size_kind', 'size_type' ),
			'size_unit'                 => array( 'size_unit' ),
			'size_value_mm'             => array( 'size_value_mm', 'size_mm' ),
			'size_measurement_type'     => array( 'size_measurement_type' ),
			'size_hybrid'               => array( 'size_hybrid' ),
			'size_match_type'           => array( 'size_match_type', 'size_match' ),
			'size_review_status'        => array( 'size_review_status', 'size_review' ),
			'size_needs_review'         => array( 'size_needs_review', 'needs_review' ),
			'size_needs_confirmation'   => array( 'size_needs_confirmation' ),
			'size_auto_mapped'          => array( 'size_auto_mapped' ),
			'size_custom'               => array( 'size_custom' ),
			'size_flags'                => array( 'size_flags' ),
			'size_reference_variant_id' => array( 'size_reference_variant_id' ),
			'size_reference_raw'        => array( 'size_reference_raw' ),
			'size_dn'                   => array( 'size_dn' ),
			'size_nps'                  => array( 'size_nps' ),
			'size_od'                   => array( 'size_od' ),
			'size_standard_reference'   => array( 'size_standard_reference' ),
		);
	}

	/**
	 * Map raw header cells to canonical columns and price-column descriptors.
	 *
	 * Price columns are the generic `price`/`قیمت` column, any `price_<key>`
	 * column and any Persian `قیمت <label>` header not already an alias.
	 *
	 * @param array<int, mixed> $headers Raw header cells.
	 * @return array{columns:array<string,int>,prices:array<int,array<string,mixed>>,unknown:array<int,string>,errors:array<int,array<string,mixed>>,has_price_key:bool}
	 */
	public static function map_headers( $headers ) {
		$aliases = array();
		foreach ( self::column_aliases() as $canonical => $list ) {
			foreach ( $list as $alias ) {
				$aliases[ self::normalize_header( $alias ) ] = $canonical;
			}
		}
		$columns = array();
		$prices  = array();
		$unknown = array();
		$errors  = array();

		foreach ( array_values( (array) $headers ) as $index => $raw_cell ) {
			$raw = self::clean_text( $raw_cell );
			if ( '' === $raw ) {
				continue;
			}
			$norm = self::normalize_header( $raw );
			if ( '' === $norm ) {
				continue;
			}
			if ( isset( $aliases[ $norm ] ) ) {
				$canonical = $aliases[ $norm ];
				if ( isset( $columns[ $canonical ] ) ) {
					$errors[] = array(
						'row'     => 1,
						'column'  => $raw,
						'code'    => 'duplicate_header',
						'message' => 'ستون «' . $raw . '» تکراری است؛ هر ستون فقط یک بار مجاز است.',
					);
					continue;
				}
				$columns[ $canonical ] = (int) $index;
				if ( 'price' === $canonical ) {
					$prices[] = array(
						'index'    => (int) $index,
						'header'   => $raw,
						'label'    => 'قیمت',
						'key_hint' => '',
						'generic'  => true,
					);
				}
				continue;
			}
			// `price_light`, `price heavy`, `قیمت سبک`, `قیمت سنگین`, ...
			if ( preg_match( '/^(?:price|قیمت)\s+(.+)$/u', $norm, $m ) ) {
				$suffix = trim( (string) $m[1] );
				$label  = $suffix;
				if ( preg_match( '/^\s*(?:price|قیمت)\s*[_\- ]?\s*(.+)$/iu', $raw, $lm ) ) {
					$label = trim( (string) $lm[1] );
				}
				$label = self::clean_text( $label );
				if ( Azin_Price_Versions::str_len( $label ) > 100 ) {
					$label = Azin_Price_Versions::str_cut( $label, 100 );
				}
				$hint = '';
				if ( '' !== $suffix && preg_match( '/^[a-z][a-z0-9 _]*$/', $suffix ) ) {
					$hint = trim( (string) preg_replace( '/\s+/', '_', $suffix ) );
					$hint = substr( (string) preg_replace( '/[^a-z0-9_]/', '', $hint ), 0, 40 );
				}
				$prices[] = array(
					'index'    => (int) $index,
					'header'   => $raw,
					'label'    => '' !== $label ? $label : $suffix,
					'key_hint' => $hint,
					'generic'  => false,
				);
				continue;
			}
			$unknown[ (int) $index ] = $raw;
		}

		return array(
			'columns'       => $columns,
			'prices'        => $prices,
			'unknown'       => $unknown,
			'errors'        => $errors,
			'has_price_key' => isset( $columns['price_key'] ),
		);
	}

	/**
	 * Whether a price cell is the explicit "no price / on request" marker.
	 *
	 * The canonical catalogs store such cells as JSON null and render them as
	 * `*` (تماس بگیرید).  Only the bare marker is accepted; an empty cell is
	 * still a missing price so a forgotten column cannot silently become
	 * "no price".
	 *
	 * @param mixed $raw Raw cell.
	 * @return bool
	 */
	public static function is_no_price_marker( $raw ) {
		if ( ! is_scalar( $raw ) ) {
			return false;
		}
		$value = self::clean_text( $raw );
		return '' !== $value && 0 === strpos( $value, '*' );
	}

	/**
	 * Normalize a price cell to a non-negative integer Toman amount.
	 *
	 * Accepts Persian/Arabic digits, thousands separators, a leading `+`, and
	 * an integral numeric form such as `47000.0` or Excel `4.7E+4`. Fractions,
	 * negatives, currency words and anything else are rejected (null).
	 *
	 * @param mixed $raw Raw cell.
	 * @return int|null
	 */
	public static function normalize_price( $raw ) {
		if ( is_int( $raw ) ) {
			return ( $raw >= 0 && $raw <= 9000000000000000 ) ? $raw : null;
		}
		if ( is_float( $raw ) ) {
			if ( ! is_finite( $raw ) || $raw < 0 || $raw > 9000000000000000 || floor( $raw ) !== $raw ) {
				return null;
			}
			return (int) $raw;
		}
		$value = self::clean_text( $raw );
		if ( '' === $value ) {
			return null;
		}
		$value = Azin_Util::to_digits( $value );
		$value = str_replace( array( ' ', "\xc2\xa0", '_' ), '', $value );
		$value = preg_replace( '/^\+/', '', $value );
		$value = is_string( $value ) ? $value : '';
		// Thousands separators must be grouped correctly; `47000,5` (a decimal
		// comma) or malformed grouping is rejected instead of becoming 470005.
		if ( false !== strpos( $value, ',' ) || false !== strpos( $value, '٬' ) ) {
			if ( ! preg_match( '/^\d{1,3}(?:[,٬]\d{3})+(?:\.0+)?$/u', $value ) ) {
				return null;
			}
			$value = str_replace( array( ',', '٬' ), '', $value );
		}
		if ( preg_match( '/^\d+(?:\.0+)?$/', $value ) ) {
			$digits = (string) preg_replace( '/\.0+$/', '', $value );
			$digits = ltrim( $digits, '0' );
			if ( '' === $digits ) {
				$digits = '0';
			}
			if ( strlen( $digits ) > 16 ) {
				return null;
			}
			$int = (int) $digits;
			return ( (string) $int === $digits && $int <= 9000000000000000 ) ? $int : null;
		}
		// Excel sometimes stores large integers in scientific notation.
		if ( preg_match( '/^\d+(?:\.\d+)?[eE]\+?\d+$/', $value ) ) {
			$float = (float) $value;
			if ( is_finite( $float ) && $float >= 0 && $float <= 9000000000000000 && floor( $float ) === $float ) {
				return (int) $float;
			}
		}
		return null;
	}

	/**
	 * Normalize a non-negative integer cell (bag counts etc.).
	 *
	 * @param mixed $raw Raw cell.
	 * @return int|null Null when empty or invalid.
	 */
	public static function normalize_nonneg_int( $raw ) {
		$value = self::clean_text( $raw );
		if ( '' === $value ) {
			return null;
		}
		$value = Azin_Util::to_digits( $value );
		$value = str_replace( array( ',', '٬', ' ', '_' ), '', $value );
		if ( ! preg_match( '/^\d+$/', $value ) ) {
			return null;
		}
		$int = (int) $value;
		return ( $int >= 0 && $int <= 1000000000 ) ? $int : null;
	}

	/**
	 * Multibyte-safe length.
	 *
	 * @param string $value Value.
	 * @return int
	 */
	public static function str_len( $value ) {
		return function_exists( 'mb_strlen' ) ? (int) mb_strlen( (string) $value, 'UTF-8' ) : strlen( (string) $value );
	}

	/**
	 * Multibyte-safe cut.
	 *
	 * @param string $value Value.
	 * @param int    $max   Max characters.
	 * @return string
	 */
	public static function str_cut( $value, $max ) {
		$value = (string) $value;
		if ( self::str_len( $value ) <= (int) $max ) {
			return $value;
		}
		return function_exists( 'mb_substr' ) ? mb_substr( $value, 0, (int) $max, 'UTF-8' ) : substr( $value, 0, (int) $max );
	}

	/**
	 * Normalize a category/variant id (lowercase ASCII slug).
	 *
	 * @param mixed $raw Raw id.
	 * @return string Empty when invalid.
	 */
	public static function normalize_id( $raw ) {
		$value = self::clean_text( $raw );
		if ( '' === $value ) {
			return '';
		}
		$value = strtolower( $value );
		if ( ! preg_match( '/^[a-z0-9][a-z0-9._\-]{0,99}$/', $value ) ) {
			return '';
		}
		return $value;
	}

	/**
	 * Normalize a price column key for long-format imports.
	 *
	 * @param mixed $raw Raw key.
	 * @return string Empty when invalid.
	 */
	public static function normalize_price_key( $raw ) {
		$value = strtolower( self::clean_text( $raw ) );
		if ( '' === $value || ! preg_match( '/^[a-z][a-z0-9_]{0,39}$/', $value ) ) {
			return '';
		}
		return $value;
	}

	/**
	 * Whether a raw size cell is valid (non-empty, <= 100 chars, no controls).
	 *
	 * @param mixed $raw Raw size.
	 * @return bool
	 */
	public static function size_is_valid( $raw ) {
		$value = self::clean_text( $raw );
		return '' !== $value && self::str_len( $value ) <= 100;
	}

	/**
	 * Normalize a size cell (string is kept verbatim, e.g. `2/5`, `2"`, `25 mm`).
	 *
	 * @param mixed $raw Raw size.
	 * @return string
	 */
	public static function normalize_size( $raw ) {
		return self::str_cut( self::clean_text( $raw ), 100 );
	}

	/**
	 * Whether a raw unit cell is valid: empty is allowed (defaults), <= 50 chars.
	 *
	 * @param mixed $raw Raw unit.
	 * @return bool
	 */
	public static function unit_is_valid( $raw ) {
		$value = self::clean_text( $raw );
		return self::str_len( $value ) <= 50;
	}

	/**
	 * Normalize a unit; empty means the catalog default «عدد».
	 *
	 * @param mixed $raw Raw unit.
	 * @return string
	 */
	public static function normalize_unit( $raw ) {
		$value = self::str_cut( self::clean_text( $raw ), 50 );
		return '' !== $value ? $value : 'عدد';
	}

	/**
	 * Strip UTF-8 BOM / convert UTF-16 BOM text to UTF-8.
	 *
	 * @param string $text Raw text.
	 * @return array{text:string,encoding:string}
	 */
	protected static function normalize_text_encoding( $text ) {
		$text = (string) $text;
		if ( 0 === strncmp( $text, "\xEF\xBB\xBF", 3 ) ) {
			return array( 'text' => substr( $text, 3 ), 'encoding' => 'UTF-8-BOM' );
		}
		if ( 0 === strncmp( $text, "\xFF\xFE", 2 ) ) {
			$converted = function_exists( 'mb_convert_encoding' ) ? mb_convert_encoding( substr( $text, 2 ), 'UTF-8', 'UTF-16LE' ) : '';
			return array( 'text' => is_string( $converted ) ? $converted : '', 'encoding' => 'UTF-16LE' );
		}
		if ( 0 === strncmp( $text, "\xFE\xFF", 2 ) ) {
			$converted = function_exists( 'mb_convert_encoding' ) ? mb_convert_encoding( substr( $text, 2 ), 'UTF-8', 'UTF-16BE' ) : '';
			return array( 'text' => is_string( $converted ) ? $converted : '', 'encoding' => 'UTF-16BE' );
		}
		if ( function_exists( 'mb_check_encoding' ) && ! mb_check_encoding( $text, 'UTF-8' ) && function_exists( 'mb_convert_encoding' ) ) {
			$converted = mb_convert_encoding( $text, 'UTF-8', 'Windows-1256' );
			if ( is_string( $converted ) && mb_check_encoding( $converted, 'UTF-8' ) ) {
				return array( 'text' => $converted, 'encoding' => 'Windows-1256' );
			}
		}
		return array( 'text' => $text, 'encoding' => 'UTF-8' );
	}

	/**
	 * Detect the CSV delimiter from the first non-empty line.
	 *
	 * @param string $text CSV text.
	 * @return string
	 */
	protected static function detect_delimiter( $text ) {
		$first = '';
		foreach ( preg_split( '/\r\n|\r|\n/', (string) $text ) as $line ) {
			if ( '' !== trim( (string) $line ) ) {
				$first = (string) $line;
				break;
			}
		}
		if ( '' === $first ) {
			return ',';
		}
		$best      = ',';
		$best_count = 0;
		foreach ( array( ',', ';', "\t", '|' ) as $candidate ) {
			$count   = 0;
			$in_quote = false;
			$len     = strlen( $first );
			for ( $i = 0; $i < $len; $i++ ) {
				$ch = $first[ $i ];
				if ( '"' === $ch ) {
					if ( $in_quote && $i + 1 < $len && '"' === $first[ $i + 1 ] ) {
						++$i;
						continue;
					}
					$in_quote = ! $in_quote;
				} elseif ( ! $in_quote && $ch === $candidate ) {
					++$count;
				}
			}
			if ( $count > $best_count ) {
				$best_count = $count;
				$best       = $candidate;
			}
		}
		return $best;
	}

	/**
	 * Parse CSV/TSV/semicolon text into a header row and numbered data rows.
	 *
	 * The first non-empty record is the header (row 1). Fully empty records are
	 * skipped. Quoted fields and embedded newlines are supported through
	 * fgetcsv(); rows beyond MAX_ROWS are rejected.
	 *
	 * @param string $text Raw CSV text.
	 * @return array{header:array<int,string>,data:array<int,array{row:int,cells:array<int,string>}>,meta:array<string,mixed>}|WP_Error
	 */
	public static function parse_csv_text( $text ) {
		$text = (string) $text;
		if ( '' === trim( $text ) ) {
			return self::err( 'azin_import_empty', 'فایل یا متن ورودی خالی است.', 400 );
		}
		$normalized = self::normalize_text_encoding( $text );
		$text       = (string) $normalized['text'];
		$delimiter  = self::detect_delimiter( $text );

		$handle = fopen( 'php://temp', 'r+' );
		if ( false === $handle ) {
			return self::err( 'azin_import_parse_failed', 'پردازش فایل CSV ناموفق بود.', 400 );
		}
		fwrite( $handle, $text );
		rewind( $handle );

		$header      = null;
		$data        = array();
		$record      = 0;
		$data_count  = 0;
		$saw_too_many = false;
		while ( false !== ( $cells = fgetcsv( $handle, 0, $delimiter, '"', '' ) ) ) {
			++$record;
			if ( ! is_array( $cells ) || array( null ) === $cells ) {
				continue;
			}
			$cleaned = array();
			$nonempty = false;
			foreach ( $cells as $cell ) {
				$cell = (string) $cell;
				if ( '' !== trim( $cell ) ) {
					$nonempty = true;
				}
				$cleaned[] = $cell;
			}
			if ( ! $nonempty ) {
				continue;
			}
			if ( null === $header ) {
				$header = $cleaned;
				continue;
			}
			++$data_count;
			if ( $data_count > self::MAX_ROWS ) {
				$saw_too_many = true;
				break;
			}
			$data[] = array( 'row' => $record, 'cells' => $cleaned );
		}
		fclose( $handle );

		if ( null === $header || empty( $header ) ) {
			return self::err( 'azin_import_empty', 'ردیف سرستون‌ها در ورودی پیدا نشد.', 400 );
		}
		if ( count( $header ) > self::MAX_COLUMNS ) {
			return self::err( 'azin_import_too_many_columns', 'تعداد ستون‌های فایل بیش از حد مجاز است (حداکثر ' . self::MAX_COLUMNS . ').', 400 );
		}
		if ( $saw_too_many ) {
			return self::err( 'azin_import_too_many_rows', 'تعداد ردیف‌های فایل بیش از حد مجاز است (حداکثر ' . self::MAX_ROWS . ' ردیف).', 400 );
		}
		return array(
			'header' => array_values( array_map( 'strval', $header ) ),
			'data'   => $data,
			'meta'   => array(
				'format'    => 'csv',
				'delimiter' => $delimiter,
				'encoding'  => (string) $normalized['encoding'],
				'records'   => $record,
			),
		);
	}

	/**
	 * Load an XML string safely (no DTD/entity expansion, no network).
	 *
	 * @param string $xml XML text.
	 * @return DOMDocument|WP_Error
	 */
	public static function load_xml( $xml ) {
		if ( ! class_exists( 'DOMDocument' ) ) {
			return self::err( 'azin_xlsx_unsupported', 'پردازش فایل XLSX روی این سرور پشتیبانی نمی‌شود؛ فایل را CSV ذخیره و وارد کنید.', 400 );
		}
		if ( preg_match( '/<!(?:DOCTYPE|ENTITY)/i', $xml ) ) {
			return self::err( 'azin_xlsx_invalid', 'ساختار XML فایل XLSX نامعتبر است.', 400 );
		}
		$previous = libxml_use_internal_errors( true );
		$dom      = new DOMDocument();
		$ok       = $dom->loadXML( $xml, LIBXML_NONET | LIBXML_NOERROR | LIBXML_NOWARNING );
		libxml_clear_errors();
		libxml_use_internal_errors( $previous );
		if ( ! $ok ) {
			return self::err( 'azin_xlsx_invalid', 'خواندن محتوای فایل XLSX ناموفق بود.', 400 );
		}
		return $dom;
	}

	/**
	 * Column index from an A1-style cell reference (A=0, Z=25, AA=26).
	 *
	 * @param string $ref Cell ref.
	 * @return int -1 when invalid.
	 */
	public static function column_index_from_ref( $ref ) {
		if ( ! preg_match( '/^([A-Z]{1,3})/', strtoupper( (string) $ref ), $m ) ) {
			return -1;
		}
		$index = 0;
		$len   = strlen( $m[1] );
		for ( $i = 0; $i < $len; $i++ ) {
			$index = $index * 26 + ( ord( $m[1][ $i ] ) - 64 );
		}
		return $index - 1;
	}

	/**
	 * Parse the first worksheet of an XLSX file.
	 *
	 * Supports shared strings, inline strings, formula cached values and
	 * sparse cells. Only row/cell text is read; formulas are never evaluated.
	 * ZIP entry sizes and row/column counts are capped to limit zip bombs.
	 *
	 * @param string $bytes Raw XLSX bytes.
	 * @return array{header:array<int,string>,data:array<int,array{row:int,cells:array<int,string>}>,meta:array<string,mixed>}|WP_Error
	 */
	public static function parse_xlsx_bytes( $bytes ) {
		if ( ! class_exists( 'ZipArchive' ) || ! class_exists( 'DOMDocument' ) ) {
			return self::err( 'azin_xlsx_unsupported', 'پردازش فایل XLSX روی این سرور پشتیبانی نمی‌شود؛ فایل را CSV ذخیره و وارد کنید.', 400 );
		}
		$bytes = (string) $bytes;
		if ( '' === $bytes ) {
			return self::err( 'azin_import_empty', 'فایل XLSX خالی است.', 400 );
		}
		$tmp = function_exists( 'tempnam' ) ? tempnam( sys_get_temp_dir(), 'azin_xlsx_' ) : false;
		if ( false === $tmp ) {
			return self::err( 'azin_import_parse_failed', 'پردازش فایل XLSX ناموفق بود.', 400 );
		}
		$written = file_put_contents( $tmp, $bytes ); // phpcs:ignore WordPress.WP.AlternativeFunctions.file_system_operations_file_put_contents
		if ( false === $written ) {
			@unlink( $tmp ); // phpcs:ignore WordPress.PHP.NoSilencedErrors.Discouraged
			return self::err( 'azin_import_parse_failed', 'پردازش فایل XLSX ناموفق بود.', 400 );
		}

		$zip = new ZipArchive();
		$open = $zip->open( $tmp );
		if ( true !== $open ) {
			@unlink( $tmp ); // phpcs:ignore WordPress.PHP.NoSilencedErrors.Discouraged
			return self::err( 'azin_xlsx_invalid', 'فایل XLSX معتبر نیست یا خراب است.', 400 );
		}

		$read_entry = static function ( $name, $limit ) use ( $zip ) {
			$stat = $zip->statName( $name );
			if ( ! is_array( $stat ) || ! isset( $stat['size'] ) || (int) $stat['size'] > $limit ) {
				return null;
			}
			$content = $zip->getFromName( $name );
			return is_string( $content ) ? $content : null;
		};

		$errors  = array();
		$shared  = array();
		$shared_xml = $read_entry( 'xl/sharedStrings.xml', self::MAX_XLSX_ENTRY );
		if ( is_string( $shared_xml ) ) {
			$dom = self::load_xml( $shared_xml );
			if ( is_wp_error( $dom ) ) {
				$zip->close();
				@unlink( $tmp ); // phpcs:ignore WordPress.PHP.NoSilencedErrors.Discouraged
				return $dom;
			}
			$si_list = $dom->getElementsByTagName( 'si' );
			if ( $si_list->length > self::MAX_SHARED ) {
				$zip->close();
				@unlink( $tmp ); // phpcs:ignore WordPress.PHP.NoSilencedErrors.Discouraged
				return self::err( 'azin_xlsx_invalid', 'تعداد رشته‌های فایل XLSX بیش از حد مجاز است.', 400 );
			}
			foreach ( $si_list as $si ) {
				$text  = '';
				$nodes = $si->getElementsByTagName( 't' );
				foreach ( $nodes as $t_node ) {
					$text .= $t_node->textContent;
				}
				$shared[] = $text;
			}
		}

		// Locate the first worksheet through workbook.xml + relationships,
		// falling back to sheet1.xml / the first xl/worksheets/*.xml entry.
		$sheet_path = '';
		$sheet_name = '';
		$workbook_xml = $read_entry( 'xl/workbook.xml', self::MAX_XLSX_ENTRY );
		if ( is_string( $workbook_xml ) ) {
			$wb = self::load_xml( $workbook_xml );
			if ( ! is_wp_error( $wb ) ) {
				$sheets = $wb->getElementsByTagName( 'sheet' );
				if ( $sheets->length > 0 ) {
					$first      = $sheets->item( 0 );
					$sheet_name = (string) $first->getAttribute( 'name' );
					$rid        = $first->getAttributeNS( 'http://schemas.openxmlformats.org/officeDocument/2006/relationships', 'id' );
					if ( '' === $rid ) {
						$rid = $first->getAttribute( 'r:id' );
					}
					$rels_xml = $read_entry( 'xl/_rels/workbook.xml.rels', self::MAX_XLSX_ENTRY );
					if ( '' !== $rid && is_string( $rels_xml ) ) {
						$rels = self::load_xml( $rels_xml );
						if ( ! is_wp_error( $rels ) ) {
							foreach ( $rels->getElementsByTagName( 'Relationship' ) as $rel ) {
								if ( (string) $rel->getAttribute( 'Id' ) !== $rid ) {
									continue;
								}
								$target = (string) $rel->getAttribute( 'Target' );
								$target = ltrim( str_replace( '\\', '/', $target ), '/' );
								if ( 0 === strpos( $target, 'xl/' ) ) {
									$candidate = $target;
								} else {
									$candidate = 'xl/' . ltrim( $target, '/' );
								}
								if ( is_array( $zip->statName( $candidate ) ) ) {
									$sheet_path = $candidate;
								}
								break;
							}
						}
					}
				}
			}
		}
		if ( '' === $sheet_path && is_array( $zip->statName( 'xl/worksheets/sheet1.xml' ) ) ) {
			$sheet_path = 'xl/worksheets/sheet1.xml';
		}
		if ( '' === $sheet_path ) {
			for ( $i = 0; $i < $zip->numFiles; $i++ ) {
				$name = (string) $zip->getNameIndex( $i );
				if ( preg_match( '#^xl/worksheets/sheet[^/]*\.xml$#i', $name ) ) {
					$sheet_path = $name;
					break;
				}
			}
		}
		if ( '' === $sheet_path ) {
			$zip->close();
			@unlink( $tmp ); // phpcs:ignore WordPress.PHP.NoSilencedErrors.Discouraged
			return self::err( 'azin_xlsx_invalid', 'کاربرگ (sheet) در فایل XLSX پیدا نشد.', 400 );
		}
		$sheet_xml = $read_entry( $sheet_path, self::MAX_XLSX_ENTRY );
		if ( ! is_string( $sheet_xml ) ) {
			$zip->close();
			@unlink( $tmp ); // phpcs:ignore WordPress.PHP.NoSilencedErrors.Discouraged
			return self::err( 'azin_xlsx_invalid', 'حجم کاربرگ XLSX بیش از حد مجاز است یا خواندن آن ناموفق بود.', 400 );
		}
		$zip->close();
		@unlink( $tmp ); // phpcs:ignore WordPress.PHP.NoSilencedErrors.Discouraged

		$sheet = self::load_xml( $sheet_xml );
		if ( is_wp_error( $sheet ) ) {
			return $sheet;
		}

		$header      = null;
		$data        = array();
		$data_count  = 0;
		$max_col     = 0;
		$auto_row    = 0;
		$rows        = $sheet->getElementsByTagName( 'row' );
		foreach ( $rows as $row_node ) {
			++$auto_row;
			$row_number = (int) $row_node->getAttribute( 'r' );
			if ( $row_number <= 0 ) {
				$row_number = $auto_row;
			}
			$cells     = array();
			$nonempty  = false;
			$auto_col  = 0;
			$col_nodes = $row_node->getElementsByTagName( 'c' );
			foreach ( $col_nodes as $cell_node ) {
				$ref = (string) $cell_node->getAttribute( 'r' );
				$col = '' !== $ref ? self::column_index_from_ref( $ref ) : $auto_col;
				if ( $col < 0 ) {
					$col = $auto_col;
				}
				$auto_col = $col + 1;
				if ( $col >= self::MAX_COLUMNS ) {
					$errors[] = array(
						'row'     => $row_number,
						'column'  => '',
						'code'    => 'too_many_columns',
						'message' => 'تعداد ستون‌های ردیف ' . $row_number . ' بیش از حد مجاز است (حداکثر ' . self::MAX_COLUMNS . ').',
					);
					continue;
				}
				$type = (string) $cell_node->getAttribute( 't' );
				$text = '';
				if ( 'inlineStr' === $type ) {
					$is_nodes = $cell_node->getElementsByTagName( 't' );
					foreach ( $is_nodes as $t_node ) {
						$text .= $t_node->textContent;
					}
				} else {
					$v_nodes = $cell_node->getElementsByTagName( 'v' );
					$raw_v   = $v_nodes->length > 0 ? (string) $v_nodes->item( 0 )->textContent : '';
					if ( 's' === $type ) {
						$idx  = (int) $raw_v;
						$text = isset( $shared[ $idx ] ) ? (string) $shared[ $idx ] : '';
					} elseif ( 'b' === $type ) {
						$text = '1' === $raw_v ? '1' : '0';
					} else {
						// Numeric, str (cached formula string), date ISO, error.
						$text = $raw_v;
					}
				}
				$cells[ $col ] = $text;
				if ( '' !== trim( $text ) ) {
					$nonempty = true;
				}
				if ( $col + 1 > $max_col ) {
					$max_col = $col + 1;
				}
			}
			if ( ! $nonempty ) {
				continue;
			}
			$dense = array();
			for ( $c = 0; $c < $max_col; $c++ ) {
				$dense[ $c ] = isset( $cells[ $c ] ) ? (string) $cells[ $c ] : '';
			}
			if ( null === $header ) {
				$header = $dense;
				continue;
			}
			++$data_count;
			if ( $data_count > self::MAX_ROWS ) {
				return self::err( 'azin_import_too_many_rows', 'تعداد ردیف‌های فایل بیش از حد مجاز است (حداکثر ' . self::MAX_ROWS . ' ردیف).', 400 );
			}
			$data[] = array( 'row' => $row_number, 'cells' => $dense );
		}

		if ( ! empty( $errors ) ) {
			return self::err( 'azin_import_too_many_columns', 'تعداد ستون‌های فایل بیش از حد مجاز است (حداکثر ' . self::MAX_COLUMNS . ').', 400, array( 'errors' => $errors ) );
		}
		if ( null === $header || empty( $header ) ) {
			return self::err( 'azin_import_empty', 'کاربرگ XLSX خالی است یا ردیف سرستون‌ها پیدا نشد.', 400 );
		}
		// A header row may have fewer filled cells than a later data row: pad
		// the header to the widest row using empty header names.
		$width = max( count( $header ), $max_col );
		$header = array_pad( $header, $width, '' );
		foreach ( $data as $i => $d ) {
			$data[ $i ]['cells'] = array_pad( $d['cells'], $width, '' );
		}
		return array(
			'header' => array_values( array_map( 'strval', $header ) ),
			'data'   => $data,
			'meta'   => array(
				'format' => 'xlsx',
				'sheet'  => '' !== $sheet_name ? $sheet_name : 'Sheet1',
			),
		);
	}

	/**
	 * Turn a match of source bytes into a header + data rows.
	 *
	 * @param string               $text_payload Raw pasted text (CSV). Wins over a file when non-empty.
	 * @param array<string,mixed>|null $file      Uploaded file array (name/tmp_name/error/size).
	 * @param string               $source_name_override Optional label.
	 * @return array{header:array<int,string>,data:array<int,array{row:int,cells:array<int,string>}>,meta:array<string,mixed>,source_name:string,sha256:string,bytes:int}|WP_Error
	 */
	public static function read_source( $text_payload, $file = null, $source_name_override = '' ) {
		$text = is_string( $text_payload ) ? $text_payload : '';
		if ( '' !== trim( $text ) ) {
			if ( strlen( $text ) > self::MAX_BYTES ) {
				return self::err( 'azin_import_too_large', 'متن ورودی بیش از حد مجاز است (حداکثر ۵ مگابایت).', 400 );
			}
			$trimmed = ltrim( $text );
			if ( 0 === strncmp( $trimmed, '%PDF-', 5 ) ) {
				return self::pdf_unsupported_error();
			}
			$parsed = self::parse_csv_text( $text );
			if ( is_wp_error( $parsed ) ) {
				return $parsed;
			}
			$name = self::clean_text( $source_name_override );
			if ( '' === $name ) {
				$name = 'pasted-text.csv';
			}
			$parsed['source_name'] = self::str_cut( $name, 190 );
			$parsed['sha256']      = hash( 'sha256', $text );
			$parsed['bytes']       = strlen( $text );
			$parsed['meta']        = array_merge( array( 'source_name' => $parsed['source_name'], 'bytes' => $parsed['bytes'] ), $parsed['meta'] );
			return $parsed;
		}

		if ( is_array( $file ) && ( ! empty( $file['name'] ) || ! empty( $file['tmp_name'] ) ) ) {
			$upload = self::validate_upload( $file );
			if ( is_wp_error( $upload ) ) {
				return $upload;
			}
			$bytes = @file_get_contents( $upload['tmp_name'] ); // phpcs:ignore WordPress.PHP.NoSilencedErrors.Discouraged, WordPress.WP.AlternativeFunctions.file_get_contents_file_get_contents
			if ( ! is_string( $bytes ) || '' === $bytes ) {
				return self::err( 'azin_import_empty', 'فایل ورودی خالی یا غیرقابل‌خواندن است.', 400 );
			}
			if ( 0 === strncmp( $bytes, '%PDF-', 5 ) ) {
				return self::pdf_unsupported_error();
			}
			if ( 0 === strncmp( $bytes, "PK\x03\x04", 4 ) ) {
				$parsed = self::parse_xlsx_bytes( $bytes );
			} elseif ( 0 === strncmp( $bytes, "PK\x05\x06", 4 ) || 0 === strncmp( $bytes, "PK\x07\x08", 4 ) ) {
				return self::err( 'azin_xlsx_invalid', 'فایل XLSX معتبر نیست یا خالی است.', 400 );
			} else {
				// Reject other binary formats (images, docx-like OLE, ...).
				if ( false !== strpos( $bytes, "\0" ) ) {
					return self::err( 'azin_import_file_unsupported', 'نوع فایل پشتیبانی نمی‌شود. فایل CSV (UTF-8) یا XLSX بارگذاری کنید؛ برای PDF، جدول را به‌صورت متن در text_payload بچسبانید.', 400 );
				}
				$parsed = self::parse_csv_text( $bytes );
			}
			if ( is_wp_error( $parsed ) ) {
				return $parsed;
			}
			$override = self::clean_text( $source_name_override );
			$name = '' !== $override ? $override : self::str_cut( self::clean_text( basename( (string) $upload['name'] ) ), 190 );
			if ( '' === $name ) {
				$name = 'import';
			}
			$parsed['source_name'] = $name;
			$parsed['sha256']      = hash( 'sha256', $bytes );
			$parsed['bytes']       = strlen( $bytes );
			$parsed['meta']        = array_merge( array( 'source_name' => $name, 'bytes' => strlen( $bytes ) ), $parsed['meta'] );
			return $parsed;
		}

		return self::err( 'azin_import_missing', 'ورودی لیست قیمت را ارسال کنید: متن CSV در text_payload یا فایل CSV/XLSX در فیلد file.', 400 );
	}

	/**
	 * Explicit error for a PDF binary upload (text pasted as text_payload is allowed).
	 *
	 * @return WP_Error
	 */
	protected static function pdf_unsupported_error() {
		return self::err(
			'azin_pdf_import_unsupported',
			'ورود مستقیم فایل PDF پشتیبانی نمی‌شود. جدول PDF را به‌صورت متن (CSV) کپی و در text_payload بچسبانید یا فایل را CSV/XLSX ذخیره کنید.',
			400
		);
	}

	/**
	 * Validate an uploaded file array.
	 *
	 * @param array<string,mixed> $file $_FILES-style entry.
	 * @return array{name:string,tmp_name:string,size:int}|WP_Error
	 */
	public static function validate_upload( $file ) {
		if ( ! is_array( $file ) ) {
			return self::err( 'azin_import_missing', 'فایلی برای بارگذاری ارسال نشده است.', 400 );
		}
		$code = isset( $file['error'] ) ? (int) $file['error'] : UPLOAD_ERR_OK;
		if ( UPLOAD_ERR_NO_FILE === $code ) {
			return self::err( 'azin_import_missing', 'فایلی برای بارگذاری انتخاب نشده است.', 400 );
		}
		if ( UPLOAD_ERR_OK !== $code ) {
			if ( in_array( $code, array( UPLOAD_ERR_INI_SIZE, UPLOAD_ERR_FORM_SIZE ), true ) ) {
				return self::err( 'azin_import_too_large', 'حجم فایل بیش از حد مجاز است (حداکثر ۵ مگابایت).', 400 );
			}
			return self::err( 'azin_import_upload_failed', 'بارگذاری فایل ناموفق بود. لطفاً دوباره تلاش کنید.', 400 );
		}
		$tmp  = isset( $file['tmp_name'] ) && is_string( $file['tmp_name'] ) ? $file['tmp_name'] : '';
		$name = isset( $file['name'] ) && is_string( $file['name'] ) ? $file['name'] : '';
		if ( '' === $tmp || ! is_file( $tmp ) || ! is_readable( $tmp ) ) {
			return self::err( 'azin_import_upload_failed', 'بارگذاری فایل ناموفق بود. لطفاً دوباره تلاش کنید.', 400 );
		}
		$size = @filesize( $tmp ); // phpcs:ignore WordPress.PHP.NoSilencedErrors.Discouraged
		if ( false === $size || $size <= 0 ) {
			return self::err( 'azin_import_empty', 'فایل ورودی خالی است.', 400 );
		}
		if ( $size > self::MAX_BYTES ) {
			return self::err( 'azin_import_too_large', 'حجم فایل بیش از حد مجاز است (حداکثر ۵ مگابایت).', 400 );
		}
		return array( 'name' => $name, 'tmp_name' => $tmp, 'size' => (int) $size );
	}

	/* ---------------------------------------------------------------------
	 * Import planning / catalog building (pure; no DB writes)
	 * ------------------------------------------------------------------ */

	/**
	 * Resolve price-column descriptors to concrete keys/labels for a category.
	 *
	 * generic `price` → the single existing category column, else `unit_price`.
	 * `price_<hint>` → existing key, else existing column with the same label,
	 * else the hint itself. Persian `قیمت <label>` → existing column whose
	 * label matches the suffix, else `p1`, `p2`, ...
	 *
	 * @param array<int,array<string,mixed>> $price_cols Descriptors from map_headers().
	 * @param array<string,mixed>|null       $base_cat   Existing catalog category.
	 * @return array{columns:array<int,array{key:string,label:string,index:int,generic:bool}>,errors:array<int,array<string,mixed>>}
	 */
	public static function resolve_price_columns( $price_cols, $base_cat = null ) {
		$base_cols = array();
		if ( is_array( $base_cat ) && isset( $base_cat['columns'] ) && is_array( $base_cat['columns'] ) ) {
			foreach ( $base_cat['columns'] as $col ) {
				if ( is_array( $col ) && isset( $col['key'] ) && '' !== (string) $col['key'] ) {
					$base_cols[] = array(
						'key'   => (string) $col['key'],
						'label' => isset( $col['label'] ) ? (string) $col['label'] : (string) $col['key'],
					);
				}
			}
		}
		$by_key   = array();
		$by_label = array();
		foreach ( $base_cols as $i => $col ) {
			$by_key[ $col['key'] ] = $i;
			$by_label[ self::normalize_header( $col['label'] ) ] = $i;
		}
		$has_specific = false;
		foreach ( $price_cols as $pc ) {
			if ( empty( $pc['generic'] ) ) {
				$has_specific = true;
				break;
			}
		}

		$out  = array();
		$used = array();
		$errors = array();
		foreach ( $price_cols as $pc ) {
			$index   = isset( $pc['index'] ) ? (int) $pc['index'] : 0;
			$label   = isset( $pc['label'] ) ? self::clean_text( $pc['label'] ) : '';
			$hint    = isset( $pc['key_hint'] ) ? (string) $pc['key_hint'] : '';
			$generic = ! empty( $pc['generic'] );
			$key     = '';

			if ( $generic ) {
				if ( ! $has_specific && 1 === count( $base_cols ) ) {
					$key   = $base_cols[0]['key'];
					$label = '' !== $label && 'قیمت' !== $label ? $label : $base_cols[0]['label'];
				} else {
					$key = 'unit_price';
					if ( isset( $by_key['unit_price'] ) ) {
						$label = $base_cols[ $by_key['unit_price'] ]['label'];
					} elseif ( '' === $label ) {
						$label = 'قیمت';
					}
				}
			} else {
				if ( '' !== $hint && isset( $by_key[ $hint ] ) ) {
					$key   = $hint;
					$label = $base_cols[ $by_key[ $hint ] ]['label'];
				} elseif ( '' !== $label && isset( $by_label[ self::normalize_header( $label ) ] ) ) {
					$idx   = $by_label[ self::normalize_header( $label ) ];
					$key   = $base_cols[ $idx ]['key'];
					$label = $base_cols[ $idx ]['label'];
				} elseif ( '' !== $hint ) {
					$key = $hint;
				} else {
					$n = 1;
					while ( isset( $used[ 'p' . $n ] ) || isset( $by_key[ 'p' . $n ] ) ) {
						++$n;
					}
					$key = 'p' . $n;
				}
				if ( '' === $label ) {
					$label = $key;
				}
			}
			$key = substr( (string) preg_replace( '/[^a-z0-9_]/', '', strtolower( $key ) ), 0, 40 );
			if ( '' === $key ) {
				$key = 'p' . ( count( $out ) + 1 );
			}
			if ( isset( $used[ $key ] ) ) {
				$errors[] = array(
					'row'     => 1,
					'column'  => isset( $pc['header'] ) ? (string) $pc['header'] : $label,
					'code'    => 'duplicate_price_column',
					'message' => 'دو ستون قیمت به کلید یکسان «' . $key . '» نگاشت شدند؛ عنوان ستون‌ها را متمایز کنید.',
				);
				continue;
			}
			$used[ $key ] = true;
			$out[] = array(
				'key'     => $key,
				'label'   => self::str_cut( '' !== $label ? $label : $key, 100 ),
				'index'   => $index,
				'generic' => $generic,
				'header'  => isset( $pc['header'] ) ? (string) $pc['header'] : '',
			);
		}
		return array( 'columns' => $out, 'errors' => $errors );
	}

	/**
	 * Build the import plan (validation, normalized rows, catalog, diff).
	 *
	 * This is a pure function: it never touches the database or the filesystem
	 * and is exercised directly by `scripts/php-unit/`.
	 *
	 * @param string               $brand       Brand slug.
	 * @param array<int,mixed>     $header      Raw header cells.
	 * @param array<int,array{row:int,cells:array<int,mixed>}> $data Data rows.
	 * @param array<string,mixed>|null $base_catalog Catalog currently active (DB or bundled) for diff.
	 * @param array<string,mixed>  $context     version, list_no, source_date, brand_name, title, source_name, source_sha256.
	 * @param array<string,mixed>  $detected    Extra detected metadata.
	 * @return array<string,mixed>
	 */
	public static function build_import_plan( $brand, $header, $data, $base_catalog = null, $context = array(), $detected = array() ) {
		$errors   = array();
		$warnings = array();
		$header   = array_values( is_array( $header ) ? $header : array() );
		$data     = array_values( is_array( $data ) ? $data : array() );
		$context  = is_array( $context ) ? $context : array();
		// Size-review accumulators (only accepted rows are committed).
		$size_entries  = array();
		$size_warnings = array();

		$mapped = self::map_headers( $header );
		$errors = array_merge( $errors, $mapped['errors'] );
		foreach ( $mapped['unknown'] as $idx => $unknown_header ) {
			$warnings[] = array(
				'row'     => 1,
				'column'  => (string) $unknown_header,
				'code'    => 'unknown_column',
				'message' => 'ستون ناشناخته «' . $unknown_header . '» نادیده گرفته شد.',
			);
		}

		$cols  = $mapped['columns'];
		$mode  = 'wide';
		$price_indexes = array(); // price descriptor index => true.

		foreach ( array( 'category_id', 'variant_id', 'size' ) as $required ) {
			if ( ! isset( $cols[ $required ] ) ) {
				$errors[] = array(
					'row'     => 1,
					'column'  => $required,
					'code'    => 'missing_required_column',
					'message' => 'ستون الزامی «' . $required . '» در سرستون‌ها پیدا نشد.',
				);
			}
		}

		$has_generic = isset( $cols['price'] );
		$has_extra   = false;
		foreach ( $mapped['prices'] as $pc ) {
			if ( empty( $pc['generic'] ) ) {
				$has_extra = true;
			}
		}
		if ( $mapped['has_price_key'] ) {
			$mode = 'long';
			if ( $has_extra ) {
				$errors[] = array(
					'row'     => 1,
					'column'  => 'price_key',
					'code'    => 'mixed_price_format',
					'message' => 'حالت long (ستون price_key) را نمی‌توان با ستون‌های price_* ترکیب کرد؛ یکی را انتخاب کنید.',
				);
			}
			if ( ! $has_generic ) {
				$errors[] = array(
					'row'     => 1,
					'column'  => 'price',
					'code'    => 'missing_price_column',
					'message' => 'در حالت price_key، ستون قیمت (price/قیمت) الزامی است.',
				);
			}
		} elseif ( ! $has_generic && ! $has_extra ) {
			$errors[] = array(
				'row'     => 1,
				'column'  => 'price',
				'code'    => 'missing_price_column',
				'message' => 'هیچ ستون قیمتی پیدا نشد (price، price_<key> یا قیمت <label>).',
			);
		}

		$detected = array_merge(
			is_array( $detected ) ? $detected : array(),
			array(
				'headers'         => array_map( array( __CLASS__, 'clean_text' ), $header ),
				'columns'         => $cols,
				'price_columns'   => array_map(
					static function ( $pc ) {
						return array( 'header' => $pc['header'], 'label' => $pc['label'], 'generic' => ! empty( $pc['generic'] ) );
					},
					$mapped['prices']
				),
				'unknown_columns' => array_values( $mapped['unknown'] ),
				'mode'            => $mode,
				'row_count'       => count( $data ),
			)
		);

		$empty_summary = array( 'rows' => count( $data ), 'categories' => 0, 'variants' => 0, 'changed' => 0, 'added' => 0, 'removed' => 0, 'changed_prices' => 0 );

		if ( ! empty( $errors ) ) {
			return array(
				'ok'             => false,
				'errors'         => $errors,
				'warnings'       => $warnings,
				'detected'       => $detected,
				'summary'        => $empty_summary,
				'changed_prices' => array(),
				'first_rows'     => array(),
				'normalized_rows' => array(),
				'catalog'        => null,
				'context'        => $context,
				'size_review'    => self::summarize_size_review( array() ),
			);
		}

		// Base catalog lookup maps.
		$base_cats = array();
		$base_vars = array();
		if ( is_array( $base_catalog ) && isset( $base_catalog['categories'] ) && is_array( $base_catalog['categories'] ) ) {
			foreach ( $base_catalog['categories'] as $cat ) {
				if ( ! is_array( $cat ) || ! isset( $cat['id'] ) ) {
					continue;
				}
				$cid = (string) $cat['id'];
				$base_cats[ $cid ] = $cat;
				if ( isset( $cat['variants'] ) && is_array( $cat['variants'] ) ) {
					foreach ( $cat['variants'] as $v ) {
						if ( is_array( $v ) && isset( $v['id'] ) ) {
							$base_vars[ $cid . "\0" . (string) $v['id'] ] = $v;
						}
					}
				}
			}
		}

		$data = array_slice( $data, 0, self::MAX_ROWS + 1 );
		if ( count( $data ) > self::MAX_ROWS ) {
			return array(
				'ok'             => false,
				'errors'         => array( array( 'row' => 0, 'column' => '', 'code' => 'too_many_rows', 'message' => 'تعداد ردیف‌های فایل بیش از حد مجاز است (حداکثر ' . self::MAX_ROWS . ' ردیف).' ) ),
				'warnings'       => $warnings,
				'detected'       => $detected,
				'summary'        => $empty_summary,
				'changed_prices' => array(),
				'first_rows'     => array(),
				'normalized_rows' => array(),
				'catalog'        => null,
				'context'        => $context,
				'size_review'    => self::summarize_size_review( array() ),
			);
		}

		// Category state keyed by id, insertion-ordered.
		$cats = array();

		foreach ( $data as $entry ) {
			$row_num = isset( $entry['row'] ) ? (int) $entry['row'] : 0;
			$cells   = isset( $entry['cells'] ) && is_array( $entry['cells'] ) ? array_values( $entry['cells'] ) : array();
			$is_empty = true;
			foreach ( $cells as $c ) {
				if ( '' !== self::clean_text( $c ) ) {
					$is_empty = false;
					break;
				}
			}
			if ( $is_empty ) {
				continue;
			}
			$cell = static function ( $key ) use ( $cells, $cols ) {
				if ( ! isset( $cols[ $key ] ) ) {
					return '';
				}
				$i = $cols[ $key ];
				return isset( $cells[ $i ] ) ? $cells[ $i ] : '';
			};
			$row_errors = array();

			$raw_cat = $cell( 'category_id' );
			$cat_id  = self::normalize_id( $raw_cat );
			if ( '' === $cat_id ) {
				$row_errors[] = array( 'row' => $row_num, 'column' => 'category_id', 'code' => 'invalid_category_id', 'message' => 'کد دسته در ردیف ' . $row_num . ' نامعتبر است (حروف لاتین کوچک، رقم، . _ -؛ حداکثر ۶۴ کاراکتر).' );
			}
			$raw_vid = $cell( 'variant_id' );
			$vid     = self::normalize_id( $raw_vid );
			if ( '' === $vid || self::str_len( $vid ) > 64 ) {
				$row_errors[] = array( 'row' => $row_num, 'column' => 'variant_id', 'code' => 'invalid_variant_id', 'message' => 'کد کالا/واریانت در ردیف ' . $row_num . ' نامعتبر است.' );
				$vid = '';
			}
			$raw_size = $cell( 'size' );
			if ( ! self::size_is_valid( $raw_size ) ) {
				$row_errors[] = array( 'row' => $row_num, 'column' => 'size', 'code' => 'invalid_size', 'message' => 'سایز در ردیف ' . $row_num . ' الزامی است و باید حداکثر ۱۰۰ کاراکتر باشد.' );
			}
			$size = self::normalize_size( $raw_size );

			$raw_unit = $cell( 'unit' );
			if ( ! self::unit_is_valid( $raw_unit ) ) {
				$row_errors[] = array( 'row' => $row_num, 'column' => 'unit', 'code' => 'invalid_unit', 'message' => 'واحد در ردیف ' . $row_num . ' نامعتبر است (حداکثر ۵۰ کاراکتر).' );
			}
			$unit = self::clean_text( $raw_unit );

			$raw_title = $cell( 'title' );
			$title     = self::clean_text( $raw_title );
			if ( self::str_len( $title ) > 190 ) {
				$row_errors[] = array( 'row' => $row_num, 'column' => 'title', 'code' => 'field_too_long', 'message' => 'عنوان کالا در ردیف ' . $row_num . ' بیش از ۱۹۰ کاراکتر است.' );
			}
			$raw_spec = $cell( 'spec' );
			$spec     = self::clean_text( $raw_spec );
			if ( self::str_len( $spec ) > 500 ) {
				$row_errors[] = array( 'row' => $row_num, 'column' => 'spec', 'code' => 'field_too_long', 'message' => 'مشخصات فنی در ردیف ' . $row_num . ' بیش از ۵۰۰ کاراکتر است.' );
			}
			$raw_desc = $cell( 'description' );
			$description = self::clean_text( $raw_desc );
			if ( self::str_len( $description ) > 1000 ) {
				$row_errors[] = array( 'row' => $row_num, 'column' => 'description', 'code' => 'field_too_long', 'message' => 'توضیحات در ردیف ' . $row_num . ' بیش از ۱۰۰۰ کاراکتر است.' );
			}
			$raw_bag = $cell( 'bag_count' );
			$bag_raw = self::clean_text( $raw_bag );
			$bag     = null;
			if ( '' !== $bag_raw ) {
				$bag = self::normalize_nonneg_int( $raw_bag );
				if ( null === $bag ) {
					$row_errors[] = array( 'row' => $row_num, 'column' => 'bag_count', 'code' => 'invalid_bag_count', 'message' => 'تعداد در بسته در ردیف ' . $row_num . ' باید عدد صحیح نامنفی باشد.' );
				}
			}

			$cat_title_raw = self::clean_text( $cell( 'category_title' ) );
			if ( self::str_len( $cat_title_raw ) > 190 ) {
				$row_errors[] = array( 'row' => $row_num, 'column' => 'category_title', 'code' => 'field_too_long', 'message' => 'عنوان دسته در ردیف ' . $row_num . ' بیش از ۱۹۰ کاراکتر است.' );
			}

			// Size normalisation metadata. Computed here (raw `size` stays
			// untouched) and committed to the plan only if the row is accepted.
			$size_info = null;
			if ( empty( $row_errors ) && '' !== $cat_id && '' !== $vid ) {
				$size_info = Azin_Size::analyze( $size, $brand, $cat_id, $vid, $cat_title_raw );
			}

			$prices = array();
			if ( 'long' === $mode ) {
				$pkey_raw = $cell( 'price_key' );
				$pkey     = self::normalize_price_key( $pkey_raw );
				if ( '' === $pkey ) {
					$row_errors[] = array( 'row' => $row_num, 'column' => 'price_key', 'code' => 'invalid_price_key', 'message' => 'کلید قیمت در ردیف ' . $row_num . ' نامعتبر است (حروف کوچک لاتین، رقم و _؛ شروع با حرف).' );
				}
				$price_raw = $cell( 'price' );
				$price     = self::normalize_price( $price_raw );
				if ( null === $price && self::is_no_price_marker( $price_raw ) ) {
					// Explicit "on request" marker: record the key with no amount.
					$price = null;
				} elseif ( null === $price ) {
					$row_errors[] = array( 'row' => $row_num, 'column' => 'price', 'code' => 'invalid_price', 'message' => 'قیمت در ردیف ' . $row_num . ' نامعتبر است؛ قیمت باید عدد صحیح نامنفی به تومان باشد.' );
				}
				$plabel = self::clean_text( $cell( 'price_label' ) );
				if ( self::str_len( $plabel ) > 100 ) {
					$row_errors[] = array( 'row' => $row_num, 'column' => 'price_label', 'code' => 'field_too_long', 'message' => 'برچسب قیمت در ردیف ' . $row_num . ' بیش از ۱۰۰ کاراکتر است.' );
				}
				if ( '' !== $pkey && ( null !== $price || self::is_no_price_marker( $price_raw ) ) ) {
					$prices[ $pkey ] = array( 'value' => $price, 'label' => $plabel );
				}
			}

			if ( 'wide' === $mode ) {
				foreach ( $mapped['prices'] as $pc_idx => $pc ) {
					$raw_price = isset( $cells[ (int) $pc['index'] ] ) ? $cells[ (int) $pc['index'] ] : '';
					$price     = self::normalize_price( $raw_price );
					if ( self::is_no_price_marker( $raw_price ) ) {
						// Explicit "on request" marker: keep the column, no amount.
						$prices[ (int) $pc_idx ] = null;
					} elseif ( null === $price ) {
						$row_errors[] = array(
							'row'     => $row_num,
							'column'  => (string) $pc['header'],
							'code'    => '' === self::clean_text( $raw_price ) ? 'missing_price' : 'invalid_price',
							'message' => 'قیمت ستون «' . $pc['header'] . '» در ردیف ' . $row_num . ' ' . ( '' === self::clean_text( $raw_price ) ? 'خالی است' : 'نامعتبر است' ) . '؛ باید عدد صحیح نامنفی به تومان باشد.',
						);
					} else {
						$prices[ (int) $pc_idx ] = $price;
					}
				}
				if ( empty( $mapped['prices'] ) ) {
					$row_errors[] = array( 'row' => $row_num, 'column' => 'price', 'code' => 'missing_price_column', 'message' => 'ستون قیمت پیدا نشد.' );
				}
			}

			if ( ! empty( $row_errors ) ) {
				$errors = array_merge( $errors, $row_errors );
				continue;
			}
			if ( '' === $cat_id || '' === $vid ) {
				continue;
			}
			$row_accepted = false;
			if ( ! isset( $cats[ $cat_id ] ) ) {
				$cats[ $cat_id ] = array(
					'id'          => $cat_id,
					'title'       => '',
					'unit'        => '',
					'unit_locked' => false,
					'price_cols'  => array(),
					'price_cols_resolved' => false,
					'variants'    => array(),
					'seen'        => array(),
					'rows'        => array(), // normalized rows in order, for first_rows.
				);
			}
			$cat = &$cats[ $cat_id ];
			if ( '' === $cat['title'] && '' !== $cat_title_raw ) {
				$cat['title'] = self::str_cut( $cat_title_raw, 190 );
			}
			$base_cat = isset( $base_cats[ $cat_id ] ) ? $base_cats[ $cat_id ] : null;
			if ( '' !== $unit ) {
				if ( ! $cat['unit_locked'] ) {
					$cat['unit']        = self::normalize_unit( $unit );
					$cat['unit_locked'] = true;
				} elseif ( $cat['unit'] !== self::normalize_unit( $unit ) ) {
					$errors[] = array( 'row' => $row_num, 'column' => 'unit', 'code' => 'inconsistent_unit', 'message' => 'واحد ردیف ' . $row_num . ' با واحد سایر ردیف‌های دسته «' . $cat_id . '» یکسان نیست.' );
					unset( $cat );
					continue;
				}
			}

			if ( 'wide' === $mode ) {
				if ( ! $cat['price_cols_resolved'] ) {
					$resolved = self::resolve_price_columns( $mapped['prices'], $base_cat );
					$cat['price_cols']          = $resolved['columns'];
					$cat['price_cols_resolved'] = true;
					if ( ! empty( $resolved['errors'] ) ) {
						$errors = array_merge( $errors, $resolved['errors'] );
						unset( $cat );
						continue;
					}
				}
				if ( isset( $cat['seen'][ $vid ] ) ) {
					$errors[] = array( 'row' => $row_num, 'column' => 'variant_id', 'code' => 'duplicate_variant', 'message' => 'کد کالای «' . $vid . '» در دسته «' . $cat_id . '» تکراری است (ردیف ' . $row_num . ').' );
					unset( $cat );
					continue;
				}
				$cat['seen'][ $vid ] = $row_num;
				$mapped_prices = array();
				foreach ( $mapped['prices'] as $pc_idx => $pc ) {
					if ( ! array_key_exists( $pc_idx, $prices ) ) {
						continue;
					}
					foreach ( $cat['price_cols'] as $resolved_col ) {
						if ( (int) $resolved_col['index'] === (int) $pc['index'] ) {
							$mapped_prices[ $resolved_col['key'] ] = null === $prices[ $pc_idx ] ? null : (int) $prices[ $pc_idx ];
							break;
						}
					}
				}
				$cat['variants'][ $vid ] = array(
					'row'         => $row_num,
					'id'          => $vid,
					'title'       => $title,
					'size'        => $size,
					'spec'        => $spec,
					'description' => $description,
					'bag_count'   => $bag,
					'prices'      => $mapped_prices,
				);
				$cat['rows'][] = array(
					'row'         => $row_num,
					'category_id' => $cat_id,
					'variant_id'  => $vid,
					'title'       => $title,
					'size'        => $size,
					'spec'        => $spec,
					'description' => $description,
					'unit'        => '' !== $cat['unit'] ? $cat['unit'] : self::normalize_unit( '' ),
					'bag_count'   => $bag,
					'prices'      => $mapped_prices,
					'size_info'   => $size_info,
				);
				$row_accepted = true;
			} else {
				// Long format: merge rows by variant; price keys appear in order.
				if ( ! isset( $cat['variants'][ $vid ] ) ) {
					$cat['seen'][ $vid ] = $row_num;
					$cat['variants'][ $vid ] = array(
						'row'         => $row_num,
						'id'          => $vid,
						'title'       => $title,
						'size'        => $size,
						'spec'        => $spec,
						'description' => $description,
						'bag_count'   => $bag,
						'prices'      => array(),
					);
				} else {
					$existing = &$cat['variants'][ $vid ];
					if ( $existing['size'] !== $size || $existing['title'] !== $title ) {
						$errors[] = array( 'row' => $row_num, 'column' => 'variant_id', 'code' => 'inconsistent_variant', 'message' => 'ردیف ' . $row_num . ' برای کد کالای «' . $vid . '» با ردیف ' . $existing['row'] . ' (سایز/عنوان) یکسان نیست.' );
						unset( $existing, $cat );
						continue;
					}
				}
				foreach ( $prices as $pkey => $pinfo ) {
					if ( array_key_exists( $pkey, $cat['variants'][ $vid ]['prices'] ) ) {
						$errors[] = array( 'row' => $row_num, 'column' => 'price_key', 'code' => 'duplicate_price', 'message' => 'قیمت «' . $pkey . '» برای کد کالای «' . $vid . '» در ردیف ' . $row_num . ' تکراری است.' );
						continue;
					}
					$cat['variants'][ $vid ]['prices'][ $pkey ] = null === $pinfo['value'] ? null : (int) $pinfo['value'];
					if ( ! isset( $cat['price_cols'][ $pkey ] ) ) {
						$base_label = '';
						$base_key   = '';
						if ( is_array( $base_cat ) && isset( $base_cat['columns'] ) && is_array( $base_cat['columns'] ) ) {
							foreach ( $base_cat['columns'] as $bc ) {
								if ( is_array( $bc ) && isset( $bc['key'] ) && (string) $bc['key'] === $pkey ) {
									$base_label = isset( $bc['label'] ) ? (string) $bc['label'] : '';
									$base_key   = $pkey;
									break;
								}
							}
						}
						$label = '' !== $pinfo['label'] ? $pinfo['label'] : ( '' !== $base_label ? $base_label : $pkey );
						$cat['price_cols'][ $pkey ] = array(
							'key'     => $pkey,
							'label'   => self::str_cut( $label, 100 ),
							'index'   => -1,
							'generic' => false,
							'header'  => '' !== $base_key ? '' : '',
						);
					}
				}
				$norm_prices = array();
				foreach ( $prices as $price_key => $pinfo ) {
					$norm_prices[ (string) $price_key ] = null === $pinfo['value'] ? null : (int) $pinfo['value'];
				}
				$cat['rows'][] = array(
					'row'         => $row_num,
					'category_id' => $cat_id,
					'variant_id'  => $vid,
					'title'       => $title,
					'size'        => $size,
					'spec'        => $spec,
					'description' => $description,
					'unit'        => '' !== $cat['unit'] ? $cat['unit'] : self::normalize_unit( '' ),
					'bag_count'   => $bag,
					'prices'      => $norm_prices,
					'size_info'   => $size_info,
				);
				$row_accepted = true;
			}
			if ( isset( $existing ) ) {
				unset( $existing );
			}
			unset( $cat );
			if ( $row_accepted && is_array( $size_info ) ) {
				$size_entries[] = array(
					'row'         => $row_num,
					'category_id' => $cat_id,
					'variant_id'  => $vid,
					'info'        => $size_info,
				);
				if ( ! empty( $size_info['needs_review'] ) ) {
					$size_warning = Azin_Size::review_warning( $size_info, $row_num );
					if ( is_array( $size_warning ) ) {
						$size_warnings[] = $size_warning;
					}
				}
			}
		}

		if ( count( $cats ) > self::MAX_CATEGORIES ) {
			$errors[] = array( 'row' => 0, 'column' => '', 'code' => 'too_many_categories', 'message' => 'تعداد دسته‌ها بیش از حد مجاز است (حداکثر ' . self::MAX_CATEGORIES . ').' );
		}

		// Normalize labels for long format from price_label seen on later rows:
		// we recorded the first non-empty label when the key first appeared.
		$normalized_rows = array();
		$categories_out  = array();
		foreach ( $cats as $cid => $cat ) {
			$base_cat = isset( $base_cats[ $cid ] ) ? $base_cats[ $cid ] : null;
			if ( '' === $cat['title'] ) {
				$cat['title'] = $base_cat && ! empty( $base_cat['title'] ) ? (string) $base_cat['title'] : (string) $cid;
				if ( ! $base_cat ) {
					$warnings[] = array( 'row' => 0, 'column' => 'category_title', 'code' => 'category_title_defaulted', 'message' => 'عنوان دسته «' . $cid . '» وارد نشده بود؛ کد دسته به‌عنوان عنوان استفاده شد.' );
				}
			}
			if ( '' === $cat['unit'] || ! $cat['unit_locked'] ) {
				$cat['unit'] = ( $base_cat && ! empty( $base_cat['unit'] ) ) ? (string) $base_cat['unit'] : self::normalize_unit( '' );
				if ( ! $base_cat ) {
					$warnings[] = array( 'row' => 0, 'column' => 'unit', 'code' => 'unit_defaulted', 'message' => 'واحد دسته «' . $cid . '» وارد نشده بود؛ «عدد» در نظر گرفته شد.' );
				}
			}

			$columns = array();
			if ( 'wide' === $mode ) {
				foreach ( $cat['price_cols'] as $col ) {
					$columns[] = array( 'key' => (string) $col['key'], 'label' => (string) $col['label'] );
				}
			} else {
				foreach ( $cat['price_cols'] as $col ) {
					$columns[] = array( 'key' => (string) $col['key'], 'label' => (string) $col['label'] );
				}
			}

			$cat_obj = is_array( $base_cat ) ? $base_cat : array(
				'id'          => (string) $cid,
				'title'       => (string) $cat['title'],
				'title_en'    => '',
				'group'       => '',
				'description' => '',
				'unit'        => (string) $cat['unit'],
				'columns'     => array(),
				'variants'    => array(),
			);
			$cat_obj['id']       = (string) $cid;
			$cat_obj['title']    = (string) $cat['title'];
			$cat_obj['unit']     = (string) $cat['unit'];
			$cat_obj['columns']  = $columns;
			$variants_out = array();
			foreach ( $cat['variants'] as $vid => $v ) {
				$base_v = isset( $base_vars[ $cid . "\0" . $vid ] ) ? $base_vars[ $cid . "\0" . $vid ] : array();
				$v_obj  = is_array( $base_v ) ? $base_v : array();
				$v_obj['id']     = (string) $vid;
				$v_obj['size']   = (string) $v['size'];
				if ( '' !== $v['title'] ) {
					$v_obj['title'] = (string) $v['title'];
				}
				if ( '' !== $v['spec'] ) {
					$v_obj['spec'] = (string) $v['spec'];
				}
				if ( '' !== $v['description'] ) {
					$v_obj['description'] = (string) $v['description'];
				}
				if ( null !== $v['bag_count'] ) {
					$v_obj['bag_count'] = (int) $v['bag_count'];
				}
				$prices_out = array();
				foreach ( $v['prices'] as $k => $amount ) {
					$prices_out[ (string) $k ] = null === $amount ? null : (int) $amount;
				}
				$v_obj['prices'] = $prices_out;
				$variants_out[] = $v_obj;
			}
			$cat_obj['variants'] = $variants_out;
			$categories_out[]    = $cat_obj;

			foreach ( $cat['rows'] as $r ) {
				$normalized_rows[] = $r;
			}
		}

		$brand      = (string) $brand;
		$brand_name = isset( $context['brand_name'] ) ? (string) $context['brand_name'] : '';
		$title      = isset( $context['title'] ) && '' !== (string) $context['title'] ? (string) $context['title'] : ( '' !== $brand_name ? $brand_name : $brand );
		$catalog    = array(
			'schema_version'      => 1,
			'brand_id'            => $brand,
			'version'             => isset( $context['version'] ) ? (string) $context['version'] : '',
			'title'               => $title,
			'brand'               => '' !== $brand_name ? $brand_name : $title,
			'supplier'            => '',
			'list_no'             => isset( $context['list_no'] ) ? (string) $context['list_no'] : '',
			'source_date'         => isset( $context['source_date'] ) ? (string) $context['source_date'] : '',
			'source_date_gregorian' => isset( $context['source_date_gregorian'] ) ? (string) $context['source_date_gregorian'] : '',
			'currency'            => 'IRT',
			'currency_label'      => 'تومان',
			'price_basis'         => 'قیمت‌ها به تومان و از لیست واردشده در پنل مدیریت است.',
			'notes'               => array(),
			'source'              => array(
				'type'         => 'admin_price_version',
				'brand_slug'   => $brand,
				'version'      => isset( $context['version'] ) ? (string) $context['version'] : '',
				'list_no'      => isset( $context['list_no'] ) ? (string) $context['list_no'] : '',
				'source_name'  => isset( $context['source_name'] ) ? (string) $context['source_name'] : '',
				'source_sha256' => isset( $context['source_sha256'] ) ? (string) $context['source_sha256'] : '',
				'imported_at'  => isset( $context['imported_at'] ) ? (string) $context['imported_at'] : gmdate( 'c' ),
			),
			'categories'          => $categories_out,
			'verification_status' => 'verified_published_list',
		);

		// ---- Diff against the base catalog (active DB or bundled) ----------
		$new_map = array();
		foreach ( $categories_out as $cat ) {
			foreach ( $cat['variants'] as $v ) {
				$new_map[ $cat['id'] . "\0" . $v['id'] ] = array(
					'category_id' => (string) $cat['id'],
					'variant_id'  => (string) $v['id'],
					'size'        => isset( $v['size'] ) ? (string) $v['size'] : '',
					'prices'      => isset( $v['prices'] ) && is_array( $v['prices'] ) ? $v['prices'] : array(),
				);
			}
		}
		$changed       = 0;
		$added         = 0;
		$removed       = 0;
		$changed_prices = array();
		$changed_total = 0;
		$record_change = static function ( $cid, $vid, $size, $pkey, $old, $new ) use ( &$changed_prices, &$changed_total ) {
			++$changed_total;
			if ( count( $changed_prices ) < self::MAX_CHANGED ) {
				$changed_prices[] = array(
					'category_id' => (string) $cid,
					'variant_id'  => (string) $vid,
					'size'        => (string) $size,
					'price_key'   => (string) $pkey,
					'old'         => null === $old ? null : (int) $old,
					'new'         => null === $new ? null : (int) $new,
				);
			}
		};
		foreach ( $new_map as $key => $new_v ) {
			if ( ! isset( $base_vars[ $key ] ) ) {
				++$added;
				foreach ( $new_v['prices'] as $pkey => $new_amount ) {
					$record_change( $new_v['category_id'], $new_v['variant_id'], $new_v['size'], $pkey, null, (int) $new_amount );
				}
				continue;
			}
			$old_prices = isset( $base_vars[ $key ]['prices'] ) && is_array( $base_vars[ $key ]['prices'] ) ? $base_vars[ $key ]['prices'] : array();
			$variant_changed = false;
			$all_keys = array_unique( array_merge( array_keys( $old_prices ), array_keys( $new_v['prices'] ) ) );
			foreach ( $all_keys as $pkey ) {
				$old_amount = array_key_exists( $pkey, $old_prices ) && is_numeric( $old_prices[ $pkey ] ) ? (int) $old_prices[ $pkey ] : null;
				$new_amount = array_key_exists( $pkey, $new_v['prices'] ) ? (int) $new_v['prices'][ $pkey ] : null;
				if ( $old_amount !== $new_amount ) {
					$variant_changed = true;
					$record_change( $new_v['category_id'], $new_v['variant_id'], $new_v['size'], $pkey, $old_amount, $new_amount );
				}
			}
			if ( $variant_changed ) {
				++$changed;
			}
		}
		if ( is_array( $base_catalog ) && isset( $base_catalog['categories'] ) && is_array( $base_catalog['categories'] ) ) {
			foreach ( $base_catalog['categories'] as $cat ) {
				if ( ! is_array( $cat ) || ! isset( $cat['id'], $cat['variants'] ) || ! is_array( $cat['variants'] ) ) {
					continue;
				}
				foreach ( $cat['variants'] as $v ) {
					if ( ! is_array( $v ) || ! isset( $v['id'] ) ) {
						continue;
					}
					$key = (string) $cat['id'] . "\0" . (string) $v['id'];
					if ( isset( $new_map[ $key ] ) ) {
						continue;
					}
					++$removed;
					$old_prices = isset( $v['prices'] ) && is_array( $v['prices'] ) ? $v['prices'] : array();
					foreach ( $old_prices as $pkey => $old_amount ) {
						if ( is_numeric( $old_amount ) ) {
							$record_change( (string) $cat['id'], (string) $v['id'], isset( $v['size'] ) ? (string) $v['size'] : '', (string) $pkey, (int) $old_amount, null );
						}
					}
				}
			}
		}

		$summary = array(
			'rows'           => count( $normalized_rows ),
			'categories'     => count( $categories_out ),
			'variants'       => count( $new_map ),
			'changed'        => $changed,
			'added'          => $added,
			'removed'        => $removed,
			'changed_prices' => $changed_total,
		);

		$size_review = self::summarize_size_review( $size_entries );
		if ( ! empty( $size_warnings ) ) {
			$warnings = array_merge( $warnings, array_slice( $size_warnings, 0, self::MAX_SIZE_WARNINGS ) );
		}
		$size_review['warnings_listed'] = min( count( $size_warnings ), self::MAX_SIZE_WARNINGS );
		if ( empty( $size_review['reference']['available'] ) ) {
			$warnings[] = array(
				'row'     => 0,
				'column'  => 'size',
				'code'    => 'size_reference_unavailable',
				'message' => 'مرجع مشترک سایز (data/size_reference.json) بارگذاری نشد؛ سایزها فقط تجزیه شدند و هیچ سایزی به محصول رسمی نگاشت نشد.',
			);
		}
		$summary['size_needs_review']    = (int) $size_review['summary']['needs_review'];
		$summary['size_auto_mapped']     = (int) $size_review['summary']['auto_mapped'];
		$summary['size_ambiguous']       = (int) $size_review['summary']['ambiguous'];
		$summary['size_out_of_catalog']  = (int) $size_review['summary']['out_of_catalog'];
		$summary['size_needs_confirmation'] = (int) $size_review['summary']['needs_confirmation'];

		return array(
			'ok'              => empty( $errors ),
			'errors'          => $errors,
			'warnings'        => $warnings,
			'detected'        => $detected,
			'summary'         => $summary,
			'changed_prices'  => $changed_prices,
			'first_rows'      => array_slice( $normalized_rows, 0, 10 ),
			'normalized_rows' => $normalized_rows,
			'catalog'         => empty( $errors ) ? $catalog : null,
			'context'         => $context,
			'size_review'     => $size_review,
		);
	}

	/**
	 * Summarise size-normalisation results for preview/create/export.
	 *
	 * @param array<int,array{row:int,category_id:string,variant_id:string,info:array<string,mixed>}> $entries Accepted rows.
	 * @return array<string,mixed>
	 */
	protected static function summarize_size_review( $entries ) {
		$counts = array_fill_keys( Azin_Size::REVIEW_STATUSES, 0 );
		$auto   = 0;
		$hybrid = 0;
		$flagged = array();
		$flagged_total = 0;
		foreach ( $entries as $entry ) {
			$info   = isset( $entry['info'] ) && is_array( $entry['info'] ) ? $entry['info'] : array();
			$status = isset( $info['review_status'] ) ? (string) $info['review_status'] : 'unparsed';
			if ( ! isset( $counts[ $status ] ) ) {
				$counts[ $status ] = 0;
			}
			++$counts[ $status ];
			if ( ! empty( $info['auto_mapped'] ) ) {
				++$auto;
			}
			if ( ! empty( $info['hybrid'] ) ) {
				++$hybrid;
			}
			if ( empty( $info['needs_review'] ) ) {
				continue;
			}
			++$flagged_total;
			if ( count( $flagged ) >= self::MAX_SIZE_REVIEW_ROWS ) {
				continue;
			}
			$match = isset( $info['match'] ) && is_array( $info['match'] ) ? $info['match'] : null;
			$flagged[] = array(
				'row'                 => isset( $entry['row'] ) ? (int) $entry['row'] : 0,
				'category_id'         => isset( $entry['category_id'] ) ? (string) $entry['category_id'] : '',
				'variant_id'          => isset( $entry['variant_id'] ) ? (string) $entry['variant_id'] : '',
				'size'                => isset( $info['raw'] ) ? (string) $info['raw'] : '',
				'size_key'            => isset( $info['key'] ) ? (string) $info['key'] : '',
				'size_kind'           => isset( $info['kind'] ) ? (string) $info['kind'] : '',
				'review_status'       => $status,
				'needs_confirmation'  => ! empty( $info['needs_confirmation'] ),
				'auto_mapped'         => ! empty( $info['auto_mapped'] ),
				'custom'              => ! empty( $info['custom'] ),
				'match_type'          => is_array( $match ) && isset( $match['type'] ) ? (string) $match['type'] : '',
				'reference_variant_id' => is_array( $match ) && isset( $match['reference']['variant_id'] ) ? (string) $match['reference']['variant_id'] : '',
				'reference_raw_size'  => is_array( $match ) && isset( $match['reference']['raw_size'] ) ? (string) $match['reference']['raw_size'] : '',
				'flags'               => isset( $info['flags'] ) && is_array( $info['flags'] ) ? array_values( $info['flags'] ) : array(),
			);
		}
		$summary = array(
			'rows'                => count( $entries ),
			'matched'             => isset( $counts['matched'] ) ? (int) $counts['matched'] : 0,
			'matched_needs_review' => isset( $counts['matched_needs_review'] ) ? (int) $counts['matched_needs_review'] : 0,
			'needs_confirmation'  => isset( $counts['needs_confirmation'] ) ? (int) $counts['needs_confirmation'] : 0,
			'ambiguous'           => isset( $counts['ambiguous'] ) ? (int) $counts['ambiguous'] : 0,
			'out_of_catalog'      => isset( $counts['out_of_catalog'] ) ? (int) $counts['out_of_catalog'] : 0,
			'non_dimensional'     => isset( $counts['non_dimensional'] ) ? (int) $counts['non_dimensional'] : 0,
			'unparsed'            => isset( $counts['unparsed'] ) ? (int) $counts['unparsed'] : 0,
			'needs_review'        => $flagged_total,
			'auto_mapped'         => $auto,
			'hybrid'              => $hybrid,
		);
		return array(
			'reference'          => Azin_Size::reference_meta(),
			'summary'            => $summary,
			'flagged'            => $flagged,
			'flagged_total'      => $flagged_total,
			'flagged_truncated'  => $flagged_total > count( $flagged ),
			'warnings_total'     => $flagged_total,
			'warnings_listed'    => 0,
		);
	}

	/* ---------------------------------------------------------------------
	 * DB access
	 * ------------------------------------------------------------------ */

	/**
	 * Fetch a version row by id.
	 *
	 * @param int $id Version id.
	 * @return object|null
	 */
	public static function find_row( $id ) {
		global $wpdb;
		$table = Azin_DB::price_versions_table();
		return $wpdb->get_row( $wpdb->prepare( "SELECT * FROM {$table} WHERE id = %d", (int) $id ) );
	}

	/**
	 * Find a version row by brand + version string.
	 *
	 * @param string $brand   Brand slug.
	 * @param string $version Version label.
	 * @return object|null
	 */
	protected static function find_by_version( $brand, $version ) {
		global $wpdb;
		$table = Azin_DB::price_versions_table();
		return $wpdb->get_row( $wpdb->prepare( "SELECT * FROM {$table} WHERE brand_slug = %s AND version = %s", (string) $brand, (string) $version ) );
	}

	/**
	 * Find the DB version a client refers to by its catalog `version` or
	 * `list_no` label (any status: the client may still hold an archived list).
	 * Prefers the published row, then the newest, when a list_no is shared.
	 *
	 * @param string $brand Brand slug.
	 * @param string $label Client-supplied price_list_version (version or list_no).
	 * @return object|null
	 */
	public static function version_by_label( $brand, $label ) {
		global $wpdb;
		$brand = (string) $brand;
		$label = trim( (string) $label );
		if ( '' === $brand || '' === $label ) {
			return null;
		}
		$table = Azin_DB::price_versions_table();
		$row   = $wpdb->get_row(
			$wpdb->prepare(
				"SELECT * FROM {$table} WHERE brand_slug = %s AND ( version = %s OR ( list_no <> '' AND list_no = %s ) ) ORDER BY ( status = %s ) DESC, id DESC LIMIT 1",
				$brand,
				$label,
				$label,
				self::STATUS_PUBLISHED
			)
		);
		return is_object( $row ) ? $row : null;
	}

	/**
	 * Published version row for a brand (at most one).
	 *
	 * @param string $brand Brand slug.
	 * @return object|null
	 */
	public static function active_version( $brand ) {
		global $wpdb;
		$brand = (string) $brand;
		if ( '' === $brand ) {
			return null;
		}
		$table = Azin_DB::price_versions_table();
		$row   = $wpdb->get_row( $wpdb->prepare( "SELECT * FROM {$table} WHERE brand_slug = %s AND status = %s ORDER BY id DESC LIMIT 1", $brand, self::STATUS_PUBLISHED ) );
		return is_object( $row ) ? $row : null;
	}

	/**
	 * Slugs that currently have a published database version.
	 *
	 * @return array<int, string>
	 */
	public static function published_brand_slugs() {
		global $wpdb;
		$table = Azin_DB::price_versions_table();
		$rows  = $wpdb->get_col( $wpdb->prepare( "SELECT DISTINCT brand_slug FROM {$table} WHERE status = %s ORDER BY brand_slug ASC", self::STATUS_PUBLISHED ) );
		return is_array( $rows ) ? array_values( array_map( 'strval', $rows ) ) : array();
	}

	/**
	 * Decode a row's JSON payload.
	 *
	 * @param object $row Version row.
	 * @return array<string,mixed>
	 */
	protected static function decode_payload( $row ) {
		$payload = isset( $row->payload ) ? json_decode( (string) $row->payload, true ) : null;
		return is_array( $payload ) ? $payload : array();
	}

	/**
	 * Overlay DB-version metadata onto a stored catalog snapshot.
	 *
	 * @param array<string,mixed> $catalog Catalog snapshot.
	 * @param object              $row     Published version row.
	 * @param string              $brand   Brand slug.
	 * @return array<string,mixed>
	 */
	public static function decorate_catalog( $catalog, $row, $brand ) {
		$brand = (string) $brand;
		$catalog['brand_id']         = $brand;
		$catalog['version']          = isset( $row->version ) ? (string) $row->version : ( isset( $catalog['version'] ) ? (string) $catalog['version'] : '' );
		$catalog['list_no']          = isset( $row->list_no ) ? (string) $row->list_no : ( isset( $catalog['list_no'] ) ? (string) $catalog['list_no'] : '' );
		$catalog['source_date']      = isset( $row->source_date ) ? (string) $row->source_date : ( isset( $catalog['source_date'] ) ? (string) $catalog['source_date'] : '' );
		$catalog['price_version_id'] = (int) $row->id;
		$catalog['active_source']    = 'db';
		$catalog['effective_from']   = self::nullable_date( isset( $row->effective_from ) ? $row->effective_from : null );
		$catalog['price_valid_until'] = self::nullable_date( isset( $row->price_valid_until ) ? $row->price_valid_until : null );
		$catalog['published_at']     = ! empty( $row->published_at ) ? Azin_Util::iso_from_mysql( (string) $row->published_at ) : null;
		if ( empty( $catalog['verification_status'] ) ) {
			$catalog['verification_status'] = 'verified_published_list';
		}
		return $catalog;
	}

	/**
	 * Normalize a DB DATE value to `YYYY-MM-DD` or null.
	 *
	 * @param mixed $value Raw DB value.
	 * @return string|null
	 */
	protected static function nullable_date( $value ) {
		$value = is_scalar( $value ) ? trim( (string) $value ) : '';
		if ( '' === $value || '0000-00-00' === substr( $value, 0, 10 ) ) {
			return null;
		}
		return Azin_Util::is_iso_date( $value ) ? $value : null;
	}

	/**
	 * The active catalog for a brand from the DB, or null when none is published.
	 *
	 * @param string $brand Brand slug.
	 * @return array<string,mixed>|null
	 */
	public static function active_catalog( $brand ) {
		$row = self::active_version( (string) $brand );
		if ( ! $row ) {
			return null;
		}
		$payload = self::decode_payload( $row );
		if ( ! isset( $payload['catalog'] ) || ! is_array( $payload['catalog'] ) ) {
			return null;
		}
		return self::decorate_catalog( $payload['catalog'], $row, (string) $brand );
	}

	/**
	 * Public metadata for a version row (no payload).
	 *
	 * @param object $row Version row.
	 * @return array<string,mixed>
	 */
	public static function version_meta( $row ) {
		$payload = self::decode_payload( $row );
		$summary = isset( $payload['summary'] ) && is_array( $payload['summary'] ) ? $payload['summary'] : array();
		return array(
			'id'                => (int) $row->id,
			'brand_slug'        => (string) $row->brand_slug,
			'version'           => (string) $row->version,
			'list_no'           => (string) $row->list_no,
			'source_date'       => (string) $row->source_date,
			'effective_from'    => self::nullable_date( isset( $row->effective_from ) ? $row->effective_from : null ),
			'price_valid_until' => self::nullable_date( isset( $row->price_valid_until ) ? $row->price_valid_until : null ),
			'status'            => (string) $row->status,
			'is_active'         => self::STATUS_PUBLISHED === (string) $row->status,
			'source_name'       => (string) $row->source_name,
			'source_sha256'     => (string) $row->source_sha256,
			'parent_version'    => (string) $row->parent_version,
			'created_by'        => (int) $row->created_by,
			'created_at'        => Azin_Util::iso_from_mysql( (string) $row->created_at ),
			'published_at'      => ! empty( $row->published_at ) ? Azin_Util::iso_from_mysql( (string) $row->published_at ) : null,
			'summary'           => array(
				'rows'       => isset( $summary['rows'] ) ? (int) $summary['rows'] : 0,
				'categories' => isset( $summary['categories'] ) ? (int) $summary['categories'] : 0,
				'variants'   => isset( $summary['variants'] ) ? (int) $summary['variants'] : 0,
				'changed'    => isset( $summary['changed'] ) ? (int) $summary['changed'] : 0,
				'added'      => isset( $summary['added'] ) ? (int) $summary['added'] : 0,
				'removed'    => isset( $summary['removed'] ) ? (int) $summary['removed'] : 0,
				'size_needs_review' => isset( $summary['size_needs_review'] ) ? (int) $summary['size_needs_review'] : 0,
				'size_auto_mapped'  => isset( $summary['size_auto_mapped'] ) ? (int) $summary['size_auto_mapped'] : 0,
			),
		);
	}

	/**
	 * List version metadata, newest first.
	 *
	 * @param string $brand Optional brand filter.
	 * @param int    $limit Max rows.
	 * @return array<int, array<string,mixed>>
	 */
	public static function get_versions( $brand = '', $limit = 100 ) {
		global $wpdb;
		$table = Azin_DB::price_versions_table();
		$limit = max( 1, min( 500, (int) $limit ) );
		if ( '' !== (string) $brand ) {
			$rows = $wpdb->get_results( $wpdb->prepare( "SELECT * FROM {$table} WHERE brand_slug = %s ORDER BY created_at DESC, id DESC LIMIT %d", (string) $brand, $limit ) );
		} else {
			$rows = $wpdb->get_results( $wpdb->prepare( "SELECT * FROM {$table} ORDER BY created_at DESC, id DESC LIMIT %d", $limit ) );
		}
		$items = array();
		if ( is_array( $rows ) ) {
			foreach ( $rows as $row ) {
				$items[] = self::version_meta( $row );
			}
		}
		return $items;
	}

	/* ---------------------------------------------------------------------
	 * Shared REST/admin service methods
	 * ------------------------------------------------------------------ */

	/**
	 * Validate/normalize the common import body fields.
	 *
	 * @param string               $brand  Sanitized brand slug.
	 * @param array<string,mixed>  $params Request params.
	 * @param array<string,mixed>  $source Parsed source (source_name, sha256, bytes, meta).
	 * @param bool                 $require_version Whether `version` is mandatory.
	 * @return array<string,mixed>|WP_Error
	 */
	protected static function build_context( $brand, $params, $source, $require_version ) {
		$str = static function ( $key, $max ) use ( $params ) {
			$value = isset( $params[ $key ] ) && is_scalar( $params[ $key ] ) ? self::clean_text( (string) $params[ $key ] ) : '';
			return self::str_cut( $value, (int) $max );
		};
		$version = $str( 'version', 64 );
		if ( $require_version && '' === $version ) {
			return self::err( 'azin_invalid_input', 'نام نسخه (version) الزامی است؛ مثلاً PL1405-08 یا 1405.09.21.', 400 );
		}
		$list_no     = $str( 'list_no', 64 );
		$source_date = Azin_Util::to_digits( $str( 'source_date', 32 ) );
		$title       = $str( 'title', 190 );
		$brand_name  = $str( 'brand_name', 190 );
		if ( '' === $brand_name ) {
			$brand_name = (string) Azin_Catalog::brand_name_by_slug( $brand );
		}

		$dates = array();
		foreach ( array( 'effective_from', 'price_valid_until' ) as $key ) {
			$raw = isset( $params[ $key ] ) && is_scalar( $params[ $key ] ) ? trim( Azin_Util::to_digits( (string) $params[ $key ] ) ) : '';
			if ( '' === $raw ) {
				$dates[ $key ] = null;
				continue;
			}
			if ( ! Azin_Util::is_iso_date( $raw ) ) {
				return self::err( 'azin_invalid_input', 'تاریخ ' . $key . ' نامعتبر است؛ قالب صحیح YYYY-MM-DD است.', 400 );
			}
			$dates[ $key ] = $raw;
		}
		if ( $dates['effective_from'] && $dates['price_valid_until'] && $dates['effective_from'] > $dates['price_valid_until'] ) {
			return self::err( 'azin_invalid_input', 'تاریخ شروع اعتبار (effective_from) باید پیش از پایان اعتبار (price_valid_until) باشد.', 400 );
		}

		$source_name = isset( $source['source_name'] ) ? (string) $source['source_name'] : '';
		if ( '' === $source_name ) {
			$source_name = 'import';
		}
		return array(
			'version'             => $version,
			'list_no'             => $list_no,
			'source_date'         => $source_date,
			'effective_from'      => $dates['effective_from'],
			'price_valid_until'   => $dates['price_valid_until'],
			'title'               => $title,
			'brand_name'          => $brand_name,
			'source_name'         => self::str_cut( $source_name, 190 ),
			'source_sha256'       => isset( $source['sha256'] ) ? (string) $source['sha256'] : '',
			'imported_at'         => gmdate( 'c' ),
		);
	}

	/**
	 * Parse input + build the dry-run plan without writing anything.
	 *
	 * @param string               $brand  Raw brand.
	 * @param array<string,mixed>  $params Body params.
	 * @param array<string,mixed>|null $file File array.
	 * @return array<string,mixed>|WP_Error
	 */
	protected static function prepare_plan( $brand, $params, $file ) {
		$slug = Azin_Catalog::sanitize_slug( is_scalar( $brand ) ? (string) $brand : '' );
		if ( '' === $slug ) {
			return self::err( 'azin_invalid_input', 'شناسه برند (brand) الزامی است؛ حروف لاتین کوچک، رقم، - و _.', 400 );
		}
		$text = isset( $params['text_payload'] ) && is_string( $params['text_payload'] ) ? $params['text_payload'] : '';
		$label = isset( $params['source_name'] ) && is_scalar( $params['source_name'] ) ? self::clean_text( (string) $params['source_name'] ) : '';
		$source = self::read_source( $text, $file, $label );
		if ( is_wp_error( $source ) ) {
			return $source;
		}
		$context = self::build_context( $slug, $params, $source, false );
		if ( is_wp_error( $context ) ) {
			return $context;
		}
		// Diff against whatever is active now: the published DB version or the
		// bundled catalog for known brands.
		$base     = Azin_Catalog::catalog_for_slug( $slug );
		$detected = array_merge(
			array(
				'format'      => isset( $source['meta']['format'] ) ? (string) $source['meta']['format'] : '',
				'source_name' => (string) $source['source_name'],
				'bytes'       => isset( $source['bytes'] ) ? (int) $source['bytes'] : 0,
			),
			is_array( $source['meta'] ) ? $source['meta'] : array()
		);
		$plan = self::build_import_plan( $slug, $source['header'], $source['data'], is_array( $base ) ? $base : null, $context, $detected );
		$plan['source'] = array(
			'source_name'   => (string) $source['source_name'],
			'source_sha256' => (string) $source['sha256'],
			'bytes'         => isset( $source['bytes'] ) ? (int) $source['bytes'] : 0,
		);
		$plan['brand']  = $slug;
		return $plan;
	}

	/**
	 * Public preview payload (REST + admin dry-run).
	 *
	 * @param string               $brand  Raw brand.
	 * @param array<string,mixed>  $params Body params.
	 * @param array<string,mixed>|null $file File array.
	 * @return array<string,mixed>|WP_Error
	 */
	public static function preview_payload( $brand, $params, $file = null ) {
		return self::prepare_plan( $brand, $params, $file );
	}

	/**
	 * Create a draft version (optionally publishing it) from parsed input.
	 *
	 * @param string               $brand  Raw brand.
	 * @param array<string,mixed>  $params Body params.
	 * @param array<string,mixed>|null $file File array.
	 * @return array{version:array<string,mixed>,published:bool}|WP_Error
	 */
	public static function create_payload( $brand, $params, $file = null ) {
		global $wpdb;
		$slug = Azin_Catalog::sanitize_slug( is_scalar( $brand ) ? (string) $brand : '' );
		if ( '' === $slug ) {
			return self::err( 'azin_invalid_input', 'شناسه برند (brand) الزامی است.', 400 );
		}
		$context = self::build_context(
			$slug,
			$params,
			array( 'source_name' => '', 'sha256' => '' ),
			true
		);
		if ( is_wp_error( $context ) ) {
			return $context;
		}
		$version = (string) $context['version'];
		// Fail early on duplicate before spending time parsing a large file.
		if ( self::find_by_version( $slug, $version ) ) {
			return self::err( 'azin_price_version_exists', 'نسخهٔ «' . $version . '» برای برند «' . $slug . '» قبلاً ثبت شده است.', 409 );
		}

		$plan = self::prepare_plan( $slug, $params, $file );
		if ( is_wp_error( $plan ) ) {
			return $plan;
		}
		// prepare_plan() re-reads context; use its version-aware context values.
		$context = $plan['context'];
		if ( '' === (string) $context['version'] ) {
			return self::err( 'azin_invalid_input', 'نام نسخه (version) الزامی است.', 400 );
		}
		if ( empty( $plan['ok'] ) ) {
			return self::err(
				'azin_price_version_invalid',
				'اعتبارسنجی لیست قیمت ناموفق بود؛ خطاها را بررسی و اصلاح کنید.',
				400,
				array(
					'errors'   => $plan['errors'],
					'warnings' => $plan['warnings'],
					'summary'  => $plan['summary'],
				)
			);
		}

		$parent  = self::active_version( $slug );
		$payload = array(
			'schema_version' => 1,
			'brand'          => $slug,
			'version'        => $version,
			'list_no'        => (string) $context['list_no'],
			'source_date'    => (string) $context['source_date'],
			'effective_from' => $context['effective_from'],
			'price_valid_until' => $context['price_valid_until'],
			'source_name'    => (string) $plan['source']['source_name'],
			'source_sha256'  => (string) $plan['source']['source_sha256'],
			'rows'           => $plan['normalized_rows'],
			'catalog'        => $plan['catalog'],
			'detected'       => $plan['detected'],
			'warnings'       => $plan['warnings'],
			'summary'        => $plan['summary'],
			'context'        => $context,
			'size_review'    => isset( $plan['size_review'] ) && is_array( $plan['size_review'] ) ? $plan['size_review'] : null,
		);
		$payload_json = wp_json_encode( $payload );
		if ( ! is_string( $payload_json ) ) {
			return self::err( 'azin_server_error', 'رمزگذاری محتوای نسخهٔ قیمت ناموفق بود.', 500 );
		}
		$now   = Azin_Util::now_mysql();
		$table = Azin_DB::price_versions_table();
		$inserted = $wpdb->insert(
			$table,
			array(
				'brand_slug'        => $slug,
				'version'           => $version,
				'list_no'           => (string) $context['list_no'],
				'source_date'       => (string) $context['source_date'],
				'effective_from'    => $context['effective_from'],
				'price_valid_until' => $context['price_valid_until'],
				'status'            => self::STATUS_DRAFT,
				'payload'           => $payload_json,
				'source_name'       => (string) $plan['source']['source_name'],
				'source_sha256'     => (string) $plan['source']['source_sha256'],
				'parent_version'    => $parent ? (string) $parent->version : '',
				'created_by'        => (int) get_current_user_id(),
				'created_at'        => $now,
				'published_at'      => null,
			),
			array( '%s', '%s', '%s', '%s', '%s', '%s', '%s', '%s', '%s', '%s', '%s', '%s', '%d', '%s', '%s' )
		);
		if ( ! $inserted ) {
			// A concurrent duplicate insertion loses on UNIQUE(brand_slug, version).
			if ( self::find_by_version( $slug, $version ) ) {
				return self::err( 'azin_price_version_exists', 'نسخهٔ «' . $version . '» برای برند «' . $slug . '» قبلاً ثبت شده است.', 409 );
			}
			return self::err( 'azin_server_error', 'ذخیره‌سازی نسخهٔ لیست قیمت ناموفق بود. لطفاً دوباره تلاش کنید.', 500 );
		}
		$id = (int) $wpdb->insert_id;

		$published = false;
		$publish_flag = false;
		if ( isset( $params['publish'] ) ) {
			$publish_flag = is_bool( $params['publish'] ) ? $params['publish'] : Azin_Util::to_bool( $params['publish'] );
		}
		if ( $publish_flag ) {
			$result = self::publish_version( $id );
			if ( is_wp_error( $result ) ) {
				// Keep the draft and surface the publish failure with its id.
				$data = $result->get_error_data();
				$data = is_array( $data ) ? $data : array();
				$data['version_id'] = $id;
				$data['status']     = isset( $data['status'] ) ? $data['status'] : 500;
				return new WP_Error( $result->get_error_code(), $result->get_error_message(), $data );
			}
			$published = true;
		}
		$row = self::find_row( $id );
		return array(
			'version'   => $row ? self::version_meta( $row ) : array( 'id' => $id ),
			'published' => $published,
		);
	}

	/**
	 * Publish a version: archive the previous published row for the brand.
	 *
	 * @param int $id Version id.
	 * @return array{version:array<string,mixed>,archived_version_id:int|null}|WP_Error
	 */
	public static function publish_version( $id ) {
		global $wpdb;
		$table = Azin_DB::price_versions_table();
		$row   = self::find_row( $id );
		if ( ! $row ) {
			return self::err( 'azin_price_version_not_found', 'نسخهٔ لیست قیمت مورد نظر پیدا نشد.', 404 );
		}
		if ( self::STATUS_PUBLISHED === (string) $row->status ) {
			return array( 'version' => self::version_meta( $row ), 'archived_version_id' => null );
		}
		$brand = (string) $row->brand_slug;
		$now   = Azin_Util::now_mysql();

		$wpdb->query( 'START TRANSACTION' );
		// Lock every version row of this brand so two concurrent publishes
		// serialize and can never leave two "published" rows behind (MySQL has
		// no partial unique index for one-published-per-brand).
		$locked = $wpdb->get_col( $wpdb->prepare( "SELECT id FROM {$table} WHERE brand_slug = %s FOR UPDATE", $brand ) );
		if ( false === $locked ) {
			$wpdb->query( 'ROLLBACK' );
			return self::err( 'azin_server_error', 'انتشار نسخهٔ لیست قیمت ناموفق بود؛ دوباره تلاش کنید.', 500 );
		}
		$prev = $wpdb->get_var( $wpdb->prepare( "SELECT id FROM {$table} WHERE brand_slug = %s AND status = %s AND id <> %d ORDER BY id DESC LIMIT 1", $brand, self::STATUS_PUBLISHED, (int) $id ) );
		$archived = $wpdb->query( $wpdb->prepare( "UPDATE {$table} SET status = %s WHERE brand_slug = %s AND status = %s AND id <> %d", self::STATUS_ARCHIVED, $brand, self::STATUS_PUBLISHED, (int) $id ) );
		$activated = $wpdb->query( $wpdb->prepare( "UPDATE {$table} SET status = %s, published_at = %s WHERE id = %d", self::STATUS_PUBLISHED, $now, (int) $id ) );
		if ( false === $archived || false === $activated || 1 !== (int) $activated ) {
			$wpdb->query( 'ROLLBACK' );
			return self::err( 'azin_server_error', 'انتشار نسخهٔ لیست قیمت ناموفق بود؛ دوباره تلاش کنید.', 500 );
		}
		$wpdb->query( 'COMMIT' );
		if ( class_exists( 'Azin_Catalog' ) ) {
			Azin_Catalog::flush_catalog_cache( $brand );
		}

		$fresh = self::find_row( $id );
		return array(
			'version'             => $fresh ? self::version_meta( $fresh ) : array( 'id' => (int) $id ),
			'archived_version_id' => $prev ? (int) $prev : null,
		);
	}

	/**
	 * Roll a published version back: it is archived and the brand falls back
	 * to the bundled catalog (there is no automatic restore of an older DB list).
	 *
	 * @param int $id Version id.
	 * @return array<string,mixed>|WP_Error
	 */
	public static function rollback_version( $id ) {
		global $wpdb;
		$table = Azin_DB::price_versions_table();
		$row   = self::find_row( $id );
		if ( ! $row ) {
			return self::err( 'azin_price_version_not_found', 'نسخهٔ لیست قیمت مورد نظر پیدا نشد.', 404 );
		}
		if ( self::STATUS_PUBLISHED !== (string) $row->status ) {
			return self::err( 'azin_price_version_not_published', 'فقط نسخهٔ منتشرشده را می‌توان برگشت داد (rollback).', 409 );
		}
		$updated = $wpdb->query( $wpdb->prepare( "UPDATE {$table} SET status = %s WHERE id = %d AND status = %s", self::STATUS_ARCHIVED, (int) $id, self::STATUS_PUBLISHED ) );
		if ( false === $updated ) {
			return self::err( 'azin_server_error', 'برگشت نسخهٔ لیست قیمت ناموفق بود؛ دوباره تلاش کنید.', 500 );
		}
		if ( 0 === (int) $updated ) {
			$fresh = self::find_row( $id );
			if ( $fresh && self::STATUS_PUBLISHED === (string) $fresh->status ) {
				return self::err( 'azin_server_error', 'برگشت نسخهٔ لیست قیمت ناموفق بود؛ دوباره تلاش کنید.', 500 );
			}
			return self::err( 'azin_price_version_not_published', 'فقط نسخهٔ منتشرشده را می‌توان برگشت داد (rollback).', 409 );
		}
		$fresh = self::find_row( $id );
		if ( class_exists( 'Azin_Catalog' ) ) {
			Azin_Catalog::flush_catalog_cache( (string) $row->brand_slug );
		}
		return array(
			'ok'              => true,
			'version'         => $fresh ? self::version_meta( $fresh ) : array( 'id' => (int) $id ),
			'published_version' => null,
			'active_source'   => 'bundled',
		);
	}

	/**
	 * Hard-delete a draft or archived version. Published rows are protected.
	 *
	 * @param int $id Version id.
	 * @return true|WP_Error
	 */
	public static function delete_version( $id ) {
		global $wpdb;
		$row = self::find_row( $id );
		if ( ! $row ) {
			return self::err( 'azin_price_version_not_found', 'نسخهٔ لیست قیمت مورد نظر پیدا نشد.', 404 );
		}
		if ( self::STATUS_PUBLISHED === (string) $row->status ) {
			return self::err( 'azin_price_version_active', 'نسخهٔ منتشرشده قابل حذف نیست؛ ابتدا آن را rollback کنید.', 409 );
		}
		$deleted = $wpdb->delete( Azin_DB::price_versions_table(), array( 'id' => (int) $id, 'status' => (string) $row->status ), array( '%d', '%s' ) );
		if ( false === $deleted ) {
			return self::err( 'azin_server_error', 'حذف نسخهٔ لیست قیمت ناموفق بود؛ دوباره تلاش کنید.', 500 );
		}
		if ( 0 === (int) $deleted ) {
			return self::err( 'azin_price_version_active', 'این نسخه هم‌زمان تغییر کرد؛ دوباره تلاش کنید.', 409 );
		}
		return true;
	}

	/* ---------------------------------------------------------------------
	 * REST handlers
	 * ------------------------------------------------------------------ */

	/**
	 * Extract the optional uploaded `file` from a REST request.
	 *
	 * @param WP_REST_Request $request Request.
	 * @return array<string,mixed>|null
	 */
	protected static function request_file( $request ) {
		$files = $request->get_file_params();
		if ( is_array( $files ) ) {
			foreach ( array( 'file', 'price_file' ) as $key ) {
				if ( isset( $files[ $key ] ) && is_array( $files[ $key ] ) ) {
					return $files[ $key ];
				}
			}
		}
		return null;
	}

	/**
	 * POST /admin/price-versions/preview.
	 *
	 * @param WP_REST_Request $request Request.
	 * @return WP_REST_Response|WP_Error
	 */
	public static function rest_preview( $request ) {
		$params = Azin_Util::json_params( $request );
		$brand  = isset( $params['brand'] ) ? $params['brand'] : ( isset( $params['brand_slug'] ) ? $params['brand_slug'] : '' );
		$plan   = self::preview_payload( $brand, $params, self::request_file( $request ) );
		if ( is_wp_error( $plan ) ) {
			return $plan;
		}
		return new WP_REST_Response( self::preview_response( $plan ), 200 );
	}

	/**
	 * Shape the public preview response.
	 *
	 * @param array<string,mixed> $plan Plan.
	 * @return array<string,mixed>
	 */
	protected static function preview_response( $plan ) {
		return array(
			'ok'             => ! empty( $plan['ok'] ),
			'brand'          => isset( $plan['brand'] ) ? (string) $plan['brand'] : '',
			'errors'         => isset( $plan['errors'] ) ? $plan['errors'] : array(),
			'warnings'       => isset( $plan['warnings'] ) ? $plan['warnings'] : array(),
			'detected'       => isset( $plan['detected'] ) ? $plan['detected'] : array(),
			'summary'        => isset( $plan['summary'] ) ? $plan['summary'] : array(),
			'changed_prices' => isset( $plan['changed_prices'] ) ? $plan['changed_prices'] : array(),
			'first_rows'     => isset( $plan['first_rows'] ) ? $plan['first_rows'] : array(),
			'size_review'    => isset( $plan['size_review'] ) && is_array( $plan['size_review'] ) ? $plan['size_review'] : self::summarize_size_review( array() ),
		);
	}

	/**
	 * GET /admin/price-versions?brand=.
	 *
	 * @param WP_REST_Request $request Request.
	 * @return WP_REST_Response|WP_Error
	 */
	public static function rest_list( $request ) {
		$raw   = $request->get_param( 'brand' );
		$brand = '';
		if ( null !== $raw && '' !== $raw ) {
			if ( ! is_scalar( $raw ) ) {
				return self::err( 'azin_invalid_input', 'شناسه برند نامعتبر است.', 400 );
			}
			$brand = Azin_Catalog::sanitize_slug( (string) $raw );
			if ( '' === $brand ) {
				return self::err( 'azin_invalid_input', 'شناسه برند نامعتبر است.', 400 );
			}
		}
		$items  = self::get_versions( $brand, 100 );
		$active = '' !== $brand ? self::active_version( $brand ) : null;
		return new WP_REST_Response(
			array(
				'items'  => $items,
				'total'  => count( $items ),
				'brand'  => $brand,
				'active' => $active ? self::version_meta( $active ) : null,
			),
			200
		);
	}

	/**
	 * POST /admin/price-versions (JSON or multipart; optional `publish`).
	 *
	 * @param WP_REST_Request $request Request.
	 * @return WP_REST_Response|WP_Error
	 */
	public static function rest_create( $request ) {
		$params = Azin_Util::json_params( $request );
		$brand  = isset( $params['brand'] ) ? $params['brand'] : ( isset( $params['brand_slug'] ) ? $params['brand_slug'] : '' );
		$result = self::create_payload( $brand, $params, self::request_file( $request ) );
		if ( is_wp_error( $result ) ) {
			return $result;
		}
		return new WP_REST_Response(
			array(
				'ok'        => true,
				'version'   => $result['version'],
				'published' => ! empty( $result['published'] ),
			),
			201
		);
	}

	/**
	 * POST /admin/price-versions/{id}/publish.
	 *
	 * @param WP_REST_Request $request Request.
	 * @return WP_REST_Response|WP_Error
	 */
	public static function rest_publish( $request ) {
		$result = self::publish_version( absint( $request->get_param( 'id' ) ) );
		if ( is_wp_error( $result ) ) {
			return $result;
		}
		return new WP_REST_Response(
			array(
				'ok'                  => true,
				'version'             => $result['version'],
				'archived_version_id' => $result['archived_version_id'],
			),
			200
		);
	}

	/**
	 * POST /admin/price-versions/{id}/rollback.
	 *
	 * @param WP_REST_Request $request Request.
	 * @return WP_REST_Response|WP_Error
	 */
	public static function rest_rollback( $request ) {
		$result = self::rollback_version( absint( $request->get_param( 'id' ) ) );
		if ( is_wp_error( $result ) ) {
			return $result;
		}
		return new WP_REST_Response( $result, 200 );
	}

	/**
	 * DELETE /admin/price-versions/{id} (draft/archived only).
	 *
	 * @param WP_REST_Request $request Request.
	 * @return WP_REST_Response|WP_Error
	 */
	public static function rest_delete( $request ) {
		$result = self::delete_version( absint( $request->get_param( 'id' ) ) );
		if ( is_wp_error( $result ) ) {
			return $result;
		}
		return new WP_REST_Response( array( 'success' => true ), 200 );
	}

	/* ---------------------------------------------------------------------
	 * CSV export (long format) with raw + normalised size + review flags
	 * ------------------------------------------------------------------ */

	/**
	 * Header order of the version CSV export (long format: one row per
	 * variant × price key). `size` is the verbatim raw size; every `size_*`
	 * column is additive review metadata. The export can be re-imported:
	 * metadata columns are recognised and ignored, `size` is the raw size and
	 * `price_key`/`price_label`/`price` form the documented long format.
	 *
	 * @return array<int,string>
	 */
	public static function export_columns() {
		return array(
			'category_id',
			'category_title',
			'variant_id',
			'title',
			'size',
			'size_normalized_text',
			'size_key',
			'size_kind',
			'size_unit',
			'size_value_mm',
			'size_measurement_type',
			'size_hybrid',
			'size_match_type',
			'size_review_status',
			'size_needs_review',
			'size_needs_confirmation',
			'size_auto_mapped',
			'size_custom',
			'size_flags',
			'size_reference_variant_id',
			'size_reference_raw',
			'size_dn',
			'size_nps',
			'size_od',
			'size_standard_reference',
			'unit',
			'bag_count',
			'spec',
			'description',
			'price_key',
			'price_label',
			'price',
		);
	}

	/**
	 * Guard a CSV cell against spreadsheet formula injection.
	 *
	 * @param mixed $value Cell value.
	 * @return string
	 */
	protected static function csv_safe_cell( $value ) {
		$value = is_scalar( $value ) ? (string) $value : '';
		if ( '' !== $value && in_array( $value[0], array( '=', '+', '-', '@', "\t", "\r" ), true ) ) {
			return "'" . $value;
		}
		return $value;
	}

	/**
	 * Build the CSV export of a stored version payload (pure, unit-tested).
	 *
	 * Rows come from the stored catalog snapshot (canonical variants). Size
	 * metadata is taken from the persisted `rows[].size_info` when present;
	 * legacy payloads (created before size normalisation existed) are analysed
	 * on the fly with the embedded shared reference. No database is touched.
	 *
	 * @param array<string,mixed> $payload Decoded version payload (`catalog`, `rows`).
	 * @param string              $brand   Brand slug of the version.
	 * @return string CSV text (no BOM; the download handler prepends one).
	 */
	public static function build_export_csv( $payload, $brand ) {
		if ( ! is_array( $payload ) || ! isset( $payload['catalog'] ) || ! is_array( $payload['catalog'] ) ) {
			return '';
		}
		$catalog = $payload['catalog'];
		if ( ! isset( $catalog['categories'] ) || ! is_array( $catalog['categories'] ) ) {
			return '';
		}
		$brand = (string) $brand;

		// Persisted size_info lookup (first accepted row per variant wins).
		$size_info_map = array();
		if ( isset( $payload['rows'] ) && is_array( $payload['rows'] ) ) {
			foreach ( $payload['rows'] as $row ) {
				if ( ! is_array( $row ) || ! isset( $row['category_id'], $row['variant_id'] ) ) {
					continue;
				}
				$key = (string) $row['category_id'] . "\0" . (string) $row['variant_id'];
				if ( isset( $size_info_map[ $key ] ) ) {
					continue;
				}
				if ( isset( $row['size_info'] ) && is_array( $row['size_info'] ) && isset( $row['size_info']['review_status'] ) ) {
					$size_info_map[ $key ] = $row['size_info'];
				}
			}
		}

		$columns = self::export_columns();
		$handle  = fopen( 'php://temp', 'r+' ); // phpcs:ignore WordPress.WP.AlternativeFunctions.file_system_operations_fopen
		if ( false === $handle ) {
			return '';
		}
		fputcsv( $handle, $columns, ',', '"', '' );

		foreach ( $catalog['categories'] as $category ) {
			if ( ! is_array( $category ) || ! isset( $category['variants'] ) || ! is_array( $category['variants'] ) ) {
				continue;
			}
			$cat_id    = isset( $category['id'] ) ? (string) $category['id'] : '';
			$cat_title = isset( $category['title'] ) ? (string) $category['title'] : '';
			$cat_unit  = isset( $category['unit'] ) ? (string) $category['unit'] : '';
			$col_order = array();
			$col_labels = array();
			if ( isset( $category['columns'] ) && is_array( $category['columns'] ) ) {
				foreach ( $category['columns'] as $col ) {
					if ( is_array( $col ) && isset( $col['key'] ) && '' !== (string) $col['key'] ) {
						$ck                = (string) $col['key'];
						$col_order[]       = $ck;
						$col_labels[ $ck ] = isset( $col['label'] ) && '' !== (string) $col['label'] ? (string) $col['label'] : $ck;
					}
				}
			}
			foreach ( $category['variants'] as $variant ) {
				if ( ! is_array( $variant ) || ! isset( $variant['id'] ) ) {
					continue;
				}
				$vid   = (string) $variant['id'];
				$size  = isset( $variant['size'] ) ? (string) $variant['size'] : '';
				$title = isset( $variant['title'] ) ? (string) $variant['title'] : '';
				$spec  = isset( $variant['spec'] ) ? (string) $variant['spec'] : '';
				$desc  = isset( $variant['description'] ) ? (string) $variant['description'] : '';
				$bag   = isset( $variant['bag_count'] ) && null !== $variant['bag_count'] ? (string) $variant['bag_count'] : '';
				$unit  = isset( $variant['unit'] ) && '' !== (string) $variant['unit'] ? (string) $variant['unit'] : $cat_unit;

				$key = $cat_id . "\0" . $vid;
				$info = isset( $size_info_map[ $key ] ) ? $size_info_map[ $key ] : Azin_Size::analyze( $size, $brand, $cat_id, $vid, $cat_title );
				$match = isset( $info['match'] ) && is_array( $info['match'] ) ? $info['match'] : null;
				$std   = isset( $info['standard'] ) && is_array( $info['standard'] ) ? $info['standard'] : array();

				$prices = isset( $variant['prices'] ) && is_array( $variant['prices'] ) ? $variant['prices'] : array();
				$price_keys = array();
				foreach ( $col_order as $ck ) {
					if ( array_key_exists( $ck, $prices ) ) {
						$price_keys[] = $ck;
					}
				}
				foreach ( array_keys( $prices ) as $pk ) {
					if ( ! in_array( (string) $pk, $price_keys, true ) ) {
						$price_keys[] = (string) $pk;
					}
				}
				if ( empty( $price_keys ) ) {
					$price_keys[] = '';
				}

				$meta = array(
					'category_id'              => $cat_id,
					'category_title'           => $cat_title,
					'variant_id'               => $vid,
					'title'                    => $title,
					'size'                     => $size,
					'size_normalized_text'     => isset( $info['normalized'] ) ? (string) $info['normalized'] : '',
					'size_key'                 => isset( $info['key'] ) ? (string) $info['key'] : '',
					'size_kind'                => isset( $info['kind'] ) ? (string) $info['kind'] : '',
					'size_unit'                => isset( $info['unit'] ) ? (string) $info['unit'] : '',
					'size_value_mm'            => isset( $info['value_mm'] ) && null !== $info['value_mm'] ? Azin_Size::format_number( $info['value_mm'] ) : '',
					'size_measurement_type'    => isset( $info['measurement_type'] ) ? (string) $info['measurement_type'] : '',
					'size_hybrid'              => ! empty( $info['hybrid'] ) ? '1' : '0',
					'size_match_type'          => is_array( $match ) && isset( $match['type'] ) ? (string) $match['type'] : '',
					'size_review_status'       => isset( $info['review_status'] ) ? (string) $info['review_status'] : '',
					'size_needs_review'        => ! empty( $info['needs_review'] ) ? '1' : '0',
					'size_needs_confirmation'  => ! empty( $info['needs_confirmation'] ) ? '1' : '0',
					'size_auto_mapped'         => ! empty( $info['auto_mapped'] ) ? '1' : '0',
					'size_custom'              => ! empty( $info['custom'] ) ? '1' : '0',
					'size_flags'               => isset( $info['flags'] ) && is_array( $info['flags'] ) ? implode( '|', $info['flags'] ) : '',
					'size_reference_variant_id' => is_array( $match ) && isset( $match['reference']['variant_id'] ) ? (string) $match['reference']['variant_id'] : '',
					'size_reference_raw'       => is_array( $match ) && isset( $match['reference']['raw_size'] ) ? (string) $match['reference']['raw_size'] : '',
					'size_dn'                  => isset( $std['dn'] ) ? (string) $std['dn'] : Azin_Size::UNKNOWN_STANDARD,
					'size_nps'                 => isset( $std['nps'] ) ? (string) $std['nps'] : Azin_Size::UNKNOWN_STANDARD,
					'size_od'                  => isset( $std['od'] ) ? (string) $std['od'] : Azin_Size::UNKNOWN_STANDARD,
					'size_standard_reference'  => isset( $std['reference'] ) ? (string) $std['reference'] : Azin_Size::STANDARD_REFERENCE_NOTE,
					'unit'                     => $unit,
					'bag_count'                => $bag,
					'spec'                     => $spec,
					'description'              => $desc,
				);
				foreach ( $price_keys as $pk ) {
					$price = '' === $pk ? null : ( array_key_exists( $pk, $prices ) ? $prices[ $pk ] : null );
					if ( '' === $pk ) {
						$price_cell = '';
					} elseif ( null === $price ) {
						$price_cell = '*';
					} else {
						$price_cell = (string) (int) $price;
					}
					$line = array();
					foreach ( $columns as $column ) {
						if ( 'price_key' === $column ) {
							$line[] = self::csv_safe_cell( $pk );
						} elseif ( 'price_label' === $column ) {
							$line[] = self::csv_safe_cell( '' !== $pk && isset( $col_labels[ $pk ] ) ? $col_labels[ $pk ] : $pk );
						} elseif ( 'price' === $column ) {
							$line[] = $price_cell;
						} elseif ( array_key_exists( $column, $meta ) ) {
							$line[] = self::csv_safe_cell( $meta[ $column ] );
						} else {
							$line[] = '';
						}
					}
					fputcsv( $handle, $line, ',', '"', '' );
				}
			}
		}
		rewind( $handle );
		$csv = stream_get_contents( $handle );
		fclose( $handle );
		return is_string( $csv ) ? $csv : '';
	}

	/**
	 * Admin-post URL that downloads a version as CSV.
	 *
	 * @param int $id Version id.
	 * @return string
	 */
	public static function export_url( $id ) {
		$id = (int) $id;
		return add_query_arg(
			array(
				'action'     => 'azin_price_version_csv',
				'version_id' => $id,
				'_wpnonce'   => wp_create_nonce( 'azin_price_version_csv_' . $id ),
			),
			admin_url( 'admin-post.php' )
		);
	}

	/**
	 * admin-post: download a stored price version as an Excel-compatible CSV
	 * (UTF-8 BOM) including raw + normalised size and review flags.
	 *
	 * @return void
	 */
	public static function handle_admin_csv() {
		if ( ! current_user_can( 'manage_options' ) ) {
			wp_die( esc_html( 'شما دسترسی لازم برای این عملیات را ندارید.' ), '', array( 'response' => 403 ) );
		}
		$id = isset( $_GET['version_id'] ) ? absint( wp_unslash( $_GET['version_id'] ) ) : 0; // phpcs:ignore WordPress.Security.NonceVerification.Recommended
		check_admin_referer( 'azin_price_version_csv_' . $id );
		$row = self::find_row( $id );
		if ( ! $row ) {
			wp_die( esc_html( 'نسخهٔ لیست قیمت مورد نظر پیدا نشد.' ), '', array( 'response' => 404 ) );
		}
		$payload = self::decode_payload( $row );
		$csv     = self::build_export_csv( $payload, (string) $row->brand_slug );
		if ( '' === $csv ) {
			wp_die( esc_html( 'این نسخه کاتالوگ قابل خروجی‌گرفتن ندارد.' ), '', array( 'response' => 404 ) );
		}
		$safe_name = trim( (string) preg_replace( '/[^A-Za-z0-9._-]+/', '-', (string) $row->brand_slug . '-' . (string) $row->version ), '-' );
		if ( '' === $safe_name ) {
			$safe_name = 'price-version';
		}
		nocache_headers();
		header( 'Content-Type: text/csv; charset=utf-8' );
		header( 'Content-Disposition: attachment; filename="azin-price-version-' . $safe_name . '-' . $id . '.csv"' );
		echo "\xEF\xBB\xBF"; // UTF-8 BOM for Excel.
		echo $csv; // phpcs:ignore WordPress.Security.EscapeOutput.OutputNotEscaped -- CSV attachment, cells are guarded above.
		exit;
	}

	/* ---------------------------------------------------------------------
	 * Admin page (settings → پیش‌فاکتور آذین → نسخه‌های لیست قیمت)
	 * ------------------------------------------------------------------ */

	/**
	 * Flash transient key for the current admin user.
	 *
	 * @return string
	 */
	protected static function flash_key() {
		return 'azin_pv_flash_' . (int) get_current_user_id();
	}

	/**
	 * Store an admin flash/preview result and redirect back to the section.
	 *
	 * @param string               $notice Notice key.
	 * @param array<string,mixed>|null $flash  Flash payload.
	 * @return void
	 */
	protected static function admin_redirect( $notice, $flash = null ) {
		if ( is_array( $flash ) ) {
			set_transient( self::flash_key(), $flash, 15 * MINUTE_IN_SECONDS );
		}
		$url = add_query_arg(
			array(
				'page'        => Azin_Admin::PAGE_SLUG,
				'azin_notice' => sanitize_key( $notice ),
			),
			admin_url( 'options-general.php' )
		);
		wp_safe_redirect( $url . '#azin-price-versions' );
		exit;
	}

	/**
	 * Collect the import form fields from $_POST (admin-post.php).
	 *
	 * @return array<string,mixed>
	 */
	protected static function admin_params_from_post() {
		$params = array();
		foreach ( array( 'brand', 'version', 'list_no', 'source_date', 'effective_from', 'price_valid_until', 'source_name', 'title', 'brand_name' ) as $key ) {
			if ( isset( $_POST[ $key ] ) && is_scalar( $_POST[ $key ] ) ) { // phpcs:ignore WordPress.Security.NonceVerification.Missing
				$params[ $key ] = sanitize_text_field( wp_unslash( (string) $_POST[ $key ] ) ); // phpcs:ignore WordPress.Security.NonceVerification.Missing
			}
		}
		if ( isset( $_POST['text_payload'] ) && is_string( $_POST['text_payload'] ) ) { // phpcs:ignore WordPress.Security.NonceVerification.Missing, WordPress.Security.ValidatedSanitizedInput.InputNotSanitized
			$params['text_payload'] = wp_unslash( $_POST['text_payload'] ); // phpcs:ignore WordPress.Security.NonceVerification.Missing, WordPress.Security.ValidatedSanitizedInput.InputNotSanitized
		}
		$params['publish'] = ! empty( $_POST['publish'] ); // phpcs:ignore WordPress.Security.NonceVerification.Missing
		return $params;
	}

	/**
	 * admin-post: preview (dry-run) or create from the upload form.
	 *
	 * @return void
	 */
	public static function handle_admin_form() {
		if ( ! current_user_can( 'manage_options' ) ) {
			wp_die( esc_html( 'شما دسترسی لازم برای این عملیات را ندارید.' ), '', array( 'response' => 403 ) );
		}
		check_admin_referer( 'azin_price_version_form' );
		$params  = self::admin_params_from_post();
		$action  = isset( $_POST['azin_action'] ) ? sanitize_key( wp_unslash( $_POST['azin_action'] ) ) : 'preview'; // phpcs:ignore WordPress.Security.NonceVerification.Missing
		$file    = isset( $_FILES['price_file'] ) && is_array( $_FILES['price_file'] ) ? $_FILES['price_file'] : null; // phpcs:ignore WordPress.Security.NonceVerification.Missing, WordPress.Security.ValidatedSanitizedInput.InputNotSanitized
		$brand   = isset( $params['brand'] ) ? (string) $params['brand'] : '';

		if ( 'create' === $action ) {
			$result = self::create_payload( $brand, $params, $file );
			if ( is_wp_error( $result ) ) {
				$data = $result->get_error_data();
				self::admin_redirect(
					'price_error',
					array(
						'type'    => 'error',
						'message' => $result->get_error_message(),
						'details' => is_array( $data ) && isset( $data['errors'] ) ? $data['errors'] : array(),
					)
				);
			}
			$published = ! empty( $result['published'] );
			self::admin_redirect(
				$published ? 'price_published' : 'price_created',
				array(
					'type'    => 'success',
					'message' => $published ? 'نسخه ایجاد و منتشر شد.' : 'نسخهٔ پیش‌نویس ایجاد شد.',
				)
			);
		}

		$plan = self::preview_payload( $brand, $params, $file );
		if ( is_wp_error( $plan ) ) {
			$data = $plan->get_error_data();
			self::admin_redirect(
				'price_error',
				array(
					'type'    => 'error',
					'message' => $plan->get_error_message(),
					'code'    => $plan->get_error_code(),
					'details' => is_array( $data ) && isset( $data['errors'] ) ? $data['errors'] : array(),
				)
			);
		}
		self::admin_redirect(
			'price_preview',
			array(
				'type'    => 'info',
				'message' => 'پیش‌نمایش (dry-run) آماده شد؛ هنوز چیزی ذخیره یا منتشر نشده است.',
				'preview' => self::preview_response( $plan ),
				'form'    => array(
					'brand'   => $brand,
					'version' => isset( $params['version'] ) ? (string) $params['version'] : '',
				),
			)
		);
	}

	/**
	 * admin-post: publish / rollback / delete from the versions table.
	 *
	 * @return void
	 */
	public static function handle_admin_action() {
		if ( ! current_user_can( 'manage_options' ) ) {
			wp_die( esc_html( 'شما دسترسی لازم برای این عملیات را ندارید.' ), '', array( 'response' => 403 ) );
		}
		$id   = isset( $_POST['version_id'] ) ? absint( wp_unslash( $_POST['version_id'] ) ) : 0; // phpcs:ignore WordPress.Security.NonceVerification.Missing
		$op   = isset( $_POST['op'] ) ? sanitize_key( wp_unslash( $_POST['op'] ) ) : ''; // phpcs:ignore WordPress.Security.NonceVerification.Missing
		check_admin_referer( 'azin_price_version_action_' . $id . '_' . $op );

		if ( 'publish' === $op ) {
			$result = self::publish_version( $id );
			$notice = 'price_published';
		} elseif ( 'rollback' === $op ) {
			$result = self::rollback_version( $id );
			$notice = 'price_rolled_back';
		} elseif ( 'delete' === $op ) {
			$result = self::delete_version( $id );
			$notice = 'price_deleted';
		} else {
			$result = self::err( 'azin_invalid_input', 'عملیات نامعتبر است.', 400 );
			$notice = 'price_error';
		}
		if ( is_wp_error( $result ) ) {
			self::admin_redirect(
				'price_error',
				array(
					'type'    => 'error',
					'message' => $result->get_error_message(),
					'details' => array(),
				)
			);
		}
		self::admin_redirect( $notice, array( 'type' => 'success', 'message' => 'عملیات با موفقیت انجام شد.' ) );
	}

	/**
	 * Render the «نسخه‌های لیست قیمت» admin section (dry-run form, result, list).
	 *
	 * @return void
	 */
	public static function render_admin_section() {
		$flash = get_transient( self::flash_key() );
		delete_transient( self::flash_key() );
		$flash = is_array( $flash ) ? $flash : null;

		$brands = array();
		foreach ( Azin_Catalog::brand_objects() as $brand_item ) {
			$brands[ $brand_item['slug'] ] = $brand_item['name'];
		}
		$versions = self::get_versions( '', 100 );
		$status_labels = array(
			self::STATUS_DRAFT     => 'پیش‌نویس',
			self::STATUS_PUBLISHED => 'منتشرشده (فعال)',
			self::STATUS_ARCHIVED  => 'آرشیو',
		);
		$admin_post = admin_url( 'admin-post.php' );
		$prefill_brand = ( $flash && isset( $flash['form']['brand'] ) && '' !== (string) $flash['form']['brand'] ) ? (string) $flash['form']['brand'] : '';
		$prefill_version = ( $flash && isset( $flash['form']['version'] ) ) ? (string) $flash['form']['version'] : '';
		?>
		<hr />

		<!-- ==================== PRICE VERSIONS ==================== -->
		<h2 id="azin-price-versions">نسخه‌های لیست قیمت (ورود، پیش‌نمایش، انتشار، بازگشت)</h2>
		<p>فایل CSV یا XLSX (یا متن CSV کپی‌شده) را وارد کنید. ابتدا «پیش‌نمایش» را بزنید؛ پیش‌نمایش هیچ چیزی ذخیره نمی‌کند. سپس با «ایجاد نسخه» یک پیش‌نویس بسازید و از جدول پایین آن را منتشر یا rollback کنید. فایل‌های همراه افزونه (<code dir="ltr">data/*.json</code>) هرگز بازنویسی نمی‌شوند؛ کاتالوگ فعال از پایگاه داده خوانده می‌شود و با rollback به فایل همراه برمی‌گردد. <strong>فایل PDF خام پشتیبانی نمی‌شود</strong>؛ جدول PDF را به‌صورت متن CSV در کادر «متن CSV» بچسبانید.</p>
		<p class="description">ستون‌های الزامی: <code dir="ltr">category_id</code>، <code dir="ltr">variant_id</code>، <code dir="ltr">size</code> و حداقل یک ستون قیمت. ستون‌های اختیاری: <code dir="ltr">category_title</code>، <code dir="ltr">title</code>، <code dir="ltr">spec</code>، <code dir="ltr">description</code>، <code dir="ltr">unit</code>، <code dir="ltr">bag_count</code>. قیمت‌ها عدد صحیح نامنفی به تومان (ارقام فارسی و جداکننده هزارگان پذیرفته می‌شود؛ اعشار/منفی رد می‌شود). ستون‌های <code dir="ltr">price</code>، <code dir="ltr">price_light</code>، <code dir="ltr">price_heavy</code>، «قیمت سبک» و ... به قیمت‌های همان دسته نگاشت می‌شوند. قالب long با ستون‌های <code dir="ltr">price_key</code> + <code dir="ltr">price</code> نیز پشتیبانی می‌شود. <strong>موتور سایز PHP:</strong> متن خام <code dir="ltr">size</code> دست‌نخورده می‌ماند؛ کلید/نوع نرمال‌شده (mm، اینچ اسمی، DN، ترکیبی) و پرچم‌های بازبینی به‌ازای هر ردیف در <code dir="ltr">size_info</code> ذخیره و در پیش‌نمایش/خروجی CSV نمایش داده می‌شود. فقط تطبیق دقیق خام/نرمال‌شده با مرجع مشترک برند+دسته «نگاشت خودکار» است؛ تبدیل ریاضی واحد، نزدیکی اسمی و بازه فقط «نیازمند تأیید» هستند و سایز مبهم/خارج از کاتالوگ هرگز خودکار به محصول رسمی نگاشت نمی‌شود. خروجی CSV هر نسخه شامل raw + normalized + پرچم‌هاست. جزئیات کامل در <code dir="ltr">docs/API_CONTRACT.md</code>.</p>

		<?php if ( $flash ) : ?>
			<div class="notice notice-<?php echo esc_attr( isset( $flash['type'] ) && 'error' === $flash['type'] ? 'error' : ( isset( $flash['type'] ) && 'success' === $flash['type'] ? 'success' : 'info' ) ); ?>" style="padding:10px 12px;margin:10px 0;max-width:1250px">
				<p style="margin:0"><strong><?php echo esc_html( isset( $flash['message'] ) ? (string) $flash['message'] : '' ); ?></strong></p>
				<?php if ( ! empty( $flash['details'] ) && is_array( $flash['details'] ) ) : ?>
					<ul style="margin:6px 0 0 18px;list-style:disc">
						<?php foreach ( $flash['details'] as $detail ) : ?>
							<li><?php echo esc_html( is_array( $detail ) ? ( '[' . ( isset( $detail['row'] ) ? (string) $detail['row'] : '?' ) . '] ' . (string) ( isset( $detail['message'] ) ? $detail['message'] : '' ) ) : (string) $detail ); ?></li>
						<?php endforeach; ?>
					</ul>
				<?php endif; ?>
			</div>
		<?php endif; ?>

		<?php if ( $flash && ! empty( $flash['preview'] ) && is_array( $flash['preview'] ) ) : ?>
			<?php $pv = $flash['preview']; ?>
			<div id="azin-pv-preview" style="border:1px solid #c3c4c7;background:#fff;padding:12px;margin:12px 0;max-width:1250px">
				<h3 style="margin-top:0">نتیجهٔ پیش‌نمایش (dry-run) — <?php echo ! empty( $pv['ok'] ) ? '<span style="color:#008a20">بدون خطا</span>' : '<span style="color:#b32d2e">دارای خطا</span>'; ?></h3>
				<p>
					برند: <code dir="ltr"><?php echo esc_html( (string) ( isset( $pv['brand'] ) ? $pv['brand'] : '' ) ); ?></code>
					&nbsp;|&nbsp; قالب: <code dir="ltr"><?php echo esc_html( (string) ( isset( $pv['detected']['format'] ) ? $pv['detected']['format'] : '' ) ); ?></code>
					&nbsp;|&nbsp; ردیف‌های داده: <strong><?php echo esc_html( (string) ( isset( $pv['summary']['rows'] ) ? $pv['summary']['rows'] : 0 ) ); ?></strong>
					&nbsp;|&nbsp; دسته‌ها: <strong><?php echo esc_html( (string) ( isset( $pv['summary']['categories'] ) ? $pv['summary']['categories'] : 0 ) ); ?></strong>
					&nbsp;|&nbsp; تغییر قیمت: <strong><?php echo esc_html( (string) ( isset( $pv['summary']['changed'] ) ? $pv['summary']['changed'] : 0 ) ); ?></strong>
					&nbsp;|&nbsp; افزوده: <strong><?php echo esc_html( (string) ( isset( $pv['summary']['added'] ) ? $pv['summary']['added'] : 0 ) ); ?></strong>
					&nbsp;|&nbsp; حذف‌شده: <strong><?php echo esc_html( (string) ( isset( $pv['summary']['removed'] ) ? $pv['summary']['removed'] : 0 ) ); ?></strong>
					&nbsp;|&nbsp; سایز نیازمند بازبینی: <strong><?php echo esc_html( (string) ( isset( $pv['summary']['size_needs_review'] ) ? $pv['summary']['size_needs_review'] : 0 ) ); ?></strong>
					&nbsp;|&nbsp; نگاشت خودکار سایز: <strong><?php echo esc_html( (string) ( isset( $pv['summary']['size_auto_mapped'] ) ? $pv['summary']['size_auto_mapped'] : 0 ) ); ?></strong>
				</p>
				<?php if ( ! empty( $pv['errors'] ) ) : ?>
					<h4 style="color:#b32d2e">خطاها (<?php echo esc_html( (string) count( $pv['errors'] ) ); ?>)</h4>
					<ul style="margin:0 0 8px 18px;list-style:disc">
						<?php foreach ( $pv['errors'] as $err ) : ?>
							<li>[ردیف <?php echo esc_html( (string) ( isset( $err['row'] ) ? $err['row'] : '?' ) ); ?><?php echo ! empty( $err['column'] ) ? ' / ستون ' . esc_html( (string) $err['column'] ) : ''; ?>] <?php echo esc_html( (string) ( isset( $err['message'] ) ? $err['message'] : '' ) ); ?> <code dir="ltr"><?php echo esc_html( (string) ( isset( $err['code'] ) ? $err['code'] : '' ) ); ?></code></li>
						<?php endforeach; ?>
					</ul>
				<?php endif; ?>
				<?php if ( ! empty( $pv['warnings'] ) ) : ?>
					<h4>هشدارها (<?php echo esc_html( (string) count( $pv['warnings'] ) ); ?>)</h4>
					<ul style="margin:0 0 8px 18px;list-style:disc">
						<?php foreach ( array_slice( $pv['warnings'], 0, 15 ) as $warn ) : ?>
							<li><?php echo esc_html( (string) ( isset( $warn['message'] ) ? $warn['message'] : '' ) ); ?></li>
						<?php endforeach; ?>
					</ul>
				<?php endif; ?>
				<?php if ( ! empty( $pv['size_review']['flagged'] ) && is_array( $pv['size_review']['flagged'] ) ) : ?>
					<?php $sr = $pv['size_review']; ?>
					<h4>بازبینی سایزها — <?php echo esc_html( (string) ( isset( $sr['flagged_total'] ) ? $sr['flagged_total'] : count( $sr['flagged'] ) ) ); ?> مورد (نمایش حداکثر <?php echo esc_html( (string) count( $sr['flagged'] ) ); ?> مورد؛ خروجی CSV کامل است)</h4>
					<div style="overflow-x:auto">
						<table class="widefat striped" style="max-width:1250px">
							<thead><tr><th>ردیف</th><th>دسته</th><th>کد کالا</th><th>سایز خام</th><th>کلید نرمال‌شده</th><th>نوع</th><th>وضعیت بازبینی</th><th>تطبیق</th><th>پرچم‌ها</th></tr></thead>
							<tbody>
							<?php foreach ( $sr['flagged'] as $fl ) : ?>
								<tr>
									<td><?php echo esc_html( (string) ( isset( $fl['row'] ) ? $fl['row'] : '' ) ); ?></td>
									<td><code dir="ltr"><?php echo esc_html( (string) ( isset( $fl['category_id'] ) ? $fl['category_id'] : '' ) ); ?></code></td>
									<td><code dir="ltr"><?php echo esc_html( (string) ( isset( $fl['variant_id'] ) ? $fl['variant_id'] : '' ) ); ?></code></td>
									<td><?php echo esc_html( (string) ( isset( $fl['size'] ) ? $fl['size'] : '' ) ); ?></td>
									<td><code dir="ltr"><?php echo esc_html( (string) ( isset( $fl['size_key'] ) ? $fl['size_key'] : '' ) ); ?></code></td>
									<td><code dir="ltr"><?php echo esc_html( (string) ( isset( $fl['size_kind'] ) ? $fl['size_kind'] : '' ) ); ?></code></td>
									<td>
										<code dir="ltr"><?php echo esc_html( (string) ( isset( $fl['review_status'] ) ? $fl['review_status'] : '' ) ); ?></code>
										<?php if ( ! empty( $fl['needs_confirmation'] ) ) : ?><br /><span style="color:#b32d2e">نیازمند تأیید</span><?php endif; ?>
									</td>
									<td>
										<?php if ( '' !== (string) ( isset( $fl['match_type'] ) ? $fl['match_type'] : '' ) ) : ?>
											<code dir="ltr"><?php echo esc_html( (string) $fl['match_type'] ); ?></code>
											<?php if ( '' !== (string) ( isset( $fl['reference_variant_id'] ) ? $fl['reference_variant_id'] : '' ) ) : ?>
												<br /><span class="description">مرجع: <code dir="ltr"><?php echo esc_html( (string) $fl['reference_variant_id'] ); ?></code></span>
											<?php endif; ?>
										<?php else : ?>
											—
										<?php endif; ?>
									</td>
									<td style="max-width:260px"><code dir="ltr" style="white-space:normal"><?php echo esc_html( implode( ', ', isset( $fl['flags'] ) && is_array( $fl['flags'] ) ? $fl['flags'] : array() ) ); ?></code></td>
								</tr>
							<?php endforeach; ?>
							</tbody>
						</table>
					</div>
				<?php endif; ?>
				<?php if ( ! empty( $pv['first_rows'] ) ) : ?>
					<h4>اولین ردیف‌های نرمال‌شده</h4>
					<div style="overflow-x:auto">
						<table class="widefat striped" style="max-width:1250px">
							<thead><tr><th>ردیف</th><th>دسته</th><th>کد کالا</th><th>عنوان</th><th>سایز (خام)</th><th>کلید / نوع سایز</th><th>بازبینی سایز</th><th>واحد</th><th>قیمت‌ها (تومان)</th></tr></thead>
							<tbody>
							<?php foreach ( $pv['first_rows'] as $r ) : ?>
								<?php $si = isset( $r['size_info'] ) && is_array( $r['size_info'] ) ? $r['size_info'] : null; ?>
								<tr>
									<td><?php echo esc_html( (string) ( isset( $r['row'] ) ? $r['row'] : '' ) ); ?></td>
									<td><code dir="ltr"><?php echo esc_html( (string) ( isset( $r['category_id'] ) ? $r['category_id'] : '' ) ); ?></code></td>
									<td><code dir="ltr"><?php echo esc_html( (string) ( isset( $r['variant_id'] ) ? $r['variant_id'] : '' ) ); ?></code></td>
									<td><?php echo esc_html( (string) ( isset( $r['title'] ) ? $r['title'] : '' ) ); ?></td>
									<td><?php echo esc_html( (string) ( isset( $r['size'] ) ? $r['size'] : '' ) ); ?></td>
									<td><?php if ( $si ) : ?><code dir="ltr"><?php echo esc_html( (string) $si['key'] ); ?></code><br /><span class="description"><code dir="ltr"><?php echo esc_html( (string) $si['kind'] ); ?></code></span><?php else : ?>—<?php endif; ?></td>
									<td><?php if ( $si ) : ?><code dir="ltr"><?php echo esc_html( (string) $si['review_status'] ); ?></code><?php if ( ! empty( $si['needs_review'] ) ) : ?><br /><span style="color:#b32d2e">بازبینی لازم</span><?php endif; ?><?php else : ?>—<?php endif; ?></td>
									<td><?php echo esc_html( (string) ( isset( $r['unit'] ) ? $r['unit'] : '' ) ); ?></td>
									<td><code dir="ltr"><?php echo esc_html( (string) wp_json_encode( isset( $r['prices'] ) ? $r['prices'] : array() ) ); ?></code></td>
								</tr>
							<?php endforeach; ?>
							</tbody>
						</table>
					</div>
				<?php endif; ?>
				<?php if ( ! empty( $pv['changed_prices'] ) ) : ?>
					<h4>تغییرات قیمت — <?php echo esc_html( (string) ( isset( $pv['summary']['changed_prices'] ) ? $pv['summary']['changed_prices'] : count( $pv['changed_prices'] ) ) ); ?> مورد (نمایش حداکثر ۵۰ مورد)</h4>
					<div style="overflow-x:auto">
						<table class="widefat striped" style="max-width:1000px">
							<thead><tr><th>دسته</th><th>کد کالا</th><th>سایز</th><th>کلید قیمت</th><th>قیمت قبلی</th><th>قیمت جدید</th></tr></thead>
							<tbody>
							<?php foreach ( array_slice( $pv['changed_prices'], 0, 50 ) as $ch ) : ?>
								<tr>
									<td><code dir="ltr"><?php echo esc_html( (string) ( isset( $ch['category_id'] ) ? $ch['category_id'] : '' ) ); ?></code></td>
									<td><code dir="ltr"><?php echo esc_html( (string) ( isset( $ch['variant_id'] ) ? $ch['variant_id'] : '' ) ); ?></code></td>
									<td><?php echo esc_html( (string) ( isset( $ch['size'] ) ? $ch['size'] : '' ) ); ?></td>
									<td><code dir="ltr"><?php echo esc_html( (string) ( isset( $ch['price_key'] ) ? $ch['price_key'] : '' ) ); ?></code></td>
									<td><?php echo null === ( isset( $ch['old'] ) ? $ch['old'] : null ) ? '—' : esc_html( number_format_i18n( (int) $ch['old'] ) ); ?></td>
									<td><?php echo null === ( isset( $ch['new'] ) ? $ch['new'] : null ) ? '—' : esc_html( number_format_i18n( (int) $ch['new'] ) ); ?></td>
								</tr>
							<?php endforeach; ?>
							</tbody>
						</table>
					</div>
				<?php endif; ?>
			</div>
		<?php endif; ?>

		<form method="post" action="<?php echo esc_url( $admin_post ); ?>" enctype="multipart/form-data" style="max-width:1250px;margin:12px 0;border:1px solid #dcdcde;background:#fff;padding:12px">
			<input type="hidden" name="action" value="azin_price_version_form" />
			<?php wp_nonce_field( 'azin_price_version_form' ); ?>
			<table class="form-table" role="presentation">
				<tr>
					<th scope="row"><label for="azin_pv_brand">برند</label></th>
					<td>
						<input type="text" id="azin_pv_brand" name="brand" list="azin-pv-brand-list" value="<?php echo esc_attr( $prefill_brand ); ?>" dir="ltr" class="regular-text" placeholder="iran-ettehad" required />
						<datalist id="azin-pv-brand-list">
							<?php foreach ( $brands as $b_slug => $b_name ) : ?>
								<option value="<?php echo esc_attr( (string) $b_slug ); ?>"><?php echo esc_html( (string) $b_name ); ?></option>
							<?php endforeach; ?>
						</datalist>
						<p class="description">برای برندهای شناخته‌شده نشانی فایل همراه و برای برند جدید (مثلاً برند آزمایشی <code dir="ltr">zz-test</code>) کاتالوگ خالی مبنا قرار می‌گیرد.</p>
					</td>
				</tr>
				<tr>
					<th scope="row"><label for="azin_pv_version">نام نسخه</label></th>
					<td><input type="text" id="azin_pv_version" name="version" value="<?php echo esc_attr( $prefill_version ); ?>" dir="ltr" class="regular-text" placeholder="PL1405-08" maxlength="64" required /> <span class="description">یکتا برای هر برند.</span></td>
				</tr>
				<tr>
					<th scope="row"><label for="azin_pv_list_no">شماره لیست</label></th>
					<td><input type="text" id="azin_pv_list_no" name="list_no" class="regular-text" dir="ltr" placeholder="PL1405-08" maxlength="64" /></td>
				</tr>
				<tr>
					<th scope="row"><label for="azin_pv_source_date">تاریخ منبع</label></th>
					<td><input type="text" id="azin_pv_source_date" name="source_date" class="regular-text" dir="ltr" placeholder="1405/08/10" maxlength="32" /> <span class="description">متن آزاد (شمسی یا میلادی) که در کاتالوگ و /brands بازگردانده می‌شود.</span></td>
				</tr>
				<tr>
					<th scope="row"><label for="azin_pv_effective_from">شروع اعتبار</label></th>
					<td><input type="date" id="azin_pv_effective_from" name="effective_from" dir="ltr" /> <label for="azin_pv_valid_until">تا</label> <input type="date" id="azin_pv_valid_until" name="price_valid_until" dir="ltr" /> <span class="description">اختیاری (YYYY-MM-DD میلادی).</span></td>
				</tr>
				<tr>
					<th scope="row"><label for="azin_pv_title">عنوان کاتالوگ / برند</label></th>
					<td><input type="text" id="azin_pv_title" name="title" class="regular-text" maxlength="190" placeholder="برای برند جدید: نام نمایشی" /> <input type="text" name="brand_name" class="regular-text" maxlength="190" placeholder="نام برند (اختیاری)" /></td>
				</tr>
				<tr>
					<th scope="row"><label for="azin_pv_file">فایل CSV یا XLSX</label></th>
					<td>
						<input type="file" id="azin_pv_file" name="price_file" accept=".csv,.xlsx,.txt,text/csv,application/vnd.openxmlformats-officedocument.spreadsheetml.sheet" />
						<input type="text" name="source_name" class="regular-text" dir="ltr" placeholder="نام منبع (اختیاری)" />
						<p class="description">حداکثر ۵ مگابایت؛ حداکثر ۵۰۰۰ ردیف داده. CSV با جداکننده <code dir="ltr">, ; Tab |</code> و UTF-8/UTF-16؛ XLSX فقط اولین کاربرگ. فایل PDF خام رد می‌شود (<code dir="ltr">azin_pdf_import_unsupported</code>).</p>
					</td>
				</tr>
				<tr>
					<th scope="row"><label for="azin_pv_text">یا متن CSV (کپی از PDF)</label></th>
					<td><textarea id="azin_pv_text" name="text_payload" rows="5" class="large-text code" dir="ltr" placeholder="category_id,category_title,variant_id,title,size,spec,unit,price_light,price_heavy"></textarea><p class="description">اگر این کادر پر باشد، همان متن پردازش می‌شود و فایل نادیده گرفته می‌شود.</p></td>
				</tr>
				<tr>
					<th scope="row">انتشار</th>
					<td><label><input type="checkbox" name="publish" value="1" /> ایجاد و انتشار در یک مرحله (در غیر این صورت پیش‌نویس ذخیره می‌شود)</label></td>
				</tr>
			</table>
			<button type="submit" name="azin_action" value="preview" class="button">پیش‌نمایش (dry-run)</button>
			<button type="submit" name="azin_action" value="create" class="button button-primary">ایجاد نسخه</button>
		</form>

		<h3>نسخه‌های ثبت‌شده (<?php echo esc_html( (string) count( $versions ) ); ?>)</h3>
		<?php if ( empty( $versions ) ) : ?>
			<p>هنوز نسخه‌ای ثبت نشده است؛ کاتالوگ‌ها از فایل‌های همراه افزونه خوانده می‌شوند (<code dir="ltr">active_source=bundled</code>).</p>
		<?php else : ?>
			<div style="overflow-x:auto;max-width:100%">
				<table class="widefat striped" style="min-width:1200px">
					<thead>
						<tr>
							<th scope="col">شناسه</th>
							<th scope="col">برند</th>
							<th scope="col">نسخه</th>
							<th scope="col">لیست / تاریخ منبع</th>
							<th scope="col">اعتبار</th>
							<th scope="col">وضعیت</th>
							<th scope="col">منبع</th>
							<th scope="col">حجم</th>
							<th scope="col">ساخته / منتشر</th>
							<th scope="col">عملیات</th>
						</tr>
					</thead>
					<tbody>
						<?php foreach ( $versions as $v ) : ?>
							<?php
							$v_id     = (int) $v['id'];
							$v_status = (string) $v['status'];
							?>
							<tr>
								<td><?php echo esc_html( (string) $v_id ); ?></td>
								<td><code dir="ltr"><?php echo esc_html( (string) $v['brand_slug'] ); ?></code></td>
								<td><strong><?php echo esc_html( (string) $v['version'] ); ?></strong></td>
								<td>
									<?php echo '' !== (string) $v['list_no'] ? esc_html( (string) $v['list_no'] ) : '—'; ?>
									<?php if ( '' !== (string) $v['source_date'] ) : ?>
										<br /><span class="description"><?php echo esc_html( (string) $v['source_date'] ); ?></span>
									<?php endif; ?>
								</td>
								<td>
									<?php echo null !== $v['effective_from'] ? esc_html( (string) $v['effective_from'] ) : '—'; ?>
									<br /><span class="description">تا: <?php echo null !== $v['price_valid_until'] ? esc_html( (string) $v['price_valid_until'] ) : '—'; ?></span>
								</td>
								<td>
									<?php if ( self::STATUS_PUBLISHED === $v_status ) : ?>
										<strong style="color:#008a20"><?php echo esc_html( $status_labels[ $v_status ] ); ?></strong>
									<?php else : ?>
										<?php echo esc_html( isset( $status_labels[ $v_status ] ) ? $status_labels[ $v_status ] : $v_status ); ?>
									<?php endif; ?>
								</td>
								<td>
									<?php echo '' !== (string) $v['source_name'] ? esc_html( (string) $v['source_name'] ) : '—'; ?>
									<?php if ( '' !== (string) $v['source_sha256'] ) : ?>
										<br /><code dir="ltr" title="<?php echo esc_attr( (string) $v['source_sha256'] ); ?>">sha256:<?php echo esc_html( substr( (string) $v['source_sha256'], 0, 12 ) ); ?>…</code>
									<?php endif; ?>
									<?php if ( '' !== (string) $v['parent_version'] ) : ?>
										<br /><span class="description">والد: <?php echo esc_html( (string) $v['parent_version'] ); ?></span>
									<?php endif; ?>
								</td>
								<td>
									<?php echo esc_html( (string) (int) $v['summary']['rows'] ); ?> ردیف
									<br /><span class="description"><?php echo esc_html( (string) (int) $v['summary']['categories'] ); ?> دسته / <?php echo esc_html( (string) (int) $v['summary']['variants'] ); ?> واریانت</span>
									<?php if ( ! empty( $v['summary']['size_needs_review'] ) ) : ?>
										<br /><span style="color:#b32d2e">سایز نیازمند بازبینی: <?php echo esc_html( (string) (int) $v['summary']['size_needs_review'] ); ?></span>
									<?php endif; ?>
								</td>
								<td>
									<?php echo esc_html( (string) $v['created_at'] ); ?>
									<?php if ( ! empty( $v['published_at'] ) ) : ?>
										<br /><span class="description"><?php echo esc_html( (string) $v['published_at'] ); ?></span>
									<?php endif; ?>
								</td>
								<td>
									<?php
									$actions = array();
									if ( self::STATUS_PUBLISHED !== $v_status ) {
										$actions[] = 'publish';
									} else {
										$actions[] = 'rollback';
									}
									if ( self::STATUS_PUBLISHED !== $v_status ) {
										$actions[] = 'delete';
									}
									?>
									<a class="button button-small" style="margin:0 0 4px 4px" href="<?php echo esc_url( self::export_url( $v_id ) ); ?>">خروجی CSV (سایز/بازبینی)</a>
									<?php foreach ( $actions as $op ) : ?>
										<form method="post" action="<?php echo esc_url( $admin_post ); ?>" style="display:inline-block;margin:0 0 4px 4px">
											<input type="hidden" name="action" value="azin_price_version_action" />
											<input type="hidden" name="version_id" value="<?php echo esc_attr( (string) $v_id ); ?>" />
											<input type="hidden" name="op" value="<?php echo esc_attr( $op ); ?>" />
											<?php wp_nonce_field( 'azin_price_version_action_' . $v_id . '_' . $op, '_wpnonce', false ); ?>
											<?php if ( 'publish' === $op ) : ?>
												<button type="submit" class="button button-primary button-small" onclick="return confirm('این نسخه منتشر شود و جای نسخهٔ فعال فعلی را بگیرد؟')">انتشار</button>
											<?php elseif ( 'rollback' === $op ) : ?>
												<button type="submit" class="button button-small" onclick="return confirm('انتشار این نسخه لغو و کاتالوگ به فایل همراه افزونه برگردد؟')">بازگشت (rollback)</button>
											<?php else : ?>
												<button type="submit" class="button button-small" onclick="return confirm('این نسخهٔ پیش‌نویس/آرشیو برای همیشه حذف شود؟')">حذف</button>
											<?php endif; ?>
										</form>
									<?php endforeach; ?>
								</td>
							</tr>
						<?php endforeach; ?>
					</tbody>
				</table>
			</div>
		<?php endif; ?>
		<?php
	}
}
