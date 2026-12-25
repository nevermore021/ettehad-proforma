import '../models/models.dart';

class OtpStart {
  const OtpStart({
    required this.requestId,
    required this.expiresIn,
    required this.message,
    this.emailSent = false,
    this.telegramSent = false,
  });

  final int requestId;
  final int expiresIn;
  final String message;
  final bool emailSent;
  final bool telegramSent;
}

class LeadResult {
  const LeadResult({
    required this.id,
    required this.status,
    required this.message,
  });

  final int id;
  final String status;
  final String message;
}

class AppState {
  const AppState({
    this.booting = true,
    this.refreshing = false,
    this.offline = false,
    this.config = const AppConfig(),
    this.user,
    this.brands = const [],
    this.catalogs = const {},
    this.selectedBrand = 'iran-ettehad',
    this.invoices = const [],
    this.notifications = const [],
    this.errorMessage,
    this.lastSync,
    this.pendingInvoiceCount = 0,
    this.syncingPending = false,
  });

  final bool booting;
  final bool refreshing;
  final bool offline;
  final AppConfig config;
  final AppUser? user;
  final List<Brand> brands;
  final Map<String, Catalog> catalogs;
  final String selectedBrand;
  final List<Invoice> invoices;
  final List<AppNotification> notifications;
  final String? errorMessage;
  final DateTime? lastSync;

  /// Documents saved on the device while offline and not yet accepted by the
  /// server. They are re-sent automatically once a refresh succeeds.
  final int pendingInvoiceCount;

  /// True while the pending queue is being uploaded.
  final bool syncingPending;

  bool get isSignedIn => user != null;
  bool get isGuest => user == null;
  bool get hasCatalogData => catalogs.values.any((c) => !c.isEmpty);

  Brand? get activeBrand {
    for (final brand in brands) {
      if (brand.slug == selectedBrand) return brand;
    }
    return brands.isEmpty ? null : brands.first;
  }

  Catalog? get activeCatalog => catalogs[selectedBrand];

  List<Brand> get brandsWithPrices =>
      brands.where((brand) => brand.hasPriceList).toList(growable: false);

  int get unreadNotifications =>
      notifications.where((notification) => !notification.isRead).length;

  int get issuedInvoiceCount =>
      invoices.where((invoice) => !invoice.isDraft).length;

  int get totalInvoiceValue => invoices
      .where((invoice) => !invoice.isDraft)
      .fold(0, (sum, invoice) => sum + invoice.total);

  AppState copyWith({
    bool? booting,
    bool? refreshing,
    bool? offline,
    AppConfig? config,
    AppUser? user,
    bool clearUser = false,
    List<Brand>? brands,
    Map<String, Catalog>? catalogs,
    String? selectedBrand,
    List<Invoice>? invoices,
    List<AppNotification>? notifications,
    String? errorMessage,
    bool clearError = false,
    DateTime? lastSync,
    int? pendingInvoiceCount,
    bool? syncingPending,
  }) => AppState(
    booting: booting ?? this.booting,
    refreshing: refreshing ?? this.refreshing,
    offline: offline ?? this.offline,
    config: config ?? this.config,
    user: clearUser ? null : (user ?? this.user),
    brands: brands ?? this.brands,
    catalogs: catalogs ?? this.catalogs,
    selectedBrand: selectedBrand ?? this.selectedBrand,
    invoices: invoices ?? this.invoices,
    notifications: notifications ?? this.notifications,
    errorMessage: clearError ? null : (errorMessage ?? this.errorMessage),
    lastSync: lastSync ?? this.lastSync,
    pendingInvoiceCount: pendingInvoiceCount ?? this.pendingInvoiceCount,
    syncingPending: syncingPending ?? this.syncingPending,
  );
}
