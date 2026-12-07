import { loadConfig, type AppConfig } from "./config.ts";
import { EntitlementSigner } from "./entitlement.ts";
import { MemoryStore, FileStore, type Store } from "./store.ts";
import { encryptToken, decryptToken } from "./crypto-utils.ts";
import { verifyGooglePurchase, acknowledgeGooglePurchase } from "./verify/google.ts";
import { verifyAppleTransaction } from "./verify/apple.ts";
import { buildBlocklistBundle } from "./blocklists.ts";
import { RateLimiter } from "./rate-limit.ts";
import { randomUUID, createHash, timingSafeEqual } from "node:crypto";

export interface AppDeps {
  config?: AppConfig;
  store?: Store;
  signer?: EntitlementSigner;
}

export interface App {
  handle: (req: Request) => Promise<Response>;
  config: AppConfig;
  store: Store;
  signer: EntitlementSigner;
}

function json(data: unknown, status = 200, headers: Record<string, string> = {}): Response {
  return new Response(JSON.stringify(data), {
    status,
    headers: { "content-type": "application/json; charset=utf-8", ...headers },
  });
}

function corsHeaders(origin: string, allowed: string): Record<string, string> {
  const allow = allowed === "*" || allowed === origin ? origin : allowed;
  return {
    "access-control-allow-origin": allow,
    "access-control-allow-methods": "GET,POST,OPTIONS",
    "access-control-allow-headers": "content-type,authorization",
    "access-control-max-age": "600",
  };
}

/// Length-independent constant-time string comparison.
function constantTimeEqual(a: string, b: string): boolean {
  const ha = createHash("sha256").update(a, "utf8").digest();
  const hb = createHash("sha256").update(b, "utf8").digest();
  return timingSafeEqual(ha, hb);
}

function isAdminRequest(req: Request, config: AppConfig): boolean {
  if (!config.adminApiKey) return false;
  const match = /^Bearer\s+(.+)$/i.exec(req.headers.get("authorization") ?? "");
  return match !== null && constantTimeEqual(match[1]!.trim(), config.adminApiKey);
}

async function readJson(req: Request): Promise<Record<string, unknown>> {
  try {
    const t = await req.text();
    if (!t) return {};
    return JSON.parse(t) as Record<string, unknown>;
  } catch {
    return {};
  }
}

export function createApp(deps: AppDeps = {}): App {
  const config = deps.config ?? loadConfig();
  const store =
    deps.store ??
    (config.databaseUrl
      ? // Postgres adapter not implemented in this build; fall back to file store.
        new FileStore("./data/store.json")
      : new MemoryStore());
  const signer =
    deps.signer ??
    new EntitlementSigner(
      config.entitlement.privateKeyBase64,
      config.entitlement.publicKeyBase64,
      config.entitlement.keyId
    );

  const limiter = new RateLimiter(60_000, 60);

  async function handle(req: Request): Promise<Response> {
    const url = new URL(req.url);
    const origin = req.headers.get("origin") ?? "";
    const cors = corsHeaders(origin || config.corsOrigin, config.corsOrigin);

    if (req.method === "OPTIONS") {
      return new Response(null, { status: 204, headers: cors });
    }

    const ip = req.headers.get("x-forwarded-for") ?? "local";
    const rl = limiter.check(ip);
    if (!rl.allowed) {
      return json({ error: "rate limited" }, 429, { ...cors, "retry-after": String(Math.ceil((rl.resetAt - Date.now()) / 1000)) });
    }

    try {
      // Health
      if (url.pathname === "/health" && req.method === "GET") {
        return json({ ok: true, service: "focusshield-backend", time: Date.now() }, 200, cors);
      }

      // Verify Google
      if (url.pathname === "/verify/google" && req.method === "POST") {
        const body = await readJson(req);
        const productId = String(body["productId"] ?? "");
        const purchaseToken = String(body["purchaseToken"] ?? "");
        const userId = body["userId"] ? String(body["userId"]) : undefined;
        if (!productId || !purchaseToken) return json({ error: "missing fields" }, 400, cors);

        const result = await verifyGooglePurchase({
          serviceAccountJson: config.google.serviceAccountJson,
          packageName: config.google.packageName,
          productId,
          purchaseToken,
        });

        if (!result.ok && result.transient) {
          // Verification is unavailable, not the purchase. Never tell a paying
          // customer they did not buy: surface a retryable error instead.
          return json({ unlocked: false, status: "unavailable", retry: true, detail: result.error }, 503, cors);
        }
        if (!result.ok) {
          // Pending / canceled / refunded -> not unlocked
          return json({ unlocked: false, status: result.purchaseState === 2 ? "pending" : "revoked", detail: result.error }, 200, cors);
        }

        // Acknowledge if needed (non-consumable still should be acknowledged)
        if (result.acknowledgementState !== 1) {
          await acknowledgeGooglePurchase({
            serviceAccountJson: config.google.serviceAccountJson,
            packageName: config.google.packageName,
            productId,
            purchaseToken,
          }).catch(() => false);
        }

        const existing = await store.getEntitlementByOriginalTx("android", result.orderId ?? purchaseToken);
        const id = existing?.id ?? randomUUID();
        const now = Date.now();
        const rec = {
          id,
          platform: "android" as const,
          productId,
          originalTransactionId: result.orderId ?? purchaseToken,
          purchaseToken: encryptToken(purchaseToken, config.tokenEncryptionKeyBase64),
          status: "active" as const,
          ...(userId ? { userId } : {}),
          createdAt: existing?.createdAt ?? now,
          updatedAt: now,
        };
        await store.upsertEntitlement(rec);

        const issued = signer.issue({
          platform: "android",
          productId,
          originalTransactionId: rec.originalTransactionId,
          purchaseToken,
        });
        return json(
          {
            unlocked: true,
            token: issued.token,
            payload: issued.payload,
            originalTransactionId: rec.originalTransactionId,
          },
          200,
          cors
        );
      }

      // Verify Apple
      if (url.pathname === "/verify/apple" && req.method === "POST") {
        const body = await readJson(req);
        const productId = String(body["productId"] ?? "");
        const transactionId = String(body["transactionId"] ?? body["originalTransactionId"] ?? "");
        const userId = body["userId"] ? String(body["userId"]) : undefined;
        if (!productId || !transactionId) return json({ error: "missing fields" }, 400, cors);

        const result = await verifyAppleTransaction({
          issuerId: config.apple.issuerId,
          keyId: config.apple.keyId,
          privateKeyPem: config.apple.privateKeyPem,
          bundleId: config.apple.bundleId,
          environment: config.apple.environment,
          transactionId,
        });

        if (!result.ok) {
          return json({ unlocked: false, status: result.error === "revoked" ? "revoked" : "invalid", detail: result.error }, 200, cors);
        }
        if (result.productId && result.productId !== productId) {
          return json({ unlocked: false, status: "invalid", detail: "product mismatch" }, 200, cors);
        }

        const otx = result.originalTransactionId ?? transactionId;
        const existing = await store.getEntitlementByOriginalTx("ios", otx);
        const id = existing?.id ?? randomUUID();
        const now = Date.now();
        const rec = {
          id,
          platform: "ios" as const,
          productId,
          originalTransactionId: otx,
          purchaseToken: encryptToken(transactionId, config.tokenEncryptionKeyBase64),
          status: "active" as const,
          ...(userId ? { userId } : {}),
          createdAt: existing?.createdAt ?? now,
          updatedAt: now,
        };
        await store.upsertEntitlement(rec);

        const issued = signer.issue({
          platform: "ios",
          productId,
          originalTransactionId: otx,
          purchaseToken: transactionId,
        });
        return json(
          {
            unlocked: true,
            token: issued.token,
            payload: issued.payload,
            originalTransactionId: otx,
          },
          200,
          cors
        );
      }

      // Restore: re-issue token from stored record (re-verify token still valid).
      if (url.pathname === "/restore" && req.method === "POST") {
        const body = await readJson(req);
        const platform = body["platform"] === "ios" ? "ios" : "android";
        const originalTransactionId = String(body["originalTransactionId"] ?? "");
        const presentedToken = String(body["purchaseToken"] ?? body["transactionId"] ?? "");
        if (!originalTransactionId) return json({ error: "missing originalTransactionId" }, 400, cors);
        // A transaction id alone is guessable/leakable, so it must never be
        // enough to mint an entitlement. The caller has to present the store
        // credential itself (purchase token / transaction id) for this record.
        if (!presentedToken) return json({ error: "missing purchaseToken" }, 400, cors);

        const rec = await store.getEntitlementByOriginalTx(platform, originalTransactionId);
        if (!rec) return json({ unlocked: false, status: "not_found" }, 200, cors);

        let storedToken: string;
        try {
          storedToken = decryptToken(rec.purchaseToken, config.tokenEncryptionKeyBase64);
        } catch {
          return json({ error: "server error" }, 500, cors);
        }
        if (!constantTimeEqual(storedToken, presentedToken)) {
          return json({ error: "forbidden" }, 403, cors);
        }
        if (rec.status !== "active") {
          return json({ unlocked: false, status: rec.status }, 200, cors);
        }

        // Re-verify against store API when possible.
        let stillValid = true;
        try {
          if (platform === "android") {
            const r = await verifyGooglePurchase({
              serviceAccountJson: config.google.serviceAccountJson,
              packageName: config.google.packageName,
              productId: rec.productId,
              purchaseToken: storedToken,
            });
            stillValid = r.ok;
            if (!r.ok && r.purchaseState === 1) rec.status = "revoked";
          } else {
            const r = await verifyAppleTransaction({
              issuerId: config.apple.issuerId,
              keyId: config.apple.keyId,
              privateKeyPem: config.apple.privateKeyPem,
              bundleId: config.apple.bundleId,
              environment: config.apple.environment,
              transactionId: storedToken,
            });
            stillValid = r.ok;
            if (!r.ok) rec.status = "revoked";
          }
        } catch {
          // Network failure: keep grace; do not revoke on transient errors.
          stillValid = true;
        }

        await store.upsertEntitlement(rec);
        if (!stillValid || rec.status !== "active") {
          return json({ unlocked: false, status: rec.status }, 200, cors);
        }

        const issued = signer.issue({
          platform,
          productId: rec.productId,
          originalTransactionId: rec.originalTransactionId,
          purchaseToken: storedToken,
        });
        return json({ unlocked: true, token: issued.token, payload: issued.payload }, 200, cors);
      }

      // List entitlements for a user. Admin-only: the records are billing data.
      if (url.pathname === "/entitlements" && req.method === "GET") {
        if (!config.adminApiKey) return json({ error: "admin api disabled" }, 503, cors);
        if (!isAdminRequest(req, config)) return json({ error: "unauthorized" }, 401, cors);
        const userId = url.searchParams.get("userId") ?? undefined;
        const recs = await store.listEntitlements(userId);
        return json({ entitlements: recs.map((r) => ({ ...r, purchaseToken: "[redacted]" })) }, 200, cors);
      }

      // Blocklist bundle
      if (url.pathname === "/blocklist" && req.method === "GET") {
        const bundle = buildBlocklistBundle(signer);
        await store.setBlocklistVersion({ version: bundle.version, sha256: bundle.sha256, updatedAt: bundle.issuedAt });
        return json(bundle, 200, cors);
      }

      // Webhooks
      if (url.pathname === "/webhooks/google" && req.method === "POST") {
        await readJson(req);
        return json({ ok: true }, 200, cors);
      }
      if (url.pathname === "/webhooks/apple" && req.method === "POST") {
        await readJson(req);
        return json({ ok: true }, 200, cors);
      }

      return json({ error: "not found" }, 404, cors);
    } catch (e) {
      const msg = e instanceof Error ? e.message : String(e);
      return json({ error: "server error", detail: msg }, 500, cors);
    }
  }

  return { handle, config, store, signer };
}
