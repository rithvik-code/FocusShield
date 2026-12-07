import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../core/theme.dart';
import '../providers/providers.dart';
import '../widgets/pro_gate.dart';

class TimerScreen extends ConsumerStatefulWidget {
  const TimerScreen({super.key});

  @override
  ConsumerState<TimerScreen> createState() => _TimerScreenState();
}

class _TimerScreenState extends ConsumerState<TimerScreen> {
  int _minutes = 25;
  String _mode = 'focus';

  static const _presets = [15, 25, 50, 90, 120];
  static const _freeMaxMinutes = 25;

  final _modes = const [
    ('focus', 'Focus', false),
    ('deep', 'Deep work', true),
    ('pomodoro', 'Pomodoro', true),
  ];

  @override
  Widget build(BuildContext context) {
    final unlocked = ref.watch(unlockedProvider).valueOrNull ?? false;
    final maxMinutes = unlocked ? 120 : _freeMaxMinutes;
    final minutes = _minutes.clamp(5, maxMinutes);

    return Scaffold(
      appBar: AppBar(title: const Text('Timer')),
      body: ListView(
        padding: const EdgeInsets.all(24),
        children: [
          Text('Mode', style: Theme.of(context).textTheme.titleMedium),
          const SizedBox(height: 8),
          Wrap(
            spacing: 8,
            children: _modes.map((m) {
              final pro = m.$3;
              final locked = pro && !unlocked;
              return ChoiceChip(
                avatar: locked
                    ? const Icon(Icons.lock_outline, size: 16)
                    : null,
                label: Text(m.$2),
                selected: _mode == m.$1,
                onSelected: locked
                    ? (_) => context.go('/paywall')
                    : (_) => setState(() => _mode = m.$1),
              );
            }).toList(),
          ),
          const SizedBox(height: 24),
          Text('Duration: $minutes min',
              style: Theme.of(context).textTheme.titleMedium),
          Slider(
            value: minutes.toDouble(),
            min: 5,
            max: maxMinutes.toDouble(),
            divisions: (maxMinutes - 5) ~/ 5,
            label: '$minutes',
            onChanged: (v) => setState(() => _minutes = v.round()),
          ),
          Wrap(
            spacing: 8,
            children: [
              for (final preset in _presets)
                ChoiceChip(
                  avatar: preset > maxMinutes
                      ? const Icon(Icons.lock_outline, size: 16)
                      : null,
                  label: Text(preset >= 60
                      ? '${preset ~/ 60}h'
                      : '${preset}m'),
                  selected: minutes == preset,
                  onSelected: preset > maxMinutes
                      ? (_) => context.go('/paywall')
                      : (_) => setState(() => _minutes = preset),
                ),
            ],
          ),
          if (!unlocked) ...[
            const SizedBox(height: 16),
            const ProGate(
              title: 'Longer sessions are Pro',
              message: 'Free sessions are capped at 25 minutes. Pro runs up to '
                  '2 hours and unlocks Deep work and Pomodoro.',
              child: SizedBox.shrink(),
            ),
          ],
          const SizedBox(height: 24),
          FilledButton(
            onPressed: () =>
                context.go('/timer/session?m=$minutes&mode=$_mode'),
            child: const Text('Start'),
          ),
          if (!unlocked) ...[
            const SizedBox(height: 12),
            Text(
              'Tip: a 25-minute block is still a real block.',
              style: Theme.of(context)
                  .textTheme
                  .bodySmall
                  ?.copyWith(color: AppTheme.neutral400),
            ),
          ],
        ],
      ),
    );
  }
}
