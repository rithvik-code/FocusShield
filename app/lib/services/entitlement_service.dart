import 'dart:convert';
import 'dart:typed_data';

import 'package:cryptography/cryptography.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';

import '../core/config.dart';

/// Minimal key/value store so tests can run without the platform keychain.
abstract class SecureTokenStore {
  Future<String?> read(String key);
  Future<void> write(String key, String value);
  Future<void> delete(String key);
}

class KeychainTokenStore implements SecureTokenStore {
  KeychainTokenStore({FlutterSecureStorage? storage})
      : _storage = storage ?? const FlutterSecureStorage();

  final FlutterSecureStorage _storage;

  @override
  Future<String?> read(String key) => _storage.read(key: key);

  @override
  Future<void> write(String key, String value) => _storage.write(key: key, value: value);

  @override
  Future<void> delete(String key) => _storage.delete(key: key);
}

/// Single source of truth for the unlocked state.
///
/// Verification rules:
///  - A locally stored token is verified with the embedded Ed25519 public key.
///  - Tokens are re-verified against the backend on launch / restore.
///  - An offline grace window (7 days) keeps the app unlocked if the backend
///    cannot be reached, after which it gracefully downgrades.
class EntitlementService {
  EntitlementService({
    SecureTokenStore? store,
    String? publicKeyBase64,
    DateTime Function()? clock,
  })  : _store = store ?? KeychainTokenStore(),
        _publicKeyBase64 = publicKeyBase64 ?? AppConfig.entitlementPublicKeyBase64,
        _now = clock ?? DateTime.now;

  final SecureTokenStore _store;
  final String _publicKeyBase64;
  final DateTime Function() _now;

  static const _kToken = 'entitlement_token';
  static const _kLastVerified = 'entitlement_last_verified_ms';
  static const _kOriginalTx = 'entitlement_original_tx';

  bool _unlocked = false;
  String? _token;
  DateTime? _lastVerifiedAt;
  String? _originalTransactionId;

  bool get isUnlocked => _unlocked;
  String? get token => _token;
  DateTime? get lastVerifiedAt => _lastVerifiedAt;
  String? get originalTransactionId => _originalTransactionId;

  Future<void> load() async {
    _token = await _store.read(_kToken);
    final lv = await _store.read(_kLastVerified);
    _lastVerifiedAt = lv == null ? null : DateTime.fromMillisecondsSinceEpoch(int.parse(lv));
    _originalTransactionId = await _store.read(_kOriginalTx);
    await _recomputeUnlocked();
  }

  Future<void> _recomputeUnlocked() async {
    final token = _token;
    if (token == null) {
      _unlocked = false;
      return;
    }
    final payload = await verifyToken(token);
    if (payload == null || payload['status'] != 'active') {
      _unlocked = false;
      return;
    }
    final verified = _lastVerifiedAt;
    if (verified != null && _now().difference(verified) > AppConfig.offlineGrace) {
      // Grace expired: downgrade until the backend confirms again.
      _unlocked = false;
      return;
    }
    _unlocked = true;
  }

  /// Verifies the signature and shape of a token. Exposed for tests.
  Future<Map<String, dynamic>?> verifyToken(String token) async {
    try {
      final parts = token.split('.');
      if (parts.length != 2) return null;
      final payloadBytes = _b64UrlDecode(parts[0]);
      final sigBytes = _b64UrlDecode(parts[1]);
      final pubBytes = base64Decode(_publicKeyBase64);
      if (pubBytes.length != 32) return null;

      final algo = Ed25519();
      final publicKey = SimplePublicKey(pubBytes, type: KeyPairType.ed25519);
      final signature = Signature(sigBytes, publicKey: publicKey);
      if (!await algo.verify(payloadBytes, signature: signature)) return null;

      final json = jsonDecode(utf8.decode(payloadBytes));
      if (json is! Map<String, dynamic>) return null;
      if (json['v'] != 1) return null;
      if (json['productId'] != AppConfig.productId) return null;
      return json;
    } catch (_) {
      return null;
    }
  }

  /// Called after a successful backend verification. Stores token + timestamp.
  Future<void> activate(String token, {String? originalTransactionId}) async {
    _token = token;
    _lastVerifiedAt = _now();
    _originalTransactionId = originalTransactionId ?? _originalTransactionId;
    await _store.write(_kToken, token);
    await _store.write(_kLastVerified, _lastVerifiedAt!.millisecondsSinceEpoch.toString());
    if (_originalTransactionId != null) {
      await _store.write(_kOriginalTx, _originalTransactionId!);
    }
    await _recomputeUnlocked();
  }

  /// Re-verify against backend; updates the grace timestamp on success.
  /// Returns true if unlocked after.
  Future<bool> refreshFromBackend(Future<Map<String, dynamic>?> Function() backendCall) async {
    try {
      final res = await backendCall();
      if (res != null && res['unlocked'] == true && res['token'] is String) {
        await activate(
          res['token'] as String,
          originalTransactionId: res['originalTransactionId'] as String?,
        );
        return true;
      }
      // Backend says not unlocked -> revoke.
      await revoke();
      return false;
    } catch (_) {
      // Network/transport failure: keep current state within grace.
      await _recomputeUnlocked();
      return _unlocked;
    }
  }

  Future<void> revoke() async {
    _token = null;
    _lastVerifiedAt = null;
    _originalTransactionId = null;
    _unlocked = false;
    await _store.delete(_kToken);
    await _store.delete(_kLastVerified);
    await _store.delete(_kOriginalTx);
  }

  Future<void> setLastVerifiedNow() async {
    _lastVerifiedAt = _now();
    await _store.write(_kLastVerified, _lastVerifiedAt!.millisecondsSinceEpoch.toString());
    await _recomputeUnlocked();
  }

  Uint8List _b64UrlDecode(String s) {
    var b64 = s.replaceAll('-', '+').replaceAll('_', '/');
    while (b64.length % 4 != 0) {
      b64 += '=';
    }
    return base64Decode(b64);
  }
}
