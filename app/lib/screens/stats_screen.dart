import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../core/theme.dart';
import '../data/db.dart';
import '../data/models.dart';
import '../widgets/pro_gate.dart';

class StatsScreen extends ConsumerStatefulWidget {
  const StatsScreen({super.key});

  @override
  ConsumerState<StatsScreen> createState() => _StatsScreenState();
}

class _StatsScreenState extends ConsumerState<StatsScreen> {
  List<SessionRecord> _sessions = [];
  int _totalSeconds = 0;
  Map<String, int> _byDay = const {};
  int _streak = 0;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    final list = await AppDatabase.instance.recentSessions(limit: 500);
    final total = list.fold<int>(0, (a, b) => a + b.actualSeconds);
    final byDay = await AppDatabase.instance.statsByDay(days: 7);
    if (mounted) {
      setState(() {
        _sessions = list;
        _totalSeconds = total;
        _byDay = byDay;
        _streak = _streakFrom(list);
      });
    }
  }

  /// Consecutive days ending today (or yesterday, so the streak is not lost
  /// before the first session of the day is logged).
  int _streakFrom(List<SessionRecord> sessions) {
    final days = sessions
        .map((s) => s.startedAt)
        .map((d) => DateTime(d.year, d.month, d.day))
        .toSet();
    if (days.isEmpty) return 0;
    var cursor = DateTime.now();
    cursor = DateTime(cursor.year, cursor.month, cursor.day);
    if (!days.contains(cursor)) {
      cursor = cursor.subtract(const Duration(days: 1));
      if (!days.contains(cursor)) return 0;
    }
    var count = 0;
    while (days.contains(cursor)) {
      count++;
      cursor = cursor.subtract(const Duration(days: 1));
    }
    return count;
  }

  Widget _trend() {
    final theme = Theme.of(context);
    final days = List.generate(
      7,
      (i) => DateTime.now().subtract(Duration(days: 6 - i)),
    );
    String key(DateTime d) =>
        '${d.year}-${d.month.toString().padLeft(2, '0')}-${d.day.toString().padLeft(2, '0')}';
    final values = days.map((d) => _byDay[key(d)] ?? 0).toList();
    final maxValue = values
        .fold<int>(0, (a, b) => a > b ? a : b)
        .clamp(1, 1 << 30)
        .toDouble();
    const weekday = ['M', 'T', 'W', 'T', 'F', 'S', 'S'];

    return Card(
      child: Padding(
        padding: const EdgeInsets.all(20),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Expanded(
                  child: Text('Last 7 days',
                      style: theme.textTheme.titleMedium),
                ),
                Text(
                  '$_streak-day streak',
                  style: theme.textTheme.bodySmall
                      ?.copyWith(color: AppTheme.accent),
                ),
              ],
            ),
            const SizedBox(height: 16),
            SizedBox(
              height: 110,
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.end,
                children: [
                  for (var i = 0; i < days.length; i++)
                    Expanded(
                      child: Column(
                        mainAxisAlignment: MainAxisAlignment.end,
                        children: [
                          Container(
                            height: 6 + 68 * (values[i] / maxValue),
                            margin: const EdgeInsets.symmetric(horizontal: 4),
                            decoration: BoxDecoration(
                              borderRadius: BorderRadius.circular(6),
                              gradient: LinearGradient(
                                begin: Alignment.bottomCenter,
                                end: Alignment.topCenter,
                                colors: values[i] == 0
                                    ? [
                                        AppTheme.neutral600,
                                        AppTheme.neutral700,
                                      ]
                                    : [AppTheme.accentDim, AppTheme.accent],
                              ),
                            ),
                          ),
                          const SizedBox(height: 6),
                          Text(
                            weekday[days[i].weekday - 1],
                            style: theme.textTheme.bodySmall
                                ?.copyWith(color: AppTheme.neutral400),
                          ),
                        ],
                      ),
                    ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final hours = (_totalSeconds / 3600).toStringAsFixed(1);
    return Scaffold(
      appBar: AppBar(title: const Text('Stats')),
      body: ListView(
        padding: const EdgeInsets.all(16),
        children: [
          Card(
            child: Padding(
              padding: const EdgeInsets.all(20),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text('Total focus time',
                      style: Theme.of(context).textTheme.titleMedium),
                  const SizedBox(height: 4),
                  Text('$hours hours',
                      style: Theme.of(context)
                          .textTheme
                          .displayLarge
                          ?.copyWith(fontSize: 32)),
                  Text('${_sessions.length} sessions',
                      style: Theme.of(context).textTheme.bodySmall),
                ],
              ),
            ),
          ),
          const SizedBox(height: 16),
          ProGate(
            title: 'Pro analytics',
            message: 'Weekly trends and streaks are part of the one-time unlock.',
            child: _trend(),
          ),
          const SizedBox(height: 16),
          Text('Recent sessions',
              style: Theme.of(context).textTheme.titleMedium),
          const SizedBox(height: 8),
          ..._sessions.map((s) => Card(
                child: ListTile(
                  title: Text('${s.plannedMinutes} min ${s.mode}'),
                  subtitle: Text(
                      '${s.actualSeconds}s actual · ${s.completed ? "completed" : "stopped"}'),
                  trailing: Text(
                    '${s.startedAt.month}/${s.startedAt.day}',
                    style: Theme.of(context).textTheme.bodySmall,
                  ),
                ),
              )),
          if (_sessions.isEmpty)
            Padding(
              padding: const EdgeInsets.all(24),
              child: Text('No sessions yet. Start a focus timer.',
                  style: Theme.of(context)
                      .textTheme
                      .bodyMedium
                      ?.copyWith(color: Colors.grey)),
            ),
        ],
      ),
    );
  }
}
