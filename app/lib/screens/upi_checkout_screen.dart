import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:qr_flutter/qr_flutter.dart';
import 'package:url_launcher/url_launcher.dart';

import '../core/config.dart';
import '../core/theme.dart';
import '../providers/providers.dart';
import '../services/api_client.dart';

/// Direct-UPI checkout (NON-PLAY distribution).
///
/// The server issues a priced order with a unique reference and a claim secret.
/// The buyer pays the payee VPA, an operator confirms receipt server-side, and
/// only then does this screen receive a signed unlock token. Nothing here can
/// mark an order paid.
///
/// The pending order (including its claim secret) is persisted in secure
/// storage, so closing the app after paying does not lose the purchase: the
/// screen reopens on the same order and keeps polling for confirmation.
class UpiCheckoutScreen extends ConsumerStatefulWidget {
  const UpiCheckoutScreen({super.key});

  @override
  ConsumerState<UpiCheckoutScreen> createState() => _UpiCheckoutScreenState();
}

class _UpiCheckoutScreenState extends ConsumerState<UpiCheckoutScreen>
    with WidgetsBindingObserver {
  UpiOrder? _order;
  Timer? _poll;
  bool _loading = true;
  bool _creating = false;
  bool _checking = false;
  bool _unlocked = false;
  String? _error;
  String? _note;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _start();
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _poll?.cancel();
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    // Returning from the UPI app is exactly when confirmation may have landed.
    if (state == AppLifecycleState.resumed) _checkStatus();
  }

  /// Reuses a saved order when possible. A buyer who already paid must never be
  /// shown a fresh order (that is how people pay twice).
  Future<void> _start() async {
    _poll?.cancel();
    setState(() {
      _loading = true;
      _error = null;
      _note = null;
      _unlocked = false;
    });

    final store = ref.read(upiOrderStoreProvider);
    final saved = await store.load();
    if (!mounted) return;

    // Never drop a saved order because the clock passed its TTL: a buyer can
    // pay just before (or after) expiry and the server is the only authority on
    // whether it is still payable. Always ask it once before starting fresh.
    if (saved != null) {
      setState(() {
        _order = saved;
        _loading = false;
        _note = 'Checking whether your payment has been confirmed…';
      });
      _beginPolling(immediate: true);
      return;
    }
    if (!mounted) return;
    await _createOrder();
  }

  Future<void> _createOrder() async {
    if (_creating) return;
    _creating = true;
    _poll?.cancel();
    setState(() {
      _order = null;
      _loading = true;
      _error = null;
      _note = null;
      _unlocked = false;
    });

    try {
      final order = await ref.read(apiClientProvider).createUpiOrder();
      if (!mounted) return;
      if (order == null) {
        setState(() {
          _loading = false;
          _error = 'Could not reach the payment server. Check your connection and try again.';
        });
        return;
      }
      // Persist before showing it, so a crash here still leaves a recoverable
      // order (the buyer may already be looking at the QR).
      await ref.read(upiOrderStoreProvider).save(order);
      ref.invalidate(pendingUpiOrderProvider);
      if (!mounted) return;
      setState(() {
        _order = order;
        _loading = false;
      });
      _beginPolling();
    } finally {
      _creating = false;
    }
  }

  void _beginPolling({bool immediate = false}) {
    _poll?.cancel();
    _poll = Timer.periodic(const Duration(seconds: 5), (_) => _checkStatus());
    if (immediate) _checkStatus();
  }

  Future<void> _checkStatus() async {
    final order = _order;
    if (order == null || _checking || _unlocked) return;
    _checking = true;
    try {
      final status = await ref
          .read(apiClientProvider)
          .fetchUpiOrder(orderId: order.orderId, claimToken: order.claimToken);
      if (!mounted || status == null) return;

      if (status.paid) {
        _poll?.cancel();
        await ref.read(entitlementServiceProvider).activate(
              status.token!,
              originalTransactionId: status.originalTransactionId ?? order.reference,
            );
        await ref.read(upiOrderStoreProvider).clear();
        ref.invalidate(pendingUpiOrderProvider);
        ref.invalidate(unlockedProvider);
        if (!mounted) return;
        setState(() {
          _unlocked = true;
          _note = null;
        });
      } else if (status.status == 'expired') {
        _poll?.cancel();
        await ref.read(upiOrderStoreProvider).clear();
        ref.invalidate(pendingUpiOrderProvider);
        if (!mounted) return;
        setState(() => _note = 'This order expired before payment. Start a new one.');
      } else if (status.status == 'forgotten') {
        // The server has no record of this order; polling it can never succeed.
        _poll?.cancel();
        await ref.read(upiOrderStoreProvider).clear();
        ref.invalidate(pendingUpiOrderProvider);
        if (!mounted) return;
        await _createOrder();
      } else {
        setState(() => _note = 'Waiting for the payment to be confirmed…');
      }
    } finally {
      _checking = false;
    }
  }

  Future<void> _openPaymentLink() async {
    final link = _order?.paymentLink;
    if (link == null) return;
    try {
      final uri = Uri.parse(link);
      if (await canLaunchUrl(uri)) {
        await launchUrl(uri, mode: LaunchMode.externalApplication);
        return;
      }
    } catch (_) {
      // Fall through to the message below.
    }
    if (!mounted) return;
    setState(() => _note =
        'Could not open the secure checkout here. Open $link in a browser, or pay '
        '${_order?.payeeVpa} directly with the reference ${_order?.reference}.');
  }

  Future<void> _openUpiApp() async {
    final order = _order;
    if (order == null) return;
    try {
      final uri = Uri.parse(order.upiUri);
      if (await canLaunchUrl(uri)) {
        await launchUrl(uri, mode: LaunchMode.externalApplication);
        return;
      }
    } catch (_) {
      // Fall through to the manual instructions.
    }
    if (!mounted) return;
    setState(() => _note =
        'No UPI app could be opened here. Scan the QR, or pay ${order.payeeVpa} '
        '${AppConfig.labelForPaise(order.amountPaise)} with the reference ${order.reference}.');
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: const Text('UPI checkout')),
      body: ListView(
        padding: const EdgeInsets.all(24),
        children: [
          if (_loading)
            const Padding(
              padding: EdgeInsets.symmetric(vertical: 48),
              child: Center(child: CircularProgressIndicator()),
            )
          else if (_error != null)
            _ErrorBlock(message: _error!, onRetry: _createOrder)
          else if (_unlocked)
            _SuccessBlock(onContinue: () => context.go('/home'))
          else if (_order != null)
            _OrderBlock(
              order: _order!,
              note: _note,
              onOpenUpi: _openUpiApp,
              onPayOnline: _order?.paymentLink == null ? null : _openPaymentLink,
              onCheck: _checkStatus,
              onNewOrder: _createOrder,
            ),
        ],
      ),
    );
  }
}

class _OrderBlock extends StatelessWidget {
  const _OrderBlock({
    required this.order,
    required this.note,
    required this.onOpenUpi,
    required this.onCheck,
    required this.onNewOrder,
    this.onPayOnline,
  });

  final UpiOrder order;
  final String? note;
  final VoidCallback onOpenUpi;
  final VoidCallback? onPayOnline;
  final VoidCallback onCheck;
  final VoidCallback onNewOrder;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final expired = note != null && note!.startsWith('This order expired');

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Card(
          child: Padding(
            padding: const EdgeInsets.all(20),
            child: Row(
              children: [
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text('FocusShield Lifetime',
                          style: theme.textTheme.titleMedium),
                      const SizedBox(height: 4),
                      Text('One-time payment, no subscription',
                          style: theme.textTheme.bodySmall),
                    ],
                  ),
                ),
                Text(
                  AppConfig.labelForPaise(order.amountPaise),
                  style: theme.textTheme.headlineSmall
                      ?.copyWith(color: AppTheme.accent, fontWeight: FontWeight.w700),
                ),
              ],
            ),
          ),
        ),
        const SizedBox(height: 20),
        Center(
          child: Container(
            padding: const EdgeInsets.all(12),
            decoration: BoxDecoration(
              color: Colors.white,
              borderRadius: BorderRadius.circular(12),
            ),
            child: QrImageView(
              data: order.upiUri,
              size: 200,
              backgroundColor: Colors.white,
            ),
          ),
        ),
        const SizedBox(height: 12),
        Text('Scan with any UPI app, or open one below.',
            textAlign: TextAlign.center, style: theme.textTheme.bodySmall),
        const SizedBox(height: 20),
        _DetailRow(label: 'Pay to', value: order.payeeVpa),
        _DetailRow(label: 'Reference', value: order.reference),
        _DetailRow(
          label: 'Amount',
          value: AppConfig.labelForPaise(order.amountPaise),
        ),
        const SizedBox(height: 20),
        if (order.paymentLink != null) ...[
          FilledButton.icon(
            onPressed: onPayOnline,
            icon: const Icon(Icons.lock_outline),
            label: Text(
                'Pay ${AppConfig.labelForPaise(order.amountPaise)} securely'),
          ),
          const SizedBox(height: 4),
          Text(
            'UPI, cards and netbanking. Confirmed automatically — no waiting.',
            textAlign: TextAlign.center,
            style: theme.textTheme.bodySmall,
          ),
          const SizedBox(height: 12),
        ],
        FilledButton.icon(
          onPressed: onOpenUpi,
          icon: const Icon(Icons.open_in_new),
          label: const Text('Open UPI app'),
        ),
        const SizedBox(height: 8),
        OutlinedButton(onPressed: onCheck, child: const Text("I've paid — check status")),
        if (order.recoveryCode != null) ...[
          const SizedBox(height: 16),
          _RecoveryCard(reference: order.reference, code: order.recoveryCode!),
        ],
        if (note != null) ...[
          const SizedBox(height: 12),
          Text(
            note!,
            style: theme.textTheme.bodySmall?.copyWith(
              color: expired ? theme.colorScheme.error : AppTheme.neutral400,
            ),
          ),
        ],
        if (expired) ...[
          const SizedBox(height: 12),
          FilledButton(onPressed: onNewOrder, child: const Text('Start a new order')),
        ],
        const SizedBox(height: 24),
        Text(
          'This order is saved on this device. If you close the app after paying, '
          'come back to this screen and the unlock is claimed automatically once '
          'the payment is confirmed.',
          textAlign: TextAlign.center,
          style: theme.textTheme.bodySmall,
        ),
      ],
    );
  }
}

/// The one thing the buyer must keep if they ever reinstall: with the `FS-`
/// reference it claims the paid order on a new device.
class _RecoveryCard extends StatelessWidget {
  const _RecoveryCard({required this.reference, required this.code});

  final String reference;
  final String code;

  Future<void> _copy(BuildContext context) async {
    await Clipboard.setData(ClipboardData(text: '$reference $code'));
    if (!context.mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(
      const SnackBar(content: Text('Reference and recovery code copied')),
    );
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Container(
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: AppTheme.accent.withOpacity(0.08),
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: AppTheme.accent.withOpacity(0.4)),
      ),
      child: Row(
        children: [
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text('Save your recovery code', style: theme.textTheme.titleSmall),
                const SizedBox(height: 4),
                Text(
                  'Keep it with your reference $reference. Together they restore this '
                  'unlock on a new phone after a reinstall. Do not share it.',
                  style: theme.textTheme.bodySmall,
                ),
                const SizedBox(height: 8),
                SelectableText(
                  code,
                  style: theme.textTheme.titleMedium?.copyWith(
                    fontFamily: 'JetBrainsMono',
                    fontWeight: FontWeight.w700,
                    letterSpacing: 1.2,
                  ),
                ),
              ],
            ),
          ),
          IconButton(
            onPressed: () => _copy(context),
            icon: const Icon(Icons.copy),
            tooltip: 'Copy reference and recovery code',
          ),
        ],
      ),
    );
  }
}

class _DetailRow extends StatelessWidget {
  const _DetailRow({required this.label, required this.value});

  final String label;
  final String value;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 4),
      child: Row(
        children: [
          SizedBox(
            width: 92,
            child: Text(label, style: theme.textTheme.bodySmall),
          ),
          Expanded(
            child: SelectableText(
              value,
              style: theme.textTheme.bodyMedium
                  ?.copyWith(fontFamily: 'JetBrainsMono', fontWeight: FontWeight.w600),
            ),
          ),
        ],
      ),
    );
  }
}

class _SuccessBlock extends StatelessWidget {
  const _SuccessBlock({required this.onContinue});

  final VoidCallback onContinue;

  @override
  Widget build(BuildContext context) {
    return Column(
      children: [
        const SizedBox(height: 32),
        const Icon(Icons.check_circle, size: 64, color: AppTheme.accent),
        const SizedBox(height: 16),
        Text('Payment confirmed', style: Theme.of(context).textTheme.titleLarge),
        const SizedBox(height: 8),
        const Text('FocusShield is unlocked on this device.'),
        const SizedBox(height: 24),
        FilledButton(onPressed: onContinue, child: const Text('Continue')),
      ],
    );
  }
}

class _ErrorBlock extends StatelessWidget {
  const _ErrorBlock({required this.message, required this.onRetry});

  final String message;
  final VoidCallback onRetry;

  @override
  Widget build(BuildContext context) {
    return Column(
      children: [
        const SizedBox(height: 32),
        const Icon(Icons.error_outline, size: 56),
        const SizedBox(height: 16),
        Text(message, textAlign: TextAlign.center),
        const SizedBox(height: 24),
        FilledButton(onPressed: onRetry, child: const Text('Try again')),
      ],
    );
  }
}
