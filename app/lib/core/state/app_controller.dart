import 'dart:async';
import 'dart:convert';

import 'package:flutter_riverpod/flutter_riverpod.dart' show StateNotifier;
import 'package:flutter/services.dart' show rootBundle;
import 'package:shared_preferences/shared_preferences.dart';

import '../api/api_client.dart';
import '../models/models.dart';
import '../services/size_engine.dart';
import '../storage/token_store.dart';
import '../utils/formatters.dart';
import 'app_state.dart';

class _Bundled {
  const _Bundled({
    required this.config,
    required this.brands,
    required this.catalogs,
    required this.selectedBrand,
  });
  final AppConfig config;
  final List<Brand> brands;
  final Map<String, Catalog> catalogs;
  final String selectedBrand;
}

Map<String, dynamic> _asMap(dynamic value) =>
    value is Map ? Map<String, dynamic>.from(value) : <String, dynamic>{};

List<dynamic> _asList(dynamic value) => value is List ? value : const [];

int _asInt(dynamic value, [int fallback = 0]) {
  if (value is int) return value;
  if (value is num) return value.round();
  return int.tryParse(value?.toString() ?? '') ?? fallback;
}

/// A document saved on the device while offline, waiting to be sent.
class PendingInvoice {
  const PendingInvoice({
    required this.key,
    required this.draft,
    required this.queuedAt,
    required this.ownerId,
    this.lastError,
    this.attempts = 0,
  });

  /// Stable `Idempotency-Key`: a retry after reconnect can never create a
  /// second copy of the same queued document.
  final String key;
  final InvoiceDraft draft;
  final DateTime queuedAt;

  /// Id of the signed-in user who saved the row. The queue is only sent while
  /// that same user is signed in, so one account's drafts are never uploaded
  /// with another account's token.
  final int ownerId;

  /// Last server rejection message (4xx). Keeps the row for the user to fix.
  final String? lastError;
  final int attempts;

  bool get needsReview => lastError != null;

  Map<String, dynamic> toJson() => {
    'key': key,
    'draft': draft.toJson(),
    'queued_at': queuedAt.toIso8601String(),
    'owner_id': ownerId,
    'last_error': lastError,
    'attempts': attempts,
  };

  static PendingInvoice fromJson(Map<String, dynamic> json) => PendingInvoice(
    key: json['key'] as String,
    draft: InvoiceDraft.fromJson(_asMap(json['draft'])),
    queuedAt:
        DateTime.tryParse(json['queued_at'] as String? ?? '') ??
        DateTime.fromMillisecondsSinceEpoch(0),
    ownerId: _asInt(json['owner_id'], -1),
    lastError: json['last_error'] as String?,
    attempts: _asInt(json['attempts']),
  );

  PendingInvoice copyWith({
    String? lastError,
    bool clearError = false,
    int? attempts,
  }) => PendingInvoice(
    key: key,
    draft: draft,
    queuedAt: queuedAt,
    ownerId: ownerId,
    lastError: clearError ? null : (lastError ?? this.lastError),
    attempts: attempts ?? this.attempts,
  );
}

/// Thrown by [AppController.saveInvoice] when the device is offline and the
/// new document was stored locally instead. It is a *success* from the user's
/// point of view (nothing is lost); the message says so.
class InvoiceQueuedOffline implements Exception {
  const InvoiceQueuedOffline(this.pending);
  final PendingInvoice pending;

  String get message =>
      'اینترنت در دسترس نیست؛ پیش‌فاکتور روی دستگاه ذخیره شد و با اتصال بعدی خودکار ارسال می‌شود.';
  @override
  String toString() => 'InvoiceQueuedOffline(${pending.key})';
}

/// Owns the app session, remote sync and offline caches.
///
/// All money arithmetic lives in [InvoiceTotals]; this class only persists
/// server-validated invoices and never recalculates a server total silently.
class AppController extends StateNotifier<AppState> {
  AppController({
    required AzinApi api,
    required SharedPreferences prefs,
    required TokenStore tokenStore,
  }) : _api = api,
       _prefs = prefs,
       _tokenStore = tokenStore,
       super(const AppState());

  final AzinApi _api;
  final SharedPreferences _prefs;
  final TokenStore _tokenStore;

  String? _token;
  AppConfig _fallbackConfig = const AppConfig();
  List<Brand> _fallbackBrands = const [];
  Map<String, Catalog> _fallbackCatalogs = const {};
  bool _started = false;
  bool _refreshing = false;
  bool _disposed = false;

  /// Idempotency keys for invoice creation, keyed by a hash of the payload so
  /// that a double tap or a retry after an ambiguous timeout reuses the same
  /// key and cannot create a duplicate invoice. Entries survive while the
  /// matching row is still in the offline queue; [_pruneCreateKeys] retires
  /// them as soon as the row leaves the queue (sent, retried or discarded).
  final Map<String, String> _createKeys = {};

  /// Documents saved offline, sent again on the first successful refresh.
  List<PendingInvoice> _pending = const [];
  bool _syncingPending = false;

  // Cache keys are namespaced to avoid collisions with model/download state.
  static const _kConfig = 'azin.cache.config.v1';
  static const _kBrands = 'azin.cache.brands.v1';
  static const _kCatalogs = 'azin.cache.catalogs.v1';
  static const _kCatalogPrefix = 'azin.cache.catalog.v1.';
  static const _kUser = 'azin.cache.user.v1';
  static const _kInvoicesPrefix = 'azin.cache.invoices.v1.';
  static const _kNotificationsPrefix = 'azin.cache.notifications.v1.';
  static const _kSelectedBrand = 'azin.selected_brand.v1';
  static const _kLastSync = 'azin.last_sync.v1';
  static const _kPendingInvoices = 'azin.pending_invoices.v1';

  String? get token => _token;
  bool get isAuthenticated => _token != null && state.user != null;

  void _set(AppState next) {
    if (!_disposed) state = next;
  }

  // -------------------------------------------------------------------------
  // Startup and sync
  // -------------------------------------------------------------------------

  Future<void> init() async {
    if (_started) return;
    _started = true;
    _set(state.copyWith(booting: true, clearError: true));
    final defaults = await _loadBundled();
    _fallbackConfig = defaults.config;
    _fallbackBrands = defaults.brands;
    _fallbackCatalogs = defaults.catalogs;

    var config = _mergeFallbackConfig(
      _readConfig(_kConfig) ?? const AppConfig(),
    );
    var brands = _readBrands(_kBrands);
    if (brands.isEmpty) brands = defaults.brands;
    var catalogs = <String, Catalog>{...defaults.catalogs};
    for (final slug in catalogs.keys.toList()) {
      final cached = _readCatalog(slug);
      if (cached != null) catalogs[slug] = cached;
    }
    // Bundled catalog is always a valid offline fallback for the verified list.
    for (final entry in defaults.catalogs.entries) {
      catalogs.putIfAbsent(entry.key, () => entry.value);
    }
    var selected = _prefs.getString(_kSelectedBrand) ?? defaults.selectedBrand;
    if (!brands.any((brand) => brand.slug == selected)) {
      selected = brands.first.slug;
    }
    final lastSyncMillis = _prefs.getInt(_kLastSync);
    _set(
      state.copyWith(
        config: config,
        brands: brands,
        catalogs: catalogs,
        selectedBrand: selected,
        lastSync: lastSyncMillis == null
            ? null
            : DateTime.fromMillisecondsSinceEpoch(lastSyncMillis),
        booting: true,
        clearError: true,
      ),
    );

    _token = await _tokenStore.read();
    if (_token != null) {
      final cachedUser = _readUser();
      if (cachedUser != null) {
        _set(
          state.copyWith(
            user: cachedUser,
            invoices: _readInvoices(cachedUser.id),
            notifications: _readNotifications(cachedUser.id),
          ),
        );
      }
    }
    _loadPending();

    try {
      await _refreshFromServer(includeSession: _token != null);
      _set(
        state.copyWith(
          booting: false,
          offline: false,
          clearError: true,
          lastSync: DateTime.now(),
        ),
      );
      await _prefs.setInt(_kLastSync, DateTime.now().millisecondsSinceEpoch);
      await syncPendingInvoices();
    } on ApiException catch (error) {
      if (error.isUnauthorized && _token != null) {
        await _clearSession(
          message:
              'نشست شما منقضی شده است؛ لطفاً دوباره با شماره موبایل وارد شوید.',
        );
        await _quietPublicRefresh();
        _set(state.copyWith(booting: false));
      } else {
        _set(
          state.copyWith(
            booting: false,
            offline: error.isNetwork ? true : state.offline,
            errorMessage: error.message,
          ),
        );
      }
    } catch (_) {
      _set(
        state.copyWith(
          booting: false,
          offline: true,
          errorMessage: 'اطلاعات ذخیره‌شده نمایش داده می‌شوند؛ همگام‌سازی بعداً انجام می‌شود.',
        ),
      );
    }
  }

  Future<void> _quietPublicRefresh() async {
    try {
      final config = _mergeFallbackConfig(
        AppConfig.fromJson(
          await _api.get('app/config', timeout: const Duration(seconds: 8)),
        ),
      );
      await _storeConfig(config);
      _set(state.copyWith(config: config));
    } catch (_) {
      // Offline or server issue: the bundled/cached config remains usable.
    }
  }

  Future<void> refreshAll() async {
    if (_refreshing || state.booting) return;
    _refreshing = true;
    _set(state.copyWith(refreshing: true, clearError: true));
    try {
      await _refreshFromServer(includeSession: _token != null);
      await _prefs.setInt(_kLastSync, DateTime.now().millisecondsSinceEpoch);
      _set(
        state.copyWith(
          refreshing: false,
          offline: false,
          clearError: true,
          lastSync: DateTime.now(),
        ),
      );
      await syncPendingInvoices();
    } on ApiException catch (error) {
      if (error.isUnauthorized && _token != null) {
        await _clearSession(
          message: 'نشست شما منقضی شده است؛ لطفاً دوباره وارد شوید.',
        );
      }
      _set(
        state.copyWith(
          refreshing: false,
          offline: error.isNetwork ? true : state.offline,
          errorMessage: error.message,
        ),
      );
    } catch (_) {
      _set(
        state.copyWith(
          refreshing: false,
          errorMessage:
              'به‌روزرسانی اطلاعات انجام نشد؛ لطفاً دوباره تلاش کنید.',
        ),
      );
    } finally {
      _refreshing = false;
    }
  }

  Future<void> _refreshFromServer({required bool includeSession}) async {
    final rawConfig = await _api.get(
      'app/config',
      timeout: const Duration(seconds: 10),
    );
    final config = _mergeFallbackConfig(AppConfig.fromJson(rawConfig));
    await _storeConfig(config);
    _set(state.copyWith(config: config));

    if (!includeSession || _token == null) return;

    final meJson = await _api.get('auth/me', token: _token);
    final user = AppUser.fromJson(_asMap(meJson['user'] ?? meJson));
    await _cache(_kUser, user.toJson());
    _set(state.copyWith(user: user));

    List<Brand> brands = state.brands;
    try {
      final brandsJson = await _api.get('brands', token: _token);
      final parsed = _parseBrands(brandsJson);
      if (parsed.isNotEmpty) {
        brands = parsed;
        await _cache(_kBrands, brands.map((brand) => brand.toJson()).toList());
      }
    } on ApiException catch (error) {
      if (error.isUnauthorized) rethrow;
      // Non-fatal: fall back to cached/bundled brand metadata.
    }
    var selected = state.selectedBrand;
    if (!brands.any((brand) => brand.slug == selected)) {
      selected = brands.isEmpty ? 'iran-ettehad' : brands.first.slug;
    }
    _set(state.copyWith(brands: brands, selectedBrand: selected));

    await _ensureEmptyBrandCatalogs();
    final active = brands.where((brand) => brand.slug == selected).firstOrNull;
    if (active == null || active.hasPriceList) {
      try {
        await _fetchCatalog(selected, force: true, persist: true);
      } on ApiException catch (error) {
        if (error.isUnauthorized) rethrow;
        // Keep the cached/bundled catalog when catalog sync fails.
      }
    }

    try {
      final invoices = await _fetchAllInvoices();
      await _cacheInvoices(user.id, invoices);
      _set(state.copyWith(invoices: invoices));
    } on ApiException catch (error) {
      if (error.isUnauthorized) rethrow;
      if (error.isNetwork) rethrow;
    }

    await _fetchNotificationsQuietly(user.id);
  }

  Future<void> _fetchNotificationsQuietly(int userId) async {
    if (_token == null) return;
    try {
      final json = await _api.get(
        'notifications',
        token: _token,
        timeout: const Duration(seconds: 12),
      );
      final items = _asList(
        json['items'] ?? json['notifications'] ?? json['data'],
      ).map((e) => AppNotification.fromJson(_asMap(e))).toList(growable: false);
      await _cacheNotifications(userId, items);
      _set(state.copyWith(notifications: items));
    } catch (_) {
      // Notifications are additive; cached ones stay visible if unavailable.
    }
  }

  // -------------------------------------------------------------------------
  // Authentication (phone + admin-relayed one-time code)
  // -------------------------------------------------------------------------

  Future<OtpStart> requestCode(String mobile) async {
    final normalized = normalizeMobile(mobile);
    if (!isValidIranianMobile(normalized)) {
      throw ApiException(
        'invalid_mobile',
        'شماره موبایل معتبر نیست؛ مثال: ۰۹۱۲۱۲۳۴۵۶۷',
      );
    }
    final json = await _api.post(
      'auth/request-code',
      body: {'mobile': normalized},
    );
    final delivery = json['delivery'];
    var emailSent = false;
    var telegramSent = false;
    if (delivery is Map) {
      emailSent = delivery['email']?.toString() == 'sent';
      telegramSent = delivery['telegram']?.toString() == 'sent';
    }
    return OtpStart(
      requestId: _asInt(json['request_id']),
      expiresIn: _asInt(json['expires_in'], 600),
      message:
          (json['message'] ??
                  'کد یک‌بارمصرف ارسال شد؛ پیام‌های خود را بررسی کنید.')
              .toString(),
      emailSent: emailSent,
      telegramSent: telegramSent,
    );
  }

  Future<AppUser> verifyCode(String mobile, String code) async {
    final normalizedMobile = normalizeMobile(mobile);
    final normalizedCode = normalizeDigits(code).replaceAll(RegExp(r'\D'), '');
    final json = await _api.post(
      'auth/verify-code',
      body: {
        'mobile': normalizedMobile,
        'code': normalizedCode,
        'device': 'android',
      },
    );
    final newToken = (json['token'] ?? '').toString();
    if (newToken.isEmpty) {
      throw ApiException(
        'invalid_response',
        'پاسخ سرور کامل نبود؛ دوباره تلاش کنید.',
      );
    }
    final user = AppUser.fromJson(_asMap(json['user']));
    _token = newToken;
    await _tokenStore.write(newToken);
    await _cache(_kUser, user.toJson());
    _set(
      state.copyWith(
        user: user,
        clearError: true,
        pendingInvoiceCount: _ownedPending.length,
      ),
    );

    try {
      await _refreshFromServer(includeSession: true);
      _set(
        state.copyWith(
          offline: false,
          clearError: true,
          lastSync: DateTime.now(),
        ),
      );
      await _prefs.setInt(_kLastSync, DateTime.now().millisecondsSinceEpoch);
      await syncPendingInvoices();
    } on ApiException catch (error) {
      if (error.isUnauthorized) {
        await _clearSession(message: 'ورود ناموفق بود؛ دوباره تلاش کنید.');
        throw ApiException(
          'auth_failed',
          'نشست صادرشده معتبر نبود؛ دوباره درخواست کد کنید.',
          statusCode: 401,
        );
      }
      _set(
        state.copyWith(
          offline: error.isNetwork ? true : state.offline,
          errorMessage: error.message,
        ),
      );
    } catch (_) {
      _set(
        state.copyWith(
          offline: true,
          errorMessage: 'ورود انجام شد، اما دریافت اطلاعات با خطا مواجه شد؛ بعداً همگام‌سازی می‌شود.',
        ),
      );
    }
    return user;
  }

  Future<void> logout() async {
    final currentToken = _token;
    if (currentToken != null) {
      try {
        await _api.post('auth/logout', token: currentToken, body: const {});
      } catch (_) {
        // Local logout must always succeed, even offline.
      }
    }
    await _clearSession();
  }

  /// Ends the session when an authenticated call returns 401 (expired or
  /// revoked token), mirroring what [init] and [refreshAll] already do. Once
  /// `state.user` becomes null RootGate shows the login screen.
  Future<void> _expireSessionIfUnauthorized(ApiException error) async {
    if (error.isUnauthorized && _token != null) {
      await _clearSession(
        message:
            'نشست شما منقضی شده است؛ لطفاً دوباره با شماره موبایل وارد شوید.',
      );
    }
  }

  Future<void> _clearSession({String? message}) async {
    _token = null;
    await _tokenStore.clear();
    await _prefs.remove(_kUser);
    // Keep keys that still point at queued rows (so a re-login cannot enqueue
    // the same document twice); drop every other pending creation key.
    _pruneCreateKeys();
    final selected = state.selectedBrand;
    _set(
      state.copyWith(
        clearUser: true,
        invoices: const [],
        notifications: const [],
        selectedBrand: selected,
        offline: false,
        pendingInvoiceCount: 0,
        syncingPending: false,
        errorMessage: message,
      ),
    );
  }

  // -------------------------------------------------------------------------
  // Brands and catalog
  // -------------------------------------------------------------------------

  Future<void> _ensureEmptyBrandCatalogs() async {
    final updated = <String, Catalog>{...state.catalogs};
    for (final brand in state.brands) {
      if (!brand.hasPriceList && updated[brand.slug] == null) {
        updated[brand.slug] = Catalog(
          brandId: brand.slug,
          brand: brand.name,
          title: 'لیست قیمت رسمی ${brand.name}',
          verificationStatus: brand.verificationStatus.isEmpty
              ? 'pending_official_price_list'
              : brand.verificationStatus,
          notes: const [
            'برای این برند هنوز لیست قیمت رسمی و تأییدشده‌ای منتشر نشده است؛ هیچ قیمتی به‌صورت حدسی نمایش داده نمی‌شود.',
          ],
        );
      }
    }
    _set(state.copyWith(catalogs: updated));
  }

  Future<void> selectBrand(String slug) async {
    if (state.selectedBrand == slug) return;
    _set(state.copyWith(selectedBrand: slug, clearError: true));
    await _prefs.setString(_kSelectedBrand, slug);
    final brand = state.brands.where((b) => b.slug == slug).firstOrNull;
    if (brand == null) return;
    if (brand.hasPriceList && state.catalogs[slug] == null) {
      try {
        await _fetchCatalog(slug, force: true, persist: true);
      } on ApiException catch (error) {
        _set(
          state.copyWith(
            offline: error.isNetwork ? true : state.offline,
            errorMessage: error.isNetwork
                ? 'لیست قیمت این برند ذخیره نشده است؛ برای دریافت آن به اینترنت نیاز دارید.'
                : error.message,
          ),
        );
      }
    }
  }

  Future<Catalog?> ensureCatalog(String slug, {bool force = false}) async {
    if (!force && state.catalogs[slug] != null) return state.catalogs[slug];
    final brand = state.brands.where((b) => b.slug == slug).firstOrNull;
    if (brand == null) return null;
    if (!brand.hasPriceList) {
      await _ensureEmptyBrandCatalogs();
      return state.catalogs[slug];
    }
    return _fetchCatalog(slug, force: force, persist: true);
  }

  Future<Catalog> _fetchCatalog(
    String slug, {
    required bool force,
    required bool persist,
  }) async {
    final existing = state.catalogs[slug];
    if (!force && existing != null && !existing.isEmpty) return existing;
    final json = await _api.get(
      'catalog',
      token: _token,
      query: {'brand': slug},
    );
    final payload = json['catalog'] is Map ? _asMap(json['catalog']) : json;
    final catalog = Catalog.fromJson(payload);
    final merged = <String, Catalog>{...state.catalogs, slug: catalog};
    _set(state.copyWith(catalogs: merged));
    if (persist) {
      await _cache(_kCatalogPrefix + slug, catalog.toJson());
      await _cache(
        _kCatalogs,
        merged.map((key, value) => MapEntry(key, value.toJson())),
      );
    }
    return catalog;
  }

  Future<void> loadCatalogsForComparison() async {
    for (final brand in state.brandsWithPrices) {
      try {
        await _fetchCatalog(
          brand.slug,
          force: state.catalogs[brand.slug] == null,
          persist: true,
        );
      } catch (_) {
        // Compare view shows only loaded catalogs and an honest empty state.
      }
    }
  }

  // -------------------------------------------------------------------------
  // Invoices
  // -------------------------------------------------------------------------

  /// Saves a draft or issues a document.
  ///
  /// New documents (`draft.id == null`) created while the network is down are
  /// NOT lost: they are appended to a persistent on-device queue and an
  /// [InvoiceQueuedOffline] is thrown so the UI can confirm "saved on device,
  /// will be sent later". The queue keeps a stable `Idempotency-Key` per row,
  /// so a later retry (or a double tap) still produces exactly one document.
  /// Edits of an existing document (`draft.id != null`) need the server and
  /// surface the network error as before.
  Future<Invoice> saveInvoice(InvoiceDraft draft) async {
    if (_token == null) {
      throw ApiException(
        'auth_required',
        'برای ثبت پیش‌فاکتور ابتدا وارد شوید.',
        statusCode: 401,
      );
    }
    final payload = draft.toPayload();
    Map<String, dynamic> json;
    if (draft.id == null) {
      final fingerprint = jsonEncode(payload);
      final key = _createKeys.putIfAbsent(
        fingerprint,
        () =>
            'mob-${DateTime.now().microsecondsSinceEpoch}-${identityHashCode(payload)}',
      );
      try {
        json = await _api.post(
          'invoices',
          token: _token,
          body: payload,
          headers: {'Idempotency-Key': key},
        );
      } on ApiException catch (error) {
        if (!error.isNetwork) {
          await _expireSessionIfUnauthorized(error);
          rethrow;
        }
        // Offline: keep the document on the device instead of losing it.
        // A double tap (or any repeat of the SAME payload while its row is
        // still queued) reuses the same Idempotency-Key and must NOT enqueue
        // a second row: two rows would later be posted under different keys
        // and create two documents on the server.
        final alreadyQueued = _pending
            .where((pending) => pending.key == key)
            .firstOrNull;
        if (alreadyQueued != null) {
          throw InvoiceQueuedOffline(alreadyQueued);
        }
        final queued = PendingInvoice(
          key: key,
          draft: draft,
          queuedAt: DateTime.now(),
          ownerId: state.user?.id ?? -1,
        );
        await _enqueuePending(queued);
        throw InvoiceQueuedOffline(queued);
      }
      _createKeys.remove(fingerprint);
    } else {
      try {
        json = await _api.put(
          'invoices/${draft.id}',
          token: _token,
          body: payload,
        );
      } on ApiException catch (error) {
        await _expireSessionIfUnauthorized(error);
        rethrow;
      }
    }
    final invoice = Invoice.fromJson(
      json['invoice'] is Map ? _asMap(json['invoice']) : _asMap(json),
    );
    final updated = [
      invoice,
      ...state.invoices.where((item) => item.id != invoice.id),
    ]..sort(_invoiceSort);
    _set(state.copyWith(invoices: updated, clearError: true));
    if (state.user != null) await _cacheInvoices(state.user!.id, updated);
    return invoice;
  }

  // -------------------------------------------------------------------------
  // Offline queue (documents saved without a connection)
  // -------------------------------------------------------------------------

  Future<void> _enqueuePending(PendingInvoice pending) async {
    await _persistPending([..._pending, pending]);
  }

  Future<void> _persistPending(List<PendingInvoice> next) async {
    _pending = List<PendingInvoice>.unmodifiable(next);
    _pruneCreateKeys();
    _set(state.copyWith(pendingInvoiceCount: _ownedPending.length));
    await _cache(_kPendingInvoices, _pending.map((p) => p.toJson()).toList());
  }

  /// Retires creation keys whose queued row has left the queue, so a later
  /// identical document is treated as a NEW document and gets a fresh key.
  void _pruneCreateKeys() {
    if (_createKeys.isEmpty) return;
    final queuedKeys = _pending.map((pending) => pending.key).toSet();
    _createKeys.removeWhere((_, key) => !queuedKeys.contains(key));
  }

  List<PendingInvoice> get pendingInvoices => _pending;

  /// Rows belonging to the currently signed-in user (the only ones shown and
  /// sent). Rows of other accounts stay dormant on the device.
  List<PendingInvoice> get _ownedPending {
    final uid = state.user?.id;
    return uid == null
        ? const []
        : _pending.where((p) => p.ownerId == uid).toList(growable: false);
  }

  /// Reads the persisted queue. Called from [init] before any network call so
  /// the counter is right even when the app starts offline.
  void _loadPending() {
    final raw = _readList(_kPendingInvoices) ?? const [];
    final loaded = <PendingInvoice>[];
    for (final item in raw) {
      if (item is! Map) continue;
      try {
        loaded.add(PendingInvoice.fromJson(Map<String, dynamic>.from(item)));
      } catch (_) {
        // A corrupt row must never block startup; it is skipped.
      }
    }
    _pending = List<PendingInvoice>.unmodifiable(loaded);
    _set(state.copyWith(pendingInvoiceCount: _ownedPending.length));
  }

  /// Sends every queued document of the signed-in user, oldest first.
  ///
  /// - 201 → removed from the queue, added to the invoice list.
  /// - 4xx (validation/lock/auth) → the row stays, flagged with the server
  ///   message so the user can edit and retry it; nothing is dropped silently.
  /// - network / 5xx / 429 → stop; the queue is retried on the next refresh.
  ///
  /// Returns the number of documents the server accepted in this run.
  Future<int> syncPendingInvoices() async {
    final owned = _ownedPending;
    if (_syncingPending || owned.isEmpty || _token == null) return 0;
    _syncingPending = true;
    _set(state.copyWith(syncingPending: true));
    var accepted = 0;
    try {
      for (final pending in owned) {
        Map<String, dynamic> json;
        try {
          json = await _api.post(
            'invoices',
            token: _token,
            body: pending.draft.toPayload(),
            headers: {'Idempotency-Key': pending.key},
          );
        } on ApiException catch (error) {
          if (error.isUnauthorized) {
            // The token expired: do not flag the document as invalid. End the
            // session and keep the row for its owner to sync after re-login.
            await _expireSessionIfUnauthorized(error);
            break;
          }
          if (error.isNetwork ||
              error.statusCode >= 500 ||
              error.isRateLimited) {
            break; // still offline or server busy: keep the rest for later
          }
          await _persistPending(
            _pending
                .map(
                  (p) => p.key == pending.key
                      ? p.copyWith(
                          lastError: error.message,
                          attempts: p.attempts + 1,
                        )
                      : p,
                )
                .toList(),
          );
          continue;
        }
        final invoice = Invoice.fromJson(
          json['invoice'] is Map ? _asMap(json['invoice']) : _asMap(json),
        );
        accepted++;
        await _persistPending(
          _pending.where((p) => p.key != pending.key).toList(),
        );
        final updated = [
          invoice,
          ...state.invoices.where((item) => item.id != invoice.id),
        ]..sort(_invoiceSort);
        _set(state.copyWith(invoices: updated, clearError: true));
        if (state.user != null) await _cacheInvoices(state.user!.id, updated);
      }
    } finally {
      _syncingPending = false;
      _set(state.copyWith(syncingPending: false));
    }
    return accepted;
  }

  /// Re-sends a single queued row after the user edited it. The row keeps its
  /// original `Idempotency-Key` so it can never duplicate on the server.
  Future<Invoice> retryPendingInvoice(String key, InvoiceDraft draft) async {
    if (_token == null) {
      throw ApiException(
        'auth_required',
        'برای ارسال پیش‌فاکتور ابتدا وارد شوید.',
        statusCode: 401,
      );
    }
    final pending = _ownedPending.where((p) => p.key == key).firstOrNull;
    if (pending == null) {
      throw ApiException(
        'not_found',
        'این پیش‌نویس در صف ارسال نیست.',
        statusCode: 404,
      );
    }
    final Map<String, dynamic> json;
    try {
      json = await _api.post(
        'invoices',
        token: _token,
        body: draft.toPayload(),
        headers: {'Idempotency-Key': key},
      );
    } on ApiException catch (error) {
      await _expireSessionIfUnauthorized(error);
      rethrow;
    }
    final invoice = Invoice.fromJson(
      json['invoice'] is Map ? _asMap(json['invoice']) : _asMap(json),
    );
    await _persistPending(_pending.where((p) => p.key != key).toList());
    final updated = [
      invoice,
      ...state.invoices.where((item) => item.id != invoice.id),
    ]..sort(_invoiceSort);
    _set(state.copyWith(invoices: updated, clearError: true));
    if (state.user != null) await _cacheInvoices(state.user!.id, updated);
    return invoice;
  }

  /// Removes a queued row the user no longer wants to send.
  Future<void> discardPendingInvoice(String key) =>
      _persistPending(_pending.where((p) => p.key != key).toList());

  /// Creates a new revision of a current invoice via `POST /invoices/{id}/revise`.
  ///
  /// With [status] `draft` the new revision opens for editing; the source
  /// document stays immutable in history. Only the new revision remains in the
  /// current invoice list.
  Future<Invoice> reviseInvoice(int sourceId, {String status = 'draft'}) async {
    if (_token == null) {
      throw ApiException(
        'auth_required',
        'برای اصلاح پیش‌فاکتور ابتدا وارد شوید.',
        statusCode: 401,
      );
    }
    final Map<String, dynamic> json;
    try {
      json = await _api.post(
        'invoices/$sourceId/revise',
        token: _token,
        body: {'status': status == 'draft' ? 'draft' : 'issued'},
      );
    } on ApiException catch (error) {
      await _expireSessionIfUnauthorized(error);
      rethrow;
    }
    final invoice = Invoice.fromJson(
      json['invoice'] is Map ? _asMap(json['invoice']) : _asMap(json),
    );
    final rootId = invoice.rootInvoiceId > 0 ? invoice.rootInvoiceId : sourceId;
    final updated = [
      invoice,
      ...state.invoices.where(
        (item) =>
            item.id != invoice.id &&
            item.id != sourceId &&
            (item.rootInvoiceId != rootId || rootId == 0),
      ),
    ]..sort(_invoiceSort);
    _set(state.copyWith(invoices: updated, clearError: true));
    if (state.user != null) await _cacheInvoices(state.user!.id, updated);
    return invoice;
  }

  /// Every revision of an invoice's chain, oldest first.
  Future<List<Invoice>> fetchInvoiceHistory(int id) async {
    if (_token == null) {
      throw ApiException(
        'auth_required',
        'برای مشاهده تاریخچه ابتدا وارد شوید.',
        statusCode: 401,
      );
    }
    final Map<String, dynamic> json;
    try {
      json = await _api.get('invoices/$id/history', token: _token);
    } on ApiException catch (error) {
      await _expireSessionIfUnauthorized(error);
      rethrow;
    }
    final raw = json['items'] is List ? json['items'] as List : const [];
    return raw
        .whereType<Map>()
        .map((e) => Invoice.fromJson(Map<String, dynamic>.from(e)))
        .toList(growable: false);
  }

  Future<Invoice> loadInvoice(int id) async {
    if (_token == null) {
      throw ApiException(
        'auth_required',
        'برای مشاهده پیش‌فاکتور وارد شوید.',
        statusCode: 401,
      );
    }
    try {
      final json = await _api.get('invoices/$id', token: _token);
      final invoice = Invoice.fromJson(
        json['invoice'] is Map ? _asMap(json['invoice']) : _asMap(json),
      );
      _replaceInvoice(invoice);
      return invoice;
    } on ApiException catch (error) {
      await _expireSessionIfUnauthorized(error);
      if (error.isNetwork) {
        final cached = state.invoices
            .where((item) => item.id == id)
            .firstOrNull;
        if (cached != null) return cached;
      }
      rethrow;
    }
  }

  Future<void> deleteInvoice(int id) async {
    if (_token == null) {
      throw ApiException(
        'auth_required',
        'برای حذف پیش‌فاکتور وارد شوید.',
        statusCode: 401,
      );
    }
    try {
      await _api.delete('invoices/$id', token: _token);
    } on ApiException catch (error) {
      await _expireSessionIfUnauthorized(error);
      rethrow;
    }
    final updated = state.invoices.where((item) => item.id != id).toList();
    _set(state.copyWith(invoices: updated));
    if (state.user != null) await _cacheInvoices(state.user!.id, updated);
  }

  Future<Invoice> uploadInvoicePdf(int id, List<int> bytes) async {
    if (_token == null) {
      throw ApiException(
        'auth_required',
        'برای بارگذاری فایل ابتدا وارد شوید.',
        statusCode: 401,
      );
    }
    final Map<String, dynamic> json;
    try {
      json = await _api.postBytes(
        'invoices/$id/pdf',
        bytes: bytes,
        filename: 'azin-proforma-$id.pdf',
        token: _token,
      );
    } on ApiException catch (error) {
      await _expireSessionIfUnauthorized(error);
      rethrow;
    }
    final invoiceMap = json['invoice'] is Map ? _asMap(json['invoice']) : null;
    final pdfUrl = (json['pdf_url'] ?? invoiceMap?['pdf_url'] ?? '').toString();
    final existing = state.invoices.where((item) => item.id == id).firstOrNull;
    final Invoice invoice;
    if (invoiceMap != null) {
      invoice = Invoice.fromJson(invoiceMap);
    } else if (existing != null) {
      invoice = existing.copyWith(pdfUrl: pdfUrl);
    } else {
      invoice = await loadInvoice(id);
      if (pdfUrl.isNotEmpty && invoice.pdfUrl.isEmpty) {
        _replaceInvoice(invoice.copyWith(pdfUrl: pdfUrl));
      }
      return state.invoices.where((item) => item.id == id).firstOrNull ??
          invoice;
    }
    _replaceInvoice(invoice);
    return invoice;
  }

  void _replaceInvoice(Invoice invoice) {
    final updated = [
      invoice,
      ...state.invoices.where((item) => item.id != invoice.id),
    ]..sort(_invoiceSort);
    _set(state.copyWith(invoices: updated));
    if (state.user != null) {
      unawaited(_cacheInvoices(state.user!.id, updated));
    }
  }

  int _invoiceSort(Invoice a, Invoice b) {
    final da =
        a.updatedAt ?? a.createdAt ?? DateTime.fromMillisecondsSinceEpoch(0);
    final db =
        b.updatedAt ?? b.createdAt ?? DateTime.fromMillisecondsSinceEpoch(0);
    final cmp = db.compareTo(da);
    return cmp != 0 ? cmp : b.id.compareTo(a.id);
  }

  Future<void> refreshInvoices() async {
    if (_token == null) return;
    try {
      final invoices = await _fetchAllInvoices();
      _set(state.copyWith(invoices: invoices));
      if (state.user != null) await _cacheInvoices(state.user!.id, invoices);
    } on ApiException catch (error) {
      await _expireSessionIfUnauthorized(error);
      rethrow;
    }
  }

  /// Fetches every page of the signed-in user's invoices so dashboard totals
  /// and counts are never silently limited to the first page (previously 50).
  Future<List<Invoice>> _fetchAllInvoices() async {
    const perPage = 100;
    const maxPages = 50; // 5,000 invoices guard; labels show real totals.
    final all = <Invoice>[];
    final seen = <int>{};
    var page = 1;
    var expectedTotal = 0;
    while (page <= maxPages) {
      final json = await _api.get(
        'invoices',
        token: _token,
        query: {'page': '$page', 'per_page': '$perPage'},
      );
      final items = _parseInvoices(json);
      expectedTotal = _asInt(json['total'], expectedTotal);
      for (final invoice in items) {
        if (seen.add(invoice.id)) all.add(invoice);
      }
      if (items.isEmpty || all.length >= expectedTotal) break;
      page++;
    }
    all.sort(_invoiceSort);
    return all;
  }

  // -------------------------------------------------------------------------
  // Leads, notifications, OCR telemetry
  // -------------------------------------------------------------------------

  Future<LeadResult> submitLead(LeadDraft draft) async {
    final mobile = normalizeMobile(draft.mobile);
    if (!isValidIranianMobile(mobile)) {
      throw ApiException(
        'invalid_mobile',
        'شماره تماس معتبر نیست؛ لطفاً شماره موبایل ۱۱ رقمی وارد کنید.',
      );
    }
    final payload = {...draft.toJson(), 'mobile': mobile};
    final json = await _api.post(
      'contact-requests',
      token: _token,
      body: payload,
    );
    return LeadResult(
      id: _asInt(json['id']),
      status: (json['status'] ?? 'pending').toString(),
      message:
          (json['message'] ??
                  'درخواست شما ثبت شد؛ همکاران ما پس از بررسی ارتباط می‌گیرند.')
              .toString(),
    );
  }

  /// Submit a user report to the report center (`POST /reports`).
  ///
  /// The server stamps user_id / status / timestamps; the client only sends
  /// the type, description, optional expected text, technical context, the
  /// optional screenshot and the explicit dataset-consent flag. Never include
  /// secrets or tokens in [technical]. Returns the new report id.
  Future<int> submitReport({
    required String errorType,
    required String description,
    String page = '',
    String expected = '',
    Map<String, dynamic>? technical,
    Object? ocrOutput,
    List<int>? imageBytes,
    String? imageFilename,
    String? imageMime,
    bool consentToDataset = false,
  }) async {
    final token = _token;
    if (token == null) {
      throw ApiException(
        'auth_required',
        'برای ثبت گزارش ابتدا وارد حساب کاربری شوید.',
        statusCode: 401,
      );
    }
    final desc = description.trim();
    if (desc.length < 3) {
      throw ApiException(
        'invalid_report',
        'توضیح مشکل را کامل‌تر بنویسید.',
        statusCode: 400,
      );
    }
    final body = <String, dynamic>{
      'error_type': errorType,
      'description': desc,
      'page': page.trim(),
      if (expected.trim().isNotEmpty) 'expected': expected.trim(),
      'consent_to_dataset': consentToDataset,
      if (technical != null && technical.isNotEmpty)
        'technical_json': technical,
      if (ocrOutput != null) 'ocr_output_json': ocrOutput,
    };
    final hasImage = imageBytes != null && imageBytes.isNotEmpty;
    final Map<String, dynamic> json;
    try {
      if (hasImage) {
        final fields = <String, String>{
          'error_type': errorType,
          'description': desc,
          'page': page.trim(),
          if (expected.trim().isNotEmpty) 'expected': expected.trim(),
          'consent_to_dataset': consentToDataset ? '1' : '0',
          if (technical != null && technical.isNotEmpty)
            'technical_json': jsonEncode(technical),
          if (ocrOutput != null) 'ocr_output_json': jsonEncode(ocrOutput),
        };
        json = await _api.postMultipart(
          'reports',
          fields: fields,
          fileBytes: imageBytes,
          filename: imageFilename ?? 'report.jpg',
          fileMime: imageMime,
          token: token,
        );
      } else {
        json = await _api.post(
          'reports',
          token: token,
          body: body,
          timeout: const Duration(seconds: 45),
        );
      }
    } on ApiException catch (error) {
      await _expireSessionIfUnauthorized(error);
      rethrow;
    }
    final id = _asInt(json['id']);
    if (id <= 0) {
      throw ApiException(
        'invalid_report',
        'پذیرش گزارش از طرف سرور تأیید نشد. لطفاً بعداً دوباره تلاش کنید.',
        statusCode: 500,
      );
    }
    return id;
  }

  /// Register an off-catalog size as a «سایز سفارشی» (SIZE-5).
  ///
  /// The server always stores it as `pending_review`; it is never an official
  /// catalog product. Returns the new custom-size id.
  Future<int> submitCustomSize(CustomSize customSize) async {
    final token = _token;
    if (token == null) {
      throw ApiException(
        'auth_required',
        'برای ثبت سایز سفارشی ابتدا وارد حساب کاربری خود شوید.',
        statusCode: 401,
      );
    }
    final errors = customSize.validate();
    if (errors.isNotEmpty) {
      throw ApiException('invalid_custom_size', errors.first, statusCode: 400);
    }
    final Map<String, dynamic> json;
    try {
      json = await _api.post(
        'custom-sizes',
        token: token,
        body: customSize.toJson(),
        timeout: const Duration(seconds: 45),
      );
    } on ApiException catch (error) {
      await _expireSessionIfUnauthorized(error);
      rethrow;
    }
    final id = _asInt(json['id']);
    if (id <= 0) {
      throw ApiException(
        'invalid_custom_size',
        'پذیرش سایز سفارشی از طرف سرور تأیید نشد.',
        statusCode: 500,
      );
    }
    return id;
  }

  Future<void> refreshNotifications() async {
    if (state.user == null) return;
    await _fetchNotificationsQuietly(state.user!.id);
  }

  Future<void> markNotificationRead(int id) async {
    final index = state.notifications.indexWhere((item) => item.id == id);
    if (index < 0 || state.notifications[index].isRead) return;
    final updated = [...state.notifications];
    final current = updated[index];
    updated[index] = AppNotification(
      id: current.id,
      title: current.title,
      body: current.body,
      type: current.type,
      readAt: DateTime.now(),
      createdAt: current.createdAt,
    );
    _set(state.copyWith(notifications: updated));
    if (state.user != null) {
      await _cacheNotifications(state.user!.id, updated);
    }
    if (_token == null) return;
    try {
      await _api.post('notifications/$id/read', token: _token, body: const {});
    } catch (_) {
      // Local read state is kept; server sync is best-effort.
    }
  }

  Future<void> logOcrJob({
    required String sourceType,
    required String engine,
    required String status,
    required double confidence,
    required int durationMs,
    int? itemsCount,
    String? textExcerpt,
    String? error,
  }) async {
    if (_token == null) return;
    try {
      await _api.post(
        'ocr/jobs',
        token: _token,
        body: {
          'source_type': sourceType,
          'engine': engine,
          'status': status,
          'confidence': confidence,
          'duration_ms': durationMs,
          if (itemsCount != null) 'items_count': itemsCount,
          if (textExcerpt != null && textExcerpt.isNotEmpty)
            'text_excerpt': textExcerpt.length > 400
                ? textExcerpt.substring(0, 400)
                : textExcerpt,
          if (error != null && error.isNotEmpty) 'error': error,
        },
        timeout: const Duration(seconds: 8),
      );
    } catch (_) {
      // Telemetry must never block invoice extraction.
    }
  }

  // -------------------------------------------------------------------------
  // Cached data helpers
  // -------------------------------------------------------------------------

  Future<_Bundled> _loadBundled() async {
    var config = const AppConfig();
    var brands = <Brand>[];
    final catalogs = <String, Catalog>{};
    var selected = 'iran-ettehad';
    try {
      final modelsRaw = jsonDecode(
        await rootBundle.loadString('assets/data/models_default.json'),
      );
      if (modelsRaw is Map) {
        config = AppConfig(
          models: ModelsConfig.fromJson(Map<String, dynamic>.from(modelsRaw)),
        );
      }
    } catch (_) {}
    try {
      final brandsRaw = jsonDecode(
        await rootBundle.loadString('assets/data/brands_default.json'),
      );
      if (brandsRaw is List) {
        brands = brandsRaw
            .map((item) => Brand.fromJson(_asMap(item)))
            .toList(growable: false);
        if (brands.isNotEmpty) selected = brands.first.slug;
      }
    } catch (_) {}
    for (final brand in brands) {
      try {
        final raw = await rootBundle.loadString(
          'assets/data/catalog.${brand.slug}.json',
        );
        final catalog = Catalog.fromJson(_asMap(jsonDecode(raw)));
        catalogs[brand.slug] = catalog;
      } catch (_) {
        // A brand without an extracted official list simply has no asset.
      }
    }
    if (brands.isEmpty) {
      try {
        final raw = await rootBundle.loadString(
          'assets/data/catalog.iran-ettehad.json',
        );
        final catalog = Catalog.fromJson(_asMap(jsonDecode(raw)));
        catalogs['iran-ettehad'] = catalog;
        brands = [
          Brand(
            id: 'iran-ettehad',
            slug: 'iran-ettehad',
            name: 'ایران اتصال',
            nameEn: 'Iran Ettehad',
            catalog: catalog.summary,
          ),
        ];
        selected = 'iran-ettehad';
      } catch (_) {}
    }
    return _Bundled(
      config: config,
      brands: brands,
      catalogs: catalogs,
      selectedBrand: selected,
    );
  }

  AppConfig _mergeFallbackConfig(AppConfig incoming) {
    final fallback = _fallbackConfig.models;
    final models = incoming.models;
    return AppConfig(
      appName: incoming.appName.trim().isEmpty
          ? 'پیش‌فاکتور'
          : incoming.appName,
      brandName: incoming.brandName,
      minAndroidApi: incoming.minAndroidApi,
      defaultCatalog: incoming.defaultCatalog.variantCount > 0
          ? incoming.defaultCatalog
          : _fallbackCatalogs['iran-ettehad']?.summary ??
                incoming.defaultCatalog,
      models: models.copyWith(
        ocr: models.ocr.isEmpty ? fallback.ocr : models.ocr,
        localAi: models.localAi.isEmpty ? fallback.localAi : models.localAi,
        remoteAi: models.remoteAi.enabled
            ? models.remoteAi
            : RemoteAiInfo(
                enabled: false,
                provider: models.remoteAi.provider,
                model: models.remoteAi.model,
              ),
      ),
      endpoints: {...incoming.endpoints},
    );
  }

  Future<void> _storeConfig(AppConfig config) =>
      _cache(_kConfig, config.toJson());

  AppConfig? _readConfig(String key) {
    final map = _readMap(key);
    if (map == null) return null;
    return _mergeFallbackConfig(AppConfig.fromJson(map));
  }

  List<Brand> _readBrands(String key) {
    final list = _readList(key);
    if (list == null) return const [];
    return list
        .map((item) => Brand.fromJson(_asMap(item)))
        .toList(growable: false);
  }

  Catalog? _readCatalog(String slug) {
    final map = _readMap(_kCatalogPrefix + slug);
    return map == null ? null : Catalog.fromJson(map);
  }

  AppUser? _readUser() {
    final map = _readMap(_kUser);
    return map == null ? null : AppUser.fromJson(map);
  }

  List<Invoice> _readInvoices(int userId) {
    final list = _readList('$_kInvoicesPrefix$userId');
    if (list == null) return const [];
    return list
        .map((item) => Invoice.fromJson(_asMap(item)))
        .toList(growable: false)
      ..sort(_invoiceSort);
  }

  List<AppNotification> _readNotifications(int userId) {
    final list = _readList('$_kNotificationsPrefix$userId');
    if (list == null) return const [];
    return list
        .map((item) => AppNotification.fromJson(_asMap(item)))
        .toList(growable: false);
  }

  Future<void> _cacheInvoices(int userId, List<Invoice> invoices) => _cache(
    '$_kInvoicesPrefix$userId',
    invoices.map(_invoiceToCacheJson).toList(),
  );

  Map<String, dynamic> _invoiceToCacheJson(Invoice invoice) => {
    'id': invoice.id,
    'number': invoice.number,
    'user_id': invoice.userId,
    'status': invoice.status,
    'currency': invoice.currency,
    'brand_id': invoice.brandId,
    'brand_name': invoice.brandName,
    'price_list_version': invoice.priceListVersion,
    'customer': invoice.customer.toJson(),
    'items': invoice.items.map((item) => item.toJson()).toList(),
    'subtotal': invoice.subtotal,
    'discount_value': invoice.discountValue,
    'discount_type': invoice.discountType,
    'discount_amount': invoice.discountAmount,
    'tax_percent': invoice.taxPercent,
    'tax_amount': invoice.taxAmount,
    'shipping': invoice.shipping,
    'total': invoice.total,
    'notes': invoice.notes,
    'valid_until': invoice.validUntil?.toIso8601String(),
    'source': invoice.source,
    'pdf_url': invoice.pdfUrl,
    'meta': invoice.meta,
    // Revision/lock metadata must survive a restart: the revision number is
    // printed on the PDF, the history sheet shows `is_current`, and
    // reviseInvoice() relies on root_invoice_id to drop superseded rows.
    'revision': invoice.revision,
    'root_invoice_id': invoice.rootInvoiceId,
    'supersedes_id': invoice.supersedesId,
    'is_current': invoice.isCurrent,
    'issued_at': invoice.issuedAt?.toIso8601String(),
    'locked_at': invoice.lockedAt?.toIso8601String(),
    'created_at': invoice.createdAt?.toIso8601String(),
    'updated_at': invoice.updatedAt?.toIso8601String(),
  };

  Future<void> _cacheNotifications(int userId, List<AppNotification> items) =>
      _cache(
        '$_kNotificationsPrefix$userId',
        items
            .map(
              (item) => {
                'id': item.id,
                'title': item.title,
                'body': item.body,
                'type': item.type,
                'read_at': item.readAt?.toIso8601String(),
                'created_at': item.createdAt?.toIso8601String(),
              },
            )
            .toList(),
      );

  Future<void> _cache(String key, Object value) async {
    try {
      await _prefs.setString(key, jsonEncode(value));
    } catch (_) {
      // Cache failures are non-fatal; the UI just loses offline history.
    }
  }

  Map<String, dynamic>? _readMap(String key) {
    final raw = _prefs.getString(key);
    if (raw == null || raw.isEmpty) return null;
    try {
      final decoded = jsonDecode(raw);
      return decoded is Map ? Map<String, dynamic>.from(decoded) : null;
    } catch (_) {
      return null;
    }
  }

  List<dynamic>? _readList(String key) {
    final raw = _prefs.getString(key);
    if (raw == null || raw.isEmpty) return null;
    try {
      final decoded = jsonDecode(raw);
      return decoded is List ? decoded : null;
    } catch (_) {
      return null;
    }
  }

  List<Brand> _parseBrands(Map<String, dynamic> json) {
    final raw = json['items'] ?? json['brands'] ?? json['data'] ?? json;
    if (raw is! List) return const [];
    return raw
        .map((item) => Brand.fromJson(_asMap(item)))
        .toList(growable: false);
  }

  List<Invoice> _parseInvoices(Map<String, dynamic> json) {
    final raw = json['items'] ?? json['invoices'] ?? json['data'] ?? const [];
    if (raw is! List) return const [];
    final invoices = raw
        .map((item) => Invoice.fromJson(_asMap(item)))
        .toList(growable: false);
    return invoices..sort(_invoiceSort);
  }

  @override
  void dispose() {
    _disposed = true;
    super.dispose();
  }
}
