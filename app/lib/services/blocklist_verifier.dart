import 'dart:convert';
import 'dart:typed_data';

import 'package:crypto/crypto.dart' as crypto;
import 'package:cryptography/cryptography.dart';

import '../core/config.dart';

/// Verifies signed blocklist bundles.
///
/// The backend signs the canonical string `"<version>\n<sha256>"` with the same
/// Ed25519 key used for entitlement tokens, so the app can reject a tampered
/// list even if it is served over a compromised connection.
class BlocklistVerifier {
  BlocklistVerifier({String? publicKeyBase64})
      : _publicKeyBase64 = publicKeyBase64 ?? AppConfig.entitlementPublicKeyBase64;

  final String _publicKeyBase64;

  Future<bool> verify({
    required String version,
    required String data,
    required String expectedSha256,
    required String signatureB64Url,
  }) async {
    try {
      final digest = crypto.sha256.convert(utf8.encode(data)).toString();
      if (digest != expectedSha256) return false;

      final publicKeyBytes = base64Decode(_publicKeyBase64);
      if (publicKeyBytes.length != 32) return false;

      final signatureBytes = _b64UrlDecode(signatureB64Url);
      if (signatureBytes.length != 64) return false;

      final publicKey = SimplePublicKey(publicKeyBytes, type: KeyPairType.ed25519);
      return await Ed25519().verify(
        utf8.encode('$version\n$expectedSha256'),
        signature: Signature(signatureBytes, publicKey: publicKey),
      );
    } catch (_) {
      return false;
    }
  }

  Uint8List _b64UrlDecode(String value) {
    var padded = value.replaceAll('-', '+').replaceAll('_', '/');
    while (padded.length % 4 != 0) {
      padded += '=';
    }
    return base64Decode(padded);
  }
}
