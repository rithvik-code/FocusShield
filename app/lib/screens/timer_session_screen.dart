import 'dart:async';

import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';

import '../data/db.dart';
import '../data/models.dart';
import '../widgets/big_timer_ring.dart';

class TimerSessionScreen extends StatefulWidget {
  const TimerSessionScreen({super.key});

  @override
  State<TimerSessionScreen> createState() => _TimerSessionScreenState();
}

class _TimerSessionScreenState extends State<TimerSessionScreen> {
  int _plannedMinutes = 25;
  String _mode = 'focus';
  int _remainingSeconds = 0;
  int _totalSeconds = 0;
  Timer? _timer;
  DateTime? _startedAt;
  bool _running = false;
  bool _completed = false;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final qp = GoRouterState.of(context).uri.queryParameters;
    _plannedMinutes = int.tryParse(qp['m'] ?? '25') ?? 25;
    _mode = qp['mode'] ?? 'focus';
    if (_totalSeconds == 0) {
      _totalSeconds = _plannedMinutes * 60;
      _remainingSeconds = _totalSeconds;
    }
  }

  void _start() {
    _startedAt = DateTime.now();
    _running = true;
    _timer = Timer.periodic(const Duration(seconds: 1), (_) {
      if (_remainingSeconds <= 0) {
        _finish(true);
        return;
      }
      setState(() => _remainingSeconds--);
    });
    setState(() {});
  }

  void _pause() {
    _timer?.cancel();
    _running = false;
    setState(() {});
  }

  Future<void> _finish(bool completed) async {
    _timer?.cancel();
    _running = false;
    _completed = completed;
    final actual = _totalSeconds - _remainingSeconds;
    await AppDatabase.instance.insertSession(SessionRecord(
      startedAt: _startedAt ?? DateTime.now(),
      endedAt: DateTime.now(),
      plannedMinutes: _plannedMinutes,
      actualSeconds: actual,
      completed: completed,
      mode: _mode,
    ));
    if (mounted) setState(() {});
  }

  @override
  void dispose() {
    _timer?.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final progress = _totalSeconds == 0 ? 0.0 : 1 - (_remainingSeconds / _totalSeconds);
    final mm = (_remainingSeconds ~/ 60).toString().padLeft(2, '0');
    final ss = (_remainingSeconds % 60).toString().padLeft(2, '0');
    return Scaffold(
      appBar: AppBar(title: Text(_mode)),
      body: Center(
        child: Column(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            BigTimerRing(progress: progress, label: '$mm:$ss', sublabel: _completed ? 'Done' : (_running ? 'Focusing' : 'Ready')),
            const SizedBox(height: 32),
            if (!_completed)
              Row(
                mainAxisAlignment: MainAxisAlignment.center,
                children: [
                  if (!_running)
                    FilledButton(onPressed: _start, child: const Text('Start'))
                  else
                    FilledButton(onPressed: _pause, child: const Text('Pause')),
                  const SizedBox(width: 12),
                  OutlinedButton(onPressed: () => _finish(false), child: const Text('Stop')),
                ],
              )
            else
              FilledButton(onPressed: () => context.go('/stats'), child: const Text('View stats')),
          ],
        ),
      ),
    );
  }
}
