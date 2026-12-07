import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../core/theme.dart';
import '../providers/providers.dart';
import 'pro_badge.dart';

/// Wraps a paid-only feature: unlocked builds see [child], everyone else sees a
/// consistent upsell card instead of a disabled control they cannot explain.
class ProGate extends ConsumerWidget {
  const ProGate({
    super.key,
    required this.title,
    required this.message,
    required this.child,
  });

  final String title;
  final String message;
  final Widget child;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final unlocked = ref.watch(unlockedProvider).valueOrNull ?? false;
    if (unlocked) return child;

    final theme = Theme.of(context);
    return Card(
      child: Padding(
        padding: const EdgeInsets.all(20),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                const Icon(Icons.lock_outline, color: AppTheme.neutral400),
                const SizedBox(width: 10),
                Expanded(
                  child: Text(title, style: theme.textTheme.titleMedium),
                ),
                const ProBadge(compact: true),
              ],
            ),
            const SizedBox(height: 8),
            Text(
              message,
              style: theme.textTheme.bodySmall
                  ?.copyWith(color: AppTheme.neutral400),
            ),
            const SizedBox(height: 12),
            FilledButton.tonal(
              onPressed: () => context.go('/paywall'),
              child: const Text('Unlock Pro'),
            ),
          ],
        ),
      ),
    );
  }
}
