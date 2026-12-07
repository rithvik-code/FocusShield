# IAP Setup

Product id (both stores): `focusshield_unlock` — **Non-consumable** (one-time). Never a subscription.

## Google Play
1. Create the in-app product in Play Console as non-consumable.
2. Create a service account with Android Publisher API access; download JSON key.
3. Set `GOOGLE_SERVICE_ACCOUNT_JSON` and `GOOGLE_PACKAGE_NAME` in backend env.
4. Backend calls `purchases.products.get` and acknowledges server-side.

## Apple
1. Create the IAP in App Store Connect as non-consumable.
2. Generate an In-App Purchase key (.p8); note Key ID and Issuer ID.
3. Set `APPLE_ISSUER_ID`, `APPLE_KEY_ID`, `APPLE_PRIVATE_KEY_PEM`, `APPLE_BUNDLE_ID`.
4. Backend calls App Store Server API `/inApps/v1/transactions/{id}`.

## Entitlement key
Run `npm run gen-keys` in backend; merge `.env.keys` into `.env`; embed the public key in the client via `--dart-define=ENTITLEMENT_PUBLIC_KEY=...`.

## Restore / revocation
Client calls `/restore` with original transaction id. Backend re-verifies with store and re-issues or revokes.
```
