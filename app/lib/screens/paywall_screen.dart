import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../core/theme.dart';
import '../providers/providers.dart';
import '../services/purchase_service.dart';

class PaywallScreen extends ConsumerStatefulWidget {
  const PaywallScreen({super.key});

  @override
  ConsumerState<PaywallScreen> createState() => _PaywallScreenState();
}

class _PaywallScreenState extends ConsumerState<PaywallScreen> {
  @override
  void initState() {
    super.initState();
    // Fire and forget: the result is rendered from PurchaseService.state.
    ref.read(purchaseServiceProvider).init();
  }

  Future<void> _buy() async {
    await ref.read(purchaseServiceProvider).buy();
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
    final service = ref.watch(purchaseServiceProvider);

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
          ValueListenableBuilder<PurchaseState>(
            valueListenable: service.state,
            builder: (context, purchase, _) {
              final busy = purchase.busy;
              final succeeded = purchase.phase == PurchasePhase.success;
              return Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  FilledButton(
                    onPressed: busy || succeeded ? null : _buy,
                    child: busy
                        ? const SizedBox(
                            width: 20,
                            height: 20,
                            child: CircularProgressIndicator(strokeWidth: 2),
                          )
                        : Text(service.product == null
                            ? 'Buy (one-time)'
                            : 'Buy for ${service.product!.price}'),
                  ),
                  const SizedBox(height: 8),
                  if (purchase.message != null)
                    Padding(
                      padding: const EdgeInsets.symmetric(vertical: 8),
                      child: Text(
                        purchase.message!,
                        style: Theme.of(context).textTheme.bodyMedium?.copyWith(
                              color: succeeded
                                  ? AppTheme.accent
                                  : Theme.of(context).colorScheme.error,
                            ),
                      ),
                    ),
                  if (succeeded) ...[
                    const SizedBox(height: 4),
                    FilledButton(
                      onPressed: () => context.go('/home'),
                      child: const Text('Continue'),
                    ),
                  ],
                  const SizedBox(height: 8),
                  OutlinedButton(
                    onPressed: busy ? null : () => context.go('/restore'),
                    child: const Text('Restore purchase'),
                  ),
                ],
              );
            },
          ),
        ],
      ),
    );
  }
}
