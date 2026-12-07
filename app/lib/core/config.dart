/// Application-wide configuration.
///
/// Secrets (API keys, etc.) must never live here. The entitlement public key is
/// public by design and is used to verify signed entitlement tokens locally.
class AppConfig {
  AppConfig._();

  static const String appName = 'FocusShield';
  static const String productId = 'focusshield_unlock';

  /// Backend base URL. Override with --dart-define=BACKEND_URL=...
  static const String backendUrl = String.fromEnvironment(
    'BACKEND_URL',
    defaultValue: 'http://127.0.0.1:8787',
  );

  /// Ed25519 public key (base64, raw 32 bytes) used to verify entitlement tokens.
  /// Override with --dart-define=ENTITLEMENT_PUBLIC_KEY=...
  static const String entitlementPublicKeyBase64 = String.fromEnvironment(
    'ENTITLEMENT_PUBLIC_KEY',
    defaultValue: 'r6Xn/IBPkMtX+NwzoM5hKwouFzuc+3tN1Q//eOs42QQ=',
  );

  static const String entitlementKeyId = 'dev-kid-1';

  /// Offline grace window after last successful verification (7 days).
  static const Duration offlineGrace = Duration(days: 7);

  /// Blocklist refresh interval.
  static const Duration blocklistRefresh = Duration(hours: 24);

  /// Direct-UPI checkout. NON-PLAY DISTRIBUTION ONLY: Google Play requires its
  /// own billing for this unlock, so a Play build must leave this false.
  /// Enable with --dart-define=UPI_CHECKOUT=true.
  static const bool upiCheckoutEnabled =
      bool.fromEnvironment('UPI_CHECKOUT', defaultValue: false);

  /// Displayed plan price. The server decides the real amount per order; keep
  /// this in sync with the backend's UPI_PRICE_PAISE.
  static const int upiPricePaise =
      int.fromEnvironment('UPI_PRICE_PAISE', defaultValue: 19900);

  static String get upiPriceLabel => '₹${(upiPricePaise / 100).round()}';

  static String labelForPaise(int paise) => '₹${(paise / 100).round()}';
}
