import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:in_app_purchase/in_app_purchase.dart';

import '../core/config.dart';
import 'entitlement_service.dart';

/// Where the one-time checkout currently stands. The UI renders this state
/// instead of guessing, so a failure is always visible to the user.
enum PurchasePhase {
  idle,
  loading,
  processing,
  pending,
  success,
  canceled,
  error,
  unavailable,
  productMissing,
}

@immutable
class PurchaseState {
  const PurchaseState(this.phase, {this.message});

  final PurchasePhase phase;
  final String? message;

  bool get busy =>
      phase == PurchasePhase.loading || phase == PurchasePhase.processing;
}

/// Wraps `in_app_purchase` and routes successful purchases through backend
/// verification + entitlement activation.
///
/// Every store call is guarded: a missing plugin (web/desktop), a missing
/// product or a store error always lands in [state], never in a silent failure.
class PurchaseService {
  PurchaseService({
    required this.entitlement,
    required this.backendVerify,
    this.onEntitlementActivated,
  });

  final EntitlementService entitlement;

  /// Calls backend /verify/* and returns the parsed JSON (or null on failure).
  final Future<Map<String, dynamic>?> Function({
    required String platform,
    required String productId,
    required String purchaseToken,
    String? originalTransactionId,
  }) backendVerify;

  /// Invoked once a verified purchase has unlocked the app, so the
  /// entitlement provider can be refreshed immediately.
  final VoidCallback? onEntitlementActivated;

  static const _unavailableMessage =
      'Purchases only work in the Play Store / App Store build. A browser or a '
      'sideloaded APK has no store to charge, so nothing can be bought here.';

  static const _productMissingMessage =
      'focusshield_unlock is not on sale yet. Create it as a one-time product '
      '(Play Console → Monetise → Products → In-app products, or App Store '
      'Connect), then try again.';

  // The store plugin has no web implementation, so accessing the instance
  // outside a mobile build throws. Resolve it lazily and treat that as
  // "store unavailable" instead of crashing the screen.
  InAppPurchase? _iapCache;
  bool _iapMissing = false;

  InAppPurchase? get _iap {
    if (_iapMissing) return null;
    final cached = _iapCache;
    if (cached != null) return cached;
    try {
      return _iapCache = InAppPurchase.instance;
    } catch (e) {
      debugPrint('in_app_purchase unavailable: $e');
      _iapMissing = true;
      return null;
    }
  }

  final ValueNotifier<PurchaseState> state =
      ValueNotifier(const PurchaseState(PurchasePhase.idle));

  StreamSubscription<List<PurchaseDetails>>? _sub;
  List<ProductDetails> products = const [];
  bool available = false;
  bool _initialized = false;
  bool _disposed = false;
  ProductDetails? _product;

  ProductDetails? get product => _product;

  void _set(PurchasePhase phase, [String? message]) {
    if (_disposed) return;
    state.value = PurchaseState(phase, message: message);
  }

  /// Loads the store connection and the product. Safe to call repeatedly.
  Future<void> init({bool force = false}) async {
    if (_initialized && !force) return;
    _initialized = true;
    _set(PurchasePhase.loading, 'Opening the store…');

    try {
      final iap = _iap;
      if (iap == null) {
        available = false;
        _set(PurchasePhase.unavailable, _unavailableMessage);
        return;
      }

      try {
        available = await iap.isAvailable();
      } catch (e) {
        debugPrint('isAvailable failed: $e');
        available = false;
      }
      if (!available) {
        _set(PurchasePhase.unavailable, _unavailableMessage);
        return;
      }

      _sub ??= iap.purchaseStream.listen(
        _onPurchases,
        onDone: () => _sub?.cancel(),
        onError: (Object e) => _set(PurchasePhase.error, 'Store error: $e'),
      );

      final resp = await iap.queryProductDetails({AppConfig.productId});
      products = resp.productDetails;
      _product = products.isEmpty ? null : products.first;
      if (_product == null) {
        _set(PurchasePhase.productMissing, _productMissingMessage);
        return;
      }
      _set(PurchasePhase.idle);
    } catch (e) {
      debugPrint('purchase init failed: $e');
      available = false;
      _set(PurchasePhase.unavailable, _unavailableMessage);
      return;
    }

    // Recover any purchase made on another device / an interrupted session.
    // A failure here must not block buying, so it is reported separately.
    try {
      await _iap?.restorePurchases();
    } catch (e) {
      debugPrint('restore on init failed: $e');
    }
  }

  Future<void> buy() async {
    await init();

    final iap = _iap;
    if (!available || iap == null) {
      _set(PurchasePhase.unavailable, _unavailableMessage);
      return;
    }
    if (_product == null) {
      // The product list may have been empty on the first attempt; retry once.
      await init(force: true);
      if (_product == null) {
        _set(PurchasePhase.productMissing, _productMissingMessage);
        return;
      }
    }

    _set(PurchasePhase.processing, 'Confirm the purchase in the store…');
    try {
      await iap.buyNonConsumable(
        purchaseParam: PurchaseParam(productDetails: _product!),
      );
    } catch (e) {
      debugPrint('buy failed: $e');
      _set(PurchasePhase.error, 'Could not start the purchase: $e');
    }
  }

  Future<void> restore() async {
    await init();
    final iap = _iap;
    if (!available || iap == null) {
      _set(PurchasePhase.unavailable, _unavailableMessage);
      return;
    }
    _set(PurchasePhase.processing, 'Checking your store account…');
    try {
      await iap.restorePurchases();
    } catch (e) {
      _set(PurchasePhase.error, 'Restore failed: $e');
    }
  }

  Future<void> _onPurchases(List<PurchaseDetails> purchases) async {
    for (final p in purchases) {
      switch (p.status) {
        case PurchaseStatus.pending:
          // Ask-to-Buy / pending approval: keep the UI honest, change nothing.
          _set(PurchasePhase.pending, 'Waiting for the store to approve this purchase…');
          break;
        case PurchaseStatus.error:
          _set(PurchasePhase.error, p.error?.message ?? 'The store reported an error.');
          break;
        case PurchaseStatus.purchased:
        case PurchaseStatus.restored:
          await _verifyAndActivate(p);
          break;
        case PurchaseStatus.canceled:
          _set(PurchasePhase.canceled, 'Purchase canceled. Nothing was charged.');
          break;
      }
      if (p.pendingCompletePurchase) {
        await _iap?.completePurchase(p);
      }
    }
  }

  Future<void> _verifyAndActivate(PurchaseDetails p) async {
    final platform =
        defaultTargetPlatform == TargetPlatform.iOS ? 'ios' : 'android';
    // Android: purchaseID is the order id; verification uses the purchase token
    // from serverVerificationData. iOS: serverVerificationData is the JWS receipt.
    final token = p.verificationData.serverVerificationData.isNotEmpty
        ? p.verificationData.serverVerificationData
        : p.purchaseID ?? '';
    final originalTx = p.purchaseID;

    _set(PurchasePhase.processing, 'Verifying the purchase…');
    Map<String, dynamic>? res;
    try {
      res = await backendVerify(
        platform: platform,
        productId: p.productID,
        purchaseToken: token,
        originalTransactionId: originalTx,
      );
    } catch (e) {
      debugPrint('verification call failed: $e');
      res = null;
    }

    if (res != null && res['unlocked'] == true && res['token'] is String) {
      await entitlement.activate(
        res['token'] as String,
        originalTransactionId:
            (res['originalTransactionId'] ?? originalTx) as String?,
      );
      onEntitlementActivated?.call();
      _set(PurchasePhase.success, 'Unlocked. Thank you!');
      return;
    }

    if (res == null) {
      // Payment may well have succeeded; the backend was unreachable.
      _set(
        PurchasePhase.error,
        'The payment went through but verification could not be reached. '
        'Your purchase is not lost — tap "Restore purchase" in a moment.',
      );
      return;
    }
    _set(
      PurchasePhase.pending,
      'The store has not confirmed this purchase yet (${res['status'] ?? 'pending'}). '
      'Tap "Restore purchase" in a moment.',
    );
  }

  Future<void> dispose() async {
    _disposed = true;
    await _sub?.cancel();
  }
}
