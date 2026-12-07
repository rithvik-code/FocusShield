import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../providers/providers.dart';
import '../widgets/shield_status_card.dart';

class HomeScreen extends ConsumerStatefulWidget {
  const HomeScreen({super.key});

  @override
  ConsumerState<HomeScreen> createState() => _HomeScreenState();
}

class _HomeScreenState extends ConsumerState<HomeScreen> {
  bool _blocking = true;
  int _hostCount = 0;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    final bs = ref.read(blocklistServiceProvider);
    final count = await bs.hostCount();
    final hosts = await bs.loadHosts();
    ref.read(hostsMatcherProvider).setBlockedHosts(hosts);
    if (mounted) setState(() => _hostCount = count);
  }

  @override
  Widget build(BuildContext context) {
    final unlockedAsync = ref.watch(unlockedProvider);
    final unlocked = unlockedAsync.valueOrNull ?? false;
    return Scaffold(
      appBar: AppBar(title: const Text('FocusShield'), actions: [
        IconButton(icon: const Icon(Icons.settings), onPressed: () => context.go('/settings')),
      ]),
      body: ListView(
        padding: const EdgeInsets.all(16),
        children: [
          ShieldStatusCard(
            blocking: _blocking,
            hostCount: _hostCount,
            onToggle: () => setState(() => _blocking = !_blocking),
          ),
          const SizedBox(height: 16),
          Card(
            child: Padding(
              padding: const EdgeInsets.all(20),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text('Focus', style: Theme.of(context).textTheme.titleLarge),
                  const SizedBox(height: 8),
                  Text(unlocked ? 'All timer modes unlocked' : 'Basic timer available',
                      style: Theme.of(context).textTheme.bodyMedium),
                  const SizedBox(height: 12),
                  FilledButton(
                    onPressed: () => context.go('/timer'),
                    child: const Text('Start focus session'),
                  ),
                ],
              ),
            ),
          ),
          const SizedBox(height: 16),
          Card(
            child: ListTile(
              leading: const Icon(Icons.bar_chart),
              title: const Text('Stats'),
              subtitle: const Text('View your focus history'),
              trailing: const Icon(Icons.chevron_right),
              onTap: () => context.go('/stats'),
            ),
          ),
          Card(
            child: ListTile(
              leading: const Icon(Icons.tune),
              title: const Text('Blocker settings'),
              subtitle: const Text('Custom rules, allowlist, DNS mode'),
              trailing: const Icon(Icons.chevron_right),
              onTap: () => context.go('/blocker'),
            ),
          ),
          if (!unlocked) ...[
            const SizedBox(height: 16),
            Card(
              color: Theme.of(context).colorScheme.primary.withOpacity(0.1),
              child: ListTile(
                leading: const Icon(Icons.lock_open),
                title: const Text('Unlock FocusShield'),
                subtitle: const Text('One-time purchase. No subscription.'),
                trailing: const Icon(Icons.chevron_right),
                onTap: () => context.go('/paywall'),
              ),
            ),
          ],
        ],
      ),
    );
  }
}
