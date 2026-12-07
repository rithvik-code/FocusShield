import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../providers/providers.dart';

class RestoreScreen extends ConsumerStatefulWidget {
  const RestoreScreen({super.key});

  @override
  ConsumerState<RestoreScreen> createState() => _RestoreScreenState();
}

class _RestoreScreenState extends ConsumerState<RestoreScreen> {
  bool _loading = false;
  String? _message;

  Future<void> _restore() async {
    setState(() { _loading = true; _message = null; });
    try {
      final entitlement = ref.read(entitlementServiceProvider);
      await ref.read(purchaseServiceProvider).restore();
      // The store hands restored purchases back asynchronously; each one is
      // re-verified with the store API server-side before a token is issued.
      for (var i = 0; i < 12 && !entitlement.isUnlocked; i++) {
        await Future<void>.delayed(const Duration(milliseconds: 400));
      }
      if (!mounted) return;
      setState(() => _message = entitlement.isUnlocked
          ? 'Restore successful.'
          : 'No active purchase found for this store account.');
      ref.invalidate(unlockedProvider);
    } catch (e) {
      if (mounted) setState(() => _message = 'Restore failed: $e');
    } finally {
      if (mounted) setState(() => _loading = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: const Text('Restore purchases')),
      body: Padding(
        padding: const EdgeInsets.all(24),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            const Text('Restore your one-time unlock on this device or a new one.'),
            const SizedBox(height: 24),
            FilledButton(
              onPressed: _loading ? null : _restore,
              child: _loading
                  ? const SizedBox(width: 20, height: 20, child: CircularProgressIndicator(strokeWidth: 2))
                  : const Text('Restore'),
            ),
            if (_message != null) ...[
              const SizedBox(height: 16),
              Text(_message!),
            ],
            const SizedBox(height: 24),
            OutlinedButton(onPressed: () => context.go('/home'), child: const Text('Back to home')),
          ],
        ),
      ),
    );
  }
}
