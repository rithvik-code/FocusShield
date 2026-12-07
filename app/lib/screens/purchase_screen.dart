import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../providers/providers.dart';
import '../services/purchase_service.dart';

/// Checkout screen (route `/purchase`). Starts the store purchase on entry and
/// shows its real progress, so an error is never a silent spinner.
class PurchaseScreen extends ConsumerStatefulWidget {
  const PurchaseScreen({super.key});

  @override
  ConsumerState<PurchaseScreen> createState() => _PurchaseScreenState();
}

class _PurchaseScreenState extends ConsumerState<PurchaseScreen> {
  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) => _start());
  }

  Future<void> _start() async {
    final service = ref.read(purchaseServiceProvider);
    await service.init();
    if (!mounted) return;
    if (service.state.value.phase == PurchasePhase.idle) {
      await service.buy();
    }
  }

  @override
  Widget build(BuildContext context) {
    final service = ref.watch(purchaseServiceProvider);
    return Scaffold(
      appBar: AppBar(title: const Text('Purchase')),
      body: Center(
        child: Padding(
          padding: const EdgeInsets.all(24),
          child: ValueListenableBuilder<PurchaseState>(
            valueListenable: service.state,
            builder: (context, purchase, _) {
              final succeeded = purchase.phase == PurchasePhase.success;
              final busy = purchase.busy;
              return Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  if (busy) const CircularProgressIndicator(),
                  if (succeeded)
                    const Icon(Icons.check_circle, size: 56, color: Colors.green),
                  if (!busy && !succeeded)
                    const Icon(Icons.info_outline, size: 56),
                  const SizedBox(height: 16),
                  Text(
                    purchase.message ??
                        (busy ? 'Processing your purchase…' : 'Ready to buy.'),
                    textAlign: TextAlign.center,
                  ),
                  const SizedBox(height: 24),
                  if (busy)
                    const SizedBox.shrink()
                  else if (succeeded)
                    FilledButton(
                      onPressed: () => context.go('/home'),
                      child: const Text('Continue'),
                    )
                  else ...[
                    FilledButton(onPressed: _start, child: const Text('Try again')),
                    const SizedBox(height: 8),
                    OutlinedButton(
                      onPressed: () => context.go('/paywall'),
                      child: const Text('Back to unlock'),
                    ),
                  ],
                ],
              );
            },
          ),
        ),
      ),
    );
  }
}
