import 'dart:convert';

import 'package:flutter/services.dart';

/// Loads the signed bootstrap policy bundled with the app. Used only when the
/// server is unreachable and no cached server-signed manifest exists. The
/// caller re-verifies the signature with the pinned public key; this function
/// only reads the asset.
Future<Map<String, dynamic>?> loadBundledUpdateManifest() async {
  try {
    final raw = await rootBundle.loadString(
      'assets/update/bootstrap_manifest.json',
    );
    final decoded = jsonDecode(raw);
    if (decoded is Map) return Map<String, dynamic>.from(decoded);
  } catch (_) {
    // Missing/corrupt bundled asset is treated as absent; release startup then
    // fails closed on the error screen.
  }
  return null;
}
