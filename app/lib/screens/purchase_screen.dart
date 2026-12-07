import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../providers/providers.dart';
import '../services/purchase_service.dart';
import '../widgets/checkout_panel.dart';

/// Checkout route (`/purchase`). Starts the store purchase on entry and shows
/// its real state through the shared panel.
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
    // Only start a purchase when there is nothing to report (e.g. not when the
    // store is unavailable or a purchase is already in flight).
    if (service.state.value.phase == PurchasePhase.idle) {
      await service.buy();
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: const Text('Purchase')),
      body: ListView(
        padding: const EdgeInsets.all(24),
        children: [
          Text('Checkout', style: Theme.of(context).textTheme.headlineSmall),
          const SizedBox(height: 8),
          Text(
            'The store confirms the payment, then the unlock is verified before it activates.',
            style: Theme.of(context).textTheme.bodyMedium,
          ),
          const SizedBox(height: 24),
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
