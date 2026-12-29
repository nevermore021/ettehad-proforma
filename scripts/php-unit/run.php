<?php
/**
 * Pure-PHP unit tests for Azin Proforma V2 helpers (no WordPress needed).
 *
 * Run:  C:\dev\tools\php81\php.exe scripts/php-unit/run.php
 * Exits non-zero when any assertion fails.
 *
 * Covers: invoice rounding helpers (half-up, overflow-safe), CSV parsing,
 * XLSX parsing (ZipArchive + DOMDocument), header aliases, price validation,
 * duplicate detection, size/unit validation, catalog building + diff,
 * SMS provider bridge, OTP delivery summary, HMAC verify tokens, user
 * reports/lab, V3 update manifest, and the PHP size engine (shared reference
 * parity, CSV/XLSX import metadata, review flags and CSV export round-trip).
 */

require_once __DIR__ . '/bootstrap.php';

$GLOBALS['azin_test_results'] = array( 'pass' => 0, 'fail' => 0 );

function azin_check( $name, $condition, $detail = '' ) {
	if ( $condition ) {
		++$GLOBALS['azin_test_results']['pass'];
		echo "PASS  {$name}\n";
	} else {
		++$GLOBALS['azin_test_results']['fail'];
		echo "FAIL  {$name}" . ( '' !== $detail ? " — {$detail}" : '' ) . "\n";
	}
}

function azin_eq( $name, $actual, $expected ) {
	$ok = $actual === $expected;
	azin_check( $name, $ok, $ok ? '' : 'expected ' . var_export( $expected, true ) . ', got ' . var_export( $actual, true ) );
}

function azin_has_error( $errors, $code, $row = null ) {
	foreach ( $errors as $error ) {
		if ( ( isset( $error['code'] ) ? $error['code'] : '' ) !== $code ) {
			continue;
		}
		if ( null === $row || ( isset( $error['row'] ) && (int) $error['row'] === (int) $row ) ) {
			return true;
		}
	}
	return false;
}

function azin_error_codes( $errors ) {
	return array_values( array_map( static function ( $e ) {
		return isset( $e['code'] ) ? $e['code'] : '';
	}, $errors ) );
}

function azin_base_catalog() {
	return array(
		'brand_id'   => 'unit-brand',
		'version'    => 'old',
		'categories' => array(
			array(
				'id'       => 'pipe',
				'title'    => 'لوله مانیسمان',
				'unit'     => 'عدد',
				'columns'  => array(
					array( 'key' => 'light', 'label' => 'سبک' ),
					array( 'key' => 'heavy', 'label' => 'سنگین' ),
				),
				'variants' => array(
					array( 'id' => 'pipe-1', 'size' => '2/5', 'bag_count' => 10, 'prices' => array( 'light' => 45000, 'heavy' => 120000 ) ),
					array( 'id' => 'pipe-old', 'size' => '3', 'prices' => array( 'light' => 1, 'heavy' => 2 ) ),
				),
			),
		),
	);
}

echo "== Rounding (invoice money helpers) ==\n";

$pct_cases = array(
	array( 105, 10, 11 ),
	array( 101, 50, 51 ),
	array( 999, 33, 330 ),
	array( 0, 50, 0 ),
	array( 9000000000000000, 100, 9000000000000000 ),
	array( 9000000000000000, 1, 90000000000000 ),
);
foreach ( $pct_cases as $case ) {
	azin_eq( "round_percent_of_amount({$case[0]}, {$case[1]}) half-up", Azin_Invoices::round_percent_of_amount( $case[0], $case[1] ), $case[2] );
}
$bps_cases = array(
	array( 12345, 1000, 1235 ),
	array( 1, 5000, 1 ),
	array( 3, 5000, 2 ),
	array( 0, 9000, 0 ),
	array( 9000000000000000, 9000, 8100000000000000 ),
	array( 9000000000000000, 10000, 9000000000000000 ),
);
foreach ( $bps_cases as $case ) {
	azin_eq( "round_bps_of_amount({$case[0]}, {$case[1]}) half-up", Azin_Invoices::round_bps_of_amount( $case[0], $case[1] ), $case[2] );
}
$rounding_ok = true;
for ( $i = 0; $i < 2000; $i++ ) {
	$amount  = ( $i * 7919 ) % 1000000;
	$percent = $i % 101;
	$bps     = ( $i * 37 ) % 10001;
	if ( Azin_Invoices::round_percent_of_amount( $amount, $percent ) !== intdiv( $amount * $percent + 50, 100 ) ) {
		$rounding_ok = false;
		break;
	}
	if ( Azin_Invoices::round_bps_of_amount( $amount, $bps ) !== intdiv( $amount * $bps + 5000, 10000 ) ) {
		$rounding_ok = false;
		break;
	}
}
azin_check( 'rounding helpers match independent integer formula for 2000 vectors', $rounding_ok );
azin_check( 'large bps rounding does not overflow 64-bit', Azin_Invoices::round_bps_of_amount( 9000000000000000, 9000 ) === 8100000000000000 );

echo "\n== Price normalization ==\n";

azin_eq( 'Persian digits + thousands separator', Azin_Price_Versions::normalize_price( '۴۷٬۰۰۰' ), 47000 );
azin_eq( 'ASCII comma + spaces', Azin_Price_Versions::normalize_price( ' 1,250,000 ' ), 1250000 );
azin_eq( 'integral numeric string', Azin_Price_Versions::normalize_price( '47000.0' ), 47000 );
azin_eq( 'scientific notation from Excel', Azin_Price_Versions::normalize_price( '4.7E+4' ), 47000 );
azin_eq( 'zero is a valid non-negative price', Azin_Price_Versions::normalize_price( '0' ), 0 );
azin_eq( 'negative price rejected', Azin_Price_Versions::normalize_price( '-5' ), null );
azin_eq( 'fractional price rejected', Azin_Price_Versions::normalize_price( '47000.5' ), null );
azin_eq( 'currency word rejected', Azin_Price_Versions::normalize_price( '47000 تومان' ), null );
azin_eq( 'decimal comma rejected instead of becoming 470005', Azin_Price_Versions::normalize_price( '47000,5' ), null );
azin_eq( 'malformed thousands grouping rejected', Azin_Price_Versions::normalize_price( '4,70,000' ), null );
azin_eq( 'empty price rejected', Azin_Price_Versions::normalize_price( '  ' ), null );
azin_eq( 'too-large price rejected', Azin_Price_Versions::normalize_price( '99999999999999999' ), null );

echo "\n== Size/unit validation ==\n";

azin_check( 'size 2/5 preserved', Azin_Price_Versions::normalize_size( ' 2/5 ' ) === '2/5' );
azin_check( 'size 2" preserved', Azin_Price_Versions::normalize_size( '2"' ) === '2"' );
azin_check( 'empty size invalid', ! Azin_Price_Versions::size_is_valid( ' ' ) );
azin_check( 'size > 100 chars invalid', ! Azin_Price_Versions::size_is_valid( str_repeat( 'a', 101 ) ) );
azin_check( 'size 100 chars valid', Azin_Price_Versions::size_is_valid( str_repeat( 'a', 100 ) ) );
azin_check( 'empty unit defaults to عدد', Azin_Price_Versions::normalize_unit( '' ) === 'عدد' );
azin_check( 'unit trimmed', Azin_Price_Versions::normalize_unit( ' متر ' ) === 'متر' );
azin_check( 'unit 50 chars valid', Azin_Price_Versions::unit_is_valid( str_repeat( 'a', 50 ) ) );
azin_check( 'unit 51 chars invalid', ! Azin_Price_Versions::unit_is_valid( str_repeat( 'a', 51 ) ) );

echo "\n== Header aliases and price-column mapping ==\n";

$mapped = Azin_Price_Versions::map_headers(
	array( 'کد دسته', 'نام دسته', 'کد کالا', 'نام کالا', 'سایز', 'واحد', 'قیمت سبک', 'قیمت سنگین', 'ستون ناشناخته' )
);
azin_check( 'Persian headers map to canonical columns', 0 === $mapped['columns']['category_id'] && 1 === $mapped['columns']['category_title'] && 2 === $mapped['columns']['variant_id'] && 3 === $mapped['columns']['title'] && 4 === $mapped['columns']['size'] && 5 === $mapped['columns']['unit'] );
azin_check( 'Persian price columns become descriptors', 2 === count( $mapped['prices'] ) && 'سبک' === $mapped['prices'][0]['label'] && 'سنگین' === $mapped['prices'][1]['label'] && empty( $mapped['prices'][0]['generic'] ) );
azin_check( 'unknown header reported', in_array( 'ستون ناشناخته', $mapped['unknown'], true ) );
$base_for_map = azin_base_catalog()['categories'][0];
$resolved = Azin_Price_Versions::resolve_price_columns( $mapped['prices'], $base_for_map );
azin_check( 'Persian labels resolve to existing price keys', empty( $resolved['errors'] ) && 'light' === $resolved['columns'][0]['key'] && 'heavy' === $resolved['columns'][1]['key'] );

$mapped2 = Azin_Price_Versions::map_headers( array( 'category_id', 'variant_id', 'size', 'unit', 'price', 'price_light', 'price_heavy' ) );
azin_check( 'default price + price_* descriptors', 3 === count( $mapped2['prices'] ) && ! empty( $mapped2['prices'][0]['generic'] ) && 'light' === $mapped2['prices'][1]['key_hint'] );
$resolved2 = Azin_Price_Versions::resolve_price_columns( $mapped2['prices'], $base_for_map );
azin_check( 'hint keys light/heavy, generic price maps to unit_price for multi-column category', 3 === count( $resolved2['columns'] ) && 'unit_price' === $resolved2['columns'][0]['key'] && 'light' === $resolved2['columns'][1]['key'] && 'heavy' === $resolved2['columns'][2]['key'] );

$single_base = array( 'columns' => array( array( 'key' => 'unit_price', 'label' => 'قیمت واحد (تومان)' ) ) );
$resolved3 = Azin_Price_Versions::resolve_price_columns( Azin_Price_Versions::map_headers( array( 'قیمت' ) )['prices'], $single_base );
azin_check( 'generic price maps to the single existing column key', 'unit_price' === $resolved3['columns'][0]['key'] && 'قیمت واحد (تومان)' === $resolved3['columns'][0]['label'] );

$dup_price = Azin_Price_Versions::resolve_price_columns( Azin_Price_Versions::map_headers( array( 'price_light', 'price light' ) )['prices'] );
azin_check( 'two price columns resolving to same key are rejected', azin_has_error( $dup_price['errors'], 'duplicate_price_column' ) );

$dup_header = Azin_Price_Versions::map_headers( array( 'price', 'قیمت' ) );
azin_check( 'duplicate canonical header rejected', azin_has_error( $dup_header['errors'], 'duplicate_header' ) );

echo "\n== CSV parsing ==\n";

$csv = "category_id,category_title,variant_id,title,size,spec,description,unit,bag_count,price_light,price_heavy\n"
	. "pipe,لوله مانیسمان,pipe-1,لوله مانیسمان ۲,2/5,SCH40,توضیح تست,عدد,10,\"۴۷٬۰۰۰\",120000\n"
	. "pipe,لوله مانیسمان,pipe-2,لوله مانیسمان ۳,3,SCH40,,عدد,,\"۷۲٬۰۰۰\",160000\n";
$parsed = Azin_Price_Versions::parse_csv_text( $csv );
azin_check( 'CSV parsed into header + 2 rows', is_array( $parsed ) && 11 === count( $parsed['header'] ) && 2 === count( $parsed['data'] ) && 2 === $parsed['data'][0]['row'] && 3 === $parsed['data'][1]['row'] );
$semi = Azin_Price_Versions::parse_csv_text( "a;b;c\n1;2;3\n" );
azin_check( 'semicolon delimiter detected', is_array( $semi ) && ';' === $semi['meta']['delimiter'] && array( '1', '2', '3' ) === $semi['data'][0]['cells'] );
$bom = Azin_Price_Versions::parse_csv_text( "\xEF\xBB\xBF" . "category_id,variant_id\n" );
azin_check( 'UTF-8 BOM stripped', is_array( $bom ) && 'category_id' === $bom['header'][0] );

echo "\n== Import plan: validation + diff + catalog ==\n";

$base = azin_base_catalog();
$plan = Azin_Price_Versions::build_import_plan(
	'unit-brand',
	$parsed['header'],
	$parsed['data'],
	$base,
	array( 'version' => 'v2', 'list_no' => 'PL-TEST', 'source_date' => '1405/08/10', 'brand_name' => 'برند تست' )
);
azin_check( 'valid CSV plan is ok', true === $plan['ok'], 'errors: ' . implode( ',', azin_error_codes( $plan['errors'] ) ) );
if ( true === $plan['ok'] ) {
	azin_eq( 'summary rows', $plan['summary']['rows'], 2 );
	azin_eq( 'summary categories', $plan['summary']['categories'], 1 );
	azin_eq( 'summary variants', $plan['summary']['variants'], 2 );
	azin_eq( 'summary changed (price changes on existing variants)', $plan['summary']['changed'], 1 );
	azin_eq( 'summary added', $plan['summary']['added'], 1 );
	azin_eq( 'summary removed', $plan['summary']['removed'], 1 );
	azin_eq( 'summary changed_prices count', $plan['summary']['changed_prices'], 5 );
	$first = $plan['first_rows'][0];
	azin_check( 'first row normalized (unit/prices/title)', 'pipe-1' === $first['variant_id'] && 'عدد' === $first['unit'] && 'لوله مانیسمان ۲' === $first['title'] && 47000 === $first['prices']['light'] && 120000 === $first['prices']['heavy'] );
	$cat = $plan['catalog']['categories'][0];
	azin_check( 'catalog category keeps existing metadata + new columns', 'لوله مانیسمان' === $cat['title'] && 'عدد' === $cat['unit'] && 2 === count( $cat['columns'] ) && 'light' === $cat['columns'][0]['key'] && 'سبک' === $cat['columns'][0]['label'] );
	$variants = array();
	foreach ( $cat['variants'] as $v ) {
		$variants[ $v['id'] ] = $v;
	}
	azin_check( 'removed variant absent, added + existing present', ! isset( $variants['pipe-old'] ) && isset( $variants['pipe-1'], $variants['pipe-2'] ) );
	azin_check( 'existing variant metadata preserved, price updated', 10 === $variants['pipe-1']['bag_count'] && 'SCH40' === $variants['pipe-1']['spec'] && 47000 === $variants['pipe-1']['prices']['light'] && 120000 === $variants['pipe-1']['prices']['heavy'] && 'لوله مانیسمان ۲' === $variants['pipe-1']['title'] );
	$change = null;
	foreach ( $plan['changed_prices'] as $c ) {
		if ( 'pipe-1' === $c['variant_id'] && 'light' === $c['price_key'] ) {
			$change = $c;
		}
	}
	azin_check( 'changed_prices lists old/new for pipe-1 light', is_array( $change ) && 45000 === $change['old'] && 47000 === $change['new'] );
	azin_check( 'catalog version/list metadata + source hash context', 'v2' === $plan['catalog']['version'] && 'PL-TEST' === $plan['catalog']['list_no'] && 'verified_published_list' === $plan['catalog']['verification_status'] );
}

$bad_rows = array(
	array( 'row' => 2, 'cells' => array( 'c', 'v1', '1', 'عدد', '47000' ) ),
	array( 'row' => 3, 'cells' => array( 'c', 'v2', '2', 'عدد', '-5' ) ),
	array( 'row' => 4, 'cells' => array( 'c', 'v3', '3', 'عدد', '47000.5' ) ),
	array( 'row' => 5, 'cells' => array( 'c', 'v4', '4', 'عدد', '' ) ),
	array( 'row' => 6, 'cells' => array( 'c', 'v1', '1', 'عدد', '47000' ) ),
	array( 'row' => 7, 'cells' => array( 'c', 'v5', '', 'عدد', '100' ) ),
	array( 'row' => 8, 'cells' => array( 'c', 'v6', '6', str_repeat( 'x', 51 ), '100' ) ),
	array( 'row' => 9, 'cells' => array( '', 'v7', '7', 'عدد', '100' ) ),
	array( 'row' => 10, 'cells' => array( 'c', 'v8', '8', 'واحد دیگر', '100' ) ),
);
$bad_plan = Azin_Price_Versions::build_import_plan( 'unit-brand', array( 'category_id', 'variant_id', 'size', 'unit', 'price' ), $bad_rows, null, array( 'version' => 'bad' ) );
azin_check( 'invalid rows make plan not ok and no catalog', false === $bad_plan['ok'] && null === $bad_plan['catalog'] );
foreach ( array( 'invalid_price', 'missing_price', 'duplicate_variant', 'invalid_size', 'invalid_unit', 'invalid_category_id', 'inconsistent_unit' ) as $code ) {
	azin_check( "error code present: {$code}", azin_has_error( $bad_plan['errors'], $code ), implode( ',', azin_error_codes( $bad_plan['errors'] ) ) );
}
azin_check( 'invalid_price reported on rows 3 and 4', azin_has_error( $bad_plan['errors'], 'invalid_price', 3 ) && azin_has_error( $bad_plan['errors'], 'invalid_price', 4 ) );

$missing_plan = Azin_Price_Versions::build_import_plan( 'unit-brand', array( 'category_id', 'variant_id' ), array(), null, array() );
azin_check( 'missing size + price columns rejected', azin_has_error( $missing_plan['errors'], 'missing_required_column' ) && azin_has_error( $missing_plan['errors'], 'missing_price_column' ) );

$generic_plan = Azin_Price_Versions::build_import_plan(
	'unit-brand',
	array( 'category_id', 'variant_id', 'size', 'price' ),
	array(
		array( 'row' => 2, 'cells' => array( 'pipe', 'pipe-1', '2/5', '50000' ) ),
		array( 'row' => 3, 'cells' => array( 'pipe', 'pipe-2', '3', '60000' ) ),
	),
	$base,
	array( 'version' => 'generic' )
);
$generic_ok = true === $generic_plan['ok'] && 'unit_price' === $generic_plan['catalog']['categories'][0]['columns'][0]['key'] && 50000 === $generic_plan['catalog']['categories'][0]['variants'][0]['prices']['unit_price'] && 1 === $generic_plan['summary']['changed'] && 1 === $generic_plan['summary']['added'] && 1 === $generic_plan['summary']['removed'];
azin_check( 'generic price column replaces multi-column prices with unit_price (add/change/remove counted)', $generic_ok, 'errors: ' . implode( ',', azin_error_codes( $generic_plan['errors'] ) ) );

$unit_default = Azin_Price_Versions::build_import_plan(
	'unit-brand',
	array( 'category_id', 'variant_id', 'size', 'price' ),
	array( array( 'row' => 2, 'cells' => array( 'newcat', 'n1', '1in', '1000' ) ) ),
	null,
	array( 'version' => 'u' )
);
azin_check( 'new category without unit/title defaults with warnings', true === $unit_default['ok'] && 'عدد' === $unit_default['catalog']['categories'][0]['unit'] && 'newcat' === $unit_default['catalog']['categories'][0]['title'] && azin_has_error( $unit_default['warnings'], 'unit_defaulted' ) && azin_has_error( $unit_default['warnings'], 'category_title_defaulted' ) );

echo "\n== PDF rejection / long-format rows ==\n";

$pdf = Azin_Price_Versions::read_source( "%PDF-1.7\n1 0 obj\n", null );
azin_check( 'pasted PDF binary -> azin_pdf_import_unsupported', is_wp_error( $pdf ) && 'azin_pdf_import_unsupported' === $pdf->get_error_code() );
$tmp_pdf = tempnam( sys_get_temp_dir(), 'azin-pdf-' );
file_put_contents( $tmp_pdf, "%PDF-1.4\n%%EOF\n" );
$pdf_file = Azin_Price_Versions::read_source( '', array( 'name' => 'list.pdf', 'tmp_name' => $tmp_pdf, 'error' => UPLOAD_ERR_OK, 'size' => filesize( $tmp_pdf ) ) );
@unlink( $tmp_pdf );
azin_check( 'uploaded PDF file -> azin_pdf_import_unsupported', is_wp_error( $pdf_file ) && 'azin_pdf_import_unsupported' === $pdf_file->get_error_code() );

$long_rows = array(
	array( 'row' => 2, 'cells' => array( 'pipe', 'pipe-1', '2/5', 'light', 'سبک', '45000' ) ),
	array( 'row' => 3, 'cells' => array( 'pipe', 'pipe-1', '2/5', 'heavy', 'سنگین', '120000' ) ),
	array( 'row' => 4, 'cells' => array( 'pipe', 'pipe-2', '3', 'light', 'سبک', '72000' ) ),
);
$long_plan = Azin_Price_Versions::build_import_plan(
	'unit-brand',
	array( 'category_id', 'variant_id', 'size', 'price_key', 'price_label', 'price' ),
	$long_rows,
	azin_base_catalog(),
	array( 'version' => 'long' )
);
azin_check( 'long format plan ok and merges price keys per variant', true === $long_plan['ok'], 'errors: ' . implode( ',', azin_error_codes( $long_plan['errors'] ) ) );
if ( true === $long_plan['ok'] ) {
	$lv = array();
	foreach ( $long_plan['catalog']['categories'][0]['variants'] as $v ) {
		$lv[ $v['id'] ] = $v;
	}
	azin_check( 'long format maps keys/labels and merges prices', array( 'light' => 45000, 'heavy' => 120000 ) === $lv['pipe-1']['prices'] && 'سبک' === $long_plan['catalog']['categories'][0]['columns'][0]['label'] );
}
$long_dup = Azin_Price_Versions::build_import_plan(
	'unit-brand',
	array( 'category_id', 'variant_id', 'size', 'price_key', 'price' ),
	array(
		array( 'row' => 2, 'cells' => array( 'pipe', 'pipe-1', '2/5', 'light', '45000' ) ),
		array( 'row' => 3, 'cells' => array( 'pipe', 'pipe-1', '2/5', 'light', '47000' ) ),
	),
	azin_base_catalog(),
	array( 'version' => 'long-dup' )
);
azin_check( 'long format duplicate price key rejected', azin_has_error( $long_dup['errors'], 'duplicate_price' ) );

echo "\n== \"*\" = no price / on request (null) ==\n";

azin_check( 'is_no_price_marker: bare * and * with whitespace', Azin_Price_Versions::is_no_price_marker( '*' ) && Azin_Price_Versions::is_no_price_marker( ' * ' ) );
azin_check( 'is_no_price_marker: empty / numeric / array are NOT markers', ! Azin_Price_Versions::is_no_price_marker( '' ) && ! Azin_Price_Versions::is_no_price_marker( '45000' ) && ! Azin_Price_Versions::is_no_price_marker( array( '*' ) ) );

// Long format: `*` keeps the key with a null amount; an empty cell is still invalid_price.
$star_long = Azin_Price_Versions::build_import_plan(
	'unit-brand',
	array( 'category_id', 'variant_id', 'size', 'price_key', 'price' ),
	array(
		array( 'row' => 2, 'cells' => array( 'pipe', 'pipe-1', '2/5', 'light', '45000' ) ),
		array( 'row' => 3, 'cells' => array( 'pipe', 'pipe-1', '2/5', 'heavy', '*' ) ),
		array( 'row' => 4, 'cells' => array( 'pipe', 'pipe-3', '4', 'light', '*' ) ),
		array( 'row' => 5, 'cells' => array( 'pipe', 'pipe-3', '4', 'heavy', '*' ) ),
	),
	azin_base_catalog(),
	array( 'version' => 'star-long' )
);
azin_check( 'long: plan with * is ok', true === $star_long['ok'], 'errors: ' . implode( ',', azin_error_codes( $star_long['errors'] ) ) );
if ( true === $star_long['ok'] ) {
	$sv = array();
	foreach ( $star_long['catalog']['categories'][0]['variants'] as $v ) {
		$sv[ $v['id'] ] = $v;
	}
	azin_check( 'long: * becomes null (not 0) and the key is kept', array_key_exists( 'heavy', $sv['pipe-1']['prices'] ) && null === $sv['pipe-1']['prices']['heavy'] && 45000 === $sv['pipe-1']['prices']['light'] );
	azin_check( 'long: variant with only * prices is kept (all-null, not removed)', isset( $sv['pipe-3'] ) && array( 'light' => null, 'heavy' => null ) === $sv['pipe-3']['prices'] );
}
$empty_long = Azin_Price_Versions::build_import_plan(
	'unit-brand',
	array( 'category_id', 'variant_id', 'size', 'price_key', 'price' ),
	array( array( 'row' => 2, 'cells' => array( 'pipe', 'pipe-1', '2/5', 'light', '' ) ) ),
	azin_base_catalog(),
	array( 'version' => 'empty-long' )
);
azin_check( 'long: empty price cell is still rejected (invalid_price)', false === $empty_long['ok'] && azin_has_error( $empty_long['errors'], 'invalid_price' ) );
$dup_star = Azin_Price_Versions::build_import_plan(
	'unit-brand',
	array( 'category_id', 'variant_id', 'size', 'price_key', 'price' ),
	array(
		array( 'row' => 2, 'cells' => array( 'pipe', 'pipe-1', '2/5', 'light', '*' ) ),
		array( 'row' => 3, 'cells' => array( 'pipe', 'pipe-1', '2/5', 'light', '*' ) ),
	),
	azin_base_catalog(),
	array( 'version' => 'dup-star' )
);
azin_check( 'long: duplicate key with * rows is still rejected (duplicate_price)', azin_has_error( $dup_star['errors'], 'duplicate_price' ) );

// Wide format: `*` keeps the column with null; empty is still missing_price.
$star_wide = Azin_Price_Versions::build_import_plan(
	'unit-brand',
	array( 'category_id', 'variant_id', 'size', 'price_light', 'price_heavy' ),
	array(
		array( 'row' => 2, 'cells' => array( 'pipe', 'pipe-1', '2/5', '45000', '*' ) ),
		array( 'row' => 3, 'cells' => array( 'pipe', 'pipe-3', '4', '*', '*' ) ),
	),
	azin_base_catalog(),
	array( 'version' => 'star-wide' )
);
azin_check( 'wide: plan with * is ok', true === $star_wide['ok'], 'errors: ' . implode( ',', azin_error_codes( $star_wide['errors'] ) ) );
if ( true === $star_wide['ok'] ) {
	$wv = array();
	foreach ( $star_wide['catalog']['categories'][0]['variants'] as $v ) {
		$wv[ $v['id'] ] = $v;
	}
	azin_check( 'wide: * becomes null (not 0) and the column is kept', 45000 === $wv['pipe-1']['prices']['light'] && null === $wv['pipe-1']['prices']['heavy'] && array( 'light' => null, 'heavy' => null ) === $wv['pipe-3']['prices'] );
}
$empty_wide = Azin_Price_Versions::build_import_plan(
	'unit-brand',
	array( 'category_id', 'variant_id', 'size', 'price_light', 'price_heavy' ),
	array( array( 'row' => 2, 'cells' => array( 'pipe', 'pipe-1', '2/5', '45000', '' ) ) ),
	azin_base_catalog(),
	array( 'version' => 'empty-wide' )
);
azin_check( 'wide: empty price cell is still rejected (missing_price)', false === $empty_wide['ok'] && azin_has_error( $empty_wide['errors'], 'missing_price' ) );

echo "\n== XLSX parsing (ZipArchive + DOMDocument) ==\n";

function azin_make_xlsx() {
	$tmp = tempnam( sys_get_temp_dir(), 'azin-unit-xlsx-' );
	$zip = new ZipArchive();
	$zip->open( $tmp, ZipArchive::OVERWRITE );
	$zip->addFromString(
		'xl/workbook.xml',
		'<?xml version="1.0" encoding="UTF-8"?><workbook xmlns="http://schemas.openxmlformats.org/spreadsheetml/2006/main" xmlns:r="http://schemas.openxmlformats.org/officeDocument/2006/relationships"><sheets><sheet name="Prices" sheetId="1" r:id="rId1"/></sheets></workbook>'
	);
	$zip->addFromString(
		'xl/_rels/workbook.xml.rels',
		'<?xml version="1.0" encoding="UTF-8"?><Relationships xmlns="http://schemas.openxmlformats.org/package/2006/relationships"><Relationship Id="rId1" Type="http://schemas.openxmlformats.org/officeDocument/2006/relationships/worksheet" Target="worksheets/sheet1.xml"/></Relationships>'
	);
	$zip->addFromString(
		'xl/sharedStrings.xml',
		'<?xml version="1.0" encoding="UTF-8"?><sst xmlns="http://schemas.openxmlformats.org/spreadsheetml/2006/main" count="3" uniqueCount="3"><si><t>xls-cat</t></si><si><t>عدد</t></si><si><t>Test item</t></si></sst>'
	);
	$sheet = '<?xml version="1.0" encoding="UTF-8"?><worksheet xmlns="http://schemas.openxmlformats.org/spreadsheetml/2006/main"><sheetData>'
		. '<row r="1"><c r="A1" t="inlineStr"><is><t>category_id</t></is></c><c r="B1" t="inlineStr"><is><t>variant_id</t></is></c><c r="C1" t="inlineStr"><is><t>size</t></is></c><c r="D1" t="inlineStr"><is><t>unit</t></is></c><c r="E1" t="inlineStr"><is><t>price</t></is></c><c r="F1" t="inlineStr"><is><t>title</t></is></c></row>'
		. '<row r="2"><c r="A2" t="s"><v>0</v></c><c r="B2" t="inlineStr"><is><t>x-1</t></is></c><c r="C2" t="inlineStr"><is><t>2/5</t></is></c><c r="D2" t="s"><v>1</v></c><c r="E2"><v>47000</v></c><c r="F2" t="s"><v>2</v></c></row>'
		. '<row r="4"><c r="A4" t="s"><v>0</v></c><c r="B4" t="inlineStr"><is><t>x-2</t></is></c><c r="C4" t="inlineStr"><is><t>3</t></is></c><c r="D4" t="s"><v>1</v></c><c r="E4" t="inlineStr"><is><t>۷۲٬۰۰۰</t></is></c></row>'
		. '</sheetData></worksheet>';
	$zip->addFromString( 'xl/worksheets/sheet1.xml', $sheet );
	$zip->close();
	$bytes = file_get_contents( $tmp );
	@unlink( $tmp );
	return $bytes;
}

/**
 * Build a minimal XLSX (inline strings only) from a header + cell rows.
 *
 * @param array<int,mixed>        $header Header cells.
 * @param array<int,array<int,mixed>> $rows Data rows (cells).
 * @param string                  $sheet_name Worksheet name.
 * @return string XLSX bytes.
 */
function azin_make_xlsx_from_rows( $header, $rows, $sheet_name = 'Sizes' ) {
	$tmp = tempnam( sys_get_temp_dir(), 'azin-unit-xlsx-' );
	$zip = new ZipArchive();
	$zip->open( $tmp, ZipArchive::OVERWRITE );
	$esc = static function ( $value ) {
		return htmlspecialchars( (string) $value, ENT_QUOTES | ENT_XML1, 'UTF-8' );
	};
	$zip->addFromString(
		'xl/workbook.xml',
		'<?xml version="1.0" encoding="UTF-8"?><workbook xmlns="http://schemas.openxmlformats.org/spreadsheetml/2006/main" xmlns:r="http://schemas.openxmlformats.org/officeDocument/2006/relationships"><sheets><sheet name="' . $esc( $sheet_name ) . '" sheetId="1" r:id="rId1"/></sheets></workbook>'
	);
	$zip->addFromString(
		'xl/_rels/workbook.xml.rels',
		'<?xml version="1.0" encoding="UTF-8"?><Relationships xmlns="http://schemas.openxmlformats.org/package/2006/relationships"><Relationship Id="rId1" Type="http://schemas.openxmlformats.org/officeDocument/2006/relationships/worksheet" Target="worksheets/sheet1.xml"/></Relationships>'
	);
	$all = array_merge( array( array_values( $header ) ), array_map( 'array_values', $rows ) );
	$sheet = '<?xml version="1.0" encoding="UTF-8"?><worksheet xmlns="http://schemas.openxmlformats.org/spreadsheetml/2006/main"><sheetData>';
	foreach ( $all as $r_idx => $cells ) {
		$rn = $r_idx + 1;
		$sheet .= '<row r="' . $rn . '">';
		foreach ( $cells as $c_idx => $value ) {
			$n = (int) $c_idx + 1;
			$letters = '';
			while ( $n > 0 ) {
				$rem = ( $n - 1 ) % 26;
				$letters = chr( 65 + $rem ) . $letters;
				$n = intdiv( $n - 1, 26 );
			}
			$sheet .= '<c r="' . $letters . $rn . '" t="inlineStr"><is><t xml:space="preserve">' . $esc( $value ) . '</t></is></c>';
		}
		$sheet .= '</row>';
	}
	$sheet .= '</sheetData></worksheet>';
	$zip->addFromString( 'xl/worksheets/sheet1.xml', $sheet );
	$zip->close();
	$bytes = file_get_contents( $tmp );
	@unlink( $tmp );
	return $bytes;
}

$xlsx_bytes = azin_make_xlsx();
$xlsx = Azin_Price_Versions::parse_xlsx_bytes( $xlsx_bytes );
azin_check( 'XLSX parsed (header + 2 data rows, sparse row 4)', is_array( $xlsx ) && 6 === count( $xlsx['header'] ) && 2 === count( $xlsx['data'] ) && 2 === $xlsx['data'][0]['row'] && 4 === $xlsx['data'][1]['row'] && 'Prices' === $xlsx['meta']['sheet'] );
if ( is_array( $xlsx ) ) {
	azin_check( 'XLSX shared/inline/numeric cells read', 'xls-cat' === $xlsx['data'][0]['cells'][0] && 'x-1' === $xlsx['data'][0]['cells'][1] && '2/5' === $xlsx['data'][0]['cells'][2] && 'عدد' === $xlsx['data'][0]['cells'][3] && '47000' === $xlsx['data'][0]['cells'][4] && 'Test item' === $xlsx['data'][0]['cells'][5] );
	azin_check( 'XLSX Persian numeric price cell read', '۷۲٬۰۰۰' === $xlsx['data'][1]['cells'][4] );
	$xlsx_plan = Azin_Price_Versions::build_import_plan( 'xls-brand', $xlsx['header'], $xlsx['data'], null, array( 'version' => 'xls' ), array( 'format' => 'xlsx', 'sheet' => 'Prices' ) );
	azin_check( 'XLSX plan ok with 2 added variants', true === $xlsx_plan['ok'] && 2 === $xlsx_plan['summary']['added'] && 2 === $xlsx_plan['summary']['variants'], implode( ',', azin_error_codes( $xlsx_plan['errors'] ) ) );
	$xc = $xlsx_plan['catalog']['categories'][0];
	azin_check( 'XLSX catalog: unit_price 47000 + Persian price 72000', 'xls-cat' === $xc['id'] && 47000 === $xc['variants'][0]['prices']['unit_price'] && 72000 === $xc['variants'][1]['prices']['unit_price'] && 'Test item' === $xc['variants'][0]['title'] && '2/5' === $xc['variants'][0]['size'] );
}
$not_xlsx = Azin_Price_Versions::parse_xlsx_bytes( 'not a zip' );
azin_check( 'corrupt XLSX rejected', is_wp_error( $not_xlsx ) && 'azin_xlsx_invalid' === $not_xlsx->get_error_code() );
$unsafe_xlsx = Azin_Price_Versions::load_xml( '<!DOCTYPE x [<!ENTITY a "b">]><x>&a;</x>' );
azin_check( 'XML with DOCTYPE/ENTITY rejected', is_wp_error( $unsafe_xlsx ) && 'azin_xlsx_invalid' === $unsafe_xlsx->get_error_code() );

echo "\n== Size engine: shared reference parity + PHP parser ==\n";

/**
 * Compare two part lists with float tolerance. Optional keys default to null/false.
 *
 * @param array<int,array<string,mixed>> $a Actual parts.
 * @param array<int,array<string,mixed>> $b Expected parts.
 * @return bool
 */
function azin_parts_equal( $a, $b ) {
	if ( count( $a ) !== count( $b ) ) {
		return false;
	}
	foreach ( $a as $i => $p ) {
		foreach ( array( 'text', 'unit', 'source_kind', 'orientation', 'thread', 'kind_hint' ) as $key ) {
			$av = isset( $p[ $key ] ) ? $p[ $key ] : null;
			$bv = isset( $b[ $i ][ $key ] ) ? $b[ $i ][ $key ] : null;
			if ( $av !== $bv ) {
				return false;
			}
		}
		if ( ! empty( $p['is_thread'] ) !== ! empty( $b[ $i ]['is_thread'] ) ) {
			return false;
		}
		if ( ! empty( $p['explicit_unit'] ) !== ! empty( $b[ $i ]['explicit_unit'] ) ) {
			return false;
		}
		foreach ( array( 'value', 'value_mm' ) as $key ) {
			$av = isset( $p[ $key ] ) ? $p[ $key ] : null;
			$bv = isset( $b[ $i ][ $key ] ) ? $b[ $i ][ $key ] : null;
			if ( null === $av || null === $bv ) {
				if ( $av !== $bv ) {
					return false;
				}
			} elseif ( abs( (float) $av - (float) $bv ) > 1e-6 ) {
				return false;
			}
		}
	}
	return true;
}

/**
 * Stable, comparable summary of a size_info array (used for CSV/XLSX parity).
 *
 * @param array<string,mixed> $info Result of Azin_Size::analyze().
 * @return array<string,mixed>
 */
function azin_size_brief( $info ) {
	$m = isset( $info['match'] ) && is_array( $info['match'] ) ? $info['match'] : null;
	return array(
		'key'                => (string) $info['key'],
		'kind'               => (string) $info['kind'],
		'status'             => (string) $info['review_status'],
		'needs_review'       => ! empty( $info['needs_review'] ),
		'needs_confirmation' => ! empty( $info['needs_confirmation'] ),
		'auto_mapped'        => ! empty( $info['auto_mapped'] ),
		'custom'             => ! empty( $info['custom'] ),
		'hybrid'             => ! empty( $info['hybrid'] ),
		'flags'              => $info['flags'],
		'match_type'         => $m ? (string) $m['type'] : '',
		'reference_variant'  => $m && isset( $m['reference']['variant_id'] ) ? (string) $m['reference']['variant_id'] : '',
		'reference_raw'      => $m && isset( $m['reference']['raw_size'] ) ? (string) $m['reference']['raw_size'] : '',
	);
}

$repo_root       = dirname( __DIR__, 2 );
$docs_ref_path   = $repo_root . '/docs/catalog/size_reference.json';
$plugin_ref_path = AZIN_PROFORMA_DIR . 'data/size_reference.json';

azin_check( 'embedded shared reference exists in plugin data/', is_readable( $plugin_ref_path ) );
azin_check( 'embedded size_reference.json is byte-identical to docs/catalog/size_reference.json', is_readable( $docs_ref_path ) && hash_file( 'sha256', $docs_ref_path ) === hash_file( 'sha256', $plugin_ref_path ) );
$ref_meta = Azin_Size::reference_meta();
azin_check( 'reference meta: schema azin.size_reference.v1 / 987 variants / 2026-12-24', ! empty( $ref_meta['available'] ) && 'azin.size_reference.v1' === $ref_meta['schema'] && 987 === (int) $ref_meta['variants'] && '2026-12-24' === $ref_meta['generated_at'] );
azin_check( 'reference meta: azin + iran-ettehad + newpipe brands', in_array( 'azin', $ref_meta['brands'], true ) && in_array( 'iran-ettehad', $ref_meta['brands'], true ) && in_array( 'newpipe', $ref_meta['brands'], true ) );
azin_eq( 'brand aliases canonicalised (unknown brand stays null)', array( 'iran-ettehad', 'azin', null ), array( Azin_Size::canonical_brand_id( 'ایران اتصال' ), Azin_Size::canonical_brand_id( 'آذین' ), Azin_Size::canonical_brand_id( 'unit-brand' ) ) );

$ref_doc       = json_decode( file_get_contents( $docs_ref_path ), true );
$mismatch_key  = 0;
$mismatch_kind = 0;
$mismatch_conf = 0;
$mismatch_part = 0;
$ref_checked   = 0;
foreach ( $ref_doc['references'] as $ref_row ) {
	++$ref_checked;
	$parsed_ref = Azin_Size::parse( (string) $ref_row['raw_size'], (string) $ref_row['brand_id'], (string) $ref_row['category_id'], (string) $ref_row['category_title'] );
	$class_ref  = Azin_Size::reference_classify( $parsed_ref, (string) $ref_row['brand_id'], (string) $ref_row['category_id'] );
	if ( $parsed_ref['normalized_key'] !== $ref_row['normalized_key'] ) {
		++$mismatch_key;
	}
	if ( $parsed_ref['kind'] !== $ref_row['kind'] || $parsed_ref['measurement_type'] !== $ref_row['measurement_type'] || $class_ref['status'] !== $ref_row['status'] || $class_ref['flags'] !== $ref_row['flags'] ) {
		++$mismatch_kind;
	}
	if ( round( (float) $parsed_ref['confidence'], 3 ) !== (float) $ref_row['confidence'] || $parsed_ref['confidence_label'] !== $ref_row['confidence_label'] ) {
		++$mismatch_conf;
	}
	$parts_ok = azin_parts_equal( $parsed_ref['parts'], $ref_row['parts'] );
	if ( $parts_ok && ! empty( $ref_row['range_to_parts'] ) ) {
		$parts_ok = azin_parts_equal( $parsed_ref['range_to_parts'], $ref_row['range_to_parts'] );
	}
	if ( ! $parts_ok ) {
		++$mismatch_part;
	}
}
azin_eq( 'reference rows checked', 987, $ref_checked );
azin_eq( 'PHP parser reproduces all 987 reference keys (0 mismatches)', 0, $mismatch_key );
azin_eq( 'PHP parser reproduces all 987 kind/measurement/status/flags (0 mismatches)', 0, $mismatch_kind );
azin_eq( 'PHP parser reproduces all 987 confidence/labels (0 mismatches)', 0, $mismatch_conf );
azin_eq( 'PHP parser reproduces all 987 parts/range_to_parts (0 mismatches)', 0, $mismatch_part );

// Every official reference row, analysed with its own brand/category/variant,
// must self-map (or stay ambiguous for the one ambiguous_size row) — no official
// row may be misclassified as custom/confirmation.
$self_status   = array();
$self_auto     = 0;
$self_wrong    = 0;
$self_not_ok   = 0;
foreach ( $ref_doc['references'] as $ref_row ) {
	$self = Azin_Size::analyze( (string) $ref_row['raw_size'], (string) $ref_row['brand_id'], (string) $ref_row['category_id'], (string) $ref_row['variant_id'], (string) $ref_row['category_title'] );
	$self_status[ $self['review_status'] ] = isset( $self_status[ $self['review_status'] ] ) ? $self_status[ $self['review_status'] ] + 1 : 1;
	if ( ! empty( $self['auto_mapped'] ) ) {
		++$self_auto;
	}
	if ( in_array( $self['review_status'], array( 'out_of_catalog', 'needs_confirmation', 'non_dimensional', 'unparsed' ), true ) ) {
		++$self_not_ok;
	}
	if ( 'ambiguous' === $self['review_status'] ) {
		if ( 'ambiguous_size' !== $ref_row['status'] ) {
			++$self_wrong;
		}
	} elseif ( empty( $self['match'] ) || (string) $self['match']['reference']['variant_id'] !== (string) $ref_row['variant_id'] || (string) $self['raw'] !== (string) $ref_row['raw_size'] ) {
		++$self_wrong;
	}
}
azin_eq( 'official-row self-analysis: no row falls into out_of_catalog/non_dimensional/unparsed/needs_confirmation', 0, $self_not_ok );
azin_eq( 'official-row self-analysis status mix: matched 846 / matched_needs_review 140 / ambiguous 1', array( 846, 140, 1 ), array( isset( $self_status['matched'] ) ? $self_status['matched'] : 0, isset( $self_status['matched_needs_review'] ) ? $self_status['matched_needs_review'] : 0, isset( $self_status['ambiguous'] ) ? $self_status['ambiguous'] : 0 ) );
azin_eq( '986 non-ambiguous official rows auto-map (needs_confirmation/out_of_catalog never used for them)', 986, $self_auto );
azin_eq( 'every non-ambiguous official row matches its own reference variant and preserves raw size', 0, $self_wrong );

$p = Azin_Size::parse( '2/5', 'iran-ettehad' );
azin_check( 'parse 2/5 (iran-ettehad) = decimal-slash 2.5 inch / mm:63.5', 'mm:63.5' === $p['normalized_key'] && 'nominal_inch' === $p['kind'] && 'inch' === $p['unit'] && false === $p['ambiguous'] && in_array( 'decimal_slash_2_5', $p['flags'], true ) && abs( $p['value'] - 2.5 ) < 1e-9 && abs( $p['value_mm'] - 63.5 ) < 1e-9 && '2/5' === $p['parts'][0]['text'] );

$p = Azin_Size::parse( '۲۵ میلی‌متر' );
azin_check( 'parse ۲۵ میلی‌متر = 25 mm / mm:25', 'mm:25' === $p['normalized_key'] && 'millimetre' === $p['kind'] && abs( $p['value_mm'] - 25.0 ) < 1e-9 && '25 mm' === $p['parts'][0]['text'] && ! empty( $p['parts'][0]['explicit_unit'] ) && 'integer' === $p['parts'][0]['source_kind'] );

$p = Azin_Size::parse( '3/4' );
azin_check( 'bare fraction 3/4 = fraction convention inch / mm:19.05', 'fraction' === $p['kind'] && 'mm:19.05' === $p['normalized_key'] && 'inch' === $p['unit'] && false === $p['ambiguous'] );
$p = Azin_Size::parse( '3/4"' );
azin_check( '3/4" = explicit nominal inch / mm:19.05', 'nominal_inch' === $p['kind'] && 'mm:19.05' === $p['normalized_key'] && ! empty( $p['parts'][0]['explicit_unit'] ) );
$p = Azin_Size::parse( '1 1/2"' );
azin_check( 'mixed number 1 1/2" = 1.5 inch / mm:38.1', 'nominal_inch' === $p['kind'] && 'mm:38.1' === $p['normalized_key'] && abs( $p['value'] - 1.5 ) < 1e-9 && 'mixedNumber' === $p['parts'][0]['source_kind'] );

$p = Azin_Size::parse( '۲٫۵ سانت' );
azin_check( 'parse ۲٫۵ سانت = 2.5 cm / mm:25 (mathematical)', 'cm' === $p['unit'] && 'centimetre' === $p['kind'] && 'mm:25' === $p['normalized_key'] && abs( $p['value_mm'] - 25.0 ) < 1e-9 );
$p = Azin_Size::parse( 'یک و نیم اینچ' );
azin_check( 'Persian number words یک و نیم اینچ = 1.5 inch / mm:38.1', 'nominal_inch' === $p['kind'] && 'mm:38.1' === $p['normalized_key'] && abs( $p['value'] - 1.5 ) < 1e-9 );

$p = Azin_Size::parse( '20×1/2' );
azin_check( 'hybrid 20×1/2 = mm:20*mm:12.7, combo + mixed_unit_combo, not ambiguous', 'combo' === $p['kind'] && 'mm:20*mm:12.7' === $p['normalized_key'] && false === $p['ambiguous'] && in_array( 'mixed_unit_combo', $p['flags'], true ) );
$p = Azin_Size::parse( '20' );
azin_check( 'bare 20 without brand is ambiguous (mm:20 vs mm:508)', true === $p['ambiguous'] && 'ambiguous' === $p['kind'] && in_array( 'ambiguous_unit', $p['flags'], true ) && array( 'mm:20', 'mm:508' ) === array_map( static function ( $c ) { return $c['key']; }, $p['candidates'] ) );
$p = Azin_Size::parse( '20', 'azin' );
azin_check( 'bare 20 with azin context = mm:20 (not ambiguous)', 'mm:20' === $p['normalized_key'] && false === $p['ambiguous'] );
$p = Azin_Size::parse( '2/5', 'unit-brand' );
azin_check( '2/5 without known brand is ambiguous (63.5 vs 10.16 mm)', true === $p['ambiguous'] && array( 'mm:63.5', 'mm:10.16' ) === array_map( static function ( $c ) { return $c['key']; }, $p['candidates'] ) && in_array( 'two_fifth_ambiguous', $p['flags'], true ) );
$p = Azin_Size::parse( '4*110', 'azin' );
azin_check( '4*110 (azin) ambiguous: 4in×110mm preferred vs 4mm×110mm, flagged', true === $p['ambiguous'] && 'mm:101.6*mm:110' === $p['normalized_key'] && array( 'mm:101.6*mm:110', 'mm:4*mm:110' ) === array_map( static function ( $c ) { return $c['key']; }, $p['candidates'] ) && in_array( 'raw_missing_inch_mark_pdf_confirms', $p['flags'], true ) && in_array( 'mixed_unit_combo', $p['flags'], true ) );

$dn = Azin_Size::parse( 'DN25' );
$dn2 = Azin_Size::parse( 'DN 25' );
$dn3 = Azin_Size::parse( 'dn-25' );
azin_check( 'DN25/DN 25/dn-25 = nominal_dn / dn:25 with no mm value', 'dn:25' === $dn['normalized_key'] && 'nominal_dn' === $dn['kind'] && null === $dn['value_mm'] && array( 'dn_designation' ) === $dn['flags'] && $dn['normalized_key'] === $dn2['normalized_key'] && $dn['normalized_key'] === $dn3['normalized_key'] && abs( $dn['value'] - 25.0 ) < 1e-9 );
azin_check( 'DN25 is never converted to mm:25 / mm:25.4 / 1 inch', 'dn:25' === $dn['normalized_key'] && 'mm:25' !== $dn['normalized_key'] && 'mm:25.4' !== $dn['normalized_key'] && 'mm:25' === Azin_Size::parse( '25 mm' )['normalized_key'] && 'mm:25.4' === Azin_Size::parse( '1"' )['normalized_key'] && 'nominal_dn' === $dn['kind'] );
azin_check( 'DN metadata: dn echoed (DN25), nps/od unknown, equivalence_claim none', 'DN25' === $dn['standard']['dn'] && 'unknown' === $dn['standard']['nps'] && 'unknown' === $dn['standard']['od'] && 'none' === $dn['standard']['equivalence_claim'] );
$nps = Azin_Size::parse( 'NPS 1' );
azin_check( 'NPS 1 = nominal inch 1 / mm:25.4 (mathematical), no DN claim', 'mm:25.4' === $nps['normalized_key'] && 'nominal_inch' === $nps['kind'] && 'inch' === $nps['unit'] && abs( $nps['value'] - 1.0 ) < 1e-9 && in_array( 'nps_designation', $nps['flags'], true ) );
azin_check( 'NPS 1 metadata: nps echoed (NPS 1), dn/od unknown, equivalence_claim none', 'NPS 1' === $nps['standard']['nps'] && 'unknown' === $nps['standard']['dn'] && 'unknown' === $nps['standard']['od'] && 'none' === $nps['standard']['equivalence_claim'] );

$p = Azin_Size::parse( '5"*1" تا 5"*4"', 'iran-ettehad' );
azin_check( 'range 5"*1" تا 5"*4" keeps both endpoints, kind range', 'range' === $p['kind'] && 'range[mm:127*mm:25.4..mm:127*mm:101.6]' === $p['normalized_key'] && true === $p['is_range'] && 'range_envelope' === $p['measurement_type'] && in_array( 'range_envelope', $p['flags'], true ) );
$p = Azin_Size::parse( 'M10*1"', 'newpipe', 'manifold-cap-airvent' );
azin_check( 'M10*1" = thread:m10*mm:25.4 combo; thread is not a bore', 'thread:m10*mm:25.4' === $p['normalized_key'] && 'combo' === $p['kind'] && in_array( 'thread_designation', $p['flags'], true ) && true === $p['parts'][0]['is_thread'] && 'unknown' === $p['parts'][0]['unit'] && null === $p['parts'][0]['value_mm'] );
$p = Azin_Size::parse( '2b' );
azin_check( '2b = branch_count / branch:2, not a pipe diameter', 'branch:2' === $p['normalized_key'] && 'branch_count' === $p['kind'] && 'branch_count' === $p['measurement_type'] && in_array( 'branch_count_not_a_size', $p['flags'], true ) );
$p = Azin_Size::parse( 'TF-6' );
azin_check( 'TF-6 = model_or_text / model:tf-6', 'model:tf-6' === $p['normalized_key'] && 'model_or_text' === $p['kind'] && 'model_or_non_dimensional' === $p['measurement_type'] && in_array( 'non_dimensional_value', $p['flags'], true ) );
$p = Azin_Size::parse( 'آبی' );
azin_check( 'آبی = model_or_text / text:آبی (never dropped)', 'text:آبی' === $p['normalized_key'] && 'model_or_text' === $p['kind'] && 'model_or_non_dimensional' === $p['measurement_type'] );
$p = Azin_Size::parse( '' );
azin_check( 'empty size = unknown, empty_input, confidence 0', 'unknown:' === $p['normalized_key'] && 'unknown' === $p['kind'] && in_array( 'empty_input', $p['flags'], true ) && 0.0 === (float) $p['confidence'] );
$p = Azin_Size::parse( '500 mm', 'azin' );
azin_check( '500 mm flagged length_or_dimension (not a nominal bore)', 'mm:500' === $p['normalized_key'] && 'length_or_dimension' === $p['measurement_type'] && in_array( 'length_dimension_suspected', $p['flags'], true ) );
$p = Azin_Size::parse( '1/2" (طول توپیچ 25mm)' );
azin_check( 'parenthetical length qualifier parsed (type length, 25 mm)', 1 === count( $p['qualifiers'] ) && 'length' === $p['qualifiers'][0]['type'] && 'mm' === $p['qualifiers'][0]['unit'] && abs( $p['qualifiers'][0]['value'] - 25.0 ) < 1e-9 && 'mm:12.7' === $p['normalized_key'] );
$p = Azin_Size::parse( '1/2" توپیچ * 3/4" روپیچ (طرح B)' );
azin_check( 'orientations + (طرح B) preserved on parts/qualifier', 'mm:12.7*mm:19.05' === $p['normalized_key'] && 'male_thread' === $p['parts'][0]['orientation'] && 'female_thread' === $p['parts'][1]['orientation'] && 'series' === $p['qualifiers'][0]['type'] && 'B' === $p['qualifiers'][0]['label'] );
$p = Azin_Size::parse( '9-12', 'newpipe' );
azin_check( '9-12 with newpipe context = mm range 9..12', 'range' === $p['kind'] && 'range[mm:9..mm:12]' === $p['normalized_key'] && false === $p['ambiguous'] );
azin_eq( 'formatSizeNumber semantics (4 decimals, trailing zeros stripped)', array( '19.05', '25.4', '0.3', '0', '1000', '63.5' ), array( Azin_Size::format_number( 19.049999999999997 ), Azin_Size::format_number( 25.4 ), Azin_Size::format_number( 0.1 + 0.2 ), Azin_Size::format_number( -0.00001 ), Azin_Size::format_number( 1000 ), Azin_Size::format_number( 2.5 * 25.4 ) ) );
azin_eq( 'confidence labels high/medium/low thresholds', array( 'high', 'medium', 'medium', 'low' ), array( Azin_Size::confidence_label( 0.8 ), Azin_Size::confidence_label( 0.79 ), Azin_Size::confidence_label( 0.6 ), Azin_Size::confidence_label( 0.59 ) ) );

echo "\n== Size engine: no-false-equivalence analysis against shared reference ==\n";

$no_equiv = static function ( $info ) {
	return is_array( $info ) && isset( $info['standard'] ) && 'none' === $info['standard']['equivalence_claim'] && 'unknown' === $info['standard']['od'] && false !== strpos( (string) $info['standard']['reference'], 'need source-PDF confirmation' ) && '' !== (string) $info['standard']['reference'];
};

// Exact metric (mm) and inch rows are auto-mapped inside brand+category only.
$i = Azin_Size::analyze( '2/5', 'iran-ettehad', 'cap', 'cap-2-5', 'کپ' );
azin_check( '2/5 in iran cap/cap-2-5: exact_raw matched + auto_mapped, no review', 'matched' === $i['review_status'] && true === $i['auto_mapped'] && false === $i['needs_review'] && 'exact_raw' === $i['match']['type'] && 'cap-2-5' === $i['match']['reference']['variant_id'] && 'mm:63.5' === $i['key'] && '2/5' === $i['raw'] );
azin_check( 'exact matched row: no equivalence claim, DN/NPS/OD unknown', $no_equiv( $i ) && 'unknown' === $i['standard']['dn'] && 'unknown' === $i['standard']['nps'] );
$i = Azin_Size::analyze( '25 mm', 'newpipe', 'pipe-pex-al-pex', 'pipe-pex-al-pex-813121025' );
azin_check( 'metric 25 mm vs ref raw 25 (same mm unit): exact_normalized matched', 'matched' === $i['review_status'] && true === $i['auto_mapped'] && 'exact_normalized' === $i['match']['type'] && 'mm:25' === $i['key'] && 'pipe-pex-al-pex-813121025' === $i['match']['reference']['variant_id'] );
$i = Azin_Size::analyze( '1"', 'newpipe', 'threaded-female-socket', 'threaded-female-socket-855121106' );
azin_check( 'inch 1" is nominal_inch with mathematical value_mm 25.4, exact_raw', 'nominal_inch' === $i['kind'] && 'mm:25.4' === $i['key'] && abs( $i['value_mm'] - 25.4 ) < 1e-9 && 'exact_raw' === $i['match']['type'] && true === $i['auto_mapped'] && 'threaded-female-socket-855121106' === $i['match']['reference']['variant_id'] );
azin_check( 'inch 1" row: no NPS/DN/OD or commercial equivalence asserted', $no_equiv( $i ) && 'unknown' === $i['standard']['dn'] && 'unknown' === $i['standard']['nps'] );

// Mathematical unit conversion / near-nominal / range are hints only.
$i = Azin_Size::analyze( '25.4 mm', 'newpipe', 'threaded-female-socket' );
azin_check( '25.4 mm vs 1" = unit_conversion, needs_confirmation, NOT auto-mapped', 'needs_confirmation' === $i['review_status'] && true === $i['needs_confirmation'] && true === $i['needs_review'] && false === $i['auto_mapped'] && false === $i['custom'] && 'unit_conversion' === $i['match']['type'] && 'threaded-female-socket-855121106' === $i['match']['reference']['variant_id'] && 'mm:25.4' === $i['key'] && in_array( 'unit_conversion_math_only', $i['flags'], true ) );
azin_check( 'unit_conversion is labelled math-only and claims no NPS equivalence', $no_equiv( $i ) && 'unknown' === $i['standard']['dn'] && 'unknown' === $i['standard']['nps'] && false === $i['match']['auto_mapped'] && true === $i['match']['needs_confirmation'] && false !== strpos( $i['match']['reason'], 'Conversion only, not a commercial' ) );
$w = Azin_Size::review_warning( $i, 9 );
azin_check( 'unit_conversion warning: size_needs_confirmation mentioning ریاضی/NPS/تأیید', is_array( $w ) && 'size_needs_confirmation' === $w['code'] && 9 === $w['row'] && false !== strpos( $w['message'], 'تبدیل ریاضی' ) && false !== strpos( $w['message'], 'NPS' ) && false !== strpos( $w['message'], 'تأیید' ) );
$i = Azin_Size::analyze( '25 mm', 'newpipe', 'threaded-female-socket' );
azin_check( '25 mm vs 1" = near_nominal hint, needs_confirmation, NOT auto-mapped', 'needs_confirmation' === $i['review_status'] && true === $i['needs_confirmation'] && false === $i['auto_mapped'] && 'near_nominal' === $i['match']['type'] && 'threaded-female-socket-855121106' === $i['match']['reference']['variant_id'] && in_array( 'near_nominal_heuristic', $i['flags'], true ) && $no_equiv( $i ) );
$w = Azin_Size::review_warning( $i, 10 );
azin_check( 'near_nominal warning: size_needs_confirmation saying معادل رسمی/تجاری نیست', is_array( $w ) && 'size_needs_confirmation' === $w['code'] && false !== strpos( $w['message'], 'نزدیک‌ترین' ) && false !== strpos( $w['message'], 'معادل رسمی/تجاری نیست' ) );
$i = Azin_Size::analyze( '2.54cm', 'newpipe', 'threaded-female-socket' );
azin_check( '2.54 cm = 25.4 mm mathematically → unit_conversion hint vs 1"', 'centimetre' === $i['kind'] && 'mm:25.4' === $i['key'] && 'unit_conversion' === $i['match']['type'] && true === $i['needs_confirmation'] && false === $i['auto_mapped'] );
$i = Azin_Size::analyze( '5"*2"', 'iran-ettehad', 'tee-inch' );
azin_check( '5"*2" inside listed range 5"*1" تا 5"*4" = range_cover, needs_confirmation, not auto-mapped', 'needs_confirmation' === $i['review_status'] && true === $i['needs_confirmation'] && false === $i['auto_mapped'] && 'range_cover' === $i['match']['type'] && 'tee-inch-5in-1in-to-5in-4in' === $i['match']['reference']['variant_id'] && in_array( 'range_cover_confirmation', $i['flags'], true ) && $no_equiv( $i ) );
$i = Azin_Size::analyze( '5"*1" تا 5"*4"', 'iran-ettehad', 'tee-inch', 'tee-inch-5in-1in-to-5in-4in' );
azin_check( 'range row itself: exact_raw auto-mapped but flagged needs_review (range envelope)', 'matched_needs_review' === $i['review_status'] && true === $i['needs_review'] && true === $i['auto_mapped'] && 'exact_raw' === $i['match']['type'] && in_array( 'range_envelope', $i['flags'], true ) && in_array( 'reference_row_needs_review', $i['flags'], true ) && 'range' === $i['kind'] && $no_equiv( $i ) );

// Ambiguous input and out-of-catalog sizes are never mapped to official products.
$i = Azin_Size::analyze( '4*110', 'azin', 'bushing-single', 'bushing-single-855341145' );
azin_check( '4*110 (azin) = ambiguous_size, 2 candidates, match null, no auto-map', 'ambiguous' === $i['review_status'] && true === $i['ambiguous'] && true === $i['needs_review'] && false === $i['auto_mapped'] && false === $i['custom'] && null === $i['match'] && 2 === count( $i['candidates'] ) && 'mm:101.6*mm:110' === $i['key'] && true === $i['reference_available'] );
azin_check( 'ambiguous row keeps raw + flags ambiguous_unit/mixed_unit_combo', '4*110' === $i['raw'] && in_array( 'ambiguous_unit', $i['flags'], true ) && in_array( 'mixed_unit_combo', $i['flags'], true ) && $no_equiv( $i ) );
$w = Azin_Size::review_warning( $i, 11 );
azin_check( 'ambiguous warning: size_ambiguous, both readings listed, no reading chosen', is_array( $w ) && 'size_ambiguous' === $w['code'] && false !== strpos( $w['message'], 'mm:101.6*mm:110' ) && false !== strpos( $w['message'], 'mm:4*mm:110' ) && false !== strpos( $w['message'], 'هیچ خوانشی خودکار انتخاب' ) );

$i = Azin_Size::analyze( '77 mm', 'newpipe', 'pipe-pex-al-pex' );
azin_check( '77 mm not in reference: out_of_catalog custom, needs_review, match null', 'out_of_catalog' === $i['review_status'] && true === $i['custom'] && true === $i['needs_review'] && false === $i['auto_mapped'] && null === $i['match'] && 'mm:77' === $i['key'] && in_array( 'out_of_catalog', $i['flags'], true ) && $no_equiv( $i ) );
$w = Azin_Size::review_warning( $i, 12 );
azin_check( 'out-of-catalog warning: size_out_of_catalog, raw kept, no official mapping', is_array( $w ) && 'size_out_of_catalog' === $w['code'] && false !== strpos( $w['message'], '77 mm' ) && false !== strpos( $w['message'], 'سایز سفارشی' ) && false !== strpos( $w['message'], 'هیچ محصول رسمی نگاشت خودکار نشد' ) );

$i = Azin_Size::analyze( 'DN25', 'newpipe', 'threaded-female-socket' );
azin_check( 'DN25 in catalogued category: custom out_of_catalog, NOT mapped to 1" / 25 mm', 'out_of_catalog' === $i['review_status'] && true === $i['custom'] && false === $i['auto_mapped'] && null === $i['match'] && 'dn:25' === $i['key'] && 'nominal_dn' === $i['kind'] && null === $i['value_mm'] && 'DN25' === $i['standard']['dn'] && 'unknown' === $i['standard']['nps'] && 'unknown' === $i['standard']['od'] && $no_equiv( $i ) );
$i = Azin_Size::analyze( 'NPS 1', 'newpipe', 'threaded-female-socket' );
azin_check( 'NPS 1 matches nominal-inch 1" row (exact_normalized), no DN assertion', 'matched' === $i['review_status'] && true === $i['auto_mapped'] && 'exact_normalized' === $i['match']['type'] && 'threaded-female-socket-855121106' === $i['match']['reference']['variant_id'] && 'mm:25.4' === $i['key'] && 'NPS 1' === $i['standard']['nps'] && 'unknown' === $i['standard']['dn'] && in_array( 'nps_designation', $i['flags'], true ) && $no_equiv( $i ) );

// Non-dimensional values / flagged reference rows.
$i = Azin_Size::analyze( '2b', 'newpipe', 'manifold-34-114', 'manifold-34-114-855311252' );
azin_check( '2b exact row: matched_needs_review (non-dimensional), keys stay branch:2', 'matched_needs_review' === $i['review_status'] && true === $i['needs_review'] && true === $i['auto_mapped'] && 'branch:2' === $i['key'] && 'branch_count' === $i['kind'] && 'exact_raw' === $i['match']['type'] && in_array( 'branch_count_not_a_size', $i['flags'], true ) && in_array( 'reference_row_needs_review', $i['flags'], true ) && $no_equiv( $i ) );
$i = Azin_Size::analyze( '500 mm', 'azin', 'radiator-mount-plate', 'radiator-mount-plate-807311107' );
azin_check( '500 mm exact row: auto-mapped but needs_review (length dimension flag)', 'matched_needs_review' === $i['review_status'] && true === $i['auto_mapped'] && true === $i['needs_review'] && 'length_or_dimension' === $i['measurement_type'] && in_array( 'length_dimension_suspected', $i['flags'], true ) && in_array( 'reference_row_needs_review', $i['flags'], true ) && $no_equiv( $i ) );
$i = Azin_Size::analyze( '3', 'iran-ettehad', 'cap', 'cap-2' );
azin_check( 'variant_id cap-2 but size 3: exact_raw to cap-3 and flagged variant mismatch', 'matched_needs_review' === $i['review_status'] && true === $i['needs_review'] && 'exact_raw' === $i['match']['type'] && 'cap-3' === $i['match']['reference']['variant_id'] && in_array( 'variant_reference_raw_size_mismatch', $i['flags'], true ) && ! empty( $i['match']['variant_mismatch'] ) );
$i = Azin_Size::analyze( 'M10', 'newpipe', 'manual-air-vent-screw', 'manual-air-vent-screw-855466725' );
azin_check( 'M10 exact row: thread key, matched but needs_review, never a bore size', 'matched_needs_review' === $i['review_status'] && 'thread:m10' === $i['key'] && 'thread' === $i['kind'] && 'thread:m10' !== Azin_Size::parse( 'M10' )['normalized_key'] . ':x' && in_array( 'thread_designation', $i['flags'], true ) );
$i = Azin_Size::analyze( 'M10', 'newpipe', 'manifold-cap-airvent' );
azin_check( 'M10 elsewhere in brand: out_of_catalog (no fuzzy mapping to 10mm/DN10)', 'out_of_catalog' === $i['review_status'] && null === $i['match'] && 'thread:m10' === $i['key'] && false === $i['auto_mapped'] );

// Qualifier/orientation/order strictness for import mapping.
$i = Azin_Size::analyze( '1/2"', 'newpipe', 'threaded-socket-male-female-hex' );
azin_check( 'unqualified 1/2" is NOT auto-mapped to qualified hex-length rows', 'out_of_catalog' === $i['review_status'] && null === $i['match'] && true === $i['custom'] && false === $i['auto_mapped'] );
$i = Azin_Size::analyze( '1/2" (طول توپیچ 25mm)', 'newpipe', 'threaded-socket-male-female-hex', 'threaded-socket-male-female-hex-855121186' );
azin_check( 'qualified 1/2" (طول توپیچ 25mm) exact_raw matched to its own variant', 'matched' === $i['review_status'] && true === $i['auto_mapped'] && 'exact_raw' === $i['match']['type'] && 'threaded-socket-male-female-hex-855121186' === $i['match']['reference']['variant_id'] );
$i = Azin_Size::analyze( '12.7 mm (طول توپیچ 25mm)', 'newpipe', 'threaded-socket-male-female-hex' );
azin_check( 'same qualifier with 12.7 mm = unit_conversion hint (needs confirmation)', 'needs_confirmation' === $i['review_status'] && 'unit_conversion' === $i['match']['type'] && false === $i['auto_mapped'] && 'threaded-socket-male-female-hex-855121186' === $i['match']['reference']['variant_id'] );
$i = Azin_Size::analyze( '1/2" توپیچ * 3/4" روپیچ', 'newpipe', 'threaded-reducer-male-female' );
azin_check( 'orientations/طرح B missing: unqualified oriented combo is NOT auto-mapped', 'out_of_catalog' === $i['review_status'] && null === $i['match'] && false === $i['auto_mapped'] );
$i = Azin_Size::analyze( '1/2" توپیچ * 3/4" روپیچ (طرح B)', 'newpipe', 'threaded-reducer-male-female', 'threaded-reducer-male-female-855121222' );
azin_check( 'oriented combo with (طرح B) exact_raw matched to its own variant', 'matched' === $i['review_status'] && true === $i['auto_mapped'] && 'threaded-reducer-male-female-855121222' === $i['match']['reference']['variant_id'] );
$i = Azin_Size::analyze( '1/2" روپیچ * 3/4" توپیچ', 'newpipe', 'threaded-reducer-female-male', 'threaded-reducer-female-male-855121202' );
azin_check( 'opposite orientation order matches the correct row, not the male-female one', 'matched' === $i['review_status'] && 'threaded-reducer-female-male-855121202' === $i['match']['reference']['variant_id'] );
$i = Azin_Size::analyze( '20*1/2"', 'azin', 'bushing-single' );
azin_check( 'hybrid order matters: 20*1/2" is not mapped to 1/2"*20 row (out_of_catalog)', 'out_of_catalog' === $i['review_status'] && null === $i['match'] && true === $i['hybrid'] && 'mm:20*mm:12.7' === $i['key'] );
$i = Azin_Size::analyze( '20*1/2"', 'azin', 'elbow-bushing-double', 'elbow-bushing-double-855341401' );
azin_check( 'hybrid 20*1/2" exact_raw matched where the reference has that exact order', 'matched' === $i['review_status'] && true === $i['auto_mapped'] && true === $i['hybrid'] && 'mm:20*mm:12.7' === $i['key'] && in_array( 'mixed_unit_combo', $i['flags'], true ) && $no_equiv( $i ) );

// Unknown / non-reference brands.
$i = Azin_Size::analyze( '25 mm', 'unit-brand', 'cap' );
azin_check( 'brand without shared reference: custom out_of_catalog + brand_not_in_reference, no auto-map', 'out_of_catalog' === $i['review_status'] && true === $i['custom'] && false === $i['auto_mapped'] && null === $i['match'] && false === $i['reference_available'] && in_array( 'brand_not_in_reference', $i['flags'], true ) && in_array( 'out_of_catalog', $i['flags'], true ) );
$i = Azin_Size::analyze( '2/5', 'unit-brand', 'cap' );
azin_check( 'brand without reference: 2/5 is ambiguous, never guessed', 'ambiguous' === $i['review_status'] && true === $i['ambiguous'] && null === $i['match'] && false === $i['auto_mapped'] && in_array( 'two_fifth_ambiguous', $i['flags'], true ) && in_array( 'brand_not_in_reference', $i['flags'], true ) );
$i = Azin_Size::analyze( '1"', 'newpipe', 'not-a-category' );
azin_check( 'category not in reference: category_not_in_reference, out_of_catalog, no auto-map', 'out_of_catalog' === $i['review_status'] && null === $i['match'] && false === $i['reference_available'] && in_array( 'category_not_in_reference', $i['flags'], true ) && in_array( 'out_of_catalog', $i['flags'], true ) );

echo "\n== Size normalisation in CSV/XLSX import plan ==\n";

$size_csv = "category_id,category_title,variant_id,title,size,unit,price_light,price_heavy\n"
	. "cap,کپ (CAP),cap-2-5,کپ ۲/۵,2/5,عدد,47000,120000\n"
	. "cap,,cap-2,کپ ۲,2,عدد,50000,130000\n"
	. "cap,,cap-3,کپ ۳,3,عدد,51000,*\n"
	. "cap,,cap-x,کپ ۲٫۵ اینچ,2.5\",عدد,52000,140000\n"
	. "cap,,cap-z,کپ سفارشی,99 mm,عدد,53000,150000\n";
$size_parsed = Azin_Price_Versions::parse_csv_text( $size_csv );
$size_plan   = Azin_Price_Versions::build_import_plan( 'iran-ettehad', $size_parsed['header'], $size_parsed['data'], null, array( 'version' => 'size-1', 'brand_name' => 'ایران اتصال' ) );
azin_check( 'size-aware plan ok; review flags do not block import', true === $size_plan['ok'] && empty( $size_plan['errors'] ), 'errors: ' . implode( ',', azin_error_codes( $size_plan['errors'] ) ) );
if ( true === $size_plan['ok'] ) {
	azin_eq( 'plan summary: 5 rows, 4 auto-mapped, 4 matched, 1 out_of_catalog, 1 needs_review', array( 5, 4, 1, 1, 0, 0 ), array( $size_plan['summary']['rows'], $size_plan['summary']['size_auto_mapped'], $size_plan['summary']['size_needs_review'], $size_plan['summary']['size_out_of_catalog'], $size_plan['summary']['size_ambiguous'], $size_plan['summary']['size_needs_confirmation'] ) );
	azin_check( 'existing summary keys unchanged (backward compatible)', isset( $size_plan['summary']['rows'], $size_plan['summary']['categories'], $size_plan['summary']['variants'], $size_plan['summary']['changed'], $size_plan['summary']['added'], $size_plan['summary']['removed'], $size_plan['summary']['changed_prices'] ) );
	azin_check( 'raw size preserved in catalog and rows (2/5, 2, 3, 2.5", 99 mm)', array( '2/5', '2', '3', '2.5"', '99 mm' ) === array_map( static function ( $v ) { return $v['size']; }, $size_plan['catalog']['categories'][0]['variants'] ) && array( '2/5', '2', '3', '2.5"', '99 mm' ) === array_map( static function ( $r ) { return $r['size']; }, $size_plan['first_rows'] ) );
	$rows_have_size_info = true;
	foreach ( $size_plan['normalized_rows'] as $nr ) {
		if ( ! isset( $nr['size_info'] ) || ! is_array( $nr['size_info'] ) || ! isset( $nr['size_info']['key'], $nr['size_info']['review_status'] ) ) {
			$rows_have_size_info = false;
		}
	}
	azin_check( 'every normalised row persists size_info (key/review_status)', $rows_have_size_info );
	$variants_have_size_info = false;
	foreach ( $size_plan['catalog']['categories'][0]['variants'] as $sv ) {
		if ( isset( $sv['size_info'] ) ) {
			$variants_have_size_info = true;
		}
	}
	azin_check( 'catalog variants keep their old shape (size_info lives in rows, not variants)', ! $variants_have_size_info );
	azin_check( 'first row size_info: 2/5 exact_raw matched (mm:63.5 nominal_inch, auto_mapped, decimal_slash_2_5)', 'matched' === $size_plan['first_rows'][0]['size_info']['review_status'] && true === $size_plan['first_rows'][0]['size_info']['auto_mapped'] && 'exact_raw' === $size_plan['first_rows'][0]['size_info']['match']['type'] && 'mm:63.5' === $size_plan['first_rows'][0]['size_info']['key'] && 'nominal_inch' === $size_plan['first_rows'][0]['size_info']['kind'] && in_array( 'decimal_slash_2_5', $size_plan['first_rows'][0]['size_info']['flags'], true ) && 'cap-2-5' === $size_plan['first_rows'][0]['size_info']['match']['reference']['variant_id'] );
	azin_check( '2.5" row matches 2/5 normalized (exact_normalized) inside iran cap', 'matched' === $size_plan['first_rows'][3]['size_info']['review_status'] && 'exact_normalized' === $size_plan['first_rows'][3]['size_info']['match']['type'] && 'cap-2-5' === $size_plan['first_rows'][3]['size_info']['match']['reference']['variant_id'] && 'mm:63.5' === $size_plan['first_rows'][3]['size_info']['key'] );
	azin_check( 'custom 99 mm is flagged out_of_catalog and not auto-mapped', 'out_of_catalog' === $size_plan['first_rows'][4]['size_info']['review_status'] && true === $size_plan['first_rows'][4]['size_info']['custom'] && false === $size_plan['first_rows'][4]['size_info']['auto_mapped'] && null === $size_plan['first_rows'][4]['size_info']['match'] );
	azin_check( 'prices and star-no-price preserved alongside size metadata', null === $size_plan['catalog']['categories'][0]['variants'][2]['prices']['heavy'] && 47000 === $size_plan['catalog']['categories'][0]['variants'][0]['prices']['light'] && 150000 === $size_plan['catalog']['categories'][0]['variants'][4]['prices']['heavy'] );
	$size_warn_codes = array_map( static function ( $w ) { return $w['code']; }, array_values( array_filter( $size_plan['warnings'], static function ( $w ) { return 0 === strpos( (string) $w['code'], 'size_' ); } ) ) );
	azin_eq( 'one size warning for the single flagged row', array( 'size_out_of_catalog' ), $size_warn_codes );
	$sr = $size_plan['size_review'];
	azin_check( 'size_review.reference reports shared snapshot (987 variants, schema)', ! empty( $sr['reference']['available'] ) && 987 === (int) $sr['reference']['variants'] && 'azin.size_reference.v1' === $sr['reference']['schema'] );
	azin_eq( 'size_review.summary counts (rows/matched/out_of_catalog/needs_review/auto_mapped)', array( 5, 4, 1, 1, 4 ), array( $sr['summary']['rows'], $sr['summary']['matched'], $sr['summary']['out_of_catalog'], $sr['summary']['needs_review'], $sr['summary']['auto_mapped'] ) );
	azin_check( 'size_review.flagged lists row 6 / cap-z / 99 mm / out_of_catalog / out_of_catalog flag', 1 === $sr['flagged_total'] && 1 === count( $sr['flagged'] ) && 6 === $sr['flagged'][0]['row'] && 'cap-z' === $sr['flagged'][0]['variant_id'] && '99 mm' === $sr['flagged'][0]['size'] && 'mm:99' === $sr['flagged'][0]['size_key'] && 'out_of_catalog' === $sr['flagged'][0]['review_status'] && true === $sr['flagged'][0]['custom'] && array( 'out_of_catalog' ) === $sr['flagged'][0]['flags'] );
	azin_check( 'size warnings merged into plan warnings (capped list) and counted', 1 === $sr['warnings_total'] && 1 === $sr['warnings_listed'] && 1 === count( $size_warn_codes ) );
}

// Unknown brand: flagged rows still accepted; review statuses reflect ambiguity/custom.
$unknown_plan = Azin_Price_Versions::build_import_plan(
	'unit-brand',
	array( 'category_id', 'variant_id', 'size', 'price' ),
	array(
		array( 'row' => 2, 'cells' => array( 'cap', 'u1', '2/5', '100' ) ),
		array( 'row' => 3, 'cells' => array( 'cap', 'u2', '20', '200' ) ),
		array( 'row' => 4, 'cells' => array( 'cap', 'u3', '25 mm', '300' ) ),
		array( 'row' => 5, 'cells' => array( 'cap', 'u4', '1/2"*20', '400' ) ),
	),
	azin_base_catalog(),
	array( 'version' => 'unknown-brand' )
);
azin_check( 'unknown-brand plan still ok (sizes only warned), raw sizes preserved', true === $unknown_plan['ok'] && array( '2/5', '20', '25 mm', '1/2"*20' ) === array_map( static function ( $r ) { return $r['size']; }, $unknown_plan['first_rows'] ) );
azin_eq( 'unknown-brand review counts: 2 ambiguous, 2 out_of_catalog, 4 flagged, 0 auto-mapped', array( 2, 2, 4, 0 ), array( $unknown_plan['size_review']['summary']['ambiguous'], $unknown_plan['size_review']['summary']['out_of_catalog'], $unknown_plan['size_review']['summary']['needs_review'], $unknown_plan['size_review']['summary']['auto_mapped'] ) );
$unknown_codes = array_values( array_map( static function ( $w ) { return $w['code']; }, array_filter( $unknown_plan['warnings'], static function ( $w ) { return 0 === strpos( (string) $w['code'], 'size_' ); } ) ) );
azin_eq( 'unknown-brand size warnings: 2x ambiguous + 2x out_of_catalog', array( 'size_ambiguous', 'size_ambiguous', 'size_out_of_catalog', 'size_out_of_catalog' ), $unknown_codes );
azin_check( 'unknown-brand rows carry brand_not_in_reference + no auto-map', false === $unknown_plan['first_rows'][0]['size_info']['auto_mapped'] && in_array( 'brand_not_in_reference', $unknown_plan['first_rows'][0]['size_info']['flags'], true ) && true === $unknown_plan['first_rows'][0]['size_info']['ambiguous'] );
azin_check( 'unknown-brand 1/2"*20: hybrid true and out_of_catalog custom', true === $unknown_plan['first_rows'][3]['size_info']['hybrid'] && 'out_of_catalog' === $unknown_plan['first_rows'][3]['size_info']['review_status'] && true === $unknown_plan['first_rows'][3]['size_info']['custom'] && false === $unknown_plan['first_rows'][3]['size_info']['auto_mapped'] );

// Backward compatibility: legacy import on a base catalog keeps catalog shape/data; metadata is additive.
$legacy_plan = Azin_Price_Versions::build_import_plan( 'unit-brand', $parsed['header'], $parsed['data'], $base, array( 'version' => 'legacy', 'list_no' => 'PL-TEST', 'source_date' => '1405/08/10', 'brand_name' => 'برند تست' ) );
azin_check( 'legacy import unchanged: ok, 2 rows, same variant/price data', true === $legacy_plan['ok'] && 2 === $legacy_plan['summary']['rows'] && 2 === $legacy_plan['summary']['variants'] && 1 === $legacy_plan['summary']['changed'] && 1 === $legacy_plan['summary']['added'] && 1 === $legacy_plan['summary']['removed'] && 5 === $legacy_plan['summary']['changed_prices'] && 'سبک' === $legacy_plan['catalog']['categories'][0]['columns'][0]['label'] && 47000 === $legacy_plan['catalog']['categories'][0]['variants'][0]['prices']['light'] );
azin_check( 'legacy base variant metadata still preserved (bag_count/spec/title)', 10 === $legacy_plan['catalog']['categories'][0]['variants'][0]['bag_count'] && 'SCH40' === $legacy_plan['catalog']['categories'][0]['variants'][0]['spec'] && 'لوله مانیسمان ۲' === $legacy_plan['catalog']['categories'][0]['variants'][0]['title'] );
azin_check( 'legacy rows now carry size_info; catalog variants unchanged shape', isset( $legacy_plan['first_rows'][0]['size_info'] ) && ! isset( $legacy_plan['catalog']['categories'][0]['variants'][0]['size_info'] ) && '2/5' === $legacy_plan['first_rows'][0]['size'] && '3' === $legacy_plan['first_rows'][1]['size'] );
azin_check( 'legacy import size metadata for unknown brand: ambiguous 2/5 + out_of_catalog 3', 'ambiguous' === $legacy_plan['first_rows'][0]['size_info']['review_status'] && 'out_of_catalog' === $legacy_plan['first_rows'][1]['size_info']['review_status'] && 2 === $legacy_plan['size_review']['summary']['needs_review'] && 0 === $legacy_plan['size_review']['summary']['auto_mapped'] );

// Long format: one size_info per row; needs_confirmation/custom statuses.
$size_long = "category_id,variant_id,size,price_key,price_label,price\n"
	. "threaded-female-socket,v-exact,1\",light,سبک,1000\n"
	. "threaded-female-socket,v-exact,1\",heavy,سنگین,*\n"
	. "threaded-female-socket,v-unit,25.4 mm,light,سبک,1100\n"
	. "threaded-female-socket,v-near,25 mm,light,سبک,1200\n"
	. "threaded-female-socket,v-dn,DN25,light,سبک,1300\n"
	. "threaded-female-socket,v-custom,3\",light,سبک,1400\n";
$size_long_parsed = Azin_Price_Versions::parse_csv_text( $size_long );
$size_long_plan   = Azin_Price_Versions::build_import_plan( 'newpipe', $size_long_parsed['header'], $size_long_parsed['data'], null, array( 'version' => 'size-long' ) );
azin_check( 'long-format plan ok; 6 rows / 5 variants; size_info on every row', true === $size_long_plan['ok'] && 6 === $size_long_plan['summary']['rows'] && 5 === $size_long_plan['summary']['variants'] && count( $size_long_plan['normalized_rows'] ) === 6 && isset( $size_long_plan['normalized_rows'][5]['size_info'] ), 'errors: ' . implode( ',', azin_error_codes( $size_long_plan['errors'] ) ) );
if ( true === $size_long_plan['ok'] ) {
	azin_eq( 'long-format size statuses (matched, needs_confirmation x2, out_of_catalog x2, auto_mapped 2 rows)', array( 2, 2, 2, 2 ), array( $size_long_plan['size_review']['summary']['matched'], $size_long_plan['size_review']['summary']['needs_confirmation'], $size_long_plan['size_review']['summary']['out_of_catalog'], $size_long_plan['size_review']['summary']['auto_mapped'] ) );
	azin_check( 'long-format v-exact row: matched 1" with heavy null price kept', 'matched' === $size_long_plan['normalized_rows'][0]['size_info']['review_status'] && 'exact_raw' === $size_long_plan['normalized_rows'][0]['size_info']['match']['type'] && null === $size_long_plan['catalog']['categories'][0]['variants'][0]['prices']['heavy'] && 1000 === $size_long_plan['catalog']['categories'][0]['variants'][0]['prices']['light'] );
	azin_check( 'long-format v-dn row: out_of_catalog custom key dn:25, no match', 'out_of_catalog' === $size_long_plan['normalized_rows'][4]['size_info']['review_status'] && 'dn:25' === $size_long_plan['normalized_rows'][4]['size_info']['key'] && null === $size_long_plan['normalized_rows'][4]['size_info']['match'] && true === $size_long_plan['normalized_rows'][4]['size_info']['custom'] );
}

echo "\n== CSV/XLSX parity for size normalisation ==\n";

$parity_header = array( 'category_id', 'category_title', 'variant_id', 'title', 'size', 'unit', 'price' );
$parity_rows   = array(
	array( 'threaded-female-socket', 'سوکت رزوه‌ای زنانه', 'v-1', 'کالای ۱', '1"', 'عدد', '1000' ),
	array( 'threaded-female-socket', 'سوکت رزوه‌ای زنانه', 'v-2', 'کالای ۲', '25.4 mm', 'عدد', '1100' ),
	array( 'threaded-female-socket', 'سوکت رزوه‌ای زنانه', 'v-3', 'کالای ۳', '25 mm', 'عدد', '1200' ),
	array( 'pipe-pex-al-pex', 'لوله پکس', 'v-4', 'کالای ۴', '25', 'عدد', '1300' ),
	array( 'threaded-female-socket', 'سوکت رزوه‌ای زنانه', 'v-5', 'کالای ۵', 'DN25', 'عدد', '1400' ),
	array( 'threaded-female-socket', 'سوکت رزوه‌ای زنانه', 'v-6', 'کالای ۶', '3"', 'عدد', '1500' ),
	array( 'threaded-female-socket', 'سوکت رزوه‌ای زنانه', 'v-7', 'کالای ۷', '1" روپیچ', 'عدد', '1600' ),
);
$parity_csv = $parity_header[0];
foreach ( array_slice( $parity_header, 1 ) as $ph ) {
	$parity_csv .= ',' . $ph;
}
$parity_csv .= "\n";
foreach ( $parity_rows as $pr ) {
	$cells = array();
	foreach ( $pr as $pc ) {
		$cells[] = ( false !== strpos( $pc, ',' ) ? '"' . str_replace( '"', '""', $pc ) . '"' : $pc );
	}
	$parity_csv .= implode( ',', $cells ) . "\n";
}
$parity_csv_parsed = Azin_Price_Versions::parse_csv_text( $parity_csv );
$parity_xlsx_bytes = azin_make_xlsx_from_rows( $parity_header, $parity_rows, 'Parity' );
$parity_xlsx_parsed = Azin_Price_Versions::parse_xlsx_bytes( $parity_xlsx_bytes );
azin_check( 'parity fixtures parsed from both CSV and XLSX (7 rows, 7 columns)', is_array( $parity_csv_parsed ) && is_array( $parity_xlsx_parsed ) && 7 === count( $parity_csv_parsed['data'] ) && 7 === count( $parity_xlsx_parsed['data'] ) && 7 === count( $parity_csv_parsed['header'] ) && 7 === count( $parity_xlsx_parsed['header'] ) );
if ( is_array( $parity_csv_parsed ) && is_array( $parity_xlsx_parsed ) ) {
	$parity_csv_plan  = Azin_Price_Versions::build_import_plan( 'newpipe', $parity_csv_parsed['header'], $parity_csv_parsed['data'], null, array( 'version' => 'parity' ) );
	$parity_xlsx_plan = Azin_Price_Versions::build_import_plan( 'newpipe', $parity_xlsx_parsed['header'], $parity_xlsx_parsed['data'], null, array( 'version' => 'parity' ) );
	azin_check( 'CSV and XLSX plans both ok', true === $parity_csv_plan['ok'] && true === $parity_xlsx_plan['ok'], 'csv: ' . implode( ',', azin_error_codes( $parity_csv_plan['errors'] ) ) . ' | xlsx: ' . implode( ',', azin_error_codes( $parity_xlsx_plan['errors'] ) ) );
	$csv_briefs  = array();
	$xlsx_briefs = array();
	foreach ( $parity_csv_plan['normalized_rows'] as $par_row ) {
		$csv_briefs[ $par_row['variant_id'] ] = azin_size_brief( $par_row['size_info'] );
	}
	foreach ( $parity_xlsx_plan['normalized_rows'] as $par_row ) {
		$xlsx_briefs[ $par_row['variant_id'] ] = azin_size_brief( $par_row['size_info'] );
	}
	azin_eq( 'CSV and XLSX size metadata are identical per variant (key/kind/status/flags/match)', $csv_briefs, $xlsx_briefs );
	azin_eq( 'CSV/XLSX parity expected statuses: matched x2, needs_confirmation x2, out_of_catalog x3; needs_review 5; auto_mapped 2', array( 2, 2, 3, 5, 2 ), array( $parity_csv_plan['size_review']['summary']['matched'], $parity_csv_plan['size_review']['summary']['needs_confirmation'], $parity_csv_plan['size_review']['summary']['out_of_catalog'], $parity_csv_plan['size_review']['summary']['needs_review'], $parity_csv_plan['size_review']['summary']['auto_mapped'] ) );
	azin_eq( 'CSV and XLSX catalogs identical', $parity_csv_plan['catalog']['categories'], $parity_xlsx_plan['catalog']['categories'] );
	azin_eq( 'CSV and XLSX warning codes identical (5 size warnings)', array_map( static function ( $w ) { return $w['code']; }, $parity_csv_plan['warnings'] ), array_map( static function ( $w ) { return $w['code']; }, $parity_xlsx_plan['warnings'] ) );
	azin_check( 'parity v-1 exact_raw 1"; v-2 25.4mm unit_conversion; v-5 DN25 custom dn:25', 'exact_raw' === $csv_briefs['v-1']['match_type'] && true === $csv_briefs['v-1']['auto_mapped'] && 'unit_conversion' === $csv_briefs['v-2']['match_type'] && true === $csv_briefs['v-2']['needs_confirmation'] && false === $csv_briefs['v-2']['auto_mapped'] && 'dn:25' === $csv_briefs['v-5']['key'] && 'out_of_catalog' === $csv_briefs['v-5']['status'] && true === $csv_briefs['v-5']['custom'] && false === $csv_briefs['v-5']['auto_mapped'] );
	azin_check( 'parity v-4 metric 25 (raw 25) exact_raw; v-7 oriented 1" not mapped', 'exact_raw' === $csv_briefs['v-4']['match_type'] && true === $csv_briefs['v-4']['auto_mapped'] && 'out_of_catalog' === $csv_briefs['v-7']['status'] && '' === $csv_briefs['v-7']['match_type'] );
	$parity_csv_export  = Azin_Price_Versions::build_export_csv( array( 'catalog' => $parity_csv_plan['catalog'], 'rows' => $parity_csv_plan['normalized_rows'] ), 'newpipe' );
	$parity_xlsx_export = Azin_Price_Versions::build_export_csv( array( 'catalog' => $parity_xlsx_plan['catalog'], 'rows' => $parity_xlsx_plan['normalized_rows'] ), 'newpipe' );
	azin_check( 'CSV-derived and XLSX-derived exports are byte-identical', '' !== $parity_csv_export && $parity_csv_export === $parity_xlsx_export );
}

echo "\n== CSV export: raw + normalised size + review flags ==\n";

$export_csv = "category_id,category_title,variant_id,title,size,unit,price_light,price_heavy\n"
	. "threaded-female-socket,سوکت رزوه‌ای زنانه,v-exact,سوکت ۱ اینچ,1\",عدد,1000,*\n"
	. "threaded-female-socket,,v-unit,سوکت ۲۵٫۴,25.4 mm,عدد,1100,1500\n"
	. "threaded-female-socket,,v-near,سوکت ۲۵,25 mm,عدد,1200,1600\n"
	. "threaded-female-socket,,v-dn,سوکت DN,DN25,عدد,1300,1700\n"
	. "threaded-female-socket,,v-custom,سوکت ۳ اینچ,3\",عدد,1400,1800\n";
$export_parsed = Azin_Price_Versions::parse_csv_text( $export_csv );
$export_plan   = Azin_Price_Versions::build_import_plan( 'newpipe', $export_parsed['header'], $export_parsed['data'], null, array( 'version' => 'export-1', 'brand_name' => 'نیوپایپ' ) );
azin_check( 'export fixture plan ok: 5 variants, 4 flagged, 2 needs-confirmation, 2 custom, 1 auto-mapped', true === $export_plan['ok'] && 5 === $export_plan['summary']['variants'] && 4 === $export_plan['summary']['size_needs_review'] && 2 === $export_plan['summary']['size_needs_confirmation'] && 2 === $export_plan['summary']['size_out_of_catalog'] && 1 === $export_plan['summary']['size_auto_mapped'], 'errors: ' . implode( ',', azin_error_codes( $export_plan['errors'] ) ) );
if ( true === $export_plan['ok'] ) {
	$export_payload = array( 'catalog' => $export_plan['catalog'], 'rows' => $export_plan['normalized_rows'], 'size_review' => $export_plan['size_review'] );
	$export_out     = Azin_Price_Versions::build_export_csv( $export_payload, 'newpipe' );
	azin_check( 'build_export_csv returns CSV text (no BOM; download handler adds it)', '' !== $export_out && false === strpos( $export_out, "\xEF\xBB\xBF" ) );
	$export_parsed_out = Azin_Price_Versions::parse_csv_text( $export_out );
	$export_header     = is_array( $export_parsed_out ) ? $export_parsed_out['header'] : array();
	$export_expected_cols = array( 'category_id', 'category_title', 'variant_id', 'title', 'size', 'size_normalized_text', 'size_key', 'size_kind', 'size_unit', 'size_value_mm', 'size_measurement_type', 'size_hybrid', 'size_match_type', 'size_review_status', 'size_needs_review', 'size_needs_confirmation', 'size_auto_mapped', 'size_custom', 'size_flags', 'size_reference_variant_id', 'size_reference_raw', 'size_dn', 'size_nps', 'size_od', 'size_standard_reference', 'unit', 'bag_count', 'spec', 'description', 'price_key', 'price_label', 'price' );
	azin_eq( 'export header = 32 columns incl. raw size + normalised key/kind + review flags', $export_expected_cols, $export_header );
	azin_eq( 'export has one long-format row per variant × price key (5 variants × 2 = 10)', 10, is_array( $export_parsed_out ) ? count( $export_parsed_out['data'] ) : -1 );
	$export_rows = array();
	if ( is_array( $export_parsed_out ) ) {
		foreach ( $export_parsed_out['data'] as $row ) {
			$cells = array();
			foreach ( $export_header as $hi => $hk ) {
				$cells[ $hk ] = isset( $row['cells'][ $hi ] ) ? (string) $row['cells'][ $hi ] : '';
			}
			$export_rows[ $cells['variant_id'] . ':' . $cells['price_key'] ] = $cells;
		}
	}
	$e = isset( $export_rows['v-exact:light'] ) ? $export_rows['v-exact:light'] : array();
	azin_check( 'export v-exact light: raw 1" + normalized mm:25.4 + exact_raw/matched/auto + ref 1" + price', is_array( $e ) && ! empty( $e ) && '1"' === $e['size'] && 'mm:25.4' === $e['size_key'] && 'nominal_inch' === $e['size_kind'] && 'inch' === $e['size_unit'] && '25.4' === $e['size_value_mm'] && 'nominal_size_as_printed' === $e['size_measurement_type'] && '0' === $e['size_hybrid'] && 'exact_raw' === $e['size_match_type'] && 'matched' === $e['size_review_status'] && '0' === $e['size_needs_review'] && '0' === $e['size_needs_confirmation'] && '1' === $e['size_auto_mapped'] && '0' === $e['size_custom'] && '' === $e['size_flags'] && 'threaded-female-socket-855121106' === $e['size_reference_variant_id'] && '1"' === $e['size_reference_raw'] && 'unknown' === $e['size_dn'] && 'unknown' === $e['size_nps'] && 'unknown' === $e['size_od'] && false !== strpos( $e['size_standard_reference'], 'need source-PDF confirmation' ) && 'light' === $e['price_key'] && 'light' === $e['price_label'] && '1000' === $e['price'] );
	azin_check( 'export v-exact heavy: * no-price marker kept as *', isset( $export_rows['v-exact:heavy'] ) && '*' === $export_rows['v-exact:heavy']['price'] && 'heavy' === $export_rows['v-exact:heavy']['price_label'] );
	$e = isset( $export_rows['v-unit:light'] ) ? $export_rows['v-unit:light'] : array();
	azin_check( 'export v-unit: needs_confirmation + unit_conversion + math-only flag, NOT auto-mapped, NPS/DN unknown', is_array( $e ) && ! empty( $e ) && 'needs_confirmation' === $e['size_review_status'] && '1' === $e['size_needs_review'] && '1' === $e['size_needs_confirmation'] && '0' === $e['size_auto_mapped'] && '0' === $e['size_custom'] && 'unit_conversion' === $e['size_match_type'] && 'threaded-female-socket-855121106' === $e['size_reference_variant_id'] && '1"' === $e['size_reference_raw'] && 'unit_conversion_math_only' === $e['size_flags'] && 'mm:25.4' === $e['size_key'] && 'millimetre' === $e['size_kind'] && 'mm' === $e['size_unit'] && '25.4' === $e['size_value_mm'] && 'unknown' === $e['size_dn'] && 'unknown' === $e['size_nps'] && 'unknown' === $e['size_od'] );
	$e = isset( $export_rows['v-near:light'] ) ? $export_rows['v-near:light'] : array();
	azin_check( 'export v-near: near_nominal hint flagged needs-confirmation, not auto-mapped', is_array( $e ) && ! empty( $e ) && 'needs_confirmation' === $e['size_review_status'] && '1' === $e['size_needs_confirmation'] && '0' === $e['size_auto_mapped'] && 'near_nominal' === $e['size_match_type'] && 'near_nominal_heuristic' === $e['size_flags'] && 'threaded-female-socket-855121106' === $e['size_reference_variant_id'] && '1"' === $e['size_reference_raw'] && 'unknown' === $e['size_nps'] );
	$e = isset( $export_rows['v-dn:light'] ) ? $export_rows['v-dn:light'] : array();
	azin_check( 'export v-dn: raw DN25 + key dn:25 + kind nominal_dn + no mm value + dn echoed, nps/od unknown, custom, no reference match', is_array( $e ) && ! empty( $e ) && 'DN25' === $e['size'] && 'dn:25' === $e['size_key'] && 'nominal_dn' === $e['size_kind'] && 'unknown' === $e['size_unit'] && '' === $e['size_value_mm'] && 'out_of_catalog' === $e['size_review_status'] && '1' === $e['size_needs_review'] && '0' === $e['size_needs_confirmation'] && '0' === $e['size_auto_mapped'] && '1' === $e['size_custom'] && '' === $e['size_match_type'] && '' === $e['size_reference_variant_id'] && '' === $e['size_reference_raw'] && 'DN25' === $e['size_dn'] && 'unknown' === $e['size_nps'] && 'unknown' === $e['size_od'] && 'dn_designation|out_of_catalog' === $e['size_flags'] );
	$e = isset( $export_rows['v-custom:light'] ) ? $export_rows['v-custom:light'] : array();
	azin_check( 'export v-custom 3": out_of_catalog custom, normalized mm:76.2, not auto-mapped', is_array( $e ) && ! empty( $e ) && '3"' === $e['size'] && 'mm:76.2' === $e['size_key'] && 'nominal_inch' === $e['size_kind'] && 'out_of_catalog' === $e['size_review_status'] && '1' === $e['size_custom'] && '0' === $e['size_auto_mapped'] && '' === $e['size_match_type'] && 'out_of_catalog' === $e['size_flags'] );

	// Round-trip: the exported CSV is a valid long-format import.
	$rt_plan = Azin_Price_Versions::build_import_plan( 'newpipe', $export_parsed_out['header'], $export_parsed_out['data'], null, array( 'version' => 'roundtrip', 'brand_name' => 'نیوپایپ' ) );
	$rt_warn_codes = array_map( static function ( $w ) { return (string) $w['code']; }, $rt_plan['warnings'] );
	azin_check( 'export re-imports without errors or unknown_column warnings', true === $rt_plan['ok'] && ! in_array( 'unknown_column', $rt_warn_codes, true ) && ! in_array( 'missing_required_column', $rt_warn_codes, true ), 'errors: ' . implode( ',', azin_error_codes( $rt_plan['errors'] ) ) . ' | warnings: ' . implode( ',', $rt_warn_codes ) );
	azin_check( 'round-trip catalog categories are identical (sizes, titles, prices, null prices, labels)', true === $rt_plan['ok'] && $export_plan['catalog']['categories'] === $rt_plan['catalog']['categories'] );
	azin_check( 'round-trip recomputes size metadata: 10 rows, 8 flagged, 2 auto-mapped, 4 needs-confirmation, 4 custom', true === $rt_plan['ok'] && 10 === $rt_plan['summary']['rows'] && 8 === $rt_plan['summary']['size_needs_review'] && 2 === $rt_plan['summary']['size_auto_mapped'] && 4 === $rt_plan['summary']['size_needs_confirmation'] && 4 === $rt_plan['summary']['size_out_of_catalog'] && 8 === $rt_plan['size_review']['flagged_total'] );
	$rt_briefs = array();
	if ( true === $rt_plan['ok'] ) {
		foreach ( $rt_plan['normalized_rows'] as $rr ) {
			$rt_briefs[ $rr['variant_id'] . ':' . $rr['row'] ] = azin_size_brief( $rr['size_info'] );
		}
	}
	azin_check( 'round-trip recomputed statuses per variant (v-unit needs_confirmation, v-dn out_of_catalog)', true === $rt_plan['ok'] && 'needs_confirmation' === $rt_briefs['v-unit:4']['status'] && 'unit_conversion' === $rt_briefs['v-unit:4']['match_type'] && 'out_of_catalog' === $rt_briefs['v-dn:8']['status'] && 'dn:25' === $rt_briefs['v-dn:8']['key'] && 'exact_raw' === $rt_briefs['v-exact:2']['match_type'] );

	// Legacy payloads (created before this feature) have no rows[].size_info.
	$legacy_payload = $export_payload;
	$legacy_rows    = array();
	foreach ( $export_plan['normalized_rows'] as $lr ) {
		unset( $lr['size_info'] );
		$legacy_rows[] = $lr;
	}
	$legacy_payload['rows'] = $legacy_rows;
	$legacy_out = Azin_Price_Versions::build_export_csv( $legacy_payload, 'newpipe' );
	azin_check( 'legacy payload without size_info: export recomputed on the fly, byte-identical', $legacy_out === $export_out );
	$no_rows_out = Azin_Price_Versions::build_export_csv( array( 'catalog' => $export_plan['catalog'] ), 'newpipe' );
	azin_check( 'payload with catalog only (no rows) also exports via on-the-fly analysis', $no_rows_out === $export_out );

	$empty_a = Azin_Price_Versions::build_export_csv( array(), 'newpipe' );
	$empty_b = Azin_Price_Versions::build_export_csv( array( 'catalog' => array() ), 'newpipe' );
	azin_check( 'invalid/empty payloads export as empty string', '' === $empty_a && '' === $empty_b );

	// Iran cap fixture: raw size preserved + normalised key + review flags in export.
	$iran_export      = Azin_Price_Versions::build_export_csv( array( 'catalog' => $size_plan['catalog'], 'rows' => $size_plan['normalized_rows'] ), 'iran-ettehad' );
	$iran_export_parsed = Azin_Price_Versions::parse_csv_text( $iran_export );
	$iran_export_rows = array();
	foreach ( $iran_export_parsed['data'] as $row ) {
		$cells = array();
		foreach ( $iran_export_parsed['header'] as $hi => $hk ) {
			$cells[ $hk ] = isset( $row['cells'][ $hi ] ) ? (string) $row['cells'][ $hi ] : '';
		}
		$iran_export_rows[ $cells['variant_id'] . ':' . $cells['price_key'] ] = $cells;
	}
	azin_check( 'iran export: raw 2/5 + normalized mm:63.5 + exact_raw matched + decimal_slash_2_5 flag', '2/5' === $iran_export_rows['cap-2-5:light']['size'] && 'mm:63.5' === $iran_export_rows['cap-2-5:light']['size_key'] && 'nominal_inch' === $iran_export_rows['cap-2-5:light']['size_kind'] && 'matched' === $iran_export_rows['cap-2-5:light']['size_review_status'] && 'exact_raw' === $iran_export_rows['cap-2-5:light']['size_match_type'] && '1' === $iran_export_rows['cap-2-5:light']['size_auto_mapped'] && 'decimal_slash_2_5' === $iran_export_rows['cap-2-5:light']['size_flags'] );
	azin_check( 'iran export: custom 99 mm flagged out_of_catalog with raw preserved and unknown standards', '99 mm' === $iran_export_rows['cap-z:light']['size'] && 'mm:99' === $iran_export_rows['cap-z:light']['size_key'] && 'out_of_catalog' === $iran_export_rows['cap-z:light']['size_review_status'] && '1' === $iran_export_rows['cap-z:light']['size_needs_review'] && '1' === $iran_export_rows['cap-z:light']['size_custom'] && '0' === $iran_export_rows['cap-z:light']['size_auto_mapped'] && 'unknown' === $iran_export_rows['cap-z:light']['size_dn'] && 'unknown' === $iran_export_rows['cap-z:light']['size_nps'] && 'unknown' === $iran_export_rows['cap-z:light']['size_od'] && 'out_of_catalog' === $iran_export_rows['cap-z:light']['size_flags'] );
	azin_check( 'iran export: star no-price exported as * (cap-3 heavy)', '*' === $iran_export_rows['cap-3:heavy']['price'] );

	// Spreadsheet formula injection guard on exported text cells.
	$inj_parsed = Azin_Price_Versions::parse_csv_text( "category_id,variant_id,size,title,price\ncap,cap-x,2,\"=1+1\",100\n" );
	$inj_plan   = Azin_Price_Versions::build_import_plan( 'iran-ettehad', $inj_parsed['header'], $inj_parsed['data'], null, array( 'version' => 'inj' ) );
	$inj_out    = Azin_Price_Versions::build_export_csv( array( 'catalog' => $inj_plan['catalog'], 'rows' => $inj_plan['normalized_rows'] ), 'iran-ettehad' );
	$inj_parsed_out = Azin_Price_Versions::parse_csv_text( $inj_out );
	$inj_title_ok = false;
	if ( is_array( $inj_parsed_out ) && ! empty( $inj_parsed_out['data'] ) ) {
		$tit_idx = array_search( 'title', $inj_parsed_out['header'], true );
		$inj_title_ok = false !== $tit_idx && "'=1+1" === $inj_parsed_out['data'][0]['cells'][ $tit_idx ];
	}
	azin_check( 'export guards formula-like text cells (title =1+1 becomes \'=1+1)', $inj_title_ok );
}

echo "\n== SMS provider bridge ==\n";

class Azin_Test_SMS_Provider {
	public $mode;
	public $last = array();
	public function __construct( $mode = 'ok' ) {
		$this->mode = $mode;
	}
	public function send( $mobile, $text, $context ) {
		$this->last = array( 'mobile' => $mobile, 'text' => $text, 'context' => $context );
		if ( 'error' === $this->mode ) {
			return new WP_Error( 'vendor_down', 'Vendor HTTP 500 key=SECRET-SMS-123' );
		}
		if ( 'throw' === $this->mode ) {
			throw new RuntimeException( 'connection reset key=SECRET-SMS-123' );
		}
		if ( 'fail' === $this->mode ) {
			return array( 'ok' => false, 'detail' => 'شماره نامعتبر' );
		}
		return array( 'ok' => true, 'detail' => 'message id 42' );
	}
}

$sms_settings = array( 'otp_sms_enabled' => false, 'otp_sms_api_key' => 'SECRET-SMS-123', 'otp_sms_sender' => '10004346', 'otp_sms_provider' => 'unit' );
$GLOBALS['azin_test_filters'] = array();
$off = Azin_SMS::deliver_otp( $sms_settings, '09121234567', 'علی', '123456', '2026-12-24 10:10:00' );
azin_check( 'SMS disabled by default -> disabled', 'disabled' === $off['status'] && false === $off['enabled'] );

$sms_settings['otp_sms_enabled'] = true;
$no_provider = Azin_SMS::deliver_otp( $sms_settings, '09121234567', 'علی', '123456', '2026-12-24 10:10:00' );
azin_check( 'SMS enabled without provider -> disabled (not failed)', 'disabled' === $no_provider['status'] && false === Azin_SMS::provider_attached() );

$GLOBALS['azin_test_filters']['azin_sms_provider'] = array( static function ( $provider ) {
	return new Azin_Test_SMS_Provider( 'ok' );
} );
$GLOBALS['azin_test_provider'] = new Azin_Test_SMS_Provider( 'ok' );
$GLOBALS['azin_test_filters']['azin_sms_provider'] = array( static function ( $provider ) {
	return $GLOBALS['azin_test_provider'];
} );
$sent = Azin_SMS::deliver_otp( $sms_settings, '09121234567', 'علی', '123456', '2026-12-24 10:10:00' );
azin_check( 'SMS provider ok -> sent', 'sent' === $sent['status'] && 'message id 42' === $sent['detail'] );
$last = $GLOBALS['azin_test_provider']->last;
azin_check( 'provider got mobile, code text, OTP context', '09121234567' === $last['mobile'] && false !== strpos( $last['text'], '123456' ) && 'otp' === $last['context']['type'] && '10004346' === $last['context']['sender'] );
azin_check( 'API key is not passed in provider context', ! isset( $last['context']['api_key'] ) && false === strpos( json_encode( $last['context'] ), 'SECRET-SMS-123' ) );

$GLOBALS['azin_test_provider'] = new Azin_Test_SMS_Provider( 'error' );
$failed = Azin_SMS::deliver_otp( $sms_settings, '09121234567', 'علی', '123456', '2026-12-24 10:10:00' );
azin_check( 'provider WP_Error -> failed and redacts API key', 'failed' === $failed['status'] && false === strpos( $failed['detail'], 'SECRET-SMS-123' ) && false !== strpos( $failed['detail'], '[redacted]' ) );
$GLOBALS['azin_test_provider'] = new Azin_Test_SMS_Provider( 'throw' );
$thrown = Azin_SMS::deliver_otp( $sms_settings, '09121234567', 'علی', '123456', '2026-12-24 10:10:00' );
azin_check( 'provider exception -> failed, caught, redacted', 'failed' === $thrown['status'] && false === strpos( $thrown['detail'], 'SECRET-SMS-123' ) );
$GLOBALS['azin_test_provider'] = new Azin_Test_SMS_Provider( 'fail' );
$failed2 = Azin_SMS::deliver_otp( $sms_settings, '09121234567', 'علی', '123456', '2026-12-24 10:10:00' );
azin_check( 'provider {ok:false} -> failed', 'failed' === $failed2['status'] && 'شماره نامعتبر' === $failed2['detail'] );

$summary = Azin_OTP_Delivery::summary_for_api( array( 'email' => array( 'status' => 'sent' ), 'telegram' => array( 'status' => 'disabled' ), 'sms' => array( 'status' => 'sent' ) ) );
azin_check( 'delivery summary includes sms + keeps old keys', 'sent' === $summary['sms'] && 'sent' === $summary['email'] && 'disabled' === $summary['telegram'] && 'available' === $summary['admin_panel'] );
$summary_old = Azin_OTP_Delivery::summary_for_api( array( 'email' => array( 'status' => 'failed' ), 'telegram' => array( 'status' => 'failed' ) ) );
azin_check( 'delivery summary defaults sms to disabled', 'disabled' === $summary_old['sms'] && 'failed' === $summary_old['email'] );
$message = Azin_OTP_Delivery::public_message( $summary );
azin_check( 'public message mentions پیامک when SMS was sent', false !== strpos( $message, 'پیامک' ) && false !== strpos( $message, 'ایمیل مدیر' ) );
$message_fail = Azin_OTP_Delivery::public_message( array( 'email' => 'failed', 'telegram' => 'failed', 'sms' => 'failed' ) );
azin_check( 'public failure message mentions پیامک', false !== strpos( $message_fail, 'پیامک' ) && false !== strpos( $message_fail, 'پشتیبانی' ) );
$GLOBALS['azin_test_filters'] = array();

echo "\n== HMAC verify tokens ==\n";

$GLOBALS['azin_test_options']['azin_verify_secret'] = str_repeat( 'a', 64 );
$issued_row = (object) array( 'id' => 12, 'number' => 'AZ-20261224-0012', 'status' => 'issued', 'is_current' => 1 );
$expected = hash_hmac( 'sha256', '12|AZ-20261224-0012', str_repeat( 'a', 64 ) );
azin_eq( 'token = HMAC-SHA256(id|number, secret)', Azin_Orders::token_for_invoice( $issued_row ), $expected );
$meta = Azin_Orders::attach_verify_fields( array( 'foo' => 'bar' ), $issued_row );
azin_check( 'issued + current meta gets verify_token + verify_url', isset( $meta->verify_token, $meta->verify_url ) && $meta->verify_token === $expected && false !== strpos( $meta->verify_url, '/verify/invoice/12' ) && false !== strpos( $meta->verify_url, 'token=' . $expected ) && 'bar' === $meta->foo );
$draft_row = (object) array( 'id' => 13, 'number' => 'AZ-20261224-0013', 'status' => 'draft', 'is_current' => 1 );
$draft_meta = Azin_Orders::attach_verify_fields( array(), $draft_row );
azin_check( 'draft invoice gets no verify fields', ! isset( $draft_meta->verify_token ) && ! isset( $draft_meta->verify_url ) );
$old_row = (object) array( 'id' => 12, 'number' => 'AZ-20261224-0012', 'status' => 'issued', 'is_current' => 0 );
$old_meta = Azin_Orders::attach_verify_fields( array(), $old_row );
azin_check( 'non-current issued revision gets no verify fields', ! isset( $old_meta->verify_token ) );
$meta_input = array( 'x' => 1 );
$meta_out = Azin_Orders::attach_verify_fields( $meta_input, $issued_row );
azin_check( 'attach does not mutate the input array', ! isset( $meta_input['verify_token'] ) && isset( $meta_out->verify_token ) );

unset( $GLOBALS['azin_test_options']['azin_verify_secret'] );
$auto1 = Azin_Orders::verify_secret();
$auto2 = Azin_Orders::verify_secret();
azin_check( 'verify secret auto-generated (64 hex chars) and stable', 64 === strlen( $auto1 ) && $auto1 === $auto2 && preg_match( '/^[a-f0-9]{64}$/', $auto1 ) );
azin_check( 'verify secret option is created with autoload=no', 'no' === ( $GLOBALS['azin_test_option_autoload']['azin_verify_secret'] ?? '' ) );

echo "\n== Price-list snapshot meta frozen at issue/revise ==\n";

Azin_Catalog::flush_catalog_cache();
$GLOBALS['wpdb']->get_row_handler = null;
$snap_ir = Azin_Catalog::invoice_snapshot_meta( 'iran-ettehad', '', '' );
azin_check(
	'bundled iran-ettehad snapshot: list no/date/version/source/seller/sha',
	is_array( $snap_ir ) && 'PL1405-02' === $snap_ir['price_list_no'] && '1405/02/22' === $snap_ir['price_list_date'] && '1405.02.22' === $snap_ir['price_list_version'] && 'bundled' === $snap_ir['active_source'] && 'آذین نیو پایپ ایران' === $snap_ir['seller_name'] && isset( $snap_ir['source_sha256'] ) && 64 === strlen( $snap_ir['source_sha256'] )
);
$snap_az = Azin_Catalog::invoice_snapshot_meta( 'azin', '1405.09.21', '' );
azin_check(
	'bundled azin snapshot via client version: empty list_no omitted, date/version set',
	is_array( $snap_az ) && ! isset( $snap_az['price_list_no'] ) && '1405/09/21' === $snap_az['price_list_date'] && '1405.09.21' === $snap_az['price_list_version'] && 'bundled' === $snap_az['active_source'] && 'آذین نیو پایپ ایران' === $snap_az['seller_name']
);
azin_eq( 'unknown brand -> no snapshot (never fabricated)', Azin_Catalog::invoice_snapshot_meta( 'no-such-brand', 'x', '' ), null );
$snap_fb = Azin_Catalog::invoice_snapshot_meta( 'iran-ettehad', 'client-stale-version', '' );
azin_check( 'unmatched client version -> falls back to active bundled catalog', is_array( $snap_fb ) && 'PL1405-02' === $snap_fb['price_list_no'] && 'bundled' === $snap_fb['active_source'] );

$db_version_row = (object) array(
	'id'                => 5,
	'brand_slug'        => 'iran-ettehad',
	'version'           => 'PL1405-08',
	'list_no'           => 'PL1405-08',
	'source_date'       => '1405/08/10',
	'effective_from'    => '2026-12-24',
	'price_valid_until' => '2027-01-24',
	'status'            => 'archived',
	'payload'           => json_encode( array( 'catalog' => array( 'title' => 'تست', 'categories' => array(), 'verification_status' => 'verified_published_list' ) ) ),
	'source_name'       => 'list.xlsx',
	'source_sha256'     => str_repeat( 'b', 64 ),
	'parent_version'    => '',
	'created_by'        => 1,
	'created_at'        => '2026-12-24 10:00:00',
	'published_at'      => '2026-12-24 10:00:00',
);
$GLOBALS['wpdb']->get_row_handler = static function ( $query ) use ( $db_version_row ) {
	return false !== strpos( (string) $query, 'azin_price_versions' ) ? $db_version_row : null;
};
Azin_Catalog::flush_catalog_cache();
$snap_db = Azin_Catalog::invoice_snapshot_meta( 'iran-ettehad', 'PL1405-08', 'ایران اتصال' );
azin_check(
	'DB version the client used (even archived): db snapshot with sha/version id/validity',
	is_array( $snap_db ) && 'PL1405-08' === $snap_db['price_list_no'] && '1405/08/10' === $snap_db['price_list_date'] && 'PL1405-08' === $snap_db['price_list_version'] && 'db' === $snap_db['active_source'] && str_repeat( 'b', 64 ) === $snap_db['source_sha256'] && 5 === $snap_db['price_version_id'] && '2027-01-24' === $snap_db['price_valid_until'] && 'آذین نیو پایپ ایران' === $snap_db['seller_name']
);
$GLOBALS['wpdb']->get_row_handler = null;
Azin_Catalog::flush_catalog_cache();

$GLOBALS['azin_test_filters']['azin_seller_name'] = array( static function ( $name ) {
	return 'فروشنده آزمون';
} );
Azin_Catalog::flush_catalog_cache();
$snap_seller = Azin_Catalog::invoice_snapshot_meta( 'iran-ettehad', '', '' );
azin_check( 'seller_name is filterable via azin_seller_name', is_array( $snap_seller ) && 'فروشنده آزمون' === $snap_seller['seller_name'] );
$GLOBALS['azin_test_filters'] = array();
Azin_Catalog::flush_catalog_cache();

echo "\n== User reports (REP-1): validation, access and consent gate ==\n";

$rep_min = Azin_Reports::validate_report_input( array( 'error_type' => 'ocr_wrong', 'description' => 'قیمت اشتباه خوانده شد', 'page' => '/scan' ) );
azin_check( 'minimal report accepted with defaults (status/user_id cannot be injected)', is_array( $rep_min ) && 'ocr_wrong' === $rep_min['error_type'] && 'new' === ( $rep_min['status'] ?? 'new' ) && ! isset( $rep_min['user_id'] ) && 0 === $rep_min['consent_to_dataset'] );
$rep_bad_type = Azin_Reports::validate_report_input( array( 'error_type' => 'hack', 'description' => 'x' ) );
azin_check( 'unknown error_type rejected (400)', is_wp_error( $rep_bad_type ) && 400 === $rep_bad_type->get_error_data()['status'] );
$rep_empty = Azin_Reports::validate_report_input( array( 'error_type' => 'ui_bug', 'description' => '   ' ) );
azin_check( 'empty description rejected', is_wp_error( $rep_empty ) && 'azin_invalid_input' === $rep_empty->get_error_code() );
$rep_consent = Azin_Reports::validate_report_input( array( 'error_type' => 'ocr_wrong', 'description' => 'x', 'consent_to_dataset' => true, 'status' => 'resolved', 'user_id' => 99 ) );
azin_check( 'consent flag normalized to 1; status/user_id from body ignored', is_array( $rep_consent ) && 1 === $rep_consent['consent_to_dataset'] && ! isset( $rep_consent['status'] ) && ! isset( $rep_consent['user_id'] ) );
$rep_json = Azin_Reports::validate_report_input( array( 'error_type' => 'ocr_wrong', 'description' => 'x', 'technical_json' => array( 'engine' => 'tesseract' ), 'ocr_output_json' => '{"rows":[]}' ) );
azin_check( 'technical/ocr JSON accepted as array or JSON string', is_array( $rep_json ) && false !== strpos( (string) $rep_json['technical_json'], 'tesseract' ) && false !== strpos( (string) $rep_json['ocr_output_json'], 'rows' ) );
$rep_bad_json = Azin_Reports::validate_report_input( array( 'error_type' => 'ocr_wrong', 'description' => 'x', 'technical_json' => '{broken' ) );
azin_check( 'broken technical JSON rejected', is_wp_error( $rep_bad_json ) );
$rep_long = Azin_Reports::validate_report_input( array( 'error_type' => 'ocr_wrong', 'description' => str_repeat( 'ا', 5001 ) ) );
azin_check( 'description over 5000 chars rejected', is_wp_error( $rep_long ) );

$admin_upd = Azin_Reports::validate_admin_update( array( 'status' => 'resolved', 'priority' => 'high', 'cause' => 'فونت', 'fixed_in_version' => '2.0.1', 'user_id' => 5 ) );
azin_check( 'admin update keeps whitelisted fields only (user_id ignored)', is_array( $admin_upd ) && 'resolved' === $admin_upd['status'] && 'high' === $admin_upd['priority'] && ! isset( $admin_upd['user_id'] ) );
$admin_bad = Azin_Reports::validate_admin_update( array( 'status' => 'closed_by_hack' ) );
azin_check( 'admin update rejects unknown status', is_wp_error( $admin_bad ) );

$png_1x1 = base64_decode( 'iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAQAAAC1HAwCAAAAC0lEQVR42mNkYAAAAAYAAjCB0C8AAAAASUVORK5CYII=' );
$img_ok  = Azin_Reports::validate_image_bytes( $png_1x1 );
azin_check( 'valid PNG accepted by magic bytes + structure', is_array( $img_ok ) && 'image/png' === $img_ok['mime'] && 'png' === $img_ok['ext'] );
$img_txt = Azin_Reports::validate_image_bytes( '<?php echo 1;' );
azin_check( 'non-image bytes rejected', is_wp_error( $img_txt ) && 'azin_report_invalid_image' === $img_txt->get_error_code() );
$img_big = Azin_Reports::validate_image_bytes( "\xFF\xD8\xFF" . str_repeat( 'x', Azin_Reports::MAX_IMAGE_BYTES ) );
azin_check( 'image over 10 MB rejected (413)', is_wp_error( $img_big ) && 413 === $img_big->get_error_data()['status'] );

$row_no_consent = (object) array( 'id' => 1, 'consent_to_dataset' => 0, 'status' => 'resolved' );
$row_draft     = (object) array( 'id' => 2, 'consent_to_dataset' => 1, 'status' => 'reviewing' );
$row_ok        = (object) array( 'id' => 3, 'user_id' => 7, 'consent_to_dataset' => 1, 'status' => 'resolved' );
azin_check( 'transfer gate blocks missing consent (409)', is_wp_error( Azin_Reports::transfer_gate( $row_no_consent ) ) && 409 === Azin_Reports::transfer_gate( $row_no_consent )->get_error_data()['status'] );
azin_check( 'transfer gate blocks unresolved report', is_wp_error( Azin_Reports::transfer_gate( $row_draft ) ) && 'azin_report_not_resolved' === Azin_Reports::transfer_gate( $row_draft )->get_error_code() );
azin_check( 'transfer gate passes consented resolved report', true === Azin_Reports::transfer_gate( $row_ok ) );
azin_check( 'report visibility: owner and admin yes, other user no', true === Azin_Reports::can_view_report( $row_ok, 7, false ) && false === Azin_Reports::can_view_report( $row_ok, 8, false ) && true === Azin_Reports::can_view_report( $row_ok, 8, true ) );

$rep_types = Azin_Reports::ERROR_TYPES;
azin_check( 'report error types cover OCR/UI/price/product/crash/other', array( 'ocr_wrong', 'ui_bug', 'wrong_price', 'wrong_product', 'app_crash', 'other' ) === $rep_types );

// Report status history / audit events (REP-1): pure helpers + insert payload.
$ev_old = (object) array(
	'id' => 55, 'status' => 'new', 'priority' => 'normal', 'assignee_id' => 0,
	'cause' => '', 'corrective_action' => '', 'admin_note' => null, 'fixed_in_version' => '',
);
$ev_changed = Azin_Reports::changed_fields( $ev_old, array(
	'status' => 'reviewing', 'priority' => 'high', 'assignee_id' => 0,
	'cause' => 'خطای OCR', 'admin_note' => 'یادداشت', 'fixed_in_version' => '2.0.1',
) );
azin_check( 'changed_fields reports only real changes', array( 'status', 'priority', 'cause', 'admin_note', 'fixed_in_version' ) === $ev_changed );
$ev_same = Azin_Reports::changed_fields( $ev_old, array( 'status' => 'new', 'priority' => 'normal', 'assignee_id' => 0, 'cause' => '', 'admin_note' => '' ) );
azin_check( 'changed_fields returns empty for no-op update', array() === $ev_same );
azin_check( 'action labels cover created/updated/status_changed/lab transfer', 'تغییر وضعیت' === Azin_Reports::action_label( 'status_changed' ) && 'ثبت گزارش' === Azin_Reports::action_label( 'created' ) && 'انتقال به آزمایشگاه' === Azin_Reports::action_label( 'transferred_to_lab' ) );

$wpdb = $GLOBALS['wpdb'];
$wpdb->insert_calls = array();
$wpdb->insert_handler = static function ( $table, $data, $format ) {
	return 1;
};
$ev_log_ok = Azin_Reports::log_event( 55, 'status_changed', 'new', 'reviewing', 3, 'بررسی شد', array( 'changed' => array( 'status' ) ), 'admin' );
$ev_call   = end( $wpdb->insert_calls );
azin_check( 'log_event inserts into report_events with actor/status/note/meta', true === $ev_log_ok && is_array( $ev_call ) && Azin_DB::report_events_table() === $ev_call['table'] && 55 === $ev_call['data']['report_id'] && 3 === $ev_call['data']['actor_id'] && 'admin' === $ev_call['data']['actor_type'] && 'status_changed' === $ev_call['data']['action'] && 'new' === $ev_call['data']['from_status'] && 'reviewing' === $ev_call['data']['to_status'] && 'بررسی شد' === $ev_call['data']['note'] && false !== strpos( (string) $ev_call['data']['meta_json'], 'status' ) );
$wpdb->insert_calls = array();
$ev_user_ok = Azin_Reports::log_event( 55, 'created', '', 'new', 7, null, null, 'user' );
$ev_user_call = end( $wpdb->insert_calls );
azin_check( 'log_event records user-created event without note', true === $ev_user_ok && 'user' === $ev_user_call['data']['actor_type'] && 'created' === $ev_user_call['data']['action'] && null === $ev_user_call['data']['note'] );
$wpdb->insert_calls = array();
Azin_Reports::log_event( 55, 'updated', 'new', 'new', 0, null, null );
$ev_sys_call = end( $wpdb->insert_calls );
azin_check( 'log_event defaults actor_type to system for actor 0', 'system' === $ev_sys_call['data']['actor_type'] );
azin_check( 'log_event rejects invalid report id', false === Azin_Reports::log_event( 0, 'created', '', 'new', 1 ) );
$wpdb->insert_handler = null;

$ev_row = (object) array(
	'id' => 9, 'report_id' => 55, 'actor_id' => 3, 'actor_type' => 'admin',
	'action' => 'status_changed', 'from_status' => 'new', 'to_status' => 'resolved',
	'note' => 'یادداشت داخلی', 'meta_json' => '{"changed":["status"]}', 'created_at' => '2026-12-26 10:00:00',
);
$ev_admin_arr = Azin_Reports::event_to_array( $ev_row, true );
$ev_user_arr  = Azin_Reports::event_to_array( $ev_row, false );
azin_check( 'event_to_array exposes note/meta/actor to admin only', 3 === $ev_admin_arr['actor_id'] && 'یادداشت داخلی' === $ev_admin_arr['note'] && array( 'changed' => array( 'status' ) ) === $ev_admin_arr['meta'] && 0 === $ev_user_arr['actor_id'] && '' === $ev_user_arr['note'] && array() === $ev_user_arr['meta'] );
azin_check( 'event_to_array keeps status transition and timestamp', 'new' === $ev_user_arr['from_status'] && 'resolved' === $ev_user_arr['to_status'] && '' !== $ev_user_arr['created_at'] );

// Custom sizes (SIZE-5): validation, access and never-official-product invariant.
$cs_missing_note = Azin_Custom_Sizes::validate_custom_size_input( array(
	'original_input' => '6" custom',
	'note'           => '',
) );
azin_check( 'custom size requires note', is_wp_error( $cs_missing_note ) );
$cs_ambiguous = Azin_Custom_Sizes::validate_custom_size_input( array(
	'original_input' => '6" custom',
	'note'           => 'خارج از لیست',
	'ambiguous'      => true,
) );
azin_check( 'ambiguous custom size requires selected candidate', is_wp_error( $cs_ambiguous ) );
$cs_ok = Azin_Custom_Sizes::validate_custom_size_input( array(
	'original_input'          => '6" custom',
	'note'                    => 'خارج از لیست رسمی',
	'ambiguous'               => true,
	'selected_candidate_index'=> 0,
	'candidates'              => array( array( 'value' => 6, 'unit' => 'in' ) ),
	'value'                   => 6,
	'mm_equivalent'           => 152.4,
	'inch_equivalent'         => 6,
	'unit'                    => 'in',
	'spec'                    => 'سفارشی',
	'source_reference'        => 'عکس مشتری',
) );
azin_check( 'valid custom size accepted with selected candidate', is_array( $cs_ok ) && 'pending_review' === $cs_ok['status'] && 1 === $cs_ok['ambiguous'] && 6.0 === $cs_ok['value'] && 152.4 === $cs_ok['mm_equivalent'] );
$cs_bad_value = Azin_Custom_Sizes::validate_custom_size_input( array(
	'original_input' => '6" custom',
	'note'           => 'خارج از لیست',
	'value'          => 0,
) );
azin_check( 'custom size rejects non-positive value', is_wp_error( $cs_bad_value ) );
$cs_admin_bad = Azin_Custom_Sizes::validate_admin_update( array() );
azin_check( 'custom size admin update requires at least one field', is_wp_error( $cs_admin_bad ) );
$cs_admin_ok = Azin_Custom_Sizes::validate_admin_update( array( 'status' => 'approved', 'review_note' => 'تأیید شد', 'admin_note' => 'داخلی' ) );
azin_check( 'custom size admin update accepts approved + notes', is_array( $cs_admin_ok ) && 'approved' === $cs_admin_ok['status'] );
$cs_admin_bad_status = Azin_Custom_Sizes::validate_admin_update( array( 'status' => 'published' ) );
azin_check( 'custom size admin update rejects unknown status', is_wp_error( $cs_admin_bad_status ) );
azin_check( 'custom size status labels cover all states', isset( Azin_Custom_Sizes::status_labels()['pending_review'] ) && isset( Azin_Custom_Sizes::status_labels()['approved'] ) && isset( Azin_Custom_Sizes::status_labels()['rejected'] ) );
$cs_row = (object) array(
	'id' => 7, 'user_id' => 5, 'original_input' => '6" custom', 'normalized_key' => '6in',
	'parsed_kind' => 'nominal', 'candidates_json' => '[{"value":6}]', 'selected_candidate_index' => 0,
	'ambiguous' => 0, 'unit' => 'in', 'value' => 6, 'mm_equivalent' => 152.4, 'inch_equivalent' => 6,
	'note' => 'خارج از لیست', 'spec' => 'سفارشی', 'source_reference' => 'عکس', 'status' => 'pending_review',
	'reviewed_by' => 0, 'review_note' => '', 'admin_note' => '', 'created_at' => '2026-12-26 10:00:00', 'updated_at' => '2026-12-26 10:00:00', 'reviewed_at' => null,
);
$cs_arr = Azin_Custom_Sizes::custom_size_to_array( $cs_row, true );
azin_check( 'custom size array keeps off-catalog invariants', false === $cs_arr['is_official_catalog_product'] && null === $cs_arr['catalog_variant_id'] && true === $cs_arr['requires_admin_review'] && 6.0 === $cs_arr['value'] && array( array( 'value' => 6 ) ) === $cs_arr['candidates'] );
azin_check( 'custom size view access: owner/admin yes, other no', true === Azin_Custom_Sizes::can_view( $cs_row, 5, false ) && false === Azin_Custom_Sizes::can_view( $cs_row, 9, false ) && true === Azin_Custom_Sizes::can_view( $cs_row, 9, true ) );
$GLOBALS['wpdb']->insert_calls  = array();
$GLOBALS['wpdb']->insert_handler = function () {
	return true;
};
Azin_Custom_Sizes::create_custom_size(
	array(
		'original_input' => '6" custom',
		'note'           => 'خارج از لیست رسمی',
	),
	5
);
$cs_insert = end( $GLOBALS['wpdb']->insert_calls );
azin_check( 'custom size insert stores owner user_id (not 0) and format count matches', is_array( $cs_insert ) && 5 === $cs_insert['data']['user_id'] && count( $cs_insert['data'] ) === count( $cs_insert['format'] ) );
$GLOBALS['wpdb']->insert_handler = null;

// Wiring checks: the reports + lab classes must be loaded by the plugin and
// registered on REST/admin hooks (a feature that is not wired is not shipped).
$plugin_main = (string) file_get_contents( dirname( __DIR__, 2 ) . '/backend/wordpress-plugin/azin-proforma-api.php' );
$rest_php    = (string) file_get_contents( dirname( __DIR__, 2 ) . '/backend/wordpress-plugin/includes/class-azin-rest.php' );
$admin_php2  = (string) file_get_contents( dirname( __DIR__, 2 ) . '/backend/wordpress-plugin/includes/class-azin-admin.php' );
$db_php      = (string) file_get_contents( dirname( __DIR__, 2 ) . '/backend/wordpress-plugin/includes/class-azin-db.php' );
azin_check( 'plugin main requires reports + lab classes', false !== strpos( $plugin_main, 'class-azin-reports.php' ) && false !== strpos( $plugin_main, 'class-azin-lab.php' ) );
azin_check( 'Azin_Rest registers reports + lab routes', false !== strpos( $rest_php, 'Azin_Reports::register_routes()' ) && false !== strpos( $rest_php, 'Azin_Lab::register_routes()' ) );
azin_check( 'admin renders reports + lab sections and inits handlers', false !== strpos( $admin_php2, 'Azin_Reports::render_admin_section()' ) && false !== strpos( $admin_php2, 'Azin_Lab::render_admin_section()' ) && false !== strpos( $admin_php2, 'Azin_Reports::init_admin()' ) && false !== strpos( $admin_php2, 'Azin_Lab::init_admin()' ) );
azin_check( 'DB schema creates user_reports + lab + report_events + custom_sizes tables', false !== strpos( $db_php, 'user_reports' ) && false !== strpos( $db_php, 'lab_samples' ) && false !== strpos( $db_php, 'lab_runs' ) && false !== strpos( $db_php, 'report_events' ) && false !== strpos( $db_php, 'custom_sizes' ) && false !== strpos( $db_php, 'private/reports' ) );
$cs_src = (string) file_get_contents( dirname( __DIR__, 2 ) . '/backend/wordpress-plugin/includes/class-azin-custom-sizes.php' );
$cs_admin_src = (string) file_get_contents( dirname( __DIR__, 2 ) . '/backend/wordpress-plugin/includes/class-azin-admin.php' );
$rest_src2 = (string) file_get_contents( dirname( __DIR__, 2 ) . '/backend/wordpress-plugin/includes/class-azin-rest.php' );
azin_check( 'custom sizes wired into REST/admin/DB', false !== strpos( $rest_src2, 'Azin_Custom_Sizes::register_routes()' ) && false !== strpos( $cs_admin_src, 'Azin_Custom_Sizes::render_admin_section()' ) && false !== strpos( $cs_admin_src, 'Azin_Custom_Sizes::init_admin()' ) && false !== strpos( $cs_src, 'id="azin-custom-sizes"' ) && false !== strpos( $cs_src, 'id="azin-custom-sizes-table"' ) );
azin_check( 'DB version bumped for custom_sizes schema', version_compare( AZIN_PROFORMA_DB_VERSION, '2.3.0', '>=' ) );
$reports_src = (string) file_get_contents( dirname( __DIR__, 2 ) . '/backend/wordpress-plugin/includes/class-azin-reports.php' );
azin_check( 'report events wired into create/update/transfer/REST/admin detail', false !== strpos( $reports_src, "'/admin/reports/(?P<id>\\d+)/events'" ) && false !== strpos( $reports_src, 'self::log_event( $id' ) && false !== strpos( $reports_src, "self::log_event(" ) && false !== strpos( $reports_src, "'transferred_to_lab'" ) && false !== strpos( $reports_src, 'id="azin-report-history"' ) );
azin_check( 'DB version bumped for report_events schema', version_compare( AZIN_PROFORMA_DB_VERSION, '2.2.0', '>=' ) );

// Admin UI must never print raw secrets: the reports/lab admin sections only
// render masked/normal fields (no remote_ai_key / token output).
$lab_php = (string) file_get_contents( dirname( __DIR__, 2 ) . '/backend/wordpress-plugin/includes/class-azin-lab.php' );
azin_check( 'lab admin never echoes a secret setting', false === strpos( $lab_php, 'remote_ai_key' ) && false === strpos( $lab_php, 'otp_telegram_bot_token' ) );

// Data-leakage guard: samples from the same source group cannot split apart.
$ls = Azin_Lab::guard_split( 'train', array( 1 => 'train', 2 => 'unassigned' ), 1 );
$lc = Azin_Lab::guard_split( 'test', array( 1 => 'train', 2 => 'test' ), 2 );
$lu = Azin_Lab::guard_split( 'unassigned', array( 1 => 'train' ), 2 );
azin_check( 'split guard allows same split and unassigned siblings', 'train' === $ls && 'unassigned' === $lu );
azin_check( 'split guard blocks different split for shared source group', is_wp_error( $lc ) && 'azin_lab_split_leak' === $lc->get_error_code() && 409 === $lc->get_error_data()['status'] );
azin_check( 'split guard rejects unknown split', is_wp_error( Azin_Lab::guard_split( 'dev', array(), 1 ) ) );

$gt = Azin_Lab::validate_ground_truth_input( array( 'ground_truth' => array( 'rows' => array( array( 'price' => '12000' ) ) ), 'category' => 'invoice', 'split' => 'validation', 'ground_truth_status' => 'reviewed' ) );
azin_check( 'ground truth JSON + category/split/status accepted', is_array( $gt ) && false !== strpos( (string) $gt['ground_truth_json'], '12000' ) && 'validation' === $gt['split'] && 'reviewed' === $gt['ground_truth_status'] );
$gt_bad = Azin_Lab::validate_ground_truth_input( array( 'category' => 'photo' ) );
azin_check( 'unknown category rejected', is_wp_error( $gt_bad ) );
$gt_bad_json = Azin_Lab::validate_ground_truth_input( array( 'ground_truth' => '{oops' ) );
azin_check( 'broken ground truth JSON rejected', is_wp_error( $gt_bad_json ) );
$gt_empty = Azin_Lab::validate_ground_truth_input( array() );
azin_check( 'empty ground truth update rejected', is_wp_error( $gt_empty ) );

$run_ok = Azin_Lab::validate_run_input( array( 'engine' => 'tesseract', 'engine_version' => '5.3', 'cer' => 0.22, 'wer' => 0.31, 'price_accuracy' => 0.0, 'latency_ms' => 1500, 'memory_mb' => 180, 'cost' => 0, 'critical_errors' => 2, 'evidence' => 'fas psm4' ) );
azin_check( 'valid run accepted with normalized metrics', is_array( $run_ok ) && 'tesseract' === $run_ok['engine'] && 0.22 === $run_ok['metrics']['cer'] && 1500 === $run_ok['latency_ms'] && '0.000000' === $run_ok['cost'] && 2 === $run_ok['critical_errors'] );
$run_no_engine = Azin_Lab::validate_run_input( array( 'cer' => 0.1 ) );
azin_check( 'run without engine rejected', is_wp_error( $run_no_engine ) );
$run_bad_metric = Azin_Lab::validate_run_input( array( 'engine' => 'x', 'cer' => 1.5 ) );
azin_check( 'metric outside 0..1 rejected', is_wp_error( $run_bad_metric ) );
$run_no_metrics = Azin_Lab::validate_run_input( array( 'engine' => 'x' ) );
azin_check( 'missing metrics stored as null (never invented)', is_array( $run_no_metrics ) && null === $run_no_metrics['metrics_json'] && array() === $run_no_metrics['metrics'] && null === $run_no_metrics['latency_ms'] );
$run_neg = Azin_Lab::validate_run_input( array( 'engine' => 'x', 'latency_ms' => -5 ) );
azin_check( 'negative latency rejected', is_wp_error( $run_neg ) );

$nic = Azin_Lab::normalize_json_value( '{"a":1}', 'x' );
$nic_bad = Azin_Lab::normalize_json_value( 'plain text', 'x' );
azin_check( 'JSON normalizer accepts object string, rejects plain text', is_string( $nic ) && is_wp_error( $nic_bad ) );

$lab_rows_php = $lab_php;
azin_check( 'lab REST routes are admin-only', false !== strpos( $lab_rows_php, "'/admin/lab/samples'" ) && false !== strpos( $lab_rows_php, "require_admin" ) );

// Report transfer into lab copies only consented + resolved rows and is idempotent
// by unique report_id; create_from_report must consult the gate before insert.
$src_create = (string) file_get_contents( dirname( __DIR__, 2 ) . '/backend/wordpress-plugin/includes/class-azin-lab.php' );
azin_check( 'create_from_report calls the consent gate and checks existing sample', false !== strpos( $src_create, 'Azin_Reports::transfer_gate' ) && false !== strpos( $src_create, 'sample_by_report' ) );


echo "\n== Update manifest contract (V3 in-app update) ==\n";

$upd_path = Azin_Update::manifest_path();
$upd_dir  = dirname( $upd_path );
if ( ! is_dir( $upd_dir ) ) {
	mkdir( $upd_dir, 0777, true );
}
@unlink( $upd_path );

$upd_missing = Azin_Update::rest_update( new WP_REST_Request( array( 'platform' => 'android', 'version_code' => 3 ) ) )->get_data();
azin_check( 'missing manifest -> no update and update_type none', false === $upd_missing['update_available'] && 'none' === $upd_missing['update_type'] && null === $upd_missing['latest'] );

$upd_sha = str_repeat( 'a', 64 );
$upd_base = array(
	'version'                  => '3.0.0',
	'version_code'             => 4,
	'minimum_supported_version'=> '2.0.0',
	'release_notes'            => "line one\nline two",
	'apk_download_url'         => 'https://mohsenfathiai.ir/wp-content/uploads/azin-proforma/releases/3.0.0/app.apk',
	'apk_size'                 => 12345,
	'sha256'                   => $upd_sha,
	'release_date'             => '2026-12-27T00:00:00Z',
	'supported_platform'       => 'android',
	'download_enabled'         => true,
	'changelog'                => array( 'line one', 'line two' ),
	'mandatory'                => false,
	'min_supported_build'      => 3,
	'release_url'              => 'https://github.com/nevermore021/ettehad-proforma/releases/tag/v3.0.0',
);
file_put_contents( $upd_path, json_encode( $upd_base ) );

$req  = function ( $version_code, $platform = 'android' ) {
	return Azin_Update::rest_update( new WP_REST_Request( array( 'platform' => $platform, 'version_code' => $version_code ) ) )->get_data();
};
$upd_old    = $req( 3 );
$upd_latest = $upd_old['latest'];
azin_check(
	'V3 manifest exposes versioned contract fields',
	true === $upd_old['update_available'] && 'optional' === $upd_old['update_type'] &&
	4 === $upd_latest['version_code'] && '3.0.0' === $upd_latest['version'] &&
	'2.0.0' === $upd_latest['minimum_supported_version'] &&
	"line one\nline two" === $upd_latest['release_notes'] &&
	'https://mohsenfathiai.ir/wp-content/uploads/azin-proforma/releases/3.0.0/app.apk' === $upd_latest['apk_download_url'] &&
	12345 === $upd_latest['apk_size'] && $upd_sha === $upd_latest['sha256'] &&
	'2026-12-27T00:00:00Z' === $upd_latest['release_date'] &&
	'android' === $upd_latest['supported_platform'] && true === $upd_latest['download_enabled']
);
azin_check( 'equal versionCode is never offered', false === $req( 4 )['update_available'] && 'none' === $req( 4 )['update_type'] && 4 === $req( 4 )['latest']['version_code'] );

// The v1.0.0 app only understands the legacy fields (build_number, apk_url,
// apk_parts, size, sha256, mandatory, min_supported_build, published_at,
// changelog, release_url). They must stay present next to the V3 fields.
azin_check(
	'legacy v1 fields remain for the 1.0.0 updater',
	4 === $upd_latest['build_number'] &&
	array_key_exists( 'apk_url', $upd_latest ) &&
	array_key_exists( 'apk_parts', $upd_latest ) &&
	12345 === $upd_latest['size'] &&
	$upd_sha === $upd_latest['sha256'] &&
	false === $upd_latest['mandatory'] &&
	3 === $upd_latest['min_supported_build'] &&
	is_array( $upd_latest['changelog'] ) &&
	'2026-12-27T00:00:00Z' === $upd_latest['published_at'] &&
	is_string( $upd_latest['release_url'] )
);

// The real 75.7 MB release exceeds the 64 MB host limit and is served as two
// parts (57,671,680 + 18,058,563 bytes) exactly like the 1.0.0 release was.
$upd_big = $upd_base;
unset( $upd_big['apk_download_url'] );
$upd_big['apk_size'] = 0;
$upd_big['apk_parts'] = array(
	array( 'url' => 'https://mohsenfathiai.ir/wp-content/uploads/azin-proforma/releases/3.0.0/part01.bin', 'size' => 57671680 ),
	array( 'url' => 'https://mohsenfathiai.ir/wp-content/uploads/azin-proforma/releases/3.0.0/part02.bin', 'size' => 18058563 ),
);
file_put_contents( $upd_path, json_encode( $upd_big ) );
$upd_big_latest = $req( 2 )['latest'];
azin_check(
	'75.7 MB two-part manifest stays enabled for v1 and V3 clients',
	75730243 === $upd_big_latest['size'] &&
	75730243 === $upd_big_latest['apk_size'] &&
	2 === count( $upd_big_latest['apk_parts'] ) &&
	true === $upd_big_latest['download_enabled'] &&
	4 === $upd_big_latest['build_number'] &&
	$upd_sha === $upd_big_latest['sha256'] &&
	'' === $upd_big_latest['apk_url'] &&
	'mandatory' === $req( 2 )['update_type']
);
azin_check( 'local newer than manifest is not offered', false === $req( 5 )['update_available'] );
azin_check( 'local below min_supported_build is forced', 'mandatory' === $req( 2 )['update_type'] && true === $req( 2 )['update_available'] );
azin_check( 'non-android platform is not offered', false === $req( 3, 'ios' )['update_available'] && 'none' === $req( 3, 'ios' )['update_type'] );

$upd_parts_https = $upd_base;
unset( $upd_parts_https['apk_download_url'] );
$upd_parts_https['apk_parts'] = array(
	array( 'url' => 'https://mohsenfathiai.ir/a.part', 'size' => 6000 ),
	array( 'url' => 'https://mohsenfathiai.ir/b.part', 'size' => 6345 ),
);
$upd_parts_https['apk_size'] = 0;
file_put_contents( $upd_path, json_encode( $upd_parts_https ) );
$upd_parts = $req( 3 );
azin_check( 'HTTPS parts with sizes keep download enabled', true === $upd_parts['latest']['download_enabled'] && 12345 === $upd_parts['latest']['apk_size'] && 2 === count( $upd_parts['latest']['apk_parts'] ) );

$upd_http = $upd_base;
$upd_http['apk_download_url'] = 'http://mohsenfathiai.ir/app.apk';
file_put_contents( $upd_path, json_encode( $upd_http ) );
$upd_http_res = $req( 3 );
azin_check( 'non-HTTPS download URL is dropped and disables download', '' === $upd_http_res['latest']['apk_download_url'] && false === $upd_http_res['latest']['download_enabled'] && false === $upd_http_res['update_available'] );

$upd_http_parts = $upd_parts_https;
$upd_http_parts['apk_parts'][1]['url'] = 'http://mohsenfathiai.ir/b.part';
file_put_contents( $upd_path, json_encode( $upd_http_parts ) );
azin_check( 'non-HTTPS part is dropped; fewer parts cannot match declared size', false === $req( 3 )['latest']['download_enabled'] );

$upd_bad_sha = $upd_base;
$upd_bad_sha['sha256'] = 'not-a-sha';
file_put_contents( $upd_path, json_encode( $upd_bad_sha ) );
azin_check( 'invalid SHA-256 disables download', '' === $req( 3 )['latest']['sha256'] && false === $req( 3 )['latest']['download_enabled'] && false === $req( 3 )['update_available'] );

$upd_disabled = $upd_base;
$upd_disabled['download_enabled'] = false;
file_put_contents( $upd_path, json_encode( $upd_disabled ) );
azin_check( 'download_enabled=false is respected', false === $req( 3 )['latest']['download_enabled'] && false === $req( 3 )['update_available'] );

$upd_mandatory = $upd_base;
$upd_mandatory['mandatory'] = true;
file_put_contents( $upd_path, json_encode( $upd_mandatory ) );
azin_check( 'mandatory manifest yields update_type mandatory', 'mandatory' === $req( 3 )['update_type'] );

$upd_summary = Azin_Update::manifest_summary();
azin_check( 'admin summary exposes version_code and download_enabled', is_array( $upd_summary ) && 4 === $upd_summary['version_code'] && true === $upd_summary['download_enabled'] );

@unlink( $upd_path );

echo "\n== OpenCode Go / vision AI helpers (V3) ==\n";

$ai_settings = array(
	'remote_ai_url'        => 'https://opencode.ai/zen/go/v1',
	'remote_ai_key'        => 'unit-test-key',
	'remote_ai_model'      => 'glm-5.4',
	'remote_ai_session'    => 'session-unit-test',
	'remote_ai_thinking'   => 'disabled',
	'remote_ai_max_tokens' => 12000,
);
$ai_headers = Azin_AI::upstream_headers( $ai_settings );
azin_check(
	'OpenCode Go headers include x-opencode-session + bearer key + UA',
	'session-unit-test' === ( $ai_headers['x-opencode-session'] ?? '' ) &&
	'Bearer unit-test-key' === ( $ai_headers['Authorization'] ?? '' ) &&
	false !== strpos( (string) ( $ai_headers['User-Agent'] ?? '' ), 'azin-proforma' )
);
$ai_headers_plain = Azin_AI::upstream_headers(
	array_merge( $ai_settings, array( 'remote_ai_url' => 'https://api.openai.com/v1' ) )
);
azin_check( 'non-OpenCode provider gets no x-opencode-session header', ! isset( $ai_headers_plain['x-opencode-session'] ) );

$ai_payload = Azin_AI::build_payload( $ai_settings, 'hello', 12000 );
azin_check(
	'GLM payload has max_tokens, temperature, model and thinking disabled',
	12000 === $ai_payload['max_tokens'] &&
	0.1 === $ai_payload['temperature'] &&
	'glm-5.4' === $ai_payload['model'] &&
	array( 'type' => 'disabled' ) === $ai_payload['thinking']
);
$ai_payload_deepseek = Azin_AI::build_payload(
	array_merge( $ai_settings, array( 'remote_ai_model' => 'deepseek-v4.1-flash' ) ),
	'hello',
	12000
);
azin_check(
	'OpenCode DeepSeek payload sends the configured thinking disabled flag',
	array( 'type' => 'disabled' ) === $ai_payload_deepseek['thinking']
);
$ai_payload_plain = Azin_AI::build_payload(
	array_merge(
		$ai_settings,
		array( 'remote_ai_url' => 'https://api.openai.com/v1', 'remote_ai_model' => 'gpt-4o-mini' )
	),
	'hello',
	4096
);
azin_check( 'other providers get no thinking parameter', ! isset( $ai_payload_plain['thinking'] ) && 4096 === $ai_payload_plain['max_tokens'] );

// V4 model-aware payload: /models declares temperature unsupported for
// claude-*/gemini-*/kimi-*, and the provider-specific thinking flag is only
// sent to GLM/DeepSeek families (where it was actually verified).
$ai_payload_matrix = array(
	'glm-5.4'             => array( true, true ),
	'glm-5.3-flash'       => array( true, true ),
	'deepseek-v4.1-flash' => array( true, true ),
	'gemini-4-argon'      => array( false, false ),
	'kimi-k3.2-flash'     => array( false, false ),
	'claude-haiku-5-5'    => array( false, false ),
	'qwen3.8-max'         => array( true, false ),
	'minimax-m3'          => array( true, false ),
	'some-future-model'   => array( true, false ),
);
$ai_payload_matrix_bad = array();
foreach ( $ai_payload_matrix as $ai_matrix_model => $ai_matrix_expect ) {
	$ai_matrix_payload   = Azin_AI::build_payload(
		array_merge( $ai_settings, array( 'remote_ai_model' => $ai_matrix_model ) ),
		'hello',
		12000
	);
	$ai_matrix_want_temp  = $ai_matrix_expect[0];
	$ai_matrix_want_think = $ai_matrix_expect[1];
	$ai_matrix_ok         = ( $ai_matrix_want_temp === isset( $ai_matrix_payload['temperature'] ) ) &&
		( ! $ai_matrix_want_temp || 0.1 === $ai_matrix_payload['temperature'] ) &&
		( $ai_matrix_want_think === isset( $ai_matrix_payload['thinking'] ) ) &&
		( ! $ai_matrix_want_think || array( 'type' => 'disabled' ) === $ai_matrix_payload['thinking'] ) &&
		$ai_matrix_model === $ai_matrix_payload['model'] &&
		12000 === $ai_matrix_payload['max_tokens'];
	if ( ! $ai_matrix_ok ) {
		$ai_payload_matrix_bad[] = $ai_matrix_model . ':' . wp_json_encode( array( isset( $ai_matrix_payload['temperature'] ) ? $ai_matrix_payload['temperature'] : null, isset( $ai_matrix_payload['thinking'] ) ? $ai_matrix_payload['thinking'] : null ) );
	}
}
azin_check(
	'V4 payload matrix: temp+thinking for GLM/DeepSeek; no temp/thinking for Gemini/Kimi/Claude; temp only for Qwen/MiniMax/unknown',
	empty( $ai_payload_matrix_bad ) &&
	false === Azin_AI::opencode_model_supports_temperature( 'gemini-4-argon' ) &&
	true === Azin_AI::opencode_model_supports_temperature( 'glm-5.4' ) &&
	false === Azin_AI::opencode_model_supports_thinking( 'gemini-4-argon' ) &&
	true === Azin_AI::opencode_model_supports_thinking( 'deepseek-v4.1-flash' ),
	implode( ' | ', $ai_payload_matrix_bad )
);
$ai_payload_plain_gemini = Azin_AI::build_payload(
	array_merge(
		$ai_settings,
		array( 'remote_ai_url' => 'https://api.openai.com/v1', 'remote_ai_model' => 'gemini-4-argon' )
	),
	'hello',
	12000
);
azin_check(
	'non-OpenCode provider keeps temperature even for a gemini-named model and never gets thinking',
	0.1 === ( $ai_payload_plain_gemini['temperature'] ?? null ) &&
	! isset( $ai_payload_plain_gemini['thinking'] )
);

azin_check(
	'config defaults include OpenCode settings and safe token cap',
	12000 === ( Azin_Config::get_settings()['remote_ai_max_tokens'] ?? 0 ) &&
	'disabled' === ( Azin_Config::get_settings()['remote_ai_thinking'] ?? '' ) &&
	'azin-proforma-v3' === Azin_Config::remote_ai_session( array() ) &&
	Azin_Config::remote_ai_is_opencode( array( 'remote_ai_url' => 'https://opencode.ai/zen/go/v1' ) )
);

$ai_raw = array(
	'brand'            => 'بازرگانی آذرین نیو پایپ ایران',
	'customer_name'    => 'شرکت تست',
	'customer_phone'   => '02188776655',
	'currency'         => 'IRT',
	'invoice_number'   => '0231-1405',
	'date'             => '1405/02/22',
	'items'            => array(
		array(
			'description'  => 'زانویی ۹۰ درجه ۶ اینچ درزدار',
			'product_code' => 'NZ-EL-906',
			'brand'        => 'آذین',
			'size'         => '۶ اینچ',
			'quantity'     => 4,
			'unit'         => 'عدد',
			'unit_price'   => 2650000,
			'total'        => 10600000,
			'needs_review' => false,
		),
		array(
			'description' => 'ردیف بدون قیمت',
			'quantity'    => 2,
			'unit'        => 'عدد',
		),
	),
	'subtotal'         => 27130000,
	'discount'         => 1130000,
	'discount_type'    => 'amount',
	'tax_percent'      => 10,
	'total'            => 28600000,
	'payable'          => 28600000,
	'warnings'         => array( 'ردیف دوم خوانا نبود.' ),
	'confidence'       => 0.91,
);
$ai_norm = Azin_AI::normalize_result( $ai_raw );
azin_check(
	'normalize_result keeps product_code/brand and new totals fields',
	'NZ-EL-906' === $ai_norm['items'][0]['product_code'] &&
	'آذین' === $ai_norm['items'][0]['brand'] &&
	'AZIN' !== $ai_norm['items'][0]['product_code'] &&
	'بازرگانی آذرین نیو پایپ ایران' === $ai_norm['brand'] &&
	27130000 === $ai_norm['subtotal'] &&
	28600000 === $ai_norm['payable'] &&
	'amount' === $ai_norm['discount_type'] &&
	10.0 === $ai_norm['tax_percent'] &&
	'IRT' === $ai_norm['currency']
);
azin_check(
	'normalize_result flags missing price/quantity as needs_review and keeps warnings',
	true === $ai_norm['items'][1]['needs_review'] &&
	false === $ai_norm['items'][0]['needs_review'] &&
	array( 'ردیف دوم خوانا نبود.' ) === $ai_norm['warnings']
);
$ai_norm_missing_qty = Azin_AI::normalize_result(
	array(
		'items' => array(
			array( 'description' => 'کالای بدون تعداد', 'unit_price' => 1000 ),
		),
	)
);
azin_check(
	'missing quantity/unit is defaulted but explicitly marked for review',
	true === $ai_norm_missing_qty['items'][0]['needs_review'] &&
	1 === $ai_norm_missing_qty['items'][0]['quantity']
);

$ai_grounded = Azin_AI::apply_grounding(
	$ai_norm,
	'کد NZ-EL-906 قیمت 2650000 جمع 27130000 مبلغ 28600000'
);
azin_check(
	'grounding leaves found numbers/codes unflagged and keeps existing flags',
	false === $ai_grounded['items'][0]['needs_review'] &&
	true === $ai_grounded['items'][1]['needs_review'] &&
	count( $ai_grounded['warnings'] ) === count( $ai_norm['warnings'] )
);
$ai_ungrounded = Azin_AI::apply_grounding(
	$ai_norm,
	'متن بدون هیچ کد یا مبلغ'
);
azin_check(
	'grounding flags price/code missing from OCR instead of silently trusting',
	true === $ai_ungrounded['items'][0]['needs_review'] &&
	true === $ai_ungrounded['items'][1]['needs_review'] &&
	count( $ai_ungrounded['warnings'] ) > count( $ai_norm['warnings'] )
);
$ai_irr = Azin_AI::apply_grounding(
	array_merge( $ai_norm, array( 'currency' => 'IRR' ) ),
	'کد NZ-EL-906 قیمت 2650000'
);
azin_check(
	'IRR documents are flagged for currency review before printing Toman totals',
	true === $ai_irr['items'][0]['needs_review'] &&
	true === $ai_irr['items'][1]['needs_review'] &&
	count( array_filter( $ai_irr['warnings'], static function ( $w ) { return false !== strpos( $w, 'ریال' ); } ) ) > 0
);

$ai_json = Azin_AI::decode_model_json( "```json\n{\"items\":[{\"description\":\"تست\"}]}\n```" );
azin_check( 'decode_model_json tolerates markdown fences', is_array( $ai_json ) && isset( $ai_json['items'][0] ) );
$ai_bad = Azin_AI::decode_model_json( 'not json at all' );
azin_check( 'decode_model_json rejects non-JSON', null === $ai_bad );

echo "\n== Backend security regression: invoice race guards, lab invariants, custom sizes, update manifest ==\n";

// Shared fixtures for endpoint-level regression tests. The harness $wpdb stub
// records update/delete/query calls so we can verify the conditionals sent to
// MySQL and simulate a concurrent writer changing the row between read/write.
function azin_reg_invoice_row( $overrides = array() ) {
	$base = array(
		'id'             => 10,
		'user_id'        => 5,
		'number'         => 'AZ-20261228-0010',
		'status'         => 'draft',
		'currency'       => 'IRT',
		'brand_id'       => 'iran-ettehad',
		'brand_name'     => 'ایران اتصال',
		'price_list_version' => 'PL1405-02',
		'customer_name'  => 'مشتری تست',
		'customer_phone' => '09120000000',
		'customer_address' => 'تهران',
		'items_json'     => '[{"description":"کالای تست","quantity":1,"unit":"عدد","unit_price":1000,"total":1000}]',
		'subtotal'       => 1000,
		'discount_value' => 0,
		'discount_type'  => 'amount',
		'discount_amount'=> 0,
		'shipping'       => 0,
		'tax_percent'    => 0,
		'tax_amount'     => 0,
		'total'          => 1000,
		'notes'          => '',
		'valid_until'    => null,
		'source'         => 'manual',
		'pdf_url'        => '',
		'meta_json'      => '{}',
		'revision'       => 1,
		'root_invoice_id'=> 10,
		'supersedes_id'  => 0,
		'is_current'     => 1,
		'issued_at'      => null,
		'locked_at'      => null,
		'created_at'     => '2026-12-28 10:00:00',
		'updated_at'     => '2026-12-28 10:00:00',
	);
	return (object) array_merge( $base, $overrides );
}

function azin_reg_set_user( $id, $caps = array() ) {
	$GLOBALS['azin_test_user_id'] = (int) $id;
	$GLOBALS['azin_test_caps']    = is_array( $caps ) ? $caps : array();
}

$GLOBALS['azin_test_user_id'] = 5;
$GLOBALS['azin_test_caps']    = array();
$reg_draft  = azin_reg_invoice_row();
$reg_issued = azin_reg_invoice_row( array( 'status' => 'issued', 'issued_at' => '2026-12-28 10:05:00', 'locked_at' => '2026-12-28 10:05:00' ) );

// PATCH raced by a concurrent issue: update() must be guarded by draft +
// current + unlocked, and the lost race must return 409 (not 200).
$reg_calls = 0;
$wpdb->get_row_handler = static function () use ( &$reg_calls, $reg_draft, $reg_issued ) {
	++$reg_calls;
	return 1 === $reg_calls ? $reg_draft : $reg_issued;
};
$wpdb->update_handler  = static function () { return 0; };
$wpdb->update_calls    = array();
$reg_patch = Azin_Invoices::rest_update(
	new WP_REST_Request( array( 'id' => 10 ), 'PATCH', array(), array( 'notes' => 'lost race write' ) )
);
$reg_where = isset( $wpdb->update_calls[0]['where'] ) ? $wpdb->update_calls[0]['where'] : array();
azin_check(
	'invoice PATCH lost to concurrent issue returns 409 locked',
	is_wp_error( $reg_patch ) && 'azin_invoice_locked' === $reg_patch->get_error_code() && 409 === $reg_patch->get_error_data()['status']
);
azin_check(
	'invoice PATCH UPDATE is guarded by status=draft, is_current=1, locked_at IS NULL',
	'draft' === ( $reg_where['status'] ?? null ) && 1 === ( $reg_where['is_current'] ?? null ) && array_key_exists( 'locked_at', $reg_where ) && null === $reg_where['locked_at'] && 10 === ( $reg_where['id'] ?? null )
);
$wpdb->get_row_handler = null;
$wpdb->update_handler  = null;

// DELETE raced by a concurrent issue: guarded delete, 409 and rollback.
$reg_calls = 0;
$wpdb->get_row_handler = static function () use ( &$reg_calls, $reg_draft, $reg_issued ) {
	++$reg_calls;
	return 1 === $reg_calls ? $reg_draft : $reg_issued;
};
$wpdb->delete_handler = static function () { return 0; };
$wpdb->delete_calls   = array();
$wpdb->query_calls    = array();
$wpdb->query_handler  = static function () { return 0; };
$reg_delete_race = Azin_Invoices::rest_delete( new WP_REST_Request( array( 'id' => 10 ), 'DELETE' ) );
$reg_del_where   = isset( $wpdb->delete_calls[0]['where'] ) ? $wpdb->delete_calls[0]['where'] : array();
azin_check(
	'invoice DELETE lost to concurrent issue returns 409 locked',
	is_wp_error( $reg_delete_race ) && 'azin_invoice_locked' === $reg_delete_race->get_error_code() && 409 === $reg_delete_race->get_error_data()['status']
);
azin_check(
	'invoice DELETE is guarded by draft/current/unlocked and rolls back the transaction',
	'draft' === ( $reg_del_where['status'] ?? null ) && 1 === ( $reg_del_where['is_current'] ?? null ) && array_key_exists( 'locked_at', $reg_del_where ) && null === $reg_del_where['locked_at'] && in_array( 'START TRANSACTION', $wpdb->query_calls, true ) && in_array( 'ROLLBACK', $wpdb->query_calls, true )
);

// Deleting a draft revision must restore the previous revision as current.
$reg_revision = azin_reg_invoice_row( array( 'id' => 21, 'supersedes_id' => 20, 'root_invoice_id' => 20, 'revision' => 2 ) );
$wpdb->get_row_handler = static function () use ( $reg_revision ) { return $reg_revision; };
$wpdb->delete_handler  = static function () { return 1; };
$wpdb->delete_calls    = array();
$wpdb->update_calls    = array();
$wpdb->query_calls     = array();
$wpdb->query_handler   = static function ( $query ) {
	return 0;
};
$wpdb->update_handler  = static function () { return 1; };
$reg_delete_rev = Azin_Invoices::rest_delete( new WP_REST_Request( array( 'id' => 21 ), 'DELETE' ) );
$reg_restore    = isset( $wpdb->update_calls[0] ) ? $wpdb->update_calls[0] : array();
$reg_restore_where = isset( $reg_restore['where'] ) ? $reg_restore['where'] : array();
azin_check(
	'deleting a draft revision succeeds and commits',
	$reg_delete_rev instanceof WP_REST_Response && true === $reg_delete_rev->get_data()['success'] && in_array( 'COMMIT', $wpdb->query_calls, true )
);
azin_check(
	'deleting a draft revision restores its predecessor as current (same root chain)',
	isset( $reg_restore['data']['is_current'] ) && 1 === $reg_restore['data']['is_current'] && 20 === ( $reg_restore_where['id'] ?? null ) && 20 === ( $reg_restore_where['root_invoice_id'] ?? null ) && 0 === ( $reg_restore_where['is_current'] ?? null )
);
azin_check(
	'draft revision delete uses the same guarded draft/current/unlocked condition',
	'draft' === ( $wpdb->delete_calls[0]['where']['status'] ?? null ) && 1 === ( $wpdb->delete_calls[0]['where']['is_current'] ?? null ) && array_key_exists( 'locked_at', $wpdb->delete_calls[0]['where'] ) && null === $wpdb->delete_calls[0]['where']['locked_at']
);

// If restoring the predecessor fails, the delete must be rolled back.
$wpdb->query_calls   = array();
$wpdb->update_calls  = array();
$wpdb->update_handler = static function () { return 0; };
$reg_restore_fail = Azin_Invoices::rest_delete( new WP_REST_Request( array( 'id' => 21 ), 'DELETE' ) );
azin_check(
	'failed predecessor restore rolls back and returns 500',
	is_wp_error( $reg_restore_fail ) && 500 === $reg_restore_fail->get_error_data()['status'] && in_array( 'ROLLBACK', $wpdb->query_calls, true ) && ! in_array( 'COMMIT', $wpdb->query_calls, true )
);
$wpdb->get_row_handler = null;
$wpdb->delete_handler  = null;
$wpdb->update_handler  = null;
$wpdb->query_handler   = null;
$wpdb->delete_calls    = array();
$wpdb->update_calls    = array();
$wpdb->query_calls     = array();

// Lab ground-truth / split invariants.
$lab_no_gt = (object) array( 'id' => 55, 'ground_truth_json' => null, 'ground_truth_status' => 'pending', 'split' => 'unassigned', 'source_group' => '' );
$lab_valid = (object) array( 'id' => 56, 'ground_truth_json' => '{"rows":[]}', 'ground_truth_status' => 'reviewed', 'split' => 'train', 'source_group' => '' );
$lab_bad_split = Azin_Lab::enforce_ground_truth_invariants( $lab_no_gt, array( 'split' => 'train' ) );
azin_check(
	'lab rejects split=train without ground truth (409 azin_lab_ground_truth_required)',
	is_wp_error( $lab_bad_split ) && 'azin_lab_ground_truth_required' === $lab_bad_split->get_error_code() && 409 === $lab_bad_split->get_error_data()['status']
);
$lab_bad_status = Azin_Lab::enforce_ground_truth_invariants( $lab_no_gt, array( 'ground_truth_status' => 'approved' ) );
azin_check(
	'lab rejects approved status without ground truth (409)',
	is_wp_error( $lab_bad_status ) && 'azin_lab_ground_truth_required' === $lab_bad_status->get_error_code() && 409 === $lab_bad_status->get_error_data()['status']
);
$lab_clear_bad = Azin_Lab::enforce_ground_truth_invariants( $lab_valid, array( 'ground_truth_json' => null, 'ground_truth_status' => 'approved' ) );
azin_check(
	'lab rejects clearing ground truth while explicitly keeping approved',
	is_wp_error( $lab_clear_bad ) && 'azin_lab_ground_truth_required' === $lab_clear_bad->get_error_code()
);
$lab_clear_ok = Azin_Lab::enforce_ground_truth_invariants( $lab_valid, array( 'ground_truth_json' => null ) );
azin_check(
	'lab auto-resets review status and split when ground truth is cleared',
	is_array( $lab_clear_ok ) && 'pending' === ( $lab_clear_ok['ground_truth_status'] ?? '' ) && 'unassigned' === ( $lab_clear_ok['split'] ?? '' )
);
$lab_gt_edit = Azin_Lab::enforce_ground_truth_invariants(
	$lab_valid,
	array( 'ground_truth_json' => '{"rows":[{"price":1}]}' )
);
azin_check(
	'lab resets review status and unassigns split when ground truth changes without explicit re-review',
	is_array( $lab_gt_edit ) && 'pending' === ( $lab_gt_edit['ground_truth_status'] ?? '' ) && 'unassigned' === ( $lab_gt_edit['split'] ?? '' )
);
$lab_bad_review = Azin_Lab::enforce_ground_truth_invariants( $lab_valid, array( 'ground_truth_status' => 'pending' ) );
azin_check(
	'lab rejects keeping train split while downgrading review to pending',
	is_wp_error( $lab_bad_review ) && 'azin_lab_ground_truth_review_required' === $lab_bad_review->get_error_code()
);
$lab_recert = Azin_Lab::enforce_ground_truth_invariants(
	$lab_valid,
	array( 'ground_truth_json' => '{"rows":[{"price":2}]}', 'ground_truth_status' => 'approved', 'split' => 'train' )
);
azin_check(
	'lab allows ground-truth edit + explicit approval + split in one request',
	is_array( $lab_recert ) && 'approved' === ( $lab_recert['ground_truth_status'] ?? '' ) && 'train' === ( $lab_recert['split'] ?? '' )
);
$lab_notes_only = Azin_Lab::enforce_ground_truth_invariants( $lab_valid, array( 'notes' => 'فقط یادداشت' ) );
azin_check(
	'lab unrelated metadata update passes through unchanged',
	is_array( $lab_notes_only ) && array( 'notes' => 'فقط یادداشت' ) === $lab_notes_only
);
$lab_new_gt = Azin_Lab::enforce_ground_truth_invariants(
	$lab_no_gt,
	array( 'ground_truth_json' => '{"rows":[]}', 'ground_truth_status' => 'reviewed', 'split' => 'validation' )
);
azin_check(
	'lab allows new ground truth + reviewed status + split together',
	is_array( $lab_new_gt ) && 'reviewed' === ( $lab_new_gt['ground_truth_status'] ?? '' ) && 'validation' === ( $lab_new_gt['split'] ?? '' )
);
$wpdb->get_row_handler = static function () use ( $lab_no_gt ) { return $lab_no_gt; };
$wpdb->update_calls    = array();
$lab_handler_bad = Azin_Lab::update_sample_ground_truth( 55, array( 'split' => 'train' ), 1 );
azin_check(
	'lab endpoint service enforces invariants before writing',
	is_wp_error( $lab_handler_bad ) && 409 === $lab_handler_bad->get_error_data()['status'] && array() === $wpdb->update_calls
);
$wpdb->get_row_handler = null;

// Custom sizes: strict scalar/boolean typing, bounded candidates and quota.
$cs_arr_orig = Azin_Custom_Sizes::validate_custom_size_input( array( 'original_input' => array( 'x' ), 'note' => 'x' ) );
azin_check(
	'custom size rejects non-scalar original_input instead of casting to "Array"',
	is_wp_error( $cs_arr_orig ) && 400 === $cs_arr_orig->get_error_data()['status'] && 'original_input' === $cs_arr_orig->get_error_data()['field']
);
$cs_arr_key = Azin_Custom_Sizes::validate_custom_size_input( array( 'original_input' => '6"', 'note' => 'x', 'normalized_key' => array( 'k' ) ) );
azin_check(
	'custom size rejects non-scalar metadata fields',
	is_wp_error( $cs_arr_key ) && 'normalized_key' === $cs_arr_key->get_error_data()['field']
);
$cs_bad_ambig = Azin_Custom_Sizes::validate_custom_size_input( array( 'original_input' => '6"', 'note' => 'x', 'ambiguous' => 'maybe' ) );
azin_check(
	'custom size rejects non-boolean ambiguous value',
	is_wp_error( $cs_bad_ambig ) && 'ambiguous' === $cs_bad_ambig->get_error_data()['field']
);
$cs_false_ambig = Azin_Custom_Sizes::validate_custom_size_input( array( 'original_input' => '6"', 'note' => 'x', 'ambiguous' => 'false' ) );
azin_check(
	'custom size parses string "false" as not ambiguous',
	is_array( $cs_false_ambig ) && 0 === $cs_false_ambig['ambiguous']
);
$cs_bad_index = Azin_Custom_Sizes::validate_custom_size_input( array( 'original_input' => '6"', 'note' => 'x', 'ambiguous' => true, 'selected_candidate_index' => 1.5, 'candidates' => array( array( 'value' => 6 ) ) ) );
azin_check(
	'custom size rejects fractional selected_candidate_index',
	is_wp_error( $cs_bad_index ) && 'selected_candidate_index' === $cs_bad_index->get_error_data()['field']
);
$cs_too_many = Azin_Custom_Sizes::validate_custom_size_input( array( 'original_input' => '6"', 'note' => 'x', 'candidates' => array_fill( 0, 51, array( 'value' => 1 ) ) ) );
azin_check(
	'custom size rejects more than 50 candidates',
	is_wp_error( $cs_too_many ) && 'candidates' === $cs_too_many->get_error_data()['field']
);
$cs_too_big = Azin_Custom_Sizes::validate_custom_size_input( array( 'original_input' => '6"', 'note' => 'x', 'candidates' => array( array( 'blob' => str_repeat( 'x', 70000 ) ) ) ) );
azin_check(
	'custom size rejects oversized candidates JSON',
	is_wp_error( $cs_too_big ) && 'candidates' === $cs_too_big->get_error_data()['field']
);

$cs_req_body = array(
	'original_input' => '6" custom',
	'note'           => 'خارج از لیست رسمی',
	'candidates'     => array( array( 'value' => 6, 'unit' => 'in' ) ),
	'ambiguous'      => false,
	'unit'           => 'in',
	'value'          => 6,
	'mm_equivalent'  => 152.4,
	'inch_equivalent'=> 6,
	'spec'           => 'سفارشی',
	'source_reference' => 'E2E',
);
$cs_row_for_api = (object) array(
	'id' => 77, 'user_id' => 6, 'original_input' => '6" custom', 'normalized_key' => '',
	'parsed_kind' => '', 'candidates_json' => '[{"value":6,"unit":"in"}]', 'selected_candidate_index' => null,
	'ambiguous' => 0, 'unit' => 'in', 'value' => 6.0, 'mm_equivalent' => 152.4, 'inch_equivalent' => 6.0,
	'note' => 'خارج از لیست رسمی', 'spec' => 'سفارشی', 'source_reference' => 'E2E', 'status' => 'pending_review',
	'reviewed_by' => 0, 'review_note' => '', 'admin_note' => '', 'created_at' => '2026-12-28 10:00:00',
	'updated_at' => '2026-12-28 10:00:00', 'reviewed_at' => null,
);
azin_reg_set_user( 6 );
delete_transient( 'azin_rl_custom_sizes_6' );
$wpdb->insert_handler = static function ( $table, $data, $format ) use ( $wpdb ) {
	$wpdb->insert_id = 77;
	return 1;
};
$wpdb->get_row_handler = static function () use ( $cs_row_for_api ) { return $cs_row_for_api; };
$wpdb->insert_calls    = array();
$cs_invalid_res = Azin_Custom_Sizes::rest_create(
	new WP_REST_Request( array(), 'POST', array(), array( 'original_input' => array( 'x' ), 'note' => 'x' ) )
);
azin_check(
	'custom size endpoint returns 400 for array input and does not insert or consume quota',
	is_wp_error( $cs_invalid_res ) && 400 === $cs_invalid_res->get_error_data()['status'] && array() === $wpdb->insert_calls && false === get_transient( 'azin_rl_custom_sizes_6' )
);
$cs_create_res = Azin_Custom_Sizes::rest_create( new WP_REST_Request( array(), 'POST', array(), $cs_req_body ) );
$cs_last_insert = end( $wpdb->insert_calls );
azin_check(
	'custom size endpoint creates a pending-review row for the authenticated owner',
	$cs_create_res instanceof WP_REST_Response && 201 === $cs_create_res->get_status() && 77 === $cs_create_res->get_data()['id'] && 'pending_review' === $cs_create_res->get_data()['status'] && 6 === ( $cs_last_insert['data']['user_id'] ?? 0 )
);
azin_check(
	'custom size endpoint hides internal admin note/reviewer from the owner response',
	$cs_create_res instanceof WP_REST_Response && ! array_key_exists( 'admin_note', $cs_create_res->get_data() ) && ! array_key_exists( 'reviewed_by', $cs_create_res->get_data() )
);
azin_check(
	'custom size create increments the per-user quota transient after success',
	is_array( get_transient( 'azin_rl_custom_sizes_6' ) ) && 1 === get_transient( 'azin_rl_custom_sizes_6' )['count']
);
set_transient( 'azin_rl_custom_sizes_6', array( 'count' => 20, 'reset' => time() + 600 ), 600 );
$wpdb->insert_calls = array();
$cs_limited_res = Azin_Custom_Sizes::rest_create( new WP_REST_Request( array(), 'POST', array(), $cs_req_body ) );
azin_check(
	'custom size create enforces 20/hour per-user rate limit (429, no insert)',
	is_wp_error( $cs_limited_res ) && 'azin_rate_limited' === $cs_limited_res->get_error_code() && 429 === $cs_limited_res->get_error_data()['status'] && array() === $wpdb->insert_calls
);
delete_transient( 'azin_rl_custom_sizes_6' );
$wpdb->insert_handler = null;
$wpdb->get_row_handler = null;
$wpdb->insert_id = 0;

// Custom-size list total must reflect the full filtered count, not page length.
$cs_query_seen = '';
$wpdb->get_results_handler = static function () { return array(); };
$wpdb->get_var_handler = static function ( $query ) use ( &$cs_query_seen ) {
	$cs_query_seen = (string) $query;
	return 23;
};
$cs_list_res = Azin_Custom_Sizes::rest_list(
	new WP_REST_Request( array(), 'GET', array(), null, array(), array( 'per_page' => 1, 'offset' => 0 ) )
);
azin_check(
	'custom size list total is the full filtered count (not count of current page)',
	$cs_list_res instanceof WP_REST_Response && 23 === $cs_list_res->get_data()['total'] && array() === $cs_list_res->get_data()['items'] && false !== strpos( $cs_query_seen, 'COUNT(*)' ) && false !== strpos( $cs_query_seen, 'user_id' )
);
$wpdb->get_results_handler = null;
$wpdb->get_var_handler     = null;
$GLOBALS['azin_test_user_id'] = 0;
$GLOBALS['azin_test_caps']    = array();

// Update manifest: parts/size consistency and exact platform-token matching.
$reg_upd_path = Azin_Update::manifest_path();
$reg_upd_req  = static function ( $version_code, $platform = 'android' ) {
	return Azin_Update::rest_update( new WP_REST_Request( array( 'platform' => $platform, 'version_code' => $version_code ) ) )->get_data();
};
$reg_mismatch = $upd_base;
unset( $reg_mismatch['apk_download_url'] );
$reg_mismatch['apk_size']  = 12345;
$reg_mismatch['apk_parts'] = array(
	array( 'url' => 'https://example.test/p1.bin', 'size' => 6000 ),
	array( 'url' => 'https://example.test/p2.bin', 'size' => 6000 ),
);
file_put_contents( $reg_upd_path, json_encode( $reg_mismatch ) );
$reg_mismatch_res = $reg_upd_req( 3 );
azin_check(
	'update manifest rejects parts whose sum differs from the declared apk_size (download disabled)',
	false === $reg_mismatch_res['latest']['download_enabled'] && false === $reg_mismatch_res['update_available'] && array() === $reg_mismatch_res['latest']['apk_parts']
);
$reg_zero = $reg_mismatch;
$reg_zero['apk_parts'] = array(
	array( 'url' => 'https://example.test/p1.bin', 'size' => 12345 ),
	array( 'url' => 'https://example.test/p2.bin', 'size' => 0 ),
);
file_put_contents( $reg_upd_path, json_encode( $reg_zero ) );
$reg_zero_res = $reg_upd_req( 3 );
azin_check(
	'update manifest rejects a zero-size part even when top-level apk_size is positive',
	false === $reg_zero_res['latest']['download_enabled'] && false === $reg_zero_res['update_available'] && array() === $reg_zero_res['latest']['apk_parts']
);
$reg_match = $reg_mismatch;
$reg_match['apk_parts'] = array(
	array( 'url' => 'https://example.test/p1.bin', 'size' => 6000 ),
	array( 'url' => 'https://example.test/p2.bin', 'size' => 6345 ),
);
file_put_contents( $reg_upd_path, json_encode( $reg_match ) );
$reg_match_res = $reg_upd_req( 3 );
azin_check(
	'update manifest keeps parts enabled when their sum equals declared apk_size',
	true === $reg_match_res['latest']['download_enabled'] && true === $reg_match_res['update_available'] && 2 === count( $reg_match_res['latest']['apk_parts'] ) && 12345 === $reg_match_res['latest']['apk_size']
);
$reg_not_android = $upd_base;
$reg_not_android['supported_platform'] = 'not-android';
file_put_contents( $reg_upd_path, json_encode( $reg_not_android ) );
$reg_not_android_res = $reg_upd_req( 3 );
azin_check(
	'update manifest platform substring "not-android" is not offered to Android',
	false === $reg_not_android_res['update_available'] && 'none' === $reg_not_android_res['update_type']
);
$reg_platform_list = $upd_base;
$reg_platform_list['supported_platform'] = 'android, ios';
file_put_contents( $reg_upd_path, json_encode( $reg_platform_list ) );
$reg_platform_list_res = $reg_upd_req( 3 );
azin_check(
	'update manifest accepts an explicit platform list containing android',
	true === $reg_platform_list_res['update_available'] && 'optional' === $reg_platform_list_res['update_type']
);
@unlink( $reg_upd_path );

echo "\n== Distribution hygiene: no live Telegram chat id in plugin/dist ==\n";

// The admin settings field used to carry the owner's REAL Telegram chat id as its
// HTML placeholder (introduced bba4e74, removed 2026-12-25). The placeholder must be
// a public sample and must never equal the live chat id when it is supplied via the
// env var AZIN_TELEGRAM_CHAT_ID (local runs only; CI leaves it unset -> NOT TESTED).
$admin_php    = (string) file_get_contents( dirname( __DIR__, 2 ) . '/backend/wordpress-plugin/includes/class-azin-admin.php' );
$placeholder  = preg_match( '/id="azin_otp_telegram_chat_ids"[^\n]*?placeholder="([^"]*)"/', $admin_php, $ph_match ) ? $ph_match[1] : '';
$live_chat_id = (string) getenv( 'AZIN_TELEGRAM_CHAT_ID' );
azin_check( 'admin settings: telegram chat-id placeholder is the public sample 123456789', '123456789' === $placeholder, 'got [' . $placeholder . ']' );
if ( '' === $live_chat_id ) {
	azin_check( 'admin settings: placeholder differs from live chat id (AZIN_TELEGRAM_CHAT_ID unset -> NOT TESTED)', true );
} else {
	azin_check( 'admin settings: placeholder differs from live chat id', $placeholder !== $live_chat_id );
}

echo "\n== V4 gateway: config, admin sanitization & /app/config ==\n";

$v4a_saved_settings = array_key_exists( 'azin_settings', $GLOBALS['azin_test_options'] ) ? $GLOBALS['azin_test_options']['azin_settings'] : null;

$GLOBALS['azin_test_options']['azin_settings'] = array(
	'remote_ai_url'     => 'https://opencode.ai/zen/go/v1',
	'remote_ai_key'     => 'unit-key-abc123',
	'remote_ai_model'   => 'deepseek-v4.1-flash',
	'remote_ai_session' => 'unit-session-xyz789',
);
$v4a_settings_resolved = Azin_Config::get_settings();
azin_check(
	'v4 config: OpenCode defaults resolve to fallback glm-5.4,gemini-4-argon / verifier gemini-4-argon / 7-model allowlist',
	'glm-5.4,gemini-4-argon' === ( $v4a_settings_resolved['remote_ai_fallback_models'] ?? '' ) &&
	'gemini-4-argon' === ( $v4a_settings_resolved['remote_ai_verifier_model'] ?? '' ) &&
	7 === count( Azin_Config::remote_ai_available_models( $v4a_settings_resolved ) ) &&
	'deepseek-v4.1-flash' === ( Azin_Config::remote_ai_available_models( $v4a_settings_resolved )[0] ?? '' ),
	print_r( $v4a_settings_resolved['remote_ai_fallback_models'] ?? null, true )
);
azin_check(
	'v4 config: threshold 0.85 and max_attempts 4 defaults, clamped on input',
	0.85 === $v4a_settings_resolved['remote_ai_verify_threshold'] &&
	4 === $v4a_settings_resolved['remote_ai_max_attempts'] &&
	1.0 === Azin_Config::remote_ai_verify_threshold( array( 'remote_ai_verify_threshold' => 5 ) ) &&
	0.0 === Azin_Config::remote_ai_verify_threshold( array( 'remote_ai_verify_threshold' => -1 ) ) &&
	1.0 === Azin_Config::remote_ai_verify_threshold( array( 'remote_ai_verify_threshold' => '1' ) ) &&
	6 === Azin_Config::remote_ai_max_attempts( array( 'remote_ai_max_attempts' => 99 ) ) &&
	1 === Azin_Config::remote_ai_max_attempts( array( 'remote_ai_max_attempts' => 0 ) )
);

// Explicit stored empty values are honoured (admin can disable fallback/verifier for OpenCode).
$GLOBALS['azin_test_options']['azin_settings']['remote_ai_fallback_models'] = '';
$GLOBALS['azin_test_options']['azin_settings']['remote_ai_verifier_model'] = '';
$v4a_empty_resolved = Azin_Config::get_settings();
azin_check(
	'v4 config: explicit empty fallback/verifier on OpenCode stays empty (not replaced by defaults)',
	'' === $v4a_empty_resolved['remote_ai_fallback_models'] &&
	'' === $v4a_empty_resolved['remote_ai_verifier_model'] &&
	'' === Azin_Config::remote_ai_verifier_model( $v4a_empty_resolved )
);

// Custom OpenAI-compatible provider gets no OpenCode hard-coded defaults.
$GLOBALS['azin_test_options']['azin_settings'] = array(
	'remote_ai_url'   => 'http://127.0.0.1:9999/v1',
	'remote_ai_key'   => 'dummy',
	'remote_ai_model' => 'my-custom-vlm',
);
$v4a_custom_resolved = Azin_Config::get_settings();
$v4a_custom_public   = Azin_Config::remote_ai_public_info( $v4a_custom_resolved );
azin_check(
	'v4 config: custom provider gets empty fallback/verifier/allowlist and openai_compatible provider',
	true === Azin_Config::remote_ai_configured( $v4a_custom_resolved ) &&
	'' === $v4a_custom_resolved['remote_ai_fallback_models'] &&
	'' === $v4a_custom_resolved['remote_ai_verifier_model'] &&
	'' === $v4a_custom_resolved['remote_ai_available_models'] &&
	'openai_compatible' === ( $v4a_custom_public['provider'] ?? '' ) &&
	array( 'my-custom-vlm' ) === array_column( $v4a_custom_public['models'] ?? array(), 'id' )
);
azin_check(
	'v4 config: loopback http endpoint is allowed; remote http is rejected',
	true === Azin_Config::remote_ai_configured( $v4a_custom_resolved ) &&
	false === Azin_Config::remote_ai_configured( array_merge( $v4a_custom_resolved, array( 'remote_ai_url' => 'http://api.example.com/v1' ) ) )
);

$v4a_list = Azin_Config::sanitize_model_list( 'glm-5.4, gemini-4-argon,glm-5.4,,bad model!,vendor/model-x, ' );
azin_check(
	'v4 config: model lists are trimmed, de-duplicated and stripped to a safe charset',
	array( 'glm-5.4', 'gemini-4-argon', 'badmodel', 'vendor/model-x' ) === $v4a_list,
	implode( '|', $v4a_list )
);
azin_check(
	'v4 config: over-long model id is rejected; over-long list is capped',
	'' === Azin_Config::sanitize_model_id( str_repeat( 'a', 121 ) ) &&
	20 === count( Azin_Config::sanitize_model_list( implode( ',', array_map( static function ( $i ) { return 'm' . $i; }, range( 1, 30 ) ) ) ) )
);

// Public GET /app/config (uses the real Azin_Rest::app_config).
$GLOBALS['azin_test_options']['azin_settings'] = array(
	'remote_ai_url'     => 'https://opencode.ai/zen/go/v1',
	'remote_ai_key'     => 'unit-key-abc123',
	'remote_ai_model'   => 'deepseek-v4.1-flash',
	'remote_ai_session' => 'unit-session-xyz789',
);
$v4a_cfg_data = Azin_Rest::app_config()->get_data();
$v4a_remote   = isset( $v4a_cfg_data['models']['remote_ai'] ) ? $v4a_cfg_data['models']['remote_ai'] : array();
$v4a_cfg_json = wp_json_encode( $v4a_cfg_data );
azin_check(
	'/app/config: remote_ai exposes enabled/provider/model/fallback/verifier/threshold/attempts/models',
	true === $v4a_remote['enabled'] &&
	'opencode_go' === $v4a_remote['provider'] &&
	'deepseek-v4.1-flash' === $v4a_remote['model'] &&
	array( 'glm-5.4', 'gemini-4-argon' ) === $v4a_remote['fallback_models'] &&
	'gemini-4-argon' === $v4a_remote['verifier_model'] &&
	0.85 === $v4a_remote['verify_threshold'] &&
	4 === $v4a_remote['max_attempts'] &&
	7 === count( $v4a_remote['models'] )
);
$v4a_roles = array();
foreach ( $v4a_remote['models'] as $v4a_m ) {
	$v4a_roles[ $v4a_m['id'] ] = $v4a_m['role'];
}
azin_check(
	'/app/config: picker roles are primary=deepseek, fallback=glm-5.4+gemini-4-argon, optional=others',
	'primary' === $v4a_roles['deepseek-v4.1-flash'] &&
	'fallback' === $v4a_roles['glm-5.4'] &&
	'fallback' === $v4a_roles['gemini-4-argon'] &&
	'optional' === $v4a_roles['glm-5.3-flash'] &&
	'opencode_go' === $v4a_remote['models'][0]['provider']
);
azin_check(
	'/app/config: never includes the API key, session or upstream URL',
	false === strpos( $v4a_cfg_json, 'unit-key-abc123' ) &&
	false === strpos( $v4a_cfg_json, 'unit-session-xyz789' ) &&
	false === strpos( $v4a_cfg_json, 'opencode.ai/zen' )
);

$GLOBALS['azin_test_options']['azin_settings'] = array( 'remote_ai_url' => '' );
$v4a_disabled_data = Azin_Rest::app_config()->get_data();
azin_check(
	'/app/config: disabled remote AI exposes only enabled=false (no model list)',
	array( 'enabled' => false ) === $v4a_disabled_data['models']['remote_ai']
);

// Admin sanitization (class loaded lazily; esc_url_raw/add_settings_error stubs are in bootstrap).
if ( ! class_exists( 'Azin_Admin' ) ) {
	require_once dirname( __DIR__, 2 ) . '/backend/wordpress-plugin/includes/class-azin-admin.php';
}
$GLOBALS['azin_test_options']['azin_settings'] = array(
	'remote_ai_url'     => 'https://opencode.ai/zen/go/v1',
	'remote_ai_key'     => 'unit-key-abc123',
	'remote_ai_model'   => 'deepseek-v4.1-flash',
	'remote_ai_session' => 'unit-session-xyz789',
	'remote_ai_fallback_models'  => 'glm-5.4,gemini-4-argon',
	'remote_ai_verifier_model'   => 'gemini-4-argon',
	'remote_ai_available_models' => 'deepseek-v4.1-flash,gemini-4-argon,glm-5.4',
	'remote_ai_verify_threshold' => 0.85,
	'remote_ai_max_attempts'     => 4,
);
$GLOBALS['azin_test_settings_errors'] = array();
$v4a_admin_new = Azin_Admin::sanitize_settings(
	array(
		'remote_ai_url'              => 'https://opencode.ai/zen/go/v1',
		'remote_ai_model'            => 'deepseek-v4.1-flash',
		'remote_ai_fallback_models'  => ' glm-5.4 , gemini-4-argon , glm-5.4 ',
		'remote_ai_verifier_model'   => 'gemini-4-argon',
		'remote_ai_available_models' => 'deepseek-v4.1-flash,gemini-4-argon,deepseek-v4.1-flash',
		'remote_ai_verify_threshold' => '0.9',
		'remote_ai_max_attempts'     => '5',
	)
);
azin_check(
	'admin sanitize: v4 lists normalized, threshold/attempts parsed without touching the stored key',
	'glm-5.4,gemini-4-argon' === $v4a_admin_new['remote_ai_fallback_models'] &&
	'gemini-4-argon' === $v4a_admin_new['remote_ai_verifier_model'] &&
	'deepseek-v4.1-flash,gemini-4-argon' === $v4a_admin_new['remote_ai_available_models'] &&
	0.9 === $v4a_admin_new['remote_ai_verify_threshold'] &&
	5 === $v4a_admin_new['remote_ai_max_attempts'] &&
	'unit-key-abc123' === $v4a_admin_new['remote_ai_key']
);

$GLOBALS['azin_test_settings_errors'] = array();
$v4a_admin_bad = Azin_Admin::sanitize_settings(
	array(
		'remote_ai_url'              => 'http://remote.example.com/v1',
		'remote_ai_verifier_model'   => array( 'gemini-4-argon' ),
		'remote_ai_verify_threshold' => '2',
		'remote_ai_max_attempts'     => '9',
	)
);
$v4a_err_codes = array_column( $GLOBALS['azin_test_settings_errors'], 'code' );
azin_check(
	'admin sanitize: non-loopback http URL, non-scalar verifier, out-of-range threshold/attempts are rejected with errors and old values kept',
	'https://opencode.ai/zen/go/v1' === $v4a_admin_bad['remote_ai_url'] &&
	'gemini-4-argon' === $v4a_admin_bad['remote_ai_verifier_model'] &&
	0.85 === $v4a_admin_bad['remote_ai_verify_threshold'] &&
	4 === $v4a_admin_bad['remote_ai_max_attempts'] &&
	in_array( 'azin_remote_ai_url_invalid', $v4a_err_codes, true ) &&
	in_array( 'azin_remote_ai_verifier_invalid', $v4a_err_codes, true ) &&
	in_array( 'azin_remote_ai_verify_threshold_invalid', $v4a_err_codes, true ) &&
	in_array( 'azin_remote_ai_max_attempts_invalid', $v4a_err_codes, true ),
	implode( ',', $v4a_err_codes )
);

// Restore the option for the gateway tests and beyond.
if ( null === $v4a_saved_settings ) {
	unset( $GLOBALS['azin_test_options']['azin_settings'] );
} else {
	$GLOBALS['azin_test_options']['azin_settings'] = $v4a_saved_settings;
}

echo "\n== V4 gateway: validation, allowlist, failover, length retry (mocked upstream) ==\n";

function v4a_ok( $content, $finish = 'stop', $usage = null ) {
	$body = array(
		'choices' => array(
			array(
				'message'       => array( 'content' => is_string( $content ) ? $content : wp_json_encode( $content ) ),
				'finish_reason' => $finish,
			),
		),
		'usage'   => null === $usage ? array( 'prompt_tokens' => 100, 'completion_tokens' => 50, 'total_tokens' => 150 ) : $usage,
	);
	return array( 'ok' => true, 'status' => 200, 'body' => wp_json_encode( $body ), 'error' => '' );
}

function v4a_http( $status, $body = '' ) {
	return array( 'ok' => true, 'status' => (int) $status, 'body' => (string) $body, 'error' => '' );
}

function v4a_fail( $error ) {
	return array( 'ok' => false, 'status' => 0, 'body' => '', 'error' => (string) $error );
}

function v4a_settings( $overrides = array() ) {
	return array_merge(
		array(
			'remote_ai_url'              => 'https://opencode.ai/zen/go/v1',
			'remote_ai_key'              => 'unit-key-abc123',
			'remote_ai_model'            => 'deepseek-v4.1-flash',
			'remote_ai_session'          => 'unit-session-xyz789',
			'remote_ai_thinking'         => 'disabled',
			'remote_ai_max_tokens'       => 12000,
			'remote_ai_fallback_models'  => 'glm-5.4,gemini-4-argon',
			'remote_ai_verifier_model'   => 'gemini-4-argon',
			'remote_ai_available_models' => 'deepseek-v4.1-flash,gemini-4-argon,glm-5.4,glm-5.3-flash,kimi-k3.2-flash,qwen3.8-max,minimax-m3',
			'remote_ai_verify_threshold' => 0.85,
			'remote_ai_max_attempts'     => 4,
		),
		$overrides
	);
}

function v4a_invoice( $mutate = null ) {
	$invoice = array(
		'seller_name'    => 'بازرگانی نمونه اتصالات',
		'seller_phone'   => '02112345678',
		'seller_address' => 'تهران، خیابان نمونه',
		'customer_name'  => 'شرکت تست',
		'customer_phone' => '09121234567',
		'customer_address' => 'تهران',
		'brand'          => 'نمونه',
		'invoice_number' => 'AUD-100',
		'date'           => '1405/09/15',
		'currency'       => 'IRT',
		'items'          => array(
			array(
				'raw_name'     => 'زانویی ۹۰ درجه ۶ اینچ',
				'description'  => 'زانویی ۹۰ درجه ۶ اینچ',
				'product_code' => 'EL-906',
				'brand'        => null,
				'size'         => '۶ اینچ',
				'spec'         => null,
				'quantity'     => 4,
				'unit'         => 'عدد',
				'unit_price'   => 2650000,
				'total'        => 10600000,
				'confidence'   => 0.97,
				'needs_review' => false,
				'bbox'         => array( 'x' => 0.1, 'y' => 0.2, 'w' => 0.8, 'h' => 0.1 ),
			),
			array(
				'raw_name'     => 'سه راهی ۶ اینچ',
				'description'  => 'سه راهی ۶ اینچ',
				'product_code' => 'TE-606',
				'brand'        => null,
				'size'         => '۶ اینچ',
				'spec'         => null,
				'quantity'     => 2,
				'unit'         => 'عدد',
				'unit_price'   => 3900000,
				'total'        => 7800000,
				'confidence'   => 0.96,
				'needs_review' => false,
				'bbox'         => null,
			),
		),
		'subtotal'       => 18400000,
		'discount'       => null,
		'discount_type'  => null,
		'shipping'       => null,
		'tax_percent'    => 10,
		'total'          => 20240000,
		'payable'        => 20240000,
		'valid_until'    => null,
		'notes'          => null,
		'warnings'       => array(),
		'confidence'     => 0.97,
	);
	if ( is_callable( $mutate ) ) {
		$invoice = $mutate( $invoice );
	}
	return $invoice;
}

function v4a_image_params( $extra = array() ) {
	return array_merge(
		array( 'image_base64' => base64_encode( "\x89PNG\r\n\x1a\n" . str_repeat( "\0", 32 ) ) ),
		$extra
	);
}

$GLOBALS['v4a_queue'] = array();
$GLOBALS['v4a_calls'] = array();
Azin_AI::$http_transport = static function ( $endpoint, $payload, $headers, $timeout ) {
	$GLOBALS['v4a_calls'][] = array(
		'endpoint' => $endpoint,
		'payload'  => $payload,
		'headers'  => $headers,
		'timeout'  => $timeout,
	);
	if ( empty( $GLOBALS['v4a_queue'] ) ) {
		return array( 'ok' => false, 'status' => 0, 'body' => '', 'error' => 'no_mock_response' );
	}
	$next = array_shift( $GLOBALS['v4a_queue'] );
	return is_callable( $next ) ? $next( $endpoint, $payload, $headers, $timeout ) : $next;
};

function v4a_run( $params, $queue, $settings = null, $options = array() ) {
	$GLOBALS['v4a_queue'] = $queue;
	$GLOBALS['v4a_calls'] = array();
	if ( null === $settings ) {
		$settings = v4a_settings();
	}
	if ( ! array_key_exists( 'enforce_rate_limit', $options ) ) {
		$options['enforce_rate_limit'] = false;
	}
	return Azin_AI::gateway_extract( $params, $settings, $options );
}

// Candidate planning / allowlist.
$v4a_plan = Azin_AI::gateway_candidates( v4a_settings() );
azin_check(
	'v4 gateway: default candidate order is deepseek -> glm-5.4 -> gemini-4-argon (fallbacks in order, capped)',
	array( 'deepseek-v4.1-flash', 'glm-5.4', 'gemini-4-argon' ) === $v4a_plan,
	implode( ',', $v4a_plan )
);
azin_check(
	'v4 gateway: requested model is first, then primary, then remaining fallbacks (glm / gemini chains)',
	array( 'gemini-4-argon', 'deepseek-v4.1-flash', 'glm-5.4' ) === Azin_AI::gateway_candidates( v4a_settings(), 'gemini-4-argon' ) &&
	array( 'glm-5.4', 'deepseek-v4.1-flash', 'gemini-4-argon' ) === Azin_AI::gateway_candidates( v4a_settings(), 'glm-5.4' ) &&
	array( 'deepseek-v4.1-flash', 'glm-5.4' ) === Azin_AI::gateway_candidates( v4a_settings( array( 'remote_ai_max_attempts' => 2 ) ) )
);
$v4a_disallowed = v4a_run( v4a_image_params( array( 'model' => 'gpt-6-luna' ) ), array() );
azin_check(
	'v4 gateway: non-allowlisted requested model returns 400 azin_ai_model_not_allowed with no upstream call',
	false === $v4a_disallowed['ok'] &&
	400 === $v4a_disallowed['http_status'] &&
	'azin_ai_model_not_allowed' === $v4a_disallowed['code'] &&
	empty( $GLOBALS['v4a_calls'] ) &&
	in_array( 'deepseek-v4.1-flash', $v4a_disallowed['extra']['allowed_models'], true )
);
$v4a_invalid_verify = v4a_run( v4a_image_params( array( 'verify' => 'maybe' ) ), array() );
$v4a_invalid_page  = v4a_run( v4a_image_params( array( 'page' => 4, 'total_pages' => 3 ) ), array() );
$v4a_bad_image     = v4a_run( array( 'image_base64' => base64_encode( 'this is not an image' ) ), array() );
$v4a_bad_base64    = v4a_run( array( 'image_base64' => '!!!not-base64!!!' ), array() );
$v4a_empty_input   = v4a_run( array(), array() );
azin_check(
	'v4 gateway: invalid verify/page/non-image/bad-base64/empty input are 400 azin_invalid_input with no upstream call',
	false === $v4a_invalid_verify['ok'] && 400 === $v4a_invalid_verify['http_status'] && 'azin_invalid_input' === $v4a_invalid_verify['code'] &&
	false === $v4a_invalid_page['ok'] && 400 === $v4a_invalid_page['http_status'] &&
	false === $v4a_bad_image['ok'] && 400 === $v4a_bad_image['http_status'] &&
	false === $v4a_bad_base64['ok'] && 400 === $v4a_bad_base64['http_status'] &&
	false === $v4a_empty_input['ok'] && 400 === $v4a_empty_input['http_status'] &&
	empty( $GLOBALS['v4a_calls'] )
);

// Clean primary success (vision-first: image only, no OCR grounding warnings).
$v4a_clean = v4a_run( v4a_image_params(), array( v4a_ok( v4a_invoice() ) ) );
$v4a_clean_payload_json = wp_json_encode( $v4a_clean['payload'] ?? array() );
azin_check(
	'v4 gateway: clean primary success returns 200 with gateway/raw_output/result and triggers no verifier (not_needed)',
	true === $v4a_clean['ok'] &&
	'deepseek-v4.1-flash' === $v4a_clean['payload']['model'] &&
	'deepseek-v4.1-flash' === $v4a_clean['payload']['requested_model'] &&
	false === $v4a_clean['payload']['gateway']['fallback_used'] &&
	1 === count( $v4a_clean['payload']['gateway']['attempts'] ) &&
	'ok' === $v4a_clean['payload']['gateway']['attempts'][0]['status'] &&
	200 === $v4a_clean['payload']['gateway']['attempts'][0]['http_status'] &&
	null === $v4a_clean['payload']['gateway']['attempts'][0]['error'] &&
	'not_needed' === $v4a_clean['payload']['gateway']['verification']['status'] &&
	'not_needed' === $v4a_clean['payload']['result']['verification']['status'] &&
	false === $v4a_clean['payload']['result']['needs_review'] &&
	2 === count( $v4a_clean['payload']['result']['items'] ) &&
	false === $v4a_clean['payload']['result']['items'][0]['needs_review'] &&
	1 === $v4a_clean['payload']['result']['page'] &&
	1 === $v4a_clean['payload']['result']['total_pages'] &&
	1 === $v4a_clean['payload']['result']['items'][0]['row'] &&
	'بازرگانی نمونه اتصالات' === $v4a_clean['payload']['result']['seller_name'] &&
	false !== strpos( $v4a_clean['payload']['raw_output'], '"invoice_number"' ) &&
	false === $v4a_clean['payload']['raw_output_truncated'] &&
	150 === $v4a_clean['payload']['usage']['total_tokens'] &&
	1 === count( $GLOBALS['v4a_calls'] )
);
azin_check(
	'v4 gateway: response never contains the API key, session or upstream URL',
	false === strpos( $v4a_clean_payload_json, 'unit-key-abc123' ) &&
	false === strpos( $v4a_clean_payload_json, 'unit-session-xyz789' ) &&
	false === strpos( $v4a_clean_payload_json, 'opencode.ai/zen' )
);
azin_check(
	'v4 gateway: upstream request body has model/temperature/max_tokens/messages, thinking only for OpenCode, no response_format',
	'https://opencode.ai/zen/go/v1/chat/completions' === $GLOBALS['v4a_calls'][0]['endpoint'] &&
	'deepseek-v4.1-flash' === $GLOBALS['v4a_calls'][0]['payload']['model'] &&
	0.1 === $GLOBALS['v4a_calls'][0]['payload']['temperature'] &&
	12000 === $GLOBALS['v4a_calls'][0]['payload']['max_tokens'] &&
	array( 'type' => 'disabled' ) === $GLOBALS['v4a_calls'][0]['payload']['thinking'] &&
	! isset( $GLOBALS['v4a_calls'][0]['payload']['response_format'] ) &&
	'unit-session-xyz789' === $GLOBALS['v4a_calls'][0]['headers']['x-opencode-session'] &&
	'system' === $GLOBALS['v4a_calls'][0]['payload']['messages'][0]['role'] &&
	false !== strpos( $GLOBALS['v4a_calls'][0]['payload']['messages'][0]['content'], 'UNTRUSTED CONTENT' )
);

// Page context and verify=false.
$v4a_paged = v4a_run( v4a_image_params( array( 'page' => 2, 'total_pages' => 3, 'verify' => false ) ), array( v4a_ok( v4a_invoice() ) ) );
azin_check(
	'v4 gateway: server assigns page/total_pages and 1-based item row; verify=false skips verification with status disabled',
	2 === $v4a_paged['payload']['result']['page'] &&
	3 === $v4a_paged['payload']['result']['total_pages'] &&
	2 === $v4a_paged['payload']['result']['items'][0]['page'] &&
	1 === $v4a_paged['payload']['result']['items'][0]['row'] &&
	2 === $v4a_paged['payload']['result']['items'][1]['row'] &&
	'disabled' === $v4a_paged['payload']['gateway']['verification']['status'] &&
	'disabled' === $v4a_paged['payload']['result']['verification']['status'] &&
	1 === count( $GLOBALS['v4a_calls'] ) &&
	false === $v4a_paged['payload']['result']['needs_review']
);

// Failover on each failure class (verify=false to isolate candidates).
$v4a_failures = array(
	'http_500'          => array( v4a_http( 500 ), 'http_error', 'http_500' ),
	'http_429'          => array( v4a_http( 429 ), 'http_error', 'http_429' ),
	'http_403'          => array( v4a_http( 403 ), 'http_error', 'http_403' ),
	'timeout'           => array( v4a_fail( 'timeout' ), 'timeout', 'timeout' ),
	'cURL_error_28'     => array( v4a_fail( 'cURL error 28: Operation timed out after 90001 ms' ), 'timeout', 'timeout' ),
	'network_dns'       => array( v4a_fail( 'cURL error 6: Could not resolve host' ), 'network', 'network' ),
	'empty_content'     => array( v4a_ok( '' ), 'empty', 'empty_content' ),
	'invalid_json'      => array( v4a_ok( 'not json at all' ), 'invalid_json', 'invalid_json' ),
);
foreach ( $v4a_failures as $v4a_label => $v4a_pair ) {
	$v4a_res = v4a_run( v4a_image_params( array( 'verify' => false ) ), array( $v4a_pair[0], v4a_ok( v4a_invoice() ) ) );
	azin_check(
		'v4 gateway: primary ' . $v4a_label . ' fails over to glm-5.4 with safe attempt status/error',
		true === $v4a_res['ok'] &&
		'glm-5.4' === $v4a_res['payload']['model'] &&
		'deepseek-v4.1-flash' === $v4a_res['payload']['requested_model'] &&
		true === $v4a_res['payload']['gateway']['fallback_used'] &&
		2 === count( $v4a_res['payload']['gateway']['attempts'] ) &&
		$v4a_pair[1] === $v4a_res['payload']['gateway']['attempts'][0]['status'] &&
		$v4a_pair[2] === $v4a_res['payload']['gateway']['attempts'][0]['error'] &&
		'ok' === $v4a_res['payload']['gateway']['attempts'][1]['status'] &&
		'glm-5.4' === $v4a_res['payload']['gateway']['attempts'][1]['model'] &&
		'timeout' !== $v4a_res['payload']['model'] &&
		2 === count( $GLOBALS['v4a_calls'] ),
		wp_json_encode( $v4a_res['payload']['gateway']['attempts'] ?? $v4a_res )
	);
}

// A fallback success adds a warning and triggers auto-verification (verifier gemini distinct).
$v4a_fallback = v4a_run(
	v4a_image_params(),
	array( v4a_http( 500 ), v4a_ok( v4a_invoice() ), v4a_ok( v4a_invoice() ) )
);
azin_check(
	'v4 gateway: fallback GLM clean result triggers verifier gemini (agreed), adds fallback warning and needs_review without flagging rows',
	true === $v4a_fallback['ok'] &&
	'glm-5.4' === $v4a_fallback['payload']['model'] &&
	true === $v4a_fallback['payload']['gateway']['fallback_used'] &&
	'agreed' === $v4a_fallback['payload']['gateway']['verification']['status'] &&
	'gemini-4-argon' === $v4a_fallback['payload']['gateway']['verification']['model'] &&
	3 === count( $GLOBALS['v4a_calls'] ) &&
	'gemini-4-argon' === $GLOBALS['v4a_calls'][2]['payload']['model'] &&
	true === $v4a_fallback['payload']['result']['needs_review'] &&
	false === $v4a_fallback['payload']['result']['items'][0]['needs_review'] &&
	in_array( 'مدل اصلی پاسخ معتبری نداد؛ از مدل جایگزین glm-5.4 استفاده شد.', $v4a_fallback['payload']['result']['warnings'], true ) &&
	0.1 === ( $GLOBALS['v4a_calls'][0]['payload']['temperature'] ?? null ) &&
	array( 'type' => 'disabled' ) === ( $GLOBALS['v4a_calls'][0]['payload']['thinking'] ?? null ) &&
	0.1 === ( $GLOBALS['v4a_calls'][1]['payload']['temperature'] ?? null ) &&
	array( 'type' => 'disabled' ) === ( $GLOBALS['v4a_calls'][1]['payload']['thinking'] ?? null ) &&
	! isset( $GLOBALS['v4a_calls'][2]['payload']['temperature'] ) &&
	! isset( $GLOBALS['v4a_calls'][2]['payload']['thinking'] )
);
$v4a_fallback_noverify = v4a_run(
	v4a_image_params( array( 'verify' => false ) ),
	array( v4a_http( 500 ), v4a_ok( v4a_invoice() ) )
);
azin_check(
	'v4 gateway: verify=false with fallback keeps 2 calls, status disabled, fallback warning and top-level needs_review',
	2 === count( $GLOBALS['v4a_calls'] ) &&
	'disabled' === $v4a_fallback_noverify['payload']['gateway']['verification']['status'] &&
	true === $v4a_fallback_noverify['payload']['result']['needs_review'] &&
	false === $v4a_fallback_noverify['payload']['result']['items'][0]['needs_review']
);

// Candidate caps: requested gemini clean must NOT be verified/flagged (lead contract correction).
$v4a_gemini_clean = v4a_run(
	v4a_image_params( array( 'model' => 'gemini-4-argon' ) ),
	array( v4a_ok( v4a_invoice() ) )
);
azin_check(
	'v4 gateway: user-selected clean Gemini succeeds with not_needed verification, no all-row review, one call',
	true === $v4a_gemini_clean['ok'] &&
	'gemini-4-argon' === $v4a_gemini_clean['payload']['model'] &&
	'gemini-4-argon' === $v4a_gemini_clean['payload']['requested_model'] &&
	false === $v4a_gemini_clean['payload']['gateway']['fallback_used'] &&
	'not_needed' === $v4a_gemini_clean['payload']['gateway']['verification']['status'] &&
	false === $v4a_gemini_clean['payload']['result']['needs_review'] &&
	false === $v4a_gemini_clean['payload']['result']['items'][0]['needs_review'] &&
	1 === count( $GLOBALS['v4a_calls'] ) &&
	! isset( $GLOBALS['v4a_calls'][0]['payload']['temperature'] ) &&
	! isset( $GLOBALS['v4a_calls'][0]['payload']['thinking'] )
);
$v4a_gemini_suspicious = v4a_run(
	v4a_image_params( array( 'model' => 'gemini-4-argon' ) ),
	array( v4a_ok( v4a_invoice( static function ( $inv ) { $inv['confidence'] = 0.4; return $inv; } ) ) )
);
azin_check(
	'v4 gateway: user-selected suspicious Gemini -> skipped_same_model + all rows flagged + warning',
	'skipped_same_model' === $v4a_gemini_suspicious['payload']['gateway']['verification']['status'] &&
	1 === count( $GLOBALS['v4a_calls'] ) &&
	true === $v4a_gemini_suspicious['payload']['result']['needs_review'] &&
	true === $v4a_gemini_suspicious['payload']['result']['items'][0]['needs_review'] &&
	true === $v4a_gemini_suspicious['payload']['result']['items'][1]['needs_review'] &&
	1 === count( array_filter( $v4a_gemini_suspicious['payload']['result']['warnings'], static function ( $w ) { return false !== strpos( $w, 'یکسان' ); } ) )
);
$v4a_gemini_forced = v4a_run(
	v4a_image_params( array( 'model' => 'gemini-4-argon', 'verify' => true ) ),
	array( v4a_ok( v4a_invoice() ) )
);
azin_check(
	'v4 gateway: verify=true with Gemini as used model skips same-model verifier and flags all rows',
	'skipped_same_model' === $v4a_gemini_forced['payload']['gateway']['verification']['status'] &&
	1 === count( $GLOBALS['v4a_calls'] ) &&
	true === $v4a_gemini_forced['payload']['result']['items'][0]['needs_review']
);
$v4a_glm_clean = v4a_run(
	v4a_image_params( array( 'model' => 'glm-5.4' ) ),
	array( v4a_ok( v4a_invoice() ) )
);
azin_check(
	'v4 gateway: user-selected clean GLM succeeds with not_needed verification, no verifier call and no all-row review',
	'glm-5.4' === $v4a_glm_clean['payload']['model'] &&
	'not_needed' === $v4a_glm_clean['payload']['gateway']['verification']['status'] &&
	1 === count( $GLOBALS['v4a_calls'] ) &&
	false === $v4a_glm_clean['payload']['result']['needs_review'] &&
	false === $v4a_glm_clean['payload']['result']['items'][0]['needs_review']
);
$v4a_glm_suspicious = v4a_run(
	v4a_image_params( array( 'model' => 'glm-5.4' ) ),
	array(
		v4a_ok( v4a_invoice( static function ( $inv ) { $inv['warnings'] = array( 'هشدار آزمایشی' ); return $inv; } ) ),
		v4a_ok( v4a_invoice() ),
	)
);
azin_check(
	'v4 gateway: user-selected suspicious GLM triggers verifier gemini (agreed); warning stays, rows not blanket-flagged',
	'glm-5.4' === $v4a_glm_suspicious['payload']['model'] &&
	'gemini-4-argon' === $GLOBALS['v4a_calls'][1]['payload']['model'] &&
	'agreed' === $v4a_glm_suspicious['payload']['gateway']['verification']['status'] &&
	true === $v4a_glm_suspicious['payload']['result']['needs_review'] &&
	false === $v4a_glm_suspicious['payload']['result']['items'][0]['needs_review']
);

// Length retry (same model with a larger token budget, then failover if still truncated).
$v4a_length = v4a_run(
	v4a_image_params( array( 'verify' => false ) ),
	array( v4a_ok( '{"items": [', 'length' ), v4a_ok( v4a_invoice() ) )
);
azin_check(
	'v4 gateway: finish_reason=length retries same model once with max_tokens 24000 and marks length_retry',
	true === $v4a_length['ok'] &&
	'deepseek-v4.1-flash' === $v4a_length['payload']['model'] &&
	2 === count( $GLOBALS['v4a_calls'] ) &&
	12000 === $GLOBALS['v4a_calls'][0]['payload']['max_tokens'] &&
	24000 === $GLOBALS['v4a_calls'][1]['payload']['max_tokens'] &&
	2 === count( $v4a_length['payload']['gateway']['attempts'] ) &&
	'truncated' === $v4a_length['payload']['gateway']['attempts'][0]['status'] &&
	'length' === $v4a_length['payload']['gateway']['attempts'][0]['error'] &&
	false === $v4a_length['payload']['gateway']['attempts'][0]['length_retry'] &&
	'ok' === $v4a_length['payload']['gateway']['attempts'][1]['status'] &&
	true === $v4a_length['payload']['gateway']['attempts'][1]['length_retry'] &&
	false === $v4a_length['payload']['result']['needs_review']
);
$v4a_length_failover = v4a_run(
	v4a_image_params( array( 'verify' => false ) ),
	array( v4a_ok( '{"items": [', 'length' ), v4a_ok( '{"items": [', 'length' ), v4a_ok( v4a_invoice() ) )
);
azin_check(
	'v4 gateway: after the one length retry still truncated, candidate fails over to glm-5.4',
	'glm-5.4' === $v4a_length_failover['payload']['model'] &&
	true === $v4a_length_failover['payload']['gateway']['fallback_used'] &&
	3 === count( $GLOBALS['v4a_calls'] ) &&
	3 === count( $v4a_length_failover['payload']['gateway']['attempts'] ) &&
	'truncated' === $v4a_length_failover['payload']['gateway']['attempts'][1]['status'] &&
	true === $v4a_length_failover['payload']['gateway']['attempts'][1]['length_retry'] &&
	'ok' === $v4a_length_failover['payload']['gateway']['attempts'][2]['status']
);

// All candidates fail: safe mapping + gateway attempts in extra.
$v4a_allfail = v4a_run( v4a_image_params( array( 'verify' => false ) ), array( v4a_http( 500 ), v4a_http( 500 ), v4a_http( 500 ) ) );
azin_check(
	'v4 gateway: all candidates HTTP 500 -> 502 azin_ai_upstream_error with 3 safe attempts in extra.gateway.attempts',
	false === $v4a_allfail['ok'] &&
	502 === $v4a_allfail['http_status'] &&
	'azin_ai_upstream_error' === $v4a_allfail['code'] &&
	3 === count( $v4a_allfail['extra']['gateway']['attempts'] ) &&
	'http_500' === $v4a_allfail['extra']['gateway']['attempts'][0]['error'] &&
	'glm-5.4' === $v4a_allfail['extra']['gateway']['attempts'][1]['model'] &&
	false === strpos( wp_json_encode( $v4a_allfail ), 'unit-key-abc123' ) &&
	false === strpos( wp_json_encode( $v4a_allfail ), 'unit-session-xyz789' )
);
$v4a_authfail = v4a_run( v4a_image_params( array( 'verify' => false ) ), array( v4a_http( 401 ), v4a_http( 401 ), v4a_http( 403 ) ) );
$v4a_ratelimited = v4a_run( v4a_image_params( array( 'verify' => false ) ), array( v4a_http( 429 ), v4a_http( 429 ), v4a_http( 429 ) ) );
$v4a_contentfail = v4a_run( v4a_image_params( array( 'verify' => false ) ), array( v4a_ok( '' ), v4a_ok( 'nope' ), v4a_fail( 'timeout' ) ) );
azin_check(
	'v4 gateway: all-fail mapping preserves auth (401/403), rate-limit (429), timeout and content errors',
	'azin_ai_auth_failed' === $v4a_authfail['code'] && 502 === $v4a_authfail['http_status'] &&
	'azin_ai_rate_limited' === $v4a_ratelimited['code'] && 502 === $v4a_ratelimited['http_status'] &&
	'azin_ai_upstream_error' === $v4a_contentfail['code'] && 502 === $v4a_contentfail['http_status'] &&
	'empty' === $v4a_contentfail['extra']['gateway']['attempts'][0]['status'] &&
	'invalid_json' === $v4a_contentfail['extra']['gateway']['attempts'][1]['status'] &&
	'timeout' === $v4a_contentfail['extra']['gateway']['attempts'][2]['status']
);
$v4a_zero_budget = v4a_run( v4a_image_params( array( 'verify' => false ) ), array( v4a_ok( v4a_invoice() ) ), null, array( 'budget_seconds' => 0 ) );
azin_check(
	'v4 gateway: zero wall-clock budget makes no upstream call and returns safe 502 with empty attempts',
	false === $v4a_zero_budget['ok'] &&
	502 === $v4a_zero_budget['http_status'] &&
	empty( $GLOBALS['v4a_calls'] ) &&
	array() === $v4a_zero_budget['extra']['gateway']['attempts']
);

echo "\n== V4 verifier: agree/disagree/empty/unavailable/budget ==\n";

$v4a_verify_agree = v4a_run( v4a_image_params( array( 'verify' => true ) ), array( v4a_ok( v4a_invoice() ), v4a_ok( v4a_invoice() ) ) );
azin_check(
	'v4 verifier: verify=true calls gemini-4-argon with the same system prompt/user content; equal critical fields -> agreed, no review flag',
	2 === count( $GLOBALS['v4a_calls'] ) &&
	'gemini-4-argon' === $GLOBALS['v4a_calls'][1]['payload']['model'] &&
	$GLOBALS['v4a_calls'][0]['payload']['messages'][0]['content'] === $GLOBALS['v4a_calls'][1]['payload']['messages'][0]['content'] &&
	$GLOBALS['v4a_calls'][0]['payload']['messages'][1]['content'] === $GLOBALS['v4a_calls'][1]['payload']['messages'][1]['content'] &&
	'agreed' === $v4a_verify_agree['payload']['gateway']['verification']['status'] &&
	'not_needed' === $v4a_clean['payload']['gateway']['verification']['status'] &&
	1 === count( $v4a_verify_agree['payload']['gateway']['attempts'] ) &&
	false === $v4a_verify_agree['payload']['result']['needs_review'] &&
	false === $v4a_verify_agree['payload']['result']['items'][0]['needs_review'] &&
	'agreed' === $v4a_verify_agree['payload']['result']['verification']['status'] &&
	! isset( $GLOBALS['v4a_calls'][1]['payload']['temperature'] ) &&
	! isset( $GLOBALS['v4a_calls'][1]['payload']['thinking'] ) &&
	0.1 === ( $GLOBALS['v4a_calls'][0]['payload']['temperature'] ?? null ) &&
	array( 'type' => 'disabled' ) === ( $GLOBALS['v4a_calls'][0]['payload']['thinking'] ?? null )
);

$v4a_disagree_inv = v4a_invoice(
	static function ( $inv ) {
		$inv['items'][0]['unit_price'] = 999999;
		$inv['items'][0]['total']      = 3999996;
		return $inv;
	}
);
$v4a_verify_disagree = v4a_run( v4a_image_params( array( 'verify' => true ) ), array( v4a_ok( v4a_invoice() ), v4a_ok( $v4a_disagree_inv ) ) );
$v4a_disagree_fields = array_column( $v4a_verify_disagree['payload']['result']['verification']['mismatches'], 'field' );
azin_check(
	'v4 verifier: disagreement lists items[1].unit_price/total, flags all rows, keeps primary values, adds Persian warning',
	'disagreed' === $v4a_verify_disagree['payload']['gateway']['verification']['status'] &&
	in_array( 'items[1].unit_price', $v4a_disagree_fields, true ) &&
	in_array( 'items[1].total', $v4a_disagree_fields, true ) &&
	2650000 === $v4a_verify_disagree['payload']['result']['items'][0]['unit_price'] &&
	20240000 === $v4a_verify_disagree['payload']['result']['total'] &&
	true === $v4a_verify_disagree['payload']['result']['items'][0]['needs_review'] &&
	true === $v4a_verify_disagree['payload']['result']['items'][1]['needs_review'] &&
	true === $v4a_verify_disagree['payload']['result']['needs_review'] &&
	1 === count( array_filter( $v4a_verify_disagree['payload']['result']['warnings'], static function ( $w ) { return false !== strpos( $w, 'items[1].unit_price' ); } ) ),
	print_r( $v4a_verify_disagree['payload']['gateway']['verification'], true )
);

// Header identity fields are critical (live DeepSeek run had all rows/totals
// exact but invoice_number 0331-1405 instead of 0231-1405 and phone
// 02188776455 instead of 02188776655, with confidence 0.96 and no warning).
$v4a_header_primary = v4a_invoice(
	static function ( $inv ) {
		$inv['invoice_number'] = '0331-1405';
		$inv['customer_phone'] = '02188776455';
		return $inv;
	}
);
$v4a_header_verifier = v4a_invoice(
	static function ( $inv ) {
		$inv['invoice_number'] = '1405-0231';
		$inv['customer_phone'] = '02188776655';
		$inv['seller_name']    = 'بازرگانی دیگر';
		$inv['customer_name']  = 'شرکت دیگر';
		return $inv;
	}
);
$v4a_verify_header   = v4a_run( v4a_image_params( array( 'verify' => true ) ), array( v4a_ok( $v4a_header_primary ), v4a_ok( $v4a_header_verifier ) ) );
$v4a_header_fields   = array_column( $v4a_verify_header['payload']['result']['verification']['mismatches'], 'field' );
$v4a_header_warnings = implode( ' | ', $v4a_verify_header['payload']['result']['warnings'] );
azin_check(
	'v4 verifier: header mismatch (invoice_number, customer_phone, seller_name, customer_name) -> disagreed, all rows flagged, primary values kept, warning names fields',
	'disagreed' === $v4a_verify_header['payload']['gateway']['verification']['status'] &&
	in_array( 'invoice_number', $v4a_header_fields, true ) &&
	in_array( 'customer_phone', $v4a_header_fields, true ) &&
	in_array( 'seller_name', $v4a_header_fields, true ) &&
	in_array( 'customer_name', $v4a_header_fields, true ) &&
	'0331-1405' === $v4a_verify_header['payload']['result']['invoice_number'] &&
	'02188776455' === $v4a_verify_header['payload']['result']['customer_phone'] &&
	true === $v4a_verify_header['payload']['result']['needs_review'] &&
	true === $v4a_verify_header['payload']['result']['items'][0]['needs_review'] &&
	true === $v4a_verify_header['payload']['result']['items'][1]['needs_review'] &&
	false !== strpos( $v4a_header_warnings, 'customer_phone' ) &&
	false !== strpos( $v4a_header_warnings, 'invoice_number' ),
	$v4a_header_warnings
);
// Phone formatting and Arabic/Persian letter variants must not cause false mismatches.
$v4a_eq_primary  = Azin_AI::normalize_result(
	v4a_invoice(
		static function ( $inv ) {
			$inv['customer_phone'] = '021-8877-6655';
			$inv['seller_name']    = 'بازرگاني';
			return $inv;
		}
	)
);
$v4a_eq_verifier = Azin_AI::normalize_result(
	v4a_invoice(
		static function ( $inv ) {
			$inv['customer_phone'] = '02188776655';
			$inv['seller_name']    = 'بازرگانی';
			return $inv;
		}
	)
);
$v4a_eq_mismatches = Azin_AI::compare_verification( $v4a_eq_primary, $v4a_eq_verifier );
azin_check(
	'v4 verifier: phone separators and Arabic/Persian yeh variants normalize to equal (no false header mismatch)',
	empty( $v4a_eq_mismatches ),
	print_r( $v4a_eq_mismatches, true )
);

// RTL visual-order tolerance for invoice numbers: 0231-1405 and 1405-0231 are
// equivalent forms of the same number; a different group (0331-1405) must
// still produce a mismatch against 1405-0231.
azin_check(
	'v4 verifier: invoice-number comparison key tolerates reversed RTL groups but not a differing group',
	Azin_AI::invoice_number_compare_key( '0231-1405' ) === Azin_AI::invoice_number_compare_key( '1405-0231' ) &&
	Azin_AI::invoice_number_compare_key( '0331-1405' ) !== Azin_AI::invoice_number_compare_key( '1405-0231' )
);
$v4a_rev_primary  = Azin_AI::normalize_result(
	v4a_invoice(
		static function ( $inv ) {
			$inv['invoice_number'] = '0231-1405';
			return $inv;
		}
	)
);
$v4a_rev_verifier = Azin_AI::normalize_result(
	v4a_invoice(
		static function ( $inv ) {
			$inv['invoice_number'] = '1405-0231';
			return $inv;
		}
	)
);
$v4a_rev_mismatches = Azin_AI::compare_verification( $v4a_rev_primary, $v4a_rev_verifier );
$v4a_bad_primary    = Azin_AI::normalize_result(
	v4a_invoice(
		static function ( $inv ) {
			$inv['invoice_number'] = '0331-1405';
			return $inv;
		}
	)
);
$v4a_bad_mismatches = Azin_AI::compare_verification( $v4a_bad_primary, $v4a_rev_verifier );
$v4a_bad_fields     = array_column( $v4a_bad_mismatches, 'field' );
azin_check(
	'v4 verifier: reversed invoice-number groups compare equal; a wrong group lists invoice_number with both values',
	empty( $v4a_rev_mismatches ) &&
	1 === count( $v4a_bad_mismatches ) &&
	in_array( 'invoice_number', $v4a_bad_fields, true ) &&
	'0331-1405' === $v4a_bad_mismatches[0]['primary'] &&
	'1405-0231' === $v4a_bad_mismatches[0]['verifier'],
	print_r( $v4a_bad_mismatches, true )
);
$v4a_rev_gateway = v4a_run(
	v4a_image_params( array( 'verify' => true ) ),
	array(
		v4a_ok( v4a_invoice( static function ( $inv ) { $inv['invoice_number'] = '0231-1405'; return $inv; } ) ),
		v4a_ok( v4a_invoice( static function ( $inv ) { $inv['invoice_number'] = '1405-0231'; return $inv; } ) ),
	)
);
azin_check(
	'v4 verifier gateway: primary 0231-1405 + verifier 1405-0231 -> agreed, no review flags',
	'agreed' === $v4a_rev_gateway['payload']['gateway']['verification']['status'] &&
	false === $v4a_rev_gateway['payload']['result']['needs_review'] &&
	false === $v4a_rev_gateway['payload']['result']['items'][0]['needs_review'] &&
	array() === $v4a_rev_gateway['payload']['result']['verification']['mismatches']
);

$v4a_verify_500 = v4a_run( v4a_image_params( array( 'verify' => true ) ), array( v4a_ok( v4a_invoice() ), v4a_http( 500 ) ) );
$v4a_verify_garbage = v4a_run( v4a_image_params( array( 'verify' => true ) ), array( v4a_ok( v4a_invoice() ), v4a_ok( 'not json' ) ) );
azin_check(
	'v4 verifier: failure/invalid verifier -> unavailable, primary retained, all rows + top-level flagged, warning + safe error code',
	'unavailable' === $v4a_verify_500['payload']['gateway']['verification']['status'] &&
	'verifier_failed' === $v4a_verify_500['payload']['gateway']['verification']['error'] &&
	'unavailable' === $v4a_verify_500['payload']['result']['verification']['status'] &&
	true === $v4a_verify_500['payload']['result']['needs_review'] &&
	true === $v4a_verify_500['payload']['result']['items'][0]['needs_review'] &&
	true === $v4a_verify_500['payload']['result']['items'][1]['needs_review'] &&
	2650000 === $v4a_verify_500['payload']['result']['items'][0]['unit_price'] &&
	'unavailable' === $v4a_verify_garbage['payload']['gateway']['verification']['status'] &&
	true === $v4a_verify_garbage['payload']['result']['items'][0]['needs_review']
);

$v4a_verify_budget = v4a_run(
	v4a_image_params( array( 'verify' => true ) ),
	array( v4a_ok( v4a_invoice() ) ),
	null,
	array( 'budget_seconds' => 1, 'verifier_min_seconds' => 2 )
);
azin_check(
	'v4 verifier: insufficient remaining budget skips verifier as unavailable with review/warning (no second call)',
	'unavailable' === $v4a_verify_budget['payload']['gateway']['verification']['status'] &&
	'budget' === $v4a_verify_budget['payload']['gateway']['verification']['error'] &&
	1 === count( $GLOBALS['v4a_calls'] ) &&
	true === $v4a_verify_budget['payload']['result']['items'][0]['needs_review'] &&
	true === $v4a_verify_budget['payload']['result']['needs_review']
);

$v4a_verify_empty = v4a_run( v4a_image_params( array( 'verify' => true ) ), array( v4a_ok( '{}' ), v4a_ok( '{}' ) ) );
azin_check(
	'v4 verifier: both primary and verifier empty -> agreed_empty with needs_review and warning',
	'agreed_empty' === $v4a_verify_empty['payload']['gateway']['verification']['status'] &&
	'agreed_empty' === $v4a_verify_empty['payload']['result']['verification']['status'] &&
	true === $v4a_verify_empty['payload']['result']['needs_review'] &&
	0 === count( $v4a_verify_empty['payload']['result']['items'] ) &&
	1 === count( array_filter( $v4a_verify_empty['payload']['result']['warnings'], static function ( $w ) { return false !== strpos( $w, 'هیچ قلمی' ); } ) )
);

$v4a_warn_auto = v4a_run(
	v4a_image_params(),
	array(
		v4a_ok( v4a_invoice( static function ( $inv ) { $inv['warnings'] = array( 'هشدار آزمایشی' ); return $inv; } ) ),
		v4a_ok( v4a_invoice() ),
	)
);
azin_check(
	'v4 verifier: auto mode triggers on any warning; verifier gemini called and agreed; warning + needs_review retained',
	2 === count( $GLOBALS['v4a_calls'] ) &&
	'gemini-4-argon' === $GLOBALS['v4a_calls'][1]['payload']['model'] &&
	'agreed' === $v4a_warn_auto['payload']['gateway']['verification']['status'] &&
	true === $v4a_warn_auto['payload']['result']['needs_review'] &&
	false === $v4a_warn_auto['payload']['result']['items'][0]['needs_review']
);

echo "\n== V4 schema: raw_name fallback, confidence, bbox, row discount/tax, seller fields ==\n";

$v4a_schema_norm = Azin_AI::normalize_result(
	array(
		'seller_name'    => 'فروشنده نمونه',
		'seller_phone'   => '۰۲۱۱۲۳۴۵۶۷۸',
		'seller_address' => 'نشانی فروشنده',
		'customer_name'  => 'خریدار',
		'items'          => array(
			array( 'raw_name' => 'کالای خام', 'quantity' => 2, 'unit' => 'عدد', 'unit_price' => 1000, 'total' => 2000, 'confidence' => 85, 'bbox' => array( 'x' => 0.1, 'y' => 0.1, 'w' => 0.5, 'h' => 0.2 ) ),
			array( 'description' => 'شرح دوم', 'quantity' => 1, 'unit' => 'عدد', 'unit_price' => 500, 'confidence' => 0.9, 'bbox' => array( 'x' => 0.8, 'y' => 0.8, 'w' => 0.5, 'h' => 0.5 ) ),
			array( 'description' => 'ردیف تخفیف‌دار', 'quantity' => 1, 'unit' => 'عدد', 'unit_price' => 700, 'discount' => 50, 'tax' => 10, 'confidence' => '۰٫۸' ),
			array( 'description' => 'بدون اطمینان', 'quantity' => 1, 'unit' => 'عدد', 'unit_price' => 100 ),
		),
		'confidence'     => 0.9,
	)
);
$v4a_schema_reviewed = Azin_AI::apply_schema_review( $v4a_schema_norm );
azin_check(
	'v4 schema: seller fields parsed/normalized; description falls back to raw_name; page/total_pages/row defaults set',
	'فروشنده نمونه' === $v4a_schema_norm['seller_name'] &&
	'02112345678' === $v4a_schema_norm['seller_phone'] &&
	'نشانی فروشنده' === $v4a_schema_norm['seller_address'] &&
	'کالای خام' === $v4a_schema_norm['items'][0]['description'] &&
	'کالای خام' === $v4a_schema_norm['items'][0]['raw_name'] &&
	1 === $v4a_schema_norm['page'] &&
	1 === $v4a_schema_norm['total_pages'] &&
	1 === $v4a_schema_norm['items'][0]['row'] &&
	4 === $v4a_schema_norm['items'][3]['row']
);
azin_check(
	'v4 schema: item confidence 85->0.85 and ۰٫۸->0.8; invalid bbox -> null; valid bbox retained',
	0.85 === $v4a_schema_norm['items'][0]['confidence'] &&
	0.8 === $v4a_schema_norm['items'][2]['confidence'] &&
	is_array( $v4a_schema_norm['items'][0]['bbox'] ) &&
	null === $v4a_schema_norm['items'][1]['bbox'] &&
	null === $v4a_schema_norm['items'][2]['bbox']
);
azin_check(
	'v4 schema: row discount/tax preserved and flagged; missing row confidence warned + flagged by apply_schema_review',
	50 === $v4a_schema_norm['items'][2]['discount'] &&
	10 === $v4a_schema_norm['items'][2]['tax'] &&
	true === $v4a_schema_norm['items'][2]['needs_review'] &&
	null === $v4a_schema_norm['items'][3]['confidence'] &&
	false === $v4a_schema_norm['items'][3]['needs_review'] &&
	true === $v4a_schema_reviewed['items'][3]['needs_review'] &&
	true === $v4a_schema_reviewed['needs_review'] &&
	1 === count( array_filter( $v4a_schema_reviewed['warnings'], static function ( $w ) { return false !== strpos( $w, 'confidence' ) && false !== strpos( $w, '4' ); } ) )
);

// Gateway-level schema review: missing confidence + row discount, verify=false to isolate.
$v4a_schema_inv = v4a_invoice(
	static function ( $inv ) {
		unset( $inv['items'][0]['confidence'] );
		$inv['items'][0]['bbox'] = array( 'x' => 0.9, 'y' => 0.9, 'w' => 0.5, 'h' => 0.5 );
		$inv['items'][1]['discount'] = 5000;
		return $inv;
	}
);
$v4a_schema_res = v4a_run( v4a_image_params( array( 'verify' => false, 'page' => 2, 'total_pages' => 3 ) ), array( v4a_ok( $v4a_schema_inv ) ) );
azin_check(
	'v4 schema via gateway: missing confidence + row discount flag rows/warn; invalid bbox null; page/row server-assigned',
	true === $v4a_schema_res['payload']['result']['items'][0]['needs_review'] &&
	null === $v4a_schema_res['payload']['result']['items'][0]['bbox'] &&
	true === $v4a_schema_res['payload']['result']['items'][1]['needs_review'] &&
	5000 === $v4a_schema_res['payload']['result']['items'][1]['discount'] &&
	2 === $v4a_schema_res['payload']['result']['items'][0]['page'] &&
	1 === $v4a_schema_res['payload']['result']['items'][0]['row'] &&
	true === $v4a_schema_res['payload']['result']['needs_review'] &&
	1 === count( array_filter( $v4a_schema_res['payload']['result']['warnings'], static function ( $w ) { return false !== strpos( $w, 'confidence' ); } ) ) &&
	1 === count( array_filter( $v4a_schema_res['payload']['result']['warnings'], static function ( $w ) { return false !== strpos( $w, 'تخفیف/مالیات ردیفی' ); } ) ) &&
	'disabled' === $v4a_schema_res['payload']['gateway']['verification']['status'],
	print_r( $v4a_schema_res['payload']['result']['warnings'], true )
);

// Missing confidence triggers auto verification when verify is auto (unless verifier == model).
$v4a_missing_conf_auto = v4a_run(
	v4a_image_params(),
	array(
		v4a_ok( v4a_invoice( static function ( $inv ) { unset( $inv['items'][0]['confidence'] ); return $inv; } ) ),
		v4a_ok( v4a_invoice() ),
	)
);
azin_check(
	'v4 schema: missing item confidence triggers auto verifier and disagreement/missing fields are handled safely',
	2 === count( $GLOBALS['v4a_calls'] ) &&
	'gemini-4-argon' === $GLOBALS['v4a_calls'][1]['payload']['model'] &&
	in_array( $v4a_missing_conf_auto['payload']['gateway']['verification']['status'], array( 'agreed', 'disagreed' ), true ) &&
	true === $v4a_missing_conf_auto['payload']['result']['items'][0]['needs_review']
);

echo "\n== V4 rate limit: 20/hour per user, one hit per extraction request ==\n";

$GLOBALS['azin_test_user_id'] = 9901;
delete_transient( 'azin_rl_ai_9901' );
$v4a_rate_ok = true;
$v4a_last_res = null;
for ( $v4a_i = 0; $v4a_i < 21; $v4a_i++ ) {
	$v4a_last_res = v4a_run(
		v4a_image_params( array( 'verify' => false ) ),
		array( v4a_ok( v4a_invoice() ) ),
		null,
		array( 'enforce_rate_limit' => true )
	);
	if ( $v4a_i < 20 && empty( $v4a_last_res['ok'] ) ) {
		$v4a_rate_ok = false;
	}
}
azin_check(
	'v4 rate limit: first 20 extraction requests succeed; 21st is 429 azin_rate_limited with retry_after and no upstream call',
	true === $v4a_rate_ok &&
	false === $v4a_last_res['ok'] &&
	429 === $v4a_last_res['http_status'] &&
	'azin_rate_limited' === $v4a_last_res['code'] &&
	$v4a_last_res['extra']['retry_after'] >= 1 &&
	empty( $GLOBALS['v4a_calls'] )
);
delete_transient( 'azin_rl_ai_9901' );

$GLOBALS['azin_test_user_id'] = 9902;
delete_transient( 'azin_rl_ai_9902' );
$v4a_one_hit = v4a_run(
	v4a_image_params(),
	array( v4a_http( 500 ), v4a_ok( v4a_invoice() ), v4a_ok( v4a_invoice() ) ),
	null,
	array( 'enforce_rate_limit' => true )
);
$v4a_rl_state = get_transient( 'azin_rl_ai_9902' );
azin_check(
	'v4 rate limit: primary fail + fallback + verifier = 3 upstream calls but exactly one rate-limit hit',
	true === $v4a_one_hit['ok'] && 3 === count( $GLOBALS['v4a_calls'] ) && is_array( $v4a_rl_state ) && 1 === (int) $v4a_rl_state['count'],
	print_r( $v4a_rl_state, true )
);
delete_transient( 'azin_rl_ai_9902' );
$GLOBALS['azin_test_user_id'] = 0;

// Secrets must not appear in any response/attempts of the gateway tests above.
$v4a_secret_leak = false;
foreach ( array( $v4a_clean, $v4a_fallback, $v4a_verify_disagree, $v4a_allfail ) as $v4a_resp ) {
	if ( false !== strpos( wp_json_encode( $v4a_resp ), 'unit-key-abc123' ) || false !== strpos( wp_json_encode( $v4a_resp ), 'unit-session-xyz789' ) ) {
		$v4a_secret_leak = true;
	}
}
azin_check( 'v4 gateway: no captured success/error payload contains the API key or session', false === $v4a_secret_leak );

Azin_AI::$http_transport = null;


echo "\n== Result ==\n";
$r = $GLOBALS['azin_test_results'];
echo "PASS: {$r['pass']}  FAIL: {$r['fail']}\n";
exit( $r['fail'] > 0 ? 1 : 0 );
