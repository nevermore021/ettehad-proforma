import 'dart:convert';

import 'package:cryptography/cryptography.dart';

import '../models/models.dart';
import 'update_exception.dart';

/// Raw Ed25519 production public key (32 bytes, base64) pinned in the app.
///
/// The private key lives outside the repository (`manifest-signing-key.pem`)
/// and is never shipped. Release tooling signs the canonical JSON manifest;
/// the app verifies the signature before trusting any version, URL, size,
/// hash or note from the server.
const String kProductionManifestPublicKey =
    'o05fSw4lUa1/xwO3fIu3eVlSM7XXCYux4KiFTGg8kOc=';

/// Pinned manifest verification key. Overridable at build time with
/// `--dart-define=AZIN_MANIFEST_PUBLIC_KEY=<base64 raw 32 bytes>` for test
/// builds; tests may also inject [UpdateManifestVerifier] directly.
const String kManifestPublicKey = String.fromEnvironment(
  'AZIN_MANIFEST_PUBLIC_KEY',
  defaultValue: kProductionManifestPublicKey,
);

/// Verifies signed update manifests (V5 contract).
///
/// Rules:
/// * When a signature envelope is present, all three fields
///   (`signature`, `signature_algorithm`, `signed_payload`) are required,
///   the algorithm must be `ed25519`, and the signature must verify over the
///   exact UTF-8 bytes of `signed_payload`.
/// * The signed payload is the **only** source of offer/download fields; the
///   outer `latest` object is never trusted for those values.
/// * A partial/broken envelope is always rejected (never downgraded).
/// * An unsigned legacy manifest is accepted only when [allowUnsigned] is
///   true (debug/tests). Release builds default to requiring signatures in
///   [UpdateService].
class UpdateManifestVerifier {
  UpdateManifestVerifier({String? publicKeyBase64})
    : publicKeyBase64 = (publicKeyBase64 ?? kManifestPublicKey).trim();

  final String publicKeyBase64;

  static const String supportedAlgorithm = 'ed25519';

  Future<UpdateInfo> verifyLatest(
    Map<String, dynamic> latest, {
    required bool allowUnsigned,
  }) async {
    final signatureRaw = latest['signature'];
    final algorithmRaw = latest['signature_algorithm'];
    final payloadRaw = latest['signed_payload'];
    final hasSignatureValue =
        signatureRaw is String && signatureRaw.trim().isNotEmpty;
    final hasAlgorithmValue =
        algorithmRaw is String && algorithmRaw.trim().isNotEmpty;
    final hasPayloadValue =
        payloadRaw is String && payloadRaw.trim().isNotEmpty;
    final hasAnyEnvelope =
        latest.containsKey('signature') ||
        latest.containsKey('signature_algorithm') ||
        latest.containsKey('signed_payload');

    if (!hasAnyEnvelope) {
      if (allowUnsigned) {
        return UpdateInfo.fromJson(latest);
      }
      throw UpdateException(
        'مانیفست به‌روزرسانی امضای دیجیتال ندارد؛ برای امنیت، به‌روزرسانی پذیرفته نشد.',
      );
    }

    if (!hasSignatureValue || !hasAlgorithmValue || !hasPayloadValue) {
      throw UpdateException(
        'پوشش امضای مانیفست به‌روزرسانی ناقص است؛ به‌روزرسانی پذیرفته نشد.',
      );
    }
    if (algorithmRaw.trim().toLowerCase() != supportedAlgorithm) {
      throw UpdateException(
        'الگوریتم امضای مانیفست پشتیبانی نمی‌شود؛ به‌روزرسانی پذیرفته نشد.',
      );
    }

    final List<int> signatureBytes;
    final List<int> publicKeyBytes;
    try {
      signatureBytes = base64Decode(signatureRaw.trim());
      publicKeyBytes = base64Decode(publicKeyBase64);
    } on FormatException {
      throw UpdateException(
        'امضای دیجیتال یا کلید عمومی مانیفست قالب معتبری ندارد؛ به‌روزرسانی پذیرفته نشد.',
      );
    }
    if (publicKeyBytes.length != 32) {
      throw UpdateException(
        'کلید عمومی تأیید مانیفست معتبر نیست؛ به‌روزرسانی پذیرفته نشد.',
      );
    }
    if (signatureBytes.length != 64) {
      throw UpdateException(
        'امضای دیجیتال مانیفست معتبر نیست؛ برای امنیت، به‌روزرسانی متوقف شد.',
      );
    }

    bool valid;
    try {
      valid = await Ed25519().verify(
        utf8.encode(payloadRaw),
        signature: Signature(
          signatureBytes,
          publicKey: SimplePublicKey(publicKeyBytes, type: KeyPairType.ed25519),
        ),
      );
    } catch (_) {
      valid = false;
    }
    if (!valid) {
      throw UpdateException(
        'امضای دیجیتال مانیفست معتبر نیست؛ برای امنیت، به‌روزرسانی متوقف شد.',
      );
    }

    final Object? decoded;
    try {
      decoded = jsonDecode(payloadRaw);
    } on FormatException {
      throw UpdateException(
        'متن امضاشدهٔ مانیفست ساختار معتبری ندارد؛ به‌روزرسانی پذیرفته نشد.',
      );
    }
    if (decoded is! Map) {
      throw UpdateException(
        'متن امضاشدهٔ مانیفست ساختار معتبری ندارد؛ به‌روزرسانی پذیرفته نشد.',
      );
    }
    final signed = Map<String, dynamic>.from(decoded);
    final info = UpdateInfo.fromJson(signed);
    if (info.version.trim().isEmpty || info.effectiveVersionCode <= 0) {
      throw UpdateException(
        'اطلاعات نسخه در متن امضاشدهٔ مانیفست ناقص است؛ به‌روزرسانی پذیرفته نشد.',
      );
    }
    return info;
  }
}
