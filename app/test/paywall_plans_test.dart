import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:focusshield/core/config.dart';
import 'package:focusshield/providers/providers.dart';
import 'package:focusshield/screens/paywall_screen.dart';
import 'package:focusshield/services/api_client.dart';

/// The whole paywall does not fit the default 800x600 test surface, and a
/// ListView only builds what is visible, so give the test a tall viewport.
Future<void> _pumpPaywall(
  WidgetTester tester, {
  UpiOrder? pending,
}) async {
  tester.view.physicalSize = const Size(900, 2400);
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.reset);
  await tester.pumpWidget(
    ProviderScope(
      // A fresh scope per state: reusing the element would keep the old value.
      key: ValueKey(pending?.orderId ?? 'none'),
      overrides: [
        pendingUpiOrderProvider.overrideWith((ref) async => pending),
      ],
      child: const MaterialApp(home: PaywallScreen()),
    ),
  );
  await tester.pump();
}

UpiOrder _order() => UpiOrder(
      orderId: 'order-1',
      reference: 'FS-PEND01',
      amountPaise: 19900,
      upiUri: 'upi://pay?pa=itzrithvik769@okaxis&am=199.00&tn=FS-PEND01',
      payeeVpa: 'itzrithvik769@okaxis',
      payeeName: 'FocusShield',
      claimToken: 'claim-secret',
      expiresAt: DateTime.now()
          .add(const Duration(minutes: 20))
          .millisecondsSinceEpoch,
    );

void main() {
  testWidgets('shows both plans, the highlight and a single price CTA',
      (tester) async {
    await _pumpPaywall(tester);

    expect(find.text('Free'), findsOneWidget);
    expect(find.text('Lifetime'), findsOneWidget);
    expect(find.text('BEST VALUE'), findsOneWidget);
    expect(
      find.text('Buy one-time · ${AppConfig.upiPriceLabel}'),
      findsOneWidget,
    );
    expect(find.text('Restore purchase'), findsOneWidget);
  });

  testWidgets('choosing Free swaps the call to action, not a purchase',
      (tester) async {
    await _pumpPaywall(tester);

    await tester.tap(find.text('Free'));
    await tester.pumpAndSettle();

    expect(find.text('Continue with Free'), findsOneWidget);
    expect(find.textContaining('Buy one-time'), findsNothing);

    // Selecting Lifetime again restores the purchase CTA.
    await tester.tap(find.text('Lifetime'));
    await tester.pumpAndSettle();
    expect(find.textContaining('Buy one-time'), findsOneWidget);
  });

  testWidgets('a saved order is surfaced so the buyer can resume or claim it',
      (tester) async {
    await _pumpPaywall(tester, pending: _order());

    expect(find.text('Order FS-PEND01 is still open'), findsOneWidget);
    expect(find.text('Resume'), findsOneWidget);

    // Nothing pending -> no banner.
    await _pumpPaywall(tester);
    expect(find.textContaining('is still open'), findsNothing);
  });
}
