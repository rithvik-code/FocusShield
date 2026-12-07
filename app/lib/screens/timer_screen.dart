import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../providers/providers.dart';

class TimerScreen extends ConsumerStatefulWidget {
  const TimerScreen({super.key});

  @override
  ConsumerState<TimerScreen> createState() => _TimerScreenState();
}

class _TimerScreenState extends ConsumerState<TimerScreen> {
  int _minutes = 25;
  String _mode = 'focus';
  final _modes = const [
    ('focus', 'Focus', false),
    ('deep', 'Deep work', true),
    ('pomodoro', 'Pomodoro', true),
  ];

  @override
  Widget build(BuildContext context) {
    final unlocked = ref.watch(unlockedProvider).valueOrNull ?? false;
    return Scaffold(
      appBar: AppBar(title: const Text('Timer')),
      body: Padding(
        padding: const EdgeInsets.all(24),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Text('Mode', style: Theme.of(context).textTheme.titleMedium),
            const SizedBox(height: 8),
            Wrap(
              spacing: 8,
              children: _modes.map((m) {
                final locked = m.$3 && !unlocked;
                return ChoiceChip(
                  label: Text(m.$2),
                  selected: _mode == m.$1,
                  onSelected: locked ? null : (_) => setState(() => _mode = m.$1),
                );
              }).toList(),
            ),
            const SizedBox(height: 24),
            Text('Duration: $_minutes min', style: Theme.of(context).textTheme.titleMedium),
            Slider(
              value: _minutes.toDouble(),
              min: 5,
              max: 90,
              divisions: 17,
              label: '$_minutes',
              onChanged: (v) => setState(() => _minutes = v.round()),
            ),
            const Spacer(),
            FilledButton(
              onPressed: () {
                // Pass via extra not supported simply; store in a provider? Use query params.
                context.go('/timer/session?m=$_minutes&mode=$_mode');
              },
              child: const Text('Start'),
            ),
          ],
        ),
      ),
    );
  }
}
