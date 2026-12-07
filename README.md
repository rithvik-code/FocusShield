# FocusShield

On-device ad blocker + focus timer. **One-time (non-consumable) unlock** — never a subscription.

- **Android:** real local-VPN DNS sinkhole that fails open with a visible warning.
- **iOS:** Safari content blocker extension, in-app filtered WebView, optional DoH profile (not system-wide — see below).
- **Backend:** IAP verification, signed entitlement tokens, signed blocklist bundles.

## Repo layout

```
app/          Flutter application
  lib/        Dart UI, services, providers
  test/       Unit + widget tests
  android/    Kotlin VPN service, DNS packet codec, plugin, boot receiver
  ios/        Swift content blocker, filtered WebView, Keychain store
backend/      Node verification + blocklist service
docs/         Architecture, IAP setup, blocklist pipeline
```

## Prerequisites

| Tool | Version |
| --- | --- |
| Flutter | 3.19+ (developed against 3.24.5 / Dart 3.5.4) |
| Android SDK | API 34, **JDK 17** (AGP 8.1 / Gradle 8.3 do not support JDK 25) |
| Xcode | 15+ for the iOS targets |
| Node | 20+ for the backend |

## Backend

```bash
cd backend
cp .env.example .env          # fill keys, or: npm run gen-keys and merge .env.keys
npm install
npm run dev                   # http://127.0.0.1:8787
npm test                      # 14 tests
npm run typecheck
```

`GET /health` and `GET /blocklist` are unauthenticated; verification endpoints are rate limited. `GET /entitlements` returns billing records, so it requires an `ADMIN_API_KEY` bearer and is disabled entirely when that variable is unset.

## App

```bash
cd app
flutter pub get
flutter analyze               # expected: No issues found
flutter test                  # 22 tests

flutter run \
  --dart-define=BACKEND_URL=http://127.0.0.1:8787 \
  --dart-define=ENTITLEMENT_PUBLIC_KEY=<base64 raw 32-byte Ed25519 public key>
```

On the Android emulator the host machine is `10.0.2.2`, so use `--dart-define=BACKEND_URL=http://10.0.2.2:8787`.

The entitlement public key is public by design. The **private** key lives only in the backend env — never in the app or this repo.

### Android

Enable blocking from **Blocker** in the app; the first toggle shows the system VPN consent dialog and the foreground-service notification.

How filtering works:

- The TUN interface only routes a virtual resolver address (`10.111.222.2/32`), so every non-DNS packet bypasses the VPN and the phone keeps working normally.
- Queries for blocked hosts get an `NXDOMAIN` reply built on-device; nothing is logged.
- Allowed queries are forwarded to the chosen upstream (Cloudflare / Google / Quad9) over a `protect()`ed socket.
- If the tunnel cannot be established the service stops, stores the reason, notices the user and the Blocker screen shows a warning (fail open).

Blocklist sync: the app ships `assets/blocklists/base.txt`, seeds it on first launch, then refreshes from `/blocklist`. A refresh is only applied when **both** the SHA-256 and the Ed25519 signature over `"<version>\n<sha256>"` verify; updates are written to a temp file and renamed, so a failed verification or crash leaves the previous list intact.

Signing a release build: replace `signingConfig = signingConfigs.debug` in `app/android/app/build.gradle` with your upload keystore (see `docs/iap-setup.md`).

### iOS

The Swift sources are in `app/ios/ContentBlocker`, `app/ios/FocusShield`, `app/ios/Shared` and `app/ios/DoHProfile`. `flutter create` generated the Runner project; open `app/ios/Runner.xcworkspace` in Xcode and:

1. Add a **Content Blocker Extension** target named `ContentBlocker`, add `ContentBlockerRequestHandler.swift` + `Info.plist`, and bundle `blocklist.json`.
2. Add `FilteredWebView.swift`, `EntitlementStore.swift` and `DoHProfileHelper.swift` to the Runner target.
3. Add an App Group shared by Runner and the extension if you later move blocklist updates into the shared container.

iOS scoping is honest: Safari filtering via the extension and in-app WebView filtering only. Other apps and browsers are not filtered; a DoH configuration profile is opt-in and can be removed at any time.

## IAP

Product id `focusshield_unlock` (non-consumable) in App Store Connect and Google Play Console. Verification is server-side only; the client never sees a store secret. See `docs/iap-setup.md`.

### How the money reaches you

Sales run through Google Play Billing. Play collects the payment — buyers in India can choose UPI inside Play's checkout — and pays out to the **bank account on your Play developer payments profile**. A personal UPI ID cannot be the payout destination, so that is the account the money lands in.

1. Play Console → **Monetise → Products → In-app products**: create `focusshield_unlock` as a one-time product and set the price.
2. Play Console → **Setup → Payments profile**: complete it and confirm the bank account payouts go to.
3. Play Console → **Testing → License testing**: add test accounts so internal/closed-test purchases are free.
4. Set `GOOGLE_SERVICE_ACCOUNT_JSON` (with the Play Developer API enabled) on the backend, or every purchase verifies as unavailable and no unlock is issued.

Do **not** put a UPI QR or an outside payment page in the app for this unlock: Play's payments policy requires Play Billing for digital content, and a static QR cannot verify anything — the image is shareable, a buyer can skip paying, and the app would have to trust the client to grant the unlock.

Entitlement rules live in `EntitlementService` (`app/lib/services/entitlement_service.dart`):

- signed token verified locally with the embedded public key;
- backend re-verification on launch/restore;
- 7-day offline grace, then a graceful downgrade (token kept for recovery);
- `pending`/Ask-to-Buy and refund/revocation both handled without breaking the UI.

Server-side hardening:

- `/verify/*` checks the purchase against the store API before signing anything.
- `/restore` requires the store-issued purchase token as proof, so a guessed transaction id cannot mint an entitlement.
- `/entitlements` is admin-only and off unless `ADMIN_API_KEY` is set.
- When store verification is unreachable the backend answers `503` with `retry: true` instead of reporting "not purchased", so a paying customer is never wrongly locked out.

## Privacy

Filtering is on-device. No browsing history, DNS queries or query logs are stored or uploaded. See `PRIVACY.md` and `SECURITY.md`.

## Verification status

Verified in this environment: `flutter analyze` (clean), `flutter test` (22/22), backend `npm run typecheck` (clean) and `npm test` (14/14), plus the backend dev server answering `/health` and `/blocklist`.

Not verified here, because the toolchain is unavailable on this machine: Kotlin compilation and an APK build (no Android SDK), Swift compilation and an iOS build (no Xcode), and any on-device blocking, purchase or restore flow against sandbox stores.
"# FocusShield" 
