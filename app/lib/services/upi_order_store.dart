import 'dart:convert';

import 'entitlement_service.dart';
import 'api_client.dart';

/// Keeps the buyer's pending direct-UPI order on the device.
///
/// The claim token is the only proof of ownership of an order, so it lives in
/// secure storage rather than preferences. Persisting it means a buyer who pays
/// and then closes (or is killed out of) the app can reopen checkout and claim
/// the unlock instead of paying twice.
class UpiOrderStore {
  UpiOrderStore({SecureTokenStore? storage})
      : _storage = storage ?? KeychainTokenStore();

  final SecureTokenStore _storage;

  static const _key = 'upi_pending_order_v1';

  Future<UpiOrder?> load() async {
    final raw = await _storage.read(_key);
    if (raw == null || raw.isEmpty) return null;
    try {
      final json = jsonDecode(raw);
      if (json is! Map<String, dynamic>) return null;
      return UpiOrder.fromJson(json);
    } catch (_) {
      // Corrupt or from an older shape: drop it rather than block checkout.
      await _storage.delete(_key);
      return null;
    }
  }

  Future<void> save(UpiOrder order) async {
    await _storage.write(_key, jsonEncode(order.toJson()));
  }

  Future<void> clear() async {
    await _storage.delete(_key);
  }
}
