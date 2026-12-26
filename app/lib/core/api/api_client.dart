import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:http/http.dart' as http;
import 'package:http_parser/http_parser.dart';

/// Production API base. Override with `--dart-define=AZIN_API_BASE=...`.
const String kDefaultApiBase = String.fromEnvironment(
  'AZIN_API_BASE',
  defaultValue: 'https://mohsenfathiai.ir/wp-json/azin/v1',
);

class ApiException implements Exception {
  ApiException(
    this.code,
    this.message, {
    this.statusCode = 0,
    this.data = const {},
    this.retryAfter,
  });

  final String code;
  final String message;
  final int statusCode;
  final Map<String, dynamic> data;
  final Duration? retryAfter;

  bool get isNetwork => statusCode == 0 || code == 'network';
  bool get isUnauthorized => statusCode == 401;
  bool get isRateLimited => statusCode == 429;
  bool get needsReview => code == 'azin_needs_review';

  @override
  String toString() => 'ApiException($statusCode, $code): $message';
}

/// Thin HTTP layer over the WordPress `azin/v1` REST namespace.
///
/// Tests override the low-level methods through [FakeAzinApi] or use
/// `MockClient`; widgets never touch HTTP directly.
class AzinApi {
  AzinApi({
    String? baseUrl,
    http.Client? client,
    this.defaultTimeout = const Duration(seconds: 25),
  }) : baseUrl = _trimSlash(baseUrl ?? kDefaultApiBase),
       _client = client ?? http.Client();

  final String baseUrl;
  final http.Client _client;
  final Duration defaultTimeout;

  static String _trimSlash(String value) =>
      value.endsWith('/') ? value.substring(0, value.length - 1) : value;

  Uri _uri(String path, [Map<String, String>? query]) {
    final cleanPath = path.startsWith('/') ? path.substring(1) : path;
    final uri = Uri.parse('$baseUrl/$cleanPath');
    if (query == null || query.isEmpty) return uri;
    return uri.replace(queryParameters: {...uri.queryParameters, ...query});
  }

  Map<String, String> _headers(String? token, {bool json = true}) => {
    'Accept': 'application/json',
    if (json) 'Content-Type': 'application/json; charset=utf-8',
    if (token != null && token.isNotEmpty) 'Authorization': 'Bearer $token',
  };

  Future<Map<String, dynamic>> get(
    String path, {
    String? token,
    Map<String, String>? query,
    Duration? timeout,
  }) async {
    return _guard(() async {
      final response = await _client
          .get(_uri(path, query), headers: _headers(token, json: false))
          .timeout(timeout ?? defaultTimeout);
      return _decode(response);
    });
  }

  Future<Map<String, dynamic>> post(
    String path, {
    Object? body,
    String? token,
    Duration? timeout,
    Map<String, String>? headers,
  }) async {
    return _guard(() async {
      final response = await _client
          .post(
            _uri(path),
            headers: {..._headers(token), ...?headers},
            body: jsonEncode(body ?? const <String, dynamic>{}),
          )
          .timeout(timeout ?? defaultTimeout);
      return _decode(response);
    });
  }

  Future<Map<String, dynamic>> put(
    String path, {
    Object? body,
    String? token,
    Duration? timeout,
  }) async {
    return _guard(() async {
      final response = await _client
          .put(
            _uri(path),
            headers: _headers(token),
            body: jsonEncode(body ?? const <String, dynamic>{}),
          )
          .timeout(timeout ?? defaultTimeout);
      return _decode(response);
    });
  }

  Future<Map<String, dynamic>> patch(
    String path, {
    Object? body,
    String? token,
    Duration? timeout,
  }) async {
    return _guard(() async {
      final response = await _client
          .patch(
            _uri(path),
            headers: _headers(token),
            body: jsonEncode(body ?? const <String, dynamic>{}),
          )
          .timeout(timeout ?? defaultTimeout);
      return _decode(response);
    });
  }

  Future<Map<String, dynamic>> delete(
    String path, {
    String? token,
    Object? body,
    Duration? timeout,
  }) async {
    return _guard(() async {
      final request = http.Request('DELETE', _uri(path))
        ..headers.addAll(_headers(token));
      if (body != null) request.body = jsonEncode(body);
      final streamed = await _client
          .send(request)
          .timeout(timeout ?? defaultTimeout);
      final response = await http.Response.fromStream(streamed);
      return _decode(response);
    });
  }

  Future<Map<String, dynamic>> postBytes(
    String path, {
    required List<int> bytes,
    required String filename,
    String field = 'file',
    String? token,
    Duration? timeout,
  }) async {
    return _guard(() async {
      final request = http.MultipartRequest('POST', _uri(path))
        ..headers.addAll(_headers(token, json: false))
        ..files.add(
          http.MultipartFile.fromBytes(
            field,
            bytes,
            filename: filename,
            contentType: MediaType('application', 'pdf'),
          ),
        );
      final streamed = await _client
          .send(request)
          .timeout(timeout ?? const Duration(seconds: 90));
      final response = await http.Response.fromStream(streamed);
      return _decode(response);
    });
  }

  /// Multipart POST with text fields and an optional binary file.
  ///
  /// Used by the user report center (`POST /reports` with an optional
  /// screenshot). The response is decoded exactly like [post].
  Future<Map<String, dynamic>> postMultipart(
    String path, {
    Map<String, String> fields = const {},
    List<int>? fileBytes,
    String fileField = 'image',
    String filename = 'report.jpg',
    String? fileMime,
    String? token,
    Duration? timeout,
  }) async {
    return _guard(() async {
      final request = http.MultipartRequest('POST', _uri(path))
        ..headers.addAll(_headers(token, json: false))
        ..fields.addAll(fields);
      if (fileBytes != null && fileBytes.isNotEmpty) {
        request.files.add(
          http.MultipartFile.fromBytes(
            fileField,
            fileBytes,
            filename: filename,
            contentType: fileMime == null ? null : MediaType.parse(fileMime),
          ),
        );
      }
      final streamed = await _client
          .send(request)
          .timeout(timeout ?? const Duration(seconds: 60));
      final response = await http.Response.fromStream(streamed);
      return _decode(response);
    });
  }

  Future<T> _guard<T>(Future<T> Function() action) async {
    try {
      return await action();
    } on ApiException {
      rethrow;
    } on TimeoutException {
      throw ApiException(
        'timeout',
        'ارتباط با سرور طول کشید. لطفاً دوباره تلاش کنید.',
        statusCode: 0,
      );
    } on SocketException {
      throw ApiException(
        'network',
        'اتصال اینترنت برقرار نیست. اطلاعات ذخیره‌شده را می‌بینید و بعداً می‌توانید دوباره تلاش کنید.',
        statusCode: 0,
      );
    } on http.ClientException {
      throw ApiException(
        'network',
        'ارتباط با سرور برقرار نشد. اتصال اینترنت را بررسی کنید.',
        statusCode: 0,
      );
    } on HandshakeException {
      throw ApiException(
        'network',
        'اتصال امن به سرور برقرار نشد. اتصال اینترنت را بررسی کنید.',
        statusCode: 0,
      );
    } on FormatException {
      throw ApiException(
        'invalid_response',
        'پاسخ سرور قابل خواندن نبود. لطفاً بعداً تلاش کنید.',
        statusCode: 0,
      );
    }
  }

  Map<String, dynamic> _decode(http.Response response) {
    final raw = utf8.decode(response.bodyBytes, allowMalformed: true);
    final status = response.statusCode;
    dynamic parsed;
    if (raw.trim().isNotEmpty) {
      try {
        parsed = jsonDecode(raw);
      } catch (_) {
        parsed = null;
      }
    }
    if (status >= 200 && status < 300) {
      if (parsed is Map) return Map<String, dynamic>.from(parsed);
      if (parsed == null) return <String, dynamic>{};
      return <String, dynamic>{'data': parsed};
    }
    if (parsed is Map) {
      final map = Map<String, dynamic>.from(parsed);
      final data = map['data'] is Map
          ? Map<String, dynamic>.from(map['data'] as Map)
          : <String, dynamic>{};
      final message = (map['message'] ?? map['error'] ?? '').toString().trim();
      final code = (map['code'] ?? 'http_$status').toString();
      final retrySeconds = int.tryParse(
        (data['retry_after'] ?? response.headers['retry-after'] ?? '')
            .toString(),
      );
      return _throwHttp(
        status,
        code,
        message.isEmpty ? _fallbackMessage(status) : message,
        data,
        retrySeconds == null ? null : Duration(seconds: retrySeconds),
      );
    }
    return _throwHttp(
      status,
      'http_$status',
      _fallbackMessage(status),
      const {},
      null,
    );
  }

  Never _throwHttp(
    int status,
    String code,
    String message,
    Map<String, dynamic> data,
    Duration? retryAfter,
  ) {
    var persian = message;
    // Some shared hosts emit English/HTML errors; keep the app Persian-first.
    if (!_containsPersian(message) && status >= 500) {
      persian = 'سرور موقتاً با خطا مواجه شد. لطفاً کمی بعد دوباره تلاش کنید.';
    } else if (!_containsPersian(message) && status == 403) {
      persian = 'دسترسی به این بخش مجاز نیست.';
    } else if (!_containsPersian(message) && status == 404) {
      persian = 'مورد درخواستی پیدا نشد.';
    }
    throw ApiException(
      code,
      persian,
      statusCode: status,
      data: data,
      retryAfter: retryAfter,
    );
  }

  String _fallbackMessage(int status) {
    if (status == 400) return 'اطلاعات واردشده کامل یا صحیح نیست.';
    if (status == 401) return 'نشست شما معتبر نیست؛ دوباره وارد شوید.';
    if (status == 403) return 'دسترسی به این بخش مجاز نیست.';
    if (status == 404) return 'مورد درخواستی پیدا نشد.';
    if (status == 409) return 'این اطلاعات قبلاً ثبت شده است.';
    if (status == 429)
      return 'تعداد درخواست‌ها زیاد بود؛ کمی بعد دوباره تلاش کنید.';
    if (status >= 500)
      return 'سرور موقتاً با خطا مواجه شد. لطفاً کمی بعد دوباره تلاش کنید.';
    return 'خطایی در ارتباط با سرور رخ داد.';
  }

  static bool _containsPersian(String text) =>
      RegExp(r'[\u0600-\u06FF]').hasMatch(text);

  void close() => _client.close();
}
