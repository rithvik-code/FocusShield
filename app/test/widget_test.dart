import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:focusshield/widgets/shield_status_card.dart';

void main() {
  Widget wrap(Widget child) => MaterialApp(home: Scaffold(body: child));

  testWidgets('shows active state and host count', (tester) async {
    await tester.pumpWidget(
      wrap(const ShieldStatusCard(blocking: true, hostCount: 1234)),
    );

    expect(find.text('Shield Active'), findsOneWidget);
    expect(find.text('1234 hosts blocked'), findsOneWidget);
  });

  testWidgets('shows paused state and surfaces a fail-open warning', (tester) async {
    await tester.pumpWidget(
      wrap(
        const ShieldStatusCard(
          blocking: false,
          hostCount: 10,
          warning: 'VPN permission was denied',
        ),
      ),
    );

    expect(find.text('Shield Paused'), findsOneWidget);
    expect(find.text('VPN permission was denied'), findsOneWidget);
  });

  testWidgets('invokes the toggle callback', (tester) async {
    var toggled = 0;
    await tester.pumpWidget(
      wrap(
        ShieldStatusCard(
          blocking: false,
          hostCount: 10,
          onToggle: () => toggled++,
        ),
      ),
    );

    await tester.tap(find.byType(Switch));
    expect(toggled, 1);
  });
}
