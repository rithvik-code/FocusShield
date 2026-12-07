import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:focusshield/providers/providers.dart';
import 'package:focusshield/screens/timer_screen.dart';
import 'package:focusshield/widgets/pro_badge.dart';
import 'package:focusshield/widgets/pro_gate.dart';

Widget _app({required bool unlocked, required Widget child}) {
  return ProviderScope(
    overrides: [
      unlockedProvider.overrideWith((ref) async => unlocked),
    ],
    child: MaterialApp(home: child),
  );
}

void main() {
  testWidgets('ProGate hides the feature and offers the unlock when free',
      (tester) async {
    await tester.pumpWidget(_app(
      unlocked: false,
      child: const Scaffold(
        body: ProGate(
          title: 'Pro analytics',
          message: 'Weekly trends are part of the unlock.',
          child: Text('SECRET CHART'),
        ),
      ),
    ));
    await tester.pump();

    expect(find.text('SECRET CHART'), findsNothing);
    expect(find.text('Unlock Pro'), findsOneWidget);
    expect(find.byType(ProBadge), findsOneWidget);
  });

  testWidgets('ProGate shows the feature once unlocked', (tester) async {
    await tester.pumpWidget(_app(
      unlocked: true,
      child: const Scaffold(
        body: ProGate(
          title: 'Pro analytics',
          message: 'Weekly trends are part of the unlock.',
          child: Text('SECRET CHART'),
        ),
      ),
    ));
    await tester.pump();

    expect(find.text('SECRET CHART'), findsOneWidget);
    expect(find.text('Unlock Pro'), findsNothing);
  });

  testWidgets('a free timer is capped at 25 minutes and says why',
      (tester) async {
    tester.view.physicalSize = const Size(900, 1800);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);

    await tester.pumpWidget(_app(unlocked: false, child: const TimerScreen()));
    await tester.pump();

    expect(find.text('Duration: 25 min'), findsOneWidget);
    expect(find.textContaining('capped at 25 minutes'), findsOneWidget);

    final slider = tester.widget<Slider>(find.byType(Slider));
    expect(slider.max, 25);
  });

  testWidgets('Pro lifts the cap to two hours and unlocks the presets',
      (tester) async {
    tester.view.physicalSize = const Size(900, 1800);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);

    await tester.pumpWidget(_app(unlocked: true, child: const TimerScreen()));
    await tester.pump();

    final slider = tester.widget<Slider>(find.byType(Slider));
    expect(slider.max, 120);
    expect(find.textContaining('capped at'), findsNothing);

    // The 2-hour preset is selectable for a Pro member.
    await tester.tap(find.text('2h'));
    await tester.pump();
    expect(find.text('Duration: 120 min'), findsOneWidget);
  });
}
