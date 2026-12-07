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
npm test                      # 23 tests
npm run typecheck
```

`GET /health` and `GET /blocklist` are unauthenticated; verification endpoints are rate limited. `GET /entitlements` returns billing records, so it requires an `ADMIN_API_KEY` bearer and is disabled entirely when that variable is unset.

## App

```bash
cd app
flutter pub get
flutter analyze               # expected: No issues found
flutter test                  # 27 tests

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

## Direct UPI checkout (non-Play distribution only)

Google Play requires its own billing for this unlock, so this path exists for builds you ship yourself (direct APK / your own site). A Play build must be compiled with `UPI_CHECKOUT` left off.

How a purchase works:

1. The app asks the backend for an order. The **server** sets the price and payee; the request cannot choose either.
2. The backend returns a unique reference (`FS-XXXXXX`), a UPI intent (`upi://pay?...`) and a claim secret that only this buyer holds.
3. The buyer pays the payee VPA. Nothing is unlocked yet — the app polls and the server keeps answering `pending`.
4. You confirm receipt on the operator page (`/admin/upi`, below) or via `POST /upi/orders/:id/confirm` with `Authorization: Bearer $ADMIN_API_KEY`.
5. The next poll returns a server-signed Ed25519 unlock, which the app verifies with its embedded public key before unlocking. A pending or expired order never yields a token.

### Confirming without curl: `/admin/upi`

Open `http://127.0.0.1:8787/admin/upi` (or your deployed host), paste `ADMIN_API_KEY`, and you get Pending / Paid / Expired / All tabs with a **Confirm paid** button per order. The key is kept in that tab's `sessionStorage` and sent as a Bearer header; the page itself contains no secret, and the API still does all the checking. An expired order shows **Confirm late** for money that arrived just after the TTL.

```bash
# equivalent API calls, if you prefer a terminal
curl http://127.0.0.1:8787/upi/orders?status=pending -H "Authorization: Bearer $ADMIN_API_KEY"
curl -X POST http://127.0.0.1:8787/upi/orders/FS-XXXXXX/confirm -H "Authorization: Bearer $ADMIN_API_KEY"
curl -X POST "http://127.0.0.1:8787/upi/orders/FS-XXXXXX/confirm?allowExpired=1" -H "Authorization: Bearer $ADMIN_API_KEY"
```

### What happens after payment

- **The buyer closes the app before confirming.** The order (including its claim secret) is saved in secure storage on the device. Reopening checkout resumes that same order and claims the unlock; the paywall shows an "Order FS-XXXXXX is still open" card so it is not hidden. A fresh order is only created when the old one has expired.
- **The buyer closes the app after you confirm.** Nothing was lost: on the next open the saved order polls once immediately, gets the signed unlock, and clears itself.
- **The backend restarts.** Orders and entitlements are written to disk (`UPI_ORDER_STORE_PATH`, `STORE_PATH`) with atomic temp-file + rename writes, so both pending orders and paid/confirmed ones survive. A buyer's claim secret still resolves after a restart.
- **The money arrives after the order expired.** Refusing would take payment and give nothing, so expired orders can be confirmed deliberately (`Confirm late` / `?allowExpired=1`).
- **The order is confirmed twice.** Confirmation is idempotent; the same order keeps returning the same signed entitlement.
- **The app's saved order is unknown to the server** (data wiped, different deployment). Checkout drops the dead order and starts a new one instead of polling forever.
- **The buyer returns from the UPI app.** The screen re-checks on app resume, not only on the 5-second timer.
- **The buyer reinstalls or moves to a new phone.** They use **Restore purchase → Bought with UPI?** with the `FS-XXXXXX` reference plus the recovery code shown at checkout. The server re-issues the same signed unlock, but only because the order is already marked paid.

### What the unlock actually gives you

The paid tier is enforced, not just advertised. Every gate reads the same `unlockedProvider`, which is backed by the signed token:

- **Identity** — a gold `ProBadge` in the home app bar and settings, a gradient “Your focus, unlocked” card on home, and a one-time “You're Pro” welcome dialog after the first successful claim.
- **Timer** — free is capped at 25 minutes with Focus only; Pro unlocks 2-hour sessions, the 50/90/120-minute presets, Deep work and Pomodoro.
- **Blocker** — custom allow/block rules remain Pro-only.
- **Stats** — the 7-day trend chart and day streak sit behind `ProGate`; totals and history stay free.
- **Export** — sessions and rules are serialised to JSON on the clipboard.
- **Silent claim** — opening the app after paying checks the saved order once and activates the unlock without visiting checkout.

### Automatic confirmation with Razorpay (optional)

With three env vars set, checkout also offers a hosted Razorpay payment link and the webhook confirms the order by itself — no admin click:

```bash
RAZORPAY_KEY_ID=rzp_test_xxxxxxxx      # Dashboard → Account & Settings → API Keys
RAZORPAY_KEY_SECRET=xxxxxxxxxxxxxxxx
RAZORPAY_WEBHOOK_SECRET=whsec_xxxxxxxx # the secret you type when creating the webhook
```

**Keys to create**

1. Sign up at dashboard.razorpay.com and complete KYC (needed for settlements; Test mode works before that).
2. Switch to **Test mode**, then **Account & Settings → API Keys → Generate Test Key**. Copy the Key ID and Key Secret — those are the first two vars.
3. **Settings → Webhooks → Add New Webhook**:
   - URL: `https://<your-public-domain>/webhooks/razorpay` (must be public HTTPS; `127.0.0.1` cannot receive it)
   - Active events: `payment_link.paid` (optionally also `payment.captured`)
   - Secret: generate 32+ random chars, paste it there and into `RAZORPAY_WEBHOOK_SECRET`
4. Repeat in **Live mode** with live keys when you go live.

Behaviour:

- `POST /upi/orders` creates the local order first, then a Razorpay payment link (`reference_id` = `FS-XXXXXX`, `notes.orderId`). A Razorpay outage only omits the link — the direct-UPI QR still works.
- `POST /webhooks/razorpay` verifies `X-Razorpay-Signature` = HMAC-SHA256(raw body, secret) in constant time, rejects a forged signature with `401`, refuses an amount that does not match the stored order, and is idempotent on replay.
- A confirmed webhook runs the same `markPaid` + entitlement write as the operator console, so the app's normal polling claims the unlock within 5 seconds.
- `payment_link.paid`, `payment.captured` and `order.paid` are accepted; anything else is acknowledged and ignored.

### Restoring on a new device

At checkout the app shows a **recovery code** like `ABCD-EFGH-JKLM-NPQR` (16 unambiguous characters, 80 bits) next to the reference, with a copy button. It is shown once, stored server-side only as a SHA-256 hash, and is the only thing that proves ownership after a reinstall — the reference alone is visible in the payment note, so it is not enough.

The buyer opens **Restore purchase**, enters the reference and code, and the app calls `POST /upi/restore`:

```bash
curl -X POST http://127.0.0.1:8787/upi/restore \
  -H 'content-type: application/json' \
  -d '{"reference":"FS-XXXXXX","recoveryCode":"ABCD-EFGH-JKLM-NPQR"}'
```

- Paid order → `{ unlocked: true, token, payload }`, the same entitlement as the original device.
- Pending order → `{ unlocked: false, status: "pending" }`; nothing is issued until you confirm.
- Wrong code or unknown reference → one generic `403` (no order enumeration), and attempts are limited to 10 per 10 minutes per IP.
- The code is accepted with or without dashes, in any case.

### Configure

| Variable | Meaning |
| --- | --- |
| `UPI_PAYEE_VPA` | Your VPA, e.g. `itzrithvik769@okaxis`. Setting a valid one turns the endpoints on. |
| `UPI_PAYEE_NAME` | Name shown in the UPI app (default `FocusShield`). |
| `UPI_PRICE_PAISE` | Price in paise (`19900` = INR 199). Must match the app's displayed price. |
| `UPI_ORDER_TTL_MINUTES` | How long an unpaid order stays payable (default 30). |
| `UPI_ORDER_STORE_PATH` | JSON file for pending/paid orders (default `./data/upi-orders.json`). Always written. |
| `STORE_PATH` | JSON file for entitlement records (default `./data/store.json`). Always written. |
| `ADMIN_API_KEY` | Bearer secret for `/entitlements`, the order list and confirmations. Use a long random value. |

App build (and keep the displayed price in sync):

```bash
flutter build apk --dart-define=UPI_CHECKOUT=true \
  --dart-define=UPI_PRICE_PAISE=19900 \
  --dart-define=BACKEND_URL=https://your-backend.example.com
```

Security notes: the amount and VPA are never client-controlled; a caller cannot confirm its own payment; the claim secret is stored only as a SHA-256 hash and the operator never sees it; orders expire on read; a paid order is idempotent, so re-polling is safe. Orders and entitlements always persist to disk, so a restart cannot lose a payment or an issued unlock.

**How do you know someone paid?** The app cannot — and must not be trusted to say so. The only evidence is the credit in your own UPI app / bank statement: it arrives with the order's `FS-XXXXXX` reference as the note, and you match that reference in `/admin/upi` before confirming. The server will not sign an unlock until you do. That is also why confirmation is manual: without a payment gateway or merchant account there is no webhook to trust. If you later get a PSP (Razorpay, Cashfree, etc.), its signed webhook can call the same confirm path so this step becomes automatic.

Limitations worth knowing: confirmation is manual, so a buyer waits until you confirm. Cross-device restore needs the recovery code shown at checkout — a buyer who lost both the code and the reference must contact you with proof of payment. Orders created before recovery codes existed cannot be restored on a new device; their original install still works.

## Privacy

Filtering is on-device. No browsing history, DNS queries or query logs are stored or uploaded. See `PRIVACY.md` and `SECURITY.md`.

## Verification status

Verified in this environment: `flutter analyze` (clean), `flutter test` (46/46), backend `npm run typecheck` (clean) and `npm test` (43/43), plus live round trips against the dev server: `POST /upi/orders` → `pending` → admin `confirm` → signed `upi` token, and create → forged webhook `401` → signed webhook `200` → claim `unlocked` → backend restart → claim still `unlocked`. The launch-time claim, late-payment, admin-page and cross-device restore paths are covered by automated tests.

Not verified here, because the toolchain is unavailable on this machine: Kotlin compilation and an APK build (no Android SDK), Swift compilation and an iOS build (no Xcode), and any on-device blocking, purchase or restore flow against sandbox stores.
"# FocusShield" 
