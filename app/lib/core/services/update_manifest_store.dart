import 'dart:convert';

import 'package:shared_preferences/shared_preferences.dart';

/// Persistence for the last **verified signed** update manifest.
///
/// The stored envelope is re-verified with the pinned public key on every
/// load, so tampering with local storage cannot forge a mandatory policy.
abstract class UpdateManifestStore {
  Future<void> save(Map<String, dynamic> envelope);
  Future<Map<String, dynamic>?> load();
  Future<void> clear();
}

class SharedPreferencesUpdateManifestStore implements UpdateManifestStore {
  SharedPreferencesUpdateManifestStore(this._prefs);

  final SharedPreferences _prefs;

  static const String storageKey = 'azin_update_verified_manifest_v1';

  @override
  Future<void> save(Map<String, dynamic> envelope) async {
    await _prefs.setString(storageKey, jsonEncode(envelope));
  }

  @override
  Future<Map<String, dynamic>?> load() async {
    final raw = _prefs.getString(storageKey);
    if (raw == null || raw.trim().isEmpty) return null;
    try {
      final decoded = jsonDecode(raw);
      if (decoded is Map) return Map<String, dynamic>.from(decoded);
    } catch (_) {
      // Corrupt cache is treated as absent; the server/error path decides.
    }
    return null;
  }

  @override
  Future<void> clear() async {
    await _prefs.remove(storageKey);
  }
}
