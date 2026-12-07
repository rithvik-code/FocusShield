import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../core/config.dart';
import '../core/theme.dart';
import '../providers/providers.dart';
import '../services/api_client.dart';

enum _Plan { free, lifetime }

/// Plan picker in the style of a music-app upgrade screen: selectable cards,
/// one highlighted offer, a single call to action at the bottom.
class PaywallScreen extends ConsumerStatefulWidget {
  const PaywallScreen({super.key});

  @override
  ConsumerState<PaywallScreen> createState() => _PaywallScreenState();
}

class _PaywallScreenState extends ConsumerState<PaywallScreen> {
  _Plan _selected = _Plan.lifetime;

  void _continue() {
    if (_selected == _Plan.free) {
      context.go('/home');
      return;
    }
    // Play builds must never see the direct-UPI path.
    context.push(AppConfig.upiCheckoutEnabled ? '/upi-checkout' : '/purchase');
  }

  Future<void> _resume() async {
    await context.push('/upi-checkout');
    ref.invalidate(pendingUpiOrderProvider);
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final pending = ref.watch(pendingUpiOrderProvider).asData?.value;
    // Shown regardless of the local TTL: only the server can say whether a
    // saved order was paid before it expired.
    final resumable = pending != null;

    return Scaffold(
      appBar: AppBar(title: const Text('Unlock FocusShield')),
      body: ListView(
        padding: const EdgeInsets.all(20),
        children: [
          Text('Choose your plan', style: theme.textTheme.headlineMedium),
          const SizedBox(height: 6),
          Text('One-time payment. No subscription, ever.',
              style: theme.textTheme.bodyMedium),
          if (resumable) ...[
            const SizedBox(height: 16),
            _PendingOrderCard(order: pending, onResume: _resume),
          ],
          const SizedBox(height: 20),
          _PlanCard(
            name: 'Free',
            price: '₹0',
            priceNote: 'forever',
            features: const [
              'Basic focus timer',
              'Bundled blocklist',
              'Core settings',
            ],
            selected: _selected == _Plan.free,
            onTap: () => setState(() => _selected = _Plan.free),
          ),
          const SizedBox(height: 12),
          _PlanCard(
            name: 'Lifetime',
            price: AppConfig.upiPriceLabel,
            priceNote: 'one-time',
            features: const [
              'Everything in Free',
              'Advanced timer modes',
              'Custom allow / block lists',
              'Per-app bypass (Android)',
              'Advanced DNS modes (DoH/DoT)',
              'Cross-device restore',
            ],
            selected: _selected == _Plan.lifetime,
            highlighted: true,
            onTap: () => setState(() => _selected = _Plan.lifetime),
          ),
          const SizedBox(height: 24),
          FilledButton(
            onPressed: _continue,
            child: Text(_selected == _Plan.free
                ? 'Continue with Free'
                : 'Buy one-time · ${AppConfig.upiPriceLabel}'),
          ),
          const SizedBox(height: 8),
          TextButton(
            onPressed: () => context.go('/restore'),
            child: const Text('Restore purchase'),
          ),
          const SizedBox(height: 8),
          Text(
            'Buying unlocks every feature on this device. Nothing is charged '
            'again, and there is no recurring billing.',
            textAlign: TextAlign.center,
            style: theme.textTheme.bodySmall,
          ),
        ],
      ),
    );
  }
}

/// Reminds a buyer who closed the app mid-payment that their order (and its
/// reference) is still on this device.
class _PendingOrderCard extends StatelessWidget {
  const _PendingOrderCard({required this.order, required this.onResume});

  final UpiOrder order;
  final VoidCallback onResume;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Card(
      color: AppTheme.accent.withOpacity(0.08),
      child: Padding(
        padding: const EdgeInsets.all(14),
        child: Row(
          children: [
            const Icon(Icons.receipt_long, color: AppTheme.accent),
            const SizedBox(width: 12),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text('Order ${order.reference} is still open',
                      style: theme.textTheme.titleSmall),
                  const SizedBox(height: 2),
                  Text(
                    'Already paid? Open it to claim your unlock. '
                    'Otherwise finish the ${AppConfig.labelForPaise(order.amountPaise)} payment.',
                    style: theme.textTheme.bodySmall,
                  ),
                ],
              ),
            ),
            const SizedBox(width: 8),
            TextButton(onPressed: onResume, child: const Text('Resume')),
          ],
        ),
      ),
    );
  }
}

class _PlanCard extends StatelessWidget {
  const _PlanCard({
    required this.name,
    required this.price,
    required this.priceNote,
    required this.features,
    required this.selected,
    required this.onTap,
    this.highlighted = false,
  });

  final String name;
  final String price;
  final String priceNote;
  final List<String> features;
  final bool selected;
  final bool highlighted;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final borderColor = selected ? AppTheme.accent : AppTheme.neutral600;

    return InkWell(
      onTap: onTap,
      borderRadius: BorderRadius.circular(16),
      child: AnimatedContainer(
        duration: const Duration(milliseconds: 150),
        padding: const EdgeInsets.all(16),
        decoration: BoxDecoration(
          borderRadius: BorderRadius.circular(16),
          border: Border.all(color: borderColor, width: selected ? 2 : 1),
          color: selected
              ? AppTheme.accent.withOpacity(0.08)
              : Colors.transparent,
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Icon(
                  selected ? Icons.radio_button_checked : Icons.radio_button_off,
                  color: selected ? AppTheme.accent : AppTheme.neutral400,
                  size: 20,
                ),
                const SizedBox(width: 10),
                Expanded(
                  child: Text(name, style: theme.textTheme.titleMedium),
                ),
                if (highlighted)
                  Container(
                    padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
                    decoration: BoxDecoration(
                      color: AppTheme.accent,
                      borderRadius: BorderRadius.circular(999),
                    ),
                    child: Text(
                      'BEST VALUE',
                      style: theme.textTheme.labelSmall?.copyWith(
                        color: Colors.black,
                        fontWeight: FontWeight.w700,
                        letterSpacing: 0.5,
                      ),
                    ),
                  ),
              ],
            ),
            const SizedBox(height: 8),
            Row(
              crossAxisAlignment: CrossAxisAlignment.baseline,
              textBaseline: TextBaseline.alphabetic,
              children: [
                Text(price, style: theme.textTheme.headlineMedium),
                const SizedBox(width: 6),
                Text(priceNote, style: theme.textTheme.bodySmall),
              ],
            ),
            const SizedBox(height: 12),
            ...features.map((f) => Padding(
                  padding: const EdgeInsets.symmetric(vertical: 3),
                  child: Row(
                    children: [
                      Icon(
                        Icons.check,
                        size: 16,
                        color: selected ? AppTheme.accent : AppTheme.neutral400,
                      ),
                      const SizedBox(width: 8),
                      Expanded(child: Text(f, style: theme.textTheme.bodyMedium)),
                    ],
                  ),
                )),
          ],
        ),
      ),
    );
  }
}
