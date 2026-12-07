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

  bool _upiLoading = false;
  String? _upiMessage;
  bool _upiOk = false;

  final _reference = TextEditingController();
  final _code = TextEditingController();

  @override
  void dispose() {
    _reference.dispose();
    _code.dispose();
    super.dispose();
  }

  Future<void> _restore() async {
    setState(() {
      _loading = true;
      _message = null;
    });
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

  /// Direct-UPI restore (reinstall / new device). The server still only issues
  /// a token for an order an operator has already marked paid.
  Future<void> _restoreUpi() async {
    final reference = _reference.text.trim().toUpperCase();
    final code = _code.text.trim();
    if (reference.isEmpty || code.isEmpty) {
      setState(() {
        _upiOk = false;
        _upiMessage = 'Enter both the FS- reference and the recovery code.';
      });
      return;
    }

    setState(() {
      _upiLoading = true;
      _upiMessage = null;
      _upiOk = false;
    });

    final status = await ref
        .read(apiClientProvider)
        .restoreUpiOrder(reference: reference, recoveryCode: code);
    if (!mounted) return;

    if (status == null) {
      setState(() {
        _upiLoading = false;
        _upiMessage = 'Could not reach the server. Check your connection and try again.';
      });
      return;
    }

    if (status.paid) {
      await ref.read(entitlementServiceProvider).activate(
            status.token!,
            originalTransactionId: status.originalTransactionId ?? reference,
          );
      ref.invalidate(unlockedProvider);
      if (!mounted) return;
      setState(() {
        _upiLoading = false;
        _upiOk = true;
        _upiMessage = 'Restore successful. FocusShield is unlocked on this device.';
      });
      return;
    }

    setState(() {
      _upiLoading = false;
      _upiMessage = switch (status.status) {
        'pending' =>
          'This order is not confirmed as paid yet. Your unlock is issued as soon '
              'as the payment is confirmed — try again in a few minutes.',
        'expired' =>
          'This order expired before the payment was confirmed. Contact support '
              'with the reference $reference.',
        'invalid' => 'That reference and recovery code do not match.',
        'rate_limited' => 'Too many attempts. Wait ten minutes and try again.',
        _ => 'The server did not recognise this order.',
      };
    });
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Scaffold(
      appBar: AppBar(title: const Text('Restore purchases')),
      body: ListView(
        padding: const EdgeInsets.all(24),
        children: [
          const Text('Restore your one-time unlock on this device or a new one.'),
          const SizedBox(height: 24),
          FilledButton(
            onPressed: _loading ? null : _restore,
            child: _loading
                ? const SizedBox(
                    width: 20,
                    height: 20,
                    child: CircularProgressIndicator(strokeWidth: 2),
                  )
                : const Text('Restore'),
          ),
          if (_message != null) ...[
            const SizedBox(height: 16),
            Text(_message!),
          ],
          const SizedBox(height: 32),
          const Divider(),
          const SizedBox(height: 16),
          Text('Bought with UPI?', style: theme.textTheme.titleMedium),
          const SizedBox(height: 4),
          Text(
            'Enter the reference from checkout and the recovery code shown there. '
            'The unlock is issued only after the payment was confirmed.',
            style: theme.textTheme.bodySmall,
          ),
          const SizedBox(height: 16),
          TextField(
            controller: _reference,
            textCapitalization: TextCapitalization.characters,
            textInputAction: TextInputAction.next,
            autocorrect: false,
            decoration: const InputDecoration(
              labelText: 'Reference (FS-XXXXXX)',
              border: OutlineInputBorder(),
            ),
          ),
          const SizedBox(height: 12),
          TextField(
            controller: _code,
            textCapitalization: TextCapitalization.characters,
            autocorrect: false,
            decoration: const InputDecoration(
              labelText: 'Recovery code (XXXX-XXXX-XXXX-XXXX)',
              border: OutlineInputBorder(),
            ),
          ),
          const SizedBox(height: 16),
          FilledButton.tonal(
            onPressed: _upiLoading ? null : _restoreUpi,
            child: _upiLoading
                ? const SizedBox(
                    width: 20,
                    height: 20,
                    child: CircularProgressIndicator(strokeWidth: 2),
                  )
                : const Text('Restore UPI unlock'),
          ),
          if (_upiMessage != null) ...[
            const SizedBox(height: 16),
            Text(
              _upiMessage!,
              style: _upiOk
                  ? theme.textTheme.bodyMedium?.copyWith(color: theme.colorScheme.primary)
                  : theme.textTheme.bodyMedium,
            ),
          ],
          const SizedBox(height: 24),
          OutlinedButton(
            onPressed: () => context.go('/home'),
            child: const Text('Back to home'),
          ),
        ],
      ),
    );
  }
}
