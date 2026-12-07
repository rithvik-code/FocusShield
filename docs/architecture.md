# Architecture

## Components
- Flutter app (Riverpod + go_router) — UI, timer engine, local DB (sqflite), secure storage.
- Android: `FocusVpnService` (VpnService) DNS sinkhole; `BlocklistStore`/`BlocklistUpdater`; `BootReceiver`; `BlockerPlugin` method channel.
- iOS: Safari content blocker extension; `FilteredWebView`; `EntitlementStore` (Keychain); optional DoH profile.
- Backend: Web Fetch handler (`createApp`) verifying purchases with Google/Apple and issuing Ed25519 entitlement tokens; serves signed blocklist bundles.

## Entitlement flow
1. Client purchase via store SDK.
2. Client sends purchase token to backend `/verify/*`.
3. Backend verifies with store API, persists record, issues signed entitlement token.
4. Client stores token in secure storage; verifies signature locally.
5. Offline grace: 7 days since last verification; after that, downgrade.
6. Restore: `/restore` re-verifies stored original transaction id and re-issues token.
7. Revocation: backend re-check returns not-unlocked -> client clears token.

## Blocking
- Android: local VPN captures DNS; blocked domains -> NXDOMAIN; allowlist/custom rules override.
- iOS: Safari content blocker JSON + in-app WebView filtering; optional DoH profile. Never claimed as system-wide.
```
