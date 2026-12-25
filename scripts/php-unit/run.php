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
 * SMS provider bridge, OTP delivery summary, HMAC verify tokens.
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

echo "\n== Result ==\n";
$r = $GLOBALS['azin_test_results'];
echo "PASS: {$r['pass']}  FAIL: {$r['fail']}\n";
exit( $r['fail'] > 0 ? 1 : 0 );
