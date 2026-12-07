import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../core/theme.dart';
import '../providers/providers.dart';
import '../widgets/pro_badge.dart';
import '../widgets/shield_status_card.dart';

class HomeScreen extends ConsumerStatefulWidget {
  const HomeScreen({super.key});

  @override
  ConsumerState<HomeScreen> createState() => _HomeScreenState();
}

class _HomeScreenState extends ConsumerState<HomeScreen> {
  bool _blocking = true;
  int _hostCount = 0;

  /// A paid order may be waiting from a previous run (the buyer paid, closed the
  /// app, and opened it again). Check once per process, silently.
  bool _claimChecked = false;

  static const _celebratedKey = 'pro_celebrated_v1';
  bool _celebrateChecked = false;

  @override
  void initState() {
    super.initState();
    _load();
    _claimPendingOrder();
  }

  Future<void> _load() async {
    final bs = ref.read(blocklistServiceProvider);
    final count = await bs.hostCount();
    final hosts = await bs.loadHosts();
    ref.read(hostsMatcherProvider).setBlockedHosts(hosts);
    if (mounted) setState(() => _hostCount = count);
  }

  Future<void> _claimPendingOrder() async {
    if (_claimChecked) return;
    _claimChecked = true;
    final store = ref.read(upiOrderStoreProvider);
    try {
      final order = await store.load();
      if (order == null) return;
      final status = await ref
          .read(apiClientProvider)
          .fetchUpiOrder(orderId: order.orderId, claimToken: order.claimToken);
      if (status == null) return;
      if (status.paid) {
        await ref.read(entitlementServiceProvider).activate(
              status.token!,
              originalTransactionId: order.reference,
            );
        await store.clear();
        ref.invalidate(unlockedProvider);
      } else if (status.status == 'expired' || status.status == 'forgotten') {
        await store.clear();
      }
    } catch (_) {
      // Offline or a malformed response: the checkout screen retries later.
      _claimChecked = false;
    }
  }

  Future<void> _maybeCelebrate() async {
    final prefs = await SharedPreferences.getInstance();
    if (prefs.getBool(_celebratedKey) ?? false) return;
    await prefs.setBool(_celebratedKey, true);
    if (!mounted) return;
    await showDialog<void>(
      context: context,
      builder: (_) => const _ProWelcomeDialog(),
    );
  }

  @override
  Widget build(BuildContext context) {
    final unlockedAsync = ref.watch(unlockedProvider);
    final unlocked = unlockedAsync.valueOrNull ?? false;
    if (unlocked && !_celebrateChecked) {
      _celebrateChecked = true;
      WidgetsBinding.instance.addPostFrameCallback((_) => _maybeCelebrate());
    }
    return Scaffold(
      appBar: AppBar(
        title: const Text('FocusShield'),
        actions: [
          if (unlocked)
            const Padding(
              padding: EdgeInsets.only(right: 4),
              child: Center(child: ProBadge(compact: true)),
            ),
          IconButton(
            icon: const Icon(Icons.settings),
            onPressed: () => context.go('/settings'),
          ),
        ],
      ),
      body: ListView(
        padding: const EdgeInsets.all(16),
        children: [
          ShieldStatusCard(
            blocking: _blocking,
            hostCount: _hostCount,
            onToggle: () => setState(() => _blocking = !_blocking),
          ),
          const SizedBox(height: 16),
          if (unlocked) const _ProCard() else const _FocusCard(),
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
          if (!unlocked) ... [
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

class _FocusCard extends StatelessWidget {
  const _FocusCard();

  @override
  Widget build(BuildContext context) {
    return Card(
      child: Padding(
        padding: const EdgeInsets.all(20),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text('Focus', style: Theme.of(context).textTheme.titleLarge),
            const SizedBox(height: 8),
            Text('Basic timer available',
                style: Theme.of(context).textTheme.bodyMedium),
            const SizedBox(height: 12),
            FilledButton(
              onPressed: () => context.go('/timer'),
              child: const Text('Start focus session'),
            ),
          ],
        ),
      ),
    );
  }
}

/// Paid identity: the one card that is deliberately exclusive, with the perks
/// it actually buys (each one is enforced elsewhere in the app).
class _ProCard extends StatelessWidget {
  const _ProCard();

  static const _perks = [
    'Focus modes + sessions up to 2 hours',
    'Custom block and allow rules',
    'Weekly analytics and streaks',
    'Full data export',
  ];

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Container(
      padding: const EdgeInsets.all(20),
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(16),
        gradient: const LinearGradient(
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
          colors: [Color(0xFF1B2118), Color(0xFF14171C)],
        ),
        border: Border.all(color: const Color(0xFFFFD166).withOpacity(0.45)),
        boxShadow: [
          BoxShadow(
            color: const Color(0xFFFF9F1C).withOpacity(0.12),
            blurRadius: 24,
          ),
        ],
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Expanded(
                child: Text('Your focus, unlocked',
                    style: theme.textTheme.titleLarge
                        ?.copyWith(color: AppTheme.neutral100)),
              ),
              const ProBadge(compact: true),
            ],
          ),
          const SizedBox(height: 12),
          for (final perk in _perks)
            Padding(
              padding: const EdgeInsets.only(bottom: 6),
              child: Row(
                children: [
                  const Icon(Icons.check_circle,
                      size: 16, color: AppTheme.accent),
                  const SizedBox(width: 8),
                  Expanded(
                    child: Text(
                      perk,
                      style: theme.textTheme.bodySmall
                          ?.copyWith(color: AppTheme.neutral200),
                    ),
                  ),
                ],
              ),
            ),
          const SizedBox(height: 10),
          FilledButton(
            onPressed: () => context.go('/timer'),
            child: const Text('Start focus session'),
          ),
        ],
      ),
    );
  }
}

class _ProWelcomeDialog extends StatelessWidget {
  const _ProWelcomeDialog();

  @override
  Widget build(BuildContext context) {
    return Dialog(
      backgroundColor: Colors.transparent,
      child: TweenAnimationBuilder<double>(
        tween: Tween(begin: 0.7, end: 1),
        duration: const Duration(milliseconds: 480),
        curve: Curves.easeOutBack,
        builder: (context, scale, child) =>
            Transform.scale(scale: scale, child: child),
        child: Container(
          padding: const EdgeInsets.all(24),
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(24),
            gradient: const LinearGradient(
              begin: Alignment.topLeft,
              end: Alignment.bottomRight,
              colors: [Color(0xFF20261C), Color(0xFF14171C)],
            ),
            border: Border.all(color: const Color(0xFFFFD166).withOpacity(0.5)),
          ),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Container(
                padding: const EdgeInsets.all(14),
                decoration: BoxDecoration(
                  shape: BoxShape.circle,
                  gradient: const LinearGradient(
                    colors: [Color(0xFFFFD166), Color(0xFFFF9F1C)],
                  ),
                  boxShadow: [
                    BoxShadow(
                      color: const Color(0xFFFF9F1C).withOpacity(0.45),
                      blurRadius: 28,
                    ),
                  ],
                ),
                child: const Icon(Icons.workspace_premium,
                    size: 36, color: Color(0xFF3A2600)),
              ),
              const SizedBox(height: 16),
              Text("You're Pro",
                  style: Theme.of(context)
                      .textTheme
                      .headlineMedium
                      ?.copyWith(color: AppTheme.neutral100)),
              const SizedBox(height: 8),
              Text(
                'One payment, yours forever. Modes, custom rules, analytics '
                'and export are unlocked on this device.',
                textAlign: TextAlign.center,
                style: Theme.of(context).textTheme.bodySmall,
              ),
              const SizedBox(height: 20),
              SizedBox(
                width: double.infinity,
                child: FilledButton(
                  onPressed: () => Navigator.of(context).pop(),
                  child: const Text('Start focusing'),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
