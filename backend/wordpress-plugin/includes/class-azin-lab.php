<?php
/**
 * AI Evaluation Lab (LAB-1/LAB-2/LAB-3) — consented samples, ground truth,
 * benchmark runs and leakage-safe splits.
 *
 * Security / honesty model:
 * - Every lab endpoint requires `manage_options` (admin only).
 * - A sample enters the lab only through the reports consent gate
 *   (explicit user consent + resolved report); manual admin upload is not
 *   implemented yet, and samples are always
 *   carries its license / source group.
 * - Samples that share a `source_group` (same image bytes / same document)
 *   can never be assigned to different splits (train/validation/test).
 * - Nothing here auto-trains or publishes a model; this is a measurement
 *   ledger. Missing metrics are stored as null, never invented.
 *
 * @package Azin_Proforma
 */

defined( 'ABSPATH' ) || exit;

/**
 * Lab samples + benchmark runs service and admin UI.
 */
class Azin_Lab {

	const CATEGORIES = array( 'printed', 'handwritten', 'invoice', 'catalog', 'size_table', 'form', 'other' );
	const SPLITS     = array( 'unassigned', 'train', 'validation', 'test' );
	const GT_STATUS  = array( 'pending', 'reviewed', 'approved' );
	const METRIC_KEYS = array(
		'cer',
		'wer',
		'price_accuracy',
		'code_accuracy',
		'size_accuracy',
		'table_accuracy',
		'field_accuracy',
		'confidence',
		'hallucination_rate',
	);

	const MAX_TEXT      = 5000;
	const MAX_JSON      = 200000;
	const MAX_NOTES     = 5000;

	/**
	 * Samples table name.
	 *
	 * @return string
	 */
	public static function table() {
		return Azin_DB::table( 'lab_samples' );
	}

	/**
	 * Runs table name.
	 *
	 * @return string
	 */
	public static function runs_table() {
		return Azin_DB::table( 'lab_runs' );
	}

	/**
	 * Error helper.
	 *
	 * @param string               $code    Code.
	 * @param string               $message Persian message.
	 * @param int                  $status  HTTP status.
	 * @param array<string, mixed> $extra   Extra data.
	 * @return WP_Error
	 */
	protected static function err( $code, $message, $status = 400, $extra = array() ) {
		return new WP_Error( (string) $code, (string) $message, array_merge( array( 'status' => (int) $status ), is_array( $extra ) ? $extra : array() ) );
	}

	/* =====================================================================
	 * Pure helpers (unit-tested without WordPress)
	 * ================================================================== */

	/**
	 * Decode an object/array given as array or JSON string.
	 *
	 * @param mixed  $value Raw value.
	 * @param string $field Field name for errors.
	 * @param int    $max   Max serialized bytes.
	 * @return string|null|WP_Error Canonical JSON string, null when empty.
	 */
	public static function normalize_json_value( $value, $field = 'ground_truth', $max = self::MAX_JSON ) {
		if ( null === $value || '' === $value ) {
			return null;
		}
		if ( is_string( $value ) ) {
			$decoded = json_decode( $value, true );
			if ( JSON_ERROR_NONE !== json_last_error() ) {
				return self::err( 'azin_invalid_input', 'ساختار JSON فیلد ' . $field . ' نامعتبر است.', 400, array( 'field' => $field ) );
			}
			$array = $decoded;
		} elseif ( is_array( $value ) ) {
			$array = $value;
		} else {
			return self::err( 'azin_invalid_input', 'فیلد ' . $field . ' باید شیء JSON باشد.', 400, array( 'field' => $field ) );
		}
		if ( ! is_array( $array ) ) {
			return self::err( 'azin_invalid_input', 'فیلد ' . $field . ' باید شیء یا آرایهٔ JSON باشد.', 400, array( 'field' => $field ) );
		}
		$encoded = wp_json_encode( $array );
		if ( ! is_string( $encoded ) ) {
			return self::err( 'azin_invalid_input', 'ذخیرهٔ فیلد ' . $field . ' ممکن نشد.', 400, array( 'field' => $field ) );
		}
		if ( strlen( $encoded ) > $max ) {
			return self::err( 'azin_invalid_input', 'حجم فیلد ' . $field . ' بیش از حد مجاز است.', 400, array( 'field' => $field ) );
		}
		return $encoded;
	}

	/**
	 * Validate a ground-truth / classification update payload.
	 *
	 * @param array<string, mixed> $params Raw params.
	 * @return array<string, mixed>|WP_Error
	 */
	public static function validate_ground_truth_input( $params ) {
		if ( ! is_array( $params ) ) {
			$params = array();
		}
		$update = array();

		if ( array_key_exists( 'ground_truth', $params ) || array_key_exists( 'ground_truth_json', $params ) ) {
			$raw = array_key_exists( 'ground_truth', $params ) ? $params['ground_truth'] : $params['ground_truth_json'];
			$json = self::normalize_json_value( $raw, 'ground_truth' );
			if ( is_wp_error( $json ) ) {
				return $json;
			}
			$update['ground_truth_json'] = $json;
		}

		if ( array_key_exists( 'category', $params ) ) {
			if ( ! is_scalar( $params['category'] ) ) {
				return self::err( 'azin_invalid_input', 'دستهٔ نمونه نامعتبر است.', 400, array( 'field' => 'category' ) );
			}
			$category = strtolower( trim( (string) $params['category'] ) );
			if ( ! in_array( $category, self::CATEGORIES, true ) ) {
				return self::err( 'azin_invalid_input', 'دستهٔ نمونه مجاز نیست.', 400, array( 'field' => 'category' ) );
			}
			$update['category'] = $category;
		}

		if ( array_key_exists( 'split', $params ) ) {
			if ( ! is_scalar( $params['split'] ) ) {
				return self::err( 'azin_invalid_input', 'تقسیم نمونه نامعتبر است.', 400, array( 'field' => 'split' ) );
			}
			$split = strtolower( trim( (string) $params['split'] ) );
			if ( ! in_array( $split, self::SPLITS, true ) ) {
				return self::err( 'azin_invalid_input', 'تقسیم نمونه باید یکی از unassigned/train/validation/test باشد.', 400, array( 'field' => 'split' ) );
			}
			$update['split'] = $split;
		}

		if ( array_key_exists( 'ground_truth_status', $params ) || array_key_exists( 'status', $params ) ) {
			$raw = array_key_exists( 'ground_truth_status', $params ) ? $params['ground_truth_status'] : $params['status'];
			if ( ! is_scalar( $raw ) ) {
				return self::err( 'azin_invalid_input', 'وضعیت Ground Truth نامعتبر است.', 400, array( 'field' => 'ground_truth_status' ) );
			}
			$status = strtolower( trim( (string) $raw ) );
			if ( ! in_array( $status, self::GT_STATUS, true ) ) {
				return self::err( 'azin_invalid_input', 'وضعیت Ground Truth باید pending/reviewed/approved باشد.', 400, array( 'field' => 'ground_truth_status' ) );
			}
			$update['ground_truth_status'] = $status;
		}

		foreach ( array( 'error_cause' => 190, 'model_version' => 100, 'license' => 190 ) as $key => $max ) {
			if ( ! array_key_exists( $key, $params ) ) {
				continue;
			}
			if ( null !== $params[ $key ] && ! is_scalar( $params[ $key ] ) ) {
				return self::err( 'azin_invalid_input', 'مقدار ' . $key . ' نامعتبر است.', 400, array( 'field' => $key ) );
			}
			$update[ $key ] = Azin_Util::str_cut( sanitize_text_field( trim( (string) $params[ $key ] ) ), $max );
		}

		if ( array_key_exists( 'notes', $params ) ) {
			if ( null !== $params['notes'] && ! is_scalar( $params['notes'] ) ) {
				return self::err( 'azin_invalid_input', 'یادداشت نامعتبر است.', 400, array( 'field' => 'notes' ) );
			}
			$notes = trim( sanitize_textarea_field( (string) $params['notes'] ) );
			if ( Azin_Util::str_len( $notes ) > self::MAX_NOTES ) {
				return self::err( 'azin_invalid_input', 'یادداشت بیش از حد مجاز است.', 400, array( 'field' => 'notes' ) );
			}
			$update['notes'] = '' === $notes ? null : $notes;
		}

		if ( empty( $update ) ) {
			return self::err( 'azin_invalid_input', 'هیچ فیلد قابل‌به‌روزرسانی ارسال نشده است.', 400 );
		}
		return $update;
	}

	/**
	 * Cross-field invariants for ground truth, review status and split.
	 *
	 * A missing/cleared ground truth can never remain "reviewed"/"approved"
	 * and can never be assigned to train/validation/test. Editing ground truth
	 * resets a previous review unless the request explicitly supplies the new
	 * review status in the same write. Changing ground truth on a sample that
	 * was already split also returns it to `unassigned` unless the caller
	 * explicitly re-certifies it for the same split.
	 *
	 * @param object               $row    Existing sample row.
	 * @param array<string, mixed> $update Validated update payload.
	 * @return array<string, mixed>|WP_Error Update with invariant fields added/reset.
	 */
	public static function enforce_ground_truth_invariants( $row, $update ) {
		if ( ! is_array( $update ) ) {
			$update = array();
		}
		$gt_explicit     = array_key_exists( 'ground_truth_json', $update );
		$status_explicit = array_key_exists( 'ground_truth_status', $update );
		$split_explicit  = array_key_exists( 'split', $update );
		if ( ! $gt_explicit && ! $status_explicit && ! $split_explicit ) {
			// Unrelated metadata (category/notes/license/...) is not blocked by
			// legacy rows that predate these invariants.
			return $update;
		}

		$old_gt  = isset( $row->ground_truth_json ) ? (string) $row->ground_truth_json : '';
		$new_gt  = $gt_explicit ? ( isset( $update['ground_truth_json'] ) ? $update['ground_truth_json'] : null ) : $old_gt;
		$has_gt  = is_string( $new_gt ) && '' !== trim( $new_gt ) && 'null' !== trim( $new_gt );
		$changed = $gt_explicit && (string) $new_gt !== $old_gt;

		$effective_status = $status_explicit
			? (string) $update['ground_truth_status']
			: ( isset( $row->ground_truth_status ) ? (string) $row->ground_truth_status : 'pending' );
		$effective_split  = $split_explicit
			? (string) $update['split']
			: ( isset( $row->split ) ? (string) $row->split : 'unassigned' );

		// A changed/cleared ground truth invalidates any previous review unless
		// the caller explicitly supplies the replacement review state.
		if ( $gt_explicit && $changed && ! $status_explicit ) {
			$update['ground_truth_status'] = 'pending';
			$effective_status              = 'pending';
			if ( ! $split_explicit && 'unassigned' !== $effective_split ) {
				$update['split'] = 'unassigned';
				$effective_split = 'unassigned';
			}
		}

		if ( ! $has_gt ) {
			if ( $status_explicit && 'pending' !== $effective_status ) {
				return self::err(
					'azin_lab_ground_truth_required',
					'بدون Ground Truth نمی‌توان وضعیت بازبینی یا تأیید ثبت کرد.',
					409,
					array( 'field' => 'ground_truth_status' )
				);
			}
			if ( $split_explicit && 'unassigned' !== $effective_split ) {
				return self::err(
					'azin_lab_ground_truth_required',
					'بدون Ground Truth نمی‌توان نمونه را به train/validation/test تقسیم کرد.',
					409,
					array( 'field' => 'split' )
				);
			}
			if ( 'pending' !== $effective_status ) {
				$update['ground_truth_status'] = 'pending';
			}
			if ( 'unassigned' !== $effective_split ) {
				$update['split'] = 'unassigned';
			}
			return $update;
		}

		if ( 'unassigned' !== $effective_split && ! in_array( $effective_status, array( 'reviewed', 'approved' ), true ) ) {
			return self::err(
				'azin_lab_ground_truth_review_required',
				'برای تقسیم train/validation/test، Ground Truth باید بازبینی یا تأیید شده باشد.',
				409,
				array( 'field' => 'split' )
			);
		}
		return $update;
	}

	/**
	 * Leakage guard: a split is only allowed when no other sample from the same
	 * source group is already in a different split.
	 *
	 * @param string               $requested   Requested split.
	 * @param array<int, string>   $group_splits Existing split by sample id (same source group).
	 * @param int                  $sample_id   Current sample id.
	 * @return string|WP_Error Final split.
	 */
	public static function guard_split( $requested, $group_splits, $sample_id ) {
		if ( ! in_array( $requested, self::SPLITS, true ) ) {
			return self::err( 'azin_invalid_input', 'تقسیم نمونه نامعتبر است.', 400, array( 'field' => 'split' ) );
		}
		if ( 'unassigned' === $requested ) {
			return $requested;
		}
		$others = array();
		foreach ( (array) $group_splits as $id => $split ) {
			if ( (int) $id === (int) $sample_id ) {
				continue;
			}
			if ( ! in_array( $split, self::SPLITS, true ) || 'unassigned' === $split ) {
				continue;
			}
			if ( $split !== $requested ) {
				$others[] = $id . ':' . $split;
			}
		}
		if ( ! empty( $others ) ) {
			return self::err(
				'azin_lab_split_leak',
				'این نمونه با نمونه‌های دیگری از همان منبع مشترک است که در تقسیم دیگری قرار دارند؛ برای جلوگیری از نشت داده، تقسیم یکسان الزامی است.',
				409,
				array( 'conflicts' => $others )
			);
		}
		return $requested;
	}

	/**
	 * Validate a benchmark run payload (metrics 0..1 when present).
	 *
	 * @param array<string, mixed> $params Raw params.
	 * @return array<string, mixed>|WP_Error
	 */
	public static function validate_run_input( $params ) {
		if ( ! is_array( $params ) ) {
			$params = array();
		}
		$engine_raw = array_key_exists( 'engine', $params ) ? $params['engine'] : '';
		if ( ! is_scalar( $engine_raw ) || '' === trim( (string) $engine_raw ) ) {
			return self::err( 'azin_invalid_input', 'نام موتور ارزیابی الزامی است.', 400, array( 'field' => 'engine' ) );
		}
		$engine = Azin_Util::str_cut( sanitize_text_field( trim( (string) $engine_raw ) ), 60 );
		$engine_version = '';
		if ( array_key_exists( 'engine_version', $params ) && is_scalar( $params['engine_version'] ) ) {
			$engine_version = Azin_Util::str_cut( sanitize_text_field( trim( (string) $params['engine_version'] ) ), 60 );
		}

		$metrics = array();
		foreach ( self::METRIC_KEYS as $key ) {
			if ( ! array_key_exists( $key, $params ) || null === $params[ $key ] || '' === $params[ $key ] ) {
				continue;
			}
			if ( ! is_numeric( $params[ $key ] ) ) {
				return self::err( 'azin_invalid_input', 'مقدار ' . $key . ' باید عدد باشد.', 400, array( 'field' => $key ) );
			}
			$value = (float) $params[ $key ];
			if ( ! is_finite( $value ) || $value < 0 || $value > 1 ) {
				return self::err( 'azin_invalid_input', 'مقدار ' . $key . ' باید بین ۰ و ۱ باشد.', 400, array( 'field' => $key ) );
			}
			$metrics[ $key ] = round( $value, 4 );
		}

		$int_fields = array( 'latency_ms', 'memory_mb', 'critical_errors' );
		$out = array(
			'engine'         => $engine,
			'engine_version' => $engine_version,
			'metrics_json'   => empty( $metrics ) ? null : wp_json_encode( $metrics ),
			'latency_ms'     => null,
			'memory_mb'      => null,
			'critical_errors' => null,
			'cost'           => null,
			'evidence'       => null,
		);
		foreach ( $int_fields as $key ) {
			if ( array_key_exists( $key, $params ) && null !== $params[ $key ] && '' !== $params[ $key ] ) {
				if ( ! is_numeric( $params[ $key ] ) || (float) $params[ $key ] < 0 ) {
					return self::err( 'azin_invalid_input', 'مقدار ' . $key . ' باید عدد نامنفی باشد.', 400, array( 'field' => $key ) );
				}
				$out[ $key ] = (int) round( (float) $params[ $key ] );
			}
		}
		if ( array_key_exists( 'cost', $params ) && null !== $params['cost'] && '' !== $params['cost'] ) {
			if ( ! is_numeric( $params['cost'] ) || (float) $params['cost'] < 0 ) {
				return self::err( 'azin_invalid_input', 'مقدار هزینه باید عدد نامنفی باشد.', 400, array( 'field' => 'cost' ) );
			}
			$out['cost'] = number_format( (float) $params['cost'], 6, '.', '' );
		}
		if ( array_key_exists( 'evidence', $params ) && null !== $params['evidence'] && '' !== $params['evidence'] ) {
			if ( ! is_scalar( $params['evidence'] ) ) {
				return self::err( 'azin_invalid_input', 'مقدار شواهد نامعتبر است.', 400, array( 'field' => 'evidence' ) );
			}
			$out['evidence'] = Azin_Util::str_cut( trim( sanitize_textarea_field( (string) $params['evidence'] ) ), self::MAX_TEXT );
		}
		$out['metrics'] = $metrics;
		return $out;
	}

	/**
	 * Shape a sample row for API output.
	 *
	 * @param object $row    Sample row.
	 * @param bool   $detail Include JSON payloads.
	 * @param array  $runs   Optional runs for detail.
	 * @return array<string, mixed>
	 */
	public static function sample_to_array( $row, $detail = true, $runs = array() ) {
		$id = isset( $row->id ) ? (int) $row->id : 0;
		$data = array(
			'id'                  => $id,
			'report_id'           => isset( $row->report_id ) ? (int) $row->report_id : 0,
			'user_id'             => isset( $row->user_id ) ? (int) $row->user_id : 0,
			'has_image'           => ! empty( $row->image_path ),
			'image_mime'          => isset( $row->image_mime ) ? (string) $row->image_mime : '',
			'category'            => isset( $row->category ) ? (string) $row->category : 'other',
			'split'               => isset( $row->split ) ? (string) $row->split : 'unassigned',
			'ground_truth_status' => isset( $row->ground_truth_status ) ? (string) $row->ground_truth_status : 'pending',
			'source_group'        => isset( $row->source_group ) ? (string) $row->source_group : '',
			'error_cause'         => isset( $row->error_cause ) ? (string) $row->error_cause : '',
			'model_version'       => isset( $row->model_version ) ? (string) $row->model_version : '',
			'license'             => isset( $row->license ) ? (string) $row->license : '',
			'consent_to_dataset'  => ! empty( $row->consent_to_dataset ),
			'created_at'          => isset( $row->created_at ) ? Azin_Util::iso_from_mysql( $row->created_at ) : '',
			'updated_at'          => isset( $row->updated_at ) ? Azin_Util::iso_from_mysql( $row->updated_at ) : '',
		);
		if ( $detail ) {
			$data['ground_truth'] = Azin_Reports::decode_json( isset( $row->ground_truth_json ) ? $row->ground_truth_json : null );
			$data['ocr_output']   = Azin_Reports::decode_json( isset( $row->ocr_output_json ) ? $row->ocr_output_json : null );
			$data['notes']        = isset( $row->notes ) ? (string) $row->notes : '';
			$data['runs']         = $runs;
		}
		return $data;
	}

	/**
	 * Shape a run row.
	 *
	 * @param object $row Run row.
	 * @return array<string, mixed>
	 */
	public static function run_to_array( $row ) {
		return array(
			'id'              => isset( $row->id ) ? (int) $row->id : 0,
			'sample_id'       => isset( $row->sample_id ) ? (int) $row->sample_id : 0,
			'engine'          => isset( $row->engine ) ? (string) $row->engine : '',
			'engine_version'  => isset( $row->engine_version ) ? (string) $row->engine_version : '',
			'metrics'         => Azin_Reports::decode_json( isset( $row->metrics_json ) ? $row->metrics_json : null ),
			'latency_ms'      => isset( $row->latency_ms ) && null !== $row->latency_ms ? (int) $row->latency_ms : null,
			'memory_mb'       => isset( $row->memory_mb ) && null !== $row->memory_mb ? (int) $row->memory_mb : null,
			'cost'            => isset( $row->cost ) && null !== $row->cost ? (string) $row->cost : null,
			'critical_errors' => isset( $row->critical_errors ) && null !== $row->critical_errors ? (int) $row->critical_errors : null,
			'evidence'        => isset( $row->evidence ) ? (string) $row->evidence : '',
			'created_by'      => isset( $row->created_by ) ? (int) $row->created_by : 0,
			'created_at'      => isset( $row->created_at ) ? Azin_Util::iso_from_mysql( $row->created_at ) : '',
		);
	}

	/* =====================================================================
	 * Data access
	 * ================================================================== */

	/**
	 * Fetch one sample row.
	 *
	 * @param int $id Sample id.
	 * @return object|null
	 */
	public static function get_sample( $id ) {
		global $wpdb;
		$id = (int) $id;
		if ( $id <= 0 ) {
			return null;
		}
		$table = self::table();
		// phpcs:ignore WordPress.DB.PreparedSQL.InterpolatedNotPrepared
		return $wpdb->get_row( $wpdb->prepare( "SELECT * FROM {$table} WHERE id = %d", $id ) );
	}

	/**
	 * Sample imported from a report, if any.
	 *
	 * @param int $report_id Report id.
	 * @return object|null
	 */
	public static function sample_by_report( $report_id ) {
		global $wpdb;
		$report_id = (int) $report_id;
		if ( $report_id <= 0 ) {
			return null;
		}
		$table = self::table();
		// phpcs:ignore WordPress.DB.PreparedSQL.InterpolatedNotPrepared
		return $wpdb->get_row( $wpdb->prepare( "SELECT * FROM {$table} WHERE report_id = %d", $report_id ) );
	}

	/**
	 * Runs for a sample, newest first.
	 *
	 * @param int $sample_id Sample id.
	 * @return array<int, object>
	 */
	public static function get_runs( $sample_id ) {
		global $wpdb;
		$table = self::runs_table();
		// phpcs:ignore WordPress.DB.PreparedSQL.InterpolatedNotPrepared
		$rows = $wpdb->get_results( $wpdb->prepare( "SELECT * FROM {$table} WHERE sample_id = %d ORDER BY id DESC", (int) $sample_id ) );
		return is_array( $rows ) ? $rows : array();
	}

	/**
	 * Sample ids in the same source group.
	 *
	 * @param string $group Source group.
	 * @return array<int, object>
	 */
	public static function group_rows( $group ) {
		global $wpdb;
		$table = self::table();
		// phpcs:ignore WordPress.DB.PreparedSQL.InterpolatedNotPrepared
		$rows = $wpdb->get_results( $wpdb->prepare( "SELECT id, split FROM {$table} WHERE source_group = %s", (string) $group ) );
		return is_array( $rows ) ? $rows : array();
	}

	/**
	 * Import a consented, resolved report as a lab sample (idempotent).
	 *
	 * @param object $report Report row.
	 * @param int    $actor  Acting admin id.
	 * @return array<string, mixed>|WP_Error
	 */
	public static function create_from_report( $report, $actor = 0 ) {
		global $wpdb;
		if ( ! is_object( $report ) || empty( $report->id ) ) {
			return self::err( 'azin_report_not_found', 'گزارش مورد نظر یافت نشد.', 404 );
		}
		$gate = Azin_Reports::transfer_gate( $report );
		if ( is_wp_error( $gate ) ) {
			return $gate;
		}
		$existing = self::sample_by_report( (int) $report->id );
		if ( $existing ) {
			return self::sample_to_array( $existing, true, array_map( array( __CLASS__, 'run_to_array' ), self::get_runs( (int) $existing->id ) ) );
		}

		$sha = isset( $report->image_sha256 ) ? strtolower( (string) $report->image_sha256 ) : '';
		$source_group = ( 64 === strlen( $sha ) && ctype_xdigit( $sha ) ) ? $sha : 'report:' . (int) $report->id;
		$now = Azin_Util::now_mysql();
		$data = array(
			'report_id'           => (int) $report->id,
			'user_id'             => isset( $report->user_id ) ? (int) $report->user_id : 0,
			'image_path'          => isset( $report->image_path ) ? (string) $report->image_path : '',
			'image_mime'          => isset( $report->image_mime ) ? (string) $report->image_mime : '',
			'image_sha256'        => $sha,
			'source_group'        => $source_group,
			'category'            => in_array( (string) $report->error_type, array( 'ocr_wrong' ), true ) ? 'invoice' : 'other',
			'split'               => 'unassigned',
			'ocr_output_json'     => isset( $report->ocr_output_json ) ? $report->ocr_output_json : null,
			'ground_truth_json'   => null,
			'ground_truth_status' => 'pending',
			'error_cause'         => isset( $report->cause ) && null !== $report->cause ? (string) $report->cause : '',
			'model_version'       => '',
			'license'             => 'user-consent:report#' . (int) $report->id,
			'consent_to_dataset'  => 1,
			'notes'               => null,
			'created_by'          => (int) $actor,
			'created_at'          => $now,
			'updated_at'          => $now,
		);
		$ok = $wpdb->insert( self::table(), $data );
		if ( ! $ok ) {
			return self::err( 'azin_server_error', 'ثبت نمونهٔ آزمایشگاه ناموفق بود.', 500 );
		}
		$row = self::get_sample( (int) $wpdb->insert_id );
		if ( ! $row ) {
			return self::err( 'azin_server_error', 'خواندن نمونهٔ آزمایشگاه ناموفق بود.', 500 );
		}
		return self::sample_to_array( $row, true, array() );
	}

	/**
	 * Update a sample's classification / ground truth / split.
	 *
	 * @param int                  $id     Sample id.
	 * @param array<string, mixed> $params Raw params.
	 * @param int                  $actor  Acting admin id.
	 * @return object|WP_Error Fresh row.
	 */
	public static function update_sample_ground_truth( $id, $params, $actor = 0 ) {
		global $wpdb;
		$row = self::get_sample( $id );
		if ( ! $row ) {
			return self::err( 'azin_lab_sample_not_found', 'نمونهٔ آزمایشگاه یافت نشد.', 404 );
		}
		$update = self::validate_ground_truth_input( $params );
		if ( is_wp_error( $update ) ) {
			return $update;
		}
		$update = self::enforce_ground_truth_invariants( $row, $update );
		if ( is_wp_error( $update ) ) {
			return $update;
		}
		if ( isset( $update['split'] ) ) {
			$group = isset( $row->source_group ) ? (string) $row->source_group : '';
			$splits = array();
			if ( '' !== $group ) {
				foreach ( self::group_rows( $group ) as $sibling ) {
					$splits[ (int) $sibling->id ] = (string) $sibling->split;
				}
			}
			$guard = self::guard_split( $update['split'], $splits, (int) $id );
			if ( is_wp_error( $guard ) ) {
				return $guard;
			}
		}
		$update['updated_at'] = Azin_Util::now_mysql();
		$formats = array();
		foreach ( array_keys( $update ) as $key ) {
			$formats[] = '%s';
		}
		$result = $wpdb->update( self::table(), $update, array( 'id' => (int) $id ), $formats, array( '%d' ) );
		if ( false === $result ) {
			return self::err( 'azin_server_error', 'به‌روزرسانی نمونه ناموفق بود.', 500 );
		}
		$fresh = self::get_sample( $id );
		return $fresh ? $fresh : self::err( 'azin_server_error', 'خواندن نمونه پس از به‌روزرسانی ناموفق بود.', 500 );
	}

	/**
	 * Record one benchmark run for a sample.
	 *
	 * @param int                  $sample_id Sample id.
	 * @param array<string, mixed> $params    Raw params.
	 * @param int                  $actor     Acting admin id.
	 * @return object|WP_Error Inserted run row.
	 */
	public static function add_run( $sample_id, $params, $actor = 0 ) {
		global $wpdb;
		$sample = self::get_sample( $sample_id );
		if ( ! $sample ) {
			return self::err( 'azin_lab_sample_not_found', 'نمونهٔ آزمایشگاه یافت نشد.', 404 );
		}
		$clean = self::validate_run_input( $params );
		if ( is_wp_error( $clean ) ) {
			return $clean;
		}
		$data = array(
			'sample_id'       => (int) $sample_id,
			'engine'          => $clean['engine'],
			'engine_version'  => $clean['engine_version'],
			'metrics_json'    => $clean['metrics_json'],
			'latency_ms'      => $clean['latency_ms'],
			'memory_mb'       => $clean['memory_mb'],
			'cost'            => $clean['cost'],
			'critical_errors' => $clean['critical_errors'],
			'evidence'        => $clean['evidence'],
			'created_by'      => (int) $actor,
			'created_at'      => Azin_Util::now_mysql(),
		);
		$ok = $wpdb->insert( self::runs_table(), $data );
		if ( ! $ok ) {
			return self::err( 'azin_server_error', 'ثبت نتیجهٔ ارزیابی ناموفق بود.', 500 );
		}
		$run = $wpdb->get_row( $wpdb->prepare( 'SELECT * FROM ' . self::runs_table() . ' WHERE id = %d', (int) $wpdb->insert_id ) );
		return $run ? $run : self::err( 'azin_server_error', 'خواندن نتیجهٔ ارزیابی ناموفق بود.', 500 );
	}

	/**
	 * Filtered sample list.
	 *
	 * @param array<string, mixed> $filters Filters (category, split, gt_status, report_id).
	 * @param int                  $limit   Rows.
	 * @param int                  $offset  Offset.
	 * @return array<int, object>
	 */
	public static function list_samples( $filters = array(), $limit = 50, $offset = 0 ) {
		global $wpdb;
		list( $where, $args ) = self::build_where( $filters );
		$table = self::table();
		$args[] = max( 1, min( 200, (int) $limit ) );
		$args[] = max( 0, (int) $offset );
		// phpcs:ignore WordPress.DB.PreparedSQL.InterpolatedNotPrepared
		$rows = $wpdb->get_results( $wpdb->prepare( "SELECT * FROM {$table}{$where} ORDER BY id DESC LIMIT %d OFFSET %d", $args ) );
		return is_array( $rows ) ? $rows : array();
	}

	/**
	 * Count samples for filters.
	 *
	 * @param array<string, mixed> $filters Filters.
	 * @return int
	 */
	public static function count_samples( $filters = array() ) {
		global $wpdb;
		list( $where, $args ) = self::build_where( $filters );
		$table = self::table();
		// phpcs:ignore WordPress.DB.PreparedSQL.InterpolatedNotPrepared
		return (int) $wpdb->get_var( $wpdb->prepare( "SELECT COUNT(*) FROM {$table}{$where}", $args ) );
	}

	/**
	 * Build WHERE clause from filters.
	 *
	 * @param array<string, mixed> $filters Filters.
	 * @return array{0:string,1:array<int,mixed>}
	 */
	protected static function build_where( $filters ) {
		$where = '';
		$args  = array();
		$parts = array();
		if ( ! empty( $filters['category'] ) && in_array( (string) $filters['category'], self::CATEGORIES, true ) ) {
			$parts[] = 'category = %s';
			$args[]  = (string) $filters['category'];
		}
		if ( ! empty( $filters['split'] ) && in_array( (string) $filters['split'], self::SPLITS, true ) ) {
			$parts[] = 'split = %s';
			$args[]  = (string) $filters['split'];
		}
		if ( ! empty( $filters['gt_status'] ) && in_array( (string) $filters['gt_status'], self::GT_STATUS, true ) ) {
			$parts[] = 'ground_truth_status = %s';
			$args[]  = (string) $filters['gt_status'];
		}
		if ( ! empty( $filters['report_id'] ) ) {
			$parts[] = 'report_id = %d';
			$args[]  = (int) $filters['report_id'];
		}
		if ( ! empty( $parts ) ) {
			$where = ' WHERE ' . implode( ' AND ', $parts );
		}
		return array( $where, $args );
	}

	/* =====================================================================
	 * REST routes (admin only)
	 * ================================================================== */

	/**
	 * Register REST routes. Hooked from Azin_Rest::register_routes().
	 *
	 * @return void
	 */
	public static function register_routes() {
		$ns = AZIN_PROFORMA_REST_NS;
		register_rest_route(
			$ns,
			'/admin/lab/samples',
			array(
				'methods'             => 'GET',
				'callback'            => array( __CLASS__, 'rest_list' ),
				'permission_callback' => array( 'Azin_Rest', 'require_admin' ),
			)
		);
		register_rest_route(
			$ns,
			'/admin/lab/samples/(?P<id>\d+)',
			array(
				'methods'             => 'GET',
				'callback'            => array( __CLASS__, 'rest_get' ),
				'permission_callback' => array( 'Azin_Rest', 'require_admin' ),
			)
		);
		register_rest_route(
			$ns,
			'/admin/lab/samples/(?P<id>\d+)/ground-truth',
			array(
				'methods'             => 'POST',
				'callback'            => array( __CLASS__, 'rest_update_ground_truth' ),
				'permission_callback' => array( 'Azin_Rest', 'require_admin' ),
			)
		);
		register_rest_route(
			$ns,
			'/admin/lab/samples/(?P<id>\d+)/runs',
			array(
				'methods'             => 'POST',
				'callback'            => array( __CLASS__, 'rest_add_run' ),
				'permission_callback' => array( 'Azin_Rest', 'require_admin' ),
			)
		);
	}

	/**
	 * GET /admin/lab/samples.
	 *
	 * @param WP_REST_Request $request Request.
	 * @return WP_REST_Response
	 */
	public static function rest_list( $request ) {
		$query   = $request->get_query_params();
		$filters = array(
			'category'  => isset( $query['category'] ) ? sanitize_key( (string) $query['category'] ) : '',
			'split'     => isset( $query['split'] ) ? sanitize_key( (string) $query['split'] ) : '',
			'gt_status' => isset( $query['gt_status'] ) ? sanitize_key( (string) $query['gt_status'] ) : '',
			'report_id' => isset( $query['report_id'] ) ? (int) $query['report_id'] : 0,
		);
		$page    = max( 1, isset( $query['page'] ) ? (int) $query['page'] : 1 );
		$per     = max( 1, min( 100, isset( $query['per_page'] ) ? (int) $query['per_page'] : 20 ) );
		$total   = self::count_samples( $filters );
		$rows    = self::list_samples( $filters, $per, ( $page - 1 ) * $per );
		return new WP_REST_Response(
			array(
				'samples' => array_map( array( __CLASS__, 'sample_to_array' ), $rows ),
				'total'   => $total,
				'page'    => $page,
				'per_page' => $per,
			),
			200
		);
	}

	/**
	 * GET /admin/lab/samples/{id}.
	 *
	 * @param WP_REST_Request $request Request.
	 * @return WP_REST_Response|WP_Error
	 */
	public static function rest_get( $request ) {
		$row = self::get_sample( (int) $request->get_param( 'id' ) );
		if ( ! $row ) {
			return self::err( 'azin_lab_sample_not_found', 'نمونهٔ آزمایشگاه یافت نشد.', 404 );
		}
		$runs = array_map( array( __CLASS__, 'run_to_array' ), self::get_runs( (int) $row->id ) );
		return new WP_REST_Response( self::sample_to_array( $row, true, $runs ), 200 );
	}

	/**
	 * POST /admin/lab/samples/{id}/ground-truth.
	 *
	 * @param WP_REST_Request $request Request.
	 * @return WP_REST_Response|WP_Error
	 */
	public static function rest_update_ground_truth( $request ) {
		$id     = (int) $request->get_param( 'id' );
		$params = Azin_Reports::request_params( $request );
		$row    = self::update_sample_ground_truth( $id, $params, (int) get_current_user_id() );
		if ( is_wp_error( $row ) ) {
			return $row;
		}
		$runs = array_map( array( __CLASS__, 'run_to_array' ), self::get_runs( (int) $row->id ) );
		return new WP_REST_Response( self::sample_to_array( $row, true, $runs ), 200 );
	}

	/**
	 * POST /admin/lab/samples/{id}/runs.
	 *
	 * @param WP_REST_Request $request Request.
	 * @return WP_REST_Response|WP_Error
	 */
	public static function rest_add_run( $request ) {
		$id     = (int) $request->get_param( 'id' );
		$params = Azin_Reports::request_params( $request );
		$run    = self::add_run( $id, $params, (int) get_current_user_id() );
		if ( is_wp_error( $run ) ) {
			return $run;
		}
		return new WP_REST_Response( self::run_to_array( $run ), 201 );
	}

	/* =====================================================================
	 * Admin-post handlers + admin UI
	 * ================================================================== */

	/**
	 * Register admin-post handlers (called from Azin_Admin::init()).
	 *
	 * @return void
	 */
	public static function init_admin() {
		add_action( 'admin_post_azin_lab_sample_update', array( __CLASS__, 'handle_sample_update' ) );
		add_action( 'admin_post_azin_lab_run_create', array( __CLASS__, 'handle_run_create' ) );
	}

	/**
	 * Admin page URL for the lab section.
	 *
	 * @param array<string, mixed> $args Extra query args.
	 * @return string
	 */
	protected static function page_url( $args = array() ) {
		return add_query_arg( array_merge( array( 'page' => Azin_Admin::PAGE_SLUG ), $args ), admin_url( 'options-general.php' ) ) . '#azin-lab';
	}

	/**
	 * Redirect back with a result code.
	 *
	 * @param array<string, mixed> $args Args.
	 * @param string               $msg  Message key.
	 * @return void
	 */
	protected static function redirect( $args, $msg ) {
		$args['azin_lab_msg'] = $msg;
		wp_safe_redirect( self::page_url( $args ) );
		exit;
	}

	/**
	 * admin-post: save ground truth / split.
	 *
	 * @return void
	 */
	public static function handle_sample_update() {
		if ( ! current_user_can( 'manage_options' ) ) {
			wp_die( 'دسترسی مجاز نیست.' );
		}
		$id = isset( $_POST['sample_id'] ) ? (int) $_POST['sample_id'] : 0;
		check_admin_referer( 'azin_lab_sample_update_' . $id );
		$params = wp_unslash( $_POST );
		$result = self::update_sample_ground_truth( $id, $params, (int) get_current_user_id() );
		if ( is_wp_error( $result ) ) {
			self::redirect( array( 'azin_lab_sample' => $id ), 'err:' . $result->get_error_code() );
		}
		self::redirect( array( 'azin_lab_sample' => $id ), 'sample_updated' );
	}

	/**
	 * admin-post: add benchmark run.
	 *
	 * @return void
	 */
	public static function handle_run_create() {
		if ( ! current_user_can( 'manage_options' ) ) {
			wp_die( 'دسترسی مجاز نیست.' );
		}
		$id = isset( $_POST['sample_id'] ) ? (int) $_POST['sample_id'] : 0;
		check_admin_referer( 'azin_lab_run_create_' . $id );
		$params = wp_unslash( $_POST );
		$result = self::add_run( $id, $params, (int) get_current_user_id() );
		if ( is_wp_error( $result ) ) {
			self::redirect( array( 'azin_lab_sample' => $id ), 'err:' . $result->get_error_code() );
		}
		self::redirect( array( 'azin_lab_sample' => $id ), 'run_added' );
	}

	/**
	 * Render the «آزمایشگاه ارزیابی AI» admin section.
	 *
	 * @return void
	 */
	public static function render_admin_section() {
		$filters = array(
			'category'  => isset( $_GET['azin_lab_category'] ) ? sanitize_key( (string) $_GET['azin_lab_category'] ) : '',
			'split'     => isset( $_GET['azin_lab_split'] ) ? sanitize_key( (string) $_GET['azin_lab_split'] ) : '',
			'gt_status' => isset( $_GET['azin_lab_gt'] ) ? sanitize_key( (string) $_GET['azin_lab_gt'] ) : '',
		);
		$page  = max( 1, isset( $_GET['azin_lab_page'] ) ? (int) $_GET['azin_lab_page'] : 1 );
		$per   = 20;
		$total = self::count_samples( $filters );
		$pages = max( 1, (int) ceil( $total / $per ) );
		$rows  = self::list_samples( $filters, $per, ( $page - 1 ) * $per );
		$selected_id = isset( $_GET['azin_lab_sample'] ) ? (int) $_GET['azin_lab_sample'] : 0;
		$selected    = $selected_id > 0 ? self::get_sample( $selected_id ) : null;
		$runs        = $selected ? self::get_runs( (int) $selected->id ) : array();
		$msg         = isset( $_GET['azin_lab_msg'] ) ? sanitize_text_field( (string) $_GET['azin_lab_msg'] ) : '';

		$category_labels = array(
			'printed'     => 'چاپی',
			'handwritten' => 'دست‌نویس',
			'invoice'     => 'فاکتور/پیش‌فاکتور',
			'catalog'     => 'کاتالوگ',
			'size_table'  => 'جدول سایزبندی',
			'form'        => 'فرم/سند تجاری',
			'other'       => 'سایر',
		);
		$split_labels = array(
			'unassigned' => 'بدون تقسیم',
			'train'      => 'Train',
			'validation' => 'Validation',
			'test'        => 'Test',
		);
		$gt_labels = array(
			'pending'  => 'در انتظار',
			'reviewed' => 'بازبینی‌شده',
			'approved' => 'تأییدشده',
		);
		$metric_fields = array(
			'cer'                => 'CER',
			'wer'                => 'WER',
			'price_accuracy'     => 'دقت قیمت',
			'code_accuracy'      => 'دقت کد کالا',
			'size_accuracy'      => 'دقت سایز',
			'table_accuracy'     => 'دقت جدول',
			'field_accuracy'     => 'دقت فیلدها',
			'confidence'         => 'Confidence',
			'hallucination_rate' => 'نرخ ساختگی',
		);
		?>
		<hr />
		<h2 id="azin-lab">آزمایشگاه ارزیابی AI</h2>
		<p>نمونه‌های وارد‌شده از گزارش‌های دارای رضایت کاربر. هر نمونه Ground Truth، تقسیم (train/validation/test) و نتایج Benchmark موتورها را نگه می‌دارد. نمونه‌های هم‌منبع (هش تصویر یکسان یا گزارش مشترک) اجازهٔ قرار گرفتن در تقسیم‌های متفاوت را ندارند (ضد نشت داده). بارگذاری دستی نمونه و اجرای خودکار مدل‌ها هنوز پیاده‌سازی نشده است؛ اعداد Benchmark فقط با ثبت دستی مدیر ذخیره می‌شوند و هیچ مدلی در اینجا آموزش داده نمی‌شود.</p>

		<?php if ( '' !== $msg ) : ?>
			<?php if ( 0 === strpos( $msg, 'err:' ) ) : ?>
				<div class="notice notice-error"><p>عملیات انجام نشد: <code dir="ltr"><?php echo esc_html( substr( $msg, 4 ) ); ?></code></p></div>
			<?php else : ?>
				<div class="notice notice-success"><p>ذخیره شد.</p></div>
			<?php endif; ?>
		<?php endif; ?>

		<form method="get" action="<?php echo esc_url( admin_url( 'options-general.php' ) . '#azin-lab' ); ?>" style="display:flex;flex-wrap:wrap;gap:8px;align-items:flex-end;margin:12px 0;max-width:1200px">
			<input type="hidden" name="page" value="<?php echo esc_attr( Azin_Admin::PAGE_SLUG ); ?>" />
			<label>دسته
				<select name="azin_lab_category">
					<option value="">همه</option>
					<?php foreach ( $category_labels as $key => $label ) : ?>
						<option value="<?php echo esc_attr( $key ); ?>" <?php selected( $filters['category'], $key ); ?>><?php echo esc_html( $label ); ?></option>
					<?php endforeach; ?>
				</select>
			</label>
			<label>تقسیم
				<select name="azin_lab_split">
					<option value="">همه</option>
					<?php foreach ( $split_labels as $key => $label ) : ?>
						<option value="<?php echo esc_attr( $key ); ?>" <?php selected( $filters['split'], $key ); ?>><?php echo esc_html( $label ); ?></option>
					<?php endforeach; ?>
				</select>
			</label>
			<label>وضعیت Ground Truth
				<select name="azin_lab_gt">
					<option value="">همه</option>
					<?php foreach ( $gt_labels as $key => $label ) : ?>
						<option value="<?php echo esc_attr( $key ); ?>" <?php selected( $filters['gt_status'], $key ); ?>><?php echo esc_html( $label ); ?></option>
					<?php endforeach; ?>
				</select>
			</label>
			<button type="submit" class="button">اعمال فیلتر</button>
			<a class="button" href="<?php echo esc_url( self::page_url() ); ?>">حذف فیلترها</a>
		</form>

		<p class="description">مجموع نمونه‌ها: <strong><?php echo esc_html( number_format_i18n( $total ) ); ?></strong> — صفحه <?php echo esc_html( (string) $page ); ?> از <?php echo esc_html( (string) $pages ); ?></p>

		<?php if ( empty( $rows ) ) : ?>
			<p>هیچ نمونه‌ای با این فیلترها ثبت نشده است. نمونه‌ها از «گزارش‌های کاربران» دارای رضایت و وضعیت حل‌شده منتقل می‌شوند.</p>
		<?php else : ?>
			<table class="widefat striped" style="max-width:1250px">
				<thead>
					<tr>
						<th>#</th>
						<th>گزارش</th>
						<th>دسته</th>
						<th>تقسیم</th>
						<th>Ground Truth</th>
						<th>تصویر</th>
						<th>مدل/نسخه</th>
						<th>زمان ثبت (UTC)</th>
						<th>عملیات</th>
					</tr>
				</thead>
				<tbody>
					<?php foreach ( $rows as $row ) : ?>
						<tr>
							<td><?php echo esc_html( (string) (int) $row->id ); ?></td>
							<td><?php echo (int) $row->report_id > 0 ? '#' . esc_html( (string) (int) $row->report_id ) : '—'; ?></td>
							<td><?php echo esc_html( $category_labels[ (string) $row->category ] ?? (string) $row->category ); ?></td>
							<td><?php echo esc_html( $split_labels[ (string) $row->split ] ?? (string) $row->split ); ?></td>
							<td><?php echo esc_html( $gt_labels[ (string) $row->ground_truth_status ] ?? (string) $row->ground_truth_status ); ?></td>
							<td><?php echo ! empty( $row->image_path ) ? 'بله' : '—'; ?></td>
							<td><?php echo '' !== (string) $row->model_version ? esc_html( (string) $row->model_version ) : '—'; ?></td>
							<td><?php echo esc_html( (string) $row->created_at ); ?></td>
							<td><a class="button button-small" href="<?php echo esc_url( self::page_url( array( 'azin_lab_sample' => (int) $row->id ) ) ); ?>">بازبینی</a></td>
						</tr>
					<?php endforeach; ?>
				</tbody>
			</table>
		<?php endif; ?>

		<?php if ( $selected ) : ?>
			<?php
			$gt_pretty = '';
			if ( ! empty( $selected->ground_truth_json ) ) {
				$decoded_gt = Azin_Reports::decode_json( $selected->ground_truth_json );
				$encoded_gt = wp_json_encode( $decoded_gt, JSON_PRETTY_PRINT | JSON_UNESCAPED_UNICODE | JSON_UNESCAPED_SLASHES );
				$gt_pretty  = false === $encoded_gt ? (string) $selected->ground_truth_json : $encoded_gt;
			}
			$ocr_pretty = '';
			if ( ! empty( $selected->ocr_output_json ) ) {
				$decoded_ocr = Azin_Reports::decode_json( $selected->ocr_output_json );
				$encoded_ocr = wp_json_encode( $decoded_ocr, JSON_PRETTY_PRINT | JSON_UNESCAPED_UNICODE | JSON_UNESCAPED_SLASHES );
				$ocr_pretty  = false === $encoded_ocr ? (string) $selected->ocr_output_json : $encoded_ocr;
			}
			$admin_post = admin_url( 'admin-post.php' );
			?>
			<div class="card" style="max-width:1250px;padding:12px 16px;margin-top:16px">
				<h3>نمونهٔ #<?php echo esc_html( (string) (int) $selected->id ); ?> — گزارش <?php echo (int) $selected->report_id > 0 ? '#' . esc_html( (string) (int) $selected->report_id ) : '—'; ?></h3>
				<p class="description">
					گروه منبع: <code dir="ltr"><?php echo esc_html( (string) $selected->source_group ); ?></code>
					&nbsp;|&nbsp; مجوز: <code dir="ltr"><?php echo esc_html( (string) $selected->license ); ?></code>
					&nbsp;|&nbsp; رضایت کاربر: <?php echo ! empty( $selected->consent_to_dataset ) ? 'بله' : 'خیر'; ?>
				</p>

				<?php if ( (int) $selected->report_id > 0 ) : ?>
					<p><a class="button" href="<?php echo esc_url( wp_nonce_url( admin_url( 'admin-post.php?action=azin_report_image&report_id=' . (int) $selected->report_id ), 'azin_report_image_' . (int) $selected->report_id ) ); ?>" target="_blank" rel="noopener">مشاهدهٔ تصویر اصلی گزارش</a></p>
				<?php endif; ?>

				<h4>خروجی اشتباه سیستم (OCR/AI)</h4>
				<textarea readonly rows="5" class="large-text code" dir="ltr"><?php echo esc_textarea( $ocr_pretty ); ?></textarea>

				<h4>ویرایش Ground Truth و تقسیم</h4>
				<form method="post" action="<?php echo esc_url( $admin_post ); ?>">
					<input type="hidden" name="action" value="azin_lab_sample_update" />
					<input type="hidden" name="sample_id" value="<?php echo esc_attr( (string) (int) $selected->id ); ?>" />
					<?php wp_nonce_field( 'azin_lab_sample_update_' . (int) $selected->id ); ?>
					<table class="form-table" role="presentation">
						<tr>
							<th scope="row"><label for="azin-lab-gt">Ground Truth (JSON)</label></th>
							<td><textarea id="azin-lab-gt" name="ground_truth" rows="6" class="large-text code" dir="ltr" placeholder='{"rows": [], "text": "..."}'><?php echo esc_textarea( $gt_pretty ); ?></textarea></td>
						</tr>
						<tr>
							<th scope="row">دسته</th>
							<td>
								<select name="category">
									<?php foreach ( $category_labels as $key => $label ) : ?>
										<option value="<?php echo esc_attr( $key ); ?>" <?php selected( (string) $selected->category, $key ); ?>><?php echo esc_html( $label ); ?></option>
									<?php endforeach; ?>
								</select>
							</td>
						</tr>
						<tr>
							<th scope="row">تقسیم</th>
							<td>
								<select name="split">
									<?php foreach ( $split_labels as $key => $label ) : ?>
										<option value="<?php echo esc_attr( $key ); ?>" <?php selected( (string) $selected->split, $key ); ?>><?php echo esc_html( $label ); ?></option>
									<?php endforeach; ?>
								</select>
								<p class="description">نمونه‌های هم‌منبع باید در یک تقسیم باشند؛ در غیر این صورت ذخیره رد می‌شود.</p>
							</td>
						</tr>
						<tr>
							<th scope="row">وضعیت Ground Truth</th>
							<td>
								<select name="ground_truth_status">
									<?php foreach ( $gt_labels as $key => $label ) : ?>
										<option value="<?php echo esc_attr( $key ); ?>" <?php selected( (string) $selected->ground_truth_status, $key ); ?>><?php echo esc_html( $label ); ?></option>
									<?php endforeach; ?>
								</select>
							</td>
						</tr>
						<tr>
							<th scope="row">علت خطا</th>
							<td><input type="text" name="error_cause" value="<?php echo esc_attr( (string) $selected->error_cause ); ?>" class="regular-text" maxlength="190" /></td>
						</tr>
						<tr>
							<th scope="row">نسخه مدل/موتور</th>
							<td><input type="text" name="model_version" value="<?php echo esc_attr( (string) $selected->model_version ); ?>" class="regular-text" maxlength="100" dir="ltr" /></td>
						</tr>
						<tr>
							<th scope="row">مجوز</th>
							<td><input type="text" name="license" value="<?php echo esc_attr( (string) $selected->license ); ?>" class="regular-text" maxlength="190" dir="ltr" /></td>
						</tr>
						<tr>
							<th scope="row">یادداشت</th>
							<td><textarea name="notes" rows="2" class="large-text" maxlength="<?php echo esc_attr( (string) self::MAX_NOTES ); ?>"><?php echo esc_textarea( (string) $selected->notes ); ?></textarea></td>
						</tr>
					</table>
					<p><button type="submit" class="button button-primary">ذخیرهٔ Ground Truth</button></p>
				</form>

				<h4>ثبت نتیجهٔ ارزیابی (Benchmark)</h4>
				<form method="post" action="<?php echo esc_url( $admin_post ); ?>">
					<input type="hidden" name="action" value="azin_lab_run_create" />
					<input type="hidden" name="sample_id" value="<?php echo esc_attr( (string) (int) $selected->id ); ?>" />
					<?php wp_nonce_field( 'azin_lab_run_create_' . (int) $selected->id ); ?>
					<div style="display:grid;grid-template-columns:repeat(auto-fill,minmax(170px,1fr));gap:8px;max-width:1100px">
						<label>موتور* <input type="text" name="engine" required dir="ltr" placeholder="tesseract / rapidocr / ..." /></label>
						<label>نسخهٔ موتور <input type="text" name="engine_version" dir="ltr" /></label>
						<?php foreach ( $metric_fields as $key => $label ) : ?>
							<label><?php echo esc_html( $label ); ?> (۰..۱) <input type="number" step="0.0001" min="0" max="1" name="<?php echo esc_attr( $key ); ?>" dir="ltr" /></label>
						<?php endforeach; ?>
						<label>زمان (ms) <input type="number" min="0" name="latency_ms" dir="ltr" /></label>
						<label>حافظه (MB) <input type="number" min="0" name="memory_mb" dir="ltr" /></label>
						<label>هزینه <input type="number" step="0.000001" min="0" name="cost" dir="ltr" /></label>
						<label>خطای بحرانی <input type="number" min="0" name="critical_errors" dir="ltr" /></label>
					</div>
					<p><label>شواهد / توضیح<br /><textarea name="evidence" rows="2" class="large-text" maxlength="<?php echo esc_attr( (string) self::MAX_TEXT ); ?>"></textarea></label></p>
					<p><button type="submit" class="button">ثبت نتیجه</button></p>
				</form>

				<h4>تاریخچهٔ Benchmark این نمونه</h4>
				<?php if ( empty( $runs ) ) : ?>
					<p>هنوز نتیجه‌ای برای این نمونه ثبت نشده است.</p>
				<?php else : ?>
					<table class="widefat striped">
						<thead>
							<tr>
								<th>#</th>
								<th>موتور</th>
								<th>نسخه</th>
								<th>معیارها</th>
								<th>زمان (ms)</th>
								<th>حافظه (MB)</th>
								<th>هزینه</th>
								<th>خطای بحرانی</th>
								<th>شواهد</th>
								<th>زمان ثبت (UTC)</th>
							</tr>
						</thead>
						<tbody>
							<?php foreach ( $runs as $run ) : ?>
								<?php $metrics = Azin_Reports::decode_json( $run->metrics_json ); ?>
								<tr>
									<td><?php echo esc_html( (string) (int) $run->id ); ?></td>
									<td><code dir="ltr"><?php echo esc_html( (string) $run->engine ); ?></code></td>
									<td><code dir="ltr"><?php echo esc_html( (string) $run->engine_version ); ?></code></td>
									<td>
										<?php
										if ( is_array( $metrics ) && ! empty( $metrics ) ) {
											$pairs = array();
											foreach ( $metrics as $mkey => $mval ) {
												$pairs[] = $mkey . '=' . $mval;
											}
											echo esc_html( implode( ', ', $pairs ) );
										} else {
											echo '—';
										}
										?>
									</td>
									<td><?php echo null !== $run->latency_ms ? esc_html( (string) (int) $run->latency_ms ) : '—'; ?></td>
									<td><?php echo null !== $run->memory_mb ? esc_html( (string) (int) $run->memory_mb ) : '—'; ?></td>
									<td><?php echo null !== $run->cost ? esc_html( (string) $run->cost ) : '—'; ?></td>
									<td><?php echo null !== $run->critical_errors ? esc_html( (string) (int) $run->critical_errors ) : '—'; ?></td>
									<td><?php echo '' !== (string) $run->evidence ? esc_html( Azin_Util::str_cut( (string) $run->evidence, 80 ) ) : '—'; ?></td>
									<td><?php echo esc_html( (string) $run->created_at ); ?></td>
								</tr>
							<?php endforeach; ?>
						</tbody>
					</table>
				<?php endif; ?>
			</div>
		<?php endif; ?>
		<?php
	}
}
