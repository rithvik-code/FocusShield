import 'dart:convert';

import 'package:cryptography/cryptography.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:focusshield/services/entitlement_service.dart';

class _MemoryStore implements SecureTokenStore {
  final Map<String, String> data = {};

  @override
  Future<String?> read(String key) async => data[key];

  @override
  Future<void> write(String key, String value) async => data[key] = value;

  @override
  Future<void> delete(String key) async => data.remove(key);
}

String _b64Url(List<int> bytes) => base64Url.encode(bytes).replaceAll('=', '');

void main() {
  final algo = Ed25519();
  late SimpleKeyPair keyPair;
  late String publicKeyBase64;
  late DateTime now;

  setUpAll(() async {
    keyPair = await algo.newKeyPair();
    final publicKey = await keyPair.extractPublicKey();
    publicKeyBase64 = base64Encode(publicKey.bytes);
  });

  setUp(() {
    now = DateTime.utc(2026, 12, 7, 12);
  });

  Future<String> sign(Map<String, dynamic> payload) async {
    final bytes = utf8.encode(jsonEncode(payload));
    final signature = await algo.sign(bytes, keyPair: keyPair);
    return '${_b64Url(bytes)}.${_b64Url(signature.bytes)}';
  }

  Map<String, dynamic> activePayload() => {
        'v': 1,
        'sub': 'user-1',
        'platform': 'android',
        'productId': 'focusshield_unlock',
        'status': 'active',
        'issuedAt': now.millisecondsSinceEpoch,
        'originalTransactionId': 'GPA.1234',
        'kid': 'test-kid',
      };

  EntitlementService serviceWith(_MemoryStore store) => EntitlementService(
        store: store,
        publicKeyBase64: publicKeyBase64,
        clock: () => now,
      );

  test('a correctly signed active token unlocks and persists', () async {
    final store = _MemoryStore();
    final service = serviceWith(store);
    final token = await sign(activePayload());

    await service.activate(token, originalTransactionId: 'GPA.1234');

    expect(service.isUnlocked, isTrue);
    expect(store.data['entitlement_token'], token);
    expect(store.data['entitlement_original_tx'], 'GPA.1234');
  });

  test('reload from storage re-verifies the signature', () async {
    final store = _MemoryStore();
    final token = await sign(activePayload());
    await serviceWith(store).activate(token);

    final reloaded = serviceWith(store);
    await reloaded.load();

    expect(reloaded.isUnlocked, isTrue);
    expect(reloaded.token, token);
  });

  test('a tampered payload is rejected', () async {
    final store = _MemoryStore();
    final token = await sign(activePayload());
    final parts = token.split('.');

    final forged = {
      ...activePayload(),
      'productId': 'focusshield_unlock',
      'sub': 'attacker',
    };
    final forgedPayload = _b64Url(utf8.encode(jsonEncode(forged)));
    final tampered = '$forgedPayload.${parts[1]}';

    final service = serviceWith(store);
    expect(await service.verifyToken(tampered), isNull);

    await service.activate(tampered);
    expect(service.isUnlocked, isFalse);
  });

  test('a re-signed token for the wrong product is rejected', () async {
    final service = serviceWith(_MemoryStore());
    final token = await sign({...activePayload(), 'productId': 'someone_elses_product'});
    expect(await service.verifyToken(token), isNull);
  });

  test('non-active status does not unlock', () async {
    final service = serviceWith(_MemoryStore());
    final token = await sign({...activePayload(), 'status': 'refunded'});
    await service.activate(token);
    expect(service.isUnlocked, isFalse);
  });

  test('stays unlocked inside the grace window and downgrades after it', () async {
    final store = _MemoryStore();
    final token = await sign(activePayload());
    await serviceWith(store).activate(token);

    now = now.add(const Duration(days: 3));
    final withinGrace = serviceWith(store);
    await withinGrace.load();
    expect(withinGrace.isUnlocked, isTrue);

    now = now.add(const Duration(days: 5)); // 8 days since verification
    final expired = serviceWith(store);
    await expired.load();
    expect(expired.isUnlocked, isFalse);
    expect(expired.token, token, reason: 'token is kept so refresh can recover it');
  });

  test('refresh keeps the unlock when the backend is unreachable', () async {
    final store = _MemoryStore();
    final token = await sign(activePayload());
    final service = serviceWith(store);
    await service.activate(token);

    final result = await service.refreshFromBackend(() async => throw Exception('offline'));

    expect(result, isTrue);
    expect(service.isUnlocked, isTrue);
  });

  test('refresh downgrades when the backend reports no entitlement', () async {
    final store = _MemoryStore();
    final token = await sign(activePayload());
    final service = serviceWith(store);
    await service.activate(token);

    final result = await service.refreshFromBackend(() async => {'unlocked': false});

    expect(result, isFalse);
    expect(service.isUnlocked, isFalse);
    expect(store.data, isEmpty);
  });
}
