import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'api/api_client.dart';
import 'models/models.dart';
import 'services/ai_service.dart';
import 'services/invoice_pdf_service.dart';
import 'services/model_manager.dart';
import 'services/ocr_service.dart';
import 'services/pdf_import_service.dart';
import 'services/scan_history_store.dart';
import 'services/scan_service.dart';
import 'services/update_service.dart';
import 'services/update_manifest_store.dart';
import 'services/update_bootstrap.dart';
import 'state/app_controller.dart';
import 'state/app_state.dart';
import 'storage/token_store.dart';

/// Overridden in `main()` with the real SharedPreferences instance and in
/// tests with an in-memory instance.
final sharedPreferencesProvider = Provider<SharedPreferences>(
  (ref) =>
      throw UnimplementedError('sharedPreferencesProvider must be overridden'),
);

final tokenStoreProvider = Provider<TokenStore>((ref) => SecureTokenStore());

final apiClientProvider = Provider<AzinApi>((ref) {
  final api = AzinApi();
  ref.onDispose(api.close);
  return api;
});

final appControllerProvider = StateNotifierProvider<AppController, AppState>((
  ref,
) {
  return AppController(
    api: ref.watch(apiClientProvider),
    prefs: ref.watch(sharedPreferencesProvider),
    tokenStore: ref.watch(tokenStoreProvider),
  );
});

/// On-device model manager. The bundled model metadata seeds the list before
/// the first network sync; server config is merged in when available.
final modelManagerProvider =
    StateNotifierProvider<ModelManager, ModelManagerState>((ref) {
      final manager = ModelManager(prefs: ref.watch(sharedPreferencesProvider));
      Future<void>.microtask(manager.loadDefaults);
      ref.listen(
        appControllerProvider.select((state) => state.config.models),
        (previous, next) => manager.syncModels(next),
      );
      return manager;
    });

final ocrServiceProvider = Provider<OcrService>((ref) {
  return OcrService(models: ref.watch(modelManagerProvider.notifier));
});

final pdfImportServiceProvider = Provider<PdfImportService>((ref) {
  return PdfImportService(ocr: ref.watch(ocrServiceProvider));
});

final remoteAiServiceProvider = Provider<RemoteAiService>((ref) {
  return RemoteAiService(
    api: ref.watch(apiClientProvider),
    tokenProvider: () => ref.read(appControllerProvider.notifier).token,
  );
});

final localAiServiceProvider = Provider<LocalAiService>((ref) {
  return LocalAiService(models: ref.watch(modelManagerProvider.notifier));
});

final scanServiceProvider = Provider<ScanService>((ref) {
  return ScanService(
    ocr: ref.watch(ocrServiceProvider),
    pdf: ref.watch(pdfImportServiceProvider),
    remoteAi: ref.watch(remoteAiServiceProvider),
    localAi: ref.watch(localAiServiceProvider),
    models: ref.watch(modelManagerProvider.notifier),
  );
});

/// Persistent scan history, scoped to the signed-in user (id 0 = guest).
///
/// Methods take an optional `userId`; when omitted they use the current
/// authenticated user from [appControllerProvider]. Tests override this
/// provider with `ScanHistoryStore(supportDirProvider: ...)` or construct the
/// store directly with a temp directory.
final scanHistoryStoreProvider = Provider<ScanHistoryStore>((ref) {
  return ScanHistoryStore(
    userIdProvider: () => ref.read(appControllerProvider).user?.id ?? 0,
  );
});

final invoicePdfServiceProvider = Provider<InvoicePdfService>(
  (ref) => InvoicePdfService(),
);

final updateServiceProvider = Provider<UpdateService>((ref) {
  return UpdateService(
    api: ref.watch(apiClientProvider),
    manifestStore: SharedPreferencesUpdateManifestStore(
      ref.watch(sharedPreferencesProvider),
    ),
    bootstrapManifestLoader: loadBundledUpdateManifest,
  );
});

final updateControllerProvider =
    StateNotifierProvider<UpdateController, UpdateUiState>((ref) {
      return UpdateController(ref.watch(updateServiceProvider));
    });

/// Convenience read for a selected brand; falls back to the first brand with a
/// verified list. Shared by home, catalog, editor and PDF generation.
Brand? brandForSlug(List<Brand> brands, String slug) {
  for (final brand in brands) {
    if (brand.slug == slug) return brand;
  }
  return null;
}
