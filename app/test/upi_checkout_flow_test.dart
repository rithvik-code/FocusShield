import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:focusshield/providers/providers.dart';
import 'package:focusshield/screens/upi_checkout_screen.dart';
import 'package:focusshield/services/api_client.dart';
import 'package:focusshield/services/entitlement_service.dart';
import 'package:focusshield/services/upi_order_store.dart';

class _MemoryStore implements SecureTokenStore {
  final Map<String, String> data = {};

  @override
  Future<String?> read(String key) async => data[key];

  @override
  Future<void> write(String key, String value) async => data[key] = value;

  @override
  Future<void> delete(String key) async => data.remove(key);
}

class _FakeApi extends ApiClient {
  _FakeApi(this.nextOrder);

  UpiOrder nextOrder;
  UpiOrderStatus status = const UpiOrderStatus(status: 'pending');
  int createCalls = 0;
  int fetchCalls = 0;

  @override
  Future<UpiOrder?> createUpiOrder() async {
    createCalls++;
    return nextOrder;
  }

  @override
  Future<UpiOrderStatus?> fetchUpiOrder({
    required String orderId,
    required String claimToken,
  }) async {
    fetchCalls++;
    return status;
  }
}

UpiOrder _order({
  String reference = 'FS-TEST01',
  int ttlMinutes = 30,
  String? paymentLink,
}) {
  return UpiOrder(
    orderId: 'order-$reference',
    reference: reference,
    amountPaise: 19900,
    upiUri: 'upi://pay?pa=itzrithvik769@okaxis&am=199.00&tn=$reference',
    payeeVpa: 'itzrithvik769@okaxis',
    payeeName: 'FocusShield',
    claimToken: 'claim-secret-for-$reference',
    recoveryCode: 'ABCD-EFGH-JKLM-NPQR',
    paymentLink: paymentLink,
    expiresAt: DateTime.now()
        .add(Duration(minutes: ttlMinutes))
        .millisecondsSinceEpoch,
  );
}

Widget _screen({
  required _FakeApi api,
  required _MemoryStore memory,
}) {
  return ProviderScope(
    overrides: [
      apiClientProvider.overrideWithValue(api),
      upiOrderStoreProvider.overrideWithValue(UpiOrderStore(storage: memory)),
      entitlementServiceProvider
          .overrideWithValue(EntitlementService(store: memory)),
    ],
    child: const MaterialApp(home: UpiCheckoutScreen()),
  );
}

Future<void> _settle(WidgetTester tester) async {
  // Two pumps: one for the asynchronous store read, one for the resulting setState.
  await tester.pump();
  await tester.pump();
}

Future<void> _dispose(WidgetTester tester) async {
  // Cancel the 5s status timer before the test ends.
  await tester.pumpWidget(const SizedBox());
}

void main() {
  testWidgets('a new order is saved on the device and shown', (tester) async {
    tester.view.physicalSize = const Size(900, 1800);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);

    final memory = _MemoryStore();
    final api = _FakeApi(_order(reference: 'FS-TEST01'));
    await tester.pumpWidget(_screen(api: api, memory: memory));
    await _settle(tester);

    expect(find.text('FS-TEST01'), findsOneWidget);
    expect(find.text('itzrithvik769@okaxis'), findsOneWidget);
    // The recovery code must be visible so the buyer can keep it.
    expect(find.text('ABCD-EFGH-JKLM-NPQR'), findsOneWidget);
    expect(memory.data['upi_pending_order_v1'], contains('FS-TEST01'));
    expect(memory.data['upi_pending_order_v1'], contains('ABCD-EFGH-JKLM-NPQR'));

    await _dispose(tester);
  });

  testWidgets('a Razorpay link is offered when the server provides one',
      (tester) async {
    tester.view.physicalSize = const Size(900, 1800);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);

    final memory = _MemoryStore();
    final api = _FakeApi(_order(
      reference: 'FS-LINK01',
      paymentLink: 'https://rzp.io/i/abc123',
    ));

    await tester.pumpWidget(_screen(api: api, memory: memory));
    await _settle(tester);

    expect(find.textContaining('securely'), findsOneWidget);
    expect(find.textContaining('Confirmed automatically'), findsOneWidget);

    await _dispose(tester);
  });

  testWidgets('a saved order is resumed instead of creating a second one',
      (tester) async {
    tester.view.physicalSize = const Size(900, 1800);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);

    final memory = _MemoryStore();
    await UpiOrderStore(storage: memory).save(_order(reference: 'FS-SAVED1'));
    final api = _FakeApi(_order(reference: 'FS-NEW001'));

    await tester.pumpWidget(_screen(api: api, memory: memory));
    await _settle(tester);

    expect(api.createCalls, 0, reason: 'a pending order must never be replaced');
    expect(find.text('FS-SAVED1'), findsOneWidget);

    await _dispose(tester);
  });

  testWidgets('reopening after payment claims the unlock automatically',
      (tester) async {
    tester.view.physicalSize = const Size(900, 1800);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);

    final memory = _MemoryStore();
    await UpiOrderStore(storage: memory).save(_order(reference: 'FS-PAID01'));
    final api = _FakeApi(_order(reference: 'FS-PAID01'))
      ..status = const UpiOrderStatus(
        status: 'paid',
        token: 'signed.token',
        originalTransactionId: 'FS-PAID01',
      );

    await tester.pumpWidget(_screen(api: api, memory: memory));
    await _settle(tester);
    await tester.pump();

    expect(api.fetchCalls, greaterThanOrEqualTo(1));
    expect(find.text('Payment confirmed'), findsOneWidget);
    expect(memory.data['entitlement_token'], 'signed.token');
    expect(memory.data.containsKey('upi_pending_order_v1'), false,
        reason: 'a claimed order should not be resumed again');

    await _dispose(tester);
  });

  testWidgets('an order the server reports expired offers a fresh one',
      (tester) async {
    tester.view.physicalSize = const Size(900, 1800);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);

    final memory = _MemoryStore();
    await UpiOrderStore(storage: memory).save(_order(reference: 'FS-OLD001'));
    final api = _FakeApi(_order(reference: 'FS-NEW002'))
      ..status = const UpiOrderStatus(status: 'expired');

    await tester.pumpWidget(_screen(api: api, memory: memory));
    await _settle(tester);
    await tester.pump();

    expect(find.textContaining('expired'), findsOneWidget);
    expect(find.text('Start a new order'), findsOneWidget);
    expect(memory.data.containsKey('upi_pending_order_v1'), false);

    await _dispose(tester);
  });

  testWidgets('an order the server has forgotten is replaced, not polled forever',
      (tester) async {
    tester.view.physicalSize = const Size(900, 1800);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);

    final memory = _MemoryStore();
    await UpiOrderStore(storage: memory).save(_order(reference: 'FS-GONE01'));
    final api = _FakeApi(_order(reference: 'FS-NEW003'))
      ..status = const UpiOrderStatus(status: 'forgotten');

    await tester.pumpWidget(_screen(api: api, memory: memory));
    await _settle(tester);
    await tester.pump();

    expect(api.createCalls, 1);
    expect(find.text('FS-NEW003'), findsOneWidget);

    await _dispose(tester);
  });

  testWidgets('a locally expired order is checked with the server before it is dropped',
      (tester) async {
    tester.view.physicalSize = const Size(900, 1800);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);

    final memory = _MemoryStore();
    await UpiOrderStore(storage: memory)
        .save(_order(reference: 'FS-DEAD01', ttlMinutes: -1));
    final api = _FakeApi(_order(reference: 'FS-FRESH1'));

    await tester.pumpWidget(_screen(api: api, memory: memory));
    await _settle(tester);

    // Paying just before the TTL must not throw the order away.
    expect(api.createCalls, 0);
    expect(api.fetchCalls, greaterThanOrEqualTo(1));
    expect(find.text('FS-DEAD01'), findsOneWidget);

    await _dispose(tester);
  });

  testWidgets('a late payment on an expired saved order still unlocks',
      (tester) async {
    tester.view.physicalSize = const Size(900, 1800);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);

    final memory = _MemoryStore();
    await UpiOrderStore(storage: memory)
        .save(_order(reference: 'FS-LATE01', ttlMinutes: -1));
    final api = _FakeApi(_order(reference: 'FS-LATE01'))
      ..status = const UpiOrderStatus(
        status: 'paid',
        token: 'signed.token',
        originalTransactionId: 'FS-LATE01',
      );

    await tester.pumpWidget(_screen(api: api, memory: memory));
    await _settle(tester);
    await tester.pump();

    expect(find.text('Payment confirmed'), findsOneWidget);
    expect(memory.data['entitlement_token'], 'signed.token');

    await _dispose(tester);
  });
}
