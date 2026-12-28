<?php
/**
 * PHP size standardisation engine (V3 · T2.3d / V3-15).
 *
 * Backend counterpart of `app/lib/core/services/size_engine.dart` for CSV /
 * XLSX price-list import and export. The shared machine-readable reference is
 * `docs/catalog/size_reference.json`; a byte-identical copy is embedded at
 * `data/size_reference.json` and loaded from the plugin path at runtime.
 *
 * Semantics mirrored from the Dart engine:
 *  - inch / mm / cm equivalents are MATHEMATICAL conversions only
 *    (1 in = 25.4 mm, 1 cm = 10 mm); they are never a commercial pipe-standard
 *    or NPS equivalence;
 *  - DN, NPS and OD are not asserted: every reference row keeps them `unknown`
 *    (only an explicit printed designation such as `DN25` / `NPS 1` is echoed
 *    in the metadata, and even then no cross-standard equivalence is claimed);
 *  - no fuzzy matching: similar numbers never imply technical equivalence;
 *  - a size is only auto-mapped to an official reference row inside the same
 *    brand + category group, and only on an exact raw or exact normalised
 *    match. Unit conversions, near-nominal hints and range coverage are
 *    reported as needs-confirmation hints and are never auto-mapped;
 *  - ambiguous input is never resolved silently; out-of-catalog sizes keep the
 *    raw text and are flagged for review as custom sizes.
 *
 * PHP-side import safety rules that are deliberately stricter than the Dart
 * query matcher:
 *  - qualifiers (`(3b)`, `(طول توپیچ 25mm)`, `(طرح B)`) and orientations
 *    (`توپیچ`/`روپیچ`) must match symmetrically for non-exact-raw tiers, so an
 *    unqualified/plain size is never auto-mapped to a qualified/oriented
 *    official variant;
 *  - branch counts only match an exact raw row (no branch-qualifier search).
 *
 * @package Azin_Proforma
 */

defined( 'ABSPATH' ) || exit;

/**
 * Size parser, reference lookup and import review metadata.
 */
class Azin_Size {

	const ENGINE_VERSION = 'php-size-1';

	const REFERENCE_FILE   = 'size_reference.json';
	const REFERENCE_SOURCE = 'data/size_reference.json';

	const MM_PER_INCH = 25.4;
	const MM_PER_CM   = 10.0;

	const NEAR_NOMINAL_TOLERANCE_MM = 0.5;

	const UNKNOWN_STANDARD = 'unknown';
	const STANDARD_REFERENCE_NOTE = 'not stated in the extracted catalog; DN/NPS/OD need source-PDF confirmation';

	const MAX_CANDIDATE_COMBINATIONS = 1024;
	const MAX_CANDIDATES_SHOWN        = 8;

	/** Parse/reference flags that force a review even for an official row. */
	const REVIEW_FLAGS = array(
		'ambiguous_unit',
		'raw_missing_inch_mark_pdf_confirms',
		'length_dimension_suspected',
		'thread_designation',
		'unparsed_size',
		'category_label_conflict_category_says_mm_but_values_are_nominal_inch',
		'dn_designation',
		'non_dimensional_value',
	);

	/** Review statuses used in `size_info.review_status`. */
	const REVIEW_STATUSES = array(
		'matched',
		'matched_needs_review',
		'needs_confirmation',
		'ambiguous',
		'out_of_catalog',
		'non_dimensional',
		'unparsed',
	);

	/**
	 * Loaded reference (or null before the first call).
	 *
	 * @var array<string,mixed>|null
	 */
	protected static $reference = null;

	/**
	 * Parsed reference cache: brand => category => group.
	 *
	 * @var array<string,array<string,array<string,mixed>>>
	 */
	protected static $group_cache = array();

	/**
	 * Brand aliases (same table as the Dart engine).
	 *
	 * @var array<string,string>
	 */
	protected static $brand_aliases = array(
		'azin'           => 'azin',
		'آذین'           => 'azin',
		'آذین لوله'      => 'azin',
		'azin-pipe'      => 'azin',
		'iran-ettehad'   => 'iran-ettehad',
		'iran_ettehad'   => 'iran-ettehad',
		'iran-etihad'    => 'iran-ettehad',
		'iran ettehad'   => 'iran-ettehad',
		'ایران اتصال'    => 'iran-ettehad',
		'ایران‌اتصال'    => 'iran-ettehad',
		'newpipe'        => 'newpipe',
		'نیوپایپ'        => 'newpipe',
		'نیو پایپ'       => 'newpipe',
	);

	/** @var array<string,string> */
	protected static $brand_names = array(
		'azin'         => 'آذین لوله',
		'iran-ettehad' => 'ایران اتصال',
		'newpipe'      => 'نیوپایپ',
	);

	/** @var array<string,string> */
	protected static $unit_words = array(
		'in'        => 'inch',
		'inch'      => 'inch',
		'اینچ'      => 'inch',
		'mm'        => 'mm',
		'میلیمتر'   => 'mm',
		'میل'       => 'mm',
		'cm'        => 'cm',
		'سانتیمتر'  => 'cm',
		'سانت'      => 'cm',
		'سانتی'     => 'cm',
	);

	/** @var array<string,string> */
	protected static $orientation_words = array(
		'male'     => 'male_thread',
		'توپیچ'    => 'male_thread',
		'female'   => 'female_thread',
		'روپیچ'    => 'female_thread',
		'elbow'    => 'elbow',
		'زانویی'   => 'elbow',
		'straight' => 'straight',
		'مستقیم'   => 'straight',
	);

	/** @var array<string,int> */
	protected static $cardinal_words = array(
		'یک'     => 1,
		'یکم'    => 1,
		'دو'     => 2,
		'سه'     => 3,
		'چهار'   => 4,
		'پنج'    => 5,
		'شش'     => 6,
		'هفت'    => 7,
		'هشت'    => 8,
		'نه'     => 9,
		'ده'     => 10,
		'یازده'  => 11,
		'دوازده' => 12,
		'سیزده'  => 13,
		'چهارده' => 14,
		'پانزده' => 15,
		'شانزده' => 16,
		'هفده'   => 17,
		'هجده'   => 18,
		'نوزده'  => 19,
		'بیست'   => 20,
		'سی'     => 30,
		'چهل'    => 40,
		'پنجاه'  => 50,
		'شصت'    => 60,
		'هفتاد'  => 70,
		'هشتاد'  => 80,
		'نود'    => 90,
		'صد'     => 100,
		'یکصد'   => 100,
		'دویست'  => 200,
		'سیصد'   => 300,
		'چهارصد' => 400,
		'پانصد'  => 500,
		'ششصد'   => 600,
		'هفتصد'  => 700,
		'هشتصد'  => 800,
		'نهصد'   => 900,
	);

	/** @var array<string,float> */
	protected static $fraction_words = array(
		'نیم'    => 0.5,
		'ربع'    => 0.25,
		'دوم'    => 0.5,
		'سوم'    => 0.3333333333333333,
		'چهارم'  => 0.25,
		'پنجم'   => 0.2,
		'ششم'    => 0.16666666666666666,
		'هفتم'   => 0.14285714285714285,
		'هشتم'   => 0.125,
		'نهم'    => 0.1111111111111111,
		'دهم'    => 0.1,
	);

	/* ---------------------------------------------------------------------
	 * Public reference helpers
	 * ------------------------------------------------------------------ */

	/**
	 * Absolute path of the embedded reference snapshot.
	 *
	 * @return string
	 */
	public static function reference_path() {
		if ( defined( 'AZIN_PROFORMA_DIR' ) ) {
			return rtrim( (string) AZIN_PROFORMA_DIR, '/\\' ) . '/data/' . self::REFERENCE_FILE;
		}
		return dirname( __DIR__ ) . '/data/' . self::REFERENCE_FILE;
	}

	/**
	 * Canonical brand id (`azin`, `iran-ettehad`, `newpipe`) or null.
	 *
	 * @param mixed $input Raw brand slug/name.
	 * @return string|null
	 */
	public static function canonical_brand_id( $input ) {
		if ( ! is_scalar( $input ) ) {
			return null;
		}
		$raw = trim( (string) $input );
		if ( '' === $raw ) {
			return null;
		}
		$key = strtolower( str_replace( '_', '-', $raw ) );
		if ( isset( self::$brand_aliases[ $key ] ) ) {
			return self::$brand_aliases[ $key ];
		}
		if ( isset( self::$brand_aliases[ $raw ] ) ) {
			return self::$brand_aliases[ $raw ];
		}
		if ( in_array( $key, array( 'azin', 'iran-ettehad', 'newpipe' ), true ) ) {
			return $key;
		}
		return null;
	}

	/**
	 * Load the embedded shared reference (cached for the request).
	 *
	 * @return array<string,mixed>
	 */
	public static function load_reference() {
		if ( null !== self::$reference ) {
			return self::$reference;
		}
		$out = array(
			'available'       => false,
			'schema'          => '',
			'generated_at'    => '',
			'source'          => self::REFERENCE_SOURCE,
			'variants'        => 0,
			'counts'          => array(),
			'stats'           => array(),
			'conflicts'       => array(),
			'notice'          => '',
			'source_of_truth' => array(),
			'groups'          => array(),
			'brands'          => array(),
		);
		$path = self::reference_path();
		if ( is_readable( $path ) ) {
			$raw  = file_get_contents( $path ); // phpcs:ignore WordPress.WP.AlternativeFunctions.file_get_contents_file_get_contents
			$data = is_string( $raw ) ? json_decode( $raw, true ) : null;
			if ( is_array( $data ) && isset( $data['references'] ) && is_array( $data['references'] ) ) {
				$out['available']       = true;
				$out['schema']          = isset( $data['schema'] ) ? (string) $data['schema'] : '';
				$out['generated_at']    = isset( $data['generated_at'] ) ? (string) $data['generated_at'] : '';
				$out['variants']        = count( $data['references'] );
				$out['counts']          = isset( $data['counts'] ) && is_array( $data['counts'] ) ? $data['counts'] : array();
				$out['stats']           = isset( $data['stats'] ) && is_array( $data['stats'] ) ? $data['stats'] : array();
				$out['conflicts']       = isset( $data['conflicts'] ) && is_array( $data['conflicts'] ) ? $data['conflicts'] : array();
				$out['notice']          = isset( $data['notice'] ) ? (string) $data['notice'] : '';
				$out['source_of_truth'] = isset( $data['source_of_truth'] ) && is_array( $data['source_of_truth'] ) ? $data['source_of_truth'] : array();
				foreach ( $data['references'] as $row ) {
					if ( ! is_array( $row ) || ! isset( $row['brand_id'], $row['category_id'], $row['raw_size'] ) ) {
						continue;
					}
					$brand    = (string) $row['brand_id'];
					$category = (string) $row['category_id'];
					$out['groups'][ $brand ][ $category ][] = $row;
					$out['brands'][ $brand ][ $category ]    = true;
				}
			}
		}
		self::$reference = $out;
		return self::$reference;
	}

	/**
	 * Public metadata of the embedded reference (no row payload).
	 *
	 * @return array<string,mixed>
	 */
	public static function reference_meta() {
		$ref = self::load_reference();
		return array(
			'engine'          => self::ENGINE_VERSION,
			'available'       => ! empty( $ref['available'] ),
			'schema'          => isset( $ref['schema'] ) ? (string) $ref['schema'] : '',
			'generated_at'    => isset( $ref['generated_at'] ) ? (string) $ref['generated_at'] : '',
			'variants'        => isset( $ref['variants'] ) ? (int) $ref['variants'] : 0,
			'counts'          => isset( $ref['counts'] ) && is_array( $ref['counts'] ) ? $ref['counts'] : array(),
			'brands'          => isset( $ref['brands'] ) && is_array( $ref['brands'] ) ? array_keys( $ref['brands'] ) : array(),
			'source'          => self::REFERENCE_SOURCE,
			'notice'          => isset( $ref['notice'] ) ? (string) $ref['notice'] : '',
			'source_of_truth' => isset( $ref['source_of_truth'] ) && is_array( $ref['source_of_truth'] ) ? $ref['source_of_truth'] : array(),
		);
	}

	/**
	 * Clear in-request caches (used by tests and reference rebuilds).
	 *
	 * @return void
	 */
	public static function reset_cache() {
		self::$reference   = null;
		self::$group_cache = array();
	}

	/* ---------------------------------------------------------------------
	 * Small pure helpers
	 * ------------------------------------------------------------------ */

	/**
	 * Lowercase helper with an ASCII fallback.
	 *
	 * @param string $value Value.
	 * @return string
	 */
	protected static function lower( $value ) {
		return function_exists( 'mb_strtolower' ) ? mb_strtolower( (string) $value, 'UTF-8' ) : strtolower( (string) $value );
	}

	/**
	 * Uppercase helper with an ASCII fallback.
	 *
	 * @param string $value Value.
	 * @return string
	 */
	protected static function upper( $value ) {
		return function_exists( 'mb_strtoupper' ) ? mb_strtoupper( (string) $value, 'UTF-8' ) : strtoupper( (string) $value );
	}

	/**
	 * Format a number for keys/display: max 4 decimals, trailing zeros stripped.
	 *
	 * @param float $value    Number.
	 * @param int   $decimals Decimals.
	 * @return string
	 */
	public static function format_number( $value, $decimals = 4 ) {
		$value = (float) $value;
		if ( ! is_finite( $value ) ) {
			return (string) $value;
		}
		$text = number_format( $value, (int) $decimals, '.', '' );
		if ( false !== strpos( $text, '.' ) ) {
			$text = rtrim( $text, '0' );
			$text = rtrim( $text, '.' );
		}
		if ( '-0' === $text ) {
			$text = '0';
		}
		return $text;
	}

	/**
	 * Millimetres per unit for mathematical conversions only.
	 *
	 * @param string $unit `inch|mm|cm|unknown`.
	 * @return float|null
	 */
	protected static function unit_factor( $unit ) {
		if ( 'inch' === $unit ) {
			return self::MM_PER_INCH;
		}
		if ( 'mm' === $unit ) {
			return 1.0;
		}
		if ( 'cm' === $unit ) {
			return self::MM_PER_CM;
		}
		return null;
	}

	/**
	 * Parser-confidence label (not a commercial/standard confidence).
	 *
	 * @param float $confidence 0..1.
	 * @return string
	 */
	public static function confidence_label( $confidence ) {
		$confidence = (float) $confidence;
		if ( $confidence >= 0.8 ) {
			return 'high';
		}
		if ( $confidence >= 0.6 ) {
			return 'medium';
		}
		return 'low';
	}

	/**
	 * Key text for non-dimensional values: trim + whitespace to `_`.
	 *
	 * @param string $input Text.
	 * @return string
	 */
	protected static function key_text( $input ) {
		$input = trim( (string) $input );
		return (string) preg_replace( '/\s+/u', '_', $input );
	}

	/**
	 * Normalise size text for parsing/matching. The original input is always
	 * kept verbatim by the caller.
	 *
	 * @param mixed $input Raw text.
	 * @return string
	 */
	public static function normalize_text( $input ) {
		$s = is_scalar( $input ) ? (string) $input : '';
		$s = strtr(
			$s,
			array(
				'۰' => '0',
				'۱' => '1',
				'۲' => '2',
				'۳' => '3',
				'۴' => '4',
				'۵' => '5',
				'۶' => '6',
				'۷' => '7',
				'۸' => '8',
				'۹' => '9',
				'٠' => '0',
				'١' => '1',
				'٢' => '2',
				'٣' => '3',
				'٤' => '4',
				'٥' => '5',
				'٦' => '6',
				'٧' => '7',
				'٨' => '8',
				'٩' => '9',
			)
		);
		$s = strtr(
			$s,
			array(
				'ي'          => 'ی',
				'ى'          => 'ی',
				'ك'          => 'ک',
				'ۀ'          => 'ه',
				'ة'          => 'ه',
				'أ'          => 'ا',
				'إ'          => 'ا',
				'ؤ'          => 'و',
				'ئ'          => 'ی',
				"\u{200C}"   => ' ',
				"\u{200D}"   => ' ',
				"\u{200E}"   => '',
				"\u{200F}"   => '',
				"\u{200B}"   => '',
				"\u{00A0}"   => ' ',
			)
		);
		$s = preg_replace( '/[\x{064B}-\x{065F}\x{0670}]+/u', '', $s );
		$s = (string) $s;
		$s = strtr(
			$s,
			array(
				'٫'   => '.',
				'،'   => ' ',
				'″'   => '"',
				'”'   => '"',
				'“'   => '"',
				'′′'  => '"',
				"''"  => '"',
				'’'   => '',
				'‘'   => '',
				'×'   => '*',
				'✕'   => '*',
				'✖'   => '*',
				'⨯'   => '*',
				'∗'   => '*',
				'–'   => '-',
				'—'   => '-',
				'−'   => '-',
			)
		);
		$s = self::lower( $s );
		// Thousands separators inside numbers: 1,000 -> 1000.
		$s = preg_replace( '/(\d),(\d{3})(?!\d)/', '$1$2', $s );
		$s = preg_replace( '/[\s\x{00A0}\x{2000}-\x{200B}]+/u', ' ', (string) $s );
		return trim( (string) $s );
	}

	/**
	 * Whether a token is a Persian number word.
	 *
	 * @param string $token Token.
	 * @return bool
	 */
	protected static function is_number_word( $token ) {
		return isset( self::$cardinal_words[ $token ] ) || isset( self::$fraction_words[ $token ] );
	}

	/**
	 * Whether a token is a ones cardinal word (1..9).
	 *
	 * @param string $token Token.
	 * @return bool
	 */
	protected static function is_ones_word( $token ) {
		return isset( self::$cardinal_words[ $token ] ) && self::$cardinal_words[ $token ] >= 1 && self::$cardinal_words[ $token ] <= 9;
	}

	/**
	 * Greedy Persian number-word reader: یک، دو، نیم، یک و نیم، سه چهارم، …
	 *
	 * @param array<int,string> $tokens Tokens.
	 * @param int               $start  Start index.
	 * @return array{value:float,next:int}|null
	 */
	protected static function consume_number_phrase( $tokens, $start ) {
		$count = count( $tokens );
		if ( $start >= $count || ! self::is_number_word( $tokens[ $start ] ) ) {
			return null;
		}
		$first = $tokens[ $start ];
		if ( isset( self::$fraction_words[ $first ] ) && ! isset( self::$cardinal_words[ $first ] ) ) {
			return array( 'value' => (float) self::$fraction_words[ $first ], 'next' => $start + 1 );
		}
		if ( self::is_ones_word( $first ) && $start + 1 < $count && isset( self::$fraction_words[ $tokens[ $start + 1 ] ] ) ) {
			return array(
				'value' => (float) self::$cardinal_words[ $first ] * (float) self::$fraction_words[ $tokens[ $start + 1 ] ],
				'next'  => $start + 2,
			);
		}
		if ( ! isset( self::$cardinal_words[ $first ] ) ) {
			return null;
		}
		$total        = (float) self::$cardinal_words[ $first ];
		$i            = $start + 1;
		$fraction     = 0.0;
		$has_fraction = false;
		while ( $i < $count ) {
			$token = $tokens[ $i ];
			if ( 'و' === $token ) {
				if ( $i + 1 >= $count ) {
					break;
				}
				$next = $tokens[ $i + 1 ];
				if ( isset( self::$fraction_words[ $next ] ) && ! isset( self::$cardinal_words[ $next ] ) ) {
					$fraction     = (float) self::$fraction_words[ $next ];
					$has_fraction = true;
					$i           += 2;
					break;
				}
				if ( self::is_ones_word( $next ) && $i + 2 < $count && isset( self::$fraction_words[ $tokens[ $i + 2 ] ] ) ) {
					$fraction     = (float) self::$cardinal_words[ $next ] * (float) self::$fraction_words[ $tokens[ $i + 2 ] ];
					$has_fraction = true;
					$i           += 3;
					break;
				}
				if ( isset( self::$cardinal_words[ $next ] ) ) {
					$total += (float) self::$cardinal_words[ $next ];
					$i     += 2;
					continue;
				}
				break;
			}
			if ( isset( self::$fraction_words[ $token ] ) ) {
				$fraction     = (float) self::$fraction_words[ $token ];
				$has_fraction = true;
				$i           += 1;
				break;
			}
			break;
		}
		return array(
			'value' => $total + ( $has_fraction ? $fraction : 0.0 ),
			'next'  => $i,
		);
	}

	/**
	 * Replace Persian number-word phrases with decimal numbers.
	 *
	 * @param string $input Text.
	 * @return string
	 */
	protected static function replace_number_words( $input ) {
		$tokens = preg_split( '/\s+/u', trim( (string) $input ) );
		$tokens = is_array( $tokens ) ? array_values( array_filter( $tokens, static function ( $t ) {
			return '' !== $t;
		} ) ) : array();
		$out = array();
		$i   = 0;
		$n   = count( $tokens );
		while ( $i < $n ) {
			$phrase = self::consume_number_phrase( $tokens, $i );
			if ( null !== $phrase && $phrase['next'] > $i ) {
				$out[] = self::format_number( $phrase['value'] );
				$i     = $phrase['next'];
			} else {
				$out[] = $tokens[ $i ];
				$i++;
			}
		}
		return implode( ' ', $out );
	}

	/**
	 * Convert separators/unit words/conjunctions into canonical scan tokens.
	 *
	 * @param string $input Working text.
	 * @return string
	 */
	protected static function preprocess_size_text( $input ) {
		$s = ' ' . trim( (string) $input ) . ' ';
		$s = preg_replace_callback(
			'/(\d+)\s+و\s+(\d+)\s*\/\s*(\d+)/u',
			static function ( $m ) {
				$den = (int) $m[3];
				$val = (int) $m[1] + ( $den > 0 ? (int) $m[2] / $den : 0 );
				return ' ' . self::format_number( $val ) . ' ';
			},
			$s
		);
		$s = str_replace( array( ' میلی متر ', ' سانتی متر ' ), array( ' mm ', ' cm ' ), (string) $s );
		$s = str_replace( array( ' در ', ' به ' ), ' * ', (string) $s );
		$s = str_replace( array( ' تا ', ' الی ' ), ' .. ', (string) $s );
		$s = preg_replace( '/([0-9\/."])\s*x\s*(?=[0-9".])/', '$1 * ', (string) $s );
		$s = preg_replace_callback(
			'/([0-9]+(?:\.[0-9]+)?)\s*-\s*([0-9]+(?:\.[0-9]+)?)/',
			static function ( $m ) {
				return $m[1] . ' .. ' . $m[2];
			},
			(string) $s
		);
		$s = preg_replace_callback(
			'/\b(\d+)\s*b\b/',
			static function ( $m ) {
				return ' branch' . $m[1] . ' ';
			},
			(string) $s
		);
		$s = preg_replace_callback(
			'/\bm(\d+)\b/',
			static function ( $m ) {
				return ' threadm' . $m[1] . ' ';
			},
			(string) $s
		);
		$s = preg_replace( '/\s+/u', ' ', (string) $s );
		return trim( (string) $s );
	}

	/**
	 * Unit inferred from parenthetical qualifier text.
	 *
	 * @param string $text Text.
	 * @return string
	 */
	protected static function unit_from_qualifier_text( $text ) {
		$t = self::lower( trim( (string) $text ) );
		if ( in_array( $t, array( 'mm', 'میلی‌متر', 'میلیمتر', 'میلی متر', 'میل' ), true ) ) {
			return 'mm';
		}
		if ( in_array( $t, array( 'cm', 'سانتی‌متر', 'سانتیمتر', 'سانتی متر', 'سانت' ), true ) ) {
			return 'cm';
		}
		if ( in_array( $t, array( 'in', 'inch', '"', 'اینچ' ), true ) ) {
			return 'inch';
		}
		return 'unknown';
	}

	/**
	 * Extract parenthetical qualifiers (branch count, length, series, text).
	 *
	 * @param string $normalised Normalised text.
	 * @return array<int,array<string,mixed>>
	 */
	protected static function extract_parentheticals( $normalised ) {
		$qualifiers = array();
		if ( ! preg_match_all( '/\(([^()]*)\)/u', (string) $normalised, $matches ) ) {
			return $qualifiers;
		}
		foreach ( $matches[1] as $content ) {
			$content = trim( (string) $content );
			if ( '' === $content ) {
				continue;
			}
			if ( preg_match( '/^(\d+)\s*b$/u', $content, $m ) ) {
				$qualifiers[] = array( 'type' => 'branchCount', 'raw' => $content, 'value' => (float) $m[1], 'unit' => 'unknown' );
				continue;
			}
			if ( false !== strpos( $content, 'طول' ) ) {
				if ( preg_match( '/(\d+(?:\.\d+)?)\s*(mm|cm|in|inch|"|اینچ|میلی\s*متر|سانتی\s*متر|سانت|میل)/u', $content, $m ) ) {
					$qualifiers[] = array(
						'type'  => 'length',
						'raw'   => $content,
						'value' => (float) $m[1],
						'unit'  => self::unit_from_qualifier_text( $m[2] ),
						'label' => 'طول توپیچ',
					);
				} else {
					$qualifiers[] = array( 'type' => 'length', 'raw' => $content, 'value' => null, 'unit' => 'unknown', 'label' => 'طول توپیچ' );
				}
				continue;
			}
			if ( 0 === strpos( $content, 'طرح' ) ) {
				$label        = trim( (string) preg_replace( '/^طرح\s*/u', '', $content ) );
				$qualifiers[] = array(
					'type'  => 'series',
					'raw'   => $content,
					'value' => null,
					'unit'  => 'unknown',
					'label' => self::upper( $label ),
				);
				continue;
			}
			$qualifiers[] = array( 'type' => 'text', 'raw' => $content, 'value' => null, 'unit' => 'unknown' );
		}
		return $qualifiers;
	}

	/**
	 * Scan a preprocessed string into number/unit/separator tokens.
	 *
	 * @param string $working Working text.
	 * @return array<int,array<string,mixed>>
	 */
	protected static function scan_tokens( $working ) {
		$out = array();
		if ( ! preg_match_all( '/(\d+\s+\d+\s*\/\s*\d+|\d+\s*\/\s*\d+|\d+\.\d+|\.\d+|\d+)|(\*|\.\.)|(")|([a-z]+[a-z0-9]*)|([^\s]+)/u', (string) $working, $matches, PREG_SET_ORDER ) ) {
			return $out;
		}
		foreach ( $matches as $m ) {
			$number_text = isset( $m[1] ) ? (string) $m[1] : '';
			if ( '' !== $number_text ) {
				$compact = trim( (string) preg_replace( '/\s+/u', ' ', $number_text ) );
				$value   = null;
				$source  = '';
				$frac    = false;
				$raw_num = '';
				if ( false !== strpos( $compact, ' ' ) ) {
					if ( preg_match( '/^(\d+)\s+(\d+)\s*\/\s*(\d+)$/', $compact, $mm ) && (int) $mm[3] !== 0 ) {
						$value   = (int) $mm[1] + (int) $mm[2] / (int) $mm[3];
						$source  = 'mixedNumber';
						$frac    = true;
						$raw_num = str_replace( ' ', '', $compact );
					}
				} elseif ( false !== strpos( $compact, '/' ) ) {
					if ( preg_match( '/^(\d+)\s*\/\s*(\d+)$/', $compact, $mm ) && (int) $mm[2] !== 0 ) {
						$value   = (int) $mm[1] / (int) $mm[2];
						$source  = 'fraction';
						$frac    = true;
						$raw_num = $mm[1] . '/' . $mm[2];
					}
				} elseif ( false !== strpos( $compact, '.' ) ) {
					if ( is_numeric( $compact ) ) {
						$value   = (float) $compact;
						$source  = 'decimal';
						$frac    = true;
						$raw_num = $compact;
					}
				} elseif ( is_numeric( $compact ) ) {
					$value   = (float) $compact;
					$source  = 'integer';
					$frac    = false;
					$raw_num = $compact;
				}
				if ( null !== $value ) {
					$out[] = array(
						'kind'          => 'number',
						'text'          => $compact,
						'value'         => (float) $value,
						'raw_number'    => $raw_num,
						'fraction_like' => $frac,
						'source_kind'   => $source,
						'unit'          => 'unknown',
					);
				}
				continue;
			}
			$separator = isset( $m[2] ) ? (string) $m[2] : '';
			if ( '*' === $separator ) {
				$out[] = array( 'kind' => 'multiplier', 'text' => '*', 'unit' => 'unknown' );
				continue;
			}
			if ( '..' === $separator ) {
				$out[] = array( 'kind' => 'range_mark', 'text' => '..', 'unit' => 'unknown' );
				continue;
			}
			if ( isset( $m[3] ) && '' !== (string) $m[3] ) {
				$out[] = array( 'kind' => 'unit', 'text' => '"', 'unit' => 'inch' );
				continue;
			}
			$word = isset( $m[4] ) && '' !== (string) $m[4] ? (string) $m[4] : ( isset( $m[5] ) ? (string) $m[5] : '' );
			$word = trim( $word );
			if ( '' === $word ) {
				continue;
			}
			if ( isset( self::$unit_words[ $word ] ) ) {
				$out[] = array( 'kind' => 'unit', 'text' => $word, 'unit' => self::$unit_words[ $word ] );
				continue;
			}
			if ( isset( self::$orientation_words[ $word ] ) ) {
				$out[] = array( 'kind' => 'orientation', 'text' => $word, 'orientation' => self::$orientation_words[ $word ], 'unit' => 'unknown' );
				continue;
			}
			if ( 0 === strpos( $word, 'threadm' ) ) {
				$digits = substr( $word, strlen( 'threadm' ) );
				if ( preg_match( '/^\d+$/', $digits ) ) {
					$out[] = array(
						'kind'        => 'thread',
						'text'        => $word,
						'value'       => (float) $digits,
						'source_kind' => 'thread',
						'thread_spec' => 'M' . $digits,
						'unit'        => 'unknown',
					);
					continue;
				}
			}
			if ( 0 === strpos( $word, 'branch' ) ) {
				$digits = substr( $word, strlen( 'branch' ) );
				if ( preg_match( '/^\d+$/', $digits ) ) {
					$out[] = array(
						'kind'  => 'branch',
						'text'  => $word,
						'value' => (float) $digits,
						'branch'=> (float) $digits,
						'unit'  => 'unknown',
					);
					continue;
				}
			}
			$out[] = array( 'kind' => 'word', 'text' => $word, 'unit' => 'unknown' );
		}
		return $out;
	}

	/**
	 * Parse a simple number text (integer, decimal, fraction, mixed number).
	 *
	 * @param string $text Number text (already digit-normalised).
	 * @return float|null
	 */
	protected static function number_text_value( $text ) {
		$text = trim( (string) preg_replace( '/\s+/u', ' ', (string) $text ) );
		if ( false !== strpos( $text, ' ' ) ) {
			if ( preg_match( '/^(\d+)\s+(\d+)\s*\/\s*(\d+)$/', $text, $m ) && (int) $m[3] !== 0 ) {
				return (int) $m[1] + (int) $m[2] / (int) $m[3];
			}
			return null;
		}
		if ( false !== strpos( $text, '/' ) ) {
			if ( preg_match( '/^(\d+)\s*\/\s*(\d+)$/', $text, $m ) && (int) $m[2] !== 0 ) {
				return (int) $m[1] / (int) $m[2];
			}
			return null;
		}
		return is_numeric( $text ) ? (float) $text : null;
	}

	/**
	 * Default standard metadata (everything is `unknown`; no equivalence claim).
	 *
	 * @param string $dn  DN designation as printed, or `unknown`.
	 * @param string $nps NPS designation as printed, or `unknown`.
	 * @return array<string,string>
	 */
	protected static function default_standard( $dn = self::UNKNOWN_STANDARD, $nps = self::UNKNOWN_STANDARD ) {
		return array(
			'dn'                => '' !== $dn ? $dn : self::UNKNOWN_STANDARD,
			'nps'               => '' !== $nps ? $nps : self::UNKNOWN_STANDARD,
			'od'                => self::UNKNOWN_STANDARD,
			'reference'         => self::STANDARD_REFERENCE_NOTE,
			'equivalence_claim' => 'none',
		);
	}

	/**
	 * Whether a draft is the special `2/5` decimal-slash form.
	 *
	 * @param array<string,mixed> $draft Draft.
	 * @return bool
	 */
	protected static function is_two_fifth( $draft ) {
		return 'fraction' === $draft['source_kind'] && '2/5' === $draft['raw_number'];
	}

	/**
	 * Two plausible bare-integer readings (10–24, no brand context).
	 *
	 * @param float $value Bare integer value.
	 * @return array<int,array<string,mixed>>
	 */
	protected static function mid_integer_options( $value ) {
		if ( 10 == $value || 12 == $value || 15 == $value ) {
			return array(
				array( 'value' => $value, 'unit' => 'inch', 'confidence' => 0.50, 'kind_hint' => null, 'reason' => $value . ' read as nominal inch (short bare value; Iran Ettehad list uses bare inch sizes)' ),
				array( 'value' => $value, 'unit' => 'mm', 'confidence' => 0.45, 'kind_hint' => null, 'reason' => $value . ' read as millimetres (alternative bare-number reading)' ),
			);
		}
		if ( 16 == $value || 20 == $value ) {
			return array(
				array( 'value' => $value, 'unit' => 'mm', 'confidence' => 0.55, 'kind_hint' => null, 'reason' => $value . ' read as millimetres (Azin/Newpipe polymer size)' ),
				array( 'value' => $value, 'unit' => 'inch', 'confidence' => 0.50, 'kind_hint' => null, 'reason' => $value . ' read as nominal inch (Iran Ettehad bare-inch alternative)' ),
			);
		}
		return array(
			array( 'value' => $value, 'unit' => 'mm', 'confidence' => 0.50, 'kind_hint' => null, 'reason' => $value . ' read as millimetres (alternative bare-number reading)' ),
			array( 'value' => $value, 'unit' => 'inch', 'confidence' => 0.48, 'kind_hint' => null, 'reason' => $value . ' read as nominal inch (alternative bare-number reading)' ),
		);
	}

	/**
	 * Infer unit options per draft (port of the Dart `_inferUnitOptions`).
	 *
	 * @param array<int,array<string,mixed>> $drafts Drafts.
	 * @param string|null                    $brand  Canonical brand id or null.
	 * @param array<string,bool>             $flags  Flag set (modified).
	 * @return array<int,array<int,array<string,mixed>>>
	 */
	protected static function infer_unit_options( $drafts, $brand, &$flags ) {
		$options = array();
		$normal  = array_values(
			array_filter(
				$drafts,
				static function ( $d ) {
					return empty( $d['is_thread'] );
				}
			)
		);
		$ints = array();
		foreach ( $normal as $d ) {
			if ( empty( $d['fraction_like'] ) ) {
				$ints[] = (float) $d['value'];
			}
		}
		$any_explicit_inch  = false;
		$any_explicit_mm    = false;
		$any_explicit_cm    = false;
		$any_fraction_like  = false;
		foreach ( $normal as $d ) {
			if ( 'inch' === $d['explicit_unit'] ) {
				$any_explicit_inch = true;
			} elseif ( 'mm' === $d['explicit_unit'] ) {
				$any_explicit_mm = true;
			} elseif ( 'cm' === $d['explicit_unit'] ) {
				$any_explicit_cm = true;
			}
			if ( ! empty( $d['fraction_like'] ) ) {
				$any_fraction_like = true;
			}
		}
		$any_explicit_metric = $any_explicit_mm || $any_explicit_cm;
		$all_bare            = true;
		foreach ( $normal as $d ) {
			if ( 'unknown' !== $d['explicit_unit'] ) {
				$all_bare = false;
				break;
			}
		}
		$any_big    = false;
		$any_mid    = false;
		$any_small  = false;
		foreach ( $ints as $v ) {
			if ( $v >= 25 ) {
				$any_big = true;
			}
			if ( $v >= 10 && $v < 25 ) {
				$any_mid = true;
			}
			if ( $v <= 9 ) {
				$any_small = true;
			}
		}
		$has_range = false;
		foreach ( $drafts as $d ) {
			if ( 1 === (int) $d['range_index'] ) {
				$has_range = true;
				break;
			}
		}
		$small_large_pattern = $all_bare && ! $has_range && count( $ints ) >= 2;
		if ( $small_large_pattern ) {
			$has_ge16 = false;
			$has_le9  = false;
			foreach ( $ints as $v ) {
				if ( $v >= 16 ) {
					$has_ge16 = true;
				}
				if ( $v <= 9 ) {
					$has_le9 = true;
				}
			}
			$small_large_pattern = $has_ge16 && $has_le9;
		}

		foreach ( $drafts as $draft ) {
			if ( ! empty( $draft['is_thread'] ) ) {
				$options[] = array(
					array(
						'value'      => (float) $draft['value'],
						'unit'       => 'unknown',
						'confidence' => 0.99,
						'kind_hint'  => 'thread',
						'reason'     => ( null !== $draft['thread_spec'] ? $draft['thread_spec'] : 'M' . self::format_number( $draft['value'] ) ) . ' is a metric thread designation, not a pipe bore',
					),
				);
				continue;
			}
			if ( 'unknown' !== $draft['explicit_unit'] ) {
				$options[] = array(
					array(
						'value'      => (float) $draft['value'],
						'unit'       => $draft['explicit_unit'],
						'confidence' => 0.99,
						'kind_hint'  => null,
						'reason'     => $draft['text'] . ' has an explicit ' . $draft['explicit_unit'] . ' marker',
					),
				);
				continue;
			}
			if ( self::is_two_fifth( $draft ) ) {
				$flags['decimal_slash_2_5'] = true;
				if ( 'iran-ettehad' === $brand ) {
					$options[] = array(
						array(
							'value'      => 2.5,
							'unit'       => 'inch',
							'confidence' => 0.92,
							'kind_hint'  => 'nominal_inch',
							'reason'     => '2/5 is the decimal-slash form of 2.5 in the Iran Ettehad price list (sequence 2, 2/5, 3 … 10 with 5"/6"/8" rows)',
						),
					);
				} else {
					$flags['two_fifth_ambiguous'] = true;
					$options[]                    = array(
						array(
							'value'      => 2.5,
							'unit'       => 'inch',
							'confidence' => 0.55,
							'kind_hint'  => 'nominal_inch',
							'reason'     => '2/5 read as 2.5 inch (decimal-slash convention used by Iran Ettehad lists)',
						),
						array(
							'value'      => 0.4,
							'unit'       => 'inch',
							'confidence' => 0.30,
							'kind_hint'  => 'fraction',
							'reason'     => '2/5 read literally as the fraction two-fifths = 0.4 inch',
						),
					);
				}
				continue;
			}

			// ---- Brand context -------------------------------------------------
			if ( 'iran-ettehad' === $brand ) {
				$options[] = array(
					array(
						'value'      => (float) $draft['value'],
						'unit'       => 'inch',
						'confidence' => 0.93,
						'kind_hint'  => null,
						'reason'     => $draft['text'] . ' read as nominal inch: every numeric Iran Ettehad fitting size in the extracted list is inch-based',
					),
				);
				continue;
			}
			if ( 'azin' === $brand || 'newpipe' === $brand ) {
				if ( ! empty( $draft['fraction_like'] ) ) {
					$options[] = array(
						array(
							'value'      => (float) $draft['value'],
							'unit'       => 'inch',
							'confidence' => 0.88,
							'kind_hint'  => null,
							'reason'     => $draft['text'] . ' is fractional/decimal and has no unit: inch convention',
						),
					);
					continue;
				}
				if ( $small_large_pattern && $draft['value'] <= 9 ) {
					$flags['raw_missing_inch_mark_pdf_confirms'] = true;
					$options[]                                  = array(
						array(
							'value'      => (float) $draft['value'],
							'unit'       => 'inch',
							'confidence' => 0.55,
							'kind_hint'  => null,
							'reason'     => 'small bare value in an inch×mm combo → inch (Azin bushing 4"×110 pattern; the PDF text layer prints "4*110 while the JSON raw size drops the mark)',
						),
						array(
							'value'      => (float) $draft['value'],
							'unit'       => 'mm',
							'confidence' => 0.32,
							'kind_hint'  => null,
							'reason'     => 'alternative literal all-millimetre reading of the small bare value',
						),
					);
					continue;
				}
				if ( $any_explicit_inch && $draft['value'] >= 10 ) {
					$options[] = array(
						array(
							'value'      => (float) $draft['value'],
							'unit'       => 'mm',
							'confidence' => 0.86,
							'kind_hint'  => null,
							'reason'     => $draft['text'] . ' is a bare millimetre companion to an inch-marked part',
						),
					);
					continue;
				}
				$options[] = array(
					array(
						'value'      => (float) $draft['value'],
						'unit'       => 'mm',
						'confidence' => 0.90,
						'kind_hint'  => null,
						'reason'     => $draft['text'] . ' read as millimetres: bare integer in the Azin/Newpipe pipe-and-fittings context',
					),
				);
				continue;
			}

			// ---- No brand context: explicitly ambiguous bare numbers ------------
			if ( ! empty( $draft['fraction_like'] ) ) {
				$options[] = array(
					array(
						'value'      => (float) $draft['value'],
						'unit'       => 'inch',
						'confidence' => 0.82,
						'kind_hint'  => null,
						'reason'     => $draft['text'] . ' is fractional/decimal with no unit: fractional-inch convention (e.g. 3/4, 1 1/2)',
					),
				);
				continue;
			}
			if ( $any_explicit_inch ) {
				if ( $draft['value'] >= 10 ) {
					$options[] = array(
						array(
							'value'      => (float) $draft['value'],
							'unit'       => 'mm',
							'confidence' => 0.86,
							'kind_hint'  => null,
							'reason'     => $draft['text'] . ' is a bare millimetre companion to an inch-marked part',
						),
					);
				} else {
					$options[] = array(
						array(
							'value'      => (float) $draft['value'],
							'unit'       => 'inch',
							'confidence' => 0.80,
							'kind_hint'  => null,
							'reason'     => $draft['text'] . ' is a small bare companion to an inch-marked part: inch',
						),
					);
				}
				continue;
			}
			if ( $any_explicit_metric ) {
				if ( $draft['value'] >= 10 ) {
					$options[] = array(
						array(
							'value'      => (float) $draft['value'],
							'unit'       => 'mm',
							'confidence' => 0.86,
							'kind_hint'  => null,
							'reason'     => $draft['text'] . ' is a bare millimetre companion to a metric part',
						),
					);
				} else {
					$options[] = array(
						array(
							'value'      => (float) $draft['value'],
							'unit'       => 'inch',
							'confidence' => 0.74,
							'kind_hint'  => null,
							'reason'     => $draft['text'] . ' is a small bare integer beside a metric size: inch convention',
						),
					);
				}
				continue;
			}
			if ( $any_fraction_like ) {
				if ( $draft['value'] >= 10 ) {
					$options[] = array(
						array(
							'value'      => (float) $draft['value'],
							'unit'       => 'mm',
							'confidence' => 0.82,
							'kind_hint'  => null,
							'reason'     => $draft['text'] . ' is a bare integer ≥10 beside a fractional-inch part → millimetres (e.g. 20×1/2 = 20 mm × 1/2 in)',
						),
					);
				} else {
					$options[] = array(
						array(
							'value'      => (float) $draft['value'],
							'unit'       => 'inch',
							'confidence' => 0.80,
							'kind_hint'  => null,
							'reason'     => $draft['text'] . ' is a small bare integer beside a fractional-inch part → inch',
						),
					);
				}
				continue;
			}

			// All parts are bare integers, no brand, no explicit unit.
			if ( $small_large_pattern ) {
				if ( $draft['value'] <= 9 ) {
					$options[] = array(
						array(
							'value'      => (float) $draft['value'],
							'unit'       => 'inch',
							'confidence' => 0.55,
							'kind_hint'  => null,
							'reason'     => $draft['text'] . ' is the small side of a small×large combo → inch by the inch×mm transition pattern',
						),
						array(
							'value'      => (float) $draft['value'],
							'unit'       => 'mm',
							'confidence' => 0.32,
							'kind_hint'  => null,
							'reason'     => $draft['text'] . ' alternative literal all-millimetre reading',
						),
					);
				} else {
					$options[] = array(
						array(
							'value'      => (float) $draft['value'],
							'unit'       => 'mm',
							'confidence' => 0.90,
							'kind_hint'  => null,
							'reason'     => $draft['text'] . ' is the large side of a small×large combo → millimetres',
						),
					);
				}
				continue;
			}
			if ( $any_big && ! $any_mid && ! $any_small ) {
				$options[] = array(
					array(
						'value'      => (float) $draft['value'],
						'unit'       => 'mm',
						'confidence' => 0.90,
						'kind_hint'  => null,
						'reason'     => $draft['text'] . ' ≥25 bare integer → millimetres (polymer pipe/fitting sizes)',
					),
				);
				continue;
			}
			if ( $any_big ) {
				$options[] = array(
					array(
						'value'      => (float) $draft['value'],
						'unit'       => 'mm',
						'confidence' => 0.88,
						'kind_hint'  => null,
						'reason'     => $draft['text'] . ' bare integer beside a ≥25 mm anchor → millimetres',
					),
				);
				continue;
			}
			if ( $any_mid ) {
				if ( $draft['value'] >= 10 ) {
					$options[] = self::mid_integer_options( (float) $draft['value'] );
				} else {
					$options[] = array(
						array(
							'value'      => (float) $draft['value'],
							'unit'       => 'inch',
							'confidence' => 0.50,
							'kind_hint'  => null,
							'reason'     => $draft['text'] . ' small bare integer beside a 10–24 ambiguous integer → inch reading',
						),
						array(
							'value'      => (float) $draft['value'],
							'unit'       => 'mm',
							'confidence' => 0.45,
							'kind_hint'  => null,
							'reason'     => $draft['text'] . ' small bare integer beside a 10–24 ambiguous integer → mm reading',
						),
					);
				}
				continue;
			}
			// All small integers → inch.
			$options[] = array(
				array(
					'value'      => (float) $draft['value'],
					'unit'       => 'inch',
					'confidence' => 0.82,
					'kind_hint'  => null,
					'reason'     => $draft['text'] . ' is a small bare integer (≤9) → nominal inch convention',
				),
			);
		}
		return $options;
	}

	/**
	 * Build one parsed part.
	 *
	 * @param array<string,mixed> $draft  Draft.
	 * @param array<string,mixed> $option Unit option.
	 * @return array<string,mixed>
	 */
	protected static function build_part( $draft, $option ) {
		if ( ! empty( $draft['is_thread'] ) ) {
			$spec = isset( $draft['thread_spec'] ) ? $draft['thread_spec'] : null;
			$part = array(
				'text'         => null !== $spec ? (string) $spec : 'M' . self::format_number( $draft['value'] ),
				'value'        => (float) $draft['value'],
				'unit'         => 'unknown',
				'value_mm'     => null,
				'explicit_unit' => false,
				'is_thread'    => true,
				'thread'       => $spec,
				'source_kind'  => 'thread',
				'kind_hint'    => 'thread',
			);
			if ( isset( $draft['orientation'] ) && null !== $draft['orientation'] ) {
				$part['orientation'] = $draft['orientation'];
			}
			return $part;
		}
		$text = (string) $draft['text'];
		if ( 'inch' === $draft['explicit_unit'] ) {
			$text .= '"';
		} elseif ( 'mm' === $draft['explicit_unit'] ) {
			$text .= ' mm';
		} elseif ( 'cm' === $draft['explicit_unit'] ) {
			$text .= ' cm';
		}
		$factor = self::unit_factor( $option['unit'] );
		$part   = array(
			'text'          => $text,
			'value'         => (float) $option['value'],
			'unit'          => (string) $option['unit'],
			'value_mm'      => null === $factor ? null : (float) $option['value'] * $factor,
			'explicit_unit' => 'unknown' !== $draft['explicit_unit'],
			'source_kind'   => (string) $draft['source_kind'],
		);
		if ( isset( $draft['orientation'] ) && null !== $draft['orientation'] ) {
			$part['orientation'] = $draft['orientation'];
		}
		if ( isset( $option['kind_hint'] ) && null !== $option['kind_hint'] ) {
			$part['kind_hint'] = $option['kind_hint'];
		}
		return $part;
	}

	/**
	 * Canonical key fragment of one part.
	 *
	 * @param array<string,mixed> $part Part.
	 * @return string
	 */
	protected static function part_key( $part ) {
		if ( ! empty( $part['is_thread'] ) ) {
			$designation = isset( $part['thread'] ) && null !== $part['thread'] ? (string) $part['thread'] : 'M' . self::format_number( isset( $part['value'] ) ? $part['value'] : 0 );
			return 'thread:' . self::lower( $designation );
		}
		if ( ! isset( $part['value_mm'] ) || null === $part['value_mm'] ) {
			return 'unknown';
		}
		return 'mm:' . self::format_number( $part['value_mm'] );
	}

	/**
	 * Canonical key of a list of parts (`*`-joined).
	 *
	 * @param array<int,array<string,mixed>> $parts Parts.
	 * @return string
	 */
	protected static function parts_key( $parts ) {
		$pieces = array();
		foreach ( $parts as $part ) {
			$pieces[] = self::part_key( $part );
		}
		return implode( '*', $pieces );
	}

	/**
	 * Structural kind of a parsed candidate.
	 *
	 * @param bool                            $is_range Whether the candidate is a range.
	 * @param array<int,array<string,mixed>>  $parts    Parts.
	 * @return string
	 */
	protected static function kind_for_parts( $is_range, $parts ) {
		if ( $is_range ) {
			return 'range';
		}
		if ( count( $parts ) > 1 ) {
			return 'combo';
		}
		$part = $parts[0];
		if ( ! empty( $part['is_thread'] ) ) {
			return 'thread';
		}
		if ( isset( $part['kind_hint'] ) && null !== $part['kind_hint'] && empty( $part['explicit_unit'] ) ) {
			return (string) $part['kind_hint'];
		}
		if ( 'inch' === $part['unit'] ) {
			if ( ! empty( $part['explicit_unit'] ) ) {
				return 'nominal_inch';
			}
			return ( isset( $part['source_kind'] ) && 'integer' === $part['source_kind'] ) ? 'nominal_inch' : 'fraction';
		}
		if ( 'mm' === $part['unit'] ) {
			return 'millimetre';
		}
		if ( 'cm' === $part['unit'] ) {
			return 'centimetre';
		}
		return 'unknown';
	}

	/**
	 * Build a single-reading parse result (branch/model/empty/DN/NPS/…).
	 *
	 * @param array<string,mixed> $args Arguments.
	 * @return array<string,mixed>
	 */
	protected static function simple_parse( $args ) {
		$args = array_merge(
			array(
				'original'       => '',
				'normalized'     => '',
				'qualifiers'     => array(),
				'brand'          => null,
				'category_id'    => null,
				'category_title' => '',
				'kind'           => 'unknown',
				'key'            => 'unknown:',
				'value'          => null,
				'unit'           => 'unknown',
				'reason'         => '',
				'flags'          => array(),
				'measurement'    => 'unknown',
				'confidence'     => 0.99,
				'ambiguous'      => false,
				'ambiguity_note' => null,
				'parts'          => array(),
				'standard'       => null,
			),
			$args
		);
		$factor   = self::unit_factor( $args['unit'] );
		$value    = $args['value'];
		$value_mm = ( null === $factor || null === $value ) ? null : (float) $value * $factor;
		$flags    = array_values( array_unique( $args['flags'] ) );
		sort( $flags, SORT_STRING );
		$confidence   = (float) $args['confidence'];
		$candidate    = array(
			'key'           => (string) $args['key'],
			'kind'          => (string) $args['kind'],
			'unit'          => (string) $args['unit'],
			'value'         => null === $value ? null : (float) $value,
			'value_mm'      => $value_mm,
			'confidence'    => $confidence,
			'reason'        => (string) $args['reason'],
			'parts'         => $args['parts'],
			'range_to_parts' => array(),
			'is_range'      => false,
		);
		return array(
			'original'        => (string) $args['original'],
			'normalized'      => (string) $args['normalized'],
			'normalized_key'  => (string) $args['key'],
			'kind'            => (string) $args['kind'],
			'unit'            => (string) $args['unit'],
			'value'           => null === $value ? null : (float) $value,
			'value_mm'        => $value_mm,
			'ambiguous'       => ! empty( $args['ambiguous'] ),
			'ambiguity_note'  => $args['ambiguity_note'],
			'measurement_type' => (string) $args['measurement'],
			'flags'           => $flags,
			'qualifiers'      => $args['qualifiers'],
			'candidates'      => array( $candidate ),
			'parts'           => $args['parts'],
			'range_to_parts'  => array(),
			'is_range'        => false,
			'confidence'      => $confidence,
			'confidence_label' => self::confidence_label( $confidence ),
			'brand_context'   => $args['brand'],
			'category_context' => $args['category_id'],
			'category_title_context' => (string) $args['category_title'],
			'standard'        => is_array( $args['standard'] ) ? $args['standard'] : self::default_standard(),
		);
	}

	/* ---------------------------------------------------------------------
	 * Parser
	 * ------------------------------------------------------------------ */

	/**
	 * Parse free-form size input (port of Dart `parseSize`).
	 *
	 * PHP extension: an explicit printed `DN25` / `DN 25` becomes
	 * `kind=nominal_dn`, `key=dn:25` (no mm value, never mapped to NPS/inch);
	 * `NPS 1` is a nominal-inch designation (`mm:25.4` mathematically) that
	 * never asserts a DN equivalence.
	 *
	 * @param mixed       $input          Raw size text.
	 * @param string|null $brand_id       Brand slug/name/alias (context).
	 * @param string|null $category_id    Category id (context).
	 * @param string|null $category_title Category title (context).
	 * @return array<string,mixed>
	 */
	public static function parse( $input, $brand_id = null, $category_id = null, $category_title = '' ) {
		$original   = is_scalar( $input ) ? (string) $input : '';
		$brand      = self::canonical_brand_id( $brand_id );
		$category   = is_scalar( $category_id ) ? (string) $category_id : null;
		$normalised = self::normalize_text( $original );
		$base_args  = array(
			'original'       => $original,
			'normalized'     => $normalised,
			'brand'          => $brand,
			'category_id'    => $category,
			'category_title' => is_scalar( $category_title ) ? (string) $category_title : '',
		);

		if ( '' === $normalised ) {
			return self::simple_parse(
				array_merge(
					$base_args,
					array(
						'kind'        => 'unknown',
						'key'         => 'unknown:',
						'value'       => null,
						'unit'        => 'unknown',
						'reason'      => 'empty size input',
						'flags'       => array( 'empty_input' ),
						'measurement' => 'unknown',
						'confidence'  => 0.0,
					)
				)
			);
		}

		$qualifiers = self::extract_parentheticals( $normalised );
		$working    = trim( (string) preg_replace( '/\([^()]*\)/u', ' ', $normalised ) );
		$working    = self::replace_number_words( $working );

		// ---- PHP extension: explicit DN / NPS designations -------------------
		if ( preg_match( '/^dn[\s\-_]?(\d+(?:\.\d+)?)$/i', $working, $m ) ) {
			$value = (float) $m[1];
			$label = 'DN' . self::format_number( $value );
			return self::simple_parse(
				array_merge(
					$base_args,
					array(
						'kind'        => 'nominal_dn',
						'key'         => 'dn:' . self::format_number( $value ),
						'value'       => $value,
						'unit'        => 'unknown',
						'reason'      => $label . ' is an explicit DN designation, not a measured bore; it is never converted to NPS/inch or millimetres',
						'flags'       => array( 'dn_designation' ),
						'measurement' => 'nominal_size_as_printed',
						'confidence'  => 0.95,
						'standard'    => self::default_standard( $label, self::UNKNOWN_STANDARD ),
					)
				)
			);
		}
		if ( preg_match( '/^nps[\s\-_]?(\d+\s+\d+\s*\/\s*\d+|\d+\s*\/\s*\d+|\d+(?:\.\d+)?)$/i', $working, $m ) ) {
			$number = self::number_text_value( $m[1] );
			if ( null !== $number ) {
				$label = 'NPS ' . self::format_number( $number );
				$parts = array(
					array(
						'text'          => $label,
						'value'         => $number,
						'unit'          => 'inch',
						'value_mm'      => $number * self::MM_PER_INCH,
						'explicit_unit' => true,
						'source_kind'   => 'integer',
					),
				);
				return self::simple_parse(
					array_merge(
						$base_args,
						array(
							'kind'        => 'nominal_inch',
							'key'         => 'mm:' . self::format_number( $number * self::MM_PER_INCH ),
							'value'       => $number,
							'unit'        => 'inch',
							'reason'      => $label . ' is a nominal-inch designation read as ' . self::format_number( $number ) . ' inch (mathematical mm value only; no DN/NPS equivalence is asserted)',
							'flags'       => array( 'nps_designation' ),
							'measurement' => 'nominal_size_as_printed',
							'confidence'  => 0.95,
							'parts'       => $parts,
							'standard'    => self::default_standard( self::UNKNOWN_STANDARD, $label ),
						)
					)
				);
			}
		}

		$working = self::preprocess_size_text( $working );
		if ( '' === $working ) {
			return self::simple_parse(
				array_merge(
					$base_args,
					array(
						'kind'        => 'model_or_text',
						'key'         => 'text:' . self::key_text( $normalised ),
						'value'       => null,
						'unit'        => 'unknown',
						'reason'      => 'No dimensional number could be read from the input',
						'flags'       => array( 'non_dimensional_value' ),
						'measurement' => 'model_or_non_dimensional',
					)
				)
			);
		}

		// ---- Whole-string non-dimensional values ------------------------------
		if ( preg_match( '/^branch(\d+)$/', $working, $m ) ) {
			$count = (float) $m[1];
			return self::simple_parse(
				array_merge(
					$base_args,
					array(
						'qualifiers'  => $qualifiers,
						'kind'        => 'branch_count',
						'key'         => 'branch:' . (int) $count,
						'value'       => $count,
						'unit'        => 'unknown',
						'reason'      => 'Branch count ' . (int) $count . 'b (manifold branches), not a pipe diameter',
						'flags'       => array( 'branch_count_not_a_size' ),
						'measurement' => 'branch_count',
					)
				)
			);
		}
		if ( preg_match( '/^(tf-\d+|دیجیتال\s+\d+)$/u', $working ) ) {
			return self::simple_parse(
				array_merge(
					$base_args,
					array(
						'qualifiers'  => $qualifiers,
						'kind'        => 'model_or_text',
						'key'         => 'model:' . self::key_text( $working ),
						'value'       => null,
						'unit'        => 'unknown',
						'reason'      => 'Catalog "size" field holds a model/type name, not a pipe dimension',
						'flags'       => array( 'non_dimensional_value' ),
						'measurement' => 'model_or_non_dimensional',
					)
				)
			);
		}
		if ( ! preg_match( '/\d|threadm|branch/', $working ) ) {
			return self::simple_parse(
				array_merge(
					$base_args,
					array(
						'qualifiers'  => $qualifiers,
						'kind'        => 'model_or_text',
						'key'         => 'text:' . self::key_text( $working ),
						'value'       => null,
						'unit'        => 'unknown',
						'reason'      => 'Catalog "size" field holds a colour/accessory name, not a pipe dimension',
						'flags'       => array( 'non_dimensional_value' ),
						'measurement' => 'model_or_non_dimensional',
					)
				)
			);
		}

		// ---- Tokenise and build drafts ----------------------------------------
		$scan          = self::scan_tokens( $working );
		$drafts        = array();
		$orientations  = array();
		$segment_index = 0;
		$range_index   = 0;
		$last_draft    = null;
		foreach ( $scan as $token ) {
			switch ( $token['kind'] ) {
				case 'number':
					$drafts[] = array(
						'text'          => (string) $token['text'],
						'value'         => (float) $token['value'],
						'range_index'   => $range_index,
						'segment_index' => $segment_index,
						'source_kind'   => (string) $token['source_kind'],
						'raw_number'    => (string) $token['raw_number'],
						'fraction_like' => ! empty( $token['fraction_like'] ),
						'is_thread'     => false,
						'thread_spec'   => null,
						'explicit_unit' => 'unknown',
						'orientation'   => null,
					);
					$last_draft = count( $drafts ) - 1;
					break;
				case 'thread':
					$drafts[] = array(
						'text'          => (string) $token['thread_spec'],
						'value'         => (float) $token['value'],
						'range_index'   => $range_index,
						'segment_index' => $segment_index,
						'source_kind'   => 'thread',
						'raw_number'    => '',
						'fraction_like' => false,
						'is_thread'     => true,
						'thread_spec'   => (string) $token['thread_spec'],
						'explicit_unit' => 'unknown',
						'orientation'   => null,
					);
					$last_draft = count( $drafts ) - 1;
					break;
				case 'unit':
					if ( null !== $last_draft && 'unknown' === $drafts[ $last_draft ]['explicit_unit'] ) {
						$drafts[ $last_draft ]['explicit_unit'] = (string) $token['unit'];
					}
					break;
				case 'multiplier':
					$segment_index++;
					$last_draft = null;
					break;
				case 'range_mark':
					$range_index++;
					$segment_index = 0;
					$last_draft    = null;
					break;
				case 'orientation':
					$orientations[] = array( $range_index, $segment_index, (string) $token['orientation'] );
					break;
				case 'branch':
					$qualifiers[] = array(
						'type'  => 'branchCount',
						'raw'   => (string) $token['text'],
						'value' => (float) $token['branch'],
						'unit'  => 'unknown',
					);
					break;
				case 'word':
				default:
					break;
			}
		}

		if ( empty( $drafts ) ) {
			return self::simple_parse(
				array_merge(
					$base_args,
					array(
						'qualifiers'  => $qualifiers,
						'kind'        => 'model_or_text',
						'key'         => 'text:' . self::key_text( $working ),
						'value'       => null,
						'unit'        => 'unknown',
						'reason'      => 'No dimensional number could be read from the input',
						'flags'       => array( 'non_dimensional_value' ),
						'measurement' => 'model_or_non_dimensional',
					)
				)
			);
		}

		// Attach orientation words to the dimension in the same segment.
		foreach ( $orientations as $orient ) {
			foreach ( $drafts as $idx => $draft ) {
				if ( $draft['range_index'] === $orient[0] && $draft['segment_index'] === $orient[1] && null === $draft['orientation'] ) {
					$drafts[ $idx ]['orientation'] = $orient[2];
					break;
				}
			}
		}

		$range_indexes = array();
		foreach ( $drafts as $d ) {
			$range_indexes[ $d['range_index'] ] = true;
		}
		$is_range = isset( $range_indexes[0], $range_indexes[1] );
		$use_drafts = array();
		foreach ( $drafts as $d ) {
			if ( ! $is_range || 0 === $d['range_index'] || 1 === $d['range_index'] ) {
				$use_drafts[] = $d;
			}
		}

		$flags   = array();
		$options = self::infer_unit_options( $use_drafts, $brand, $flags );

		// Cartesian product of unit options.
		$combinations = array( array() );
		foreach ( $options as $part_options ) {
			$next = array();
			foreach ( $combinations as $combo ) {
				foreach ( $part_options as $option ) {
					$c = $combo;
					$c[] = $option;
					$next[] = $c;
				}
			}
			if ( count( $next ) > self::MAX_CANDIDATE_COMBINATIONS ) {
				$next = array_slice( $next, 0, self::MAX_CANDIDATE_COMBINATIONS );
			}
			$combinations = $next;
		}
		if ( empty( $combinations ) ) {
			$combinations = array( array() );
		}

		$normal_drafts = array_values(
			array_filter(
				$use_drafts,
				static function ( $d ) {
					return empty( $d['is_thread'] );
				}
			)
		);
		$all_bare_integers = count( $normal_drafts ) > 0;
		$any_fraction_like = false;
		$ints              = array();
		foreach ( $normal_drafts as $d ) {
			if ( ! empty( $d['fraction_like'] ) || 'unknown' !== $d['explicit_unit'] ) {
				$all_bare_integers = false;
			}
			if ( ! empty( $d['fraction_like'] ) ) {
				$any_fraction_like = true;
			} else {
				$ints[] = (float) $d['value'];
			}
		}
		$has_range = false;
		foreach ( $use_drafts as $d ) {
			if ( 1 === $d['range_index'] ) {
				$has_range = true;
				break;
			}
		}
		$small_large_pattern2 = $all_bare_integers && ! $has_range && count( $ints ) >= 2;
		if ( $small_large_pattern2 ) {
			$has_ge16 = false;
			$has_le9  = false;
			foreach ( $ints as $v ) {
				if ( $v >= 16 ) {
					$has_ge16 = true;
				}
				if ( $v <= 9 ) {
					$has_le9 = true;
				}
			}
			$small_large_pattern2 = $has_ge16 && $has_le9;
		}
		$filter_same_unit = null === $brand && $all_bare_integers && ! $any_fraction_like && ! $small_large_pattern2;
		if ( $filter_same_unit ) {
			$has_ge10 = false;
			foreach ( $ints as $v ) {
				if ( $v >= 10 ) {
					$has_ge10 = true;
					break;
				}
			}
			$filter_same_unit = $has_ge10;
		}

		$candidate_by_key = array();
		$order_by_key     = array();
		$order            = 0;
		foreach ( $combinations as $combo ) {
			if ( count( $combo ) !== count( $use_drafts ) ) {
				continue;
			}
			$all_parts = array();
			foreach ( $use_drafts as $i => $draft ) {
				$all_parts[] = self::build_part( $draft, $combo[ $i ] );
			}
			$parts          = array();
			$range_to_parts = array();
			foreach ( $all_parts as $i => $part ) {
				if ( $is_range ) {
					if ( 0 === $use_drafts[ $i ]['range_index'] ) {
						$parts[] = $part;
					} elseif ( 1 === $use_drafts[ $i ]['range_index'] ) {
						$range_to_parts[] = $part;
					}
				} else {
					$parts[] = $part;
				}
			}
			if ( empty( $parts ) || ( $is_range && empty( $range_to_parts ) ) ) {
				continue;
			}
			if ( $filter_same_unit ) {
				$first_unit = $parts[0]['unit'];
				$all_same   = true;
				foreach ( $parts as $p ) {
					if ( $p['unit'] !== $first_unit ) {
						$all_same = false;
						break;
					}
				}
				if ( $all_same ) {
					foreach ( $range_to_parts as $p ) {
						if ( $p['unit'] !== $first_unit ) {
							$all_same = false;
							break;
						}
					}
				}
				if ( ! $all_same ) {
					continue;
				}
			}

			$key = $is_range
				? 'range[' . self::parts_key( $parts ) . '..' . self::parts_key( $range_to_parts ) . ']'
				: self::parts_key( $parts );
			$primary = $parts[0];
			foreach ( $parts as $p ) {
				if ( empty( $p['is_thread'] ) ) {
					$primary = $p;
					break;
				}
			}
			$kind = self::kind_for_parts( $is_range, $parts );
			$conf = 0.0;
			if ( ! empty( $combo ) ) {
				$sum = 0.0;
				foreach ( $combo as $o ) {
					$sum += (float) $o['confidence'];
				}
				$conf = $sum / count( $combo );
			}
			$reasons = array();
			foreach ( $combo as $o ) {
				if ( ! in_array( $o['reason'], $reasons, true ) ) {
					$reasons[] = (string) $o['reason'];
				}
			}
			$candidate = array(
				'key'            => $key,
				'kind'           => $kind,
				'unit'           => (string) $primary['unit'],
				'value'          => isset( $primary['value'] ) && null !== $primary['value'] ? (float) $primary['value'] : null,
				'value_mm'       => isset( $primary['value_mm'] ) && null !== $primary['value_mm'] ? (float) $primary['value_mm'] : null,
				'confidence'     => $conf,
				'reason'         => implode( '; ', $reasons ),
				'parts'          => $parts,
				'range_to_parts' => $range_to_parts,
				'is_range'       => $is_range,
			);
			if ( ! isset( $candidate_by_key[ $key ] ) ) {
				$candidate_by_key[ $key ] = $candidate;
				$order_by_key[ $key ]     = $order++;
			} elseif ( $conf > $candidate_by_key[ $key ]['confidence'] ) {
				$candidate_by_key[ $key ] = $candidate;
			}
		}

		if ( empty( $candidate_by_key ) ) {
			return self::simple_parse(
				array_merge(
					$base_args,
					array(
						'qualifiers'  => $qualifiers,
						'kind'        => 'unknown',
						'key'         => 'unknown:' . self::key_text( $working ),
						'value'       => null,
						'unit'        => 'unknown',
						'reason'      => 'Could not infer a dimension from the input',
						'flags'       => array( 'unparsed_size' ),
						'measurement' => 'unknown',
						'confidence'  => 0.0,
					)
				)
			);
		}

		$candidates = array_values( $candidate_by_key );
		usort(
			$candidates,
			static function ( $a, $b ) use ( $order_by_key ) {
				if ( $a['confidence'] !== $b['confidence'] ) {
					return $b['confidence'] <=> $a['confidence'];
				}
				$oa = isset( $order_by_key[ $a['key'] ] ) ? $order_by_key[ $a['key'] ] : 0;
				$ob = isset( $order_by_key[ $b['key'] ] ) ? $order_by_key[ $b['key'] ] : 0;
				if ( $oa !== $ob ) {
					return $oa <=> $ob;
				}
				return strcmp( $a['key'], $b['key'] );
			}
		);

		$ambiguous = count( $candidates ) > 1;
		$preferred = $candidates[0];

		if ( $ambiguous ) {
			$flags['ambiguous_unit'] = true;
		}
		if ( $is_range ) {
			$flags['range_envelope'] = true;
		}
		foreach ( $use_drafts as $d ) {
			if ( ! empty( $d['is_thread'] ) || 'thread' === $preferred['kind'] ) {
				$flags['thread_designation'] = true;
			}
		}
		$preferred_units = array();
		foreach ( $preferred['parts'] as $p ) {
			if ( empty( $p['is_thread'] ) && 'unknown' !== $p['unit'] ) {
				$preferred_units[ $p['unit'] ] = true;
			}
		}
		foreach ( $preferred['range_to_parts'] as $p ) {
			if ( empty( $p['is_thread'] ) && 'unknown' !== $p['unit'] ) {
				$preferred_units[ $p['unit'] ] = true;
			}
		}
		if ( count( $preferred_units ) > 1 ) {
			$flags['mixed_unit_combo'] = true;
		}

		$preferred_kind = $preferred['kind'];
		if ( 'thread' === $preferred_kind ) {
			$measurement = 'thread_size';
		} elseif ( $is_range ) {
			$measurement = 'range_envelope';
		} elseif ( 'millimetre' === $preferred_kind && 1 === count( $preferred['parts'] ) && ! empty( $preferred['parts'][0]['explicit_unit'] ) && ( isset( $preferred['parts'][0]['value'] ) ? (float) $preferred['parts'][0]['value'] : 0 ) >= 200 ) {
			$measurement                = 'length_or_dimension';
			$flags['length_dimension_suspected'] = true;
		} else {
			$measurement = 'nominal_size_as_printed';
		}

		$kind = $ambiguous ? 'ambiguous' : $preferred_kind;
		$ambiguity_note = null;
		if ( $ambiguous ) {
			$keys = array();
			foreach ( $candidates as $c ) {
				$keys[] = $c['key'];
			}
			$ambiguity_note = 'Ambiguous size "' . $original . '": ' . implode( ' vs ', $keys ) . '. No single reading is assumed; choose a candidate (brand/category context or user confirmation).';
		}
		$flag_list = array_keys( $flags );
		sort( $flag_list, SORT_STRING );
		$confidence = (float) $preferred['confidence'];

		return array(
			'original'        => $original,
			'normalized'      => $normalised,
			'normalized_key'  => $preferred['key'],
			'kind'            => $kind,
			'unit'            => $preferred['unit'],
			'value'           => $preferred['value'],
			'value_mm'        => $preferred['value_mm'],
			'ambiguous'       => $ambiguous,
			'ambiguity_note'  => $ambiguity_note,
			'measurement_type' => $measurement,
			'flags'           => $flag_list,
			'qualifiers'      => $qualifiers,
			'candidates'      => $candidates,
			'parts'           => $preferred['parts'],
			'range_to_parts'  => $preferred['range_to_parts'],
			'is_range'        => $is_range,
			'confidence'      => $confidence,
			'confidence_label' => self::confidence_label( $confidence ),
			'brand_context'   => $brand,
			'category_context' => $category,
			'category_title_context' => is_scalar( $category_title ) ? (string) $category_title : '',
			'standard'        => self::default_standard(),
		);
	}

	/**
	 * Reference-style status + flags for a parsed size (same rules as the Dart
	 * reference builder; includes the category-label conflict flag).
	 *
	 * @param array<string,mixed> $parsed      Result of parse().
	 * @param string|null         $brand_id    Brand slug/name.
	 * @param string|null         $category_id Category id.
	 * @return array{status:string,flags:array<int,string>}
	 */
	public static function reference_classify( $parsed, $brand_id, $category_id ) {
		$brand       = self::canonical_brand_id( $brand_id );
		$category_id = is_scalar( $category_id ) ? (string) $category_id : '';
		$flags       = isset( $parsed['flags'] ) && is_array( $parsed['flags'] ) ? $parsed['flags'] : array();
		if ( 'iran-ettehad' === $brand && in_array( $category_id, array( 'reducer-mm', 'tee-mm' ), true ) ) {
			$flags[] = 'category_label_conflict_category_says_mm_but_values_are_nominal_inch';
		}
		$flags = array_values( array_unique( $flags ) );
		sort( $flags, SORT_STRING );
		if ( ! empty( $parsed['ambiguous'] ) ) {
			$status = 'ambiguous_size';
		} elseif ( in_array( $parsed['kind'], array( 'branch_count', 'model_or_text' ), true ) ) {
			$status = 'non_dimensional_value';
		} elseif ( ! empty( $parsed['is_range'] ) ) {
			$status = 'range_envelope_review';
		} elseif ( 'length_or_dimension' === $parsed['measurement_type'] || ! empty( array_intersect( $flags, self::REVIEW_FLAGS ) ) ) {
			$status = 'needs_review';
		} else {
			$status = 'parsed_from_catalog';
		}
		return array( 'status' => $status, 'flags' => $flags );
	}

	/* ---------------------------------------------------------------------
	 * Reference group parsing / comparison helpers
	 * ------------------------------------------------------------------ */

	/**
	 * Lazily parse every reference row of one brand + category group.
	 *
	 * @param string $brand_id    Canonical brand id.
	 * @param string $category_id Category id.
	 * @return array{entries:array<int,array<string,mixed>>,by_variant:array<string,array<string,mixed>>,by_raw:array<string,array<int,array<string,mixed>>>}
	 */
	protected static function get_group( $brand_id, $category_id ) {
		if ( isset( self::$group_cache[ $brand_id ][ $category_id ] ) ) {
			return self::$group_cache[ $brand_id ][ $category_id ];
		}
		$reference = self::load_reference();
		$rows      = isset( $reference['groups'][ $brand_id ][ $category_id ] ) && is_array( $reference['groups'][ $brand_id ][ $category_id ] ) ? $reference['groups'][ $brand_id ][ $category_id ] : array();
		$group     = array( 'entries' => array(), 'by_variant' => array(), 'by_raw' => array() );
		foreach ( $rows as $row ) {
			$parsed = self::parse( isset( $row['raw_size'] ) ? (string) $row['raw_size'] : '', $brand_id, $category_id, isset( $row['category_title'] ) ? (string) $row['category_title'] : '' );
			$entry  = array(
				'reference'      => $row,
				'parsed'         => $parsed,
				'normalized_raw' => self::normalize_text( isset( $row['raw_size'] ) ? (string) $row['raw_size'] : '' ),
			);
			$group['entries'][] = $entry;
			if ( isset( $row['variant_id'] ) ) {
				$group['by_variant'][ (string) $row['variant_id'] ] = $entry;
			}
			$group['by_raw'][ $entry['normalized_raw'] ][] = $entry;
		}
		self::$group_cache[ $brand_id ][ $category_id ] = $group;
		return $group;
	}

	/**
	 * Whether every part orientation matches (null-safe, optionally symmetric).
	 *
	 * @param array<int,array<string,mixed>> $query  Query parts.
	 * @param array<int,array<string,mixed>> $ref    Reference parts.
	 * @param bool                           $strict Whether a missing query orientation rejects an oriented ref part.
	 * @return bool
	 */
	protected static function orientations_compatible( $query, $ref, $strict = false ) {
		if ( count( $query ) !== count( $ref ) ) {
			return false;
		}
		foreach ( $query as $i => $q ) {
			$qo = isset( $q['orientation'] ) ? $q['orientation'] : null;
			$ro = isset( $ref[ $i ]['orientation'] ) ? $ref[ $i ]['orientation'] : null;
			if ( null !== $qo && $qo !== $ro ) {
				return false;
			}
			if ( $strict && null === $qo && null !== $ro ) {
				return false;
			}
		}
		return true;
	}

	/**
	 * Thread designations / structure compatibility of two part lists.
	 *
	 * @param array<int,array<string,mixed>> $query Query parts.
	 * @param array<int,array<string,mixed>> $ref   Reference parts.
	 * @return bool
	 */
	protected static function threads_compatible( $query, $ref ) {
		if ( count( $query ) !== count( $ref ) ) {
			return false;
		}
		foreach ( $query as $i => $q ) {
			$qt = ! empty( $q['is_thread'] );
			$rt = ! empty( $ref[ $i ]['is_thread'] );
			if ( $qt !== $rt ) {
				return false;
			}
			if ( $qt ) {
				$qd = isset( $q['thread'] ) && null !== $q['thread'] ? self::lower( (string) $q['thread'] ) : 'm' . self::format_number( isset( $q['value'] ) ? $q['value'] : 0 );
				$rd = isset( $ref[ $i ]['thread'] ) && null !== $ref[ $i ]['thread'] ? self::lower( (string) $ref[ $i ]['thread'] ) : 'm' . self::format_number( isset( $ref[ $i ]['value'] ) ? $ref[ $i ]['value'] : 0 );
				if ( $qd !== $rd ) {
					return false;
				}
			}
		}
		return true;
	}

	/**
	 * Whether one part list uses exactly the same units as the other.
	 *
	 * @param array<int,array<string,mixed>> $a Parts.
	 * @param array<int,array<string,mixed>> $b Parts.
	 * @return bool
	 */
	protected static function same_units( $a, $b ) {
		if ( count( $a ) !== count( $b ) ) {
			return false;
		}
		foreach ( $a as $i => $p ) {
			if ( ! empty( $p['is_thread'] ) !== ! empty( $b[ $i ]['is_thread'] ) ) {
				return false;
			}
			if ( ! empty( $p['is_thread'] ) ) {
				continue;
			}
			if ( $p['unit'] !== $b[ $i ]['unit'] ) {
				return false;
			}
		}
		return true;
	}

	/**
	 * Qualifier compatibility. Import matching uses symmetric rules.
	 *
	 * @param array<int,array<string,mixed>> $query Query qualifiers.
	 * @param array<int,array<string,mixed>> $ref   Reference qualifiers.
	 * @param bool                           $strict Require reference qualifiers to be present on the query too.
	 * @return bool
	 */
	protected static function qualifiers_compatible( $query, $ref, $strict = true ) {
		$types = array( 'branchCount', 'length', 'series' );
		$match = static function ( $q, $r ) use ( $types ) {
			if ( ! isset( $q['type'], $r['type'] ) || $q['type'] !== $r['type'] || ! in_array( $q['type'], $types, true ) ) {
				return false;
			}
			if ( 'branchCount' === $q['type'] ) {
				return isset( $q['value'], $r['value'] ) && (int) $q['value'] === (int) $r['value'];
			}
			if ( 'length' === $q['type'] ) {
				$qf = self::unit_factor( isset( $q['unit'] ) ? $q['unit'] : 'unknown' );
				$rf = self::unit_factor( isset( $r['unit'] ) ? $r['unit'] : 'unknown' );
				if ( null === $q['value'] || null === $r['value'] ) {
					return false;
				}
				$qm = (float) $q['value'] * ( null === $qf ? 1.0 : $qf );
				$rm = (float) $r['value'] * ( null === $rf ? 1.0 : $rf );
				return abs( $qm - $rm ) < 1e-6;
			}
			$ql = isset( $q['label'] ) && null !== $q['label'] ? $q['label'] : ( isset( $q['raw'] ) ? $q['raw'] : '' );
			$rl = isset( $r['label'] ) && null !== $r['label'] ? $r['label'] : ( isset( $r['raw'] ) ? $r['raw'] : '' );
			return self::lower( (string) $ql ) === self::lower( (string) $rl );
		};
		foreach ( $query as $q ) {
			if ( ! isset( $q['type'] ) || ! in_array( $q['type'], $types, true ) ) {
				continue;
			}
			$found = false;
			foreach ( $ref as $r ) {
				if ( $match( $q, $r ) ) {
					$found = true;
					break;
				}
			}
			if ( ! $found ) {
				return false;
			}
		}
		if ( $strict ) {
			foreach ( $ref as $r ) {
				if ( ! isset( $r['type'] ) || ! in_array( $r['type'], $types, true ) ) {
					continue;
				}
				$found = false;
				foreach ( $query as $q ) {
					if ( $match( $q, $r ) ) {
						$found = true;
						break;
					}
				}
				if ( ! $found ) {
					return false;
				}
			}
		}
		return true;
	}

	/**
	 * Whether two candidate part lists agree on structure, threads and orientation.
	 *
	 * @param array<string,mixed> $query Candidate.
	 * @param array<string,mixed> $ref   Candidate.
	 * @return bool
	 */
	protected static function candidates_structurally_compatible( $query, $ref ) {
		if ( ! self::threads_compatible( $query['parts'], $ref['parts'] ) ) {
			return false;
		}
		if ( ! self::orientations_compatible( $query['parts'], $ref['parts'], true ) ) {
			return false;
		}
		if ( ! empty( $query['is_range'] ) || ! empty( $ref['is_range'] ) ) {
			if ( empty( $query['is_range'] ) || empty( $ref['is_range'] ) ) {
				return false;
			}
		}
		return true;
	}

	/**
	 * Readable candidate text (`parts` joined with ×; ranges with تا).
	 *
	 * @param array<string,mixed> $candidate Candidate.
	 * @return string
	 */
	protected static function candidate_text( $candidate ) {
		$texts = array();
		foreach ( $candidate['parts'] as $p ) {
			$texts[] = (string) $p['text'];
		}
		$base = implode( ' × ', $texts );
		if ( empty( $candidate['is_range'] ) ) {
			return $base;
		}
		$to = array();
		foreach ( $candidate['range_to_parts'] as $p ) {
			$to[] = (string) $p['text'];
		}
		return $base . ' تا ' . implode( ' × ', $to );
	}

	/**
	 * Compare two interpretations in the same brand+category group.
	 * Port of the Dart `_tierPair`, with the import-safety strictness above.
	 *
	 * @param array<string,mixed> $query     Query candidate.
	 * @param array<string,mixed> $reference Reference candidate.
	 * @param float               $tolerance Near-nominal tolerance in mm.
	 * @return array<string,mixed>|null
	 */
	protected static function tier_pair( $query, $reference, $tolerance ) {
		if ( ( ! empty( $query['is_range'] ) ) !== ( ! empty( $reference['is_range'] ) ) ) {
			return null;
		}
		if ( ! self::candidates_structurally_compatible( $query, $reference ) ) {
			return null;
		}
		if ( ! empty( $query['is_range'] ) ) {
			if ( $query['key'] !== $reference['key'] ) {
				return null;
			}
			if ( ! self::orientations_compatible( $query['range_to_parts'], $reference['range_to_parts'], true ) || ! self::threads_compatible( $query['range_to_parts'], $reference['range_to_parts'] ) ) {
				return null;
			}
			$same = self::same_units( $query['parts'], $reference['parts'] ) && self::same_units( $query['range_to_parts'], $reference['range_to_parts'] );
			if ( $same ) {
				return array(
					'type'              => 'exact_normalized',
					'score'             => 0.97,
					'needs_confirmation' => false,
					'reason'            => 'Exact range match after normalisation: ' . self::candidate_text( $query ) . ' ≡ ' . self::candidate_text( $reference ) . ' (' . $query['key'] . ').',
				);
			}
			return array(
				'type'              => 'unit_conversion',
				'score'             => 0.93,
				'needs_confirmation' => true,
				'reason'            => 'Mathematical unit conversion of the range: ' . self::candidate_text( $query ) . ' ≡ ' . self::candidate_text( $reference ) . ' (1 in = 25.4 mm, 1 cm = 10 mm). Conversion only, not a commercial standard equivalence.',
			);
		}
		if ( count( $query['parts'] ) !== count( $reference['parts'] ) ) {
			return null;
		}
		if ( $query['key'] === $reference['key'] ) {
			if ( self::same_units( $query['parts'], $reference['parts'] ) ) {
				return array(
					'type'              => 'exact_normalized',
					'score'             => 0.97,
					'needs_confirmation' => false,
					'reason'            => 'Exact size match after normalisation: ' . self::candidate_text( $query ) . ' ≡ ' . self::candidate_text( $reference ) . ' (same canonical key ' . $query['key'] . ').',
				);
			}
			return array(
				'type'              => 'unit_conversion',
				'score'             => 0.93,
				'needs_confirmation' => true,
				'reason'            => 'Mathematical unit conversion: ' . self::candidate_text( $query ) . ' ≡ ' . self::candidate_text( $reference ) . ' (1 in = 25.4 mm, 1 cm = 10 mm). Conversion only, not a commercial/standard equivalence.',
			);
		}
		// Rounded-nominal fallback (asymmetric: metric query vs inch catalog row).
		$any_diff = false;
		$any_near = false;
		$max_diff = 0.0;
		foreach ( $query['parts'] as $i => $qp ) {
			$rp = $reference['parts'][ $i ];
			if ( ! empty( $qp['is_thread'] ) ) {
				continue;
			}
			$qmm = isset( $qp['value_mm'] ) ? $qp['value_mm'] : null;
			$rmm = isset( $rp['value_mm'] ) ? $rp['value_mm'] : null;
			if ( null === $qmm || null === $rmm ) {
				return null;
			}
			$diff = abs( (float) $qmm - (float) $rmm );
			if ( $diff <= 1e-6 && $qp['unit'] === $rp['unit'] ) {
				continue;
			}
			$any_diff = true;
			if ( $diff > $max_diff ) {
				$max_diff = $diff;
			}
			$query_is_metric = in_array( $qp['unit'], array( 'mm', 'cm' ), true );
			if ( ! ( $query_is_metric && 'inch' === $rp['unit'] ) ) {
				return null;
			}
			if ( $diff > $tolerance + 1e-9 ) {
				return null;
			}
			$any_near = true;
		}
		if ( ! $any_diff || ! $any_near ) {
			return null;
		}
		return array(
			'type'              => 'near_nominal',
			'score'             => 0.78,
			'needs_confirmation' => true,
			'reason'            => 'Rounded-nominal proximity: ' . self::candidate_text( $query ) . ' ≈ ' . self::candidate_text( $reference ) . ' (largest difference ' . self::format_number( $max_diff ) . ' mm, tolerance ' . self::format_number( $tolerance ) . ' mm). mm/cm query → inch catalog row fallback only; search hint, NOT an official or commercial equivalence. Confirm with the customer.',
		);
	}

	/**
	 * Point-inside-listed-range coverage (always needs confirmation).
	 *
	 * @param array<string,mixed> $query     Query candidate.
	 * @param array<string,mixed> $reference Reference candidate.
	 * @return array<string,mixed>|null
	 */
	protected static function range_coverage( $query, $reference ) {
		if ( ( ! empty( $query['is_range'] ) ) === ( ! empty( $reference['is_range'] ) ) ) {
			return null;
		}
		$range = ! empty( $query['is_range'] ) ? $query : $reference;
		$point = ! empty( $query['is_range'] ) ? $reference : $query;
		if ( count( $point['parts'] ) !== count( $range['parts'] ) || count( $range['parts'] ) !== count( $range['range_to_parts'] ) ) {
			return null;
		}
		if ( ! self::threads_compatible( $point['parts'], $range['parts'] ) || ! self::threads_compatible( $range['range_to_parts'], $range['parts'] ) ) {
			return null;
		}
		if ( ! self::orientations_compatible( $point['parts'], $range['parts'], true ) || ! self::orientations_compatible( $range['range_to_parts'], $range['parts'], true ) ) {
			return null;
		}
		foreach ( $point['parts'] as $i => $pp ) {
			if ( ! empty( $pp['is_thread'] ) || ! empty( $range['parts'][ $i ]['is_thread'] ) || ! empty( $range['range_to_parts'][ $i ]['is_thread'] ) ) {
				return null;
			}
			$pm = isset( $pp['value_mm'] ) ? $pp['value_mm'] : null;
			$a  = isset( $range['parts'][ $i ]['value_mm'] ) ? $range['parts'][ $i ]['value_mm'] : null;
			$b  = isset( $range['range_to_parts'][ $i ]['value_mm'] ) ? $range['range_to_parts'][ $i ]['value_mm'] : null;
			if ( null === $pm || null === $a || null === $b ) {
				return null;
			}
			$low  = min( (float) $a, (float) $b ) - 1e-6;
			$high = max( (float) $a, (float) $b ) + 1e-6;
			if ( (float) $pm < $low || (float) $pm > $high ) {
				return null;
			}
		}
		return array(
			'type'              => 'range_cover',
			'score'             => 0.62,
			'needs_confirmation' => true,
			'reason'            => 'Listed size range covers the requested size: ' . $point['key'] . ' is inside ' . $range['key'] . '. The catalog range row is kept verbatim; confirm the exact branch/end size before ordering.',
		);
	}

	/**
	 * Evaluate one reference row against a non-ambiguous query.
	 *
	 * @param array<string,mixed> $parsed Query parse result.
	 * @param array<string,mixed> $entry  Group entry.
	 * @param float               $tolerance Tolerance.
	 * @return array{exact:array<string,mixed>|null,range:array<string,mixed>|null}
	 */
	protected static function evaluate_reference( $parsed, $entry, $tolerance ) {
		$ref_parsed = $entry['parsed'];
		if ( ! self::qualifiers_compatible( $parsed['qualifiers'], $ref_parsed['qualifiers'], true ) ) {
			return array( 'exact' => null, 'range' => null );
		}
		$best_exact = null;
		$best_range = null;
		foreach ( $parsed['candidates'] as $qc ) {
			foreach ( $ref_parsed['candidates'] as $rc ) {
				$tier = self::tier_pair( $qc, $rc, $tolerance );
				if ( null !== $tier && ( null === $best_exact || $tier['score'] > $best_exact['score'] ) ) {
					$best_exact = $tier;
				}
				$range = self::range_coverage( $qc, $rc );
				if ( null !== $range && ( null === $best_range || $range['score'] > $best_range['score'] ) ) {
					$best_range = $range;
				}
			}
		}
		return array( 'exact' => $best_exact, 'range' => $best_range );
	}

	/**
	 * Compact reference summary stored inside `size_info.match.reference`.
	 *
	 * @param array<string,mixed> $row Reference row.
	 * @return array<string,mixed>
	 */
	protected static function reference_summary( $row ) {
		$keys = array( 'brand_id', 'category_id', 'category_title', 'variant_id', 'variant_code', 'raw_size', 'normalized_key', 'kind', 'measurement_type', 'status', 'confidence', 'confidence_label', 'flags', 'dn', 'nps', 'od', 'standard_reference', 'source_ref' );
		$out  = array();
		foreach ( $keys as $key ) {
			if ( ! array_key_exists( $key, $row ) ) {
				continue;
			}
			$out[ $key ] = $row[ $key ];
		}
		$out['source_ref'] = isset( $out['source_ref'] ) ? (string) $out['source_ref'] : '';
		return $out;
	}

	/**
	 * Compact candidate list for metadata (primary reading first).
	 *
	 * @param array<string,mixed> $parsed Parse result.
	 * @return array<int,array<string,mixed>>
	 */
	protected static function compact_candidates( $parsed ) {
		$out = array();
		foreach ( $parsed['candidates'] as $candidate ) {
			if ( count( $out ) >= self::MAX_CANDIDATES_SHOWN ) {
				break;
			}
			$out[] = array(
				'key'        => (string) $candidate['key'],
				'kind'       => (string) $candidate['kind'],
				'unit'       => (string) $candidate['unit'],
				'value'      => null === $candidate['value'] ? null : (float) $candidate['value'],
				'value_mm'   => null === $candidate['value_mm'] ? null : (float) $candidate['value_mm'],
				'confidence' => round( (float) $candidate['confidence'], 3 ),
				'reason'     => (string) $candidate['reason'],
			);
		}
		return $out;
	}

	/* ---------------------------------------------------------------------
	 * Import analysis
	 * ------------------------------------------------------------------ */

	/**
	 * Analyse one imported size row against the shared reference.
	 *
	 * Only an exact raw or an exact normalised match inside the same
	 * brand+category is auto-mapped (`auto_mapped=true`). Mathematical unit
	 * conversions, near-nominal hints and range coverage are returned as
	 * needs-confirmation hints (`auto_mapped=false`). Ambiguous and
	 * out-of-catalog sizes are never mapped and keep the raw input.
	 *
	 * @param mixed  $raw            Raw size cell (already cleaned/truncated by the importer).
	 * @param string $brand          Brand slug of the import.
	 * @param string $category_id    Category id of the row.
	 * @param string $variant_id     Variant id of the row (optional; used for mismatch detection).
	 * @param string $category_title Category title of the row (optional).
	 * @return array<string,mixed>
	 */
	public static function analyze( $raw, $brand, $category_id, $variant_id = '', $category_title = '' ) {
		$raw          = is_scalar( $raw ) ? (string) $raw : '';
		$category_id  = is_scalar( $category_id ) ? (string) $category_id : '';
		$variant_id   = is_scalar( $variant_id ) ? (string) $variant_id : '';
		$brand_input  = is_scalar( $brand ) ? (string) $brand : '';
		$brand_key    = self::canonical_brand_id( $brand_input );
		$parsed       = self::parse( $raw, $brand_key, $category_id, $category_title );
		$classify     = self::reference_classify( $parsed, $brand_key, $category_id );
		$flags        = $classify['flags'];
		$reference    = self::load_reference();
		$ref_available = false;
		$group         = array( 'entries' => array(), 'by_variant' => array(), 'by_raw' => array() );
		if ( null !== $brand_key ) {
			if ( ! empty( $reference['available'] ) ) {
				$group = self::get_group( $brand_key, $category_id );
				if ( ! empty( $group['entries'] ) ) {
					$ref_available = true;
				} elseif ( isset( $reference['brands'][ $brand_key ] ) ) {
					$flags[] = 'category_not_in_reference';
				} else {
					$flags[] = 'brand_not_in_reference';
				}
			} else {
				$flags[] = 'size_reference_unavailable';
			}
		} else {
			$flags[] = 'brand_not_in_reference';
		}

		$match_type     = null;
		$match_score    = null;
		$match_reason   = '';
		$match_ref      = null;
		$match_count    = 0;
		$needs_confirm  = false;
		$auto_mapped    = false;
		$review_status  = '';
		$custom         = false;
		$mismatch       = false;

		$variant_entry = ( $variant_id !== '' && isset( $group['by_variant'][ $variant_id ] ) ) ? $group['by_variant'][ $variant_id ] : null;
		if ( null !== $variant_entry ) {
			// Same variant id in the reference group: flag only when the
			// imported size is not the same normalised size (different key,
			// qualifier or orientation). Surface variants such as `25` vs
			// `25 mm` or `2/5` vs `2.5"` are the same size.
			$vparsed = $variant_entry['parsed'];
			if ( $vparsed['normalized_key'] !== $parsed['normalized_key'] ) {
				$mismatch = true;
			} elseif ( ! self::qualifiers_compatible( $parsed['qualifiers'], $vparsed['qualifiers'], true ) ) {
				$mismatch = true;
			} else {
				$pc = isset( $parsed['candidates'][0] ) ? $parsed['candidates'][0] : null;
				$vc = isset( $vparsed['candidates'][0] ) ? $vparsed['candidates'][0] : null;
				if ( is_array( $pc ) && is_array( $vc ) ) {
					if ( ! self::threads_compatible( $pc['parts'], $vc['parts'] ) || ! self::orientations_compatible( $pc['parts'], $vc['parts'], true ) ) {
						$mismatch = true;
					}
				}
			}
		}

		if ( ! empty( $parsed['ambiguous'] ) ) {
			$review_status = 'ambiguous';
		} else {
			// 1) Exact raw string first (after light normalisation).
			$exact_raw = isset( $group['by_raw'][ $parsed['normalized'] ] ) ? $group['by_raw'][ $parsed['normalized'] ] : array();
			if ( ! empty( $exact_raw ) ) {
				$match_type  = 'exact_raw';
				$match_score = 1.0;
				$chosen      = $exact_raw[0];
				if ( $variant_id !== '' ) {
					foreach ( $exact_raw as $cand ) {
						if ( isset( $cand['reference']['variant_id'] ) && (string) $cand['reference']['variant_id'] === $variant_id ) {
							$chosen = $cand;
							break;
						}
					}
				}
				$match_ref    = $chosen['reference'];
				$match_count  = count( $exact_raw );
				$match_reason = 'Exact catalog size string "' . (string) $chosen['reference']['raw_size'] . '" in ' . $category_id . ' (normalised comparison); original input preserved.';
				$auto_mapped  = true;
			} elseif ( ! in_array( $parsed['kind'], array( 'branch_count', 'model_or_text', 'unknown' ), true ) && ! empty( $group['entries'] ) ) {
				// 2) Exact normalised / mathematical conversion / range cover / near nominal.
				$exact_rows = array();
				$range_rows = array();
				$near_rows  = array();
				foreach ( $group['entries'] as $entry ) {
					$eval = self::evaluate_reference( $parsed, $entry, self::NEAR_NOMINAL_TOLERANCE_MM );
					if ( null !== $eval['exact'] ) {
						if ( 'near_nominal' === $eval['exact']['type'] ) {
							$near_rows[] = array( 'entry' => $entry, 'tier' => $eval['exact'] );
						} else {
							$exact_rows[] = array( 'entry' => $entry, 'tier' => $eval['exact'] );
						}
					}
					if ( null !== $eval['range'] ) {
						$range_rows[] = array( 'entry' => $entry, 'tier' => $eval['range'] );
					}
				}
				$pick = null;
				if ( ! empty( $exact_rows ) ) {
					$pick = self::pick_best_row( $exact_rows, $variant_id );
				} elseif ( ! empty( $range_rows ) ) {
					$pick = self::pick_best_row( $range_rows, $variant_id );
				} elseif ( ! empty( $near_rows ) ) {
					$pick = self::pick_best_row( $near_rows, $variant_id );
				}
				if ( null !== $pick ) {
					$match_type   = $pick['tier']['type'];
					$match_score  = $pick['tier']['score'];
					$match_reason = $pick['tier']['reason'];
					$match_ref    = $pick['entry']['reference'];
					$match_count  = 'exact_raw' === $match_type ? 1 : $pick['count'];
					if ( 'exact_normalized' === $match_type ) {
						$auto_mapped = true;
					} elseif ( 'unit_conversion' === $match_type ) {
						$needs_confirm = true;
						$flags[]       = 'unit_conversion_math_only';
					} elseif ( 'near_nominal' === $match_type ) {
						$needs_confirm = true;
						$flags[]       = 'near_nominal_heuristic';
					} elseif ( 'range_cover' === $match_type ) {
						$needs_confirm = true;
						$flags[]       = 'range_cover_confirmation';
					}
				}
			}
		}

		// Flags/status contributed by the matched reference row and row identity.
		$ref_needs_review = false;
		if ( is_array( $match_ref ) ) {
			$ref_flags = isset( $match_ref['flags'] ) && is_array( $match_ref['flags'] ) ? $match_ref['flags'] : array();
			foreach ( $ref_flags as $f ) {
				$flags[] = (string) $f;
			}
			$ref_status       = isset( $match_ref['status'] ) ? (string) $match_ref['status'] : '';
			$ref_needs_review = '' !== $ref_status && 'parsed_from_catalog' !== $ref_status;
			if ( $ref_needs_review ) {
				$flags[] = 'reference_row_needs_review';
			}
			if ( $mismatch ) {
				$flags[] = 'variant_reference_raw_size_mismatch';
			}
		} elseif ( $mismatch ) {
			$flags[] = 'variant_reference_raw_size_mismatch';
		}
		$flag_trigger = ! empty( array_intersect( $flags, self::REVIEW_FLAGS ) );

		if ( '' === $review_status ) {
			if ( null !== $match_type && in_array( $match_type, array( 'exact_raw', 'exact_normalized' ), true ) ) {
				$review_status = ( $ref_needs_review || $flag_trigger || $mismatch ) ? 'matched_needs_review' : 'matched';
				$auto_mapped   = true;
			} elseif ( null !== $match_type && in_array( $match_type, array( 'unit_conversion', 'near_nominal', 'range_cover' ), true ) ) {
				$review_status = 'needs_confirmation';
				$needs_confirm = true;
				$auto_mapped   = false;
			} elseif ( in_array( $parsed['kind'], array( 'branch_count', 'model_or_text' ), true ) || in_array( $parsed['measurement_type'], array( 'branch_count', 'model_or_non_dimensional' ), true ) ) {
				$review_status = 'non_dimensional';
				$flags[]       = 'non_dimensional_value';
				$custom        = false;
			} elseif ( 'unknown' === $parsed['kind'] || 'unknown' === $parsed['measurement_type'] ) {
				$review_status = 'unparsed';
				$flags[]       = 'unparsed_size';
				$custom        = false;
			} else {
				$review_status = 'out_of_catalog';
				$flags[]       = 'out_of_catalog';
				$custom        = true;
			}
		}

		$flags = array_values( array_unique( $flags ) );
		sort( $flags, SORT_STRING );
		$needs_review = ( 'matched' !== $review_status );
		$hybrid       = in_array( 'mixed_unit_combo', $flags, true );

		// Standard metadata: reference rows always carry unknown DN/NPS/OD.
		$standard = self::default_standard();
		if ( isset( $parsed['standard'] ) && is_array( $parsed['standard'] ) ) {
			$standard = array_merge( $standard, $parsed['standard'] );
		}
		if ( is_array( $match_ref ) ) {
			// Keep an explicit printed designation from the input (e.g. `NPS 1`);
			// only fill still-unknown slots from the reference row. Reference
			// rows currently carry unknown DN/NPS/OD, so nothing is inferred.
			if ( self::UNKNOWN_STANDARD === $standard['dn'] ) {
				$standard['dn'] = isset( $match_ref['dn'] ) ? (string) $match_ref['dn'] : self::UNKNOWN_STANDARD;
			}
			if ( self::UNKNOWN_STANDARD === $standard['nps'] ) {
				$standard['nps'] = isset( $match_ref['nps'] ) ? (string) $match_ref['nps'] : self::UNKNOWN_STANDARD;
			}
			if ( self::UNKNOWN_STANDARD === $standard['od'] ) {
				$standard['od'] = isset( $match_ref['od'] ) ? (string) $match_ref['od'] : self::UNKNOWN_STANDARD;
			}
			$standard['reference'] = isset( $match_ref['standard_reference'] ) ? (string) $match_ref['standard_reference'] : self::STANDARD_REFERENCE_NOTE;
		}
		$standard['equivalence_claim'] = 'none';

		$match = null;
		if ( null !== $match_type && is_array( $match_ref ) ) {
			$match = array(
				'type'               => $match_type,
				'score'              => (float) $match_score,
				'auto_mapped'        => $auto_mapped,
				'needs_confirmation' => $needs_confirm,
				'reason'             => (string) $match_reason,
				'match_count'        => (int) $match_count,
				'reference'          => self::reference_summary( $match_ref ),
			);
			if ( $mismatch ) {
				$match['variant_mismatch'] = true;
			}
		}

		$parts          = array();
		foreach ( $parsed['parts'] as $p ) {
			$parts[] = $p;
		}
		$range_to_parts = array();
		foreach ( $parsed['range_to_parts'] as $p ) {
			$range_to_parts[] = $p;
		}

		$info = array(
			'raw'                 => $raw,
			'normalized'          => (string) $parsed['normalized'],
			'key'                 => (string) $parsed['normalized_key'],
			'kind'                => (string) $parsed['kind'],
			'unit'                => (string) $parsed['unit'],
			'value'               => null === $parsed['value'] ? null : (float) $parsed['value'],
			'value_mm'            => null === $parsed['value_mm'] ? null : (float) $parsed['value_mm'],
			'hybrid'              => $hybrid,
			'measurement_type'    => (string) $parsed['measurement_type'],
			'confidence'          => round( (float) $parsed['confidence'], 3 ),
			'confidence_label'    => self::confidence_label( $parsed['confidence'] ),
			'ambiguous'           => ! empty( $parsed['ambiguous'] ),
			'ambiguity_note'      => $parsed['ambiguity_note'],
			'candidates'          => self::compact_candidates( $parsed ),
			'candidates_truncated' => count( $parsed['candidates'] ) > self::MAX_CANDIDATES_SHOWN,
			'parts'               => $parts,
			'range_to_parts'      => $range_to_parts,
			'qualifiers'          => $parsed['qualifiers'],
			'flags'               => $flags,
			'match'               => $match,
			'review_status'       => $review_status,
			'needs_review'        => $needs_review,
			'needs_confirmation'  => $needs_confirm,
			'auto_mapped'         => $auto_mapped,
			'custom'              => $custom,
			'reference_available' => $ref_available,
			'standard'            => $standard,
		);
		return $info;
	}

	/**
	 * Pick the best reference row among evaluated rows.
	 *
	 * @param array<int,array<string,mixed>> $rows       Evaluated rows `{entry,tier}`.
	 * @param string                         $variant_id Imported variant id.
	 * @return array<string,mixed>|null `{entry,tier,count}`
	 */
	protected static function pick_best_row( $rows, $variant_id ) {
		if ( empty( $rows ) ) {
			return null;
		}
		$best             = null;
		$best_same_variant = false;
		$counts           = array();
		foreach ( $rows as $row ) {
			$type = (string) $row['tier']['type'];
			$counts[ $type ] = isset( $counts[ $type ] ) ? $counts[ $type ] + 1 : 1;
		}
		foreach ( $rows as $row ) {
			$same_variant = $variant_id !== '' && isset( $row['entry']['reference']['variant_id'] ) && (string) $row['entry']['reference']['variant_id'] === $variant_id;
			$better       = false;
			if ( null === $best ) {
				$better = true;
			} elseif ( $row['tier']['score'] > $best['tier']['score'] ) {
				$better = true;
			} elseif ( $row['tier']['score'] === $best['tier']['score'] && $same_variant && ! $best_same_variant ) {
				$better = true;
			}
			if ( $better ) {
				$best              = $row;
				$best_same_variant = $same_variant;
			}
		}
		if ( null === $best ) {
			return null;
		}
		$best['count'] = isset( $counts[ $best['tier']['type'] ] ) ? $counts[ $best['tier']['type'] ] : 1;
		return $best;
	}

	/**
	 * Warning descriptor for a flagged size row (null when matched cleanly).
	 *
	 * @param array<string,mixed> $info    Result of analyze().
	 * @param int                 $row_num 1-based import row number.
	 * @return array{row:int,column:string,code:string,message:string}|null
	 */
	public static function review_warning( $info, $row_num ) {
		if ( ! is_array( $info ) || empty( $info['needs_review'] ) ) {
			return null;
		}
		$row_num = (int) $row_num;
		$size    = isset( $info['raw'] ) ? (string) $info['raw'] : '';
		$status  = isset( $info['review_status'] ) ? (string) $info['review_status'] : '';
		$match   = isset( $info['match'] ) && is_array( $info['match'] ) ? $info['match'] : null;
		$type    = null !== $match && isset( $match['type'] ) ? (string) $match['type'] : '';
		$ref_raw = ( null !== $match && isset( $match['reference']['raw_size'] ) ) ? (string) $match['reference']['raw_size'] : '';
		$ref_vid = ( null !== $match && isset( $match['reference']['variant_id'] ) ) ? (string) $match['reference']['variant_id'] : '';
		$flags   = isset( $info['flags'] ) && is_array( $info['flags'] ) ? implode( ', ', $info['flags'] ) : '';

		if ( 'ambiguous' === $status ) {
			$keys = array();
			if ( isset( $info['candidates'] ) && is_array( $info['candidates'] ) ) {
				foreach ( $info['candidates'] as $c ) {
					if ( isset( $c['key'] ) ) {
						$keys[] = (string) $c['key'];
					}
				}
			}
			return array(
				'row'     => $row_num,
				'column'  => 'size',
				'code'    => 'size_ambiguous',
				'message' => 'سایز «' . $size . '» در ردیف ' . $row_num . ' مبهم است (خوانش‌های ممکن: ' . implode( ' / ', $keys ) . '). هیچ خوانشی خودکار انتخاب یا به محصول رسمی نگاشت نشد؛ متن اصلی حفظ شد و بازبینی مدیر لازم است.',
			);
		}
		if ( 'needs_confirmation' === $status ) {
			if ( 'unit_conversion' === $type ) {
				$msg = 'سایز «' . $size . '» در ردیف ' . $row_num . ' فقط یک تبدیل ریاضی واحد است (1 in = 25.4 mm) و معادل تجاری یا NPS نیست؛ ردیف مرجع «' . $ref_raw . '» فقط به‌عنوان راهنمای ریاضی ذکر شد، خودکار نگاشت نشد و نیاز به تأیید دارد.';
			} elseif ( 'near_nominal' === $type ) {
				$msg = 'سایز «' . $size . '» در ردیف ' . $row_num . ' فقط نزدیک‌ترین سایز اسمی (تقریبی با تلورانس ۰٫۵ میلی‌متر؛ ردیف «' . $ref_raw . '») است؛ معادل رسمی/تجاری نیست، خودکار نگاشت نشد و نیاز به تأیید دارد.';
			} else {
				$msg = 'سایز «' . $size . '» در ردیف ' . $row_num . ' داخل بازهٔ سایز «' . $ref_raw . '» است؛ بازه دقیق نیست، خودکار نگاشت نشد و نیاز به تأیید دارد.';
			}
			return array( 'row' => $row_num, 'column' => 'size', 'code' => 'size_needs_confirmation', 'message' => $msg );
		}
		if ( 'out_of_catalog' === $status ) {
			$extra = empty( $info['reference_available'] ) ? ' (برند/دسته در مرجع مشترک سایز موجود نیست)' : '';
			return array(
				'row'     => $row_num,
				'column'  => 'size',
				'code'    => 'size_out_of_catalog',
				'message' => 'سایز «' . $size . '» در ردیف ' . $row_num . ' در مرجع مشترک این برند/دسته یافت نشد' . $extra . '؛ به‌عنوان سایز سفارشی (خارج از کاتالوگ) برای بازبینی علامت‌گذاری شد، متن اصلی حفظ شد و به هیچ محصول رسمی نگاشت خودکار نشد.',
			);
		}
		if ( 'non_dimensional' === $status ) {
			return array(
				'row'     => $row_num,
				'column'  => 'size',
				'code'    => 'size_non_dimensional',
				'message' => 'سایز «' . $size . '» در ردیف ' . $row_num . ' یک اندازهٔ قطری/ابعادی نیست (شمارندهٔ شاخه، نام مدل یا متن آزاد)؛ متن اصلی حفظ شد و به هیچ قطر لوله/اتصال نگاشت نشد.',
			);
		}
		if ( 'unparsed' === $status ) {
			return array(
				'row'     => $row_num,
				'column'  => 'size',
				'code'    => 'size_unparsed',
				'message' => 'سایز «' . $size . '» در ردیف ' . $row_num . ' با موتور سایز قابل تفسیر نبود؛ به‌عنوان متن آزاد/سفارشی حفظ شد و به هیچ محصول رسمی نگاشت نشد.',
			);
		}
		// matched_needs_review.
		$mismatch = $match && ! empty( $match['variant_mismatch'] );
		return array(
			'row'     => $row_num,
			'column'  => 'size',
			'code'    => 'size_needs_review',
			'message' => 'سایز «' . $size . '» در ردیف ' . $row_num . ' با ردیف مرجع رسمی «' . $ref_raw . '»' . ( '' !== $ref_vid ? ' (' . $ref_vid . ')' : '' ) . ' تطبیق یافت اما نیازمند بازبینی است' . ( $mismatch ? '؛ متن سایز با سایز مرجع همین کد کالا یکسان نیست' : '' ) . ( '' !== $flags ? '؛ پرچم‌ها: ' . $flags : '' ) . '.',
		);
	}
}
