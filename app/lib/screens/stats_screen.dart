import 'package:flutter/material.dart';

import '../data/db.dart';
import '../data/models.dart';

class StatsScreen extends StatefulWidget {
  const StatsScreen({super.key});

  @override
  State<StatsScreen> createState() => _StatsScreenState();
}

class _StatsScreenState extends State<StatsScreen> {
  List<SessionRecord> _sessions = [];
  int _totalSeconds = 0;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    final list = await AppDatabase.instance.recentSessions(limit: 100);
    final total = list.fold<int>(0, (a, b) => a + b.actualSeconds);
    if (mounted) {
      setState(() {
        _sessions = list;
        _totalSeconds = total;
      });
    }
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
                  Text('Total focus time', style: Theme.of(context).textTheme.titleMedium),
                  const SizedBox(height: 4),
                  Text('$hours hours', style: Theme.of(context).textTheme.displayLarge?.copyWith(fontSize: 32)),
                  Text('${_sessions.length} sessions', style: Theme.of(context).textTheme.bodySmall),
                ],
              ),
            ),
          ),
          const SizedBox(height: 16),
          Text('Recent sessions', style: Theme.of(context).textTheme.titleMedium),
          const SizedBox(height: 8),
          ..._sessions.map((s) => Card(
                child: ListTile(
                  title: Text('${s.plannedMinutes} min ${s.mode}'),
                  subtitle: Text('${s.actualSeconds}s actual · ${s.completed ? "completed" : "stopped"}'),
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
                  style: Theme.of(context).textTheme.bodyMedium?.copyWith(color: Colors.grey)),
            ),
        ],
      ),
    );
  }
}
