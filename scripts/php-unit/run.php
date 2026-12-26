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
