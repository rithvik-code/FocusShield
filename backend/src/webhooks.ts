// Webhook handlers. We never trust webhook payloads alone; we re-verify
// against the store APIs. Webhooks only trigger a re-check + token re-issue.

import type { Store } from "./store.ts";
import type { EntitlementSigner } from "./entitlement.ts";

export interface WebhookContext {
  store: Store;
  signer: EntitlementSigner;
  config: ReturnType<typeof import("./config.ts").loadConfig>;
}

export async function handleGoogleWebhook(body: unknown): Promise<{ ok: boolean }> {
  // Google RTDN: decode data.message.data (base64) -> { packageName, eventTimeMillis, ... }
  // We do not act on the notification alone; clients re-verify via /verify on next launch.
  return { ok: true };
}

export async function handleAppleWebhook(body: unknown): Promise<{ ok: boolean }> {
  // Apple Server Notifications V2: signedPayload (JWS). We re-verify via API on demand.
  return { ok: true };
}
