import 'package:flutter/material.dart';

import '../core/theme.dart';

class ShieldStatusCard extends StatelessWidget {
  const ShieldStatusCard({
    super.key,
    required this.blocking,
    required this.hostCount,
    this.onToggle,
    this.warning,
  });

  final bool blocking;
  final int hostCount;
  final VoidCallback? onToggle;
  final String? warning;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Card(
      child: Padding(
        padding: const EdgeInsets.all(20),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Icon(
                  blocking ? Icons.shield : Icons.shield_outlined,
                  color: blocking ? AppTheme.accent : AppTheme.neutral400,
                  size: 32,
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(blocking ? 'Shield Active' : 'Shield Paused',
                          style: theme.textTheme.titleLarge),
                      Text('$hostCount hosts blocked',
                          style: theme.textTheme.bodySmall?.copyWith(color: AppTheme.neutral400)),
                    ],
                  ),
                ),
                Switch(value: blocking, onChanged: onToggle == null ? null : (_) => onToggle!()),
              ],
            ),
            if (warning != null) ...[
              const SizedBox(height: 12),
              Container(
                padding: const EdgeInsets.all(12),
                decoration: BoxDecoration(
                  color: AppTheme.warning.withOpacity(0.15),
                  borderRadius: BorderRadius.circular(8),
                ),
                child: Row(
                  children: [
                    const Icon(Icons.warning_amber, color: AppTheme.warning, size: 18),
                    const SizedBox(width: 8),
                    Expanded(child: Text(warning!, style: theme.textTheme.bodySmall)),
                  ],
                ),
              ),
            ],
          ],
        ),
      ),
    );
  }
}
