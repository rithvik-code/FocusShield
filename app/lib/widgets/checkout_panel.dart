import 'package:flutter/material.dart';

import '../core/theme.dart';
import '../services/purchase_service.dart';

/// The single checkout UI: buy button, live state message, and the follow-up
/// actions. Shared by `/paywall` and `/purchase` so the two entry points can
/// never drift apart.
class CheckoutPanel extends StatelessWidget {
  const CheckoutPanel({
    super.key,
    required this.service,
    required this.onContinue,
    required this.onRestore,
  });

  final PurchaseService service;
  final VoidCallback onContinue;
  final VoidCallback onRestore;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return ValueListenableBuilder<PurchaseState>(
      valueListenable: service.state,
      builder: (context, purchase, _) {
        final busy = purchase.busy;
        final unlocked = purchase.unlocked;
        final product = service.product;

        return Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            FilledButton(
              onPressed: busy || unlocked ? null : service.buy,
              child: busy
                  ? const SizedBox(
                      width: 20,
                      height: 20,
                      child: CircularProgressIndicator(strokeWidth: 2),
                    )
                  : Text(product == null
                      ? 'Buy (one-time)'
                      : 'Buy for ${product.price}'),
            ),
            if (purchase.message != null) ...[
              const SizedBox(height: 12),
              Text(
                purchase.message!,
                style: theme.textTheme.bodyMedium?.copyWith(
                  color: unlocked ? AppTheme.accent : theme.colorScheme.error,
                ),
              ),
            ],
            if (unlocked) ...[
              const SizedBox(height: 12),
              FilledButton(onPressed: onContinue, child: const Text('Continue')),
            ],
            const SizedBox(height: 8),
            OutlinedButton(
              onPressed: busy ? null : onRestore,
              child: const Text('Restore purchase'),
            ),
          ],
        );
      },
    );
  }
}
