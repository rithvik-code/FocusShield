import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:focusshield/services/entitlement_service.dart';
import 'package:focusshield/services/purchase_service.dart';
import 'package:focusshield/widgets/checkout_panel.dart';

class _MemoryStore implements SecureTokenStore {
  final Map<String, String> data = {};

  @override
  Future<String?> read(String key) async => data[key];

  @override
  Future<void> write(String key, String value) async => data[key] = value;

  @override
  Future<void> delete(String key) async => data.remove(key);
}

/// Stands in for the store so the panel's states can be driven directly.
class _FakePurchaseService extends PurchaseService {
  _FakePurchaseService(PurchaseState initial)
      : super(
          entitlement: EntitlementService(store: _MemoryStore()),
          backendVerify: ({
            required platform,
            required productId,
            required purchaseToken,
            originalTransactionId,
          }) async =>
              null,
        ) {
    state.value = initial;
  }

  int buyCalls = 0;
  int restoreCalls = 0;

  @override
  Future<void> init() async {}

  @override
  Future<void> buy() async => buyCalls++;

  @override
  Future<void> restore() async => restoreCalls++;
}

Widget _panel(
  PurchaseService service, {
  VoidCallback? onContinue,
  VoidCallback? onRestore,
}) {
  return MaterialApp(
    home: Scaffold(
      body: CheckoutPanel(
        service: service,
        onContinue: onContinue ?? () {},
        onRestore: onRestore ?? () {},
      ),
    ),
  );
}

void main() {
  testWidgets('unavailable: explains there is no store and still wires the button',
      (tester) async {
    final service = _FakePurchaseService(
      const PurchaseState(
        PurchasePhase.unavailable,
        message: PurchaseService.unavailableMessage,
      ),
    );
    await tester.pumpWidget(_panel(service));

    expect(find.text(PurchaseService.unavailableMessage), findsOneWidget);
    expect(find.text('Restore purchase'), findsOneWidget);

    await tester.tap(find.text('Buy (one-time)'));
    await tester.pump();
    expect(service.buyCalls, 1, reason: 'the buy button must reach the service');
  });

  testWidgets('product-missing: names the product that is not on sale',
      (tester) async {
    final service = _FakePurchaseService(
      const PurchaseState(
        PurchasePhase.productMissing,
        message: PurchaseService.productMissingMessage,
      ),
    );
    await tester.pumpWidget(_panel(service));

    expect(find.text(PurchaseService.productMissingMessage), findsOneWidget);
    // Nothing is in progress, so the user can retry immediately.
    final button = tester.widget<FilledButton>(
      find.widgetWithText(FilledButton, 'Buy (one-time)'),
    );
    expect(button.onPressed, isNotNull);
  });

  testWidgets('success: confirms, disables buying and offers continue',
      (tester) async {
    final service = _FakePurchaseService(
      const PurchaseState(
        PurchasePhase.success,
        message: PurchaseService.successMessage,
      ),
    );
    var continued = 0;
    await tester.pumpWidget(_panel(service, onContinue: () => continued++));

    expect(find.text(PurchaseService.successMessage), findsOneWidget);

    final buy = tester.widget<FilledButton>(
      find.widgetWithText(FilledButton, 'Buy (one-time)'),
    );
    expect(buy.onPressed, isNull, reason: 'a paid user must not be charged twice');

    await tester.tap(find.text('Continue'));
    await tester.pump();
    expect(continued, 1);
  });
}
