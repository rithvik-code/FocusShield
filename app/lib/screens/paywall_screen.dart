import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../core/theme.dart';
import '../providers/providers.dart';
import '../widgets/checkout_panel.dart';

class PaywallScreen extends ConsumerStatefulWidget {
  const PaywallScreen({super.key});

  @override
  ConsumerState<PaywallScreen> createState() => _PaywallScreenState();
}

class _PaywallScreenState extends ConsumerState<PaywallScreen> {
  @override
  void initState() {
    super.initState();
    // Fire and forget: the panel renders whatever state this lands in.
    ref.read(purchaseServiceProvider).init();
  }

  @override
  Widget build(BuildContext context) {
    const features = [
      'Advanced timer modes (Deep work, Pomodoro)',
      'Custom allow/block lists',
      'Per-app bypass (Android)',
      'Advanced DNS modes (DoH/DoT)',
      'Export & cross-device restore',
      'Ad-free experience',
    ];
    return Scaffold(
      appBar: AppBar(title: const Text('Unlock FocusShield')),
      body: ListView(
        padding: const EdgeInsets.all(24),
        children: [
          Text('One-time purchase', style: Theme.of(context).textTheme.headlineMedium),
          const SizedBox(height: 8),
          Text('No subscription. Pay once, own it forever. Restore on any device.',
              style: Theme.of(context).textTheme.bodyMedium),
          const SizedBox(height: 24),
          ...features.map((f) => Padding(
                padding: const EdgeInsets.symmetric(vertical: 6),
                child: Row(
                  children: [
                    const Icon(Icons.check_circle, color: AppTheme.accent, size: 20),
                    const SizedBox(width: 12),
                    Expanded(child: Text(f)),
                  ],
                ),
              )),
          const SizedBox(height: 32),
          CheckoutPanel(
            service: ref.watch(purchaseServiceProvider),
            onContinue: () => context.go('/home'),
            onRestore: () => context.go('/restore'),
          ),
        ],
      ),
    );
  }
}
