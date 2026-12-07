import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:focusshield/data/db.dart';
import 'package:focusshield/providers/providers.dart';
import 'package:focusshield/screens/home_screen.dart';
import 'package:focusshield/services/api_client.dart';
import 'package:focusshield/services/blocklist_service.dart';
import 'package:focusshield/services/entitlement_service.dart';
import 'package:focusshield/services/upi_order_store.dart';
import 'package:focusshield/widgets/pro_badge.dart';
import 'package:shared_preferences/shared_preferences.dart';

class _MemoryStore implements SecureTokenStore {
  final Map<String, String> data = {};

  @override
  Future<String?> read(String key) async => data[key];

  @override
  Future<void> write(String key, String value) async => data[key] = value;

  @override
  Future<void> delete(String key) async => data.remove(key);
}

/// Home's only real I/O on launch is the blocklist; the claim must not depend
/// on it.
class _FakeBlocklist extends BlocklistService {
  _FakeBlocklist() : super(api: ApiClient(), db: AppDatabase.instance);

  @override
  Future<int> hostCount() async => 42;

  @override
  Future<List<String>> loadHosts() async => const [];
}

class _FakeApi extends ApiClient {
  _FakeApi(this.status);

  final UpiOrderStatus? status;
  int fetches = 0;

  @override
  Future<UpiOrderStatus?> fetchUpiOrder({
    required String orderId,
    required String claimToken,
  }) async {
    fetches++;
    return status;
  }
}

/// Signature verification is exercised by entitlement_service_test. This fake
/// keeps the widget test about the launch wiring: order -> fetch -> activate.
/// (Real Ed25519 verification does not complete inside the widget-test zone.)
class _FakeEntitlement extends EntitlementService {
  _FakeEntitlement({required this.memory}) : super(store: memory);

  final _MemoryStore memory;
  bool _unlocked = false;
  String? activatedToken;

  @override
  bool get isUnlocked => _unlocked;

  @override
  Future<void> load() async {
    _unlocked = memory.data.containsKey('entitlement_token');
  }

  @override
  Future<void> activate(String token, {String? originalTransactionId}) async {
    activatedToken = token;
    memory.data['entitlement_token'] = token;
    _unlocked = true;
  }
}

UpiOrder _order({String reference = 'FS-LAUNCH'}) => UpiOrder(
      orderId: 'order-$reference',
      reference: reference,
      amountPaise: 19900,
      upiUri: 'upi://pay?pa=itzrithvik769@okaxis&am=199.00&tn=$reference',
      payeeVpa: 'itzrithvik769@okaxis',
      payeeName: 'FocusShield',
      claimToken: 'claim-$reference',
      expiresAt: DateTime.now()
          .add(const Duration(minutes: 30))
          .millisecondsSinceEpoch,
    );

Future<void> _pumpHome(
  WidgetTester tester, {
  required _MemoryStore memory,
  required _FakeApi api,
}) async {
  tester.view.physicalSize = const Size(900, 2000);
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.reset);
  await tester.pumpWidget(
    ProviderScope(
      overrides: [
        apiClientProvider.overrideWithValue(api),
        upiOrderStoreProvider
            .overrideWithValue(UpiOrderStore(storage: memory)),
        blocklistServiceProvider.overrideWithValue(_FakeBlocklist()),
        entitlementServiceProvider
            .overrideWithValue(_FakeEntitlement(memory: memory)),
      ],
      child: const MaterialApp(home: HomeScreen()),
    ),
  );
  // The saved-order read and claim are two async hops plus a provider rebuild.
  for (var i = 0; i < 12; i++) {
    await tester.pump(const Duration(milliseconds: 50));
  }
}

void main() {
  testWidgets('a paid order unlocks on app open, without visiting checkout',
      (tester) async {
    SharedPreferences.setMockInitialValues({'pro_celebrated_v1': true});
    final memory = _MemoryStore();
    final api = _FakeApi(const UpiOrderStatus(
      status: 'paid',
      token: 'signed.token',
      originalTransactionId: 'FS-LAUNCH',
    ));
    await UpiOrderStore(storage: memory).save(_order());

    await _pumpHome(tester, memory: memory, api: api);

    expect(api.fetches, 1);
    expect(memory.data['entitlement_token'], 'signed.token');
    expect(memory.data.containsKey('upi_pending_order_v1'), isFalse,
        reason: 'a claimed order is not left pending');
    // App-bar badge plus the Pro card both carry the mark.
    expect(find.byType(ProBadge), findsAtLeastNWidgets(1));
    expect(find.text('Unlock FocusShield'), findsNothing,
        reason: 'the paid app must not still show the buy card');
  });

  testWidgets('an unpaid order does not unlock anything on open',
      (tester) async {
    SharedPreferences.setMockInitialValues({'pro_celebrated_v1': true});
    final memory = _MemoryStore();
    final api = _FakeApi(const UpiOrderStatus(status: 'pending'));
    await UpiOrderStore(storage: memory).save(_order());

    await _pumpHome(tester, memory: memory, api: api);

    expect(api.fetches, 1);
    expect(memory.data.containsKey('entitlement_token'), isFalse);
    expect(memory.data.containsKey('upi_pending_order_v1'), isTrue,
        reason: 'the order is kept so checkout can resume polling');
    expect(find.byType(ProBadge), findsNothing);
    expect(find.text('Unlock FocusShield'), findsOneWidget);
  });
}
