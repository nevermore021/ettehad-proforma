<?php
/**
 * Invoice CRUD and PDF storage.
 *
 * Totals are always recomputed server-side from the persisted line items:
 *   subtotal        = sum(quantity * unit_price)
 *   discount_amount = amount, or round(subtotal * discount / 100) for percent
 *   taxable         = subtotal - discount_amount + shipping
 *   tax_amount      = round(taxable * tax_percent / 100)
 *   total           = taxable + tax_amount
 *
 * @package Azin_Proforma
 */

defined( 'ABSPATH' ) || exit;

/**
 * Invoices service.
 */
class Azin_Invoices {

	const MAX_PDF_BYTES = 15728640; // 15 MB.
	const MAX_TOTAL     = 9000000000000000;

	/**
	 * Register invoice routes.
	 *
	 * @return void
	 */
	public static function register_routes() {
		register_rest_route(
			AZIN_PROFORMA_REST_NS,
			'/invoices',
			array(
				array(
					'methods'             => 'GET',
					'callback'            => array( __CLASS__, 'rest_list' ),
					'permission_callback' => array( 'Azin_Rest', 'require_auth' ),
				),
				array(
					'methods'             => 'POST',
					'callback'            => array( __CLASS__, 'rest_create' ),
					'permission_callback' => array( 'Azin_Rest', 'require_auth' ),
				),
			)
		);
		register_rest_route(
			AZIN_PROFORMA_REST_NS,
			'/invoices/(?P<id>\d+)',
			array(
				array(
					'methods'             => 'GET',
					'callback'            => array( __CLASS__, 'rest_get' ),
					'permission_callback' => array( 'Azin_Rest', 'require_auth' ),
				),
				array(
					'methods'             => array( 'PUT', 'PATCH' ),
					'callback'            => array( __CLASS__, 'rest_update' ),
					'permission_callback' => array( 'Azin_Rest', 'require_auth' ),
				),
				array(
					'methods'             => 'DELETE',
					'callback'            => array( __CLASS__, 'rest_delete' ),
					'permission_callback' => array( 'Azin_Rest', 'require_auth' ),
				),
			)
		);
		register_rest_route(
			AZIN_PROFORMA_REST_NS,
			'/invoices/(?P<id>\d+)/pdf',
			array(
				'methods'             => 'POST',
				'callback'            => array( __CLASS__, 'rest_upload_pdf' ),
				'permission_callback' => array( 'Azin_Rest', 'require_auth' ),
			)
		);
		register_rest_route(
			AZIN_PROFORMA_REST_NS,
			'/invoices/(?P<id>\d+)/revise',
			array(
				'methods'             => 'POST',
				'callback'            => array( __CLASS__, 'rest_revise' ),
				'permission_callback' => array( 'Azin_Rest', 'require_auth' ),
			)
		);
		register_rest_route(
			AZIN_PROFORMA_REST_NS,
			'/invoices/(?P<id>\d+)/history',
			array(
				'methods'             => 'GET',
				'callback'            => array( __CLASS__, 'rest_history' ),
				'permission_callback' => array( 'Azin_Rest', 'require_auth' ),
			)
		);
	}

	/* ---------------------------------------------------------------------
	 * Data helpers
	 * ------------------------------------------------------------------ */

	/**
	 * Fetch an invoice row by ID.
	 *
	 * @param int $id Invoice ID.
	 * @return object|null
	 */
	public static function find_row( $id ) {
		global $wpdb;
		$table = Azin_DB::invoices_table();
		return $wpdb->get_row( $wpdb->prepare( "SELECT * FROM {$table} WHERE id = %d", (int) $id ) );
	}

	/**
	 * Whether the current user may access (read/update/delete) a row.
	 *
	 * Admins (`manage_options`) may access any invoice; owners their own.
	 *
	 * @param object $row Invoice row.
	 * @return bool
	 */
	public static function can_access( $row ) {
		return current_user_can( 'manage_options' ) || ( (int) $row->user_id === get_current_user_id() );
	}

	/**
	 * Half-up integer percentage of an amount (discount: percent 0..100).
	 *
	 * Pure helper, unit-tested; split arithmetic avoids 64-bit overflow for
	 * very large but valid totals.
	 *
	 * @param int $amount  Amount in Tomans (>= 0).
	 * @param int $percent Integer percent 0..100.
	 * @return int
	 */
	public static function round_percent_of_amount( $amount, $percent ) {
		$amount  = max( 0, (int) $amount );
		$percent = max( 0, (int) $percent );
		return intdiv( $amount, 100 ) * $percent + intdiv( ( $amount % 100 ) * $percent + 50, 100 );
	}

	/**
	 * Half-up integer tax for a basis-point percentage (10000 bps = 100%).
	 *
	 * @param int $amount Amount in Tomans (>= 0).
	 * @param int $bps    Basis points (0..10000).
	 * @return int
	 */
	public static function round_bps_of_amount( $amount, $bps ) {
		$amount = max( 0, (int) $amount );
		$bps    = max( 0, (int) $bps );
		return intdiv( $amount, 10000 ) * $bps + intdiv( ( $amount % 10000 ) * $bps + 5000, 10000 );
	}

	/**
	 * Build the automatic invoice number `AZ-YYYYMMDD-NNNN`.
	 *
	 * @param int    $id         Invoice ID.
	 * @param string $created_at Created at (UTC MySQL).
	 * @return string
	 */
	protected static function auto_number( $id, $created_at ) {
		$timestamp = strtotime( (string) $created_at . ' UTC' );
		if ( false === $timestamp ) {
			$timestamp = time();
		}
		return 'AZ-' . wp_date( 'Ymd', $timestamp ) . '-' . str_pad( (string) (int) $id, 4, '0', STR_PAD_LEFT );
	}

	/**
	 * Sanitize an optional item text field.
	 *
	 * @param array<string, mixed> $item Raw item.
	 * @param string               $key  Field key.
	 * @param int                  $max  Max characters.
	 * @param bool                 $multi Use textarea sanitization.
	 * @return string
	 */
	protected static function item_text( $item, $key, $max, $multi = false ) {
		if ( ! array_key_exists( $key, $item ) || null === $item[ $key ] ) {
			return '';
		}
		if ( ! is_scalar( $item[ $key ] ) ) {
			return '';
		}
		$value = trim( (string) $item[ $key ] );
		if ( '' === $value ) {
			return '';
		}
		$value = $multi ? sanitize_textarea_field( $value ) : sanitize_text_field( $value );
		return Azin_Util::str_cut( $value, $max );
	}

	/**
	 * Validate and normalize an invoice write payload.
	 *
	 * @param array<string, mixed> $params   Request body.
	 * @param string               $mode     `create`, `put` or `patch`.
	 * @param object|null          $existing Existing DB row for put/patch.
	 * @return array<string, mixed>|WP_Error
	 */
	protected static function prepare_invoice( $params, $mode, $existing = null ) {
		$is_patch = ( 'patch' === $mode );
		if ( ! is_array( $params ) ) {
			$params = array();
		}

		if ( $is_patch && $existing ) {
			$items = json_decode( (string) $existing->items_json, true );
			$state = array(
				'number'             => (string) $existing->number,
				'status'             => (string) $existing->status,
				'brand_id'           => isset( $existing->brand_id ) ? (string) $existing->brand_id : '',
				'brand_name'         => isset( $existing->brand_name ) ? (string) $existing->brand_name : '',
				'price_list_version' => isset( $existing->price_list_version ) ? (string) $existing->price_list_version : '',
				'customer'           => array(
					'name'    => (string) $existing->customer_name,
					'phone'   => (string) $existing->customer_phone,
					'address' => (string) ( isset( $existing->customer_address ) ? $existing->customer_address : '' ),
				),
				'items'         => is_array( $items ) ? $items : array(),
				'discount'      => (int) $existing->discount_value,
				'discount_type' => (string) $existing->discount_type,
				'shipping'      => (int) ( isset( $existing->shipping ) ? $existing->shipping : 0 ),
				'tax_percent'   => (float) $existing->tax_percent,
				'notes'         => (string) ( isset( $existing->notes ) ? $existing->notes : '' ),
				'valid_until'   => ( ! empty( $existing->valid_until ) && '0000-00-00' !== $existing->valid_until ) ? (string) $existing->valid_until : null,
				'source'        => (string) $existing->source,
				'meta'          => array(),
			);
			$existing_meta = json_decode( (string) $existing->meta_json, true );
			if ( is_array( $existing_meta ) ) {
				$state['meta'] = $existing_meta;
			}
		} else {
			$state = array(
				'number'             => '',
				'status'             => 'issued',
				'brand_id'           => '',
				'brand_name'         => '',
				'price_list_version' => '',
				'customer'           => null,
				'items'         => null,
				'discount'      => 0,
				'discount_type' => 'amount',
				'shipping'      => 0,
				'tax_percent'   => 0,
				'notes'         => '',
				'valid_until'   => null,
				'source'        => 'manual',
				'meta'          => array(),
			);
		}

		$fields = array( 'number', 'status', 'brand_id', 'brand_name', 'price_list_version', 'customer', 'items', 'discount', 'discount_type', 'shipping', 'tax_percent', 'notes', 'valid_until', 'source', 'meta' );
		foreach ( $fields as $field ) {
			if ( array_key_exists( $field, $params ) ) {
				$state[ $field ] = $params[ $field ];
			}
		}

		// Number: optional; keep/auto when empty.
		$number_raw = $state['number'];
		if ( null === $number_raw ) {
			$number_raw = '';
		}
		if ( ! is_scalar( $number_raw ) ) {
			return Azin_Rest::error( 'azin_invalid_input', 'شماره پیش‌فاکتور نامعتبر است.', 400 );
		}
		$number = trim( sanitize_text_field( (string) $number_raw ) );
		if ( '' === $number && $existing ) {
			$number = (string) $existing->number;
		}
		if ( Azin_Util::str_len( $number ) > 64 ) {
			return Azin_Rest::error( 'azin_invalid_input', 'شماره پیش‌فاکتور نباید بیشتر از ۶۴ کاراکتر باشد.', 400 );
		}

		// Status.
		if ( ! is_scalar( $state['status'] ) ) {
			return Azin_Rest::error( 'azin_invalid_input', 'وضعیت پیش‌فاکتور نامعتبر است.', 400 );
		}
		$status = strtolower( sanitize_key( (string) $state['status'] ) );
		if ( ! in_array( $status, array( 'draft', 'issued' ), true ) ) {
			return Azin_Rest::error( 'azin_invalid_input', 'وضعیت پیش‌فاکتور باید draft یا issued باشد.', 400 );
		}

		// Source.
		if ( ! is_scalar( $state['source'] ) ) {
			return Azin_Rest::error( 'azin_invalid_input', 'منبع پیش‌فاکتور نامعتبر است.', 400 );
		}
		$source = strtolower( sanitize_key( (string) $state['source'] ) );
		if ( ! in_array( $source, array( 'camera', 'gallery', 'pdf', 'manual', 'catalog' ), true ) ) {
			return Azin_Rest::error( 'azin_invalid_input', 'منبع پیش‌فاکتور نامعتبر است.', 400 );
		}

		// Brand snapshot fields (all optional strings).
		$brand_id = '';
		if ( null !== $state['brand_id'] ) {
			if ( ! is_scalar( $state['brand_id'] ) ) {
				return Azin_Rest::error( 'azin_invalid_input', 'شناسه برند نامعتبر است.', 400 );
			}
			$brand_id = Azin_Util::str_cut( sanitize_text_field( trim( (string) $state['brand_id'] ) ), 64 );
		}
		$brand_name = '';
		if ( null !== $state['brand_name'] ) {
			if ( ! is_scalar( $state['brand_name'] ) ) {
				return Azin_Rest::error( 'azin_invalid_input', 'نام برند نامعتبر است.', 400 );
			}
			$brand_name = Azin_Util::str_cut( sanitize_text_field( trim( (string) $state['brand_name'] ) ), 190 );
		}
		$price_list_version = '';
		if ( null !== $state['price_list_version'] ) {
			if ( ! is_scalar( $state['price_list_version'] ) ) {
				return Azin_Rest::error( 'azin_invalid_input', 'نسخه لیست قیمت نامعتبر است.', 400 );
			}
			$price_list_version = Azin_Util::str_cut( sanitize_text_field( trim( (string) $state['price_list_version'] ) ), 64 );
		}

		// Customer.
		$customer = $state['customer'];
		if ( is_object( $customer ) ) {
			$customer = get_object_vars( $customer );
		}
		if ( ! is_array( $customer ) ) {
			return Azin_Rest::error( 'azin_invalid_input', 'اطلاعات مشتری الزامی است.', 400 );
		}
		$name_raw = array_key_exists( 'name', $customer ) ? $customer['name'] : null;
		if ( null === $name_raw || ! is_scalar( $name_raw ) ) {
			return Azin_Rest::error( 'azin_invalid_input', 'نام مشتری الزامی است.', 400 );
		}
		$customer_name = sanitize_text_field( trim( (string) $name_raw ) );
		if ( '' === $customer_name ) {
			return Azin_Rest::error( 'azin_invalid_input', 'نام مشتری الزامی است.', 400 );
		}
		if ( Azin_Util::str_len( $customer_name ) > 190 ) {
			return Azin_Rest::error( 'azin_invalid_input', 'نام مشتری نباید بیشتر از ۱۹۰ کاراکتر باشد.', 400 );
		}
		$phone_raw = array_key_exists( 'phone', $customer ) ? $customer['phone'] : '';
		if ( null === $phone_raw ) {
			$phone_raw = '';
		}
		if ( ! is_scalar( $phone_raw ) ) {
			return Azin_Rest::error( 'azin_invalid_input', 'شماره تلفن مشتری نامعتبر است.', 400 );
		}
		$customer_phone = sanitize_text_field( trim( (string) $phone_raw ) );
		if ( Azin_Util::str_len( $customer_phone ) > 40 ) {
			return Azin_Rest::error( 'azin_invalid_input', 'شماره تلفن مشتری نباید بیشتر از ۴۰ کاراکتر باشد.', 400 );
		}
		$address_raw = array_key_exists( 'address', $customer ) ? $customer['address'] : '';
		if ( null === $address_raw ) {
			$address_raw = '';
		}
		if ( ! is_scalar( $address_raw ) ) {
			return Azin_Rest::error( 'azin_invalid_input', 'آدرس مشتری نامعتبر است.', 400 );
		}
		$customer_address = Azin_Util::str_cut( sanitize_textarea_field( trim( (string) $address_raw ) ), 2000 );

		// Items.
		$raw_items = $state['items'];
		if ( is_object( $raw_items ) ) {
			$raw_items = get_object_vars( $raw_items );
		}
		if ( ! is_array( $raw_items ) || empty( $raw_items ) ) {
			return Azin_Rest::error( 'azin_invalid_input', 'حداقل یک ردیف کالا الزامی است.', 400 );
		}
		if ( count( $raw_items ) > 500 ) {
			return Azin_Rest::error( 'azin_invalid_input', 'تعداد ردیف‌های کالا بیش از حد مجاز است.', 400 );
		}
		$items      = array();
		$item_index = 0;
		foreach ( $raw_items as $raw_item ) {
			++$item_index;
			if ( is_object( $raw_item ) ) {
				$raw_item = get_object_vars( $raw_item );
			}
			if ( ! is_array( $raw_item ) ) {
				return Azin_Rest::error( 'azin_invalid_input', 'ردیف کالای شماره ' . $item_index . ' نامعتبر است.', 400 );
			}
			$description_raw = array_key_exists( 'description', $raw_item ) ? $raw_item['description'] : '';
			if ( ! is_scalar( $description_raw ) ) {
				return Azin_Rest::error( 'azin_invalid_input', 'شرح کالا در ردیف ' . $item_index . ' الزامی است.', 400 );
			}
			$description = sanitize_text_field( trim( (string) $description_raw ) );
			if ( '' === $description ) {
				return Azin_Rest::error( 'azin_invalid_input', 'شرح کالا در ردیف ' . $item_index . ' الزامی است.', 400 );
			}
			$description = Azin_Util::str_cut( $description, 1000 );

			$unit_raw = array_key_exists( 'unit', $raw_item ) ? $raw_item['unit'] : '';
			$unit     = is_scalar( $unit_raw ) ? sanitize_text_field( trim( (string) $unit_raw ) ) : '';
			if ( '' === $unit ) {
				$unit = 'عدد';
			}
			$unit = Azin_Util::str_cut( $unit, 50 );

			$quantity_raw = array_key_exists( 'quantity', $raw_item ) ? $raw_item['quantity'] : null;
			$quantity     = Azin_Util::to_positive_number( $quantity_raw );
			if ( null === $quantity ) {
				return Azin_Rest::error( 'azin_invalid_input', 'تعداد ردیف ' . $item_index . ' باید عددی بزرگ‌تر از صفر باشد.', 400 );
			}

			$unit_price = 0;
			if ( array_key_exists( 'unit_price', $raw_item ) && null !== $raw_item['unit_price'] && '' !== $raw_item['unit_price'] ) {
				$unit_price = Azin_Util::to_nonneg_int( $raw_item['unit_price'] );
				if ( null === $unit_price ) {
					return Azin_Rest::error( 'azin_invalid_input', 'قیمت واحد ردیف ' . $item_index . ' نامعتبر است.', 400 );
				}
			}

			$line_total_float = (float) $quantity * (float) $unit_price;
			if ( $line_total_float > self::MAX_TOTAL ) {
				return Azin_Rest::error( 'azin_invalid_input', 'مبلغ ردیف ' . $item_index . ' بیش از حد مجاز است.', 400 );
			}
			$line_total = (int) round( $line_total_float );

			$needs_review = false;
			if ( array_key_exists( 'needs_review', $raw_item ) && null !== $raw_item['needs_review'] ) {
				$needs_review = is_bool( $raw_item['needs_review'] ) ? $raw_item['needs_review'] : Azin_Util::to_bool( $raw_item['needs_review'] );
			}

			$items[] = array(
				'description'  => $description,
				'product_code' => self::item_text( $raw_item, 'product_code', 120 ),
				'size'         => self::item_text( $raw_item, 'size', 255 ),
				'spec'         => self::item_text( $raw_item, 'spec', 500 ),
				'quantity'     => $quantity,
				'unit'         => $unit,
				'unit_price'   => $unit_price,
				'total'        => $line_total,
				'catalog_id'   => self::item_text( $raw_item, 'catalog_id', 255 ),
				'brand_id'     => self::item_text( $raw_item, 'brand_id', 64 ),
				'brand_name'   => self::item_text( $raw_item, 'brand_name', 190 ),
				'needs_review' => (bool) $needs_review,
				'note'         => self::item_text( $raw_item, 'note', 1000, true ),
			);
		}

		// Discount type and value.
		if ( ! is_scalar( $state['discount_type'] ) ) {
			return Azin_Rest::error( 'azin_invalid_input', 'نوع تخفیف نامعتبر است.', 400 );
		}
		$discount_type = strtolower( sanitize_key( (string) $state['discount_type'] ) );
		if ( ! in_array( $discount_type, array( 'amount', 'percent' ), true ) ) {
			return Azin_Rest::error( 'azin_invalid_input', 'نوع تخفیف باید amount یا percent باشد.', 400 );
		}
		if ( 'percent' === $discount_type ) {
			$discount_number = Azin_Util::to_number( $state['discount'] );
			if ( null === $discount_number ) {
				return Azin_Rest::error( 'azin_invalid_input', 'مقدار تخفیف نامعتبر است.', 400 );
			}
			if ( $discount_number < 0 ) {
				$discount_number = 0;
			}
			if ( $discount_number > 100 ) {
				$discount_number = 100;
			}
			$discount_value = (int) round( $discount_number );
		} else {
			$discount_value = Azin_Util::to_nonneg_int( $state['discount'] );
			if ( null === $discount_value ) {
				return Azin_Rest::error( 'azin_invalid_input', 'مقدار تخفیف نامعتبر است.', 400 );
			}
		}

		// Shipping.
		$shipping = Azin_Util::to_nonneg_int( $state['shipping'] );
		if ( null === $shipping ) {
			return Azin_Rest::error( 'azin_invalid_input', 'هزینه ارسال نامعتبر است.', 400 );
		}

		// Tax percentage.
		$tax_number = Azin_Util::to_number( $state['tax_percent'] );
		if ( null === $tax_number || $tax_number < 0 || $tax_number > 100 ) {
			return Azin_Rest::error( 'azin_invalid_input', 'درصد مالیات باید بین ۰ تا ۱۰۰ باشد.', 400 );
		}
		$tax_percent = round( (float) $tax_number, 2 );
		// Integer basis points avoid float drift in the money calculation and
		// mirror the Flutter `InvoiceTotals` normalization exactly.
		$tax_bps = (int) round( $tax_percent * 100 );

		// Notes.
		$notes_raw = $state['notes'];
		if ( null === $notes_raw ) {
			$notes_raw = '';
		}
		if ( ! is_scalar( $notes_raw ) ) {
			return Azin_Rest::error( 'azin_invalid_input', 'توضیحات پیش‌فاکتور نامعتبر است.', 400 );
		}
		$notes = Azin_Util::str_cut( sanitize_textarea_field( trim( (string) $notes_raw ) ), 5000 );

		// Valid until.
		$valid_raw   = $state['valid_until'];
		$valid_until = null;
		if ( null !== $valid_raw && '' !== $valid_raw ) {
			if ( ! is_scalar( $valid_raw ) ) {
				return Azin_Rest::error( 'azin_invalid_input', 'تاریخ اعتبار نامعتبر است. قالب صحیح: YYYY-MM-DD', 400 );
			}
			$valid_candidate = trim( Azin_Util::to_digits( (string) $valid_raw ) );
			if ( ! Azin_Util::is_iso_date( $valid_candidate ) ) {
				return Azin_Rest::error( 'azin_invalid_input', 'تاریخ اعتبار نامعتبر است. قالب صحیح: YYYY-MM-DD', 400 );
			}
			$valid_until = $valid_candidate;
		}

		// Meta object (stored as JSON). On PATCH without `meta`, keep raw JSON.
		$meta              = $state['meta'];
		$meta_was_supplied = ! $is_patch || array_key_exists( 'meta', $params );
		if ( is_object( $meta ) ) {
			$meta = get_object_vars( $meta );
		}
		if ( null === $meta ) {
			$meta = array();
		}
		if ( ! is_array( $meta ) ) {
			return Azin_Rest::error( 'azin_invalid_input', 'ساختار meta نامعتبر است.', 400 );
		}
		// Freeze the price-list identity at issuance/revise so a PDF regenerated
		// later never cites a newer list. The list the client says it used is
		// resolved from `brand_id` + top-level `price_list_version`: a matching DB
		// version (even archived), else the matching bundled list, else the
		// active catalog. Drafts are left untouched until the document is issued.
		$snapshot = 'issued' === $status ? self::price_list_snapshot( $brand_id, $price_list_version, $brand_name ) : null;
		$snapshot_keys = array( 'price_list_no', 'price_list_date', 'active_source', 'seller_name', 'price_list_version', 'source_sha256', 'price_version_id', 'price_valid_until' );
		$apply_snapshot = static function ( $meta_arr ) use ( $snapshot, $snapshot_keys, &$price_list_version ) {
			if ( ! is_array( $snapshot ) ) {
				return $meta_arr;
			}
			// Replace any previous snapshot keys (e.g. copied from the source
			// revision on revise) so a stale list/date/source can never stick.
			foreach ( $snapshot_keys as $snap_key ) {
				unset( $meta_arr[ $snap_key ] );
			}
			if ( '' === $price_list_version && ! empty( $snapshot['price_list_version'] ) ) {
				$price_list_version = (string) $snapshot['price_list_version'];
			}
			return array_merge( $meta_arr, $snapshot );
		};
		if ( $meta_was_supplied ) {
			// Computed verification fields are never persisted in meta_json.
			unset( $meta['verify_url'], $meta['verify_token'] );
			$meta      = $apply_snapshot( $meta );
			$meta_json = empty( $meta ) ? '{}' : wp_json_encode( $meta );
			if ( ! is_string( $meta_json ) ) {
				return Azin_Rest::error( 'azin_invalid_input', 'ساختار meta نامعتبر است.', 400 );
			}
		} else {
			// PATCH without `meta`: keep the stored object, but strip any
			// computed verify fields a legacy client might have round-tripped,
			// and refresh the price snapshot if this write issues the document.
			$existing_meta = json_decode( (string) $existing->meta_json, true );
			if ( is_array( $existing_meta ) ) {
				unset( $existing_meta['verify_url'], $existing_meta['verify_token'] );
				$existing_meta = $apply_snapshot( $existing_meta );
				$meta_json = empty( $existing_meta ) ? '{}' : wp_json_encode( $existing_meta );
				if ( ! is_string( $meta_json ) ) {
					return Azin_Rest::error( 'azin_invalid_input', 'ساختار meta نامعتبر است.', 400 );
				}
			} else {
				$meta_json = (string) $existing->meta_json;
				if ( '' === $meta_json ) {
					$meta_json = '{}';
				}
			}
		}

		$items_json = wp_json_encode( $items );
		if ( ! is_string( $items_json ) ) {
			return Azin_Rest::error( 'azin_invalid_input', 'ذخیره‌سازی ردیف‌های کالا ناموفق بود.', 400 );
		}

		// Server-side totals.
		$subtotal = 0;
		foreach ( $items as $item ) {
			$subtotal += (int) $item['total'];
			if ( $subtotal > self::MAX_TOTAL ) {
				return Azin_Rest::error( 'azin_invalid_input', 'مبلغ کل پیش‌فاکتور بیش از حد مجاز است.', 400 );
			}
		}
		if ( 'percent' === $discount_type ) {
			// Half-up on integer Toman, no floating point.
			$discount_amount = self::round_percent_of_amount( (int) $subtotal, (int) $discount_value );
		} else {
			$discount_amount = min( $discount_value, $subtotal );
		}
		$taxable = $subtotal - $discount_amount + $shipping;
		if ( $taxable > self::MAX_TOTAL ) {
			return Azin_Rest::error( 'azin_invalid_input', 'مبلغ کل پیش‌فاکتور بیش از حد مجاز است.', 400 );
		}
		// Half-up on basis points: taxable * bps / 10000, integer only.
		$tax_amount = self::round_bps_of_amount( (int) $taxable, (int) $tax_bps );
		$total      = $taxable + $tax_amount;
		if ( $total > self::MAX_TOTAL ) {
			return Azin_Rest::error( 'azin_invalid_input', 'مبلغ کل پیش‌فاکتور بیش از حد مجاز است.', 400 );
		}

		return array(
			'number'             => $number,
			'status'             => $status,
			'brand_id'           => $brand_id,
			'brand_name'         => $brand_name,
			'price_list_version' => $price_list_version,
			'customer_name'      => $customer_name,
			'customer_phone'     => $customer_phone,
			'customer_address'   => $customer_address,
			'items'              => $items,
			'items_json'      => $items_json,
			'subtotal'        => $subtotal,
			'discount_value'  => $discount_value,
			'discount_type'   => $discount_type,
			'discount_amount' => $discount_amount,
			'shipping'        => $shipping,
			'tax_percent'     => $tax_percent,
			'tax_amount'      => $tax_amount,
			'total'           => $total,
			'notes'           => $notes,
			'valid_until'     => $valid_until,
			'source'          => $source,
			'meta_json'       => $meta_json,
		);
	}

	/**
	 * Format a DB row as the public invoice object.
	 *
	 * @param object $row Invoice row.
	 * @return array<string, mixed>
	 */
	public static function format_invoice( $row ) {
		$items_raw = json_decode( (string) $row->items_json, true );
		$items     = array();
		if ( is_array( $items_raw ) ) {
			foreach ( $items_raw as $item ) {
				if ( ! is_array( $item ) ) {
					continue;
				}
				$items[] = array(
					'description' => isset( $item['description'] ) ? (string) $item['description'] : '',
					'product_code' => isset( $item['product_code'] ) ? (string) $item['product_code'] : '',
					'size'        => isset( $item['size'] ) ? (string) $item['size'] : '',
					'spec'        => isset( $item['spec'] ) ? (string) $item['spec'] : '',
					'quantity'    => isset( $item['quantity'] ) ? $item['quantity'] : 1,
					'unit'        => isset( $item['unit'] ) ? (string) $item['unit'] : 'عدد',
					'unit_price'  => isset( $item['unit_price'] ) ? (int) $item['unit_price'] : 0,
					'total'       => isset( $item['total'] ) ? (int) $item['total'] : 0,
					'catalog_id'   => isset( $item['catalog_id'] ) ? (string) $item['catalog_id'] : '',
					'brand_id'     => isset( $item['brand_id'] ) ? (string) $item['brand_id'] : '',
					'brand_name'   => isset( $item['brand_name'] ) ? (string) $item['brand_name'] : '',
					'needs_review' => ! empty( $item['needs_review'] ),
					'note'         => isset( $item['note'] ) ? (string) $item['note'] : '',
				);
			}
		}

		$meta = json_decode( (string) $row->meta_json );
		if ( null === $meta ) {
			$meta = new stdClass();
		}
		// Computed verification fields (current + issued only); never stored.
		if ( class_exists( 'Azin_Orders' ) && method_exists( 'Azin_Orders', 'attach_verify_fields' ) ) {
			$meta = Azin_Orders::attach_verify_fields( $meta, $row );
		}

		$valid_until = null;
		if ( ! empty( $row->valid_until ) && '0000-00-00' !== (string) $row->valid_until ) {
			$valid_until = (string) $row->valid_until;
		}

		return array(
			'id'              => (int) $row->id,
			'number'          => (string) $row->number,
			'user_id'         => (int) $row->user_id,
			'status'             => (string) $row->status,
			'currency'           => (string) $row->currency,
			'brand_id'           => isset( $row->brand_id ) ? (string) $row->brand_id : '',
			'brand_name'         => isset( $row->brand_name ) ? (string) $row->brand_name : '',
			'price_list_version' => isset( $row->price_list_version ) ? (string) $row->price_list_version : '',
			'customer'           => array(
				'name'    => (string) $row->customer_name,
				'phone'   => (string) $row->customer_phone,
				'address' => (string) ( isset( $row->customer_address ) ? $row->customer_address : '' ),
			),
			'items'           => $items,
			'subtotal'        => (int) $row->subtotal,
			'discount'        => (int) $row->discount_value,
			'discount_type'   => (string) $row->discount_type,
			'discount_amount' => (int) $row->discount_amount,
			'shipping'        => (int) ( isset( $row->shipping ) ? $row->shipping : 0 ),
			'tax_percent'     => (float) $row->tax_percent,
			'tax_amount'      => (int) $row->tax_amount,
			'total'           => (int) $row->total,
			'notes'           => (string) ( isset( $row->notes ) ? $row->notes : '' ),
			'valid_until'     => $valid_until,
			'source'          => (string) $row->source,
			'pdf_url'         => (string) $row->pdf_url,
			'meta'            => $meta,
			'revision'        => isset( $row->revision ) ? (int) $row->revision : 1,
			'root_invoice_id' => isset( $row->root_invoice_id ) ? (int) $row->root_invoice_id : (int) $row->id,
			'supersedes_id'   => isset( $row->supersedes_id ) ? (int) $row->supersedes_id : 0,
			'is_current'      => ! isset( $row->is_current ) || (int) $row->is_current === 1,
			'issued_at'       => ! empty( $row->issued_at ) ? Azin_Util::iso_from_mysql( (string) $row->issued_at ) : null,
			'locked_at'       => ! empty( $row->locked_at ) ? Azin_Util::iso_from_mysql( (string) $row->locked_at ) : null,
			'created_at'      => Azin_Util::iso_from_mysql( (string) $row->created_at ),
			'updated_at'      => Azin_Util::iso_from_mysql( (string) $row->updated_at ),
		);
	}

	/**
	 * Whether a row is a locked/issued document (immutable).
	 *
	 * @param object $row Row.
	 * @return bool
	 */
	protected static function is_locked( $row ) {
		return 'issued' === (string) $row->status || ! empty( $row->locked_at );
	}

	/**
	 * Whether a row is the current revision of its document chain.
	 *
	 * @param object $row Row.
	 * @return bool
	 */
	protected static function is_current_row( $row ) {
		return ! isset( $row->is_current ) || 1 === (int) $row->is_current;
	}

	/**
	 * Price-list snapshot to freeze into invoice `meta` at issue/revise.
	 *
	 * Delegates to Azin_Catalog::invoice_snapshot_meta(), which resolves the list
	 * the client says it used (`$client_version` = top-level price_list_version)
	 * against DB price versions (any status), the bundled list, then the active
	 * catalog. See that method for the returned keys.
	 *
	 * @param string $brand_id       Brand slug on the invoice.
	 * @param string $client_version Client-supplied `price_list_version` (version or list_no).
	 * @param string $brand_name     Brand name fallback.
	 * @return array<string,mixed>|null
	 */
	protected static function price_list_snapshot( $brand_id, $client_version = '', $brand_name = '' ) {
		if ( class_exists( 'Azin_Catalog' ) && method_exists( 'Azin_Catalog', 'invoice_snapshot_meta' ) ) {
			$snapshot = Azin_Catalog::invoice_snapshot_meta( (string) $brand_id, (string) $client_version, (string) $brand_name );
			return is_array( $snapshot ) ? $snapshot : null;
		}
		return null;
	}

	/**
	 * Best-effort removal of an uploaded PDF from our own uploads folder.
	 *
	 * @param string $url PDF URL stored on the invoice.
	 * @return void
	 */
	protected static function delete_pdf_file( $url ) {
		if ( ! is_string( $url ) || '' === $url ) {
			return;
		}
		$path = wp_parse_url( $url, PHP_URL_PATH );
		if ( ! is_string( $path ) || false === strpos( $path, '/azin-proforma/pdfs/' ) ) {
			return;
		}
		$base = basename( $path );
		if ( '' === $base || '.pdf' !== substr( $base, -4 ) ) {
			return;
		}
		$uploads = wp_upload_dir();
		if ( empty( $uploads['basedir'] ) ) {
			return;
		}
		$file = trailingslashit( $uploads['basedir'] ) . 'azin-proforma/pdfs/' . $base;
		if ( is_file( $file ) ) {
			@unlink( $file ); // phpcs:ignore WordPress.PHP.NoSilencedErrors.Discouraged
		}
	}

	/* ---------------------------------------------------------------------
	 * REST handlers
	 * ------------------------------------------------------------------ */

	/**
	 * GET /invoices.
	 *
	 * @param WP_REST_Request $request Request.
	 * @return WP_REST_Response|WP_Error
	 */
	public static function rest_list( $request ) {
		global $wpdb;
		$table = Azin_DB::invoices_table();

		$page_raw = $request->get_param( 'page' );
		$page     = is_scalar( $page_raw ) ? (int) $page_raw : 1;
		if ( $page < 1 ) {
			$page = 1;
		}
		$per_raw  = $request->get_param( 'per_page' );
		$per_page = is_scalar( $per_raw ) ? (int) $per_raw : 20;
		if ( $per_page < 1 ) {
			$per_page = 20;
		}
		if ( $per_page > 100 ) {
			$per_page = 100;
		}

		$status = '';
		$raw_status = $request->get_param( 'status' );
		if ( null !== $raw_status && '' !== $raw_status ) {
			if ( ! is_scalar( $raw_status ) ) {
				return Azin_Rest::error( 'azin_invalid_input', 'وضعیت انتخابی نامعتبر است.', 400 );
			}
			$status = strtolower( sanitize_key( (string) $raw_status ) );
			if ( '' !== $status && ! in_array( $status, array( 'draft', 'issued' ), true ) ) {
				return Azin_Rest::error( 'azin_invalid_input', 'وضعیت انتخابی نامعتبر است.', 400 );
			}
		}

		$where = array();
		$args  = array();
		if ( ! current_user_can( 'manage_options' ) ) {
			$where[] = 'user_id = %d';
			$args[]  = get_current_user_id();
		}
		if ( '' !== $status ) {
			$where[] = 'status = %s';
			$args[]  = $status;
		}
		// By default only the current revision of each document is listed;
		// historical revisions stay reachable via /history or include_history=1.
		$include_history = (bool) $request->get_param( 'include_history' );
		if ( ! $include_history ) {
			$where[] = 'is_current = 1';
		}
		$where_sql = $where ? 'WHERE ' . implode( ' AND ', $where ) : '';

		$count_sql = "SELECT COUNT(*) FROM {$table} {$where_sql}";
		$total     = (int) ( $args ? $wpdb->get_var( $wpdb->prepare( $count_sql, ...$args ) ) : $wpdb->get_var( $count_sql ) );

		$offset   = ( $page - 1 ) * $per_page;
		$list_sql = "SELECT * FROM {$table} {$where_sql} ORDER BY created_at DESC, id DESC LIMIT %d OFFSET %d";
		$list_args = array_merge( $args, array( $per_page, $offset ) );
		$rows      = $wpdb->get_results( $wpdb->prepare( $list_sql, ...$list_args ) );

		$items = array();
		if ( is_array( $rows ) ) {
			foreach ( $rows as $row ) {
				$items[] = self::format_invoice( $row );
			}
		}

		return new WP_REST_Response(
			array(
				'items'    => $items,
				'total'    => $total,
				'page'     => $page,
				'per_page' => $per_page,
			),
			200
		);
	}

	/**
	 * Read and validate the optional `Idempotency-Key` request header.
	 *
	 * @param WP_REST_Request $request Request.
	 * @return string|null|WP_Error
	 */
	protected static function idempotency_key( $request ) {
		$raw = $request->get_header( 'Idempotency-Key' );
		if ( null === $raw || '' === trim( (string) $raw ) ) {
			return null;
		}
		$key = trim( (string) $raw );
		if ( strlen( $key ) > 128 || ! preg_match( '/^[A-Za-z0-9_.:\-]+$/', $key ) ) {
			return Azin_Rest::error( 'azin_invalid_idempotency_key', 'کلید Idempotency-Key نامعتبر است (حداکثر ۱۲۸ کاراکتر از حروف، رقم، . _ : -).', 400 );
		}
		return $key;
	}

	/**
	 * Canonical hash of a create request body.
	 *
	 * @param array $params Request params.
	 * @return string SHA-256 hex.
	 */
	protected static function request_hash( $params ) {
		$normalize = function ( $value ) use ( &$normalize ) {
			if ( is_array( $value ) ) {
				$is_list = array_keys( $value ) === range( 0, count( $value ) - 1 );
				if ( ! $is_list ) {
					ksort( $value );
				}
				foreach ( $value as $k => $v ) {
					$value[ $k ] = $normalize( $v );
				}
			}
			return $value;
		};
		return hash( 'sha256', (string) wp_json_encode( $normalize( $params ) ) );
	}

	/**
	 * Reserve an idempotency key, or return a previous result.
	 *
	 * States: `new` (proceed), `replay` (return stored resource), or WP_Error
	 * for a conflicting body (409) / in-flight duplicate (409).
	 *
	 * @param int    $user_id User ID.
	 * @param string $scope   Scope ('invoice_create').
	 * @param string $key     Idempotency key.
	 * @param string $hash    Request hash.
	 * @return array<string,mixed>|WP_Error
	 */
	protected static function idempotency_begin( $user_id, $scope, $key, $hash ) {
		global $wpdb;
		$table = Azin_DB::idempotency_table();
		$now   = Azin_Util::now_mysql();
		$ok    = $wpdb->insert(
			$table,
			array(
				'user_id'      => (int) $user_id,
				'scope'        => (string) $scope,
				'idem_key'     => (string) $key,
				'request_hash' => (string) $hash,
				'resource_id'  => 0,
				'created_at'   => $now,
			),
			array( '%d', '%s', '%s', '%s', '%d', '%s' )
		);
		if ( $ok ) {
			return array( 'state' => 'new' );
		}
		$row = $wpdb->get_row( $wpdb->prepare( "SELECT * FROM {$table} WHERE user_id = %d AND scope = %s AND idem_key = %s", (int) $user_id, (string) $scope, (string) $key ) );
		if ( ! $row ) {
			// Unique-key collision on a failed insert (e.g. transient DB error).
			return Azin_Rest::error( 'azin_server_error', 'خطای داخلی سرور در ثبت کلید تکرار. لطفاً دوباره تلاش کنید.', 500 );
		}
		if ( ! hash_equals( (string) $row->request_hash, (string) $hash ) ) {
			return Azin_Rest::error( 'azin_idempotency_conflict', 'همین کلید Idempotency-Key قبلاً با محتوای متفاوتی استفاده شده است.', 409 );
		}
		if ( (int) $row->resource_id > 0 ) {
			return array( 'state' => 'replay', 'resource_id' => (int) $row->resource_id );
		}
		return Azin_Rest::error( 'azin_idempotency_in_progress', 'درخواست قبلی با همین کلید در حال پردازش است؛ لطفاً دوباره تلاش کنید.', 409 );
	}

	/**
	 * Attach the created resource to a reserved idempotency key.
	 *
	 * @param int    $user_id User ID.
	 * @param string $scope   Scope.
	 * @param string $key     Key.
	 * @param int    $id      Invoice ID.
	 * @return void
	 */
	protected static function idempotency_complete( $user_id, $scope, $key, $id ) {
		global $wpdb;
		$wpdb->update(
			Azin_DB::idempotency_table(),
			array( 'resource_id' => (int) $id ),
			array(
				'user_id'  => (int) $user_id,
				'scope'    => (string) $scope,
				'idem_key' => (string) $key,
			),
			array( '%d' ),
			array( '%d', '%s', '%s' )
		);
	}

	/**
	 * Release an idempotency reservation when the create attempt failed.
	 *
	 * @param int    $user_id User ID.
	 * @param string $scope   Scope.
	 * @param string $key     Key.
	 * @return void
	 */
	protected static function idempotency_release( $user_id, $scope, $key ) {
		global $wpdb;
		$wpdb->delete(
			Azin_DB::idempotency_table(),
			array(
				'user_id'     => (int) $user_id,
				'scope'       => (string) $scope,
				'idem_key'    => (string) $key,
				'resource_id' => 0,
			),
			array( '%d', '%s', '%s', '%d' )
		);
	}

	/**
	 * POST /invoices.
	 *
	 * @param WP_REST_Request $request Request.
	 * @return WP_REST_Response|WP_Error
	 */
	public static function rest_create( $request ) {
		global $wpdb;
		$table  = Azin_DB::invoices_table();
		$params = Azin_Util::json_params( $request );
		$data   = self::prepare_invoice( $params, 'create', null );
		if ( is_wp_error( $data ) ) {
			return $data;
		}

		$user_id = (int) get_current_user_id();
		$idem    = self::idempotency_key( $request );
		if ( is_wp_error( $idem ) ) {
			return $idem;
		}
		$req_hash = self::request_hash( $params );
		$ledger   = null;
		if ( null !== $idem ) {
			$begin = self::idempotency_begin( $user_id, 'invoice_create', $idem, $req_hash );
			if ( is_wp_error( $begin ) ) {
				return $begin;
			}
			if ( 'replay' === $begin['state'] ) {
				$existing_row = self::find_row( (int) $begin['resource_id'] );
				if ( ! $existing_row || ! self::can_access( $existing_row ) ) {
					return Azin_Rest::error( 'azin_invoice_not_found', 'پیش‌فاکتور مورد نظر یافت نشد.', 404 );
				}
				$response = new WP_REST_Response( self::format_invoice( $existing_row ), 201 );
				$response->header( 'Idempotency-Replayed', 'true' );
				return $response;
			}
			$ledger = $idem;
		}

		$now    = Azin_Util::now_mysql();
		$issued = ( 'issued' === $data['status'] );
		$record = array(
			'user_id'            => $user_id,
			// Public number is always server-owned: AZ-YYYYMMDD-NNNN (or -RN for revisions).
			'number'             => '',
			'status'             => $data['status'],
			'currency'           => 'IRT',
			'brand_id'           => $data['brand_id'],
			'brand_name'         => $data['brand_name'],
			'price_list_version' => $data['price_list_version'],
			'customer_name'      => $data['customer_name'],
			'customer_phone'     => $data['customer_phone'],
			'customer_address'   => $data['customer_address'],
			'items_json'         => $data['items_json'],
			'subtotal'           => $data['subtotal'],
			'discount_value'     => $data['discount_value'],
			'discount_type'      => $data['discount_type'],
			'discount_amount'    => $data['discount_amount'],
			'shipping'           => $data['shipping'],
			'tax_percent'        => $data['tax_percent'],
			'tax_amount'         => $data['tax_amount'],
			'total'              => $data['total'],
			'notes'              => $data['notes'],
			'valid_until'        => $data['valid_until'],
			'source'             => $data['source'],
			'pdf_url'            => '',
			'meta_json'          => $data['meta_json'],
			'revision'           => 1,
			'root_invoice_id'    => 0,
			'supersedes_id'      => 0,
			'is_current'         => 1,
			'issued_at'          => $issued ? $now : null,
			'locked_at'          => $issued ? $now : null,
			'created_at'         => $now,
			'updated_at'         => $now,
		);
		$formats = array( '%d', '%s', '%s', '%s', '%s', '%s', '%s', '%s', '%s', '%s', '%s', '%d', '%d', '%s', '%d', '%d', '%f', '%d', '%d', '%s', '%s', '%s', '%s', '%s', '%d', '%d', '%d', '%d', '%s', '%s', '%s', '%s' );

		$inserted = $wpdb->insert( $table, $record, $formats );
		if ( ! $inserted ) {
			if ( null !== $ledger ) {
				self::idempotency_release( $user_id, 'invoice_create', $ledger );
			}
			return Azin_Rest::error( 'azin_server_error', 'خطای داخلی سرور در ذخیره‌سازی پیش‌فاکتور. لطفاً دوباره تلاش کنید.', 500 );
		}
		$id = (int) $wpdb->insert_id;

		$auto = self::auto_number( $id, $now );
		$wpdb->update(
			$table,
			array(
				'number'          => $auto,
				'root_invoice_id' => $id,
			),
			array( 'id' => $id ),
			array( '%s', '%d' ),
			array( '%d' )
		);
		if ( null !== $ledger ) {
			self::idempotency_complete( $user_id, 'invoice_create', $ledger, $id );
		}

		$row = self::find_row( $id );
		if ( ! $row ) {
			return Azin_Rest::error( 'azin_server_error', 'خطای داخلی سرور. لطفاً دوباره تلاش کنید.', 500 );
		}
		$response = new WP_REST_Response( self::format_invoice( $row ), 201 );
		$response->header( 'Location', rest_url( AZIN_PROFORMA_REST_NS . '/invoices/' . $id ) );
		return $response;
	}

	/**
	 * GET /invoices/{id}.
	 *
	 * @param WP_REST_Request $request Request.
	 * @return WP_REST_Response|WP_Error
	 */
	public static function rest_get( $request ) {
		$row = self::find_row( absint( $request->get_param( 'id' ) ) );
		if ( ! $row || ! self::can_access( $row ) ) {
			return Azin_Rest::error( 'azin_invoice_not_found', 'پیش‌فاکتور مورد نظر یافت نشد.', 404 );
		}
		return new WP_REST_Response( self::format_invoice( $row ), 200 );
	}

	/**
	 * PUT/PATCH /invoices/{id}.
	 *
	 * @param WP_REST_Request $request Request.
	 * @return WP_REST_Response|WP_Error
	 */
	public static function rest_update( $request ) {
		global $wpdb;
		$table = Azin_DB::invoices_table();
		$id    = absint( $request->get_param( 'id' ) );
		$row   = self::find_row( $id );
		if ( ! $row || ! self::can_access( $row ) ) {
			return Azin_Rest::error( 'azin_invoice_not_found', 'پیش‌فاکتور مورد نظر یافت نشد.', 404 );
		}
		if ( self::is_locked( $row ) ) {
			return Azin_Rest::error( 'azin_invoice_locked', 'این پیش‌فاکتور صادر شده و غیرقابل‌ویرایش است. برای اصلاح، نسخهٔ جدید (revise) بسازید.', 409 );
		}
		if ( ! self::is_current_row( $row ) ) {
			return Azin_Rest::error( 'azin_invoice_superseded', 'این نسخهٔ سند دیگر نسخهٔ جاری نیست.', 409 );
		}

		$mode   = ( 'PUT' === strtoupper( (string) $request->get_method() ) ) ? 'put' : 'patch';
		$params = Azin_Util::json_params( $request );
		$data   = self::prepare_invoice( $params, $mode, $row );
		if ( is_wp_error( $data ) ) {
			return $data;
		}

		// The public number is immutable after creation (server-owned).
		$number = '' !== (string) $row->number ? (string) $row->number : self::auto_number( $id, (string) $row->created_at );

		$now    = Azin_Util::now_mysql();
		$newly_issued = ( 'issued' === $data['status'] && ! self::is_locked( $row ) );
		$update = array(
			'number'             => $number,
			'status'             => $data['status'],
			'brand_id'           => $data['brand_id'],
			'brand_name'         => $data['brand_name'],
			'price_list_version' => $data['price_list_version'],
			'customer_name'      => $data['customer_name'],
			'customer_phone'     => $data['customer_phone'],
			'customer_address'   => $data['customer_address'],
			'items_json'         => $data['items_json'],
			'subtotal'           => $data['subtotal'],
			'discount_value'     => $data['discount_value'],
			'discount_type'      => $data['discount_type'],
			'discount_amount'    => $data['discount_amount'],
			'shipping'           => $data['shipping'],
			'tax_percent'        => $data['tax_percent'],
			'tax_amount'         => $data['tax_amount'],
			'total'              => $data['total'],
			'notes'              => $data['notes'],
			'valid_until'        => $data['valid_until'],
			'source'             => $data['source'],
			'meta_json'          => $data['meta_json'],
			'issued_at'          => $newly_issued ? $now : $row->issued_at,
			'locked_at'          => $newly_issued ? $now : $row->locked_at,
			'updated_at'         => $now,
		);
		$formats = array( '%s', '%s', '%s', '%s', '%s', '%s', '%s', '%s', '%s', '%d', '%d', '%s', '%d', '%d', '%f', '%d', '%d', '%s', '%s', '%s', '%s', '%s', '%s', '%s' );

		// Guard the write against a concurrent issue/revise. The row was read as
		// an editable draft above; without these conditions a request that lost
		// that race could overwrite an issued (locked) document.
		$editable_where = array(
			'id'         => $id,
			'status'     => 'draft',
			'is_current' => 1,
			'locked_at'  => null,
		);
		$updated = $wpdb->update( $table, $update, $editable_where, $formats, array( '%d', '%s', '%d', '%s' ) );
		if ( false === $updated ) {
			return Azin_Rest::error( 'azin_server_error', 'خطای داخلی سرور در ذخیره‌سازی پیش‌فاکتور. لطفاً دوباره تلاش کنید.', 500 );
		}

		$fresh = self::find_row( $id );
		if ( ! $fresh || ! self::can_access( $fresh ) ) {
			return Azin_Rest::error( 'azin_invoice_not_found', 'پیش‌فاکتور مورد نظر یافت نشد.', 404 );
		}
		if ( 0 === (int) $updated ) {
			// Zero rows can mean either "the draft was issued/replaced while we
			// were validating" or "the PATCH sent values identical to storage".
			if ( self::is_locked( $fresh ) ) {
				return Azin_Rest::error( 'azin_invoice_locked', 'این پیش‌فاکتور صادر شده و غیرقابل‌ویرایش است. برای اصلاح، نسخهٔ جدید (revise) بسازید.', 409 );
			}
			if ( ! self::is_current_row( $fresh ) ) {
				return Azin_Rest::error( 'azin_invoice_superseded', 'این نسخهٔ سند دیگر نسخهٔ جاری نیست.', 409 );
			}
		}
		return new WP_REST_Response( self::format_invoice( $fresh ), 200 );
	}

	/**
	 * DELETE /invoices/{id}.
	 *
	 * @param WP_REST_Request $request Request.
	 * @return WP_REST_Response|WP_Error
	 */
	public static function rest_delete( $request ) {
		global $wpdb;
		$table = Azin_DB::invoices_table();
		$id    = absint( $request->get_param( 'id' ) );
		$row   = self::find_row( $id );
		if ( ! $row || ! self::can_access( $row ) ) {
			return Azin_Rest::error( 'azin_invoice_not_found', 'پیش‌فاکتور مورد نظر یافت نشد.', 404 );
		}
		if ( self::is_locked( $row ) ) {
			return Azin_Rest::error( 'azin_invoice_locked', 'پیش‌فاکتور صادرشده قابل حذف نیست؛ برای ابطال/اصلاح، نسخهٔ جدید بسازید.', 409 );
		}
		if ( ! self::is_current_row( $row ) ) {
			return Azin_Rest::error( 'azin_invoice_superseded', 'این نسخهٔ سند دیگر نسخهٔ جاری نیست.', 409 );
		}
		$wpdb->query( 'START TRANSACTION' );
		$deleted = $wpdb->delete(
			$table,
			array(
				'id'         => $id,
				'status'     => 'draft',
				'is_current' => 1,
				'locked_at'  => null,
			),
			array( '%d', '%s', '%d', '%s' )
		);
		if ( false === $deleted ) {
			$wpdb->query( 'ROLLBACK' );
			return Azin_Rest::error( 'azin_server_error', 'خطای داخلی سرور در حذف پیش‌فاکتور. لطفاً دوباره تلاش کنید.', 500 );
		}
		if ( 0 === (int) $deleted ) {
			$wpdb->query( 'ROLLBACK' );
			$fresh = self::find_row( $id );
			if ( ! $fresh || ! self::can_access( $fresh ) ) {
				return Azin_Rest::error( 'azin_invoice_not_found', 'پیش‌فاکتور مورد نظر یافت نشد.', 404 );
			}
			if ( self::is_locked( $fresh ) ) {
				return Azin_Rest::error( 'azin_invoice_locked', 'پیش‌فاکتور صادرشده قابل حذف نیست؛ برای ابطال/اصلاح، نسخهٔ جدید بسازید.', 409 );
			}
			return Azin_Rest::error( 'azin_invoice_superseded', 'این نسخهٔ سند دیگر نسخهٔ جاری نیست.', 409 );
		}
		// Deleting the current draft revision must not leave the document
		// chain without a current row: restore its immediate predecessor.
		$predecessor_id = isset( $row->supersedes_id ) ? (int) $row->supersedes_id : 0;
		if ( $predecessor_id > 0 ) {
			$root_id = isset( $row->root_invoice_id ) && (int) $row->root_invoice_id > 0
				? (int) $row->root_invoice_id
				: (int) $row->id;
			$restored = $wpdb->update(
				$table,
				array(
					'is_current' => 1,
					'updated_at' => Azin_Util::now_mysql(),
				),
				array(
					'id'             => $predecessor_id,
					'root_invoice_id' => $root_id,
					'is_current'     => 0,
				),
				array( '%d', '%s' ),
				array( '%d', '%d', '%d' )
			);
			if ( 1 !== (int) $restored ) {
				$wpdb->query( 'ROLLBACK' );
				return Azin_Rest::error( 'azin_server_error', 'بازگردانی نسخهٔ قبلی سند پس از حذف ناموفق بود؛ دوباره تلاش کنید.', 500 );
			}
		}
		$wpdb->query( 'COMMIT' );
		self::delete_pdf_file( (string) $row->pdf_url );
		return new WP_REST_Response( array( 'success' => true ), 200 );
	}

	/**
	 * POST /invoices/{id}/revise — create a new immutable revision.
	 *
	 * The source row is never modified (except `is_current` moving to the new
	 * revision) so historical documents stay byte-for-byte intact. Omitted
	 * body fields are copied from the source; `number` is always server-owned.
	 *
	 * @param WP_REST_Request $request Request.
	 * @return WP_REST_Response|WP_Error
	 */
	public static function rest_revise( $request ) {
		global $wpdb;
		$table = Azin_DB::invoices_table();
		$id    = absint( $request->get_param( 'id' ) );
		$row   = self::find_row( $id );
		if ( ! $row || ! self::can_access( $row ) ) {
			return Azin_Rest::error( 'azin_invoice_not_found', 'پیش‌فاکتور مورد نظر یافت نشد.', 404 );
		}
		if ( ! self::is_current_row( $row ) ) {
			return Azin_Rest::error( 'azin_invoice_superseded', 'فقط آخرین نسخهٔ سند قابل اصلاح است.', 409 );
		}

		$params = Azin_Util::json_params( $request );
		if ( ! is_array( $params ) ) {
			$params = array();
		}
		$items = json_decode( (string) $row->items_json, true );
		$meta  = json_decode( (string) $row->meta_json, true );
		$source = array(
			'status'             => (string) $row->status,
			'brand_id'           => isset( $row->brand_id ) ? (string) $row->brand_id : '',
			'brand_name'         => isset( $row->brand_name ) ? (string) $row->brand_name : '',
			'price_list_version' => isset( $row->price_list_version ) ? (string) $row->price_list_version : '',
			'customer'           => array(
				'name'    => (string) $row->customer_name,
				'phone'   => (string) $row->customer_phone,
				'address' => (string) ( isset( $row->customer_address ) ? $row->customer_address : '' ),
			),
			'items'         => is_array( $items ) ? $items : array(),
			'discount'      => (int) $row->discount_value,
			'discount_type' => (string) $row->discount_type,
			'shipping'      => (int) ( isset( $row->shipping ) ? $row->shipping : 0 ),
			'tax_percent'   => (float) $row->tax_percent,
			'notes'         => (string) ( isset( $row->notes ) ? $row->notes : '' ),
			'valid_until'   => ( ! empty( $row->valid_until ) && '0000-00-00' !== $row->valid_until ) ? (string) $row->valid_until : null,
			'source'        => (string) $row->source,
			'meta'          => is_array( $meta ) ? $meta : array(),
		);
		// `number` and revision metadata are server-owned; any client values are ignored.
		unset( $params['number'], $params['revision'], $params['root_invoice_id'], $params['supersedes_id'], $params['is_current'], $params['issued_at'], $params['locked_at'] );
		$merged = array_merge( $source, $params );
		$data   = self::prepare_invoice( $merged, 'put', null );
		if ( is_wp_error( $data ) ) {
			return $data;
		}

		$root_id    = isset( $row->root_invoice_id ) && (int) $row->root_invoice_id > 0 ? (int) $row->root_invoice_id : (int) $row->id;
		$root_row   = self::find_row( $root_id );
		$root_num   = $root_row && '' !== (string) $root_row->number ? (string) $root_row->number : self::auto_number( $root_id, (string) $row->created_at );
		$revision   = ( isset( $row->revision ) ? (int) $row->revision : 1 ) + 1;
		$number     = $root_num . '-R' . $revision;
		$now        = Azin_Util::now_mysql();
		$issued     = ( 'issued' === $data['status'] );
		// Keep the document owner when an admin revises someone else's invoice;
		// only a customer revising their own invoice would otherwise match.
		$user_id    = isset( $row->user_id ) ? (int) $row->user_id : (int) get_current_user_id();

		$record = array(
			'user_id'            => $user_id,
			'number'             => $number,
			'status'             => $data['status'],
			'currency'           => 'IRT',
			'brand_id'           => $data['brand_id'],
			'brand_name'         => $data['brand_name'],
			'price_list_version' => $data['price_list_version'],
			'customer_name'      => $data['customer_name'],
			'customer_phone'     => $data['customer_phone'],
			'customer_address'   => $data['customer_address'],
			'items_json'         => $data['items_json'],
			'subtotal'           => $data['subtotal'],
			'discount_value'     => $data['discount_value'],
			'discount_type'      => $data['discount_type'],
			'discount_amount'    => $data['discount_amount'],
			'shipping'           => $data['shipping'],
			'tax_percent'        => $data['tax_percent'],
			'tax_amount'         => $data['tax_amount'],
			'total'              => $data['total'],
			'notes'              => $data['notes'],
			'valid_until'        => $data['valid_until'],
			'source'             => $data['source'],
			'pdf_url'            => '',
			'meta_json'          => $data['meta_json'],
			'revision'           => $revision,
			'root_invoice_id'    => $root_id,
			'supersedes_id'      => (int) $row->id,
			'is_current'         => 1,
			'issued_at'          => $issued ? $now : null,
			'locked_at'          => $issued ? $now : null,
			'created_at'         => $now,
			'updated_at'         => $now,
		);
		$formats = array( '%d', '%s', '%s', '%s', '%s', '%s', '%s', '%s', '%s', '%s', '%s', '%d', '%d', '%s', '%d', '%d', '%f', '%d', '%d', '%s', '%s', '%s', '%s', '%s', '%d', '%d', '%d', '%d', '%s', '%s', '%s', '%s' );

		$wpdb->query( 'START TRANSACTION' );
		$inserted = $wpdb->insert( $table, $record, $formats );
		if ( ! $inserted ) {
			$wpdb->query( 'ROLLBACK' );
			return Azin_Rest::error( 'azin_server_error', 'خطای داخلی سرور در ثبت نسخهٔ جدید. لطفاً دوباره تلاش کنید.', 500 );
		}
		$new_id = (int) $wpdb->insert_id;
		// Atomically move the "current" pointer; a concurrent revise loses.
		$moved = $wpdb->query(
			$wpdb->prepare(
				"UPDATE {$table} SET is_current = 0, updated_at = %s WHERE id = %d AND is_current = 1",
				$now,
				(int) $row->id
			)
		);
		if ( 1 !== (int) $moved ) {
			$wpdb->query( 'ROLLBACK' );
			return Azin_Rest::error( 'azin_invoice_superseded', 'این سند هم‌زمان اصلاح شد؛ آخرین نسخه را دوباره بخوانید.', 409 );
		}
		$wpdb->query( 'COMMIT' );

		$fresh = self::find_row( $new_id );
		if ( ! $fresh ) {
			return Azin_Rest::error( 'azin_server_error', 'خطای داخلی سرور. لطفاً دوباره تلاش کنید.', 500 );
		}
		$response = new WP_REST_Response( self::format_invoice( $fresh ), 201 );
		$response->header( 'Location', rest_url( AZIN_PROFORMA_REST_NS . '/invoices/' . $new_id ) );
		return $response;
	}

	/**
	 * GET /invoices/{id}/history — every revision of the document chain.
	 *
	 * @param WP_REST_Request $request Request.
	 * @return WP_REST_Response|WP_Error
	 */
	public static function rest_history( $request ) {
		global $wpdb;
		$table = Azin_DB::invoices_table();
		$id    = absint( $request->get_param( 'id' ) );
		$row   = self::find_row( $id );
		if ( ! $row || ! self::can_access( $row ) ) {
			return Azin_Rest::error( 'azin_invoice_not_found', 'پیش‌فاکتور مورد نظر یافت نشد.', 404 );
		}
		$root_id = isset( $row->root_invoice_id ) && (int) $row->root_invoice_id > 0 ? (int) $row->root_invoice_id : (int) $row->id;
		$rows    = $wpdb->get_results(
			$wpdb->prepare(
				"SELECT * FROM {$table} WHERE root_invoice_id = %d OR id = %d ORDER BY revision ASC, id ASC",
				$root_id,
				$root_id
			)
		);
		$items   = array();
		$current = 0;
		if ( is_array( $rows ) ) {
			foreach ( $rows as $r ) {
				$items[] = self::format_invoice( $r );
				if ( self::is_current_row( $r ) ) {
					$current = (int) $r->id;
				}
			}
		}
		return new WP_REST_Response(
			array(
				'root_invoice_id' => $root_id,
				'current_id'      => $current,
				'items'           => $items,
			),
			200
		);
	}

	/**
	 * POST /invoices/{id}/pdf (multipart field `file`).
	 *
	 * Owner only (admins may read/update any invoice but uploads belong to the
	 * owner). Returns the new PDF URL and the refreshed invoice.
	 *
	 * @param WP_REST_Request $request Request.
	 * @return WP_REST_Response|WP_Error
	 */
	public static function rest_upload_pdf( $request ) {
		global $wpdb;
		$table = Azin_DB::invoices_table();
		$id    = absint( $request->get_param( 'id' ) );
		$row   = self::find_row( $id );
		// Owner only: do not reveal existence to other users (including admins).
		if ( ! $row || ( (int) $row->user_id !== get_current_user_id() ) ) {
			return Azin_Rest::error( 'azin_invoice_not_found', 'پیش‌فاکتور مورد نظر یافت نشد.', 404 );
		}
		if ( ! self::is_current_row( $row ) ) {
			return Azin_Rest::error( 'azin_invoice_superseded', 'این نسخهٔ سند دیگر نسخهٔ جاری نیست؛ PDF نسخهٔ جاری را بارگذاری کنید.', 409 );
		}

		$files = $request->get_file_params();
		if ( ! is_array( $files ) || empty( $files ) ) {
			$files = isset( $_FILES ) && is_array( $_FILES ) ? $_FILES : array(); // phpcs:ignore WordPress.Security.NonceVerification.Recommended
		}
		$file = isset( $files['file'] ) && is_array( $files['file'] ) ? $files['file'] : null;
		if ( ! $file ) {
			return Azin_Rest::error( 'azin_invalid_input', 'فایلی برای بارگذاری انتخاب نشده است. فایل PDF را در فیلد file ارسال کنید.', 400 );
		}

		$error_code = isset( $file['error'] ) ? (int) $file['error'] : UPLOAD_ERR_NO_FILE;
		if ( UPLOAD_ERR_OK !== $error_code ) {
			if ( in_array( $error_code, array( UPLOAD_ERR_INI_SIZE, UPLOAD_ERR_FORM_SIZE ), true ) ) {
				return Azin_Rest::error( 'azin_invalid_input', 'حجم فایل PDF نباید بیشتر از ۱۵ مگابایت باشد.', 400 );
			}
			if ( UPLOAD_ERR_NO_FILE === $error_code ) {
				return Azin_Rest::error( 'azin_invalid_input', 'فایلی برای بارگذاری انتخاب نشده است.', 400 );
			}
			return Azin_Rest::error( 'azin_invalid_input', 'بارگذاری فایل PDF ناموفق بود. لطفاً دوباره تلاش کنید.', 400 );
		}

		$tmp = isset( $file['tmp_name'] ) ? (string) $file['tmp_name'] : '';
		if ( '' === $tmp || ! is_file( $tmp ) ) {
			return Azin_Rest::error( 'azin_invalid_input', 'بارگذاری فایل PDF ناموفق بود. لطفاً دوباره تلاش کنید.', 400 );
		}
		$size = @filesize( $tmp ); // phpcs:ignore WordPress.PHP.NoSilencedErrors.Discouraged
		if ( false === $size || $size <= 0 ) {
			return Azin_Rest::error( 'azin_invalid_input', 'فایل PDF ارسالی خالی است.', 400 );
		}
		if ( $size > self::MAX_PDF_BYTES ) {
			return Azin_Rest::error( 'azin_invalid_input', 'حجم فایل PDF نباید بیشتر از ۱۵ مگابایت باشد.', 400 );
		}

		$header = @file_get_contents( $tmp, false, null, 0, 5 ); // phpcs:ignore WordPress.PHP.NoSilencedErrors.Discouraged
		if ( ! is_string( $header ) || 0 !== strncmp( $header, '%PDF-', 5 ) ) {
			return Azin_Rest::error( 'azin_invalid_input', 'فایل ارسالی باید یک PDF معتبر باشد (امضای %PDF).', 400 );
		}

		$detected_mime = '';
		if ( function_exists( 'finfo_open' ) ) {
			$finfo = finfo_open( FILEINFO_MIME_TYPE );
			if ( $finfo ) {
				$detected_mime = (string) finfo_file( $finfo, $tmp );
				finfo_close( $finfo );
			}
		}
		$detected_mime = strtolower( trim( $detected_mime ) );
		$allowed_mimes = array( 'application/pdf', 'application/x-pdf' );
		if ( '' !== $detected_mime ) {
			if ( ! in_array( $detected_mime, $allowed_mimes, true ) ) {
				return Azin_Rest::error( 'azin_invalid_input', 'نوع فایل ارسالی باید application/pdf باشد.', 400 );
			}
		} else {
			$client_mime = isset( $file['type'] ) ? strtolower( trim( (string) $file['type'] ) ) : '';
			if ( '' !== $client_mime && ! in_array( $client_mime, $allowed_mimes, true ) ) {
				return Azin_Rest::error( 'azin_invalid_input', 'نوع فایل ارسالی باید application/pdf باشد.', 400 );
			}
		}

		$uploads = wp_upload_dir();
		if ( ! empty( $uploads['error'] ) || empty( $uploads['basedir'] ) || empty( $uploads['baseurl'] ) ) {
			return Azin_Rest::error( 'azin_server_error', 'پوشه بارگذاری فایل‌ها در دسترس نیست.', 500 );
		}
		$dir = trailingslashit( $uploads['basedir'] ) . 'azin-proforma/pdfs';
		if ( ! wp_mkdir_p( $dir ) ) {
			return Azin_Rest::error( 'azin_server_error', 'ایجاد پوشه ذخیره PDF ناموفق بود.', 500 );
		}

		$filename = 'azin-invoice-' . $id . '-' . bin2hex( random_bytes( 4 ) ) . '.pdf';
		$dest     = trailingslashit( $dir ) . $filename;
		if ( file_exists( $dest ) ) {
			$filename = 'azin-invoice-' . $id . '-' . bin2hex( random_bytes( 6 ) ) . '.pdf';
			$dest     = trailingslashit( $dir ) . $filename;
		}

		$moved = false;
		if ( is_uploaded_file( $tmp ) ) {
			$moved = @move_uploaded_file( $tmp, $dest ); // phpcs:ignore WordPress.PHP.NoSilencedErrors.Discouraged
		}
		if ( ! $moved ) {
			// Fallback for non-standard upload stacks / local test harnesses.
			$moved = @copy( $tmp, $dest ); // phpcs:ignore WordPress.PHP.NoSilencedErrors.Discouraged
			if ( $moved ) {
				@unlink( $tmp ); // phpcs:ignore WordPress.PHP.NoSilencedErrors.Discouraged
			}
		}
		if ( ! $moved ) {
			return Azin_Rest::error( 'azin_server_error', 'ذخیره فایل PDF ناموفق بود. لطفاً دوباره تلاش کنید.', 500 );
		}
		@chmod( $dest, 0644 ); // phpcs:ignore WordPress.PHP.NoSilencedErrors.Discouraged

		$url = esc_url_raw( trailingslashit( $uploads['baseurl'] ) . 'azin-proforma/pdfs/' . $filename );
		$now = Azin_Util::now_mysql();
		$ok  = $wpdb->update(
			$table,
			array(
				'pdf_url'    => $url,
				'updated_at' => $now,
			),
			array(
				'id'         => $id,
				'is_current' => 1,
			),
			array( '%s', '%s' ),
			array( '%d', '%d' )
		);
		if ( false === $ok ) {
			@unlink( $dest ); // phpcs:ignore WordPress.PHP.NoSilencedErrors.Discouraged
			return Azin_Rest::error( 'azin_server_error', 'ثبت اطلاعات PDF ناموفق بود. لطفاً دوباره تلاش کنید.', 500 );
		}
		if ( 0 === (int) $ok ) {
			@unlink( $dest ); // phpcs:ignore WordPress.PHP.NoSilencedErrors.Discouraged
			$fresh_guard = self::find_row( $id );
			if ( ! $fresh_guard || (int) $fresh_guard->user_id !== get_current_user_id() ) {
				return Azin_Rest::error( 'azin_invoice_not_found', 'پیش‌فاکتور مورد نظر یافت نشد.', 404 );
			}
			if ( ! self::is_current_row( $fresh_guard ) ) {
				return Azin_Rest::error( 'azin_invoice_superseded', 'این نسخهٔ سند دیگر نسخهٔ جاری نیست؛ PDF نسخهٔ جاری را بارگذاری کنید.', 409 );
			}
			return Azin_Rest::error( 'azin_server_error', 'ثبت اطلاعات PDF ناموفق بود. لطفاً دوباره تلاش کنید.', 500 );
		}
		// Replacing a PDF must not leave the superseded file publicly reachable.
		$old_pdf = (string) $row->pdf_url;
		if ( '' !== $old_pdf && $old_pdf !== $url ) {
			self::delete_pdf_file( $old_pdf );
		}

		$fresh = self::find_row( $id );
		if ( ! $fresh ) {
			return Azin_Rest::error( 'azin_invoice_not_found', 'پیش‌فاکتور مورد نظر یافت نشد.', 404 );
		}
		return new WP_REST_Response(
			array(
				'pdf_url' => $url,
				'invoice' => self::format_invoice( $fresh ),
			),
			200
		);
	}
}
