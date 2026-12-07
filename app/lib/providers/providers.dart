import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../data/db.dart';
import '../services/api_client.dart';
import '../services/blocker_bridge.dart';
import '../services/blocklist_service.dart';
import '../services/entitlement_service.dart';
import '../services/hosts_matcher.dart';
import '../services/purchase_service.dart';
import '../services/upi_order_store.dart';

final appDatabaseProvider = Provider<AppDatabase>((ref) => AppDatabase.instance);

final apiClientProvider = Provider<ApiClient>((ref) => ApiClient());

final entitlementServiceProvider = Provider<EntitlementService>((ref) => EntitlementService());

final blockerBridgeProvider = Provider<BlockerBridge>((ref) => BlockerBridge());

final hostsMatcherProvider = Provider<HostsMatcher>((ref) {
  return HostsMatcher(db: ref.read(appDatabaseProvider));
});

final blocklistServiceProvider = Provider<BlocklistService>((ref) {
  return BlocklistService(api: ref.read(apiClientProvider), db: ref.read(appDatabaseProvider));
});

final purchaseServiceProvider = Provider<PurchaseService>((ref) {
  final entitlement = ref.read(entitlementServiceProvider);
  final api = ref.read(apiClientProvider);
  return PurchaseService(
    entitlement: entitlement,
    // A verified purchase must flip the UI immediately, not after a restart.
    onEntitlementActivated: () => ref.invalidate(unlockedProvider),
    backendVerify: ({required platform, required productId, required purchaseToken, originalTransactionId}) async {
      if (platform == 'android') {
        return api.verifyGoogle(productId: productId, purchaseToken: purchaseToken);
      }
      return api.verifyApple(productId: productId, purchaseToken: purchaseToken, originalTransactionId: originalTransactionId);
    },
  );
});

/// The buyer's saved direct-UPI order, kept in secure storage so it survives an
/// app restart. Null when there is nothing pending.
final upiOrderStoreProvider = Provider<UpiOrderStore>((ref) => UpiOrderStore());

final pendingUpiOrderProvider = FutureProvider<UpiOrder?>((ref) {
  return ref.read(upiOrderStoreProvider).load();
});

/// Async notifier for unlocked state.
final unlockedProvider = FutureProvider<bool>((ref) async {
  final e = ref.read(entitlementServiceProvider);
  await e.load();
  return e.isUnlocked;
});
