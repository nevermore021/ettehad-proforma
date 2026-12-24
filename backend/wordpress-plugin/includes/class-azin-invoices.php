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
	protected static function find_row( $id ) {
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
	protected static function can_access( $row ) {
		return current_user_can( 'manage_options' ) || ( (int) $row->user_id === get_current_user_id() );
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
		if ( $meta_was_supplied ) {
			$meta_json = empty( $meta ) ? '{}' : wp_json_encode( $meta );
			if ( ! is_string( $meta_json ) ) {
				return Azin_Rest::error( 'azin_invalid_input', 'ساختار meta نامعتبر است.', 400 );
			}
		} else {
			$meta_json = (string) $existing->meta_json;
			if ( '' === $meta_json ) {
				$meta_json = '{}';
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
			$discount_amount = (int) round( $subtotal * $discount_value / 100 );
		} else {
			$discount_amount = min( $discount_value, $subtotal );
		}
		$taxable = $subtotal - $discount_amount + $shipping;
		if ( $taxable > self::MAX_TOTAL ) {
			return Azin_Rest::error( 'azin_invalid_input', 'مبلغ کل پیش‌فاکتور بیش از حد مجاز است.', 400 );
		}
		$tax_amount = (int) round( $taxable * $tax_percent / 100 );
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
			'created_at'      => Azin_Util::iso_from_mysql( (string) $row->created_at ),
			'updated_at'      => Azin_Util::iso_from_mysql( (string) $row->updated_at ),
		);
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

		$now    = Azin_Util::now_mysql();
		$record = array(
			'user_id'            => get_current_user_id(),
			'number'             => $data['number'],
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
			'created_at'         => $now,
			'updated_at'         => $now,
		);
		$formats = array( '%d', '%s', '%s', '%s', '%s', '%s', '%s', '%s', '%s', '%s', '%s', '%d', '%d', '%s', '%d', '%d', '%f', '%d', '%d', '%s', '%s', '%s', '%s', '%s', '%s', '%s' );

		$inserted = $wpdb->insert( $table, $record, $formats );
		if ( ! $inserted ) {
			return Azin_Rest::error( 'azin_server_error', 'خطای داخلی سرور در ذخیره‌سازی پیش‌فاکتور. لطفاً دوباره تلاش کنید.', 500 );
		}
		$id = (int) $wpdb->insert_id;

		if ( '' === $data['number'] ) {
			$auto = self::auto_number( $id, $now );
			$wpdb->update( $table, array( 'number' => $auto ), array( 'id' => $id ), array( '%s' ), array( '%d' ) );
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

		$mode   = ( 'PUT' === strtoupper( (string) $request->get_method() ) ) ? 'put' : 'patch';
		$params = Azin_Util::json_params( $request );
		$data   = self::prepare_invoice( $params, $mode, $row );
		if ( is_wp_error( $data ) ) {
			return $data;
		}

		$number = $data['number'];
		if ( '' === $number ) {
			$number = '' !== (string) $row->number ? (string) $row->number : self::auto_number( $id, (string) $row->created_at );
		}

		$now    = Azin_Util::now_mysql();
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
			'updated_at'         => $now,
		);
		$formats = array( '%s', '%s', '%s', '%s', '%s', '%s', '%s', '%s', '%s', '%d', '%d', '%s', '%d', '%d', '%f', '%d', '%d', '%s', '%s', '%s', '%s', '%s' );

		$updated = $wpdb->update( $table, $update, array( 'id' => $id ), $formats, array( '%d' ) );
		if ( false === $updated ) {
			return Azin_Rest::error( 'azin_server_error', 'خطای داخلی سرور در ذخیره‌سازی پیش‌فاکتور. لطفاً دوباره تلاش کنید.', 500 );
		}

		$fresh = self::find_row( $id );
		if ( ! $fresh ) {
			return Azin_Rest::error( 'azin_invoice_not_found', 'پیش‌فاکتور مورد نظر یافت نشد.', 404 );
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
		$deleted = $wpdb->delete( $table, array( 'id' => $id ), array( '%d' ) );
		if ( false === $deleted ) {
			return Azin_Rest::error( 'azin_server_error', 'خطای داخلی سرور در حذف پیش‌فاکتور. لطفاً دوباره تلاش کنید.', 500 );
		}
		self::delete_pdf_file( (string) $row->pdf_url );
		return new WP_REST_Response( array( 'success' => true ), 200 );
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
			array( 'id' => $id ),
			array( '%s', '%s' ),
			array( '%d' )
		);
		if ( false === $ok ) {
			@unlink( $dest ); // phpcs:ignore WordPress.PHP.NoSilencedErrors.Discouraged
			return Azin_Rest::error( 'azin_server_error', 'ثبت اطلاعات PDF ناموفق بود. لطفاً دوباره تلاش کنید.', 500 );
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
